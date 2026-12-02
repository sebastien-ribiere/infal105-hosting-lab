#!/usr/bin/env bash
# Recette du lot B — TP03 Docker Swarm sur le véritable MMO (contrat docs/23, CA-B1 à CA-B5).
#
# QUALIFICATION, pas le guide étudiant. Le moteur Docker de l'hôte peut être PARTAGÉ : la recette
# ne fait jamais « swarm init/leave » dessus. Elle crée un manager Swarm DÉDIÉ et jetable :
#   infal105-b-dind       Docker-in-Docker (image du verrou, par digest), privilégié, AUCUN port publié
#   infal105-b-dind-data  son /var/lib/docker
#   infal105-b-net        réseau bridge dédié ; le registre de labo y est connecté le temps de la recette
# Le client docker de l'hôte pilote le dind en TLS (tcp://<IP du dind>:2376, certificats copiés
# dans le dossier de travail ignoré par Git). Dans le dind : pile « guildops » de stack.yaml.
# Accès navigateur : relais (relais-loopback.mjs) dans le dind + saut 127.0.0.1:18111 sur l'hôte.
#
# Usage : deploy/swarm/recette.sh CHECKOUT_DU_JEU [DOSSIER_SORTIE]
# Prérequis : checkout du jeu au SHA du verrou avec node_modules (playwright-core), Node 22, Chrome,
#             jq, openssl, curl, ss ; registre de labo « infal105-registry » contenant les révisions a/b ;
#             ports 127.0.0.1:18110-18119 libres.
# Chaque contrôle écrit son journal ; results.tsv donne PASS/FAIL par contrôle. Un échec n'arrête
# pas la recette (preuve conservée), sauf en préparation (préflight, moteur, images, base).
# Le mot de passe de la base est généré en mémoire, transmis au secret Docker par stdin, jamais
# écrit ni affiché ; il ne sert à la fin qu'à vérifier son absence des journaux.
# Fail-closed (corrections du lot A, qualification/lib/qa-lib.sh) : une erreur d'outillage (docker,
# grep, exec) n'est jamais lue comme « absence » ou comme l'échec attendu d'un contrôle négatif.
# Chaque run a son identifiant (INFAL105_RUN_ID, aléatoire par défaut) et son dossier de travail
# work/<run> : l'état du pilote d'invariant d'un run précédent n'est jamais réutilisé.
set -uo pipefail
kit=$(cd "$(dirname "$0")/../.." && pwd)
. "$kit/qualification/lib/qa-lib.sh"
game=$(cd "${1:?usage: recette.sh CHECKOUT_DU_JEU [SORTIE]}" && pwd)
outarg=${2:-$kit/qualification/lot-b/logs/recette}
mkdir -p "$outarg"; out=$(cd "$outarg" && pwd)
[ -e "$out/results.tsv" ] && { echo "dossier de sortie déjà utilisé : $out"; exit 2; }
RUN=${INFAL105_RUN_ID:-$(openssl rand -hex 4)}
[[ "$RUN" =~ ^[a-z0-9]{4,16}$ ]] || { echo "INFAL105_RUN_ID invalide"; exit 2; }
work="$kit/qualification/lot-b/work/$RUN"
[ ! -e "$work" ] || { echo "dossier de travail $work déjà présent : run homonyme"; exit 2; }
mkdir -p "$work"; chmod 700 "$kit/qualification/lot-b/work" "$work"
mkdir -p "$out/charge" "$out/sonde" "$out/navigateur" "$out/phase1"
results="$out/results.tsv"; printf 'n\tcontrole\tcritere\tstatut\tduree_s\tjournal\n' > "$results"

P=infal105-b; DIND=$P-dind; NET=$P-net; DVOL=$P-dind-data   # préfixe unique des ressources de l'hôte
STACK=guildops; STACK_FILE="$kit/deploy/swarm/stack.yaml"
RELAY_PORT=18110 HOP_PORT=18111 INGRESS_PORT=18112
n=0 failed=0
step() { # step NOM CRITERE commande...
  local name=$1 crit=$2; shift 2; n=$((n+1)); local log; log=$(printf '%02d-%s.log' "$n" "$name"); local t0; t0=$(date +%s)
  echo "== [$n] $name ($crit)"
  ( cd "$out" && "$@" ) > "$out/$log" 2>&1; local rc=$?
  local st=PASS; [ $rc -eq 0 ] || { st="FAIL(rc=$rc)"; failed=$((failed+1)); }
  printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$n" "$name" "$crit" "$st" "$(( $(date +%s)-t0 ))" "$log" >> "$results"
  echo "   -> $st"
}
last_ok() { [ "$(tail -1 "$results" | cut -f4)" = PASS ]; }
ev() { printf '%s\t%s\n' "$(date -u +%FT%T.%3NZ)" "$1" >> "$out/sonde/evenements.tsv"; }

# --- Références (aucun secret) ---
node "$kit/oci/lock.mjs" env --repo infal105-registry:5000/infal105/guildops-mmo > "$work/images.env"
set -a; . "$work/images.env"; set +a
DIND_IMAGE=$(jq -r '.build_tooling.dind | "\(.tag)@\(.index_digest)"' "$kit/guildops.lock.json")
PW=$(openssl rand -hex 16)   # non exporté : seuls les builtins (printf) le voient
DIND_IP=
D() { DOCKER_HOST="tcp://$DIND_IP:2376" DOCKER_TLS_VERIFY=1 DOCKER_CERT_PATH="$work/certs" docker "$@"; }
quiet() { grep -vE 'verify: Waiting|^overall progress|^[0-9]+/[0-9]+: |^ *$'; true; }
# Client de test DANS le réseau overlay « front », depuis l'image MMO (Node 22) : scripts du jeu
# (sonde, charge) et pilote commun d'invariant montés en lecture seule. Chemins = ceux du dind.
cli() { D run --rm --network ${STACK}_front --user "$(id -u):$(id -g)" -v "$game/scripts:/scripts:ro" \
  -v "$kit/qualification/lib:/drv:ro" -v "$kit/deploy/swarm:/swarm:ro" -v "$work:/work" -v "$out:/out" "$GUILDOPS_IMAGE_A" "$@"; }
deploy() { # deploy REPLIQUES IMAGE
  APP_REPLICAS=$1 GUILDOPS_IMAGE=$2 POSTGRES_IMAGE=$POSTGRES_IMAGE D stack deploy --detach=false -c "$STACK_FILE" $STACK 2>&1 | quiet
  return "${PIPESTATUS[0]}"; }
