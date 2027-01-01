# ForgeProfit

Addon **World of Warcraft Forever** qui calcule la rentabilité de tes métiers. Pour chaque recette que ton personnage connaît, il compare le coût des composants (Hôtel des ventes, marchand ou fabrication maison) au prix de revente à l'HV, taxe déduite, et te donne le **bénéfice**.

Métiers pris en charge : Forge, Couture, Travail du cuir, Alchimie, Ingénierie… et Enchantement, vendu comme un service.

## Fonctionnalités

- **Mémorisation automatique des recettes** : il suffit d'ouvrir la fenêtre de chaque métier. L'addon lit l'ancienne et la nouvelle fenêtre de métier de Forever.
- **Bouton « Sync métiers »** : il relit d'un coup les plans de tous les métiers de fabrication du personnage (Forge, Couture, Cuir, Alchimie, Enchantement, Ingénierie, Cuisine, Secourisme, Fonte). Les plans oubliés et les métiers abandonnés sont effacés. Si le jeu refuse qu'un addon ouvre les métiers, la synchro devient guidée : le chat indique quel métier ouvrir, et la lecture reste automatique.
- **Scan complet de l'HV** en un clic. Il lit aussi les scans lancés par Auctioneer ou OneForAll.
- **Prix mis à jour pendant tes recherches**, sans scan : quand tu cherches à l'HV (« Métal & pierre », « Tissu »…) ou cliques sur un objet, les prix affichés sont enregistrés aussitôt.
  - Un clic sur un objet lit toutes ses ventes : prix et quantités exacts.
  - Pour lire directement les prix de la liste, l'addon se calibre au premier clic sur un objet vendu par lots.
  - Les bulles d'info des composants indiquent la date de chaque prix et sa provenance (scan ou recherche).
- **Coût réaliste des composants** :
  - les ventes HV sont prises de la moins chère à la plus chère pour la quantité demandée ;
  - le prix d'un marchand est utilisé quand il est moins cher : appris en ouvrant le marchand, saisi à la main, ou tiré de la base d'**Informant** s'il est installé ;
  - **fabriquer ou acheter** : si un composant revient moins cher à fabriquer avec une de tes recettes (rouleaux d'étoffe, cuir traité…), c'est ce coût qui est retenu.
- **Revente** au prix le plus bas des concurrents moins 1 pc, moins la **taxe HV** (5 % à l'HV de faction, 15 % à l'HV neutre, réglables). Le nombre de ventes concurrentes est affiché.
- **Trois HV distincts** : chaque royaume a l'HV de l'Alliance, celui de la Horde et l'HV **neutre** des gobelins (Baie-du-Butin, Gadgetzan, Long-guet). Les prix sont enregistrés séparément selon l'HV où tu scannes.
- **Meilleur endroit automatiquement** (réglage par défaut) :
  - chaque composant est acheté là où il est le moins cher (ventes des 2 HV, marchand ou fabrication) ;
  - pour chaque recette, l'addon choisit l'HV de revente qui rapporte le plus **après taxe**, en comparant 5 % et 15 % ;
  - la colonne **« Vendre à »** l'indique, et le détail compare le net des deux HV.

  Tu peux aussi imposer un HV précis avec les boutons **Achat** et **Vente**.
- **Bandeau « Meilleur craft »** en tête de liste : la recette la plus rentable, avec où acheter et où vendre. Un clic ouvre son détail.
- **Recherche d'un plan** : le champ « Rechercher un plan… » filtre par nom de plan ou d'objet fabriqué, dans tous les métiers et sans tenir compte des accents. Si un seul plan correspond, son détail s'affiche directement.
- **Tableau trié** par bénéfice, coût, marge… pour un métier ou pour **tous les métiers**, avec un filtre « rentables seulement ».
- **Détail d'une recette** :
  - quantité à fabriquer ;
  - composants déjà en sac et en banque ;
  - ce qu'il reste à acheter ;
  - **liste de courses** lot par lot dans la bulle d'info.
  
  Un clic sur un composant ou sur le nom du produit (ex. « Sac noir en soie ») lance sa recherche à l'HV **et lit aussitôt toutes ses ventes** : son prix minimum est mis à jour, et le chat le confirme.
- **Prix fixé** : ton tarif pour un enchantement, ou un prix de revente pour un objet absent de l'HV.

> Les achats restent manuels. Blizzard interdit aux addons d'acheter automatiquement, donc ForgeProfit prépare la recherche et c'est toi qui cliques sur « Acheter ».

## Installation

1. Copie le dossier `ForgeProfit/` dans `World of Warcraft\_forever_\Interface\AddOns\`.
2. Relance le jeu ou tape `/reload`, puis vérifie que ForgeProfit est coché dans la liste des addons.

Depuis WSL, le script `deploy.sh` fait la copie. Le chemin du jeu est à adapter dans le script.

## Utilisation

1. Tape `/fp` et clique sur **Sync métiers**, ou ouvre la fenêtre de chacun de tes métiers une fois : le chat confirme les recettes mémorisées.
2. À l'Hôtel des ventes, clique sur **ForgeProfit** à droite de la fenêtre de l'HV, ou tape `/fp` puis **Scanner l'HV**. Blizzard autorise un scan complet toutes les 15 minutes, pour tous les addons ensemble. Pour comparer, scanne aussi un HV neutre (Baie-du-Butin, Gadgetzan ou Long-guet).
3. Par défaut, l'addon choisit seul les meilleurs HV d'achat et de vente. Les boutons **Achat** et **Vente** de la fenêtre `/fp` permettent d'imposer un HV.
4. Tape `/fp` pour voir le classement. Clic gauche sur une recette pour le détail, clic droit pour la chercher à l'HV.

### Commandes

| Commande | Effet |
|---|---|
| `/fp` | ouvre / ferme la fenêtre |
| `/fp scan` | scan complet de l'HV (HV ouvert) |
| `/fp taxe 5` | taxe de l'HV de faction en % (défaut 5) |
| `/fp taxe neutre 15` | taxe des HV neutres en % (défaut 15) |
| `/fp prix [objet] 25s` | prix marchand d'un composant (`aucun` pour l'effacer) |
| `/fp sync` | relit les plans de tous les métiers du personnage (même effet que le bouton **Sync métiers**) |
| `/fp oublier [métier]` | efface les recettes mémorisées d'un métier |
| `/fp direct on` / `off` | active / désactive la mise à jour des prix pendant les recherches |
| `/fp direct test` | diagnostic de la lecture en direct (HV ouvert, après une recherche) |

Les montants s'écrivent `1g20s5c`, `1po 20pa`, `35s` ou `2.5` (= 2 po 50).

## Limites connues

- Le dépôt de mise en vente n'est pas compté : il est rendu si l'objet se vend.
- Les prix sont ceux du dernier scan. Pense à rescanner avant une grosse session.
- Les objets à suffixe aléatoire (« … de l'Aigle ») partagent un seul prix par objet.

## Développement

```
ForgeProfit/    l'addon (Core, Recipes, Prices, UI)
tests/          vérification hors jeu (Node.js)
deploy.sh       copie vers le dossier AddOns du jeu
```

```bash
cd tests && npm install
npm run check   # syntaxe Lua 5.1
npm test        # tests des calculs avec une API WoW simulée
```

Client ciblé : WoW Forever, interface `16001`. L'HV utilise l'API retail `C_AuctionHouse` ; les métiers utilisent `GetTradeSkill*`, `GetCraft*` et `C_TradeSkillUI`. Voir `CLAUDE.md` pour l'architecture.
