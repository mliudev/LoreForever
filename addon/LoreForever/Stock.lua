-- What a goal counts (LOR-665, Willo's goals): the character's gold, experience, profession ranks, riding and
-- reputation as they stand, and a line for each day played, kept in the journey's record for Willo's app to read
-- (companion/lore_companion/journal.py), so "how close am I to my mount?" has the real numbers and a pace. Nothing of
-- it shows in the game, and it only reads what the game tells the add-on. It's taken at login and when the game saves
-- (logout and /reload: Journey.lua's PLAYER_LOGOUT), so it costs nothing while you play, and only with "Remember my
-- journey" on.
--
-- char.stock = { t, level, xp, xpMax, money (copper), riding (0, 75 or 150), skills = { [name] = { rank, max } },
--   (skills by the profession's English name in every client language, the client's own third when it differs:
--   { rank, max, "Bergbau" }, so Willo, who answers in English, finds them in a German or Spanish save)
--   rep = { [faction] = { standing 1-8, value, min, max } },   reputations moved from a plain Neutral, by the game's
--   own bar (value from min to max of the standing)
--   gear = { [slot 1-19] = { itemID, name, rune, enchantID? } },   what they wear (rune: engraved rune or "" when
--   enchantID is saved; enchantID: 0 when confirmed unenchanted, >0 for SpellItemEnchantment ID, omitted when link
--   was uncached), for "what should I upgrade?", missing-enchant checks, and dungeon readiness (LOR-834, ask:62675)
--   talents = { { name = tree, points, ranks = { [talent] = rank } } },   each tree's points and the talents taken
--   bags = { [itemID] = { count, name } },   what's in their bags (BAGS_MAX kinds at most), for "do I have enough?"
--   bank = { [itemID] = { count, name } },   what's in their bank when last opened (BANK_CONTAINER + bank bags),
--   bank_t = time() it was last read while open (preserved when away from the bank)
--   mail = { [itemID] = { count, name } },   non-COD inbox attachments when last opened (never sender, subject, or body),
--   mail_t = time() it was last read while open, mail_money = attached non-COD copper (preserved when away from mailbox)
--   bars = { [action slot] = { kind, id, name, rank } },   what each action button holds ("spell", "item", "macro", ...),
--   by name, rank where the game gives a spell's: an icon carries no words, so "what's on my action bar?" was out of
--   her reach (LOR-1516)
--   ready = { [itemID] = time() it's ready } }   each item they carry or wear whose own cooldown was running (Own.Running):
--   a cooldown runs on while they're away, so "is my Hearthstone ready?" typed after they quit has its answer
-- Never their buffs: a buff saved at logout is hours stale by the next question.
-- char.days = { { d = "2026-10-18", m0, m, l0, l, on }, ... }   the last DAYS days played, oldest first: money and level
--   (with the bar's fraction, 36.6) at the day's first look and its last, and seconds online that day (a session that
--   runs past midnight stays on the day it started)

local _, ns = ...
local Stock = {}
ns.Stock = Stock

local DAYS = 14
local BAGS_MAX = 150    -- kinds of item kept from the bags (the site keeps as many)
-- Forever's riding (its client: SkillLineAbility, riding's skill line 762): Journeyman Riding, then Apprentice.
local RIDING = { { 33391, 150 }, { 33388, 75 } }
local session        -- { day, from }: this session's line in char.days, and when it started counting online

local function try(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, a, b = pcall(fn, ...)
  if ok then return a, b end
end
local function number(v)
  v = tonumber(v)
  return v and ns.Context.Usable(v) and v or nil
end

local function riding()
  for _, r in ipairs(RIDING) do
    if try(IsSpellKnown, r[1]) or try(IsPlayerSpell, r[1]) then return r[2] end
  end
  return 0
end

-- The professions as the other client languages name them (deDE, frFR, esES and esMX, ptBR, ruRU, itIT), to their
-- English names. A name not here (a new profession, another language) stays as the game gave it.
local PROFESSION_NAMES = {
  ["Alchemy"] = { "Alchemie", "Alchimie", "Alquimia", "Алхимия", "Alchimia" },
  ["Blacksmithing"] = { "Schmiedekunst", "Forge", "Herrería", "Ferraria", "Кузнечное дело", "Forgiatura" },
  ["Enchanting"] = { "Verzauberkunst", "Enchantement", "Encantamiento", "Encantamento", "Наложение чар", "Incantamento" },
  ["Engineering"] = { "Ingenieurskunst", "Ingénierie", "Ingeniería", "Engenharia", "Инженерное дело", "Ingegneria" },
  ["Herbalism"] = { "Kräuterkunde", "Herboristerie", "Herboristería", "Herborismo", "Травничество", "Erbalismo" },
  ["Leatherworking"] = { "Lederverarbeitung", "Travail du cuir", "Peletería", "Couraria", "Кожевничество", "Conciatura" },
  ["Mining"] = { "Bergbau", "Minage", "Minería", "Mineração", "Горное дело", "Estrazione" },
  ["Skinning"] = { "Kürschnerei", "Dépeçage", "Desuello", "Esfolamento", "Снятие шкур", "Scuoiatura" },
  ["Tailoring"] = { "Schneiderei", "Couture", "Sastrería", "Alfaiataria", "Портняжное дело", "Sartoria" },
  ["Cooking"] = { "Kochkunst", "Cuisine", "Cocina", "Culinária", "Кулинария", "Cucina" },
  ["First Aid"] = { "Erste Hilfe", "Secourisme", "Primeros auxilios", "Primeiros Socorros", "Первая помощь", "Primo Soccorso" },
  ["Fishing"] = { "Angeln", "Pêche", "Pesca", "Рыбная ловля" },
  ["Jewelcrafting"] = { "Juwelenschleifen", "Joaillerie", "Joyería", "Joalheria", "Ювелирное дело", "Oreficeria" },
}
local ENGLISH_NAME = {}
for english, names in pairs(PROFESSION_NAMES) do
  ENGLISH_NAME[english:lower()] = english
  for _, n in ipairs(names) do ENGLISH_NAME[n:lower()] = english end
end

-- Canonical 1-based profession IDs for live skill pages (0xDE, LOR-1359); must match companion and site.
Stock.PROFESSIONS = { "Alchemy", "Blacksmithing", "Enchanting", "Engineering", "Herbalism", "Leatherworking",
  "Mining", "Skinning", "Tailoring", "Cooking", "First Aid", "Fishing", "Jewelcrafting" }
local SKILL_IDS = {}
for id, english in ipairs(Stock.PROFESSIONS) do SKILL_IDS[english] = id end

function Stock.SkillId(name)
  if not ns.Context.Usable(name) or type(name) ~= "string" then return nil end
  local english = ENGLISH_NAME[name:lower()]
  return english and SKILL_IDS[english] or nil
end

local function skills()
  local out = {}
  for _, p in ipairs(ns.Context.Professions()) do
    local rank = number(p.rank)
    if ns.Context.Usable(p.name) and type(p.name) == "string" and rank then
      local english = ENGLISH_NAME[p.name:lower()]
      out[english or p.name] = { rank, number(p.max) or rank, english and english ~= p.name and p.name or nil }
    end
  end
  return out
end

local function reputations()
  local out = {}
  for _, f in ipairs(ns.Journey.Factions and ns.Journey.Factions() or {}) do
    local v, lo, hi = number(f.v), number(f.lo), number(f.hi)
    if v and lo and hi and not (f.st == 4 and v <= 0) then out[f.name] = { f.st, v, lo, hi } end
  end
  return out
end

-- Every value a call returns (try keeps two), or nothing when it errors.
local function all(fn, ...)
  if type(fn) ~= "function" then return end
  local r = { pcall(fn, ...) }
  if r[1] then return unpack(r, 2) end
end
local function itemName(id, link)
  local name = _G.C_Item and try(C_Item.GetItemNameByID, id) or try(GetItemInfo, id)
  if not name and type(link) == "string" then name = link:match("%[(.-)%]") end
  return ns.Context.Usable(name) and type(name) == "string" and name or nil
end

-- Permanent enchantID from a WoW item link ("|Hitem:itemID:enchantID:...|h" or short-form "|Hitem:itemID:enchantID|h"):
-- >0 when enchanted, 0 when the enchant field is explicitly empty or "0" (confirmed unenchanted), or nil when the link
-- is absent, unusable (secret value), malformed, negative, fractional, hex, or out of range.
local function itemEnchantId(link)
  if type(link) ~= "string" or not ns.Context.Usable(link) then return nil end
  local raw = link:match("|Hitem:%d+:([^:|]*)[:|]")
  if raw == nil then return nil end
  if raw == "" then return 0 end
  if not raw:match("^%d+$") then return nil end
  local eid = tonumber(raw)
  if not eid or eid < 0 or eid > 10000000 or eid ~= math.floor(eid) then return nil end
  return eid
end

local function gear()
  local out, engraving = {}, _G.C_Engraving
  for slot = 1, 19 do
    local id = number(try(GetInventoryItemID, "player", slot))
    if id then
      local link = try(GetInventoryItemLink, "player", slot)
      local name = itemName(id, link) or ""
      local rune = engraving and try(engraving.GetRuneForEquipmentSlot, slot)
      rune = type(rune) == "table" and ns.Context.Usable(rune.name) and type(rune.name) == "string" and rune.name or nil
      local enchant = itemEnchantId(link)
      if enchant ~= nil then
        -- Always keep index 3 non-nil ("" when no rune) so SavedVariables serializes a dense 1-based array.
        out[slot] = { id, name, rune or "", enchant }
      elseif rune then
        out[slot] = { id, name, rune }
      else
        out[slot] = { id, name }
      end
    end
  end
  return out
end

-- Forever's talents live in the game's Trait API, which its own Talents window reads. The older calls below give nothing
-- there: on 11/9 not one of the 891 characters at level 10 or more had saved a talent. The window sets three trees side
-- by side, so a node's position says which tree it's in; the name is the game's where it gives one.
local TREE_COLUMNS = { 4000, 8000 }
local CLASS_TREE_NODES = 30   -- a class tree's size at least: a character's other trees (Legacy) are small

local function treeName(column)
  for _, v in ipairs({ all(GetTalentTabInfo, column) }) do
    if type(v) == "string" and ns.Context.Usable(v) then return v end
  end
  return "Tree " .. column
end

local function spellName(id)
  local name = _G.C_Spell and try(C_Spell.GetSpellName, id) or try(GetSpellInfo, id)
  return type(name) == "string" and ns.Context.Usable(name) and name or nil
end

-- The talents taken, as talents() has them, plus whether the Trait API was ready (so an in-world 0-point respec
-- returns {}, true while an uninitialized config returns nil, false).
local function traitTalents()
  local traits, class = _G.C_Traits, _G.C_ClassTalents
  if not (traits and class) then return nil, false end
  local config = try(class.GetActiveConfigID)
  local info = config and try(traits.GetConfigInfo, config)
  if type(info) ~= "table" or type(info.treeIDs) ~= "table" then return nil, false end
  local trees, ready = {}, false
  for _, treeID in ipairs(info.treeIDs) do
    local nodes = try(traits.GetTreeNodes, treeID)
    if type(nodes) == "table" and #nodes >= CLASS_TREE_NODES then
      ready = true
      for _, nodeID in ipairs(nodes) do
        local node = try(traits.GetNodeInfo, config, nodeID)
        local rank = type(node) == "table" and number(node.ranksPurchased) or 0
        local entryID = rank > 0 and type(node.activeEntry) == "table" and node.activeEntry.entryID
        local entry = entryID and try(traits.GetEntryInfo, config, entryID)
        local def = type(entry) == "table" and entry.definitionID and try(traits.GetDefinitionInfo, entry.definitionID)
        local override = type(def) == "table" and ns.Context.Usable(def.overrideName) and def.overrideName
        local name = type(override) == "string" and override ~= "" and override or (type(def) == "table" and spellName(def.spellID))
        if type(name) == "string" then
          local x = number(node.posX) or 0
          local column = x < TREE_COLUMNS[1] and 1 or x < TREE_COLUMNS[2] and 2 or 3
          local tree = trees[column] or { name = treeName(column), points = 0, ranks = {} }
          trees[column] = tree
          tree.ranks[name], tree.points = rank, tree.points + rank
        end
      end
    end
  end
  local out, counts = {}, { 0, 0, 0 }
  for column = 1, 3 do
    if trees[column] then
      out[#out + 1] = trees[column]
      counts[column] = trees[column].points or 0
    end
  end
  if out[1] then return out, true, counts end
  if ready then return {}, true, counts end
  return nil, false, nil
end

-- Each tree by its name (the first word the game gives for it: older clients start with the name, newer with an id),
-- its points counted from its talents' ranks. Also returns client readiness, per-tab counts {t1,t2,t3}, and isTrait.
local function talents()
  local fromTraits, traitReady, traitCounts = traitTalents()
  if traitReady then return fromTraits, true, traitCounts, true end
  local numTabs = number(try(GetNumTalentTabs)) or 0
  local out, counts = {}, { 0, 0, 0 }
  for tab = 1, numTabs do
    local name
    for _, v in ipairs({ all(GetTalentTabInfo, tab) }) do
      if type(v) == "string" and ns.Context.Usable(v) then name = v break end
    end
    if name then
      local tree = { name = name, points = 0, ranks = {} }
      for i = 1, number(try(GetNumTalents, tab)) or 0 do
        local talent, _, _, _, rank = all(GetTalentInfo, tab, i)
        rank = number(rank)
        if type(talent) == "string" and ns.Context.Usable(talent) and rank and rank > 0 then
          tree.ranks[talent], tree.points = rank, tree.points + rank
        end
      end
      out[#out + 1] = tree
      if tab <= 3 then counts[tab] = tree.points end
    end
  end
  return out, numTabs > 0, counts, false
end

local function hasSpentTalents(read)
  if type(read) ~= "table" then return false end
  for _, t in ipairs(read) do
    if type(t) == "table" and ((number(t.points) or 0) > 0 or next(t.ranks or {}) ~= nil) then return true end
  end
  return false
end

local function addItem(out, kinds, maxKinds, id, count, link, fallbackName)
  if not id then return kinds end
  local have = out[id]
  if not have and kinds < maxKinds then
    kinds = kinds + 1
    have = { 0, itemName(id, link) or (ns.Context.Usable(fallbackName) and fallbackName) or "" }
    out[id] = have
  end
  if have then have[1] = have[1] + (number(count) or 1) end
  return kinds
end

local function scanContainers(bagList, maxKinds)
  local out, kinds, CC = {}, 0, _G.C_Container
  for _, bag in ipairs(bagList) do
    local slots = (CC and try(CC.GetContainerNumSlots, bag)) or try(GetContainerNumSlots, bag) or 0
    for slot = 1, slots do
      local id, count, link, name
      if CC and type(CC.GetContainerItemInfo) == "function" then
        local info = try(CC.GetContainerItemInfo, bag, slot)
        if type(info) == "table" then
          link, name = info.hyperlink, info.itemName
          id = number(info.itemID) or (type(link) == "string" and number(link:match("item:(%d+)")))
          count = info.stackCount
        end
      elseif type(GetContainerItemInfo) == "function" then
        local _, c, _, _, _, _, l, _, _, itemID = all(GetContainerItemInfo, bag, slot)
        link = l or try(GetContainerItemLink, bag, slot)
        id = number(itemID) or (type(link) == "string" and number(link:match("item:(%d+)")))
        count = c
      end
      kinds = addItem(out, kinds, maxKinds, id, count, link, name)
    end
  end
  return out
end

local function bags()
  local list = {}
  for bag = 0, (NUM_BAG_SLOTS or 4) do list[#list + 1] = bag end
  return scanContainers(list, BAGS_MAX)
end

local function scanBank()
  local first = (NUM_BAG_SLOTS or 4) + 1
  local last = (NUM_BAG_SLOTS or 4) + (NUM_BANKBAGSLOTS or 6)
  local list = { _G.BANK_CONTAINER or -1 }
  for bag = first, last do list[#list + 1] = bag end
  return scanContainers(list, BAGS_MAX)
end

-- Non-COD inbox attachments and attached copper only: never sender, subject, or message body text.
local function scanMail()
  local out, kinds, money = {}, 0, 0
  local n = number(try(GetInboxNumItems)) or 0
  for i = 1, n do
    local _, _, _, _, m, cod, _, hasItem = all(GetInboxHeaderInfo, i)
    if (number(cod) or 0) <= 0 then
      money = money + (number(m) or 0)
      if hasItem then
        for j = 1, (ATTACHMENTS_MAX_RECEIVE or 12) do
          local link = try(GetInboxItemLink, i, j)
          local linkId = type(link) == "string" and number(link:match("item:(%d+)"))
          local name, a, b, c = all(GetInboxItem, i, j)
          local id, count
          if type(a) == "number" then
            id, count = number(a) or linkId, number(c) or 1
          else
            id, count = linkId, number(b) or 1
          end
          if id then
            kinds = addItem(out, kinds, BAGS_MAX, id, count, link, type(name) == "string" and name or nil)
          end
        end
      end
    end
  end
  return out, money
end

-- Each filled action slot (1 to ACTION_SLOTS: the modern client's 180, Classic's 120) by name: a spell's and its rank,
-- an item's, a macro's (the name on its button), anything else by the name the game puts on its button. One whose name
-- the game doesn't give keeps its kind and id, with "" for the name.
local ACTION_SLOTS = 180
local function slotName(slot, kind, id)
  if kind == "spell" then
    local S = _G.C_Spell
    local rank = (S and try(S.GetSpellSubtext, id)) or try(GetSpellSubtext, id)
    return spellName(id), type(rank) == "string" and rank ~= "" and ns.Context.Usable(rank) and rank or nil
  end
  if kind == "item" then return itemName(id) end
  local name = try(GetActionText, slot)
  if not (type(name) == "string" and name ~= "" and ns.Context.Usable(name)) and kind == "macro" then name = try(GetMacroInfo, id) end
  return type(name) == "string" and name ~= "" and ns.Context.Usable(name) and name or nil
end
local function actionBars()
  local out = {}
  if type(GetActionInfo) ~= "function" then return out end
  for slot = 1, ACTION_SLOTS do
    local kind, id = try(GetActionInfo, slot)
    if type(kind) == "string" and (type(id) == "number" or type(id) == "string") then
      local name, rank = slotName(slot, kind, id)
      out[slot] = { kind, id, name or "", rank }
    end
  end
  return out
end

-- The level with the bar's fraction: 36.6 at 60% of the way to 37 (the cap's bar means nothing).
local function maxPlayerLevel()
  return (_G.GetMaxPlayerLevel and number(try(GetMaxPlayerLevel))) or number(_G.MAX_PLAYER_LEVEL) or 60
end
local function levelNow(level, xp, xpMax)
  if level and xp and xpMax and xpMax > 0 and level < maxPlayerLevel() then return level + math.min(0.99, xp / xpMax) end
  return level
end

local function dayLine(days, d)
  for i = #days, 1, -1 do
    if type(days[i]) == "table" and days[i].d == d then return days[i] end
  end
end

local function clampByte(v)
  v = number(v) or 0
  if v ~= v then return 0 end
  return math.max(0, math.min(255, math.floor(v)))
end

local function unspentTalents(isTrait)
  if isTrait then
    local traits, class = _G.C_Traits, _G.C_ClassTalents
    local config = traits and class and try(class.GetActiveConfigID)
    local info = config and traits.GetConfigInfo and try(traits.GetConfigInfo, config)
    if type(info) == "table" and type(info.treeIDs) == "table" and type(traits.GetTreeCurrencyInfo) == "function" then
      local total, found = 0, false
      for _, treeID in ipairs(info.treeIDs) do
        local nodes = try(traits.GetTreeNodes, treeID)
        if type(nodes) == "table" and #nodes >= CLASS_TREE_NODES then
          local cur = try(traits.GetTreeCurrencyInfo, config, treeID, false)
          if type(cur) == "table" then
            for _, c in ipairs(cur) do
              local q = type(c) == "table" and number(c.quantity)
              if q then total, found = total + q, true end
            end
          end
        end
      end
      if found then return clampByte(total) end
    end
  end
  local pts = number(try(UnitCharacterPoints, "player")) or number(try(GetUnspentTalentPoints)) or 0
  return clampByte(pts)
end

-- Their talents again, once the game has them (entering the world) and when they change: Willo reads this save.
function Stock.Talents(char)
  if type(char) ~= "table" or type(char.stock) ~= "table" then return end
  local read, ready = talents()
  if hasSpentTalents(read) or ready then
    local now = time()
    char.stock.talents, char.stock.talents_t, char.stock.t = read, now, now
  end
end

-- Compact per-tab and unspent talent point counts [0..255] plus readiness flag for live 0xDF sky pages.
function Stock.TalentCounts()
  local read, ready, counts, isTrait = talents()
  if not (hasSpentTalents(read) or ready) then return 0, 0, 0, 0, false end
  counts = counts or { 0, 0, 0 }
  return clampByte(counts[1]), clampByte(counts[2]), clampByte(counts[3]), unspentTalents(isTrait), true
end

-- What the game showed last while the character was in the world (Mike's QA 11/15, LOR-1516). By PLAYER_LOGOUT on a
-- real logout the game has already let go of the bags, what they wear, their gold, experience, professions and riding:
-- every logout save of his seven characters read money 0, xpMax 0 and no skills, gear or bags (a /reload's kept them,
-- the world still up), so the save Willo reads said they carried nothing, and "What's in my bag?" went to the picture.
-- Read again a second after any of these changes while they play; the leaving save takes a part from here when the game
-- no longer gives it.
local inWorld = nil       -- { money, xp, xpMax, riding, skills, gear, bags, ready, bars, questLog }, nil until the first read in the world
local readDue = false
local function some(t) return type(t) == "table" and next(t) ~= nil end
local function readyNow()
  local out, now = {}, time()
  local ok, running = pcall(ns.Own and ns.Own.Running or function() return {} end)
  for id, left in pairs(ok and type(running) == "table" and running or {}) do
    if tonumber(id) and tonumber(left) then out[id] = now + math.ceil(left) end
  end
  return out
end
local OBJECTIVE_MAX_COUNT, OBJECTIVE_MAX_BYTES = 5, 60

local function cutText(s, max)
  if #s <= max then return s end
  local n = max
  while n > 0 do
    local b = s:byte(n + 1)
    if b < 0x80 or b >= 0xC0 then break end
    n = n - 1
  end
  return s:sub(1, n)
end

local function questLog()
  if not (ns.Context and type(ns.Context.Quests) == "function") then return nil end
  local raw = try(ns.Context.Quests)
  if type(raw) ~= "table" then return nil end
  local out = {}
  for _, q in ipairs(raw) do
    if type(q) == "table" then
      local id = number(q.id)
      local title = type(q.title) == "string" and ns.Context.Usable(q.title) and q.title or nil
      if id and id > 0 and title and title ~= "" then
        local complete
        if q.complete == true then complete = true elseif q.complete == false then complete = false end
        local objectives
        if type(q.objectives) == "table" then
          for _, obj in ipairs(q.objectives) do
            if type(obj) == "string" and ns.Context.Usable(obj) then
              local s = cutText((obj:gsub("[\r\n]+", " "):gsub("^%s+", ""):gsub("%s+$", "")), OBJECTIVE_MAX_BYTES)
              if s ~= "" then
                objectives = objectives or {}
                objectives[#objectives + 1] = s
                if #objectives >= OBJECTIVE_MAX_COUNT then break end
              end
            end
          end
        end
        out[#out + 1] = { id = id, title = title, complete = complete, objectives = objectives }
      end
    end
  end
  return out
end
local function loadedAddons()
  local getNum = (C_AddOns and C_AddOns.GetNumAddOns) or GetNumAddOns
  local getInfo = (C_AddOns and C_AddOns.GetAddOnInfo) or GetAddOnInfo
  local isLoaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
  if not (getNum and getInfo and isLoaded) then return nil end
  local total = number(try(getNum)) or 0
  local list, seen = {}, {}
  for i = 1, total do
    local ok, name = pcall(getInfo, i)
    if ok and type(name) == "string" and name ~= ""
      and not string.match(name, "^LoreForever")
      and not string.match(name, "^Blizzard_") then
      local okLoad, loaded = pcall(isLoaded, i)
      if okLoad and loaded and not seen[name] then
        seen[name] = true
        list[#list + 1] = name
      end
    end
  end
  if #list == 0 then return nil end
  table.sort(list, function(a, b) return string.lower(a) < string.lower(b) end)
  while #list > 40 do table.remove(list) end
  return list
end
local function equipmentSets()
  local out, es = {}, _G.C_EquipmentSet
  local function readSlotMap(itemIDs, ignored)
    if type(itemIDs) ~= "table" then return nil end
    local items = {}
    for slot = 1, 19 do
      local ign = type(ignored) == "table" and ignored[slot] or nil
      if not (ns.Context.Usable(ign) and ign) then
        local id = number(itemIDs[slot])
        if id and id == math.floor(id) and id > 1 then items[slot] = id end
      end
    end
    return next(items) ~= nil and items or nil
  end
  if es and type(es.GetEquipmentSetIDs) == "function" and type(es.GetEquipmentSetInfo) == "function"
      and type(es.GetItemIDs) == "function" then
    local ids = try(es.GetEquipmentSetIDs)
    for _, setID in ipairs(type(ids) == "table" and ids or {}) do
      if #out >= 20 then break end
      local id = number(setID)
      if id then
        local name, _, _, isEquipped = all(es.GetEquipmentSetInfo, id)
        if type(name) == "string" and ns.Context.Usable(name) and name ~= "" then
          local eq = ns.Context.Usable(isEquipped) and isEquipped == true or nil
          local items = readSlotMap(try(es.GetItemIDs, id), es.GetIgnoredSlots and try(es.GetIgnoredSlots, id))
          if items then out[#out + 1] = { name = cutText(name, 48), eq = eq, items = items } end
        end
      end
    end
  elseif type(_G.GetNumEquipmentSets) == "function" and type(_G.GetEquipmentSetInfo) == "function"
      and type(_G.GetEquipmentSetItemIDs) == "function" then
    local n = number(try(GetNumEquipmentSets)) or 0
    for i = 1, n do
      if #out >= 20 then break end
      local name, _, _, isEquipped = all(GetEquipmentSetInfo, i)
      if type(name) == "string" and ns.Context.Usable(name) and name ~= "" then
        local eq = ns.Context.Usable(isEquipped) and isEquipped == true or nil
        local items = readSlotMap(try(GetEquipmentSetItemIDs, name), nil)
        if items then out[#out + 1] = { name = cutText(name, 48), eq = eq, items = items } end
      end
    end
  end
  return out[1] and out or nil
end

local function gearStats(worn)
  local T = _G.C_TooltipInfo
  if not (T and type(T.GetInventoryItem) == "function") then return nil end
  if _G.InCombatLockdown and try(_G.InCombatLockdown) then return nil end
  local loc = _G.GetLocale and try(_G.GetLocale) or nil
  if loc ~= "enUS" and loc ~= "enGB" then return nil end
  local function clean(s)
    if type(s) ~= "string" or not ns.Context.Usable(s) then return "" end
    return (s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""):gsub("[\r\n]+", " "):gsub("^%s+", ""):gsub("%s+$", ""))
  end
  local function keepStat(s)
    if s == "" then return false end
    if s:match("^\"") then return false end
    return s:match("[%d,]+%s*%-%s*[%d,]+%s+%a*%s*[Dd]amage") ~= nil
      or s:match("^Speed%s+[%d%.]+") ~= nil
      or s:match("^%(?[%d%.]+%s+damage per second%)?$") ~= nil
      or s:match("^[%d,]+%s+[Aa]rmor$") ~= nil
      or s:match("^[%d,]+%s+[Bb]lock$") ~= nil
      or s:match("^[%+%-]%d+%%?%s+%a") ~= nil
      or s:match("^Equip:") ~= nil
      or s:match("^Use:") ~= nil
      or s:match("^Chance on hit:") ~= nil
  end
  local out, count = {}, 0
  for slot = 1, 19 do
    local entry = type(worn) == "table" and worn[slot]
    local id = type(entry) == "table" and number(entry[1])
    if id and id > 0 and not out[id] and count < 19 then
      local tip = try(T.GetInventoryItem, "player", slot)
      local lines = type(tip) == "table" and type(tip.lines) == "table" and tip.lines
      if lines then
        local text = ""
        local function addLine(s)
          if not keepStat(s) then return end
          if text == "" then
            text = cutText(s, 240)
          elseif #text + 2 + #s <= 240 then
            text = text .. "; " .. s
          end
        end
        for i, line in ipairs(lines) do
          if i > 1 and type(line) == "table" then
            addLine(clean(line.leftText))
            addLine(clean(line.rightText))
          end
        end
        if text ~= "" then
          out[id] = text
          count = count + 1
        end
      end
    end
  end
  return next(out) ~= nil and out or nil
end

local function partsNow()
  local tRead, tReady = talents()
  local tValid = hasSpentTalents(tRead) or tReady
  local worn = gear()
  return { money = number(try(GetMoney)), xp = number(try(UnitXP, "player")), xpMax = number(try(UnitXPMax, "player")),
    riding = riding(), skills = skills(), gear = worn, gear_stats = gearStats(worn), sets = equipmentSets(),
    bags = bags(), ready = readyNow(), bars = actionBars(),
    questLog = questLog(), addons = loadedAddons(),
    talents = tValid and tRead or nil, talentsValid = tValid, talents_t = tValid and time() or nil }
end
local function readLater()
  if readDue or not (C_Timer and C_Timer.After) then return end
  readDue = true
  C_Timer.After(1, function()
    readDue = false
    local prevT, prevValid, prevTT = inWorld and inWorld.talents, inWorld and inWorld.talentsValid, inWorld and inWorld.talents_t
    local prevStats = inWorld and inWorld.gear_stats
    local ok, parts = pcall(partsNow)
    if ok then
      if not parts.talentsValid and prevValid then
        parts.talents, parts.talentsValid, parts.talents_t = prevT, prevValid, prevTT
      end
      if not parts.gear_stats and prevStats and _G.InCombatLockdown and try(_G.InCombatLockdown) then
        parts.gear_stats = prevStats
      end
      inWorld = parts
    end
  end)
end
local currentChar = nil
local bankOpen, mailOpen, inboxSeen = false, false, false
local bankSnap, mailSnap = nil, nil

local function syncBank()
  local items, now = scanBank(), time()
  bankSnap = { items = items, t = now }
  if type(currentChar) == "table" and type(currentChar.stock) == "table" then
    currentChar.stock.bank, currentChar.stock.bank_t = items, now
  end
end

local function syncMail()
  local items, money = scanMail()
  local now = time()
  mailSnap = { items = items, t = now, money = money }
  if type(currentChar) == "table" and type(currentChar.stock) == "table" then
    currentChar.stock.mail, currentChar.stock.mail_t, currentChar.stock.mail_money = items, now, money
  end
end

local watch = CreateFrame and CreateFrame("Frame")
if watch then
  for _, e in ipairs({ "BAG_UPDATE_DELAYED", "PLAYER_EQUIPMENT_CHANGED", "EQUIPMENT_SETS_CHANGED", "UNIT_INVENTORY_CHANGED", "PLAYER_MONEY", "PLAYER_XP_UPDATE",
    "PLAYER_LEVEL_UP", "SKILL_LINES_CHANGED", "BAG_UPDATE_COOLDOWN", "ACTIONBAR_SLOT_CHANGED", "QUEST_LOG_UPDATE",
    "PLAYER_TALENT_UPDATE", "CHARACTER_POINTS_CHANGED", "TRAIT_CONFIG_UPDATED", "ACTIVE_TALENT_GROUP_CHANGED",
    "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "PLAYERBANKSLOTS_CHANGED", "BAG_UPDATE",
    "MAIL_SHOW", "MAIL_INBOX_UPDATE", "MAIL_CLOSED", "PLAYER_ENTERING_WORLD" }) do pcall(watch.RegisterEvent, watch, e) end
  watch:SetScript("OnEvent", function(_, event, arg1)
    if event == "BANKFRAME_OPENED" then
      bankOpen = true
      pcall(syncBank)
    elseif event == "BANKFRAME_CLOSED" then
      bankOpen = false
    elseif event == "PLAYERBANKSLOTS_CHANGED" then
      if bankOpen then pcall(syncBank) end
    elseif event == "BAG_UPDATE" then
      if bankOpen then
        local bagID = number(arg1)
        if arg1 == nil or (bagID ~= nil and (bagID == (_G.BANK_CONTAINER or -1) or bagID > (NUM_BAG_SLOTS or 4))) then
          pcall(syncBank)
        end
      end
    elseif event == "MAIL_SHOW" then
      mailOpen = true
      if inboxSeen or (number(try(GetInboxNumItems)) or 0) > 0 then pcall(syncMail) end
    elseif event == "MAIL_INBOX_UPDATE" then
      if mailOpen then
        inboxSeen = true
        pcall(syncMail)
      end
    elseif event == "MAIL_CLOSED" then
      mailOpen = false
    elseif event == "PLAYER_ENTERING_WORLD" then
      bankOpen, mailOpen, inboxSeen = false, false, false
    elseif event == "PLAYER_TALENT_UPDATE" or event == "CHARACTER_POINTS_CHANGED"
        or event == "TRAIT_CONFIG_UPDATED" or event == "ACTIVE_TALENT_GROUP_CHANGED" then
      if currentChar then pcall(Stock.Talents, currentChar) end
      if inWorld then readLater() end
    elseif event == "UNIT_INVENTORY_CHANGED" then
      if arg1 == "player" and inWorld then readLater() end
    elseif inWorld then
      readLater()
    end
  end)
end

-- Take stock of the character (char: Journey's record for it). leaving: the game is about to save (logout or
-- /reload), so this session's time goes on its day.
function Stock.Take(char, leaving)
  if type(char) ~= "table" then return end
  if currentChar ~= nil and currentChar ~= char then
    bankOpen, mailOpen, inboxSeen, bankSnap, mailSnap = false, false, false, nil, nil
  end
  currentChar = char
  local level = number(try(UnitLevel, "player")) or number(char.level)
  local atCap = level and level >= maxPlayerLevel()
  local parts = partsNow()
  if leaving and inWorld then
    -- What the logout no longer gives comes from the last read in the world (a /reload's own read wins: it's newer).
    if not ((parts.xpMax or 0) > 0) then parts.xp, parts.xpMax = inWorld.xp, inWorld.xpMax end
    if not ((parts.money or 0) > 0) and inWorld.money then parts.money = inWorld.money end
    if not ((parts.riding or 0) > 0) and inWorld.riding then parts.riding = inWorld.riding end
    -- Their cooldowns went with their bags: an empty read of both is the logout's, not nothing running.
    if not some(parts.bags) and inWorld.ready then parts.ready = inWorld.ready end
    for _, k in ipairs({ "skills", "gear", "gear_stats", "sets", "bags", "bars", "questLog" }) do
      if not some(parts[k]) and inWorld[k] then parts[k] = inWorld[k] end
    end
  elseif not leaving then
    inWorld = parts
  end
  local xp = not atCap and parts.xp or nil
  local xpMax = not atCap and parts.xpMax or nil
  local money = parts.money
  local now = time()
  -- The game can have no talents to give yet at login and none left at logout: keep what was last read.
  local had = type(char.stock) == "table" and char.stock.talents
  local hadValid = hasSpentTalents(had) or (type(had) == "table" and number(char.stock.talents_t) ~= nil)
  local hadT = type(char.stock) == "table" and (number(char.stock.talents_t) or (hasSpentTalents(had) and number(char.stock.t) or nil)) or nil
  if leaving and inWorld and inWorld.talentsValid and (not hadValid or (inWorld.talents_t or 0) > (hadT or 0)) then
    had, hadValid, hadT = inWorld.talents, true, inWorld.talents_t
  end
  -- The save as it reached the disk, which is what Willo holds of this character (none for a new one).
  local held = char.stock
  local heldBank = type(held) == "table" and type(held.bank) == "table" and held.bank or nil
  local heldMail = type(held) == "table" and type(held.mail) == "table" and held.mail or nil
  local read, talentsReady = parts.talents, parts.talentsValid
  local keepTalents = hasSpentTalents(read) or (talentsReady and not leaving)
  char.stock = { t = now, level = level, xp = xp, xpMax = xpMax, money = money, riding = parts.riding,
    skills = parts.skills, rep = reputations(), gear = parts.gear, gear_stats = parts.gear_stats, sets = parts.sets,
    talents = keepTalents and read or (hadValid and had or nil),
    talents_t = keepTalents and now or (hadValid and hadT or nil),
    bags = parts.bags, ready = parts.ready, bars = parts.bars, questLog = parts.questLog, addons = parts.addons,
    bank = bankSnap and bankSnap.items or heldBank,
    bank_t = bankSnap and bankSnap.t or (heldBank and number(held.bank_t)) or nil,
    mail = mailSnap and mailSnap.items or heldMail,
    mail_t = mailSnap and mailSnap.t or (heldMail and number(held.mail_t)) or nil,
    mail_money = mailSnap and mailSnap.money or (heldMail and number(held.mail_money)) or nil }
  -- What's live for Willo counts from the save she holds (Own.lua, LOR-1516): at login or a /reload, the one just
  -- loaded, not this read. Counted from this read, what they've carried since before it never reached her: a new
  -- character's Hearthstone, or anything at all once a logout had saved empty bags (Mike's QA 11/15).
  if not leaving and ns.Own then pcall(ns.Own.Baseline, held) end
  local lv = levelNow(level, xp, xpMax)
  char.days = type(char.days) == "table" and char.days or {}
  local days = char.days
  local line = leaving and session and dayLine(days, session.day)
  if not line then
    local d = date("%Y-%m-%d", now)
    line = dayLine(days, d)
    if not line then
      line = { d = d, m0 = money, l0 = lv, on = 0 }
      days[#days + 1] = line
    end
  end
  line.m, line.l = money, lv
  if leaving then
    if session then line.on = math.floor((tonumber(line.on) or 0) + math.max(0, now - session.from)) end
    session = nil
  else
    session = { day = line.d, from = now }
  end
  while #days > DAYS do table.remove(days, 1) end
end
