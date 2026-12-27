-- Ways in that don't need /lore: tooltip lines on NPCs and items, a Lore button on quest frames, clickable chat
-- links, the addon compartment, and a one-time prompt to bind a key.
-- Everything here touches Blizzard frames that may differ on the Forever client, so each hook checks first.

local _, ns = ...
local Hooks = {}
ns.Hooks = Hooks
local L = ns.L

local GOLD, GREY = "|cffffd100", "|cff9d9d9d"
local function loreTag() return "|cffd4a017" .. L["Lore:"] .. "|r " end
local LINK = "addon:LoreForever:"

local function S() return (LoreForeverDB and LoreForeverDB.settings) or {} end
local function say(msg) DEFAULT_CHAT_FRAME:AddMessage(GOLD .. "Lore Forever:|r " .. msg) end
local function esc(s) return (tostring(s or ""):gsub("|", "||")) end

-- Quest state the item notes need, refreshed on QUEST_LOG_UPDATE rather than per tooltip.
Hooks.activeQuests = {}
function Hooks.RefreshQuests()
  local active = {}
  for _, q in ipairs(ns.Context.Quests()) do if q.id then active[q.id] = q end end
  Hooks.activeQuests = active
end

local function questDone(id)
  local QL = _G.C_QuestLog
  if QL and QL.IsQuestFlaggedCompleted then
    local ok, done = pcall(QL.IsQuestFlaggedCompleted, id)
    return ok and done
  end
  return false
end

local function questEntry(id)
  local k = ns.DB.index.quest[id]
  return k and ns.DB.entries[k], k
end

-- Tooltip lines for an item: why you might want to keep it, then its story. At most two lines, often none.
-- What the game itself says about quest items in your bags (itemID -> {questID, isActive, isQuestItem}). This covers
-- delivery items and quest starters the wiki data misses, refreshed on BAG_UPDATE_DELAYED.
Hooks.bagInfo = {}
function Hooks.RefreshBags()
  local CC, info = _G.C_Container, {}
  if CC and CC.GetContainerNumSlots and CC.GetContainerItemInfo and CC.GetContainerItemQuestInfo then
    for bag = 0, (NUM_BAG_SLOTS or 4) do
      local okN, n = pcall(CC.GetContainerNumSlots, bag)
      for slot = 1, (okN and n or 0) do
        local ok, ii = pcall(CC.GetContainerItemInfo, bag, slot)
        if ok and ii and ii.itemID then
          local okQ, qi = pcall(CC.GetContainerItemQuestInfo, bag, slot)
          if okQ and qi and (qi.isQuestItem or qi.questID) then
            info[ii.itemID] = { questID = qi.questID, isActive = qi.isActive, isQuestItem = qi.isQuestItem }
          end
        end
      end
    end
  end
  Hooks.bagInfo = info
end

-- A quest's name for a tooltip line: its story's, else the quest log's, else the game's. The item index can name a
-- quest whose story isn't loaded (or has no name), so never read the entry unguarded (LOR-1437).
local function questTitle(id)
  local e = questEntry(id)
  if e and type(e.n) == "string" and e.n ~= "" then return e.n, e end
  local q = Hooks.activeQuests[id]
  if q and q.title then return q.title end
  local QL = _G.C_QuestLog
  if QL and QL.GetTitleForQuestID then
    local ok, t = pcall(QL.GetTitleForQuestID, id)
    if ok and t and t ~= "" then return t end
  end
  return nil
end

-- The active quest whose objectives mention this item, for quest items the data doesn't link.
local function questNeeding(name)
  local lname = ns.Engine.lower(name)
  for id, q in pairs(Hooks.activeQuests) do
    for _, o in ipairs(q.objectives or {}) do
      if ns.Engine.lower(o):find(lname, 1, true) then return id, q.title end
    end
  end
  return nil
end

-- Lines from the game's own quest flags for an item in your bags.
local function bagLines(name, itemID, out)
  local bi = itemID and Hooks.bagInfo[itemID]
  if not bi then return end
  if bi.questID and not bi.isActive then
    -- The game already says the item begins a quest; name it, but don't tell its story before you've read it.
    local title = questTitle(bi.questID)
    out[#out + 1] = { text = title and string.format(L["Starts a quest: %s"], title) or L["Starts a quest"],
      r = 0.85, g = 0.85, b = 0.85 }
  elseif bi.questID or bi.isQuestItem then
    local id, title = bi.questID, nil
    if id then title = questTitle(id) else id, title = questNeeding(name) end
    if title then
      out[#out + 1] = { text = string.format(L["Needed for your quest: %s"], title), r = 0.5, g = 0.9, b = 0.5 }
    end
  end
end

-- The lore entry of an item itself (its story: a letter, a relic, a quest item), by the name the game shows, or nil.
-- Only an item's entry: an item never takes a name a place, person or quest has (compile_lua's name index).
function Hooks.ItemKey(name)
  local idx = type(name) == "string" and ns.DB and ns.DB.index and ns.DB.index.name
  local key = idx and idx[ns.Engine.lower(name)]
  local e = key and ns.DB.entries[key]
  return e and e.t == "item" and key or nil
end

