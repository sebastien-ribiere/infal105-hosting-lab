#!/usr/bin/env bash
# Recette CA-A1 du lot A — rejoue les contrôles EXISTANTS du jeu sur le SHA épinglé,
# avec les images figées par digest (oci/compose.pinned.yaml, oci/hebergeur.pinned.yaml).
# Aucune nouvelle suite métier : tests, smoke, E2E, charge, intégrité et procédures sont ceux du jeu.
#
# Usage : qualification/lot-a/recette.sh CHECKOUT_DU_JEU [DOSSIER_SORTIE]
# Moteur : un moteur ISOLÉ est exigé (dockerd étiqueté infal105.moteur=isole, voir moteur-isole.sh).
#          INFAL105_MOTEUR_PARTAGE=accepte lève ce garde-fou, en le consignant au journal.
# Prérequis : ports 127.0.0.1:{15433,18105,18106,18443} joignables vers le moteur et libres dans
#             celui-ci, artefacts du verrou tirables, Node 22, Chrome, jq, openssl, curl.
#
# Fail-closed :
#  - le préflight (SHA, arbre, lock, référence applicative du verrou, moteur, ports, ressources)
#    doit réussir, sinon arrêt SANS rien créer ni détruire ;
#  - chaque run a un identifiant (INFAL105_RUN_ID, aléatoire par défaut) : ses piles
#    infal105-qa-<run>[-restore|-hebergeur|-testdb] n'existent pas avant (vérifié par nom ET par
#    projet Compose, conteneurs, volumes, réseaux) ; seules elles sont détruites ;
#  - chaque étape s'exécute en sous-shell avec errexit ; ses assertions (qualification/lib/qa-lib.sh)
#    échouent si leur verdict ne peut pas être établi ;
#  - un contrôle en échec n'arrête pas la recette (preuve conservée), le code de sortie si.
set -uo pipefail
kit=$(cd "$(dirname "$0")/../.." && pwd)
. "$kit/qualification/lib/qa-lib.sh"
game=$(cd "${1:?usage: recette.sh CHECKOUT_DU_JEU [SORTIE]}" && pwd)
out=$(mkdir -p "${2:-$kit/qualification/lot-a/logs/recette}" && cd "${2:-$kit/qualification/lot-a/logs/recette}" && pwd)
RUN=${INFAL105_RUN_ID:-$(openssl rand -hex 4)}
[[ "$RUN" =~ ^[a-z0-9]{4,16}$ ]] || { echo "INFAL105_RUN_ID invalide"; exit 2; }
PFX=infal105-qa-$RUN; P_QA=$PFX; P_RS=$PFX-restore; P_HB=$PFX-hebergeur; TESTDB=$PFX-testdb
PORTS=(15433 18105 18106 18443)
work="$kit/qualification/lot-a/work/$RUN"; mkdir -p "$work"; chmod 700 "$kit/qualification/lot-a/work" "$work"
results="$out/results.tsv"; printf 'n\tcontrole\tstatut\tduree_s\tjournal\n' > "$results"
n=0 failed=0 PREFLIGHT_OK=0
step() { # step NOM commande...
  local name=$1; shift; n=$((n+1)); local log; log=$(printf '%02d-%s.log' "$n" "$name"); local t0; t0=$(date +%s)
  echo "== [$n] $name"
  ( cd "$game" || exit 1; set -eo pipefail; "$@" ) > "$out/$log" 2>&1; local rc=$?
  local st=PASS; [ $rc -eq 0 ] || { st="FAIL(rc=$rc)"; failed=$((failed+1)); }
  printf '%s\t%s\t%s\t%s\t%s\n' "$n" "$name" "$st" "$(( $(date +%s)-t0 ))" "$log" >> "$results"
  echo "   -> $st"
}
last_ok() { [ "$(tail -1 "$results" | cut -f3)" = PASS ]; }
# Nettoyage d'urgence : seulement après un préflight réussi (absence initiale prouvée), seulement
# des ressources dont la PROPRIÉTÉ est établie (projet Compose du run ou label infal105.run), avec
# les commandes exactes du run (fichiers, env, cwd) ; retour et absence vérifiés. Un inventaire
# impossible est un échec, jamais « rien à nettoyer ».
destroy_run() { # $1 = inventaire établi ; commandes exactes du run, depuis le checkout du jeu
  local r=0
  ( cd "$game" && hb down -v --remove-orphans ) || { echo "!! down $P_HB en échec"; r=1; }
  ( cd "$game" && rs down -v --remove-orphans ) || { echo "!! down $P_RS en échec"; r=1; }
  ( cd "$game" && qa docker compose down -v --remove-orphans ) || { echo "!! down $P_QA en échec"; r=1; }
  if grep -q $'^conteneur\t'"$TESTDB"$'\t' <<<"$1"; then docker rm -f "$TESTDB" >/dev/null || { echo "!! rm $TESTDB en échec"; r=1; }; fi
  return $r
}
finish() {
  local rc=$?
  if [ "$PREFLIGHT_OK" = 1 ]; then qa_emergency_cleanup "$PFX" "$RUN" "$P_QA $P_RS $P_HB" destroy_run || rc=1; fi
  rm -rf "$work"
  [ -s "$results" ] && { echo; column -t -s $'\t' "$results"; }
  [ "$failed" = 0 ] || rc=1
  echo "RÉSULTAT : $([ "$rc" = 0 ] && echo PASS || echo FAIL) (run $RUN, $failed étape(s) en échec)"
  exit "$rc"
}
trap finish EXIT
trap 'exit 130' INT TERM

