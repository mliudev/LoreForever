-- The quiet voice button (LOR-1348; Mike, 11/9: "Build both"): where a free download has the voice for a quest page or a
-- story, its play button shows dimmed with a small gold arrow (T.SetPillOffer), and goes by itself once the voice is in
-- the add-on list. Players who came through CurseForge never see the site's Downloads page, and a voice they don't have
-- is otherwise just missing. Voice.QuestDownload and Voice.StoryDownload decide whether a download really has it, so
-- the button never promises a recording that isn't out. Add-ons can't open web pages: a click shows the link to copy.
-- Right-click hides them all for good; a tick beside Get more voices in Options brings them back. One chat line, once
-- per account, says what it is, the first time one shows outside a fight or an instance.
local _, ns = ...
local L = ns.L

local VoiceOffer = {}
ns.VoiceOffer = VoiceOffer

local function S() return LoreForeverDB.settings end
local function sameLang(a, b) return (a or "enUS"):sub(1, 2) == (b or "enUS"):sub(1, 2) end

-- True when loreforeverwow.com/downloads has live house voice packs for `locale` (from ns.DB.livePacks).
function VoiceOffer.HasLocaleDownloads(locale)
  local live = ns.DB and ns.DB.livePacks
  if type(live) ~= "table" or type(locale) ~= "string" or sameLang(locale, "enUS") then return false end
  return (live["LoreForever_Voice_Default_" .. locale] or live["LoreForever_Voice_Female_" .. locale]) and true or false
end

-- Non-English locale to pre-select on /downloads?lang=<locale>, or nil for ordinary English sessions / editions.
function VoiceOffer.TargetLocale()
  if ns.lang and ns.lang.edition then return nil end
  local reading = (ns.Voice and ns.Voice.ReadingLocale and ns.Voice.ReadingLocale()) or (ns.lang and ns.lang.locale) or "enUS"
  if not sameLang(reading, "enUS") then return reading end
  local wanted = ns.Lang and ns.Lang.Wanted and ns.Lang.Wanted()
  if wanted and not sameLang(wanted, "enUS") and VoiceOffer.HasLocaleDownloads(wanted) then return wanted end
  return nil
end

-- Downloads page URL: pre-selects the player's foreign language when applicable, stays bare for English.
function VoiceOffer.DownloadsUrl(locale)
  local base = (ns.Voice and ns.Voice.DOWNLOADS) or "loreforeverwow.com/downloads"
  local loc = locale or VoiceOffer.TargetLocale()
  if loc and not sameLang(loc, "enUS") then return base .. "?lang=" .. loc end
  return base
end

-- True when any installed voice pack belongs to `locale` (exact match so esES/esMX and zhCN/zhTW stay distinct).
local function hasVoiceForLocale(locale)
  if not (ns.Packs and ns.Packs.List) then return false end
  for _, rec in ipairs(ns.Packs.List("voice")) do
    if rec.locale == locale and rec.loadable ~= false and not rec.name:find("_Transport_", 1, true) then return true end
  end
  return false
end

