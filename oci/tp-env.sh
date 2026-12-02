# shellcheck shell=bash
# Convention de lancement des TP (TP00 à TP08) : fonctions `tp` et `restore` + préflight explicite.
#
# À SOURCER depuis le checkout du jeu (work/mmo-GuildOps), dans CHAQUE nouveau terminal :
#       export TP_MODE=qualified          # ou local-build, sur consigne du formateur
#       . ../../oci/tp-env.sh
# Ce fichier ne contient aucun secret et n'écrit rien : il ne crée ni .env, ni images.env, ni image.
# Il ne fait jamais `exit` (cela fermerait le terminal de l'étudiant) : chaque contrôle en échec
# affiche la cause et la commande corrective EXACTE, puis renvoie un code non nul. `tp` et `restore`
# relancent les contrôles légers à CHAQUE appel et ne lancent pas `docker compose` s'ils échouent :
# aucune erreur en cascade ni lecture d'un fichier absent.
#
# Docker Compose n'est pas masqué : `tp ARGS` = `docker compose -p guildops-tp01 --env-file .env
# [--env-file $KIT/work/images.env] -f compose.yaml -f <surcouche du mode> ARGS` ; `tp_commande ARGS`
# affiche cette commande sans l'exécuter.

_tp_here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
KIT=$(cd "$_tp_here/.." && pwd)
unset _tp_here

# --- messages -------------------------------------------------------------------------------
# tp_erreur "cause" ["commande corrective" ...] : écrit sur stderr, renvoie 1.
tp_erreur() {
  local cause=$1; shift
  printf 'ERREUR TP — %s\n' "$cause" >&2
  if [ $# -gt 0 ]; then
    printf '  Correction :\n' >&2
    local c; for c in "$@"; do printf '    %s\n' "$c" >&2; done
  fi
  printf '  Ne poursuivez pas les commandes suivantes tant que ce contrôle n’est pas passé.\n' >&2
  return 1
}
tp_avertissement() { printf 'AVERTISSEMENT TP — %s\n' "$1" >&2; }

# Digests des références d'images d'un fichier d'environnement : « NOM=sha256:... », trié.
_tp_digests() { sed -nE 's/^([A-Z0-9_]*IMAGE[A-Z0-9_]*)=.*(@sha256:[0-9a-f]{64}).*/\1=\2/p' "$1" | sort; }

# --- contrôles ------------------------------------------------------------------------------
# tp_mode : TP_MODE doit valoir qualified ou local-build (pas de valeur par défaut implicite).
tp_mode() {
  case "${TP_MODE:-}" in
    qualified|local-build) return 0 ;;
    '') tp_erreur "TP_MODE n’est pas défini dans ce terminal (variable perdue après l’ouverture d’un nouveau terminal ?)." \
          'export TP_MODE=qualified      # ou : export TP_MODE=local-build, selon la consigne du formateur' \
          '. ../../oci/tp-env.sh         # puis rejouer le préflight' ;;
    *) tp_erreur "TP_MODE invalide : « ${TP_MODE} ». Valeurs acceptées : qualified, local-build." \
          'export TP_MODE=qualified      # ou : export TP_MODE=local-build, selon la consigne du formateur' ;;
  esac
}

# tp_checkout : le répertoire courant est le checkout du jeu, au SHA du verrou (contrôle léger).
tp_checkout() {
  [ -f compose.yaml ] && [ -f .env.example ] && [ -f Dockerfile ] || tp_erreur \
    "le répertoire courant ($PWD) n’est pas le checkout du jeu (compose.yaml, .env.example ou Dockerfile absent)." \
    "cd \"$KIT/work/mmo-GuildOps\"      # le checkout est créé au TP00 § 2 ; ne pas le recréer s’il existe"
}

# tp_outils : outils indispensables à la convention.
tp_outils() {
  local t manque=''
  for t in docker node; do command -v "$t" >/dev/null 2>&1 || manque="$manque $t"; done
  [ -z "$manque" ] || { tp_erreur "outil(s) absent(s) du PATH :$manque." 'Installer l’outil (voir TP00 § 1) ou signaler le blocage au formateur ; ne contournez pas la vérification.'; return 1; }
  docker compose version >/dev/null 2>&1 || tp_erreur "le plugin « docker compose » est indisponible (docker compose version échoue)." \
    'docker compose version      # lire l’erreur ; installer Docker Compose v2 (TP00 § 1)'
}

