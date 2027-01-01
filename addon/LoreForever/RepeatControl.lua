-- LOR-2083 (Rev 2, 1A · 2A · 3A): Spotify-style 3-state repeat control for repeatable/daily/weekly quests.
-- Single source of truth for repeatableQuestMode ("once" | "never" | "always"), per-page questtext: heard marking,
-- the 20x20 repeatable-only QuestFrame button (Modern B1 + Classic Stone Pill), and the synced Options -> Audio radio.

local _, ns = ...
local RC = {}
ns.RepeatControl = RC
local function tr(k) return (ns.L and ns.L[k]) or k end

local ICONS = { once = "RepeatOnce", never = "RepeatNever", always = "RepeatAlways" }
local CYCLE = { once = "never", never = "always", always = "once" }
local MODERN = {
  once = {
    bot = { 0.047, 0.094, 0.129, 1 }, top = { 0.075, 0.157, 0.200, 1 },
    rim = { 0.498, 0.878, 0.863, 0.72 }, hi = { 0.65, 0.95, 0.94, 0.34 },
    lo = { 0.0, 0.0, 0.0, 0.72 }, icon = { 0.875, 0.984, 0.973, 1 },
  },
  never = {
    bot = { 0.082, 0.063, 0.039, 1 }, top = { 0.145, 0.114, 0.078, 1 },
    rim = { 0.616, 0.616, 0.616, 0.60 }, hi = { 0.85, 0.73, 0.54, 0.20 },
    lo = { 0.0, 0.0, 0.0, 0.72 }, icon = { 0.847, 0.725, 0.541, 1 },
  },
  always = {
    bot = { 0.133, 0.094, 0.031, 1 }, top = { 0.239, 0.176, 0.071, 1 },
    rim = { 1.0, 0.820, 0.0, 1 }, hi = { 1.0, 0.88, 0.45, 0.42 },
    lo = { 0.0, 0.0, 0.0, 0.72 }, icon = { 1.0, 0.847, 0.400, 1 },
  },
}
local CLASSIC = {
  once = { bg = { 0.059, 0.125, 0.165, 1 }, rim = { 0.498, 0.878, 0.863, 0.72 }, icon = { 0.875, 0.984, 0.973, 1 } },
  never = { bg = { 0.102, 0.078, 0.051, 0.95 }, rim = { 0.616, 0.616, 0.616, 0.60 }, icon = { 0.847, 0.725, 0.541, 1 } },
  always = { bg = { 0.184, 0.133, 0.051, 1 }, rim = { 1.0, 0.820, 0.0, 1 }, icon = { 1.0, 0.847, 0.400, 1 } },
}

local function settings() return (LoreForeverDB and LoreForeverDB.settings) or {} end
local function validMode(m) return m == "once" or m == "never" or m == "always" end
local function rgba(c) return c[1], c[2], c[3], c[4] or 1 end

function RC.Mode()
  local s = settings()
  if validMode(s.repeatableQuestMode) then return s.repeatableQuestMode end
  if s.skipRepeatableQuests == true then return "never" end
  return "once"
end

function RC.SetMode(mode, stopAutoFn)
  if not validMode(mode) then mode = "once" end
  if type(LoreForeverDB) == "table" then
    LoreForeverDB.settings = type(LoreForeverDB.settings) == "table" and LoreForeverDB.settings or {}
    LoreForeverDB.settings.repeatableQuestMode = mode
    LoreForeverDB.settings.skipRepeatableQuests = nil
  end
  if mode == "never" and stopAutoFn then stopAutoFn() end
  if ns.Hooks and ns.Hooks.UpdateQuestPlayButton then ns.Hooks.UpdateQuestPlayButton() end
  local p = ns.Options and ns.Options.panel
  if p and p.SyncRepeatableMode then p.SyncRepeatableMode() end
  return mode
end

function RC.Cycle(stopAutoFn)
  return RC.SetMode(CYCLE[RC.Mode()] or "once", stopAutoFn)
end

