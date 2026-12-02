#!/usr/bin/env bash
# Recette CA-D5 — repli « hébergeur simulé » du TP05 : réutilise TEL QUEL deploy/hebergeur-local/compose.yaml
# du jeu (SHA épinglé) + la surcouche oci/hebergeur.pinned.yaml du kit (images par digest). Aucun nouveau service.
#
# Usage : deploy/fallback/recette.sh CHECKOUT_DU_JEU [DOSSIER_SORTIE]
# Prérequis : moteur Docker de labo, port 127.0.0.1:18130 libre, artefacts du verrou tirables, Node 22,
#             Chrome (parcours navigateur), jq, curl, openssl.
# Pile créée : projet Compose infal105-d-hebergeur (jetable, détruite en fin de recette). TOUS les appels
# Compose passent par hb() : même -p, mêmes --env-file, mêmes -f.
# Un contrôle en échec n'arrête pas la recette (preuve négative conservée) ; le code de sortie, si.
# Fail-closed (corrections du lot A, qualification/lib/qa-lib.sh) : une erreur d'outillage (docker
# exec, grep, inventaire) n'est jamais lue comme l'échec attendu d'un contrôle négatif.
# Moteur : isolé exigé (qa_engine_check) ; INFAL105_MOTEUR_PARTAGE=accepte le lève, consigné au journal.
set -uo pipefail
kit=$(cd "$(dirname "$0")/../.." && pwd)
. "$kit/qualification/lib/qa-lib.sh"
game=$(cd "${1:?usage: recette.sh CHECKOUT_DU_JEU [SORTIE]}" && pwd)
out=$(mkdir -p "${2:-$kit/qualification/lot-d/logs/fallback}" && cd "${2:-$kit/qualification/lot-d/logs/fallback}" && pwd)
work="$kit/qualification/lot-d/work/fallback"; rm -rf "$work"; mkdir -p "$work"/{etat,e2e}; chmod 700 "$work" "$work/etat"
PROJ=infal105-d-hebergeur PORT=18130 U=https://localhost:18130
results="$out/results.tsv"; printf 'n\tcontrole\tstatut\tduree_s\tjournal\n' > "$results"
n=0 failed=0

node "$kit/oci/lock.mjs" env > "$work/images.env"
set -a; . "$work/images.env"; set +a
export GUILDOPS_IMAGE=${GUILDOPS_IMAGE:-$GUILDOPS_IMAGE_A}
PW=$(openssl rand -hex 16)
printf 'POSTGRES_PASSWORD=%s\nPROXY_PORT=%s\n' "$PW" "$PORT" > "$work/hebergeur.env"; chmod 600 "$work/hebergeur.env"
CA="$work/hebergeur-root.crt"
hb() { docker compose -p $PROJ --env-file "$work/hebergeur.env" --env-file "$work/images.env" \
  -f "$game/deploy/hebergeur-local/compose.yaml" -f "$kit/oci/hebergeur.pinned.yaml" "$@"; }