db_container() { D ps -q --filter label=com.docker.swarm.service.name=${STACK}_db --filter status=running | head -1; }
psql_() { D exec -i "$(db_container)" psql -U guildops -d guildops -X -q -At "$@"; }
wait_db_healthy() { for i in $(seq 120); do [ "$(D inspect -f '{{.State.Health.Status}}' "$(db_container)" 2>/dev/null)" = healthy ] && return 0; sleep 1; done; return 1; }
# Tâches applicatives en cours et saines : nom, ID de tâche, IP front, IP back, image, ID local
app_tasks() {
  for c in $(D ps -q --filter label=com.docker.swarm.service.name=${STACK}_app --filter status=running); do
    D inspect "$c" --format "{{.Name}} {{index .Config.Labels \"com.docker.swarm.task.id\"}} {{(index .NetworkSettings.Networks \"${STACK}_front\").IPAddress}} {{(index .NetworkSettings.Networks \"${STACK}_back\").IPAddress}} {{.Config.Image}} {{.Image}} {{.State.Health.Status}}"
  done | awk '$7 == "healthy" {sub(/^\//, ""); print}' | sort; }
wait_tasks() { for i in $(seq 90); do [ "$(app_tasks | wc -l)" = "$1" ] && return 0; sleep 1; done; return 1; }
tasks_table() { echo "## répliques visées (adresse interne de tâche ; aucune déduction de répartition)"; app_tasks | awk '{printf "r%d conteneur=%s tâche=%s ip_front=%s ip_back=%s\n", NR, $1, $2, $3, $4}'; }
targets() { app_tasks | awk '{printf "--target r%d=http://%s:8080 ", NR, $3}'; }
wait_gone() { for i in $(seq 120); do [ -z "$(D ps -aq --filter label=com.docker.stack.namespace=$STACK)$(D network ls -q --filter label=com.docker.stack.namespace=$STACK)" ] && return 0; sleep 1; done; return 1; }
endpoint_none() { case "$(D service inspect "$1" --format '{{json .Endpoint.Ports}}')" in null|'[]') return 0;; *) return 1;; esac; }

# =====================================================================================
# 0. Préflight de l'hôte (CA-B1) — rien n'est créé avant qu'il passe
# =====================================================================================
preflight() {
  echo "date_utc=$(date -u +%FT%TZ) run=$RUN"; uname -srm; . /etc/os-release && echo "os=$PRETTY_NAME"
  docker version --format 'docker hôte : client {{.Client.Version}} / moteur {{.Server.Version}} {{.Server.Os}}/{{.Server.Arch}}'
  echo "contexte docker : $(docker context show)"
  docker info --format 'moteur hôte : swarm={{.Swarm.LocalNodeState}} (jamais modifié par la recette), stockage={{.Driver}}'
  echo "node $(node --version) ; $(google-chrome --version) ; $(jq --version) ; $(openssl version)"
  qa_kit_clean "$kit" deploy/swarm qualification/lib oci guildops.lock.json
  node "$kit/oci/lock.mjs" check-checkout "$game" || return 1
  cat "$work/images.env"; echo "DIND_IMAGE=$DIND_IMAGE"
  qa_assert_absent "$P"   # inventaire impossible = échec, jamais « aucune ressource »
  for p in $(seq 18110 18119); do ss -ltnH "sport = :$p" | grep -q . && { echo "port $p occupé"; return 1; }; done; echo "ports 18110-18119 libres"
  docker inspect -f 'registre de labo : {{.Name}} {{.State.Status}}' infal105-registry || return 1
  curl -fsS http://127.0.0.1:5105/v2/infal105/guildops-mmo/tags/list && echo || return 1
  docker image inspect "$DIND_IMAGE" >/dev/null 2>&1 || docker pull -q "$DIND_IMAGE" || return 1
  echo "image du moteur dédié présente : $DIND_IMAGE"
  echo "modules noyau de l'hôte (avant) :"; lsmod | grep -E '^(ip_vs|ip_vs_rr|xt_ipvs|vxlan) ' || echo "aucun"
}
step preflight CA-B1 preflight
last_ok || { echo "préflight en échec : rien n'a été créé, arrêt"; exit 1; }

# =====================================================================================
# Nettoyage (CA-B5) — utilisé en fin de recette et en cas d'interruption
# =====================================================================================
cleanup_done=0
nettoyage() {
  local rc=0
  if [ -n "$DIND_IP" ] && [ -d "$work/certs" ]; then
    D rm -f guildops-acces guildops-sonde >/dev/null 2>&1
    D stack rm --detach=false $STACK 2>&1 | quiet; wait_gone && echo "pile $STACK supprimée : tâches et réseaux overlay terminés" || rc=1
    D secret rm guildops_db_password >/dev/null 2>&1 && echo "secret supprimé"
    D volume rm ${STACK}_db-data >/dev/null 2>&1 && echo "volume jetable ${STACK}_db-data supprimé"
    local sv se vo co
    if sv=$(D service ls -q) && se=$(D secret ls -q) && vo=$(D volume ls -q) && co=$(D ps -aq); then
      echo "reste dans le moteur dédié : services=[$sv] secrets=[$se] volumes=[$vo] conteneurs=[$co]"
      [ -z "$sv$se$vo$co" ] || rc=1
    else echo "KO inventaire du moteur dédié impossible : état inconnu"; rc=1; fi
    D swarm leave --force >/dev/null && echo "swarm du moteur dédié quitté : $(D info --format '{{.Swarm.LocalNodeState}}')"
  fi
  [ -f "$work/hop.pid" ] && kill "$(cat "$work/hop.pid")" 2>/dev/null && echo "saut loopback de l'hôte arrêté"
  docker rm -f $DIND >/dev/null 2>&1 && echo "moteur dédié $DIND supprimé"
  docker volume rm $DVOL >/dev/null 2>&1 && echo "volume $DVOL supprimé"
  docker network disconnect $NET infal105-registry >/dev/null 2>&1 && echo "registre déconnecté de $NET"
  docker network rm $NET >/dev/null 2>&1 && echo "réseau $NET supprimé"
  rm -rf "$work" && echo "dossier de travail supprimé (certificats TLS du moteur dédié, état du pilote avec jeton)"
  echo "## Contrôle de l'hôte"
  local left; if left=$(qa_resources "$P"); then echo "ressources $P-* restantes : [${left}]"; [ -z "$left" ] || rc=1
  else echo "KO inventaire des ressources $P de l'hôte impossible"; rc=1; fi
  echo "registre : $(docker inspect -f '{{.State.Status}}, réseaux : {{range $k,$v := .NetworkSettings.Networks}}{{$k}} {{end}}' infal105-registry)"
  echo "écoutes de l'hôte sur 18110-18119 : $(ss -ltnH | grep -cE ':1811[0-9] ')"; ss -ltnH | grep -qE ':1811[0-9] ' && rc=1
  docker info --format 'moteur hôte : swarm={{.Swarm.LocalNodeState}}'
  echo "modules noyau de l'hôte (après ; chargés par le dockerd du dind, non déchargés) :"; lsmod | grep -E '^(ip_vs|ip_vs_rr|xt_ipvs|vxlan) ' || echo "aucun"
  return $rc
}
urgence() { [ $cleanup_done = 1 ] && return; echo "!! interruption : nettoyage d'urgence"; ( nettoyage ) > "$out/zz-nettoyage-urgence.log" 2>&1; }
trap urgence EXIT
trap 'exit 130' INT TERM

