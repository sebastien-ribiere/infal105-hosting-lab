# INFAL105 — TP du socle : le véritable MMO GuildOps

**Version de travail.** Les cinq fiches suivantes utilisent les contrats et fichiers de la [baseline Git](../guildops.lock.json). Le lot A a qualifié le socle sur les artefacts épinglés (`linux/amd64`) ; le lot E les a diffusés sans reconstruction sur GHCR public (`ghcr.io/sebastien-ribiere/guildops-mmo`, mêmes digests). La recette complète de ces fiches sur les postes CESI reste à faire. Les créneaux correspondent aux slides ; les variantes et la soutenance restent à arbitrer par le formateur.

## Règles communes

Les commandes Bash sont destinées à Linux ou WSL2 avec Docker en mode conteneurs Linux. Utiliser un moteur dédié au binôme, jamais un contexte partagé ou de production. Les répertoires de travail du jeu restent sous `work/` (ignoré dans le dépôt étudiant). Les commandes ci-dessous s'exécutent depuis la racine du checkout du **MMO** après TP00, pas depuis la racine du kit. Ne jamais activer le mode volatile pour les tests de persistance. Conserver les preuves expurgées sous `artifacts/` (ignoré par Git dans le jeu). Ne pas publier de jetons, de mots de passe, de dumps ni de logs contenant des secrets. Le dossier final ne contient que les observations utiles.

La convention retenue est un projet Compose dédié nommé `guildops-tp01`, port 8080, et une copie de restauration nommée `guildops-restore`, port 18081. Si le formateur attribue d'autres noms/ports, les remplacer partout, y compris les URL. Sur un moteur partagé, ne pas utiliser ces noms par défaut. Ne pas lancer deux piles concurrentes sur le même port. Au TP08, contrôler aussi le nom et les ressources de la copie avant toute destruction.

