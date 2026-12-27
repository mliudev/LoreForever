-- The Found bookmark (v2 "Your Chronicle", slice 3, picture cards in the look's V2): the pages this character has
-- found, by chapter, in place of the Library. The left page lists the chapters (where you are first, then the zones
-- in the order you reached them, then "Of Azeroth" for the world's own stories), each with a found meter and a seal
-- once it's earned; the page over the conversation shows a chapter's pages as picture cards, a row for each kind of
-- page ("Places 14 of 21"). A card is the kind's icon: a green ring while the page is new, a green dot once heard, a
-- wax drop when a passage on it is sealed; one not found yet is blank (a dashed edge), so nothing is spoiled. A name
-- shows in the tooltip (and the line at the foot) on hover. Search reads only found pages, in every chapter.
-- Everywhere, above the chapters, is every page you've found. Filters in labelled rows (Kind, Pages, Story, and Rarity
-- for items) and a sort narrow what shows. Click opens a page, Shift-click adds it to the playlist, right-click gives
-- options.
-- The chapters are worked out the first time Found opens, not at login.

local _, ns = ...
local Book = {}
ns.Book = Book
local L, T = ns.L, ns.Theme

local AZEROTH, NEW, SEARCH, ALL = "*azeroth", "*new", "*search", "*all"
Book.ALL = ALL
-- Chapters that aren't zones: a storyline's quests you've found (Road.lua), { [ck] = { name, keys } }. Only found
-- pages are in them, and their counts never say how many the storyline has. NONE: an empty page (no storylines yet).
Book.extra = {}
Book.NONE = "*none"
local KIND = { zone = "places", city = "places", dungeon = "places", subzone = "places", npc = "people",
  item = "items", quest = "quests", topic = "topics" }
local KIND_ORDER = { places = 1, people = 2, items = 3, quests = 4, topics = 5 }
local function isPlainList(ck)
  return ck == NEW or ck == SEARCH or ck == ALL or Book.extra[ck] or ck == Book.NONE
end

local function effectivePages(ck)
  local p = Book.pages or "all"
  if isPlainList(ck) and (p == "found" or p == "blank") then return "all" end
  return p
end
Book.EffectivePages = effectivePages

function Book.View()
  local s = LoreForeverDB and LoreForeverDB.settings
  return (s and s.foundView == "grid") and "grid" or "cards"
end

function Book.SetView(view)
  local v = view == "grid" and "grid" or "cards"
  local was = Book.View()
  if type(LoreForeverDB) ~= "table" then LoreForeverDB = {} end
  if type(LoreForeverDB.settings) ~= "table" then LoreForeverDB.settings = {} end
  LoreForeverDB.settings.foundView = v
  if was == v then return end
  if Book.ResetScroll then Book.ResetScroll() end
  Book.RefreshPage()
end

local KIND_VALUES = { "all", "places", "people", "quests", "items", "topics" }
local RARITY_CYCLE = { "any", "2", "3", "4" }
local SORTS = { "found", "name", "rarity" }   -- (Rarity for items only, last)
local function chipLabel(group, v)
  if group == "kind" then
    return ({ all = L["All"], places = L["Places"], people = L["People"], quests = L["Quests"], items = L["Items"],
      topics = L["Lore"] })[v]
  elseif group == "pages" then
    return ({ all = L["All"], found = L["Found"], blank = L["Not yet"], new = L["New"] })[v]
  elseif group == "story" then
    return ({ any = L["Any"], rec = L["Can listen"], heard = L["Heard"], unheard = L["Not heard"] })[v]
  elseif group == "rarity" then
    return ({ any = L["Rarity"], ["2"] = L["Uncommon+"], ["3"] = L["Rare+"], ["4"] = L["Epic"] })[v]
  end
  return ({ rarity = L["Rarity"], name = L["Name"], found = L["Order found"] })[v]
end
local GAP, PAD, ROW_H = 6, 16, 32
local HEAD_H, SECTION_GAP, EDGE = 22, 10, 3   -- a kind's heading, the space after its cards, room for a ring
local function tileSize() return (ns.Appearance and ns.Appearance.ClassicParchment and ns.Appearance.ClassicParchment()) and 36 or 40 end
local function tileBuffer() return tileSize() + GAP end   -- one row above and below the viewport
local FALLBACK_VIEW_H = 350                    -- viewport fallback before ScrollFrame height resolves
local function resolvedPaneWidth()
  local w = Book.frame and tonumber((Book.frame:GetWidth()))
  if w and w > 0 then return w end
  local uw = ns.UI and ns.UI.frame and tonumber((ns.UI.frame:GetWidth()))
  return (uw and uw > 0) and math.max(240, uw - (ns.UI.CHAT_X - 4) - ns.UI.BOOK_R) or nil
end
local function paneWidth() return resolvedPaneWidth() or 480 end
local function scrollWidth()
  local pw = Book.frame and tonumber((Book.frame:GetWidth()))
  if pw then return math.max(200, (pw > 0 and pw or paneWidth()) - PAD - 30) end
  local w = Book.scroll and tonumber((Book.scroll:GetWidth()))
  return (w and w > 0) and w or math.max(200, paneWidth() - PAD - 30)
end
local function chipsWidth()
  local pw = Book.frame and tonumber((Book.frame:GetWidth()))
  if pw then return math.max(240, (pw > 0 and pw or paneWidth()) - 2 * PAD) end
  local w = Book.chips and tonumber((Book.chips:GetWidth()))
  return (w and w > 0) and math.max(240, w) or math.max(240, paneWidth() - 2 * PAD)
end
local function widthDrifted()
  local nextCw = math.max(Book.storyMode and 200 or (tileSize() + 2 * EDGE), scrollWidth() - 4)
  local prevCw = Book.storyMode and Book.storyWidth or (Book.layout and Book.layout.width)
  if not prevCw or math.abs(nextCw - prevCw) >= 1 then return true end
  return not Book.storyMode and (not Book._chipsWidth or math.abs(chipsWidth() - Book._chipsWidth) >= 1)
end
local SEARCH_CAP = 200   -- tiles a search shows at most
-- The card's picture for each kind of page (Theme.lua's T.KIND_ICON): a topic is a book.
local TILE_KIND = { places = "place", people = "person", items = "item", quests = "quest", topics = "storyline" }

