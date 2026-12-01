#!/usr/bin/env bash
# Tests négatifs CIBLÉS de la seconde revue (PR #5) : propagation des erreurs du préflight du pilote,
# nettoyage d'urgence et propriété des ressources, absence de destruction après un refus,
# contrôles d'isolation qui distinguent erreur d'outillage et résultat attendu.
#
# Usage : qualification/lot-a/tests/garde-fous.sh CHECKOUT_DU_JEU [DOSSIER_SORTIE]
# Moteur isolé exigé (DOCKER_HOST du moteur-isole.sh). Quelques cas visent EXPRÈS le moteur de
# l'hôte (refus attendu) : ils n'y font que des lectures, sauf G8 qui crée puis supprime un volume
# préfixé infal105-qa-mg<id>-data (jamais touché par autre chose que ce test).
set -uo pipefail
kit=$(cd "$(dirname "$0")/../../.." && pwd)
. "$kit/qualification/lib/qa-lib.sh"
. "$kit/qualification/lot-a/tests/lib-tests.sh"
game=$(cd "${1:?usage: garde-fous.sh CHECKOUT_DU_JEU [SORTIE]}" && pwd)
out=$(mkdir -p "${2:-$kit/qualification/lot-a/logs/garde-fous}" && cd "${2:-$kit/qualification/lot-a/logs/garde-fous}" && pwd)
R=$(openssl rand -hex 3)
tmp="$kit/qualification/lot-a/work/gf-$R"; mkdir -p "$tmp"; chmod 700 "$kit/qualification/lot-a/work" "$tmp"
results="$out/results.tsv"; printf 'n\tcas\tattendu\tstatut\tjournal\n' > "$results"
n=0 failed=0 SUITE_OK=0
[ -n "${DOCKER_HOST:-}" ] || { echo "DOCKER_HOST du moteur isolé requis"; exit 1; }
ISO=$DOCKER_HOST
hote() ( unset DOCKER_HOST DOCKER_TLS_VERIFY DOCKER_CERT_PATH; "$@" )   # moteur de l'hôte (partagé)
PG=$(node "$kit/oci/lock.mjs" env | sed -n 's/^POSTGRES_IMAGE=//p'); CADDY=$(node "$kit/oci/lock.mjs" env | sed -n 's/^CADDY_IMAGE=//p')
PREFIXES=("infal105-inv-g1$R" "infal105-inv-g2$R" "infal105-qa-g4$R" "infal105-qa-g6$R" "infal105-qa-tout-$R" "gf-$R")

# Préflight AVANT tout piège : refus = aucune mutation.
pf() {
  ( qa_kit_clean "$kit" qualification/lib 'qualification/lot-a/*.sh' qualification/lot-a/tests oci guildops.lock.json ) || return 1
  ( qa_engine_check ) || return 1
  local p; for p in "${PREFIXES[@]}"; do ( qa_assert_absent "$p" ) || return 1; done
  ( hote qa_assert_absent "infal105-qa-mg$R" ) || return 1
}
if ! pf > "$out/00-preflight.log" 2>&1; then cat "$out/00-preflight.log"; rm -rf "$tmp"; echo "RÉSULTAT GARDE-FOUS : ÉCHEC (préflight refusé, aucune mutation)"; exit 1; fi
cat "$out/00-preflight.log"
cleanup() {
  local clean=1 p left
  [ -f "$tmp/crees" ] && { tac "$tmp/crees" > "$tmp/crees.inv"; tac_crees="$tmp/crees.inv" detruire_crees "$R" || clean=0; }
  for p in "${PREFIXES[@]}"; do left=$(qa_resources "$p") || { clean=0; continue; }; [ -z "$left" ] || { echo "!! restes $p : $left"; clean=0; }; done
  left=$(hote qa_resources "infal105-qa-mg$R") || clean=0; [ -z "${left:-}" ] || { echo "!! restes hôte : $left"; clean=0; }
  rm -rf "$tmp"
  echo; column -t -s $'\t' "$results"
  if [ "$SUITE_OK" = 1 ] && [ "$failed" = 0 ] && [ "$n" -gt 0 ] && [ $clean = 1 ]; then echo "RÉSULTAT GARDE-FOUS : TOUS LES DÉFAUTS DÉTECTÉS ($n cas, nettoyage vérifié)"
  else echo "RÉSULTAT GARDE-FOUS : ÉCHEC ($failed non conforme(s) sur $n ; suite $([ "$SUITE_OK" = 1 ] && echo complète || echo INCOMPLÈTE) ; nettoyage $([ $clean = 1 ] && echo vérifié || echo EN ÉCHEC))"; exit 1; fi
}
trap cleanup EXIT
# Instantané en lecture seule d'un moteur (identifiants, pas de libellés d'état qui varient).
instantane() { "$@" docker ps -aq --no-trunc | sort; "$@" docker volume ls -q | sort; "$@" docker network ls -q --no-trunc | sort; }

