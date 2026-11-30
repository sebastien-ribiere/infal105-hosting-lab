# Lot B — TP03 Docker Swarm sur le véritable MMO : rapport de qualification

**Statut : proposé pour revue humaine (issue #6, branche `feat/lot-b-swarm`). Pas de PR, pas de fusion.** La recette finale passe **41/41 PASS** sur un manager Swarm dédié et jetable (Docker-in-Docker). Ce verdict ne vaut que pour cet environnement : Linux amd64, une machine, un nœud. Il ne couvre ni les postes CESI, ni Docker Desktop, ni la haute disponibilité multi-nœuds (« Limites »).

| Élément | Valeur |
| --- | --- |
| Contrat | docs/23 § 1 (invariant commun) et § Lot B, CA-B1 à CA-B5 |
| SHA source | `5366851565468f589b68f44b72eea4050ace2d04`, checkout détaché propre, lock `13aa869d…` (vérifié par `oci/lock.mjs check-checkout`, journal 01) |
| SHA infra (kit) | **`a67b3e29e44248a344ba909e75fa4af862ba159f`** pour la recette finale (`logs/recette/`). Les passages précédents ont tourné sur `615ff11` et `0b2aaf3` (§ Passages). |
| Exécutant / date | Claude Code, 30/11/2026, 16:23–16:35 UTC (recette finale, 12 min) |
| Hôte | Ubuntu 24.04.5, Linux 6.8.0 x86_64, Docker Engine 29.9.3 **partagé** (swarm `inactive`, jamais modifié), Node 22.22.1, Chrome 157, jq 1.7, OpenSSL 3.0.13 |
| Manager dédié | `infal105-b-dind` = `docker:29-dind@sha256:788c403e819858c41171119a6fa32ac79431d3ea5b50596a9712a5a7db5a1679`, dockerd 29.10.1 (magasin containerd), privilégié, `PortBindings={}`, réseau `infal105-b-net`, volume `infal105-b-dind-data` |
| Plateforme | `linux/amd64` uniquement |

## Artefacts déployés

| Rôle | Référence (dans le dind, registre de labo `infal105-registry:5000`) |
| --- | --- |
| PostgreSQL 17 | `postgres:17-bookworm@sha256:1eff563f6c868b9b433566e9f3cf6e5c79fbd3b95bf70ec7277d376cdbfc50d7` (PostgreSQL 17.12) |
| MMO révision a | `…/infal105/guildops-mmo@sha256:da0932d9902936771451af84003aadc1a595473fb4e13e64eaab2810f8e64978`, label `infal105.revision=a` |
| MMO révision b | `…/infal105/guildops-mmo@sha256:cdb24367cccd7488d0d1e58f19cd9a7c9271436f4b64f8ade9d622d9e3840d5b`, label `infal105.revision=b` |

Les révisions a et b ont **le même code** : même SHA (`org.opencontainers.image.revision` vérifié, journal 04) et mêmes calques. Seul le label de configuration OCI diffère. Elles servent à observer la mise à jour et le retour arrière de l'orchestrateur, pas un changement de version applicative.

## Livrables

| Fichier | Contenu |
| --- | --- |
| [`deploy/swarm/stack.yaml`](../../deploy/swarm/stack.yaml) | Application et PostgreSQL 17 unique avec volume, base placée sur le manager, images par digest via variables, aucun port publié. Réseau overlay `front` attachable (clients, relais) ; réseau overlay `back` interne (app↔db). Secret externe en mode 0400 avec l'uid de chaque service. Adaptateur `sh` pour `DATABASE_URL` (contrôle hexadécimal, `application_name`). Mise à jour en `start-first` avec `failure_action: rollback` ; la base reste en `stop-first`. |
| [`deploy/swarm/README.md`](../../deploy/swarm/README.md) | Guide TP03 pour le **moteur dédié du binôme** (préflight, `swarm init` sur le loopback sans afficher sa sortie, filtrage de 4789/udp, secret créé depuis stdin, déploiement en deux temps, relais loopback, de 1 à 3 répliques, invariant, sonde, update/rollback, échec provoqué, charge, nettoyage, SPOF). Le mode qualification (dind) est décrit à part. |
| [`deploy/swarm/recette.sh`](../../deploy/swarm/recette.sh) | Recette automatisée CA-B1 à CA-B5 (`results.tsv`, un journal par contrôle), avec nettoyage d'urgence sur `EXIT`. |
| [`deploy/swarm/relais-loopback.mjs`](../../deploy/swarm/relais-loopback.mjs), [`analyse-mesures.mjs`](../../deploy/swarm/analyse-mesures.mjs) | Relais TCP sans dépendance ; analyse de la sonde par phase, des synthèses de charge et de `/metrics` par tâche. |

Outils réutilisés sans modification : `scripts/probe.mjs`, `scripts/load.mjs` et `tests/e2e/browser.mjs` du jeu, ainsi que le pilote commun [`qualification/lib/invariant.mjs`](../lib/invariant.mjs). Les scripts sont montés en lecture seule dans un conteneur client qui exécute l'image MMO, sur le réseau `front`.

## Résultats par contrôle (recette finale, `logs/recette/`)

Commande : `deploy/swarm/recette.sh <racine>/mmo-GuildOps-infal105` depuis `a67b3e2`. Tableau brut : [`logs/recette/results.tsv`](logs/recette/results.tsv).

| # | Contrôle | Critère | Attendu | Observé | Statut | Journal |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | Préflight de l'hôte | CA-B1 | SHA et lock conformes, arbre du kit propre, aucune ressource `infal105-b-*`, ports 18110-18119 libres, registre joignable, swarm de l'hôte non touché | conforme ; swarm de l'hôte `inactive` | PASS | [01](logs/recette/01-preflight.log) |
| 2 | Manager dédié sans port publié | CA-B1 | dind démarré, `docker port` vide | dockerd 29.10.1 ; `PortBindings={}`, `docker port` vide | PASS | [02](logs/recette/02-moteur-dedie.log) |
| 3 | Swarm mono-nœud, jeton masqué | CA-B1 | 1 nœud manager, aucune pile homonyme, jeton absent des journaux | `active`, 1 nœud Leader, adresse 127.0.0.1. 2377 et 7946 sur 127.0.0.1 ; **4789/udp sur 0.0.0.0** (dans le dind) | PASS | [03](logs/recette/03-swarm-init-mono-noeud.log) |
| 4 | Images par digest | CA-B1 | pull par digest, labels a/b, révision source = SHA | postgres 32,4 s (Docker Hub, à froid), a 2,9 s, b 0,2 s (calques partagés) ; ID local = digest de manifeste | PASS | [04](logs/recette/04-images-par-digest.log) |
| 5 | Secret externe depuis stdin | CA-B1 | valeur jamais renvoyée | `printf` (builtin) → `docker secret create … -` ; `Spec.Data` vide | PASS | [05](logs/recette/05-secret-externe.log) |
| 6 | Base prête, non publiée, placée sur le manager | CA-B2 | db 1/1 saine, `node.role == manager`, `stop-first`, aucun port | 1/1 healthy, `pg_isready` OK, `Endpoint.Ports=null`, réseau `back` seul | PASS | [06](logs/recette/06-base-prete.log) |
| 7 | 1 réplique stable, sondes, état | CA-B2 | tâche saine, même ID après 30 s, aucun échec dans l'historique, sonde OK | saine en 26 s, même tâche après 30 s, 1 seule tâche dans l'historique. `probe.mjs` 15/15 OK ; `storage_ready 1` | PASS | [07](logs/recette/07-app-1-replique-stable.log) |
| 8 | Secret absent de la spec et des journaux | CA-B1 | absent de `service inspect`, `inspect`, journaux ; droits restreints | 9/9 OK : spec app `Env=null`, secret 0400 (uid 1000 côté app, 999 côté db), `db` non résolu depuis `front`. Le **processus 1 possède `DATABASE_URL`** (nom vérifié, valeur non lue) | PASS | [08](logs/recette/08-secret-hors-spec-et-journaux.log) |
| 9 | Ingress : où écoute-t-il ? | CA-B1 | ingress sur toutes les interfaces **du nœud**, rien sur l'hôte ; retrait effectif | dind : écoute `0.0.0.0:18112` et `:::18112`. Hôte → IP du nœud : HTTP 200. Hôte → 127.0.0.1 : refusé. `ss` de l'hôte : 0 écoute (ni 18112, ni 2377, ni 7946) ; `docker port` vide ; après retrait `Endpoint.Ports=null` | PASS | [09](logs/recette/09-isolement-ingress.log) |
| 10 | Relais loopback du guide | CA-B1 | port lié à 127.0.0.1 du nœud seulement | `8080/tcp -> 127.0.0.1:18110` ; loopback du nœud `{"status":"ok"}`, IP du nœud refusée | PASS | [10](logs/recette/10-relais-loopback-guide.log) |
| 11 | Accès navigateur contrôlé | CA-B1 | écoute de l'hôte sur 127.0.0.1 uniquement | `127.0.0.1:18111` → relais du dind (IP du bridge dédié) → VIP `app:8080`. Le premier `curl` refusé est la boucle d'attente du démarrage | PASS | [11](logs/recette/11-acces-navigateur-loopback.log) |
| 12 | Quête jouée dans le navigateur (3D, 1 réplique) | CA-B2 | parcours `tests/e2e/browser.mjs` | création, déplacement, quête, badge × 1, double clic sans doublon, reconnexion ; captures | PASS | [12](logs/recette/12-navigateur-3d-1-replique.log), [captures](logs/recette/navigateur/1-replique/artifacts/e2e/3d/) |
| 13 | Passage de 1 à 3 répliques | CA-B2 | 3/3 sains | 3/3 en 27 s ; tâches et IP consignées | PASS | [13](logs/recette/13-passage-1-a-3.log) |
| 14 | Navigateur 2D, 3 répliques | CA-B2 | parcours OK | PASS | PASS | [14](logs/recette/14-navigateur-2d-3-repliques.log), [captures](logs/recette/navigateur/3-repliques/artifacts/e2e/2d/) |
| 15 | Fermeture de l'accès | CA-B1 | aucune écoute 18110-18119 sur l'hôte | 0 | PASS | [15](logs/recette/15-acces-navigateur-ferme.log) |
| 16 | Destruction de la phase 1 (base neuve) | CA-B5 | pile et volume supprimés, secret externe conservé | conforme | PASS | [16](logs/recette/16-phase1-destruction.log) |
| 17 | Base neuve | CA-B2 | 0 table avant l'application | 0 table ; attentes de verrou journalisées au-delà de 5 ms (configuration de test réversible) | PASS | [17](logs/recette/17-base-neuve.log) |
| 18 | **3 répliques démarrées simultanément sur base neuve** | CA-B2 | 3/3 sains, aucun échec ni redémarrage, migration appliquée une fois, aucune erreur | passage de 0 à 3 : conteneurs démarrés à 3 ms d'intervalle (16:28:25.673–.676), « prêt » ×3 en 40 ms, **3 tâches dans l'historique (aucun redémarrage)**, tables `interactions,inventory,players`, aucune erreur PostgreSQL. **Aucune attente de verrou > 5 ms journalisée** : la sérialisation par `pg_advisory_xact_lock(105001)` n'a pas été observée directement (§ Analyse) | PASS | [18](logs/recette/18-demarrage-simultane-3-repliques.log) |
| 19 | Connexions `pg_stat_activity` | CA-B2 | une identité par tâche, total ≤ budget | 3 `application_name` = 3 ID de conteneur, 1 connexion inactive chacun (healthcheck). Adresse source unique `10.0.1.5` (**NAT IPVS de la VIP `db`**). Total 3 ≤ 30, `max_connections` = 100 | PASS | [19](logs/recette/19-connexions-pg-3-repliques.log) |
| 20 | Invariant : création | CA-B3 | personnage, welcome, guildmaster → badge 1, quête complete | 4/4 sur r1 (adresse de tâche) | PASS | [20](logs/recette/20-invariant-creation.log) |
| 21 | Invariant : lecture et rejeu sur 3 répliques | CA-B3 | profil, inventaire, rejeu identique sur chaque réplique, badge unique | 10/10 (r1, r2, r3 visées par IP ; conteneurs et tâches consignés) | PASS | [21](logs/recette/21-invariant-lecture-3-repliques.log) |
| 22 | Concurrence même clé, 2 répliques distinctes | CA-B3 | 200/200 identiques, badge 1 | paires r1/r2, r2/r3, r3/r1 : 3 × 5/5 | PASS | [22](logs/recette/22-invariant-concurrence-paires.log) |
| 23–28 | Charge 50 parcours × concurrence 5, 1 vs 3, entrelacée ×3 | CA-B3 | 250 requêtes, 0 erreur, 0 parcours en échec par exécution | 6 × 250 requêtes, **0 erreur, 0 parcours en échec** (synthèses JSON lues) | PASS | [23](logs/recette/23-charge-1-replique-essai1.log)…[28](logs/recette/28-charge-3-repliques-essai3.log), [JSON](logs/recette/charge/) |
| 29 | Analyse 1 vs 3 | CA-B3 | ≥ 3 exécutions par configuration | 3 + 3 (tableau ci-dessous) | PASS | [29](logs/recette/29-charge-analyse-1-vs-3.log), [analyse.json](logs/recette/charge/analyse.json) |
| 30 | Invariant après les passages à l'échelle | CA-B3 | même joueur et même jeton, nouvelles tâches | 10/10 | PASS | [30](logs/recette/30-invariant-apres-charge.log) |
| 31 | Sonde démarrée avant le changement | CA-B3 | premier succès constaté, référence de 10 s | premier succès 16:31:47.972Z ; mise à jour à 16:31:58.896Z | PASS | [31](logs/recette/31-sonde-demarree.log) |
| 32 | Update a → b (`stack deploy`) | CA-B4 | `completed`, 3 tâches sur b (référence, ID local, label) | convergée en 53 s ; 3/3 `…@sha256:cdb24367…`, ID local identique, `révision=b` | PASS | [32](logs/recette/32-update-a-vers-b.log) |
| 33 | Invariant après update | CA-B4 | 10/10 | 10/10 sur 3 nouvelles tâches | PASS | [33](logs/recette/33-invariant-apres-update.log) |
| 34 | `docker service rollback` | CA-B4 | `rollback_completed`, 3 tâches sur a | convergé en 38 s ; 3/3 `…@sha256:da0932d9…`, `révision=a`. Écart signalé : la spec (a) ne correspond plus au dernier `stack deploy` (b) | PASS | [34](logs/recette/34-rollback-vers-a.log) |
| 35 | Invariant après rollback | CA-B4 | 10/10 | 10/10 | PASS | [35](logs/recette/35-invariant-apres-rollback.log) |
| 36 | Échec provoqué et rollback automatique | CA-B4 | configuration réversible identifiée → `rollback_completed` automatique, a et healthcheck rétablis, aucun rollback manuel | `--health-cmd 'exit 1'` sur b. Swarm : « update rolled back due to failure or early termination of task… », état final `rollback_completed` en 27 s, healthcheck d'origine rétabli, 3/3 sur a. Aucun second rollback | PASS | [36](logs/recette/36-echec-et-rollback-automatique.log) |
| 37–38 | Invariant et concurrence après rollback automatique | CA-B4 | 10/10 ; 5/5 par paire | 10/10 ; 3 × 5/5 | PASS | [37](logs/recette/37-invariant-apres-rollback-auto.log), [38](logs/recette/38-concurrence-apres-rollback-auto.log) |
| 39 | Analyse de la sonde | CA-B3 | sonde active de bout en bout, CSV analysé par phase | 563 cycles × 3 sondes de 16:31:47.9 à 16:34:08.5, **0 erreur** (tableau ci-dessous) | PASS | [39](logs/recette/39-sonde-analyse.log), [CSV](logs/recette/sonde/sonde.csv), [analyse](logs/recette/sonde/analyse.json) |
| 40 | Recherche anti-secret | CA-B1 | mot de passe, jeton Swarm, jeton de session, URL avec mot de passe : absents | 68 fichiers de preuve, spécifications et `inspect` des 4 conteneurs : aucune occurrence | PASS | [40](logs/recette/40-grep-anti-secret.log) |
| 41 | Nettoyage complet vérifié | CA-B5 | pile, secret, volume, swarm du dind, dind, volume, réseau supprimés ; registre déconnecté ; rien de `infal105-b-*` | conforme ; registre `running` (réseau `bridge` seul) ; 0 écoute 18110-18119 ; swarm de l'hôte `inactive` | PASS | [41](logs/recette/41-nettoyage-complet.log) |
| — | Poste CESI, Docker Desktop, WSL2, proxy, arm64, pare-feu 4789/udp du guide, multi-nœuds | — | — | non exécuté | **NON TESTÉ** | — |

## Mesures et analyse

### Sonde pendant update, rollback et échec provoqué (CA-B3, CA-B4)

`scripts/probe.mjs` toutes les 250 ms (healthz, readyz, route de jeu `/api/inventory` avec son propre jeton), depuis un conteneur du réseau `front`, vers la VIP `app:8080`.

| Phase | Mesures | Route de jeu : n / erreurs | p50 / p95 / max (ms) | Plus longue série d'échecs | Erreurs healthz + readyz |
| --- | ---: | --- | --- | ---: | ---: |
| Référence (10 s) | 120 | 40 / 0 | 13,1 / 14,8 / 17,0 | 0 | 0 |
| Update a→b (53 s) | 636 | 212 / 0 | 10,9 / 13,7 / 15,3 | 0 | 0 |
| Rollback manuel (38 s) | 450 | 150 / 0 | 6,0 / 14,0 / 14,8 | 0 | 0 |
| Échec et rollback automatique (27 s) | 330 | 110 / 0 | 12,5 / 14,6 / 16,7 | 0 | 0 |
| Global | 1 689 | 563 / 0 | 11,1 / 14,3 / 17,0 | 0 | 0 |

**Interprétation.** Aucune erreur HTTP ni de transport n'a été observée sur 1 689 requêtes. Trois mécanismes l'expliquent :
- l'ordre `start-first` : la nouvelle tâche doit être saine avant l'arrêt de l'ancienne ;
- le healthcheck : Swarm n'envoie du trafic qu'aux tâches saines ;
- l'arrêt propre du jeu sur SIGTERM : `server.close`, puis fermeture du pool.

Pendant l'échec provoqué, aucune erreur n'a été observée non plus. Cela concorde avec des tâches défaillantes jamais devenues saines, donc jamais mises dans la répartition ; c'est une déduction, la répartition IPVS n'a pas été inspectée. Ce n'est **pas** une preuve de zéro interruption. La résolution est de 250 ms, la charge minime (environ 12 req/s), le client unique et les connexions keep-alive. Une coupure plus courte que l'intervalle, ou visible seulement sous forte charge, passerait inaperçue. Le pic de connexions PostgreSQL pendant ces phases, échantillonné à 1 s, est de **5** ([pg-connexions.csv](logs/recette/sonde/pg-connexions.csv)), loin du budget de 40.

### Charge bornée : 1 vs 3 répliques (CA-B3)

`scripts/load.mjs --journeys 50 --concurrency 5` vers la VIP, depuis le réseau `front`, en alternant 1 et 3 répliques trois fois.

| Répliques | Exécutions | Requêtes / erreurs / parcours KO | Débit médian (min–max) req/s | p50 / p95 / p99 médians (ms) | Max (ms) |
| --- | ---: | --- | --- | --- | ---: |
| 1 | 3 | 750 / 0 / 0 | 534,1 (513,8–553,5) | 6,7 / 17,6 / 40,3 | 76,6 |
| 3 | 3 | 750 / 0 / 0 | 531,9 (510,0–639,1) | 7,1 / 17,4 / 36,5 | 70,2 |

Répartition mesurée par tâche (compteurs `/metrics` de chaque processus) : avec 3 répliques, 67/94/89, 76/97/77 et 74/92/84 requêtes `/api` sur 250 ; avec 1 réplique, 250 sur la seule tâche. Connexions PostgreSQL juste après la charge : 5 pour 1 réplique, 3 par tâche (8 à 9 au total) pour 3.

**Interprétation.** **Aucune différence significative** : les plages se recouvrent, et une exécution à 3 répliques atteint 639 req/s quand une autre descend à 510. Le passage 2, sur un kit antérieur et dans les mêmes conditions, donnait 1 réplique à 399 req/s et 3 à 463 req/s : l'écart d'un passage à l'autre dépasse l'écart entre configurations. C'est attendu :
- une seule machine, client compris, donc 3 répliques n'ajoutent aucun cœur ;
- une seule base ;
- des exécutions très courtes (environ 0,5 s pour 250 requêtes) ;
- une VIP qui répartit des connexions keep-alive, pas des requêtes.

Ces mesures valident la réplication fonctionnelle (0 erreur, répartition effective) et **ne disent rien de la capacité** visée par le scénario (200 req/s en production) : boucle fermée, loopback, cible de labo.

### Démarrage simultané et migration (CA-B2)

Les trois tâches ont démarré à 3 ms d'intervalle sur une base vide et ont toutes atteint « prêt » en 40 ms, sans échec ni redémarrage. Le schéma attendu est présent et PostgreSQL n'a journalisé aucune erreur (ni `duplicate key`, ni conflit de `pg_type`). Avec `log_lock_waits` et `deadlock_timeout=5ms`, **aucune attente sur le verrou advisory n'a dépassé 5 ms** : la migration d'une base vide est plus rapide que ce seuil. La recette prouve donc l'absence d'effet indésirable lors d'un démarrage réellement simultané. Elle ne montre pas, par un journal, que les trois transactions se sont mises en file : cette sérialisation repose sur le code (`pg_advisory_xact_lock(105001)`). Un seuil de 1 ms, ou une migration volontairement plus longue, permettrait de l'observer ; ce n'est pas fait, puisque le jeu ne doit pas être modifié.

### Secrets (CA-B1)

- **Absences vérifiées** : le mot de passe n'apparaît ni dans `docker service inspect` ni dans `docker inspect`, ni dans les journaux des services et les 68 fichiers de preuve (grep sur la valeur réelle, gardée en mémoire), ni dans la sortie de `swarm init`, qui est masquée.
- **Limites documentées** :
  - le processus `node` reçoit `DATABASE_URL` dans son environnement, ce qu'a confirmé `/proc/1/environ` par le nom seul ;
  - `docker exec` le révèle à quiconque contrôle le moteur, dont le propriétaire du moteur et le groupe `docker`, qui restent privilégiés ;
  - le secret est chiffré dans le Raft du manager, sans verrouillage automatique (autolock).

## Passages successifs (échecs conservés)

| Passage | Kit | Résultat | Cause | Correctif |
| --- | --- | --- | --- | --- |
| Exploration | arbre non commité | non qualifiant | conception (pause du lot) | [`logs/exploration/`](logs/exploration/), [`ETAT_PAUSE.md`](ETAT_PAUSE.md) |
| 1 | `615ff11` | arrêt à 5/41 | **outillage** : `{{.Spec.Data}}` affiche `[]` pour une valeur absente, un secret correct était marqué FAIL. Le nettoyage d'urgence a fonctionné (aucun reste) | `0b2aaf3` — [`logs/recette-passage1-echec-outillage/`](logs/recette-passage1-echec-outillage/) |
| 2 | `0b2aaf3` | 39/41 | **outillage** : (a) `--publish-rm 18112` désigne un port **cible** et ne retirait rien, si bien que l'ingress de démonstration est resté ouvert, dans le dind seulement, jusqu'à la fin de la phase 1 ; (b) la vérification « une adresse par tâche » dans `pg_stat_activity` était fausse, car la VIP fait du NAT | `a67b3e2` : `--publish-rm 8080`, `application_name` par tâche, référence de 10 s pour la sonde — [`logs/recette-passage2-echecs-outillage/`](logs/recette-passage2-echecs-outillage/) |
| 3 (final) | `a67b3e2` | **41/41** | — | [`logs/recette/`](logs/recette/) |

Les mesures du passage 2 (sonde : 537 cycles, 0 erreur ; charge) sont cohérentes avec le passage final. Elles servent de répétition supplémentaire, pas de preuve sur le kit final.

## Rebasage sur la convergence et requalification (`7f1cfbb`)

Rebasé sans conflit sur `feat/convergence-mmo-guildops` (`6e579f3`, fusion du lot A). Les corrections de fiabilité du lot A sont reportées via `qualification/lib/qa-lib.sh` :

| Défaut | Correction |
| --- | --- |
| `qualification/lot-b/work` non vidé entre deux runs : un `inv-state.json` laissé par un run précédent fait désormais refuser `setup` (code 2) | Identifiant de run (`INFAL105_RUN_ID`, aléatoire) et dossier `work/<run>` neuf ; un dossier homonyme est refusé |
| Absences (mot de passe dans inspect, spec ou journaux ; `DATABASE_URL`) : `cmd \| grep -q && KO \|\| OK`, donc une commande en échec valait OK | La commande doit réussir et sa sortie être non vide avant le `grep` |
| Ingress : `000` sur 127.0.0.1 accepté quelle que soit la cause | `curl` `rc=7` (connexion refusée) exigé |
| Relais : `docker exec … wget` en échec lu comme « refusé » | Exécution prouvée (`qa_exec_proven`), puis « Connection refused » exigé |
| Démarrage simultané : `! D service logs \| grep` | Journaux lus avec succès avant d'affirmer l'absence d'erreur |
| Anti-secret : `grep` rc=2 et `D ps` en échec valaient absence | `grep` rc=1 exigé ; inspect illisible = KO |
| Préflight et nettoyage par `grep` de noms | `qa_kit_clean`, `qa_assert_absent`, `qa_resources` (inventaire impossible = échec), inventaire du moteur dédié fail-closed |

Recette rejouée au SHA `7f1cfbb` sur un manager Swarm dédié neuf (journaux `logs/requalification-7f1cfbb/`) : **41/41 PASS**. Le rejeu confirme :

- **isolement** : ingress refusé sur 127.0.0.1 (`rc=7`) ; relais refusé sur l'IP du nœud ;
- **anti-secret** : rien sur 68 fichiers ;
- **nettoyage** : aucune ressource `infal105-b-*` restante.

Charge 50 × 5, 3 essais par configuration, 0 erreur :

| Répliques | Débit médian | p95 médian |
| --- | --- | --- |
| 1 | 1 083 req/s | 7,3 ms |
| 3 | 1 098 req/s | 8,1 ms |

Le passage de 1 à 3 répliques n'apporte pas de gain mesurable sur un seul hôte, comme lors du premier passage. Pas de dérogation moteur : le dind dédié sert lui-même de moteur isolé.

## Divergences et décisions à remonter

1. **Modules noyau de l'hôte partagé** : le dockerd du dind a fait charger automatiquement `vxlan`, `ip_vs`, `ip_vs_rr` et `xt_ipvs` dès l'exploration. Ils restent chargés, comme le confirment les journaux 01 et 41. Ce n'est pas une ressource `infal105-b` : c'est un état du noyau partagé, conservé sur décision du formateur.
2. **Exposition résiduelle sur un poste étudiant** : même avec `swarm init --listen-addr 127.0.0.1`, **4789/udp écoute sur 0.0.0.0**. Le guide demande de le filtrer ; les commandes de pare-feu ne sont pas testées. L'ingress écoute sur toutes les interfaces (contrôle 9), d'où le relais loopback, et la sortie de `swarm init` contient le jeton de jonction, d'où son masquage.
3. **Déploiement d'un bloc** : la première tâche de l'application échoue (`ENOTFOUND db`) puis redémarre. Preuve conservée de l'exploration (`logs/exploration/etat-avant-nettoyage.log`). Le guide et la recette déploient en deux temps (contrôles 6 et 7 : aucun échec dans l'historique).
4. **Ajout de `application_name`** à `DATABASE_URL` par l'adaptateur de lancement. C'est une configuration de déploiement, sans changement du jeu : elle n'existe que pour attribuer les connexions malgré le NAT de la VIP. À valider.
5. **Healthcheck sur `/readyz`**, repris de `compose.yaml` du jeu. Swarm ne distingue pas readiness et liveness : une base indisponible plus d'environ 100 s (20 × 5 s) ferait remplacer les tâches de l'application. Ce cas n'a pas été testé ici (la panne de base relève du TP04) et il est documenté.
6. **Écart d'état après `docker service rollback`** : la spécification active (a) ne correspond plus au dernier `stack deploy` (b). Le guide le signale.
7. **Durée** : le guide prévoit 135 min plus 20 min de charge. Ce découpage n'a pas été répété avec des étudiants.

