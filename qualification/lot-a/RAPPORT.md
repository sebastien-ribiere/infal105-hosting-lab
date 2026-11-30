# Lot A — Baseline OCI et qualification du MMO : rapport

**Statut : proposé pour revue humaine (issue #3). Aucune fusion. GO diffusion intégrale : NON** (registre de diffusion non décidé ; Swarm, kind, cloud et poste CESI hors lot A).

| Élément | Valeur |
| --- | --- |
| Contrat | mmo-GuildOps-formateur `docs/infal105-convergence-pedagogique` (PR #20) : docs/22, docs/23 § Lot A |
| SHA source | `5366851565468f589b68f44b72eea4050ace2d04` (tag `tp-socle-qualifie-2026-11-28`, non déplacé ; checkout détaché propre, worktree isolé) |
| package-lock.json | blob `13aa869d62947f7619ecb38fec40401d08fdd35e` (conforme à docs/22) |
| SHA infra (kit) | `c9e37c436c5dd754fecbec65f01648cbe52bb4c2` pour la recette finale et la vérification des artefacts |
| Exécutant / date | Claude Code, 30/11/2026 (UTC 15:00–16:10) |
| Environnement | Ubuntu 24.04.5, Linux 6.8.0 x86_64, Docker Engine 29.9.3 (magasin classique overlay2), Compose v5.7.0, buildx 0.38.1, BuildKit 0.34.2 (builder dédié docker-container), Node 22.22.1, Chrome 157 ; moteur isolé dind 29.10.1 (magasin containerd) pour le tirage à froid |
| Plateformes testées | `linux/amd64` uniquement |

## Artefacts

| Image | Référence figée (digest d'index) | linux/amd64 |
| --- | --- | --- |
| Node | `node:22-bookworm-slim@sha256:be979e5523c76fa4d5ca4ebd3099078f220aa47ec39c48ad5b5df9314debd6eb` | `sha256:d20a7b8b…764851` |
| PostgreSQL | `postgres:17-bookworm@sha256:1eff563f6c868b9b433566e9f3cf6e5c79fbd3b95bf70ec7277d376cdbfc50d7` | `sha256:c7a16500…f62d03` |
| Caddy | `caddy:2.10-alpine@sha256:4c6e91c6ed0e2fa03efd5b44747b625fec79bc9cd06ac5235a779726618e530d` | `sha256:d8c17a86…116b83` |

| Révision MMO | Index (image + provenance) | Manifeste linux/amd64 (tiré par les piles) | Config |
| --- | --- | --- | --- |
| a (nominale) | `sha256:4e6b40de336c87af80c37df67fab4cf6721d6ad8c4d34839664f7d34ae26af6e` | `sha256:da0932d9902936771451af84003aadc1a595473fb4e13e64eaab2810f8e64978` | `sha256:555553d6…381633` |
| b (cible update) | `sha256:e48d2a42aed65fbb1a14082658a7186ba2c8758831d1c8bad1d3fa4bb4df2dd8` | `sha256:cdb24367cccd7488d0d1e58f19cd9a7c9271436f4b64f8ade9d622d9e3840d5b` | `sha256:d3bbcdc5…e8ba460` |

**a et b : même SHA, mêmes calques ; seule la configuration OCI diffère** (label `infal105.revision`). Elles permettent d'observer update/rollback par l'identité de l'image, pas un changement de version applicative (CA-A4). Aucun endpoint de version ajouté ; `/healthz` n'expose rien de tel.

Les ID locaux constatés (`555553d6…` sur moteur classique, `da0932d9…` sur moteur containerd) illustrent la différence ID local / digest de diffusion (CA-A2).

## Résultats par contrôle

Journaux : [`logs/`](logs/) ; recette finale [`logs/recette/results.tsv`](logs/recette/results.tsv).

| # | Contrôle | Critère | Attendu | Observé | Statut | Preuve |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | Checkout SHA, arbre propre, lock | CA-A1 | SHA, 0 modif., blob lock | conforme | PASS | recette/01 |
| 2 | Digests des bases (index + amd64) | CA-A2 | résolus, aucun tag flottant en diffusion | 3 bases + outils figés ; cache local = digest distant | PASS | verrou, 00 |
| 3 | Build depuis `git archive` du SHA, base Node par digest, Dockerfile inchangé | CA-A2 | build OK, base = digest | 24 s à froid ; `resolve …node@sha256:be979e…` | PASS | 01 |
| 4 | Provenance | CA-A3 | label revision = SHA ; matériau Node épinglé | SLSA `pkg:docker/node@…be979e…` ; labels OK ; 5 calques de base identiques | PASS | 06 |
| 5 | Contrôle négatif de vérification | CA-A3 | refus d'un artefact non retenu | `KO ID local … != …`, rc=1 | PASS (négatif détecté) | 07 |
| 6 | Reproductibilité bit à bit (2 builds à froid, cache purgé) | CA-A3 | même digest | **digests différents** (68bf0d6f… vs da0932d9…) | **FAIL** | 04 |
| 6b | Reproductibilité fonctionnelle | — | même arbre applicatif | `/app` identique (1 404 fichiers) ; écarts : cache npm horodaté, log npm, cache de compilation Node | PASS | 04 |
| 7 | Tirage à froid, moteur vierge | CA-A1/A3 | 5 images par digest + démarrage | node 19,5 s, postgres 31,1 s, caddy 7,7 s, app a/b < 1 s ; `readyz ok` | PASS | 08b (08a : 1er essai, erreur d'outillage) |
| 8 | npm ci + tests Node/PostgreSQL | CA-A1 | 0 échec, 0 ignoré | 22/22, skipped 0 | PASS | recette/04 |
| 9 | Pile Compose isolée, images épinglées | CA-A1 | app + db par digest, saines | `infal105-qa`, port 127.0.0.1:18105, saine en 9 s | PASS | recette/06-07 |
| 10 | Smoke Compose | CA-A1 | session, inventaire, rejeu après recréation API et DB | PASS (script du jeu) | PASS | recette/08 |
| 11 | Navigateur 3D + panne/reprise API | CA-A1 | PASS | PASS | PASS | recette/09, captures |
| 12 | Navigateur 2D | CA-A1 | PASS | PASS | PASS | recette/10 |
| 13 | Repli de rendu | CA-A1 | PASS | « renderer 3D, resize et 4 scénarios de bascule 2D » | PASS | recette/11 |
| 14 | Habillage narratif | — | PASS | PASS | PASS | recette/12 |
| 15 | Charge bornée 50 parcours × concurrence 5 | CA-A1 | 250 req, 0 erreur | 250 req, 0 erreur, p50 3,6 ms, p95 7,8 ms, p99 21,5 ms | PASS | recette/13, charge-50x5.* |
| 16 | Métriques et panne DB | CA-A1 | readyz 503 et storage_ready 0 pendant ; 200/1 après | 503 / healthz 200 / jeu 500 / `storage_ready 0`, puis 200 / 200 / 1 | PASS | recette/14 |
| 17 | Sauvegarde + restauration isolée | CA-A1 | diff d'intégrité vide, badge retrouvé, source intacte | dump 13 290 o, empreinte vérifiée, diff vide, `badge-guilde 1`, source 200 | PASS | recette/15 |
| 18 | Contrôle négatif d'intégrité | CA-A1 | altération détectée | diff signale `inventory.rows`, total et checksum | PASS (négatif détecté) | recette/16 |
| 19 | Fallback Caddy épinglé | CA-A1, CA-D5 | 11 contrôles du socle | images par digest, seul 127.0.0.1:18443 publié, HTTP→400, TLS strict→60, CA→200, /metrics 404 public / interne OK, DB sans sortie, rootfs RO + CapDrop ALL + uid node, parcours badge=1, logs JSON | PASS | recette/19 |
| 20 | Navigateur 3D via le frontal HTTPS | CA-A1 | PASS | PASS | PASS | recette/20 |
| 21 | Nettoyage des piles de recette | CA-A1 | aucun conteneur/volume/réseau restant | restore, hébergeur, qa détruites ; autres piles du moteur intactes | PASS | recette/17, 21, 22 |
| 21b | Pilote d'invariant inter-répliques (outillage commun lots B/C) | docs/23 § 1 | invariant, rejeu, concurrence, reprise ; échec si données perdues | Compose + 2ᵉ instance de l'artefact : setup 4/4, verify 7/7 sur 2 processus, 4 × concurrence même clé = badge 1, relecture après recréation app + redémarrage DB PASS ; après perte du volume : 4/4 KO (401) comme attendu | PASS | 09 |
| 22 | Publication registre approuvé | CA-A3 | artefact tirable du registre approuvé | registre non décidé ; jeton sans `write:packages` | **SKIP (bloqué)** | oci/README.md § 5 |
| 23 | Poste CESI, Windows/WSL2, Docker Desktop, proxy, arm64 | CA-A5 | — | non exécuté | **NON TESTÉ** | — |

Faux négatif conservé : le premier passage de la recette (`logs/recette-passage1-faux-negatif-outillage/`) marquait FAIL les tests 22/22 réussis, à cause d'une assertion de l'outillage (format TAP non reconnu). Après correction : passage 2 sur arbre non commité, puis passage final sur `c9e37c4`.

## Divergences et décisions demandées

1. **Reproductibilité bit à bit impossible au SHA retenu** (contrôle 6). La cause est le Dockerfile de la baseline : `npm ci` exécuté en root sans nettoyage de `/root/.npm`, plus le cache de compilation Node dans `/tmp`. Le code livré est identique. Options : (a) accepter et diffuser **par digest** l'artefact qualifié (recommandé pour le cours, déjà en place) ; (b) PR applicative dédiée (`npm cache clean`, cache hors image), nouveau SHA et requalification, à arbitrer après le cours.
2. **Registre de diffusion** : choisir le propriétaire et la visibilité (par exemple GHCR public ou privé), puis accorder `write:packages`. Tant que ce n'est pas fait, les TP de distribution ne peuvent tirer l'artefact qu'à partir d'un registre de labo du formateur ou d'une archive `docker save`. Procédure de copie à digest constant dans `oci/README.md` § 5, non exécutée.
3. **Prérequis étudiants** : la vérification utilise `jq` et `docker buildx imagetools` (inclus dans Docker Desktop et Docker Engine récents). À confirmer sur poste CESI.

## Limites

- Une seule machine Linux, moteur partagé avec d'autres piles (isolement par noms de projet, ports et volumes dédiés). Le moteur isolé du tirage à froid est un dind sur le même hôte.
- Bande passante de l'hôte : les durées de téléchargement ne représentent pas un réseau d'école.
- Charge en boucle fermée sur loopback : 1 000 req/s observées ne disent rien des 200 req/s cibles en production.
- Les durées de dump/restauration (quelques Ko) ne disent rien d'une base réelle.
- Builder et registre de labo laissés actifs pour les lots B et C ; nettoyage dans `oci/README.md` § 6.
