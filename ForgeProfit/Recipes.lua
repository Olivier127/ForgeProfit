-- ForgeProfit : lecture des recettes connues dans les fenêtres de métier.
-- Trois fenêtres possibles sur Forever : l'ancienne (GetTradeSkill*), l'ancienne d'Enchantement (GetCraft*)
-- et la nouvelle (C_TradeSkillUI, utilisée par l'Enchantement sur Forever).
-- Une recette sans objet produit (un enchantement) est gardée avec enchant = true : elle se vend comme un service.
local _, FP = ...
local R = {}
FP.Recipes = R

local lastKey, lastTime -- évite de tout relire à chaque objet fabriqué

local function call(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, a, b, c, d = pcall(fn, ...)
  if ok then return a, b, c, d end
end
local function validName(n) return type(n) == "string" and n ~= "" and n ~= "UNKNOWN" end

-- Nom du métier affiché dans la fenêtre ouverte (mode "craft" = ancienne fenêtre d'Enchantement)
function R.CurrentProfession(mode)
  if mode == "craft" then
    local n = call(GetCraftDisplaySkillLine)
    if validName(n) then return n end
    n = call(GetCraftName)
    if validName(n) then return n end
    return nil
  end
  local T = C_TradeSkillUI
  if T then
    local info = call(T.GetBaseProfessionInfo)
    if type(info) == "table" and validName(info.professionName) then return info.professionName end
    local a, b = call(T.GetTradeSkillLine)
    if type(a) == "number" and validName(b) then return b end
    if validName(a) then return a end
  end
  local n = call(GetTradeSkillLine)
  if validName(n) then return n end
  return nil
end

-- Lecture générique d'une ancienne fenêtre (TradeSkill ou Craft)
local function readLegacy(api)
  if not (api.num and api.info and api.numReagents and api.reagentInfo and api.reagentLink) then return nil end
  local n = call(api.num) or 0
  if n == 0 then return nil end
  local out, complete = {}, true
  for i = 1, n do
    local name, kind = api.info(i)
    if name and kind and kind ~= "header" and kind ~= "subheader" then
      local item = FP.ItemID(call(api.itemLink, i)) -- nil pour un enchantement
      local nr = api.numReagents(i) or 0
      local reag, ok = {}, nr > 0
      for k = 1, nr do
        local rname, _, count = api.reagentInfo(i, k)
        local rid = FP.ItemID(api.reagentLink(i, k))
        if not rid or not count then ok = false; break end
        reag[#reag + 1] = { rid, count, rname }
      end
      if ok then
        local mn, mx = call(api.numMade, i)
        mn = mn or 1; mx = mx or mn
        out[name] = { name = name, item = item, enchant = (item == nil) or nil, made = (mn + mx) / 2, r = reag }
      else
        complete = false -- liens pas encore chargés : relu à la prochaine mise à jour
      end
    end
  end
  return out, n, complete
end

local OLD_TRADE = {
  num = GetNumTradeSkills, info = GetTradeSkillInfo, itemLink = GetTradeSkillItemLink,
  numReagents = GetTradeSkillNumReagents, reagentInfo = GetTradeSkillReagentInfo,
  reagentLink = GetTradeSkillReagentItemLink, numMade = GetTradeSkillNumMade,
}
local OLD_CRAFT = {
  num = GetNumCrafts,
  info = GetCraftInfo and function(i) local name, _, kind = GetCraftInfo(i); return name, kind end,
  itemLink = GetCraftItemLink,
  numReagents = GetCraftNumReagents, reagentInfo = GetCraftReagentInfo,
  reagentLink = GetCraftReagentItemLink, numMade = GetCraftNumMade,
}

-- Nouvelle fenêtre : toutes les recettes du métier ouvert, on garde celles apprises
local function readNew()
  local T = C_TradeSkillUI
  if not (T and T.GetAllRecipeIDs and T.GetRecipeSchematic) then return nil end
  local ids = call(T.GetAllRecipeIDs)
  if type(ids) ~= "table" or #ids == 0 then return nil end
  local out, complete, learned = {}, true, 0
  for _, id in ipairs(ids) do
    local info = call(T.GetRecipeInfo, id)
    if type(info) == "table" and info.learned then
      learned = learned + 1
      local sc = call(T.GetRecipeSchematic, id, false)
      if type(sc) == "table" then
        local reag, ok = {}, true
        for _, slot in ipairs(sc.reagentSlotSchematics or {}) do
          -- seulement les composants obligatoires de base (pas les optionnels)
          if slot.reagentType == nil or slot.reagentType == 1 then
            local rid = slot.reagents and slot.reagents[1] and slot.reagents[1].itemID
            if not rid or not slot.quantityRequired then ok = false; break end
            reag[#reag + 1] = { rid, slot.quantityRequired, (FP.ItemInfo(rid)) }
          end
        end
        local name = info.name or sc.name
        if ok and name and #reag > 0 then
          local item = sc.outputItemID
          if item == 0 then item = nil end
          local mn = sc.quantityMin or 1
          local mx = sc.quantityMax or mn
          out[name] = { name = name, item = item, enchant = (item == nil) or nil, made = (mn + mx) / 2, r = reag, spell = id }
        elseif not ok then
          complete = false
        end
      end
    end
  end
  if learned == 0 then return nil end -- données pas encore chargées
  return out, learned, complete
end

function R.Scan(force, mode)
  if not FP.db then return end
  local prof = R.CurrentProfession(mode)
  if not prof then return end
  local found, n, complete
  if mode == "craft" then
    found, n, complete = readLegacy(OLD_CRAFT)
  else
    -- la nouvelle API ne dépend pas des filtres de la fenêtre : elle passe en premier
    found, n, complete = readNew()
    if not found then found, n, complete = readLegacy(OLD_TRADE) end
  end
  if not found then return end
  local key = prof .. "|" .. tostring(mode) .. "|" .. n
  if not force and key == lastKey and lastTime and GetTime() - lastTime < 30 then return end

  local all = FP.CharRecipes()
  local t = all[prof] or {}
  all[prof] = t
  local added = 0
  for name, r in pairs(found) do
    if not t[name] then added = added + 1 end
    t[name] = r
  end
  if complete then lastKey, lastTime = key, GetTime() else lastKey = nil end
  FP.db.lastProf[FP.CharKey()] = prof
  FP.Prices.Invalidate()
  if added > 0 then
    FP.Print(string.format("%d recette(s) de %s mémorisée(s). Tape |cffffd100/fp|r pour voir la rentabilité.", added, prof))
  end
  FP.UI.Refresh()
end

local queued, queuedForce, queuedMode
local function queueScan(force, mode)
  queuedForce = queuedForce or force
  queuedMode = mode
  if queued then return end
  queued = true
  C_Timer.After(0.5, function()
    queued = false
    local f, m = queuedForce, queuedMode
    queuedForce = nil
    R.Scan(f, m)
  end)
end

FP.On("TRADE_SKILL_SHOW", function()
  lastKey = nil
  queueScan(true)
  C_Timer.After(0.2, FP.UI.AttachTradeSkillButton) -- la nouvelle fenêtre se charge à la demande
end)
for _, e in ipairs({ "TRADE_SKILL_UPDATE", "TRADE_SKILL_LIST_UPDATE", "TRADE_SKILL_DATA_SOURCE_CHANGED" }) do
  FP.On(e, function() queueScan(false) end)
end
FP.On("NEW_RECIPE_LEARNED", function() lastKey = nil; queueScan(true) end)
FP.On("TRADE_SKILL_CLOSE", function() lastKey = nil end)

-- ancienne fenêtre d'Enchantement
FP.On("CRAFT_SHOW", function()
  lastKey = nil
  queueScan(true, "craft")
  C_Timer.After(0.2, FP.UI.AttachTradeSkillButton)
end)
FP.On("CRAFT_UPDATE", function() queueScan(false, "craft") end)
FP.On("CRAFT_CLOSE", function() lastKey = nil end)
