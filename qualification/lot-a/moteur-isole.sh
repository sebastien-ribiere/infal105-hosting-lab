#!/usr/bin/env bash
# Moteur Docker ISOLÉ pour rejouer les recettes du lot A sans toucher au moteur partagé de l'hôte.
#
#   qualification/lot-a/moteur-isole.sh up   CHECKOUT_DU_JEU   -> crée le moteur, écrit work/moteur/moteur.env
#   qualification/lot-a/moteur-isole.sh down                   -> détruit le moteur et ses données
#   . qualification/lot-a/work/moteur/moteur.env               -> le client docker cible le moteur isolé
#
# Ressources de l'hôte (préfixe exclusif infal105-qa-moteur, refus si l'une existe déjà) :
#   infal105-qa-moteur        dind (image du verrou, par digest), dockerd étiqueté infal105.moteur=isole
#   infal105-qa-moteur-data   son /var/lib/docker
#   infal105-qa-moteur-net    réseau dédié ; le registre de labo infal105-registry y est rattaché
#                             le temps du run (détaché par « down »)
# Ports de recette : publiés par l'hôte sur 127.0.0.1 uniquement (port+10000 côté dind), relayés dans le dind vers son
# propre loopback (où les piles de recette publient). Le registre de labo est relayé dans le dind
# sur 127.0.0.1:5105 : les références du verrou sont tirées telles quelles, par digest.
# Le kit et le jeu sont montés en lecture seule aux mêmes chemins (montages des piles), le dossier
# de travail en écriture.
set -euo pipefail
kit=$(cd "$(dirname "$0")/../.." && pwd)
. "$kit/qualification/lib/qa-lib.sh"
# INFAL105_MOTEUR (défaut infal105-qa-moteur) : nom de l'instance, préfixe de ses ressources.
P=${INFAL105_MOTEUR:-infal105-qa-moteur}
[[ "$P" =~ ^infal105-qa-m[a-z0-9-]{1,20}$ ]] || qa_die "INFAL105_MOTEUR invalide"
VOL=$P-data; NET=$P-net; REG=infal105-registry
PORTS=(15433 18105 18106 18107 18130 18443)
mw="$kit/qualification/lot-a/work/${P#infal105-qa-}"   # défaut : work/moteur
# Propriété : chaque ressource créée porte infal105.instance=<identifiant aléatoire> (fichier
# $mw/instance). « down » ne détruit RIEN tant que toutes les ressources présentes ne portent pas cet
# identifiant : un homonyme non possédé (volume, réseau, conteneur) est refusé et conservé.
DIND_IMAGE=$(jq -er '.build_tooling.dind | "\(.tag)@\(.index_digest)"' "$kit/guildops.lock.json")
NODE_IMAGE=$(jq -er '.base_images.node | "\(.tag)@\(.index_digest)"' "$kit/guildops.lock.json")