# ------------------------------------------------------------------------------------------
# G1. Pilote : checkout non conforme. Avant correction, `(set -e; check-checkout; …; qa_assert_absent) || …`
#     masquait l'échec (errexit inactif sous ||) : le pilote continuait.
g1() {
  git clone -q --no-checkout --shared "$game" "$tmp/jeu-parent" && git -C "$tmp/jeu-parent" checkout -q --detach "$(git -C "$game" rev-parse HEAD)^" || return 1
  INFAL105_RUN_ID=g1$R doit_echouer "pilote, mauvais SHA" "KO +commit.*|checkout du jeu non conforme" "$kit/qualification/lot-a/qualif-pilote-invariant.sh" "$tmp/jeu-parent" || return 1
  aucune_ressource "infal105-inv-g1$R"
}
cas pilote-mauvais-sha "refus préflight, 0 ressource" g1

# G2. Pilote : GUILDOPS_IMAGE hérité (révision b du verrou, puis référence hors verrou)
g2() {
  local b; b=$(node "$kit/oci/lock.mjs" env | sed -n 's/^GUILDOPS_IMAGE_B=//p')
  GUILDOPS_IMAGE=$b INFAL105_RUN_ID=g2$R doit_echouer "pilote, révision b héritée" "GUILDOPS_IMAGE hérité" "$kit/qualification/lot-a/qualif-pilote-invariant.sh" "$game" || return 1
  GUILDOPS_IMAGE=127.0.0.1:5105/autre/depot@sha256:$(printf 'f%.0s' {1..64}) INFAL105_RUN_ID=g2$R \
    doit_echouer "pilote, référence hors verrou" "∉ verrou.*|GUILDOPS_IMAGE hérité" "$kit/qualification/lot-a/qualif-pilote-invariant.sh" "$game" || return 1
  aucune_ressource "infal105-inv-g2$R"
}
cas pilote-image-heritee "refus préflight, 0 ressource" g2

# G3. Refus de moteur (moteur de l'hôte, non isolé) : recette, pilote et suite d'outillage
#     s'arrêtent SANS aucune mutation du moteur refusé (instantané identique avant/après).
g3() {
  hote instantane > "$tmp/avant.txt" || return 1
  hote doit_echouer "recette sur moteur non isolé" "moteur non isolé" "$kit/qualification/lot-a/recette.sh" "$game" "$tmp/out-g3" || return 1
  hote doit_echouer "pilote sur moteur non isolé" "moteur non isolé" "$kit/qualification/lot-a/qualif-pilote-invariant.sh" "$game" || return 1
  hote doit_echouer "suite d'outillage sur moteur non isolé" "moteur non isolé.*|préflight refusé" "$kit/qualification/lot-a/tests/outillage.sh" "$game" "$tmp/out-g3t" || return 1
  hote instantane > "$tmp/apres.txt" || return 1
  diff "$tmp/avant.txt" "$tmp/apres.txt" && echo "moteur refusé : $(wc -l < "$tmp/avant.txt") identifiants inchangés (aucune mutation)"
}
cas refus-moteur-sans-mutation "refus, instantané identique" g3