# --- Préflight : rien n'est créé ni détruit avant qu'il réussisse ---
SCRIPTS=(qualification/lib qualification/lot-a/recette.sh oci guildops.lock.json)
preflight() {
  echo "date_utc=$(date -u +%FT%TZ) run=$RUN préfixe=$PFX"; uname -srm; . /etc/os-release && echo "os=$PRETTY_NAME"
  for t in docker node npm google-chrome jq openssl curl ss git sha256sum; do command -v $t >/dev/null || qa_die "outil $t absent"; done
  node --version; google-chrome --version; jq --version; openssl version
  qa_kit_clean "$kit" "${SCRIPTS[@]}"
  qa_engine_check
  docker compose version || qa_die "docker compose absent"
  # Source : SHA, arbre propre, package-lock
  node "$kit/oci/lock.mjs" check-checkout "$game" || qa_die "checkout du jeu non conforme au verrou"
  # Références : verrou validé ; l'artefact applicatif DOIT être une référence du verrou
  node "$kit/oci/lock.mjs" env > "$work/images.env" || qa_die "verrou invalide"
  set -a; . "$work/images.env"; set +a
  export GUILDOPS_IMAGE=${GUILDOPS_IMAGE:-$GUILDOPS_IMAGE_A}
  node "$kit/oci/lock.mjs" check-ref "$GUILDOPS_IMAGE" || qa_die "GUILDOPS_IMAGE hors verrou"
  grep -v PASSWORD "$work/images.env"
  # Ports : rien ne les publie dans le moteur ; sur moteur local, libres sur l'hôte
  local pubs; pubs=$(docker ps --format '{{.Names}} {{.Ports}}') || qa_die "docker ps en échec"
  for p in "${PORTS[@]}"; do
    ! grep -Eq ":$p->" <<<"$pubs" || qa_die "port $p déjà publié dans le moteur : $(grep -E ":$p->" <<<"$pubs")"
    if [ -z "${DOCKER_HOST:-}" ]; then ! ss -ltnH "sport = :$p" | grep -q . || qa_die "port $p occupé sur l'hôte"; fi
  done; qa_ok "ports ${PORTS[*]} libres dans le moteur"
  # Ressources du run : aucune ne doit préexister (nom ET projet Compose)
  qa_assert_absent "$PFX"
}
step preflight preflight
last_ok || { sed 's/^/   | /' "$out/01-preflight.log"; echo "préflight en échec : arrêt, aucune ressource créée ni détruite"; exit 1; }
set -a; . "$work/images.env"; set +a; export GUILDOPS_IMAGE=${GUILDOPS_IMAGE:-$GUILDOPS_IMAGE_A}
REV=a; [ "$GUILDOPS_IMAGE" = "${GUILDOPS_IMAGE_B:-}" ] && REV=b
umask 077
printf 'POSTGRES_PASSWORD=%s\nAPP_PORT=18105\n' "$(openssl rand -hex 16)" > "$work/qa.env"
printf 'POSTGRES_PASSWORD=%s\nAPP_PORT=18106\n' "$(openssl rand -hex 16)" > "$work/restore.env"
printf 'POSTGRES_PASSWORD=%s\nPROXY_PORT=18443\n' "$(openssl rand -hex 16)" > "$work/hebergeur.env"
printf 'Authorization: Bearer demo-token-termine\n' > "$work/demo.hdr"
TESTPW=$(openssl rand -hex 16)
QA_FILES="compose.yaml:$kit/oci/compose.pinned.yaml"
# Les scripts du jeu appellent « docker compose » sans -p : on les cible via COMPOSE_*.
qa()  { COMPOSE_PROJECT_NAME=$P_QA COMPOSE_FILE=$QA_FILES COMPOSE_ENV_FILES="$work/qa.env,$work/images.env" "$@"; }
rs()  { docker compose -p "$P_RS" --env-file "$work/restore.env" --env-file "$work/images.env" -f compose.yaml -f "$kit/oci/compose.pinned.yaml" "$@"; }
hb()  { docker compose -p "$P_HB" --env-file "$work/hebergeur.env" --env-file "$work/images.env" -f deploy/hebergeur-local/compose.yaml -f "$kit/oci/hebergeur.pinned.yaml" "$@"; }
PREFLIGHT_OK=1   # wrappers définis : le nettoyage d'urgence reprend les commandes exactes du run

