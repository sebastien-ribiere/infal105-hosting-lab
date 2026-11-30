#!/usr/bin/env bash
# CA-D2 (qualification LOCALE) — comportement TLS réel du client pg de l'artefact MMO (pg 8.16.3,
# pg-connection-string 2.14.1, Node 22 de l'image) face à PostgreSQL 17 (image du verrou) servi en TLS
# avec une autorité de certification (CA) de labo générée pour l'occasion.
#
# Le jeu n'est PAS modifié : chaque cas démarre l'artefact du lot A (révision a, par digest) avec sa
# commande par défaut et une DATABASE_URL différente ; le verdict est celui de l'application elle-même
# (démarrage + /readyz 200, ou arrêt sur erreur TLS). Les connexions acceptées sont confirmées côté
# serveur par pg_stat_ssl.
#
# Usage : qualification/lot-d/tls-pg.sh [DOSSIER_SORTIE]
# Ressources (toutes préfixées infal105-d-tls, étiquetées infal105.lot=d, détruites en fin) :
#   réseau interne infal105-d-tls-net, volume infal105-d-tls-certs, conteneurs infal105-d-tls-*.
# Aucun port publié sur l'hôte. Aucun secret affiché : le mot de passe de labo est masqué dans les journaux.
# Fail-closed (corrections du lot A, qualification/lib/qa-lib.sh) : un cas « refuse » n'est PASS que si
# l'artefact a réellement démarré puis s'est arrêté en erreur ; un docker run en échec est une erreur
# d'outillage. Préflight et nettoyage par inventaire (nom ou projet), inventaire impossible = échec.
set -uo pipefail
kit=$(cd "$(dirname "$0")/../.." && pwd)
. "$kit/qualification/lib/qa-lib.sh"
out=$(mkdir -p "${1:-$kit/qualification/lot-d/logs/tls-pg}" && cd "${1:-$kit/qualification/lot-d/logs/tls-pg}" && pwd)
work="$kit/qualification/lot-d/work/tls"; rm -rf "$work"; mkdir -p "$work"/{ca,srv,env}; chmod 700 "$work"
P=infal105-d-tls NET=infal105-d-tls-net VOL=infal105-d-tls-certs DB=infal105-d-tls-db LBL=infal105.lot=d
node "$kit/oci/lock.mjs" env > "$work/images.env"; set -a; . "$work/images.env"; set +a
APP_IMAGE=${GUILDOPS_IMAGE:-$GUILDOPS_IMAGE_A}
PW=$(openssl rand -hex 16)
redact() { sed -e "s/$PW/<mot-de-passe-masque>/g" -e "s#$HOME/src/mentursidae/mmo-GuildOps#<racine>#g"; }
results="$out/results.tsv"; printf 'n\tcas\thote\tparametres\tattendu\tobserve\tstatut\tdetail\n' > "$results"
n=0 failed=0
exec > >(redact | tee "$out/00-deroulement.log") 2>&1

cleanup() { # ressources de ce script uniquement : préfixe $P ET label $LBL ; absence vérifiée par l'appelant
  local ids r=0; ids=$(docker ps -aq --filter label=$LBL --filter name=$P) || return 1
  [ -z "$ids" ] || docker rm -f $ids >/dev/null || r=1
  if docker volume inspect $VOL >/dev/null 2>&1; then docker volume rm $VOL >/dev/null || r=1; fi
  if docker network inspect $NET >/dev/null 2>&1; then docker network rm $NET >/dev/null || r=1; fi
  return $r
}

echo "== préflight"
echo "date_utc=$(date -u +%FT%TZ)"
( qa_kit_clean "$kit" qualification/lot-d/tls-pg.sh qualification/lib oci guildops.lock.json && qa_engine_check ) || { echo "préflight en échec : arrêt (rien créé)"; exit 1; }
node "$kit/oci/lock.mjs" check-ref "$APP_IMAGE" || { echo "image applicative hors verrou : arrêt"; exit 1; }
echo "app=$APP_IMAGE"; echo "postgres=$POSTGRES_IMAGE"; openssl version
( qa_assert_absent "$P" ) || { echo "ressources $P déjà présentes ou inventaire impossible : arrêt (rien supprimé)"; exit 1; }
docker run --rm --entrypoint node "$APP_IMAGE" -p '"node="+process.version+" pg="+require("/app/node_modules/pg/package.json").version+" pg-connection-string="+require("/app/node_modules/pg-connection-string/package.json").version+" openssl="+process.versions.openssl'

