# Qualification — convergence vers mmo-GuildOps

Ce kit référence le SHA 5366851565468f589b68f44b72eea4050ace2d04. Le tag existant a été vérifié. Le lot A (artefacts OCI et recette du socle sur ce SHA exact) a été exécuté le 30/11/2026 : voir [qualification/lot-a/RAPPORT.md](qualification/lot-a/RAPPORT.md).

## Preuves historiques du vrai jeu

- [Qualification du socle](https://github.com/sebastien-ribiere/mmo-GuildOps/blob/5366851565468f589b68f44b72eea4050ace2d04/docs/validation-socle.md) : Compose, persistance, navigateur, sonde/charge, sauvegarde/restauration et fallback HTTPS sur Linux.
- [Qualification de l'héritage narratif](https://github.com/sebastien-ribiere/mmo-GuildOps/blob/5366851565468f589b68f44b72eea4050ace2d04/docs/heritage-narratif.md) : 22/22 tests, navigateur 3D/2D et smoke Compose rapportés, 250 requêtes sans erreur sur un échantillon de charge.

Ces rapports historiques ne garantissent ni un poste CESI ni une capacité de production. La recette du lot A les a rejoués sur le commit exact avec images figées (Linux, `linux/amd64`). Aucun résultat de CI du laboratoire Python n'est transférable au MMO.

## Gates avant diffusion

- [x] Qualifier le SHA exact, épingler et vérifier les digests OCI, documenter les plateformes (lot A fusionné : 25/25 contrôles de recette PASS, 11/11 cas d'outillage conformes, 8/8 garde-fous conformes et pilote PASS sur `linux/amd64`).
- [ ] Publier l'artefact dans un registre approuvé (décision formateur ; bloqué, voir rapport du lot A).
- [ ] Diffusion : utiliser les artefacts qualifiés par digest ; reproductibilité bit à bit non obtenue au SHA retenu (arbre applicatif identique). La reconstruction locale est une variante pédagogique distincte, pas une preuve de qualification. Arbitrage formateur sur la limite avant publication.
- [x] Adapter et exécuter Swarm et kind sur le vrai jeu : [lot B](qualification/lot-b/RAPPORT.md) 41/41 PASS ; [lot C](qualification/lot-c/RAPPORT.md) 24 PASS, 1 SKIP documenté (perte du nœud).
- [x] [Lot D](qualification/lot-d/RAPPORT.md) : fallback Caddy 12/12 PASS et TLS PostgreSQL 20 cas conformes + 1 observation ; guides AWS/Azure documentaires, aucune ressource cloud créée.
- [ ] Confirmer le choix pratique du formateur (fallback si aucun accès cloud autorisé), le registre accessible sur les postes et le filtrage réseau Swarm. Utiliser un kubectl compatible avec Kubernetes 1.27 (±1 version mineure). Recettes automatisées réservées au formateur, sur environnement dédié. Leur succès en laboratoire ne garantit pas la sécurité de chaque scénario d'échec ni la reproductibilité sur poste CESI.
- [ ] Vérifier Windows/WSL2, proxy, téléchargement à froid et durée réelle des TP.
- [x] Raccorder les fiches TP00–TP08 et les guides techniques au cahier Markdown.
- [x] Relecture statique du parcours étudiant : chemins, mode d'image Compose et restauration, garde-fous de nettoyage, budget de temps kind et liens du cahier.
- [ ] Rejouer les commandes étudiantes de bout en bout ; produire les exports PDF/DOCX après résolution de la diffusion. Contrôle visuel des copies Slides jugé OK par le formateur.

Aucune déclaration de GO intégral tant que les contrôles requis ne sont pas attestés ou que le formateur n'a pas explicitement arbitré les substitutions.
