# Rapport de requalification — baseline candidate `4ea018b` (2026-12-02)

## Verdict : NO-GO en l'état — GO technique recommandé sous conditions
Deux lots **n'ont pas été rejoués** (C kind, E parcours qualifié) parce qu'ils exigent les artefacts diffusés sur GHCR, que seul le formateur peut décider de publier. Aucun contrôle n'a été assoupli pour contourner ce blocage. Tout ce qui pouvait être exécuté sans publier a été exécuté : **aucun échec résiduel**. Le verdict passe à GO si les conditions de la section 5 sont remplies.

## 1. Faits vérifiés (exécutés, preuves dans `logs/`)
| Contrôle | Résultat | Preuve |
| --- | --- | --- |
| Tests unitaires + PostgreSQL (SHA exact) | **67/67 PASS, 0 ignoré** | `01-npm-test.log` |
| Migration ancienne → nouvelle base (copie isolée), conservation, rejeu idempotent, retour arrière | **24/24 PASS** | `migration/` |
| Build a et b, `verify-image.sh` | **PASS a et b** ; négatif KO ; a/b mêmes calques, label seul différent | `oci/` |
| Lot A (compose épinglé, E2E 3D/2D/repli/héritage, charge, panne DB, sauvegarde/restauration + négatif, hébergeur Caddy) | **25/25 PASS** | `lot-a-recette/` |
| Lot B Swarm (update, rollback, invariant, charge, nettoyage) | **41/41 PASS** | `lot-b-swarm/` |
| Lot D fallback Caddy | **12/12 PASS** | `lot-d-fallback/` |
| Préflight étudiant : tests de non-régression | **23/23 PASS** (13 détectent la mutation) | `preflight-tp/` |
| Parcours étudiant TP00/TP01 en `local-build`, moteur vierge, vrai `tp-env.sh` | **13/13 PASS** | `etudiant-local-build/` |
| Contenu servi par le conteneur : `GET /api/quests` = 4 entrées, GLB `BLD_Village`, portrait `clovis-scrum` | PASS (étape 13) ; 23 GLB + 12 portraits dans l'image | `etudiant-local-build/`, `oci/07-contenu-a.txt` |

Essais antérieurs conservés, **non masqués** : `lot-d-fallback-essai1-port-non-publie` (port 18130 non publié par le moteur isolé), `lot-d-fallback-essai2-reseau-transitoire` (coupure Docker Hub), `lot-b-swarm-essai1-schema-attendu-obsolete` (assertion figée sur l'ancien schéma). Le premier passage de la migration avait échoué pour un défaut de mon script ; ses logs n'ont pas été conservés.

## 2. Adaptations de recettes (justifiées par l'évolution du MMO, exigences non diminuées)
1. `deploy/swarm/recette.sh` : schéma attendu = **exactement** `interactions,inventory,players,quest_progress,schema_migrations` **et** `schema_migrations = 001,002` après 3 démarrages simultanés (exigence renforcée).
2. `deploy/fallback/recette.sh` : contrôle du port hôte réservé au moteur local (même règle que le lot A) ; sur moteur isolé, vérifie l'absence de publication homonyme.
3. `qualification/lot-a/moteur-isole.sh` : port 18130 ajouté aux ports relayés.
Les scripts rejoués sont ceux du HEAD du kit (garde-fou `qa_kit_clean`).

## 3. Non exécuté, bloqué ou hors périmètre
| Élément | Statut | Cause / conséquence |
| --- | --- | --- |
| **Lot C kind** | **BLOQUÉ** | la recette exige `GUILDOPS_IMAGE_SOURCE=approved` et le tirage anonyme de la révision a sur `ghcr.io` (aucun miroir). Non publiée → non rejouable. TP04 non requalifié. |
| **Lot E parcours qualifié** (tirage anonyme GHCR, `recette-etudiant.sh`) | **BLOQUÉ** | idem. Le mode `qualified` n'est pas utilisable par les étudiants tant que la promotion n'est pas faite. |
| Lot D `tls-pg.sh` (TLS PostgreSQL, 20 cas) | non rejoué | aucun changement du driver/Dockerfile (hypothèse : preuve toujours valable) |
| Cloud AWS/Azure | non exécuté | inchangé ; digests mis à jour dans les guides |
| **Postes CESI**, WSL2, proxy, téléchargement à froid sur poste, durée réelle | **non réalisés** | aucun test sur autre environnement ne s'y substitue |
| Moteur Docker froid (`docker pull` à froid depuis GHCR) | non réalisé | dépend de la publication |
| macOS/arm64 | non construit | `linux/amd64` seulement (inchangé) |
| Temps de téléchargement | non mesuré | taille comprimée : 100,1 Mo (+10,2 Mo) |
| Régénération des exports PDF/DOCX des supports | **non faite** (consigne) | sources à valider d'abord |

## 4. Hypothèses, limites, écarts à traiter
- **Hypothèse** : la candidate de ce kit est identique pour `a` et `b` hors label (vérifié) ; la sémantique update/rollback est donc inchangée.
- **Limite connue** : reconstruction non reproductible bit à bit (caches `/root/.npm`, `/tmp/node-compile-cache`) ; on diffuse l'artefact par digest.
- **Écart 1** : `qualification/lib/qa-lib.sh` n'exige pas `quest_progress.count`, `checksum.quest_progress`, `schema_migrations` parmi les rubriques d'intégrité obligatoires (le `diff` les compare tout de même). Correction proposée, non faite.
- **Écart 2** : le pilote d'invariant ne vérifie pas la persistance d'une quête à étapes entre répliques. Couvert côté jeu (tests PostgreSQL), pas côté kit.
- **Écart 3** : les documents étudiants citent des URL GitHub vers le dépôt du jeu au nouveau SHA ; leur ouverture n'a pas été testée (fichiers vérifiés présents dans le SHA).
- **Constat** : la pile TP01 de l'utilisateur sur l'hôte a été recréée à 09:04 depuis son checkout, avec l'image candidate de mon registre de labo (`127.0.0.1:5105`) ; je n'en suis pas l'auteur. Ce registre reste actif tant qu'elle en dépend.
- Mon outillage a créé un conteneur `infal105-registry` sur l'hôte (données : `work/registre-cand`, hors de votre volume `infal105-registry-data`, intact).

## 5. Décisions qui restent au formateur
1. **Publier** les index a et b candidats sur GHCR sans reconstruction (procédure : `PROMOTION.md`).
2. **Rejouer** lots C et E (`qualified`) après publication, puis trancher.
3. Fusionner la PR #15 seulement après (1) et (2) ; **sinon `main` casserait le mode `qualified`**.
4. Décider du sort de l'ancienne baseline (tag, images conservés : rien n'a été supprimé).
5. Valider le poids du clone (≈ 72 Mo) et de l'image sur le réseau CESI.
6. Accepter ou corriger les écarts 1 et 2.
