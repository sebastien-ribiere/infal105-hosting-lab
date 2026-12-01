#!/usr/bin/env bash
# Vérifie un artefact MMO avant usage en TP : tirage PAR DIGEST, chaîne index -> manifeste -> config
# conforme au verrou, plateforme, lien au SHA source et provenance BuildKit.
#
# Usage : oci/verify-image.sh a|b [--repo REGISTRE/DEPOT] [--no-pull] [--degrade-local]
#
# Verdicts (dernière ligne) et codes de sortie :
#   PASS     (0) tous les contrôles, registre compris : artefact qualifié ;
#   KO       (1) au moins un contrôle en échec (arrêt au premier) ;
#   DEGRADE  (3) uniquement avec --degrade-local, quand le registre (index, attestation) est
#                injoignable : contrôles locaux seulement. Ce n'est PAS une qualification.
#   usage    (2)
# Sans --degrade-local, un registre injoignable ou une provenance absente donne KO, jamais PASS.
#
# Portée : l'attestation de provenance BuildKit (SLSA) relie l'image au digest de la base Node et
# au contexte de build ; elle est stockée à côté de l'image, sans signature. Elle n'établit PAS
# l'identité de confiance de celui qui a construit (ce serait le rôle d'une signature, hors cours).
# N'affiche aucun secret.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
usage() { echo "usage: $0 a|b [--repo R] [--no-pull] [--degrade-local]" >&2; exit 2; }
rev=${1:-}; [ $# -gt 0 ] && shift
repo_args=() pull=1 degrade=0
while [ $# -gt 0 ]; do case "$1" in
  --repo) [ $# -ge 2 ] || usage; repo_args=(--repo "$2"); shift 2;;
  --no-pull) pull=0; shift;;
  --degrade-local) degrade=1; shift;;
  *) usage;; esac; done
[[ "$rev" =~ ^[ab]$ ]] || usage
fail() { echo "KO $*"; echo "VERDICT KO artefact $rev"; exit 1; }
ok() { echo "OK $*"; }
for t in jq docker node; do command -v "$t" >/dev/null || fail "outil $t absent"; done

# Références : lues depuis le verrou validé, sans eval (clé par clé, grammaire contrôlée).
envtxt=$(node "$here/lock.mjs" env "${repo_args[@]}") || fail "verrou illisible ou invalide"
while IFS='=' read -r k v; do
  [[ "$k" =~ ^[A-Z][A-Z0-9_]*$ && "$v" =~ ^[A-Za-z0-9@:/._+-]+$ ]] || fail "ligne de verrou inattendue"
  printf -v "$k" '%s' "$v"
done <<<"$envtxt"
var=GUILDOPS_IMAGE_${rev^^}; ref=${!var:-}
[ -n "$ref" ] || fail "révision $rev absente du verrou"
repo=${ref%@*}
lock="$here/../guildops.lock.json"
want_idx=$(jq -er --arg r "$rev" '.application.revisions[$r].index_digest' "$lock") || fail "index_digest absent"
want_man=$(jq -er --arg r "$rev" '.application.revisions[$r].manifest_digest_linux_amd64' "$lock") || fail "manifest absent"
want_cfg=$(jq -er --arg r "$rev" '.application.revisions[$r].config_digest' "$lock") || fail "config_digest absent"
node_idx=${NODE_IMAGE##*@}
node_amd64=$(jq -er '.base_images.node["linux/amd64"]' "$lock") || fail "digest amd64 de la base Node absent"
ok "verrou : $ref (dépôt ${GUILDOPS_IMAGE_SOURCE})"

# --- 1. Contrôles locaux (moteur ciblé par le client docker) ---
if [ "$pull" = 1 ]; then docker pull -q "$ref" >/dev/null || fail "tirage de $ref impossible"; fi
docker image inspect "$ref" >/dev/null 2>&1 || fail "image $ref absente localement"
ok "image présente par digest : $ref"
plat=$(docker image inspect "$ref" --format '{{.Os}}/{{.Architecture}}') || fail "inspection impossible"
[ "$plat" = linux/amd64 ] && ok "plateforme $plat" || fail "plateforme $plat != linux/amd64"
labels=$(docker image inspect "$ref" --format '{{json .Config.Labels}}') || fail "inspection impossible"
lab() { jq -r --arg k "$1" '.[$k] // empty' <<<"$labels"; }
[ "$(lab org.opencontainers.image.revision)" = "$GUILDOPS_COMMIT" ] && ok "label revision = $GUILDOPS_COMMIT" || fail "label revision « $(lab org.opencontainers.image.revision) »"
[ "$(lab infal105.revision)" = "$rev" ] && ok "label infal105.revision = $rev" || fail "label infal105.revision « $(lab infal105.revision) »"
[ "$(lab org.opencontainers.image.base.name)" = "$NODE_IMAGE" ] && ok "label base = $NODE_IMAGE" || fail "label base « $(lab org.opencontainers.image.base.name) »"

# L'« ID local » dépend du magasin d'images : digest de CONFIG (magasin classique overlay2) ou
# digest de MANIFESTE/INDEX (magasin containerd). Ce n'est jamais la référence de diffusion.
got_id=$(docker image inspect "$ref" --format '{{.Id}}') || fail "inspection impossible"
case "$got_id" in
  "$want_cfg") ok "ID local = digest de config du verrou (magasin classique) : $got_id";;
  "$want_man"|"$want_idx") ok "ID local = digest de manifeste/index du verrou (magasin containerd) : $got_id";;
  *) fail "ID local $got_id ne correspond à aucun digest du verrou";;
