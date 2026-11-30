#!/usr/bin/env bash
# Tests NÉGATIFS de l'outillage de qualification (revue PR #5) : chaque défaut injecté DOIT être
# détecté, avec le bon motif, sans aucun PASS trompeur. Chaque cas est précédé, quand c'est utile,
# d'un contrôle positif qui prouve que l'outil fonctionne (l'échec n'est pas dû à l'outillage).
#
# Usage : qualification/lot-a/tests/outillage.sh CHECKOUT_DU_JEU [DOSSIER_SORTIE]
# Moteur isolé exigé (qualification/lot-a/moteur-isole.sh) ; port 127.0.0.1:18107 relayé.
# Ressources : préfixes infal105-qa-t<run>* (recettes refusées), infal105-qa-tout-<run> (pile de
# test). Le registre de labo reçoit un dépôt de test infal105/test-sans-provenance.
set -uo pipefail
kit=$(cd "$(dirname "$0")/../../.." && pwd)
. "$kit/qualification/lib/qa-lib.sh"
. "$kit/qualification/lot-a/tests/lib-tests.sh"
game=$(cd "${1:?usage: outillage.sh CHECKOUT_DU_JEU [SORTIE]}" && pwd)
out=$(mkdir -p "${2:-$kit/qualification/lot-a/logs/outillage}" && cd "${2:-$kit/qualification/lot-a/logs/outillage}" && pwd)
R=${INFAL105_TOUT_ID:-$(openssl rand -hex 3)}
[[ "$R" =~ ^[a-z0-9]{6}$ ]] || { echo "INFAL105_TOUT_ID invalide (6 caractères a-z0-9)"; exit 2; }
tmp="$kit/qualification/lot-a/work/tout-$R"; mkdir -p "$tmp"; chmod 700 "$kit/qualification/lot-a/work" "$tmp"
results="$out/results.tsv"; printf 'n\tcas\tattendu\tstatut\tjournal\n' > "$results"
n=0 failed=0 SUITE_OK=0
STACK=infal105-qa-tout-$R
PREFIXES=("infal105-qa-t1$R" "infal105-qa-t9$R" "infal105-qa-t2${R}a" "infal105-qa-t2${R}b" "$STACK" "intrus-$R" "orphelin-t2$R")
STACK_CREEE=0
# Nettoyage : uniquement après un préflight réussi ; uniquement les ressources ENREGISTRÉES et
# possédées (étiquette infal105.tout=R, projet Compose de la pile) ; commandes exactes ; absence
# vérifiée. Un nettoyage en échec rend la suite rouge.
cleanup() {
  local clean=1 p left
  if [ "$STACK_CREEE" = 1 ]; then
    left=$(qa_resources "$STACK") || { echo "!! inventaire $STACK impossible"; clean=0; }
    if [ $clean = 1 ] && [ -n "$left" ]; then
      if grep -Ev "	$STACK\$" <<<"$left" | grep -q .; then echo "!! ressources « $STACK » hors projet : $(tr '\n' ';' <<<"$left")"; fi
      "${S[@]}" down -v --remove-orphans >/dev/null 2>&1 || { echo "!! down de la pile de test en échec"; clean=0; }
    fi
  fi
  [ -f "$tmp/crees" ] && { tac "$tmp/crees" > "$tmp/crees.inv"; tac_crees="$tmp/crees.inv" detruire_crees "$R" || clean=0; }
  for p in "${PREFIXES[@]}"; do
    left=$(qa_resources "$p") || { echo "!! inventaire $p impossible"; clean=0; continue; }
    [ -z "$left" ] || { echo "!! restes « $p » : $(tr '\n' ';' <<<"$left")"; clean=0; }
  done
  rm -rf "$tmp"
  echo; column -t -s $'\t' "$results"
  [ $clean = 1 ] && echo "nettoyage de la suite vérifié : aucune ressource restante" || echo "NETTOYAGE DE LA SUITE EN ÉCHEC"
  # Verdict positif seulement si la suite est allée à son terme, sans écart, nettoyage compris.
  if [ "$SUITE_OK" = 1 ] && [ "$failed" = 0 ] && [ "$n" -gt 0 ] && [ $clean = 1 ]; then echo "RÉSULTAT OUTILLAGE : TOUS LES DÉFAUTS DÉTECTÉS ($n cas)"
  else echo "RÉSULTAT OUTILLAGE : ÉCHEC ($failed cas non conforme(s) sur $n exécuté(s) ; suite $([ "$SUITE_OK" = 1 ] && echo complète || echo INCOMPLÈTE) ; nettoyage $([ $clean = 1 ] && echo vérifié || echo EN ÉCHEC))"; exit 1; fi
}

