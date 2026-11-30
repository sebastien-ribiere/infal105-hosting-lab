# TP05 — Déploiement cloud : choisir et vérifier un parcours

**Un seul fournisseur par binôme.** Ce guide organise le TP de 170 min (35 + 80 + 55) ; les procédures sont des propositions à valider sur les comptes CESI, pas des preuves d'exécution.

| Phase | Durée | Résultat attendu |
| --- | ---: | --- |
| J2 — Préflight et comparaison | 35 min | Compte, droits, région, quota, coût et stratégie de nettoyage validés |
| J2 — Registre et début de déploiement | 80 min | Image publiée et digest relevé ; déploiement commencé si autorisé |
| J3 — Vérification et exploitation | 30 min | HTTP, logs, configuration et limites ; inventaire pour TP07 |
| J3 — Nettoyage | 25 min | Ressources supprimées ou incident de suppression signalé |

## Avant toute création

1. Confirmer avec le formateur le compte pédagogique, la région, les crédits, la durée de vie et le responsable du nettoyage. Aucun compte bancaire personnel.
2. Vérifier les droits de création **et de suppression**, les quotas, les identités d'exécution, le réseau et les ressources annexes facturables. Si le budget ou les droits ne sont pas établis, prendre la variante locale.
3. Compléter [COMPARATIF_OFFRES.csv](COMPARATIF_OFFRES.csv) pour les deux offres sur un périmètre commun : registre privé, un conteneur API, accès contrôlé, logs, durée et ressources. Distinguer coût du parcours minimal et coût d'une architecture complète avec DB privée, sauvegarde et disponibilité cible. Sources et dates obligatoires.
4. Choisir [AWS ECR / ECS Fargate](AWS_ECR_FARGATE.md) ou [Azure ACR / Container Apps](AZURE_ACR_CONTAINER_APPS.md). AWS utilise une tâche autonome avec accès réseau restreint ; Azure utilise une application à ingress interne. Ces deux configurations démontrent le déploiement, mais ne sont pas fonctionnellement identiques : noter ces différences dans la comparaison.

## Pendant le déploiement

Suivre uniquement le parcours choisi, bloc par bloc. Garder un inventaire des ressources créées dès le premier bloc. En cas de refus, conserver l'erreur sans secrets et demander au formateur ; ne pas élargir les droits ou l'exposition réseau. Si la séance arrive au créneau de nettoyage, interrompre les créations et supprimer ce qui existe.

Le parcours minimal ne déploie pas de PostgreSQL cloud : healthz 200 et readyz 503 sont attendus. Aucun test de lecture/écriture cloud ne doit être déclaré réussi. Les extensions DB privées ne sont envisageables qu'avec un plan spécifique approuvé (TLS, secrets, droits SQL, coût, suppression). Aucune base publique.

## Variante sans droits cloud

1. Relancer Compose ou kind selon le cahier, vérifier healthz, readyz et lecture/écriture ; relever la référence de l'image locale et son ID. Un ID local n'est pas un digest de registre publié.
2. Dessiner l'équivalent AWS et Azure à périmètre comparable. Annoter registre, compute, identités, réseau, logs, DB et sauvegardes ; distinguer objets locaux observés et objets cloud non créés.
3. Pour chaque bloc du parcours cloud choisi, indiquer les droits requis, la cause du blocage si connue, les preuves qu'il faudrait recueillir et les ressources à supprimer. Estimer les coûts à partir des calculateurs officiels, ou préciser pourquoi ils ne sont pas vérifiables.
4. Nettoyer l'environnement local selon les règles de TP01 ou TP04. Cette activité démontre une faisabilité locale et une analyse de migration, **pas** un déploiement cloud.

## Preuves et transition vers TP07

| Ressource / action | Créée, projetée ou refusée | Identifiant / preuve datée | Dépendances / droits | Coût estimé / inconnu | Statut de nettoyage |
| --- | --- | --- | --- | --- | --- |
| À compléter | | | | | |

Rendre le comparatif, le schéma (objets réels en trait plein, projetés en pointillés), tag/digest si publié, logs, résultats HTTP, limites et inventaire avant/après. Conserver les captures et identifiants non secrets **avant** de supprimer : TP07 partira de cet inventaire et de ces preuves, sans recréer les ressources cloud. Si une suppression est refusée, prévenir immédiatement le formateur. La décision GuildOps reste conditionnée aux exigences non vérifiées.
