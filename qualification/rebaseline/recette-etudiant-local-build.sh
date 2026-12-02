#!/usr/bin/env bash
# Répétition du parcours étudiant TP00/TP01 en mode local-build avec le VRAI oci/tp-env.sh, sur un moteur
# isolé (qualification/lot-a/moteur-isole.sh). NON QUALIFIANTE pour le mode `qualified` (qui exige les artefacts
# diffusés sur GHCR) : elle prouve le préflight réel, la construction locale du Dockerfile de la candidate,
# la persistance après recréation et après down/up, et les refus explicites du préflight sur un moteur réel.
#
# Usage : . qualification/lot-a/work/moteur/moteur.env ; qualification/rebaseline/recette-etudiant-local-build.sh [SORTIE]
# Ressources : projet guildops-tp01 (port 18105, relayé), image guildops-tp-local:baseline, .env du checkout (supprimé).
set -uo pipefail
kit=$(cd "$(dirname "$0")/../.." && pwd)
out=$(mkdir -p "${1:-$kit/qualification/rebaseline/logs/etudiant-local-build}" && cd "${1:-$kit/qualification/rebaseline/logs/etudiant-local-build}" && pwd)
docker info -f '{{.Labels}}' | grep -q 'infal105.moteur=isole' || { echo "moteur isolé requis"; exit 1; }
[ ! -e "$kit/work/images.env" ] && [ ! -e "$kit/work/compose.local-build.yaml" ] || { echo "work/images.env ou work/compose.local-build.yaml préexistant : refus (état vierge exigé)"; exit 1; }
cd "$kit/work/mmo-GuildOps" || exit 1
[ ! -e .env ] || { echo ".env préexistant dans le checkout : refus"; exit 1; }
docker ps -aq --filter label=com.docker.compose.project=guildops-tp01 | grep -q . && { echo "projet guildops-tp01 présent dans ce moteur : refus"; exit 1; }
fails=0; : > "$out/resultats.txt"
etape() { local nom=$1; shift; ( set -x; "$@" ) > "$out/$nom.log" 2>&1; local rc=$?; echo "rc=$rc" >> "$out/$nom.log"
  printf '%-44s rc=%s\n' "$nom" "$rc" | tee -a "$out/resultats.txt"; [ $rc = 0 ] || fails=$((fails+1)); }
# Une étape « refus attendu » réussit si la commande ÉCHOUE avec le motif attendu et sans lancer docker compose.
refus() { local motif=$1; shift; local o rc=0; o=$("$@" 2>&1) || rc=$?; printf '%s\n' "$o"; [ $rc != 0 ] && grep -Eq -- "$motif" <<<"$o"; }
terminal() { env -i HOME="$HOME" PATH="$PATH" DOCKER_HOST="$DOCKER_HOST" DOCKER_TLS_VERIFY="$DOCKER_TLS_VERIFY" DOCKER_CERT_PATH="$DOCKER_CERT_PATH" ${TP_MODE:+TP_MODE=$TP_MODE} bash --noprofile --norc -c "$1"; }
SRC='. ../../oci/tp-env.sh'

# --- refus explicites sur moteur réel (état vierge : ni images.env, ni surcouche, ni .env)
n1() { TP_MODE=qualified refus 'images d.images absent|références d’images est absent' terminal "$SRC; tp config --quiet"; }
etape 01-qualified-sans-images-env-refuse n1
n2() { TP_MODE=qualifie refus 'TP_MODE invalide' terminal "$SRC; tp config --quiet"; }
etape 02-mode-invalide-refuse n2
n3() { unset TP_MODE; refus 'TP_MODE n’est pas défini' terminal "$SRC; tp config --quiet"; }
etape 03-nouveau-terminal-sans-TP_MODE-refuse n3
n4() { TP_MODE=local-build refus 'surcouche du mode local-build est absente' terminal "$SRC; tp config --quiet"; }
etape 04-local-build-sans-surcouche-refuse n4
[ -z "$(docker ps -aq)" ] && echo "aucun conteneur créé par les refus" >> "$out/resultats.txt"

