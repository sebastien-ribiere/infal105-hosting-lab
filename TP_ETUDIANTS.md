# INFAL105 — Cahier de travaux pratiques

**GuildOps Hosting Lab | Version étudiant | 24 novembre 2026**

**Support de cours :** *Stratégie d'hébergement d'un applicatif* · 3 jours, 21 h.

Ce laboratoire utilise une **API Web de test indépendante** du jeu Godot/C# hors ligne GuildOps. Tous les noms, scores, charges et coûts du scénario sont fictifs. Le but est de produire des **preuves de fonctionnement et de décision**, pas de publier le véritable jeu.

**Sécurité des séances :** aucun compte bancaire personnel, aucune donnée réelle, aucun secret dans un dépôt ou une capture. Ne déployer dans le cloud qu'après validation des droits, de la région et du coût par le formateur. Les images, clusters et bases de données de ce kit sont **jetables**. Tous les tests destructifs se font exclusivement sur ce laboratoire.

## Votre mission : héberger le Grand Tournoi GuildOps

Castor & Chimères prépare le Grand Tournoi. Le studio vous demande de recommander une stratégie d'hébergement pour le service d'inscription et de suivi des scores, sur un horizon de **36 mois**. Vous jouez le rôle de l'équipe chargée de conseiller le studio. L'API du laboratoire permet d'expérimenter certains choix techniques ; elle ne représente ni le jeu réel ni un service prêt pour la production.

### Ce que le studio annonce

| Donnée | Hypothèse du scénario |
| --- | --- |
| Joueurs inscrits | 2 000 |
| Trafic habituel | 20 requêtes/s |
| Pic de trafic | 200 requêtes/s |
| Disponibilité cible | 99,9 % par mois |
| RPO (perte de données maximale acceptable) | 15 min |
| RTO (durée cible de reprise) | 2 h |
| Plafond de coût | TCO sur 36 mois divisé par 36 : 1 500 € HT/mois maximum |

Ces valeurs sont des hypothèses pédagogiques, pas des mesures du laboratoire. Le studio n'a pas encore précisé toutes ses exigences. Il vous appartient de repérer les informations manquantes, de proposer des critères vérifiables et de signaler ce qui ne peut pas être démontré dans le laboratoire.

### Atelier — Le client impossible (J1, avant TP01)

À réaliser en binôme ou en équipe, pendant l'apport guidé « qualifier le besoin avant de choisir ». Ne choisissez pas encore de fournisseur ni de technologie.

1. Reformulez le besoin du studio : quels usages et quelles données faut-il protéger ?
2. Distinguez les contraintes impératives, les préférences et les hypothèses à valider. Quelles informations manquent pour interpréter les objectifs de trafic, de disponibilité, de RPO, de RTO et de coût ?
3. Proposez des critères éliminatoires et, pour chaque critère retenu, une méthode de vérification. Repérez les éventuelles tensions entre les objectifs sans supposer qu'elles sont déjà résolues.
4. Préparez trois questions prioritaires à poser au studio (joué par le formateur). Consignez ses réponses et les inconnues qui subsistent.

**Livrable :** une fiche de besoins vérifiables, les hypothèses à mesurer, les critères éliminatoires proposés et les trois questions. Utilisez cette fiche comme point de départ du dossier final.

| Exigence / besoin | Impératif, préférence ou hypothèse | Critère de réussite | Vérification prévue | Inconnue / question au studio |
| --- | --- | --- | --- | --- |
| À compléter | | | | |

**Critère de réussite :** les exigences sont explicites, reliées à des preuves possibles et distinguées des hypothèses ; aucun fournisseur n'est retenu à ce stade. Une exigence non vérifiable doit rester signalée comme telle.

### Comment les TP alimentent votre recommandation

Conservez la même fiche de besoins pendant les trois jours. À chaque exercice, notez ce que vos observations changent dans votre compréhension des exigences du studio.

| Travaux | Question de stratégie à éclairer |
| --- | --- |
| TP00 à TP02 | Savons-nous exécuter le service, conserver ses données et identifier ses protections et limites ? |
| TP03 et TP04 | Quels incidents l'orchestration peut-elle absorber ? Quels points uniques de panne subsistent ? |
| TP05 et TP06 (optionnel) | Quelles offres et quelles ressources sont réellement accessibles, à quel coût et sous quelles contraintes ? |
| TP07 | Qui exploite le service et comment le reconstruire, le surveiller et le supprimer ? |
| TP08 | Que pouvons-nous restaurer et quelles preuves manquent pour apprécier les objectifs RPO/RTO ? |

Pour chaque observation utile, notez : **exigence concernée / hypothèse / manipulation ou source / résultat / limite / conséquence sur la décision**. Marquez explicitement les tests non réalisés. La recommandation finale s'appuiera sur ce dossier cumulatif ; une preuve locale ne garantit pas la tenue des objectifs en production.

## Comment utiliser ce cahier

Pour chaque TP, le parcours est le même : **repérer les fichiers → lire la notion utile → prédire le résultat → exécuter → conserver une preuve**. Les commandes servent à vérifier une hypothèse. Une sortie de terminal, sans explication de ce qu'elle prouve, n'est pas un livrable suffisant.

**Ressources de départ**

