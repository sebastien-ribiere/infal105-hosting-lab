#!/usr/bin/env bash
# Non-régression du préflight étudiant (oci/tp-env.sh) : absence de images.env, mode invalide,
# échec d'une commande de préflight (arrêt de la chaîne), nouveau terminal, reprise, .env préservé.
#
# Aucun conteneur, aucun réseau, aucune pile : `docker` et `curl` sont remplacés par des commandes
# factices qui journalisent leurs appels (SHIM_LOG). Chaque cas s'exécute dans un `bash` NEUF
# (= nouveau terminal) sur une copie temporaire du kit et d'un faux checkout du jeu.
# Le positif de chaque famille prouve que l'outil de test fonctionne (un échec attendu n'est
# pas dû à l'outillage).
#
# Usage : qualification/rebaseline/tests/preflight-tp.sh [DOSSIER_SORTIE]
set -uo pipefail
kit=$(cd "$(dirname "$0")/../../.." && pwd)
out=$(mkdir -p "${1:-$kit/qualification/rebaseline/logs/preflight-tp}" && cd "${1:-$kit/qualification/rebaseline/logs/preflight-tp}" && pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
K=$T/kit; G=$K/work/mmo-GuildOps; SHIM=$T/shim; export SHIM_LOG=$T/shim.log
mkdir -p "$K/oci" "$K/work" "$G" "$SHIM"
cp "$kit"/oci/{lock.mjs,tp-env.sh,compose.pinned.yaml} "$K/oci/"; cp "$kit/guildops.lock.json" "$K/"
printf 'services:\n  app:\n    build: .\n' > "$G/compose.yaml"; printf 'POSTGRES_PASSWORD=replace_with_random_hex\nAPP_PORT=8080\n' > "$G/.env.example"; printf 'FROM scratch\n' > "$G/Dockerfile"
printf '#!/bin/sh\necho "docker $*" >> "$SHIM_LOG"\nif [ "$1 $2" = "compose version" ]; then echo "Docker Compose version shim"; exit 0; fi\nif [ -n "${SHIM_FAIL_ON:-}" ]; then case "$*" in *"$SHIM_FAIL_ON"*) echo "shim docker : échec simulé" >&2; exit 1;; esac; fi\nexit 0\n' > "$SHIM/docker"
printf '#!/bin/sh\necho "curl $*" >> "$SHIM_LOG"\nexit 0\n' > "$SHIM/curl"; chmod +x "$SHIM"/*
results=$out/results.tsv; printf 'n\tcas\tstatut\tdetail\n' > "$results"; n=0 failed=0 skipped=0
reset_etat() { rm -f "$K/work/images.env" "$K/work/compose.local-build.yaml" "$G/.env" "$SHIM_LOG"; rm -rf "$G/artifacts"; : > "$SHIM_LOG"; }
good_images() { node "$K/oci/lock.mjs" env > "$K/work/images.env"; }
good_env() { printf 'POSTGRES_PASSWORD=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\nAPP_PORT=8080\n' > "$G/.env"; }
good_local() { printf 'services:\n  app:\n    image: guildops-tp-local:baseline\n' > "$K/work/compose.local-build.yaml"; }
# term SCRIPT : exécute SCRIPT dans un bash NEUF, cwd = faux checkout, PATH avec les commandes factices.
term() { ( cd "$G" && env -i HOME="$T" PATH="$SHIM:$PATH" SHIM_LOG="$SHIM_LOG" SHIM_FAIL_ON="${SHIM_FAIL_ON:-}" ${TP_MODE+TP_MODE="$TP_MODE"} bash --noprofile --norc -c "$1" ) 2>&1; }
SRC='. ../../oci/tp-env.sh'
compose_appels() { grep -c '^docker compose -p' "$SHIM_LOG" 2>/dev/null || true; }
cas() { # cas NOM -- commande de vérification (rc 0 = conforme)
  local name=$1; shift; n=$((n+1)); local log; log=$(printf '%02d-%s.log' "$n" "$name")
  ( "$@" ) > "$out/$log" 2>&1; local rc=$?; local st=PASS; [ $rc = 0 ] || { st=FAIL; failed=$((failed+1)); }
  [ $rc = 77 ] && { st=SKIP; failed=$((failed-1)); skipped=$((skipped+1)); }
  printf '%s\t%s\t%s\t%s\n' "$n" "$name" "$st" "$log" >> "$results"; printf '%-4s %s\n' "$st" "$name"
}
contient() { grep -Eq -- "$2" <<<"$1" || { echo "motif absent : « $2 »"; printf '%s\n' "$1" | sed 's/^/  | /'; return 1; }; }

# ---------- 1. images.env absent (mode qualified) -------------------------------------------
t_images_absent() {
  reset_etat; good_env; local o rc
  o=$(TP_MODE=qualified term "$SRC; tp config --quiet; echo RC=\$?"); printf '%s\n' "$o" | sed 's/^/  | /'
  contient "$o" 'ERREUR TP — le fichier des références d’images est absent' &&
  contient "$o" 'oci/lock.mjs" env > "\$KIT/work/images.env"' && contient "$o" 'verify-image.sh" a' &&
  contient "$o" 'RC=2' && [ "$(compose_appels)" = 0 ] && ! grep -q 'couldn.t find env file' <<<"$o"
}
cas images-env-absent-message-et-aucun-compose t_images_absent
t_images_absent_apres_nouveau_terminal() {   # images.env généré dans le terminal 1, TP_MODE perdu dans le terminal 2
  reset_etat; good_env; good_images
  local o1 o2 o3
  o1=$(TP_MODE=qualified term "$SRC; tp config --quiet; echo RC=\$?"); contient "$o1" 'RC=0' || return 1
  o2=$(env -u TP_MODE bash -c 'echo' >/dev/null; unset TP_MODE; term "$SRC; tp config --quiet; echo RC=\$?"); printf '%s\n' "$o2" | sed 's/^/  | /'
  contient "$o2" 'TP_MODE n’est pas défini' && contient "$o2" 'export TP_MODE=qualified' && contient "$o2" 'RC=2' || return 1
  o3=$(TP_MODE=qualified term "$SRC; tp config --quiet; echo RC=\$?"); contient "$o3" 'RC=0'   # corrigé : repart
}
cas nouveau-terminal-sans-TP_MODE-puis-corrige t_images_absent_apres_nouveau_terminal

# ---------- 2. mode invalide ----------------------------------------------------------------
t_mode_invalide() {
  reset_etat; good_env; good_images; local o
  o=$(TP_MODE=qualifie term "$SRC; tp up -d --wait; echo RC=\$?"); printf '%s\n' "$o" | sed 's/^/  | /'
  contient "$o" 'TP_MODE invalide : « qualifie »' && contient "$o" 'qualified, local-build' && contient "$o" 'RC=2' && [ "$(compose_appels)" = 0 ]
}
cas mode-invalide-refuse-sans-compose t_mode_invalide
t_mode_vide() { reset_etat; good_env; good_images; local o; o=$(TP_MODE= term "$SRC; tp ps; echo RC=\$?"); contient "$o" 'TP_MODE invalide|n’est pas défini' && contient "$o" 'RC=2' && [ "$(compose_appels)" = 0 ]; }
cas mode-vide-refuse t_mode_vide

# ---------- 3. échec d'une commande de préflight : la chaîne s'arrête --------------------------
# Bloc TP01 sous la forme des documents (chaîne &&) : après l'échec de `tp config --quiet`, ni
# up, ni ps, ni curl ne doivent être exécutés.
BLOC='tp config --quiet &&
tp up -d --no-build --wait &&
tp ps &&
curl -fsS http://127.0.0.1:8080/healthz &&
curl -fsS http://127.0.0.1:8080/readyz'
t_chaine_arretee_images_absent() {
  reset_etat; good_env; local o; o=$(TP_MODE=qualified term "$SRC; $BLOC; echo RC=\$?"); printf '%s\n' "$o" | sed 's/^/  | /'
  contient "$o" 'ERREUR TP' && contient "$o" 'RC=2' && ! grep -q '^curl ' "$SHIM_LOG" && [ "$(compose_appels)" = 0 ]
}
cas echec-preflight-chaine-arretee-images-absent t_chaine_arretee_images_absent
t_chaine_arretee_config_en_echec() {   # échec réel de docker compose config : rien ensuite
  reset_etat; good_env; good_images; local o; o=$(SHIM_FAIL_ON='config --quiet' TP_MODE=qualified term "$SRC; $BLOC; echo RC=\$?"); printf '%s\n' "$o" | sed 's/^/  | /'
  contient "$o" 'échec simulé' && contient "$o" 'RC=1' && ! grep -q ' up ' "$SHIM_LOG" && ! grep -q '^curl ' "$SHIM_LOG"
}
cas echec-compose-config-chaine-arretee t_chaine_arretee_config_en_echec
t_chaine_positive() {   # contrôle positif : tout passe, toutes les commandes sont exécutées, dans l'ordre
  reset_etat; good_env; good_images; local o; o=$(TP_MODE=qualified term "$SRC; $BLOC; echo RC=\$?"); printf '%s\n' "$o" | sed 's/^/  | /'
  contient "$o" 'RC=0' && [ "$(compose_appels)" = 3 ] && [ "$(grep -c '^curl ' "$SHIM_LOG")" = 2 ] &&
  grep -q -- '--env-file .env --env-file .*/work/images.env -f compose.yaml -f .*/oci/compose.pinned.yaml config --quiet' "$SHIM_LOG"
}
cas controle-positif-qualified-commande-compose-attendue t_chaine_positive

