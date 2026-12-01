# TP05 — AWS : ECR privé, ECS Fargate, RDS PostgreSQL privée

> **Statut : procédure documentée, NON EXÉCUTÉE.** Aucune ressource AWS n'a été créée, aucun compte ni CLI authentifiée n'a été utilisé pour écrire ce guide. Seuls les points marqués **[qualifié localement]** ont été démontrés, sur une pile jetable locale (voir [`qualification/lot-d/RAPPORT.md`](../qualification/lot-d/RAPPORT.md)). Tout le reste est **NON QUALIFIÉ** sur AWS. Les coûts sont des **estimations**, jamais des mesures.

Parcours d'un binôme, sur le **compte pédagogique validé** uniquement. Il héberge le **vrai MMO** (artefact du lot A, par digest) avec sa **base PostgreSQL privée** : sessions, quête et inventaire persistent. Le mode `GUILDOPS_VOLATILE=1` est **interdit** ici : il ne prouve ni persistance ni jeu complet.

Si le préflight n'est pas entièrement validé, **ne rien créer** : faire le [repli local qualifié](../deploy/fallback/README.md).

## 0. Architecture cible

```
Navigateur autorisé ──HTTPS──► point d'entrée restreint (décision D1, § 1)
                                     │ (SG : CIDR de l'école uniquement)
                          ┌──────────▼──────────┐   SG app  ──5432──►  SG db
                          │ ECS Fargate : 1 tâche│                    RDS PostgreSQL 17
                          │ image ECR @digest    │◄── secret DATABASE_URL (Secrets Manager)
                          │ /tmp éphémère, RO    │──► CloudWatch Logs (groupe dédié, rétention courte)
                          └──────────────────────┘
          subnets privés (ou publics restreints) ; DB « publicly accessible = No »
```

| Fonction | Choix | Pourquoi |
| --- | --- | --- |
| Registre | ECR privé, tags immuables | l'artefact reste identifié par digest |
| Calcul | ECS Fargate, **un service à 1 tâche** (remplacement automatique) | recréation observable de l'app, sans cluster à gérer |
| Base | RDS PostgreSQL 17, Single-AZ, plus petite classe autorisée, **non publique** | persistance réelle, coût minimal |
| Identité | rôle d'**exécution** (pull ECR, logs, lecture du secret) ; **aucun rôle de tâche** sauf ECS Exec | l'app n'appelle aucune API AWS |
| Réseau | SG app ← entrée uniquement depuis le point d'entrée ; SG db ← **5432 depuis SG app seulement** | aucune DB publique, pas de 0.0.0.0/0 |
| Secret | Secrets Manager → `secrets` du conteneur (`DATABASE_URL`) | jamais dans la définition de tâche, Git ou la ligne de commande |
| Logs | pilote `awslogs`, groupe dédié, rétention 1 jour | coût borné |
| /metrics | joignable **seulement depuis le réseau privé** (ECS Exec ou tâche ponctuelle) | non publié |

## 1. Préflight CA-D1 — à valider AVANT toute création

Chaque ligne est cochée par le formateur et le binôme, avec la preuve (capture sans secret). **Une seule case non cochée = aucune création.**

