#!/usr/bin/env bash
# Recette CA-C1 à CA-C5 du lot C (TP04 kind) sur le VÉRITABLE MMO, images du verrou par digest.
# Rejoue les outils existants (scripts/probe.mjs et tests/e2e/browser.mjs du jeu, pilote commun
# qualification/lib/invariant.mjs) : aucune nouvelle suite métier.
#
# Usage : deploy/kind/recette.sh CHECKOUT_DU_JEU [DOSSIER_SORTIE]
# Prérequis : moteur Docker de labo, kind v0.20.0, kubectl, Node 22, Chrome, jq, openssl, ss ;
#   registre de labo infal105-registry (127.0.0.1:5105) contenant la révision « a » du verrou ;
#   aucun cluster kind « infal105-lab » ; ports 127.0.0.1:18120-18129 libres.
# Ressources créées (toutes détruites en fin de recette) : cluster kind infal105-lab, son nœud et
#   son volume anonyme, kubeconfig ISOLÉ dans qualification/lot-c/work (le ~/.kube/config de
#   l'utilisateur n'est pas modifié), réseau Docker « kind » s'il n'existait pas, attachement de
#   infal105-registry à ce réseau. Namespaces : infal105 (socle) et infal105-jetable (démonstrations
#   destructives : jamais dans le socle).
# Toutes les commandes kubectl portent --context kind-infal105-lab et -n explicite.
# Un contrôle en échec n'arrête pas la recette (preuve conservée) ; le code de sortie, si.
# Fail-closed (corrections du lot A, qualification/lib/qa-lib.sh) : une erreur d'outillage (kubectl,
# kind, docker, grep) n'est jamais lue comme « absence » ni comme l'échec attendu d'un négatif.
# Les fonctions qa_* (qa_die) ne s'appellent que dans chk (sous-shell) : elles n'arrêtent pas la recette.
set -uo pipefail
kit=$(cd "$(dirname "$0")/../.." && pwd)
. "$kit/qualification/lib/qa-lib.sh"
game=$(cd "${1:?usage: recette.sh CHECKOUT_DU_JEU [SORTIE]}" && pwd)
out=$(mkdir -p "${2:-$kit/qualification/lot-c/logs/recette}" && cd "${2:-$kit/qualification/lot-c/logs/recette}" && pwd)
work="$kit/qualification/lot-c/work"; rm -rf "$work"; mkdir -p "$work/e2e"; chmod 700 "$work"
racine=$(dirname "$kit")
results="$out/results.tsv"; printf 'n\tcontrole\tcritere\tstatut\tduree_s\tjournal\n' > "$results"

CLUSTER=infal105-lab CTX=kind-infal105-lab NS=infal105 NSJ=infal105-jetable
NODE=infal105-lab-control-plane REG=infal105-registry PF_PORT=18120 API_PORT=18129
export KUBECONFIG="$work/kubeconfig"
k()  { kubectl --context "$CTX" -n "$NS" "$@"; }
kj() { kubectl --context "$CTX" -n "$NSJ" "$@"; }
ts() { date -u +%FT%T.%3NZ; }
run() { # journalise la commande EXPANSÉE (contexte et namespace visibles), puis l'exécute
  local c="$*"
  case $1 in
    k) c="kubectl --context $CTX -n $NS ${*:2}";; kj) c="kubectl --context $CTX -n $NSJ ${*:2}";;
    inv) c="kubectl --context $CTX -n $NS exec guildops-outils -- node /outils/invariant.mjs ${*:2}";;
  esac
  echo "\$ $c"; "$@"; }
LAPP='app.kubernetes.io/component=app' LDB='app.kubernetes.io/component=db'

n=0 failed=0 ABORT=0
step() { # step NOM CRITERE fonction... : exécutée dans le shell courant (l'état est partagé)
  local name=$1 crit=$2; shift 2; n=$((n+1)); local log; log=$(printf '%02d-%s.log' "$n" "$name"); local t0; t0=$(date +%s)
  echo "== [$n] $name ($crit)"
  if [ "$ABORT" = 1 ] && [ "${ALWAYS:-0}" != 1 ]; then
    echo "SKIP : prérequis en échec" > "$out/$log"
    printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$n" "$name" "$crit" "SKIP(prerequis)" 0 "$log" >> "$results"; echo "   -> SKIP"; return
  fi
  CHK_FAIL=0
  "$@" > "$out/$log" 2>&1; local rc=$?
  [ "$CHK_FAIL" -gt 0 ] && [ $rc -eq 0 ] && rc=1
  local st=PASS; [ $rc -eq 0 ] || { st="FAIL(rc=$rc)"; failed=$((failed+1)); }
  printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$n" "$name" "$crit" "$st" "$(( $(date +%s)-t0 ))" "$log" >> "$results"
  echo "   -> $st"
}
# absent_k8s RESSOURCE... : la lecture doit échouer avec NotFound ; toute autre erreur = aucun verdict.
absent_k8s() { local o; if o=$(kubectl --context "$CTX" "$@" 2>&1); then echo "encore présent : $*"; return 1; fi
  grep -q 'NotFound' <<<"$o" || { echo "erreur d'outillage, aucun verdict : $(head -c 200 <<<"$o")"; return 2; }; }
# out_ok COMMANDE... : sortie de la commande, échec si la commande échoue (jamais de sortie vide par erreur).
out_ok() { local o; o=$("$@" 2>&1) || { echo "commande en échec : $*" >&2; return 2; }; printf '%s\n' "$o"; }
kind_has_cluster() { local l; l=$(kind get clusters 2>&1) || qa_die "kind get clusters en échec : $l"; grep -qx "$CLUSTER" <<<"$l"; }
chk() { # chk LIBELLÉ EXPRESSION : assertion journalisée, n'interrompt pas la fonction
  if ( eval "$2" ); then echo "OK  $1"; else echo "KO  $1"; CHK_FAIL=$((CHK_FAIL+1)); fi   # sous-shell : un « exit » n'arrête pas la recette
}

# --- Processus d'arrière-plan (port-forward, sondes, observateurs) ---
PF_PID='' PF_POD='' PF_LOG='' BG_PIDS=()
pf_start() { # pf_start SUFFIXE : port-forward du Service, lié au loopback ; -v=6 révèle le Pod choisi
  PF_LOG="$out/port-forward-$1.log"
  kubectl --context "$CTX" -n "$NS" port-forward --address 127.0.0.1 svc/guildops-app "$PF_PORT:8080" -v=6 > "$PF_LOG" 2>&1 &
  PF_PID=$!
  for _ in $(seq 40); do ss -ltn "sport = :$PF_PORT" | grep -q LISTEN && break; sleep 0.25; done
  PF_POD=$(grep -o 'pods/[^/]*/portforward' "$PF_LOG" | head -1 | cut -d/ -f2)
  echo "port-forward $1 : pid=$PF_PID, Pod choisi par kubectl = ${PF_POD:-inconnu}"
}
pf_alive() { # kill -0 réussit aussi sur un zombie : on exige en plus l'écoute effective du port
  [ -n "$PF_PID" ] && kill -0 "$PF_PID" 2>/dev/null && ss -ltn "sport = :$PF_PORT" | grep -q LISTEN; }
