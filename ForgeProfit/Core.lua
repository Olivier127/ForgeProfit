-- ForgeProfit : coeur (base de données, utilitaires, événements, commandes)
local ADDON, FP = ...
_G.ForgeProfit = FP
FP.VERSION = "1.5.0"

local DEFAULT_SETTINGS = {
  ahCut = 0.05,         -- taxe de l'HV de faction prélevée sur la vente
  ahCutNeutral = 0.15,  -- taxe des HV neutres (gobelins)
  buyAH = "best",       -- où acheter les composants : "home" (HV de faction), "neutral" ou "best" (le moins cher des deux)
  sellAH = "best",      -- où revendre : "home", "neutral" ou "best" (l'HV qui rapporte le plus net, par recette)
  undercut = 1,    -- cuivre retiré au prix le plus bas pour passer devant
  onlyProfit = false,
  live = true,          -- met à jour les prix pendant les recherches à l'HV (sans scan complet)
}

-- Événements --------------------------------------------------------------------------------------------------------
local evFrame = CreateFrame("Frame")
local handlers = {}
-- Retourne false si le client ne connaît pas l'événement (Forever n'a pas tous ceux de Classic / Retail)
function FP.On(event, fn)
  if not handlers[event] then
    if not pcall(evFrame.RegisterEvent, evFrame, event) then return false end
    handlers[event] = {}
  end
  table.insert(handlers[event], fn)
  return true
end
evFrame:SetScript("OnEvent", function(_, event, ...)
  for _, fn in ipairs(handlers[event]) do
    local ok, err = pcall(fn, ...)
    if not ok then FP.Print("|cffff4040erreur|r (" .. event .. ") : " .. tostring(err)) end
  end
end)

-- Utilitaires -------------------------------------------------------------------------------------------------------
local PREFIX = "|cffff9933Forge|r|cffffd100Profit|r"
function FP.Print(...)
  print(PREFIX .. " :", ...)
end

function FP.ItemID(link)
  return type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
end

local getItemInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
-- nom, lien, qualité, prix de vente au marchand (cuivre / unité)
function FP.ItemInfo(id)
  if not id then return nil end
  local name, link, quality, _, _, _, _, _, _, _, sellPrice = getItemInfo(id)
  if not name and C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
  return name, link, quality, sellPrice
end