# G4. Suite d'outillage : ressource homonyme préexistante (identifiant de suite imposé) -> refus au
#     préflight, AUCUNE destruction (avant correction, le piège détruisait sans préflight).
g4() {
  local vol="infal105-qa-tout-${R}_guildops-data"
  cree volume "$vol"; docker volume create --label infal105.tout="$R" "$vol" >/dev/null || return 1
  docker run --rm -v "$vol:/d" "$PG" sh -c 'echo temoin > /d/temoin' || return 1
  INFAL105_TOUT_ID=$R doit_echouer "suite, homonyme préexistant" "préflight refusé" "$kit/qualification/lot-a/tests/outillage.sh" "$game" "$tmp/out-g4" || return 1
  [ "$(docker run --rm -v "$vol:/d" "$PG" cat /d/temoin)" = temoin ] && echo "volume homonyme et son contenu conservés"
}
cas suite-homonyme-preexistant "refus, volume intact" g4

# G5. Nettoyage d'urgence (qa_emergency_cleanup) : inventaire impossible, propriété, échec de commande
g5() {
  local P5="infal105-qa-g4$R" vol="infal105-qa-g4${R}_donnees"
  # a) moteur injoignable : jamais « rien à nettoyer »
  DOCKER_HOST=tcp://127.0.0.1:1 DOCKER_TLS_VERIFY= doit_echouer "inventaire impossible" "IMPOSSIBLE" qa_emergency_cleanup "$P5" g4run "$P5" true || return 1
  # b) ressource au nom du run mais NON possédée (volume sans projet du run) : aucune destruction
  cree volume "$vol"; docker volume create --label infal105.tout="$R" "$vol" >/dev/null || return 1
  doit_echouer "propriété non établie" "AUCUNE destruction" qa_emergency_cleanup "$P5" g4run "$P5" "detruire_tout" || return 1
  docker volume inspect "$vol" >/dev/null && echo "volume non possédé conservé" || return 1
  docker volume rm "$vol" >/dev/null || return 1
  # c) ressources possédées (conteneur étiqueté infal105.run) mais commande de destruction en échec
  cree conteneur "$P5-c"; docker run -d --name "$P5-c" --label infal105.run=g4run --label infal105.tout="$R" "$PG" sleep 300 >/dev/null || return 1
  doit_echouer "commande en échec" "commande de destruction en échec|restes après nettoyage" qa_emergency_cleanup "$P5" g4run "$P5" false || return 1
  # d) contrôle positif : possédées + commande exacte -> détruit et vérifié
  rm_c() { docker rm -f "$P5-c" >/dev/null; }
  doit_reussir "nettoyage possédé" qa_emergency_cleanup "$P5" g4run "$P5" rm_c
}
detruire_tout() { echo "NE DOIT PAS ÊTRE APPELÉE"; return 1; }
cas nettoyage-urgence-garde-fous "inventaire/propriété/échec détectés" g5

# G6. Recette interrompue (SIGTERM après le démarrage de la pile QA) : le nettoyage d'urgence
#     reprend les commandes exactes du run, vérifie l'absence, et le verdict reste FAIL.
g6() {
  local run=g6$R o="$tmp/out-g6" rc=0
  INFAL105_RUN_ID=$run "$kit/qualification/lot-a/recette.sh" "$game" "$o" > "$tmp/g6.console" 2>&1 & local pid=$!
  for _ in $(seq 300); do grep -q $'\tcompose-up\tPASS' "$o/results.tsv" 2>/dev/null && break; kill -0 $pid 2>/dev/null || break; sleep 1; done
  grep -q $'\tcompose-up\tPASS' "$o/results.tsv" || { cat "$tmp/g6.console"; kill $pid 2>/dev/null; return 1; }
  echo "pile infal105-qa-$run démarrée : $(qa_resources "infal105-qa-$run" | wc -l) ressource(s) ; interruption"
  kill -TERM $pid; wait $pid || rc=$?
  sed 's/^/    | /' "$tmp/g6.console" | tail -12
  [ $rc != 0 ] && grep -q 'RÉSULTAT : FAIL' "$tmp/g6.console" && grep -q "nettoyage d'urgence vérifié" "$tmp/g6.console" || { echo "ÉCART : rc=$rc ou verdict/nettoyage absent"; return 1; }
  aucune_ressource "infal105-qa-$run"
}
cas recette-interrompue "nettoyage d'urgence vérifié, FAIL" g6

