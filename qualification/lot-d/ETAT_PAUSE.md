# Lot D (issue #8) — état à la mise en pause du 30/11/2026

**Pause demandée par le formateur.** Le travail s'est arrêté à un point sûr, après la fin des deux recettes et leur auto-nettoyage. Le rapport final `RAPPORT.md` **n'est pas rédigé**. Les preuves brutes sont commitées dans `logs/`.

| Élément | Valeur |
| --- | --- |
| SHA source (jeu) | `5366851565468f589b68f44b72eea4050ace2d04` (checkout détaché, non modifié) |
| SHA infra des exécutions finales | `627894e4e24cedfbdc9d0425a8fdb588cc048178` (le seul écart d'arbre signalé par les journaux est le dossier de sortie `logs/`, non suivi) |
| Artefact app | révision a, `…/guildops-mmo@sha256:da0932d9902936771451af84003aadc1a595473fb4e13e64eaab2810f8e64978` |
| Bases | postgres `sha256:1eff563f…50d7`, caddy `sha256:4c6e91c6…530d` (index du verrou) |
| Environnement | Docker 29.9.3, Node 22.22.1 (hôte), Node 22.23.5 / pg 8.16.3 / pg-connection-string 2.14.1 (image) |

## Exécuté (local, pile jetable)

### CA-D2 — TLS PostgreSQL avec le client réel de l'artefact : `tls-pg.sh` → `logs/tls-pg/`
21 cas, 0 écart (20 PASS + 1 OBSERVE). Le verdict est celui de l'application, qui démarre ou s'arrête ; pg_stat_ssl confirme TLSv1.3.

| Cas | Résultat |
| --- | --- |
| `verify-full` + `sslrootcert` bonne CA, bon nom | accepté |
| mauvaise CA | **refusé** (`UNABLE_TO_VERIFY_LEAF_SIGNATURE`) |
| mauvais nom d'hôte | **refusé** (`ERR_TLS_CERT_ALTNAME_INVALID`) |
| `verify-full` sans CA (CA non publique) | refusé |
| `sslmode=require` | **vérifie comme verify-full** dans cette version (avertissement de dépréciation) : refusé sans CA, refusé sur mauvais nom, accepté avec la bonne CA |
| `uselibpqcompat=true&sslmode=require` | **accepté sans vérification** (à proscrire) |
| `NODE_EXTRA_CA_CERTS` (bonne / mauvaise / mauvais nom) | accepté / refusé / refusé |
| `PGSSLMODE=verify-full` + `NODE_EXTRA_CA_CERTS`, URL sans sslmode | accepté |
| sans sslmode, `sslmode=disable` | refusés par le serveur (`hostssl` seul, 28000) |
| CA passée par variable puis écrite dans /tmp par un adaptateur de lancement (image inchangée, rootfs RO) : bonne / mauvaise / mauvais nom | accepté / refusé / refusé |
| Magasin de Node de l'image | DigiCert Global Root G2 et Microsoft RSA Root CA 2017 **présentes** ; **DigiCert Global Root CA (G1) absente** ; aucune CA « Amazon RDS » |
| Permissions de migration (rôles non superutilisateurs) | rôle sans CREATE : refus ; propriétaire de la base : OK (premier démarrage et redémarrage) ; **rôle DML seul avec tables existantes : refus** (`permission denied for schema public`) |

### CA-D5 — repli Caddy : `deploy/fallback/recette.sh` → `logs/fallback/`
**12/12 PASS**, projet `-p infal105-d-hebergeur`, 127.0.0.1:18130, `deploy/hebergeur-local` du jeu inchangé + `oci/hebergeur.pinned.yaml`. Contrôles : 3 images par digest ; seul le frontal est publié, sur le loopback ; HTTP→400 ; TLS sans CA→curl 60 ; avec CA→200 ; nom hors certificat refusé ; en-têtes ; /metrics public 404 et interne OK ; base injoignable depuis `front` et sans sortie ; contrôles de conteneur app/proxy et quotas ; navigateur 3D et 2D via le frontal ; invariant par le frontal HTTPS **et** par l'adresse interne de l'app, avant et après recréation de l'app (nouvel ID de conteneur, même joueur, rejeu identique, badge 1) ; journaux en mode postgresql, sans mot de passe ni jeton ; destruction vérifiée ; volumes des autres piles intacts.
Échec d'outillage conservé dans `logs/fallback-essai1-echec-outillage/` : l'assertion attendait `NET_BIND_SERVICE` alors que Docker rapporte `CAP_NET_BIND_SERVICE`. Corrigé avant le commit d'outillage.

## Documenté, NON exécuté (aucune ressource cloud, aucun compte)
- `cloud/AWS_ECR_FARGATE.md`, `cloud/AZURE_ACR_CONTAINER_APPS.md` : statut en tête, préflight CA-D1, copie à digest constant, base privée, TLS, rôle SQL, secret, vérifications V1-V13, coûts estimés, nettoyage, parties non qualifiées.
- `cloud/DEPLIEMENT_GUIDE.md`, `cloud/COMPARATIF_OFFRES.csv` (mis à jour).
- Coûts : Azure, relevés via l'API Retail Prices (France Central, EUR, 30/11/2026). AWS, **exemples us-east de pages publiques** seulement : les prix RDS et ceux de la région n'ont pas été relevés et restent à refaire dans le calculateur.

## Divergences et décisions à remonter
1. **D1 AWS** : HTTPS dans le navigateur. Soit ALB + ACM, qui demande un domaine et un coût, soit un tunnel SSM, à classer comme partiel.
2. **D2 AWS** : la CA RDS ne figure pas dans le magasin de Node. Il faut l'adaptateur de lancement (qualifié localement), car une image dérivée changerait le digest. Taille du bundle régional à vérifier.
3. **D3 Azure** : l'ingress Container Apps expose `/metrics`. Il n'y a pas de 404 par chemin sans frontal supplémentaire.
4. **Rôle SQL** : au SHA retenu, chaque démarrage exige le droit CREATE sur `public`. La séparation migration/exécution est impossible sans PR applicative.
5. **Azure** : si un serveur présente encore la chaîne DigiCert G1, l'artefact le refuse (racine absente de Node 22.23.5).
6. Le repli ne chiffre pas app→DB (compose du jeu) ; `db` reste inscriptible avec les capacités par défaut.

## Prochaines étapes à la reprise
1. Rédiger `qualification/lot-d/RAPPORT.md` (tableau par contrôle : SHA, digests, commande, attendu, observé, statut, journal, limite ; sections « Exécuté » et « Documenté non exécuté »), à partir de `logs/` et de ce fichier.
2. Optionnel : relancer les deux recettes depuis le commit final, si le formateur veut un SHA infra identique à celui du rapport.
3. Faire trancher D1 à D3 par le formateur ; compléter les prix AWS de la région validée.
4. Pas de PR tant que la reprise n'est pas décidée.

## Nettoyage constaté à la pause
Aucun conteneur, volume ni réseau préfixé `infal105-d` ; projet `infal105-d-hebergeur` absent. Dossiers `qualification/lot-d/work/` (CA, clés, .env, état de l'invariant) supprimés. Aucune clé privée ni aucun certificat dans l'arbre. `infal105-registry` et `infal105-builder` ne sont pas touchés.
