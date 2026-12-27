-- Wiring: events, slash commands, key binding, minimap button, zone and dungeon nudges.

local addonName, ns = ...
local L = ns.L

-- Key binding names; set again at login once the language pack has loaded.
local function setBindingNames()
  BINDING_HEADER_LOREFOREVER = "Lore Forever"
  BINDING_NAME_LOREFOREVER_TOGGLE = L["Toggle Lore Forever panel"]
  BINDING_NAME_LOREFOREVER_NARRATE = L["Hear this next (what you hover or target, or where you are)"]
  BINDING_NAME_LOREFOREVER_PLAYLIST = L["Play/pause narration playlist"]
  BINDING_NAME_LOREFOREVER_PLAYLIST_NEXT = L["Next narration"]
  BINDING_NAME_LOREFOREVER_STOP = L["Stop narration"]
  BINDING_NAME_LOREFOREVER_CLEARWAITING = L["Clear waiting narration (keeps what you added)"]
  BINDING_NAME_LOREFOREVER_PICTURE = L["Take a journey picture"]
  BINDING_NAME_LOREFOREVER_ASKWILLO = L["Ask %s (hold: live game info shows meanwhile)"]:format(ns.COMPANION_NAME)
  BINDING_NAME_LOREFOREVER_ASKTARGET = L["Ask who you're targeting (hold: live game info shows meanwhile)"]
  BINDING_NAME_LOREFOREVER_SKY = L["Show %s's sky"]:format(ns.COMPANION_NAME)
end
setBindingNames()

local T = ns.Theme
local GOLD = T.code.gold
-- Goes through the site's /discord redirect, which counts clicks per source and can swap the invite.
local DISCORD_URL = "loreforeverwow.com/discord?src=addon"
local PREFIX = GOLD .. "Lore Forever:|r "
local function say(msg) DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. msg) end
local function S() return LoreForeverDB.settings end