| # | Point | Preuve attendue |
| --- | --- | --- |
| P1 | Compte pédagogique identifié (pas de compte personnel), session temporaire | `aws sts get-caller-identity` (ARN de rôle, pas d'utilisateur racine) |
| P2 | Services **réellement autorisés** : ECR, ECS/Fargate, RDS PostgreSQL, Secrets Manager, CloudWatch Logs (+ ELB/ACM ou SSM selon D1) | politique / SCP du compte, essai `describe-*` sans erreur `AccessDenied` |
| P3 | Région validée, identique partout (`AWS_REGION`) | consigne du formateur |
| P4 | Quotas : tâches Fargate, instances RDS, adresses IP | Service Quotas |
| P5 | **Budget** et alerte, durée maximale, coût estimé (§ 7) accepté | AWS Budgets ou consigne écrite |
| P6 | Propriétaire désigné, convention de nommage `guildops-<binome>`, tags `infal105=tp05`, `binome=<id>` | consigne |
| P7 | **Droit de suppression** de chaque ressource créée (ECR, ECS, RDS, SG, logs, secret) | test `--dry-run` quand il existe, ou politique |
| P8 | `iam:PassRole` limité au rôle d'exécution approuvé ; **aucun AdministratorAccess**, aucun utilisateur IAM créé | politique |
| P9 | VPC et subnets **existants** fournis ; sortie vers ECR/Logs/Secrets Manager : IP publique sur subnet public restreint **ou** endpoints VPC déjà présents. **Pas de NAT Gateway improvisée** | schéma réseau du compte |
| P10 | **Décision D1 — accès navigateur contrôlé confirmé** (voir ci-dessous) | décision écrite |
| P11 | CIDR de sortie de l'école connu (pour le SG d'entrée) ; aucune règle 0.0.0.0/0 ni ::/0 | CIDR fourni |
| P12 | Créneau de nettoyage réservé (25 min) et procédure § 8 lue | — |

**Décision D1 (point d'entrée HTTPS) — à trancher par le formateur, non tranchée ici :**

| Option | HTTPS dans le navigateur | Coût / prérequis | /metrics |
| --- | --- | --- | --- |
| A. ALB internet-facing, SG = CIDR école, écouteur 443 avec certificat ACM | oui, certificat public | ALB facturé à l'heure ; **nom de domaine + certificat ACM validé** fournis par le formateur | règle d'écouteur `path /metrics` → réponse fixe 404 |
| B. Aucun point d'entrée public ; tunnel **SSM port-forwarding** (ECS Exec) vers la tâche | non : `http://localhost` dans le navigateur, chiffrement assuré par le canal SSM | plugin Session Manager, rôle de tâche `ssmmessages:*`, sortie vers SSM | non exposé |
| C. IP publique de tâche + SG restreint, HTTP 8080 | **non** | IP publique | exposé au CIDR autorisé |

L'option C ne satisfait pas CA-D3 (pas d'HTTPS) et ne doit pas être utilisée. Avec B, classer le résultat comme **déploiement partiel** tant que le formateur n'a pas accepté le tunnel comme « accès navigateur contrôlé ». Le guide décrit A ; les différences pour B sont signalées.

```bash
export AWS_REGION='REGION_VALIDEE' AWS_PAGER=''
B='guildops-BINOME'                      # minuscules, unique, validé
aws sts get-caller-identity              # P1 : vérifier l'ARN avant de continuer
```

## 2. Publier l'artefact du lot A dans ECR (copie à digest constant)

On **ne reconstruit pas** : on copie l'index qualifié. Le digest doit rester identique ; sinon, arrêter.

```bash
eval "$(node oci/lock.mjs env --export)"          # depuis le kit : GUILDOPS_IMAGE_A, POSTGRES_IMAGE...
IDX=$(jq -r .application.revisions.a.index_digest guildops.lock.json)
MAN=$(jq -r .application.revisions.a.manifest_digest_linux_amd64 guildops.lock.json)
aws ecr create-repository --repository-name "$B" --image-tag-mutability IMMUTABLE \
  --encryption-configuration encryptionType=AES256 --tags Key=infal105,Value=tp05
URI=$(aws ecr describe-repositories --repository-names "$B" --query 'repositories[0].repositoryUri' --output text)
aws ecr get-login-password | docker login --username AWS --password-stdin "${URI%%/*}"
# Source : registre où l'artefact est disponible (registre de labo du formateur ou registre approuvé, cf. oci/README.md § 5)
docker buildx imagetools create --tag "$URI:infal105-a" "$GUILDOPS_IMAGE_REPO@$IDX"
docker buildx imagetools inspect "$URI@$IDX" | head -20      # doit répondre, même index
aws ecr describe-images --repository-name "$B" --image-ids imageDigest="$IDX" --query 'imageDetails[0].imageDigest' --output text
oci/verify-image.sh a --repo "$URI"                           # labels, provenance, calques de base
```

