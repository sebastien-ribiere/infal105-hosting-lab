# INFAL105 — Cahier de travaux pratiques

**MMO GuildOps | chantier de convergence | baseline candidate 4ea018b (02 décembre 2026)**

**Document de travail non diffusable en l'état.** Le programme TP00–TP08 est conservé. Les énoncés opérationnels sont réunis ci-dessous ; la recette sur poste CESI et l'accès aux artefacts restent à confirmer ; les anciens protocoles Python ne doivent pas être exécutés sur le MMO.

## Votre mission : héberger le Grand Tournoi GuildOps

Castor & Chimères prépare le Grand Tournoi. Le studio vous demande de recommander une stratégie d'hébergement pour le jeu navigateur, ses sessions, ses quêtes et ses inventaires, sur un horizon de **36 mois**. Vous jouez le rôle de l'équipe chargée de conseiller le studio. Le véritable jeu mmo-GuildOps sert de support aux expériences. Il s'agit d'une version de laboratoire, pas d'un service prêt pour la production.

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


## Votre dossier de travail cumulatif

Utilisez les [modèles de livrables](livrables/README.md) dès l'atelier client : fiche d'exigences E-xx, journal de preuves P-xx, calculs et décision, architecture/exploitation/migration, ADR et synthèse. Référencez les preuves plutôt que de recopier vos résultats à chaque TP. Les modèles sont des aides de travail, pas des livrables supplémentaires notés. Le sujet final, son barème et la limite de quatre pages hors annexes restent inchangés.

## Parcours et ressources

Utiliser la [baseline épinglée](guildops.lock.json), le [démarrage](docs/DEMARRAGE_MMO.md) et le [README du vrai jeu](https://github.com/sebastien-ribiere/mmo-GuildOps/blob/4ea018b9ca4d6e552dca2dcfd8d27120244c7bb1/README.md). Travailler en binôme sur un environnement dédié. Les ressources indiquées ci-dessous sont celles de la version figée, qui possède une quête jouable. L'état de qualification est décrit dans [VALIDATION_ET_LIMITES.md](VALIDATION_ET_LIMITES.md).

| TP | Activité et preuve cible | État |
| --- | --- | --- |
| [TP00 — Préparer l'atelier](docs/TP_SOCLE.md#tp00--préparer-latelier-20-min) | Vérifier les outils, le moteur, le port, la version Git | [Fiche rédigée](docs/TP_SOCLE.md#tp00--préparer-latelier-20-min) ; recette à confirmer |
| [TP01 — Ouverture du premier guichet](docs/TP_SOCLE.md#tp01--ouverture-du-premier-guichet-90--30-min-au-support-actuel) | Déployer Compose, jouer une quête, vérifier session et inventaire après recréation | Procédure source existante ; fiche du socle rédigée ; recette à confirmer |
| [TP02 — Fortifier le village](docs/TP_SOCLE.md#tp02--fortifier-le-village-35-min) | Inspecter image, ports, secrets, comparer les protections du fallback Caddy | Source existante ; fiche du socle rédigée ; recette à confirmer |
| [TP03 — Plusieurs portes vers le village](deploy/swarm/README.md) | Swarm, réplication, update/rollback, sonde et charge bornée | Lot B : 41/41 PASS, environnement dédié requis |
| [TP04 — La faille dimensionnelle](deploy/kind/README.md) | kind, probes, Service, perte ciblée d'un Pod, preuve métier | Lot C : 24 PASS, 1 SKIP (perte du nœud) |
| [TP05 — La Compagnie des Nuages](cloud/DEPLIEMENT_GUIDE.md) | Jeu avec DB privée dans cloud autorisé, ou [fallback local](deploy/fallback/README.md) | Lot D : fallback 12/12 PASS ; cloud non exécuté |
| [TP06 — Kubernetes managé (optionnel)](cloud/DEPLIEMENT_GUIDE.md#tp06--kubernetes-managé-optionnel) | Comparer les responsabilités et les quotas ; déployer seulement si autorisé | Substitutif, non bloquant |
| [TP07 — Vous aviez promis 99,9 %](docs/TP_SOCLE.md#tp07--vous-aviez-promis-999--65-min) | Sonde, métriques, SLI/SLO, responsabilités et reconstruction | Scripts source existants ; fiche du socle rédigée ; recette à confirmer |
| [TP08 — La Compagnie des Nuages ferme boutique](docs/TP_SOCLE.md#tp08--la-compagnie-des-nuages-ferme-boutique-60-min) | Dump, restauration dans une seconde pile, intégrité, session et récompense | Procédure source existante ; fiche du socle rédigée ; recette à confirmer |

Les fiches détaillées des **TP00, TP01, TP02, TP07 et TP08** sont disponibles dans [TP du socle](docs/TP_SOCLE.md). Elles reprennent le véritable MMO et ses outils à la version épinglée ; le lot A a qualifié le socle par digest sur Linux amd64 ; le lot E a diffusé ces artefacts, aux mêmes digests, sur GHCR public (`ghcr.io/sebastien-ribiere/guildops-mmo`, tirage anonyme). Les fiches distinguent l'artefact qualifié et le repli de construction locale ; l'accès HTTPS à `ghcr.io` depuis le réseau CESI et la recette des fiches sur poste CESI restent à valider. Les guides TP03–TP06 sont accessibles dans le tableau. Avant TP03, arrêter la pile Compose sans supprimer son volume ; reprendre TP07 et TP08 avec la même pile et le même mode. Les guides techniques utilisent le checkout `work/mmo-GuildOps` depuis la racine du kit. Le formateur annonce les parcours autorisés, vérifie l'accès à `ghcr.io` et l'isolement ; sans artefact accessible, le repli de construction locale couvre seulement le socle Compose, pas la qualification Swarm/kind/Caddy. Aucune modification du pare-feu, aucun `swarm init` sur un moteur partagé, aucune création cloud sans autorisation.

Les créneaux restent ceux du [déroulé](DEROULE_3_JOURS.md). Les 20 min de charge complémentaire sont facultatives, sans dépassement du créneau prévu ; TP06 se substitue à une partie du TP05. Le fallback Caddy est le parcours pratique par défaut ; AWS/Azure restent conditionnels. Les TP obligatoires ne deviennent pas facultatifs silencieusement. Toute substitution est annoncée par le formateur.

## J3 · Dossier de stratégie et soutenance (100 min)

Rendre une synthèse d'architecture pour le scénario d'hébergement du MMO GuildOps : objectifs, exigences et hypothèses, comparaison des solutions A/B/C, contraintes éliminatoires, matrice pondérée, TCO, sécurité/conformité, exploitation, stratégie de sauvegarde et de sortie, ADR final, preuves expérimentales datées. Si un critère manque de données, écrire **« non vérifié »** et proposer une mesure plutôt que d'inventer un chiffre.

### 1. Architectures candidates

Reprenez la fiche de besoins établie lors de l'atelier « Le client impossible » et les preuves accumulées au fil des TP. Comparez les trois options sur le même périmètre : application Web/API du MMO, PostgreSQL, accès des joueurs, sauvegardes et exploitation.

| Option | Architecture proposée |
| --- | --- |
| A — VM | VM et PostgreSQL administrés par le studio. |
| B — Managé | application Web/API et PostgreSQL managés dans un cloud public. |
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

**Soutenance :** défendez votre recommandation et ses limites, puis répondez aux questions. Le formateur annonce le temps de préparation et la durée des passages selon le nombre d'équipes, dans l'enveloppe globale de 100 minutes. Préparez votre dossier progressivement pendant les TP. Les attendus et le barème restent inchangés.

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