redact() { sed -e "s/$PW/<mot-de-passe-masque>/g" -e "s#$HOME/src/mentursidae/mmo-GuildOps#<racine>#g"; }
step() { # step NOM commande... (exécutée depuis le checkout du jeu, journal masqué)
  local name=$1; shift; n=$((n+1)); local log; log=$(printf '%02d-%s.log' "$n" "$name"); local t0; t0=$(date +%s)
  echo "== [$n] $name"
  ( cd "$game" && "$@" ) > "$work/raw.log" 2>&1; local rc=$?
  redact < "$work/raw.log" > "$out/$log"; rm -f "$work/raw.log"
  local st=PASS; [ $rc -eq 0 ] || { st="FAIL(rc=$rc)"; failed=$((failed+1)); }
  printf '%s\t%s\t%s\t%s\t%s\n' "$n" "$name" "$st" "$(( $(date +%s)-t0 ))" "$log" >> "$results"
  echo "   -> $st"
}
fails=0
chk() { if ( eval "$2" ); then echo "OK $1"; else echo "KO $1"; fails=$((fails+1)); fi; }
# absent_f MOTIF CHEMIN... : grep rc=1 exigé (aucune occurrence) ; rc>=2 (fichier absent, E/S) = échec.
absent_f() { local r=0; grep -rqF -- "$@" || r=$?; [ $r = 1 ] || { [ $r = 0 ] && echo "motif trouvé" || echo "grep en erreur (rc=$r)"; return 1; }; }
code() { curl -s -o /dev/null -w '%{http_code}' "$@"; }
# Client du réseau privé « front » (même image que l'app, lecture seule, sans capacités) : seul moyen
# de joindre l'API directement, puisqu'elle n'est pas publiée sur l'hôte.
front() { docker run --rm --network ${PROJ}_front --read-only --cap-drop ALL --security-opt no-new-privileges \
  -v "$kit/qualification/lib":/pilote:ro -v "$work/etat":/etat "$GUILDOPS_IMAGE" "$@"; }

# --- 0. Préflight (aucune ressource créée si échec) ---
env_report() {
  echo "date_utc=$(date -u +%FT%TZ)"; uname -srm; . /etc/os-release && echo "os=$PRETTY_NAME"
  docker version --format 'docker_server={{.Server.Version}} {{.Server.Os}}/{{.Server.Arch}}'; docker compose version
  node --version; google-chrome --version; jq --version; curl --version | head -1; openssl version
  qa_kit_clean "$kit" deploy/fallback qualification/lib oci guildops.lock.json
  qa_engine_check
  node "$kit/oci/lock.mjs" check-checkout "$game" || return 1
  node "$kit/oci/lock.mjs" check-ref "$GUILDOPS_IMAGE" || return 1
  grep -v PASSWORD "$work/images.env"; echo "GUILDOPS_IMAGE=$GUILDOPS_IMAGE"
  # Moteur local : le port doit être libre sur l'hôte. Moteur isolé distant (DOCKER_HOST, comme lot A) : l'hôte le
  # publie lui-même vers le moteur ; l'absence de pile homonyme est vérifiée par qa_assert_absent / l'inventaire.
  if [ -z "${DOCKER_HOST:-}" ]; then ss -ltn "sport = :$PORT" | grep -q LISTEN && { echo "port $PORT occupé"; return 1; }; echo "port $PORT libre"
  else ! docker ps --format '{{.Ports}}' | grep -q ":$PORT->" || { echo "port $PORT déjà publié dans le moteur"; return 1; }; echo "port $PORT libre dans le moteur isolé"; fi
  qa_assert_absent "$PROJ"   # nom ET projet Compose ; inventaire impossible = échec
  docker volume ls -q | sort > "$work/volumes-avant.txt" || return 1; echo "volumes du moteur avant : $(wc -l < "$work/volumes-avant.txt")"
}
step environnement env_report
[ "$(cut -f3 "$results" | tail -1)" = PASS ] || { echo "préflight en échec, arrêt"; exit 1; }

# --- 1. Configuration résolue : fichiers du jeu inchangés + surcouche épinglée ---
config_check() {
  git -C "$game" diff --quiet HEAD -- deploy/hebergeur-local && echo "deploy/hebergeur-local du jeu : identique au SHA épinglé"
  sha256sum "$game/deploy/hebergeur-local/compose.yaml" "$game/deploy/hebergeur-local/Caddyfile" "$kit/oci/hebergeur.pinned.yaml" | redact
  hb config --images
  [ "$(hb config --images | grep -c '@sha256:')" = 3 ] && ! hb config | grep -q 'build:'
}
step configuration-epinglee config_check

# --- 2. Démarrage ---
step demarrage hb up -d --wait

