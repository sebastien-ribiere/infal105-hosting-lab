# Lot A — Baseline OCI et qualification du MMO : rapport

**Statut : proposé pour revue humaine (issue #3), outillage corrigé après la revue REQUEST CHANGES du 30/11/2026 (voir § Requalification). Aucune fusion. GO diffusion intégrale : NON** (registre de diffusion non décidé ; Swarm, kind, cloud et poste CESI hors lot A).

| Élément | Valeur |
| --- | --- |
| Contrat | mmo-GuildOps-formateur `docs/infal105-convergence-pedagogique` (PR #20) : docs/22, docs/23 § Lot A |
| SHA source | `5366851565468f589b68f44b72eea4050ace2d04` (tag `tp-socle-qualifie-2026-11-28`, non déplacé ; checkout détaché propre, worktree isolé) |
| package-lock.json | blob `13aa869d62947f7619ecb38fec40401d08fdd35e` (conforme à docs/22) |
| SHA infra (kit) | `c9e37c436c5dd754fecbec65f01648cbe52bb4c2` pour la recette finale et la vérification des artefacts |
| Exécutant / date | Claude Code, 30/11/2026 (UTC 15:00–16:10) |
| Environnement | Ubuntu 24.04.5, Linux 6.8.0 x86_64, Docker Engine 29.9.3 (magasin classique overlay2), Compose v5.7.0, buildx 0.38.1, BuildKit 0.34.2 (builder dédié docker-container), Node 22.22.1, Chrome 157 ; moteur isolé dind 29.10.1 (magasin containerd) pour le tirage à froid |
| Plateformes testées | `linux/amd64` uniquement |

## Requalification après revue (PR #5)

La revue du HEAD `d8f5379` a relevé des faux positifs possibles dans l'outillage. Les preuves fonctionnelles historiques restent valables, mais elles ne certifient pas le dispositif corrigé. L'outillage est désormais **fail-closed** : un verdict qui ne peut pas être établi est un échec, jamais un PASS.

### Corrections

| Revue | Défaut | Correction | Fichier |
| --- | --- | --- | --- |
| P1 recette L50/84 | préflight sans propagation d'erreur ; `GUILDOPS_IMAGE` arbitraire accepté | Préflight bloquant : outils, scripts du kit = HEAD (empreintes journalisées), moteur isolé, SHA/arbre/lock, `lock.mjs check-ref` (référence applicative du verrou uniquement), ports, ressources. En cas d'échec, arrêt **sans rien créer ni détruire**. | `recette.sh` |
| P1 recette L54 | seuls les conteneurs étiquetés étaient contrôlés ; `down -v` pouvait détruire un volume préexistant | Identifiant de run (`infal105-qa-<run>…`). Absence vérifiée par **nom et** projet Compose pour les conteneurs, volumes et réseaux. Le nettoyage d'urgence ne vise que les ressources du run, et seulement après un préflight réussi. | `recette.sh`, `qa-lib.sh` |
| P1 recette L136/142 | `diff && echo` exempté d'errexit ; diff rc=2 lu comme altération ; badge non asserté | Relevé avec `ON_ERROR_STOP` et rubriques obligatoires. `diff` doit valoir rc=0 en nominal et rc=1 en négatif, et rc≥2 est toujours un échec. Mutation vérifiée (`DELETE 1`). Identité et inventaire restaurés comparés à la source, avec `badge-guilde` = 1 des deux côtés. | `qa-lib.sh` |
| P1 recette L189 | `grep \|\| true` en fin de nettoyage | `qa_destroy` exige à la fois le code de retour de la commande et l'absence de restes. Une erreur de `docker ls` est un échec. `storage_ready` est asserté à 0 pendant la panne. Préconditions de charge contrôlées (seed, inventaire 200). | `qa-lib.sh`, `recette.sh` |
| P1 pilote L16 | `t()` renvoyait 0 ; négatif accepté pour toute cause | `t()` renvoie le code réel. Répétitions vérifiées une par une. Identités (conteneur, IP) journalisées et distinctes. Le négatif exige rc=1 avec 401 sur le profil et l'inventaire, sans erreur réseau, précédé d'un contrôle positif `readyz` 200. Préflight et nettoyage limités au run. | `qualif-pilote-invariant.sh` |
| P1 verify-image L56/L38 | provenance absente → SKIP puis PASS ; config vide acceptée | Provenance **obligatoire** : attestation rattachée au manifeste amd64, matériau `pkg:docker/node` au digest épinglé. Chaîne index → manifeste amd64 → config conforme au verrou, plateforme linux/amd64, config vide refusée. `--degrade-local` donne `VERDICT DEGRADE` (rc=3), jamais PASS. L'en-tête précise que l'attestation BuildKit n'est pas une signature. | `verify-image.sh` |
| P2 invariant L30 | deux `--target` identiques satisfaisaient `concurrent` ; statuts badge non vérifiés ; état écrasable ; redirections suivies | Noms, URL et couples adresse:port résolue + port distincts, sinon code 2 **avant tout appel**. URL limitée à une origine http(s). Redirections non suivies (une réponse 3xx compte comme échec). Statut 200 exigé sur chaque lecture. Fichier d'état neuf en création exclusive (`wx`, 0600). | `invariant.mjs` |
| P2 lock L35 | valeurs brutes évaluées par `eval` | Schéma et grammaires (référence OCI, digest, SHA) validés avant toute sortie. `--export` entre apostrophes. `verify-image.sh` lit le verrou sans `eval`. Priorité de dépôt : `--repo`, puis `approved_registry`, puis le registre de labo (`GUILDOPS_IMAGE_SOURCE`). | `lock.mjs` |

Moteur isolé : `moteur-isole.sh` crée un dind par digest du verrou. Son dockerd porte le label `infal105.moteur=isole`, exigé par la recette et le pilote (dérogation explicite et journalisée : `INFAL105_MOTEUR_PARTAGE=accepte`). Les ports sont publiés sur 127.0.0.1 uniquement et relayés vers le loopback du dind. Le registre de labo est relayé sous son adresse du verrou, donc les références sont tirées telles quelles, par digest.

### Tests négatifs de l'outillage — `logs/requalification-9ba05ec/outillage/`

Exécutés par `tests/outillage.sh` au SHA `9ba05ec` sur moteur isolé. Chaque défaut injecté doit échouer **avec le motif attendu** et sans aucun PASS dans la sortie. Un contrôle positif préalable prouve que l'échec ne vient pas de l'outillage.

| # | Défaut injecté | Constaté | Statut |
| --- | --- | --- | --- |
| 1 | Checkout au parent du SHA épinglé | `KO commit`, préflight FAIL, aucune autre étape, 0 ressource | CONFORME |
| 1b | `GUILDOPS_IMAGE` hors verrou | `hors verrou`, arrêt au préflight | CONFORME |
| 2 | Volume `…_guildops-data` préexistant (avec un témoin), réseau orphelin étiqueté au projet | refus au préflight, volume et réseau étrangers **conservés** | CONFORME |
| 3 | Différence d'intégrité (badge +1) ; contrôle négatif sans altération | `différence d'intégrité` ; `altération NON détectée` ; état initial rétabli et revérifié | CONFORME |
| 4 | SQL en erreur, base absente, relevé incomplet, relevé manquant, diff rc=2 | `ERREUR d'exécution`, `rubrique absente`, `comparaison impossible`, `diff en erreur (rc=2)`, **jamais** « altération détectée » | CONFORME |
| 5 | Badge restauré = 2 ; identité modifiée avec badge correct ; jeton refusé (401) | les trois sont en échec | CONFORME |
| 6 | Volume retenu par un conteneur étranger ; commande de destruction en échec ; docker injoignable pendant le contrôle | restes listés ; `commande en échec` ; `docker ps en échec` | CONFORME |
| 7 | Index sans attestation (même manifeste, dépôt de test `infal105/test-sans-provenance`) ; index injoignable ; `--degrade-local` | `provenance absente` ; `injoignable` ; `VERDICT DEGRADE` rc=3 | CONFORME |
| 8 | Deux cibles identiques (même URL ; `localhost` et `127.0.0.1` ; même nom) ; URL avec chemin ; `file:` ; fichier d'état existant ; cible qui redirige (302) | code 2 avant tout appel ; 302 compté en échec, jeton non transmis à la cible de redirection | CONFORME |

Le premier essai de la suite (`logs/requalification-3e25de5/outillage-essai1-prefight-refuse/`) a révélé un défaut **dans la suite elle-même**. Son préflight a refusé l'arbre à juste titre (exclusion des journaux mal écrite), mais la ligne finale annonçait « tous les défauts détectés (0 cas) ». Corrigé en `9ba05ec` : le verdict positif exige une suite complète et sans écart.

### Recette et pilote rejoués — `logs/requalification-3e25de5/`

Exécutés au SHA `3e25de5` (arbre des scripts propre, empreintes dans `recette/01-preflight.log`) sur un moteur isolé recréé à vide (dind 29.10.1, magasin containerd, client 29.9.3) :

- **Recette : 25/25 PASS** (run `983478d9`). Elle comprend la vérification complète de l'artefact a (provenance comprise), 22/22 tests sans test ignoré, les E2E 3D, 2D, repli et héritage, la charge 250 requêtes sans erreur, la panne de base (503 / `storage_ready` 0, puis 200 / 1), la restauration (diff vide, identité et `badge-guilde` 1 identiques), le contrôle négatif (`DELETE 1`, diff rc=1), le frontal Caddy (11 contrôles) et la destruction vérifiée de chaque pile.
- **Pilote d'invariant : PASS** (run `c45a3c42`). Il couvre deux conteneurs d'identités distinctes, les étapes setup, verify et concurrent, 3 répétitions inversées vérifiées, le refus des cibles identiques, la relecture après recréation de l'app et redémarrage de la base, et la perte du volume (401 sur le profil et l'inventaire, rc=1).

`9ba05ec` ne modifie que `tests/outillage.sh` : les scripts exécutés par la recette et le pilote sont identiques entre `3e25de5` et `9ba05ec`.

### Seconde revue (HEAD `b932bdf`) — défauts résiduels corrigés en `c9df633`

| Commentaire | Correction |
| --- | --- |
| Préflight du pilote : `(set -e; …) \|\| …` neutralisait errexit, donc un checkout non conforme pouvait être masqué | Chaque contrôle propage explicitement son code (`… \|\| refuse`). La révision a est imposée et vérifiée sur le service démarré. Un `GUILDOPS_IMAGE` hérité est refusé. |
| Nettoyage d'urgence : une erreur docker était lue comme « aucune ressource » ; `down` générique sans `-f`/env/cwd | `qa_emergency_cleanup` : un inventaire impossible est un échec. La propriété doit être établie (projet Compose du run ou label `infal105.run`), sinon **aucune** destruction. Le nettoyage reprend les commandes exactes du run (`qa`/`rs`/`hb`, tableau `P`), puis vérifie le retour et l'absence. Même chose dans le pilote. |
| `outillage.sh` détruisait sans préflight ; `moteur-isole.sh down` se fiait au nom | Préflight (kit, moteur, absence de tous les préfixes et noms) **avant** le piège. Les ressources de test sont enregistrées et étiquetées `infal105.tout`. Le nettoyage, vérifié, conditionne le verdict. Le moteur isolé porte un identifiant d'instance, et `down` refuse tout homonyme non possédé. |
| Négatifs Caddy : `! hb exec …` acceptait toute erreur de `docker exec` ; images comptées par `@sha256` | `qa_no_egress` et `qa_readonly_fs` exigent d'abord une exécution prouvée (`exec-ok`), puis un code ou motif rapporté par le conteneur (`rc=1/124`, `Read-only file system`). Une erreur de `docker exec` est une **erreur d'outillage**. Les références exactes des trois images sont comparées au verrou. |

Tests ciblés `tests/garde-fous.sh`. Journaux : `logs/requalification-c9df633/garde-fous/`, **8/8 CONFORME**, nettoyage vérifié.

| # | Défaut injecté | Constaté |
| --- | --- | --- |
| G1 | Pilote sur le parent du SHA épinglé | `KO commit`, refus, 0 ressource |
| G2 | Pilote avec `GUILDOPS_IMAGE` hérité (révision b, puis référence hors verrou) | refus, 0 ressource |
| G3 | Recette, pilote et suite d'outillage sur le moteur **non isolé** de l'hôte | refus ; instantané du moteur refusé identique avant et après (aucune mutation) |
| G4 | Suite d'outillage avec un volume homonyme préexistant (identifiant imposé) | refus au préflight, volume et contenu conservés |
| G5 | Nettoyage d'urgence : moteur injoignable ; volume au nom du run non possédé ; commande de destruction en échec ; contrôle positif | `IMPOSSIBLE` ; `AUCUNE destruction` (volume conservé) ; échec signalé ; nettoyage vérifié |
| G6 | Recette interrompue (SIGTERM) après le démarrage de la pile QA | nettoyage d'urgence vérifié avec les commandes du run, verdict FAIL, 0 ressource |
| G7 | Sondes d'isolation : conteneur absent, moteur injoignable, commande en échec, bash absent ; sortie réseau réelle ; rootfs inscriptible ; contrôles positifs (`--network none`, `--read-only`) | `erreur d'outillage` (×5) ; `sortie réseau POSSIBLE` ; `INSCRIPTIBLE` ; positifs OK |
| G8 | `moteur-isole.sh down` face à un volume homonyme (sans identifiant, puis avec une autre instance) | `propriété non établie` / `AUCUNE destruction`, volume conservé |

Contrôles affectés rejoués au SHA `c9df633`, sur un moteur isolé recréé à vide (son `down` a exercé le contrôle d'instance) : suite d'outillage **11/11**, pilote **PASS** (image app contrôlée), recette **25/25 PASS**. Les contrôles du frontal portent maintenant sur les trois images exactes, la sonde de sortie (`rc=1`) et `/app` en lecture seule. Aucune construction OCI relancée : seuls des tirages par digest.

`mergeable=false` signalé à la lecture : **non reproduit**. GitHub indique `MERGEABLE` / `CLEAN`. `git merge-tree` entre la base `feat/convergence-mmo-guildops` (10 commits de la PR #4 absents de la branche, sans recouvrement) et la branche se fait sans conflit. La branche n'est pas protégée et aucun contrôle requis n'existe. Cause la plus probable : recalcul asynchrone de la mergeabilité après la poussée de `b932bdf` (poussé à 22:30, revue à 22:33). À revérifier juste avant toute fusion humaine.

### Conséquences pour les lots B, C et D (à reporter lors de leur rebasage)

Fusion à blanc de cette branche dans chaque lot (`git merge-tree`) :

| Lot | Fusion | Effet des corrections | Action requise dans le lot |
| --- | --- | --- | --- |
| B (Swarm, PR #11) | sans conflit | `--repo infal105-registry:5000/…` accepté. `verify` sur 3 IP de tâches et paires `concurrent` compatibles (adresses distinctes). | `qualification/lot-b/work` n'est pas vidé entre deux runs. `/work/inv-state.json` d'un run précédent fait désormais **refuser** `setup` (code 2) : supprimer l'état au début du run ou utiliser un dossier par run. |
| C (kind, PR #10) | **conflit** `oci/lock.mjs` | `/work` est un emptyDir du Pod d'outils, donc les états `inv.json` et `jetable.json` sont neufs. Cibles = IP de Pods distinctes. | Réintroduire `KIND_NODE_IMAGE` dans la nouvelle structure (le verrou valide déjà `build_tooling.kind_node`). Le négatif « perte du volume » (`recette.sh` l. 472, `if inv verify …; then KO else OK`) accepte **n'importe quel** échec, y compris un code 2 d'outillage : c'est le défaut corrigé ici dans le pilote A. Exiger rc=1 et 401. |
| D (fallback, PR #9) | sans conflit | `rm -rf work` en début de run, donc état neuf. Une cible par appel, origine `https://localhost:18130` valide. Pas de redirection attendue derrière Caddy. Le format d'état est inchangé (champ `created_address` ajouté), donc `jq .token` fonctionne toujours. | Aucune pour le pilote. |
| B, C, D | — | Leurs recettes gardent leurs propres motifs `chk`/`eval`, `\|\| true` et `set -uo` sans errexit, hors du périmètre de cette PR. | À auditer avec les mêmes critères lors de leur revue. `qa-lib.sh` est réutilisable. |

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
