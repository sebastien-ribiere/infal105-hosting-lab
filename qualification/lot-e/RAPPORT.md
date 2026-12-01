# Lot E — diffusion des artefacts qualifiés sur GHCR public

Exécuté le 01/12/2026 sur `feat/lot-e-diffusion-ghcr`, à partir de `origin/main` `cfda7c8` (PR #2 fusionnée). Il applique l'arbitrage formateur du 01/12 : GHCR public, diffusion **par digest** des deux artefacts qualifiés du lot A, **sans reconstruction**.

Dépôt de diffusion : **`ghcr.io/sebastien-ribiere/guildops-mmo`**, public. Les tags `infal105-a` et `infal105-b` sont seulement informatifs : la référence de diffusion reste le digest du verrou.

## 1. Artefacts diffusés

| Révision | Index (référence de diffusion) | Manifeste `linux/amd64` | Config | Attestation de provenance |
| --- | --- | --- | --- | --- |
| a | `sha256:4e6b40de…af6e` | `sha256:da0932d9…4978` | `sha256:555553d6…1633` | `sha256:3584a266…630b` |
| b | `sha256:e48d2a42…2dd8` | `sha256:cdb24367…0d5b` | `sha256:d3bbcdc5…a460` | `sha256:3aa50fb3…4fc3` |

Les valeurs complètes figurent dans [`guildops.lock.json`](../../guildops.lock.json), qui n'a **changé aucun digest**. Seuls `approved_registry`, `oci_status` et `registry_status` évoluent.

## 2. Déroulé et preuves

| # | Étape | Résultat | Preuve |
| --- | --- | --- | --- |
| 0 | Essai préalable sur un registre jetable (`127.0.0.1:5106`, supprimé depuis) : `imagetools create` conserve le digest d'index | conforme | consigné par la session de passation |
| 1 | Copie `docker buildx imagetools create` depuis le registre de labo `127.0.0.1:5105`, index a puis b (attestation comprise) | rc=0 | [`logs/01-copie-ghcr.log`](logs/01-copie-ghcr.log) |
| 2 | Identité GHCR / verrou : index et manifeste octet pour octet ; tag → index du labo | IDENTIQUE ×4 | [`logs/02-identite-ghcr.log`](logs/02-identite-ghcr.log) |
| 3 | `oci/verify-image.sh a|b --repo ghcr.io/…` (authentifié, magasin classique) | VERDICT PASS ×2 | [`logs/03-verify-ghcr-a.log`](logs/03-verify-ghcr-a.log), [`-b`](logs/03-verify-ghcr-b.log) |
| 4 | Preuve négative : paquet encore privé, aucun jeton anonyme délivré | refus attendu ×4 | [`logs/04-anonyme-avant-visibilite.log`](logs/04-anonyme-avant-visibilite.log) |
| — | **Action humaine** : passage du paquet en public (réglages GitHub ; aucune API pour un paquet d'utilisateur) | `visibility: public` | API `user/packages/container/guildops-mmo` |
| 5 | Moteur Docker isolé neuf (`moteur-isole.sh`, dind par digest, nom `infal105-qa-m-lot-e`) | prêt | [`logs/05-moteur-isole-up.log`](logs/05-moteur-isole-up.log) |
| 6 | **Tirage anonyme** depuis ce moteur vierge (0 image MMO avant), client sans identifiants (`DOCKER_CONFIG` vide), verrou résolu en `GUILDOPS_IMAGE_SOURCE=approved` → `verify-image.sh a` et `b` (magasin containerd) | **VERDICT PASS ×2** | [`logs/06-tirage-anonyme-moteur-isole.log`](logs/06-tirage-anonyme-moteur-isole.log) |
| 7 | **Rejeu des commandes du cahier** (TP00, TP01, préparation Swarm), mode `qualified`, même moteur, client anonyme | **8/8 rc=0** | [`logs/etudiant/`](logs/etudiant/resultats.txt) |
| 8 | Destruction du moteur isolé | aucune ressource restante | [`logs/08-moteur-isole-down.log`](logs/08-moteur-isole-down.log) |
| 9 | **Recette kind** (`deploy/kind/recette.sh`, adaptée : pas de miroir, tirage GHCR) | **24 PASS, 1 SKIP documenté, rc=0** | [`logs/kind/`](logs/kind/results.tsv) |
| 10 | **Recette fallback Caddy** (`deploy/fallback/recette.sh`, images via le verrou → GHCR) | **12/12 PASS, rc=0** (image `ghcr.io/…@sha256:da0932d9…` = verrou) | [`logs/fallback/`](logs/fallback/results.tsv) |

### Rejeu du cahier (étape 7)

[`recette-etudiant.sh`](recette-etudiant.sh) reprend les blocs de [`docs/TP_SOCLE.md`](../../docs/TP_SOCLE.md) (convention de lancement, TP00 « références et vérification », TP01 §2 et §3) et la préparation de [`deploy/swarm/README.md`](../../deploy/swarm/README.md), puis les exécute sous `bash -x`.

| Étape | Contrôle |
| --- | --- |
| 01 | `lock.mjs env` → `GUILDOPS_IMAGE_SOURCE=approved`, `verify-image.sh a` PASS |
| 02 | `.env` créé en 0600, `tp config`, `tp up -d --no-build --wait`, `/healthz` et `/readyz` |
| 03 | image déclarée = `ghcr.io/…@sha256:da0932d9…` = verrou ; identité locale = ce digest ; `readyz` → `storage: postgresql` |
| 04 | parcours de jeu par l'API : créer, accepter « Bienvenue à la guilde », parler au maître, badge = 1 |
| 05 | `--force-recreate --no-deps app` : nouveau conteneur, badge conservé |
| 06 | `tp down` puis `tp up` : nouveaux conteneurs, badge conservé (volume nommé) |
| 07 | Swarm, préparation : `docker pull` Postgres, a et b par digest depuis GHCR |
| 99 | nettoyage du projet (`down -v` : moteur jetable) et du `.env` |

Les journaux ne contiennent ni mot de passe ni jeton : contrôle par motif avant conservation.

### Passages non retenus, conservés

- [`logs/kind-passage1-arbre-non-commite/`](logs/kind-passage1-arbre-non-commite/) : préflight refusé par le garde-fou `qa_kit_clean`, car les scripts n'étaient pas encore commités et la preuve n'aurait donc pas été rattachable à un SHA. C'est le comportement attendu. Les autres contrôles du préflight, tirage anonyme compris, étaient OK.
- [`logs/kind-passage2-playwright-absent/`](logs/kind-passage2-playwright-absent/) : 22 PASS, 1 SKIP, 2 FAIL (contrôles navigateur 3D et 2D). La cause est `ERR_MODULE_NOT_FOUND: playwright-core` : le checkout neuf du TP00 n'avait pas ses dépendances de test. Les lots A et C avaient fait tourner `npm ci --ignore-scripts` sur leur checkout. Correction : même commande ([`logs/10-npm-ci-outillage-e2e.log`](logs/10-npm-ci-outillage-e2e.log)). Le checkout est resté propre et au SHA épinglé. L'artefact n'était pas en cause.

## 3. Adaptations au registre public

| Fichier | Changement |
| --- | --- |
| `guildops.lock.json` | `approved_registry` = GHCR ; `oci_status` = `qualified_distributed_by_digest` ; `registry_status` daté. `lab_registry_repository` est conservé. |
| `deploy/kind/manifests/30-app.yaml`, `outils/*.yaml` | référence `ghcr.io/…@sha256:da0932d9…` (digest inchangé) |
| `deploy/kind/kind-config.yaml`, `README.md` | plus de miroir containerd ni de rattachement du registre de labo au réseau `kind` |
| `deploy/kind/recette.sh` | préflight : source `approved` et tirage anonyme ; contrôle « tiré de ghcr.io sans hosts.toml » ; suppression des étapes miroir |
| `qualification/lib/qa-lib.sh` | `qa_anon_manifest` : lecture d'un manifeste sans identifiants (GET, GHCR répond 405 à HEAD), fail-closed |
| `oci/README.md` §5, `docs/TP_SOCLE.md`, `docs/DEMARRAGE_MMO.md`, `TP_ETUDIANTS.md`, `README.md`, `cloud/COMPARATIF_OFFRES.csv`, `VALIDATION_ET_LIMITES.md` | registre de diffusion GHCR, accès HTTPS sortant vers `ghcr.io` requis en mode `qualified` |

Inchangés : le jeu, les digests, les fichiers Compose épinglés (`oci/*.pinned.yaml` lisent le verrou) et les guides Swarm et fallback, qui lisent déjà le verrou par `lock.mjs env` et tirent donc automatiquement depuis GHCR. Les recettes Swarm (lot B) et de qualification du lot A gardent leur `--repo` explicite ou leur relais vers le registre de labo.

## 4. Limites

- **Environnement** : une machine Linux `linux/amd64`, Docker Engine 29. Les étapes 5 à 8 ont tourné sur un moteur dind dédié et vierge. Kind et le fallback ont tourné sur le moteur partagé, avec des ressources préfixées dont l'absence est prouvée avant et après (fallback : dérogation `INFAL105_MOTEUR_PARTAGE=accepte`, comme au lot D). **Ce n'est pas un poste CESI** : ni Windows/WSL2, ni Docker Desktop, ni proxy ou filtrage campus. L'accès à `ghcr.io` depuis le réseau CESI reste à vérifier.
- **Rejeu partiel du cahier** : TP00, TP01 et la préparation Swarm ont été rejoués par commandes. Le parcours navigateur a été rejoué par l'API, et par Chrome headless dans la recette kind. TP02, TP03 complet, TP07 et TP08 n'ont pas été rejoués dans le lot E : ils ne dépendent du registre que par le verrou, déjà couvert. Port 18105 au lieu de 8080, attribué par le moteur isolé.
- **kubectl v1.36** contre Kubernetes 1.27 : hors politique ±1. Écart déjà accepté par le formateur au lot C et reconduit à l'identique.
- **Provenance** : attestation BuildKit non signée. Elle relie l'image à sa base et à son contexte, mais ne prouve pas l'identité de celui qui l'a construite.
- **Disponibilité de GHCR** : service tiers. Les limites de débit anonymes et la pérennité du paquet sont hors de notre contrôle. Le registre de labo `127.0.0.1:5105` est conservé comme source de la copie et pour les recettes formateur hors ligne.
- **Recettes de qualification hors ligne** : les scripts des lots A et D appellent `lock.mjs env` sans `--repo` et tirent donc désormais depuis GHCR. Sur un moteur sans accès sortant, il faut passer `--repo 127.0.0.1:5105/infal105/guildops-mmo` (contenu identique, imposé par le digest).
- **Diffusion étudiante non validée** : les gates « registre accessible sur les postes », « Windows/WSL2, proxy, durée réelle » et « rejeu de bout en bout, exports PDF/DOCX » de [`VALIDATION_ET_LIMITES.md`](../../VALIDATION_ET_LIMITES.md) restent ouverts.

## 5. Ressources laissées en place

- Le paquet GHCR public `ghcr.io/sebastien-ribiere/guildops-mmo` (6 versions : 2 index, 2 manifestes, 2 attestations).
- Le registre de labo `infal105-registry` et le builder `infal105-builder`, inchangés.
- Aucun cluster kind, moteur isolé ou projet Compose de recette restant. Les identifiants GHCR étaient dans des configurations Docker isolées, supprimées après déconnexion.
