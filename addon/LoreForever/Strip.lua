-- Live game info for the companion app (LOR-416): Willo's sky, rings of stars in a blue mist over the minimap
-- (Sky.lua), that the Lore Forever companion on this PC reads several times a second, so Willo knows where you are and
-- what you're fighting right away instead of after a /reload. Off until the player turns on Live game info in Willo, and
-- then hidden until it's needed: while they hold Willo's talk key to ask (Strip.Ask), for a big moment, or while
-- something goes round the ring to her (Strip.SetRing), unless they keep it up (Strip.Always, LOR-1126).
-- (LOR-57: SavedVariables reach the disk only on /reload or logout, the chat log only at logout, and add-ons can't
-- follow the combat log, so nothing else gets game state out while you play.)
--
-- This file makes the 45 bytes below (Strip.Payload) and schedules the 5-byte outer ring (Sky.RING); Sky.lua paints
-- them. Domain event listeners for kills/loot and live profession skills live in Kills.lua and Skills.lua.
-- The payload, format 2 (numbers big-endian; format 1 was bytes 0-19 and its CRC, in 4 rows):
--   0      0xA2: 0xA marks live game info, 2 is the format
--   1      frame counter: +1 at every repaint (at least once a second, HEARTBEAT), back to 0 after 255
--   2-3    map: C_Map.GetBestMapForUnit("player"), 0 unknown
--   4-5    instance: GetInstanceInfo()'s map ID (0 Eastern Kingdoms, 1 Kalimdor, a dungeon's own), 65535 unknown
--   6-7    subzone: CRC-16 of GetSubZoneText()'s UTF-8 bytes, 0 none
--   8      your level
--   9      your health in percent, 255 unknown (the game may not say in combat)
--   10-12  target NPC ID, from its GUID: 0 no target, or not a creature
--   13     target level: 0 no target, 255 "??" (too high to show)
--   14     target: its reaction to you (UnitReaction, 1 hated to 8 exalted; 0 unknown) in bits 0-3, its
--          classification in bits 4-6 (CLASSES; 7 any other), bit 7 another player
--   15     flags (FLAG): in combat, dead or a ghost, resting, on a flight, in a raid, target dead, has a target,
--          busy (a Lore Forever narration playing, its playlist between two, an arrival settling, or another voice
--          add-on speaking/in dispatch grace)
--   16-18  tracked quest ID: the first one watched, 0 none
--   19     group size (GetNumGroupMembers): 0 solo
--   20     near: the highest level among hostile nameplates in the last NEAR seconds, 0 none, 255 "??"
--   21-24  target lore: CRC-32 (zlib's) of the lore entry key the target has (an npc or topic entry: "Riverpaw
--          Gnoll" is topic:gnoll), 0 none
--   25-28  place lore: CRC-32 of the entry key for where you are (subzone, else zone; zone, city, dungeon or subzone
--          entries), 0 none
--   29-30  CRC-16/CCITT-FALSE (polynomial 0x1021, start 0xFFFF) of bytes 0-28
-- After it, in cells format 2 leaves black, the target trailer:
--   31-33  the target's model file id (PlayerModel:GetModelFileID, Giver.ModelOf), 0 unknown, not loaded yet, a player
--   34     UnitSex("target") in bits 0-1 (0 unknown, 1 neither, 2 male, 3 female), its creature type in bits 2-6
--          (CreatureType ids: 1 beast, 2 dragonkin, 3 demon, 4 elemental, 5 giant, 6 undead, 7 humanoid, 8 critter,
--          9 mechanical, 10 not specified; 0 unknown), bit 7 ownership unknown (for a Willo with skyTarget)
--   35     CRC-8 (polynomial 0x07, start 0xFF) of bytes 10-12 and 31-34: the trailer is about this target
-- Then what a narration is doing (LOR-471, LOR-1913, Strip.Narration), all zeros meaning none plays:
--   36     bit 7 playing, bit 6 auto, bit 5 remaining-time mode, bits 0-3 time high bits
--   37     the time's low byte: seconds, 0 to 4095
--   38-40  the recording playing: low 24 bits of the CRC-32 of its path (Voice.lastClip.path), 0 none (or Spoken)
--   41-42  CRC-16 of bytes 36-40
-- Then the target's line of work (Strip.Role):
--   43     ROLES' number in bits 0-4; for a Willo with skyTarget (LOR-1517), bits 5-7 carry controlled/yours/outOfReach
--   44     CRC-8 of bytes 10-12 and 43 (0 when byte 43 is 0)
-- Beside the 45 bytes, since 0.19, the sky's outer ring carries 5 bytes of its own (Sky.RING, companion/lore_companion/sky.py).

local _, ns = ...
local Strip = {}
ns.Strip = Strip

Strip.MARK = 0xA2
local MIN_GAP, HEARTBEAT = 0.1, 1   -- seconds: at most ten repaints a second, at least one
local NEAR = 5                       -- seconds a hostile nameplate's level counts after it was seen
local WILLO_FRESH = 14 * 86400
local CLASSES = { normal = 0, elite = 1, rare = 2, rareelite = 3, worldboss = 4, trivial = 5, minus = 6 }
local FLAG = { combat = 1, dead = 2, resting = 4, taxi = 8, raid = 16, targetDead = 32, target = 64, busy = 128 }
local TARGET_LORE = { npc = true, topic = true }
local PLACE_LORE = { zone = true, city = true, dungeon = true, subzone = true }
local EVENTS = { "PLAYER_ENTERING_WORLD", "ZONE_CHANGED", "ZONE_CHANGED_INDOORS", "ZONE_CHANGED_NEW_AREA",
  "PLAYER_LEVEL_UP", "UNIT_HEALTH", "UNIT_MAXHEALTH", "PLAYER_TARGET_CHANGED", "UNIT_LEVEL", "UNIT_FACTION",
  "UNIT_CLASSIFICATION_CHANGED", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "PLAYER_DEAD", "PLAYER_ALIVE",
  "PLAYER_UNGHOST", "PLAYER_UPDATE_RESTING", "PLAYER_CONTROL_LOST", "PLAYER_CONTROL_GAINED", "GROUP_ROSTER_UPDATE",
  "QUEST_WATCH_LIST_CHANGED", "QUEST_WATCH_UPDATE", "QUEST_LOG_UPDATE", "DISPLAY_SIZE_CHANGED", "UI_SCALE_CHANGED",
  "NAME_PLATE_UNIT_ADDED", "SCREENSHOT_STARTED", "SCREENSHOT_SUCCEEDED", "SCREENSHOT_FAILED", "PLAYER_MONEY" }

local function S() return (LoreForeverDB and LoreForeverDB.settings) or {} end
local function now() return (GetTime and GetTime()) or 0 end
local function tell(line) DEFAULT_CHAT_FRAME:AddMessage(ns.Theme.CHAT_PREFIX .. line) end

local function try(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, a, b, c, d, e, f, g, h = pcall(fn, ...)
  if ok then return a, b, c, d, e, f, g, h end
end

local function int(v, max)
  if not ns.Context.Usable(v) or type(v) ~= "number" or v ~= v then return nil end
  v = math.floor(v + 0.5)
  if v < 0 or v > max then return nil end
  return v
end

local function yes(v) return ns.Context.Usable(v) and v and v ~= 0 or false end
local function inFight() return yes(try(InCombatLockdown)) or yes(try(UnitAffectingCombat, "player")) end

local function put(out, v, n)   -- v as n big-endian bytes
  for i = n - 1, 0, -1 do out[#out + 1] = math.floor(v / 256 ^ i) % 256 end
end

-- CRC-16/CCITT-FALSE, CRC-32 (zlib), and CRC-8 with plain arithmetic (Lua 5.1 has no bitops).
local function xor(a, b)
  local r, place = 0, 1
  while a > 0 or b > 0 do
    local x, y = a % 2, b % 2
    if x ~= y then r = r + place end
    a, b, place = (a - x) / 2, (b - y) / 2, place * 2
  end
  return r
end
Strip.xor = xor

local CRC, CRC32, CRC8 = {}, {}, {}
for i = 0, 255 do
  local c16, c32, c8 = i * 256, i, i
  for _ = 1, 8 do
    c16 = c16 >= 0x8000 and xor((c16 * 2) % 0x10000, 0x1021) or (c16 * 2) % 0x10000
    c32 = c32 % 2 == 1 and xor(math.floor(c32 / 2), 0xEDB88320) or math.floor(c32 / 2)
    c8 = c8 >= 0x80 and xor((c8 * 2) % 256, 0x07) or (c8 * 2) % 256
  end
  CRC[i], CRC32[i], CRC8[i] = c16, c32, c8
end

function Strip.CRC(bytes)
  local crc, isStr = 0xFFFF, type(bytes) == "string"
  for i = 1, #bytes do
    local b = isStr and bytes:byte(i) or bytes[i]
    crc = xor(CRC[xor(math.floor(crc / 256), b)], (crc % 256) * 256)
  end
  return crc
end

function Strip.CRC32(s)
  local crc = 0xFFFFFFFF
  for i = 1, #s do
    crc = xor(CRC32[xor(crc % 256, s:byte(i))], math.floor(crc / 256))
  end
  return xor(crc, 0xFFFFFFFF)
end

function Strip.CRC8(bytes)
  local crc = 0xFF
  for _, b in ipairs(bytes) do crc = CRC8[xor(crc, b)] end
  return crc
end

-- Willo Data.lua capability gates -------------------------------------------------------------------------------

function Strip.FromWilloLately()
  local data = _G.LoreForeverJourneyData
  if type(data) ~= "table" then return nil end
  local made, t = tonumber(data.generated), try(time)
  if not (made and t) or t - made > WILLO_FRESH then return nil end
  return data
end

local function willoFlag(key)
  local data = _G.LoreForeverJourneyData
  return type(data) == "table" and data[key] == true
end

function Strip.TargetFromWillo() return willoFlag("skyTarget") end
function Strip.SpotFromWillo() return willoFlag("skySpot") end
function Strip.OnFromWillo() return willoFlag("liveGame") end
function Strip.AlwaysFromWillo() return willoFlag("skyAlways") end

function Strip.ChimeFromWillo()
  local data = Strip.FromWilloLately()
  if not data or (data.chimeIns ~= "big" and data.chimeIns ~= "small") then return nil end
  return data.chimeIns
end

function Strip.PairsFromWillo()
  local data = _G.LoreForeverJourneyData
  return type(data) == "table" and (tonumber(data.chimePages) or 0) >= 2
end

function Strip.QuestsFromWillo()
  local data = Strip.FromWilloLately()
  return type(data) == "table" and data.skyQuests == true
end

function Strip.PinsFromWillo()
  local data = Strip.FromWilloLately()
  return type(data) == "table" and data.skyPins == true
end

function Strip.PinsAckFromWillo()
  local data = Strip.FromWilloLately()
  return type(data) == "table" and data.skyPinAck == true
end

function Strip.TalentsFromWillo()
  local data = Strip.FromWilloLately()
  return type(data) == "table" and data.skyTalents == true
end

function Strip.QuestProgressFromWillo()
  local data = Strip.FromWilloLately()
  return type(data) == "table" and data.skyQuestProgress == true
end

function Strip.WilloChar(tbl)
  if not (ns.Journey and ns.Journey.WilloChar) then return nil end
  return ns.Journey.WilloChar(tbl)
end

-- 45-byte inner payload -----------------------------------------------------------------------------------------

local loreHashes, targetLore, place, nearSeen, clipHashes = {}, {}, {}, {}, {}
local subzone = { text = nil, hash = 0 }
local targetModel, targetWork = { guid = nil, id = 0 }, { guid = nil, role = 0 }

local function loreHash(key, types)
  local e = type(key) == "string" and ns.DB and ns.DB.entries and ns.DB.entries[key]
  if not (e and types[e.t] and not e.hide) then return 0 end
  loreHashes[key] = loreHashes[key] or Strip.CRC32(key)
  return loreHashes[key]
end

local function targetLoreHash(has, isPlayer)
  local eng = ns.engine
  if not has or isPlayer or not eng then return 0 end
  local name = try(UnitName, "target")
  if not ns.Context.Usable(name) or type(name) ~= "string" or name == "" then return 0 end
  if targetLore[name] == nil then
    local ok, key = pcall(eng.KeyForName, eng, name)
    targetLore[name] = loreHash(ok and key or nil, TARGET_LORE)
  end
  return targetLore[name]
end

local function placeLoreHash()
  local eng = ns.engine
  if not eng then return 0 end
  local sub, zone = try(GetSubZoneText), try(GetRealZoneText)
  sub = ns.Context.Usable(sub) and type(sub) == "string" and sub ~= "" and sub or nil
  zone = ns.Context.Usable(zone) and type(zone) == "string" and zone ~= "" and zone or nil
  local id = tostring(sub) .. "\n" .. tostring(zone)
  if place.id == id then return place.hash end
  local hash = 0
  if sub then
    local ok, key = pcall(eng.SubzoneKey, eng, sub, zone)
    hash = loreHash(ok and key or nil, PLACE_LORE)
    if hash == 0 then
      local okArea, area = pcall(eng.AreaKey, eng, sub, zone)
      hash = loreHash(okArea and area or nil, PLACE_LORE)
    end
  end
  if hash == 0 and zone then
    local ok, zk = pcall(eng.ZoneKey, eng, zone)
    hash = loreHash(ok and zk and ("zone:" .. zk) or nil, PLACE_LORE)
  end
  place.id, place.hash = id, hash
  return hash
end

local function nearLevel()
  local t, NP, best = now(), _G.C_NamePlate, 0
  local plates = NP and try(NP.GetNamePlates)
  for _, p in ipairs(type(plates) == "table" and plates or {}) do
    local unit = type(p) == "table" and (p.namePlateUnitToken or (type(p.UnitFrame) == "table" and p.UnitFrame.unit))
    if type(unit) == "string" and not yes(try(UnitIsPlayer, unit)) and not yes(try(UnitIsDead, unit)) then
      local reaction, lv = try(UnitReaction, unit, "player"), try(UnitLevel, unit)
      if ns.Context.Usable(reaction) and type(reaction) == "number" and reaction <= 3
          and ns.Context.Usable(lv) and type(lv) == "number" and (lv > 0 or lv == -1) then
        best = math.max(best, lv == -1 and 255 or math.min(254, lv))
      end
    end
  end
  if best > 0 then nearSeen[#nearSeen + 1] = { best, t } end
  local keep, out = {}, 0
  for _, s in ipairs(nearSeen) do
    if t - s[2] <= NEAR then
      keep[#keep + 1] = s
      out = math.max(out, s[1])
    end
  end
  nearSeen = keep
  return out
end

local function busy()
  local UI, V = ns.UI, ns.Voice
  if UI and UI.IsBusy then
    local ok, playing = pcall(UI.IsBusy)
    if ok and playing then return true end
  end
  if V and V.ArrivalPending then
    local okA, due = pcall(V.ArrivalPending)
    if okA and due then return true end
  end
  if V and V.OtherVoiceBusy then
    local okO, other = pcall(V.OtherVoiceBusy)
    if okO and other then return true end
  end
  return false
end

function Strip.Narration()
  local UI, V = ns.UI, ns.Voice
  if not (UI and V and (UI.speaking or (UI.pl and UI.pl.state == "playing"))) then
    if V and V.SpokenSpeaking then
      local okS, speaking = pcall(V.SpokenSpeaking)
      if okS and speaking then return 128 + 64, 0, 0 end
    end
    return 0, 0, 0
  end
  local flags = 128
  local okAuto, auto = pcall(V.AutoPlayingNow or function() end)
  if okAuto and auto then flags = flags + 64 end
  local secs, last = 0, V.lastClip
  local okPos, pos, dur = pcall(V.Position or function() end)
  if okPos and type(pos) == "number" and type(dur) == "number" and dur >= pos then
    flags, secs = flags + 32, dur - pos
  elseif type(last) == "table" and type(last.started) == "number" then
    secs = now() - last.started
  end
  secs = math.max(0, math.min(4095, math.floor(secs + 0.5)))
  local path, clip = type(last) == "table" and last.path, 0
  if type(path) == "string" then
    clipHashes[path] = clipHashes[path] or Strip.CRC32(path) % 0x1000000
    clip = clipHashes[path]
  end
  return flags + math.floor(secs / 256), secs % 256, clip
end

local function subzoneHash()
  local text = try(GetSubZoneText)
  if not ns.Context.Usable(text) or type(text) ~= "string" or text == "" then return 0 end
  if text ~= subzone.text then subzone.text, subzone.hash = text, Strip.CRC(text) end
  return subzone.hash
end

local function trackedQuest()
  local QL = _G.C_QuestLog
  if QL and QL.GetQuestIDForQuestWatchIndex then
    return int(try(QL.GetQuestIDForQuestWatchIndex, 1), 0xFFFFFF) or 0
  end
  if (tonumber(try(GetNumQuestWatches)) or 0) < 1 then return 0 end
  local line = try(GetQuestIndexForWatch, 1)
  local info = line and QL and QL.GetInfo and try(QL.GetInfo, line)
  if type(info) == "table" then return int(info.questID, 0xFFFFFF) or 0 end
  local r = line and { pcall(GetQuestLogTitle, line) }
  return int(r and r[1] and r[9], 0xFFFFFF) or 0
end

local function npcID(guid, pets)
  if not ns.Context.Usable(guid) or type(guid) ~= "string" then return 0 end
  local kind, id = guid:match("^(%a+)%-%d+%-%d+%-%d+%-%d+%-(%d+)%-")
  if kind ~= "Creature" and kind ~= "Vehicle" and not (pets and kind == "Pet") then return 0 end
  return int(tonumber(id), 0xFFFFFF) or 0
end

local REACH = 4
local function outOfReach()
  if type(_G.CheckInteractDistance) ~= "function" then return false end
  if inFight() then return false end
  local ok, near = pcall(_G.CheckInteractDistance, "target", REACH)
  if not ok or not ns.Context.Usable(near) then return false end
  return near == false or near == 0
end

local function whoBits(isPlayer)
  local controlled = isPlayer or yes(try(UnitPlayerControlled, "target"))
  local bits = controlled and 32 or 0
  local ownerUnknown = false
  if isPlayer then
    if yes(try(UnitIsUnit, "target", "player")) then bits = bits + 64 end
  elseif controlled then
    local isPet = yes(try(UnitIsUnit, "target", "pet"))
    local okOwner, isOwner = false, nil
    if not isPet and type(_G.UnitIsOwnerOrControllerOfUnit) == "function" then
      okOwner, isOwner = pcall(_G.UnitIsOwnerOrControllerOfUnit, "player", "target")
    end
    if isPet or (okOwner and yes(isOwner)) then
      bits = bits + 64
    else
      local confirmedTheirs = yes(try(_G.UnitIsOtherPlayersPet, "target"))
        or (okOwner and ns.Context.Usable(isOwner) and (isOwner == false or isOwner == 0))
      ownerUnknown = not confirmedTheirs
    end
  end
  if outOfReach() then bits = bits + 128 end
  return bits, ownerUnknown
end

local function targetModelID(has, isPlayer)
  local guid = has and not isPlayer and try(UnitGUID, "target")
  if not (ns.Context.Usable(guid) and type(guid) == "string") then
    targetModel.guid, targetModel.id = nil, 0
    return 0
  end
  if targetModel.guid ~= guid then
    targetModel.guid, targetModel.id = guid, 0
    local G = ns.Giver
    if G and G.ModelOf then
      pcall(G.ModelOf, "target", function(fileID)
        if targetModel.guid ~= guid then return end
        targetModel.id = int(fileID, 0xFFFFFF) or 0
        if Strip.Touch then Strip.Touch() end
      end, "strip")
    end
  end
  return targetModel.id
end

local CREATURE_TYPES = { Beast = 1, Dragonkin = 2, Demon = 3, Elemental = 4, Giant = 5, Undead = 6, Humanoid = 7,
  Critter = 8, Mechanical = 9, ["Not specified"] = 10, Totem = 11, ["Non-combat Pet"] = 12, ["Gas Cloud"] = 13 }

function Strip.CreatureType(unit)
  local name, id = try(UnitCreatureType, unit)
  if ns.Context.Usable(id) and type(id) == "number" then return int(id, 31) or 0 end
  return ns.Context.Usable(name) and CREATURE_TYPES[name] or 0
end

local function creatureType(has, isPlayer)
  if not has or isPlayer then return 0 end
  return Strip.CreatureType("target")
end

-- companion/lore_companion/strip.py ROLES has the same numbers.
Strip.ROLES = { guard = 1, gryphon = 2, windrider = 3, hippogryph = 4, bat = 5, flight = 6, innkeeper = 7, banker = 8,
  auctioneer = 9, stable = 10, vendor = 11, trainer = 12, quartermaster = 13, battlemaster = 14, guildmaster = 15,
  untitled = 16 }
local TITLE_ROLES = {
  { "gryphon master", "gryphon" }, { "wind rider master", "windrider" }, { "hippogryph master", "hippogryph" },
  { "bat handler", "bat" }, { "flight master", "flight" }, { "innkeeper", "innkeeper" }, { "banker", "banker" },
  { "auctioneer", "auctioneer" }, { "stable master", "stable" }, { "battlemaster", "battlemaster" },
  { "guild master", "guildmaster" }, { "tabard", "guildmaster" }, { "quartermaster", "quartermaster" },
  { "trainer", "trainer" }, { "weapon master", "trainer" },
  { "vendor", "vendor" }, { "merchant", "vendor" }, { "goods", "vendor" }, { "suppl", "vendor" }, { "smith", "vendor" },
  { "armorer", "vendor" }, { "bowyer", "vendor" }, { "fletcher", "vendor" }, { "reagent", "vendor" },
  { "poison", "vendor" }, { "food", "vendor" }, { "drink", "vendor" }, { "baker", "vendor" }, { "butcher", "vendor" },
  { "grocer", "vendor" }, { "trade", "vendor" }, { "weapon", "vendor" }, { "monger", "vendor" },
}
local NAME_WORDS = { guard = "guard", guards = "guard", guardsman = "guard", guardian = "guard", grunt = "guard",
  sentinel = "guard", watcher = "guard", bluffwatcher = "guard", deathguard = "guard", patroller = "guard",
  mountaineer = "guard", peacekeeper = "guard", watchman = "guard", sentry = "guard", innkeeper = "innkeeper",
  banker = "banker", auctioneer = "auctioneer", battlemaster = "battlemaster", quartermaster = "quartermaster" }
local NAME_TITLES = { { "gryphon master", "gryphon" }, { "wind rider master", "windrider" },
  { "hippogryph master", "hippogryph" }, { "bat handler", "bat" }, { "flight master", "flight" },
  { "stable master", "stable" } }

function Strip.Role(name, title)
  local t = type(title) == "string" and title:lower() or ""
  local n = type(name) == "string" and name:lower() or ""
  if t ~= "" and not t:find("^level ") then
    for _, r in ipairs(TITLE_ROLES) do
      if t:find(r[1], 1, true) then return Strip.ROLES[r[2]] end
    end
  end
  for _, r in ipairs(NAME_TITLES) do
    if n:find(r[1], 1, true) then return Strip.ROLES[r[2]] end
  end
  for word in n:gmatch("%a+") do
    if NAME_WORDS[word] then return Strip.ROLES[NAME_WORDS[word]] end
  end
  return t:find("^level ") and Strip.ROLES.untitled or 0
end

local scanTip
function Strip.TitleOf(unit)
  if scanTip == nil then
    scanTip = try(CreateFrame, "GameTooltip", "LoreForeverRoleTip", nil, "GameTooltipTemplate") or false
    local bar = scanTip and (scanTip.StatusBar or _G.LoreForeverRoleTipStatusBar)
    if type(bar) == "table" then
      try(bar.SetScript, bar, "OnValueChanged", nil)
      try(bar.SetScript, bar, "OnUpdate", nil)
    end
  end
  if not scanTip then return nil end
  local ok = pcall(function()
    scanTip:SetOwner(_G.WorldFrame or UIParent, "ANCHOR_NONE")
    scanTip:ClearLines()
    scanTip:SetUnit(unit)
  end)
  local line = ok and _G.LoreForeverRoleTipTextLeft2
  local text = type(line) == "table" and try(line.GetText, line) or nil
  pcall(scanTip.Hide, scanTip)
  if ns.Context.Usable(text) and type(text) == "string" and text ~= "" then return text end
end

local function targetRole(has, isPlayer)
  local guid = has and not isPlayer and try(UnitGUID, "target")
  if not (ns.Context.Usable(guid) and type(guid) == "string") then
    targetWork.guid, targetWork.role = nil, 0
    return 0
  end
  if targetWork.guid ~= guid then
    local name = try(UnitName, "target")
    name = ns.Context.Usable(name) and type(name) == "string" and name or nil
    local ok, role = pcall(Strip.Role, name, Strip.TitleOf("target"))
    targetWork.guid, targetWork.role = guid, ok and int(role, 255) or 0
  end
  return targetWork.role
end

local function health()
  local hp, max = try(UnitHealth, "player"), try(UnitHealthMax, "player")
  if not (ns.Context.Usable(hp) and ns.Context.Usable(max)) or type(hp) ~= "number" or type(max) ~= "number"
      or max <= 0 then
    return 255
  end
  return math.max(0, math.min(100, math.floor(hp * 100 / max + 0.5)))
end

local seq = 0
function Strip.Payload()
  seq = (seq + 1) % 256
  local out = { Strip.MARK, seq }
  local C_Map = _G.C_Map
  put(out, int(C_Map and try(C_Map.GetBestMapForUnit, "player"), 0xFFFF) or 0, 2)
  local okInst, inst = pcall(function() return (select(8, GetInstanceInfo())) end)
  put(out, okInst and int(inst, 0xFFFE) or 0xFFFF, 2)
  put(out, subzoneHash(), 2)
  put(out, int(try(UnitLevel, "player"), 255) or 0, 1)
  put(out, health(), 1)
  local has = yes(try(UnitExists, "target"))
  local isPlayer = has and yes(try(UnitIsPlayer, "target"))
  local who = Strip.TargetFromWillo()
  put(out, has and not isPlayer and npcID(try(UnitGUID, "target"), who) or 0, 3)
  local level = has and try(UnitLevel, "target")
  put(out, not has and 0 or (ns.Context.Usable(level) and level == -1) and 255 or int(level, 254) or 0, 1)
  local reaction = has and int(try(UnitReaction, "target", "player"), 8) or 0
  local cls = has and try(UnitClassification, "target")
  cls = ns.Context.Usable(cls) and CLASSES[cls] or (has and 7 or 0)
  put(out, reaction + cls * 16 + (isPlayer and 128 or 0), 1)
  local flags = 0
  if yes(try(UnitAffectingCombat, "player")) then flags = flags + FLAG.combat end
  if yes(try(UnitIsDeadOrGhost, "player")) then flags = flags + FLAG.dead end
  if yes(try(IsResting)) then flags = flags + FLAG.resting end
  if yes(try(UnitOnTaxi, "player")) then flags = flags + FLAG.taxi end
  if yes(try(IsInRaid)) then flags = flags + FLAG.raid end
  if has and yes(try(UnitIsDead, "target")) then flags = flags + FLAG.targetDead end
  if has then flags = flags + FLAG.target end
  if busy() then flags = flags + FLAG.busy end
  put(out, flags, 1)
  put(out, trackedQuest(), 3)
  put(out, int(try(GetNumGroupMembers), 255) or 0, 1)
  put(out, nearLevel(), 1)
  put(out, targetLoreHash(has, isPlayer), 4)
  put(out, placeLoreHash(), 4)
  put(out, Strip.CRC(out), 2)
  local wBits, ownerUnknown = 0, false
  if who and has then wBits, ownerUnknown = whoBits(isPlayer) end
  local trailer = {}
  put(trailer, targetModelID(has, isPlayer), 3)
  local sex = has and not isPlayer and int(try(UnitSex, "target"), 3) or 0
  put(trailer, sex + creatureType(has, isPlayer) * 4 + (ownerUnknown and 128 or 0), 1)
  put(trailer, Strip.CRC8({ out[11], out[12], out[13], trailer[1], trailer[2], trailer[3], trailer[4] }), 1)
  for _, b in ipairs(trailer) do out[#out + 1] = b end
  local high, low, clip = Strip.Narration()
  local narration = {}
  put(narration, high, 1)
  put(narration, low, 1)
  put(narration, clip, 3)
  for _, b in ipairs(narration) do out[#out + 1] = b end
  put(out, Strip.CRC(narration), 2)
  local role = targetRole(has, isPlayer)
  if who and has then role = role % 32 + wBits end
  put(out, role, 1)
  put(out, role > 0 and Strip.CRC8({ out[11], out[12], out[13], role }) or 0, 1)
  return out
end

-- Outer-ring page encoders (5 bytes each) ------------------------------------------------------------------------

local frame, showing = nil, false
local stale, lastPaint, hiddenForShot = true, -math.huge, false

local function spotPage(payload, between)
  local here = ns.Journey and ns.Journey.Here and ns.Journey.Here()
  local m, x, y
  if type(here) == "string" then m, x, y = here:match("^(%d+):(%d+):(%d+)$") end
  m, x, y = tonumber(m), tonumber(x), tonumber(y)
  if not (m and x and y) or x > 1000 or y > 1000 or m ~= payload[3] * 256 + payload[4] then return nil end
  local check = Strip.CRC({ math.floor(m / 256) % 256, m % 256, math.floor(x / 256), x % 256,
    math.floor(y / 256), y % 256 }) % 4096
  local v = x * 4194304 + y * 4096 + check
  return { 0xC0 + (between and 1 or 0), math.floor(v / 16777216) % 256, math.floor(v / 65536) % 256,
    math.floor(v / 256) % 256, v % 256 }
end
Strip.SpotPage = spotPage

function Strip.Purse()
  local c = tonumber((try(GetMoney)))
  if not c or c < 0 then return nil end
  c = math.min(math.floor(c), 0xFFFFFFFF)
  return { 0xC2, math.floor(c / 0x1000000) % 256, math.floor(c / 0x10000) % 256, math.floor(c / 0x100) % 256, c % 256 }
end

function Strip.Identity()
  if not (ns.Journey and ns.Journey.CharKey) then return nil end
  local key, name = ns.Journey.CharKey()
  if type(key) ~= "string" or not name or name == "?" then return nil end
  local out = { 0xC3 }
  put(out, Strip.CRC32(key), 4)
  return out
end

local RACE_IDS = { Human = 1, Orc = 2, Dwarf = 3, NightElf = 4, Scourge = 5, Tauren = 6, Gnome = 7, Troll = 8 }
local CLASS_IDS = { WARRIOR = 1, PALADIN = 2, HUNTER = 3, ROGUE = 4, PRIEST = 5, SHAMAN = 7, MAGE = 8, WARLOCK = 9,
  DRUID = 11 }

function Strip.Sheet()
  if not (ns.Journey and ns.Journey.CharKey) then return nil end
  local key, name = ns.Journey.CharKey()
  if type(key) ~= "string" or not name or name == "?" then return nil end
  local _, raceFile, raceID = try(UnitRace, "player")
  local _, classFile, classID = try(UnitClass, "player")
  raceID = tonumber(raceID) or RACE_IDS[raceFile or ""] or 0
  classID = tonumber(classID) or CLASS_IDS[classFile or ""] or 0
  if raceID <= 0 and classID <= 0 then return nil end
  local sex = tonumber((try(UnitSex, "player"))) or 0
  local f = try(UnitFactionGroup, "player")
  local side = (f == "Alliance" and 1) or (f == "Horde" and 2) or 0
  return { 0xC4, raceID % 256, classID % 256, (sex % 4) + side * 4, Strip.CRC32(key) % 256 }
end

-- Recipe tracking (LOR-1201) and target name encoding (LOR-1517) ------------------------------------------------

local recipe = { name = nil, owed = 0, frame = nil, hooked = {} }

function Strip.RecipePage()
  if not recipe.name or not willoFlag("skyCraft") then return nil end
  local out = { 0xC7 }
  put(out, Strip.CRC32(recipe.name), 4)
  return out
end

local function noteRecipe(name)
  if type(name) ~= "string" or name == "" or name == recipe.name then return end
  recipe.name, recipe.owed = name, math.max(recipe.owed, 1)
  if showing then stale = true end
end

local function readRecipe(craft)
  if craft then
    if type(_G.GetCraftDisplaySkillLine) == "function" and not try(_G.GetCraftDisplaySkillLine) then return end
    local i = tonumber((try(_G.GetCraftSelectionIndex)))
    local name, _, kind = try(_G.GetCraftInfo, i)
    if i and i > 0 and kind ~= "header" then noteRecipe(name) end
    return
  end
  local i = tonumber((try(_G.GetTradeSkillSelectionIndex)))
  local name, kind = try(_G.GetTradeSkillInfo, i)
  if i and i > 0 and kind ~= "header" then noteRecipe(name) end
end

local function hookRecipes()
  if not hooksecurefunc then return end
  if not recipe.hooked.trade and type(_G.TradeSkillFrame_SetSelection) == "function" then
    recipe.hooked.trade = true
    hooksecurefunc("TradeSkillFrame_SetSelection", function() readRecipe(false) end)
  end
  if not recipe.hooked.craft and type(_G.CraftFrame_SetSelection) == "function" then
    recipe.hooked.craft = true
    hooksecurefunc("CraftFrame_SetSelection", function() readRecipe(true) end)
  end
end

local RECIPE_EVENTS = { "TRADE_SKILL_SHOW", "TRADE_SKILL_UPDATE", "CRAFT_SHOW", "CRAFT_UPDATE", "ADDON_LOADED" }
local function listenForRecipes(on)
  if on and not recipe.frame then
    recipe.frame = CreateFrame("Frame", nil, UIParent)
    recipe.frame:SetScript("OnEvent", function(_, event)
      hookRecipes()
      if event ~= "ADDON_LOADED" then readRecipe(event == "CRAFT_SHOW" or event == "CRAFT_UPDATE") end
    end)
  end
  if not recipe.frame then return end
  if on then hookRecipes() end
  for _, e in ipairs(RECIPE_EVENTS) do
    pcall(on and recipe.frame.RegisterEvent or recipe.frame.UnregisterEvent, recipe.frame, e)
  end
end

local NAME_MAX, NAME_RUN = 60, 4
local OWNER_TITLES = { "UNITNAME_TITLE_PET", "UNITNAME_TITLE_MINION", "UNITNAME_TITLE_CHARM", "UNITNAME_TITLE_COMPANION",
  "UNITNAME_TITLE_GUARDIAN", "UNITNAME_TITLE_CREATION", "UNITNAME_TITLE_SQUIRE", "UNITNAME_TITLE_OPPONENT" }
for i = 1, 20 do OWNER_TITLES[#OWNER_TITLES + 1] = "UNITNAME_SUMMON_TITLE" .. i end
local ownerPatterns

local function levelLine(t)
  local l = t:lower()
  if l:find("^level ") then return true end
  local word = type(_G.LEVEL) == "string" and _G.LEVEL ~= "" and _G.LEVEL:lower()
  return word and l:sub(1, #word + 1) == word .. " " or false
end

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

local function ownerTitle(t)
  if not ownerPatterns then
    ownerPatterns = { "'s pet$", "'s minion$", "'s companion$", "'s guardian$", "'s creation$", "'s squire$" }
    for _, key in ipairs(OWNER_TITLES) do
      local f = _G[key]
      if type(f) == "string" and f:find("%%s") then
        local parts = {}
        for piece in (f .. "%s"):gmatch("(.-)%%s") do parts[#parts + 1] = (piece:lower():gsub("%p", "%%%0")) end
        ownerPatterns[#ownerPatterns + 1] = "^" .. table.concat(parts, ".+") .. "$"
      end
    end
  end
  local l = t:lower()
  for _, p in ipairs(ownerPatterns) do
    if l:find(p) then return true end
  end
  return false
end

local function surelyNot(fn)
  if type(fn) ~= "function" then return false end
  local ok, v = pcall(fn, "target")
  if not ok then return false end
  if v == nil then return true end
  return ns.Context.Usable(v) and (v == false or v == 0)
end

function Strip.NameText(unit)
  local name = try(UnitName, unit)
  if not (ns.Context.Usable(name) and type(name) == "string" and name ~= "") then return nil end
  local title = Strip.TitleOf(unit)
  if title then
    title = title:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("[\r\n]+", " ")
    if title == "" or title == name or levelLine(title) or ownerTitle(title) then title = nil end
  end
  local text = cutText(name:gsub("[\r\n]+", " ") .. (title and ("\n" .. title) or ""), NAME_MAX)
  text = text:gsub("\n$", "")
  return text ~= "" and text or nil
end

function Strip.NamePages(payload)
  if not Strip.TargetFromWillo() or type(payload) ~= "table" then return nil end
  local id = { payload[11] or 0, payload[12] or 0, payload[13] or 0 }
  if id[1] + id[2] + id[3] == 0 then return nil end
  if not yes(try(UnitExists, "target")) or not surelyNot(_G.UnitIsPlayer)
      or not surelyNot(_G.UnitPlayerControlled) then
    return nil
  end
  local guid = try(UnitGUID, "target")
  if not (ns.Context.Usable(guid) and type(guid) == "string") then return nil end
  local kind = guid:match("^(%a+)%-")
  if kind ~= "Creature" and kind ~= "Vehicle" then return nil end
  local text = Strip.NameText("target")
  if not text then return nil end
  local bytes = { text:byte(1, -1) }
  local pages = { { 0xC8, Strip.CRC8(id), #bytes, Strip.CRC8(bytes), 0 } }
  for i = 1, math.ceil(#bytes / 4) do
    local p = { 0xC8 + i }
    for j = 1, 4 do p[j + 1] = bytes[(i - 1) * 4 + j] or 0 end
    pages[#pages + 1] = p
  end
  return pages
end

-- Moments and Quest / Skill / Kill page queue -------------------------------------------------------------------

local FLASH, FADE, SWAP, PAIR_FLASH = 3, 0.2, 0.6, 4.8
local QUEST_SHOW, QUEST_RUN, QUEST_GATHER, QUEST_WAIT, QUEST_RETRY = 1.2, 4, 10, 120, 1
local moment, quests, questTimer = nil, {}, false

local function momentPage(m)
  local tail = m.tail
  if tail and #tail > 0 and now() >= m.body then
    return tail[math.min(#tail, math.floor((now() - m.body) / QUEST_SHOW) + 1)]
  end
  local n = #m.pages
  if n < 2 then return m.pages[1] end
  return m.pages[math.floor((now() - m.from) / SWAP) % n + 1]
end

local questsGo

local function trimQuests(limit)
  limit = limit or QUEST_RUN
  while #quests > limit do
    local drop
    for i, q in ipairs(quests) do if q.ride then drop = i; break end end
    if not drop then
      drop = 1
      for i, q in ipairs(quests) do
        local b = q.page[2]
        if not (q.page[1] == 0xDC and ((b >= 0x70 and b < 0x80) or (b >= 0x50 and b < 0x60))) then drop = i; break end
      end
    end
    table.remove(quests, drop)
  end
end

local function room(m)
  if now() >= m.till - FADE then return 0 end
  return QUEST_RUN - (m.quest and #m.pages or 0) - (m.tail and #m.tail or 0)
end

local function ride(m)
  local n = room(m)
  if #quests == 0 or n <= 0 then return end
  questsGo(false, true)
  if #quests == 0 then return end
  m.tail, m.rides = m.tail or {}, m.rides or {}
  trimQuests(n)
  for _, q in ipairs(quests) do m.tail[#m.tail + 1] = q.page; m.rides[#m.tail] = q.ride end
  quests = {}
  m.till = math.max(m.till, m.body + #m.tail * QUEST_SHOW)
end

local function questHeld()
  local why = ns.Moments and ns.Moments.Held and ns.Moments.Held()
  if why == "narration" or why == "Willo answering" then return nil end
  return why
end

local function questLater(delay)
  if questTimer or not (C_Timer and C_Timer.After) then return end
  questTimer = true
  C_Timer.After(delay, function() questTimer = false; questsGo(true) end)
end

function questsGo(due, pruneOnly)
  if not Strip.On() then quests = {}; return end
  local t = now()
  local allowQ = Strip.QuestsFromWillo()
  local allowS = Strip.SkillsFromWillo and Strip.SkillsFromWillo()
  local allowT = Strip.TalentsFromWillo()
  local allowQP = Strip.QuestProgressFromWillo()
  for i = #quests, 1, -1 do
    local p = quests[i].page
    local ok = (p[1] == 0xDE and allowS) or (p[1] == 0xDF and allowT) or (p[1] == 0xE0 and allowQP)
      or (p[1] ~= 0xDE and p[1] ~= 0xDF and p[1] ~= 0xE0 and allowQ)
    if not ok or t - quests[i].at > QUEST_WAIT then table.remove(quests, i) end
  end
  if pruneOnly or #quests == 0 then return end
  if not Strip.Showing() then
    local own = false
    for _, q in ipairs(quests) do if not q.ride then own = true; break end end
    if not own then return end
  end
  if moment then
    if room(moment) > 0 then return ride(moment) end
    return questLater(QUEST_RETRY)
  end
  if not due or questHeld() then return questLater(due and QUEST_RETRY or QUEST_GATHER) end
  local pages, was = {}, quests
  for i = 1, #quests do pages[i] = quests[i].page end
  quests = {}
  local function again()
    for i = #was, 1, -1 do table.insert(quests, 1, { page = was[i].page, at = now(), ride = was[i].ride }) end
    trimQuests()
  end
  if not Strip.Moment(pages, questHeld, again, true) then
    quests = was
    questLater(QUEST_RETRY)
  end
end

function Strip.QueueRawPage(page, due, rideFlag)
  if type(page) ~= "table" then return end
  local key = table.concat(page, ":")
  for _, q in ipairs(quests) do if table.concat(q.page, ":") == key then return end end
  if page[1] == 0xDF or page[1] == 0xE1 then
    local code = page[1]
    for i = #quests, 1, -1 do
      if quests[i].page[1] == code then table.remove(quests, i) end
    end
  elseif page[1] == 0xE0 then
    local qid = page[2] * 4096 + page[3] * 16 + math.floor(page[4] / 16)
    for i = #quests, 1, -1 do
      local qp = quests[i].page
      if qp[1] == 0xE0 and (qp[2] * 4096 + qp[3] * 16 + math.floor(qp[4] / 16)) == qid then
        table.remove(quests, i)
      end
    end
  end
  quests[#quests + 1] = { page = page, at = now(), ride = rideFlag or nil }
  trimQuests()
  questsGo(due)
end

local function clampRange(v, lo, hi)
  if not ns.Context.Usable(v) then return lo end
  v = tonumber(v)
  if not v or v ~= v then return lo end
  return math.max(lo, math.min(hi, math.floor(v)))
end

-- Live talent point summary (0xDF, low 31): tab1, tab2, tab3, unspent [0..255] each.
function Strip.TalentsPage(tab1, tab2, tab3, unspent)
  if not (Strip.On() and Strip.TalentsFromWillo()) then return nil end
  local page = { 0xDF, clampRange(tab1, 0, 255), clampRange(tab2, 0, 255),
    clampRange(tab3, 0, 255), clampRange(unspent, 0, 255) }
  Strip.QueueRawPage(page, true, false)
  return page
end

-- Live quest progress/completion (0xE0, low 32): quest_id (20b), complete (1b), done_count (5b), total_count (6b).
function Strip.QuestProgressPage(questId, complete, doneCount, totalCount)
  if not (Strip.On() and Strip.QuestProgressFromWillo()) then return nil end
  local id = int(questId, 0xFFFFF)
  if not (id and id > 0) then return nil end
  local done = clampRange(doneCount, 0, 31)
  local total = clampRange(totalCount, 0, 63)
  local doneBit = (complete == true or complete == 1) and 2048 or 0
  local v = id * 4096 + doneBit + done * 64 + total
  local page = { 0xE0, math.floor(v / 16777216) % 256, math.floor(v / 65536) % 256,
    math.floor(v / 256) % 256, v % 256 }
  Strip.QueueRawPage(page, true, false)
  return page
end

local liveState = { talents = {}, quests = {}, pewAt = {} }

local function liveCharKey()
  if ns.Journey and ns.Journey.CharKey then
    local key, name = ns.Journey.CharKey()
    if type(key) == "string" and name and name ~= "" and name ~= "?" then return key end
  end
  local name = try(UnitName, "player")
  return (ns.Context.Usable(name) and type(name) == "string" and name ~= "") and name or "_"
end

function Strip.ScanTalents(baseline)
  if not (ns.Stock and ns.Stock.TalentCounts) then return end
  local t1, t2, t3, unspent, ready = ns.Stock.TalentCounts()
  if not ready then return end
  local charKey = liveCharKey()
  local sig = string.format("%d:%d:%d:%d", t1, t2, t3, unspent)
  if baseline then
    liveState.talents[charKey] = sig
    return
  end
  local prev = liveState.talents[charKey]
  liveState.talents[charKey] = sig
  if not prev then return end
  if prev ~= sig then Strip.TalentsPage(t1, t2, t3, unspent) end
end

local function readQuestProgress()
  local out = {}
  local QL = _G.C_QuestLog
  if QL and QL.GetNumQuestLogEntries and QL.GetInfo then
    local n = tonumber((try(QL.GetNumQuestLogEntries))) or 0
    for i = 1, n do
      local info = try(QL.GetInfo, i)
      if type(info) == "table" and not info.isHeader and not info.isHidden then
        local id = int(info.questID, 0xFFFFF)
        if id and id > 0 then
          local objs = try(QL.GetQuestObjectives, id)
          local total, done = 0, 0
          if type(objs) == "table" then
            for _, o in ipairs(objs) do
              if type(o) == "table" then
                total = total + 1
                if o.finished == true or o.finished == 1 then done = done + 1 end
              end
            end
          end
          out[id] = { complete = yes(try(QL.IsComplete, id)), done = math.min(31, done), total = math.min(63, total) }
        end
      end
    end
  elseif GetNumQuestLogEntries then
    local n = tonumber((try(GetNumQuestLogEntries))) or 0
    for i = 1, n do
      local title, _, _, isHeader, _, isComplete, _, questID = try(GetQuestLogTitle, i)
      local id = title and not isHeader and int(questID, 0xFFFFF)
      if id and id > 0 then
        local nObj = math.min(63, tonumber((try(GetNumQuestLeaderBoards, i))) or 0)
        local done = 0
        for j = 1, nObj do
          local _, _, finished = try(GetQuestLogLeaderBoard, j, i)
          if finished == true or finished == 1 then done = done + 1 end
        end
        out[id] = { complete = isComplete == 1 or isComplete == true, done = math.min(31, done), total = nObj }
      end
    end
  end
  return out
end

function Strip.ScanQuestProgress(baseline)
  local charKey = liveCharKey()
  if baseline then liveState.pewAt[charKey] = now() end
  local cur = readQuestProgress()
  local snap = {}
  for id, q in pairs(cur) do
    snap[id] = string.format("%d:%d:%d", q.complete and 1 or 0, q.done, q.total)
  end
  -- Ignore transient empty reads (cold login before quest log populates, zoning/portal transitions).
  if next(snap) == nil then return end
  if baseline then
    liveState.quests[charKey] = snap
    return
  end
  local prev = liveState.quests[charKey]
  if not prev then
    liveState.quests[charKey] = snap
    if liveState.pewAt[charKey] and (now() - liveState.pewAt[charKey]) < 5 then return end
    prev = {}
  else
    liveState.quests[charKey] = snap
  end
  local changed = {}
  for id, sig in pairs(snap) do
    local q = cur[id]
    if prev[id] ~= nil then
      if prev[id] ~= sig then changed[#changed + 1] = id end
    elseif q.complete or q.done > 0 then
      changed[#changed + 1] = id
    end
  end
  table.sort(changed)
  for _, id in ipairs(changed) do
    local q = cur[id]
    Strip.QuestProgressPage(id, q.complete, q.done, q.total)
  end
end

if ns.World and ns.World.Listen then
  ns.World.Listen("PLAYER_ENTERING_WORLD", function()
    pcall(Strip.ScanTalents, true)
    pcall(Strip.ScanQuestProgress, true)
  end)
  ns.World.Listen("QUEST_LOG_UPDATE", function() pcall(Strip.ScanQuestProgress, false) end)
  for _, e in ipairs({ "PLAYER_TALENT_UPDATE", "CHARACTER_POINTS_CHANGED", "TRAIT_CONFIG_UPDATED",
      "ACTIVE_TALENT_GROUP_CHANGED" }) do
    ns.World.Listen(e, function() pcall(Strip.ScanTalents, false) end)
  end
end

function Strip.QueuePage(event, id, due, rideFlag)
  local v = event * 268435456 + math.floor(id)
  local page = { 0xDC, math.floor(v / 16777216) % 256, math.floor(v / 65536) % 256,
    math.floor(v / 256) % 256, v % 256 }
  Strip.QueueRawPage(page, due, rideFlag)
end

local function onAList(id)
  local data = Strip.FromWilloLately()
  if type(data) ~= "table" then return nil end
  for _, k in ipairs({ { "prepQuests", "prep" }, { "planQuests", "plan" } }) do
    local ids = Strip.WilloChar(data[k[1]])
    if type(ids) == "table" then
      for _, q in ipairs(ids) do if q == id then return k[2] end end
    end
  end
  return nil
end

function Strip.QuestPage(event, id)
  id = tonumber(id)
  if not (id and id > 0 and id <= 0xFFFFFF and (event == 1 or event == 2 or event == 3)) then return end
  local list = onAList(id)
  if not (Strip.On() and Strip.QuestsFromWillo() and list) then return end
  Strip.QueuePage(event, id, false, list == "plan")
end

function Strip.FinishedPage(name)
  if not (type(name) == "string" and ns.Moments and ns.Moments.Final and ns.Moments.Final(name)) then return end
  if not (Strip.On() and Strip.QuestsFromWillo()) then return end
  local data = Strip.FromWilloLately()
  local maps = type(data) == "table" and Strip.WilloChar(data.prepEnds)
  local inst = tonumber((select(9, pcall(GetInstanceInfo))))
  if type(maps) ~= "table" or not inst then return end
  for _, m in ipairs(maps) do
    if m == inst then
      local id = Strip.CRC32(name:lower()) % 16777216
      return Strip.QueuePage(5, id == 0 and 1 or id, true)
    end
  end
end

function Strip.PinCleared(pin)
  local J = ns.Journey
  local p = type(pin) == "table" and pin.line
  if type(p) ~= "table" or not (J and J.PinKey and J.CharKey and J.PinsCleared) then return end
  if not (Strip.On() and Strip.QuestsFromWillo() and Strip.PinsFromWillo()) then return end
  local key = J.PinKey(p)
  if not J.PinsCleared().keys[key] then return end
  local tag = Strip.CRC32(J.CharKey() .. "\n" .. key) % 16777216
  Strip.QueuePage(6, tag == 0 and 1 or tag, true)
end

-- Live pin delivery confirmation (0xE1, KIND_SPOT low=33): 32-bit pinAck tag from LoreForeverWilloLive.pinAck.
function Strip.PinsApplied(tag)
  if not (Strip.On() and Strip.PinsFromWillo() and Strip.PinsAckFromWillo()) then return nil end
  local v = tonumber(tag)
  if not v or v <= 0 or v > 0xFFFFFFFF then return nil end
  v = math.floor(v)
  local page = { 0xE1, math.floor(v / 16777216) % 256, math.floor(v / 65536) % 256,
    math.floor(v / 256) % 256, v % 256 }
  Strip.QueueRawPage(page, true, false)
  return page
end

local door = { wait = 1, at = nil }
function door.carry(inst)
  local data = Strip.FromWilloLately()
  local mine = type(data) == "table" and Strip.WilloChar(data.prepCarry)
  local things = type(mine) == "table" and mine[inst]
  return type(things) == "table" and things or nil
end

function door.count(inst)
  if not (Strip.On() and Strip.QuestsFromWillo()) then return end
  local okNow, now2 = pcall(function() return (select(8, GetInstanceInfo())) end)
  if not okNow or now2 ~= inst then return end
  local things = door.carry(inst)
  local count = (C_Item and C_Item.GetItemCount) or GetItemCount
  if not (things and count) then return end
  for _, ids in ipairs(things) do
    local have, first, known = 0, nil, true
    for _, id in ipairs(type(ids) == "table" and ids or {}) do
      id = tonumber(id)
      if id and id > 0 and id <= 0xFFFFFF then
        first = first or id
        local n = tonumber((try(count, id)))
        if n then have = have + n else known = false end
      end
    end
    if first and known and have == 0 then Strip.QueuePage(4, first, true) end
  end
end

function Strip.DoorCheck()
  local okIn, inInst, kind = pcall(IsInInstance)
  local okInst, inst = pcall(function() return (select(8, GetInstanceInfo())) end)
  inst = okInst and tonumber(inst) or nil
  local inside = okIn and inInst and (kind == "party" or kind == "raid") and inst
  if not inside then door.at = nil; return end
  if inst == door.at then return end
  door.at = inst
  if door.carry(inst) and C_Timer and C_Timer.After then C_Timer.After(door.wait, function() door.count(inst) end) end
end

-- Prioritized outer-ring frame queue scheduler ------------------------------------------------------------------
-- Priority order:
--   1. Active question (`kind == 2`, 0x80..0xBF): preempts everything immediately.
--   2. Held sky-up identity (`0xC3`, `hold.skyUpIdent`): finishes its hold even if a moment is queued concurrently.
--   3. Active moment (`moment`: `0xC5`/`0xC6` or queued `0xDC`/`0xDE`).
--   4. Sky-up burst queue (`0xC3` identity -> `0xC7` recipe) when `ring` is nil or `kind == 1`.
--   5. Normal multiplexer when `ring` is nil or `kind == 1`:
--        held name/own frame -> recipe -> target name -> identity/sheet -> Own/Down (when `ring == nil`) -> idle/between.

local SKY_UP_HOLD, OWN_HOLD = 0.13, 0.13   -- seconds: longer than Willo's 0.125 s between reads
local SPOT_EVERY, PURSE_EVERY, RECIPE_EVERY = 4, 4, 8

local sched = {
  ring = nil,          -- explicit 5-byte page from Strip.SetRing (kind 1 answer or kind 2 question)
  skyUp = {},          -- ordered burst items remaining on sky-up: { "identity", "recipe" }
  hold = nil,          -- { page, untilT, skyUpIdent }
  wakeAt = nil,        -- earliest clock time the next scheduled frame should repaint
  soon = false,        -- repaint after MIN_GAP without waiting for HEARTBEAT
  turns = { spot = 0, purse = 0, purseDue = true, identity = 7, lastIdentity = nil, sheetNext = false,
    recipeTurn = 0, own = 0 },
  names = { guid = nil, pages = nil, i = 0, rest = nil, owed = false, sent = {} },
}

local function ringKind()
  return sched.ring and math.floor(sched.ring[1] / 64) or nil
end

local function dropNames()
  local nm = sched.names
  nm.guid, nm.pages, nm.i, nm.rest, nm.owed = nil, nil, 0, nil, false
end

local function clearSkyUp()
  sched.skyUp = {}
  if sched.hold and sched.hold.skyUpIdent then sched.hold = nil end
end

function sched.onSkyUp()
  sched.turns.identity = 7
  sched.turns.sheetNext = false
  recipe.owed = 1
  sched.hold, sched.wakeAt = nil, nil
  sched.skyUp = { "identity", "recipe" }
  dropNames()
  sched.names.sent = {}
end

local function owing()
  if ns.Down and ns.Down.Pending() then return true end
  return ns.Own and ns.Own.Pending()
end

local function idlePage(payload)
  local tr = sched.turns
  tr.purse = (tr.purse + 1) % PURSE_EVERY
  local purse = (tr.purseDue or tr.purse == 0) and Strip.Purse()
  if purse then
    tr.purseDue = false
    return purse
  end
  return spotPage(payload) or Strip.Purse()
end

local function nextRecipePage()
  local tr = sched.turns
  tr.recipeTurn = (tr.recipeTurn + 1) % RECIPE_EVERY
  if not (recipe.owed > 0 or tr.recipeTurn == 0) then return nil end
  local page = Strip.RecipePage()
  if page then
    if recipe.owed == 0 then sched.soon = true end
    recipe.owed = 0
  end
  return page
end

local function nextNamePage(payload, t, go)
  if not Strip.TargetFromWillo() then return nil end
  local nm = sched.names
  local guid = try(UnitGUID, "target")
  guid = ns.Context.Usable(guid) and type(guid) == "string" and guid or nil
  if guid ~= nm.guid then
    nm.guid, nm.pages, nm.i, nm.rest = guid, nil, 0, nil
  end
  nm.owed = false
  if not guid then return nil end
  if not go or (nm.rest and t < nm.rest) then
    nm.owed = not nm.sent[guid]
    return nil
  end
  if not nm.pages then
    if nm.sent[guid] then return nil end
    nm.pages, nm.i = Strip.NamePages(payload), 0
    if not nm.pages then return nil end
  end
  nm.i = nm.i + 1
  local page = nm.pages[nm.i]
  if not page then
    nm.sent[guid], nm.pages, nm.i = true, nil, 0
    return nil
  end
  local till = t + SKY_UP_HOLD
  sched.hold = { page = page, untilT = till, nameGuid = guid }
  sched.wakeAt = till
  nm.rest = nm.i % NAME_RUN == 0 and till + SKY_UP_HOLD or nil
  return page
end

local function nextIdentityOrSheet()
  local tr = sched.turns
  if not willoFlag("skyIdentity") then return nil end
  if tr.sheetNext then
    tr.sheetNext = false
    local sheet = Strip.Sheet()
    if sheet then return sheet end
  end
  tr.identity = (tr.identity + 1) % 8
  local identity = Strip.Identity()
  local key = identity and table.concat(identity, ":")
  if tr.identity == 0 or key ~= tr.lastIdentity then
    tr.lastIdentity = key
    if identity then
      tr.identity = 0
      tr.sheetNext = willoFlag("skySheet")
      return identity
    end
  end
  return nil
end

local function popSkyUp(t, only)
  local tr = sched.turns
  while #sched.skyUp > 0 and (not only or sched.skyUp[1] == only) do
    local item = table.remove(sched.skyUp, 1)
    if item == "identity" and willoFlag("skyIdentity") then
      local identity = Strip.Identity()
      if identity then
        local dur = (Strip.Asking and Strip.Asking()) and SKY_UP_HOLD or (FADE + 0.65)
        local untilT = t + dur
        sched.hold = { page = identity, untilT = untilT, skyUp = true, skyUpIdent = true }
        sched.wakeAt = untilT
        tr.lastIdentity, tr.identity, tr.sheetNext = table.concat(identity, ":"), 0, willoFlag("skySheet")
        return identity
      end
    elseif item == "recipe" then
      local rpage = Strip.RecipePage()
      if rpage then
        recipe.owed = 0
        local untilT = t + SKY_UP_HOLD
        sched.hold = { page = rpage, untilT = untilT, skyUp = true }
        if Strip.TargetFromWillo() then sched.wakeAt = untilT end
        return rpage
      end
    end
  end
  return nil
end

local function selectMultiplexed(payload, t, kind)
  local rpage = nextRecipePage()
  if rpage then return rpage end
  local goNames = not (willoFlag("skyIdentity") and (sched.turns.identity == 7 or sched.turns.sheetNext))
  local npage = nextNamePage(payload, t, goNames)
  if npage then return npage end
  local ipage = nextIdentityOrSheet()
  if ipage then return ipage end
  if sched.ring == nil and Strip.Showing() and ns.Own and ns.Own.Tick then pcall(ns.Own.Tick) end
  if sched.ring == nil and owing() then
    local tr = sched.turns
    tr.own = (tr.own + 1) % 3
    local p = tr.own ~= 0 and ((ns.Down and ns.Down.Pending() and ns.Down.Next()) or (ns.Own and ns.Own.Pending() and ns.Own.Next()))
      or idlePage(payload)
    if p then return p end
  end
  if sched.ring == nil then return idlePage(payload) end
  if kind == 1 and Strip.SpotFromWillo() then
    sched.turns.spot = (sched.turns.spot + 1) % SPOT_EVERY
    if sched.turns.spot == 0 then return spotPage(payload, true) or sched.ring end
  end
  return sched.ring
end

function sched.nextFrame(payload)
  local kind, t = ringKind(), now()
  -- 1. Question (`kind == 2`) preempts everything immediately.
  if kind == 2 then
    clearSkyUp()
    sched.hold, sched.wakeAt = nil, nil
    dropNames()
    return sched.ring
  end
  local canMultiplex = sched.ring == nil or kind == 1
  if not canMultiplex then
    clearSkyUp()
    sched.hold = nil
    dropNames()
  end
  -- 2. Active hold or queued sky-up identity: sky-up 0xC3 finishes its hold even over a concurrent moment.
  -- Name holds are bound to the target GUID that produced them so target switches invalidate them immediately.
  if sched.hold then
    local holdOk = t < sched.hold.untilT and canMultiplex and (sched.hold.skyUpIdent or not moment)
    if holdOk and sched.hold.nameGuid then
      local curGuid = try(UnitGUID, "target")
      curGuid = ns.Context.Usable(curGuid) and type(curGuid) == "string" and curGuid or nil
      holdOk = curGuid == sched.hold.nameGuid
    end
    if holdOk then return sched.hold.page end
    sched.hold = nil
  end
  if canMultiplex and sched.skyUp[1] == "identity" then
    local ipage = popSkyUp(t, "identity")
    if ipage then return ipage end
  end
  -- 3. Active moment takes the ring (clearing any lower-priority burst/names).
  if moment then
    clearSkyUp()
    dropNames()
    return momentPage(moment)
  end
  if not canMultiplex then return sched.ring end
  -- 4. Remaining sky-up burst queue (recipe).
  local page = popSkyUp(t)
  -- 5. Multiplexed normal/answer frames.
  if not page then page = selectMultiplexed(payload, t, kind) end
  -- Hold Own/Down frames (and idle frames while owing) for OWN_HOLD so Willo never misses a page.
  local isOwn = page and ((page[1] >= 0xD8 and page[1] <= 0xDB) or page[1] == 0xDD)
  if owing() or isOwn then
    local untilT = t + OWN_HOLD
    local nameGuid = (sched.hold and sched.hold.page == page) and sched.hold.nameGuid or nil
    sched.hold = { page = page, untilT = untilT, nameGuid = nameGuid }
    sched.wakeAt = untilT
  end
  -- If target name pages are waiting behind a higher-priority/rest turn, wake soon for the next name page.
  local nm = sched.names
  if (nm.pages or nm.owed) and not (sched.hold and t < sched.hold.untilT) then
    sched.wakeAt = (nm.rest and t < nm.rest) and nm.rest or (t + MIN_GAP)
  end
  return page
end

local function paint()
  if Strip.On() then
    local payload = Strip.Payload()
    ns.Sky.Paint(payload, sched.nextFrame(payload))
  else
    ns.Sky.Paint({})
  end
  lastPaint, stale, sched.soon = now(), sched.soon, false
  if showing and not Strip.Showing() then Strip.Update() end
end

function Strip.Touch() stale = true end

function Strip.Wake()
  stale = true
  if Strip.Showing() ~= showing then Strip.Update() end
end

function Strip.SetRing(bytes)
  sched.ring = type(bytes) == "table" and bytes or nil
  stale = true
  if Strip.Showing() ~= showing then Strip.Update() end
end

local function endMoment(m, cut)
  if moment ~= m then return end
  moment, sched.turns.identity = nil, 7
  ns.Sky.SetFade(1)
  if cut and m.aborted then pcall(m.aborted) end
  if cut and m.tail then
    for i = #m.tail, 1, -1 do
      table.insert(quests, 1, { page = m.tail[i], at = now(), ride = m.rides and m.rides[i] or nil })
    end
    trimQuests()
  end
  Strip.Update()
  if #quests > 0 then questsGo(true) end
end

local function endLater(m)
  if not (C_Timer and C_Timer.After) then return end
  C_Timer.After(math.max(0, m.till - now()) + 0.05, function()
    if moment == m and now() < m.till then endLater(m) else endMoment(m) end
  end)
end

function Strip.Moment(pages, held, aborted, quest)
  if moment or not Strip.On() then return false end
  if type(pages) ~= "table" or type(pages[1]) ~= "table" then pages = { pages } end
  local t, own = now(), not Strip.Showing()
  local long = #pages > 1 and PAIR_FLASH or FLASH
  local m = { pages = pages, from = t, till = t + long, body = t + long, own = own, held = held, aborted = aborted,
    quest = quest }
  moment = m
  if not quest then ride(m) end
  if own then ns.Sky.SetFade(0) end
  Strip.Update()
  endLater(m)
  return true
end

local function momentFrame(t)
  local m = moment
  if not m then return false end
  local ok, why = pcall(m.held or function() end)
  if not ok or why then endMoment(m, true); return true end
  if t >= m.till then endMoment(m); return true end
  local page = momentPage(m)
  if page ~= m.shown then m.shown, stale = page, true end
  if m.own then ns.Sky.SetFade(math.min(1, (t - m.from) / FADE, (m.till - t) / FADE)) end
  return false
end

-- Arrivals & dungeon room glances -------------------------------------------------------------------------------

local ARRIVALS = { "ZONE_CHANGED", "ZONE_CHANGED_INDOORS", "PLAYER_UPDATE_RESTING", "ZONE_CHANGED_NEW_AREA",
  "PLAYER_CONTROL_GAINED", "PLAYER_REGEN_ENABLED" }
local GLANCE_GAP, ROOM_SPACE = 60, 5
local arr = { glance = nil, frame = nil, lastGlance = -math.huge, inFight = false, inTown = nil,
  roomGlanced = {}, lastShow = -math.huge, roomNow = nil, roomFought = false, roomRetry = false,
  gapRetry = false, landingRetry = false, flew = false, firstLook = false }

local function townHere()
  local sub = try(GetSubZoneText)
  return ns.Context.Usable(sub) and type(sub) == "string" and ns.Towns and ns.Towns[sub] and sub or nil
end

local function roomHere()
  local inside, kind = try(IsInInstance)
  if not yes(inside) or (kind ~= "party" and kind ~= "raid") then return nil end
  local sub = try(GetSubZoneText)
  return ns.Context.Usable(sub) and type(sub) == "string" and sub ~= "" and sub or nil
end

local function showGlance(t)
  arr.lastShow = t
  local roomName = roomHere()
  if roomName then arr.roomGlanced[roomName] = t end
  local g = { from = t, till = t + FLASH, own = not Strip.Showing() }
  arr.glance = g
  if g.own and not moment then ns.Sky.SetFade(0) end
  Strip.Update()
  if C_Timer and C_Timer.After then
    C_Timer.After(FLASH + 0.05, function()
      if arr.glance ~= g then return end
      arr.glance = nil
      if not moment then ns.Sky.SetFade(1) end
      Strip.Update()
    end)
  end
end

local function roomGlance()
  local roomName = roomHere()
  if not roomName or roomName ~= arr.roomNow or arr.roomFought or not Strip.On() or inFight() then return end
  local t = now()
  if t - (arr.roomGlanced[roomName] or -math.huge) < GLANCE_GAP then return end
  if arr.glance or t - arr.lastShow < ROOM_SPACE then
    if not arr.roomRetry and C_Timer and C_Timer.After then
      arr.roomRetry = true
      C_Timer.After(math.max(0, arr.lastShow + ROOM_SPACE - t) + 0.05, function() arr.roomRetry = false; roomGlance() end)
    end
    return
  end
  showGlance(t)
end

local function roomArrival()
  local roomName = roomHere()
  if roomName == arr.roomNow then return end
  arr.roomNow, arr.roomFought = roomName, inFight()
  roomGlance()
end

local arrive
function Strip.Glance()
  local t = now()
  if arr.glance or not Strip.On() then return end
  local roomName = roomHere()
  if roomName and t - (arr.roomGlanced[roomName] or -math.huge) < GLANCE_GAP then return end
  if t - arr.lastGlance < GLANCE_GAP then
    if not arr.gapRetry and C_Timer and C_Timer.After then
      arr.gapRetry = true
      local where = townHere() or try(GetZoneText)
      C_Timer.After(GLANCE_GAP - (t - arr.lastGlance) + 0.05, function()
        arr.gapRetry = false
        if (townHere() or try(GetZoneText)) == where then arrive() end
      end)
    end
    return
  end
  arr.lastGlance = t
  showGlance(t)
end

local function glanceFrame(t)
  local g = arr.glance
  if g and g.own and not moment and t < g.till then
    ns.Sky.SetFade(math.min(1, (t - g.from) / FADE, (g.till - t) / FADE))
  end
end

function arrive()
  if yes(try(UnitOnTaxi, "player")) then return end
  if inFight() then arr.inFight = true; return end
  Strip.Glance()
end

local function onArrival(_, event)
  Strip.TellHome()
  if event == "PLAYER_REGEN_ENABLED" then
    if arr.inFight then arr.inFight = false; arrive() end
    return
  end
  if yes(try(UnitOnTaxi, "player")) then
    arr.flew = true
    if event == "PLAYER_CONTROL_GAINED" and not arr.landingRetry and C_Timer and C_Timer.After then
      arr.landingRetry = true
      C_Timer.After(1, function() arr.landingRetry = false; onArrival(nil, "PLAYER_CONTROL_GAINED") end)
    end
    return
  end
  if event == "PLAYER_CONTROL_GAINED" and arr.flew then
    arr.flew, arr.inTown = false, nil
  end
  if event == "ZONE_CHANGED" or event == "ZONE_CHANGED_INDOORS" or event == "PLAYER_CONTROL_GAINED" then
    local town = townHere()
    if town then
      if town == arr.inTown then return end
      arr.inTown = town
      return arrive()
    end
    if event == "PLAYER_CONTROL_GAINED" then
      if arr.inTown or not yes(try(IsResting)) then return end
      return arrive()
    end
    roomArrival()
    if arr.inTown and yes(try(IsResting)) then return end
    arr.inTown = nil
    return
  end
  if event == "PLAYER_UPDATE_RESTING" and (arr.inTown or not yes(try(IsResting))) then return end
  if event == "ZONE_CHANGED_NEW_AREA" then arr.roomNow, arr.roomFought = roomHere(), inFight() end
  arrive()
end

local function listenForArrivals(on)
  if on and not arr.frame then
    arr.frame = CreateFrame("Frame", nil, UIParent)
    arr.frame:SetScript("OnEvent", onArrival)
  end
  if not arr.frame then return end
  for _, e in ipairs(ARRIVALS) do
    pcall(on and arr.frame.RegisterEvent or arr.frame.UnregisterEvent, arr.frame, e)
  end
end

local function firstLoginLook()
  if arr.firstLook then return end
  local needed = ns.Journey and ((ns.Journey.FirstLogin and ns.Journey.FirstLogin())
    or (ns.Journey.SwitchedLogin and ns.Journey.SwitchedLogin()))
  if not needed then return end
  if yes(try(InCinematic)) then return end
  arr.firstLook = true
  if arr.lastGlance > -math.huge then return end
  arrive()
end

local firstLogin = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "CINEMATIC_STOP" }) do pcall(firstLogin.RegisterEvent, firstLogin, e) end
firstLogin:SetScript("OnEvent", function(_, event, _, isReload)
  if event == "PLAYER_ENTERING_WORLD" and isReload then return end
  if C_Timer and C_Timer.After then C_Timer.After(2, function() ns.Guard(firstLoginLook) end) end
end)

-- Event frame and update loop -----------------------------------------------------------------------------------

local function onEvent(_, event, unit)
  if event == "PLAYER_MONEY" then sched.turns.purseDue = true end
  if (event == "UNIT_HEALTH" or event == "UNIT_MAXHEALTH") and unit ~= "player" and unit ~= "target" then return end
  if (event == "UNIT_LEVEL" or event == "UNIT_FACTION" or event == "UNIT_CLASSIFICATION_CHANGED")
      and unit ~= "player" and unit ~= "target" then
    return
  end
  if event == "DISPLAY_SIZE_CHANGED" or event == "UI_SCALE_CHANGED" then ns.Sky.Relayout() end
  if event == "SCREENSHOT_STARTED" then hiddenForShot = true; ns.Sky.SetHidden(true) end
  if event == "SCREENSHOT_SUCCEEDED" or event == "SCREENSHOT_FAILED" then hiddenForShot = false; ns.Sky.SetHidden(false) end
  stale = true
end

local function create()
  frame = CreateFrame("Frame", "LoreForeverLiveStrip", UIParent)
  frame:SetSize(1, 1)
  frame:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 0, 0)
  frame:EnableMouse(false)
  frame:SetScript("OnEvent", onEvent)
  frame:SetScript("OnUpdate", function()
    local t = now()
    if momentFrame(t) or hiddenForShot then return end
    glanceFrame(t)
    if t - lastPaint < MIN_GAP then return end
    if sched.hold and sched.hold.skyUp and (sched.hold.skyUpIdent or not moment) and t < sched.hold.untilT and ringKind() ~= 2 then return end
    local due = sched.wakeAt and t >= sched.wakeAt
    if due then sched.wakeAt = nil end
    if stale or t - lastPaint >= HEARTBEAT or due then
      if t - lastPaint >= HEARTBEAT then ns.Sky.Relayout() end
      paint()
    end
  end)
end

-- Visibility, ask key, and settings sync ------------------------------------------------------------------------

function Strip.On()
  local s = S()
  if s.liveStripChosen then return s.liveStrip == true end
  return s.liveStrip == true or Strip.OnFromWillo()
end

function Strip.Choose(on)
  S().liveStrip, S().liveStripChosen = on and true or false, true
  Strip.Update()
  if ns.TalkMark then ns.TalkMark.Update() end
end

local ASK_AFTER, ASK_MAX, ASK_TAP, ASK_PAIR, ASK_KEPT = 2.5, 30, 0.25, 0.4, 120
local ask = { down = nil, untilT = 0, tapEnded = nil, secondPress = false, keptUntil = 0, endingKept = false }

local function keptOn(down, talkKey, t, pressed)
  if not talkKey then return nil end
  if down then
    if t < ask.keptUntil then
      ask.keptUntil, ask.endingKept = 0, true
    else
      ask.secondPress = ask.tapEnded ~= nil and t - ask.tapEnded <= ASK_PAIR
    end
    ask.tapEnded = nil
    return nil
  end
  local ending, second = ask.endingKept, ask.secondPress
  ask.endingKept, ask.secondPress = false, false
  if ending or not pressed or t - pressed >= ASK_TAP then return nil end
  if second then
    ask.keptUntil = t + ASK_KEPT
    return ASK_KEPT
  end
  ask.tapEnded = t
  return nil
end

function Strip.Ask(down, talkKey)
  local t = now()
  local keep = keptOn(down, talkKey, t, ask.down)
  if down then
    ask.down = t
  elseif ask.down then
    ask.down, ask.untilT = nil, t + ASK_AFTER
  end
  if ns.Voice and ns.Voice.OnWilloAsked then pcall(ns.Voice.OnWilloAsked, down, keep) end
  if down and ns.Own and ns.Own.FromWillo() then pcall(ns.Own.Start) end
  if down and ns.Down then pcall(ns.Down.Start) end
  if not down and ns.PinsLive then pcall(ns.PinsLive.Talked) end
  if C_Timer and C_Timer.After then C_Timer.After((keep or (down and ASK_MAX or ASK_AFTER)) + 0.05, Strip.Update) end
  Strip.Update()
end
_G.LoreForever_AskWillo = function(keystate) Strip.Ask(keystate ~= "up", true) end
_G.LoreForever_AskTarget = function(keystate) Strip.Ask(keystate ~= "up") end

local function asking()
  local t = now()
  return (ask.down ~= nil and t - ask.down < ASK_MAX) or t < ask.untilT or t < ask.keptUntil
end
Strip.Asking = asking

function Strip.Always()
  local s = S()
  if s.liveStripAlwaysOwn then return s.liveStripAlways == true end
  return Strip.AlwaysFromWillo()
end

function Strip.SyncWillo()
  local s = S()
  if s.liveStripSeen == nil then s.liveStripSeen = Strip.OnFromWillo() end
  if type(_G.LoreForeverJourneyData) ~= "table" then
    if not s.liveStripChosen then s.liveStrip = false end
    return
  end
  for _, k in ipairs({ { "liveStripSeen", "liveStripChosen", Strip.OnFromWillo(), "liveStrip" },
                       { "liveStripAlwaysSeen", "liveStripAlwaysOwn", Strip.AlwaysFromWillo(), "liveStripAlways" } }) do
    local seen, own, willo, setting = k[1], k[2], k[3], k[4]
    if (s[seen] == true) ~= willo then
      s[own], s[seen] = nil, willo
      if not willo then s[setting] = false end
    end
  end
end

function Strip.Showing()
  if ns.Sky.Moving() then return true end
  if not Strip.On() then return false end
  local downPending = ns.Down and ns.Down.Pending and ns.Down.Pending()
  local ownPending = ns.Own and ns.Own.Pending and ns.Own.Pending()
  return (Strip.Always() or asking() or moment ~= nil or sched.ring ~= nil or arr.glance ~= nil or downPending or ownPending) and true or false
end

function Strip.ToggleSky()
  local L, name = ns.L, ns.COMPANION_NAME
  if not Strip.On() then
    tell(L["%s's sky needs Live game info: turn it on in %s's Settings, or type /lore live."]:format(name, name))
    return
  end
  local s = S()
  s.liveStripAlways, s.liveStripAlwaysOwn = not Strip.Always(), true
  Strip.Update()
  if ns.Options.panel and ns.Options.panel.updateWillo then ns.Options.panel.updateWillo() end
  tell(s.liveStripAlways and L["%s's sky stays up now."]:format(name)
    or L["%s's sky is hidden until you talk to her."]:format(name))
  Strip.TellHome()
end
_G.LoreForever_ToggleSky = Strip.ToggleSky

function Strip.TellHome()
  local s = S()
  if s.skyHomeTold or not ns.Sky.UnderBuffs() then return end
  if inFight() or yes(try(IsInInstance)) then return end
  s.skyHomeTold = true
  tell(ns.L["%s's sky is now under your buffs, so your map is clear. To put it somewhere else: Options, Move things on screen..."]
    :format(ns.COMPANION_NAME))
end

function Strip.HideOnce()
  local s = S()
  if s.skyHiddenOnce then return end
  s.skyHiddenOnce = true
  if not Strip.Always() then return end
  s.liveStripAlways, s.liveStripAlwaysOwn = false, true
  if not Strip.On() then return end
  local line = ns.L["%s's sky now stays hidden until you talk to her. Ctrl-right-click the Lore Forever button by your minimap to keep it up."]
    :format(ns.COMPANION_NAME)
  if C_Timer and C_Timer.After then C_Timer.After(6, function() tell(line) end) else tell(line) end
end

local ASK, ASK_TARGET, SETTLE, TAKEN_AFTER = "LOREFOREVER_ASKWILLO", "LOREFOREVER_ASKTARGET", 60, 11
local bind = { loginAt = nil, toldTaken = nil, overrider = CreateFrame("Frame"), overridden = {} }

local function unoverride(action)
  local key = bind.overridden[action]
  if not key then return end
  pcall(SetOverrideBinding, bind.overrider, false, key, nil)
  bind.overridden[action] = nil
end

local function override(key, action)
  if type(SetOverrideBinding) ~= "function" then return nil end
  if bind.overridden[action] and bind.overridden[action] ~= key then unoverride(action) end
  if pcall(SetOverrideBinding, bind.overrider, false, key, action) then
    bind.overridden[action] = key
    return key
  end
end

local function actionName(action)
  local name = _G["BINDING_NAME_" .. action]
  if type(name) ~= "string" and type(GetBindingName) == "function" then
    name = try(GetBindingName, action)
    if name == action then name = nil end
  end
  if type(name) ~= "string" then name = action:match("^MACRO (.+)$") or action:match("^SPELL (.+)$")
    or action:match("^ITEM (.+)$") end
  return type(name) == "string" and name ~= "" and name or nil
end

local function tellTaken(key, action)
  if bind.toldTaken or not bind.loginAt or now() - bind.loginAt < TAKEN_AFTER then return end
  if not (ns.BindingsLoaded and ns.BindingsLoaded()) then return end
  local own = type(GetBindingKey) == "function" and try(GetBindingKey, ASK) or nil
  if own and own ~= S().askWilloKey then return end
  bind.toldTaken = true
  local L, gold = ns.L, ns.Theme.code.gold
  local shown = try(GetBindingText, key)
  shown = gold .. ((type(shown) == "string" and shown ~= "") and shown or key):gsub("|", "||") .. "|r"
  local link = ns.Hooks and ns.Hooks.Link("/lore key willo", "key", "willo") or "/lore key willo"
  local name = ns.COMPANION_NAME
  local what = actionName(action)
  local line = what
    and L["%s listens on %s, but here %s is set to %s. Pick another key in %s's Settings > Talking, or type %s."]
      :format(name, shown, shown, (what:gsub("|", "||")), name, link)
    or L["%s listens on %s, but here %s already does something else. Pick another key in %s's Settings > Talking, or type %s."]
      :format(name, shown, shown, name, link)
  DEFAULT_CHAT_FRAME:AddMessage(ns.Theme.CHAT_PREFIX .. line)
end

local function offer(key, action, mine, own, force)
  local current = try(GetBindingAction, key, true)
  if current == action then return key end
  local taken = current ~= "" and current ~= nil
  if taken and not (force and type(SetOverrideBinding) == "function") then return nil, current end
  if not taken and S()[mine] == key and bind.loginAt and now() - bind.loginAt > SETTLE then return end
  local old = type(GetBindingKey) == "function" and try(GetBindingKey, action) or nil
  if old and old ~= key and old == S()[mine] and old ~= (own and S()[own]) then
    pcall(SetBinding, old)
    S()[mine] = nil
  end
  if taken then
    if override(key, action) then return key end
    return nil, current
  end
  local ok, bound = pcall(SetBinding, key, action)
  if ok and bound ~= false then
    S()[mine] = key
    return key
  end
end

function Strip.OfferAskKey()
  if not ns.BindingsReady then return end
  if not bind.loginAt then
    bind.loginAt = now()
    if C_Timer and C_Timer.After then
      C_Timer.After(5, Strip.OfferAskKey)
      C_Timer.After(12, Strip.OfferAskKey)
    end
  end
  if try(InCombatLockdown) or type(GetBindingAction) ~= "function"
      or type(SetBinding) ~= "function" then return end
  local data = _G.LoreForeverJourneyData
  local function named(v) return type(v) == "string" and v ~= "" and v or nil end
  local key = type(data) == "table" and named(data.talkKey) or nil
  local target = type(data) == "table" and named(data.targetKey) or nil
  local force = key and data.talkKeyForce == true
  local targetForce = target and target ~= key and data.targetKeyForce == true
  if bind.overridden[ASK] and not (force and bind.overridden[ASK] == key) then unoverride(ASK) end
  if bind.overridden[ASK_TARGET] and not (targetForce and bind.overridden[ASK_TARGET] == target) then unoverride(ASK_TARGET) end
  local was = S().askTargetKey
  if was and was ~= target and try(GetBindingAction, was) == ASK_TARGET then
    pcall(SetBinding, was)
    S().askTargetKey = nil
  end
  local bound
  if key then
    local action
    bound, action = offer(key, ASK, "askWilloKey", "askWilloOwn", force)
    if action then tellTaken(key, action) end
  end
  if target and target ~= key then offer(target, ASK_TARGET, "askTargetKey", nil, targetForce) end
  return bound
end

local binder = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "UPDATE_BINDINGS", "PLAYER_REGEN_ENABLED" }) do
  pcall(binder.RegisterEvent, binder, e)
end
binder:SetScript("OnEvent", function() Strip.OfferAskKey() end)

function Strip.Update()
  Strip.OfferAskKey()
  listenForArrivals(Strip.On())
  listenForRecipes(Strip.On())
  if not Strip.Showing() then
    showing = false
    if frame then
      frame:UnregisterAllEvents()
      frame:Hide()
    end
    ns.Sky.Hide()
    return
  end
  if not showing then sched.onSkyUp() end
  showing = true
  if not frame then create() end
  for _, e in ipairs(EVENTS) do pcall(frame.RegisterEvent, frame, e) end
  stale, hiddenForShot = true, false
  ns.Sky.Relayout()
  ns.Sky.SetHidden(false)
  frame:Show()
  paint()
end