-- Parchment inks (as on a story's page): the book's own (Theme.lua).
local INK, ACCENT, NOTE = T.color.ink, T.color.inkAccent, T.color.inkNote
local COUNT_INK = T.color.inkCount or { 0.231, 0.125, 0.055, 1 }
local CHIP, CHIP_ON = T.color.chipFill, T.color.chipOn

local function esc(s) return (tostring(s or ""):gsub("|", "||")) end
local function entries() return ns.DB and ns.DB.entries or {} end
local function zones() return ns.DB and ns.DB.zones or {} end
local function try(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, a, b = pcall(fn, ...)
  if ok then return a, b end
end
local function ink(fs, c)
  fs:SetTextColor(c[1], c[2], c[3], 1)
  if fs.SetShadowColor then fs:SetShadowColor(0, 0, 0, 0) end
  fs:SetJustifyH("LEFT")
  return fs
end

-- The game's item colours (grey poor, green uncommon, blue rare, purple epic, orange legendary, artifact, heirloom),
-- darkened so each reads on parchment: 4.5:1 or better against the page's darker patches (measured on the render; Page.lua's
-- own set is only 3.3:1 for the grey and green). Still the hue players read rarity from. nil for a common item, or none.
local RARITY = { [0] = { 0.25, 0.24, 0.22 }, [2] = { 0.02, 0.27, 0.02 }, [3] = { 0.00, 0.22, 0.52 },
  [4] = { 0.36, 0.08, 0.54 }, [5] = { 0.44, 0.16, 0.00 }, [6] = { 0.34, 0.24, 0.03 }, [7] = { 0.00, 0.28, 0.40 } }
function Book.RarityInk(key)
  local q = key and ns.Collection.Quality(key)
  return q and RARITY[q] or nil
end

-- A page's name on parchment. An item in one of the game's rarity colours keeps that hue (players read rarity from it),
-- in a parchment-dark tone, and gets a thin dark shadow on top (Software Architect, 10/24). Anything else is
-- `fallback` (an ink), with no shadow.
function Book.NameInk(fs, key, fallback)
  local c = Book.RarityInk(key)
  local ink = c or fallback or INK
  fs:SetTextColor(ink[1], ink[2], ink[3], 1)
  if fs.SetShadowColor then
    fs:SetShadowColor(0.06, 0.03, 0, c and 0.8 or 0)
    if c and fs.SetShadowOffset then fs:SetShadowOffset(1, -1) end
  end
  return fs
end

local function kindLabel(kind)
  return ({ places = L["Places"], people = L["People"], items = L["Items"], quests = L["Quests"],
    topics = L["Of Azeroth"] })[kind] or ""
end
Book.KindLabel = kindLabel   -- the page kind's plural ("People"), for the new-page slip (Slip.lua)
-- A page not found yet says only what kind of page it is, and how pages like it are found.
local function blankLabel(kind)
  return ({ places = L["A place"], people = L["Someone"], items = L["An item"], quests = L["A quest"],
    topics = L["Of Azeroth"] })[kind] or ""
end
local function blankHint(kind)
  return ({ places = L["Travel there to find this page."], people = L["Meet them to find this page."],
    items = L["Loot it, or hover it anywhere, to find this page."], quests = L["Take the quest to find this page."],
    topics = L["It turns up as you play."] })[kind] or ""
end
Book.BlankHint = blankHint

-- Chapters ------------------------------------------------------------------------------------------------------

-- Quests for the other faction stay out of the totals, so every "41 of 98" can be reached.
local function reachable(e, mine)
  local f = e.t == "quest" and e.m and e.m.faction
  f = type(f) == "string" and f:lower() or nil
  return not (mine and (f == "alliance" or f == "horde") and f ~= mine)
end
-- So do quests only other classes or races take (m.cl, m.ra: the game's class and race files, lore.quest_who), so a
-- character can finish every count (LOR-1533: Zephras Isle's class quests). Unknown class or race: no limit.
local function listed(list, v)
  if type(list) ~= "table" or not v then return true end
  for _, x in ipairs(list) do if x == v then return true end end
  return false
end
local function forMe(e, class, race)
  local m = e.t == "quest" and e.m
  return not m or (listed(m.cl, class) and listed(m.ra, race))
end

local index   -- { db, chapters = { [chapter] = { keys } } }, built the first time Found opens
local bookRev = 0
local itemIdsByKey, itemIdsSource
local countCache, countIdx, countStore, countStamp = {}, nil, nil, nil
local chaptersCache, chaptersIdx, chaptersStore, chaptersStamp, chaptersHere, chaptersNew = nil, nil, nil, nil, nil, nil
local tilesCache, tilesIdx, tilesStore, tilesStamp = {}, nil, nil, nil

local function tableCount(t)
  local n = 0
  if type(t) == "table" then for _ in pairs(t) do n = n + 1 end end
  return n
end

function Book.Index()
  local db = ns.DB and ns.DB.entries
  local who = (ns.Journey and ns.Journey.CharKey and ns.Journey.CharKey()) or "?"
  local mine = try(UnitFactionGroup, "player")
  mine = type(mine) == "string" and mine:lower() or nil
  local _, class = try(UnitClass, "player")
  local _, race = try(UnitRace, "player")
  class, race = type(class) == "string" and class or nil, type(race) == "string" and race or nil
  if index and index.db == db and index.who == who and index.mine == mine and index.class == class and index.race == race then
    return index
  end
  local chapters, zs = {}, zones()
  -- A place page no name the game reports leads to (e.nf: a second page for one place, a place Forever's client
  -- doesn't name) can't be found by travelling, so it stays out of the totals and the zone's places seal until found
  -- some other way (LOR-1482: a zone whose seal can never be finished).
  local have = (ns.Collection and ns.Collection.Store and (ns.Collection.Store() or {}).found) or {}
  for key, e in pairs(db or {}) do
    -- A page found anyway still counts: a quest our records call another class's, found before this version.
    if KIND[e.t] and reachable(e, mine) and (not e.nf or have[key]) and (forMe(e, class, race) or have[key]) then
      local ck = (e.t ~= "topic" and e.z and zs[e.z]) and e.z or AZEROTH
      local c = chapters[ck]
      if not c then c = { keys = {} }; chapters[ck] = c end
      c.keys[#c.keys + 1] = key
    end
  end
  index = { db = db, who = who, mine = mine, class = class, race = race, chapters = chapters }
  return index
end
-- Whether an entry is reachable for the current character (faction/class/race) or already found by them.
function Book.IsReachable(key, e)
  e = e or (key and entries()[key])
  if not (e and not e.hide) then return false end
  if e.t ~= "quest" then return true end
  local have = (ns.Collection and ns.Collection.Store and (ns.Collection.Store() or {}).found) or {}
  if key and have[key] then return true end
  local mine = try(UnitFactionGroup, "player")
  mine = type(mine) == "string" and mine:lower() or nil
  local _, class = try(UnitClass, "player")
  local _, race = try(UnitRace, "player")
  class, race = type(class) == "string" and class or nil, type(race) == "string" and race or nil
  return reachable(e, mine) and forMe(e, class, race)
end

-- Build the index again on next use (Collection.Find, when a page the counts left out is found).
function Book.Forget()
  index = nil
  itemIdsByKey, itemIdsSource = nil, nil
  if ns.BookLinks and ns.BookLinks.Forget then ns.BookLinks.Forget() end
  bookRev = bookRev + 1
end

function Book.DataStamp()
  local idx = Book.Index()
  local C, V = ns.Collection, ns.Voice
  local store = C and C.Store and C.Store() or nil
  local who = (ns.Journey and ns.Journey.CharKey and ns.Journey.CharKey()) or "?"
  local heardAll = type(LoreForeverDB) == "table" and LoreForeverDB.heard or nil
  local heardTbl = type(heardAll) == "table" and heardAll[who] or nil
  local cRev = C and C.Revision and C.Revision() or 0
  local hRev = V and V.HeardRevision and V.HeardRevision() or 0
  local vRev = V and V.Revision and V.Revision() or 0
  local fN = tableCount(store and store.found)
  local hN = tableCount(heardTbl)
  local sp = LoreForeverDB and LoreForeverDB.settings and LoreForeverDB.settings.showSpoilers and 1 or 0
  local loc = ns.readingLocale or ""
  return idx, store, table.concat({ bookRev, cRev, hRev, vRev, fN, hN, sp, loc, who }, "|")
end

local function found() local r = ns.Collection.Store(); return r and r.found or {} end
local function foundTime(s) return tonumber(type(s) == "string" and s:match("^(%d+)") or "") or 0 end
local function heard(key) return ns.Voice.Heard(key) end

function Book.ChapterName(ck)
  if ck == ALL then return L["Everywhere"] end
  if ck == AZEROTH then return L["Of Azeroth"] end
  if ck == NEW then return L["New pages"] end
  if ck == SEARCH then return L["Search"] end
  if ck == Book.NONE then return L["Storylines"] end
  if Book.extra[ck] then return Book.extra[ck].name end
  local z = zones()[ck]
  if z and z.n then return z.n end
  local dm = ns.DungeonMap and ns.DungeonMap.ForChapter and ns.DungeonMap.ForChapter(ck)
  return (dm and (L[dm.name] or dm.name)) or ck
end

-- One chapter's counts: { found, total, heard, first, kinds = { places = { found, total }, ... } }.
local function chapterKeys(ck)
  local idx = Book.Index()
  if ck ~= ALL then
    local c = idx.chapters[ck]
    return c and c.keys or {}
  end
  if not idx.all then
    local keys = {}
    for _, c in pairs(idx.chapters) do
      for _, k in ipairs(c.keys) do keys[#keys + 1] = k end
    end
    idx.all = keys
  end
  return idx.all
end

function Book.Count(ck, stampIdx, stampStore, stampStr)
  if ck == nil then return { found = 0, total = 0, heard = 0, kinds = {} } end
  local idx, store, stamp = stampIdx, stampStore, stampStr
  if not idx then idx, store, stamp = Book.DataStamp() end
  if countIdx ~= idx or countStore ~= store or countStamp ~= stamp then
    countCache, countIdx, countStore, countStamp = {}, idx, store, stamp
  end
  if countCache[ck] then return countCache[ck] end
  local db, have, out = entries(), store and store.found or {}, { found = 0, total = 0, heard = 0, kinds = {} }
  for _, k in ipairs(chapterKeys(ck)) do
    local e = db[k]
    local kind = e and KIND[e.t]
    if kind then
      local kc = out.kinds[kind] or { found = 0, total = 0 }
      out.kinds[kind] = kc
      kc.total, out.total = kc.total + 1, out.total + 1
      local s = have[k]
      if s then
        kc.found, out.found = kc.found + 1, out.found + 1
        if heard(k) then out.heard = out.heard + 1 end
        local t = foundTime(s)
        if not out.first or t < out.first then out.first = t end
      end
    end
  end
  countCache[ck] = out
  return out
end

-- Which chapter a page belongs to, and the kind of card it is (its icon in Theme.lua).
function Book.ChapterOf(key)
  local e = entries()[key]
  return e and ((e.t ~= "topic" and e.z and zones()[e.z]) and e.z or AZEROTH) or nil
end
function Book.TileKind(t) return TILE_KIND[KIND[t]] end

-- A chapter of its own pages: a zone's, or Of Azeroth. Not Everywhere, New pages, a search or a storyline.
local function chapterOwn(ck)
  return ck == AZEROTH or (ck ~= nil and not Book.extra[ck] and zones()[ck] ~= nil)
end

-- What Play what's new plays on chapter `ck`: that chapter's new pages, every new page elsewhere (Mike's stream
-- 11/17, 21:00, on Alterac Mountains: "I said play what's new, but I was on the Alterac Mountains page. So I just
-- wanted to play the Alterac Mountains.").
function Book.NewHere(ck)
  local all = ns.Collection.NewKeys()
  if not chapterOwn(ck) then return all end
  local out = {}
  for _, k in ipairs(all) do
    if Book.ChapterOf(k) == ck then out[#out + 1] = k end
  end
  return out
end

-- "Westfall · People 9 of 20": where a page sits in your chronicle, for the new-page slip. nil for a page Found doesn't list.
function Book.Standing(key)
  local e = entries()[key]
  local kind = e and KIND[e.t]
  local ck = kind and Book.ChapterOf(key)
  if not ck then return nil end
  local n = Book.Count(ck)
  local kc = n.kinds[kind]
  local name = Book.ChapterName(ck)
  if not kc then return name end
  return name .. ns.Lang.Dotted(" · ") .. string.format(L["%s %d of %d"], kindLabel(kind), kc.found, kc.total)
end

-- Whether a passage on a found page is still sealed: it waits on a storyline you're on (what a card's wax drop says;
-- Page.lua shows the passage's seal the same way).
function Book.Sealed(key, done)
  local e = entries()[key]
  if not (e and e.sec and e.sec[1]) then return false end
  local s = LoreForeverDB and LoreForeverDB.settings
  if s and s.showSpoilers then return false end
  local engine = ns.UI.engine
  if not engine then return false end
  for _, sec in ipairs(e.sec) do
    if try(engine.Opens, engine, key, sec, done) == false then return true end
  end
  return false
end

local function hereChapter()
  local zone = ns.Context.Place().zone
  local zk = zone and ns.UI.engine and ns.UI.engine:ZoneKey(zone)
  return zk and Book.Index().chapters[zk] and zk or nil
end

-- The sidebar's rows: { ck, label, count, here }. Everywhere (every page you've found), where you are, then New pages
-- (when there are any), then the chapters you've found pages in, in the order you reached them, and Of Azeroth last.
function Book.Chapters()
  local idx, store, stamp = Book.DataStamp()
  local here = hereChapter()
  local new = ns.Collection.NewCount()
  if chaptersCache and chaptersIdx == idx and chaptersStore == store and chaptersStamp == stamp
      and chaptersHere == here and chaptersNew == new then
    return chaptersCache
  end
  local out, list = {}, {}
  local every = { found = 0, total = 0, heard = 0, kinds = {} }
  local function accum(n)
    if not n then return end
    every.found = every.found + n.found
    every.total = every.total + n.total
    every.heard = every.heard + n.heard
    if n.first and (not every.first or n.first < every.first) then every.first = n.first end
    for kind, kc in pairs(n.kinds) do
      local ek = every.kinds[kind]
      if not ek then ek = { found = 0, total = 0 }; every.kinds[kind] = ek end
      ek.found = ek.found + kc.found
      ek.total = ek.total + kc.total
    end
  end
  for ck in pairs(idx.chapters) do
    local n = Book.Count(ck, idx, store, stamp)
    accum(n)
    if ck ~= AZEROTH and ck ~= here and n.found > 0 then
      list[#list + 1] = { ck = ck, label = Book.ChapterName(ck), count = n }
    end
  end
  countCache[ALL] = every
  table.sort(list, function(a, b)
    if a.count.first ~= b.count.first then return a.count.first < b.count.first end
    return a.label < b.label
  end)
  if every.found > 0 then out[1] = { ck = ALL, label = L["Everywhere"], count = every } end
  local hereCount = here and Book.Count(here, idx, store, stamp) or nil
  if here and hereCount and hereCount.found > 0 then
    out[#out + 1] = { ck = here, label = Book.ChapterName(here), count = hereCount, here = true }
  end
  if new > 0 then out[#out + 1] = { ck = NEW, label = L["New pages"], new = new } end
  for _, row in ipairs(list) do out[#out + 1] = row end
  local az = Book.Count(AZEROTH, idx, store, stamp)
  if az.found > 0 then out[#out + 1] = { ck = AZEROTH, label = L["Of Azeroth"], count = az } end
  chaptersCache, chaptersIdx, chaptersStore, chaptersStamp, chaptersHere, chaptersNew = out, idx, store, stamp, here, new
  return out
end

-- A chapter's tiles, as filtered and sorted: { key, kind, found = true/nil }. `f` is the filters ({ kind, pages,
-- story, rarity, sort }, Found's own when nil; an empty table is everything). Everywhere, New pages, a search and a
-- storyline list only found pages: a blank page belongs to its zone's chapter.
function Book.Tiles(ck, f)
  f = f or Book.Filters()
  local kindF, pages, storyF = f.kind, f.pages or "all", f.story or "any"
  local rarity, sort = tonumber(f.rarity), f.sort or "found"
  local idx, store, stamp, tKey
  if ck ~= SEARCH then
    idx, store, stamp = Book.DataStamp()
    if tilesIdx ~= idx or tilesStore ~= store or tilesStamp ~= stamp then
      tilesCache, tilesIdx, tilesStore, tilesStamp = {}, idx, store, stamp
    end
    local extra = Book.extra[ck]
    local newN = (ck == NEW or pages == "new") and tableCount(store and store.new) or 0
    tKey = table.concat({ tostring(ck), tostring(kindF or ""), pages, storyF, tostring(rarity or ""), sort,
      tostring(extra or ""), tostring(newN) }, "\0")
    if tilesCache[tKey] then return tilesCache[tKey] end
  end
  local have, db, zs, out = found(), entries(), zones(), {}
  local Collection, UI = ns.Collection, ns.UI
  local keys
  if ck == NEW then
    keys = Collection.NewKeys()
  elseif ck == SEARCH then
    keys = {}
    local words = Book.search and Book.search.words or {}
    for k in pairs(have) do
      local e = db[k]
      local z = e and e.z and zs[e.z]
      if e and KIND[e.t] and UI.SearchMatch(words, e.n, e.en, z and z.n, e.al) then keys[#keys + 1] = k end
    end
  elseif Book.extra[ck] then
    keys = Book.extra[ck].keys
  else
    keys = chapterKeys(ck)
  end
  local blanks = ck ~= ALL and ck ~= NEW and ck ~= SEARCH and not Book.extra[ck]
  if not blanks and (pages == "found" or pages == "blank") then pages = "all" end   -- (no chip for them here)
  for _, k in ipairs(keys) do
    local e, s = db[k], have[k]
    local kind = e and KIND[e.t]
    local ok = kind and (not kindF or kindF == kind)
    if ok and not s then
      ok = blanks and (pages == "all" or pages == "blank") and storyF == "any" and not rarity
    elseif ok then
      if pages == "blank" then ok = false
      elseif pages == "new" then ok = Collection.IsNew(k) end
      if ok and storyF == "rec" then ok = UI.StoryAudio(k) and true or false
      elseif ok and storyF == "heard" then ok = heard(k)
      elseif ok and storyF == "unheard" then ok = not heard(k) end
      if ok and rarity then ok = (Collection.Quality(k) or 1) >= rarity end
    end
    if ok then out[#out + 1] = { key = k, kind = kind, found = s and true or nil, t = s and foundTime(s) or 0 } end
  end
  local q = {}
  if sort == "rarity" then
    for _, it in ipairs(out) do q[it.key] = it.found and Collection.Quality(it.key) or 1 end
  end
-- Normalize a title for Sort: Name so leading quotes, ellipses, and punctuation don't sort before A-Z.
local function sortNameKey(s)
  local folded = (ns.UI and ns.UI.Fold and ns.UI.Fold(s)) or tostring(s or ""):lower()
  local stripped = folded
  while true do
    local nextStr = stripped
      :gsub("^[%s%p]+", "")
      :gsub("^\226\128[\147\148\152\153\156\157\158\166]", "")
      :gsub("^\194[\171\187]", "")
    if nextStr == stripped then break end
    stripped = nextStr
  end
  if stripped ~= "" then return stripped end
  return folded
end

  table.sort(out, function(a, b)
    if (a.found or false) ~= (b.found or false) then return a.found or false end
    if not a.found then
      if a.kind ~= b.kind then return KIND_ORDER[a.kind] < KIND_ORDER[b.kind] end
      return a.key < b.key
    end
    if sort == "rarity" and q[a.key] ~= q[b.key] then return q[a.key] > q[b.key] end
    if sort ~= "name" and a.t ~= b.t then return a.t < b.t end
    local na, nb = db[a.key].n, db[b.key].n
    local ka, kb = sortNameKey(na), sortNameKey(nb)
    if ka ~= kb then return ka < kb end
    if na ~= nb then return na < nb end
    return a.key < b.key
  end)
  if ck == SEARCH and #out > SEARCH_CAP then
    for i = #out, SEARCH_CAP + 1, -1 do out[i] = nil end
  end
  if tKey then tilesCache[tKey] = out end
  return out
end

-- Found's filters now, as Book.Tiles reads them.
function Book.Filters()
  return { kind = Book.kind, pages = Book.pages, story = Book.story, rarity = Book.kind == "items" and Book.rarity or nil,
    sort = Book.sort }
end

-- The sidebar view ------------------------------------------------------------------------------------------------

local renderVisible
local layoutVersion = 0
local renderedVersion, renderedFirstRow, renderedLastRow, renderedFirstHead, renderedLastHead

local function clearRendered()
  Book.layout = nil
  renderedVersion, renderedFirstRow, renderedLastRow, renderedFirstHead, renderedLastHead = nil, nil, nil, nil, nil
end

local function scrollToTop()
  clearRendered()
  local sf = Book.scroll
  if sf and sf.SetVerticalScroll then sf:SetVerticalScroll(0) end
end
Book.ResetScroll = scrollToTop

local function clampScroll()
  local sf = Book.scroll
  if not sf then return end
  if sf.UpdateScrollChildRect then sf:UpdateScrollChildRect() end
  local cur = tonumber(sf.GetVerticalScroll and sf:GetVerticalScroll()) or 0
  local max = math.max(0, tonumber(sf.GetVerticalScrollRange and sf:GetVerticalScrollRange()) or 0)
  local clamped = math.max(0, math.min(max, cur))
  if clamped ~= cur and sf.SetVerticalScroll then sf:SetVerticalScroll(clamped) end
end

function Book.CreateSide(view)
  local UI = ns.UI
  local SIDE_W = UI.SIDE_W
  local sf = CreateFrame("ScrollFrame", "LoreForeverFoundScroll", view, "UIPanelScrollFrameTemplate")
  sf:SetPoint("TOPLEFT", 10, -92)   -- LOR-1762 2A: Search moved to right pane, giving Chapters full top-to-bottom room
  sf:SetPoint("BOTTOMRIGHT", view, "BOTTOMLEFT", SIDE_W - 26, UI.DOCK_H + 30)
  local content = CreateFrame("Frame", nil, sf)
  content:SetSize(SIDE_W - 40, 100)
  sf:SetScrollChild(content)
  T.PaperScroll(sf)
  Book.sideContent, Book.sideRows = content, {}
  local note = T.Ink(view:CreateFontString(nil, "OVERLAY", T.font.small), "inkNote")
  note:SetPoint("BOTTOMLEFT", 16, UI.DOCK_H + 8)
  note:SetWidth(SIDE_W - 40)
  note:SetJustifyH("LEFT")
  if note.SetWordWrap then note:SetWordWrap(true) end
  note:SetText(L["Click a chapter to see its pages."])
  Book.sideScroll, Book.sideNote = sf, note
  Book.ClearHint(view, sf, note)
end

-- A list's hint at the foot of its page: it wraps (to three or four lines in some languages) and the list ends above it,
-- so the hint never runs into the list's scroll-down arrow. Works from the list's own view being shown, once its text is
-- set (Found's and the Road's and Storylines' lists all use it).
function Book.ClearHint(view, sf, note)
  if note.SetWordWrap then note:SetWordWrap(true) end
  note:SetWidth(ns.UI.SIDE_W - 40)
  local function layout()
    local h = tonumber((note:GetStringHeight())) or 0
    if h < 14 then h = 14 end
    sf:SetPoint("BOTTOMRIGHT", view, "BOTTOMLEFT", ns.UI.SIDE_W - 26, ns.UI.DOCK_H + 8 + math.ceil(h) + 8)
  end
  sf.layoutHint = layout
  local setText = note.SetText   -- a new text (its length) moves the list's foot with it
  note.SetText = function(self, ...) setText(self, ...); layout() end
  layout()
  if view.HookScript then view:HookScript("OnShow", layout) end
end

-- A zone's row on the left page: its name and "found/total", a found meter under them, and a medallion for each
-- earned (gold: every place found; emerald with tick: every story heard, as Road.Seals counts them). The page you're on
-- is marked and first.
local function sideRow(i)
  local UI = ns.UI
  local row = Book.sideRows[i]
  if row then return row end
  row = UI.TextButton(Book.sideContent, UI.SIDE_W - 40, ROW_H, T.font.small, nil, true)
  row.text:ClearAllPoints()
  row.text:SetPoint("TOPLEFT", 6, -3)
  row.text:SetPoint("TOPRIGHT", -48, -3)
  row.text:SetJustifyV("TOP")
  if row.text.SetWordWrap then row.text:SetWordWrap(false) end
  local count = T.Ink(row:CreateFontString(nil, "OVERLAY", T.font.small), COUNT_INK)
  count:SetPoint("TOPRIGHT", -6, -3)
  count:SetJustifyH("RIGHT")
  row.count = count
  row.sel = T.SelectMark(row)
  row.mark = T.HereMark(row)
  local classicParchment = ns.Appearance and ns.Appearance.ClassicParchment and ns.Appearance.ClassicParchment()
  row.meter = T.Meter(row, "found")
  row.meter:SetHeight(classicParchment and 6 or 7)
  row.meter:SetPoint("BOTTOMLEFT", 6, 5)
  row.meter:SetPoint("BOTTOMRIGHT", -38, 5)
  row.gilt = T.Seal(row, "gilt", 13)   -- burnished antique gold medallion (every place found)
  row.gilt:SetPoint("BOTTOMRIGHT", -22, 3)
  row.wax = T.Seal(row, "heard", 13)   -- emerald medallion with tick (every story heard)
  row.wax:SetPoint("BOTTOMRIGHT", -4, 3)
  ns.Road.SealHover(row.gilt, row, "places")
  ns.Road.SealHover(row.wax, row, "stories")
  row.newBg = T.Area(row, "newMark", "ARTWORK")
  row.newBg:SetHeight(14)
  row.newBg:SetPoint("CENTER", count, "CENTER", 0, 0)
  row.newBg:Hide()
  row:SetScript("OnClick", function(self)
    if UI.ShowQueue then UI.ShowQueue(false, true) end
    if Book.search and Book.search:Active() then Book.search:Clear() end
    Book.chapter = self.ck
    Book.backTo = nil
    if Book.backButton then Book.backButton:Hide() end
    scrollToTop()
    if Book.frame and not Book.frame:IsShown() then Book.frame:Show() end
    ns.Page.Hide()
    Book.Refresh()
  end)
  row:SetScript("OnEnter", function(self)
    if not self.c then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(esc(self.label))
    T.Tip(string.format(L["%d of %d pages found"], self.c.found, self.c.total), "tipText")
    if self.c.heard > 0 then T.Tip(string.format(L["%d heard"], self.c.heard), "tipGood") end
    local s = self.seals
    if s then   -- the two seals, as the Road spells them out
      T.Tip(string.format(L["Every place found: %d of %d"], s.places.found, s.places.total),
        s.places.done and "tipGood" or "tipText")
      T.Tip(string.format(L["Every story heard: %d of %d"], s.stories.heard, s.stories.total),
        s.stories.done and "tipGood" or "tipText")
    end
    if self.here then T.Tip(L["You are here"], "tipDim") end
    GameTooltip:Show()
  end)
  row:SetScript("OnLeave", function() GameTooltip:Hide() end)
  Book.sideRows[i] = row
  return row
end

function Book.RefreshSide()
  if not Book.sideContent then return end
  local idx, store, stamp = Book.DataStamp()
  local here, newN = hereChapter(), ns.Collection.NewCount()
  local sig = table.concat({ tostring(idx), tostring(store), stamp, tostring(here or ""), newN }, "|")
  if Book.sideSig == sig and Book.sideRows and Book.sideRowsCount then
    for i = 1, Book.sideRowsCount do
      local row = Book.sideRows[i]
      T.ShowMark(row.sel, row.ck == Book.chapter)
      T.ShowMark(row.mark, row.here and row.ck ~= Book.chapter)
    end
    Book.UpdateBadge()
    return Book.sideCounts
  end
  if Book.sideScroll then Book.sideScroll.layoutHint() end
  local rows, y, counts = Book.Chapters(), 0, {}
  for i, it in ipairs(rows) do
    local row = sideRow(i)
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", 0, -y)
    row.ck, row.label, row.c, row.here = it.ck, it.label, it.count, it.here
    local h = ROW_H
    if it.new then
      h = 22
      row.seals = nil
      row.text:SetText(T.code.ink .. esc(it.label) .. "|r")
      row.count:SetText(it.new)
      row.count:SetTextColor(T.rgba(T.color.newMarkText))
      row.newBg:SetWidth(math.max(16, math.ceil((T.TextWidth(row.count) or 8) + 10)))
      row.newBg:Show()
      row.meter:Hide()
      row.gilt:Hide()
      row.wax:Hide()
    else
      local n = it.count
      counts[it.ck] = n
      local seals = ns.Road and try(ns.Road.Seals, it.ck, idx, store, stamp)   -- (Road.lua: the zone's gold and wax seals)
      row.seals = seals
      row.text:SetText(T.code.ink .. esc(it.label) .. "|r")
      row.count:SetText(n.found .. "/" .. n.total)
      row.count:SetTextColor(T.rgba(COUNT_INK))
      row.newBg:Hide()
      row.meter:Show()
      row.meter:SetProgress(n.found, n.total)
      row.gilt:SetShown(seals and seals.places.done or false)
      row.wax:SetShown(seals and seals.stories.done or false)
    end
    row:SetHeight(h)
    T.ShowMark(row.sel, it.ck == Book.chapter)
    T.ShowMark(row.mark, it.here and it.ck ~= Book.chapter)
    row:Show()
    y = y + h + 2
  end
  for i = #rows + 1, #Book.sideRows do Book.sideRows[i]:Hide() end
  Book.sideContent:SetHeight(math.max(10, y))
  Book.sideSig, Book.sideCounts, Book.sideRowsCount = sig, counts, #rows
  Book.UpdateBadge()
  return counts
end

-- The count of new pages on the Found bookmark: a gilt pill on the tab's top right corner (its own fill, so it reads
-- on the parchment and on the dark frame behind it).
function Book.UpdateBadge()
  local badge = Book.badge
  if not badge then return end
  local n = ns.Collection.NewCount()
  if ns.SetButtonNew then ns.SetButtonNew(n) end   -- the minimap book glows while there are new pages (Core.lua)
  badge:SetText(n > 0 and (n > 99 and "99+" or tostring(n)) or "")
  badge:SetShown(n > 0)
  if badge.bg then
    badge.bg:SetShown(n > 0)
    badge.bg:SetWidth(math.max(14, math.ceil((T.TextWidth(badge) or 6) + 8)))
  end
end

function Book.CreateBadge(tab)
  local bg = T.Area(tab, "newMark", "ARTWORK")
  bg:SetHeight(14)
  bg:SetPoint("TOPRIGHT", tab, "TOPRIGHT", 5, 8)
  bg:Hide()
  local fs = tab:CreateFontString(nil, "OVERLAY", T.font.label)
  fs:SetTextColor(T.rgba(T.color.newMarkText))
  fs:SetPoint("CENTER", bg, "CENTER", 0, 0)
  fs:Hide()
  fs.bg = bg
  Book.badge = fs
  Book.UpdateBadge()
end

-- The page over the conversation ------------------------------------------------------------------------------------

local function chip(parent, onClick)
  local b = ns.UI.TextButton(parent, 40, 20, T.font.label)
  local bg = b:CreateTexture(nil, "BACKGROUND")
  bg:SetPoint("TOPLEFT", 1, -1); bg:SetPoint("BOTTOMRIGHT", -1, 1)
  b.bg = bg
  T.AttachPlaque(b, "vellum", { bg = bg, studSize = 2 })
  b.text:SetJustifyH("CENTER")
  b.text:SetPoint("TOPLEFT", 6, -1)
  b.text:SetPoint("BOTTOMRIGHT", -6, 1)
  if b.text.SetWordWrap then b.text:SetWordWrap(false) end
  b:SetScript("OnClick", onClick)
  return b
end
local function setChip(b, label, on)
  b.text:SetText(label)
  b:SetWidth(math.max(38, math.floor((T.TextWidth(b.text) or 30) + 18)))
  T.StylePlaque(b, on and "wax" or "vellum", 2)
  local t = on and { 1, 0.93, 0.78 } or INK
  b.text:SetTextColor(t[1], t[2], t[3], 1)
  if b.text.SetShadowColor then b.text:SetShadowColor(0, 0, 0, 0) end
end

function Book.Create(f)
  local UI = ns.UI
  local p = CreateFrame("Frame", "LoreForeverFoundPage", f)
  p:SetPoint("TOPLEFT", UI.CHAT_X - 4, -60)
  p:SetPoint("BOTTOMRIGHT", -UI.BOOK_R, UI.DOCK_H)
  p:SetFrameLevel((f:GetFrameLevel() or 1) + 18)   -- a story's page opens over it (+20) and hides it; closing the story shows it again (Page.lua)
  p:EnableMouse(true)
  T.Parchment(p, "right")
  T.CoverChat(p)
  p:Hide()
  Book.frame = p
  Book.kind, Book.pages, Book.story, Book.rarity, Book.sort = nil, "all", "any", "any", "found"

  -- After a jump from another bookmark (a Road count, a page's storyline): "‹ Back to ..." at the top right, the
  -- sort to its left (Book.SetBackTo).
  local back = T.Button(p, "", "paper")
  back:SetHeight(22)
  back:SetPoint("TOPRIGHT", -8, -10)
  back:SetScript("OnClick", function() Book.GoBack() end)
  back:Hide()
  Book.backButton = back

  -- Storylines: "Listen to the story so far" over the list of its quests you've taken (Book.RefreshStoryline).
  Book.storyRows = {}

  -- Top-right [Cards | Grid] view toggle (LOR-1762 1A): persisted in LoreForeverDB.settings.foundView.
  local viewToggle = CreateFrame("Frame", nil, p)
  viewToggle:SetHeight(22)
  local function viewSeg(label, val, tip)
    local b = CreateFrame("Button", nil, viewToggle)
    b:SetHeight(22)
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetPoint("TOPLEFT", 1, -1); b.bg:SetPoint("BOTTOMRIGHT", -1, 1)
    T.AttachPlaque(b, "vellum", { bg = b.bg, noStuds = true })
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 0.95, 0.78, 0.25)
    local t = b:CreateFontString(nil, "OVERLAY", T.font.label)
    t:SetPoint("CENTER")
    if t.SetWordWrap then t:SetWordWrap(false) end
    if t.SetShadowColor then t:SetShadowColor(0, 0, 0, 0) end
    t:SetText(label)
    b.text = t
    b:SetWidth(math.max(42, math.ceil((T.TextWidth(t) or 30) + 14)))
    b:SetScript("OnClick", function() Book.SetView(val) end)
    b:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
      GameTooltip:AddLine(tip)
      GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return b
  end
  local viewCards = viewSeg(L["Cards"], "cards", L["Illustrated cards view"])
  local viewGrid = viewSeg(L["Grid"], "grid", L["Compact grid view"])
  local viewSep = T.Area(viewToggle, "inkRim", "ARTWORK")
  viewSep:SetSize(1, 22)
  viewCards:SetPoint("LEFT", viewToggle, "LEFT", 0, 0)
  viewSep:SetPoint("LEFT", viewCards, "RIGHT", 0, 0)
  viewGrid:SetPoint("LEFT", viewSep, "RIGHT", 0, 0)
  viewToggle:SetWidth((viewCards:GetWidth() or 46) + 1 + (viewGrid:GetWidth() or 42))
  viewToggle:SetPoint("TOPRIGHT", -8, -10)
  Book.viewToggle, Book.viewCards, Book.viewGrid = viewToggle, viewCards, viewGrid

  -- Sort: single compact cycle chip left of [Cards | Grid] (and left of Back when jumped from Road/Storyline).
  local sortButton = chip(p, function()
    local order = Book.kind == "items" and SORTS or { "found", "name" }
    local nextSort = order[1]
    for i, v in ipairs(order) do
      if v == Book.sort then nextSort = order[(i % #order) + 1]; break end
    end
    Book.sort = nextSort
    scrollToTop()
    Book.RefreshPage()
  end)
  sortButton:SetHeight(22)
  sortButton:SetPoint("TOPRIGHT", viewToggle, "TOPLEFT", -6, 0)
  sortButton:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:AddLine(L["Sort"])
    T.Tip(L["Click to change sort order"], "tipDim", true)
    GameTooltip:Show()
  end)
  sortButton:SetScript("OnLeave", function() GameTooltip:Hide() end)
  Book.sortButton = sortButton

  -- Lore Map › jump button (UC6): shown on dungeon chapters with Blizzard CASC maps.
  local loreMapButton = T.Button(p, L["Lore Map"] .. " \226\128\186", "paper")
  loreMapButton:SetHeight(22)
  loreMapButton:SetWidth(math.max(82, math.ceil((T.TextWidth(loreMapButton:GetFontString()) or 64) + 20)))
  loreMapButton:SetScript("OnClick", function()
    if Book.chapter and ns.DungeonMap and ns.DungeonMap.OpenChapter then
      ns.DungeonMap.OpenChapter(Book.chapter, {
        mode = "atlas",
        backTo = { tab = "found", label = L["Back to Found"] },
      })
    end
  end)
  loreMapButton:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:AddLine(L["Lore Map"])
    T.Tip(L["Open this dungeon's Lore Atlas in Road."], "tipDim", true)
    GameTooltip:Show()
  end)
  loreMapButton:SetScript("OnLeave", function() GameTooltip:Hide() end)
  loreMapButton:Hide()
  Book.loreMapButton = loreMapButton

  -- Play these / Play what's new: consolidated single play trigger on Row 1 right beside Search (LOR-1762 2A).
  local function playButton(label, tip, keysOf)
    local b = T.Button(Book.chips, label, "primary")
    b:SetHeight(22)
    local mark = b:CreateTexture(nil, "ARTWORK")
    mark:SetSize(12, 12)
    mark:SetPoint("LEFT", 9, 0)
    if T.HasTexture(T.ARROW) then
      mark:SetTexture(T.ARROW)
      if mark.SetDesaturated then mark:SetDesaturated(true) end
      mark:SetVertexColor(1.0, 0.847, 0.400, 1)
    else
      mark:SetColorTexture(1.0, 0.847, 0.400, 1)
      mark:SetSize(7, 7)
    end
    b.mark = mark
    local fs = b.GetFontString and b:GetFontString()
    if fs then
      fs:ClearAllPoints()
      fs:SetPoint("LEFT", mark, "RIGHT", 3, 0)
    end
    b:SetWidth(math.max(70, math.floor((T.TextWidth(fs) or 60) + 36)))
    b._idleLabel = label
    b._idleWidth = b:GetWidth()
    b._keysOf = keysOf
    if b.HookScript then
      b:HookScript("OnEnable", function()
        mark:SetAlpha(1)
        if b.stopMark then b.stopMark:SetAlpha(1) end
      end)
      b:HookScript("OnDisable", function()
        mark:SetAlpha(0.4)
        if b.stopMark then b.stopMark:SetAlpha(0.4) end
      end)
    end
    b:SetScript("OnClick", function(self)
      if self._isPlaying then
        ns.UI.StopAll(true)
      else
        Book.Play(keysOf())
      end
      Book.UpdateListen()
    end)
    b:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
      GameTooltip:AddLine(self._isPlaying and L["Stop narration"] or label)
      T.Tip(type(tip) == "function" and tip() or tip, "tipDim", true)
      GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return b
  end

  local title = ink(p:CreateFontString(nil, "OVERLAY", T.font.place), ACCENT)
  title:SetPoint("TOPLEFT", PAD, -12)
  title:SetPoint("RIGHT", Book.sortButton, "LEFT", -8, 0)
  if title.SetWordWrap then title:SetWordWrap(false) end
  Book.title = title
  local sub = ink(p:CreateFontString(nil, "OVERLAY", T.font.label), NOTE)
  sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
  sub:SetPoint("RIGHT", p, "RIGHT", -PAD, 0)
  Book.sub = sub

  -- Unified right-pane header strip (LOR-1762 2A):
  --   Row 1: Search box on left + single Play trigger on right
  --   Row 2: Single consolidated chip row (Kind chips + inline Unheard / New / Rarity toggles)
  local chips = CreateFrame("Frame", nil, p)
  chips:SetPoint("TOPLEFT", sub, "BOTTOMLEFT", 0, -8)
  chips:SetPoint("RIGHT", p, "RIGHT", -PAD, 0)
  chips:SetHeight(50)
  Book.chips = chips
  Book.filterChips = { kind = {} }
  for _, v in ipairs(KIND_VALUES) do
    Book.filterChips.kind[v] = chip(chips, function() Book.SetFilter("kind", v) end)
  end
  local filterSep = T.Area(chips, "inkRule", "ARTWORK")
  filterSep:SetSize(1, 14)
  Book.filterSep = filterSep
  Book.unheardChip = chip(chips, function()
    Book.SetFilter("story", Book.story == "any" and "unheard" or "any")
  end)
  local undiscChip = chip(chips, function()
    if effectivePages(Book.chapter) == "blank" then
      Book.pages = "all"
      Book.showUndiscovered = false
      scrollToTop()
      Book.RefreshPage()
    else
      local expanding = not Book.showUndiscovered
      Book.showUndiscovered = expanding
      Book.RefreshPage()
      if expanding and Book.scroll and Book.layout and (Book.layout.blankY or 0) > 0 then
        local sf = Book.scroll
        local top = tonumber((sf:GetVerticalScroll())) or 0
        local vh = tonumber((sf:GetHeight())) or FALLBACK_VIEW_H
        if vh <= 0 then vh = FALLBACK_VIEW_H end
        if Book.layout.blankY > top + vh - 40 then
          local range = math.max(0, tonumber((sf:GetVerticalScrollRange())) or 0)
          sf:SetVerticalScroll(math.min(range, math.max(0, Book.layout.blankY - 8)))
        end
      end
    end
  end)
  undiscChip.label = undiscChip.text
  undiscChip:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:AddLine((Book.showUndiscovered or effectivePages(Book.chapter) == "blank")
      and L["Hide undiscovered pages in this chapter."]
      or L["Show undiscovered pages in this chapter."])
    GameTooltip:Show()
  end)
  undiscChip:SetScript("OnLeave", function() GameTooltip:Hide() end)
  undiscChip:Hide()
  Book.undiscButton = undiscChip
  Book.newChip = chip(chips, function()
    Book.SetFilter("pages", effectivePages(Book.chapter) == "all" and "new" or "all")
  end)
  Book.rarityChip = chip(chips, function()
    local nextVal = RARITY_CYCLE[1]
    for i, v in ipairs(RARITY_CYCLE) do
      if v == Book.rarity then nextVal = RARITY_CYCLE[(i % #RARITY_CYCLE) + 1]; break end
    end
    Book.SetFilter("rarity", nextVal)
  end)

  Book.playThese = playButton(L["Play these"], L["Adds the found pages listed here to your playlist and plays them."],
    function() return Book.ListedKeys(), Book.ChapterName(Book.chapter) end)
  Book.playNew = playButton(L["Play what's new"], function()
      return chapterOwn(Book.chapter) and L["Adds this chapter's new pages to your playlist and plays them."]
        or L["Adds every new page to your playlist and plays them."]
    end,
    function()
      local ck = Book.chapter
      return Book.NewHere(ck), chapterOwn(ck) and Book.ChapterName(ck) or L["New pages"]
    end)
  Book.playStory = playButton(L["Listen to the story so far"],
    L["Adds the quests of it you've taken to your playlist, in the order you took them, and plays them."],
    function() return Book.StoryKeys(true), Book.ChapterName(Book.chapter) end)

  do
    local card = CreateFrame("Frame", nil, chips)
    card.bg = T.Area(card, "cardFill", "BACKGROUND")
    card.bg:SetAllPoints()
    card.edge = T.Outline(card, "inkRim")
    card.seal = T.Seal(card, "gilt", 18)
    card.seal:SetPoint("TOPLEFT", 10, -7)
    card.seal:SetFilled(true)
    local badge = CreateFrame("Frame", nil, card)
    badge:SetHeight(16)
    badge.bg = T.Area(badge, "gilt", "BACKGROUND")
    badge.bg:SetAllPoints()
    badge.edge = T.Outline(badge, "inkRim")
    local bt = ink(badge:CreateFontString(nil, "OVERLAY", T.font.small), T.color.newMarkText or INK)
    bt:SetPoint("CENTER", 0, 0)
    if bt.SetWordWrap then bt:SetWordWrap(false) end
    bt:SetText(L["Completed"])
    badge:SetWidth(math.max(58, math.ceil((T.TextWidth(bt) or 48) + 12)))
    badge:SetPoint("LEFT", card.seal, "RIGHT", 6, 0)
    badge.text = bt
    card.badge = badge
    card.pill = UI.RowPill(card)
    card.pill:SetPoint("TOPRIGHT", -8, -6)
    card.heading = ink(card:CreateFontString(nil, "OVERLAY", T.font.label), ACCENT)
    if card.heading.SetWordWrap then card.heading:SetWordWrap(false) end
    card.body = ink(card:CreateFontString(nil, "OVERLAY", T.font.small), INK)
    if card.body.SetWordWrap then card.body:SetWordWrap(true) end
    if card.body.SetSpacing then card.body:SetSpacing(2) end
    card.body:SetJustifyV("TOP")
    card:Hide()
    Book.storyRecapCard = card
  end

  local sf = CreateFrame("ScrollFrame", "LoreForeverFoundPageScroll", p, "UIPanelScrollFrameTemplate")
  sf:SetPoint("TOPLEFT", chips, "BOTTOMLEFT", 0, -8)
  sf:SetPoint("BOTTOMRIGHT", -30, 30)   -- clear of the window's resize corner and the line at the foot
  local content = CreateFrame("Frame", nil, sf)
  content:SetSize(300, 100)
  sf:SetScrollChild(content)
  T.PaperScroll(sf)

  -- Right-pane Search (LOR-1762 2A): sits directly above the list it filters. Reads only found pages.
  local search = UI.SearchBox(chips, 210, function(words)
    if #words > 0 then
      if UI.ShowQueue then UI.ShowQueue(false, true) end
      if Book.chapter ~= SEARCH then Book.beforeSearch = Book.chapter end
      Book.chapter = SEARCH
      scrollToTop()
      if Book.frame and not Book.frame:IsShown() then Book.frame:Show() end
    elseif Book.chapter == SEARCH then
      Book.chapter = Book.beforeSearch
    end
    Book.Refresh()
  end, sf, true)
  search:SetPoint("TOPLEFT", chips, "TOPLEFT", 0, 0)
  Book.search = search
  -- Bounded pools of reusable tile/card frames and header FontStrings for the visible viewport + buffer (not 1:1 with Book.listed).
  Book.scroll, Book.content, Book.tiles, Book.heads = sf, content, {}, {}
  Book.cards, Book.blankTiles = {}, {}
  if sf.EnableMouseWheel then sf:EnableMouseWheel(true) end
  sf:SetScript("OnMouseWheel", function(self, delta)
    local cur = tonumber((self:GetVerticalScroll())) or 0
    local max = math.max(0, tonumber((self:GetVerticalScrollRange())) or 0)
    local step = (Book.layout and Book.layout.mode == "cards" and ns.BookCards)
      and ns.BookCards.CARD_STEP or (2 * (tileSize() + GAP))
    self:SetVerticalScroll(math.max(0, math.min(max, cur - (tonumber(delta) or 0) * step)))
  end)
  sf:HookScript("OnVerticalScroll", function()
    if Book.layout and Book.layout.mode == "cards" and ns.BookCards then ns.BookCards.Render()
    elseif renderVisible then renderVisible() end
  end)
  sf:HookScript("OnSizeChanged", function()
    if not (Book.frame and Book.frame:IsShown()) then return end
    if Book._sizing then Book._resizePending = true; return end
    if not Book.storyMode and not Book.layout then return end
    if widthDrifted() then return Book.RefreshPage() end
    if Book.storyMode then return end
    if Book.layout.mode == "cards" and ns.BookCards then ns.BookCards.Render()
    elseif renderVisible then renderVisible() end
  end)
  -- The line at the foot of the page: how to read the cards, and the name of the card under the mouse.
  local foot = ink(p:CreateFontString(nil, "OVERLAY", T.font.label), NOTE)
  foot:SetPoint("BOTTOMLEFT", PAD, 10)
  foot:SetPoint("RIGHT", p, "RIGHT", -14, 0)
  if foot.SetWordWrap then foot:SetWordWrap(false) end
  foot:SetText(L["Hover a page for its name. A blank page is still out there."])
  Book.foot = foot
  local empty = ink(content:CreateFontString(nil, "OVERLAY", T.font.body), NOTE)
  empty:SetPoint("TOPLEFT", 0, -4)
  if empty.SetWordWrap then empty:SetWordWrap(true) end
  empty:Hide()
  Book.empty = empty

  p:SetScript("OnSizeChanged", function(self) if self:IsShown() then Book.RefreshPage() end end)
  -- One page over the conversation at a time; a story's page may open over this one.
  p:HookScript("OnShow", function()
    if UI.journeyPage then UI.journeyPage:Hide() end
    if UI.historyFrame then UI.historyFrame:Hide() end
  end)
  p:HookScript("OnHide", function()
    if Book.menu then Book.menu:Hide() end
    for _, b in ipairs(Book.tiles or {}) do if b.figure then b:SetFigure(nil) end end
    if ns.BookCards then ns.BookCards.ReleaseFigures() end
  end)
  -- Journey and History open over it; closing them comes back to it while the Found tab is picked.
  for _, other in ipairs({ UI.journeyPage, UI.historyFrame }) do
    if other then
      other:HookScript("OnShow", function() p:Hide() end)
      other:HookScript("OnHide", function() Book.RestorePage() end)
    end
  end
  ns.Collection.OnFound(function() Book.Changed() end)
  return p
end

-- A page's options (right-click on a tile or the new-page slip): open it, listen, add to or take out of the playlist,
-- then `extra` ({ label, fn } rows), and ask about it in Here. On UIParent in the dialog layer, so it works with the panel closed too.
function Book.PageMenu(anchor, key, via, extra)
  local UI = ns.UI
  local m = Book.menu
  if not m then
    m = T.Backdrop(CreateFrame("Frame", nil, UIParent, T.BACKDROP_TEMPLATE), "popup")
    m:SetFrameStrata("DIALOG")
    m:SetSize(190, 6 * 22 + 12)
    m.items = {}
    for i = 1, 6 do
      local b = UI.TextButton(m, 178, 22, T.font.small)
      b:SetPoint("TOPLEFT", 6, -6 - (i - 1) * 22)
      if b.text.SetWordWrap then b.text:SetWordWrap(false) end
      b:SetScript("OnClick", function(self) m:Hide(); if self.run then self.run() end end)
      m.items[i] = b
    end
    m:SetScript("OnUpdate", function(self, dt)
      if self.IsMouseOver and self:IsMouseOver() then self.away = 0 return end
      self.away = (self.away or 0) + (dt or 0)
      if self.away > 1.5 then self:Hide() end
    end)
    Book.menu = m
  end
  local list = {}
  list[#list + 1] = { L["Open the page"], function() ns.Page.Show(key, via) end }
  if UI.StoryAudio(key) then list[#list + 1] = { L["Listen"], function() UI.PlayEntry(key) end } end
  if UI.CanQueue(key) then
    local action = UI.QueueAction(key)
    list[#list + 1] = { action == "add" and L["Add to playlist"] or (action == "stop" and L["Stop narration"])
      or L["Remove from playlist"], function() UI.DoQueueAction(key) end }
  end
  for _, it in ipairs(extra or {}) do list[#list + 1] = it end
  list[#list + 1] = { L["Ask about it in Here"], function() UI.AskInHere(key) end }
  for i, b in ipairs(m.items) do
    local it = list[i]
    b:SetShown(it ~= nil)
    if it then b.text:SetText(it[1]); b.run = it[2] end
  end
  m:SetHeight(#list * 22 + 12)
  m:ClearAllPoints()
  m:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 8, 4)
  m.away = 0
  m:Show()
end

-- The line at the foot of the page: how to read the cards, or (the mouse over a found one) its name, as the tooltip
-- gives it but at once and in the rarity colour (an item's, on parchment: Book.NameInk keeps it readable).
local function footHint(key)
  local foot = Book.foot
  if not foot then return end
  local e = key and entries()[key]
  if e then
    foot:SetText(esc(e.n) .. ns.Lang.Dotted(" · ") .. esc(ns.Page.KindLabel(e.t)))
    Book.NameInk(foot, key, INK)
  else
    -- (a storyline's list has no blank pages)
    local storyline = Book.extra[Book.chapter] or Book.chapter == Book.NONE
    local idle = Book.View() == "cards"
      and L["Click a card to open its page. Right-click for options."]
      or L["Hover a page for its name. A blank page is still out there."]
    foot:SetText(storyline and "" or idle)
    Book.NameInk(foot, nil, NOTE)
  end
end
Book.FootHint = footHint

-- Shared hover tooltip for Grid tiles, Illustrated Codex Cards, and Storyline rows (LOR-1762 5A).
function Book.ShowEntryTooltip(owner, key, kind, isFound, isSealed)
  if ns.BookLinks and ns.BookLinks.ShowTooltip then
    return ns.BookLinks.ShowTooltip(owner, key, kind, isFound, isSealed)
  end
  GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
  if not isFound then
    GameTooltip:AddLine(L["Not found yet"])
    T.Tip(blankHint(kind), "tipDim", true)
  else
    local e = key and entries()[key]
    if not e then return end
    GameTooltip:AddLine(esc(e.n))
    T.Tip(ns.Page.KindLabel(e.t), "tipText")
    T.Tip(L["Click: open its page. Shift-click: add to your playlist. Right-click: options."], "tipDim", true)
  end
  GameTooltip:Show()
end

-- Real Blizzard icon for a discovered item entry, or nil (caller falls back to TILE_KIND.items).
local UNKNOWN_ITEM_ICON_ID = 134400   -- Interface\Icons\INV_Misc_QuestionMark
local function itemIdForKey(key)
  local idx = ns.DB and ns.DB.index and ns.DB.index.itemId
  if not idx then return nil end
  if itemIdsSource ~= idx then
    itemIdsSource = idx
    itemIdsByKey = {}
    for id, k in pairs(idx) do
      local nid = tonumber(id)
      if nid and nid > 0 and type(k) == "string" then
        local prev = itemIdsByKey[k]
        if not prev or nid < prev then itemIdsByKey[k] = nid end
      end
    end
  end
  return itemIdsByKey[key]
end

function Book.ItemIcon(key)
  local e = key and entries()[key]
  if not (e and e.t == "item") then return nil end
  local id = (e.m and tonumber(e.m.id)) or itemIdForKey(key)
  if not id or id <= 0 then return nil end
  local icon
  local I = _G.C_Item
  if I and type(I.GetItemIconByID) == "function" then icon = try(I.GetItemIconByID, id) end
  if not icon and type(_G.GetItemIcon) == "function" then icon = try(_G.GetItemIcon, id) end
  if not icon then
    local fn = (I and I.GetItemInfoInstant) or _G.GetItemInfoInstant
    if type(fn) == "function" then
      local ok, _, _, _, _, tex = pcall(fn, id)
      if ok then icon = tex end
    end
  end
  if type(icon) == "number" and icon > 0 and icon ~= UNKNOWN_ITEM_ICON_ID then return icon end
  if type(icon) == "string" and icon ~= "" then return icon end
  return nil
end

-- A card: the kind's picture, in the state of its page. Click opens the page, Shift-click adds it to the playlist,
-- right-click gives options; hovering names it. A card for a page not found yet is blank, and only says what kind of
-- page it is and how it is found.
local function makeTile(i)
  local UI = ns.UI
  local tSize = tileSize()
  local b = T.Tile(Book.content, "place")
  b:SetSize(tSize, tSize)
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  -- In your playlist: a small oxblood square, edged light, at the top left (a ring, a dot, a drop and a dashed edge
  -- say the rest). Oxblood: your picks (the palette of 11/3).
  -- (On the card's top frame: a person's figure is a frame of its own and draws over the card's textures.)
  b.queuedRim = b.over:CreateTexture(nil, "OVERLAY", nil, 1)
  b.queuedRim:SetSize(9, 9)
  b.queuedRim:SetPoint("TOPLEFT", 2, -2)
  T.Fill(b.queuedRim, "inkLight")
  b.queued = b.over:CreateTexture(nil, "OVERLAY", nil, 2)
  b.queued:SetSize(7, 7)
  b.queued:SetPoint("TOPLEFT", 3, -3)
  T.Fill(b.queued, "inkAccent")
  b.rarityEdge = T.Outline(b, "tileBrass", "OVERLAY", 2, 1)   -- (over the socket rim when item has rarity)
  b.rarityEdge:SetShown(false)
  b:SetScript("OnClick", function(self, button)
    if not self.found then return end
    if button == "RightButton" then return Book.PageMenu(self, self.key, "found") end
    if IsShiftKeyDown and IsShiftKeyDown() then
      if UI.CanQueue(self.key) then UI.DoQueueAction(self.key) end
      return Book.RefreshPage()
    end
    ns.Page.Show(self.key, "found")
  end)
  b:SetScript("OnEnter", function(self)
    Book.ShowEntryTooltip(self, self.key, self.kind, self.found, self.sealed)
    if self.found then footHint(self.key) end
  end)
  b:SetScript("OnLeave", function() GameTooltip:Hide(); footHint(nil) end)
  Book.tiles[i] = b
  return b
end

function Book.EntryIcon(key, isFound)
  local e = key and entries()[key]
  if not e then return "place" end
  if isFound ~= false and e.t == "item" then
    local icon = Book.ItemIcon(key)
    if icon then return icon end
  end
  return Book.TileKind(e.t) or "place"
end

function Book.ApplyRarityBorder(tile, key)
  if not tile then return end
  local classicParchment = ns.Appearance and ns.Appearance.ClassicParchment and ns.Appearance.ClassicParchment()
  if tile.edge and tile.edge.SetColor then tile.edge:SetColor(classicParchment and "inkRim" or "tileBrass") end
  if not tile.rarityEdge then return end
  local c = key and Book.RarityInk(key)
  if c then
    local q = ns.Collection and ns.Collection.Quality and ns.Collection.Quality(key)
    local qc = q and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
    if qc then
      tile.rarityEdge:SetColor({ qc.r, qc.g, qc.b, 1 })
    else
      tile.rarityEdge:SetColor({ math.min(1, c[1] * 1.45 + 0.18), math.min(1, c[2] * 1.45 + 0.18), math.min(1, c[3] * 1.45 + 0.18), 1 })
    end
  end
  tile.rarityEdge:SetShown(c ~= nil)
end

local function setTile(b, it, done)
  if b.key ~= it.key and b.figure then b:SetFigure(nil) end
  local iconKind = Book.EntryIcon(it.key, it.found)
  b:SetKind(iconKind)   -- (sets b.kind to the picture's kind: the page's kind, "people", goes after it)
  b.key, b.kind, b.found = it.key, it.kind, it.found
  if it.found then
    b.sealed = Book.Sealed(it.key, done)
    b:SetState({ new = ns.Collection.IsNew(it.key), heard = heard(it.key) })
    -- An item's rarity colours its edge, 2px (as well as its name, in the tooltip and at the foot).
    Book.ApplyRarityBorder(b, it.key)
    local queued = ns.UI.QueuedIndex(it.key) ~= nil
    b.queued:SetShown(queued)
    b.queuedRim:SetShown(queued)
  else
    b.sealed = nil
    b:SetState("blank")
    b.rarityEdge:SetShown(false)
    b.queued:Hide()
    b.queuedRim:Hide()
  end
  b:Show()
end

local function makeHead(i)
  local head = CreateFrame("Frame", nil, Book.content)
  head:SetHeight(HEAD_H)
  local label = ink(head:CreateFontString(nil, "OVERLAY", T.font.label), ACCENT)
  label:SetPoint("LEFT", 0, 0)
  if label.SetWordWrap then label:SetWordWrap(false) end
  head.label = label
  local pill = CreateFrame("Frame", nil, head)
  pill:SetHeight(16)
  pill:SetPoint("LEFT", label, "RIGHT", 6, 0)
  pill.bg = T.Area(pill, "chipFill", "BACKGROUND")
  pill.bg:SetAllPoints()
  pill.edge = T.Outline(pill, "inkRim")
  pill.text = ink(pill:CreateFontString(nil, "OVERLAY", T.font.small), INK)
  pill.text:SetJustifyH("CENTER")
  pill.text:SetPoint("CENTER", 0, 0)
  if pill.text.SetWordWrap then pill.text:SetWordWrap(false) end
  head.pill = pill
  local rule = T.Area(head, "inkRule", "ARTWORK")
  rule:SetHeight(1)
  rule:SetPoint("LEFT", pill, "RIGHT", 8, 0)
  rule:SetPoint("RIGHT", head, "RIGHT", -EDGE, 0)
  head.rule = rule
  function head:SetHeader(title, countText, fullText)
    self.text = fullText or title or ""
    self.label:SetText(title or fullText or "")
    self.label:SetWidth(math.max(20, math.ceil(T.TextWidth(self.label) or 40)))
    local hasCount = countText and countText ~= ""
    self.pill:SetShown(hasCount)
    if hasCount then
      self.pill.text:SetText(countText)
      self.pill:SetWidth(math.max(24, math.ceil((T.TextWidth(self.pill.text) or 20) + 12)))
      self.rule:ClearAllPoints()
      self.rule:SetPoint("LEFT", self.pill, "RIGHT", 8, 0)
      self.rule:SetPoint("RIGHT", self, "RIGHT", -EDGE, 0)
    else
      self.rule:ClearAllPoints()
      self.rule:SetPoint("LEFT", self.label, "RIGHT", 8, 0)
      self.rule:SetPoint("RIGHT", self, "RIGHT", -EDGE, 0)
    end
  end
  function head:GetText() return self.text end
  Book.heads[i] = head
  return head
end

local KIND_LIST = { "places", "people", "items", "quests", "topics" }

-- The creature display id of a person's page (Looks.lua), or nil: their card keeps the drawn figure.
function Book.Look(key)
  local looks = ns.NPC_LOOK
  return looks and looks[key] or nil
end

-- A person's card stands them up (the whole body, in a model) while it is wholly in view: a model costs, and a card
-- cut off by the edge of the scrolling list would draw it over the edge. Run after the cards are laid out and as the
-- list scrolls. Releases off-screen figures first so the Model pool stays available for newly visible cards.
function Book.Visible()
  return (Book.frame and Book.frame:IsShown() and ns.UI and ns.UI.frame and ns.UI.frame:IsShown()) and true or false
end

function Book.UpdateFigures()
  local sf = Book.scroll
  if not (sf and Book.Visible()) then
    for _, b in ipairs(Book.tiles or {}) do if b.figure then b:SetFigure(nil) end end
    if ns.BookCards then ns.BookCards.ReleaseFigures() end
    return
  end
  if Book.layout and Book.layout.mode == "cards" and ns.BookCards then
    for _, b in ipairs(Book.tiles or {}) do if b.figure then b:SetFigure(nil) end end
    return ns.BookCards.UpdateFigures()
  end
  if ns.BookCards then ns.BookCards.ReleaseFigures() end
  local top = tonumber((sf:GetVerticalScroll())) or 0
  local height = tonumber((sf:GetHeight())) or 0
  local bottom = height > 0 and top + height or math.huge
  local tSize = tileSize()
  local need = {}
  for _, b in ipairs(Book.tiles) do
    local want = b:IsShown() and b.kind == "people" and b.found and b.y and b.y >= top and b.y + tSize <= bottom
    if not want then
      b:SetFigure(nil)
    else
      local id = Book.Look(b.key)
      if not id then
        b:SetFigure(nil)
      elseif not (b.figure and b.figureID == id) then
        need[#need + 1] = b
      end
    end
  end
  if #need > 1 then
    table.sort(need, function(a, b)
      if a.y ~= b.y then return a.y < b.y end
      return (a.x or 0) < (b.x or 0)
    end)
  end
  for _, b in ipairs(need) do
    b:SetFigure(Book.Look(b.key))
  end
end

-- Binary-search sorted row entries for the inclusive index range overlapping [minTop, maxBottom].
local function rowBounds(rows, minTop, maxBottom)
  local tSize = tileSize()
  local lo, hi, first = 1, #rows, #rows + 1
  while lo <= hi do
    local mid = math.floor((lo + hi) / 2)
    if rows[mid].y + tSize >= minTop then
      first = mid
      hi = mid - 1
    else
      lo = mid + 1
    end
  end
  lo, hi = first, #rows
  local last = first - 1
  while lo <= hi do
    local mid = math.floor((lo + hi) / 2)
    if rows[mid].y <= maxBottom then
      last = mid
      lo = mid + 1
    else
      hi = mid - 1
    end
  end
  return first, last
end

renderVisible = function(force)
  local layout = Book.layout
  if not (layout and Book.Visible()) then return end
  local sf = Book.scroll
  local top = sf and tonumber((sf:GetVerticalScroll())) or 0
  local height = sf and tonumber((sf:GetHeight())) or 0
  local viewH = height > 0 and height or FALLBACK_VIEW_H
  local buf = tileBuffer()
  local minTop, maxBottom = top - buf, top + viewH + buf

  local firstHead, lastHead
  for i, h in ipairs(layout.headers) do
    if h.y + HEAD_H >= minTop and h.y <= maxBottom then
      firstHead = firstHead or i
      lastHead = i
    end
  end
  local firstRow, lastRow = rowBounds(layout.rows, minTop, maxBottom)

  if not force and renderedVersion == layout.version
      and renderedFirstRow == firstRow and renderedLastRow == lastRow
      and renderedFirstHead == firstHead and renderedLastHead == lastHead then
    Book.UpdateFigures()
    return
  end

  local hi = 0
  if firstHead then
    for i = firstHead, lastHead do
      local h = layout.headers[i]
      hi = hi + 1
      local head = Book.heads[hi] or makeHead(hi)
      head:ClearAllPoints()
      head:SetPoint("TOPLEFT", EDGE, -h.y)
      head:SetWidth(layout.width - EDGE)
      head:SetHeader(h.title, h.count, h.text)
      head:Show()
    end
  end
  for i = hi + 1, #Book.heads do Book.heads[i]:Hide() end

  local wanted = {}
  for r = firstRow, lastRow do
    for _, it in ipairs(layout.rows[r].items) do
      wanted[it.key] = it
    end
  end

  local kept, free = {}, {}
  local done = layout.done
  for i = 1, #Book.tiles do
    local b = Book.tiles[i]
    local it = b:IsShown() and b.key and wanted[b.key]
    if it and not kept[it.key] then
      kept[it.key] = b
      if force or b.x ~= it.x or b.y ~= it.y then
        b.x, b.y = it.x, it.y
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", it.x, -it.y)
      end
      if force then setTile(b, it, done) end
    else
      free[#free + 1] = b
    end
  end

  for r = firstRow, lastRow do
    for _, it in ipairs(layout.rows[r].items) do
      if not kept[it.key] then
        local b = table.remove(free) or makeTile(#Book.tiles + 1)
        b.x, b.y = it.x, it.y
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", it.x, -it.y)
        setTile(b, it, done)
        kept[it.key] = b
      end
    end
  end

  for _, b in ipairs(free) do
    b.key, b.x, b.y = nil, nil, nil
    b:Hide()
  end

  renderedVersion = layout.version
  renderedFirstRow, renderedLastRow = firstRow, lastRow
  renderedFirstHead, renderedLastHead = firstHead, lastHead
  Book.UpdateFigures()
end

-- Pick `value` in a filter row. Rarity sorts and filters items only: leaving Items leaves them.
function Book.SetFilter(group, value)
  if group == "kind" then
    Book.kind = value ~= "all" and value or nil
    if Book.kind ~= "items" and Book.sort == "rarity" then Book.sort = "found" end
  else
    Book[group] = value
    if group == "pages" and value == "new" and Book.story == "unheard" then
      Book.story = "any"
    end
  end
  scrollToTop()
  Book.RefreshPage()
end

-- The kinds of page a chapter has (its Kind row offers only those): light scan, no tile allocations or sort.
local function kindsIn(ck)
  local out, db, have, total = {}, entries(), found(), 0
  local blanks = ck ~= ALL and ck ~= NEW and ck ~= SEARCH and not Book.extra[ck]
  local function scan(keys)
    for _, k in ipairs(keys) do
      if blanks or have[k] then
        local e = db[k]
        local kind = e and KIND[e.t]
        if kind and not out[kind] then
          out[kind] = true
          total = total + 1
          if total == 5 then return end
        end
      end
    end
  end
  if ck == NEW then
    scan(ns.Collection.NewKeys())
  elseif ck == SEARCH then
    local words, zs = Book.search and Book.search.words or {}, zones()
    for k in pairs(have) do
      local e = db[k]
      local kind = e and KIND[e.t]
      if kind and not out[kind] then
        local z = e.z and zs[e.z]
        if ns.UI.SearchMatch(words, e.n, e.en, z and z.n, e.al) then
          out[kind] = true
          total = total + 1
          if total == 5 then break end
        end
      end
    end
  elseif Book.extra[ck] then
    scan(Book.extra[ck].keys)
  else
    scan(chapterKeys(ck))
  end
  return out
end

-- Unified right-pane header strip (LOR-1762 2A, LOR-1864):
--   Row 1: Search box (left) + single Play trigger (right)
--   Row 2: Consolidated chip strip (Kind chips + inline Not heard / Undiscovered (N) / New / Rarity toggles)
--   Top-right: single compact Sort cycle chip (left of Back when present)
local function layoutFilters(ck, cachedCounts, newCount, undiscCount)
  local width = chipsWidth()
  Book._chipsWidth = width
  local present
  if cachedCounts and cachedCounts.kinds then
    local blanks = ck ~= ALL and ck ~= NEW and ck ~= SEARCH and not Book.extra[ck]
    present = {}
    for kind, kc in pairs(cachedCounts.kinds) do
      if (blanks and kc.total > 0) or (not blanks and kc.found > 0) then present[kind] = true end
    end
  else
    present = kindsIn(ck)
  end

  -- Row 1: Search on left + single consolidated Play trigger on right.
  local activePlay = (Book.playNew:IsShown() and Book.playNew) or (Book.playThese:IsShown() and Book.playThese) or nil
  local playW = 0
  if activePlay then
    activePlay:ClearAllPoints()
    activePlay:SetPoint("TOPRIGHT", Book.chips, "TOPRIGHT", 0, 0)
    playW = (activePlay:GetWidth() or 100) + 10
  end
  if Book.search then
    Book.search:Show()
    Book.search:ClearAllPoints()
    Book.search:SetPoint("TOPLEFT", Book.chips, "TOPLEFT", 0, 0)
    local sw = math.max(80, math.min(250, width - playW))
    Book.search:SetWidth(sw)
  end

  -- Row 2: Single consolidated chip strip (Kind + separator + Unheard / New / Rarity).
  local x, y = 0, -28
  local pickedKind = Book.kind or "all"
  for _, v in ipairs(KIND_VALUES) do
    local b = Book.filterChips.kind[v]
    local on = (v == "all") or present[v] or (Book.kind == v)
    b:SetShown(on and true or false)
    if on then
      setChip(b, chipLabel("kind", v), pickedKind == v)
      local w = b:GetWidth() or 40
      if x > 0 and x + w > width then x, y = 0, y - 24 end
      b:ClearAllPoints()
      b:SetPoint("TOPLEFT", x, y)
      x = x + w + 4
    end
  end

  -- Inline divider before status toggle chips when staying on the same row.
  local pagesPicked = effectivePages(ck)
  local showUnheard = pagesPicked ~= "new"
  if not showUnheard and Book.story == "unheard" then Book.story = "any" end
  local storyActive = Book.story ~= "any"
  local storyLabel = storyActive and chipLabel("story", Book.story) or chipLabel("story", "unheard")
  Book.unheardChip:SetShown(showUnheard)
  if showUnheard then setChip(Book.unheardChip, storyLabel, storyActive) end

  local pagesActive = pagesPicked ~= "all"
  local showNew = (newCount or 0) > 0 or pagesActive
  Book.newChip:SetShown(showNew)
  if showNew then setChip(Book.newChip, pagesActive and chipLabel("pages", pagesPicked) or chipLabel("pages", "new"), pagesActive) end
  local showRarity = Book.kind == "items"
  Book.rarityChip:SetShown(showRarity)
  if showRarity then setChip(Book.rarityChip, chipLabel("rarity", Book.rarity), Book.rarity ~= "any") end
  local showUndiscBtn = Book.View() == "cards" and (undiscCount or 0) > 0
  if Book.undiscButton then
    Book.undiscButton:SetShown(showUndiscBtn)
    if showUndiscBtn then setChip(Book.undiscButton, string.format(L["Undiscovered (%d)"], undiscCount), Book.showUndiscovered or pagesPicked == "blank") end
  end

  local statusChips = {}
  if showUnheard then statusChips[#statusChips + 1] = Book.unheardChip end
  if showUndiscBtn and Book.undiscButton then statusChips[#statusChips + 1] = Book.undiscButton end
  if showNew then statusChips[#statusChips + 1] = Book.newChip end
  if showRarity then statusChips[#statusChips + 1] = Book.rarityChip end

  if #statusChips > 0 then
    local firstStatusW = statusChips[1]:GetWidth() or 50
    if x > 0 and x + 10 + firstStatusW <= width then
      Book.filterSep:Show()
      Book.filterSep:ClearAllPoints()
      Book.filterSep:SetPoint("TOPLEFT", x + 2, y - 3)
      x = x + 9
    else
      Book.filterSep:Hide()
      if x > 0 then x, y = 0, y - 24 end
    end
    for _, b in ipairs(statusChips) do
      local w = b:GetWidth() or 40
      if x > 0 and x + w > width then x, y = 0, y - 24 end
      b:ClearAllPoints()
      b:SetPoint("TOPLEFT", x, y)
      x = x + w + 4
    end
  else
    Book.filterSep:Hide()
  end

  Book.chips:SetHeight(22 - y)

  -- Top-right [Cards | Grid] toggle + Sort cycle chip (left of Back button if shown).
  local right = -8
  if Book.backButton:IsShown() then right = right - (Book.backButton:GetWidth() or 120) - 8 end
  local view = Book.View()
  local vt = Book.viewToggle
  if vt then
    vt:Show()
    vt:ClearAllPoints()
    vt:SetPoint("TOPRIGHT", Book.frame, "TOPRIGHT", right, -10)
    local function styleSeg(b, on)
      T.StylePlaque(b, on and "wax" or "vellum")
      local t = on and { 1, 0.93, 0.78 } or INK
      b.text:SetTextColor(t[1], t[2], t[3], 1)
    end
    styleSeg(Book.viewCards, view == "cards")
    styleSeg(Book.viewGrid, view == "grid")
    right = right - (vt:GetWidth() or 92) - 6
  end
  local sb = Book.sortButton
  sb:Show()
  local shortLabel = chipLabel("sort", Book.sort)
  local fullLabel = L["Sort"] .. ": " .. shortLabel
  local paneW = paneWidth()
  setChip(sb, Book.backButton:IsShown() and shortLabel or fullLabel, false)
  local availForTitle = paneW - PAD + right - (sb:GetWidth() or 0) - 8
  if not Book.backButton:IsShown() and ((sb:GetWidth() or 0) > 165 or availForTitle < 135) then
    setChip(sb, shortLabel, false)
    availForTitle = paneW - PAD + right - (sb:GetWidth() or 0) - 8
  end
  if availForTitle < 120 then
    setChip(sb, L["Sort"], false)
  end
  sb:ClearAllPoints()
  sb:SetPoint("TOPRIGHT", Book.frame, "TOPRIGHT", right, -10)
  local leftMost = sb
  local lm = Book.loreMapButton
  local showLoreMap = lm and ns.DungeonMap and ns.DungeonMap.ForChapter and ns.DungeonMap.ForChapter(ck) ~= nil
  if lm then
    lm:SetShown(showLoreMap and true or false)
    if showLoreMap then
      lm:ClearAllPoints()
      lm:SetPoint("TOPRIGHT", sb, "TOPLEFT", -6, 0)
      leftMost = lm
    end
  end
  Book.title:ClearAllPoints()
  Book.title:SetPoint("TOPLEFT", PAD, -12)
  Book.title:SetPoint("RIGHT", leftMost, "LEFT", -8, 0)
end

-- Where a jump from another bookmark goes back to: { tab, label, page = a page's Snapshot to open there } or nil.
-- Cleared by any move to another bookmark or chapter (UI.ShowTab, a chapter's row).
function Book.SetBackTo(to)
  Book.backTo = to
  local b = Book.backButton
  if b then
    b:SetShown(to ~= nil)
    if to then
      b:SetText("\226\128\185 " .. to.label)
      b:SetWidth(math.max(70, math.floor((T.TextWidth(b:GetFontString()) or 100) + 24)))
    end
  end
  Book.RefreshPage()
end

function Book.GoBack()
  local to = Book.backTo
  if not to then return end
  Book.SetBackTo(nil)
  if to.tab then ns.UI.ShowTab(to.tab) end
  if to.page then ns.Page.Restore(to.page) end
end

-- A storyline's quests you've taken, in the order you took them (`playable`: only those that can play).
function Book.StoryKeys(playable)
  local x = Book.extra[Book.chapter]
  local have, out, order = found(), {}, {}
  for i, k in ipairs(x and x.keys or {}) do
    order[k] = i
    if not playable or ns.UI.CanQueue(k) then out[#out + 1] = k end
  end
  table.sort(out, function(a, b)
    local ta, tb = foundTime(have[a]), foundTime(have[b])
    if ta ~= tb then return ta < tb end
    if order[a] ~= order[b] then return order[a] < order[b] end
    return a < b
  end)
  return out
end

-- Where a quest of the storyline stands for you: done, or in your quest log; nil for one taken and left (saying
-- more would hint at how the story goes, Design Lead 10/25).
local function questState(key, done, inLog)
  local e = entries()[key]
  local qid = e and e.m and tonumber(e.m.id)
  if qid and done and done[qid] then return L["Done"] end
  if qid and inLog[qid] then return L["In your quest log"] end
  return nil
end

local function storyRow(i)
  local UI = ns.UI
  local r = Book.storyRows[i]
  if r then return r end
  r = UI.TextButton(Book.content, 300, 42, T.font.body, nil, true)
  r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  r.tile = T.Tile(r, "quest")
  r.tile:SetSize(30, 30)
  r.tile:SetPoint("LEFT", 4, 0)
  r.tile:EnableMouse(false)
  r.text:ClearAllPoints()
  r.text:SetPoint("TOPLEFT", 44, -5)
  r.text:SetPoint("RIGHT", -54, 0)
  if r.text.SetWordWrap then r.text:SetWordWrap(false) end
  r.sub = ink(r:CreateFontString(nil, "OVERLAY", T.font.label), NOTE)
  r.sub:SetPoint("TOPLEFT", 44, -23)
  r.sub:SetPoint("RIGHT", -54, 0)
  if r.sub.SetWordWrap then r.sub:SetWordWrap(false) end
  -- Listen and the playlist: the row's pill, as on Here (one control wherever a story can be heard, 11/4).
  r.pill = UI.RowPill(r)
  r.pill:SetPoint("RIGHT", -4, 0)
  -- Click opens its page (Back comes back to this list), Shift-click adds it to the playlist, right-click: options.
  r:SetScript("OnClick", function(self, button)
    if button == "RightButton" then return Book.PageMenu(self, self.key, "found") end
    if IsShiftKeyDown and IsShiftKeyDown() then
      if UI.CanQueue(self.key) then UI.DoQueueAction(self.key) end
      return
    end
    ns.Page.Show(self.key, "found")
    ns.Page.SetBackTo("storyline")
  end)
  r:SetScript("OnEnter", function(self)
    Book.ShowEntryTooltip(self, self.key, "quests", true, self.sealed and true or false)
  end)
  r:SetScript("OnLeave", function() GameTooltip:Hide() end)
  Book.storyRows[i] = r
  return r
end

local function storylineCompletionAndRecap(ck, done, inLog)
  local rawId = type(ck) == "string" and ck:match("^%*sl:(.+)$")
  if not rawId then return false, nil, nil end
  local storylines = ns.DB and ns.DB.storylines
  local recaps = ns.DB and ns.DB.recaps
  local sid = (storylines and storylines[rawId] and rawId)
    or (tonumber(rawId) and storylines and storylines[tonumber(rawId)] and tonumber(rawId))
    or tonumber(rawId) or rawId
  local sl = storylines and storylines[sid]
  local r = recaps and (recaps[sid] or recaps[tostring(sid)])
  local function isDone(qid)
    if not qid then return false end
    if done and done[qid] then return true end
    return ns.Storyline and ns.Storyline.Done and ns.Storyline.Done(qid) or false
  end
  local allDone = false
  if sl and type(sl.c) == "table" and #sl.c > 0 then
    local every = true
    for _, qid in ipairs(sl.c) do
      if not isDone(qid) then every = false; break end
    end
    allDone = every or isDone(sl.c[#sl.c])
  end
  local recapText, recapKey
  if r then
    local clipBase = "recap:" .. (r.k or sid)
    if allDone then
      if type(r["end"]) == "table" and type(r["end"].t) == "string" and r["end"].t ~= "" then
        recapText, recapKey = r["end"].t, clipBase .. "#end"
      end
    else
      if type(r.mid) == "table" and isDone(r.mid.d) and type(r.mid.t) == "string" and r.mid.t ~= "" then
        recapText, recapKey = r.mid.t, clipBase .. "#mid"
      elseif type(r.before) == "table" and (inLog[r.before.a] or isDone(r.before.a)
          or (ns.Hooks and ns.Hooks.activeQuests and ns.Hooks.activeQuests[r.before.a] ~= nil))
          and type(r.before.t) == "string" and r.before.t ~= "" then
        recapText, recapKey = r.before.t, clipBase .. "#before"
      end
    end
  end
  return allDone, recapText, recapKey
end

-- A storyline on Found's page (the Storylines bookmark): its quests you've taken as a named list, in the order you
-- took them, each with where it stands and a Listen; completed seal & recap summary card + "Listen to the story so far"
-- over it. It never says how many quests the storyline has or which step one is (Storyline.lua's rule).
local function refreshStoryline(ck)
  clearRendered()
  Book.count = nil
  if not Book.storyMode then
    Book.storyMode = true
    for _, b in ipairs(Book.tiles) do b.key, b.x, b.y = nil, nil, nil; b:Hide() end
    for _, h in ipairs(Book.heads) do h:Hide() end
    if ns.BookCards then ns.BookCards.Hide() end
    for _, b in pairs(Book.filterChips.kind) do b:Hide() end
    Book.filterSep:Hide()
    Book.unheardChip:Hide()
    Book.newChip:Hide()
    Book.rarityChip:Hide()
    if Book.undiscButton then Book.undiscButton:Hide() end
    Book.sortButton:Hide()
    if Book.loreMapButton then Book.loreMapButton:Hide() end
    if Book.viewToggle then Book.viewToggle:Hide() end
    if Book.search then Book.search:Hide() end
    Book.playThese:Hide()
    Book.playNew:Hide()
  end
  Book.title:ClearAllPoints()
  Book.title:SetPoint("TOPLEFT", PAD, -12)
  if Book.backButton:IsShown() then
    Book.title:SetPoint("RIGHT", Book.backButton, "LEFT", -8, 0)
  else
    Book.title:SetPoint("RIGHT", Book.frame, "RIGHT", -PAD, 0)
  end
  local keys = ck ~= Book.NONE and Book.StoryKeys() or {}
  Book.listed = {}
  local playable = false
  for i, k in ipairs(keys) do
    Book.listed[i] = { key = k, kind = "quests", found = true }
    if not playable and ns.UI.CanQueue(k) then playable = true end
  end
  Book.sub:SetText(#keys > 0 and L["Quests you take from this story are written here, in order."] or "")
  local cw = math.max(200, scrollWidth() - 4)
  Book.storyWidth = cw
  Book.content:SetWidth(cw)
  local done = try(ns.Context.Done)
  local inLog = {}
  for _, q in ipairs(try(ns.Context.Quests) or {}) do if q.id then inLog[q.id] = true end end

  local card = Book.storyRecapCard
  local cardH = 0
  local allDone, recapText, recapKey = storylineCompletionAndRecap(ck, done, inLog)
  if card and (allDone or recapText) then
    card:ClearAllPoints()
    card:SetPoint("TOPLEFT", 0, 0)
    card.heading:ClearAllPoints()
    if allDone then
      card.seal:Show()
      card.badge:Show()
      card.heading:SetText(L["Story complete"])
      card.heading:SetPoint("LEFT", card.badge, "RIGHT", 6, 0)
    else
      card.seal:Hide()
      card.badge:Hide()
      card.heading:SetText(L["The story so far"])
      card.heading:SetPoint("LEFT", card, "TOPLEFT", 10, -16)
    end
    if recapKey then
      local audioOn = ns.UI.StoryAudio(recapKey) and true or false
      ns.UI.SetRowPill(card.pill, recapKey, nil, Book.ChapterName(ck), audioOn, recapKey)
    else
      ns.UI.SetRowPill(card.pill, nil, nil, nil, false, nil)
      card.pill:Hide()
    end
    if card.pill:IsShown() then
      card.heading:SetPoint("RIGHT", card.pill, "LEFT", -8, 0)
    else
      card.heading:SetPoint("RIGHT", card, "TOPRIGHT", -10, -16)
    end
    if recapText then
      card.body:ClearAllPoints()
      card.body:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -28)
      card.body:SetWidth(math.max(120, cw - 20))
      card.body:SetText(esc(recapText))
      card.body:Show()
      local bh = tonumber((card.body:GetStringHeight())) or 36
      cardH = 28 + bh + 10
    else
      card.body:Hide()
      cardH = 32
    end
    card:SetSize(cw, cardH)
    card:Show()
  elseif card then
    card:Hide()
  end

  local playY = cardH > 0 and -(cardH + 8) or 0
  Book.playStory:SetShown(playable)
  if playable then
    Book.playStory:ClearAllPoints()
    Book.playStory:SetPoint("TOPLEFT", 0, playY)
  end
  Book.UpdateListen()
  local chipsH = (cardH > 0 and (cardH + (playable and 8 or 0)) or 0) + (playable and 24 or 0)
  Book.chips:SetHeight(math.max(1, chipsH))
  local y = 0
  for i, k in ipairs(keys) do
    local e = entries()[k]
    local r = storyRow(i)
    r.key = k
    r.sealed = Book.Sealed(k, done)
    r:SetWidth(cw)
    r:ClearAllPoints()
    r:SetPoint("TOPLEFT", 0, -y)
    r.tile:SetKind("quest")
    r.tile:SetState({ new = ns.Collection.IsNew(k), heard = heard(k) })
    r.text:SetText(T.code.inkAccent .. esc(e.n) .. "|r")
    local z = e.z and zones()[e.z]
    local state = questState(k, done, inLog)
    -- Either can be missing: a quest in the "general" zone has no zone name, and one not yet taken has no state.
    local parts = {}
    if z then parts[#parts + 1] = esc(z.n) end
    if state then parts[#parts + 1] = state end
    r.sub:SetText(table.concat(parts, ns.Lang.Dotted(" · ")))
    ns.UI.SetRowPill(r.pill, k, nil, nil, ns.UI.StoryAudio(k) and true or false, k)
    r:Show()
    y = y + 46
  end
  for i = #keys + 1, #Book.storyRows do Book.storyRows[i]:Hide() end
  Book.content:SetHeight(math.max(20, y))
  clampScroll()
  Book.foot:SetText("")   -- (the line under the title says how the list reads)
  local emptyText = ck == Book.NONE and L["No storylines yet. Take quests, and the storylines you're on are listed here."] or nil
  Book.empty:SetWidth(cw)
  Book.empty:SetText(emptyText or "")
  Book.empty:SetShown(emptyText ~= nil)
end

-- The chapter Found opens on: the one picked last, else where you are, else the first one.
local function defaultChapter()
  local ck = Book.chapter
  if ck and (ck == NEW or ck == SEARCH or ck == ALL or Book.Index().chapters[ck]) then
    if ck ~= NEW or ns.Collection.NewCount() > 0 then return ck end
  end
  local here = hereChapter()
  if here and Book.Count(here).found > 0 then return here end
  for _, row in ipairs(Book.Chapters()) do
    if row.ck ~= ALL then return row.ck end
  end
  if ns.Collection.Counts() == 0 then return ALL end
  return here or AZEROTH
end

local function refreshPage(cachedCount)
  if not Book.Visible() then
    Book.UpdateFigures()
    return
  end
  local ck = Book.chapter
  if not ck then
    ck = (ns.UI and ns.UI.tab == "story") and ((ns.Road and ns.Road.story) or Book.NONE) or defaultChapter()
    Book.chapter = ck
  end
  if Book.renderedChapter ~= ck then
    Book.renderedChapter = ck
    Book.showUndiscovered = false
    scrollToTop()
  end
  Book.title:SetText(esc(Book.ChapterName(ck)))
  local storyline = Book.extra[ck] or ck == Book.NONE
  Book.playStory:SetShown(false)
  if storyline then return refreshStoryline(ck) end
  Book.storyMode, Book.storyWidth = false, nil
  if Book.storyRecapCard then Book.storyRecapCard:Hide() end
  for _, r in ipairs(Book.storyRows) do r:Hide() end
  footHint(nil)
  if effectivePages(ck) == "new" and Book.story == "unheard" then Book.story = "any" end
  local tiles = Book.Tiles(ck)
  Book.listed = tiles
  local playable = false
  for _, t in ipairs(tiles) do
    if t.found and ns.UI.CanQueue(t.key) then playable = true; break end
  end
  local newKeys = ck ~= NEW and Book.NewHere(ck) or {}
  local newCount = #newKeys
  local newPlayable = false
  for _, k in ipairs(newKeys) do
    if ns.UI.CanQueue(k) then newPlayable = true; break end
  end
  local filtered = Book.kind ~= nil or Book.story ~= "any" or effectivePages(ck) ~= "all" or ck == SEARCH
  -- Consolidated Play trigger (LOR-1762 2A): offer "Play what's new" only when at least one new page is narrated and unfiltered.
  local showPlayNew = newPlayable and not filtered
  Book.playNew:SetShown(showPlayNew)
  Book.playThese:SetShown(playable and not showPlayNew)
  Book.UpdateListen()
  -- Counts: the chapter's here, and per kind above each row of cards (a search, New pages or a storyline: what's
  -- listed, since a storyline never says how many pages it has).
  local plain = ck == SEARCH or ck == NEW or ck == Book.NONE or Book.extra[ck]
  local counts
  if plain then
    Book.count = nil
    Book.sub:SetText(string.format(#tiles == 1 and L["%d page"] or L["%d pages"], #tiles))
  else
    counts = cachedCount or Book.Count(ck)
    Book.count = counts
    Book.sub:SetText(string.format(L["%d of %d pages found"], counts.found, counts.total)
      .. (counts.heard > 0 and (ns.Lang.Dotted(" · ") .. string.format(L["%d heard"], counts.heard)) or ""))
  end
  local blankN = 0
  for _, it in ipairs(tiles) do
    if not it.found then blankN = blankN + 1 end
  end
  local isCards = Book.View() == "cards" and ns.BookCards
  layoutFilters(ck, counts, newCount, Book.View() == "cards" and blankN or 0)
  -- Cards view (default, LOR-1762 1A) vs compact Grid view.
  local tSize = tileSize()
  local cw = math.max(tSize + 2 * EDGE, scrollWidth() - 4)
  Book.content:SetWidth(cw)
  local emptyText
  if #tiles == 0 then
    if ck == SEARCH then emptyText = ns.UI.NoMatchText(Book.search) .. " " .. L["Search reads only the pages you've found."]
    elseif ck == Book.NONE then emptyText = L["No storylines yet. Take quests, and the storylines you're on are listed here."]
    elseif ns.Collection.Counts() == 0 then emptyText = L["Your chronicle is still blank. Pages fill in as you travel, meet people, take quests and find things."]
    else emptyText = L["No pages like that here yet."] end
  elseif isCards and #tiles == blankN and effectivePages(ck) ~= "blank" then
    emptyText = (Book.kind ~= nil or (counts and counts.found > 0)) and L["No pages like that here yet."] or L["No pages found in this chapter yet."]
  end
  Book.empty:SetWidth(cw)
  Book.empty:SetText(emptyText or "")
  Book.empty:SetShown(emptyText ~= nil)
  local done = try(ns.Context.Done)
  layoutVersion = layoutVersion + 1
  if isCards then
    for _, b in ipairs(Book.tiles) do if b.figure then b:SetFigure(nil) end; b.key, b.x, b.y = nil, nil, nil; b:Hide() end
    for _, h in ipairs(Book.heads) do h:Hide() end
    renderedVersion, renderedFirstRow, renderedLastRow, renderedFirstHead, renderedLastHead = nil, nil, nil, nil, nil
    local emptyH = emptyText and (tonumber(Book.empty.GetStringHeight and Book.empty:GetStringHeight()) or 0) or 0
    local emptyBottom = emptyText and (4 + (emptyH > 0 and emptyH or 32)) or 0
    local layout = ns.BookCards.BuildLayout(ck, tiles, cw, layoutVersion, done, emptyBottom)
    Book.layout = layout
    Book.content:SetHeight(layout.totalHeight)
    clampScroll()
    ns.BookCards.Render(true)
    return
  end

  if ns.BookCards then ns.BookCards.Hide() end
  local cols = math.max(1, math.floor((cw - 2 * EDGE + GAP) / (tSize + GAP)))
  local groups = {}
  for _, it in ipairs(tiles) do
    local g = groups[it.kind]
    if not g then g = {}; groups[it.kind] = g end
    g[#g + 1] = it
  end
  local layout = { mode = "grid", version = layoutVersion, headers = {}, rows = {}, width = cw, cols = cols, done = done }
  local top = 0
  for _, kind in ipairs(KIND_LIST) do
    local g = groups[kind]
    if g then
      local kc = counts and counts.kinds[kind]
      local countText = kc and string.format(L["%d of %d"], kc.found, kc.total) or tostring(#g)
      local headText = kc and string.format(L["%s %d of %d"], kindLabel(kind), kc.found, kc.total)
        or (kindLabel(kind) .. " " .. #g)
      layout.headers[#layout.headers + 1] = { y = top, text = headText, title = kindLabel(kind), count = countText }
      top = top + HEAD_H
      local rowTop = top + EDGE
      local rowCount = math.ceil(#g / cols)
      for r = 0, rowCount - 1 do
        local rowY = rowTop + r * (tSize + GAP)
        local first = r * cols + 1
        local last = math.min(#g, first + cols - 1)
        local items = {}
        for j = first, last do
          local it = g[j]
          items[#items + 1] = { key = it.key, kind = it.kind, found = it.found, col = j - first, x = EDGE + (j - first) * (tSize + GAP), y = rowY }
        end
        layout.rows[#layout.rows + 1] = { y = rowY, items = items }
      end
      top = top + EDGE * 2 + rowCount * (tSize + GAP) - GAP + SECTION_GAP
    end
  end
  Book.layout = layout
  Book.content:SetHeight(math.max(20, top))
  clampScroll()
  renderVisible(true)
end

function Book.RefreshPage(cachedCount)
  if Book._sizing then Book._resizePending = true; return end
  Book._sizing = true
  local ok, err
  for _ = 1, 2 do
    Book._resizePending = nil
    ok, err = pcall(refreshPage, cachedCount)
    if not ok or not (Book._resizePending and Book.Visible() and widthDrifted()) then break end
  end
  Book._sizing, Book._resizePending = nil, nil
  if not ok then error(err, 0) end
end

function Book.Refresh()
  local counts = Book.RefreshSide()
  Book.RefreshPage(counts and counts[Book.chapter])
end

function Book.ShowPage(cachedCount)
  if not Book.frame then return end
  Book.frame:Show()
  ns.Page.Hide()   -- after Found shows: closing a story's page brings Found back itself, and only when it's hidden
  Book.RefreshPage(cachedCount)
end

-- The Found bookmark was opened (UI.ShowTab).
function Book.Show()
  if not Book.frame then return end
  local prev = Book.chapter
  Book.chapter = defaultChapter()
  if Book.chapter ~= prev then scrollToTop() end
  local counts = Book.RefreshSide()
  Book.ShowPage(counts and counts[Book.chapter])
end

function Book.HidePage()
  if Book.frame then Book.frame:Hide() end
end

function Book.RestorePage()
  local p, UI = Book.frame, ns.UI
  if not (p and UI) or p:IsShown() then return end
  if not Book.OnTab() or not (UI.frame and UI.frame:IsShown()) or Book.chapter == nil then return end
  if (UI.journeyPage and UI.journeyPage:IsShown()) or (UI.historyFrame and UI.historyFrame:IsShown())
      or (UI.storyPage and UI.storyPage:IsShown()) or (UI.plView and UI.plView:IsShown()) then return end
  p:Show()
  Book.RefreshPage()
end

function Book.IsShown() return Book.frame and Book.frame:IsShown() or false end

-- The found pages Found lists now, in its order.
function Book.ListedKeys()
  local out = {}
  for _, t in ipairs(Book.listed or {}) do if t.found then out[#out + 1] = t.key end end
  return out
end

-- Play these / Play what's new: `keys` join the playlist (what's there already stays where it is) and, unless it's
-- playing, it plays from the first of them.
function Book.Play(keys, label)
  local UI = ns.UI
  UI.QueueGroup(keys, label, true)
  local first
  for _, k in ipairs(keys or {}) do
    local i = UI.PlaylistIndex(k)
    if i and (not first or i < first) then first = i end
  end
  if first and UI.pl.state ~= "playing" then UI.PlaylistJump(first) end
  return first ~= nil
end

-- Whether the bookmark picked shows this page: Found, or Storylines (a storyline's quests, Road.lua).
function Book.OnTab()
  local tab = ns.UI.tab
  return tab == "found" or tab == "story"
end

-- Instant 0ms refresh of Found play-vs-stop triggers & visible cards (LOR-1905 7A).
local QUEST_DIALOGUE_PASSAGES = { detail = true, progress = true, complete = true, objectives = true }

local function keyMatchesPlayback(k, pid, pkey)
  if pid == k or pkey == k then return true end
  if type(pkey) ~= "string" or type(k) ~= "string" then return false end
  local n = #k
  if pkey:sub(1, n + 1) ~= (k .. "#") then return false end
  local suf = pkey:sub(n + 2)
  local qpart = suf:match("^(%a+):[mf]$") or suf
  return suf == "title"
    or suf:match("^section%d+$") ~= nil
    or (k:match("^quest:%d+$") ~= nil and QUEST_DIALOGUE_PASSAGES[qpart] == true)
end

local function keysPlaying(keys)
  local UI = ns.UI
  if not (UI and UI.speaking and type(keys) == "table") then return false end
  local pid, pkey = UI.playingId, UI.playingKey
  for _, k in ipairs(keys) do
    if keyMatchesPlayback(k, pid, pkey) then return true end
  end
  return false
end

function Book.UpdateListen()
  if not Book.Visible() then return end
  for _, b in ipairs({ Book.playThese, Book.playNew, Book.playStory }) do
    if b and b:IsShown() and b._keysOf then
      local playing = keysPlaying(b._keysOf())
      T.SetStopButton(b, playing, b._idleLabel, "primary")
    elseif b and b._isPlaying then
      T.SetStopButton(b, false, b._idleLabel, "primary")
    end
  end
  if ns.BookCards and ns.BookCards.UpdateListen then
    ns.BookCards.UpdateListen()
  end
  if Book.storyRecapCard and Book.storyRecapCard:IsShown() and Book.storyRecapCard.pill
      and Book.storyRecapCard.pill:IsShown() then
    ns.UI.SetRowPill(Book.storyRecapCard.pill)
  end
end

-- A page found, opened or heard: the bookmark's count now, the lists a moment later (many can arrive at once).
local pending
function Book.Changed()
  Book.UpdateBadge()
  local UI = ns.UI
  if pending or not (UI.frame and UI.frame:IsShown() and Book.OnTab()) then return end
  pending = true
  C_Timer.After(0.3, function()
    pending = nil
    if not (UI.frame and UI.frame:IsShown() and Book.OnTab()) then return end
    if UI.tab == "story" then pcall(ns.Road.RefreshStories) end
    pcall(Book.Refresh)
  end)
end
