# Lot D — TP05 hébergement AWS/Azure et repli : rapport

**Statut : proposé pour revue humaine (issue #8). Aucune PR, aucune fusion.** Le **repli local** et le **TLS PostgreSQL** sont qualifiés localement. Les **parcours AWS et Azure sont documentés et non exécutés** : aucune ressource cloud, aucun compte, aucune CLI authentifiée, aucune dépense. **Aucun GO cloud** ne peut être donné avant le préflight humain et les arbitrages ci-dessous.

| Élément | Valeur |
| --- | --- |
| Contrat | docs/23 § Lot D (CA-D1 à CA-D5), docs/21 § 6 point 4 |
| SHA source | `5366851565468f589b68f44b72eea4050ace2d04` (checkout détaché, propre, package-lock `13aa869d…`, vérifié par `oci/lock.mjs check-checkout`) |
| SHA infra (kit) | `627894e4e24cedfbdc9d0425a8fdb588cc048178` pour les deux recettes finales. Le seul écart d'arbre consigné (« 1 modif. ») est le dossier de sortie `qualification/lot-d/logs/`, non suivi au moment de l'exécution. Les commits suivants ne modifient que de la documentation et ces preuves : aucune relance n'était nécessaire. |
| Exécutant / date | Claude Code, 30/11/2026, 15:24–15:26 UTC |
| Environnement | Ubuntu 24.04.5, Linux 6.8.0 x86_64, Docker Engine 29.9.3, Compose v5.7.0, Node 22.22.1 (hôte), Chrome 157, curl 8.5.0, OpenSSL 3.0.13. Moteur partagé, isolement par le préfixe `infal105-d`. |
| Image app | révision a : `127.0.0.1:5105/infal105/guildops-mmo@sha256:da0932d9902936771451af84003aadc1a595473fb4e13e64eaab2810f8e64978` (index `sha256:4e6b40de…af6e`). Dans l'image : Node 22.23.5, OpenSSL 3.5.9, pg 8.16.3, pg-connection-string 2.14.1. |
| Bases | `postgres:17-bookworm@sha256:1eff563f6c868b9b433566e9f3cf6e5c79fbd3b95bf70ec7277d376cdbfc50d7` (PostgreSQL 17.12), `caddy:2.10-alpine@sha256:4c6e91c6ed0e2fa03efd5b44747b625fec79bc9cd06ac5235a779726618e530d` |
| Fichiers du jeu réutilisés | `deploy/hebergeur-local/compose.yaml` (sha256 `454cb7fb…ae21`) et `Caddyfile` (`ac981e85…f3c3`), inchangés ; surcouche `oci/hebergeur.pinned.yaml` (`a2c829fc…1354`) |

## Exécuté

### A. CA-D2 — TLS PostgreSQL avec le client réel de l'artefact

Commande : `qualification/lot-d/tls-pg.sh`. Journaux : [`logs/tls-pg/`](logs/tls-pg/) (`results.tsv`, un journal par cas).

Montage :
- PostgreSQL 17 (image du verrou) avec `ssl=on`, `ssl_min_protocol_version=TLSv1.2` et `pg_hba` en **`hostssl` seul** ;
- certificat serveur émis par une **CA de labo jetable**, avec pour seul nom `DNS:db-tls` ;
- une seconde CA « autre-ca » pour les refus, et l'alias réseau `pg-autre-nom`, absent du certificat ;
- réseau Docker interne, aucun port publié.

Chaque cas démarre **l'artefact lui-même** avec sa commande par défaut, en lecture seule et sans capacités. Le verdict est donc celui de l'application : elle démarre et `/readyz` répond 200, ou elle s'arrête sur une erreur. Les acceptations sont confirmées côté serveur par `pg_stat_ssl` (TLSv1.3, `TLS_AES_256_GCM_SHA384`). Le mot de passe de labo est masqué dans tous les journaux.

| # | Cas | `DATABASE_URL` / environnement | Attendu | Observé | Statut | Journal |
| --- | --- | --- | --- | --- | --- | --- |
| 0 | Magasin de CA de Node dans l'image | 116 racines | — | DigiCert Global Root G2, Microsoft RSA/ECC Root 2017, DigiCert G3 et Amazon Root CA 1 **présentes** ; **DigiCert Global Root CA (G1)** et Baltimore **absentes** ; aucune CA « Amazon RDS » | constat | 01 |
| 1 | verify-full, bonne CA, bon nom | `sslmode=verify-full&sslrootcert=/ca/ca.crt` | accepté | accepté, TLSv1.3 | PASS | 04 |
| 2 | verify-full, mauvaise CA | `…sslrootcert=/ca/autre-ca.crt` | refusé | refusé, `UNABLE_TO_VERIFY_LEAF_SIGNATURE` | PASS | 05 |
| 3 | verify-full, mauvais nom | hôte `pg-autre-nom` | refusé | refusé, `ERR_TLS_CERT_ALTNAME_INVALID` | PASS | 06 |
| 4 | verify-full sans CA fournie | `sslmode=verify-full` | refusé | refusé, `UNABLE_TO_VERIFY_LEAF_SIGNATURE` | PASS | 07 |
| 5 | require sans CA | `sslmode=require` | refusé (déduit de la lecture du code) | refusé + avertissement « treated as aliases for verify-full » | PASS | 08 |
| 6 | require, bonne CA, mauvais nom | `sslmode=require&sslrootcert=…` | refusé | refusé, `ERR_TLS_CERT_ALTNAME_INVALID` | PASS | 09 |
| 7 | require, bonne CA, bon nom | idem, hôte `db-tls` | accepté | accepté, TLSv1.3 | PASS | 10 |
| 8 | **libpq-compat require sans CA** | `uselibpqcompat=true&sslmode=require` | accepté **sans vérification** | accepté, TLSv1.3, aucune vérification : **à proscrire** | PASS (démonstration négative) | 11 |
| 9 | NODE_EXTRA_CA_CERTS, bonne CA | `sslmode=verify-full` + `NODE_EXTRA_CA_CERTS=/ca/ca.crt` | accepté | accepté | PASS | 12 |
| 10 | NODE_EXTRA_CA_CERTS, mauvaise CA | `…=/ca/autre-ca.crt` | refusé | refusé | PASS | 13 |
| 11 | NODE_EXTRA_CA_CERTS, mauvais nom | hôte `pg-autre-nom` | refusé | refusé, `ERR_TLS_CERT_ALTNAME_INVALID` | PASS | 14 |
| 12 | PGSSLMODE sans sslmode dans l'URL | `PGSSLMODE=verify-full` + `NODE_EXTRA_CA_CERTS` | accepté | accepté | PASS | 15 |
| 13 | sans sslmode | — | refusé par le serveur | `no pg_hba.conf entry … no encryption` (28000) | PASS | 16 |
| 14 | sslmode=disable | `sslmode=disable` | refusé par le serveur | idem (28000) | PASS | 17 |
| 15 | CA passée par variable et écrite dans `/tmp` (tmpfs) par un adaptateur de lancement ; bonne CA | `…sslrootcert=/tmp/pg-ca.pem`, `PG_CA_PEM`, `sh -c '… && exec node src/server.mjs'` | accepté | accepté (image et digest inchangés, rootfs RO) | PASS | 18 |
| 16 | même adaptateur, mauvaise CA | `PG_CA_PEM` = autre-ca | refusé | refusé | PASS | 19 |
| 17 | même adaptateur, mauvais nom | hôte `pg-autre-nom` | refusé | refusé | PASS | 20 |
| 18 | Migration : rôle sans CREATE, base vide | rôle non superutilisateur | refusé | `permission denied for schema public` (42501) | PASS | 21, 30 |
| 19 | Migration : propriétaire de la base, 1er démarrage | rôle propriétaire non superutilisateur | accepté | accepté ; 3 tables appartenant à `guildops_owner` | PASS | 22 |
| 20 | Migration : rôle DML seul, tables existantes | `USAGE` + `SELECT/INSERT/UPDATE/DELETE` | à observer | **refusé**, 42501 (`CREATE TABLE IF NOT EXISTS` exige le droit CREATE) | OBSERVÉ | 23 |
| 21 | Migration : propriétaire, redémarrage | — | accepté | accepté | PASS | 24 |

Bilan : **21 cas, 0 écart**. Nettoyage : aucun conteneur, volume ni réseau `infal105-d-tls` restant ; PKI et fichiers d'environnement supprimés.

**Conclusions pour le cloud**
- Toujours écrire **`sslmode=verify-full`**. `require` ne vérifie aujourd'hui que par un choix de version de pg-connection-string 2.x ; la v3 et pg v9 adopteront la sémantique libpq, sans vérification.
- **AWS** : la CA RDS n'est pas dans le magasin de Node, il faut donc la fournir. Le cas 15 montre une voie sans modifier l'image (arbitrage 2).
- **Azure** : les racines annoncées pour Flexible Server (DigiCert G2, Microsoft RSA 2017) sont présentes. `verify-full` sans fichier devrait suffire, à confirmer en réel. Une chaîne G1 serait en revanche refusée (arbitrage 5).
- Au SHA retenu, le rôle de l'application doit avoir le droit CREATE sur `public` à **chaque** démarrage (arbitrage 4).

### B. CA-D5 — repli « hébergeur simulé » Caddy

Commande : `deploy/fallback/recette.sh <checkout du jeu>`. Projet `-p infal105-d-hebergeur`, port 127.0.0.1:18130 ; tous les appels Compose passent par une seule fonction (même `-p`, mêmes `--env-file`, mêmes `-f`). Journaux : [`logs/fallback/`](logs/fallback/).

| # | Contrôle | Attendu | Observé | Statut | Journal |
| --- | --- | --- | --- | --- | --- |
| 1 | Préflight | checkout au SHA, port libre, pas de projet homonyme | conforme | PASS | 01 |
| 2 | Configuration résolue | fichiers du jeu inchangés, 3 images `@sha256`, aucun `build` | conforme | PASS | 02 |
| 3 | Démarrage `up --wait` | 3 services sains | sains en 10 s | PASS | 03 |
| 4 | Réseau, TLS, conteneurs (19 sous-contrôles) | voir colonne Observé | 3 digests ; **seul le proxy est publié, sur 127.0.0.1:18130** (app et db sans port) ; HTTP clair → 400 ; **sans CA → curl 60** ; **avec la CA → 200** ; nom hors certificat → curl 35 ; HSTS + nosniff, sans en-tête Server ; **/metrics public → 404** ; **/metrics interne** (client du réseau `front`) → `guildops_storage_ready 1` ; base injoignable depuis `front` (EAI_AGAIN) ; base sans sortie ; réseau `back` interne ; app en rootfs RO, CapDrop ALL, no-new-privileges, uid 1000 ; proxy en RO, CapDrop ALL + NET_BIND_SERVICE ; quotas 128M/256M/512M | PASS | 04 |
| 5 | Navigateur 3D par le frontal | parcours complet | PASS | PASS | 05, captures-e2e/3d |
| 6 | Navigateur 2D par le frontal | parcours complet | PASS | PASS | 06, captures-e2e/2d |
| 7 | Invariant **avant** recréation | setup + verify par le frontal HTTPS, puis verify par l'adresse interne de l'app | setup 4/4, verify frontal 4/4, verify `app-interne` (172.26.0.2) 4/4 | PASS | 07 |
| 8 | Recréation de l'app | nouveau conteneur, frontal de nouveau stable | `2029a8fd…` → `078ab10b…` ; 5 réponses 200 consécutives | PASS | 08 |
| 9 | Invariant **après** recréation | même jeton, même joueur, rejeu identique, badge 1 | frontal 4/4, interne 4/4 | PASS | 09 |
| 10 | Journaux | mode postgresql, JSON par requête, aucun secret | `GuildOps Web prêt — postgresql` ; 114 lignes de proxy, dont 86 requêtes ; ni mot de passe ni jeton dans app/proxy/db | PASS | 10, journal-*.{log,jsonl} |
| 11 | Destruction | rien de `infal105-d-hebergeur` ne reste ; autres volumes intacts | conforme, aucun volume tiers disparu | PASS | 11 |
| 12 | Hygiène des preuves | ni mot de passe ni jeton dans `logs/fallback` | conforme | PASS | 12 |

Bilan : **12/12 PASS**.

Échec d'outillage conservé dans [`logs/fallback-essai1-echec-outillage/`](logs/fallback-essai1-echec-outillage/). Le premier essai, sur arbre non commité, a marqué le contrôle 4 en échec : mon assertion attendait `NET_BIND_SERVICE` alors que Docker rapporte `CAP_NET_BIND_SERVICE`. La configuration n'était pas en cause. L'assertion a été corrigée avant le commit `627894e`.

**Ce que le repli ne prouve pas** : IAM fournisseur, zones et redondance, facturation, confiance publique du certificat. Il ne prouve pas non plus le TLS entre l'app et la base, que le compose du jeu fait en clair sur le réseau interne ; ce point est qualifié séparément en A. Le conteneur `db` reste inscriptible avec les capacités par défaut, et l'app a une sortie Internet par `front`. Docker Desktop, Windows et le poste CESI ne sont pas testés.

## Rebasage sur la convergence et requalification (`9df5b7e`)

Rebasé sur `feat/convergence-mmo-guildops` (`6e579f3`, fusion du lot A) sans conflit. Le commit `c12a5c6` (alignement de `VALIDATION_ET_LIMITES.md`) est retiré : son contenu est déjà dans la base.

Le lot A a identifié des défauts de fiabilité. Voici leur report via `qualification/lib/qa-lib.sh` :

| Défaut (critères du lot A) | Correction dans le lot D |
| --- | --- |
| `! hb exec -T db bash -c "</dev/tcp/1.1.1.1/443"` acceptait toute erreur de `docker exec` | `qa_no_egress hb exec -T db` : exécution prouvée, puis `rc=1/124` rapporté par le conteneur |
| `! hb exec -T app sh -c "touch /app/x"` : idem | `qa_readonly_fs /app hb exec -T app` : « Read-only file system » exigé |
| « base injoignable depuis front » : `! front node …`, donc un `docker run` en échec passait | verdict rendu par node : `rc=10` (erreur réseau) ou `11` (délai) exigé |
| Absences de secret : `! grep -qF`, donc un fichier absent (rc=2) valait absence | `absent_f` : `rc=1` exigé ; jeton illisible = échec |
| Préflight et destruction par filtres docker, docker en échec = « rien » | `qa_kit_clean`, `qa_engine_check`, `check-ref`, `qa_assert_absent`, `qa_destroy` |
| TLS pg : un `docker run` en échec donnait `refuse`, donc PASS sur les cas négatifs | `refuse` exige un démarrage réel suivi d'un arrêt en erreur (code ≠ 0). Sinon : `erreur-outillage` ou `arret-inattendu`. L'infrastructure (réseau, volume, PostgreSQL sain) est vérifiée avant tout cas. |

Contrôles rejoués au SHA `9df5b7e` (journaux `logs/requalification-9df5b7e/`) :

- TLS pg : **20 cas conformes + 1 observé** (rôle DML seul : refus `42501`, inchangé), nettoyage `qa_destroy` vérifié.
- Repli Caddy : **12/12 PASS** (sonde de sortie `rc=1`, `/app` en lecture seule, nettoyage vérifié).

Moteur : moteur Docker partagé de la machine, par **dérogation explicite** `INFAL105_MOTEUR_PARTAGE=accepte`, consignée dans chaque journal. Les ressources sont préfixées (`infal105-d-*`) et leur absence est prouvée avant et après chaque run. Le moteur isolé du lot A ne publie pas le port 18130 du repli.

## Documenté, non exécuté

| Contrôle | Document | Statut |
| --- | --- | --- |
| CA-D1 Préflight AWS (P1–P12) et Azure (P1–P12) | [`cloud/AWS_ECR_FARGATE.md`](../../cloud/AWS_ECR_FARGATE.md) § 1, [`cloud/AZURE_ACR_CONTAINER_APPS.md`](../../cloud/AZURE_ACR_CONTAINER_APPS.md) § 1 | SKIP (non exécuté) |
| CA-D2 Copie de l'artefact à digest constant (ECR, ACR), base privée, rôle SQL, secret `DATABASE_URL`, TLS réel | guides § 2–5 | SKIP. Le TLS et les permissions sont qualifiés **localement** (A) |
| CA-D3 HTTPS navigateur, parcours, invariant après recréation, /metrics, absence de DB publique (V1–V13) | guides § 6 | SKIP |
| CA-D4 Coûts estimés datés | guides § 7, [`cloud/COMPARATIF_OFFRES.csv`](../../cloud/COMPARATIF_OFFRES.csv) | estimations, **pas des mesures** |
| CA-D4 Nettoyage cloud vérifié | guides § 8 | SKIP |
| Point d'entrée, distinction exécuté/documenté, mode volatile interdit comme preuve | [`cloud/DEPLIEMENT_GUIDE.md`](../../cloud/DEPLIEMENT_GUIDE.md) | rédigé |

**Prix (relevés le 30/11/2026)**
- Azure, France Central, en EUR, via l'API publique Retail Prices :
  - PostgreSQL Flexible B1ms : 0,0171 €/h ; stockage : 0,1194 €/Go·mois ;
  - ACR Basic : 0,1496 €/jour ;
  - Log Analytics : 2,4777 €/Go au-delà de 5 Go gratuits ;
  - Container Apps : octrois gratuits de 180 000 vCPU·s et 360 000 Gio·s par mois. Le prix à la seconde n'a pas pu être lu (l'API l'arrondit).
- AWS : **RDS et l'ensemble des prix de la région sont à relever dans le calculateur AWS pour la région validée par le formateur.** Seuls des exemples us-east publiés sur les pages publiques sont cités, avec leur source (Fargate, ECR, Secrets Manager, IPv4, ALB, PrivateLink, NAT). Aucun prix n'a été inventé.

## Arbitrages demandés au formateur

1. **Accès HTTPS du navigateur sur AWS (CA-D1/CA-D3).**
   - A. ALB exposé à Internet, SG limité au CIDR de l'école, certificat ACM, règle `/metrics` → 404. Conforme, mais demande un **nom de domaine** et un certificat validé, et l'ALB est facturé à l'heure.
   - B. Pas d'entrée publique, tunnel SSM (ECS Exec). Sans coût d'ALB, mais le navigateur voit `http://localhost` : c'est un **déploiement partiel** tant que le tunnel n'est pas reconnu comme accès contrôlé.
   - C. IP publique de la tâche en HTTP. **Non conforme** (pas d'HTTPS), à exclure.
2. **CA RDS non publique (CA-D2).**
   - A. Adaptateur de lancement : bundle régional passé en variable, écrit dans `/tmp` puis `exec node`. **Qualifié localement** (cas 15–17), même digest, image non modifiée. Seule la commande change, comme l'adaptateur du lot B. Taille du bundle à contrôler face à la limite de la définition de tâche.
   - B. Image dérivée avec le bundle. **Nouveau digest**, donc PR, requalification et décision CA-A2.
   - C. Volume EFS. Coût et complexité supplémentaires.
   - Sans décision, le parcours AWS ne peut pas vérifier le certificat. Il est bloqué, puisque la vérification TLS ne doit pas être neutralisée.
3. **`/metrics` exposé par l'ingress Azure Container Apps (CA-D3).**
   - A. Accepter l'écart, restreint aux IP de l'école, et le consigner non conforme. Le résultat est alors partiel sur ce point.
   - B. Frontal Caddy en sidecar : nouveau Caddyfile côté kit (`localhost:8080`, `/metrics` → 404), à écrire et à qualifier.
   - C. Ingress interne avec VPN/bastion. Infrastructure coûteuse, exclue sans autorisation.
4. **Droit CREATE exigé à chaque démarrage (migrations).** Constat local : un rôle DML seul fait échouer le démarrage même quand les tables existent.
   - A. Rôle unique **propriétaire de la base**, non superutilisateur, distinct de l'administrateur RDS/Azure. C'est la voie documentée ; l'app garde des droits DDL sur sa base.
   - B. PR applicative séparant migration et exécution. Nouveau SHA et requalification de la baseline, hors période de cours.
5. **Racine DigiCert Global Root CA (G1) absente de Node 22.23.5 dans l'image.**
   - A. Vérifier au préflight Azure que le serveur présente la chaîne G2 ou Microsoft 2017. Le test est que l'app démarre en `verify-full` sans CA fournie.
   - B. Si la chaîne G1 est présente, fournir la CA par l'adaptateur de l'arbitrage 2A.
   - C. Ne jamais contourner avec `uselibpqcompat`/`require` sans vérification (cas 8).
   - Conséquence possible : un échec de démarrage sur Azure qui ne viendrait ni du réseau ni des droits.

## Limites

- Une seule machine Linux, avec un moteur partagé avec d'autres lots. Ni Docker Desktop, ni WSL2, ni poste CESI, ni proxy.
- Le TLS est qualifié avec une CA de labo, pas avec les CA réelles RDS ou Azure. La chaîne Azure annoncée vient de la documentation Microsoft et n'a pas été observée.
- Rien n'est mesuré sur le cloud : délais de provisionnement, quotas, coût réel, comportement d'ECR, ECS ou Container Apps.
- Les prix AWS de la région et de RDS ne sont pas relevés. Les prix Azure peuvent changer et doivent être recontrôlés au préflight.
- Aucun test de charge.

**Verdict.** Repli local et TLS PostgreSQL : **GO local**, sous réserve de la revue humaine. Parcours cloud : **NON TESTÉ**. Pas de GO tant que le préflight et les arbitrages 1 à 5 ne sont pas faits.