echo "== magasin de CA intégré à Node dans l'artefact (quelles racines publiques sont reconnues sans fichier ?)"
docker run --rm --entrypoint node "$APP_IMAGE" -e '
const { X509Certificate } = require("node:crypto"); const tls = require("node:tls");
const subj = tls.rootCertificates.map(p => new X509Certificate(p).subject.replace(/\n/g, ", "));
console.log("racines intégrées :", subj.length);
for (const want of ["DigiCert Global Root G2", "Microsoft RSA Root Certificate Authority 2017", "Microsoft ECC Root Certificate Authority 2017", "DigiCert Global Root CA", "DigiCert Global Root G3", "Baltimore CyberTrust Root", "Amazon Root CA 1", "Amazon RDS"])
  console.log((subj.some(s => s.includes("CN=" + want)) ? "présente " : "ABSENTE  ") + want);' | tee "$out/01-magasin-ca-node.log"

echo "== CA de labo, mauvaise CA, certificat serveur (SAN DNS:db-tls uniquement)"
gen() {
  cd "$work/srv" || return 1
  for ca in ca autre-ca; do
    openssl req -x509 -newkey rsa:2048 -nodes -sha256 -days 2 -keyout $ca.key -out $ca.crt -subj "/CN=INFAL105 $ca de labo (jetable)" \
      -addext basicConstraints=critical,CA:TRUE -addext keyUsage=critical,keyCertSign,cRLSign 2>/dev/null || return 1
  done
  openssl req -newkey rsa:2048 -nodes -sha256 -keyout server.key -out server.csr -subj "/CN=db-tls" 2>/dev/null || return 1
  printf 'subjectAltName=DNS:db-tls\nextendedKeyUsage=serverAuth\nbasicConstraints=CA:FALSE\n' > server.ext
  openssl x509 -req -in server.csr -CA ca.crt -CAkey ca.key -CAcreateserial -days 2 -sha256 -extfile server.ext -out server.crt 2>/dev/null || return 1
  printf 'local all all trust\nhostssl all all all scram-sha-256\n' > pg_hba.conf   # aucune ligne host/hostnossl : TLS obligatoire
  cp ca.crt autre-ca.crt ../ca/; chmod 644 ../ca/*.crt
  openssl x509 -in server.crt -noout -subject -issuer -ext subjectAltName
  openssl verify -CAfile ca.crt server.crt && ! openssl verify -CAfile autre-ca.crt server.crt 2>/dev/null && echo "contrôle openssl : bonne CA OK, mauvaise CA refusée"
}
gen | tee "$out/02-pki-labo.log"; [ "${PIPESTATUS[0]}" = 0 ] || { echo "génération PKI en échec"; exit 1; }

echo "== PostgreSQL 17 (image du verrou) en TLS, hostssl uniquement, réseau interne sans port publié"
trap 'cleanup' EXIT
infra_ko() { echo "infrastructure de test en échec ($1) : aucun cas exécuté"; exit 1; }
docker network create --internal --label $LBL $NET >/dev/null || infra_ko "réseau"
docker volume create --label $LBL $VOL >/dev/null || infra_ko "volume"
docker run --rm --label $LBL --name $P-init -v $VOL:/certs -v "$work/srv":/src:ro --entrypoint sh "$POSTGRES_IMAGE" -c \
  'cp /src/server.crt /src/server.key /src/pg_hba.conf /certs/ && chown postgres:postgres /certs/* && chmod 600 /certs/server.key && chmod 644 /certs/server.crt /certs/pg_hba.conf' || infra_ko "copie des certificats"
docker run -d --name $DB --label $LBL --network $NET --network-alias db-tls --network-alias pg-autre-nom \
  -e POSTGRES_USER=guildops -e POSTGRES_DB=guildops --env-file <(printf 'POSTGRES_PASSWORD=%s\n' "$PW") \
  -v $VOL:/certs:ro --health-cmd 'pg_isready -U guildops -d guildops' --health-interval 2s \
  "$POSTGRES_IMAGE" -c ssl=on -c ssl_cert_file=/certs/server.crt -c ssl_key_file=/certs/server.key \
  -c hba_file=/certs/pg_hba.conf -c ssl_min_protocol_version=TLSv1.2 >/dev/null || infra_ko "démarrage PostgreSQL"
for i in $(seq 60); do [ "$(docker inspect -f '{{.State.Health.Status}}' $DB)" = healthy ] && break; sleep 1; done
[ "$(docker inspect -f '{{.State.Health.Status}}' $DB)" = healthy ] || infra_ko "PostgreSQL non sain"
docker exec $DB psql -U guildops -d guildops -Atc "select 'ssl='||current_setting('ssl')||' min='||current_setting('ssl_min_protocol_version')||' '||version()" | tee "$out/03-serveur.log"
docker exec $DB cat /certs/pg_hba.conf >> "$out/03-serveur.log"

# case_run NOM HOTE REQUETE ATTENDU(accepte|refuse) [options docker supplémentaires...]
# Si WRAP=1 : commande de lancement remplacée par l'adaptateur « CA par variable » (voir plus bas).
case_run() {
  local name=$1 host=$2 query=$3 expect=$4; shift 4; n=$((n+1))
  local c="$P-app-$name" log raw="$work/raw-$name.log"; log=$(printf '%02d-%s.log' $((n+3)) "$name")
  local url="postgres://${CU:-guildops}:${CPW:-$PW}@$host:5432/${CDB:-guildops}${query:+?$query}"
  local shown="$*"; shown=${shown//"$CA_PEM"/<PEM ca de labo>}; shown=${shown//"$BAD_PEM"/<PEM autre-ca>}
  [ "${WRAP:-0}" = 1 ] && shown="$shown --entrypoint sh -c '<écrire \$PG_CA_PEM dans /tmp/pg-ca.pem puis exec node src/server.mjs>'"
  printf 'DATABASE_URL=%s\n' "$url" > "$work/env/$name.env"; chmod 600 "$work/env/$name.env"
  local after=(); [ "${WRAP:-0}" = 1 ] && { set -- "$@" --entrypoint sh; after=("${WRAPCMD[@]}"); }
  local obs="" i
  {
    echo "cas=$name role=${CU:-guildops} base=${CDB:-guildops} hote=$host parametres=${query:-<aucun>} options_docker=${shown:-<aucune>} attendu=$expect"
    echo "image=$APP_IMAGE (commande par défaut du Dockerfile sauf adaptateur indiqué)"
    if ! docker run -d --name "$c" --label $LBL --network $NET --read-only --tmpfs /tmp --cap-drop ALL \
      --security-opt no-new-privileges -v "$work/ca":/ca:ro --env-file "$work/env/$name.env" "$@" "$APP_IMAGE" "${after[@]}" >/dev/null; then
      obs=erreur-outillage; echo "docker run en échec : aucun verdict"
    fi
    for i in $(seq 40); do
      [ -z "$obs" ] || break
      local stt; stt=$(docker inspect -f '{{.State.Running}} {{.State.ExitCode}}' "$c") || { obs=erreur-outillage; echo "docker inspect en échec"; break; }
      # refus = l'application s'est ARRÊTÉE en erreur (code ≠ 0) ; un arrêt à 0 n'est pas un refus TLS.
      if [ "${stt% *}" != true ]; then [ "${stt#* }" != 0 ] && obs=refuse || obs=arret-inattendu; break; fi
      if docker exec "$c" node -e "fetch('http://localhost:8080/readyz').then(r=>process.exit(r.ok?0:1)).catch(()=>process.exit(1))" 2>/dev/null; then obs=accepte; break; fi
      sleep 0.5
    done
    [ -n "$obs" ] || obs=indetermine
    echo "--- journal de l'application (octets bruts du certificat omis) :"
    docker logs "$c" 2>&1 | grep -Ev '^[[:space:]]*(([0-9]+,[[:space:]]*)+[0-9]*,?|\.\.\. [0-9]+ more items)$' | head -45
    echo "--- état : $(docker inspect -f 'running={{.State.Running}} exit={{.State.ExitCode}}' "$c")"
    if [ $obs = accepte ]; then
      echo "--- pg_stat_ssl côté serveur (connexions clientes réseau) :"
      docker exec $DB psql -U guildops -d guildops -Atc "select 'client='||host(a.client_addr)||' ssl='||s.ssl||' '||s.version||' '||s.cipher from pg_stat_ssl s join pg_stat_activity a using(pid) where a.backend_type='client backend' and a.client_addr is not null limit 3"
      [ "${CDB:-guildops}" = guildops ] || docker exec $DB psql -U guildops -d "$CDB" -Atc "select 'tables: '||string_agg(tablename||'(proprietaire '||tableowner||')', ', ' order by tablename) from pg_tables where schemaname='public'"
    fi
    echo "observe=$obs"
    docker rm -f "$c" >/dev/null 2>&1
  } > "$raw" 2>&1
  redact < "$raw" > "$out/$log"; rm -f "$raw"
  obs=$(sed -n 's/^observe=//p' "$out/$log" | tail -1)
  local detail; detail=$( { grep -Eo "^(\(node:[0-9]+\) Warning: )?([A-Za-z]*Error|error|SECURITY WARNING)[: ][^\"]{0,140}" "$out/$log" | head -1; grep -Eo "^  code: '[A-Z0-9_]+'" "$out/$log" | head -1; } | sed 's/^ *//' | paste -sd ' ' | tr '\t' ' ')
  if [ "$obs" = accepte ]; then local s; s=$(grep -Eo 'ssl=t[^ ]* TLSv[0-9.]+' "$out/$log" | head -1); detail="${s:-pg_stat_ssl vide}${detail:+ ; $detail}"; fi
  local st=PASS; if [ "$expect" = observer ]; then st=OBSERVE; elif [ "$obs" != "$expect" ]; then st=FAIL; failed=$((failed+1)); fi
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$n" "$name" "$host" "${query:-<aucun>}${shown:+ $shown}" "$expect" "$obs" "$st" "$detail" >> "$results"
  echo "[$n] $name : attendu=$expect observé=$obs -> $st"
}
WRAPCMD=(-c 'printf "%s\n" "$PG_CA_PEM" > /tmp/pg-ca.pem && exec node src/server.mjs')
CA_PEM=$(cat "$work/ca/ca.crt"); BAD_PEM=$(cat "$work/ca/autre-ca.crt")
# Méthode « CA fournie par variable, écrite au démarrage dans /tmp (tmpfs) » : même image, même digest,
# seule la commande de lancement change ; utile quand l'hébergeur ne permet pas de monter un fichier.