pf_stop() { if [ -n "$PF_PID" ]; then kill "$PF_PID" 2>/dev/null; wait "$PF_PID" 2>/dev/null; PF_PID=''; fi; }
watch_loop() { # watch_loop FICHIER COMMANDE... : horodate chaque changement de sortie
  local f=$1; shift
  ( prev=''; while :; do cur=$("$@" 2>&1); [ "$cur" != "$prev" ] && echo "$(date -u +%T.%3N) $cur"; prev=$cur; sleep 0.3; done ) > "$f" 2>&1 &
  BG_PIDS+=($!); WATCH_PID=$!
}
stop_pid() { kill "$1" 2>/dev/null; wait "$1" 2>/dev/null; true; }
eps_state() { kubectl --context "$CTX" -n "$NS" get endpointslices -l kubernetes.io/service-name=guildops-app \
  -o jsonpath='{range .items[*].endpoints[*]}{.targetRef.name}@{.addresses[0]} ready={.conditions.ready} serving={.conditions.serving} terminating={.conditions.terminating}; {end}'; }
count_state() { # count_state NAMESPACE SÉLECTEUR : « n=<nombre de Pods> <détail> » (Pods en arrêt compris)
  local s; s=$(kubectl --context "$CTX" -n "$1" get pods -l "$2" \
    -o jsonpath='{range .items[*]}{.metadata.name}/{.metadata.uid} phase={.status.phase} supprime={.metadata.deletionTimestamp} pret={.status.conditions[?(@.type=="Ready")].status}; {end}')
  echo "n=$(grep -o ';' <<<"$s" | wc -l) $s"; }
db_pods_state() { count_state "$NS" "$LDB"; }
# nom|uid|ip|prêt|redémarrages|suppression (séparateur | : un champ vide ne décale pas les colonnes)
app_pods() { k get pods -l "$LAPP" -o jsonpath='{range .items[*]}{.metadata.name}|{.metadata.uid}|{.status.podIP}|{.status.conditions[?(@.type=="Ready")].status}|{.status.containerStatuses[0].restartCount}|{.metadata.deletionTimestamp}{"\n"}{end}'; }
app_ready_ips() { app_pods | awk -F'|' '$3!="" && $6=="" {print $3}'; }   # Pods app non en cours de suppression
app_restarts() { k get pods -l "$LAPP" -o jsonpath='{range .items[*]}{.status.containerStatuses[0].restartCount}{"\n"}{end}' | awk '{s+=$1} END {print s+0}'; }
targets() { local i=0 a; for a in $(app_ready_ips); do i=$((i+1)); printf -- '--target r%s=http://%s:8080 ' "$i" "$a"; done; }
inv() { k exec guildops-outils -- node /outils/invariant.mjs "$@"; }
probe_svc_start() { # probe_svc_start NOM DUREE_S : sonde du Service DEPUIS le Pod client
  k exec guildops-outils -- node --preserve-symlinks-main /outils/probe.mjs --base http://guildops-app:8080 \
    --interval-ms 250 --duration-s "$2" --out "/work/$1.csv" > "$out/$1-service.console.log" 2>&1 &
  SVC_PROBE_PID=$!
}
probe_pf_start() { # probe_pf_start NOM DUREE_S : sonde du chemin port-forward, depuis l'hôte
  node "$game/scripts/probe.mjs" --base "http://127.0.0.1:$PF_PORT" --interval-ms 250 --duration-s "$2" \
    --out "$out/$1-port-forward.csv" > "$out/$1-port-forward.console.log" 2>&1 &
  PF_PROBE_PID=$!
}
first_ok_svc() { for _ in $(seq 80); do local l; l=$(k exec guildops-outils -- sh -c "grep -m1 ',true,' /work/$1.csv" 2>/dev/null); [ -n "$l" ] && { echo "$l"; return 0; }; sleep 0.25; done; return 1; }
first_ok_pf() { for _ in $(seq 80); do local l; l=$(grep -m1 ',true,' "$out/$1-port-forward.csv" 2>/dev/null); [ -n "$l" ] && { echo "$l"; return 0; }; sleep 0.25; done; return 1; }
synth() { node "$kit/deploy/kind/outils/synthese-sonde.mjs" "$1" > "${1%.csv}.synthese.json"
  jq -r '.sondes | to_entries[] | "  \(.key): \(.value.total) req., \(.value.echecs) échec(s), fenêtres=\([.value.fenetres_indisponibilite[] | "\(.debut)+\(.duree_ms // "?")ms[\(.codes|tostring)]"] | join(" "))"' "${1%.csv}.synthese.json"; }
cleanup_bg() { pf_stop; for p in "${BG_PIDS[@]}" ${SVC_PROBE_PID:-} ${PF_PROBE_PID:-}; do kill "$p" 2>/dev/null; done; wait 2>/dev/null; true; }
trap cleanup_bg EXIT

# =============================== Préflight ===============================
node "$kit/oci/lock.mjs" env > "$work/images.env"; set -a; . "$work/images.env"; set +a
preflight() {
  echo "date_utc=$(date -u +%FT%TZ)"; uname -srm; . /etc/os-release && echo "os=$PRETTY_NAME"
  docker version --format 'docker_server={{.Server.Version}} {{.Server.Os}}/{{.Server.Arch}}'
  kind version; kubectl version --client 2>&1 | head -1; node --version; google-chrome --version; jq --version; openssl version
  chk "scripts exécutés = HEAD du kit" 'qa_kit_clean "$kit" deploy/kind qualification/lib oci guildops.lock.json'
  node "$kit/oci/lock.mjs" check-checkout "$game" || CHK_FAIL=$((CHK_FAIL+1))
  grep -E 'IMAGE' "$work/images.env"
  local d="$kit/deploy/kind"
  chk "nœud kind = verrou ($KIND_NODE_IMAGE)" 'grep -qF "image: $KIND_NODE_IMAGE" "$d/kind-config.yaml"'
  chk "image app des manifestes = révision a du verrou" '[ "$(grep -hoE "image: 127\.0\.0\.1:5105/[^ ]+" "$d"/manifests/*.yaml "$d"/outils/*.yaml | sort -u)" = "image: $GUILDOPS_IMAGE_A" ]'
  chk "image postgres des manifestes = verrou" '[ "$(grep -hoE "image: postgres:[^ ]+" "$d"/manifests/*.yaml | sort -u)" = "image: $POSTGRES_IMAGE" ]'
  chk "aucun tag flottant (toute image a un digest)" '! grep -hE "^\s*image:" "$d"/kind-config.yaml "$d"/manifests/*.yaml "$d"/outils/*.yaml | grep -v "@sha256:"'
  chk "aucun cluster kind $CLUSTER (kind interrogé avec succès)" '! kind_has_cluster'
  chk "aucun conteneur, volume ni réseau $CLUSTER*" 'qa_assert_absent "$CLUSTER"'
  local busy=0; for p in $(seq 18120 18129); do ss -ltn "sport = :$p" | grep -q LISTEN && { echo "port $p occupé"; busy=1; }; done
  chk "ports 127.0.0.1:18120-18129 libres" '[ $busy = 0 ]'
  chk "registre de labo actif et révision a présente" '[ "$(curl -s -o /dev/null -w %{http_code} -H "Accept: application/vnd.oci.image.manifest.v1+json" http://127.0.0.1:5105/v2/infal105/guildops-mmo/manifests/${GUILDOPS_IMAGE_A##*@})" = 200 ]'
  KIND_NET_PREEXISTING=$(docker network ls -q --filter name=^kind$ | wc -l)
  echo "réseau docker kind préexistant : $KIND_NET_PREEXISTING (0 = sera créé par kind et supprimé au nettoyage s'il est vide)"
}
step preflight "CA-C1/C5" preflight
[ "$(cut -f4 "$results" | tail -1)" = PASS ] || { echo "préflight en échec, arrêt"; column -t -s $'\t' "$results"; exit 1; }