Utiliser le [journal de preuves cumulatif](../livrables/JOURNAL_PREUVES.md) et les [modèles d'annexes](../livrables/README.md) tout au long des TP. Attribuer une référence P-xx à chaque observation utile et la relier aux exigences E-xx.

Pour chaque expérience : hypothèse avant la commande, résultat daté, interprétation, limite et conséquence sur la décision finale. Un résultat négatif correctement expliqué est une preuve utile. Ne jamais supprimer un volume nécessaire au TP suivant.

### Convention de lancement (à conserver jusqu'au TP08)

Le formateur annonce **un seul mode** par binôme : `qualified` (artefact qualifié par digest, tiré anonymement depuis GHCR) ou `local-build` (variante de construction du vrai jeu, non qualifiée par digest). Ne pas passer de l'un à l'autre sur la même pile et ne pas présenter un rebuild comme l'artefact qualifié. Le mode `qualified` exige un accès HTTPS sortant vers `ghcr.io` ; sans cet accès, le formateur annonce `local-build`.

Après avoir réalisé le checkout du TP00 (plus bas), depuis `work/mmo-GuildOps`, charger la convention. Elle définit `tp` (pile `guildops-tp01`) et `restore` (pile `guildops-restore`), **vérifie ses prérequis** et, en cas d'échec, affiche la cause et la commande corrective exacte sans lancer Docker Compose. Elle ne crée ni n'écrase jamais `.env` ni `images.env`. **Dans chaque nouveau terminal**, rejouer ces deux lignes avec le même mode (la variable `TP_MODE` ne survit pas à la fermeture du terminal) :

```bash
export TP_MODE=qualified   # ou local-build, sur consigne du formateur
. ../../oci/tp-env.sh
```

Le dernier message doit être `Préflight TP : OK`. S'il indique `ÉCHEC`, appliquer la correction affichée avant toute autre commande : `tp` et `restore` refuseront de s'exécuter (code 2) tant que la cause subsiste. `tp_commande ARGS` affiche la commande `docker compose` équivalente (fichiers `-f`, `--env-file`), sans l'exécuter : Docker Compose n'est pas masqué, `tp up -d` est exactement cette commande.

**Blocs fail-fast.** Les suites de commandes dépendantes de ce cahier sont chaînées par `&&` : la première commande en échec arrête la suite. Si vous les adaptez, ne recopiez jamais les commandes suivantes après un échec. N'utilisez pas `set -e` dans votre terminal interactif (il le fermerait).

En mode `qualified`, générer le fichier des références **une seule fois**, puis vérifier l'artefact (jq et buildx nécessaires). Arrêter si l'une de ces commandes échoue ou si le verdict est DEGRADE : ce mode exige PASS. Ne pas modifier le lock pour contourner une erreur réseau. Si le verrou du kit change (nouvelle baseline), le préflight détecte un `images.env` périmé et indique de le régénérer.

```bash
mkdir -p "$KIT/work" && node "$KIT/oci/lock.mjs" env > "$KIT/work/images.env" &&
"$KIT/oci/verify-image.sh" a
```

En mode `local-build`, aucun registre applicatif n'est requis. Depuis le checkout du jeu, créer une surcouche locale partagée par les deux projets du binôme (le moteur doit être dédié) :

```bash
mkdir -p "$KIT/work" && printf 'services:\n  app:\n    image: guildops-tp-local:baseline\n' > "$KIT/work/compose.local-build.yaml"
```

Cette référence évite que la restauration reconstruise une autre image sous un nom de projet différent. Les bases restent des tags ; relever les ID locaux et ne pas reconstruire ni tirer une autre image pendant le parcours. La variante ne qualifie pas les digests. Ce repli conserve le scénario métier mais ne remplace pas les preuves de distribution du lot A. Ne pas utiliser les scripts destructifs de qualification sur une pile étudiante.

## TP00 — Préparer l'atelier (20 min)

**Mission.** Vous devez pouvoir reproduire l'environnement sur lequel le studio vous demande de travailler.

**Ressources :** [démarrage](DEMARRAGE_MMO.md), [Dockerfile du jeu](https://github.com/sebastien-ribiere/mmo-GuildOps/blob/4ea018b9ca4d6e552dca2dcfd8d27120244c7bb1/Dockerfile), [Compose du jeu](https://github.com/sebastien-ribiere/mmo-GuildOps/blob/4ea018b9ca4d6e552dca2dcfd8d27120244c7bb1/compose.yaml).

### 1. Vérifier le poste (8 min)

Depuis le dépôt étudiant :

```bash
git --version
docker context show
docker version
docker compose version
node --version
curl --version
openssl version
jq --version
docker buildx version
docker compose ls
docker ps --format 'table {{.Names}}\t{{.Ports}}'
```

Node 22 est attendu pour les scripts de mesure. Vérifier le navigateur Chrome/Chromium ou équivalent et les ports 8080, 8081, 8443, 18081, 18120 et 18129. Pour le mode par digest, Compose doit accepter la surcouche `!reset` et buildx doit permettre la vérification d'image ; vérifier avec `tp config --quiet` et `verify-image.sh` avant démarrage. Sous Linux, `ss -ltn` permet d'inspecter les ports locaux ; sous WSL2 vérifier aussi les éventuels services du poste Windows. Ne pas arrêter un service tiers pour libérer un port.

Pour les TP d'orchestration prévus, relever aussi `kind version` et `kubectl version --client` si installés. Le lot C utilise kind v0.20.0 et Kubernetes v1.27.3 ; prévoir kubectl 1.26–1.28. Les outils et l'accès à `ghcr.io` doivent être vérifiés par le formateur avant la séance.

### 2. Récupérer la version du jeu (8 min)

```bash
mkdir -p work
git clone https://github.com/sebastien-ribiere/mmo-GuildOps.git work/mmo-GuildOps
cd work/mmo-GuildOps
git checkout --detach 4ea018b9ca4d6e552dca2dcfd8d27120244c7bb1
git rev-parse HEAD
git status --short
```

Si le checkout existe déjà, ne pas le remplacer ni relancer le clone : entrer dans `work/mmo-GuildOps`, vérifier son SHA et sa propreté. Terminer TP00 en appliquant la convention de lancement ci-dessus, sans encore déployer la pile. Comparer avec le lock du kit ; ne pas utiliser `git pull` pour faire évoluer le jeu. Si le formateur a fourni une version qualifiée ultérieure, suivre uniquement le lock mis à jour.

### 3. Préparer le journal (4 min)

Relever versions, contexte, SHA, contraintes réseau/proxy et outils manquants. Vérifier les droits de téléchargement selon les consignes du formateur. Si un outil bloque, signaler l'erreur et travailler en binôme sur un poste qualifié, sans contourner les règles du campus.

**Preuve :** fiche de préflight horodatée. Un poste prêt n'est pas encore une application déployée.

## TP01 — Ouverture du premier guichet (90 + 30 min au support actuel)

**Mission.** Ouvrir le village aux aventuriers et prouver que leur progression survit au cycle de vie des conteneurs.

**Ressources :** [README épinglé](https://github.com/sebastien-ribiere/mmo-GuildOps/blob/4ea018b9ca4d6e552dca2dcfd8d27120244c7bb1/README.md), [Compose](https://github.com/sebastien-ribiere/mmo-GuildOps/blob/4ea018b9ca4d6e552dca2dcfd8d27120244c7bb1/compose.yaml), [Dockerfile](https://github.com/sebastien-ribiere/mmo-GuildOps/blob/4ea018b9ca4d6e552dca2dcfd8d27120244c7bb1/Dockerfile).

### 1. Lire l'architecture avant le déploiement

Dessiner navigateur → application Web/API → PostgreSQL. Relever image, utilisateur, port, réseau, dépendance de démarrage, volume, healthcheck. Expliquer quels objets survivent à la suppression d'un conteneur. Identifier les secrets et où ils sont consommés, sans recopier leurs valeurs.

### 2. Construire, distribuer, démarrer et jouer

Depuis le checkout MMO, vérifier que le projet `guildops-tp01` n'existe pas déjà (conteneurs, volumes et réseaux, y compris arrêtés). En cas de reprise, ne pas modifier le mot de passe du volume existant ; demander au formateur. Créer `.env` uniquement s'il est absent, puis choisir un mot de passe de labo aléatoire hexadécimal (par exemple généré avec `openssl rand -hex 16`) et APP_PORT=8080. Ne pas coller le mot de passe dans le journal.

```bash
umask 077
test -e .env || cp .env.example .env
chmod 600 .env
# Éditer .env (POSTGRES_PASSWORD, APP_PORT) avant de poursuivre ; ne pas écraser un fichier existant.
```

Puis, **en un seul bloc fail-fast** (la première commande en échec arrête la suite ; le préflight de `tp` explique la cause et la correction) :

```bash
tp config --quiet &&
{ [ "$TP_MODE" != local-build ] || tp build app; } &&   # qualified : la révision a est déjà vérifiée, ne pas la reconstruire
tp up -d --no-build --wait &&
tp ps &&
curl -fsS http://127.0.0.1:8080/healthz &&
curl -fsS http://127.0.0.1:8080/readyz
```

Si ce bloc s'arrête, ne lancez pas les commandes suivantes : lisez le message `ERREUR TP`, appliquez la correction, puis relancez le bloc complet. Après une interruption du TP (terminal fermé, poste redémarré), rejouez d'abord `export TP_MODE=… ; . ../../oci/tp-env.sh` ; la pile existante et son volume sont conservés, ne modifiez pas le mot de passe de `.env`.

Relever l'image déclarée et l'identité locale réellement utilisée (`tp ps` puis `docker inspect --format '{{.Config.Image}} {{.Image}}' "$(tp ps -q app)"`). En mode qualifié, comparer le manifeste au lock. Dans l'exercice de build, expliquer pourquoi un rebuild peut avoir un digest différent sans modification du code. Si le formateur demande une construction en plus du mode qualifié, utiliser `docker build -t guildops-exercice:local .` séparément, sans changer l'image déployée.

Vérifier que readiness indique le stockage PostgreSQL. Ouvrir http://localhost:8080 ; si le rendu 3D est indisponible, essayer http://localhost:8080/?renderer=2d. Créer un personnage fictif ; le village est maintenant une carte de 20×20 que l'on parcourt à pied (flèches ou ZQSD) et où les douze membres de la guilde peuvent être salués. Rejoindre le maître de guilde, accepter et terminer « Bienvenue à la guilde » : cette quête reste celle du TP. Les trois autres quêtes (golem, chapeau du maire, pont) sont des extras hors parcours TP. Vérifier l'inventaire et la quête terminée. Recharger la page à la même adresse, dans le même profil navigateur : le personnage et le badge doivent être conservés.

Observer `tp logs --tail 30 app` ; conserver les lignes utiles expurgées. En cas d'échec, distinguer image, port, démarrage DB, connexion et rendu navigateur.

### 3. Expérimenter la persistance (30 min au support)

Avant chaque manipulation, formuler une prédiction et relever le personnage, le badge et l'identité des conteneurs (`tp ps -q app db`). Arrêter et recréer l'application seule ; attendre readiness et recharger dans le même navigateur.

```bash
tp up -d --force-recreate --no-deps --wait app
tp ps
curl -fsS http://127.0.0.1:8080/readyz
```

Puis recréer les deux conteneurs sans supprimer le volume nommé.

```bash
tp down
tp up -d --wait
tp ps
```

Recharger la même URL et comparer la quête et l'inventaire après chaque expérience. Ne pas lancer le script smoke-compose sur votre partie : il inclut un reset destructif des joueurs. Ne jamais utiliser down -v ici.

**Preuves :** schéma, état avant/après, captures du jeu (sans jeton), identifiants de conteneurs, résultat de readiness, conclusion sur la persistance et limites. Quelle panne n'a pas été testée ? Que faudrait-il pour perdre le volume ? Conserver la pile pour TP02, puis l'arrêter sans -v avant le TP03 si le port est nécessaire.

## TP02 — Fortifier le village (35 min)

**Mission.** Évaluer les protections réellement présentes, sans déclarer la pile sécurisée par défaut.

**Ressources :** [Dockerfile](https://github.com/sebastien-ribiere/mmo-GuildOps/blob/4ea018b9ca4d6e552dca2dcfd8d27120244c7bb1/Dockerfile), [Compose](https://github.com/sebastien-ribiere/mmo-GuildOps/blob/4ea018b9ca4d6e552dca2dcfd8d27120244c7bb1/compose.yaml), [configuration de l'hébergeur local](https://github.com/sebastien-ribiere/mmo-GuildOps/blob/4ea018b9ca4d6e552dca2dcfd8d27120244c7bb1/deploy/hebergeur-local/compose.yaml).

### 1. Observer (15 min)

Sur la pile TP01 saine :

```bash
APP_ID=$(tp ps -q app)
DB_ID=$(tp ps -q db)
tp ps
tp exec -T app id
docker inspect --format 'user={{.Config.User}} privileged={{.HostConfig.Privileged}} readonly={{.HostConfig.ReadonlyRootfs}} capDrop={{json .HostConfig.CapDrop}} security={{json .HostConfig.SecurityOpt}}' "$APP_ID"
docker inspect --format '{{json .HostConfig.PortBindings}}' "$APP_ID"
docker inspect --format '{{json .HostConfig.PortBindings}}' "$DB_ID"
docker inspect --format '{{range $k,$v := .NetworkSettings.Networks}}{{$k}} {{end}}' "$DB_ID"
```

Vérifier que les deux IDs sont non vides avant inspection. Ne pas utiliser `docker inspect` sans filtre ni publier le résultat de `docker compose config` complet : les variables peuvent révéler le mot de passe. Ne pas confondre port déclaré par l'image et port publié sur l'hôte.

### 2. Comparer et interpréter (15 min)

Lire les configurations de base et du fallback Caddy. Compléter le tableau avec les résultats réellement observés et les protections seulement déclarées dans le fallback.

| Contrôle | Compose : preuve observée | Fallback : configuration déclarée | Risque résiduel / vérification |
| --- | --- | --- | --- |
| Utilisateur et privilèges app | | | |
| Ports et accès à PostgreSQL | | | |
| Isolation et sorties réseau | | | |
| Système de fichiers et capacités | | | |
| CPU/mémoire | | | |
| Transport HTTPS | | | |
| Secret et accès aux métriques | | | |

La pile Compose de base ne possède pas toutes les protections du fallback. La comparaison de YAML n'est pas une preuve d'exécution de ces protections. Si un scanner d'image est déjà autorisé et disponible, relever son outil, la date de sa base et les résultats ; sinon indiquer non exécuté.

### 3. Décider (5 min)

Proposer trois corrections prioritaires et leur preuve d'efficacité. Expliquer pourquoi le mot de passe de laboratoire, les jetons anonymes et une DB non publiée ne suffisent pas à une mise en production. Conserver cette analyse pour TP05 et le dossier final. Arrêter la pile TP01 avec `tp down` avant un TP utilisant le même port, sans supprimer son volume.

**Preuve :** tableau d'audit sourcé et trois actions vérifiables.

## TP07 — Vous aviez promis 99,9 % (65 min)

**Mission.** Montrer comment exploiter un service, mesurer son indisponibilité et le reconstruire à partir d'une configuration déclarative.

**Ressources :** [README et métriques](https://github.com/sebastien-ribiere/mmo-GuildOps/blob/4ea018b9ca4d6e552dca2dcfd8d27120244c7bb1/README.md), [sonde](https://github.com/sebastien-ribiere/mmo-GuildOps/blob/4ea018b9ca4d6e552dca2dcfd8d27120244c7bb1/scripts/probe.mjs), [charge](https://github.com/sebastien-ribiere/mmo-GuildOps/blob/4ea018b9ca4d6e552dca2dcfd8d27120244c7bb1/scripts/load.mjs). Réutiliser les mesures Swarm/kind si elles ont été réellement collectées ; sinon produire celles de la pile Compose ci-dessous. Ne pas lancer de charge sur une cible publique.

### 1. SLI et budget d'erreur (25 min)

Sur le checkout du MMO, après confirmation que les autres piles ont libéré 8080, relancer le projet TP01 et vérifier readiness. Dans un premier terminal :

```bash
tp up -d --wait
mkdir -p artifacts/tp07
curl -fsS http://127.0.0.1:8080/metrics > artifacts/tp07/metrics-avant.txt
node scripts/probe.mjs --base http://127.0.0.1:8080 --interval-ms 1000 --duration-s 90 --out artifacts/tp07/sonde.csv
```

Choisir un nouveau nom de fichier si la sonde a déjà été lancée : elle ajoute les lignes au CSV existant. Avant l'incident, vérifier dans un second terminal que le CSV contient des succès sur les trois sondes. Après accord entre les binômes si le moteur est commun, sur **votre pile** seulement :

```bash
tp stop db
curl -sS -w '\nHTTP=%{http_code}\n' --max-time 10 http://127.0.0.1:8080/healthz
curl -sS -w '\nHTTP=%{http_code}\n' --max-time 10 http://127.0.0.1:8080/readyz
curl -fsS http://127.0.0.1:8080/metrics > artifacts/tp07/metrics-panne.txt
```

Redémarrer immédiatement la base après observation, sans supprimer le volume :

```bash
tp up -d --wait db
curl -sS -w '\nHTTP=%{http_code}\n' --max-time 10 http://127.0.0.1:8080/readyz
```

Attendre la reprise effective et laisser la sonde observer la période après retour au service ; prolonger l'observation dans un nouveau CSV si nécessaire. Même si la sonde échoue, remettre la base en service. Distinguer vie du processus, disponibilité de la dépendance et capacité à lire un inventaire. Examiner les compteurs bruts et calculer un SLI de succès des requêtes métier : préciser le numérateur, dénominateur, fenêtre et traitement des erreurs transport. Calculer le budget d'erreur temporel de 99,9 % pour un mois de 30 jours, puis pour le mois réel de la séance. Ne pas assimiler taux de requêtes réussies et disponibilité temporelle. Les compteurs serveur ignorent les requêtes qui n'atteignent jamais le serveur ; la sonde les voit. Les métriques redémarrent à zéro avec le processus.

**Variante si le temps manque :** analyser les CSV réels des TP précédents, ou un jeu de mesures fourni et identifié comme exemple. Ne pas les présenter comme des observations de votre pile.

### 2. Reconstruction déclarative (25 min)

Compose est déjà une forme de configuration déclarative ; cet exercice ne prétend pas constituer une recette Terraform. Dessiner les dépendances entre image, projet, configuration, réseau, volume et DB.

Vérifier que 8081 est libre et observer la configuration actuelle du port. Sur la pile dédiée, proposer le changement de port publié sur le loopback sans modifier le port interne et sans toucher à la DB. Exécuter un bloc à la fois :

```bash
tp config --quiet
APP_PORT=8081 tp up -d --no-deps --wait app
tp ps
curl -fsS http://127.0.0.1:8081/readyz
```

Comparer le port déclaré, le port effectivement exposé et l'identité du conteneur. La surcharge de variable fait partie de la configuration déclarative de ce lancement ; elle n'écrit pas dans `.env`. Le navigateur stocke sa session par origine : un autre port n'est pas une preuve de perte des données. Revenir au port initial, même si le test a échoué :

```bash
APP_PORT=8080 tp up -d --no-deps --wait app
curl -fsS http://127.0.0.1:8080/readyz
curl -fsS http://127.0.0.1:8080/metrics > artifacts/tp07/metrics-apres.txt
```

Recharger la session à l'URL initiale et vérifier sa progression. Documenter le plan de changement, le contrôle attendu, l'état observé et le rollback. Expliquer pourquoi le volume n'a pas été recréé et quels éléments manqueraient pour reconstruire sur un autre hôte.

### 3. Exploitation et responsabilités (15 min)

À partir du TP05 et des preuves présentes, établir qui possède les accès, qui surveille, qui restaure et qui supprime. Classer au moins trois alertes (symptôme, seuil à justifier, source de mesure, responsable, action). Distinguer métriques observées et SLO contractuels ; identifier les logs, secrets et coûts non maîtrisés. Conserver la pile TP01 pour TP08.

**Preuves :** CSV de la sonde ou source identifiée, calculs SLI/SLO, trois états de métriques, changement déclaratif et retour arrière, inventaire et responsabilités. Ne pas conclure à une disponibilité de 99,9 % sur la base de 90 secondes de test.

## TP08 — La Compagnie des Nuages ferme boutique (60 min)

**Mission.** Migrer le jeu sans perdre les aventuriers. Restaurer dans une seconde pile ; ne jamais écraser l'original.

**Ressources :** [procédure de restauration épinglée](https://github.com/sebastien-ribiere/mmo-GuildOps/blob/4ea018b9ca4d6e552dca2dcfd8d27120244c7bb1/README.md), [contrôle d'intégrité](https://github.com/sebastien-ribiere/mmo-GuildOps/blob/4ea018b9ca4d6e552dca2dcfd8d27120244c7bb1/scripts/integrity.sql).

### 1. Préparer la preuve (10 min)

Vérifier que la pile source TP01 est saine, que 18081 est libre, et qu'aucun projet, conteneur, réseau ou volume de restauration homonyme ne préexiste. Si une ressource homonyme existe, arrêter et choisir une cible neuve approuvée. Réutiliser le même mode de lancement et relever les identités des images source et cible. Le navigateur ne partage pas automatiquement une session entre 8080 et 18081 : créer un personnage de test par l'API, afin de comparer le même identifiant et la même récompense entre les deux environnements sans extraire de jeton du navigateur.

Dans un seul terminal Bash, sans trace shell (pas de set -x) :

```bash
umask 077
mkdir -p artifacts
# Utiliser un dossier neuf ; si mkdir échoue, arrêter (ne pas écraser une sauvegarde).
mkdir artifacts/tp08
SOURCE_APP_IMAGE=$(docker inspect -f '{{.Image}}' "$(tp ps -q app)")
SOURCE_DB_IMAGE=$(docker inspect -f '{{.Image}}' "$(tp ps -q db)")
TOKEN=$(curl -fsS --max-time 10 -H 'Content-Type: application/json' \
  -d '{"name":"Temoin migration"}' http://127.0.0.1:8080/api/players \
  | node -pe 'JSON.parse(require("fs").readFileSync(0,"utf8")).token')
test -n "$TOKEN" && test "$TOKEN" != undefined
```

Arrêter si le test échoue ; ne pas afficher le token. Utiliser la même variable dans les commandes suivantes :

```bash
curl -fsS --max-time 10 -X POST -H "Authorization: Bearer $TOKEN" \
  -H 'Idempotency-Key: tp08-accept' \
  http://127.0.0.1:8080/api/quests/welcome/accept
curl -fsS --max-time 10 -H "Authorization: Bearer $TOKEN" \
  -H 'Idempotency-Key: tp08-talk' -H 'Content-Type: application/json' \
  -d '{"action":"talk","target":"guildmaster"}' \
  http://127.0.0.1:8080/api/interactions
curl -fsS --max-time 10 -H "Authorization: Bearer $TOKEN" \
  http://127.0.0.1:8080/api/players/me > artifacts/tp08/player-source.json
```

Vérifier la quête complete et badge-guilde = 1 avant de poursuivre : `node -e 'const p=require("./artifacts/tp08/player-source.json");require("assert/strict").equal(p.quest,"complete");require("assert/strict").equal(p.inventory["badge-guilde"],1)'`. Ne pas publier les fichiers bruts. Annoncer la fenêtre de migration : arrêter tous les clients, générateurs de charge et sondes susceptibles d'écrire. Arrêter uniquement l'app source pour geler les écritures, pas PostgreSQL.

### 2. Sauvegarder et contrôler l'empreinte (15 min)

```bash
tp stop app &&
time tp exec -T db pg_dump -U guildops -d guildops --format=custom > artifacts/tp08/guildops.dump &&
test -s artifacts/tp08/guildops.dump &&
sha256sum artifacts/tp08/guildops.dump > artifacts/tp08/guildops.dump.sha256 &&
tp exec -T db psql -U guildops -d guildops -X -q -A -t -v ON_ERROR_STOP=1 -f - < scripts/integrity.sql > artifacts/tp08/integrity-source.txt
```

Noter l'heure du gel, le temps du dump et sa taille. Arrêter si une commande échoue ; un fichier non vide ne garantit pas une sauvegarde valide. Garder la source et son volume intacts. En cas d'abandon, relancer l'app source.

### 3. Restaurer dans la copie isolée (20 min)

Créer un fichier d'environnement distinct **uniquement s'il n'existe pas**, sous artifacts (ignoré par Git). Choisir un mot de passe différent et un port libre. Ne jamais réutiliser le nom du projet source.

```bash
(set -o noclobber; printf 'POSTGRES_PASSWORD=%s\nAPP_PORT=18081\n' "$(openssl rand -hex 16)" > artifacts/tp08/restore.env)
restore up -d --wait db &&
sha256sum -c artifacts/tp08/guildops.dump.sha256
```

Vérifier que la DB cible est neuve : aucun volume de restauration préexistant avant création, et aucune table applicative dans la base. Vérifier également qu'aucune variable d'environnement APP_PORT ou POSTGRES_PASSWORD exportée par le shell ne surcharge le fichier dédié. Seulement après contrôle d'empreinte réussi :

```bash
time restore exec -T db pg_restore -U guildops -d guildops --no-owner --exit-on-error < artifacts/tp08/guildops.dump &&
restore up -d --no-build --wait app &&
restore ps &&
# Comparer les ID réellement utilisés, avant toute validation métier.
test "$(docker inspect -f '{{.Image}}' "$(restore ps -q app)")" = "$SOURCE_APP_IMAGE" &&
test "$(docker inspect -f '{{.Image}}' "$(restore ps -q db)")" = "$SOURCE_DB_IMAGE" &&
curl -fsS http://127.0.0.1:18081/readyz &&
restore exec -T db psql -U guildops -d guildops -X -q -A -t -v ON_ERROR_STOP=1 -f - < scripts/integrity.sql > artifacts/tp08/integrity-restore.txt &&
diff -u artifacts/tp08/integrity-source.txt artifacts/tp08/integrity-restore.txt
```

Un diff vide est attendu. En cas d'écart : NO-GO, diagnostic, pas de réimport aveugle sur la même base. Relever également la preuve fonctionnelle :

```bash
curl -fsS --max-time 10 -H "Authorization: Bearer $TOKEN" \
  http://127.0.0.1:18081/api/players/me > artifacts/tp08/player-restore.json
node -e 'const fs=require("fs"),a=JSON.parse(fs.readFileSync("artifacts/tp08/player-source.json")),b=JSON.parse(fs.readFileSync("artifacts/tp08/player-restore.json"));require("assert/strict").deepEqual(a,b);require("assert/strict").equal(b.quest,"complete");require("assert/strict").equal(b.inventory["badge-guilde"],1);console.log("PASS : même personnage et récompense")'
```

Ce test valide le profil, pas le transfert du localStorage d'un navigateur. Ouvrir l'interface à http://localhost:18081 pour vérifier que le frontal est accessible, mais ne pas créer un nouveau personnage avant le contrôle d'intégrité.

### 4. Go/No-Go, retour arrière et nettoyage (15 min)

Comparer durée réelle, critères d'intégrité et preuve métier. Noter le temps entre gel des écritures et disponibilité de la copie. Le RTO doit aussi intégrer détection, décision, bascule et vérification ; le RPO dépend de la dernière sauvegarde exploitable et des écritures perdues. Ce petit dump ne démontre ni les 15 min de RPO ni les 2 h de RTO en production.

La source est votre voie de retour. Ne jamais basculer deux systèmes en écriture simultanée sans stratégie de réconciliation. Pour cet exercice de retour arrière, arrêter la copie app, relancer la source et vérifier le même joueur :

```bash
restore stop app
tp up -d --wait app
curl -fsS --max-time 10 -H "Authorization: Bearer $TOKEN" http://127.0.0.1:8080/api/players/me
unset TOKEN
```

Après validation du formateur et confirmation que le projet de restauration est bien jetable, supprimer **la copie uniquement** :

```bash
restore down -v --remove-orphans
docker ps -aq --filter label=com.docker.compose.project=guildops-restore
docker volume ls -q --filter label=com.docker.compose.project=guildops-restore
docker network ls -q --filter label=com.docker.compose.project=guildops-restore
tp ps
```

Les trois inventaires de la copie doivent être vides ; une commande en erreur ne prouve pas l'absence. Conserver les preuves expurgées et traiter les fichiers locaux (dump, secret, réponses) selon la consigne du formateur ; ne rien pousser sur Git. Ne jamais supprimer le volume source sans accord explicite.

**Preuves :** chronologie, empreinte du dump, comparaison intégrité et identité/inventaire, critères Go/No-Go, temps mesurés et plan de retour arrière. Une restauration logique réussie sur la même machine ne garantit pas la résilience géographique.