## Limites

- **Pas de haute disponibilité** : un nœud manager sans quorum, un PostgreSQL, un volume local. La perte du nœud, de la base ou du disque interrompt le service ou perd les données. Aucune démonstration multi-nœuds.
- La qualification tourne dans un dind sur le même hôte. Le réseau, les latences et le débit ne représentent ni un poste d'école ni une production. Le temps de pull de PostgreSQL (32 s) dépend de Docker Hub et de la bande passante de l'hôte.
- Navigateur : Chrome headless sur l'hôte via un double relais loopback, ce qui ne reproduit pas exactement le relais unique du guide. La variante du guide est validée séparément (contrôle 10).
- Le mode d'authentification du jeu est de laboratoire ; les jetons ne sont pas des identités de production.
- Non testé : Docker Desktop (Windows, macOS), WSL2, proxy d'école, arm64, postes CESI, commandes de pare-feu, cluster multi-nœuds, panne de base sous Swarm.

## Ressources restant sur l'hôte

Aucune ressource `infal105-b-*` (contrôle 41). Restent hors périmètre de suppression :
- l'image `docker:29-dind@sha256:788c403e…`, en cache, référence du verrou ;
- le registre `infal105-registry` et le builder `infal105-builder` du lot A ;
- les modules noyau du point 1.