# ---------- 4. images.env présent mais inutilisable ---------------------------------------------
t_images_vide() { reset_etat; good_env; : > "$K/work/images.env"; local o; o=$(TP_MODE=qualified term "$SRC; tp ps; echo RC=\$?"); contient "$o" 'est vide' && contient "$o" 'RC=2' && [ "$(compose_appels)" = 0 ]; }
cas images-env-vide t_images_vide
t_images_tronque() { reset_etat; good_env; good_images; grep -v '^GUILDOPS_IMAGE_A=' "$K/work/images.env" > "$T/x" && mv "$T/x" "$K/work/images.env"; local o; o=$(TP_MODE=qualified term "$SRC; tp ps; echo RC=\$?"); contient "$o" 'ne définit pas GUILDOPS_IMAGE_A' && contient "$o" 'RC=2' && [ "$(compose_appels)" = 0 ]; }
cas images-env-tronque t_images_tronque
t_images_perime() {   # images.env d'une AUTRE baseline : doit être refusé, pas utilisé en silence
  reset_etat; good_env; good_images
  sed -i -E 's/(GUILDOPS_IMAGE_A=.*@sha256:)[0-9a-f]{64}/\1'"$(printf '0%.0s' $(seq 64))"'/' "$K/work/images.env"
  local o; o=$(TP_MODE=qualified term "$SRC; tp up -d --wait; echo RC=\$?"); printf '%s\n' "$o" | sed 's/^/  | /'
  contient "$o" 'ne correspond plus au verrou courant' && contient "$o" 'RC=2' && [ "$(compose_appels)" = 0 ]
}
cas images-env-perime-baseline-changee t_images_perime