# --- TP00/TP01 local-build, commandes du cahier
export TP_MODE=local-build
tp00() { mkdir -p "$kit/work" && printf 'services:\n  app:\n    image: guildops-tp-local:baseline\n' > "$kit/work/compose.local-build.yaml"; }
etape 05-tp00-surcouche-locale tp00
tp01_env() { terminal "$SRC; echo env-ok" && ( umask 077; test -e .env || cp .env.example .env; chmod 600 .env
  set +x; sed -i "s/^POSTGRES_PASSWORD=.*/POSTGRES_PASSWORD=$(openssl rand -hex 16)/; s/^APP_PORT=.*/APP_PORT=18105/" .env; set -x ); }   # mot de passe jamais tracé
etape 06-tp01-env tp01_env
n7() { local o; o=$(terminal "$SRC" 2>&1); printf '%s\n' "$o"; grep -q 'Préflight TP : OK' <<<"$o" && ! grep -q AVERTISSEMENT <<<"$o"; }
etape 07-preflight-ok-apres-env n7
bloc() { terminal "$SRC; tp config --quiet &&
{ [ \"\$TP_MODE\" != local-build ] || tp build app; } &&
tp up -d --no-build --wait &&
tp ps &&
curl -fsS http://127.0.0.1:18105/healthz && echo &&
curl -fsS http://127.0.0.1:18105/readyz && echo"; }
etape 08-tp01-bloc-fail-fast bloc
hdr=$(mktemp); trap 'rm -f "$hdr"; terminal "$SRC; tp down -v --remove-orphans" >/dev/null 2>&1; rm -f .env "$kit/work/compose.local-build.yaml"' EXIT
jouer() { local u=http://127.0.0.1:18105 tok
  set +x; tok=$(curl -fsS -X POST $u/api/players -d '{"name":"Recette locale"}' | jq -r '.token // empty'); [ -n "$tok" ] && printf 'Authorization: Bearer %s\n' "$tok" > "$hdr"; set -x
  [ -s "$hdr" ] && curl -fsS -H @"$hdr" -H "Idempotency-Key: l-accept" -X POST $u/api/quests/welcome/accept >/dev/null &&
  curl -fsS -H @"$hdr" -H "Idempotency-Key: l-talk" -X POST $u/api/interactions -d '{"action":"talk","target":"guildmaster"}' >/dev/null &&
  [ "$(curl -fsS -H @"$hdr" $u/api/inventory | jq -r '."badge-guilde"')" = 1 ]; }
etape 09-jouer-badge jouer
badge() { [ "$(curl -fsS -H @"$hdr" http://127.0.0.1:18105/api/inventory | jq -r '."badge-guilde"')" = 1 ]; }
recreer() { local a; a=$(terminal "$SRC >/dev/null; tp ps -q app"); terminal "$SRC >/dev/null; tp up -d --force-recreate --no-deps --wait app" && [ "$(terminal "$SRC >/dev/null; tp ps -q app")" != "$a" ] && badge; }
etape 10-persistance-recreation-app recreer
downup() { local a; a=$(terminal "$SRC >/dev/null; tp ps -q app db" | sort); terminal "$SRC >/dev/null; tp down && tp up -d --wait" && [ "$(terminal "$SRC >/dev/null; tp ps -q app db" | sort)" != "$a" ] && badge; }
etape 11-persistance-down-up downup
nouveau() { local o; o=$(terminal "$SRC; tp ps"); printf '%s\n' "$o"; grep -q 'Préflight TP : OK' <<<"$o" && grep -q guildops-tp01 <<<"$o"; }   # nouveau terminal : reprise d'un TP en cours
etape 12-reprise-nouveau-terminal nouveau
contenu() { local u=http://127.0.0.1:18105; curl -fsS $u/ | grep -q 'canvas\|<script' && curl -fsS -o /dev/null -w '%{size_download}\n' $u/models/BLD_Village.glb && curl -fsS -o /dev/null -w '%{size_download}\n' $u/portraits/clovis-scrum.webp \
  && [ "$(curl -fsS -H @"$hdr" $u/api/quests | jq 'length')" = 4 ]; }
etape 13-nouveau-contenu-servi-par-le-conteneur contenu
echo "echecs=$fails" | tee -a "$out/resultats.txt"; [ $fails = 0 ]