-- Auto-play gate shared by Voice.OnQuestFrame (fresh open) and Playlist.lua turnCheck (queued).
function RC.ShouldSkipPage(id, isRepeatable, started)
  if isRepeatable then
    local mode = RC.Mode()
    if mode == "never" then return true end
    if mode == "once" and not started and ns.Voice and ns.Voice.Heard and ns.Voice.Heard(id) then return true end
    return false
  end
  return not started and settings().skipHeard ~= false and ns.Voice and ns.Voice.Heard and ns.Voice.Heard(id) or false
end

function RC.MarkQuestPage(target)
  if not (target and ns.Voice and ns.Voice.ParseQuestClip and ns.Voice.MarkHeard) then return end
  local _, qpart = ns.Voice.ParseQuestClip(target.key)
  if not qpart then return end
  if type(target.id) == "string" and target.id:find("^questtext:") then ns.Voice.MarkHeard(target.id) end
  if target.story and target.story ~= target.key then ns.Voice.MarkHeard(target.story) end
end

function RC.ForQuestFrame()
  local liveId = _G.GetQuestID and _G.GetQuestID()
  local btn = ns.Hooks and ns.Hooks.questDialogButton
  local qid = (type(liveId) == "number" and liveId > 0) and liveId or (btn and btn.quest)
  if qid and ns.Voice and ns.Voice.IsRepeatableQuest and ns.Voice.IsRepeatableQuest(qid) then
    return RC.Mode()
  end
  return false
end

function RC.IsActiveAutoRepeatable()
  local UI = ns.UI
  local t = UI and UI.activeTarget
  local cur = UI and UI.pl and UI.pl.items and UI.pl.items[UI.pl.pos]
  if not (UI and UI.speaking and t) then return false end
  local isAuto = t.started == "auto" or (cur and cur.byItself and t.started ~= "user")
  if not isAuto then return false end
  return t.repeatable == true or (cur and cur.repeatable == true) or false
end

local function dimColor(c, factor)
  return { c[1] * factor, c[2] * factor, c[3] * factor, c[4] or 1 }
end

local styleButton

function RC.Attach(p, size, classic)
  local T = ns.Theme
  local b = CreateFrame("Button", nil, p)
  b:SetSize(size, size)
  b._forceClassic = classic and true or false
  T.AttachPlaque(b, "dark", { forceClassic = classic, static = true })
  local hlInset = classic and 1 or 2
  local hl = b:CreateTexture(nil, "HIGHLIGHT")
  hl:SetPoint("TOPLEFT", hlInset, -hlInset)
  hl:SetPoint("BOTTOMRIGHT", -hlInset, hlInset)
  hl:SetColorTexture(1.0, 0.92, 0.72, 0.14)
  if b.SetHighlightTexture then b:SetHighlightTexture(hl) end
  b._hl = hl
  local icSize = size >= 24 and 16 or 14
  local ic = b:CreateTexture(nil, "OVERLAY")
  ic:SetSize(icSize, icSize)
  ic:SetPoint("CENTER", 0, 0)
  ic:SetTexture(T.PAPER_ART .. ICONS.once)
  local function setPressed(self, down)
    self._pressed = down and true or false
    if p.repeatMode then styleButton(p, p.repeatMode) end
  end
  b:SetScript("OnMouseDown", function(self) setPressed(self, true) end)
  b:SetScript("OnMouseUp", function(self) setPressed(self, false) end)
  b:SetScript("OnHide", function(self) if self._pressed then setPressed(self, false) end end)
  b:SetScript("OnEnter", function(self) if self.onEnter then self.onEnter(self) end end)
  b:SetScript("OnLeave", function(self) if self.onLeave then self.onLeave(self) end end)
  b:Hide()
  p.rep, p.repIcon, p.repW, p.gap = b, ic, size, p.gap or 2
end