# =============================== CA-C1 : cluster et socle ===============================
cluster_create() {
  run kind create cluster --name "$CLUSTER" --config "$kit/deploy/kind/kind-config.yaml" --kubeconfig "$KUBECONFIG" --wait 180s || return 1
  local dir=/etc/containerd/certs.d/127.0.0.1:5105
  docker exec "$NODE" mkdir -p "$dir"
  printf '[host."http://%s:5000"]\n  capabilities = ["pull", "resolve"]\n' "$REG" | docker exec -i "$NODE" cp /dev/stdin "$dir/hosts.toml"
  echo "--- $dir/hosts.toml :"; docker exec "$NODE" cat "$dir/hosts.toml"
  if [ "$(docker inspect -f '{{json .NetworkSettings.Networks.kind}}' "$REG")" = null ]; then run docker network connect kind "$REG"; fi
  NODE_IP=$(docker inspect -f '{{(index .NetworkSettings.Networks "kind").IPAddress}}' "$NODE")
  NODE_VOL=$(docker inspect -f '{{range .Mounts}}{{if eq .Type "volume"}}{{.Name}}{{end}}{{end}}' "$NODE")
  echo "nœud=$NODE ip_reseau_kind=$NODE_IP volume_anonyme=$NODE_VOL image=$(docker inspect -f '{{.Config.Image}}' "$NODE")"
  run kubectl config get-contexts
  run k version 2>&1
  run k get nodes -o wide
  echo "--- ports publiés par le nœud :"; docker port "$NODE"
  chk "contexte kind-infal105-lab présent" 'kubectl config get-contexts -o name | grep -qx "$CTX"'
  chk "seul l API server est publié, sur 127.0.0.1:$API_PORT" '[ "$(docker port "$NODE")" = "6443/tcp -> 127.0.0.1:$API_PORT" ]'
  chk "nœud Ready" '[ "$(k get node "$NODE" -o jsonpath="{.status.conditions[?(@.type==\"Ready\")].status}")" = True ]'
  chk "image du nœud = verrou" '[ "$(docker inspect -f "{{.Config.Image}}" "$NODE")" = "$KIND_NODE_IMAGE" ]'
}
step cluster-creation "CA-C1" cluster_create
[ "$(cut -f4 "$results" | tail -1)" = PASS ] || ABORT=1

namespace_config() {
  run k apply -f "$kit/deploy/kind/namespace.yaml"
  DBPW=$(openssl rand -hex 16)   # jamais affiché ni écrit sur disque
  echo "\$ k create secret generic guildops-db --from-literal=POSTGRES_PASSWORD=<généré, non affiché>"
  k create secret generic guildops-db --from-literal=POSTGRES_PASSWORD="$DBPW"
  run k apply -f "$kit/deploy/kind/manifests/10-config.yaml"
  run k describe secret guildops-db
  echo "clés du Secret : $(k get secret guildops-db -o json | jq -c '.data | keys')"
  run k get configmap guildops-config -o yaml
  chk "namespace en Pod Security restricted" '[ "$(k get ns "$NS" -o jsonpath="{.metadata.labels.pod-security\.kubernetes\.io/enforce}")" = restricted ]'
  chk "Secret présent avec la seule clé POSTGRES_PASSWORD" '[ "$(k get secret guildops-db -o json | jq -c ".data | keys")" = "[\"POSTGRES_PASSWORD\"]" ]'
}
step namespace-config-secret "CA-C1" namespace_config

database() {
  T_PULL=$(date -u +%FT%TZ)
  run k apply -f "$kit/deploy/kind/manifests/20-db.yaml"
  run k rollout status statefulset/guildops-db --timeout=240s
  run k get pvc,pv,statefulset,pod,svc -l "$LDB" -o wide
  PVC_UID=$(k get pvc guildops-db-data -o jsonpath='{.metadata.uid}'); PV_NAME=$(k get pvc guildops-db-data -o jsonpath='{.spec.volumeName}')
  echo "PVC uid=$PVC_UID volume=$PV_NAME"
  run k get events --sort-by=.lastTimestamp
  chk "PVC Bound" '[ "$(k get pvc guildops-db-data -o jsonpath={.status.phase})" = Bound ]'
  chk "Pod guildops-db-0 prêt" '[ "$(k get pod guildops-db-0 -o jsonpath="{.status.conditions[?(@.type==\"Ready\")].status}")" = True ]'
  chk "image postgres tirée par digest du verrou" '[ "$(k get pod guildops-db-0 -o jsonpath="{.status.containerStatuses[0].imageID}")" = "docker.io/library/postgres@${POSTGRES_IMAGE##*@}" ]'
  chk "Service DB privé (ClusterIP, sans nodePort ni externalIP)" '[ "$(k get svc guildops-db -o jsonpath="{.spec.type}|{.spec.ports[0].nodePort}|{.spec.externalIPs}")" = "ClusterIP||" ]'
}
step base-pvc-service-prive "CA-C1" database

tools_pod() {
  echo "\$ k create configmap guildops-outils --from-file=probe.mjs=<jeu>/scripts/probe.mjs --from-file=common.mjs=<jeu>/scripts/lib/common.mjs --from-file=invariant.mjs=<kit>/qualification/lib/invariant.mjs"
  k create configmap guildops-outils --from-file=probe.mjs="$game/scripts/probe.mjs" \
    --from-file=common.mjs="$game/scripts/lib/common.mjs" --from-file=invariant.mjs="$kit/qualification/lib/invariant.mjs"
  run k apply -f "$kit/deploy/kind/outils/pod-outils.yaml"
  run k wait --for=condition=Ready pod/guildops-outils --timeout=180s
  run k exec guildops-outils -- ls -la /outils /outils/lib
  chk "Pod client prêt, hors du Service (component=outils)" '[ "$(k get pod guildops-outils -o jsonpath="{.metadata.labels.app\.kubernetes\.io/component}")" = outils ]'
}
step pod-client-outils "CA-C2" tools_pod