Preuves : URI, `IDX` et `MAN` **identiques au verrou**. Le jeton `docker login` n'est jamais affiché ni copié. La définition de tâche utilise `"$URI@$MAN"` (manifeste linux/amd64, comme les piles locales).

## 3. Réseau et base RDS privée

1. **SG** (dans le VPC fourni) : `sg-<B>-entree` (443 depuis le CIDR école, option A), `sg-<B>-app` (8080 depuis `sg-<B>-entree` seulement), `sg-<B>-db` (**5432 depuis `sg-<B>-app` seulement**). Aucune règle 0.0.0.0/0.
2. **Groupe de subnets DB** sur des subnets **privés** fournis.
3. **RDS PostgreSQL 17**, Single-AZ, plus petite classe autorisée (par ex. `db.t4g.micro`), stockage minimal, chiffrement au repos, **`--no-publicly-accessible`**, sauvegardes automatiques 1 jour, `--no-deletion-protection` (suppression en fin de TP), protection Performance Insights/Enhanced Monitoring **désactivées** (coût), groupe de paramètres par défaut (en PostgreSQL 15+, `rds.force_ssl` vaut 1 : TLS imposé côté serveur — **à vérifier** dans le groupe de paramètres réellement appliqué).
4. Mot de passe maître **généré** (`openssl rand -hex 16`) et transmis par fichier ou par `--manage-master-user-password` ; jamais dans l'historique du shell ni dans Git.

```bash
aws rds describe-db-instances --db-instance-identifier "$B-db" \
  --query 'DBInstances[0].[DBInstanceStatus,PubliclyAccessible,Endpoint.Address,CACertificateIdentifier,EngineVersion]'
# Attendu : available, False, <endpoint>.rds.amazonaws.com, rds-ca-rsa2048-g1 (ou CA choisie), 17.x
```

### 3.1 Rôle applicatif et permissions des migrations [qualifié localement]

L'application exécute `001_init.sql` **à chaque démarrage** (sous `pg_advisory_xact_lock(105001)`). Observé localement avec PostgreSQL 17 et des rôles non superutilisateurs :

| Rôle de `DATABASE_URL` | Résultat |
| --- | --- |
| rôle sans `CREATE` sur le schéma `public` (défaut PostgreSQL 15+), base vide | **refus au démarrage** : `permission denied for schema public` (42501) |
| rôle **propriétaire de la base**, non superutilisateur | démarrage OK, crée les 3 tables ; redémarrage OK |
| rôle DML seul (`USAGE` + `SELECT/INSERT/UPDATE/DELETE`), tables déjà créées | **refus** : `permission denied for schema public` — `CREATE TABLE IF NOT EXISTS` exige le droit `CREATE` même si la table existe |

Conséquence : au SHA retenu, **un rôle unique propriétaire de la base** est nécessaire ; la séparation rôle de migration / rôle d'exécution n'est pas possible sans PR applicative (divergence remontée). Ne pas utiliser l'utilisateur maître RDS comme `DATABASE_URL`.

Création du rôle, depuis le réseau privé, par une **tâche Fargate ponctuelle** utilisant l'image PostgreSQL du verrou (`$POSTGRES_IMAGE`, même SG que l'app, mêmes subnets), le mot de passe maître lu depuis un secret :

```sql
CREATE ROLE guildops LOGIN PASSWORD '<généré openssl rand -hex 16>' NOSUPERUSER NOCREATEDB NOCREATEROLE;
CREATE DATABASE guildops OWNER guildops;
```

