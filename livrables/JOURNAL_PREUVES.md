# Journal de preuves — INFAL105

Équipe : … | Dates des séances : … | Version du kit : …

## 1. Environnements (une fiche par topologie/version réellement utilisée)

| ID | TP / topologie | SHA source | Digest OCI ou ID local (préciser lequel) | OS, versions outils, ressources | Projet/contexte/namespace, port | Limites |
| --- | --- | --- | --- | --- | --- | --- |
| ENV-01 | | | | | | |

Ne pas inscrire de secrets. Si une version change, créer un nouvel identifiant ENV. Un tag seul n'est pas un digest ; une image locale reconstruite ne garantit pas les mêmes octets. Indiquer « inconnu » si l'information manque.

## 2. Index cumulatif des expériences et observations

Une ligne par observation utile (pas une ligne par commande). Une même preuve peut servir à plusieurs exigences ou rubriques. Référencer les fichiers expurgés, les commandes reproductibles ou les sources datées.

| ID | Date/heure + fuseau | TP / ENV | Exigence E-xx | Hypothèse / attendu | Action ou source | Résultat et unité | Statut | Annexes / référence | Limite et conséquence |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| P-01 | | | | | | | | | |
| P-02 | | | | | | | | | |

Statuts : **observé conforme**, **observé non conforme**, **non exécuté**, **bloqué**, **documentaire**, **jeu d'exemple**. « Documentaire » désigne une information issue d'une configuration ou source non testée ; « jeu d'exemple » une mesure fournie mais non produite par l'équipe. Toujours préciser le résultat attendu avant de déclarer conforme. Un test conforme sur le laboratoire n'établit pas une garantie de production.

## 3. Fiche de mesure (à compléter uniquement pour une expérience qui nécessite des mesures)

- Preuve : P-… ; environnement ENV-… ; exigence E-…
- Hypothèse, topologie, scénario et charge : …
- Fenêtre, fréquence, timeout, nombre de répétitions : …
- Variable modifiée ; variables conservées : …
- Source des mesures (CSV sonde, charge, logs, etc.) : …

| Mesure | Avant / nominal | Pendant changement | Après reprise | Unité / méthode |
| --- | --- | --- | --- | --- |
| | | | | |

Pour un SLI de requêtes : numérateur, dénominateur, erreurs réseau et période. Pour un SLI temporel : définir la disponibilité et la méthode d'échantillonnage, puis indiquer l'incertitude. Ne pas mélanger les deux. Une sonde qui recrée son jeton ne prouve pas la continuité d'une session.

## 4. Bilan de fin de journée

| Jour | Preuves clés P-xx | Limites / inconnues critiques | Action suivante ou preuve à obtenir |
| --- | --- | --- | --- |
| J1 | | | |
| J2 | | | |
| J3 | | | |

## 5. Contrôle avant remise

- [ ] Les preuves ont une date, un environnement et une exigence associée.
- [ ] Les hypothèses, simulations, sources documentaires et tests exécutés sont distingués.
- [ ] Les annexes nécessaires sont lisibles, sans secrets ni données réelles.
- [ ] Les échecs et limites sont conservés.
- [ ] Les preuves de nettoyage et de retour arrière sont référencées lorsqu'applicables.
- [ ] Chaque conclusion majeure renvoie à une preuve ou à une hypothèse clairement identifiée.
