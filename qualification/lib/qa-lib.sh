# shellcheck shell=bash
# Assertions communes des recettes INFAL105 — à sourcer. Principe : FAIL-CLOSED.
#  - Toute fonction qui ne peut PAS établir son verdict (outil en erreur, sortie vide, docker
#    injoignable) échoue : une erreur d'outillage n'est jamais confondue avec un succès, ni avec
#    l'échec attendu d'un contrôle négatif.
#  - qa_die termine le (sous-)shell courant : appelée dans une étape exécutée en sous-shell, elle
#    marque l'étape FAIL sans arrêter la recette.
# Aucune fonction n'affiche de secret (jetons et mots de passe restent dans des fichiers 0600).

qa_die() { echo "KO $*" >&2; exit 1; }
qa_ok() { echo "OK $*"; }

# qa_eq LIBELLÉ ATTENDU OBTENU
qa_eq() { if [ "$2" = "$3" ]; then qa_ok "$1 = $3"; else qa_die "$1 : attendu « $2 », obtenu « $3 »"; fi; }

# qa_must LIBELLÉ commande... : la commande doit réussir.
qa_must() { local l=$1; shift; if "$@"; then qa_ok "$l"; else qa_die "$l (rc=$?)"; fi; }

# qa_http_code URL [options curl...] : code HTTP, « 000 » si aucune réponse ; jamais d'échec silencieux.
qa_http_code() { local u=$1; shift; curl -s -o /dev/null -w '%{http_code}' --max-time 10 "$@" "$u" || true; }

# --- Ressources Docker d'un run -------------------------------------------------------------
# qa_resources PRÉFIXE : liste « type<TAB>nom<TAB>projet » de tout conteneur, volume ou réseau dont
# le NOM ou le projet Compose commence par PRÉFIXE suivi de rien, « - » ou « _ ».
# Code 0 : inventaire établi (sortie vide = aucune ressource). Code ≠ 0 : inventaire IMPOSSIBLE
# (docker en échec) — à ne jamais confondre avec « aucune ressource ».
qa_resources() {
  local p=$1 c v n
  [[ "$p" =~ ^[a-z0-9][a-z0-9-]{5,}$ ]] || qa_die "préfixe de ressources invalide « $p »"
  c=$(docker ps -a --format '{{.Names}}	{{.Label "com.docker.compose.project"}}') || qa_die "docker ps en échec"
  v=$(docker volume ls --format '{{.Name}}	{{.Label "com.docker.compose.project"}}') || qa_die "docker volume ls en échec"
  n=$(docker network ls --format '{{.Name}}	{{.Label "com.docker.compose.project"}}') || qa_die "docker network ls en échec"
  local re="^${p}([-_].*)?\$"
  { sed 's/^/conteneur	/' <<<"$c"; sed 's/^/volume	/' <<<"$v"; sed 's/^/reseau	/' <<<"$n"; } |
    awk -F'\t' -v re="$re" 'NF>=2 && ($2 ~ re || $3 ~ re) { print $1 "\t" $2 "\t" $3 }'
}
# qa_owned RUN "PROJETS..." < inventaire : 0 si CHAQUE ressource appartient au run — projet Compose
# du run, ou conteneur étiqueté infal105.run=RUN. Les ressources étrangères sont listées, code 1 ;
# label illisible = code 2. Un nom ne suffit jamais à établir la propriété.
qa_owned() {
  local run=$1 projects=" $2 " t name proj lab foreign=0
  while IFS=$'\t' read -r t name proj; do
    [ -n "$name" ] || continue
    [ -n "$proj" ] && [[ "$projects" == *" $proj "* ]] && continue
    if [ "$t" = conteneur ]; then
      lab=$(docker inspect -f '{{index .Config.Labels "infal105.run"}}' "$name" 2>/dev/null) || { echo "label illisible : $t $name" >&2; return 2; }
      [ "$lab" = "$run" ] && continue
    fi
    echo "non possédée par le run $run : $t $name (projet « $proj »)" >&2; foreign=1
  done
  return $foreign
}
# qa_assert_absent PRÉFIXE : aucune ressource du préfixe ; échoue sinon (ou si docker échoue).
qa_assert_absent() {
  local left; left=$(qa_resources "$1") || qa_die "inventaire des ressources « $1 » impossible"
  [ -z "$left" ] || qa_die "ressources « $1 » présentes : $(tr '\n' ';' <<<"$left")"
  qa_ok "aucun conteneur, volume ni réseau « $1 »"
}
# qa_destroy PRÉFIXE commande-de-destruction... : la commande DOIT réussir ET il ne doit rester
# aucune ressource du préfixe. Les deux sont contrôlés et rapportés, même si le premier échoue.
qa_destroy() {
  local p=$1 rc=0 left; shift
  "$@" || rc=$?
  left=$(qa_resources "$p") || qa_die "contrôle des restes impossible pour « $p »"
  [ -z "$left" ] || echo "restes « $p » : $(tr '\n' ';' <<<"$left")" >&2
  [ "$rc" = 0 ] || qa_die "destruction « $p » : commande en échec (rc=$rc)"
  [ -z "$left" ] || qa_die "destruction « $p » incomplète"
  qa_ok "« $p » détruit : aucun conteneur, volume ni réseau restant"
}

