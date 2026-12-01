#!/usr/bin/env bash
# Lot E — rejeu des commandes du cahier étudiant (docs/TP_SOCLE.md TP00/TP01, deploy/swarm/README.md § préparation)
# en mode « qualified », artefacts tirés ANONYMEMENT depuis GHCR, sur un moteur Docker dédié et vierge.
#
# Usage : . qualification/lot-a/work/<moteur>/moteur.env   # moteur isolé (moteur-isole.sh up)
#         qualification/lot-e/recette-etudiant.sh [DOSSIER_SORTIE]
# Écart assumé au cahier : port attribué 18105 (au lieu de 8080), relayé par le moteur isolé
# (le cahier autorise le formateur à attribuer d'autres ports).
# Ressources créées dans le moteur isolé uniquement : projet Compose guildops-tp01 (détruit en fin, -v,
# car le moteur est jetable). Le checkout work/mmo-GuildOps reçoit un .env (ignoré par Git), supprimé en fin.
set -uo pipefail
kit=$(cd "$(dirname "$0")/../.." && pwd)
out=$(mkdir -p "${1:-$kit/qualification/lot-e/logs/etudiant}" && cd "${1:-$kit/qualification/lot-e/logs/etudiant}" && pwd)
docker info -f '{{.Labels}}' | grep -q 'infal105.moteur=isole' || { echo "moteur isolé requis (DOCKER_HOST)"; exit 1; }
export DOCKER_CONFIG; DOCKER_CONFIG=$(mktemp -d)        # client sans identifiants : tirage anonyme
trap 'rm -rf "$DOCKER_CONFIG"' EXIT
fails=0
etape() { local nom=$1; shift; echo "=== $nom"; ( set -x; "$@" ) > "$out/$nom.log" 2>&1; local rc=$?
  echo "rc=$rc" >> "$out/$nom.log"; printf '%-34s rc=%s\n' "$nom" "$rc" | tee -a "$out/resultats.txt"; [ $rc = 0 ] || fails=$((fails+1)); }
: > "$out/resultats.txt"; echo "date_utc=$(date -u +%FT%TZ) moteur=$(docker info -f '{{.ID}} {{.ServerVersion}}')" | tee -a "$out/resultats.txt"

cd "$kit/work/mmo-GuildOps" || exit 1

# --- TP_SOCLE « Convention de lancement » (bloc recopié), mode qualified
convention() {
  KIT=$(cd ../.. && pwd)
  node "$KIT/oci/lock.mjs" check-checkout "$PWD" || return 1
  TP_MODE=qualified
  unset GUILDOPS_IMAGE GUILDOPS_IMAGE_A GUILDOPS_IMAGE_B POSTGRES_IMAGE CADDY_IMAGE
  unset POSTGRES_PASSWORD APP_PORT COMPOSE_FILE COMPOSE_ENV_FILES COMPOSE_PROJECT_NAME
}
tp_compose() {
  local project=$1 envfile=$2
  shift 2
  case "$TP_MODE" in
    qualified)
      docker compose -p "$project" --env-file "$envfile" \
        --env-file "$KIT/work/images.env" -f compose.yaml \
        -f "$KIT/oci/compose.pinned.yaml" "$@"
      ;;
    local-build)
      docker compose -p "$project" --env-file "$envfile" -f compose.yaml \
        -f "$KIT/work/compose.local-build.yaml" "$@"
      ;;
    *) echo "Mode TP inconnu" >&2; return 2 ;;
  esac
}
tp() { tp_compose guildops-tp01 .env "$@"; }
convention || { echo "convention : check-checkout refusé"; exit 1; }

tp00_references() {
  mkdir -p "$KIT/work"
  node "$KIT/oci/lock.mjs" env > "$KIT/work/images.env" || return 1
  grep -E '^GUILDOPS_IMAGE(_SOURCE|_REPO)?=' "$KIT/work/images.env"
  grep -qx 'GUILDOPS_IMAGE_SOURCE=approved' "$KIT/work/images.env" &&
  "$KIT/oci/verify-image.sh" a
}
etape 01-tp00-references-et-verify tp00_references