- [Dépôt GuildOps Hosting Lab sur GitHub](https://github.com/sebastien-ribiere/infal105-hosting-lab) : code, manifestes, scripts et versions PDF/DOCX du cahier.
- Les liens vers **Docker, Kubernetes, PostgreSQL, AWS et Azure** sont fournis au début du TP concerné. Ils pointent vers la documentation des éditeurs, pas vers des tutoriels aléatoires.
- Les noms de fichiers cités dans les exercices sont les **chemins du dépôt GitHub** : ils sont consultables directement dans l’arborescence du projet.

**Avant de demander de l'aide :** relever la commande, le message d'erreur complet, l'environnement actif et la dernière action réussie.

## Démarrage et organisation

1. Récupérer le dépôt : `git clone https://github.com/sebastien-ribiere/infal105-hosting-lab.git` puis `cd infal105-hosting-lab`. Sans Git : sur GitHub, choisir **Code → Download ZIP**, puis extraire le ZIP. Vérifier la présence de `compose.yaml`, `Dockerfile`, `app/`, `scripts/` et `k8s/`.
2. Travailler **en binôme**. Conserver dans un dossier séparé du dépôt les commandes, résultats, captures filtrées et décisions. Le fichier `.env` et `.local/` ne doivent jamais être remis.
3. Utiliser un terminal Bash Linux/WSL2 pour les commandes Bash. Avec PowerShell : `Copy-Item .env.example .env`, puis `./scripts/verify.ps1` pour les tests HTTP ; la variante de restauration PowerShell est également fournie. Si l'environnement est incompatible avec Swarm ou kind, choisir le **plan B validé par le formateur**.
4. Ne pas démarrer **Compose**, **Swarm** et le `port-forward` Kubernetes sur le port 8080 en parallèle. Terminer un environnement avant le suivant.

### Parcours, durée et livrables

- **J1 · TP00 — 20 min :** versions et démon Docker ; premier conteneur.
- **J1 · TP01 — 120 min :** Compose, requêtes HTTP et persistance après recréation.
- **J1 · TP02 — 35 min :** protections vérifiées et limites documentées.
- **J1 · TP03 — 135 min :** Swarm, répliques, mise à jour et rollback.
- **J1 · bilan — 10 min :** résultats et anomalies.
- **J2 · TP04 — 165 min :** kind, objets K8s, observation du remplacement de Pod.
- **J2 · TP05 — 115 min :** autorisations, budget et début de déploiement cloud.
- **J2 · bilan — 20 min :** distinguer hypothèses et mesures.
- **J3 · TP05 — 55 min :** terminer ou documenter l'alternative cloud, nettoyer.
- **J3 · TP07 — 65 min :** inventaire d'exploitation et préparation de l'IaC.
- **J3 · TP08 — 60 min :** sauvegarde, restauration isolée, preuves.
- **J3 · dossier et défense — 100 min :** recommandation, matrice et ADR.

Ces **900 min de TP** s'ajoutent à 360 min d'apports guidés. **TP06 est optionnel** : à substituer à une partie de TP05 si les quotas et le temps le permettent, pas à ajouter automatiquement au calendrier.

## J1 · TP00 — préparer l'atelier (20 min)

**Pour préparer le TP**

- **Dans le kit :** `.env.example`, `README.md`, `Dockerfile`. On repère les fichiers avant de démarrer.
- **À consulter :** [Installer Docker](https://docs.docker.com/get-started/get-docker/) et [installer Compose](https://docs.docker.com/compose/install/).
- **Point à comprendre :** le client Docker communique avec un moteur ; `docker version` vérifie les deux côtés.


**Question :** le poste peut-il exécuter une image puis la nettoyer ?

```bash
docker version
docker compose version
docker info
docker run --rm hello-world
```

Vérifier également que `curl` et Docker peuvent accéder aux images nécessaires. Noter la version du moteur et le mode Docker Desktop/WSL2 si applicable. **Critère :** le moteur exécute puis supprime un conteneur sans échec. Si le démon Docker est inaccessible ou que l'image ne se télécharge pas : relever le message, travailler sur un poste prêt et noter que le prérequis n'est pas acquis localement.

## J1 · TP01 — construire et vérifier Compose (90 + 30 min)

**Pour préparer le TP**

- **Dans le kit :** `Dockerfile` → `compose.yaml` → `.env.example` → `app/server.py` → `scripts/verify.sh` (ou `.ps1`).
- **À consulter :** [Docker Compose : premiers pas](https://docs.docker.com/compose/gettingstarted/) et [volumes Docker](https://docs.docker.com/engine/storage/volumes/).
- **Point à comprendre :** distinguer image, conteneur, réseau et volume ; relever ce qui survit à `docker compose down`.


**Question :** l'API et PostgreSQL utilisent-ils le réseau et le stockage prévus ?

1. Lire `Dockerfile`, `compose.yaml` et `.env.example`. Dessiner client → API → DB, ports publiés et volume. La DB ne doit pas être exposée à l'hôte.
2. Démarrer :

```bash
cp .env.example .env
docker compose config
docker compose up -d --build
docker compose ps
docker compose logs --tail=40 api postgres
./scripts/verify.sh
```

3. Expliquer la différence entre `/healthz` (processus) et `/readyz` (DB réellement joignable). `POST /players` crée un joueur fictif ; `GET /players` en affiche au plus 30.
4. **Persistance, 30 min :** noter un joueur présent, exécuter `docker compose down` puis `docker compose up -d` et refaire `GET /players`. `docker compose down` conserve le volume, tandis que **`down -v` le détruit**. Ne jamais utiliser cette option sur des données à conserver.

**Preuves :** schéma, `docker compose ps`, réponses HTTP et même ID de joueur avant/après recréation. **Critère :** API et DB prêtes, écriture et lecture réussies, joueur conservé après recréation. Un conteneur qui apparaît « Up » ne suffit pas.

## J1 · TP02 — durcissement de base (35 min)

**Pour préparer le TP**

- **Dans le kit :** `Dockerfile` et `compose.yaml` ; repérer `USER`, `read_only`, `cap_drop` et les ports.
- **À consulter :** [Bonnes pratiques de construction](https://docs.docker.com/build/building/best-practices/) et [sécurité du moteur Docker](https://docs.docker.com/engine/security/).
- **Point à comprendre :** une protection doit être **configurée et vérifiée**, pas seulement mentionnée.


**Question :** quelles protections sont configurées et lesquelles manquent ?

```bash
docker image inspect guildops-hosting-lab:local --format '{{.Config.User}}'
docker compose ps
docker compose config
```

Chercher le `USER` non-root de l'API, les capacités supprimées, le système de fichiers en lecture seule, le port API lié à `127.0.0.1`, l'absence de port PostgreSQL publié et le réseau interne `data`. Identifier aussi **une limite** : mot de passe démo en `.env`, base mono-instance, image non vérifiée par un scanner, absence de TLS du laboratoire local. Les réglages du TP ne rendent pas l'application prête pour une production.

**Preuve :** tableau « protection / observation / limite » et logs exempts de mot de passe. **Critère :** au moins trois contrôles prouvés et une limite documentée.

## J1 · TP03 — Swarm, mise à jour et rollback (90 + 45 min)

**Pour préparer le TP**

- **Dans le kit :** `swarm/stack.yaml`, `Dockerfile`, `scripts/verify.sh` et `README.md` (section Swarm).
- **À consulter :** [Démarrer avec Swarm](https://docs.docker.com/engine/swarm/swarm-tutorial/) et [mises à jour de service](https://docs.docker.com/engine/swarm/swarm-tutorial/rolling-update/).
- **Point à comprendre :** un *service* déclare un état attendu ; les *tasks* et conteneurs matérialisent cet état. Trois répliques sur un seul hôte ne créent pas une HA.


**Attention à la transition :** vérifier le moteur avec `docker context show` et `docker context ls` avant toute commande. Garder l'image construite mais **arrêter Compose** avant Swarm pour libérer le port 8080. Travailler sur un Swarm personnel au laboratoire, jamais sur un cluster partagé sans accord. Exécuter les blocs étape par étape et s'arrêter si une vérification échoue.

```bash
docker compose down
docker image inspect guildops-hosting-lab:local
mkdir -p .local
printf 'lab-only-change-me' > .local/db_password
docker info --format '{{.Swarm.LocalNodeState}}'
# Si l'état est inactive ET le moteur dédié : exécuter docker swarm init séparément.
# Si l'état est active : ne pas réinitialiser.
```

Sur le manager autorisé, vérifier ensuite les nœuds et stacks :

```bash
docker node ls
docker stack ls
```

Ne poursuivre que si le manager est mono-nœud, dédié au TP et qu'aucun stack guildops n'existe déjà. Sinon, demander au formateur.

```bash
docker stack config -c swarm/stack.yaml
docker stack deploy --resolve-image never -c swarm/stack.yaml guildops
docker stack services guildops
docker service ps guildops_api
```

Sur Docker Desktop ou un poste à plusieurs interfaces, `docker swarm init` peut réclamer `--advertise-addr` ; demander quelle interface du **poste de laboratoire** convient. `--resolve-image never` ne convient qu'au cas **mono-nœud avec image locale déjà construite**. Pour plusieurs nœuds, utiliser un registre que tous peuvent joindre et retirer cette option. Si la commande `stack config` signale un fichier secret absent, vérifier `.local/db_password` et le chemin relatif à `swarm/stack.yaml`.

### Déployer et observer les répliques (dans les 90 premières minutes)

La base du stack Swarm utilise **un autre volume** que Compose : les données créées dans TP01 ne migrent pas automatiquement. Attendre la convergence des services, puis vérifier l'API avec `./scripts/verify.sh`.

Le manifeste démarre avec deux répliques API. Passez volontairement à une seule, observez les tâches et vérifiez le service, puis passez à trois :

```bash
docker service scale guildops_api=1
docker stack services guildops
docker service ps guildops_api
curl --fail --show-error http://127.0.0.1:8080/readyz
```

Une fois la convergence à 1/1 confirmée et le test HTTP réussi, passer à trois répliques :

```bash
docker service scale guildops_api=3
docker stack services guildops
docker service ps guildops_api
curl --fail --show-error http://127.0.0.1:8080/readyz
```

Attendez le nombre de tâches attendu à chaque étape ; relevez le nombre de répliques et leur état. Que protège la réplication de l'API ? Qu'est-ce qu'elle ne protège pas sur ce manager unique ?

### Mise à jour et rollback sous trafic d'observation (45 min)

**Hypothèse à formuler avant le test :** une mise à jour progressive de trois répliques permet-elle de continuer à servir les requêtes ? Précisez ce que vous allez mesurer.

Dans un premier terminal Bash, lancer une série bornée de requêtes (environ deux minutes hors délais de réponse). La réponse JSON de /healthz contient la version ; /readyz vérifie la connexion à la DB. Chaque erreur de transport est signalée et les codes HTTP sont conservés.

```bash
mkdir -p .local
for i in $(seq 1 120); do
  for endpoint in healthz readyz; do
    printf '%s %s ' "$(date -u +%FT%TZ)" "$endpoint"
    curl --silent --show-error --max-time 2 \
      --write-out ' HTTP=%{http_code}\n' \
      "http://127.0.0.1:8080/$endpoint" || printf 'ERREUR_TRANSPORT\n'
  done
  sleep 1
done | tee .local/swarm-observation.log
```

Dans un second terminal, confirmer la version de départ, lancer la mise à jour et attendre sa convergence :

```bash
curl --fail --show-error http://127.0.0.1:8080/healthz
docker service update --env-add LAB_RELEASE=v2 guildops_api
docker service ps guildops_api
docker service inspect --format '{{json .UpdateStatus}}' guildops_api
curl --fail --show-error http://127.0.0.1:8080/healthz
```

Vérifier que la mise à jour est terminée, que les trois tâches sont en fonctionnement et que la réponse indique v2. Si la mise à jour échoue ou revient automatiquement en arrière, relever l'erreur et demander au formateur avant de poursuivre : ne pas lancer un second rollback à l'aveugle.

```bash
docker service rollback guildops_api
docker service ps guildops_api
docker service inspect --format '{{json .UpdateStatus}}' guildops_api
curl --fail --show-error http://127.0.0.1:8080/healthz
./scripts/verify.sh
```

Attendez la convergence après chaque opération. Si la série de requêtes se termine avant la fin du rollback, relancez-la en conservant séparément la première trace (renommez le fichier avant de relancer). Relevez les heures de début et de fin de chaque opération ; comparez les réponses v1/v2, les codes HTTP et les éventuelles erreurs de transport. Ne déduisez pas un taux de disponibilité mensuel ni une capacité à 200 req/s de cet échantillon.

Comparez aussi le manifeste Swarm au Compose du TP02 : retrouvez l'absence de healthcheck explicite de l'API, ainsi que les protections d'exécution qui ne sont pas reprises. Le statut Running d'une tâche ne prouve pas sa disponibilité applicative. Le port publié en mode ingress peut être accessible au-delà du loopback ; garder le laboratoire sur un poste/réseau autorisé, sans exposition publique.

**Preuves et critère :** état 1 puis 3 répliques, trace HTTP horodatée pendant update et rollback, retour à v1 après convergence, test de lecture/écriture et analyse des SPOF. Les échecs observés font partie du résultat : expliquez-les et rattachez-les aux exigences du studio. Trois tâches sur un manager unique ne démontrent ni la HA du service complet ni la résilience de PostgreSQL.

**Nettoyage avant J2 :** `docker stack rm guildops`, attendre la fin des tâches avec `docker service ls`, confirmer que le port 8080 est libre. Ne quitter Swarm que si vous l'avez créé et que personne d'autre ne l'utilise. Les volumes Swarm peuvent survivre au retrait d'un stack : les identifier et décider explicitement de leur conservation/suppression.

## J2 · TP04 — kind / Kubernetes (110 + 55 min)

**Pour préparer le TP**

- **Dans le kit :** `k8s/00-namespace.yaml` à `k8s/03-api.yaml`, puis `scripts/verify.sh`.
- **À consulter :** [kind : guide de démarrage](https://kind.sigs.k8s.io/docs/user/quick-start/), [Deployment](https://kubernetes.io/docs/concepts/workloads/controllers/deployment/) et [Service](https://kubernetes.io/docs/concepts/services-networking/service/).
- **Point à comprendre :** un Service sélectionne des Pods par labels ; un Deployment maintient le nombre de Pods attendu.


**Question :** comment le plan de contrôle recrée-t-il un Pod, et qu'est-ce qui reste vulnérable ?

### Déployer et comprendre les objets (110 min)

Utilisez un cluster kind neuf, dédié à ce TP. Le contexte est explicitement indiqué dans toutes les commandes pour ne pas modifier un autre cluster.

```bash
kind get clusters
```

Si `guildops-lab` apparaît déjà, arrêter et demander au formateur. Sinon, créer le cluster ; ne poursuivre qu'après la réussite de la création.

```bash
kind create cluster --name guildops-lab
kubectl --context kind-guildops-lab get nodes
docker build -t guildops-hosting-lab:local .
kind load docker-image guildops-hosting-lab:local --name guildops-lab
kubectl --context kind-guildops-lab apply -f k8s/00-namespace.yaml
kubectl --context kind-guildops-lab -n guildops-lab create secret generic guildops-db --from-literal=password='lab-only-change-me'
kubectl --context kind-guildops-lab apply -f k8s/
kubectl --context kind-guildops-lab -n guildops-lab rollout status deployment/postgres --timeout=180s
kubectl --context kind-guildops-lab -n guildops-lab rollout status deployment/guildops-api --timeout=180s
kubectl --context kind-guildops-lab -n guildops-lab get deployments,replicasets,pods,services,pvc -o wide
kubectl --context kind-guildops-lab -n guildops-lab port-forward svc/guildops-api 8080:80
```

Si la création du cluster échoue parce que le nom existe déjà, arrêter la procédure et vérifier à qui appartient ce cluster ; ne pas le supprimer sans accord.

Laisser le port-forward actif dans son terminal ; dans un second, lancer `./scripts/verify.sh` (PowerShell : `./scripts/verify.ps1`). Observer les labels et selectors de Service, ConfigMap, Secret (sans afficher sa valeur), PVC, Deployment, les deux Pods API et la DB mono-instance.

```bash
kubectl --context kind-guildops-lab -n guildops-lab get pods -l app=guildops-api --show-labels
kubectl --context kind-guildops-lab -n guildops-lab describe svc guildops-api
kubectl --context kind-guildops-lab -n guildops-lab get endpointslices -l kubernetes.io/service-name=guildops-api -o wide
kubectl --context kind-guildops-lab -n guildops-lab describe deployment guildops-api
```

Dessinez la chaîne Deployment → ReplicaSet → Pods, séparément du Service qui sélectionne les Pods. Repérez les probes de liveness (/healthz) et readiness (/readyz), et expliquez leur effet attendu.

### Observer la perte d'un seul Pod (55 min)

Un port-forward vers un Service est attaché à un Pod choisi par kubectl. Sa rupture éventuelle ne signifie pas que le Service est indisponible. Arrêtez le port-forward avec Ctrl+C avant cette expérience. Pour observer le Service indépendamment du port-forward, créez un Pod de test dans le cluster, avec l'image locale déjà chargée :

```bash
kubectl --context kind-guildops-lab -n guildops-lab run guildops-probe \
  --image=guildops-hosting-lab:local --image-pull-policy=Never \
  --restart=Never --command -- python -c 'import time; time.sleep(3600)'
kubectl --context kind-guildops-lab -n guildops-lab wait \
  --for=condition=Ready pod/guildops-probe --timeout=90s
```

Dans un premier terminal, lancer la sonde bornée vers le DNS du Service. Elle utilise Python déjà présent dans l'image, sans télécharger d'autre image. Les erreurs ne stoppent pas l'observation.

```bash
mkdir -p .local
kubectl --context kind-guildops-lab -n guildops-lab exec guildops-probe -- python -u -c '
import datetime, time, urllib.request, urllib.error
for _ in range(90):
    for endpoint in ("healthz", "readyz"):
        stamp = datetime.datetime.now(datetime.timezone.utc).isoformat()
        try:
            with urllib.request.urlopen("http://guildops-api/" + endpoint, timeout=2) as response:
                print(stamp, endpoint, response.status, response.read().decode())
        except urllib.error.HTTPError as error:
            print(stamp, endpoint, error.code)
        except Exception as error:
            print(stamp, endpoint, type(error).__name__)
    time.sleep(1)
' | tee .local/kubernetes-observation.log
```

Dans un second terminal, relever les deux Pods API et leurs endpoints. Choisir **un seul** des noms affichés, copier ce nom dans la variable ci-dessous (ne pas copier le texte de remplacement), vérifier le Pod ciblé et supprimer uniquement celui-ci.

```bash
kubectl --context kind-guildops-lab -n guildops-lab get pods -l app=guildops-api -o wide
POD_API='REMPLACER_PAR_UN_NOM_DE_POD_API'
kubectl --context kind-guildops-lab -n guildops-lab get pod "$POD_API" --show-labels
```

Après vérification, exécuter le bloc suivant : le garde-fou refuse la suppression si le Pod est absent ou ne porte pas le label attendu.

```bash
if [ "$(kubectl --context kind-guildops-lab -n guildops-lab get pod "$POD_API" -o jsonpath='{.metadata.labels.app}')" = guildops-api ]; then
  kubectl --context kind-guildops-lab -n guildops-lab delete pod "$POD_API" --wait=false
else
  printf 'STOP : le Pod choisi ne correspond pas à une réplique API.\n' >&2
fi
kubectl --context kind-guildops-lab -n guildops-lab get pods -l app=guildops-api -w
```

Arrêtez l'observation des Pods avec Ctrl+C quand les deux répliques sont de nouveau Ready. Relevez les nouveaux noms, les endpoints et l'état du Deployment :

```bash
kubectl --context kind-guildops-lab -n guildops-lab get deploy,rs,pods -o wide
kubectl --context kind-guildops-lab -n guildops-lab get endpointslices -l kubernetes.io/service-name=guildops-api -o wide
```

Comparez la trace HTTP interne avant, pendant et après l'incident. Si la sonde s'est arrêtée trop tôt, répétez l'expérience en préservant la première trace. Vérifiez le service depuis l'hôte en relançant le port-forward dans un terminal et `./scripts/verify.sh` dans un autre. Supprimez ensuite le Pod de test avec `kubectl --context kind-guildops-lab -n guildops-lab delete pod guildops-probe`.

**Preuves et critère :** schéma des objets, état initial et final, un Pod effectivement remplacé, endpoints observés, codes HTTP pendant la perte du Pod et test de lecture/écriture final. Identifiez les limites de l'échantillon et les SPOF restants. La recréation d'un Pod ne prouve ni l'absence de coupure, ni la sauvegarde des données, ni la HA de PostgreSQL ou du cluster mono-nœud.

**Nettoyage :** arrêter le port-forward et la sonde si encore actifs. Nettoyer le cluster uniquement après avoir conservé les preuves : `kind delete cluster --name guildops-lab` (destructif pour ce cluster jetable créé pour le TP).

## J2/J3 · TP05 — droits, registre et service cloud (35 + 80 + 55 min)

**Pour préparer le TP**

- **Dans le kit :** `cloud/DEPLIEMENT_GUIDE.md` et `cloud/COMPARATIF_OFFRES.csv`.
- **À consulter selon les droits :** [AWS ECS/Fargate](https://docs.aws.amazon.com/AmazonECS/latest/developerguide/getting-started-fargate.html) ou [Azure Container Apps](https://learn.microsoft.com/fr-fr/azure/container-apps/get-started).
- **Point à comprendre :** une architecture plausible n'est pas une ressource autorisée. Vérifier **droits, quotas, région et coûts** avant toute création.


**Question :** le cloud pédagogique autorise-t-il réellement cette architecture ?

1. **Avant toute création :** compte CESI autorisé, responsable de nettoyage, quotas, crédits, durée, région, rôles IAM et garde-fous de sécurité ; consigner les informations indisponibles.
2. Compléter `cloud/COMPARATIF_OFFRES.csv`, à périmètre **identique**. Préciser les références et la date de consultation ; ne pas inventer de tarif ni d'accès.
3. Suivre le [guide commun](cloud/DEPLIEMENT_GUIDE.md) et choisir **un seul** parcours autorisé : [AWS ECR / ECS Fargate](cloud/AWS_ECR_FARGATE.md) ou [Azure ACR / Container Apps](cloud/AZURE_ACR_CONTAINER_APPS.md). En J2 (80 min), publier l'image et commencer le déploiement ; en J3, consacrer 30 min aux vérifications et garder les 25 dernières minutes pour le nettoyage. Si le compte ne permet pas de réaliser le parcours, suivre la variante locale du guide commun.
4. Le parcours minimal ne crée pas de DB cloud. Si aucune base n'est accessible : `GET /healthz` peut répondre 200, mais **`/readyz` répond 503** ; noter que l'application n'est pas opérationnelle de bout en bout. Pour vérifier uniquement le processus, `HEALTH_ONLY=1 ./scripts/verify.sh` ou `./scripts/verify.ps1 -HealthOnly`.
5. **À la fin :** relever les preuves et l'inventaire pour TP07, puis supprimer les ressources dédiées et dépendances coûteuses du TP ; vérifier leur disparition. Ne jamais supprimer des ressources partagées. Signaler immédiatement les échecs de suppression.

**Preuves :** tableau droits/quotas, composants déployés, logs et HTTP, coût estimé ou non vérifiable, inventaire après nettoyage. Si accès refusé : étude argumentée et démonstration locale, clairement marquées **non équivalentes à un déploiement cloud**.

## J3 · TP06 — Kubernetes managé (optionnel, durée substituée à TP05)

**Pour préparer l'option**

- **Dans le kit :** les manifestes `k8s/`, le tableau de comparaison cloud et les preuves du TP04.
- **À consulter :** [Kubernetes : environnement d'apprentissage](https://kubernetes.io/docs/setup/learning-environment/) et la documentation du service managé **réellement autorisé** par le formateur.
- **Point à comprendre :** identifier les différences entre plan de contrôle local/managé, responsabilités, IAM, stockage et coûts.


Comparer local kind à EKS/AKS/autre : plan de contrôle, IAM, réseau, stockage, quotas, facturation, suppression. Créer un cluster **uniquement si** l'enseignant valide le compte, le budget et le temps de démantèlement. Sinon, rendre un schéma comparatif et une liste des étapes non réalisées ; ne pas présenter un déploiement fictif comme une expérience.

## J3 · TP07 — exploiter et préparer l'IaC (65 min)

**Pour préparer le TP**

- **Dans le kit :** `cloud/DEPLIEMENT_GUIDE.md`, `cloud/COMPARATIF_OFFRES.csv` et les résultats de TP05.
- **À consulter :** [AWS IAM : bonnes pratiques](https://docs.aws.amazon.com/IAM/latest/UserGuide/best-practices.html) (principes transposables) et la documentation des journaux du service choisi.
- **Point à comprendre :** distinguer ressources **observées** et ressources seulement **projetées** ; écrire de quoi reconstruire et détruire proprement.


À partir de l'environnement cloud **autorisé et réellement créé**, relever les rôles humains et machines, secrets, réseau, image/digest, limites de ressources, destination des logs, métriques, coût, suppression. Écrire un inventaire des objets et leurs dépendances, qui pourrait servir à une implémentation IaC ; le TP **n'exige pas** de construire toute une plateforme Terraform.

Si aucune ressource cloud n'est disponible, produire le même inventaire **projeté**, avec colonne « à créer / non testé », et baser les preuves d'exécution sur Compose ou kind. **Critère :** l'inventaire distingue systématiquement faits observés, hypothèses, droits manquants et objets à supprimer.

## J3 · TP08 — sauvegarde et restauration distincte (60 min)

**Pour préparer le TP**

- **Dans le kit :** `scripts/backup_restore.sh` (ou `.ps1`), `compose.yaml` et `app/server.py`.
- **À consulter :** [PostgreSQL : pg_dump](https://www.postgresql.org/docs/current/app-pgdump.html) et [PostgreSQL : psql](https://www.postgresql.org/docs/current/app-psql.html).
- **Point à comprendre :** sauvegarder dans un fichier, restaurer **ailleurs**, puis contrôler des données. `pg_restore` ne s'applique pas au dump SQL texte de ce kit.


**Question :** peut-on reconstituer les données sans écraser la base source ?

1. Après avoir arrêté tout autre usage du port 8080, relancer le laboratoire Compose : `docker compose up -d --build`. Exécuter `./scripts/verify.sh` et conserver l'ID d'un joueur fictif.
2. Lancer `./scripts/backup_restore.sh` (Windows PowerShell : `./scripts/backup_restore.ps1`). Le script extrait `.local/backup.sql` et restaure la base **`guildops_restore`** dans le même PostgreSQL, sans modifier `guildops`.
3. Vérifier le nombre de joueurs dans chaque base et comparer au moins **un ID et son score**. Noter la taille du dump, le temps de sauvegarde et de restauration, les privilèges nécessaires et les données qui ne sont pas sauvegardées par `pg_dump` (réseau, secrets, comptes du fournisseur, etc.).
4. **Critique à formuler :** ce test ne mesure pas un RPO en production ; restaurer dans le même conteneur ne teste pas la perte de l'hôte. Proposer un test séparé sur une autre machine ou un autre cluster.

**Critère :** dump non vide, restauration isolée, égalité des décomptes et vérification d'un enregistrement. Le script refuse d'écraser `guildops_restore` si elle existe déjà. Pour recommencer, demander au formateur l'autorisation de supprimer **uniquement** cette base de test ; ne jamais faire un `down -v` sans vérifier ce qui doit être conservé.

## J3 · Dossier de stratégie et soutenance (100 min)

Rendre une synthèse d'architecture pour le scénario GuildOps Hosting Lab : objectifs, exigences et hypothèses, comparaison des solutions A/B/C, contraintes éliminatoires, matrice pondérée, TCO, sécurité/conformité, exploitation, stratégie de sauvegarde et de sortie, ADR final, preuves expérimentales datées. Si un critère manque de données, écrire **« non vérifié »** et proposer une mesure plutôt que d'inventer un chiffre.

### 1. Architectures candidates

Reprenez la fiche de besoins établie lors de l'atelier « Le client impossible » et les preuves accumulées au fil des TP. Comparez les trois options sur le même périmètre : API Web, PostgreSQL, accès des joueurs, sauvegardes et exploitation.

| Option | Architecture proposée |
| --- | --- |
| A — VM | VM et PostgreSQL administrés par le studio. |
| B — Managé | API et PostgreSQL managés dans un cloud public. |
| C — Privé | Infrastructure privée exploitée en interne. |

Pour chacune, précisez les responsabilités, la localisation des données, la redondance, les dépendances, les accès, la sauvegarde et le support. Les architectures ne sont pas déclarées conformes ou disponibles par défaut : indiquez les preuves nécessaires avant de pouvoir les retenir.

### 2. Évaluer le coût complet sur 36 mois

Les chiffres ci-dessous sont les données fictives de l'étude de cas du cours, et non des tarifs fournisseurs. Tous les montants sont en euros HT.

| Poste | A — VM | B — Managé | C — Privé |
| --- | ---: | ---: | ---: |
| Installation (unique) | 2 400 | 1 200 | 14 500 |
| Calcul + DB / mois | 390 | 610 | 220 |
| Réseau / mois | 90 | 140 | 35 |
| Stockage + sauvegarde / mois | 120 | 130 | 115 |
| Supervision + support / mois | 100 | 100 | 95 |
| Personnel / mois | 360 | 180 | 650 |
| Sortie (unique) | 1 200 | 2 000 | 2 000 |

Calculez pour chaque option :

- Le coût récurrent mensuel (somme des cinq postes mensuels).
- Le TCO sur 36 mois = installation + 36 × coût récurrent mensuel + sortie.
- Le TCO mensualisé = TCO sur 36 mois / 36.

| Résultat à calculer | A | B | C |
| --- | ---: | ---: | ---: |
| Coût récurrent mensuel | | | |
| TCO 36 mois | | | |
| TCO mensualisé | | | |
| Respect du plafond de 1 500 € HT/mois | | | |

Justifiez le traitement des coûts ponctuels. Identifiez les postes incertains et les éléments qui pourraient changer en cas de croissance ou de migration. Distinguez ce calcul sur données fictives des éventuelles estimations fournisseurs du TP05, sourcées et datées.

### 3. Filtrer puis comparer les options

Reprenez vos critères éliminatoires avant de calculer les scores. Pour chacun, indiquez le statut de chaque option : conforme sur les preuves disponibles, non conforme, ou non vérifié. Justifiez toute élimination ; une information manquante ne constitue pas une preuve de conformité.

| Critère éliminatoire | Seuil / obligation | A | B | C | Preuve ou vérification à prévoir |
| --- | --- | --- | --- | --- | --- |
| À compléter | | | | | |

Le studio fournit également les notes illustratives suivantes (sur 5). Elles ne proviennent pas de benchmarks. Elles servent à travailler le calcul et la sensibilité de la décision, sans dispenser de vérifier les contraintes impératives.

| Critère | Poids initial | A — VM | B — Managé | C — Privé | Poids du scénario alternatif |
| --- | ---: | ---: | ---: | ---: | ---: |
| Coût (TCO) | 30 % | 5 | 4 | 2 | 50 % |
| Exploitation | 30 % | 2 | 4 | 2 | 10 % |
| Performance | 25 % | 3 | 3 | 3 | 25 % |
| Évolutivité | 15 % | 2 | 4 | 2 | 15 % |
| Total des poids | 100 % | — | — | — | 100 % |

Pour obtenir un score sur 100, calculez la somme de (note / 5 × poids exprimé en points de pourcentage). Calculez le score de chaque option pour le scénario initial et le scénario alternatif, puis comparez le classement des options admissibles. Une option éliminée peut être calculée à titre pédagogique, mais son score ne la rend pas admissible.

| Score à calculer | A | B | C |
| --- | ---: | ---: | ---: |
| Scénario initial / 100 | | | |
| Scénario alternatif / 100 | | | |

Expliquez l'effet du changement de poids, les limites des notes fournies et les preuves nécessaires pour remplacer ces hypothèses par des données observées. Ne confondez pas classement illustratif et décision de mise en production.

### 4. Construire la recommandation

Présentez un schéma de l'architecture cible et les responsabilités du studio et de ses éventuels fournisseurs. Appuyez-vous sur votre journal de preuves pour expliquer les risques, la sécurité, la conformité, l'impact environnemental, la capacité, les points uniques de panne et les limites du laboratoire.

Définissez un pilote avec critères Go/No-Go, les étapes de migration, la validation de la bascule, les conditions de rollback et un scénario de sortie. Distinguez les résultats réellement observés des objectifs de disponibilité, RPO et RTO qui restent à démontrer. Produisez aussi un graphe des dépendances de reconstruction (sources, CI, artefacts, identités, secrets, données et sauvegardes).

### 5. Travaux à remettre

**Note de stratégie : 4 pages maximum**, structurée en neuf rubriques :

1. Synthèse exécutive et recommandation.
2. Besoins, hypothèses et critères éliminatoires.
3. Architectures candidates et périmètre.
4. TCO sur 36 mois et matrice pondérée.
5. Risques, sécurité, conformité et environnement.
6. Architecture cible et responsabilités.
7. Migration, sortie et rollback.
8. Exploitation, supervision et restauration.
9. ADR, jalons, preuves manquantes et réexamen.

**Annexes :** fiche de besoins, journal de preuves datées des TP, tableaux de calcul et de décision, schéma cible, graphe des dépendances et plan de mise en œuvre (pilote, Go/No-Go, migration, rollback et exploitation).

**ADR — fiche de décision à compléter :**

| Rubrique | À renseigner |
| --- | --- |
| Titre, date et statut | |
| Contexte et exigences | |
| Options étudiées et raisons des exclusions | |
| Décision proposée et conditions | |
| Conséquences, compromis et risques | |
| Preuves disponibles et tests manquants | |
| Critères Go/No-Go du pilote | |
| Date ou déclencheurs de réexamen | |

**Soutenance :** défendez votre recommandation et ses limites en 8 minutes, puis répondez aux questions pendant 5 minutes. Le sujet projeté prévoit 90 minutes de travail en équipe ; le déroulé global réserve 100 minutes à la préparation et aux soutenances. Le formateur annoncera le temps de préparation effectif et l'organisation des passages en fonction du nombre d'équipes, sans dépasser l'enveloppe prévue. Préparez votre dossier progressivement pendant les TP.

### 6. Barème d'évaluation (/20)

| Domaine évalué | Points |
| --- | ---: |
| Besoins et critères éliminatoires | 4 |
| Calculs TCO, matrice et sensibilité | 5 |
| Architecture, risques et environnement | 4 |
| Migration, exploitation et plan de preuves | 4 |
| ADR, qualité de décision et soutenance | 3 |
| **Total** | **20** |

Ne présentez jamais un test prévu comme un test réussi. Une recommandation conditionnelle et argumentée est recevable ; indiquez ce qui doit être vérifié avant de décider.

**Checklist avant remise :** étapes reproductibles, commandes et erreurs pertinentes, résultats HTTP/ressources capturés sans secrets, tests de panne/rollback/restore, analyse des points uniques de panne, estimation de coûts avec sources et date, preuves de nettoyage, arbitrage conditionnel et questions ouvertes.

## Dépannage rapide

- **Docker daemon inaccessible :** contrôler `docker context ls` puis le moteur Docker Desktop/Engine.
- **Port 8080 occupé :** Compose, Swarm ou `port-forward` reste actif ; arrêter l'environnement précédent.
- **`/healthz` fonctionne, `/readyz` répond 503 :** vérifier les logs PostgreSQL et l'attente de disponibilité.
- **Swarm ne retrouve pas l'image :** `docker image inspect ...` ; registre partagé si multi-nœuds.
- **Secret Swarm introuvable :** vérifier `.local/db_password`, puis `docker stack config`.
- **`ImagePullBackOff` dans kind :** charger l'image avec `kind load docker-image ... --name guildops-lab`.
- **Pod/PVC en attente :** `kubectl -n guildops-lab describe pod ...` et `kubectl -n guildops-lab get pvc`.
- **Cloud : création refusée :** consigner rôle, quota ou service interdit ; utiliser le parcours sans droits.

**Fin de séance :** documenter les ressources qui subsistent intentionnellement ; supprimer et vérifier les autres. La démonstration ne doit laisser aucune facture au nom d'un étudiant.


## Pour aller plus loin après le cours

Les lectures proposées sont courtes et liées à une manipulation. Pour approfondir ensuite, reprendre les **résultats** du laboratoire plutôt que les commandes seules : quelles hypothèses ont été vérifiées ? Quelles ressources étaient réellement disponibles ? Qu'est-ce qui aurait changé sur plusieurs machines ?

**Trace de séance :** conserver un journal simple `hypothèse / commande ou observation / résultat / conséquence pour la stratégie`. Une preuve manquante vaut mieux qu'un chiffre inventé.
