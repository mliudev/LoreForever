-- Compatibility bridge for Spoken and other third-party quest/zone voice add-ons.
-- Separated from Voice.lua so Spoken timing/grace tracking, per-module detection, and other-voice
-- yielding rules remain isolated from core narration playback.

local _, ns = ...
local Voice = ns.Voice
local L = ns.L

local function S() return (LoreForeverDB and LoreForeverDB.settings) or {} end
local function say(msg) return Voice._say and Voice._say(msg) end
local function now() return Voice._now and Voice._now() or (GetTime and GetTime() or 0) end
local function talking() return Voice._talking and Voice._talking() or false end
local function turnGap() return Voice._TURN_GAP or 1.5 end
local function touchStrip()
  if ns.Strip and ns.Strip.Touch then ns.Strip.Touch() end
end

-- Whether a loaded add-on's folder name, in lower case, passes match.
local function addOnLoaded(match)
  local C = _G.C_AddOns
  local count = (C and C.GetNumAddOns) or _G.GetNumAddOns
  local info = (C and C.GetAddOnInfo) or _G.GetAddOnInfo
  local loaded = (C and C.IsAddOnLoaded) or _G.IsAddOnLoaded
  if not (count and info and loaded) then return false end
  local okN, n = pcall(count)
  for i = 1, (okN and n) or 0 do
    local ok, name = pcall(info, i)
    if ok and type(name) == "string" and match(name:lower()) then
      local okL, isLoaded = pcall(loaded, name)
      if okL and isLoaded then return true end
    end
  end
  return false
end

local function addOnEnableState(name)
  local who = _G.UnitName and _G.UnitName("player") or nil
  if type(who) ~= "string" or who == "" or who == _G.UNKNOWNOBJECT then who = nil end
  local C = _G.C_AddOns
  if C and C.GetAddOnEnableState then
    local ok, st = pcall(C.GetAddOnEnableState, name, who)
    if ok and type(st) == "number" then return st > 0 end
  elseif _G.GetAddOnEnableState then
    local ok, st = pcall(_G.GetAddOnEnableState, who, name)
    if ok and type(st) == "number" then return st > 0 end
  end
  return nil
end

-- Spoken's modules cover different text. Only its zone module competes with arrival lore; quest-only Spoken
-- must leave Lore Forever's own stories playing. Books are left to its book module quietly.
-- Its folders by both names: SpokenZones/SpokenBooks/SpokenQuest before its split, Spoken_Places/Spoken_Readables/
-- Spoken_Quests after (rusty-key/spoken-wow, late October). Missing the new names, Lore Forever talked over it (LOR-1223).
local function spokenZones(name) return name:find("^spoken_?zone") or name:find("^spoken_?places") end
local function spokenBooks(name) return name:find("^spoken_?book") or name:find("^spoken_?readables") or name:find("^spoken_?writings") end
local function spokenBosses(name) return name:find("^spoken_?boss") end
local function spokenQuests(name) return name:find("^spoken_?quest") end

