# TP05 — Azure : ACR et Container Apps

Parcours Bash (Linux/WSL2), compte pédagogique CESI uniquement. Une application conteneurisée, une réplique, ingress interne, pas de PostgreSQL cloud dans le parcours minimal. Les commandes créent des ressources potentiellement facturables : ne les lancer qu'après validation, bloc par bloc. Si un droit manque, passer à la variante locale sans contourner les restrictions.

## A. Préflight (35 min communes)

```bash
az version
docker version
az login
az account show --query '{subscription:id,name:name,tenant:tenantId}' -o table
```

Confirmer avec le formateur l'abonnement, le tenant, la région et les quotas ; droits Microsoft.App, Microsoft.ContainerRegistry, Microsoft.ManagedIdentity et création/affectation d'identité ; autorisation de créer et supprimer un groupe dédié. Vérifier les modes d'autorisation du registre, droits de push et de pull. Le chemin proposé utilise un registre RBAC classique (AcrPull) ; pour un registre ABAC, faire valider les rôles de dépôt adaptés. Ne pas activer un compte admin ACR pour contourner le refus. Vérifier que l'environnement Container Apps et ses éventuelles ressources de logs sont autorisés et chiffrés dans l'estimation.

```bash
SUB='ABONNEMENT_VALIDE'
REGION='REGION_VALIDEE'
RG='guildops-BINOME-UNIQUE'
ACR='guildopsnomunique'
ENV_NAME='guildops-env'
APP='guildops-api'
IDENTITY='guildops-pull'
TAG='tp05-v1'
az account set --subscription "$SUB"
az account show -o table
az extension add --name containerapp --upgrade
az group exists --name "$RG"
az acr check-name --name "$ACR" --query nameAvailable -o tsv
```

Le nom ACR doit être globalement unique, alphanumérique et en minuscules. Ne continuer que si le groupe n'existe pas et si le nom du registre est disponible. Ne jamais réutiliser un groupe partagé. Le formateur valide aussi les éventuelles inscriptions de resource providers : ne pas les modifier sans accord.

## B. Créer le registre et publier (J2)

```bash
az group create --name "$RG" --location "$REGION"
az acr create --resource-group "$RG" --name "$ACR" --sku Basic --admin-enabled false
SERVER=$(az acr show -n "$ACR" -g "$RG" --query loginServer -o tsv)
az acr login --name "$ACR"
docker build --platform linux/amd64 -t guildops-hosting-lab:local .
docker tag guildops-hosting-lab:local "$SERVER/guildops-api:$TAG"
docker push "$SERVER/guildops-api:$TAG"
DIGEST=$(az acr repository show -n "$ACR" --image "guildops-api:$TAG" --query digest -o tsv)
printf '%s/guildops-api@%s\n' "$SERVER" "$DIGEST"
```

Relever tag et digest. Un tag est une référence nommée ; utiliser le digest pour identifier exactement l'image déployée. Si push refusé, vérifier identité, rôle de publication et abonnement.

## C. Identité et Container Apps (J2/J3)

Créer une identité dédiée au pull. Le registre doit accepter les jetons d'audience ARM pour le pull par identité managée (vérifier avec le formateur). Le rôle de pull est limité au registre du TP ; si la création de l'affectation de rôle échoue, demander au formateur ou passer au local.

```bash
az identity create -g "$RG" -n "$IDENTITY"
IDENTITY_ID=$(az identity show -g "$RG" -n "$IDENTITY" --query id -o tsv)
PRINCIPAL=$(az identity show -g "$RG" -n "$IDENTITY" --query principalId -o tsv)
ACR_ID=$(az acr show -g "$RG" -n "$ACR" --query id -o tsv)
az role assignment create --assignee-object-id "$PRINCIPAL" --assignee-principal-type ServicePrincipal --role AcrPull --scope "$ACR_ID"
```

Créer l'environnement dédié, puis l'application. La création peut prendre plusieurs minutes ; conserver le temps nécessaire au nettoyage. Une réplique minimum et maximum est imposée pour l'observation. Choisir la configuration Consumption si autorisée ; aucune capacité dédiée payante supplémentaire.

