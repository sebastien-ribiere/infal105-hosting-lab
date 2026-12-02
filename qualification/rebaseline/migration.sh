#!/usr/bin/env bash
# Migration ancienne baseline (5366851) -> candidate (4ea018b) sur COPIE ISOLÉE, et retour arrière.
#
# Usage : migration.sh BASELINE_SRC CANDIDATE_SRC SORTIE
# Environnement : PG_CONTAINER (conteneur PostgreSQL JETABLE dédié, jamais une pile de l'utilisateur),
#                 PG_USER (défaut guildops), bases créées : rbmig_src, rbmig_copy, rbmig_restore (détruites en fin).
# Aucune pile existante, aucun volume existant n'est touché : seules des bases nommées rbmig_* sont créées
# puis supprimées dans le conteneur dédié. Fail-closed : chaque assertion échoue le script.
set -uo pipefail
BASE=$(cd "${1:?BASELINE_SRC}" && pwd); CAND=$(cd "${2:?CANDIDATE_SRC}" && pwd)
OUT=$(mkdir -p "${3:?SORTIE}" && cd "$3" && pwd)
: "${PG_CONTAINER:?PG_CONTAINER requis (conteneur PostgreSQL jetable)}"
PGU=${PG_USER:-guildops}; PGPW=${PG_PASSWORD:?PG_PASSWORD requis}; PGPORT=${PG_PORT:?PG_PORT requis}
case "$PG_CONTAINER" in infal105-rb-*) ;; *) echo "refus : conteneur $PG_CONTAINER hors préfixe infal105-rb-"; exit 2;; esac
fail=0; res="$OUT/results.tsv"; printf 'controle\tstatut\tdetail\n' > "$res"
chk() { local ok=$1 name=$2 detail=${3:-}; if [ "$ok" = 0 ]; then echo "PASS  $name"; printf '%s\tPASS\t%s\n' "$name" "$detail" >> "$res"; else echo "FAIL  $name $detail"; printf '%s\tFAIL\t%s\n' "$name" "$detail" >> "$res"; fail=1; fi; }
sql() { local db=$1; shift; docker exec -i -e PGPASSWORD="$PGPW" "$PG_CONTAINER" psql -U "$PGU" -d "$db" -X -q -A -t "$@"; }
url() { echo "postgres://$PGU:$PGPW@127.0.0.1:$PGPORT/$1"; }
PIDS=()
cleanup() { for p in "${PIDS[@]}"; do kill "$p" 2>/dev/null; done; for d in rbmig_src rbmig_copy rbmig_restore; do sql postgres -c "DROP DATABASE IF EXISTS $d WITH (FORCE)" >/dev/null 2>&1; done; }
trap cleanup EXIT
start() { # start NOM SRC DB PORT : lance le serveur du jeu ; attend /readyz
  ( cd "$2" && DATABASE_URL=$(url "$3") HOST=127.0.0.1 PORT=$4 exec node src/server.mjs ) > "$OUT/serveur-$1.log" 2>&1 &
  PIDS+=($!); eval "PID_$1=$!"
  for _ in $(seq 40); do curl -fs "http://127.0.0.1:$4/readyz" >/dev/null 2>&1 && return 0; sleep 0.5; done; return 1
}
stop() { local v="PID_$1"; kill "${!v}" 2>/dev/null; wait "${!v}" 2>/dev/null; }
api() { curl -s -w '\n%{http_code}' "$@"; }

for d in rbmig_src rbmig_copy rbmig_restore; do sql postgres -c "CREATE DATABASE $d" >/dev/null || { echo "création $d impossible"; exit 2; }; done