# tp_fichier_images : mode qualified — images.env présent, non vide, complet, et conforme au verrou courant.
tp_fichier_images() {
  local f="$KIT/work/images.env" cmd
  cmd='mkdir -p "$KIT/work" && node "$KIT/oci/lock.mjs" env > "$KIT/work/images.env" && "$KIT/oci/verify-image.sh" a'
  [ -e "$f" ] || { tp_erreur "le fichier des références d’images est absent : $f (il est généré une fois, au TP00, en mode qualified)." \
      "KIT=$KIT" "$cmd" 'puis exiger le verdict « VERDICT PASS » (DEGRADE ou KO : arrêter, ne pas modifier le verrou)'; return 1; }
  [ -s "$f" ] || { tp_erreur "$f est vide (génération interrompue ?)." "KIT=$KIT" "$cmd"; return 1; }
  local v; for v in POSTGRES_IMAGE GUILDOPS_IMAGE_A; do
    grep -Eq "^$v=.+@sha256:[0-9a-f]{64}\$" "$f" || { tp_erreur "$f ne définit pas $v par digest (fichier tronqué ou modifié)." "KIT=$KIT" "$cmd"; return 1; }
  done
  # Fraîcheur : un images.env généré avant un changement de baseline désigne silencieusement d'anciens artefacts.
  local courant; courant=$(node "$KIT/oci/lock.mjs" env 2>/dev/null) || { tp_erreur "oci/lock.mjs env échoue : verrou illisible ou invalide ($KIT/guildops.lock.json)." "node \"$KIT/oci/lock.mjs\" env   # lire l’erreur ; ne pas modifier le verrou"; return 1; }
  if [ "$(_tp_digests "$f")" != "$(_tp_digests <(printf '%s\n' "$courant"))" ]; then
    tp_erreur "$f ne correspond plus au verrou courant (guildops.lock.json) : il désigne d’autres artefacts (baseline changée depuis sa génération ?)." \
      "KIT=$KIT" "$cmd" 'puis rejouer le préflight ; une pile déjà créée avec les anciennes images doit être traitée sur consigne du formateur (ne pas supprimer son volume)'
    return 1
  fi
}

# tp_fichier_local : mode local-build — surcouche locale présente.
tp_fichier_local() {
  local f="$KIT/work/compose.local-build.yaml"
  grep -q 'guildops-tp-local:baseline' "$f" 2>/dev/null || tp_erreur "la surcouche du mode local-build est absente ou incorrecte : $f" \
    "KIT=$KIT" 'mkdir -p "$KIT/work" && printf '"'"'services:\n  app:\n    image: guildops-tp-local:baseline\n'"'"' > "$KIT/work/compose.local-build.yaml"'
}

# tp_preflight : ensemble des contrôles du mode choisi. Renvoie 0 seulement si TOUT passe.
tp_preflight() {
  tp_mode && tp_checkout && tp_outils || return 1
  case "$TP_MODE" in
    qualified) tp_fichier_images ;;
    local-build) tp_fichier_local ;;
  esac
}

# tp_verifier_sha : contrôle lourd, une seule fois par terminal (SHA, arbre propre, package-lock du verrou).
tp_verifier_sha() {
  local out; out=$(node "$KIT/oci/lock.mjs" check-checkout "$PWD" 2>&1) || {
    printf '%s\n' "$out" >&2
    tp_erreur "le checkout du jeu ne correspond pas au verrou (SHA, arbre ou package-lock) : voir les lignes KO ci-dessus." \
      'git rev-parse HEAD             # comparer au « commit » de '"$KIT"'/guildops.lock.json' \
      'git status --short             # doit être vide ; ne pas faire de git pull' \
      'git checkout --detach <SHA du verrou>   # seulement si le checkout est propre ; sinon demander au formateur'
    return 1
  }
}

