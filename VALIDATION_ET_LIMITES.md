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
- [ ] Adapter et exécuter Swarm et kind sur le vrai jeu, y compris les invariants de session/inventaire, la réplication et le rollback.
- [ ] Qualifier un parcours cloud autorisé avec base privée ou annoncer le fallback local ; vérifier les droits et le nettoyage.
- [ ] Vérifier Windows/WSL2, proxy, téléchargement à froid et durée réelle des TP.
- [ ] Compléter les cahiers et la recette de bout en bout ; aligner supports et versions PDF/DOCX.

Aucune déclaration de GO intégral tant que les contrôles requis ne sont pas attestés ou que le formateur n'a pas explicitement arbitré les substitutions.
