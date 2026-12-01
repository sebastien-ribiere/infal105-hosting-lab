# INFAL105 — Héberger le véritable MMO GuildOps

**Version intégrée dans `main` le 01/12/2026 — validation technique de la diffusion encore requise.**

Ce dépôt est le kit pédagogique de stratégie d'hébergement du véritable jeu navigateur [mmo-GuildOps](https://github.com/sebastien-ribiere/mmo-GuildOps). Le code, Dockerfile, Compose, migrations, tests métier et scripts de mesure et de restauration appartiennent au dépôt du jeu. Aucun serveur Python de substitution n'est distribué dans cette version.

## Point de départ

- [Cahier étudiant — version de validation](TP_ETUDIANTS.md) : mandat, progression, état des parcours et étude finale.
- [Démarrage sur la version épinglée](docs/DEMARRAGE_MMO.md) : choix du mode de démarrage et lien vers les fiches du socle.
- [Référence source et artefacts](guildops.lock.json) : SHA Git fixe, bases et image MMO figées par digest (`linux/amd64`) ; [procédure OCI](oci/README.md) et [qualification du lot A](qualification/lot-a/RAPPORT.md). Artefacts a et b diffusés sur GHCR public (`ghcr.io/sebastien-ribiere/guildops-mmo`, tirage anonyme par digest) : [lot E](qualification/lot-e/RAPPORT.md).
- [Déroulé](DEROULE_3_JOURS.md) et [état de qualification](VALIDATION_ET_LIMITES.md).
- [Comparatif cloud](cloud/COMPARATIF_OFFRES.csv) et [conditions de déploiement](cloud/DEPLIEMENT_GUIDE.md).

Les guides [Swarm (TP03)](deploy/swarm/README.md), [kind (TP04)](deploy/kind/README.md) et [hébergement (TP05/TP06)](cloud/DEPLIEMENT_GUIDE.md) sont intégrés. Swarm, kind et le fallback Caddy sont qualifiés en laboratoire Linux amd64 ; AWS/Azure restent documentés, non exécutés. Le registre de diffusion et la recette des postes CESI restent des préconditions de diffusion. Ne pas utiliser les configurations et scripts de l'ancien laboratoire Python pour les réaliser. Les PDF et DOCX de validation ont été produits à partir de `7df0270`. Les exports définitifs seront actualisés après validation du registre et de la recette étudiante.

## Architecture réelle

Navigateur (Three.js, repli 2D) → application Web/API Node 22 → PostgreSQL 17. La progression durable inclut session, quête et récompense. L'hébergeur local ajoute un frontal Caddy HTTPS. Le tag retenu possède une quête jouable et ne comprend pas les évolutions graphiques ou les trois nouvelles quêtes ultérieures.

Les hypothèses du Grand Tournoi sont fictives. Les preuves doivent distinguer résultats observés, objectifs et inconnues. Pas de compte bancaire personnel, de données réelles ni de secrets dans Git. Manipulations destructives sur piles dédiées uniquement.

## Historique

L'ancien kit et ses PDF/DOCX restent dans Git au [commit historique](https://github.com/sebastien-ribiere/infal105-hosting-lab/tree/65216a4166bbaa3dbca686b89cd6c6e1dfe05a12). La [PR #1](https://github.com/sebastien-ribiere/infal105-hosting-lab/pull/1) est une réserve de travail historique : son API Python, ses scripts et ses instructions techniques ne sont pas le parcours actif du MMO. La convergence a été intégrée dans `main` par la [PR #2](https://github.com/sebastien-ribiere/infal105-hosting-lab/pull/2). L'ancien laboratoire reste consultable dans l'historique ; sa CI Python a été retirée. Le fallback Caddy constitue le parcours pratique par défaut ; AWS/Azure sont conditionnels.