# ---------- 5. mode local-build ---------------------------------------------------------------
t_local_absent() {
  reset_etat; good_env; local o; o=$(TP_MODE=local-build term "$SRC; tp config --quiet; echo RC=\$?"); printf '%s\n' "$o" | sed 's/^/  | /'
  contient "$o" 'surcouche du mode local-build est absente' && contient "$o" 'guildops-tp-local:baseline' && contient "$o" 'RC=2' && [ "$(compose_appels)" = 0 ]
}
cas local-build-surcouche-absente t_local_absent
t_local_positif() {
  reset_etat; good_env; good_local; local o; o=$(TP_MODE=local-build term "$SRC; tp config --quiet; echo RC=\$?"); contient "$o" 'RC=0' &&
  grep -q -- '--env-file .env -f compose.yaml -f .*/work/compose.local-build.yaml config --quiet' "$SHIM_LOG" && ! grep -q 'images.env' "$SHIM_LOG"
}
cas controle-positif-local-build-sans-images-env t_local_positif
t_local_sans_image() {   # --no-build sans image locale : message explicite (docker image inspect factice échoue)
  reset_etat; good_env; good_local; local o; o=$(SHIM_FAIL_ON='image inspect' TP_MODE=local-build term "$SRC; tp up -d --no-build --wait; echo RC=\$?"); printf '%s\n' "$o" | sed 's/^/  | /'
  contient "$o" 'guildops-tp-local:baseline n’existe pas' && contient "$o" 'tp build app' && contient "$o" 'RC=2' && ! grep -q 'compose -p guildops-tp01.* up ' "$SHIM_LOG"
}
cas local-build-sans-image-locale-message t_local_sans_image
t_modes_distincts() {   # distinction qualifié / local-build : les deux modes n'utilisent jamais la surcouche de l'autre
  reset_etat; good_env; good_images; good_local
  TP_MODE=qualified term "$SRC; tp config --quiet" >/dev/null; TP_MODE=local-build term "$SRC; tp config --quiet" >/dev/null
  [ "$(grep -c 'compose.pinned.yaml' "$SHIM_LOG")" = 1 ] && [ "$(grep -c 'compose.local-build.yaml' "$SHIM_LOG")" = 1 ] && ! grep 'compose.pinned.yaml' "$SHIM_LOG" | grep -q local-build
}
cas distinction-qualified-local-build-preservee t_modes_distincts

