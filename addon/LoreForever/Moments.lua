-- Willo's big moments (LOR-967; Mike, 10/31: "go A"): at a new level, a quest carried a long time, an epic and a few
-- more, the add-on twinkles Willo's sky for a moment (Strip.Moment) with a page saying what happened, and Willo,
-- reading it, says one of her saved lines (companion/lore_companion/moments.py). Only for a Willo that asks for them
-- (Strip.ChimeFromWillo: her Chime in setting, Big moments or Small ones too), with Live game info on, whatever language
-- the add-on reads in: the page carries no words, and Willo cheers in English as she answers (Mike, 10/13: for a player
-- who reads the add-on in another language, Willo answers as usual). A German voice pack had silenced them all.
-- The page, the outer ring's 5 bytes: 0xC5 (kind 3, low bits 5), then 32 bits big-endian: what (4 bits, KIND), whose
-- (12: the low bits of the CRC-32 of Journey.CharKey, as Strip.Identity's), and which (16: the level, the quest's or
-- the item's id, a hash for a faction or a craft, the day for a rough patch). Willo keeps what she has said, so a page
-- read twice is said once.
-- Two pages (kind 15; the Architect's layout ruling 11/11, LOR-1412), only to a Willo that reads them
-- (Strip.PairsFromWillo) and only where one page can't carry it: the Design Lead's three new moments (Mike, 11/11: "Yes,
-- A for both": a dungeon finished, the end of a quest line, the first time in a zone) and a number past 16 bits. Page
-- A: 0xC5, then 15 (4 bits), the subkind (4: SUB), whose (12) and a check (12: the CRC-32 of page B's last 4 bytes, mod
-- 4096). Page B: 0xC6 (kind 3, low bits 6), then the whole number, 32 bits big-endian. The sky shows them in turn
-- (Strip.Moment); Willo says it only when both came and the check fits, and drops half a pair. Worked example (Lua and
-- Python both reproduce it): the end of a quest line (SUB 11) for quest 79192, whose 0x6C1: B = C6 00 01 35 58, the
-- check CRC-32(00 01 35 58) % 4096 = 0xE5B, A = C5 FB 6C 1E 5B. To a Willo without pairs a new kind isn't sent, and
-- everything else goes as one page, exactly as before.
-- A level and a rough patch come from the game's own events; the rest from the journey as it records them (with
-- "Remember my journey" off, only those two). Never mid-fight: a moment waits while the player fights, is dead,
-- watches a cutscene, hears a Lore Forever narration, asks Willo or hears her answer, takes a journey picture, moves
-- the sky, sits at a loading screen or has the interface hidden. One at a
-- time, the biggest; one per GAP and HOUR_MAX an hour (Willo counts the same: about one an hour in real play); one
-- that waited too long is let go. Small ones (a turn-in, a blue) keep their own count and never spend a big one's
-- slot: a big one waits only on the last big one, while a small one waits GAP after any (LOR-1412: with Small ones
-- too, turn-ins and blues took the hour and about half the level-ups were never said).

local _, ns = ...
local Moments = {}
ns.Moments = Moments

-- The kinds one page carries. Kinds 10 to 14 are Moments.CUT (below); kind 15 is two pages (Moments.Pair).
Moments.KIND = { level = 1, quest = 2, epic = 3, mount = 4, rep = 5, craft = 6, rough = 7, turnin = 8, blue = 9 }
local KIND = Moments.KIND
-- Page A's subkinds: the kinds whose number can pass 16 bits, and the three new ones. 15 stays free.
Moments.SUB = { quest = 2, epic = 3, mount = 4, turnin = 8, blue = 9, dungeon = 10, line_end = 11, zone = 12 }
local NEW = { dungeon = true, line_end = true, zone = true }
-- Biggest first: when two come together, the bigger one goes (Willo's moments.py ORDER).
Moments.RANK = { level = 1, dungeon = 2, line_end = 3, quest = 4, epic = 5, mount = 6, rep = 7, craft = 8, rough = 9,
                 turnin = 10, blue = 11, zone = 12 }
local RANK = Moments.RANK
local SMALL = { turnin = true, blue = true, zone = true }     -- with Chime in "Small ones too" only
local SETTLE = 180                               -- a first zone: said once they've been there this long, or took a quest
-- Each dungeon's last boss, by the name its kill is recorded under (the design: "a dungeon finished"). The lore lists a
-- dungeon's bosses in no set order (Cookie comes after VanCleef), so the last one is named: the one list,
-- data/end-bosses.json, which the site and Willo read too (LOR-1468).
local FINAL = {}
-- generated: end bosses (scripts/end_bosses.py)
for _, n in ipairs({ "Archmage Arugal", "Bazil Thredd", "Edwin VanCleef", "Mutanus the Devourer",
  "Charlga Razorflank", "Aku'mai", "Archaedas", "Mekgineer Thermaplugg", "Shade of Eranikus",
  "Amnennar the Coldbringer", "High Inquisitor Whitemane", "Herod", "Arcanist Doan", "Bloodmage Thalnos",
  "Chief Ukorz Sandscalp", "Overlord Wyrmthalak", "General Drakkisath", "Emperor Dagran Thaurissan",
  "Darkmaster Gandling", "Baron Rivendare", "Balnazzar", "Princess Theradras", "Taragaman the Hungerer",
  "Alzzin the Wildshaper", "Prince Tortheldrin", "King Gordok", "Shade of the Archmage", "Relic Guardian",
  "Rath'mael", "Durgen Dirgehammer", "Varrox Bleakhoof" }) do FINAL[n:lower()] = true end
-- end generated
-- Whether this boss is a dungeon's last (Strip.FinishedPage: the run's-done offer, LOR-1468).
function Moments.Final(name) return type(name) == "string" and FINAL[name:lower()] == true end
local GAP, HOUR_MAX = 180, 6                     -- seconds between two; how many an hour
-- Seconds one may wait (a level, a rough patch: LONG_HOLD). Time spent waiting for a narration doesn't count: it
-- waits for the queue's first gap, up to LONG_HOLD in all (cleanup 11/15, item 7; LOR-1412). With quest voices on and
-- every note queueing its story, a run of turn-ins narrates for minutes, right when a quest line ends, and the line's
-- end, a dungeon cleared and the turn-ins themselves were let go at 120 s without a word.
local HOLD, LONG_HOLD = 120, 600
local GATHER, LOOK = 2, 0.5                      -- a turn-in that levels you sends the level; how often a wait looks
local ROUGH_DEATHS, ROUGH_WITHIN = 3, 15 * 60    -- a rough patch: this many deaths this close, solo, in the open world
local EPIC, RARE = 4, 3
local STEPS = { [75] = 1, [150] = 2, [225] = 3, [300] = 4 }

local function now() return (GetTime and GetTime()) or 0 end
local function try(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, v = pcall(fn, ...)
  if ok and ns.Context.Usable(v) then return v end
end

-- When the last ones went (time(); at: big ones, small: small ones), and the day of the last rough patch: kept across
-- logins.
local function kept()
  local db = _G.LoreForeverDB
  if type(db) ~= "table" then return { at = {}, small = {} } end
  if type(db.moments) ~= "table" then db.moments = {} end
  if type(db.moments.at) ~= "table" then db.moments.at = {} end
  if type(db.moments.small) ~= "table" then db.moments.small = {} end
  return db.moments
end

-- The times of the last hour in list (oldest first), kept in place.
local function hour(k, field, wall)
  local recent = {}
  for _, at in ipairs(k[field]) do if type(at) == "number" and wall - at < 3600 then recent[#recent + 1] = at end end
  k[field] = recent
  return recent
end

-- Whose: the character's tag (nil when the game doesn't say who: no page). Allow a fallback realm ("?") when the
-- client returns no realm name, matching Strip.Identity / Strip.Sheet and Journey.CharKey's Name-? key.
local function whose()
  local J = ns.Journey
  if not (J and J.CharKey) then return nil end
  local key, name, realm = J.CharKey()
  if type(key) ~= "string" or not name or name == "" or name == "?" or not realm or realm == "" then return nil end
  return ns.Strip.CRC32(key) % 4096
end

-- A number past 16 bits (Forever's own items and quests are numbered past 65,535) goes as its low 16 bits under the
-- kind's CUT number, so Willo never takes it for the thing that really has those 16 bits (Mike's Grip of Fear, 271208,
-- would have been said as Tablet of Flametongue Weapon II, 9064; LOR-1412). A Willo that doesn't know CUT ignores it.
Moments.CUT = { quest = 10, epic = 11, mount = 12, turnin = 13, blue = 14 }
function Moments.Page(kind, tag, id)
  local k = (id >= 65536 and Moments.CUT[kind]) or KIND[kind]
  local v = k * 268435456 + tag * 65536 + id % 65536
  return { 0xC5, math.floor(v / 16777216) % 256, math.floor(v / 65536) % 256, math.floor(v / 256) % 256, v % 256 }
end

-- Two pages (the layout above): { page A, page B }.
function Moments.Pair(kind, tag, id)
  local n = math.floor(id) % 4294967296
  local b = { 0xC6, math.floor(n / 16777216) % 256, math.floor(n / 65536) % 256, math.floor(n / 256) % 256, n % 256 }
  local check = ns.Strip.CRC32(string.char(b[2], b[3], b[4], b[5])) % 4096
  local v = 15 * 268435456 + Moments.SUB[kind] * 16777216 + tag * 4096 + check
  return { { 0xC5, math.floor(v / 16777216) % 256, math.floor(v / 65536) % 256, math.floor(v / 256) % 256, v % 256 }, b }
end

local function pairsOk() return ns.Strip.PairsFromWillo() end

-- What a moment goes as (a list of pages): two for a new kind (wants: only to a Willo that reads them) or for a
-- Forever custom item past 16 bits (blue, epic, mount) when Willo reads pairs; else the one page as before (leaving
-- quest/turnin on Page so quest_id stays intact, and falling back to CUT when PairsFromWillo is false).
local ITEM_PAIR = { blue = true, epic = true, mount = true }
function Moments.Pages(kind, tag, id)
  if NEW[kind] or (ITEM_PAIR[kind] and type(id) == "number" and id >= 65536 and pairsOk()) then
    return Moments.Pair(kind, tag, id)
  end
  return { Moments.Page(kind, tag, id) }
end

local function wants(kind)
  local chime = ns.Strip.ChimeFromWillo()
  return chime ~= nil and ns.Strip.On() and (not SMALL[kind] or chime == "small") and (not NEW[kind] or pairsOk())
end

local loading
-- Why a moment can't twinkle now (nil: it can). Checked every frame of a twinkle too (Strip.Moment).
local function held()
  local Strip, Voice, UI, J, C = ns.Strip, ns.Voice, ns.UI, ns.Journey, ns.Companion
  if (InCombatLockdown and InCombatLockdown()) or try(UnitAffectingCombat, "player") then return "fight" end
  if try(UnitIsDeadOrGhost, "player") then return "dead" end
  if loading then return "loading" end
  if UIParent and UIParent.IsShown and not UIParent:IsShown() then return "interface hidden" end
  if Voice and Voice.GameTalking and Voice.GameTalking() then return "cutscene" end
  if Voice and Voice.WilloAnswering and Voice.WilloAnswering() then return "Willo answering" end
  if UI and UI.IsBusy and UI.IsBusy() then return "narration" end
  if Voice and Voice.BetweenNarrations and Voice.BetweenNarrations() then return "narration" end
  if Voice and Voice.OtherVoiceBusy and Voice.OtherVoiceBusy() then return "narration" end
  if J and J.TakingPicture and J.TakingPicture() then return "picture" end
  if ns.Sky and ns.Sky.Moving and ns.Sky.Moving() then return "moving the sky" end
  if (Strip.Asking and Strip.Asking()) or (C and C.Sending and C.Sending()) then return "asking Willo" end
end
Moments.Held = held

local pending   -- { kind, id, tag, at, after }: the one waiting to go
local frame

local function currentZone()
  local p = ns.Context and ns.Context.Place and ns.Context.Place()
  return type(p) == "table" and p.zone or nil
end

-- Something happened: it waits to go (the biggest of those waiting).
function Moments.Queue(kind, id, zone)
  if not (RANK[kind] and type(id) == "number" and wants(kind)) then return end
  local tag = whose()
  if not tag then return end
  local t = now()
  if pending and RANK[pending.kind] <= RANK[kind] then return end
  if kind == "zone" and type(zone) ~= "string" then zone = currentZone() end
  pending = { kind = kind, id = math.floor(id) % 4294967296, tag = tag, at = t,
    after = pending and pending.after or t + GATHER, zone = kind == "zone" and zone or nil }
  if frame then frame:Show() end
end

local function look()
  local p = pending
  if not p then frame:Hide(); return end
  local t = now()
  -- The time it has waited for a narration (since the last look) is left out of its hold.
  if p.seen and p.why == "narration" then p.narration = (p.narration or 0) + (t - p.seen) end
  p.seen, p.why = t, held()
  if t < p.after then return end
  local hold = (p.kind == "level" or p.kind == "rough") and LONG_HOLD or HOLD
  local waited = t - p.at
  if waited - (p.narration or 0) > hold or waited > LONG_HOLD or not wants(p.kind) then pending = nil; return end
  local k, wall = kept(), time()
  local field = SMALL[p.kind] and "small" or "at"
  local big, small = hour(k, "at", wall), hour(k, "small", wall)
  local recent = field == "small" and small or big
  if #recent >= HOUR_MAX then pending = nil; return end
  -- Inside GAP it waits, as for a fight, until its hold runs out (the Architect, 10/31). A big one waits only on the
  -- last big one; a small one on the last of either.
  local last = big[#big]
  if field == "small" and (small[#small] or 0) > (last or 0) then last = small[#small] end
  if (last and wall - last < GAP) or p.why then return end
  if p.kind == "zone" and p.zone and currentZone() ~= p.zone then
    pending = nil
    return
  end
  pending = nil
  recent[#recent + 1] = wall
  -- Stopped part way (a fight came): not counted, and it goes again when it can.
  local function again()
    local list = k[field]
    for i = #list, 1, -1 do if list[i] == wall then table.remove(list, i); break end end
    if not pending or RANK[pending.kind] > RANK[p.kind] then
      p.after = now() + GATHER
      pending = p
      frame:Show()
    end
  end
  if not ns.Strip.Moment(Moments.Pages(p.kind, p.tag, p.id), held, again) then
    table.remove(recent)
    pending = p
  end
end

local deaths = {}
local function onDead()
  local t = now()
  local close = {}
  for _, d in ipairs(deaths) do if t - d < ROUGH_WITHIN then close[#close + 1] = d end end
  close[#close + 1] = t
  deaths = close
  if #deaths < ROUGH_DEATHS or (try(GetNumGroupMembers) or 0) > 0 or try(IsInInstance) then return end
  local day, k = math.floor(time() / 86400), kept()
  if k.rough == day then return end
  k.rough, deaths = day, {}
  Moments.Queue("rough", day)   -- (it waits while you're dead: said once you're back on your feet)
end

-- The first time in a zone (Journey.lua's fz: no place in it seen before), said once they've settled there: SETTLE
-- seconds later still in it, on the ground and alive, or a quest taken in it. Never at login, in a dungeon or a city
-- (a rest area: every capital is one), on a flight, or for a character whose record began after its first steps
-- (Journey.Whole: its "first" visits aren't firsts). Its number is the zone name's hash: Willo reads the name live.
local arrived    -- { z }: a first zone, waiting
local function settled()
  local a = arrived
  arrived = nil
  if not a or currentZone() ~= a.z or try(IsResting) or try(UnitOnTaxi, "player")
    or try(UnitIsDeadOrGhost, "player") then return end
  Moments.Queue("zone", ns.Strip.CRC32(a.z) % 16777216, a.z)
end
local function firstZone(e)
  if not (e.fz and e.how and not e.inst and type(e.z) == "string") or try(IsResting) then return end
  if not (wants("zone") and ns.Journey.Whole()) then return end
  local a = { z = e.z }
  arrived = a
  if C_Timer and C_Timer.After then C_Timer.After(SETTLE, function() if arrived == a then settled() end end) end
end

-- A quest that ends its line (Storyline: a path of two or more quests, and this its last).
local function endsLine(id)
  local S = ns.Storyline
  if not (S and S.For) then return false end
  local ok, sl, _, at = pcall(S.For, tonumber(id))
  return ok and type(sl) == "table" and type(sl.c) == "table" and #sl.c >= 2 and at == #sl.c
end

-- Deterministic combat-gear filter for blue loot moments (LOR-1926).
-- Uses numeric classID / subClassID and INVTYPE_* tokens + UnitClass file token so it runs identically in every client
-- language with zero English subtype matching and zero item-name exclude-lists.
local EQUIP_SLOTS = {
  INVTYPE_HEAD = { 1 },
  INVTYPE_NECK = { 2 },
  INVTYPE_SHOULDER = { 3 },
  INVTYPE_CHEST = { 5 },
  INVTYPE_ROBE = { 5 },
  INVTYPE_WAIST = { 6 },
  INVTYPE_LEGS = { 7 },
  INVTYPE_FEET = { 8 },
  INVTYPE_WRIST = { 9 },
  INVTYPE_HAND = { 10 },
  INVTYPE_FINGER = { 11, 12 },
  INVTYPE_TRINKET = { 13, 14 },
  INVTYPE_CLOAK = { 15 },
  INVTYPE_WEAPON = { 16, 17 },
  INVTYPE_SHIELD = { 17 },
  INVTYPE_2HWEAPON = { 16 },
  INVTYPE_WEAPONMAINHAND = { 16 },
  INVTYPE_WEAPONOFFHAND = { 17 },
  INVTYPE_HOLDABLE = { 17 },
  INVTYPE_RANGED = { 18 },
  INVTYPE_RANGEDRIGHT = { 18 },
  INVTYPE_THROWN = { 18 },
  INVTYPE_RELIC = { 18 },
}
local ACCESSORY_EQUIP = {
  INVTYPE_NECK = true, INVTYPE_FINGER = true, INVTYPE_TRINKET = true, INVTYPE_HOLDABLE = true, INVTYPE_CLOAK = true,
}
local DUAL_WIELD = { WARRIOR = 20, ROGUE = 10, HUNTER = 20, SHAMAN = 0 }
-- Weapon (2) and Armor (4) subClassID proficiencies matching site/lib/forever-classes.js GEAR.
local USABLE_GEAR = {
  [2] = {
    [0]  = { WARRIOR = 0, PALADIN = 0, HUNTER = 0, ROGUE = 0, SHAMAN = 0 },                                       -- 1H Axes
    [1]  = { WARRIOR = 0, PALADIN = 0, HUNTER = 0, SHAMAN = 0 },                                                  -- 2H Axes
    [2]  = { WARRIOR = 0, HUNTER = 0, ROGUE = 0 },                                                                -- Bows
    [3]  = { WARRIOR = 0, HUNTER = 0, ROGUE = 0 },                                                                -- Guns
    [4]  = { WARRIOR = 0, PALADIN = 0, ROGUE = 0, PRIEST = 0, SHAMAN = 0, DRUID = 0 },                            -- 1H Maces
    [5]  = { WARRIOR = 0, PALADIN = 0, SHAMAN = 0, DRUID = 0 },                                                   -- 2H Maces
    [6]  = { WARRIOR = 20, PALADIN = 20, HUNTER = 20, DRUID = 20 },                                               -- Polearms
    [7]  = { WARRIOR = 0, PALADIN = 0, HUNTER = 0, ROGUE = 0, MAGE = 0, WARLOCK = 0 },                            -- 1H Swords
    [8]  = { WARRIOR = 0, PALADIN = 0, HUNTER = 0 },                                                              -- 2H Swords
    [10] = { WARRIOR = 0, HUNTER = 0, PRIEST = 0, SHAMAN = 0, MAGE = 0, WARLOCK = 0, DRUID = 0 },                 -- Staves
    [13] = { WARRIOR = 0, HUNTER = 0, ROGUE = 0, SHAMAN = 0, DRUID = 0 },                                         -- Fist Weapons
    [15] = { WARRIOR = 0, HUNTER = 0, ROGUE = 0, PRIEST = 0, SHAMAN = 0, MAGE = 0, WARLOCK = 0, DRUID = 0 },      -- Daggers
    [16] = { WARRIOR = 0, HUNTER = 0, ROGUE = 0 },                                                                -- Thrown
    [18] = { WARRIOR = 0, HUNTER = 0, ROGUE = 0 },                                                                -- Crossbows
    [19] = { PRIEST = 0, MAGE = 0, WARLOCK = 0 },                                                                 -- Wands
  },
  [4] = {
    [1] = { WARRIOR = 0, PALADIN = 0, HUNTER = 0, ROGUE = 0, PRIEST = 0, SHAMAN = 0, MAGE = 0, WARLOCK = 0, DRUID = 0 }, -- Cloth
    [2] = { WARRIOR = 0, PALADIN = 0, HUNTER = 0, ROGUE = 0, SHAMAN = 0, DRUID = 0 },                             -- Leather
    [3] = { WARRIOR = 0, PALADIN = 0, HUNTER = 40, SHAMAN = 40 },                                                 -- Mail
    [4] = { WARRIOR = 40, PALADIN = 40 },                                                                         -- Plate
    [6] = { WARRIOR = 0, PALADIN = 0, SHAMAN = 0 },                                                               -- Shield
    [7] = { PALADIN = 0 },                                                                                        -- Libram
    [8] = { DRUID = 0 },                                                                                          -- Idol
    [9] = { SHAMAN = 0 },                                                                                         -- Totem
  },
}

local function itemInstant(id)
  local I = _G.C_Item
  local fn = (I and type(I.GetItemInfoInstant) == "function" and I.GetItemInfoInstant)
    or (type(_G.GetItemInfoInstant) == "function" and _G.GetItemInfoInstant)
  if not fn then return nil end
  local ok, _, _, _, equipLoc, _, classID, subClassID = pcall(fn, id)
  if not ok then return nil end
  return equipLoc, classID, subClassID
end

local function itemLevelAndQuality(id)
  local ilvl, quality, reqLevel
  local I = _G.C_Item
  if I and type(I.GetDetailedItemLevelInfo) == "function" then
    local ok, v = pcall(I.GetDetailedItemLevelInfo, id)
    if ok and type(v) == "number" and v > 0 then ilvl = v end
  end
  if I and type(I.GetItemQualityByID) == "function" then
    local ok, q = pcall(I.GetItemQualityByID, id)
    if ok and type(q) == "number" then quality = q end
  end
  local getInfo = (I and type(I.GetItemInfo) == "function" and I.GetItemInfo)
    or (type(_G.GetItemInfo) == "function" and _G.GetItemInfo)
  if getInfo then
    local ok, _, _, q, lv, req = pcall(getInfo, id)
    if ok then
      if type(quality) ~= "number" and type(q) == "number" then quality = q end
      if (type(ilvl) ~= "number" or ilvl <= 0) and type(lv) == "number" and lv > 0 then ilvl = lv end
      if type(req) == "number" then reqLevel = req end
    end
  end
  return ilvl, quality, reqLevel
end

local function numTry(fn, ...)
  local v = try(fn, ...)
  return v ~= nil and tonumber(v) or nil
end

local function playerClassAndLevel()
  local classFile
  if type(_G.UnitClass) == "function" then
    local ok, _, cf = pcall(_G.UnitClass, "player")
    if ok and type(cf) == "string" and cf ~= "" then classFile = cf end
  end
  local lv = numTry(_G.UnitLevel, "player")
  if not lv or lv <= 0 then lv = 60 end
  return classFile, lv
end

local function blueTargetSlots(id)
  if type(id) ~= "number" then return nil end
  local equipLoc, classID, subClassID = itemInstant(id)
  if not (equipLoc and EQUIP_SLOTS[equipLoc]) then return nil end
  if classID ~= 2 and classID ~= 4 then return nil end
  local classFile, level = playerClassAndLevel()
  local minLv
  if classID == 4 and subClassID == 0 then
    if not ACCESSORY_EQUIP[equipLoc] then return nil end
  else
    local subs = USABLE_GEAR[classID] and USABLE_GEAR[classID][subClassID]
    if not subs then return nil end
    if classFile then
      minLv = subs[classFile]
      if not minLv then return nil end
    end
  end
  if equipLoc == "INVTYPE_WEAPONOFFHAND" and classFile then
    local dw = DUAL_WIELD[classFile]
    if not dw then return nil end
    minLv = math.max(minLv or 0, dw)
  end
  if equipLoc == "INVTYPE_WEAPON" then
    local dw = classFile and DUAL_WIELD[classFile]
    if dw and level >= dw then return { 16, 17 }, equipLoc, minLv, level end
    return { 16 }, equipLoc, minLv, level
  end
  return EQUIP_SLOTS[equipLoc], equipLoc, minLv, level
end

local function blueUpgradeState(id)
  local slots, equipLoc, minLv, level = blueTargetSlots(id)
  if not slots then return "no" end
  local lootIlvl, _, lootReq = itemLevelAndQuality(id)
  if minLv and level < minLv then
    if type(lootReq) ~= "number" then return "uncached" end
    if math.max(level, lootReq) < minLv then return "no" end
  end
  if type(_G.GetInventoryItemID) ~= "function" then return "yes" end
  local checkSlots = slots
  if equipLoc == "INVTYPE_WEAPON" and #slots == 2 then
    local w16 = numTry(_G.GetInventoryItemID, "player", 16)
    local w17 = numTry(_G.GetInventoryItemID, "player", 17)
    if w16 and not w17 then
      local w16Loc = itemInstant(w16)
      if w16Loc == "INVTYPE_2HWEAPON" then checkSlots = { 16 } end
    end
  end
  local wornIds = {}
  for _, slot in ipairs(checkSlots) do
    local wid = numTry(_G.GetInventoryItemID, "player", slot)
    if not wid then return "yes" end
    wornIds[#wornIds + 1] = wid
  end
  if type(lootIlvl) ~= "number" or lootIlvl <= 0 then return "uncached" end
  for _, wid in ipairs(wornIds) do
    local wornIlvl, wornQual = itemLevelAndQuality(wid)
    if type(wornIlvl) ~= "number" or wornIlvl <= 0 or type(wornQual) ~= "number" then return "uncached" end
    if wornQual < RARE or wornIlvl < lootIlvl then return "yes" end
  end
  return "no"
end

local function queueBlue(id, triesLeft)
  local state = blueUpgradeState(id)
  if state == "yes" then
    Moments.Queue("blue", id)
    return
  end
  if state == "no" then return end
  if triesLeft > 0 and C_Timer and C_Timer.After then
    local I = _G.C_Item
    if I and type(I.RequestLoadItemDataByID) == "function" then pcall(I.RequestLoadItemDataByID, id) end
    if type(_G.GetItemInfo) == "function" then pcall(_G.GetItemInfo, id) end
    C_Timer.After(1, function() queueBlue(id, triesLeft - 1) end)
  else
    Moments.Queue("blue", id)
  end
end

-- What the journey records (Journey.lua's add; not what you made).
local function onAdded(k, e)
  local Strip = ns.Strip
  if k == "qt" then
    if wants("line_end") and endsLine(e.id) then Moments.Queue("line_end", e.id)
    else Moments.Queue(ns.Journey.CarriedLong(e.id) and "quest" or "turnin", e.id) end
  elseif k == "qa" then
    if arrived and e.z == arrived.z then settled() end
  elseif k == "zone" then
    firstZone(e)
  elseif k == "boss" and type(e.n) == "string" and FINAL[e.n:lower()] then
    -- A dungeon finished, once a day each (Willo keeps what she said by its number): the day, then the instance's id.
    local inst = tonumber((select(9, pcall(GetInstanceInfo)))) or Strip.CRC32(tostring(e.z))
    Moments.Queue("dungeon", (math.floor(time() / 86400) % 65536) * 65536 + inst % 65536)
  elseif k == "loot" then
    local ql = tonumber(e.ql) or 0
    if ql >= EPIC then Moments.Queue("epic", e.id) elseif ql == RARE then queueBlue(e.id, 2) end
  elseif k == "mount" then
    Moments.Queue("mount", tonumber(e.item) or tonumber(e.id) or Strip.CRC32(tostring(e.n)))
  elseif k == "rep" then
    local st, was = tonumber(e.st), tonumber(e.was)
    if st and was and st > was and st >= 5 then Moments.Queue("rep", (Strip.CRC32(tostring(e.n)) % 8192) * 8 + st - 1) end
  elseif k == "prof" and STEPS[tonumber(e.r)] then
    Moments.Queue("craft", (Strip.CRC32(tostring(e.n)) % 8192) * 8 + STEPS[tonumber(e.r)])
  end
end
if ns.Journey then ns.Journey.OnAdded = onAdded end

-- The sky's art, made ahead of the first twinkle, out of combat (Sky.Prepare).
local function prepare()
  if ns.Strip.ChimeFromWillo() and ns.Strip.On() and ns.Sky.Prepare then ns.Sky.Prepare() end
end

frame = CreateFrame("Frame", "LoreForeverMoments", UIParent)
frame:Hide()
local acc = 0
frame:SetScript("OnUpdate", function(_, elapsed)
  acc = acc + (elapsed or LOOK)
  if acc < LOOK then return end
  acc = 0
  look()
end)
frame:SetScript("OnEvent", function(_, event, a)
  if event == "PLAYER_LEVEL_UP" then Moments.Queue("level", tonumber(a) or try(UnitLevel, "player"))
  elseif event == "PLAYER_DEAD" then onDead()
  elseif event == "LOADING_SCREEN_ENABLED" then loading = true
  elseif event == "LOADING_SCREEN_DISABLED" then loading = nil
  elseif event == "PLAYER_ENTERING_WORLD" then
    loading = nil
    if C_Timer and C_Timer.After then C_Timer.After(5, prepare) end
  elseif event == "PLAYER_REGEN_ENABLED" then prepare()
  end
end)
for _, e in ipairs({ "PLAYER_LEVEL_UP", "PLAYER_DEAD", "LOADING_SCREEN_ENABLED", "LOADING_SCREEN_DISABLED",
                     "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_ENABLED" }) do
  pcall(frame.RegisterEvent, frame, e)
end
