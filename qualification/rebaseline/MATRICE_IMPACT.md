# Matrice d'impact — changements significatifs × TP, contrats, recettes

Légende preuve : **VALIDE** = l'ancienne preuve reste applicable ; **RENOUVELÉE** = rejouée sur 4ea018b (dossier `logs/`) ; **À RENOUVELER** = non rejouée (bloquée ou hors périmètre).

| Changement | TP / contrat concernés | Recette | Preuve |
| --- | --- | --- | --- |
| Dockerfile, compose, dépendances inchangés | TP01, TP02 (lecture image/ports/secrets) | lot A (compose) | RENOUVELÉE (25/25) ; l'analyse TP02 reste valide |
| Migration 002 + `schema_migrations` | TP01 (démarrage base vide), TP03 (démarrage simultané 3 répliques), TP08 (dump/restauration) | migration ; lot B #18 ; lot A restauration | RENOUVELÉE (24/24 ; B 41/41 ; A 25/25) |
| Nouvelle intégrité SQL | TP08 (diff source/restauration) | lot A restauration + contrôle négatif | RENOUVELÉE ; **écart** : rubriques `quest_progress` non obligatoires dans `qa-lib.sh` |
| Seed 9 joueurs | TP07 (charge/sonde), smoke, tests | lot A (charge 50×5, smoke) | RENOUVELÉE |
| `/api/quests` 4 entrées, métriques routes | TP07 (SLI sur compteurs bruts) | lot A (panne DB, métriques) ; B (analyse sonde) | RENOUVELÉE |
| Réponses d'interaction contiennent `quests` | invariant inter-répliques (rejeu même clé) | lot B invariant ×3 répliques, après update et rollback | RENOUVELÉE |
| Assets 15 Mo dans l'image | TP01 (temps de tirage), TP03/TP04 (tirage nœuds), postes CESI | tailles mesurées | +10,2 Mo comprimés ; **temps sur postes CESI : non mesuré** |
| Clone du jeu ≈ 72 Mo | TP00 (git clone) | mesure d'archive | à valider sur le réseau CESI |
| Rendu 3D/2D, repli | TP01 (rendu), preuve navigateur | lot A E2E 3D/2D/repli/héritage ; lot D navigateur 3D/2D | RENOUVELÉE |
| Hébergeur Caddy / durcissement conteneurs | TP02, TP05 | lot A hébergeur ; lot D fallback | RENOUVELÉE (D 12/12) |
| Swarm update/rollback (a→b) | TP03 | lot B (#32–#38) | RENOUVELÉE (41/41) |
| kind / StatefulSet / perte de Pod | TP04 | lot C | **À RENOUVELER — bloqué** : exige GHCR (voir RAPPORT) |
| Tirage anonyme GHCR, parcours qualifié | TP00/TP01 mode `qualified`, préparation Swarm | lot E | **À RENOUVELER — bloqué** (publication GHCR) |
| TLS PostgreSQL (lot D `tls-pg.sh`) | TP05 | — | VALIDE (hypothèse, par analyse) : ni Dockerfile, ni driver `pg` (lock identique), ni config TLS modifiés ; **non rejoué** |
| Préflight (`images.env`, modes) | TP00–TP08 (`tp`, `restore`) | tests 23 cas + répétition réelle 13/13 (local-build) | RENOUVELÉE |
| Cloud AWS/Azure (digest dans les guides) | TP05/TP06 | — | non exécuté (inchangé) ; digest mis à jour |
| Quêtes golem/chapeau/pont | hors parcours TP | tests jeu (67/67) | mentionnées comme extras |
