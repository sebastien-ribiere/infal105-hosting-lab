# TP05 — Azure : ACR privé, Container Apps, PostgreSQL Flexible Server en accès privé

> **Statut : procédure documentée, NON EXÉCUTÉE.** Aucune ressource Azure n'a été créée, aucun compte ni CLI authentifiée n'a été utilisé. Seuls les points marqués **[qualifié localement]** ont été démontrés sur une pile jetable locale (voir [`qualification/lot-d/RAPPORT.md`](../qualification/lot-d/RAPPORT.md)). Tout le reste est **NON QUALIFIÉ** sur Azure. Les coûts sont des **estimations**, jamais des mesures.

Parcours d'un binôme, sur l'**abonnement pédagogique validé** uniquement. Il héberge le **vrai MMO** (artefact du lot A, par digest) avec PostgreSQL **privée**. `GUILDOPS_VOLATILE=1` est **interdit** comme preuve. Si le préflight n'est pas entièrement validé : ne rien créer, faire le [repli local qualifié](../deploy/fallback/README.md).

## 0. Architecture cible

```
Navigateur autorisé ──HTTPS (certificat géré *.azurecontainerapps.io)──► ingress Container Apps
                                     (restrictions d'IP : CIDR école uniquement)
VNet (fourni ou créé dans le RG du binôme)
 ├─ snet-aca  (délégué Microsoft.App/environments) : environnement Container Apps, 1 app, 1 réplique
 │      identité managée ──AcrPull──► ACR privé (artefact @digest)
 │      secret DATABASE_URL (secret Container Apps ou référence Key Vault)
 │      ──5432 TLS──► 
 └─ snet-pg   (délégué Microsoft.DBforPostgreSQL/flexibleServers) : Flexible Server PostgreSQL 17, accès privé
      zone DNS privée <nom>.private.postgres.database.azure.com liée au VNet
Logs : Log Analytics (espace dédié, rétention minimale)
```

## 1. Préflight CA-D1 — à valider AVANT toute création

| # | Point | Preuve attendue |
| --- | --- | --- |
| P1 | Abonnement / tenant pédagogique (pas personnel) | `az account show --query '{sub:id,tenant:tenantId,user:user.name}'` |
| P2 | Fournisseurs et services **autorisés** : `Microsoft.App`, `Microsoft.ContainerRegistry`, `Microsoft.DBforPostgreSQL`, `Microsoft.OperationalInsights`, `Microsoft.Network` (+ `Microsoft.KeyVault` si choisi) | `az provider show -n … --query registrationState` ; Azure Policy du compte |
| P3 | Région validée (par ex. France Central), identique partout | consigne |
| P4 | Quotas : cœurs Container Apps, serveurs Flexible Server dans la région | portail Quotas |
| P5 | **Budget** + alerte, durée maximale, estimation (§ 7) acceptée | Cost Management |
| P6 | **Groupe de ressources dédié** `rg-guildops-<binome>`, propriétaire désigné, tags `infal105=tp05` | consigne |
| P7 | **Droit de supprimer** ce groupe de ressources | rôle Contributeur limité au RG |
| P8 | Droit d'attribuer **AcrPull** sur l'ACR du binôme (rôle « Role Based Access Control Administrator » **limité au RG** ou attribution faite par le formateur) ; aucun Owner d'abonnement | rôle effectif |
| P9 | Adressage VNet sans chevauchement fourni ; tailles de sous-réseaux (environnement à profils de charge : /27 minimum délégué ; Flexible Server : sous-réseau délégué dédié) | plan d'adressage |
| P10 | **Accès navigateur contrôlé confirmé** : ingress externe HTTPS **avec restrictions d'IP** au CIDR de l'école ; **décision D3** sur /metrics (ci-dessous) | décision écrite |
| P11 | Aucune règle « autoriser tout » ; **aucun accès public** au serveur PostgreSQL (accès privé VNet choisi à la création, non modifiable ensuite) | — |
| P12 | Créneau de nettoyage réservé et § 8 lu | — |