# =====================================================================================
# 1. Manager Swarm dédié (CA-B1)
# =====================================================================================
dind_up() {
  docker network create --label infal105.lot=b $NET >/dev/null || return 1
  docker network connect $NET infal105-registry || return 1
  docker run -d --privileged --name $DIND --hostname $DIND --network $NET --label infal105.lot=b \
    -v $DVOL:/var/lib/docker -v "$kit:$kit:ro" -v "$game:$game:ro" -v "$work:$work" -v "$out:$out" \
    "$DIND_IMAGE" --insecure-registry infal105-registry:5000 >/dev/null || return 1
  for i in $(seq 60); do docker exec $DIND docker info >/dev/null 2>&1 && break; sleep 1; done
  local ip; ip=$(docker inspect -f "{{(index .NetworkSettings.Networks \"$NET\").IPAddress}}" $DIND)
  echo "DIND_IP=$ip" > "$work/dind.env"
  mkdir -p "$work/certs" && docker cp $DIND:/certs/client/. "$work/certs/" >/dev/null && chmod 600 "$work/certs/key.pem"
  DIND_IP=$ip
  D version --format 'moteur dédié : dockerd {{.Server.Version}} (client hôte {{.Client.Version}})' || return 1
  D info --format 'stockage={{.Driver}} {{.DriverStatus}}'
  docker inspect -f 'privilégié={{.HostConfig.Privileged}} PortBindings={{json .HostConfig.PortBindings}} réseaux={{range $k,$v := .NetworkSettings.Networks}}{{$k}}={{$v.IPAddress}} {{end}}' $DIND
  echo "docker port $DIND : [$(docker port $DIND)]"
  [ -z "$(docker port $DIND)" ]
}
step moteur-dedie CA-B1 dind_up
[ -f "$work/dind.env" ] && . "$work/dind.env"
last_ok || { echo "moteur dédié indisponible, arrêt"; exit 1; }

swarm_init() {
  # La sortie de « swarm init » contient le jeton de jonction worker : jamais journalisée.
  D swarm init --advertise-addr 127.0.0.1 --listen-addr 127.0.0.1:2377 >/dev/null 2>"$work/swarm-init.err" \
    || { sed -E 's/SWMTKN-[A-Za-z0-9-]+/SWMTKN-<masqué>/g' "$work/swarm-init.err"; return 1; }
  echo "docker swarm init --advertise-addr 127.0.0.1 --listen-addr 127.0.0.1:2377 : OK (sortie masquée, elle contient le jeton de jonction)"
  D info --format 'swarm={{.Swarm.LocalNodeState}} manager={{.Swarm.ControlAvailable}} noeuds={{.Swarm.Nodes}} managers={{.Swarm.Managers}} adresse={{.Swarm.NodeAddr}}'
  D node ls --format '{{.Hostname}} statut={{.Status}} disponibilité={{.Availability}} manager={{.ManagerStatus}} moteur={{.EngineVersion}}'
  echo "## écoutes dans l'espace réseau du moteur dédié (pas sur l'hôte)"; docker exec $DIND netstat -ltnu | grep -E ':(2376|2377|7946|4789) '
  echo "pile homonyme « $STACK » : [$(D stack ls --format '{{.Name}}' | grep -x $STACK)]"
  [ "$(D info --format '{{.Swarm.LocalNodeState}} {{.Swarm.Nodes}} {{.Swarm.ControlAvailable}}')" = "active 1 true" ] && [ -z "$(D stack ls --format '{{.Name}}' | grep -x $STACK)" ]
}
step swarm-init-mono-noeud CA-B1 swarm_init
last_ok || { echo "swarm indisponible, arrêt"; exit 1; }

images() {
  local img t0 rc=0
  for img in "$POSTGRES_IMAGE" "$GUILDOPS_IMAGE_A" "$GUILDOPS_IMAGE_B"; do
    t0=$(date +%s%N); D pull -q "$img" >/dev/null || { echo "KO $img"; rc=1; continue; }
    echo "OK $(( ($(date +%s%N)-t0)/1000000 )) ms $img -> ID local $(D image inspect -f '{{.Id}}' "$img") révision=$(D image inspect -f '{{index .Config.Labels "infal105.revision"}}' "$img")"
  done
  local src; src=$(D image inspect -f '{{index .Config.Labels "org.opencontainers.image.revision"}}' "$GUILDOPS_IMAGE_A")
  echo "révision source de l'artefact : $src (verrou : $GUILDOPS_COMMIT)"
  [ $rc = 0 ] && [ "$src" = "$GUILDOPS_COMMIT" ] \
    && [ "$(D image inspect -f '{{index .Config.Labels "infal105.revision"}}' "$GUILDOPS_IMAGE_A")" = a ] \
    && [ "$(D image inspect -f '{{index .Config.Labels "infal105.revision"}}' "$GUILDOPS_IMAGE_B")" = b ]
}
step images-par-digest CA-B1 images
last_ok || { echo "images indisponibles, arrêt"; exit 1; }

secret_create() {
  printf %s "$PW" | D secret create --label infal105.lot=b guildops_db_password - >/dev/null || return 1
  echo "secret créé depuis stdin (valeur jamais écrite ni affichée)"
  D secret inspect guildops_db_password --format '{{.Spec.Name}} créé {{.CreatedAt}} ; valeur renvoyée par l API : {{if .Spec.Data}}OUI{{else}}non{{end}}'
  [ "$(D secret inspect guildops_db_password --format '{{if .Spec.Data}}OUI{{else}}non{{end}}')" = non ]
}
step secret-externe CA-B1 secret_create
last_ok || { echo "secret non créé, arrêt"; exit 1; }

# =====================================================================================
# 2. Phase 1 — parcours du guide : base d'abord, puis 1 réplique, navigateur, 1 -> 3 (CA-B1, CA-B2)
# =====================================================================================
deploy_db() {
  echo "APP_REPLICAS=0 docker stack deploy --detach=false -c deploy/swarm/stack.yaml $STACK"
  deploy 0 "$GUILDOPS_IMAGE_A" || return 1
  wait_db_healthy || { echo "base non saine"; return 1; }
  D service ls --format '{{.Name}} {{.Mode}} {{.Replicas}} {{.Image}} ports=[{{.Ports}}]'
  D service inspect ${STACK}_db --format 'image={{.Spec.TaskTemplate.ContainerSpec.Image}} placement={{json .Spec.TaskTemplate.Placement.Constraints}} ordre_update={{.Spec.UpdateConfig.Order}} ports_publiés={{json .Endpoint.Ports}}'
  D inspect "$(db_container)" --format 'tâche {{.Name}} santé={{.State.Health.Status}} réseaux={{range $k,$v := .NetworkSettings.Networks}}{{$k}} {{end}}'
  D exec "$(db_container)" pg_isready -U guildops -d guildops
  psql_ -c 'select version()'
  endpoint_none ${STACK}_db && D service inspect ${STACK}_db --format '{{json .Spec.TaskTemplate.Placement.Constraints}}' | grep -q 'node.role == manager'
}
step base-prete CA-B2 deploy_db
last_ok || { echo "base indisponible, arrêt"; exit 1; }