# Préflight de la suite : AVANT tout piège de nettoyage. Refus = arrêt sans aucune mutation.
suite_preflight() {
  ( qa_kit_clean "$kit" qualification/lib 'qualification/lot-a/*.sh' qualification/lot-a/tests oci guildops.lock.json ) || return 1
  ( qa_engine_check ) || return 1
  local p; for p in "${PREFIXES[@]}"; do ( qa_assert_absent "$p" ) || return 1; done
}
if ! suite_preflight > "$out/00-preflight.log" 2>&1; then
  cat "$out/00-preflight.log"; rm -rf "$tmp"
  echo "RÉSULTAT OUTILLAGE : ÉCHEC (préflight refusé : aucune ressource créée ni détruite)"; exit 1
fi
cat "$out/00-preflight.log"
trap cleanup EXIT

# ------------------------------------------------------------------------------------------
# 1. Mauvais SHA applicatif : arrêt au préflight, aucune ressource créée ni détruite
t_mauvais_sha() {
  git clone -q --no-checkout --shared "$game" "$tmp/jeu-mauvais-sha" && git -C "$tmp/jeu-mauvais-sha" checkout -q --detach "$(git -C "$game" rev-parse HEAD)^" || return 1
  echo "checkout de test : $(git -C "$tmp/jeu-mauvais-sha" rev-parse HEAD) (parent du SHA épinglé)"
  INFAL105_RUN_ID=t1$R doit_echouer "mauvais SHA" 'KO +commit' "$kit/qualification/lot-a/recette.sh" "$tmp/jeu-mauvais-sha" "$tmp/out-t1" || return 1
  grep -q $'^1\tpreflight\tFAIL' "$tmp/out-t1/results.tsv" && [ "$(wc -l < "$tmp/out-t1/results.tsv")" = 2 ] && echo "results.tsv : préflight FAIL, aucune autre étape exécutée" || return 1
  aucune_ressource "infal105-qa-t1$R"
}
cas mauvais-sha-applicatif "arrêt préflight, 0 ressource" t_mauvais_sha

# 1b. Référence applicative hors verrou (GUILDOPS_IMAGE arbitraire)
t_ref_hors_verrou() {
  GUILDOPS_IMAGE=127.0.0.1:5105/infal105/guildops-mmo@sha256:$(printf '0%.0s' {1..64}) INFAL105_RUN_ID=t9$R \
    doit_echouer "GUILDOPS_IMAGE arbitraire" 'hors verrou' "$kit/qualification/lot-a/recette.sh" "$game" "$tmp/out-t9" || return 1
  aucune_ressource "infal105-qa-t9$R"
}
cas reference-hors-verrou "arrêt préflight" t_ref_hors_verrou

# ------------------------------------------------------------------------------------------
# 2. Volume (et réseau) préexistants : refus, et la ressource étrangère n'est PAS détruite
t_volume_preexistant() {
  local run=t2${R}a vol="infal105-qa-t2${R}a_guildops-data"
  cree volume "$vol"; docker volume create --label infal105.tout="$R" "$vol" >/dev/null || return 1
  docker run --rm -v "$vol:/d" "$(node "$kit/oci/lock.mjs" env | sed -n 's/^POSTGRES_IMAGE=//p')" sh -c 'echo donnees-etrangeres > /d/temoin' || return 1
  INFAL105_RUN_ID=$run doit_echouer "volume préexistant" "ressources « infal105-qa-$run » présentes.*$vol" "$kit/qualification/lot-a/recette.sh" "$game" "$tmp/out-t2" || return 1
  docker volume inspect "$vol" >/dev/null && echo "volume étranger conservé : $vol" || { echo "ÉCART : volume détruit"; return 1; }
  # Réseau orphelin rattaché au projet par son label (nom différent) : détecté aussi.
  cree reseau "orphelin-t2$R"; docker network create --label infal105.tout="$R" --label com.docker.compose.project="infal105-qa-t2${R}b" "orphelin-t2$R" >/dev/null || return 1
  INFAL105_RUN_ID=t2${R}b doit_echouer "réseau orphelin étiqueté" "orphelin-t2$R" "$kit/qualification/lot-a/recette.sh" "$game" "$tmp/out-t2b" || return 1
  docker network inspect "orphelin-t2$R" >/dev/null && echo "réseau étranger conservé" || return 1
}
cas volume-preexistant "refus préflight, volume conservé" t_volume_preexistant

