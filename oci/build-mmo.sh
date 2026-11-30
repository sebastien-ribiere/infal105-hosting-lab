#!/usr/bin/env bash
# Construit l'image du MMO depuis le SHA épinglé, bases figées par digest, et la pousse
# dans un registre (local de labo par défaut). Le Dockerfile du jeu n'est PAS modifié :
# la base `node:22-bookworm-slim` est remplacée à la construction par sa référence digest
# (--build-context), ce qui constitue l'overlay auditable demandé par CA-A2.
#
# Usage : oci/build-mmo.sh --src CHECKOUT --revision a|b [--repo REGISTRE/DEPOT] [--builder NOM] [--no-cache] [--out DOSSIER]
#   --src       checkout git du dépôt mmo-GuildOps (au SHA du verrou, propre)
#   --revision  a ou b : deux artefacts du MÊME code, distingués par le seul label infal105.revision
#   --repo      dépôt cible (défaut : application.lab_registry_repository du verrou)
#   --out       dossier où écrire metadata.json et le résumé (défaut : artifacts/oci)
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
src='' rev='' repo='' builder=infal105-builder nocache='' out=artifacts/oci
while [ $# -gt 0 ]; do
  case "$1" in
    --src) src=$2; shift 2;; --revision) rev=$2; shift 2;; --repo) repo=$2; shift 2;;
    --builder) builder=$2; shift 2;; --no-cache) nocache=--no-cache; shift;; --out) out=$2; shift 2;;
    *) echo "option inconnue : $1" >&2; exit 2;;
  esac
done
[ -n "$src" ] && [[ "$rev" =~ ^[ab]$ ]] || { echo "usage: $0 --src CHECKOUT --revision a|b [--repo R]" >&2; exit 2; }
eval "$(node "$here/lock.mjs" env --export ${repo:+--repo "$repo"})"
repo=${repo:-$GUILDOPS_IMAGE_REPO}

node "$here/lock.mjs" check-checkout "$src"
epoch=$(git -C "$src" log -1 --format=%ct "$GUILDOPS_COMMIT")
created=$(date -u -d "@$epoch" +%Y-%m-%dT%H:%M:%SZ)
mkdir -p "$out"
meta="$out/metadata-$rev.json"

# Contexte = exactement l'arbre du commit (git archive), pas le répertoire de travail.
git -C "$src" archive --format=tar "$GUILDOPS_COMMIT" | \
SOURCE_DATE_EPOCH=$epoch docker buildx build $nocache \
  --builder "$builder" \
  --platform linux/amd64 \
  --build-context "node:22-bookworm-slim=docker-image://$NODE_IMAGE" \
  --build-arg SOURCE_DATE_EPOCH="$epoch" \
  --label "org.opencontainers.image.source=$GUILDOPS_REPOSITORY" \
  --label "org.opencontainers.image.revision=$GUILDOPS_COMMIT" \
  --label "org.opencontainers.image.created=$created" \
  --label "org.opencontainers.image.base.name=$NODE_IMAGE" \
  --label "infal105.revision=$rev" \
  --provenance=mode=max \
  --metadata-file "$meta" \
  --output "type=image,name=$repo:infal105-$rev,push=true,rewrite-timestamp=true" \
  -

index=$(jq -r '."containerimage.digest"' "$meta")
echo "index (image + attestation) : $repo@$index"
docker buildx imagetools inspect "$repo@$index" --format '{{json .Manifest}}' > "$out/index-$rev.json"
amd64=$(jq -r '.manifests[] | select(.platform.os=="linux" and .platform.architecture=="amd64") | .digest' "$out/index-$rev.json")
echo "manifeste linux/amd64       : $repo@$amd64"
