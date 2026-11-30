# TP05 — hébergement du vrai MMO : contrat en préparation

Ne pas appliquer les anciens guides de la mini-API Python. Le MMO Node nécessite DATABASE_URL au démarrage en mode persistant. L'application cloud doit être jouable et conserver les sessions, quêtes et inventaires ; PostgreSQL privée et accès contrôlé, TLS vérifié, secrets gérés et nettoyage obligatoire. Le mode volatile ne constitue pas un déploiement nominal.

Comparer AWS ECR/ECS Fargate/RDS et Azure ACR/Container Apps/PostgreSQL Flexible Server à périmètre commun à l'aide du [comparatif](COMPARATIF_OFFRES.csv). Aucune création avant validation des droits, quotas, compte, région, coût et suppression. Ne pas exposer librement le jeu de laboratoire sur Internet.

En l'absence de droits ou de parcours cloud qualifié, utiliser le [fallback Caddy de la baseline](https://github.com/sebastien-ribiere/mmo-GuildOps/blob/5366851565468f589b68f44b72eea4050ace2d04/deploy/hebergeur-local/README.md) dans une pile dédiée. Ce n'est pas un cloud. Conserver les preuves, préciser les limites et relever le nettoyage.

Les procédures opérationnelles cloud restent à adapter et à qualifier. Aucune dépense ni ressource créée ici.