# tp_envfile FICHIER : fichier d'environnement Compose présent (jamais créé ni écrasé ici).
tp_envfile() {
  local f=$1
  [ -s "$f" ] && return 0
  case "$f" in
    .env) tp_erreur "le fichier .env du jeu est absent ou vide dans $PWD." \
            'umask 077; test -e .env || cp .env.example .env; chmod 600 .env' \
            '# puis éditer POSTGRES_PASSWORD (hexadécimal aléatoire) et APP_PORT ; ne jamais écraser un .env existant' ;;
    artifacts/tp08/restore.env) tp_erreur "le fichier d’environnement de la restauration est absent : $f (créé au TP08 § 3)." \
            '(set -o noclobber; printf '"'"'POSTGRES_PASSWORD=%s\nAPP_PORT=18081\n'"'"' "$(openssl rand -hex 16)" > artifacts/tp08/restore.env)' \
            '# si le dossier artifacts/tp08 n’existe pas, vous n’êtes pas encore au TP08 § 1' ;;
    *) tp_erreur "fichier d’environnement absent ou vide : $f." ;;
  esac
}

# --- commande Compose -----------------------------------------------------------------------
# tp_compose PROJET FICHIER_ENV ARGS... : préflight puis docker compose. Signature inchangée.
tp_compose() {
  local project=${1:-} envfile=${2:-}
  [ -n "$project" ] && [ -n "$envfile" ] || { tp_erreur "tp_compose : usage tp_compose PROJET FICHIER_ENV ARGS..."; return 2; }
  shift 2
  tp_preflight || return 2
  tp_envfile "$envfile" || return 2
  case "$TP_MODE" in
    qualified)
      docker compose -p "$project" --env-file "$envfile" \
        --env-file "$KIT/work/images.env" -f compose.yaml \
        -f "$KIT/oci/compose.pinned.yaml" "$@"
      ;;
    local-build)
      if [ "${1:-}" = up ]; then   # --no-build sans image locale : message clair plutôt qu'un échec de tirage
        case " $* " in *" --no-build "*) docker image inspect guildops-tp-local:baseline >/dev/null 2>&1 || {
          tp_erreur "l’image locale guildops-tp-local:baseline n’existe pas encore sur ce moteur (mode local-build)." \
            'tp build app       # construit l’image du jeu sous ce nom, puis relancer la commande'; return 2; } ;; esac
      fi
      docker compose -p "$project" --env-file "$envfile" -f compose.yaml \
        -f "$KIT/work/compose.local-build.yaml" "$@"
      ;;
  esac
}
tp() { tp_compose guildops-tp01 .env "$@"; }
restore() { tp_compose guildops-restore artifacts/tp08/restore.env "$@"; }

# tp_commande ARGS... : montre la commande Compose équivalente (sans l'exécuter, sans secret).
tp_commande() {
  tp_preflight || return 2
  case "$TP_MODE" in
    qualified) echo "docker compose -p guildops-tp01 --env-file .env --env-file $KIT/work/images.env -f compose.yaml -f $KIT/oci/compose.pinned.yaml $*" ;;
    local-build) echo "docker compose -p guildops-tp01 --env-file .env -f compose.yaml -f $KIT/work/compose.local-build.yaml $*" ;;
  esac
}

# --- initialisation : variables héritées qui supplanteraient le verrou ou le .env -------------
unset GUILDOPS_IMAGE GUILDOPS_IMAGE_A GUILDOPS_IMAGE_B POSTGRES_IMAGE CADDY_IMAGE
unset POSTGRES_PASSWORD APP_PORT COMPOSE_FILE COMPOSE_ENV_FILES COMPOSE_PROJECT_NAME

# tp_avertir_env : le .env porte encore le mot de passe d'exemple (non bloquant, indépendant des autres contrôles).
tp_avertir_env() {
  if [ -e .env ] && grep -q '^POSTGRES_PASSWORD=replace_with_random_hex' .env; then
    tp_avertissement "POSTGRES_PASSWORD du .env est encore la valeur d’exemple : éditez-la AVANT la première création de la pile (le mot de passe du volume ne change plus ensuite)."
  fi
}

# tp_init : à l'ouverture d'un terminal. Contrôle complet ; renvoie 0 seulement si la pile peut être pilotée.
tp_init() {
  tp_avertir_env
  tp_preflight && tp_verifier_sha || { echo "Préflight TP : ÉCHEC (voir ci-dessus). Les fonctions tp et restore refuseront de s’exécuter tant que la cause n’est pas corrigée." >&2; return 1; }
  echo "Préflight TP : OK (mode $TP_MODE, checkout $(git rev-parse --short=12 HEAD 2>/dev/null), kit $KIT)"
  [ "$TP_MODE" = qualified ] && echo "Rappel : en mode qualified, exigez « VERDICT PASS » de oci/verify-image.sh a avant la première pile."
  return 0
}
tp_init || true
