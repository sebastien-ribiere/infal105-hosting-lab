# Qualification — convergence vers mmo-GuildOps

Ce kit référence désormais le SHA candidat 4ea018b9ca4d6e552dca2dcfd8d27120244c7bb1 (village 20×20, douze personnages, DA V2, trois quêtes supplémentaires). Il remplace la baseline 5366851565468f589b68f44b72eea4050ace2d04 (tag `tp-socle-qualifie-2026-11-28`), conservée dans `guildops.lock.json` (`previous_baseline`). **Statut : candidate, non promue** ; les lots A à E doivent être rejoués sur ce SHA (`qualification/rebaseline/`) et les artefacts a et b ne sont pas encore diffusés sur GHCR. Les preuves ci-dessous sont celles de l'ancienne baseline. Le lot A (artefacts OCI et recette du socle sur ce SHA exact) a été exécuté le 30/11/2026 : voir [qualification/lot-a/RAPPORT.md](qualification/lot-a/RAPPORT.md).

## Preuves historiques du vrai jeu

- [Qualification du socle](https://github.com/sebastien-ribiere/mmo-GuildOps/blob/5366851565468f589b68f44b72eea4050ace2d04/docs/validation-socle.md) : Compose, persistance, navigateur, sonde/charge, sauvegarde/restauration et fallback HTTPS sur Linux.
- [Qualification de l'héritage narratif](https://github.com/sebastien-ribiere/mmo-GuildOps/blob/5366851565468f589b68f44b72eea4050ace2d04/docs/heritage-narratif.md) : 22/22 tests, navigateur 3D/2D et smoke Compose rapportés, 250 requêtes sans erreur sur un échantillon de charge.

Ces rapports historiques ne garantissent ni un poste CESI ni une capacité de production. La recette du lot A les a rejoués sur le commit exact avec images figées (Linux, `linux/amd64`). Aucun résultat de CI du laboratoire Python n'est transférable au MMO.

## Gates avant diffusion

- [x] Qualifier le SHA exact, épingler et vérifier les digests OCI, documenter les plateformes (lot A fusionné : 25/25 contrôles de recette PASS, 11/11 cas d'outillage conformes, 8/8 garde-fous conformes et pilote PASS sur `linux/amd64`).
- [x] Arbitrage formateur du 01/12/2026 : GHCR public, diffusion des artefacts qualifiés par digest, sans reconstruction. Dépôt cible proposé : `ghcr.io/sebastien-ribiere/guildops-mmo`.
- [x] [Lot E](qualification/lot-e/RAPPORT.md) : index OCI a et b copiés sans reconstruction vers `ghcr.io/sebastien-ribiere/guildops-mmo` (public). Digests d'index et de manifeste identiques, provenance présente, `verify-image.sh` PASS. Tirage anonyme vérifié depuis un moteur isolé et `application.approved_registry` renseigné. Recettes sur GHCR (Linux amd64) : commandes du cahier TP00, TP01 et préparation Swarm 8/8 ; kind 24 PASS, 1 SKIP documenté, sans miroir ; fallback Caddy 12/12 PASS. Registre local conservé jusqu'à validation de la diffusion par le formateur.
- [x] Limite acceptée pour le cours : reproductibilité bit à bit non obtenue au SHA retenu. La reconstruction locale est une variante distincte, non une qualification ; les artefacts distribués doivent conserver leurs digests.
- [x] Adapter et exécuter Swarm et kind sur le vrai jeu : [lot B](qualification/lot-b/RAPPORT.md) 41/41 PASS ; [lot C](qualification/lot-c/RAPPORT.md) 24 PASS, 1 SKIP documenté (perte du nœud).
- [x] [Lot D](qualification/lot-d/RAPPORT.md) : fallback Caddy 12/12 PASS et TLS PostgreSQL 20 cas conformes + 1 observation ; guides AWS/Azure documentaires, aucune ressource cloud créée.
- [x] Choix pratique du formateur : Caddy par défaut ; AWS/Azure en option conditionnelle, TP06 substitutif. Charge Swarm complémentaire facultative ; passages de soutenance adaptés à l'effectif dans les 100 min.
- [ ] Vérifier le registre accessible sur les postes et le filtrage réseau Swarm. Utiliser un kubectl compatible avec Kubernetes 1.27 (±1 version mineure). Recettes automatisées réservées au formateur, sur environnement dédié. Leur succès en laboratoire ne garantit pas la sécurité de chaque scénario d'échec ni la reproductibilité sur poste CESI.
- [ ] Vérifier Windows/WSL2, proxy, téléchargement à froid et durée réelle des TP.
- [x] Raccorder les fiches TP00–TP08 et les guides techniques au cahier Markdown.
- [x] Relecture statique du parcours étudiant : chemins, mode d'image Compose et restauration, garde-fous de nettoyage, budget de temps kind et liens du cahier.
- [x] Copies Slides corrigées, contrôle visuel jugé OK par le formateur ; exports PDF/DOCX de validation produits à partir de `7df0270`, non ajoutés au dépôt.
- [ ] Rejouer les commandes étudiantes de bout en bout (lot E : TP00, TP01 et préparation Swarm rejoués sur GHCR, Linux seulement) ; actualiser les exports PDF/DOCX après résolution de la diffusion, publier la version finale du kit et officialiser les liens des supports.

Aucune déclaration de GO intégral tant que les contrôles requis ne sont pas attestés ou que le formateur n'a pas explicitement arbitré les substitutions.