# --- 3. Contrôles réseau, HTTPS, observabilité, conteneurs ---
controls() {
  fails=0
  hb cp proxy:/data/caddy/pki/authorities/local/root.crt "$CA" >/dev/null && openssl x509 -in "$CA" -noout -subject -enddate
  hb ps --format '{{.Service}} {{.Image}} {{.Status}} {{.Ports}}'
  chk "3 images par digest (proxy, app, db)" '[ "$(hb ps --format "{{.Image}}" | grep -c "@sha256:")" = 3 ]'
  for s in proxy app db; do echo "$s ports=$(docker inspect -f '{{json .HostConfig.PortBindings}}' $(hb ps -q $s))"; done
  chk "seul le frontal publié, sur 127.0.0.1:$PORT" '[ "$(docker inspect -f "{{json .HostConfig.PortBindings}}" $(hb ps -q app) $(hb ps -q db) | sort -u)" = "{}" ] && docker inspect -f "{{json .HostConfig.PortBindings}}" $(hb ps -q proxy) | grep -q "\"HostIp\":\"127.0.0.1\",\"HostPort\":\"$PORT\""'
  ss -ltn "sport = :$PORT"
  chk "écoute hôte uniquement sur le loopback" '! ss -ltnH "sport = :$PORT" | grep -vq "127.0.0.1:$PORT"'
  chk "HTTP clair sur le port HTTPS -> 400" '[ "$(code http://localhost:$PORT/)" = 400 ]'
  curl -s -o /dev/null $U/readyz; local r=$?; echo "TLS strict sans CA : rc curl=$r"
  chk "TLS strict sans CA locale refusé (curl 60)" '[ $r = 60 ]'
  chk "HTTPS avec la CA exportée -> readyz 200" '[ "$(code --cacert $CA $U/readyz)" = 200 ]'
  curl -s --cacert "$CA" --resolve autre-nom:$PORT:127.0.0.1 -o /dev/null https://autre-nom:$PORT/readyz; local r2=$?; echo "nom d'hôte non couvert par le certificat : rc curl=$r2"
  chk "nom d'hôte hors certificat refusé (même CA)" '[ $r2 != 0 ]'
  chk "en-têtes de sécurité du frontal (HSTS, nosniff, sans Server)" 'h=$(curl -sI --cacert $CA $U/healthz); echo "$h" | grep -qi "^strict-transport-security" && echo "$h" | grep -qi "^x-content-type-options: nosniff" && ! echo "$h" | grep -qi "^server:"'
  chk "/metrics public -> 404" '[ "$(code --cacert $CA $U/metrics)" = 404 ]'
  chk "/metrics interne disponible (client du réseau privé front)" 'front node -e "fetch(\"http://app:8080/metrics\").then(r=>r.text()).then(t=>{console.log(t.split(\"\\n\").filter(l=>/^guildops_storage_ready/.test(l)).join(\" \"));process.exit(/guildops_storage_ready\\{[^}]*\\} 1/.test(t)?0:1)})"'
  # Verdict rendu par node dans le conteneur : 10 = erreur réseau, 11 = délai, 1 = connecté ; tout autre code (docker run en échec) = aucun verdict.
  chk "base injoignable depuis le réseau front" 'r=0; front node -e "const s=require(\"net\").connect(5432,\"db\");s.on(\"connect\",()=>process.exit(1));s.on(\"error\",e=>{console.log(\"db depuis front :\",e.code);process.exit(10)});setTimeout(()=>process.exit(11),3000)" || r=$?; echo "verdict sonde : rc=$r"; [ $r = 10 ] || [ $r = 11 ]'
  chk "base sans sortie réseau (sonde exécutée prouvée)" 'qa_no_egress hb exec -T db'
  echo "réseaux : $(docker network inspect -f '{{.Name}} internal={{.Internal}}' ${PROJ}_front ${PROJ}_back | paste -sd ' ')"
  chk "réseau back interne (sans route sortante)" '[ "$(docker network inspect -f "{{.Internal}}" ${PROJ}_back)" = true ]'
  for s in proxy app db; do docker inspect -f "$s rootfs_ro={{.HostConfig.ReadonlyRootfs}} cap_drop={{.HostConfig.CapDrop}} cap_add={{.HostConfig.CapAdd}} user={{.Config.User}} secopt={{.HostConfig.SecurityOpt}} mem={{.HostConfig.Memory}} cpus={{.HostConfig.NanoCpus}}" $(hb ps -q $s); done
  chk "app : rootfs RO, CapDrop ALL, no-new-privileges, uid node(1000)" '[ "$(docker inspect -f "{{.HostConfig.ReadonlyRootfs}} {{.HostConfig.CapDrop}} {{.Config.User}} {{.HostConfig.SecurityOpt}}" $(hb ps -q app))" = "true [ALL] node [no-new-privileges:true]" ] && [ "$(hb exec -T app id -u)" = 1000 ] && qa_readonly_fs /app hb exec -T app'
  chk "proxy : rootfs RO, CapDrop ALL + NET_BIND_SERVICE seul, no-new-privileges" '[ "$(docker inspect -f "{{.HostConfig.ReadonlyRootfs}} {{.HostConfig.CapDrop}} {{.HostConfig.CapAdd}} {{.HostConfig.SecurityOpt}}" $(hb ps -q proxy))" = "true [ALL] [CAP_NET_BIND_SERVICE] [no-new-privileges:true]" ]'
  chk "quotas mémoire appliqués (proxy 128M, app 256M, db 512M)" '[ "$(for s in proxy app db; do docker inspect -f "{{.HostConfig.Memory}}" $(hb ps -q $s); done | paste -sd " ")" = "134217728 268435456 536870912" ]'
  echo "db : système de fichiers inscriptible, capacités par défaut (configuration du jeu, limite consignée)"
  [ $fails = 0 ]
}
step controles-reseau-tls-conteneurs controls