-- objets en sac + banque (la banque est connue une fois qu'elle a été ouverte)
function FP.ItemCount(id)
  if C_Item and C_Item.GetItemCount then return C_Item.GetItemCount(id, true) or 0 end
  if GetItemCount then return GetItemCount(id, true) or 0 end
  return 0
end

local function realmName()
  return (GetNormalizedRealmName and GetNormalizedRealmName()) or GetRealmName() or "?"
end

-- Hôtels des ventes ---------------------------------------------------------------------------------------------------
-- Trois HV par royaume : Alliance, Horde, et l'HV neutre des gobelins (Baie-du-Butin, Gadgetzan, Long-guet), partagé
-- par les deux factions. Ici, "home" = l'HV de la faction du personnage, "neutral" = l'HV neutre.
-- Zones des HV neutres (UiMapID, même table que le portage Forever d'Auctioneer)
local NEUTRAL_ZONES = {
  [1434] = true, -- Strangleronce (Baie-du-Butin)
  [1446] = true, -- Tanaris (Gadgetzan)
  [1452] = true, -- Berceau-de-l'Hiver (Long-guet)
}
-- carte de la zone où se trouve le joueur (on remonte des sous-zones vers la zone)
local function zoneMapID()
  if not (C_Map and C_Map.GetBestMapForUnit) then return nil end
  local id = C_Map.GetBestMapForUnit("player")
  for _ = 1, 10 do
    if not id then return nil end
    local info = C_Map.GetMapInfo(id)
    if not (info and info.mapType) then return nil end
    if info.mapType <= 3 then return id end -- 3 = zone
    if not info.parentMapID or info.parentMapID == 0 or info.parentMapID == id then return nil end
    id = info.parentMapID
  end
  return nil
end
function FP.IsNeutralZone() return NEUTRAL_ZONES[zoneMapID() or 0] or false end
-- l'HV ouvert (ou le plus proche) : "home" ou "neutral"
function FP.CurrentAH() return FP.IsNeutralZone() and "neutral" or "home" end
function FP.AHKey(side)
  return realmName() .. "-" .. (side == "neutral" and "Neutral" or (UnitFactionGroup("player") or "?"))
end
-- clé historique (v1.0 / v1.1) = l'HV de faction
function FP.RealmKey() return FP.AHKey("home") end
function FP.AHName(side)
  if side == "neutral" then return "HV neutre" end
  local _, loc = UnitFactionGroup("player")
  return "HV " .. (loc or UnitFactionGroup("player") or "de faction")
end
function FP.AHCut(side)
  local s = FP.db.settings
  if side == "neutral" then return s.ahCutNeutral or 0.15 end
  return s.ahCut or 0.05
end
function FP.CharKey()
  return (UnitName("player") or "?") .. "-" .. ((GetNormalizedRealmName and GetNormalizedRealmName()) or GetRealmName() or "?")
end

local GOLD = "|TInterface\\MoneyFrame\\UI-GoldIcon:0:0:2:0|t"
local SILVER = "|TInterface\\MoneyFrame\\UI-SilverIcon:0:0:2:0|t"
local COPPER = "|TInterface\\MoneyFrame\\UI-CopperIcon:0:0:2:0|t"
-- montant en cuivre -> texte avec icônes (négatif en rouge si colorize)
function FP.Money(c, colorize)
  if not c then return "|cff808080?|r" end
  local neg = c < 0
  c = math.floor(math.abs(c) + 0.5)
  local g, s, cu = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
  local parts = {}
  if g > 0 then parts[#parts + 1] = g .. GOLD end
  if s > 0 or (g > 0 and cu > 0) then parts[#parts + 1] = s .. SILVER end
  if (cu > 0 or #parts == 0) and g < 100 then parts[#parts + 1] = cu .. COPPER end
  local txt = table.concat(parts, " ")
  if neg then txt = "-" .. txt end
  if colorize then
    if neg then txt = "|cffff4040" .. txt .. "|r" elseif c > 0 then txt = "|cff40ff40" .. txt .. "|r" end
  end
  return txt
end

-- "1g20s5c", "1po 20pa", "35s", "2.5" (= po) -> cuivre
-- texte de comparaison pour la recherche : minuscules, sans accents (UTF-8)
local ACCENTS = {
  ["à"]="a", ["â"]="a", ["ä"]="a", ["À"]="a", ["Â"]="a", ["Ä"]="a",
  ["é"]="e", ["è"]="e", ["ê"]="e", ["ë"]="e", ["É"]="e", ["È"]="e", ["Ê"]="e", ["Ë"]="e",
  ["î"]="i", ["ï"]="i", ["Î"]="i", ["Ï"]="i", ["ô"]="o", ["ö"]="o", ["Ô"]="o", ["Ö"]="o",
  ["ù"]="u", ["û"]="u", ["ü"]="u", ["Ù"]="u", ["Û"]="u", ["Ü"]="u",
  ["ç"]="c", ["Ç"]="c", ["œ"]="oe", ["Œ"]="oe", ["’"]="'",
}
function FP.Fold(s)
  if type(s) ~= "string" then return "" end
  s = s:gsub("[\195\197\226][\128-\191]+", function(c) return ACCENTS[c] end)
  return (s:lower():gsub("%s+", " "))
end

function FP.ParseMoney(s)
  if type(s) ~= "string" then return nil end
  s = s:lower():gsub(",", ".")
  local plain = tonumber(s)
  if plain then return math.floor(plain * 10000 + 0.5) end
  local total, found = 0, false
  for num, unit in s:gmatch("([%d%.]+)%s*(%a+)") do
    local n = tonumber(num)
    if n then
      if unit == "g" or unit == "po" or unit == "o" then total = total + n * 10000; found = true
      elseif unit == "s" or unit == "pa" or unit == "a" then total = total + n * 100; found = true
      elseif unit == "c" or unit == "pc" then total = total + n; found = true end
    end
  end
  return found and math.floor(total + 0.5) or nil
end

function FP.Ago(t)
  if not t then return "jamais" end
  local s = math.max(0, time() - t)
  if s < 90 then return "à l'instant" end
  if s < 3600 then return string.format("il y a %d min", math.floor(s / 60)) end
  if s < 86400 then return string.format("il y a %d h", math.floor(s / 3600)) end
  return string.format("il y a %d j", math.floor(s / 86400))
end

-- Base de données ---------------------------------------------------------------------------------------------------
-- ForgeProfitDB = {
--   settings = {...},
--   recipes  = { [perso-royaume] = { [métier] = { [nom recette] = { name, item, made, r = { {id, n, nom}, ... } } } } },
--   prices   = { [royaume-Alliance|Horde|Neutral] = { t, total, min = {[id]=cuivre/u}, num = {[id]=nb ventes}, list = {[id]={p,c,p,c...}} } },
--   vendor   = { [id] = cuivre / unité }  -- prix d'achat chez un marchand (appris ou saisi)
--   lastProf = { [perso-royaume] = métier },
-- }
local function initDB()
  ForgeProfitDB = type(ForgeProfitDB) == "table" and ForgeProfitDB or {}
  local db = ForgeProfitDB
  db.settings = db.settings or {}
  for k, v in pairs(DEFAULT_SETTINGS) do if db.settings[k] == nil then db.settings[k] = v end end
  -- v1.3 : « meilleur HV » devient le choix par défaut pour l'achat et la vente
  if not db.settings.v13 then db.settings.buyAH, db.settings.sellAH, db.settings.v13 = "best", "best", true end
  db.recipes = db.recipes or {}
  db.prices = db.prices or {}
  db.vendor = db.vendor or {}
  db.manualSell = db.manualSell or {} -- [nom de recette] = prix de vente fixé à la main
  db.lastProf = db.lastProf or {}
  FP.db = db
end

function FP.CharRecipes()
  local key = FP.CharKey()
  FP.db.recipes[key] = FP.db.recipes[key] or {}
  return FP.db.recipes[key]
end

FP.On("ADDON_LOADED", function(name)
  if name ~= ADDON then return end
  initDB()
end)

-- Commandes ---------------------------------------------------------------------------------------------------------
local function help()
  FP.Print("commandes :")
  print("  |cffffd100/fp|r : ouvre / ferme la fenêtre")
  print("  |cffffd100/fp scan|r : scan complet de l'HV (HV ouvert, 1 fois / 15 min)")
  print("  |cffffd100/fp taxe 5|r : taxe de l'HV de faction en % (défaut 5)")
  print("  |cffffd100/fp taxe neutre 15|r : taxe des HV neutres en % (défaut 15)")
  print("  |cffffd100/fp prix [objet] 25s|r : prix marchand d'un composant (lien ou ID ; « aucun » pour effacer)")
  print("  |cffffd100/fp sync|r : relit les plans de tous les métiers du personnage")
  print("  |cffffd100/fp oublier [métier]|r : efface les recettes mémorisées d'un métier")
  print("  |cffffd100/fp direct on|off|test|r : mise à jour des prix pendant tes recherches à l'HV")
end

SLASH_FORGEPROFIT1 = "/fp"
SLASH_FORGEPROFIT2 = "/forgeprofit"
SlashCmdList.FORGEPROFIT = function(msg)
  msg = msg or ""
  local cmd, rest = msg:match("^%s*(%S*)%s*(.-)%s*$")
  cmd = (cmd or ""):lower()
  if cmd == "" then
    FP.UI.Toggle()
  elseif cmd == "sync" then
    FP.Recipes.SyncStart()
  elseif cmd == "scan" then
    FP.Prices.Start()
  elseif cmd == "taxe" then
    local which, num = rest:lower():match("^(%a*)%s*([%d%.,]*)$")
    local side = (which == "neutre" or which == "neutral") and "neutral" or "home"
    local n = tonumber((num or ""):gsub(",", ".") or "")
    if n and n >= 0 and n < 100 then
      FP.db.settings[side == "neutral" and "ahCutNeutral" or "ahCut"] = n / 100
      FP.Print(string.format("taxe %s : %g %%", FP.AHName(side), n))
      FP.UI.Refresh()
    else
      FP.Print(string.format("taxes actuelles : %s %g %%, %s %g %% — usage : /fp taxe 5 ou /fp taxe neutre 15",
        FP.AHName("home"), FP.AHCut("home") * 100, FP.AHName("neutral"), FP.AHCut("neutral") * 100))
    end
  elseif cmd == "prix" then
    local id = FP.ItemID(rest) or tonumber(rest:match("^(%d+)"))
    local amountTxt = rest:gsub("|c.-|h|r", ""):gsub("^%d+", ""):match("^%s*(.-)%s*$")
    if not id then FP.Print("usage : /fp prix [lien de l'objet] 25s"); return end
    if amountTxt == "aucun" or amountTxt == "0" then
      FP.db.vendor[id] = nil
      FP.Print("prix marchand effacé pour", select(2, FP.ItemInfo(id)) or id)
    else
      local c = FP.ParseMoney(amountTxt)
      if not c or c <= 0 then FP.Print("montant invalide (ex. 25s, 1g20s, 0.5)"); return end
      FP.db.vendor[id] = c
      FP.Print("prix marchand de", select(2, FP.ItemInfo(id)) or id, ":", FP.Money(c))
    end
    FP.UI.Refresh()
  elseif cmd == "direct" then
    local a = rest:lower()
    if a == "on" or a == "off" then
      FP.db.settings.live = (a == "on")
      FP.Print("mise à jour en direct " .. (a == "on" and "activée" or "désactivée") .. ".")
    else
      FP.Live.Debug()
    end
  elseif cmd == "oublier" then
    local t = FP.CharRecipes()
    if t[rest] then t[rest] = nil; FP.Print("recettes oubliées :", rest); FP.UI.Refresh()
    else
      local names = {}
      for k in pairs(t) do names[#names + 1] = k end
      FP.Print("métiers mémorisés :", #names > 0 and table.concat(names, ", ") or "aucun")
    end
  else
    help()
  end
end
