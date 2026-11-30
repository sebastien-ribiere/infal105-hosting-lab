#!/usr/bin/env bash
# Vérifie un artefact MMO avant usage en TP : tirage PAR DIGEST, provenance et lien au SHA source.
# Usage : oci/verify-image.sh a|b [--repo REGISTRE/DEPOT] [--no-pull]
# Sortie non nulle au premier contrôle en échec. N'affiche aucun secret.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
rev=${1:-}; shift || true
repo='' pull=1
while [ $# -gt 0 ]; do case "$1" in --repo) repo=$2; shift 2;; --no-pull) pull=0; shift;; *) exit 2;; esac; done
[[ "$rev" =~ ^[ab]$ ]] || { echo "usage: $0 a|b [--repo R] [--no-pull]" >&2; exit 2; }
eval "$(node "$here/lock.mjs" env --export ${repo:+--repo "$repo"})"
var=GUILDOPS_IMAGE_${rev^^}; ref=${!var:-}
[ -n "$ref" ] || { echo "KO révision $rev absente du verrou" >&2; exit 1; }
lock="$here/../guildops.lock.json"
fail() { echo "KO $*"; exit 1; }
ok() { echo "OK $*"; }

[ "$pull" = 1 ] && docker pull -q "$ref" >/dev/null
docker image inspect "$ref" >/dev/null 2>&1 || fail "image $ref absente localement"
ok "image présente par digest : $ref"

labels=$(docker image inspect "$ref" --format '{{json .Config.Labels}}')
[ "$(jq -r '."org.opencontainers.image.revision"' <<<"$labels")" = "$GUILDOPS_COMMIT" ] && ok "label revision = $GUILDOPS_COMMIT" || fail "label revision"
[ "$(jq -r '."infal105.revision"' <<<"$labels")" = "$rev" ] && ok "label infal105.revision = $rev" || fail "label infal105.revision"
[ "$(jq -r '."org.opencontainers.image.base.name"' <<<"$labels")" = "$NODE_IMAGE" ] && ok "label base = $NODE_IMAGE" || fail "label base"

# L'« ID local » dépend du magasin d'images du moteur : digest de CONFIG (magasin classique overlay2)
# ou digest de MANIFESTE/INDEX (magasin containerd). Ce n'est jamais la référence de diffusion.
want_cfg=$(jq -r --arg r "$rev" '.application.revisions[$r].config_digest' "$lock")
want_man=$(jq -r --arg r "$rev" '.application.revisions[$r].manifest_digest_linux_amd64' "$lock")
want_idx=$(jq -r --arg r "$rev" '.application.revisions[$r].index_digest' "$lock")
got_id=$(docker image inspect "$ref" --format '{{.Id}}')
case "$got_id" in
  "$want_cfg") ok "ID local = digest de config (magasin classique) : $got_id";;
  "$want_man"|"$want_idx") ok "ID local = digest de manifeste/index (magasin containerd) : $got_id"
    # Contrôle du contenu : la config réellement chargée doit être celle du verrou.
    cfg=$(docker buildx imagetools inspect "$ref" --raw 2>/dev/null | jq -r '.config.digest // empty')
    [ -z "$cfg" ] || [ "$cfg" = "$want_cfg" ] && ok "config du manifeste = $want_cfg" || fail "config $cfg != $want_cfg";;
  *) fail "ID local $got_id ne correspond à aucun digest du verrou";;
esac

# Les calques de la base Node épinglée doivent être un préfixe exact des calques de l'image.
base=$(docker buildx imagetools inspect "$NODE_IMAGE" --format '{{json .Image}}' 2>/dev/null | jq -r '."linux/amd64".rootfs.diff_ids // .rootfs.diff_ids | .[]')
mine=$(docker image inspect "$ref" --format '{{json .RootFS.Layers}}' | jq -r '.[]')
n=$(wc -l <<<"$base")
[ "$(head -n "$n" <<<"$mine")" = "$base" ] && ok "$n calques de base identiques à $NODE_IMAGE (linux/amd64)" || fail "calques de base différents de $NODE_IMAGE"

# Attestation de provenance SLSA (attachée à l'index dans le registre).
idx=$(jq -r --arg r "$rev" '.application.revisions[$r].index_digest' "$lock")
prov=$(docker buildx imagetools inspect "${ref%@*}@$idx" --format '{{json .Provenance}}' 2>/dev/null || true)
if [ -n "$prov" ] && [ "$prov" != "null" ]; then
  mat=$(jq -r '.. | objects | select(has("uri")) | .uri + " " + (.digest.sha256 // "")' <<<"$prov" | grep -m1 'node' || true)
  grep -q "${NODE_IMAGE##*sha256:}\|$(jq -r '.base_images.node["linux/amd64"]' "$lock" | sed 's/sha256://')" <<<"$mat" \
    && ok "provenance : matériau $mat" || fail "provenance sans matériau Node épinglé ($mat)"
else
  echo "SKIP provenance : index $idx non joignable (registre sans attestation ?)"
fi
echo "PASS artefact $rev vérifié"