esac

# Les calques de la base Node épinglée doivent être un préfixe exact des calques de l'image.
mine=$(docker image inspect "$ref" --format '{{json .RootFS.Layers}}' | jq -er '.[]') || fail "calques illisibles"

# --- 2. Contrôles registre (obligatoires pour PASS) ---
registry_ok=1
raw_idx=$(docker buildx imagetools inspect "$repo@$want_idx" --raw 2>/dev/null) || registry_ok=0
if [ "$registry_ok" = 0 ]; then
  [ "$degrade" = 1 ] || fail "index $repo@$want_idx injoignable : chaîne et provenance invérifiables (--degrade-local pour un contrôle local NON qualifiant)"
  echo "DEGRADE registre injoignable : chaîne index/manifeste/config, calques de base et provenance NON vérifiés"
  echo "VERDICT DEGRADE artefact $rev (vérification locale partielle, non qualifiante)"
  exit 3
fi
jq -e '.mediaType == "application/vnd.oci.image.index.v1+json" or .mediaType == "application/vnd.docker.distribution.manifest.list.v2+json"' <<<"$raw_idx" >/dev/null \
  || fail "$want_idx n'est pas un index"
got_man=$(jq -r '[.manifests[] | select(.platform.os == "linux" and .platform.architecture == "amd64")] | if length == 1 then .[0].digest else "" end' <<<"$raw_idx")
[ "$got_man" = "$want_man" ] && ok "index -> manifeste linux/amd64 = $want_man" || fail "index -> manifeste linux/amd64 « $got_man » != $want_man"
raw_man=$(docker buildx imagetools inspect "$repo@$want_man" --raw 2>/dev/null) || fail "manifeste $want_man injoignable"
got_cfg=$(jq -r '.config.digest // empty' <<<"$raw_man")
[ -n "$got_cfg" ] || fail "manifeste sans digest de config"
[ "$got_cfg" = "$want_cfg" ] && ok "manifeste -> config = $want_cfg" || fail "manifeste -> config $got_cfg != $want_cfg"

base_raw=$(docker buildx imagetools inspect "$NODE_IMAGE" --format '{{json .Image}}' 2>/dev/null) || fail "base $NODE_IMAGE injoignable"
base=$(jq -er '(."linux/amd64" // .).rootfs.diff_ids | .[]' <<<"$base_raw") || fail "calques de la base illisibles"
n=$(wc -l <<<"$base")
[ "$(head -n "$n" <<<"$mine")" = "$base" ] && ok "$n calques de base identiques à $NODE_IMAGE (linux/amd64)" || fail "calques de base différents de $NODE_IMAGE"

# Attestation : présente dans l'index, rattachée au manifeste amd64, avec la base Node épinglée.
att=$(jq -r --arg m "$want_man" '[.manifests[] | select(.annotations["vnd.docker.reference.type"] == "attestation-manifest" and .annotations["vnd.docker.reference.digest"] == $m)] | length' <<<"$raw_idx")
[ "$att" = 1 ] && ok "attestation rattachée au manifeste $want_man" || fail "provenance absente : aucune attestation rattachée à $want_man dans l'index"
prov=$(docker buildx imagetools inspect "$repo@$want_idx" --format '{{json .Provenance}}' 2>/dev/null) || fail "provenance illisible"
deps=$(jq -c '[.SLSA.buildDefinition.resolvedDependencies[]?, .SLSA.materials[]? | select(type == "object" and (.uri // "" | startswith("pkg:docker/node@")))]' <<<"$prov" 2>/dev/null) || fail "provenance illisible"
[ "$(jq length <<<"$deps")" -ge 1 ] || fail "provenance sans matériau pkg:docker/node"
jq -e --arg a "${node_idx#sha256:}" --arg b "${node_amd64#sha256:}" 'all(.[]; .digest.sha256 == $a or .digest.sha256 == $b)' <<<"$deps" >/dev/null \
  && ok "provenance : matériau(x) Node = $(jq -r '[.[].uri] | unique | join(", ")' <<<"$deps")" \
  || fail "provenance : base Node différente de la base épinglée ($(jq -r '[.[].digest.sha256] | join(",")' <<<"$deps"))"
echo "VERDICT PASS artefact $rev vérifié (provenance BuildKit non signée : voir l'en-tête)"
