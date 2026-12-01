# Lot C — TP04 kind : état à la mise en pause (30/11/2026, ~15:27 UTC)

> **Historique.** La pause a été levée le jour même ; décisions du formateur appliquées : StatefulSet accepté, kubectl v1.36 conservé (limite consignée), contournement `--preserve-symlinks-main` accepté. L'état courant et les résultats de recette sont dans [`RAPPORT.md`](RAPPORT.md). Ce document est conservé tel qu'écrit à la pause.

**Statut : INACHEVÉ, mis en pause à la demande de l'utilisateur. Aucune recette CA-C1 à CA-C5 n'a été exécutée.** Les seules exécutions sont un **pilote exploratoire** sur un cluster jetable, détruit depuis. Le pilote n'est pas une qualification : aucun résultat ci-dessous ne vaut PASS. Issue #7, branche `feat/lot-c-kind` (issue du lot A, `d8f5379`). Aucune PR.

## 1. Livré dans ce commit (non qualifié par une recette)

| Fichier | Contenu |
| --- | --- |
| `deploy/kind/kind-config.yaml` | cluster `infal105-lab`, un nœud, image de nœud par digest, API server sur `127.0.0.1:18129`, aucun `extraPortMappings`, `config_path` containerd pour le miroir du registre de labo |
| `deploy/kind/namespace.yaml` | namespace `infal105`, Pod Security Admission `restricted` (appliquée) |
| `deploy/kind/secret.exemple.yaml` | modèle de Secret **sans valeur**, à ne pas appliquer ; création par commande ; rappel Secret ≠ coffre |
| `deploy/kind/manifests/10-config.yaml` | ConfigMap non sensible (hôte, port, base, utilisateur) |
| `deploy/kind/manifests/20-db.yaml` | PVC 1 Gi RWO autonome, Service ClusterIP privé, **StatefulSet** PostgreSQL 17 à 1 réplique (uid 999, startup/readiness/liveness `pg_isready`, requests/limits) |
| `deploy/kind/manifests/30-app.yaml` | Deployment `guildops-app` 2 répliques (image révision a par digest), initContainer d'attente de la base, startup `/healthz`, readiness `/readyz`, liveness `/healthz`, requests/limits, rootfs en lecture seule, `DATABASE_URL` construite par `$(VAR)` depuis ConfigMap + Secret ; Service ClusterIP 8080 |
| `deploy/kind/outils/pod-outils.yaml` | Pod client (image MMO pour Node 22) montant sonde/pilote depuis une ConfigMap créée par commande |
| `deploy/kind/outils/synthese-sonde.mjs` | synthèse d'une trace CSV de `scripts/probe.mjs` (comptes, fenêtres d'indisponibilité), sans verdict |
| `guildops.lock.json`, `oci/lock.mjs` | ajout `build_tooling.kind_node` (`kindest/node:v1.27.3@sha256:3966ac76…ba72`, amd64 `sha256:9dd3392d…2dde`, vérifié par `docker buildx imagetools inspect`) et export `KIND_NODE_IMAGE` |
| `qualification/lot-c/logs/pilote/` | traces du pilote (chemins remplacés par `<racine>`) |

**Non écrits** : `deploy/kind/README.md` (guide TP04), `deploy/kind/recette.sh`, `qualification/lot-c/RAPPORT.md`.

## 2. Décision structurante à valider : StatefulSet plutôt que Deployment `Recreate`

`Recreate` ne s'applique qu'aux rollouts. Lors d'un `kubectl delete pod` ou d'une éviction, le ReplicaSet d'un Deployment crée le remplaçant sans attendre la fin de l'ancien Pod : deux postgres pourraient ouvrir le même volume RWO sur le même nœud (contraire au contrat « pas de concurrence de deux postgres sur le même volume »). Le StatefulSet garantit au plus un `guildops-db-0`. Choix motivé dans `20-db.yaml`, **non démontré expérimentalement** (démonstration prévue dans un namespace jetable). À arbitrer par le formateur.

## 3. Exécuté pendant le pilote (cluster jetable `infal105-lab`, kubeconfig isolé, détruit)

Environnement : kind v0.20.0, nœud `kindest/node:v1.27.3` par digest (Kubernetes v1.27.3, containerd 1.7.1), kubectl **v1.36.0** client, Docker 29.9.3, Node 22.22.1, Chrome de l'hôte. SHA source `5366851` (checkout lecture seule) ; manifestes non commités à ce moment (arbre de travail).