# ------------------------------------------------------------------------------------------
# Pile de test (jeu épinglé, artefact a) pour les assertions d'intégrité, de récompense et de nettoyage
pw=$(openssl rand -hex 16)
( umask 077; printf 'POSTGRES_PASSWORD=%s\nAPP_PORT=18107\n' "$pw" > "$tmp/s.env"; node "$kit/oci/lock.mjs" env > "$tmp/images.env" )
S=(docker compose -p "$STACK" --env-file "$tmp/s.env" --env-file "$tmp/images.env" -f "$game/compose.yaml" -f "$kit/oci/compose.pinned.yaml")
psql_s() { "${S[@]}" exec -T db psql -U guildops -d guildops "$@"; }
SQL="$game/scripts/integrity.sql"
printf 'Authorization: Bearer demo-token-termine\n' > "$tmp/demo.hdr"; printf 'Authorization: Bearer jeton-inconnu\n' > "$tmp/bad.hdr"
STACK_CREEE=1
pile() { qa_assert_absent "$STACK" && "${S[@]}" up -d --wait && "${S[@]}" exec -T app node src/seed.mjs --yes; }
cas pile-de-test "pile saine (contrôle positif)" doit_reussir "pile de test" pile

# 3. Différence d'intégrité
t_diff_integrite() {
  doit_reussir "relevé source" qa_integrity_snapshot "$SQL" "$tmp/i1.txt" psql_s || return 1
  doit_reussir "second relevé" qa_integrity_snapshot "$SQL" "$tmp/i2.txt" psql_s || return 1
  doit_reussir "relevés identiques -> same" qa_integrity_compare same "$tmp/i1.txt" "$tmp/i2.txt" || return 1
  local row="item_id = 'badge-guilde' AND player_id = '00000000-0000-4000-8000-000000000003'"
  psql_s -X -v ON_ERROR_STOP=1 -c "UPDATE inventory SET quantity = quantity + 1 WHERE $row" | grep -qx 'UPDATE 1' || return 1
  qa_integrity_snapshot "$SQL" "$tmp/i3.txt" psql_s >/dev/null || return 1
  doit_echouer "diff non vide en nominal" "différence d'intégrité" qa_integrity_compare same "$tmp/i1.txt" "$tmp/i3.txt" || return 1
  doit_echouer "contrôle négatif sans altération" "altération NON détectée" qa_integrity_compare differ "$tmp/i1.txt" "$tmp/i2.txt" || return 1
  # Retour à l'état initial (isolement des cas suivants), vérifié par le relevé lui-même.
  psql_s -X -v ON_ERROR_STOP=1 -c "UPDATE inventory SET quantity = quantity - 1 WHERE $row" | grep -qx 'UPDATE 1' || return 1
  qa_integrity_snapshot "$SQL" "$tmp/i4.txt" psql_s >/dev/null && doit_reussir "état initial rétabli" qa_integrity_compare same "$tmp/i1.txt" "$tmp/i4.txt"
}
cas difference-integrite "FAIL nominal ; négatif aveugle refusé" t_diff_integrite

# 4. Erreur d'exécution du contrôle d'intégrité (jamais prise pour une altération détectée)
t_erreur_integrite() {
  { cat "$SQL"; echo "SELECT 1/0;"; } > "$tmp/err.sql"
  doit_echouer "SQL en erreur" "ERREUR d'exécution" qa_integrity_snapshot "$tmp/err.sql" "$tmp/e1.txt" psql_s || return 1
  doit_echouer "base inexistante" "ERREUR d'exécution" qa_integrity_snapshot "$SQL" "$tmp/e2.txt" "${S[@]}" exec -T db psql -U guildops -d base_absente || return 1
  head -9 "$SQL" > "$tmp/court.sql"; echo "COMMIT;" >> "$tmp/court.sql"
  doit_echouer "relevé incomplet" "rubrique .* absente" qa_integrity_snapshot "$tmp/court.sql" "$tmp/e3.txt" psql_s || return 1
  doit_echouer "relevé manquant -> pas un « différent »" "comparaison impossible" qa_integrity_compare differ "$tmp/i1.txt" "$tmp/absent.txt" || return 1
  cp "$tmp/i1.txt" "$tmp/illisible.txt"; chmod 000 "$tmp/illisible.txt"
  doit_echouer "diff rc=2 -> pas un « différent »" "diff en erreur \(rc=2\)" qa_integrity_compare differ "$tmp/i1.txt" "$tmp/illisible.txt"
}
cas erreur-controle-integrite "FAIL, jamais « altération détectée »" t_erreur_integrite

