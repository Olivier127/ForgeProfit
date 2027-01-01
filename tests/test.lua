-- faux environnement WoW minimal
function wipe(t) for k in pairs(t) do t[k]=nil end return t end
local frames = {}
-- les cadres retiennent leur script OnEvent : fire(événement, ...) simule le jeu
function CreateFrame()
  local f = {}
  f.SetScript = function(self, what, fn) if what == "OnEvent" then frames[#frames + 1] = fn end end
  setmetatable(f, { __index = function() return function() end end })
  return f
end
function fire(event, ...) for _, fn in ipairs(frames) do fn(nil, event, ...) end end
C_Timer = { After = function(_, fn) fn() end }
function time() return 1000000 end
function GetTime() return 0 end
function GetRealmName() return "Test" end
function UnitFactionGroup() return "Alliance" end
function UnitName() return "Moi" end
SlashCmdList = {}
local items = { [3860] = {"Barre de mithril", 1, 100}, [8170] = {"Cuir robuste", 1, 75}, [7935] = {"Heaume orné en mithril", 2, 5000}, [3466]={"Fondant puissant",1,500} }
function GetItemInfo(id) local i = items[id]; if i then return i[1], "|Hitem:"..id.."|h["..i[1].."]|h", i[2], nil,nil,nil,nil,nil,nil,nil, i[3] end end
local bag = { [3860] = 4 }
function GetItemCount(id) return bag[id] or 0 end
function print(...) io.write(table.concat({...}," "),"\n") end

local FP = {}
local function load(f) local chunk = assert(loadfile(f)); chunk("ForgeProfit", FP) end
local dir = "ForgeProfit/" -- lancé depuis la racine du dépôt
load(dir.."Core.lua"); load(dir.."Prices.lua"); load(dir.."Live.lua")
FP.UI = { Refresh=function() end }
ForgeProfitDB = nil
-- simule ADDON_LOADED
for _, h in pairs({}) do end
ForgeProfitDB = {}
-- init via handler: on ré-implémente l'appel
FP.db = nil
local ok = pcall(function() end)
-- appeler initDB indirectement : reproduire le contenu
ForgeProfitDB = { settings = { ahCut = 0.05, undercut = 1 }, recipes = {}, prices = {}, vendor = {}, lastProf = {}, manualSell = {} }
FP.db = ForgeProfitDB

local r = { name="Heaume orné en mithril", item=7935, made=1, r={ {3860,16,"Barre de mithril"}, {8170,6,"Cuir robuste"}, {3466,1,"Fondant puissant"} } }
FP.db.recipes[FP.CharKey()] = { Forge = { [r.name] = r } }
-- prix HV : mithril 1po (5), 1po20 (20), cuir 15pa (10); heaume min 8po (2 ventes); fondant au marchand 20pa
FP.db.prices[FP.RealmKey()] = { t = 999000, total = 37,
  min = { [3860]=10000, [8170]=1500, [7935]=80000 }, num = { [7935]=2 },
  list = { [3860]={10000,5,12000,20}, [8170]={1500,10}, [7935]={80000,1,90000,1} } }
FP.db.vendor[3466] = 2000

local o = FP.Prices.Evaluate(r, 1)
-- attendu: mithril 16 = 5*1po + 11*1po20 = 5+13.2 = 18.2po = 182000 ; cuir 6*15pa = 9000 ; fondant 2000 => coût 193000
-- revente 80000-1 = 79999, taxe 4000 => net 75999 ; profit = -117001
print("cost", o.cost, "outlay", o.outlay, "net", o.net, "fee", o.fee, "profit", o.profit, "margin", o.margin)
assert(o.cost == 193000, "cost")
-- débours: mithril 12 à acheter = 5*1po + 7*1po20 = 134000; cuir 9000; fondant 2000 => 145000
assert(o.outlay == 145000, "outlay "..o.outlay)
assert(o.net == 75999 and o.fee == 4000, "net")
assert(o.profit == 75999-193000)
local o3 = FP.Prices.Evaluate(r, 3) -- 48 mithril > 25 en vente => short
assert(o3.short == true, "short")
local st, got = FP.Prices.Stacks(3860, 12); assert(#st == 2 and got == 25, "stacks")
assert(FP.ParseMoney("1g20s5c") == 12005 and FP.ParseMoney("1po 20pa") == 12000 and FP.ParseMoney("2.5") == 25000 and FP.ParseMoney("35s") == 3500)
print(FP.Money(12005), FP.Money(-500, true), FP.Money(0))

-- === v1.1 : couture (fabriquer l'intermédiaire), Informant, enchantement ===
items[4306] = {"Etoffe de soie",1,150}; items[4305] = {"Rouleau de soie",1,600}; items[4291] = {"Fil de soie",1,125}
items[4320] = {"Bottes en soie",2,1000}; items[10940] = {"Poussière étrange",1,0}
Informant = { getItemVendorInfo = function(link) if link:find("4291") then return true, false, 500, 125, 1, 20 end return false end }
local bolt = { name="Rouleau de soie", item=4305, made=1, r={ {4306,4,"Etoffe de soie"} } }
local boots = { name="Bottes en soie", item=4320, made=1, r={ {4305,2,"Rouleau de soie"}, {4291,1,"Fil de soie"} } }
local ench = { name="Enchanter bottes - Endurance", enchant=true, made=1, r={ {10940,5,"Poussière étrange"} } }
FP.db.recipes[FP.CharKey()].Couture = { [bolt.name]=bolt, [boots.name]=boots }
FP.db.recipes[FP.CharKey()].Enchantement = { [ench.name]=ench }
FP.Prices.Invalidate()
local d = FP.db.prices[FP.RealmKey()]
d.min[4306]=500; d.list[4306]={500,40}       -- étoffe 5pa
d.min[4305]=5000; d.list[4305]={5000,10}     -- rouleau 50pa à l'HV (fabriqué = 20pa)
d.min[4320]=30000; d.num[4320]=3             -- bottes 3po
d.min[10940]=300; d.list[10940]={300,50}     -- poussière 3pa
local ob = FP.Prices.Evaluate(boots, 1)
print("bottes", ob.cost, ob.reag[1].src, ob.reag[2].src, ob.reag[2].unit, ob.profit)
assert(ob.reag[1].src == "craft" and ob.reag[1].unit == 2000, "craft unit")
assert(ob.reag[2].src == "vendor" and ob.reag[2].unit == 500, "informant")
assert(ob.cost == 2*2000 + 500, "boots cost")
assert(ob.net == 29999 - 1500 and ob.profit == ob.net - 4500, "boots profit")
local oe = FP.Prices.Evaluate(ench, 2)
assert(oe.cost == 3000 and oe.net == nil and oe.profit == nil, "enchant w/o price")
FP.Prices.SetManualPrice(ench, 10000)
oe = FP.Prices.Evaluate(ench, 2)
assert(oe.net == 20000 and oe.fee == 0 and oe.profit == 17000, "enchant manual")
-- prix fixé sur un objet : taxe appliquée
FP.Prices.SetManualPrice(boots, 40000)
ob = FP.Prices.Evaluate(boots, 1); assert(ob.sellSrc == "manual" and ob.net == 38000, "manual item")

-- === v1.2 : trois HV (faction / neutre) ===
FP.db.manualSell = {}
local helm = r
-- HV neutre : mithril moins cher (90pa x10), heaume plus cher (12po)
FP.db.prices[FP.AHKey("neutral")] = { t = 999500, total = 3,
  min = { [3860]=9000, [7935]=120000 }, num = { [7935]=1 },
  list = { [3860]={9000,10}, [7935]={120000,1} } }
assert(FP.AHKey("neutral"):find("%-Neutral$") and FP.AHKey("home"):find("%-Alliance$"), "keys")
-- achat et vente à l'HV de faction : inchangé
FP.db.settings.buyAH, FP.db.settings.sellAH = "home", "home"
local oh = FP.Prices.Evaluate(helm, 1)
assert(oh.cost == 193000 and oh.sellAH == "home" and oh.fee == 4000, "home unchanged")
-- achat HV neutre seul : 10 à 90pa puis 6 au dernier prix (manque) => short
FP.db.settings.buyAH = "neutral"
local on = FP.Prices.Evaluate(helm, 1)
assert(on.reag[1].where == "neutral" and on.reag[1].short == true and on.reag[1].total == 16*9000, "neutral buy")
-- achat sur les 2 HV : 10 à 90pa (neutre) + 5 à 1po + 1 à 1po20 (faction)
FP.db.settings.buyAH = "best"
local ob2 = FP.Prices.Evaluate(helm, 1)
assert(ob2.reag[1].total == 10*9000 + 5*10000 + 1*12000 and ob2.reag[1].where == "both", "best buy "..ob2.reag[1].total)
local st2 = FP.Prices.Stacks(3860, 16)
assert(st2[1][3] == "neutral" and st2[2][3] == "home" and #st2 == 3, "stacks sides")
-- revente HV neutre : 12po - 1pc, taxe 15 %
FP.db.settings.buyAH, FP.db.settings.sellAH = "home", "neutral"
local os = FP.Prices.Evaluate(helm, 1)
assert(os.sellAH == "neutral" and os.gross == 119999 and os.fee == math.floor(119999*0.15+0.5), "neutral sell")
-- === v1.3 : vente au meilleur HV, par recette ===
FP.db.settings.buyAH, FP.db.settings.sellAH = "home", "best"
local ob3 = FP.Prices.Evaluate(helm, 1)
-- faction : 79999 - 5 % = 75999 ; neutre : 119999 - 15 % = 101999 => neutre
assert(ob3.sellAH == "neutral" and ob3.net == 119999 - 18000 and #ob3.quotes == 2, "best sell neutral "..tostring(ob3.net))
-- si l'écart ne couvre pas la taxe, on reste à l'HV de faction : neutre à 8po20 -> 82000*0.85 = 69700 < 75999
FP.db.prices[FP.AHKey("neutral")].min[7935] = 82001
ob3 = FP.Prices.Evaluate(helm, 1)
assert(ob3.sellAH == "home" and ob3.net == 75999, "best sell home")
-- objet absent d'un des HV : on garde l'autre
FP.db.prices[FP.AHKey("neutral")].min[7935] = nil
ob3 = FP.Prices.Evaluate(helm, 1)
assert(ob3.sellAH == "home" and #ob3.quotes == 1, "one quote")
FP.db.settings.buyAH, FP.db.settings.sellAH = nil, nil
-- === v1.4 : prix mis à jour pendant les recherches à l'HV ===
FP.UI.QueueRefresh = function() end
FP.db.browseMode = nil
local home = FP.Prices.Data("home")
items[3860][4] = 20 -- pile max des barres de mithril (8e retour de GetItemInfo)
function GetItemInfo(id) local i = items[id]; if i then return i[1], "|Hitem:"..id.."|h["..i[1].."]|h", i[2], nil,nil,nil,nil, i[4] or 1, nil,nil, i[3] end end
local browse = { { itemKey={itemID=3860}, minPrice=9000 }, { itemKey={itemID=7935}, minPrice=70000 } }
local search = { {buyoutAmount=180000, quantity=20}, {buyoutAmount=47500, quantity=5}, {buyoutAmount=1000, quantity=10, containsOwnerItem=true} }
C_AuctionHouse = {
  GetBrowseResults = function() return browse end,
  GetNumItemSearchResults = function() return #search end,
  HasFullItemSearchResults = function() return true end,
  GetItemSearchResultInfo = function(_, i) return search[i] end,
}
-- 1) recherche « Métal & pierre » : le heaume (non empilable) est mis à jour, les barres attendent le calibrage
fire("AUCTION_HOUSE_SHOW")
fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
assert(home.min[7935] == 70000 and home.seen[7935], "browse helm")
assert(home.min[3860] == 10000, "bars untouched before calibration")
-- 2) clic sur les barres : ventes détaillées (la nôtre ignorée), calibrage « prix unitaire »
fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 3860 })
assert(FP.db.browseMode == "unit", "calibrated unit")
assert(home.min[3860] == 9000 and home.num[3860] == 2, "item search min")
assert(home.list[3860][1] == 9000 and home.list[3860][2] == 20 and home.list[3860][3] == 9500, "item search list")
-- 3) nouvelle recherche : les barres ont baissé à 85pa, la liste est maintenant lue directement
browse[1].minPrice = 8500
fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
assert(home.min[3860] == 8500 and home.list[3860][1] == 8500 and home.list[3860][3] == 9000, "browse after calibration")
-- 4) le minimum remonte (les ventes à 85 et 90pa sont parties) : elles sont retirées
browse[1].minPrice = 9500
fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
assert(home.list[3860][1] == 9500, "sold listings dropped")
-- 5) calibrage « prix du lot »
FP.db.browseMode = nil
browse[1].minPrice = 47500
fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 3860 })
assert(FP.db.browseMode == "lot", "calibrated lot")
assert(FP.Live.count >= 2, "live count")
local t, how = FP.Prices.PriceAge(3860, "home")
assert(t == time() and how == "recherche", "price age")