# ---------- 6. .env ----------------------------------------------------------------------------
t_env_absent() {
  reset_etat; good_images; local o; o=$(TP_MODE=qualified term "$SRC; tp config --quiet; echo RC=\$?"); printf '%s\n' "$o" | sed 's/^/  | /'
  contient "$o" 'fichier .env du jeu est absent' && contient "$o" 'test -e .env \|\| cp .env.example .env' && contient "$o" 'RC=2' && [ ! -e "$G/.env" ] && [ "$(compose_appels)" = 0 ]
}
cas env-absent-message-et-aucune-creation-silencieuse t_env_absent
t_env_preserve() {   # le préflight ne modifie jamais un .env existant (empreinte avant/après), ni ne le crée
  reset_etat; good_images; good_env; chmod 600 "$G/.env"; local avant apres
  avant=$(sha256sum < "$G/.env"); TP_MODE=qualified term "$SRC; tp config --quiet; tp_init; tp up -d --wait" >/dev/null; apres=$(sha256sum < "$G/.env")
  [ "$avant" = "$apres" ]
}
cas env-existant-jamais-modifie t_env_preserve
t_env_exemple_avertissement() {
  reset_etat; good_images; cp "$G/.env.example" "$G/.env"; local o; o=$(TP_MODE=qualified term "$SRC"); printf '%s\n' "$o" | sed 's/^/  | /'
  contient "$o" 'AVERTISSEMENT TP — POSTGRES_PASSWORD du .env est encore la valeur d’exemple'
}
cas env-valeur-exemple-avertissement t_env_exemple_avertissement
t_restore_env_absent() {
  reset_etat; good_images; good_env; local o; o=$(TP_MODE=qualified term "$SRC; restore up -d --wait db; echo RC=\$?"); printf '%s\n' "$o" | sed 's/^/  | /'
  contient "$o" 'restauration est absent' && contient "$o" 'noclobber' && contient "$o" 'RC=2' && [ "$(compose_appels)" = 0 ]
}
cas restore-env-absent-message-TP08 t_restore_env_absent
t_restore_positif() {
  reset_etat; good_images; good_env; mkdir -p "$G/artifacts/tp08"; printf 'POSTGRES_PASSWORD=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\nAPP_PORT=18081\n' > "$G/artifacts/tp08/restore.env"
  local o; o=$(TP_MODE=qualified term "$SRC; restore ps; echo RC=\$?"); contient "$o" 'RC=0' && grep -q -- '-p guildops-restore --env-file artifacts/tp08/restore.env' "$SHIM_LOG"
}
cas controle-positif-restore t_restore_positif

