-- Willo's pins on the game's own world map and minimap (LOR-1247, Mike, 11/7: "pins on the world map"). Players asked
-- her to "mark it on my map" and looked at the map they open in the game, where nothing showed: her pins were only on
-- the add-on's journey map. The same pins (Journey.Pins: what Willo wrote for this character, read at login or
-- /reload, and handed over during play since LOR-1292: PinsLive) now show there too, as the journey map draws them, using the Moonwell Wisp Medallion (WilloPin.tga), named on mouse-over:
--
--   world map  on the pin's zone, its continent and the whole-world view, kept the same size on screen however far the
--              map is zoomed;
--   minimap    while the player is on the pin's continent, where it lies around them (on the rim, dimmed, when it's
--              further than the minimap shows), turning with the minimap when it turns.
--
-- Our own frames on the map's canvas and on the minimap, placed by the client's map API (C_Map.GetWorldPosFromMapPos
-- when available, falling back to the zone's rect on its continent and continent yard size; C_Minimap.GetViewRadius /
-- zoom CVars / IsIndoors for minimap scale), so no embedded library (the Architect, 11/7) and
-- no map pin template that a client may not have. A right-click takes a pin off (PinArrive.PinMouseUp), and nothing is
-- above the game's frame-level cap.

local _, ns = ...
local T = ns.Theme

local WorldPins = {}
ns.WorldPins = WorldPins

local PIN, PIN_HOVER, PIN_HIT = 22, 28, 26             -- world map medallion size (rest / hover / hit box, LOR-1813)
local MINI_PIN, MINI_PIN_HOVER, MINI_HIT = 14, 18, 22 -- smaller medallion on the minimap
local EVERY = 0.2                   -- seconds between the minimap's looks while the player moves
-- The minimap's width in yards at each zoom (0 = furthest out), outdoors and in: the game's own steps.
local OUTDOOR = { [0] = 466 + 2 / 3, 400, 333 + 1 / 3, 266 + 2 / 3, 200, 133 + 1 / 3 }
local INDOOR = { [0] = 300, 240, 180, 120, 80, 50 }

local function try(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, a, b, c, d = pcall(fn, ...)
  if ok then return a, b, c, d end
  return nil
end

local function bead(parent, size, hoverSize, hitSize)
  return T.CreateWilloPin(parent, { kind = "Frame", size = size, hoverSize = hoverSize, hitSize = hitSize })
end

-- The pins to show: Journey.Pins' list ({spot = JourneyMap.Place: zone, zx, zy, cont, cx, cy; title, sub, foot}).
local function pins()
  local list = ns.Journey and ns.Journey.Pins and try(ns.Journey.Pins)
  return type(list) == "table" and list or {}
end

-- ---- The world map -----------------------------------------------------------------------------------------------

local world = { beads = {}, mapID = nil, scale = nil, w = nil, h = nil }

local function canvas()
  local f = _G.WorldMapFrame
  if not f then return nil end
  local c = f.GetCanvas and try(f.GetCanvas, f) or (type(f.ScrollContainer) == "table" and f.ScrollContainer.Child) or nil
  return c, f
end

-- Where a pin lies on map m, 0..1 each way, or nil when m isn't its zone, its continent or the whole-world view.
local function onWorldMap(spot, m)
  if type(spot) ~= "table" or not m then return nil end
  if spot.zone == m and spot.zx then return spot.zx, spot.zy end
  if spot.cont == m and spot.cx then return spot.cx, spot.cy end
  local world, x, y
  if ns.JourneyMap and ns.JourneyMap.OnWorld then world, x, y = ns.JourneyMap.OnWorld(spot) end
  if world == m then return x, y end
end

-- The frame level a bead takes on the world map: the map's own for a waypoint the player set, above the explored-area
-- overlay, the quest areas and the town icons, under the player's arrow (Blizzard_WorldMap's pin levels, 2000 and up).
-- Mike's QA 11/11: the canvas's level + 20 was under the overlay that covers an explored zone, so Goldshire's tooltip
-- came up on Elwynn's map with no dot (a continent has no overlay, so it showed there). A map without the levels
-- manager: above everything on its canvas.
local function beadLevel(c, f)
  local manager = f.GetPinFrameLevelsManager and try(f.GetPinFrameLevelsManager, f)
  local level = manager and manager.GetValidFrameLevel and tonumber((try(manager.GetValidFrameLevel, manager,
    "PIN_FRAME_LEVEL_WAYPOINT_LOCATION")))
  if not level then
    level = (tonumber((c:GetFrameLevel())) or 1) + 20
    for _, child in ipairs({ c:GetChildren() }) do
      if not child.pin then level = math.max(level, (tonumber((child:GetFrameLevel())) or 0) + 1) end
    end
  end
  return math.min(level, 9000)   -- under the game's cap (10000), where nothing takes a click