# 5. Récompense restaurée incorrecte (et identité, et lecture refusée)
t_recompense() {
  local U=http://127.0.0.1:18107
  doit_reussir "état source" qa_player_state $U "$tmp/demo.hdr" "$tmp/p1.json" || return 1
  doit_reussir "même état -> identique" qa_player_compare "$tmp/p1.json" "$tmp/p1.json" badge-guilde 1 || return 1
  psql_s -X -v ON_ERROR_STOP=1 -c "UPDATE inventory SET quantity = 2 WHERE item_id = 'badge-guilde' AND player_id = '00000000-0000-4000-8000-000000000003'" | grep -qx 'UPDATE 1' || return 1
  qa_player_state $U "$tmp/demo.hdr" "$tmp/p2.json" >/dev/null || return 1
  doit_echouer "badge restauré = 2" "récompense badge-guilde \(restaurée\) : attendu « 1 », obtenu « 2 »" qa_player_compare "$tmp/p1.json" "$tmp/p2.json" badge-guilde 1 || return 1
  psql_s -X -v ON_ERROR_STOP=1 -c "UPDATE inventory SET quantity = 1 WHERE item_id = 'badge-guilde' AND player_id = '00000000-0000-4000-8000-000000000003'; UPDATE players SET name = 'Autre' WHERE id = '00000000-0000-4000-8000-000000000003'" >/dev/null || return 1
  qa_player_state $U "$tmp/demo.hdr" "$tmp/p3.json" >/dev/null || return 1
  doit_echouer "identité différente, badge correct" "état restauré différent de la source" qa_player_compare "$tmp/p1.json" "$tmp/p3.json" badge-guilde 1 || return 1
  doit_echouer "lecture refusée (401)" "profil illisible" qa_player_state $U "$tmp/bad.hdr" "$tmp/p4.json"
}
cas recompense-restauree-incorrecte "FAIL sur badge, identité, 401" t_recompense

# ------------------------------------------------------------------------------------------
# 7. Attestation de provenance absente (et registre injoignable)
t_provenance() {
  local repo=127.0.0.1:5105/infal105/test-sans-provenance man
  man=$(jq -r '.application.revisions.a.manifest_digest_linux_amd64' "$kit/guildops.lock.json")
  # Index contenant le SEUL manifeste amd64 qualifié, sans attestation (mêmes calques, même config).
  docker buildx imagetools create -t "$repo:t7" "127.0.0.1:5105/infal105/guildops-mmo@$man" >/dev/null 2>&1 || return 1
  local idx; idx=$(docker buildx imagetools inspect "$repo:t7" --format '{{json .Manifest}}' | jq -r .digest)
  docker buildx imagetools inspect "$repo@$idx" --raw | jq -c '{mediaType, manifests: [.manifests[] | {digest, platform, annotations}]}'
  mkdir -p "$tmp/kit7" && cp -r "$kit/oci" "$tmp/kit7/" || return 1
  jq --arg i "$idx" '.application.revisions.a.index_digest = $i' "$kit/guildops.lock.json" > "$tmp/kit7/guildops.lock.json"
  doit_reussir "verrou de référence -> PASS" "$kit/oci/verify-image.sh" a || return 1
  doit_echouer "index sans attestation" "provenance absente" "$tmp/kit7/oci/verify-image.sh" a --repo "$repo" || return 1
  # Registre / index injoignable : KO ; avec --degrade-local : DEGRADE (rc=3), jamais PASS.
  jq '.application.revisions.a.index_digest = "sha256:'"$(printf '0%.0s' {1..64})"'"' "$kit/guildops.lock.json" > "$tmp/kit7/guildops.lock.json"
  doit_echouer "index injoignable" "injoignable" "$tmp/kit7/oci/verify-image.sh" a --no-pull || return 1
  local o rc=0; o=$("$tmp/kit7/oci/verify-image.sh" a --no-pull --degrade-local 2>&1) || rc=$?; echo "$o" | sed 's/^/    | /'
  [ $rc = 3 ] && grep -q '^VERDICT DEGRADE' <<<"$o" && ! grep -q 'VERDICT PASS' <<<"$o" && echo "DÉTECTÉ [mode dégradé] : rc=3, VERDICT DEGRADE (non qualifiant)"
}
cas provenance-absente "KO ; dégradé ≠ PASS" t_provenance