-- Read-only per-module Spoken detection (quests, places, readables, bosses, and core). Uses IsAddOnLoaded and
-- GetAddOnEnableState / GetAddOnInfo so quest-only or places-only installs are reported honestly without mutating DB.
function Voice.SpokenModules()
  local mod = {
    quests = { installed = false, enabled = false, loaded = false },
    places = { installed = false, enabled = false, loaded = false },
    readables = { installed = false, enabled = false, loaded = false },
    bosses = { installed = false, enabled = false, loaded = false },
    core = { installed = false, enabled = false, loaded = false },
  }
  local C = _G.C_AddOns
  local count = (C and C.GetNumAddOns) or _G.GetNumAddOns
  local info = (C and C.GetAddOnInfo) or _G.GetAddOnInfo
  local loaded = (C and C.IsAddOnLoaded) or _G.IsAddOnLoaded
  if not (count and info and loaded) then return mod end
  local okN, n = pcall(count)
  for i = 1, (okN and n) or 0 do
    local ok, name, _, _, loadable, reason = pcall(info, i)
    if ok and type(name) == "string" then
      local low = name:lower()
      local slot
      if spokenQuests(low) then slot = mod.quests
      elseif spokenZones(low) then slot = mod.places
      elseif spokenBooks(low) then slot = mod.readables
      elseif spokenBosses(low) then slot = mod.bosses
      elseif low == "spoken" then slot = mod.core
      end
      if slot then
        local okL, isLoaded = pcall(loaded, name)
        local isL = (okL and isLoaded) and true or false
        local en = addOnEnableState(name)
        if en == nil then en = (reason ~= "DISABLED") and (loadable == true or reason == "DEMAND_LOADED" or isL) end
        slot.installed = true
        slot.loaded = slot.loaded or isL
        slot.enabled = slot.enabled or en or isL
        slot.loadable = slot.loadable or ((loadable ~= false or reason == "DEMAND_LOADED") and reason ~= "DISABLED" and reason ~= "DEP_DISABLED") or isL
        slot.name = slot.name or name
      end
    end
  end
  return mod
end

local SPOKEN_DISPATCH_GRACE = 0.8
Voice.spokenGraceUntil = 0

local function spokenTable()
  local s = _G.Spoken
  if type(s) ~= "table" or type(s.IsCompatible) ~= "function" then return nil end
  local ok, compat = pcall(s.IsCompatible, s, 1)
  if not (ok and compat == true) then return nil end
  if type(s.IsPlaying) ~= "function" or type(s.GetQueueSize) ~= "function"
    or type(s.IsPaused) ~= "function" or type(s.RegisterCallback) ~= "function" then
    return nil
  end
  return s
end

local function spokenPartOn(part)
  local sp = spokenTable()
  if not sp or type(sp.IsPartOn) ~= "function" then return nil end
  local ok, on = pcall(sp.IsPartOn, sp, part)
  if ok and type(on) == "boolean" then return on end
  return nil
end

local function spokenSourceActive(part)
  local sp = spokenTable()
  if not sp or type(sp.GetSource) ~= "function" then return false end
  local ok, src = pcall(sp.GetSource, sp, part)
  if not (ok and src ~= nil) then return false end
  if type(src) == "table" and (src.enabled == false or src.active == false or src.loaded == false) then
    return false
  end
  if part == "quests" or part == "gossip" then
    local mod = Voice.SpokenModules()
    local q, c = mod.quests, mod.core
    if (q and q.installed and not q.loaded and (not q.enabled or q.loadable == false))
        or (c and c.installed and not c.loaded and (not c.enabled or c.loadable == false)) then
      return false
    end
  end
  return spokenPartOn(part) ~= false
end

function Voice.SpokenTimingAvailable()
  return spokenTable() ~= nil
end

function Voice.SpokenSpeaking()
  local sp = spokenTable()
  if not sp then return false end
  local okPaused, paused = pcall(sp.IsPaused, sp)
  if okPaused and paused == true then return false end
  local okP, playing = pcall(sp.IsPlaying, sp)
  if okP and playing == true then return true end
  local okSz, size = pcall(sp.GetQueueSize, sp)
  if not (okSz and type(size) == "number" and size > 0) then return false end
  if type(sp.GetNowPlaying) == "function" then
    local okNow, cur = pcall(sp.GetNowPlaying, sp)
    return okNow and cur ~= nil
  end
  return false
end

function Voice.InSpokenGrace()
  return (Voice.spokenGraceToken ~= nil or Voice.spokenSawNpcWindow ~= nil)
    and now() < (Voice.spokenGraceUntil or 0)
end

-- Single source of truth for whether a third-party voice add-on (Spoken or a legacy/non-API-v1 quest voice
-- add-on) is currently speaking or inside post-NPC-window dispatch grace.
function Voice.OtherVoiceBusy()
  if Voice.SpokenSpeaking() or Voice.InSpokenGrace() then return true end
  if (not Voice.SpokenTimingAvailable() or Voice.otherVoice ~= "Spoken Quests")
    and Voice.otherVoice and talking() then
    return true
  end
  return false