# --- 0. Artefacts du verrou : tirage par digest, plateforme, chaîne et provenance ---
images() {
  for i in "$POSTGRES_IMAGE" "$CADDY_IMAGE"; do
    docker pull -q "$i" >/dev/null
    qa_eq "plateforme $i" linux/amd64 "$(docker image inspect "$i" --format '{{.Os}}/{{.Architecture}}')"
  done
  "$kit/oci/verify-image.sh" "$REV"
}
step artefacts-verrou images
last_ok || { sed 's/^/   | /' "$out/02-artefacts-verrou.log"; echo "artefacts non vérifiés : arrêt"; exit 1; }

# --- 1. npm ci et tests Node + PostgreSQL (aucun ignoré) ---
step npm-ci npm ci --ignore-scripts
testdb() {
  docker run -d --name "$TESTDB" --label infal105.run="$RUN" \
    -e POSTGRES_USER=guildops -e POSTGRES_PASSWORD="$TESTPW" -e POSTGRES_DB=guildops_test \
    -p 127.0.0.1:15433:5432 --health-cmd 'pg_isready -U guildops -d guildops_test' --health-interval 2s "$POSTGRES_IMAGE" >/dev/null
  for _ in $(seq 60); do [ "$(docker inspect -f '{{.State.Health.Status}}' "$TESTDB")" = healthy ] && { qa_ok "$TESTDB saine"; return 0; }; sleep 1; done
  qa_die "$TESTDB non saine"
}
step base-de-test testdb
runtests() {
  local rc=0
  TEST_DATABASE_URL="postgres://guildops:$TESTPW@127.0.0.1:15433/guildops_test" npm test > "$work/test.log" 2>&1 || rc=$?
  cat "$work/test.log"; echo "---"
  grep -E '^(ℹ|#) (tests|pass|fail|skipped) ' "$work/test.log" || qa_die "synthèse des tests introuvable"
  qa_eq "code de sortie npm test" 0 "$rc"
  grep -Eq '^(ℹ|#) fail 0$' "$work/test.log" || qa_die "échecs de tests"
  grep -Eq '^(ℹ|#) skipped 0$' "$work/test.log" || qa_die "tests ignorés"
  grep -Eq '^(ℹ|#) pass [1-9][0-9]*$' "$work/test.log" || qa_die "aucun test réussi"
}
step tests-node-postgres runtests
step syntaxe-client bash -c 'for f in public/app.js public/render/*.js; do node --check "$f" || exit 1; done; echo OK'
step base-de-test-destruction qa_destroy "$TESTDB" docker rm -f "$TESTDB"