end

function WorldPins.RefreshWorld()
  local c, f = canvas()
  if not c then return 0 end
  local m = f.GetMapID and try(f.GetMapID, f)
  local w, h = tonumber((c:GetWidth())) or 0, tonumber((c:GetHeight())) or 0
  local scale = f.GetCanvasScale and tonumber((try(f.GetCanvasScale, f))) or 1
  if scale <= 0 then scale = 1 end
  world.mapID, world.scale, world.w, world.h = m, scale, w, h
  local level = beadLevel(c, f)
  local n = 0
  if w > 0 and h > 0 then
    for _, pin in ipairs(pins()) do
      local x, y = onWorldMap(pin.spot, m)
      if x then
        n = n + 1
        local b = world.beads[n] or bead(c, PIN, PIN_HOVER, PIN_HIT)
        world.beads[n] = b
        b.pin = pin
        -- Kept the same size on screen: the canvas grows as the map zooms in, so the bead shrinks by as much,
        -- and its offset (in its own, scaled units) grows by the same.
        b:SetScale(1 / scale)
        b:SetFrameLevel(level)
        b:ClearAllPoints()
        b:SetPoint("CENTER", c, "TOPLEFT", x * w * scale, -y * h * scale)
        b:Show()
      end
    end
  end
  for i = n + 1, #world.beads do world.beads[i].pin = nil; world.beads[i]:Hide() end
  world.shown = n
  return n
end

local watchWorld
local function hookWorldMap()
  local f = _G.WorldMapFrame
  if f and f.HookScript and not world.hooked then
    world.hooked = true
    f:HookScript("OnShow", function()
      watchWorld()
      if #pins() > 0 then WorldPins.Start() end
    end)
  end
end

-- The world map changes its map and zoom without telling an add-on that has no provider of the client's kind, so a
-- small frame on its canvas looks each frame it's open, and redraws only when the map, the zoom or the size changed.
watchWorld = function()
  hookWorldMap()
  local c, f = canvas()
  if not c or world.driver then return end
  world.driver = CreateFrame("Frame", nil, c)
  world.driver:SetScript("OnUpdate", function()
    local m = f.GetMapID and try(f.GetMapID, f)
    local scale = f.GetCanvasScale and tonumber((try(f.GetCanvasScale, f))) or 1
    if m ~= world.mapID or scale ~= world.scale or (tonumber((c:GetWidth())) or 0) ~= world.w
        or (tonumber((c:GetHeight())) or 0) ~= world.h then
      WorldPins.RefreshWorld()
    end
  end)
end

-- ---- The minimap -------------------------------------------------------------------------------------------------

local mini = { beads = {}, wait = 0 }
local yardsOf = {}

local function readXY(pos)
  if type(pos) ~= "table" then return nil end
  local x, y
  if type(pos.GetXY) == "function" then x, y = try(pos.GetXY, pos) else x, y = pos.x, pos.y end
  x, y = tonumber(x), tonumber(y)
  if x and y and x == x and y == y then return x, y end
end

local function plainVec(a, b) return { x = a, y = b } end

-- A map coordinate (0..1) in world yards: instance, wx (north), wy (west), or nil when unavailable.
local function worldPosOf(m, x, y)
  local M = _G.C_Map
  if not (M and type(M.GetWorldPosFromMapPos) == "function" and m and x and y) then return nil end
  local vec = _G.CreateVector2D or plainVec
  local inst, pos = try(M.GetWorldPosFromMapPos, m, vec(x, y))
  local wx, wy = readXY(pos)
  if inst ~= nil and wx and wy then return inst, wx, wy end
end

-- A continent's size in yards (its map's width and height), or nil when the client doesn't say.
local function yards(m)
  local v = yardsOf[m]
  if v == nil then
    v = false
    local M = _G.C_Map
    local w, h
    if M then w, h = try(M.GetMapWorldSize, m) end   -- (an `and` would keep only the width)
    if not (type(w) == "number" and type(h) == "number" and w > 0 and h > 0) and M and M.GetWorldPosFromMapPos then
      local _, ax, ay = worldPosOf(m, 0, 0)
      local _, bx, by = worldPosOf(m, 1, 1)
      if ax and ay and bx and by then w, h = math.abs(ay - by), math.abs(ax - bx) end
    end
    if type(w) == "number" and type(h) == "number" and w > 0 and h > 0 then v = { w, h } end
    yardsOf[m] = v
  end
  if v then return v[1], v[2] end
