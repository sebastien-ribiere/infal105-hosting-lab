# TP05 — AWS : ECR et ECS Fargate

Parcours guidé Bash (Linux/WSL2) et console AWS, réservé au compte pédagogique validé. Aucun compte personnel, aucun secret réel. Exécuter un bloc à la fois ; arrêter en cas d'erreur ou de droit manquant. Ce parcours utilise **une tâche Fargate autonome**, sans load balancer ni base cloud, pour limiter le coût et isoler la notion de service conteneurisé. Une tâche autonome ne se remplace pas automatiquement : ne pas la présenter comme un service ECS hautement disponible.

## A. Préflight (dans les 35 min communes)

Depuis la racine du dépôt, disposer de Docker, AWS CLI v2 et curl. S'authentifier selon les instructions du compte CESI (session temporaire, jeton de session inclus si nécessaire), sans écrire de clés dans le dépôt. Vérifier :

```bash
aws --version
docker version
aws sts get-caller-identity
```

Le formateur doit confirmer le compte et la région, un VPC et un subnet autorisés avec sortie Internet pour ECR et CloudWatch, un rôle d'exécution ECS déjà approuvé (pull ECR et écriture de logs), le droit iam:PassRole, les quotas, le budget et la durée. Prévoir un security group dédié autorisant TCP 8080 **uniquement depuis le CIDR de sortie pédagogique approuvé**. Pas de règle 0.0.0.0/0 ou ::/0. Si aucune voie d'accès contrôlée n'est disponible, ne pas lancer une tâche publiquement : utiliser le parcours local.

Un rôle d'exécution ECS est utilisé par la plateforme ; un rôle de tâche est utilisé par le code. L'API sans DB n'a pas besoin de permissions AWS propres. Ne pas demander AdministratorAccess, ni créer de NAT gateway ou de VPC partagé pour contourner les restrictions.

## B. Publier l'image (J2)

Utiliser des noms uniques validés par le formateur. Remplacer les deux valeurs suivantes avant d'exécuter ; ne pas continuer si le compte ou la région ne correspond pas au préflight.

```bash
export AWS_DEFAULT_REGION='REGION_VALIDEE'
export AWS_PAGER=''
REPO='guildops-BINOME-UNIQUE'
# Le nom réel doit être en minuscules.
TAG=tp05-v1
aws sts get-caller-identity
aws ecr create-repository --repository-name "$REPO" --image-tag-mutability IMMUTABLE
```

Si le dépôt existe déjà, arrêter : ne pas utiliser celui d'un autre binôme. Relever son URI.

```bash
URI=$(aws ecr describe-repositories --repository-names "$REPO" --query 'repositories[0].repositoryUri' --output text)
REGISTRY=${URI%%/*}
aws ecr get-login-password | docker login --username AWS --password-stdin "$REGISTRY"
docker build --platform linux/amd64 -t guildops-hosting-lab:local .
docker tag guildops-hosting-lab:local "$URI:$TAG"
docker push "$URI:$TAG"
DIGEST=$(aws ecr describe-images --repository-name "$REPO" --image-ids imageTag="$TAG" --query 'imageDetails[0].imageDigest' --output text)
printf '%s@%s\n' "$URI" "$DIGEST"
```

Preuves : URI, tag, digest sha256, résultat du push (sans token). Expliquer la différence entre le tag et le digest. Si authentification refusée, vérifier session/région/droits ECR ; ne jamais afficher le mot de passe Docker.

## C. Exécuter sur Fargate (J2/J3)

Dans la console ECS, région validée :

1. Créer un cluster ECS dédié au binôme, infrastructure Fargate uniquement. Pas d'instances EC2, pas de service ni d'ALB.
2. Créer une définition de tâche dédiée : Fargate, Linux x86_64, réseau awsvpc, 0,25 vCPU, 0,5 Go mémoire (si autorisés). Utiliser le rôle d'exécution approuvé ; pas de rôle de tâche supplémentaire.
3. Conteneur api essentiel, image URI@digest relevée, port TCP 8080, commande par défaut du Dockerfile, variable LAB_RELEASE=tp05-v1. Configurer awslogs vers un groupe CloudWatch dédié (créer le groupe avant le lancement si nécessaire, rétention courte autorisée). Ne pas fournir de mot de passe DB.
4. Dans le cluster, lancer **une** tâche autonome avec la révision créée, Fargate, subnet public approuvé et security group vérifié avant lancement. Pour cette variante seulement, activer l'IP publique si autorisé et nécessaire pour le pull et le test. Ne pas ouvrir les ports de PostgreSQL. Vérifier que la route et les sorties nécessaires au pull/logs existent.
5. Attendre RUNNING, puis relever l'adresse publique de la tâche dans les détails réseau. Tester depuis le réseau pédagogique autorisé.

