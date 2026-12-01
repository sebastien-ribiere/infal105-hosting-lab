# TP03 — Plusieurs portes vers le village : Docker Swarm sur le véritable MMO

Ce TP fait passer le vrai jeu GuildOps (Node 22 et PostgreSQL 17, SHA `5366851565468f589b68f44b72eea4050ace2d04`) sous Docker Swarm. Il fait manipuler les notions de **service**, de **tâche**, de **réseau overlay**, de **réplication**, de **mise à jour** et de **retour arrière**, tout en vérifiant que la progression du joueur est conservée. Le TP dure **135 min** ; la mesure de charge (§ 11, 20 min) se fait à part, selon l'arbitrage du formateur.

**Ce TP ne montre pas de haute disponibilité.** Il n'y a qu'un nœud, une base et un volume (§ 13).

| Fichier | Rôle |
| --- | --- |
| [`stack.yaml`](stack.yaml) | Pile `guildops` : app (1 à 3 répliques) et PostgreSQL 17 unique, avec ses deux réseaux et son secret. Images figées par digest. |
| [`relais-loopback.mjs`](relais-loopback.mjs) | Ouvre le jeu dans le navigateur sur `127.0.0.1` sans publier le service. |
| [`analyse-mesures.mjs`](analyse-mesures.mjs) | Analyse le CSV de la sonde par phase, les synthèses de charge et les compteurs `/metrics` de chaque tâche. |
| [`recette.sh`](recette.sh) | Qualification automatisée (formateur) dans un moteur Docker isolé (§ 14). |

Preuves et résultats de qualification : [`qualification/lot-b/RAPPORT.md`](../../qualification/lot-b/RAPPORT.md).

## 0. Deux modes à ne pas confondre

| | **Mode TP (ce guide)** | **Mode qualification (`recette.sh`)** |
| --- | --- | --- |
| Moteur | Moteur Docker **dédié au binôme** : VM ou poste de labo, dont personne d'autre ne se sert | Moteur partagé ; Swarm tourne dans un conteneur Docker-in-Docker `infal105-b-dind` |
| `docker swarm init` | Oui, directement sur le moteur dédié | Uniquement dans le dind, **jamais** sur le moteur partagé |
| Accès navigateur | Relais lié à `127.0.0.1:8080` | Relais du dind, puis saut sur `127.0.0.1:18111` de l'hôte |

Réserver les 5 dernières minutes hors nettoyage à la synthèse des preuves. La charge de 20 min est optionnelle et séparée ; elle ne s'ajoute pas aux 135 min sans arbitrage.

Si votre moteur Docker sert aussi à d'autres (serveur partagé, pile d'un autre binôme), arrêtez-vous et prévenez le formateur. Il ne faut pas faire `docker swarm init` ni `docker swarm leave` sur un moteur qui ne vous appartient pas.

## 1. Préflight (10 min)

Depuis la racine de ce kit, avec le clone du jeu au SHA épinglé dans `work/mmo-GuildOps` (voir [`docs/DEMARRAGE_MMO.md`](../../docs/DEMARRAGE_MMO.md)) :

```bash
docker context show && docker info --format 'swarm={{.Swarm.LocalNodeState}} moteur={{.ServerVersion}}'
# Attendu : contexte de VOTRE moteur, swarm=inactive. « active » sans que vous l'ayez créé : arrêt.
node --version                                   # 22.x : sonde, charge et relais tournent dans l'image du jeu
unset GUILDOPS_IMAGE GUILDOPS_IMAGE_A GUILDOPS_IMAGE_B POSTGRES_IMAGE
LOCK_ENV=$(node oci/lock.mjs env --export)  # arrêter si échec
# Exécuter la ligne suivante seulement après succès.
eval "$LOCK_ENV"         # POSTGRES_IMAGE, GUILDOPS_IMAGE_A / _B par digest
node oci/lock.mjs check-checkout work/mmo-GuildOps
docker pull "$POSTGRES_IMAGE" && docker pull "$GUILDOPS_IMAGE_A" && docker pull "$GUILDOPS_IMAGE_B"
ss -ltn 'sport = :8080'                          # le port local du relais doit être libre
```

