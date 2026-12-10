-- Cross-linked discovery hover tooltips & bidirectional relation index for Found (LOR-1762 Phase 4, Pick 5A).
-- Surfaces Linked Quests (Heard / Found / Not yet found) and Related People / Places / Items in native GameTooltip
-- across Person, Place, Quest, and Item cards and tiles, while staying combat-safe and spoiler-conscious.

local _, ns = ...
local Book = ns.Book
local L, T = ns.L, ns.Theme

local BookLinks = {}
ns.BookLinks = BookLinks

local MAX_QUESTS = 4
local MAX_OTHERS = 4

local KIND_GROUP = {
  quest = "quests",
  npc = "people",
  zone = "places",
  city = "places",
  dungeon = "places",
  subzone = "places",
  item = "items",
  topic = "topics",
}

local function esc(s) return (tostring(s or ""):gsub("|", "||")) end
local function entries() return ns.DB and ns.DB.entries or {} end
local function zones() return ns.DB and ns.DB.zones or {} end
local function heard(key) return ns.Voice and ns.Voice.Heard and ns.Voice.Heard(key) or false end
local function isFound(key) return ns.Collection and ns.Collection.IsFound and ns.Collection.IsFound(key) or false end

local function formatDur(secs)
  secs = tonumber(secs)
  if not secs or secs <= 0 then return nil end
  secs = math.floor(secs + 0.5)
  return string.format("%d:%02d", math.floor(secs / 60), secs % 60)
end

-- Lazy bidirectional adjacency map built from ns.DB.entries[*].rel; invalidated on DB swap or Book.Forget().
local linkMap, linkSource

function BookLinks.Forget()
  linkMap, linkSource = nil, nil
end