# --- 2. Pile Compose isolée, images épinglées ---
step compose-up qa docker compose up -d --wait
compose_images() {
  qa docker compose ps --format '{{.Service}} {{.Image}} {{.Status}} {{.Ports}}'
  for c in $(qa docker compose ps -q); do docker inspect -f '{{.Name}} image={{.Config.Image}} id={{.Image}}' "$c"; done
  qa_eq "image app" "$GUILDOPS_IMAGE" "$(qa docker compose ps app --format '{{.Image}}')"
  qa_eq "image db" "$POSTGRES_IMAGE" "$(qa docker compose ps db --format '{{.Image}}')"
  qa_eq "healthz" 200 "$(qa_http_code http://127.0.0.1:18105/healthz)"
  qa_eq "readyz" 200 "$(qa_http_code http://127.0.0.1:18105/readyz)"
}
step compose-images-epinglees compose_images
step smoke-compose qa env SMOKE_URL=http://127.0.0.1:18105 node scripts/smoke-compose.mjs

# --- 3. Navigateur 3D (+ panne/reprise API), 2D, repli de rendu, héritage ---
step e2e-3d-panne-api qa env E2E_URL=http://127.0.0.1:18105 node tests/e2e/browser.mjs --compose
step e2e-2d qa env E2E_URL=http://127.0.0.1:18105 E2E_RENDERER=2d node tests/e2e/browser.mjs
step e2e-repli-rendu env E2E_URL=http://127.0.0.1:18105 node tests/e2e/renderer-fallback.mjs
step e2e-heritage env E2E_URL=http://127.0.0.1:18105 node tests/e2e/heritage.mjs
mkdir -p "$out/captures-e2e" && cp -r "$game/artifacts/e2e/." "$out/captures-e2e/" 2>/dev/null

# --- 4. Charge bornée (crée des joueurs fictifs : pile jetable uniquement) ---
load() {
  qa docker compose exec -T app node src/seed.mjs --yes
  qa_eq "inventaire du joueur de démo avant charge" 200 "$(qa_http_code http://127.0.0.1:18105/api/inventory -H @"$work/demo.hdr")"
  node scripts/load.mjs --base http://127.0.0.1:18105 --journeys 50 --concurrency 5 --out "$out/charge-50x5"
  jq . "$out/charge-50x5.json"
  # Le script ne sort pas forcément en erreur sur un échec métier : on lit la synthèse.
  jq -e '.requests == 250 and .errors == 0 and ((.failed_journeys|if type=="array" then length else . end) == 0)' "$out/charge-50x5.json" >/dev/null \
    || qa_die "synthèse de charge non conforme (250 requêtes, 0 erreur, 0 parcours en échec)"
  qa_ok "charge 50x5 : 250 requêtes, 0 erreur"
}
step charge-50x5 load

