#!/usr/bin/env bash
# Recette CA-A1 du lot A — rejoue les contrôles EXISTANTS du jeu sur le SHA épinglé,
# avec les images figées par digest (oci/compose.pinned.yaml, oci/hebergeur.pinned.yaml).
# Aucune nouvelle suite métier : tests, smoke, E2E, charge, intégrité et procédures sont ceux du jeu.
#
# Usage : qualification/lot-a/recette.sh CHECKOUT_DU_JEU [DOSSIER_SORTIE]
# Prérequis : moteur Docker de labo, ports 127.0.0.1:{15433,18105,18106,18443} libres,
#             artefacts du verrou tirables, Node 22, Chrome, jq, openssl.
# Piles créées (toutes jetables, détruites en fin de recette, -p explicite partout) :
#   infal105-qa-testdb, infal105-qa, infal105-qa-restore, infal105-qa-hebergeur
# Chaque contrôle écrit son journal ; le tableau results.tsv donne PASS/FAIL par contrôle.
# Un contrôle en échec n'arrête pas la recette (preuve négative conservée), le code de sortie si.
set -uo pipefail
kit=$(cd "$(dirname "$0")/../.." && pwd)
game=$(cd "${1:?usage: recette.sh CHECKOUT_DU_JEU [SORTIE]}" && pwd)
out=$(mkdir -p "${2:-$kit/qualification/lot-a/logs/recette}" && cd "${2:-$kit/qualification/lot-a/logs/recette}" && pwd)
work="$kit/qualification/lot-a/work"; mkdir -p "$work"; chmod 700 "$work"
results="$out/results.tsv"; printf 'n\tcontrole\tstatut\tduree_s\tjournal\n' > "$results"
n=0 failed=0
step() { # step NOM commande...
  local name=$1; shift; n=$((n+1)); local log; log=$(printf '%02d-%s.log' "$n" "$name"); local t0; t0=$(date +%s)
  echo "== [$n] $name"
  ( cd "$game" && "$@" ) > "$out/$log" 2>&1; local rc=$?
  local st=PASS; [ $rc -eq 0 ] || { st="FAIL(rc=$rc)"; failed=$((failed+1)); }
  printf '%s\t%s\t%s\t%s\t%s\n' "$n" "$name" "$st" "$(( $(date +%s)-t0 ))" "$log" >> "$results"
  echo "   -> $st"
}

# --- Environnement et variables (aucun secret affiché) ---
node "$kit/oci/lock.mjs" env > "$work/images.env"
set -a; . "$work/images.env"; set +a
export GUILDOPS_IMAGE=${GUILDOPS_IMAGE:-$GUILDOPS_IMAGE_A}
printf 'POSTGRES_PASSWORD=%s\nAPP_PORT=18105\n' "$(openssl rand -hex 16)" > "$work/qa.env"
printf 'POSTGRES_PASSWORD=%s\nAPP_PORT=18106\n' "$(openssl rand -hex 16)" > "$work/restore.env"
printf 'POSTGRES_PASSWORD=%s\nPROXY_PORT=18443\n' "$(openssl rand -hex 16)" > "$work/hebergeur.env"
TESTPW=$(openssl rand -hex 16)
QA_FILES="compose.yaml:$kit/oci/compose.pinned.yaml"
HB_FILES="deploy/hebergeur-local/compose.yaml:$kit/oci/hebergeur.pinned.yaml"
# Les scripts du jeu appellent « docker compose » sans -p : on les cible via COMPOSE_*.
qa()  { COMPOSE_PROJECT_NAME=infal105-qa COMPOSE_FILE=$QA_FILES COMPOSE_ENV_FILES="$work/qa.env,$work/images.env" "$@"; }
rs()  { docker compose -p infal105-qa-restore --env-file "$work/restore.env" --env-file "$work/images.env" -f compose.yaml -f "$kit/oci/compose.pinned.yaml" "$@"; }
hb()  { docker compose -p infal105-qa-hebergeur --env-file "$work/hebergeur.env" --env-file "$work/images.env" -f deploy/hebergeur-local/compose.yaml -f "$kit/oci/hebergeur.pinned.yaml" "$@"; }
export -f qa rs hb; export work kit QA_FILES HB_FILES TESTPW

