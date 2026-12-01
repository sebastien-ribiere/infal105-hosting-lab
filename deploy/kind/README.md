# TP04 — Kubernetes local (kind) avec le véritable MMO GuildOps

**Durée : 165 min (110 min de déploiement et d'objets, 55 min de perte contrôlée et de panne).** Sans Litmus et sans cloud.

**Question du TP :** comment le plan de contrôle remplace-t-il un Pod, que voit réellement un joueur pendant ce remplacement, et que reste-t-il de vulnérable ?

Vous hébergez le jeu (Node 22, Three.js et API, port 8080) et sa base PostgreSQL 17 dans un cluster kind **dédié**. Vous ne modifiez ni le jeu ni ses règles. Vous observez Deployment, ReplicaSet, Pod, Service, EndpointSlice, ConfigMap, Secret, PVC et sondes, puis vous provoquez **une seule** perte de Pod et une panne de base contrôlée.

Recette de qualification de ce guide : [`qualification/lot-c/RAPPORT.md`](../../qualification/lot-c/RAPPORT.md).

## Architecture

```
navigateur ──(kubectl port-forward 127.0.0.1:18120)──▶ un Pod app (tunnel API server)
client interne ──▶ Service guildops-app (ClusterIP :8080) ──▶ Pods PRÊTS
                                     Deployment guildops-app ─▶ ReplicaSet ─▶ 2 Pods app (Node 22)
                                                         │  DATABASE_URL = ConfigMap + Secret
                                     Service guildops-db (ClusterIP :5432, privé)
                                                         │
                                     StatefulSet guildops-db ─▶ Pod guildops-db-0 ─▶ PVC guildops-db-data (1 Gi, RWO)
Pod guildops-outils (client du labo) : sonde HTTP et pilote d'invariant DANS le réseau du cluster
```

Tout tient sur **un seul nœud** (un conteneur Docker). Aucun port applicatif n'est publié : seul l'API server de kind écoute, sur `127.0.0.1:18129`.

## Fichiers

| Fichier | Rôle |
| --- | --- |
| `kind-config.yaml` | cluster `infal105-lab`, nœud figé par digest, API sur le loopback, miroir de registre |
| `namespace.yaml` | namespace `infal105`, Pod Security « restricted » |
| `secret.exemple.yaml` | **modèle sans valeur** : le Secret se crée par commande |
| `manifests/10-config.yaml` | ConfigMap non sensible (hôte, port, base, utilisateur) |
| `manifests/20-db.yaml` | PVC, Service privé, StatefulSet PostgreSQL |
| `manifests/30-app.yaml` | Deployment à 2 répliques et Service de l'application |
| `outils/pod-outils.yaml` | Pod client : sonde et invariant depuis le cluster |
| `outils/synthese-sonde.mjs` | résumé d'une trace CSV de sonde (fenêtres d'indisponibilité) |
| `outils/demo-recreate-vs-statefulset.yaml` | démonstration formateur, namespace jetable uniquement |
| `recette.sh` | recette automatisée (formateur) |

Images : toutes figées par digest dans [`guildops.lock.json`](../../guildops.lock.json). L'application est l'artefact qualifié du lot A (révision `a`, `127.0.0.1:5105/infal105/guildops-mmo@sha256:da0932d9…4978`), PostgreSQL `postgres:17-bookworm@sha256:1eff563f…50d7`. Aucune image locale, aucun tag flottant.

## 0. Préflight (10 min)

Versions qualifiées : kind **v0.20.0**, nœud `kindest/node:v1.27.3` (Kubernetes v1.27.3), Docker Engine 29, Node 22, Chrome.