echo "== cas (une instance de l'artefact par cas, verdict = démarrage réel de l'application)"
case_run verify-full-bonne-ca           db-tls       'sslmode=verify-full&sslrootcert=/ca/ca.crt'        accepte
case_run verify-full-mauvaise-ca        db-tls       'sslmode=verify-full&sslrootcert=/ca/autre-ca.crt'  refuse
case_run verify-full-mauvais-nom        pg-autre-nom 'sslmode=verify-full&sslrootcert=/ca/ca.crt'        refuse
case_run verify-full-sans-ca            db-tls       'sslmode=verify-full'                               refuse
case_run require-sans-ca                db-tls       'sslmode=require'                                   refuse
case_run require-bonne-ca-mauvais-nom   pg-autre-nom 'sslmode=require&sslrootcert=/ca/ca.crt'            refuse
case_run require-bonne-ca               db-tls       'sslmode=require&sslrootcert=/ca/ca.crt'            accepte
case_run libpqcompat-require-sans-ca    db-tls       'uselibpqcompat=true&sslmode=require'               accepte
case_run extra-ca-bonne                 db-tls       'sslmode=verify-full'  accepte -e NODE_EXTRA_CA_CERTS=/ca/ca.crt
case_run extra-ca-mauvaise              db-tls       'sslmode=verify-full'  refuse  -e NODE_EXTRA_CA_CERTS=/ca/autre-ca.crt
case_run extra-ca-mauvais-nom           pg-autre-nom 'sslmode=verify-full'  refuse  -e NODE_EXTRA_CA_CERTS=/ca/ca.crt
case_run pgsslmode-env-extra-ca         db-tls       ''                     accepte -e PGSSLMODE=verify-full -e NODE_EXTRA_CA_CERTS=/ca/ca.crt
case_run sans-sslmode                   db-tls       ''                                                  refuse
case_run sslmode-disable                db-tls       'sslmode=disable'                                   refuse
WRAP=1 case_run ca-variable-bonne              db-tls       'sslmode=verify-full&sslrootcert=/tmp/pg-ca.pem'    accepte -e "PG_CA_PEM=$CA_PEM"
WRAP=1 case_run ca-variable-mauvaise           db-tls       'sslmode=verify-full&sslrootcert=/tmp/pg-ca.pem'    refuse  -e "PG_CA_PEM=$BAD_PEM"
WRAP=1 case_run ca-variable-mauvais-nom        pg-autre-nom 'sslmode=verify-full&sslrootcert=/tmp/pg-ca.pem'    refuse  -e "PG_CA_PEM=$CA_PEM"


