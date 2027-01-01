-- ForgeProfit : mise à jour des prix « en direct », pendant que le joueur consulte l'HV.
-- Pas de scan complet : on lit ce que le jeu affiche déjà.
--  * Liste de résultats d'une recherche (ex. « Métal & pierre ») : C_AuctionHouse.GetBrowseResults() ne donne
--    qu'un prix minimum par objet (minPrice). Sur un objet non empilable il n'y a pas d'ambiguïté. Pour un objet
--    vendu par lots, on ne sait pas d'office si minPrice est un prix unitaire ou le prix d'un lot : la règle est
--    apprise (calibrage) la première fois qu'un objet empilable est ouvert, puis mémorisée (FP.db.browseMode).
--  * Ventes détaillées d'un objet (clic sur une ligne) : toutes les ventes, avec quantité et prix du lot entier
--    (buyoutAmount, comme le lit le portage Forever d'Auctioneer) -> prix exacts et profondeur du marché.
-- Les prix vont dans le même stockage que le scan complet (par HV), avec l'heure de chaque mise à jour (d.seen).
local _, FP = ...
local L = {}
FP.Live = L

local KEEP = 60
L.count = 0 -- objets mis à jour en direct depuis l'ouverture de l'HV

local browseSeen = {} -- [itemID] = minPrice vu dans la dernière liste (pour le calibrage)
local warned

local function enabled() return FP.db and FP.db.settings.live ~= false end

-- objet demandé depuis la fenêtre /fp : ses ventes détaillées sont lues dès que l'HV répond
local want -- { id, sent }

local function sorts()
  local E = Enum and Enum.AuctionHouseSortOrder
  if type(E) == "table" and type(E.Buyout) == "number" and type(E.Bid) == "number" then
    return { { sortOrder = E.Buyout, reverseSort = false }, { sortOrder = E.Bid, reverseSort = false } }
  end
  return {}
end

local function sendSearch(itemKey)
  if not want or want.sent then return end
  want.sent = true
  local C = C_AuctionHouse
  local ok = pcall(C.SendSearchQuery, itemKey, sorts(), false)
  if not ok then want = nil end
end

local function store(side)
  local key = FP.AHKey(side)
  local d = FP.db.prices[key]
  if not d then
    d = { total = 0, min = {}, num = {}, list = {} } -- pas encore de scan complet sur cet HV
    FP.db.prices[key] = d
  end
  d.seen = d.seen or {}
  return d
end

local function touched(d, id)
  if not d.seen[id] or d.seen[id] < time() - 1 then L.count = L.count + 1 end
  d.seen[id] = time()
  if FP.UI and FP.UI.QueueRefresh then FP.UI.QueueRefresh() end
end

local function maxStack(id)
  local fn = (C_Item and C_Item.GetItemMaxStackCount) or nil
  local n = fn and fn(id)
  if not n then n = select(8, ((C_Item and C_Item.GetItemInfo) or GetItemInfo)(id)) end
  return n
end

-- toutes les ventes d'un objet (hors les nôtres) : { {prix/u, qté, prix du lot}, ... }
function L.SetListings(id, listings)
  table.sort(listings, function(a, b) return a[1] < b[1] end)
  local d = store(FP.CurrentAH())
  if #listings == 0 then
    d.min[id], d.num[id], d.list[id] = nil, nil, nil -- plus rien en vente (à part nos propres ventes)
  else
    local flat = {}
    for k = 1, math.min(#listings, KEEP) do flat[#flat + 1] = listings[k][1]; flat[#flat + 1] = listings[k][2] end
    d.min[id], d.num[id], d.list[id] = listings[1][1], #listings, flat
  end
  touched(d, id)
  if want and want.id == id then
    want = nil
    local name = select(2, FP.ItemInfo(id)) or FP.ItemInfo(id) or tostring(id)
    if #listings == 0 then
      FP.Print(string.format("%s : aucune vente à l'%s.", name, FP.AHName(FP.CurrentAH())))
    else
      FP.Print(string.format("%s : prix mis à jour à l'%s — mini %s, %d vente(s).", name,
        FP.AHName(FP.CurrentAH()), FP.Money(listings[1][1]), #listings))
    end
  end
end

-- lit tout de suite les ventes d'un objet précis (clic sur un produit ou un composant dans /fp).
-- La recherche par nom lancée dans la barre de l'HV donne la clé exacte de l'objet ; sans réponse en 2 s,
-- on interroge avec une clé construite à partir de l'ID.
function L.Want(id)
  local C = C_AuctionHouse
  if not (id and enabled() and C and C.SendSearchQuery) then return end
  want = { id = id }
  local w = want
  C_Timer.After(2, function()
    if want == w and not w.sent then
      sendSearch(C.MakeItemKey and C.MakeItemKey(id) or { itemID = id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 })
    end
  end)
end

-- calibrage : minPrice de la liste = prix unitaire ou prix du lot le moins cher ?
function L.Calibrate(id, listings)
  local seen = browseSeen[id]
  if not seen or #listings == 0 then return end
  local minUnit, minLot = math.huge, math.huge
  for _, l in ipairs(listings) do
    minUnit = math.min(minUnit, l[1])
    minLot = math.min(minLot, l[3])
  end
  local mode
  if seen == minUnit and minUnit ~= minLot then mode = "unit"
  elseif seen == minLot and minUnit ~= minLot then mode = "lot" end
  if mode and FP.db.browseMode ~= mode then
    FP.db.browseMode = mode
    FP.Print(mode == "unit"
      and "calibrage fait : la liste de l'HV donne des prix unitaires, tes recherches mettent maintenant tous les prix à jour."
      or "calibrage fait : la liste de l'HV donne le prix des lots ; pour un objet vendu par lots, clique dessus pour lire ses prix.")
  end
end

-- prix minimum d'un objet vu dans la liste de résultats
function L.BrowseMin(id, minPrice)
  local d = store(FP.CurrentAH())
  d.min[id] = minPrice
  -- les ventes moins chères que le nouveau minimum ont disparu ; un nouveau minimum plus bas est ajouté en tête
  local l = d.list[id]
  if l then
    local flat = {}
    for i = 1, #l - 1, 2 do
      if l[i] >= minPrice then flat[#flat + 1] = l[i]; flat[#flat + 1] = l[i + 1] end
    end
    if not flat[1] or flat[1] > minPrice then table.insert(flat, 1, 1); table.insert(flat, 1, minPrice) end
    d.list[id] = flat
  end
  touched(d, id)
end

local function readBrowse()
  if not enabled() then return end
  local C = C_AuctionHouse
  if not (C and C.GetBrowseResults) then return end
  local ok, res = pcall(C.GetBrowseResults)
  if not ok or type(res) ~= "table" then return end
  local needCalib = false
  for _, r in ipairs(res) do
    local id = r.itemKey and r.itemKey.itemID
    if id and r.minPrice and r.minPrice > 0 then
      browseSeen[id] = r.minPrice
      if want and want.id == id and not want.sent then sendSearch(r.itemKey) end
      if not r.containsOwnerItem then -- le minimum pourrait être notre propre vente
        local stack = maxStack(id)
        if stack == 1 or FP.db.browseMode == "unit" then L.BrowseMin(id, r.minPrice)
        elseif FP.db.browseMode == nil and stack then needCalib = true end
      end
    end
  end
  if needCalib and not warned then
    warned = true
    FP.Print("clique une fois sur un objet vendu par lots (ex. des barres) : ForgeProfit apprendra à lire les prix de la liste.")
  end
end

local function readItemSearch(itemKey)
  if not enabled() then return end
  local C = C_AuctionHouse
  if not (type(itemKey) == "table" and itemKey.itemID and C and C.GetNumItemSearchResults) then return end
  local n = C.GetNumItemSearchResults(itemKey) or 0
  local full = C.HasFullItemSearchResults and C.HasFullItemSearchResults(itemKey)
  if n == 0 and not full then return end -- résultats pas encore arrivés
  -- Objet non empilable (sac, arme…) : Forever regroupe les ventes identiques sur une ligne
  -- (ex. 71 pa 45 × 38) ; buyoutAmount est alors le prix d'UN exemplaire et quantity le nombre de ventes.
  -- Objet empilable : buyoutAmount est le prix du lot entier, quantity la taille du lot.
  local single = maxStack(itemKey.itemID) == 1
  local out = {}
  for i = 1, n do
    local r = C.GetItemSearchResultInfo(itemKey, i)
    if type(r) == "table" and r.buyoutAmount and r.buyoutAmount > 0 and not r.containsOwnerItem then
      local q = math.max(1, r.quantity or 1)
      if single then
        out[#out + 1] = { r.buyoutAmount, q, r.buyoutAmount }
      else
        out[#out + 1] = { math.ceil(r.buyoutAmount / q), q, r.buyoutAmount }
      end
    end
  end
  L.Calibrate(itemKey.itemID, out)
  L.SetListings(itemKey.itemID, out)
end

local function readCommodity(itemID)
  if not enabled() then return end
  local C = C_AuctionHouse
  if not (itemID and C and C.GetNumCommoditySearchResults) then return end
  local n = C.GetNumCommoditySearchResults(itemID) or 0
  if n == 0 then return end
  local out = {}
  for i = 1, n do
    local r = C.GetCommoditySearchResultInfo(itemID, i)
    if type(r) == "table" and r.unitPrice and r.unitPrice > 0 and not r.containsOwnerItem then
      local q = math.max(1, r.quantity or 1)
      out[#out + 1] = { r.unitPrice, q, r.unitPrice * q }
    end
  end
  L.SetListings(itemID, out)
end

-- les événements arrivent en rafale : une lecture au plus toutes les 0,2 s
local pendingBrowse
local function queueBrowse()
  if pendingBrowse then return end
  pendingBrowse = true
  C_Timer.After(0.2, function() pendingBrowse = false; readBrowse() end)
end

FP.On("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", queueBrowse)
FP.On("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", queueBrowse)
FP.On("ITEM_SEARCH_RESULTS_UPDATED", readItemSearch)
FP.On("ITEM_SEARCH_RESULTS_ADDED", readItemSearch)
FP.On("COMMODITY_SEARCH_RESULTS_UPDATED", readCommodity)
FP.On("COMMODITY_SEARCH_RESULTS_ADDED", readCommodity)
FP.On("AUCTION_HOUSE_SHOW", function() L.count = 0; wipe(browseSeen) end)
FP.On("AUCTION_HOUSE_CLOSED", function() want = nil end)

-- diagnostic : /fp direct test (HV ouvert, après une recherche)
function L.Debug()
  local C = C_AuctionHouse
  FP.Print(string.format("mise à jour en direct : %s, lecture de la liste : %s, %d objet(s) mis à jour.",
    enabled() and "activée" or "désactivée",
    FP.db.browseMode == "unit" and "prix unitaires" or FP.db.browseMode == "lot" and "prix des lots" or "pas encore calibrée",
    L.count))
  local ok, res = pcall(C.GetBrowseResults)
  if not ok or type(res) ~= "table" or #res == 0 then FP.Print("aucune liste de résultats à l'écran."); return end
  for i = 1, math.min(5, #res) do
    local r = res[i]
    local id = r.itemKey and r.itemKey.itemID
    FP.Print(string.format("  %s : minPrice %s, quantité %s, pile max %s%s", (FP.ItemInfo(id)) or tostring(id),
      FP.Money(r.minPrice), tostring(r.totalQuantity), tostring(id and maxStack(id)), r.containsOwnerItem and " (ta vente)" or ""))
  end
end