echo "== 1. base source créée par l'ANCIENNE baseline"
start old "$BASE" rbmig_src 18301; chk $? "ancienne baseline démarre (schéma 001)"
sql rbmig_src -c "SELECT coalesce(string_agg(table_name,','  ORDER BY table_name),'') FROM information_schema.tables WHERE table_schema='public'" > "$OUT/01-tables-avant.txt"
chk $([ "$(cat "$OUT/01-tables-avant.txt")" = "interactions,inventory,players" ] && echo 0 || echo 1) "tables de la baseline = interactions,inventory,players" "$(cat "$OUT/01-tables-avant.txt")"
# données de jeu réelles via l'API : joueur A termine la quête d'accueil, joueur B l'accepte seulement
ba=http://127.0.0.1:18301
NPC=$(curl -s $ba/api/world | jq -er '.npc.id'); chk $? "id du PNJ lu depuis /api/world de la baseline" "$NPC"
ra=$(curl -s -X POST $ba/api/players -H 'content-type: application/json' -d '{"name":"Migrant A"}'); TA=$(jq -r .token <<<"$ra"); IDA=$(jq -r .player.id <<<"$ra")
rb=$(curl -s -X POST $ba/api/players -H 'content-type: application/json' -d '{"name":"Migrant B"}'); TB=$(jq -r .token <<<"$rb")
curl -s -X POST $ba/api/quests/welcome/accept -H "authorization: Bearer $TA" -H 'idempotency-key: mig-a-1' >/dev/null
curl -s -X POST $ba/api/interactions -H "authorization: Bearer $TA" -H 'idempotency-key: mig-a-2' -H 'content-type: application/json' -d "{\"action\":\"talk\",\"target\":\"$NPC\"}" > "$OUT/01-reponse-a-2-ancienne.json"
REW=$(jq -er '.player.inventory|keys[0]' "$OUT/01-reponse-a-2-ancienne.json"); chk $? "joueur A a terminé la quête d'accueil sur l'ancienne baseline (récompense reçue)" "$REW"
curl -s -X POST $ba/api/quests/welcome/accept -H "authorization: Bearer $TB" -H 'idempotency-key: mig-b-1' >/dev/null
echo "token A/B non conservés dans les preuves" > "$OUT/01-note.txt"
sql rbmig_src -f - < "$BASE/scripts/integrity.sql" > "$OUT/02-integrite-source-baseline.txt"
chk $([ -s "$OUT/02-integrite-source-baseline.txt" ] && echo 0 || echo 1) "empreinte d'intégrité source (script de la baseline)" "$(wc -l < "$OUT/02-integrite-source-baseline.txt") lignes"
stop old

echo "== 2. copie isolée (pg_dump -> rbmig_copy)"
docker exec -e PGPASSWORD="$PGPW" "$PG_CONTAINER" pg_dump -U "$PGU" -Fc rbmig_src > "$OUT/.src.dump" && \
  docker exec -i -e PGPASSWORD="$PGPW" "$PG_CONTAINER" pg_restore -U "$PGU" -d rbmig_copy --no-owner < "$OUT/.src.dump"; chk $? "copie par pg_dump/pg_restore"
sql rbmig_copy -f - < "$BASE/scripts/integrity.sql" > "$OUT/03-integrite-copie-avant-migration.txt"
chk $(diff -q "$OUT/02-integrite-source-baseline.txt" "$OUT/03-integrite-copie-avant-migration.txt" >/dev/null && echo 0 || echo 1) "copie identique à la source (empreintes)"

echo "== 3. migration par le démarrage de la CANDIDATE"
start new "$CAND" rbmig_copy 18302; chk $? "candidate démarre sur base ancienne (migration auto)"
sql rbmig_copy -c "SELECT string_agg(version,',' ORDER BY version) FROM schema_migrations" > "$OUT/04-schema-migrations.txt"
chk $([ "$(cat "$OUT/04-schema-migrations.txt")" = "001,002" ] && echo 0 || echo 1) "schema_migrations = 001,002" "$(cat "$OUT/04-schema-migrations.txt")"
sql rbmig_copy -f - < "$BASE/scripts/integrity.sql" > "$OUT/05-integrite-copie-apres-migration-script-baseline.txt"
chk $(diff -q "$OUT/02-integrite-source-baseline.txt" "$OUT/05-integrite-copie-apres-migration-script-baseline.txt" >/dev/null && echo 0 || echo 1) "données conservées : empreintes baseline identiques après migration"
sql rbmig_copy -f - < "$CAND/scripts/integrity.sql" > "$OUT/06-integrite-copie-apres-migration-script-candidate.txt"
# toutes les lignes de l'ancien script doivent se retrouver telles quelles dans la sortie du nouveau
miss=$(grep -vxFf "$OUT/06-integrite-copie-apres-migration-script-candidate.txt" "$OUT/02-integrite-source-baseline.txt" | wc -l)
chk $([ "$miss" = 0 ] && echo 0 || echo 1) "script d'intégrité candidate ⊇ baseline (lignes absentes: $miss)"
grep -E '^(quest_progress|schema_migrations)' "$OUT/06-integrite-copie-apres-migration-script-candidate.txt" > "$OUT/06b-lignes-nouvelles.txt"

