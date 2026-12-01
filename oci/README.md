# Artefacts OCI du MMO — construction, distribution, vérification

Source unique : [`guildops.lock.json`](../guildops.lock.json). Il fixe le SHA du jeu, les bases Node 22 / PostgreSQL 17 / Caddy 2.10 par **digest d'index** (et le digest `linux/amd64`), les outils de build et les deux révisions applicatives qualifiées. Ne jamais remplacer un digest par un tag pour diffuser.

| Référence | Ce que c'est | Où la lire |
| --- | --- | --- |
| digest d'index | liste multi-plateforme (+ attestation de provenance) ; référence de diffusion | `index_digest` |
| digest de manifeste `linux/amd64` | l'image d'une plateforme ; c'est celle que les piles tirent | `manifest_digest_linux_amd64`, `linux/amd64` |
| digest de config | contenu de la configuration (labels, cmd, calques) | `config_digest` |
| « ID local » (`docker image inspect -f '{{.Id}}'`) | dépend du moteur : digest de **config** (magasin classique overlay2) ou de **manifeste** (magasin containerd, Docker récent / Desktop) | jamais une référence de diffusion |

Plateforme testée : `linux/amd64` uniquement. arm64 (Mac Apple Silicon) non construit ni testé.

## Révisions applicatives (update / rollback)

`a` et `b` sont construites depuis **le même SHA**, avec les **mêmes calques** ; seule la configuration OCI diffère (label `infal105.revision`). Elles servent à observer une mise à jour et un retour arrière de l'orchestrateur (digest de l'image réellement utilisée), **pas** un changement de version applicative : `/healthz` ne renvoie pas de version et aucun endpoint n'a été ajouté.

## Prérequis

Docker Engine + buildx, Node 22, `jq`, `git`. Un moteur de labo dédié. Rien n'est publié hors du poste par ces commandes.

## 1. Registre et builder de labo (formateur ou poste de qualification)

```bash
eval "$(node oci/lock.mjs env --export)"
docker run -d --name infal105-registry -p 127.0.0.1:5105:5000 -v infal105-registry-data:/var/lib/registry "$REGISTRY_IMAGE"
docker buildx create --name infal105-builder --driver docker-container \
  --driver-opt "image=$BUILDKIT_IMAGE,network=host" --bootstrap
```

Le registre n'écoute que sur 127.0.0.1 (HTTP, accepté par Docker pour le loopback). Ce n'est pas un registre de diffusion : les étudiants tirent depuis GHCR (§ 5). Il reste la source de la copie et le registre des recettes formateur hors ligne.

## 2. Construire depuis le SHA épinglé

```bash
git clone https://github.com/sebastien-ribiere/mmo-GuildOps.git work/mmo-GuildOps
git -C work/mmo-GuildOps checkout --detach "$GUILDOPS_COMMIT"
node oci/lock.mjs check-checkout work/mmo-GuildOps        # commit, arbre propre, package-lock
oci/build-mmo.sh --src work/mmo-GuildOps --revision a       # puis --revision b
```

Le script construit à partir de `git archive` du commit (aucun fichier local non suivi dans le contexte), remplace la base `node:22-bookworm-slim` du Dockerfile par sa référence digest (`--build-context`, Dockerfile du jeu inchangé), ajoute les labels OCI (`revision` = SHA source) et une attestation de provenance SLSA, puis pousse dans le registre.

**Reproductibilité : fonctionnelle, pas au bit près.** Deux builds à froid donnent le même arbre `/app` (code + `node_modules`), mais des digests différents : le Dockerfile de la baseline laisse dans l'image le cache npm horodaté (`/root/.npm`) et le cache de compilation Node (`/tmp/node-compile-cache`). Conséquence : on diffuse **l'artefact qualifié par son digest** ; une reconstruction produit un autre artefact, à requalifier. Corriger cela demande une PR applicative et un nouveau SHA (hors lot A).

## 3. Tirer et vérifier (étudiants)

```bash
oci/verify-image.sh a      # tire par digest, vérifie plateforme, labels, ID local, chaîne index -> manifeste -> config,
oci/verify-image.sh b      # calques de base Node et attestation de provenance
```

Dernière ligne `VERDICT PASS|KO|DEGRADE` :

