# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Projet

Addons pour **World of Warcraft Forever** (produit Battle.net `wowf`, client 1.60.x). Le contenu est Vanilla, mais il tourne sur un client moderne. L'utilisateur est francophone et joue en client frFR : réponses, commentaires et textes d'interface sont en **français**.

Pour l'instant, un seul addon : **ForgeProfit**. Il calcule la rentabilité des métiers (coût des composants à l'HV ou chez un marchand, comparé au prix de revente moins la taxe) pour toutes les recettes connues du personnage.

## Commandes

```bash
./deploy.sh                      # copie ForgeProfit/*.toc + *.lua dans le dossier AddOns du jeu, puis /reload en jeu
cd tests && npm install          # une fois (luaparse + fengari)
cd tests && npm run check        # vérification syntaxique Lua 5.1 de tous les fichiers de l'addon
cd tests && npm test             # tests de calcul (Prices.lua) avec une API WoW simulée
```

`tests/test.lua` charge `Core.lua`, `Prices.lua` et `Live.lua` dans un faux environnement WoW (`CreateFrame`, `GetItemInfo`, `wipe`, `C_AuctionHouse`…), puis vérifie les montants exacts en cuivre avec `assert`. Le faux `CreateFrame` garde les scripts `OnEvent` : `fire("EVENEMENT", ...)` simule un événement du jeu. Il n'y a pas d'exécution test par test : ajoute tes cas à la fin du fichier. `UI.lua` et `Recipes.lua` ne sont pas testables hors du jeu. Seul l'utilisateur peut les valider en jeu ; les erreurs arrivent via Swatter/BugSack, qu'il colle dans la conversation.

Dossier du jeu : `/mnt/d/Battle.net/World of Warcraft/_forever_/` (WSL). On peut lire les addons installés dans `Interface/AddOns/`. Les SavedVariables sont dans `WTF/Account/*/SavedVariables/ForgeProfit.lua`, à lire pour déboguer les données réellement enregistrées.

## Particularités de l'API Forever (vérifiées, ne pas supposer Classic Era)

- TOC : `## Interface: 16001`.
- **HV = API retail `C_AuctionHouse`**. Le scan complet `ReplicateItems()` puis `REPLICATE_ITEM_LIST_UPDATE` est limité à une fois toutes les 15 min **pour tous les addons ensemble**. Fenêtre : `AuctionHouseFrame`. `QueryAuctionItems` n'est pas utilisable.
- **Métiers** : l'ancienne API `GetNumTradeSkills`/`GetTradeSkill*` (`TradeSkillFrame`) cohabite avec la nouvelle `C_TradeSkillUI` (`ProfessionsFrame`, utilisée par l'Enchantement). Il peut aussi y avoir l'ancienne API `GetCraft*` (`CraftFrame`).
- Certains événements Classic **n'existent pas** : par exemple `TRADE_SKILL_UPDATE` provoque une erreur au `RegisterEvent`. Enregistre donc toujours les événements via `FP.On`, qui les entoure de `pcall`.
- Marchand : `C_MerchantFrame.GetItemInfo(i)` renvoie une table.
- Pour savoir quelle API existe, la meilleure source est le code des addons natifs Forever installés : **OneForAll** (`AHScan.lua`, `UI/ProfessionRecipes.lua`, `UI/AHTab.lua`) et le portage Forever d'**Auctioneer** (`Auc-Advanced/CoreScan.lua`). Lis-les avant d'utiliser une API dont tu n'es pas sûr.

## Architecture de ForgeProfit

Les cinq fichiers partagent la table d'addon `FP` (le `...` du chunk, aussi exposée en global `ForgeProfit`). L'ordre de chargement du `.toc` compte.

