-- Responsive Illustrated Codex Cards & collapsed Undiscovered drawer for Found (LOR-1762 Phase 3, LOR-1862, LOR-1864).
-- Keeps Found's default view scannable (48x48 3D NPC busts / Blizzard item icons with quality rims / painted .tga
-- crests, title, kind+zone subtitle, NEW badge, Heard/Unheard + clip length, direct Play & Queue buttons) while
-- keeping all frame pools bounded to the visible scroll viewport + buffer.

local _, ns = ...
local Book = ns.Book
local L, T = ns.L, ns.Theme

local BookCards = {}
ns.BookCards = BookCards

local CARD_H, CARD_GAP, EDGE = 66, 8, 3
local MIN_CARD_W, MAX_COLS = 244, 4
local PORTRAIT_SIZE = 48
local PORTRAIT_TOP = math.floor((CARD_H - PORTRAIT_SIZE) / 2)
local BTN_W, BTN_H = 24, 22
local TILE_SIZE, TILE_GAP = 40, 6
local GOLD_PLAQUE = T.color.goldPlaque or { 1.0, 0.847, 0.400, 1 }
local UNDISC_GAP = 10
local BUFFER = CARD_H + CARD_GAP
local FALLBACK_VIEW_H = 350

BookCards.CARD_H = CARD_H
BookCards.CARD_GAP = CARD_GAP
BookCards.CARD_STEP = CARD_H + CARD_GAP
BookCards.PORTRAIT_SIZE = PORTRAIT_SIZE
BookCards.PORTRAIT_TOP = PORTRAIT_TOP

local INK, ACCENT, NOTE = T.color.ink, T.color.inkAccent, T.color.inkNote
local GREEN, AMBER, LIGHT = T.color.inkGreen, T.color.inkAmber, T.color.inkLight
local TILE_KIND = { places = "place", people = "person", items = "item", quests = "quest", topics = "storyline" }

local function esc(s) return (tostring(s or ""):gsub("|", "||")) end
local function entries() return ns.DB and ns.DB.entries or {} end
local function zones() return ns.DB and ns.DB.zones or {} end
local function heard(key) return ns.Voice and ns.Voice.Heard and ns.Voice.Heard(key) or false end

local function setInk(fs, c)
  fs:SetTextColor(c[1], c[2], c[3], 1)
  if fs.SetShadowColor then fs:SetShadowColor(0, 0, 0, 0) end
  fs:SetJustifyH("LEFT")
  return fs
end

local function formatDur(secs)
  secs = tonumber(secs)
  if not secs or secs <= 0 then return nil end
  secs = math.floor(secs + 0.5)
  return string.format("%d:%02d", math.floor(secs / 60), secs % 60)
end

local REL_HINT_PRIORITY = { zone = 1, city = 2, subzone = 3, dungeon = 4, npc = 5, topic = 6 }

local function relPlaceHint(e, db, skipName)
  if not (e and type(e.rel) == "table") then return nil end
  local bestName, bestRank
  for _, rk in ipairs(e.rel) do
    local re = db[rk]
    local rank = re and REL_HINT_PRIORITY[re.t]
    local name = re and type(re.n) == "string" and re.n ~= "" and re.n ~= e.n and re.n ~= skipName and re.n or nil
    if rank and name and (not bestRank or rank < bestRank) then
      bestName, bestRank = name, rank
    end
  end
  return bestName
end

local function baseCardContext(key, e, ck)
  if e.t == "item" then
    local q = ns.Collection and ns.Collection.Quality and ns.Collection.Quality(key)
    local qName = q and q >= 2 and _G["ITEM_QUALITY" .. q .. "_DESC"]
    if type(qName) == "string" and qName ~= "" then
      return qName
    end
  end
  local z = e.z and zones()[e.z]
  local rec = ns.Collection and ns.Collection.Found and ns.Collection.Found(key)
  local place = rec and type(rec.place) == "string" and rec.place ~= "" and rec.place ~= e.n and rec.place or nil
  if ck == Book.ALL or ck == "*search" or ck == "*new" then
    return (z and z.n) or place
  end
  return place or (z and z.n)
end