-- The lore itself (Data\Data.xml, loaded ahead of all the code) is missing when an install or update stopped partway.
-- Nothing works without it, so the add-on says so plainly at login and whenever it's called on, and otherwise stays out
-- of the way, instead of a Lua error at login and at every zone (a player's 0.21.0 report, 10/18).
local function dataMissing()
  local db = ns.DB
  -- (Index.lua alone, every zone file missing: no entries, and "0 lore entries ready" would be all it said.)
  return not (type(db) == "table" and type(db.entries) == "table" and type(db.zones) == "table"
    and next(db.entries) ~= nil)
end
local function sayDataMissing()
  say(L["some of Lore Forever's files are missing, so its lore couldn't load. This usually means an update didn't finish. Reinstall Lore Forever from CurseForge or loreforeverwow.com, then type /reload."])
end

-- The entry for the NPC under the mouse, read when the key is pressed (not from when its tooltip was built, which
-- can be long before, or never with tooltip lore turned off). With no one there: the item whose tooltip shows, when it
-- has a story of its own (Hooks.ItemKey).
local function hoverKey()
  local name = ns.Context.NPCName("mouseover")
  local key = name and ns.engine and ns.engine:KeyForName(name)
  if key and ns.DB.entries[key] then return key end
  local tip = _G.GameTooltip
  if tip and tip.IsShown and tip:IsShown() and tip.GetItem then
    local ok, item = pcall(tip.GetItem, tip)
    if ok then return ns.Hooks.ItemKey(item) end
  end
  return nil
end

-- The key binding and the panel toggle. Pressing the key while hovering an NPC with lore opens that NPC's entry;
-- when the conversation is already on that NPC, the key just opens or closes the panel (no second copy of their lore).
-- Opening the panel with a boss or anyone in particular targeted also opens their story (UI.OpenTarget), so
-- "target them, click the book" works; the click itself still only opens the panel.
function LoreForever_Toggle()
  local UI = ns.UI
  if ns.dataMissing then return sayDataMissing() end
  if not UI.frame then return end
  local key = hoverKey()
  if key and UI.engine.lastKey ~= key then return UI.Open(key, nil, "hover") end
  if not UI.frame:IsShown() and UI.OpenTarget() then return end
  UI.Toggle()
end

-- Play/pause for the key binding and Shift-click (Mike, 2026-10-09: "simply play and pause and play again"): stop
-- whatever plays; otherwise pick up what you stopped (UI.ResumeStopped), else play the playlist. Only with nothing
-- stopped and nothing queued does it queue and play everything narrated where you are; with none, it says how to fill
-- the playlist.
local function playlistPlayPause()
  local UI = ns.UI
  if not UI.frame then return end
  if UI.IsBusy() then return UI.StopAll(true) end
  if UI.ResumeStopped() then return end
  if not UI.PlaylistToggle() and UI.QueueHere() == 0 then
    say(L["nothing here is narrated, and your playlist is empty. Shift-click any page in Found to add it."])
  end
end

function LoreForever_PlaylistToggle()
  playlistPlayPause()
end

-- Next: what plays now ends for good (Earlier keeps it) and the list goes on, whatever started it (LOR-1388).
function LoreForever_PlaylistNext()
  if ns.UI.frame and not ns.UI.SkipCurrent() then
    say(L["your playlist is empty. Shift-click any page in Found to add it."])
  end
end

-- Stop: what plays pauses where it is, and the list with it; Play carries on (LOR-1388).
function LoreForever_Stop()
  if ns.UI.frame then ns.UI.StopAll(true) end
end

-- Clear waiting: every waiting line that came by itself goes; what you added stays (LOR-1388).
function LoreForever_ClearWaiting()
  if not ns.UI.frame then return end
  local n = ns.UI.ClearWaiting()
  say(n > 0 and string.format(n == 1 and L["%d waiting narration cleared."] or L["%d waiting narrations cleared."], n)
    or L["nothing was waiting."])
end

-- The journey picture key (and /lore picture): a screenshot without the interface, kept as a moment of your journey
-- for the picture book (Journey.TakePicture).
function LoreForever_Picture()
  ns.Journey.TakePicture()
end

-- The narration key: the NPC (or item) you're hovering if it has lore, else the one you've targeted (LOR-180: a
-- player wanted to select an NPC and press one key, not open the panel and click Play), otherwise the place you're in.
-- Pressing it again while it plays stops it. While anything else plays it never cuts in: this goes next in the queue
-- (UI.PlayNext). With nothing playing it plays now, and a paused queue keeps its place. With the panel open the story
-- also appears in the chat; closed, a chat line says what's playing, or that it isn't narrated (only recordings play:
-- the rest stays as text).
function LoreForever_Narrate()
  local UI = ns.UI
  if not UI.frame then return end
  UI.ctx = ns.Context.Snapshot()
  local key = hoverKey()
  if not key then
    local name = ns.Context.NPCName("target")
    key = name and ns.engine:KeyForName(name)
    if not ns.DB.entries[key or ""] then key = nil end
  end
  local target = (key and UI.EntryTarget(key)) or UI.ZoneTarget()
  if not target then return say(L["there's no narration for this place yet."]) end
  if UI.speaking and (UI.playingId == target.id or UI.IsPlayingTarget(target)) then return UI.StopAll(true) end
  local name = ns.DB.entries[target.key].n
  if UI.IsBusy() or UI.pl.state == "waiting" then
    if not UI.PlayNext(target.key) then say(string.format(L["%s isn't narrated yet."], name)) end
  elseif UI.frame:IsShown() then
    UI.PlayEntry(target.key, string.format(L["Tell me the story of %s"], name))
  else
    UI.ListenTo(target)
    if UI.speaking then
      local k = ns.Hooks.CurrentKey("narrate")
      local link = ns.Hooks.Link(L["Read along"], "entry", target.key)
      -- (once it's over the line says so: LOR-1568. On while it plays or waits paused, its pieces included.)
      local id = target.id
      local line = k and string.format(L["now playing: %s. %s (%s again to stop)"], name, link, k)
        or string.format(L["now playing: %s. %s"], name, link)
      ns.Voice.SayNowPlaying(PREFIX .. line, PREFIX .. string.format(L["played: %s. %s"], name, link), function()
        return (UI.speaking and UI.playingId == id) or (UI.resumeTarget ~= nil and UI.resumeTarget.id == id)
      end)
    else
      say(string.format(L["%s isn't narrated yet."], name))
    end
  end
end

-- Registering an event the client doesn't know throws on the Forever beta, so guard each one.
local events = CreateFrame("Frame")
local function listen(name)
  local ok = pcall(events.RegisterEvent, events, name)
  if not ok and ns.debug then say("event not available: " .. name) end
end

-- Key bindings: WoW loads the player's saved bindings after login. A key bound before that can be undone, and
-- SaveBindings then saves the wrong set: on a new character it made a character-only set holding just Lore
-- Forever's keys, so the player's own keys stopped working there (Mike, 10/12). So the add-on binds only once
-- they're in: at the first UPDATE_BINDINGS, or 5 s after entering the world if the client never sends one. Even then
-- the offered keys (Ask Willo, the picture key) are never saved: on a character WoW hadn't loaded yet, a save still
-- wrote a set with nothing but our two keys, no movement and no camera (Mike's Húrin, 10/13). A binding set without
-- saving lasts the session, and the offers run at every login, so the key is simply offered again.
local OUR_ACTIONS = { LOREFOREVER_ASKWILLO = true, LOREFOREVER_ASKTARGET = true, LOREFOREVER_PICTURE = true }

-- Whether the player's bindings are really in: a set without even Move Forward isn't one anybody plays with.
function ns.BindingsLoaded()
  return type(GetBindingKey) == "function" and GetBindingKey("MOVEFORWARD") ~= nil
end

-- {action = "key1|key2"} for the bindings loaded now.
local function bindingSnapshot()
  local out = {}
  for i = 1, (GetNumBindings() or 0) do
    local action, _, k1, k2 = GetBinding(i)
    if action and action ~= "" and (k1 or k2) then out[action] = (k1 or "") .. "|" .. (k2 or "") end
  end
  return out
end

-- Before the fix above, the add-on's early SaveBindings could put a new character on a character-only key set
-- holding nothing but Lore Forever's keys (Mike's Valerius, 10/12), so the player's account keys stopped applying
-- there. Such a set is put back on the account's keys, once per character; a character set with anything else in
-- it (a key moved or cleared) is the player's own and stays as it is.
-- A character set with nothing in it but our own keys (the 10/13 kind, Mike's Húrin: no movement, no camera, every
-- modified click NONE) goes back to the account's keys at every login, a while after the bindings load so a set WoW
-- is still loading isn't mistaken for one. Only that set: a character set with any key of the player's in it is
-- theirs and stays, Move Forward or not (a mouse mover's, or one with W cleared, was reset at every login until the
-- add-on debt review caught it, 11/13).
local function onlyOurKeys()
  for action in pairs(bindingSnapshot()) do
    if not OUR_ACTIONS[action] and action ~= "NONE" then return false end
  end
  return true
end

local function repairCharacterSet()
  if type(GetCurrentBindingSet) ~= "function" or type(LoadBindings) ~= "function" or type(SaveBindings) ~= "function"
      or type(GetNumBindings) ~= "function" or type(GetBinding) ~= "function" then return end
  if InCombatLockdown() then
    if C_Timer and C_Timer.After then C_Timer.After(10, function() pcall(repairCharacterSet) end) end
    return
  end
  if GetCurrentBindingSet() == 2 and onlyOurKeys() then
    LoadBindings(1)                                                -- ACCOUNT_BINDINGS
    SaveBindings(1)
    return
  end
  LoreForeverDB.bindingRepair = LoreForeverDB.bindingRepair or {}
  local J = ns.Journey
  local who = (J and J.CharKey and J.CharKey())
    or ((UnitName("player") or "?") .. "-" .. ((J and J.Realm and J.Realm()) or (GetRealmName and GetRealmName()) or "?"))
  if LoreForeverDB.bindingRepair[who] then return end
  LoreForeverDB.bindingRepair[who] = true
  if GetCurrentBindingSet() ~= 2 then return end                  -- CHARACTER_BINDINGS: only those need a look
  local mine = bindingSnapshot()
  LoadBindings(0)                                                  -- DEFAULT_BINDINGS, to compare with
  local defaults = bindingSnapshot()
  local ourKeys = {}
  for action in pairs(OUR_ACTIONS) do
    for key in (mine[action] or ""):gmatch("[^|]+") do ourKeys[key] = true end
  end
  local onlyOurs = true
  for action, keys in pairs(mine) do
    if not OUR_ACTIONS[action] and keys ~= defaults[action] then onlyOurs = false end
  end
  for action, keys in pairs(defaults) do
    if not OUR_ACTIONS[action] and mine[action] ~= keys then
      for key in keys:gmatch("[^|]+") do                            -- a default key our binding took over is ours too
        if not ourKeys[key] and not (mine[action] or ""):find(key, 1, true) then onlyOurs = false end
      end
    end
  end
  if onlyOurs then
    LoadBindings(1)                                                -- ACCOUNT_BINDINGS
    SaveBindings(1)
  else
    LoadBindings(2)                                                -- theirs: back as it was
  end
end

local function bindingsReady()
  if ns.BindingsReady then return end
  ns.BindingsReady = true
  if C_Timer and C_Timer.After then C_Timer.After(10, function() pcall(repairCharacterSet) end)
  else pcall(repairCharacterSet) end
  if ns.Journey and ns.Journey.OfferPictureKeyHint then pcall(ns.Journey.OfferPictureKeyHint) end
  if ns.Strip and ns.Strip.OfferAskKey then pcall(ns.Strip.OfferAskKey) end
end

local nudged = {}
local function arrive()
  local zone = GetRealZoneText and GetRealZoneText()
  if not zone or zone == "" then return end
  local zk = ns.engine:ZoneKey(zone)
  local e = zk and ns.Engine.Readable(ns.DB, "zone:" .. zk)
  ns.Log.Visit(zone, UnitLevel and UnitLevel("player"), e ~= nil)
  ns.Voice.OnZone(zk)   -- its places and people are in a lands pack you don't have: say so, once
  ns.Voice.OnArrive()   -- play its narration, the first time you're here
  if not e or nudged[zone] then return end
  local z = ns.DB.zones[zk]
  local inInstance = IsInInstance and IsInInstance()
  -- Its story about to play by itself says so in a line of its own ("now playing", with Stop): one line, not two
  -- within seconds (LOR-789). A dungeon's primer still shows.
  local coming = ns.Voice.ArrivalComing("zone:" .. zk)
  if coming and not (z and z.t == "dungeon" and inInstance) then return end
  nudged[zone] = true
  local listen = not coming and ns.Voice.HasAudio("zone:" .. zk)
    and (" " .. ns.Hooks.Link(L["Listen"], "listen", "zone:" .. zk)) or ""
  if z and z.t == "dungeon" and inInstance then
    if S().dungeonPrimer then
      say(string.format(L["Entering %s. %s"], z.n, ns.Hooks.Link(L["Dungeon primer"], "primer", zk)) .. listen)
    end
  elseif S().zoneNudge then
    local fi = ns.Engine.RankedFaq(e, ns.engine.race)[1]   -- the most obvious question about the place
    local f = fi and e.faq[fi]
    say(string.format(L["You've entered %s."], zone)
      .. (f and (" " .. ns.Hooks.Link(f.q, "faq", "zone:" .. zk, fi)) or "") .. listen)
  end
end

-- A tip at login for features players ask for without knowing they exist (LOR-41): one per login, each shown once,
-- until they run out. Options › Tips at login turns them off. The first login after an update says what's new instead
-- (WhatsNew.lua), so it's still one line.
local function loginTip()
  if not S().tips then return end
  if ns.WhatsNew.LoginLine(say) then return end
  local key = ns.Hooks.CurrentKey()
  local tips = {
    key and string.format(L["Tip: hover over an NPC and press %s to read their story."], GOLD .. key .. "|r")
      or L["Tip: hover over an NPC and press your Lore Forever key (/lore key) to read their story."],
    L["Tip: entering a dungeon links its primer: who you'll face and why it matters. /lore primer brings it back."],
    L["Tip: the lore lines on NPC and item tooltips can be turned off in /lore options."],
    L["Tip: Found holds every page of your chronicle; Shift-click its pages to build a playlist."],
    L["Tip: /lore journey shows your road so far: the places you've seen, the people you've met and the quests you've done."],
  }
  local i = (tonumber(S().tipNext) or 1)
  if i > #tips then return end
  S().tipNext = i + 1
  say(tips[i])
end

-- Another add-on can claim /lore too (Chronicle does, since its 1.0.0 betas). The chat then sends /lore to only one
-- of them, whichever its command list happens to hold first, so /lf and /loreforever stay ours alone. The first login
-- with such an add-on says in chat which command opens which, once per add-on.
local OWN_COMMANDS = { "/lf", "/loreforever" }

-- A SlashCmdList entry's commands in lower case: SLASH_<key>1, 2, ... up to the first missing one, as the chat reads them.
local function slashCommands(key)
  local out, i = {}, 1
  while type(_G["SLASH_" .. key .. i]) == "string" do
    out[#out + 1] = _G["SLASH_" .. key .. i]:lower()
    i = i + 1
  end
  return out
end

-- The title of the loaded add-on whose folder or title is a SlashCmdList key (CHRONICLE: "Chronicle"), if any.
local function addOnTitle(key)
  local C = _G.C_AddOns
  local count = (C and C.GetNumAddOns) or _G.GetNumAddOns
  local info = (C and C.GetAddOnInfo) or _G.GetAddOnInfo
  local loaded = (C and C.IsAddOnLoaded) or _G.IsAddOnLoaded
  if not (count and info and loaded) then return nil end
  local function bare(s) return (s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
  local function letters(s) return (s:upper():gsub("[^%w]", "")) end
  local want = letters(key)
  local okN, n = pcall(count)
  for i = 1, (okN and n) or 0 do
    local ok, name, title = pcall(info, i)
    if ok and type(name) == "string" then
      title = bare(type(title) == "string" and title ~= "" and title or name)
      local okL, isLoaded = pcall(loaded, name)
      if okL and isLoaded and (letters(name) == want or letters(title) == want) then return title end
    end
  end
end

local function checkSlashRivals()
  local ours, taken, rivals = {}, {}, {}
  for _, c in ipairs(slashCommands("LOREFOREVER")) do ours[c] = true end
  for key in pairs(SlashCmdList) do
    if type(key) == "string" and key ~= "LOREFOREVER" then
      local cmds = slashCommands(key)
      for _, c in ipairs(cmds) do
        taken[c] = true
        if c == "/lore" then rivals[#rivals + 1] = { key = key, cmds = cmds } end
      end
    end
  end
  if #rivals == 0 then return end
  local own
  for _, c in ipairs(OWN_COMMANDS) do
    if not own and not taken[c] then own = c end
  end
  own = own or OWN_COMMANDS[#OWN_COMMANDS]
  local s = S()
  local told = type(s.slashRivals) == "table" and s.slashRivals or {}
  for _, r in ipairs(rivals) do
    if not told[r.key] then
      told[r.key] = true
      s.slashRivals = told
      local title, theirs = addOnTitle(r.key), nil
      for _, c in ipairs(r.cmds) do
        if not theirs and c ~= "/lore" and not ours[c] then theirs = c end
      end
      if theirs then
        say(string.format(L["%s also uses /lore, so /lore reaches only one of the two. Type %s for Lore Forever and %s for %s."],
          title or L["Another add-on"], own, theirs, title or L["the other one"]))
      else
        say(string.format(L["%s also uses /lore, so /lore reaches only one of the two. Type %s for Lore Forever."],
          title or L["Another add-on"], own))
      end
    end
  end
end

local refreshPending = false
local function refreshSoon()
  if refreshPending then return end
  refreshPending = true
  C_Timer.After(0.5, function()
    refreshPending = false
    ns.UI.Refresh()
  end)
end

-- Minimal JSON for /lore export (copy context out for bug reports or live-mode testing).
local function toJSON(v)
  local t = type(v)
  if t == "table" then
    if #v > 0 or next(v) == nil then
      local parts = {}
      for _, x in ipairs(v) do parts[#parts + 1] = toJSON(x) end
      return "[" .. table.concat(parts, ",") .. "]"
    end
    local parts = {}
    for k, x in pairs(v) do parts[#parts + 1] = string.format("%q:%s", tostring(k), toJSON(x)) end
    return "{" .. table.concat(parts, ",") .. "}"
  elseif t == "string" then
    return string.format("%q", v):gsub("\\\n", "\\n")
  elseif t == "number" or t == "boolean" then
    return tostring(v)
  end
  return "null"
end

local function showExport(text)
  if not LoreForeverExport then
    local f = T.Window("LoreForeverExport", UIParent, "Lore Forever")
    f:SetSize(520, 320)
    f:SetFrameStrata("DIALOG")
    T.Movable(f, "export")
    table.insert(UISpecialFrames, "LoreForeverExport")
    local sf = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
    sf:SetPoint("TOPLEFT", 12, -30)
    sf:SetPoint("BOTTOMRIGHT", -32, 12)
    local eb = CreateFrame("EditBox", nil, sf)
    eb:SetMultiLine(true)
    T.SetChatFont(eb)
    eb:SetWidth(460)
    eb:SetAutoFocus(true)
    eb:SetScript("OnEscapePressed", function() f:Hide() end)
    sf:SetScrollChild(eb)
    f.eb = eb
  end
  LoreForeverExport.eb:SetText(text)
  LoreForeverExport.eb:HighlightText()
  LoreForeverExport:Show()
end

-- Clicks on the minimap button (Mike, 2026-09-30): each click always does the same thing. Plain clicks
-- open things, Shift-clicks are the playlist. Ctrl-left-click takes a picture when picture shortcuts are enabled.
--   click              open/close Lore Forever
--   right-click        open/close Options
--   shift-click        play/pause: stop whatever plays (a playlist keeps its place), else pick up what you stopped,
--                      else play the playlist, or with an empty playlist everything narrated where you are
--   shift-right-click  next narration in the playlist
--   ctrl-right-click   with Live game info on: keep Willo's sky up, or hide it (LOR-1126)
--   middle-click / alt-click   mute or unmute all narration (LOR-1846)
local function buttonClick(button)
  local UI = ns.UI
  if button == "MiddleButton" or ((button == "LeftButton" or button == "RightButton") and IsAltKeyDown and IsAltKeyDown()) then
    local muted = ns.Voice.SetMuted(not ns.Voice.IsMuted())
    say(muted and L["Narration muted. Middle-click or Alt-click the minimap button to unmute."]
      or L["Narration unmuted."])
    return
  end
  if button == "RightButton" and IsControlKeyDown and IsControlKeyDown() and ns.Strip.On() then
    return ns.Strip.ToggleSky()
  end
  if button == "LeftButton" and IsControlKeyDown and IsControlKeyDown() and ns.Journey.PictureShortcutsOn() then
    return LoreForever_Picture()
  end
  if IsShiftKeyDown and IsShiftKeyDown() then
    if not UI.frame then return end
    if button == "RightButton" then return UI.PlaylistNext() end
    return playlistPlayPause()
  end
  if button == "RightButton" then
    return ns.Options.Toggle()
  end
  LoreForever_Toggle()
end

-- The tooltip: what's playing (or where the playlist stopped), then the same four clicks every time.
local function buttonTooltip(self, anchor)
  local UI = ns.UI
  local pl, busy = UI.pl, UI.IsBusy()
  local n, cur = #pl.items, pl.items[pl.pos]
  GameTooltip:SetOwner(self, anchor)
  GameTooltip:AddLine("Lore Forever")
  if ns.WhatsNew.Pending("card") then
    T.Tip(string.format(L["New in %s: open Lore Forever to see what's new."], ns.WhatsNew.Version()), "tipLive")
  end
  local pages = ns.newPages or 0
  if pages > 0 then
    T.Tip(string.format(pages == 1 and L["%d new page in your chronicle: open Found to read it."]
      or L["%d new pages in your chronicle: open Found to read them."], pages), "tipLive", true)
  end
  local newer = ns.Updates.TooltipLine()
  if newer then T.Tip(newer, "gold") end
  -- A row with no name still says something (LOR-1511: one made the tooltip error on every hover in the sim).
  local function named(it)
    local t = it and type(it.label)
    return (t == "string" or t == "number") and it.label or L["narration"]
  end
  if busy then
    local ours = pl.state == "playing" and cur
    T.Tip(ours and string.format(L["Now playing: %s (%d of %d)"], named(cur), pl.pos, n)
      or string.format(L["Now playing: %s"], UI.playingLabel or L["narration"]), "tipLive")
    local nxt = ours and pl.items[pl.pos + 1]
    if nxt then T.Tip(string.format(L["Up next: %s"], named(nxt)), "tipDim") end
  elseif cur then
    T.Tip(string.format(L["Playlist stopped at: %s (%d of %d)"], named(cur), pl.pos, n), "gold")
  end
  local key = ns.Hooks.CurrentKey()
  T.Tip(key and string.format(L["Click to open (or press %s). Right-click for options."], key)
    or L["Click to open. Right-click for options."], "tipText")
  if ns.Voice.IsMuted and ns.Voice.IsMuted() then T.Tip(L["Narration is muted."], "gold") end
  if ns.Voice.OnDemand() then T.Tip(L["Narration plays only when you press Play."], "tipDim") end
  T.Tip(L["Shift-click: play/pause your playlist"], "tipText")
  T.Tip(L["Shift-right-click: next narration"], "tipText")
  T.Tip(L["Middle-click or Alt-click: mute/unmute narration"], "tipText")
  if ns.Journey.PictureShortcutsOn() then
    T.Tip(L["Ctrl-click: take a journey picture"], "tipText")
  end
  if ns.Strip.On() then
    T.Tip((ns.Strip.Always() and L["Ctrl-right-click: hide %s's sky"] or L["Ctrl-right-click: keep %s's sky up"])
      :format(ns.COMPANION_NAME), "tipText")
  end
  if n == 0 and not busy and not UI.HasStopped() then
    T.Tip(L["Your playlist is empty: Shift-click plays everything narrated here."], "tipDim", true)
  end
  T.Tip(L["Drag to move."], "tipDim")
  GameTooltip:Show()
end

-- The "something is playing" look: the minimap button's ring glows gold (a bright copy of the ring, laid over it),
-- pulsing. Gold: everything live (the palette of 11/3).
local function addPlayingIndicator(b)
  local glow = b:CreateTexture(nil, "OVERLAY", nil, 1)
  glow:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
  if glow.SetDesaturated then glow:SetDesaturated(true) end
  glow:SetVertexColor(T.rgba(T.color.playing))
  glow:SetSize(53, 53)
  glow:SetPoint("TOPLEFT")
  glow:Hide()
  local pulse = glow.CreateAnimationGroup and glow:CreateAnimationGroup()
  if pulse then
    pulse:SetLooping("BOUNCE")
    local a = pulse:CreateAnimation("Alpha")
    if a then
      a:SetFromAlpha(1)
      a:SetToAlpha(0.3)
      a:SetDuration(0.8)
    end
  end
  b.glow, b.pulse = glow, pulse
  -- New pages in your chronicle: the ring glows a steady gold under the playing pulse (ns.SetButtonNew).
  local fresh = b:CreateTexture(nil, "OVERLAY")
  fresh:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
  if fresh.SetDesaturated then fresh:SetDesaturated(true) end
  fresh:SetVertexColor(T.rgba(T.color.tipLive))
  fresh:SetSize(53, 53)
  fresh:SetPoint("TOPLEFT")
  fresh:Hide()
  b.fresh = fresh
  b:SetScript("OnClick", function(self, button)
    buttonClick(button)
    -- Right after Ctrl-right-click or mute toggle the tooltip says what the next click does.
    if (button == "RightButton" or button == "MiddleButton" or (IsAltKeyDown and IsAltKeyDown()))
        and GameTooltip.IsOwned and GameTooltip:IsOwned(self) then
      buttonTooltip(self, "ANCHOR_LEFT")
    end
  end)
end

-- How many pages are new (Book.UpdateBadge): the minimap book glows while any are.
function ns.SetButtonNew(n)
  ns.newPages = n
  local b = _G.LoreForeverMinimapButton
  if b and b.fresh then b.fresh:SetShown((n or 0) > 0) end
end

-- Called whenever global narration mute changes (Voice.SetMuted) or at minimap button init.
function ns.SetButtonMuted(muted)
  local b = _G.LoreForeverMinimapButton
  if b and b.icon and b.icon.SetDesaturated then
    b.icon:SetDesaturated(muted and true or false)
  end
  if b and GameTooltip and GameTooltip.IsOwned and GameTooltip:IsOwned(b) then
    b:GetScript("OnEnter")(b)
  end
end

-- Called whenever playback or the playlist changes (UI.UpdateNowPlaying), whatever caused it. An open tooltip is
-- rebuilt so it never shows a stale "Now playing".
function ns.SetButtonsPlaying(on)
  local b = _G.LoreForeverMinimapButton
  if b and b.glow then
    if b.playing ~= on then
      b.playing = on
      b.glow:SetShown(on)
      if b.pulse then if on then b.pulse:Play() else b.pulse:Stop() end end
    end
    if GameTooltip.IsOwned and GameTooltip:IsOwned(b) then b:GetScript("OnEnter")(b) end
  end
end

-- Which quarters of the minimap are round, per GetMinimapShape() (LibDBIcon's table): quarter 1 is bottom right,
-- 2 bottom left, 3 top right, 4 top left.
local MINIMAP_SHAPES = {
  ["ROUND"] = { true, true, true, true },
  ["SQUARE"] = { false, false, false, false },
  ["CORNER-TOPLEFT"] = { false, false, false, true },
  ["CORNER-TOPRIGHT"] = { false, false, true, false },
  ["CORNER-BOTTOMLEFT"] = { false, true, false, false },
  ["CORNER-BOTTOMRIGHT"] = { true, false, false, false },
  ["SIDE-LEFT"] = { false, true, false, true },
  ["SIDE-RIGHT"] = { true, false, true, false },
  ["SIDE-TOP"] = { false, false, true, true },
  ["SIDE-BOTTOM"] = { true, true, false, false },
  ["TRICORNER-TOPLEFT"] = { false, true, true, true },
  ["TRICORNER-TOPRIGHT"] = { true, false, true, true },
  ["TRICORNER-BOTTOMLEFT"] = { true, true, false, true },
  ["TRICORNER-BOTTOMRIGHT"] = { true, true, true, false },
}

function ns.MinimapButton()
  if not Minimap then return end
  local b = LoreForeverMinimapButton
  if b then
    if b.place then b.place() end   -- the angle may have changed (UI.ResetWindows)
    return b:SetShown(S().minimap)
  end
  if not S().minimap then return end
  -- Laid out like every other add-on's minimap button (LibDBIcon's Classic layout), so it sits on the ring with the
  -- rest: a 31px button, the tracking ring at its top left, a dark disc and a 17px icon inside it.
  b = CreateFrame("Button", "LoreForeverMinimapButton", Minimap)
  b:SetSize(31, 31)
  b:SetFrameStrata("MEDIUM")
  b:SetFrameLevel(8)
  local disc = b:CreateTexture(nil, "BACKGROUND")
  disc:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
  disc:SetSize(20, 20)
  disc:SetPoint("TOPLEFT", 7, -5)
  local icon = b:CreateTexture(nil, "ARTWORK")
  icon:SetTexture("Interface\\Icons\\INV_Misc_Book_09")
  icon:SetSize(17, 17)
  icon:SetPoint("TOPLEFT", 7, -6)
  b.icon = icon
  -- Trim the icon's square edge; pressed, it shows whole (a slight push).
  local function crop(down)
    local d = down and 0 or 0.05
    icon:SetTexCoord(d, 1 - d, d, 1 - d)
  end
  crop(false)
  local border = b:CreateTexture(nil, "OVERLAY")
  border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
  border:SetSize(53, 53)
  border:SetPoint("TOPLEFT")
  b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
  -- On the ring: half the minimap's size out from its centre, plus 5. Square minimaps (GetMinimapShape, set by
  -- minimap add-ons) keep it on their edge instead.
  local function place()
    local a = math.rad(S().minimapAngle or 200)
    local x, y = math.cos(a), math.sin(a)
    local q = 1 + (x < 0 and 1 or 0) + (y > 0 and 2 or 0)
    local shape = MINIMAP_SHAPES[(GetMinimapShape and GetMinimapShape()) or "ROUND"] or MINIMAP_SHAPES.ROUND
    local w = (tonumber((Minimap:GetWidth())) or 140) / 2 + 5
    local h = (tonumber((Minimap:GetHeight())) or 140) / 2 + 5
    if shape[q] then
      x, y = x * w, y * h
    else
      -- Intersect the saved angle's ray with the rectangle's edge. Subtracting from a
      -- diagonal radius pulled corner positions inside the map, especially on rectangular maps.
      local edge = math.max(math.abs(x) / w, math.abs(y) / h)
      x, y = x / edge, y / edge
    end
    b:ClearAllPoints()
    b:SetPoint("CENTER", Minimap, "CENTER", x, y)
  end
  place()
  b.place = place
  if Minimap.HookScript then Minimap:HookScript("OnSizeChanged", place) end
  b:RegisterForDrag("LeftButton")
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp", "MiddleButtonUp")
  b:SetScript("OnMouseDown", function() crop(true) end)
  b:SetScript("OnMouseUp", function() crop(false) end)
  -- Drag it around the ring (the angle is saved per character), e.g. off another add-on's button.
  b:SetScript("OnDragStart", function(self)
    if self.LockHighlight then self:LockHighlight() end
    self:SetScript("OnUpdate", function()
      local mx, my = Minimap:GetCenter()
      local cx, cy = GetCursorPosition()
      local s = Minimap:GetEffectiveScale()
      S().minimapAngle = math.deg(math.atan2(cy / s - my, cx / s - mx)) % 360
      place()
    end)
  end)
  b:SetScript("OnDragStop", function(self)
    self:SetScript("OnUpdate", nil)
    if self.UnlockHighlight then self:UnlockHighlight() end
    crop(false)
  end)
  addPlayingIndicator(b)
  b:SetScript("OnEnter", function(self) buttonTooltip(self, "ANCHOR_LEFT") end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  ns.SetButtonsPlaying(ns.UI.IsBusy())
  ns.SetButtonMuted(ns.Voice and ns.Voice.IsMuted and ns.Voice.IsMuted())
  ns.SetButtonNew(ns.newPages)
end

-- The login lines in chat: how to open the panel, the language pack's notes, and the client's language once.
local function welcome()
  local key, n = ns.Hooks.CurrentKey(), ns.DB.count or 0
  -- How to open the panel: the key (or /lore), plus the minimap button if it's showing.
  local k = key and (GOLD .. key .. "|r")
  if S().minimap then
    say(k and string.format(L["%d lore entries ready. Press %s, or click the book on your minimap."], n, k)
      or string.format(L["%d lore entries ready. Type /lore, or click the book on your minimap."], n))
  else
    say(k and string.format(L["%d lore entries ready. Press %s or type /lore."], n, k)
      or string.format(L["%d lore entries ready. Type /lore to open them."], n))
  end
  for _, note in ipairs(ns.lang.notes) do say(note) end
  -- Automatic picked up the client's language (LOR-35): say so once per language, with the way back to English.
  local _, auto = ns.Lang.Wanted()
  if not ns.lang.edition and auto and ns.lang.locale ~= "enUS" and S().langNoted ~= ns.lang.locale then
    S().langNoted = ns.lang.locale
    say(string.format(L["Lore Forever is in %s, your WoW client's language. To pick another language: /lore lang, or Language in /lore options."],
      ns.lang.name or ns.lang.locale))
  end
end

local SVC_INTERACTION_ROLES = {
  Merchant = "merchant",
  Trainer = "trainer",
  Taxi = "taxi",
  Banker = "banker",
  Auctioneer = "auctioneer",
  GuildBanker = "guildbanker",
  Stablemaster = "stable",
  Binder = "binder",
}
local SVC_SHOW_EVENTS = {
  MERCHANT_SHOW = "merchant",
  TRAINER_SHOW = "trainer",
  TAXIMAP_OPENED = "taxi",
  BANKFRAME_OPENED = "banker",
  AUCTION_HOUSE_SHOW = "auctioneer",
  GUILDBANKFRAME_OPENED = "guildbanker",
  STABLE_SHOW = "stable",
  BINDER_CONFIRM = "binder",
}
local SVC_CLOSE_EVENTS = {
  MERCHANT_CLOSED = "merchant",
  TRAINER_CLOSED = "trainer",
  TAXIMAP_CLOSED = "taxi",
  BANKFRAME_CLOSED = "banker",
  AUCTION_HOUSE_CLOSED = "auctioneer",
  GUILDBANKFRAME_CLOSED = "guildbanker",
  STABLE_CLOSED = "stable",
}
local function serviceInteractionRole(kind)
  local E = _G.Enum and _G.Enum.PlayerInteractionType
  if type(E) ~= "table" or kind == nil then return nil end
  for name, role in pairs(SVC_INTERACTION_ROLES) do
    if E[name] ~= nil and E[name] == kind then return role end
  end
  return nil
end

events:SetScript("OnEvent", function(_, event, arg1, ...)
  if ns.dataMissing then return end   -- the lore didn't load: nothing here can work (dataMissing)
  if event == "ADDON_LOADED" and arg1 == addonName then
    ns.Guard(ns.Log.Init)   -- (on its own: an odd save that breaks it still lets the errors below be kept)
    ns.Errors.Init()   -- the Lua errors kept while the add-on loaded go into LoreForeverDB.errors (Errors.lua)
    if type(LoreForeverDB) == "table" then
      LoreForeverDB.addonVersion = ns.Log.Version()   -- which add-on wrote this saved data, for Willo to read
    end
  elseif event == "ADDON_LOADED" and arg1 == "LoreForever_Showcase" then
    -- The developer showcase (LOR-1236: /lfs plays any feature from anywhere, for videos and QA) gets this add-on's
    -- table, and a way to send this frame a game event (its fake arrival). No release has that folder (build-release.sh
    -- zips only the ones it names), so for players this never runs.
    local s = rawget(_G, "LoreForeverShowcase")
    if type(s) == "table" and type(s.Attach) == "function" then
      pcall(s.Attach, ns, function(e, ...) events:GetScript("OnEvent")(events, e, ...) end)
    end
  elseif event == "ADDON_LOADED" and type(arg1) == "string" and arg1:lower():find("^spoken") then
    if ns.UI and ns.UI.frame and ns.Voice and ns.Voice.OnSpokenLoaded then ns.Voice.OnSpokenLoaded() end
  elseif event == "ADDON_ACTION_FORBIDDEN" or event == "ADDON_ACTION_BLOCKED" then
    ns.Errors.OnBlocked(event, arg1, ...)
  elseif event == "PLAYER_LOGIN" then
    ns.Errors.OnLogin()   -- first: a Lua error later in login still gets its chat line
    -- What the player forgot in Willo leaves the add-on's saved history (Willo's add-on is loaded by now; LOR-1496)
    ns.Guard(ns.HistoryArchive.Forget)
    if dataMissing() then
      ns.dataMissing = true
      return sayDataMissing()
    end
    -- Every login step runs on its own (ns.Guard, Errors.lua): one a patch broke is kept for /lore errors and the rest
    -- still run, so a broken Options page still leaves the panel, the minimap book and the update check.
    local Guard = ns.Guard
    local english = ns.DB.search   -- the index the add-on ships: search's while a language pack's own is built
    Guard(ns.Lang.Init)   -- scans packs; the language pack, if any, goes in before the engine indexes the text
    Guard(setBindingNames)
    -- (an edition has entries of its own, which the English index doesn't fit)
    local ok, engine = Guard(ns.Engine.new, ns.DB, not (ns.lang and ns.lang.edition) and english or nil)
    ns.engine = ok and engine or nil
    Guard(ns.Journey.Init)
    Guard(ns.Collection.Init)   -- the pages this character has found (Collection.lua)
    if ns.CloudSync then Guard(ns.CloudSync.Apply) end   -- multi-device cloud progress fold (CloudSync.lua)
    Guard(ns.Slip.Init)   -- the note when you find a new page (Slip.lua)
    Guard(ns.Voice.Init)
    if ns.NpcGreetings then Guard(ns.NpcGreetings.Init) end
    Guard(ns.WhatsNew.Init)   -- the first login of a new version: what's new in it (WhatsNew.lua)
    Guard(ns.Strip.SyncWillo)   -- Willo's newer Live game info choice beats an older one made here (Strip.lua, LOR-676)
    Guard(ns.Strip.HideOnce)    -- whoever kept the sky up goes hidden once, and is told (LOR-1126)
    Guard(ns.UI.Create, ns.engine)
    Guard(ns.Hooks.Init)
    Guard(ns.Options.Create)
    Guard(ns.Strip.Update)   -- live game info for the companion app, when it's on (Strip.lua, LOR-416)
    if C_Timer and C_Timer.After then C_Timer.After(8, ns.Strip.TellHome) end   -- where a kept-up sky went (LOR-688)
    Guard(ns.UI.RestorePlayback)
    Guard(ns.MinimapButton)
    Guard(welcome)
    Guard(checkSlashRivals)
    C_Timer.After(6, ns.Hooks.MaybeOnboard)
    C_Timer.After(12, loginTip)   -- after the key prompt (6 s), once the login chat has settled
    Guard(ns.Log.SessionStart)   -- usage counts: a game session (not a /reload), the level range, voice and settings
    Guard(ns.Updates.Init)   -- a newer version out? Once in chat, after the login tip (Updates.lua)
  elseif event == "UPDATE_BINDINGS" then
    bindingsReady()
  elseif event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
    if event == "PLAYER_ENTERING_WORLD" then
      C_Timer.After(5, bindingsReady)
      ns.Guard(ns.Strip.ScanSkills, true)
      if ns.NpcGreetings and ns.NpcGreetings.ResetState then ns.NpcGreetings.ResetState() end
    end
    C_Timer.After(2, arrive)
    pcall(ns.Voice.ArrivalSoon, 2)   -- (Willo hears an arrival story coming from now, not from arrive's settle: LOR-811)
    C_Timer.After(1, ns.Voice.OnTaxiCheck)
    ns.Guard(ns.Strip.DoorCheck)   -- a dungeon's door: its prep list's Carry in things counted (LOR-1468)
    refreshSoon()
  elseif event == "QUEST_LOG_UPDATE" then
    ns.Hooks.RefreshQuests()
    ns.Hooks.UpdateQuestLogButton()
    refreshSoon()
  elseif event == "SKILL_LINES_CHANGED" then
    ns.Guard(ns.Strip.ScanSkills)
    refreshSoon()
  elseif event == "BAG_UPDATE_DELAYED" then
    ns.Hooks.RefreshBags()
    refreshSoon()
  elseif event == "ZONE_CHANGED" or event == "ZONE_CHANGED_INDOORS" then
    ns.Voice.OnArrive()   -- a new place within the zone
    refreshSoon()
  elseif event == "PLAYER_TARGET_CHANGED" then
    refreshSoon()
  elseif event == "PLAYER_REGEN_DISABLED" then
    ns.Hooks.OnCombat()
    ns.Voice.OnCombatStart()   -- in a group dungeon or raid, what started by itself waits for the next calm
    if ns.NpcGreetings and ns.NpcGreetings.OnCombatStart then ns.NpcGreetings.OnCombatStart() end
  elseif event == "PLAYER_REGEN_ENABLED" then
    ns.Voice.OnCombatEnded()
    ns.Voice.OnCombatOver()
  elseif event == "PLAYER_LOGOUT" then
    ns.UI.SavePlayback()
    ns.UI.restored = nil   -- (that save is the one written: the stop below mustn't overwrite it, UI.UpdateListen)
    if ns.NpcGreetings and ns.NpcGreetings.ResetState then ns.NpcGreetings.ResetState() end
    ns.Voice.Shutdown()   -- /reload also fires PLAYER_LOGOUT; save the position before stopping its sound
    if ns.UI.msgs then ns.UI.Archive() end   -- keep the last chat of the session in History
    ns.Log.SessionEnd()   -- usage counts: minutes in game since this load
  elseif event == "PLAYER_CONTROL_LOST" then
    C_Timer.After(1, ns.Voice.OnTaxiCheck)
  elseif event == "PLAYER_CONTROL_GAINED" then
    C_Timer.After(1, ns.Voice.OnLanded)   -- off a flight: landing is arriving
  elseif event == "QUEST_DETAIL" or event == "QUEST_PROGRESS" or event == "QUEST_COMPLETE" then
    local kind = event == "QUEST_DETAIL" and "detail" or event == "QUEST_PROGRESS" and "progress" or "complete"
    if ns.GossipVoice and ns.GossipVoice.StopIfOtherNpc then ns.GossipVoice.StopIfOtherNpc("npc") end
    ns.Log.QuestText(kind)
    ns.Voice.OnNpcWindow()
    ns.Hooks.UpdateQuestDialogButton()
    local b = ns.Hooks.questDialogButton
    ns.Voice.OnQuestFrame(kind, b and b.key)
    ns.Hooks.UpdateQuestPlayButton()
    if ns.NpcGreetings then ns.NpcGreetings.OnShow("quest") end
  elseif event == "QUEST_FINISHED" then
    -- Also fires between a quest's pages; only a window that stays closed stops its page.
    ns.Voice.OnQuestFinishing()
    if ns.NpcGreetings then ns.NpcGreetings.OnClosing("quest") end
    C_Timer.After(0.2, function()
      ns.Voice.OnNpcWindowClosed()
      if not (_G.QuestFrame and QuestFrame:IsShown()) then
        ns.Voice.OnQuestClosed()
        ns.Hooks.UpdateQuestPlayButton()
        ns.Voice.OnTalkOver()
      else
        ns.Voice.OnQuestStillOpen()
      end
    end)
  elseif event == "GOSSIP_SHOW" then
    if ns.GossipVoice then
      ns.GossipVoice.OnShow()
    else
      ns.Voice.OnNpcWindow()
      ns.Voice.OnOtherVoice("gossip")
    end
    if ns.NpcGreetings then ns.NpcGreetings.OnShow("gossip") end
  elseif event == "QUEST_GREETING" then
    if ns.GossipVoice and ns.GossipVoice.StopIfOtherNpc then ns.GossipVoice.StopIfOtherNpc("npc") end
    ns.Voice.OnNpcWindow()   -- the NPC greets you aloud: a quest page waits for it (LOR-1238)
    ns.Voice.OnOtherVoice("gossip")   -- another add-on reading what they say: what started by itself makes way
    if ns.NpcGreetings then ns.NpcGreetings.OnShow("quest_greeting") end
  elseif event == "GOSSIP_CLOSED" then
    if ns.GossipVoice then ns.GossipVoice.OnClosing() end
    if ns.NpcGreetings then ns.NpcGreetings.OnClosing("gossip") end
    C_Timer.After(0.2, function()
      ns.Voice.OnNpcWindowClosed()
      if ns.GossipVoice and not (_G.GossipFrame and GossipFrame:IsShown()) then
        ns.GossipVoice.OnClosed()
      end
      ns.Voice.OnTalkOver()
    end)
  elseif SVC_SHOW_EVENTS[event] then
    if ns.NpcGreetings then ns.NpcGreetings.OnShow(SVC_SHOW_EVENTS[event]) end
  elseif event == "PLAYER_INTERACTION_MANAGER_FRAME_SHOW" then
    local role = serviceInteractionRole(arg1)
    if ns.NpcGreetings and role then ns.NpcGreetings.OnShow(role) end
  elseif SVC_CLOSE_EVENTS[event] then
    if ns.NpcGreetings then ns.NpcGreetings.OnClosing(SVC_CLOSE_EVENTS[event]) end
  elseif event == "PLAYER_INTERACTION_MANAGER_FRAME_HIDE" then
    local role = serviceInteractionRole(arg1)
    if ns.NpcGreetings and role then ns.NpcGreetings.OnClosing(role) end
  elseif event == "ITEM_TEXT_READY" then
    ns.Voice.ReadBookPage()   -- a book, letter or plaque page is showing
    ns.Hooks.UpdateBookButton()
  elseif event == "ITEM_TEXT_CLOSED" then
    ns.Voice.OnBookClosed()
  elseif event == "CINEMATIC_START" or event == "PLAY_MOVIE" or event == "TALKINGHEAD_REQUESTED" then
    ns.Voice.OnGameTalk()   -- the game's own cutscene or voiced dialog: what started by itself stops
  elseif event == "CINEMATIC_STOP" or event == "STOP_MOVIE" or event == "TALKINGHEAD_CLOSE" then
    C_Timer.After(0.5, ns.Voice.OnGameTalkOver)
  elseif event == "CVAR_UPDATE" then
    ns.Options.OnCVarUpdate()   -- a game setting changed: Options > Voice volume shows the game's Dialog volume again
  end
end)

for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "ZONE_CHANGED", "ZONE_CHANGED_INDOORS",
  "ZONE_CHANGED_NEW_AREA", "QUEST_LOG_UPDATE", "BAG_UPDATE_DELAYED", "SKILL_LINES_CHANGED", "QUEST_DETAIL",
  "QUEST_PROGRESS", "QUEST_COMPLETE", "QUEST_FINISHED", "QUEST_GREETING", "GOSSIP_SHOW", "GOSSIP_CLOSED", "ITEM_TEXT_READY",
  "ITEM_TEXT_CLOSED",
  "MERCHANT_SHOW", "MERCHANT_CLOSED", "TRAINER_SHOW", "TRAINER_CLOSED", "TAXIMAP_OPENED", "TAXIMAP_CLOSED",
  "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "GUILDBANKFRAME_OPENED",
  "GUILDBANKFRAME_CLOSED", "STABLE_SHOW", "STABLE_CLOSED", "BINDER_CONFIRM",
  "PLAYER_INTERACTION_MANAGER_FRAME_SHOW", "PLAYER_INTERACTION_MANAGER_FRAME_HIDE",
  "PLAYER_TARGET_CHANGED", "PLAYER_CONTROL_LOST", "PLAYER_CONTROL_GAINED",
  "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "PLAYER_LOGOUT",
  "CINEMATIC_START", "CINEMATIC_STOP", "PLAY_MOVIE", "STOP_MOVIE", "TALKINGHEAD_REQUESTED", "TALKINGHEAD_CLOSE",
  "CVAR_UPDATE", "ADDON_ACTION_FORBIDDEN", "ADDON_ACTION_BLOCKED", "UPDATE_BINDINGS" }) do
  listen(e)
end

local function toggleSetting(key, label)
  S()[key] = not S()[key]
  say(string.format(S()[key] and L["%s on"] or L["%s off"], label))
end

-- /lore voice: list the narration voices in their order (numbered, unticked ones marked), or put one first by
-- number or name ("default" for the default voice), or "none" for no narration (every voice off).
local function voiceChoices()
  local out = {}
  for _, it in ipairs(ns.Voice.List()) do
    out[#out + 1] = { value = it.key, item = it, why = it.why, rec = it.name and ns.Packs.Get(it.name),
      label = it.label }
  end
  out[#out + 1] = { value = "none", label = L["No narration"] }
  return out
end

local function findVoice(arg, choices)
  local want = arg:lower()
  if want == "default" or want == "auto" then want = "auto" end
  for i, c in ipairs(choices) do
    if tostring(i) == want or c.value:lower() == want or c.label:lower() == want
      or (c.rec and (c.rec.name:lower() == "loreforever_voice_" .. want or c.rec.title:lower():find(want, 1, true))) then
      return c
    end
  end
end

-- "/lore voice <word>" is always the command; longer text that names no voice is a question ("voices of the dead").
local function isVoiceCommand(cmd, arg)
  if cmd == "voice" or cmd == "voices" then return true end
  if not (arg and cmd:match("^voices? ")) then return false end
  return not arg:find("%s") or findVoice(arg, voiceChoices()) ~= nil
end

local function voiceCommand(arg)
  local choices = voiceChoices()
  if not arg or arg == "" then
    say(L["narration voices, first to last (/lore voice <number> puts one first):"])
    for i, c in ipairs(choices) do
      local it, extra = c.item, nil
      if it and it.why then
        extra = it.why
      elseif it and not it.on then
        extra = L["off"]
      elseif it then
        extra = string.format(L["plays %d · has %d"], it.plays, it.have)
      end
      say(string.format("  %d. %s%s", i, c.label, extra and (T.code.faint .. " - " .. extra .. "|r") or ""))
    end
    say(ns.Voice.Status())
    return
  end
  local pick = findVoice(arg, choices)
  if not pick then return say(string.format(L["no voice called \"%s\". Type /lore voice to see the list."], arg)) end
  local ok, why = ns.Voice.SetPack(pick.value)
  if not ok then return say(string.format(L["%s: %s."], pick.label, why)) end
  say(string.format(L["narration voice: %s."], pick.label) .. " " .. ns.Voice.Status())
end

SLASH_LOREFOREVER1 = "/lore"
SLASH_LOREFOREVER2 = "/lf"
SLASH_LOREFOREVER3 = "/loreforever"   -- ours alone, for players whose /lore goes to another add-on (checkSlashRivals)
SlashCmdList.LOREFOREVER = function(msg)
  msg = (msg or ""):match("^%s*(.-)%s*$")
  local cmd = msg:lower()
  if ns.dataMissing and not cmd:match("^errors") then return sayDataMissing() end
  if cmd == "" then
    LoreForever_Toggle()
  elseif cmd == "help" then
    say(L["/lore - open or close the panel (or press your key; press it over an NPC to read about them)"])
    say(L["/lore <question> - ask directly, e.g. /lore why is westfall so poor"])
    say(L["/lore key - choose the key that opens the panel; /lore key narrate - a key that plays narration"])
    if ns.Companion.Installed() then
      say(string.format(L["/lore key willo - an F key or mouse side button to talk to %s (a combination like Ctrl+T: %s's Settings)"],
        ns.COMPANION_NAME, ns.COMPANION_NAME))
    end
    say(L["/lore found - your chronicle: every page you've found, by chapter (/lore library opens it too)"])
    say(L["/lore journey - what your character has done so far; /lore recap - your Journey Recap link; /lore sync - save it now (reloads)"])
    say(L["/lore picture - take a journey picture"])
    say(L["/lore quests - every quest you've completed, by zone; click one to read its quest text again"])
    if ns.Companion.Installed() then
      say(string.format(L["/lore ask <question> - ask %s (the answer appears on your screen)"], ns.COMPANION_NAME))
      say(string.format(L["/lore pins - refresh %s's map pins now"], ns.COMPANION_NAME))
      say(string.format(L["/lore sky - move %s's sky off the minimap; /lore sky reset - put it back"], ns.COMPANION_NAME))
    elseif ns.Companion.OFFER_WILLO then
      say(string.format(L["/lore willo - where to get %s, Lore Forever's free companion app"], ns.COMPANION_NAME))
    end
    if ns.Companion.Installed() or ns.Strip.On() then   -- (on without Willo: the way to turn it off, LOR-541)
      say(string.format(L["/lore live - live game info for %s on/off"], ns.COMPANION_NAME))
    end
    say(L["/lore move - drag the subtitles, notes and sky where you want them; /lore subtitles reset - put the subtitles back"])
    say(L["/lore options - settings (tooltips, hints, flight narration)"])
    say(L["/lore lang - choose the language: English, Deutsch, Español, Français or Português (Automatic follows your WoW client)"])
    say(L["/lore reset - bring back the panel, the floating player, the minimap button and every pop-up (keeps your journey and settings)"])
    say(L["/lore primer - dungeon primer for where you are"])
    say(L["/lore listen - play the last narrated answer (or where you are); /lore narrate - narrate flights on/off"])
    say(L["/lore stop - stop narration (Play carries on); /lore next - skip to the next one; /lore clear - clear what's waiting (keeps what you added)"])
    say(L["/lore autoplay - stories as you find them on/off"])
    say(L["/lore communityvoice [pack|off] - choose or turn off an optional community quest-voice pack"])
    say(L["/lore ondemand - narration only when you press Play on/off"])
    say(L["/lore mute - mute or unmute all narration; /lore mutequest [id] - exclude a quest; /lore unmute [npc] - unmute NPCs"])
    say(L["/lore voice - list narration voices; /lore voice <number or name> - switch (auto: default, none: off)"])
    say(L["/lore report - tell us the last answer was wrong (or click the cross under any answer)"])
    say(L["/lore ctx | export | visits | stats - what Lore Forever sees, for bug reports and playtests"])
    say(L["/lore errors - copy Lore Forever's recent Lua errors for a bug report"])
    say(L["/lore version - which version you have, and whether a newer one is out"])
    say(string.format(L["Questions, requests and bug reports: %s"], DISCORD_URL))
  elseif cmd == "key" or cmd == "key narrate" or cmd == "key willo" then
    ns.Hooks.KeyPrompt(cmd:match("^key (%a+)$") or "toggle"):Show()
  elseif cmd == "found" or cmd == "narrations" or cmd == "library" then
    if not ns.UI.frame:IsShown() then ns.UI.frame:Show() end
    ns.UI.ShowTab("found")
    local total, k = ns.Collection.Counts()
    say(string.format(L["Your chronicle: %d pages found (%d places, %d people, %d items, %d quests, %d of Azeroth)."],
      total, k.places, k.people, k.items, k.quests, k.topics))
  elseif cmd == "journey" then
    if not ns.UI.frame:IsShown() then ns.UI.frame:Show() end
    ns.Journey.Show()
  elseif cmd == "recap" then
    ns.Journey.WebRecap()
  elseif cmd == "quests" or cmd == "completed" then
    if not ns.UI.frame:IsShown() then ns.UI.frame:Show() end
    ns.Journey.SetFilter("done")
    ns.Journey.Show()
  elseif cmd == "sync" then
    ns.Journey.AskSync()
  elseif cmd == "pins" then
    if ns.PinsLive and ns.PinsLive.Sync then ns.PinsLive.Sync(say) end
  elseif cmd == "picture" then
    LoreForever_Picture()
  elseif cmd == "willo" and ns.Companion.OFFER_WILLO then
    ns.Companion.ShowGetWillo()
  elseif cmd == "ask" or cmd:match("^ask%s") then
    -- Willo's once she's installed, the way the panel asks her (UI.AskWillo: through the sky, or the Ctrl+C box with
    -- Live game info off); until then it's an ordinary question.
    local question = msg:match("^%S+%s*(.-)$")
    if ns.Companion.Installed() then
      if question == "" then return ns.Companion.Ask(question) end   -- says how to use it
      ns.UI.AskWillo(question)
    else
      if not ns.UI.frame:IsShown() then ns.UI.frame:Show() end
      if question ~= "" then ns.UI.Ask(question, "slash") end
    end
  elseif isVoiceCommand(cmd, msg:match("^%S+%s+(.-)$")) then
    voiceCommand(msg:match("^%S+%s+(.-)$"))
  elseif cmd == "options" or cmd == "config" or cmd == "settings" then
    ns.Options.Open()
  elseif cmd == "reset" or cmd == "reset windows" then
    ns.UI.ResetWindows()
  elseif cmd == "primer" then
    local zk = ns.engine:ZoneKey(GetRealZoneText and GetRealZoneText())
    local z = zk and ns.DB.zones[zk]
    if z and z.t == "dungeon" then ns.UI.ShowPrimer(zk, "slash") else say(L["you're not in a dungeon I know yet."]) end
  elseif cmd == "listen" then
    -- The newest answer a voice recorded if there is one, otherwise where you are (its story, if it's narrated): only
    -- recordings play. Again while it plays stops it.
    local UI, b = ns.UI, ns.UI.listenButton
    local t = b and b.target
    if not (t and ns.Voice.HasAudio(t.key)) then t = UI.ZoneTarget() end
    if t and UI.IsPlayingTarget(t) then return UI.ListenTo(t) end
    UI.ListenTo(t)
    if not UI.speaking then say(L["there's no narration for this place yet."]) end
  elseif cmd == "stop" then
    LoreForever_Stop()
  elseif cmd == "next" or cmd == "skip" then
    LoreForever_PlaylistNext()
  elseif cmd == "clear" then
    LoreForever_ClearWaiting()
  elseif cmd == "narrate" then
    toggleSetting("narrateFlights", L["flight narration"])
  elseif cmd == "autoplay" then
    say(string.format(ns.Voice.ToggleAutoplay() and L["%s on"] or L["%s off"],
      L["stories as you find them"]))
  elseif cmd == "ondemand" then
    say(ns.Voice.SetOnDemand(not ns.Voice.OnDemand()) and L["Narration plays only when you press Play."]
      or L["Narration plays by itself again, as your options say."])
  elseif cmd == "mute" then
    local muted = ns.Voice.SetMuted(not ns.Voice.IsMuted())
    say(muted and L["Narration muted. Middle-click or Alt-click the minimap button to unmute."]
      or L["Narration unmuted."])
  elseif cmd == "communityvoice" or cmd:match("^communityvoice%s") or cmd == "cvoice" or cmd:match("^cvoice%s") then
    if ns.CommunityVoice and ns.CommunityVoice.SlashCommand then
      ns.CommunityVoice.SlashCommand(msg:match("^%S+%s*(.-)$"), say)
    end
  elseif cmd == "mutequest" or cmd:match("^mutequest%s") then
    local arg = msg:match("^%S+%s*(.-)$")
    local low = arg:lower()
    if low == "reset" then
      ns.Voice.ResetExcludedQuests()
      say(L["Restored default excluded quests."])
    elseif low == "clear" then
      local n = ns.Voice.ClearExcludedQuests()
      say(string.format(L["Cleared %d excluded quest(s)."], n))
    else
      local qid = tonumber(arg)
      if not qid and arg == "" then
        qid = ns.Voice.questOpen or (GetQuestID and GetQuestID())
        if not qid or qid == 0 then
          local t = ns.UI and ns.UI.activeTarget
          qid = t and (tonumber(t.quest) or tonumber((tostring(t.id or ""):match("^questtext:(%d+):")))
            or tonumber((tostring(t.key or ""):match("^quest:(%d+)#"))))
        end
        if not qid or qid == 0 then
          local c = ns.Voice.lastClip
          qid = c and tonumber((tostring(c.id or ""):match("^quest:(%d+)#")))
        end
      end
      if qid and qid > 0 then
        local ex = ns.Voice.SetQuestExcluded(qid, not ns.Voice.IsQuestExcluded(qid))
        local title = ns.Voice.QuestTitle and ns.Voice.QuestTitle(qid) or ("Quest #" .. qid)
        say(string.format(ex and L["Muted quest: %s."] or L["Unmuted quest: %s."], title))
      else
        local list = ns.Voice.ExcludedQuests and ns.Voice.ExcludedQuests() or {}
        say(string.format(L["%d excluded quest(s). Usage: /lore mutequest <questID> | reset | clear"], #list))
      end
    end
  elseif cmd == "unmutequest" or cmd:match("^unmutequest%s") then
    local arg = msg:match("^%S+%s*(.-)$")
    local qid = tonumber(arg) or ns.Voice.questOpen or (GetQuestID and GetQuestID())
    if qid and qid > 0 then
      ns.Voice.SetQuestExcluded(qid, false)
      local title = ns.Voice.QuestTitle and ns.Voice.QuestTitle(qid) or ("Quest #" .. qid)
      say(string.format(L["Unmuted quest: %s."], title))
    else
      say(L["Usage: /lore unmutequest <questID>"])
    end
  elseif cmd == "unmute" or cmd:match("^unmute%s") then
    local arg = msg:match("^%S+%s*(.-)$")
    if arg == "" or arg:lower() == "all" then
      local n = ns.Voice.ClearMutedNpcs()
      if n > 0 then
        say(string.format(n == 1 and L["Unmuted %d NPC."] or L["Unmuted %d NPCs."], n))
      else
        say(L["No NPCs are muted."])
      end
    else
      local who = ns.Voice.UnmuteNpcByQuery(arg)
      if who then
        say(string.format(L["Unmuted %s."], who))
      else
        say(string.format(L["No muted NPC matching \"%s\"."], arg))
      end
    end
  elseif cmd == "live" then
    ns.Strip.Choose(not ns.Strip.On())   -- (on from Willo's yes: this turns it off, and the add-on's choice wins)
    if ns.Options.panel and ns.Options.panel.updateWillo then ns.Options.panel.updateWillo() end
    -- On: a yes under its explanation, as the tick it replaces had (Willo takes it: core._adopt_live_game), in one short
    -- line (Mike, 11/15: asks simple and concise).
    if ns.Strip.On() then
      say(L["Live game info for %s is on: stars show by your minimap while you hold her talk key."]:format(ns.COMPANION_NAME)
        .. " " .. L["Type /lore live to turn it off."])
    else
      say(string.format(L["%s off"], string.format(L["live game info for %s"], ns.COMPANION_NAME)))
    end
  elseif cmd == "move" or cmd == "sky" or cmd == "sky move" or cmd == "subtitles" or cmd == "subtitles move" then
    ns.Move.Toggle()   -- one move mode for the subtitles, the notes and the sky; again (or Done) to finish (LOR-1367)
  elseif cmd == "sky reset" or cmd == "sky back" then
    ns.Sky.PutBack()
    say(string.format(L["%s's sky is back beside your minimap."], ns.COMPANION_NAME))
  elseif cmd == "subtitles reset" or cmd == "subtitles back" then
    ns.Subtitles.PutBack()
  elseif cmd == "nudge" then
    toggleSetting("zoneNudge", L["zone hints"])
  elseif cmd == "tooltips" then
    S().unitTooltips = not S().unitTooltips
    S().itemTooltips = S().unitTooltips
    say(string.format(S().unitTooltips and L["%s on"] or L["%s off"], L["tooltip lore"]))
  elseif cmd == "report" or cmd == "feedback" then
    -- Report the newest answer (the same box as the cross under it). /lore feedback used to turn on test buttons.
    if ns.UI.lastLog then ns.UI.ShowReport(ns.UI.lastLog) else say(L["ask something first, then report the answer."]) end
  elseif cmd == "ctx" then
    local c = ns.Context.Snapshot()
    say(string.format("zone=%s subzone=%s mapID=%s instance=%s target=%s", tostring(c.zone), tostring(c.subzone),
      tostring(c.mapID), tostring(c.instance), tostring(c.targetName)))
    say(string.format("%s %s level %s (%s), professions: %s", tostring(c.raceName), tostring(c.className),
      tostring(c.level), tostring(c.faction), table.concat(c.professions, ", ")))
    for _, q in ipairs(c.quests) do
      local key = ns.DB.index.quest[q.id] or (q.title and ns.DB.index.questTitle[ns.Engine.lower(q.title)])
      say(string.format("  quest %s: %s %s", tostring(q.id), tostring(q.title), key and "(has lore)" or "(no lore)"))
    end
    if #c.questItems > 0 then say("quest items: " .. table.concat(c.questItems, ", ")) end
    local zk = ns.engine:ZoneKey(c.zone)
    say("zone lore: " .. (zk and ("zone:" .. zk) or "none"))
  elseif cmd == "export" then
    local c = ns.Context.Snapshot()
    c.done = nil   -- every quest the character has finished: far too long for a bug report
    showExport(toJSON(c))
  elseif cmd == "errors" or cmd == "errors clear" then
    -- Lore Forever's own Lua errors (Errors.lua), in a box to copy into the feedback page or Discord.
    if cmd == "errors clear" then
      ns.Errors.Clear()
      return say(L["the list of Lua errors is empty again."])
    end
    local text = ns.Errors.Report()
    if not text then
      return say(L["no Lua errors from Lore Forever so far. If one happens, /lore errors shows it here to copy."])
    end
    showExport((text:gsub("|", "||")))   -- a | would start an escape code in the box
    say(L["Press Ctrl+C to copy, then paste it at loreforeverwow.com/feedback (Something's broken) or in our Discord."])
  elseif cmd == "version" then
    ns.Updates.Describe(say)
  elseif cmd == "visits" then
    local rows = {}
    for zone, v in pairs(LoreForeverDB.visits) do rows[#rows + 1] = { zone = zone, v = v } end
    table.sort(rows, function(a, b) return a.v.n > b.v.n end)
    say(#rows .. " zones visited this session:")
    for _, r in ipairs(rows) do
      say(string.format("  %s x%d (levels %s-%s)%s", r.zone, r.v.n, tostring(r.v.minLevel), tostring(r.v.maxLevel),
        r.v.lore and "" or "  " .. T.code.grey .. "no lore|r"))
    end
  elseif cmd == "stats" then
    local n, known = 0, 0
    for _, q in ipairs(LoreForeverDB.questions) do if q.session == ns.Log.session then n = n + 1 end end
    for _ in pairs(LoreForeverDB.quests) do known = known + 1 end
    say(string.format("%d questions this session; %d quest texts captured. /reload or log out to save them.", n, known))
  elseif cmd == "lang" or cmd:match("^lang ") then
    local want = msg:match("^%S+%s+(%S+)")
    local choices = ns.Lang.Choices()
    local chosen
    for _, c in ipairs(choices) do
      if want and (c.id:lower() == want:lower() or (want:lower() == "en" and c.id == "enUS")) then chosen = c end
    end
    if chosen and not chosen.reason then
      -- Add-ons can't reload the interface themselves (ReloadUI is protected), so the player types /reload.
      ns.Lang.Set(chosen.id)
      say(string.format(L["language: %s."], chosen.label)
        .. (ns.Lang.NeedsReload() and (" " .. L["Type /reload to switch."]) or ""))
    else
      if want then say(string.format(L["no language \"%s\" to choose."], want)) end
      say(string.format(L["language now: %s. Choose with /lore lang <code>:"], ns.Lang.NameOf(ns.lang.locale)))
      for _, c in ipairs(choices) do
        say(string.format("  %s - %s%s", c.id, c.label, c.reason and (" (" .. c.reason .. ")") or ""))
      end
    end
  elseif cmd == "debug" then
    ns.debug = not ns.debug
    say("debug " .. (ns.debug and "on" or "off"))
  elseif cmd == "previewmaps" or cmd:match("^previewmaps%s") or cmd == "qa maps" or cmd:match("^qa%s+maps%s") then
    local arg = cmd:match("^previewmaps%s*(.-)$") or cmd:match("^qa%s+maps%s*(.-)$") or ""
    arg = arg:match("^%s*(.-)%s*$")
    local function refreshPreview()
      if ns.Road and ns.Road.RefreshSide then ns.Road.RefreshSide() end
      if ns.Road and ns.Road.ChapterOpen and ns.Road.ChapterOpen() then ns.Road.RefreshChapter() end
      if ns.DungeonMap and ns.DungeonMap.RefreshBigMap then ns.DungeonMap.RefreshBigMap() end
    end
    if arg == "" then
      ns.previewMaps = not ns.previewMaps
      if not ns.previewMaps then ns.previewMapsFull = nil end
      refreshPreview()
      say("previewmaps " .. (ns.previewMaps and "on" or "off"))
    elseif arg == "on" then
      ns.previewMaps, ns.previewMapsFull = true, nil
      refreshPreview()
      say("previewmaps on")
    elseif arg == "off" then
      ns.previewMaps, ns.previewMapsFull = nil, nil
      refreshPreview()
      say("previewmaps off")
    elseif arg == "full" then
      ns.previewMaps, ns.previewMapsFull = true, true
      refreshPreview()
      say("previewmaps full on")
    else
      local full = false
      if arg:match("^full%s+") then full = true; arg = arg:gsub("^full%s+", "")
      elseif arg:match("%s+full$") then full = true; arg = arg:gsub("%s+full$", "") end
      local ck = ns.DungeonMap and ns.DungeonMap.FindChapter and ns.DungeonMap.FindChapter(arg)
      if ck then
        ns.previewMaps = true
        if full then ns.previewMapsFull = true end
        ns.DungeonMap.OpenChapter(ck, { mode = "atlas" })
        refreshPreview()
      else
        say("Unknown dungeon map: " .. arg)
      end
    end
  elseif cmd == "qa" then
    ns.SelfTest.Run()   -- release QA in the game (SelfTest.lua); not in /lore help
  else
    if not ns.UI.frame:IsShown() then ns.UI.frame:Show() end
    ns.UI.Ask(msg, "slash")
  end
end