# ------------------------------------------------------------------------------------------
# 8. Deux cibles identiques (pilote d'invariant) et garde-fous associés
t_cibles() {
  local D=(node "$kit/qualification/lib/invariant.mjs")
  doit_echouer "même URL" "même URL" "${D[@]}" concurrent --target a=http://127.0.0.1:18107 --target b=http://127.0.0.1:18107 || return 1
  doit_echouer "même adresse:port, noms d'hôte différents" "même adresse et le même port" "${D[@]}" concurrent --target a=http://localhost:18107 --target b=http://127.0.0.1:18107 || return 1
  doit_echouer "même nom" "noms de cibles en double" "${D[@]}" concurrent --target a=http://127.0.0.1:18107 --target a=http://127.0.0.2:18107 || return 1
  doit_echouer "URL avec chemin" "origine seule" "${D[@]}" verify --target a=http://127.0.0.1:18107/x --state "$tmp/none.json" || return 1
  doit_echouer "protocole non http" "protocole" "${D[@]}" verify --target a=file:///etc/passwd --state "$tmp/none.json" || return 1
  : > "$tmp/existe.json"
  doit_echouer "fichier d'état existant" "déjà présent" "${D[@]}" setup --target a=http://127.0.0.1:18107 --state "$tmp/existe.json" || return 1
  # Redirection : jamais suivie (le jeton ne part pas ailleurs), comptée en échec
  node -e "require('http').createServer((q,s)=>{s.writeHead(302,{location:'http://127.0.0.1:18107'+q.url});s.end()}).listen(18199,'127.0.0.1')" & local pid=$!
  sleep 1
  doit_reussir "setup réel" "${D[@]}" setup --target a=http://127.0.0.1:18107 --state "$tmp/etat8.json" || { kill $pid; return 1; }
  doit_echouer "cible qui redirige" '"status":302' "${D[@]}" verify --target r=http://127.0.0.1:18199 --state "$tmp/etat8.json"; local r=$?
  kill $pid; return $r
}
cas deux-cibles-identiques "refus (code 2) avant tout appel" t_cibles

# 6. Échec de nettoyage
t_nettoyage() {
  # a) un conteneur étranger au projet retient le volume : « down -v » ne peut pas tout supprimer
  cree conteneur "intrus-$R"; docker run -d --name "intrus-$R" --label infal105.tout="$R" -v "${STACK}_guildops-data:/d" "$(sed -n 's/^POSTGRES_IMAGE=//p' "$tmp/images.env")" sleep 600 >/dev/null || return 1
  doit_echouer "volume retenu" "restes « $STACK ».*${STACK}_guildops-data|destruction « $STACK »" qa_destroy "$STACK" "${S[@]}" down -v --remove-orphans || return 1
  # b) commande de destruction en échec alors qu'il ne reste rien
  docker rm -f "intrus-$R" >/dev/null; docker volume rm "${STACK}_guildops-data" >/dev/null || return 1
  doit_reussir "plus aucune ressource" qa_assert_absent "$STACK" || return 1
  doit_echouer "commande en échec" "commande en échec \(rc=1\)" qa_destroy "$STACK" false || return 1
  # c) docker injoignable pendant le contrôle des restes : jamais « aucune ressource »
  DOCKER_HOST=tcp://127.0.0.1:1 DOCKER_TLS_VERIFY= doit_echouer "docker ls en erreur" "docker ps en échec|contrôle des restes impossible" qa_destroy "$STACK" true
}
cas echec-nettoyage "FAIL, restes listés" t_nettoyage

cas pile-de-test-absente "aucune ressource de la pile (contrôle positif)" doit_reussir "absence" qa_assert_absent "$STACK"
SUITE_OK=1
[ $failed = 0 ]