local function ensureIndex()
  local db = entries()
  if linkMap and linkSource == db then return linkMap end
  local map, seen = {}, {}
  local function addEdge(a, b)
    if a == b or not (db[a] and db[b]) then return end
    if db[b].hide then return end
    local s = seen[a]
    if not s then s = {}; seen[a] = s; map[a] = {} end
    if not s[b] then
      s[b] = true
      local list = map[a]
      list[#list + 1] = b
    end
  end
  -- Pass 1: preserve explicit forward e.rel ordering first.
  local allKeys = {}
  for k, e in pairs(db) do
    if type(e) == "table" and not e.hide then
      allKeys[#allKeys + 1] = k
      if type(e.rel) == "table" then
        for _, rk in ipairs(e.rel) do
          if type(rk) == "string" then addEdge(k, rk) end
        end
      end
    end
  end
  -- Pass 2: add deterministic reverse edges so e.g. NPC <-> Quest works even when only Quest lists the NPC.
  table.sort(allKeys)
  for _, k in ipairs(allKeys) do
    local e = db[k]
    if type(e.rel) == "table" then
      for _, rk in ipairs(e.rel) do
        if type(rk) == "string" then addEdge(rk, k) end
      end
    end
  end
  linkMap, linkSource = map, db
  return map
end

local function reachableEntry(key, e)
  if not (e and not e.hide) then return false end
  if Book.IsReachable then return Book.IsReachable(key, e) end
  return true
end

-- Returns grouped reachable related entries for `key`:
--   { quests = { { key, name, state } }, people = {...}, places = {...}, items = {...}, topics = {...} }
-- Non-quest groups include only discovered entries so secret NPCs/items stay unspoiled.
-- Quests include Heard / Found / Not yet found states (matching locked 5A spec).
function BookLinks.Related(key)
  local out = { quests = {}, people = {}, places = {}, items = {}, topics = {} }
  if not key then return out end
  local map = ensureIndex()
  local list = map[key]
  if not list then return out end
  local db = entries()
  local selfEntry = db[key]
  for _, rk in ipairs(list) do
    local re = db[rk]
    local grp = re and KIND_GROUP[re.t]
    if grp and reachableEntry(rk, re) then
      local found = isFound(rk)
      if grp == "quests" then
        -- Never spoil unfound follow-up quests when hovering a Quest card or Storyline row (Storyline anti-spoiler rule).
        if found or (selfEntry and selfEntry.t ~= "quest") then
          local st = heard(rk) and "heard" or (found and "found" or "unfound")
          out.quests[#out.quests + 1] = { key = rk, name = re.n or rk, state = st }
        end
      elseif found then
        out[grp][#out[grp] + 1] = {
          key = rk,
          name = re.n or rk,
          kind = grp,
          isParentZone = (selfEntry and selfEntry.z and rk == ("zone:" .. selfEntry.z)) and true or false,
        }
      end
    end
  end
  local rank = { heard = 1, found = 2, unfound = 3 }
  table.sort(out.quests, function(a, b)
    if rank[a.state] ~= rank[b.state] then return rank[a.state] < rank[b.state] end
    if a.name ~= b.name then return a.name < b.name end
    return a.key < b.key
  end)
  for _, gName in ipairs({ "people", "places", "items", "topics" }) do
    table.sort(out[gName], function(a, b)
      if (a.isParentZone or false) ~= (b.isParentZone or false) then return not a.isParentZone end
      if a.name ~= b.name then return a.name < b.name end
      return a.key < b.key
    end)
  end
  return out
end

-- Reachable linked quest count for a discovered entry (used for compact NPC card subtitles).
function BookLinks.QuestCount(key)
  if not key then return 0 end
  local map = ensureIndex()
  local list = map[key]
  if not list then return 0 end
  local db, n = entries(), 0
  for _, rk in ipairs(list) do
    local re = db[rk]
    if re and re.t == "quest" and reachableEntry(rk, re) then n = n + 1 end
  end
  return n
end

local function relatedEntities(rel, selfType)
  local raw = {}
  local order
  if selfType == "npc" then
    order = { "places", "items", "people", "topics" }
  elseif selfType == "item" then
    order = { "people", "places", "topics", "items" }
  elseif selfType == "quest" then
    order = { "people", "places", "items", "topics" }
  else
    order = { "people", "items", "places", "topics" }
  end
  local nonParent = 0
  for _, gName in ipairs(order) do
    for _, it in ipairs(rel[gName] or {}) do
      raw[#raw + 1] = it
      if not it.isParentZone then nonParent = nonParent + 1 end
    end
  end
  local picks = {}
  for _, it in ipairs(raw) do
    -- Skip repeating the entry's own parent zone when other related entries exist.
    if not (it.isParentZone and nonParent > 0) then
      picks[#picks + 1] = it
    end
  end
  if #picks == 0 then return nil, nil end
  local hasPeople, hasPlaces, hasItems, hasTopics = false, false, false, false
  for i = 1, math.min(#picks, MAX_OTHERS) do
    local k = picks[i].kind
    if k == "people" then hasPeople = true
    elseif k == "places" then hasPlaces = true
    elseif k == "items" then hasItems = true
    elseif k == "topics" then hasTopics = true end
  end
  local heading
  if hasPeople and not hasPlaces and not hasItems and not hasTopics then
    heading = L["Key People"]
  elseif hasPlaces and not hasPeople and not hasItems and not hasTopics then
    heading = L["Related Places"]
  elseif hasItems and not hasPeople and not hasPlaces and not hasTopics then
    heading = L["Related Items"]
  elseif (hasPlaces or hasItems) and not hasPeople and not hasTopics then
    heading = L["Related Places & Items"]
  else
    heading = L["Related Entries"]
  end
  return heading, picks
end

local function tipTitleColor(key)
  local q = ns.Collection and ns.Collection.Quality and ns.Collection.Quality(key)
  if q and q >= 2 and _G.ITEM_QUALITY_COLORS and _G.ITEM_QUALITY_COLORS[q] then
    local c = _G.ITEM_QUALITY_COLORS[q]
    return c.r or 1, c.g or 0.82, c.b or 0
  end
  return 1, 0.82, 0
end

local function addDouble(left, right, lr, lg, lb, rr, rg, rb)
  if GameTooltip.AddDoubleLine then
    GameTooltip:AddDoubleLine(left, right, lr, lg, lb, rr, rg, rb)
  else
    GameTooltip:AddLine(left .. "  " .. right, lr, lg, lb)
  end
end

-- Renders the cross-linked GameTooltip (Pick 5A) for any Found card or tile.
-- Combat-lockdown safe: never touches protected frames or secure APIs, and bails cleanly if tooltip is forbidden.
function BookLinks.ShowTooltip(owner, key, kind, foundFlag, isSealed)
  if not (GameTooltip and owner) then return end
  if GameTooltip.IsForbidden and GameTooltip:IsForbidden() then return end
  GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
  if not foundFlag then
    GameTooltip:AddLine(L["Not found yet"])
    T.Tip(Book.BlankHint and Book.BlankHint(kind) or "", "tipDim", true)
    GameTooltip:Show()
    return
  end

  local e = key and entries()[key]
  if not e then GameTooltip:Hide(); return end

  local tr, tg, tb = tipTitleColor(key)
  GameTooltip:AddLine(esc(e.n), tr, tg, tb)

  -- Kind · Rarity · Zone/Place subtitle line.
  local dotSep = ns.Lang.Dotted(" · ")
  local subParts = {}
  local kl = ns.Page and ns.Page.KindLabel and ns.Page.KindLabel(e.t) or ""
  if kl ~= "" then subParts[#subParts + 1] = esc(kl) end
  if e.t == "item" then
    local q = ns.Collection and ns.Collection.Quality and ns.Collection.Quality(key)
    local qName = q and q >= 2 and _G["ITEM_QUALITY" .. q .. "_DESC"]
    if type(qName) == "string" and qName ~= "" then subParts[#subParts + 1] = esc(qName) end
  end
  local rec = ns.Collection and ns.Collection.Found and ns.Collection.Found(key)
  local z = e.z and zones()[e.z]
  local place = rec and type(rec.place) == "string" and rec.place ~= "" and rec.place ~= e.n and rec.place or nil
  local zName = z and type(z.n) == "string" and z.n ~= "" and z.n ~= e.n and z.n or nil
  if place and zName and place ~= zName then
    subParts[#subParts + 1] = esc(place) .. ", " .. esc(zName)
  elseif place or zName then
    subParts[#subParts + 1] = esc(place or zName)
  end
  if #subParts > 0 then
    GameTooltip:AddLine(table.concat(subParts, dotSep), 0.90, 0.86, 0.74, true)
  end

  -- Discovery / narration status line.
  local UI = ns.UI
  local playable = UI and ((UI.StoryAudio and UI.StoryAudio(key)) or (UI.CanQueue and UI.CanQueue(key))) and true or false
  local isHeard = heard(key)
  local dur = playable and formatDur(ns.Voice and ns.Voice.ClipLength and ns.Voice.ClipLength(key)) or nil
  local durSuffix = dur and (" (" .. dur .. ")") or ""
  if isHeard then
    T.Tip(L["Heard"] .. durSuffix, "tipGood")
  elseif playable then
    T.Tip(L["Found"] .. dotSep .. L["Unheard"] .. durSuffix, "tipLive")
  else
    T.Tip(L["Found"], "tipText")
  end
  if isSealed then
    T.Tip(L["A passage here opens further along a storyline you're on."], "tipDim", true)
  end

  -- Cross-linked sections (Linked Quests + Related People/Places/Items).
  local rel = BookLinks.Related(key)
  local hasSections = false
  if #rel.quests > 0 then
    hasSections = true
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(string.format(L["Linked Quests (%d)"], #rel.quests), 1, 0.82, 0)
    local shown = math.min(#rel.quests, MAX_QUESTS)
    for i = 1, shown do
      local q = rel.quests[i]
      local left = "- " .. esc(q.name)
      if q.state == "heard" then
        addDouble(left, L["Heard"], 1, 1, 1, 0.498, 0.875, 0.498)
      elseif q.state == "found" then
        addDouble(left, L["Found"], 1, 1, 1, 0.94, 0.90, 0.78)
      else
        addDouble(left, L["Not yet found"], 0.616, 0.616, 0.616, 0.616, 0.616, 0.616)
      end
    end
    if #rel.quests > MAX_QUESTS then
      local rem = #rel.quests - MAX_QUESTS
      T.Tip(string.format(rem == 1 and L["+%d more quest"] or L["+%d more quests"], rem), "tipDim")
    end
  end

  local relHeading, relItems = relatedEntities(rel, e.t)
  if relHeading and relItems and #relItems > 0 then
    hasSections = true
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(relHeading, 1, 0.82, 0)
    local names = {}
    local shown = math.min(#relItems, MAX_OTHERS)
    for i = 1, shown do names[#names + 1] = esc(relItems[i].name) end
    local line = table.concat(names, dotSep)
    if #relItems > MAX_OTHERS then
      line = line .. dotSep .. string.format(L["+%d more"], #relItems - MAX_OTHERS)
    end
    GameTooltip:AddLine(line, 0.94, 0.91, 0.82, true)
  end

  if hasSections then GameTooltip:AddLine(" ") end
  T.Tip(L["Click: open its page. Shift-click: add to your playlist. Right-click: options."], "tipDim", true)
  GameTooltip:Show()
end
