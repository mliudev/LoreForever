-- Compact Upward Floating Mini-Playlist Popover (LOR-1762 4A).
-- Separated from Player.lua (loaded immediately after Player.lua in LoreForever.xml).
-- Opens cleanly above LoreForeverMiniPlayer (or below near the top edge) using native UI-Tooltip-Border chrome,
-- keeping Your Chronicle closed until the player explicitly clicks "Book".

local _, ns = ...
local UI = ns.UI
local L = ns.L
local T = ns.Theme

local GOLD, GREY, WHITE = T.code.gold, T.code.grey, T.code.white
local function esc(s) return UI._esc(s) end
local function screenSize() return UI._screenSize() end
local function TextButton(...) return UI.TextButton(...) end
local function Muted(...) return UI._muted(...) end
local function PanelButton(...) return UI._panelButton(...) end

local MINI_QUEUE_W = 304
local MINI_ROW_H = 34
local MINI_ROW_COMPACT_H = 22
local MINI_LIST_MAX_H = 154   -- room for ~4.5-5 rows before scrolling, keeping total height compact (~256px max)

local function fitButton(b, min, max)
  local tw = b.GetTextWidth and tonumber((b:GetTextWidth()))
  local w = math.max(min, (tw or min - 20) + 20)
  if max then w = math.min(max, w) end
  b:SetWidth(w)
end

function UI.PlaceMiniQueue()
  local mp, mini = UI.miniQueue, UI.mini
  if not (mp and mini and mp:IsShown() and mini:IsShown()) then return end
  local w = tonumber((mp:GetWidth())) or MINI_QUEUE_W
  local h = tonumber((mp:GetHeight())) or 180
  local sw, sh = screenSize()
  local top = mini.GetTop and tonumber((mini:GetTop()))
  local left = mini.GetLeft and tonumber((mini:GetLeft()))
  local above = not (top and sh and (top + h + 12 > sh))
  local rightAlign = left and sw and (left + w + 8 > sw)
  local ptV, relV, dy = above and "BOTTOM" or "TOP", above and "TOP" or "BOTTOM", above and 6 or -6
  local ptH, relH = rightAlign and "RIGHT" or "LEFT", rightAlign and "RIGHT" or "LEFT"
  mp:ClearAllPoints()
  mp:SetPoint(ptV .. ptH, mini, relV .. relH, 0, dy)
  if ns.Subtitles and ns.Subtitles.frame and ns.Subtitles.frame:IsShown() and ns.Subtitles.Place then
    ns.Subtitles.Place()
  end
end

local function miniQueueRow(i)
  local M = UI.miniQueueUI
  local row = M.rows[i]
  if row then return row end
  row = TextButton(M.content, MINI_QUEUE_W - 24, MINI_ROW_H, T.font.small, nil, false)
  if row.text.SetWordWrap then row.text:SetWordWrap(false) end
  row:SetScript("OnClick", function(self)
    if self.index then UI.PlaylistJump(self.index) end
  end)
  row:SetScript("OnEnter", function(self)
    if not self.index then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    T.Tip(self.full, "tipText", true)
    T.Tip(L["Click to play this now"], "tipDim")
    GameTooltip:Show()
  end)
  row:SetScript("OnLeave", function() GameTooltip:Hide() end)
  local function small(art, onClick, tip, flip)
    local b = CreateFrame("Button", nil, row)
    b:SetSize(18, 18)
    local sign = b:CreateTexture(nil, "ARTWORK")
    sign:SetTexture(T.PAPER_ART .. art)
    sign:SetSize(11, 11)
    sign:SetPoint("CENTER")
    if flip then sign:SetTexCoord(0, 1, 1, 0) end
    sign:SetVertexColor(T.rgba(T.color.gold))
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    T.Fill(hl, "hover")
    b:SetScript("OnClick", function(self) onClick(self.index) end)
    b:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:AddLine(tip)
      GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return b
  end
  row.remove = small("Cross", function(at) UI.PlaylistRemove(at) end, L["Remove from playlist"])
  row.remove:SetPoint("RIGHT", row, "RIGHT", -2, 0)
  row.down = small("Up", function(at) UI.PlaylistMove(at, 1) end, L["Move down"], true)
  row.down:SetPoint("RIGHT", row.remove, "LEFT", -2, 0)
  row.up = small("Up", function(at) UI.PlaylistMove(at, -1) end, L["Move up"])
  row.up:SetPoint("RIGHT", row.down, "LEFT", -2, 0)
  row.sub = Muted(row:CreateFontString(nil, "OVERLAY", T.font.small))
  if row.sub.SetWordWrap then row.sub:SetWordWrap(false) end
  row.sub:SetJustifyH("LEFT")
  row.div = T.Area(row, "divider", "ARTWORK")
  row.div:SetHeight(1)
  row.div:SetPoint("BOTTOMLEFT", 4, 0)
  row.div:SetPoint("BOTTOMRIGHT", -4, 0)
  M.rows[i] = row
  return row
