-- Live boss kills, personal loot, and group loot rolls inside dungeons/raids (LOR-1468 P4;
-- docs/qa/dungeon-guide.md lines 70-79): emits 0xDC quest pages (event 7 = boss kill, 8 = wanted item looted
-- personally, 9 = wanted item rolled for the group) through Strip.QueuePage. Events come through World.Listen.

local _, ns = ...
local Strip = ns.Strip
local Kills = {}
ns.Kills = Kills

local function now() return (GetTime and GetTime()) or 0 end

local function try(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, a, b, c, d, e, f, g, h = pcall(fn, ...)
  if ok then return a, b, c, d, e, f, g, h end
end

-- Whether the Willo on this PC reads kill/loot pages (LoreForeverJourneyData.skyKills).
function Kills.FromWillo()
  local data = Strip.FromWilloLately()
  return type(data) == "table" and data.skyKills == true
end
Strip.KillsFromWillo = Kills.FromWillo

-- untilT: the loot window's end, WINDOW after the kill, after the fight's end when one went on past it, and past
-- a wanted item's roll (its own time and a beat), so a roll won late still sends its loot (the Architect's hold on #4699).
local WINDOW, ROLL_BEAT = 120, 15
local untilT, inst, patterns = nil, nil, nil

-- This character's boss reminders as Willo last wrote them: {kills = {encounter ids}, items = {item ids}}, else nil.
local function watch()
  local data = Strip.FromWilloLately()
  local w = type(data) == "table" and Strip.WilloChar(data.skyBosses)
  return type(w) == "table" and type(w.kills) == "table" and type(w.items) == "table" and w or nil
end

local function listed(list, id)
  for _, v in ipairs(list) do if v == id then return true end end
  return false
end

-- The dungeon or raid they're in (its map id), else nil.
local function here()
  if not (Strip.On() and Kills.FromWillo()) then return nil end
  local okIn, inInst, kind = pcall(IsInInstance)
  if not (okIn and inInst and (kind == "party" or kind == "raid")) then return nil end
  return tonumber((select(9, pcall(GetInstanceInfo))))
end

-- An item link's id (the first link in a loot line), when this character wants it; else nil.
local function wantedItem(link)
  local id = type(link) == "string" and tonumber((link:match("|Hitem:(%d+)")))
  local w = id and watch()
  return w and listed(w.items, id) and id or nil
end

local function windowOpen()
  return untilT ~= nil and now() <= untilT and inst ~= nil and inst == here()
end

local function extend(to)
  if untilT and to > untilT then untilT = to end
end

-- "You receive loot: %s." in the client's own words (LOOT_ITEM_SELF and its multiple form), never another's loot.
local function isMyLoot(msg)
  if not patterns then
    patterns = {}
    for _, g in ipairs({ "LOOT_ITEM_SELF_MULTIPLE", "LOOT_ITEM_SELF" }) do
      local fmt = _G[g]
      if type(fmt) == "string" then
        fmt = fmt:gsub("%%%d%$", "%%"):gsub("%%s", "\1"):gsub("%%d", "\2"):gsub("%p", "%%%0")
        patterns[#patterns + 1] = "^" .. fmt:gsub("\1", ".+"):gsub("\2", "%%d+")
      end
    end
  end
  for _, p in ipairs(patterns) do
    if msg:match(p) then return true end
  end
  return false
end

local handlers = {
  ENCOUNTER_END = function(encounter, _, _, _, success)
    local id = ns.Context.Usable(encounter) and tonumber(encounter)
    if not ((success == 1 or success == true) and id and id > 0 and id <= 0xFFFFFF) then return end
    local currentInst = here()
    local w = currentInst and watch()
    if not (w and listed(w.kills, id)) then return end
    untilT, inst = now() + WINDOW, currentInst
    Strip.QueuePage(7, id, true)
  end,
  PLAYER_REGEN_ENABLED = function()
    if windowOpen() then extend(now() + WINDOW) end
  end,
  CHAT_MSG_LOOT = function(msg)
    if not (type(msg) == "string" and ns.Context.Usable(msg) and windowOpen() and isMyLoot(msg)) then return end
    local id = wantedItem(msg)
    if id then Strip.QueuePage(8, id, true) end
  end,
  START_LOOT_ROLL = function(rollID, rollTime)
    if not windowOpen() then return end
    local id = wantedItem(try(GetLootRollItemLink, rollID))
    if not id then return end
    local secs = tonumber(rollTime)
    extend(now() + (secs and secs > 0 and math.min(secs / 1000, 300) or 60) + ROLL_BEAT)
    Strip.QueuePage(9, id, true)
  end,
}

if ns.World and ns.World.Listen then
  for e, fn in pairs(handlers) do ns.World.Listen(e, fn) end
end
