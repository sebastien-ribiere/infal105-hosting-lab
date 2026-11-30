# Qualification — convergence vers mmo-GuildOps

Ce kit référence le SHA 5366851565468f589b68f44b72eea4050ace2d04. Le tag existant a été vérifié ; aucune qualification nouvelle n'a été exécutée dans ce dépôt.

## Preuves historiques du vrai jeu

- [Qualification du socle](https://github.com/sebastien-ribiere/mmo-GuildOps/blob/5366851565468f589b68f44b72eea4050ace2d04/docs/validation-socle.md) : Compose, persistance, navigateur, sonde/charge, sauvegarde/restauration et fallback HTTPS sur Linux.
- [Qualification de l'héritage narratif](https://github.com/sebastien-ribiere/mmo-GuildOps/blob/5366851565468f589b68f44b72eea4050ace2d04/docs/heritage-narratif.md) : 22/22 tests, navigateur 3D/2D et smoke Compose rapportés, 250 requêtes sans erreur sur un échantillon de charge.

Ces rapports ne garantissent pas une recette intégrale sur le commit de fusion exact, ni un poste CESI, ni une capacité de production. Les références OCI ne sont pas figées. Aucun résultat de CI du laboratoire Python n'est transférable au MMO.

## Gates avant diffusion

- [ ] Qualifier le SHA exact, épingler et vérifier les digests OCI, documenter plateformes et artefact publié.
- [ ] Adapter et exécuter Swarm et kind sur le vrai jeu, y compris les invariants de session/inventaire, la réplication et le rollback.
- [ ] Qualifier un parcours cloud autorisé avec base privée ou annoncer le fallback local ; vérifier les droits et le nettoyage.
- [ ] Vérifier Windows/WSL2, proxy, téléchargement à froid et durée réelle des TP.
- [ ] Compléter les cahiers et la recette de bout en bout ; aligner supports et versions PDF/DOCX.

Aucune déclaration de GO intégral tant que les contrôles requis ne sont pas attestés ou que le formateur n'a pas explicitement arbitré les substitutions.