symlink_negative() {
  echo "## [négatif attendu] probe.mjs lancé SANS --preserve-symlinks-main depuis la ConfigMap (liens symboliques)"
  k exec guildops-outils -- node /outils/probe.mjs --base http://guildops-app:8080 --duration-s 2 --out /work/neg.csv; echo "code de sortie : $?"
  chk "échec silencieux reproduit : aucun CSV produit (exec prouvé, test -e rc=1)" 'qa_exec_proven k exec guildops-outils --; r=0; k exec guildops-outils -- test -e /work/neg.csv || r=$?; [ $r = 1 ]'
  echo "## avec --preserve-symlinks-main (contournement retenu)"
  k exec guildops-outils -- node --preserve-symlinks-main /outils/probe.mjs --base http://guildops-db:5432 --interval-ms 500 --duration-s 1 --out /work/pos.csv >/dev/null 2>&1
  run k exec guildops-outils -- head -2 /work/pos.csv
  chk "CSV produit avec le contournement" 'k exec guildops-outils -- grep -q "^ts,probe,status,ok,latency_ms,error" /work/pos.csv'
  k exec guildops-outils -- rm -f /work/pos.csv
}
step outillage-sonde-lien-symbolique "outillage" symlink_negative

app_start() {
  run k apply -f "$kit/deploy/kind/manifests/30-app.yaml"
  run k rollout status deployment/guildops-app --timeout=240s
  run k get deployment,replicaset,pods -l "$LAPP" -o wide
  run k get pods -l "$LAPP" -o jsonpath='{range .items[*]}{.metadata.name} init_fin={.status.initContainerStatuses[0].state.terminated.finishedAt} demarrage={.status.containerStatuses[0].state.running.startedAt} redemarrages={.status.containerStatuses[0].restartCount} imageID={.status.containerStatuses[0].imageID}{"\n"}{end}'
  local p starts=()
  for p in $(k get pods -l "$LAPP" -o name); do echo "--- journal $p"; k logs "$p" -c app; done
  for a in $(app_ready_ips); do
    local s; s=$(k exec guildops-outils -- node -e "fetch('http://$a:8080/metrics').then(r=>r.text()).then(t=>console.log(t.match(/guildops_process_start_time_seconds ([0-9.]+)/)[1]))")
    echo "processus $a : démarré à $s (epoch, /metrics)"; starts+=("$s")
  done
  local delta; delta=$(node -e "console.log(Math.abs(${starts[0]:-0}-${starts[1]:-0}).toFixed(3))")
  echo "écart de démarrage des deux processus : ${delta} s"
  echo "--- base : tables, erreurs, tirage par le miroir"
  run k exec guildops-db-0 -- psql -U guildops -d guildops -Atc "select tablename from pg_tables where schemaname='public' order by 1"
  echo "lignes ERROR/FATAL du journal postgres : $(k logs guildops-db-0 | grep -cE 'ERROR|FATAL')"
  echo "requêtes du nœud ($NODE_IP) au registre pour la révision a :"
  docker logs --since "$T_PULL" "$REG" 2>&1 | grep -F "$NODE_IP" | grep -F "${GUILDOPS_IMAGE_A##*@}" | grep -oE '"(GET|HEAD) [^"]+"' | sort | uniq -c
  chk "2 répliques disponibles" '[ "$(k get deployment guildops-app -o jsonpath={.status.availableReplicas})" = 2 ]'
  chk "0 redémarrage" '[ "$(app_restarts)" = 0 ]'
  chk "image app = révision a par digest" '[ "$(k get pods -l "$LAPP" -o jsonpath="{range .items[*]}{.status.containerStatuses[0].imageID}{\"\n\"}{end}" | sort -u)" = "$GUILDOPS_IMAGE_A" ]'
  chk "les deux processus prêts sur PostgreSQL" '[ "$(for p in $(k get pods -l "$LAPP" -o name); do k logs "$p" -c app; done | grep -c "GuildOps Web prêt — postgresql")" = 2 ]'
  chk "démarrages simultanés (écart < 2 s)" 'node -e "process.exit($delta < 2 ? 0 : 1)"'
  chk "schéma créé une fois : 3 tables" '[ "$(k exec guildops-db-0 -- psql -U guildops -d guildops -Atc "select count(*) from pg_tables where schemaname=\$\$public\$\$")" = 3 ]'
  chk "aucune erreur postgres pendant les migrations concurrentes" '[ "$(k logs guildops-db-0 | grep -cE "ERROR|FATAL")" = 0 ]'
  chk "image tirée du registre de labo via le miroir (?ns=127.0.0.1:5105)" 'docker logs --since "$T_PULL" "$REG" 2>&1 | grep -F "$NODE_IP" | grep -F "${GUILDOPS_IMAGE_A##*@}" | grep -q "ns=127.0.0.1"'
}
step app-2-repliques-demarrage-simultane "CA-C1/C2" app_start

service_eps() {
  run k get svc -o wide
  run k describe svc guildops-app
  run k get endpointslices -l kubernetes.io/service-name=guildops-app -o wide
  echo "conditions : $(eps_state)"
  chk "Services en ClusterIP uniquement" '[ "$(k get svc -o jsonpath="{range .items[*]}{.spec.type}{\"\n\"}{end}" | sort -u)" = ClusterIP ]'
  chk "2 endpoints prêts" '[ "$(k get endpointslices -l kubernetes.io/service-name=guildops-app -o jsonpath="{range .items[*].endpoints[?(@.conditions.ready==true)]}x{end}")" = xx ]'
  chk "endpoints = IP des deux Pods app" '[ "$(k get endpointslices -l kubernetes.io/service-name=guildops-app -o jsonpath="{range .items[*].endpoints[*]}{.addresses[0]}{\"\n\"}{end}" | sort)" = "$(app_ready_ips | sort)" ]'
}
step service-endpointslices "CA-C1" service_eps

resources() {
  local p
  for p in $(k get pods -l "$LAPP" -o name) pod/guildops-db-0; do
    local c=app; [ "$p" = pod/guildops-db-0 ] && c=postgres
    echo "$p : requests/limits=$(k get "$p" -o jsonpath="{.spec.containers[0].resources}") mémoire_actuelle=$(k exec "$p" -c $c -- cat /sys/fs/cgroup/memory.current) max=$(k exec "$p" -c $c -- cat /sys/fs/cgroup/memory.max) cpu.max=$(k exec "$p" -c $c -- cat /sys/fs/cgroup/cpu.max) cpu_usage_usec=$(k exec "$p" -c $c -- sh -c 'grep usage_usec /sys/fs/cgroup/cpu.stat | head -1')"
  done
  run k get pods -o custom-columns=POD:.metadata.name,QOS:.status.qosClass
  chk "limites mémoire appliquées (app 256 Mi, base 512 Mi)" '[ "$(k exec guildops-db-0 -- cat /sys/fs/cgroup/memory.max)" = 536870912 ] && for p in $(k get pods -l "$LAPP" -o name); do [ "$(k exec $p -c app -- cat /sys/fs/cgroup/memory.max)" = 268435456 ] || exit 1; done'
  chk "consommation app < 50 % de la limite au repos" 'for p in $(k get pods -l "$LAPP" -o name); do [ $(k exec $p -c app -- cat /sys/fs/cgroup/memory.current) -lt 134217728 ] || exit 1; done'
}
step ressources-requests-limits "CA-C1" resources

