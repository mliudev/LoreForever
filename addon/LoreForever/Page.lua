-- A story's page (v2 "Your Chronicle", slice 2; the two-page spread, look slice V3): one page for a place, person, item
-- or quest, opened from every way in (the tooltip keys, the quest window's Lore button, names in answers and chat, the
-- Here list), over the conversation like the Journey page. It reads as an open book:
--   left page   the story: its title, "kind · place · rarity", Listen with the
--               narrator and how long it runs, the story under an illuminated initial, its sections, and the passages
--               your quests haven't opened yet as seals
--   right page  what's yours: when and where you found it (and the quest you were on), for a quest what you read of it
--               (the text the game showed you, kept) with a Listen for what its quest giver said, the pages on the
--               same road you've found as cards with the storyline it belongs to; at its foot "Ask about it in Here"
--               and, opened from Found's list, Previous / Next through that list
-- Asking is Here's: the page has no questions or ask line of its own (one job per tab, Mike's pick of 10/25).

local _, ns = ...
local Page = {}
ns.Page = Page
local L, T = ns.L, ns.Theme

-- Parchment inks: the book's own (Theme.lua).
local INK, ACCENT, NOTE = T.color.ink, T.color.inkAccent, T.color.inkNote
local PAD, GAP, RELATED_MAX = 16, 10, 6
local CARD, CELL = 36, 92                     -- a same-road card, and the room it takes with its name
local SCROLL_W = 22                           -- what a scroll bar takes beside its text
-- What kind of page it is, by entry type (read through L when shown: the language pack loads after this file).
local KIND = { zone = "Zone", city = "City", dungeon = "Dungeon", subzone = "Place", npc = "Person", item = "Item",
  quest = "Quest", topic = "Of Azeroth" }
local KIND_L = { Zone = function() return L["Zone"] end, City = function() return L["City"] end,
  Dungeon = function() return L["Dungeon"] end, Place = function() return L["Place"] end,
  Person = function() return L["Person"] end, Item = function() return L["Item"] end,
  Quest = function() return L["Quest"] end, ["Of Azeroth"] = function() return L["Of Azeroth"] end }