```bash
az containerapp env create -g "$RG" -n "$ENV_NAME" -l "$REGION"
az containerapp create -g "$RG" -n "$APP" --environment "$ENV_NAME" \
  --user-assigned "$IDENTITY_ID" --registry-identity "$IDENTITY_ID" \
  --registry-server "$SERVER" --image "$SERVER/guildops-api@$DIGEST" \
  --ingress internal --target-port 8080 --cpu 0.25 --memory 0.5Gi \
  --min-replicas 1 --max-replicas 1 --env-vars LAB_RELEASE=tp05-v1
az containerapp show -g "$RG" -n "$APP" --query '{state:properties.provisioningState,ingress:properties.configuration.ingress.external,fqdn:properties.configuration.ingress.fqdn,image:properties.template.containers[0].image}' -o json
az containerapp revision list -g "$RG" -n "$APP" -o table
az containerapp logs show -g "$RG" -n "$APP" --tail 30
```

Attendu : application provisionnée, révision en fonctionnement, image au digest attendu et ingress.external=false. Aucun endpoint public n'est requis. Depuis la console du conteneur (le droit exec doit être autorisé) :

```bash
az containerapp exec -g "$RG" -n "$APP" --command /bin/sh
```

Dans le shell du conteneur :

```bash
python -c 'import urllib.request; r=urllib.request.urlopen("http://127.0.0.1:8080/healthz",timeout=10); print(r.status,r.read().decode())'
python -c 'import urllib.request; urllib.request.urlopen("http://127.0.0.1:8080/readyz",timeout=10)'
exit
```

Attendu : 200 et version tp05-v1, puis HTTPError 503 sans DB. Ces requêtes prouvent le fonctionnement du processus dans le conteneur, **pas** le routage de l'ingress. Si un client dans le même environnement est fourni par le formateur, tester aussi le FQDN interne en HTTPS depuis ce client ; sinon marquer le routage non testé. Ne pas passer l'ingress en external pour contourner l'absence de client.

| Symptôme | Vérification |
| --- | --- |
| AuthorizationFailed | Abonnement, droits de création/affectation ; ne pas activer l'admin ACR. |
| Image pull / UNAUTHORIZED | Digest, architecture, rôle de pull, propagation du rôle, identité et jetons ARM. |
| Révision non prête | Logs système (option --type system), port cible 8080, CPU/mémoire. |
| FQDN interne inaccessible depuis le PC | Normal hors environnement ; utiliser la console ou un client interne autorisé. |
| readyz 503 | Attendu sans DB. |

Une DB PostgreSQL Flexible Server privée avec connexion chiffrée vérifiée, secrets gérés et droits SQL minimaux est une extension hors du parcours minimal. Ne pas créer de DB publique ni prétendre avoir testé les écritures cloud si elle est absente.

## D. Nettoyage (25 dernières minutes réservées)

Inventorier le groupe et les éventuelles dépendances hors groupe (workspace de logs, groupe géré, etc.). Vérifier de nouveau l'abonnement et la propriété du groupe avant suppression.

```bash
az account show --query id -o tsv
az resource list -g "$RG" -o table
# Uniquement si ce groupe a été créé par votre binôme et ne contient rien de partagé :
az group delete --name "$RG" --yes
az group exists --name "$RG"
docker logout "$SERVER"
```

Attendu : false pour l'existence du groupe. Vérifier aussi les dépendances hors groupe et la disparition des ressources facturables, sans supprimer une ressource partagée. Toute erreur de suppression doit être remontée immédiatement au formateur. L'arrêt d'une application n'est pas la suppression du registre, de l'environnement ou des logs.

Livrable : inventaire avant/après, image et digest, identité de pull, résultat HTTP et portée de ce résultat, estimation de coût datée, restrictions de compte et conséquences sur la stratégie GuildOps.

## Documentation officielle

- [Identité managée pour le pull ACR](https://learn.microsoft.com/fr-fr/azure/container-apps/managed-identity-image-pull)
- [Configuration de l'ingress](https://learn.microsoft.com/fr-fr/azure/container-apps/ingress-how-to)
- [Console du conteneur](https://learn.microsoft.com/fr-fr/azure/container-apps/container-console)
- [Azure CLI Container Apps](https://learn.microsoft.com/en-us/cli/azure/containerapp)
- [Calculateur Azure](https://azure.microsoft.com/pricing/calculator/)