e2e() { # e2e RENDERER
  ( cd "$work/e2e" && E2E_URL="http://127.0.0.1:$PF_PORT" E2E_RENDERER=$1 timeout 240 node "$game/tests/e2e/browser.mjs" )
}
pf_e2e_3d() {
  pf_start e2e
  run ss -ltnp "sport = :$PF_PORT"
  chk "port-forward écoute seulement sur 127.0.0.1:$PF_PORT" '[ "$(ss -ltn "sport = :$PF_PORT" | awk "NR>1{print \$4}" | sort -u)" = "127.0.0.1:$PF_PORT" ]'
  e2e 3d
}
step port-forward-navigateur-3d "CA-C1" pf_e2e_3d
step navigateur-2d "CA-C1" e2e 2d
mkdir -p "$out/captures-e2e" && cp -r "$work/e2e/artifacts/e2e/." "$out/captures-e2e/" 2>/dev/null

# =============================== CA-C2 : accès par Pod et invariant ===============================
per_pod() {
  app_pods | while IFS='|' read -r name uid ip ready rs _; do
    echo "Pod $name uid=$uid ip=$ip pret=$ready redemarrages=$rs"
    k exec guildops-outils -- node -e "Promise.all(['/healthz','/readyz','/api/world'].map(p=>fetch('http://$ip:8080'+p).then(r=>p+'='+r.status))).then(a=>console.log('  accès direct $ip :',a.join(' ')))" < /dev/null
  done
  chk "chaque Pod répond directement par son IP (healthz/readyz/api/world = 200)" 'for a in $(app_ready_ips); do k exec guildops-outils -- node -e "Promise.all([\"/healthz\",\"/readyz\",\"/api/world\"].map(p=>fetch(\"http://$a:8080\"+p).then(r=>r.status))).then(s=>process.exit(s.every(x=>x===200)?0:1))" || exit 1; done'
}
step acces-direct-par-pod "CA-C2" per_pod

invariant_initial() {
  local T; T=$(targets); echo "cibles : $T  (Pods : $(app_pods | awk -F'|' '{printf "%s=%s ", $1, $3}'))"
  local r1 r2; r1=$(echo "$T" | grep -oE 'r1=[^ ]+'); r2=$(echo "$T" | grep -oE 'r2=[^ ]+')
  run inv setup --target "$r1" --state /work/inv.json || CHK_FAIL=$((CHK_FAIL+1))
  run inv verify --target "$r1" --target "$r2" --state /work/inv.json || CHK_FAIL=$((CHK_FAIL+1))
  run inv concurrent --target "$r1" --target "$r2" || CHK_FAIL=$((CHK_FAIL+1))
  for i in 1 2 3; do inv concurrent --target "$r2" --target "$r1" > "$work/c.log" 2>&1 && echo "concurrence inversée, répétition $i : PASS" || { echo "répétition $i : FAIL"; cat "$work/c.log"; CHK_FAIL=$((CHK_FAIL+1)); }; done
  INV_TOKEN=$(k exec guildops-outils -- node -e "console.log(require('/work/inv.json').token)")  # gardé en mémoire pour le contrôle anti-secret
}
step invariant-inter-pods "CA-C2" invariant_initial

db_connections() {
  run k exec guildops-db-0 -- psql -U guildops -d guildops -Atc "select coalesce(host(client_addr),'local'), state, count(*) from pg_stat_activity where datname='guildops' group by 1,2 order by 1,2"
  echo "Pods app : $(app_pods | awk -F'|' '{printf "%s=%s ", $1, $3}')"
  echo "max_connections=$(k exec guildops-db-0 -- psql -U guildops -d guildops -Atc 'show max_connections')"
  chk "chaque réplique ≤ 10 connexions (pool max 10)" '[ -z "$(k exec guildops-db-0 -- psql -U guildops -d guildops -Atc "select client_addr from pg_stat_activity where datname=\$\$guildops\$\$ and client_addr is not null group by 1 having count(*) > 10")" ]'
}
step connexions-db "CA-C2" db_connections

# =============================== CA-C3 : perte d'un seul Pod (répétée) ===============================
pod_loss() { # pod_loss ITERATION MODE (pf = Pod du port-forward, autre = l'autre Pod)
  local it=$1 mode=$2 name="perte-pod-$1"
  pf_alive || pf_start "perte-$it"
  echo "Pod du port-forward : $PF_PORT -> $PF_POD"
  probe_svc_start "$name" 35; probe_pf_start "$name" 35
  local okS okP; okS=$(first_ok_svc "$name"); okP=$(first_ok_pf "$name")
  echo "premier succès sonde Service      : ${okS:-AUCUN}"; echo "premier succès sonde port-forward : ${okP:-AUCUN}"
  chk "sonde Service démarrée avec succès AVANT la perte" '[ -n "$okS" ]'
  chk "sonde port-forward démarrée avec succès AVANT la perte" '[ -n "$okP" ]'
  echo "--- avant (nom|uid|ip|prêt|redémarrages|suppression)"; app_pods; k get endpointslices -l kubernetes.io/service-name=guildops-app -o yaml > "$out/$name-endpointslices-avant.yaml"
  local victim; if [ "$mode" = pf ]; then victim=$PF_POD; else victim=$(app_pods | awk -F'|' -v p="$PF_POD" '$1!=p && $6=="" {print $1; exit}'); fi
  local other; other=$(app_pods | awk -F'|' -v v="$victim" '$1!=v && $6=="" {print $1; exit}')
  local vuid ouid; vuid=$(k get pod "$victim" -o jsonpath='{.metadata.uid}'); ouid=$(k get pod "$other" -o jsonpath='{.metadata.uid}')
  echo "victime choisie PAR NOM : $victim (uid $vuid, mode $mode) ; survivante : $other (uid $ouid)"
  run k get pod "$victim" --show-labels
  local comp owner; comp=$(k get pod "$victim" -o jsonpath='{.metadata.labels.app\.kubernetes\.io/component}'); owner=$(k get pod "$victim" -o jsonpath='{.metadata.ownerReferences[0].kind}/{.metadata.ownerReferences[0].name}')
  chk "label contrôlé avant suppression (component=app, propriétaire ReplicaSet guildops-app)" '[ "$comp" = app ] && [[ "$owner" == ReplicaSet/guildops-app-* ]]'
  [ "$comp" = app ] || { echo "ARRÊT : la cible n'est pas un Pod app"; return 1; }
  watch_loop "$out/$name-endpointslices-trace.log" eps_state; local W1=$WATCH_PID
  sleep 2
  local t0; t0=$(ts); echo "suppression demandée : $t0"
  run k delete pod "$victim"          # UN SEUL Pod, désigné par son nom ; jamais par label
  local t1; t1=$(ts); echo "suppression terminée : $t1"
  run k rollout status deployment/guildops-app --timeout=120s
  run k wait --for=condition=Ready pod -l "$LAPP" --timeout=120s
  local t2; t2=$(ts); echo "2/2 prêts : $t2 (convergence $(node -e "console.log((Date.parse('$t2')-Date.parse('$t0'))/1000)") s après la demande)"
  sleep 2; stop_pid "$W1"
  echo "--- après"; app_pods; k get endpointslices -l kubernetes.io/service-name=guildops-app -o yaml > "$out/$name-endpointslices-apres.yaml"
  run k get deployment guildops-app -o jsonpath='replicas={.status.replicas} pretes={.status.readyReplicas} disponibles={.status.availableReplicas}{"\n"}'
  local newpod; newpod=$(app_pods | awk -F'|' -v o="$other" '$1!=o && $6=="" {print $1}')
  echo "remplaçant : $newpod (uid $(k get pod "$newpod" -o jsonpath='{.metadata.uid}'))"
  chk "victime disparue (UID $vuid absent)" 'u=$(out_ok k get pods -o jsonpath="{.items[*].metadata.uid}") && ! grep -q "$vuid" <<<"$u"'
  chk "survivante intacte (même UID, 0 redémarrage)" '[ "$(k get pod "$other" -o jsonpath="{.metadata.uid} {.status.containerStatuses[0].restartCount}")" = "$ouid 0" ]'
  chk "un remplaçant au nouvel UID" '[ -n "$newpod" ] && [ "$newpod" != "$victim" ]'
  chk "convergence : 2 répliques disponibles, 2 endpoints prêts" '[ "$(k get deployment guildops-app -o jsonpath={.status.availableReplicas})" = 2 ] && [ "$(k get endpointslices -l kubernetes.io/service-name=guildops-app -o jsonpath="{range .items[*].endpoints[?(@.conditions.ready==true)]}x{end}")" = xx ]'
  echo "--- événements"; k get events --sort-by=.lastTimestamp | grep -E "$victim|$newpod"
  wait "$SVC_PROBE_PID" 2>/dev/null; wait "$PF_PROBE_PID" 2>/dev/null
  k exec guildops-outils -- cat "/work/$name.csv" > "$out/$name-service.csv"
  echo "--- synthèse sonde Service (Pod client -> http://guildops-app:8080)"; synth "$out/$name-service.csv"
  echo "--- synthèse sonde port-forward (hôte -> 127.0.0.1:$PF_PORT -> $PF_POD)"; synth "$out/$name-port-forward.csv"
  if pf_alive; then echo "port-forward toujours actif (Pod $PF_POD)"; else echo "port-forward ROMPU : $(grep -E 'lost connection|error' "$PF_LOG" | tail -1)"; pf_stop; fi
  echo "--- invariant après remplacement (même jeton, Pods actuels dont le remplaçant)"
  local T; T=$(targets); echo "cibles : $T"
  run inv verify $T --state /work/inv.json || CHK_FAIL=$((CHK_FAIL+1))
}
step perte-pod-1-cible-port-forward "CA-C3" pod_loss 1 pf
step perte-pod-2-autre-pod "CA-C3" pod_loss 2 autre
step perte-pod-3-cible-port-forward "CA-C3" pod_loss 3 pf
pf_stop

