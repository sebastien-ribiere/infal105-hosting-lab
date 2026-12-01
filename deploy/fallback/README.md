# TP05 — repli local qualifié : « hébergeur simulé » (Caddy HTTPS)

À utiliser quand le parcours cloud ([AWS](../../cloud/AWS_ECR_FARGATE.md) ou [Azure](../../cloud/AZURE_ACR_CONTAINER_APPS.md)) n'est pas autorisé, pas validé au préflight, ou pas disponible pour la classe. **Ce n'est pas un cloud.**

Ce repli **n'ajoute aucun service** : il réutilise tel quel `deploy/hebergeur-local/` du jeu (SHA `5366851565468f589b68f44b72eea4050ace2d04` : `compose.yaml`, `Caddyfile`, `README.md`) et ne fait qu'y superposer [`oci/hebergeur.pinned.yaml`](../../oci/hebergeur.pinned.yaml), qui fige Caddy, PostgreSQL et l'**artefact MMO du lot A** par digest (pas de build local).

| | Repli local | Cible cloud |
| --- | --- | --- |
| Entrée | Caddy seul publié, HTTPS, autorité **locale** | ALB/ACM ou ingress Container Apps, certificat public |
| API | non publiée, réseau `front` | sous-réseau privé |
| Base | PostgreSQL 17, réseau `internal` sans sortie | RDS / Flexible Server privés |
| /metrics | 404 sur l'entrée, joignable en interne | selon décision (voir guides) |
| Secrets | `hebergeur.env` local (mode 600) | Secrets Manager / secret Container Apps |

## Lancer (Bash, Linux/WSL2)

Prérequis : Docker Engine + Compose, Node 22, `jq`, `curl`, `openssl` ; checkout du jeu au SHA épinglé (`node oci/lock.mjs check-checkout <jeu>`) ; artefact du verrou tirable.

```bash
KIT=$PWD                                   # racine du kit infal105-hosting-lab
JEU="$KIT/work/mmo-GuildOps"             # checkout du jeu
PROJET=guildops-hebergeur PORT=8443        # nom de projet et port DÉDIÉS
mkdir -p "$KIT/work/fallback-tp05" && chmod 700 "$KIT/work/fallback-tp05"
cd "$KIT/work/fallback-tp05"
# Arrêter si les fichiers d'état ou le projet/volumes/réseaux existent déjà.
node "$KIT/oci/lock.mjs" check-checkout "$JEU"
node "$KIT/oci/lock.mjs" env > images.env
umask 077
(set -o noclobber; printf 'POSTGRES_PASSWORD=%s\nPROXY_PORT=%s\n' "$(openssl rand -hex 16)" "$PORT" > hebergeur.env)
# UNE seule définition, réutilisée pour TOUS les appels : même -p, mêmes --env-file, mêmes -f.
P() { docker compose -p "$PROJET" --env-file hebergeur.env --env-file images.env -f "$JEU/deploy/hebergeur-local/compose.yaml" -f "$KIT/oci/hebergeur.pinned.yaml" "$@"; }
P config --images                         # 3 références @sha256, aucune construction
P up -d --wait
P cp proxy:/data/caddy/pki/authorities/local/root.crt hebergeur-root.crt
curl --cacert hebergeur-root.crt https://localhost:$PORT/readyz
```

Ouvrir `https://localhost:8443` après validation de la CA locale par le formateur. Si le navigateur refuse le certificat, noter le refus : ne pas désactiver la sécurité du navigateur ni importer une CA dans le magasin système sans autorisation. Utiliser un profil de test approuvé ou les preuves API strictes avec `--cacert`.

## Vérifier (preuves à produire et à interpréter)