function Hooks.ItemLines(name, itemID)
  local out = {}
  if not name then return out end
  bagLines(name, itemID, out)
  local rec = ns.DB.index.item and ns.DB.index.item[ns.Engine.lower(name)]
  if rec and #out == 0 then
    for _, id in ipairs(rec.p or {}) do
      local title = Hooks.activeQuests[id] and questTitle(id)
      if title then
        out[#out + 1] = { text = string.format(L["Carry this for your quest: %s"], title), r = 0.5, g = 0.9, b = 0.5 }
        break
      end
    end
  end
  if rec and #out == 0 then
    for _, id in ipairs(rec.r or {}) do
      local title = Hooks.activeQuests[id] and questTitle(id)
      if title then
        out[#out + 1] = { text = string.format(L["Needed for your quest: %s"], title), r = 0.5, g = 0.9, b = 0.5 }
        break
      end
    end
    -- No spoilers: quests you don't have yet are never named. Only the game's own "starts a quest" flag (bagLines,
    -- title only) and rewards from quests you've already turned in are mentioned.
    if #out == 0 and rec.w then
      for _, id in ipairs(rec.w) do
        local title = questDone(id) and questTitle(id)
        if title then
          out[#out + 1] = { text = loreTag() .. string.format(L["earned from %s."], title), r = 0.8, g = 0.8, b = 0.8 }
          break
        end
      end
    end
  end
  -- Its own story's first line, as on a person's tooltip (Hooks.UnitLine), after why you'd keep it.
  local key = Hooks.ItemKey(name)
  local e = key and ns.DB.entries[key]
  local story = e and (e.h or e.s)
  if type(story) == "string" and #out < 2 then
    out[#out + 1] = { text = loreTag() .. story, r = 0.85, g = 0.85, b = 0.85 }
  end
  while #out > 2 do table.remove(out) end
  return out
end

-- Lore line for an NPC or mob name, plus the entry key it came from.
function Hooks.UnitLine(name)
  if not (name and ns.engine) then return nil end
  local key, how = ns.engine:KeyForName(name)
  local e = key and ns.DB.entries[key]
  if not e then return nil end
  local text = e.h or e.s
  if type(text) ~= "string" then return nil end
  if how == "mob" and type(e.n) == "string" then text = e.n .. ": " .. text end
  return loreTag() .. text, key
end

-- The narration key's half says what a press would do for this story now: stop it, queue it next, or play it
-- (LoreForever_Narrate).
local function bindHint(tooltip, key)
  local k = GetBindingKey and GetBindingKey("LOREFOREVER_TOGGLE")
  local n = GetBindingKey and GetBindingKey("LOREFOREVER_NARRATE")
  local UI = ns.UI
  local line
  if n and UI and UI.speaking and UI.playingId == key then
    line = k and string.format(L["Press %s for more, %s to stop"], k, n) or string.format(L["Press %s to stop"], n)
  elseif n and UI and (UI.IsBusy() or UI.pl.state == "waiting") then
    line = k and string.format(L["Press %s for more, %s to hear it next"], k, n)
      or string.format(L["Press %s to hear it next"], n)
  else
    line = (k and n and string.format(L["Press %s for more, %s to listen"], k, n))
      or (k and string.format(L["Press %s for more"], k)) or (n and string.format(L["Press %s to listen"], n))
  end
  if line then tooltip:AddLine(line, 0.5, 0.5, 0.5) end
end

-- Where its page stands in your chronicle (Collection.lua), under its lore line: a new page, one you've heard, or one
-- you have. A page needs no key: with none bound, the line says where to find it.
local function chronicleLine(tooltip, key)
  local C = ns.Collection
  if not (C and key and C.IsFound(key)) then return end
  local text, r, g, b = L["In your chronicle"], 0.62, 0.62, 0.62
  if C.IsNew(key) then text, r, g, b = L["New page in your chronicle"], 0.5, 0.87, 0.5
  elseif ns.Voice.Heard(key) then text = text .. ns.Lang.Dotted(" · ") .. L["heard"] end
  local bound = GetBindingKey and (GetBindingKey("LOREFOREVER_TOGGLE") or GetBindingKey("LOREFOREVER_NARRATE"))
  if not bound then text = string.format(L["%s: open it from Found"], text) end
  tooltip:AddLine(text, r, g, b, true)
end
Hooks.ChronicleLine = chronicleLine

local function onUnitTooltip(tooltip)
  if tooltip ~= GameTooltip then return end
  local ok, _, unit = pcall(tooltip.GetUnit, tooltip)
  if not ok or not unit then return end
  local added
  if S().unitTooltips then
    local name = ns.Context.NPCName(unit)
    local line, key = Hooks.UnitLine(name)
    if line then
      tooltip:AddLine(line, 0.85, 0.85, 0.85, true)
      bindHint(tooltip, key)
      chronicleLine(tooltip, key)
      added = true
    end
  end
  -- Whether they'd answer you out loud, and the key (TalkMark.lua, LOR-910): its own tick, lore or not.
  local talk = ns.TalkMark and ns.TalkMark.TooltipLine(unit)
  if talk then
    tooltip:AddLine(talk, 0.561, 0.890, 0.847, true)
    added = true
  end
  if added then tooltip:Show() end
end

local function onItemTooltip(tooltip)
  -- Only the main and chat-link tooltips, not the side-by-side comparison ones.
  if tooltip ~= GameTooltip and tooltip ~= _G.ItemRefTooltip then return end
  local name, id
  if _G.TooltipUtil and TooltipUtil.GetDisplayedItem then
    local ok, n, _, i = pcall(TooltipUtil.GetDisplayedItem, tooltip)
    if ok then name, id = n, i end
  elseif tooltip.GetItem then
    local ok, n, link = pcall(tooltip.GetItem, tooltip)
    if ok then
      name = n
      id = link and tonumber((link:match("item:(%d+)")))
    end
  end
  if not ns.Context.Usable(name) then return end
  -- An item with a story is found by hovering it, whatever the tooltip shows (Collection.lua).
  if ns.Collection then pcall(ns.Collection.OnItemTooltip, name, id) end
  if not S().itemTooltips then return end
  local lines = Hooks.ItemLines(name, id)
  for _, l in ipairs(lines) do tooltip:AddLine(l.text, l.r, l.g, l.b, true) end
  -- An item with a story of its own: the keys that open it and read it aloud, as for a person (only when asked).
  local key = Hooks.ItemKey(name)
  if key then
    bindHint(tooltip, key)
    chronicleLine(tooltip, key)
  end
  if #lines > 0 then tooltip:Show() end
end

function Hooks.Tooltips()
  local TDP, E = _G.TooltipDataProcessor, _G.Enum and Enum.TooltipDataType
  if TDP and TDP.AddTooltipPostCall and E then
    TDP.AddTooltipPostCall(E.Unit, onUnitTooltip)
    TDP.AddTooltipPostCall(E.Item, onItemTooltip)
  elseif GameTooltip and GameTooltip.HookScript then   -- older clients
    pcall(GameTooltip.HookScript, GameTooltip, "OnTooltipSetUnit", onUnitTooltip)
    pcall(GameTooltip.HookScript, GameTooltip, "OnTooltipSetItem", onItemTooltip)
  end
end

-- Quest frames ---------------------------------------------------------------------------------------------------

-- Nothing of ours covers the quest's text (LOR-284). In WoW Forever's client the quest giver's window (QuestFrame) has
-- a dark band between its title bar (its edge reaches about 25 down) and the parchment the text is on (from 62 down):
-- one row there with the Lore button at its right end and the play and Contribute buttons to its left. The map's quest
-- log (QuestMapFrame.DetailsFrame) has a bar above the quest's text with the game's Back button at its left end
-- (BackFrame): the Lore button at its right end level with Back, play and Contribute beside it. The map's title bar
-- above that bar draws over anything of ours. The storyline is part of the quest's text (Hooks.QuestInfoStory).
-- The quest window's row: its right end and middle, from the top right corner. The dark band runs from 25 to 62 down,
-- so its middle keeps the row clear of the top bar and the parchment (Mike's note, 11/5).
local QUEST_END, QUEST_MID = -28, -44
local LOG_END, LOG_MID = -11, 4       -- the log's bar: our row ends as far in as Back starts (LEFT 11, 4)

-- Other add-ons' buttons in that row (AstroCat's reports: Spoken's Contribute, 10/2; Chronicle's Listen, 10/12). Add-ons
-- that voice quests put their own controls on the same windows, often in the same band, some a moment after the page
-- opens. Nothing of theirs is read but where their buttons are: anything to click that's shown on the window (or
-- anchored to it) and isn't ours, and that crosses our row's height. Our row then ends at the rightmost stretch of the
-- band that's clear of all of them (the usual place while nothing's there); on the quest window, if no stretch is long
-- enough, it goes above the window's top right corner; on the map's quest details, if the whole row doesn't fit in any
-- clear stretch, Lore alone goes to the rightmost clear stretch (hiding play/Contribute while that lasts), or stays at
-- the bar's right end if not even Lore alone fits. Either way it stays off the quest's text (LOR-284). On both windows
-- a place the player picked wins over all of this: Shift-drag the Lore button (a Shift-click is still the playlist),
-- saved for the account in settings.questButtonPos and settings.logButtonPos; Options › Reset quest button forgets both.
local QUEST_LEFT = 72      -- the quest window's band starts past the portrait's ring (5 to 69 in)
local QUEST_ABOVE = 16     -- with no room in the band: the row's middle, up from the window's top edge
local ROW_GAP = 4          -- between our buttons, and between ours and another add-on's
local ROW_H = 20           -- our buttons' height
-- Looks again this long after a page or a quest shows (seconds), as another add-on may add its buttons a moment later,
-- then every RECHECK_EVERY while the window shows. Those later looks only move the row off a place that's taken now,
-- never back and forth.
local RECHECKS, RECHECK_EVERY = { 0.05, 0.5 }, 1

local mine = setmetatable({}, { __mode = "k" })   -- the frames of ours on those windows, besides the named ones
function Hooks.Mine(f)
  if f then mine[f] = true end
  return f
end

local function foreign(f)
  if mine[f] then return false end
  local n = f.GetName and f:GetName()
  return not (type(n) == "string" and n:find("^LoreForever"))
end

-- f's rectangle (left, bottom, right, top) in units of a frame whose effective scale is `scale`; nil before it's laid out.
local function rectIn(f, scale)
  if not (f.GetRect and f.GetEffectiveScale) then return nil end
  local l, b, w, h = f:GetRect()
  local s = f:GetEffectiveScale()
  if type(l) ~= "number" or type(b) ~= "number" or type(w) ~= "number" or type(h) ~= "number" or type(s) ~= "number"
    or s <= 0 or w <= 0 or h <= 0 then return nil end
  s = s / scale
  return l * s, b * s, (l + w) * s, (b + h) * s
end

local function clickable(f)
  local kind = f.GetObjectType and f:GetObjectType()
  if kind == "GameTooltip" or kind == "ScrollFrame" then return false end
  return kind == "Button" or kind == "CheckButton" or (f.IsMouseEnabled and f:IsMouseEnabled()) or false
end

local function children(f) return { f:GetChildren() } end

-- What's shown and clickable under `f`, `depth` levels down, and isn't ours, into `out`. Never into a scroll frame:
-- that's the quest's text, scrolled. Anything the game won't let add-ons look at is passed by.
local gather
local function gatherOne(c, depth, out)
  if (c.IsForbidden and c:IsForbidden()) or not foreign(c) or not (c.IsVisible and c:IsVisible()) then return end
  local kind = c.GetObjectType and c:GetObjectType()
  if kind == "ScrollFrame" or kind == "GameTooltip" then return end
  if clickable(c) then out[#out + 1] = c end
  if depth > 1 then gather(c, depth - 1, out) end
end
gather = function(f, depth, out)
  local ok, kids = pcall(children, f)
  if not ok then return end
  for _, c in ipairs(kids) do pcall(gatherOne, c, depth, out) end
end

-- Whether f hangs off `target` (one of its anchors is target or a frame inside it).
local function anchoredTo(f, target)
  for i = 1, (f.GetNumPoints and f:GetNumPoints()) or 0 do
    local _, rel = f:GetPoint(i)
    for _ = 1, 8 do
      if type(rel) ~= "table" then break end
      if rel == target then return true end
      rel = rel.GetParent and rel:GetParent()
    end
  end
  return false
end

local function topLevelOne(c, root, out)
  if c == root or (c.IsForbidden and c:IsForbidden()) or not foreign(c) or not (c.IsVisible and c:IsVisible()) then
    return
  end
  if c:GetObjectType() == "GameTooltip" or not anchoredTo(c, root) then return end
  if clickable(c) then out[#out + 1] = c end
  gather(c, 2, out)
end

-- Other add-ons' things to click on `root`: on it, or shown at the top level and anchored to it.
function Hooks.Obstacles(root)
  local out = {}
  gather(root, 3, out)
  local up = _G.UIParent
  local ok, kids = false, nil
  if up and up.GetChildren then ok, kids = pcall(children, up) end
  for _, c in ipairs(ok and kids or {}) do pcall(topLevelOne, c, root, out) end
  return out
end

-- Where a row `width` long may end, `ref` giving its left and right edges: the rightmost x (from ref's right edge) at
-- or left of `endX` whose stretch is at least `lo` in from ref's left edge and clear of every obstacle on `root` that
-- crosses the row's height around `mid` (in ref's units, from the bottom of the screen); `keep` first, if given and
-- still clear. Returns that x, or nil when no stretch is long enough, or endX itself when ref isn't laid out (nothing
-- to measure).
local function clearEnd(root, ref, endX, mid, lo, width, keep)
  local scale = ref.GetEffectiveScale and ref:GetEffectiveScale()
  local l, _, r = rectIn(ref, type(scale) == "number" and scale or 1)
  if not l then return endX end
  local top, bottom = mid + ROW_H / 2, mid - ROW_H / 2
  local spans = {}
  for _, o in ipairs(Hooks.Obstacles(root)) do
    local ol, ob, oright, ot = rectIn(o, scale)
    -- A button or a strip of them, not a panel; crossing the row by more than an edge.
    if ol and oright - ol <= 260 and ot - ob <= 60 and math.min(ot, top) - math.max(ob, bottom) > 2 then
      spans[#spans + 1] = { ol - r, oright - r }
    end
  end
  local best
  local function clear(x)
    if x > endX or x - width < lo - (r - l) then return false end
    for _, s in ipairs(spans) do
      if s[1] - ROW_GAP < x and s[2] + ROW_GAP > x - width then return false end
    end
    return true
  end
  if keep and clear(keep) then return keep end
  if clear(endX) then return endX end
  for _, s in ipairs(spans) do
    local x = s[1] - ROW_GAP
    if (not best or x > best) and clear(x) then best = x end
  end
  return best
end

-- The bar the map's quest log shows the game's Back button on, and the details frame; nil without one.
local function logBar()
  local details = _G.QuestMapFrame and QuestMapFrame.DetailsFrame
  local bar = type(details) == "table" and details.BackFrame
  return type(bar) == "table" and bar or nil, details
end

-- How long a row of these buttons is: the shown ones side by side.
local function rowWidth(...)
  local w = 0
  for i = 1, select("#", ...) do
    local b = select(i, ...)
    if b and b:IsShown() then w = w + (tonumber((b:GetWidth())) or 0) + (w > 0 and ROW_GAP or 0) end
  end
  return w
end

local function contribute(key) return ns.Capture and ns.Capture.buttons and ns.Capture.buttons[key] end

-- The quest window's row: where its right end goes, from the window's top right corner. how: "usual", "clear" (moved
-- left, clear of others' buttons), "above" (no room in the band) or "saved" (where the player put it).
Hooks.questRow = nil
Hooks.logRow = nil

-- A row the player moved along the band stays past the portrait: the pill reaches further left than the button did.
local function pastPortrait(x, y, width, w)
  if w > 0 and y - ROW_H / 2 > -QUEST_LEFT then return math.max(QUEST_LEFT + width - w, x) end
  return x
end

-- The place the player picked for the quest window's row (settings.questButtonPos), kept on the window; nil if none.
local function savedQuestRow(width)
  local p = S().questButtonPos
  if type(p) ~= "table" or type(p.x) ~= "number" or type(p.y) ~= "number" then return nil end
  local w = tonumber((QuestFrame:GetWidth())) or 0
  local h = tonumber((QuestFrame:GetHeight())) or 0
  local x, y = p.x, p.y
  if w > 0 then x = math.max(60 - w, math.min(0, x)) end
  if h > 0 then y = math.max(ROW_H / 2 - h, math.min(QUEST_MID, y)) end
  return { x = pastPortrait(x, y, width, w), y = y, how = "saved" }
end

local function anchorQuestRow()
  local lore, play = Hooks.questDialogButton, Hooks.questDialogPlay
  if lore then Hooks.AtQuestRow(lore) end
  if play then
    play:ClearAllPoints()
    if lore and lore:IsShown() then play:SetPoint("RIGHT", lore, "LEFT", -ROW_GAP, 0) else Hooks.AtQuestRow(play) end
  end
  local c = contribute("quest")
  if c then
    c.placed = nil   -- (Capture keeps it where it was while what it sits beside stays the same)
    ns.Capture.PlaceQuest()
  end
end

-- Puts the quest window's row where it goes now (see above). Looks at the other add-ons' buttons again when `look`, or
-- when the row's length changed (otherwise it stays put); look = "keep" leaves it where it is unless that's taken now.
-- A drag in progress is left alone.
function Hooks.PlaceQuestRow(look)
  local qf = _G.QuestFrame
  if not qf or Hooks.dragging then return end
  local lore = Hooks.questDialogButton
  local width = rowWidth(lore, Hooks.questDialogPlay, contribute("quest"))
  local shown = lore and lore:IsShown() or false
  local old = Hooks.questRow
  if not look and old and old.width == width and old.lore == shown then return end
  local row = savedQuestRow(width)
  if not row then
    local top = qf.GetTop and qf:GetTop()
    local keep = look == "keep" and old and old.y == QUEST_MID and old.x or nil
    local x = QUEST_END
    if type(top) == "number" and width > 0 then
      x = clearEnd(qf, qf, QUEST_END, top + QUEST_MID, QUEST_LEFT, width, keep)
    end
    if x then
      row = { x = x, y = QUEST_MID, how = x == QUEST_END and "usual" or "clear" }
    else
      row = { x = QUEST_END, y = QUEST_ABOVE, how = "above" }
    end
  end
  row.width, row.lore = width, shown
  Hooks.questRow = row
  if old and old.x == row.x and old.y == row.y and old.lore == shown then return end
  anchorQuestRow()
end

-- The row on `parent` looked at again (fn) RECHECKS after a page or a quest shows (the returned function: call it
-- then), as other add-ons may add their buttons after ours, then every RECHECK_EVERY with look = "keep". Its clock is a
-- frame of ours on that window, so it only runs while the window shows.
local function watcher(parent, fn)
  local f = Hooks.Mine(CreateFrame("Frame", nil, parent))
  local t, i, due = 0, 1, RECHECKS[1]
  f:SetScript("OnUpdate", function(_, elapsed)
    t = t + (tonumber(elapsed) or 0)
    if t < due then return end
    local early = RECHECKS[i] ~= nil
    while RECHECKS[i] and t >= RECHECKS[i] do i = i + 1 end
    due = RECHECKS[i] or (t + RECHECK_EVERY)
    ns.Guard(fn, early or "keep")
  end)
  return function() t, i, due = 0, 1, RECHECKS[1] end
end

-- `b` at the right end of the quest window's row, or of the quest log's bar: where the Lore button goes, and the play
-- or Contribute button when the quest has no lore.
function Hooks.AtQuestRow(b)
  local row = Hooks.questRow or { x = QUEST_END, y = QUEST_MID }
  b:ClearAllPoints()
  b:SetPoint("RIGHT", QuestFrame, "TOPRIGHT", row.x, row.y)
end

local function logMetrics(bar, details)
  local scale = bar.GetEffectiveScale and bar:GetEffectiveScale()
  scale = (type(scale) == "number" and scale > 0) and scale or 1
  local bl, bb, br, bt = rectIn(bar, scale)
  local dl, db, dr = rectIn(details, scale)
  local mid = (bb and bt) and ((bb + bt) / 2) or (bar.GetCenter and select(2, bar:GetCenter()))
  if not br then
    local w = tonumber((details:GetWidth())) or tonumber((bar:GetWidth())) or 308
    local h = tonumber((details:GetHeight())) or 502
    br = tonumber(bar.GetRight and bar:GetRight()) or tonumber((bar:GetWidth())) or 307
    dl = tonumber(details.GetLeft and details:GetLeft()) or 0
    dr = tonumber(details.GetRight and details:GetRight()) or (dl + w)
    db = tonumber(details.GetBottom and details:GetBottom()) or 0
    mid = tonumber(mid) or (h - (tonumber((bar:GetHeight())) or 52) / 2)
  else
    dl = dl or bl
    dr = dr or br
    db = db or (bt - (tonumber((details:GetHeight())) or 502))
  end
  return scale, br, dl, db, dr, mid
end

local function clampLogPos(x, y, bw, width, bar, details)
  local _, br, dl, db, dr, mid = logMetrics(bar, details)
  local minY = db + ROW_H / 2 - mid
  y = math.max(minY, math.min(LOG_MID, y))
  local rowW = math.max(bw, width or 0)
  local minX = math.min(dr - br, dl + rowW - br)
  x = math.max(minX, math.min(dr - br, x))
  return { x = x, y = y, how = "saved" }
end

local function savedLogRow(width, bar, details, lore)
  local p = S().logButtonPos
  if type(p) ~= "table" or type(p.x) ~= "number" or type(p.y) ~= "number" then return nil end
  local bw = tonumber(lore and lore:GetWidth()) or 60
  return clampLogPos(p.x, p.y, bw, width, bar, details)
end

local function logButtonStates(old)
  local lore, play, contrib = Hooks.questLogButton, Hooks.questLogPlay, contribute("log")
  local tight = old and old.tight
  local loreOn = lore and lore:IsShown() or false
  local playOn = play and (play.wanted ~= nil and play.wanted or (not tight and play:IsShown())) or false
  local contribOn = contrib and (contrib.line ~= nil or (not tight and contrib:IsShown())) or false
  local w = 0
  local function add(b, on)
    if b and on then w = w + (tonumber((b:GetWidth())) or 0) + (w > 0 and ROW_GAP or 0) end
  end
  add(lore, loreOn); add(play, playOn); add(contrib, contribOn)
  return lore, play, contrib, loreOn, playOn, contribOn, w
end

local function syncLogVisibility(row, play, playOn, contrib, contribOn)
  local tight, sole = row and row.tight, row and row.sole
  if play then play:SetShown(playOn and not (tight and sole ~= play)) end
  if contrib then contrib:SetShown(contribOn and not (tight and sole ~= contrib)) end
end

local function anchorLogRow()
  local lore, play = Hooks.questLogButton, Hooks.questLogPlay
  if lore then Hooks.AtLogRow(lore) end
  if play then
    play:ClearAllPoints()
    if lore and lore:IsShown() then
      play:SetPoint("RIGHT", lore, "LEFT", -ROW_GAP, 0)
    else
      Hooks.AtLogRow(play)
    end
  end
  local c = contribute("log")
  if c then
    c.placed = nil
    ns.Capture.PlaceLog()
  end
end

-- The map's quest details row, in order: (1) the player's Shift-dragged place, (2) the right end of Back's bar,
-- (3) rightmost clear stretch on the bar, (4) Lore alone (or sole play/Contribute when no lore) in the rightmost clear
-- stretch while hiding play and Contribute, (5) the bar's right end when not even Lore alone fits.
function Hooks.PlaceLogRow(look)
  local bar, details = logBar()
  if not bar or Hooks.dragging then return end
  local old = Hooks.logRow
  local lore, play, contrib, loreOn, playOn, contribOn, width = logButtonStates(old)
  local quest = lore and lore.quest
  if not look and old and old.width == width and old.lore == loreOn and old.quest == quest then
    syncLogVisibility(old, play, playOn, contrib, contribOn)
    return
  end
  local row = savedLogRow(width, bar, details, lore)
  if not row then
    local scale = bar.GetEffectiveScale and bar:GetEffectiveScale()
    scale = (type(scale) == "number" and scale > 0) and scale or 1
    local mid = bar.GetCenter and select(2, bar:GetCenter())
    local bl = rectIn(bar, scale)
    if type(mid) == "number" and bl and width > 0 then
      local keep = look == "keep" and old and (old.how == "usual" or old.how == "clear") and old.x or nil
      local x = clearEnd(details, bar, LOG_END, mid + LOG_MID, 0, width, keep)
      if x then
        row = { x = x, y = LOG_MID, how = x == LOG_END and "usual" or "clear" }
      else
        local sole = (loreOn and lore) or (playOn and play) or (contribOn and contrib)
        local soleW = sole and (tonumber((sole:GetWidth())) or 0) or 0
        local keepSole = look == "keep" and old and old.tight and old.x or nil
        local sx = soleW > 0 and soleW < width and clearEnd(details, bar, LOG_END, mid + LOG_MID, 0, soleW, keepSole) or nil
        if sx then
          row = { x = sx, y = LOG_MID, how = "sole", tight = true, sole = sole }
        else
          row = { x = LOG_END, y = LOG_MID, how = "edge" }
        end
      end
    else
      row = { x = LOG_END, y = LOG_MID, how = "usual" }
    end
  end
  row.width, row.lore, row.quest = width, loreOn, quest
  Hooks.logRow = row
  syncLogVisibility(row, play, playOn, contrib, contribOn)
  if old and old.x == row.x and old.y == row.y and (old.tight or false) == (row.tight or false)
    and old.lore == loreOn and old.width == width then return end
  anchorLogRow()
end

function Hooks.AtLogRow(b)
  local bar, details = logBar()
  b:ClearAllPoints()
  if bar then
    local row = Hooks.logRow or { x = LOG_END, y = LOG_MID }
    b:SetPoint("RIGHT", bar, "RIGHT", row.x, row.y or LOG_MID)
  elseif type(details) == "table" then
    b:SetPoint("TOPRIGHT", details, "TOPRIGHT", LOG_END, -12)
  elseif _G.QuestLogFrame then
    b:SetPoint("TOPRIGHT", QuestLogFrame, "TOPRIGHT", -40, -44)
  end
end

local function questKeyFor(id, title)
  local idx = ns.DB.index
  return (id and idx.quest[id]) or (title and idx.questTitle[ns.Engine.lower(title)])
end

-- The cursor in `frame`'s units.
local function cursorOn(frame)
  local x, y = GetCursorPosition()
  local s = frame:GetEffectiveScale()
  s = (type(s) == "number" and s > 0) and s or 1
  return (tonumber(x) or 0) / s, (tonumber(y) or 0) / s
end

-- While the quest window's Lore button is Shift-dragged: the row follows the cursor, the whole button kept on the
-- window, no higher than the band. Its place is from the window's top right corner, as the row's always is.
function Hooks.DragQuestRow(b)
  local grab = b and b.grab
  if not (grab and _G.QuestFrame) then return end
  local cx, cy = cursorOn(QuestFrame)
  local w, h = tonumber((QuestFrame:GetWidth())) or 0, tonumber((QuestFrame:GetHeight())) or 0
  local bw = tonumber((b:GetWidth())) or 60
  local x = cx - grab[1] - (tonumber((QuestFrame:GetRight())) or 0)
  local y = cy - grab[2] - (tonumber((QuestFrame:GetTop())) or 0)
  x = math.max(bw - w, math.min(0, x))
  y = math.max(ROW_H / 2 - h, math.min(QUEST_MID, y))   -- (no higher than the band: the title bar draws over it)
  local width = rowWidth(Hooks.questDialogButton, Hooks.questDialogPlay, contribute("quest"))
  Hooks.questRow = { x = pastPortrait(x, y, width, w), y = y, how = "saved", width = width }
  anchorQuestRow()
end

-- While the map quest details' Lore button is Shift-dragged: the row follows the cursor, kept on the details panel
-- from the bar down, never above the bar and never off the panel.
function Hooks.DragLogRow(b)
  local grab = b and b.grab
  local bar, details = logBar()
  if not (grab and bar and details) then return end
  local cx, cy = cursorOn(bar)
  local _, br, _, _, _, mid = logMetrics(bar, details)
  local bw = tonumber((b:GetWidth())) or 60
  local x = cx - grab[1] - br
  local y = cy - grab[2] - mid
  local _, play, contrib, loreOn, playOn, contribOn, width = logButtonStates(Hooks.logRow)
  local row = clampLogPos(x, y, bw, width, bar, details)
  row.width, row.lore, row.quest = width, loreOn, b.quest
  Hooks.logRow = row
  syncLogVisibility(row, play, playOn, contrib, contribOn)
  anchorLogRow()
end

local function dragTarget(b, isLog)
  if isLog then
    local bar, details = logBar()
    if not (bar and details) then return nil end
    local _, br, _, _, _, mid = logMetrics(bar, details)
    local row = Hooks.logRow or { x = LOG_END, y = LOG_MID }
    return bar, br + row.x, mid + (row.y or LOG_MID), Hooks.DragLogRow
  end
  if not _G.QuestFrame then return nil end
  local row = Hooks.questRow or { x = QUEST_END, y = QUEST_MID }
  return QuestFrame, (tonumber((QuestFrame:GetRight())) or 0) + row.x,
    (tonumber((QuestFrame:GetTop())) or 0) + row.y, Hooks.DragQuestRow
end

-- Shift-drag moves the Lore button along the window (a plain drag does nothing, so a click that slips isn't a move;
-- Shift-click is still the playlist). Where it's let go is saved for the account.
local function movable(b, isLog)
  b:RegisterForDrag("LeftButton")
  b:SetScript("OnDragStart", function(self)
    if not (IsShiftKeyDown and IsShiftKeyDown() and GetCursorPosition) then return end
    local frame, ax, ay, dragFn = dragTarget(self, isLog)
    if not frame then return end
    local cx, cy = cursorOn(frame)
    -- Where the cursor holds the button: from the Lore button's right-center anchor.
    self.grab = { cx - ax, cy - ay }
    Hooks.dragging = true
    if self.LockHighlight then self:LockHighlight() end
    GameTooltip:Hide()
    self:SetScript("OnUpdate", dragFn)
  end)
  local function stop(self)
    self:SetScript("OnUpdate", nil)
    if not self.grab then return end
    local dragFn = isLog and Hooks.DragLogRow or Hooks.DragQuestRow
    dragFn(self)
    self.grab, Hooks.dragging = nil, nil
    self.dragged = true   -- the mouse coming up after a drag isn't a click
    if self.UnlockHighlight then self:UnlockHighlight() end
    local function round(v) return math.floor(v * 10 + 0.5) / 10 end
    if isLog then
      local row = Hooks.logRow
      if row then S().logButtonPos = { x = round(row.x), y = round(row.y) } end
    else
      local row = Hooks.questRow
      if row then S().questButtonPos = { x = round(row.x), y = round(row.y) } end
    end
  end
  b:SetScript("OnDragStop", stop)
  if b.HookScript then
    b:HookScript("OnMouseDown", function(self) self.dragged = nil end)
    b:HookScript("OnHide", stop)   -- the window closing mid-drag ends it there
  end
end

-- Options › Reset quest button: both the quest window's and the map's quest details' Lore buttons back to their own
-- places, clear of other add-ons' buttons.
function Hooks.ResetQuestButton()
  S().questButtonPos = nil
  S().logButtonPos = nil
  Hooks.questRow = nil
  Hooks.logRow = nil
  if Hooks.questDialogButton then Hooks.PlaceQuestRow(true) end
  if Hooks.questLogButton then Hooks.PlaceLogRow(true) end
  say(L["the Lore buttons on quests are back in their places, clear of other add-ons' buttons."])
end

-- The level the game gives quest `id`: from the quest log when it's in it (what the player sees), else the client's own
-- (C_QuestLog.GetQuestDifficultyLevel, for a quest only offered). The 76 quests whose level the data doesn't know are
-- all the game has to go by, so the game's wins over the data's.
local function gameQuestLevel(id)
  if type(id) ~= "number" or id <= 0 then return nil end
  for _, q in ipairs(ns.Context.Quests()) do
    if q.id == id and tonumber(q.level) and q.level > 0 then return q.level end
  end
  local QL = _G.C_QuestLog
  if QL and QL.GetQuestDifficultyLevel then
    local ok, level = pcall(QL.GetQuestDifficultyLevel, id)
    if ok and tonumber(level) and level > 0 then return level end
  end
end

Hooks.QuestLevel = gameQuestLevel   -- (Voice: the chat line for a quest page that opened silent, LOR-1606)

-- The line a quest's Lore button tooltip ends with when its voices are a download the player hasn't got
-- (Voice.QuestPackHint). Always a hint, never an action: it only shows when the player hovers.
local function packHint(id)
  local ok, line = pcall(function() return ns.Voice.QuestPackHint(gameQuestLevel(id)) end)
  return ok and line or nil
end

-- A quest's Lore button: a click opens its story; Shift-click adds its narration to your playlist (UI.QueueQuest);
-- right-click opens Options. key: its entry, quest: its quest ID, title: its name on screen (UpdateQuestDialogButton,
-- UpdateQuestLogButton). drag: the quest window's, which Shift-drag moves.
local function loreButton(parent, name, drag)
  local b = CreateFrame("Button", name, parent, "UIPanelButtonTemplate")
  ns.Theme.SkinButton(b, "primary")
  b:SetSize(60, 20)
  b:SetText(L["Lore"])
  b:SetFrameLevel((parent:GetFrameLevel() or 1) + 5)
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  b:SetScript("OnEnter", function(self)
    if Hooks.dragging then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine("Lore Forever")
    GameTooltip:AddLine(L["The story behind this quest."], 1, 1, 1)
    if ns.UI.CanQueueQuest(self.quest) then
      ns.Theme.Tip(L["Click to open. Shift-click adds it to your playlist."], "tipDim", true)
    end
    if drag then ns.Theme.Tip(L["Shift-drag to move it. Right-click for options."], "tipDim", true) end
    -- (a page with a play button has its recording, so there's nothing to download for it)
    local play = self.via == "questdialog" and Hooks.questDialogPlay or self.via == "questlog" and Hooks.questLogPlay
    -- (and the quiet voice button says it already: VoiceOffer.lua)
    local hint = not (play and play:IsShown() and (play.play:IsShown() or play.offer)) and packHint(self.quest)
    if hint then
      GameTooltip:AddLine(" ")   -- (a note of its own, not one more thing to click)
      ns.Theme.Tip(hint, "tipDim", true)
    end
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  b:SetScript("OnClick", function(self, button)
    if self.dragged then
      self.dragged = nil
      return
    end
    if button == "RightButton" then return ns.Options.Open() end
    if IsShiftKeyDown and IsShiftKeyDown() then return ns.UI.QueueQuest(self.quest, self.title) end
    if self.key then
      ns.UI.Open(self.key, nil, self.via)
    elseif self.quest and self.title then
      ns.UI.Open()
      if self.via == "questdialog" then
        ns.UI.ShowQuestText({ id = self.quest, title = self.title,
          text = ns.Voice.QuestPageText(ns.Voice.questKind), objectives = "" })
      else
        ns.UI.ShowQuestText({ id = self.quest, title = self.title })
      end
    end
  end)
  if drag then movable(b, drag == "log") end
  b:Hide()
  return b
end

-- The play-and-add pill beside the quest window's Lore button, on the window's dark band (T.Pill's stone look, Lore's
-- height; Mike's pick, 11/5). Its play half (Voice.PlayQuestPage) plays what the quest giver says on this page (with
-- Speak quest dialogue off too: it's pressed on purpose), and a stop square stops it. Its tooltip says what plays: the
-- quest giver's recorded words, checked against this page's words. Its + puts that page in the playlist, and takes it
-- out again (UI.DoQueueQuest). A page no voice recorded has no play half, and a quest with nothing recorded has no +.
-- The quest log uses the same control.
local function questPlayPill(parent, fromLog)
  local T = ns.Theme
  local p = T.Pill(parent, ROW_H, true)
  local b = p.play
  p:SetFrameLevel((parent:GetFrameLevel() or 1) + 5)
  local function loreOf() return fromLog and Hooks.questLogButton or Hooks.questDialogButton end
  b:SetScript("OnClick", function()
    if fromLog then
      local t = ns.UI.QuestLogTarget(Hooks.questLogButton.quest)
      if t then
        ns.Voice.askedClips[t.key] = true   -- asked for: it plays with Speak quest dialogue off
        for _, pass in ipairs(t.passages or {}) do ns.Voice.askedClips[pass.id] = true end
      end
      ns.UI.ListenTo(t)
    else ns.Voice.PlayQuestPage() end
    Hooks.UpdateQuestPlayButton()
  end)
  b.onEnter = function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    local state
    if fromLog then state = Hooks.QuestLogPageState() else state = ns.Voice.QuestPageState() end
    if state == "stop" then
      GameTooltip:AddLine(L["Stop narration"])
    else
      GameTooltip:AddLine(L["Play narration"])
      if state == "listen" then T.Tip(L["What the quest giver says, in the narrator's voice."], "tipText", true) end
    end
    GameTooltip:Show()
  end
  b.onLeave = function() GameTooltip:Hide() end
  p.add:SetScript("OnClick", function()
    local lore = loreOf()
    ns.UI.DoQueueQuest(lore.quest, lore.title, p.page)
    Hooks.UpdateQuestPlayButton()
  end)
  p.add.onEnter = function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    ns.UI.QueueTooltip(ns.UI.QuestItemId(loreOf().quest))
    GameTooltip:Show()
  end
  p.add.onLeave = b.onLeave
  p:Hide()
  return p
end

-- A pill follows its page and what plays. state: "listen" or "stop" for a recording; anything else has no play half.
-- page: the page that recording plays, which its + queues; with none, the + queues the quest as Shift-click on Lore
-- does (its other pages, or its story). kind: this page's kind and text: its words, for the quiet voice button when no
-- voice in use recorded the page but a free download did (text nil: the quest window's).
local function setQuestPill(p, lore, state, page, kind, text)
  local UI, quest = ns.UI, lore and lore.quest
  local recorded = state == "listen" or state == "stop"
  local can = quest ~= nil and (recorded or UI.CanAddQuest(quest))
  local offer = not recorded and quest and kind and ns.VoiceOffer.ForQuest(quest, kind, gameQuestLevel(quest), text) or nil
  p.page = recorded and page or nil
  ns.Theme.SetPillOffer(p, offer)
  ns.Theme.SetPill(p, state == "stop", can, can and UI.QueuedIndex(UI.QuestItemId(quest)) ~= nil, recorded)
  p:SetShown(recorded or can or offer ~= nil)
  if offer then ns.VoiceOffer.Showing(offer) end
end

-- The storyline in the quest's own text (LOR-198, LOR-284): "Storyline · Tirisfal Glades: At War With The Scarlet
-- Crusade" in gold right under the quest's title, at full length and wrapped as needed, the rest of the quest's text
-- moved down under it: it scrolls with the text, and nothing covers or cuts it. The game lays a quest's text out in
-- QuestInfo_Display (the quest giver's offer and turn-in, the map's quest log, the quest log's pop-up): each block
-- anchored under the one before, the title first. After it runs, the line goes under the title and the block that was
-- under the title under the line, with the gap it had there; the game's next QuestInfo_Display lays the blocks out
-- afresh. The progress page has a title and text of its own (QuestFrameProgressPanel): the same there, as it shows. A
-- quest in no storyline (or Options › Show storylines on quests off) has no line, and the block goes back under the
-- title. Nothing of the game's is replaced: the line is our own font string, and only that one block moves.
local STORY_GAP = 2
local story = {}   -- frame the quest's text is in -> { fs = its line, title = the title, quest = ID, moved = {...} }

-- The line's gold, readable on the page: dark gold on the parchment (its title is dark), the game's gold on a dark page
-- (Quest Text Contrast, a dark material).
local function storyGold(title)
  local r, g, b = 0, 0, 0
  if title.GetTextColor then r, g, b = title:GetTextColor() end
  if 0.3 * (r or 0) + 0.59 * (g or 0) + 0.11 * (b or 0) > 0.5 then return 1, 0.82, 0 end
  return 0.36, 0.24, 0
end

-- The block the line moved down goes back to where the game had it, if it's still under the line.
local function restoreBlock(s)
  local m = s.moved
  s.moved = nil
  if not (m and m[1].GetNumPoints and m[1]:GetNumPoints() > 0) then return end
  local _, rel = m[1]:GetPoint(1)
  if rel == s.fs then m[1]:SetPoint(m[2], m[3], m[4], m[5], m[6]) end
end

-- The block the game anchored right under `title` in `parent` (its top left to the title's bottom left), not our line.
local function blockUnder(parent, title, fs)
  local function find(...)
    for i = 1, select("#", ...) do
      local o = select(i, ...)
      if type(o) == "table" and o ~= fs and o.GetNumPoints and (o:GetNumPoints() or 0) > 0 then
        local point, rel, relPoint = o:GetPoint(1)
        if rel == title and point == "TOPLEFT" and relPoint == "BOTTOMLEFT" then return o end
      end
    end
  end
  return find(parent:GetRegions()) or find(parent:GetChildren())
end

-- Quest `id`'s storyline under `title` in `parent`, the frame the quest's text is in; none for a quest in no storyline.
local function placeStory(parent, title, id)
  -- With the controller interface on, no line (LOR-481): it needs the game's own text block moved down under it, and
  -- a block moved by our code is tainted. The controller reads the quest window's layout as it focuses and closes it,
  -- and from then on its bindings are refused in our name for the session ("Lore Forever tried to call
  -- SetPreferredGamepadInteractTarget()", Disable / Ignore). A block still under a line from before is left there too:
  -- the game's next layout of the text puts it back.
  if ns.Context.GamepadUI() then
    for _, o in pairs(story) do
      o.moved = nil
      if o.fs then o.fs:Hide() end
    end
    return
  end
  for p, o in pairs(story) do   -- the game moved this title here: a line left under it elsewhere goes
    if p ~= parent and o.title == title and o.fs then
      restoreBlock(o)
      o.fs:Hide()
    end
  end
  local s = story[parent] or {}
  story[parent] = s
  s.title, s.quest = title, id
  restoreBlock(s)   -- (a page that lays its text out once, like the progress page, may still have it under the line)
  local text = id and ns.Storyline and ns.Storyline.Line(id)
  if not text then
    if s.fs then s.fs:Hide() end
    return
  end
  if not s.fs then
    s.fs = parent:CreateFontString(nil, "ARTWORK", ns.Theme.font.questSmall)
    s.fs:SetJustifyH("LEFT")
    if s.fs.SetWordWrap then s.fs:SetWordWrap(true) end
  end
  local fs = s.fs
  fs:SetTextColor(storyGold(title))
  fs:SetWidth(tonumber((title:GetWidth())) or 285)
  fs:SetText(text)
  fs:ClearAllPoints()
  fs:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -STORY_GAP)
  fs:Show()
  local block = blockUnder(parent, title, fs)
  if block then
    local point, rel, relPoint, x, y = block:GetPoint(1)
    s.moved = { block, point, rel, relPoint, x, y }
    block:SetPoint("TOPLEFT", fs, "BOTTOMLEFT", x, y)
  end
end

-- The quest on the quest giver's window: the game's ID, else its title's entry's (a client that reports 0).
local function giverQuest()
  local id = GetQuestID and GetQuestID()
  if type(id) == "number" and id > 0 then return id end
  local key = questKeyFor(nil, GetTitleText and GetTitleText())
  local e = key and ns.DB.entries[key]
  return e and e.m and e.m.id
end

-- After QuestInfo_Display(template, parent): the storyline under the title, when the template showed it in `parent`.
-- A template that shows a quest log's quest (questLog) shows the selected one, as the game's QuestInfo does.
function Hooks.QuestInfoStory(template, parent)
  local title = _G.QuestInfoTitleHeader
  if type(template) ~= "table" or not (title and parent and parent.CreateFontString) then return end
  if not title.GetParent or title:GetParent() ~= parent then return end
  local id
  if template.questLog then
    local QL = _G.C_QuestLog
    if QL and QL.GetSelectedQuest then
      local ok, q = pcall(QL.GetSelectedQuest)
      id = ok and q or nil
    end
  else
    id = giverQuest()
  end
  placeStory(parent, title, id)
end

-- The quest giver's progress page, as it shows.
function Hooks.ProgressStory()
  local title = _G.QuestProgressTitleText
  local parent = title and title.GetParent and title:GetParent()
  if parent and parent.CreateFontString then placeStory(parent, title, giverQuest()) end
end

-- After Options › Show storylines on quests: the line in each quest's text the game still shows, again.
function Hooks.RefreshQuestStory()
  for parent, s in pairs(story) do
    if s.title and s.title:GetParent() == parent then placeStory(parent, s.title, s.quest) end
  end
end

-- For tests: the line in the frame `parent` (QuestDetailScrollChildFrame, the map's details), if one was made there.
function Hooks.StoryLine(parent) return story[parent] and story[parent].fs end

function Hooks.QuestFrames()
  -- The NPC quest dialog (accept / progress / complete).
  if _G.QuestFrame and not Hooks.questDialogButton then
    Hooks.questDialogButton = loreButton(QuestFrame, "LoreForeverQuestDialogButton", true)
    Hooks.AtQuestRow(Hooks.questDialogButton)
    Hooks.questDialogButton.via = "questdialog"
    Hooks.questDialogPlay = Hooks.Mine(questPlayPill(QuestFrame))
    Hooks.lookAgain = watcher(QuestFrame, Hooks.PlaceQuestRow)
    -- The floating player steps out from under the quest window while it's open (UI.KeepPlayerClear).
    if QuestFrame.HookScript then
      local function clear() if ns.UI.KeepPlayerClear then ns.UI.KeepPlayerClear() end end
      QuestFrame:HookScript("OnShow", clear)
      QuestFrame:HookScript("OnHide", clear)
    end
  end
  -- The quest log: modern map-side details panel, or the classic standalone log.
  local details = _G.QuestMapFrame and QuestMapFrame.DetailsFrame
  if details and not Hooks.questLogButton then
    Hooks.questLogButton = loreButton(details, "LoreForeverQuestLogButton", "log")
    Hooks.AtLogRow(Hooks.questLogButton)
    Hooks.questLogButton.via = "questlog"
    Hooks.questLogPlay = Hooks.Mine(questPlayPill(details, true))
    Hooks.lookAgainLog = watcher(details, Hooks.PlaceLogRow)
    if hooksecurefunc and _G.QuestMapFrame_ShowQuestDetails then
      hooksecurefunc("QuestMapFrame_ShowQuestDetails", function(questID) Hooks.UpdateQuestLogButton(questID) end)
    end
  elseif _G.QuestLogFrame and not Hooks.questLogButton then
    Hooks.questLogButton = loreButton(QuestLogFrame, "LoreForeverQuestLogButton")
    Hooks.questLogButton:SetPoint("TOPRIGHT", QuestLogFrame, "TOPRIGHT", -40, -44)
    Hooks.questLogButton.via = "questlog"
    Hooks.questLogPlay = questPlayPill(QuestLogFrame, true)
    if hooksecurefunc and _G.SelectQuestLogEntry then
      hooksecurefunc("SelectQuestLogEntry", function() Hooks.UpdateQuestLogButton() end)
    end
  end
  -- The storyline in the quest's text (Hooks.QuestInfoStory): after the game lays a quest's text out, and as the
  -- progress page shows (its OnShow is bound in the game's XML, so it's hooked on the frame, not by name).
  if hooksecurefunc and _G.QuestInfo_Display and _G.QuestInfoTitleHeader and not Hooks.storyHooked then
    hooksecurefunc("QuestInfo_Display", function(template, parent) Hooks.QuestInfoStory(template, parent) end)
    Hooks.storyHooked = true
  end
  local progress = _G.QuestFrameProgressPanel
  if progress and progress.HookScript and _G.QuestProgressTitleText and not Hooks.progressHooked then
    progress:HookScript("OnShow", function() Hooks.ProgressStory() end)
    Hooks.progressHooked = true
  end
end

-- The quest ID behind a Lore button: the one the game gave, else its entry's (a client that reports 0).
local function buttonQuest(b, id)
  if type(id) == "number" and id > 0 then return id end
  local e = b.key and ns.DB.entries[b.key]
  return e and e.m and e.m.id
end

-- Where our controls sit on the book reader: on the row of its page arrows, just left of the game's next-page arrow and
-- the "Next" beside it, so the arrow players click to turn the page stays theirs (Mike, 11/18: "the default position
-- for this overlaps the right click"; the pill sat on the arrow). Placed from the game's own arrow, not fixed numbers,
-- so a window another add-on reskins or moves keeps its arrow clear too. The place stays when the arrow hides (the last
-- page, a one-page item): nothing jumps as the pages turn.
local function nextPageEdge()
  local b = _G.ItemTextNextPageButton
  if not (b and b.GetRegions) then return nil end
  for _, r in ipairs({ b:GetRegions() }) do
    if r.GetObjectType and r:GetObjectType() == "FontString" and (r:GetText() or "") ~= "" then return r end
  end
  return b
end

function Hooks.AtBookRow(x)
  local edge = nextPageEdge()
  if edge then
    x:SetPoint("RIGHT", edge, "LEFT", -6, 0)
  else
    x:SetPoint("RIGHT", _G.ItemTextFrame, "TOPRIGHT", -28, -40)
  end
end

-- The book reader (books, letters, plaques): the quest window's control, the stone pill. Its play half plays the page's
-- recording, or stops it (LOR-49); its + puts the whole book in the playlist, in page order, and takes it out again
-- (UI.DoQueueBook). Mike, 11/9, on a pill with only a play half: books should have the control "we have designed
-- everywhere else" (LOR-1323). As on a quest: a page no voice recorded has no play half, and a book none of whose pages
-- are recorded has no pill at all.
function Hooks.BookFrame()
  local f = _G.ItemTextFrame
  if not f or Hooks.bookButton then return end
  local T = ns.Theme
  local p = T.Pill(f, ROW_H, true)
  Hooks.AtBookRow(p)
  p:SetFrameLevel((f:GetFrameLevel() or 1) + 5)
  p.play:SetScript("OnClick", function()
    ns.Voice.ReadBookPage(true)
    Hooks.UpdateBookButton()
  end)
  p.play.onEnter = function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(Hooks.ReadingBook() and L["Stop narration"] or L["Play narration"])
    GameTooltip:Show()
  end
  p.play.onLeave = function() GameTooltip:Hide() end
  p.add:SetScript("OnClick", function()
    if p.book then ns.UI.DoQueueBook(p.book) end
    Hooks.UpdateBookButton()
  end)
  p.add.onEnter = function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    if p.book then ns.UI.QueueTooltip(p.book.id) end
    GameTooltip:Show()
  end
  p.add.onLeave = p.play.onLeave
  local wait = 0
  p:SetScript("OnUpdate", function(_, elapsed)   -- the page can finish by itself: follow it twice a second
    wait = wait + (elapsed or 0)
    if wait < 0.5 then return end
    wait = 0
    Hooks.UpdateBookButton()
  end)
  Hooks.bookButton = p
end

-- Whether this book's page plays now, from the pill, by itself or from the playlist.
function Hooks.ReadingBook()
  local UI, clip = ns.UI, ns.Voice.BookPageClip()
  return (UI and UI.speaking and clip ~= nil and (UI.playingId == clip or UI.playingKey == clip)) and true or false
end

function Hooks.UpdateBookButton()
  local p = Hooks.bookButton
  if not p then return end
  local UI = ns.UI
  local reading, book = Hooks.ReadingBook(), ns.Voice.OpenBook()
  p.book = book
  ns.Theme.SetPill(p, reading, book ~= nil, book ~= nil and UI.QueuedIndex(book.id) ~= nil,
    reading or ns.Voice.BookPageClip() ~= nil)
  p:SetShown(reading or book ~= nil)
end

function Hooks.UpdateQuestDialogButton()
  local b = Hooks.questDialogButton
  if not b then return end
  local id = GetQuestID and GetQuestID()
  local title = GetTitleText and GetTitleText()
  b.key = questKeyFor(id ~= 0 and id or nil, title)
  b.quest, b.title = buttonQuest(b, id), type(title) == "string" and title ~= "" and title or nil
  -- Options › Lore button on the quest window: off hides it (the story is still in the panel).
  b:SetShown(S().questButton ~= false and (b.key ~= nil or (b.quest ~= nil and b.title ~= nil)))
  -- A new page: where the row goes is looked at afresh, now (Hooks.UpdateQuestPlayButton) and a moment later.
  Hooks.questRow = nil
  Hooks.PlaceQuestRow(true)
  if Hooks.lookAgain then Hooks.lookAgain() end
end

-- The pill follows the page and what plays (UI.UpdateNowPlaying calls this): beside Lore, or in its place when the
-- quest has no story; hidden when there's nothing to play or to add.
function Hooks.UpdateQuestPlayButton()
  Hooks.UpdateQuestLogPlayButton()
  local b = Hooks.questDialogPlay
  if not b then return end
  if _G.QuestFrame and QuestFrame:IsShown() then
    setQuestPill(b, Hooks.questDialogButton, ns.Voice.QuestPageState(), ns.Voice.questKind, ns.Voice.questKind)
  else
    b:Hide()
  end
  Hooks.PlaceQuestRow()
end

-- Play/Stop for the page currently selected in the quest log. The target rechecks selection and words on every click,
-- so an old button never reads another quest or a recording of text Forever changed.
function Hooks.QuestLogPageState()
  local lore = Hooks.questLogButton
  local target = lore and ns.UI.QuestLogTarget(lore.quest)
  if target then return ns.UI.IsPlayingTarget(target) and "stop" or "listen" end
end

function Hooks.UpdateQuestLogPlayButton()
  local b, lore = Hooks.questLogPlay, Hooks.questLogButton
  if not b then return end
  local parent = (_G.QuestMapFrame and QuestMapFrame.DetailsFrame) or _G.QuestLogFrame
  if parent and parent:IsShown() then
    local words = lore and ns.UI.QuestLogWords(lore.quest)
    setQuestPill(b, lore, Hooks.QuestLogPageState(), "detail", words and "detail" or nil, words)
    b.wanted = b:IsShown()
  else
    b.wanted = false
    b:Hide()
  end
  if logBar() then return Hooks.PlaceLogRow() end
  if not b:IsShown() then return end
  if lore and lore:IsShown() then   -- (the classic quest log)
    b:ClearAllPoints()
    b:SetPoint("RIGHT", lore, "LEFT", -ROW_GAP, 0)
  else
    Hooks.AtLogRow(b)
  end
end

function Hooks.UpdateQuestLogButton(questID)
  local b = Hooks.questLogButton
  if not b then return end
  if not questID and _G.C_QuestLog and C_QuestLog.GetSelectedQuest then
    local ok, id = pcall(C_QuestLog.GetSelectedQuest)
    questID = ok and id or nil
  end
  local was = b.quest
  b.key = questKeyFor(questID)
  b.quest = buttonQuest(b, questID)
  b:SetShown(b.key ~= nil)
  if b.quest ~= was then Hooks.logRow = nil end
  Hooks.UpdateQuestLogPlayButton()
  -- Another quest: look at the bar again a moment later too (it's looked at now as the row changes).
  if b.quest ~= was and Hooks.lookAgainLog then Hooks.lookAgainLog() end
end

-- Chat links -------------------------------------------------------------------------------------------------------

-- A clickable chat link. kind: "faq" (key + idx), "entry" (key), "primer" (zone key), "listen" (key), "open",
-- "whatsnew", "key" (the key prompt for key: "toggle", "narrate" or "willo").
function Hooks.Link(text, kind, key, idx)
  if ns.lang and ns.lang.edition then
    -- Primers carry a bare zone key.
    local entryKey
    if kind == "primer" then entryKey = key and ("zone:" .. key)
    elseif kind == "entry" or kind == "listen" or kind == "faq" then entryKey = key end
    if entryKey and not ns.DB.entries[entryKey] then return esc(text) end
    if kind == "faq" then
      local e = ns.DB.entries[key]
      if not (e and e.faq and e.faq[idx]) then return esc(text) end
      idx = ns.Lang.FaqNumber(key, idx)
    end
  end
  return GOLD .. "|H" .. LINK .. kind .. ":" .. (idx or "") .. ":" .. (key or "") .. "|h[" .. esc(text) .. "]|h|r"
end

local lastLink, lastLinkAt = nil, 0
function Hooks.HandleLink(link)
  if type(link) ~= "string" or link:sub(1, #LINK) ~= LINK then return false end
  local now = GetTime and GetTime() or 0
  if link == lastLink and now - lastLinkAt < 0.3 then return true end   -- both handlers fired
  lastLink, lastLinkAt = link, now
  local kind, idx, key = link:sub(#LINK + 1):match("^(%a+):(%d*):(.*)$")
  if kind == "faq" then
    local i = ns.Lang.FaqIndex(key, idx)
    if i and ns.DB.entries[key] then ns.UI.Open(key, i, "chatlink") end
  elseif kind == "entry" then ns.UI.Open(key, nil, "chatlink")
  elseif kind == "primer" then ns.UI.ShowPrimer(key, "chatlink")
  elseif kind == "listen" then ns.UI.ListenTo(ns.UI.EntryTarget(key))
  elseif kind == "open" then ns.UI.Open(nil, nil, "chatlink")
  elseif kind == "whatsnew" then ns.WhatsNew.Show()
  elseif kind == "recap" then ns.Storyline.ShowRecap(tonumber(key), tonumber(idx))
  elseif kind == "key" and Hooks.KeyActions[key] then Hooks.KeyPrompt(key):Show() end
  return true
end

function Hooks.ChatLinks()
  if _G.EventRegistry and EventRegistry.RegisterCallback then
    pcall(EventRegistry.RegisterCallback, EventRegistry, "SetItemRef", function(_, link) Hooks.HandleLink(link) end, Hooks)
  end
  if hooksecurefunc and _G.SetItemRef then
    hooksecurefunc("SetItemRef", function(link) Hooks.HandleLink(link) end)
  end
end

-- Key binding prompt -------------------------------------------------------------------------------------------------

local MODIFIER = { LSHIFT = true, RSHIFT = true, LCTRL = true, RCTRL = true, LALT = true, RALT = true,
  LMETA = true, RMETA = true }

-- The keys Willo can hear from outside the game (companion/lore_companion/talk/ptt.py WOW_KEYS), with no Shift, Ctrl
-- or Alt: Ask Willo on any other key would show the sky while she never hears the question.
local WILLO_KEYS = { BUTTON3 = true, BUTTON4 = true, BUTTON5 = true, ["`"] = true, CAPSLOCK = true, SCROLLLOCK = true,
  INSERT = true, HOME = true, PAGEUP = true, PAGEDOWN = true }
for n = 5, 24 do WILLO_KEYS["F" .. n] = true end
-- /lore key willo stays on single keys, because an older Willo doesn't hear a combination the add-on saved (the
-- Architect's #4113 review). A combination her Settings take is never refused here: the prompt sends it to Willo's own
-- key row, which takes Ctrl, Alt and Shift in any mix (LOR-1505; Mike, 11/14: "Never design a 'Willo can't use Ctrl+T'
-- refusal again"); one they'd refuse too (Shift+T, Ctrl+C, Alt+Tab) gets the line it always had.
-- The mouse buttons the prompt takes for Willo's key (the side buttons and the middle one), as the game names them.
local MOUSE_KEYS = { MiddleButton = "BUTTON3", Button4 = "BUTTON4", Button5 = "BUTTON5" }
-- The main keys Willo's Settings take in a combination (ptt.py WOW_MAIN), as the game names them; those that type into
-- a chat box (ptt.TYPING) need Ctrl or Alt with them.
local TYPES = { SPACE = true, ENTER = true, TAB = true, BACKSPACE = true, ["`"] = true }
for c in ("ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-=[]\\;',./"):gmatch(".") do TYPES[c] = true end
for n = 0, 9 do TYPES["NUMPAD" .. n] = true end
local MAINS = { UP = true, DOWN = true, LEFT = true, RIGHT = true, DELETE = true, END = true, F1 = true, F2 = true,
  F3 = true, F4 = true }
for k in pairs(TYPES) do MAINS[k] = true end
for k in pairs(WILLO_KEYS) do MAINS[k] = true end
local MAC_UNHEARD = { SCROLLLOCK = true, INSERT = true, F21 = true, F22 = true, F23 = true, F24 = true }
local MAC_CTRL = { UP = true, DOWN = true, LEFT = true, RIGHT = true, SPACE = true }

-- Whether Willo's Settings would take this combination (ptt.py refusal), so the prompt sends only those there: never a
-- key that types with only Shift, the PC's own (Alt+Tab, Alt+F4, Alt+Space, Alt+Enter, Ctrl+Alt+Delete) or copy and
-- paste (Ctrl with A, C, V, X, Z or Y, no Alt); on a Mac never F11, Ctrl with an arrow or Space, or a key it can't hear.
local function settingsTake(combo, key)
  if combo == key or not MAINS[key] then return false end
  local mods = combo:sub(1, #combo - #key)
  local alt, ctrl, shift = mods:find("ALT-", 1, true), mods:find("CTRL-", 1, true), mods:find("SHIFT-", 1, true)
  if TYPES[key] and not (alt or ctrl) then return false end
  if IsMacClient and IsMacClient() then
    return not (key == "F11" or MAC_UNHEARD[key] or (ctrl and MAC_CTRL[key]))
  end
  if alt and not ctrl and not shift and (key == "TAB" or key == "F4" or key == "SPACE" or key == "ENTER") then return false end
  if alt and ctrl and not shift and key == "DELETE" then return false end
  return not (ctrl and not alt and #key == 1 and ("ACVXZY"):find(key, 1, true))
end

-- The bindable actions: open the panel, play the narration for what you hover or where you are, the playlist, a journey
-- picture, Willo's sky, and the key you hold to talk to Willo (Ask Willo, Strip.Ask; /lore key willo when Willo's own
-- talk key does something else in the game, LOR-528: a single key she can hear, `takes`; a combination goes to her
-- Settings, `refused`). Options' Keys section sets them
-- (LOR-1158). Their texts are looked up when shown, after the language pack has loaded.
local ACTIONS = {
  toggle = {
    binding = "LOREFOREVER_TOGGLE",
    ask = function() return L["Pick a key to open the lore panel from anywhere, like M for the map."] end,
    done = function(key)
      return string.format(L["press %s to open the lore panel. Change it any time with /lore key."], key)
    end,
  },
  narrate = {
    binding = "LOREFOREVER_NARRATE",
    ask = function() return L["Pick a key to hear where you are or what you're hovering. If something's playing, it goes next."] end,
    done = function(key)
      return string.format(L["press %s to hear where you are or what you hover, next if something's playing. Change it any time with /lore key narrate."], key)
    end,
  },
  playlist = {
    binding = "LOREFOREVER_PLAYLIST",
    ask = function() return L["Pick a key to play or pause your narration playlist."] end,
    done = function(key)
      return string.format(L["press %s to play or pause your narration playlist. Change it any time in Options."], key)
    end,
  },
  playlistNext = {
    binding = "LOREFOREVER_PLAYLIST_NEXT",
    ask = function() return L["Pick a key to skip to the next narration in your playlist."] end,
    done = function(key)
      return string.format(L["press %s to skip to the next narration. Change it any time in Options."], key)
    end,
  },
  stop = {
    binding = "LOREFOREVER_STOP",
    ask = function() return L["Pick a key to stop narration. Play carries on from there."] end,
    done = function(key)
      return string.format(L["press %s to stop narration. Change it any time in Options."], key)
    end,
  },
  clearWaiting = {
    binding = "LOREFOREVER_CLEARWAITING",
    ask = function() return L["Pick a key to clear the narrations waiting their turn (what you added stays)."] end,
    done = function(key)
      return string.format(L["press %s to clear the narrations waiting their turn. Change it any time in Options."], key)
    end,
  },
  picture = {
    binding = "LOREFOREVER_PICTURE",
    ask = function() return L["Pick a key to take a journey picture."] end,
    done = function(key)
      return string.format(L["press %s to take a journey picture. Change it any time in Options."], key)
    end,
  },
  sky = {
    binding = "LOREFOREVER_SKY",
    ask = function() return string.format(L["Pick a key to keep %s's sky up or hide it."], ns.COMPANION_NAME) end,
    done = function(key)
      return string.format(L["press %s to keep %s's sky up or hide it. Change it any time in Options."], key,
        ns.COMPANION_NAME)
    end,
  },
  willo = {
    binding = "LOREFOREVER_ASKWILLO",
    ask = function()
      return string.format(L["Press the key you'll hold to talk to %s: F5 and up, or a mouse side button. Combinations like Ctrl+T are set in %s's Settings."],
        ns.COMPANION_NAME, ns.COMPANION_NAME)
    end,
    press = function() return string.format(L["%sPress an F key (F5 and up) or a mouse side button|r."], GOLD) end,
    takes = function(combo) return WILLO_KEYS[combo] == true end,
    -- combo, key: what was pressed, with and without Shift, Ctrl or Alt.
    refused = function(combo, key)
      if settingsTake(combo, key) then   -- a combination her Settings take: hers to set there
        local shown = GetBindingText and GetBindingText(combo) or ""
        return string.format(L["To talk on %s, set it in %s's Settings > Talking. Here, press an F key (F5 and up) or a mouse side button."],
          GOLD .. (shown ~= "" and shown or combo) .. "|r", ns.COMPANION_NAME)
      end
      return string.format(L["%s can't hear that key from outside the game. Pick an F key (F5 and up) or a mouse side button."],
        ns.COMPANION_NAME)
    end,
    mouse = true,
    done = function(key)
      return string.format(L["hold %s to talk to %s. Change it any time with /lore key willo."], key, ns.COMPANION_NAME)
    end,
  },
}
Hooks.KeyActions = ACTIONS

function Hooks.CurrentKey(which)
  return GetBindingKey and GetBindingKey(ACTIONS[which or "toggle"].binding)
end

local function bind(combo, which)
  local a = ACTIONS[which]
  if InCombatLockdown and InCombatLockdown() then
    say(L["can't change key bindings in combat - try again after the fight."])
    return false
  end
  local old = Hooks.CurrentKey(which)
  if old and old ~= combo then SetBinding(old) end
  SetBinding(combo, a.binding)
  if which == "willo" then S().askWilloOwn = combo end   -- theirs: Willo's next talk key is bound beside it (Strip)
  -- The player picked this key, so it's saved, but only into bindings WoW has really loaded (Core.lua).
  if SaveBindings and GetCurrentBindingSet and ns.BindingsReady and ns.BindingsLoaded and ns.BindingsLoaded() then
    SaveBindings(GetCurrentBindingSet())
  end
  say(a.done(GOLD .. combo .. "|r"))
  local panel = ns.Options and ns.Options.panel
  if panel and panel.updateKeys then panel.updateKeys() end
  -- Gamepad players can't click chat links: point them at the narration key once the panel key is set (LOR-89).
  if which == "toggle" and not Hooks.CurrentKey("narrate") then
    say(L["Tip: a second key can play the narration for where you are. Set it with /lore key narrate."])
  end
  return true
end

-- which: a key of ACTIONS, "toggle" by default.
function Hooks.KeyPrompt(which)
  which = which or "toggle"
  if Hooks.keyFrame then
    Hooks.keyFrame.which = which
    if Hooks.keyFrame:IsShown() then Hooks.keyFrame.idle() end
    return Hooks.keyFrame
  end
  -- The floating player's look: solid, so a busy scene behind it never shows through the words (the game's dark
  -- dialog background let 13% of it through), a gold rim, and themed buttons sized to their labels, which run longer
  -- in other languages ("Choisissez une touche" spilled out of a fixed 120).
  local T = ns.Theme
  local f = CreateFrame("Frame", "LoreForeverKeyPrompt", UIParent, T.BACKDROP_TEMPLATE)
  f.which = which
  f:SetSize(380, 118)
  f:SetFrameStrata("DIALOG")
  local bg = T.Area(f, "dock")
  bg:SetPoint("TOPLEFT", 2, -2)
  bg:SetPoint("BOTTOMRIGHT", -2, 2)
  T.Backdrop(f, "dock")
  local text = f:CreateFontString(nil, "OVERLAY", T.font.body)
  text:SetPoint("TOPLEFT", 18, -18)
  text:SetPoint("TOPRIGHT", -18, -18)
  text:SetJustifyH("LEFT")
  f.text = text
  -- The box grows to fit its words (Willo's key says where a combination goes, and other languages run longer).
  local function show(words)
    text:SetText(words)
    local tall = text.GetStringHeight and text:GetStringHeight() or 0
    if f.SetHeight then f:SetHeight(math.max(118, tall + 70)) end
  end
  local function button(label, least)
    local b = T.Button(f, label)
    b:SetSize(math.max(least, (T.TextWidth(b:GetFontString()) or 0) + 24), 22)
    return b
  end
  local choose = button(L["Choose a key"], 120)
  choose:SetPoint("BOTTOMLEFT", 18, 16)
  local later = button(L["Not now"], 90)
  later:SetPoint("BOTTOMRIGHT", -18, 16)
  f.choose, f.later = choose, later

  local function idle()
    f.capturing, f.pending = false, nil
    if f.EnableKeyboard then f:EnableKeyboard(false) end
    choose:Show()
    local cur = Hooks.CurrentKey(f.which)
    show(GOLD .. "Lore Forever|r\n" .. ACTIONS[f.which].ask()
      .. (cur and ("\n" .. string.format(L["Currently: %s"], GOLD .. cur .. "|r")) or ""))
  end
  f.idle = idle
  choose:SetScript("OnClick", function()
    if InCombatLockdown and InCombatLockdown() then
      show(GOLD .. "Lore Forever|r\n" .. L["You're in combat - choose a key once the fight is over."])
      return
    end
    f.capturing = true
    choose:Hide()
    if f.EnableKeyboard then f:EnableKeyboard(true) end
    if f.SetPropagateKeyboardInput then f:SetPropagateKeyboardInput(false) end
    local a = ACTIONS[f.which]
    show((a.press and a.press() or string.format(L["%sPress a key|r (with Shift/Ctrl/Alt if you like)."], GOLD))
      .. "\n" .. L["Escape to cancel."])
  end)
  later:SetScript("OnClick", function()
    S().onboarded = true
    f:Hide()
  end)
  local function press(self, key)
    if not self.capturing or MODIFIER[key] then return end
    if key == "ESCAPE" then return idle() end
    local combo = (IsAltKeyDown() and "ALT-" or "") .. (IsControlKeyDown() and "CTRL-" or "")
      .. (IsShiftKeyDown() and "SHIFT-" or "") .. key
    local a = ACTIONS[self.which]
    if a.takes and not a.takes(combo) then   -- not a key it can use: say why, and keep listening
      self.pending = nil
      show(a.refused(combo, key) .. "\n" .. L["Escape to cancel."])
      return
    end
    local action = GetBindingAction and GetBindingAction(combo) or ""
    if action ~= "" and action ~= ACTIONS[self.which].binding and self.pending ~= combo then
      self.pending = combo
      local what = _G["BINDING_NAME_" .. action] or action
      show(string.format(L["%s is already used for %s."], GOLD .. combo .. "|r", esc(what)) .. "\n"
        .. L["Press it again to use it anyway, or press a different key."])
      return
    end
    if bind(combo, self.which) then
      if self.which == "toggle" then S().onboarded = true end
      self:Hide()
    end
  end
  f:SetScript("OnKeyDown", press)
  -- Willo's key can be a mouse button: a click on the prompt while it listens (the other prompts take keys only).
  if f.EnableMouse then f:EnableMouse(true) end
  f:SetScript("OnMouseDown", function(self, button)
    if self.capturing and ACTIONS[self.which].mouse and MOUSE_KEYS[button] then press(self, MOUSE_KEYS[button]) end
  end)
  f:SetScript("OnShow", idle)
  T.Movable(f, "keyPrompt", { "TOP", 0, -140 })
  f:Hide()
  Hooks.keyFrame = f
  return f
end

-- Once per session, if no key is bound. (Bindings persist even though the beta may drop SavedVariables.)
-- Combat started: stop capturing keys so they reach the action bars.
function Hooks.OnCombat()
  local f = Hooks.keyFrame
  if f and f.capturing and f.idle then f.idle() end
end

function Hooks.MaybeOnboard()
  if Hooks.CurrentKey() or S().onboarded or Hooks.onboardShown then return end
  Hooks.onboardShown = true
  Hooks.KeyPrompt():Show()
end

-- Setup ----------------------------------------------------------------------------------------------------------------

function Hooks.Init()
  Hooks.RefreshQuests()
  Hooks.RefreshBags()
  -- Everything of ours on the game's windows is made here, at login, never as one opens (Capture.MakeButtons).
  local gossip = ns.GossipVoice and ns.GossipVoice.Init
  local capture = ns.Capture and ns.Capture.MakeButtons
  -- Each on its own: one the game broke is kept for /lore errors (Errors.lua) and the others still go in.
  for _, fn in ipairs({ Hooks.Tooltips, Hooks.QuestFrames, Hooks.BookFrame, Hooks.ChatLinks, gossip, capture }) do
    if fn then ns.Guard(fn) end
  end
end

-- Addon compartment (the minimap's add-on menu), declared in the .toc.
function LoreForever_OnAddonCompartmentClick()
  LoreForever_Toggle()
end