# =============================== CA-C4 : base, volume, nœud ===============================
db_pod_delete() {
  local r0 pvc0 dbuid0; r0=$(app_restarts); pvc0="$(k get pvc guildops-db-data -o jsonpath='{.metadata.uid} {.spec.volumeName}')"; dbuid0=$(k get pod guildops-db-0 -o jsonpath='{.metadata.uid}')
  echo "avant : redémarrages app=$r0 PVC=$pvc0 Pod DB uid=$dbuid0"
  probe_svc_start panne-db-suppression-pod 45
  echo "premier succès sonde Service : $(first_ok_svc panne-db-suppression-pod || echo AUCUN)"
  watch_loop "$out/panne-db-suppression-pod-trace-pods-db.log" db_pods_state; local W1=$WATCH_PID
  watch_loop "$out/panne-db-suppression-pod-trace-endpoints-app.log" eps_state; local W2=$WATCH_PID
  sleep 2; local t0; t0=$(ts); echo "suppression du Pod DB : $t0"
  run k delete pod guildops-db-0 --wait=false
  local u; for _ in $(seq 120); do u=$(k get pod guildops-db-0 -o jsonpath='{.metadata.uid}' 2>/dev/null); [ -n "$u" ] && [ "$u" != "$dbuid0" ] && break; sleep 0.5; done
  echo "nouveau Pod DB créé : $(ts) uid=$u"
  run k wait --for=condition=Ready pod/guildops-db-0 --timeout=120s
  run k wait --for=condition=Ready pod -l "$LAPP" --timeout=120s
  echo "base et apps prêtes : $(ts)"; sleep 2; stop_pid "$W1"; stop_pid "$W2"
  wait "$SVC_PROBE_PID" 2>/dev/null; k exec guildops-outils -- cat /work/panne-db-suppression-pod.csv > "$out/panne-db-suppression-pod-service.csv"
  echo "--- synthèse sonde Service"; synth "$out/panne-db-suppression-pod-service.csv"
  local maxn; maxn=$(grep -oE ' n=[0-9]+' "$out/panne-db-suppression-pod-trace-pods-db.log" | cut -d= -f2 | sort -n | tail -1)
  echo "nombre maximal de Pods DB simultanés observés : $maxn"
  chk "StatefulSet : jamais deux Pods DB en même temps" '[ "$maxn" = 1 ]'
  chk "Pod DB recréé (nouvel UID)" '[ "$(k get pod guildops-db-0 -o jsonpath={.metadata.uid})" != "$dbuid0" ]'
  chk "même PVC, même volume" '[ "$(k get pvc guildops-db-data -o jsonpath="{.metadata.uid} {.spec.volumeName}")" = "$pvc0" ]'
  chk "aucun redémarrage app" '[ "$(app_restarts)" = "$r0" ]'
  run inv verify $(targets) --state /work/inv.json || CHK_FAIL=$((CHK_FAIL+1))
}
step panne-db-suppression-pod "CA-C4" db_pod_delete