styleButton = function(p, mode)
  local b, T = p.rep, ns.Theme
  local isClassic = b._forceClassic or (ns.Appearance and ns.Appearance.ClassicButtons and ns.Appearance.ClassicButtons())
  local pressed = b._pressed and true or false
  if b._hl then
    local hlInset = isClassic and 1 or 2
    b._hl:ClearAllPoints()
    b._hl:SetPoint("TOPLEFT", hlInset, -hlInset)
    b._hl:SetPoint("BOTTOMRIGHT", -hlInset, hlInset)
  end
  if isClassic then
    local c = CLASSIC[mode]
    local bg = pressed and dimColor(c.bg, 0.82) or c.bg
    if b.bevel then for _, t in pairs(b.bevel) do t:SetShown(false) end end
    if b.skinBg then b.skinBg:SetColorTexture(rgba(bg)); b.skinBg:SetShown(true) end
    if b.rim then for _, t in ipairs(b.rim) do t:SetColorTexture(rgba(c.rim)) end end
    p.repIcon:SetTexture(T.PAPER_ART .. ICONS[mode])
    p.repIcon:SetVertexColor(rgba(c.icon))
  else
    local m = MODERN[mode]
    local bot = pressed and dimColor(m.bot, 0.82) or m.bot
    local top = pressed and dimColor(m.top, 0.82) or m.top
    if b.skinBg then T.Gradient(b.skinBg, "VERTICAL", bot, top); b.skinBg:SetShown(true) end
    if b.rim then for _, t in ipairs(b.rim) do t:SetColorTexture(rgba(m.rim)) end end
    if b.bevel then
      local hi = pressed and m.lo or m.hi
      local lo = pressed and { m.hi[1], m.hi[2], m.hi[3], (m.hi[4] or 1) * 0.55 } or m.lo
      b.bevel.top:SetColorTexture(rgba(hi))
      b.bevel.left:SetColorTexture(hi[1], hi[2], hi[3], hi[4] * 0.85)
      b.bevel.bottom:SetColorTexture(rgba(lo))
      b.bevel.right:SetColorTexture(lo[1], lo[2], lo[3], lo[4] * 0.85)
      for _, t in pairs(b.bevel) do t:SetShown(true) end
    end
    p.repIcon:SetTexture(T.PAPER_ART .. ICONS[mode])
    p.repIcon:SetVertexColor(rgba(m.icon))
  end
end

-- Called from Theme.SetPill / setClassicPill. Returns pixel X offset for Play/Add.
function RC.Layout(p, canShow, repeatMode)
  if repeatMode ~= nil then p.repeatMode = (repeatMode and ICONS[repeatMode]) and repeatMode or false end
  if not p.rep then return 0 end
  if not (canShow and p.repeatMode) then
    p.rep:Hide()
    return 0
  end
  p.rep:ClearAllPoints()
  p.rep:SetPoint("TOPLEFT", 0, 0)
  p.rep:SetSize(p.repW, p.h)
  styleButton(p, p.repeatMode)
  p.rep.mode = p.repeatMode
  p.rep:Show()
  return p.repW + (p.gap or 2)
end

function RC.WireQuestButton(p, fromLog, onLeave)
  if fromLog or not p.rep then return end
  local T = ns.Theme
  p.rep:SetScript("OnClick", function(self)
    if ns.Voice and ns.Voice.CycleRepeatableQuestMode then ns.Voice.CycleRepeatableQuestMode() end
    if GameTooltip and GameTooltip.IsOwned and GameTooltip:IsOwned(self) and self.onEnter then self.onEnter(self) end
  end)
  p.rep.onEnter = function(self)
    local mode = RC.Mode()
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    if mode == "never" then
      GameTooltip:AddLine(tr("Repeatable quests: Never auto-play"))
      T.Tip(tr("Skips automatic dialogue even on the first visit. Play still works."), "tipText", true)
      T.Tip(tr("Click to switch to Always auto-play."), "tipDim", true)
    elseif mode == "always" then
      GameTooltip:AddLine(tr("Repeatable quests: Always auto-play"))
      T.Tip(tr("Plays automatically every time you open a repeatable quest."), "tipText", true)
      T.Tip(tr("Click to switch back to Play once."), "tipDim", true)
    else
      GameTooltip:AddLine(tr("Repeatable quests: Play once"))
      T.Tip(tr("Plays automatically once per character, then stays quiet."), "tipText", true)
      T.Tip(tr("Click to switch to Never auto-play."), "tipDim", true)
    end
    GameTooltip:Show()
  end
  p.rep.onLeave = onLeave