- **Core.lua** : `FP.On(event, fn)`, un bus d'événements unique dont chaque gestionnaire est sous `pcall`. On y trouve aussi les utilitaires (`FP.Money` pour l'affichage en cuivre avec icônes, `FP.ParseMoney`, `FP.ItemInfo`, `FP.ItemCount` pour sacs + banque), l'initialisation de `ForgeProfitDB` sur `ADDON_LOADED` et les commandes `/fp`.
- **Recipes.lua** : lit la fenêtre de métier ouverte. La nouvelle API passe d'abord, puis l'ancienne, puis `Craft`. Les recettes vont dans `FP.db.recipes[perso-royaume][métier][nom]` = `{ item, made, r = {{itemID, qté, nom}...}, enchant? }`. Une recette sans objet produit est un **enchantement**, vendu comme un service. Les lectures sont regroupées et limitées, car les événements de métier arrivent à chaque objet fabriqué. La **synchro forcée** (`R.SyncStart`, bouton « Sync métiers », `/fp sync`) liste les métiers de fabrication avec `GetProfessions`/`GetProfessionInfo` (ligne de compétence → sort, dans `CRAFT_LINES`), puis ouvre chacun avec `C_TradeSkillUI.OpenTradeSkill`, relit sa liste, qui **remplace** l'ancienne, et referme la fenêtre. Si la fenêtre ne s'ouvre pas en 4 s, la synchro passe en mode guidé : le joueur ouvre lui-même les métiers. On n'utilise pas de bouton sécurisé, car il bloquerait `/fp` et Échap en combat. À la fin d'une synchro complète, les métiers absents du personnage sont effacés.
- **Prices.lua** :
  - Le scan HV est lu par lots de 1000 ventes par image. Les scans lancés par Auctioneer ou OneForAll sont relus aussi.
  - Il y a **trois HV par royaume** : Alliance, Horde et l'HV neutre des gobelins, partagé par les deux factions. Un HV neutre est reconnu par la zone : UiMapID 1434, 1446 et 1452, dans `FP.IsNeutralZone`. Dans le code, `side` vaut `"home"` (la faction du personnage) ou `"neutral"`, avec `FP.AHKey(side)` et `FP.AHCut(side)` (5 % / 15 %). Les réglages `buyAH` et `sellAH` valent `home`, `neutral` ou `best` (par défaut) :
    - à l'achat, `best` fusionne les ventes des deux HV, et chaque composant mémorise son `where` ;
    - à la vente, `best` calcule une offre par HV (`o.quotes`) et garde, recette par recette, celle au net le plus élevé (`o.sellAH`).
  - Il stocke `FP.db.prices[royaume-Alliance|Horde|Neutral]` = `{ min, num, list }`, où `list` contient les ventes les moins chères au format plat `{prix/u, qté, ...}`, uniquement pour les objets utilisés par une recette.
  - `P.Evaluate(recette, qté)` est le point central du calcul. Le coût d'un composant est le moins cher de trois sources :
    - les ventes HV, parcourues de la moins chère à la plus chère ;
    - le marchand : prix appris en ouvrant un marchand, ou saisi avec `/fp prix`, sinon la base de l'addon **Informant** (`Informant.getItemVendorInfo`) ;
    - la **fabrication** avec une autre recette du personnage, calculée récursivement par `craftUnit`, sur 3 niveaux au maximum, avec une protection contre les cycles.
  - Côté vente : `FP.db.manualSell[nom]` (« Prix fixé ») est prioritaire sur le prix HV. La taxe HV ne s'applique pas aux enchantements.
  - `P.Invalidate()` doit être appelé quand les recettes changent : il vide le cache des producteurs et celui d'Informant.
- **Live.lua** : met les prix à jour pendant que le joueur consulte l'HV, sans scan complet.
  - Liste de résultats d'une recherche : `GetBrowseResults` ne donne qu'un `minPrice` par objet. Pour un objet empilable, on ne sait pas si c'est un prix unitaire ou celui d'un lot : la règle est apprise par calibrage au premier clic, puis gardée dans `FP.db.browseMode` (`unit` / `lot`).
  - Ventes détaillées d'un objet (`ITEM_SEARCH_RESULTS_*`) :
    - objet empilable : `buyoutAmount` est le prix **du lot entier**, `quantity` sa taille ;
    - objet **non empilable** (pile max 1, ex. un sac) : Forever regroupe les ventes identiques sur une ligne, donc `buyoutAmount` est le prix **d'un exemplaire** et `quantity` le nombre de ventes. C'est vérifié en jeu : « 71 pa 45 × 38 » n'est pas un lot à 1 pa 89 l'unité.
  - Les mises à jour vont dans le même stockage que le scan, avec `d.seen[id]` = heure de la mise à jour.
  - `L.Want(id)` (appelé par `UI.SearchAH`, clic sur un produit ou un composant) : dès que la recherche par nom renvoie l'objet dans la liste, on envoie `C_AuctionHouse.SendSearchQuery` avec la clé exacte de l'objet (sans réponse en 2 s, avec `MakeItemKey(id)`). La réponse passe par les gestionnaires `ITEM_SEARCH_*` / `COMMODITY_SEARCH_*` habituels, et le résultat est confirmé dans le chat.
- **UI.lua** : la fenêtre `/fp` contient une liste triable (un métier ou « Tous les métiers »), une recherche de plan (`FP.Fold` : minuscules sans accents ; tous métiers confondus, filtre « rentables » ignoré) et un détail (composants, liste de courses dans la bulle d'info, quantité, prix fixé). Des boutons s'accrochent à `AuctionHouseFrame`, `TradeSkillFrame`, `ProfessionsFrame` et `CraftFrame`. Les achats restent manuels : un clic lance seulement la recherche dans la barre de l'HV, car Blizzard bloque l'achat automatique.

Tous les montants sont en **cuivre**. Les prix unitaires peuvent être fractionnaires, et seul l'affichage arrondit.