end

-- The player's spot on map m, 0..1 each way, or nil (another continent, an instance, no position).
local function playerOn(m)
  local M = _G.C_Map
  local x, y = readXY(M and try(M.GetPlayerMapPosition, m, "player"))
  if x and y and (x ~= 0 or y ~= 0) then return x, y end
end

-- Offset from the player to a spot in yards (east, north), or nil when unavailable or in another instance/continent.
-- Prefers C_Map.GetWorldPosFromMapPos on the pin's zone map (else cont) against the player's own map so enlarged city
-- artwork rects on continent maps (e.g. Ironforge 1455 on Eastern Kingdoms 1415) don't skew projection or distance.
local function deltaYards(spot)
  if type(spot) ~= "table" then return nil end
  local M = _G.C_Map
  if M and type(M.GetWorldPosFromMapPos) == "function" then
    local pinMap, pinX, pinY
    if spot.zone and type(spot.zx) == "number" and type(spot.zy) == "number" then
      pinMap, pinX, pinY = spot.zone, spot.zx, spot.zy
    elseif spot.cont and type(spot.cx) == "number" and type(spot.cy) == "number" then
      pinMap, pinX, pinY = spot.cont, spot.cx, spot.cy
    end
    if pinMap then
      local meMap = M.GetBestMapForUnit and try(M.GetBestMapForUnit, "player")
      local meX, meY
      if meMap then meX, meY = playerOn(meMap) end
      local pinInst, pinWX, pinWY = worldPosOf(pinMap, pinX, pinY)
      local meInst, meWX, meWY
      if meX and meY then meInst, meWX, meWY = worldPosOf(meMap, meX, meY) end
      if pinInst ~= nil and meInst ~= nil then
        if pinInst ~= meInst then return nil end
        -- WoW world coords: x increases north, y increases west.
        return meWY - pinWY, pinWX - meWX
      end
    end
  end
  if not (spot.cont and type(spot.cx) == "number" and type(spot.cy) == "number") then return nil end
  local px, py = playerOn(spot.cont)
  local w, h = yards(spot.cont)
  if not (px and w) then return nil end
  local east, north = (spot.cx - px) * w, (py - spot.cy) * h   -- yards: the map's y runs south
  if not (east == east and north == north) then return nil end
  return east, north
end