end

function Voice.RefreshWaitingUI()
  local p = ns.Options and ns.Options.panel
  if p and p.Waiting then p.Waiting() end
end

local function spokenQuestsActive()
  if addOnLoaded(spokenQuests) and spokenPartOn("quests") ~= false then return true end
  if Voice.SpokenTimingAvailable() then return spokenSourceActive("quests") end
  return Voice.otherVoice == "Spoken Quests"
end

local function spokenGossipActive()
  if not Voice.SpokenTimingAvailable() then return Voice.otherVoice == "Spoken Quests" end
  if (addOnLoaded(spokenQuests) or spokenSourceActive("gossip")) and spokenPartOn("gossip") == true then
    return true
  end
  return spokenSourceActive("gossip") or false
end

function Voice.SpokenAnyActive(kind)
  if kind == "quests" then return spokenQuestsActive() end
  if kind == "gossip" then return spokenGossipActive() end
  if kind == "talking" then
    local q = _G.QuestFrame and _G.QuestFrame.IsShown and _G.QuestFrame:IsShown()
    local g = _G.GossipFrame and _G.GossipFrame.IsShown and _G.GossipFrame:IsShown()
    return (q and spokenQuestsActive()) or (g and spokenGossipActive()) or false
  end
  return spokenQuestsActive() or spokenGossipActive()
end

function Voice.StartSpokenDispatchGrace()
  Voice.spokenGraceUntil = math.max(Voice.spokenGraceUntil or 0, now() + SPOKEN_DISPATCH_GRACE)
  local gToken = {}
  Voice.spokenGraceToken = gToken
  touchStrip()
  if not (C_Timer and C_Timer.After) then return end
  C_Timer.After(math.max(0, Voice.spokenGraceUntil - now()) + 0.05, function()
    if Voice.spokenGraceToken ~= gToken or Voice.shuttingDown then return end
    Voice.spokenGraceToken, Voice.spokenGraceUntil = nil, 0
    touchStrip()
    if not talking() and not Voice.SpokenSpeaking() then
      if ns.UI then
        ns.UI.Release("spoken")
        ns.UI.Kick()
      end
      Voice.RefreshWaitingUI()
    end
  end)
end

local function scheduleSpokenRelease()
  if Voice.shuttingDown or talking() or Voice.SpokenSpeaking() or Voice.InSpokenGrace() then return end
  Voice.spokenGraceToken, Voice.spokenGraceUntil = nil, 0
  local rToken = {}
  Voice.spokenReleaseToken = rToken
  local function releaseNow()
    if Voice.spokenReleaseToken ~= rToken or Voice.shuttingDown then return end
    Voice.spokenReleaseToken = nil
    if talking() or Voice.SpokenSpeaking() or Voice.InSpokenGrace() then return end
    if ns.UI then
      ns.UI.Release("spoken")
      ns.UI.Kick()
    end
    touchStrip()
    Voice.RefreshWaitingUI()
  end
  if C_Timer and C_Timer.After then
    C_Timer.After(turnGap(), releaseNow)
  else
    releaseNow()
  end
end