# ---------- 7. checkout ---------------------------------------------------------------------------
t_mauvais_repertoire() {
  reset_etat; good_images; local o; o=$( ( cd "$K" && env -i HOME="$T" PATH="$SHIM:$PATH" SHIM_LOG="$SHIM_LOG" TP_MODE=qualified bash --noprofile --norc -c '. oci/tp-env.sh; tp ps; echo RC=$?' ) 2>&1 )
  printf '%s\n' "$o" | sed 's/^/  | /'; contient "$o" 'n’est pas le checkout du jeu' && contient "$o" 'cd ".*/work/mmo-GuildOps"' && contient "$o" 'RC=2' && [ "$(compose_appels)" = 0 ]
}
cas mauvais-repertoire-courant t_mauvais_repertoire
t_mauvais_sha() {   # le faux checkout n'est pas un dépôt au SHA du verrou : contrôle lourd à l'init, explicite
  reset_etat; good_images; good_env; local o; o=$(TP_MODE=qualified term "$SRC; echo RC=\$?"); printf '%s\n' "$o" | sed 's/^/  | /'
  contient "$o" 'ne correspond pas au verrou' && contient "$o" 'Préflight TP : ÉCHEC'
}
cas checkout-hors-verrou-explicite t_mauvais_sha

# ---------- 8. reprise d'un TP interrompu --------------------------------------------------------
t_reprise() {   # .env et images.env déjà là (TP interrompu) : re-sourcer deux fois ne change rien et fonctionne
  reset_etat; good_images; good_env; local a b
  a=$(sha256sum "$G/.env" "$K/work/images.env" | sha256sum)
  TP_MODE=qualified term "$SRC; . ../../oci/tp-env.sh; tp config --quiet" >/dev/null || return 1
  b=$(sha256sum "$G/.env" "$K/work/images.env" | sha256sum); [ "$a" = "$b" ] && [ "$(compose_appels)" = 1 ]
}
cas reprise-tp-interrompu-idempotente t_reprise
t_docker_absent() {   # PATH réellement dépourvu de docker : outils de base liés un à un dans $T/bin
  reset_etat; good_images; good_env; mkdir -p "$T/bin"
  local t; for t in bash dirname grep sed sort node git cat paste; do ln -sf "$(command -v $t)" "$T/bin/$t"; done
  local o; o=$( ( cd "$G" && env -i HOME="$T" PATH="$T/bin" TP_MODE=qualified "$T/bin/bash" --noprofile --norc -c '. ../../oci/tp-env.sh; tp ps; echo RC=$?' ) 2>&1 )
  printf '%s\n' "$o" | sed 's/^/  | /'
  PATH="$T/bin" command -v docker >/dev/null 2>&1 && { echo "docker encore visible : cas invalide"; return 1; }
  contient "$o" 'outil\(s\) absent\(s\) du PATH : docker' && contient "$o" 'RC=2'
}
cas docker-absent-du-PATH t_docker_absent

echo; column -t -s $'\t' "$results"
echo "RÉSULTAT : $([ "$failed" = 0 ] && echo PASS || echo FAIL) ($n cas, $failed en échec, $skipped non évalué(s))"
[ "$failed" = 0 ]
