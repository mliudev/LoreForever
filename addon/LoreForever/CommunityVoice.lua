-- Community Quest-Voice Packs (Spoken International Parity Phase 5):
-- Supports third-party, data-only community quest-voice .toc add-ons (e.g. itIT Quests, plPL, ukUA)
-- alongside community translation add-ons (QuestIT-Forever, WoWpoPolsku, UALL) that rewrite quest frame
-- text independently of official English/localized fingerprints.
--
-- Contract (strictly data-only via LoreForeverPacks.Begin(addonName), zero executable hooks):
--   .toc metadata:
--     ## Dependencies: LoreForever
--     ## LoadOnDemand: 1
--     ## X-LoreForever-Pack: community-voice   (or voice + X-LoreForever-CommunityLocale)
--     ## X-LoreForever-Format: 1
--     ## X-LoreForever-CommunityLocale: itIT   (or X-LoreForever-Locale)
--     ## X-LoreForever-Gender: male | female   (optional)
--     ## X-LoreForever-Credit: ...             (optional)
--     ## X-LoreForever-Sample: quest:176#detail (optional)
--   Clips.lua writes into P = LoreForeverPacks.Begin(addonName):
--     P.clips["quest:<id>#detail"]   = "<version-or-hash>"   (#detail, #progress, #complete, #objectives; optional :m/:f)
--     P.len["quest:<id>#detail"]     = <tenths of a second>  (optional; falls back to voice speed)
--     P.questText["quest:<id>#detail"] = "..."               (optional subtitle text; nil keeps quest window text)
--     P.questTitle["<id>"]           = "..."                 (optional localized quest title)
--     P.ext                          = "ogg"                 (optional; defaults to "mp3")
--
-- Safety:
--   - Explicit player opt-in only (LoreForeverDB.settings.communityQuestVoice, default nil/off).
--   - Never silently hijacks official narration or joins Voice.voiceOrder.
--   - Stays inert under standalone community editions (ns.lang.edition) and when Voice.Current() == "none".
--   - Defers cleanly in combat and recovers via Voice.OnCombatEnded() -> Voice.Refresh().

local _, ns = ...
local Voice = ns.Voice
local L = ns.L
local CV = {}
ns.CommunityVoice = CV

local VALID_PART = { detail = true, progress = true, complete = true, objectives = true }

local function S()
  if type(LoreForeverDB) ~= "table" then return {} end
  if type(LoreForeverDB.settings) ~= "table" then LoreForeverDB.settings = {} end
  return LoreForeverDB.settings
end

local function hasClip(data, id)
  return type(id) == "string" and type(data) == "table" and type(data.clips) == "table"
    and type(data.clips[id]) == "string" and data.clips[id] ~= ""
end

local function packLocale(rec)
  return rec and (rec.communityLocale or rec.locale) or nil
end

local function packLanguage(rec)
  local loc = packLocale(rec)
  if loc and ns.Packs and ns.Packs.LanguageName then
    return ns.Packs.LanguageName(loc, rec.languageName)
  end
  return (rec and (rec.languageName or loc)) or L["Language unknown"]
end

local function ensurePack(name)
  if not (name and ns.Packs) then return nil, "MISSING" end
  local data, reason = ns.Packs.data[name], nil
  if not data then
    data, reason = ns.Packs.Load(name)
    if reason == "COMBAT" and Voice then Voice.deferred = true end
  end
  return data, reason
end

function CV.IsPack(name)
  local rec = name and ns.Packs and ns.Packs.Get(name)
  return rec ~= nil and rec.kind == "community-voice"
end

-- All installed community quest-voice packs, sorted deterministically by title then folder name.
function CV.Available()
  local out = {}
  for _, rec in ipairs((ns.Packs and ns.Packs.List("community-voice")) or {}) do
    local why = rec.loadable == false and (ns.Packs.ReasonText(rec.reason, rec) or L["Can't load"]) or nil
    out[#out + 1] = {
      name = rec.name,
      title = rec.title or rec.name,
      locale = packLocale(rec),
      language = packLanguage(rec),
      gender = rec.gender,
      credit = rec.credit,
      sample = rec.sample,
      loadable = rec.loadable ~= false,
      reason = rec.reason,
      why = why,
      rec = rec,
    }
  end
  table.sort(out, function(a, b)
    local ta, tb = tostring(a.title):lower(), tostring(b.title):lower()
    if ta ~= tb then return ta < tb end
    return tostring(a.name) < tostring(b.name)
  end)
  return out
end

-- Active opted-in community quest-voice pack name + record, or nil when off / unavailable / edition-active.
function CV.Selected()
  if ns.lang and ns.lang.edition then return nil end
  local name = S().communityQuestVoice
  if type(name) ~= "string" or name == "" then return nil end
  local rec = ns.Packs and ns.Packs.Get(name)
  if not rec or rec.kind ~= "community-voice" or rec.loadable == false then return nil end
  return name, rec
end

-- Explicitly opt in to a community quest-voice pack, or pass nil/"off"/"none" to restore official narration.
function CV.Select(name)
  if ns.lang and ns.lang.edition then
    return false, L["Community quest voices are unavailable while a standalone edition is active"]
  end
  local s = S()
  if name == nil or name == "" or name == "off" or name == "none" then
    s.communityQuestVoice = nil
  else
    local rec = ns.Packs and ns.Packs.Get(name)
    if not rec or rec.kind ~= "community-voice" then
      return false, L["Not installed"]
    end
    if rec.loadable == false then
      return false, ns.Packs.ReasonText(rec.reason, rec) or L["Can't load"]
    end
    s.communityQuestVoice = name
    ensurePack(name)
  end
  if Voice and Voice.Refresh then Voice.Refresh(true) end
  if ns.UI and ns.UI.OnVoiceChanged then ns.UI.OnVoiceChanged(true) end
  if ns.Hooks and ns.Hooks.UpdateQuestPlayButton then ns.Hooks.UpdateQuestPlayButton() end
  local p = ns.Options and ns.Options.panel
  if p and p.updateCommunityVoice then p.updateCommunityVoice() end
  return true
end

-- Evict cached Voice.questPaths/questServed/questWords/questTitles entries from any inactive community pack,
-- and preload the opted-in community pack during Voice.Refresh() so combat-deferred packs recover on combat end.
function CV.SyncWithRefresh()
  local active = (Voice and Voice.Current and Voice.Current() ~= "none") and CV.Selected() or nil
  if Voice and type(Voice.questServed) == "table" then
    for cid, served in pairs(Voice.questServed) do
      if CV.IsPack(served) and served ~= active then
        if Voice.questPaths then Voice.questPaths[cid] = nil end
        Voice.questServed[cid] = nil
        if Voice.questWords then Voice.questWords[cid] = nil end
        if Voice.questTitles then Voice.questTitles[cid] = nil end
      end
    end
  end
  if active then ensurePack(active) end
end

local function populateClip(pack, data, cid, baseId, qid)
  local path = Voice.ClipPath(pack, cid, data.ext)
  local paths = { path }
  Voice.questPaths = Voice.questPaths or {}
  Voice.questServed = Voice.questServed or {}
  Voice.questWords = Voice.questWords or {}
  Voice.questTitles = Voice.questTitles or {}
  Voice.questPaths[cid] = paths
  Voice.questServed[cid] = pack
  local said = type(data.questText) == "table" and (data.questText[cid] or (baseId and data.questText[baseId]))
  Voice.questWords[cid] = (type(said) == "string" and said ~= "") and said or nil
  local named = type(data.questTitle) == "table" and qid and (data.questTitle[tostring(qid)] or data.questTitle[tonumber(qid)])
  Voice.questTitles[cid] = (type(named) == "string" and named ~= "") and named or nil
  return paths, pack
end

-- Resolve a quest page strictly by numeric questID + part from the explicitly selected community pack.
-- Never checks text fingerprints (so community translation addons can rewrite quest text freely).
-- Returns clipId when recorded, or nil so official Voice.QuestClip can handle unrecorded quests.
function CV.QuestClip(qid, kind, peek, suffix)
  if ns.lang and ns.lang.edition then return nil end
  if Voice and Voice.Current and Voice.Current() == "none" then return nil end
  if not (qid and VALID_PART[kind]) then return nil end
  local qnum = tonumber(qid)
  if not qnum or qnum <= 0 or qnum ~= math.floor(qnum) then return nil end
  local pack = CV.Selected()
  if not pack then return nil end
  local data = ensurePack(pack)
  if not (data and type(data.clips) == "table") then return nil end
  local baseId = "quest:" .. tostring(qnum) .. "#" .. kind
  local variantId = (suffix == ":m" or suffix == ":f") and (baseId .. suffix) or nil
  local cid = (variantId and hasClip(data, variantId) and variantId)
    or (hasClip(data, baseId) and baseId)
    or nil
  if not cid then return nil end
  if peek then return cid end
  populateClip(pack, data, cid, baseId, qnum)
  return cid
end

-- Repopulate Voice.questPaths/questServed/questWords/questTitles for a queued community quest clip after Voice.Refresh().
function CV.PathsFor(clipId)
  if ns.lang and ns.lang.edition then return nil end
  if Voice and Voice.Current and Voice.Current() == "none" then return nil end
  if not (Voice and Voice.ParseQuestClip) then return nil end
  local qid, part = Voice.ParseQuestClip(clipId)
  if not (qid and part) then return nil end
  local pack = CV.Selected()
  if not pack then return nil end
  local data = ensurePack(pack)
  if not hasClip(data, clipId) then return nil end
  return populateClip(pack, data, clipId, "quest:" .. qid .. "#" .. part, qid)
end

-- Metadata row for Voice.InstalledPacks() / Options > Installed packs.
function CV.InstalledRow(rec)
  local loc = packLocale(rec)
  local lang = packLanguage(rec)
  local it = {
    name = rec.name, title = rec.title or rec.name, kind = rec.kind,
    locale = loc, language = lang, transport = false, checked = true,
  }
  local data = ns.Packs and ns.Packs.data[rec.name]
  if not data and rec.loadable ~= false and not (InCombatLockdown and InCombatLockdown()) then
    data = ns.Packs.Load(rec.name)
  end
  local active = CV.Selected() == rec.name
  if rec.loadable == false then
    it.status = ns.Packs.ReasonText(rec.reason, rec) or L["Can't load"]
  elseif active and data then
    it.status = L["In use"]
  elseif active then
    it.status = InCombatLockdown and InCombatLockdown() and L["Can't load during combat"] or L["Not loaded yet"]
  else
    it.status = L["Off (opt in under Audio > Quest dialogue)"]
  end
  if data and type(data.clips) == "table" then
    local quest, unk = 0, 0
    for id, h in pairs(data.clips) do
      if type(h) == "string" and h ~= "" and Voice and Voice.ParseQuestClip and Voice.ParseQuestClip(id) then
        quest = quest + 1
      else
        unk = unk + 1
      end
    end
    it.counts = { lore = 0, quest = quest, answer = 0, greeting = 0, unknown = unk }
    it.stale, it.recorded, it.questPageCheck = 0, quest + unk, false
  end
  return it
end

-- Slash command handler: /lore communityvoice [number|name|off]
function CV.SlashCommand(arg, say)
  local avail = CV.Available()
  local trimmed = type(arg) == "string" and arg:match("^%s*(.-)%s*$") or ""
  local low = trimmed:lower()
  if trimmed == "" then
    if #avail == 0 then
      return say(L["No community quest-voice packs installed."])
    end
    local sel = CV.Selected()
    say(L["Community quest voices (/lore communityvoice <number|name|off>):"])
    for i, item in ipairs(avail) do
      local tag = item.why or (item.name == sel and L["active"] or L["off"])
      local credit = item.credit and (" · " .. item.credit) or ""
      say(string.format("  %d. %s (%s)%s - %s", i, item.title, item.language, credit, tag))
    end
    return
  end
  if low == "off" or low == "none" then
    local ok, why = CV.Select(nil)
    if not ok then return say(tostring(why)) end
    return say(L["Community quest voice off (using official narration)."])
  end
  local pick
  for i, item in ipairs(avail) do
    if tostring(i) == low or item.name:lower() == low or item.title:lower() == low
        or item.title:lower():find(low, 1, true) then
      pick = item
      break
    end
  end
  if not pick then
    return say(string.format(L["No community quest voice called \"%s\". Type /lore communityvoice to see the list."], trimmed))
  end
  local ok, why = CV.Select(pick.name)
  if not ok then return say(string.format("%s: %s.", pick.title, tostring(why))) end
  say(string.format(L["Community quest voice: %s (%s)."], pick.title, pick.language))
end

-- Build the explicit opt-in dropdown row in Options > Audio > Quest dialogue (hidden when 0 packs installed).
function CV.AttachOptions(parent, dropDown, setTip, makeNote, wrapRegion, dropRowLayout, T, relayout)
  local row = CreateFrame("Frame", nil, parent)
  local label = row:CreateFontString(nil, "ARTWORK", T.font.body)
  wrapRegion(label)
  label:SetText(L["Community quest voice"])
  local btn, list = dropDown("LoreForeverCommunityVoicePick", row, 165)
  setTip(btn, L["Community quest voice"],
    L["Optional community quest-voice pack (keyed by quest ID for translation add-ons). Off keeps official narration."])
  local note = makeNote(parent, "", T.font.small, T.color.muted)
  local function choices()
    local ch = { { value = "off", label = L["Off (official narration)"] } }
    for _, item in ipairs(CV.Available()) do
      if item.loadable then
        ch[#ch + 1] = { value = item.name, label = item.title .. " (" .. item.language .. ")", credit = item.credit }
      end
    end
    return ch
  end
  local function update()
    local sel, rec = CV.Selected()
    if sel and rec then
      btn:SetText((rec.title or sel) .. " (" .. packLanguage(rec) .. ")")
      note:SetText(rec.credit or "")
    else
      btn:SetText(L["Off (official narration)"])
      note:SetText("")
    end
  end
  btn:SetScript("OnClick", function()
    local cur = CV.Selected() or "off"
    list.Toggle(choices(), cur, function(ch)
      CV.Select(ch.value == "off" and nil or ch.value)
      update()
      relayout("audio")
    end)
  end)
  update()
  local hasAny = function() return not (ns.lang and ns.lang.edition) and #CV.Available() > 0 end
  return {
    row = row, label = label, btn = btn, list = list, note = note, Update = update,
    rowEntry = {
      frame = row, gapAfter = 4, shown = hasAny,
      place = function(y, w)
        row:Show(); row:ClearAllPoints(); row:SetPoint("TOPLEFT", 0, -y)
        return dropRowLayout(row, label, btn, w)
      end,
    },
    noteShown = function() return hasAny() and note:GetText() ~= nil and note:GetText() ~= "" end,
  }
end