`psql` doit aussi vérifier le certificat : `sslmode=verify-full sslrootcert=<bundle RDS>` (même méthode qu'en § 4).

## 4. TLS vers RDS avec vérification du certificat et du nom [qualifié localement, non qualifié sur RDS]

Comportement **observé** de l'artefact (pg 8.16.3, pg-connection-string 2.14.1, Node 22.23.5) face à PostgreSQL 17 en TLS avec une CA de labo (17 cas, `qualification/lot-d/logs/tls-pg/`) :

| `DATABASE_URL` / environnement | Bonne CA, bon nom | Mauvaise CA | Mauvais nom |
| --- | --- | --- | --- |
| `sslmode=verify-full&sslrootcert=FICHIER` | **accepté** (TLSv1.3) | **refusé** `UNABLE_TO_VERIFY_LEAF_SIGNATURE` | **refusé** `ERR_TLS_CERT_ALTNAME_INVALID` |
| `sslmode=verify-full` + `NODE_EXTRA_CA_CERTS=FICHIER` | accepté | refusé | refusé |
| `sslmode=verify-full` sans CA fournie (CA non publique) | refusé | — | — |
| `sslmode=require` (sans `uselibpqcompat`) | se comporte **comme verify-full** (+ avertissement de dépréciation) : refusé sans CA, refusé sur mauvais nom | | |
| `uselibpqcompat=true&sslmode=require` | **accepté sans aucune vérification** : à proscrire | | |
| sans `sslmode` / `sslmode=disable` | refusé **par le serveur** (`hostssl` seul : `no pg_hba.conf entry … no encryption`) | | |

À retenir : **toujours écrire `sslmode=verify-full` explicitement**. `require` vérifie aujourd'hui par accident de version (pg v9 / pg-connection-string v3 adopteront la sémantique libpq, sans vérification).

**Le problème RDS** : la CA RDS (`rds-ca-rsa2048-g1`, etc.) **n'est pas** dans le magasin de Node de l'image (vérifié : « Amazon RDS » absent des 116 racines intégrées ; « Amazon Root CA 1 » présent mais ce n'est pas la CA des instances RDS). Il faut donc fournir le bundle RDS **à l'image en lecture seule, sans la modifier**. Options :

| Option | Image modifiée ? | Statut |
| --- | --- | --- |
| **Adaptateur de lancement** : le bundle régional est passé en variable `PG_CA_PEM` (non secrète), la commande du conteneur l'écrit dans `/tmp` (volume éphémère) puis lance le serveur ; `DATABASE_URL=…?sslmode=verify-full&sslrootcert=/tmp/pg-ca.pem` | non (même digest, seule la commande change) | **qualifié localement** (cas 15-17 : accepté / refusé mauvaise CA / refusé mauvais nom), rootfs en lecture seule |
| Image dérivée `FROM …@digest` + `COPY bundle` | **oui** : nouveau digest | interdit sans PR, requalification et décision (CA-A2) |
| Volume EFS contenant le bundle | non | coût et complexité ; non recommandé |

**Décision D2 à prendre par le formateur** : accepter l'adaptateur (comparable à l'adaptateur de lancement du lot B). Limite : la taille d'une définition de tâche ECS est bornée ; utiliser le **bundle de la région** (`https://truststore.pki.rds.amazonaws.com/<region>/<region>-bundle.pem`), pas le bundle global, et vérifier sa taille au préflight. Contrôler l'empreinte du bundle téléchargé et la consigner.

## 5. Secret, définition de tâche, service

**Secret** (Secrets Manager, nom `"$B/database-url"`) contenant **uniquement** l'URL complète :
`postgres://guildops:<mdp hex>@<endpoint RDS>:5432/guildops?sslmode=verify-full&sslrootcert=/tmp/pg-ca.pem`
Créer la valeur depuis un fichier en mode 600 supprimé ensuite (`--secret-string file://…`), jamais en argument visible. Le mot de passe hexadécimal évite tout encodage d'URL. La rotation automatique est **désactivée** (elle désynchroniserait l'URL).

