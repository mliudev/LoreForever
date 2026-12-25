-- GossipFrame voice playback UI and auto-play yielding (LOR-1739).
-- Resolves NPC gossip pages against ns.DB.gossipClip and installed voice packs (QuestGivers* + active narrators),
-- attaches a 20px stone Play/Stop pill to GossipFrame at login (zero GamepadUI taint), shifts
-- LoreForeverContributeGossip left of the pill, yields to Spoken Quests / other voice add-ons when active,
-- respects the 2.5s NPC greeting, lets playing gossip finish across close/unvoiced quests, and yields on recorded quest takeover or NPC switches.

local _, ns = ...
local GV = {}
ns.GossipVoice = GV
local L = ns.L

local ROW_H = 20
local ROW_GAP = 4
local END_X = -30
local TOP_Y = -32
local PREFIX = "gossip:"

local function usable(v)
  if ns.Context and ns.Context.Usable then return ns.Context.Usable(v) end
  if v == nil then return false end
  local isSecret = _G.issecretvalue
  if isSecret then
    local ok, s = pcall(isSecret, v)
    if not ok or s then return false end
  end
  return true
end

local function call(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, a, b, c, d = pcall(fn, ...)
  if ok then return a, b, c, d end
  return nil
end

local function isGossipClip(id)
  return usable(id) and type(id) == "string" and id:sub(1, #PREFIX) == PREFIX
end
GV.IsGossipClip = isGossipClip

local function settings()
  return (LoreForeverDB and LoreForeverDB.settings) or {}
end

local function closeOpenPages()
  local open = ns.Voice and ns.Voice.openPages
  if not open then return end
  for id in pairs(open) do
    if isGossipClip(id) then open[id] = nil end
  end
end

local function rectIn(f, scale)
  if not (f and f.GetRect and f.GetEffectiveScale) then return nil end
  local l, b, w, h = call(f.GetRect, f)
  local s = call(f.GetEffectiveScale, f)
  if not (usable(l) and usable(b) and usable(w) and usable(h) and usable(s)) then
    return nil
  end
  if type(l) ~= "number" or type(b) ~= "number" or type(w) ~= "number" or type(h) ~= "number"
      or type(s) ~= "number" or s <= 0 or w <= 0 or h <= 0 then
    return nil
  end
  s = s / scale
  return l * s, b * s, (l + w) * s, (b + h) * s
end

-- Rightmost x <= END_X on GossipFrame's top-right row that stays clear of foreign clickable controls.
local function clearCornerX(width)
  local f = _G.GossipFrame
  if not (f and ns.Hooks and ns.Hooks.Obstacles) then return END_X end
  local rawScale = call(f.GetEffectiveScale, f)
  local scale = (usable(rawScale) and type(rawScale) == "number" and rawScale > 0) and rawScale or 1
  local l, b, r, topEdge = rectIn(f, scale)
  if not l then return END_X end
  local mid = topEdge + TOP_Y - ROW_H / 2
  local top, bottom = mid + ROW_H / 2, mid - ROW_H / 2
  local spans = {}
  for _, o in ipairs(ns.Hooks.Obstacles(f)) do
    local ol, ob, oright, ot = rectIn(o, scale)
    if ol and oright - ol <= 260 and ot - ob <= 60 and math.min(ot, top) - math.max(ob, bottom) > 2 then
      spans[#spans + 1] = { ol - r, oright - r }
    end
  end
  local function clear(x)
    if x > END_X or x - width < 60 - (r - l) then return false end
    for _, s in ipairs(spans) do
      if s[1] - ROW_GAP < x and s[2] + ROW_GAP > x - width then return false end
    end
    return true
  end
  if clear(END_X) then return END_X end
  local best
  for _, s in ipairs(spans) do
    local x = s[1] - ROW_GAP
    if (not best or x > best) and clear(x) then best = x end
  end
  return best or END_X
end

local function frameWidth(f, fallback)
  local w = f and call(f.GetWidth, f)
  if usable(w) then return tonumber(w) or fallback end
  return fallback
end

function GV.AtCorner(btn)
  if not (btn and _G.GossipFrame) then return end
  btn:SetPoint("TOPRIGHT", GossipFrame, "TOPRIGHT", clearCornerX(frameWidth(btn, 16)), TOP_Y)
end

function GV.PlacePill()
  local p, f = GV.pill, _G.GossipFrame
  if not (p and f) then return end
  p:ClearAllPoints()
  p:SetPoint("TOPRIGHT", f, "TOPRIGHT", clearCornerX(frameWidth(p, 22)), TOP_Y)
end

local function shouldYield()
  local V = ns.Voice
  if V.otherVoice and V.otherVoice ~= "Spoken Quests" then return true end
  if V.SpokenTimingAvailable and V.SpokenTimingAvailable() then
    return (V.SpokenAnyActive and V.SpokenAnyActive("gossip")) or (V.SpokenSpeaking and V.SpokenSpeaking()) or false
  end
  return V.otherVoice ~= nil
end

local function npcGenderAndRace(atWindow)
  if not atWindow or settings().voiceMatchGender == false then return nil, nil end
  local guid = call(_G.UnitGUID, "npc")
  local isPlayer = usable(guid) and type(guid) == "string" and guid:sub(1, 7) == "Player-"
  if isPlayer then return nil, nil end
  local sex = ns.Giver and ns.Giver.Sex and ns.Giver.Sex("npc") or nil
  local want = (usable(sex) and ((sex == 2 and "male") or (sex == 3 and "female"))) or nil
  local seen = ns.Voice and ns.Voice.NpcRace and ns.Voice.NpcRace() or nil
  if not usable(seen) then seen = nil end
  return want, seen
end

local function isEnglishLocale()
  local V = ns.Voice
  local loc = V and V.ReadingLocale and V.ReadingLocale() or "enUS"
  return (V and V.SameLanguage and V.SameLanguage(loc, "enUS")) or loc:sub(1, 2) == "en"
end

-- Check whether an active-locale pack declares `clipId` in its P.gossipVoice table.
-- When `fp` is non-nil, requires that exact fingerprint to map to `clipId` in this pack.
local function packHasLocalizedGossip(data, clipId, fp)
  if not (data and type(data.gossipVoice) == "table") then return false end
  if fp ~= nil then return data.gossipVoice[fp] == clipId end
  for _, cid in pairs(data.gossipVoice) do
    if cid == clipId then return true end
  end
  return false
end

-- Resolve ordered candidate audio paths for `clipId` across QuestGivers* packs then active narrators.
-- On non-EN locales, validates each pack independently via its own P.gossipVoice + P.clips (zero English fallback).
function GV.PathsFor(clipId, hash, atWindow, fp)
  local V = ns.Voice
  if not (V and isGossipClip(clipId)) then return nil end
  if ns.lang and ns.lang.edition then return nil end
  if V.Current and V.Current() == "none" then return nil end
  if not V.ready and V.Refresh then V.Refresh() end
  local isEn = isEnglishLocale()
  if isEn then
    hash = hash or (ns.DB and ns.DB.gossipClip and ns.DB.gossipClip[clipId])
    if not hash then return nil end
  end

  local paths, served, ownText = {}, nil, nil
  local matchGender = settings().voiceMatchGender ~= false
  local want, seen = npcGenderAndRace(atWindow)
  local givers, narrators = V.CandidatePacks(matchGender, not isEn)

  local function clipMatches(data)
    if not (data and type(data.clips) == "table") then return false end
    local h = data.clips[clipId]
    if type(h) ~= "string" or h == "" then return false end
    if isEn then return not hash or h == hash end
    return packHasLocalizedGossip(data, clipId, fp)
  end

  if matchGender then
    for _, pack in ipairs(givers) do
      local data = V.Ensure and V.Ensure(pack)
      if clipMatches(data) then
        local spk = type(data.speaker) == "table" and data.speaker[clipId]
        local race, gender = tostring(spk or ""):match("^(%a+)%-(%a+)$")
        local fits = true
        if spk then
          if want and gender ~= want then fits = false end
          if fits and atWindow and seen then
            local expect = (type(data.model) == "table" and type(data.model[clipId]) == "string" and data.model[clipId])
              or race
            if expect and expect ~= seen and V.Voiced and V.Voiced(data, seen) then fits = false end
          end
        end
        if fits then
          paths[#paths + 1] = V.ClipPath(pack, clipId, data.ext)
          served = served or pack
          if ownText == nil and type(data.gossipText) == "table" and type(data.gossipText[clipId]) == "string"
              and data.gossipText[clipId] ~= "" then
            ownText = data.gossipText[clipId]
          end
        end
      end
    end
  end

  local matched, other, servedMatch, servedOther = {}, {}, nil, nil
  for _, pack in ipairs(narrators) do
    local data = V.Ensure and V.Ensure(pack)
    if clipMatches(data) then
      local path = V.ClipPath(pack, clipId, data.ext)
      local g = V.Gender and V.Gender(pack)
      if want and matchGender and g == want then
        matched[#matched + 1] = path
        servedMatch = servedMatch or pack
      else
        other[#other + 1] = path
        servedOther = servedOther or pack
      end
      if ownText == nil and type(data.gossipText) == "table" and type(data.gossipText[clipId]) == "string"
          and data.gossipText[clipId] ~= "" then
        ownText = data.gossipText[clipId]
      end
    end
  end
  for _, p in ipairs(matched) do paths[#paths + 1] = p end
  for _, p in ipairs(other) do paths[#paths + 1] = p end
  served = served or servedMatch or servedOther

  if #paths == 0 then return nil end
  V.gossipPaths = V.gossipPaths or {}
  V.gossipServed = V.gossipServed or {}
  V.gossipWords = V.gossipWords or {}
  V.gossipPaths[clipId] = paths
  V.gossipServed[clipId] = served
  V.gossipWords[clipId] = ownText or nil
  return paths, served
end

-- UTF-8-preserving gossip fingerprint variants (strips WoW color codes first, keeps UTF-8 punctuation bytes in the
-- hashed result, matches both exact-case and ns.Engine.lower forms of player name/class/race, and handles UTF-8
-- punctuation boundaries such as CJK "，！", Spanish "¡¿", guillemets "«»", and dashes).
local function utf8CaseVariants(w, out, seen)
  if type(w) ~= "string" or w == "" then return end
  local asciiLower = (w:gsub("[A-Z]", function(c) return string.char(c:byte() + 32) end))
  local fullLower = (ns.Engine and ns.Engine.lower and ns.Engine.lower(w)) or w:lower()
  for _, v in ipairs({ asciiLower, fullLower }) do
    if v ~= "" and not seen[v] then seen[v] = true; out[#out + 1] = v end
  end
end

local function isBoundaryChar(ch)
  if ch == "" then return true end
  local b1 = ch:byte(1)
  if b1 < 0x80 then
    return not ((b1 >= 48 and b1 <= 57) or (b1 >= 65 and b1 <= 90) or (b1 >= 97 and b1 <= 122))
  end
  return ch:match("^\194[\128-\191]$") ~= nil
    or ch:match("^\226\128[\128-\191]$") ~= nil
    or ch:match("^\226\129[\128-\175]$") ~= nil
    or ch:match("^\227\128[\128-\191]$") ~= nil
    or ch:match("^\239\188[\128-\191]$") ~= nil
    or ch:match("^\239\189[\128-\165]$") ~= nil
end

local function prevUtf8Char(s, before)
  if before <= 1 then return "" end
  local ps = before - 1
  while ps > 1 and ps > before - 4 do
    local b = s:byte(ps)
    if b < 0x80 or b >= 0xC0 then break end
    ps = ps - 1
  end
  return s:sub(ps, before - 1)
end

local function nextUtf8Char(s, after)
  local len = #s
  if after >= len then return "" end
  local nf = after + 1
  while nf < len and nf < after + 4 do
    local b = s:byte(nf + 1)
    if b < 0x80 or b >= 0xC0 then break end
    nf = nf + 1
  end
  return s:sub(after + 1, nf)
end

local function stripUtf8Words(s, words, loose)
  if not words then return s end
  for _, word in ipairs(words) do
    if word ~= "" then
      local out, pos = {}, 1
      while true do
        local i, j = s:find(word, pos, true)
        if not i then
          out[#out + 1] = s:sub(pos)
          break
        end
        local nxt = nextUtf8Char(s, j)
        local ok = loose or (isBoundaryChar(prevUtf8Char(s, i))
          and (isBoundaryChar(nxt) or (nxt == "s" and isBoundaryChar(nextUtf8Char(s, j + 1)))))
        out[#out + 1] = ok and s:sub(pos, i - 1) or s:sub(pos, j)
        pos = j + 1
      end
      s = table.concat(out)
    end
  end
  return s
end

local function questFingerprintsUtf8(text)
  local V = ns.Voice
  local raw = tostring(text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  local baseText = (raw:gsub("[A-Z]", function(c) return string.char(c:byte() + 32) end))
  local function unitVariants(fn)
    local f = _G[fn]
    local w = f and call(f, "player")
    if type(w) ~= "string" or w == "" then return nil end
    local list, seen = {}, {}
    utf8CaseVariants(w, list, seen)
    return list
  end
  local classList, classSeen = {}, {}
  if _G.UnitClass then
    local ok, cname, cfile = pcall(_G.UnitClass, "player")
    if ok then
      utf8CaseVariants(cname, classList, classSeen)
      for _, t in ipairs({ _G.LOCALIZED_CLASS_NAMES_MALE, _G.LOCALIZED_CLASS_NAMES_FEMALE }) do
        if type(t) == "table" and cfile then utf8CaseVariants(t[cfile], classList, classSeen) end
      end
    end
  end
  local name, race = unitVariants("UnitName"), unitVariants("UnitRace")
  local out, seen = {}, {}
  local function push(s)
    local fp = V.Djb2Utf8(s)
    if not seen[fp] then seen[fp], out[#out + 1] = true, fp end
  end
  for _, base in ipairs({ stripUtf8Words(baseText, name), stripUtf8Words(baseText, name, true) }) do
    for _, s in ipairs({
      stripUtf8Words(stripUtf8Words(base, classList), race),
      stripUtf8Words(base, race),
      stripUtf8Words(base, classList),
      base,
    }) do
      push(s)
    end
  end
  push(baseText)
  return out
end
if ns.Voice then ns.Voice.QuestFingerprintsUtf8 = questFingerprintsUtf8 end

-- Lookup matching gossip entries: ns.DB.gossipClip on EN; active-locale packs' P.gossipVoice on non-EN.
local function findRecorded(npcName, rawText, accept, forceMatchGender)
  local V = ns.Voice
  if not V or (ns.lang and ns.lang.edition) then return nil end
  if not (usable(npcName) and type(npcName) == "string" and npcName:find("%S")) then return nil end
  if not (usable(rawText) and type(rawText) == "string" and rawText:find("%S")) then return nil end
  local isEn = isEnglishLocale()
  local fps = isEn
    and (V.QuestFingerprints and V.QuestFingerprints(rawText))
    or (V.QuestFingerprintsUtf8 and V.QuestFingerprintsUtf8(rawText))
  if not fps then return nil end

  if isEn then
    local npcLower = ns.Engine and ns.Engine.lower and ns.Engine.lower(npcName)
    local gossipDB = ns.DB and ns.DB.gossipClip
    if not (npcLower and type(gossipDB) == "table") then return nil end
    for _, fp in ipairs(fps) do
      local clipId = PREFIX .. npcLower .. "#" .. fp
      local hash = gossipDB[clipId]
      if hash and (not accept or accept(clipId, hash, fp)) then
        return clipId, hash
      end
    end
    return nil
  end

  local givers, narrators = V.CandidatePacks(forceMatchGender or settings().voiceMatchGender ~= false, true)
  local function scan(packs)
    for _, pack in ipairs(packs or {}) do
      local data = V.Ensure and V.Ensure(pack)
      local map = data and type(data.gossipVoice) == "table" and data.gossipVoice
      local clips = data and type(data.clips) == "table" and data.clips
      if map and clips then
        for _, fp in ipairs(fps) do
          local clipId = map[fp]
          local hash = isGossipClip(clipId) and clips[clipId]
          if type(hash) == "string" and hash ~= "" and (not accept or accept(clipId, hash, fp)) then
            local ownText = type(data.gossipText) == "table" and type(data.gossipText[clipId]) == "string"
              and data.gossipText[clipId] ~= "" and data.gossipText[clipId] or nil
            return clipId, hash, ownText
          end
        end
      end
    end
  end
  local cid, h, ownText = scan(givers)
  if cid then return cid, h, ownText end
  return scan(narrators)
end

-- Returns `(clipId, hash)` when Lore Forever has a recorded/shipped clip for this gossip page (even without a voice pack).
function GV.RecordedClip(npcName, rawText)
  local cid, h = findRecorded(npcName, rawText, nil, true)
  if cid then return cid, h end
  return nil
end

function GV.ResolveClip()
  local V = ns.Voice
  if not V or (ns.lang and ns.lang.edition) then return nil end
  if V.Current and V.Current() == "none" then return nil end
  local G = _G.C_GossipInfo
  local rawText = (G and call(G.GetText)) or call(_G.GetGossipText)
  if not usable(rawText) or type(rawText) ~= "string" or not rawText:find("%S") then return nil end
  if _G.UnitIsPlayer then
    local okPlayer, isPlayer = pcall(_G.UnitIsPlayer, "npc")
    if not okPlayer or (isPlayer ~= nil and (not usable(isPlayer) or isPlayer)) then return nil end
  end
  local npcName = call(_G.UnitName, "npc")
  if not usable(npcName) or type(npcName) ~= "string" or not npcName:find("%S") then return nil end

  local clipId, _, ownText = findRecorded(npcName, rawText, function(id, hash, fp)
    return GV.PathsFor(id, hash, true, fp) ~= nil
  end)
  if not clipId then return nil end
  local npcId, resolvedName
  if V.GossipNpc then npcId, resolvedName = V.GossipNpc() end
  local subtitle = ownText or (V.gossipWords and V.gossipWords[clipId]) or rawText
  return { id = clipId, key = clipId, label = npcName, text = subtitle,
    npcId = npcId, npcName = resolvedName or npcName }
end

function GV.IsPlayingCurrent(target)
  local UI = ns.UI
  if not (UI and UI.speaking and isGossipClip(UI.playingKey)) then return false end
  local cur = target or GV.currentTarget
  return cur ~= nil and UI.playingKey == cur.key
end

local function liveNpcIdentity(unit)
  unit = unit or "npc"
  local rawGuid = call(_G.UnitGUID, unit)
  local guid = (usable(rawGuid) and type(rawGuid) == "string" and rawGuid ~= "") and rawGuid or nil
  local rawName = call(_G.UnitName, unit)
  local name = (usable(rawName) and type(rawName) == "string" and rawName:find("%S")) and rawName or nil
  local npcId
  if guid and ns.Giver and ns.Giver.ParseGUID then
    local kind, id = ns.Giver.ParseGUID(guid)
    if kind == "npc" then npcId = id end
  end
  return { guid = guid, npcId = npcId, npcName = name }
end

local function isSameNpc(playing, live)
  if not (playing and live) then return false end
  if playing.guid and live.guid then return playing.guid == live.guid end
  if playing.npcId and live.npcId then return playing.npcId == live.npcId end
  if playing.npcName and live.npcName then return playing.npcName == live.npcName end
  return false
end

local function recordPlayingNpc(target)
  local live = liveNpcIdentity("npc")
  GV.playingNpc = {
    key = target and target.key or nil,
    guid = live.guid,
    npcId = (target and target.npcId) or live.npcId,
    npcName = (target and target.npcName) or live.npcName,
  }
end

-- Stop active gossip immediately when a different NPC opens a quest/greeting window.
-- Preserves same-NPC unvoiced quest transitions (e.g. Barrus -> Fishing Flier).
function GV.StopIfOtherNpc(unit)
  local UI = ns.UI
  if not (UI and UI.speaking and isGossipClip(UI.playingKey)) then
    GV.playingNpc = nil
    return
  end
  local playing = (GV.playingNpc and (not GV.playingNpc.key or GV.playingNpc.key == UI.playingKey))
    and GV.playingNpc or UI.playingNpc
  if not playing then return end
  unit = unit or "npc"
  local rawGuid = call(_G.UnitGUID, unit)
  local rawName = call(_G.UnitName, unit)
  if (rawGuid ~= nil and not usable(rawGuid)) or (rawName ~= nil and not usable(rawName)) then return end
  local live = liveNpcIdentity(unit)
  if not (live.guid or live.npcId or live.npcName) then return end
  if not isSameNpc(playing, live) then
    GV.Stop()
  end
end

function GV.UpdateButton(target)
  if target ~= nil then GV.currentTarget = target or nil end
  local p = GV.pill
  if not p then return end
  local t = GV.currentTarget
  local playing = GV.IsPlayingCurrent(t)
  local show = playing or (t ~= nil)
  ns.Theme.SetPill(p, playing, false, false, true)
  if show then GV.PlacePill() end
  p:SetShown(show)
  if ns.Capture and ns.Capture.PlaceGossip then ns.Capture.PlaceGossip() end
end

local function stopGossipAudio(keepOpenPages)
  GV.greetToken = nil
  GV.playingNpc = nil
  if not keepOpenPages then closeOpenPages() end
  local UI, V = ns.UI, ns.Voice
  if UI and UI.pl and UI.pl.items then
    for i = #UI.pl.items, math.max(UI.pl.pos or 1, 1), -1 do
      local it = UI.pl.items[i]
      if it and (it.how == "gossip" or isGossipClip(it.id)) then
        local playingHere = i == UI.pl.pos and UI.pl.state == "playing" and UI.speaking
        local nxt = playingHere and UI.pl.items[i + 1] or nil
        local wasResume = nxt and nxt.resume
        UI.LeaveQueue(it, L["window closed"], true)
        if playingHere and UI.pl.gate and nxt and wasResume and UI.pl.items[UI.pl.pos] == nxt then
          nxt.resume = true
        end
      end
    end
  end
  if UI and UI.speaking and isGossipClip(UI.playingKey) then
    if UI.pl and UI.pl.state == "waiting" then
      V.Stop()
      UI.speaking, UI.playingId, UI.playToken, UI.activeTarget = false, nil, nil, nil
      UI.OnClipEnded()
    else
      UI.StopAll()
    end
  end
  if not keepOpenPages then GV.currentTarget = nil end
  GV.UpdateButton()
end

function GV.Stop()
  GV.closing = nil
  stopGossipAudio(false)
end

function GV.OnClosing()
  GV.closing = true
  GV.greetToken = nil
end

-- GossipFrame finished closing: clear target/openPages and hide the pill without cutting off playing audio.
function GV.OnClosed()
  GV.closing = nil
  GV.greetToken = nil
  local UI = ns.UI
  if not (UI and UI.speaking and isGossipClip(UI.playingKey)) then GV.playingNpc = nil end
  closeOpenPages()
  GV.currentTarget = nil
  GV.UpdateButton()
end

function GV.StartAuto(target)
  local V, UI = ns.Voice, ns.UI
  if not (target and V and UI and UI.frame) then return end
  if (V.IsMuted and V.IsMuted()) or (V.IsNpcMuted and V.IsNpcMuted(target.npcId, target.npcName)) then return end
  if V.OnDemand() or not V.QuestDialogue() or V.GameTalking() or shouldYield() then return end
  if V.openPages[target.id] or UI.playingId == target.id or (UI.QueuedLine and UI.QueuedLine(target.id)) then
    return
  end
  if V.AutoPlayingNow and V.AutoPlayingNow() and UI.StopSolo then UI.StopSolo() end
  V.openPages[target.id] = true
  local admitted = UI.Admit({ id = target.id, key = target.key, label = target.label, target = target, how = "gossip" })
  if admitted and UI.playingKey == target.key then recordPlayingNpc(target) end
  GV.UpdateButton(target)
end

function GV.PlayClick()
  local UI, V = ns.UI, ns.Voice
  if not (UI and UI.frame) then return end
  GV.greetToken = nil
  local target = GV.ResolveClip()
  if UI.speaking and isGossipClip(UI.playingKey) then
    if target and UI.playingKey == target.key then
      UI.ListenTo(target)
    else
      stopGossipAudio(true)
    end
    GV.UpdateButton(target or false)
    return
  end
  if not target then
    GV.UpdateButton(false)
    return
  end
  V.openPages[target.id] = true
  UI.ListenTo(target)
  if UI.speaking and UI.playingKey == target.key then recordPlayingNpc(target) end
  GV.UpdateButton(target)
end

function GV.OnShow()
  local V, UI = ns.Voice, ns.UI
  GV.closing = nil
  if not V then return end
  V.OnNpcWindow()
  if V.SyncSpoken then V.SyncSpoken() end
  V.OnOtherVoice("gossip")

  local target = GV.ResolveClip()
  -- Switching to a different gossip page stops any playing/queued gossip clip immediately.
  if UI and UI.speaking and isGossipClip(UI.playingKey) and (not target or UI.playingKey ~= target.key) then
    stopGossipAudio(true)
  elseif GV.greetToken and (not target or GV.greetToken.id ~= target.id) then
    GV.greetToken = nil
  end
  GV.UpdateButton(target or false)

  if not (target and UI and UI.frame) then return end
  if (V.IsMuted and V.IsMuted()) or (V.IsNpcMuted and V.IsNpcMuted(target.npcId, target.npcName)) then return end
  if V.OnDemand() or not V.QuestDialogue() or V.GameTalking() or shouldYield() then return end
  if V.openPages[target.id] or UI.playingId == target.id or (UI.QueuedLine and UI.QueuedLine(target.id)) then
    return
  end
  if GV.greetToken and GV.greetToken.id == target.id then return end

  local wait = V.GreetingLeft and V.GreetingLeft() or 0
  if wait > 0.05 then
    local token = { id = target.id }
    GV.greetToken = token
    C_Timer.After(wait, function()
      if GV.greetToken ~= token or V.shuttingDown or GV.closing then return end
      GV.greetToken = nil
      if not (_G.GossipFrame and call(_G.GossipFrame.IsShown, _G.GossipFrame)) then return end
      local current = GV.ResolveClip()
      if not current or current.id ~= token.id then return end
      GV.StartAuto(current)
    end)
    return
  end
  GV.StartAuto(target)
end

function GV.Init()
  local f = _G.GossipFrame
  if not f or GV.pill then return end
  local p = ns.Theme.Pill(f, ROW_H, true)
  if ns.Hooks and ns.Hooks.Mine then ns.Hooks.Mine(p) end
  ns.Theme.SetPill(p, false, false, false, true)
  p.play:SetScript("OnClick", function() GV.PlayClick() end)
  p.play.onEnter = function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(GV.IsPlayingCurrent() and L["Stop narration"] or L["Play narration"])
    GameTooltip:Show()
  end
  p.play.onLeave = function() GameTooltip:Hide() end
  local wait = 0
  p:SetScript("OnUpdate", function(_, elapsed)
    wait = wait + (elapsed or 0)
    if wait < 0.5 then return end
    wait = 0
    GV.UpdateButton()
  end)
  GV.pill = p
  GV.PlacePill()
  p:Hide()
end
