-- Playlist drawer view and mini/docked audio player bar.
-- Separated from UI.lua (loaded after Playlist.lua).

local _, ns = ...
local UI = ns.UI
local L = ns.L
local T = ns.Theme

local GOLD, GREY, WHITE, INK, INK_ACCENT, INK_FADED = T.code.gold, T.code.grey, T.code.white, T.code.ink, T.code.inkAccent, T.code.inkFaded
local SIDE_W, DOCK_H = UI.SIDE_W, UI.DOCK_H
local PLAYER_H, STATUS_H, DOCK_PLAYER_H = UI.PLAYER_H, UI.STATUS_H, UI.DOCK_PLAYER_H
local function faqID(key, idx) return ns.Lang.FaqID(key, idx) end
local function faqIndex(key, original) return ns.Lang.FaqIndex(key, original) end
local function esc(s) return UI._esc(s) end
local function settings() return UI._settings() end
local function screenSize() return UI._screenSize() end
local function TextButton(...) return UI.TextButton(...) end
local function Header(...) return UI.Header(...) end
local function Area(...) return UI._area(...) end
local function Muted(...) return UI._muted(...) end
local function Faint(...) return UI._faint(...) end
local function PanelButton(...) return UI._panelButton(...) end
local function Mark(...) return UI._mark(...) end
local function MarkLit(...) return UI._markLit(...) end
local function held() return UI._held() end
local function itemTarget(it) return UI._itemTarget(it) end
local function note(text) return UI._note(text) end
local function showToast(text) return UI._showToast(text) end

-- The queue (LOR-1762 3A): opens in the wide right reading pane, preserving the left navigation sidebar.
-- Shows what's playing, what's next (reorder, remove, Clear all), and what already played.
local PL_ROW = 26
local SUB_H = 14   -- a row's second line, its grey words (UI.RowTag)
local ROW_GAP = 4
local QUEUE_SEARCH_FROM = 6   -- the queue gets a search box once it holds more than this

local function queuePaneWidth()
  local w = UI.plView and tonumber((UI.plView:GetWidth())) or 0
  if w <= 0 then
    local fw = UI.frame and tonumber((UI.frame:GetWidth())) or 820
    w = fw - ((UI.CHAT_X or (SIDE_W + 14)) - 4) - (UI.BOOK_R or 36)
  end
  return math.max(320, w)
end

local function queueRowWidth()
  return math.max(240, queuePaneWidth() - 44)
end

local function queueBackLabel()
  local tab = UI.tab
  if tab == "found" then return "\226\128\185 " .. string.format(L["Back to %s"], L["Found"])
  elseif tab == "here" then return "\226\128\185 " .. L["Back to the conversation"]
  elseif tab == "road" then return "\226\128\185 " .. L["Back to the Road"]
  elseif tab == "story" then return "\226\128\185 " .. L["Back to Storylines"]
  end
  return L["Back"]
end

function UI.NowPlayLabelAndTip()
  local pl, playing = UI.pl, UI.speaking
  local transport = UI.TransportState()
  if UI.PlayerSolo() then
    if playing then
      return transport and L["Pause"] or L["Stop"], transport and L["Pause"] or L["Stop narration"]
    end
    return L["Play"], L["Resume starts at the previous audio segment."]
  end
  if pl.state == "playing" then
    return transport and L["Pause"] or L["Stop"], transport and L["Pause your playlist"] or L["Stop narration"]
  end
  return transport and L["Play"] or L["Restart"],
    transport and L["Resume starts at the previous audio segment."] or L["Click to play it from the start"]
end

function UI.CreatePlaylist(view)
  -- Right-page parchment covering the right reading pane (matching History, Found and Journey) while the left
  -- sidebar stays visible and interactive.
  T.Parchment(view, "right")
  T.CoverChat(view)
  -- What's written on it goes on a frame over it (a frame's own text and lines draw under its child frames).
  local page = CreateFrame("Frame", nil, view)
  page:SetAllPoints(view)

  local close = PanelButton(view, "paper")
  close:SetHeight(22)
  close:SetPoint("TOPRIGHT", view, "TOPRIGHT", -14, -6)
  close:SetFrameLevel((view:GetFrameLevel() or 1) + 5)
  close:SetText(L["Back"])
  close:SetWidth(90)
  close:SetScript("OnClick", function() UI.ShowQueue(false) end)
  close:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine(L["Close"])
    GameTooltip:Show()
  end)
  close:SetScript("OnLeave", function() GameTooltip:Hide() end)

  local title = Header(page, L["Playlist"], true)
  title:SetPoint("TOPLEFT", 14, -9)
  title:SetPoint("RIGHT", close, "LEFT", -8, 0)
  if title.SetWordWrap then title:SetWordWrap(false) end
  title.rule:ClearAllPoints()
  title.rule:SetPoint("TOPLEFT", page, "TOPLEFT", 14, -34)
  title.rule:SetPoint("RIGHT", page, "RIGHT", -14, 0)

  local head = T.Ink(page:CreateFontString(nil, "OVERLAY", T.font.small), "inkAccent")
  head:SetPoint("TOPLEFT", 14, -44)
  head:SetJustifyH("LEFT")
  head:SetText(L["Now playing"])
  local count = Faint(page:CreateFontString(nil, "OVERLAY", T.font.small))
  count:SetPoint("LEFT", head, "RIGHT", 8, 0)

  local now = TextButton(view, 400, 50, T.font.body, T.color.inkNow, true)
  now:ClearAllPoints()
  now:SetPoint("TOPLEFT", view, "TOPLEFT", 14, -60)
  now:SetPoint("TOPRIGHT", view, "TOPRIGHT", -14, -60)
  now:SetHeight(50)
  now.outline = T.Outline(now, "inkRim")

  local nowPlay = PanelButton(now, "paper")
  nowPlay:SetHeight(24)
  nowPlay:SetWidth(72)
  nowPlay:SetPoint("RIGHT", now, "RIGHT", -10, 0)
  nowPlay:SetText(L["Pause"])
  nowPlay:SetScript("OnClick", function()
    if UI.PlayerSolo() then UI.PlayerPlay() else UI.PlaylistToggle() end
  end)
  nowPlay:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine(self.tip or L["Play"])
    GameTooltip:Show()
  end)
  nowPlay:SetScript("OnLeave", function() GameTooltip:Hide() end)

  local icon = now:CreateTexture(nil, "ARTWORK")
  icon:SetSize(24, 24)
  icon:SetPoint("LEFT", 10, 0)
  icon:SetTexture("Interface\\Buttons\\UI-SpellbookIcon-NextPage-Up")

  now.text:ClearAllPoints()
  now.text:SetPoint("TOPLEFT", 42, -7)
  now.text:SetPoint("RIGHT", nowPlay, "LEFT", -10, 0)
  now.text:SetHeight(18)
  if now.text.SetWordWrap then now.text:SetWordWrap(false) end

  local nowSub = Faint(now:CreateFontString(nil, "OVERLAY", T.font.small))
  nowSub:SetPoint("TOPLEFT", now.text, "BOTTOMLEFT", 0, -2)
  nowSub:SetPoint("RIGHT", nowPlay, "LEFT", -10, 0)
  nowSub:SetHeight(14)
  nowSub:SetJustifyH("LEFT")
  if nowSub.SetWordWrap then nowSub:SetWordWrap(false) end
  nowSub:Hide()

  local nowTrack = T.Area(now, "meterTrack", "ARTWORK")
  nowTrack:SetPoint("BOTTOMLEFT", 42, 5)
  nowTrack:SetPoint("RIGHT", nowPlay, "LEFT", -10, 0)
  nowTrack:SetHeight(3)
  nowTrack:Hide()
  local nowFill = T.Area(now, "gilt", "OVERLAY")
  nowFill:SetPoint("TOPLEFT", nowTrack, "TOPLEFT")
  nowFill:SetHeight(3)
  nowFill:SetWidth(1)
  nowFill:Hide()

  -- A story outside the queue on top (UI.RefreshPlaylist): pause it or pick it up again, as the player's Play does.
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

  local upHead = Header(page, L["Up next"], true)
  upHead:SetPoint("TOPLEFT", 14, -120)
  upHead.rule:ClearAllPoints()
  upHead.rule:SetPoint("TOPLEFT", upHead, "BOTTOMLEFT", 0, -4)
  upHead.rule:SetPoint("RIGHT", page, "RIGHT", -14, 0)

  local clear = PanelButton(view, "paper")
  clear:SetHeight(20)
  clear:SetText(L["Clear all"])
  local cw = clear.GetTextWidth and tonumber((clear:GetTextWidth()))
  clear:SetWidth(math.max(66, math.min(140, (cw or 46) + 22)))   -- "Alles löschen" runs wider than the English
  clear:SetPoint("TOPRIGHT", view, "TOPRIGHT", -14, -117)
  clear:SetScript("OnClick", function() UI.QueueClearAll() end)
  clear:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine(L["Empty the playlist"])
    GameTooltip:Show()
  end)
  clear:SetScript("OnLeave", function() GameTooltip:Hide() end)

  local sf = CreateFrame("ScrollFrame", "LoreForeverPlaylistScroll", view, "UIPanelScrollFrameTemplate")
  sf:SetPoint("TOPLEFT", 12, -146)
  sf:SetPoint("BOTTOMRIGHT", view, "BOTTOMRIGHT", -30, 32)   -- room for the bottom hint note
  local content = CreateFrame("Frame", nil, sf)
  content:SetSize(queueRowWidth(), 100)
  sf:SetScrollChild(content)
  T.PaperScroll(sf)

  -- Empty state: centered in the wide right pane, pointing to current zone narration and Found.
  local empty = CreateFrame("Frame", nil, view)
  empty:SetPoint("TOPLEFT", 20, -52)
  empty:SetPoint("BOTTOMRIGHT", view, "BOTTOMRIGHT", -20, 20)
  local e1 = T.Ink(empty:CreateFontString(nil, "OVERLAY", T.font.heading), "inkAccent")
  e1:SetPoint("TOP", 0, -48)
  e1:SetText(L["Your playlist is empty."])
  local e2 = Faint(empty:CreateFontString(nil, "OVERLAY", T.font.small))
  e2:SetPoint("TOP", e1, "BOTTOM", 0, -10)
  e2:SetWidth(360)
  e2:SetJustifyH("CENTER")
  e2:SetText(L["Press + on any narration to add it here, or Shift-click it. They play in order, one after another."])
  local playZone = PanelButton(empty, "primary")
  playZone:SetHeight(24)
  playZone:SetScript("OnClick", function() UI.PlayerPlay() end)
  playZone:Hide()
  local go = PanelButton(empty, "paper")
  go:SetHeight(24)
  go:SetText(L["Open Found"])
  local gw = go.GetTextWidth and tonumber((go:GetTextWidth()))
  go:SetWidth(math.max(120, math.min(220, (gw or 96) + 24)))
  go:SetPoint("TOP", e2, "BOTTOM", 0, -16)
  go:SetScript("OnClick", function() UI.ShowTab("found") end)

  local note = Faint(page:CreateFontString(nil, "OVERLAY", T.font.small))
  note:SetPoint("BOTTOMLEFT", 14, 10)
  note:SetPoint("BOTTOMRIGHT", -14, 10)
  note:SetJustifyH("LEFT")
  -- (it names the playlist button, not a "+"; a pack with the older wording keeps its own words: 11/4)
  note:SetText(ns.Lang.Reworded("Add more with the playlist button on the pages in Found.",
    "Add more with + on the pages in Found.") or L["Add more with the playlist button on the pages in Found."])

  -- Over "Up next" once the queue is long (UI.RefreshPlaylist): filters Up next and Earlier by title.
  local search = UI.SearchBox(view, 260, function() UI.RefreshPlaylist() end, sf, true)
  search:SetPoint("TOPLEFT", 14, -114)
  search:SetPoint("TOPRIGHT", view, "TOPRIGHT", -14, -114)
  search:Hide()

  view:SetScript("OnSizeChanged", function(self)
    if self:IsShown() then UI.RefreshPlaylist() end
  end)

  UI.plUI = { title = title, head = head, count = count, now = now, nowPlay = nowPlay, nowSub = nowSub,
    nowTrack = nowTrack, nowFill = nowFill, upHead = upHead, clear = clear, scroll = sf, content = content,
    empty = empty, e2 = e2, playZone = playZone, note = note, close = close, go = go, search = search,
    view = view, rows = {} }