# --- Intégrité PostgreSQL ----------------------------------------------------------------
# qa_integrity_snapshot SQL SORTIE commande-psql... : exécute le relevé du jeu avec
# ON_ERROR_STOP ; échoue si psql échoue ou si une rubrique attendue manque.
qa_integrity_snapshot() {
  local sql=$1 dst=$2 rc=0 k; shift 2
  [ -s "$sql" ] || qa_die "relevé d'intégrité $sql absent"
  "$@" -X -q -A -t -v ON_ERROR_STOP=1 -f - < "$sql" > "$dst" || rc=$?
  [ "$rc" = 0 ] || qa_die "relevé d'intégrité en ERREUR d'exécution (psql rc=$rc) : $dst inutilisable"
  for k in players.count inventory.rows interactions.count checksum.players checksum.inventory checksum.interactions; do
    grep -Eq "^${k//./\\.}=" "$dst" || qa_die "relevé d'intégrité incomplet : rubrique $k absente de $dst"
  done
  qa_ok "relevé d'intégrité complet ($(wc -l < "$dst") lignes) -> $(basename "$dst")"
}
# qa_integrity_compare same|differ A B : diff rc=0 exigé pour « same », rc=1 pour « differ ».
# rc>=2 (fichier absent, erreur d'E/S) est TOUJOURS un échec, jamais une « altération détectée ».
qa_integrity_compare() {
  local want=$1 a=$2 b=$3 rc=0
  [ -s "$a" ] && [ -s "$b" ] || qa_die "comparaison impossible : relevé absent ou vide ($a / $b)"
  diff "$a" "$b" || rc=$?
  case "$want:$rc" in
    same:0) qa_ok "relevés identiques (diff vide)";;
    differ:1) qa_ok "différence détectée par le diff (attendue)";;
    same:1) qa_die "différence d'intégrité entre $(basename "$a") et $(basename "$b")";;
    differ:0) qa_die "altération NON détectée : relevés identiques";;
    *) qa_die "diff en erreur (rc=$rc) : aucun verdict d'intégrité";;
  esac
}

# --- État d'un joueur (identité + récompense) par l'API publique ----------------------------
# qa_player_state URL FICHIER_JETON SORTIE [options curl...] : profil et inventaire, 200 exigés.
qa_player_state() {
  local u=$1 tokf=$2 dst=$3 me inv; shift 3
  [ -s "$tokf" ] || qa_die "fichier jeton absent"
  me=$(curl -fsS --max-time 10 -H @"$tokf" "$@" "$u/api/players/me") || qa_die "profil illisible sur $u"
  inv=$(curl -fsS --max-time 10 -H @"$tokf" "$@" "$u/api/inventory") || qa_die "inventaire illisible sur $u"
  jq -enS --argjson me "$me" --argjson inv "$inv" \
    '{id: $me.id, name: $me.name, quest: $me.quest, inventory: $inv} | if (.id|type) == "string" and (.inventory|type) == "object" then . else error("réponse inattendue") end' \
    > "$dst" || qa_die "réponse de $u inattendue"
  qa_ok "état joueur lu sur $u : $(jq -c '{id, quest, inventory}' "$dst")"
}
# qa_player_compare SOURCE RESTAURÉ OBJET QUANTITÉ : identité et inventaire identiques, et
# récompense OBJET présente en QUANTITÉ exacte des deux côtés.
qa_player_compare() {
  local a=$1 b=$2 item=$3 qty=$4
  [ -s "$a" ] && [ -s "$b" ] || qa_die "état joueur absent"
  qa_eq "récompense $item (source)" "$qty" "$(jq -r --arg i "$item" '.inventory[$i] // "absente"' "$a")"
  qa_eq "récompense $item (restaurée)" "$qty" "$(jq -r --arg i "$item" '.inventory[$i] // "absente"' "$b")"
  if jq -e --slurpfile x "$a" --slurpfile y "$b" -n '$x[0] == $y[0]' >/dev/null; then
    qa_ok "identité et inventaire restaurés identiques à la source"
  else
    qa_die "état restauré différent de la source : $(jq -c . "$a") != $(jq -c . "$b")"
  fi
}

