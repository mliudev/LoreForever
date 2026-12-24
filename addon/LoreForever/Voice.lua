-- Read lore aloud with the recorded narration in the voice packs: as you arrive, at quest givers, on flights and
-- whenever you press play. Recordings only: what no voice has recorded stays as text. The game's own text-to-speech is
-- never used (Mike, 2026-10-05: now that the narrators have recorded everything, players found it jarring).

local _, ns = ...
local Voice = {}
ns.Voice = Voice
local L = ns.L
local function tr(new, ...)
  if ns.Lang and ns.Lang.Reworded then
    local old = ns.Lang.Reworded(new, ...)
    if old then return old end
  end
  return L[new]
end

local function S() return (LoreForeverDB and LoreForeverDB.settings) or {} end

-- WoW playback stays at normal speed. Existing saved preferences are left intact.
Voice.PLAYBACK_RATES = { 1 }
function Voice.PlaybackRate() return 1 end

-- /lore debug: log a recording that won't play to chat, for diagnosing narration on a new client.
local function dbg(...)
  if not ns.debug then return end
  local parts = {}
  for i = 1, select("#", ...) do parts[#parts + 1] = tostring((select(i, ...))) end
  DEFAULT_CHAT_FRAME:AddMessage("|cff88ccffLore Forever voice:|r " .. table.concat(parts, " "))
end
Voice.dbg = dbg

-- Text without colour codes, hyperlinks and escaped pipes (labels, and the length a narration's text runs).
function Voice.Plain(text)
  return (tostring(text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h(.-)|h", "%1")
    :gsub("||", "|"):gsub("%s+", " "))
end

-- Recorded narration comes from voice packs (see Packs.lua). The player keeps an ordered list of voices (voiceOrder,
-- with "auto" standing for the default pack of the reading language) and can untick some (voiceOff). Each clip plays
-- from the first ticked voice that has a current recording of it, then nothing (what no voice recorded stays as
-- text). Our narrators' clips are used only while they were recorded from the current text (the hash matches
-- ns.DB.clipHash), so a recording never contradicts the page; a community pack's clips carry the words they were
-- recorded from and always play with them (Voice.ScopedClip). Packs are partial: most cover only some clips.
local DEFAULT_PACK = "LoreForever_Voice_Default"
local QUEST_GIVERS = "LoreForever_Voice_QuestGivers"   -- the quest givers' voices (LOR-225, see giverClip)
-- The rest of them, for the quests of levels 21-40, 41-55 and 56+ (one pack would be too big for CurseForge): the same voices,
-- a clip is in exactly one of the four. Only the first has a pack in another language. Before them, the starting
-- zones' share of the first, inside the main download (LOR-1408): a copy of its recordings, so a player with only the
-- add-on hears the givers there, and one clip plays whichever of the two packs has it.
local QUEST_GIVER_PACKS = { QUEST_GIVERS .. "_Start", QUEST_GIVERS, QUEST_GIVERS .. "2", QUEST_GIVERS .. "3", QUEST_GIVERS .. "4" }
Voice.GiverPacks = QUEST_GIVER_PACKS
local NPC_GREETINGS_PACK = "LoreForever_Voice_NpcGreetings"
Voice.NPC_GREETINGS_PACK = NPC_GREETINGS_PACK
-- Where players get voice packs (the site's Downloads page). Players type it, so keep it short.
Voice.DOWNLOADS = "loreforeverwow.com/downloads"
local AUTO = "auto"
local NATIVE_NAMES = { enUS = "English", enGB = "English", deDE = "Deutsch", frFR = "Français", esES = "Español",
  esMX = "Español (Latinoamérica)", ptBR = "Português (Brasil)", itIT = "Italiano", ruRU = "Русский", koKR = "한국어",
  zhCN = "简体中文", zhTW = "繁體中文", ukUA = "Українська",
  roRO = "Română", svSE = "Svenska", bgBG = "Български", nlNL = "Nederlands", huHU = "Magyar",
  plPL = "Polski", daDK = "Dansk", trTR = "Türkçe", jaJP = "日本語", arSA = "العربية" }

-- A language's own name, or its English name where this client's font can't draw it (Packs.LanguageName).
local LANGUAGES = setmetatable({}, { __index = function(_, locale)
  if NATIVE_NAMES[locale] then return ns.Packs.LanguageName(locale, NATIVE_NAMES[locale]) end
end })

local function readingLocale() return ns.readingLocale or "enUS" end
-- Same language, whatever the region: enGB recordings suit English text (the clip hashes still decide per clip).
local function sameLanguage(a, b) return (a or "enUS"):sub(1, 2) == (b or "enUS"):sub(1, 2) end
local function say(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffffd100Lore Forever:|r " .. msg) end
Voice._say = say

-- The chat's "now playing" line stays in chat after its story ends: on stream (11/17, 20:59, LOR-1568) Mike read
-- "now playing: Corrahn's Dagger" two minutes after its 13 s had played, beside a player saying "Nothing playing", and
-- took the add-on for blocked; its [Stop] would have started the story over. Once the story is over the line says
-- so, in place, without Stop. Only the newest such line is followed; a client or chat add-on without the chat box's
-- TransformMessages leaves it as it was.
-- The client's TransformMessages (ScrollingMessageFrameMixin) hands both functions each line unpacked (message, r, g,
-- b, ...: the message a string, not the entry) and builds the new line from what the transform returns, so it returns
-- the new message and everything after it untouched (the Architect, #4549). The client stamps the rewritten line anew,
-- so in a faded chat box it shows again for a moment: "played" is worth that look.
-- The client asks about every line in the chat's history, other players' too, and some it keeps secret (chat in an
-- instance or in combat): their type says "string" but reading one raises, and the client shows that error to the
-- player through its own handler, past our pcall, once a line each time (LOR-1603: 46 in 7 hours). Ours is never
-- secret, so a secret line is simply not it.
local nowLine
local function pastNowLine()
  local n, f = nowLine, DEFAULT_CHAT_FRAME
  nowLine = nil
  if not (n and f and f.TransformMessages) then return end
  pcall(f.TransformMessages, f, function(message)
    return ns.Context.Usable(message) and type(message) == "string" and message:find(n.text, 1, true) ~= nil
  end, function(message, ...)
    local s, e = message:find(n.text, 1, true)
    return message:sub(1, s - 1) .. n.past .. message:sub(e + 1), ...
  end)
end

-- Post `text`, a whole "now playing" chat line; it turns into `past` once `on()` is false (Voice.NowPlayingCheck).
function Voice.SayNowPlaying(text, past, on)
  pastNowLine()
  DEFAULT_CHAT_FRAME:AddMessage(text)
  nowLine = { text = text, past = past, on = on }
end

-- UI.UpdateListen, after every change to what plays.
function Voice.NowPlayingCheck()
  if nowLine and not nowLine.on() then pastNowLine() end
end

local function cvar(name)
  local get = (_G.C_CVar and C_CVar.GetCVar) or _G.GetCVar
  if not get then return nil end
  local ok, v = pcall(get, name)
  return ok and v or nil
end

local function setCvar(name, value)
  local set = (_G.C_CVar and C_CVar.SetCVar) or _G.SetCVar
  if not set then return false end
  local ok, done = pcall(set, name, value)
  return ok and done ~= false
end

function Voice.SoundInBackground()
  local v = cvar("Sound_EnableSoundWhenGameIsInBG")
  return v == "1" or v == 1 or v == true
end

function Voice.SetSoundInBackground(on)
  return setCvar("Sound_EnableSoundWhenGameIsInBG", on and "1" or "0")
end

-- The game's sound channels a recording can play on (Options > Narration voices > Play voices on, LOR-315; a player on
-- Discord, 2026-10-05: "having the VO come out of the SFX or Music channel ... we can control gain better"), in
-- Options' order. Each has its volume and its switch in System > Sound (Master has no switch of its own: Enable Sound
-- is everything's), and the GlobalStrings its sliders and tick boxes are labelled with there.
local CHANNELS = {
  Dialog = { volume = "Sound_DialogVolume", switch = "Sound_EnableDialog", name = "DIALOG_VOLUME", switchName = "ENABLE_DIALOG" },
  SFX = { volume = "Sound_SFXVolume", switch = "Sound_EnableSFX", name = "FX_VOLUME", switchName = "ENABLE_SOUNDFX" },
  Music = { volume = "Sound_MusicVolume", switch = "Sound_EnableMusic", name = "MUSIC_VOLUME", switchName = "ENABLE_MUSIC" },
  Ambience = { volume = "Sound_AmbienceVolume", switch = "Sound_EnableAmbience", name = "AMBIENCE_VOLUME",
    switchName = "ENABLE_AMBIENCE" },
  Master = { volume = "Sound_MasterVolume", name = "MASTER_VOLUME" },
}
Voice.CHANNELS = { "Dialog", "SFX", "Music", "Ambience", "Master" }

-- The channel recordings are set to play on: a CHANNELS key, Dialog (as before LOR-315) unless Options says another.
function Voice.ChannelChoice()
  local key = S().voiceChannel
  return CHANNELS[key] and key or "Dialog"
end

-- A channel's name as the game's Sound settings show it, in the game's language (its volume slider's label; with
-- `switch`, its on/off tick box's), or ours where the client has none.
function Voice.ChannelName(key, switch)
  local ch = CHANNELS[key] or CHANNELS.Dialog
  local game = _G[switch and ch.switchName or ch.name]
  if type(game) == "string" and game ~= "" then return game end
  local ours = switch and { Dialog = L["Dialog"], SFX = L["Sound Effects"], Music = L["Music"], Ambience = L["Ambient Sounds"] }
    or { Dialog = L["Dialog"], SFX = L["Effects"], Music = L["Music"], Ambience = L["Ambience"], Master = L["Master Volume"] }
  return ours[key] or ours.Dialog
end

-- The game's sound switches (System > Sound): "all" with Enable Sound off (nothing plays), "channel" with the chosen
-- channel's own switch off (the game refuses sounds on it: PlaySoundFile fails, so with Dialog off narration fell back
-- to Read aloud, or silence, without a word: Discord #general, 2026-10-04), else nil.
function Voice.SoundOff()
  if cvar("Sound_EnableAllSound") == "0" then return "all" end
  local switch = CHANNELS[Voice.ChannelChoice()].switch
  if switch and cvar(switch) == "0" then return "channel" end
end

-- The channel a recording plays on: the chosen one, or Master while the game has it switched off (the player
-- installed a narrator, and muting the game's NPC chatter, say, shouldn't silence it). Read as each one starts, so a
-- new choice applies from the next recording and never restarts the one playing.
function Voice.Channel() return Voice.SoundOff() == "channel" and "Master" or Voice.ChannelChoice() end
local function channel() return Voice.Channel() end

-- Options > Voice volume (LOR-295) is the chosen channel's own volume in System > Sound, read and set directly:
-- our recordings follow it, and so does everything else the game plays on that channel. Nothing changes it while a
-- recording plays and only the channel choice is saved, so whatever happens to the add-on (a crash, uninstalling it)
-- the player's settings are the ones they chose. With the chosen channel switched off our recordings play on Master
-- (Voice.Channel), whose volume Lore Forever leaves alone unless Master is the channel chosen.

-- The chosen channel's volume (or `key`'s) as a whole percent, and whether the client said (100, its default, when
-- it doesn't).
function Voice.Volume(key)
  local v = tonumber(cvar((CHANNELS[key or Voice.ChannelChoice()] or CHANNELS.Dialog).volume))
  if not v then return 100, false end
  return math.max(0, math.min(100, math.floor(v * 100 + 0.5))), true
end

-- Set the chosen channel's volume to `pct` percent, for good, as the game's own slider for it does. Returns true if
-- the game took it.
function Voice.SetVolume(pct)
  pct = tonumber(pct)
  if not pct then return false end
  pct = math.max(0, math.min(100, math.floor(pct + 0.5)))
  return setCvar(CHANNELS[Voice.ChannelChoice()].volume, tostring(pct / 100))
end

-- LOR-1846: Reversible global narration mute (preserves voiceOrder, voiceOff, and onDemand).
function Voice.IsMuted()
  return S().narrationMuted == true
end

function Voice.SetMuted(on)
  on = on and true or false
  if type(LoreForeverDB) == "table" then
    LoreForeverDB.settings = type(LoreForeverDB.settings) == "table" and LoreForeverDB.settings or {}
    LoreForeverDB.settings.narrationMuted = on
  end
  if on then
    Voice.autoToken, Voice.greetToken = nil, nil
    if ns.GossipVoice then ns.GossipVoice.greetToken = nil end
    if ns.UI and ns.UI.frame and ns.UI.StopAll then
      ns.UI.StopAll(true)
    else
      Voice.Stop()
    end
  end
  if ns.SetButtonMuted then ns.SetButtonMuted(on) end
  if ns.UI and ns.UI.UpdateListen and ns.UI.frame then ns.UI.UpdateListen() end
  if ns.Hooks and ns.Hooks.UpdateQuestPlayButton then ns.Hooks.UpdateQuestPlayButton() end
  local p = ns.Options and ns.Options.panel
  if p and p.SyncMuted then p.SyncMuted() end
  return on
end

Voice.active, Voice.chain, Voice.stats, Voice.total, Voice.provided, Voice.servedBy = {}, {}, {}, 0, {}, {}
Voice.questPaths, Voice.questServed = {}, {}   -- quest dialogue picked for an open quest window (Voice.QuestClip)
Voice.gossipPaths, Voice.gossipServed = {}, {}   -- gossip dialogue picked for an open gossip window (GossipVoice)
Voice.questWords = {}   -- what it reads, when that isn't the window's text (a recording in another language, Voice.QuestClip)
Voice.questTitles = {}  -- and the quest's title in that language, for the subtitles and the player

-- Put a voice first in the list and tick it, along with the default voice (what choosing a voice always meant: that
-- voice, then the default for the rest). "none" unticks every voice.
local function apply(s, value)
  if value == "none" then
    for _, k in ipairs(s.voiceOrder) do s.voiceOff[k] = true end
    return
  end
  for i = #s.voiceOrder, 1, -1 do
    if s.voiceOrder[i] == value then table.remove(s.voiceOrder, i) end
  end
  table.insert(s.voiceOrder, 1, value)
  s.voiceOff[value], s.voiceOff[AUTO] = nil, nil
end

-- The voice settings, set up on first use. Installs from before the list saved one voice (voicePack): it becomes
-- the top of the list, and Voice.migrated tells Init to add the other installed voices quietly at the bottom.
local function prefs()
  local s = S()
  local created = false
  if type(s.voiceOrder) ~= "table" then s.voiceOrder, created = {}, true end
  if type(s.voiceOff) ~= "table" then s.voiceOff = {} end
  -- A saved list with holes, repeats or junk in it (edited by hand, an old bug) becomes a plain list of names.
  local idx, clean, seen = {}, {}, {}
  for i, k in pairs(s.voiceOrder) do
    if type(i) == "number" and type(k) == "string" then idx[#idx + 1] = i end
  end
  table.sort(idx)
  for _, i in ipairs(idx) do
    local k = s.voiceOrder[i]
    if not seen[k] then seen[k], clean[#clean + 1] = true, k end
  end
  if not seen[AUTO] then clean[#clean + 1] = AUTO end   -- the default voice always has a place
  s.voiceOrder = clean
  if s.voicePack ~= nil then
    local old = s.voicePack
    s.voicePack = nil
    apply(s, old)
    if created then Voice.migrated = true end
  end
  return s
end
Voice.Prefs = prefs

-- The voice the old one-voice picker shows: the first ticked one in the list ("auto", a pack name), or "none".
function Voice.Current()
  if ns.lang and ns.lang.edition then
    return S().editionVoiceOff and "none" or ns.lang.edition.voiceName or "none"
  end
  local s = prefs()
  for _, k in ipairs(s.voiceOrder) do
    if not s.voiceOff[k] then return k end
  end
  return "none"
end

-- Where a pack keeps a clip: zone:stormwind -> Audio\zone_stormwind.mp3, zone:stormwind#faq3 -> ...__faq3.mp3,
-- quest:176#detail -> ...\quest_176__detail.mp3 (lore.clips.stem).
function Voice.ClipPath(pack, id, ext)
  local stem = (id:gsub("#", "__"):gsub("[^%w%-_]", "_"))
  return "Interface\\AddOns\\" .. pack .. "\\Audio\\" .. stem .. "." .. (ext or "mp3")
end

function Voice.ParseQuestClip(id)
  if type(id) ~= "string" then return end
  local qid, part, var = id:match("^quest:(%d+)#(%a+):([mf])$")
  if not qid then qid, part = id:match("^quest:(%d+)#(%a+)$") end
  if not qid or (part ~= "detail" and part ~= "progress" and part ~= "complete" and part ~= "objectives") then
    return
  end
  return qid, part, var
end

-- A quest giver's words (quest:176#detail, #progress, #complete, #objectives, optionally :m/:f for UnitSex("player")),
-- not a lore narration (nor a quest's spoken title/faq/section).
local function isQuestClip(id)
  return Voice.ParseQuestClip(id) ~= nil
end

local function questClipBase(id)
  local qid, part = Voice.ParseQuestClip(id)
  return qid and ("quest:" .. qid .. "#" .. part) or id
end

function Voice.QuestHashMatches(id, hash)
  if type(hash) ~= "string" or hash == "" then return false end
  local db = ns.DB
  if not db then return false end
  return (type(db.questClip) == "table" and db.questClip[id] == hash)
    or (type(db.questClipAlt) == "table" and db.questClipAlt[id] == hash)
    or false
end

local function playerPronounSuffix()
  local sex = ns.Giver and ns.Giver.Sex and ns.Giver.Sex("player")
  if not sex and _G.UnitSex then
    local ok, raw = pcall(UnitSex, "player")
    if ok and ns.Context.Usable(raw) and type(raw) == "number" then sex = raw end
  end
  if sex == 2 then return ":m" end
  if sex == 3 then return ":f" end
  return nil
end
local function isNpcVoiceClip(id)
  return type(id) == "string" and id:sub(1, 9) == "npcvoice:"
end
local function isNpcGreetingPack(name)
  return type(name) == "string" and Voice.KeyOf(name) == NPC_GREETINGS_PACK
end
Voice.IsNpcGreetingPack = isNpcGreetingPack

-- A story's spoken title or section heading (<key>#title, <key>#head<n>: lore.titles) is part of its story, never a
-- recording of its own: no count includes it (LOR-1084; the site's counts leave them out too, #2537).
function Voice.PartOfStory(id)
  return type(id) == "string" and (id:find("#title$") or id:find("#head%d+$")) ~= nil
end
local partOfStory = Voice.PartOfStory

-- The default pack for a language: LoreForever_Voice_Default_<locale>, or LoreForever_Voice_Default for its language.
function Voice.DefaultPack(locale)
  locale = locale or readingLocale()
  for _, name in ipairs({ DEFAULT_PACK .. "_" .. locale, DEFAULT_PACK }) do
    local rec = ns.Packs.Get(name)
    if rec and sameLanguage(rec.locale, locale) then return name end
  end
end

-- Narration in other languages (LOR-177): a voice pack named for a locale (LoreForever_Voice_Female_deDE, the female
-- narrator reading German) stands in for its voice (LoreForever_Voice_Female) while the add-on shows that language, as
-- LoreForever_Voice_Default_<locale> does for the default voice. The list keeps one row per narrator, saved under the
-- voice's own name, so a narrator's place and tick hold in every language. A pack in another language than the one
-- shown never plays (Voice.Unusable), and recordings match the text by hash, the language pack's replacing the English
-- ones (Lang.lua), so English recordings never play over translated text. The rule is the name and the .toc's
-- X-LoreForever-Locale, for any voice (LoreForever_Voice_<name>_<locale>). Packs that extend a voice (lands, quest
-- dialogue) follow it too: one in German that extends LoreForever_Voice_Female (say
-- LoreForever_Voice_Female_Quests_deDE, ## X-LoreForever-Locale: deDE) joins her German voice (Voice.Extensions).
-- Quest dialogue in another language (LOR-226) carries the fingerprints of the game's own text in it (P.questVoice:
-- ns.DB.questVoice and questClip are the English text's), and plays even without her German narration (Refresh).
local LOCALE_SUFFIX = "_(%l%l%u%u)$"

-- The voice a pack speaks for: LoreForever_Voice_Female_deDE -> LoreForever_Voice_Female; other names as they are.
function Voice.KeyOf(name)
  local loc = type(name) == "string" and name:match(LOCALE_SUFFIX)
  return loc and name:sub(1, #name - #loc - 1) or name
end

-- The pack that speaks for a voice (a list key) in a language, by default the one shown: its pack for that locale
-- when installed, else the voice's own pack; with only other languages of it installed, one of those, so the list
-- says which language it's in rather than "not installed".
function Voice.InLanguage(key, locale)
  locale = locale or readingLocale()
  local rec = ns.Packs.Get(key .. "_" .. locale)
  if rec and sameLanguage(rec.locale, locale) then return rec.name end
  if ns.Packs.Get(key) then return key end
  for _, r in ipairs(ns.Packs.List("voice")) do
    if r.name ~= key and Voice.KeyOf(r.name) == key then return r.name end
  end
  return key
end

local function isDefault(name) return name:sub(1, #DEFAULT_PACK) == DEFAULT_PACK end

-- Why a pack can't narrate right now, in words, and the reason code ("MISSING", a Packs reason, or "LANGUAGE"); nil
-- if it can. Compare the code, not the words: they're translated.
function Voice.Unusable(name)
  local rec = ns.Packs.Get(name)
  if not rec then return L["Not installed"], "MISSING" end
  if rec.kind == "edition-voice" or rec.kind == "edition-text" then
    return L["Select this contributor edition in Options and reload"], "EDITION"
  end
  if rec.loadable == false then return ns.Packs.ReasonText(rec.reason, rec) or L["Can't load"], rec.reason end
  if rec.locale and not sameLanguage(rec.locale, readingLocale()) then
    return string.format(L["Recorded in %s"], rec.languageName or LANGUAGES[rec.locale] or rec.locale), "LANGUAGE"
  end
end

-- Load a pack if it can be used; returns what it registered. Packs can't load in combat (e.g. a /reload mid-fight):
-- that's remembered and retried when combat ends.
local function ensure(name)
  if not name or Voice.Unusable(name) then return nil end
  local data, reason = ns.Packs.Load(name)
  if reason == "COMBAT" then Voice.deferred = true end
  if data and not Voice.Unusable(name) then return data end   -- the language may only be known once loaded
end
Voice.Ensure = ensure

-- Why the default voice can't play in the language shown: its pack is in another language (loaded to read its .toc
-- if need be), or it isn't installed. Returns the words and the reason code, like Voice.Unusable.
local function defaultWhy()
  if ns.Packs.Get(DEFAULT_PACK) then
    ensure(DEFAULT_PACK)
    local why, code = Voice.Unusable(DEFAULT_PACK)
    if why then return why, code end
  end
  return L["Not installed"], "MISSING"
end

-- No voice can play in the language Lore Forever shows, but voices in another language are installed (LOR-136: a
-- German, French, Spanish or Portuguese game client shows its language, since the language packs come with the
-- add-on, and the English narrators then never play: Read aloud read everything, and Sample had nothing to play).
-- Returns the words that say so and how to hear them, or nil.
function Voice.LanguageGap()
  if Voice.chain[1] or Voice.Current() == "none" then return nil end
  local recorded
  for _, rec in ipairs(ns.Packs.List("voice")) do
    if not rec.locale and not ns.Packs.IsLoaded(rec.name) then ensure(rec.name) end   -- (reads its .toc)
    local _, code = Voice.Unusable(rec.name)
    if code == "LANGUAGE" and (not recorded or sameLanguage(rec.locale, "enUS")) then
      recorded = rec.languageName or LANGUAGES[rec.locale] or rec.locale
    end
  end
  if not recorded then return nil end
  local shown = (ns.lang and ns.lang.locale == readingLocale() and ns.lang.name) or LANGUAGES[readingLocale()]
    or readingLocale()
  return string.format(tr(
    "Your narration voices are recorded in %s and Lore Forever shows %s, so they can't play. To hear them, choose %s in Options > General > Language and reload.",
    "Your narration voices are recorded in %s and Lore Forever shows %s, so they can't play. To hear them, choose %s in Options > Language and reload."),
    recorded, shown, recorded)
end

-- Narration installed in a language Lore Forever doesn't show, whose language pack is installed too, so choosing that
-- language would play it (LOR-390). Automatic follows the game client, so on an English client German narration
-- someone downloaded never played: the English voices read instead, and only Options > Audio > Narrator and voices said why.
-- English narration isn't counted: it comes with the add-on, so everyone has it, and Voice.LanguageGap speaks for it
-- when nothing else can play. Returns the words that say which and how to hear it, and the languages' codes as one
-- string (to say it once for that set), or nil. Reads only the add-on list: nothing loads.
function Voice.UnusedLanguages()
  if ns.lang and ns.lang.edition then return nil end
  local shown, texts, codes, names, seen = readingLocale(), ns.Packs.List("lang"), {}, {}, {}
  for _, rec in ipairs(ns.Packs.List("voice")) do
    local loc = rec.locale
    if loc and rec.loadable ~= false and not sameLanguage(loc, shown) and not sameLanguage(loc, "enUS") then
      local text   -- its language pack: the same locale if there's one, else the same language (esMX text, esES voice)
      for _, t in ipairs(texts) do
        if t.locale and t.loadable ~= false and sameLanguage(t.locale, loc) and not (text and text.locale == loc) then
          text = t
        end
      end
      if text and not seen[text.locale] then
        seen[text.locale] = true
        codes[#codes + 1] = text.locale
        names[text.locale] = text.languageName or LANGUAGES[text.locale] or text.locale
      end
    end
  end
  if not codes[1] then return nil end
  table.sort(codes)
  local list = {}
  for i, code in ipairs(codes) do list[i] = names[code] end
  local shownName = (ns.lang and ns.lang.locale == shown and ns.lang.name) or LANGUAGES[shown] or shown
  local words
  if #codes == 1 then
    words = string.format(tr(
      "Narration in %s is installed, but Lore Forever shows %s, so it can't play. To hear it, choose %s in Options > General > Language (or type /lore lang %s) and reload.",
      "Narration in %s is installed, but Lore Forever shows %s, so it can't play. To hear it, choose %s in Options > Language (or type /lore lang %s) and reload."),
      list[1], shownName, list[1], codes[1])
  else
    words = string.format(tr(
      "Narration in %s is installed, but Lore Forever shows %s, so it can't play. To hear one, choose its language in Options > General > Language (or type /lore lang) and reload.",
      "Narration in %s is installed, but Lore Forever shows %s, so it can't play. To hear one, choose its language in Options > Language (or type /lore lang) and reload."),
      table.concat(list, ", "), shownName)
  end
  return words, table.concat(codes, ",")
end

-- Where a language's text pack downloads (the site's /download/lang/<locale>). Players type it, so keep it short.
function Voice.TextPackLink(locale) return "loreforeverwow.com/download/lang/" .. locale end

-- Whether any text pack of a language is installed (enabled or not): narration in it needs one to play, since a voice
-- plays only while Lore Forever reads its language and the reading language falls back to English without it.
local function hasTextPack(locale)
  for _, t in ipairs(ns.Packs.List("lang")) do
    if t.locale and sameLanguage(t.locale, locale) then return true end
  end
  return false
end

-- Narration installed in a language whose text pack isn't installed at all, so it can never play (pack layering check,
-- 11/13: the first community German voice from /voices, alone, left the English narrator reading with no word, and
-- Options said to choose German, which the Language list didn't offer). Voice.UnusedLanguages speaks only when the text
-- pack is there.
-- Returns one line per such language (what's missing, where to get it, what then), and their codes as one string (to
-- say it once for that set), or nil. Reads only the add-on list: nothing loads.
function Voice.MissingTextPacks()
  if ns.lang and ns.lang.edition then return nil end
  local shown, codes, seen = readingLocale(), {}, {}
  for _, rec in ipairs(ns.Packs.List("voice")) do
    local loc = rec.locale
    if loc and rec.loadable ~= false and not rec.name:find("_Transport_", 1, true) and not sameLanguage(loc, shown)
        and not sameLanguage(loc, "enUS") and not seen[loc:sub(1, 2)] and not hasTextPack(loc) then
      seen[loc:sub(1, 2)] = true
      codes[#codes + 1] = loc
    end
  end
  if not codes[1] then return nil end
  table.sort(codes)
  local wanted = ns.Lang and ns.Lang.Wanted and ns.Lang.Wanted() or shown
  local lines = {}
  for i, loc in ipairs(codes) do
    local name = LANGUAGES[loc] or loc
    lines[i] = sameLanguage(wanted, loc)
      and string.format(L["Narration in %s is installed, but it can't play without the %s language pack. Get it at %s, unzip it into Interface\\AddOns and type /reload."],
        name, name, Voice.TextPackLink(loc))
      or string.format(tr(
        "Narration in %s is installed, but it can't play without the %s language pack. Get it at %s, unzip it into Interface\\AddOns, then choose %s in Options > General > Language (or type /lore lang %s) and reload.",
        "Narration in %s is installed, but it can't play without the %s language pack. Get it at %s, unzip it into Interface\\AddOns, then choose %s in Options > Language (or type /lore lang %s) and reload."),
        name, name, Voice.TextPackLink(loc), name, loc)
  end
  return lines, table.concat(codes, ",")
end

-- Installed lands packs that add clips to a voice (## X-LoreForever-Extends: <name>), in name order. A lands pack is
-- never a voice of its own, and one whose voice isn't installed or chosen simply isn't used.
-- A lands pack's folder starts with its voice's (LoreForever_Voice_Female_Horde): some clients can't read an add-on's
-- X- fields before it's loaded, so a pack named that way is loaded to find out. In another language (name: the
-- voice's pack for it, LoreForever_Voice_Female_deDE), a pack extends it when it extends that pack or the voice itself
-- and is in the language shown; a pack in another language never does (LOR-177).
function Voice.Extensions(name)
  local out, base = {}, Voice.KeyOf(name)
  for _, rec in ipairs(ns.Packs.List("voice")) do
    if not rec.extends and rec.name ~= name and Voice.KeyOf(rec.name):sub(1, #base + 1) == base .. "_"
      and not ns.Packs.IsLoaded(rec.name) then
      ensure(rec.name)   -- (does nothing for a pack in another language)
    end
    if rec.extends and (rec.extends == name or Voice.InLanguage(rec.extends) == name or Voice.KeyOf(rec.extends) == base)
      and not Voice.Unusable(rec.name) then
      out[#out + 1] = rec.name
    end
  end
  table.sort(out)
  return out
end

-- A voice and its loaded lands packs: the packs whose clips speak in that voice.
local function withExtensions(name)
  local out = { name }
  for _, ext in ipairs(Voice.Extensions(name)) do
    if ensure(ext) then out[#out + 1] = ext end
  end
  return out
end
Voice.WithExtensions = withExtensions

-- A community voice is a text and voice pack (Mike, 10/12: "it's bad if only text shows just because our text
-- changes"). Its Clips.lua carries, beside each recording, the exact words it was recorded from (P.scopedClips):
--   scope "overview-body": name, summary and the section read (sectionIndex), or the summary alone (no section)
--   scope "answer-only":   the answer read, with its question
--   scope "script":        text, the whole script read (a studio or lent voice's take of a story or an answer)
-- Such a recording always plays with its own words, whatever our English or translation says now: they are what the
-- read-along shows (Voice.lastClip.text, title). It needs only its entry (and, for an answer, that answer's place) to
-- still be in our data, and the pack in the language shown; our spoiler flags still gate answers (UI.CanPlayClip).
-- sourceHash, where a pack has it, only says the page showed exactly these words when the pack was built (add-ons
-- before this rule required it). Our own narrators keep their hash check: theirs re-record overnight.
-- A scoped take never qualifies as a complete-story recording.
local function words(s) return type(s) == "string" and s:find("%S") ~= nil end
function Voice.ScopedClip(id, pack)
  local data, db, lang = ns.Packs.data[pack], ns.DB, ns.lang
  local row = data and data.scopedVersion == 1 and type(data.scopedClips) == "table" and data.scopedClips[id]
  if type(row) ~= "table" or row.hash ~= data.clips[id] or not db or not db.entries or not lang or lang.edition then
    return nil
  end
  local base, n = id:match("^(.-)#faq(%d+)$")
  local e, rec = db.entries[base or id], ns.Packs.Get(pack)
  if not e or not rec or not sameLanguage(rec.locale, readingLocale()) then return nil end
  if n and not (e.faq and e.faq[tonumber(n)]) then return nil end   -- no answer there for it to be heard from
  if row.scope == "answer-only" and n and words(row.answer) then
    return row, row.answer, words(row.question) and row.question or nil
  elseif row.scope == "overview-body" and not n and words(row.summary) then
    local title = words(row.name) and row.name or nil
    if words(row.section) then return row, row.summary .. " " .. row.section, title end
    if row.section == nil then return row, row.summary, title end
  elseif row.scope == "script" and words(row.text) then
    return row, row.text, words(row.title) and row.title or nil
  end
end

function Voice.ClipCurrent(id, pack, expected)
  local data = ns.Packs.data[pack]
  if not data then return false end
  if type(data.scopedClips) == "table" and data.scopedClips[id] then return Voice.ScopedClip(id, pack) ~= nil end
  if expected == nil or expected == "" then return false end
  if isQuestClip(id) and Voice.QuestHashMatches(id, expected) then
    return Voice.QuestHashMatches(id, data.clips[id])
  end
  return data.clips[id] == expected
end

-- The clip ids a pack's own words make playable (Voice.ScopedClip), whether or not our data still has a hash for
-- them: Voice.Refresh walks these as well as ns.DB.clipHash.
local function scopedIds(pack, into)
  local data = ns.Packs.data[pack]
  if data and data.scopedVersion == 1 and type(data.scopedClips) == "table" then
    for id in pairs(data.scopedClips) do into[id] = true end
  end
end

-- What a list change reuses (Voice.Refresh(true)); a full Refresh forgets it all. The stamp catches what can change
-- without one: a recording that failed to play (Voice.brokenTransport), or our data replaced under the packs.
local voiceMemo, questMemo, countMemo, packMemo = {}, {}, {}, {}
local function clipsStamp()
  local db, broken = ns.DB or {}, 0
  for _ in pairs(Voice.brokenTransport) do broken = broken + 1 end
  return table.concat({ tostring(db.clipHash), tostring(db.questClip), tostring(db.questClipAlt), tostring(db.questVoice), tostring(db.fullclips),
    tostring(db.entries), broken, readingLocale() }, "|")
end

-- Count distinct lore recording IDs across a narrator's packs. A current copy wins over an outdated duplicate.
function Voice.Count(name)
  local hashes, current, old = (ns.DB and ns.DB.clipHash) or {}, {}, {}
  local packs = withExtensions(name)
  local key = table.concat(packs, ",") .. "|" .. clipsStamp()
  local memo = countMemo[name]
  if memo and memo.key == key then return memo.have, memo.stale end
  for _, pack in ipairs(packs) do
    local data = ns.Packs.data[pack]
    for id, h in pairs(data and data.clips or {}) do
      if partOfStory(id) then
        -- (counted with its story)
      elseif Voice.ClipCurrent(id, pack, hashes[id]) or (hashes[id] and Voice.Transport and Voice.Transport(id, pack, true)) then
        current[id] = true
      elseif hashes[id] then old[id] = true end
    end
  end
  local have, stale = 0, 0
  for _ in pairs(current) do have = have + 1 end
  for id in pairs(old) do if not current[id] then stale = stale + 1 end end
  countMemo[name] = { key = key, have = have, stale = stale }
  return have, stale
end

-- The other loaded packs of the voice a pack belongs to (its base pack and the base's extensions), once per count: a
-- current take there is the one that plays.
local function siblingsOf(pack)
  local rec = ns.Packs.Get(pack)
  local base = rec and (rec.extends or Voice.KeyOf(rec.name))
  local out = {}
  if not base then return out end
  local all = Voice.Extensions(base)
  table.insert(all, 1, base)
  for _, other in ipairs(all) do
    if other ~= pack and ns.Packs.data[other] then out[#out + 1] = other end
  end
  return out
end
-- A pack's old copy of a story or quest page isn't outdated for the player when a sibling holds the current take: that
-- one plays. A contested place's story is in both lands packs and a re-record lands in the first, so the Horde lands pack
-- showed 99 "outdated" that all played their new take from the Alliance one, and a player hunted for an update that
-- doesn't exist (LOR-1617).
local function currentIn(siblings, id, expected, quest)
  for _, other in ipairs(siblings) do
    if Voice.ClipCurrent(id, other, expected) or (not quest and Voice.Transport and Voice.Transport(id, other, true)) then
      return true
    end
  end
  return false
end

-- LOR-350: every installed pack, separately from narrator priority. Reading voice tables only registers metadata;
-- language tables are never loaded or applied here. Counts describe recording IDs, not verified audio files. Not the
-- retired answers packs (below, Voice.Refresh): they play nothing, so they'd only be a puzzle on the list (LOR-787).
function Voice.InstalledPacks()
  local out, s, stamp = {}, prefs(), clipsStamp()
  for _, rec in ipairs(ns.Packs.registry) do
    local transport = rec.transportFor or rec.name:find("_Transport_", 1, true)
    local it = { name = rec.name, title = rec.title, kind = rec.kind, locale = rec.locale,
      language = rec.languageName or LANGUAGES[rec.locale] or rec.locale or L["Language unknown"],
      transport = transport and true or false }
    local data = ns.Packs.data[rec.name]
    if rec.kind == "voice" and not transport and rec.loadable ~= false and not data then
      data = ns.Packs.Load(rec.name) -- readonly clip lists, including locales we aren't reading
    end
    local source = transport and (rec.transportFor or rec.name:match("^(.-)_Transport_"))
    local sourceRec = source and ns.Packs.Get(source)
    it.locale = rec.locale or (sourceRec and sourceRec.locale)
    it.language = rec.languageName or LANGUAGES[it.locale] or it.locale or L["Language unknown"]
    local loaded = transport and ns.Packs.GameLoaded(rec.name) or data ~= nil
    local other = it.locale and not sameLanguage(it.locale, readingLocale())
    local isLang = rec.kind == "lang" or rec.kind == "lang-overlay"
      or rec.kind == "edition-text" or rec.kind == "edition-voice"
    local inUse = false
    if isLang then
      if ns.lang then
        inUse = (rec.kind == "lang" and ns.lang.pack == rec.name)
          or (rec.kind == "lang-overlay" and ns.lang.overlay == rec.name)
          or ((rec.kind == "edition-text" or rec.kind == "edition-voice") and ns.lang.edition
            and (ns.lang.edition.textName == rec.name or ns.lang.edition.voiceName == rec.name))
          or false
      else
        inUse = not other and loaded
      end
    end
    it.checked = not other and data ~= nil
    if rec.loadable == false then
      it.status = ns.Packs.ReasonText(rec.reason, rec) or L["Can't load"]
    elseif isLang then
      it.status = inUse and L["In use"] or L["Pick it in General > Language"]
    elseif other and rec.kind == "voice" and not transport and not sameLanguage(it.locale, "enUS")
        and not hasTextPack(it.locale) then   -- (the Language list can't offer it: Voice.MissingTextPacks)
      it.status = string.format(L["Needs the %s language pack: %s"], it.language, Voice.TextPackLink(it.locale))
    elseif other then
      it.status = tr("Choose this language in General > Language and reload",
        "Choose this language in Options > Language and reload")
    elseif not loaded then
      it.status = InCombatLockdown and InCombatLockdown() and L["Can't load during combat"] or L["Not loaded yet"]
    else
      local base = rec.transportFor or rec.extends or Voice.KeyOf(rec.name)
      local key = isDefault(base) and AUTO or Voice.KeyOf(base)
      if s.voiceOff[key] then
        it.status = L["Narrator unticked"]
      elseif ns.Packs.Get(Voice.InLanguage(base)) and ns.Packs.Get(Voice.InLanguage(base)).loadable == false then
        it.status = L["Loaded; lore narrator unavailable"] .. ": " .. (ns.Packs.ReasonText(ns.Packs.Get(Voice.InLanguage(base)).reason, ns.Packs.Get(Voice.InLanguage(base))) or L["Can't load"])
      elseif not ns.Packs.Get(Voice.InLanguage(base)) then
        it.status = L["Loaded; lore narrator not installed"]
      elseif ns.Packs.Get(Voice.InLanguage(base)).locale and not sameLanguage(ns.Packs.Get(Voice.InLanguage(base)).locale, readingLocale()) then
        it.status = L["Loaded; lore narrator uses another language"]
      else
        it.status = transport and L["Playback support loaded"] or L["Loaded"]
      end
    end
    if transport then
      it.title = L["Playback support"]
      local source = rec.transportFor or rec.name:match("^(.-)_Transport_")
      it.narrator = source and Voice.PackName(source)
      local sourceRec = source and ns.Packs.Get(source)
      if sourceRec then it.language = sourceRec.languageName or LANGUAGES[sourceRec.locale] or sourceRec.locale or it.language end
      local sourceData = source and ns.Packs.data[source]
      if sourceData and sourceData.transport then
        local count = 0
        for _, row in pairs(sourceData.transport) do
          if type(row) == "table" and row.assetPack == rec.name then count = count + 1 end
        end
        it.support = count
      end
    elseif rec.kind == "voice" and data and packMemo[rec.name] and packMemo[rec.name].key == stamp .. tostring(other) then
      local memo = packMemo[rec.name]
      it.counts, it.stale, it.recorded, it.questPageCheck = memo.counts, memo.stale, memo.recorded, memo.questPageCheck
    elseif rec.kind == "voice" and data then
      it.counts = { lore = 0, quest = 0, answer = 0, greeting = 0, unknown = 0 }
      it.stale, it.recorded = 0, 0
      local siblings = siblingsOf(rec.name)
      for id, hash in pairs(data.clips or {}) do
        local category, expected
        local entry, n = id:match("^(.-)#faq(%d+)$")
        local answer = entry and ns.DB.answerHash and ns.DB.answerHash[entry]
        if isNpcGreetingPack(rec.name) and isNpcVoiceClip(id) then
          category, expected = "greeting", (type(hash) == "string" and hash ~= "") and hash or nil
        elseif rec.name:find("_Answers_", 1, true) and entry then
          category = "answer"
          expected = type(answer) == "string" and answer:sub(6 * tonumber(n) - 5, 6 * tonumber(n)) or nil
        elseif isQuestClip(id) then
          category, expected = "quest", (ns.DB.questClip and ns.DB.questClip[id])
            or (ns.DB.questClipAlt and ns.DB.questClipAlt[id])
        else
          category, expected = "lore", ns.DB.clipHash and ns.DB.clipHash[id]
        end
        it.recorded = it.recorded + 1
        if other then
          it.counts[category] = it.counts[category] + 1
        elseif category == "greeting" then
          if expected then
            it.counts.greeting = it.counts.greeting + 1
          else
            it.counts.unknown = it.counts.unknown + 1
          end
        elseif category == "quest" and type(data.questVoice) == "table" then
          -- Localized quest packs match the visible game's text when a quest page opens.
          it.counts.quest = it.counts.quest + 1
          it.questPageCheck = true
        elseif Voice.ClipCurrent(id, rec.name, expected) or (category == "lore" and expected and Voice.Transport and Voice.Transport(id, rec.name, true)) then
          it.counts[category] = it.counts[category] + 1
        elseif expected and expected ~= "" then
          if not currentIn(siblings, id, expected, category == "quest") then it.stale = it.stale + 1 end
        else
          it.counts.unknown = it.counts.unknown + 1
        end
      end
      packMemo[rec.name] = { key = stamp .. tostring(other), counts = it.counts, stale = it.stale, recorded = it.recorded,
        questPageCheck = it.questPageCheck }
    elseif inUse and data and (rec.kind == "lang" or rec.kind == "lang-overlay" or rec.kind == "edition-text") then
      it.entries, it.strings = 0, 0
      -- (a malformed pack's fields may be anything: Options lists it, counting what's a table)
      local function each(t) return pairs(type(t) == "table" and t or {}) end
      for _ in each(data.entries) do it.entries = it.entries + 1 end
      for _ in each(data.ui) do it.strings = it.strings + 1 end
      for _ in each(data.strings) do it.strings = it.strings + 1 end
    end
    if not rec.name:find("_Answers_", 1, true) then out[#out + 1] = it end
  end
  return out
end

-- The clip a voice should keep together with this one (voiceGroup): its story's main clip ("story": the entry, for
-- its #faq clips), its zone's story ("zone": a zone's places and people follow it), or none ("line").
local stories = {}
local function storyOf(id)
  local story = stories[id]
  if not story then
    story = id:match("^(.-)#faq%d+$") or id:match("^(.-)#section%d+$") or id:match("^(.-)#title$")
      or id:match("^(.-)#head%d+$") or id
    stories[id] = story
  end
  return story
end
local function anchorOf(id, mode)
  if mode == "story" then return storyOf(id) end
  if mode == "zone" then
    local e = ns.DB and ns.DB.entries and ns.DB.entries[storyOf(id)]
    return e and e.z and ("zone:" .. e.z) or storyOf(id)
  end
end

-- The races a voice suits, as a set, from its .toc (## X-LoreForever-Races: Orc, Troll). Names are matched loosely
-- ("Night Elf" = nightelf), and "undead" means the Forsaken, as data/clips.json names them.
local RACE_ALIAS = { undead = "forsaken", scourge = "forsaken" }
function Voice.Races(name)
  local rec, out = ns.Packs.Get(name), {}
  for word in tostring(rec and rec.races or ""):gmatch("[^,;/]+") do
    local race = word:lower():gsub("[^%a]", "")
    if race ~= "" then out[RACE_ALIAS[race] or race] = true end
  end
  return out
end

-- The pack behind a key in the list: "auto" is the default pack for the reading language (nil if there's none), a
-- voice its pack in the reading language (Voice.InLanguage).
local function packOf(key)
  if key == AUTO then return Voice.DefaultPack() end
  return Voice.InLanguage(key)
end
Voice.PackOfKey = packOf

-- Narrator families (voice pack layering, option A: Mike, 10/21). The top narrator's gender is the family's. A man's
-- and a woman's narrator fill in for each other (Mike, 11/1: hearing the story in the other narrator's voice beats
-- silence), below the player's own narrator, unless the player turns that off (voiceFillGender, Options > Narration
-- voices): then a voice of the other gender plays nothing and its stories show as text. `strict` asks about the
-- family alone, whatever that setting (where a newly installed voice goes in the list). A voice whose gender we can't
-- tell (a community pack without ## X-LoreForever-Gender) belongs to every family, so a community narrator plays his
-- stories and the Chronicler fills the rest. Language is a wall by construction: only packs in the language shown are
-- in the chain, and nothing in another language fills in (Mike, 11/14: a story's voice and its text are the same
-- language and words).
local function familyOf(lead, s, strict)
  local want = lead and Voice.Gender(lead)
  return function(name)
    if (s.voiceFillGender and not strict) or not want then return true end
    local g = Voice.Gender(name)
    return g == nil or g == want
  end
end

-- What one voice has: { rows = id -> { voice, its paths }, provided = its clips, current or not, have, stale }. Walks
-- each pack's own clips. Where a voice sits in the list can't change any of this, so a list change reuses it: rebuilding
-- it for every clip against every pack froze the game for over a second at each move up (LOR-1090). Rows are shared
-- from one Refresh to the next; nothing changes them.
local function voiceClips(name, packs, hashes, scoped, stamp)
  local key = table.concat(packs, ",") .. "|" .. stamp
  local held = voiceMemo[name]
  if held and held.key == key then return held end
  local has, provided, stale = {}, {}, 0
  for _, pack in ipairs(packs) do
    local data = ns.Packs.data[pack]
    local function look(id, h)
      local hash = hashes[id]
      if hash == nil and not scoped[id] then return end
      if h then provided[id] = true end
      if Voice.ClipCurrent(id, pack, hash) or (Voice.Transport and Voice.Transport(id, pack, true)) then
        local paths = has[id]
        if not paths then paths = {}; has[id] = paths end
        paths[#paths + 1] = Voice.ClipPath(pack, id, data.ext)
      elseif h and not partOfStory(id) then
        stale = stale + 1
      end
    end
    for id, h in pairs(data and data.clips or {}) do look(id, h) end
    -- (A pack's own words with no recording listed beside them: scopedIds counted them too.)
    if data and data.scopedVersion == 1 and type(data.scopedClips) == "table" then
      for id in pairs(data.scopedClips) do
        if data.clips[id] == nil then look(id, nil) end
      end
    end
  end
  held = { key = key, rows = {}, provided = provided, have = 0, stale = stale }
  for id, paths in pairs(has) do
    if not partOfStory(id) then held.have = held.have + 1 end
    held.rows[id] = { name, paths }
  end
  voiceMemo[name] = held
  return held
end

-- A voice's quest dialogue, for Voice.Refresh (the first of its packs with each page): id -> its row in questRanked.
local function voiceQuestClips(name, packs, stamp)
  local key = table.concat(packs, ",") .. "|" .. stamp
  local held = questMemo[name]
  if held and held.key == key then return held.rows end
  local rows = {}
  for _, pack in ipairs(packs) do
    local data = ns.Packs.data[pack]
    local own = data and type(data.questVoice) == "table" and data.questVoice or nil
    for id, h in pairs(data and data.clips or {}) do
      if not rows[id] and isQuestClip(id) and (own ~= nil or Voice.QuestHashMatches(id, h)) then
        rows[id] = { name, Voice.ClipPath(pack, id, data.ext), own or ns.DB.questVoice, own and pack or nil }
      end
    end
  end
  questMemo[name] = { key = key, rows = rows }
  return rows
end

-- Rebuild Voice.active (clip id -> the paths to try, in order) from the voice list. Each voice in the chain brings
-- its installed lands packs; their counts go to the voice they extend. For each clip the voices with a current
-- recording are ranked in list order, except that the voice playing the clip's anchor (anchorOf) goes first when it
-- has the clip too, so a story's questions don't switch narrator. The rest stay behind it as fallbacks for a file
-- that won't play. Voice.servedBy[id] is the voice that plays a clip; Voice.stats[voice] = {have, stale, plays}.
-- Voice.provided marks every clip some pack in the chain has (current or not), for the "narrated in a pack you
-- don't have" hint. `sameClips`: only the list or its settings changed, so what each voice has is reused (voiceClips).
local voiceRev = 0
function Voice.Revision() return voiceRev end
function Voice.Refresh(sameClips)
  voiceRev = voiceRev + 1
  if not (sameClips and Voice.ready) then voiceMemo, questMemo, countMemo, packMemo = {}, {}, {}, {} end
  local edition = ns.lang and ns.lang.edition
  if edition then
    local valid = ns.Lang.ValidateEdition()
    if not (ns.lang and ns.lang.edition) then return end   -- it couldn't be used: that refreshed the normal voices
    local active, served, provided, total = {}, {}, {}, 0
    for id, h in pairs(valid and not S().editionVoiceOff and ns.DB.clipHash or {}) do
      if not partOfStory(id) then total = total + 1 end
      local recorded = edition.voice.clips[id]
      if recorded then provided[id] = true end
      if recorded == h then
        active[id], served[id] = { Voice.ClipPath(edition.voiceName, id, edition.voice.ext) }, edition.voiceName
      end
    end
    Voice.active, Voice.servedBy, Voice.provided, Voice.total = active, served, provided, total
    Voice.questRanked, Voice.questPaths, Voice.questServed = {}, {}, {}
    Voice.gossipPaths, Voice.gossipServed = {}, {}
    Voice.chain, Voice.stats, Voice.ready, Voice.deferred = valid and { edition.voiceName } or {}, {}, true, nil
    return
  end
  local s = prefs()
  Voice.deferred = nil
  local chain, packsOf, questChain = {}, {}, {}
  for _, key in ipairs(s.voiceOrder) do
    local name = packOf(key)
    if s.voiceOff[key] or (name and packsOf[name]) then
      -- (unticked, or a second key for a voice already in the list)
    elseif name and ensure(name) then
      chain[#chain + 1] = name
      packsOf[name] = withExtensions(name)
      questChain[#questChain + 1] = name
    else
      -- A voice with no pack that can play in the language shown (say no German narration installed) can still have
      -- its quest dialogue in that language (LOR-226): its quest packs in it speak under the voice's own name. Its lore
      -- narration doesn't: only the chain plays that.
      local base = key == AUTO and DEFAULT_PACK or key
      if not packsOf[base] then
        local exts = {}
        for _, ext in ipairs(Voice.Extensions(base)) do
          if ensure(ext) then exts[#exts + 1] = ext end
        end
        if exts[1] then packsOf[base], questChain[#questChain + 1] = exts, base end
      end
    end
  end
  local stats, total, provided, ranked = {}, 0, {}, {}
  for _, name in ipairs(chain) do stats[name] = { have = 0, stale = 0, plays = 0 } end
  -- (Stories, places, people and their answers follow the first voice that narrates in the language shown; quest
  -- dialogue the first in the list with quest dialogue in it, which can be a voice with only its quest packs here.)
  local fits, questFits = familyOf(chain[1] or questChain[1], s), familyOf(questChain[1], s)
  -- Every clip our data has a hash for, and every one a community pack in the chain brings its own words for (the
  -- text it was recorded from: Voice.ScopedClip), even where our English or translation no longer has one.
  local hashes, scoped = (ns.DB and ns.DB.clipHash) or {}, {}
  for _, name in ipairs(chain) do
    for _, pack in ipairs(packsOf[name]) do scopedIds(pack, scoped) end
  end
  local extra = {}   -- (the only part of `scoped` that can change what another voice has)
  for id in pairs(hashes) do if not partOfStory(id) then total = total + 1 end end
  for id in pairs(scoped) do
    if hashes[id] == nil and not partOfStory(id) then
      total = total + 1
      extra[#extra + 1] = id
    end
  end
  table.sort(extra)
  local stamp = clipsStamp() .. "|" .. table.concat(extra, ",")
  for _, name in ipairs(chain) do
    local held = voiceClips(name, packsOf[name], hashes, scoped, stamp)
    stats[name].have, stats[name].stale = held.have, held.stale
    for id in pairs(held.provided) do provided[id] = true end
    if fits(name) then
      for id, row in pairs(held.rows) do
        local list = ranked[id]
        if list then list[#list + 1] = row else ranked[id] = { row } end
      end
    end
  end
  -- "Prefer voices that suit the race": for a clip whose story belongs to a race (ns.DB.clipNarrator), the voices
  -- that name that race go first, still in list order among themselves.
  local narrators = s.voiceMatchRace and ns.DB and ns.DB.clipNarrator
  if narrators then
    local suits = {}
    for _, name in ipairs(chain) do suits[name] = Voice.Races(name) end
    for id, list in pairs(ranked) do
      local race = narrators[id]
      if race and #list > 1 then
        local yes, no = {}, {}
        for _, voice in ipairs(list) do
          table.insert(suits[voice[1]][race] and yes or no, voice)
        end
        for _, voice in ipairs(no) do yes[#yes + 1] = voice end
        ranked[id] = yes
      end
    end
  end
  local mode, first = s.voiceGroup or "story", {}
  for id, list in pairs(ranked) do first[id] = list[1][1] end
  local active, servedBy = {}, {}
  for id, list in pairs(ranked) do
    local paths = list[1][2]   -- (one voice has it: nothing to rank, its own list of paths will do)
    if list[2] then
      local anchor = anchorOf(id, mode)
      local keep = anchor and anchor ~= id and first[anchor]
      if keep and keep ~= list[1][1] then
        for i = 2, #list do
          if list[i][1] == keep then table.insert(list, 1, table.remove(list, i)) break end
        end
      end
      paths = {}
      for _, voice in ipairs(list) do
        for _, p in ipairs(voice[2]) do paths[#paths + 1] = p end
      end
    end
    active[id], servedBy[id] = paths, list[1][1]
    stats[list[1][1]].plays = stats[list[1][1]].plays + 1
  end
  -- A letter in its writer's voice (Mike's QA 11/18: Bath'rah's Parchment, "I would have expected Bath'rah's voice to
  -- read it"): a book page the quest givers' packs recorded in the voice of the NPC who wrote it (its book page id,
  -- P.speaker, current by ns.DB.clipHash) plays that take, the narrators' after it as before. With "Match the quest
  -- giver's voice" off the narrators read it. The pack is the one in the language shown, as for quest pages.
  if s.voiceMatchGender ~= false then
    local writer = {}   -- (the first of the quest givers' packs with a current take of a page plays it)
    for _, base in ipairs(QUEST_GIVER_PACKS) do
      local pack = Voice.InLanguage(base)
      local data = pack and ensure(pack)
      local said = data and type(data.speaker) == "table" and data.speaker or {}
      for id, h in pairs(data and data.clips or {}) do
        if said[id] and not writer[id] and h == hashes[id] and id:sub(1, 9) == "booktext:" then
          writer[id] = true
          local paths = { Voice.ClipPath(pack, id, data.ext) }
          for _, p in ipairs(active[id] or {}) do paths[#paths + 1] = p end
          active[id], servedBy[id], provided[id] = paths, pack, true
        end
      end
    end
  end
  -- Quest dialogue (quest:<id>#detail|progress|complete, from the voices' quest packs): each voice with a current
  -- recording, in list order, with the fingerprints of the words it reads ({ voice, path, fingerprint rows, and for a
  -- pack in another language its name, for Voice.QuestClip's English-client path and its words }).
  -- Voice.QuestClip picks one when a quest window opens. An English recording is current when its hash matches
  -- ns.DB.questClip (or optional legacy ns.DB.questClipAlt), and reads ns.DB.questVoice's words; a quest pack in another language (LOR-226,
  -- LoreForever_Voice_Female_Quests_deDE) brings the fingerprints of the game's own text in its language
  -- (P.questVoice: only the parts it recorded from the current text), since the add-on's data has only the English.
  local questRanked = {}
  for _, name in ipairs(questChain) do
    -- (Every ticked narrator's quest pages, when the speaker's gender picks among them: Voice.QuestClip.)
    if s.voiceMatchGender ~= false or questFits(name) then
      for id, row in pairs(voiceQuestClips(name, packsOf[name], stamp)) do
        local list = questRanked[id]
        if list then list[#list + 1] = row else questRanked[id] = { row } end
      end
    end
  end
  local questOrder = {}   -- (each quest voice's place in the list: questReaders' tie-break)
  for i, name in ipairs(questChain) do questOrder[name] = i end
  Voice.questRanked, Voice.questFits, Voice.questOrder = questRanked, questFits, questOrder
  -- The answers packs (LOR-227: LoreForever_Voice_<voice>_Answers_<Part>) are retired (Mike's voices and plans picks,
  -- 10/21): an installed one plays nothing, so a short answer with no other recording shows as text. Community narrators' answers come through their own packs
  -- (Voice.ScopedClip, Voice.active) and still play.
  Voice.active, Voice.chain, Voice.stats, Voice.total, Voice.ready = active, chain, stats, total, true
  Voice.provided, Voice.servedBy = provided, servedBy
  Voice.gossipPaths, Voice.gossipServed = {}, {}
end

-- The voice (its pack name) that plays a clip and the file it plays first, or nil if no voice has the clip.
function Voice.Resolve(id)
  if not ns.Lang.ValidateEdition() then return nil end
  if not Voice.ready then Voice.Refresh() end
  local paths = Voice.active[id] or Voice.questPaths[id] or Voice.gossipPaths[id]
  return Voice.servedBy[id] or Voice.questServed[id] or Voice.gossipServed[id], paths and paths[1]
end

-- A narrator filling in (Mike, 11/1): when a story is told by a voice of the other gender than the player's top
-- narrator, because theirs hasn't recorded it, that voice's title and the top one's; nil otherwise (and for quest
-- dialogue, where a woman's lines in a woman's voice is the plan, not a stand-in). The player's title says it on
-- hover (UI.lua), so the change of voice isn't a surprise and asks nothing of the player.
function Voice.StandIn(id)
  local voice = id and Voice.servedBy[id]
  local top = Voice.Current()
  local lead = top ~= "none" and packOf(top)
  local want, g = lead and Voice.Gender(lead), voice and Voice.Gender(voice)
  if not (want and g) or g == want then return nil end
  return Voice.PackName(voice), Voice.PackName(lead)
end

-- Voices installed since the last login go to the bottom of the narrator list, ticked, with a line in chat that says
-- where to move them up: installing a pack never changes what plays (a voice below the others only fills their gaps,
-- and with the fill-in off one of the other gender plays nothing: familyOf). After moving from the one-voice setting they're added unticked
-- at the bottom, so nothing changes for the player. A voice that can't be used
-- (another language, disabled, too new) goes to the bottom without a word, to show greyed in the list. Lands packs
-- aren't voices. A pack combat kept from loading waits for OnCombatEnded; returns true if one did.
-- A lands or quest pack extends a voice, or is named after one (LoreForever_Voice_Female_Horde,
-- LoreForever_Voice_Female_Quests_deDE); a voice in another language (LoreForever_Voice_Female_deDE) is named after its
-- voice too, but is that voice (Voice.KeyOf). The name counts when the .toc can't be read yet (a pack in another
-- language isn't loaded to read it), and the quest givers' voices in any language are never a voice.
local function isQuestGiver(name)
  local key = Voice.KeyOf(name)
  for _, g in ipairs(QUEST_GIVER_PACKS) do if key == g then return true end end
  return false
end

local EXT_SUFFIX = {
  "^LoreForever_Voice_.+_Quests%d*$",
  "^LoreForever_Voice_.+_MoreQuests%d*$",
  "^LoreForever_Voice_.+_MorePlaces$",
  "^LoreForever_Voice_.+_MorePeople$",
  "^LoreForever_Voice_.+_MoreItems$",
  "^LoreForever_Voice_.+_Alliance$",
  "^LoreForever_Voice_.+_Horde$",
  "^LoreForever_Voice_.+_Answers",
}

local function extendsVoice(rec, voices)
  if rec.extends then return true end
  if isQuestGiver(rec.name) or isNpcGreetingPack(rec.name) then return true end
  local key = Voice.KeyOf(rec.name)
  for _, pat in ipairs(EXT_SUFFIX) do
    if key:match(pat) then return true end
  end
  for _, o in ipairs(voices) do
    local okey = Voice.KeyOf(o.name)
    if okey ~= key and key:sub(1, #okey + 1) == okey .. "_" then return true end
  end
end

local function isQuestExtension(ext)
  local data = ensure(ext)
  if not data then return false end
  if type(data.questVoice) == "table" and next(data.questVoice) ~= nil then return true end
  for id in pairs(data.clips or {}) do
    if isQuestClip(id) then return true end
  end
  return false
end

local function questExtensions(base)
  local out = {}
  for _, ext in ipairs(Voice.Extensions(base)) do
    if isQuestExtension(ext) then out[#out + 1] = ext end
  end
  return out
end

local function adoptNew(quiet)
  local s = prefs()
  local known, voices, new, unusable, extOnly, waiting = {}, ns.Packs.List("voice"), {}, {}, {}, false
  for _, k in ipairs(s.voiceOrder) do known[k] = true end
  local function lands(rec) return extendsVoice(rec, voices) end
  local function adoptExtension(rec)
    if not (rec and rec.extends) or isQuestGiver(rec.name) or isNpcGreetingPack(rec.name) then return end
    local baseKey = Voice.KeyOf(rec.extends)
    if baseKey == "" or isDefault(baseKey) or isQuestGiver(baseKey) or isNpcGreetingPack(baseKey) or known[baseKey] then return end
    local baseName = packOf(baseKey)
    if not ns.Packs.Get(baseName) or Voice.Unusable(baseName) then
      if isQuestExtension(rec.name) then
        known[baseKey] = true
        extOnly[#extOnly + 1] = baseKey
      end
    elseif ensure(baseName) then
      known[baseKey] = true
      new[#new + 1] = baseKey
    else
      waiting = true
    end
  end
  -- Each voice once, by its key: the pack that plays it in the language shown, or the one that says why it can't.
  for _, rec in ipairs(voices) do
    local key = Voice.KeyOf(rec.name)
    if not isDefault(key) and not isQuestGiver(rec.name) and not isNpcGreetingPack(rec.name) and not known[key] then
      local name = packOf(key)
      if Voice.Unusable(name) then
        if not lands(rec) then known[key] = true; unusable[#unusable + 1] = key end
      elseif ensure(name) then
        rec = ns.Packs.Get(name)   -- its X- fields may only be readable now it's loaded
        if not lands(rec) then
          known[key] = true
          new[#new + 1] = key
        else
          adoptExtension(rec)
        end
      else
        waiting = true
      end
    end
  end
  if quiet then
    for _, list in ipairs({ new, unusable, extOnly }) do
      for _, key in ipairs(list) do
        s.voiceOrder[#s.voiceOrder + 1] = key
        s.voiceOff[key] = true
      end
    end
    return waiting
  end
  -- (Option A, Mike 10/21: installing never changes what plays. Before, a new voice went to the top: installing the
  -- Original put the old narrator first, and two men took turns in 42 of 62 zones.)
  -- One exception (the PM, 10/21): a narrator of the other family while the default voice still leads the list was
  -- chosen on purpose (the installer's "female narrator", or her pack downloaded: she never comes with the add-on), and
  -- at the bottom she'd only fill his gaps (or read nothing, with the fill-in off), so she goes on top, and he fills
  -- hers. A list the player arranged keeps its top.
  local top = Voice.Current()
  local family = familyOf(top ~= "none" and packOf(top) or nil, s, true)
  local first
  for _, key in ipairs(new) do
    if not first and top == AUTO and not family(packOf(key)) then
      first = key
      table.insert(s.voiceOrder, 1, key)
    else
      s.voiceOrder[#s.voiceOrder + 1] = key
    end
  end
  for _, key in ipairs(unusable) do s.voiceOrder[#s.voiceOrder + 1] = key end
  for _, key in ipairs(extOnly) do s.voiceOrder[#s.voiceOrder + 1] = key end
  for _, key in ipairs(new) do
    local name = packOf(key)
    local have = Voice.Count(name)
    local title = string.format(have == 1 and L["%s (%d narration)"] or L["%s (%d narrations)"], Voice.PackName(name), have)
    if key == first and s.voiceFillGender then
      say(string.format(L["new voice: %s. It reads first now; the default narrator fills in the rest."], title))
    elseif key == first then
      say(string.format(tr(
        "new voice: %s. It reads first now; stories it hasn't recorded show as text. Let the default narrator fill in under Options > Audio > Narrator and voices.",
        "new voice: %s. It reads first now; stories it hasn't recorded show as text. Let the default narrator fill in under Options > Narration voices."), title))
    elseif s.voiceFillGender or family(name) then
      say(string.format(tr(
        "new voice: %s. It's at the bottom of your narrator list. Move it up in Options > Audio > Narrator and voices to hear it first.",
        "new voice: %s. It's at the bottom of your narrator list. Move it up in Options > Narration voices to hear it first."), title))
    else
      say(string.format(tr(
        "new voice: %s. Move it to the top in Options > Audio > Narrator and voices to hear it.",
        "new voice: %s. Move it to the top in Options > Narration voices to hear it."), title))
    end
  end
  return waiting
end

-- Look for new voices (adoptNew), then rebuild. A move from the one-voice setting stays quiet until the voices it
-- adds could all load, and a pack combat kept waiting keeps Voice.deferred set for OnCombatEnded.
local function adoptAndRefresh()
  local waiting = adoptNew(Voice.migrated)
  if not waiting then Voice.migrated = nil end
  Voice.Refresh()
  Voice.deferred = Voice.deferred or waiting
end

-- Entering a zone with narrated places or people that no installed pack has (they're in a lands pack): say where to
-- get them, once per zone per session, unless narration is off or the hint is turned off in Options.
Voice.hinted = {}
function Voice.OnZone(zk)
  if ns.lang and ns.lang.edition then return end
  if not zk or Voice.hinted[zk] or S().packHints == false or Voice.Current() == "none" then return end
  -- The lands packs are English only: in another language its narrator's own pack (and its more people pack) has the
  -- places and people, so there's no lands pack to point to (QA 10/19: French named the English Alliance lands pack).
  if not sameLanguage(readingLocale(), "enUS") then return end
  if not Voice.ready then Voice.Refresh() end
  local db = ns.DB or {}
  local zone = db.zones and db.zones[zk]
  if not zone or not Voice.chain[1] then return end
  local missing = false
  -- (A clip of an optional pack of its own, ns.DB.clipPack (more places and people), isn't the lands packs' to give.)
  local optional = db.clipPack or {}
  for id in pairs(db.clipHash or {}) do
    local e = db.entries and db.entries[id:match("^(.-)#faq%d+$") or id]
    if e and e.z == zk and not Voice.provided[id] and not optional[id] then missing = true break end
  end
  if not missing then return end
  Voice.hinted[zk] = true
  local lands = (zone.fa == "alliance" and L["Alliance lands"]) or (zone.fa == "horde" and L["Horde lands"])
    or L["Alliance or Horde lands"]
  say(string.format(L["%s's places and people are narrated in the %s pack: %s"], zone.n, lands, Voice.DOWNLOADS))
end

-- A pack's name for players when it isn't installed (no title to read): LoreForever_Voice_Female_Horde -> "Female Horde".
function Voice.PackName(name)
  local rec = ns.Packs.Get(name)
  if rec and rec.title then return rec.title end
  local short = tostring(name or ""):gsub("^LoreForever_Voice_", ""):gsub("_", " ")
  return short
end

-- Which of a narrator's story downloads are missing, in the language shown, for its row in Options: a list of
-- CurseForge project names (empty: it's complete), and the name of the narrator's Complete project that brings them
-- all, if it has one. nil for a voice we don't list (a community narrator, or no stories in this language on
-- CurseForge). From ns.DB.narratorPacks (lore.voicepack.narrator_packs, from release/curseforge.json's live projects):
-- stories only, never quest dialogue (it's off by default), and decided by the packs in the add-on list, as the quest
-- band hint is. WoW can't open a web page, so the names are what to search for in the CurseForge app.
function Voice.PackGaps(key)
  local db = ns.DB and ns.DB.narratorPacks
  if type(db) ~= "table" or (ns.lang and ns.lang.edition) then return nil end
  local byLocale = db[Voice.KeyOf(key == AUTO and DEFAULT_PACK or key)]
  if type(byLocale) ~= "table" then return nil end
  local want
  for locale, set in pairs(byLocale) do
    if locale == readingLocale() then want = set break end
    if sameLanguage(locale, readingLocale()) then want = set end
  end
  if not want then return nil end
  local missing, named = {}, {}
  for _, pack in ipairs(want.packs or {}) do
    if not ns.Packs.Get(pack[1]) and not named[pack[2]] then
      named[pack[2]] = true
      missing[#missing + 1] = pack[2]
    end
  end
  return missing, want.complete
end

-- Say once if the saved voice can't be used (the saved choice is kept, so reinstalling it brings it back).
-- A missing pack also says where to get it: CurseForge carries only the main download, so a CurseForge update
-- removes voice packs that came from elsewhere, and the add-on would otherwise fall back without a word (LOR-136).
local function noticeMissing()
  local choice = Voice.Current()
  if not choice or choice == "auto" or choice == "none" then return end
  choice = packOf(choice)   -- the voice's pack in the language shown
  if Voice.chain[1] == choice then return end
  local why, code = Voice.Unusable(choice)
  if code == "MISSING" and questExtensions(Voice.KeyOf(choice))[1] then return end
  if code == "LANGUAGE" and Voice.LanguageGap() then return end   -- (noticeLanguage says why, and how to hear it)
  local title = Voice.PackName(choice)
  -- What plays instead: the default voice, nothing, or the next voice in the list (named).
  local nextVoice = Voice.chain[1]
  local fallback = (nextVoice and isDefault(nextVoice) and 1) or (nextVoice and 3) or 2
  local nextTitle = nextVoice and Voice.PackName(nextVoice)
  if code == "MISSING" then
    say(string.format(({ L["voice pack %s isn't installed; using the default voice."],
      L["voice pack %s isn't installed; using no narration."],
      L["voice pack %s isn't installed; using %s."] })[fallback], title, nextTitle))
    say(string.format(L["Get it again at %s, then type /reload."], Voice.DOWNLOADS))
  elseif why then
    say(string.format(({ L["voice pack %s can't be used: %s; using the default voice."],
      L["voice pack %s can't be used: %s; using no narration."],
      L["voice pack %s can't be used: %s; using %s."] })[fallback], title, why, nextTitle))
  else
    say(string.format(({ L["voice pack %s didn't load; using the default voice."],
      L["voice pack %s didn't load; using no narration."],
      L["voice pack %s didn't load; using %s."] })[fallback], title, nextTitle))
  end
end

-- Say once a session that the installed voices are in another language than the one shown (Voice.LanguageGap).
-- Before LOR-136 they were only greyed in Options, and the default voice's row even said "Not installed".
local function noticeLanguage()
  if Voice.toldLanguage then return end
  local gap = Voice.LanguageGap()
  if not gap then return end
  Voice.toldLanguage = true
  say(gap)
end

-- Say once that narration in another language is installed and how to hear it (Voice.UnusedLanguages), and again only
-- when the set of those languages changes: a player who keeps English on purpose isn't told at every login.
local function noticeUnused()
  if Voice.Current() == "none" then return end
  local words, key = Voice.UnusedLanguages()
  if not words or S().unusedLanguagesNoted == key then return end
  S().unusedLanguagesNoted = key
  say(words)
end

-- Say once that narration is installed without its language's text pack, where to get it (Voice.MissingTextPacks),
-- and again only when the set of those languages changes. Options > Packs > Installed packs keeps saying it on the pack's row.
local function noticeMissingText()
  if Voice.Current() == "none" then return end
  local lines, key = Voice.MissingTextPacks()
  if not lines then S().missingTextNoted = nil; return end   -- (put back without its text pack later: said again)
  if S().missingTextNoted == key then return end
  S().missingTextNoted = key
  for _, line in ipairs(lines) do say(line) end
end

-- Say once per add-on/pack version set when a loaded voice pack has OUTDATED_AT or more recordings that no longer
-- match their words, so they show as text (the PM's pick, LOR-673). Voice packs release independently of the core
-- add-on, so packs are checked by actual outdated clip count rather than comparing pack version to core version.
-- Only the packs already loaded for the voices in use are counted, 10 s after login (Voice.Init), so login isn't slower.
local OUTDATED_AT = 10
local function versionOf(name)
  local get = (_G.C_AddOns and C_AddOns.GetAddOnMetadata) or _G.GetAddOnMetadata
  local ok, v = pcall(get, name, "Version")
  return ok and type(v) == "string" and v or nil
end
-- A pack's recorded stories and quest pages whose words have changed since (as Options > Packs > Installed packs counts them).
local function outdatedIn(name, data, ids)
  if isNpcGreetingPack(name) then return 0 end
  local n, siblings = 0, siblingsOf(name)
  for id in pairs(data.clips or {}) do
    if not id:find("#faq", 1, true) and not isNpcVoiceClip(id) then
      local quest = isQuestClip(id)
      local expected
      if quest then
        if type(data.questVoice) ~= "table" then
          expected = (ns.DB.questClip and ns.DB.questClip[id])
            or (ns.DB.questClipAlt and ns.DB.questClipAlt[id])
        end
      else
        expected = ns.DB.clipHash and ns.DB.clipHash[id]
      end
      if expected and expected ~= "" and not Voice.ClipCurrent(id, name, expected)
          and not (not quest and Voice.Transport and Voice.Transport(id, name, true))
          and not currentIn(siblings, id, expected, quest) then
        n = n + 1
        if ids then ids[#ids + 1] = id end
      end
    end
  end
  return n
end
-- How many of a loaded pack's recordings show as text now (outdatedIn), for /lf qa; nil for a pack that isn't loaded.
function Voice.OutdatedIn(name)
  local data = ns.Packs.data[name]
  return data and outdatedIn(name, data) or nil
end
function Voice.NoticeOutdated()
  local core = versionOf("LoreForever")
  if not core then return end
  local titles, affected, seen, count = {}, {}, {}, 0
  for _, rec in ipairs(ns.Packs.registry) do
    local data = ns.Packs.data[rec.name]
    if rec.kind == "voice" and data and not rec.transportFor and sameLanguage(rec.locale, readingLocale()) then
      local ids = {}
      local n = outdatedIn(rec.name, data, ids)
      if n >= OUTDATED_AT then
        titles[#titles + 1] = rec.title or rec.name
        affected[#affected + 1] = rec.name .. "@" .. (versionOf(rec.name) or rec.version or "?")
        for _, id in ipairs(ids) do
          if not seen[id] then
            seen[id] = true
            count = count + 1
          end
        end
      end
    end
  end
  if #titles == 0 then S().outdatedNoted = nil; return end
  table.sort(affected)
  local key = core .. "|" .. table.concat(affected, ",")
  if S().outdatedNoted == key then return end
  S().outdatedNoted = key
  local msg = #titles == 1
    and L["%d recorded stories show as text because %s has outdated recordings. Update the pack in the CurseForge app, Willo, or at %s, then type /reload."]
    or L["%d recorded stories show as text because %s have outdated recordings. Update the packs in the CurseForge app, Willo, or at %s, then type /reload."]
  say(string.format(msg, count, table.concat(titles, ", "), Voice.DOWNLOADS))
end

-- At login: find the installed packs and load the chosen voice.
function Voice.Init()
  if not next(ns.Packs.registry) then ns.Packs.Scan() end
  prefs()
  if not Voice.foundHooked and ns.Collection then   -- (a new-page note's story joins the list: Voice.OnPageFound)
    Voice.foundHooked = true   -- (before the edition return: a community edition's notes bring their stories too)
    ns.Collection.OnFound(function(key) Voice.OnPageFound(key) end)
  end
  if ns.lang and ns.lang.edition then Voice.Refresh(); return end
  Voice.ForgetQuestPages()
  adoptAndRefresh()
  if not Voice.deferred then
    noticeMissing()
    noticeLanguage()
  end
  noticeUnused()
  noticeMissingText()
  if C_Timer and C_Timer.After then C_Timer.After(10, function() pcall(Voice.NoticeOutdated) end) end
  Voice.CheckSpoken()
  Voice.CheckQuestVoices()
  Voice.otherVoice = Voice.FindOtherVoice()
  Voice.HookSpoken()
  Voice.SwitchQuestVoicesOnce()
end

-- Combat ended: load the packs that had to wait, then relabel the panel.
function Voice.OnCombatEnded()
  if ns.NpcGreetings and ns.NpcGreetings.ApplyMutes then pcall(ns.NpcGreetings.ApplyMutes) end
  if not Voice.deferred then return end
  adoptAndRefresh()
  noticeMissing()
  noticeLanguage()
  if ns.UI and ns.UI.OnVoiceChanged then ns.UI.OnVoiceChanged(true) end   -- (the same voice: what plays plays on)
end

-- Quest pages the player asked for on purpose, with Listen on a quest's Chronicle page (UI.QuestPageClip marks the clips
-- of a playlist item that was asked for): they play whatever "Speak quest dialogue" says, which decides only what plays
-- by itself. This session only.
Voice.askedClips = {}

-- A recorded narration exists for this entry with the current voice (or quest dialogue Voice.QuestClip picked).
function Voice.HasAudio(key)
  if not ns.Lang.ValidateEdition() then return false end
  if isQuestClip(key) and not Voice.QuestDialogue() and not Voice.askedClips[key] and not Voice.askedClips[questClipBase(key)] then return false end
  if not Voice.ready then Voice.Refresh() end
  return key ~= nil and ((Voice.active[key] or Voice.questPaths[key] or Voice.gossipPaths[key]) ~= nil
    or (ns.GossipVoice ~= nil and type(key) == "string" and key:sub(1, 7) == "gossip:"
      and ns.GossipVoice.PathsFor(key) ~= nil))
end

-- Recheck permission at every real audio start, including queues and restored playback targets.
function Voice.CanPlay(key)
  if Voice.shuttingDown then return false end
  local _, qpart = Voice.ParseQuestClip(key)
  if qpart == "objectives" and not Voice.QuestObjectives() then return false end
  if not ns.Lang.ValidateEdition() then return false end
  if ns.lang and ns.lang.edition then
    local base, original = (type(key) == "string" and key or ""):match("^(.-)#faq(%d+)$")
    local e = ns.DB.entries[base or key]
    if not e or (base and not ns.Lang.FaqIndex(base, original)) then return false end
  end
  if ns.UI and ns.UI.CanPlayClip then return ns.UI.CanPlayClip(key) end
  return type(key) == "string" and not key:match("#faq%d+$") and not key:match("#section%d+$")
end

-- Every clip id the current voice can play (id -> paths), for the Listen tab.
function Voice.Clips()
  if not ns.Lang.ValidateEdition() then return {} end
  if not Voice.ready then Voice.Refresh() end
  return Voice.active
end

-- The choices for the one-voice picker: Default, each installed voice pack, No narration ("none": every voice off; it
-- was "Game voice only" while the game's text-to-speech read what had no recording).
-- Loading a voice pack only reads its list of clips, so all of them are loaded here to show their counts.
function Voice.Choices()
  if ns.lang and ns.lang.edition then
    local e = ns.lang.edition
    return { { value = "edition:" .. e.id, label = e.name or e.id }, { value = "none", label = L["No narration"] } }
  end
  local def = Voice.DefaultPack()
  local defRec = def and ns.Packs.Get(def)
  local defWhy
  if not def then defWhy = defaultWhy() end
  local out = { { value = "auto", label = defRec and string.format(L["Default (%s)"], defRec.title) or L["Default"],
    note = defWhy } }
  local listed, voices = {}, ns.Packs.List("voice")
  for _, r in ipairs(voices) do
    -- One choice per voice (Voice.KeyOf), shown by its pack in the language the add-on shows.
    local key = Voice.KeyOf(r.name)
    local name = packOf(key)
    local rec = ns.Packs.Get(name) or r
    if not isDefault(key) and not listed[key] then ensure(name) end   -- (loading also reads metadata unreadable before it)
    -- Lands and quest packs extend a voice; they aren't one (one in another language isn't loaded: its name says it).
    if not isDefault(key) and not listed[key] and not extendsVoice(rec, voices) then
      listed[key] = true
      local why = Voice.Unusable(name)
      local have = not why and Voice.Count(name)
      out[#out + 1] = { value = key, rec = rec, why = why,
        label = have and string.format(have == 1 and L["%s (%d narration)"] or L["%s (%d narrations)"], rec.title, have)
          or rec.title }
    end
  end
  out[#out + 1] = { value = "none", label = L["No narration"] }
  return out
end

-- The line under the voice list: how many narrations your voices cover together (the rest show as text only), with
-- the first voice's credit. (Each voice's own counts are on its row: Voice.List.)
function Voice.Status(loreCounts)
  if ns.lang and ns.lang.edition and not ns.Lang.ValidateEdition() then
    return L["Edition unavailable: repair both components and reload, or select another edition in Language options."]
  end
  if Voice.Current() == "none" then return L["Recorded narrations are off: tick a voice to hear them."] end
  local lines, first = {}, Voice.chain[1]
  if Voice.deferred then lines[#lines + 1] = L["Some voices load after combat."] end
  if not first then
    lines[#lines + 1] = Voice.LanguageGap()
      or string.format(L["No recorded narrations installed. Get a voice at %s, then type /reload."], Voice.DOWNLOADS)
    return table.concat(lines, " ")
  end
  if Voice.SoundOff() == "all" then lines[#lines + 1] = L["The game's sound is off, so recorded narrations can't play (System > Sound)."] end
  local covered = 0
  for id in pairs(Voice.servedBy) do if not partOfStory(id) then covered = covered + 1 end end
  local count = covered >= Voice.total and L["%d of %d narrations."] or L["%d of %d narrations; the rest show as text only."]
  if loreCounts then
    count = covered >= Voice.total and L["%d of %d lore recordings."] or L["%d of %d lore recordings; the rest show as text only."]
  end
  local rec = ns.Packs.Get(first)
  lines[#lines + 1] = (rec and rec.credit and (rec.credit:gsub("%.$", "") .. ". ") or "")
    .. string.format(count, covered, Voice.total)
  return table.concat(lines, " ")
end

-- The voice list as Options and /lore voice show it, in order. Each row: key (as saved in voiceOrder), name (its
-- pack, or nil when the default voice isn't installed), title, label (as shown), default (the "auto" row), on
-- (ticked), why it can't be used (nil if it can), missing (not installed), have/stale (its current and outdated
-- recordings), plays (how many narrations it plays with the list as it is), races (its X-LoreForever-Races text, if
-- any), and for our narrators lacking (the CurseForge projects of its stories not installed; empty when it's complete)
-- and complete (its Complete project's name, if it has one: Voice.PackGaps). Packs are loaded to count them.
function Voice.List()
  local edition = ns.lang and ns.lang.edition
  if edition then
    local have = 0
    for _ in pairs(Voice.Clips()) do have = have + 1 end
    return { { key = "edition:" .. edition.id, name = edition.voiceName, title = edition.name or edition.id,
      label = edition.name or edition.id, on = not S().editionVoiceOff, have = have, stale = 0, plays = have } }
  end
  local s, out = prefs(), {}
  for _, key in ipairs(s.voiceOrder) do
    local name = packOf(key)
    local why, code
    if name then
      why, code = Voice.Unusable(name)
    else   -- the default voice with no pack in the language shown: in another language, or not installed
      why, code = defaultWhy()
      if code ~= "MISSING" then name = DEFAULT_PACK end
    end
    local base = key == AUTO and DEFAULT_PACK or key
    local exts = code == "MISSING" and questExtensions(base) or nil
    local extOnly = (exts and exts[1] ~= nil) or false
    local have, stale = 0, 0
    if not why then
      if ensure(name) then have, stale = Voice.Count(name) else why, code = Voice.Unusable(name) end
    elseif extOnly then
      why, code = nil, nil
    end
    local st = (name and Voice.stats[name]) or (extOnly and Voice.stats[base])
    local title = name and Voice.PackName(name)
    local lacking, complete = Voice.PackGaps(key)
    out[#out + 1] = { key = key, name = name, title = title or L["Default"],
      label = (key == AUTO and title and string.format(L["Default (%s)"], title)) or title or L["Default"],
      default = key == AUTO, on = not s.voiceOff[key], why = why, missing = code == "MISSING",
      extOnly = extOnly, have = have, stale = stale, plays = st and st.plays or 0,
      races = name and ns.Packs.Get(name) and ns.Packs.Get(name).races or nil,
      lacking = lacking, complete = complete }
  end
  return out
end

-- Changes to the list take effect at once. In combat, packs that aren't loaded yet join when it ends (Refresh sets
-- Voice.deferred), and the status line says so.
local function listChanged()
  Voice.Refresh(true)
  if ns.UI and ns.UI.OnVoiceChanged then ns.UI.OnVoiceChanged() end
end

-- Move a voice up (-1) or down (1) the list. Returns true if it moved.
function Voice.Move(key, delta)
  local order = prefs().voiceOrder
  for i, k in ipairs(order) do
    if k == key then
      local j = i + delta
      if j < 1 or j > #order then return false end
      order[i], order[j] = order[j], order[i]
      listChanged()
      return true
    end
  end
  return false
end

-- Tick or untick a voice.
function Voice.SetOn(key, on)
  if ns.lang and ns.lang.edition then
    S().editionVoiceOff = not on or nil
    listChanged()
    return
  end
  prefs().voiceOff[key] = (not on) or nil
  listChanged()
end

-- Take a voice that isn't installed off the list (the default voice always stays). Returns true if it went.
function Voice.Forget(key)
  local base = key == AUTO and DEFAULT_PACK or key
  if key == AUTO or ns.Packs.Get(packOf(key)) or questExtensions(base)[1] then return false end
  local s = prefs()
  for i = #s.voiceOrder, 1, -1 do
    if s.voiceOrder[i] == key then table.remove(s.voiceOrder, i) end
  end
  s.voiceOff[key] = nil
  listChanged()
  return true
end

-- How voices share a story: "story" (a story and its questions in one voice), "zone" or "line" (see Refresh).
function Voice.SetGroup(mode)
  prefs().voiceGroup = mode
  listChanged()
end

-- Put a voice ("auto", or a pack's add-on name) at the top of the list, ticked along with the default voice, or
-- untick every voice ("none"): what picking in the one-voice picker means. Returns true, or false and why not.
function Voice.SetPack(value)
  if ns.lang and ns.lang.edition then
    if value ~= "none" and value ~= "auto" and value ~= "edition:" .. ns.lang.edition.id then
      return false, L["Select a contributor edition or stock language in Options and reload"]
    end
    Voice.SetOn("edition:" .. ns.lang.edition.id, value ~= "none")
    return true
  end
  if value ~= "auto" and value ~= "none" then
    if InCombatLockdown and InCombatLockdown() then return false, L["Can't switch voice during combat"] end
    value = Voice.KeyOf(value)   -- a voice is kept by its key; its pack in the language shown is what loads
    local name = packOf(value)
    ensure(name)
    local why, code = Voice.Unusable(name)
    if code == "MISSING" and questExtensions(value)[1] then
      why = nil
    elseif not why and not ns.Packs.IsLoaded(name) then
      why = L["Didn't load"]
    end
    if why then return false, why end
  end
  apply(prefs(), value)
  Voice.Refresh(true)
  if ns.UI and ns.UI.OnVoiceChanged then ns.UI.OnVoiceChanged() end
  return true
end

-- The voice whose sample is playing (Voice.Preview, by list key), or nil. Options shows Stop on its row; anything
-- that stops playback (Voice.Stop: the player, global Stop, another narration) ends it, and so does the clip ending.
local function setPreview(key)
  if not key then Voice.previewClip = nil end
  if Voice.previewing == key then return end
  Voice.previewing = key
  if ns.Options and ns.Options.OnPreviewChanged then ns.Options.OnPreviewChanged() end
end

local function watchPreview(handle)
  local started = GetTime and GetTime() or 0
  local function check()
    if Voice.handle ~= handle or not Voice.previewing then return end
    if not Voice.CanPlay(Voice.previewClip) then return Voice.StopPreview() end
    local playing
    if _G.C_Sound and C_Sound.IsPlaying then
      local ok, p = pcall(C_Sound.IsPlaying, handle)
      if ok then playing = p end
    end
    -- Clients that can't tell whether a sound plays: give up after a minute and a half (samples are shorter).
    if playing == false or (GetTime and GetTime() or 0) - started > 90 then
      Voice.handle = nil
      setPreview(nil)
    else
      C_Timer.After(0.5, check)
    end
  end
  C_Timer.After(0.5, check)
end

-- Stop a sample that's playing (closing Options, opening the panel); leaves other playback alone.
function Voice.StopPreview()
  if Voice.previewing then Voice.Stop() end
end

-- Play a voice's sample (its X-LoreForever-Sample clip, else its first clip). Returns true, or false and why not in
-- words for Options (LOR-136: it said only "Nothing to preview"). "none" (no narration) has nothing to play.
function Voice.Preview(value)
  if Voice.shuttingDown then return false end
  if ns.lang and ns.lang.edition then return false, L["Listen to an entry in this edition"] end
  if ns.UI and ns.UI.StopAll then ns.UI.StopAll() else Voice.Stop() end
  if value == "none" then return false end
  if Voice.SoundOff() == "all" then
    return false, L["The game's sound is off, so recorded narrations can't play (System > Sound)."]
  end
  local name = packOf(value)
  local data = ensure(name)
  local why
  if not data then
    if name then why = Voice.Unusable(name) or L["Didn't load"] else why = defaultWhy() end
    why = Voice.LanguageGap() or why
  end
  if not data and value ~= "auto" then   -- the saved voice can't be used: preview the one that actually plays
    name = Voice.DefaultPack()
    data = ensure(name)
  end
  if not data then return false, why end
  if not _G.PlaySoundFile then return false end
  -- Current clips only, the sample first, then the rest in order, until one plays.
  local rec, hashes, ids = ns.Packs.Get(name), ns.DB.clipHash or {}, {}
  for k, h in pairs(data.clips) do
    if Voice.ClipCurrent(k, name, hashes[k]) and k ~= rec.sample and Voice.CanPlay(k) then ids[#ids + 1] = k end
  end
  table.sort(ids)
  if rec.sample and hashes[rec.sample] and Voice.ClipCurrent(rec.sample, name, hashes[rec.sample]) and Voice.CanPlay(rec.sample) then
    table.insert(ids, 1, rec.sample)
  end
  if not ids[1] then return false, L["None of its recordings match this version of Lore Forever."] end
  for i = 1, math.min(#ids, 5) do
    -- The main download leaves out a story's overview when its current complete recording plays instead, and a long
    -- recording ships in pieces: their first piece is the sample then.
    local whole = Voice.Transport and (Voice.Transport(ids[i], name, true) or Voice.Transport(ids[i], name))
    for _, path in ipairs({ Voice.ClipPath(name, ids[i], data.ext), whole and whole.rates[1][1].path or nil }) do
      local ok, willPlay, handle = pcall(PlaySoundFile, path, channel())
      if ok and willPlay then
        Voice.handle = handle
        Voice.previewClip = ids[i]
        setPreview(value)
        watchPreview(handle)
        return true
      end
    end
  end
  return false, string.format(L["A recording didn't play (%s). If it keeps happening, reinstall that voice."],
    Voice.ClipPath(name, ids[1], data.ext))
end

-- Say once a session why a recording didn't play, so the player isn't left with silence and no reason.
local function warnCantPlay(path)
  if Voice.warnedCantPlay then return end
  Voice.warnedCantPlay = true
  if Voice.SoundOff() == "all" then
    say(L["The game's sound is off, so recorded narrations can't play (System > Sound)."])
  else
    say(string.format(L["A recording didn't play (%s). If it keeps happening, reinstall that voice."], tostring(path)))
  end
end

local function now() return GetTime and GetTime() or 0 end
Voice._now = now

-- fade: it fades out over FADE_MS instead of cutting (a pause, a hold, Next: rule 13, LOR-1388). StopSound takes a
-- fade time on Classic-era clients; one that ignores it cuts, as before.
local FADE_MS = 400
local function stopSound(h, fade)
  if not (h and _G.StopSound) then return end
  if fade then pcall(StopSound, h, FADE_MS) else pcall(StopSound, h) end
end
function Voice.StopGreeting()
  local h = Voice.greetHandle
  Voice.greetHandle = nil
  if h and _G.StopSound then pcall(StopSound, h, 150) end
end
function Voice.Stop(fade)
  stopSound(Voice.handle, fade)
  stopSound(Voice.tailHandle, fade)
  Voice.StopGreeting()
  Voice.handle, Voice.tailHandle, Voice.transport, Voice.transportToken, Voice.ended, Voice.failed = nil, nil, nil, nil, nil, nil
  setPreview(nil)
end

-- PLAYER_LOGOUT also runs for /reload. Block delayed callbacks from starting another sound in this runtime.
function Voice.Shutdown()
  Voice.shuttingDown = true
  Voice.autoToken, Voice.autoStarted = nil, nil
  Voice.talkToken, Voice.spokenGraceToken, Voice.spokenReleaseToken = nil, nil, nil
  Voice.spokenGraceUntil = 0
  Voice.StopGreeting()
  ns.UI.StopAll()
end

-- Heard: every narration this character has played, so arriving somewhere again doesn't replay it. Kept per
-- character in LoreForeverDB.heard = { ["Name-Realm"] = { [clip id] = time first heard } }. Quest dialogue isn't
-- kept: a quest giver speaks each time you open the page (Voice.OnQuestFrame).
local heardRev = 0
local heardCacheAll, heardCacheWho, heardCacheTbl
function Voice.HeardRevision() return heardRev end
function Voice.BumpHeardRevision() heardRev = heardRev + 1 end
local function heardStore()
  if type(LoreForeverDB) ~= "table" then return nil end
  if type(LoreForeverDB.heard) ~= "table" then LoreForeverDB.heard = {} end
  local all = LoreForeverDB.heard
  local who = (ns.Journey and ns.Journey.CharKey and ns.Journey.CharKey()) or "?"
  if heardCacheTbl and heardCacheAll == all and heardCacheWho == who and all[who] == heardCacheTbl then
    return heardCacheTbl
  end
  local t = all[who]
  if type(t) ~= "table" then
    t = {}
    all[who] = t
  end
  -- What was kept under the realm's other spelling ("Name-Classic Beta PvE") is this character's too: it joins, once
  -- (Journey.Realm: before 0.25.1 that key split what a character had heard, so heard stories played again).
  local name, realm = who:match("^(.-)%-(.*)$")
  local ok, spaced = pcall(function() return GetRealmName and GetRealmName() end)
  local other = name and ok and type(spaced) == "string" and spaced ~= realm and (name .. "-" .. spaced)
  if other and type(all[other]) == "table" then
    for id, at in pairs(all[other]) do
      if t[id] == nil or (type(at) == "number" and type(t[id]) == "number" and at > 0 and at < t[id]) then t[id] = at end
    end
    all[other] = nil
  end
  heardCacheAll, heardCacheWho, heardCacheTbl = all, who, t
  heardRev = heardRev + 1
  return t
end

function Voice.Heard(id)
  -- Asking saves nothing: a character who has heard nothing yet has no record to make (the Found counts ask for every
  -- page found).
  if type(LoreForeverDB) ~= "table" or type(LoreForeverDB.heard) ~= "table" then return false end
  local t = id and heardStore()
  return (t and t[id] ~= nil) or false
end

function Voice.MarkHeard(id)
  if partOfStory(id) then return end
  local t = id and heardStore()
  if t and t[id] == nil then
    t[id] = (time and time()) or 0
    heardRev = heardRev + 1
  end
end

-- Quest pages that 0.7.0 kept as heard ("questtext:176:detail", "quest:176#detail") go, every character's: they
-- no longer mean anything, and they'd count as narrations in "Reset heard narrations". Voice.Init runs it.
function Voice.ForgetQuestPages()
  local all = type(LoreForeverDB) == "table" and LoreForeverDB.heard
  for _, t in pairs(type(all) == "table" and all or {}) do
    if type(t) == "table" then
      for id in pairs(t) do
        if type(id) == "string" and (id:find("^questtext:") or isQuestClip(id)) then t[id] = nil end
      end
    end
  end
  heardRev = heardRev + 1
end

-- Forget what this character has heard (Options' "Reset heard narrations"). Returns count forgotten and an undo snapshot.
function Voice.ResetHeard()
  local t, n, old = heardStore(), 0, {}
  for id, at in pairs(t or {}) do
    old[id] = at
    t[id] = nil
    n = n + 1
  end
  local oldAuto = {}
  for id, at in pairs(Voice.autoSession or {}) do
    oldAuto[id] = at
    if at and old[id] == nil then n = n + 1 end
  end
  Voice.autoSession = {}
  heardRev = heardRev + 1
  return n, { heard = old, autoSession = oldAuto }
end

-- Restore a ResetHeard snapshot (Options' "Undo"), keeping anything newly heard between Reset and Undo.
function Voice.RestoreHeard(snap)
  if type(snap) ~= "table" then return 0 end
  local t, restored, seen = heardStore(), 0, {}
  if t then
    for id, at in pairs(snap.heard or {}) do
      if t[id] == nil or (type(at) == "number" and type(t[id]) == "number" and at > 0 and at < t[id]) then
        t[id] = at
      end
      seen[id] = true
      restored = restored + 1
    end
  end
  heardRev = heardRev + 1
  Voice.autoSession = Voice.autoSession or {}
  for id, v in pairs(snap.autoSession or {}) do
    if Voice.autoSession[id] == nil then
      Voice.autoSession[id] = v
    end
    if v and not seen[id] then
      seen[id] = true
      restored = restored + 1
    end
  end
  return restored
end

-- The add-on folder a recording's path is in: Interface\AddOns\<pack>\Audio\... -> <pack>.
function Voice.PackOf(path)
  return type(path) == "string" and path:match("^Interface\\AddOns\\([^\\]+)\\") or nil
end


-- Segmented transport uses real files; the game has no sound pause, seek or rate API.
-- Pack metadata version 1 is optional and bound to the exact source recording (and full-safe script when present).
local function finite(n) return type(n) == "number" and n == n and n > 0 and n < math.huge end
local function transportPath(pack, file)
  if type(file) ~= "string" then return nil end
  file = file:gsub("/", "\\")
  if not file:match("^Audio\\[%w_%.%-%\\]+$") or file:find("..", 1, true) then return nil end
  if not (file:match("%.mp3$") or file:match("%.ogg$")) then return nil end
  return "Interface\\AddOns\\" .. pack .. "\\" .. file
end

local function dense(parts)
  if type(parts) ~= "table" or #parts == 0 or #parts > 4096 then return false end
  local count = 0
  for i in pairs(parts) do
    if type(i) ~= "number" or i % 1 ~= 0 or i < 1 or i > #parts then return false end
    count = count + 1
  end
  return count == #parts
end

Voice.brokenTransport = {}
function Voice.Transport(key, pack, wholeRecording)
  if ns.lang and ns.lang.edition then return nil end -- contributed overviews never become inherited full reads
  if Voice.brokenTransport[tostring(pack) .. ":" .. tostring(key)] then return nil end
  local data = pack and ns.Packs.data[pack]
  local row = data and data.transportVersion == 1 and type(data.transport) == "table" and data.transport[key]
  -- A complete story split inside its sentence pauses (chain = true, LOR-346) plays its pieces back to back: each
  -- handoff falls in a pause. The older prototype's pieces were cut every six seconds, often mid-word, and gapped in
  -- the client, so those stay behind the explicit opt-in; ordinary listening uses the single recording.
  -- Answers, quest dialogue and overviews split the same way (no fullHash) carry no script: Clips.lua's hash binds them.
  local chain = type(row) == "table" and row.chain == true
  if not wholeRecording and not chain and S().experimentalSegmentedPlayback ~= true then return nil end
  if type(row) ~= "table" or type(row.hash) ~= "string" or row.hash == ""
      or row.hash ~= (data.clips and data.clips[key])
      or not ((chain and row.fullHash == nil and row.text == nil)
        or (type(row.text) == "string" and row.text:find("%S") and #row.text <= 65536)) then return nil end
  if row.fullHash ~= nil and ((ns.DB.fullclipsLocale or "enUS") ~= readingLocale()
      or type(row.fullHash) ~= "string" or row.fullHash ~= (ns.DB.fullclips and ns.DB.fullclips[key])) then
    return nil
  end
  local assetPack = row.assetPack == nil and pack or row.assetPack
  if type(assetPack) ~= "string" or not assetPack:match("^[%w_%-]+$") then return nil end
  if assetPack ~= pack and not ns.Packs.Get(assetPack) then return nil end
  local base = row["1"]
  if not dense(base) then return nil end
  if wholeRecording and (not row.fullHash or (#base ~= 1 and not chain)) then return nil end
  local starts, total = {}, 0
  for i, part in ipairs(base) do
    if type(part) ~= "table" or not finite(part.duration) or part.duration > 600 then return nil end
    local start = part.start ~= nil and part.start or total
    if type(start) ~= "number" or start ~= start or start < 0 or start == math.huge then return nil end
    if (i == 1 and start ~= 0) or (i > 1 and (start <= starts[i - 1] or math.abs(start - total) > 0.5)) then return nil end
    starts[i], total = start, start + part.duration
  end
  local out = { key = key, pack = pack, assetPack = assetPack, hash = row.hash, fullHash = row.fullHash, duration = total,
    text = type(row.text) == "string" and row.text or nil, chain = chain and #base > 1, rates = {} }
  for i, part in ipairs(chain and base or {}) do   -- head = n: the piece starts section n (spoken headings)
    local n = part.head
    if i > 1 and type(n) == "number" and n % 1 == 0 and n >= 1 and n <= 99 then
      out.heads = out.heads or {}
      out.heads[i] = n
    end
  end
  for _, rate in ipairs(Voice.PLAYBACK_RATES) do
    local parts, valid, list = row[tostring(rate)], true, {}
    if not dense(parts) or #parts ~= #base then valid = false end
    for i, part in ipairs(valid and parts or {}) do
      local path = type(part) == "table" and transportPath(assetPack, part.file)
      local duration = type(part) == "table" and part.duration
      local length = (starts[i + 1] or total) - starts[i]
      if not path or not finite(duration) or duration > 600 or math.abs(duration * rate - length) > 0.75
          or (part.start ~= nil and part.start ~= starts[i]) then valid = false break end
      list[i] = { path = path, duration = duration, start = starts[i], finish = starts[i + 1] or total }
    end
    if valid then out.rates[rate] = list end
  end
  return out.rates[1] and out or nil
end

function Voice.TransportFor(key, pack)
  if not Voice.HasAudio(key) then return nil end
  for _, path in ipairs(Voice.active[key] or Voice.questPaths[key] or Voice.gossipPaths[key] or {}) do
    local source = Voice.PackOf(path)
    local row = (not pack or source == pack) and Voice.Transport(key, source)
    if row then return row end
  end
end

-- How long `key`'s recording plays, in seconds, or nil when no pack says: its pieces' length, else the pack's own
-- (P.len). For the queue's rows (LOR-1388: "each row shows its length").
function Voice.ClipLength(key)
  if not (key and Voice.HasAudio(key)) then return nil end
  local row = Voice.TransportFor(key)
  if row and finite(row.duration) then return row.duration end
  for _, path in ipairs(Voice.active[key] or Voice.questPaths[key] or Voice.gossipPaths[key] or {}) do
    local pack = Voice.PackOf(path)
    local n = pack and Voice.PackLength(ns.Packs.data[pack], key)
    if n then return n end
  end
end

-- Where section 1 starts in a complete story's pieces (the piece marked head = 1, scripts/transport_assets.py), in
-- seconds, or nil where the recording has no such mark (one piece, an older pack, no cut there).
function Voice.SectionOneAt(row)
  for i, n in pairs(row and row.heads or {}) do
    if n == 1 then return row.rates[1][i].start end
  end
end

-- The pieces a play from the start would pick (the first voice's recording, Voice.Play), when it's in pieces: a
-- complete story, or a language recording, which has no complete-story row (its marks say if it starts a section);
-- nil otherwise.
function Voice.StoryPieces(key)
  local paths = Voice.HasAudio(key) and (Voice.active[key] or Voice.questPaths[key])
  local pack = paths and paths[1] and Voice.PackOf(paths[1])
  local row = pack and (Voice.Transport(key, pack, true) or Voice.Transport(key, pack))
  return row and row.chain and row or nil
end

local function soundPlaying()
  if Voice.handle and _G.C_Sound and C_Sound.IsPlaying then
    local ok, playing = pcall(C_Sound.IsPlaying, Voice.handle)
    if ok then return playing end
  end
end

function Voice.Position()
  local t = Voice.transport
  if not t then return nil end
  local part = t.parts[t.index]
  local elapsed = math.max(0, ((GetTime and GetTime()) or 0) - t.started)
  return t.failedOffset or math.min(part.finish, part.start + elapsed * t.rate), t.row.duration, t.rate
end

-- The next piece starts on the clock, HANDOFF_EARLY before the one playing is due to end, not once the game reports
-- it stopped: waiting for that, then for the next sound to start, left a gap at every handoff. The piece that played
-- keeps going under it (Voice.tailHandle): it ends in the pause the cut sits in, so nothing audible overlaps, and as
-- each piece starts with the same delay in the game, the pause keeps its recorded length.
local HANDOFF_EARLY = 0.02

local function segment(t, index, scheduled)
  if not Voice.CanPlay(t.row.key) then return false end
  local part = t.parts[index]
  if not part then return false end
  local previous = Voice.handle
  local ok, plays, handle = pcall(PlaySoundFile, part.path, channel())
  if not (ok and plays) then return false end
  local now = (GetTime and GetTime()) or 0
  if scheduled then
    -- Long finished (pieces run six seconds or more); the one just handed over plays out its pause.
    if Voice.tailHandle and _G.StopSound then pcall(StopSound, Voice.tailHandle) end
    Voice.tailHandle = previous
  end
  -- Time each piece from when the last one was due to end, so a late frame doesn't add up over a story; after a
  -- longer stall (a loading screen) start the clock again. t.late: how late this handoff was (/lore qa reports it).
  t.late = scheduled and now - scheduled or nil
  if not (scheduled and now - scheduled < 0.25) then scheduled = now end
  Voice.handle, t.index, t.started, t.seenPlaying = handle, index, scheduled, false
  if Voice.lastClip then Voice.lastClip.path = part.path end
  return true
end

-- Spoken headings (lore.titles): the piece that starts section n of a story (row.heads) follows the section's heading,
-- <key>#head<n>, when the voice telling the story has it, the same rule as its title (UI). The heading takes no time in
-- the story: it starts and finishes where the section does, so a resume there plays the section, not the heading.
local function withHeadings(row, parts)
  if not row.heads then return parts end
  local served, out = Voice.servedBy or {}, {}
  for i, part in ipairs(parts) do
    local id = row.heads[i] and row.key .. "#head" .. row.heads[i]
    local path = id and served[id] ~= nil and served[id] == served[row.key] and Voice.HasAudio(id)
      and (Voice.active[id] or {})[1]
    local seconds = path and Voice.PackLength(ns.Packs.data[Voice.PackOf(path)], id)
    if seconds then
      out[#out + 1] = { path = path, duration = seconds, start = part.start, finish = part.start, heading = id }
    end
    out[#out + 1] = part
  end
  return out
end

local function beginTransport(row, options)
  local rate = 1
  local offset = options and tonumber(options.offset) or 0
  if not offset or offset ~= offset or offset < 0 or offset == math.huge or offset >= row.duration then offset = 0 end
  local parts, index = withHeadings(row, row.rates[rate]), 1
  for i, part in ipairs(parts) do if part.start <= offset then index = i else break end end
  -- A full listen from section 1 (UI) opens with that section's heading, where it has one.
  local before = parts[index - 1]
  if options and options.section and before and before.heading and before.start == offset then index = index - 1 end
  local t = { row = row, parts = parts, rate = rate, index = index, lastTick = (GetTime and GetTime()) or 0 }
  -- A heading that won't play is left out: its section plays without it (LOR-1084: a broken or partial install).
  if not segment(t, index) and not (parts[index].heading and segment(t, index + 1)) then return false end
  Voice.transport, Voice.transportToken = t, {}
  local token = Voice.transportToken
  local function tick()
    if Voice.transportToken ~= token or Voice.transport ~= t then return end
    if not Voice.CanPlay(t.row.key) then
      if ns.UI and ns.UI.StopAll then ns.UI.StopAll() else Voice.Stop() end
      return
    end
    local now = (GetTime and GetTime()) or 0
    local part = t.parts[t.index]
    local elapsed = now - t.started
    local playing = soundPlaying()
    -- Frames stopped for a while (a loading screen): the piece may have ended unseen. That's no failure; go on with
    -- the next piece now (or end after the last), unless the game says it still plays.
    local stalled = now - t.lastTick > 1
    t.lastTick = now
    local function fail(path, offset)
      if Voice.handle and _G.StopSound then pcall(StopSound, Voice.handle) end
      warnCantPlay(path)
      t.failedOffset = offset
      Voice.handle, Voice.transportToken, Voice.failed = nil, nil, true
    end
    if playing == true then t.seenPlaying = true end
    if not stalled and elapsed > part.duration + 5 then
      -- A stalled handle is a failure, never successful completion of the story.
      fail(part.path, part.start)
      return
    end
    -- Give an initially delayed sound handle time to start. Once observed playing, no extra gap is needed.
    local stopped = playing == false and (t.seenPlaying or elapsed >= math.min(1, part.duration))
    if not stalled and stopped and elapsed < part.duration - 0.75 then
      -- A heading that stops short is left out the same way: on to its section now.
      if part.heading and segment(t, t.index + 1) then
        C_Timer.After(0.05, tick)
      else
        fail(part.path, part.start)
      end
      return
    end
    local last = t.index >= #t.parts
    if last and (stopped or (playing == nil and elapsed >= part.duration) or (stalled and playing ~= true)) then
      Voice.handle, Voice.tailHandle, Voice.transport, Voice.transportToken, Voice.ended = nil, nil, nil, nil, true
      return
    end
    if not last and (elapsed >= part.duration - HANDOFF_EARLY or (stalled and playing ~= true)) then
      local nextPart, at = t.parts[t.index + 1], stalled and now or t.started + part.duration
      local handed = segment(t, t.index + 1, at)
      if not handed and nextPart.heading and t.parts[t.index + 2] then   -- (a heading that won't play: its section)
        nextPart = t.parts[t.index + 2]
        handed = segment(t, t.index + 2, at)
      end
      if not handed then
        fail(nextPart.path, nextPart.start)
        return
      end
      part, elapsed = nextPart, ((GetTime and GetTime()) or 0) - t.started
    end
    -- Wake in time for the next handoff; otherwise look a few times a second (a piece that stops early has failed).
    local due = t.index < #t.parts and part.duration - HANDOFF_EARLY - elapsed or 0.1
    C_Timer.After(math.max(0.01, math.min(0.1, due)), tick)
  end
  C_Timer.After(0.05, tick)
  return true
end


-- How long the pack's recording of `key` plays, in seconds, or nil when the pack doesn't say (an older pack, a story in
-- pieces, a community voice). Packs write it at build time from the MP3 itself (Clips.lua, P.len).
function Voice.PackLength(data, key)
  local tenths = data and type(data.len) == "table" and tonumber(data.len[key])
  if tenths and tenths > 0 then return tenths / 10 end
  return nil
end

-- Play an entry's recorded narration: the chosen voice's file, or the next voice's if the game can't play it (e.g.
-- the file is missing from the pack). Returns true if it started. Narrations are marked heard; quest dialogue isn't.
-- An arrival story waiting for its turn that plays some other way (you play it, or your playlist does) stops waiting.
-- Voice.lastClip keeps the recording that played last, after it ends too: its clip id, the pack whose file played
-- and the hash that file was recorded from, for "Report a problem with this narration" (ClipReport.lua, LOR-232).

-- LOR-1844 & LOR-1845: Repeatable quest detection, quest voice exclusion list, narrator-only mode, and NPC mute.
local DEFAULT_EXCLUDED_QUESTS = { [99411] = true }
local DEFAULT_QUEST_TITLES = { [99411] = "Kyle's Gone Missing!" }

local function usableCall(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, v = pcall(fn, ...)
  if not ok or not (ns.Context and ns.Context.Usable and ns.Context.Usable(v)) then return nil end
  return v
end

local function isTruthyFlag(v)
  return v == true or v == 1
end

local function questTitleOf(qid)
  qid = tonumber(qid)
  if not qid then return nil end
  local kept = ns.Log and ns.Log.KeptQuest and ns.Log.KeptQuest(qid)
  if kept and type(kept.title) == "string" and kept.title ~= "" then return kept.title end
  local QL = _G.C_QuestLog
  local t = usableCall(QL and QL.GetTitleForQuestID, qid)
  if type(t) == "string" and t ~= "" then return t end
  local key = ns.DB and ns.DB.index and ns.DB.index.quest and ns.DB.index.quest[qid]
  local e = key and ns.DB and ns.DB.entries and ns.DB.entries[key]
  if e and type(e.n) == "string" and e.n ~= "" then return e.n end
  return DEFAULT_QUEST_TITLES[qid]
end
Voice.QuestTitle = questTitleOf

function Voice.IsRepeatableQuest(qid)
  qid = tonumber(qid)
  if qid and qid <= 0 then return false end
  local openQid = usableCall(_G.GetQuestID)
  if (not qid) or (type(openQid) == "number" and openQid > 0 and openQid == qid) then
    if isTruthyFlag(usableCall(_G.QuestIsDaily)) or isTruthyFlag(usableCall(_G.QuestIsWeekly)) then
      return true
    end
  end
  if not qid then return false end
  local QL = _G.C_QuestLog
  if isTruthyFlag(usableCall(QL and QL.IsRepeatableQuest, qid)) then return true end
  if isTruthyFlag(usableCall(QL and QL.IsQuestRepeatableType, qid)) then return true end
  if isTruthyFlag(usableCall(QL and QL.IsQuestFlaggedCompleted, qid))
      or isTruthyFlag(usableCall(_G.IsQuestFlaggedCompleted, qid)) then
    return true
  end
  return false
end

function Voice.IsQuestExcluded(qid)
  qid = tonumber(qid)
  if not qid or qid <= 0 then return false end
  local ex = S().excludedQuests
  return type(ex) == "table" and (ex[qid] == true or ex[tostring(qid)] == true)
end

function Voice.ExcludedQuests()
  local ex = S().excludedQuests
  local out, seen = {}, {}
  if type(ex) == "table" then
    for k, v in pairs(ex) do
      local qid = v == true and tonumber(k) or nil
      if qid and not seen[qid] then
        seen[qid] = true
        out[#out + 1] = { qid = qid, title = questTitleOf(qid) or ("Quest #" .. qid) }
      end
    end
  end
  table.sort(out, function(a, b) return a.qid < b.qid end)
  return out
end

local function refreshExclusionAndMuteUI()
  if ns.Hooks and ns.Hooks.UpdateQuestPlayButton then ns.Hooks.UpdateQuestPlayButton() end
  local p = ns.Options and ns.Options.panel
  if p and p.SyncQuestExclusions then p.SyncQuestExclusions() end
  if p and p.SyncMutedNpcs then p.SyncMutedNpcs() end
end

local function activeQuestMatches(qid)
  local UI = ns.UI
  local t = UI and UI.activeTarget
  if t then
    if tonumber(t.quest) == qid then return true end
    local idQ = tonumber(tostring(t.id or ""):match("^questtext:(%d+):"))
    local keyQ = tonumber(tostring(t.key or ""):match("^quest:(%d+)#"))
    local stQ = tonumber(tostring(t.story or ""):match("^quest:(%d+)$"))
    if idQ == qid or keyQ == qid or stQ == qid then return true end
  end
  if UI and tonumber(tostring(UI.playingId or ""):match("^questtext:(%d+):")) == qid then return true end
  local c = Voice.lastClip
  if c and tonumber(tostring(c.id or ""):match("^quest:(%d+)#")) == qid then return true end
  return false
end

local function stopAndPruneQueue(activeMatches, itemMatches)
  local UI = ns.UI
  local cur = UI and UI.pl and UI.pl.items and UI.pl.items[UI.pl.pos]
  local active = activeMatches()
  if UI and UI.speaking and active then
    if cur and cur.byItself and itemMatches(cur) and UI.LeaveQueue then
      UI.LeaveQueue(cur, L["muted"], true)
    elseif UI.StopAll then
      UI.StopAll(true)
    else
      Voice.Stop()
    end
  elseif Voice.handle and active then
    Voice.Stop()
  end
  if UI and UI.pl and UI.pl.items and UI.LeaveQueue then
    for i = #UI.pl.items, math.max(UI.pl.pos or 1, 1), -1 do
      local it = UI.pl.items[i]
      if it and it.byItself and (not it.started or (UI.pl.state ~= "playing" and not UI.speaking)) and itemMatches(it) then
        UI.LeaveQueue(it, L["muted"], true)
      end
    end
  end
end

local function stopExcludedQuest(qid)
  stopAndPruneQueue(
    function() return activeQuestMatches(qid) end,
    function(it) return tonumber(it.quest) == qid end
  )
end

function Voice.SetQuestExcluded(qid, excluded)
  qid = tonumber(qid)
  if not qid or qid <= 0 then return false end
  excluded = excluded and true or false
  if type(LoreForeverDB) == "table" then
    LoreForeverDB.settings = type(LoreForeverDB.settings) == "table" and LoreForeverDB.settings or {}
    LoreForeverDB.settings.excludedQuests = type(LoreForeverDB.settings.excludedQuests) == "table"
      and LoreForeverDB.settings.excludedQuests or {}
    LoreForeverDB.settings.excludedQuestsSeeded = LoreForeverDB.settings.excludedQuestsSeeded or 1
    if excluded then
      LoreForeverDB.settings.excludedQuests[qid] = true
    else
      LoreForeverDB.settings.excludedQuests[qid] = nil
      LoreForeverDB.settings.excludedQuests[tostring(qid)] = nil
    end
  end
  if excluded then stopExcludedQuest(qid) end
  refreshExclusionAndMuteUI()
  return excluded
end

function Voice.ClearExcludedQuests()
  local n = 0
  if type(LoreForeverDB) == "table" and type(LoreForeverDB.settings) == "table" then
    LoreForeverDB.settings.excludedQuestsSeeded = LoreForeverDB.settings.excludedQuestsSeeded or 1
    if type(LoreForeverDB.settings.excludedQuests) == "table" then
      for k, v in pairs(LoreForeverDB.settings.excludedQuests) do
        if v == true then n = n + 1 end
        LoreForeverDB.settings.excludedQuests[k] = nil
      end
    else
      LoreForeverDB.settings.excludedQuests = {}
    end
  end
  refreshExclusionAndMuteUI()
  return n
end

function Voice.ResetExcludedQuests()
  if type(LoreForeverDB) == "table" then
    LoreForeverDB.settings = type(LoreForeverDB.settings) == "table" and LoreForeverDB.settings or {}
    local fresh = {}
    for qid in pairs(DEFAULT_EXCLUDED_QUESTS) do fresh[qid] = true end
    LoreForeverDB.settings.excludedQuests = fresh
    LoreForeverDB.settings.excludedQuestsSeeded = 1
  end
  for qid in pairs(DEFAULT_EXCLUDED_QUESTS) do stopExcludedQuest(qid) end
  refreshExclusionAndMuteUI()
end

function Voice.NarratorOnly()
  return S().voiceMatchGender == false
end

function Voice.HasNarratorQuestPack()
  if not Voice.ready then Voice.Refresh() end
  if next(Voice.questRanked or {}) ~= nil then return true end
  for _, rec in ipairs(ns.Packs.List("voice") or {}) do
    if not isQuestGiver(rec.name) and not Voice.Unusable(rec.name) and isQuestExtension(rec.name) then
      return true
    end
  end
  return false
end

function Voice.SetNarratorOnly(on)
  on = on and true or false
  if type(LoreForeverDB) == "table" then
    LoreForeverDB.settings = type(LoreForeverDB.settings) == "table" and LoreForeverDB.settings or {}
    LoreForeverDB.settings.voiceMatchGender = not on
  end
  Voice.Refresh(true)
  if ns.UI and ns.UI.OnVoiceChanged then ns.UI.OnVoiceChanged(true) end
  if ns.UI and ns.UI.UpdateListen then ns.UI.UpdateListen() end
  if ns.Hooks and ns.Hooks.UpdateQuestPlayButton then ns.Hooks.UpdateQuestPlayButton() end
  local p = ns.Options and ns.Options.panel
  if p then
    if p.voice and p.voice.gender then p.voice.gender:SetChecked(not on) end
    if p.SyncNarratorOnly then p.SyncNarratorOnly() end
  end
  return on
end

local function npcNameKey(name)
  if type(name) ~= "string" or not name:find("%S") then return nil end
  local low = (ns.Engine and ns.Engine.lower and ns.Engine.lower(name)) or name:lower()
  return "name:" .. low
end

local npcIdByEntrySource, npcIdByEntryMap
local function entryNpcId(key)
  local e = key and ns.DB and ns.DB.entries and ns.DB.entries[key]
  if e and e.m and tonumber(e.m.id) then return tonumber(e.m.id) end
  local idx = ns.DB and ns.DB.index and ns.DB.index.npcId
  if type(idx) ~= "table" then return nil end
  if npcIdByEntrySource ~= idx then
    npcIdByEntrySource = idx
    npcIdByEntryMap = {}
    for id, k in pairs(idx) do
      local nid = tonumber(id)
      if nid and type(k) == "string" and not npcIdByEntryMap[k] then npcIdByEntryMap[k] = nid end
    end
  end
  return npcIdByEntryMap[key]
end

local function usableNpcName(v)
  if type(v) ~= "string" or not v:find("%S") then return nil end
  if _G.UNKNOWNOBJECT and v == _G.UNKNOWNOBJECT then return nil end
  return v
end

function Voice.LiveNpc()
  local isPlayer = usableCall(_G.UnitIsPlayer, "npc")
  if isPlayer == true then return nil, nil end
  local guid = usableCall(_G.UnitGUID, "npc")
  local kind, id
  if guid and ns.Giver and ns.Giver.ParseGUID then kind, id = ns.Giver.ParseGUID(guid) end
  local npcId = (kind == "npc" and tonumber(id)) or nil
  local npcName = usableNpcName(usableCall(_G.UnitName, "npc"))
  return npcId, npcName
end

function Voice.QuestNpc(qid, kind)
  qid = tonumber(qid)
  local npcId, npcName
  local openQid = usableCall(_G.GetQuestID)
  local frameUp = _G.QuestFrame and _G.QuestFrame.IsShown and _G.QuestFrame:IsShown()
  if (not qid and frameUp) or (qid and type(openQid) == "number" and openQid > 0 and openQid == qid) then
    npcId, npcName = Voice.LiveNpc()
  end
  local kept = qid and ns.Log and ns.Log.KeptQuest and ns.Log.KeptQuest(qid)
  if kept and not (npcId and npcName) then
    local primary = kind == "detail" and kept.starter or kept.ender
    local secondary = kind == "detail" and kept.ender or kept.starter
    for _, who in ipairs({ primary, secondary }) do
      if type(who) == "table" and who.kind == "npc" then
        if not npcId and tonumber(who.id) then npcId = tonumber(who.id) end
        if not npcName then npcName = usableNpcName(who.name) end
      end
    end
  end
  if qid and not (npcId and npcName) then
    local key = ns.DB and ns.DB.index and ns.DB.index.quest and ns.DB.index.quest[qid]
    local e = key and ns.DB and ns.DB.entries and ns.DB.entries[key]
    if e and type(e.m) == "table" then
      if not npcId then npcId = tonumber(e.m.npcId) or tonumber(e.m.giverId) end
      if not npcName then npcName = usableNpcName(e.m.npcName) or usableNpcName(e.m.giver) end
    end
  end
  return npcId, npcName
end

function Voice.EntryNpc(key)
  if type(key) ~= "string" or key:sub(1, 4) ~= "npc:" then return nil, nil end
  local e = ns.DB and ns.DB.entries and ns.DB.entries[key]
  return entryNpcId(key), usableNpcName(e and e.n)
end

function Voice.GossipNpc()
  return Voice.LiveNpc()
end

local function inferClipNpc(key)
  if type(key) ~= "string" then return nil, nil end
  local qid, kind = Voice.ParseQuestClip(key)
  if qid then return Voice.QuestNpc(tonumber(qid), kind) end
  local qonly = key:match("^quest:(%d+)$")
  if qonly then return Voice.QuestNpc(tonumber(qonly), "detail") end
  if key:sub(1, 4) == "npc:" then return Voice.EntryNpc(key) end
  if key:sub(1, 7) == "gossip:" then
    local id, name = Voice.GossipNpc()
    if id or name then return id, name end
    return nil, key:match("^gossip:([^#]+)#")
  end
  local e = ns.DB and ns.DB.entries and ns.DB.entries[key]
  if e and e.t == "quest" and e.m and tonumber(e.m.id) then
    return Voice.QuestNpc(tonumber(e.m.id), "detail")
  end
  return nil, nil
end

function Voice.IsNpcMuted(npcId, npcName)
  local muted = S().mutedNpcs
  if type(muted) ~= "table" then return false end
  local id = tonumber(npcId)
  if id and ((muted[id] ~= nil and muted[id] ~= false)
      or (muted[tostring(id)] ~= nil and muted[tostring(id)] ~= false)) then
    return true
  end
  local nk = npcNameKey(npcName)
  return nk ~= nil and muted[nk] ~= nil and muted[nk] ~= false
end

function Voice.MutedNpcs()
  local muted = S().mutedNpcs
  local out = {}
  if type(muted) == "table" then
    for k, v in pairs(muted) do
      if v ~= nil and v ~= false then
        local id = tonumber(k)
        local name = type(v) == "string" and v ~= "" and v or (id and ("NPC #" .. id) or tostring(k))
        out[#out + 1] = { key = k, npcId = id, name = name }
      end
    end
  end
  table.sort(out, function(a, b)
    local an, bn = a.name:lower(), b.name:lower()
    if an ~= bn then return an < bn end
    return tostring(a.key) < tostring(b.key)
  end)
  return out
end

local function stopMutedNpcPlayback()
  stopAndPruneQueue(
    function()
      local UI = ns.UI
      local t = UI and UI.activeTarget
      local pNpc = UI and UI.playingNpc
      local c = Voice.lastClip
      return (t and Voice.IsNpcMuted(t.npcId, t.npcName))
        or (pNpc and Voice.IsNpcMuted(pNpc.npcId, pNpc.npcName))
        or (c and Voice.IsNpcMuted(c.npcId, c.npcName))
    end,
    function(it)
      local tid, tname
      if it.target then tid, tname = it.target.npcId, it.target.npcName end
      if not (tid or tname) and it.quest then tid, tname = Voice.QuestNpc(it.quest, "detail") end
      if not (tid or tname) and it.key then tid, tname = inferClipNpc(it.key) end
      return Voice.IsNpcMuted(tid, tname)
    end
  )
end

function Voice.SetNpcMuted(npcId, npcName, muted)
  local id = tonumber(npcId)
  local name = usableNpcName(npcName)
  local nk = npcNameKey(name)
  if not (id or nk) then return false end
  muted = muted and true or false
  if type(LoreForeverDB) == "table" then
    LoreForeverDB.settings = type(LoreForeverDB.settings) == "table" and LoreForeverDB.settings or {}
    LoreForeverDB.settings.mutedNpcs = type(LoreForeverDB.settings.mutedNpcs) == "table"
      and LoreForeverDB.settings.mutedNpcs or {}
    local tbl = LoreForeverDB.settings.mutedNpcs
    if muted then
      if id then
        tbl[id] = name or ("NPC #" .. id)
      else
        tbl[nk] = name
      end
    else
      if id then tbl[id], tbl[tostring(id)] = nil, nil end
      if nk then tbl[nk] = nil end
    end
  end
  if muted then stopMutedNpcPlayback() end
  refreshExclusionAndMuteUI()
  return muted
end

function Voice.ClearMutedNpcs()
  local n = 0
  if type(LoreForeverDB) == "table" and type(LoreForeverDB.settings) == "table" then
    if type(LoreForeverDB.settings.mutedNpcs) == "table" then
      for k, v in pairs(LoreForeverDB.settings.mutedNpcs) do
        if v ~= nil and v ~= false then n = n + 1 end
        LoreForeverDB.settings.mutedNpcs[k] = nil
      end
    else
      LoreForeverDB.settings.mutedNpcs = {}
    end
  end
  refreshExclusionAndMuteUI()
  return n
end

function Voice.UnmuteNpcByQuery(query)
  query = type(query) == "string" and query:match("^%s*(.-)%s*$") or ""
  if query == "" or type(LoreForeverDB) ~= "table" or type(LoreForeverDB.settings) ~= "table" then return nil end
  local tbl = LoreForeverDB.settings.mutedNpcs
  if type(tbl) ~= "table" then return nil end
  local qid = tonumber(query)
  local qlow = (ns.Engine and ns.Engine.lower and ns.Engine.lower(query)) or query:lower()
  for k, v in pairs(tbl) do
    local name = type(v) == "string" and v or tostring(k)
    local nlow = (ns.Engine and ns.Engine.lower and ns.Engine.lower(name)) or name:lower()
    if (qid and tonumber(k) == qid) or nlow == qlow then
      tbl[k] = nil
      refreshExclusionAndMuteUI()
      return name
    end
  end
  return nil
end

function Voice.Play(key, options)
  if Voice.IsMuted() then return false end
  if not Voice.CanPlay(key) then return false end
  local npcId, npcName = options and options.npcId, options and options.npcName
  if not (npcId or npcName) then npcId, npcName = inferClipNpc(key) end
  if not (options and options.manual) and Voice.IsNpcMuted(npcId, npcName) then return false end
  local paths = Voice.HasAudio(key) and (Voice.active[key] or Voice.questPaths[key] or Voice.gossipPaths[key])
  if not paths or not _G.PlaySoundFile then return false end
  Voice.Stop()
  Voice.StopGreeting()
  local continuing = options and type(options.pack) == "string" and finite(options.offset)
  -- A fresh start at section 1 (UI) that can't start there says nothing: UI plays it from its start instead.
  local quiet = options and options.section
  for _, path in ipairs(paths) do
    local pack = Voice.PackOf(path)
    if not continuing or pack == options.pack then
      local data = pack and ns.Packs.data[pack]
      local whole = not continuing and Voice.Transport(key, pack, true)
      local row = not whole and Voice.Transport(key, pack)
      local pieces = whole and whole.chain
      if pieces then whole, row = nil, whole end   -- a complete story in pieces: play them in turn
      local resume = row and options and options.pack == pack and options.hash == row.hash
        and options.fullHash == row.fullHash
      if continuing and not resume then
        if not quiet then warnCantPlay(path) end
        return false
      end
      local wanted = resume and options or { rate = Voice.PlaybackRate() }
      local started = row and beginTransport(row, wanted)
      local handle
      if row and not started then
        Voice.brokenTransport[pack .. ":" .. key] = true
        if resume and (tonumber(options.offset) or 0) > 0 then
          -- A continuation must never quietly jump to the beginning of a whole-file recording.
          if not quiet then warnCantPlay(path) end
          return false
        end
      end
      -- A story whose pieces won't play falls back to its overview only while that's current (the main download
      -- may leave it out).
      if not started and not (pieces and not Voice.ClipCurrent(key, pack, ((ns.DB and ns.DB.clipHash) or {})[key])) then
        local playbackPath = whole and whole.rates[1][1].path or path
        local ok, willPlay, h = pcall(PlaySoundFile, playbackPath, channel())
        started, handle = ok and willPlay, h
        if whole and not started then
          whole = nil
          if Voice.ClipCurrent(key, pack, ((ns.DB and ns.DB.clipHash) or {})[key]) then
            ok, willPlay, h = pcall(PlaySoundFile, path, channel())
            started, handle = ok and willPlay, h
          end
        end
      end
      if started then
        if not Voice.transport then Voice.handle = handle end
        if Voice.active[key] then Voice.MarkHeard(key) end
        local transport = Voice.transport
        Voice.lastClip = { id = key, pack = pack,
          path = whole and whole.rates[1][1].path or (transport and transport.parts[transport.index].path or path),
          hash = whole and whole.fullHash or (transport and (transport.row.fullHash or transport.row.hash) or (data and data.clips and data.clips[key])),
          text = whole and whole.text or (transport and transport.row.text or nil),
          duration = whole and whole.duration or nil,
          -- (a plain recording: its length from the pack that played it, P.len in tenths of a second, for Subtitles)
          length = not (whole or transport) and Voice.PackLength(data, key) or nil,
          npcId = npcId, npcName = npcName,
          started = now() }   -- (how long it has played, for Willo: Strip.Narration)
        -- A community recording plays with its own words: its text and title are what the read-along shows.
        local scoped, scopedText, scopedTitle = Voice.ScopedClip(key, pack)
        if scoped then
          Voice.lastClip.text, Voice.lastClip.scope, Voice.lastClip.title = scopedText, scoped.scope, scopedTitle
        end
        if ns.lang and ns.lang.edition then
          local base, original = key:match("^(.-)#faq(%d+)$")
          local e = ns.DB.entries[base or key]
          local i = base and ns.Lang.FaqIndex(base, original)
          Voice.lastClip.text = i and e.faq[i].a or e.s
        end
        return true
      end
      dbg("can't play", path)
    end
  end
  if not (ns.lang and ns.lang.edition or quiet) then warnCantPlay(paths[1]) end
  return false
end


-- Whether the recording that started plays on: true or false when the client can tell (C_Sound.IsPlaying), nil when
-- it can't (UI's watchPlayback then goes by the length of its text).
function Voice.IsPlaying()
  if Voice.failed then return false end
  if Voice.transport then return true end
  if Voice.ended then return false end
  return soundPlaying()
end

-- Play `key`'s recorded narration (Voice.Play): there's no other way to hear it, so what no voice recorded stays as
-- text. When nothing can play because every installed voice is in another language (Voice.LanguageGap), the first try
-- of the session says so in chat: the login line is easy to miss, and nothing else would show why nothing plays
-- (LOR-136). Returns true if it started.
function Voice.Narrate(key, options)
  if Voice.Play(key, options) then return true end
  if ns.lang and ns.lang.edition then return false end
  if not Voice.toldLanguageOnPlay then
    local gap = Voice.LanguageGap()
    if gap then
      Voice.toldLanguageOnPlay = true
      say(gap)
    end
  end
  return false
end

-- Narration: only when I press Play (Options, /lore ondemand; LOR-138): nothing
-- plays by itself (arrivals, flights, quest givers, books), while play buttons, the Narrate key and the playlist work
-- as ever. Off by default; the separate toggles keep their own settings underneath it.
function Voice.OnDemand() return S().onDemand == true end

-- Direct quest pages are independent of Lore Forever's stories and answers, and require an explicit opt-in: what
-- plays by itself at a quest giver (Mike, 10/25: our quest-giver voices aren't as good as Spoken's yet). Listen beside
-- the quest window plays a page with it off too (Voice.PlayQuestPage).
function Voice.QuestDialogue() return S().questDialogue == true end
function Voice.QuestObjectives() return S().questObjectives ~= false end

-- The game's own cutscenes and voiced dialog: a cinematic, a movie, or a talking head (on clients that have one).
-- Nothing starts by itself over them, and what started by itself stops when one begins (Voice.OnGameTalk).
local GAME_TALK_FRAMES = { "CinematicFrame", "MovieFrame", "TalkingHeadFrame" }
function Voice.GameTalking()
  for _, name in ipairs(GAME_TALK_FRAMES) do
    local f = _G[name]
    if type(f) == "table" and f.IsShown and f:IsShown() then return true end
  end
  return false
end

-- What started by itself and still plays ({id, token}): a quest giver's or a book's page, an arrival, a recap, or a
-- flight's zone story (a playlist item marked flight = true).
local function markAuto()
  local UI = ns.UI
  if UI and UI.speaking then Voice.autoStarted = { id = UI.playingId, token = UI.playToken } end
end

local function autoPlayingNow()
  local UI, a = ns.UI, Voice.autoStarted
  if not (UI and UI.speaking) then return false end
  if a and UI.playingId == a.id and UI.playToken == a.token then return true end
  if UI.activeTarget and UI.activeTarget.started == "auto" then return true end
  local cur = UI.pl and UI.pl.state == "playing" and UI.pl.items[UI.pl.pos]
  return cur and (cur.flight or cur.byItself)
    and (UI.playingId == cur.id or (cur.target ~= nil and UI.playingKey == cur.target.key)) or false
end
Voice.AutoPlayingNow = autoPlayingNow   -- (Strip.Narration tells Willo)

-- Seconds after Willo's talk key comes up that nothing starts by itself (Voice.OnWilloAsked): Willo's answer comes in
-- a few seconds and her spoken lines can run past half a minute (the 30 s this was ran out during long ones, LOR-532).
-- Held down, up to WILLO_KEY_MAX (a release the game never saw: let go in another window). While it lasts, arrival
-- stories, quest givers' and book pages and flights' zone stories wait.
local WILLO_HOLD, WILLO_KEY_MAX = 45, 60
local willoUntil = 0
local function willoAnswering() return now() < willoUntil end
Voice.WilloAnswering = willoAnswering   -- (her big moments wait for it too, Moments.lua)

-- Flight narration: when a taxi flight starts, and each time it crosses into a new zone, play that zone's recorded
-- story (a zone no voice recorded passes in silence). Voice.flying notes a flight with flight narration off too:
-- landing is arriving (Voice.OnLanded).
local narrated = {}
function Voice.OnTaxiCheck()
  local onTaxi = UnitOnTaxi and UnitOnTaxi("player")
  if onTaxi then Voice.flying = true end
  if not S().narrateFlights or Voice.OnDemand() or Voice.IsMuted() then return end
  if not onTaxi then
    narrated = {}
    return
  end
  if Voice.GameTalking() then return end   -- the next zone line (or PLAYER_CONTROL_LOST) tries again
  if willoAnswering() then return end      -- the next zone line, or Willo being done (willoDone), tries again
  local zone = GetRealZoneText and GetRealZoneText()
  local zk = zone and ns.engine and ns.engine:ZoneKey(zone)
  local key = zk and "zone:" .. zk
  local e = key and ns.DB.entries[key]
  if not e or narrated[zk] or Voice.autoSession[key] or (S().skipHeard ~= false and Voice.Heard(key)) then return end
  if ns.UI and ns.UI.speaking and ns.UI.playingId == key then narrated[zk] = true return end
  narrated[zk] = true
  local UI = ns.UI
  if UI and UI.PlaylistAddFlight and UI.CanQueue(key) then
    -- Recorded zone stories go through the playlist, so crossing zones quickly queues them one after another
    -- instead of cutting off the one playing.
    local i = UI.PlaylistAddFlight(key) and UI.PlaylistIndex(key)
    if i then
      UI.pl.items[i].flight = true
      if UI.speaking and UI.playingId == key then Voice.autoSession[key] = true end
    end
  end
end

-- Playing on arrival (Options > Play stories as you find them): reaching a zone or a place with a recorded narration
-- plays it, once per character (or once a session with "Skip what you've heard" off). Arrivals settle for a moment
-- first, so a loading screen or hopping back and forth across a zone line plays only where you end up.
--
-- What plays by itself, and when (Mike on stream, 2026-10-04: "the behavior needs to be better specified").
--   What can cut off what
--   - Whatever you play yourself (a play button, Listen, your playlist's Play or Next) replaces what plays, and a
--     playing playlist carries on after it (UI.ListenTo). Adding to the playlist queues behind it, and so does the
--     Narrate key: it never cuts in, it goes next (UI.PlayNext).
--   - A quest giver's page cuts off an arrival story or the last quest's page (Voice.OnQuestFrame). The game's own
--     cutscenes, movies and talking heads stop whatever started by itself (Voice.OnGameTalk), and so does a fight in a
--     group dungeon or raid (Voice.OnCombatStart, LOR-659).
--   - An arrival story cuts off nothing. Neither does a book page or a flight's zone story (it joins the playlist).
--   What waits
--   - An arrival story joins the queue at the end (LOR-1388) and waits its turn there: behind what plays and what's
--     waiting, in combat (in a group dungeon or raid, while anyone in the group fights, and until all have been calm
--     INSTANCE_SETTLE seconds), while a quest giver's or gossip window is open, and during the game's cutscenes.
--     Arriving somewhere else replaces one that never began, while a zone's story keeps its place as you cross the zone.
--   - Its turn comes when that ends by itself: what played finishes, the fight ends, the window closes, the cutscene
--     ends. Stopping narration yourself never starts it, and what you stopped stays stopped.
--   - A quest giver pauses it and it carries on after from the piece it stopped in (UI.Admit, up to three times); a
--     cutscene or Willo holds it the same way (UI.Hold). One in a single recording starts over; one 90% heard is
--     done (the PM's pick B, LOR-673: Mike's streams kept losing stories to quest givers). A dungeon pull ends one
--     that came by itself instead: it goes to Earlier, never told again from the top (Mike's stream, 11/10).
--   What leaves (LOR-1388: it waits in the one queue, where the player sees it, and leaves for Earlier saying why)
--   - When its turn comes, it leaves if you've left its place (its zone, for a zone's story: "you left Westfall"),
--     took a flight, or it waited ten minutes (Voice.LineCheck); a newer place's replaces one that never began.
--   - One that never started can start later: it plays when you come back.
--   Once
--   - One that started never starts by itself again, whether it played to the end or was cut off (LOR-285: a player
--     heard stories start over each time they came back). It's kept as heard from the moment it starts (Voice.Play),
--     per character, and Voice.autoSession keeps it off for the session with "Skip what you've heard" off. The one
--     more go above is the only second start. Listen, the Narrate key, Shift-click and the playlist play it any time.
local AUTO_SETTLE = 3
local TURN_GAP = 1.5   -- from the end of what played to a waiting arrival story (the playlist's gap between two)
Voice._TURN_GAP = TURN_GAP
Voice.autoSession = {}   -- arrival stories that started by themselves (or ran out of time) this session

local function inCombat()
  return (InCombatLockdown and InCombatLockdown()) or (UnitAffectingCombat and UnitAffectingCombat("player")) or false
end

-- In a group dungeon or raid a fight is anyone's in the group, and stories wait for a longer calm (LOR-659: on stream
-- in Scarlet Monastery, the Vestibule's and the Chamber of Atonement's stories started mid-pull, and Mike turned
-- arrival stories off to get through it). A pull that starts while one plays stops it (Voice.OnCombatStart).
local INSTANCE_SETTLE = 8   -- seconds of calm after a dungeon fight before a story starts: pulls follow each other
local function inGroupInstance()
  if type(IsInInstance) ~= "function" then return false end
  local ok, inside, kind = pcall(IsInInstance)
  return (ok and inside and (kind == "party" or kind == "raid")) and true or false
end

local function groupInCombat()
  if not (UnitAffectingCombat and GetNumGroupMembers) then return false end
  local okRaid, raid = false, nil
  if type(IsInRaid) == "function" then okRaid, raid = pcall(IsInRaid) end
  local unit = (okRaid and raid) and "raid" or "party"
  local okN, n = pcall(GetNumGroupMembers)
  n = okN and type(n) == "number" and n or 0
  for i = 1, unit == "raid" and n or n - 1 do   -- (party1 to partyN-1: you're the other one)
    local ok, v = pcall(UnitAffectingCombat, unit .. i)
    if ok and ns.Context.Usable(v) and v then return true end   -- (a secret answer doesn't count)
  end
  return false
end

local function fighting()
  return inCombat() or (inGroupInstance() and groupInCombat())
end
local function keepInCombat()
  return S().playInCombat == true
end
Voice.InGroupInstance = inGroupInstance
Voice.KeepInCombat = keepInCombat
Voice.Fighting = fighting
local function settle() return inGroupInstance() and INSTANCE_SETTLE or AUTO_SETTLE end

-- Talking to someone: a quest giver's or a gossip window is open. Arriving in a town usually means walking straight
-- up to its quest givers, and the town's story shouldn't talk over them.
local function talking()
  for _, name in ipairs({ "QuestFrame", "GossipFrame" }) do
    local f = _G[name]
    if f and f.IsShown and f:IsShown() then return true end
  end
  return false
end
Voice._talking = talking

-- A dungeon and the place outside it with its name (Shadowfang Keep in Silverpine and the keep itself, Wailing Caverns
-- in the Barrens and the caverns) tell one story by themselves: on stream the keep's backstory played at its door and
-- again a few steps on inside, nearly word for word (Mike, 11/10). Whichever started first by itself is the one; Listen
-- plays either any time. Built once from the data: a dungeon and every place with its name (Ragefire Chasm has two doors
-- in Orgrimmar's data), by the English name the data keeps (e.en): a language pack translates e.n, and the pairs would
-- change with the game's language.
local twins
local function twinsOf(id)
  if not twins then
    twins = {}
    local entries = ns.DB and ns.DB.entries or {}
    local function norm(e)
      local n = e.en or e.n
      return type(n) == "string" and (ns.Engine.lower(n):gsub("^the ", ""):gsub("['’]", "")) or nil
    end
    local groups = {}
    for k, e in pairs(entries) do
      if e.t == "dungeon" or e.t == "raid" then
        local n = norm(e)
        if n then groups[n] = { k } end
      end
    end
    for k, e in pairs(entries) do
      local g = e.t == "subzone" and norm(e) and groups[norm(e)]
      if g then g[#g + 1] = k end
    end
    for _, g in pairs(groups) do
      if #g > 1 then for _, k in ipairs(g) do twins[k] = g end end
    end
  end
  return twins[id]
end

-- Whether `id` started by itself already (this session), or was heard with "Skip what you've heard" on.
local function startedBefore(id)
  return id ~= nil and (Voice.autoSession[id] or (S().skipHeard ~= false and Voice.Heard(id))) and true or false
end

-- Whether another of `id`'s dungeon-and-door group was told already (twinsOf).
local function twinTold(id)
  for _, k in ipairs(twinsOf(id) or {}) do
    if k ~= id and startedBefore(k) then return true end
  end
  return false
end

local function fresh(id)
  if Voice.autoSession[id] or twinTold(id) then return false end
  return S().skipHeard == false or not Voice.Heard(id)
end

-- Quest and book pages play once each time their window opens: the game sending the same page again doesn't start it
-- over, or again after you stopped it. Opening the window again plays it again: a quest giver's page always (it isn't
-- kept as heard), a book's unless "Skip what you've heard" is on and this character has heard it (pageFresh). Closing
-- the window forgets its pages (closePages).
Voice.openPages = {}

local function pageFresh(id)
  if Voice.openPages[id] then return false end
  return S().skipHeard == false or not Voice.Heard(id)
end

local function closePages(prefix)
  for id in pairs(Voice.openPages) do
    if id:sub(1, #prefix) == prefix then Voice.openPages[id] = nil end
  end
end

-- Where you are: the zone's key ("duskwood"), the places you're in (a set of subzone entry keys) and the subzone's.
-- Inside some buildings Forever names the building as the zone and gives no subzone ("Darkshire Town Hall"): that's
-- one of the places you're in, and its entry says the zone. The subzone is your own zone's (Engine:SubzoneKey): the
-- client calls Undercity's canals "Canals" and Stormwind's "The Canals", and each city has its own story (LOR-518).
-- The game names these as the zone too, but they aren't buildings in the zone their entry files them under. Some lie
-- between zones: the tram runs between two cities and you may be nowhere near Ironforge (LOR-1144). Some are dungeons
-- and raids on maps of their own. Each is a place with its own story, and no zone's story plays there.
local OWN_PLACE = {
  ["subzone:deeprun-tram"] = true, ["subzone:blackrock-mountain"] = true, ["subzone:dun-algaz"] = true,
  ["subzone:thandol-span"] = true, ["subzone:thoradin-s-wall"] = true, ["subzone:lordamere-lake"] = true,
  ["subzone:southfury-river"] = true,
  ["subzone:demon-fall-canyon"] = true, ["subzone:dire-maul"] = true, ["subzone:manor-mistmantle"] = true,
  ["subzone:razorfen-downs-classic"] = true, ["subzone:scholomance-classic"] = true, ["subzone:shadow-hold"] = true,
  ["subzone:stratholme-classic"] = true, ["subzone:uldaman"] = true, ["subzone:zul-farrak"] = true,
  ["subzone:zul-gurub"] = true,
}

local function where()
  local db, places = ns.DB or {}, {}
  local function place(k)
    local e = k and db.entries and db.entries[k]
    if e and e.t == "subzone" then return k, e end
  end
  local function named(name)
    return type(name) == "string" and name ~= "" and db.index and db.index.name[ns.Engine.lower(name)] or nil
  end
  local zone = GetRealZoneText and GetRealZoneText()
  local zk = type(zone) == "string" and zone ~= "" and ns.engine and ns.engine:ZoneKey(zone) or nil
  local own
  if not zk then
    local k, e = place(named(zone))
    if k then
      places[k] = true
      if OWN_PLACE[k] then own = k else zk = e.z end
    end
  end
  local sub = GetSubZoneText and GetSubZoneText()
  local sk = place(type(sub) == "string" and sub ~= "" and ns.engine and ns.engine:SubzoneKey(sub, zone) or nil)
  if sk then places[sk] = true end
  return zk, places, sk or own
end

-- `key`'s arrival story waiting its turn in the queue, not begun yet (LOR-1388: it waits in the list, not a slot of
-- its own).
local function waitingArrival(key)
  local pl = ns.UI and ns.UI.pl
  if not pl then return nil end
  for i = math.max(pl.pos, 1), #pl.items do
    local it = pl.items[i]
    if it.how == "arrival" and not it.started and it.key == key then return it end
  end
end

-- What to play where you are: the zone's story the first time you're there, then the place's. One waiting its turn
-- keeps its place in line.
local function arrivalKey()
  local zk, _, sk = where()
  for _, key in ipairs({ zk and ("zone:" .. zk) or false, sk or false }) do
    if key and Voice.HasAudio(key) and (waitingArrival(key) or fresh(key)) then return key end
  end
end

-- Whether you're still in (or over) what an arrival story is about: its zone, for a zone's story. A zone the data
-- doesn't know (a building it has no entry for) doesn't count as leaving.
local function stillThere(key)
  local zk, places = where()
  local zone = key:match("^zone:(.+)$")
  if zone then return zk == nil or zk == zone end
  return places[key] == true
end

-- Whether you're still in the zone of place `key` (a zone's story: the zone itself).
local function stillInZone(key)
  if key:match("^zone:") then return stillThere(key) end
  local e = ns.DB and ns.DB.entries and ns.DB.entries[key]
  local zk = where()
  return e ~= nil and e.z ~= nil and zk == e.z
end

local function onTaxi() return (UnitOnTaxi and UnitOnTaxi("player")) and true or false end

-- Arrival stories are off: Options, "only when I press Play", no recorded voice, or no panel yet.
local function arrivalsOff()
  return S().autoZone == false or Voice.OnDemand() or Voice.IsMuted() or Voice.Current() == "none" or not (ns.UI and ns.UI.frame)
end

-- Whether `key`'s story is the one arriving here will play by itself (its "now playing" line says so: the arrival's
-- own hint leaves out its Listen, LOR-789).
function Voice.ArrivalComing(key)
  return not arrivalsOff() and not onTaxi() and arrivalKey() == key
end

-- The name of what an arrival story is about ("Westfall"), for "you left Westfall".
local function placeName(key)
  local e = ns.DB and ns.DB.entries and ns.DB.entries[key]
  return e and e.n or key
end

-- Whether `it`, a line that came by itself other than a quest giver's (an arrival story, a book page, a recap or a
-- passage), still makes sense at its turn (UI's turnCheck; LOR-1388). nil: it plays. Else why it leaves for Earlier,
-- and whether quietly (no note: the player did it, or it's of no interest). Or wait = true (third): a fight or a talk
-- with someone is on, and the list waits at it until that ends (UI.Kick), as an arrival story always has.
-- the backstop for a recap or passage: one waiting longer than this from when it came is out of step. Not for an arrival
-- story: it plays while you're still there, however long your list or a quest run (the Design Lead, #3635).
local LINE_WAIT = 600
-- One that joined while you'd paused the list (it.kept, UI.Admit) waits for your Play: it's yours then, so it never
-- leaves for where you've gone, a flight or the time it waited, and doesn't wait out a fight or a talk (LOR-1475: "I had
-- a bunch of narrations that I wanted to listen to"). Heard another way meanwhile, it still goes.
-- Item stories found by looting or hovering auto-play only when the player opts in (Options > Audio > autoItems).
local function itemAutoBlocked(key)
  return type(key) == "string" and key:sub(1, 5) == "item:" and S().autoItems ~= true
end

function Voice.LineCheck(it)
  if it.how == "book" then return nil end   -- (book pages keep their turn once queued; Stop/Remove/Clear take them out)
  if arrivalsOff() then return L["turned off"], true end
  if it.how == "found" and not it.started and not it.kept and itemAutoBlocked(it.key) then
    return L["turned off"], true
  end
  if not it.started then
    local tid, tname
    if it.target then tid, tname = it.target.npcId, it.target.npcName end
    if not (tid or tname) and type(it.key) == "string" then tid, tname = inferClipNpc(it.key) end
    if Voice.IsNpcMuted(tid, tname) then return L["muted"], true end
  end
  local kept = it.kept
  if not kept and it.how ~= "arrival" and now() - (it.at or now()) > LINE_WAIT then return L["waited too long"] end
  if it.how == "found" and not it.started
      and (Voice.autoSession[it.key] or (S().skipHeard ~= false and Voice.Heard(it.key))) then
    return L["already heard"], true   -- (heard another way while it waited)
  end
  if it.how == "arrival" then
    if onTaxi() and not kept then return L["you took a flight"], true end   -- (the flight's own stories say where you are)
    if not it.started and (startedBefore(it.key) or twinTold(it.key)) then
      return L["already heard"], true   -- (or its dungeon's or a door's story, told already: twinsOf)
    end
    if kept then return nil end   -- (where you are by its turn doesn't matter)
    -- It plays while you're still in its zone, begun or not: the few steps to the quest giver who paused it aren't
    -- leaving (Mike, 11/11: a place's story and the quest giver both went silent when he closed the quest), and a place
    -- you passed in a run of hand-ins keeps its turn (Mike, 11/12: "Yes, every note"; cleanup 11/15, item 6).
    if not stillThere(it.key) and not stillInZone(it.key) then
      -- (quietly: a place you walked on from isn't something to explain; Earlier keeps it with Play. Design Lead, #3882)
      return string.format(L["you left %s"], placeName(it.key)), true
    end
  end
  if kept then return nil end   -- (in its turn after your Play, it plays as what you added does: a fight doesn't hold it)
  if not keepInCombat() and fighting() then
    -- (in a dungeon the group's fight can end without one of yours: look again once it's had time to, one look at a
    -- time however often the queue asks: the Architect, #3635)
    if not inCombat() and not Voice.fightLook then
      Voice.fightLook = true
      C_Timer.After(settle(), function()
        Voice.fightLook = nil
        if ns.UI then ns.UI.Kick() end
      end)
    end
    return nil, nil, true
  end
  if talking() or Voice.SpokenSpeaking() or Voice.InSpokenGrace() then return nil, nil, true end
end

-- Re-check whether an auto-started solo target held during a hold is still eligible to resume.
function Voice.AutoTargetAllowed(target)
  if not target or arrivalsOff() then return false end
  if target.how == "found" and itemAutoBlocked(target.key) then return false end
  if target.how == "arrival" or (type(target.key) == "string" and (target.key:match("^zone:") or target.key:match("^subzone:"))) then
    if onTaxi() then return false end
    if not stillThere(target.key) and not stillInZone(target.key) then return false end
  end
  return true
end

-- A line that came by itself began (UI's playCurrent). first: not a story carrying on after a pause or a hold.
function Voice.OnLineStarted(it, first)
  markAuto()
  local UI = ns.UI
  if it.how == "book" then
    Voice.MarkHeard(it.id)
  elseif it.how == "found" then
    Voice.autoSession[it.key] = true   -- (as an arrival: never again by itself this session)
  elseif it.how == "arrival" then
    Voice.autoSession[it.key] = true   -- it started by itself: never again this session (LOR-285)
    if not first or UI.frame:IsShown() then return end
    local read = ns.Hooks.Link(L["Read along"], "entry", it.key)
    local line = string.format(L["now playing: %s. %s"], it.label, read)
      .. " " .. ns.Hooks.Link(L["Stop"], "listen", it.key)
    local past = string.format(L["played: %s. %s"], it.label, read)
    if not S().autoZoneTold then
      S().autoZoneTold = true
      local hint = " " .. L["(Turn this off under Options > Play stories as you find them.)"]
      line, past = line .. hint, past .. hint
    end
    -- It's on while it's the list's line, or a quest giver paused it and it carries on after (UI.Admit).
    local prefix = "|cffffd100Lore Forever:|r "
    Voice.SayNowPlaying(prefix .. line, prefix .. past, function()
      local pl = UI.pl
      return pl.items[pl.pos] == it or (it.resume == true and UI.PlaylistIndex(it.id) ~= nil)
    end)
  end
end

-- You've settled somewhere: what's narrated here joins the queue as an arrival story (unless it's already in it), and
-- plays in its turn while you're still in its zone (Voice.LineCheck). Every place joins: an older place's story that
-- hasn't begun keeps its turn (Mike, 11/12: "Yes, every note", places included; cleanup 11/15, item 6: in a run of
-- hand-ins three place notes came up and only the last place's story played). On a flight nothing does: flight
-- narration has the zones you fly over, and where you land is an arrival of its own (Voice.OnLanded).
local function arrive()
  local UI, key = ns.UI, arrivalKey()
  if not key then return end
  if UI.PlaylistIndex(key) then return UI.Kick() end   -- it waits on (what kept it may be over now)
  local target = UI.EntryTarget(key)
  if not target then return end
  if not UI.Admit({ id = key, key = key, label = target.label, how = "arrival" }) or not key:match("^zone:") then return end
  -- The place you reached it at, new and recorded too, follows the zone's story while you're still there (its note
  -- shows with the zone's: the plan's E24, Stormwind Stockade at 00:21:11). It used to wait for your next zone change.
  local _, _, sk = where()
  local place = sk and fresh(sk) and Voice.HasAudio(sk) and not UI.PlaylistIndex(sk) and UI.EntryTarget(sk)
  if place then UI.Admit({ id = sk, key = sk, label = place.label, how = "arrival" }) end
end

-- The places you went through since the last settle, in order. Each zone or subzone change starts the settle over and
-- only where you are when it ends joined, so a place crossed in under AUTO_SETTLE showed its new-page note and its
-- story never came (Mike's stream 11/18, 21:05: through Shrine of the Fallen Warrior in about 2 s on a speed buff,
-- "Auto play appears to be broken"). Every place joins (Mike, 11/12: "Yes, every note"): one you crossed joins after
-- where you are, while you're still in its zone (Voice.LineCheck keeps it then, as for a place passed in a run of
-- hand-ins).
local passed = {}

local function admitPassed()
  local UI, list = ns.UI, passed
  passed = {}
  for _, key in ipairs(list) do
    local target = Voice.HasAudio(key) and fresh(key) and not UI.PlaylistIndex(key) and stillInZone(key)
      and UI.EntryTarget(key)
    if target then UI.Admit({ id = key, key = key, label = target.label, how = "arrival" }) end
  end
end

local function autoPlay()
  if arrivalsOff() or onTaxi() then passed = {} return end
  Voice.flying = nil   -- (landed, if PLAYER_CONTROL_GAINED didn't come)
  arrive()
  admitPassed()
  Voice.FlushFound()   -- (what was found on the flight, after the landing's own story; also the backstop off the taxi)
end

-- Called on every zone or subzone change, and at login.
function Voice.OnArrive()
  if S().autoZone == false or Voice.OnDemand() or Voice.IsMuted() then Voice.foundOnFlight, passed = {}, {} return end
  local _, _, sk = where()
  if sk then
    local known = false
    for _, k in ipairs(passed) do known = known or k == sk end
    if not known then passed[#passed + 1] = sk end
  end
  local token = {}
  Voice.autoToken, Voice.arrivalDue = token, token
  C_Timer.After(settle(), function()
    if Voice.arrivalDue == token then Voice.arrivalDue = nil end
    if Voice.autoToken == token then autoPlay() end
  end)
end

-- Whether an arrival story is about to start: you've just arrived somewhere it plays by itself, and it waits out its
-- settle (AUTO_SETTLE). Willo hears it as busy, as for a narration playing (Strip's busy flag, BetweenNarrations), so her
-- reminders and chime-ins don't start in those seconds and get cut off by it (LOR-811: in Mike's QA her line about Dun
-- Morogh and its arrival story began together).
-- A new zone's arrival begins `delay` seconds after the zone changes (Core's arrive, then OnArrive's settle): it counts
-- as due from the change. OnArrive takes it over; if it never comes (no zone yet), it lapses a moment after.
function Voice.ArrivalSoon(delay)
  if S().autoZone == false or Voice.OnDemand() or Voice.IsMuted() then return end
  local token = {}
  Voice.arrivalDue = token
  C_Timer.After((delay or 0) + 1, function() if Voice.arrivalDue == token then Voice.arrivalDue = nil end end)
end

function Voice.ArrivalPending()
  if not Voice.arrivalDue or arrivalsOff() or onTaxi() or (not keepInCombat() and fighting()) then return false end
  return arrivalKey() ~= nil
end

-- A line that starts by itself (a recap, a passage) joins the queue (LOR-1388: they used to fall to a chat link when
-- anything was in the way). Returns true if it joined.
local function admitLine(target, how)
  if arrivalsOff() or not Voice.HasAudio(target.key) or not Voice.CanPlay(target.key) then return false end
  return ns.UI.Admit({ id = target.key, key = target.story or target.id, label = target.label, how = how,
    target = target }) and true or false
end

-- Story as you play: a passage a quest just opened, about where you are, plays once by itself (Storyline.OnBeats), as
-- the story it belongs to: it joins the queue and plays in its turn, not in a fight or a talk. Returns true if it joined.
function Voice.PlayPassage(key, idx)
  local pid = key .. "#section" .. idx
  local e = ns.DB.entries[key]
  local sec = e and e.sec and e.sec[idx]
  if not sec then return false end
  return admitLine({ id = key, key = pid, label = e.n, text = sec.b, story = key }, "passage")
end

-- A passage after the recap `after` (its key): the queue plays it after the recap, which joined first.
function Voice.PlayPassageAfter(_, key, idx)
  return Voice.PlayPassage(key, idx)
end

-- A storyline's recap that starts by itself: it joins the queue (admitLine). Returns true if it joined.
function Voice.PlayNow(target)
  return admitLine(target, "recap")
end

-- A new-page note's story joins the list (Mike, 11/12: "when a note shows up I expect it to auto add to the queue if I
-- have the setting", then "Yes, every note", LOR-1388), from the same find that makes the note (Collection.OnFound), so
-- the two go together: a person met, an item that reached your bags or that you hovered, a topic, a book, a boss. It
-- joins at the end as a line that came by itself: behind quest givers, never in a fight or a talk, gone after ten
-- minutes (Voice.LineCheck), wherever you are by its turn; once per character, under "Play stories as you find them".
-- Nothing at login: what you carry and know is filled in before finds count (Collection.Find). Places have their own
-- way in (arrivals). A quest's note brings its quest giver's page when that's recorded; a quest whose quest giver isn't
-- recorded in any voice you have but whose own story is brings that story (the plan's P1), with quest voices on: never
-- with them off, and never when a quest giver page is recorded (turning quest voices off never makes quests talk more), never
-- beside another quest-voice add-on (Voice.otherVoice: nothing quest-related joins then), and never when its quest
-- giver's page waits or plays (QueuedIndex: the same quest) or spoke already (it marks the story heard, LOR-1193). It
-- joins after the settle an arrival has (a fight that starts within it waits it out: LineCheck), and one found on a
-- flight joins after the landing's own story (Voice.FlushFound, from the arrival).
Voice.foundOnFlight = {}

-- Whether a quest lore entry's quest (any quest sharing it) has a quest giver page a voice you have recorded.
local function giverRecorded(key)
  local qids, idx = {}, ns.DB and ns.DB.index and ns.DB.index.quest
  for qid, k in pairs(idx or {}) do if k == key then qids[#qids + 1] = qid end end
  local n = tonumber(key:match("^quest:(%d+)$"))
  if n then qids[#qids + 1] = n end
  for _, qid in ipairs(qids) do
    for _, kind in ipairs({ "detail", "progress", "complete" }) do
      if Voice.QuestClip(qid, kind, nil, true, true) then return true end
    end
  end
  return false
end

local function admitFound(key)
  if arrivalsOff() or itemAutoBlocked(key) or not fresh(key) then return end
  local UI = ns.UI
  if UI.QueuedIndex(key) then return end   -- (in the list already, or the same thing is: a letter being read)
  if key:match("^quest:") and (not Voice.QuestDialogue() or Voice.otherVoice or Voice.autoSession[key] or Voice.Heard(key)
      or giverRecorded(key)) then
    return   -- (its quest giver speaks it, or another add-on reads quests)
  end
  if key:match("^npc:") and Voice.IsNpcMuted(Voice.EntryNpc(key)) then return end
  local e = ns.DB and ns.DB.entries[key]
  UI.Admit({ id = key, key = key, label = e and e.n or key, how = "found" })
end

function Voice.OnPageFound(key)
  if type(key) ~= "string" or arrivalsOff() or itemAutoBlocked(key) then return end
  local kind = key:match("^(%a+):")
  if kind == "zone" or kind == "subzone" then return end
  if not Voice.HasAudio(key) or not Voice.CanPlay(key) or not fresh(key) then return end
  if onTaxi() then Voice.foundOnFlight[#Voice.foundOnFlight + 1] = key return end
  C_Timer.After(settle(), function() admitFound(key) end)
end

-- You stopped talking to someone, or a fight ended: the line the queue waits at gets its turn (if it's still in step).
-- It settles first, so walking from one quest giver to the next doesn't start it.
function Voice.OnTalkOver()
  if Voice.shuttingDown then return end
  if not talking() then
    if Voice.SpokenTimingAvailable() and Voice.spokenSawNpcWindow then
      local sawKind = Voice.spokenSawNpcWindow
      Voice.spokenSawNpcWindow = nil
      if Voice.SpokenAnyActive and Voice.SpokenAnyActive(type(sawKind) == "string" and sawKind or nil) then
        Voice.StartSpokenDispatchGrace()
      elseif ns.Strip and ns.Strip.Touch then
        ns.Strip.Touch()
      end
    elseif Voice.otherVoice and ns.Strip and ns.Strip.Touch then
      ns.Strip.Touch()
    end
  end
  local token = {}
  Voice.talkToken = token
  C_Timer.After(settle(), function()
    if Voice.talkToken ~= token or Voice.shuttingDown then return end
    if not talking() and ns.UI then
      local released = false
      if ns.UI.pl.holds.othervoice then
        ns.UI.Release("othervoice")
        released = true
      end
      if ns.UI.pl.holds.spoken and (not Voice.SpokenTimingAvailable()
          or (not Voice.SpokenSpeaking() and not Voice.InSpokenGrace() and not Voice.spokenReleaseToken)) then
        ns.UI.Release("spoken")
        released = true
      end
      ns.UI.Kick()
      if released and ns.Strip and ns.Strip.Touch then ns.Strip.Touch() end
      if Voice.RefreshWaitingUI then Voice.RefreshWaitingUI() end
    end
  end)
end

-- A dungeon fight's hold lets go after the calm the next pull usually breaks (INSTANCE_SETTLE). The group's fight can
-- outlast yours (the tank's next pack, a pull you died in): then it looks again each calm until no one in the group has
-- fought for one, as the queue does (LineCheck). It used to look once and keep the hold, so every story after that
-- waited, "Paused · fight", until a fight of yours ended or ten minutes passed, outside the dungeon too (LOR-1512: a
-- CurseForge comment, 11/14, said stories in dungeons showed as text but weren't read aloud). Your own next fight takes
-- over (OnCombatStart).
local function releaseFight(token, sawFight)
  local UI = ns.UI
  if Voice.fightRelease ~= token or not (UI and UI.pl.holds.fight) or inCombat() then return end
  if fighting() or sawFight then   -- (calm now after a fight seen: once more, so the calm lasts a whole settle)
    local fight = fighting()
    C_Timer.After(settle(), function() releaseFight(token, fight) end)
  else
    Voice.fightRelease = nil
    UI.Release("fight")
  end
end

function Voice.OnCombatOver()
  if keepInCombat() and not (ns.UI and ns.UI.pl.holds.fight) then return end
  if ns.UI and ns.UI.pl.holds.fight then
    local token = {}
    Voice.fightRelease = token
    C_Timer.After(settle(), function() releaseFight(token, false) end)
  end
  Voice.OnTalkOver()
end

-- Just after a narration ended: the next one may still be waiting out its turn gap, and nothing counts as playing then.
-- (LOR-1361, stream 11/8: a big moment went out in that gap and Willo spoke over the second narration.)
-- With the one queue (LOR-1388) the wait before a line that came by itself can be longer than the gap (the NPC's
-- greeting, a line that leaves at its turn): it counts while such a line is next and the list isn't stopped or held.
-- Not while the list waits out a fight or a talk (pl.gate): that can be long, and nothing is about to start.
local endedAt
function Voice.BetweenNarrations()
  if endedAt ~= nil and now() - endedAt < TURN_GAP + 0.5 then return true end
  if Voice.ArrivalPending() then return true end   -- (an arrival story settling: it starts in a moment)
  local UI = ns.UI
  local pl = UI and UI.pl
  if not pl or UI.speaking then return false end
  local cur = pl.items[pl.pos]
  -- A quest giver's page taken inside their greeting waits in the list until it ends: the list is gated, but that line is
  -- about to start (the Architect, #3757: a big moment went out in that gap).
  if cur and cur.notBefore and pl.state == "waiting" and now() < cur.notBefore then return true end
  if pl.gate then return false end
  if Voice.greetToken then return true end   -- a quest giver's page waits out their greeting
  return (pl.state == "playing" or pl.state == "waiting") and cur ~= nil and (cur.byItself or cur.flight) == true
end

function Voice.OnNarrationEnded()
  endedAt = now()
end

-- PLAYER_CONTROL_GAINED: off a flight, landing is arriving where you land. Nothing marked it before, so a zone's story
-- waited for the next zone line: on stream (2026-10-04) Duskwood's came two minutes after Mike landed in Darkshire, as
-- he walked out of its town hall.
-- Pages found on a flight (a chat link hovered): their stories join after the landing's own (autoPlay calls this).
function Voice.FlushFound()
  local found = Voice.foundOnFlight
  Voice.foundOnFlight = {}
  for _, key in ipairs(found) do admitFound(key) end
end

function Voice.OnLanded()
  if onTaxi() or not (Voice.flying or #Voice.foundOnFlight > 0) then return end
  Voice.flying = nil
  Voice.OnArrive()
end

-- Quest dialogue (Options > Narrate quest dialogue): when a quest giver's window opens a page, the quest giver's
-- recorded words play (Voice.QuestClip); a page no voice recorded stays as text. It plays each time the window opens
-- on the page, heard or not, and once per opening (Voice.openPages). Turning to the window's next page plays that one
-- instead; accepting or closing lets it play on, and the next quest giver's page waits for it (Voice.OnQuestClosed).
-- The play button beside the window's Lore button (Hooks.questDialogPlay) plays it again or stops it.
local QUEST_PREFIX = "questtext:"

local function isQuestText(id) return type(id) == "string" and id:sub(1, #QUEST_PREFIX) == QUEST_PREFIX end

local function questPage(kind)
  local parts = {}
  local function add(fn)
    local f = _G[fn]
    local ok, v = false, nil
    if f then ok, v = pcall(f) end
    if ok and type(v) == "string" and v:find("%S") then parts[#parts + 1] = v end
  end
  if kind == "detail" then
    add("GetTitleText")
    add("GetQuestText")
    add("GetObjectiveText")
  elseif kind == "progress" then
    add("GetProgressText")
  else
    add("GetRewardText")
  end
  return table.concat(parts, " ")
end
Voice.QuestPageText = questPage

-- A voice's gender, for matching quest givers: ## X-LoreForever-Gender (male or female) in its .toc, else read from
-- our own packs' names (LoreForever_Voice_Female..., the default voice is the male narrator). nil if unknown.
function Voice.Gender(name)
  local rec = ns.Packs.Get(name)
  local g = rec and rec.gender and rec.gender:lower()
  if g == "male" or g == "female" then return g end
  if name:find("_Female", 1, true) then return "female" end
  if isDefault(name) then return "male" end
end

-- The fingerprints of a quest text as the add-on's data has them (lore.quest_dialogue.fingerprint): the player's own
-- name, class and race taken out (the game puts them where the text has <name>, <class>, <race>; "<race>s" shows as
-- "Humans", so a plural s stays), then the ASCII letters and digits only, lower-cased, hashed with djb2 mod 2^32.
-- Spacing, punctuation and accented letters never matter. A text can also name a class or race outright ("He's
-- human"), so there's one fingerprint with and one without taking each out; the first takes out all three.
-- Letters are matched as bytes, never by the C library's %w (which can follow the system's locale): ASCII ones, and
-- every byte of a UTF-8 character, so an accented name or class is one word ("Élodie", the Brazilian shaman "Xamã").
-- UTF-8 punctuation (¡ ¿ « » and the no-break space, dashes, curly quotes, …) turns into a space first, so "¡Íñigo!"
-- still has the name as a word of its own. None of it changes the fingerprint: only ASCII letters and digits count.
local WORD = "0-9A-Za-z\128-\255"
local function unpunctuate(s) return (s:gsub("\194[\128-\191]", " "):gsub("\226\128[\128-\191]", " ")) end
local function escapePattern(s) return (s:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")) end
local function playerWord(fn)
  local f = _G[fn]
  local ok, word = false, nil
  if f then ok, word = pcall(f, "player") end
  return ok and type(word) == "string" and word ~= "" and word:lower() or nil
end
-- The player's class as a quest can name it: in German, French, Spanish and Portuguese a class has a masculine and a
-- feminine name (Krieger/Kriegerin), and either may be the one on screen, so both are taken out.
local function classWords()
  local words, seen = {}, {}
  local function add(w)
    if type(w) == "string" and w ~= "" and not seen[w:lower()] then
      seen[w:lower()] = true
      words[#words + 1] = w:lower()
    end
  end
  local ok, name, file = false, nil, nil
  if _G.UnitClass then ok, name, file = pcall(UnitClass, "player") end
  if not ok then return words end
  add(name)
  for _, t in ipairs({ _G.LOCALIZED_CLASS_NAMES_MALE, _G.LOCALIZED_CLASS_NAMES_FEMALE }) do
    if type(t) == "table" and file then add(t[file]) end
  end
  return words
end
local function djb2(s)
  s = s:gsub("[^0-9a-z]", "")
  local h = 5381
  for i = 1, #s do h = (h * 33 + s:byte(i)) % 4294967296 end
  return string.format("%08x", h)
end
function Voice.QuestFingerprints(text)
  local function without(s, words, loose)
    if type(words) ~= "table" then words = { words } end
    for _, word in ipairs(words) do
      -- loose: the name with a suffix glued on, as a dwarf says it ("<name>ama" shows as "Testerama").
      s = s:gsub("%f[" .. WORD .. "]" .. escapePattern(word) .. (loose and "" or "(s?)%f[^" .. WORD .. "]"),
        loose and "" or "%1")
    end
    return s
  end
  local lower, name = unpunctuate(string.lower(text or "")), playerWord("UnitName")
  local class, race = classWords(), playerWord("UnitRace")
  local out, seen = {}, {}
  for _, base in ipairs({ without(lower, name), without(lower, name, true) }) do
    for _, s in ipairs({ without(without(base, class), race), without(base, race), without(base, class), base }) do
      local fp = djb2(s)
      if not seen[fp] then seen[fp], out[#out + 1] = true, fp end
    end
  end
  return out
end
function Voice.QuestFingerprint(text) return Voice.QuestFingerprints(text)[1] end

local QUEST_PART = { detail = 2, progress = 3, complete = 4 }
local QUEST_TEXT = { detail = "GetQuestText", progress = "GetProgressText", complete = "GetRewardText",
  objectives = "GetObjectiveText" }

-- Quest givers' voices (LoreForever_Voice_QuestGivers, LOR-225): quest dialogue in a voice of each quest giver's race
-- and gender, every clip with the voice it's in (P.speaker[id] = "dwarf-male"). It isn't a voice of its own (its
-- X-LoreForever-Extends names the quest dialogue pack, so it's never in the list). With "Match the quest giver's
-- voice" on it plays first, but only when the quest giver in front of you fits the recording: the same gender
-- (UnitSex("npc")) and, when the add-on can tell the race from the model (ns.NpcRace("npc"), LOR-224), the same race.
-- (QUEST_GIVERS, its name, is at the top of the file.)
-- The client's model race (ns.NpcRace: "BloodElf", "Scourge", "NightElf") -> the data's (lore.quest_givers.RACES):
-- before The Burning Crusade blood elf models are high elves, and a playable race's variants count as it.
local SPEAKER_RACE = { undead = "forsaken", scourge = "forsaken", bloodelf = "highelf", voidelf = "highelf",
  thinhuman = "human", kultiran = "human", felorc = "orc", magharorc = "orc", darkirondwarf = "dwarf",
  earthendwarf = "dwarf", nightborne = "nightelf", highmountaintauren = "tauren", taunka = "tauren",
  mechagnome = "gnome", foresttroll = "troll", icetroll = "troll", zandalaritroll = "troll" }

local function normalizeRace(race)
  race = type(race) == "string" and race:lower():gsub("[^%a]", "") or ""
  if race == "" then return nil end
  return SPEAKER_RACE[race] or race
end
Voice.NormalizeRace = normalizeRace

local function npcRace()
  if type(ns.NpcRace) ~= "function" then return nil end
  local ok, race = pcall(ns.NpcRace, "npc")
  return ok and normalizeRace(race) or nil
end
Voice.NpcRace = npcRace

-- The quest givers' recording of a clip for a quest giver of this gender, if it's current and fits them: its path, the
-- fingerprint rows of the words it reads and the pack. window: the quest window's own page, where the NPC in front of
-- you is the speaker, so a model race the add-on can tell must be the one the clip expects: P.model[id] where the
-- quest giver's model isn't of their own race (Skyborne drawn with blood elf models: "highelf"), else the race of the
-- clip's voice. The pack is the one in the language shown: LoreForever_Voice_QuestGivers for English (current when its
-- hash is ns.DB.questClip's), LoreForever_Voice_QuestGivers_<locale> in another language (LOR-226, with its own
-- P.questVoice like the narrators' quest packs in that language); one in another language than the one shown never
-- loads.
-- The races the quest givers' voices speak (their P.speaker voices, and P.model's races drawn with another model).
-- A model the add-on reads as anything else (a skeleton, a naga, a mount, a race no voice speaks) tells us nothing
-- about who's speaking, so it's taken as unreadable and the giver's voice stays (Mike, 10/21: an unreadable NPC model
-- must not flip a giver page to the narrator).
local voicedRaces = setmetatable({}, { __mode = "k" })
local function voiced(data, race)
  local set = voicedRaces[data]
  if not set then
    set = {}
    for _, t in ipairs({ type(data.speaker) == "table" and data.speaker or {}, type(data.model) == "table" and data.model or {} }) do
      for _, v in pairs(t) do
        local r = type(v) == "string" and (v:match("^(%a+)%-%a+$") or v)
        if r then set[r] = true end
      end
    end
    voicedRaces[data] = set
  end
  return set[race] == true
end
Voice.Voiced = voiced

-- The first of the quest givers' packs (levels 1-20, 21-40, 41-55, 56+) that has a current recording of the clip.
local function giverClip(id, want, window)
  for _, base in ipairs(QUEST_GIVER_PACKS) do
    local pack = want and Voice.InLanguage(base)
    local data = pack and ensure(pack)
    local own = data and type(data.questVoice) == "table" and data.questVoice or nil
    local current = data and data.clips[id] ~= nil and (own ~= nil or Voice.QuestHashMatches(id, data.clips[id]))
    local speaker = current and type(data.speaker) == "table" and data.speaker[id]
    local race, gender = tostring(speaker or ""):match("^(%a+)%-(%a+)$")
    if gender and gender == want then
      local fits = true
      if window then
        local seen = npcRace()
        local expect = type(data.model) == "table" and type(data.model[id]) == "string" and data.model[id] or race
        if seen and seen ~= expect and voiced(data, seen) then fits = false end
      end
      if fits then return Voice.ClipPath(pack, id, data.ext), own or ns.DB.questVoice, pack end
    end
  end
  return nil
end

-- The recorded quest dialogue for the open quest window, if a voice has one and its text is exactly what's on screen
-- (ns.DB.questVoice[questID] = { quest the clip is named after, fingerprints of its quest text, progress text and
-- completion text, and who says each when the data knows: "f", "m" or "-", so "fmm" }); nil otherwise, so a quest
-- Forever changed stays as text. With "Match the quest giver's voice" on, the quest givers' voice that fits
-- goes first, then a voice of the quest giver's gender: the NPC you're talking to (UnitSex("npc")) on the quest
-- window's own page when it can tell, else the data's. Fills Voice.questPaths[id] for Voice.Play. Away from the quest
-- window (the quest log and playlist, UI.QuestPageClip): text is the quest log's words to check instead, and unchecked
-- trusts the recording when there are none to check; the quest givers' voice plays there when the data knows the
-- page's speaker is of the clip's gender (no model to look at, so no race check). peek: only whether one would play,
-- leaving Voice.questPaths as it is (a tooltip or the playlist's + asking, UI.QuestPageClip).
local GENDER_CODE = { f = "female", m = "male" }
-- Each recording is checked against the fingerprints of the words it reads: ns.DB.questVoice's for English, a quest
-- pack's own in another language (LOR-226), so an English recording never plays over German text. One exception
-- (Mike 10/19): with the game's text in English and Lore Forever in another language, that language's recording plays
-- over the English page when the page is the one the add-on's English data has (its words match ns.DB.questVoice's)
-- and the pack recorded that part from its language's current text; the subtitles then show the pack's own words
-- (P.questText, Voice.questWords), not the English window's. A game in that language keeps the matched-text path. The
-- quest's row in the add-on's data names its clip and who says each page; a quest only a pack in another language has
-- (its English left the data since) goes by its quest ID.
local function gameInEnglish()
  local ok, loc = false, nil
  if GetLocale then ok, loc = pcall(GetLocale) end
  return sameLanguage(ok and loc or "enUS", "enUS")
end

-- Who speaks a quest page: "giver" when the quest givers' voices have a current recording of it (known speaker of
-- the data's gender, or either gender when the data doesn't say), else "narrator". A quest mixes pages cleanly when
-- only some pages have a giver clip (an object offer with an NPC turn-in, or a partly recorded quest); a page whose
-- giver didn't fit the NPC at its window stays with the narrator (S().questNarrated[qid:kind]), without forcing the
-- quest's other pages away from their quest givers. When `kind` is left out, returns "giver" if any page has a giver
-- recording, else "narrator". Of the narrators, only one that has all of its pages reads it (questReaders: Mike
-- 11/15, "A, one narrator").
local function questPages(qid, rec)
  local out = {}
  for kind, part in pairs(QUEST_PART) do
    if type(rec[part]) == "string" and rec[part] ~= "" then
      out[kind] = "quest:" .. tostring(rec[1] or qid) .. "#" .. kind
    end
  end
  return out
end

local function pageGiver(qid, rec, kind)
  local part = QUEST_PART[kind]
  if not (part and type(rec[part]) == "string" and rec[part] ~= "") then return nil end
  local baseId = "quest:" .. tostring(rec[1] or qid) .. "#" .. kind
  local suffix = playerPronounSuffix()
  local i = part - 1
  local seen = type(S().questSex) == "table" and S().questSex[tostring(qid)]
  local code = type(seen) == "string" and seen:sub(i, i) or ""
  if not GENDER_CODE[code] then
    code = type(rec[5]) == "string" and rec[5]:sub(i, i) or ""
  end
  local speaker = GENDER_CODE[code]
  for _, id in ipairs(suffix and { baseId .. suffix, baseId } or { baseId }) do
    local path = speaker and giverClip(id, speaker, false)
      or (not speaker and (giverClip(id, "male", false) or giverClip(id, "female", false)))
    if path then return path end
  end
  return nil
end

function Voice.QuestSpeaker(qid, rec, kind)
  if type(rec) == "string" and kind == nil then rec, kind = nil, rec end
  if kind == "objectives" then return "narrator" end
  rec = rec or (ns.DB and ns.DB.questVoice and ns.DB.questVoice[qid])
  if not rec then return nil end
  if S().voiceMatchGender == false then return "narrator" end
  local narrated = S().questNarrated
  if kind then
    if type(narrated) == "table" and narrated[tostring(qid) .. ":" .. kind] then return "narrator" end
    return pageGiver(qid, rec, kind) and "giver" or "narrator"
  end
  for k in pairs(questPages(qid, rec)) do
    if not (type(narrated) == "table" and narrated[tostring(qid) .. ":" .. k]) and pageGiver(qid, rec, k) then
      return "giver"
    end
  end
  return "narrator"
end

-- What the quest window saw of who says a page (UnitSex("npc")), kept where the data says otherwise or doesn't know:
-- S().questSex[questID] = one letter a page, detail, progress, turn-in ("f-m"; "-" is the data's or not seen). The
-- quest log and the playlist have no NPC to look at; with it they pick the voice the window picked.
local function rememberSex(qid, rec, part, sex)
  local seen = (sex == 2 and "m") or (sex == 3 and "f") or nil
  if not seen then return end
  local data = type(rec[5]) == "string" and rec[5]:sub(part - 1, part - 1) or ""
  local all, key = S().questSex, tostring(qid)
  local was = type(all) == "table" and type(all[key]) == "string" and #all[key] == 3 and all[key] or "---"
  local now = was:sub(1, part - 2) .. (seen == data and "-" or seen) .. was:sub(part)
  if now == was then return end
  if type(all) ~= "table" then
    all = {}
    S().questSex = all
  end
  all[key] = now ~= "---" and now or nil
end

-- Who says a page, a man or a woman, away from its window: what the window saw there (rememberSex), else the data's,
-- else the quest givers' pack's own speaker; nil when nothing says (or "Match the quest giver's voice" is off).
local function pageWant(qid, rec, kind, id)
  if S().voiceMatchGender == false then return nil end
  local i = QUEST_PART[kind] - 1
  local seen = type(S().questSex) == "table" and S().questSex[tostring(qid)]
  local want = GENDER_CODE[type(seen) == "string" and seen:sub(i, i) or ""]
    or GENDER_CODE[type(rec[5]) == "string" and rec[5]:sub(i, i) or ""]
  if want then return want end
  local suffix = playerPronounSuffix()
  if suffix then
    local vid = id .. suffix
    local w = (giverClip(vid, "male", false) and "male") or (giverClip(vid, "female", false) and "female")
    if w then return w end
  end
  return (giverClip(id, "male", false) and "male") or (giverClip(id, "female", false) and "female") or nil
end

-- The narrators that may read a quest (Mike 11/15, "A, one narrator": a quest is read by a voice that has all of its
-- pages; the other reads only quests it has in full): those with every page some narrator has. When none has them
-- all, the one with the most (the first in the list on a tie) reads alone, and a page it lacks stays as text. A
-- narrator has a page when its recording is current (questRanked), whoever says it: who may read a page (the top
-- narrator's family, or the speaker's gender) is QuestClip's check, page by page, so with "Let the other narrator
-- fill in" off a narrator with the whole quest still counts as whole (the review of #4207). Only a narrator that may
-- read some page of the quest counts at all (mayRead), so one the player kept out of a man's quest doesn't take it
-- from the narrator who may. Only the data decides, never the words on screen, so the quest window, the quest log
-- and the playlist pick the same voice. Of two that have it all, the speaker's gender and then the list pick per
-- page (questNarrator), as before.
local function questRankedForPlayer(pageId)
  local ranked = Voice.questRanked or {}
  local suffix = playerPronounSuffix()
  if not suffix then return ranked[pageId] or {} end
  local out = {}
  for _, cid in ipairs({ pageId .. suffix, pageId }) do
    for _, v in ipairs(ranked[cid] or {}) do out[#out + 1] = v end
  end
  return out
end

local function questReaders(qid, rec, mayRead)
  local union, has, n = {}, {}, 0
  for kind, id in pairs(questPages(qid, rec)) do
    local part = QUEST_PART[kind]
    for _, v in ipairs(questRankedForPlayer(id)) do
      local row = type(v[3]) == "table" and v[3][qid]
      if type(row) == "table" and type(row[part]) == "string" and row[part] ~= "" and mayRead(v[1]) then
        if not union[kind] then union[kind], n = true, n + 1 end
        has[v[1]] = has[v[1]] or {}
        has[v[1]][kind] = true
      end
    end
  end
  local rank, readers, best, most = Voice.questOrder or {}, {}, nil, -1
  for name, pages in pairs(has) do
    local c = 0
    for _ in pairs(pages) do c = c + 1 end
    if c == n then readers[name] = true end
    if c > most or (c == most and (rank[name] or math.huge) < (rank[best] or math.huge)) then best, most = name, c end
  end
  if best and not next(readers) then readers[best] = true end
  return readers
end

-- The narrator who reads a quest: one of the speaker's gender (want) when one is ticked, else of the top narrator's
-- family; of those, the first in list order with the most of its pages.
local function questNarrator(qid, rec, want, fits)
  local count, order, seenIdx = {}, {}, {}
  for _, id in pairs(questPages(qid, rec)) do
    local seenPage = {}
    for _, v in ipairs(questRankedForPlayer(id)) do
      if not seenPage[v[1]] then
        seenPage[v[1]] = true
        if not count[v[1]] then
          count[v[1]] = 0
          order[#order + 1] = v[1]
          seenIdx[v[1]] = #order
        end
        count[v[1]] = count[v[1]] + 1
      end
    end
  end
  local rank = Voice.questOrder or {}
  table.sort(order, function(a, b)
    local ra, rb = rank[a] or math.huge, rank[b] or math.huge
    if ra ~= rb then return ra < rb end
    return seenIdx[a] < seenIdx[b]
  end)
  local allowed = {}
  for _, v in ipairs(fits) do allowed[v[1]] = true end
  local function score(name) return (want and Voice.Gender(name) == want and 1000 or 0) + count[name] end
  local best
  for _, name in ipairs(order) do   -- (questRanked keeps list order)
    if allowed[name] and (not best or score(name) > score(best)) then best = name end
  end
  return best
end

local function objectiveMatch(objFps, shown)
  if type(objFps) == "string" then
    if objFps == "" then return false end
    if not shown then return true end
    for _, fp in ipairs(shown) do
      if (" " .. objFps .. " "):find(" " .. fp .. " ", 1, true) then return true end
    end
    return false
  elseif type(objFps) == "table" then
    if not objFps[1] then return false end
    if not shown then return true end
    for _, v in ipairs(objFps) do
      for _, fp in ipairs(shown) do
        if v == fp or (type(v) == "string" and (" " .. v .. " "):find(" " .. fp .. " ", 1, true)) then
          return true
        end
      end
    end
    return false
  end
  return false
end

local function questObjectivesClip(qid, text, wantVoice, unchecked, peek)
  if not qid then return nil end
  if not Voice.ready then Voice.Refresh() end
  local rec = ns.DB and ns.DB.questVoice and ns.DB.questVoice[qid]
  local canon = tostring(rec and rec[1] or qid)
  local baseId = "quest:" .. canon .. "#objectives"
  local suffix = playerPronounSuffix()
  local variantId = suffix and (baseId .. suffix) or nil
  local varList = variantId and Voice.questRanked and Voice.questRanked[variantId] or {}
  local baseList = Voice.questRanked and Voice.questRanked[baseId] or {}
  if not varList[1] and not baseList[1] then return nil end
  local objFps = ns.DB and ns.DB.questObjectives and ns.DB.questObjectives[qid]
  if not objFps then return nil end
  local shown
  if not unchecked then
    if text == nil then
      local f = _G[QUEST_TEXT.objectives]
      local ok, words = false, nil
      if f then ok, words = pcall(f) end
      text = ok and words or nil
    end
    if type(text) ~= "string" or not text:find("%S") then return nil end
    shown = Voice.QuestFingerprints(text)
  end
  if not objectiveMatch(objFps, shown) then return nil end
  local family = Voice.questFits or function() return true end
  local bestByVoice, fits = {}, {}
  for _, entry in ipairs(variantId and { { variantId, varList }, { baseId, baseList } } or { { baseId, baseList } }) do
    local cid, rows = entry[1], entry[2]
    for _, v in ipairs(rows) do
      if not bestByVoice[v[1]] and not v[4] and (family(v[1]) or (wantVoice and v[1] == wantVoice)) then
        bestByVoice[v[1]] = { v, cid }
      end
    end
  end
  local rank = Voice.questOrder or {}
  for _, item in pairs(bestByVoice) do fits[#fits + 1] = item[1] end
  table.sort(fits, function(a, b) return (rank[a[1]] or math.huge) < (rank[b[1]] or math.huge) end)
  if not fits[1] then return nil end
  local order = fits
  if wantVoice and fits[1][1] ~= wantVoice then
    order = {}
    for _, v in ipairs(fits) do if v[1] == wantVoice then order[#order + 1] = v end end
    for _, v in ipairs(fits) do if v[1] ~= wantVoice then order[#order + 1] = v end end
  end
  local id = bestByVoice[order[1][1]][2]
  if peek then return id end
  local paths = {}
  for _, v in ipairs(order) do paths[#paths + 1] = v[2] end
  Voice.questPaths[id], Voice.questServed[id] = paths, order[1][1]
  Voice.questWords[id], Voice.questTitles[id] = nil, nil
  return id
end

function Voice.QuestClip(qid, kind, text, unchecked, peek)
  if ns.lang and ns.lang.edition then return nil end
  if kind == "objectives" then
    local wantVoice
    if type(unchecked) == "string" then wantVoice, unchecked = unchecked, false end
    return questObjectivesClip(qid, text, wantVoice, unchecked, peek)
  end
  local part = QUEST_PART[kind]
  if not (qid and part) then return nil end
  if not Voice.ready then Voice.Refresh() end
  local rec = ns.DB and ns.DB.questVoice and ns.DB.questVoice[qid]
  local baseId = "quest:" .. tostring(rec and rec[1] or qid) .. "#" .. kind
  local suffix = playerPronounSuffix()
  local variantId = suffix and (baseId .. suffix) or nil
  local varList = variantId and Voice.questRanked and Voice.questRanked[variantId] or {}
  local baseList = Voice.questRanked and Voice.questRanked[baseId] or {}
  local anyRow = varList[1] or baseList[1]
  rec = rec or (anyRow and anyRow[3] and anyRow[3][qid])
  if not rec then return nil end
  local window = text == nil and not unchecked   -- the quest window's own page, read from the window below
  -- Who speaks the page, a man or a woman: it picks the quest givers' recording, or, when the narrator reads the
  -- page, a ticked narrator of that gender (Mike's 0.25.0 questing video: Faruza, with no giver recording, was read
  -- by the male narrator at the top of his list though he had the female one ticked).
  local want
  if S().voiceMatchGender ~= false then
    -- "npc" is whoever's window is open, so only the window's own page asks it (a story's Listen may be another quest),
    -- and only when it's an NPC: on a quest a party member shares, "npc" is that player (the audit, 10/20).
    -- Giver.Sex leaves out a gender the game hides (LOR-572): the data's decides then.
    -- Beasts (Dadanga, Umpi, Stanley, Mist) keep the player's default narrator rather than forcing a gendered one.
    local ok, guid = pcall(function() return UnitGUID and UnitGUID("npc") end)
    local player = ok and ns.Context.Usable(guid) and type(guid) == "string" and guid:sub(1, 7) == "Player-"
    local beast = window and not player and (
      (ns.Giver and ns.Giver.CreatureType and ns.Giver.CreatureType("npc") == "Beast")
      or (ns.Strip and ns.Strip.CreatureType and ns.Strip.CreatureType("npc") == 1)
    )
    local sex = window and not player and not beast and ns.Giver and ns.Giver.Sex("npc") or nil
    if window and not peek then rememberSex(qid, rec, part, sex) end
    if not beast then
      want = (sex == 2 and "male") or (sex == 3 and "female") or pageWant(qid, rec, kind, baseId)
    end
  end
  local speaker = Voice.QuestSpeaker(qid, rec, kind)
  local giver, giverRows, giverPack, giverId
  for _, cid in ipairs(variantId and { variantId, baseId } or { baseId }) do
    local path, rows, pack = giverClip(cid, want, window)
    if path then giver, giverRows, giverPack, giverId = path, rows, pack, cid break end
  end
  if not varList[1] and not baseList[1] and not giver then return nil end
  local shown   -- the fingerprints of the words on screen (none to check: unchecked)
  if not unchecked then
    if text == nil then
      local f = _G[QUEST_TEXT[kind]]
      local ok, words = false, nil
      if f then ok, words = pcall(f) end
      text = ok and words or nil
    end
    if type(text) ~= "string" or not text:find("%S") then return nil end
    shown = Voice.QuestFingerprints(text)
  end
  -- A recording plays when the data it came with has this page, and (when checked) its words are the ones on screen.
  local function reads(rows)
    local row = type(rows) == "table" and rows[qid]
    local fps = type(row) == "table" and row[part]
    if type(fps) ~= "string" or fps == "" then return false end
    for _, fp in ipairs(shown or {}) do
      if (" " .. fps .. " "):find(" " .. fp .. " ", 1, true) then return true end
    end
    return shown == nil
  end
  if giver and not reads(giverRows) then giver, giverId = nil, nil end
  local english = gameInEnglish() and ns.DB and ns.DB.questVoice
  local function across(v)   -- a recording in another language over the game's English page (see above)
    local row = english and v[4] and type(v[3]) == "table" and v[3][qid]
    return type(row) == "table" and type(row[part]) == "string" and row[part] ~= "" and reads(english)
  end
  -- A narrator of the top narrator's family reads, or one of the speaker's gender (a woman's lines in a woman's voice
  -- when hers is ticked); the other family otherwise only fills in when the player allows it (Voice.questFits).
  local family = Voice.questFits or function() return true end
  local bestByVoice, fits, crossed = {}, {}, {}
  for _, entry in ipairs(variantId and { { variantId, varList }, { baseId, baseList } } or { { baseId, baseList } }) do
    local cid, rows = entry[1], entry[2]
    for _, v in ipairs(rows) do
      local name = v[1]
      if not bestByVoice[name] then
        local allowed = family(name) or (want and Voice.Gender(name) == want)
        if allowed and reads(v[3]) then
          bestByVoice[name] = { v, cid, false }
        elseif allowed and across(v) then
          bestByVoice[name] = { v, cid, true }
        end
      end
    end
  end
  local rank = Voice.questOrder or {}
  for _, item in pairs(bestByVoice) do fits[#fits + 1] = item[1] end
  table.sort(fits, function(a, b) return (rank[a[1]] or math.huge) < (rank[b[1]] or math.huge) end)
  for _, item in pairs(bestByVoice) do if item[3] then crossed[item[1]] = true end end
  -- One narrator per quest (Mike 11/15, "A, one narrator"): only a narrator questReaders lets read the quest reads
  -- this page, so a page another narrator lacks is never filled by this one, here or in the quest log.
  if fits[1] then
    local wants = {}   -- (who says each page: this one's as above, the others' as away from their window)
    for k, pageId in pairs(questPages(qid, rec)) do wants[k] = k == kind and want or pageWant(qid, rec, k, pageId) end
    wants[kind] = want
    local readers = questReaders(qid, rec, function(name)
      if family(name) then return true end
      local g = Voice.Gender(name)
      for _, w in pairs(wants) do if w and w == g then return true end end
      return false
    end)
    local kept = {}
    for _, v in ipairs(fits) do if readers[v[1]] then kept[#kept + 1] = v end end
    fits = kept
  end
  -- The quest givers' role and the narrator's never fill for each other on the same page: a giver page plays the
  -- giver's recording alone; a page whose giver doesn't fit the NPC in front of you goes to the narrator, and keeps
  -- that page with the narrator (questNarrated[qid:kind]) without suppressing the quest's other pages.
  if speaker == "giver" and not giver and window and fits[1] and not peek then
    S().questNarrated = type(S().questNarrated) == "table" and S().questNarrated or {}
    S().questNarrated[tostring(qid) .. ":" .. kind] = true
  end
  if speaker == "narrator" then giver, giverId = nil, nil end
  if not fits[1] and not giver then return nil end
  local order = fits
  local reader = not giver and #fits > 1 and questNarrator(qid, rec, want, fits)
  if reader and fits[1][1] ~= reader then
    order = {}
    for _, v in ipairs(fits) do if v[1] == reader then order[#order + 1] = v end end
    for _, v in ipairs(fits) do if v[1] ~= reader then order[#order + 1] = v end end
  end
  local id = giver and giverId or bestByVoice[order[1][1]][2]
  if peek then return id end
  local paths = {}
  if giver then paths[1] = giver else for _, v in ipairs(order) do paths[#paths + 1] = v[2] end end
  -- Kept apart from Voice.active / servedBy, which list and count the lore narrations (Listen tab, Status).
  Voice.questPaths[id], Voice.questServed[id] = paths, giver and giverPack or order[1][1]
  local first = not giver and order[1]
  Voice.questWords[id], Voice.questTitles[id] = nil, nil
  if first and crossed[first] then
    local data = ns.Packs.data[first[4]] or {}
    local said = type(data.questText) == "table" and (data.questText[id] or data.questText[baseId])
    local named = type(data.questTitle) == "table" and data.questTitle[id:match("^quest:(%d+)#") or ""]
    -- (false: a pack from before P.questText; its words aren't known, and the English window's aren't the ones heard)
    Voice.questWords[id] = type(said) == "string" and said or false
    Voice.questTitles[id] = type(named) == "string" and named ~= "" and named or nil
  end
  return id
end

-- The page on screen as something to play ({id, key, label, text, story}): the quest giver's own words when a voice
-- recorded them (Voice.QuestClip); nil when the page has no matching recording (the page stays as text).
-- kind: "detail", "progress" or "complete"; recorded: the quest's lore entry, if it has one (story: what
-- the player's title opens, UI.PlayerOpenStory).
function Voice.QuestObjectivesPassage(qid, detailKey, objText, asked)
  if not (qid and detailKey and Voice.QuestObjectives()) then return nil end
  if objText == nil then
    local f = _G[QUEST_TEXT.objectives]
    local ok, words = false, nil
    if f then ok, words = pcall(f) end
    objText = ok and words or nil
  end
  if type(objText) ~= "string" or not objText:find("%S") then return nil end
  local served = Voice.questServed and Voice.questServed[detailKey]
  local detailNarrator = served and not served:find("^LoreForever_Voice_QuestGivers") and served or nil
  local objClip = Voice.QuestClip(qid, "objectives", objText, detailNarrator)
  if not objClip then return nil end
  if asked then Voice.askedClips[objClip] = true end
  return { { id = objClip, text = objText } }
end

local function questTarget(qid, kind, recorded)
  local voiced = Voice.Current() ~= "none"
  local key = voiced and Voice.QuestClip(qid, kind) or nil
  if not key then return nil end
  local id = QUEST_PREFIX .. qid .. ":" .. kind
  local passages = kind == "detail" and Voice.QuestObjectivesPassage(qid, key) or nil
  local npcId, npcName = Voice.QuestNpc(qid, kind)
  return { id = id, key = key, label = Voice.questTitles[key] or (GetTitleText and GetTitleText()) or L["Quest"],
    text = questPage(kind),
    story = recorded,
    passages = passages,
    npcId = npcId,
    npcName = npcName }
end

local function openQuest()
  local qid = Voice.questKind and GetQuestID and GetQuestID()
  if qid and qid ~= 0 then return qid end
end

-- How much of the story playing now has been heard, 0 to 1, or nil when there's no telling: its place in the
-- recording when it plays in pieces (Voice.Position), else the time since it started against its length (the pack's,
-- or estimated from its words as UI's watchPlayback does, about 15 letters a second).
local function heardShare(key)
  local c = Voice.lastClip
  if not (c and c.id == key) then return nil end
  if Voice.transport then
    local offset, duration = Voice.Position()
    if finite(duration) and type(offset) == "number" then return offset / duration end
  end
  local t = ns.UI and ns.UI.activeTarget
  local length = c.duration or c.length or (t and t.key == key and type(t.text) == "string" and #Voice.Plain(t.text) / 15)
  if not (finite(length) and c.started) then return nil end
  return (now() - c.started) / length
end

Voice.HeardShare = heardShare   -- (UI.Hold: one 90% heard is done)

-- The game's NPC greets you aloud as their window opens ("Greetings, traveler"). A page that starts by itself waits
-- until that greeting is done, counted from when you started talking to them, so clicking through their gossip to the
-- quest doesn't wait twice (LOR-1238: a Discord player heard the readout talk over the greeting). No wait when nothing
-- greets: the game's dialog sound off, or the page isn't a creature's (an item's or an object's, a party member's).
local GREETING_SECONDS = 2.5
local function npcWindowShown()
  for _, name in ipairs({ "QuestFrame", "GossipFrame" }) do
    local f = _G[name]
    if type(f) == "table" and f.IsShown and f:IsShown() then return true end
  end
  return false
end

-- An NPC's gossip or quest window showed: the first since none was open is when their greeting began.
function Voice.OnNpcWindow()
  if not Voice.greetedAt then Voice.greetedAt = now() end
end

-- Their window may have closed (checked a moment after GOSSIP_CLOSED or QUEST_FINISHED: going from gossip to a quest
-- closes one window as the other opens). A page waiting out the greeting is Voice.OnQuestClosed's to keep or drop.
function Voice.OnNpcWindowClosed()
  if not npcWindowShown() then Voice.greetedAt = nil end
end

local function greetingLeft()
  if not Voice.greetedAt then return 0 end
  local cvar = _G.GetCVar or function() end
  if cvar("Sound_EnableAllSound") == "0" or cvar("Sound_EnableDialog") == "0"
    or tonumber(cvar("Sound_DialogVolume") or "") == 0 then return 0 end
  local ok, guid = pcall(function() return UnitGUID and UnitGUID("npc") end)
  if not (ok and ns.Context.Usable(guid) and type(guid) == "string") then return 0 end
  if guid:sub(1, 9) ~= "Creature-" and guid:sub(1, 8) ~= "Vehicle-" then return 0 end
  if ns.NpcGreetings and ns.NpcGreetings.IsNpcMuted and ns.NpcGreetings.IsNpcMuted("npc") then return 0 end
  return math.max(0, Voice.greetedAt + GREETING_SECONDS - now())
end
Voice.GreetingLeft = greetingLeft

-- Every page of the quest that has words can play from the voices installed (LOR-1408: only a whole quest starts by
-- itself; a partly recorded one keeps its play button and plays what exists when asked).
function Voice.QuestWhole(qid)
  local rec = ns.DB and ns.DB.questVoice and ns.DB.questVoice[qid]
  if not rec then return false end
  local any = false
  for kind in pairs(questPages(qid, rec)) do
    if not Voice.QuestClip(qid, kind, nil, true, true) then return false end
    any = true
  end
  return any
end

-- The quest giver's page: the quest voices' one line, the first time one plays by itself (once per account, LOR-1408):
-- the new player's, or the one for a player this update switched on (Voice.SwitchQuestVoicesOnce).
local function sayQuestVoicesLine()
  local s = S()
  local line = s.questDialogueLine
  if not line then return end
  s.questDialogueLine = nil
  if line == "updated" then
    say(L["this update turned quest voices on. Click the square beside Lore to stop this one, or untick Speak quest dialogue in the options."])
  else
    say(L["quest voices play as you open a quest. Click the square beside Lore to stop this one, or untick Speak quest dialogue in the options."])
  end
end

-- Accept and turn-in, from any quest window (the game's, Immersion's, ConsolePort's: they all call these): a page that
-- started by itself plays on after its window closes (Voice.OnQuestClosed).
if hooksecurefunc then
  for _, name in ipairs({ "AcceptQuest", "CompleteQuest", "GetQuestReward" }) do
    if type(_G[name]) == "function" then hooksecurefunc(name, function() Voice.questKept = true end) end
  end
end

-- Quest qid's page (kind; target: questTarget's) joins the queue by itself: every quest giver you click takes a turn,
-- in the order clicked (LOR-1388; Mike, 11/11: "A and A"). The same quest's next page (Continue: progress, then
-- complete) joins behind the one speaking and never cuts it off (LOR-1480; Mike's stream 11/13: "When the quest has a
-- double, like, continue, it cuts off the continue"). closed: it was waiting out the greeting when its window closed
-- or turned the page (Accept or Continue inside the greeting): taken, as Voice.OnQuestClosed marks one that was
-- already waiting.
local function admitPage(qid, kind, target, closed, kept)
  local UI = ns.UI
  if UI.playingId == target.id or UI.QueuedLine(target.id) then return end   -- playing or waiting already: never twice
  if autoPlayingNow() then UI.StopSolo() end   -- (a page that came by itself outside the list makes way; one in the list pauses: UI.Admit)
  local line = { id = target.id, key = target.story, quest = qid, label = target.label, target = target,
    repeatable = target.repeatable == true or nil,
    how = kind == "detail" and "newquest" or "handin" }
  if closed then
    -- It joins now, so the player sees it ("It still says Zephras Isle", Mike 11/11), and its turn waits out what is
    -- left of the greeting (UI's turnCheck; UI.Kick starts it then).
    line.taken, line.notBefore = kind == "detail" or nil, closed.at
    line.accepted = kind == "detail" and kept and true or nil   -- (UI's turnCheck: a log that lags isn't "abandoned")
    C_Timer.After(math.max(0, closed.at - now()) + 0.05, function() if ns.UI then ns.UI.Kick() end end)
  end
  UI.Admit(line)
  if UI.speaking and UI.playingId == target.id then
    markAuto()
    sayQuestVoicesLine()
  end
end

-- A page that was waiting out the NPC's greeting when its window closed or turned to another quest's page (Mike, 11/11:
-- he clicked Accept 1.2 s after the offer opened, and its quest giver never spoke). Taken, it joins the queue as if it
-- had begun: Accept, Continue or the turn-in clicked on it (kept), or an offer already in your log (a chain that
-- accepts by itself; the client can't say: the mild side, taken). Anything else never began, so nothing starts and
-- nothing says so: an offer declined, a hand-in's page closed without Continue or turn-in (the Architect, 11/12).
local function keepWaiting(waiting, kept)
  if not kept and (waiting.kind ~= "detail" or Voice.QuestState(waiting.qid) == "gone") then return end
  admitPage(waiting.qid, waiting.kind, waiting.target, waiting, kept)
end

-- A page that would have played by itself opened in silence because its level's quest voices are a download the
-- player hasn't got (LOR-1606, a player 11/21: ticked quest auto-play and never heard a quest; the core download has
-- the starting zones' only). The Lore tooltip's own line (Voice.QuestPackHint), said in chat once a session per
-- download, under "Narration pack hints" as the lands packs' is (Voice.OnZone). Only when that download would voice
-- this page (Voice.QuestDownload): never for a quest no pack recorded or a page Forever rewrote (the Architect, #4865).
local function sayQuestPackHint(qid, kind)
  if S().packHints == false then return end
  local Hooks = ns.Hooks
  local ok, line = pcall(function()
    local level = Hooks and Hooks.QuestLevel and Hooks.QuestLevel(qid)
    return Voice.QuestDownload(qid, kind, level) and Voice.QuestPackHint(level) or nil
  end)
  if not (ok and line) or Voice.hinted["quest:" .. line] then return end
  Voice.hinted["quest:" .. line] = true
  for part in line:gmatch("[^\n]+") do say(part) end
end

-- A quest giver's window shows a page (QUEST_DETAIL, QUEST_PROGRESS, QUEST_COMPLETE). Voice.questKind remembers which,
-- for the play button and UI.QuestPageClip.
function Voice.OnQuestFrame(kind, recorded, again)
  Voice.closing = nil   -- (a page shows: its window is up)
  -- A page that waited for the greeting gives way to this one. One taken in this same window still speaks: another
  -- quest's (a hand-in, then the next quest of the chain; Accept, then the giver's next offer: plan line 38), or this
  -- quest's page before Continue (LOR-1480: Twilight Falls' first page never spoke on Mike's stream).
  local waiting = Voice.greetToken
  Voice.greetToken = nil
  local shown = GetQuestID and GetQuestID()
  if waiting and ns.UI and (waiting.qid ~= shown or waiting.kind ~= kind) then keepWaiting(waiting, Voice.questKept) end
  Voice.questKind, Voice.questRecorded = kind, recorded
  local UI = ns.UI
  -- (again: the same page, its greeting over: an Accept clicked meanwhile still counts)
  if not again then Voice.questKept = nil end
  -- Another add-on reads quests: ours never starts one by itself beside it, whatever the switch (LOR-1408). Its lines
  -- never join the queue either (the Architect, 11/11).
  if Voice.SyncSpoken then Voice.SyncSpoken() end
  if Voice.otherVoice then return Voice.OnOtherVoice("quests") end
  if Voice.IsMuted() or not Voice.QuestDialogue() or Voice.OnDemand() or not (UI and UI.frame) then return end
  local qid = openQuest()
  if not qid then return end
  Voice.questOpen = qid
  local isRepeatable = Voice.IsRepeatableQuest(qid)
  if Voice.IsQuestExcluded(qid) or (S().skipRepeatableQuests == true and isRepeatable) then
    return
  end
  local npcId, npcName = Voice.QuestNpc(qid, kind)
  if Voice.IsNpcMuted(npcId, npcName) then return end
  local id = QUEST_PREFIX .. qid .. ":" .. kind
  if UI.playingId == id or UI.QueuedLine(id) then return end   -- playing or waiting already: never twice
  -- This quest's page before Continue may still speak: this one joins behind it (admitPage), and a page with nothing
  -- to play leaves it speaking (LOR-1480).
  local fresh = not Voice.openPages[id] and not Voice.GameTalking()
  -- Only a quest the voices have whole starts by itself: a partly recorded one keeps its play button (LOR-1408).
  local target = fresh and Voice.QuestWhole(qid) and questTarget(qid, kind, recorded) or nil
  if not target then
    if fresh then sayQuestPackHint(qid, kind) end
    return
  end
  target.repeatable = isRepeatable and true or nil
  -- Nothing of a quest giver's plays yet: the NPC may still be greeting you. This page waits for that, then plays or
  -- queues, if it's still up. A quest giver already speaking: it queues behind (the greeting is over by its turn).
  local questSpeaking = UI.speaking and isQuestText(UI.playingId)
  local wait = not questSpeaking and greetingLeft() or 0
  if wait > 0.05 then
    -- (the page as the window has it now: its window may close before the greeting ends, Voice.OnQuestClosed)
    local token = { qid = qid, kind = kind, target = target, at = now() + wait }
    Voice.greetToken = token
    C_Timer.After(wait, function()
      if Voice.greetToken ~= token then return end
      -- Its window is closing (QUEST_FINISHED came, the close check hasn't run): that check keeps or drops the page
      -- (keepWaiting). Re-reading the window now would find nothing, or judge an Accept as declined (#3757).
      if Voice.closing then token.due = true return end
      Voice.greetToken = nil
      if Voice.questKind == kind then Voice.OnQuestFrame(kind, recorded, true) end
    end)
    return
  end
  Voice.openPages[id] = true
  admitPage(qid, kind, target)
end

-- The game started a cinematic, a movie or a talking head: what started by itself stops (an arrival waits to play
-- again afterwards, once: Voice.OnGameTalkOver). What you started yourself plays on.
function Voice.OnGameTalk()
  local UI = ns.UI
  if not (UI and UI.frame) then return end
  Voice.autoStarted = nil
  UI.Hold("cutscene")
end

-- A fight started (PLAYER_REGEN_DISABLED). In a group dungeon or raid, what started by itself stops, as for the game's
-- own talking (LOR-659). A story that came by itself and was playing goes to Earlier (UI.Hold's fightCut: it never
-- starts over at the next calm); one not begun yet waits for the calm; a quest giver's line carries on after it.
-- Elsewhere a fight doesn't stop a story, and what you started yourself always plays on.
function Voice.OnCombatStart()
  if keepInCombat() then return end
  local UI = ns.UI
  if not (UI and UI.frame) or not inGroupInstance() then return end
  Voice.autoStarted = nil
  UI.Hold("fight", true)   -- (what you started plays on)
end

-- Willo is done (willoUntil has passed): what waited while she answered gets its turn, as when a fight ends. The quest
-- giver's page still open first (a quest giver cuts off an arrival), then the book page still open, the zone you're
-- flying over, and the arrival story that waits (it waits on for any of those).
local function willoDone()
  if willoAnswering() then return end
  if ns.UI then ns.UI.Release("willo") end   -- what she held carries on, in the queue's order
  if onTaxi() then pcall(Voice.OnTaxiCheck) end
end

-- The player holds Willo's talk key (bound to Ask Willo: Strip.Ask), so Willo, the companion app, is about to answer
-- out loud (LOR-471): what started by itself makes way, as for the game's own talking (an arrival plays again
-- afterwards, once), and nothing starts by itself until WILLO_HOLD seconds after the key comes up: arrival stories,
-- quest givers' and book pages and flights' zone stories all wait (LOR-532). The companion has no way to say when
-- it's done, so it's a fixed allowance. What you start yourself always plays.
-- kept: seconds her microphone may stay on after this release (two quick presses of her key, Strip.Ask).
function Voice.OnWilloAsked(down, kept)
  local wait = kept and (kept + WILLO_HOLD) or (down and WILLO_KEY_MAX or WILLO_HOLD)
  willoUntil = now() + wait
  -- She talks: what plays makes way (everything: two voices at once is always wrong) and carries on after.
  local UI = ns.UI
  if UI and UI.frame then
    Voice.autoStarted = nil
    UI.Hold("willo")
  end
  if C_Timer and C_Timer.After then C_Timer.After(wait + 0.1, willoDone) end
end

-- It ended: the waiting arrival story's turn (after settling, as after combat), unless another one still shows.
function Voice.OnGameTalkOver()
  if Voice.GameTalking() then return end
  C_Timer.After(AUTO_SETTLE, function()
    if not Voice.GameTalking() and ns.UI then ns.UI.Release("cutscene") end
  end)
  Voice.OnTalkOver()
end

-- The quest window's play button (Listen): pressed on purpose, so it plays with Speak quest dialogue off too (that
-- setting is for what plays by itself, Mike 10/25). It plays the page shown, or stops it while it plays. Returns true
-- if it did.
function Voice.PlayQuestPage()
  local UI, qid = ns.UI, openQuest()
  if not (qid and UI and UI.frame) then return false end
  local kind = Voice.questKind
  local target = questTarget(qid, kind, Voice.questRecorded)
  if not target then return false end
  Voice.askedClips[target.key] = true   -- asked for (Voice.HasAudio)
  for _, p in ipairs(target.passages or {}) do Voice.askedClips[p.id] = true end
  Voice.openPages[target.id] = true
  UI.ListenTo(target)
  return true
end

-- What the play button does now: "stop" (its page plays, here or from the playlist), "listen" (the quest giver's
-- recorded words), or nil when nothing can play (the button hides).
function Voice.QuestPageState()
  local UI, qid = ns.UI, openQuest()
  if not (UI and qid) then return nil end
  if UI.speaking and UI.playingId == QUEST_PREFIX .. qid .. ":" .. Voice.questKind then return "stop" end
  local t = questTarget(qid, Voice.questKind, Voice.questRecorded)
  if not t then return nil end
  if UI.IsPlayingTarget and UI.IsPlayingTarget(t) then return "stop" end
  return "listen"
end

-- Turning direct quest dialogue off stops any quest page, including one started from the lore panel or playlist.
function Voice.SetQuestDialogue(on)
  S().questDialogue = on and true or false
  local UI = ns.UI
  if not on and UI and UI.speaking and (isQuestText(UI.playingId) or isQuestClip(UI.playingId)
      or (Voice.lastClip and isQuestClip(Voice.lastClip.id))) then UI.StopAll() end
  if UI and UI.OnVoiceChanged then UI.OnVoiceChanged(true) end   -- (a story playing plays on, its place kept)
  if ns.Hooks and ns.Hooks.UpdateQuestPlayButton then ns.Hooks.UpdateQuestPlayButton() end
  return S().questDialogue
end

function Voice.SetQuestObjectives(on)
  S().questObjectives = on and true or false
  local UI = ns.UI
  local _, playPart = Voice.ParseQuestClip(UI and UI.playingKey)
  local _, lastPart = Voice.ParseQuestClip(Voice.lastClip and Voice.lastClip.id)
  local playingObj = UI and UI.speaking and (playPart == "objectives" or lastPart == "objectives")
  if not on and playingObj then UI.StopAll() end
  if UI and UI.OnVoiceChanged then UI.OnVoiceChanged(true) end
  if ns.Hooks and ns.Hooks.UpdateQuestPlayButton then ns.Hooks.UpdateQuestPlayButton() end
  return S().questObjectives
end

-- The one line that tells a player their quest voices stop at the band they have (the English quest dialogue is three
-- downloads by level: ns.DB.questBands, written by lore.voicepack.quest_bands from the pipeline's own level edges). For a
-- quest of this level (the game's, not the data's): when the narrator in use hasn't the pack this level needs, the name
-- of that pack to download, for a player with no quest pack yet too (LOR-1157: the main download leaves them out); nil
-- otherwise (a pack that's installed but off or too new is not a missing download; a voice with no quest packs, or a
-- language other than English). Decided by the packs in the add-on list, never by whether a clip was
-- recorded, and whether "Speak quest dialogue" is on makes no difference. A tooltip line: no popup, no chat message. The
-- pack's title is quoted: it has a colon of its own.
local DASH = "\226\128\147"   -- an en dash
local QUEST_GIVER_BANDS = {
  { from = 1, to = 20, pack = QUEST_GIVERS, title = "Lore Forever: quest givers' voices, levels 1-20" },
  { from = 21, to = 40, pack = QUEST_GIVERS .. "2", title = "Lore Forever: quest givers' voices, levels 21-40" },
  { from = 41, to = 55, pack = QUEST_GIVERS .. "3", title = "Lore Forever: quest givers' voices, levels 41-55" },
  { from = 56, to = 60, pack = QUEST_GIVERS .. "4", title = "Lore Forever: quest givers' voices, levels 56+" },
}
local function giverPackHint(level)
  level = tonumber(level)
  if not level or (ns.lang and ns.lang.edition) or not sameLanguage(readingLocale(), "enUS")
      or Voice.Current() == "none" or S().voiceMatchGender == false then
    return nil
  end
  for _, band in ipairs(QUEST_GIVER_BANDS) do
    local out = type(ns.DB) ~= "table" or type(ns.DB.livePacks) ~= "table" or ns.DB.livePacks[band.pack]
    if level >= band.from and level <= band.to and out and not ns.Packs.Get(band.pack) then
      local span = band.from == band.to and tostring(band.from) or (band.from .. DASH .. band.to)
      return string.format(L["Quest voices for levels %s are their own download: \"%s\", from wherever you got Lore Forever."],
        span, band.title)
    end
  end
end

local function narratorPackHint(level)
  local bands = ns.DB and ns.DB.questBands
  level = tonumber(level)
  if not (type(bands) == "table" and level) or (ns.lang and ns.lang.edition) or not sameLanguage(readingLocale(), "enUS") then
    return nil
  end
  local voice = Voice.Current()
  voice = Voice.KeyOf(voice == AUTO and DEFAULT_PACK or voice)
  local needed
  for _, band in ipairs(bands) do
    local pack = band.voices and band.voices[voice]
    if not pack then return nil end   -- (not a narrator that has quest packs)
    -- (only a pack that's out: never a download that doesn't exist yet)
    local out = type(ns.DB.livePacks) ~= "table" or ns.DB.livePacks[pack.pack]
    if level >= band.from and level <= band.to and out and not ns.Packs.Get(pack.pack) then needed = { band, pack } end
  end
  if not needed then return nil end
  local span = needed[1].from == needed[1].to and tostring(needed[1].from) or (needed[1].from .. DASH .. needed[1].to)
  return string.format(L["Quest voices for levels %s are their own download: \"%s\", from wherever you got Lore Forever."],
    span, needed[2].title)
end

-- What a free download really has, for the quiet voice button (VoiceOffer.lua, LOR-1348). The English narrator in use,
-- when the player reads in English: nil for a language or edition whose downloads the add-on's data doesn't list, and
-- for narration off. ns.DB.livePacks (lore.voicepack.live_voice_packs) is the English packs out on the Downloads page.
local function offerVoice()
  local db = ns.DB or {}
  if (ns.lang and ns.lang.edition) or not sameLanguage(readingLocale(), "enUS") or type(db.livePacks) ~= "table" then
    return nil
  end
  local voice = Voice.Current()
  if voice == "none" then return nil end
  return Voice.KeyOf(voice == AUTO and DEFAULT_PACK or voice)
end

-- A pack that's out and isn't in the add-on list (one that's there but off or too new isn't a missing download).
local function toDownload(folder) return ns.DB.livePacks[folder] and not ns.Packs.Get(folder) end

-- Whether a download has this story (an entry's key) in the narrator's voice, and no voice in use has it.
-- ns.DB.clipPack names the optional pack each story's recording is in.
function Voice.StoryDownload(key)
  local voice = offerVoice()
  if not (voice and type(key) == "string") or key:find("#", 1, true) then return false end
  local suffix = ns.DB.clipPack and ns.DB.clipPack[key]
  if not suffix then return false end
  if not Voice.ready then Voice.Refresh() end
  if Voice.provided[key] then return false end
  return toDownload(voice .. "_" .. suffix) and true or false
end

-- Whether a download has this quest page (kind) in the narrator's voice, for a quest of this level (the game's), its
-- recording made from these words (text, the quest window's own when left out). A page Forever rewrote has none, so
-- the button never promises a voice that wouldn't play.
function Voice.QuestDownload(qid, kind, level, text)
  local voice, part = offerVoice(), QUEST_PART[kind]
  local db = ns.DB or {}
  local rec = db.questVoice and db.questVoice[qid]
  level = tonumber(level)
  if not (voice and part and rec and level and type(db.questBands) == "table") or not gameInEnglish() then return false end
  local fps = rec[part]
  if type(fps) ~= "string" or fps == "" then return false end
  local pack
  for _, band in ipairs(db.questBands) do
    if level >= band.from and level <= band.to then pack = band.voices and band.voices[voice] break end
  end
  if not (pack and toDownload(pack.pack)) then return false end
  if text == nil then
    local f = _G[QUEST_TEXT[kind]]
    local ok, words = false, nil
    if f then ok, words = pcall(f) end
    text = ok and words or nil
  end
  if type(text) ~= "string" or not text:find("%S") then return false end
  for _, fp in ipairs(Voice.QuestFingerprints(text)) do
    if (" " .. fps .. " "):find(" " .. fp .. " ", 1, true) then return true end
  end
  return false
end

function Voice.QuestPackHint(level)
  local narrator, giver = narratorPackHint(level), giverPackHint(level)
  if narrator and giver then return narrator .. "\n" .. giver end
  return narrator or giver
end

-- The quest window closed (accepted, turned in or closed): its page plays on to its end (LOR-667: three players asked;
-- closing cut the quest giver off mid-sentence, so picking up quests in a row heard none of them through). Stop and the
-- player's X still stop it. The next time the window opens its pages play again (Voice.openPages).
-- QUEST_FINISHED: the window may be closing (Core checks a moment later: Voice.OnQuestClosed or Voice.OnQuestStillOpen).
function Voice.OnQuestFinishing()
  Voice.closing = true
end

-- It wasn't closing (QUEST_FINISHED between two pages): a page whose greeting ended meanwhile gets its turn now.
function Voice.OnQuestStillOpen()
  Voice.closing = nil
  local waiting = Voice.greetToken
  if not (waiting and waiting.due) then return end
  Voice.greetToken = nil
  if Voice.questKind == waiting.kind then Voice.OnQuestFrame(waiting.kind, Voice.questRecorded, true) end
end

function Voice.OnQuestClosed()
  Voice.closing = nil
  closePages(QUEST_PREFIX)
  local kind, kept, qid = Voice.questKind, Voice.questKept, Voice.questOpen
  Voice.questKind, Voice.questRecorded, Voice.questKept, Voice.questOpen = nil, nil, nil, nil
  local UI = ns.UI
  -- Its page was still waiting out the NPC's greeting: kept if taken (keepWaiting).
  local waiting = Voice.greetToken
  Voice.greetToken = nil
  if UI and waiting and waiting.qid == qid and waiting.kind == kind then keepWaiting(waiting, kept) end
  -- A new quest's offer that came by itself, closed without Accept (Decline, Escape, walking away): you didn't take it.
  -- Playing, it stops; waiting, it leaves at its turn (UI's turnCheck). After Accept, or with the quest in your log (a
  -- chain that accepts by itself), it's taken: it plays on, and leaves only if you abandon it. A hand-in is never
  -- judged declined (the Architect, 11/11): it plays on whatever closed its window.
  if not (UI and qid and kind == "detail") then return end
  local line = UI.QueuedLine(QUEST_PREFIX .. qid .. ":detail")
  if not line then return end
  local state = Voice.QuestState(qid)
  if kept or state ~= "gone" then   -- (nil, the client can't say: taken)
    line.taken = true
    if kept then line.accepted = true end
    if state == "log" or state == "done" then line.inLog = true end   -- (done at once counts as in the log: abandoning it says so)
  else
    line.declined = true
    if UI.speaking and UI.playingId == line.id then UI.DropCurrent(L["you declined it"]) end
  end
end

-- Where quest qid stands for you: "done" (turned in, or its objectives done), "log" (in your quest log), "gone", or
-- nil when the client can't say (no quest-log function, or an answer it hides): then a line plays and an offer isn't
-- judged declined (the mild side: the Architect, #3600).
function Voice.QuestState(qid)
  local QL = _G.C_QuestLog
  local function ask(f, ...)   -- its answer, and whether there was one to read
    if type(f) ~= "function" then return nil, false end
    local ok, v = pcall(f, ...)
    if not ok then return nil, false end
    if v == nil then return nil, true end   -- an answer: not there (not in your log); only a hidden one can't say
    if not ns.Context.Usable(v) then return nil, false end
    return v, true
  end
  if ask(QL and QL.IsQuestFlaggedCompleted, qid) == true or ask(_G.IsQuestFlaggedCompleted, qid) == true then
    return "done"
  end
  local idx, answered = ask(QL and QL.GetLogIndexForQuestID, qid)
  if not (type(idx) == "number" and idx > 0) then
    local idx2, answered2 = ask(_G.GetQuestLogIndexByID, qid)
    idx, answered = idx2, answered or answered2
  end
  if type(idx) ~= "number" or idx <= 0 then return answered and "gone" or nil end
  if ask(QL and QL.IsComplete, qid) == true then return "done" end
  return "log"
end


-- Books, letters and plaques (LOR-49, LOR-1542): each recorded page opened or turned to joins the narration queue in
-- visited order (quests -> book pages -> zone lore), never cutting off what plays; closing the book leaves the reading
-- and all queued pages in the player. Like quest dialogue, a page plays once each time the book opens (pageFresh), one
-- this character has heard doesn't play again by itself while "Skip what you've heard" is on, and nothing cuts off
-- something you started. The book's pill (Hooks.BookFrame) plays the page on demand (Voice.ReadBookPage(true)) and
-- puts the book in the playlist (UI.DoQueueBook).
local BOOK_PREFIX = "booktext:"
local BOOK_MOST_PAGES = 40   -- the longest book recorded has 19

local function isBookText(id) return type(id) == "string" and id:sub(1, #BOOK_PREFIX) == BOOK_PREFIX end
Voice.IsBookText = isBookText

-- A page's words without its markup (some books are HTML).
local function bookWords(text)
  return (text:gsub("<[^>]+>", " "):gsub("&nbsp;", " "):gsub("&amp;", "&"):gsub("%s+", " "):match("^%s*(.-)%s*$"))
end

local function bookPage()
  local function get(fn)
    local f = _G[fn]
    if not f then return nil end
    local ok, v = pcall(f)
    return ok and v or nil
  end
  local title, text, page = get("ItemTextGetItem"), get("ItemTextGetText"), get("ItemTextGetPage")
  if type(text) ~= "string" then return nil end
  text = bookWords(text)
  if not text:find("%S") then return nil end
  title = type(title) == "string" and title ~= "" and title or L["Book"]
  local id = BOOK_PREFIX .. ns.Engine.lower(title) .. "#" .. tostring(tonumber(page) or 1)
  return id, title, text
end

-- The recording of the page on screen (its page id), or nil when no voice recorded it: the book's button shows only for
-- a page that can play.
function Voice.BookPageClip()
  local id = bookPage()
  return id and Voice.HasAudio(id) and id or nil
end

-- Whether a recording of the page on screen reads the words on it (ns.DB.bookWords, lore.books.fingerprints): whether or
-- not its voice pack is installed here. Then the page's Contribute button has nothing to ask for (Capture.BookLine).
function Voice.BookPageRecorded()
  local id, _, text = bookPage()
  local words = id and ns.DB and ns.DB.bookWords and ns.DB.bookWords[id]
  return words ~= nil and djb2((text:lower():gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))) == words
end

-- The book on screen as the playlist takes it, or nil when no voice recorded any of it: { id, title, page ids' stem,
-- pages = its recorded page numbers, in order }.
function Voice.OpenBook()
  local id, title = bookPage()
  local stem = id and id:match("^(.*)#%d+$")
  if not stem then return nil end
  local pages = {}
  for n = 1, BOOK_MOST_PAGES do
    if Voice.HasAudio(stem .. "#" .. n) then pages[#pages + 1] = n end
  end
  if #pages == 0 then return nil end
  return { id = "book:" .. stem:sub(#BOOK_PREFIX + 1), title = title, stem = stem, pages = pages }
end

-- What page `page` of a book says, as far as you've seen it (the game only gives the page on screen): "" before that.
function Voice.BookPageText(title, page)
  local books = LoreForeverDB and LoreForeverDB.texts and LoreForeverDB.texts.books
  local kept = type(books) == "table" and type(books[ns.Log.ScrubName(title)]) == "table"
    and books[ns.Log.ScrubName(title)][page]
  if type(kept) ~= "string" then return "" end
  return bookWords(ns.Capture.Personal(kept))
end

-- A page is showing. byHand: the book's button (plays even if heard, stops it if it's this page).
function Voice.ReadBookPage(byHand)
  local UI = ns.UI
  if not (UI and UI.frame) then return end
  Voice.bookOpen = true
  if Voice.IsMuted() or (not byHand and (S().readBooks == false or Voice.OnDemand())) then return end
  local id, title, text = bookPage()
  if not id then return end
  if byHand and UI.speaking and (UI.playingId == id or UI.playingKey == id) then return UI.StopAll(true) end   -- (or from the playlist)
  local stem = id:match("^booktext:(.-)#%d+$")
  if not byHand and (UI.playingId == id or UI.playingKey == id or UI.QueuedLine(id)
      or (stem and UI.QueuedLine("book:" .. stem))) then
    return
  end
  if not Voice.HasAudio(id) or (not byHand and not pageFresh(id)) then
    return
  end
  Voice.openPages[id] = true
  local target = { id = id, key = id, label = title, text = text }
  if byHand then
    UI.ListenTo(target)
    if UI.speaking and UI.playingId == id then Voice.MarkHeard(id) end
    return
  end
  -- By itself it joins the queue (LOR-1388, LOR-1542): after quests and earlier book pages, ahead of zone lore; never
  -- cuts off what plays. Revisiting a queued or playing page adds no duplicate.
  local line = { id = id, key = id, label = title, how = "book", target = target }
  if UI.TakePlace(line) then return end   -- (a letter whose item story waits or plays: the reading takes its row)
  if UI.PlaylistIndex(id) then return end
  UI.Admit(line)   -- (over a page you played by hand it waits: a turn never cuts a voice)
end

-- The book closed: keep its current reading and all queued pages in the player, and never restart if stopped.
function Voice.OnBookClosed()
  Voice.bookOpen = nil
  closePages(BOOK_PREFIX)
end

-- Third-party Spoken and quest-voice compatibility lives in SpokenCompat.lua (loaded immediately after Voice.lua).

-- /lore autoplay toggles arrival narration and clears on-demand mode when enabling it.
-- Direct quest dialogue keeps its separate opt-in. Returns the new arrival state.
function Voice.ToggleAutoplay()
  local s = S()
  local on = s.autoZone == false or Voice.OnDemand()
  s.autoZone = on
  if on and Voice.OnDemand() then Voice.SetOnDemand(false) end
  if not on then Voice.autoToken = nil end   -- (what waits in the queue leaves at its turn: Voice.LineCheck)
  local p = ns.Options and ns.Options.panel
  for _, cb in ipairs(p and p.checks or {}) do
    if cb.key == "autoZone" then cb:SetChecked(on) end
  end
  if Voice.RefreshWaitingUI then Voice.RefreshWaitingUI() end
  local tab = p and p.tabFrames and p.tabFrames.audio
  if tab and tab.sf and tab.sf.IsShown and tab.sf:IsShown() and tab.layout then
    local w = tab.sf.GetWidth and tonumber(tab.sf:GetWidth())
    tab.layout(w and w > 0 and w or 580)
  end
  return on
end

-- Narration: only when I press Play, on or off. Turning it on cancels an arrival waiting to play and stops whatever
-- started by itself; something you started plays on. Returns the new state.
function Voice.SetOnDemand(on)
  S().onDemand = on and true or false
  if on then
    Voice.autoToken = nil
    Voice.foundOnFlight = {}
    local UI = ns.UI
    if UI and UI.pl then
      local solo = UI.pl.heldSolo
      if solo and (solo.byItself or solo.started == "auto") then
        UI.pl.heldSolo = nil
        if UI.pl.state == "held" and not UI.pl.items[UI.pl.pos] then UI.pl.heldFrom = nil end
      end
      if autoPlayingNow() then
        Voice.autoStarted = nil
        UI.StopAll()
      elseif UI.pl.state == "held" and not UI.pl.heldSolo then
        local cur = UI.pl.items[UI.pl.pos]
        while cur and (cur.byItself or cur.flight) and not cur.kept do
          UI.LeaveQueue(cur, L["turned off"], true)
          cur = UI.pl.items[UI.pl.pos]
        end
      elseif UI.pl.gate and UI.pl.state == "waiting" and not UI.speaking then
        UI.Kick()
      end
      if UI.pl.state == "held" and not UI.pl.heldSolo and not UI.pl.items[UI.pl.pos] then
        UI.pl.state, UI.pl.heldFrom = "paused", nil
        UI.UpdateListen()
      end
    end
  end
  local p = ns.Options and ns.Options.panel
  for _, cb in ipairs(p and p.checks or {}) do
    if cb.key == "onDemand" then cb:SetChecked(S().onDemand) end
  end
  Voice.RefreshWaitingUI()
  return S().onDemand
end