end

function UI.CreateMiniPlaylist()
  if UI.miniQueue then return UI.miniQueue end
  local mp = T.Backdrop(CreateFrame("Frame", "LoreForeverMiniPlaylist", UIParent, T.BACKDROP_TEMPLATE), "dock")
  mp:SetSize(MINI_QUEUE_W, 180)
  mp:SetFrameStrata("MEDIUM")
  if UI.mini then mp:SetFrameLevel((UI.mini:GetFrameLevel() or 1) + 5) end
  mp:SetClampedToScreen(true)
  mp:EnableMouse(true)
  local bg = T.Area(mp, "dock")
  bg:SetPoint("TOPLEFT", 2, -2)
  bg:SetPoint("BOTTOMRIGHT", -2, 2)

  -- Header: title on left; Clear, Book, × on right.
  local close = CreateFrame("Button", nil, mp)
  close:SetSize(20, 20)
  close:SetPoint("TOPRIGHT", -7, -7)
  local cSign = close:CreateTexture(nil, "ARTWORK")
  cSign:SetTexture(T.PAPER_ART .. "Cross")
  cSign:SetSize(11, 11)
  cSign:SetPoint("CENTER")
  cSign:SetVertexColor(T.rgba(T.color.gold))
  local cHl = close:CreateTexture(nil, "HIGHLIGHT")
  cHl:SetAllPoints()
  T.Fill(cHl, "hover")
  close:SetScript("OnClick", function() UI.ShowMiniQueue(false) end)
  close:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine(L["Close"])
    GameTooltip:Show()
  end)
  close:SetScript("OnLeave", function() GameTooltip:Hide() end)

  local bookBtn = PanelButton(mp)
  bookBtn:SetHeight(20)
  bookBtn:SetText(L["Book"])
  fitButton(bookBtn, 48, 86)
  bookBtn:SetPoint("RIGHT", close, "LEFT", -4, 0)
  bookBtn:SetScript("OnClick", function()
    UI.ShowMiniQueue(false)
    if UI.frame and not UI.frame:IsShown() then UI.frame:Show() end
    UI.ShowQueue(true)
  end)
  bookBtn:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine(L["Open Your Chronicle"])
    GameTooltip:Show()
  end)
  bookBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

  local clearBtn = PanelButton(mp)
  clearBtn:SetHeight(20)
  clearBtn:SetText(L["Clear"])
  fitButton(clearBtn, 48, 86)
  clearBtn:SetPoint("RIGHT", bookBtn, "LEFT", -4, 0)
  clearBtn:SetScript("OnClick", function() UI.QueueClearAll() end)
  clearBtn:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine(L["Empty the playlist"])
    GameTooltip:Show()
  end)
  clearBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

  local head = mp:CreateFontString(nil, "OVERLAY", T.font.small)
  head:SetTextColor(T.rgba(T.color.gold))
  head:SetPoint("LEFT", mp, "TOPLEFT", 10, -17)
  head:SetPoint("RIGHT", clearBtn, "LEFT", -6, 0)
  head:SetJustifyH("LEFT")
  if head.SetWordWrap then head:SetWordWrap(false) end

  local topDiv = T.Area(mp, "divider", "ARTWORK")
  topDiv:SetHeight(1)
  topDiv:SetPoint("TOPLEFT", 8, -32)
  topDiv:SetPoint("TOPRIGHT", -8, -32)

  -- Now playing highlight card
  local now = TextButton(mp, MINI_QUEUE_W - 16, 40, T.font.small, T.color.now, false)
  now:ClearAllPoints()
  now:SetPoint("TOPLEFT", mp, "TOPLEFT", 8, -38)
  now:SetPoint("TOPRIGHT", mp, "TOPRIGHT", -8, -38)
  now:SetHeight(40)
  now.outline = T.Outline(now, "rim")
  local nowPlay = T.RoundButton(now, 24)
  nowPlay:SetPoint("RIGHT", now, "RIGHT", -6, 0)
  nowPlay:SetScript("OnClick", function()
    if UI.PlayerSolo() then UI.PlayerPlay() else UI.PlaylistToggle() end
  end)
  nowPlay:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine(self.tip or L["Play"])
    GameTooltip:Show()
  end)
  nowPlay:SetScript("OnLeave", function() GameTooltip:Hide() end)
  now.text:ClearAllPoints()
  now.text:SetPoint("TOPLEFT", 8, -5)
  now.text:SetPoint("RIGHT", nowPlay, "LEFT", -6, 0)
  now.text:SetHeight(15)
  if now.text.SetWordWrap then now.text:SetWordWrap(false) end
  local nowSub = Muted(now:CreateFontString(nil, "OVERLAY", T.font.small))
  nowSub:SetPoint("TOPLEFT", now.text, "BOTTOMLEFT", 0, -2)
  nowSub:SetPoint("RIGHT", nowPlay, "LEFT", -6, 0)
  nowSub:SetHeight(14)
  nowSub:SetJustifyH("LEFT")
  if nowSub.SetWordWrap then nowSub:SetWordWrap(false) end
  now:SetScript("OnClick", function()
    if UI.PlayerSolo() then UI.PlayerPlay() else UI.PlaylistToggle() end
  end)
  now:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    T.Tip(self.full or "", "tipText", true)
    local solo = UI.PlayerSolo()
    T.Tip(solo and (UI.speaking and L["Click to pause"] or L["Resume starts at the previous audio segment."])
      or (UI.pl.state == "playing" and L["Click to pause"] or L["Click to play it from the start"]), "tipDim")
    GameTooltip:Show()
  end)
  now:SetScript("OnLeave", function() GameTooltip:Hide() end)

  -- Scrollable Up Next list (shows up to ~5 items, scrolls smoothly if more)
  local sf = CreateFrame("ScrollFrame", "LoreForeverMiniPlaylistScroll", mp, "UIPanelScrollFrameTemplate")
  sf:SetPoint("TOPLEFT", 8, -84)
  sf:SetPoint("BOTTOMRIGHT", mp, "BOTTOMRIGHT", -24, 24)
  local content = CreateFrame("Frame", nil, sf)
  content:SetSize(MINI_QUEUE_W - 34, 40)
  sf:SetScrollChild(content)
  local bar = sf.ScrollBar or _G["LoreForeverMiniPlaylistScrollScrollBar"]
  if type(bar) == "table" then
    for _, k in ipairs({ "ScrollUpButton", "ScrollDownButton" }) do
      local b = bar[k] or _G["LoreForeverMiniPlaylistScrollScrollBar" .. k]
      if b then b:SetAlpha(0); if b.EnableMouse then b:EnableMouse(false) end end
    end
  end

  -- Empty state
  local empty = CreateFrame("Frame", nil, mp)
  empty:SetPoint("TOPLEFT", 10, -38)
  empty:SetPoint("BOTTOMRIGHT", -10, 10)
  local e1 = Muted(empty:CreateFontString(nil, "OVERLAY", T.font.small))
  e1:SetPoint("TOP", 0, -10)
  e1:SetWidth(MINI_QUEUE_W - 24)
  e1:SetJustifyH("CENTER")
  e1:SetText(L["Your playlist is empty."])
  local go = PanelButton(empty)
  go:SetHeight(22)
  go:SetText(L["Open Found"])
  fitButton(go, 96)
  go:SetPoint("TOP", e1, "BOTTOM", 0, -8)
  go:SetScript("OnClick", function()
    UI.ShowMiniQueue(false)
    if UI.frame and not UI.frame:IsShown() then UI.frame:Show() end
    UI.ShowTab("found")
  end)
  empty:Hide()

  local footDiv = T.Area(mp, "divider", "ARTWORK")
  footDiv:SetHeight(1)
  footDiv:SetPoint("BOTTOMLEFT", 8, 22)
  footDiv:SetPoint("BOTTOMRIGHT", -8, 22)
  local foot = Muted(mp:CreateFontString(nil, "OVERLAY", T.font.small))
  foot:SetPoint("BOTTOMLEFT", 10, 6)
  foot:SetPoint("BOTTOMRIGHT", -10, 6)
  foot:SetJustifyH("LEFT")
  if foot.SetWordWrap then foot:SetWordWrap(false) end
  foot:SetText(L["Click track to jump"])

  mp:HookScript("OnHide", function()
    if UI.mini and UI._updatePlayer then UI._updatePlayer(UI.mini) end
    if ns.Subtitles then
      ns.Subtitles.Wake()
      if ns.Subtitles.frame and ns.Subtitles.frame:IsShown() and ns.Subtitles.Place then ns.Subtitles.Place() end
    end
  end)
  mp:Hide()
  if type(UISpecialFrames) == "table" then table.insert(UISpecialFrames, "LoreForeverMiniPlaylist") end
  UI.miniQueue = mp
  UI.miniQueueUI = { frame = mp, head = head, clear = clearBtn, book = bookBtn, close = close,
    now = now, nowPlay = nowPlay, nowSub = nowSub, scroll = sf, content = content, empty = empty,
    footDiv = footDiv, foot = foot, rows = {} }
  return mp