local function entryNumericId(key, e)
  local id = e and e.m and tonumber(e.m.id)
  if id and id > 0 then return id end
  return tonumber(tostring(key or ""):match(":(%d+)$"))
end

local function cardSubtitle(key, e, ck, disambigCtx, disambigId)
  local parts = {}
  local kl = ns.Page and ns.Page.KindLabel and ns.Page.KindLabel(e.t) or ""
  if kl ~= "" then parts[#parts + 1] = esc(kl) end
  local ctx = disambigCtx or baseCardContext(key, e, ck)
  if e.t == "npc" and ns.BookLinks and ns.BookLinks.QuestCount then
    local qn = ns.BookLinks.QuestCount(key)
    if qn > 0 then
      parts[#parts + 1] = string.format(qn == 1 and L["%d quest"] or L["%d quests"], qn)
    end
  end
  if ctx and ctx ~= "" and ctx ~= kl then parts[#parts + 1] = esc(ctx) end
  if disambigId and disambigId ~= "" then parts[#parts + 1] = esc(disambigId) end
  return table.concat(parts, ns.Lang.Dotted(" · "))
end

-- Binary-search sorted row entries of uniform height `rowH` for inclusive overlap with [minTop, maxBottom].
local function rowBounds(rows, rowH, minTop, maxBottom)
  local lo, hi, first = 1, #rows, #rows + 1
  while lo <= hi do
    local mid = math.floor((lo + hi) / 2)
    if rows[mid].y + rowH >= minTop then
      first = mid
      hi = mid - 1
    else
      lo = mid + 1
    end
  end
  lo, hi = first, #rows
  local last = first - 1
  while lo <= hi do
    local mid = math.floor((lo + hi) / 2)
    if rows[mid].y <= maxBottom then
      last = mid
      lo = mid + 1
    else
      hi = mid - 1
    end
  end
  return first, last
end

-- State for the bounded card & blank-tile pools.
local renderedVersion, renderedFirstCard, renderedLastCard, renderedFirstBlank, renderedLastBlank

local function resetRenderCache()
  renderedVersion = nil
  renderedFirstCard, renderedLastCard = nil, nil
  renderedFirstBlank, renderedLastBlank = nil, nil
end

local function cardPlayState(key)
  local UI = ns.UI
  local hasStory = (key and UI.StoryAudio(key)) and true or false
  local canQueue = (key and UI.CanQueue(key)) and true or false
  local action = canQueue and UI.QueueAction(key) or nil
  local target = hasStory and UI.EntryTarget and UI.EntryTarget(key)
  local playing = (target and UI.IsPlayingTarget and UI.IsPlayingTarget(target))
    or (hasStory and UI.speaking and UI.playingId == key)
    or action == "stop"
  return hasStory, canQueue, action, playing
end

local function updateCardPlay(c)
  if not (c and c.key) then return end
  local hasStory, canQueue, action, playing = cardPlayState(c.key)
  local playable = hasStory or canQueue
  local queued = canQueue and action ~= "add"
  T.Fill(c.bg, playing and "inkNow" or "cardFill")
  c.playBtn:SetShown(playable)
  c.queueBtn:SetShown(canQueue)
  if playable then
    c.playBtn.arrow:SetShown(not playing)
    if c.playBtn.arrow.file then c.playBtn.arrow:SetVertexColor(T.rgba(GOLD_PLAQUE)) end
    if c.playBtn.stop then c.playBtn.stop:SetShown(playing) end
    if canQueue then
      T.StylePlaque(c.queueBtn, queued and "wax" or "vellum", 2)
      c.queueBtn.text:SetText(queued and "-" or "+")
      local qt = queued and LIGHT or INK
      c.queueBtn.text:SetTextColor(qt[1], qt[2], qt[3], 1)
    end
  end
  return playable
end

local function makeCard(i)
  local UI = ns.UI
  local c = CreateFrame("Button", nil, Book.content)
  c:SetSize(240, CARD_H)
  c:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  c.bg = T.Area(c, "cardFill", "BACKGROUND")
  c.bg:SetAllPoints()
  c.edge = T.Outline(c, "inkRim")
  local hl = c:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints()
  hl:SetColorTexture(1, 0.96, 0.84, 0.22)

  -- 48x48 portrait/icon slot reusing Theme.lua's Tile + PlayerModel pool.
  local portrait = T.Tile(c, "place")
  portrait:SetSize(PORTRAIT_SIZE, PORTRAIT_SIZE)
  portrait:SetPoint("TOPLEFT", 8, -PORTRAIT_TOP)
  portrait:EnableMouse(false)
  portrait.rarityEdge = T.Outline(portrait, "tileBrass", "OVERLAY", 2, 1)
  portrait.rarityEdge:SetShown(false)
  c.portrait = portrait

  -- Direct [Play] action button (top-right).
  local playBtn = CreateFrame("Button", nil, c)
  playBtn:SetSize(BTN_W, BTN_H)
  playBtn:SetPoint("TOPRIGHT", -7, -8)
  playBtn.bg = playBtn:CreateTexture(nil, "BACKGROUND")
  playBtn.bg:SetPoint("TOPLEFT", 1, -1); playBtn.bg:SetPoint("BOTTOMRIGHT", -1, 1)
  T.AttachPlaque(playBtn, "primary", { bg = playBtn.bg, studSize = 2 })
  local phl = playBtn:CreateTexture(nil, "HIGHLIGHT")
  phl:SetAllPoints()
  phl:SetColorTexture(1, 0.92, 0.72, 0.18)
  local arrow = playBtn:CreateTexture(nil, "OVERLAY")
  arrow:SetSize(11, 11)
  arrow:SetPoint("CENTER", 1, 0)
  if T.HasTexture(T.ARROW) then
    arrow:SetTexture(T.ARROW)
    if arrow.SetDesaturated then arrow:SetDesaturated(true) end
    arrow:SetVertexColor(T.rgba(GOLD_PLAQUE))
    arrow.file = T.ARROW
  else
    arrow:SetColorTexture(T.rgba(GOLD_PLAQUE))
    arrow:SetSize(7, 7)
  end
  playBtn.arrow = arrow
  local stopSq = playBtn:CreateTexture(nil, "OVERLAY")
  stopSq:SetSize(8, 8)
  stopSq:SetPoint("CENTER", 0, 0)
  stopSq:SetColorTexture(T.rgba(GOLD_PLAQUE))
  stopSq:Hide()
  playBtn.stop = stopSq
  playBtn:SetScript("OnClick", function()
    if not c.key then return end
    local hasStory, canQueue, action, playing = cardPlayState(c.key)
    if playing then
      if action == "stop" then UI.DoQueueAction(c.key) else UI.StopAll(true) end
    elseif hasStory then
      UI.PlayEntry(c.key)
    elseif canQueue then
      Book.Play({ c.key })
    end
    BookCards.UpdateListen()
  end)
  playBtn:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    local _, _, _, playing = cardPlayState(c.key)
    GameTooltip:AddLine(playing and L["Stop narration"] or L["Listen"])
    GameTooltip:Show()
  end)
  playBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
  c.playBtn = playBtn

  -- Direct [+] / [-] Queue toggle button (bottom-right).
  local queueBtn = CreateFrame("Button", nil, c)
  queueBtn:SetSize(BTN_W, BTN_H)
  queueBtn:SetPoint("BOTTOMRIGHT", -7, 8)
  queueBtn.bg = queueBtn:CreateTexture(nil, "BACKGROUND")
  queueBtn.bg:SetPoint("TOPLEFT", 1, -1); queueBtn.bg:SetPoint("BOTTOMRIGHT", -1, 1)
  T.AttachPlaque(queueBtn, "vellum", { bg = queueBtn.bg, studSize = 2 })
  local qhl = queueBtn:CreateTexture(nil, "HIGHLIGHT")
  qhl:SetAllPoints()
  qhl:SetColorTexture(1, 0.92, 0.72, 0.22)
  local qText = queueBtn:CreateFontString(nil, "OVERLAY", T.font.label)
  qText:SetPoint("CENTER", 0, 0)
  qText:SetJustifyH("CENTER")
  qText:SetJustifyV("MIDDLE")
  if qText.SetShadowColor then qText:SetShadowColor(0, 0, 0, 0) end
  queueBtn.text = qText
  queueBtn:SetScript("OnClick", function()
    if not (c.key and UI.CanQueue(c.key)) then return end
    if UI.QueuedIndex(c.key) then
      UI.RemoveQueued(c.key)
    else
      UI.QueueLink(c.key)
    end
    Book.RefreshPage()
  end)
  queueBtn:SetScript("OnEnter", function(self)
    if not c.key then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(UI.QueuedIndex(c.key) and L["Remove from playlist"] or L["Add to playlist"])
    GameTooltip:Show()
  end)
  queueBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
  c.queueBtn = queueBtn

  -- Compact NEW pill on Line 1 right (oxblood fill + cream ink).
  local newPill = CreateFrame("Frame", nil, c)
  newPill:SetHeight(14)
  newPill.bg = T.Area(newPill, "inkAccent", "BACKGROUND")
  newPill.bg:SetAllPoints()
  local nt = newPill:CreateFontString(nil, "OVERLAY", T.font.small)
  nt:SetPoint("CENTER", 0, 0)
  nt:SetTextColor(LIGHT[1], LIGHT[2], LIGHT[3], 1)
  if nt.SetShadowColor then nt:SetShadowColor(0, 0, 0, 0) end
  if nt.SetWordWrap then nt:SetWordWrap(false) end
  nt:SetText(L["New"])
  newPill:SetWidth(math.max(28, math.ceil((T.TextWidth(nt) or 22) + 8)))
  newPill.text = nt
  newPill:Hide()
  c.newPill = newPill

  -- Line 1: Entry title.
  local name = setInk(c:CreateFontString(nil, "OVERLAY", T.font.body), INK)
  if name.SetWordWrap then name:SetWordWrap(false) end
  c.name = name

  -- Line 2: Kind · Zone / Rarity subtitle.
  local sub = setInk(c:CreateFontString(nil, "OVERLAY", T.font.label), NOTE)
  if sub.SetWordWrap then sub:SetWordWrap(false) end
  c.sub = sub

  -- Line 3: Status dot/check + Heard/Unheard + clip length.
  local dot = CreateFrame("Frame", nil, c)
  dot:SetSize(10, 10)
  dot:SetPoint("TOPLEFT", portrait, "TOPRIGHT", 8, -37)
  local core = dot:CreateTexture(nil, "ARTWORK")
  core:SetAllPoints()
  if T.HasTexture(T.DISC) then
    core:SetTexture(T.DISC)
  else
    core:SetColorTexture(1, 1, 1, 1)
  end
  dot.core = core
  dot.tick = T.HeardTick(dot, 8)
  c.statusDot = dot

  local status = setInk(c:CreateFontString(nil, "OVERLAY", T.font.label), NOTE)
  if status.SetWordWrap then status:SetWordWrap(false) end
  status:SetPoint("LEFT", dot, "RIGHT", 4, 0)
  c.status = status

  c:SetScript("OnClick", function(self, button)
    if not self.key then return end
    if button == "RightButton" then return Book.PageMenu(self, self.key, "found") end
    if IsShiftKeyDown and IsShiftKeyDown() then
      if UI.CanQueue(self.key) then UI.DoQueueAction(self.key) end
      return Book.RefreshPage()
    end
    ns.Page.Show(self.key, "found")
  end)
  c:SetScript("OnEnter", function(self)
    if not self.key then return end
    Book.ShowEntryTooltip(self, self.key, self.kind, true, self.sealed)
    Book.FootHint(self.key)
  end)
  c:SetScript("OnLeave", function()
    GameTooltip:Hide()
    Book.FootHint(nil)
  end)

  Book.cards[i] = c
  return c
end

local function setCard(c, it, done, ck)
  local UI = ns.UI
  local e = entries()[it.key]
  if not e then c:Hide(); return end
  if c.key ~= it.key and c.portrait.figure then c.portrait:SetFigure(nil) end
  c.key, c.kind, c.found = it.key, it.kind, true
  local sealed = Book.Sealed(it.key, done)
  c.sealed = sealed

  -- Portrait slot: real Blizzard item icon when known, else painted .tga crest / fallback.
  local iconKind = (it.kind == "items" and Book.ItemIcon(it.key)) or TILE_KIND[it.kind]
  c.portrait:SetKind(iconKind)
  c.portrait:SetState(sealed and { sealed = true } or "found")
  local rc = Book.RarityInk(it.key)
  c.portrait.edge:SetColor("tileBrass")
  if rc then
    local q = ns.Collection and ns.Collection.Quality and ns.Collection.Quality(it.key)
    local qc = q and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
    if qc then
      c.portrait.rarityEdge:SetColor({ qc.r, qc.g, qc.b, 1 })
    else
      c.portrait.rarityEdge:SetColor({ math.min(1, rc[1] * 1.45 + 0.18), math.min(1, rc[2] * 1.45 + 0.18), math.min(1, rc[3] * 1.45 + 0.18), 1 })
    end
  end
  c.portrait.rarityEdge:SetShown(rc ~= nil)

  -- Play / Queue buttons (only when narrated/playable).
  local playable = updateCardPlay(c)

  local rightPad = playable and -(BTN_W + 13) or -8
  local isNew = ns.Collection and ns.Collection.IsNew and ns.Collection.IsNew(it.key) or false
  c.newPill:SetShown(isNew)
  c.name:ClearAllPoints()
  c.name:SetPoint("TOPLEFT", c.portrait, "TOPRIGHT", 8, 1)
  if isNew then
    c.newPill:ClearAllPoints()
    c.newPill:SetPoint("TOPRIGHT", c, "TOPRIGHT", rightPad, -9)
    c.name:SetPoint("TOPRIGHT", c.newPill, "TOPLEFT", -4, 1)
  else
    c.name:SetPoint("TOPRIGHT", c, "TOPRIGHT", rightPad, -(PORTRAIT_TOP - 1))
  end
  c.name:SetText(esc(e.n))
  Book.NameInk(c.name, it.key, INK)

  c.sub:ClearAllPoints()
  c.sub:SetPoint("TOPLEFT", c.portrait, "TOPRIGHT", 8, -19)
  c.sub:SetPoint("TOPRIGHT", c, "TOPRIGHT", rightPad, -(PORTRAIT_TOP + 19))
  c.sub:SetText(cardSubtitle(it.key, e, ck, it.disambigCtx, it.disambigId))

  local isHeard = heard(it.key)
  local dur = playable and formatDur(ns.Voice and ns.Voice.ClipLength and ns.Voice.ClipLength(it.key)) or nil
  local dotSep = ns.Lang.Dotted(" · ")
  local statusText, statusColor, dotColor
  if isHeard then
    statusText = L["Heard"] .. (dur and (dotSep .. dur) or "")
    statusColor, dotColor = GREEN, T.color.dotGreen
  elseif playable then
    statusText = L["Unheard"] .. (dur and (dotSep .. dur) or "")
    statusColor, dotColor = AMBER, AMBER
  else
    statusText = L["Found"]
    statusColor, dotColor = NOTE, T.color.inkFaded
  end
  c.statusDot.core:SetVertexColor(dotColor[1], dotColor[2], dotColor[3], 1)
  c.statusDot.tick:SetShown(isHeard)
  c.status:ClearAllPoints()
  c.status:SetPoint("LEFT", c.statusDot, "RIGHT", 4, 0)
  c.status:SetPoint("RIGHT", c, "TOPRIGHT", rightPad, -(PORTRAIT_TOP + 37 + 5))
  c.status:SetText(statusText)
  setInk(c.status, statusColor)

  c:Show()
end

local function makeBlankTile(i)
  local b = T.Tile(Book.content, "place")
  b:SetSize(TILE_SIZE, TILE_SIZE)
  b:SetScript("OnEnter", function(self)
    Book.ShowEntryTooltip(self, self.key, self.kind, false, false)
  end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  Book.blankTiles[i] = b
  return b
end

function BookCards.ReleaseFigures()
  for _, c in ipairs(Book.cards or {}) do
    if c.portrait and c.portrait.figure then c.portrait:SetFigure(nil) end
  end
end

function BookCards.Hide()
  resetRenderCache()
  BookCards.ReleaseFigures()
  for _, c in ipairs(Book.cards or {}) do
    c.key, c.x, c.y = nil, nil, nil
    c:Hide()
  end
  for _, b in ipairs(Book.blankTiles or {}) do
    b.key, b.x, b.y = nil, nil, nil
    b:Hide()
  end
  if Book.undiscButton then Book.undiscButton:Hide() end
end

-- Sync 3D PlayerModel portraits for wholly visible People cards; releases off-screen models first so the pool
-- never starves or bleeds across ScrollFrame edges during rapid scrolling.
function BookCards.UpdateFigures()
  local sf = Book.scroll
  local layout = Book.layout
  if not (sf and Book.Visible() and layout and layout.mode == "cards") then
    BookCards.ReleaseFigures()
    return
  end
  local top = tonumber(sf:GetVerticalScroll()) or 0
  local height = tonumber(sf:GetHeight()) or 0
  local bottom = height > 0 and top + height or math.huge
  local need = {}
  for _, c in ipairs(Book.cards or {}) do
    local slotTop = c.y and (c.y + PORTRAIT_TOP)
    local slotBottom = slotTop and (slotTop + PORTRAIT_SIZE)
    local want = c:IsShown() and c.kind == "people" and c.found and slotTop and slotTop >= top and slotBottom <= bottom
    if not want then
      c.portrait:SetFigure(nil)
    else
      local id = Book.Look(c.key)
      if not id then
        c.portrait:SetFigure(nil)
      elseif not (c.portrait.figure and c.portrait.figureID == id) then
        need[#need + 1] = c
      end
    end
  end
  if #need > 1 then
    table.sort(need, function(a, b)
      if a.y ~= b.y then return a.y < b.y end
      return (a.x or 0) < (b.x or 0)
    end)
  end
  for _, c in ipairs(need) do
    c.portrait:SetFigure(Book.Look(c.key))
  end
end

function BookCards.Render(force)
  local layout = Book.layout
  if not (layout and layout.mode == "cards" and Book.Visible()) then return end
  local sf = Book.scroll
  local top = sf and tonumber(sf:GetVerticalScroll()) or 0
  local height = sf and tonumber(sf:GetHeight()) or 0
  local viewH = height > 0 and height or FALLBACK_VIEW_H
  local minTop, maxBottom = top - BUFFER, top + viewH + BUFFER

  local firstCard, lastCard = rowBounds(layout.cardRows, CARD_H, minTop, maxBottom)
  local firstBlank, lastBlank = 1, 0
  if layout.showUndisc and #layout.blankRows > 0 then
    firstBlank, lastBlank = rowBounds(layout.blankRows, TILE_SIZE, minTop, maxBottom)
  end

  if not force and renderedVersion == layout.version
      and renderedFirstCard == firstCard and renderedLastCard == lastCard
      and renderedFirstBlank == firstBlank and renderedLastBlank == lastBlank then
    BookCards.UpdateFigures()
    return
  end

  -- Virtualized responsive Codex Cards.
  local wantedCards = {}
  for r = firstCard, lastCard do
    for _, it in ipairs(layout.cardRows[r].items) do wantedCards[it.key] = it end
  end
  local keptCards, freeCards = {}, {}
  for i = 1, #Book.cards do
    local c = Book.cards[i]
    local it = c:IsShown() and c.key and wantedCards[c.key]
    if it and not keptCards[it.key] then
      keptCards[it.key] = c
      if force or c.x ~= it.x or c.y ~= it.y or c.cardW ~= layout.cardW then
        c.x, c.y, c.cardW = it.x, it.y, layout.cardW
        c:SetWidth(layout.cardW)
        c:ClearAllPoints()
        c:SetPoint("TOPLEFT", it.x, -it.y)
      end
      if force then setCard(c, it, layout.done, layout.ck) end
    else
      freeCards[#freeCards + 1] = c
    end
  end
  for r = firstCard, lastCard do
    for _, it in ipairs(layout.cardRows[r].items) do
      if not keptCards[it.key] then
        local c = table.remove(freeCards) or makeCard(#Book.cards + 1)
        c.x, c.y, c.cardW = it.x, it.y, layout.cardW
        c:SetWidth(layout.cardW)
        c:ClearAllPoints()
        c:SetPoint("TOPLEFT", it.x, -it.y)
        setCard(c, it, layout.done, layout.ck)
        keptCards[it.key] = c
      end
    end
  end
  for _, c in ipairs(freeCards) do
    c.portrait:SetFigure(nil)
    c.key, c.x, c.y = nil, nil, nil
    c:Hide()
  end

  -- Undiscovered toggle pill is laid out in Book.chips (Book.lua layoutFilters) above Book.scroll.
  if Book.undiscButton then
    Book.undiscButton:SetShown(layout.undiscCount > 0)
  end

  -- Virtualized blank tiles inside expanded Undiscovered drawer.
  local wantedBlanks = {}
  if layout.showUndisc then
    for r = firstBlank, lastBlank do
      for _, it in ipairs(layout.blankRows[r].items) do wantedBlanks[it.key] = it end
    end
  end
  local keptBlanks, freeBlanks = {}, {}
  for i = 1, #Book.blankTiles do
    local b = Book.blankTiles[i]
    local it = b:IsShown() and b.key and wantedBlanks[b.key]
    if it and not keptBlanks[it.key] then
      keptBlanks[it.key] = b
      if force or b.x ~= it.x or b.y ~= it.y then
        b.x, b.y = it.x, it.y
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", it.x, -it.y)
      end
      if force then
        b:SetKind(TILE_KIND[it.kind])
        b.key, b.kind, b.found = it.key, it.kind, false
        b:SetState("blank")
      end
    else
      freeBlanks[#freeBlanks + 1] = b
    end
  end
  if layout.showUndisc then
    for r = firstBlank, lastBlank do
      for _, it in ipairs(layout.blankRows[r].items) do
        if not keptBlanks[it.key] then
          local b = table.remove(freeBlanks) or makeBlankTile(#Book.blankTiles + 1)
          b.x, b.y = it.x, it.y
          b:ClearAllPoints()
          b:SetPoint("TOPLEFT", it.x, -it.y)
          b:SetKind(TILE_KIND[it.kind])
          b.key, b.kind, b.found = it.key, it.kind, false
          b:SetState("blank")
          b:Show()
          keptBlanks[it.key] = b
        end
      end
    end
  end
  for _, b in ipairs(freeBlanks) do
    b.key, b.x, b.y = nil, nil, nil
    b:Hide()
  end

  renderedVersion = layout.version
  renderedFirstCard, renderedLastCard = firstCard, lastCard
  renderedFirstBlank, renderedLastBlank = firstBlank, lastBlank
  BookCards.UpdateFigures()
end

function BookCards.UpdateListen()
  for _, c in ipairs(Book.cards or {}) do
    if c:IsShown() and c.key then updateCardPlay(c) end
  end
end

function BookCards.BuildLayout(ck, tiles, cw, version, done, emptyBottom)
  Book.cards = Book.cards or {}
  Book.blankTiles = Book.blankTiles or {}
  local foundItems, blankItems = {}, {}
  for _, it in ipairs(tiles) do
    if it.found then foundItems[#foundItems + 1] = it
    else blankItems[#blankItems + 1] = it end
  end

  local db = entries()
  local titleCounts = {}
  for _, it in ipairs(foundItems) do
    local e = db[it.key]
    local n = e and e.n
    if type(n) == "string" and n ~= "" then
      titleCounts[n] = (titleCounts[n] or 0) + 1
    end
  end
  local dupCtx, dupPairs = {}, {}
  for _, it in ipairs(foundItems) do
    local e = db[it.key]
    local n = e and e.n
    if n and (titleCounts[n] or 0) > 1 then
      local ctx = baseCardContext(it.key, e, ck) or relPlaceHint(e, db)
      dupCtx[it.key] = ctx
      local pair = n .. "\0" .. (ctx or "")
      dupPairs[pair] = (dupPairs[pair] or 0) + 1
    end
  end
  -- If two same-titled cards share the same base zone (e.g. Ironforge vs Gnomeregan in rel), refine before fallback IDs.
  local finalCtx, finalPairs = {}, {}
  for _, it in ipairs(foundItems) do
    local e = db[it.key]
    local n = e and e.n
    if n and (titleCounts[n] or 0) > 1 then
      local ctx = dupCtx[it.key]
      if dupPairs[n .. "\0" .. (ctx or "")] > 1 then
        local alt = relPlaceHint(e, db, ctx)
        if alt then ctx = alt end
      end
      finalCtx[it.key] = ctx
      local pair = n .. "\0" .. (ctx or "")
      finalPairs[pair] = (finalPairs[pair] or 0) + 1
    end
  end

  local cols = math.max(1, math.min(MAX_COLS, math.floor((cw - 2 * EDGE + CARD_GAP) / (MIN_CARD_W + CARD_GAP))))
  local cardW = math.max(160, math.floor((cw - 2 * EDGE - (cols - 1) * CARD_GAP) / cols))
  local cardRows = {}
  local top = EDGE
  if #foundItems > 0 then
    local rowCount = math.ceil(#foundItems / cols)
    for r = 0, rowCount - 1 do
      local rowY = top + r * (CARD_H + CARD_GAP)
      local first = r * cols + 1
      local last = math.min(#foundItems, first + cols - 1)
      local items = {}
      for j = first, last do
        local it = foundItems[j]
        local e = db[it.key]
        local n = e and e.n
        local dCtx, dId
        if n and (titleCounts[n] or 0) > 1 then
          dCtx = finalCtx[it.key]
          if finalPairs[n .. "\0" .. (dCtx or "")] > 1 or not dCtx then
            local nid = entryNumericId(it.key, e)
            if nid then dId = "#" .. nid end
          end
        end
        items[#items + 1] = {
          key = it.key,
          kind = it.kind,
          found = true,
          disambigCtx = dCtx,
          disambigId = dId,
          col = j - first,
          x = EDGE + (j - first) * (cardW + CARD_GAP),
          y = rowY,
        }
      end
      cardRows[#cardRows + 1] = { y = rowY, items = items }
    end
    top = top + rowCount * (CARD_H + CARD_GAP) - CARD_GAP
  end

  local showUndisc = #blankItems > 0 and (Book.showUndiscovered or Book.EffectivePages(ck) == "blank")
  local blankY = 0
  local blankRows = {}
  if #blankItems > 0 then
    local padTop = (tonumber(emptyBottom) or 0) > 0 and (math.ceil(emptyBottom) + 8) or EDGE
    if showUndisc then
      blankY = #foundItems > 0 and (top + UNDISC_GAP) or padTop
      local bCols = math.max(1, math.floor((cw - 2 * EDGE + TILE_GAP) / (TILE_SIZE + TILE_GAP)))
      local bRowCount = math.ceil(#blankItems / bCols)
      for r = 0, bRowCount - 1 do
        local rowY = blankY + r * (TILE_SIZE + TILE_GAP)
        local first = r * bCols + 1
        local last = math.min(#blankItems, first + bCols - 1)
        local items = {}
        for j = first, last do
          local it = blankItems[j]
          items[#items + 1] = {
            key = it.key,
            kind = it.kind,
            found = false,
            col = j - first,
            x = EDGE + (j - first) * (TILE_SIZE + TILE_GAP),
            y = rowY,
          }
        end
        blankRows[#blankRows + 1] = { y = rowY, items = items }
      end
      top = blankY + bRowCount * (TILE_SIZE + TILE_GAP) - TILE_GAP + EDGE
    elseif #foundItems == 0 then
      top = padTop
    end
  end

  local layout = {
    mode = "cards",
    ck = ck,
    version = version,
    width = cw,
    cardW = cardW,
    cols = cols,
    rows = cardRows,   -- alias so layout.rows works uniformly across views
    cardRows = cardRows,
    blankRows = blankRows,
    foundCount = #foundItems,
    undiscCount = #blankItems,
    blankY = blankY,
    showUndisc = showUndisc,
    totalHeight = math.max(20, top + EDGE),
    done = done,
  }
  return layout
end