db_outage() {
  local r0 pvc0 dbuid0; r0=$(app_restarts); pvc0="$(k get pvc guildops-db-data -o jsonpath='{.metadata.uid} {.spec.volumeName}')"; dbuid0=$(k get pod guildops-db-0 -o jsonpath='{.metadata.uid}')
  echo "avant : redémarrages app=$r0 PVC=$pvc0 Pod DB uid=$dbuid0 ; liveness app = 3 échecs x 10 s"
  probe_svc_start panne-db-arret 90
  echo "premier succès sonde Service : $(first_ok_svc panne-db-arret || echo AUCUN)"
  watch_loop "$out/panne-db-arret-trace-endpoints-app.log" eps_state; local W1=$WATCH_PID
  sleep 2; local t0; t0=$(ts); echo "arrêt de la base (StatefulSet à 0) : $t0"
  run k scale statefulset/guildops-db --replicas=0
  run k wait --for=delete pod/guildops-db-0 --timeout=90s
  local tgone; tgone=$(ts); echo "Pod DB disparu : $tgone"
  run k wait --for=condition=Ready=false pod -l "$LAPP" --timeout=40s
  echo "apps non prêtes : $(ts)"
  local ips; ips=$(app_ready_ips)
  sleep 20
  echo "--- pendant la panne ($(ts))"; app_pods
  echo "endpoints : $(eps_state)"
  for a in $ips; do k exec guildops-outils -- node -e "Promise.all(['/healthz','/readyz','/metrics'].map(p=>fetch('http://$a:8080'+p).then(async r=>p+'='+r.status+(p==='/metrics'?' '+(await r.text()).match(/guildops_storage_ready\{[^}]*\} \d/)[0]:'')))).then(a=>console.log('  $a :',a.join(' ')))"; done
  chk "pendant la panne : apps non prêtes, 0 endpoint prêt" '[ -z "$(k get endpointslices -l kubernetes.io/service-name=guildops-app -o jsonpath="{range .items[*].endpoints[?(@.conditions.ready==true)]}x{end}")" ]'
  chk "pendant la panne : /healthz 200 et /readyz 503 sur chaque Pod" 'for a in $ips; do k exec guildops-outils -- node -e "Promise.all([fetch(\"http://$a:8080/healthz\"),fetch(\"http://$a:8080/readyz\")]).then(([h,r])=>process.exit(h.status===200&&r.status===503?0:1))" || exit 1; done'
  # Tenir la panne au-delà de la fenêtre de liveness (30 s) pour prouver qu'elle ne redémarre pas l'app.
  while [ $(( $(date +%s) - $(date -d "$tgone" +%s) )) -lt 50 ]; do sleep 1; done
  echo "durée sans base avant reprise : $(( $(date +%s) - $(date -d "$tgone" +%s) )) s ; redémarrages app=$(app_restarts)"
  local t1; t1=$(ts); echo "reprise (StatefulSet à 1) : $t1"
  run k scale statefulset/guildops-db --replicas=1
  run k rollout status statefulset/guildops-db --timeout=120s; echo "base prête : $(ts)"
  run k wait --for=condition=Ready pod -l "$LAPP" --timeout=120s; echo "apps prêtes : $(ts)"
  sleep 2; stop_pid "$W1"
  wait "$SVC_PROBE_PID" 2>/dev/null; k exec guildops-outils -- cat /work/panne-db-arret.csv > "$out/panne-db-arret-service.csv"
  echo "--- synthèse sonde Service"; synth "$out/panne-db-arret-service.csv"
  echo "--- événements Unhealthy des Pods app"; k get events --field-selector reason=Unhealthy -o jsonpath='{range .items[*]}{.involvedObject.name} x{.count} {.message}{"\n"}{end}' | grep guildops-app
  chk "liveness jamais déclenchée (aucun redémarrage app)" '[ "$(app_restarts)" = "$r0" ]'
  chk "aucun événement d échec de liveness" 'e=$(out_ok k get events --field-selector reason=Unhealthy -o jsonpath="{range .items[*]}{.message}{\"\n\"}{end}") && ! grep -q Liveness <<<"$e"'
  chk "Pod DB recréé (nouvel UID), même PVC et volume" '[ "$(k get pod guildops-db-0 -o jsonpath={.metadata.uid})" != "$dbuid0" ] && [ "$(k get pvc guildops-db-data -o jsonpath="{.metadata.uid} {.spec.volumeName}")" = "$pvc0" ]'
  chk "reprise : 2 endpoints prêts" '[ "$(k get endpointslices -l kubernetes.io/service-name=guildops-app -o jsonpath="{range .items[*].endpoints[?(@.conditions.ready==true)]}x{end}")" = xx ]'
  echo "--- session et récompense après reprise (même jeton)"
  run inv verify $(targets) --state /work/inv.json || CHK_FAIL=$((CHK_FAIL+1))
}
step panne-db-arret-prolonge "CA-C4" db_outage

jetable_ns() {
  run kubectl --context "$CTX" -n "$NSJ" create namespace "$NSJ"
  run kubectl --context "$CTX" -n "$NSJ" label namespace "$NSJ" pod-security.kubernetes.io/enforce=restricted app.kubernetes.io/part-of=infal105-tp04-jetable
}
step namespace-jetable "CA-C4" jetable_ns

recreate_demo() {
  run kj apply -f "$kit/deploy/kind/outils/demo-recreate-vs-statefulset.yaml"
  run kj rollout status deployment/demo-recreate --timeout=120s
  run kj rollout status statefulset/demo-statefulset --timeout=120s
  local d; for d in recreate statefulset; do
    echo "## suppression du Pod demo=$d (arrêt lent : 20 s de grâce)"
    watch_loop "$out/demo-$d-trace.log" count_state "$NSJ" "demo=$d"
    local W=$WATCH_PID; sleep 1
    local pod; pod=$(kj get pods -l "demo=$d" -o jsonpath='{.items[0].metadata.name}')
    run kj delete pod "$pod" --wait=false
    sleep 25; stop_pid "$W"; cat "$out/demo-$d-trace.log"
  done
  local mr ms; mr=$(grep -oE 'n=[0-9]+' "$out/demo-recreate-trace.log" | cut -d= -f2 | sort -n | tail -1); ms=$(grep -oE 'n=[0-9]+' "$out/demo-statefulset-trace.log" | cut -d= -f2 | sort -n | tail -1)
  echo "Pods simultanés au maximum : Deployment Recreate=$mr ; StatefulSet=$ms"
  chk "Deployment Recreate : remplaçant créé pendant l arrêt de l ancien (2 Pods simultanés)" '[ "$mr" = 2 ]'
  chk "StatefulSet : jamais 2 Pods simultanés" '[ "$ms" = 1 ]'
  run kj delete -f "$kit/deploy/kind/outils/demo-recreate-vs-statefulset.yaml" --wait=false
}
step demo-recreate-vs-statefulset "CA-C4 (motivation)" recreate_demo

volume_loss() {
  local pw; pw=$(openssl rand -hex 16); DBPW_J=$pw
  echo "\$ kj create secret generic guildops-db --from-literal=POSTGRES_PASSWORD=<généré, non affiché>"
  kj create secret generic guildops-db --from-literal=POSTGRES_PASSWORD="$pw"
  run kj apply -f "$kit/deploy/kind/manifests/"
  run kj rollout status statefulset/guildops-db --timeout=180s
  run kj rollout status deployment/guildops-app --timeout=180s
  local U="http://guildops-app.$NSJ.svc.cluster.local:8080"
  run inv setup --target "jetable=$U" --state /work/jetable.json || CHK_FAIL=$((CHK_FAIL+1))
  JET_TOKEN=$(k exec guildops-outils -- node -e "console.log(require('/work/jetable.json').token)")
  local pv; pv=$(kj get pvc guildops-db-data -o jsonpath='{.spec.volumeName}'); echo "volume avant perte : $pv"
  echo "## PERTE DU VOLUME (namespace jetable uniquement) : StatefulSet et PVC supprimés"
  run kj delete statefulset guildops-db --wait=true
  run kj delete pvc guildops-db-data --wait=true
  for _ in $(seq 60); do kubectl --context "$CTX" -n "$NSJ" get pv "$pv" >/dev/null 2>&1 || break; sleep 1; done
  chk "volume $pv détruit (reclaimPolicy Delete de local-path, NotFound exigé)" '[ -n "$pv" ] && absent_k8s get pv "$pv"'
  run kj apply -f "$kit/deploy/kind/manifests/20-db.yaml"
  run kj rollout status statefulset/guildops-db --timeout=180s
  echo "nouveau volume : $(kj get pvc guildops-db-data -o jsonpath='{.spec.volumeName}')"
  sleep 6
  echo "--- apps après la perte du volume, SANS redémarrage (schéma créé seulement au démarrage)"
  local a; for a in $(kj get pods -l "$LAPP" -o jsonpath='{range .items[*]}{.status.podIP}{"\n"}{end}'); do
    k exec guildops-outils -- node -e "Promise.all(['/healthz','/readyz'].map(p=>fetch('http://$a:8080'+p).then(r=>p+'='+r.status))).then(x=>console.log('  $a',x.join(' ')))"; done
  run kj get pods -l "$LAPP"
  run kj rollout restart deployment/guildops-app
  run kj rollout status deployment/guildops-app --timeout=180s
  echo "## [négatif attendu] relecture avec le jeton d'avant la perte : le pilote DOIT échouer"
  chk "contrôle positif préalable : readyz 200 du namespace jetable depuis le Pod client" '[ "$(k exec guildops-outils -- node -e "fetch(\"$U/readyz\").then(r=>console.log(r.status)).catch(()=>console.log(0))")" = 200 ]'
  local r=0; inv verify --target "jetable=$U" --state /work/jetable.json > "$work/neg-volume.log" 2>&1 || r=$?
  cat "$work/neg-volume.log"
  # Attendu : code 1 (contrôles KO, pas une erreur d'usage ni d'exec), profil et inventaire refusés en 401, aucune requête sans réponse.
  chk "données perdues détectées : rc=1, profil et inventaire en 401 (échec d outillage exclu)" '[ $r = 1 ] && grep -q "\"check\":\"lecture-profil\".*\"status\":401" "$work/neg-volume.log" && grep -q "\"check\":\"lecture-inventaire\".*\"status\":401" "$work/neg-volume.log" && ! grep -q "\"status\":0" "$work/neg-volume.log"'
  run kubectl --context "$CTX" -n "$NSJ" delete namespace "$NSJ" --wait=true --timeout=180s
  chk "namespace jetable supprimé (NotFound exigé)" 'absent_k8s get namespace "$NSJ"'
  chk "socle intact : 2/2 et invariant toujours PASS dans $NS" '[ "$(k get deployment guildops-app -o jsonpath={.status.availableReplicas})" = 2 ] && inv verify $(targets) --state /work/inv.json > /dev/null'
}
step perte-volume-namespace-jetable "CA-C4" volume_loss

