# Démarrage — baseline MMO

Parcours Bash Linux/WSL2, poste et moteur Docker dédiés, port local 8080 libre. Git, Docker Engine, Compose, curl, navigateur ; Node 22 sur le poste pour les outils de mesure. Le checkout source est figé. Le parcours nominal utilise l'artefact qualifié par digest, tiré anonymement depuis le registre de diffusion `ghcr.io/sebastien-ribiere/guildops-mmo` (accès HTTPS sortant à `ghcr.io` requis). Cette fiche courte est un point d'entrée ; suivre la même convention que TP00/TP01, y compris en construction locale (bases par tag), sur consigne du formateur. Pour le parcours complet, la convention de lancement unique et les commandes de TP01 à TP08, suivre [TP du socle](TP_SOCLE.md#convention-de-lancement-à-conserver-jusquau-tp08). Ne pas mélanger les deux modes sur la même pile. Le formateur doit confirmer la disponibilité des outils et des accès réseau.

Depuis le dépôt étudiant, créer un répertoire de travail ignoré par Git. Exécuter les blocs séparément ; arrêter si une commande échoue. Ne pas écraser un checkout existant.

```bash
mkdir -p work
git clone https://github.com/sebastien-ribiere/mmo-GuildOps.git work/mmo-GuildOps
cd work/mmo-GuildOps
git checkout --detach 4ea018b9ca4d6e552dca2dcfd8d27120244c7bb1
test "$(git rev-parse HEAD)" = 4ea018b9ca4d6e552dca2dcfd8d27120244c7bb1
docker context show
docker compose version
```

Vérifier que le moteur et le projet Compose sont dédiés, et que le port est libre. Charger la [convention de lancement](TP_SOCLE.md#convention-de-lancement-à-conserver-jusquau-tp08) (`export TP_MODE=… ; . ../../oci/tp-env.sh`), qui vérifie ses prérequis, avant de poursuivre. Ne pas réutiliser une pile d'un autre binôme. Copier le fichier d'environnement si absent, puis modifier le mot de passe fictif (hexadécimal aléatoire) avant de poursuivre ; jamais de secret dans une capture.

```bash
test -e .env || cp .env.example .env
# Éditer POSTGRES_PASSWORD et APP_PORT avant de continuer.
```

```bash
tp config --quiet &&
{ [ "$TP_MODE" != local-build ] || tp build app; } &&
tp up -d --no-build --wait &&
tp ps &&
curl -fsS http://127.0.0.1:8080/healthz &&
curl -fsS http://127.0.0.1:8080/readyz
```

Si le port a été changé, adapter les URL. Ouvrir http://localhost:8080 ; utiliser le repli 2D si WebGL est indisponible. Créer un personnage fictif, rejoindre le maître de guilde, accepter puis terminer « Bienvenue à la guilde ». Vérifier le badge et recharger la page. Noter la version Git, la preuve fonctionnelle et l'état des conteneurs. Ne jamais copier le jeton de session dans les preuves.

Le mode normal exige DATABASE_URL. Ne pas utiliser GUILDOPS_VOLATILE=1 pour tester la persistance. Les routes de jeu sont sous /api/. Les scripts du jeu et leurs options sont documentés dans le [README épinglé](https://github.com/sebastien-ribiere/mmo-GuildOps/blob/4ea018b9ca4d6e552dca2dcfd8d27120244c7bb1/README.md).

Nettoyage normal : `tp down` sur la pile du binôme. Ne pas supprimer le volume si les données servent aux TP suivants. Aucune suppression de volume sans validation explicite de la cible jetable.
