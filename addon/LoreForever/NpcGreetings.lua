-- Total NPC Voice Replacement runtime (LOR-1838):
-- Applies idempotent MuteSoundFile/UnmuteSoundFile deltas for covered NPCSoundIDs,
-- resolves speakers (exact ns.NPC_VOICE_SET -> Giver.ModelOf + ModelRaces + deterministic
-- sub-cast hash), plays replacement greet/svc/bye clips on dedicated Voice.greetHandle,
-- debounces 0.2s window transitions, and yields to active narration, cutscenes, Spoken, and combat.

local _, ns = ...
local NG = {}
ns.NpcGreetings = NG

local CHUNK_SIZE = 200
local TRANSITION_DEBOUNCE = 0.2
local GREET_COOLDOWN_SECONDS = 9
local BYE_COOLDOWN_SECONDS = 15
local TAXI_RAPID_CLOSE_SECONDS = 2.5
local ANTI_REPEAT_CAP = 3
local GENDER = { [2] = "male", [3] = "female" }
local STANDARD_MODEL_RACES = {
  human = true,
  dwarf = true,
  nightelf = true,
  gnome = true,
  orc = true,
  troll = true,
  tauren = true,
  forsaken = true,
  highelf = true,
  goblin = true,
}
local CHILD_MODELS = {
  [124456] = "child-female-human",
  [124495] = "child-male-human",
}
local SERVICE_KINDS = {
  svc = true,
  merchant = true,
  trainer = true,
  taxi = true,
  banker = true,
  auctioneer = true,
  guildbanker = true,
  stable = true,
  binder = true,
}

local clipsByVoice = {}
local voicesByRG = {}
local indexedPack, indexedClips
local currentlyMuted = {}
local muteGen = 0
local showSeq = 0
local activeNpc
local pendingCloseToken
local lastGreet = {}
local lastBye = {}
local recentClips = {}

