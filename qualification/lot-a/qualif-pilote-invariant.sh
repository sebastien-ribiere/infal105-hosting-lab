#!/usr/bin/env bash
# Qualification du pilote d'invariant (qualification/lib/invariant.mjs) avant les lots B et C.
# Pile Compose jetable « infal105-inv-<run> » + seconde instance de l'artefact sur le même réseau :
# deux processus applicatifs (deux conteneurs distincts, identités journalisées), une base.
# Le pilote s'exécute DANS le réseau, depuis l'image MMO.
# Usage : qualification/lot-a/qualif-pilote-invariant.sh CHECKOUT_DU_JEU
# Moteur isolé exigé (voir moteur-isole.sh) ; préflight bloquant ; seules les ressources du run
# sont détruites ; chaque contrôle positif, négatif et chaque répétition est vérifié.
set -uo pipefail
kit=$(cd "$(dirname "$0")/../.." && pwd)
. "$kit/qualification/lib/qa-lib.sh"
game=$(cd "${1:?usage: qualif-pilote-invariant.sh CHECKOUT_DU_JEU}" && pwd)
RUN=${INFAL105_RUN_ID:-$(openssl rand -hex 4)}
[[ "$RUN" =~ ^[a-z0-9]{4,16}$ ]] || { echo "INFAL105_RUN_ID invalide"; exit 2; }
PFX=infal105-inv-$RUN; APP2=$PFX-app2; net=${PFX}_default
work="$kit/qualification/lot-a/work/$RUN"; mkdir -p "$work"; chmod 700 "$kit/qualification/lot-a/work" "$work"
rc=0 PREFLIGHT_OK=0
# Destruction du run : commandes exactes (même tableau P que pour la création).
destroy_run() { if docker inspect "$APP2" >/dev/null 2>&1; then docker rm -f "$APP2" >/dev/null || return 1; fi; "${P[@]}" down -v --remove-orphans; }
finish() {
  local r=$?
  if [ "$PREFLIGHT_OK" = 1 ]; then qa_emergency_cleanup "$PFX" "$RUN" "$PFX" destroy_run || rc=1; fi
  rm -rf "$work"
  [ "$r" = 0 ] && [ "$rc" = 0 ] || rc=1
  echo "RÉSULTAT : $([ $rc = 0 ] && echo PASS || echo FAIL) (run $RUN)"; exit $rc
}
trap finish EXIT
trap 'exit 130' INT TERM

# Préflight : chaque contrôle propage EXPLICITEMENT son code (pas d'errexit sous « || ») ;
# en cas de refus, arrêt sans rien créer ni détruire (PREFLIGHT_OK reste 0).
refuse() { echo "KO préflight : $*"; echo "préflight en échec : arrêt, rien créé ni détruit"; exit 1; }
echo "## Préflight"
( qa_kit_clean "$kit" qualification/lib qualification/lot-a/qualif-pilote-invariant.sh oci guildops.lock.json ) || refuse "scripts du kit"
( qa_engine_check ) || refuse "moteur"
node "$kit/oci/lock.mjs" check-checkout "$game" || refuse "checkout du jeu non conforme au verrou"
node "$kit/oci/lock.mjs" env > "$work/images.env" || refuse "verrou invalide"
GUILDOPS_IMAGE_A=$(sed -n 's/^GUILDOPS_IMAGE_A=//p' "$work/images.env"); [ -n "$GUILDOPS_IMAGE_A" ] || refuse "révision a absente du verrou"
# Le pilote est qualifié sur la révision a : un GUILDOPS_IMAGE hérité ne doit pas la remplacer.
if [ -n "${GUILDOPS_IMAGE:-}" ] && [ "$GUILDOPS_IMAGE" != "$GUILDOPS_IMAGE_A" ]; then
  node "$kit/oci/lock.mjs" check-ref "$GUILDOPS_IMAGE" || true
  refuse "GUILDOPS_IMAGE hérité ($GUILDOPS_IMAGE) différent de la révision a du verrou"
