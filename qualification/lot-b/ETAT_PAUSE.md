# Lot B — TP03 Docker Swarm : état à la mise en pause

> **Document historique.** La reprise a été demandée le 30/11/2026. Le guide, la recette et la qualification sont terminés : voir [RAPPORT.md](RAPPORT.md), dont la recette finale passe 41/41 sur `a67b3e2`. Les « prochaines étapes » ci-dessous sont réalisées. Les noms `infal105-b-dind` et `infal105-b-net` ont été utilisés par la recette.

**Statut : travail en cours, mis en pause à la demande de l'utilisateur le 30/11/2026 vers 15:26 UTC.** La recette n'est pas exécutée et aucun contrôle CA-B1 à CA-B5 n'est qualifié. Les observations ci-dessous viennent d'une **exploration** lancée sur un arbre non commité. Elles ont servi à valider la conception et ne remplacent pas la recette. Issue #6. Pas de PR.

| Élément | Valeur |
| --- | --- |
| SHA source | `5366851565468f589b68f44b72eea4050ace2d04` (checkout détaché, lecture seule) |
| Base du kit | `d8f5379` (lot A + pilote d'invariant) |
| Artefacts | révision a `…@sha256:da0932d9…e64978`, révision b `…@sha256:cdb24367…840d5b` (même code, seul le label `infal105.revision` diffère), `postgres:17-bookworm@sha256:1eff563f…50d7` |
| Moteur d'exploration | dind `docker:29-dind@sha256:788c403e…1679` (dockerd 29.10.1, magasin containerd), privilégié, aucun port publié sur l'hôte, réseau bridge dédié, registre de labo connecté le temps de l'essai. CLI hôte 29.9.3 pilotée en TLS (`DOCKER_HOST=tcp://<IP du dind>:2376`). |

## Fichiers livrés dans ce commit

- `deploy/swarm/stack.yaml` : app + PostgreSQL 17 unique avec volume, placement sur le manager et images par digest via variables. Aucun port publié. Overlay `front` attachable pour les clients et le relais, overlay `back` interne pour app↔db. Secret externe `guildops_db_password` : mode 0400 avec l'uid de chaque service, `POSTGRES_PASSWORD_FILE` côté db et un adaptateur `sh` de 5 lignes côté app pour construire `DATABASE_URL` (valeur hexadécimale contrôlée). Healthcheck repris de `compose.yaml` du jeu. `update_config` : start-first, `failure_action: rollback`, monitor 20 s. `rollback_config` : `failure_action: pause`. La base est en stop-first.
- `deploy/swarm/relais-loopback.mjs` : relais TCP Node sans dépendance. Il permet d'ouvrir le navigateur sur `127.0.0.1` sans publier le service par l'ingress.
- `qualification/lot-b/logs/exploration/` : traces de l'exploration (sonde CSV, synthèse de charge, état avant nettoyage, nettoyage). Elles ne contiennent ni jeton ni mot de passe.

**Pas encore écrits :** `deploy/swarm/README.md` (guide TP03), `deploy/swarm/recette.sh`, `deploy/swarm/analyse-sonde.mjs` (prévu) et `qualification/lot-b/RAPPORT.md`.

## Observé pendant l'exploration (non qualifiant)

| Sujet | Observation |
| --- | --- |
| `swarm init --advertise-addr 127.0.0.1 --listen-addr 127.0.0.1:2377` | Accepté. 2377 et 7946 écoutent sur 127.0.0.1, mais **4789/udp (VXLAN) écoute sur 0.0.0.0** : sur un poste étudiant, ce port doit être filtré. **`swarm init` affiche le jeton de jonction worker** : la recette doit masquer cette sortie. |
| Modules noyau | Le dockerd du dind a provoqué le chargement automatique de `vxlan`, `ip_vs`, `ip_vs_rr` et `xt_ipvs` sur le noyau **partagé** de l'hôte. Ils restent chargés, car les décharger demande root. À signaler au formateur. |
| Déploiement en une fois (app 1 + db) | La première tâche app est en échec (`getaddrinfo ENOTFOUND db`, base pas prête) puis Swarm la redémarre. Swarm ignore `depends_on`. Guide prévu : déployer la db d'abord (`APP_REPLICAS=0`), puis passer l'app à l'échelle. |
| Secret | `service inspect` ne contient ni `Env` ni mot de passe, seulement la référence du secret. Le processus 1 de l'app possède bien `DATABASE_URL` dans son environnement (nom vérifié, valeur non affichée). Le propriétaire du moteur peut donc la lire. `db` n'est pas résolu depuis l'overlay `front`. |
| Relais loopback (variante étudiante, dans le dind) | `-p 127.0.0.1:18110:8080` sur `guildops_front` : `/healthz` répond 200 depuis le loopback du nœud et la connexion est refusée sur l'IP du dind. |
| Ingress (démonstration) | `--publish-add 18112` provoque le remplacement de la tâche. L'écoute se fait sur `0.0.0.0:18112` et `:::18112` **dans le dind**. Le port est joignable depuis l'hôte via l'IP du dind, refusé sur `127.0.0.1:18112` de l'hôte. `ss` sur l'hôte : aucune écoute 18110-18119. `docker port` du dind : vide. `--publish-rm` ne remplace pas la tâche. |
| Passage de 1 à 3 répliques | Convergence 3/3 en 26 s. Invariant (pilote commun, IP de tâche) : setup 4/4, verify 10/10 sur 3 répliques, concurrence même clé r2/r3 5/5. |
| Charge 50×5 sur 3 répliques (VIP `app:8080`, une seule exécution) | 250 requêtes, 0 erreur, 485 req/s, p50/p95/p99 = 6,8/25,5/57,2 ms. **Aucune comparaison avec 1 réplique ni répétition.** |
| Sonde (250 ms, VIP) pendant update a→b, `service rollback`, puis échec provoqué | 593 cycles × 3 sondes entre 15:23:16 et 15:25:44 UTC, **0 erreur**. game : p50 5,4 ms, p95 10,1 ms, max 19,8 ms. Durées : update a→b 53 s, rollback 38 s. Images des tâches vérifiées : b après l'update, a après le rollback. |
| Rollback automatique | `service update --image b --health-cmd 'exit 1'` (configuration de déploiement volontairement fausse et réversible, jeu inchangé) donne `update rolled back due to failure…`, puis l'état `rollback_completed` en 28 s. L'image a et le healthcheck d'origine sont rétablis. Aucun rollback manuel n'a été relancé. |

Non fait : parcours navigateur, démarrage simultané de 3 répliques sur base neuve (verrou de migration, `pg_stat_activity`), invariant après update, après rollback et après l'échec, comparaison 1 vs 3 répétée, grep anti-secret des journaux de recette, rapport.

## Nettoyage effectué (`logs/exploration/nettoyage.log`)

- Dans le dind : pile `guildops` supprimée (tâches et réseaux overlay), secret et volume `guildops_db-data` supprimés, `swarm leave --force`.
- Sur l'hôte : dind `infal105-b-explo-dind`, volume `infal105-b-explo-data` et réseau `infal105-b-explo-net` supprimés. Le registre a été déconnecté de ce réseau ; `infal105-registry` et `infal105-builder` sont intacts. Le dossier de travail est supprimé (certificats client TLS, état du pilote avec jeton).
- Contrôle : aucun conteneur, volume ni réseau préfixé `infal105-b` ; aucune écoute 18110-18119.
- Restent sur l'hôte : l'image `docker:29-dind@sha256:788c403e…` (cache, référence du verrou) et les modules noyau cités plus haut.
- Écart de nommage : l'exploration a utilisé `infal105-b-explo-*`. Les noms `infal105-b-dind` et `infal105-b-net` sont réservés à la recette finale et n'ont jamais été créés.

## Prochaines étapes à la reprise

1. Écrire `deploy/swarm/README.md` : guide pour un moteur dédié du binôme, distinct du mode dind de qualification. Contenu : préflight, secret par stdin, db puis 1 → 3 répliques, relais loopback, update/rollback, mesures, nettoyage, SPOF et limites (4789/udp, jeton de jonction, propriétaire du moteur).
2. Écrire `deploy/swarm/recette.sh` sur le modèle step/results.tsv du lot A, avec `infal105-b-dind` et `infal105-b-net`. La sortie de `swarm init` doit être masquée. Le mot de passe est gardé en mémoire uniquement pour le grep final.
3. Committer l'outillage, puis exécuter la recette depuis ce commit :
   - préflight et isolement (`ss`, `docker port`, démonstration de l'ingress) ;
   - phase 1 : déploiement en une fois, 1 réplique stable, navigateur 3D/2D par relais dind + saut loopback hôte 127.0.0.1:18111 ;
   - phase 2 : base neuve, db seule puis passage de 0 à 3 répliques, avec `log_lock_waits` pour observer le verrou de migration et `pg_stat_activity` ;
   - invariant et concurrence sur toutes les paires ;
   - charge 1 vs 3 entrelacée, 3 répétitions chacune, deltas `/metrics` par tâche ;
   - sonde pendant update, rollback et échec provoqué, invariant après chaque étape ;
   - nettoyage vérifié.
4. Rédiger `qualification/lot-b/RAPPORT.md`, remplacer les chemins par `<racine>`, faire le grep anti-secret, committer et pousser `feat/lot-b-swarm`.

À arbitrer : la ligne `Co-Authored-By` des commits. La consigne demandait « Claude Sonnet 5.5 », mais ce lot est exécuté par Claude Opus 5.5 : la ligne indique le modèle réel.