local function call(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, a, b, c = pcall(fn, ...)
  if ok then return a, b, c end
end

local function now()
  return (ns.Voice and ns.Voice._now and ns.Voice._now()) or (GetTime and GetTime()) or 0
end

local function settings()
  return (LoreForeverDB and LoreForeverDB.settings) or {}
end

local function mode()
  local v = settings().npcVoiceReplacement
  if v == "keep_iconic" or v == "all" then return v end
  return "off"
end
NG.Mode = mode

local function resolvePackName()
  local V = ns.Voice
  local base = (V and V.NPC_GREETINGS_PACK) or "LoreForever_Voice_NpcGreetings"
  return (V and V.InLanguage and V.InLanguage(base)) or base
end

function NG.HasPack()
  local V = ns.Voice
  if ns.lang and ns.lang.edition then return false end
  local name = resolvePackName()
  local rec = ns.Packs and ns.Packs.Get and ns.Packs.Get(name)
  if not rec then return false end
  if V and V.Unusable and V.Unusable(name) then return false end
  return true
end

local function clearIndex()
  clipsByVoice, voicesByRG, indexedPack, indexedClips = {}, {}, nil, nil
end

local function ensurePack()
  if ns.lang and ns.lang.edition then clearIndex(); return nil end
  local V = ns.Voice
  if not (V and V.Ensure) then return nil end
  local name = resolvePackName()
  local data = V.Ensure(name)
  if not (data and type(data.clips) == "table") then
    clearIndex()
    return nil
  end
  if indexedPack == name and indexedClips == data.clips then
    return data
  end
  clearIndex()
  indexedPack, indexedClips = name, data.clips
  local ext = data.ext or "mp3"
  for cid, h in pairs(data.clips) do
    if type(cid) == "string" and type(h) == "string" and h ~= "" then
      local vid, cat = cid:match("^npcvoice:([%w%-]+)#(%a+)_%d+$")
      if vid and (cat == "greet" or cat == "bye" or cat == "svc") then
        local byCat = clipsByVoice[vid]
        if not byCat then
          byCat = { greet = {}, bye = {}, svc = {} }
          clipsByVoice[vid] = byCat
        end
        local list = byCat[cat]
        list[#list + 1] = { id = cid, path = V.ClipPath(name, cid, ext) }
      end
    end
  end
  for vid, byCat in pairs(clipsByVoice) do
    for _, list in pairs(byCat) do
      table.sort(list, function(a, b) return a.id < b.id end)
    end
    local race, gender = vid:match("^([a-z]+)%-([a-z]+)")
    if race and gender and race ~= "child" then
      local rg = race .. "-" .. gender
      local rgList = voicesByRG[rg]
      if not rgList then
        rgList = {}
        voicesByRG[rg] = rgList
      end
      rgList[#rgList + 1] = vid
    end
  end
  for _, rgList in pairs(voicesByRG) do
    table.sort(rgList)
  end
  return data
end

local function hasClipsForVoice(voiceId)
  local byCat = voiceId and clipsByVoice[voiceId]
  if not byCat then return false end
  return #byCat.greet > 0 or #byCat.bye > 0 or #byCat.svc > 0
end

local function setAllowedInMode(set, m)
  if type(set) ~= "table" or not set.voice or not hasClipsForVoice(set.voice) then return false end
  if m == "all" then return true end
  if m == "keep_iconic" then return not set.iconic end
  return false
end

local function sortedNumericKeys(tbl)
  local out = {}
  for k, v in pairs(tbl) do
    if v and type(k) == "number" then out[#out + 1] = k end
  end
  table.sort(out)
  return out
end

-- Apply idempotent MuteSoundFile / UnmuteSoundFile delta (no /reload required).
function NG.ApplyMutes()
  muteGen = muteGen + 1
  local gen = muteGen
  local m = mode()
  local data = (m ~= "off") and ensurePack() or nil
  local want = {}
  if m ~= "off" and data then
    for _, set in pairs(ns.NPC_MUTE_SETS or {}) do
      if setAllowedInMode(set, m) then
        for _, fdid in ipairs(set.greet or {}) do
          if type(fdid) == "number" and fdid > 0 then want[fdid] = true end
        end
        for _, fdid in ipairs(set.bye or {}) do
          if type(fdid) == "number" and fdid > 0 then want[fdid] = true end
        end
      end
    end
  end

  local ops = {}
  for _, fdid in ipairs(sortedNumericKeys(currentlyMuted)) do
    if not want[fdid] then ops[#ops + 1] = { op = "unmute", id = fdid } end
  end
  for _, fdid in ipairs(sortedNumericKeys(want)) do
    if not currentlyMuted[fdid] then ops[#ops + 1] = { op = "mute", id = fdid } end
  end
  if #ops == 0 then return end

  local idx = 1
  local function runBatch()
    if gen ~= muteGen or (ns.Voice and ns.Voice.shuttingDown) then return end
    local stopAt = math.min(#ops, idx + CHUNK_SIZE - 1)
    for i = idx, stopAt do
      local item = ops[i]
      if item.op == "mute" then
        if _G.MuteSoundFile then pcall(_G.MuteSoundFile, item.id) end
        currentlyMuted[item.id] = true
      else
        if _G.UnmuteSoundFile then pcall(_G.UnmuteSoundFile, item.id) end
        currentlyMuted[item.id] = nil
      end
    end
    idx = stopAt + 1
    if idx <= #ops then
      if _G.C_Timer and _G.C_Timer.After then
        _G.C_Timer.After(0, runBatch)
      else
        runBatch()
      end
    end
  end
  runBatch()
end

function NG.Refresh()
  clearIndex()
  NG.ApplyMutes()
end

local function allMuted(list)
  if type(list) ~= "table" or #list == 0 then return false end
  for _, fdid in ipairs(list) do
    if not currentlyMuted[fdid] then return false end
  end
  return true
end

local function voiceRaceGender(voiceId)
  if type(voiceId) ~= "string" then return nil, nil end
  return voiceId:match("^([a-z]+)%-([a-z]+)")
end

local function modelRaceGender(fileID)
  local G, V = ns.Giver, ns.Voice
  if type(fileID) ~= "number" or fileID <= 0 or not (G and G.RaceOf and V and V.NormalizeRace) then
    return nil, nil
  end
  local rawRace, modelGender = G.RaceOf(fileID)
  return V.NormalizeRace(rawRace), modelGender
end

local function effectiveModelGender(sex, modelRace, modelGender)
  if modelRace and STANDARD_MODEL_RACES[modelRace] and modelGender then
    return modelGender
  end
  return GENDER[sex] or modelGender
end

local function isIconicRaceGender(race, gender)
  if not (race and gender) then return false end
  for _, s in pairs(ns.NPC_MUTE_SETS or {}) do
    if type(s) == "table" and s.iconic and s.voice then
      local r, g = voiceRaceGender(s.voice)
      if r == race and g == gender then return true end
    end
  end
  return false
end

local function setMatchesUnit(set, sex, fileID)
  local setRace, setGender = voiceRaceGender(type(set) == "table" and set.voice or nil)
  local modelRace, modelGender = modelRaceGender(fileID)
  local effectiveGender = effectiveModelGender(sex, modelRace, modelGender)
  if effectiveGender and setGender and effectiveGender ~= setGender then
    return false
  end
  if setRace and modelRace and STANDARD_MODEL_RACES[setRace] and STANDARD_MODEL_RACES[modelRace]
      and modelRace ~= setRace then
    return false
  end
  return true
end

local function syncModelOf(G, unit)
  if not (G and G.ModelOf) then return nil, false end
  local syncFileID
  local gotSync, finished = false, false
  G.ModelOf(unit, function(fileID)
    if not finished then
      gotSync = true
      syncFileID = fileID
    end
  end, "npc_greet_sync")
  finished = true
  return syncFileID, gotSync
end

-- True when replacement is active, the pack is loaded, and `unit`'s greeting FileDataIDs are actually muted.
function NG.IsNpcMuted(unit)
  local m = mode()
  if m == "off" or not ensurePack() then return false end
  unit = unit or "npc"
  local G = ns.Giver
  if not (G and G.ParseGUID) then return false end
  local guid = call(_G.UnitGUID, unit)
  local kind, npcId = G.ParseGUID(guid)
  if kind ~= "npc" or not npcId then return false end
  local vs = ns.NPC_VOICE_SET and ns.NPC_VOICE_SET[npcId]
  local set = vs and ns.NPC_MUTE_SETS and ns.NPC_MUTE_SETS[vs]
  if not set then return false end
  local sex = G.Sex and G.Sex(unit) or nil
  local setRace = voiceRaceGender(set.voice)
  local fileID
  if setRace and STANDARD_MODEL_RACES[setRace] then
    local who = G.last
    if who and who.kind == kind and who.id == npcId and who.guid == guid and who.model then
      fileID = who.model
    else
      local syncFileID, gotSync = syncModelOf(G, unit)
      if gotSync then fileID = syncFileID end
    end
  end
  if not setMatchesUnit(set, sex, fileID) then return false end
  if not setAllowedInMode(set, m) then return false end
  return allMuted(set.greet)
end

local function resolveFromModel(npcId, sex, fileID)
  if type(fileID) ~= "number" or fileID <= 0 then return nil end
  local child = CHILD_MODELS[fileID]
  if child and hasClipsForVoice(child) then return child end
  local modelRace, modelGender = modelRaceGender(fileID)
  local gender = effectiveModelGender(sex, modelRace, modelGender)
  local list = modelRace and gender and voicesByRG[modelRace .. "-" .. gender]
  if list and #list > 0 then
    return list[(npcId % #list) + 1], modelRace, gender
  end
  return nil
end

-- Internal resolver returning `(voiceId, set)` (set is non-nil only for mapped NPCs).
local function resolveVoiceWithSet(unit, onAsync)
  unit = unit or "npc"
  if _G.UnitIsPlayer then
    local ok, isPlayer = pcall(_G.UnitIsPlayer, unit)
    if not ok or (isPlayer ~= nil and (not ns.Context.Usable(isPlayer) or isPlayer)) then return nil end
  end
  local G = ns.Giver
  if not (G and G.ParseGUID) then return nil end
  local kind, npcId = G.ParseGUID(call(_G.UnitGUID, unit))
  if kind ~= "npc" or not npcId then return nil end
  local m = mode()
  if m == "off" or not ensurePack() then return nil end

  local sex = G.Sex and G.Sex(unit) or nil
  local vs = ns.NPC_VOICE_SET and ns.NPC_VOICE_SET[npcId]
  if vs then
    local set = ns.NPC_MUTE_SETS and ns.NPC_MUTE_SETS[vs]
    if set then
      local function resolveAgainstSet(fileID)
        if not setMatchesUnit(set, sex, fileID) then
          local vid, rgRace, rgGender = resolveFromModel(npcId, sex, fileID)
          if m == "keep_iconic" and isIconicRaceGender(rgRace, rgGender) then
            return nil
          end
          return vid, nil
        end
        if setAllowedInMode(set, m) then
          return set.voice, set
        end
        return nil
      end
      local setRace = voiceRaceGender(set.voice)
      if not (G.ModelOf and setRace and STANDARD_MODEL_RACES[setRace]) then
        if setMatchesUnit(set, sex, nil) then
          if setAllowedInMode(set, m) then return set.voice, set end
          return nil
        end
      else
        local syncVoice, syncSet
        local gotSync, finished = false, false
        local function handleResolved(fileID)
          local vid, matchedSet = resolveAgainstSet(fileID)
          if finished then
            if onAsync then onAsync(vid, matchedSet) end
          else
            gotSync = true
            syncVoice, syncSet = vid, matchedSet
          end
        end
        G.ModelOf(unit, handleResolved, "npc_greet", function()
          handleResolved(nil)
        end)
        finished = true
        if gotSync then return syncVoice, syncSet end
        if onAsync then return nil end
        if setMatchesUnit(set, sex, nil) and setAllowedInMode(set, m) then
          return set.voice, set
        end
        return nil
      end
    end
  end

  local syncVoice
  local finished = false
  if G.ModelOf then
    G.ModelOf(unit, function(fileID)
      local vid = resolveFromModel(npcId, sex, fileID)
      if finished then
        if onAsync then onAsync(vid, nil) end
      else
        syncVoice = vid
      end
    end, "npc_greet")
  end
  finished = true
  return syncVoice, nil
end

-- Resolve canonical cast voice ID for `unit` (or nil for iconic-kept / uncovered creatures).
function NG.ResolveVoice(unit, onAsync)
  local vid = resolveVoiceWithSet(unit, onAsync and function(v)
    onAsync(v)
  end or nil)
  return vid
end

local function spokenActive(kind)
  local V = ns.Voice
  if not V then return false end
  if V.otherVoice and V.otherVoice ~= "Spoken Quests" then return true end
  if V.SpokenTimingAvailable and V.SpokenTimingAvailable() then
    if (V.SpokenSpeaking and V.SpokenSpeaking()) or (V.InSpokenGrace and V.InSpokenGrace()) then
      return true
    end
    if not SERVICE_KINDS[kind] and V.SpokenAnyActive and V.SpokenAnyActive() then return true end
    return false
  end
  return V.otherVoice ~= nil
end

local function canPlay(kind)
  local V = ns.Voice
  if not V or V.shuttingDown or mode() == "off" or not ensurePack() then return false end
  if V.IsMuted and V.IsMuted() then return false end
  if V.SoundOff and V.SoundOff() == "all" then return false end
  if not _G.PlaySoundFile then return false end
  if (V.IsPlaying and V.IsPlaying()) or (ns.UI and ns.UI.speaking) then return false end
  if V.GameTalking and V.GameTalking() then return false end
  if V.WilloAnswering and V.WilloAnswering() then return false end
  if V.InGroupInstance and V.InGroupInstance() and not (V.KeepInCombat and V.KeepInCombat())
      and V.Fighting and V.Fighting() then
    return false
  end
  if spokenActive(kind) then return false end
  if kind == "quest" then
    if V.greetToken ~= nil then return false end
    local qid = call(_G.GetQuestID)
    if qid and qid ~= 0 and V.QuestDialogue and V.QuestDialogue()
        and not (V.OnDemand and V.OnDemand()) and V.QuestWhole and V.QuestWhole(qid) then
      return false
    end
  elseif kind == "gossip" then
    local GV = ns.GossipVoice
    if GV and (GV.greetToken ~= nil or (GV.currentTarget ~= nil
        and V.QuestDialogue and V.QuestDialogue() and not (V.OnDemand and V.OnDemand()))) then
      return false
    end
  end
  return true
end

local function pickClip(voiceId, cat)
  local byCat = clipsByVoice[voiceId]
  if not byCat then return nil end
  local usedCat = cat
  local pool = byCat[cat]
  if cat == "svc" and (not pool or #pool == 0) then
    usedCat, pool = "greet", byCat.greet
  end
  if not pool or #pool == 0 then return nil end
  if #pool == 1 then return pool[1] end

  local key = voiceId .. ":" .. usedCat
  local hist = recentClips[key]
  if not hist then hist = {}; recentClips[key] = hist end
  local recentSet = {}
  for _, cid in ipairs(hist) do recentSet[cid] = true end
  local candidates = {}
  for _, row in ipairs(pool) do
    if not recentSet[row.id] then candidates[#candidates + 1] = row end
  end
  if #candidates == 0 then candidates = pool end
  local chosen = candidates[math.random(#candidates)]
  hist[#hist + 1] = chosen.id
  local cap = math.min(#pool - 1, ANTI_REPEAT_CAP)
  while #hist > cap do table.remove(hist, 1) end
  return chosen
end

local function playClip(voiceId, cat, guid, cooldowns, cooldownSecs)
  local t = now()
  local cd = cooldownSecs or BYE_COOLDOWN_SECONDS
  if cooldowns and cooldowns[guid] and (t - cooldowns[guid]) < cd then return false end
  local clip = pickClip(voiceId, cat)
  if not clip then return false end
  local V = ns.Voice
  if V.StopGreeting then V.StopGreeting() end
  local ok, willPlay, handle = pcall(_G.PlaySoundFile, clip.path, V.Channel())
  if ok and willPlay then
    V.greetHandle = handle
    if cooldowns then cooldowns[guid] = t end
    return true
  end
  return false
end

function NG.OnShow(kind)
  pendingCloseToken = nil
  showSeq = showSeq + 1
  local mySeq = showSeq
  local shownAt = now()
  if mode() == "off" or not ensurePack() or next(currentlyMuted) == nil then
    activeNpc = nil
    return false
  end
  local G = ns.Giver
  local guid = call(_G.UnitGUID, "npc")
  local parsedKind, npcId
  if G and G.ParseGUID then parsedKind, npcId = G.ParseGUID(guid) end
  if parsedKind ~= "npc" or not npcId then
    activeNpc = nil
    return false
  end
  local V = ns.Voice
  local npcName = call(_G.UnitName, "npc")
  if (V and V.IsMuted and V.IsMuted()) or (V and V.IsNpcMuted and V.IsNpcMuted(npcId, npcName)) then
    activeNpc = nil
    return false
  end
  local sameWindowNpc = activeNpc and activeNpc.guid == guid
  local played = false
  local function handleVoice(voiceId, set)
    if showSeq ~= mySeq or not voiceId or next(currentlyMuted) == nil then return end
    activeNpc = { guid = guid, npcId = npcId, npcName = npcName, voiceKey = voiceId, set = set, openedAt = shownAt }
    if sameWindowNpc or not canPlay(kind) then return end
    if set and not allMuted(set.greet) then return end
    local clipCat = (kind == "merchant" or kind == "svc") and "svc" or "greet"
    played = playClip(voiceId, clipCat, guid, lastGreet, GREET_COOLDOWN_SECONDS)
  end
  local syncVoice, syncSet = resolveVoiceWithSet("npc", handleVoice)
  if syncVoice then
    handleVoice(syncVoice, syncSet)
  elseif not sameWindowNpc then
    activeNpc = nil
  end
  return played
end

local function onTaxi()
  local v = call(_G.UnitOnTaxi, "player")
  if v == nil or (ns.Context and ns.Context.Usable and not ns.Context.Usable(v)) then return false end
  return v ~= false and v ~= 0
end

function NG.ResetState()
  lastGreet = {}
  lastBye = {}
  activeNpc = nil
  pendingCloseToken = nil
  showSeq = showSeq + 1
end

function NG.OnClosing(kind)
  showSeq = showSeq + 1
  if not activeNpc then return end
  local closedAt = now()
  local token = {}
  pendingCloseToken = token
  local closingNpc = activeNpc
  local function finishClose()
    if pendingCloseToken ~= token then return end
    if kind == "quest" and _G.QuestFrame and _G.QuestFrame.IsShown and _G.QuestFrame:IsShown() then return end
    if kind == "gossip" and _G.GossipFrame and _G.GossipFrame.IsShown and _G.GossipFrame:IsShown() then return end
    pendingCloseToken = nil
    activeNpc = nil
    if next(currentlyMuted) == nil then return end
    if not (closingNpc and closingNpc.voiceKey and closingNpc.guid) then return end
    -- LOR-1885: rapid Flight Master close (measured at OnClosing before 0.2s debounce) or airborne
    -- via UnitOnTaxi("player") must not chop an active greet mid-sentence or immediately fire bye.
    if kind == "taxi" then
      local elapsed = closedAt - (closingNpc.openedAt or 0)
      if elapsed < TAXI_RAPID_CLOSE_SECONDS or onTaxi() then
        return
      end
    end
    local V = ns.Voice
    if V and V.IsNpcMuted and V.IsNpcMuted(closingNpc.npcId, closingNpc.npcName) then return end
    if closingNpc.set and not allMuted(closingNpc.set.bye) then return end
    if not canPlay("bye") then return end
    playClip(closingNpc.voiceKey, "bye", closingNpc.guid, lastBye, BYE_COOLDOWN_SECONDS)
  end
  if _G.C_Timer and _G.C_Timer.After then
    _G.C_Timer.After(TRANSITION_DEBOUNCE, finishClose)
  else
    finishClose()
  end
end

function NG.OnCombatStart()
  local V = ns.Voice
  if V and V.InGroupInstance and V.InGroupInstance()
      and not (V.KeepInCombat and V.KeepInCombat()) and V.StopGreeting then
    V.StopGreeting()
  end
end

function NG.Init()
  NG.ApplyMutes()
end