echo "== permissions des migrations au démarrage (rôles NON superutilisateurs, comme sur RDS/Azure), TLS verify-full"
# Les cas précédents utilisent le superutilisateur créé par l'image postgres : ce n'est pas le cas en cloud.
RPW=$(openssl rand -hex 16); OPW=$(openssl rand -hex 16)
redact() { sed -e "s/$PW/<mot-de-passe-masque>/g" -e "s/$RPW/<mot-de-passe-masque>/g" -e "s/$OPW/<mot-de-passe-masque>/g" -e "s#$HOME/src/mentursidae/mmo-GuildOps#<racine>#g"; }
docker exec -i $DB psql -v ON_ERROR_STOP=1 -U guildops -d guildops -q > "$out/30-roles-permissions.log" 2>&1 <<SQL
CREATE ROLE guildops_owner LOGIN PASSWORD '$OPW' NOSUPERUSER NOCREATEDB NOCREATEROLE;
CREATE ROLE guildops_rt    LOGIN PASSWORD '$RPW' NOSUPERUSER NOCREATEDB NOCREATEROLE;
CREATE DATABASE guildops_vide  OWNER guildops_owner;
CREATE DATABASE guildops_perm  OWNER guildops_owner;
SQL
docker exec $DB psql -U guildops -d guildops -Atc "select rolname||' super='||rolsuper||' createdb='||rolcreatedb from pg_roles where rolname like 'guildops%' order by 1; select datname||' proprietaire='||pg_get_userbyid(datdba) from pg_database where datname like 'guildops%' order by 1" >> "$out/30-roles-permissions.log"
Q='sslmode=verify-full&sslrootcert=/ca/ca.crt'
# 1) rôle simple, base vide dont il n'est pas propriétaire, aucun droit CREATE sur public (défaut PostgreSQL 15+)
CU=guildops_rt CPW=$RPW CDB=guildops_vide case_run perm-role-sans-create-base-vide db-tls "$Q" refuse
# 2) rôle propriétaire de la base (non superutilisateur) : crée le schéma au premier démarrage
CU=guildops_owner CPW=$OPW CDB=guildops_perm case_run perm-proprietaire-premier-demarrage db-tls "$Q" accepte
# 3) rôle d'exécution DML seul (USAGE + SELECT/INSERT/UPDATE/DELETE), tables existantes : la migration rejouée passe-t-elle ?
docker exec -i $DB psql -v ON_ERROR_STOP=1 -U guildops -d guildops_perm -q >> "$out/30-roles-permissions.log" 2>&1 <<SQL
GRANT CONNECT ON DATABASE guildops_perm TO guildops_rt;
GRANT USAGE ON SCHEMA public TO guildops_rt;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO guildops_rt;
SQL
echo "droits de guildops_rt sur guildops_perm : $(docker exec $DB psql -U guildops -d guildops_perm -Atc "select 'create_schema_public='||has_schema_privilege('guildops_rt','public','CREATE')||' dml_players='||has_table_privilege('guildops_rt','players','INSERT')")" >> "$out/30-roles-permissions.log"
CU=guildops_rt CPW=$RPW CDB=guildops_perm case_run perm-role-dml-seul-tables-existantes db-tls "$Q" observer
# 4) le propriétaire redémarre sur un schéma existant (cas nominal d'un redémarrage/recréation de l'app)
CU=guildops_owner CPW=$OPW CDB=guildops_perm case_run perm-proprietaire-redemarrage db-tls "$Q" accepte
redact < "$out/30-roles-permissions.log" > "$work/p.log" && mv "$work/p.log" "$out/30-roles-permissions.log"

echo "== nettoyage"
trap - EXIT
( qa_destroy "$P" cleanup ) || failed=$((failed+1))
rm -rf "$work"
echo; column -t -s $'\t' "$results"
echo "cas en écart : $failed"
[ $failed -eq 0 ]