local function esc(s) return (tostring(s or ""):gsub("|", "||")) end
local function settings() return (LoreForeverDB and LoreForeverDB.settings) or {} end
local function entries() return ns.DB and ns.DB.entries or {} end
local function try(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, a, b = pcall(fn, ...)
  if ok then return a, b end
end

local function ink(fs, c)
  fs:SetTextColor(c[1], c[2], c[3], 1)
  if fs.SetShadowColor then fs:SetShadowColor(0, 0, 0, 0) end
  fs:SetJustifyH("LEFT")
  if fs.SetWordWrap then fs:SetWordWrap(true) end
  return fs
end

local function fitWidth(b, min)
  b:SetWidth(math.max(min or 60, math.floor((T.TextWidth(b:GetFontString()) or 40) + 24)))
end

-- The pool of text lines and buttons in the scrolling bodies, reused between pages: per body (the left page's, the
-- right page's), because a font string can't change its parent.
local pools = {}
local function take(content, kind, make)
  local pool = pools[content]
  if not pool then pool = {}; pools[content] = pool end
  local list = pool[kind]
  if not list then list = {}; pool[kind] = list end
  list.n = (list.n or 0) + 1
  local o = list[list.n]
  if not o then o = make(content); list[list.n] = o end
  o:ClearAllPoints()
  o:Show()
  return o
end
local function release()
  for _, pool in pairs(pools) do
    for _, list in pairs(pool) do
      for i = 1, #list do list[i]:Hide() end
      list.n = 0
    end
  end
end

-- What kind of page an entry type is ("Person"), in the reading language.
function Page.KindLabel(t) return KIND[t] and KIND_L[KIND[t]]() or "" end

-- An item page's rarity as ink on the parchment: the game's item colours, darkened to read on paper (slice 6). nil
-- for anything else, and for common items (they keep the page's own ink).
local RARITY = { [0] = { 0.36, 0.34, 0.30 }, [2] = { 0.06, 0.40, 0.02 }, [3] = { 0.00, 0.28, 0.62 },
  [4] = { 0.42, 0.10, 0.62 }, [5] = { 0.70, 0.32, 0.00 }, [6] = { 0.56, 0.44, 0.16 }, [7] = { 0.00, 0.40, 0.56 } }
function Page.RarityInk(key)
  local q = ns.Collection and ns.Collection.Quality(key)
  return q and RARITY[q] or nil
end

-- The rarity as a word in its own ink ("Rare"), for the line under the title: the game's own name for it, nothing for
-- anything that isn't a coloured item.
local function rarityWord(key)
  local q = ns.Collection and ns.Collection.Quality(key)
  local B = ns.Book
  local c = q and ((B and B.RarityInk and B.RarityInk(key)) or RARITY[q])   -- the same ink as the title's
  local name = q and _G["ITEM_QUALITY" .. q .. "_DESC"]
  if not (c and type(name) == "string" and name ~= "") then return nil end
  return string.format("|cff%02x%02x%02x%s|r", math.floor(c[1] * 255 + 0.5), math.floor(c[2] * 255 + 0.5),
    math.floor(c[3] * 255 + 0.5), esc(name))
end

-- "m:ss" for a length in seconds.
local function clock(secs)
  secs = math.max(0, math.floor((tonumber(secs) or 0) + 0.5))
  return string.format("%d:%02d", math.floor(secs / 60), secs % 60)
end

-- A narrator's name from its pack's title: "Lore Forever: item stories (male narrator)" is the male narrator, "Lore
-- Forever male narrator" too, and a community voice keeps its own name.
local function narratorName(title)
  title = tostring(title or "")
  local inner = title:match("%(([^%)]+)%)")
  if inner then return inner end
  local rest = title:gsub("^Lore Forever[%s:%-\226\128\148]*", "")
  return rest ~= "" and rest or nil
end

-- Who reads the page and for how long, as the voices have it: the first recording's pack and its length. Both can be
-- nil (an older pack states no length). Nothing is loaded for this: it reads what the voices already know.
function Page.Narration(key)
  local V = ns.Voice
  local paths = V and V.active and (V.active[key] or (V.questPaths and V.questPaths[key]))
  local path = type(paths) == "table" and paths[1]
  local pack = path and try(V.PackOf, path)
  if not pack then return nil end
  local title = try(V.PackName, pack)
  local length = try(V.PackLength, ns.Packs and ns.Packs.data and ns.Packs.data[pack], key)
  return narratorName(title), length
end

-- The same as one line, "narrator · m:ss" (the page's own, and the Listen icon's tooltip on a story card), or nil.
function Page.NarrationLine(key)
  local who, secs = Page.Narration(key)
  local parts = {}
  if who then parts[#parts + 1] = esc(who) end
  if secs then parts[#parts + 1] = clock(secs) end
  return parts[1] and table.concat(parts, ns.Lang.Dotted(" · ")) or nil
end

-- The page's own frame is only the book's outline; the two pages are on it. It lies over the whole book while it's
-- open (the sidebar too: the story takes both pages), above the foot player and beside the ribbons.

function Page.Create(f)
  local UI = ns.UI
  local p = CreateFrame("Frame", "LoreForeverStoryPage", f)
  p:SetPoint("TOPLEFT", 8, -60)
  p:SetPoint("BOTTOMRIGHT", -36, UI.DOCK_H or 80)
  p:SetFrameLevel((f:GetFrameLevel() or 1) + 20)
  T.CoverChat(p)
  p:Hide()
  Page.frame = p

  -- The left page: the story. The right page: what's yours.
  local lp = CreateFrame("Frame", nil, p)
  lp:EnableMouse(true)
  T.Parchment(lp, "left")
  local rp = CreateFrame("Frame", nil, p)
  rp:EnableMouse(true)
  T.Parchment(rp, "right")
  Page.left, Page.right = lp, rp

  local back = T.Button(lp, L["Back"], "paper")
  back:SetHeight(22)
  back:SetPoint("TOPRIGHT", -PAD - 4, -8)
  fitWidth(back, 70)
  back:SetScript("OnClick", function() Page.Back() end)
  Page.backButton = back

  local icon = T.Tile(lp, "place")
  icon:SetSize(48, 48)
  icon:SetPoint("TOPLEFT", PAD, -12)
  icon:EnableMouse(true)
  icon.rarityEdge = T.Outline(icon, "tileBrass", "OVERLAY", 2, 1)
  icon.rarityEdge:SetShown(false)
  icon.hoverEdge = T.Outline(icon, "gold", "OVERLAY", 2, 2)
  icon.hoverEdge:SetShown(false)
  icon:SetScript("OnEnter", function(self)
    if self.hoverEdge then self.hoverEdge:SetShown(true) end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(L["Click to enlarge portrait"])
    GameTooltip:Show()
  end)
  icon:SetScript("OnLeave", function(self)
    if self.hoverEdge then self.hoverEdge:SetShown(false) end
    GameTooltip:Hide()
  end)
  icon:SetScript("OnClick", function()
    if Page.OpenPortraitLightbox then Page.OpenPortraitLightbox() end
  end)
  Page.icon = icon

  local title = ink(lp:CreateFontString(nil, "OVERLAY", T.font.place), ACCENT)
  title:SetPoint("TOPLEFT", icon, "TOPRIGHT", 10, -1)
  title:SetPoint("RIGHT", back, "LEFT", -8, 0)
  if title.SetJustifyV then title:SetJustifyV("TOP") end
  if title.SetMaxLines then title:SetMaxLines(2) end
  Page.title = title
  local sub = ink(lp:CreateFontString(nil, "OVERLAY", T.font.label), NOTE)
  sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -3)
  sub:SetPoint("RIGHT", lp, "RIGHT", -PAD - 8, 0)
  if sub.SetJustifyV then sub:SetJustifyV("TOP") end
  Page.sub = sub

  -- Listen + playlist: the story card's pill (T.Pill, 24 tall by a heading): play (or stop), and + to add it to the
  -- playlist (- to take it out); Shift-click on play adds it too (the same meaning everywhere). Who reads it and its
  -- length stand after it as text (Page.UpdateListen keeps it in step with what plays and what's queued).
  local listen = T.Pill(lp, 24)
  listen:SetPoint("TOPLEFT", lp, "TOPLEFT", PAD, -68)
  listen.play:SetScript("OnClick", function()
    local key = Page.key
    if not key then return end
    if IsShiftKeyDown and IsShiftKeyDown() then return UI.DoQueueAction(key) end
    if listen.playing then UI.StopAll(true) else UI.PlayEntry(key, nil, true) end
  end)
  listen.play.onEnter = function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    if listen.playing then GameTooltip:AddLine(L["Stop"]) else
      GameTooltip:AddLine(Page.dialogue and L["Listen to the story"] or L["Listen"])   -- (the quest giver's is on the right)
      T.Tip(L["Shift-click: add to your playlist"], "tipDim", true)
    end
    GameTooltip:Show()
  end
  listen.add:SetScript("OnClick", function() if Page.key then UI.DoQueueAction(Page.key) end end)
  listen.add.onEnter = function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    local action = Page.key and UI.QueueAction(Page.key)
    GameTooltip:AddLine(action == "remove" and L["Remove from playlist"] or L["Add to playlist"])
    GameTooltip:Show()
  end
  listen.play.onLeave = function() GameTooltip:Hide() end
  listen.add.onLeave = listen.play.onLeave
  Page.listen = listen
  local length = ink(lp:CreateFontString(nil, "OVERLAY", T.font.label), NOTE)
  length:SetPoint("LEFT", listen, "RIGHT", 8, 0)
  length:SetPoint("RIGHT", lp, "RIGHT", -PAD - 8, 0)
  Page.length = length
  local unvoiced = ink(lp:CreateFontString(nil, "OVERLAY", T.font.label), NOTE)
  unvoiced:SetPoint("TOPLEFT", lp, "TOPLEFT", PAD, -68)
  unvoiced:SetPoint("RIGHT", lp, "RIGHT", -PAD - 8, 0)
  Page.unvoiced = unvoiced

  -- The right page's foot: "Ask about it in Here ›" (the story told in the conversation, ready for a question), and,
  -- for a page opened from Found's list, Previous / where it is / Next through that list.
  local foot = CreateFrame("Frame", nil, rp)
  foot:SetPoint("BOTTOMLEFT", PAD, 8)
  foot:SetPoint("BOTTOMRIGHT", -PAD, 8)
  foot:SetHeight(24)
  Page.foot = foot
  local askIn = UI.TextButton(foot, 200, 20, T.font.body, nil, true)
  askIn:SetPoint("BOTTOMLEFT", -6, 2)
  askIn.text:ClearAllPoints()   -- (one line at its own width: the button fits it, Layout)
  askIn.text:SetPoint("LEFT", 6, 0)
  if askIn.text.SetWordWrap then askIn.text:SetWordWrap(false) end
  askIn:SetScript("OnClick", function() if Page.key then UI.AskInHere(Page.key) end end)
  askIn:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    local e = Page.key and entries()[Page.key]
    GameTooltip:AddLine(e and e.n and string.format(L["Ask about %s in Here"], esc(e.n)) or L["Ask in Here"])
    T.Tip(L["Tells its story in the conversation, with questions about it to ask."], "tipDim", true)
    GameTooltip:Show()
  end)
  askIn:SetScript("OnLeave", function() GameTooltip:Hide() end)
  Page.askIn = askIn
  local whereOnMap = UI.TextButton(foot, 140, 20, T.font.body, nil, true)
  whereOnMap.text:ClearAllPoints()
  whereOnMap.text:SetPoint("LEFT", 6, 0)
  if whereOnMap.text.SetWordWrap then whereOnMap.text:SetWordWrap(false) end
  whereOnMap.text:SetText(T.code.inkLink .. L["Where on Map"] .. " \226\128\186|r")
  whereOnMap:SetScript("OnClick", function()
    if Page.key and ns.DungeonMap and ns.DungeonMap.OpenEntryOnMap then
      ns.DungeonMap.OpenEntryOnMap(Page.key, Page.Snapshot())
    end
  end)
  whereOnMap:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine(L["Where on Map"])
    T.Tip(L["Show this entry on the dungeon map in Road."], "tipDim", true)
    GameTooltip:Show()
  end)
  whereOnMap:SetScript("OnLeave", function() GameTooltip:Hide() end)
  whereOnMap:Hide()
  Page.whereOnMap = whereOnMap
  local nxt = T.Button(foot, L["Next"] .. " \226\128\186", "paper")
  nxt:SetHeight(22)
  fitWidth(nxt, 60)
  nxt:SetPoint("BOTTOMRIGHT", 0, 0)
  nxt:SetScript("OnClick", function() Page.Step(1) end)
  local at = ink(foot:CreateFontString(nil, "OVERLAY", T.font.label), NOTE)
  if at.SetWordWrap then at:SetWordWrap(false) end
  at:SetPoint("RIGHT", nxt, "LEFT", -8, 0)
  local prev = T.Button(foot, "\226\128\185 " .. L["Previous"], "paper")
  prev:SetHeight(22)
  fitWidth(prev, 60)
  prev:SetPoint("RIGHT", at, "LEFT", -8, 0)
  prev:SetScript("OnClick", function() Page.Step(-1) end)
  Page.nextButton, Page.prevButton, Page.atLine = nxt, prev, at

  -- The two bodies, each scrolling on its own.
  local function body(parent)
    local sf = CreateFrame("ScrollFrame", nil, parent, "UIPanelScrollFrameTemplate")
    local content = CreateFrame("Frame", nil, sf)
    content:SetSize(300, 100)
    sf:SetScrollChild(content)
    T.PaperScroll(sf)   -- (the one slim ink bar, hidden while nothing scrolls: 11/4)
    return sf, content
  end
  Page.scroll, Page.content = body(lp)       -- the left page's (the story)
  Page.rscroll, Page.rcontent = body(rp)     -- the right page's (what's yours)

  p:SetScript("OnSizeChanged", function(self) if self:IsShown() and Page.key then Page.Layout() end end)
  -- Only one page over the conversation at a time.
  p:HookScript("OnShow", function()
    if UI.journeyPage then UI.journeyPage:Hide() end
    if UI.historyFrame then UI.historyFrame:Hide() end
  end)
  for _, other in ipairs({ UI.journeyPage, UI.historyFrame }) do
    if other then other:HookScript("OnShow", function() p:Hide() end) end
  end
  -- Found's page is hidden while a story's page is over it (its chips, tiles and scroll bar sit on levels above this
  -- page's own), and comes back when this one closes, if Found is still the tab and nothing else took the place.
  p:HookScript("OnShow", function()
    if ns.Book and ns.Book.frame then ns.Book.frame:Hide() end
  end)
  -- The panel's ask row (message box, its field and Send) isn't shown under the page, and is back when the page
  -- closes, whichever way it closes (UI.pageOpen: PlaceChat and Layout keep it hidden meanwhile).
  p:HookScript("OnShow", function()
    UI.pageOpen = true
    UI.ShowAskRow()
    Page.SyncFigure()
  end)
  p:HookScript("OnHide", function()
    if Page.icon then Page.icon:SetFigure(nil) end
    UI.pageOpen = nil
    UI.ShowAskRow()
  end)
  if f and f.HookScript then
    f:HookScript("OnHide", function()
      if Page.icon then Page.icon:SetFigure(nil) end
    end)
  end
  p:HookScript("OnHide", function()
    if ns.Book and ns.Book.RestorePage then ns.Book.RestorePage() end
  end)
  return p
end

-- Where the pages sit: side by side, half the frame each. Returns the width each page's text has.
function Page.Place()
  local UI, p, lp, rp = ns.UI, Page.frame, Page.left, Page.right
  local pw = tonumber((p:GetWidth())) or 0
  if pw <= 0 then pw = (tonumber(UI.frame and UI.frame:GetWidth()) or 820) - 44 end
  local half = math.floor(pw / 2)
  lp:ClearAllPoints()
  lp:SetPoint("TOPLEFT", p, "TOPLEFT", 0, 0)
  lp:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", 0, 0)
  lp:SetWidth(half)
  rp:ClearAllPoints()
  rp:SetPoint("TOPRIGHT", p, "TOPRIGHT", 0, 0)
  rp:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", 0, 0)
  rp:SetWidth(math.max(1, pw - half))
  return half, pw - half
end

-- Your moment with it, as the chronicle recorded it: "Found Oct 22 at Sentinel Hill, level 14. While on "The People's
-- Militia"." Only what it knows is said; nil when it knows nothing (a page that isn't in the chronicle).
function Page.Chronicle(key)
  local rec = ns.Collection and ns.Collection.Found(key)
  if not rec then return nil end
  local when = rec.t and rec.t > 0 and ns.Lang.Date(rec.t) or nil
  local place, lv = rec.place and esc(rec.place), rec.lv
  local line
  if when and place and lv then line = string.format(L["Found %s at %s, level %d."], when, place, lv)
  elseif when and place then line = string.format(L["Found %s at %s."], when, place)
  elseif when and lv then line = string.format(L["Found %s, level %d."], when, lv)
  elseif when then line = string.format(L["Found %s."], when)
  elseif place and lv then line = string.format(L["Found at %s, level %d."], place, lv)
  elseif place then line = string.format(L["Found at %s."], place) end
  if line and rec.quest then line = line .. " " .. string.format(L["While on \"%s\"."], esc(rec.quest)) end
  return line
end

-- The journey's own line for a quest ("You took it at ..., finished it ..."): it says more than the chronicle does.
function Page.Journey(key)
  local e = entries()[key]
  if not (e and e.t == "quest") then return nil end
  local ok, line = pcall(ns.UI.YouLine, key)
  return ok and type(line) == "string" and line ~= "" and line or nil
end

-- The pages on the same road: the related entries this character has found (one not found yet stays a secret).
function Page.Related(key)
  local out, e = {}, entries()[key]
  for _, k in ipairs(e and e.rel or {}) do
    if k ~= key and entries()[k] and ns.Collection and ns.Collection.IsFound(k) then out[#out + 1] = k end
    if #out >= RELATED_MAX then break end
  end
  return out
end

-- The storyline this page belongs to, as { id, name }: a quest's own, else the first of the quests found on the same
-- road. Named only once its first quest is started (Storyline.Name), and not at all while "Show storylines on quests"
-- is off. Only its name, never which step this is or how many there are: Mike's rule of 10/3 (commit 82531523), at the
-- top of Storyline.lua ("It never says which step a quest is, how many there are, or where the storyline starts or
-- ends").
function Page.Storyline(key)
  local S, e = ns.Storyline, entries()[key]
  if not (S and e and S.Shown()) then return nil end
  local ids = {}
  if e.t == "quest" then
    ids[1] = e.m and e.m.id
  else
    for _, k in ipairs(Page.Related(key)) do
      local re = entries()[k]
      if re.t == "quest" and re.m and re.m.id then ids[#ids + 1] = re.m.id end
    end
  end
  for _, qid in ipairs(ids) do
    local sl, sid = S.For(qid)
    local name = sl and S.Name(sl, e.t == "quest" and qid or nil)
    if name then
      return { id = sid, name = name }
    end
  end
  return nil
end

local function textLine(content, width, y, text, font, color)
  local fs = take(content, "text", function(c) return c:CreateFontString(nil, "OVERLAY") end)
  fs:SetFontObject(font)
  ink(fs, color)
  fs:SetWidth(width)
  fs:SetText(text)
  fs:SetPoint("TOPLEFT", 0, y)
  return y - (fs:GetStringHeight() or 14) - GAP
end

-- A thin line across the body, between its parts.
local function rule(content, width, y)
  local r = take(content, "rule", function(c)
    local f = CreateFrame("Frame", nil, c)
    f:SetHeight(1)
    f.line = T.Area(f, "inkRule", "ARTWORK")
    f.line:SetAllPoints()
    return f
  end)
  r:SetWidth(width)
  r:SetPoint("TOPLEFT", 0, y - 2)
  return y - 2 - GAP
end

-- A page on the same road: its card (as Found draws it) with its name under it. Click opens it, Shift-click adds it to
-- the playlist, right-click gives options.
local function roadCard(content)
  local UI = ns.UI
  local r = CreateFrame("Frame", nil, content)
  r:SetSize(CELL, CARD + 32)
  local t = T.Tile(r, "place")
  t:SetSize(CARD, CARD)
  t:SetPoint("TOP", 0, -3)
  t:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  t:SetScript("OnClick", function(self, button)
    if button == "RightButton" then return ns.Book.PageMenu(self, self.key, "page") end
    if IsShiftKeyDown and IsShiftKeyDown() then
      if UI.CanQueue(self.key) then UI.DoQueueAction(self.key) end
      return
    end
    Page.Show(self.key, "page")
  end)
  t:SetScript("OnEnter", function(self)
    local e = entries()[self.key]
    if not e then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(esc(e.n))
    T.Tip(Page.KindLabel(e.t), "tipText")
    T.Tip(L["Click: open its page. Shift-click: add to your playlist. Right-click: options."], "tipDim", true)
    GameTooltip:Show()
  end)
  t:SetScript("OnLeave", function() GameTooltip:Hide() end)
  r.tile = t
  r.name = ink(r:CreateFontString(nil, "OVERLAY", T.font.label), INK)
  r.name:SetWidth(CELL - 4)
  r.name:SetJustifyH("CENTER")
  if r.name.SetMaxLines then r.name:SetMaxLines(2) end
  r.name:SetPoint("TOP", t, "BOTTOM", 0, -3)
  return r
end

-- A paragraph under the illuminated initial (plain where it opens on a code).
local function capped(content, width, y, text)
  local first = text:match("^%s*(.)")
  if first and first ~= "|" and text:find("%S") then
    local d = Page.drop
    if not d then d = T.DropCap(content, T.font.body); Page.drop = d end
    y = y - 8   -- the initial stands a little above its first line
    d:ClearAllPoints()
    d:SetPoint("TOPLEFT", content, "TOPLEFT", 0, y)
    d:SetParagraph(esc(text), width, 3)
    d:Show()
    return y - (d:GetHeight() or 40) - GAP
  end
  if Page.drop then Page.drop:Hide() end
  return textLine(content, width, y, esc(text), T.font.body, INK)
end

-- The story: its first paragraph under an illuminated initial, then its sections, each a heading and its words, or a
-- seal where a passage waits on a storyline you're on. It reads as Listen does (Mike, 11/3): a story heard from
-- section 1 leaves its summary out (UI.ListenSkipsSummary), and the initial moves to section 1's first paragraph.
local function story(content, width, y, key, e)
  -- While its recording plays words other than today's (UI.HeardWords), the page reads those, whole (Page.UpdateListen
  -- lays it out again when that starts or stops).
  Page.heard = ns.UI.HeardWords(key)
  if Page.heard then return capped(content, width, y, Page.heard) end
  local all, done = settings().showSpoilers, ns.Context.Done()
  local opens, any = {}, false
  for i, sec in ipairs(e.sec or {}) do
    opens[i] = all or Page.revealed[i] or ns.UI.engine:Opens(key, sec, done)
    any = any or opens[i]
  end
  local cap = any and ns.UI.ListenSkipsSummary(key)
  if not cap then y = capped(content, width, y, tostring(e.s or "")) end
  for i, sec in ipairs(e.sec or {}) do
    if opens[i] then
      y = textLine(content, width, y, esc(sec.t), T.font.body, ACCENT) + GAP - 4
      if cap then
        y = capped(content, width, y, tostring(sec.b or ""))
        cap = false
      else
        y = textLine(content, width, y, esc(sec.b), T.font.body, INK)
      end
    else
      -- A seal: never the passage's title, only that it waits, and a way to read it anyway.
      local row = take(content, "seal", function(c)
        local r = CreateFrame("Frame", nil, c)
        r.text = ink(r:CreateFontString(nil, "OVERLAY", T.font.label), NOTE)
        r.text:SetPoint("TOPLEFT", 20, 0)
        r.wax = T.Seal(r, "wax", 14)
        r.wax:SetPoint("TOPLEFT", 0, 0)
        r.read = T.Button(r, L["Read it anyway"], "paper")
        r.read:SetHeight(20)
        fitWidth(r.read, 60)
        r.read:SetScript("OnClick", function(self) Page.revealed[self.idx] = true; Page.Layout() end)
        return r
      end)
      row:SetWidth(width)
      row.text:SetWidth(width - 20)
      row.text:SetText(L["A passage here opens further along a storyline you're on."])
      row.read.idx = i
      row.read:ClearAllPoints()
      row.read:SetPoint("TOPLEFT", row.text, "BOTTOMLEFT", 0, -4)
      local h = (row.text:GetStringHeight() or 14) + 4 + 20
      row:SetHeight(h)
      row:SetPoint("TOPLEFT", 0, y)
      y = y - h - GAP
    end
  end
  return y
end

-- A quest's id, for a quest's page.
local function questId(e)
  return e and e.t == "quest" and e.m and tonumber(e.m.id) or nil
end

-- A quest page's quest giver: what you read of the quest, as the game showed it and was kept (Journey.KeptText), under
-- a Listen for what they said when a voice recorded it (UI.PlayQuestDialogue: the offer, then the hand-in once done).
-- No kept text leaves only the Listen; neither leaves nothing. None of it is shipped with the add-on: it is the player's.
local function read(content, width, y, key, e)
  local qid = questId(e)
  if not qid then return y end
  local kept = ns.Journey and ns.Journey.KeptText(qid)
  local heard = Page.dialogue
  if not (kept or heard) then return y end
  if y < 0 then y = rule(content, width, y) end
  y = textLine(content, width, y, kept and L["What you read"] or L["What they said"], T.font.heading, ACCENT)
  if heard then
    local b = take(content, "dialogue", function(c)
      local r = T.Button(c, L["Listen to the quest giver"], "paper")
      r:SetHeight(20)
      fitWidth(r, 60)
      r._idleWidth = r:GetWidth()
      r:SetScript("OnClick", function()
        if not Page.qid then return end
        if ns.UI.IsPlayingQuestDialogue and ns.UI.IsPlayingQuestDialogue(Page.qid) then
          return ns.UI.StopAll(true)
        end
        ns.UI.PlayQuestDialogue(Page.qid)
      end)
      r:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        local playing = Page.qid and ns.UI.IsPlayingQuestDialogue and ns.UI.IsPlayingQuestDialogue(Page.qid)
        GameTooltip:AddLine(playing and L["Stop narration"] or L["Listen to the quest giver"])
        T.Tip(L["What they said when you took the quest, and when you handed it in."], "tipDim", true)
        GameTooltip:Show()
      end)
      r:SetScript("OnLeave", function() GameTooltip:Hide() end)
      return r
    end)
    Page.dialogueBtn = b
    local playing = Page.qid and ns.UI.IsPlayingQuestDialogue and ns.UI.IsPlayingQuestDialogue(Page.qid) or false
    T.SetStopButton(b, playing, L["Listen to the quest giver"], "vellum")
    b:SetPoint("TOPLEFT", 0, y + 2)
    y = y - 20 - GAP + 2
  else
    Page.dialogueBtn = nil
  end
  for _, part in ipairs(kept or {}) do
    y = textLine(content, width, y, part.label, T.font.label, NOTE) + GAP - 4
    y = textLine(content, width, y, esc(part.text), T.font.body, INK)
  end
  return y
end

-- What's yours on the page: your moment, for a quest what you read of it, the pages on the same road with the
-- storyline it belongs to, then the questions.
local function yours(content, width, y, key, e)
  local moment, journey = Page.Chronicle(key), Page.Journey(key)
  if moment or journey then
    y = textLine(content, width, y, L["In your chronicle"], T.font.heading, ACCENT)
    if moment then y = textLine(content, width, y + 2, moment, T.font.body, INK) end
    if journey then y = textLine(content, width, y + (moment and 0 or 2), esc(journey), T.font.body, NOTE) end
  end
  y = read(content, width, y, key, e)
  local related, line = Page.Related(key), Page.Storyline(key)
  if #related > 0 or line then
    y = textLine(content, width, y, L["On the same road"], T.font.label, NOTE) + GAP - 4
    local x, rowH = 0, 26
    local function chip(icon, text, onClick, tip)
      local b = take(content, "storyline", function(c)
        local r = T.Chip(c, "place", "")
        r:SetScript("OnClick", function(self) if self.go then self.go(self) end end)
        r:SetScript("OnEnter", function(self)
          if not self.tip then return end
          GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
          GameTooltip:AddLine(self.tipTitle or "")
          T.Tip(self.tip, "tipDim", true)
          GameTooltip:Show()
        end)
        r:SetScript("OnLeave", function() GameTooltip:Hide() end)
        return r
      end)
      b.go, b.tip, b.tipTitle = onClick, tip, tip and L["Storyline"] or nil
      Page.storylineChip = b   -- (the one chip on a page: its storyline)
      b:SetIcon(icon)
      b:SetText(text)
      b:SetWidth(math.min(b:GetWidth() or 80, width))
      local w = b:GetWidth() or 80
      if x > 0 and x + w > width then x, y = 0, y - rowH end
      b:SetPoint("TOPLEFT", x, y)
      x = x + w + 6
    end
    if line then
      -- "Storyline · The Defias Brotherhood": the name only (see Page.Storyline)
      chip("storyline", L["Storyline"] .. ns.Lang.Dotted(" · ") .. esc(line.name),
        function()
          -- Storylines on it, with a gold "‹ Back to <this>'s page" that opens this page again where it was.
          local R, UI = ns.Road, ns.UI
          local snap, tab = Page.Snapshot(), UI.tab
          if R then R.story = "*sl:" .. tostring(line.id) end
          if UI.pageResume then UI.pageResume[tab] = nil end
          Page.Hide()
          UI.ShowTab("story")
          ns.Book.SetBackTo({ tab = tab, page = snap, label = string.format(L["Back to %s's page"], esc(e.n)) })
        end, L["Click: see its quests you've taken"])
    end
    if line then y = y - rowH - GAP + 4 end
    -- The pages themselves, as cards with their names, as many to a line as fit.
    local B, done, cx = ns.Book, try(ns.Context.Done), 0
    for _, k in ipairs(related) do
      local re = entries()[k]
      if cx > 0 and cx + CELL > width then cx, y = 0, y - CARD - 36 end
      local r = take(content, "road", roadCard)
      r:SetPoint("TOPLEFT", cx, y)
      local t = r.tile
      t.key = k
      t:SetKind(B.TileKind(re.t))
      t:SetState({ new = ns.Collection.IsNew(k), heard = ns.Voice.Heard(k), sealed = B.Sealed(k, done) })
      t:SetFigure(re.t == "npc" and B.Look(k) or nil)
      r.name:SetText(esc(re.n))
      B.NameInk(r.name, k, INK)
      cx = cx + CELL
    end
    if #related > 0 then y = y - CARD - 36 - GAP end
  end
  return y
end

function Page.Layout()
  local key = Page.key
  local e = key and entries()[key]
  if not e then return end
  local lw, rw = Page.Place()
  local lcontent, rcontent = Page.content, Page.rcontent
  local left, right = Page.left, Page.right
  -- Anchor Listen / Unvoiced below whichever reaches lower: Page.icon (y = -60) or Page.sub bottom (-8px).
  local lpTop = left.GetTop and tonumber((left:GetTop()))
  local iconBot = Page.icon and Page.icon.GetBottom and tonumber((Page.icon:GetBottom()))
  local subBot = Page.sub.GetBottom and tonumber((Page.sub:GetBottom()))
  local underIcon = (lpTop and iconBot) and (lpTop - iconBot) or 60
  local titleH = math.max(18, tonumber(Page.title.GetStringHeight and Page.title:GetStringHeight()) or 18)
  local subText = Page.sub.GetText and Page.sub:GetText() or ""
  local subH = (subText ~= "" and tonumber(Page.sub.GetStringHeight and Page.sub:GetStringHeight())) or 0
  local underSub = math.max((lpTop and subBot) and (lpTop - subBot) or 0, 13 + titleH + 3 + subH)
  local headBottom = math.max(underIcon, underSub) + 8
  Page.listen:ClearAllPoints()
  Page.listen:SetPoint("TOPLEFT", left, "TOPLEFT", PAD, -headBottom)
  Page.unvoiced:ClearAllPoints()
  Page.unvoiced:SetPoint("TOPLEFT", left, "TOPLEFT", PAD, -headBottom)
  Page.unvoiced:SetPoint("RIGHT", left, "RIGHT", -PAD - 8, 0)
  local pillH = tonumber((Page.listen:GetHeight())) or 24
  local unvoicedText = Page.unvoiced.GetText and Page.unvoiced:GetText() or ""
  local hasListen = Page.listen:IsShown()
  local unvoicedH = (not hasListen and unvoicedText ~= ""
    and tonumber(Page.unvoiced.GetStringHeight and Page.unvoiced:GetStringHeight())) or 0
  local bodyTop = hasListen and (headBottom + pillH + GAP)
    or (unvoicedText ~= "" and (headBottom + math.max(14, unvoicedH) + GAP))
    or headBottom
  -- Where the bodies sit: under the left page's head (the story's), and above the ask line (the right page's).
  local sf, rsf = Page.scroll, Page.rscroll
  sf:ClearAllPoints()
  sf:SetPoint("TOPLEFT", left, "TOPLEFT", PAD, -bodyTop)
  sf:SetPoint("BOTTOMRIGHT", left, "BOTTOMRIGHT", -PAD - SCROLL_W + 6, 10)
  rsf:ClearAllPoints()
  rsf:SetPoint("TOPLEFT", right, "TOPLEFT", PAD, -14)
  rsf:SetPoint("BOTTOMRIGHT", Page.foot, "TOPRIGHT", -SCROLL_W + PAD, GAP)
  local pagerW = 0
  if Page.pager then
    local prevW = Page.prevButton and Page.prevButton:GetWidth() or 60
    local nextW = Page.nextButton and Page.nextButton:GetWidth() or 60
    local atW = math.ceil((Page.atLine and T.TextWidth(Page.atLine)) or 48)
    pagerW = math.ceil(prevW + atW + nextW + 26)
  end
  local footW = (Page.foot and Page.foot.GetWidth and Page.foot:GetWidth()) or 0
  if footW <= 0 then footW = rw - PAD * 2 end
  local room = math.max(80, footW - pagerW)
  local showWhere = Page.whereOnMap and ns.DungeonMap and ns.DungeonMap.AnchorForKey and ns.DungeonMap.AnchorForKey(key) ~= nil
  if Page.whereOnMap then
    Page.whereOnMap:SetShown(showWhere and true or false)
  end
  local whereW = 0
  if showWhere then
    Page.whereOnMap.text:SetWidth(0)
    local ww = math.ceil(T.TextWidth(Page.whereOnMap.text) or 90)
    whereW = math.min(ww + 12, math.max(76, math.floor(room * 0.46)))
    Page.whereOnMap.text:SetWidth(whereW - 12)
    Page.whereOnMap:SetWidth(whereW)
  end
  local askRoom = showWhere and math.max(60, room - whereW - 6) or room
  Page.askIn.text:SetWidth(0)
  local tw = math.ceil(T.TextWidth(Page.askIn.text) or 160)
  local askW = math.min(tw, askRoom - 12) + 12
  Page.askIn.text:SetWidth(math.min(tw, askRoom - 12))
  Page.askIn:SetWidth(askW)
  if showWhere then
    Page.whereOnMap:ClearAllPoints()
    Page.whereOnMap:SetPoint("LEFT", Page.askIn, "RIGHT", 4, 0)
  end
  local width = math.max(160, lw - PAD * 2 - SCROLL_W)
  local rwidth = math.max(160, rw - PAD * 2 - SCROLL_W)
  lcontent:SetWidth(width)
  rcontent:SetWidth(rwidth)
  release()
  local y = story(lcontent, width, 0, key, e)
  local ry = yours(rcontent, rwidth, 0, key, e)
  lcontent:SetHeight(math.max(20, -y))
  rcontent:SetHeight(math.max(20, -ry))
end

-- Portrait Click-to-Zoom Lightbox (LOR-1951 4A): centered 280x330 parchment modal inside LoreForeverFrame
-- (FrameLevel + 40) rendering a 220x220 PlayerModel or high-res crest, closing on backdrop click, x, or Escape.
local function panelEscapes(on)
  local list = _G.UISpecialFrames
  if type(list) ~= "table" then return end
  for i = #list, 1, -1 do
    if list[i] == "LoreForeverFrame" then table.remove(list, i) end
  end
  if on then table.insert(list, "LoreForeverFrame") end
end

local function modalOpen(backdrop)
  local bigOpen = ns.Journey and ns.Journey.bigWin and ns.Journey.bigWin:IsShown()
  local picOpen = ns.Journey and ns.Journey.PictureShown and ns.Journey.PictureShown()
  local dmOpen = ns.DungeonMap and ns.DungeonMap.bigWin and ns.DungeonMap.bigWin:IsShown()
  return (backdrop and backdrop:IsShown()) or bigOpen or picOpen or dmOpen
end

local function ensurePortraitLightbox()
  if Page.lightbox then return Page.lightbox end
  local host = (Page.frame and Page.frame.GetParent and Page.frame:GetParent()) or (ns.UI and ns.UI.frame) or UIParent
  local baseLvl = tonumber(host and host.GetFrameLevel and host:GetFrameLevel()) or 1

  local backdrop = CreateFrame("Button", "LoreForeverPortraitLightbox", host)
  backdrop:SetAllPoints(host)
  backdrop:SetFrameLevel(baseLvl + 39)
  backdrop:EnableMouse(true)
  local scrim = backdrop:CreateTexture(nil, "BACKGROUND")
  scrim:SetAllPoints()
  scrim:SetColorTexture(0, 0, 0, 0.55)
  backdrop.scrim = scrim
  backdrop:Hide()

  local modal = CreateFrame("Frame", nil, backdrop)
  modal:SetSize(280, 330)
  modal:SetPoint("CENTER", backdrop, "CENTER", 0, 0)
  modal:SetFrameLevel(baseLvl + 40)
  modal:EnableMouse(true)
  T.Parchment(modal, nil, { radius = 12 })

  local closeBtn = T.InkClose(modal, 20)
  closeBtn:SetPoint("TOPRIGHT", -8, -8)
  closeBtn:SetFrameLevel(baseLvl + 42)
  closeBtn:SetScript("OnClick", function() Page.ClosePortraitLightbox() end)
  closeBtn:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(L["Close"])
    GameTooltip:Show()
  end)
  closeBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

  local portrait = T.Tile(modal, "place")
  portrait:SetSize(220, 220)
  portrait:SetPoint("TOP", modal, "TOP", 0, -28)
  portrait:SetFrameLevel(baseLvl + 41)
  portrait:EnableMouse(false)
  portrait.rarityEdge = T.Outline(portrait, "tileBrass", "OVERLAY", 2, 1)
  portrait.rarityEdge:SetShown(false)

  local nameFs = ink(modal:CreateFontString(nil, "OVERLAY", T.font.place), ACCENT)
  nameFs:SetPoint("TOP", portrait, "BOTTOM", 0, -10)
  nameFs:SetWidth(248)
  nameFs:SetJustifyH("CENTER")
  if nameFs.SetJustifyV then nameFs:SetJustifyV("TOP") end
  if nameFs.SetWordWrap then nameFs:SetWordWrap(true) end
  if nameFs.SetMaxLines then nameFs:SetMaxLines(2) end

  local subFs = ink(modal:CreateFontString(nil, "OVERLAY", T.font.label), NOTE)
  subFs:SetPoint("TOP", nameFs, "BOTTOM", 0, -4)
  subFs:SetWidth(248)
  subFs:SetJustifyH("CENTER")
  if subFs.SetJustifyV then subFs:SetJustifyV("TOP") end
  if subFs.SetWordWrap then subFs:SetWordWrap(true) end
  if subFs.SetMaxLines then subFs:SetMaxLines(2) end

  backdrop:SetScript("OnClick", function() Page.ClosePortraitLightbox() end)
  backdrop:SetScript("OnShow", function() panelEscapes(false) end)
  backdrop:SetScript("OnHide", function()
    if portrait and portrait.SetFigure then portrait:SetFigure(nil) end
    GameTooltip:Hide()
    local uiShown = ns.UI and ns.UI.frame and ns.UI.frame:IsShown()
    if C_Timer and C_Timer.After and uiShown then
      C_Timer.After(0, function()
        if not modalOpen(backdrop) then panelEscapes(true) end
      end)
    elseif not modalOpen(backdrop) then
      panelEscapes(true)
    end
  end)
  if type(_G.UISpecialFrames) == "table" then table.insert(_G.UISpecialFrames, "LoreForeverPortraitLightbox") end

  backdrop.modal = modal
  backdrop.closeBtn = closeBtn
  backdrop.portrait = portrait
  backdrop.name = nameFs
  backdrop.sub = subFs
  Page.lightbox = backdrop
  return backdrop
end

function Page.ClosePortraitLightbox()
  local lb = Page.lightbox
  if not lb then return end
  if lb.portrait and lb.portrait.SetFigure then lb.portrait:SetFigure(nil) end
  lb:Hide()
  if not (ns.UI and ns.UI.frame and ns.UI.frame:IsShown()) and not modalOpen(lb) then
    panelEscapes(true)
  end
end

function Page.OpenPortraitLightbox()
  local key = Page.key
  local e = key and entries()[key]
  if not (e and Page.IsShown()) then return end
  local lb = ensurePortraitLightbox()
  local B = ns.Book
  local iconKind = (B and B.EntryIcon and B.EntryIcon(key, true))
    or (e.t == "npc" and "person") or (e.t == "quest" and "quest")
    or (e.t == "topic" and "storyline") or (e.t == "item" and "item") or "place"
  lb.portrait:SetKind(iconKind)
  lb.portrait:SetState("found")
  if B and B.ApplyRarityBorder then
    B.ApplyRarityBorder(lb.portrait, e.t == "item" and key or nil)
  elseif lb.portrait.rarityEdge then
    lb.portrait.rarityEdge:SetShown(false)
  end
  local look = (e.t == "npc" and B and B.Look) and B.Look(key) or nil
  lb.portrait:SetFigure(look)
  lb.name:SetText(esc(e.n))
  if B and B.NameInk then
    ink(lb.name, ACCENT)
    B.NameInk(lb.name, key, ACCENT)
  else
    ink(lb.name, Page.RarityInk(key) or ACCENT)
  end
  lb.sub:SetText(Page.sub and Page.sub.GetText and (Page.sub:GetText() or "") or "")
  lb:Show()
end

-- Single source of truth for Page.icon's 3D portrait bust: held only while both Page and UI.frame are shown.
function Page.SyncFigure()
  local ui = ns.UI and ns.UI.frame
  local shown = Page.IsShown() and (not ui or ui:IsShown())
  if not shown and Page.ClosePortraitLightbox then Page.ClosePortraitLightbox() end
  if not Page.icon then return end
  local e = Page.key and entries()[Page.key]
  local look = (shown and e and e.t == "npc" and ns.Book and ns.Book.Look)
    and ns.Book.Look(Page.key) or nil
  Page.icon:SetFigure(look)
  if not look and Page.lightbox and Page.lightbox:IsShown() and Page.lightbox.portrait then
    Page.lightbox.portrait:SetFigure(nil)
  end
end

function Page.Refresh()
  local key = Page.key
  local e = key and entries()[key]
  if Page.ClosePortraitLightbox then Page.ClosePortraitLightbox() end
  if Page.icon then Page.icon:SetFigure(nil) end
  if not e then return end
  local B = ns.Book
  if Page.icon then
    local iconKind = (B and B.EntryIcon and B.EntryIcon(key, true))
      or (e.t == "npc" and "person") or (e.t == "quest" and "quest")
      or (e.t == "topic" and "storyline") or (e.t == "item" and "item") or "place"
    Page.icon:SetKind(iconKind)
    Page.icon:SetState("found")
    if B and B.ApplyRarityBorder then
      B.ApplyRarityBorder(Page.icon, e.t == "item" and key or nil)
    elseif Page.icon.rarityEdge then
      Page.icon.rarityEdge:SetShown(false)
    end
    Page.SyncFigure()
  end
  Page.title:SetText(esc(e.n))
  -- (an item in its rarity colour, darkened for the paper: Book.NameInk, with Page's own set where Book has none)
  if B and B.NameInk then
    ink(Page.title, ACCENT)
    B.NameInk(Page.title, key, ACCENT)
  else
    ink(Page.title, Page.RarityInk(key) or ACCENT)
  end
  local zone = e.z and ns.DB.zones and ns.DB.zones[e.z]
  local kind = Page.KindLabel(e.t)
  local dot = ns.Lang.Dotted(" · ")
  local parts = {}
  if kind ~= "" then parts[#parts + 1] = kind end
  if zone and zone.n then parts[#parts + 1] = esc(zone.n) end
  parts[#parts + 1] = rarityWord(key)
  Page.sub:SetText(table.concat(parts, dot))
  Page.qid = questId(e)
  Page.dialogue = Page.qid ~= nil and ns.UI.HasQuestDialogue(Page.qid)   -- a voice recorded its quest giver
  Page.RefreshOffer(true)
  Page.askIn.text:SetText(T.code.inkLink .. string.format(L["Ask about %s in Here"], esc(e.n)) .. " \226\128\186|r")
  Page.UpdatePager()
  -- Update Back button text/width BEFORE Page.Layout() so wrapped title/sub measure against the final right-edge width.
  Page.UpdateBack()
  Page.Layout()
  if Page.scroll.SetVerticalScroll then Page.scroll:SetVerticalScroll(0) end
  if Page.rscroll.SetVerticalScroll then Page.rscroll:SetVerticalScroll(0) end
end

-- Opens `key`'s page (and the panel). Pages opened from a page stack up for Back. A page is Found's (or Storylines',
-- which shows a storyline's quests on Found's page): opened from anywhere else, Found lights first, so a page never
-- covers the conversation under the Here ribbon (Here A, 10/25).
function Page.Show(key, via)
  if not (Page.frame and key and entries()[key]) then return end
  if Page.ClosePortraitLightbox then Page.ClosePortraitLightbox() end
  local UI = ns.UI
  if UI.ShowQueue then UI.ShowQueue(false, true) end
  if UI.frame and not UI.frame:IsShown() then UI.frame:Show() end
  if UI.tab ~= "found" and UI.tab ~= "story" and UI.ShowTab then UI.ShowTab("found") end
  if not (via == "page" and Page.frame:IsShown()) then Page.backTo = nil end   -- (UI.OpenChronicle sets it after)
  Page.stack = (via == "page" and Page.frame:IsShown()) and Page.stack or {}
  if Page.stack[#Page.stack] ~= key then Page.stack[#Page.stack + 1] = key end
  Page.key, Page.revealed = nil, {}
  Page.frame:Show()
  Page.key = key
  Page.Refresh()
  ns.Log.Use("page")
  if ns.Collection.Read(key) then ns.Book.Changed() end   -- it isn't new any more
end

-- Previous / Next walk the found pages Found lists (as filtered), for a page opened from that list: not a storyline's
-- quests (a storyline never says where a quest stands in it), nor a page reached from another page or bookmark.
function Page.UpdatePager()
  local B, list, at = ns.Book, nil, nil
  local ck = B and B.chapter
  if ns.UI.tab == "found" and B and not (B.extra[ck] or ck == B.NONE) and #(Page.stack or {}) <= 1 and not Page.backTo then
    list = B.ListedKeys()
    for i, k in ipairs(list) do if k == Page.key then at = i; break end end
  end
  Page.pager = at and #list > 1 and { list = list, at = at } or nil
  local on = Page.pager ~= nil
  Page.prevButton:SetShown(on)
  Page.nextButton:SetShown(on)
  Page.atLine:SetShown(on)
  if on then
    Page.atLine:SetText(string.format(L["%d of %d"], at, #list))
    Page.prevButton:SetEnabled(at > 1)
    Page.nextButton:SetEnabled(at < #list)
  end
end

function Page.Step(d)
  local pg = Page.pager
  local k = pg and pg.list[pg.at + d]
  if k then Page.Show(k, "found") end
end

-- Back says where it goes: one page back ("Back"), or, with none behind, the bookmark the page was opened from
-- ("‹ Back to the conversation", "‹ Back to the Road").
local BACK_TO = { here = "Back to the conversation", road = "Back to the Road", story = "Back to Storylines" }
function Page.UpdateBack()
  local b = Page.backButton
  if not b then return end
  local first = #(Page.stack or {}) <= 1
  local to = first and Page.backTo and BACK_TO[Page.backTo] and L[BACK_TO[Page.backTo]]
  if first and Page.backTo == "storyline" and ns.Book then   -- (a quest opened from its storyline's list)
    to = string.format(L["Back to %s"], esc(ns.Book.ChapterName(ns.Book.chapter)))
  end
  b:SetText(to and ("\226\128\185 " .. to) or L["Back"])
  fitWidth(b, 70)
end

-- The Listen pill follows what plays and what's queued (UI.UpdateListen): its play half a gilt stop while this
-- page's story plays, the + a tick once it's in the playlist, and no + where it can't be queued.
-- The story's Listen for the voices this player has now: the play button, the quiet download button when a free download
-- has its voice (VoiceOffer.lua), or the line saying it's not in their voices yet.
function Page.RefreshOffer(fromRefresh)
  local key = Page.key
  if not (key and Page.listen) then return end
  local wasListen = Page.listen:IsShown()
  local wasUnv = Page.unvoiced.GetText and Page.unvoiced:GetText() or ""
  local target = ns.UI.EntryTarget(key)
  local voiced = target and ns.Voice.HasAudio(target.key) and true or false
  local offer = not voiced and ns.VoiceOffer.ForStory(key) or nil
  T.SetPillOffer(Page.listen, offer)
  Page.listen:SetShown(voiced or offer ~= nil)
  Page.UpdateListen()
  Page.length:SetShown(voiced)
  if voiced then Page.length:SetText(Page.NarrationLine(key) or "") end
  if offer then ns.VoiceOffer.Showing(offer) end
  -- A recording planned that this player can't play (not recorded yet, or its voices aren't installed).
  local planned = not voiced and not offer and ns.Voice.Current() ~= "none" and (ns.DB.clipHash or {})[key]
  Page.unvoiced:SetText(planned and L["Not in your voices yet: read it here."] or "")
  if not fromRefresh and Page.IsShown() then
    local nowUnv = Page.unvoiced.GetText and Page.unvoiced:GetText() or ""
    if Page.listen:IsShown() ~= wasListen or nowUnv ~= wasUnv then Page.Layout() end
  end
end

function Page.UpdateListen()
  local p, key = Page.listen, Page.key
  if key and Page.IsShown() and ns.UI.HeardWords(key) ~= Page.heard then Page.Layout() end   -- (story: heard words)
  local qPlaying = false
  if Page.dialogueBtn and Page.dialogueBtn:IsShown() and Page.qid then
    qPlaying = ns.UI.IsPlayingQuestDialogue and ns.UI.IsPlayingQuestDialogue(Page.qid) or false
    T.SetStopButton(Page.dialogueBtn, qPlaying, L["Listen to the quest giver"], "vellum")
  end
  if not (p and key and p:IsShown()) then return end
  if p.offer then return T.SetPill(p, false, false, false, false) end
  local can = ns.UI.CanQueue(key) and true or false
  local action = can and ns.UI.QueueAction(key)
  local storyPlaying = not qPlaying and (ns.UI.IsPlayingTarget(ns.UI.EntryTarget(key)) or action == "stop")
  T.SetPill(p, storyPlaying, can, action == "remove" or action == "stop", true)
end

-- The bookmark Back returns to once no page is behind it (UI.OpenChronicle, after the page opened).
function Page.SetBackTo(to)
  Page.backTo = to
  Page.UpdateBack()
  Page.UpdatePager()
  if Page.IsShown() then Page.Layout() end
end

function Page.Back()
  local stack = Page.stack or {}
  table.remove(stack)
  local prev = stack[#stack]
  if prev then
    Page.key, Page.revealed = prev, {}
    return Page.Refresh()
  end
  -- Nothing behind it: back to the list (a storyline's too), or to the bookmark it was opened from (the Road).
  local to = Page.backTo
  Page.backTo = nil
  Page.Hide()
  if to and to ~= "storyline" and ns.UI.ShowTab then ns.UI.ShowTab(to) end
end

-- Which page is open and the pages behind it (for Back), to open it again later (UI.ShowTab); nil if none is.
function Page.Snapshot()
  if not (Page.key and Page.IsShown()) then return nil end
  local stack = {}
  for i, k in ipairs(Page.stack or {}) do stack[i] = k end
  return { key = Page.key, stack = stack, backTo = Page.backTo }
end

function Page.Restore(snap)
  if not (snap and snap.key and entries()[snap.key]) then return end
  Page.Show(snap.key, "found")
  Page.stack = snap.stack
  Page.SetBackTo(snap.backTo)
end

function Page.Hide()
  if Page.ClosePortraitLightbox then Page.ClosePortraitLightbox() end
  if Page.icon then Page.icon:SetFigure(nil) end
  if Page.frame then Page.frame:Hide() end
end

function Page.IsShown() return Page.frame and Page.frame:IsShown() or false end