**kubectl doit rester à une version mineure de celle du cluster** (1.26, 1.27 ou 1.28 ici, voir la [politique de décalage de version](https://kubernetes.io/releases/version-skew-policy/#kubectl)). La qualification a utilisé kubectl v1.36 : il fonctionne, mais hors politique de compatibilité (avertissement de `kubectl version`, repli de WebSocket vers SPDY pour `exec` et `port-forward`). Pour la séance, utiliser un client compatible préparé par le formateur ; le client plus récent de la recette n'est pas le prérequis étudiant.

```bash
docker version --format '{{.Server.Version}}'
kind version                                   # v0.20.0 attendu
kubectl version --client
kind get clusters                              # infal105-lab ne doit PAS apparaître
for p in $(seq 18120 18129); do ss -ltn "sport = :$p" | grep -q LISTEN && echo "port $p occupé"; done
```

Si `infal105-lab` existe déjà : **arrêter**, il ne vous appartient peut-être pas. Ne jamais supprimer un cluster sans accord.

Il vous faut aussi :
- le checkout du jeu au SHA épinglé, pour les scripts de mesure (`docs/DEMARRAGE_MMO.md`) ; dans `work/mmo-GuildOps` depuis la racine du kit ;
- le registre de labo `infal105-registry` (127.0.0.1:5105) contenant l'artefact, préparé selon [`oci/README.md`](../../oci/README.md) § 1. Tant qu'aucun registre de diffusion n'est approuvé, c'est la seule source qualifiée de l'image.

## 1. Créer le cluster dédié (15 min)

```bash
mkdir -p work/kind-tp04 && chmod 700 work/kind-tp04
export KUBECONFIG="$PWD/work/kind-tp04/kubeconfig"
# Si ce fichier existe déjà ou si le cluster existe, arrêter et prévenir le formateur.
kind create cluster --name infal105-lab --config deploy/kind/kind-config.yaml --kubeconfig "$KUBECONFIG"
kubectl --context kind-infal105-lab -n infal105 get nodes -o wide
docker port infal105-lab-control-plane        # attendu : 6443/tcp -> 127.0.0.1:18129, rien d'autre
```

Dans le nœud, « 127.0.0.1:5105 » désigne le nœud lui-même, pas votre poste. On indique donc à containerd d'aller chercher ce registre dans le conteneur `infal105-registry`, rattaché au réseau Docker `kind`. Les manifestes gardent la référence exacte du verrou.

```bash
D=/etc/containerd/certs.d/127.0.0.1:5105
docker exec infal105-lab-control-plane mkdir -p "$D"
printf '[host."http://infal105-registry:5000"]\n  capabilities = ["pull", "resolve"]\n' \
  | docker exec -i infal105-lab-control-plane cp /dev/stdin "$D/hosts.toml"
docker network connect kind infal105-registry
# Ne détacher ce registre au nettoyage que si vous avez réalisé ce rattachement.
```

Dans chaque nouveau terminal, revenir à la racine du kit et réexporter `KUBECONFIG="$PWD/work/kind-tp04/kubeconfig"`. **Dans toutes les commandes**, passez `--context kind-infal105-lab` et `-n infal105` : vous ne touchez jamais un autre cluster ni un autre namespace par accident.

## 2. Namespace, configuration et Secret (10 min)

```bash
kubectl --context kind-infal105-lab -n infal105 apply -f deploy/kind/namespace.yaml
kubectl --context kind-infal105-lab -n infal105 create secret generic guildops-db \
  --from-literal=POSTGRES_PASSWORD="$(openssl rand -hex 16)"
kubectl --context kind-infal105-lab -n infal105 apply -f deploy/kind/manifests/10-config.yaml
kubectl --context kind-infal105-lab -n infal105 describe secret guildops-db     # tailles, pas de valeur
```

- La **ConfigMap** porte ce qui n'est pas sensible ; le **Secret** porte uniquement le mot de passe. L'application reçoit `DATABASE_URL` construite par Kubernetes à partir des deux (`$(DB_USER):$(DB_PASSWORD)@…` dans `30-app.yaml`) : le manifeste ne montre que le gabarit. Le mot de passe doit être compatible URL, d'où le format hexadécimal.
- **Un Secret n'est pas un coffre.** La valeur est seulement encodée en base64 : toute personne autorisée à lire les Secrets du namespace la lit, l'administrateur du cluster aussi, et le processus la reçoit en clair dans son environnement. Ne jamais versionner un Secret rempli (`secret.exemple.yaml` reste vide).

## 3. Base de données : PVC, Service privé, StatefulSet (15 min)

```bash
kubectl --context kind-infal105-lab -n infal105 apply -f deploy/kind/manifests/20-db.yaml
kubectl --context kind-infal105-lab -n infal105 rollout status statefulset/guildops-db --timeout=240s
kubectl --context kind-infal105-lab -n infal105 get pvc,pv,statefulset,pods,svc -o wide
```

Attendu : PVC `Bound` (la classe `standard` de kind attend le premier Pod consommateur), `guildops-db-0` prêt, Service `guildops-db` en `ClusterIP` sans `nodePort`.

**Pourquoi un StatefulSet et pas un Deployment `strategy: Recreate` ?** `Recreate` ne s'applique qu'aux **mises à jour** (rollouts). Lorsqu'un Pod est supprimé ou évincé, le ReplicaSet d'un Deployment crée son remplaçant **sans attendre** la fin de l'ancien. Un volume `ReadWriteOnce` peut être monté par plusieurs Pods d'un même nœud : deux postgres écriraient alors dans le même répertoire de données. Le StatefulSet garantit au plus un Pod `guildops-db-0` : le remplaçant n'est créé qu'après la disparition complète de l'ancien. La recette le vérifie dans un namespace jetable (`outils/demo-recreate-vs-statefulset.yaml`). Le PVC reste un objet autonome, visible et indépendant du StatefulSet. **Ce n'est pas de la haute disponibilité** : une instance, un volume, un nœud.

## 4. Application : Deployment, ReplicaSet, Pods, Service (25 min)

```bash
kubectl --context kind-infal105-lab -n infal105 apply -f deploy/kind/manifests/30-app.yaml
kubectl --context kind-infal105-lab -n infal105 rollout status deployment/guildops-app --timeout=240s
kubectl --context kind-infal105-lab -n infal105 get deployment,replicaset,pods -l app.kubernetes.io/component=app -o wide --show-labels
kubectl --context kind-infal105-lab -n infal105 describe deployment guildops-app
kubectl --context kind-infal105-lab -n infal105 get endpointslices -l kubernetes.io/service-name=guildops-app -o wide
```

À dessiner : Deployment → ReplicaSet → 2 Pods, et à côté le Service qui sélectionne les Pods **prêts** par leurs labels. Les EndpointSlices listent les adresses retenues.

Les deux répliques démarrent en même temps sur une base neuve. Chacune applique la migration `001` sous un verrou PostgreSQL (`pg_advisory_xact_lock`) : relevez les journaux (`kubectl … logs <pod> -c app`) et le nombre de tables.

| Sonde | Chemin | Rôle | Conséquence d'un échec |
| --- | --- | --- | --- |
| startup | `/healthz` | laisse 60 s au démarrage (migration comprise) | redémarrage si le serveur n'écoute jamais |
| readiness | `/readyz` | interroge PostgreSQL | **retrait du Service**, sans redémarrage |
| liveness | `/healthz` | ne dépend PAS de la base | redémarrage d'un processus bloqué |

Pourquoi la liveness ne teste pas la base : si PostgreSQL tombe, redémarrer les deux applications ne répare rien et ajoute une panne. Le conteneur d'init `attendre-db` ne sert qu'au **premier** démarrage. Sans lui, le serveur échoue sur sa migration et part en `CrashLoopBackOff`.

Requests/limits : app 100m/96 Mi demandés, 500m/256 Mi maximum ; base 100m/256 Mi, 1 CPU/512 Mi. La recette relève la consommation réelle dans les cgroups (`/sys/fs/cgroup/memory.current`). Pool de connexions : 10 au plus par réplique (`max_connections` PostgreSQL : 100).

## 5. Accès local et parcours navigateur (15 min)

```bash
kubectl --context kind-infal105-lab -n infal105 port-forward --address 127.0.0.1 svc/guildops-app 18120:8080
```

Ouvrir http://localhost:18120, créer un aventurier fictif, terminer « Bienvenue à la guilde », vérifier `badge-guilde × 1`, recharger. Variante automatisée réservée au formateur (dépendances de test installées, dossier de travail dédié) :

```bash
E2E_URL=http://127.0.0.1:18120 node work/mmo-GuildOps/tests/e2e/browser.mjs                  # 3D
E2E_URL=http://127.0.0.1:18120 E2E_RENDERER=2d node work/mmo-GuildOps/tests/e2e/browser.mjs  # 2D
```

**Un port-forward vers un Service n'utilise pas le Service.** kubectl choisit **un** Pod au démarrage et tunnelise vers lui via l'API server (`-v=6` affiche lequel). Si ce Pod disparaît, le tunnel meurt (`lost connection to pod`), même si le Service fonctionne toujours. C'est un artefact de l'outil, à mesurer à part.

## 6. Client du labo : sonde interne et invariant (20 min)

Les scripts de mesure ne sont pas dans l'image : on les monte dans un Pod client à partir des fichiers sources.

```bash
kubectl --context kind-infal105-lab -n infal105 create configmap guildops-outils \
  --from-file=probe.mjs=work/mmo-GuildOps/scripts/probe.mjs --from-file=common.mjs=work/mmo-GuildOps/scripts/lib/common.mjs \
  --from-file=invariant.mjs=qualification/lib/invariant.mjs
kubectl --context kind-infal105-lab -n infal105 apply -f deploy/kind/outils/pod-outils.yaml
kubectl --context kind-infal105-lab -n infal105 wait --for=condition=Ready pod/guildops-outils --timeout=120s
```

> **Piège constaté :** une ConfigMap montée expose des liens symboliques. `probe.mjs` lancé tel quel se termine **sans rien faire, code 0, sans CSV**. Toujours ajouter `--preserve-symlinks-main`.

Accès **par Pod** (IP de Pod, pas le Service), puis invariant métier commun : personnage créé par une réplique, relu et rejoué par l'autre, et deux appels simultanés de même clé sur deux répliques distinctes. Le jeton reste dans `/work` du Pod client (mode 0600) et n'est jamais affiché.

```bash
K="kubectl --context kind-infal105-lab -n infal105"
$K get pods -l app.kubernetes.io/component=app -o wide              # relever IP1 et IP2
$K exec guildops-outils -- node /outils/invariant.mjs setup  --target r1=http://IP1:8080 --state /work/inv.json
$K exec guildops-outils -- node /outils/invariant.mjs verify --target r1=http://IP1:8080 --target r2=http://IP2:8080 --state /work/inv.json
$K exec guildops-outils -- node /outils/invariant.mjs concurrent --target r1=http://IP1:8080 --target r2=http://IP2:8080
```

## 7. Perte contrôlée d'UN Pod (25 min)

1. Lancer la sonde **interne au Service** avant toute action et attendre son premier succès. En parallèle, sonder le chemin port-forward depuis votre poste pour le **mesurer séparément** :

```bash
$K exec guildops-outils -- node --preserve-symlinks-main /outils/probe.mjs \
  --base http://guildops-app:8080 --interval-ms 250 --duration-s 60 --out /work/perte.csv &
node work/mmo-GuildOps/scripts/probe.mjs --base http://127.0.0.1:18120 --interval-ms 250 --duration-s 60 --out work/kind-tp04/perte-port-forward.csv &
```

2. Choisir **un seul** Pod par son nom, vérifier son label, noter les UID, puis supprimer ce Pod seulement. Ne jamais supprimer par label (`-l`) : cela viserait tous les Pods.

```bash
$K get pods -l app.kubernetes.io/component=app -o custom-columns=NOM:.metadata.name,UID:.metadata.uid,IP:.status.podIP
POD_APP='REMPLACER_PAR_UN_NOM'          # copier un nom affiché
$K get pod "$POD_APP" --show-labels     # component=app attendu ; sinon s'arrêter
$K delete pod "$POD_APP"
$K get pods -l app.kubernetes.io/component=app -o custom-columns=NOM:.metadata.name,UID:.metadata.uid,IP:.status.podIP -w
```

3. Relever : nouvel UID, survivant inchangé, EndpointSlices (le Pod supprimé passe `terminating`, puis le remplaçant `ready`), événements (`$K get events --sort-by=.lastTimestamp`), retour à 2/2, et rejouer l'invariant `verify` sur les deux Pods actuels **avec le même jeton**.
4. Résumer les traces : `$K exec guildops-outils -- cat /work/perte.csv > work/kind-tp04/perte-service.csv`, puis `node deploy/kind/outils/synthese-sonde.mjs work/kind-tp04/perte-service.csv`. Comparer avec la trace du port-forward. Un essai sans erreur ne garantit pas un SLO : il y a une course entre le retrait de l'endpoint et l'arrêt du processus.

## 8. Panne de la base, volume conservé (20 min)

```bash
$K scale statefulset/guildops-db --replicas=0        # arrêt ; le PVC n'est pas touché
$K get pods -l app.kubernetes.io/component=app -w     # READY 0/1 en quelques secondes, RESTARTS inchangé
$K exec guildops-outils -- node -e "fetch('http://IP1:8080/healthz').then(r=>console.log(r.status))"  # 200
$K exec guildops-outils -- node -e "fetch('http://IP1:8080/readyz').then(r=>console.log(r.status))"   # 503
# attendre plus de 30 s (fenêtre de liveness) : aucun redémarrage ne doit apparaître
$K scale statefulset/guildops-db --replicas=1
$K rollout status statefulset/guildops-db
```

Attendu : pendant la panne, les Pods restent vivants mais sortent du Service (0 endpoint prêt) et le jeu est indisponible. À la reprise, nouveau Pod `guildops-db-0`, même PVC et même volume. Session et récompense sont retrouvées (`invariant.mjs verify`, même jeton). Variante : `$K delete pod guildops-db-0` montre la recréation automatique par le StatefulSet, sans chevauchement.

## 9. Pod, volume, nœud : ce qui survit (synthèse intégrée aux §§ 7–8, sans temps supplémentaire)

| Événement | Ce qui est perdu | Ce qui survit | Qui répare |
| --- | --- | --- | --- |
| Perte d'un Pod app | un processus, ses requêtes en cours, ses métriques | données, sessions (en base), autre réplique | ReplicaSet, automatiquement |
| Panne / recréation du Pod DB | disponibilité du jeu pendant la panne | données (PVC conservé) | StatefulSet ; les apps redeviennent prêtes seules |
| **Perte du volume** | **toutes les données** : personnages, sessions, récompenses | rien, sauf une sauvegarde externe | restauration (TP08) ; et les apps restent non prêtes, car le schéma n'est créé qu'au démarrage, jusqu'à leur redémarrage |
| **Perte du nœud** | plan de contrôle, toutes les répliques, base **et** volume local-path (stocké dans le nœud) | rien | reconstruction déclarative du cluster + restauration |

La perte de volume n'est **jamais** provoquée dans le socle : la recette la démontre dans un namespace jetable (`infal105-jetable`). Le pilote d'invariant **doit** alors échouer (session inconnue). La perte du nœud n'est pas injectée : avec un seul nœud, c'est la perte du cluster entier.

**Points uniques de défaillance (SPOF) :** le nœud kind, le plan de contrôle mono-instance, l'instance PostgreSQL et son volume local au nœud, et votre poste (Docker). Deux répliques app protègent contre la perte d'un **processus**, pas d'une machine. Rien ici ne démontre une haute disponibilité multi-nœuds ni un SLO mensuel.

## 10. Nettoyage (10 min)

Les données du labo sont fictives. Si vous devez les garder, faites une sauvegarde (`pg_dump`, procédure du TP08) **avant** de supprimer le cluster.

```bash
# Ctrl+C sur le port-forward et les sondes
kind delete cluster --name infal105-lab --kubeconfig "$KUBECONFIG"
# Détacher uniquement si vous avez connecté le registre pendant ce TP et si personne d'autre ne l'utilise.
docker network disconnect kind infal105-registry
docker network inspect kind -f '{{len .Containers}}'   # 0 et réseau créé par vous : docker network rm kind
kind get clusters ; docker ps -a --filter label=io.x-k8s.kind.cluster=infal105-lab
```

Ne supprimez pas le registre de labo s'il sert à d'autres TP. N'utilisez jamais `docker system/volume/network prune` sur un moteur partagé.

## Recette automatisée (formateur)

```bash
deploy/kind/recette.sh work/mmo-GuildOps [dossier_de_sortie]
```

Elle crée un cluster neuf avec un **kubeconfig isolé** (`qualification/lot-c/work/`, votre `~/.kube/config` n'est pas modifié), puis enchaîne :
- CA-C1 à CA-C5 ;
- trois pertes de Pod : Pod du port-forward, autre Pod, Pod du port-forward ;
- les deux pannes de base ;
- les démonstrations jetables ;
- le nettoyage vérifié et un contrôle anti-secret des journaux.

Résultats dans `results.tsv`, un journal par contrôle.

## Limites

- Un seul nœud, un moteur Docker de poste : pas de HA, pas de mesure de capacité.
- kind v0.20.0 / Kubernetes 1.27 (fin de support amont) : choix figé par le kit ; kubectl de la qualification hors tolérance de version.
- kindnet n'applique pas les NetworkPolicy : l'isolation réseau entre Pods n'est pas démontrée.
- Le Secret est en clair dans etcd (pas de chiffrement au repos configuré dans kind).
- Les mesures de sonde portent sur quelques suppressions, en boucle locale : ce sont des observations, pas un SLO.