fi
pubs=$(docker ps --format '{{.Ports}}') || refuse "docker ps en échec"
! grep -q ':18107->' <<<"$pubs" || refuse "port 18107 déjà publié dans le moteur"
( qa_assert_absent "$PFX" ) || refuse "ressources du run préexistantes"
set -a; . "$work/images.env"; set +a
export GUILDOPS_IMAGE=$GUILDOPS_IMAGE_A
echo "-> préflight PASS (image $GUILDOPS_IMAGE)"
umask 077
pw=$(openssl rand -hex 16); printf 'POSTGRES_PASSWORD=%s\nAPP_PORT=18107\n' "$pw" > "$work/inv.env"
P=(docker compose -p "$PFX" --env-file "$work/inv.env" --env-file "$work/images.env" -f "$game/compose.yaml" -f "$kit/oci/compose.pinned.yaml")
PREFLIGHT_OK=1   # P défini : le nettoyage d'urgence peut reprendre les commandes exactes du run
drv() { docker run --rm --network "$net" -v "$kit/qualification/lib:/drv:ro" -v "$work:/work" --user "$(id -u)" "$GUILDOPS_IMAGE_A" node /drv/invariant.mjs "$@"; }
second() {
  docker run -d --name "$APP2" --label infal105.run="$RUN" --network "$net" -e DATABASE_URL="postgres://guildops:$pw@db:5432/guildops" "$GUILDOPS_IMAGE_A" >/dev/null || return 1
  for _ in $(seq 30); do
    docker exec "$APP2" node -e "fetch('http://localhost:8080/readyz').then(r=>process.exit(r.status===200?0:1)).catch(()=>process.exit(1))" && return 0; sleep 1
  done; return 1
}
# t : contrôle positif ; renvoie le code réel, consigne PASS/FAIL.
t() { echo "## $*"; local r=0; "$@" || r=$?; if [ $r = 0 ]; then echo "-> PASS"; else echo "-> FAIL (rc=$r)"; rc=1; fi; return $r; }
ip_of() { docker inspect -f "{{(index .NetworkSettings.Networks \"$net\").IPAddress}}" "$1"; }
identities() { # preuve d'identité des cibles, côté orchestrateur
  local c1; c1=$("${P[@]}" ps -q app) || return 1
  A1=$(ip_of "$c1"); A2=$(ip_of "$APP2")
  echo "cible app1 = conteneur $(docker inspect -f '{{.Name}} {{.Id}}' "$c1") ip=$A1"
  echo "cible app2 = conteneur $(docker inspect -f '{{.Name}} {{.Id}}' "$APP2") ip=$A2"
  [ -n "$A1" ] && [ -n "$A2" ] && [ "$A1" != "$A2" ] && [ "$c1" != "$(docker inspect -f '{{.Id}}' "$APP2")" ]
}

t "${P[@]}" up -d --wait
app_image() ( qa_eq "image du service app" "$GUILDOPS_IMAGE_A" "$("${P[@]}" ps app --format '{{.Image}}')" )
t app_image
t second
t identities
t drv setup --target app1=http://$A1:8080 --state /work/inv-state.json
t drv verify --target app1=http://$A1:8080 --target app2=http://$A2:8080 --state /work/inv-state.json
t drv concurrent --target app1=http://$A1:8080 --target app2=http://$A2:8080
for i in 1 2 3; do
  if t drv concurrent --target app2=http://$A2:8080 --target app1=http://$A1:8080 > "$work/rep.log" 2>&1; then echo "répétition $i : PASS"; else echo "répétition $i : FAIL"; cat "$work/rep.log"; fi
done
echo "## Garde-fou : deux cibles identiques DOIVENT être refusées (code 2, aucun appel)"
r=0; drv concurrent --target x=http://$A1:8080 --target y=http://$A1:8080 > "$work/dup.log" 2>&1 || r=$?
cat "$work/dup.log"
if [ $r = 2 ] && grep -q 'même' "$work/dup.log" && ! grep -q '"check"' "$work/dup.log"; then echo "-> OK refus attendu"; else echo "-> KO (rc=$r)"; rc=1; fi

echo "## Recréation de app1 et redémarrage de la base (volume conservé), puis relecture"
t "${P[@]}" up -d --force-recreate --wait app; t "${P[@]}" restart db; t "${P[@]}" up -d --wait
t identities
ok=0
for _ in $(seq 20); do drv verify --target app1=http://$A1:8080 --target app2=http://$A2:8080 --state /work/inv-state.json > "$work/v.log" 2>&1 && { ok=1; break; }; sleep 1; done
cat "$work/v.log"
if [ $ok = 1 ] && grep -q '"status":"PASS"' "$work/v.log"; then echo "-> PASS relecture"; else echo "-> FAIL relecture"; rc=1; fi

echo "## Perte volontaire du volume (pile jetable de ce run) : le pilote DOIT échouer pour la BONNE raison"
t docker rm -f "$APP2"
t "${P[@]}" down -v
t "${P[@]}" up -d --wait
A1=$(ip_of "$("${P[@]}" ps -q app)")
# Contrôle positif préalable : l'outil et la cible fonctionnent (sinon l'échec ne prouverait rien).
ready1() ( qa_eq "readyz app1 après perte du volume" 200 "$(docker exec "$("${P[@]}" ps -q app)" node -e "fetch('http://localhost:8080/readyz').then(r=>console.log(r.status)).catch(()=>console.log(0))")" )
t ready1
r=0; drv verify --target app1=http://$A1:8080 --state /work/inv-state.json > "$work/neg.log" 2>&1 || r=$?
cat "$work/neg.log"
# Attendu : code 1 (contrôles KO, pas une erreur d'usage), profil et inventaire refusés en 401.
if [ $r = 1 ] && grep -q '"check":"lecture-profil".*"status":401' "$work/neg.log" && grep -q '"check":"lecture-inventaire".*"status":401' "$work/neg.log" \
   && ! grep -q '"status":0' "$work/neg.log"; then echo "-> OK : données perdues détectées (401), échec attendu"
else echo "-> KO : échec absent ou dû à l'outillage (rc=$r)"; rc=1; fi

echo "## Nettoyage (ressources de ce run uniquement)"
( qa_destroy "$PFX" destroy_run ) || rc=1