| Observation pilote | Résultat brut | Trace |
| --- | --- | --- |
| Création du cluster, contexte explicite, API sur 127.0.0.1:18129 seulement | OK (97 s, image de nœud tirée à froid) | — |
| Tirage de l'image MMO **par digest** via le miroir containerd → `infal105-registry` sur le réseau `kind` | OK ; `imageID` des Pods = `127.0.0.1:5105/infal105/guildops-mmo@sha256:da0932d9…4978` | — |
| PVC Bound, base prête (uid 999 sous PSA restricted) | OK | — |
| App 2/2 sur base neuve, deux conteneurs démarrés la même seconde, 0 redémarrage, 2 endpoints prêts | OK (résolution d'une seconde seulement) | — |
| Invariant commun (setup / verify sur 2 IP de Pod / concurrent) depuis le Pod client | PASS / PASS 7/7 / PASS 5/5 | — |
| Navigateur 3D et 2D via `port-forward` 127.0.0.1:18120 (`browser.mjs` sans `--compose`) | PASS / PASS | `captures-e2e/` |
| Perte d'un Pod n° 1 (cible du port-forward) | sonde Service **non exécutée : échec d'outillage** (voir § 4) ; port-forward rompu (`lost connection to pod`), 79/90 échecs par sonde jusqu'à la fin | `01-`, `02-` |
| Perte d'un Pod n° 2 (cible du port-forward), sonde 250 ms | **Service : 0 échec sur 480 requêtes** ; port-forward : 133/158 échecs par sonde (tunnel mort) ; remplacement 2/2 environ 5 s après le lancement de la suppression | `03-` |
| Panne DB : StatefulSet à 0 pendant ~43 s puis 1, PVC conservé | apps `Ready=False` en < 5 s, 0 endpoint prêt, IP de Pod : `/healthz` 200, `/readyz` 503, `guildops_storage_ready 0` ; **0 redémarrage** (liveness non déclenchée) ; base prête 3,6 s après `scale 1`, apps prêtes 1,8 s plus tard ; même PVC (UID et PV), nouveau Pod DB (UID changé) ; invariant verify après reprise : PASS 7/7 (même jeton, badge = 1) | `04-` |
| Nettoyage | cluster supprimé, volume anonyme du nœud supprimé, registre déconnecté de `kind`, réseau `kind` (créé par ce lot, vide) supprimé, aucun port 18120-18129 en écoute, aucun port-forward/sonde | `05-nettoyage.log` |

Lecture du § panne DB à confirmer en recette : via le Service, `/healthz` a encore réussi par intermittence alors que les deux Pods étaient retirés des endpoints, très probablement par réutilisation de connexions keep-alive déjà établies (kube-proxy n'agit que sur les nouvelles connexions). Ce n'est pas un défaut de l'application ; à documenter.

## 4. Échecs et écarts constatés

1. **Échec d'outillage (sonde)** : une ConfigMap montée expose des liens symboliques ; `scripts/probe.mjs` compare `argv[1]` et `import.meta.url` et se termine **sans rien faire, code 0, sans CSV**. Contournement réversible sans toucher au jeu : `node --preserve-symlinks-main /outils/probe.mjs …` (documenté dans `pod-outils.yaml`). La première mesure de perte de Pod a donc été perdue côté Service (conservée comme preuve négative d'outillage).
2. **Écart de version kubectl** : client v1.36 contre serveur v1.27, hors de la tolérance ±1 version mineure (avertissement de kubectl). Toutes les commandes du pilote ont fonctionné (apply, wait, rollout, exec, port-forward, EndpointSlices). À arbitrer : recette avec ce client (limite documentée) ou kubectl v1.26–1.28 dédié vérifié par empreinte.
3. **Échantillon unique** : 0 erreur Service sur une seule suppression mesurée ; ne prouve pas l'absence de course entre retrait de l'endpoint et SIGTERM. Pas de `preStop` ajouté à ce stade.
4. Le registre `infal105-registry` n'est plus attaché qu'au réseau `bridge` à la fin : ce lot n'a déconnecté que le réseau `kind` (son attachement au réseau du lot B relève de l'autre agent).

## 5. Prochaines étapes (prévues, non exécutées)

1. Écrire `deploy/kind/README.md` (préflight, déploiement, vérifications, perte d'un Pod, panne DB, différence panne Pod / perte volume / perte nœud, SPOF, nettoyage) et `deploy/kind/recette.sh` (modèle `step`/`results.tsv` du lot A, kubeconfig isolé, `--context kind-infal105-lab -n infal105` partout, préflight : cluster absent, ports libres, cohérence manifestes ↔ verrou).
2. Committer l'outillage, puis exécuter la **recette finale depuis ce commit** : CA-C1 (cluster, PVC, 2/2, EndpointSlices, port-forward, navigateur 3D/2D) ; CA-C2 (accès par IP de Pod, invariant, démarrage simultané avec horodatage `/metrics` à la milliseconde, connexions `pg_stat_activity`, journaux postgres sans ERROR) ; CA-C3 (Pod choisi par nom et label vérifié, UID avant/après, EndpointSlices, événements, sonde Service et sonde port-forward séparées, invariant après remplacement) ; CA-C4 (suppression du Pod DB avec trace montrant l'absence de chevauchement, arrêt prolongé > fenêtre de liveness, restarts, PVC ; perte de volume **uniquement** dans un namespace jetable `infal105-jetable`, contrôle négatif attendu ; perte du nœud documentée) ; CA-C5 (nettoyage complet vérifié) ; grep anti-secret des journaux.
3. Rédiger `qualification/lot-c/RAPPORT.md` (SHA source, SHA infra, digests, versions, attendu/observé, PASS/FAIL/SKIP, limites), committer les preuves, pousser `feat/lot-c-kind`. Pas de PR.

Ressources de labo laissées en place, non créées par ce lot : `infal105-registry`, `infal105-builder`.