end

local function playlistRow(i)
  local P = UI.plUI
  local row = P.rows[i]
  if row then return row end
  row = TextButton(P.content, queueRowWidth(), PL_ROW, T.font.body, T.color.cardFill, true)
  row.outline = T.Outline(row, "inkRim")
  if row.text.SetWordWrap then row.text:SetWordWrap(false) end
  row.num = Faint(row:CreateFontString(nil, "OVERLAY", T.font.small))
  row.num:SetPoint("TOPLEFT", 6, -6)
  row.num:SetWidth(20)
  row.num:SetJustifyH("RIGHT")
  row:SetScript("OnClick", function(self)
    if self.index then UI.PlaylistJump(self.index) elseif self.earlier then UI.PlayEarlier(self.earlier) end
  end)
  row:SetScript("OnEnter", function(self)
    if not (self.index or self.earlier) then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    T.Tip(self.full, "tipText", true)
    T.Tip(L["Click to play this now"], "tipDim")
    GameTooltip:Show()
  end)
  row:SetScript("OnLeave", function() GameTooltip:Hide() end)
  -- Move up, move down and remove: small boxed signs drawn in the page's ink (Media/Paper: Up, flipped for down, Cross).
  local function small(art, onClick, tip, flip)
    local b = CreateFrame("Button", nil, row)
    b:SetSize(22, 22)
    local fill = T.Area(b, "tileFill", "BACKGROUND")
    fill:SetAllPoints()
    b.outline = T.Outline(b, "inkRim")
    local sign = b:CreateTexture(nil, "ARTWORK")
    sign:SetTexture(T.PAPER_ART .. art)
    sign:SetSize(12, 12)
    sign:SetPoint("CENTER")
    if flip then sign:SetTexCoord(0, 1, 1, 0) end
    sign:SetVertexColor(T.rgba(T.color.inkAccent))
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    T.Fill(hl, "inkHover")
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
  row.remove:SetPoint("RIGHT", row, "RIGHT", -6, 0)
  row.down = small("Up", function(at) UI.PlaylistMove(at, 1) end, L["Move down"], true)
  row.down:SetPoint("RIGHT", row.remove, "LEFT", -4, 0)
  row.up = small("Up", function(at) UI.PlaylistMove(at, -1) end, L["Move up"])
  row.up:SetPoint("RIGHT", row.down, "LEFT", -4, 0)
  -- The row's few grey words on a line of their own (UI.RowTag; Design Lead, #3600).
  row.sub = Faint(row:CreateFontString(nil, "OVERLAY", T.font.small))
  if row.sub.SetWordWrap then row.sub:SetWordWrap(false) end
  row.sub:SetJustifyH("LEFT")
  P.rows[i] = row
  return row
end

-- A row's few grey words (rule 16): how it got there, or how it ended, and its length (LOR-1388).
function UI.RowTag(it, done, stopped)
  local tag
  if stopped and not (it.outcome or done or it.paused) then tag = L["Stopped"]
  elseif it.outcome == "skipped" then tag = L["Skipped"] .. " · " .. tostring(it.why or "")
  elseif it.outcome == "played" or done then tag = L["Played"]
  elseif it.paused then tag = L["Paused · carries on after quests"]
  elseif it.how == "handin" then tag = L["Hand-in"]
  elseif it.how == "newquest" then tag = L["New quest"]
  elseif it.flight then tag = L["Flying over"]
  elseif it.how == "arrival" then tag = L["You arrived"]
  elseif it.how == "book" then   -- the page it reads: the bar says so when another page is on screen (#4375)
    local page = tonumber((tostring(it.id):match("#(%d+)$")))
    tag = page and string.format(L["Page %d"], page) or L["Book page"]
  elseif it.how == "gossip" then tag = L["Gossip"]
  elseif it.how == "recap" then tag = L["Storyline recap"]
  elseif it.how == "passage" then tag = L["New in the story"]
  elseif it.how == "found" then tag = L["New page"]
  elseif not it.byItself then tag = L["Added by you"] end
  if not (it.outcome or done) then
    local len = ns.Voice.ClipLength(it.target and it.target.key or it.id)
    if len then tag = (tag and (tag .. " · ") or "") .. string.format("%d:%02d", math.floor(len / 60), math.floor(len % 60)) end
  end
  return tag
end

-- The player's second line (LOR-1388; Mike's pick A, 11/11): for a few seconds what left and why; what a hold paused it
-- for; after Stop, how many wait; while something plays, what's next and how many more ("Next: <title> +N").
-- nil: the player's own line.
function UI.QueueLine(limit)
  local pl = UI.pl
  local function cut(title)
    title = tostring(title or "")
    if limit and #title > limit then return title:sub(1, math.max(1, limit)) .. "..." end
    return title
  end
  if UI.skipNote then
    return limit and string.format(L["Skipped: %s · %s"], cut(UI.skipNote.title), UI.skipNote.why) or UI.skipNote.text
  end
  local n = #pl.items
  if pl.state == "held" then
    local otherLabel = (ns.Voice and ns.Voice.otherVoice) or L["quest voice"]
    local words = { willo = L["Willo is talking"], spoken = L["Spoken"], othervoice = otherLabel,
      cutscene = L["cutscene"], fight = L["fight"] }
    for _, why in ipairs({ "willo", "spoken", "othervoice", "cutscene", "fight" }) do
      if pl.holds[why] then return L["Paused"] .. " · " .. words[why] end
    end
  end
  if UI.speaking and (pl.state == "playing" or pl.state == "waiting") then
    local first = pl.state == "playing" and pl.pos + 1 or pl.pos
    local nxt = pl.items[first]
    if not nxt or nxt == pl.holdAt then return nil end
    local last = pl.holdAt and (UI.PlaylistIndex(pl.holdAt.id) or n + 1) - 1 or n   -- (not the stopped rows)
    local more = last - first
    return string.format(L["Next: %s"], cut(nxt.label)) .. (more > 0 and (" +" .. more) or "")
  end
  if not UI.speaking and pl.state == "paused" and n > 0 then
    local waiting = n - pl.pos
    return waiting > 0 and string.format(L["Stopped · %d waiting"], waiting) or L["Stopped"]
  end
end

local function updateNowBar(P)
  if not (P and P.nowTrack and P.nowFill) then return end
  local pl = UI.pl
  local transport = UI.TransportState()
  local share
  if transport and transport.duration and transport.duration > 0 then
    share = transport.offset / transport.duration
  elseif #pl.items > 0 and not UI.PlayerSolo() then
    share = UI.ListLineShare()
  end
  local show = share ~= nil and P.now:IsShown()
  P.nowTrack:SetShown(show)
  P.nowFill:SetShown(show)
  if not show then return end
  local w = tonumber((P.nowTrack:GetWidth())) or 0
  if w <= 2 then w = math.max(100, queuePaneWidth() - 170) end
  P.nowFill:SetWidth(math.max(1, w * math.min(1, math.max(0, share))))
end