# --- Moteur ciblé ------------------------------------------------------------------------
# qa_engine_check : le moteur doit être isolé (dockerd étiqueté infal105.moteur=isole, voir
# qualification/lot-a/moteur-isole.sh), sauf dérogation explicite INFAL105_MOTEUR_PARTAGE=accepte.
qa_engine_check() {
  docker version --format 'docker_server={{.Server.Version}} {{.Server.Os}}/{{.Server.Arch}} client={{.Client.Version}}' || qa_die "moteur injoignable"
  local info; info=$(docker info --format '{{.ID}}|{{.Name}}|{{json .Labels}}') || qa_die "docker info en échec"
  echo "moteur : DOCKER_HOST=${DOCKER_HOST:-<socket local>} contexte=$(docker context show 2>/dev/null) id|nom|labels=$info"
  if grep -q '"infal105.moteur=isole"' <<<"$info"; then qa_ok "moteur isolé (label infal105.moteur=isole)"
  elif [ "${INFAL105_MOTEUR_PARTAGE:-}" = accepte ]; then echo "AVERTISSEMENT moteur non isolé accepté explicitement (INFAL105_MOTEUR_PARTAGE=accepte)"
  else qa_die "moteur non isolé (label infal105.moteur=isole absent) ; voir qualification/lot-a/moteur-isole.sh"; fi
}
# qa_kit_clean KIT CHEMIN... : les scripts exécutés doivent être ceux du HEAD du kit (preuve
# rattachable à un SHA), sauf dérogation INFAL105_KIT_MODIFIE=accepte ; affiche leurs empreintes.
qa_kit_clean() {
  local k=$1 dirty; shift
  echo "kit_sha=$(git -C "$k" rev-parse HEAD)"
  dirty=$(git -C "$k" status --porcelain --untracked-files=all -- "$@") || qa_die "git status du kit en échec"
  if [ -n "$dirty" ]; then
    echo "$dirty"
    [ "${INFAL105_KIT_MODIFIE:-}" = accepte ] || qa_die "scripts du kit modifiés par rapport à $(git -C "$k" rev-parse --short HEAD) : preuve non rattachable à un SHA"
    echo "AVERTISSEMENT kit modifié accepté : preuve NON rattachée au SHA"
  else qa_ok "scripts exécutés = HEAD du kit"; fi
  (cd "$k" && git ls-files -z -- "$@" | xargs -0 sha256sum)
}

# --- Contrôles d'isolation dans un conteneur ------------------------------------------------
# Un échec de « docker exec » (moteur indisponible, conteneur absent, outil manquant) n'est JAMAIS
# une preuve d'isolation : chaque contrôle exige d'abord une exécution prouvée (contrôle positif),
# puis le code ou le motif attendu, rapporté par le conteneur lui-même.
# qa_exec_proven EXEC... : « EXEC sh -c 'echo exec-ok' » doit afficher exactement exec-ok.
qa_exec_proven() {
  local o rc=0; o=$("$@" sh -c 'echo exec-ok' 2>&1) || rc=$?
  [ "$rc" = 0 ] && [ "$o" = exec-ok ] || qa_die "erreur d'outillage : exécution impossible dans le conteneur (rc=$rc : $(head -c 200 <<<"$o"))"
}
# qa_no_egress EXEC... : aucune connexion TCP sortante vers 1.1.1.1:443 (refus, réseau injoignable
# ou délai de 3 s), constaté par bash DANS le conteneur.
qa_no_egress() {
  qa_exec_proven "$@"
  local o rc=0; o=$("$@" bash -c 'timeout 3 bash -c "</dev/tcp/1.1.1.1/443" 2>/dev/null; echo "rc=$?"' 2>&1) || rc=$?
  [ "$rc" = 0 ] || qa_die "erreur d'outillage : sonde de sortie non exécutée (exec rc=$rc : $(head -c 200 <<<"$o"))"
  case "$o" in
    rc=0) qa_die "sortie réseau POSSIBLE (connexion 1.1.1.1:443 établie)";;
    rc=1|rc=124) qa_ok "aucune sortie réseau (sonde $o : refus/injoignable ou délai)";;
    *) qa_die "résultat de sonde inattendu « $o »";;
  esac
}
# qa_readonly_fs CHEMIN EXEC... : l'écriture dans CHEMIN échoue avec « Read-only file system ».
qa_readonly_fs() {
  local d=$1; shift
  qa_exec_proven "$@"
  local o rc=0; o=$("$@" sh -c "touch '$d/.qa-ecriture' 2>&1; echo \"rc=\$?\"" 2>&1) || rc=$?
  [ "$rc" = 0 ] || qa_die "erreur d'outillage : sonde d'écriture non exécutée (exec rc=$rc)"
  case "$o" in
    *"Read-only file system"*"rc=1") qa_ok "$d en lecture seule (Read-only file system)";;
    *"rc=0") "$@" sh -c "rm -f '$d/.qa-ecriture'" >/dev/null 2>&1; qa_die "$d INSCRIPTIBLE";;
    *) qa_die "résultat de sonde inattendu « $(tr '\n' ' ' <<<"$o") »";;
  esac
}

