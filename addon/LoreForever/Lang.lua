-- Languages. UI strings go through ns.L, keyed by their English text, so a string a pack doesn't translate stays
-- English. A language pack (LoreForever_Lang_<locale>, see Packs.lua) supplies, through its writer P:
--   P.ui[english] = translation            UI strings
--   P.entries[key] = {n, s, h, kw, ang, sec = {{t, b}}, faq = {{q, a, al}}, fx = {[id] = {q, a, al}}}
--                                          lore text only: spoiler flags, links and metadata stay the English ones.
--                                          faq is the entry's own FAQs in order; fx the questions lore.questions
--                                          appended (their add is the id), by id, so they never depend on position
--                                          and an entry may carry fx alone (no fp) while the rest of it is stale;
--                                          such an entry, or one with no translation, may also carry n: the entry's
--                                          sourced native name, which applies whatever the English text
--   P.names[name] = key, P.quests[title] = key
--                                          what the game client calls NPCs, places and quests in that language
--   P.shown[key] = name                    the same, by entry, for places and quests only: what the panel header and the
--                                          quest list show when the client names them in another language (Lang.Shown)
--   P.stop = "der die das ..."             extra stop words for questions typed in the language
--   P.search = {...}, P.dataVersion        search index prebuilt over the merged text, and the ns.DB.version it's for
--                                          (a frozen pack's index carries its own: P.search.dataVersion)
--   P.whole = true                         each entry is one unit (Mike, 11/1): its translation, current or last shipped,
--                                          whole, or nothing; never English beside it (Lang.MergeEntries)
--   P.frozen = true                        a community pack (UALL's Ukrainian, ruRU, itIT, esMX): it changes only when
--                                          the community sends edits (every pack's translations stay when our English
--                                          moves on: Lang.MergeEntries)
-- A translator's test pack (kind lang-overlay, LoreForever_LangTest_<locale>, made by the site from their own saved
-- edits) loads after the language pack, or alone, when the player reads its locale. It overrides string by string:
--   P.ui[english] = translation
--   P.fp[key] = Lang.Fingerprint of the English the edits were made on
--   P.strings["<key>/<path>"] = text       paths as the translator kits name them (n, s, h, kw, sec/2/b, faq/1/al,
--                                          fx/<id>/q, ang/<target>); lists are one string, items separated by "|"
-- An entry's strings apply only while its fp matches the English; otherwise the language pack's text (or the English)
-- stands. fx strings need only their id. A test pack has no search index: when it changes any entry, the index is
-- rebuilt at login.
-- Everything is applied once at login, before the engine is built; switching language takes a /reload.

local _, ns = ...
local Lang = {}
ns.Lang = Lang

-- The companion app's name as players see it (LOR-428). UI strings that name it take it through %s.
ns.COMPANION_NAME = "Willo"

-- The "·" between the parts of a line. The client's Cyrillic Friz face has no "·" (it draws a box), so a Cyrillic
-- reading language or a Russian client gets the bullet operator "∙", which every Friz and Morpheus face has.
-- Lang.Dotted swaps it into a string; UI strings get it through L, the code's own separators call it.
local CYRILLIC = { ruRU = true, ukUA = true, bgBG = true }
Lang.dot = "·"
function Lang.Dotted(s)
  if Lang.dot ~= "·" and type(s) == "string" and s:find("·", 1, true) then return (s:gsub("·", Lang.dot)) end
  return s
end

-- The copy key the copy boxes name. A Mac client copies from an edit box with Cmd+C, not Ctrl+C, and its fonts have no
-- "⌘", so there the strings say Cmd+C (the translations say Ctrl+C, or Strg+C in German). UI strings get it through L.
Lang.mac = (IsMacClient and IsMacClient()) and true or false
function Lang.Keys(s)
  if Lang.mac and type(s) == "string" and (s:find("Ctrl+C", 1, true) or s:find("Strg+C", 1, true)) then
    return (s:gsub("Ctrl%+C", "Cmd+C"):gsub("Strg%+C", "Cmd+C"))
  end
  return s
end

-- Lang.fallbacks: the UI strings looked up that have no translation (in English, all of them), for /lore qa.
Lang.fallbacks = {}
ns.L = setmetatable({}, { __index = function(_, k)
  if k ~= nil then Lang.fallbacks[k] = true end
  return Lang.Keys(Lang.Dotted(k))
end })
local L = ns.L

-- The one way a date reads, everywhere (Design Lead, 11/4): "Sep 21"; how "time": "Sep 21 14:51", "year": "Sep 21,
-- 2026", "full": "Sep 21, 2026 14:51". In US English; every other language puts the day first ("21 Sep", "21 Sep
-- 2026"), as the dates read before. The month's short name is the client's own. nil for no time.
function Lang.Date(t, how)
  if type(t) ~= "number" then return nil end
  local ok, month, day = pcall(function() return date("%b", t), tonumber((date("%d", t))) end)
  if not (ok and month and day) then return nil end
  local loc = (ns.lang and ns.lang.locale) or Lang.ClientLocale()
  local us = loc == "enUS"
  local s = us and (month .. " " .. day) or (day .. " " .. month)
  local year = us and (", " .. date("%Y", t)) or (" " .. date("%Y", t))
  if how == "time" then return s .. " " .. date("%H:%M", t) end
  if how == "year" then return s .. year end
  if how == "full" then return s .. year .. " " .. date("%H:%M", t) end
  return s
end

-- A line reworded in English: a pack with the new wording shows it; one with only an older wording keeps its own
-- words until it's translated again, never English (11/1: translations stay whole). nil: the pack has neither, so
-- the caller's `or L[new]` gives English (and keeps the string where the extractor finds it).
function Lang.Reworded(new, ...)
  local have = rawget(L, new)
  if have then return have end
  for i = 1, select("#", ...) do
    local old = rawget(L, (select(i, ...)))
    if old then return old end
  end
end

-- Lines reworded in English, new = old: a pack with only the old wording keeps its own words for the new one until
-- it's translated again (as Lang.Reworded, applied once at login). The short-text sweep (Mike, 11/15: settings and
-- asks simple and concise); the A numbers are the Design Lead's list. Only pairs whose old wording a pack we don't
-- re-translate still has (itIT, roRO, ruRU, svSE, ukUA), and only where the new line takes the same values.
Lang.REWORDED = {
  -- A5 (itIT roRO svSE)
  ["Each story plays from the first narrator here that has it. Use the arrows to reorder; untick one to stop using it."]
    = "Each story plays from the first narrator in this list that has it, and the ones below fill only what it hasn't recorded. Use the arrows to change the order; untick one to stop using it. A new voice pack goes to the bottom.",
  -- A6 (itIT roRO svSE)
  ["your version (%s) is %d days old. %s"]
    = "your version (%s) came out %d days ago, and new versions come out most days, with fixes. %s",
  -- A8 (itIT roRO svSE)
  ["Until you install %s, shows her icon beside Journey and a chat line about her when Lore Forever has no answer. Untick to hide both."]
    = "Until you install %s, Lore Forever's free companion app, her small glowing icon sits beside Journey, and one line in the chat says where to get her when Lore Forever has no answer, at most once a session. Untick to hide both.",
  -- A11 (itIT roRO svSE)
  ["A Lore button on the quest window opens the quest's story. Shift-drag it to move it."]
    = "A Lore button on the quest giver's window opens the quest's story. It keeps clear of other add-ons' buttons; Shift-drag it to put it somewhere else. Untick to hide it: the story is still in the Lore Forever panel.",
  -- A12 (itIT roRO ruRU svSE ukUA)
  ["Takes a journey picture when you level up, beat a boss or reach a new zone. At most ten a day."]
    = "Take a journey picture when you level up, defeat a boss or first reach a zone or dungeon. At most ten a day, never in combat or on a flight. Turn this off to take pictures only yourself.",
  -- A13 (itIT roRO svSE)
  ["One chat line when a newer Lore Forever is out, with how to update. At most once every two weeks."]
    = "Once, in chat, when a newer Lore Forever is out (%s tells it, or this version is a few days old), with how to update, then not again for two weeks. The minimap button's tooltip says it too.",
  -- A14 (itIT roRO ruRU svSE ukUA)
  ["Press Ctrl+C to copy this link, then paste it into your browser and press Send. It never has your character's name."]
    = "Press Ctrl+C to copy this link, then paste it into your browser and press Send there. It carries the text, which quest, NPC or book it's from, and your character's race, class and gender, never your character's name.",
  -- A15 (itIT roRO ruRU svSE ukUA)
  ["Press Ctrl+C to copy this link, then paste it into your browser to send it. It never has your character's name."]
    = "Press Ctrl+C to copy this link, then paste it into your browser to send it, or post it on our Discord. It has your question, where you were and the answer you got, but not your character's name.",
  -- A16 (itIT roRO svSE)
  ["After sharing text at loreforeverwow.com/contribute, mark it as sent so the next upload carries only new lines."]
    = "For optional quest, gossip and book text contributions only. After sharing at loreforeverwow.com/contribute, mark that text as sent so the next upload carries new lines. Your journey syncs automatically in %s and does not use this button.",
  -- A18 (itIT roRO ruRU svSE ukUA)
  ["Copy your journey record and paste it at loreforeverwow.com/account to make a page you can share. Private until you say so."]
    = "Copy your journey record, then paste it at loreforeverwow.com/account: your stats, the road you took, the bosses you beat and your story, on a page you can share. It stays private until you make it public.",
  -- A21 (itIT roRO svSE)
  ["At a storyline's turning points, the narrator retells what you've done so far. Never during a fight."]
    = "At a storyline's turning points (before you head in for its last fight, halfway through a long one, and when it ends), the narrator retells what you've done so far. Never during a fight.",
  -- A22 (itIT roRO svSE)
  ["Quest dialogue in a voice of the quest giver's race and gender. Your narrator reads any quest that voice hasn't recorded."]
    = "Quest dialogue in a voice of the quest giver's race and gender. If a quest has a page no such voice recorded, your narrator reads that whole quest, so it never changes voice partway.",
  -- A25 (itIT roRO svSE)
  ["new voice: %s. It's at the bottom of your narrator list. Move it up in Options > Narration voices to hear it first."]
    = "new voice: %s. It's at the bottom of your narrator list, so it only reads stories the voices above it haven't recorded. To hear it first, move it up in Options > Narration voices.",
  -- A26 (itIT roRO svSE)
  ["new voice: %s. It reads first now; stories it hasn't recorded show as text. Let the default narrator fill in under Options > Narration voices."]
    = "new voice: %s. It reads first now. Stories it hasn't recorded show as text; to let the default narrator fill those in, or to change the order, see Options > Narration voices.",
  -- A27 (itIT roRO svSE)
  ["new voice: %s. Move it to the top in Options > Narration voices to hear it."]
    = "new voice: %s. It's at the bottom of your narrator list and won't read anything until you move it to the top in Options > Narration voices.",
  -- A28 (itIT svSE)
  ["new voice: %s. It reads first now; the default narrator fills in the rest."]
    = "new voice: %s. It reads first now, and the default narrator reads the stories it hasn't recorded. To change the order, see Options > Narration voices.",
  -- A29 (itIT roRO svSE)
  ["A short note at the top of the screen names each new page you find. Click it to open the page."]
    = "When you find a new page of your chronicle, a short note names it at the top of the screen for a few seconds, never in combat. Click it to open the page.",
  -- A30 (itIT roRO svSE)
  ["Shows a narration's words at the bottom of the screen while the panel is closed. Shift-drag to move them."]
    = "While a narration plays and the panel is closed, show its words at the bottom of the screen, in step with the voice. Shift-drag them to move them; Reset windows puts them back.",
  -- A31 (itIT roRO ruRU svSE ukUA)
  ["Keeps the quest and book text you see, so you can share what we're missing at loreforeverwow.com/contribute. It stays on your PC until then."]
    = "Keep the quest, gossip and book text Forever shows you, and what drops in dungeons, so you can share what Lore Forever doesn't have yet at loreforeverwow.com/contribute. It stays on your PC unless you share it.",
  -- A35 (itIT roRO svSE)
  ["When you turn in a storyline quest, chat says who to see next."]
    = "When you turn in a quest that's part of a storyline, say in chat who to see next, with links to its recap and to what's new in the story.",
  -- A37 (itIT roRO ruRU svSE ukUA)
  ["Press Ctrl+C to copy this link, then open it in your browser and press Send report. No sign-in needed."]
    = "Press Ctrl+C to copy this link, then open it in your browser and press Send report. No sign-in needed. It says which narration and voice, never your character's name.",
  -- A39 (itIT roRO ruRU svSE ukUA)
  ["Keeps track of the places, people, foes and quests of your journey, for your journey page. It stays on your PC."]
    = "Keep track of the places you discover, the people you meet, the foes you defeat and the quests you finish, for your journey page. It stays on your PC.",
  -- A40 (itIT roRO svSE)
  ["%s is Lore Forever's free companion app: a little wisp beside your game who answers anything about WoW: Forever, out loud."]
    = "%s is Lore Forever's free companion app for Windows: a little wisp beside your game that answers anything you ask about WoW: Forever, out loud, knowing where you are.",
  -- A41 (itIT roRO ruRU svSE ukUA)
  ["A small cross on the player to tell us a narration sounds wrong. Right-clicking the player offers it too."]
    = "A small cross on the player to tell us a narration sounds wrong: a name said wrong, the wrong voice, cut off. Right-clicking the player offers it too.",
  -- A42 (itIT roRO svSE)
  ["No Willo app? Copy your journey here and paste it into your Lore Forever account to build your page."]
    = "No Willo app? Copy your journey here and paste it into your Lore Forever account to build your page. With Willo connected, your page updates by itself.",
  -- A43 (itIT roRO svSE)
  ["Don't replay a narration by itself once this character has heard it. You can still play it any time."]
    = "Don't play a narration by itself again once this character has heard it. You can still play it any time; Found ticks the ones you've heard.",
  -- A44 (itIT roRO ruRU svSE ukUA)
  ["Tip: a second key can play the narration for where you are. Set it with /lore key narrate."]
    = "Tip: a second key can play the narration for where you are or what you hover, handy on a controller. Set it with /lore key narrate.",
  -- A6h (itIT roRO svSE)
  ["Update Lore Forever in the CurseForge app, or get the newest from loreforeverwow.com."]
    = "If the CurseForge app shows an update for Lore Forever, take it. If you installed it yourself, get the newest from loreforeverwow.com (Setup.exe updates it in place).",
  -- The autoplay switch renamed (Mike, 11/15: it plays every new page's story, not only arrivals; itIT roRO ruRU svSE ukUA)
  ["Play stories as you find them"] = "Play narrations as you arrive",
  ["/lore autoplay - stories as you find them on/off"] = "/lore autoplay - narrations as you arrive on/off",
  ["stories as you find them"] = "narrations as you arrive",
  ["(Turn this off under Options > Play stories as you find them.)"]
    = "(Narrations play as you arrive; Options > Play narrations as you arrive turns this off.)",
  -- A9, A24 (itIT roRO svSE): the update hint's two forms were one
  ["Update Lore Forever in the CurseForge app, or download it again from loreforeverwow.com."]
    = "In the CurseForge app, click Update on Lore Forever. If you installed it yourself, download it again from loreforeverwow.com (Setup.exe updates it in place).",
  ["Update Lore Forever in the CurseForge app, or download it from loreforeverwow.com."]
    = "In the CurseForge app, click Update on Lore Forever. If you installed it yourself, download it again from loreforeverwow.com (Setup.exe updates it in place).",
}

local ENGLISH = { enUS = true, enGB = true }
local ZONE_TYPES = { zone = true, city = true, dungeon = true }

local function settings() return (LoreForeverDB and LoreForeverDB.settings) or {} end
local function lower(s) return ns.Engine and ns.Engine.lower(s) or s:lower() end

function Lang.ClientLocale()
  local ok, loc = pcall(GetLocale or function() return "enUS" end)
  return ok and loc or "enUS"
end

-- Called as the reading language is chosen at login (Lang init).
function Lang.SetDot(reading)
  Lang.dot = (CYRILLIC[reading] or CYRILLIC[Lang.ClientLocale()]) and "∙" or "·"
end

-- A pack is apart from its language: two packs can read one language (a community pack and ours, 11/14). Which one
-- reads it: the player's pick (settings().langPacks[locale] = the pack's folder), else the one whose name ends in the
-- locale (LoreForever_Lang_<locale>: the community pack, or the only one), else the first installed. A pack that can't
-- load (disabled in the AddOns list, withdrawn, a newer format) is passed over at each step, so the other one reads;
-- with none loadable, the same order names the one whose note says why.
local function packsOf(locale, kind)
  local out = {}
  for _, rec in ipairs(ns.Packs.List(kind or "lang")) do
    if rec.locale == locale then out[#out + 1] = rec end
  end
  return out
end

local function packFor(locale, kind)
  local all = packsOf(locale, kind)
  local picks = settings().langPacks
  local pick = type(picks) == "table" and picks[locale]
  local function choose(ok)
    for _, rec in ipairs(all) do
      if pick and rec.name == pick and ok(rec) then return rec end
    end
    for _, rec in ipairs(all) do
      if rec.name:sub(-#locale - 1) == "_" .. locale and ok(rec) then return rec end
    end
    for _, rec in ipairs(all) do
      if ok(rec) then return rec end
    end
  end
  return choose(function(rec) return rec.loadable ~= false end) or choose(function() return true end)
end

-- The language packs installed for a language, and the one that reads it (for the settings row that picks one).
function Lang.PacksOf(locale) return packsOf(locale), packFor(locale) end

-- Pick which pack reads a language (nil: back to the default above). Takes effect at the next reload.
function Lang.SetPack(locale, name)
  local s = LoreForeverDB and LoreForeverDB.settings
  if not s then return end
  s.langPacks = type(s.langPacks) == "table" and s.langPacks or {}
  s.langPacks[locale] = name
  if not next(s.langPacks) then s.langPacks = nil end
end
local function overlayFor(locale) return packFor(locale, "lang-overlay") end

function Lang.NameOf(locale)
  if ENGLISH[locale] then return "English" end
  local rec = packFor(locale) or overlayFor(locale)
  return (rec and rec.languageName) or locale
end

-- The language the settings ask for: "auto" follows the game client.
function Lang.Wanted()
  local s = settings().language or "auto"
  if s == "auto" then return Lang.ClientLocale(), true end
  return s, false
end

-- The locale the current settings would give after a reload.
function Lang.Resolve()
  if settings().edition then
    for _, rec in ipairs(ns.Packs.List("edition-text")) do
      if rec.edition == settings().edition then return rec.locale or "enUS" end
    end
    return (ns.lang and ns.lang.locale) or "enUS"
  end
  local want = Lang.Wanted()
  if ENGLISH[want] then return "enUS" end
  local rec = packFor(want)
  if rec and rec.loadable then return rec.locale end
  rec = overlayFor(want)   -- a test pack alone also gives the language
  return (rec and rec.loadable) and rec.locale or "enUS"
end

-- The UI strings of another language, for the few labels shown before the reload that switches to it ("Reload now"
-- in the language just picked). Loads that language's pack if needed, which also shows it can load. nil means the
-- language in use (read ns.L); an empty table means English or nothing to read, so the English key stands.
function Lang.StringsFor(locale)
  if ns.lang and locale == ns.lang.locale then return nil end
  if ENGLISH[locale] then return {} end
  local rec, orec = packFor(locale), overlayFor(locale)
  local w = rec and ns.Packs.Load(rec.name)
  local o = orec and ns.Packs.Load(orec.name)
  if not (o and o.ui and next(o.ui)) then return (w and w.ui) or {} end
  local out = {}
  for k, v in pairs((w and w.ui) or {}) do out[k] = v end
  for k, v in pairs(o.ui) do out[k] = v end
  return out
end

function Lang.NeedsReload()
  if ns.lang == nil then return false end
  -- Another pack would read the language now (a pick changed): only when a language pack reads it, not a translator's
  -- test pack standing in for one that can't load.
  local cur = ns.lang.pack and not ns.lang.edition and ns.Packs.Get(ns.lang.pack)
  local now = cur and cur.kind == "lang" and packFor(ns.lang.locale)
  return Lang.Selected() ~= ns.lang.selection or Lang.Resolve() ~= ns.lang.locale
    or ns.lang.editionUnavailable ~= nil or (now and now.name ~= ns.lang.pack) or false
end

function Lang.Reason(reason, rec)
  return ns.Packs.ReasonText(reason, rec) or tostring(reason)
end

-- Choices for Options: automatic, English, then each installed pack.
function Lang.Choices()
  local out = {
    { id = "auto", label = string.format(L["Automatic (%s)"], Lang.NameOf(Lang.ClientLocale())) },
    { id = "enUS", label = "English" },
  }
  local listed = {}
  for _, rec in ipairs(ns.Packs.List("lang")) do
    -- One row per language, from the pack that reads it (Lang.PacksOf lists them all).
    rec = rec.locale and packFor(rec.locale) or rec
    if rec.locale and not ENGLISH[rec.locale] and not listed[rec.locale] then
      listed[rec.locale] = true
      out[#out + 1] = { id = rec.locale, label = rec.languageName or rec.locale,
        reason = (not rec.loadable) and Lang.Reason(rec.reason, rec) or nil }
    end
  end
  -- A test pack for a language whose pack isn't installed still offers the language.
  for _, rec in ipairs(ns.Packs.List("lang-overlay")) do
    if rec.locale and not ENGLISH[rec.locale] and not listed[rec.locale] then
      listed[rec.locale] = true
      out[#out + 1] = { id = rec.locale, label = rec.languageName or rec.locale,
        reason = (not rec.loadable) and Lang.Reason(rec.reason, rec) or nil }
    end
  end
  local listedEditions = {}
  for _, rec in ipairs(ns.Packs.List("edition-text")) do
    if rec.edition and not listedEditions[rec.edition] then
      listedEditions[rec.edition] = true
      local pair, reason = ns.Packs.EditionPair(rec.edition)
      out[#out + 1] = { id = "edition:" .. rec.edition, label = rec.languageName or rec.title,
        reason = not pair and L["Edition unavailable: install or enable both matching components"] or nil }
    end
  end
  local selected = settings().edition
  if selected and not listedEditions[selected] then
    -- Only the audio half left: its own name, not the raw edition id.
    local label = selected
    for _, rec in ipairs(ns.Packs.List("edition-voice")) do
      if rec.edition == selected then label = rec.languageName or rec.title or selected; break end
    end
    out[#out + 1] = { id = "edition:" .. selected, label = label,
      reason = L["Edition unavailable: reinstall it or choose another edition"] }
  end
  return out
end

function Lang.Set(id)
  local edition = type(id) == "string" and id:match("^edition:(.+)$")
  if edition then settings().edition = edition
  else settings().edition, settings().language = nil, id end
end

-- What the game client calls things, merged into the name indexes. Pure data: no WoW API, so the pipeline runs it.
function Lang.MergeNames(db, w)
  local idx = db.index
  for name, key in pairs(w.names or {}) do
    if db.entries[key] then
      local n = lower(name)
      idx.name[n] = key
      local typ, rest = key:match("^(%a+):(.+)$")
      if ZONE_TYPES[typ or ""] then idx.zone[n] = rest end
    end
  end
  for title, key in pairs(w.quests or {}) do
    if db.entries[key] then idx.questTitle[lower(title)] = key end
  end
  -- Items: the client's name -> the English name, whose quest links the item index already has.
  for name, english in pairs(w.items or {}) do
    local rec = idx.item and idx.item[lower(english)]
    if rec then idx.item[lower(name)] = rec end
  end
end

-- Every area's own name in the client's language, from the client itself: C_Map.GetAreaInfo(area id) is what
-- GetRealZoneText and GetSubZoneText say there. The name leads wherever the area's English name leads (the name, zone
-- and area indexes; ns.DB.index.areaName from pipeline/lore/game_ids.py), so places are found, and named in Willo's
-- context, in every client language with no language pack. A name an index already has (English, or the pack's) keeps
-- what it leads to. One local name for areas with different English names ("Die Höhle" for two caves) goes to
-- index.areaClash[name] = {English names}, and the zone you stand in decides (Engine:SubzoneKey, AreaKey).
-- Returns how many names it added, how many clash, and how many it left alone because an index already had them for
-- something else.
local AREA_T = { zone = true, city = true, dungeon = true, subzone = true }
function Lang.ClientAreaNames(db, getName)
  getName = getName or (_G.C_Map and C_Map.GetAreaInfo)
  local idx = db.index
  if type(getName) ~= "function" or type(idx.areaName) ~= "table" then return 0, 0, 0 end
  local local2en = {}   -- local name -> { [English name] = true }
  for id, english in pairs(idx.areaName) do
    local ok, name = pcall(getName, id)
    if ok and type(name) == "string" and name ~= "" then
      local n, en = lower(name), lower(english)
      if n ~= en then
        local2en[n] = local2en[n] or {}
        local2en[n][en] = true
      end
    end
  end
  local added, clashes, taken = 0, 0, 0
  for n, ens in pairs(local2en) do
    local list = {}
    for en in pairs(ens) do list[#list + 1] = en end
    table.sort(list)
    if #list > 1 then
      idx.areaClash = idx.areaClash or {}
      idx.areaClash[n] = list
      clashes = clashes + 1
    else
      local en = list[1]
      local bare = en:gsub("^the ", "")
      for _, field in ipairs({ "name", "zone", "area" }) do
        local t = idx[field]
        local v = t and (t[en] or t[bare])
        -- An area's name leads to the place over a quest of the same name ("The Howling Vale", LOR-1482).
        if field == "name" and t[en] and t[bare] and t[en] ~= t[bare] then
          local a, b = db.entries and db.entries[t[en]], db.entries and db.entries[t[bare]]
          if not (a and AREA_T[a.t]) and b and AREA_T[b.t] then v = t[bare] end
        end
        if v ~= nil then
          if t[n] == nil then t[n] = v; added = added + 1
          elseif t[n] ~= v then taken = taken + 1 end
        end
      end
    end
  end
  return added, clashes, taken
end

-- Display names (LOR-403). A place or quest the client names in another language (English, usually) shows under the
-- reading language's own client name: the pack's list (P.shown), else the entry's translated name (a pack from before
-- the list, or a language with no client, like Ukrainian), else nil, and the caller keeps the client's name for that
-- one name. Display only: lookups, matching and keys stay on the client's names and the entries. When the client
-- already speaks the reading language its names are the right ones, so nothing changes.
local SHOWN = { zone = true, city = true, dungeon = true, subzone = true, quest = true }
function Lang.Shown(key)
  local lang = ns.lang
  if not (key and lang and not lang.edition and not ENGLISH[lang.locale or "enUS"] and lang.locale ~= lang.client) then
    return nil
  end
  if not SHOWN[key:match("^(%a+):") or ""] then return nil end
  local name = lang.shown and lang.shown[key]
  if name then return name end
  local e = ns.DB and ns.DB.entries[key]
  if e and e.en and e.en ~= e.n then return e.n end
end

-- The zone and subzone of ctx as the panel shows them: Lang.Shown over the entries the client's names lead to, else
-- the client's own name.
function Lang.PlaceNames(ctx)
  local zone, sub, eng = ctx.zone, ctx.subzone, ns.engine
  if not (eng and ns.lang and ns.lang.locale ~= ns.lang.client) then return zone, sub end
  local zk = zone and eng:ZoneKey(zone)
  local sk = sub and eng:SubzoneKey(sub, zone)
  return (zk and Lang.Shown("zone:" .. zk)) or zone, (sk and not sk:find("^quest:") and Lang.Shown(sk)) or sub
end

-- The shape of an English entry: text lengths and spoiler levels, in order. A pack records it for each entry it
-- translates; if the English entry has changed since (sections added, moved or re-flagged), the translation stays only
-- where the flags allow (Lang.MergeEntries), never German text under a weaker spoiler flag. Lengths are bytes, so the
-- pipeline computes this through this same function. FAQs appended by pipeline/lore/questions.py (add) are a layer of
-- their own: they are translated by id (fx) and don't make the translation of the rest stale.
function Lang.Fingerprint(e)
  local p = { #(e.n or ""), #(e.s or "") }
  for _, s in ipairs(e.sec or {}) do p[#p + 1] = #s.t .. "." .. #s.b .. "." .. (s.sp or 0) end
  for _, f in ipairs(e.faq or {}) do
    if not f.add then p[#p + 1] = #f.q .. "." .. #f.a .. "." .. (f.sp or 0) end
  end
  return table.concat(p, ",")
end

-- The entry's appended FAQ with this id (lore.questions' add), or nil once its English changed.
local function fxFaq(e, id)
  for _, f in ipairs(e.faq or {}) do
    if f.add == id then return f end
  end
end

-- Translations of an entry's appended FAQs, {[id] = {q, a, al}}. tr: the question is in the reading language now.
local function mergeFx(e, fx)
  for _, f in ipairs(e.faq or {}) do
    local t = f.add and fx[f.add]
    if type(t) == "table" then
      f.q, f.a, f.al = t.q or f.q, t.a or f.a, t.al or f.al
      f.tr, f.ta = f.tr or t.q ~= nil, f.ta or t.a ~= nil
    end
  end
end

-- An entry's name in the reading language (nil: it keeps its own). The English one stays as e.en, so a list search
-- finds either. The name finds the entry in answer text too (Engine:Mentions), without taking over a name the client
-- already uses for something else; places also get it in the zone table (primer, "Entering ...").
local function mergeName(db, key, e, name)
  local oldName = e.n
  e.n = name or e.n
  if e.n ~= oldName then
    e.en = e.en or oldName
    if not db.index.name[lower(e.n)] then db.index.name[lower(e.n)] = key end
  end
  local typ, rest = key:match("^(%a+):(.+)$")
  if ZONE_TYPES[typ or ""] and db.zones and db.zones[rest] then
    local z = db.zones[rest]
    if e.n ~= z.n then z.en = z.en or z.n end
    z.n = e.n
  end
end

-- A language pack stands on its own (Mike, 2026-10-26: "Voice and translation packs are standalone ... It just means
-- they aren't caught up"; frozen community packs since 10/12). Where our English has moved on since a translation was
-- made (its fp no longer matches), the translation stays rather than falling back to English, until the pack catches
-- up. Spoiler safety needs the shape it was translated under: fp lists the name and summary lengths, then
-- "title.body.flag" per section, then "question.answer.flag" per own FAQ, and the translation's own section and FAQ
-- counts tell the two lists apart. Returns {section flags}, {FAQ flags}, or nil when the shape can't be read.
local function translatedFlags(fp, t)
  if type(fp) ~= "string" then return nil end
  local items = {}
  for part in fp:gmatch("[^,]+") do items[#items + 1] = part end
  local rest = #items - 2
  local nsec = type(t.sec) == "table" and #t.sec or nil
  local nfaq = type(t.faq) == "table" and #t.faq or nil
  if rest < 0 then return nil end
  if not nsec and not nfaq then return {}, {} end
  nsec = nsec or (rest - nfaq)
  nfaq = nfaq or (rest - nsec)
  if nsec < 0 or nfaq < 0 or nsec + nfaq ~= rest then return nil end
  local sec, faq = {}, {}
  for i = 1, rest do
    local flag = tonumber(items[i + 2]:match("^%d+%.%d+%.(%d+)$") or "")
    if not flag then return nil end
    if i <= nsec then sec[i] = flag else faq[i - nsec] = flag end
  end
  return sec, faq
end

-- A FAQ that has nothing to show in the reading language, kept in its place so the ones after it keep their numbers
-- (clip ids are "<key>#faqN"): no question, so nothing offers or finds it (Engine.HasQuestion, Engine.DocTexts).
local function blankFaq(f)
  f.q, f.a, f.al, f.it, f.nx, f.answerOnly, f.blank = "", "", {}, nil, nil, true, true
end

local function copy(t)
  local out = {}
  for k, v in pairs(t) do out[k] = v end
  return out
end

-- An entry with no translation to show in a whole pack: it stays in the data, for the places, quests and links that
-- name it, with no text, and nothing leads to it: no name, no search hit, no lore panel (hide; Engine and UI check it),
-- the way the game's people without an entry show.
local function withhold(e)
  e.hide, e.s, e.h, e.sec, e.ang = true, "", nil, {}, nil
  for _, f in ipairs(e.faq or {}) do blankFaq(f) end
end

-- Names, quests and links that lead to withheld entries lead nowhere.
local function prune(db, hidden)
  local idx = db.index or {}
  for _, field in ipairs({ "name", "quest", "questTitle", "area", "mob" }) do
    for k, v in pairs(idx[field] or {}) do
      if hidden[v] then idx[field][k] = nil end
    end
  end
  local function kept(list)
    local out = {}
    for _, k in ipairs(list) do if not hidden[k] then out[#out + 1] = k end end
    return out
  end
  for _, e in pairs(db.entries) do
    if e.rel then e.rel = kept(e.rel) end
  end
  for _, z in pairs(db.zones or {}) do
    if z.b then z.b = kept(z.b) end
  end
end

-- Name, summary, hook, keywords and angles from a translation, over the entry.
local function mergeText(db, key, e, t)
  mergeName(db, key, e, t.n)
  e.s, e.h = t.s or e.s, t.h or e.h
  if t.kw then
    -- Keep the English keywords too, so English names still find the entry.
    local seen, kw = {}, {}
    for _, list in ipairs({ t.kw, e.kw or {} }) do
      for _, k in ipairs(list) do
        if not seen[k] then seen[k] = true; kw[#kw + 1] = k end
      end
    end
    e.kw = kw
  end
  if t.ang and e.ang then
    for target, text in pairs(t.ang) do
      if e.ang[target] then e.ang[target] = text end
    end
  end
end

-- Whole units (P.whole; Mike, 11/1: "translated players shouldn't see english" and "we want to keep translations as
-- their unit so there isn't mismatched complexity to have to think about"). Every entry reads in the language or not
-- at all: its current translation; else the last one the pack shipped, whole, in its own shape (its sections and own
-- FAQs, with the flag each was translated under or ours there, whichever guards more, so text translated from a
-- spoiler never shows outside one); else nothing (withhold). Its appended FAQs show only translated
-- (Lang.MarkUntranslated). keep: entries a translator's test pack edits, left English for it (Lang.ApplyOverlay).
local function filled(v) return type(v) == "string" and v ~= "" end

-- Whether a last shipped translation can show whole: its summary, and each of its sections and own FAQs in full (a
-- community pack may have left a summary empty, which English used to fill).
local function wholeText(t)
  if not filled(t.s) then return false end
  for _, s in ipairs(t.sec or {}) do
    if not (filled(s.t) and filled(s.b)) then return false end
  end
  for _, f in ipairs(t.faq or {}) do
    if not (filled(f.q) and filled(f.a)) then return false end
  end
  return true
end

local function mergeWhole(db, w, merged, touched, keep)
  local older, hidden = 0, {}
  for key, e in pairs(db.entries) do
    local t = w.entries and w.entries[key]
    t = type(t) == "table" and t or nil
    if t and t.fx then mergeFx(e, t.fx) end   -- by id, whatever else changed
    local current = t and t.fp ~= nil and t.fp == Lang.Fingerprint(e)
    local secFlags, faqFlags
    if t and t.fp ~= nil and not current then secFlags, faqFlags = translatedFlags(t.fp, t) end
    if t and (current or secFlags) and touched then touched[key] = true end
    if current then
      merged[key] = true
      mergeText(db, key, e, t)
      for i, s in ipairs(t.sec or {}) do
        if e.sec and e.sec[i] then e.sec[i].t, e.sec[i].b = s.t, s.b end
      end
      local n = 0
      for _, f in ipairs(e.faq or {}) do
        if not f.add then
          n = n + 1
          local tf = t.faq and t.faq[n]
          if tf then f.q, f.a, f.al = tf.q or f.q, tf.a or f.a, tf.al or f.al end
        end
      end
    elseif keep[key] then
      -- a test pack's edits apply over the English, as the translator made them
    elseif secFlags and wholeText(t) then
      older = older + 1
      mergeText(db, key, e, t)
      e.ang = t.ang and copy(t.ang) or nil
      -- Our section's bt (what its spoiler gate says) fits only the same section: same count, same flag.
      local sec, sameSec = {}, #(t.sec or {}) == #(e.sec or {})
      for i, s in ipairs(t.sec or {}) do
        local ours, flag = e.sec and e.sec[i], secFlags[i] or 0
        local sp = ours and (ours.sp or 0) >= flag and ours.sp or flag
        sec[i] = { t = s.t, b = s.b, sp = sp ~= 0 and sp or nil,
          bt = sameSec and ours and ours.sp == sp and ours.bt or nil }
      end
      e.sec = sec
      -- Own FAQs: the translation's, over ours one for one, keeping our marks (gp, rc, it, nx); with another count
      -- they can't be matched to ours or their marks, so they're left off (blank, as an untranslated question is). Our
      -- appended FAQs keep their places either way, so their "#faqN" ids never shift.
      local n = 0
      for _, f in ipairs(e.faq or {}) do
        if not f.add then n = n + 1 end
      end
      local same = n == #(t.faq or {})
      local faq, i = {}, 0
      for j, ours in ipairs(e.faq or {}) do
        local f = copy(ours)
        if not ours.add then
          i = i + 1
          local tf = same and t.faq[i]
          if tf then
            local flag = faqFlags[i] or 0
            local sp = (ours.sp or 0) >= flag and ours.sp or flag
            f.q, f.a, f.al, f.sp = tf.q, tf.a, tf.al or {}, sp ~= 0 and sp or nil
            if ours.sp ~= sp then f.bt = nil end
          else
            blankFaq(f)
          end
        end
        faq[j] = f
      end
      e.faq = faq
      e.ownShape = true   -- its own sections and FAQs: no English recording fits them
    else
      hidden[key] = true
      withhold(e)
      if t and t.n then mergeName(db, key, e, t.n) end   -- the sourced name, for where the data names it
    end
    -- A name the translation left English takes the language's own client name for it, where there is one (P.shown).
    if not hidden[key] and not e.en and w.shown and w.shown[key] then mergeName(db, key, e, w.shown[key]) end
    -- No English questions are offered to carry its English name, so the name heads it in search (Engine.DocTexts):
    -- "who is hogger" still finds him.
    if not hidden[key] and e.en then e.enHead = true end
  end
  if next(hidden) then prune(db, hidden) end
  return older
end

-- Translated text over the English entries, field by field; spoiler flags, links and metadata stay English. A
-- translation whose English moved on keeps its name, summary, keywords and angles, and each section or own FAQ, by
-- position, where our flag there is at least the one it was translated under (so text translated from a spoiler never
-- shows outside one; anything else there stays English). A whole pack (P.whole) keeps each entry whole instead
-- (mergeWhole). Returns how many translations are older than the English.
function Lang.MergeEntries(db, w, merged, touched, keep)
  -- The word-piece vectors that re-rank answers by meaning (Engine:VecOf) are English; over translated text they
  -- mislead ("Was ist die Bruderschaft der Defias?" went to a quest), so a merged pack switches them off.
  if next(w.entries or {}) then db.vectors = nil end
  merged = merged or {}
  if w.whole then return mergeWhole(db, w, merged, touched, keep or {}) end
  local older = 0
  for key, t in pairs(w.entries or {}) do
    local e = db.entries[key]
    if e and touched then touched[key] = true end
    if e and t.fx then mergeFx(e, t.fx) end   -- by id, whatever else changed
    local current = e and t.fp ~= nil and t.fp == Lang.Fingerprint(e)
    local secFlags, faqFlags
    if e and not current and t.fp ~= nil then
      older = older + 1
      secFlags, faqFlags = translatedFlags(t.fp, t)
    end
    if not e then
      -- gone
    elseif t.fp == nil then
      -- the rest of the entry's translation is out of date: only its appended FAQs (above) and its name, the sourced
      -- one, which doesn't depend on the English text
      if t.n then mergeName(db, key, e, t.n) end
    else
      if current then merged[key] = true end
      mergeText(db, key, e, t)
      if current and t.sec and e.sec and #t.sec == #e.sec then
        for i, s in ipairs(t.sec) do
          e.sec[i].t, e.sec[i].b = s.t or e.sec[i].t, s.b or e.sec[i].b
        end
      elseif secFlags and t.sec and e.sec then   -- our English moved on: where it's safe, by position
        for i, s in ipairs(t.sec) do
          local cur = e.sec[i]
          if cur and (cur.sp or 0) >= (secFlags[i] or 0) then cur.t, cur.b = s.t or cur.t, s.b or cur.b end
        end
      end
      local own, owned = 0, {}
      for _, f in ipairs(e.faq or {}) do
        if not f.add then own = own + 1; owned[own] = f end
      end
      if current and t.faq and e.faq and #t.faq == own then
        for i, f in ipairs(t.faq) do
          local o = e.faq[i]
          o.q, o.a, o.al = f.q or o.q, f.a or o.a, f.al or o.al
        end
      elseif faqFlags and t.faq then
        for i, f in ipairs(t.faq) do
          local o = owned[i]
          if o and (o.sp or 0) >= (faqFlags[i] or 0) then o.q, o.a, o.al = f.q or o.q, f.a or o.a, f.al or o.al end
        end
      end
    end
  end
  return older
end

-- A test pack, step 1, before the language pack is merged (fp describes the English): {key = {kw = English keywords}}
-- for each of its entries whose English hasn't changed since the edits were made.
function Lang.OverlayEntries(db, ow)
  local ok = {}
  for key, fp in pairs(ow.fp or {}) do
    local e = db.entries[key]
    if e and fp == Lang.Fingerprint(e) then
      local kw = {}
      for i, k in ipairs(e.kw or {}) do kw[i] = k end
      ok[key] = { kw = kw }
    end
  end
  return ok
end

local function splitList(s)
  local out, seen = {}, {}
  for item in s:gmatch("[^|]+") do
    item = item:match("^%s*(.-)%s*$")
    if item ~= "" and not seen[item] then seen[item] = true; out[#out + 1] = item end
  end
  return out
end

-- Step 2, after the language pack: the test pack's strings over the merged entries, one field each. Returns how many
-- strings were applied and how many were left out because their entry's English changed (or is gone).
function Lang.ApplyOverlay(db, ow, ok)
  local applied, stale = 0, 0
  for id, text in pairs(ow.strings or {}) do
    local key, path = tostring(id):match("^([^/]+)/(.+)$")
    local e = key and db.entries[key]
    local fxid, fg = (path or ""):match("^fx/(%x+)/(%a+)$")
    local fq = fxid and e and fxFaq(e, fxid)
    if type(text) ~= "string" or text == "" or not path then
      -- nothing to apply
    elseif fxid then   -- an appended FAQ, by id: it applies whatever else in the entry changed
      if not fq then
        stale = stale + 1
      elseif fg == "q" or fg == "a" then
        fq[fg] = text
        if fg == "q" then fq.tr = true else fq.ta = true end
        applied = applied + 1
      elseif fg == "al" then
        fq.al = splitList(text)
        applied = applied + 1
      end
    elseif not e or not ok[key] then
      stale = stale + 1
    else
      local f, i, g = path:match("^(%a+)/(%d+)/(%a+)$")
      i = tonumber(i)
      local target = path:match("^ang/(.+)$")
      local own
      if f == "faq" then   -- the i-th of the entry's own FAQs (appended ones stay English, as in Fingerprint)
        local n = 0
        for _, q in ipairs(e.faq or {}) do
          if not q.add then n = n + 1; if n == i then own = q; break end end
        end
      end
      local done = true
      if path == "n" then
        if text ~= e.n then e.en = e.en or e.n end   -- the English name, so a list search finds either
        e.n = text
        if not db.index.name[lower(text)] then db.index.name[lower(text)] = key end
        local typ, rest = key:match("^(%a+):(.+)$")
        if ZONE_TYPES[typ or ""] and db.zones and db.zones[rest] then
          local z = db.zones[rest]
          if text ~= z.n then z.en = z.en or z.n end
          z.n = text
        end
      elseif path == "s" or path == "h" then
        e[path] = text
      elseif path == "kw" then
        local kw, seen = {}, {}
        for _, list in ipairs({ splitList(text), ok[key].kw }) do
          for _, k in ipairs(list) do
            if not seen[k] then seen[k] = true; kw[#kw + 1] = k end
          end
        end
        e.kw = kw
      elseif f == "sec" and e.sec and e.sec[i] and (g == "t" or g == "b") then
        e.sec[i][g] = text
      elseif own and (g == "q" or g == "a") then
        own[g] = text
      elseif own and g == "al" then
        own.al = splitList(text)
      elseif target and e.ang and e.ang[target] then
        e.ang[target] = text
      else
        done = false   -- a path this entry doesn't have
      end
      if done then applied = applied + 1 end
    end
  end
  return applied, stale
end

-- After the merge, in a translated reading language: the appended FAQs whose question is still English get untr, so
-- the engine offers translated questions ahead of them (Engine.RankedFaq) until a translator gets to them. In a whole
-- pack (P.whole) one shows only with its question and answer translated: the others are blanked in place.
function Lang.MarkUntranslated(db, whole)
  local n = 0
  for _, e in pairs(db.entries) do
    for _, f in ipairs(e.faq or {}) do
      if not f.add or f.blank then
        -- nothing to mark
      elseif whole and not (f.tr and f.ta) then
        blankFaq(f)
        n = n + 1
      elseif not whole and not f.tr then
        f.untr, n = true, n + 1
      end
    end
  end
  return n
end

-- Login: find and load the packs the settings call for, before the engine is built. Leaves ns.lang = {locale, name,
-- client, notes}; notes are chat lines for Core to print.
local function init(lang)
  local Packs, db = ns.Packs, ns.DB
  Packs.Scan()
  local client = lang.client
  local want, auto = Lang.Wanted()
  Lang.SetDot(want)
  local function note(fmt, ...) lang.notes[#lang.notes + 1] = string.format(fmt, ...) end

  -- quiet: say nothing when no pack is installed (automatic on a client nobody has translated for yet, or client
  -- names while the player reads another language). An installed pack for the reading language that can't load is
  -- always worth a line.
  local function load(locale, quiet)
    if ENGLISH[locale] then return nil end
    local rec = packFor(locale)
    if not rec then
      if not quiet then note(L["No %s language pack is installed; using English."], locale) end
      return nil
    end
    local w, reason = Packs.Load(rec.name)
    -- A pack that looked loadable but fails: the language's other pack, if it has one that may load (each failure
    -- marks one pack, so this ends).
    while not w do
      rec.loadable, rec.reason = false, reason
      local other = packFor(locale)
      if not other or other.loadable == false then break end
      rec = other
      w, reason = Packs.Load(rec.name)
    end
    if not w then
      if not quiet or locale == want then
        note(L["The %s language pack can't load (%s); using English."], rec.languageName or locale, Lang.Reason(reason))
      end
    end
    return w, rec
  end

  -- A translator's test pack for the reading language; with one, a missing language pack isn't worth a note.
  local orec = not ENGLISH[want] and overlayFor(want) or nil

  -- Client names first: they describe the game client, whichever language the player reads.
  local cw, crec = load(client, auto or want ~= client or orec ~= nil)
  if cw then Lang.MergeNames(db, cw) end
  if not ENGLISH[client] then lang.areaNames = { Lang.ClientAreaNames(db) } end   -- the client's own, after the pack's
  local tw, trec = cw, crec
  if want ~= client then tw, trec = load(want, orec ~= nil) end
  if ENGLISH[want] then return end
  local ow
  if orec then
    local reason
    ow, reason = Packs.Load(orec.name)
    if not ow then
      orec.loadable, orec.reason = false, reason
      note(L["Your test translations can't load (%s)."], Lang.Reason(reason))
    end
  end
  if not tw and not ow then return end
  local rec = (tw and trec) or orec
  -- A failure halfway through the merge must not leave English complete hashes beside translated text.
  db.fullclips, db.fullclipsLocale = {}, rec.locale

  local overlayOK = ow and Lang.OverlayEntries(db, ow)   -- before the merge: fp is over the English
  for k, v in pairs((tw and tw.ui) or {}) do rawset(L, k, Lang.Keys(Lang.Dotted(v))) end
  for k, v in pairs((ow and ow.ui) or {}) do
    if type(v) == "string" and v ~= "" then rawset(L, k, Lang.Keys(Lang.Dotted(v))) end
  end
  for new, old in pairs(Lang.REWORDED) do
    if rawget(L, new) == nil and rawget(L, old) ~= nil then rawset(L, new, rawget(L, old)) end
  end
  local merged, touched = {}, {}
  lang.merging = touched   -- every entry the merge has changed so far, should it fail partway (Lang.Init)
  if tw then
    lang.shown = tw.shown   -- the reading language's own client names, for display (Lang.Shown)
    local older = Lang.MergeEntries(db, tw, merged, touched, overlayOK)
    if ns.debug and older > 0 then note("%d translated entries are older than the English: kept where safe", older) end
    if tw.stop and ns.Engine then ns.Engine.AddStopWords(tw.stop) end
    -- A frozen pack's search index says itself which data it was built over (refreshed with our data while the
    -- community's text in the pack stays as it is); other packs say it once, for the whole pack.
    local built = (type(tw.search) == "table" and tw.search.dataVersion) or tw.dataVersion or trec.dataVersion
    if tw.search and built == db.version then
      db.search = tw.search
    else
      db.search = nil   -- Engine.new rebuilds it over the merged text (slower login)
      if built ~= db.version then
        note(L["The %s language pack was made for a different version of Lore Forever; update it for faster loading."],
          trec.languageName or trec.locale)
      end
    end
  else
    db.search = nil   -- a test pack alone: the English index won't find the translated text
  end
  if ow then
    local applied, stale = Lang.ApplyOverlay(db, ow, overlayOK)
    if applied > 0 then
      db.search = nil    -- the prebuilt index is over the pack's text, not the test pack's
      db.vectors = nil   -- and the English word-piece vectors don't fit translated text (see MergeEntries)
    end
    note(L["Your test translations: %d lines in use, %d left out (the English changed)."], applied, stale)
    lang.overlay = orec.name
  end
  Lang.MarkUntranslated(db, tw and tw.whole)
  -- Voice packs match recordings to the text by clipHash: the pack's hashes (for recordings in this language) replace
  -- the English ones, and Voice only picks packs in the reading language. Voice.Init runs after this. The answers
  -- packs' hashes (answerHash, LOR-227) too.
  db.clipHash = (tw and tw.clipHash) or {}
  db.answerHash = (tw and tw.answerHash) or {}
  -- Complete stories have their own hash. Only a translation that merged, current or older but still shown (LOR-1054),
  -- may validate a recording, and only while the shown text is that translation's, section by section: an overlay that
  -- changes narrated text cannot reuse a built complete-story receipt. The pack's hash is over the sections that are
  -- safe today, so a recording made when other sections were safe matches nothing.
  for key, hash in pairs((tw and tw.fullclips) or {}) do
    local entry, translated = db.entries[key], tw.entries and tw.entries[key]
    if touched[key] and translated and entry and entry.n == translated.n and entry.s == translated.s then
      local same = type(entry.sec) == "table" and type(translated.sec) == "table" and #entry.sec == #translated.sec
      for i, section in ipairs(same and entry.sec or {}) do
        if (section.sp or 0) == 0 and section.b ~= translated.sec[i].b then same = false; break end
      end
      if same then db.fullclips[key] = hash end
    end
  end
  lang.merged, lang.merging = merged, nil   -- scoped contributed recordings require text that actually merged
  lang.locale, lang.name, lang.pack = rec.locale, rec.languageName or rec.locale, rec.name
  ns.readingLocale = rec.locale
end


-- Applied edition identity is frozen at login; changing settings never mixes a live page and another voice.
function Lang.Selected()
  local id = settings().edition
  return type(id) == "string" and id ~= "" and ("edition:" .. id) or (settings().language or "auto")
end

function Lang.EditionKey()
  local e = ns.lang and ns.lang.edition
  return e and (e.id .. ":" .. (e.version or "unavailable")) or "stock"
end

function Lang.FaqID(key, idx)
  local e = ns.DB and ns.DB.entries[key]
  local f = e and e.faq and e.faq[idx]
  return key .. "#faq" .. tostring(f and f.i or idx)
end

function Lang.FaqIndex(key, original)
  original = tonumber(original)
  if not (ns.lang and ns.lang.edition) then return original end
  local e = ns.DB and ns.DB.entries[key]
  for i, f in ipairs(e and e.faq or {}) do if f.i == original then return i end end
end

function Lang.FaqNumber(key, idx)
  local e = ns.DB and ns.DB.entries[key]
  local f = e and e.faq and e.faq[idx]
  return f and f.i or idx
end

-- Everything an edition replaces, so an edition that can't be used gives back our own data (and the language the
-- settings ask for) rather than an empty add-on.
local EDITION_FIELDS = { "entries", "zones", "storylines", "index", "clipHash", "answerHash", "clipNarrator",
  "fullclips", "fullclipsLocale", "questClip", "questClipAlt", "questVoice", "search", "vectors", "count" }
local function keepStock(db)
  local saved = {}
  for _, k in ipairs(EDITION_FIELDS) do saved[k] = db[k] end
  return saved
end
local function restoreStock(db, saved)
  for _, k in ipairs(EDITION_FIELDS) do db[k] = saved[k] end
end

local function emptyEdition(db)
  db.entries, db.zones, db.storylines = {}, {}, {}
  db.index = { name = {}, quest = {}, questTitle = {}, area = {}, zone = {}, mob = {}, item = {}, story = {} }
  db.clipHash, db.answerHash, db.clipNarrator, db.fullclips, db.questClip, db.questClipAlt, db.questVoice = {}, {}, {}, {}, {}, {}, {}
  db.search, db.vectors, db.count = nil, nil, 0
end

local function text(s) return type(s) == "string" and s:find("%S") ~= nil end
local function hash(s) return type(s) == "string" and #s == 6 and s:match("^%x+$") ~= nil end

-- A contributor edition is the contributor's text and voice together (Mike, 10/12: our text changing must never
-- hide it). Each entry shows the edition's own words, whatever our English says now; the English entry is needed
-- only for where it belongs (type, zone, links). An entry gone from our data has nowhere to show, so it stays out.
-- Spoiler guards only ever add up: an answer keeps its recorded guard, and ours where that answer's place has one.
function Lang.ApplyEdition(db, pair)
  local original, index, oldZones = db.entries, db.index, db.zones or {}
  emptyEdition(db)
  db.fullclipsLocale = pair.locale
  for key, t in pairs(pair.text.entries) do
    local old = original[key]
    if type(t) == "table" and old and text(t.s) then
      -- Only supplied prose belongs to this edition. Metadata is copied separately, never stock prose/FAQ aliases.
      local e = { n = text(t.n) and t.n or L["Story"], en = old.en or old.n, s = t.s, sec = {}, faq = {},
        t = old.t, z = old.z, m = old.m, fv = old.fv, src = old.src, rel = {} }
      local seen = {}
      for _, f in ipairs(type(t.faq) == "table" and t.faq or {}) do
        local i = type(f) == "table" and tonumber(f.i)
        local source = i and old.faq and old.faq[i]
        if i and i % 1 == 0 and i >= 1 and not seen[i] and text(f.a) and f.answerOnly == true then
          seen[i] = true
          local guard = math.max(tonumber(f.sp) or 0, tonumber(source and source.sp) or 0)
          e.faq[#e.faq + 1] = { q = string.format(L["Answer %d"], i), a = f.a, h = f.h, i = i,
            answerOnly = true, sp = guard > 0 and guard or nil }
          local all = pair.text.answerHash[key]
          local expected = type(all) == "string" and all:sub(i * 6 - 5, i * 6)
          if hash(f.h) and expected == f.h then db.clipHash[key .. "#faq" .. i] = f.h end
        end
      end
      table.sort(e.faq, function(a, b) return a.i < b.i end)
      db.entries[key], db.count = e, db.count + 1
      if hash(t.h) and pair.text.clipHash[key] == t.h then db.clipHash[key] = t.h end
    end
  end
  -- Retain only names/IDs that lead to visible text. Zone groups can retain visible children without a zone story.
  for _, field in ipairs({ "name", "quest", "questTitle", "area", "mob", "npcId", "itemId", "mapId" }) do
    db.index[field] = db.index[field] or {}
    for k, v in pairs(index[field] or {}) do if db.entries[v] then db.index[field][k] = v end end
  end
  db.index.areaName = index.areaName
  for key, e in pairs(db.entries) do
    db.index.name[lower(e.n)] = key
    for _, k in ipairs(original[key].rel or {}) do if db.entries[k] then e.rel[#e.rel + 1] = k end end
    if e.z and oldZones[e.z] then
      local z, ze = oldZones[e.z], db.entries["zone:" .. e.z]
      local bosses = {}
      for _, k in ipairs(z.b or {}) do if db.entries[k] then bosses[#bosses + 1] = k end end
      db.zones[e.z] = { n = ze and ze.n or L["Place"], en = z.en or z.n, t = z.t, lv = z.lv, tier = z.tier, fa = z.fa, b = bosses }
    end
  end
  for k, z in pairs(index.zone or {}) do if db.zones[z] then db.index.zone[k] = z end end
  if not ENGLISH[Lang.ClientLocale()] then Lang.ClientAreaNames(db) end
  -- Item requirements are mechanical quest IDs; omit IDs whose text is hidden.
  for name, rec in pairs(index.item or {}) do
    local kept = {}
    for field, ids in pairs(rec) do
      if type(ids) == "table" then
        local list = {}
        for _, id in ipairs(ids) do if db.index.quest[id] then list[#list + 1] = id end end
        if #list > 0 then kept[field] = list end
      end
    end
    if next(kept) then db.index.item[name] = kept end
  end
end

-- The normal language path: the language the settings ask for, English when it has no pack. A broken pack must not
-- take the add-on down with it: report it and carry on with what loaded.
local function stockLanguage(lang)
  local ok, err = pcall(init, lang)
  if not ok then
    lang.notes[#lang.notes + 1] = string.format(L["The language pack failed to load (%s); some text may be English."],
      tostring(err))
    -- The add-on stays in English, but what merged before the failure is translated text that still has the English
    -- recordings' hashes: drop those, so an English voice never reads over German words (LOR-620). Those entries show as
    -- text; the rest stays English, recordings and all.
    local db, merging = ns.DB, lang.merging
    lang.merging = nil
    for _, hashes in ipairs({ merging and db and db.clipHash or {}, merging and db and db.answerHash or {} }) do
      for id in pairs(hashes) do
        if merging[id:match("^(.-)#faq%d+$") or id] then hashes[id] = nil end
      end
    end
  end
  if ns.Theme and ns.Theme.SetLanguageFonts then ns.Theme.SetLanguageFonts(lang.locale) end
end

-- The chosen edition can't be used (a half missing, disabled or of another version): say so, and run in the language
-- the settings ask for, as if no edition were chosen, never an empty add-on. Options keeps the edition chosen and
-- offers the reload that brings it back once both halves are there (Lang.NeedsReload).
local function editionUnavailable(lang, id)
  lang.edition, lang.stock, lang.editionUnavailable = nil, nil, id
  lang.locale, lang.name, lang.pack = "enUS", nil, nil
  ns.readingLocale = nil
  lang.notes[#lang.notes + 1] = L["Edition unavailable. Reinstall or enable both matching components, or choose another edition in Options and reload."]
  stockLanguage(lang)
end

-- Mid-session (every Voice.Resolve/HasAudio and UI.ShowEntry): the pair that was applied at login is still there and the
-- same. If not, what's on screen and playing is the edition's, so it all stops and the add-on goes on in the normal
-- language with our own data. Returns false then, so the caller does nothing this once.
function Lang.ValidateEdition()
  local lang = ns.lang
  local e = lang and lang.edition
  if not e then return true end
  local pair = ns.Packs.EditionPair(e.id)
  if pair and pair.version == e.version and pair.textName == e.textName and pair.voiceName == e.voiceName then return true end
  local stock, from = lang.stock, #lang.notes
  -- The chat so far is the edition's: saved under its key (UI.Archive reads Lang.EditionKey), before the edition goes,
  -- or reopening it later would show its words under another voice.
  if ns.UI and ns.UI.frame and ns.UI.Archive then ns.UI.Archive() end
  lang.edition = nil   -- (everything below sees the add-on as no longer in the edition)
  if stock then restoreStock(ns.DB, stock) else emptyEdition(ns.DB) end
  local english = ns.DB.search
  editionUnavailable(lang, e.id)
  for i = from + 1, #lang.notes do
    DEFAULT_CHAT_FRAME:AddMessage("|cffffd100Lore Forever:|r " .. lang.notes[i])
  end
  if ns.Voice then
    ns.Voice.Stop()
    ns.Voice.ready, ns.Voice.autoToken = false, nil
    ns.Voice.lastClip = nil
  end
  if ns.UI then
    ns.UI.progress, ns.UI.resumeTarget, ns.UI.activeTarget = {}, nil, nil
    ns.UI.speaking, ns.UI.playingId = false, nil
    ns.UI.playToken = nil
    ns.UI.msgs, ns.UI.blocks = {}, {}
    ns.UI.historyId = nil   -- the next chat is a new one, not the edition's saved one updated in place
    if ns.UI.pl then ns.UI.pl.items, ns.UI.pl.pos, ns.UI.pl.state, ns.UI.pl.token = {}, 0, "paused", nil end
  end
  if ns.engine then
    ns.engine = ns.Engine.new(ns.DB, english)
    if ns.UI then ns.UI.engine = ns.engine end
  end
  if ns.Voice then pcall(ns.Voice.Refresh) end   -- the normal voice list, in the language now shown
  if ns.UI and ns.UI.frame then
    ns.UI.SetNext({})
    ns.UI.HideCompletion()
    ns.UI.Render()
  end
  return false
end

function Lang.Init()
  local lang = { locale = "enUS", client = Lang.ClientLocale(), notes = {} }
  ns.lang = lang
  Lang.SetDot()   -- the client's own alphabet; init adds the reading language's
  lang.selection = Lang.Selected()
  local id = settings().edition
  if id then
    ns.Packs.Scan()
    local ok, pair = pcall(ns.Packs.EditionPair, id)
    if ok and pair then
      local stock = keepStock(ns.DB)
      lang.edition, lang.locale, lang.name, lang.pack = pair, pair.locale, pair.name, pair.textName
      ns.readingLocale = pair.locale
      if pcall(Lang.ApplyEdition, ns.DB, pair) then
        lang.stock = stock   -- our own data, should the pair stop being usable this session (Lang.ValidateEdition)
        return lang
      end
      restoreStock(ns.DB, stock)
    end
    editionUnavailable(lang, id)
    return lang
  end
  stockLanguage(lang)
  return lang
end
