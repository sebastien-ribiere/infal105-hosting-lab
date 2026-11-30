# shellcheck shell=bash
# Assistants communs des suites de tests de l'outillage (à sourcer après qa-lib.sh).
# Variables attendues : out, results, tmp, n, failed.

# cas NOM ATTENDU fonction : la fonction renvoie 0 si le comportement attendu est constaté.
cas() {
  local name=$1 want=$2; shift 2; n=$((n+1)); local log; log=$(printf '%02d-%s.log' "$n" "$name")
  echo "== [$n] $name — attendu : $want"
  ( set -o pipefail; "$@" ) > "$out/$log" 2>&1; local rc=$?
  local st=CONFORME; [ $rc = 0 ] || { st="NON-CONFORME(rc=$rc)"; failed=$((failed+1)); }
  printf '%s\t%s\t%s\t%s\t%s\n' "$n" "$name" "$want" "$st" "$log" >> "$results"; echo "   -> $st"
}
# doit_echouer LIBELLÉ MOTIF commande... : rc≠0, MOTIF présent, aucun PASS final dans la sortie.
doit_echouer() {
  local l=$1 pat=$2 o rc=0; shift 2
  o=$("$@" 2>&1) || rc=$?
  printf '%s\n' "$o" | sed 's/^/    | /'
  if [ $rc = 0 ]; then echo "ÉCART [$l] : succès (rc=0) alors qu'un échec était attendu"; return 1; fi
  if ! grep -Eq -- "$pat" <<<"$o"; then echo "ÉCART [$l] : échec rc=$rc sans le motif attendu « $pat » (cause inattendue)"; return 1; fi
  if grep -Eq 'VERDICT PASS|RÉSULTAT : PASS|^OK relevés identiques|^OK identité et inventaire restaurés|^OK « [^»]* » détruit' <<<"$o"; then echo "ÉCART [$l] : PASS trompeur dans la sortie"; return 1; fi
  echo "DÉTECTÉ [$l] : rc=$rc, motif « $pat »"
}
doit_reussir() { local l=$1 rc=0; shift; ( "$@" ) > "$tmp/pos.log" 2>&1 || rc=$?; sed 's/^/    | /' "$tmp/pos.log"; [ $rc = 0 ] && echo "CONTRÔLE POSITIF [$l] : OK" || { echo "CONTRÔLE POSITIF [$l] en échec (rc=$rc) : le cas ne prouverait rien"; return 1; }; }
aucune_ressource() { local left; left=$(qa_resources "$1") || return 1; [ -z "$left" ] && echo "aucune ressource « $1 » présente" || { echo "ÉCART : ressources « $1 » : $left"; return 1; }; }


# Registre des ressources Docker créées par une suite : « type<TAB>nom », étiquette infal105.tout.
cree() { printf '%s\t%s\n' "$1" "$2" >> "$tmp/crees"; }
# detruire_crees ÉTIQUETTE : supprime exactement les ressources enregistrées, après avoir vérifié
# qu'elles portent infal105.tout=ÉTIQUETTE ; un homonyme non possédé est conservé et signalé.
detruire_crees() {
  local tag=$1 t name lab r=0
  [ -s "$tmp/crees" ] || return 0
  while IFS=$'\t' read -r t name; do
    case "$t" in
      conteneur) docker inspect "$name" >/dev/null 2>&1 || continue; lab=$(docker inspect -f '{{index .Config.Labels "infal105.tout"}}' "$name") || { r=1; continue; };;
      volume) docker volume inspect "$name" >/dev/null 2>&1 || continue; lab=$(docker volume inspect -f '{{index .Labels "infal105.tout"}}' "$name") || { r=1; continue; };;
      reseau) docker network inspect "$name" >/dev/null 2>&1 || continue; lab=$(docker network inspect -f '{{index .Labels "infal105.tout"}}' "$name") || { r=1; continue; };;
    esac
    [ "$lab" = "$tag" ] || { echo "!! $t $name non possédé (infal105.tout=« $lab ») : conservé"; r=1; continue; }
    case "$t" in conteneur) docker rm -f "$name" >/dev/null;; volume) docker volume rm "$name" >/dev/null;; reseau) docker network rm "$name" >/dev/null;; esac \
      || { echo "!! suppression de $t $name en échec"; r=1; }
  done < "${tac_crees:-$tmp/crees}"
  return $r
}
