-- ForgeProfit : interface (liste des recettes triée par bénéfice + détail / liste de courses)
local _, FP = ...
local UI = {}
FP.UI = UI

local ROW_H, LIST_ROWS = 18, 14
local LIST_H = ROW_H * LIST_ROWS
local LIST_TOP = 152
local MAX_REAG = 6
local REAG_H = 16

local COLS = {
  { k = "name",   t = "Recette",       w = 200, j = "LEFT" },
  { k = "cost",   t = "Coût",          w = 88 },
  { k = "sell",   t = "Revente nette", w = 88 },
  { k = "profit", t = "Bénéfice",      w = 88 },
  { k = "margin", t = "Marge",         w = 50 },
  { k = "onSale", t = "En vente",      w = 50 },
  { k = "where",  t = "Vendre à",      w = 66 },
}
local REAG_COLS = {
  { t = "Composant",  w = 205, j = "LEFT" },
  { t = "Requis",     w = 50 },
  { t = "Possédé",    w = 55 },
  { t = "À acheter",  w = 60 },
  { t = "Prix / u",   w = 85 },
  { t = "Coût achat", w = 90 },
  { t = "Source",     w = 70 },
}
local SRC = { ah = "HV", vendor = "Marchand", mix = "HV + March.", craft = "|cff66ccffFabriqué|r" }
local ALL = "Tous les métiers"

-- nom court d'un HV pour les colonnes : "Alliance" / "Horde" / "Neutre"
local function shortAH(side)
  if side == "neutral" then return "Neutre" end
  return select(2, UnitFactionGroup("player")) or "Faction"
end
-- où revendre une recette évaluée (texte court)
local function sellWhere(o)
  if o.sellSrc == "vendor" then return "Marchand" end
  if o.enchant then return "Service" end
  return o.sellAH and shortAH(o.sellAH) or nil