env_report() {
  echo "date_utc=$(date -u +%FT%TZ)"; uname -srm; . /etc/os-release && echo "os=$PRETTY_NAME"
  docker version --format 'docker_server={{.Server.Version}} {{.Server.Os}}/{{.Server.Arch}}'; docker compose version
  node --version; npm --version; google-chrome --version; jq --version; openssl version
  echo "kit_sha=$(git -C "$kit" rev-parse HEAD) (arbre de travail : $(git -C "$kit" status --porcelain | wc -l) modif.)"
  node "$kit/oci/lock.mjs" check-checkout "$game"
  grep -v PASSWORD "$work/images.env"
  for p in 15433 18105 18106 18443; do ss -ltn "sport = :$p" | grep -q LISTEN && { echo "port $p occupé"; return 1; }; done; echo "ports libres"
  for p in infal105-qa infal105-qa-restore infal105-qa-hebergeur infal105-qa-testdb; do
    [ -z "$(docker ps -aq --filter label=com.docker.compose.project=$p)" ] || { echo "projet $p déjà présent"; return 1; }
  done; echo "aucun projet homonyme"
}
step environnement env_report || true
[ "$(cut -f3 "$results" | tail -1)" = PASS ] || { echo "préflight en échec, arrêt"; exit 1; }

# --- 1. npm ci et tests Node + PostgreSQL (aucun ignoré) ---
step npm-ci npm ci --ignore-scripts
testdb() {
  docker run -d --name infal105-qa-testdb --label com.docker.compose.project=infal105-qa-testdb \
    -e POSTGRES_USER=guildops -e POSTGRES_PASSWORD="$TESTPW" -e POSTGRES_DB=guildops_test \
    -p 127.0.0.1:15433:5432 --health-cmd 'pg_isready -U guildops -d guildops_test' --health-interval 2s "$POSTGRES_IMAGE" >/dev/null
  for i in $(seq 60); do [ "$(docker inspect -f '{{.State.Health.Status}}' infal105-qa-testdb)" = healthy ] && return 0; sleep 1; done; return 1
}
step base-de-test testdb
runtests() {
  TEST_DATABASE_URL="postgres://guildops:$TESTPW@127.0.0.1:15433/guildops_test" npm test 2>&1 | tee /dev/stderr | tail -12 > "$work/test-summary.txt"
  local rc=${PIPESTATUS[0]}
  grep -E '^(ℹ|#) (tests|pass|fail|skipped) ' "$work/test-summary.txt"
  [ $rc -eq 0 ] && grep -Eq '^(ℹ|#) skipped 0$' "$work/test-summary.txt" && grep -Eq '^(ℹ|#) fail 0$' "$work/test-summary.txt"
}
step tests-node-postgres runtests
step syntaxe-client bash -c 'for f in public/app.js public/render/*.js; do node --check "$f" || exit 1; done; echo OK'
docker rm -f infal105-qa-testdb >/dev/null 2>&1

# --- 2. Pile Compose isolée, images épinglées ---
step compose-up qa docker compose up -d --wait
compose_images() {
  qa docker compose ps --format '{{.Service}} {{.Image}} {{.Status}} {{.Ports}}'
  for c in $(qa docker compose ps -q); do docker inspect -f '{{.Name}} image={{.Config.Image}} id={{.Image}}' "$c"; done
  qa docker compose ps --format '{{.Image}}' | grep -q "$GUILDOPS_IMAGE" && qa docker compose ps --format '{{.Image}}' | grep -q "$POSTGRES_IMAGE"
  curl -fsS http://127.0.0.1:18105/healthz && echo && curl -fsS http://127.0.0.1:18105/readyz && echo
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
  node scripts/load.mjs --base http://127.0.0.1:18105 --journeys 50 --concurrency 5 --out "$out/charge-50x5"
  jq . "$out/charge-50x5.json"
  # Le script ne sort pas forcément en erreur sur un échec métier : on lit la synthèse.
  jq -e '.requests == 250 and .errors == 0 and ((.failed_journeys|if type=="array" then length else . end) == 0)' "$out/charge-50x5.json"
}
step charge-50x5 load