# --- Nettoyage d'urgence -------------------------------------------------------------------
# qa_emergency_cleanup PRÉFIXE RUN "PROJETS" FONCTION : à n'appeler qu'après un préflight réussi
# (absence initiale prouvée). Inventaire impossible = échec (jamais « rien à nettoyer ») ; si une
# ressource n'appartient pas au run (qa_owned), AUCUNE destruction ; sinon FONCTION (commandes
# exactes du run) doit réussir et plus rien ne doit rester.
qa_emergency_cleanup() {
  local p=$1 run=$2 projects=$3 fn=$4 inv r=0
  inv=$(qa_resources "$p") || { echo "!! inventaire des ressources $p IMPOSSIBLE : état inconnu, nettoyage non vérifié"; return 1; }
  [ -z "$inv" ] && { echo "nettoyage d'urgence : aucune ressource $p"; return 0; }
  echo "!! nettoyage d'urgence ; ressources présentes :"; sed 's/^/!!   /' <<<"$inv"
  qa_owned "$run" "$projects" <<<"$inv" || { echo "!! propriété non établie : AUCUNE destruction"; return 1; }
  "$fn" "$inv" || { echo "!! commande de destruction en échec"; r=1; }
  inv=$(qa_resources "$p") || { echo "!! inventaire après nettoyage IMPOSSIBLE"; return 1; }
  [ -z "$inv" ] || { echo "!! restes après nettoyage :"; sed 's/^/!!   /' <<<"$inv"; return 1; }
  [ $r = 0 ] && echo "!! nettoyage d'urgence vérifié : aucune ressource $p restante"
  return $r
}

# qa_anon_manifest HÔTE/DÉPÔT@DIGEST : le manifeste est lisible SANS identifiants (jeton anonyme
# demandé au « realm » annoncé par le registre). Code 0 seulement sur HTTP 200 ; toute autre
# réponse, y compris une erreur réseau, est un échec (fail-closed).
qa_anon_manifest() {
  local ref=$1 host path dig ch realm service tok code
  host=${ref%%/*}; path=${ref#*/}; dig=${path##*@}; path=${path%@*}
  ch=$(curl -s -o /dev/null -D - --max-time 10 "https://$host/v2/" | tr -d '\r' | grep -i '^www-authenticate:') || { echo "pas de défi d'authentification de $host"; return 1; }
  realm=$(sed -nE 's/.*realm="([^"]+)".*/\1/p' <<<"$ch"); service=$(sed -nE 's/.*service="([^"]+)".*/\1/p' <<<"$ch")
  tok=$(curl -s --max-time 10 -G "$realm" --data-urlencode "service=$service" --data-urlencode "scope=repository:$path:pull" | jq -r '.token // empty') || return 1
  [ -n "$tok" ] || { echo "aucun jeton anonyme délivré pour $path"; return 1; }
  code=$(curl -s -o /dev/null -w '%{http_code}' --max-time 10 -H "Authorization: Bearer $tok" \
    -H 'Accept: application/vnd.oci.image.manifest.v1+json, application/vnd.oci.image.index.v1+json, application/vnd.docker.distribution.manifest.v2+json' \
    "https://$host/v2/$path/manifests/$dig")
  echo "tirage anonyme $host/$path@$dig : HTTP $code"; [ "$code" = 200 ]
}