**Décision D3 (/metrics) — non tranchée ici.** L'ingress Container Apps publie **toute** l'application : il n'a pas de règle « chemin → 404 » comparable à Caddy ou à une règle d'ALB. Au SHA retenu, `/metrics` serait donc joignable par les IP autorisées, ce qui ne respecte pas CA-D3. Options :

| Option | /metrics public | Coût / effet |
| --- | --- | --- |
| A. Accepter l'écart (IP restreintes), le **consigner comme non conforme** | oui (CIDR école) | aucun ; résultat classé « partiel » sur ce point |
| B. Conteneur **frontal Caddy** dans la même app (sidecar), ingress vers Caddy, `respond /metrics 404`, `reverse_proxy localhost:8080` | non | **nouveau fichier de configuration** côté kit (le Caddyfile du jeu vise `app:8080`, inutilisable tel quel) : à écrire, revoir et qualifier |
| C. Ingress **interne** à l'environnement + accès par VPN/bastion | non | infrastructure supplémentaire **coûteuse** ; interdit sans arbitrage |

```bash
B='guildops-BINOME'; RG="rg-$B"; LOC='francecentral'      # valeurs validées
az account show --query '{sub:id,user:user.name}'           # P1 : vérifier avant de continuer
```

## 2. ACR privé et copie de l'artefact à digest constant

```bash
eval "$(node oci/lock.mjs env --export)"
IDX=$(jq -r .application.revisions.a.index_digest guildops.lock.json)
MAN=$(jq -r .application.revisions.a.manifest_digest_linux_amd64 guildops.lock.json)
ACR="acr${B//-/}"                                           # alphanumérique, unique
az acr create -g "$RG" -n "$ACR" --sku Basic --admin-enabled false --tags infal105=tp05
az acr login -n "$ACR"                                      # jeton Entra, jamais affiché
docker buildx imagetools create --tag "$ACR.azurecr.io/guildops-mmo:infal105-a" "$GUILDOPS_IMAGE_REPO@$IDX"
az acr manifest show-metadata "$ACR.azurecr.io/guildops-mmo@$IDX" --query digest -o tsv   # = IDX
oci/verify-image.sh a --repo "$ACR.azurecr.io/guildops-mmo"
```

Si l'artefact est publié dans un registre approuvé accessible d'Internet, `az acr import --source <registre>/guildops-mmo@$IDX --image guildops-mmo:infal105-a` copie côté serveur. **Comptes administrateur ACR désactivés** : le tirage se fait par identité managée.

## 3. Réseau, DNS privé et PostgreSQL Flexible Server

1. VNet du binôme (ou fourni), sous-réseaux `snet-aca` (délégué `Microsoft.App/environments`) et `snet-pg` (délégué `Microsoft.DBforPostgreSQL/flexibleServers`).
2. **Flexible Server PostgreSQL 17**, Burstable **B1ms**, 32 Go, **accès privé (intégration VNet)** dans `snet-pg`, zone DNS privée `<serveur>.private.postgres.database.azure.com` **liée au VNet**, haute disponibilité **désactivée**, rétention de sauvegarde minimale (7 jours), géo-redondance désactivée. Le paramètre serveur `require_secure_transport` doit valoir **ON** (valeur par défaut, à vérifier).
3. Administrateur généré (`openssl rand -hex 16`), saisi depuis un fichier, jamais en clair dans l'historique.

```bash
az postgres flexible-server show -g "$RG" -n "$B-pg" \
  --query '{etat:state,version:version,acces:network.publicNetworkAccess,fqdn:fullyQualifiedDomainName}'
# Attendu : Ready, 17, Disabled, <serveur>.postgres.database.azure.com (résolu en IP privée dans le VNet)
az postgres flexible-server parameter show -g "$RG" -s "$B-pg" -n require_secure_transport --query value
```

### 3.1 Rôle applicatif et migrations [qualifié localement]