# G7. Contrôles d'isolation : une erreur de docker exec ne prouve JAMAIS l'isolation
g7() {
  local c="gf-$R"
  cree conteneur "$c-ponte"; docker run -d --name "$c-ponte" --label infal105.tout="$R" "$PG" sleep 300 >/dev/null || return 1
  cree conteneur "$c-isole"; docker run -d --name "$c-isole" --label infal105.tout="$R" --network none "$PG" sleep 300 >/dev/null || return 1
  cree conteneur "$c-ro"; docker run -d --name "$c-ro" --label infal105.tout="$R" --read-only --network none "$PG" sleep 300 >/dev/null || return 1
  cree conteneur "$c-sansbash"; docker run -d --name "$c-sansbash" --label infal105.tout="$R" --network none "$CADDY" sleep 300 >/dev/null || return 1
  # Sortie réseau
  doit_echouer "exec : conteneur absent" "erreur d'outillage" qa_no_egress docker exec "$c-absent" || return 1
  doit_echouer "exec : moteur injoignable" "erreur d'outillage" qa_no_egress env DOCKER_HOST=tcp://127.0.0.1:1 DOCKER_TLS_VERIFY= docker exec "$c-isole" || return 1
  doit_echouer "exec : commande en échec" "erreur d'outillage" qa_no_egress false || return 1
  doit_echouer "exec : bash absent (image alpine)" "erreur d'outillage" qa_no_egress docker exec "$c-sansbash" || return 1
  if docker exec "$c-ponte" bash -c 'timeout 3 bash -c "</dev/tcp/1.1.1.1/443"' 2>/dev/null; then
    doit_echouer "sortie réseau réelle" "sortie réseau POSSIBLE" qa_no_egress docker exec "$c-ponte" || return 1
  else echo "NOTE : le moteur isolé n'a pas de sortie Internet ; cas « sortie réelle » non démontrable ici"; fi
  doit_reussir "réseau none (positif)" qa_no_egress docker exec "$c-isole" || return 1
  # Rootfs en lecture seule
  doit_echouer "ro : conteneur absent" "erreur d'outillage" qa_readonly_fs / docker exec "$c-absent" || return 1
  doit_echouer "ro : rootfs inscriptible" "INSCRIPTIBLE" qa_readonly_fs / docker exec "$c-ponte" || return 1
  doit_reussir "ro : --read-only (positif)" qa_readonly_fs / docker exec "$c-ro"
}
cas isolation-erreur-outillage "erreur exec ≠ isolation" g7

# G8. moteur-isole.sh down : homonyme non possédé conservé (moteur de l'hôte, nom de test dédié)
g8() {
  local M="infal105-qa-mg$R"
  hote docker volume create "$M-data" >/dev/null || return 1
  INFAL105_MOTEUR="$M" hote doit_echouer "down, sans identifiant d'instance" "propriété non établie" "$kit/qualification/lot-a/moteur-isole.sh" down || { hote docker volume rm "$M-data" >/dev/null; return 1; }
  mkdir -p "$kit/qualification/lot-a/work/mg$R" && echo autre-instance > "$kit/qualification/lot-a/work/mg$R/instance"
  INFAL105_MOTEUR="$M" hote doit_echouer "down, autre instance" "non possédé|AUCUNE destruction" "$kit/qualification/lot-a/moteur-isole.sh" down; local r=$?
  hote docker volume inspect "$M-data" >/dev/null && echo "volume homonyme conservé" || r=1
  rm -rf "$kit/qualification/lot-a/work/mg$R"; hote docker volume rm "$M-data" >/dev/null || r=1
  return $r
}
cas moteur-isole-homonyme "down refusé, volume conservé" g8

SUITE_OK=1
[ $failed = 0 ]