Les révisions `a` et `b` sont **le même code** : même SHA, mêmes calques. Seul le label OCI `infal105.revision` diffère. Elles servent à observer une mise à jour et un retour arrière par l'orchestrateur, **pas** une nouvelle version du jeu (`/healthz` ne renvoie aucune version). Si le registre est différent de celui du verrou, ajoutez `--repo` à `lock.mjs env` : le digest reste le même.

## 2. Initialiser un Swarm mono-nœud, sans exposition (10 min)

```bash
docker swarm init --advertise-addr 127.0.0.1 --listen-addr 127.0.0.1:2377 >/dev/null
docker info --format 'swarm={{.Swarm.LocalNodeState}} managers={{.Swarm.Managers}} noeuds={{.Swarm.Nodes}}'
docker node ls
```

- **La sortie de `swarm init` contient le jeton de jonction d'un worker.** Elle est donc envoyée vers `/dev/null`. Ne copiez jamais ce jeton dans un rapport, une capture ou un chat : il permet de faire entrer une machine dans votre cluster. N'utilisez pas `docker swarm join-token` pendant ce TP.
- Avec `127.0.0.1`, le plan de contrôle (2377/tcp) et le gossip (7946) n'écoutent que sur le loopback. En revanche, **le port de données VXLAN 4789/udp est ouvert par le noyau sur toutes les interfaces**, quoi qu'on fasse. Sur un poste branché à un réseau partagé, le filtrage doit être validé et effectué par l'administrateur avant le TP. Ne pas exécuter les exemples suivants en tant qu'étudiant ; si l'isolement ne peut être confirmé, le formateur réalise la démonstration dans le moteur isolé :

```bash
sudo ufw deny in 4789/udp                                           # Ubuntu (ufw actif)
sudo firewall-cmd --add-rich-rule='rule port port=4789 protocol=udp drop'   # Fedora/RHEL (firewalld)
sudo nft add rule inet filter input udp dport 4789 drop             # nftables (table/chaîne existantes)
ss -lunp | grep 4789                                                # constater l'écoute (0.0.0.0:4789)
```

Ces commandes de pare-feu n'ont pas été testées dans la qualification. Celle-ci tourne dans un dind, où 4789/udp n'existe que dans l'espace réseau du conteneur. Sous Docker Desktop, Swarm tourne dans la VM du produit : ce cas n'est pas testé (§ 13).

## 3. Créer le secret de la base (5 min)

```bash
openssl rand -hex 16 | tr -d '\n' | docker secret create guildops_db_password -
docker secret inspect guildops_db_password --format '{{.Spec.Name}} {{.CreatedAt}}'   # aucune valeur affichée
```

Le mot de passe passe directement par un tube, sans fichier, sans variable ni argument visible. Personne n'a besoin de le connaître : PostgreSQL le lit via `POSTGRES_PASSWORD_FILE`, l'application via le secret, et l'administration se fait par `docker exec … psql` sur le socket local. Il doit être **hexadécimal** : l'adaptateur de lancement refuse tout autre caractère, pour garder une URL valide.

## 4. Déployer en deux temps : la base, puis l'application (15 min)

Swarm ignore `depends_on`. Si tout est déployé d'un bloc, la première tâche de l'application peut démarrer avant la base. Elle échoue alors (`getaddrinfo ENOTFOUND db`) et Swarm la redémarre : ce comportement a été observé et conservé comme preuve (exploration, `qualification/lot-b/logs/exploration/etat-avant-nettoyage.log`). Pour un démarrage propre :

```bash
APP_REPLICAS=0 GUILDOPS_IMAGE=$GUILDOPS_IMAGE_A docker stack deploy --detach=false -c deploy/swarm/stack.yaml guildops
docker inspect -f '{{.State.Health.Status}}' $(docker ps -q -f label=com.docker.swarm.service.name=guildops_db)   # healthy
docker service scale --detach=false guildops_app=1
```

À observer et à noter dans le dossier :

```bash
docker service ls                         # répliques 1/1 et 1/1, image par digest, AUCUN port
docker service ps guildops_app            # tâches, nœud, état, erreurs éventuelles
docker service inspect --pretty guildops_app
docker service logs guildops_app          # « GuildOps Web prêt — postgresql »
docker network ls -f label=com.docker.stack.namespace=guildops
```