# --- 5. Métriques et panne de base ---
dbfault() {
  m() { curl -fsS --max-time 10 http://127.0.0.1:18105/metrics | grep -E '^guildops_storage_ready' | awk '{print $NF}'; }
  qa_eq "readyz avant panne" 200 "$(qa_http_code http://127.0.0.1:18105/readyz)"
  qa_eq "storage_ready avant panne" 1 "$(m)"
  qa docker compose stop db
  sleep 2
  qa_eq "readyz base arrêtée" 503 "$(qa_http_code http://127.0.0.1:18105/readyz)"
  qa_eq "healthz base arrêtée" 200 "$(qa_http_code http://127.0.0.1:18105/healthz)"
  local g; g=$(qa_http_code http://127.0.0.1:18105/api/inventory -H @"$work/demo.hdr")
  [[ "$g" =~ ^5[0-9][0-9]$ ]] && qa_ok "jeu base arrêtée = $g (5xx)" || qa_die "jeu base arrêtée : $g (5xx attendu)"
  qa_eq "storage_ready base arrêtée" 0 "$(m)"
  curl -fsS http://127.0.0.1:18105/metrics | grep -E 'route="api_other"|inventory' | head -5 || true
  qa docker compose start db; qa docker compose up -d --wait
  qa_eq "readyz après reprise" 200 "$(qa_http_code http://127.0.0.1:18105/readyz)"
  qa_eq "jeu après reprise" 200 "$(qa_http_code http://127.0.0.1:18105/api/inventory -H @"$work/demo.hdr")"
  qa_eq "storage_ready après reprise" 1 "$(m)"
}
step metriques-panne-db dbfault

# --- 6. Sauvegarde, restauration isolée, intégrité (procédure du README épinglé) ---
SQL="$game/scripts/integrity.sql"
psql_qa() { qa docker compose exec -T db psql -U guildops -d guildops "$@"; }
psql_rs() { rs exec -T db psql -U guildops -d guildops "$@"; }
backup_restore() {
  qa_player_state http://127.0.0.1:18105 "$work/demo.hdr" "$work/joueur-source.json"
  qa docker compose exec -T db pg_dump -U guildops -d guildops --format=custom > "$work/guildops.dump"
  [ -s "$work/guildops.dump" ] || qa_die "dump vide"
  (cd "$work" && sha256sum guildops.dump > guildops.dump.sha256); ls -l "$work/guildops.dump"
  qa_integrity_snapshot "$SQL" "$out/integrity-source.txt" psql_qa
  rs up -d --wait db
  (cd "$work" && sha256sum -c guildops.dump.sha256)
  rs exec -T db pg_restore -U guildops -d guildops --no-owner --exit-on-error < "$work/guildops.dump"
  rs up -d --wait app
  qa_integrity_snapshot "$SQL" "$out/integrity-restore.txt" psql_rs
  qa_integrity_compare same "$out/integrity-source.txt" "$out/integrity-restore.txt"
  qa_player_state http://127.0.0.1:18106 "$work/demo.hdr" "$work/joueur-restaure.json"
  qa_player_compare "$work/joueur-source.json" "$work/joueur-restaure.json" badge-guilde 1
  qa_eq "source toujours prête" 200 "$(qa_http_code http://127.0.0.1:18105/readyz)"
}
step restauration-isolee backup_restore
restore_negative() {
  local r; r=$(psql_rs -X -v ON_ERROR_STOP=1 -c "DELETE FROM inventory WHERE ctid = (SELECT ctid FROM inventory LIMIT 1)")
  qa_eq "mutation appliquée" "DELETE 1" "$r"
  qa_integrity_snapshot "$SQL" "$out/integrity-restore-altere.txt" psql_rs
  qa_integrity_compare differ "$out/integrity-source.txt" "$out/integrity-restore-altere.txt"
}
step restauration-controle-negatif restore_negative
step restauration-nettoyage qa_destroy "$P_RS" rs down -v --remove-orphans

# --- 7. Repli « hébergeur simulé » (Caddy) ---
step hebergeur-up hb up -d --wait
hebergeur_checks() {
  local u=https://localhost:18443 ca="$work/hebergeur-root.crt" fails=0
  chk() { if eval "$2"; then echo "OK $1"; else echo "KO $1"; fails=$((fails+1)); fi; }
  hb cp proxy:/data/caddy/pki/authorities/local/root.crt "$ca" >/dev/null
  [ -s "$ca" ] || qa_die "CA locale du frontal non exportée"
  hb ps --format '{{.Service}} {{.Image}} {{.Ports}}'
  chk "image proxy = verrou" '[ "$(hb ps proxy --format "{{.Image}}")" = "$CADDY_IMAGE" ]'
  chk "image db = verrou" '[ "$(hb ps db --format "{{.Image}}")" = "$POSTGRES_IMAGE" ]'
  chk "image app = verrou" '[ "$(hb ps app --format "{{.Image}}")" = "$GUILDOPS_IMAGE" ]'
  chk "seul le frontal est publié (127.0.0.1:18443)" '[ "$(hb ps --format "{{.Ports}}" | grep -c "127.0.0.1:")" = 1 ] && hb ps proxy --format "{{.Ports}}" | grep -q "127.0.0.1:18443"'
  chk "HTTP clair sur le port HTTPS -> 400" '[ "$(qa_http_code http://localhost:18443/)" = 400 ]'
  chk "TLS strict sans CA locale refusé (curl 60)" 'curl -s -o /dev/null --max-time 10 $u/readyz; [ $? = 60 ]'
  chk "HTTPS avec CA exportée -> 200" '[ "$(qa_http_code $u/readyz --cacert $ca)" = 200 ]'
  chk "/metrics public -> 404" '[ "$(qa_http_code $u/metrics --cacert $ca)" = 404 ]'
  chk "/metrics interne disponible" 'hb exec -T app node -e "fetch(\"http://localhost:8080/metrics\").then(r=>r.text()).then(t=>process.exit(/guildops_storage_ready\\{[^}]*\\} 1/.test(t)?0:1))"'
  # Isolation : exécution prouvée dans le conteneur, puis code/motif attendu (qa-lib.sh) ; une erreur
  # de docker exec est une erreur d'outillage, jamais une preuve d'isolation.
  chk "base sans sortie réseau" '( qa_no_egress hb exec -T db )'
  chk "API : CapDrop ALL, uid node, ReadonlyRootfs" '[ "$(docker inspect -f "{{.HostConfig.ReadonlyRootfs}} {{.HostConfig.CapDrop}} {{.Config.User}}" "$(hb ps -q app)")" = "true [ALL] node" ]'
  chk "API : /app réellement en lecture seule" '( qa_readonly_fs /app hb exec -T app )'
  # Parcours métier par le frontal (jeton gardé dans un fichier 0600, jamais affiché)
  local tok
  tok=$(curl -fsS --cacert $ca -X POST $u/api/players -d '{"name":"Recette A"}' | jq -r '.token // empty') || true
  [ -n "$tok" ] && printf 'Authorization: Bearer %s\n' "$tok" > "$work/hb.hdr" || { echo "KO création du joueur par le frontal"; fails=$((fails+1)); }
  chk "parcours créer→accepter→parler→inventaire" '[ -s "$work/hb.hdr" ] &&
    curl -fsS --cacert $ca -H @"$work/hb.hdr" -H "Idempotency-Key: qa-accept" -X POST $u/api/quests/welcome/accept >/dev/null &&
    curl -fsS --cacert $ca -H @"$work/hb.hdr" -H "Idempotency-Key: qa-talk" -X POST $u/api/interactions -d "{\"action\":\"talk\",\"target\":\"guildmaster\"}" >/dev/null &&
    [ "$(curl -fsS --cacert $ca -H @"$work/hb.hdr" $u/api/inventory | jq -r ".\"badge-guilde\"")" = 1 ]'
  chk "journaux frontal JSON" 'hb logs proxy --tail 3 --no-log-prefix | tail -1 | jq -e .request >/dev/null'
  [ $fails = 0 ] || qa_die "$fails contrôle(s) du frontal en échec"
}
step hebergeur-controles hebergeur_checks
step hebergeur-e2e-3d env NODE_EXTRA_CA_CERTS="$work/hebergeur-root.crt" E2E_URL=https://localhost:18443 E2E_IGNORE_HTTPS_ERRORS=1 node tests/e2e/browser.mjs
step hebergeur-destruction qa_destroy "$P_HB" hb down -v --remove-orphans

# --- 8. Nettoyage de la pile QA (jetable, -p explicite) et bilan des ressources du run ---
step nettoyage-qa qa_destroy "$P_QA" qa docker compose down -v --remove-orphans
step ressources-du-run-absentes qa_assert_absent "$PFX"