app_one() {
  local t0; t0=$(date +%s)
  echo "docker service scale ${STACK}_app=1"; D service scale --detach=false ${STACK}_app=1 2>&1 | quiet
  wait_tasks 1 || return 1; echo "tâche saine en $(( $(date +%s)-t0 )) s"
  local a b; a=$(app_tasks); echo "$a"
  echo "fenêtre de stabilité : 30 s"; sleep 30; b=$(app_tasks); echo "$b"
  echo "## état du service"; D service ls --format '{{.Name}} {{.Replicas}} {{.Image}}'
  D stack ps $STACK --format '{{.Name}} {{.Image}} desired={{.DesiredState}} {{.CurrentState}} {{.Error}}'
  echo "## sonde du jeu (scripts/probe.mjs) depuis le réseau front, 5 s"
  cli node /scripts/probe.mjs --base http://app:8080 --duration-s 5 --out /out/phase1/sonde-1-replique.csv
  cat "$out/phase1/sonde-1-replique.csv"
  echo "## /metrics (extrait)"
  cli node --input-type=module -e "const t = await (await fetch('http://app:8080/metrics')).text(); console.log(t.split('\n').filter(l => /^guildops_(storage_ready|process_start)/.test(l)).join('\n'))"
  echo "## journal applicatif"; D service logs ${STACK}_app 2>&1 | tail -5
  [ "$(echo "$a" | awk '{print $2}')" = "$(echo "$b" | awk '{print $2}')" ] && [ "$(echo "$b" | wc -l)" = 1 ] \
    && [ "$(D service ps -q ${STACK}_app | wc -l)" = 1 ] && ! grep -q ',false,' "$out/phase1/sonde-1-replique.csv"
}
step app-1-replique-stable CA-B2 app_one

secret_checks() {
  local fails=0 app db; app=$(app_tasks | head -1 | awk '{print $1}'); db=$(db_container)
  ok() { echo "OK $1"; }; ko() { echo "KO $1"; fails=$((fails+1)); }
  D service inspect ${STACK}_app --format 'spec app : Env={{json .Spec.TaskTemplate.ContainerSpec.Env}} Secrets={{json .Spec.TaskTemplate.ContainerSpec.Secrets}}'
  D service inspect ${STACK}_db --format 'spec db : Env={{json .Spec.TaskTemplate.ContainerSpec.Env}}'
  # absent LIBELLÉ MOTIF commande... : la commande DOIT réussir, puis le motif est cherché dans sa sortie.
  absent() { local l=$1 m=$2 d; shift 2; d=$("$@" 2>&1) || { ko "$l : commande en échec, aucun verdict"; return; }
    [ -n "$d" ] || { ko "$l : sortie vide, aucun verdict"; return; }
    grep -qF -- "$m" <<<"$d" && ko "$l : motif présent" || ok "$l"; }
  [ -n "$app" ] && [ -n "$db" ] || ko "tâches app/db introuvables"
  absent "mot de passe absent de docker service inspect (app, db)" "$PW" D service inspect ${STACK}_app ${STACK}_db
  absent "mot de passe absent de docker inspect des conteneurs" "$PW" D inspect "$app" "$db"
  absent "DATABASE_URL absente de la configuration du conteneur app" DATABASE_URL D inspect "$app" --format '{{json .Config.Env}}'
  [ "$(D exec "$app" sh -c 'tr "\0" "\n" < /proc/1/environ | grep -c "^DATABASE_URL="')" = 1 ] \
    && ok "le processus 1 de l'app possède DATABASE_URL dans son environnement (nom seul vérifié) : lisible par qui peut faire docker exec" \
    || ko "DATABASE_URL absente du processus"
  echo "secrets montés (app puis db) :"; D exec "$app" ls -ln /run/secrets; D exec "$db" ls -ln /run/secrets
  D exec "$app" stat -c '%a %u' /run/secrets/db_password | grep -qx '400 1000' && ok "secret app : mode 400, uid 1000" || ko "droits du secret app"
  D exec "$db" stat -c '%a %u' /run/secrets/db_password | grep -qx '400 999' && ok "secret db : mode 400, uid 999" || ko "droits du secret db"
  cli node -e "require('dns').lookup('db', e => process.exit(e && e.code === 'ENOTFOUND' ? 0 : 1))" && ok "« db » non résolu depuis le réseau front (clients de test)" || ko "db joignable depuis front"
  endpoint_none ${STACK}_db && ok "base : aucun port publié" || ko "base publiée"
  for s in app db; do absent "mot de passe absent des journaux du service $s" "$PW" D service logs ${STACK}_$s; done
  [ $fails = 0 ]
}
step secret-hors-spec-et-journaux CA-B1 secret_checks

