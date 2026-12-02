# Audit différentiel — baseline `5366851` → candidate `4ea018b`

Source : `git diff 5366851565468f589b68f44b72eea4050ace2d04 4ea018b9ca4d6e552dca2dcfd8d27120244c7bb1` du dépôt `mmo-GuildOps` (20 commits, 434 fichiers, ≈ +26 900 / −220 lignes). Tout ce qui suit est **constaté** (diff ou exécution) sauf mention « hypothèse ».

## 1. Ce qui n'a PAS changé (vérifié)
| Élément | Constat |
| --- | --- |
| `Dockerfile`, `.dockerignore`, `compose.yaml`, `package.json` | identiques |
| `package-lock.json` | même blob `13aa869d…` : aucune dépendance modifiée |
| `scripts/load.mjs`, `scripts/probe.mjs`, `scripts/smoke-compose.mjs` | identiques |
| Variables d'environnement (`.env.example`) | identiques |
| `/healthz`, `/readyz` | contrat inchangé (`readyz` lit toujours `players`) |

## 2. Ce qui a changé
| Domaine | Changement | Effet |
| --- | --- | --- |
| Schéma PostgreSQL | **migration `002_quest_progress.sql`** (table `quest_progress`), table **`schema_migrations`**, migrateur versionné sous verrou advisory 105001 | additif ; **pas de migration inverse** |
| Données de démonstration | seed **3 → 9 joueurs** (les 3 premiers identiques) ; `TRUNCATE` inclut `quest_progress` | `demo-token-golem*, -chapeau*, -pont*` ajoutés |
| Contrat API | `GET /api/quests` : 1 → **4** entrées (welcome inchangée en tête) ; `POST /api/quests/<id>/accept` ; la vue joueur gagne `quests` | additif |
| Métriques | étiquettes `route` : +3 routes `/api/quests/<id>/accept` (ensemble fini) | cardinalité bornée |
| Domaine | un inventaire de quantité 0 est **supprimé** (DELETE) au lieu d'être mis à jour ; écriture du seul écart | comportement interne, empreintes d'intégrité conservées sur données existantes (vérifié) |
| Intégrité | `scripts/integrity.sql` : +`quest_progress.*`, +`schema_migrations`, +`checksum.quest_progress` | sorties **non comparables entre baselines** (comparer deux bases de même baseline) |
| Ressources graphiques | `public/` : 264 Ko → **15,5 Mo** ; 23 GLB, 12 portraits webp, modules `render/` et `lore/` | dans l'image (`COPY public`) |
| Dépôt source | `docs/` : 62 Mo (dont `.blend`) ; **non copié dans l'image** | clone étudiant : 1,3 Mo → ≈ 72 Mo (tar.gz du SHA) |
| Gameplay étudiant | village 20×20, douze personnages saluables, nouvelle IHM, DA V2, 3 quêtes | la quête **welcome** (TP) est inchangée |
| Rendu | renderer 2D et 3D modifiés, repli conservé | E2E repli PASS |

## 3. Image OCI
| | précédente (a) | candidate (a) |
| --- | --- | --- |
| manifeste amd64 | `da0932d9…` | `e24da4e0…` |
| taille comprimée | 89 889 721 o | 100 107 011 o (**+10,2 Mo, +11 %**) |
| taille locale | — | 394 862 988 o |
| calques | 11 | 11 (calque `public` ≈ 10,3 Mo) |

Contrôles : `verify-image.sh` PASS (a et b) ; contrôle négatif (config altérée) KO ; a et b ont les **mêmes calques**, seul le label `infal105.revision` diffère ; aucun `.blend`, `.env`, clé dans `/app` ; `/tmp/node-compile-cache` présent (limite connue de la baseline, non corrigée : reconstruction non reproductible bit à bit).

## 4. Risques identifiés
1. Une pile existante ou un `images.env` généré avant le changement vise silencieusement l'ancienne baseline → traité par le préflight (détection de péremption).
2. Recettes qui figeaient l'ancien schéma (`interactions,inventory,players`) : trouvé et adapté dans la recette Swarm.
3. Le pilote d'invariant du kit ne couvre que la quête `welcome` : la persistance des 3 nouvelles quêtes entre répliques n'est **pas** prouvée par le kit (elle l'est côté jeu : tests PostgreSQL `postgres-*.test.mjs`).
4. `qa-lib.sh` n'exige pas les nouvelles lignes d'intégrité (`quest_progress`, `schema_migrations`) dans ses rubriques obligatoires ; le diff les compare néanmoins.
