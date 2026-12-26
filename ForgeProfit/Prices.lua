-- ForgeProfit : prix (scan complet de l'HV, prix marchands) et calcul de rentabilité
local _, FP = ...
local P = {}
FP.Prices = P

local COOLDOWN = 900  -- un scan complet toutes les 15 min, pour tous les addons ensemble
local BATCH = 1000    -- ventes lues par image (évite les freezes)
local KEEP = 60       -- ventes les moins chères gardées par composant / produit suivi

-- prix du dernier scan d'un HV : side = "home" (HV de faction) ou "neutral" (HV neutre des gobelins)
function P.Data(side)
  return FP.db and FP.db.prices[FP.AHKey(side or "home")] or nil
end

-- date du prix connu d'un objet sur un HV : mise à jour en direct (recherche) ou dernier scan complet
function P.PriceAge(id, side)
  local d = P.Data(side)
  if not d then return nil end
  return d.seen and d.seen[id] or d.t, d.seen and d.seen[id] and "recherche" or "scan"
end

-- HV où l'on achète les composants (réglage « Achat ») et où l'on revend (réglage « Vente »)
local SIDES = { home = { "home" }, neutral = { "neutral" }, best = { "home", "neutral" } }
function P.BuySides() return SIDES[FP.db.settings.buyAH] or SIDES.best end
-- HV de revente envisagés : "best" = les deux, on garde celui qui rapporte le plus net (prix - taxe)
function P.SellSides() return SIDES[FP.db.settings.sellAH] or SIDES.best end

-- ventes connues d'un objet sur les HV d'achat, les moins chères d'abord : { {prix/u, qté, side}, ... }, prix min
local function buyListings(id)
  local out, min = {}, nil
  local sides = P.BuySides()
  for _, side in ipairs(sides) do
    local d = P.Data(side)
    local l = d and d.list and d.list[id]
    if l then for i = 1, #l - 1, 2 do out[#out + 1] = { l[i], l[i + 1], side } end end
    local m = d and d.min and d.min[id]
    if m and (not min or m < min) then min = m end
  end
  if #sides > 1 then table.sort(out, function(a, b) return a[1] < b[1] end) end
  return out, min
end

-- tous les objets qui nous intéressent (composants + produits de toutes les recettes mémorisées)
local function interestSet()
  local set = {}
  for _, profs in pairs(FP.db.recipes) do
    for _, recipes in pairs(profs) do
      for _, r in pairs(recipes) do
        if r.item then set[r.item] = true end
        for _, e in ipairs(r.r) do set[e[1]] = true end
      end
    end
  end
  return set
end

-- Scan ---------------------------------------------------------------------------------------------------------------
local state, token, progress, lastDone = "idle", 0, 0, -100
P.onState = nil -- rappel de l'interface

local function setState(s, p)
  state, progress = s, p or 0
  if P.onState then P.onState(state, progress) end
end
function P.State() return state, progress end

-- dernier scan complet connu (le nôtre, ou celui d'Auctioneer / OneForAll)
function P.LastReplicate()
  local last = FP.db.lastReplicate or 0
  if type(OneForAllDB) == "table" and tonumber(OneForAllDB.ahScanLast) then last = math.max(last, OneForAllDB.ahScanLast) end
  if type(AucAdvancedData) == "table" and tonumber(AucAdvancedData.ForeverReplicateRequested) then
    last = math.max(last, AucAdvancedData.ForeverReplicateRequested)
  end
  return last
end
function P.CooldownLeft() return math.max(0, COOLDOWN - (time() - P.LastReplicate())) end

local function readScan()
  local A = C_AuctionHouse
  if not (A and A.GetNumReplicateItems and A.GetReplicateItemInfo) then return end
  token = token + 1
  local my, total = token, A.GetNumReplicateItems() or 0
  if total == 0 then setState("idle"); return end
  local side = FP.CurrentAH() -- l'HV ouvert : celui de la faction ou l'HV neutre
  P.scanSide = side
  local want = interestSet()
  local me = UnitName("player")
  local min, num, lists = {}, {}, {}
  setState("reading", 0)

  local function finish()
    if my ~= token then return end
    local list = {}
    for id, l in pairs(lists) do
      table.sort(l, function(a, b) return a[1] < b[1] end)
      local flat = {}
      for k = 1, math.min(#l, KEEP) do flat[#flat + 1] = l[k][1]; flat[#flat + 1] = l[k][2] end
      list[id] = flat
    end
    FP.db.prices[FP.AHKey(side)] = { t = time(), total = total, min = min, num = num, list = list }
    lastDone = GetTime()
    setState("idle")
    FP.Print(string.format("scan de l'%s terminé : %d ventes lues.", FP.AHName(side), total))
    FP.UI.Refresh()
  end

  local function part(first)
    if my ~= token then return end
    local last = math.min(first + BATCH, total) - 1
    for i = first, last do
      -- name, texture, count, quality, usable, level, levelType, minBid, minIncrement, buyout, bid, highBidder,
      -- bidder, owner, ownerFull, saleStatus, itemID, hasAllInfo
      local _, _, count, _, _, _, _, _, _, buyout, _, _, _, owner, _, _, id = A.GetReplicateItemInfo(i)
      if id and buyout and buyout > 0 and owner ~= me then
        local n = math.max(1, count or 1)
        local unit = math.ceil(buyout / n)
        if not min[id] or unit < min[id] then min[id] = unit end
        num[id] = (num[id] or 0) + 1
        if want[id] then
          local l = lists[id]
          if not l then l = {}; lists[id] = l end
          l[#l + 1] = { unit, n }
        end
      end
    end
    setState("reading", math.floor((last + 1) / total * 100))
    if last + 1 < total then C_Timer.After(0, function() part(last + 1) end) else finish() end
  end
  part(0)
end

function P.Start()
  local A = C_AuctionHouse
  if not (A and A.ReplicateItems) then FP.Print("scan complet indisponible sur ce client."); return end
  if not (AuctionHouseFrame and AuctionHouseFrame:IsShown()) then FP.Print("ouvre d'abord l'Hôtel des ventes."); return end
  if state ~= "idle" then return end
  local left = P.CooldownLeft()
  if left > 0 then
    -- un autre scan (le nôtre ou celui d'un autre addon) a eu lieu : on relit ce que le client a déjà reçu
    if (A.GetNumReplicateItems() or 0) > 0 then
      FP.Print("scan récent déjà disponible, lecture…")
      readScan()
    else
      FP.Print(string.format("Blizzard n'autorise qu'un scan complet toutes les 15 min. Réessaie dans %d min.", math.ceil(left / 60)))
    end
    return
  end
  FP.db.lastReplicate = time()
  setState("waiting")
  A.ReplicateItems()
  local my = token
  C_Timer.After(60, function()
    if state ~= "waiting" or my ~= token then return end
    if (A.GetNumReplicateItems() or 0) > 0 then readScan()
    else
      setState("idle")
      FP.Print("l'HV n'a pas répondu (un autre addon a peut-être scanné il y a moins de 15 min).")
    end
  end)
end

pcall(FP.On, "REPLICATE_ITEM_LIST_UPDATE", function()
  -- notre scan, ou celui d'un autre addon (Auctioneer, OneForAll) : on le lit aussi
  if not (AuctionHouseFrame and AuctionHouseFrame:IsShown()) then return end
  if state == "reading" or (state == "idle" and GetTime() - lastDone < 10) then return end
  readScan()
end)
FP.On("AUCTION_HOUSE_SHOW", function() FP.UI.AttachAHButton() end)
FP.On("AUCTION_HOUSE_CLOSED", function()
  if state ~= "idle" then token = token + 1; setState("idle") end
end)

-- Prix marchands (appris en ouvrant un marchand) ---------------------------------------------------------------------
local function learnMerchant()
  local n = GetMerchantNumItems and GetMerchantNumItems() or 0
  local learned = 0
  for i = 1, n do
    local price, qty, avail, ext
    if C_MerchantFrame and C_MerchantFrame.GetItemInfo then
      local info = C_MerchantFrame.GetItemInfo(i)
      if info then price, qty, avail, ext = info.price, info.stackCount, info.numAvailable, info.hasExtendedCost end
    elseif GetMerchantItemInfo then
      local _
      _, _, price, qty, avail = GetMerchantItemInfo(i)
    end
    local id = FP.ItemID(GetMerchantItemLink(i))
    -- seulement les objets en stock illimité, payés en or
    if id and price and price > 0 and avail == -1 and not ext then
      local unit = price / math.max(1, qty or 1)
      if FP.db.vendor[id] ~= unit then learned = learned + 1 end
      FP.db.vendor[id] = unit
    end
  end
  if learned > 0 then FP.UI.Refresh() end
end
FP.On("MERCHANT_SHOW", function() C_Timer.After(0.5, learnMerchant) end)

-- Calculs ------------------------------------------------------------------------------------------------------------
-- Prix d'achat chez un marchand : appris en ouvrant un marchand / saisi (/fp prix), sinon base d'Informant
local informantCache = {}
function P.VendorPrice(id)
  local v = FP.db.vendor[id]
  if v then return v, "learned" end
  local I = Informant
  if not (I and I.getItemVendorInfo) then return nil end
  local c = informantCache[id]
  if c == nil then
    c = false
    local _, link = FP.ItemInfo(id)
    local ok, vendored, limited, cost = pcall(I.getItemVendorInfo, link or ("item:" .. id))
    if ok and vendored and not limited and type(cost) == "number" and cost > 0 then c = cost end
    informantCache[id] = c
  end
  if c then return c, "informant" end
  return nil
end

-- Recettes du personnage qui produisent un objet (pour « fabriquer plutôt qu'acheter »)
local producers
function P.Invalidate() producers = nil; wipe(informantCache) end
local function getProducers()
  if producers then return producers end
  producers = {}
  for prof, recipes in pairs(FP.CharRecipes()) do
    for _, r in pairs(recipes) do
      if r.item then producers[r.item] = producers[r.item] or { r = r, prof = prof } end
    end
  end
  return producers
end
function P.Producer(id) local p = getProducers()[id]; return p and p.r, p and p.prof end

-- prix unitaire le plus bas connu (HV, marchand ou fabrication), pour les composants des sous-recettes
local craftUnit
local function bestUnit(id, depth, visiting)
  local best = P.VendorPrice(id)
  local _, ah = buyListings(id)
  if ah and (not best or ah < best) then best = ah end
  local c = craftUnit(id, depth, visiting)
  if c and (not best or c < best) then best = c end
  return best
end
-- coût de fabrication d'une unité avec ses propres recettes (3 niveaux maximum)
craftUnit = function(id, depth, visiting)
  depth = depth or 0
  if depth > 3 then return nil end
  local r = P.Producer(id)
  if not r then return nil end
  visiting = visiting or {}
  if visiting[id] then return nil end
  visiting[id] = true
  local total = 0
  for _, e in ipairs(r.r) do
    local u = bestUnit(e[1], depth + 1, visiting)
    if not u then visiting[id] = nil; return nil end
    total = total + u * e[2]
  end
  visiting[id] = nil
  return total / math.max(1, r.made or 1)
end
P.CraftUnit = craftUnit

-- Coût d'achat de qty unités sur le marché : ventes les moins chères d'abord, le marchand dès qu'il est moins cher.
-- Retourne total, prix moyen/u, source ("ah" | "vendor" | "mix"), short (pas assez en vente),
-- where (HV utilisé(s) : "home" | "neutral" | "both")
local function marketCost(id, qty)
  local v = P.VendorPrice(id)
  local list, ahMin = buyListings(id)
  if v and (not ahMin or v <= ahMin) then return v * qty, v, "vendor", false end
  if #list > 0 then
    local left, total, lastP, where = qty, 0, nil, nil
    for _, l in ipairs(list) do
      local p, c = l[1], l[2]
      if v and p >= v then break end
      local take = math.min(left, c)
      total = total + take * p
      left = left - take
      lastP = p
      where = (where == nil or where == l[3]) and l[3] or "both"
      if left <= 0 then break end
    end
    local src, short = "ah", false
    if left > 0 then
      if v then total = total + left * v; src = "mix"
      else total = total + left * (lastP or ahMin); short = true end
    end
    return total, total / qty, src, short, where
  end
  if ahMin then return ahMin * qty, ahMin, "ah", false, P.BuySides()[1] end
  return nil
end

-- Coût de qty unités : le marché, ou la fabrication si elle revient moins cher
function P.CostFor(id, qty)
  if qty <= 0 then return 0, nil, nil, false end
  local total, unit, src, short, where = marketCost(id, qty)
  local cu = craftUnit(id, 1)
  if cu and (not total or short or cu * qty < total) then return cu * qty, cu, "craft", false end
  return total, unit, src, short, where
end

-- Ventes entières à acheter pour couvrir qty unités : { {prix/u, quantité, side}, ... }, unités couvertes
function P.Stacks(id, qty)
  local out, got = {}, 0
  if qty <= 0 then return out, 0 end
  for _, l in ipairs((buyListings(id))) do
    if got >= qty then break end
    out[#out + 1] = l
    got = got + l[2]
  end
  return out, got
end

-- Prix de revente conseillé (le moins cher des autres, moins le sous-cut) et nombre de ventes concurrentes
function P.SellUnit(id, side)
  if not id then return nil, 0 end
  local d = P.Data(side)
  local m = d and d.min and d.min[id]
  local n = d and d.num and d.num[id] or 0
  if not m then return nil, n end
  return math.max(1, m - (FP.db.settings.undercut or 0)), n
end

-- Prix de vente fixé à la main pour une recette (tarif d'un enchantement, objet absent de l'HV...)
function P.ManualPrice(r) return FP.db.manualSell[r.name] end
function P.SetManualPrice(r, c) FP.db.manualSell[r.name] = (c and c > 0) and c or nil end

-- Évaluation complète d'une recette pour qty fabrications
function P.Evaluate(r, qty)
  qty = math.max(1, qty or 1)
  local o = { qty = qty, cost = 0, outlay = 0, reag = {}, missing = false, short = false }
  for _, e in ipairs(r.r) do
    local id, n = e[1], e[2]
    local need = n * qty
    local have = FP.ItemCount(id)
    local toBuy = math.max(0, need - have)
    local total, unit, src, short, where = P.CostFor(id, need)
    local buy = 0
    if toBuy > 0 then buy = P.CostFor(id, toBuy) end
    if total then o.cost = o.cost + total else o.missing = true end
    if buy then o.outlay = o.outlay + buy end
    if short then o.short = true end
    o.reag[#o.reag + 1] = {
      id = id, name = e[3], need = need, have = have, toBuy = toBuy,
      unit = unit, total = total, buy = buy, src = src, short = short, where = where,
    }
  end
  o.made = (r.made or 1) * qty
  o.enchant = r.enchant
  o.onSale = 0
  local manual = P.ManualPrice(r)
  if r.item then
    local _, _, _, vend = FP.ItemInfo(r.item)
    o.vendorUnit = (vend and vend > 0) and vend or nil
    -- une offre de revente par HV envisagé ; on garde la meilleure (net le plus élevé)
    o.quotes = {}
    local best
    for _, side in ipairs(P.SellSides()) do
      local unit, onSale = P.SellUnit(r.item, side)
      if manual then unit = manual end
      if unit then
        local gross = unit * o.made
        local fee = math.floor(gross * FP.AHCut(side) + 0.5)
        local q = { side = side, unit = unit, gross = gross, fee = fee, net = gross - fee, onSale = onSale or 0 }
        o.quotes[#o.quotes + 1] = q
        if not best or q.net > best.net then best = q end
      end
    end
    if best then
      o.sellAH, o.sellUnit, o.sellSrc = best.side, best.unit, manual and "manual" or "ah"
      o.gross, o.fee, o.net, o.onSale = best.gross, best.fee, best.net, best.onSale
    elseif o.vendorUnit then
      o.sellUnit, o.sellSrc = o.vendorUnit, "vendor"
      o.gross = o.vendorUnit * o.made
      o.fee = 0
      o.net = o.gross
    end
  elseif manual then
    -- enchantement vendu comme un service : pas de taxe de l'HV
    o.sellUnit, o.sellSrc = manual, "manual"
    o.gross, o.fee = manual * qty, 0
    o.net = o.gross
  end
  if o.net and not o.missing then
    o.profit = o.net - o.cost
    o.margin = o.cost > 0 and (o.profit / o.cost * 100) or nil
  end
  return o
end

-- valeur de marché Auctioneer, si installé (indicatif)
function P.MarketValue(id)
  if not id or not (AucAdvanced and AucAdvanced.API and AucAdvanced.API.GetMarketValue) then return nil end
  local _, link = FP.ItemInfo(id)
  if not link then return nil end
  local ok, mv = pcall(AucAdvanced.API.GetMarketValue, link)
  return (ok and type(mv) == "number" and mv > 0) and mv or nil
end
