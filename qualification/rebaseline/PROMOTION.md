# Promotion et retour arrière — baseline `4ea018b`

**Rien de ci-dessous n'a été exécuté.** Chaque étape est une décision formateur.

## Promotion (ordre)
1. **Publier sans reconstruire** (digests inchangés), depuis le registre candidat (`127.0.0.1:5105`, données `work/registre-cand`) :
   ```bash
   LAB=127.0.0.1:5105/infal105/guildops-mmo-candidat
   for r in a b; do
     idx=$(jq -r ".application.revisions.$r.index_digest" guildops.lock.json)
     docker buildx imagetools create --tag ghcr.io/sebastien-ribiere/guildops-mmo:infal105-rb-$r "$LAB@$idx"
   done
   ```
   Tags **distincts** (`infal105-rb-a/b`) : ne pas déplacer `infal105-a/b` (ancienne baseline). Compte avec `write:packages`, `DOCKER_CONFIG` isolé. Vérifier `oci/verify-image.sh a|b --repo ghcr.io/sebastien-ribiere/guildops-mmo` = PASS, puis tirage anonyme depuis un moteur isolé.
2. Dans `guildops.lock.json` : `approved_registry` ← valeur de `pending_approved_registry`, retirer `pending_approved_registry`, `oci_status` ← `qualified_distributed_by_digest`, `lab_registry_repository` ← `127.0.0.1:5105/infal105/guildops-mmo` si la convention précédente est conservée, `tag` ← nouveau tag (ex. `tp-socle-qualifie-2026-12-xx`).
3. Rejouer **lot C** (`deploy/kind/recette.sh`) et **lot E** (`qualification/lot-e/recette-etudiant.sh`) ; compléter `RAPPORT.md`.
4. Poser le tag Git sur le SHA du jeu et sur le commit du kit ; fusionner la PR #15.
5. Régénérer les exports des supports **après** fusion.

## Retour arrière
- **Avant fusion** : ne rien faire (`main` est inchangée) ; fermer la PR.
- **Après fusion, avant que des étudiants aient des données** : `git revert` du merge ; `guildops.lock.json` conserve `previous_baseline` (tag `tp-socle-qualifie-2026-11-28`, SHA `5366851…`, digests a/b `4e6b40de…`/`e48d2a42…`, GHCR inchangé). Les images précédentes n'ont pas été touchées.
- **Piles étudiantes déjà migrées** : le code ancien **tolère** le schéma migré (vérifié) mais **ignore** `quest_progress` ; il n'existe **pas de migration inverse**. Le vrai retour est la **restauration de la sauvegarde pré-migration** (vérifiée : empreintes identiques). Conseiller `pg_dump` avant tout changement de baseline sur une pile qui contient des données à conserver.
- Un `images.env` ancien est refusé par le préflight (péremption) : le régénérer.