```bash
P ps                                                     # seul proxy publie un port, sur 127.0.0.1
curl -s -o /dev/null https://localhost:$PORT/; echo "rc=$?"   # 60 si CA non approuvée ; 0 si déjà approuvée ; autre = diagnostic
curl --cacert hebergeur-root.crt -o /dev/null -w '%{http_code}\n' https://localhost:$PORT/metrics   # 404
P exec app node -e "fetch('http://localhost:8080/metrics').then(r=>r.text()).then(t=>console.log(t.split('\n').filter(l=>l.startsWith('guildops_storage_ready')).join('\n')))"
( . "$KIT/qualification/lib/qa-lib.sh"; qa_no_egress P exec -T db )
# Un code non nul signifie contrôle négatif en échec ou absence de verdict, pas isolation prouvée.
docker inspect -f '{{.HostConfig.ReadonlyRootfs}} {{.HostConfig.CapDrop}} {{.Config.User}}' $(P ps -q app)
P logs proxy --tail 3 --no-log-prefix                    # une ligne JSON par requête
# Invariant commun par le frontal HTTPS (jeton conservé dans etat.json, jamais affiché) :
NODE_EXTRA_CA_CERTS=hebergeur-root.crt node "$KIT/qualification/lib/invariant.mjs" setup  --target frontal=https://localhost:$PORT --state etat.json
P up -d --force-recreate --no-deps --wait app            # recréer l'application seule
NODE_EXTRA_CA_CERTS=hebergeur-root.crt node "$KIT/qualification/lib/invariant.mjs" verify --target frontal=https://localhost:$PORT --state etat.json
# Variante E2E formateur uniquement (dépendances de test installées) :
NODE_EXTRA_CA_CERTS=$PWD/hebergeur-root.crt E2E_URL=https://localhost:$PORT E2E_IGNORE_HTTPS_ERRORS=1 node "$JEU/tests/e2e/browser.mjs"
```

`E2E_IGNORE_HTTPS_ERRORS=1` ne concerne que le navigateur de test ; les appels Node vérifient le certificat avec l'autorité exportée.

## Détruire (obligatoire, à consigner)

```bash
# Vérifier le contexte, le projet et les volumes ; après accord du formateur seulement :
P down -v --remove-orphans
docker ps -a  --filter label=com.docker.compose.project=$PROJET -q   # vide
docker volume ls --filter label=com.docker.compose.project=$PROJET -q # vide
docker network ls --filter label=com.docker.compose.project=$PROJET -q # vide
rm -f hebergeur.env images.env hebergeur-root.crt etat.json
```

Sans `-p`, `down -v` viserait le projet par défaut du dossier, donc potentiellement une autre pile et son volume.

## Recette automatisée (formateur uniquement, moteur dédié)

[`recette.sh`](recette.sh) rejoue tous ces contrôles sur une pile dédiée (`-p infal105-d-hebergeur`, port 127.0.0.1:18130), plus : refus d'un nom d'hôte hors certificat, base injoignable depuis le réseau `front`, `/metrics` lu depuis un client du réseau privé, invariant relu par l'adresse interne de l'app avant et après recréation, absence de mot de passe et de jeton dans les journaux, volumes des autres piles intacts. Résultats : [`qualification/lot-d/RAPPORT.md`](../../qualification/lot-d/RAPPORT.md).

```bash
deploy/fallback/recette.sh work/mmo-GuildOps [dossier de sortie]
```

## Ce que ce repli NE prouve PAS

- **IAM fournisseur** : aucun rôle, aucune politique, aucune identité managée ; les responsabilités se lisent dans la configuration (qui publie un port, qui détient le mot de passe).
- **Zones et disponibilité** : une seule machine, un seul processus app, une seule base ; aucune redondance.
- **Facturation** : coût nul, aucune estimation cloud validée par ce repli.
- **Confiance publique du certificat** : autorité locale uniquement.
- **TLS entre l'app et la base** : le compose du jeu se connecte en clair sur le réseau interne ; le TLS PostgreSQL vérifié est qualifié **séparément** (`qualification/lot-d/tls-pg.sh`).
- **Durcissement de la base** : le conteneur `db` garde un système de fichiers inscriptible et les capacités par défaut (configuration du jeu) ; l'app, elle, peut sortir sur Internet par le réseau `front`.
- Docker Desktop / Windows / poste CESI : non testés.