-- === v1.5 : synchronisation forcée des plans ===
local synced = 0
FP.UI.SyncChanged = function() synced = synced + 1 end
FP.UI.AttachTradeSkillButton = function() end
function InCombatLockdown() return false end
function GetProfessions() return 1, 2, nil, nil, 5 end
local PROFS = { [1] = { "Forge", 164 }, [2] = { "Herboristerie", 182 }, [5] = { "Cuisine", 185 } }
function GetProfessionInfo(i) local p = PROFS[i]; return p[1], nil, 1, 300, 0, 0, p[2] end
C_Spell = { GetSpellName = function(id) return ({ [2018] = "Forge", [2550] = "Cuisine" })[id] end }
items[9999] = { "Plastron test", 2, 900 }; items[2672] = { "Viande de loup", 1, 10 }; items[2680] = { "Saucisse épicée", 1, 20 }
-- recettes connues par métier : Forge = 1 plan (le heaume a été oublié), Cuisine = 1
local KNOWN = { [164] = { { 501, "Plastron test", 9999, 3860, 8 } }, [185] = { { 601, "Saucisse épicée", 2680, 2672, 1 } } }
local openLine, closed, allowOpen = nil, 0, true
local NAMES = { [164] = "Forge", [185] = "Cuisine" }
local function recipe(id) for _, l in pairs(KNOWN) do for _, r in ipairs(l) do if r[1] == id then return r end end end end
C_TradeSkillUI = {
  OpenTradeSkill = function(line) if not allowOpen then return false end openLine = line; fire("TRADE_SKILL_SHOW"); return true end,
  CloseTradeSkill = function() openLine = nil; closed = closed + 1 end,
  GetBaseProfessionInfo = function() return openLine and { professionName = NAMES[openLine] } end,
  GetAllRecipeIDs = function() local t = {} for _, r in ipairs(KNOWN[openLine] or {}) do t[#t + 1] = r[1] end return t end,
  GetRecipeInfo = function(id) local r = recipe(id); return { name = r[2], learned = true } end,
  GetRecipeSchematic = function(id) local r = recipe(id)
    return { outputItemID = r[3], quantityMin = 1, quantityMax = 1,
      reagentSlotSchematics = { { reagentType = 1, quantityRequired = r[5], reagents = { { itemID = r[4] } } } } } end,
}
load(dir.."Recipes.lua")
local mine = FP.Recipes.MyProfessions()
assert(#mine == 2 and mine[1].name == "Cuisine" and mine[2].name == "Forge", "métiers de fabrication")
FP.Recipes.SyncStart()
local rec = FP.CharRecipes()
assert(rec.Forge["Plastron test"] and not rec.Forge["Heaume orné en mithril"], "forge remplacée")
assert(rec.Cuisine["Saucisse épicée"].r[1][1] == 2672, "cuisine lue")
assert(rec.Couture == nil and rec.Enchantement == nil, "métiers abandonnés effacés")
assert(closed == 2 and openLine == nil and FP.Recipes.SyncStatus() == nil, "fenêtres refermées, synchro finie")
-- le client refuse l'ouverture : mode guidé, le joueur ouvre lui-même la Forge
allowOpen = false
FP.Recipes.SyncStart()
local done, total, cur, manual = FP.Recipes.SyncStatus()
assert(done == 0 and total == 2 and cur == "Cuisine" and manual, "mode guidé")
openLine = 164; fire("TRADE_SKILL_SHOW") -- la Forge d'abord : notée, on attend toujours la Cuisine
done = FP.Recipes.SyncStatus(); assert(done == 1, "forge notée")
openLine = 185; fire("TRADE_SKILL_SHOW")
assert(FP.Recipes.SyncStatus() == nil and closed == 2, "guidé terminé sans fermer les fenêtres du joueur")
-- second clic pendant la synchro : annulation
FP.Recipes.SyncStart(); FP.Recipes.SyncStart(); assert(FP.Recipes.SyncStatus() == nil, "annulation")
-- === v1.5 : clic sur un produit dans /fp -> lecture directe de ses ventes ===
local sent = {}
C_AuctionHouse.MakeItemKey = function(id) return { itemID = id, itemLevel = 0, itemSuffix = 0 } end
C_AuctionHouse.SendSearchQuery = function(key) sent[#sent + 1] = key; fire("ITEM_SEARCH_RESULTS_UPDATED", key) end
search = { { buyoutAmount = 65000, quantity = 1 }, { buyoutAmount = 72000, quantity = 1 } }
-- a) l'HV ne répond pas à la recherche par nom : clé construite depuis l'ID
FP.Live.Want(7935)
assert(#sent == 1 and sent[1].itemID == 7935 and sent[1].itemLevel == 0, "want via MakeItemKey")
assert(home.min[7935] == 65000 and home.num[7935] == 2, "produit mis à jour")
-- b) la liste de la recherche par nom arrive d'abord : on reprend sa clé exacte
local later = {}
C_Timer.After = function(_, fn) later[#later + 1] = fn end
browse = { { itemKey = { itemID = 7935, itemLevel = 57 }, minPrice = 64000, totalQuantity = 2 } }
search = { { buyoutAmount = 64000, quantity = 1 } }
FP.Live.Want(7935)
fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
assert(#later == 2, "2 délais en attente")
later[2]() -- lecture de la liste (0,2 s)
later[1]() -- délai de 2 s écoulé : rien n'est renvoyé
assert(#sent == 2 and sent[2].itemLevel == 57, "want via browse key")
assert(home.min[7935] == 64000 and home.num[7935] == 1, "produit mis à jour (browse)")
C_Timer.After = function(_, fn) fn() end

-- c) objet non empilable regroupé par l'HV (cas réel : Sac noir en soie, 64 pa × 53 = notre vente, 65 pa × 2, 71 pa 45 × 38)
items[5765] = { "Sac noir en soie", 1, 1000 } -- pile max 1
search = { { buyoutAmount = 6400, quantity = 53, containsOwnerItem = true }, { buyoutAmount = 6500, quantity = 2 },
  { buyoutAmount = 7145, quantity = 38 } }
fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 5765 })
assert(home.min[5765] == 6500 and home.list[5765][2] == 2 and home.list[5765][3] == 7145, "sac regroupé : prix d'un exemplaire")
assert(FP.Prices.SellUnit(5765, "home") == 6499, "revente du sac")

-- recherche de plan : minuscules, sans accents
assert(FP.Fold("Heaume ORNÉ en Mithril") == "heaume orne en mithril", "fold")
assert(FP.Fold("Épaulières d’Écaille") == "epaulieres d'ecaille", "fold accents")
assert(FP.Fold("Enchanter bottes - Endurance"):find(FP.Fold("BOTTES - end"), 1, true), "fold find")
print("TOUS LES TESTS OK")