end

function RC.BuildOptionsRow(parent, h, relayout)
  local T = ns.Theme
  local row = CreateFrame("Frame", nil, parent)
  local label = row:CreateFontString(nil, "ARTWORK", T.font.control)
  label:SetTextColor(T.rgba(T.color.gold))
  h.wrapRegion(label)
  label:SetPoint("TOPLEFT", 0, 0)
  label:SetText(tr("Repeatable & daily quests"))
  local blockedNote = h.makeNote(row, "", T.font.small, T.color.muted)
  blockedNote:Hide()

  local specs = {
    { value = "once", label = tr("Play once"), tip = tr("Plays automatically once per character, then stays quiet.") },
    { value = "never", label = tr("Never"), tip = tr("Skips automatic dialogue even on the first visit. Play still works.") },
    { value = "always", label = tr("Always"), tip = tr("Plays automatically every time you open a repeatable quest.") },
  }
  local radios = {}
  local function sync()
    local mode = RC.Mode()
    for _, rb in ipairs(radios) do rb:SetChecked(rb.value == mode) end
  end
  for i, sp in ipairs(specs) do
    local rb = h.makeRadio(row, sp.label)
    rb.value = sp.value
    h.setTip(rb, tr("Repeatable & daily quests") .. " · " .. sp.label, sp.tip)
    rb:SetScript("OnClick", function()
      if ns.Voice and ns.Voice.SetRepeatableQuestMode then
        ns.Voice.SetRepeatableQuestMode(sp.value)
      else
        RC.SetMode(sp.value)
      end
      sync()
    end)
    radios[i] = rb
  end

  local blockedReason
  local function setBlocked(reason)
    local changed = blockedReason ~= reason
    blockedReason = reason
    if reason and reason ~= "" then
      label:SetTextColor(T.rgba(T.color.faint))
      for _, rb in ipairs(radios) do rb:Disable(); rb.label:SetTextColor(T.rgba(T.color.faint)) end
      blockedNote:SetText(reason); blockedNote:Show()
    else
      label:SetTextColor(T.rgba(T.color.gold))
      for _, rb in ipairs(radios) do rb:Enable(); rb.label:SetTextColor(T.rgba(T.color.tipText)) end
      blockedNote:SetText(""); blockedNote:Hide()
    end
    if changed and relayout and row:IsShown() then relayout() end
  end

  function row.Layout(w)
    label:SetWidth(math.max(100, w))
    local y = h.strHeight(label, 14) + 4
    local total, widths = 0, {}
    for i, rb in ipairs(radios) do
      widths[i] = h.strWidth(rb.label, 48)
      total = total + 24 + widths[i] + (i > 1 and 12 or 0)
    end
    if total <= w then
      local x, maxH = 0, 22
      for i, rb in ipairs(radios) do
        rb:ClearAllPoints(); rb:SetPoint("TOPLEFT", x, -y)
        rb.label:SetWidth(widths[i] + 4)
        maxH = math.max(maxH, h.strHeight(rb.label, 14) + 4)
        x = x + 24 + widths[i] + 12
      end
      y = y + maxH
    else
      for _, rb in ipairs(radios) do
        rb:ClearAllPoints(); rb:SetPoint("TOPLEFT", 2, -y)
        rb.label:SetWidth(math.max(100, w - 28))
        y = y + math.max(22, h.strHeight(rb.label, 14) + 6)
      end
    end
    if blockedNote:IsShown() then
      blockedNote:ClearAllPoints(); blockedNote:SetPoint("TOPLEFT", 0, -(y + 2))
      blockedNote:SetWidth(math.max(100, w))
      y = y + h.strHeight(blockedNote, 13) + 4
    end
    row:SetSize(w, y)
    return y
  end

  return { row = row, label = label, radios = radios, Sync = sync, SetBlocked = setBlocked, blockedNote = blockedNote }
end