ingress_demo() {
  echo "Démonstration : publication par l'ingress Swarm (routing mesh), puis retrait."
  D service update --detach=false --publish-add published=$INGRESS_PORT,target=8080 ${STACK}_app 2>&1 | quiet
  wait_tasks 1
  echo "Endpoint.Ports : $(D service inspect ${STACK}_app --format '{{json .Endpoint.Ports}}')"
  echo "## écoutes dans le moteur dédié :"; docker exec $DIND netstat -ltn | grep ":$INGRESS_PORT "
  local via_ip via_lo hostss rc_lo=0
  via_ip=$(qa_http_code http://$DIND_IP:$INGRESS_PORT/healthz -m 3)
  via_lo=$(curl -s -m 3 -o /dev/null -w '%{http_code}' http://127.0.0.1:$INGRESS_PORT/healthz) || rc_lo=$?
  echo "curl 127.0.0.1:$INGRESS_PORT : rc=$rc_lo (7 = connexion refusée ; tout autre code = aucun verdict)"
  hostss=$(ss -ltnH "sport = :$INGRESS_PORT" | wc -l)
  echo "hôte -> IP du nœud ($DIND_IP, bridge $NET) : HTTP $via_ip   (l'ingress écoute sur TOUTES les interfaces du nœud)"
  echo "hôte -> 127.0.0.1:$INGRESS_PORT : HTTP $via_lo   (000 = refusé : rien n'est publié sur l'hôte)"
  echo "écoutes de l'hôte sur $INGRESS_PORT : $hostss ; docker port $DIND : [$(docker port $DIND)]"
  echo "écoutes de l'hôte sur les ports Swarm 2377/7946 : $(ss -ltnH | grep -cE ':(2377|7946) ')"
  # Le retrait désigne le port CIBLE (8080) : avec le port publié, rien n'est retiré (constaté au passage 2).
  D service update --detach=false --publish-rm 8080 ${STACK}_app 2>&1 | quiet
  wait_tasks 1
  echo "après retrait : Endpoint.Ports=$(D service inspect ${STACK}_app --format '{{json .Endpoint.Ports}}')"
  [ "$via_ip" = 200 ] && [ "$via_lo" = 000 ] && [ "$rc_lo" = 7 ] && [ "$hostss" = 0 ] && [ -z "$(docker port $DIND)" ] && endpoint_none ${STACK}_app
}
step isolement-ingress CA-B1 ingress_demo

relais_etudiant() {
  echo "Commande du guide (moteur dédié du binôme), port $RELAY_PORT au lieu de 8080 :"
  D run -d --name guildops-acces --network ${STACK}_front -p 127.0.0.1:$RELAY_PORT:8080 \
    -v "$kit/deploy/swarm/relais-loopback.mjs:/relais.mjs:ro" "$GUILDOPS_IMAGE_A" node /relais.mjs >/dev/null || return 1
  sleep 1; D logs guildops-acces; echo "docker port guildops-acces : $(D port guildops-acces)"
  qa_exec_proven docker exec $DIND
  local lo ext o; lo=$(docker exec $DIND wget -qO- http://127.0.0.1:$RELAY_PORT/healthz 2>&1)
  if o=$(docker exec $DIND wget -T 3 -qO- http://$DIND_IP:$RELAY_PORT/healthz 2>&1); then ext=joignable
  elif grep -q 'Connection refused' <<<"$o"; then ext=refusé
  else ext="indéterminé ($(head -c 120 <<<"$o"))"; fi
  echo "loopback du nœud : $lo ; IP du nœud : $ext"
  D rm -f guildops-acces >/dev/null
  [ "$lo" = '{"status":"ok"}' ] && [ "$ext" = refusé ]
}
step relais-loopback-guide CA-B1 relais_etudiant

acces_up() {
  echo "Qualification uniquement : le loopback du dind n'est pas joignable depuis l'hôte. Relais du dind lié à"
  echo "l'IP du nœud ($DIND_IP:$RELAY_PORT, bridge dédié), puis saut lié au loopback de l'hôte 127.0.0.1:$HOP_PORT."
  D run -d --name guildops-acces --network ${STACK}_front -p $DIND_IP:$RELAY_PORT:8080 \
    -v "$kit/deploy/swarm/relais-loopback.mjs:/relais.mjs:ro" "$GUILDOPS_IMAGE_A" node /relais.mjs >/dev/null || return 1
  RELAIS_ECOUTE=127.0.0.1:$HOP_PORT RELAIS_CIBLE=$DIND_IP:$RELAY_PORT nohup node "$kit/deploy/swarm/relais-loopback.mjs" > "$out/navigateur/saut-hote.log" 2>&1 &
  echo $! > "$work/hop.pid"
  for i in $(seq 20); do curl -fsS -m 2 http://127.0.0.1:$HOP_PORT/readyz && echo && break; sleep 0.5; done
  echo "écoute de l'hôte : $(ss -ltnH "sport = :$HOP_PORT" | awk '{print $4}')"
  [ "$(ss -ltnH "sport = :$HOP_PORT" | awk '{print $4}')" = "127.0.0.1:$HOP_PORT" ]
}
step acces-navigateur-loopback CA-B1 acces_up
navigateur() { mkdir -p "$out/navigateur/$2" && cd "$out/navigateur/$2" && tasks_table && E2E_URL=http://127.0.0.1:$HOP_PORT E2E_RENDERER=$1 node "$game/tests/e2e/browser.mjs"; }
step navigateur-3d-1-replique CA-B2 navigateur 3d 1-replique

scale3() {
  local t0; t0=$(date +%s)
  echo "docker service scale ${STACK}_app=3"; D service scale --detach=false ${STACK}_app=3 2>&1 | quiet
  wait_tasks 3; echo "convergence 1 -> 3 en $(( $(date +%s)-t0 )) s"
  D service ls --format '{{.Name}} {{.Replicas}}'; tasks_table
  [ "$(app_tasks | wc -l)" = 3 ] && [ "$(D service ls --filter name=${STACK}_app --format '{{.Replicas}}')" = 3/3 ]
}
step passage-1-a-3 CA-B2 scale3
step navigateur-2d-3-repliques CA-B2 navigateur 2d 3-repliques
acces_down() { kill "$(cat "$work/hop.pid")" && rm -f "$work/hop.pid"; D rm -f guildops-acces >/dev/null; sleep 1; echo "écoutes 18110-18119 de l'hôte : $(ss -ltnH | grep -cE ':1811[0-9] ')"; ! ss -ltnH | grep -qE ':1811[0-9] '; }
step acces-navigateur-ferme CA-B1 acces_down

phase1_destroy() {
  echo "docker stack rm $STACK ; volume supprimé : la phase 2 exige une base NEUVE"
  D stack rm --detach=false $STACK 2>&1 | quiet; wait_gone || return 1
  D volume rm ${STACK}_db-data || return 1
  echo "secret externe conservé (non géré par la pile) : $(D secret ls --format '{{.Name}}')"
  [ -z "$(D volume ls -q)" ]
}
step phase1-destruction CA-B5 phase1_destroy

# =====================================================================================
# 3. Phase 2 — base neuve, démarrage SIMULTANÉ de 3 répliques (CA-B2)
# =====================================================================================
deploy_db_neuve() {
  deploy 0 "$GUILDOPS_IMAGE_A" || return 1; wait_db_healthy || return 1
  echo "volume : $(D volume inspect ${STACK}_db-data --format '{{.Name}} créé {{.CreatedAt}}')"
  local nt; nt=$(psql_ -c "select count(*) from information_schema.tables where table_schema='public'")
  echo "tables publiques avant l'application : $nt"
  # Configuration de test réversible : journaliser toute attente de verrou > 5 ms (dont le verrou advisory 105001).
  psql_ -c "ALTER SYSTEM SET log_lock_waits = on" -c "ALTER SYSTEM SET deadlock_timeout = '5ms'" -c "SELECT pg_reload_conf()" >/dev/null
  echo "log_lock_waits=$(psql_ -c 'show log_lock_waits') deadlock_timeout=$(psql_ -c 'show deadlock_timeout')"
  [ "$nt" = 0 ]
}
step base-neuve CA-B2 deploy_db_neuve

simultane() {
  local t0; t0=$(date -u +%FT%T.%3NZ)
  echo "docker service scale ${STACK}_app=3 (0 -> 3 : trois tâches créées ensemble sur base vide) à $t0"
  D service scale --detach=false ${STACK}_app=3 2>&1 | quiet
  wait_tasks 3
  D service ls --format '{{.Name}} {{.Replicas}}'
  echo "## historique des tâches (un échec ou un redémarrage y apparaîtrait)"
  D service ps ${STACK}_app --format '{{.Name}} {{.ID}} desired={{.DesiredState}} {{.CurrentState}} {{.Error}}'
  for c in $(D ps -q --filter label=com.docker.swarm.service.name=${STACK}_app); do D inspect "$c" --format '{{.Name}} démarré={{.State.StartedAt}} santé={{.State.Health.Status}}'; done
  echo "## journaux applicatifs"; D service logs --timestamps ${STACK}_app 2>&1 | sort
  echo "## PostgreSQL depuis $t0 : attentes/acquisitions de verrou, erreurs"
  D service logs --since "$t0" ${STACK}_db 2>&1 | grep -E 'advisory|ERROR|FATAL|duplicate|deadlock' || echo "(aucune ligne : aucune attente > 5 ms ni erreur journalisée)"
  local tables versions; tables=$(psql_ -c "select string_agg(table_name, ',' order by table_name) from information_schema.tables where table_schema='public'")
  echo "tables : $tables"
  # Baseline 4ea018b : migrations versionnées (001, 002) ; 3 démarrages simultanés ne doivent appliquer chacune qu'UNE fois.
  versions=$(psql_ -c "select string_agg(version, ',' order by version) from schema_migrations"); echo "schema_migrations : $versions"
  psql_ -c "ALTER SYSTEM RESET log_lock_waits" -c "ALTER SYSTEM RESET deadlock_timeout" -c "SELECT pg_reload_conf()" >/dev/null
  echo "configuration de test annulée : log_lock_waits=$(psql_ -c 'show log_lock_waits') deadlock_timeout=$(psql_ -c 'show deadlock_timeout')"
  local applogs; applogs=$(D service logs ${STACK}_app 2>&1) || { echo "KO journaux app illisibles : aucun verdict"; return 1; }
  [ "$(D service ps -q ${STACK}_app | wc -l)" = 3 ] && [ "$(app_tasks | wc -l)" = 3 ] && [ "$tables" = interactions,inventory,players,quest_progress,schema_migrations ] && [ "$versions" = 001,002 ] \
    && ! grep -qE 'Error|error|duplicate|Database pool' <<<"$applogs"
}
step demarrage-simultane-3-repliques CA-B2 simultane

connexions_pg() {
  echo "max_connections=$(psql_ -c 'show max_connections') ; pool pg du jeu : max 10 par réplique"
  echo "## pg_stat_activity : connexions clientes par application_name (= guildops-<ID du conteneur>), adresse source et état"
  psql_ -F ' ' -c "select application_name, coalesce(host(client_addr),'socket-local'), state, count(*) from pg_stat_activity where backend_type='client backend' and datname='guildops' and pid <> pg_backend_pid() group by 1,2,3 order by 1,2,3"
  echo "## conteneurs applicatifs en cours (ID court = HOSTNAME) et adresses de tâche sur le réseau back"
  for c in $(D ps -q --filter label=com.docker.swarm.service.name=${STACK}_app --filter status=running); do D inspect "$c" --format "$c {{.Name}} back={{(index .NetworkSettings.Networks \"${STACK}_back\").IPAddress}}"; done
  local names ids total addrs; names=$(psql_ -c "select distinct application_name from pg_stat_activity where backend_type='client backend' and datname='guildops' and application_name like 'guildops-%'" | sort)
  ids=$(D ps -q --filter label=com.docker.swarm.service.name=${STACK}_app --filter status=running | sed 's/^/guildops-/' | sort)
  addrs=$(psql_ -c "select string_agg(distinct host(client_addr), ' ') from pg_stat_activity where backend_type='client backend' and datname='guildops'")
  total=$(psql_ -c "select count(*) from pg_stat_activity where backend_type='client backend' and pid <> pg_backend_pid()")
  echo "adresses sources vues par PostgreSQL : $addrs (via la VIP de « db », IPVS masque l'adresse des tâches : NAT du répartiteur)"
  echo "connexions clientes : $total ; budget 3 x 10 = 30 (40 pendant un update start-first) <= max_connections"
  [ -n "$names" ] && [ "$names" = "$ids" ] && [ "$total" -le 30 ]
}
step connexions-pg-3-repliques CA-B2 connexions_pg

# =====================================================================================
# 4. Invariant métier inter-répliques (CA-B3) — pilote commun qualification/lib/invariant.mjs
# =====================================================================================
inv_setup() { tasks_table; cli node /drv/invariant.mjs setup --target r1=http://$(app_tasks | head -1 | awk '{print $3}'):8080 --state /work/inv-state.json; }
inv_verify() { tasks_table; cli node /drv/invariant.mjs verify $(targets) --state /work/inv-state.json; }
inv_concurrent() {
  tasks_table; local ips rc=0 i j; mapfile -t ips < <(app_tasks | awk '{print $3}')
  for i in $(seq 0 $(( ${#ips[@]} - 1 ))); do j=$(( (i+1) % ${#ips[@]} ))
    echo "## concurrence même clé : r$((i+1)) / r$((j+1))"
    cli node /drv/invariant.mjs concurrent --target r$((i+1))=http://${ips[$i]}:8080 --target r$((j+1))=http://${ips[$j]}:8080 || rc=1
  done; [ ${#ips[@]} -ge 2 ] && return $rc; }
step invariant-creation CA-B3 inv_setup
step invariant-lecture-3-repliques CA-B3 inv_verify
step invariant-concurrence-paires CA-B3 inv_concurrent

# =====================================================================================
# 5. Charge bornée 1 vs 3 répliques, entrelacée, 3 répétitions chacune (CA-B3)
# =====================================================================================
charge() { # charge REPLIQUES REPETITION
  local r=$1 i=$2 base=charge/charge-r$1-$2
  D service scale --detach=false ${STACK}_app=$r 2>&1 | quiet; wait_tasks "$r" || { echo "convergence à $r KO"; return 1; }
  tasks_table; local ips; ips=$(app_tasks | awk '{print $3}')
  cli node /swarm/analyse-mesures.mjs metriques $ips > "$work/m0.jsonl"
  echo "node scripts/load.mjs --base http://app:8080 --journeys 50 --concurrency 5 (client dans le réseau front, cible = VIP du service)"
  cli node /scripts/load.mjs --base http://app:8080 --journeys 50 --concurrency 5 --out /out/$base; local rc=$?
  echo "## connexions PostgreSQL juste après la charge (pool : connexions inactives gardées 10 s)"
  psql_ -F ' ' -c "select application_name, count(*) from pg_stat_activity where backend_type='client backend' and datname='guildops' and pid <> pg_backend_pid() group by 1 order by 1"
  cli node /swarm/analyse-mesures.mjs metriques $ips > "$work/m1.jsonl"
  echo "## requêtes /api servies par chaque tâche pendant la charge (compteurs /metrics par processus)"
  jq -rn --slurpfile a "$work/m0.jsonl" --slurpfile b "$work/m1.jsonl" '$b[] as $x | ($a[] | select(.ip == $x.ip)) as $y | "\($x.ip) \($x.requetes_api - $y.requetes_api)"'
  jq -c '{requests, errors, failed_journeys, throughput_req_s, overall}' "$out/$base.json"
  [ $rc = 0 ] && jq -e '.requests == 250 and .errors == 0 and .failed_journeys == 0' "$out/$base.json" >/dev/null
}
for i in 1 2 3; do
  step "charge-1-replique-essai$i" CA-B3 charge 1 "$i"
  step "charge-3-repliques-essai$i" CA-B3 charge 3 "$i"
done
charge_analyse() {
  node "$kit/deploy/swarm/analyse-mesures.mjs" charge "$out"/charge/charge-r*.json > "$out/charge/analyse.json" || return 1
  jq -r '.executions[] | [.fichier, .repliques, .requetes, .erreurs, .parcours_en_echec, .debit_req_s, .p50_ms, .p95_ms, .p99_ms, .max_ms] | @tsv' "$out/charge/analyse.json" \
    | (echo -e "fichier\trépliques\trequêtes\terreurs\tparcours_KO\treq/s\tp50\tp95\tp99\tmax"; cat) | column -t
  jq '.synthese' "$out/charge/analyse.json"
  [ "$(jq '[.executions[] | select(.repliques == 1)] | length' "$out/charge/analyse.json")" -ge 3 ] && [ "$(jq '[.executions[] | select(.repliques == 3)] | length' "$out/charge/analyse.json")" -ge 3 ]
}
step charge-analyse-1-vs-3 CA-B3 charge_analyse
step invariant-apres-charge CA-B3 inv_verify

# =====================================================================================
# 6. Sonde active pendant update a -> b, rollback, échec provoqué + rollback automatique (CA-B3, CA-B4)
# =====================================================================================
: > "$out/sonde/evenements.tsv"
sonde_start() {
  D run -d --name guildops-sonde --network ${STACK}_front --user "$(id -u):$(id -g)" -v "$game/scripts:/scripts:ro" -v "$out:/out" \
    "$GUILDOPS_IMAGE_A" node /scripts/probe.mjs --base http://app:8080 --interval-ms 250 --timeout-ms 2000 --out /out/sonde/sonde.csv >/dev/null || return 1
  for i in $(seq 30); do grep -q ',game,200,true,' "$out/sonde/sonde.csv" 2>/dev/null && break; sleep 1; done
  local first; first=$(grep -m1 ',game,200,true,' "$out/sonde/sonde.csv" | cut -d, -f1)
  echo "sonde : scripts/probe.mjs toutes les 250 ms (healthz, readyz, route de jeu) vers la VIP app:8080"
  echo "premier succès constaté (route de jeu) : $first"; ev sonde-active
  echo "référence de 10 s avant tout changement"; sleep 10
  [ -n "$first" ]
}
pg_sampler() { # échantillonne pg_stat_activity chaque seconde jusqu'à l'arrêt (fichier CSV)
  while [ -f "$work/sampler.on" ]; do
    printf '%s,%s\n' "$(date -u +%T)" "$(D exec "$(db_container)" psql -U guildops -d guildops -X -At -c "select count(*) from pg_stat_activity where backend_type='client backend' and datname='guildops' and pid <> pg_backend_pid()" 2>/dev/null)"
    sleep 1; done; }
revision_check() { # revision_check a|b
  local want=$1 img bad=0 c line rev; [ "$want" = a ] && img=$GUILDOPS_IMAGE_A || img=$GUILDOPS_IMAGE_B
  wait_tasks 3
  D service inspect ${STACK}_app --format 'spec={{.Spec.TaskTemplate.ContainerSpec.Image}} | état={{.UpdateStatus.State}} | {{.UpdateStatus.Message}}'
  echo "répliques : $(D service ls --filter name=${STACK}_app --format '{{.Replicas}}')"
  echo "## image effectivement utilisée par chaque tâche en cours (référence, ID local, label de révision)"
  for c in $(D ps -q --filter label=com.docker.swarm.service.name=${STACK}_app --filter status=running); do
    line=$(D inspect "$c" --format '{{.Name}} {{.Config.Image}} {{.Image}}'); rev=$(D image inspect -f '{{index .Config.Labels "infal105.revision"}}' "$(echo "$line" | awk '{print $3}')")
    echo "$line révision=$rev"
    [ "$(echo "$line" | awk '{print $2}')" = "$img" ] && [ "$rev" = "$want" ] || bad=1
  done
  [ $bad = 0 ] && [ "$(app_tasks | wc -l)" = 3 ]
}
wait_state() { local s; for i in $(seq 180); do s=$(D service inspect ${STACK}_app --format '{{.UpdateStatus.State}}'); echo "$s" | grep -qE "^($1)$" && return 0; sleep 1; done; return 1; }
update_ab() {
  echo "GUILDOPS_IMAGE=\$GUILDOPS_IMAGE_B APP_REPLICAS=3 docker stack deploy --detach=false -c deploy/swarm/stack.yaml $STACK"
  echo "(révision b : même SHA, mêmes calques, seul le label infal105.revision diffère — observe l'orchestrateur, pas une nouvelle version du jeu)"
  ev update-a-b; local t0; t0=$(date +%s); deploy 3 "$GUILDOPS_IMAGE_B"; local rc=$?; ev apres-update
  wait_state completed; echo "update convergée en $(( $(date +%s)-t0 )) s (rc=$rc)"
  D service ps ${STACK}_app --format '{{.Name}} {{.Image}} desired={{.DesiredState}} {{.CurrentState}}' | head -9
  [ $rc = 0 ] && revision_check b
}
rollback_manuel() {
  echo "docker service rollback ${STACK}_app"
  ev rollback; local t0; t0=$(date +%s); D service rollback --detach=false ${STACK}_app 2>&1 | quiet; local rc=${PIPESTATUS[0]}; ev apres-rollback
  wait_state rollback_completed; echo "rollback convergé en $(( $(date +%s)-t0 )) s (rc=$rc)"
  echo "NB : la spécification déployée (a) diffère maintenant du dernier « stack deploy » (b) : redéployer le fichier relancerait b."
  [ $rc = 0 ] && revision_check a
}
echec_auto() {
  echo "Échec PROVOQUÉ par une configuration de déploiement identifiée et réversible (le jeu n'est pas modifié) :"
  echo "  docker service update --image \$GUILDOPS_IMAGE_B --health-cmd 'exit 1' --health-interval 2s --health-retries 2 --health-start-period 0s ${STACK}_app"
  echo "Attendu : la nouvelle tâche ne devient jamais saine -> failure_action=rollback -> retour automatique à la spec précédente."
  local hc0 hc1 st t0; hc0=$(D service inspect ${STACK}_app --format '{{json .Spec.TaskTemplate.ContainerSpec.Healthcheck}}')
  ev echec-provoque; t0=$(date +%s)
  D service update --detach=false --image "$GUILDOPS_IMAGE_B" --health-cmd 'exit 1' --health-interval 2s --health-retries 2 --health-start-period 0s ${STACK}_app 2>&1 | quiet
  echo "code retour de docker service update : ${PIPESTATUS[0]}"
  wait_state 'rollback_completed|rollback_paused|paused'; ev apres-echec
  st=$(D service inspect ${STACK}_app --format '{{.UpdateStatus.State}}'); hc1=$(D service inspect ${STACK}_app --format '{{json .Spec.TaskTemplate.ContainerSpec.Healthcheck}}')
  echo "état final : $st en $(( $(date +%s)-t0 )) s ; message : $(D service inspect ${STACK}_app --format '{{.UpdateStatus.Message}}')"
  echo "healthcheck d'origine rétabli : $([ "$hc0" = "$hc1" ] && echo oui || echo non) ; aucun rollback manuel relancé"
  D service ps ${STACK}_app --format '{{.Name}} {{.Image}} desired={{.DesiredState}} {{.CurrentState}} {{.Error}}' | head -12
  [ "$st" = rollback_completed ] && [ "$hc0" = "$hc1" ] && revision_check a
}
sonde_stop() {
  ev fin-sonde; D stop -t 10 guildops-sonde >/dev/null; echo "## sortie de la sonde"; D logs guildops-sonde 2>&1; D rm guildops-sonde >/dev/null
  rm -f "$work/sampler.on"; sleep 2
  node "$kit/deploy/swarm/analyse-mesures.mjs" sonde "$out/sonde/sonde.csv" "$out/sonde/evenements.tsv" > "$out/sonde/analyse.json" || return 1
  echo "## événements"; cat "$out/sonde/evenements.tsv"
  echo "## par phase (route de jeu : n / erreurs / p50 / p95 / max ms / plus longue série d'échecs)"
  jq -r '.phases[] | [.phase, .mesures, (.sondes.game.n // 0), (.sondes.game.erreurs // 0), .sondes.game.p50_ms, .sondes.game.p95_ms, .sondes.game.max_ms, .sondes.game.plus_longue_serie_echecs.n, ((.sondes.healthz.erreurs // 0) + (.sondes.readyz.erreurs // 0))] | @tsv' "$out/sonde/analyse.json" \
    | (echo -e "phase\tmesures\tgame_n\tgame_err\tp50\tp95\tmax\tserie_echecs\terr_health+ready"; cat) | column -t
  echo "## erreurs (200 premières)"; jq -c '.erreurs[]' "$out/sonde/analyse.json"
  echo "connexions PostgreSQL clientes pendant la phase (échantillon 1 s) : max $(cut -d, -f2 "$out/sonde/pg-connexions.csv" | sort -n | tail -1)"
  local first last up end; first=$(jq -r .premier_succes_game "$out/sonde/analyse.json"); last=$(jq -r .derniere_mesure "$out/sonde/analyse.json")
  up=$(grep -P '\tupdate-a-b$' "$out/sonde/evenements.tsv" | cut -f1); end=$(grep -P '\tapres-echec$' "$out/sonde/evenements.tsv" | cut -f1)
  echo "premier succès $first < update $up ; dernière mesure $last > fin de l'échec provoqué $end"
  [[ "$first" < "$up" ]] && [[ "$last" > "$end" ]]
}
step sonde-demarree CA-B3 sonde_start
touch "$work/sampler.on"; pg_sampler > "$out/sonde/pg-connexions.csv" 2>&1 &
step update-a-vers-b CA-B4 update_ab
step invariant-apres-update CA-B4 inv_verify
step rollback-vers-a CA-B4 rollback_manuel
step invariant-apres-rollback CA-B4 inv_verify
step echec-et-rollback-automatique CA-B4 echec_auto
step invariant-apres-rollback-auto CA-B4 inv_verify
step concurrence-apres-rollback-auto CA-B4 inv_concurrent
step sonde-analyse CA-B3 sonde_stop

# =====================================================================================
# 7. Secrets absents des preuves, puis nettoyage complet vérifié (CA-B5)
# =====================================================================================
grep_secrets() {
  D service logs --timestamps ${STACK}_app > "$out/journal-service-app.log" 2>&1
  D service logs --timestamps ${STACK}_db > "$out/journal-service-db.log" 2>&1
  local fails=0 hits rc ids spec c
  # nulle_part LIBELLÉ grep-options MOTIF : grep rc=1 (aucune occurrence) exigé ; rc>=2 = aucun verdict.
  nulle_part() { rc=0; hits=$(grep -rl "$2" -- "$3" "$out") || rc=$?
    case $rc in 1) echo "OK $1";; 0) echo "KO $1 : $hits"; fails=1;; *) echo "KO $1 : grep en erreur (rc=$rc), aucun verdict"; fails=1;; esac; }
  nulle_part "mot de passe absent de tous les fichiers de preuve ($(find "$out" -type f | wc -l) fichiers)" -F "$PW"
  if spec=$(D service inspect ${STACK}_app ${STACK}_db); then grep -qF -- "$PW" <<<"$spec" && { echo "KO spec"; fails=1; } || echo "OK mot de passe absent des spécifications de service"
  else echo "KO spécifications illisibles"; fails=1; fi
  if ids=$(D ps -q) && [ -n "$ids" ]; then
    for c in $ids; do spec=$(D inspect "$c") || { echo "KO inspect $c illisible"; fails=1; continue; }; grep -qF -- "$PW" <<<"$spec" && { echo "KO inspect $c"; fails=1; }; done
    echo "contrôlé : docker inspect des $(wc -w <<<"$ids") conteneurs"
  else echo "KO liste des conteneurs illisible ou vide"; fails=1; fi
  nulle_part "aucun jeton de jonction Swarm" -E 'SWMTKN-'
  nulle_part "aucun jeton de session de joueur (l'état du pilote reste dans le dossier de travail)" -E '"token" *:'
  nulle_part "aucune URL PostgreSQL avec mot de passe" -E 'postgres://[^:]+:[^@$ ]+@'
  return $fails
}
step grep-anti-secret CA-B1 grep_secrets
step nettoyage-complet CA-B5 nettoyage
cleanup_done=1

# Chemins absolus remplacés par <racine> dans les journaux texte
racine=$(dirname "$kit")
grep -rlF "$racine" "$out" --include='*.log' --include='*.tsv' --include='*.json' --include='*.csv' --include='*.txt' | xargs -r sed -i "s#$racine#<racine>#g"
echo; column -t -s $'\t' "$results"
[ $failed -eq 0 ]