# --- 4. Parcours navigateur réel par le frontal (scripts du jeu, captures hors du checkout) ---
e2e() { ( cd "$work/e2e" && NODE_EXTRA_CA_CERTS="$CA" E2E_URL=$U E2E_IGNORE_HTTPS_ERRORS=1 E2E_RENDERER=$1 node "$game/tests/e2e/browser.mjs" ); }
step navigateur-3d-frontal e2e 3d
step navigateur-2d-frontal e2e 2d
mkdir -p "$out/captures-e2e" && cp -r "$work/e2e/artifacts/e2e/." "$out/captures-e2e/" 2>/dev/null

# --- 5. Invariant commun par le frontal HTTPS, puis relu par l'adresse interne de l'app ---
app_identity() { docker inspect -f 'app conteneur={{.Id}} ip_front={{(index .NetworkSettings.Networks "'${PROJ}_front'").IPAddress}} demarre={{.State.StartedAt}} image={{.Config.Image}}' $(hb ps -q app); }
inv_setup() {
  app_identity | tee "$work/app-avant.txt"
  NODE_EXTRA_CA_CERTS="$CA" node "$kit/qualification/lib/invariant.mjs" setup --target frontal=$U --state "$work/etat/inv.json" || return 1
  NODE_EXTRA_CA_CERTS="$CA" node "$kit/qualification/lib/invariant.mjs" verify --target frontal=$U --state "$work/etat/inv.json" || return 1
  front node /pilote/invariant.mjs verify --target app-interne=http://app:8080 --state /etat/inv.json
}
step invariant-avant-recreation inv_setup
recreate() {
  hb up -d --force-recreate --no-deps --wait app || return 1
  app_identity | tee "$work/app-apres.txt"
  local a b; a=$(grep -o 'conteneur=[0-9a-f]*' "$work/app-avant.txt"); b=$(grep -o 'conteneur=[0-9a-f]*' "$work/app-apres.txt")
  [ "$a" != "$b" ] && echo "conteneur app remplacé : ${a#conteneur=} -> ${b#conteneur=}" || { echo "KO conteneur non remplacé"; return 1; }
  # Attendre que le frontal ait rejoint la nouvelle instance (5 réponses 200 consécutives), sans relancer Caddy.
  local ok=0 i; for i in $(seq 60); do if [ "$(code --cacert "$CA" $U/readyz)" = 200 ]; then ok=$((ok+1)); [ $ok -ge 5 ] && break; else ok=0; fi; sleep 0.5; done
  echo "frontal stable après recréation : $ok réponses 200 consécutives (essais : $i)"; [ $ok -ge 5 ]
}
step recreation-app recreate
inv_after() {
  NODE_EXTRA_CA_CERTS="$CA" node "$kit/qualification/lib/invariant.mjs" verify --target frontal=$U --state "$work/etat/inv.json" || return 1
  front node /pilote/invariant.mjs verify --target app-interne=http://app:8080 --state /etat/inv.json
}
step invariant-apres-recreation inv_after