Ce que fixe `stack.yaml` :
- **base** : réplique unique, placée sur le manager, volume `guildops_db-data`, réseau `back` interne. Elle n'est jamais publiée et le réseau des clients ne peut pas résoudre `db`. Sa mise à jour est en `stop-first`, pour qu'il n'y ait jamais deux PostgreSQL sur le même volume ;
- **app** : healthcheck sur `/readyz`, repris du `compose.yaml` du jeu. Swarm n'envoie du trafic qu'aux tâches saines. La mise à jour se fait une tâche à la fois, en `start-first` (la nouvelle doit être saine avant l'arrêt de l'ancienne), avec `failure_action: rollback` ;
- **secret** : l'application ne sait lire que `DATABASE_URL`. Un adaptateur `sh` de quelques lignes, visible dans `entrypoint`, construit cette variable au démarrage à partir de `/run/secrets/db_password` (mode 0400, uid de l'utilisateur du conteneur). `docker service inspect` ne montre que la référence du secret. **Limite** : le processus `node` reçoit quand même `DATABASE_URL` dans son environnement. Quiconque peut lancer `docker exec` (le propriétaire du moteur ou le groupe `docker`) peut la lire. Un secret Swarm protège la spécification et les journaux ; ce n'est pas un coffre-fort.

## 5. Jouer dans le navigateur sans publier le service (15 min)

Ne publiez pas le service avec `ports:` ou `--publish`. L'**ingress Swarm** (routing mesh) écouterait sur **toutes les interfaces du nœud**, et Swarm n'offre pas d'équivalent au `127.0.0.1:8080:8080` de Compose. La qualification l'a vérifié : le port publié par l'ingress répondait sur l'adresse du nœud, pas seulement en local. Utilisez plutôt un relais, un conteneur ordinaire attaché au réseau overlay `front`, dont Docker publie le port **uniquement sur le loopback** :

```bash
docker run -d --name guildops-acces --network guildops_front -p 127.0.0.1:8080:8080 \
  -v "$PWD/deploy/swarm/relais-loopback.mjs:/relais.mjs:ro" "$GUILDOPS_IMAGE_A" node /relais.mjs
docker port guildops-acces        # 8080/tcp -> 127.0.0.1:8080
```