-- The minimap's width in yards at its current scale. Prefers C_Minimap.GetViewRadius() * 2 when available,
-- then infers indoor/outdoor zoom table from minimapZoom vs minimapInsideZoom CVars (handles mountable city
-- interiors like Ironforge's Great Forge / Commons where IsIndoors() is false while WMO minimap scale is indoor),
-- and falls back to IsIndoors() when CVars are absent or equal.
local function minimapAcross()
  local CM = _G.C_Minimap
  if type(CM) == "table" and type(CM.GetViewRadius) == "function" then
    local r = tonumber((try(CM.GetViewRadius)))
    if r and r == r and r > 0 and r < math.huge then return r * 2 end
  end
  local zoom = tonumber(Minimap.GetZoom and try(Minimap.GetZoom, Minimap)) or 0
  local indoors
  if _G.GetCVar then
    local outZ = tonumber((try(_G.GetCVar, "minimapZoom")))
    local inZ = tonumber((try(_G.GetCVar, "minimapInsideZoom")))
    if outZ and inZ and outZ == outZ and inZ == inZ and outZ ~= inZ and (zoom == inZ or zoom == outZ) then
      indoors = (zoom == inZ)
    end
  end
  if indoors == nil then
    indoors = (_G.IsIndoors and try(_G.IsIndoors)) and true or false
  end
  local steps = indoors and INDOOR or OUTDOOR
  return steps[zoom] or steps[0]
end

-- Where a pin lies on the minimap, in pixels from its centre (x east, y north), and whether it's past the rim:
-- nil when the player isn't on its instance/continent or has no position.
local function onMinimap(spot, size)
  local east, north = deltaYards(spot)
  if not east then return nil end
  local across = minimapAcross()
  if _G.GetCVar and try(_G.GetCVar, "rotateMinimap") == "1" then
    local f = tonumber(_G.GetPlayerFacing and try(_G.GetPlayerFacing)) or 0
    local c, s = math.cos(f), math.sin(f)
    east, north = east * c + north * s, north * c - east * s
  end
  local x, y = east * size / across, north * size / across
  local d, rim = math.sqrt(x * x + y * y), size / 2 - MINI_PIN / 2
  if d > rim and d > 0 then return x * rim / d, y * rim / d, true end
  return x, y, false
end

-- How far the player is from a pin, in yards, or nil (not on its instance/continent, no position).
local function yardsTo(spot)
  local east, north = deltaYards(spot)
  if not east then return nil end
  return math.sqrt(east * east + north * north)
end

-- Reaching a pin (LOR-1292, Mike, 11/7: "I need a way to quickly remove the pin once I go to Goldshire"): once the player
-- has been away from it, coming within ARRIVE yards, or into its subzone within NEAR, offers Clear pin (PinArrive).
-- A pin made where they stand ("pin this spot") isn't offered until they've left it. Once a pin a session.
local ARRIVE, NEAR, AWAY = 40, 150, 120
local arrive = { away = {}, offered = {} }

local function subzone()
  local s = _G.GetSubZoneText and try(_G.GetSubZoneText)
  return type(s) == "string" and s ~= "" and s:lower() or nil
end

function WorldPins.CheckArrival()
  local sub
  for _, pin in ipairs(pins()) do
    local key = pin.key
    local d = key and not arrive.offered[key] and yardsTo(pin.spot)
    if d then
      if d > AWAY then
        arrive.away[key] = true
      elseif arrive.away[key] then
        sub = sub or subzone() or false
        local inPlace = sub and pin.place and pin.place:lower() == sub
        if (d <= ARRIVE or (inPlace and d <= NEAR)) and ns.PinArrive and ns.PinArrive.Reached(pin) then
          arrive.offered[key] = true
        end
      end
    end
  end
end

function WorldPins.RefreshMinimap()
  if not Minimap then return 0 end
  local size = tonumber((Minimap:GetWidth())) or 140
  local n = 0
  for _, pin in ipairs(pins()) do
    local x, y, far = onMinimap(pin.spot, size)
    if x then
      n = n + 1
      local b = mini.beads[n] or bead(Minimap, MINI_PIN, MINI_PIN_HOVER, MINI_HIT)
      mini.beads[n] = b
      b.pin = pin
      b:SetFrameLevel((tonumber((Minimap:GetFrameLevel())) or 1) + 5)
      b:ClearAllPoints()
      b:SetPoint("CENTER", Minimap, "CENTER", x, y)
      b:SetAlpha(far and 0.55 or 1)
      b:Show()
    end
  end
  for i = n + 1, #mini.beads do mini.beads[i].pin = nil; mini.beads[i]:Hide() end
  mini.shown = n
  return n
end

local function watchMinimap()
  if not Minimap or mini.driver then return end
  mini.driver = CreateFrame("Frame", nil, Minimap)
  mini.driver:SetScript("OnUpdate", function(_, elapsed)
    local active = (mini.shown or 0) > 0
    if active then WorldPins.RefreshMinimap() end
    mini.wait = mini.wait - (tonumber(elapsed) or 0)
    if mini.wait > 0 then return end
    mini.wait = EVERY
    if not active then WorldPins.RefreshMinimap() end
    WorldPins.CheckArrival()
  end)
end

-- Optional TomTom CrazyArrow mirror (LOR-1900 Wave 9B): when TomTom is installed, mirror ONLY the active Willo pin to
-- TomTom's arrow (minimap=false, world=false, persistent=false, crazy=true) so Willo's Moonwell Wisp Medallion remains
-- the sole map icon while TomTom users still get their familiar guiding arrow. 100% pcall-guarded, module-local state
-- only, prefers newly-added/swapped character pins over accountPins, and clears immediately when pins are emptied.
local tomtom = { uid = nil, sig = nil, seen = nil }

local function clearTomTom()
  local uid = tomtom.uid
  tomtom.uid, tomtom.sig = nil, nil
  if uid == nil then return end
  local tt = _G.TomTom
  if type(tt) == "table" and type(tt.RemoveWaypoint) == "function" then
    pcall(tt.RemoveWaypoint, tt, uid)
  end
end

local function pinSig(p)
  local s = p.spot
  return tostring(p.key or p.title or "") .. "@" .. tostring(s.zone) .. ":" ..
    string.format("%.4f,%.4f", s.zx, s.zy)
end

local function isValidTomTomPin(p)
  local s = type(p) == "table" and type(p.spot) == "table" and p.spot or nil
  return s ~= nil
    and type(s.zone) == "number" and s.zone == s.zone and s.zone > 0
    and type(s.zx) == "number" and s.zx >= 0 and s.zx <= 1
    and type(s.zy) == "number" and s.zy >= 0 and s.zy <= 1
    and not (s.zx < 0.0005 and s.zy < 0.0005)
end

local function pickTomTomTarget(list)
  local valid = {}
  local currentSeen = {}
  if type(list) == "table" then
    for i = 1, #list do
      local p = list[i]
      if isValidTomTomPin(p) then
        valid[#valid + 1] = p
        if p.key ~= nil then currentSeen[p.key] = true end
      end
    end
  end
  local prevSeen = tomtom.seen
  tomtom.seen = currentSeen
  if #valid == 0 then return nil end

  -- On live updates (after initial sync), prefer any newly-appeared pin (handles new char pins and in-place swaps),
  -- prioritizing character pins over accountPins.
  if prevSeen ~= nil then
    local newChar, newAcct = nil, nil
    for i = #valid, 1, -1 do
      local p = valid[i]
      if p.key == nil or not prevSeen[p.key] then
        if not p.account and not newChar then newChar = p
        elseif p.account and not newAcct then newAcct = p end
      end
    end
    if newChar then return newChar end
    if newAcct then return newAcct end
    -- No new pin appeared: keep the currently-mirrored pin if it is still active.
    if tomtom.sig ~= nil then
      for i = 1, #valid do
        if pinSig(valid[i]) == tomtom.sig then return valid[i] end
      end
    end
  end

  -- Cold start or fallback after active pin cleared: prefer the last character pin before accountPins.
  for i = #valid, 1, -1 do
    if not valid[i].account then return valid[i] end
  end
  return valid[#valid]
end

local function syncTomTom(list)
  local tt = _G.TomTom
  if type(tt) ~= "table" or type(tt.AddWaypoint) ~= "function" then
    tomtom.uid, tomtom.sig = nil, nil
    return
  end
  local target = pickTomTomTarget(list)
  if not target then
    clearTomTom()
    return
  end
  local s = target.spot
  local sig = pinSig(target)
  if tomtom.uid ~= nil and tomtom.sig == sig then return end
  clearTomTom()
  local label = type(target.title) == "string" and target.title ~= "" and target.title or "Willo Pin"
  local ok, uid = pcall(tt.AddWaypoint, tt, s.zone, s.zx, s.zy, {
    title = label,
    persistent = false,
    minimap = false,
    world = false,
    crazy = true,
    from = "Lore Forever",
  })
  if ok and uid ~= nil then
    tomtom.uid = uid
    tomtom.sig = sig
  end
end

-- What's shown now, for the sims and the self-test: {world = beads on the world map, minimap = beads on the minimap}.
function WorldPins.Shown() return { world = world.shown or 0, minimap = mini.shown or 0 } end

-- Once the game has the character (Journey.Pins reads their pins by it): watch both maps.
function WorldPins.Start()
  hookWorldMap()
  local list = pins()
  if #list == 0 then
    if tomtom.seen ~= nil then tomtom.seen = {} end
    clearTomTom()
    return
  end
  watchWorld()
  watchMinimap()
  WorldPins.RefreshWorld()
  WorldPins.RefreshMinimap()
  syncTomTom(list)
end

-- Her pins changed during play (PinsLive's hand-over, or Clear pin): both maps again, and watching them if this is the
-- first pin of the session.
function WorldPins.Update()
  local list = pins()
  if #list > 0 then return WorldPins.Start() end
  if tomtom.seen ~= nil then tomtom.seen = {} end
  clearTomTom()
  WorldPins.RefreshWorld()
  WorldPins.RefreshMinimap()
end

local starter = CreateFrame("Frame")
starter:RegisterEvent("PLAYER_ENTERING_WORLD")
starter:RegisterEvent("ADDON_LOADED")
starter:SetScript("OnEvent", function(_, event, arg1)
  if event == "ADDON_LOADED" then
    if arg1 == "TomTom" then
      if world.entered then syncTomTom(pins()) end
      return
    end
    if world.hooked and world.driver then return end
    if arg1 == "Blizzard_WorldMap" or _G.WorldMapFrame then
      watchWorld()
      if world.entered and #pins() > 0 then WorldPins.Start() end
    end
    return
  end
  world.entered = true
  -- Pins cleared here that Willo has since taken out (her Data.lua written after the clear) aren't kept any longer.
  local data = _G.LoreForeverJourneyData
  if ns.Journey and ns.Journey.PrunePinsCleared and type(data) == "table" then
    pcall(ns.Journey.PrunePinsCleared, tonumber(data.pinsAt) or tonumber(data.generated))
  end
  WorldPins.Start()
end)