```bash
BASE_URL='http://IP_DE_LA_TACHE:8080'
HEALTH_ONLY=1 BASE_URL="$BASE_URL" bash scripts/verify.sh
curl -sS --max-time 10 -w '\nHTTP=%{http_code}\n' "$BASE_URL/readyz"
```

Attendu : healthz 200, readyz 503 faute de DB. Le HTTP sans TLS est toléré uniquement dans ce périmètre de TP autorisé, sans données personnelles ou secrets ; ce n'est pas une architecture de production. Vérifier CloudWatch : événement startup, release et requêtes HTTP. Noter la durée et les ressources réellement créées.

| Symptôme | Vérification |
| --- | --- |
| AccessDenied / PassRole | Session et rôle approuvé ; demander au formateur, pas d'escalade de droits. |
| CannotPullContainerError / ResourceInitializationError | Digest, architecture, rôle d'exécution, sortie réseau et logs. |
| Tâche STOPPED | Raison d'arrêt, code de sortie et logs ECS. |
| HTTP inaccessible | IP actuelle, route, security group, source CIDR et port 8080 ; ne pas ouvrir à Internet. |
| readyz 503 sans DB | Résultat attendu, service incomplet. |

Une DB RDS privée, TLS vérifié, secrets gérés et droits SQL minimaux constituent une extension **hors parcours minimal**, à réaliser uniquement avec un plan validé par le formateur. Ne pas utiliser une base publique. Sans cette extension, aucun POST joueur cloud n'est attendu.

## D. Nettoyage obligatoire (réserver les 25 dernières minutes du TP05)

Arrêter la tâche depuis ECS, attendre STOPPED, vérifier qu'aucune tâche ne reste active. Supprimer le cluster dédié, désenregistrer la définition de tâche dédiée (supprimer les révisions inactives si autorisé), retirer le security group uniquement s'il a été créé pour ce TP et n'est plus attaché. Supprimer le groupe CloudWatch dédié et ses logs si l'inventaire confirme qu'il n'est pas partagé.

Pour ECR, vérifier explicitement le nom et les images avant de supprimer **uniquement le dépôt créé par votre binôme** :

```bash
aws ecr describe-repositories --repository-names "$REPO"
aws ecr list-images --repository-name "$REPO"
# Après validation de la cible jetable :
aws ecr delete-repository --repository-name "$REPO" --force
docker logout "$REGISTRY"
```

Vérifier ensuite dans ECS, ECR, CloudWatch et EC2 (interfaces réseau, IP publiques et groupes de sécurité) les ressources restantes. Ne pas supprimer le VPC, subnet ou rôle partagé. Si une extension a été autorisée, inventorier aussi RDS, snapshots, load balancers et autres dépendances : aucun élément coûteux ne doit rester sans responsable identifié. En cas de refus de suppression, alerter immédiatement le formateur avec l'identifiant de ressource et l'erreur.

Livrable : inventaire avant/après, captures sans secrets, logs et HTTP, estimation de coût datée et inconnues, limites de l'architecture et conséquence pour la décision GuildOps.

## Documentation officielle

- [Publier dans ECR](https://docs.aws.amazon.com/AmazonECR/latest/userguide/docker-push-ecr-image.html)
- [ECS Fargate](https://docs.aws.amazon.com/AmazonECS/latest/developerguide/getting-started-fargate.html)
- [Tâche autonome](https://docs.aws.amazon.com/AmazonECS/latest/developerguide/standalone-task-create.html)
- [Rôle d'exécution](https://docs.aws.amazon.com/AmazonECS/latest/developerguide/task_execution_IAM_role.html)
- [Calculateur AWS](https://calculator.aws/)
