#!/usr/bin/env bash
# Qualification du pilote d'invariant (qualification/lib/invariant.mjs) avant les lots B et C.
# Pile Compose jetable « infal105-inv » + seconde instance de l'artefact sur le même réseau :
# deux processus applicatifs, une base. Le pilote s'exécute DANS le réseau, depuis l'image MMO.
# Usage : qualification/lot-a/qualif-pilote-invariant.sh CHECKOUT_DU_JEU
set -uo pipefail
kit=$(cd "$(dirname "$0")/../.." && pwd); game=$(cd "$1" && pwd)
work="$kit/qualification/lot-a/work"; mkdir -p "$work"; chmod 700 "$work"
node "$kit/oci/lock.mjs" env > "$work/images.env"; set -a; . "$work/images.env"; set +a
pw=$(openssl rand -hex 16); printf 'POSTGRES_PASSWORD=%s\nAPP_PORT=18107\n' "$pw" > "$work/inv.env"
P=(docker compose -p infal105-inv --env-file "$work/inv.env" --env-file "$work/images.env" -f "$game/compose.yaml" -f "$kit/oci/compose.pinned.yaml")
net=infal105-inv_default
drv() { docker run --rm --network $net -v "$kit/qualification/lib:/drv:ro" -v "$work:/work" --user "$(id -u)" "$GUILDOPS_IMAGE_A" node /drv/invariant.mjs "$@"; }
second() { docker run -d --name infal105-inv-app2 --network $net -e DATABASE_URL="postgres://guildops:$pw@db:5432/guildops" "$GUILDOPS_IMAGE_A" >/dev/null
  for i in $(seq 30); do docker exec infal105-inv-app2 node -e "fetch('http://localhost:8080/readyz').then(r=>process.exit(r.ok?0:1)).catch(()=>process.exit(1))" && return 0; sleep 1; done; return 1; }
rc=0; t() { echo "## $*"; "$@" || { echo "-> échec (rc=$?)"; rc=1; }; }
neg() { echo "## [négatif attendu] $*"; if "$@"; then echo "-> KO : le contrôle aurait dû échouer"; rc=1; else echo "-> OK : échec détecté comme attendu"; fi; }

t "${P[@]}" up -d --wait
t second
A1=$(docker inspect -f "{{(index .NetworkSettings.Networks \"$net\").IPAddress}}" "$("${P[@]}" ps -q app)")
A2=$(docker inspect -f "{{(index .NetworkSettings.Networks \"$net\").IPAddress}}" infal105-inv-app2)
echo "répliques : app1=$A1 (conteneur compose) app2=$A2 (infal105-inv-app2)"
t drv setup --target app1=http://$A1:8080 --state /work/inv-state.json
t drv verify --target app1=http://$A1:8080 --target app2=http://$A2:8080 --state /work/inv-state.json
t drv concurrent --target app1=http://$A1:8080 --target app2=http://$A2:8080
for i in 1 2 3; do t drv concurrent --target app2=http://$A2:8080 --target app1=http://$A1:8080 >/dev/null && echo "répétition $i : PASS"; done
echo "## Recréation de app1 et redémarrage de la base (volume conservé), puis relecture"
t "${P[@]}" up -d --force-recreate --wait app; t "${P[@]}" restart db; t "${P[@]}" up -d --wait
A1=$(docker inspect -f "{{(index .NetworkSettings.Networks \"$net\").IPAddress}}" "$("${P[@]}" ps -q app)")
for i in $(seq 20); do drv verify --target app1=http://$A1:8080 --target app2=http://$A2:8080 --state /work/inv-state.json > "$work/v.log" 2>&1 && break; sleep 1; done
t cat "$work/v.log"; grep -q '"status":"PASS"' "$work/v.log" || rc=1
echo "## Perte volontaire du volume (pile jetable) : le pilote DOIT échouer"
docker rm -f infal105-inv-app2 >/dev/null; "${P[@]}" down -v >/dev/null 2>&1; t "${P[@]}" up -d --wait
A1=$(docker inspect -f "{{(index .NetworkSettings.Networks \"$net\").IPAddress}}" "$("${P[@]}" ps -q app)")
neg drv verify --target app1=http://$A1:8080 --state /work/inv-state.json
echo "## Nettoyage"
"${P[@]}" down -v --remove-orphans; docker rm -f infal105-inv-app2 >/dev/null 2>&1
[ -z "$(docker ps -aq --filter label=com.docker.compose.project=infal105-inv; docker volume ls -q --filter label=com.docker.compose.project=infal105-inv)" ] && echo "pile infal105-inv détruite"
rm -f "$work"/inv.env "$work"/inv-state.json "$work"/v.log
echo "RÉSULTAT : $([ $rc = 0 ] && echo PASS || echo FAIL)"; exit $rc
