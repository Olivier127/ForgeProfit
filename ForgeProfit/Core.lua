-- ForgeProfit : coeur (base de données, utilitaires, événements, commandes)
local ADDON, FP = ...
_G.ForgeProfit = FP
FP.VERSION = "1.1.0"

local DEFAULT_SETTINGS = {
  ahCut = 0.05,    -- taxe de l'HV prélevée sur la vente
  undercut = 1,    -- cuivre retiré au prix le plus bas pour passer devant
  onlyProfit = false,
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

function FP.RealmKey()
  local r = (GetNormalizedRealmName and GetNormalizedRealmName()) or GetRealmName() or "?"
  return r .. "-" .. (UnitFactionGroup("player") or "?")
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
--   prices   = { [royaume-faction] = { t, total, min = {[id]=cuivre/u}, num = {[id]=nb ventes}, list = {[id]={p,c,p,c...}} } },
--   vendor   = { [id] = cuivre / unité }  -- prix d'achat chez un marchand (appris ou saisi)
--   lastProf = { [perso-royaume] = métier },
-- }
local function initDB()
  ForgeProfitDB = type(ForgeProfitDB) == "table" and ForgeProfitDB or {}
  local db = ForgeProfitDB
  db.settings = db.settings or {}
  for k, v in pairs(DEFAULT_SETTINGS) do if db.settings[k] == nil then db.settings[k] = v end end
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
  print("  |cffffd100/fp taxe 5|r : taxe de l'HV en % (défaut 5)")
  print("  |cffffd100/fp prix [objet] 25s|r : prix marchand d'un composant (lien ou ID ; « aucun » pour effacer)")
  print("  |cffffd100/fp oublier [métier]|r : efface les recettes mémorisées d'un métier")
end

SLASH_FORGEPROFIT1 = "/fp"
SLASH_FORGEPROFIT2 = "/forgeprofit"
SlashCmdList.FORGEPROFIT = function(msg)
  msg = msg or ""
  local cmd, rest = msg:match("^%s*(%S*)%s*(.-)%s*$")
  cmd = (cmd or ""):lower()
  if cmd == "" then
    FP.UI.Toggle()
  elseif cmd == "scan" then
    FP.Prices.Start()
  elseif cmd == "taxe" then
    local n = tonumber(rest)
    if n and n >= 0 and n < 100 then
      FP.db.settings.ahCut = n / 100
      FP.Print(string.format("taxe de l'HV : %g %%", n))
      FP.UI.Refresh()
    else
      FP.Print(string.format("taxe actuelle : %g %% — usage : /fp taxe 5", FP.db.settings.ahCut * 100))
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