function UI.RefreshPlaylist()
  local P, pl = UI.plUI, UI.pl
  if not P then return end
  -- Update contextual back button ("‹ Back to Found" etc.) and keep it neatly sized for every locale.
  local backText = queueBackLabel()
  P.close:SetText(backText)
  local bw = P.close.GetTextWidth and tonumber((P.close:GetTextWidth()))
  P.close:SetWidth(math.max(76, math.min(240, (bw or 80) + 22)))

  local n, cur = #pl.items, pl.items[pl.pos]
  -- A story outside the queue, playing or paused, is on top as what plays (Mike, 2026-10-19: "show the current
  -- narration in the queue and to be able to clear the queue"); the queue's own current item waits under Up next.
  -- Earlier stays for the session (LOR-1388), so the list shows with only that too.
  local solo = UI.PlayerSolo()
  local hasNow = solo ~= nil or cur ~= nil
  local list = n > 0 or solo ~= nil or #pl.earlier > 0
  for _, w in ipairs({ P.head, P.count, P.upHead, P.upHead.rule, P.clear, P.scroll }) do
    w:SetShown(list)
  end
  P.now:SetShown(list and hasNow)
  P.note:SetShown(list)
  P.empty:SetShown(not list)
  -- A search box over "Up next" when the queue is long, or while it's in use; the list moves down for it.
  local search = P.search
  local searching = list and search:Active()
  local boxShown = list and (searching or n > QUEUE_SEARCH_FROM)
  search:SetShown(boxShown)
  local nowTag   -- (the Now playing row's grey words, set below)
  local rw = queueRowWidth()
  P.content:SetWidth(rw)
  local function place()
    local nowH = hasNow and (nowTag and 50 or 38) or 0
    if hasNow then P.now:SetHeight(nowH) end
    P.nowSub:SetShown(hasNow and nowTag ~= nil)
    P.nowSub:SetText(nowTag and esc(nowTag) or "")
    local y = hasNow and (60 + nowH + 10) or 64
    if boxShown then
      P.search:ClearAllPoints()
      P.search:SetPoint("TOPLEFT", 14, -y)
      P.search:SetPoint("TOPRIGHT", P.view, "TOPRIGHT", -14, -y)
      y = y + 30
    end
    P.upHead:ClearAllPoints()
    P.upHead:SetPoint("TOPLEFT", 14, -y)
    P.clear:ClearAllPoints()
    P.clear:SetPoint("TOPRIGHT", P.view, "TOPRIGHT", -14, -y + 3)
    P.scroll:ClearAllPoints()
    P.scroll:SetPoint("TOPLEFT", 12, -(y + 24))
    P.scroll:SetPoint("BOTTOMRIGHT", P.view, "BOTTOMRIGHT", -30, 32)
  end
  if not list then
    if search:Active() then search:Clear() end
    for _, r in ipairs(P.rows) do r:Hide() end
    -- Empty state buttons: offer "Play <Current Zone>" beside "Open Found" when the current zone has narration.
    local zt = UI.ZoneTarget and UI.ZoneTarget()
    local canZone = zt and zt.label and ns.Voice and ns.Voice.HasAudio and ns.Voice.HasAudio(zt.key)
    P.playZone:SetShown(canZone and true or false)
    local gw = P.go.GetTextWidth and tonumber((P.go:GetTextWidth()))
    local goW = math.max(110, math.min(200, (gw or 90) + 24))
    P.go:SetWidth(goW)
    P.go:ClearAllPoints()
    if canZone then
      P.playZone:SetText(string.format(L["Play %s"], esc(zt.label)))
      local pw = P.playZone.GetTextWidth and tonumber((P.playZone:GetTextWidth()))
      local playW = math.max(110, math.min(240, (pw or 110) + 24))
      P.playZone:SetWidth(playW)
      local totalW = playW + 10 + goW
      P.playZone:ClearAllPoints()
      P.playZone:SetPoint("TOPLEFT", P.e2, "BOTTOM", -math.floor(totalW / 2), -16)
      P.go:SetPoint("LEFT", P.playZone, "RIGHT", 10, 0)
    else
      P.go:SetPoint("TOP", P.e2, "BOTTOM", 0, -16)
    end
    updateNowBar(P)
    return
  end
  if solo then
    P.head:SetText(UI.speaking and L["Now playing"] or L["Paused"])
    P.count:SetText("")
    P.now.full = solo.label
    P.now.text:SetText(INK .. esc(solo.label) .. "|r")   -- (on its gilt row: inkNow)
    local transport = UI.TransportState()
    if transport and transport.duration and transport.duration > 0 then
      local function stamp(s) return string.format("%d:%02d", math.floor(s / 60), math.floor(s % 60)) end
      nowTag = stamp(transport.offset) .. " / " .. stamp(transport.duration)
    end
  elseif cur then
    P.head:SetText(pl.state == "playing" and L["Now playing"] or (pl.state == "waiting" and L["Plays next"] or L["Paused"]))
    P.count:SetText(string.format(L["%d of %d"], pl.pos, n))
    P.now.full = cur.label
    nowTag = UI.RowTag(cur, nil, pl.state == "paused" and not UI.speaking)
    P.now.text:SetText(INK .. esc(cur.label) .. "|r")
  else   -- only Earlier: nothing plays or waits
    P.head:SetText(L["Nothing playing"])
    P.count:SetText("")
    P.now.full = nil
    P.now.text:SetText("")
  end

  if hasNow then
    local lbl, tip = UI.NowPlayLabelAndTip()
    P.nowPlay:SetText(lbl)
    P.nowPlay.tip = tip
    local nw = P.nowPlay.GetTextWidth and tonumber((P.nowPlay:GetTextWidth()))
    P.nowPlay:SetWidth(math.max(64, math.min(130, (nw or 46) + 22)))
  end

  -- Up next (numbered, with reorder and remove), then the earlier ones, played or skipped (greyed; click to hear one).
  -- While searching, only matching items show (Earlier only if one of them matches), and the move arrows hide: moving
  -- past items you can't see would be guesswork.
  local function hit(it) return not searching or UI.SearchMatch(search.words, it.label) end
  -- Rows Stop holds say "Stopped" (the Design Lead's (g)): from the stopped one on, while the list is stopped.
  local stoppedFrom = pl.state == "paused" and n > 0 and (pl.holdAt and UI.PlaylistIndex(pl.holdAt.id) or pl.pos) or nil
  local specs = {}
  local upCount = 0
  for i = math.max(1, solo and pl.pos or pl.pos + 1), n do
    if hit(pl.items[i]) then
      specs[#specs + 1] = { index = i }
      upCount = upCount + 1
    end
  end
  P.upHead:SetText(upCount > 0 and string.format("%s (%d)", L["Up next"], upCount) or L["Up next"])
  place()
  updateNowBar(P)

  -- Earlier, newest first: this list's played ones, then the session's (pl.earlier: played, or skipped and why).
  local earlier = {}
  for i = pl.pos - 1, 1, -1 do
    if hit(pl.items[i]) then earlier[#earlier + 1] = { index = i, done = true } end
  end
  for k, it in ipairs(pl.earlier) do
    if hit(it) then earlier[#earlier + 1] = { earlier = k, done = true } end
  end
  if #earlier > 0 then
    specs[#specs + 1] = { header = string.format("%s (%d)", L["Earlier"], #earlier) }
    for _, s in ipairs(earlier) do specs[#specs + 1] = s end
  end
  if searching and #specs == 0 then specs[1] = { note = UI.NoMatchText(search) }
  elseif not searching and (solo and n == 0 or not solo and n > 0 and pl.pos == n) then
    table.insert(specs, 1, { note = L["Nothing after this one."] })
  end
  local y = 0
  for r, s in ipairs(specs) do
    local row = playlistRow(r)
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", 0, -y)
    row:SetWidth(rw)
    row.index, row.earlier = s.index, s.earlier
    local item = s.index and pl.items[s.index] or s.earlier and pl.earlier[s.earlier]
    row.full = item and item.label
    row:EnableMouse(item ~= nil)
    local upcoming = item and not s.done and s.index ~= nil
    -- Card chrome on upcoming tracks, lighter tint on Earlier, plain on section headers & notes.
    if row.bg then
      if upcoming then
        T.Fill(row.bg, "cardFill")
        row.bg:Show()
      elseif item and s.done then
        T.Fill(row.bg, "cardBlank")
        row.bg:Show()
      else
        row.bg:Hide()
      end
    end
    if row.outline then row.outline:SetShown(upcoming and true or false) end
    -- Arrows only where they can move something (PlaylistMove forbids moving index <= pl.pos).
    row.up:SetShown(upcoming and not searching and s.index > pl.pos + 1 or false)
    row.down:SetShown(upcoming and not searching and s.index > pl.pos and s.index < n or false)
    row.remove:SetShown(upcoming or false)
    row.up.index, row.down.index, row.remove.index = s.index, s.index, s.index
    row.num:SetText(s.index and tostring(s.index) or "")
    local tag = item and not (s.header or s.note) and UI.RowTag(item, s.done, stoppedFrom and s.index and s.index >= stoppedFrom)
    local h = (s.header or s.note) and 22 or (tag and (PL_ROW + SUB_H + 2) or (PL_ROW + 2))
    row:SetHeight(h)
    row.text:ClearAllPoints()
    row.text:SetPoint("TOPLEFT", s.index and 30 or (item and 10 or 4), -4)
    row.text:SetPoint("TOPRIGHT", upcoming and -88 or -8, -4)
    row.text:SetHeight(18)
    row.sub:ClearAllPoints()
    row.sub:SetPoint("TOPLEFT", row.text, "BOTTOMLEFT", 0, -1)
    row.sub:SetPoint("TOPRIGHT", upcoming and -88 or -8, -23)
    row.sub:SetShown(tag and true or false)
    row.sub:SetText(tag and esc(tag) or "")
    if s.header then
      row.text:SetFontObject(T.font.small)
      T.PaperText(row.text, "inkAccent")
      row.text:SetText(INK_ACCENT .. esc(s.header) .. "|r")
    elseif s.note then
      row.text:SetFontObject(T.font.small)
      T.PaperText(row.text, "inkFaded")
      row.text:SetText(INK_FADED .. esc(s.note) .. "|r")
    else
      row.text:SetFontObject(T.font.body)
      T.PaperText(row.text, s.done and "inkFaded" or "ink")
      row.text:SetText((s.done and INK_FADED or INK) .. esc(item.label) .. "|r")
    end
    row:Show()
    y = y + h + (s.header and 2 or ROW_GAP)
  end
  for r = #specs + 1, #P.rows do P.rows[r]:Hide() end
  P.content:SetHeight(math.max(y, 10))
end

-- The player -------------------------------------------------------------------------------------------------------
-- Narration has its own player: docked at the bottom of the sidebar while the panel is open, and floating on screen
-- while it's closed (when something plays or is queued; Options can turn the floating one off). Both show the same:
--   title           what plays, what the playlist stopped at, or "Nothing playing"; click to open its story,
--                   Shift-click to add what you're hearing to the playlist (UI.PlayerQueue)
--   Queue           opens the playlist above the docked player (from the floating one: opens the panel on it)
--   a thin line     how far through the playlist you are
--   Prev · Play/Pause/Stop · Next, and "2 of 4"
--   X               the floating one only: stop, and hide it until something plays or is queued (UI.ClosePlayer)
-- Play with nothing queued plays everything narrated where you are (the same as Shift-clicking the minimap button).
-- Right-click the player for its options.

local function playerButton(parent, label, onClick, tip, kind)
  local b = PanelButton(parent, kind)
  b:SetHeight(22)
  b:SetText(label)
  b:SetScript("OnClick", onClick)
  b:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine(self.tip or tip)
    if self.tip2 then T.Tip(self.tip2, "tipText", true) end
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  return b
end

-- The player's previous and next, and its 10-second jumps: unified Tome square tarnished-brass plaques (24x24),
-- flanking a 26x26 crimson Play/Pause/Stop center plaque (LOR-1905 4A).
local TRANSPORT, TRANSPORT_PLAY, TRANSPORT_GAP = 24, 26, 6
local function arrowButton(parent, dir, tip, onClick)
  local b = T.TransportButton(parent, TRANSPORT, "dark")
  local icon = dir == "Prev" and "prev" or dir == "Next" and "next" or dir
  if dir == "back10" or dir == "forward10" then
    local ten = b:CreateFontString(nil, "OVERLAY", T.font.digits)
    ten:SetText("10")
    ten:SetTextColor(T.rgba(T.color.goldPlaque or T.color.gold))
    if ten.SetShadowColor then ten:SetShadowColor(0, 0, 0, 0) end
    ten:SetPoint("CENTER", 0, -0.5)
    b.ten = ten
  end
  T.SetIcon(b, icon)
  b:SetScript("OnClick", onClick)
  b:HookScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine(tip)
    if self.tip2 then T.Tip(self.tip2, "tipText", true) end
    GameTooltip:Show()
  end)
  b:HookScript("OnLeave", function() GameTooltip:Hide() end)
  return b
end

-- Play/Pause/Stop: what the middle button does right now.
--   something played by hand   Stop it (a waiting playlist stays where it is)
--   something stopped          pick it up again (UI.ResumeStopped)
--   a playlist                 Pause it, or Play it from its current item
--   nothing queued             play everything narrated where you are, else the area's story if it's narrated
function UI.PlayerPlay()
  local pl = UI.pl
  if UI.speaking and pl.state ~= "playing" then return UI.StopAll(true) end
  if UI.ResumeStopped() then return end
  if UI.PlaylistToggle() then return end
  if UI.QueueHere() > 0 then return end
  local zt = UI.ZoneTarget()
  if zt and ns.Voice.HasAudio(zt.key) then
    if UI.frame and UI.frame:IsShown() then
      UI.PlayEntry(zt.key, string.format(L["Tell me the story of %s"], zt.label))
    else
      UI.ListenTo(zt)
    end
  else
    showToast(GREY .. L["Nothing here is narrated yet. Shift-click any page in Found to add it to your playlist."] .. "|r")
  end
end

-- Next: skips ahead in the playlist; while something played by hand waits in front of it, starts the playlist.
function UI.PlayerNext()
  local pl = UI.pl
  if #pl.items > 0 and pl.state ~= "playing" and UI.speaking then return UI.PlaylistToggle() end
  UI.PlaylistNext()
end

-- The story in the player that isn't your queue's: played by hand or on arriving, playing or paused. nil if none.
function UI.PlayerSolo()
  if UI.speaking then return UI.pl.state ~= "playing" and UI.activeTarget or nil end
  local state = UI.TransportState()
  if state and not state.target.fromPlaylist then return state.target end
end

-- The player's right-click "Clear this story" (LOR-579; Mike on stream: "need a way to clear just the solo one"): that
-- story stops and leaves the player, its place forgotten. The queue stays: one waiting for it goes on as if it ended.
function UI.PlayerClearStory()
  local t = UI.PlayerSolo()
  if not t then return false end
  if UI.speaking then
    ns.Voice.Stop()
    UI.playToken, UI.speaking, UI.playingId, UI.playingNpc = nil, false, nil, nil
  end
  UI.progress[t.key] = nil
  UI.activeTarget, UI.resumeTarget, UI.stoppedTarget = nil, nil, nil
  UI.UpdateListen()
  if UI.pl.state == "waiting" then UI.OnClipEnded() end
  return true
end

-- The story behind what the player shows, in the chat (opening the panel if it's closed).
function UI.PlayerOpenStory()
  local pl = UI.pl
  local cur = pl.items[pl.pos]
  local key, idx
  if UI.speaking and pl.state ~= "playing" then
    key, idx = UI.QueueRef({ key = UI.playingStory or UI.playingId })   -- a quest page: its quest's story
  elseif cur then
    key, idx = cur.key, cur.idx
  end
  if not UI.frame:IsShown() then UI.frame:Show() end
  if key and UI.engine.db.entries[key] then
    if UI.tab ~= "here" and UI.ShowTab then UI.ShowTab("here")
    elseif UI.ShowQueue then UI.ShowQueue(false, true) end
    if idx then UI.ShowFaq(key, idx, "player") else UI.ShowEntry(key, "player") end
  end
end

-- What a player shows that Shift-click on its title adds (UI.PlayerQueue), or nil: the quest whose quest giver
-- speaks ({ quest = id }), or a story or answer played by hand ({ key, idx }). The playlist's own item is in it.
local function playerShows()
  if not (UI.speaking and UI.pl.state ~= "playing") then return nil end
  local qid = tonumber((tostring(UI.playingId or ""):match("^questtext:(%d+):")))
  if qid then return { quest = qid } end
  local key, idx = UI.QueueRef({ key = UI.playingId, story = UI.playingStory })
  if key and UI.engine.db.entries[key] then return { key = key, idx = idx } end
end

-- Shift-click on a player's title: what it shows joins the playlist, a quest giver's words as their quest
-- (UI.QueueQuest), or a note says why not.
function UI.PlayerQueue()
  local s = playerShows()
  if s and s.quest then return UI.QueueQuest(s.quest, UI.playingLabel) end
  if s then return UI.QueueLink(s.key, s.idx) end
  local cur = UI.pl.items[UI.pl.pos]
  if cur then note(string.format(L["%s is already in your playlist."], esc(cur.label))) end
end

local function playingTargetClip(c)
  if UI.playingKey == c.id then return true end
  local t = UI.activeTarget
  return t and t.leading and t.title and t.title.id == c.id and UI.playingKey == t.key
end

-- The recording a player can report (ClipReport.lua, LOR-232): the one playing, or the last one if nothing plays now.
-- nil while read-aloud speaks, or before any recording has played this session.
function UI.ReportableClip()
  local c = ns.Voice.lastClip
  if not (c and type(c.pack) == "string" and c.pack:find("^LoreForever_Voice_")) then return nil end
  if UI.speaking and not playingTargetClip(c) then return nil end
  return c
end

local function lastMatches(t, cur, last)
  if not last then return false end
  if UI.speaking then return last.id == UI.playingKey end
  if t then return last.id == t.key end
  if cur then return last.id == cur.key or (cur.target and last.id == cur.target.key) end
  return true
end

local function menuQuestId(t, cur, last)
  local function qidFrom(v)
    if type(v) ~= "table" then return nil end
    return tonumber(v.quest)
      or tonumber((tostring(v.id or ""):match("^questtext:(%d+):")))
      or tonumber((tostring(v.key or ""):match("^quest:(%d+)#")))
      or tonumber((tostring(v.id or ""):match("^quest:(%d+)#")))
      or tonumber((tostring(v.story or ""):match("^quest:(%d+)$")))
  end
  local q = qidFrom(t) or (UI.speaking and tonumber((tostring(UI.playingId or ""):match("^questtext:(%d+):"))))
    or qidFrom(cur)
  if q then return q end
  if lastMatches(t, cur, last) then
    return tonumber((tostring(last.id or ""):match("^quest:(%d+)#")))
  end
  return nil
end

local function menuNpc(t, cur, last, qid)
  if t and (t.npcId or t.npcName) then return t.npcId, t.npcName end
  if UI.speaking and UI.playingNpc and (UI.playingNpc.npcId or UI.playingNpc.npcName) then
    return UI.playingNpc.npcId, UI.playingNpc.npcName
  end
  if cur and cur.target and (cur.target.npcId or cur.target.npcName) then
    return cur.target.npcId, cur.target.npcName
  end
  if lastMatches(t, cur, last) and (last.npcId or last.npcName) then
    return last.npcId, last.npcName
  end
  if qid and ns.Voice and ns.Voice.QuestNpc then
    return ns.Voice.QuestNpc(qid)
  end
  return nil, nil
end

-- Right-click on a player: Clear queue, whether the floating player shows while the panel is closed, and reporting
-- the narration.
local function playerMenu(p)
  local m = p.menu
  if not m then
    m = T.Backdrop(CreateFrame("Frame", nil, p, T.BACKDROP_TEMPLATE), "popup")
    m:SetSize(SIDE_W - 8, 5 * 24 + 12)
    m:SetFrameStrata("DIALOG")
    local function item(i, onClick)
      local b = TextButton(m, SIDE_W - 20, 24, T.font.small)
      b:SetPoint("TOPLEFT", 6, -6 - (i - 1) * 24)
      if b.text.SetWordWrap then b.text:SetWordWrap(false) end
      b:SetScript("OnClick", function() m:Hide(); onClick() end)
      return b
    end
    m.clear = item(1, function() UI.QueueClearAll() end)
    m.clear.text:SetText(L["Clear playlist"])
    m.story = item(2, function()
      if UI.PlayerClearStory() then return end
      showToast(GREY .. L["Nothing to clear: no story is playing outside your playlist."] .. "|r")
    end)
    m.float = item(3, function()
      if LoreForeverDB and LoreForeverDB.settings then
        LoreForeverDB.settings.floatPlayer = not (settings().floatPlayer ~= false)
      end
      UI.UpdateNowPlaying()
      -- Unticked, the player is gone until it's ticked again, and reinstalling keeps that (LOR-241): say how.
      if settings().floatPlayer == false then
        DEFAULT_CHAT_FRAME:AddMessage(T.CHAT_PREFIX
          .. L["floating player off. Turn it back on in /lore options (Floating player), or type /lore reset."])
      end
    end)
    m.report = item(4, function()
      if UI.ReportableClip() then return UI.ShowClipReport() end
      showToast(GREY .. L["Play a narration first, then report it from the player."] .. "|r")
    end)
    -- Subtitles: the words of what plays, at the bottom of the screen (Subtitles.lua, LOR-344). Options has the same tick.
    m.subtitles = item(5, function() ns.Subtitles.Set(not ns.Subtitles.On()) end)
    m.muteQuest = item(6, function()
      local qid = m.questId
      if not (qid and ns.Voice and ns.Voice.SetQuestExcluded) then return end
      local muted = ns.Voice.SetQuestExcluded(qid, not ns.Voice.IsQuestExcluded(qid))
      local title = ns.Voice.QuestTitle and ns.Voice.QuestTitle(qid) or ("Quest #" .. qid)
      DEFAULT_CHAT_FRAME:AddMessage(T.CHAT_PREFIX .. string.format(
        muted and L["Muted quest: %s."] or L["Unmuted quest: %s."], title))
    end)
    m.muteNpc = item(7, function()
      if not ((m.npcId or m.npcName) and ns.Voice and ns.Voice.SetNpcMuted) then return end
      local nowMuted = ns.Voice.SetNpcMuted(m.npcId, m.npcName, not ns.Voice.IsNpcMuted(m.npcId, m.npcName))
      local label = m.npcName or ("NPC #" .. tostring(m.npcId))
      DEFAULT_CHAT_FRAME:AddMessage(T.CHAT_PREFIX .. string.format(
        nowMuted and L["Muted %s. Use /lore unmute or Options > Audio to unmute."] or L["Unmuted %s."], label))
    end)
    m.items = { m.clear, m.story, m.float, m.report, m.subtitles, m.muteQuest, m.muteNpc }
    m:SetScript("OnHide", nil)
    m:Hide()   -- a new frame starts shown, which made the first right-click only close it
    p.menu = m
  end
  if m:IsShown() then return m:Hide() end
  if p.floating and UI.ShowMiniQueue then UI.ShowMiniQueue(false) end
  m:ClearAllPoints()
  m:SetPoint("BOTTOMLEFT", p, "TOPLEFT", 0, 2)
  local on = settings().floatPlayer ~= false
  m.story.text:SetText((UI.PlayerSolo() and "" or GREY) .. L["Clear this story"] .. (UI.PlayerSolo() and "" or "|r"))
  m.float.text:SetText((on and "|TInterface\\Buttons\\UI-CheckBox-Check:14|t " or "") .. L["Show the player when the panel is closed"])
  m.report.text:SetText((UI.ReportableClip() and "" or GREY) .. L["Report a problem with this narration"]
    .. (UI.ReportableClip() and "" or "|r"))
  m.subtitles.text:SetText((ns.Subtitles.On() and "|TInterface\\Buttons\\UI-CheckBox-Check:14|t " or "") .. L["Show subtitles"])

  local pl = UI.pl
  local cur = pl and pl.items and pl.items[pl.pos]
  local t = UI.activeTarget or UI.stoppedTarget or (UI.TransportState and (UI.TransportState() or {}).target) or UI.resumeTarget
  local last = ns.Voice and ns.Voice.lastClip
  local qid = menuQuestId(t, cur, last)
  local npcId, npcName = menuNpc(t, cur, last, qid)
  m.questId, m.npcId, m.npcName = qid, npcId, npcName

  if qid and ns.Voice and ns.Voice.IsQuestExcluded then
    m.muteQuest.text:SetText(ns.Voice.IsQuestExcluded(qid) and L["Unmute quest"] or L["Mute this quest"])
    m.muteQuest:Show()
  else
    m.muteQuest:Hide()
  end

  if (npcId or npcName) and ns.Voice and ns.Voice.IsNpcMuted then
    local npcLabel = npcName or ("NPC #" .. tostring(npcId))
    m.muteNpc.text:SetText(string.format(ns.Voice.IsNpcMuted(npcId, npcName) and L["Unmute %s"] or L["Mute %s"], npcLabel))
    m.muteNpc:Show()
  else
    m.muteNpc:Hide()
  end

  local visible, maxW = {}, SIDE_W - 20
  for _, b in ipairs(m.items) do
    if b:IsShown() then
      visible[#visible + 1] = b
      local tw = (T.TextWidth and T.TextWidth(b.text)) or (b.text.GetStringWidth and tonumber((b.text:GetStringWidth()))) or 0
      if tw and tw + 12 > maxW then maxW = math.ceil(tw + 12) end
    end
  end
  local menuW = math.max(SIDE_W - 8, maxW + 12)
  local menuH = #visible * 24 + 12
  m:SetSize(menuW, menuH)
  for i, b in ipairs(visible) do
    b:SetSize(menuW - 12, 24)
    b:ClearAllPoints()
    b:SetPoint("TOPLEFT", 6, -6 - (i - 1) * 24)
  end
  m:Show()
end

-- Where an anchor point sits across and up a box: 0 its left or bottom edge, 0.5 the middle, 1 its right or top.
local function pointFraction(point)
  point = tostring(point or "CENTER")
  return point:find("LEFT") and 0 or point:find("RIGHT") and 1 or 0.5,
    point:find("BOTTOM") and 0 or point:find("TOP") and 1 or 0.5
end

-- The floating player's own place: where it was dragged to, or its first one, above the default chat window. A
-- saved place that's off the screen now is moved back onto it (and saved there).
local function placeMini(p)
  p:ClearAllPoints()
  local pos = settings().miniPlayerPos
  if type(pos) == "table" and pos[1] then
    local point, rel, x, y = pos[1], pos[2] or pos[1], tonumber(pos[3]) or 0, tonumber(pos[4]) or 0
    local sw, sh = screenSize()
    if sw then
      local w, h = tonumber((p:GetWidth())) or SIDE_W - 8, tonumber((p:GetHeight())) or PLAYER_H
      local rx, ry = pointFraction(rel)
      local px, py = pointFraction(point)
      local left, bottom = rx * sw + x - px * w, ry * sh + y - py * h
      local cl, cb = UI.ClampToScreen(left, bottom, w, h)
      if math.abs(cl - left) > 0.5 or math.abs(cb - bottom) > 0.5 then
        point, rel, x, y = "BOTTOMLEFT", "BOTTOMLEFT", cl, cb
        settings().miniPlayerPos = { point, rel, x, y }
      end
    end
    p:SetPoint(point, UIParent, rel, x, y)
  else
    p:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", 24, 260)
  end
end

-- A frame's left, right, top and bottom on screen, or nil before it has a place. inset: only the part its hit rect
-- covers (the quest window's art has see-through edges).
local function screenRect(f, inset)
  local l, r, t, b = f:GetLeft(), f:GetRight(), f:GetTop(), f:GetBottom()
  if not (l and r and t and b) then return nil end
  local il, ir, it, ib = 0, 0, 0, 0
  if inset and f.GetHitRectInsets then il, ir, it, ib = f:GetHitRectInsets() end
  local s = (f.GetEffectiveScale and f:GetEffectiveScale()) or 1
  return (l + (il or 0)) * s, (r - (ir or 0)) * s, (t - (it or 0)) * s, (b + (ib or 0)) * s
end

-- The quest window opens on the left of the screen, in the floating player's layer and over it, which is where the
-- player sits by default at the default UI scale: the quest giver's words played with the player's Stop hidden. While
-- the open quest window covers the player, the player waits beside it, and goes back when the window closes (unless
-- you drag it somewhere meanwhile). Called when the player shows and when the quest window opens or closes.
function UI.KeepPlayerClear()
  local p, qf = UI.mini, _G.QuestFrame
  if not p then return end
  if not (qf and qf:IsShown()) then p.stay = nil end
  if not (qf and qf:IsShown() and p:IsShown()) then
    if p.aside then
      p.aside = nil
      placeMini(p)
      if UI.PlaceMiniQueue then UI.PlaceMiniQueue() end
    end
    return
  end
  if p.aside or p.stay then return end
  local pl, pr, pt, pb = screenRect(p)
  local ql, qr, qt, qb = screenRect(qf, true)
  if not (pl and ql) or not (pl < qr and ql < pr and pb < qt and qb < pt) then return end
  local ir, it = 0, 0
  if qf.GetHitRectInsets then
    local _, r, t = qf:GetHitRectInsets()
    ir, it = r or 0, t or 0
  end
  p.aside = true
  p:ClearAllPoints()
  p:SetPoint("TOPLEFT", qf, "TOPRIGHT", 4 - ir, -it)
  if UI.PlaceMiniQueue then UI.PlaceMiniQueue() end
end

-- The docked player is one row across the foot of the book (the floating one keeps its box of two rows): Prev, Play and
-- Next (and the 10-second jumps, when the recording has them), then what plays with its line under it and "2 of 4"
-- beside it, the report quill and the Playlist button. Placed again when the jumps appear or go.
-- where the controls end (without and with the jumps): 8 in, then the buttons with even gaps
local DOCK_LEFT = 8 + 2 * TRANSPORT + TRANSPORT_PLAY + 2 * TRANSPORT_GAP
local DOCK_LEFT_JUMPS = DOCK_LEFT + 2 * (TRANSPORT + TRANSPORT_GAP)

local function dockLayout(p, jumps)
  p.dockJumps = jumps and true or false
  p.prev:ClearAllPoints()
  p.prev:SetPoint("LEFT", p, "LEFT", 8, 0)
  p.play:ClearAllPoints()
  p.play:SetPoint("LEFT", p.prev, "RIGHT", TRANSPORT_GAP, 0)
  p.next:ClearAllPoints()
  p.next:SetPoint("LEFT", p.play, "RIGHT", TRANSPORT_GAP, 0)
  p.back:ClearAllPoints()
  p.back:SetPoint("LEFT", p.next, "RIGHT", TRANSPORT_GAP, 0)
  p.forward:ClearAllPoints()
  p.forward:SetPoint("LEFT", p.back, "RIGHT", TRANSPORT_GAP, 0)
  local mid = p.mid
  mid:ClearAllPoints()
  mid:SetPoint("TOPLEFT", p, "TOPLEFT", (jumps and DOCK_LEFT_JUMPS or DOCK_LEFT) + 10, -4)
  mid:SetPoint("BOTTOMRIGHT", p.queue, "BOTTOMLEFT", -36, -5)   -- room for the report quill
  p.state:ClearAllPoints()
  p.state:SetPoint("TOPRIGHT", mid, "TOPRIGHT", 0, -3)
  p.title:ClearAllPoints()
  p.title:SetHeight(20)
  p.title:SetPoint("TOPLEFT", mid, "TOPLEFT", 0, 0)
  p.title:SetPoint("RIGHT", p.state, "LEFT", -6, 0)
  p.track:ClearAllPoints()
  p.track:SetPoint("TOPLEFT", mid, "TOPLEFT", 0, -26)
  p.track:SetPoint("TOPRIGHT", mid, "TOPRIGHT", 0, -26)
  p.progress:ClearAllPoints()
  p.progress:SetPoint("TOPLEFT", p.track, "TOPLEFT", 0, 3)
  p.progress:SetPoint("TOPRIGHT", p.track, "TOPRIGHT", 0, 3)
  p.report:ClearAllPoints()
  p.report:SetPoint("RIGHT", p.queue, "LEFT", -10, 0)
end

function UI.CreatePlayer(parent, floating)
  local p = CreateFrame("Frame", floating and "LoreForeverMiniPlayer" or nil, parent, T.BACKDROP_TEMPLATE)
  p:SetSize(SIDE_W - 8, floating and PLAYER_H or DOCK_PLAYER_H)
  p.floating = floating
  local bg = T.Area(p, "dock")
  bg:SetAllPoints()
  p.bg = bg
  -- Docked: a gold line along its top edge; floating: a gold-rimmed box, the same look on its own.
  local rule = T.Area(p, "rim", "ARTWORK")
  rule:SetPoint("TOPLEFT")
  rule:SetPoint("TOPRIGHT")
  rule:SetHeight(1)
  if floating then
    T.Backdrop(p, "dock")
    rule:Hide()
    bg:SetPoint("TOPLEFT", 2, -2)
    bg:SetPoint("BOTTOMRIGHT", -2, 2)
    p:SetFrameStrata("MEDIUM")
    p:SetClampedToScreen(true)
    p:SetMovable(true)
    p:RegisterForDrag("LeftButton")
    p:SetScript("OnDragStart", p.StartMoving)
    p:SetScript("OnDragStop", function(self)
      self:StopMovingOrSizing()
      -- Dragged while the quest window is open: it stays where you put it, even over the window.
      self.aside, self.stay = nil, (_G.QuestFrame and QuestFrame:IsShown()) or nil
      local point, _, rel, x, y = self:GetPoint()
      if LoreForeverDB and LoreForeverDB.settings then LoreForeverDB.settings.miniPlayerPos = { point, rel, x, y } end
      if UI.PlaceMiniQueue then UI.PlaceMiniQueue() end
    end)
    p:HookScript("OnHide", function()
      if UI.ShowMiniQueue then UI.ShowMiniQueue(false) end
    end)
    placeMini(p)
    p:Hide()
  else
    p:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", 8, 8)
    p:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -8, 8)
    p:SetFrameLevel((parent:GetFrameLevel() or 1) + 12)
  end
  p:EnableMouse(true)
  if not floating then p:SetHitRectInsets(0, 30, 0, 0) end   -- the window's resize corner is there
  p:SetScript("OnMouseUp", function(self, button) if button == "RightButton" then playerMenu(self) end end)

  -- Floating: an X in the top right corner stops what plays and puts the player away (UI.ClosePlayer; Mike,
  -- 2026-10-15: "Maybe a minus or an X on the player as well to hide it"). The client's X art fills its button, so it
  -- keeps the title bar's 6 px from the edge (inside the gold rim) and sits level with Queue.
  if floating then
    local close = CreateFrame("Button", nil, p, "UIPanelCloseButton")
    close:SetSize(20, 20)
    close:SetPoint("TOPRIGHT", -6, -8)
    close:SetScript("OnClick", function() UI.ClosePlayer() end)
    close:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:AddLine(L["Stop and close"])
      T.Tip(L["Hides the player until something plays again. Your playlist stays."], "tipText", true)
      GameTooltip:Show()
    end)
    close:SetScript("OnLeave", function() GameTooltip:Hide() end)
    p.close = close
  end

  -- Playlist (top right, beside the floating player's X) and the title beside it.
  -- Floating (LOR-1762 4A): opens the compact upward mini-playlist popover without opening Your Chronicle.
  -- Docked (LOR-1762 3A): opens the wide right-pane queue drawer inside Your Chronicle.
  p.queue = playerButton(p, L["Playlist"], function()
    if floating then
      if UI.ShowMiniQueue then UI.ShowMiniQueue(not (UI.miniQueue and UI.miniQueue:IsShown())) end
    else
      UI.ShowQueue(not (UI.plView and UI.plView:IsShown()))
    end
  end, L["Your playlist"])
  p.queue:SetHeight(24)
  p.queue.tip2 = L["What's playing and what's next: reorder, remove or clear. Add with + or Shift-click."]
  if floating then p.queue:SetPoint("TOPRIGHT", -32, -6)   -- 6 px clear of the X
  else p.queue:SetPoint("RIGHT", p, "RIGHT", -30, 0) end     -- clear of the window's resize corner
  -- A small list sign before "Playlist": three gold lines centered to text cap height.
  p.queue.lines = {}
  for i = 1, 3 do
    local ln = T.Area(p.queue, "gold", "ARTWORK")
    ln:SetSize(8, 1.5)
    ln:SetPoint("LEFT", 8, 3.5 - (i - 1) * 3.5)
    p.queue.lines[i] = ln
  end
  local qfs = p.queue.GetFontString and p.queue:GetFontString()
  if qfs then
    qfs:ClearAllPoints()
    qfs:SetPoint("LEFT", p.queue, "LEFT", 20, 0)
    qfs:SetJustifyH("LEFT")
  end
  local title = TextButton(p, 100, 22, T.font.control)
  title:SetPoint("TOPLEFT", 4, -6)
  title:SetPoint("RIGHT", p.queue, "LEFT", -4, 0)
  title.text:SetPoint("TOPLEFT", 4, -2)
  if title.text.SetWordWrap then title.text:SetWordWrap(false) end
  title:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  title:SetScript("OnClick", function(self, button)
    if button == "RightButton" then return playerMenu(p) end
    if IsShiftKeyDown() then return UI.PlayerQueue() end
    UI.PlayerOpenStory()
  end)
  if floating then
    title:RegisterForDrag("LeftButton")
    title:SetScript("OnDragStart", function() p:StartMoving() end)
    title:SetScript("OnDragStop", function() p:GetScript("OnDragStop")(p) end)
  end
  title:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    T.Tip(self.full or L["Nothing playing"], "tipText", true)
    local clip = self.full and UI.ReportableClip()
    local standIn, own = ns.Voice.StandIn(clip and clip.id)
    if standIn then
      T.Tip(string.format(L["Read by %s: %s hasn't recorded this one yet."], standIn, own), "tipDim", true)
    end
    local s = self.full and playerShows()
    if s and (s.quest and UI.CanQueueQuest(s.quest) or (s.key and UI.CanQueue(s.key, s.idx))) then
      T.Tip(L["Click to open. Shift-click adds it to your playlist."], "tipDim", true)
    elseif self.full then
      T.Tip(L["Click to open its story"], "tipDim")
    end
    T.Tip(floating and L["Drag to move. Right-click for options."] or L["Right-click for options."], "tipDim")
    GameTooltip:Show()
  end)
  title:SetScript("OnLeave", function() GameTooltip:Hide() end)
  p.title = title

  -- How far through the playlist: a thin gold status bar under the title, in a gold-rimmed track.
  local track = T.Area(p, "track", "ARTWORK")
  track:SetPoint("TOPLEFT", 9, -32)
  track:SetPoint("TOPRIGHT", -9, -32)
  track:SetHeight(5)
  p.track = track
  local trackRim = CreateFrame("Frame", nil, p)
  trackRim:SetAllPoints(track)
  T.Outline(trackRim, "rule")
  local fill = p:CreateTexture(nil, "OVERLAY")
  if T.HasTexture(T.STATUSBAR) then
    fill:SetTexture(T.STATUSBAR)
    fill:SetVertexColor(T.rgba(T.color.fill))
  else
    T.Fill(fill, "fill")
  end
  fill:SetPoint("TOPLEFT", track, "TOPLEFT", 1, -1)
  fill:SetHeight(3)
  fill:SetWidth(1)
  fill:Hide()
  p.fill = fill

  -- Prev · Play/Pause/Stop (a round gold button) · Next, then where you are in the playlist.
  p.prev = arrowButton(p, "Prev", L["Previous narration"], function() UI.PlaylistPrev() end)
  p.prev:SetPoint("BOTTOMLEFT", 5, 5)
  p.play = T.TransportButton(p, TRANSPORT_PLAY, "primary")
  p.play:SetScript("OnClick", function() UI.PlayerPlay() end)
  p.play:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine(self.tip or L["Play"])
    GameTooltip:Show()
  end)
  p.play:SetScript("OnLeave", function() GameTooltip:Hide() end)
  p.play:SetText(L["Play"])
  p.play:SetPoint("LEFT", p.prev, "RIGHT", TRANSPORT_GAP, 0)
  p.next = arrowButton(p, "Next", L["Next narration"], function() UI.PlayerNext() end)
  p.next:SetPoint("LEFT", p.play, "RIGHT", TRANSPORT_GAP, 0)
  -- Bottom right: the quill from under answers, to report the recording (ClipReport.lua, LOR-232). With
  -- Options > Show the report button on the narration player (reportCross, on by default), it shows while a
  -- recording plays, or after one played (UI.ReportableClip). The right-click menu offers the same box either way.
  local report = CreateFrame("Button", nil, p)
  report:SetSize(14, 14)
  report:SetHitRectInsets(-4, -4, -5, -5)
  report:SetPoint("BOTTOMRIGHT", -14, 11)   -- (clear of the rim: its nib was cut at the edge; 11/4)
  Mark(report, "quill", 14)
  MarkLit(report, false)
  report:SetScript("OnClick", function() UI.ShowClipReport() end)
  report:SetScript("OnEnter", function(self)
    MarkLit(self, true)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine(L["Problem with this narration?"])
    T.Tip(L["A name said wrong, the wrong voice, cut off: tell us, and it's recorded again."], "tipText", true)
    GameTooltip:Show()
  end)
  report:SetScript("OnLeave", function(self)
    MarkLit(self, false)
    GameTooltip:Hide()
  end)
  report:Hide()
  p.report = report
  -- These buttons exist only for recordings with validated real segment files.
  p.back = arrowButton(p, "back10", L["Back 10 seconds"], function() UI.Seek(-10) end)
  p.back:SetPoint("LEFT", p.next, "RIGHT", TRANSPORT_GAP, 0)
  p.forward = arrowButton(p, "forward10", L["Forward 10 seconds"], function() UI.Seek(10) end)
  p.forward:SetPoint("LEFT", p.back, "RIGHT", TRANSPORT_GAP, 0)
  for _, b in ipairs({ p.back, p.forward }) do b:Hide() end
  local progress = CreateFrame("Frame", nil, p)
  progress:SetPoint("TOPLEFT", 9, -30)
  progress:SetPoint("TOPRIGHT", -9, -30)
  progress:SetHeight(10)
  progress:EnableMouse(true)
  progress:SetScript("OnEnter", function(self)
    local state = UI.TransportState()
    if not state then return end
    local function stamp(seconds) return string.format("%d:%02d", math.floor(seconds / 60), math.floor(seconds % 60)) end
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine(stamp(state.offset) .. " / " .. stamp(state.duration))
    T.Tip(L["Resume starts at the previous audio segment."], "tipDim", true)
    GameTooltip:Show()
  end)
  progress:SetScript("OnLeave", function() GameTooltip:Hide() end)
  progress:Hide()
  p.progress = progress
  p.state = Muted(p:CreateFontString(nil, "OVERLAY", T.font.small))
  p.state:SetPoint("LEFT", p.next, "RIGHT", 6, 0)
  p.state:SetPoint("RIGHT", report, "LEFT", -4, 0)
  if floating then   -- the queue's line (updatePlayer): under the buttons, across the player
    p.status = Muted(p:CreateFontString(nil, "OVERLAY", T.font.small))
    p.status:SetPoint("BOTTOMLEFT", 10, 7)
    p.status:SetPoint("BOTTOMRIGHT", -10, 7)
    p.status:SetJustifyH("LEFT")
    if p.status.SetWordWrap then p.status:SetWordWrap(false) end
    p.status:Hide()
  end
  p.state:SetJustifyH("RIGHT")
  if p.state.SetWordWrap then p.state:SetWordWrap(false) end
  if not floating then
    p.mid = CreateFrame("Frame", nil, p)   -- the room between the controls and the Playlist button
    dockLayout(p, false)
  end

  -- A brief gold flash when something is added to the playlist.
  local flash = T.Area(p, "flash", "OVERLAY")
  flash:SetAllPoints()
  flash:Hide()
  p.flash = flash
  return p
end

-- How far through the list's line you are, 0 to 1 (Mike's pick A, 11/11: the bar follows what you hear, and "2 of 3"
-- carries the place in the list): the time it has played over its recording's length, from the pack whose file played
-- (Voice.lastClip: a plain recording's length, a whole story's duration; a second voice filling in for a missing file
-- has its own). nil when that pack gives no length (the bar stays empty rather than guess) or nothing of the list's is
-- under way. When the list stops or holds, the bar keeps where that line was until a line starts, which starts from
-- empty (Play starts it again).
function UI.ListLineShare()
  local pl = UI.pl
  local cur = pl.items[pl.pos]
  if not cur then return nil end
  if UI.speaking and pl.state == "playing" then
    -- (matched on what plays, as Voice's autoPlayingNow does: a quest you queued with +, the Chronicle's Listen and a
    -- book's + have no target and an id that isn't their clip's; a story's passages play under the story's id)
    local clip = ns.Voice.lastClip
    local len = clip and (tonumber(clip.length) or tonumber(clip.duration))
    local ours = clip and clip.id == UI.playingKey
      and (UI.playingId == cur.id or (cur.target ~= nil and UI.playingKey == cur.target.key))
    local share
    if len and len > 0 and ours and type(clip.started) == "number" then
      share = math.min(1, math.max(0, ((GetTime and GetTime() or 0) - clip.started) / len))
    end
    UI.lineBar = { item = cur, share = share }
    return share
  end
  local kept = UI.lineBar
  return kept and kept.item == cur and kept.share or nil
end

-- The bar under the title: `share` of the way along (0 to 1), or empty (nil).
function UI.SetPlayerBar(p, share)
  p.fill:SetShown(share ~= nil)
  if share == nil then return end
  local w = (tonumber((p:GetWidth())) or SIDE_W - 8) - 18
  if p.mid then w = (tonumber((p.mid:GetWidth())) or 0) > 2 and tonumber((p.mid:GetWidth())) - 2 or w - 270 end
  p.fill:SetWidth(math.max(1, w * math.min(1, math.max(0, share))))
end

-- Fill a player in from the playlist and what plays.
local function updatePlayer(p)
  local pl, playing = UI.pl, UI.speaking
  local n, cur = #pl.items, pl.items[pl.pos]
  local list = n > 0
  local oneOff = playing and pl.state ~= "playing"
  local transport = UI.TransportState()
  local title, full, state, button, tip
  if oneOff then
    full = UI.playingLabel or L["narration"]
    title = GOLD .. esc(full) .. "|r"
    -- (a hold: the queue plays what the narration key put in front of it, then stays paused, so it isn't "next")
    local carriesOn = pl.state == "waiting" and not pl.holdAt
    state = list and (carriesOn and L["Your playlist is next"] or L["playlist paused"]) or ""
    button, tip = transport and L["Pause"] or L["Stop"], transport and L["Pause"] or L["Stop narration"]
  elseif not playing and transport and not transport.target.fromPlaylist then
    full = transport.target.label
    title, state = WHITE .. esc(full) .. "|r", L["Paused"]
    button, tip = L["Play"], L["Resume starts at the previous audio segment."]
  elseif list then
    full = cur.label
    local ours = pl.state == "playing" or pl.state == "waiting"
    title = (ours and GOLD or WHITE) .. esc(full) .. "|r"
    state = string.format(L["%d of %d"], pl.pos, n)
    -- (the count carries the place in the list now the bar follows the line: a touch brighter. Mike's pick A, 11/11)
    if not ours then state = L["Paused"] .. "  " .. state else state = WHITE .. state .. "|r" end
    if pl.state == "playing" then
      button, tip = transport and L["Pause"] or L["Stop"], transport and L["Pause your playlist"] or L["Stop narration"]
    else
      button, tip = transport and L["Play"] or L["Restart"],
        transport and L["Resume starts at the previous audio segment."] or L["Click to play it from the start"]
    end
  else
    title = GREY .. L["Nothing playing"] .. "|r"
    state = ""
    button, tip = L["Play"], L["Play everything narrated here"]
  end
  -- The title in its own font; in the small one when it doesn't fit ("Aucune lecture en cours" beside "File
  -- d'attente"), on two lines if it still doesn't. Only a title too long even for that is cut.
  if not p.floating and p.dockJumps ~= (transport ~= nil) then dockLayout(p, transport ~= nil) end
  local tfs = p.title.text
  tfs:SetFontObject(T.font.control)
  tfs:SetText(title)
  local tw, room = T.TextWidth(tfs), tonumber((tfs:GetWidth()))
  local small = tw and room and room > 0 and tw > room
  if small then tfs:SetFontObject(T.font.label) end
  local twoLines = small and (T.TextWidth(tfs) or 0) > room
  if tfs.SetWordWrap then tfs:SetWordWrap(twoLines and true or false) end
  tfs:SetPoint("TOPLEFT", 4, twoLines and 0 or -2)   -- two small lines need the row's full height
  tfs:SetPoint("BOTTOMRIGHT", -6, twoLines and 0 or 2)
  p.title.full = full
  if p.floating and p.status then
    -- The queue's line goes on its own full-width line under the buttons, its title cut first so the count and the
    -- reason stay whole; with nothing to say the line hides and the player keeps its height (Design Lead, #3600).
    local line = UI.QueueLine()
    local room = (tonumber((p:GetWidth())) or SIDE_W - 8) - 20
    if line then
      p.status:SetText(line)
      local limit = 40
      while (T.TextWidth(p.status) or 0) > room and limit > 3 do
        limit = limit - 2
        p.status:SetText(UI.QueueLine(limit))
      end
    end
    local shown = line ~= nil
    if p.statusShown ~= shown then
      p.statusShown = shown
      p:SetHeight(PLAYER_H + (shown and STATUS_H or 0))
      p.prev:ClearAllPoints()
      p.prev:SetPoint("BOTTOMLEFT", 5, 5 + (shown and STATUS_H or 0))
      p.report:ClearAllPoints()
      p.report:SetPoint("BOTTOMRIGHT", -14, 11 + (shown and STATUS_H or 0))
    end
    p.status:SetShown(shown)
    -- The line carries the state; beside the buttons only the count (Design Lead, #3600).
    if shown then state = n > 0 and (WHITE .. string.format(L["%d of %d"], pl.pos, n) .. "|r") or "" end
  else
    state = UI.QueueLine() or state
  end
  p.state:SetText(state)
  p.state:SetShown(transport == nil)
  for _, b in ipairs({ p.back, p.forward, p.progress }) do b:SetShown(transport ~= nil) end
  if transport then
    p.back.tip2, p.forward.tip2 = L["Resume starts at the previous audio segment."], L["Resume starts at the previous audio segment."]
  end
  p.play:SetText(button)   -- hidden; the sign shows it
  p.play.tip = tip
  T.SetIcon(p.play, button == L["Pause"] and "pause" or (button == L["Stop"] and "stop" or "play"))
  -- (just its name by the list sign: a count after it read as part of the name, "Playlist 1"; the playlist itself
  -- says "1 of 4". Design Lead, 11/4)
  p.queue:SetText(L["Playlist"])
  local qfs = p.queue.GetFontString and p.queue:GetFontString()
  local tw = (qfs and T.TextWidth(qfs)) or (p.queue.GetTextWidth and tonumber((p.queue:GetTextWidth()))) or 46
  p.queue:SetWidth(math.max(72, math.ceil(tw + 28)))
  local open = (p.floating and UI.miniQueue and UI.miniQueue:IsShown())
    or (not p.floating and UI.plView and UI.plView:IsShown())
  T.SetButtonSelected(p.queue, open)
  for _, ln in ipairs(p.queue.lines or {}) do
    T.Fill(ln, open and "goldPlaque" or "gold")
  end
  if p.prev.SetEnabled then p.prev:SetEnabled(list) end
  if p.next.SetEnabled then p.next:SetEnabled(list) end
  p.report:SetShown(settings().reportCross ~= false and UI.ReportableClip() ~= nil)
  if transport then UI.SetPlayerBar(p, transport.offset / transport.duration)
  else UI.SetPlayerBar(p, list and not oneOff and UI.ListLineShare() or nil) end
end

-- While a line from the list plays, the bar moves through it (watchPlayback's tick), without the rest of the player.
function UI.MovePlayerBars()
  local share = UI.ListLineShare()
  for _, p in ipairs({ UI.dock or false, UI.mini or false }) do
    if p and p:IsShown() then UI.SetPlayerBar(p, share) end
  end
  if UI.plView and UI.plView:IsShown() then updateNowBar(UI.plUI) end
end

local function flashPlayer()
  for _, p in ipairs({ UI.dock or false, UI.mini or false }) do
    local fl = p and p:IsShown() and p.flash
    if fl then
      local token, step = {}, 0
      fl.token = token
      fl:SetAlpha(1)
      fl:Show()
      local function fade()
        if fl.token ~= token then return end
        step = step + 1
        if step >= 12 then return fl:Hide() end
        fl:SetAlpha(1 - step / 12)
        C_Timer.After(0.08, fade)
      end
      C_Timer.After(0.08, fade)
    end
  end
end
UI.FlashPlayer = flashPlayer

-- Compact Floating Mini-Playlist Popover (LOR-1762 4A) lives in MiniPlaylist.lua (loaded after Player.lua).
UI._updatePlayer = updatePlayer

-- Open or close the right-pane queue drawer inside Your Chronicle.
-- Temporarily hides whichever right-pane page sits underneath (Found, Story, Journey, History) so 3D models and
-- child scrollbars cannot bleed through, and restores it when closed in place (unless `noRestore` is set for tab
-- switches or window close).
function UI.ShowQueue(show, noRestore)
  if not UI.plView then return end
  local wasShown = UI.plView:IsShown()
  if show then
    local hid = UI._queueHid
    if not wasShown then
      ns.Log.Use("tab", "queue")   -- usage counts (LOR-435)
      UI._queueHidSnap = nil
      if UI.storyPage and UI.storyPage:IsShown() then
        hid = "story"
        UI._queueHidSnap = ns.Page and ns.Page.Snapshot and ns.Page.Snapshot() or nil
      elseif UI.foundPage and UI.foundPage:IsShown() then
        hid = "found"
      elseif UI.journeyPage and UI.journeyPage:IsShown() then
        hid = "journey"
      elseif UI.historyFrame and UI.historyFrame:IsShown() then
        hid = "history"
      else
        hid = nil
      end
      UI._queueHid = hid
    end
    -- Show plView BEFORE hiding the underlying right-pane page so Page/Book OnHide hooks and T.CoverChat
    -- see UI.plView:IsShown() == true and neither resurrect Book.frame (3D models) nor flicker UI.scroll.
    UI.plView:Show()
    if not wasShown and hid then
      if hid == "story" and UI.storyPage then UI.storyPage:Hide()
      elseif hid == "found" and UI.foundPage then UI.foundPage:Hide()
      elseif hid == "journey" and UI.journeyPage then UI.journeyPage:Hide()
      elseif hid == "history" and UI.historyFrame then UI.historyFrame:Hide() end
    end
    UI.ShowAskRow()
    UI.RefreshPlaylist()
  else
    UI.plView:Hide()
    local hid = UI._queueHid
    UI._queueHid, UI._queueHidSnap = nil, nil
    -- Restore persistent tab pages (story/found) even during Chronicle OnHide so reopening restores the tab's right pane;
    -- transient overlays (journey/history) only restore when Chronicle stays shown.
    if not noRestore and hid then
      if hid == "story" and UI.storyPage then
        UI.storyPage:Show()
      elseif hid == "found" and ns.Book and ns.Book.frame then
        ns.Book.frame:Show()
        if UI.frame and UI.frame:IsShown() then ns.Book.RefreshPage() end
      elseif UI.frame and UI.frame:IsShown() then
        if hid == "journey" and UI.journeyPage then UI.journeyPage:Show()
        elseif hid == "history" and UI.historyFrame then UI.historyFrame:Show() end
      end
    end
    UI.ShowAskRow()
  end
  if UI.dock then updatePlayer(UI.dock) end
end

-- X forgets the current narration and closes the player across /reload. Queued stories stay for later;
-- playing or adding a story opens the player again. Pause still keeps the current narration's place.
function UI.ClosePlayer()
  if UI.ShowMiniQueue then UI.ShowMiniQueue(false) end
  UI.miniClosed = true
  UI.StopAll()
  local target = UI.resumeTarget or UI.activeTarget or UI.stoppedTarget
  if target then UI.progress[target.key] = nil end
  UI.activeTarget, UI.resumeTarget, UI.stoppedTarget, UI.playingNpc = nil, nil, nil, nil
  UI.SavePlayback()
  UI.UpdateListen()
end

-- Both players and the minimap button's ring: whenever something plays or the playlist changes. The floating
-- player shows only with the panel closed, while something plays or is queued, unless its X put it away.
function UI.UpdateNowPlaying()
  local pl = UI.pl
  if UI.dock then updatePlayer(UI.dock) end
  local mini = UI.mini
  if mini then
    if UI.IsBusy() then UI.miniClosed = nil end
    local want = settings().floatPlayer ~= false and not (UI.frame and UI.frame:IsShown()) and not UI.miniClosed
      and (UI.IsBusy() or UI.TransportState() ~= nil or #pl.items > 0)
    mini:SetShown(want and true or false)
    if not want and UI.ShowMiniQueue then UI.ShowMiniQueue(false) end
    updatePlayer(mini)
    if not want and mini.menu then mini.menu:Hide() end
    UI.KeepPlayerClear()
  end
  if ns.SetButtonsPlaying then ns.SetButtonsPlaying(UI.IsBusy()) end
  if ns.Hooks and ns.Hooks.UpdateQuestPlayButton then ns.Hooks.UpdateQuestPlayButton() end
  if UI.plView and UI.plView:IsShown() then UI.RefreshPlaylist() end
  if UI.miniQueue and UI.miniQueue:IsShown() and UI.RefreshMiniPlaylist then UI.RefreshMiniPlaylist() end
  if ns.Subtitles then ns.Subtitles.Wake() end   -- the words of what plays (Subtitles.lua)
end


UI._placeMini = placeMini