function Voice.HookSpoken()
  local sp = spokenTable()
  if not sp or Voice.hookedSpoken == sp then return end
  Voice.hookedSpoken = sp
  pcall(sp.RegisterCallback, sp, "CLIP_STARTED", function()
    if Voice.shuttingDown then return end
    Voice.spokenReleaseToken = nil
    if ns.UI and ns.UI.frame and Voice.AutoPlayingNow() then
      ns.UI.Hold("spoken", true)
      Voice.autoStarted = nil
    end
    touchStrip()
    Voice.RefreshWaitingUI()
  end)
  pcall(sp.RegisterCallback, sp, "CLIP_STOPPED", function()
    if Voice.shuttingDown then return end
    touchStrip()
    Voice.RefreshWaitingUI()
  end)
  local function onSpokenDrain()
    if Voice.shuttingDown then return end
    touchStrip()
    Voice.RefreshWaitingUI()
    if not Voice.SpokenSpeaking() then scheduleSpokenRelease() end
  end
  pcall(sp.RegisterCallback, sp, "QUEUE_EMPTY", onSpokenDrain)
  pcall(sp.RegisterCallback, sp, "AUDIO_CHANGED", onSpokenDrain)
  pcall(sp.RegisterCallback, sp, "PART_SWITCHED", function()
    if Voice.shuttingDown then return end
    Voice.otherVoice = Voice.FindOtherVoice()
    if spokenPartOn("quests") == false and not Voice.SpokenSpeaking() and not talking() then
      Voice.spokenGraceToken, Voice.spokenGraceUntil, Voice.spokenReleaseToken = nil, 0, nil
      if ns.UI then
        ns.UI.Release("spoken")
        ns.UI.Kick()
      end
    end
    touchStrip()
    Voice.RefreshWaitingUI()
  end)
end

function Voice.SpokenWaiting()
  if Voice.OnDemand() then return false end
  local UI = ns.UI
  local pl = UI and UI.pl
  if not pl then return false end
  if pl.holds and pl.holds.spoken ~= nil then
    if pl.state == "held" then
      local cur = pl.items and pl.items[pl.pos]
      return (pl.heldSolo ~= nil and (pl.heldSolo.byItself == true or pl.heldSolo.started == "auto"))
        or (cur ~= nil and (cur.byItself == true or cur.flight == true) and not cur.kept)
    end
    return false
  end
  local cur = pl.items and pl.items[pl.pos]
  if cur and (cur.byItself or cur.flight) and not cur.kept and pl.gate and pl.state == "waiting" then
    return Voice.SpokenSpeaking() or Voice.InSpokenGrace() or (talking() and Voice.SpokenAnyActive("talking"))
  end
  return false
end

local function currentOtherVoice(timing)
  if Voice.otherVoice == "Spoken Quests" and timing then
    return Voice.FindOtherVoice()
  end
  return Voice.otherVoice or Voice.FindOtherVoice()
end

function Voice.SpokenStatus()
  local mod = Voice.SpokenModules()
  local timing = Voice.SpokenTimingAvailable()
  local questsPartOn = spokenPartOn("quests")
  local questsActive = ((mod.quests and mod.quests.loaded) and questsPartOn ~= false)
    or (timing and spokenSourceActive("quests"))
    or false
  local speaking = Voice.SpokenSpeaking()
  local waiting = questsActive and (not Voice.OnDemand()) and Voice.SpokenWaiting()
  local other = currentOtherVoice(timing)
  local state
  if not questsActive then
    state = "off"
  elseif not timing then
    state = "unknown"
  elseif waiting then
    state = "waiting"
  else
    state = "detected"
  end
  return {
    state = state,
    modules = {
      quests = questsActive,
      places = mod.places and mod.places.loaded or false,
      readables = mod.readables and mod.readables.loaded or false,
      bosses = mod.bosses and mod.bosses.loaded or false,
      core = mod.core and mod.core.loaded or false,
    },
    timingAvailable = timing,
    spokenPlaying = speaking,
    hasWaitingStory = waiting,
    otherVoice = other,
  }
end

function Voice.CheckSpoken()
  local s = S()
  if not s.spokenBooks and addOnLoaded(spokenBooks) then
    s.readBooks, s.spokenBooks = false, true
  end
  if s.spokenZonesChecked or not addOnLoaded(spokenZones) then return end
  s.spokenZonesChecked = true
  if s.autoZone == false then return end
  s.autoZone = false
  say(L["Spoken Zones is running, so Lore Forever's stories won't play automatically as you arrive. Type /lore autoplay (or use Options) to turn that back on."])
end