-- Foreign-language equivalent of Voice.PackGaps: compares installed packs against all live packs for (base, locale)
-- in ns.DB.livePacks so partial CurseForge installs never falsely read "Complete" and trigger the Willo 1-click tip.
function VoiceOffer.ForeignPackGaps(base, locale)
  local live = ns.DB and ns.DB.livePacks
  if type(live) ~= "table" or type(base) ~= "string" or type(locale) ~= "string" then return nil end
  local tail = "_" .. locale
  local total, missing = 0, 0
  for folder, ok in pairs(live) do
    if ok and folder:sub(1, #base) == base and folder:sub(-#tail) == tail then
      local mid = folder:sub(#base + 1, #folder - #tail)
      if mid == "" or mid:sub(1, 1) == "_" then
        total = total + 1
        if not (ns.Packs and ns.Packs.Get(folder)) then missing = missing + 1 end
      end
    end
  end
  if total == 0 then return nil end
  if missing == 0 then return {}, nil end
  return { string.format(L["More packs at %s"], VoiceOffer.DownloadsUrl(locale)) }, nil
end

-- Foreign-language equivalent of Voice.StoryDownload: resolves the authoritative localized pack part from
-- ns.DB.localeClipPack (pack_builder.LOCALE_MORE + localePack overrides) / ns.DB.clipPack, falling back to the
-- locale's base pack only when that locale doesn't ship a split pack for the part (e.g. single-pack ukUA).
function VoiceOffer.ForeignStoryDownload(voice, locale, key)
  local live = ns.DB and ns.DB.livePacks
  if type(live) ~= "table" or type(voice) ~= "string" or type(locale) ~= "string" then return false end
  if not (ns.DB.clipHash and ns.DB.clipHash[key]) then return false end
  local function need(folder) return live[folder] and not (ns.Packs and ns.Packs.Get(folder)) end
  local part = ns.DB.localeClipPack and ns.DB.localeClipPack[key]
  if part == nil then part = ns.DB.clipPack and ns.DB.clipPack[key] end
  if type(part) == "string" then
    local split = voice .. "_" .. part .. "_" .. locale
    if live[split] then return need(split) and true or false end
  end
  return need(voice .. "_" .. locale) and true or false
end

-- True when a foreign-language player lacks voice packs in their language (keeps Options' Willo tip visible).
function VoiceOffer.HasForeignGaps()
  local loc = VoiceOffer.TargetLocale()
  return loc and VoiceOffer.HasLocaleDownloads(loc) and not hasVoiceForLocale(loc) or false
end

-- Once per account per foreign locale: tell players on a foreign WoW client with zero voice packs for their language
-- where to download them (respecting Narration pack hints, narration off, and contributor editions).
function VoiceOffer.NoticeForeignClient()
  if ns.lang and ns.lang.edition then return end
  if ns.Voice and (ns.Voice.toldLanguage or (ns.Voice.LanguageGap and ns.Voice.LanguageGap())) then return end
  local s = S()
  if not s or s.packHints == false then return end
  if ns.Voice and ns.Voice.Current and ns.Voice.Current() == "none" then return end
  local loc = VoiceOffer.TargetLocale()
  if not (loc and VoiceOffer.HasLocaleDownloads(loc)) then return end
  if hasVoiceForLocale(loc) then return end
  if s.foreignVoiceNoted == loc then return end
  s.foreignVoiceNoted = loc
  local name = (ns.Voice and ns.Voice.LanguageName and ns.Voice.LanguageName(loc)) or loc
  ns.Voice._say(string.format(
    L["%s voices are free at %s (or install all packs in one click with Willo: /lore willo)."],
    name, VoiceOffer.DownloadsUrl(loc)))
end

function VoiceOffer.Enabled() return S().voiceOffers ~= false end

-- "quest" for a quest page a download has (qid, its page kind and game level; text: the words to check, the quest
-- window's when left out), else nil.
function VoiceOffer.ForQuest(qid, kind, level, text)
  if not VoiceOffer.Enabled() then return nil end
  local ok, has = pcall(ns.Voice.QuestDownload, qid, kind, level, text)
  return ok and has and "quest" or nil
end

-- "story" for a story a download has, else nil.
function VoiceOffer.ForStory(key)
  if not VoiceOffer.Enabled() then return nil end
  local ok, has = pcall(ns.Voice.StoryDownload, key)
  return ok and has and "story" or nil
end

-- A button of this kind is on screen: the one explaining line, unless it's been said.
function VoiceOffer.Showing(kind)
  local s = S()
  if s.voiceOfferExplained then return end
  if InCombatLockdown and InCombatLockdown() then return end
  if IsInInstance then
    local ok, inside = pcall(IsInInstance)
    if ok and inside then return end
  end
  s.voiceOfferExplained = true
  DEFAULT_CHAT_FRAME:AddMessage("|cffffd100Lore Forever:|r " .. (kind == "quest"
    and L["A dimmed play button means that quest has a free voice to download. Hover it for the link."]
    or L["A dimmed play button means that story has a free voice to download. Hover it for the link."]))
end

-- Every button on screen looks again (Right-click, the Options tick). Nothing that's playing stops.
local function refresh()
  if ns.Hooks and ns.Hooks.UpdateQuestPlayButton then ns.Hooks.UpdateQuestPlayButton() end
  if ns.UI and ns.UI.frame and ns.UI.UpdateListen then ns.UI.UpdateListen() end
  if ns.Page and ns.Page.RefreshOffer then ns.Page.RefreshOffer() end
end

function VoiceOffer.SetEnabled(on)
  S().voiceOffers = on and true or false
  if not on and VoiceOffer.box then VoiceOffer.box:Hide() end
  refresh()
end

local box
local function createBox()
  local T = ns.Theme
  local f = T.Window("LoreForeverMoreVoices", UIParent, L["More voices"])
  f:SetSize(420, 130)
  f:SetFrameStrata("DIALOG")
  table.insert(UISpecialFrames, "LoreForeverMoreVoices")
  local how = f:CreateFontString(nil, "OVERLAY", T.font.body)
  how:SetPoint("TOPLEFT", 18, -34)
  how:SetPoint("RIGHT", -18, 0)
  how:SetJustifyH("LEFT")
  -- The link can't be edited: typing puts it back, so a stray key never breaks it.
  local eb = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
  eb:SetSize(376, 24)
  eb:SetPoint("TOPLEFT", how, "BOTTOMLEFT", 6, -8)
  eb:SetAutoFocus(false)
  T.SetChatFont(eb)
  local function fill()
    eb:SetText(VoiceOffer.DownloadsUrl())
    eb:SetCursorPosition(0)
    eb:HighlightText()
  end
  eb:SetScript("OnTextChanged", function(_, user) if user then fill() end end)
  eb:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
  eb:SetScript("OnMouseUp", function(self) self:HighlightText() end)
  eb:SetScript("OnEscapePressed", function() f:Hide() end)
  local after = f:CreateFontString(nil, "OVERLAY", T.font.hintSmall)
  after:SetPoint("BOTTOMLEFT", 18, 14)
  after:SetText(L["Installed it? Type /reload."])
  f:SetScript("OnShow", function()
    fill()
    eb:SetFocus()
  end)
  f:SetScript("OnHide", function() eb:ClearFocus() end)
  T.Movable(f, "moreVoices", { "TOP", 0, -140 })
  f.how = how
  f:Hide()
  return f
end

local function showBox()
  box = box or createBox()
  VoiceOffer.box = box
  local mac = IsMacClient and IsMacClient()
  box.how:SetText(mac and L["Press Cmd+C, then paste it into your browser."]
    or L["Press Ctrl+C, then paste it into your browser."])
  box:Show()
end

function VoiceOffer.Click(button)
  GameTooltip:Hide()
  if button == "RightButton" then return VoiceOffer.SetEnabled(false) end
  showBox()
end

function VoiceOffer.Tip(owner, kind)
  GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
  GameTooltip:AddLine("Lore Forever")
  GameTooltip:AddLine(kind == "quest" and L["A voice for this quest is a free download."]
    or L["A voice for this story is a free download."], 1, 1, 1)
  ns.Theme.Tip(L["Click for the link. Right-click to hide these."], "tipDim", true)
  GameTooltip:Show()
end