Ouvrez `http://localhost:8080` dans un profil navigateur distinct de TP01 (par exemple une fenêtre privée dédiée, conservée jusqu'au rollback). Le même port ne signifie pas la même base ni la même session. Créez un aventurier fictif, terminez « Bienvenue à la guilde », puis rechargez la page : la session et le badge doivent être conservés. Le client exige `localhost` ou HTTPS, car il génère ses clés d'idempotence avec `crypto.randomUUID`. Le relais vise l'adresse virtuelle (VIP) du service `app:8080`, que Swarm répartit **par connexion TCP**. Un navigateur qui garde sa connexion ouverte reste donc sur la même tâche : il n'y a pas d'affinité de session, mais pas de répartition requête par requête non plus.

## 6. Passer de 1 à 3 répliques (15 min)

```bash
docker service scale --detach=false guildops_app=3
docker service ps guildops_app --filter desired-state=running
docker ps -f label=com.docker.swarm.service.name=guildops_app --format '{{.Names}}'
for c in $(docker ps -q -f label=com.docker.swarm.service.name=guildops_app); do
  docker inspect -f '{{.Name}} {{(index .NetworkSettings.Networks "guildops_front").IPAddress}}' $c; done
```

`docker service scale` est une commande **impérative**. Un nouveau `docker stack deploy` revient à la valeur déclarée (`APP_REPLICAS`, 1 par défaut) : notez cet écart entre l'état réel et le fichier.

Pour observer des démarrages simultanés sur une base neuve, supprimez la pile et son volume (§ 12), redéployez la base seule, puis passez de 0 à 3. Les trois répliques exécutent alors en même temps la migration `001_init.sql`, sérialisée par le verrou PostgreSQL `pg_advisory_xact_lock(105001)`. Contrôlez les connexions :

```bash
docker exec $(docker ps -q -f label=com.docker.swarm.service.name=guildops_db) psql -U guildops -d guildops -c \
 "select application_name, host(client_addr), state, count(*) from pg_stat_activity where backend_type='client backend' and datname='guildops' group by 1,2,3 order by 1"
docker ps -q -f label=com.docker.swarm.service.name=guildops_app      # ID courts = suffixes des application_name
```

Budget : un pool de 10 connexions au plus par réplique, soit 3 × 10 = 30, et 40 pendant une mise à jour `start-first`, qui ajoute une 4ᵉ tâche. C'est sous la limite PostgreSQL par défaut (`max_connections` = 100). Toutes les connexions semblent venir de **la même adresse** : l'application joint la base par l'adresse virtuelle du service `db`, et le répartiteur IPVS de Swarm remplace l'adresse source (NAT). L'adaptateur de lancement ajoute donc `application_name=guildops-<ID du conteneur>` à `DATABASE_URL`, ce qui permet d'attribuer chaque connexion à une tâche.

## 7. Prouver la conservation du joueur entre répliques (15 min)

Le pilote commun [`qualification/lib/invariant.mjs`](../../qualification/lib/invariant.mjs) n'utilise que l'API publique du jeu. Il s'exécute **dans** le réseau `front`, depuis l'image du jeu, et vise chaque réplique **par son adresse de tâche**. On ne déduit pas une répartition d'un échantillon HTTP.

```bash
cli() { docker run --rm --network guildops_front --user "$(id -u):$(id -g)" -v "$PWD/qualification/lib:/drv:ro" \
  -v "$PWD/work/mmo-GuildOps/scripts:/scripts:ro" -v "$PWD/deploy/swarm:/swarm:ro" -v "$PWD/work/swarm-tp03:/work" "$GUILDOPS_IMAGE_A" "$@"; }
mkdir -p work/swarm-tp03 && chmod 700 work/swarm-tp03      # l'état contient le jeton de session (mode 0600) : jamais dans Git ni dans le rapport
# Si inv.json existe déjà, arrêter : il appartient à une exécution précédente.
collect_ips() {
  IPS=($(for c in $(docker ps -q -f label=com.docker.swarm.service.name=guildops_app); do
    docker inspect -f '{{(index .NetworkSettings.Networks "guildops_front").IPAddress}}' "$c"; done))
  printf '%s\n' "${IPS[@]}"
}
collect_ips
# Attendre 3 tâches saines, avec 3 IP distinctes, avant setup/verify.
cli node /drv/invariant.mjs setup  --target r1=http://${IPS[0]}:8080 --state /work/inv.json
cli node /drv/invariant.mjs verify --target r1=http://${IPS[0]}:8080 --target r2=http://${IPS[1]}:8080 \
  --target r3=http://${IPS[2]}:8080 --state /work/inv.json
cli node /drv/invariant.mjs concurrent --target r1=http://${IPS[0]}:8080 --target r2=http://${IPS[1]}:8080
```

Attendu : badge `badge-guilde` = 1 et quête `complete` sur chaque réplique. Le rejeu avec la même clé donne un résultat identique, et deux appels simultanés avec la même clé sur deux répliques ne donnent qu'**un seul** badge. Après chaque changement, attendre les trois tâches saines, relancer `collect_ips` puis la commande `verify` ci-dessus (pas `setup`) : les adresses changent, le jeton et le joueur restent les mêmes.

## 8. Sonde pendant la mise à jour et le retour arrière (25 min)

Démarrez la sonde du jeu **avant** le changement, attendez son premier succès, puis laissez-la tourner :

```bash
docker run -d --name guildops-sonde --network guildops_front --user "$(id -u):$(id -g)" \
  -v "$PWD/work/mmo-GuildOps/scripts:/scripts:ro" -v "$PWD/work/swarm-tp03:/work" "$GUILDOPS_IMAGE_A" \
  node /scripts/probe.mjs --base http://app:8080 --interval-ms 250 --out /work/sonde.csv
grep -m1 ',game,200,true,' work/swarm-tp03/sonde.csv                                   # premier succès
ev() { printf '%s\t%s\n' "$(date -u +%FT%T.%3NZ)" "$1" >> work/swarm-tp03/evenements.tsv; }

ev update-a-b
GUILDOPS_IMAGE=$GUILDOPS_IMAGE_B APP_REPLICAS=3 docker stack deploy --detach=false -c deploy/swarm/stack.yaml guildops
ev apres-update
docker service inspect guildops_app --format '{{.UpdateStatus.State}} {{.Spec.TaskTemplate.ContainerSpec.Image}}'
for c in $(docker ps -q -f label=com.docker.swarm.service.name=guildops_app); do   # image EFFECTIVEMENT utilisée
  docker inspect -f '{{.Name}} {{.Config.Image}} {{.Image}}' $c
  docker image inspect -f '{{index .Config.Labels "infal105.revision"}}' $(docker inspect -f '{{.Image}}' $c); done
# … invariant (§ 7, verify) …

ev rollback
docker service rollback --detach=false guildops_app
ev apres-rollback
# … même vérification : révision a ; invariant …
docker stop guildops-sonde && docker rm guildops-sonde
node deploy/swarm/analyse-mesures.mjs sonde work/swarm-tp03/sonde.csv work/swarm-tp03/evenements.tsv > work/swarm-tp03/sonde-analyse.json
```

Après `docker service rollback`, la spécification active (a) ne correspond plus au dernier `stack deploy` (b) : redéployer le fichier relancerait b. Relevez, phase par phase, les codes HTTP, les erreurs de transport, les latences (p50, p95, max) et la plus longue série d'échecs. **L'objectif n'est pas zéro erreur** : mesurez, puis interprétez au regard de l'ordre `start-first`, du healthcheck et de l'arrêt propre du jeu sur SIGTERM. Ce qui ne doit jamais arriver, c'est une perte d'état métier ou une récompense doublée. La qualification a mesuré ces valeurs (rapport, contrôle « sonde »).

### Échec et retour arrière automatiques (démonstration, 10 min)

Swarm surveille chaque nouvelle tâche (`monitor: 20s`). Si elle échoue, `failure_action: rollback` rétablit seul la spécification précédente. Pour le provoquer **sans toucher au jeu**, appliquez une configuration de déploiement volontairement fausse, identifiée et réversible, ici un healthcheck qui échoue toujours :

```bash
docker service update --detach=false --image $GUILDOPS_IMAGE_B --health-cmd 'exit 1' \
  --health-interval 2s --health-retries 2 --health-start-period 0s guildops_app
docker service inspect guildops_app --format '{{.UpdateStatus.State}} | {{.UpdateStatus.Message}}'
# attendu : rollback_completed | … update rolled back due to failure … ; image a et healthcheck d'origine
```

Constatez l'état, puis **ne relancez pas de `docker service rollback` à l'aveugle** : le retour arrière a déjà eu lieu. Un second rollback reviendrait à la spécification défaillante. Si l'état est `rollback_paused` ou `paused`, diagnostiquez d'abord avec `docker service ps --no-trunc` et `docker service logs`.

## 9. Ce qu'il faut rendre

Pour chaque observation : exigence, hypothèse, commande, résultat, limite, conséquence (cahier § « dossier »). Au minimum :
- `docker service ls` et `docker service ps` à 1 puis 3 répliques ;
- capture du jeu avec le badge, sans jeton ;
- sortie de `verify` après mise à jour et après rollback ;
- digest et révision des tâches avant, pendant et après ;
- tableau de la sonde par phase ;
- nombre de connexions PostgreSQL ;
- comparaison 1 vs 3 (§ 11), si le créneau complémentaire a été autorisé ; sinon analyser les mesures fournies en les identifiant comme telles ;
- preuve du nettoyage.

Ne collez jamais de jeton, de secret ou de sortie de `swarm init`.

## 10. Lecture des journaux et des métriques

`docker service logs guildops_app` mélange les tâches ; le préfixe indique la tâche. `/metrics` est **par processus** : interrogez chaque tâche par son adresse, avec `cli node /swarm/analyse-mesures.mjs metriques ${IPS[@]}`, pour voir combien de requêtes chacune a servies. Les compteurs repartent de zéro à chaque nouvelle tâche.

## 11. Charge bornée : 1 vs 3 répliques (20 min, séparé)

La charge **crée des joueurs** : elle se lance uniquement sur votre pile jetable.

```bash
for i in 1 2 3; do for r in 1 3; do
  docker service scale --detach=false guildops_app=$r
  cli node /scripts/load.mjs --base http://app:8080 --journeys 50 --concurrency 5 --out /work/charge-r$r-$i
done; done
node deploy/swarm/analyse-mesures.mjs charge work/swarm-tp03/charge-r*.json
```

Alternez 1 et 3 et répétez : une seule exécution ne prouve rien. Le script peut se terminer sans erreur malgré un échec métier : lisez `errors` et `failed_journeys` dans la synthèse JSON. Interprétez avec prudence :
- tout tourne sur une seule machine, client compris ;
- la base est unique ;
- la VIP répartit des connexions keep-alive, pas des requêtes ;
- 50 parcours durent environ une seconde.

Trois répliques sur un seul nœud n'ajoutent pas de capacité matérielle.

## 12. Nettoyage (10 min)

```bash
docker rm -f guildops-acces guildops-sonde 2>/dev/null
docker stack rm --detach=false guildops
docker ps -a -f label=com.docker.stack.namespace=guildops      # vide (attendre la fin des tâches)
docker network ls -f label=com.docker.stack.namespace=guildops # vide
docker secret rm guildops_db_password
docker volume rm guildops_db-data          # SEULEMENT si les données sont jetables : supprime joueurs et badges
docker swarm leave --force                 # SEULEMENT si ce Swarm a été créé pour le TP sur votre moteur dédié
rm -f work/swarm-tp03/inv.json            # uniquement le fichier d'état de CE TP ; conserver les mesures et le checkout
# Vérifier ensuite que les ports et ressources du TP sont libérés.
```

## 13. Points uniques de panne et limites

- **Nœud** : un seul manager, sans quorum. La perte de la machine arrête tout, et Swarm ne peut replanifier nulle part.
- **Base et stockage** : un seul PostgreSQL sur un volume **local** au manager. Le perdre, c'est perdre les données (TP08 pour la sauvegarde). Trois répliques de l'application ne protègent ni la base, ni le disque, ni le nœud.
- **Haute disponibilité multi-nœuds** : non démontrée. Il faudrait au moins trois managers, un stockage partagé ou répliqué, et une base répliquée hors de ce TP.
- **Exposition** :
  - l'ingress publie sur toutes les interfaces ;
  - 4789/udp est ouvert ;
  - le jeton de jonction donne accès au cluster ;
  - le mode d'authentification du jeu est de laboratoire.

  Aucune exposition réseau libre n'est permise.
- **Secrets** : chiffrés dans le Raft du manager et montés en tmpfs, mais lisibles par le processus et par quiconque contrôle le moteur Docker.
- **Révisions a et b** : même code, ce qui démontre le mécanisme d'update et de rollback, pas une migration de schéma. Ce SHA ne gère pas les migrations ultérieures.
- **Non testé** : Docker Desktop (Windows, macOS), WSL2, proxy d'école, arm64, postes CESI, et les commandes de pare-feu du § 2.

## 14. Qualification (formateur)

`deploy/swarm/recette.sh <checkout du jeu>` rejoue l'ensemble (CA-B1 à CA-B5) dans un **manager dédié et jetable**, sans jamais toucher au Swarm du moteur hôte. Toutes les ressources de l'hôte portent le préfixe `infal105-b` :

| Ressource | Rôle |
| --- | --- |
| `infal105-b-dind` | Moteur Docker-in-Docker par digest du verrou, privilégié, aucun port publié |
| `infal105-b-dind-data` | Son stockage |
| `infal105-b-net` | Bridge dédié ; le registre de labo y est connecté le temps de la recette |

Ses étapes :
- `swarm init` masqué ;
- démonstration de l'ingress ;
- relais du guide ;
- navigateur 3D et 2D ;
- base neuve et 3 démarrages simultanés ;
- invariant après chaque étape ;
- charge 1 vs 3 entrelacée ×3 ;
- sonde pendant mise à jour, rollback et échec provoqué ;
- recherche des secrets ;
- nettoyage vérifié.

Résultats : `qualification/lot-b/logs/recette/results.tsv` et [rapport](../../qualification/lot-b/RAPPORT.md).
