# TP05 — héberger le vrai MMO : point d'entrée

Objectif : héberger **le vrai jeu** (artefact du lot A, par digest) avec sa base PostgreSQL, puis comparer responsabilités, réseau, IAM, coûts, journaux, persistance et réversibilité. Un fournisseur par binôme.

## Exécuté ou seulement documenté ?

| Parcours | Statut | Document |
| --- | --- | --- |
| AWS : ECR privé, ECS Fargate, RDS PostgreSQL privée | **documenté, NON EXÉCUTÉ** (aucune ressource créée) | [AWS_ECR_FARGATE.md](AWS_ECR_FARGATE.md) |
| Azure : ACR privé, Container Apps, PostgreSQL Flexible Server privée | **documenté, NON EXÉCUTÉ** (aucune ressource créée) | [AZURE_ACR_CONTAINER_APPS.md](AZURE_ACR_CONTAINER_APPS.md) |
| TLS PostgreSQL vérifié avec le client réel de l'artefact (CA de labo) | **exécuté localement** | [qualification/lot-d](../qualification/lot-d/RAPPORT.md) |
| Repli « hébergeur simulé » Caddy HTTPS | **exécuté et qualifié localement** | [deploy/fallback](../deploy/fallback/README.md) |

Un parcours documenté n'est pas un parcours validé : ses résultats n'existeront qu'après exécution par un binôme autorisé, preuves à l'appui.

## Règles communes

- **Aucune création** sans préflight complet : compte pédagogique, service autorisé, région, quotas, budget, propriétaire, droit de suppression, **accès navigateur contrôlé confirmé**. Pas de création par CI, pas de compte personnel.
- **Mode volatile interdit comme preuve** : `GUILDOPS_VOLATILE=1` démarre sans base ; il ne prouve ni persistance, ni session, ni récompense, ni réplication. Le parcours nominal exige `DATABASE_URL` vers une PostgreSQL **privée**.
- **TLS vers la base vérifié** : `sslmode=verify-full` explicite. Ne jamais neutraliser la vérification (`uselibpqcompat=true&sslmode=require`, `no-verify`). Une CA non publique (RDS) doit être fournie sans modifier l'image.
- Aucune base publique, aucune règle 0.0.0.0/0 vers le jeu, aucun NAT / load balancer / cluster managé improvisé, aucun compte administrateur de contournement.
- Secret `DATABASE_URL` par le mécanisme du fournisseur, jamais dans Git, une capture, un journal ou une ligne de commande visible. Mots de passe générés (`openssl rand -hex 16`).
- `/metrics` non publié. Le jeton de session du jeu est un mécanisme de laboratoire, pas une authentification de production : aucune donnée réelle, aucune exposition libre.
- Coûts : estimations datées et sourcées, **séparées des mesures**. Aucun test de charge cloud sans autorisation spécifique.
- **Nettoyage obligatoire** (25 min réservées), vérifié par inventaire ; échec de suppression = alerte immédiate du formateur.

## Choisir

1. Préflight validé pour AWS **ou** Azure → suivre le guide du fournisseur, cocher chaque point, consigner les preuves.
2. Sinon → [repli local qualifié](../deploy/fallback/README.md), en indiquant explicitement ce qu'il ne prouve pas (IAM, zones, facturation).

Comparer à périmètre égal avec le [comparatif](COMPARATIF_OFFRES.csv) (prix datés, à recontrôler).

## Décisions ouvertes (formateur)

- **D1** AWS : point d'entrée HTTPS (ALB + ACM avec domaine, ou tunnel SSM classé partiel).
- **D2** AWS : fourniture de la CA RDS à l'image par adaptateur de lancement (qualifié localement) ou autre voie.
- **D3** Azure : `/metrics` exposé par l'ingress Container Apps (accepter l'écart, frontal Caddy dédié, ou ingress interne).
- Rôle SQL : au SHA retenu, l'application exige le droit `CREATE` sur le schéma à chaque démarrage ; séparation migration/exécution impossible sans PR applicative.

## TP06 — Kubernetes managé (optionnel)

Parcours substitutif, uniquement sur consigne du formateur : ne pas ajouter de temps au TP05 ni créer un cluster managé sans autorisation explicite. À partir du cluster kind du TP04 et d'une offre EKS ou AKS, dresser une comparaison des responsabilités du plan de contrôle, nœuds, réseau, stockage, identités, mise à niveau, sauvegarde et coûts. Reprendre le registre d'exigences, le comparatif cloud et les preuves TP04 ; identifier trois écarts de responsabilité et deux vérifications nécessaires avant de recommander l'offre. Aucun cluster managé n'a été exécuté dans la qualification : une analyse documentaire ne vaut pas preuve de déploiement. Si l'offre n'est pas autorisée, rendre la comparaison seule, sans création de ressources. Le formateur fixe la durée à l'intérieur du créneau TP05/TP06.