Même constat que pour AWS (voir le tableau du guide AWS § 3.1) : la migration `001_init.sql` rejouée à chaque démarrage **exige le droit `CREATE` sur le schéma `public`**, même tables existantes. L'administrateur Flexible Server n'est pas superutilisateur (`azure_pg_admin`). Créer un **rôle propriétaire de la base** `guildops` (non admin) et l'utiliser dans `DATABASE_URL` ; un rôle DML seul fait **échouer le démarrage**. Création depuis le VNet, par un **job Container Apps ponctuel** utilisant `$POSTGRES_IMAGE` :

```sql
CREATE ROLE guildops LOGIN PASSWORD '<généré openssl rand -hex 16>';
CREATE DATABASE guildops OWNER guildops;
```

## 4. TLS vers Flexible Server : vérification du certificat et du nom [qualifié localement, non qualifié sur Azure]

Comportement **observé** de l'artefact : voir le tableau du guide AWS § 4 (17 cas : `verify-full` accepte la bonne CA et le bon nom, **refuse** mauvaise CA et mauvais nom ; `require` se comporte comme `verify-full` dans cette version ; `uselibpqcompat=true&sslmode=require` n'effectue **aucune** vérification et est proscrit).

Différence avec AWS : selon la [documentation Microsoft](https://learn.microsoft.com/azure/postgresql/flexible-server/concepts-networking-ssl-tls) consultée pour ce guide, les certificats Flexible Server chaînent vers **DigiCert Global Root G2** ou **Microsoft RSA Root Certificate Authority 2017**. Vérifié dans l'artefact : ces deux racines **sont présentes** dans le magasin intégré de Node 22.23.5. Donc, **si** le serveur présente bien cette chaîne :

```
DATABASE_URL=postgres://guildops:<mdp hex>@<serveur>.postgres.database.azure.com:5432/guildops?sslmode=verify-full
```

suffit, **sans fichier ni adaptateur**, et sans modifier l'image. Attention : **DigiCert Global Root CA** (G1, ancienne chaîne) est **absente** du magasin de cette version de Node. Un serveur qui présenterait encore une chaîne G1 serait **refusé** : il faudrait alors fournir la CA par l'adaptateur décrit dans le guide AWS § 4 (décision D2). Le test décisif est simple : l'application démarre (`GuildOps Web prêt — postgresql`) avec `verify-full` sans CA fournie, ou s'arrête sur `UNABLE_TO_GET_ISSUER_CERT_LOCALLY` / `UNABLE_TO_VERIFY_LEAF_SIGNATURE`.

Le nom vérifié est le **FQDN public** `<serveur>.postgres.database.azure.com` (résolu vers l'IP privée via la zone DNS privée). N'utiliser ni l'IP ni le nom `private.postgres…` s'il n'est pas dans le certificat (à vérifier).

## 5. Identité, secret, environnement et application

```bash
az monitor log-analytics workspace create -g "$RG" -n "law-$B" --retention-time 30   # minimum de l'offre
az containerapp env create -g "$RG" -n "cae-$B" -l "$LOC" --infrastructure-subnet-resource-id <snet-aca> \
  --logs-workspace-id <id> --logs-workspace-key <clé lue depuis un fichier, jamais affichée> --enable-workload-profiles
az identity create -g "$RG" -n "id-$B"
az role assignment create --assignee <principalId de id-$B> --role AcrPull --scope <id de l'ACR>   # portée : ce registre seul
```

Application (YAML pour `az containerapp create --yaml`, extrait à adapter) :

```yaml
identity: { type: UserAssigned, userAssignedIdentities: { "<id de id-BINOME>": {} } }
properties:
  environmentId: <id de cae-BINOME>
  workloadProfileName: Consumption
  configuration:
    registries: [{ server: <ACR>.azurecr.io, identity: "<id de id-BINOME>" }]
    secrets: [{ name: database-url, value: "<lu depuis un fichier 600 ; ou keyVaultUrl + identity>" }]
    ingress:
      external: true
      targetPort: 8080
      transport: http
      allowInsecure: false
      ipSecurityRestrictions: [{ name: ecole, action: Allow, ipAddressRange: "<CIDR école>" }]
  template:
    scale: { minReplicas: 1, maxReplicas: 1 }
    containers:
      - name: app
        image: <ACR>.azurecr.io/guildops-mmo@sha256:e24da4e08e937588f0afa8b543d7b43d49532afab4c2baca5dff0c22df3d30ad
        resources: { cpu: 0.25, memory: 0.5Gi }
        env: [{ name: DATABASE_URL, secretRef: database-url }]
        probes:
          - { type: Startup,   httpGet: { path: /readyz,  port: 8080 }, periodSeconds: 3, failureThreshold: 20 }
          - { type: Readiness, httpGet: { path: /readyz,  port: 8080 }, periodSeconds: 5 }
          - { type: Liveness,  httpGet: { path: /healthz, port: 8080 }, periodSeconds: 10 }
```

`minReplicas: 1` évite la mise à l'échelle à zéro pendant le TP (le jeu ne s'en soucie pas, mais la mesure serait faussée). La valeur du secret n'apparaît ni dans `az containerapp show` ni dans les logs ; elle reste dans l'environnement du processus (limite connue). Container Apps ne permet pas de choisir `readOnlyRootFilesystem` ni de retirer les capacités comme Compose : **contrôles de conteneur non équivalents** au repli local (consigner).

## 6. Vérifications CA-D2 / CA-D3 (à exécuter et consigner ; NON EXÉCUTÉES ici)

| # | Contrôle | Méthode | Attendu |
| --- | --- | --- | --- |
| V1 | Image exécutée | `az containerapp revision list … --query '[].properties.template.containers[0].image'` | `…@sha256:da0932d9…` |
| V2 | Mode persistant, schéma créé | `az containerapp logs show … --type console` | `GuildOps Web prêt — postgresql` |
| V3 | TLS effectif | job psql : `pg_stat_ssl` pour `guildops` | `ssl = t` |
| V4 | Refus mauvaise CA (révision de test) | `DATABASE_URL` avec `&sslrootcert=/tmp/x.pem` + adaptateur avec une CA quelconque | révision en échec, `UNABLE_TO_VERIFY_LEAF_SIGNATURE` |
| V5 | Refus mauvais nom (révision de test) | hôte = IP privée du serveur | `ERR_TLS_CERT_ALTNAME_INVALID` |
| V6 | DB non publique | `network.publicNetworkAccess = Disabled` ; résolution DNS depuis le poste : pas d'IP joignable | conforme |
| V7 | HTTPS + parcours navigateur | depuis le CIDR école : créer, accepter, terminer, badge, recharger | badge 1 |
| V7b | Restriction d'IP | depuis une IP hors CIDR (si disponible et autorisé) | 403 |
| V8 | Invariant commun | `invariant.mjs setup/verify --target cloud=https://<fqdn>` | PASS |
| V9 | Recréation de l'app | `az containerapp revision restart` ou nouvelle révision ; nom de réplique différent ; `verify` avec le même état | même joueur, rejeu identique, badge 1 |
| V10 | /metrics public | `curl https://<fqdn>/metrics` | **404 seulement avec D3-B** ; sinon écart consigné |
| V11 | /metrics interne | `az containerapp exec … --command "node -e …fetch('http://localhost:8080/metrics')…"` | `guildops_storage_ready{…} 1` |
| V12 | Pas de secret dans les preuves | grep mot de passe / jeton | aucun |

Aucun test de charge sans autorisation spécifique.

## 7. Coûts — ESTIMATIONS, pas des mesures (CA-D4)

Prix publics **pay-as-you-go**, région **France Central**, en **EUR**, relevés le **30/11/2026** via l'[API Azure Retail Prices](https://prices.azure.com/api/retail/prices) (filtre `armRegionName eq 'francecentral'`) et les pages de tarifs. À recontrôler au préflight.

| Poste | Hypothèse TP (3 h) | Prix relevé | Estimation |
| --- | --- | --- | --- |
| Container Apps (Consommation) 0,25 vCPU / 0,5 Gio | 3 h = 2 700 vCPU·s, 5 400 Gio·s | octrois gratuits mensuels : 180 000 vCPU·s, 360 000 Gio·s, 2 M requêtes ([page](https://azure.microsoft.com/pricing/details/container-apps/)) ; prix unitaire par seconde non lisible (API arrondie à 0,0000) | ≈ 0 € si l'octroi n'est pas déjà consommé par l'abonnement |
| « Environment / Dedicated plan management » | à confirmer : applicable au plan dédié, au point de terminaison privé, à la maintenance planifiée | 0,0898 €/h | 0 à 0,27 € |
| PostgreSQL Flexible B1ms | 3 h | 0,0171 €/h (API) | ≈ 0,05 € |
| Stockage PostgreSQL 32 Go | proratisé | 0,1194 €/Go·mois | ≈ 0,02 € pour 3 h (≈ 3,8 €/mois si oublié) |
| Sauvegarde LRS | au-delà du stockage provisionné | 0,0898 €/Go·mois | ≈ 0 € |
| ACR Basic | 1 jour entamé | 0,1496 €/jour, 10 Go inclus | 0,15 € |
| Log Analytics | < 0,1 Go | 2,4777 €/Go après 5 Go gratuits/mois | ≈ 0 € |
| Key Vault (si choisi) | quelques opérations | 0,0269 €/10 000 opérations | ≈ 0 € |
| Zone DNS privée | 1 zone | **non relevé** ([page](https://azure.microsoft.com/pricing/details/dns/)) | à calculer |

**Le serveur Flexible oublié coûte en continu** (calcul + stockage) ; l'arrêter ne supprime pas la facturation du stockage.

## 8. Nettoyage vérifié

Toutes les ressources sont dans le **groupe de ressources dédié** du binôme :

```bash
az resource list -g "$RG" -o table                       # inventaire AVANT (à conserver)
az group delete -n "$RG" --yes                           # uniquement ce RG
az group exists -n "$RG"                                 # false
az role assignment list --assignee <principalId> -o table   # vide (attributions supprimées avec l'identité)
docker logout "$ACR.azurecr.io"
```

Vérifier dans Cost Management, le lendemain, l'absence de consommation résiduelle. Ne jamais supprimer un VNet, une zone DNS ou un espace Log Analytics **partagés** fournis par le formateur. Échec de suppression : **alerter immédiatement le formateur** (identifiant + erreur).

## 9. Ce qui reste NON QUALIFIÉ

- Tout le parcours Azure : droits réels, quotas, délais (Flexible Server : souvent 5 à 15 min, à mesurer), coût réel.
- Chaîne de certificats effectivement présentée par le serveur au moment du TP (G2/Microsoft 2017 attendues, G1 refusée par l'artefact).
- Facturation exacte de l'environnement à profils de charge avec VNet ; prix à la seconde de la Consommation.
- Décision D3 (/metrics exposé par l'ingress) ; contrôles de conteneur (rootfs, capacités) non équivalents au repli local.
- Séparation des rôles SQL impossible au SHA retenu.

## Documentation officielle

[ACR et identité managée dans Container Apps](https://learn.microsoft.com/azure/container-apps/managed-identity-image-pull) · [Secrets Container Apps](https://learn.microsoft.com/azure/container-apps/manage-secrets) · [Restrictions d'IP d'ingress](https://learn.microsoft.com/azure/container-apps/ip-restrictions) · [Environnement dans un VNet](https://learn.microsoft.com/azure/container-apps/vnet-custom) · [Flexible Server : réseau privé](https://learn.microsoft.com/azure/postgresql/flexible-server/concepts-networking-private) · [Flexible Server : TLS](https://learn.microsoft.com/azure/postgresql/flexible-server/concepts-networking-ssl-tls) · [Calculatrice](https://azure.microsoft.com/pricing/calculator/)