end
-- où acheter les composants d'une recette évaluée (texte)
local function buyWhere(o)
  local seen, list = {}, {}
  local function add(w) if w and not seen[w] then seen[w] = true; list[#list + 1] = w end end
  for _, e in ipairs(o.reag) do
    if e.toBuy > 0 then
      if e.src == "craft" then add("fabrication")
      elseif e.src == "vendor" then add("marchand")
      else
        add((e.where == "both" and "les 2 HV") or (e.where == "neutral" and "HV neutre") or (e.where and FP.AHName("home")))
        if e.src == "mix" then add("marchand") end
      end
    end
  end
  return #list > 0 and table.concat(list, ", ") or "rien à acheter"
end

local frame, content, detail
local rows, list = {}, {}
local sortKey, sortDesc = "profit", true
local selected, currentProf
local search = "" -- texte de la recherche de plan (déjà replié par FP.Fold)
local qty = 1

-- Aides ---------------------------------------------------------------------------------------------------------------
local function colored(id, name)
  local n, _, q = FP.ItemInfo(id)
  name = n or name or ("objet " .. tostring(id))
  local c = q and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
  return c and c.hex and (c.hex .. name .. "|r") or name
end

local function professions()
  local t = {}
  for k in pairs(FP.CharRecipes()) do t[#t + 1] = k end
  table.sort(t)
  if #t > 1 then table.insert(t, 1, ALL) end
  return t
end

local function pickProf()
  local recipes = FP.CharRecipes()
  if currentProf == ALL or (currentProf and recipes[currentProf]) then return end
  local last = FP.db.lastProf[FP.CharKey()]
  if last and recipes[last] then currentProf = last; return end
  currentProf = recipes["Forge"] and "Forge" or professions()[1]
end

function UI.SearchAH(id, fallbackName)
  local name = FP.ItemInfo(id) or fallbackName
  local ah = AuctionHouseFrame
  if not (ah and ah:IsShown()) then FP.Print("ouvre l'HV pour chercher", name or "?"); return end
  local bar = ah.SearchBar
  if bar and bar.SearchBox and name then
    if ah.SetDisplayMode and AuctionHouseFrameDisplayMode and AuctionHouseFrameDisplayMode.Buy then
      pcall(ah.SetDisplayMode, ah, AuctionHouseFrameDisplayMode.Buy)
    end
    bar.SearchBox:SetText(name)
    if bar.StartSearch then pcall(bar.StartSearch, bar) end
  end
  if id and FP.Live then FP.Live.Want(id) end -- lecture directe des ventes de cet objet
end

local function text(parent, template, x, y, w, justify)
  local fs = parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlightSmall")
  fs:SetPoint("TOPLEFT", x, y)
  if w then fs:SetWidth(w) end
  fs:SetJustifyH(justify or "LEFT")
  if fs.SetWordWrap then fs:SetWordWrap(false) end
  return fs
end

-- Liste ---------------------------------------------------------------------------------------------------------------
local function build()
  wipe(list)
  pickProf()
  if not currentProf then return end
  -- une recherche porte sur tous les métiers et montre aussi les plans non rentables
  local q = search ~= "" and search or nil
  for prof, recipes in pairs(FP.CharRecipes()) do
    if q or currentProf == ALL or prof == currentProf then
      for _, r in pairs(recipes) do
        local hit = not q or FP.Fold(r.name):find(q, 1, true)
          or (r.item and FP.Fold((FP.ItemInfo(r.item))):find(q, 1, true))
        local o = hit and FP.Prices.Evaluate(r, 1)
        if hit and (q or not FP.db.settings.onlyProfit or (o.profit and o.profit > 0)) then
          list[#list + 1] = {
            r = r, o = o, name = r.name, prof = prof, key = prof .. "\001" .. r.name,
            cost = (not o.missing) and o.cost or nil,
            sell = o.net, profit = o.profit, margin = o.margin, onSale = o.onSale, where = sellWhere(o),
          }
        end
      end
    end
  end
  table.sort(list, function(a, b)
    local x, y = a[sortKey], b[sortKey]
    if x == nil and y == nil then return a.name < b.name end
    if x == nil then return false end
    if y == nil then return true end
    if x == y then return a.name < b.name end
    if sortDesc then return x > y end
    return x < y
  end)
end

local function rowTooltip(self)
  local e = self.entry
  if not e then return end
  GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
  local _, link = FP.ItemInfo(e.r.item)
  if link then GameTooltip:SetHyperlink(link) else GameTooltip:AddLine(e.name) end
  local o = e.o
  GameTooltip:AddLine(e.prof .. (o.enchant and " — enchantement (service)" or ""), 0.6, 0.8, 1)
  GameTooltip:AddLine(" ")
  GameTooltip:AddDoubleLine("Coût des composants", FP.Money(not o.missing and o.cost or nil), 1, 0.82, 0, 1, 1, 1)
  if o.net then
    local label = (o.sellSrc == "vendor" and "Revente (marchand)") or (o.sellSrc == "manual" and "Prix fixé (net)")
      or "Revente nette (après taxe)"
    GameTooltip:AddDoubleLine(label, FP.Money(o.net), 1, 0.82, 0, 1, 1, 1)
  elseif o.enchant then
    GameTooltip:AddLine("Fixe ton tarif dans le détail (« Prix fixé ») pour voir le bénéfice.", 0.8, 0.8, 0.8, true)
  end
  GameTooltip:AddDoubleLine("Bénéfice", FP.Money(o.profit, true), 1, 0.82, 0, 1, 1, 1)
  GameTooltip:AddDoubleLine("Acheter", buyWhere(o), 1, 0.82, 0, 1, 1, 1)
  if e.where then GameTooltip:AddDoubleLine("Vendre à", e.where == "Neutre" and "HV neutre" or e.where, 1, 0.82, 0, 1, 1, 1) end
  if o.missing then GameTooltip:AddLine("Un composant n'a aucun prix connu (scanne l'HV ou visite un marchand).", 1, 0.4, 0.4, true) end
  if o.short then GameTooltip:AddLine("! Pas assez de composants en vente pour cette quantité.", 1, 0.5, 0, true) end
  GameTooltip:AddLine("Clic gauche : détail — clic droit : chercher à l'HV", 0.6, 0.6, 0.6)
  GameTooltip:Show()
end

local function makeRow(i)
  local b = CreateFrame("Button", nil, content)
  b:SetSize(635, ROW_H)
  b:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  local hl = b:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints(); hl:SetColorTexture(1, 1, 1, 0.08)
  b.sel = b:CreateTexture(nil, "BACKGROUND")
  b.sel:SetAllPoints(); b.sel:SetColorTexture(1, 0.82, 0, 0.18); b.sel:Hide()
  b.cells = {}
  local x = 4
  for c, col in ipairs(COLS) do
    local fs = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetPoint("LEFT", x, 0)
    fs:SetWidth(col.w - 8)
    fs:SetJustifyH(col.j or "RIGHT")
    if fs.SetWordWrap then fs:SetWordWrap(false) end
    b.cells[c] = fs
    x = x + col.w
  end
  b:SetScript("OnClick", function(self, button)
    if not self.entry then return end
    if button == "RightButton" then UI.SearchAH(self.entry.r.item, self.entry.r.name)
    else selected = self.entry.key; UI.Refresh() end
  end)
  b:SetScript("OnEnter", rowTooltip)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  rows[i] = b
  return b
end

local function fillRow(b, e)
  b.entry = e
  local o = e.o
  local c = b.cells
  local name = e.r.item and colored(e.r.item, e.name) or ("|cff9999ff" .. e.name .. "|r")
  c[1]:SetText(name .. ((e.r.made or 1) > 1 and string.format(" |cffaaaaaax%g|r", e.r.made) or ""))
  c[2]:SetText(o.missing and "|cffff4040?|r" or (FP.Money(o.cost) .. (o.short and " |cffff8000!|r" or "")))
  local tag = (o.sellSrc == "vendor" and " |cffaaaaaa(M)|r") or (o.sellSrc == "manual" and " |cffaaaaaa(fixé)|r") or ""
  c[3]:SetText(o.net and (FP.Money(o.net) .. tag) or (o.enchant and "|cff808080à fixer|r" or "|cff808080—|r"))
  c[4]:SetText(FP.Money(o.profit, true))
  c[5]:SetText(o.margin and string.format("%s%d %%|r", o.margin >= 0 and "|cff40ff40" or "|cffff4040", math.floor(o.margin + 0.5)) or "")
  c[6]:SetText(o.onSale > 0 and tostring(o.onSale) or "|cff8080800|r")
  local w = e.where
  c[7]:SetText(w and (o.sellAH == "neutral" and o.sellSrc ~= "vendor" and ("|cffffcc66" .. w .. "|r") or w) or "|cff808080—|r")
  b.sel:SetShown(selected == e.key)
  b:Show()
end

-- Détail ----------------------------------------------------------------------------------------------------------------
local function reagTooltip(self)
  local e = self.reag
  if not e then return end
  GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
  local _, link = FP.ItemInfo(e.id)
  if link then GameTooltip:SetHyperlink(link) else GameTooltip:AddLine(e.name or "?") end
  GameTooltip:AddLine(" ")
  if e.toBuy <= 0 then
    GameTooltip:AddLine("Tu en as assez dans tes sacs / ta banque.", 0.4, 1, 0.4)
  elseif e.src == "vendor" then
    GameTooltip:AddLine(string.format("Acheter %d chez un marchand à %s l'unité.", e.toBuy, FP.Money(e.unit)), 1, 1, 1, true)
  elseif e.src == "craft" then
    local sub, prof = FP.Prices.Producer(e.id)
    GameTooltip:AddLine(string.format("Moins cher à fabriquer (%s : %s) :", prof or "?", sub and sub.name or "?"), 0.4, 0.8, 1, true)
    if sub then
      local per = math.ceil(e.toBuy / math.max(1, sub.made or 1))
      for _, s in ipairs(sub.r) do
        local u = FP.Prices.CostFor(s[1], s[2] * per)
        GameTooltip:AddDoubleLine(string.format("  %d × %s", s[2] * per, FP.ItemInfo(s[1]) or s[3] or "?"), FP.Money(u), 1, 1, 1, 1, 1, 1)
      end
    end
  else
    local stacks, got = FP.Prices.Stacks(e.id, e.toBuy)
    if #stacks > 0 then
      GameTooltip:AddLine("Liste de courses (ventes les moins chères) :", 1, 0.82, 0)
      local paid = 0
      for _, s in ipairs(stacks) do
        local where = #FP.Prices.BuySides() > 1 and (" |cffaaaaaa(" .. FP.AHName(s[3]) .. ")|r") or ""
        GameTooltip:AddDoubleLine(string.format("  lot de %d%s", s[2], where), FP.Money(s[1]) .. " / u", 1, 1, 1, 1, 1, 1)
        paid = paid + s[1] * s[2]
      end
      GameTooltip:AddDoubleLine(string.format("Total pour %d unités", got), FP.Money(paid), 1, 0.82, 0, 1, 1, 1)
      if got < e.toBuy then GameTooltip:AddLine("! Pas assez en vente lors du dernier scan.", 1, 0.5, 0) end
      if got > e.toBuy then GameTooltip:AddLine(string.format("(%d en trop : les ventes s'achètent par lot entier)", got - e.toBuy), 0.7, 0.7, 0.7) end
    else
      GameTooltip:AddLine("Aucune vente connue. Scanne l'HV, ou indique un prix marchand :", 1, 0.5, 0.5, true)
      GameTooltip:AddLine("/fp prix [objet] 25s", 0.7, 0.7, 0.7)
    end
  end
  -- fraîcheur des prix de cet objet, par HV d'achat
  for _, side in ipairs(FP.Prices.BuySides()) do
    local t, how = FP.Prices.PriceAge(e.id, side)
    if t then
      GameTooltip:AddLine(string.format("Prix %s : %s (%s)", FP.AHName(side), FP.Ago(t), how), 0.6, 0.6, 0.6)
    end
  end
  GameTooltip:AddLine("Clic : chercher à l'HV et mettre son prix à jour", 0.6, 0.6, 0.6)
  GameTooltip:Show()
end

local function buildDetail(top)
  detail = CreateFrame("Frame", nil, frame)
  detail:SetPoint("TOPLEFT", 14, -top)
  detail:SetPoint("BOTTOMRIGHT", -14, 10)

  detail.empty = text(detail, "GameFontDisable", 0, -8, 640)
  detail.empty:SetText("Sélectionne une recette pour voir le détail et la liste de courses.")

  detail.body = CreateFrame("Frame", nil, detail)
  detail.body:SetAllPoints()
  local B = detail.body

  B.title = text(B, "GameFontNormalLarge", 0, 0, 310)
  -- clic sur le produit : recherche à l'HV + lecture directe de ses ventes
  local tb = CreateFrame("Button", nil, B)
  tb:SetPoint("TOPLEFT", B.title, "TOPLEFT", -2, 2)
  tb:SetPoint("BOTTOMRIGHT", B.title, "BOTTOMRIGHT", 2, -2)
  local thl = tb:CreateTexture(nil, "HIGHLIGHT")
  thl:SetAllPoints(); thl:SetColorTexture(1, 1, 1, 0.08)
  tb:SetScript("OnClick", function()
    local r = B.recipe
    if r and r.item then UI.SearchAH(r.item, r.name) end
  end)
  tb:SetScript("OnEnter", function(self)
    local r = B.recipe
    if not (r and r.item) then return end
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
    local _, link = FP.ItemInfo(r.item)
    if link then GameTooltip:SetHyperlink(link) else GameTooltip:AddLine(r.name) end
    GameTooltip:AddLine("Clic : chercher à l'HV et mettre son prix à jour", 0.6, 0.6, 0.6)
    GameTooltip:Show()
  end)
  tb:SetScript("OnLeave", function() GameTooltip:Hide() end)
  B.titleBtn = tb

  -- prix de vente fixé à la main (tarif d'un enchantement, objet absent de l'HV...) ; vide = prix de l'HV
  B.manualLabel = text(B, "GameFontNormal", 312, -2, 88, "RIGHT")
  B.manualLabel:SetText("Prix fixé :")
  local mp = CreateFrame("EditBox", nil, B, "InputBoxTemplate")
  mp:SetSize(70, 20)
  mp:SetPoint("TOPLEFT", 410, 0)
  mp:SetAutoFocus(false)
  mp:SetMaxLetters(12)
  local function applyManual(self)
    self:ClearFocus()
    if not B.recipe then return end
    local txt = self:GetText():match("^%s*(.-)%s*$")
    local c = txt ~= "" and FP.ParseMoney(txt) or nil
    if txt ~= "" and not c then FP.Print("montant invalide (ex. 2g50s, 35s, 1.5)") end
    FP.Prices.SetManualPrice(B.recipe, c)
    UI.Refresh()
  end
  mp:SetScript("OnEnterPressed", applyManual)
  mp:SetScript("OnEditFocusLost", applyManual)
  mp:SetScript("OnEscapePressed", mp.ClearFocus)
  mp:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine("Prix de vente fixé")
    GameTooltip:AddLine("Ton tarif pour un enchantement, ou un prix de revente pour un objet absent de l'HV. Exemples : 2g50s, 35s, 1.5 (= 1 po 50). Laisse vide pour reprendre le prix de l'HV.", 1, 1, 1, true)
    GameTooltip:Show()
  end)
  mp:SetScript("OnLeave", function() GameTooltip:Hide() end)
  B.manual = mp

  B.qtyLabel = text(B, "GameFontNormal", 486, -2, 94, "RIGHT")
  B.qtyLabel:SetText("Quantité :")
  local eb = CreateFrame("EditBox", nil, B, "InputBoxTemplate")
  eb:SetSize(44, 20)
  eb:SetPoint("TOPLEFT", 590, 0)
  eb:SetAutoFocus(false)
  eb:SetNumeric(true)
  eb:SetMaxLetters(3)
  eb:SetText("1")
  eb:SetScript("OnTextChanged", function(self, user)
    if not user then return end
    qty = math.max(1, tonumber(self:GetText()) or 1)
    UI.RefreshDetail()
  end)
  eb:SetScript("OnEnterPressed", eb.ClearFocus)
  eb:SetScript("OnEscapePressed", eb.ClearFocus)
  B.qty = eb

  local x = 4
  for _, col in ipairs(REAG_COLS) do
    local fs = text(B, "GameFontNormalSmall", x, -28, col.w - 8, col.j or "RIGHT")
    fs:SetText(col.t)
    x = x + col.w
  end

  B.reag = {}
  for i = 1, MAX_REAG do
    local b = CreateFrame("Button", nil, B)
    b:SetSize(615, REAG_H)
    b:SetPoint("TOPLEFT", 0, -42 - (i - 1) * REAG_H)
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints(); hl:SetColorTexture(1, 1, 1, 0.08)
    b.cells = {}
    local cx = 4
    for c, col in ipairs(REAG_COLS) do
      local fs = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
      fs:SetPoint("LEFT", cx, 0)
      fs:SetWidth(col.w - 8)
      fs:SetJustifyH(col.j or "RIGHT")
      if fs.SetWordWrap then fs:SetWordWrap(false) end
      b.cells[c] = fs
      cx = cx + col.w
    end
    b:SetScript("OnClick", function(self) if self.reag then UI.SearchAH(self.reag.id, self.reag.name) end end)
    b:SetScript("OnEnter", reagTooltip)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    B.reag[i] = b
  end

  local sy = -46 - MAX_REAG * REAG_H
  B.sum1 = text(B, "GameFontHighlight", 4, sy, 640)
  B.sum2 = text(B, "GameFontHighlight", 4, sy - 16, 640)
  B.sum3 = text(B, "GameFontHighlight", 4, sy - 32, 640)
  B.sum4 = text(B, "GameFontDisableSmall", 4, sy - 50, 640)
end

function UI.RefreshDetail()
  if not detail then return end
  local r
  if selected then
    local prof, name = selected:match("^(.-)\001(.*)$")
    local recipes = prof and FP.CharRecipes()[prof]
    r = recipes and recipes[name]
  end
  detail.body.recipe = r
  detail.empty:SetShown(not r)
  detail.body:SetShown(r and true or false)
  if not r then return end
  local B = detail.body
  local o = FP.Prices.Evaluate(r, qty)
  if r.item then
    B.title:SetText(colored(r.item, r.name) .. string.format("  |cffaaaaaa(%g produit(s))|r", o.made))
  else
    B.title:SetText("|cff9999ff" .. r.name .. "|r  |cffaaaaaa(service)|r")
  end
  if not B.qty:HasFocus() then B.qty:SetText(tostring(qty)) end
  if not B.manual:HasFocus() then
    local m = FP.Prices.ManualPrice(r)
    B.manual:SetText(m and string.format("%g", m / 10000) or "")
  end

  for i, b in ipairs(B.reag) do
    local e = o.reag[i]
    b.reag = e
    if e then
      local c = b.cells
      c[1]:SetText(colored(e.id, e.name))
      c[2]:SetText(tostring(e.need))
      c[3]:SetText(e.have >= e.need and ("|cff40ff40" .. e.have .. "|r") or tostring(e.have))
      c[4]:SetText(e.toBuy > 0 and ("|cffffd100" .. e.toBuy .. "|r") or "|cff40ff40—|r")
      c[5]:SetText(e.unit and FP.Money(e.unit) or "|cffff4040aucun prix|r")
      c[6]:SetText(e.toBuy > 0 and (FP.Money(e.buy) .. (e.short and " |cffff8000!|r" or "")) or "")
      local src = e.src and SRC[e.src] or ""
      if (e.src == "ah" or e.src == "mix") and e.where then
        src = (e.where == "neutral" and "HV neutre") or (e.where == "both" and "Les 2 HV") or src
        if e.src == "mix" then src = src .. " + M." end
      end
      c[7]:SetText(src)
      b:Show()
    else
      b:Hide()
    end
  end

  local cut = FP.AHCut(o.sellAH) * 100
  local ahName = FP.AHName(o.sellAH)
  B.sum1:SetText(string.format("Coût des composants (prix du marché) : %s     À débourser (stock déduit) : %s",
    o.missing and "|cffff4040?|r" or FP.Money(o.cost), FP.Money(o.outlay)))
  if o.sellSrc == "ah" then
    B.sum2:SetText(string.format("Revente %s : %g × %s = %s   − taxe %g %% : %s   = |cffffffff%s|r", ahName,
      o.made, FP.Money(o.sellUnit), FP.Money(o.gross), cut, FP.Money(o.fee), FP.Money(o.net)))
  elseif o.sellSrc == "manual" and o.enchant then
    B.sum2:SetText(string.format("Tarif de l'enchantement : %d × %s = |cffffffff%s|r (pas de taxe)", qty, FP.Money(o.sellUnit), FP.Money(o.net)))
  elseif o.sellSrc == "manual" then
    B.sum2:SetText(string.format("Prix fixé : %g × %s = %s   − taxe %g %% : %s   = |cffffffff%s|r",
      o.made, FP.Money(o.sellUnit), FP.Money(o.gross), cut, FP.Money(o.fee), FP.Money(o.net)))
  elseif o.enchant then
    B.sum2:SetText("Enchantement : indique ton tarif dans « Prix fixé » pour calculer le bénéfice.")
  elseif o.sellSrc == "vendor" then
    B.sum2:SetText(string.format("Pas en vente à l'HV — revente au marchand : %g × %s = %s", o.made, FP.Money(o.sellUnit), FP.Money(o.net)))
  else
    B.sum2:SetText("Prix de revente inconnu : scanne l'HV.")
  end
  B.sum3:SetText(string.format("Bénéfice : %s%s", FP.Money(o.profit, true),
    o.margin and string.format("   (marge %d %%)", math.floor(o.margin + 0.5)) or ""))
  local extra = { o.enchant and "Enchantement vendu comme service" or string.format("Concurrence : %d vente(s) à l'HV", o.onSale) }
  -- comparaison des HV de revente (net après taxe de chacun)
  if o.quotes and #o.quotes > 1 then
    local cmp = {}
    for _, q in ipairs(o.quotes) do
      cmp[#cmp + 1] = string.format("%s%s net %s|r", q.side == o.sellAH and "|cff40ff40" or "|cffaaaaaa", shortAH(q.side), FP.Money(q.net))
    end
    extra[#extra + 1] = "Revente : " .. table.concat(cmp, " / ")
  elseif o.quotes and #o.quotes == 1 and #FP.Prices.SellSides() > 1 then
    extra[#extra + 1] = "pas de prix à l'autre HV"
  end
  if o.vendorUnit then extra[#extra + 1] = "prix marchand " .. FP.Money(o.vendorUnit) .. " / u" end
  local mv = FP.Prices.MarketValue(r.item)
  if mv then extra[#extra + 1] = "valeur Auctioneer " .. FP.Money(mv) .. " / u" end
  if not o.enchant then extra[#extra + 1] = "dépôt HV non compté" end
  B.sum4:SetText(table.concat(extra, "   •   "))
end

-- Barre d'état du scan -------------------------------------------------------------------------------------------------
local function updateScan()
  if not frame then return end
  local s, p = FP.Prices.State()
  local txt
  if s == "waiting" then txt = "|cffffd100Attente du serveur…|r"
  elseif s == "reading" then txt = string.format("|cffffd100Lecture de l'%s : %d %%|r", FP.AHName(FP.Prices.scanSide), p)
  else
    local parts = {}
    for _, side in ipairs({ "home", "neutral" }) do
      local ds = FP.Prices.Data(side)
      local short = side == "neutral" and "Neutre" or (select(2, UnitFactionGroup("player")) or "Faction")
      parts[#parts + 1] = short .. " " .. (ds and FP.Ago(ds.t) or "|cffff8000jamais|r")
    end
    txt = "Scan : " .. table.concat(parts, "  •  ")
    if FP.Live and FP.Live.count > 0 then txt = txt .. string.format("  •  |cff66ccffdirect : %d|r", FP.Live.count) end
  end
  frame.status:SetText(txt)
  local ahOpen = AuctionHouseFrame and AuctionHouseFrame:IsShown()
  frame.scan:SetEnabled((ahOpen and s == "idle") and true or false)
  frame.scan:SetText(ahOpen and ("Scanner " .. FP.AHName(FP.CurrentAH())) or "Scanner l'HV")
  local bs = FP.db.settings.buyAH
  frame.buy:SetText("Achat : " .. ((bs == "best" and "le moins cher") or FP.AHName(bs == "neutral" and "neutral" or "home")))
  local ss = FP.db.settings.sellAH
  frame.sell:SetText(ss == "best" and "Vente : le plus rentable"
    or string.format("Vente : %s (%g %%)", FP.AHName(ss), FP.AHCut(ss) * 100))
  if UI.ahButton then UI.ahButton:SetEnabled(s == "idle") end
end

-- Fenêtre -----------------------------------------------------------------------------------------------------------------
local function create()
  local ok, f = pcall(CreateFrame, "Frame", "ForgeProfitFrame", UIParent, "BasicFrameTemplateWithInset")
  if not ok then
    f = CreateFrame("Frame", "ForgeProfitFrame", UIParent, "BackdropTemplate")
    f:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background", edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
      tile = true, tileSize = 32, edgeSize = 32, insets = { left = 8, right = 8, top = 8, bottom = 8 } })
    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -4, -4)
  end
  frame = f
  local height = LIST_TOP + LIST_H + 12 + 46 + MAX_REAG * REAG_H + 80
  f:SetSize(690, height)
  f:SetPoint("CENTER")
  f:SetFrameStrata("HIGH")
  f:SetClampedToScreen(true)
  f:SetMovable(true)
  f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", f.StopMovingOrSizing)
  f:Hide()
  tinsert(UISpecialFrames, "ForgeProfitFrame")

  local title = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  title:SetPoint("TOP", 0, -5)
  title:SetText("|cffff9933Forge|r|cffffd100Profit|r — rentabilité des métiers")

  -- barre du haut
  local prof = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
  prof:SetSize(170, 22)
  prof:SetPoint("TOPLEFT", 14, -30)
  prof:SetScript("OnClick", function()
    local t = professions()
    if #t == 0 then return end
    local idx = 1
    for i, k in ipairs(t) do if k == currentProf then idx = i % #t + 1 end end
    currentProf, selected = t[idx], nil
    UI.Refresh()
  end)
  f.prof = prof

  local cb = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
  cb:SetSize(24, 24)
  cb:SetPoint("LEFT", prof, "RIGHT", 10, 0)
  cb:SetScript("OnClick", function(self) FP.db.settings.onlyProfit = self:GetChecked() and true or false; UI.Refresh() end)
  local cbt = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  cbt:SetPoint("LEFT", cb, "RIGHT", 2, 0)
  cbt:SetText("Rentables seulement")
  f.onlyProfit = cb

  local scan = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
  scan:SetSize(170, 22)
  scan:SetPoint("TOPRIGHT", -14, -30)
  scan:SetText("Scanner l'HV")
  scan:SetScript("OnClick", function() FP.Prices.Start() end)
  scan:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
    GameTooltip:AddLine("Scan complet de l'HV")
    GameTooltip:AddLine("Lit toutes les ventes en une fois. Blizzard l'autorise une fois toutes les 15 minutes, pour tous les addons ensemble. Un scan lancé par Auctioneer ou OneForAll est lu aussi.", 1, 1, 1, true)
    GameTooltip:AddLine("Les prix sont rangés par HV : celui de ta faction, et l'HV neutre (Baie-du-Butin, Gadgetzan, Long-guet), selon l'endroit où tu scannes.", 1, 1, 1, true)
    GameTooltip:AddLine("L'HV doit être ouvert.", 0.7, 0.7, 0.7)
    GameTooltip:Show()
  end)
  scan:SetScript("OnLeave", function() GameTooltip:Hide() end)
  f.scan = scan

  local sync = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
  sync:SetSize(120, 22)
  sync:SetPoint("RIGHT", scan, "LEFT", -6, 0)
  sync:SetScript("OnClick", function() FP.Recipes.SyncStart() end)
  sync:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
    GameTooltip:AddLine("Synchroniser les plans")
    GameTooltip:AddLine("Ouvre tour à tour chaque métier de fabrication de ce personnage et relit toute sa liste de plans. Les plans oubliés et les métiers abandonnés sont effacés.", 1, 1, 1, true)
    GameTooltip:AddLine("Si le jeu refuse l'ouverture automatique, ouvre toi-même chaque métier indiqué dans la discussion : la lecture se fait seule.", 1, 1, 1, true)
    GameTooltip:AddLine("Clique à nouveau pendant la synchro pour l'annuler.", 0.7, 0.7, 0.7)
    GameTooltip:Show()
  end)
  sync:SetScript("OnLeave", function() GameTooltip:Hide() end)
  f.sync = sync

  -- 2e ligne : où acheter, où revendre, et âge des scans
  local function cycleButton(width, onClick, tipTitle, tipText)
    local b = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    b:SetSize(width, 22)
    b:SetScript("OnClick", function() onClick(); UI.Refresh() end)
    b:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
      GameTooltip:AddLine(tipTitle)
      GameTooltip:AddLine(tipText, 1, 1, 1, true)
      GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return b
  end
  local NEXT_BUY = { best = "home", home = "neutral", neutral = "best" }
  f.buy = cycleButton(170, function()
    FP.db.settings.buyAH = NEXT_BUY[FP.db.settings.buyAH] or "home"
  end, "HV d'achat des composants",
    "Clic : le moins cher (les ventes les moins chères des 2 HV) → HV de ta faction → HV neutre.")
  f.buy:SetPoint("TOPLEFT", 14, -56)
  f.sell = cycleButton(190, function()
    FP.db.settings.sellAH = NEXT_BUY[FP.db.settings.sellAH] or "best"
  end, "HV de revente",
    "Clic : le plus rentable (pour chaque recette, l'HV qui rapporte le plus après taxe) → HV de ta faction → HV neutre. Taxe : 5 % / 15 %, réglables avec /fp taxe.")
  f.sell:SetPoint("LEFT", f.buy, "RIGHT", 6, 0)

  f.status = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  f.status:SetPoint("LEFT", f.sell, "RIGHT", 10, 0)
  f.status:SetPoint("RIGHT", f, "TOPRIGHT", -14, -67)
  f.status:SetJustifyH("RIGHT")
  if f.status.SetWordWrap then f.status:SetWordWrap(false) end

  -- en-têtes de colonnes (clic = tri)
  local x = 18
  for _, col in ipairs(COLS) do
    local h = CreateFrame("Button", nil, f)
    h:SetSize(col.w, 18)
    h:SetPoint("TOPLEFT", x, -(LIST_TOP - 20))
    local fs = h:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    fs:SetPoint("LEFT", 0, 0)
    fs:SetWidth(col.w - 8)
    fs:SetJustifyH(col.j or "RIGHT")
    fs:SetText(col.t)
    h:SetScript("OnClick", function()
      if sortKey == col.k then sortDesc = not sortDesc
      else sortKey = col.k; sortDesc = col.k ~= "name" end
      UI.Refresh()
    end)
    local hl = h:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints(); hl:SetColorTexture(1, 1, 1, 0.06)
    x = x + col.w
  end

  -- liste déroulante
  local sf = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
  sf:SetPoint("TOPLEFT", 14, -LIST_TOP)
  sf:SetSize(640, LIST_H)
  content = CreateFrame("Frame", nil, sf)
  content:SetSize(635, LIST_H)
  sf:SetScrollChild(content)
  f.scroll = sf

  local sep = f:CreateTexture(nil, "ARTWORK")
  sep:SetColorTexture(1, 0.82, 0, 0.3)
  sep:SetHeight(1)
  sep:SetPoint("TOPLEFT", 14, -(LIST_TOP + LIST_H + 5))
  sep:SetPoint("TOPRIGHT", -14, -(LIST_TOP + LIST_H + 5))

  -- 3e ligne : recherche d'un plan (tous métiers confondus)
  local sb = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
  sb:SetSize(220, 20)
  sb:SetPoint("TOPLEFT", 20, -84)
  sb:SetAutoFocus(false)
  sb:SetMaxLetters(60)
  sb.hint = sb:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  sb.hint:SetPoint("LEFT", 2, 0)
  sb.hint:SetText("Rechercher un plan…")
  local function hint() sb.hint:SetShown(sb:GetText() == "" and not sb:HasFocus()) end
  sb:SetScript("OnTextChanged", function(self)
    local q = FP.Fold(self:GetText()):match("^%s*(.-)%s*$")
    hint()
    if q ~= search then search = q; selected = nil; UI.Refresh() end
  end)
  sb:SetScript("OnEditFocusGained", hint)
  sb:SetScript("OnEditFocusLost", hint)
  sb:SetScript("OnEnterPressed", sb.ClearFocus)
  sb:SetScript("OnEscapePressed", function(self) self:SetText(""); self:ClearFocus() end)
  sb:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
    GameTooltip:AddLine("Rechercher un plan")
    GameTooltip:AddLine("Cherche dans le nom du plan et de l'objet fabriqué, dans tous les métiers, sans tenir compte des accents. Les plans non rentables sont montrés aussi. Un seul résultat s'affiche directement en détail.", 1, 1, 1, true)
    GameTooltip:AddLine("Échap : effacer la recherche.", 0.7, 0.7, 0.7)
    GameTooltip:Show()
  end)
  sb:SetScript("OnLeave", function() GameTooltip:Hide() end)
  local clear = CreateFrame("Button", nil, f, "UIPanelCloseButton")
  clear:SetSize(22, 22)
  clear:SetPoint("LEFT", sb, "RIGHT", 0, 0)
  clear:SetScript("OnClick", function() sb:SetText(""); sb:ClearFocus() end)
  f.found = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  f.found:SetPoint("LEFT", clear, "RIGHT", 4, 0)
  f.search = sb

  -- bandeau : le meilleur craft de la liste affichée (clic = détail)
  local bb = CreateFrame("Button", nil, f)
  bb:SetPoint("TOPLEFT", 14, -110)
  bb:SetPoint("TOPRIGHT", -14, -110)
  bb:SetHeight(20)
  local bbg = bb:CreateTexture(nil, "BACKGROUND")
  bbg:SetAllPoints(); bbg:SetColorTexture(1, 0.82, 0, 0.10)
  local bhl = bb:CreateTexture(nil, "HIGHLIGHT")
  bhl:SetAllPoints(); bhl:SetColorTexture(1, 0.82, 0, 0.12)
  bb.text = bb:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  bb.text:SetPoint("LEFT", 6, 0)
  bb.text:SetPoint("RIGHT", -6, 0)
  bb.text:SetJustifyH("LEFT")
  if bb.text.SetWordWrap then bb.text:SetWordWrap(false) end
  bb:SetScript("OnClick", function(self) if self.entry then selected = self.entry.key; UI.Refresh() end end)
  bb:SetScript("OnEnter", function(self) if self.entry then rowTooltip(self) end end)
  bb:SetScript("OnLeave", function() GameTooltip:Hide() end)
  f.bestBar = bb

  f.empty = f:CreateFontString(nil, "OVERLAY", "GameFontDisable")
  f.empty:SetPoint("TOP", sf, "TOP", 0, -40)
  f.empty:SetWidth(560)

  buildDetail(LIST_TOP + LIST_H + 12)
  f:SetScript("OnShow", function() UI.Refresh() end)
  FP.Prices.onState = function(s) updateScan(); if s == "idle" then UI.Refresh() end end
end

function UI.Refresh()
  if not (frame and frame:IsShown() and FP.db) then return end
  build()
  frame.prof:SetText(currentProf == ALL and ALL or ("Métier : " .. (currentProf or "aucun")))
  frame.onlyProfit:SetChecked(FP.db.settings.onlyProfit)
  if search ~= "" then
    if #list == 1 then selected = list[1].key end -- un seul plan trouvé : détail direct
    frame.found:SetText(string.format("|cffffd100%d plan(s) trouvé(s)|r, tous métiers", #list))
  else
    frame.found:SetText("")
  end
  for i, e in ipairs(list) do fillRow(rows[i] or makeRow(i), e) end
  -- meilleur craft (bénéfice le plus élevé) de la liste affichée
  local best
  for _, e in ipairs(list) do
    if e.profit and (not best or e.profit > best.profit) then best = e end
  end
  local bb = frame.bestBar
  bb.entry = best
  if best and best.profit > 0 then
    local o = best.o
    local sell = best.where == "Neutre" and "HV neutre" or (best.where or "?")
    bb.text:SetText(string.format("|cffffd100Meilleur craft :|r %s  %s   |cffaaaaaa— acheter : %s — vendre : %s|r",
      best.r.item and colored(best.r.item, best.name) or best.name, FP.Money(best.profit, true), buyWhere(o), sell))
  elseif best then
    bb.text:SetText("|cffaaaaaaAucun craft rentable avec les prix actuels (le moins déficitaire : " .. best.name .. ").|r")
  else
    bb.text:SetText("|cffaaaaaaScanne l'HV pour connaître le meilleur craft.|r")
  end
  for i = #list + 1, #rows do rows[i]:Hide(); rows[i].entry = nil end
  content:SetHeight(math.max(LIST_H, #list * ROW_H))
  if #list == 0 then
    frame.empty:SetText(search ~= "" and "Aucun plan mémorisé ne correspond à ta recherche."
      or currentProf and (FP.db.settings.onlyProfit and "Aucune recette rentable avec les prix actuels."
      or "Aucune recette mémorisée pour ce métier.")
      or "Clique sur « Sync métiers », ou ouvre ta fenêtre de Forge (ou d'un autre métier), pour que l'addon mémorise tes plans.")
    frame.empty:Show()
  else
    frame.empty:Hide()
  end
  updateScan()
  UI.SyncChanged()
  UI.RefreshDetail()
end

-- libellé du bouton de synchro (aussi appelé par Recipes.lua à chaque étape)
function UI.SyncChanged()
  if not frame then return end
  local done, total, cur, manual = FP.Recipes.SyncStatus()
  if not done then
    frame.sync:SetText("Sync métiers")
  else
    frame.sync:SetText(string.format("%s %d/%d", manual and "Ouvre" or "Sync…", math.min(done + 1, total), total))
  end
end

function UI.Show()
  if not frame then create() end
  frame:Show()
end
function UI.Toggle()
  if frame and frame:IsShown() then frame:Hide() else UI.Show() end
end

-- Boutons sur les fenêtres de Blizzard ---------------------------------------------------------------------------------
function UI.AttachAHButton()
  if UI.ahButton or not AuctionHouseFrame then return end
  local b = CreateFrame("Button", nil, AuctionHouseFrame, "UIPanelButtonTemplate")
  b:SetSize(120, 22)
  b:SetPoint("TOPLEFT", AuctionHouseFrame, "TOPRIGHT", 2, -30)
  b:SetText("ForgeProfit")
  b:SetScript("OnClick", function() UI.Show(); FP.Prices.Start() end)
  b:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine("ForgeProfit")
    GameTooltip:AddLine(string.format("Ouvre la fenêtre et lance le scan complet de cet HV (%s).", FP.AHName(FP.CurrentAH())), 1, 1, 1, true)
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  UI.ahButton = b
  updateScan()
end

UI.tsButtons = {}
function UI.AttachTradeSkillButton()
  -- ancienne fenêtre (TradeSkillFrame) et/ou nouvelle (ProfessionsFrame)
  -- (+ ancienne fenêtre d'Enchantement : CraftFrame)
  for _, w in ipairs({ { TradeSkillFrame }, { ProfessionsFrame }, { CraftFrame, "craft" } }) do
    local parent, mode = w[1], w[2]
    if parent and not UI.tsButtons[parent] then
      local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
      b:SetSize(110, 22)
      b:SetPoint("TOPLEFT", parent, "TOPRIGHT", 2, -20)
      b:SetText("Rentabilité")
      b:SetScript("OnClick", function()
        currentProf, selected = FP.Recipes.CurrentProfession(mode) or currentProf, nil
        UI.Show(); UI.Refresh()
      end)
      UI.tsButtons[parent] = b
    end
  end
end

-- Rafraîchissements automatiques (noms d'objets chargés, sacs modifiés, HV ouvert/fermé) ------------------------------
local queued
local function queueRefresh()
  if queued or not (frame and frame:IsShown()) then return end
  queued = true
  C_Timer.After(0.5, function() queued = false; UI.Refresh() end)
end
UI.QueueRefresh = queueRefresh
FP.On("GET_ITEM_INFO_RECEIVED", queueRefresh)
FP.On("BAG_UPDATE_DELAYED", queueRefresh)
FP.On("AUCTION_HOUSE_SHOW", function() C_Timer.After(0.1, updateScan) end)
FP.On("AUCTION_HOUSE_CLOSED", function() C_Timer.After(0.1, updateScan) end)