end

function UI.RefreshMiniPlaylist()
  local M = UI.miniQueueUI
  if not M then return end
  local mp, pl = M.frame, UI.pl
  local n, cur = #pl.items, pl.items[pl.pos]
  local solo = UI.PlayerSolo()
  local hasNow = solo ~= nil or cur ~= nil
  local hasList = n > 0 or solo ~= nil

  M.clear:SetShown(hasList)
  M.head:ClearAllPoints()
  M.head:SetPoint("LEFT", mp, "TOPLEFT", 10, -17)
  M.head:SetPoint("RIGHT", hasList and M.clear or M.book, "LEFT", -6, 0)
  M.head:SetText(n > 0 and string.format(L["Queue (%d)"], n) or L["Playlist"])

  M.now:SetShown(hasNow)
  M.scroll:SetShown(hasList)
  M.footDiv:SetShown(hasList)
  M.foot:SetShown(hasList)
  M.empty:SetShown(not hasList)

  if not hasList then
    for _, r in ipairs(M.rows) do r:Hide() end
    mp:SetHeight(108)
    UI.PlaceMiniQueue()
    return
  end

  if solo then
    M.now.full = solo.label
    M.now.text:SetText(GOLD .. esc(solo.label) .. "|r")
    local statusText = UI.speaking and L["Now playing"] or L["Paused"]
    local transport = UI.TransportState()
    if transport and transport.duration and transport.duration > 0 then
      local function stamp(s) return string.format("%d:%02d", math.floor(s / 60), math.floor(s % 60)) end
      statusText = statusText .. " · " .. stamp(transport.offset) .. " / " .. stamp(transport.duration)
    end
    M.nowSub:SetText(statusText)
  elseif cur then
    M.now.full = cur.label
    M.now.text:SetText(GOLD .. esc(cur.label) .. "|r")
    local stateText = pl.state == "playing" and L["Now playing"] or (pl.state == "waiting" and L["Plays next"] or L["Paused"])
    local tag = UI.RowTag(cur, nil, pl.state == "paused" and not UI.speaking)
    M.nowSub:SetText(tag and (stateText .. " · " .. esc(tag)) or stateText)
  end
  if hasNow then
    local lbl, tip = UI.NowPlayLabelAndTip()
    M.nowPlay.tip = tip
    T.SetIcon(M.nowPlay, lbl == L["Pause"] and "pause" or (lbl == L["Stop"] and "stop" or "play"))
  end

  local stoppedFrom = pl.state == "paused" and n > 0 and (pl.holdAt and UI.PlaylistIndex(pl.holdAt.id) or pl.pos) or nil
  local startIdx = math.max(1, solo and pl.pos or pl.pos + 1)
  local specs = {}
  for i = startIdx, n do specs[#specs + 1] = { index = i } end
  if #specs == 0 then specs[1] = { note = L["Nothing after this one."] } end

  local listTop = hasNow and 84 or 38
  local scrollBar = M.scroll.ScrollBar or _G["LoreForeverMiniPlaylistScrollScrollBar"]
  local estY = 0
  for _, s in ipairs(specs) do
    local item = s.index and pl.items[s.index]
    local tag = item and UI.RowTag(item, nil, stoppedFrom and s.index and s.index >= stoppedFrom)
    estY = estY + (s.note and MINI_ROW_COMPACT_H or (tag and MINI_ROW_H or MINI_ROW_COMPACT_H))
  end
  local needsScroll = estY > MINI_LIST_MAX_H
  local rowW = needsScroll and (MINI_QUEUE_W - 34) or (MINI_QUEUE_W - 22)
  M.scroll:ClearAllPoints()
  M.scroll:SetPoint("TOPLEFT", 8, -listTop)
  M.scroll:SetPoint("BOTTOMRIGHT", mp, "BOTTOMRIGHT", needsScroll and -24 or -8, 24)
  M.content:SetWidth(rowW)
  if type(scrollBar) == "table" then scrollBar:SetShown(needsScroll) end

  local y = 0
  for r, s in ipairs(specs) do
    local row = miniQueueRow(r)
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", 0, -y)
    row:SetWidth(rowW)
    row.index = s.index
    local item = s.index and pl.items[s.index]
    row.full = item and item.label
    row:EnableMouse(item ~= nil)
    local upcoming = item ~= nil
    row.up:SetShown(upcoming and s.index > pl.pos + 1 or false)
    row.down:SetShown(upcoming and s.index > pl.pos and s.index < n or false)
    row.remove:SetShown(upcoming or false)
    row.up.index, row.down.index, row.remove.index = s.index, s.index, s.index
    local tag = item and UI.RowTag(item, nil, stoppedFrom and s.index and s.index >= stoppedFrom)
    local h = s.note and MINI_ROW_COMPACT_H or (tag and MINI_ROW_H or MINI_ROW_COMPACT_H)
    row:SetHeight(h)
    row.text:ClearAllPoints()
    row.text:SetPoint("TOPLEFT", 4, -3)
    row.text:SetPoint("TOPRIGHT", upcoming and -64 or -4, -3)
    row.text:SetHeight(15)
    row.sub:ClearAllPoints()
    row.sub:SetPoint("TOPLEFT", row.text, "BOTTOMLEFT", 0, -1)
    row.sub:SetPoint("TOPRIGHT", upcoming and -64 or -4, -19)
    row.sub:SetShown(tag and true or false)
    row.sub:SetText(tag and esc(tag) or "")
    row.div:SetShown(r < #specs)
    if s.note then
      row.text:SetText(GREY .. esc(s.note) .. "|r")
    else
      row.text:SetText(WHITE .. esc(item.label) .. "|r")
    end
    row:Show()
    y = y + h
  end
  for r = #specs + 1, #M.rows do M.rows[r]:Hide() end
  M.content:SetHeight(math.max(y, 10))

  local listH = math.min(MINI_LIST_MAX_H, math.max(24, y))
  mp:SetHeight(listTop + listH + 28)
  if M.scroll.SetVerticalScroll then
    if not needsScroll then
      M.scroll:SetVerticalScroll(0)
    else
      local curScroll = tonumber(M.scroll.GetVerticalScroll and M.scroll:GetVerticalScroll()) or 0
      local maxScroll = math.max(0, y - listH)
      if curScroll > maxScroll then M.scroll:SetVerticalScroll(maxScroll) end
    end
  end
  UI.PlaceMiniQueue()
end

function UI.ShowMiniQueue(show)
  if show then
    if not (UI.mini and UI.mini:IsShown()) then return end
    if UI.mini.menu then UI.mini.menu:Hide() end
    local mp = UI.CreateMiniPlaylist()
    if not mp:IsShown() then ns.Log.Use("tab", "queue") end
    mp:Show()
    UI.RefreshMiniPlaylist()
  elseif UI.miniQueue then
    UI.miniQueue:Hide()
  end
  if UI.mini and UI._updatePlayer then UI._updatePlayer(UI.mini) end
  if ns.Subtitles then
    ns.Subtitles.Wake()
    if ns.Subtitles.frame and ns.Subtitles.frame:IsShown() and ns.Subtitles.Place then ns.Subtitles.Place() end
  end
end