# --- 5. Métriques et panne de base ---
dbfault() {
  m() { curl -s http://127.0.0.1:18105/metrics | grep -E '^guildops_storage_ready'; }
  code() { curl -s -o /dev/null -w '%{http_code}' "$@"; }
  echo "avant : readyz=$(code http://127.0.0.1:18105/readyz) $(m)"
  qa docker compose stop db
  sleep 2
  local r=$(code http://127.0.0.1:18105/readyz) h=$(code http://127.0.0.1:18105/healthz)
  local g=$(code -H 'Authorization: Bearer demo-token-termine' http://127.0.0.1:18105/api/inventory)
  echo "base arrêtée : readyz=$r healthz=$h jeu=$g $(m)"
  curl -s http://127.0.0.1:18105/metrics | grep -E 'route="api_other"|inventory' | head -5
  qa docker compose start db; qa docker compose up -d --wait
  local r2=$(code http://127.0.0.1:18105/readyz) g2=$(code -H 'Authorization: Bearer demo-token-termine' http://127.0.0.1:18105/api/inventory)
  echo "après reprise : readyz=$r2 jeu=$g2 $(m)"
  [ "$r" = 503 ] && [ "$h" = 200 ] && [ "$g" != 200 ] && [ "$r2" = 200 ] && [ "$g2" = 200 ] && m | grep -q ' 1$'
}
step metriques-panne-db dbfault

# --- 6. Sauvegarde, restauration isolée, intégrité (procédure du README épinglé) ---
backup_restore() {
  set -e
  qa docker compose exec -T db pg_dump -U guildops -d guildops --format=custom > "$work/guildops.dump"
  (cd "$work" && sha256sum guildops.dump > guildops.dump.sha256); ls -l "$work/guildops.dump"
  qa docker compose exec -T db psql -U guildops -d guildops -X -q -A -t -f - < scripts/integrity.sql > "$out/integrity-source.txt"
  rs up -d --wait db
  (cd "$work" && sha256sum -c guildops.dump.sha256)
  rs exec -T db pg_restore -U guildops -d guildops --no-owner --exit-on-error < "$work/guildops.dump"
  rs up -d --wait app
  rs exec -T db psql -U guildops -d guildops -X -q -A -t -f - < scripts/integrity.sql > "$out/integrity-restore.txt"
  diff "$out/integrity-source.txt" "$out/integrity-restore.txt" && echo "diff vide"
  curl -fsS -H 'Authorization: Bearer demo-token-termine' http://127.0.0.1:18106/api/inventory; echo
  curl -fsS -o /dev/null -w 'source toujours prête : %{http_code}\n' http://127.0.0.1:18105/readyz
}
step restauration-isolee backup_restore
restore_negative() {
  rs exec -T db psql -U guildops -d guildops -X -q -c "DELETE FROM inventory WHERE ctid = (SELECT ctid FROM inventory LIMIT 1)"
  rs exec -T db psql -U guildops -d guildops -X -q -A -t -f - < scripts/integrity.sql > "$out/integrity-restore-altere.txt"
  if diff "$out/integrity-source.txt" "$out/integrity-restore-altere.txt"; then echo "KO : altération non détectée"; return 1; fi
  echo "OK : altération détectée par le diff (contrôle négatif attendu)"
}
step restauration-controle-negatif restore_negative
step restauration-nettoyage bash -c 'rs down -v --remove-orphans && test -z "$(docker volume ls -q --filter label=com.docker.compose.project=infal105-qa-restore)" && echo "pile restore détruite, volume supprimé"'

# --- 7. Repli « hébergeur simulé » (Caddy) ---
step hebergeur-up hb up -d --wait
hebergeur_checks() {
  local u=https://localhost:18443 ca="$work/hebergeur-root.crt" fails=0
  chk() { if eval "$2"; then echo "OK $1"; else echo "KO $1"; fails=$((fails+1)); fi; }
  hb cp proxy:/data/caddy/pki/authorities/local/root.crt "$ca" >/dev/null
  hb ps --format '{{.Service}} {{.Image}} {{.Ports}}'
  chk "images épinglées" '[ "$(hb ps --format "{{.Image}}" | grep -c "@sha256:")" = 3 ]'
  chk "seul le frontal est publié (127.0.0.1:18443)" '[ "$(hb ps --format "{{.Ports}}" | grep -c "127.0.0.1:")" = 1 ] && hb ps proxy --format "{{.Ports}}" | grep -q "127.0.0.1:18443"'
  chk "HTTP clair sur le port HTTPS -> 400" '[ "$(curl -s -o /dev/null -w %{http_code} http://localhost:18443/)" = 400 ]'
  chk "TLS strict sans CA locale refusé (curl 60)" 'curl -s -o /dev/null $u/readyz; [ $? = 60 ]'
  chk "HTTPS avec CA exportée -> 200" '[ "$(curl -s --cacert $ca -o /dev/null -w %{http_code} $u/readyz)" = 200 ]'
  chk "/metrics public -> 404" '[ "$(curl -s --cacert $ca -o /dev/null -w %{http_code} $u/metrics)" = 404 ]'
  chk "/metrics interne disponible" 'hb exec -T app node -e "fetch(\"http://localhost:8080/metrics\").then(r=>r.text()).then(t=>process.exit(/guildops_storage_ready\\{[^}]*\\} 1/.test(t)?0:1))"'
  chk "base sans sortie réseau" '! hb exec -T db bash -c "timeout 3 bash -c \"</dev/tcp/1.1.1.1/443\"" 2>/dev/null'
  chk "API : rootfs lecture seule, CapDrop ALL, uid 1000" '[ "$(docker inspect -f "{{.HostConfig.ReadonlyRootfs}} {{.HostConfig.CapDrop}} {{.Config.User}}" $(hb ps -q app))" = "true [ALL] node" ] && ! hb exec -T app sh -c "touch /app/x" 2>/dev/null'
  # Parcours métier par le frontal (jeton gardé en variable, jamais affiché)
  local tok
  tok=$(curl -fsS --cacert $ca -X POST $u/api/players -d '{"name":"Recette A"}' | jq -r .token)
  local H=(-H "Authorization: Bearer $tok")
  chk "parcours créer→accepter→parler→inventaire" '
    curl -fsS --cacert $ca "${H[@]}" -H "Idempotency-Key: qa-accept" -X POST $u/api/quests/welcome/accept >/dev/null &&
    curl -fsS --cacert $ca "${H[@]}" -H "Idempotency-Key: qa-talk" -X POST $u/api/interactions -d "{\"action\":\"talk\",\"target\":\"guildmaster\"}" >/dev/null &&
    [ "$(curl -fsS --cacert $ca "${H[@]}" $u/api/inventory | jq -r ".\"badge-guilde\"")" = 1 ]'
  chk "journaux frontal JSON" 'hb logs proxy --tail 3 --no-log-prefix | tail -1 | jq -e .request >/dev/null'
  [ $fails = 0 ]
}
step hebergeur-controles hebergeur_checks
step hebergeur-e2e-3d env NODE_EXTRA_CA_CERTS="$work/hebergeur-root.crt" E2E_URL=https://localhost:18443 E2E_IGNORE_HTTPS_ERRORS=1 node tests/e2e/browser.mjs
hebergeur_destroy() {
  hb down -v --remove-orphans
  local left; left=$(docker ps -aq --filter label=com.docker.compose.project=infal105-qa-hebergeur; docker volume ls -q --filter label=com.docker.compose.project=infal105-qa-hebergeur; docker network ls -q --filter label=com.docker.compose.project=infal105-qa-hebergeur)
  [ -z "$left" ] && echo "aucun conteneur, volume ni réseau infal105-qa-hebergeur restant"
}
step hebergeur-destruction hebergeur_destroy

# --- 8. Nettoyage de la pile QA (jetable, -p explicite) ---
qa_destroy() {
  qa docker compose down -v --remove-orphans
  [ -z "$(docker ps -aq --filter label=com.docker.compose.project=infal105-qa; docker volume ls -q --filter label=com.docker.compose.project=infal105-qa)" ] && echo "pile infal105-qa détruite"
  docker volume ls --format '{{.Name}}' | grep -E 'guildops|mmo' || true
}
step nettoyage-qa qa_destroy
rm -f "$work"/*.env "$work"/guildops.dump* "$work"/hebergeur-root.crt
echo; column -t -s $'\t' "$results"
[ $failed -eq 0 ]