up() {
  local game; game=$(cd "${1:?usage: moteur-isole.sh up CHECKOUT_DU_JEU}" && pwd)
  unset DOCKER_HOST DOCKER_TLS_VERIFY DOCKER_CERT_PATH DOCKER_CONTEXT
  qa_assert_absent "$P"
  for p in "${PORTS[@]}"; do ! ss -ltnH "sport = :$p" | grep -q . || qa_die "port hôte $p occupé"; done
  docker inspect -f '{{.State.Running}}' $REG 2>/dev/null | grep -qx true || qa_die "registre de labo $REG arrêté"
  [ ! -e "$mw/instance" ] || qa_die "$mw/instance présent : instance précédente non détruite"
  mkdir -p "$kit/qualification/lot-a/work" "$mw"; chmod 700 "$kit/qualification/lot-a/work" "$mw"
  local id; id=$(openssl rand -hex 8); echo "$id" > "$mw/instance"
  local L=(--label infal105.role=moteur-isole --label "infal105.instance=$id")
  docker volume create "${L[@]}" $VOL >/dev/null
  docker network create "${L[@]}" $NET >/dev/null
  docker network connect $NET $REG
  local pub=(); for p in "${PORTS[@]}"; do pub+=(-p "127.0.0.1:$p:$((p+10000))"); done
  docker run -d --privileged --name $P --hostname $P --network $NET "${L[@]}" \
    "${pub[@]}" -v $VOL:/var/lib/docker \
    -v "$kit:$kit:ro" -v "$kit/qualification/lot-a/work:$kit/qualification/lot-a/work" -v "$game:$game:ro" \
    "$DIND_IMAGE" --label infal105.moteur=isole >/dev/null
  for _ in $(seq 60); do docker exec $P docker info >/dev/null 2>&1 && break; sleep 1; done
  docker exec $P docker info >/dev/null || qa_die "dockerd du moteur isolé indisponible"
  rm -rf "$mw/certs"; mkdir -p "$mw/certs"; docker cp $P:/certs/client/. "$mw/certs/" >/dev/null; chmod 600 "$mw/certs/key.pem"
  local ip regip; ip=$(docker inspect -f "{{(index .NetworkSettings.Networks \"$NET\").IPAddress}}" $P)
  regip=$(docker inspect -f "{{(index .NetworkSettings.Networks \"$NET\").IPAddress}}" $REG)
  printf 'export DOCKER_HOST=tcp://%s:2376\nexport DOCKER_TLS_VERIFY=1\nexport DOCKER_CERT_PATH=%s\n' "$ip" "$mw/certs" > "$mw/moteur.env"
  # Relais dans le dind (réseau hôte du dind) : ports de recette + registre de labo.
  local map=(); for p in "${PORTS[@]}"; do map+=("0.0.0.0:$((p+10000))=127.0.0.1:$p"); done; map+=("127.0.0.1:5105=$regip:5000")
  # shellcheck disable=SC1091
  ( . "$mw/moteur.env"
    docker run -d --name infal105-relais --network host --restart unless-stopped \
      -v "$kit/qualification/lib/relais.mjs:/relais.mjs:ro" "$NODE_IMAGE" node /relais.mjs "${map[@]}" >/dev/null
    for _ in $(seq 20); do docker logs infal105-relais 2>&1 | grep -q '127.0.0.1:5105' && exit 0; sleep 1; done; exit 1
  ) || qa_die "relais du moteur isolé indisponible"
  ( . "$mw/moteur.env"
    docker version --format 'moteur isolé : dockerd {{.Server.Version}} {{.Server.Os}}/{{.Server.Arch}} (client {{.Client.Version}})'
    docker info --format 'id={{.ID}} nom={{.Name}} stockage={{.Driver}} labels={{json .Labels}}' )
  echo "ports publiés par l'hôte : $(docker port $P | tr '\n' ' ')"
  docker port $P | grep -v '^[0-9]*/tcp -> 127\.0\.0\.1:' && qa_die "publication hors loopback" || true
  qa_ok "moteur isolé prêt : . $mw/moteur.env"
}

down() {
  unset DOCKER_HOST DOCKER_TLS_VERIFY DOCKER_CERT_PATH DOCKER_CONTEXT
  local inv id t name _p lab bad=0
  inv=$(qa_resources "$P") || qa_die "inventaire des ressources « $P » impossible : aucune destruction"
  if [ -z "$inv" ]; then rm -rf "$mw"; qa_ok "aucune ressource « $P » : rien à détruire"; return 0; fi
  id=$(cat "$mw/instance" 2>/dev/null) || qa_die "identifiant d'instance absent ($mw/instance) : propriété non établie, AUCUNE destruction ; présentes : $(tr '\n' ';' <<<"$inv")"
  # 1. Vérifier la propriété de TOUT ce qui est présent avant de détruire quoi que ce soit.
  while IFS=$'\t' read -r t name _p; do
    case "$t" in conteneur) lab=$(docker inspect -f '{{index .Config.Labels "infal105.instance"}}' "$name");;
      volume) lab=$(docker volume inspect -f '{{index .Labels "infal105.instance"}}' "$name");;
      reseau) lab=$(docker network inspect -f '{{index .Labels "infal105.instance"}}' "$name");; esac || qa_die "inspection de $t $name impossible"
    [ "$lab" = "$id" ] || { echo "non possédé par l'instance $id : $t $name (instance « $lab »)" >&2; bad=1; }
  done <<<"$inv"
  [ $bad = 0 ] || qa_die "ressources homonymes non possédées : AUCUNE destruction"
  # 2. Détruire exactement ces ressources, puis vérifier l'absence.
  if docker network inspect $NET -f '{{range .Containers}}{{.Name}} {{end}}' 2>/dev/null | grep -qw $REG; then
    docker network disconnect $NET $REG || qa_die "détachement du registre impossible"
  fi
  destroy() {
    local t name _p
    while IFS=$'\t' read -r t name _p; do [ "$t" = conteneur ] && { docker rm -f "$name" >/dev/null || return 1; }; done <<<"$inv"
    while IFS=$'\t' read -r t name _p; do [ "$t" = volume ] && { docker volume rm "$name" >/dev/null || return 1; }; done <<<"$inv"
    while IFS=$'\t' read -r t name _p; do [ "$t" = reseau ] && { docker network rm "$name" >/dev/null || return 1; }; done <<<"$inv"
    return 0
  }
  qa_destroy "$P" destroy
  rm -rf "$mw"
}

case "${1:-}" in up) shift; up "$@";; down) down;; *) echo "usage: $0 up CHECKOUT_DU_JEU | down" >&2; exit 2;; esac