# --- 6. Journaux (sans secret ni jeton) ---
logs_check() {
  fails=0
  hb logs --no-color --timestamps app > "$work/app.log" 2>&1; hb logs --no-color --no-log-prefix proxy > "$work/proxy.log" 2>&1; hb logs --no-color db > "$work/db.log" 2>&1
  echo "--- app (toutes instances) :"; cat "$work/app.log"
  echo "--- proxy : $(grep -c '"request"' "$work/proxy.log") lignes de requête JSON ; dernière :"; grep '"request"' "$work/proxy.log" | tail -1 | jq -c '{ts, status, uri: .request.uri, method: .request.method, duration}'
  echo "--- statuts HTTP vus par le frontal :"; grep '"request"' "$work/proxy.log" | jq -r .status | sort | uniq -c
  chk "app : démarrage en mode postgresql (pas volatile)" 'grep -q "GuildOps Web prêt — postgresql" "$work/app.log" && ! grep -qi volatile "$work/app.log"'
  chk "frontal : une ligne JSON par requête" 'grep "\"request\"" "$work/proxy.log" | tail -5 | jq -e .request >/dev/null'
  local tok; tok=$(jq -er .token "$work/etat/inv.json") || tok=''
  chk "aucun mot de passe ni jeton dans les journaux des 3 services" '[ -n "$tok" ] && absent_f "$PW" "$work"/app.log "$work"/proxy.log "$work"/db.log && absent_f "$tok" "$work"/app.log "$work"/proxy.log "$work"/db.log'
  cp "$work/proxy.log" "$out/journal-proxy.jsonl"; redact < "$work/app.log" > "$out/journal-app.log"
  [ $fails = 0 ]
}
step journaux logs_check

# --- 7. Destruction vérifiée ---
destroy() {
  ( qa_destroy "$PROJ" hb down -v --remove-orphans ) || return 1
  docker volume ls -q | sort > "$work/volumes-apres.txt" || return 1
  local gone; gone=$(comm -23 "$work/volumes-avant.txt" "$work/volumes-apres.txt" | grep -v "^${PROJ}_")
  echo "volumes d'autres piles disparus pendant la recette : ${gone:-aucun}"
  [ -z "$(echo "$gone" | grep -Ev '^(infal105-b|infal105-c|infal105-lab)' )" ]
}
step destruction destroy

# --- 8. Hygiène des preuves ---
hygiene() {
  local tok; tok=$(jq -er .token "$work/etat/inv.json") || { echo "jeton illisible : aucun verdict"; return 1; }
  absent_f "$PW" "$out" && absent_f "$tok" "$out" && echo "ni mot de passe ni jeton dans $(basename "$out")/"
}
step hygiene-preuves hygiene
rm -rf "$work"
echo; column -t -s $'\t' "$results"
[ $failed -eq 0 ]