tp01_demarrer() {
  [ -z "$(docker ps -aq --filter label=com.docker.compose.project=guildops-tp01)" ] || { echo "projet guildops-tp01 déjà présent"; return 1; }
  umask 077
  test -e .env || cp .env.example .env
  chmod 600 .env
  # « Éditer .env » : mot de passe hexadécimal aléatoire, port attribué 18105 (non journalisé).
  set +x; sed -i "s/^POSTGRES_PASSWORD=.*/POSTGRES_PASSWORD=$(openssl rand -hex 16)/; s/^APP_PORT=.*/APP_PORT=18105/" .env; set -x
  tp config --quiet &&
  tp up -d --no-build --wait &&
  tp ps &&
  curl -fsS http://127.0.0.1:18105/healthz && echo &&
  curl -fsS http://127.0.0.1:18105/readyz && echo
}
etape 02-tp01-demarrer tp01_demarrer

tp01_image() {
  local img id; read -r img id < <(docker inspect --format '{{.Config.Image}} {{.Image}}' "$(tp ps -q app)")
  echo "image déclarée=$img identité locale=$id"
  . "$KIT/work/images.env"
  [ "$img" = "$GUILDOPS_IMAGE_A" ] && [ "${img%%@*}" = ghcr.io/sebastien-ribiere/guildops-mmo ] &&
  case "$id" in "${GUILDOPS_IMAGE_A##*@}"|"$(jq -r .application.revisions.a.config_digest "$KIT/guildops.lock.json")") true;; *) false;; esac &&
  curl -fsS http://127.0.0.1:18105/readyz | grep -qi postgres
}
etape 03-tp01-image-et-readiness tp01_image

hdr=$(mktemp); trap 'rm -rf "$DOCKER_CONFIG" "$hdr"' EXIT
tp01_jouer() {   # parcours du navigateur, par l'API (jeton dans un fichier 0600, jamais affiché)
  local u=http://127.0.0.1:18105 tok
  set +x; tok=$(curl -fsS -X POST $u/api/players -d '{"name":"Recette E"}' | jq -r '.token // empty'); [ -n "$tok" ] && printf 'Authorization: Bearer %s\n' "$tok" > "$hdr"; set -x
  [ -s "$hdr" ] &&
  curl -fsS -H @"$hdr" -H "Idempotency-Key: e-accept" -X POST $u/api/quests/welcome/accept >/dev/null &&
  curl -fsS -H @"$hdr" -H "Idempotency-Key: e-talk" -X POST $u/api/interactions -d '{"action":"talk","target":"guildmaster"}' >/dev/null &&
  [ "$(curl -fsS -H @"$hdr" $u/api/inventory | jq -r '."badge-guilde"')" = 1 ]
}
etape 04-tp01-jouer-badge tp01_jouer

badge() { [ "$(curl -fsS -H @"$hdr" http://127.0.0.1:18105/api/inventory | jq -r '."badge-guilde"')" = 1 ]; }
tp01_recreer_app() {
  local avant; avant=$(tp ps -q app)
  tp up -d --force-recreate --no-deps --wait app &&
  tp ps &&
  curl -fsS http://127.0.0.1:18105/readyz && echo &&
  [ "$(tp ps -q app)" != "$avant" ] && badge
}
etape 05-tp01-persistance-recreer-app tp01_recreer_app

tp01_down_up() {
  local avant; avant="$(tp ps -q app db | sort)"
  tp down &&
  tp up -d --wait &&
  tp ps &&
  [ "$(tp ps -q app db | sort)" != "$avant" ] && badge
}
etape 06-tp01-persistance-down-up tp01_down_up

# --- deploy/swarm/README.md, préparation (bloc recopié) : tirage des trois images par digest
swarm_preparation() {
  cd "$KIT" || return 1
  unset GUILDOPS_IMAGE GUILDOPS_IMAGE_A GUILDOPS_IMAGE_B POSTGRES_IMAGE
  LOCK_ENV=$(node oci/lock.mjs env --export) || return 1
  eval "$LOCK_ENV"
  node oci/lock.mjs check-checkout work/mmo-GuildOps &&
  docker pull "$POSTGRES_IMAGE" && docker pull "$GUILDOPS_IMAGE_A" && docker pull "$GUILDOPS_IMAGE_B" &&
  [ "$GUILDOPS_IMAGE_SOURCE" = approved ]
}
etape 07-swarm-preparation-tirage swarm_preparation

nettoyage() {
  tp down -v --remove-orphans
  rm -f .env
  [ -z "$(docker ps -aq --filter label=com.docker.compose.project=guildops-tp01)" ]
}
etape 99-nettoyage nettoyage

echo "echecs=$fails" | tee -a "$out/resultats.txt"
[ $fails = 0 ]