| Verdict | Code | Sens |
| --- | --- | --- |
| `PASS` | 0 | tous les contrôles, registre compris (index, manifeste amd64, config, attestation avec la base Node épinglée) |
| `KO` | 1 | arrêt au premier écart ; **registre injoignable ou provenance absente = KO** |
| `DEGRADE` | 3 | seulement avec `--degrade-local` et registre injoignable : contrôles locaux seuls, **non qualifiant** |

L'attestation de provenance BuildKit relie l'image au digest de sa base et au contexte de build. Elle n'est pas signée et ne prouve pas l'identité de celui qui a construit l'image. Preuves négatives : `qualification/lot-a/logs/07-verify-negatif.log` et `qualification/lot-a/logs/outillage/` (provenance absente, index injoignable, mode dégradé).

`lock.mjs` valide le schéma du verrou et la grammaire de chaque référence avant d'émettre quoi que ce soit (`--export` produit des valeurs entre apostrophes). Dépôt applicatif retenu, par priorité : `--repo` explicite, `approved_registry` s'il est décidé, sinon `lab_registry_repository` (variable `GUILDOPS_IMAGE_SOURCE` = `override`, `approved` ou `lab`). Le contenu reste imposé par le digest du verrou, quel que soit le dépôt.

## 4. Utiliser les images figées sans modifier le jeu

```bash
node ../oci/lock.mjs env > ../images.env           # depuis le checkout du jeu, chemin à adapter
docker compose -p <projet> --env-file .env --env-file ../images.env \
  -f compose.yaml -f <kit>/oci/compose.pinned.yaml up -d --wait
# Repli « hébergeur simulé » :
docker compose -p guildops-hebergeur --env-file hebergeur.env --env-file ../images.env \
  -f deploy/hebergeur-local/compose.yaml -f <kit>/oci/hebergeur.pinned.yaml up -d --wait
```

`GUILDOPS_IMAGE` choisit l'artefact (défaut : révision `a`). Pour l'exercice de **construction** du TP, garder `docker compose build` sur le Dockerfile du jeu : la base y reste un tag ; seul le parcours de **distribution** utilise les digests.

## 5. Diffusion vers le registre approuvé — EXÉCUTÉE le 01/12/2026

Arbitrage du formateur du 01/12/2026 : GHCR public, diffusion par digest des deux artefacts qualifiés, sans reconstruction. Dépôt : **`ghcr.io/sebastien-ribiere/guildops-mmo`** (`application.approved_registry`), visibilité publique pour ce paquet uniquement. Preuves : [`qualification/lot-e/RAPPORT.md`](../qualification/lot-e/RAPPORT.md).

Procédure suivie, à rejouer à l'identique pour une autre cible (compte disposant de `write:packages`, configuration Docker isolée par `DOCKER_CONFIG`) :

```bash
# Source : registre de labo (§ 1). Copie de l'index tel quel, avec l'attestation : le digest ne change pas.
LAB=127.0.0.1:5105/infal105/guildops-mmo
for r in a b; do
  idx=$(jq -r ".application.revisions.$r.index_digest" guildops.lock.json)
  docker buildx imagetools create --tag ghcr.io/sebastien-ribiere/guildops-mmo:infal105-$r "$LAB@$idx"
  oci/verify-image.sh $r --repo ghcr.io/sebastien-ribiere/guildops-mmo     # VERDICT PASS attendu
done
```

Les tags `infal105-a` / `infal105-b` ne sont qu'informatifs : la référence de diffusion reste le **digest** du verrou. Après changement de visibilité (réglages du paquet sur GitHub, aucune API pour un paquet d'utilisateur), le tirage anonyme a été vérifié depuis un moteur Docker isolé, sans identifiants. Depuis, `lock.mjs env` retient GHCR (`GUILDOPS_IMAGE_SOURCE=approved`). `--repo 127.0.0.1:5105/infal105/guildops-mmo` permet de revenir au registre de labo (recettes formateur hors ligne, Swarm en dind). Le registre de labo et ses artefacts sont **conservés** jusqu'à validation de la diffusion par le formateur.

## 6. Nettoyage

```bash
docker buildx rm infal105-builder
docker rm -f infal105-registry && docker volume rm infal105-registry-data   # supprime les artefacts du registre de labo
```
