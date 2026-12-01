# Lot C — TP04 Kubernetes local (kind) avec le véritable MMO : rapport

**Statut : proposé pour revue humaine (issue #7). Aucune PR ni fusion.** Recette finale : 24 contrôles PASS et 1 SKIP documenté (perte du nœud, non injectée), 0 FAIL. Elle est complétée par un essai en échec d'outillage et par un pilote, tous deux conservés. Ce n'est pas un GO de diffusion : le registre de diffusion n'est toujours pas décidé (lot A), et ni le poste CESI ni Windows/WSL2 n'ont été testés.

| Élément | Valeur |
| --- | --- |
| Contrat | docs/23 § Lot C (CA-C1 à CA-C5), § 1 « Invariant métier commun », § Recette |
| SHA source | `5366851565468f589b68f44b72eea4050ace2d04` (checkout détaché, propre, lecture seule ; `package-lock.json` blob `13aa869d…`) |
| SHA infra (kit) | **`0bc4265c7f313dc54814ae80d95681a2bc34da6a`** pour la recette finale. Seule entrée hors commit : le dossier de sortie de la recette, créé par elle-même |
| Date / exécutant | 30/11/2026, 16:16–16:25 UTC, Claude Code |
| Hôte | Ubuntu 24.04.5, Linux 6.8.0 x86_64, Docker Engine 29.9.3 (moteur **partagé** : autres piles isolées par noms, ports, réseaux) |
| Outils | kind **v0.20.0** ; nœud `kindest/node:v1.27.3` → Kubernetes **v1.27.3**, containerd 1.7.1 ; kubectl **v1.36.0** (hors tolérance ±1, voir limites) ; Node 22.22.1 ; Chrome 157 |
| Plateforme | `linux/amd64` uniquement |

## Artefacts tirés par digest

| Image | Référence dans les manifestes | Preuve d'usage |
| --- | --- | --- |
| Nœud kind | `kindest/node:v1.27.3@sha256:3966ac761ae0136263ffdb6cfd4db23ef8a83cba8a463690e98317add2c9ba72` (amd64 `sha256:9dd3392d…2dde`), ajouté au verrou sous `build_tooling.kind_node` | `docker inspect` du nœud (02) |
| Application, révision a | `127.0.0.1:5105/infal105/guildops-mmo@sha256:da0932d9902936771451af84003aadc1a595473fb4e13e64eaab2810f8e64978` | `imageID` identique sur chaque Pod. Journal du registre : `GET …/manifests/sha256:da0932d9…?ns=127.0.0.1%3A5105` depuis l'IP du nœud, donc via le miroir containerd (07) |
| PostgreSQL 17 | `postgres:17-bookworm@sha256:1eff563f6c868b9b433566e9f3cf6e5c79fbd3b95bf70ec7277d376cdbfc50d7` | `imageID` = `docker.io/library/postgres@sha256:1eff563f…` (04) |

Le préflight (01) refuse de démarrer si les manifestes divergent du verrou ou si une image n'a pas de digest. Pas de `kind load`, pas d'image locale. Le registre de labo est relié au nœud par le réseau Docker `kind` et un `hosts.toml` containerd (`127.0.0.1:5105` → `http://infal105-registry:5000`).

## Résultats par contrôle

Journaux : [`logs/recette/`](logs/recette/) ; tableau brut [`results.tsv`](logs/recette/results.tsv). Chemins locaux remplacés par `<racine>` (et `~`).

| # | Contrôle | CA | Attendu | Observé | Statut | Journal | Limite |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | Préflight | C1/C5 | SHA, verrou ↔ manifestes, cluster absent, ports libres, registre | tout conforme ; réseau `kind` absent (sera créé puis supprimé) | PASS | 01 | — |
| 2 | Cluster dédié `infal105-lab`, contexte explicite | C1 | nœud prêt, seul l'API server publié sur loopback | 37 s ; `6443/tcp -> 127.0.0.1:18129` uniquement ; kubeconfig isolé | PASS | 02 | image de nœud déjà en cache (pas un tirage à froid) |
| 3 | Namespace, ConfigMap, Secret par commande | C1 | PSA `restricted`, Secret à une clé, aucune valeur affichée | conforme | PASS | 03 | Secret ≠ coffre (voir § Limites) |
| 4 | Base : PVC, Service privé, StatefulSet | C1 | PVC Bound, DB prête, ClusterIP sans nodePort | Bound (`pvc-c2e6c2f3…`), prête en 30 s (tirage postgres compris), ClusterIP | PASS | 04 | — |
| 5 | Pod client (outils) | C2 | prêt, hors du Service | conforme | PASS | 05 | — |
| 6 | Outillage : sonde montée par ConfigMap | — | sans `--preserve-symlinks-main` : aucun CSV (échec silencieux reproduit) ; avec : CSV | conforme aux deux attendus | PASS (négatif reproduit) | 06 | voir § Échecs |
| 7 | App 2 répliques, démarrage simultané sur base neuve | C1/C2 | 2/2, 0 redémarrage, migration sérialisée sans erreur | 2/2 en 8 s ; écart de démarrage **0,003 s** (`/metrics`) ; 3 tables ; 0 ligne ERROR/FATAL postgres ; image par digest via le miroir | PASS | 07 | la sérialisation est déduite (verrou advisory + absence d'erreur), pas observée directement |
| 8 | Service et EndpointSlices | C1 | 2 endpoints prêts = IP des Pods | conforme ; tous les Services en ClusterIP | PASS | 08 | — |
| 9 | Requests/limits | C1 | limites appliquées, consommation raisonnable | app ≈ 18 Mo / 256 Mi, base ≈ 78 Mo / 512 Mi (cgroups) ; QoS Burstable | PASS | 09 | mesure au repos, pas sous charge |
| 10 | Port-forward loopback + navigateur 3D | C1 | écoute 127.0.0.1:18120 seulement ; parcours complet | `127.0.0.1:18120` ; `PASS: parcours navigateur [3d]` (création, quête, badge × 1, double clic sans doublon, reconnexion) | PASS | 10, captures-e2e/3d | `browser.mjs` sans `--compose` |
| 11 | Navigateur 2D | C1 | parcours complet | `PASS: parcours navigateur [2d]` | PASS | 11, captures-e2e/2d | — |
| 12 | Accès réel par IP de chaque Pod | C2 | 200 sur chaque Pod | `/healthz`, `/readyz`, `/api/world` = 200 sur 10.244.0.9 et 10.244.0.8 | PASS | 12 | — |
| 13 | Invariant commun sur deux Pods distincts | C2 | setup/verify/concurrent PASS | setup 4/4 sur r1 ; verify 7/7 sur r1 et r2 ; concurrence même clé r1‖r2 PASS + 3 répétitions inversées PASS (badge = 1) | PASS | 13 | pilote commun `qualification/lib/invariant.mjs` |
| 14 | Connexions base | C2 | ≤ 10 par réplique | 1 à 2 connexions inactives par réplique ; `max_connections` 100 | PASS | 14 | pas de charge |
| 15 | Perte d'un Pod n° 1 : Pod du port-forward | C3 | un seul Pod, choisi par nom, label vérifié ; convergence 2/2 ; invariant après remplacement | voir § Mesures ; UID avant/après, EndpointSlices, événements ; verify 7/7 | PASS | 15 + `perte-pod-1-*` | échantillon |
| 16 | Perte d'un Pod n° 2 : autre Pod | C3 | idem ; port-forward intact | idem ; port-forward **intact** | PASS | 16 + `perte-pod-2-*` | échantillon |
| 17 | Perte d'un Pod n° 3 : Pod du port-forward | C3 | idem | idem | PASS | 17 + `perte-pod-3-*` | échantillon |
| 18 | Suppression du Pod DB (PVC conservé) | C4 | StatefulSet : jamais 2 Pods DB ; même PVC ; 0 redémarrage app ; invariant | max **1** Pod DB ; nouvel UID ; même PVC/PV ; 0 redémarrage ; verify 7/7 | PASS | 18 + `panne-db-suppression-pod-*` | — |
| 19 | Arrêt prolongé de la base (50 s > fenêtre de liveness 30 s) | C4 | apps non prêtes sans redémarrage ; `/healthz` 200, `/readyz` 503 ; reprise ; session et récompense préservées | conforme ; 0 redémarrage, 0 événement de liveness ; `guildops_storage_ready 0` pendant ; verify 7/7 après | PASS | 19 + `panne-db-arret-*` | — |
| 20 | Namespace jetable `infal105-jetable` | C4 | créé en PSA restricted | conforme | PASS | 20 | — |
| 21 | Démonstration Recreate vs StatefulSet | C4 (motivation) | Deployment : 2 Pods simultanés ; StatefulSet : jamais 2 | Deployment **2** Pods pendant ~20 s ; StatefulSet **1** (remplaçant créé après la fin de l'ancien) | PASS | 21 + `demo-*-trace.log` | sans volume ni base (voir § Décision) |
| 22 | Perte du volume (jetable) | C4 | le pilote DOIT échouer ; socle intact | volume `pvc-2a481881…` détruit ; apps restées vivantes mais non prêtes (`/readyz` 503) jusqu'au redémarrage ; verify **4/4 KO (401)** ; socle 2/2 et invariant PASS | PASS (négatif attendu) | 22 | — |
| 23 | Perte du nœud | C4 | — | **non injectée** : nœud unique = cluster entier, volume local-path dans le nœud (chemin du PV relevé) | **SKIP** (documenté) | 23 | non testé ≠ succès |
| 24 | Nettoyage | C5 | cluster, volume du nœud, réseau `kind` créé, attachement du registre, ports, kubeconfig | tout supprimé ; registre et builder intacts ; aucun port-forward ni sonde | PASS | 24 | données fictives non conservées |
| 25 | Contrôle anti-secret des journaux | C5 | 0 occurrence | 2 mots de passe et 2 jetons de la recette : 0 fichier ; motifs clé privée/kubeconfig/Bearer/token : 0 | PASS | 25 | ne couvre que les valeurs connues et ces motifs |

## Mesures clés

**Perte d'un Pod (sondes à 250 ms, 35 s, premier succès constaté avant chaque suppression).**

| Essai | Pod supprimé | Sonde interne au Service | Sonde port-forward (hôte) | Retour à 2/2 |
| --- | --- | --- | --- | --- |
| 1 | celui du port-forward | **0 échec / 420 requêtes** | 123/138 échecs par route : tunnel mort (`lost connection to pod`, 1 `UND_ERR_SOCKET` puis `ECONNREFUSED`) jusqu'à la fin | 5,2 s |
| 2 | l'autre Pod | **0 / 420** | **0 / 420** : tunnel intact | 5,0 s |
| 3 | celui du port-forward | **0 / 420** | 121/138 échecs par route, tunnel mort | 5,0 s |

EndpointSlices (essai 1) : la victime passe `ready=false terminating=true` puis disparaît environ 0,4 s après la demande. Le remplaçant apparaît `ready=false` à +2,9 s, puis `ready=true` à +5 s. Le survivant garde son UID et 0 redémarrage. Lecture : via le Service, les trois suppressions n'ont produit aucune erreur visible. La rupture du port-forward est un **artefact de l'outil** et non une indisponibilité du jeu. Trois essais ne garantissent pas l'absence de course entre le retrait de l'endpoint et SIGTERM. Aucun `preStop` n'a été ajouté.

**Suppression du Pod DB (StatefulSet).** Le remplaçant est créé 0,85 s après la demande, une fois l'ancien disparu (jamais deux Pods). La base est prête en ~4 s, les applications en ~5,3 s. Pendant cette fenêtre, la sonde Service a relevé : `/readyz` 10 échecs (8 × 503), route de jeu 10 échecs (**9 × HTTP 500** pendant ~5 s), `/healthz` 1 échec. Les 500 viennent de requêtes reçues par les applications avant que la readiness (2 s × 2) ne les retire du Service. Le jeu affiche alors une erreur, sans perte de données (verify 7/7).

**Arrêt prolongé de la base.**
- Base disparue 1 s après `scale 0` ; les applications sont non prêtes 3,5 s plus tard.
- Pendant 50 s, chaque Pod répond `/healthz` 200 et `/readyz` 503, et le Service n'a **0 endpoint prêt**.
- **0 redémarrage** malgré une panne plus longue que la fenêtre de liveness. Seuls des événements de readiness apparaissent (17 et 19 échecs `503`, plus 2 délais dépassés).
- Reprise : base prête 3,5 s après `scale 1`, applications 1,2 s plus tard. Nouveau Pod DB, même PVC et même PV.
- Sonde Service : route de jeu indisponible pendant 53,5 s (8 × 500, 2 délais dépassés, 16 `ECONNREFUSED` quand plus aucun endpoint n'est prêt). `/healthz` a encore réussi par intermittence via le Service (17 échecs seulement), car les connexions keep-alive déjà établies survivent au retrait des endpoints : un comportement de kube-proxy, pas de l'application.

## Décisions et motivation

1. **PostgreSQL en StatefulSet (accepté par le formateur).** `Recreate` ne s'applique qu'aux rollouts. Lors d'une suppression ou d'une éviction, le ReplicaSet crée le remplaçant sans attendre la fin de l'ancien. La démonstration 21 (namespace jetable) le montre : pendant ~20 s, deux Pods `demo-recreate` sont `Running`, l'ancien en arrêt et le nouveau prêt. Un volume RWO pouvant être monté par plusieurs Pods d'un même nœud, cela signifierait deux postgres sur le même répertoire de données. Le StatefulSet n'a jamais dépassé un Pod (démonstration 21 et contrôle 18). La démonstration n'utilise ni volume ni base : le risque de corruption reste une **analyse**, pas une corruption provoquée. Le PVC est autonome (pas de `volumeClaimTemplates`) pour rester visible.
2. **kubectl v1.36 conservé (décision du formateur)**, décalage consigné en limite ; le guide recommande un kubectl à ±1 version mineure du cluster. Aucun binaire supplémentaire n'a été téléchargé.
3. **`--preserve-symlinks-main` (accepté).** Il est documenté dans `pod-outils.yaml` et le guide. L'échec initial est conservé (pilote), puis reproduit comme contrôle négatif à chaque recette (contrôle 6).
4. **Conteneur d'init `attendre-db`** (image postgres par digest, `pg_isready`). Il ne gère que le premier démarrage, la migration exigeant la base. Il ne masque aucune panne ultérieure (contrôle 19).
5. **`DATABASE_URL` construite par Kubernetes** (`$(DB_USER):$(DB_PASSWORD)@…`) à partir de la ConfigMap et du Secret. Le mot de passe n'existe qu'une fois, dans le Secret ; le manifeste ne montre que le gabarit. Le processus reçoit néanmoins l'URL en clair.

## Essais, échecs d'outillage et preuves négatives conservés

| Dossier | Contenu | Statut |
| --- | --- | --- |
| [`logs/pilote/`](logs/pilote/) | pilote exploratoire avant pause, manifestes non commités | Révèle l'**échec silencieux** de `probe.mjs` monté par ConfigMap (trace Service vide, 1ʳᵉ mesure perdue) et la rupture du port-forward. Rien n'y vaut PASS ; voir [`ETAT_PAUSE.md`](ETAT_PAUSE.md) |
| [`logs/recette-essai1-arbre-non-commite/`](logs/recette-essai1-arbre-non-commite/) | 1ʳᵉ exécution complète de `recette.sh`, arbre non commité | 23 PASS, 1 SKIP, **1 FAIL d'outillage** (21) : une ancre YAML réutilisée d'un document à l'autre du manifeste de démonstration (`unknown anchor 'spec'`), donc StatefulSet de démonstration non créé. La partie Deployment montrait déjà 2 Pods simultanés. Corrigé (spécification dupliquée), puis commité dans `0bc4265` |
| [`logs/recette/`](logs/recette/) | **recette finale** depuis `0bc4265` | 24 PASS, 1 SKIP, 0 FAIL |

Les mesures de l'essai 1 concordent avec la recette finale : 0 échec Service sur 3 pertes de Pod, port-forward rompu 2 fois sur 3, 0 redémarrage lors de la panne de base.

## Différence panne de Pod / perte de volume / perte de nœud

| Événement | Démontré | Résultat |
| --- | --- | --- |
| Perte d'un Pod app | oui, 3 fois (15-17) | remplacé en ~5 s ; données et sessions intactes ; 0 erreur via le Service |
| Panne ou recréation du Pod DB | oui, 2 variantes (18-19) | jeu indisponible pendant la panne ; données intactes (même PVC) ; reprise sans redémarrer l'app |
| Perte du volume | oui, **namespace jetable uniquement** (22) | personnage, session et récompense **perdus** (401) ; apps non prêtes jusqu'à leur redémarrage, car le schéma n'est créé qu'au démarrage |
| Perte du nœud | **non** (23, SKIP) | par architecture : plan de contrôle, répliques, base et volume local-path disparaissent ensemble |

**SPOF :** le nœud kind unique, le plan de contrôle, l'instance PostgreSQL et son volume local, le moteur Docker du poste. Deux répliques protègent contre la perte d'un processus, pas d'une machine. Aucune HA multi-nœuds ni aucun SLO mensuel n'est démontré.

## Nettoyage (contrôle 24)

`kind delete cluster --name infal105-lab` a été lancé avec le kubeconfig isolé, puis supprimé. Le volume anonyme du nœud est supprimé. `infal105-registry` est détaché du réseau `kind`, et ce réseau, créé par la recette et vide, a été supprimé. Les ports 18120 à 18129 sont libres, et il ne reste aucun port-forward ni aucune sonde. `infal105-registry` et `infal105-builder` sont restés actifs ; aucune ressource d'un autre lot n'a été touchée. Le `~/.kube/config` de l'utilisateur n'a jamais été modifié par la recette.

## Rebasage sur la convergence et requalification (`6c68cc4`)

Rebasé sur `feat/convergence-mmo-guildops` (`6e579f3`, fusion du lot A). Le seul conflit portait sur `oci/lock.mjs` : `KIND_NODE_IMAGE` y est réintroduit dans la nouvelle structure (`pinned(lock.build_tooling?.kind_node, …)`, validée par le verrou).

Le lot A a identifié des défauts de fiabilité. Voici leur report via `qualification/lib/qa-lib.sh` :

| Défaut | Correction |
| --- | --- |
| Négatif « perte du volume » : `if inv verify …; then KO else OK`, donc **tout** échec passait, y compris une erreur d'outillage (signalé par la revue du lot A) | Contrôle positif préalable (`readyz` 200 du namespace jetable). Ensuite, `rc=1` **et** 401 sur `lecture-profil` et `lecture-inventaire`, et aucune requête sans réponse (`status:0`). |
| Négatif lien symbolique : `! k exec … test -e`, donc un `kubectl exec` en échec passait | `qa_exec_proven`, puis `test -e` avec `rc=1` exigé |
| Absences Kubernetes (`! kubectl get pv/namespace`) : toute erreur valait absence | `absent_k8s` : `NotFound` exigé ; toute autre erreur = aucun verdict |
| `! kind get clusters \| grep`, `! … events \| grep`, `! … uids \| grep` : une commande en échec valait absence | La commande doit réussir avant le `grep` (`kind_has_cluster`, `out_ok`) |
| Préflight et nettoyage par filtres docker | `qa_kit_clean`, `qa_assert_absent infal105-lab` ; volume du nœud : « no such volume » exigé |
| Anti-secret : `grep \| wc -l`, donc `grep` rc=2 valait 0 | `grep` rc≥2 = échec |

Recette rejouée au SHA `6c68cc4` (journaux `logs/requalification-6c68cc4/`) : **24 PASS + 1 SKIP** (perte de nœud, documentée et non injectée). Le préflight a prouvé l'absence initiale et le nettoyage a vérifié qu'il ne restait rien. Pas de dérogation moteur : le cluster kind jetable sert lui-même de moteur isolé.

## Limites

- **Décalage de version de kubectl** : client 1.36 contre serveur 1.27, hors politique ±1. Toutes les opérations ont fonctionné, avec repli de WebSocket vers SPDY visible dans les journaux de port-forward. Non représentatif d'un poste étudiant équipé d'un kubectl conforme.
- kind v0.20.0 / Kubernetes 1.27 : version figée par le kit, plus maintenue en amont.
- Un seul hôte Linux, moteur Docker partagé ; pas de poste CESI, de Windows/WSL2, de Docker Desktop ni de proxy. Image de nœud déjà en cache : la durée de création (37 s) n'inclut pas son téléchargement (~1 min 40 lors du pilote).
- Registre de diffusion non décidé : seul le registre de labo `127.0.0.1:5105` est qualifié. Le miroir containerd est propre à ce registre local.
- kindnet n'applique pas les NetworkPolicy ; le Secret est en clair dans etcd ; un Secret n'est pas un coffre.
- Mesures de sonde sur 3 suppressions et 2 pannes, en boucle locale et sans charge : observations, pas un SLO. Consommation mémoire mesurée au repos.
- La sérialisation des migrations concurrentes est déduite (verrou advisory du code, 0 erreur, 3 tables) ; l'attente sur le verrou n'est pas observée directement.
