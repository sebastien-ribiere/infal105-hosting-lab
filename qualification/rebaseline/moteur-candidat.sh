#!/usr/bin/env bash
# Moteur Docker ISOLÉ (dind) pour construire et qualifier les artefacts CANDIDATS, sans toucher au moteur
# partagé ni au registre/builder/volumes de la baseline précédente (infal105-registry, infal105-builder,
# infal105-registry-data restent intacts).
#
#   moteur-candidat.sh up     KIT_DE_BUILD   -> crée le moteur, écrit work/moteur-cand/moteur.env
#   moteur-candidat.sh down                  -> détruit le moteur et son volume (le registre candidat, sur
#                                               l'hôte dans work/registre-cand, est CONSERVÉ)
#   . work/moteur-cand/moteur.env            -> le client docker cible le moteur isolé
#
# Ressources (préfixe exclusif infal105-rb-engine, refus si l'une existe déjà) :
#   conteneur infal105-rb-engine (dind, image du verrou par digest), volume infal105-rb-engine-data
#   réseau : pont par défaut (le dind est joint par son IP, en TLS) ; 127.0.0.1:5105 de l'hôte -> registre candidat
#            du dind (même adresse des deux côtés : les références du verrou valent dedans comme dehors)
# Le dépôt du kit est monté en LECTURE SEULE ; le dossier work/registre-cand en écriture (données du registre).
set -euo pipefail
kit=$(cd "$(dirname "$0")/../.." && pwd)
P=infal105-rb-engine; VOL=$P-data
PORTS=(15433 18105 18106 18107 18443)   # ports de recette : hôte 127.0.0.1:p -> dind p+10000 -> relais -> 127.0.0.1:p du dind
mw="$kit/work/moteur-cand"; reg="$kit/work/registre-cand"
NODE_IMAGE=$(jq -er '.base_images.node | "\(.tag)@\(.index_digest)"' "$kit/guildops.lock.json")
REGISTRY_IMAGE=$(jq -er '.build_tooling.registry | "\(.tag)@\(.index_digest)"' "$kit/guildops.lock.json")
BUILDKIT_IMAGE=$(jq -er '.build_tooling.buildkit | "\(.tag)@\(.index_digest)"' "$kit/guildops.lock.json")
DIND=$(jq -er '.build_tooling.dind | "\(.tag)@\(.index_digest)"' "$kit/guildops.lock.json")
die() { echo "KO : $*" >&2; exit 1; }
up() {
  unset DOCKER_HOST DOCKER_TLS_VERIFY DOCKER_CERT_PATH DOCKER_CONTEXT DOCKER_CONFIG
  docker inspect "$P" >/dev/null 2>&1 && die "conteneur $P déjà présent (propriétaire inconnu : non touché)"
  docker volume inspect "$VOL" >/dev/null 2>&1 && die "volume $VOL déjà présent (non touché)"
  [ ! -e "$mw/instance" ] || die "$mw/instance présent : instance précédente non détruite"
  ! ss -ltnH "sport = :5105" | grep -q . || die "port hôte 127.0.0.1:5105 occupé (registre de labo de la baseline ? non touché)"
  for p in "${PORTS[@]}"; do ! ss -ltnH "sport = :$p" | grep -q . || die "port hôte $p occupé"; done
  mkdir -p "$mw" "$reg"; chmod 700 "$mw"
  local id; id=$(openssl rand -hex 8); echo "$id" > "$mw/instance"
  docker volume create --label infal105.role=moteur-candidat --label "infal105.instance=$id" "$VOL" >/dev/null
  docker run -d --privileged --name "$P" --hostname "$P" --label infal105.role=moteur-candidat --label "infal105.instance=$id" \
    -p 127.0.0.1:5105:5105 $(for p in "${PORTS[@]}"; do printf -- "-p 127.0.0.1:%s:%s " "$p" "$((p+10000))"; done) -v "$VOL:/var/lib/docker" -v "$kit:$kit:ro" -v "$reg:$reg" "$DIND" --label infal105.moteur=isole >/dev/null
  for _ in $(seq 90); do docker exec "$P" docker info >/dev/null 2>&1 && break; sleep 1; done
  docker exec "$P" docker info >/dev/null || die "dockerd du moteur isolé indisponible"
  rm -rf "$mw/certs"; mkdir -p "$mw/certs"; docker cp "$P:/certs/client/." "$mw/certs/" >/dev/null; chmod 600 "$mw/certs/key.pem"
  local ip; ip=$(docker inspect -f '{{(index .NetworkSettings.Networks "bridge").IPAddress}}' "$P")
  # Contexte Docker dans une configuration cliente PRIVÉE (buildx exige un contexte, pas des variables TLS) :
  # ~/.docker de l'utilisateur (builders, contexte, identifiants) n'est ni lu ni modifié.
  mkdir -p "$mw/docker-config"
  DOCKER_CONFIG="$mw/docker-config" docker context create rb-engine \
    --docker "host=tcp://$ip:2376,ca=$mw/certs/ca.pem,cert=$mw/certs/cert.pem,key=$mw/certs/key.pem" >/dev/null
  # DOCKER_HOST + TLS : même convention que l'ancien moteur isolé (les recettes distinguent « moteur distant » par
  # DOCKER_HOST). DOCKER_CONFIG privé : le contexte rb-engine sert aux builders buildx, rien de ~/.docker n'est lu.
  printf 'export DOCKER_HOST=tcp://%s:2376\nexport DOCKER_TLS_VERIFY=1\nexport DOCKER_CERT_PATH=%s\nexport DOCKER_CONFIG=%s\n' "$ip" "$mw/certs" "$mw/docker-config" > "$mw/moteur.env"
  # Registre candidat (réseau du dind, données sur l'hôte), relais des ports de recette, builder dédié.
  ( . "$mw/moteur.env"
    docker run -d --name infal105-registry --network host -e REGISTRY_HTTP_ADDR=0.0.0.0:5105 -v "$reg:/var/lib/registry" "$REGISTRY_IMAGE" >/dev/null
    docker pull -q "$NODE_IMAGE" >/dev/null
    local_map=(); for p in "${PORTS[@]}"; do local_map+=("0.0.0.0:$((p+10000))=127.0.0.1:$p"); done
    docker run -d --name infal105-relais --network host -v "$kit/qualification/lib/relais.mjs:/relais.mjs:ro" "$NODE_IMAGE" node /relais.mjs "${local_map[@]}" >/dev/null
    ( unset DOCKER_HOST DOCKER_TLS_VERIFY DOCKER_CERT_PATH; export DOCKER_CONTEXT=rb-engine   # buildx exige un contexte, pas des variables TLS
      docker buildx create --name infal105-rb-builder --driver docker-container --driver-opt "image=$BUILDKIT_IMAGE,network=host" --bootstrap >/dev/null )
    for _ in $(seq 30); do curl -fs http://127.0.0.1:5105/v2/ >/dev/null 2>&1 && break; sleep 1; done
    curl -fs http://127.0.0.1:5105/v2/ >/dev/null ) || die "registre candidat injoignable depuis l'hôte"
  ( . "$mw/moteur.env"; docker info -f '{{.ID}} {{.ServerVersion}} {{.Labels}}' )
  echo "moteur isolé prêt : . $mw/moteur.env"
}
down() {
  unset DOCKER_HOST DOCKER_TLS_VERIFY DOCKER_CERT_PATH DOCKER_CONTEXT DOCKER_CONFIG
  [ -e "$mw/instance" ] || die "aucune instance enregistrée ($mw/instance absent) : rien à détruire"
  local id; id=$(cat "$mw/instance")
  for r in "container:$P" "volume:$VOL"; do
    local t=${r%%:*} n=${r#*:} lab
    case $t in
      container) docker inspect "$n" >/dev/null 2>&1 || continue; lab=$(docker inspect -f '{{index .Config.Labels "infal105.instance"}}' "$n");;
      volume) docker volume inspect "$n" >/dev/null 2>&1 || continue; lab=$(docker volume inspect -f '{{index .Labels "infal105.instance"}}' "$n");;
    esac
    [ "$lab" = "$id" ] || die "$t $n non possédé (instance « $lab » ≠ « $id ») : conservé"
  done
  docker rm -f "$P" >/dev/null 2>&1 || true
  docker volume rm "$VOL" >/dev/null 2>&1 || true
  rm -rf "$mw"
  echo "moteur isolé détruit (registre candidat conservé : $reg)"
}
case "${1:-}" in up) up;; down) down;; *) echo "usage: $0 up|down" >&2; exit 2;; esac