-- Other add-ons that voice quest dialogue (LOR-182), by the core folder their Forever builds install (their voice packs
-- depend on it). folders: lower case, any one loaded counts; books: it reads books aloud too. None plays on arrival.
local QUEST_VOICES = {
  { id = "spokenquest", title = "Spoken Quests", match = spokenQuests },
  { id = "forevervo", title = "Forever Voiceover", folders = { forevervo = true } },
  { id = "chronicle", title = "Chronicle", folders = { foreverchronicle = true }, books = true },
  { id = "speakstone", title = "SpeakStone Forever", folders = { speakstone_forever_main = true }, books = true },
  -- VoiceOver Forever and the original VoiceOver share this folder.
  { id = "voiceover", title = "VoiceOver", folders = { ai_voiceover = true } },
  { id = "voiceovercontinued", title = "VoiceOver Continued",
    folders = { voiceover_continued = true, ai_voiceover_continued = true } },
  { id = "chatty", title = "Chatty Little NPC", folders = { chattylittlenpc = true }, books = true },
  -- (LOR-1408: ForeverDubbed's folder from its CurseForge page; Forever TTS's from its download's name, ForeverTTS-*.zip)
  { id = "foreverdubbed", title = "ForeverDubbed", folders = { foreverdubbed = true } },
  { id = "forevertts", title = "Forever TTS", folders = { forevertts = true } },
}

-- Another add-on that reads quest givers or what they say aloud is loaded (any of QUEST_VOICES, or Spoken's quests
-- source): its title, found at login (Voice.Init) and refreshed on Spoken part changes, else nil.
function Voice.FindOtherVoice()
  for _, v in ipairs(QUEST_VOICES) do
    if addOnLoaded(function(name) return v.match and v.match(name) or v.folders and v.folders[name] end) then
      if v.id ~= "spokenquest" or spokenPartOn("quests") ~= false then
        return v.title
      end
    end
  end
  if Voice.SpokenTimingAvailable() and spokenSourceActive("quests") then
    return "Spoken Quests"
  end
end

-- Honest, read-only UI helper for Settings > Audio > Quest dialogue (called only by Options.lua). Reports Spoken
-- quest/place/readable modules separately and shows the real effective quest-dialogue state without altering gameplay
-- routing or faking LOR-1549 live playback timing.
function Voice.QuestDialogueStatus()
  local mod = Voice.SpokenModules()
  local timing = type(Voice.SpokenTimingAvailable) == "function" and Voice.SpokenTimingAvailable() and true or false
  local questsPartOn = spokenPartOn("quests")
  local spokenQuest = ((mod.quests and mod.quests.loaded) and questsPartOn ~= false)
    or (timing and spokenSourceActive("quests"))
    or false
  local other = currentOtherVoice(timing)
  local manual = Voice.OnDemand()
  local qd = Voice.QuestDialogue()
  local waiting = spokenQuest and timing and not manual and type(Voice.SpokenWaiting) == "function"
    and Voice.SpokenWaiting() and true or false
  local extraModules = {}
  if mod.places and mod.places.loaded then extraModules[#extraModules + 1] = L["Spoken Places"] end
  if mod.readables and mod.readables.loaded then extraModules[#extraModules + 1] = L["Spoken Readables"] end

  local effective = (not manual) and (not other) and qd
  local blockedReason
  if other then
    blockedReason = string.format(L["Off while %s is in use."], other)
  elseif manual then
    blockedReason = L["Available with Automatic playback."]
  end

  if waiting then
    return {
      state = "waiting",
      tone = "warm",
      title = L["Waiting for Spoken"],
      copy = L["One Lore Forever story is queued to play when Spoken finishes."],
      blockedReason = blockedReason,
      effective = false,
      spokenQuest = spokenQuest,
      other = other,
      modules = mod,
    }
  elseif spokenQuest and timing then
    return {
      state = "detected",
      tone = "teal",
      title = (mod.quests and mod.quests.loaded) and L["Spoken Quests reads quests"] or L["Spoken reads quests"],
      copy = manual and L["Lore Forever stories play when you press Play."]
        or L["Lore Forever stories follow your Playback setting."],
      blockedReason = blockedReason,
      effective = false,
      spokenQuest = true,
      other = other,
      modules = mod,
    }
  elseif spokenQuest then
    local parts = { L["Automatic Lore Forever quest voices yield to Spoken; live playback timing is unavailable."] }
    if mod.places and mod.places.loaded then
      parts[#parts + 1] = L["Spoken Places is also active for zone stories."]
    elseif manual then
      parts[#parts + 1] = L["Lore Forever stories play when you press Play."]
    else
      parts[#parts + 1] = L["Lore Forever stories follow your Playback setting."]
    end
    return {
      state = "unknown",
      tone = "warm",
      title = (mod.quests and mod.quests.loaded) and L["Spoken Quests detected"] or L["Spoken detected"],
      copy = table.concat(parts, " "),
      blockedReason = blockedReason,
      effective = false,
      spokenQuest = true,
      other = other,
      modules = mod,
    }
  elseif #extraModules > 0 then
    local modsText = table.concat(extraModules, ", ")
    local copy
    if other then
      copy = manual
        and string.format(L["Spoken Quests is not detected (%s active). Lore Forever stories play when you press Play."], modsText)
        or string.format(L["Spoken Quests is not detected (%s active). Quest dialogue currently yields while %s is active."], modsText, other)
    else
      copy = effective
        and string.format(L["%s is active, and Lore Forever reads quest dialogue."], modsText)
        or manual and string.format(L["%s is active. Quest dialogue uses your setting when Automatic playback is on."], modsText)
        or string.format(L["%s is active, and Lore Forever quest dialogue is off."], modsText)
    end
    return {
      state = "module",
      tone = "neutral",
      title = string.format(L["%s detected"], modsText),
      copy = copy,
      blockedReason = blockedReason,
      effective = effective,
      spokenQuest = false,
      other = other,
      modules = mod,
    }
  elseif other then
    return {
      state = "other",
      tone = "teal",
      title = string.format(L["%s reads quests"], other),
      copy = manual and L["Lore Forever stories play when you press Play."]
        or L["Automatic Lore Forever quest voices yield while it is running. Lore Forever stories follow your Playback setting."],
      blockedReason = blockedReason,
      effective = false,
      spokenQuest = false,
      other = other,
      modules = mod,
    }
  end

  local copy
  local coreDisabled = mod.core and mod.core.installed and not mod.core.enabled
  if mod.quests and mod.quests.installed and not mod.quests.loaded and (not mod.quests.enabled or coreDisabled) then
    copy = effective and L["Spoken Quests is disabled in AddOns; Lore Forever reads quest dialogue automatically."]
      or manual and L["Spoken Quests is disabled in AddOns; quest dialogue uses your setting when Automatic playback is on."]
      or L["Spoken Quests is disabled in AddOns, and Lore Forever quest dialogue is off."]
  elseif manual then
    copy = qd and L["Lore Forever quest voices wait until Automatic playback is on. Press Play on a quest window to hear it."]
      or L["Quest dialogue is off. Press Play on a quest window to hear it."]
  elseif qd then
    copy = L["Lore Forever reads quest dialogue automatically."]
  else
    copy = L["Lore Forever quest dialogue is off. Press Play on a quest window to hear it."]
  end
  return {
    state = "off",
    tone = "neutral",
    title = L["Spoken Quests not detected"],
    copy = copy,
    blockedReason = blockedReason,
    effective = effective,
    spokenQuest = false,
    other = nil,
    modules = mod,
  }
end

function Voice.SyncSpoken()
  if not Voice.SpokenTimingAvailable() then return end
  Voice.HookSpoken()
  if not Voice.otherVoice or Voice.otherVoice == "Spoken Quests" then
    Voice.otherVoice = Voice.FindOtherVoice()
  end
end

-- A quest giver's or a gossip window opened while another add-on reads them aloud (Voice.otherVoice), whatever
-- Lore Forever's own switch says (LOR-1408): what started by itself makes way, and an arrival story waits for Spoken
-- or the window to finish. What the player started plays on.
function Voice.OnOtherVoice(sourceKind)
  Voice.SyncSpoken()
  local gossipActive = sourceKind == "gossip" and Voice.SpokenTimingAvailable()
    and (addOnLoaded(spokenQuests) or spokenSourceActive("gossip")) and spokenPartOn("gossip") == true
  if not Voice.otherVoice and not gossipActive then return end
  local UI = ns.UI
  if not (UI and UI.frame) then return end
  if Voice.otherVoice == "Spoken Quests" or gossipActive then
    if Voice.SpokenTimingAvailable() then
      local part = sourceKind == "gossip" and "gossip" or "quests"
      if spokenPartOn(part) == false then return end
      Voice.spokenSawNpcWindow = part
      Voice.spokenGraceToken = nil
      Voice.spokenGraceUntil = math.max(Voice.spokenGraceUntil or 0, now() + SPOKEN_DISPATCH_GRACE)
    end
    Voice.talkToken = nil
    Voice.spokenReleaseToken = nil
    UI.Hold("spoken", true)
    Voice.autoStarted = nil
    touchStrip()
    Voice.RefreshWaitingUI()
    return
  end
  Voice.talkToken = nil
  UI.Hold("othervoice", true)
  Voice.autoStarted = nil
  touchStrip()
end

function Voice.OnSpokenLoaded()
  Voice.CheckSpoken()
  Voice.CheckQuestVoices()
  Voice.otherVoice = Voice.FindOtherVoice()
  Voice.HookSpoken()
  Voice.RefreshWaitingUI()
end

-- Players who run one of those would hear a quest page twice. The first time Lore Forever finds one loaded, it leaves
-- quest dialogue to it and says how to turn that back on; after that the player's choice in Options stands. Each
-- add-on is checked once, so one installed later gets the same. Books, if that add-on reads them, are left to it
-- without a word (as with Spoken: no book has a recording yet).
function Voice.CheckQuestVoices()
  local s = S()
  local checked = type(s.questVoicesChecked) == "table" and s.questVoicesChecked or {}
  for _, v in ipairs(QUEST_VOICES) do
    if not checked[v.id] and addOnLoaded(function(name) return v.match and v.match(name) or v.folders and v.folders[name] end) then
      if v.id ~= "spokenquest" or spokenPartOn("quests") ~= false then
        checked[v.id] = true
        s.questVoicesChecked = checked
        if v.books and s.readBooks ~= false then s.readBooks = false end
        if Voice.QuestDialogue() then
          Voice.SetQuestDialogue(false)
          say(string.format(L["%s is running, so it reads your quests and Lore Forever doesn't. To hear ours, turn %s off and tick Speak quest dialogue."], v.title, v.title))
        end
      end
    end
  end
end

-- Quest voices went on by default in LOR-1408 (Mike, 11/10: "I want to default to quest giver voices"). Every older
-- install has "off" saved, chosen or not, so they're switched on once, at the first login on this version, and the
-- first one that plays by itself says so. Not for a player whose last 30 days show it on and now off (they chose off),
-- one running another quest voice add-on, "Narration: only when I press Play", or "Game voice only". Never again after.
function Voice.SwitchQuestVoicesOnce()
  local s = S()
  if s.questDialogueOn then return end
  s.questDialogueOn = 1
  if s.questDialogue == true or s.questDialogueTouched or Voice.otherVoice or Voice.OnDemand()
    or Voice.Current() == "none" then return end
  for _, day in pairs(type(LoreForeverDB.usage) == "table" and LoreForeverDB.usage or {}) do
    if type(day) == "table" and type(day.on) == "table" and day.on.questDialogue then return end
  end
  s.questDialogue, s.questDialogueLine = true, "updated"
end
