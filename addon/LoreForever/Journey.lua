-- Your journey: what this character has done, for the journey page, answers and the welcome back.
-- The add-on records events into SavedVariables (LoreForeverDB.journey, v2; the contract is the "Journey context model
-- spec (LOR-108)"). The game writes them to disk on /reload and logout. The companion app, when it's installed, reads
-- them there and writes the pictures you take back as the LoreForever_Journey add-on (LoreForeverJourneyData), loaded
-- on the next /reload or login (Pictures, below).
--
-- LoreForeverDB.journey = { v = 2, chars = { ["Name-Realm"] = {
--   name, realm, race, raceName, class, className, faction, sex, level, first, lastSync,
--   completed = { questID, ... },        the server's list, refreshed at every login
--   seen = { place = { ["Zone|Subzone"] = t }, npc = { [name] = t }, mob = {...}, book = {...}, boss = {...},
--            rare = {...} },
--   kills = { [name] = n },
--   tally = { walk = { [land] = yards }, kinds = { [creature type] = kills }, ranks = { [classification] = kills },
--             deaths, online, played, playedAt },   the journey in numbers (The tally, below; LOR-246)
--   flights = { [name] = t },   the flight points the flight map showed as theirs, by its name ("Sentinel Hill,
--                               Westfall"), and when it first did (Flights, below; LOR-797)
--   events = { { k = kind, t = time, lv = level, ... }, ... },   at most MAX_EVENTS
--   renamedFrom = { { key = "Oldname-Realm", t }, ... },   keys it was carried over from after a rename or realm move,
--   carried = { { from, t, record, playback }, ... },   what of an older record joined into this one isn't merged in
--                                            place (CharKey's carry-over)
--   trail = { [sessionStart] = { { m = mapID, x = 0.123, y = 0.456, t = t }, ... } } } } }   the last TRAIL_SESSIONS
-- LoreForeverDB.journey.moved = { ["Oldname-Realm"] = { id, to, t } }   whose an old key was, so it isn't handed on
-- LoreForeverDB.texts = { gossip = { [npcName] = { [hash] = text } }, books = { [title] = { [page] = text } } } (and
-- texts.say, texts.npcs: Capture.lua)
--
-- Event kinds and their fields (lv is on every event; pt = { "Dwarf Priest", ... } when you're in a group):
--   login, logout, sync                       z, s on login
--   zone  z, s, from, how, new, inst          only a new place or a dungeon entry. how: walk, flight, hearth, boat,
--                                             corpse, portal or instance (none for the place you log in at)
--   qa / qt / qx  id, q, z, s (qt: pt)        quest accepted, turned in, abandoned
--   lvl z, s   death z, s, pt   npc n, z, s (first meeting)   kill n, z, s (first kill; cls for elites and rares,
--   pt for elites)   boss n, key, z, s, pt   book n, z, s (first read)   bind n, z, s   taxi from, to, z, s
--   rep n, st, was, z, s                      a standing change (st, was: 1 Hated .. 8 Exalted)
--   mount id, n, z, s, item, how             a new mount (how = "bought": its item came from a vendor, the auction
--                                             house, the mail or a trade, item its ID; id the mount's, when known)
--   seen n, cls, z, s                         a rare you saw (your target, under the mouse or by its nameplate), the
--                                             first time, unless you'd slain one of that name (LOR-672)
--   spell id, n, z, s (a new spell, not a higher rank)
--   shot z, s, pt, tg, q, cb, inst, pic, f, clean
--                                             a screenshot, and what you were doing then (for its caption): tg your
--                                             target when it's nobody's character or pet, { n, cls, ty, lv, boss,
--                                             hostile } (boss = 1 for a world boss, a dungeon boss the add-on knows or
--                                             during an encounter; hostile = 1 when you can attack it), q up to 3
--                                             quest IDs from the log (watched first, then this zone's), cb = 1 in
--                                             combat, inst the dungeon's name. One the picture key took (Taking
--                                             pictures, below) also has pic = 1 and f, the stem of the file name the
--                                             game gives it ("WoWScrnShot_100126_195020"), and clean = 1 only when the
--                                             interface really was hidden as it was taken (none in combat, with the
--                                             option off, or when combat brought the interface back first): only a
--                                             clean picture hides the main interface and chat; world nameplates may
--                                             still show names
--   loot n, id, ql, qid, z, s                 your loot of rare quality or better, or a quest's reward item (qid)
--                                             of uncommon or better; ql is the item quality (never an item from your
--                                             mail, a vendor, a trade or the bank)
--   prof n, r, z, s                           a profession reaching 75, 150, 225 or 300 (r)
--   bg n, side, start, inst, out, dur, hk, kb, deaths, honor, obj, left
--                                             a battle in a battleground (Battle.lua, LOR-430): which one (n), the
--                                             side you fought for, when you entered, who won (out: win, loss, draw)
--                                             and your own line of the scoreboard; left = 1 when you left before the
--                                             end. Entering one is a zone event with inst = "pvp"
-- at = "mapID:x:y" (x, y in thousandths of that map) is where it happened, on every event but logout and sync, when
-- the game says (not in a dungeon or on a flight). Journey.Spot reads it, or the map trail for events from before it.
-- The player's name never goes into stored text ($N instead: Capture.Placeholders), and other players' names are never
-- stored.
--
-- LoreForeverJourneyData (the companion's, read only) = { book, chars = { ["Name-Realm"] = {
--   pictures = { { t, file, w, h, cap }, ... } } } }: the pictures matched to shot moments by their t (Pictures,
--   below). Older companions also wrote chapters, a story and written; nothing reads them.
-- The combat log is off limits: registering COMBAT_LOG_EVENT_UNFILTERED shows the player a "blocked" popup.

local _, ns = ...
local Journey = {}
ns.Journey = Journey
local L = ns.L

local MAX_EVENTS = 3600          -- per character (with spots, a level 1-60 record stays under 1 MB); the companion keeps all
local SPOT_GAP = 120             -- seconds a map trail point can be from an event and still say where it happened
local TRIM = 500                 -- dropped from the oldest end when the list is full
local QUICK, SLOW = 10, 120      -- seconds a hearth or portal still explains the next move (SLOW: after a loading screen)
local T = ns.Theme
local GOLD, GREY, WHITE = T.code.gold, T.code.grey, T.code.white
local HEARTH, ASTRAL_RECALL = 8690, 556
local TRAM = 369                 -- the Deeprun Tram's map: a ride between two cities, not a boat
-- Mage teleports and the druids' Teleport: Moonglade move the caster; a mage's Portal spells open one for others.
local TELEPORTS = { [3561] = true, [3562] = true, [3563] = true, [3565] = true, [3566] = true, [3567] = true,
  [18960] = true }
local PORTALS = { [10059] = true, [11416] = true, [11417] = true, [11418] = true, [11419] = true, [11420] = true }
local ELITE = { elite = true, rareelite = true, worldboss = true }
local NOTABLE = { elite = true, rareelite = true, worldboss = true, rare = true }   -- kept as kill.cls
-- The map trail: a look every TRAIL_EVERY seconds, kept when you've moved TRAIL_MOVE of the map. SavedVariables keep
-- the last TRAIL_SESSIONS sessions; a session past TRAIL_MAX points keeps every other one and looks half as often.
local TRAIL_EVERY, TRAIL_MOVE, TRAIL_SESSIONS, TRAIL_MAX = 15, 0.005, 5, 120
local WALK_SPEED = 16            -- yards a second, past any mount: a jump beyond it (hearth, portal, boat) isn't walked
local WALK_EVERY = 2.5           -- seconds between the walk's looks (The tally: six to each of the trail's)
local MILESTONES = { 75, 150, 225, 300 }
local RARE, UNCOMMON = 3, 2      -- item quality: loot from rare up, quest rewards from uncommon up

local function say(msg) DEFAULT_CHAT_FRAME:AddMessage(T.CHAT_PREFIX .. msg) end
local function try(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, a, b, c = pcall(fn, ...)
  if ok then return a, b, c end
end
local function esc(s) return (tostring(s or ""):gsub("|", "||")) end
local function usable(v) return ns.Context.Usable(v) and type(v) == "string" and v ~= "" end
local function scrub(s) return ns.Log.Scrub(s) end
local function settings() return (LoreForeverDB and LoreForeverDB.settings) or {} end
-- Timers run outside the event handler's pcall: an error in one must not reach the player.
local function later(delay, fn) C_Timer.After(delay, function() ns.Guard(fn) end) end

local char           -- this character's record in LoreForeverDB.journey.chars
local loginAt        -- time() of this load's login event (none while Remember my journey is off)
local placeless      -- this load's login event while the game didn't know the zone yet (a real login, LOR-770)
local firstLogin     -- no saved record of this character before this load: its first login with Lore Forever
local switchedLogin  -- logged in on a different saved character than the last logout save on this account
local needCompleted  -- the server's completed-quest list was empty at login: tries left to fetch it again
local resetRoute     -- forget where the player was (Recording, below)
local startTrail     -- start the map trail's timer (The map trail, below)
local takeStock      -- note standings and profession ranks, to see them change (Recording, below)
local onlineFrom     -- time() the online count was last brought up to date (The tally, below)
local titles = {}    -- questID -> title, for quests that have left the log
local turnedIn = {}  -- questID -> GetTime() it was turned in, this session: QUEST_REMOVED without one is abandoned
local P2 = {}        -- Phase 2 recap counters (gearTenure, npcTalks, levelTime, zone-time cache), kept in do..end blocks

-- The realm as GetNormalizedRealmName has it ("ClassicBetaPvE"), even when only GetRealmName answers ("Classic Beta PvE":
-- early in a login, or on some clients): spaces and hyphens out. A key made from the other spelling split a character's
-- heard narrations in two, so a story heard on 10/11 played again on 10/21 (Mike's 0.25.0 questing video).
-- Forever clients can omit realm names; fall back to "Forever" rather than literal "?" there.
function Journey.Realm()
  local realm = try(GetNormalizedRealmName)
  if type(realm) == "string" and realm ~= "" then return realm end
  realm = try(GetRealmName)
  if type(realm) == "string" and realm ~= "" then return (realm:gsub("[%s%-]", "")) end
  local getCvar = (_G.C_CVar and _G.C_CVar.GetCVar) or _G.GetCVar
  realm = getCvar and try(getCvar, "realmName")
  if type(realm) == "string" and realm ~= "" then return (realm:gsub("[%s%-]", "")) end
  if ns.Capture and ns.Capture.Game and ns.Capture.Game((try(GetBuildInfo))) == "forever" then
    return "Forever"
  end
  return "?"
end

-- The character's own id from its GUID ("Player-4372-0A1B2C3D" -> "0A1B2C3D"), or nil before the game knows it.
local function playerId()
  local guid = try(UnitGUID, "player")
  return type(guid) == "string" and guid:match("^Player%-%d+%-(%x+)$") or nil
end

-- Whether a record from before records carried a GUID could be this character's: nothing in it says otherwise.
local function couldBeMine(c)
  local info = ns.Context and ns.Context.Character and ns.Context.Character() or {}
  return not ((c.class and info.class and c.class ~= info.class) or (c.race and info.race and c.race ~= info.race))
end

-- A renamed or realm-moved character keeps its game GUID, so the record saved under its old "Name-Realm" is still its own:
-- found by the whole GUID (noteIdentity), or, on a record from before that, by the GUID's id on the same realm. A
-- character deleted and remade under the same name has a new GUID and gets its own record (CharKey's "#id").
local function sameCharacter(c, guid, id, realm)
  if type(c) ~= "table" then return false end
  local saved = type(c.identity) == "table" and c.identity.guid
  if type(saved) == "string" then return saved == guid end
  return c.guid == id and (c.realm == realm or (c.realm == "?" and type(realm) == "string" and realm ~= ""))
end

-- A copy of a saved table, so a join is worked out apart from the record and lands all at once.
local function copyOf(v)
  if type(v) ~= "table" then return v end
  local out = {}
  for k, x in pairs(v) do out[k] = copyOf(x) end
  return out
end

-- Earliest wins for times seen ({ [name] = t }); the rest fills in what `into` lacks.
local function foldSeen(into, from)
  for k, v in pairs(from) do
    local mine = into[k]
    if mine == nil then into[k] = v
    elseif type(mine) == "table" and type(v) == "table" then foldSeen(mine, v)
    elseif type(mine) == "number" and type(v) == "number" and v > 0 and (mine <= 0 or v < mine) then into[k] = v end
  end
end
local KEEP_NEWER = { streak = true, lastDay = true, played = true, playedAt = true }
local function foldCounts(into, from)
  for k, v in pairs(from) do
    local mine = into[k]
    if mine == nil then into[k] = v
    elseif type(mine) == "table" and type(v) == "table" then foldCounts(mine, v)
    elseif type(mine) == "number" and type(v) == "number" and not KEEP_NEWER[k] then
      into[k] = (k == "best" or k == "v") and math.max(mine, v) or mine + v
    end
  end
end
-- Fill in what `into` lacks; on a clash the older store's entry wins (the first time it was found or heard).
local function foldOlder(into, from)
  for k, v in pairs(from) do
    if type(into[k]) == "table" and type(v) == "table" then foldOlder(into[k], v) else into[k] = v end
  end
end

-- A journey record the new name already has (a rename from before this carry-over: its first sessions under the new
-- name made one): the older one's history joins it. Events in time order, places and kills from both, the tally's
-- counts added; the older record's other fields go in `entry` (the carried entry), so nothing it had is lost. Worked
-- out on copies, then set in one go: a join that fails part way changes nothing, so it can't repeat at the next login.
local function foldRecord(into, old, entry)
  local events = {}
  for _, list in ipairs({ old.events, into.events }) do
    for _, e in ipairs(type(list) == "table" and list or {}) do events[#events + 1] = { e, #events } end
  end
  table.sort(events, function(a, b)
    local ta, tb = tonumber(type(a[1]) == "table" and a[1].t) or 0, tonumber(type(b[1]) == "table" and b[1].t) or 0
    if ta ~= tb then return ta < tb end
    return a[2] < b[2]
  end)
  for i, e in ipairs(events) do events[i] = e[1] end
  local set = { events = events }
  for _, k in ipairs({ "seen", "trail", "flights", "kills", "tally", "zones" }) do
    if type(old[k]) == "table" then
      set[k] = type(into[k]) == "table" and copyOf(into[k]) or {}
      if k == "kills" or k == "tally" then foldCounts(set[k], old[k]) else foldSeen(set[k], old[k]) end
    end
  end
  if P2.foldGear then P2.foldGear(set, into, old) end
  if P2.foldRecap then P2.foldRecap(set, into, old) end
  if ns.CloudSync and ns.CloudSync.FoldRename then ns.CloudSync.FoldRename(set, into, old) end
  -- The day of the rename was counted under both names.
  local newFirst, oldFirst = tonumber(into.first), tonumber(old.first)
  local t = set.tally
  if t and type(old.tally) == "table" and newFirst and old.tally.lastDay == date("%Y-%m-%d", newFirst)
      and tonumber(t.days) and t.days > 1 then
    t.days = t.days - 1
  end
  if oldFirst and (not newFirst or oldFirst < newFirst) then
    set.first, set.startLevel, set.startCompleted, set.startUnsure = old.first, old.startLevel, old.startCompleted,
      old.startUnsure
  end
  -- Kept whole but for what joined in full: places, the map trail (its newest sessions are all it keeps anyway), and
  -- events while the joined list fits (past MAX_EVENTS the oldest leave it at the next trim, so those stay here).
  local kept = {}
  for k, v in pairs(old) do
    if k ~= "seen" and k ~= "trail" and (k ~= "events" or #events > MAX_EVENTS) then kept[k] = v end
  end
  entry.record = kept
  for k, v in pairs(set) do into[k] = v end
end

-- Every store kept per character under its CharKey, besides the journey record.
local STORES = { { "collection", "chars" }, { "heard" }, { "willoPinsCleared" }, { "playback" } }
local function storeOf(path)
  local t = LoreForeverDB
  for _, k in ipairs(path) do t = type(t) == "table" and t[k] or nil end
  return type(t) == "table" and t or nil
end

-- Another of this account's records under a different key is this character's (it was renamed or moved).
local function ownedElsewhere(chars, key, guid, id, realm)
  for k, c in pairs(chars) do
    if k ~= key and sameCharacter(c, guid, id, realm) then return true end
  end
  return false
end

-- Bring a renamed or realm-moved character's records to its new key: its journey, Found, heard stories, cleared pins
-- and playback. Moved, never trimmed; where the new key already has one, the two join. The record notes the keys it
-- came from (renamedFrom, for Willo), and journey.moved remembers whose each old key was, so it isn't handed to another
-- character (CharKey). The stores go first, each one done once it's moved, then the journey record (an older queue the
-- new name's replaces leaves the old key only once it's in carried): a carry-over cut off part way finishes at the
-- next login and nothing joins twice.
local function carryOver(key, name, realm, id)
  local j = LoreForeverDB.journey
  local guid = try(UnitGUID, "player")
  if type(guid) ~= "string" then return end
  local olds = {}
  for k, c in pairs(j.chars) do
    if k ~= key and sameCharacter(c, guid, id, realm) then olds[#olds + 1] = k end
  end
  table.sort(olds, function(a, b) return (tonumber(j.chars[a].first) or 0) < (tonumber(j.chars[b].first) or 0) end)
  for _, from in ipairs(olds) do
    local entry = { from = from, t = time() }
    for _, path in ipairs(STORES) do
      local all = storeOf(path)
      local was = all and all[from]
      local mine = all and all[key]
      if type(was) == "table" then
        if type(mine) ~= "table" then all[key], all[from] = was, nil
        elseif path[1] == "playback" then entry.playback = was   -- the newer queue stays; the older goes in carried
        else
          -- A page read under the new name stays read: the old name's "new" mark doesn't come back.
          if path[1] == "collection" and type(was.new) == "table" and type(mine.found) == "table" then
            local new = {}
            for k, v in pairs(was.new) do
              if mine.found[k] == nil or (type(mine.new) == "table" and mine.new[k] ~= nil) then new[k] = v end
            end
            was = copyOf(was)
            was.new = new
          end
          foldOlder(mine, was)
          all[from] = nil
        end
      end
    end
    local old, into = j.chars[from], j.chars[key]
    if type(into) == "table" then foldRecord(into, old, entry) else into = old end
    j.moved = type(j.moved) == "table" and j.moved or {}
    j.moved[from] = { id = id, to = key, t = entry.t }
    j.chars[key], j.chars[from] = into, nil
    into.name, into.realm, into.guid = name, realm, into.guid or id
    into.renamedFrom = type(into.renamedFrom) == "table" and into.renamedFrom or {}
    into.renamedFrom[#into.renamedFrom + 1] = { key = from, t = entry.t }
    if entry.record or entry.playback then
      into.carried = type(into.carried) == "table" and into.carried or {}
      into.carried[#into.carried + 1] = entry
    end
    if entry.playback then LoreForeverDB.playback[from] = nil end   -- kept in carried now
    local archive = LoreForeverDB.historyArchive
    if type(archive) == "table" and type(archive.active) == "table" and archive.active[key] == nil then
      archive.active[key] = archive.active[from]   -- the next record starts a stream that follows the old one
    end
  end
end

-- "Name-Realm" (name, realm). Forever's characters have last names that UnitName leaves out, so two characters can
-- share a first name on one realm (LOR-1218: "my 2 characters being recorded as 1"). A record carries the GUID's id of
-- the character it belongs to (open, below); another character with the same name and realm gets "Name-Realm#id", so
-- each keeps its own journey, heard stories, chronicle and notebook: one already there keeps its "#id"; so does one
-- whose plain key another character left by a rename (journey.moved: Willo files that character's journal and notebook
-- under it). A record from before ids is claimed by the first character of its class and race to log in, unless this
-- character's own record is elsewhere (a rename onto that name). Once known, the key is kept for the session, so a
-- moment the game can't say the GUID never lands on the other character's record.
local resolvedKey, carriedTo
local madeBeforeGuid   -- the record open() made new this session before the game said the GUID: this character's
function Journey.CharKey()
  local name = try(UnitName, "player") or "?"
  local realm = Journey.Realm()
  local key = name .. "-" .. realm
  local id = playerId()
  if not id then
    if resolvedKey and resolvedKey:sub(1, #key + 1) == key .. "#" then return resolvedKey, name, realm end
    return key, name, realm
  end
  local j = type(LoreForeverDB) == "table" and type(LoreForeverDB.journey) == "table" and LoreForeverDB.journey
  local chars = j and type(j.chars) == "table" and j.chars
  local own = key .. "#" .. id
  if chars and type(chars[own]) == "table" then
    key = own
  elseif chars then
    local c = chars[key]
    local moved = type(j.moved) == "table" and j.moved[key]
    if type(c) == "table" and c ~= madeBeforeGuid then
      if c.guid and c.guid ~= id
          or not c.guid and (not couldBeMine(c) or ownedElsewhere(chars, key, try(UnitGUID, "player"), id, realm)) then
        key = own
      end
    elseif type(moved) == "table" and moved.id ~= id then
      key = own
    end
  end
  resolvedKey = key
  -- Once a session, as soon as the GUID is known: a record under an old name or realm comes along (carryOver).
  if chars and carriedTo ~= key then
    carriedTo = key
    local ok, err = pcall(carryOver, key, name, realm, id)
    if not ok and geterrorhandler then geterrorhandler()(err) end
  end
  return key, name, realm
end

-- This character's record, or nil (before login, or when it was never recorded).
function Journey.Char() return char end

-- Whether this character had no saved record before this load: Willo has no save to know it by yet (Strip.lua's
-- first-login glance, LOR-1498). A /reload after it is no first login: the reload saved the record.
function Journey.FirstLogin() return firstLogin == true end

-- Whether this load switched from a different saved character on this account (e.g. swapping back from a bank
-- alt): the newest save on disk names the character just left, so Strip.lua glances once to broadcast who is
-- logged in now. Same-character logins and /reload stay dark.
function Journey.SwitchedLogin() return switchedLogin == true end

-- "Remember my journey" (Options): off records nothing new; what's there stays.
function Journey.On() return settings().journey ~= false end

function Journey.PictureBookOn()
  local data = _G.LoreForeverJourneyData
  return type(data) == "table" and data.book == true
end

function Journey.PictureShortcutsOn()
  return Journey.PictureBookOn()
end

-- Offer a free default only: a player's existing picture binding and every other action's binding take precedence.
-- A book switched off never removes a player's saved binding. Never saved (Core.lua), so it's offered at every login;
-- and as with Ask Willo (Strip.OfferAskKey), again whenever bindings change, on entering the world, after combat and 5
-- and 12 s after the first try: WoW loading the saved bindings late, or Core.lua's repair of a character set 10 s in,
-- undid a single try and left the key gone for the session (LOR-537). Once the first minute has passed, a key the
-- player clears themselves stays cleared.
local PICTURE, PICTURE_SETTLE, PICTURE_HINT_AFTER = "LOREFOREVER_PICTURE", 60, 11
local pictureFirst, pictureOffered
local function clock() return (GetTime and GetTime()) or 0 end
function Journey.OfferPictureKey()
  if not ns.BindingsReady then return end          -- not before WoW has loaded the saved bindings (Core.lua)
  if not pictureFirst then                         -- the first try once they're in: try again shortly too
    pictureFirst = clock()
    if C_Timer and C_Timer.After then
      C_Timer.After(5, Journey.OfferPictureKeyHint)
      C_Timer.After(12, Journey.OfferPictureKeyHint)   -- under 15 s: a short retry, not a long-lived timer
    end
  end
  if not Journey.PictureShortcutsOn() or try(InCombatLockdown) or type(GetBindingKey) ~= "function"
      or type(GetBindingAction) ~= "function" or type(SetBinding) ~= "function" then return end
  local existing = try(GetBindingKey, PICTURE)
  if existing then return existing end
  if pictureOffered and clock() - pictureFirst > PICTURE_SETTLE then return end   -- they cleared it: theirs
  for _, key in ipairs({ "F12", "SHIFT-F12" }) do
    local action = try(GetBindingAction, key)
    if action == "" then
      local ok, bound = pcall(SetBinding, key, PICTURE)
      if ok and bound ~= false then   -- never saved: offered again at the next login (Core.lua)
        pictureOffered = key
        return key
      end
    end
  end
end

-- Drop the oldest events once the list is full, so SavedVariables stay small.
local function trim(c)
  if #c.events <= MAX_EVENTS then return end
  if ns.HistoryArchive then ns.HistoryArchive.Snapshot((Journey.CharKey()), c, "hot_trim") end
  local keep = {}
  for i = #c.events - (MAX_EVENTS - TRIM) + 1, #c.events do keep[#keep + 1] = c.events[i] end
  c.events = keep
end

local refreshQueued
-- Where the player is on the map now, as "mapID:x:y" (x, y in thousandths), or nil: in a dungeon, on a flight, or
-- when the game doesn't say (or says in a secret value).
local function spot()
  local inInst, instType = try(IsInInstance)
  if try(UnitOnTaxi, "player") or (inInst and instType ~= "pvp") then return nil end
  local M = _G.C_Map
  local m = M and try(M.GetBestMapForUnit, "player")
  if not ns.Context.Usable(m) or type(m) ~= "number" then return nil end
  local pos = try(M.GetPlayerMapPosition, m, "player")
  local x, y
  if type(pos) == "table" then x, y = try(pos.GetXY, pos) end
  if not (ns.Context.Usable(x) and ns.Context.Usable(y)) or type(x) ~= "number" or type(y) ~= "number"
      or (x < 0.0005 and y < 0.0005) then
    return nil
  end
  return try(string.format, "%d:%d:%d", m, math.floor(x * 1000 + 0.5), math.floor(y * 1000 + 0.5))
end
-- Where you stand right now, the same way: a question copied for Willo carries it, so "pin this spot" keeps the
-- spot on the map (Companion.Payload, LOR-664).
Journey.Here = spot

-- Highest positive level known between two sources, so a stale UnitLevel("player") on logout never overwrites
-- char.level from PLAYER_LEVEL_UP while normal level growth never stalls either (LOR-1711).
local function bestLevel(a, b)
  local na, nb = tonumber(a), tonumber(b)
  if na and na > 0 and nb and nb > 0 then return math.max(na, nb) end
  if na and na > 0 then return na end
  if nb and nb > 0 then return nb end
end

-- made: something the player crafted, never a find (Willo's big moments, Moments.lua).
local function add(kind, fields, made)
  if not (char and Journey.On()) then return nil end
  local e = fields or {}
  e.k, e.t = kind, time()
  e.lv = e.lv or bestLevel(try(UnitLevel, "player"), char and char.level)
  -- at = false: no spot (Battle.lua writes a battle after you may have left it).
  if e.at == false then e.at = nil elseif kind ~= "logout" and kind ~= "sync" then e.at = e.at or spot() end
  if ns.HistoryArchive then e.archiveId = ns.HistoryArchive.Record((Journey.CharKey()), "event", e, e.t) end
  char.events[#char.events + 1] = e
  Journey.eventRev = (Journey.eventRev or 0) + 1
  trim(char)
  if (kind == "lvl" or kind == "boss") and Journey.MilestonePicture then Journey.MilestonePicture() end
  if Journey.OnAdded and not made then pcall(Journey.OnAdded, kind, e) end
  -- Keep an open journey page current, at most once a second.
  if Journey.content and Journey.IsShown() and not refreshQueued then
    refreshQueued = true
    later(1, function() refreshQueued = nil; Journey.Refresh() end)
  end
  return e
end
Journey.Add = add

-- Whether the quest just turned in (id) was carried a long time (Willo's big moments, Moments.lua): taken LONG_QUEST
-- (a day) or more ago (the Design Lead, 11/11: Mike's "a quest carried a long time", made true). It was "taken before a
-- logout, or 3 hours ago", which made most quests from an earlier evening big, and /reload writes a logout: on Mike's
-- stream 11/10 a quest carried 22 minutes over a reload was cheered as long-carried with "Big moments only" on
-- (LOR-1412). False when the journey has no taking of it.
function Journey.CarriedLong(id)
  local LONG_QUEST = 86400   -- (not a main-chunk local: it has room for only 200)
  if not (char and id) then return false end
  for i = #char.events, 1, -1 do
    local e = char.events[i]
    if type(e) == "table" and e.k == "qa" and e.id == id then
      return (tonumber(e.t) and time() - e.t >= LONG_QUEST) or false
    end
  end
  return false
end

local function here()
  local p = ns.Context.Place()
  return p.zone, p.subzone, p
end

-- Race and class of the others in your group, never their names: { "Dwarf Priest", "Human Warrior" }, or nil.
local partyCache
local function party()
  if partyCache then return partyCache end
  local n = try(GetNumSubgroupMembers) or try(GetNumPartyMembers) or 0
  if n == 0 then return nil end
  local out, complete = {}, true
  for i = 1, math.min(n, 4) do
    local race, class = try(UnitRace, "party" .. i), try(UnitClass, "party" .. i)
    if usable(race) and usable(class) then out[#out + 1] = race .. " " .. class else complete = false end
  end
  if #out == 0 then return nil end
  if complete then partyCache = out end
  return out
end

-- Every quest this character has ever completed (the server's list), as a sorted array of IDs.
local function completedQuests()
  local ids = {}
  local QL = _G.C_QuestLog
  local list = QL and try(QL.GetAllCompletedQuestIDs)
  if type(list) == "table" and #list > 0 then
    for _, id in ipairs(list) do ids[#ids + 1] = id end
  else
    local map = try(GetQuestsCompleted)
    for id, done in pairs(type(map) == "table" and map or {}) do
      if done then ids[#ids + 1] = id end
    end
  end
  table.sort(ids)
  return ids
end

-- Titles of the quests in the log. QUEST_LOG_UPDATE fires often, so this reads titles only (no objectives).
local function rememberTitles()
  local QL = _G.C_QuestLog
  if QL and QL.GetNumQuestLogEntries and QL.GetInfo then
    for i = 1, (try(QL.GetNumQuestLogEntries) or 0) do
      local info = try(QL.GetInfo, i)
      if info and not info.isHeader and info.questID and info.title then titles[info.questID] = info.title end
    end
    return
  end
  for _, q in ipairs(ns.Context.Quests()) do
    if q.id and q.title then titles[q.id] = q.title end
  end
end

local function questTitle(id)
  local QL = _G.C_QuestLog
  return titles[id] or (QL and try(QL.GetTitleForQuestID, id)) or (QL and try(QL.GetQuestInfo, id))
end

-- v1 (the companion prototype) recorded a zone event for every subzone change. Keep new places and dungeon entries.
local function migrate(j)
  if (tonumber(j.v) or 1) >= 2 then return end
  for _, c in pairs(j.chars) do
    if type(c) == "table" and type(c.events) == "table" then
      local keep, prev = {}, nil
      for _, e in ipairs(c.events) do
        if e.k ~= "zone" then
          keep[#keep + 1] = e
        else
          local entry = e.inst and not (prev and prev.inst and prev.z == e.z)
          if e.new or entry then keep[#keep + 1] = e end
          prev = e
        end
      end
      c.events = keep
    end
  end
  j.v = 2
end

-- Where a record starts (startLevel, startCompleted): "first" (the first visit, the first meeting) is only true for a
-- record made at level 1 with no quests done. A character that played before the update starts mid-life, and its
-- record's first visit to Stormwind isn't its first.
-- The quests in `ids` that this record didn't see turned in were done before it began.
local function settle(c, ids)
  local mine = {}
  for _, e in ipairs(type(c.events) == "table" and c.events or {}) do
    if type(e) == "table" and e.k == "qt" and e.id then mine[e.id] = true end
  end
  local before = 0
  for _, id in ipairs(ids) do if not mine[id] then before = before + 1 end end
  c.startCompleted, c.startUnsure = before, nil
end

-- A record made before startLevel was kept: its oldest event is the login it was made at, with the level then.
-- When that login is gone (trimmed) it's unknown, and an unknown start counts as mid-life (startLevel 0).
local function inferStart(c)
  local e = type(c.events) == "table" and c.events[1]
  local lv = type(e) == "table" and e.k == "login" and tonumber(e.lv)
  if not lv or (tonumber(c.first) and tonumber(e.t) and math.abs(e.t - c.first) > 5) then
    c.startLevel = 0
    return
  end
  c.startLevel = lv
  settle(c, type(c.completed) == "table" and c.completed or {})
end

-- Whether a record covers this character's whole life (made at level 1 with no quests done, and never switched off
-- since), so "first" is true; otherwise it's only the first one recorded.
function Journey.Whole(c)
  c = c or char
  if type(c) ~= "table" or c.gap then return false end
  if c.startLevel == nil then inferStart(c) end
  return tonumber(c.startLevel) == 1 and tonumber(c.startCompleted) == 0
end

-- The tally ----------------------------------------------------------------------------------------------------------
-- The journey in numbers (LOR-246), for the record's "Journey stats" (JourneyRecord.lua) and the page's stats line:
-- how far you walked in each land, the foes you slew by kind and rank, deaths, and time played. A number per land and
-- per kind, never one per kill or step, so SavedVariables stay small (LOR-134). It's your story, not combat detail.
--   walk     yards walked per land (the zone's name), from the update on: a look at where you are every WALK_EVERY
--            seconds (fight or not), the straight line from the one before on the same map, not on a flight, in a
--            dungeon or in a jump faster than WALK_SPEED (a hearth, a portal, a boat). The map trail can't say it: it
--            keeps a point only every 0.5% of a map, thinned, and only its last sessions. Shown as steps (STEPS in
--            JourneyRecord.lua) with miles or kilometres.
--   kinds    kills by creature type ("Beast"), ranks kills by classification (elite, rare, rareelite, worldboss): known
--            for a kill when it was your target, or one of the same name was this session
--   deaths   every death; online seconds played with the journey on; played the game's /played total when it last
--            said it, at playedAt seconds of online
-- And since v2 (LOR-262, the stats brainstorm):
--   ride, swim, flown   yards of the walk mounted and swimming, and yards flown on flights (looks on the flight too)
--   flights  flights taken per destination; boats boat and zeppelin crossings; inns hearthstone binds per place
--   patrons  quests turned in per quest giver (the NPC you handed it to)
--   time     seconds spent per zone (the trail's 15-second tick, any zone, dungeons too)
--   fish     catches; days, streak, best, lastDay days played, the current and the longest run of days in a row
--   words, heard  words of the lore of your journey (Journey.StoryWords) and narrations heard, as of the last logout
-- A record from before the tally starts it from what it already has: deaths and notable first kills from its events,
-- online from its logins and logouts, flights, boats, binds and days played from its events. The walk, the patrons,
-- time per zone and fish start at zero.

-- The tally's helpers, in a block of their own (the main chunk has room for only 200 locals).
local mapYards, walkYards, walked, day, tally, bump, addPatron, countDay, countOnline, onPlayed
do
  local yardsOf = {}   -- map ID -> { width, height } in yards (false: unknown)

  -- A map's size in yards, or nil when the game doesn't say.
  function mapYards(m)
    local v = yardsOf[m]
    if v == nil then
      v = false
      local M = _G.C_Map
      local w, h
      if M and M.GetMapWorldSize then w, h = try(M.GetMapWorldSize, m) end
      if not (type(w) == "number" and type(h) == "number" and w > 0 and h > 0) and M and M.GetWorldPosFromMapPos then
        -- The map's corners in the world: its x runs along the world's y, and its y along the world's x.
        local vec = _G.CreateVector2D or function(x, y) return { x = x, y = y } end
        local _, a = try(M.GetWorldPosFromMapPos, m, vec(0, 0))
        local _, b = try(M.GetWorldPosFromMapPos, m, vec(1, 1))
        local ax, ay = type(a) == "table" and tonumber(a.x), type(a) == "table" and tonumber(a.y)
        local bx, by = type(b) == "table" and tonumber(b.x), type(b) == "table" and tonumber(b.y)
        if ax and ay and bx and by then w, h = math.abs(ay - by), math.abs(ax - bx) end
      end
      if ns.Context.Usable(w) and ns.Context.Usable(h) and type(w) == "number" and type(h) == "number"
          and w > 0 and h > 0 then
        v = { w, h }
      end
      yardsOf[m] = v
    end
    if v then return v[1], v[2] end
  end

  -- Yards walked from one look to the next, or nil when it wasn't a walk: another map, no size, a jump.
  function walkYards(a, b)
    if not (a and b and a.m == b.m) then return nil end
    local w, h = mapYards(a.m)
    local secs = (tonumber(b.t) or 0) - (tonumber(a.t) or 0)
    if not w or secs <= 0 then return nil end
    local yards = math.sqrt(((b.x - a.x) * w) ^ 2 + ((b.y - a.y) * h) ^ 2)
    if yards > secs * WALK_SPEED + 10 then return nil end
    return yards
  end

  function walked(walk, land, yards)
    if yards and yards >= 1 and usable(land) then walk[land] = math.floor((tonumber(walk[land]) or 0) + yards + 0.5) end
  end

  local TALLY_V = 2
  local MAPS = { "walk", "kinds", "ranks", "flights", "inns", "patrons", "time", "npcTalks", "levelTime" }   -- the tally's { name = n } tables
  local PATRONS = 250   -- quest givers kept; past it, the ones handed a single quest go

  function day(t) return date("%Y-%m-%d", t) end

  -- The day before "2026-10-04" (from its noon, so a clock change doesn't skip one).
  local function dayBefore(d)
    local y, m, dd = tostring(d or ""):match("^(%d+)-(%d+)-(%d+)$")
    return y and day(time({ year = tonumber(y), month = tonumber(m), day = tonumber(dd), hour = 12 }) - 86400) or nil
  end

  -- One more day played: the run of days in a row goes on if the last one was the day before.
  local function addDay(t, d)
    if t.lastDay == d then return end
    t.days = (tonumber(t.days) or 0) + 1
    t.streak = (t.lastDay and t.lastDay == dayBefore(d)) and (tonumber(t.streak) or 0) + 1 or 1
    t.best = math.max(tonumber(t.best) or 0, t.streak)
    t.lastDay = d
  end

  -- Days played from a list of days (the record's logins), oldest first.
  local function countDays(t, days)
    table.sort(days)
    for _, d in ipairs(days) do addDay(t, d) end
  end

  -- What v2 adds, from the record's events: flights, boat crossings, hearthstone binds and days played.
  local function upgrade(t, c)
    for _, k in ipairs(MAPS) do t[k] = type(t[k]) == "table" and t[k] or {} end
    if (tonumber(t.v) or 1) >= TALLY_V then return end
    local days = {}
    for _, e in ipairs(type(c.events) == "table" and c.events or {}) do
      if type(e) == "table" then
        if e.k == "taxi" and usable(e.to) then t.flights[e.to] = (t.flights[e.to] or 0) + 1
        elseif e.k == "zone" and e.how == "boat" then t.boats = (t.boats or 0) + 1
        elseif e.k == "bind" and usable(e.n) then t.inns[e.n] = (t.inns[e.n] or 0) + 1
        elseif e.k == "login" and tonumber(e.t) then days[#days + 1] = day(e.t) end
      end
    end
    countDays(t, days)
    t.v = TALLY_V
  end

  -- A new tally, from what the record already has.
  local function newTally(c)
    local t = { walk = {}, kinds = {}, ranks = {}, deaths = 0, online = 0 }
    local login
    for _, e in ipairs(c.events) do
      if type(e) == "table" then
        if e.k == "death" then t.deaths = t.deaths + 1
        elseif e.k == "kill" and NOTABLE[e.cls or ""] then t.ranks[e.cls] = (t.ranks[e.cls] or 0) + 1
        elseif e.k == "login" then login = tonumber(e.t)
        elseif e.k == "logout" and login and tonumber(e.t) then
          t.online = t.online + math.max(0, e.t - login)
          login = nil
        end
      end
    end
    return t
  end

  -- This character's tally (made when it's first needed; one from LOR-246 gets v2's from its events).
  function tally()
    if type(char.tally) ~= "table" then char.tally = newTally(char) end
    local t = char.tally
    upgrade(t, char)
    return t
  end

  -- One more in a { name = n } table of the tally.
  function bump(map, name, by)
    if not usable(name) then return end
    local t = tally()[map]
    t[name] = (tonumber(t[name]) or 0) + (by or 1)
  end

  -- One more quest handed to this quest giver. Past PATRONS of them, the ones handed a single quest go.
  function addPatron(giver)
    bump("patrons", giver)
    local p, n = tally().patrons, 0
    for _ in pairs(p) do n = n + 1 end
    if n > PATRONS then for k, v in pairs(p) do if v == 1 and k ~= giver then p[k] = nil end end end
  end

  -- A day played: the first login of a day adds it, and to the run of days in a row.
  function countDay() addDay(tally(), day(time())) end

  -- Seconds played with the journey on, this session's included.
  function Journey.Online()
    if not char then return 0 end
    local t = type(char.tally) == "table" and char.tally or {}
    return (tonumber(t.online) or 0) + (onlineFrom and math.max(0, time() - onlineFrom) or 0)
  end

  -- This session's time so far goes into the tally (at logout and /reload, and when the journey is switched off).
  function countOnline()
    if char and onlineFrom then
      local t = tally()
      t.online = math.floor((tonumber(t.online) or 0) + math.max(0, time() - onlineFrom))
    end
    onlineFrom = nil
  end

  -- The game's /played: the total then, and how much online had been counted at that moment.
  function onPlayed(total)
    if type(total) ~= "number" or not ns.Context.Usable(total) or total <= 0 then return end
    local t = tally()
    t.played, t.playedAt = math.floor(total), math.floor(Journey.Online())
  end
end

-- Phase 2 recap counters (LOR-1767): gear tenure, NPC talk frequency, played time per level, and cached zone time
-- (uses cached in-world snapshots so PLAYER_LOGOUT never zeroes worn gear or loses the last zone when APIs return nil).
do
  local GEAR_CAP, SLOTS = 40, 19
  local NPC_TALKS_CAP, NPC_TALKS_KEEP, TALK_DEBOUNCE = 200, 150, 15
  local LEVEL_CAP = 60
  local inWorldGear, gearReady, loggingOut = {}, false, false
  local lastNpc, lastNpcAt = nil, 0
  local levelAtOnline = nil
  local timeAt, cachedZone = nil, nil

  local function readSlot(slot)
    local id = tonumber((try(GetInventoryItemID, "player", slot)))
    if not id or id <= 0 or not ns.Context.Usable(id) then return nil end
    local link = try(GetInventoryItemLink, "player", slot)
    local name = (_G.C_Item and try(C_Item.GetItemNameByID, id)) or try(GetItemInfo, id)
    if not usable(name) and type(link) == "string" then name = link:match("%[(.-)%]") end
    return { id = id, n = usable(name) and name or ("Item " .. id) }
  end

  local function ensureGT()
    if type(char.gearTenure) ~= "table" then char.gearTenure = {} end
    local gt = char.gearTenure
    gt.active = type(gt.active) == "table" and gt.active or {}
    gt.items = type(gt.items) == "table" and gt.items or {}
    return gt
  end

  local function pruneGear(gt)
    local protected, list = {}, {}
    for _, act in pairs(gt.active) do
      if type(act) == "table" and act.id then protected[tostring(act.id)] = true end
    end
    local total = 0
    for k, it in pairs(gt.items) do
      if type(it) == "table" then
        total = total + 1
        if not protected[tostring(k)] then list[#list + 1] = { k = k, secs = tonumber(it.secs) or 0 } end
      else
        gt.items[k] = nil
      end
    end
    if total <= GEAR_CAP or #list == 0 then return end
    table.sort(list, function(a, b)
      if a.secs ~= b.secs then return a.secs < b.secs end
      return tostring(a.k) < tostring(b.k)
    end)
    local drop = total - GEAR_CAP
    for i = 1, math.min(drop, #list) do gt.items[list[i].k] = nil end
  end

  local function flushAct(gt, sk, act, nowOn, nowT, lv)
    if type(act) ~= "table" or not act.id then gt.active[sk] = nil return end
    local base = tonumber(act.atOnline) or nowOn
    local delta = math.max(0, math.floor(nowOn - base))
    act.atOnline = nowOn
    local ik = tostring(act.id)
    local it = type(gt.items[ik]) == "table" and gt.items[ik] or nil
    if not it then
      it = { id = act.id, n = act.n, slot = tonumber(sk) or 0, secs = 0,
             lvFrom = act.lvFrom or lv, lvTo = lv, tFrom = act.atT or nowT, tTo = nowT }
      gt.items[ik] = it
    end
    if delta > 0 then it.secs = math.floor((tonumber(it.secs) or 0) + delta) end
    if usable(act.n) and (not usable(it.n) or tostring(it.n):match("^Item %d+$")) then it.n = act.n end
    if lv then it.lvTo = math.max(tonumber(it.lvTo) or lv, lv) end
    it.tTo = nowT
  end

  local function reconcileSlot(slot, live, nowOn, nowT, lv)
    local gt = ensureGT()
    local sk = tostring(slot)
    local act = gt.active[sk]
    if type(act) == "table" and (not live or act.id ~= live.id) then
      flushAct(gt, sk, act, nowOn, nowT, lv)
      gt.active[sk] = nil
      act = nil
    end
    if live then
      if type(act) == "table" then
        act.n = live.n or act.n
        local it = gt.items[tostring(live.id)]
        if type(it) == "table" then
          it.slot = slot
          if usable(live.n) then it.n = live.n end
        end
      else
        local ik = tostring(live.id)
        gt.active[sk] = { id = live.id, n = live.n, atOnline = nowOn, atT = nowT, lvFrom = lv }
        local it = type(gt.items[ik]) == "table" and gt.items[ik] or nil
        if not it then
          gt.items[ik] = { id = live.id, n = live.n, slot = slot, secs = 0,
                           lvFrom = lv, lvTo = lv, tFrom = nowT, tTo = nowT }
        else
          it.slot = slot
          if usable(live.n) then it.n = live.n end
          it.tTo = nowT
          if lv then it.lvTo = math.max(tonumber(it.lvTo) or lv, lv) end
        end
        pruneGear(gt)
      end
    end
  end

  function P2.initGear(mode)
    if mode == "retry" then gearReady = true end
    loggingOut = false
    if not (char and Journey.On()) then return end
    local snap, any = {}, false
    for slot = 1, SLOTS do
      local item = readSlot(slot)
      if item then snap[slot] = item; any = true end
    end
    if not (any or gearReady) then return end
    gearReady = true
    inWorldGear = snap
    local nowOn, nowT, lv = Journey.Online(), time(), tonumber(char.level)
    local gt = ensureGT()
    -- Reset session baseline without crediting offline or crashed intervals.
    for _, act in pairs(gt.active) do
      if type(act) == "table" then act.atOnline = nowOn end
    end
    for slot = 1, SLOTS do reconcileSlot(slot, snap[slot], nowOn, nowT, lv) end
  end

  function P2.onGearChanged(slot, isEmpty)
    if loggingOut or not (char and Journey.On()) then return end
    slot = tonumber(slot)
    if not slot or slot < 1 or slot > SLOTS then return end
    local live = (not isEmpty) and readSlot(slot) or nil
    inWorldGear[slot] = live
    reconcileSlot(slot, live, Journey.Online(), time(), tonumber(char.level))
  end

  function P2.flushGear(leaving, force)
    if leaving then loggingOut = true end
    if not (char and (Journey.On() or force)) then return end
    local gt = ensureGT()
    local nowOn, nowT, lv = Journey.Online(), time(), tonumber(char.level)
    for sk, act in pairs(gt.active) do flushAct(gt, sk, act, nowOn, nowT, lv) end
    pruneGear(gt)
  end

  function P2.foldGear(set, into, old)
    if type(old.gearTenure) ~= "table" then return end
    local dst = type(into.gearTenure) == "table" and copyOf(into.gearTenure) or { active = {}, items = {} }
    dst.active = type(dst.active) == "table" and dst.active or {}
    dst.items = type(dst.items) == "table" and dst.items or {}
    if next(dst.active) == nil and type(old.gearTenure.active) == "table" then
      dst.active = copyOf(old.gearTenure.active)
    end
    for k, v in pairs(type(old.gearTenure.items) == "table" and old.gearTenure.items or {}) do
      if type(v) == "table" then
        local cur = dst.items[k]
        if type(cur) ~= "table" then
          dst.items[k] = copyOf(v)
        else
          cur.secs = (tonumber(cur.secs) or 0) + (tonumber(v.secs) or 0)
          if v.lvFrom and (not cur.lvFrom or v.lvFrom < cur.lvFrom) then cur.lvFrom = v.lvFrom end
          if v.lvTo and (not cur.lvTo or v.lvTo > cur.lvTo) then cur.lvTo = v.lvTo end
          if v.tFrom and (not cur.tFrom or v.tFrom < cur.tFrom) then cur.tFrom = v.tFrom end
          if v.tTo and (not cur.tTo or v.tTo > cur.tTo) then cur.tTo = v.tTo end
        end
      end
    end
    pruneGear(dst)
    set.gearTenure = dst
  end

  function P2.noteNpcTalk(name)
    if not (char and Journey.On() and usable(name)) then return end
    local now = clock()
    if name == lastNpc and (now - lastNpcAt) < TALK_DEBOUNCE then return end
    lastNpc, lastNpcAt = name, now
    bump("npcTalks", name)
    local tbl, n = tally().npcTalks, 0
    for _ in pairs(tbl) do n = n + 1 end
    if n <= NPC_TALKS_CAP then return end
    for k, v in pairs(tbl) do
      if (tonumber(v) or 0) <= 1 and k ~= name then tbl[k] = nil; n = n - 1 end
    end
    if n <= NPC_TALKS_CAP then return end
    local list = {}
    for k, v in pairs(tbl) do
      if k ~= name then list[#list + 1] = { k = k, n = tonumber(v) or 0 } end
    end
    table.sort(list, function(a, b) if a.n ~= b.n then return a.n > b.n end return a.k < b.k end)
    local keep = math.max(0, NPC_TALKS_KEEP - 1)
    for i = keep + 1, #list do tbl[list[i].k] = nil end
  end

  function P2.initLevelTime()
    levelAtOnline = char and Journey.Online() or nil
  end

  function P2.flushLevelTime(lv, force)
    if not (char and (Journey.On() or force)) then return end
    local nowOn = Journey.Online()
    local base = levelAtOnline or nowOn
    levelAtOnline = nowOn
    local secs = math.floor(math.max(0, nowOn - base))
    lv = tonumber(lv) or tonumber(char.level)
    if secs <= 0 or not lv or lv < 1 or lv > 100 then return end
    local lt = tally().levelTime
    local key = tostring(math.floor(lv))
    lt[key] = math.floor((tonumber(lt[key]) or 0) + secs)
    local n = 0
    for _ in pairs(lt) do n = n + 1 end
    if n > LEVEL_CAP then
      local keys = {}
      for k in pairs(lt) do keys[#keys + 1] = k end
      table.sort(keys, function(a, b) return (tonumber(a) or 0) < (tonumber(b) or 0) end)
      for i = 1, #keys - LEVEL_CAP do lt[keys[i]] = nil end
    end
  end

  function P2.resetTime(z)
    timeAt = time()
    if usable(z) then cachedZone = z end
  end

  function P2.noteZone(z)
    if usable(z) then cachedZone = z end
  end

  function P2.countTime(leaving, force)
    local now = time()
    local last = timeAt
    timeAt = now
    local live = not leaving and try(GetRealZoneText) or nil
    if usable(live) then cachedZone = live end
    local zone = usable(live) and live or cachedZone
    if not (char and (Journey.On() or force) and last) then return end
    local secs = math.min(math.max(0, now - last), 2 * TRAIL_EVERY)
    if secs > 0 and usable(zone) then bump("time", zone, secs) end
  end

  function P2.inCombat()
    return (InCombatLockdown and try(InCombatLockdown) and true)
      or (try(UnitAffectingCombat, "player") and true) or false
  end

  function P2.hasSeenToast(c, tier)
    if type(c) ~= "table" then return false end
    if tier == 60 and c.recap60Toasted then return true end
    return type(c.recapToastSeen) == "table" and c.recapToastSeen[tier] == true
  end

  function P2.markToastSeen(c, tier)
    if type(c) ~= "table" then return end
    c.recapToastSeen = type(c.recapToastSeen) == "table" and c.recapToastSeen or {}
    c.recapToastSeen[tier] = true
    if tier == 60 then c.recap60Toasted = true end
  end

  function P2.foldRecap(set, into, old)
    local seen, any = {}, false
    local function mergeSeen(src)
      if type(src) ~= "table" then return end
      for k, v in pairs(src) do
        if v then seen[k] = true; any = true end
      end
    end
    mergeSeen(old and old.recapToastSeen)
    mergeSeen(into and into.recapToastSeen)
    if (old and old.recap60Toasted) or (into and into.recap60Toasted) or seen[60] then
      seen[60] = true
      any = true
      set.recap60Toasted = true
    end
    if any then set.recapToastSeen = seen end
    local d = math.max(tonumber(old and old.recapBannerDismissedTier) or 0,
      tonumber(into and into.recapBannerDismissedTier) or 0)
    if d > 0 then set.recapBannerDismissedTier = d end
  end

  function P2.shouldShowBanner(c)
    if type(c) ~= "table" then return false end
    local lv = tonumber(c.level) or 0
    if lv < 10 then return false end
    local tier = lv >= 60 and 60 or 10
    return (tonumber(c.recapBannerDismissedTier) or 0) < tier
  end

  function P2.recapStatsText(c, limit, nums)
    if type(c) ~= "table" then return "" end
    local JR = ns.JourneyRecord
    local n = nums or (JR and JR.Numbers and JR.Numbers(c)) or {}
    local parts = {}
    local quests = #(type(c.completed) == "table" and c.completed or {})
    if quests > 0 then
      parts[#parts + 1] = string.format(quests == 1 and L["%d quest done"] or L["%d quests done"], quests)
    end
    local yards = tonumber(n.yards) or 0
    if yards >= 1 then
      local dist = Journey.Km() and (yards * 0.9144 / 1000) or (yards / 1760)
      parts[#parts + 1] = dist >= 0.1 and Journey.Distance(yards) or Journey.StepsText(yards)
    end
    local slain = tonumber(n.slain) or 0
    if slain > 0 then
      parts[#parts + 1] = string.format(slain == 1 and L["%d foe"] or L["%d foes"], slain)
    end
    local places = 0
    for _ in pairs(type(c.seen) == "table" and type(c.seen.place) == "table" and c.seen.place or {}) do
      places = places + 1
    end
    if places > 0 and #parts < (limit or 3) then
      parts[#parts + 1] = string.format(places == 1 and L["%d place"] or L["%d places"], places)
    end
    while #parts > (limit or 3) do parts[#parts] = nil end
    return table.concat(parts, ns.Lang.Dotted(" · "))
  end

  function P2.queueRecapToast(tier)
    if not (char and tier) or P2.hasSeenToast(char, tier) then return end
    if P2.inCombat() then
      P2.pendingToastTier = math.max(tonumber(P2.pendingToastTier) or 0, tier)
    elseif P2.showRecapToast then
      pcall(P2.showRecapToast, tier)
    end
  end

  function P2.maybeCatchUpToast()
    if not char then return end
    local lv = tonumber(char.level) or 0
    if lv >= 60 and not P2.hasSeenToast(char, 60) and (tonumber(P2.pendingToastTier) or 0) < 60 then
      P2.queueRecapToast(60)
    end
  end
end

-- The character's guild, for Willo's friends (LOR-511: friends in the same guild; Willo sends it only while the player
-- shares where they are). Right after login the game may not know it yet: keep the saved one until it does, and drop
-- it only once the game says the character is in no guild.
local function noteGuild(c)
  if not c then return end
  local name = try(GetGuildInfo, "player")
  if type(name) == "string" and name ~= "" then c.guild = name
  elseif try(IsInGuild) == false then c.guild = nil end
end

-- What names this character for good, as the game reports it (One Character Record): the whole GUID, region and game
-- version, for the site to make its lasting ID from. Saved raw, with the name calls beside them, because what Forever
-- answers is only known from what players' games save. t is the server's clock, so a PC with a wrong one can't pose as newer.
local function noteIdentity(c)
  if type(c) ~= "table" then return end
  local guid = try(UnitGUID, "player")
  if type(guid) ~= "string" or not guid:match("^Player%-%d+%-%x+$") then return end
  local id = type(c.identity) == "table" and c.identity or {}
  id.guid = guid
  id.region = tonumber((try(GetCurrentRegion))) or id.region
  id.project = tonumber(_G.WOW_PROJECT_ID) or id.project
  id.game = ns.Capture and ns.Capture.Game((try(GetBuildInfo))) or id.game
  id.full = try(GetUnitName, "player", true)
  id.pvp = try(UnitPVPName, "player")
  id.t = tonumber((try(GetServerTime))) or id.t
  c.identity = id
end

-- Durable uncapped visited-zone/dungeon index (`char.zones`): written live on zone entry & boss kill, never pruned
-- by trim(), and deterministically backfilled from events, seen.place, seen.boss, Collection, and HistoryArchive.
do
  local backfillSig

  local function countTbl(t)
    local n = 0
    if type(t) == "table" then for _ in pairs(t) do n = n + 1 end end
    return n
  end

  local function low(s)
    return (ns.Engine and ns.Engine.lower and ns.Engine.lower(s)) or string.lower(tostring(s or ""))
  end

  local function noteZone(c, z, t, defaultNow)
    if type(c) ~= "table" or not usable(z) then return end
    if type(c.zones) ~= "table" then c.zones = {} end
    local nt = tonumber(t)
    if not nt or nt < 0 or (nt == 0 and defaultNow) then nt = defaultNow and time() or 0 end
    local cur = c.zones[z]
    if cur == nil then
      c.zones[z] = nt
    elseif type(cur) == "number" then
      if nt > 0 and (cur <= 0 or nt < cur) then c.zones[z] = nt end
    elseif type(cur) == "table" then
      local ct = tonumber(cur.first or cur.t) or 0
      if nt > 0 and (ct <= 0 or nt < ct) then cur.first = nt end
    end
  end

  function Journey.NoteZone(c, z, t) noteZone(c, z, t, t == nil) end

  local function backfillBosses(c, seenBoss)
    if type(seenBoss) ~= "table" then return end
    local chapters = ns.DungeonMaps and ns.DungeonMaps.chapters
    if type(chapters) ~= "table" then return end
    local dbZones = ns.DB and ns.DB.zones or {}
    local dbEntries = ns.DB and ns.DB.entries or {}
    for ck, chData in pairs(chapters) do
      if type(chData) == "table" and usable(chData.name) then
        local zInfo = dbZones[ck]
        for _, bk in ipairs((zInfo and zInfo.b) or {}) do
          local be = dbEntries[bk]
          local bName = (be and be.n) or bk
          if seenBoss[bName] then noteZone(c, chData.name, seenBoss[bName]) end
        end
        for _, bName in ipairs(chData.bosses or {}) do
          if seenBoss[bName] then noteZone(c, chData.name, seenBoss[bName]) end
        end
        if chData.names then
          for bName, stamp in pairs(seenBoss) do
            local ak = chData.names[low(bName)]
            local a = ak and chData.anchors and chData.anchors[ak]
            if a and a.k == "boss" then noteZone(c, chData.name, stamp) end
          end
        end
      end
    end
  end

  function Journey.BackfillZones(c, charKey)
    if type(c) ~= "table" then return end
    if type(c.zones) ~= "table" then c.zones = {} end
    charKey = charKey or (Journey.CharKey and Journey.CharKey())
    local colChars = type(LoreForeverDB) == "table" and type(LoreForeverDB.collection) == "table"
      and LoreForeverDB.collection.chars
    local colStore = (charKey and type(colChars) == "table" and colChars[charKey])
      or (c == char and ns.Collection and ns.Collection.Store and ns.Collection.Store()) or nil
    local found = type(colStore) == "table" and type(colStore.found) == "table" and colStore.found or nil
    local ha = type(LoreForeverDB) == "table" and type(LoreForeverDB.historyArchive) == "table"
      and LoreForeverDB.historyArchive or nil
    local archN = 0
    if type(ha) == "table" and type(ha.streams) == "table" then
      for _, s in pairs(ha.streams) do
        if type(s) == "table" and (not charKey or s.character == charKey) and type(s.records) == "table" then
          archN = archN + #s.records
        end
      end
    end
    local DM = ns.DungeonMap
    local sig = table.concat({
      tostring(c), tostring(charKey or ""),
      type(c.events) == "table" and #c.events or 0, Journey.eventRev or 0,
      countTbl(c.zones),
      countTbl(type(c.seen) == "table" and c.seen.place or nil),
      countTbl(type(c.seen) == "table" and c.seen.boss or nil),
      countTbl(found),
      ns.Collection and ns.Collection.Revision and ns.Collection.Revision() or 0,
      archN,
      tostring(ns.DB), tostring(ns.DungeonMaps), tostring(DM),
    }, "|")
    if backfillSig == sig then return end

    for _, e in ipairs(type(c.events) == "table" and c.events or {}) do
      if type(e) == "table" and e.k ~= "logout" and e.k ~= "sync" and usable(e.z) then
        noteZone(c, e.z, tonumber(e.t) or 0)
      end
    end
    local seen = type(c.seen) == "table" and c.seen or {}
    for pk, stamp in pairs(type(seen.place) == "table" and seen.place or {}) do
      if type(pk) == "string" then
        local zn = pk:match("^(.-)|") or pk
        if usable(zn) then noteZone(c, zn, tonumber(stamp) or 0) end
      end
    end
    backfillBosses(c, seen.boss)

    if found and DM and DM.CollectionVisit then
      local db = ns.DB
      local entriesTbl = db and db.entries or {}
      local zonesTbl = db and db.zones or {}
      local chapters = ns.DungeonMaps and ns.DungeonMaps.chapters or {}
      for k, stamp in pairs(found) do
        local e = entriesTbl[k]
        local z = e and e.z and zonesTbl[e.z]
        if z and usable(z.n) and z.t == "dungeon" and not chapters[e.z] then
          local ok, t = DM.CollectionVisit(e.z, nil, k, stamp)
          if ok then noteZone(c, z.n, t) end
        end
        local seenCk
        if e and e.z and chapters[e.z] then
          seenCk = e.z
          local ok, t = DM.CollectionVisit(e.z, chapters[e.z], k, stamp)
          if ok and usable(chapters[e.z].name) then noteZone(c, chapters[e.z].name, t) end
        end
        local a = DM.AnchorForKey and DM.AnchorForKey(k)
        if a and a.ck and a.ck ~= seenCk and chapters[a.ck] then
          local ok, t = DM.CollectionVisit(a.ck, chapters[a.ck], k, stamp)
          if ok and usable(chapters[a.ck].name) then noteZone(c, chapters[a.ck].name, t) end
        end
        if type(stamp) == "string" then
          local place = stamp:match("^%d*;[^;]*;[^;]*;([^;]*)")
          if usable(place) then
            for ck, chData in pairs(chapters) do
              if ck ~= seenCk and (not a or ck ~= a.ck) and type(chData) == "table" and usable(chData.name) then
                local ok, t = DM.CollectionVisit(ck, chData, k, stamp)
                if ok then noteZone(c, chData.name, t) end
              end
            end
          end
        end
      end
    end

    if type(ha) == "table" and type(ha.streams) == "table" then
      for _, s in pairs(ha.streams) do
        if type(s) == "table" and (not charKey or s.character == charKey) and type(s.records) == "table" then
          for _, rec in ipairs(s.records) do
            if type(rec) == "table" and type(rec.payload) == "table" then
              if rec.kind == "event" and rec.payload.k ~= "logout" and rec.payload.k ~= "sync"
                  and usable(rec.payload.z) then
                noteZone(c, rec.payload.z, tonumber(rec.payload.t) or tonumber(rec.time) or 0)
              elseif rec.kind == "snapshot" and type(rec.payload.journey) == "table" then
                local sj = rec.payload.journey
                for zn, zv in pairs(type(sj.zones) == "table" and sj.zones or {}) do
                  noteZone(c, zn, type(zv) == "table" and (zv.first or zv.t) or zv)
                end
                local sSeen = type(sj.seen) == "table" and sj.seen or {}
                for pk, st in pairs(type(sSeen.place) == "table" and sSeen.place or {}) do
                  local zn = type(pk) == "string" and (pk:match("^(.-)|") or pk)
                  if usable(zn) then noteZone(c, zn, st) end
                end
                backfillBosses(c, sSeen.boss)
              end
            end
          end
        end
      end
    end

    backfillSig = table.concat({
      tostring(c), tostring(charKey or ""),
      type(c.events) == "table" and #c.events or 0, Journey.eventRev or 0,
      countTbl(c.zones),
      countTbl(type(c.seen) == "table" and c.seen.place or nil),
      countTbl(type(c.seen) == "table" and c.seen.boss or nil),
      countTbl(found),
      ns.Collection and ns.Collection.Revision and ns.Collection.Revision() or 0,
      archN,
      tostring(ns.DB), tostring(ns.DungeonMaps), tostring(DM),
    }, "|")
  end
end

-- Create or update this character's record (the sheet and the server's completed list).
local function open()
  local j = LoreForeverDB.journey
  local key, name, realm = Journey.CharKey()
  local prevLast = type(j.lastChar) == "string" and j.lastChar or nil
  if not prevLast then
    local bestT, bestK = 0, nil
    for k, rec in pairs(j.chars) do
      if type(rec) == "table" then
        local t = tonumber(rec.lastSync) or 0
        local evs = type(rec.events) == "table" and rec.events
        local lastEv = evs and evs[#evs]
        local et = type(lastEv) == "table" and tonumber(lastEv.t) or 0
        if et > t then t = et end
        if t > bestT then bestT, bestK = t, k end
      end
    end
    prevLast = bestK
  end
  local new = not j.chars[key]
  firstLogin = new
  switchedLogin = (not new) and (prevLast ~= nil) and (prevLast ~= key)
  j.lastChar = key
  local c = j.chars[key] or { first = time(), events = {} }
  if new and not playerId() then madeBeforeGuid = c end
  j.chars[key] = c
  c.name, c.realm = name, realm
  c.guid = c.guid or playerId()   -- whose record this is (Journey.CharKey)
  noteIdentity(c)
  c.events = type(c.events) == "table" and c.events or {}
  c.seen = type(c.seen) == "table" and c.seen or {}
  for _, k in ipairs({ "place", "npc", "mob", "book", "boss", "rare" }) do c.seen[k] = c.seen[k] or {} end
  c.zones = type(c.zones) == "table" and c.zones or {}
  c.kills = c.kills or {}
  if type(c.trail) ~= "table" then c.trail = nil end   -- made with the first point kept
  local info = ns.Context.Character()
  c.race, c.raceName, c.class, c.className = info.race, info.raceName, info.class, info.className
  c.faction, c.sex = info.faction, info.sex
  c.level = bestLevel(info.level, c.level) or info.level
  noteGuild(c)
  -- The server's list can come back empty this early: keep the saved one and ask again at the next quest log update.
  local ids = completedQuests()
  if new then
    c.startLevel, c.startCompleted = tonumber(info.level) or 0, #ids
    c.startUnsure = #ids == 0 or nil     -- maybe not loaded yet: settled when the list comes
  elseif c.startLevel == nil then
    inferStart(c)
  elseif c.startUnsure and #ids > 0 then
    settle(c, ids)
  end
  if #ids > 0 or type(c.completed) ~= "table" then c.completed = ids end
  needCompleted = #ids == 0 and 20 or nil
  trim(c)
  char = c
  Journey.BackfillZones(c, key)
  pcall(tally)   -- a record from before the tally gets one now, from its events and trail
  return c
end

local bossKeys = {}   -- entry key -> true for every dungeon boss the add-on has lore on (zones[*].b)

-- At login, before the panel is set up.
function Journey.Init()
  Journey.eventRev = (Journey.eventRev or 0) + 1
  local db = LoreForeverDB
  db.journey = type(db.journey) == "table" and db.journey or {}
  db.journey.chars = type(db.journey.chars) == "table" and db.journey.chars or {}
  migrate(db.journey)
  db.journey.v = ns.HistoryArchive and ns.HistoryArchive.On() and 3 or 2
  db.texts = type(db.texts) == "table" and db.texts or {}
  db.texts.gossip = db.texts.gossip or {}
  db.texts.books = db.texts.books or {}
  -- The captured text's bookkeeping (Capture.lua: what NPCs say, who saw each line, what we lack); its errors are
  -- reported and never stop the journey.
  if ns.Capture then
    local ok, err = pcall(ns.Capture.Init)
    if not ok and geterrorhandler then geterrorhandler()(err) end
  end
  for _, z in pairs(ns.DB and ns.DB.zones or {}) do
    for _, k in ipairs(z.b or {}) do bossKeys[k] = true end
  end
  if Journey.On() then
    open()
    if ns.CloudSync and ns.CloudSync.BootstrapOrigin then pcall(ns.CloudSync.BootstrapOrigin, char) end
    rememberTitles()
    local z, s = here()
    local login = add("login", { z = z, s = s })
    -- A real login runs before the game knows the zone (a /reload knows it). Without one, Willo kept the place from
    -- before the login until the next save; onPlace gives it the first place it knows.
    placeless = login and not usable(z) and login or nil
    loginAt = time()
    onlineFrom = loginAt
    pcall(countDay)
    pcall(P2.resetTime, z)
    pcall(P2.initLevelTime)
    pcall(P2.initGear)
    takeStock()
    if ns.Stock then pcall(ns.Stock.Take, char) end   -- what Willo's goals count (Stock.lua)
  else
    char = db.journey.chars[(Journey.CharKey())]
    if ns.CloudSync and ns.CloudSync.EnsureOrigin then pcall(ns.CloudSync.EnsureOrigin) end
    firstLogin = false   -- nothing is recorded with it off, so every load would look like a first: the sky stays dark
    switchedLogin = false
  end
  startTrail()
  if _G.TakeTaxiNode and hooksecurefunc then pcall(hooksecurefunc, "TakeTaxiNode", Journey.OnTakeTaxi) end
  Journey.OfferPictureKeyHint()
end

-- Refresh session baselines and derived maps after CloudSync.Apply() folds remote Journey or Collection progress.
-- Preserves cold-login `placeless` reference across c.events replacement and rebases P2 gear/level timers cleanly.
function Journey.OnCloudSyncApplied(c, key, eventsReplaced, charChanged, colChanged)
  if charChanged ~= false then
    Journey.eventRev = (Journey.eventRev or 0) + 1
  end
  if c and c == char then
    if eventsReplaced and placeless and type(c.events) == "table" then
      for i = #c.events, 1, -1 do
        local ev = c.events[i]
        if type(ev) == "table" and ev.k == "login" and ev.t == (placeless.t or loginAt) and not usable(ev.z) then
          placeless = ev
          break
        end
      end
    end
    if charChanged ~= false then
      if type(c.tally) == "table" then pcall(tally) end
      local nowOn = Journey.Online()
      if type(c.gearTenure) == "table" and type(c.gearTenure.active) == "table" then
        for _, act in pairs(c.gearTenure.active) do
          if type(act) == "table" then act.atOnline = nowOn end
        end
      end
      pcall(P2.initLevelTime)
      pcall(P2.initGear)
    end
    if charChanged ~= false or colChanged then
      Journey.BackfillZones(c, key or (Journey.CharKey()))
    end
  end
end

-- Identify the usable key when it changes, including a player's own binding; unchanged reloads stay quiet. Runs once
-- the saved bindings are in (Core.lua's bindingsReady), at each retry above and when bindings change. Said only once
-- they've settled (the 12 s try or later, with the player's own keys loaded), so it never names a key a late load
-- clears a moment after.
function Journey.OfferPictureKeyHint()
  local key = Journey.OfferPictureKey()
  if not (pictureFirst and clock() - pictureFirst >= PICTURE_HINT_AFTER and ns.BindingsLoaded
      and ns.BindingsLoaded()) then return end
  if key and settings().pictureKeyHint ~= key then
    settings().pictureKeyHint = key
    say(string.format(L["Press %s or Ctrl-click the minimap book to take a journey picture. Change the key in Lore Forever's Options."], esc(key)))
  end
end

local pictureBinder = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "UPDATE_BINDINGS", "PLAYER_REGEN_ENABLED" }) do
  pcall(pictureBinder.RegisterEvent, pictureBinder, e)
end
pictureBinder:SetScript("OnEvent", function() pcall(Journey.OfferPictureKeyHint) end)

-- "Remember my journey" was switched on in Options: start recording from here.
function Journey.OnToggle()
  resetRoute()
  if Journey.On() and LoreForeverDB.journey then
    -- It was off for a while: what happened then isn't in the record, so nothing in it is certainly a first.
    local was = type(LoreForeverDB.journey.chars) == "table" and LoreForeverDB.journey.chars[(Journey.CharKey())]
    if type(was) == "table" then was.gap = true end
    open()
    takeStock(true)   -- what changed while it was off isn't a moment
    onlineFrom = onlineFrom or time()
    pcall(P2.resetTime, (here()))
    pcall(P2.initLevelTime)
    pcall(P2.initGear, "retry")
  else
    pcall(P2.countTime, true, true)
    pcall(P2.flushLevelTime, char and char.level, true)
    pcall(P2.flushGear, true, true)
    pcall(countOnline)   -- switched off: the time so far counts, the rest doesn't
    if ns.CloudSync and ns.CloudSync.SyncLocalOrigin then pcall(ns.CloudSync.SyncLocalOrigin, char) end
  end
  Journey.Refresh()
end

-- The companion's data -----------------------------------------------------------------------------------------------

-- Look up this character in a table Willo wrote (chars, historyChars[install], prepQuests, planQuests, prepEnds,
-- skyBosses, prepCarry). On Forever's first session before a /reload save exists on disk, Willo only knows the
-- character as Name-? (or Name-?#id for GUID-suffixed twins), so fall back to that key when Name-Forever is absent.
function Journey.WilloChar(tbl)
  if type(tbl) ~= "table" then return nil end
  local key, name, realm = Journey.CharKey()
  if type(key) ~= "string" then return nil end
  if tbl[key] ~= nil then return tbl[key] end
  if realm == "Forever" and type(name) == "string" then
    local suffix = key:match("^.-%-Forever(#.+)$")
    return tbl[name .. "-?" .. (suffix or "")]
  elseif realm == nil then
    local n, suffix = key:match("^(.-)%-Forever(#.+)$")
    if not n then n = key:match("^(.-)%-Forever$") end
    if n and n ~= "" then return tbl[n .. "-?" .. (suffix or "")] end
  end
end

-- What the companion wrote for this character: { pictures = { {t, file, w, h, cap}, ... } (Pictures, below), pins =
-- { {n, note, z, s, x, y, d}, ... } (Journey.Pins) }, or nil.
function Journey.Data()
  local data = _G.LoreForeverJourneyData
  if type(data) ~= "table" then return end
  local archive = type(LoreForeverDB) == "table" and LoreForeverDB.historyArchive
  local installs = data.historyChars
  if type(archive) == "table" and type(archive.install) == "string" and type(installs) == "table" then
    local chars = installs[archive.install]
    local mine = Journey.WilloChar(chars)
    if type(mine) == "table" then return mine end
  end
  local mine = Journey.WilloChar(data.chars)
  return type(mine) == "table" and mine or nil
end

-- Saving -------------------------------------------------------------------------------------------------------------

-- The game only writes SavedVariables on /reload or logout, so "Update my journey" reloads the interface. Called
-- from a button click (ReloadUI needs one).
function Journey.Sync()
  if char and Journey.On() then
    add("sync")
    char.lastSync = time()
  end
  ReloadUI()
  -- Still here a moment later: the reload didn't happen (the game refused it).
  later(2, function() say(L["type /reload to save your journey now."]) end)
end

StaticPopupDialogs["LOREFOREVER_JOURNEY_SYNC"] = {
  OnAccept = function() Journey.Sync() end,
  timeout = 0,
  whileDead = true,
  hideOnEscape = true,
  preferredIndex = STATICPOPUP_NUMDIALOGS,   -- the last popup slot, so other add-ons' popups don't taint ours
}

-- Ask before saving: Update my journey and /lore sync. With the controller interface on it saves at once: a game popup
-- shown from our code taints the controller for the session (LOR-481), and the click or command already asked.
function Journey.AskSync()
  if ns.Context.GamepadUI() then return Journey.Sync() end
  local d = StaticPopupDialogs["LOREFOREVER_JOURNEY_SYNC"]
  d.text = L["Save your journey now? This reloads the interface for a few seconds."]
  d.button1, d.button2 = L["Save and reload"], CANCEL or L["Cancel"]
  StaticPopup_Show("LOREFOREVER_JOURNEY_SYNC")
end

-- Counts for the journey page.
function Journey.Stats()
  if not char then return {} end
  local function count(t) local n = 0 for _ in pairs(t or {}) do n = n + 1 end return n end
  local s = char.seen
  return { quests = #(char.completed or {}), places = count(s.place), people = count(s.npc), foes = count(s.mob),
    bosses = count(s.boss), level = char.level }
end

-- Distances in kilometres? The player's pick (a click on the page's stats line), else kilometres in every language
-- but English.
function Journey.Km()
  local pick = settings().distance
  if pick == "km" or pick == "mi" then return pick == "km" end
  local locale = ns.lang and ns.lang.locale or "enUS"
  return locale ~= "enUS" and locale ~= "enGB"
end

-- A distance in yards in miles or kilometres (Journey.Km).
function Journey.Distance(yards)
  if Journey.Km() then return string.format(L["%s km"], string.format("%.1f", yards * 0.9144 / 1000)) end
  return string.format(L["%s miles"], string.format("%.1f", yards / 1760))
end

-- "12,345" (the game's own grouping when it has one).
local function big(n)
  n = math.floor(n + 0.5)
  local s = _G.BreakUpLargeNumbers and try(_G.BreakUpLargeNumbers, n)
  return type(s) == "string" and s or tostring(n)
end

-- "74,150 steps" for a walk in yards (JourneyRecord.Steps).
function Journey.StepsText(yards) return string.format(L["%s steps"], big(ns.JourneyRecord.Steps(yards))) end

-- Click on the stats line: miles or kilometres.
function Journey.ToggleDistance(owner)
  LoreForeverDB.settings = LoreForeverDB.settings or {}
  LoreForeverDB.settings.distance = Journey.Km() and "mi" or "km"
  Journey.Refresh()
  if owner and GameTooltip.IsOwned and GameTooltip:IsOwned(owner) then Journey.NumbersTip(owner) end
end

-- The tooltip over the page's stats line: the journey in numbers (JourneyRecord.Numbers, from the tally; LOR-246).
function Journey.NumbersTip(owner)
  if not (char and ns.JourneyRecord) then return end
  local s = ns.JourneyRecord.Numbers(char)
  GameTooltip:SetOwner(owner, "ANCHOR_BOTTOMLEFT")
  GameTooltip:AddLine(L["Your journey in numbers"])
  local function line(text) T.Tip(text, "tipText", true) end
  if s.yards >= 1 then
    line(string.format(L["Walked: %s"], Journey.StepsText(s.yards) .. " (" .. Journey.Distance(s.yards) .. ")"))
  end
  line(string.format(L["Foes slain: %d"], s.slain))
  if s.elites > 0 then line(string.format(L["Elites slain: %d"], s.elites)) end
  if s.rares > 0 then line(string.format(L["Rares slain: %d"], s.rares)) end
  line(string.format(L["Deaths: %d"], s.deaths))
  local function hours(sec) return string.format("%.1f", sec / 3600) end
  if s.played then line(string.format(L["Hours played: %s"], hours(s.played)))
  elseif s.online >= 360 then line(string.format(L["Hours recorded: %s"], hours(s.online))) end
  local most = {}
  for i = 1, math.min(3, #s.lands) do most[i] = s.lands[i].name end
  if #most > 0 then line(string.format(L["Walked most in %s"], table.concat(most, ", "))) end
  -- LOR-262: how you traveled, where you live, who you work for, your days, your story.
  if s.ride >= 1 then line(string.format(L["Ridden: %s"], Journey.Distance(s.ride))) end
  if s.swim >= 1 then line(string.format(L["Swum: %s"], Journey.Distance(s.swim))) end
  if s.flown >= 1 then line(string.format(L["Flown: %s"], Journey.Distance(s.flown))) end
  if s.fish > 0 then line(string.format(L["Fish caught: %d"], s.fish)) end
  if s.time[1] then line(string.format(L["Your home: %s"], s.time[1].name)) end
  if s.patrons[1] then line(string.format(L["Most loyal patron: %s"], s.patrons[1].name)) end
  if s.days > 0 then line(string.format(L["Days played: %d"], s.days)) end
  if s.best > 1 then line(string.format(L["Longest play streak: %d"], s.best)) end
  local words = Journey.StoryWords() or s.words
  if words and words >= 150 then
    line(string.format(L["Your story so far takes about %d minutes to read aloud."], math.floor(words / 150 + 0.5)))
  end
  local ago = Journey.OnThisDay and Journey.OnThisDay()
  if ago then line(ago) end
  if not s.played then T.Tip(L["Type /played to add your time played."], "muted", true) end
  if s.yards >= 1 then
    T.Tip(Journey.Km() and L["Click to show miles."] or L["Click to show kilometres."], "muted", true)
  end
  GameTooltip:Show()
end

-- Moments --------------------------------------------------------------------------------------------------------------

local ROW_H, HEAD_H, MOMENTS, FOES = 34, 22, 200, 5  -- MOMENTS: on the page's timeline
local function howText(how)
  if how == "flight" then return L["by flight"]
  elseif how == "hearth" then return L["by hearthstone"]
  elseif how == "boat" then return L["by boat"]
  elseif how == "corpse" then return L["as a spirit"]
  elseif how == "portal" then return L["by portal"] end
end

-- The game's own word for a standing (1 Hated .. 8 Exalted), in your language.
local function standingText(st)
  if type(st) ~= "number" then return "?" end
  local label = try(GetText, "FACTION_STANDING_LABEL" .. st, try(UnitSex, "player")) or _G["FACTION_STANDING_LABEL" .. st]
  return usable(label) and label or tostring(st)
end
Journey.StandingText = standingText   -- for the copied record (JourneyRecord.lua)

-- An entry by its exact name (a book, an item, a faction), or nil.
local function named(name)
  local idx = ns.DB and ns.DB.index
  return type(name) == "string" and name ~= "" and idx and idx.name[ns.Engine.lower(name)] or nil
end

-- A place's entry by its name: the subzone (in this zone, when the name is shared), an area of one, or the zone.
local function placeNamed(name, zone)
  local eng, db = ns.engine, ns.DB
  if type(name) ~= "string" or name == "" or not (eng and db) then return nil end
  local key = try(eng.SubzoneKey, eng, name, zone) or try(eng.AreaKey, eng, name, zone)
  if key and db.entries[key] then return key end
  local zk = eng:ZoneKey(name)
  return zk and db.entries["zone:" .. zk] and ("zone:" .. zk) or nil
end

-- Showing the journey, from what a moment is about to the welcome back, in a block of its own (the main chunk has
-- room for only 200 locals, and nothing below needs these).
do
  -- The lore entry a moment is about, if the add-on has one: the quest, the person, the foe (or the story of its kind:
  -- "Razormane Hunter" is a quilboar), the boss, the place, the book or item, the faction, where the hearthstone was set
  -- or where a flight went.
  local function loreKey(e)
    local db, eng = ns.DB, ns.engine
    if not (db and eng) then return nil end
    if (e.k == "qt" or e.k == "qx" or e.k == "qa") and e.id then return db.index.quest[e.id] end
    if e.k == "boss" and e.key then return e.key end
    if (e.k == "npc" or e.k == "kill" or e.k == "boss") and e.n then
      local key, how = eng:KeyForName(e.n)
      return (how == "exact" or (how == "mob" and e.k == "kill")) and key or nil
    end
    if e.k == "zone" then
      local sub = e.s and eng:SubzoneKey(e.s, e.z)   -- the Undercity's Canals, not Stormwind's
      if sub then return sub end
      local zk = eng:ZoneKey(e.z)
      return zk and ("zone:" .. zk) or nil
    end
    if e.k == "book" or e.k == "loot" or e.k == "rep" then return named(e.n) end
    if e.k == "bind" then return placeNamed(e.n, e.z) end
    if e.k == "taxi" and type(e.to) == "string" then
      return placeNamed(e.to:match("^([^,]+)"), e.z) or placeNamed(e.to:match(",%s*(.+)$"), e.z)
    end
  end

  -- Where a moment happened, as a lore entry (the subzone, else the zone): what a moment with no entry of its own opens.
  local function placeKey(e)
    if type(e) ~= "table" then return nil end
    return (e.s and e.s ~= e.z and placeNamed(e.s, e.z)) or placeNamed(e.z, e.z)
  end

  -- Where a moment happened: map ID, x and y (0 to 1), and how it's known: "at" (saved with it) or "trail" (the map
  -- trail's nearest point within SPOT_GAP, for moments from before spots were saved). nil when neither says, and for
  -- dungeon moments, whose trail points are outside.
  function Journey.Spot(e, c)
    c = c or char; if type(e) ~= "table" then return nil end
    if type(e.at) == "string" then
      local nm, nx, ny = e.at:match("^(%d+):(%d+):(%d+)$"); nm, nx, ny = tonumber(nm), tonumber(nx), tonumber(ny)
      if nm and nm > 0 and nx and ny and nx >= 0 and nx <= 1000 and ny >= 0 and ny <= 1000 and not (nx == 0 and ny == 0) then return nm, nx / 1000, ny / 1000, "at" end
    end
    if ns.DungeonMap and ns.DungeonMap.SpotForEvent then
      local dm, dx, dy = ns.DungeonMap.SpotForEvent(e)
      if dm then return dm, dx, dy, "dungeon" end
    end
    local t = tonumber(e.t)
    if not t or e.inst or e.k == "boss" or type(c) ~= "table" or type(c.trail) ~= "table" then return nil end
    local best, gap
    for _, pts in pairs(c.trail) do
      if type(pts) == "table" then
        for _, p in ipairs(pts) do
          local d = type(p) == "table" and math.abs((tonumber(p.t) or 0) - t)
          local pm, px, py = type(p) == "table" and tonumber(p.m), type(p) == "table" and tonumber(p.x), type(p) == "table" and tonumber(p.y)
          if d and d <= SPOT_GAP and (not gap or d < gap) and pm and pm > 0 and px and py and px >= 0 and px <= 1 and py >= 0 and py <= 1 and not (px < 0.0005 and py < 0.0005) then best, gap = p, d end
        end
      end
    end
    if best then return tonumber(best.m), tonumber(best.x), tonumber(best.y), "trail" end
  end

  -- One line about a moment: title and the grey line under it, or nil for events that aren't moments.
  local function describe(e)
    local where = e.s or e.z
    local function sub(...)
      local parts = {}
      for i = 1, select("#", ...) do
        local v = select(i, ...)
        if v and v ~= "" then parts[#parts + 1] = v end
      end
      return table.concat(parts, ns.Lang.Dotted("  ·  "))
    end
    local with = type(e.pt) == "table" and #e.pt > 0 and string.format(L["with %s"], table.concat(e.pt, ", ")) or nil
    if e.k == "qt" or e.k == "qa" or e.k == "qx" then
      -- The quest's name: as kept, else its page's or the one the quest log kept. With none, what happened is the title
      -- ("Quest 102" read as raw data; 11/4).
      local id = tonumber(e.id)
      local key = id and ns.DB and ns.DB.index and ns.DB.index.quest and ns.DB.index.quest[id]
      local page = key and ns.DB.entries[key]
      local kept = id and ns.Log.KeptQuest(id)
      local name = e.q or (page and page.n) or (type(kept) == "table" and kept.title ~= "" and kept.title) or nil
      local label = e.k == "qt" and L["Quest done"] or e.k == "qa" and L["Quest accepted"] or L["Quest abandoned"]
      local place = e.k == "qt" and (with or where) or where
      if not name then return label, sub(place) end
      return name, sub(label, place)
    elseif e.k == "zone" then
      -- In a dungeon, an event that isn't a new place is an entry; a new room inside isn't.
      local entry = e.inst and (e.how == "instance" or not e.new)
      -- "New" and "first" only when the record covers the whole life (Journey.Whole).
      local label = entry and (e.inst == "pvp" and (e.new and L["Battleground entered"] or L["Battleground entered again"])
          or (e.new and L["Dungeon entered"] or L["Dungeon entered again"]))
        or (Journey.Whole() and L["New place"] or L["Place visited"])
      return e.s or e.z, sub(label, e.s and e.s ~= e.z and e.z, howText(e.how))
    elseif e.k == "bg" then
      local result = e.out == "win" and L["Victory"] or e.out == "loss" and L["Defeat"] or e.out == "draw" and L["Draw"]
        or e.left and L["Left before the end"] or L["Battle"]
      local kb, hk = tonumber(e.kb) or 0, tonumber(e.hk) or 0
      return e.n, sub(result, kb > 0 and string.format(L["%d killing blows"], kb),
        hk > 0 and string.format(L["%d honorable kills"], hk))
    elseif e.k == "lvl" then return string.format(L["Reached level %d"], e.lv or 0), where or ""
    elseif e.k == "boss" then return e.n, sub(L["Boss defeated"], with or e.z)
    elseif e.k == "death" then return where and string.format(L["Died in %s"], where) or L["Died"], with or e.z or ""
    elseif e.k == "kill" then return e.n, sub(Journey.Whole() and L["First kill"] or L["Defeated"], where)
    elseif e.k == "npc" then return e.n, sub(L["Met"], where)
    elseif e.k == "book" then return e.n, sub(L["Read"], where)
    elseif e.k == "bind" then return string.format(L["Hearthstone set to %s"], e.n or where or "?"), e.z or ""
    elseif e.k == "taxi" then
      return string.format(L["Flew to %s"], e.to or where or "?"), e.from and string.format(L["from %s"], e.from) or ""
    elseif e.k == "rep" then return string.format(L["%s with %s"], standingText(e.st), e.n or "?"), sub(L["Reputation"], where)
    elseif e.k == "mount" then
      return e.n or L["A new mount"], sub(e.how == "bought" and L["Mount bought"] or L["New mount"], where)
    elseif e.k == "seen" then return e.n, sub(L["Rare spotted"], where)
    elseif e.k == "spell" then return e.n, sub(L["Learned"], where)
    elseif e.k == "loot" then return e.n, sub(e.qid and L["Quest reward"] or L["Found"], where)
    elseif e.k == "prof" then return (e.n or "?") .. " " .. (e.r or 0), sub(L["Profession milestone"], where)
    elseif e.k == "shot" then
      -- One the companion brought into the game is a picture (Pictures, below).
      if Journey.Picture(e) then
        return where and string.format(L["Picture in %s"], where) or L["Picture"], e.s and e.z or ""
      end
      return where and string.format(L["Screenshot in %s"], where) or L["Screenshot"], e.s and e.z or ""
    end
  end

  -- "On this day" (LOR-262): a moment from a week, a month or a year ago today, the most notable of that day, as
  -- "A week ago today: Edwin VanCleef (Boss defeated)", or nil. now: time() (for tests).
  function Journey.OnThisDay(now)
    if not char then return nil end
    local AGO_RANK = { boss = 1, lvl = 2, mount = 3, zone = 4, kill = 5, qt = 6, npc = 7, book = 8, loot = 9 }
    now = now or time()
    local d = date("*t", now)
    d.hour = 12
    local function back(field, n)
      local t = { year = d.year, month = d.month, day = d.day, hour = 12 }
      t[field] = t[field] - n
      local at = time(t)
      -- A month back from the 31st that lands on another day of the month isn't "a month ago today".
      return (field == "day" or date("*t", at).day == d.day) and day(at) or nil
    end
    for _, ago in ipairs({ { back("day", 7), L["A week ago today: %s"] }, { back("month", 1), L["A month ago today: %s"] },
                           { back("year", 1), L["A year ago today: %s"] } }) do
      local best
      for _, e in ipairs(ago[1] and char.events or {}) do
        local r = type(e) == "table" and AGO_RANK[e.k]
        if r and (e.k ~= "zone" or e.new) and tonumber(e.t) and day(e.t) == ago[1] and (not best or r < best.r) then
          best = { r = r, e = e }
        end
      end
      if best then
        local title, sub = describe(best.e)
        -- The part before the first separator (a plain find: the dot is several bytes, and Cyrillic text shares them).
        local cut = type(sub) == "string" and sub:find(ns.Lang.dot, 1, true)
        local label = cut and sub:sub(1, cut - 1):match("^(.-)%s*$") or sub
        return string.format(ago[2], (label and label ~= "" and label ~= title) and (title .. " (" .. label .. ")") or title)
      end
    end
  end

  -- The journey page ---------------------------------------------------------------------------------------------------
  -- A page over the chat, where History opens, from the Journey button and /lore journey: a timeline of your moments by
  -- play session (newest first) with filters for quests, fights and milestones, and beside it the journey map
  -- (JourneyMap.lua): where the moment under the mouse happened, and your road there. The row the map shows wears a gold
  -- mark. A moment opens its lore in the chat and closes the page (Shift-click: its narration joins the playlist, a
  -- quest's its quest giver's words): its own entry, else the place it happened (rows that open something end in a small
  -- gold arrow; the tooltip names it).
  -- When the page is narrow, the map steps aside and the list takes the width. Bigger map opens the map in a window of
  -- its own over the panel, with the filters; Esc closes it.

  local SESSION_GAP = 1800            -- seconds without an event before a login starts a new play session (not a /reload)
  local RECAP_SESSIONS = 10           -- play sessions looked back for the Welcome back recap
  local EARLIER = 200                 -- earlier quests listed by name
  local MAP_FROM = 470                -- the narrowest page that has the map beside the list
  local CHIPS_TOP, LIST_TOP, LIST_BOTTOM = -66, 94, 52   -- the footer: the note, then the buttons
  local BANNER_H, BANNER_GAP = 48, 6

  -- Each event kind's filter, and each filter's colour (its chip's dot, the row's dot and the map's).
  local FILTER_OF = { qa = "quest", qt = "quest", qx = "quest", boss = "fight", kill = "fight", death = "fight",
    bg = "fight", seen = "fight", lvl = "mile", zone = "mile", mount = "mile", rep = "mile", prof = "mile", loot = "mile" }
  local COLOR = { quest = { 1, 0.82, 0 }, fight = { 0.92, 0.42, 0.32 }, mile = { 0.62, 0.83, 1 },
    other = { 0.8, 0.8, 0.8 } }
  COLOR.done = COLOR.quest
  -- The same four as ink, for the page's dots and titles on parchment (each 4.5:1 or better on it).
  local INK_COLOR = { quest = { 0.45, 0.29, 0.02 }, fight = { 0.58, 0.14, 0.08 }, mile = { 0.12, 0.30, 0.52 },
    other = { 0.26, 0.15, 0.05 } }
  INK_COLOR.done = INK_COLOR.quest
  -- done: the quest history (LOR-40), every quest this character completed, by zone (no map).
  local FILTERS = { "all", "quest", "done", "fight", "mile" }
  local MAP_FILTERS = { "all", "quest", "fight", "mile" }   -- the large map's (Completed has no map)
  local ASPECT = 668 / 1002                                -- the map art's height / width
  local function filterLabel(f)
    return (f == "quest" and L["Quests"]) or (f == "done" and L["Completed"]) or (f == "fight" and L["Fights"])
      or (f == "mile" and L["Milestones"]) or L["All"]
  end

  -- Play sessions, oldest first: { from = t, to = t, first = i, last = i } over c.events.
  local function sessions(c)
    local out, prev = {}, nil
    for i, e in ipairs(c and c.events or {}) do
      local t = tonumber(e.t) or 0
      local cur = out[#out]
      if not cur or (e.k == "login" and t - prev > SESSION_GAP) then
        cur = { from = t, first = i }
        out[#out + 1] = cur
      end
      cur.to, cur.last, prev = t, i, t
    end
    return out
  end
  function Journey.Sessions() return sessions(char) end

  local function dayText(t)
    local d = date("%Y-%m-%d", t)
    if d == date("%Y-%m-%d", time()) then return L["Today"] end
    if d == date("%Y-%m-%d", time() - 86400) then return L["Yesterday"] end
    return ns.Lang.Date(t)
  end

  local function levelsText(lv1, lv2)
    if not lv1 then return nil end
    return lv1 == lv2 and string.format(L["level %d"], lv1) or string.format(L["levels %d-%d"], lv1, lv2)
  end

  -- Where a session went (its zones in order: the first two and the last) and its level range.
  local function sessionFacts(c, s)
    local zones, seen, lv1, lv2 = {}, {}, nil, nil
    for i = s.first, s.last do
      local e = c.events[i]
      local lv = tonumber(e.lv)
      if lv then lv1, lv2 = math.min(lv1 or lv, lv), math.max(lv2 or lv, lv) end
      if (e.k == "login" or e.k == "zone") and type(e.z) == "string" and e.z ~= "" and not seen[e.z] then
        seen[e.z] = true
        zones[#zones + 1] = e.z
      end
    end
    if #zones > 3 then zones = { zones[1], zones[2], zones[#zones] } end
    return table.concat(zones, ", "), levelsText(lv1, lv2)
  end

  local function joined(...)
    local parts = {}
    for i = 1, select("#", ...) do
      local v = select(i, ...)
      if v and v ~= "" then parts[#parts + 1] = v end
    end
    return table.concat(parts, ns.Lang.Dotted("  ·  "))
  end

  -- The filter the page shows (remembered in settings): all, quest, done, fight or mile.
  function Journey.Filter()
    local f = settings().journeyFilter
    for _, k in ipairs(FILTERS) do if k == f then return f end end
    return "all"
  end

  -- What the page lists for a filter, top to bottom: { head = "..." } or { title, sub, key = lore key, ev = the event,
  -- kind = its filter }. Moments come by play session, newest first. Fights starts with the bosses you've defeated and
  -- the foes you fought most; Quests ends with the quests finished before the record (by name where the add-on has the
  -- quest).
  -- With `match` (the page's search: match(title, sub, zone) -> true to keep), only matching rows are listed, and
  -- headings only over rows that are. Every timeline walks sessions newest-first up to `limit or MOMENTS` moments.
  function Journey.List(filter, match, limit)
    filter = filter or "all"
    local items = {}
    local function keep(title, sub, zone) return not match or match(title, sub, zone) end
    if not char then return items end
    if filter == "done" then return Journey.History(match) end
    if filter == "fight" then
      local bosses = {}
      for name, t in pairs(char.seen.boss or {}) do
        if keep(name) then bosses[#bosses + 1] = { name = name, t = t } end
      end
      table.sort(bosses, function(a, b) return a.t > b.t end)
      if #bosses > 0 then
        items[#items + 1] = { head = L["Bosses defeated"] }
        for _, b in ipairs(bosses) do
          items[#items + 1] = { title = b.name, sub = ns.Lang.Date(b.t), key = loreKey({ k = "boss", n = b.name }) }
        end
      end
      local foes = {}
      for name, n in pairs(char.kills or {}) do
        if keep(name) then foes[#foes + 1] = { name = name, n = n } end
      end
      table.sort(foes, function(a, b) if a.n ~= b.n then return a.n > b.n end return a.name < b.name end)
      if #foes > 0 then
        items[#items + 1] = { head = L["Most fought"] }
        for i = 1, math.min(FOES, #foes) do
          local f = foes[i]
          items[#items + 1] = { title = f.name, sub = string.format(L["%d defeated"], f.n),
            key = loreKey({ k = "kill", n = f.name }) }
        end
      end
    end
    local cap = limit or MOMENTS
    local list, n = sessions(char), 0
    for si = #list, 1, -1 do
      if n >= cap then break end
      local s = list[si]
      local moments = {}
      for i = s.last, s.first, -1 do
        local e = char.events[i]
        local kind = FILTER_OF[e.k] or "other"
        -- All leaves out quests accepted (the Quests filter has them): there'd be two rows for every quest.
        if (filter == "all" and e.k ~= "qa") or kind == filter then
          local title, sub = describe(e)
          if title and keep(title, sub, e.z) then
            local key = loreKey(e)
            moments[#moments + 1] = { title = title, sub = sub, key = key, place = not key and placeKey(e) or nil, ev = e,
              kind = kind }
          end
        end
        if n + #moments >= cap then break end
      end
      if #moments > 0 then
        local route, levels = sessionFacts(char, s)
        items[#items + 1] = { head = joined(dayText(s.from), route, levels) }
        for _, m in ipairs(moments) do items[#items + 1] = m end
        n = n + #moments
      end
    end
    if filter == "quest" then
      local inRecord = {}
      for _, e in ipairs(char.events) do
        if e.k == "qt" and e.id then inRecord[e.id] = true end
      end
      local named, more = {}, 0
      local done = type(char.completed) == "table" and char.completed or {}
      for i = #done, 1, -1 do
        local id = done[i]
        if not inRecord[id] then
          local key = ns.DB and ns.DB.index and ns.DB.index.quest[id]
          local entry = key and ns.DB.entries[key]
          if match and not (entry and entry.n and (keep(entry.n) or (entry.en and keep(entry.en)))) then
            -- searching: unnamed and non-matching quests are left out, not counted
          elseif entry and entry.n and #named < EARLIER then
            named[#named + 1] = { title = entry.n, sub = L["Quest done"], key = key }
          else
            more = more + 1
          end
        end
      end
      if #named + more > 0 then
        items[#items + 1] = { head = string.format(L["Earlier quests (%d)"], #named + more) }
        for _, q in ipairs(named) do items[#items + 1] = q end
        if more > 0 then items[#items + 1] = { head = string.format(L["and %d more"], more), quiet = true } end
      end
    end
    return items
  end

  -- Everything on the All timeline.
  function Journey.Items() return Journey.List("all") end

  -- The quest history (LOR-40) ---------------------------------------------------------------------------------------
  -- Every quest this character completed, newest first, by zone, from what's already kept: the record's turn-ins (when,
  -- where, at what level), the server's completed list (quests done before the record, or whose turn-in was trimmed),
  -- the quest text Capture.lua keeps (LoreForeverDB.quests, shared by the account's characters) and the lore entry.
  -- Nothing new is saved for it. Clicking a quest opens its page in Found (Page.lua: its story, and "What you read",
  -- the text kept here, Journey.KeptText); Shift-click adds its narration to the playlist (UI.QueueQuest).

  local HISTORY = 300                 -- quests listed on Completed; the rest are counted (searching finds them all)
  local QUEST_PARTS = { "text", "objectives", "progress", "completion" }   -- LoreForeverDB.quests[id] fields, in order
  local function partLabel(p)
    return (p == "text" and L["Description"]) or (p == "objectives" and L["Objectives"])
      or (p == "progress" and L["Progress"]) or L["Completion"]
  end

  -- The game's quest templates name you $N, your class $C and your race $R (Capture.Placeholders; 0.7.0 wrote <name>):
  -- shown here as this character's. Only ever on screen.
  local function personal(text) return ns.Capture.Personal(text) end

  -- What the player read of quest id, as the game showed it and Capture.lua kept it: { { part, label, text }, ... } in
  -- reading order (Description, Objectives, Progress, Completion), with the character's name, class and race put back;
  -- nil when none of it was kept (a quest done before the add-on, or with Keep the quest text you see off). The one
  -- reader of kept text, for the Road's "quest text" rows (Journey.History) and the quest's page (Page.lua).
  function Journey.KeptText(id)
    local rec = ns.Log.KeptQuest(id)   -- in the game's language now (LOR-1607)
    if not rec then return nil end
    local out = {}
    for _, p in ipairs(QUEST_PARTS) do
      if usable(rec[p]) then out[#out + 1] = { part = p, label = partLabel(p), text = personal(rec[p]) } end
    end
    return out[1] and out or nil
  end

  -- Title, zone, lore key and kept text for q ({ id, and from a turn-in: t, z, s, lv, pt, title }).
  local function questInfo(q)
    local db = ns.DB
    local key = db and db.index and db.index.quest[q.id]
    local entry = key and db.entries[key]
    local rec = ns.Log.KeptQuest(q.id)
    local zone = entry and entry.z and db.entries["zone:" .. entry.z]
    q.key, q.text = key, Journey.KeptText(q.id)
    q.title = q.title or (rec and usable(rec.title) and rec.title) or (entry and entry.n) or questTitle(q.id)
    q.z = (usable(q.z) and q.z) or (zone and zone.n) or (rec and usable(rec.zone) and rec.zone) or nil
    return q
  end

  -- Every quest this character completed, newest first: those turned in while recording (by their latest turn-in),
  -- then the rest of the server's list, newest ID first. Each is { id, title, z, key, text, t, s, lv, pt, earlier }.
  function Journey.Completed()
    local out, seen = {}, {}
    if not char then return out end
    for i = #char.events, 1, -1 do
      local e = char.events[i]
      if e.k == "qt" and e.id and not seen[e.id] then
        seen[e.id] = true
        out[#out + 1] = questInfo({ id = e.id, title = e.q, t = e.t, z = e.z, s = e.s, lv = e.lv, pt = e.pt })
      end
    end
    local done = type(char.completed) == "table" and char.completed or {}
    local rest = {}
    for _, id in ipairs(done) do
      if not seen[id] then seen[id] = true; rest[#rest + 1] = id end
    end
    table.sort(rest, function(a, b) return a > b end)
    for _, id in ipairs(rest) do out[#out + 1] = questInfo({ id = id, earlier = true }) end
    return out
  end

  -- The Completed list: a heading per zone (zones in the order of their newest quest), its quests under it. Quests with
  -- no name anywhere (not in the lore, never read with the add-on, unknown to the client) are only counted.
  function Journey.History(match)
    local groups, order, listed, more = {}, {}, 0, 0
    for _, q in ipairs(Journey.Completed()) do
      local zone = q.z or L["Other quests"]
      local sub = joined(q.t and ns.Lang.Date(q.t) or L["Done earlier"], q.t and levelsText(tonumber(q.lv), tonumber(q.lv)),
        q.s ~= q.z and q.s or nil, q.text and L["quest text"] or nil)
      if not q.title then
        if not match then more = more + 1 end
      elseif match and not match(q.title, sub, zone) then
        -- searching: left out, not counted
      elseif not match and listed >= HISTORY then
        more = more + 1
      else
        local g = groups[zone]
        if not g then
          g = { zone = zone, quests = {} }
          groups[zone] = g
          order[#order + 1] = g
        end
        g.quests[#g.quests + 1] = { title = q.title, sub = sub, quest = q.id, kind = "done" }
        listed = listed + 1
      end
    end
    local items = {}
    for _, g in ipairs(order) do
      items[#items + 1] = { head = string.format("%s (%d)", g.zone, #g.quests) }
      for _, it in ipairs(g.quests) do items[#items + 1] = it end
    end
    if more > 0 then items[#items + 1] = { head = string.format(L["and %d more"], more), quiet = true } end
    return items
  end

  -- Open a completed quest: its page in Found (the story, what you read of it and, when a voice recorded it, what its
  -- quest giver said). Only a quest Lore Forever has no story for has no page to open: what you read of it, and what is
  -- missing, are written in the chat then, with the Here bookmark lit (the chat is Here's).
  function Journey.OpenQuest(id)
    local UI = ns.UI
    if not (UI and UI.frame and type(id) == "number") then return end
    local q
    for _, x in ipairs(Journey.Completed()) do
      if x.id == id then q = x break end
    end
    q = q or questInfo({ id = id, earlier = true })
    if not UI.frame:IsShown() then UI.frame:Show() end
    Journey.HideBigMap()
    if q.key and UI.OpenChronicle(q.key, "road") then return q end
    Journey.Hide()
    UI.ShowTab("here")
    local when
    if q.t then
      local with = type(q.pt) == "table" and #q.pt > 0 and string.format(L["with %s"], table.concat(q.pt, ", ")) or nil
      when = joined(string.format(L["Completed %s"], ns.Lang.Date(q.t, "year")), levelsText(tonumber(q.lv), tonumber(q.lv)),
        q.s and q.s ~= q.z and (q.s .. ", " .. (q.z or "")) or q.z, with)
    else
      when = L["Completed before Lore Forever began your journey record."]
    end
    local parts = { GOLD .. esc(q.title or string.format(L["Quest %d"], id)) .. "|r", GREY .. esc(when) .. "|r" }
    for _, part in ipairs(q.text or {}) do
      parts[#parts + 1] = "\n" .. GOLD .. part.label .. "|r\n" .. WHITE .. esc(part.text) .. "|r"
    end
    if not q.text then
      parts[#parts + 1] = "\n" .. GREY .. L["Its quest text wasn't kept. Lore Forever keeps the text of the quests you read while it's installed (Options: Keep the quest text you see)."] .. "|r"
    end
    parts[#parts + 1] = GREY .. L["Lore Forever has no story for this quest yet."] .. "|r"
    UI.AddMessage("lore", table.concat(parts, "\n"), nil, nil, nil, nil, nil)
    return q
  end

  -- The page's width and height: its own once it's laid out, else the panel's less the sidebar.
  local function pageSize()
    local p = Journey.page
    local w, h = p and tonumber((p:GetWidth())), p and tonumber((p:GetHeight()))
    local fw = ns.UI.frame and tonumber((ns.UI.frame:GetWidth()))
    local fh = ns.UI.frame and tonumber((ns.UI.frame:GetHeight()))
    w = (w and w > 0) and w or (((fw and fw > 0) and fw or 820) - ns.UI.CHAT_X - 8)
    h = (h and h > 0) and h or (((fh and fh > 0) and fh or 560) - 108)
    return w, h
  end
  Journey.PageSize = pageSize   -- for a Road chapter's page (Road.lua), which sits over this one

  -- The page, over the chat where History opens (UI.Create makes it with the panel).
  function Journey.CreatePage(f)
    local p = CreateFrame("Frame", "LoreForeverJourneyPage", f)
    p:SetPoint("TOPLEFT", ns.UI.CHAT_X - 4, -60)
    p:SetPoint("BOTTOMRIGHT", -ns.UI.BOOK_R, ns.UI.DOCK_H)   -- down over the suggestions and message box, so none of the chat shows
    p:SetFrameLevel((f:GetFrameLevel() or 1) + 20)
    p:EnableMouse(true)
    ns.Theme.Parchment(p, "right")   -- the page is ink on parchment, like the Road's chapters (and opaque: no chat shows)
    ns.Theme.CoverChat(p)
    -- The large map and the picture viewer go with the page (and the panel).
    p:HookScript("OnHide", function() Journey.HideBigMap(); Journey.HidePicture() end)
    p:Hide()
    Journey.page = p
    Journey.CreateView(p)
    p:SetScript("OnSizeChanged", function(self) if self:IsShown() then Journey.Refresh() end end)
    return p
  end

  -- The filter chips from x, y, each as wide as its label (clean vellum plaques, LOR-1951 3A).
  local function chipRow(parent, x, y, filters, ink)
    local chips = {}
    for _, key in ipairs(filters) do
      local b = ink and ns.UI.TextButton(parent, 40, 22, T.font.label, nil, true)
        or ns.UI.TextButton(parent, 40, 22, T.font.label, T.color.tab)
      if ink then T.TabDecor(b, true) end
      b.text:SetJustifyH("CENTER")
      b.text:SetText(filterLabel(key))
      local w = math.max(40, math.floor((T.TextWidth(b.text) or 40) + 18))
      b:SetWidth(w)
      b.chipX = x
      b:SetPoint("TOPLEFT", x, y)
      x = x + w + 4
      b.filter = key
      b:SetScript("OnClick", function(self) Journey.SetFilter(self.filter) end)
      chips[#chips + 1] = b
    end
    return chips
  end

  -- What both maps call back.
  local function mapOptions(large)
    return {
      large = large,
      onWhole = function()
        Journey.mapWhole = not Journey.mapWhole
        Journey.FocusMap(Journey.focus, true)
      end,
      onFocus = function(m) if m ~= Journey.focus then Journey.FocusMap(m, true) end end,
      onOpen = function(m, shift) Journey.OpenMoment(m, shift) end,
      onStep = function(dir) Journey.StepMap(dir) end,
      onExpand = function() Journey.ShowBigMap() end,
      trail = function() return Journey.TrailPoints() end,
      related = function(m) return Journey.Related(m) end,
      tooltip = function(list, owner, canZoom) Journey.MomentTip(list, owner, canZoom) end,
    }
  end

  function Journey.CreateView(view)
    local UI = ns.UI
    local head = UI.Header(view, L["Your journey"], true)
    head:SetPoint("TOPLEFT", 10, -8)
    Journey.head = head
    local close = ns.Theme.Button(view, nil, "paper")
    close:SetHeight(22)
    close:SetPoint("TOPRIGHT", -8, -6)
    close:SetText(L["Back"])
    close:SetWidth(math.max(70, math.floor((T.TextWidth(close:GetFontString()) or 50) + 24)))
    close:SetScript("OnClick", function() Journey.Hide() end)
    Journey.closeButton = close
    -- Search what the chosen filter lists (places, people, quests, foes and their zones), in the header row.
    local search = UI.SearchBox(view, 170, function()
      if Journey.scroll and Journey.scroll.SetVerticalScroll then Journey.scroll:SetVerticalScroll(0) end
      Journey.Refresh()
    end, nil, true)
    search:SetHeight(20)
    search:SetPoint("RIGHT", close, "LEFT", -8, 0)
    Journey.search = search
    -- On a page too narrow for the map beside the list, Map opens it in its own window (QA 10/19: at the panel's usual
    -- width there was no way to see the map, or Willo's pins on it). It starts on the newest moment with a spot.
    local mapButton = ns.Theme.Button(view)
    mapButton:SetHeight(22)
    mapButton:SetPoint("RIGHT", search, "LEFT", -8, 0)   -- the search box makes room for it (Refresh)
    mapButton:SetText(L["Map"])
    mapButton:SetWidth(math.max(50, math.floor((T.TextWidth(mapButton:GetFontString()) or 30) + 24)))
    mapButton:SetScript("OnClick", function()
      local list = Journey.mapMoments or {}
      if not Journey.focus then
        for i = #list, 1, -1 do
          if list[i].spot then Journey.focus = list[i] break end
        end
        Journey.focus = Journey.focus or list[#list]
      end
      Journey.ShowBigMap()
    end)
    mapButton:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
      GameTooltip:AddLine(L["Map"])
      T.Tip(L["Opens the map large. Esc closes it."], "tipText", true)
      GameTooltip:Show()
    end)
    mapButton:SetScript("OnLeave", function() GameTooltip:Hide() end)
    mapButton:Hide()
    Journey.mapButton = mapButton

    local who = T.Ink(view:CreateFontString(nil, "OVERLAY", T.font.small), "inkNote")
    who:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -4)
    who:SetPoint("RIGHT", view, "RIGHT", -10, 0)
    who:SetJustifyH("LEFT")
    Journey.whoLine = who
    -- The stats line, on a frame of its own: hovering it shows the journey in numbers (LOR-246: how far you walked, foes
    -- slain, deaths, time played), and a click switches distances between miles and kilometres.
    local numbers = CreateFrame("Frame", nil, view)
    numbers:SetPoint("TOPLEFT", who, "BOTTOMLEFT", 0, -2)
    numbers:SetPoint("RIGHT", view, "RIGHT", -10, 0)
    numbers:SetHeight(20)
    local stats = T.Ink(numbers:CreateFontString(nil, "OVERLAY", T.font.small), "ink")
    stats:SetPoint("TOPLEFT", 0, -4)
    stats:SetPoint("RIGHT")
    stats:SetJustifyH("LEFT")
    Journey.statsLine = stats
    numbers:EnableMouse(true)
    numbers:SetScript("OnMouseUp", function(self, button)
      if button == nil or button == "LeftButton" then Journey.ToggleDistance(self) end
    end)
    numbers:SetScript("OnEnter", function(self) Journey.NumbersTip(self) end)
    numbers:SetScript("OnLeave", function() GameTooltip:Hide() end)
    Journey.numbersHit = numbers

    -- Native parchment Journey Recap discovery banner (LOR-1780 3A): hidden < Lv 10, dismissible per char-tier via ×.
    local banner = T.Backdrop(CreateFrame("Frame", "LoreForeverJourneyRecapBanner", view, T.BACKDROP_TEMPLATE), "paper")
    banner:SetPoint("TOPLEFT", numbers, "BOTTOMLEFT", 0, -4)
    banner:SetPoint("RIGHT", view, "RIGHT", -10, 0)
    banner:SetHeight(BANNER_H)
    local bannerBg = T.Fill(banner:CreateTexture(nil, "BACKGROUND"), "cardFill")
    bannerBg:SetPoint("TOPLEFT", 2, -2)
    bannerBg:SetPoint("BOTTOMRIGHT", -2, 2)
    banner.bg = bannerBg
    local bannerClose = T.InkClose(banner, 20)
    bannerClose:SetPoint("TOPRIGHT", -6, -6)
    bannerClose:SetScript("OnClick", function()
      if char then
        local lv = tonumber(char.level) or 0
        char.recapBannerDismissedTier = lv >= 60 and 60 or 10
      end
      Journey.Refresh()
    end)
    bannerClose:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:AddLine(L["Close"])
      GameTooltip:Show()
    end)
    bannerClose:SetScript("OnLeave", function() GameTooltip:Hide() end)
    banner.close = bannerClose
    local bannerCta = T.Button(banner, nil, "paper")
    bannerCta:SetHeight(22)
    bannerCta:SetPoint("RIGHT", banner, "RIGHT", -32, 0)
    bannerCta:SetScript("OnClick", function()
      if Journey.PictureBookOn() then
        if Journey.WebRecap then Journey.WebRecap() end
      elseif ns.JourneyRecord and ns.JourneyRecord.Copy then
        ns.JourneyRecord.Copy()
      end
    end)
    banner.cta = bannerCta
    local bannerTitle = T.Ink(banner:CreateFontString(nil, "OVERLAY", T.font.label), "inkAccent")
    bannerTitle:SetPoint("TOPLEFT", 10, -7)
    bannerTitle:SetPoint("RIGHT", bannerCta, "LEFT", -8, 0)
    bannerTitle:SetJustifyH("LEFT")
    if bannerTitle.SetWordWrap then bannerTitle:SetWordWrap(false) end
    banner.title = bannerTitle
    local bannerSub = T.Ink(banner:CreateFontString(nil, "OVERLAY", T.font.small), "inkNote")
    bannerSub:SetPoint("TOPLEFT", bannerTitle, "BOTTOMLEFT", 0, -3)
    bannerSub:SetPoint("RIGHT", bannerCta, "LEFT", -8, 0)
    bannerSub:SetJustifyH("LEFT")
    if bannerSub.SetWordWrap then bannerSub:SetWordWrap(false) end
    banner.sub = bannerSub
    banner:Hide()
    Journey.recapBanner = banner

    -- The filters: chips, each with its colour's dot (All has none).
    Journey.chips = chipRow(view, 10, CHIPS_TOP, FILTERS, true)

    -- The footer: when it was saved, then Copy my journey record (JourneyRecord.lua) and Update my journey, each as
    -- wide as its label, clear of the panel's resize grip (it sits over this corner and takes clicks 28 in from it).
    local sync = ns.Theme.SkinButton(CreateFrame("Button", "LoreForeverJourneySync", view, "UIPanelButtonTemplate"), "primary")
    sync:SetSize(150, 22)
    sync:SetPoint("BOTTOMRIGHT", -18, 8)
    sync:SetText(L["Update my journey"])
    local sw = ns.Theme.TextWidth(sync:GetFontString())
    if sw then sync:SetWidth(math.max(150, sw + 24)) end
    sync:SetScript("OnClick", function() Journey.AskSync() end)
    sync:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:AddLine(L["Update my journey"])
      T.Tip(L["Saves your journey right now. The game only saves it when you log out. This reloads your interface for a few seconds."], "tipText", true)
      T.Tip(L["Your page on loreforeverwow.com:"] .. " " .. L["your stats, the road you took and your story"] .. " (loreforeverwow.com/account)", "tipDim", true)
      GameTooltip:Show()
    end)
    sync:SetScript("OnLeave", function() GameTooltip:Hide() end)
    Journey.syncButton = sync
    if ns.JourneyRecord then
      Journey.copyButton = ns.JourneyRecord.Attach(view, sync)
    end
    local note = T.Ink(view:CreateFontString(nil, "OVERLAY", T.font.small), "inkNote")
    note:SetPoint("BOTTOMLEFT", 10, 36)
    note:SetPoint("RIGHT", view, "RIGHT", -10, 0)
    note:SetJustifyH("LEFT")
    Journey.note = note
    if ns.HistoryArchive and ns.HistoryArchive.On() then
      local hover = CreateFrame("Frame", nil, view)
      hover:SetAllPoints(note)
      hover:EnableMouse(true)
      Journey.archiveNote = hover
    end

    local sf = CreateFrame("ScrollFrame", "LoreForeverJourneyScroll", view, "UIPanelScrollFrameTemplate")
    sf:SetPoint("TOPLEFT", 6, -LIST_TOP)
    sf:SetPoint("BOTTOMRIGHT", -28, LIST_BOTTOM)
    local content = CreateFrame("Frame", nil, sf)
    content:SetSize(pageSize() - 36, 100)
    sf:SetScrollChild(content)
    T.PaperScroll(sf)
    Journey.scroll, Journey.content, Journey.rows = sf, content, {}

    -- The journey map, right of the list (JourneyMap.lua). Whole journey switches it between zone and continent.
    if ns.JourneyMap then
      Journey.map = ns.JourneyMap.Create(view, mapOptions(false))
      Journey.map:SetPoint("TOPRIGHT", -10, -LIST_TOP)
      Journey.card = Journey.CreateCard(view, Journey.map)
    end

    local empty = T.Ink(view:CreateFontString(nil, "OVERLAY", T.font.small), "inkNote")
    empty:SetPoint("TOPLEFT", 10, -(LIST_TOP + 6))
    empty:SetPoint("RIGHT", view, "RIGHT", -10, 0)
    empty:SetJustifyH("LEFT")
    Journey.empty = empty
  end

  function Journey.Show()
    local UI = ns.UI
    if not (Journey.page and UI.frame) then return end
    if not UI.frame:IsShown() then UI.frame:Show() end
    if UI.historyFrame then UI.historyFrame:Hide() end
    Journey.page:Show()
    Journey.Refresh()
    UI.SeenPage("journey")   -- its "New" after an update (WhatsNew.lua) has done its job
    ns.Log.Use("journey")
  end

  function Journey.Hide()
    if Journey.page then Journey.page:Hide() end
  end

  function Journey.IsShown()
    return Journey.page and Journey.page:IsShown() and true or false
  end

  -- A chapter page over the timeline (Road.lua): everything else on the journey page (its header, list, map, card and
  -- footer) steps aside, so none of its buttons sit under the chapter. What was showing comes back when the timeline
  -- does (Refresh), which then settles each part as it always did.
  function Journey.HideTimeline()
    if Journey.timelineHidden or not Journey.page then return end
    local parts = { Journey.head, Journey.head and Journey.head.rule, Journey.closeButton, Journey.search,
      Journey.mapButton, Journey.whoLine, Journey.numbersHit, Journey.recapBanner, Journey.syncButton, Journey.copyButton,
      Journey.note, Journey.archiveNote, Journey.scroll, Journey.map, Journey.card, Journey.empty }
    for _, chip in ipairs(Journey.chips or {}) do parts[#parts + 1] = chip end
    local hidden = {}
    for _, o in pairs(parts) do
      if o.IsShown and o:IsShown() then
        hidden[#hidden + 1] = o
        o:Hide()
      end
    end
    Journey.timelineHidden = hidden
    Journey.HideBigMap()
  end

  function Journey.ShowTimeline()
    local hidden = Journey.timelineHidden
    Journey.timelineHidden = nil
    for _, o in ipairs(hidden or {}) do o:Show() end
  end

  function Journey.Toggle()
    if Journey.IsShown() then return Journey.Hide() end
    Journey.Show()
  end

  function Journey.SetFilter(f)
    if LoreForeverDB and LoreForeverDB.settings then LoreForeverDB.settings.journeyFilter = f end
    if Journey.scroll and Journey.scroll.SetVerticalScroll then Journey.scroll:SetVerticalScroll(0) end
    Journey.Refresh()
  end

  -- The row the maps show wears the gold mark.
  local function markRows()
    for _, r in ipairs(Journey.rows or {}) do
      if r.mark then T.ShowMark(r.mark, r:IsShown() and r.moment ~= nil and r.moment == Journey.focus) end
    end
  end

  -- Show moment m (one of Journey.mapMoments) on the maps (beside the list, and the large one when it's open): its
  -- zone, or its continent with Whole journey.
  -- The spots this character pinned with Willo (LOR-672), as Willo last wrote them (LoreForeverJourneyData, read at
  -- login or /reload): { {spot, title, sub, foot}, ... } for the journey map, the ones with a map spot. A pin's place
  -- is its zone's name and x, y out of 100 on that zone's map (the notebook's line: Fargodeep Mine, Elwynn Forest
  -- (south, 41, 65)), so its map is found by the zone's name. Since LOR-1292 Willo also hands them over during play
  -- (PinsLive), and a pin cleared here (PinArrive's Clear pin) stays off the maps until Willo has taken it out too.
  -- Each also carries key (the pin's own: Journey.PinKey), place (its subzone, when the line names one) and note.
  local clearedChanges = 0
  local pinsOf, pinsList, pinsCleared
  function Journey.Pins()
    local data = Journey.Data()
    local root = _G.LoreForeverJourneyData
    local pins = type(data) == "table" and type(data.pins) == "table" and data.pins or nil
    local acct = type(root) == "table" and type(root.accountPins) == "table" and root.accountPins or nil
    local Map = ns.JourneyMap
    local curRev = Map and Map.IndexVersion and Map.IndexVersion() or 0
    local hasRaw = (type(pins) == "table" and #pins > 0) or (type(acct) == "table" and #acct > 0)
    if pinsOf and pinsOf.pins == pins and pinsOf.acct == acct and pinsOf.rev == curRev
        and not (curRev == 0 and hasRaw) and pinsList and clearedChanges == pinsCleared then
      return pinsList
    end
    local cleared = Journey.PinsCleared()
    pinsOf, pinsList, pinsCleared = { pins = pins, acct = acct, rev = curRev }, {}, cleared.n
    local seen = {}
    for _, list in ipairs({ pins or false, acct or false }) do
      if type(list) == "table" then
        for _, p in ipairs(list) do
          local x, y = tonumber(type(p) == "table" and p.x), tonumber(type(p) == "table" and p.y)
          local m = x and y and Map and type(p.z) == "string" and Map.ZoneNamed(p.z)
          local spot = m and x >= 0 and x <= 100 and y >= 0 and y <= 100 and not (x < 0.05 and y < 0.05) and Map.Place(m, x / 100, y / 100) or nil
          local key = spot and Journey.PinKey(p)
          if spot and type(p.n) == "string" and p.n ~= "" and not cleared.keys[key] and not seen[key] then
            seen[key] = true
            local place = (type(p.s) == "string" and p.s ~= "" and p.s ~= p.z) and (p.s .. ", " .. p.z) or p.z
            local pinned = string.format(L["Pinned with %s"], ns.COMPANION_NAME or "Willo")
            local when = type(p.d) == "string" and p.d ~= "" and (pinned .. ", " .. p.d) or pinned
            local note = type(p.note) == "string" and p.note ~= "" and p.note or nil
            pinsList[#pinsList + 1] = { spot = spot, title = p.n, sub = note, foot = place .. " · " .. when, key = key,
              place = type(p.s) == "string" and p.s ~= "" and p.s or nil, note = note, line = p,
              account = (list == acct) }
          end
        end
      end
    end
    return pinsList
  end

  -- A pin's own key: its name, zone, spot and day, as Willo wrote them ("Goldshire|Elwynn Forest|42|65|November 7").
  function Journey.PinKey(p)
    if type(p) ~= "table" then return "" end
    return table.concat({ tostring(p.n or ""), tostring(p.z or ""), tostring(p.x or ""), tostring(p.y or ""),
      tostring(p.d or "") }, "|")
  end

  -- The pins this character cleared in the game (Clear pin, PinArrive) that Willo may not have taken out yet:
  -- LoreForeverDB.willoPinsCleared[char] = { [key] = {n, z, s, x, y, d, t} }, which Willo reads after each save and
  -- takes out of their notebook. {keys = {[key] = true}, n = how many changes so far}.
  function Journey.PinsCleared()
    local all = type(LoreForeverDB) == "table" and type(LoreForeverDB.willoPinsCleared) == "table"
      and LoreForeverDB.willoPinsCleared or nil
    local mine = all and type(all[(Journey.CharKey())]) == "table" and all[(Journey.CharKey())] or {}
    local keys = {}
    for k in pairs(mine) do keys[k] = true end
    return { keys = keys, n = clearedChanges }
  end

  -- Clear pin: off the maps now, and kept for Willo, who takes it out of their notebook after their next save.
  function Journey.ClearPin(pin)
    local p = type(pin) == "table" and pin.line
    if type(p) ~= "table" or type(LoreForeverDB) ~= "table" then return false end
    LoreForeverDB.willoPinsCleared = type(LoreForeverDB.willoPinsCleared) == "table" and LoreForeverDB.willoPinsCleared or {}
    local who = Journey.CharKey()
    local mine = LoreForeverDB.willoPinsCleared[who] or {}
    LoreForeverDB.willoPinsCleared[who] = mine
    mine[Journey.PinKey(p)] = { n = p.n, z = p.z, s = p.s, x = p.x, y = p.y, d = p.d, t = time() }
    clearedChanges = clearedChanges + 1
    return true
  end

  -- Put it back (PinArrive's card, right after a clear): no longer kept for Willo to take out, so it's on the maps again
  -- and stays in their notebook. Before the next save she hasn't seen the clear, so nothing else undoes.
  function Journey.UnclearPin(pin)
    local p = type(pin) == "table" and pin.line
    local all = type(LoreForeverDB) == "table" and type(LoreForeverDB.willoPinsCleared) == "table"
      and LoreForeverDB.willoPinsCleared or nil
    local who = Journey.CharKey()
    local mine = all and all[who]
    if type(p) ~= "table" or type(mine) ~= "table" or mine[Journey.PinKey(p)] == nil then return false end
    mine[Journey.PinKey(p)] = nil
    if next(mine) == nil then all[who] = nil end
    clearedChanges = clearedChanges + 1
    return true
  end

  -- Willo's newest pins (Data.lua at login, or a live hand-over) no longer have a pin cleared here before they were
  -- written: she has taken it out, so it's no longer kept. `at`: when she wrote them.
  function Journey.PrunePinsCleared(at)
    local all = type(LoreForeverDB) == "table" and type(LoreForeverDB.willoPinsCleared) == "table"
      and LoreForeverDB.willoPinsCleared or nil
    local who = Journey.CharKey()
    local mine = all and all[who]
    if type(mine) ~= "table" or not tonumber(at) then return end
    local root = _G.LoreForeverJourneyData
    local data = Journey.Data()
    local have = {}
    for _, p in ipairs(type(data) == "table" and type(data.pins) == "table" and data.pins or {}) do
      have[Journey.PinKey(p)] = true
    end
    for _, p in ipairs(type(root) == "table" and type(root.accountPins) == "table" and root.accountPins or {}) do
      have[Journey.PinKey(p)] = true
    end
    for k, c in pairs(mine) do
      if not have[k] and (tonumber(type(c) == "table" and c.t) or 0) < tonumber(at) then mine[k] = nil end
    end
    if next(mine) == nil then all[who] = nil end
    clearedChanges = clearedChanges + 1
  end

  function Journey.FocusMap(m, animate)
    if not m then return end
    local small = Journey.map and Journey.map:IsShown()
    local big = Journey.bigWin and Journey.bigWin:IsShown()
    if not (small or big) then return end
    Journey.focus = m
    local list, at = Journey.mapMoments or {}, nil
    for i, x in ipairs(list) do if x == m then at = i end end
    local pins = Journey.Pins()
    for _, f in ipairs({ small and Journey.map or false, big and Journey.bigWin.map or false }) do
      if f then
        ns.JourneyMap.Focus(f, list, m, Journey.mapWhole, animate)
        ns.JourneyMap.SetPins(f, pins)
        ns.JourneyMap.SetSteps(f, at and at > 1, at and at < #list)
      end
    end
    markRows()
    Journey.UpdateCard()
  end

  -- Scroll the list so moment m's row is in view.
  function Journey.ShowRow(m)
    local sf = Journey.scroll
    if not (m and sf and sf.SetVerticalScroll) then return end
    for _, r in ipairs(Journey.rows) do
      if r:IsShown() and r.moment == m and r.top then
        local cur, h = tonumber((sf:GetVerticalScroll())) or 0, tonumber((sf:GetHeight())) or 0
        local range = tonumber((sf:GetVerticalScrollRange())) or 0
        if r.top < cur then
          sf:SetVerticalScroll(math.max(0, r.top - 4))
        elseif h > 0 and r.top + ROW_H > cur + h then
          sf:SetVerticalScroll(math.min(range, r.top + ROW_H - h + 4))
        end
        return
      end
    end
  end

  -- The arrows under the map: the moment before or after the one shown, in time order; the list follows.
  function Journey.StepMap(dir)
    local list, at = Journey.mapMoments or {}, nil
    for i, x in ipairs(list) do if x == Journey.focus then at = i end end
    local m = at and list[at + dir]
    if not m then return end
    Journey.FocusMap(m, true)
    Journey.ShowRow(m)
  end

  -- The quest a moment or row is about (a quest taken, done or abandoned, or one on Completed), or nil.
  function Journey.QuestOf(m)
    if type(m) ~= "table" then return nil end
    local e = m.ev or (type(m.moment) == "table" and m.moment.ev)   -- a moment, or a row showing one
    if type(e) == "table" and (e.k == "qa" or e.k == "qt" or e.k == "qx") and tonumber(e.id) then return tonumber(e.id) end
    return tonumber(m.quest)
  end

  -- What a click on a moment (a row, a marker on the map) does: a screenshot opens large, in its own window over the
  -- Road (Journey.ShowPicture); anything else opens what it's about (Journey.OpenEntry). Shift-click queues its
  -- narration instead, or says why it can't (never opens it).
  function Journey.OpenMoment(m, shift)
    if not m then return end
    local moment = type(m.moment) == "table" and m.moment or m   -- (a row holds its moment)
    if not shift and Journey.Picture(moment.ev) and Journey.ShowPicture(moment) then return end
    return Journey.OpenEntry(m, shift)
  end

  -- The Chronicle page of a moment's own entry, else of the place it happened, with Found lit (and Back returning to the
  -- Road). Shift-click queues its narration instead, or says why it can't: a quest's is its quest giver's words
  -- (UI.QueueQuest), not the place's story.
  function Journey.OpenEntry(m, shift)
    if not m then return end
    local UI, key = ns.UI, m.key or m.place
    if shift then
      local qid = Journey.QuestOf(m)
      if qid then return UI.QueueQuest(qid, m.title) end
      if key then UI.QueueLink(key) end
      return
    end
    if not key then return end
    Journey.HideBigMap()
    UI.OpenChronicle(key, "road")
  end

  -- The map trail's points, every session's, oldest first: { m, x, y, t }.
  local trailCache, trailChar, trailCount, trailLastT
  function Journey.TrailPoints(c)
    c = c or char
    local count, lastT = 0, 0
    for _, pts in pairs(type(c) == "table" and type(c.trail) == "table" and c.trail or {}) do
      if type(pts) == "table" then
        count = count + #pts
        local tail = pts[#pts]
        if type(tail) == "table" and tonumber(tail.t) and tail.t > lastT then lastT = tail.t end
      end
    end
    if trailCache and trailChar == c and trailCount == count and trailLastT == lastT then return trailCache end
    local out = {}
    for _, pts in pairs(type(c) == "table" and type(c.trail) == "table" and c.trail or {}) do
      for _, p in ipairs(type(pts) == "table" and pts or {}) do
        if type(p) == "table" and tonumber(p.m) and tonumber(p.x) and tonumber(p.y) and tonumber(p.t) then
          out[#out + 1] = p
        end
      end
    end
    table.sort(out, function(a, b) return a.t < b.t end)
    trailCache, trailChar, trailCount, trailLastT = out, c, count, lastT
    return out
  end

  -- Where you were in one zone, for the Road's chapter page (Road.lua): { zone = the zone's name as the game spells it,
  -- t0, t1 = when you first and last had a moment there, spots = { [place key] = Map.Place(...) } }. A place's spot is
  -- where its first moment was recorded (a moment in it with a spot on the zone's map); places with none aren't in it.
  local CHAPTER_PLACES = { zone = true, city = true, dungeon = true, subzone = true }
  local cmapCache, cmapChar, cmapEventsN, cmapRev, cmapCRev, cmapDb, cmapMap, cmapLocale
  function Journey.ChapterMap(ck)
    local eng, Map = ns.UI and ns.UI.engine, ns.JourneyMap
    if not (char and type(char.events) == "table" and eng and ck) then return { spots = {} } end
    local n, rev, db, loc = #char.events, Journey.eventRev or 0, ns.DB, ns.readingLocale or ""
    local cRev = ns.Collection and ns.Collection.Revision and ns.Collection.Revision() or 0
    if cmapChar ~= char or cmapEventsN ~= n or cmapRev ~= rev or cmapCRev ~= cRev or cmapDb ~= db or cmapMap ~= Map or cmapLocale ~= loc then
      cmapCache, cmapChar, cmapEventsN, cmapRev, cmapCRev, cmapDb, cmapMap, cmapLocale = {}, char, n, rev, cRev, db, Map, loc
    end
    if cmapCache[ck] then return cmapCache[ck] end
    local out = { spots = {} }
    local entriesTbl, mine = db and db.entries or {}, {}
    for _, e in ipairs(char.events) do
      local z = type(e) == "table" and type(e.z) == "string" and e.k ~= "logout" and e.k ~= "sync" and e.z
      if z then
        if mine[z] == nil then mine[z] = (try(eng.ZoneKey, eng, z) == ck) end
        if mine[z] then
          local t = tonumber(e.t)
          if t then out.t0, out.t1 = math.min(out.t0 or t, t), math.max(out.t1 or t, t) end
          out.zone = out.zone or z
          local key = Map and e.s and e.s ~= z and placeNamed(e.s, z)
          local entry = key and entriesTbl[key]
          if entry and CHAPTER_PLACES[entry.t] and entry.z == ck and not out.spots[key] then
            local m, x, y = Journey.Spot(e)
            local sp = m and Map.Place(m, x, y)
            if sp and sp.zone and sp.zx then out.spots[key] = sp end
          end
        end
      end
    end
    local subSpots = ns.SubzoneSpots
    if type(subSpots) == "table" and Map then
      local have = (ns.Collection and ns.Collection.Store and (ns.Collection.Store() or {}).found) or {}
      for key, sp in pairs(subSpots) do
        local entry = entriesTbl[key]
        if entry and CHAPTER_PLACES[entry.t] and entry.z == ck and not out.spots[key]
            and (sp.indoor or have[key]) and sp.m and sp.x and sp.y then
          local placed = Map.Place(sp.m, sp.x / 100, sp.y / 100)
          if placed and placed.zone and placed.zx then out.spots[key] = placed end
        end
      end
    end
    cmapCache[ck] = out
    return out
  end

  -- The other end of a quest moment: where you took a quest you finished or gave up (or finished one you took), as
  -- { ev, label, where, t, spot = Map.Place(...) or nil, color }, or nil. Kept on the moment once looked up.
  function Journey.Related(m)
    local e = type(m) == "table" and m.ev
    if not (char and type(e) == "table" and e.id and (e.k == "qa" or e.k == "qt" or e.k == "qx")) then return nil end
    if m.related ~= nil then return m.related or nil end
    local t, found = tonumber(e.t) or 0, nil
    for _, x in ipairs(char.events) do
      if type(x) == "table" and x ~= e and x.id == e.id then
        local xt = tonumber(x.t) or 0
        if e.k == "qa" then
          if (x.k == "qt" or x.k == "qx") and xt >= t and not found then found = x end
        elseif x.k == "qa" and xt <= t then
          found = x
        end
      end
    end
    if not found then
      m.related = false
      return nil
    end
    local mid, x, y, howSpot = Journey.Spot(found)
    local sp = mid and ns.JourneyMap and ns.JourneyMap.Place(mid, x, y) or nil
    if howSpot == "dungeon" and mid and not (sp and sp.zone and sp.zx) then
      sp = sp or {}
      sp.zone, sp.zx, sp.zy = mid, x, y
    end
    m.related = { ev = found, where = found.s or found.z, t = tonumber(found.t), color = COLOR.quest,
      label = (found.k == "qa" and L["Quest accepted"]) or (found.k == "qt" and L["Quest done"]) or L["Quest abandoned"],
      spot = sp }
    return m.related
  end

  -- Tooltips ------------------------------------------------------------------------------------------------------------

  -- A moment's lines: (its title and what happened), when, the other end of a quest, how many of a foe you've defeated,
  -- a picture's caption.
  local function momentLines(m, title)
    local e = type(m.ev) == "table" and m.ev or {}
    if title then
      local c = m.color or COLOR.other
      GameTooltip:AddLine(esc(m.title), c[1], c[2], c[3])
      if m.sub and m.sub ~= "" then T.Tip(esc(m.sub), "tipText") end
    end
    local t, lv = tonumber(e.t), tonumber(e.lv)
    if t then T.Tip(joined(ns.Lang.Date(t, "time"), lv and string.format(L["level %d"], lv)), "tipDim") end
    local rel = Journey.Related(m)
    if rel then T.Tip(esc(joined(rel.label, rel.where, rel.t and ns.Lang.Date(rel.t, "time"))), "tipDim") end
    local n = (e.k == "kill" or e.k == "boss") and e.n and char and type(char.kills) == "table" and tonumber(char.kills[e.n])
    if n and n > 1 then T.Tip(string.format(L["%d defeated"], n), "tipDim") end
    local pic = Journey.Picture(e)
    if pic and pic.cap then T.Tip(esc(pic.cap), "tipText", true) end
  end

  -- What a click opens, by name, and how. qid: the quest it's about (Journey.QuestOf), which Shift-click queues.
  -- `place`: the key is only where it happened (a first kill has no page of its own), so the line says where it goes
  -- (Mike, 11/4: "That's not obvious to me why").
  local function linkLines(key, qid, moment, place)
    -- A screenshot's click shows the screenshot (Journey.OpenMoment).
    if moment and Journey.Picture(moment.ev) then
      T.Tip(L["Click to see it larger."], "tipDim", true)
      return
    end
    local entry = key and ns.DB and ns.DB.entries[key]
    local queue = (entry or qid) and (qid and ns.UI.CanQueueQuest(qid) or (not qid and ns.UI.CanQueue(key)))
    if place and entry then
      T.Tip(string.format(queue and L["Click to read about %s. Shift-click adds it to your playlist."]
        or L["Click to read about %s."], esc(entry.n)), "tipDim", true)
      return
    end
    if entry then GameTooltip:AddLine(T.code.link .. esc(entry.n) .. "|r") end
    if not (entry or qid) then return end
    local how = queue and L["Click to open. Shift-click adds it to your playlist."]
      or (key and key:find("^npc:") and L["Click to open their story"]) or L["Click to open its story"]
    T.Tip(how, "tipDim", true)
  end

  -- A map marker's tooltip: one moment, or the moments it stands for (newest first).
  function Journey.MomentTip(list, owner, canZoom)
    if not (list and list[1]) then return end
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    if #list == 1 then
      momentLines(list[1], true)
      linkLines(list[1].key or list[1].place, Journey.QuestOf(list[1]), list[1], not list[1].key)
    else
      T.Tip(string.format(L["%d moments here"], #list), "gold")
      for i = 1, math.min(6, #list) do
        local m, c = list[i], list[i].color or COLOR.other
        local sub = m.sub and m.sub ~= "" and ("  " .. GREY .. esc(m.sub) .. "|r") or ""
        GameTooltip:AddLine(esc(m.title) .. sub, c[1], c[2], c[3])
      end
      if #list > 6 then T.Tip(string.format(L["%d more"], #list - 6), "tipDim") end
      if canZoom then T.Tip(L["Click to zoom in"], "tipDim")
      else linkLines(list[1].key or list[1].place, Journey.QuestOf(list[1]), list[1], not list[1].key) end
    end
    GameTooltip:Show()
  end

  local function rowTip(r)
    local key = r.key or r.place
    if not (r.moment or r.quest or (key and ns.DB.entries[key])) then return end
    GameTooltip:SetOwner(r, "ANCHOR_LEFT")
    if r.moment then momentLines(r.moment, true) else GameTooltip:AddLine(esc(r.title or "")) end
    linkLines(key, Journey.QuestOf(r), r.moment, not r.key)
    GameTooltip:Show()
  end

  -- The card under the map ----------------------------------------------------------------------------------------------
  -- The moment the map shows, in words: what happened, where and when, the other end of a quest, and a button with the
  -- name of what it opens. Shown when there's room under the map. A picture moment (Pictures, below) has its picture at
  -- the right, which a click opens larger.

  local CARD_H = 96

  function Journey.CreateCard(view, map)
    local c = CreateFrame("Frame", nil, view)
    c:SetPoint("TOPLEFT", map, "BOTTOMLEFT", 0, -10)
    c:SetPoint("TOPRIGHT", map, "BOTTOMRIGHT", 0, -10)
    c:SetHeight(CARD_H)
    c.lines = {}
    local function text(font, y, muted)
      local fs = c:CreateFontString(nil, "OVERLAY", font)
      fs.y = y
      fs:SetJustifyH("LEFT")
      if fs.SetWordWrap then fs:SetWordWrap(false) end
      c.lines[#c.lines + 1] = fs
      return T.Ink(fs, muted and "inkNote" or "ink")
    end
    c.title = text(T.font.body, 0)
    c.sub = text(T.font.small, -17, true)
    c.when = text(T.font.small, -31, true)
    c.rel = text(T.font.small, -45, true)
    -- The lines run to the card's right edge, less `right` (the picture's room when there is one).
    function c.Fit(right)
      if c.right == right then return end
      c.right = right
      for _, fs in ipairs(c.lines) do
        fs:ClearAllPoints()
        fs:SetPoint("TOPLEFT", 2, fs.y)
        fs:SetPoint("RIGHT", -right, 0)
      end
    end
    c.Fit(2)
    -- A picture moment's picture: its tooltip has the moment and the companion's caption, a click opens it larger.
    local thumb = CreateFrame("Button", nil, c)
    thumb:SetPoint("TOPRIGHT", 0, -2)
    thumb.tex = thumb:CreateTexture(nil, "ARTWORK")
    thumb.tex:SetPoint("TOPLEFT", 1, -1)
    thumb.tex:SetPoint("BOTTOMRIGHT", -1, 1)
    T.Outline(thumb, "rim")
    T.Area(thumb, "hover", "HIGHLIGHT"):SetAllPoints()
    thumb:SetScript("OnClick", function(self) Journey.ShowPicture(self.moment) end)
    thumb:SetScript("OnEnter", function(self)
      if not self.moment then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      momentLines(self.moment, true)
      T.Tip(L["Click to see it larger."], "tipDim", true)
      GameTooltip:Show()
    end)
    thumb:SetScript("OnLeave", function() GameTooltip:Hide() end)
    thumb:Hide()
    c.thumb = thumb
    local link = ns.UI.TextButton(c, 100, 22, T.font.body, T.color.chipFill, true)
    link.text:ClearAllPoints()
    link.text:SetPoint("LEFT", 8, 0)
    link.text:SetPoint("RIGHT", -20, 0)
    if link.text.SetWordWrap then link.text:SetWordWrap(false) end
    local arrow = T.OpenMark(link, "inkAccent")
    arrow:SetPoint("RIGHT", -7, 1)
    link:SetScript("OnClick", function(self) Journey.OpenEntry(self.moment, IsShiftKeyDown and IsShiftKeyDown()) end)
    link:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      linkLines(self.key, Journey.QuestOf(self.moment), nil, not self.moment.key)
      GameTooltip:Show()
    end)
    link:SetScript("OnLeave", function() GameTooltip:Hide() end)
    c.link = link
    c:Hide()
    return c
  end

  function Journey.UpdateCard()
    local c = Journey.card
    if not (c and c:IsShown()) then return end
    local m = Journey.focus
    local e = m and type(m.ev) == "table" and m.ev or {}
    local col = m and INK_COLOR[m.kind] or INK_COLOR.other
    c.title:SetText(m and esc(m.title) or "")
    c.title:SetTextColor(col[1], col[2], col[3], 1)
    c.sub:SetText(m and esc(m.sub or "") or "")
    local t, lv = tonumber(e.t), tonumber(e.lv)
    c.when:SetText(t and esc(joined(ns.Lang.Date(t, "time"), lv and string.format(L["level %d"], lv))) or "")
    local rel = m and Journey.Related(m)
    c.rel:SetText(rel and esc(joined(rel.label, rel.where, rel.t and ns.Lang.Date(rel.t, "time"))) or "")
    local room = tonumber((c:GetWidth()))
    room = (room and room > 0) and room or nil
    -- A picture moment: its picture at the right, as large as fits (at most 160 wide and 0.45 of the card) in its own
    -- shape. One the game hasn't loaded has no empty border or click target; keep the moment and show reload guidance.
    local pic, picW = Journey.Picture(e), 0
    if pic then
      local s = math.min(math.min(160, (room or 300) * 0.45) / pic.w, (CARD_H - 8) / pic.h)
      local w, h = math.max(1, math.floor(pic.w * s)), math.max(1, math.floor(pic.h * s))
      if Journey.SetPicture(c.thumb.tex, pic) then
        c.thumb:SetSize(w + 2, h + 2)
        picW = w + 10
      else
        pic = nil
        c.sub:SetText(L["type /reload to save your journey now."])
      end
    end
    c.thumb.moment = pic and m or nil
    c.thumb:SetShown(pic ~= nil)
    c.Fit(2 + picW)
    local key = m and (m.key or m.place)
    local entry = key and ns.DB and ns.DB.entries[key]
    c.link:ClearAllPoints()
    c.link:SetPoint("TOPLEFT", rel and c.rel or c.when, "BOTTOMLEFT", -2, -6)
    c.link:SetShown(entry ~= nil)
    if entry then
      c.link.text:SetText(T.code.inkAccent .. string.format(L["Read about %s"], esc(entry.n)) .. "|r")
      local w = math.floor((T.TextWidth(c.link.text) or 80) + 30)
      c.link:SetWidth(math.max(60, room and math.min(w, room - picW) or w))
      c.link.moment, c.link.key = m, key
    end
  end

  -- The large map ----------------------------------------------------------------------------------------------------------
  -- A window over the panel (most of the screen) with the same map, its filters and Whole journey. Esc closes it and
  -- only it: while it's open the panel leaves UISpecialFrames.

  local function panelEscapes(on)
    local list = _G.UISpecialFrames
    if type(list) ~= "table" then return end
    for i = #list, 1, -1 do
      if list[i] == "LoreForeverFrame" then table.remove(list, i) end
    end
    if on then table.insert(list, "LoreForeverFrame") end
  end

  function Journey.CreateBigMap()
    if Journey.bigWin then return Journey.bigWin end
    local win = T.Window("LoreForeverJourneyMapWindow", UIParent, L["Your journey"])
    win:SetFrameStrata("DIALOG")
    if win.SetToplevel then win:SetToplevel(true) end
    win:EnableMouse(true)
    win:Hide()
    win.chips = chipRow(win, 16, -34, MAP_FILTERS)
    win.map = ns.JourneyMap.Create(win, mapOptions(true))
    win.map:SetPoint("TOPLEFT", 14, -62)
    win.map:Show()
    win.closeButton:SetScript("OnClick", function() win:Hide() end)
    win:SetScript("OnShow", function() panelEscapes(false) end)
    -- The panel goes back a frame later: Escape's CloseSpecialWindows is still walking UISpecialFrames when this
    -- runs, and would reach the panel added to its end and close it too. Not while the picture viewer is open.
    win:SetScript("OnHide", function()
      GameTooltip:Hide()
      C_Timer.After(0, function() if not (win:IsShown() or Journey.PictureShown()) then panelEscapes(true) end end)
    end)
    if type(_G.UISpecialFrames) == "table" then table.insert(UISpecialFrames, "LoreForeverJourneyMapWindow") end
    T.Movable(win, "bigMap")   -- (by its title strip: the map takes the drags inside it)
    Journey.bigWin = win
    return win
  end

  -- Open the large map on the moment the page's map shows.
  function Journey.ShowBigMap()
    if not (Journey.focus and Journey.mapMoments and #Journey.mapMoments > 0) then return end
    local win = Journey.CreateBigMap()
    local sw, sh = tonumber((UIParent:GetWidth())) or 1024, tonumber((UIParent:GetHeight())) or 768
    local w = math.floor(math.max(400, math.min(sw - 80, (sh - 60 - 76) / ASPECT)))
    ns.JourneyMap.SetWidth(win.map, w)
    win:SetSize(w + 28, math.floor(w * ASPECT) + 76)
    T.PlaceMovable(win)
    local filter = Journey.Filter()
    for _, b in ipairs(win.chips) do T.SetTabSelected(b, b.filter == filter) end
    win:Show()
    ns.JourneyMap.Forget(win.map)
    Journey.FocusMap(Journey.focus, false)
  end

  function Journey.HideBigMap()
    if Journey.bigWin and Journey.bigWin:IsShown() then Journey.bigWin:Hide() end
  end

  function Journey.BigMapShown() return Journey.bigWin ~= nil and Journey.bigWin:IsShown() and true or false end

  -- Pictures ------------------------------------------------------------------------------------------------------------
  -- The picture book: the companion makes game textures of your newest pictures (the picture key's, and screenshots it
  -- matched to a shot moment), in LoreForever_Willo\Pictures, and lists them per character in LoreForeverJourneyData:
  -- pictures = { { t, file, w, h, cap }, ... }. t is the shot moment's t (a picture is looked up by it, exactly); file is
  -- "<id>.tga"; w and h are the picture's size at the top left of a 512x256 canvas (black around it); scale is how many
  -- of the texture's real pixels each of those is (2: a 1024x512 texture; a Willo before it and older pictures say 1 or
  -- nothing); cap is the companion's caption, when it wrote one. A shot moment with a picture is a "Picture in ...", with the picture on
  -- the card under the map; a click opens it in the picture viewer, a window over the panel with where, when and at
  -- what level, and the caption under it. Esc closes the viewer and only it (like the large map). A picture the game
  -- won't load changes nothing: the moment stays as it was.

  do
    -- Willo's add-on folder: LoreForeverJourneyData.folder (LoreForever_Willo); a companion before 0.20 doesn't say,
    -- and writes LoreForever_Journey, its old name.
    local function dir()
      local data = _G.LoreForeverJourneyData
      local folder = type(data) == "table" and type(data.folder) == "string"
        and data.folder:match("^LoreForever_[%w_]+$") or "LoreForever_Journey"
      return "Interface\\AddOns\\" .. folder .. "\\Pictures\\"
    end
    local CANVAS_W, CANVAS_H = 512, 256
    local byT, from, fromN = {}, nil, 0   -- the pictures by t, and the list (and its length) they were read from

    -- The companion's picture of shot moment e: { t, file, w, h, cap }, or nil.
    function Journey.Picture(e)
      local t = type(e) == "table" and e.k == "shot" and tonumber(e.t)
      local mine = t and Journey.Data()
      local list = mine and type(mine.pictures) == "table" and mine.pictures
      if not list then return nil end
      if list ~= from or #list ~= fromN then
        byT, from, fromN = {}, list, #list
        for _, p in ipairs(list) do
          local pt, w, h
          if type(p) == "table" then pt, w, h = tonumber(p.t), tonumber(p.w), tonumber(p.h) end
          -- A plain file name (no folders) and a size on the canvas.
          if pt and w and h and w >= 1 and h >= 1 and type(p.file) == "string" and p.file:match("^[%w_%-%.]+$") then
            byT[pt] = { t = pt, file = p.file, w = math.min(w, CANVAS_W), h = math.min(h, CANVAS_H),
              scale = tonumber(p.scale) == 2 and 2 or 1, cap = usable(p.cap) and p.cap or nil }
          end
        end
      end
      return byT[t]
    end

    -- SetTexture can accept a missing or newly written file and return true while GetTexture is nil (observed in the
    -- actual client). Only show a loaded texture; native IDs may be negative, so don't require a positive file ID.
    function Journey.SetPicture(tex, p)
      local ok, set = pcall(tex.SetTexture, tex, dir() .. p.file)
      if not ok or set == false then return false end
      local loaded, texture = pcall(tex.GetTexture, tex)
      if not loaded or not ns.Context.Usable(texture) or not texture then return false end
      pcall(tex.SetTexCoord, tex, 0, p.w / CANVAS_W, 0, p.h / CANVAS_H)
      return true
    end

    local function viewer()
      if Journey.viewer then return Journey.viewer end
      local win = T.Window("LoreForeverPictureViewer", UIParent, L["Picture"])
      win:SetFrameStrata("DIALOG")
      if win.SetToplevel then win:SetToplevel(true) end
      win:EnableMouse(true)
      win:Hide()
      win.pic = win:CreateTexture(nil, "ARTWORK")
      win.pic:SetPoint("TOPLEFT", 16, -34)
      local function text(font, anchor, gap, muted)
        local fs = win:CreateFontString(nil, "OVERLAY", font)
        fs:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -gap)
        fs:SetJustifyH("LEFT")
        return muted and T.Muted(fs) or fs
      end
      win.where = text(T.font.control, win.pic, 10)
      win.when = text(T.font.small, win.where, 4, true)
      win.cap = text(T.font.body, win.when, 8)
      win.closeButton:SetScript("OnClick", function() win:Hide() end)
      win:SetScript("OnShow", function() panelEscapes(false) end)
      -- The panel takes Escape again a frame later (as after the large map), unless the large map is open.
      win:SetScript("OnHide", function()
        GameTooltip:Hide()
        C_Timer.After(0, function() if not (win:IsShown() or Journey.BigMapShown()) then panelEscapes(true) end end)
      end)
      if type(_G.UISpecialFrames) == "table" then table.insert(UISpecialFrames, "LoreForeverPictureViewer") end
      T.Movable(win, "picture")
      Journey.viewer = win
      return win
    end

    -- Open the picture of moment m (a moment, or a shot event) in the viewer, as large as the screen allows but never
    -- larger than its real pixels: one of the texture's to one of the screen's, or it looks low res (Mike, 11/4). Nothing
    -- happens without a picture, or when the game won't load it.
    function Journey.ShowPicture(m)
      local e = type(m) == "table" and (type(m.ev) == "table" and m.ev or m) or nil
      local p = Journey.Picture(e)
      if not p then return false end
      local win = viewer()
      if not Journey.SetPicture(win.pic, p) then win:Hide(); return false end
      local sw, sh = tonumber((UIParent:GetWidth())) or 1024, tonumber((UIParent:GetHeight())) or 768
      local _, screenH
      if GetPhysicalScreenSize then _, screenH = GetPhysicalScreenSize() end
      local real = p.scale * sh / (tonumber(screenH) or sh)   -- (the screen's pixels are smaller than the UI's units)
      local s = math.max(0.25, math.min(real, (sw - 120) / p.w, (sh - 240) / p.h))
      local w, h = math.floor(p.w * s), math.floor(p.h * s)
      win.pic:SetSize(w, h)
      local t, lv = tonumber(e.t), tonumber(e.lv)
      win.where:SetText(esc(e.s and e.s ~= e.z and (e.s .. ", " .. (e.z or "")) or e.z or L["Picture"]))
      win.when:SetText(esc(joined(t and ns.Lang.Date(t, "full"), lv and string.format(L["level %d"], lv))))
      win.cap:SetText(p.cap and esc(p.cap) or "")
      win.cap:SetShown(p.cap ~= nil)
      local textH = 0
      for _, fs in ipairs({ win.where, win.when, p.cap and win.cap or nil }) do
        fs:SetWidth(w)
        local fh = tonumber((fs:GetStringHeight()))
        textH = textH + ((fh and fh > 0) and fh or 14)
      end
      win:SetSize(w + 32, h + 34 + 10 + 4 + (p.cap and 8 or 0) + textH + 16)
      T.PlaceMovable(win)
      win.picture = p
      win:Show()
      return true
    end

    function Journey.HidePicture()
      if Journey.viewer and Journey.viewer:IsShown() then Journey.viewer:Hide() end
    end

    function Journey.PictureShown() return Journey.viewer ~= nil and Journey.viewer:IsShown() and true or false end
  end

  local function row(i)
    local r = Journey.rows[i]
    if r then return r end
    local UI = ns.UI
    r = UI.TextButton(Journey.content, 200, ROW_H - 2, T.font.body, T.color.inkRow, true)
    r.text:SetJustifyH("LEFT")
    if r.text.SetWordWrap then r.text:SetWordWrap(false) end
    r.sub = T.Ink(r:CreateFontString(nil, "OVERLAY", T.font.small), "inkNote")
    r.sub:SetJustifyH("LEFT")
    if r.sub.SetWordWrap then r.sub:SetWordWrap(false) end
    r.dot = r:CreateTexture(nil, "OVERLAY")
    r.dot:SetTexture(T.HasTexture(T.DISC) and T.DISC or "Interface\\Buttons\\WHITE8X8")
    r.dot:SetSize(7, 7)
    r.dot:SetPoint("TOPLEFT", 5, -7)
    -- The row the map shows: a gold wash and bar. A row that opens something ends in a small gold arrow.
    r.mark = T.TargetMark(r, true)
    r.link = T.OpenMark(r)
    r.link:SetPoint("RIGHT", -6, 1)
    -- Keep the screenshot beside its own moment even when the map/card is hidden on a narrow panel.
    local thumb = CreateFrame("Button", nil, r)
    thumb.tex = thumb:CreateTexture(nil, "ARTWORK")
    thumb.tex:SetPoint("TOPLEFT", 1, -1)
    thumb.tex:SetPoint("BOTTOMRIGHT", -1, 1)
    T.Outline(thumb, "rim")
    T.Area(thumb, "hover", "HIGHLIGHT"):SetAllPoints()
    thumb:SetScript("OnClick", function(self) Journey.ShowPicture(self.moment) end)
    thumb:SetScript("OnEnter", function(self)
      if not self.moment then return end
      Journey.FocusMap(self.moment, true)
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      momentLines(self.moment, true)
      T.Tip(L["Click to see it larger."], "tipDim", true)
      GameTooltip:Show()
    end)
    thumb:SetScript("OnLeave", function() GameTooltip:Hide() end)
    thumb:Hide()
    r.thumb = thumb
    r:SetScript("OnClick", function(self)
      local shift = IsShiftKeyDown and IsShiftKeyDown()
      if self.quest and not shift then   -- Completed: the quest's text again, then its lore (LOR-40)
        return Journey.OpenQuest(self.quest)
      end
      Journey.OpenMoment(self, shift)
    end)
    -- Hovering a moment shows it on the map, and what it is and opens in a tooltip.
    r:SetScript("OnEnter", function(self)
      if self.moment and self.moment ~= Journey.focus then Journey.FocusMap(self.moment, true) end
      rowTip(self)
    end)
    r:SetScript("OnLeave", function() GameTooltip:Hide() end)
    Journey.rows[i] = r
    return r
  end

  -- Lay a row out as a heading (gold, or grey when quiet) or a moment (a dot in its filter's colour when it has one).
  local function fill(r, it, width)
    local indent = it.kind and 16 or 6
    local opens = not it.head and (it.key or it.place or it.quest) and true or false
    local right = opens and -20 or -6
    local pic = not it.head and Journey.Picture(it.ev)
    r.thumb.moment = nil
    r.thumb:Hide()
    if pic and width >= 180 and Journey.SetPicture(r.thumb.tex, pic) then
      local scale = math.min(54 / pic.w, (ROW_H - 8) / pic.h)
      local pw, ph = math.max(1, math.floor(pic.w * scale)), math.max(1, math.floor(pic.h * scale))
      r.thumb:SetSize(pw + 2, ph + 2)
      r.thumb:ClearAllPoints()
      r.thumb:SetPoint("RIGHT", right, 0)
      r.thumb.moment = it.moment
      r.thumb:Show()
      right = right - pw - 9
    end
    r:SetWidth(width)
    r.text:ClearAllPoints()
    r.sub:ClearAllPoints()
    r.text:SetPoint("TOPLEFT", indent, it.head and -2 or -3)
    r.text:SetPoint("RIGHT", right, 0)
    r.sub:SetPoint("BOTTOMLEFT", indent, 3)
    r.sub:SetPoint("RIGHT", right, 0)
    r.link:SetShown(opens)
    T.ShowMark(r.mark, false)
    if it.head then
      r:SetHeight(HEAD_H - 2)
      r.text:SetText((it.quiet and T.code.inkFaded or T.code.inkAccent) .. esc(it.head) .. "|r")
      r.sub:SetText("")
      if r.bg then r.bg:Hide() end
      r.dot:Hide()
      r:EnableMouse(false)
      return HEAD_H
    end
    r:SetHeight(ROW_H - 2)
    r.text:SetText(esc(it.title))
    r.sub:SetText(esc(it.sub))
    if r.bg then r.bg:Show() end
    local c = it.kind and INK_COLOR[it.kind]
    if c then r.dot:SetVertexColor(c[1], c[2], c[3], 1) end
    r.dot:SetShown(c and true or false)
    r:EnableMouse((opens or it.moment) and true or false)
    return ROW_H
  end

  local function updateBanner(pw, nums)
    local b = Journey.recapBanner
    local show = (b and P2.shouldShowBanner and P2.shouldShowBanner(char)) and true or false
    if b then
      b:SetShown(show)
      if show then
        local lv = tonumber(char.level) or 0
        local willo = Journey.PictureBookOn()
        b.title:SetText(lv >= 60 and L["Level 60 Journey Recap"]
          or string.format(L["Your Journey So Far (Level %d)"], lv))
        b.cta:SetText(willo and L["View Web Recap"] or L["Copy & Open Recap"])
        local bw = T.TextWidth and T.TextWidth(b.cta:GetFontString())
        local ctaW = math.max(110, math.floor((bw or 110) + 22))
        b.cta:SetWidth(ctaW)
        local modeText = willo and L["Synced automatically by Willo"]
          or ((ns.Lang and ns.Lang.Keys and ns.Lang.Keys(L["1-step Ctrl+C · loreforeverwow.com/account"]))
            or L["1-step Ctrl+C · loreforeverwow.com/account"])
        local subW = b.sub.GetWidth and tonumber((b.sub:GetWidth()))
        local room = (pw and pw > 0) and math.max(80, pw - ctaW - 72) or (subW and subW > 0 and subW) or nil
        local dot = ns.Lang.Dotted(" · ")
        local picked = modeText
        for limit = 3, 1, -1 do
          local stats = P2.recapStatsText and P2.recapStatsText(char, limit, nums) or ""
          if stats ~= "" then
            local cand = stats .. dot .. modeText
            b.sub:SetText(cand)
            local tw = T.TextWidth and T.TextWidth(b.sub)
            if not (tw and room and room > 0 and tw > room) then
              picked = cand
              break
            end
          end
        end
        b.sub:SetText(picked)
      end
    end
    local shift = show and (BANNER_H + BANNER_GAP) or 0
    local chipsY = CHIPS_TOP - shift
    local listTop = LIST_TOP + shift
    for _, chip in ipairs(Journey.chips or {}) do
      if chip.chipX then
        chip:ClearAllPoints()
        chip:SetPoint("TOPLEFT", chip.chipX, chipsY)
      end
    end
    if Journey.map then
      Journey.map:ClearAllPoints()
      Journey.map:SetPoint("TOPRIGHT", -10, -listTop)
    end
    if Journey.empty then
      Journey.empty:ClearAllPoints()
      Journey.empty:SetPoint("TOPLEFT", 10, -(listTop + 6))
      if Journey.page then Journey.empty:SetPoint("RIGHT", Journey.page, "RIGHT", -10, 0) end
    end
    return listTop
  end

  function Journey.Refresh()
    if not Journey.content then return end
    -- A zone's chapter page (Road.lua) covers the timeline and its map: it refreshes itself, and they wait.
    if ns.Road and ns.Road.ChapterOpen() then return ns.Road.RefreshChapter() end
    Journey.ShowTimeline()
    local s = Journey.Stats()
    local function n(count, one, many) return string.format(count == 1 and one or many, count or 0) end
    local parts = { n(s.quests, L["%d quest done"], L["%d quests done"]), n(s.places, L["%d place"], L["%d places"]),
      n(s.people, L["%d person met"], L["%d people met"]), n(s.foes, L["%d foe"], L["%d foes"]) }
    if (s.bosses or 0) > 0 then parts[#parts + 1] = n(s.bosses, L["%d boss"], L["%d bosses"]) end
    Journey.statsLine:SetText(char and table.concat(parts, ns.Lang.Dotted("  ·  ")) or "")
    -- How far you walked too, in steps, when it fits on the line (the rest is in its tooltip).
    local nums = char and ns.JourneyRecord and ns.JourneyRecord.Numbers(char)
    if nums and nums.yards >= 1 then
      parts[#parts + 1] = Journey.StepsText(nums.yards)
      local line = Journey.statsLine
      line:SetText(table.concat(parts, ns.Lang.Dotted("  ·  ")))
      local width, room = T.TextWidth(line), line:GetWidth()
      if width and room and room > 0 and width > room then
        parts[#parts] = nil
        line:SetText(table.concat(parts, ns.Lang.Dotted("  ·  ")))
      end
    end
    local who = char and string.format(L["Level %d %s %s"], tonumber(char.level) or 0, char.raceName or "",
      char.className or "")
    Journey.whoLine:SetText(who and esc(joined(who, char.first and string.format(L["since %s"], ns.Lang.Date(char.first))))
      or "")

    -- The filter chips.
    local filter = Journey.Filter()
    for _, b in ipairs(Journey.chips) do ns.Theme.SetTabSelected(b, b.filter == filter) end
    for _, b in ipairs(Journey.bigWin and Journey.bigWin.chips or {}) do T.SetTabSelected(b, b.filter == filter) end

    local pw, ph = pageSize()
    local listTop = updateBanner(pw, nums)

    -- The map takes the right side when the page is wide enough (its height follows the art's shape).
    local mapW = 0
    if Journey.map and char and filter ~= "done" and pw >= MAP_FROM then
      mapW = math.min(420, math.max(200, math.floor(pw * 0.5)))
      local room = ph - listTop - LIST_BOTTOM
      if mapW * 668 / 1002 > room then mapW = math.floor(room * 1002 / 668) end
    end
    local w = pw - 36 - (mapW > 0 and mapW + 10 or 0)
    Journey.scroll:ClearAllPoints()
    Journey.scroll:SetPoint("TOPLEFT", 6, -listTop)
    Journey.scroll:SetPoint("BOTTOMRIGHT", -28 - (mapW > 0 and mapW + 10 or 0), LIST_BOTTOM)
    Journey.content:SetWidth(w)

    local search = Journey.search
    local searching = search and search:Active()
    -- The Road's chapter (Road.lua): only that zone's moments, under its name.
    local only, zoneKeys = Journey.zoneOnly, {}
    local function inZone(zone)
      if not zone then return false end
      if zoneKeys[zone] == nil then zoneKeys[zone] = ns.UI.engine and ns.UI.engine:ZoneKey(zone) or false end
      return zoneKeys[zone] == only or (ns.DungeonMap and ns.DungeonMap.MatchesZone and ns.DungeonMap.MatchesZone(only, zone))
    end
    if Journey.head then
      Journey.head:SetText(only and Journey.zoneTitle and (L["Your journey"] .. ns.Lang.Dotted(" · ") .. Journey.zoneTitle)
        or L["Your journey"])
    end
    local items = Journey.List(filter, (searching or only) and function(title, sub, zone)
      if only and not inZone(zone) then return false end
      return not searching or ns.UI.SearchMatch(search.words, title, sub, zone)
    end or nil)
    local moments, y = {}, 0
    for i, it in ipairs(items) do
      local r = row(i)
      if it.ev then
        it.moment = { kind = it.kind, color = COLOR[it.kind] or COLOR.other, title = it.title, sub = it.sub,
          zoneName = it.ev.z, ev = it.ev, key = it.key, place = it.place }
        local m, sx, sy, howSpot = Journey.Spot(it.ev)
        local sp = m and ns.JourneyMap and ns.JourneyMap.Place(m, sx, sy) or nil
        if howSpot == "dungeon" and m and not (sp and sp.zone and sp.zx) then
          sp = sp or {}
          sp.zone, sp.zx, sp.zy = m, sx, sy
        end
        it.moment.spot = sp
        table.insert(moments, 1, it.moment)   -- the list is newest first; the map wants time order
      end
      r.key, r.place, r.moment, r.title, r.top = it.key, it.place, it.moment, it.title, y
      r.quest = it.quest
      r:ClearAllPoints()
      r:SetPoint("TOPLEFT", 0, -y)
      y = y + fill(r, it, w)
      r:Show()
    end
    for j = #items + 1, #Journey.rows do Journey.rows[j]:Hide() end
    Journey.content:SetHeight(math.max(y, 10))

    -- The map stays on the moment it showed (the page refreshes as you play), else starts on the newest moment that has
    -- a spot (else the newest), without drawing the road.
    local was = Journey.focus and Journey.focus.ev
    Journey.mapMoments, Journey.focus = moments, nil
    local small = Journey.map and mapW > 0 and #moments > 0
    if Journey.mapButton then
      local showMap = (Journey.map and char and filter ~= "done" and mapW == 0 and #moments > 0) and true or false
      Journey.mapButton:SetShown(showMap)
      if search then search:SetWidth(showMap and 110 or 170) end   -- room for Map beside the title
    end
    if Journey.map then
      Journey.map:SetShown(small and true or false)
      if small then
        ns.JourneyMap.SetWidth(Journey.map, mapW)
        ns.JourneyMap.Forget(Journey.map)   -- draw the art again: you may have explored more
      end
    end
    if Journey.card then
      local below = ph - listTop - LIST_BOTTOM - math.floor(mapW * ASPECT) - 10
      Journey.card:SetShown((small and below >= CARD_H) and true or false)
    end
    -- The large map stays open with the new list (it closes when there's nothing to show: no moments).
    local big = Journey.bigWin and Journey.bigWin:IsShown()
    if big and #moments == 0 then
      Journey.HideBigMap()
      big = false
    elseif big then
      ns.JourneyMap.Forget(Journey.bigWin.map)
    end
    if small or big then
      local start
      for i = #moments, 1, -1 do
        if was and moments[i].ev == was then start = moments[i] break end
      end
      for i = #moments, 1, -1 do
        if start then break end
        if moments[i].spot then start = moments[i] end
      end
      start = start or moments[#moments]
      Journey.FocusMap(start, false)
    end
    markRows()
    Journey.UpdateCard()

    local on = Journey.On()
    Journey.empty:SetText(searching and ns.UI.NoMatchText(search) or on and L["Your journey starts here. Lore Forever keeps track of the places you discover, the people you meet, the foes you defeat and the quests you finish, and lists them here."]
      or L["Remember my journey is off. Turn it on in /lore options to keep track of the places you discover, the people you meet and the quests you finish."])
    Journey.empty:SetShown(#items == 0)
    Journey.scroll:SetShown(#items > 0)
    local last = not ns.Companion.Installed() and char and char.lastSync
    Journey.note:SetText((ns.HistoryArchive and ns.HistoryArchive.StatusText())
      or (not on and #items > 0 and L["Remember my journey is off (/lore options)."])
      or (last and string.format(L["Saved %s."], ns.Lang.Date(last, "time")))
      or L["Saved when you log out, or now with Update my journey."])
    if Journey.archiveNote then
      Journey.archiveNote:SetShown(ns.HistoryArchive and ns.HistoryArchive.On() and true or false)
      Journey.archiveNote:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        ns.Theme.Tip(string.format(L["History includes play since your last save. The game saves on /reload or logout, and %s keeps that save on this PC; the game hears she has it at a later reload. While %s isn't running, history waits here and nothing is lost. Older history may be incomplete."], ns.COMPANION_NAME, ns.COMPANION_NAME), "tipText", true)
        GameTooltip:Show()
      end)
      Journey.archiveNote:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end
  end

  -- Welcome back ------------------------------------------------------------------------------------------------------

  -- Up to two names, then how many more: "Gryan Stoutmantle, Salma Saldean, 3 more".
  local function names(list)
    local out = {}
    for i = 1, math.min(2, #list) do out[i] = esc(list[i]) end
    if #list > 2 then out[#out + 1] = string.format(L["%d more"], #list - 2) end
    return table.concat(out, ", ")
  end

  -- Your last play session in a few words, for the first chat after you log in: UI.ShowWelcome shows it in place of the
  -- welcome card, once per session. { text }, or nil:
  -- Remember my journey off, nothing before this session, nothing happened in it, or already shown this session.
  function Journey.Recap()
    if not (char and Journey.On() and loginAt) then return nil end
    local list = sessions(char)
    local now = list[#list]
    if not now or now.from < loginAt - 60 or char.recapped == now.from then return nil end
    -- Last time: the latest session before this one that has a moment in it (a quick login to check mail has none).
    local last
    for si = #list - 1, math.max(1, #list - RECAP_SESSIONS), -1 do
      for i = list[si].first, list[si].last do
        if describe(char.events[i]) then last = list[si] break end
      end
      if last then break end
    end
    if not last then return nil end
    local quests, people, foes, seen = 0, {}, {}, {}
    for i = last.first, last.last do
      local e = char.events[i]
      if e.k == "qt" then
        quests = quests + 1
      elseif e.k == "npc" and e.n then
        people[#people + 1] = e.n
      elseif (e.k == "boss" or (e.k == "kill" and e.cls)) and e.n and not seen[e.n] then
        seen[e.n] = true
        foes[#foes + 1] = e.n
      end
    end
    char.recapped = now.from
    local route, levels = sessionFacts(char, last)
    local summary = joined(esc(route), quests > 0 and string.format(quests == 1 and L["%d quest done"]
      or L["%d quests done"], quests), #people > 0 and string.format(L["met %s"], names(people)),
      #foes > 0 and string.format(L["defeated %s"], names(foes)))
    local text = GOLD .. L["Welcome back"] .. "|r\n" .. GREY .. joined(string.format(L["Last time: %s"],
      dayText(last.from)), levels) .. "|r\n" .. WHITE .. summary .. "|r"
    return { text = text .. "\n" .. GREY .. L["Your whole journey: /lore journey"] .. "|r" }
  end
end

-- Recording -----------------------------------------------------------------------------------------------------------

-- The world map the player is on: 0 Eastern Kingdoms, 1 Kalimdor, or a dungeon's own. A change outside dungeons, with
-- no flight, hearth or portal before it, was a boat or zeppelin.
local function worldMap()
  if type(GetInstanceInfo) ~= "function" then return nil end
  local ok, _, _, _, _, _, _, _, id = pcall(GetInstanceInfo)
  return ok and id or nil
end

local route = {}   -- where the player was: place ("Zone|Subzone"), zone, map, inst
local pending      -- { how, t }: a hearth, teleport, portal or landing that explains the next move
local loaded       -- a loading screen since the last move that wasn't a login or reload
local flying       -- { from, to, t } on a flight path; places flown over aren't visits

function resetRoute()
  route, pending, loaded, flying, partyCache = {}, nil, nil, nil, nil
end

-- A hearth explains a move right after it, or after the loading screen it causes. A portal only explains a move
-- through a loading screen: the mage who opens one, or a party member who doesn't step in, goes nowhere.
local function pendingHow()
  if not pending then return nil end
  local age = time() - pending.t
  if pending.how == "portal" then return (loaded and age <= SLOW) and "portal" or nil end
  if age <= QUICK or (loaded and age <= SLOW) then return pending.how end
end

local function howHere(p, map)
  local how = pendingHow()
  if how then return how end
  if (p.instance and (not route.inst or route.zone ~= p.zone)) or (route.inst and not p.instance) then
    return "instance"
  end
  if try(UnitIsDeadOrGhost, "player") then return "corpse" end
  if map ~= nil and route.map ~= nil and map ~= route.map then
    if map == TRAM or route.map == TRAM then return "instance" end
    return "boat"   -- another continent with no flight, hearth or portal before it: a boat or zeppelin
  end
  if loaded then return "portal" end
  return "walk"
end

local takeOff, land
local function onPlace()
  if try(UnitOnTaxi, "player") then
    if not flying then takeOff() end
    return
  end
  if flying then return land() end   -- landed without PLAYER_CONTROL_GAINED
  local z, s, p = here()
  if not usable(z) then return end
  P2.noteZone(z)
  if placeless then placeless.z, placeless.s, placeless = z, s, nil end
  local key = z .. "|" .. (s or "")
  if key == route.place then return end
  local map = worldMap()
  local fresh = route.place == nil      -- just logged in or reloaded: no route to here
  local how = not fresh and howHere(p, map) or nil
  if how == "boat" then pcall(function() local t = tally(); t.boats = (tonumber(t.boats) or 0) + 1 end) end
  local entered = not fresh and p.instance and (not route.inst or route.zone ~= z)
  local first = not char.seen.place[key]
  local firstZone = first
  if firstZone then
    local prefix = z .. "|"
    for place in pairs(char.seen.place) do
      if type(place) == "string" and place:sub(1, #prefix) == prefix then firstZone = false break end
    end
  end
  if first then char.seen.place[key] = time() end
  local zt = tonumber(first and char.seen.place[key])
  Journey.NoteZone(char, z, (zt and zt > 0) and zt or time())
  if first or entered then
    -- fz: no place in this zone seen before (Moments.lua's first time in a zone).
    add("zone", { z = z, s = s, from = route.zone, how = how, new = first or nil, fz = firstZone or nil, inst = p.instance })
    -- A first zone or dungeon, after an actual arrival. Subzones and the place you log in at aren't milestones.
    if not fresh and firstZone then Journey.MilestonePicture() end
  end
  route.place, route.zone, route.map, route.inst = key, z, map, p.instance
  pending, loaded = nil, nil
end

local function onNPC()
  local name = try(UnitName, "npc")
  if not usable(name) or try(UnitIsPlayer, "npc") then return end
  pcall(P2.noteNpcTalk, name)
  if char.seen.npc[name] then return end
  char.seen.npc[name] = time()
  local z, s = here()
  add("npc", { n = name, z = z, s = s })
end

-- A short, stable hash of a text, as 8 hex digits (Lua 5.1 has no bit operations; this stays exact in doubles).
local function hash(text)
  local h = 5381
  for i = 1, #text do h = (h * 33 + text:byte(i)) % 4294967296 end
  return string.format("%04x%04x", math.floor(h / 65536), h % 65536)
end

-- Options › Keep the quest text you see (Capture.lua): off keeps no new game text.
local function keeping() return not ns.Capture or ns.Capture.On() end
local function room(kind) return not ns.Capture or ns.Capture.Room(kind or "text") end

-- Gossip text is game text (lore sources): kept for every NPC, once per distinct text, the player's name taken out.
-- Capture.NoteGossip notes who the NPC is (its id) and who saw it, for sharing at /contribute.
local function onGossip()
  if not keeping() then return end
  local name = try(UnitName, "npc")
  if not usable(name) or try(UnitIsPlayer, "npc") then return end
  local G = _G.C_GossipInfo
  local text = (G and try(G.GetText)) or try(GetGossipText)
  if not usable(text) then return end
  text = scrub(text)
  local texts = LoreForeverDB.texts.gossip
  local h = hash(text)
  if texts[name] and texts[name][h] then return end
  if ns.HistoryArchive then ns.HistoryArchive.Text("gossip", name, h, text) end
  if not room() then return end
  texts[name] = texts[name] or {}
  texts[name][h] = text
  if ns.Capture then pcall(ns.Capture.NoteGossip, name, h) end
end

local book   -- { title, key } for the text open now
local function onBookBegin()
  local title = try(ItemTextGetItem)
  book = usable(title) and { title = ns.Log.ScrubName(title) } or nil   -- a key: the name only, as <name>
end

local function onBookPage()
  local title = try(ItemTextGetItem)
  local scrubbed = usable(title) and ns.Log.ScrubName(title) or nil
  if not book or (scrubbed and book.title ~= scrubbed) then
    book = scrubbed and { title = scrubbed } or nil
  end
  if not book then return end
  -- Letters players wrote have a creator (known by now); they're private, not lore.
  if try(ItemTextGetCreator) then book = nil return end
  local text, page = try(ItemTextGetText), tonumber((try(ItemTextGetPage))) or 1
  if not usable(text) then return end
  text = scrub(text)
  local books = LoreForeverDB.texts.books
  if not book.key then
    -- Plaques and signs share titles ("Plaque"): a different text under a title already kept adds the zone.
    local key, have = book.title, books[book.title]
    -- The same words seen by another character read differently ($R for a Human, "Humans" for an Orc): Capture.SameText.
    local same = have and have[1] and (have[1] == text or (ns.Capture and ns.Capture.SameText(have[1], text)))
    if page == 1 and have and have[1] and not same then key = book.title .. " (" .. (here() or "?") .. ")" end
    book.key = key
    if char and Journey.On() and not char.seen.book[key] then
      char.seen.book[key] = time()
      local z, s = here()
      add("book", { n = book.title, z = z, s = s })
    end
  end
  if not keeping() then return end
  if ns.Capture and ns.Capture.ReadableText and not ns.Capture.ReadableText(text) then return end
  if ns.HistoryArchive then ns.HistoryArchive.Text("book", book.key, page, text) end
  if not (books[book.key] and books[book.key][page]) and not room("book") then return end
  books[book.key] = books[book.key] or {}
  books[book.key][page] = text
  if ns.Capture then pcall(ns.Capture.NoteBook, book.key, page, text) end
end

-- A boss you just beat: a chat link to its story, once a session (Options > Dungeon primer prompt). Groups ask "what's
-- his connection to VanCleef?" right after the kill, not before the pull.
local toldBoss = {}
local function sayBoss(name, key)
  if not key or toldBoss[key] or settings().dungeonPrimer == false then return end
  toldBoss[key] = true
  local e = ns.DB.entries[key]
  local listen = ns.Voice.HasAudio(key) and (" " .. ns.Hooks.Link(L["Listen"], "listen", key)) or ""
  say(string.format(L["%s defeated. %s"], (e and e.n) or name, ns.Hooks.Link(L["Their story"], "entry", key)) .. listen)
end

-- Bosses: a kill named in a dungeon's boss list (zones[*].b), or ENCOUNTER_END. The same boss reported both ways
-- within a couple of minutes is one kill.
local recentBoss = {}
local function bossKill(name, key)
  local lower, now = ns.Engine.lower(name), time()
  local function recent(id) return id and recentBoss[id] and now - recentBoss[id] < 120 end
  if recent(lower) or recent(key) then return end
  sayBoss(name, key)
  recentBoss[lower] = now
  if key then recentBoss[key] = now end
  if not char.seen.boss[name] then char.seen.boss[name] = now end
  local z, s = here()
  Journey.NoteZone(char, z, now)
  if key and ns.DB and ns.DB.entries and ns.DB.entries[key] and ns.DB.entries[key].z then
    local dz = ns.DB.zones and ns.DB.zones[ns.DB.entries[key].z]
    if dz and dz.t == "dungeon" and usable(dz.n) then Journey.NoteZone(char, dz.n, now) end
  end
  add("boss", { n = name, key = key, z = z, s = s, pt = party() })
  if ns.Strip and ns.Strip.FinishedPage then ns.Strip.FinishedPage(name) end
end

local function bossKey(name)
  local idx = ns.DB and ns.DB.index and ns.DB.index.name
  local key = idx and idx[ns.Engine.lower(name)]
  return key and bossKeys[key] and key or nil
end

-- Kills come from the experience message ("Defias Trapper dies, you gain 120 experience."): the combat log is off
-- limits to add-ons on these clients. Mobs that give no experience aren't counted.
local xpPattern
local function killPattern()
  local fmt = _G.COMBATLOG_XPGAIN_FIRSTPERSON
  if type(fmt) ~= "string" then return false end
  fmt = fmt:gsub("%%%d%$", "%%")   -- "%1$s" in some languages
  local after = fmt:match("^%%s(.-)%%d")
  return after and ("^(.-)" .. after:gsub("%p", "%%%0")) or false
end
function Journey.KillName(msg)
  if xpPattern == nil then xpPattern = killPattern() end
  local name = xpPattern and type(msg) == "string" and msg:match(xpPattern)
  return usable(name) and name or nil
end

-- A foe's classification and creature type: from the target when it's the one that died, else from one of the same name
-- this session (an area spell's kills aren't targeted). This session only, so nothing grows per foe.
-- A foe's kind (below), in a block of its own.
local foe
do
  local foeKinds = {}
  function foe(name)
    local target = try(UnitName, "target")
    if ns.Context.Usable(target) and target == name then
      local cls, kind = try(UnitClassification, "target"), try(UnitCreatureType, "target")
      foeKinds[name] = { cls = usable(cls) and cls or nil, kind = usable(kind) and kind or nil }
    end
    local f = foeKinds[name]
    if f then return f.cls, f.kind end
  end
end

local function onXP(msg)
  local name = Journey.KillName(msg)
  if not name then return end
  char.kills[name] = (char.kills[name] or 0) + 1
  local cls, kind = foe(name)
  local t = tally()
  if kind then t.kinds[kind] = (t.kinds[kind] or 0) + 1 end
  if NOTABLE[cls or ""] then t.ranks[cls] = (t.ranks[cls] or 0) + 1 end
  local key = bossKey(name)
  local first = not char.seen.mob[name]
  if first then char.seen.mob[name] = time() end
  if key then return bossKill(name, key) end
  local zNow = (here())
  if ns.DungeonMap and ns.DungeonMap.IsBossName and ns.DungeonMap.IsBossName(name, zNow) then
    return bossKill(name, nil)
  end
  if not first then return end
  local z, s = here()
  add("kill", { n = name, z = z, s = s, cls = NOTABLE[cls or ""] and cls or nil, pt = ELITE[cls or ""] and party() or nil })
end

-- Flights: PLAYER_CONTROL_LOST on a taxi starts one (TakeTaxiNode says where to), PLAYER_CONTROL_GAINED off it lands.
local taxiFrom, taxiTo
function Journey.OnTakeTaxi(index)
  taxiTo = try(TaxiNodeName, index)
  taxiFrom = nil
  for i = 1, (try(NumTaxiNodes) or 0) do
    if try(TaxiNodeGetType, i) == "CURRENT" then taxiFrom = try(TaxiNodeName, i) end
  end
end

-- The flight points this character has, for Willo's way (LOR-797: a level 30 was sent to a Chillwind Camp flight he'd
-- never found). Each time the flight map opens, the points it shows as theirs: CURRENT, where they stand, and
-- REACHABLE, one they can fly to (the buttons Classic Era's and Forever's own flight maps show). Never NONE, a point not
-- found yet, nor DISTANT, which those maps hide: one left out only makes her way walk further, one put in sends them to
-- a flight they don't have. Willo's app adds both ends of every flight they took (journal.py flight_points).
function Journey.OnTaxiMap()
  local known = type(char.flights) == "table" and char.flights or {}
  char.flights = known
  for i = 1, (try(NumTaxiNodes) or 0) do
    local kind, name = try(TaxiNodeGetType, i), try(TaxiNodeName, i)
    if (kind == "CURRENT" or kind == "REACHABLE") and usable(name) and not known[name] then known[name] = time() end
  end
end

function takeOff()
  if flying or not try(UnitOnTaxi, "player") then return end
  local z, s = here()
  flying = { from = taxiFrom or s or z, to = taxiTo, t = time() }
  taxiFrom, taxiTo = nil, nil
end

function land()
  if not flying or try(UnitOnTaxi, "player") then return end
  local z, s = here()
  add("taxi", { from = flying.from, to = flying.to or s or z, z = z, s = s })
  pcall(bump, "flights", flying.to or s or z)
  flying = nil
  pending = { how = "flight", t = time() }
  onPlace()
  pending = nil   -- landing where you've been before: the walk from there isn't a flight
end

local hearthName
local function spellName(id)
  local S = _G.C_Spell
  return (S and try(S.GetSpellName, id)) or try(GetSpellInfo, id)
end

local function onSpell(unit, _, spellID)
  -- Every unit's cast comes here (nameplates, the target...): only yours and a party member's matter. Forever can hand
  -- the spell id as a secret value, which errors when looked up in a table (LOR-1500): skip it.
  local party = unit ~= "player" and type(unit) == "string" and unit:match("^party%d$")
  if (unit ~= "player" and not party) or not ns.Context.Usable(spellID) then return end
  local how
  if unit == "player" then
    if spellID == HEARTH or spellID == ASTRAL_RECALL then how = "hearth"
    elseif TELEPORTS[spellID] or PORTALS[spellID] then how = "portal"
    elseif type(spellID) == "number" then
      -- Forever may give the hearthstone its own spell: match it by name.
      if hearthName == nil then hearthName = spellName(HEARTH) or false end
      if hearthName and spellName(spellID) == hearthName then how = "hearth" end
    end
  elseif PORTALS[spellID] then
    how = "portal"   -- a party member's portal you may step into
  end
  if how then pending = { how = how, t = time() } end
end

-- Spells learned. A higher rank of one you know ("Rank 2") isn't a new spell, and neither is one your journey already
-- has (switching talent specs teaches talent spells again; older clients send LEARNED_SPELL_IN_TAB as well).
local learned   -- spell ID -> true: in this character's events, or learned this session
local function onLearned(id)
  if type(id) ~= "number" then return end
  if not learned then
    learned = {}
    for _, e in ipairs(char.events) do
      if e.k == "spell" and e.id then learned[e.id] = true end
    end
  end
  if learned[id] then return end
  local name = spellName(id)
  if not usable(name) then return end   -- not loaded yet: the next time it's sent
  learned[id] = true
  local S = _G.C_Spell
  local rank = (S and try(S.GetSpellSubtext, id)) or try(GetSpellSubtext, id)
  rank = type(rank) == "string" and tonumber((rank:match("%d+")))
  if rank and rank > 1 then return end
  local z, s = here()
  add("spell", { id = id, n = name, z = z, s = s })
end

-- Rares you only saw, and mounts you bought (LOR-672), so "where did I see that rare?" finds one you never fought and
-- "when did I get my first mount?" one a vendor sold you. In a block of its own (the main chunk has room for only 200
-- locals).
local onSeen, mountKnown, boughtMount
do
  local RARES = { rare = true, rareelite = true }
  -- A rare that shows itself, as your target, under the mouse or by its nameplate: a "seen" moment, once ever for a
  -- name, and never for one you've slain (that's its kill). Not a corpse, another player or anyone's pet.
  function onSeen(unit)
    if type(unit) ~= "string" or not char then return end
    local cls = try(UnitClassification, unit)
    if not (usable(cls) and RARES[cls]) then return end
    if try(UnitIsPlayer, unit) or try(UnitIsDead, unit) or try(UnitPlayerControlled, unit) then return end
    local name = try(UnitName, unit)
    if not usable(name) then return end
    char.seen.rare = char.seen.rare or {}
    if char.seen.rare[name] or char.seen.mob[name] then return end
    char.seen.rare[name] = time()
    local z, s = here()
    add("seen", { n = name, cls = cls, z = z, s = s })
  end

  -- The mounts this character's journey has, by mount ID and by name (built from its events once, then kept up).
  local known
  function mountKnown(id, name)
    if not known then
      known = {}
      for _, e in ipairs(char.events) do
        if e.k == "mount" then
          if e.id then known[e.id] = true end
          if e.n then known[e.n] = true end
        end
      end
    end
    local seen = (id and known[id]) or (name and known[name])
    if id then known[id] = true end
    if name then known[name] = true end
    return seen
  end

  -- An item that's a mount: the one the collection says it teaches (C_MountJournal.GetMountFromItem), else 0 for an
  -- item of the Mount kind (class 15 Miscellaneous, subclass 5 Mount); nil for anything else.
  local function mountOf(item)
    local MJ = _G.C_MountJournal
    local id = MJ and try(MJ.GetMountFromItem, item)
    if type(id) == "number" and id > 0 then return id end
    local I = _G.C_Item
    local fn = (I and I.GetItemInfoInstant) or _G.GetItemInfoInstant
    if type(fn) ~= "function" then return nil end
    local ok, _, _, _, _, _, class, sub = pcall(fn, item)
    if ok and class == 15 and sub == 5 then return 0 end
  end

  -- A mount's item that came through a window (a vendor, the auction house, the mail, a trade): a mount moment, once,
  -- as a mount learned later from that same item isn't another (onMount). True when it was a mount.
  function boughtMount(item, name)
    local id = mountOf(item)
    if not id then return false end
    id = id > 0 and id or nil
    if mountKnown(id, name) then return true end
    local z, s = here()
    add("mount", { id = id, n = name, item = item, how = "bought", z = z, s = s })
    return true
  end
end

local function onMount(id)
  id = type(id) == "number" and id or nil
  local MJ = _G.C_MountJournal
  local name = id and MJ and try(MJ.GetMountInfoByID, id)
  name = usable(name) and name or nil
  if id and mountKnown(id, name) then return end   -- bought before, from its item (boughtMount)
  local z, s = here()
  add("mount", { id = id, n = name, z = z, s = s })
end

-- Reputation and professions: what they were when last looked at this session (faction -> standing 1-8, profession
-- -> rank). The first look only takes note; a change after it is a moment.
local standing, factionIDs, skill = {}, {}, {}
local repQueued, skillQueued

local function factions()
  local out, R = {}, _G.C_Reputation
  local byIndex = R and R.GetFactionDataByIndex
  local n = (byIndex and try(R.GetNumFactions)) or try(GetNumFactions) or 0
  for i = 1, n do
    local name, st, header, withRep, id, lo, hi, v
    if byIndex then
      local d = try(byIndex, i)
      if type(d) == "table" then
        name, st, header, withRep, id = d.name, d.reaction, d.isHeader, d.isHeaderWithRep, d.factionID
        lo, hi, v = d.currentReactionThreshold, d.nextReactionThreshold, d.currentStanding
      end
    elseif GetFactionInfo then
      local ok, a, _, c, b0, b1, bv, _, _, h, _, r, _, _, f = pcall(GetFactionInfo, i)
      if ok then name, st, header, withRep, id, lo, hi, v = a, c, h, r, f, b0, b1, bv end
    end
    if usable(name) and type(st) == "number" and (not header or withRep) then
      -- lo, hi, v: the standing's bar (from, to, where you are), for Willo's goals (Stock.lua).
      out[#out + 1] = { name = name, st = st, id = id, lo = lo, hi = hi, v = v }
    end
  end
  return out
end

-- The reputation list as it is now (Stock.lua takes it for Willo's goals).
Journey.Factions = factions

local function onStanding(name, st)
  local was = standing[name]
  standing[name] = st
  if not was or was == st then return end
  local z, s = here()
  add("rep", { n = name, st = st, was = was, z = z, s = s })
end

local function scanRep()
  repQueued = nil
  local listed = {}
  for _, f in ipairs(factions()) do
    listed[f.name] = true
    if f.id then factionIDs[f.name] = f.id end
    onStanding(f.name, f.st)
  end
  -- Factions under a collapsed header aren't listed: ask for the ones seen before by ID.
  local R = _G.C_Reputation
  if not (R and R.GetFactionDataByID) then return end
  for name, id in pairs(factionIDs) do
    local d = not listed[name] and try(R.GetFactionDataByID, id)
    if type(d) == "table" and type(d.reaction) == "number" then onStanding(name, d.reaction) end
  end
end

local function scanSkills()
  skillQueued = nil
  for _, p in ipairs(ns.Context.Professions()) do
    local r = tonumber(p.rank)
    if usable(p.name) and r then
      local was, reached = skill[p.name], nil
      skill[p.name] = r
      for _, m in ipairs(was and MILESTONES or {}) do
        if was < m and r >= m then reached = m end   -- the highest one passed since the last look
      end
      if reached then
        local z, s = here()
        add("prof", { n = p.name, r = reached, z = z, s = s })
      end
    end
  end
end

function takeStock(fresh)
  if fresh then standing, skill = {}, {} end
  scanRep()
  scanSkills()
end

-- Loot: your own loot messages, matched with the game's strings so every language works. Others' loot never is.
local QUALITY = { ["9d9d9d"] = 0, ffffff = 1, ["1eff00"] = 2, ["0070dd"] = 3, a335ee = 4, ff8000 = 5, e6cc80 = 6 }
-- Items pushed into your bags first: in some languages a quest's reward may read the same as loot.
local SELF_LOOT = { { "LOOT_ITEM_PUSHED_SELF_MULTIPLE", "pushed" }, { "LOOT_ITEM_PUSHED_SELF", "pushed" },
  { "LOOT_ITEM_CREATED_SELF_MULTIPLE", "created" }, { "LOOT_ITEM_CREATED_SELF", "created" },
  { "LOOT_ITEM_SELF_MULTIPLE", "loot" }, { "LOOT_ITEM_SELF", "loot" } }
local lootPatterns
local rewards = {}   -- item ID -> quest ID: the rewards on the quest frames you've opened (QUEST_COMPLETE)
local turnIn         -- { id, at }: the quest turned in last, for a reward its frame didn't list

-- Your mailbox, a vendor (bought or bought back), a trade, your bank or guild bank and the auction house hand you
-- items that aren't finds, and the game can say "You receive item" for them as for loot: a Twilight Girdle taken from
-- the mail showed up as found at the mailbox (Mike's stream, 2026-10-04). An item that arrives while one of their
-- windows is open, or up to AFTER seconds after it closes (fromWindow), isn't a find; a quest's reward still counts
-- when its quest offered that item. WINDOW_EVENTS opens and closes them (newer clients open some with one event and the
-- kind of window, Enum.PlayerInteractionType); a loading screen closes them all. In a block of its own (the main chunk
-- has room for only 200 locals).
local fromWindow, WINDOW_EVENTS
do
  local AFTER = 3
  local WINDOWS = { mail = { "MAIL_SHOW", "MAIL_CLOSED", "MailInfo" },
    merchant = { "MERCHANT_SHOW", "MERCHANT_CLOSED", "Merchant" },
    trade = { "TRADE_SHOW", "TRADE_CLOSED", "TradePartner" },
    bank = { "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "Banker" },
    guildbank = { "GUILDBANKFRAME_OPENED", "GUILDBANKFRAME_CLOSED", "GuildBanker" },
    auction = { "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "Auctioneer" } }
  local open, closedAt = {}, nil
  local function set(name, on)
    if not name then return end
    open[name] = on or nil
    if not on then closedAt = try(GetTime) or 0 end
  end
  -- The window a newer client's interaction event is about, or nil (a quest giver, a trainer, ...).
  local function windowOf(kind)
    local E = _G.Enum and Enum.PlayerInteractionType
    if type(E) ~= "table" or kind == nil then return nil end
    for name, w in pairs(WINDOWS) do
      if E[w[3]] == kind then return name end
    end
  end
  WINDOW_EVENTS = {
    PLAYER_INTERACTION_MANAGER_FRAME_SHOW = function(kind) set(windowOf(kind), true) end,
    PLAYER_INTERACTION_MANAGER_FRAME_HIDE = function(kind) set(windowOf(kind), false) end,
    PLAYER_ENTERING_WORLD = function() open = {} end,
  }
  for name, w in pairs(WINDOWS) do
    WINDOW_EVENTS[w[1]] = function() set(name, true) end
    WINDOW_EVENTS[w[2]] = function() set(name, false) end
  end
  -- Whether an item that arrived at `at` (GetTime) came through one of those windows.
  function fromWindow(at)
    return next(open) ~= nil or (closedAt ~= nil and at - closedAt <= AFTER)
  end
end

local function onQuestComplete()
  local qid = try(GetQuestID)
  if type(qid) ~= "number" or qid == 0 then return end
  for kind, count in pairs({ reward = try(GetNumQuestRewards) or 0, choice = try(GetNumQuestChoices) or 0 }) do
    for i = 1, tonumber(count) or 0 do
      local link = try(GetQuestItemLink, kind, i)
      local item = type(link) == "string" and tonumber((link:match("|Hitem:(%d+)")))
      if item then rewards[item] = qid end
    end
  end
end

-- The quest an item pushed into your bags at `at` (GetTime) is the reward of: one that offered it and was turned in
-- within 3 seconds of it (two handed in at once each keep their own), else the last one turned in that close.
-- offered: only one that offered it (the item came through a window, fromWindow: you bought it, say).
local function rewardOf(item, at, offered)
  local qid = rewards[item]
  local t = qid and turnedIn[qid]
  if type(t) == "number" and math.abs(t - at) <= 3 then return qid end
  if not offered and turnIn and math.abs(turnIn.at - at) <= 3 then return turnIn.id end
end

local function lootKind(msg)
  if not lootPatterns then
    lootPatterns = {}
    for _, p in ipairs(SELF_LOOT) do
      local fmt, kind = _G[p[1]], p[2]
      if type(fmt) == "string" then
        fmt = fmt:gsub("%%%d%$", "%%"):gsub("%%s", "\1"):gsub("%%d", "\2"):gsub("%p", "%%%0")
        lootPatterns[#lootPatterns + 1] = { "^" .. fmt:gsub("\1", ".+"):gsub("\2", "%%d+"), kind }
      end
    end
  end
  for _, p in ipairs(lootPatterns) do
    if msg:match(p[1]) then return p[2] end
  end
end

local function quality(msg, id)
  local q = tonumber((msg:match("|cnIQ(%d):")))   -- newer clients colour links by quality
  if q then return q end
  local I = _G.C_Item
  q = I and try(I.GetItemQualityByID, id)
  if type(q) == "number" then return q end
  local _, _, iq = try(GetItemInfo, id)
  if type(iq) == "number" then return iq end
  local colour = msg:match("|c%x%x(%x%x%x%x%x%x)|H")
  return colour and QUALITY[colour:lower()]
end

local function onLoot(msg)
  if not usable(msg) then return end
  local kind = lootKind(msg)
  local id = kind and tonumber((msg:match("|Hitem:(%d+)")))
  local name = id and msg:match("|h%[(.-)%]|h")
  if not usable(name) then return end
  local ql, at = quality(msg, id) or 0, try(GetTime) or 0
  -- From the mail, a vendor, a trade or the bank (looked at now: a reward is kept a second later), never what you made.
  local window = kind ~= "created" and fromWindow(at)
  if window and boughtMount(id, name) then return end   -- a mount from a vendor: a new mount, not a find (LOR-672)
  local z, s = here()
  local function keep()
    local quest = kind == "pushed" and rewardOf(id, at, window) or nil
    if window and not quest then return end
    if ql >= RARE or (quest and ql >= UNCOMMON) then
      add("loot", { n = name, id = id, ql = ql, qid = quest, z = z, s = s }, kind == "created")
    end
  end
  -- A quest's rewards can arrive just before QUEST_TURNED_IN does.
  if kind == "pushed" then later(1, keep) else keep() end
end

-- The map trail ---------------------------------------------------------------------------------------------------
-- One timer for the whole session: every TRAIL_EVERY seconds, out of combat, outside dungeons and off flights, it
-- keeps where you are when you've moved TRAIL_MOVE of the map since the point before. Points are rounded to 0.001.

local sessionStart   -- this session's key in char.trail
local reloaded       -- this session began with a /reload (Update my journey): it carries on the trail it interrupted
local session        -- this session's points, once one is kept
local stride, ticks = 1, 0

local function round(v) return math.floor(v * 1000 + 0.5) / 1000 end

-- This session's points: a new list (dropping the oldest sessions past TRAIL_SESSIONS), or after a /reload the newest
-- one, if it moved in the last half hour.
local function trailSession(now)
  if session then return session end
  local T = type(char.trail) == "table" and char.trail or {}
  char.trail = T
  if reloaded then
    local newest
    for k in pairs(T) do
      if type(k) == "number" and (not newest or k > newest) then newest = k end
    end
    local pts = newest and T[newest]
    local last = type(pts) == "table" and pts[#pts]
    if type(last) == "table" and now - (tonumber(last.t) or 0) <= 1800 then
      session, sessionStart = pts, newest
    end
  end
  if not session then
    session = type(T[sessionStart]) == "table" and T[sessionStart] or {}
    T[sessionStart] = session
    local keys = {}
    for k in pairs(T) do
      if k ~= sessionStart then keys[#keys + 1] = k end
    end
    table.sort(keys, function(a, b) return (tonumber(a) or 0) < (tonumber(b) or 0) end)
    for i = 1, #keys - (TRAIL_SESSIONS - 1) do T[keys[i]] = nil end
  end
  return session
end

-- Where you are on the map now, as { m, x, y }, or nil (no position, or a secret one).
local function look()
  local M = _G.C_Map
  local m = M and try(M.GetBestMapForUnit, "player")
  local pos = m and try(M.GetPlayerMapPosition, m, "player")
  local x, y
  if type(pos) == "table" then x, y = try(pos.GetXY, pos) end
  if not (ns.Context.Usable(x) and ns.Context.Usable(y)) or type(x) ~= "number" or type(y) ~= "number"
      or (x < 0.0005 and y < 0.0005) then
    return nil
  end
  return { m = m, x = x, y = y }
end

-- The walk (The tally): a look every WALK_EVERY seconds, fight or not, whatever the trail's stride; a flight, a
-- dungeon or no position starts it again from the next look.
-- The walk's looks, in a block of their own.
local walkTick
do
  local walkFrom, flyFrom
  local FLY_SPEED = 60   -- yards a second on a flight (they go about 30)
  local function walkLook()
    local on = char and Journey.On() and not try(IsInInstance)
    local flying = on and try(UnitOnTaxi, "player")
    local here_ = on and look()
    if here_ then here_.t = time() end
    -- On a flight: its own count, from look to look on the same map.
    if flying and here_ then
      local w, h = mapYards(here_.m)
      local a = flyFrom
      local secs = a and a.m == here_.m and here_.t - a.t
      if w and secs and secs > 0 then
        local yards = math.sqrt(((here_.x - a.x) * w) ^ 2 + ((here_.y - a.y) * h) ^ 2)
        if yards <= secs * FLY_SPEED + 10 then
          local t = tally()
          t.flown = math.floor((tonumber(t.flown) or 0) + yards + 0.5)
        end
      end
      flyFrom, walkFrom = here_, nil
      return
    end
    flyFrom = nil
    if not here_ or flying then walkFrom = nil return end
    local yards = walkYards(walkFrom, here_)
    walkFrom = here_
    if not yards then return end
    walked(tally().walk, try(GetRealZoneText), yards)   -- in the zone you're in, by its name
    -- How: swimming (aquatic form too) or mounted; the rest is on foot (travel forms too).
    local how = try(IsSwimming) and "swim" or try(IsMounted) and "ride" or nil
    if how and yards >= 1 then
      local t = tally()
      t[how] = math.floor((tonumber(t[how]) or 0) + yards + 0.5)
    end
  end
  function walkTick() pcall(walkLook) end
end

local function sample()
  ticks = ticks + 1
  if ticks % stride ~= 0 or not (char and Journey.On()) then return end
  if try(UnitAffectingCombat, "player") or try(InCombatLockdown) or try(UnitOnTaxi, "player") or try(IsInInstance) then
    return
  end
  local p = look()
  if not p then return end
  local m, x, y = p.m, round(p.x), round(p.y)
  local now = time()
  local pts = session or (reloaded and trailSession(now))
  local last = pts and pts[#pts]
  if type(last) == "table" and last.m == m and math.sqrt((x - (last.x or 0)) ^ 2 + (y - (last.y or 0)) ^ 2) < TRAIL_MOVE then
    return
  end
  pts = trailSession(now)
  local point = { m = m, x = x, y = y, t = now }
  if ns.HistoryArchive then
    ns.HistoryArchive.Record((Journey.CharKey()), "trail", { period = sessionStart, point = point }, now)
  end
  if #pts >= TRAIL_MAX then
    local n, half = #pts, math.ceil(#pts / 2)
    for i = 1, half do pts[i] = pts[2 * i - 1] end
    for i = half + 1, n do pts[i] = nil end
    stride = stride * 2
  end
  pts[#pts + 1] = point
end

-- Time per zone (The tally): the seconds since the last tick go to the zone you're in now (at most two ticks' worth,
-- so a long loading screen or a stalled timer doesn't count).
local countTime = P2.countTime

local function trailTick()
  C_Timer.After(TRAIL_EVERY, trailTick)   -- first, so nothing in sample() can stop the trail
  pcall(sample)
  pcall(countTime)
  -- The walk's looks in between: one-off timers, so the trail's stays the only one that goes on.
  walkTick()
  for i = 1, math.floor(TRAIL_EVERY / WALK_EVERY + 0.5) - 1 do C_Timer.After(i * WALK_EVERY, walkTick) end
end

function startTrail()
  if sessionStart then return end
  sessionStart = time()
  P2.resetTime((here()))
  C_Timer.After(TRAIL_EVERY, trailTick)
end

-- What killed you (LOR-262), never another player: "drown" or "fatigue" when your breath or the deep sea's timer ran
-- out, else the creature you were fighting (your target, when it's an NPC you can attack). nil when neither says.
-- The combat log is off limits, so it's your target, not a log of the fight.
-- Deaths and the story's length, in a block of their own.
local causeOfDeath, countStory, setMirror
do
  local mirror = {}   -- the game's breath and fatigue timers that are running (MIRROR_TIMER_START / _STOP)
  function setMirror(timer, on) if type(timer) == "string" then mirror[timer] = on or nil end end
  function causeOfDeath()
    for timer, how in pairs({ BREATH = "drown", EXHAUSTION = "fatigue" }) do
      local left = mirror[timer] and try(GetMirrorTimerProgress, timer)
      if mirror[timer] and (not ns.Context.Usable(left) or (tonumber(left) or 1) <= 0) then return nil, how end
    end
    local name = ns.Context.NPCName("target")
    if name and try(UnitCanAttack, "player", "target") then return name end
  end

  -- Words of the lore of your journey: the stories Lore Forever has for the places you've been, the people you've met,
  -- the quests you've done and the bosses you've beaten, each once. Read aloud at about 150 words a minute: "your story
  -- so far would take 2 hours to read aloud". nil without the lore (a language pack still loading).
  local storyCache   -- { at, words }: the tooltip asks often, the lore changes little
  function Journey.StoryWords(c)
    c = c or char
    local db, eng = ns.DB, ns.engine
    if not (type(c) == "table" and db and eng and db.entries) then return nil end
    if c == char and storyCache and time() - storyCache.at < 60 then return storyCache.words end
    local seen, keys = type(c.seen) == "table" and c.seen or {}, {}
    local function keep(k) if k and db.entries[k] then keys[k] = true end end
    for place in pairs(seen.place or {}) do
      local z, s = tostring(place):match("^(.-)|(.*)$")
      if z then
        if s ~= "" then keep(placeNamed(s, z)) end
        keep(placeNamed(z, z))
      end
    end
    for _, list in ipairs({ seen.npc or {}, seen.boss or {} }) do
      for name in pairs(list) do
        local k, how = eng:KeyForName(name)
        if how == "exact" then keep(k) end
      end
    end
    local quest = db.index and db.index.quest or {}
    for _, id in ipairs(type(c.completed) == "table" and c.completed or {}) do keep(quest[id]) end
    local words = 0
    for k in pairs(keys) do
      local text = db.entries[k].s
      if type(text) == "string" then words = words + select(2, text:gsub("%S+", "")) end
    end
    if c == char then storyCache = { at = time(), words = words } end
    return words
  end

  -- At logout: the words of your story's lore and the narrations you've heard, for the record (which can't look them up).
  function countStory()
    local t = tally()
    t.words = Journey.StoryWords() or t.words
    local heard = type(LoreForeverDB.heard) == "table" and LoreForeverDB.heard[(Journey.CharKey())]
    if type(heard) == "table" then
      local n = 0
      for id in pairs(heard) do if not (type(id) == "string" and id:find("^questtext:")) then n = n + 1 end end
      t.heard = n
    end
  end
end

-- Taking pictures -----------------------------------------------------------------------------------------------------
-- The Take a journey picture key (Bindings.xml) and /lore picture: a screenshot of the world without the interface, for
-- the picture book (Pictures, above). Out of combat, with Options › Hide the interface when taking a journey picture on
-- and the interface showing (not hidden with Alt-Z), UIParent goes see-through (fadeOut, below), the picture is taken a
-- moment later and the interface comes back when the game says it saved it or failed (or after SAFETY seconds,
-- whatever happens; when combat starts first, at once). A picture started in combat keeps the interface. The shot moment says the key took it (pic = 1) and f, the stem of the file name the
-- game gives it ("WoWScrnShot_" and the PC's clock), so the companion finds the file; clean = 1 only when the interface
-- was hidden the moment it was taken (the companion shares only clean ones by itself). With Remember my journey off the
-- picture is still taken and nothing is recorded. Every screenshot (Print Screen's too) is a shot moment, with what you
-- were doing then for its caption (the schema at the top); never anything about other players.
local pictureDone, pictureBack, onShot
do
  local DELAY, SAFETY = 0.05, 3
  local DAILY, GAP = 10, 120
  local taking   -- the picture the key is taking, { stem }, until the game says it's saved or failed
  local hid      -- the picture that faded the interface out, until it's back
  local hidAlpha -- the interface's alpha before that
  -- (the sky's twinkle for Willo waits for it: it would be in the picture, Moments.lua)
  function Journey.TakingPicture() return taking ~= nil or hid ~= nil end

  -- Automatic pictures require a clear, safe answer from the game. Missing/erroring APIs are a reason to skip one.
  local function clear(fn, ...)
    if type(fn) ~= "function" then return false end
    local ok, value = pcall(fn, ...)
    return ok and (value == nil or (ns.Context.Usable(value) and value == false))
  end

  -- With the controller interface on, the interface never hides for a picture: hiding it from our code taints the
  -- controller for the session (LOR-481). The key's pictures keep the interface; automatic ones need a clean shot.
  local function canHideUI()
    return settings().pictureHideUI ~= false and not try(InCombatLockdown) and not ns.Context.GamepadUI()
  end

  local function automaticOK()
    return char and Journey.On() and Journey.PictureBookOn() and settings().automaticPictures ~= false
      and canHideUI() and clear(InCombatLockdown)
      and clear(UnitAffectingCombat, "player") and clear(UnitOnTaxi, "player")
  end

  local function budget()
    local j = LoreForeverDB.journey
    local b = type(j.pictureBudget) == "table" and j.pictureBudget or {}
    j.pictureBudget = b
    local today = date("%Y-%m-%d")
    if b.day ~= today then b.day, b.count = today, 0 end
    return b
  end

  function Journey.MilestonePicture()
    if not automaticOK() then return end
    local b, now = budget(), time()
    local last = tonumber(b.last)
    if (tonumber(b.count) or 0) >= DAILY or (last and now - last < GAP) then return end
    Journey.TakePicture(true)
  end

  -- A screenshot event proves the local file was saved; it says nothing about companion or site delivery.
  local function confirm(p)
    if p and p.saved and not p.confirmed then
      p.confirmed = true
      say(L["Journey picture saved."])
    end
  end

  -- The interface goes see-through for picture p, never hidden (LOR-1128). UIParent:Hide() and Show() from our code ran
  -- every Blizzard window's own show and hide code as ours: the action bars' layout stayed tainted for the session, and
  -- at each fight after, the game refused to move them and named Lore Forever (one PC: 1,328 times on launch day). An
  -- alpha change runs no game code, so nothing is tainted, and the picture looks the same.
  local function fadeOut(p)
    local ok, alpha = pcall(UIParent.GetAlpha, UIParent)
    alpha = ok and tonumber(alpha) or 1
    if alpha > 0 and pcall(UIParent.SetAlpha, UIParent, 0) then hid, hidAlpha = p, alpha end
  end

  -- The interface back, if a picture faded it (in combat too: an alpha change isn't protected).
  function pictureBack()
    if not hid then return end
    if pcall(UIParent.SetAlpha, UIParent, hidAlpha or 1) then
      confirm(hid)
      hid, hidAlpha = nil, nil
    end
  end

  -- The game saved a screenshot or failed to: the interface comes back. Returns the picture the key took ({ stem }),
  -- if that was it.
  function pictureDone(saved)
    local p = taking
    if p and not p.stem then return nil end   -- Print Screen, before the key's own picture was taken: still to come
    taking = nil
    if p then p.saved = saved end
    pictureBack()
    if hid ~= p then confirm(p) end
    return p
  end

  function Journey.TakePicture(automatic)
    if taking or type(_G.Screenshot) ~= "function" then return end
    if automatic and not automaticOK() then return end
    local p = {}
    taking = p
    if canHideUI() and try(UIParent.IsShown, UIParent) then fadeOut(p) end
    local function snap()
      if taking ~= p then return end
      -- A flight, combat or an opt-out can start during the short UI-hide delay: skip rather than take it anyway.
      if automatic and not automaticOK() then taking = nil; pictureBack(); return end
      p.stem = date("WoWScrnShot_%m%d%y_%H%M%S")
      -- Clean: the main interface and chat are out of sight now (faded by us, or hidden with Alt-Z). World nameplates
      -- may still appear.
      local ok, showing = pcall(UIParent.IsShown, UIParent)
      p.clean = (hid == p or (ok and not showing)) or nil
      if automatic and not p.clean then taking = nil; pictureBack(); return end
      if not pcall(Screenshot) then pictureDone()
      elseif automatic then
        local b = budget()
        b.count, b.last = (tonumber(b.count) or 0) + 1, time()
      end
    end
    if hid == p then later(DELAY, snap) else snap() end   -- a moment for the hidden interface to leave the screen
    later(SAFETY, function()
      if taking == p then taking = nil end
      if hid == p then pictureBack() end
    end)
  end
end

-- The shot moment: where, with whom (pt) and what you were doing, in a block of its own (the main chunk has room for
-- only 200 locals).
do
  -- Whether the game plainly says yes (not a secret value), or plainly says no (false or nil, not an error).
  local function yes(v) return ns.Context.Usable(v) and v and true or false end
  local function no(fn, ...)
    local ok, v = pcall(fn, ...)
    return ok and (v == nil or (ns.Context.Usable(v) and not v)) or false
  end

  -- Your target, when it's nobody's character or pet: { n, cls, ty, lv, boss, hostile }, or nil. Other players are
  -- never stored, so for them (and pets, which players name) there's nothing; nor when the game won't say.
  local function target()
    if not (yes(try(UnitExists, "target")) and no(UnitIsPlayer, "target") and no(UnitPlayerControlled, "target")) then
      return nil
    end
    local name = try(UnitName, "target")
    if not usable(name) then return nil end
    local cls, ty, lv = try(UnitClassification, "target"), try(UnitCreatureType, "target"), try(UnitLevel, "target")
    local tg = { n = name, cls = usable(cls) and cls or nil, ty = usable(ty) and ty or nil,
      lv = ns.Context.Usable(lv) and type(lv) == "number" and lv or nil }
    if tg.cls == "worldboss" or yes(try(_G.IsEncounterInProgress)) or bossKey(name) then tg.boss = 1 end
    if yes(try(UnitCanAttack, "player", "target")) then tg.hostile = 1 end
    return tg
  end

  -- Up to 3 quests from the log, as IDs: the ones you watch first, then the ones under this zone's heading.
  local function quests(zone)
    local out, seen = {}, {}
    local function keep(id)
      if #out < 3 and ns.Context.Usable(id) and type(id) == "number" and id > 0 and not seen[id] then
        seen[id] = true
        out[#out + 1] = id
      end
    end
    local QL = _G.C_QuestLog
    if QL and QL.GetQuestIDForQuestWatchIndex then
      local n = tonumber(try(QL.GetNumQuestWatches) or try(GetNumQuestWatches)) or 0
      for i = 1, n do keep(try(QL.GetQuestIDForQuestWatchIndex, i)) end
    else
      for i = 1, (tonumber((try(GetNumQuestWatches))) or 0) do   -- older clients: by the quest's line in the log
        local line = try(GetQuestIndexForWatch, i)
        local info = line and QL and try(QL.GetInfo, line)
        local r = line and not info and { pcall(GetQuestLogTitle, line) }
        keep(type(info) == "table" and info.questID or (r and r[1] and r[9]) or nil)
      end
    end
    for _, q in ipairs(ns.Context.Quests()) do
      if q.header and q.header == zone then keep(q.id) end
    end
    return #out > 0 and out or nil
  end

  -- What you were doing when a screenshot was taken, into its event e: tg, q, cb, inst (each left out when the game
  -- doesn't say).
  local function doing(e)
    local ok, v = pcall(target)
    e.tg = ok and v or nil
    ok, v = pcall(quests, e.z)
    e.q = ok and v or nil
    if yes(try(UnitAffectingCombat, "player")) or yes(try(InCombatLockdown)) then e.cb = 1 end
    if yes(try(IsInInstance)) then
      local inst = try(GetInstanceInfo)
      e.inst = usable(inst) and inst or nil
    end
  end

  -- SCREENSHOT_SUCCEEDED: the interface back, and with the journey on, the shot moment.
  function onShot()
    local p = pictureDone(true)
    if p then ns.Log.Use("pic") end   -- one the add-on took (the picture key or a milestone), journey on or off
    if not (char and Journey.On()) then return end
    local z, s = here()
    local e = { z = z, s = s, pt = party() }
    if p then e.pic, e.f, e.clean = 1, p.stem, p.clean and 1 or nil end
    pcall(doing, e)
    add("shot", e)
  end
end

local handlers = {
  ZONE_CHANGED = onPlace, ZONE_CHANGED_INDOORS = onPlace, ZONE_CHANGED_NEW_AREA = onPlace,
  PLAYER_ENTERING_WORLD = function(isLogin, isReload)
    if isLogin or isReload then route, reloaded = {}, isReload and true or false else loaded = true end
    if try(UnitOnTaxi, "player") and not flying then takeOff() end
    pcall(P2.initGear)
    if char then char.level = bestLevel(try(UnitLevel, "player"), char.level) or char.level end
    pcall(P2.maybeCatchUpToast)
    later(1, function() onPlace(); pcall(P2.initGear, "retry"); loaded, pending = nil, nil end)
    later(2, function() if ns.Stock and char then pcall(ns.Stock.Talents, char) end end)
  end,
  PLAYER_EQUIPMENT_CHANGED = function(slot, isEmpty) pcall(P2.onGearChanged, slot, isEmpty) end,
  TRAIT_CONFIG_UPDATED = function() if ns.Stock and char then pcall(ns.Stock.Talents, char) end end,
  CHARACTER_POINTS_CHANGED = function() if ns.Stock and char then pcall(ns.Stock.Talents, char) end end,
  PLAYER_TALENT_UPDATE = function() if ns.Stock and char then pcall(ns.Stock.Talents, char) end end,
  ACTIVE_TALENT_GROUP_CHANGED = function() if ns.Stock and char then pcall(ns.Stock.Talents, char) end end,
  PLAYER_CONTROL_LOST = function() later(1, takeOff) end,
  PLAYER_CONTROL_GAINED = function() later(0.5, land) end,
  TAXIMAP_OPENED = function() onNPC(); Journey.OnTaxiMap() end,
  UNIT_SPELLCAST_SUCCEEDED = onSpell,
  HEARTHSTONE_BOUND = function()
    local z, s = here()
    local inn = try(GetBindLocation) or s or z
    add("bind", { n = inn, z = z, s = s })
    bump("inns", inn)
  end,
  QUEST_ACCEPTED = function(a, b)
    local id = b or a   -- classic passes (logIndex, questID), newer clients (questID)
    if type(id) ~= "number" then return end
    turnedIn[id] = nil   -- a repeatable quest taken again can be abandoned again
    if ns.Strip and ns.Strip.QuestPage then ns.Strip.QuestPage(1, id) end   -- a prep list's live tick (LOR-1468)
    later(0.5, function()
      rememberTitles()
      local z, s = here()
      add("qa", { id = id, q = questTitle(id), z = z, s = s })
    end)
  end,
  QUEST_TURNED_IN = function(id)
    if type(id) ~= "number" then return end
    turnIn = { id = id, at = try(GetTime) or 0 }
    turnedIn[id] = turnIn.at
    if ns.Strip and ns.Strip.QuestPage then ns.Strip.QuestPage(2, id) end
    local z, s = here()
    add("qt", { id = id, q = questTitle(id), z = z, s = s, pt = party() })
    -- Whom you handed it to: your patrons (none for a quest finished without one).
    local giver = try(UnitName, "npc")
    if usable(giver) and not try(UnitIsPlayer, "npc") then addPatron(giver) end
    local done = false
    for _, q in ipairs(char.completed) do if q == id then done = true break end end
    if not done then char.completed[#char.completed + 1] = id end
  end,
  -- Removed from the log without being turned in (the turn-in comes in the same frame): abandoned.
  QUEST_REMOVED = function(id)
    if type(id) ~= "number" then return end
    local title = questTitle(id)
    local z, s = here()
    later(1, function()
      if not turnedIn[id] then
        add("qx", { id = id, q = title, z = z, s = s })
        if ns.Strip and ns.Strip.QuestPage then ns.Strip.QuestPage(3, id) end
      end
    end)
  end,
  QUEST_LOG_UPDATE = function()
    rememberTitles()
    if needCompleted then
      local ids = completedQuests()
      if #ids > 0 then
        if char.startUnsure then settle(char, ids) end
        char.completed, needCompleted = ids, nil
      else needCompleted = needCompleted > 1 and needCompleted - 1 or nil end
    end
  end,
  PLAYER_LEVEL_UP = function(lv)
    local prevLv = tonumber(char and char.level)
    if prevLv and prevLv < lv then pcall(P2.flushLevelTime, prevLv) end
    char.level = bestLevel(lv, char and char.level) or lv
    local z, s = here()
    add("lvl", { lv = lv, z = z, s = s })
    if lv == 60 then
      say(GOLD .. L["Level 60!"] .. "|r " .. L["You've reached the top of Azeroth. Type /lf recap or visit loreforeverwow.com/u/me/recap for your Level 60 Journey Recap."])
      P2.queueRecapToast(60)
    elseif lv == 20 or lv == 40 then
      P2.queueRecapToast(lv)
    end
    if Journey.content and Journey.IsShown() then Journey.Refresh() end
  end,
  GOSSIP_SHOW = function() onNPC(); onGossip() end,
  QUEST_DETAIL = onNPC, QUEST_GREETING = onNPC, MERCHANT_SHOW = onNPC, TRAINER_SHOW = onNPC,
  CHAT_MSG_COMBAT_XP_GAIN = onXP,
  ENCOUNTER_END = function(_, name, _, _, success)
    if success == 1 or success == true then
      if usable(name) then bossKill(name, bossKey(name)) end
    end
  end,
  GROUP_ROSTER_UPDATE = function() partyCache = nil end,
  PLAYER_DEAD = function()
    local z, s = here()
    local by, how = causeOfDeath()
    add("death", { z = z, s = s, pt = party(), by = by, how = how })
    local t = tally()
    t.deaths = (tonumber(t.deaths) or 0) + 1
  end,
  MIRROR_TIMER_START = function(timer) setMirror(timer, true) end,
  MIRROR_TIMER_STOP = function(timer) setMirror(timer, false) end,
  LOOT_OPENED = function()
    if try(IsFishingLoot) then
      local t = tally()
      t.fish = (tonumber(t.fish) or 0) + 1
    end
  end,
  TIME_PLAYED_MSG = onPlayed,   -- when the player types /played (the add-on never asks: it would print in chat)
  ITEM_TEXT_BEGIN = onBookBegin,
  ITEM_TEXT_READY = onBookPage,
  PLAYER_GUILD_UPDATE = function(unit)
    if unit == nil or unit == "player" then noteGuild(char) end
  end,
  PLAYER_LOGOUT = function()
    -- Only on this character's own record: with no GUID at login, open() may have picked another's plain-key record,
    -- and a GUID stamped there would let the next login's carry-over take it (CharKey).
    local logoutKey = Journey.CharKey()
    if type(LoreForeverDB) == "table" and type(LoreForeverDB.journey) == "table" and type(logoutKey) == "string" then
      LoreForeverDB.journey.lastChar = logoutKey
    end
    if char and LoreForeverDB.journey.chars[logoutKey] == char then noteIdentity(char) end
    noteGuild(char)
    if ns.Stock then pcall(ns.Stock.Take, char, true) end   -- what Willo's goals count, as the game saves (Stock.lua)
    if ns.Screen then pcall(ns.Screen.Take, char) end   -- where the frames sit (Screen.lua, LOR-802)
    if char then char.level = bestLevel(try(UnitLevel, "player"), char.level) or char.level end
    add("logout")
    -- Where they stand as the game saves, for Willo's place reminders (core._where_now, LOR-1094). Beside the events, not
    -- one of them: back in a place they know, nothing else says they're there, and an event would be read as a moment.
    local z, s = here()
    if char and usable(z) then char.lastPlace = { z = z, s = s, t = time() } end
    pcall(P2.countTime, true)
    pcall(P2.flushLevelTime, char and char.level)
    pcall(P2.flushGear, true)
    countOnline()
    pcall(countStory)
    if ns.CloudSync and ns.CloudSync.SyncLocalOrigin then pcall(ns.CloudSync.SyncLocalOrigin, char) end
    if ns.HistoryArchive then ns.HistoryArchive.Save() end
  end,
  -- Reputation and skills change in bursts: look once, a second later.
  UPDATE_FACTION = function()
    if not repQueued then repQueued = true; later(1, scanRep) end
  end,
  SKILL_LINES_CHANGED = function()
    if not skillQueued then skillQueued = true; later(1, scanSkills) end
  end,
  NEW_MOUNT_ADDED = onMount,
  -- A rare in sight (LOR-672): your target, under the mouse, or by its nameplate.
  PLAYER_TARGET_CHANGED = function() onSeen("target") end,
  UPDATE_MOUSEOVER_UNIT = function() onSeen("mouseover") end,
  NAME_PLATE_UNIT_ADDED = function(unit) onSeen(unit) end,
  LEARNED_SPELL_IN_SKILL_LINE = onLearned,
  LEARNED_SPELL_IN_TAB = onLearned,   -- older clients' name for it (Forever has the one above)
  CHAT_MSG_LOOT = onLoot,
  QUEST_COMPLETE = onQuestComplete,   -- the rewards on offer, to tell whose reward an item is
  -- Screenshots, and the interface back after a journey picture (Taking pictures, above).
  SCREENSHOT_SUCCEEDED = onShot,
  SCREENSHOT_FAILED = function() pictureDone() end,
  PLAYER_REGEN_DISABLED = function() pictureBack() end,   -- before combat's lockdown: the last moment it can come back
  PLAYER_REGEN_ENABLED = function()
    pictureBack()
    if P2.pendingToastTier and not P2.inCombat() and P2.showRecapToast then
      local tier = P2.pendingToastTier
      P2.pendingToastTier = nil
      pcall(P2.showRecapToast, tier)
    end
  end,
}
-- The windows items come through that aren't finds (fromWindow), noted before what an event already does (a vendor is a
-- meeting too).
for event, fn in pairs(WINDOW_EVENTS) do
  local own = handlers[event]
  handlers[event] = own and function(...) fn(...); own(...) end or fn
end
-- Game text for lore sources is kept whether or not the journey is (like quest text in Log.lua).
local ALWAYS = { GOSSIP_SHOW = onGossip, ITEM_TEXT_BEGIN = true, ITEM_TEXT_READY = true,
  -- With the journey off, a boss kill still links its story (nothing is recorded).
  ENCOUNTER_END = function(_, name, _, _, success)
    if (success == 1 or success == true) and usable(name) then
      sayBoss(name, bossKey(name))
      if ns.Strip and ns.Strip.FinishedPage then ns.Strip.FinishedPage(name) end   -- a prep list's run done, all the same
    end
  end,
  -- And a journey picture is still taken, and the interface comes back (onShot records nothing then).
  SCREENSHOT_SUCCEEDED = true, SCREENSHOT_FAILED = true, PLAYER_REGEN_DISABLED = true, PLAYER_REGEN_ENABLED = true,
  -- And a prep list still ticks live (Strip.QuestPage, LOR-1468): the quest's page goes, nothing is recorded.
  QUEST_ACCEPTED = function(a, b)
    local id = b or a
    if type(id) ~= "number" then return end
    turnedIn[id] = nil
    ns.Strip.QuestPage(1, id)
  end,
  QUEST_TURNED_IN = function(id)
    if type(id) ~= "number" then return end
    turnedIn[id] = try(GetTime) or 0
    ns.Strip.QuestPage(2, id)
  end,
  QUEST_REMOVED = function(id)
    if type(id) ~= "number" then return end
    later(1, function() if not turnedIn[id] then ns.Strip.QuestPage(3, id) end end)
  end }

function P2.showRecapToast(tier)
  tier = tonumber(tier) or 60
  P2.pendingToastTier = nil
  if char then P2.markToastSeen(char, tier) end
  local f = _G.LoreForeverRecapToast
  local T = ns.Theme
  if not f then
    f = CreateFrame("Button", "LoreForeverRecapToast", UIParent, T and T.BACKDROP_TEMPLATE or nil)
    f:SetSize(420, 84)
    f:SetPoint("TOP", UIParent, "TOP", 0, -90)
    f:SetFrameStrata("DIALOG")
    if T and T.Backdrop then T.Backdrop(f, "popup") end
    if f.SetBackdropColor and T and T.color and T.color.toast then
      f:SetBackdropColor(T.rgba(T.color.toast))
    end
    local crest = CreateFrame("Frame", nil, f, T and T.BACKDROP_TEMPLATE or nil)
    crest:SetSize(46, 46)
    crest:SetPoint("LEFT", 14, 0)
    if T and T.Backdrop then T.Backdrop(crest, "dock") end
    if T and T.Fill and T.color and T.color.window then
      local crestBg = T.Fill(crest:CreateTexture(nil, "BACKGROUND"), "window")
      crestBg:SetPoint("TOPLEFT", 2, -2)
      crestBg:SetPoint("BOTTOMRIGHT", -2, 2)
    end
    local crestText = crest:CreateFontString(nil, "OVERLAY", T.font.large)
    crestText:SetAllPoints()
    crestText:SetJustifyH("CENTER")
    if T.color and T.color.gold then crestText:SetTextColor(T.rgba(T.color.gold)) end
    f.crest, f.crestText = crest, crestText

    local x = CreateFrame("Button", "LoreForeverRecapToastClose", f)
    x:SetSize(20, 20)
    x:SetPoint("TOPRIGHT", -6, -6)
    local xt = x:CreateFontString(nil, "OVERLAY", T.font.small)
    xt:SetAllPoints()
    xt:SetText("×")
    if T.Muted then T.Muted(xt) end
    x:SetScript("OnClick", function() f:Hide() end)
    f.close = x

    local cta = T.Button(f, L["See Full Recap"], "primary")
    cta:SetHeight(22)
    cta:SetPoint("BOTTOMRIGHT", -12, 10)
    f.cta = cta

    local title = f:CreateFontString(nil, "OVERLAY", T.font.control)
    title:SetPoint("TOPLEFT", crest, "TOPRIGHT", 12, 2)
    title:SetPoint("RIGHT", x, "LEFT", -6, 0)
    title:SetJustifyH("LEFT")
    if title.SetWordWrap then title:SetWordWrap(false) end
    f.title = title

    local stats = f:CreateFontString(nil, "OVERLAY", T.font.small)
    stats:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6)
    stats:SetPoint("RIGHT", cta, "LEFT", -10, 0)
    stats:SetJustifyH("LEFT")
    if stats.SetWordWrap then stats:SetWordWrap(false) end
    if T and T.Muted then T.Muted(stats) end
    f.stats = stats

    local function openRecap()
      f:Hide()
      if Journey.PictureBookOn() then
        Journey.WebRecap()
      elseif ns.JourneyRecord and ns.JourneyRecord.Copy then
        ns.JourneyRecord.Copy()
      end
    end
    cta:SetScript("OnClick", openRecap)
    f:SetScript("OnClick", openRecap)
  end
  local is60 = tier >= 60
  f:SetSize(420, is60 and 84 or 72)
  if f.SetBackdropBorderColor and T and T.color then
    f:SetBackdropBorderColor(T.rgba(is60 and T.color.gold or T.color.rim))
  end
  if f.crest and f.crest.SetBackdropBorderColor and T and T.color then
    f.crest:SetBackdropBorderColor(T.rgba(is60 and T.color.gold or T.color.rim))
  end
  if f.crestText then f.crestText:SetText(tostring(tier)) end
  local heading = is60 and L["Level 60! Your Journey Recap is ready"]
    or (tier == 40 and L["Chapter III · Level 40"] or L["Chapter II · Level 20"])
  if f.title then
    f.title:ClearAllPoints()
    f.title:SetPoint("TOPLEFT", f.crest, "TOPRIGHT", 12, is60 and 2 or 0)
    f.title:SetPoint("RIGHT", f.close, "LEFT", -6, 0)
    f.title:SetText(GOLD .. heading .. "|r")
  end
  local summary = P2.recapStatsText and P2.recapStatsText(char, is60 and 3 or 2) or ""
  if summary == "" then
    summary = is60 and L["Your chronicle is waiting"] or L["Your journey continues"]
  end
  if f.stats then f.stats:SetText(summary) end
  if f.cta then
    f.cta:SetText(L["See Full Recap"])
    local bw = T and T.TextWidth and T.TextWidth(f.cta:GetFontString())
    f.cta:SetWidth(math.max(110, math.floor((bw or 90) + 22)))
  end
  f.toastToken = (f.toastToken or 0) + 1
  local tok = f.toastToken
  if f.Show then f:Show() end
  C_Timer.After(14, function()
    if f and f.toastToken == tok and f.IsShown and f:IsShown() then f:Hide() end
  end)
end

-- /lf recap & Journey tab button: print a quick summary and direct link to loreforeverwow.com/u/me/recap.
function Journey.WebRecap()
  if not char then
    say(L["There's no journey record for this character yet."])
    return
  end
  local JR = ns.JourneyRecord
  local n = JR and JR.Numbers and JR.Numbers(char) or {}
  local steps = JR and JR.Steps and JR.Steps(n.yards or 0) or 0
  local quests = #(type(char.completed) == "table" and char.completed or {})
  local lv = tonumber(char.level) or 0
  local title = lv >= 60 and L["Level 60 Journey Recap"] or string.format(L["Your Journey So Far (Level %d)"], lv)
  say(GOLD .. title .. "|r: " .. string.format(L["%d quests, %d steps walked, %d foes slain, %d deaths."],
    quests, steps, tonumber(n.slain) or 0, tonumber(n.deaths) or 0))
  if Journey.PictureBookOn() then
    local url = "https://loreforeverwow.com/u/me/recap"
    local ckey = Journey.CharKey and Journey.CharKey()
    if type(ckey) == "string" and ckey ~= "" and ckey:sub(1, 2) ~= "?-" then
      url = url .. "?c=" .. ckey:gsub("([^%w%-_%.~])", function(c)
        return string.format("%%%02X", string.byte(c))
      end)
    end
    say(L["Open your Journey Recap at loreforeverwow.com/u/me/recap (synced automatically by Willo)."])
    if JR and JR.CopyURL then JR.CopyURL(url, title) end
  else
    say(L["See your Journey Recap at loreforeverwow.com/u/me/recap (or copy your record below and paste it at loreforeverwow.com/account)."])
    if JR and JR.Copy then JR.Copy() end
  end
end

local frame = CreateFrame("Frame")
for event in pairs(handlers) do
  pcall(frame.RegisterEvent, frame, event)
end
frame:SetScript("OnEvent", function(_, event, ...)
  if not (LoreForeverDB and LoreForeverDB.texts) then return end   -- before login
  if not (char and Journey.On()) then
    local h = ALWAYS[event]
    if h then ns.Guard(h == true and handlers[event] or h, ...) end
    return
  end
  local h = handlers[event]
  if h then ns.Guard(h, ...) end   -- a broken handler is kept for /lore errors (Errors.lua)
end)
