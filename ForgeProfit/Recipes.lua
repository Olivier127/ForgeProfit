-- ForgeProfit : lecture des recettes connues dans les fenêtres de métier.
-- Trois fenêtres possibles sur Forever : l'ancienne (GetTradeSkill*), l'ancienne d'Enchantement (GetCraft*)
-- et la nouvelle (C_TradeSkillUI, utilisée par l'Enchantement sur Forever).
-- Une recette sans objet produit (un enchantement) est gardée avec enchant = true : elle se vend comme un service.
local _, FP = ...
local R = {}
FP.Recipes = R

local lastKey, lastTime -- évite de tout relire à chaque objet fabriqué

local function ret(ok, ...) if ok then return ... end end
local function call(fn, ...)
  if type(fn) ~= "function" then return nil end
  return ret(pcall(fn, ...))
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
  local old = all[prof] or {}
  -- synchronisation forcée : la liste lue remplace l'ancienne (les plans oubliés disparaissent)
  local replace = complete and R.SyncWants(prof)
  local t = replace and {} or old
  all[prof] = t
  local added = 0
  for name, r in pairs(found) do
    if not old[name] then added = added + 1 end
    t[name] = r
  end
  if complete then lastKey, lastTime = key, GetTime() else lastKey = nil end
  FP.db.lastProf[FP.CharKey()] = prof
  FP.Prices.Invalidate()
  if added > 0 then
    FP.Print(string.format("%d recette(s) de %s mémorisée(s). Tape |cffffd100/fp|r pour voir la rentabilité.", added, prof))
  end
  FP.UI.Refresh()
  R.SyncOnRead(prof, complete, mode)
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

-- Synchronisation forcée ----------------------------------------------------------------------------------------------
-- Les plans ne se lisent que dans la fenêtre du métier : la synchro ouvre chaque métier de fabrication du personnage,
-- relit toute sa liste, puis referme la fenêtre. Si le client refuse l'ouverture par un addon, elle devient guidée :
-- le joueur ouvre lui-même chaque métier indiqué (livre de sorts), la lecture et le remplacement restent automatiques.

-- métiers de fabrication : ligne de compétence -> sort qui ouvre la fenêtre (pour le nom localisé)
local CRAFT_LINES = {
  [164] = 2018, -- Forge
  [197] = 3908, -- Couture
  [165] = 2108, -- Travail du cuir
  [171] = 2259, -- Alchimie
  [333] = 7411, -- Enchantement
  [202] = 4036, -- Ingénierie
  [185] = 2550, -- Cuisine
  [129] = 3273, -- Secourisme
  [186] = 2656, -- Minage -> Fonte
}

local function spellName(id)
  if C_Spell and C_Spell.GetSpellName then
    local n = call(C_Spell.GetSpellName, id)
    if validName(n) then return n end
  end
  local n = call(GetSpellInfo, id)
  if validName(n) then return n end
end

-- Métiers de fabrication du personnage : { name, spell, line }
function R.MyProfessions()
  local out, seen = {}, {}
  local function add(name, line)
    local spell = spellName(CRAFT_LINES[line] or 0)
    local key = line or name
    if not key or seen[key] then return end
    seen[key] = true
    out[#out + 1] = { name = name or spell, spell = spell, line = line }
  end
  if GetProfessions and GetProfessionInfo then
    local idx = { call(GetProfessions) }
    for i = 1, 6 do
      local slot = idx[i]
      if slot then
        local ok, name, _, _, _, _, _, line = pcall(GetProfessionInfo, slot)
        if ok and validName(name) and CRAFT_LINES[line] then add(name, line) end
      end
    end
  end
  if #out == 0 and GetNumSkillLines and GetSkillLineInfo then
    -- pas d'ID de ligne ici : on reconnaît les métiers à leur nom localisé
    local byName = {}
    for line, sp in pairs(CRAFT_LINES) do
      local n = spellName(sp)
      if n then byName[n] = line end
    end
    byName[spellName(2575) or "?"] = 186 -- « Minage » (compétence) -> Fonte
    for i = 1, (call(GetNumSkillLines) or 0) do
      local name, isHeader = GetSkillLineInfo(i)
      if not isHeader and validName(name) and byName[name] then add(name, byName[name]) end
    end
  end
  table.sort(out, function(a, b) return a.name < b.name end)
  return out
end

local sync -- { list, done = {[i]=true}, cur, opened, manual, token, failed }
R.sync = nil

local function matches(p, prof)
  return p and prof and (p.name == prof or p.spell == prof)
end
local function findInList(prof)
  if not sync then return end
  for i, p in ipairs(sync.list) do
    if matches(p, prof) then return i, p end
  end
end

function R.SyncWants(prof)
  return sync ~= nil and findInList(prof) ~= nil
end

function R.SyncStatus()
  if not sync then return nil end
  local n = 0
  for _ in pairs(sync.done) do n = n + 1 end
  local p = sync.cur and sync.list[sync.cur]
  return n, #sync.list, p and p.name, sync.manual
end

local function closeWindow(mode)
  if mode == "craft" then call(CloseCraft); return end
  if C_TradeSkillUI and C_TradeSkillUI.CloseTradeSkill then call(C_TradeSkillUI.CloseTradeSkill) end
  call(CloseTradeSkill)
end

local function finish()
  local s = sync
  sync, R.sync = nil, nil
  local all = FP.CharRecipes()
  local keep, missing = {}, {}
  for i, p in ipairs(s.list) do
    if s.done[i] then
      keep[s.done[i]] = true
    else
      missing[#missing + 1] = p.name
    end
  end
  if #missing == 0 then
    -- tous les métiers relus : ceux que le personnage n'a plus sont effacés
    for prof in pairs(all) do
      if not keep[prof] then all[prof] = nil; FP.Print("métier abandonné, recettes effacées :", prof) end
    end
    FP.Print(string.format("synchro terminée : %d métier(s) à jour.", #s.list))
  else
    FP.Print("synchro incomplète, métiers non relus :", table.concat(missing, ", "))
  end
  FP.Prices.Invalidate()
  FP.UI.SyncChanged()
  FP.UI.Refresh()
end

local function nextStep()
  if not sync then return end
  local i
  for k = 1, #sync.list do
    if not sync.done[k] then i = k; break end
  end
  if not i then finish(); return end
  sync.cur, sync.opened, sync.seen = i, false, false
  sync.token = sync.token + 1
  local token, p = sync.token, sync.list[i]
  FP.UI.SyncChanged()

  local open = C_TradeSkillUI and C_TradeSkillUI.OpenTradeSkill
  if not sync.manual and open and p.line then
    sync.opened = true -- avant l'appel : la fenêtre peut être lue pendant l'ouverture
    local ok, res = pcall(open, p.line)
    if ok and res ~= false then
      -- pas de fenêtre au bout de 4 s : le client refuse, on passe en mode guidé
      C_Timer.After(4, function()
        if sync and sync.token == token and sync.opened and not sync.seen then
          sync.manual, sync.opened = true, false
          FP.Print("le jeu n'ouvre pas les métiers à la demande d'un addon.")
          nextStep()
        end
      end)
      return
    end
    sync.opened, sync.manual = false, true
  end
  FP.Print(string.format("synchro : ouvre la fenêtre |cffffd100%s|r (livre de sorts) — métier %d/%d.",
    p.spell or p.name, i, #sync.list))
end

-- un métier est relu : on referme la fenêtre si c'est la synchro qui l'a ouverte, puis on passe au suivant
local function markDone(i, prof, mode)
  sync.done[i] = prof
  if sync.cur ~= i then FP.UI.SyncChanged(); return end
  sync.token = sync.token + 1
  if sync.opened then closeWindow(mode) end
  sync.opened = false
  C_Timer.After(0.3, nextStep)
end

-- appelé après chaque lecture d'une fenêtre de métier
function R.SyncOnRead(prof, complete, mode)
  local i = findInList(prof)
  if not i or sync.done[i] then return end
  if sync.cur == i then sync.seen = true end
  if complete then markDone(i, prof, mode); return end
  -- liens pas encore chargés : on attend une lecture complète, au plus 5 s
  local token = sync.token
  C_Timer.After(5, function()
    if sync and sync.token == token and not sync.done[i] then markDone(i, prof, mode) end
  end)
end

function R.SyncStart()
  if sync then
    sync = nil; R.sync = nil
    FP.Print("synchro annulée.")
    FP.UI.SyncChanged()
    return
  end
  if InCombatLockdown and InCombatLockdown() then FP.Print("impossible en combat."); return end
  local list = R.MyProfessions()
  if #list == 0 then FP.Print("aucun métier de fabrication trouvé pour ce personnage."); return end
  sync = { list = list, done = {}, token = 0 }
  R.sync = sync
  local names = {}
  for _, p in ipairs(list) do names[#names + 1] = p.name end
  FP.Print("synchro des plans :", table.concat(names, ", "))
  -- une fenêtre de métier déjà ouverte est relue tout de suite
  lastKey = nil
  if CraftFrame and CraftFrame:IsShown() then R.Scan(true, "craft") end
  if (TradeSkillFrame and TradeSkillFrame:IsShown()) or (ProfessionsFrame and ProfessionsFrame:IsShown()) then R.Scan(true) end
  if sync then nextStep() end
end
