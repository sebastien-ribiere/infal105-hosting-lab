# BOOKMARK — rebaseline INFAL105 sur MMO GuildOps 4ea018b

Dernière mise à jour : 2026-12-02. Reprise possible sans contexte externe : lire ce fichier puis `git log`.

## Identité
- Baseline précédente (préservée, ne pas toucher) : tag `tp-socle-qualifie-2026-11-28` = `5366851565468f589b68f44b72eea4050ace2d04`.
- Candidate : `4ea018b9ca4d6e552dca2dcfd8d27120244c7bb1` (merge PR #31 de mmo-GuildOps). `package-lock.json` inchangé (blob 13aa869d…).
- Branche kit : `feat/rebaseline-da-v2` (worktree `/home/seb/src/mentursidae/infal105-rebaseline`, base origin/main 229a634).
- Checkout candidat : `work/mmo-GuildOps` (détaché sur 4ea018b) ; ancienne baseline extraite : `work/baseline` (git archive, node_modules lié car lock identique). `work/` est ignoré par git.

## Garde-fous de cette mission
- Piles de l'utilisateur sur l'hôte : `guildops-tp01-*` (8080), `forge-zulip-*`, volumes `guildops-*_guildops-data`, `infal105-registry-data`, builder `infal105-builder`. NE PAS TOUCHER.
- Ressources de la mission : préfixe `infal105-rb-` (ex. conteneur `infal105-rb-testdb`, PostgreSQL jetable sur 127.0.0.1:15499, mot de passe de test éphémère). À détruire en fin de session.
- Aucune publication GHCR, aucun merge, aucun tag de diffusion. Références candidates distinctes.

## État des lots (2026-12-02, fin de session)
| Lot | État | Preuve |
| --- | --- | --- |
| Audit différentiel + matrice | FAIT | AUDIT_DIFFERENTIEL.md, MATRICE_IMPACT.md |
| `npm test` + PG | PASS 67/67 | logs/01-npm-test.log |
| Migration + retour arrière | PASS 24/24 | logs/migration/ |
| Build OCI a/b + verify | PASS (a, b) ; candidat distinct | logs/oci/ |
| Lot A | PASS 25/25 | logs/lot-a-recette/ |
| Lot B | PASS 41/41 (adaptation schéma) | logs/lot-b-swarm/ |
| Lot C kind | BLOQUÉ (exige GHCR publié) | RAPPORT.md §3 |
| Lot D fallback | PASS 12/12 ; tls-pg non rejoué | logs/lot-d-fallback/ |
| Lot E parcours qualifié | BLOQUÉ (GHCR) ; répétition local-build PASS 13/13 | logs/etudiant-local-build/ |
| Préflight TP + tests | PASS 23/23 | logs/preflight-tp/ |
| Docs TP rebasées | FAIT (commit b8108f5) | PR #15 |
| Verdict | NO-GO en l'état, GO sous conditions | RAPPORT.md |

## Ressources vivantes à connaître
- Conteneur hôte `infal105-registry` (127.0.0.1:5105, données work/registre-cand) : la pile TP01 de l'utilisateur en dépend. NE PAS ARRÊTER sans son accord.
- `infal105-rb-testdb` arrêté (--rm). Moteurs dind détruits. Données du registre : root, suppression via conteneur.

## Reprendre
1. Formateur : publier sur GHCR (PROMOTION.md §1). 2. Rejouer lots C et E (`deploy/kind/recette.sh`, `qualification/lot-e/recette-etudiant.sh`) avec moteur isolé. 3. Corriger écarts 1 et 2 (RAPPORT.md §4). 4. Fusionner, tagger.

## Constats de l'audit (faits vérifiés)
- 20 commits, 434 fichiers, ~+27 000 lignes (surtout docs/assets .blend, preuves, modèles GLB).
- Dockerfile, .dockerignore, compose.yaml, package.json, package-lock : INCHANGÉS. L'image embarque `src`, `public`, `migrations` ; `docs/` n'y est pas.
- Nouvelle migration `002_quest_progress.sql` (table `quest_progress`) + table `schema_migrations` (migrations versionnées, additives). Pas de migration inverse.
- Seed de démo : 3 → 9 joueurs (les 3 premiers identiques). `TRUNCATE` inclut `quest_progress`.
- `scripts/integrity.sql` : +quest_progress (count, répartition, checksum) + schema_migrations. Sorties différentes entre baselines : comparer deux bases de MÊME baseline.
- `/metrics` : ROUTES s'étend à 3 routes `/api/quests/<id>/accept`.
- `/api/quests` renvoie désormais 4 entrées (welcome + 3) ; la forme des joueurs gagne `quests`.
- Serveur : +assets servis (GLB, portraits webp, modules render/lore).
- Comportement : un inventaire à quantité 0 est supprimé (DELETE) au lieu de mis à jour.

## Points ouverts / décisions formateur
- Publication GHCR et remplacement des références actives : NON fait (hors périmètre).
- Recette sur postes CESI : non réalisable ici.