**Rôle d'exécution** (approuvé, P8) : `AmazonECSTaskExecutionRolePolicy` (pull ECR, logs) **+** `secretsmanager:GetSecretValue` limité à l'ARN du secret (+ `kms:Decrypt` si clé gérée par le client). Aucun rôle de tâche (option B : rôle de tâche avec `ssmmessages:*` pour ECS Exec, rien d'autre).

**Définition de tâche** (extrait, à adapter, Fargate Linux/X86_64, `awsvpc`, 0,25 vCPU / 0,5 Go) :

```json
{
  "family": "guildops-BINOME",
  "requiresCompatibilities": ["FARGATE"], "networkMode": "awsvpc", "cpu": "256", "memory": "512",
  "runtimePlatform": { "operatingSystemFamily": "LINUX", "cpuArchitecture": "X86_64" },
  "executionRoleArn": "arn:aws:iam::<compte>:role/<role-execution-approuve>",
  "volumes": [{ "name": "tmp" }],
  "containerDefinitions": [{
    "name": "app", "essential": true,
    "image": "<URI>@sha256:da0932d9902936771451af84003aadc1a595473fb4e13e64eaab2810f8e64978",
    "user": "1000", "readonlyRootFilesystem": true,
    "linuxParameters": { "capabilities": { "drop": ["ALL"] }, "initProcessEnabled": true },
    "mountPoints": [{ "sourceVolume": "tmp", "containerPath": "/tmp" }],
    "portMappings": [{ "containerPort": 8080, "protocol": "tcp" }],
    "entryPoint": ["sh", "-c"],
    "command": ["printf '%s\\n' \"$PG_CA_PEM\" > /tmp/pg-ca.pem && exec node src/server.mjs"],
    "environment": [{ "name": "PG_CA_PEM", "value": "<contenu du bundle régional RDS>" }],
    "secrets": [{ "name": "DATABASE_URL", "valueFrom": "arn:aws:secretsmanager:<region>:<compte>:secret:guildops-BINOME/database-url-XXXX" }],
    "healthCheck": { "command": ["CMD", "node", "-e", "fetch('http://localhost:8080/readyz').then(r=>process.exit(r.ok?0:1)).catch(()=>process.exit(1))"],
                     "interval": 10, "timeout": 5, "retries": 3, "startPeriod": 30 },
    "logConfiguration": { "logDriver": "awslogs", "options": {
      "awslogs-group": "/infal105/guildops-BINOME", "awslogs-region": "<region>", "awslogs-stream-prefix": "app" } }
  }]
}
```

Le groupe de logs est créé **avant** (`aws logs create-log-group` puis `put-retention-policy --retention-in-days 1`). Le secret apparaît dans l'environnement du processus (limite connue, identique au lot B) mais **pas** dans la définition de tâche, ni dans `describe-tasks`, ni dans les logs.

**Service** : 1 tâche, `assignPublicIp` selon P9, SG `sg-<B>-app`, subnets fournis ; option A : cible d'un groupe cible IP (port 8080, contrôle de santé `/readyz`), écouteur 443 + règle `/metrics` → réponse fixe 404, SG d'entrée = CIDR école. Démarrage : la migration s'exécute avec le rôle `guildops` (§ 3.1).

## 6. Vérifications CA-D2 / CA-D3 (à exécuter et consigner ; NON EXÉCUTÉES ici)

| # | Contrôle | Commande / méthode | Attendu |
| --- | --- | --- | --- |
| V1 | Image réellement exécutée | `aws ecs describe-tasks … --query 'tasks[0].containers[0].imageDigest'` | `sha256:da0932d9…` |
| V2 | App connectée, schéma créé, **mode postgresql** | logs CloudWatch : `GuildOps Web prêt — postgresql` | présent ; aucune mention volatile |
| V3 | TLS effectif côté DB | tâche ponctuelle psql : `select ssl, version from pg_stat_ssl join pg_stat_activity using(pid) where usename='guildops'` | `t`, TLSv1.2+ |
| V4 | **Refus mauvaise CA** (environnement de test du binôme) | redéployer une révision de test avec `PG_CA_PEM` = CA quelconque | tâche arrêtée, `UNABLE_TO_VERIFY_LEAF_SIGNATURE` |
| V5 | **Refus mauvais nom** | révision de test avec l'**adresse IP** privée de l'instance à la place du nom | arrêt, `ERR_TLS_CERT_ALTNAME_INVALID` |
| V6 | DB non publique | `describe-db-instances` → `PubliclyAccessible=False` ; SG db : seule source `sg-<B>-app` ; essai depuis le poste : échec | conforme |
| V7 | HTTPS depuis le navigateur autorisé, parcours complet | créer un aventurier fictif, accepter et terminer « Bienvenue à la guilde », badge, recharger | badge 1 après rechargement |
| V8 | Invariant commun par le point d'entrée | `node qualification/lib/invariant.mjs setup/verify --target cloud=https://<entrée>` (jeton jamais affiché) | PASS |
| V9 | **Recréation de l'app** | `aws ecs update-service --force-new-deployment` ; attendre la nouvelle tâche (ID différent) ; `invariant.mjs verify` avec le **même fichier d'état** | même joueur, rejeu identique, badge 1 |
| V10 | /metrics non publié | `curl https://<entrée>/metrics` | 404 (option A) |
| V11 | /metrics interne | ECS Exec : `node -e "fetch('http://localhost:8080/metrics')…"` | `guildops_storage_ready{…} 1` |
| V12 | Pas de secret dans les preuves | `grep` du mot de passe et du jeton dans les captures/logs exportés | aucun |
| V13 | Sondes | santé du conteneur et du groupe cible | healthy |

Aucun test de charge sur AWS sans autorisation spécifique (CA-D4). Si seul `/healthz` est joignable ou si l'accès n'est possible que par la console, classer **déploiement partiel**, pas de GO nominal.

## 7. Coûts — ESTIMATIONS, pas des mesures (CA-D4)

Relevé du **30/11/2026** sur les pages publiques AWS. Les tableaux régionaux n'ont **pas** pu être lus automatiquement : les montants ci-dessous sont les **exemples us-east-1 / us-east-2 affichés sur les pages**, donc un **ordre de grandeur** ; la région validée peut différer. **Tous les prix de la région validée, et en particulier RDS, sont à relever dans le [calculateur AWS](https://calculator.aws/) pour la région validée par le formateur, avant le préflight P5.**

| Poste | Hypothèse TP (3 h, 1 binôme) | Prix public relevé (exemple de page) | Estimation |
| --- | --- | --- | --- |
| Fargate 0,25 vCPU + 0,5 Go | 3 h | 0,000011244 $/vCPU·s ; 0,000001235 $/Go·s ([source](https://aws.amazon.com/fargate/pricing/)) | ≈ 0,04 $ |
| RDS PostgreSQL micro Single-AZ + 20 Go | 3 h (facturé à l'heure tant que l'instance existe) | **à relever dans le calculateur AWS pour la région validée par le formateur** ; seule donnée publique relevée : crédits CPU des classes T, 0,075 $/vCPU·h en cas de dépassement, toutes régions ([source](https://aws.amazon.com/rds/postgresql/pricing/), 30/11/2026) | à relever |
| ECR | ~ 100 Mo stockés quelques heures | 0,10 $/Go·mois (exemple, [source](https://aws.amazon.com/ecr/pricing/)) | < 0,01 $ |
| CloudWatch Logs | < 50 Mo | ~ 0,50 $/Go ingéré (non vérifié mot pour mot, [source](https://aws.amazon.com/cloudwatch/pricing/)) | < 0,05 $ |
| Secrets Manager | 1–2 secrets, quelques heures | 0,40 $/secret·mois, 0,05 $/10 000 appels ([source](https://aws.amazon.com/secrets-manager/pricing/)) | < 0,01 $ (proratisé) |
| IPv4 publique (si P9 = IP publique) | 1 adresse, 3 h | 0,005 $/h ([source](https://aws.amazon.com/vpc/pricing/)) | 0,015 $ |
| ALB (option A) | 3 h | 0,0225 $/h + 0,008 $/LCU·h (exemple us-east-1, [source](https://aws.amazon.com/elasticloadbalancing/pricing/)) | ≈ 0,07–0,10 $ |
| Endpoints VPC (si P9 = endpoints, **à créer uniquement s'ils sont prévus**) | ~4 endpoints × 2 AZ | ~0,01 $/h par interface (exemple, [source](https://aws.amazon.com/privatelink/pricing/)) | ≈ 0,24 $ |
| NAT Gateway | **interdit d'improviser** | 0,045 $/h + 0,045 $/Go (exemple us-east-2) | — |

Coûts annexes à ne pas oublier : instantanés RDS conservés (supprimer le snapshot final ou le refuser explicitement), sauvegardes, logs non expirés, IP publiques oubliées. **Une instance RDS oubliée coûte en continu.**

## 8. Nettoyage vérifié (25 min réservées)

Dans cet ordre, uniquement les ressources du binôme (tag `binome=<id>`), en consignant chaque sortie :

```bash
aws ecs update-service --cluster "$B" --service "$B" --desired-count 0
aws ecs delete-service --cluster "$B" --service "$B" --force
aws ecs list-tasks --cluster "$B"                                  # vide
# Option A : écouteurs, ALB, groupe cible (attendre la suppression)
aws rds delete-db-instance --db-instance-identifier "$B-db" --skip-final-snapshot --delete-automated-backups
aws rds wait db-instance-deleted --db-instance-identifier "$B-db"
aws rds describe-db-snapshots --query "DBSnapshots[?contains(DBSnapshotIdentifier,'$B')]"   # vide
aws ecs deregister-task-definition --task-definition "$B:<rev>"     # chaque révision
aws ecs delete-cluster --cluster "$B"
aws secretsmanager delete-secret --secret-id "$B/database-url" --force-delete-without-recovery
aws logs delete-log-group --log-group-name "/infal105/$B"
aws ecr delete-repository --repository-name "$B" --force
aws ec2 delete-security-group --group-id <sg db, app, entrée>      # après détachement des ENI
aws resourcegroupstaggingapi get-resources --tag-filters Key=binome,Values=<id>   # doit être vide
docker logout "${URI%%/*}"
```

Vérifier aussi les interfaces réseau orphelines et les IP publiques. **Ne jamais supprimer** VPC, subnets, rôles ou endpoints partagés. Si une suppression échoue : **alerter immédiatement le formateur** avec l'identifiant et l'erreur.

## 9. Ce qui reste NON QUALIFIÉ

- Tout le parcours AWS (aucune création) : droits réels, quotas, délais de provisionnement (RDS : souvent 5 à 15 min, à mesurer), comportement ECS/ECR, coût réel.
- Acceptation d'un index OCI avec attestation de provenance par ECR/ECS (attendu, non vérifié).
- Taille du bundle RDS régional vis-à-vis des limites de la définition de tâche.
- Valeur effective de `rds.force_ssl` et CA de l'instance au moment du TP.
- Décisions D1 (point d'entrée HTTPS) et D2 (adaptateur de CA) ; séparation des rôles SQL impossible au SHA retenu.
- Option B (tunnel SSM) : non conforme à « HTTPS dans le navigateur » sans arbitrage.

## Documentation officielle

[ECR : pousser une image](https://docs.aws.amazon.com/AmazonECR/latest/userguide/docker-push-ecr-image.html) · [ECS Fargate](https://docs.aws.amazon.com/AmazonECS/latest/developerguide/AWS_Fargate.html) · [Secrets dans ECS](https://docs.aws.amazon.com/AmazonECS/latest/developerguide/specifying-sensitive-data-secrets.html) · [Rôle d'exécution](https://docs.aws.amazon.com/AmazonECS/latest/developerguide/task_execution_IAM_role.html) · [RDS et SSL/TLS](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/UsingWithRDS.SSL.html) · [PostgreSQL sur RDS et SSL](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/PostgreSQL.Concepts.General.SSL.html) · [ECS Exec](https://docs.aws.amazon.com/AmazonECS/latest/developerguide/ecs-exec.html) · [Calculateur](https://calculator.aws/)