node_loss() {
  echo "NON INJECTÉE. Le cluster n'a qu'un nœud (conteneur $NODE) : perdre le nœud, c'est perdre le plan"
  echo "de contrôle, les deux Pods app, la base ET le volume local-path stocké dans le nœud."
  echo "Aucune autre machine ne peut reprendre la charge : SPOF démontré par l'architecture, pas par un test."
  run k get nodes -o wide
  run kubectl --context "$CTX" -n "$NS" get pv -o custom-columns=NOM:.metadata.name,CLASSE:.spec.storageClassName,CHEMIN:.spec.hostPath.path,NOEUD:.spec.nodeAffinity.required.nodeSelectorTerms[0].matchExpressions[0].values[0]
}
step perte-noeud-documentee "CA-C4" node_loss
sed -i "\$s/\tPASS\t/\tSKIP(non injecté, documenté)\t/" "$results"

# =============================== CA-C5 : nettoyage et secrets ===============================
cleanup_all() {
  cleanup_bg
  echo "processus port-forward/sonde restants : $(ps -eo args | grep -E 'kubectl .*port-forward|scripts/probe\.mjs' | grep -vc grep)"
  run k get all,pvc,configmap,secret
  run kind delete cluster --name "$CLUSTER" --kubeconfig "$KUBECONFIG"
  if [ "$(docker inspect -f '{{json .NetworkSettings.Networks.kind}}' "$REG" 2>/dev/null)" != null ]; then run docker network disconnect kind "$REG"; fi
  if [ "${KIND_NET_PREEXISTING:-1}" = 0 ] && [ "$(docker network inspect kind -f '{{len .Containers}}' 2>/dev/null)" = 0 ]; then run docker network rm kind; fi
  rm -f "$KUBECONFIG"
  chk "aucun cluster $CLUSTER (kind interrogé avec succès)" '! kind_has_cluster'
  chk "aucun conteneur, volume ni réseau $CLUSTER*" 'qa_assert_absent "$CLUSTER"'
  chk "aucun conteneur étiqueté du cluster" 'c=$(out_ok docker ps -aq --filter label=io.x-k8s.kind.cluster=$CLUSTER) && [ -z "$c" ]'
  chk "volume anonyme du nœud ($NODE_VOL) supprimé" '[ -n "$NODE_VOL" ] && ! o=$(docker volume inspect "$NODE_VOL" 2>&1) && grep -qi "no such volume" <<<"$o"'
  chk "registre détaché du réseau kind, toujours actif" '[ "$(docker inspect -f "{{.State.Running}} {{json .NetworkSettings.Networks.kind}}" "$REG")" = "true null" ]'
  chk "réseau kind supprimé s il a été créé par la recette" '[ "${KIND_NET_PREEXISTING:-1}" = 1 ] || [ -z "$(docker network ls -q --filter name=^kind$)" ]'
  local busy=0; for p in $(seq 18120 18129); do ss -ltn "sport = :$p" | grep -q LISTEN && { echo "port $p encore en écoute"; busy=1; }; done
  chk "ports 18120-18129 libérés" '[ $busy = 0 ]'
  chk "kubeconfig isolé supprimé" '[ ! -e "$KUBECONFIG" ]'
  echo "Données du labo NON conservées (fictives). Pour les garder : pg_dump avant suppression (procédure TP08)."
}
ALWAYS=1 step nettoyage-cluster "CA-C5" cleanup_all

secrets_scan() {
  local f hits=0
  for s in "${DBPW:-}" "${DBPW_J:-}" "${INV_TOKEN:-}" "${JET_TOKEN:-}"; do
    [ -n "$s" ] || continue; local r=0 l; l=$(grep -rlF -- "$s" "$out") || r=$?
    case $r in 0) f=$(wc -l <<<"$l");; 1) f=0;; *) echo "grep en erreur (rc=$r) : aucun verdict"; f=1;; esac; hits=$((hits+f))
  done
  echo "valeurs secrètes de la recette (2 mots de passe, 2 jetons) retrouvées dans $hits fichier(s)"
  local pat r=0 l; l=$(grep -rlE 'BEGIN [A-Z ]*PRIVATE KEY|client-key-data|client-certificate-data|Authorization: Bearer|"token" *: *"' "$out") || r=$?
  case $r in 0) pat=$(wc -l <<<"$l");; 1) pat=0;; *) echo "grep en erreur (rc=$r) : aucun verdict"; pat=1;; esac
  echo "motifs génériques (clé privée, kubeconfig, en-tête Bearer, champ token) : $pat fichier(s)"
  chk "aucune valeur secrète dans les journaux" '[ $hits = 0 ]'
  chk "aucun motif de secret générique" '[ $pat = 0 ]'
  chk "valeurs contrôlées non vides (le contrôle a un objet)" '[ -n "${DBPW:-}" ] && [ -n "${INV_TOKEN:-}" ]'
}
ALWAYS=1 step controle-anti-secret "CA-C5" secrets_scan

# Journaux : chemins locaux remplacés ; le dossier de travail (jetons, kubeconfig) est détruit.
grep -rlF -- "$racine" "$out" | xargs -r sed -i "s#$racine#<racine>#g"
grep -rlF -- "$HOME" "$out" | xargs -r sed -i "s#$HOME#~#g"
rm -rf "$work"
echo; column -t -s $'\t' "$results"
[ $failed -eq 0 ]