echo "== 4. anciens joueurs jouables, rejeu idempotent de l'ancienne réponse"
nw=http://127.0.0.1:18302
r=$(api $nw/api/players/me -H "authorization: Bearer $TA"); chk $([ "$(tail -1 <<<"$r")" = 200 ] && echo 0 || echo 1) "ancien joueur A authentifié (token conservé)"
echo "$r" | head -n -1 | jq -S . > "$OUT/07-joueur-a-apres.json" 2>/dev/null
chk $([ -n "$REW" ] && [ "$(jq -r --arg r "$REW" '.inventory[$r] // 0' "$OUT/07-joueur-a-apres.json")" = 1 ] && [ "$(jq -r .quest "$OUT/07-joueur-a-apres.json")" = complete ] && echo 0 || echo 1) "récompense (1 × $REW) et quête d'accueil terminée conservées pour A"
r=$(curl -s -X POST $nw/api/interactions -H "authorization: Bearer $TA" -H 'idempotency-key: mig-a-2' -H 'content-type: application/json' -d "{\"action\":\"talk\",\"target\":\"$NPC\"}")
chk $([ "$(jq -S . <<<"$r")" = "$(jq -S . "$OUT/01-reponse-a-2-ancienne.json")" ] && echo 0 || echo 1) "rejeu de la clé d'idempotence ancienne : réponse stockée identique"
r=$(api $nw/api/quests -H "authorization: Bearer $TB"); echo "$r" | head -n -1 | jq -S . > "$OUT/08-quetes-b.json"
chk $([ "$(jq -r 'map(.id)|join(",")' "$OUT/08-quetes-b.json")" != "" ] && echo 0 || echo 1) "GET /api/quests (B) : $(jq -r 'map(.id)|join(",")' "$OUT/08-quetes-b.json")"
# écriture dans la nouvelle table par un ancien joueur
r=$(api -X POST $nw/api/quests/golem-de-maintenance/accept -H "authorization: Bearer $TA" -H 'idempotency-key: mig-a-golem'); echo "$r" | head -1 > "$OUT/09-golem-accept.json"
chk $([ "$(tail -1 <<<"$r")" = 200 ] && echo 0 || echo 1) "ancien joueur accepte la quête golem (écrit quest_progress)" "http $(tail -1 <<<"$r")"
sql rbmig_copy -c "SELECT count(*) FROM quest_progress" > "$OUT/09b-quest-progress-count.txt"
sql rbmig_copy -f - < "$CAND/scripts/integrity.sql" > "$OUT/10-integrite-copie-apres-jeu-candidate.txt"
stop new

echo "== 5. redémarrage candidate (migration idempotente, aucune donnée modifiée)"
start new2 "$CAND" rbmig_copy 18303; chk $? "redémarrage candidate sans erreur"
sql rbmig_copy -f - < "$CAND/scripts/integrity.sql" > "$OUT/11-integrite-apres-redemarrage.txt"
chk $(diff -q "$OUT/10-integrite-copie-apres-jeu-candidate.txt" "$OUT/11-integrite-apres-redemarrage.txt" >/dev/null && echo 0 || echo 1) "second démarrage : empreintes inchangées"
stop new2

echo "== 6. RETOUR ARRIÈRE (a) code ancien sur base MIGRÉE puis jouée par la candidate"
start old2 "$BASE" rbmig_copy 18304; chk $? "ancienne baseline démarre sur base migrée (schéma additif toléré)"
r=$(api http://127.0.0.1:18304/api/players/me -H "authorization: Bearer $TA"); chk $([ "$(tail -1 <<<"$r")" = 200 ] && echo 0 || echo 1) "ancien code lit un joueur migré"
echo "$r" | head -n -1 > "$OUT/12-joueur-a-ancien-code.json"
sql rbmig_copy -f - < "$BASE/scripts/integrity.sql" > "$OUT/13-integrite-baseline-sur-base-migree.txt"
stop old2
# écart attendu : la progression du golem n'est visible que de la candidate ; l'ancien code ne la voit pas
echo "note : l'ancien code ignore quest_progress ; une progression golem acquise est invisible mais conservée (table non supprimée)." > "$OUT/13-note.txt"
sql rbmig_copy -c "SELECT count(*) FROM quest_progress" > "$OUT/13b-quest-progress-conservee.txt"
chk $([ "$(cat "$OUT/13b-quest-progress-conservee.txt")" -ge 1 ] && echo 0 || echo 1) "quest_progress conservée après retour du code ancien" "lignes=$(cat "$OUT/13b-quest-progress-conservee.txt")"

echo "== 7. RETOUR ARRIÈRE (b) restauration de la sauvegarde PRÉ-MIGRATION"
docker exec -i -e PGPASSWORD="$PGPW" "$PG_CONTAINER" pg_restore -U "$PGU" -d rbmig_restore --no-owner < "$OUT/.src.dump"; chk $? "restauration de la sauvegarde pré-migration"
sql rbmig_restore -f - < "$BASE/scripts/integrity.sql" > "$OUT/14-integrite-restauree.txt"
chk $(diff -q "$OUT/02-integrite-source-baseline.txt" "$OUT/14-integrite-restauree.txt" >/dev/null && echo 0 || echo 1) "base restaurée identique à la source d'avant migration"
rm -f "$OUT/.src.dump"

echo "== 8. migration INVERSE : non supportée (constat)"
test -z "$(ls "$CAND"/migrations | grep -i -E 'down|rollback')"; chk $? "aucun script de migration inverse dans la candidate (non supportée, signalé)"
echo; column -t -s $'\t' "$res"
[ "$fail" = 0 ] && { echo "RÉSULTAT : PASS"; exit 0; } || { echo "RÉSULTAT : FAIL"; exit 1; }
