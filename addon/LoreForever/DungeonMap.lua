-- Chronicle Dungeon Maps (LOR-1885B): real in-game Blizzard CASC 12-tile maps (Style 3A Full Color +
-- Unvisited Soft Sepia Silhouette), Flow F2 dual mode (My Journey personal memories vs. Lore Atlas with
-- spoiler-free [?] Seal hints), multi-floor/wing tabs, interactive pin popover (Read Page / Listen / Why),
-- Bigger Map sync, and bidirectional Found [Lore Map >] / Open Page [Where on Map >] jumps.

local _, ns = ...
local DM = {}
ns.DungeonMap = DM
local L, T = ns.L, ns.Theme

local ASPECT = 668 / 1002
local SEPIA = { 0.90, 0.80, 0.64 }
local DASHES, PIN_HIT = 8, 18
local RUN_GAP = 1800

local function esc(s) return (tostring(s or ""):gsub("|", "||")) end
local function lower(s) return ns.Engine and ns.Engine.lower and ns.Engine.lower(s) or string.lower(tostring(s or "")) end
local function entries() return ns.DB and ns.DB.entries or {} end
local function chapterTitle(ck, chData)
  local ze = ck and entries()["zone:" .. ck] or nil
  return (ze and ze.n) or (chData and (L[chData.name] or chData.name)) or tostring(ck or "")
end
local function try(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, a, b = pcall(fn, ...)
  if ok then return a, b end
end

local function ink(fs, role, justify)
  T.Ink(fs, role)
  fs:SetJustifyH(justify or "LEFT")
  if fs.SetJustifyV then fs:SetJustifyV("TOP") end
  return fs
end

local function fitBtn(b, minW, pad)
  local fs = b.GetFontString and b:GetFontString() or b.text
  local w = fs and T.TextWidth(fs) or 40
  b:SetWidth(math.max(minW or 48, math.ceil(w + (pad or 18))))
end

local function makeChip(parent, onClick, onDark)
  local b = CreateFrame("Button", nil, parent)
  b:SetHeight(21)
  T.TabDecor(b, not onDark)
  b.text = b:CreateFontString(nil, "OVERLAY", T.font.small)
  b.text:SetPoint("CENTER")
  if b.text.SetWordWrap then b.text:SetWordWrap(false) end
  b:SetScript("OnClick", onClick)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  return b
end

local function setChip(b, label, selected, dim)
  b.text:SetText(label)
  T.SetTabSelected(b, selected)
  if dim and not selected and b.text.SetTextColor then
    local c = b.ink and T.color.inkFaded or T.color.faint
    b.text:SetTextColor(c[1], c[2], c[3], 1)
  end
  b:SetAlpha((dim and not selected) and 0.78 or 1)
  b:SetWidth(math.max(44, math.ceil((T.TextWidth(b.text) or 36) + 16)))
end

-- Data lookups -------------------------------------------------------------------------------------------------------

function DM.ForChapter(ck)
  local d = ns.DungeonMaps
  return ck and d and d.chapters and d.chapters[ck] or nil
end

function DM.TilesFor(mapId)
  local d = ns.DungeonMaps
  return mapId and d and d.floorTiles and d.floorTiles[mapId] or nil
end

function DM.FloorName(mapId)
  local d = ns.DungeonMaps
  local raw = mapId and d and d.floorNames and d.floorNames[mapId]
  return raw and L[raw] or nil
end

function DM.ChapterOfFloor(mapId)
  local d = ns.DungeonMaps
  return mapId and d and d.floorToChapter and d.floorToChapter[mapId] or nil
end

local CHAPTER_ALIAS = {
  brd = "blackrockdepths", brs = "blackrockspire", ubrs = "blackrockspire", lbrs = "blackrockspire",
  bfd = "blackfathom", dm = "deadmines", vc = "deadmines", gnomer = "gnomeregan",
  rfc = "ragefire", rfk = "razorfenkraul", sm = "scarlet", scholo = "scholomance",
  sfk = "shadowfang", strat = "stratholme", wc = "wailing",
}

function DM.MatchesZone(ck, zoneName)
  if not (ck and type(zoneName) == "string" and zoneName ~= "") then return false end
  local eng = ns.UI and ns.UI.engine
  if eng and eng.ZoneKey and eng:ZoneKey(zoneName) == ck then return true end
  local chData = DM.ForChapter(ck)
  if not chData then return false end
  local low = lower(zoneName)
  if low == lower(chData.name) or low == lower(L[chData.name] or chData.name) then return true end
  for _, al in ipairs(chData.aliases or {}) do
    if low == lower(al) then return true end
  end
  return false
end

do
  local NON_VISIT_HOW = { hover = true, quest = true, done = true, loot = true }
  function DM.CollectionVisit(ck, chData, k, stamp)
    if not (ck and type(stamp) == "string") then return false, 0, false end
    local tStr, how, place = stamp:match("^(%d*);([^;]*);[^;]*;([^;]*)")
    if not how or NON_VISIT_HOW[how] then return false, 0, false end
    local t = tonumber(tStr) or 0
    chData = chData or DM.ForChapter(ck)
    local e = entries()[k]
    local a = chData and chData.anchors and chData.anchors[k]
    if chData and chData.wings and k == ("zone:" .. ck) then
      return true, t, false
    end
    if a and k ~= ("zone:" .. ck) then return true, t, true end
    if (e and e.z == ck) or k == ("zone:" .. ck) then return true, t, false end
    if place and place ~= "" and DM.MatchesZone(ck, place) then return true, t, false end
    return false, 0, false
  end
end

function DM.FindChapter(query)
  local chapters = ns.DungeonMaps and ns.DungeonMaps.chapters
  if not (chapters and type(query) == "string") then return nil end
  local q = lower(query):gsub("^%s+", ""):gsub("%s+$", "")
  if q == "" then return nil end
  if chapters[q] then return q end
  if CHAPTER_ALIAS[q] and chapters[CHAPTER_ALIAS[q]] then return CHAPTER_ALIAS[q] end
  local qNoThe = q:gsub("^the%s+", "")
  local keys = {}
  for ck in pairs(chapters) do keys[#keys + 1] = ck end
  table.sort(keys)
  local function candNames(ck, ch)
    local out = { lower(chapterTitle(ck, ch)), lower(ch.name or "") }
    for _, al in ipairs(ch.aliases or {}) do out[#out + 1] = lower(al) end
    return out
  end
  for _, ck in ipairs(keys) do
    if ck:sub(1, #q) == q then return ck end
    for _, nm in ipairs(candNames(ck, chapters[ck])) do
      local nNoThe = nm:gsub("^the%s+", "")
      if nm:sub(1, #q) == q or nNoThe:sub(1, #qNoThe) == qNoThe then return ck end
    end
  end
  for _, ck in ipairs(keys) do
    if ck:find(q, 1, true) then return ck end
    for _, nm in ipairs(candNames(ck, chapters[ck])) do
      if nm:find(q, 1, true) or nm:find(qNoThe, 1, true) then return ck end
    end
  end
end

function DM.AnchorForKey(key)
  if not key then return nil end
  local e = entries()[key]
  local ck = e and e.z
  local ch = DM.ForChapter(ck)
  local a = ch and ch.anchors and ch.anchors[key]
  if not a then
    for k, c in pairs(ns.DungeonMaps and ns.DungeonMaps.chapters or {}) do
      if c.anchors and c.anchors[key] then ck, a = k, c.anchors[key]; break end
    end
  end
  if not a then return nil end
  return { ck = ck, floorId = a.f, u = a.u, v = a.v, kind = a.k }
end

local function floorById(chData, floorId)
  for _, fl in ipairs(chData and chData.floors or {}) do
    if fl.id == floorId then return fl end
  end
  return chData and chData.floors and chData.floors[1] or nil
end

local function resolveNameToAnchor(ck, chData, rawName)
  if type(rawName) ~= "string" or rawName == "" then return nil, nil end
  local low = lower(rawName)
  local idx = ns.DB and ns.DB.index and ns.DB.index.name
  local k = idx and idx[low]
  if k and chData.anchors[k] then return chData.anchors[k], k end
  local eng = ns.UI and ns.UI.engine
  if eng and eng.SubzoneKey then
    local sk = eng:SubzoneKey(rawName)
    if sk and chData.anchors[sk] then return chData.anchors[sk], sk end
  end
  k = chData.names and chData.names[low]
  if k and chData.anchors[k] then return chData.anchors[k], k end
  return nil, nil
end

local function eventMatchesChapter(ck, chData, e)
  if type(e) ~= "table" or type(e.z) ~= "string" or e.k == "logout" or e.k == "sync" then return false end
  return DM.MatchesZone(ck, e.z)
end

local function resolveEventAnchor(ck, chData, e, lastFloorId)
  if e.key and chData.anchors[e.key] then
    return chData.anchors[e.key], e.key
  end
  if (e.k == "qa" or e.k == "qt" or e.k == "qx") and e.id then
    local qk = "quest:" .. tostring(e.id)
    if chData.anchors[qk] then return chData.anchors[qk], qk end
  end
  if type(e.s) == "string" and e.s ~= "" and lower(e.s) ~= lower(e.z or "") then
    local a, k = resolveNameToAnchor(ck, chData, e.s)
    if a then return a, k end
  end
  if type(e.n) == "string" and e.n ~= "" then
    local a, k = resolveNameToAnchor(ck, chData, e.n)
    if a then return a, k end
  end
  -- Entrance / fallback onto current or default floor
  local fl = floorById(chData, lastFloorId or chData.defaultFloor)
  return { f = fl.id, u = fl.entrance.u, v = fl.entrance.v, k = "visit" }, "zone:" .. ck
end

-- Resolve a dungeon event (e.g. from Journey.Spot) to its CASC floor mapId and (u, v) coordinates.
function DM.SpotForEvent(e)
  local chapters = ns.DungeonMaps and ns.DungeonMaps.chapters
  if not (chapters and type(e) == "table" and type(e.z) == "string" and e.z ~= "") then return nil end
  for ck, chData in pairs(chapters) do
    if DM.MatchesZone(ck, e.z) then
      local a = resolveEventAnchor(ck, chData, e, chData.defaultFloor)
      if a and a.f and a.u and a.v then return a.f, a.u, a.v end
      return nil
    end
  end
end

-- True when `name` matches a boss on any DungeonMaps chapter (optionally scoped to `zoneName`).
function DM.IsBossName(name, zoneName)
  local chapters = ns.DungeonMaps and ns.DungeonMaps.chapters
  if not (chapters and type(name) == "string" and name ~= "") then return false end
  local low = lower(name)
  for ck, chData in pairs(chapters) do
    if not zoneName or zoneName == "" or DM.MatchesZone(ck, zoneName) then
      for _, bName in ipairs(chData.bosses or {}) do
        if lower(bName) == low then return true end
      end
      local ak = chData.names and chData.names[low]
      local a = ak and chData.anchors and chData.anchors[ak]
      if a and a.k == "boss" then return true end
    end
  end
  return false
end

-- Visited floors + multi-run summary + personal memories --------------------------------------------------------------

local function collectChapterState(ck)
  local chData = DM.ForChapter(ck)
  if not chData then return nil end
  local char = ns.Journey and ns.Journey.Char and ns.Journey.Char() or nil
  if ns.Journey and ns.Journey.BackfillZones and char then
    ns.Journey.BackfillZones(char, ns.Journey.CharKey and ns.Journey.CharKey())
  end
  local store = ns.Collection and ns.Collection.Store and ns.Collection.Store() or nil
  local have = (store and store.found) or {}

  local visitedFloors = {}
  local anyVisit = false
  local genericVisit = false
  local firstT, firstLv, lastT, lastLv
  local runs, clears, lastRunT = 0, 0, nil
  local bossClearSeenInRun = false
  local lastSubFloor = chData.defaultFloor

  local bossMap = {}    -- anchorKey or lower(name) -> memory record
  local visitMap = {}   -- subzoneKey or floorId -> memory record
  local otherMems = {}  -- quest / item / death memories

  local function markFloor(fid)
    if fid then visitedFloors[fid] = true; anyVisit = true end
  end

  local function noteTime(t, lv)
    t = tonumber(t)
    lv = tonumber(lv)
    if t and t > 0 then
      if not firstT or t < firstT then firstT, firstLv = t, lv end
      if not lastT or t > lastT then lastT, lastLv = t, lv end
    end
  end

  local function whyForKey(k, fallbackText)
    if k and entries()[k] then
      local sl = ns.Page and ns.Page.Storyline and ns.Page.Storyline(k)
      if sl and sl.name then return L["Storyline"] .. ": " .. sl.name end
      local e = entries()[k]
      local anyQuest
      for _, rk in ipairs(e.rel or {}) do
        local re = entries()[rk]
        if re and re.t == "quest" and re.n then
          if re.z == ck then return L["Quest"] .. ": " .. re.n end
          anyQuest = anyQuest or re.n
        end
      end
      if anyQuest then return L["Quest"] .. ": " .. anyQuest end
      if e.h and e.h ~= "" then return e.h end
    end
    return fallbackText
  end

  for _, e in ipairs((char and char.events) or {}) do
    if eventMatchesChapter(ck, chData, e) then
      local t, lv = tonumber(e.t) or 0, tonumber(e.lv)
      noteTime(t, lv)
      local a, ak = resolveEventAnchor(ck, chData, e, lastSubFloor)
      local hasSpecificSub = type(e.s) == "string" and e.s ~= "" and lower(e.s) ~= lower(e.z or "")
      if e.k == "zone" or e.k == "first" then
        if not lastRunT or (t > 0 and t - lastRunT > RUN_GAP) then
          runs = runs + 1
          bossClearSeenInRun = false
        end
        if t > 0 then lastRunT = t end
        if hasSpecificSub and a then
          markFloor(a.f)
          lastSubFloor = a.f
        else
          genericVisit = true
          if not chData.wings then markFloor(chData.defaultFloor) end
        end
        local vKey = (hasSpecificSub and ak) or ("visit:" .. tostring(a.f))
        local vm = visitMap[vKey]
        local chName = chapterTitle(ck, chData)
        local title = (hasSpecificSub and ((ak and entries()[ak] and entries()[ak].n) or (a and a.n) or e.s))
          or (DM.FloorName(a.f) or chName)
        if not vm then
          vm = {
            id = vKey, key = (ak and entries()[ak] and ak) or ("zone:" .. ck),
            floorId = a.f, u = a.u, v = a.v, kind = "visit", title = title,
            firstT = t, lastT = t, lv = lv, count = 1,
            why = whyForKey(ak, chName),
          }
          visitMap[vKey] = vm
        else
          vm.count = vm.count + 1
          if t > (vm.lastT or 0) then vm.lastT, vm.lv = t, lv or vm.lv end
        end
      elseif e.k == "boss" then
        markFloor(a.f)
        lastSubFloor = a.f
        if runs == 0 then runs = 1 end
        if not bossClearSeenInRun then
          clears = clears + 1
          bossClearSeenInRun = true
        end
        if t > 0 then lastRunT = t end
        local bKey = ak or ("boss:" .. lower(e.n or ""))
        local bm = bossMap[bKey]
        local title = (ak and entries()[ak] and entries()[ak].n) or (a and a.n) or e.n or L["Boss"]
        if not bm then
          bm = {
            id = bKey, key = (ak and entries()[ak] and ak) or nil,
            floorId = a.f, u = a.u, v = a.v, kind = "boss", title = title,
            firstT = t, lastT = t, lv = lv, kills = 1,
            why = whyForKey(ak, chapterTitle(ck, chData)),
          }
          bossMap[bKey] = bm
        else
          bm.kills = bm.kills + 1
          if t > (bm.lastT or 0) then bm.lastT, bm.lv = t, lv or bm.lv end
        end
      elseif e.k == "qa" or e.k == "qt" or e.k == "qx" then
        markFloor(a.f)
        local qk = (ak and entries()[ak] and ak) or (e.id and ("quest:" .. tostring(e.id)))
        local title = (qk and entries()[qk] and entries()[qk].n) or e.q or L["Quest"]
        otherMems[#otherMems + 1] = {
          id = "q:" .. tostring(e.id or #otherMems) .. ":" .. tostring(t),
          key = qk, floorId = a.f, u = a.u, v = a.v, kind = "quest", title = title,
          lastT = t, lv = lv,
          status = (e.k == "qa" and L["Quest accepted"] or (e.k == "qt" and L["Quest done"] or L["Quest abandoned"]))
            .. (t > 0 and (" · " .. ns.Lang.Date(t)) or ""),
          why = whyForKey(qk, chapterTitle(ck, chData)),
        }
      elseif e.k == "death" then
        markFloor(a.f)
        local chName = chapterTitle(ck, chData)
        otherMems[#otherMems + 1] = {
          id = "death:" .. tostring(t) .. ":" .. tostring(#otherMems),
          key = (ak and entries()[ak] and ak) or ("zone:" .. ck),
          floorId = a.f, u = a.u, v = a.v, kind = "death",
          title = L["Fallen in"] .. " " .. ((ak and entries()[ak] and entries()[ak].n) or e.s or DM.FloorName(a.f) or chName),
          lastT = t, lv = lv,
          status = (t > 0 and ns.Lang.Date(t, "time") or L["Fallen"]) .. (lv and (" · " .. string.format(L["level %d"], lv)) or ""),
          why = chName,
        }
      else
        markFloor(a.f)
        local chName = chapterTitle(ck, chData)
        otherMems[#otherMems + 1] = {
          id = "ev:" .. tostring(#otherMems) .. ":" .. tostring(t),
          key = (ak and entries()[ak] and ak) or ("zone:" .. ck),
          floorId = a.f, u = a.u, v = a.v, kind = "visit",
          title = (ak and entries()[ak] and entries()[ak].n) or e.n or e.s or chName,
          lastT = t, lv = lv,
          status = (t > 0 and ns.Lang.Date(t) or "") .. (lv and (" · " .. string.format(L["level %d"], lv)) or ""),
          why = whyForKey(ak, chName),
        }
      end
    end
  end

  -- Reconcile char.seen.boss + char.zones + char.seen.place + found Chronicle entries (when older events rolled off)
  local zInfo = ns.DB and ns.DB.zones and ns.DB.zones[ck]
  local seenBoss = char and char.seen and char.seen.boss or {}
  local seenChecked = {}
  local chName = chapterTitle(ck, chData)
  local function reconcileBoss(bName, bTime)
    if not bTime then return end
    local a, ak = resolveNameToAnchor(ck, chData, bName)
    if a then
      markFloor(a.f)
      local bKey = ak or ("boss:" .. lower(bName))
      if not bossMap[bKey] then
        local t = tonumber(bTime) or 0
        noteTime(t, nil)
        bossMap[bKey] = {
          id = bKey, key = (ak and entries()[ak] and ak) or nil,
          floorId = a.f, u = a.u, v = a.v, kind = "boss",
          title = (ak and entries()[ak] and entries()[ak].n) or a.n or bName,
          firstT = t, lastT = t, kills = tonumber(char and char.kills and char.kills[bName]) or 1,
          why = whyForKey(ak, chName),
        }
      end
    end
  end
  for _, bk in ipairs((zInfo and zInfo.b) or {}) do
    local be = entries()[bk]
    local bName = (be and be.n) or bk
    seenChecked[bName] = true
    reconcileBoss(bName, seenBoss[bName])
  end
  for _, bName in ipairs(chData.bosses or {}) do
    if not seenChecked[bName] then
      seenChecked[bName] = true
      reconcileBoss(bName, seenBoss[bName])
    end
  end
  if chData.names then
    for bName, bTime in pairs(seenBoss) do
      if not seenChecked[bName] then
        local ak = chData.names[lower(bName)]
        local a = ak and chData.anchors and chData.anchors[ak]
        if a and a.k == "boss" then reconcileBoss(bName, bTime) end
      end
    end
  end

  for zn, zVal in pairs((char and char.zones) or {}) do
    if DM.MatchesZone(ck, zn) then
      genericVisit = true
      noteTime(type(zVal) == "table" and (zVal.first or zVal.t) or zVal, nil)
    end
  end
  for pk, stamp in pairs((char and char.seen and char.seen.place) or {}) do
    if type(pk) == "string" then
      local zn, sn = pk:match("^(.-)|(.*)$")
      zn = zn or pk
      if DM.MatchesZone(ck, zn) then
        noteTime(stamp, nil)
        if sn and sn ~= "" and lower(sn) ~= lower(zn) then
          local a = resolveNameToAnchor(ck, chData, sn)
          if a then markFloor(a.f) else genericVisit = true end
        else
          genericVisit = true
        end
      end
    end
  end

  for k, stamp in pairs(have) do
    local visited, t, anchored = DM.CollectionVisit(ck, chData, k, stamp)
    if visited then
      if anchored then
        local a = chData.anchors[k]
        markFloor(a.f)
        noteTime(t, nil)
        if a.k == "boss" and not bossMap[k] then
          local e = entries()[k]
          local dispName = (e and e.n) or a.n or k
          bossMap[k] = {
            id = k, key = e and k or nil,
            floorId = a.f, u = a.u, v = a.v, kind = "boss",
            title = dispName,
            firstT = t, lastT = t, kills = tonumber(char and char.kills and char.kills[dispName]) or 1,
            why = whyForKey(k, chName),
          }
        end
      else
        if not chData.wings then genericVisit = true end
        noteTime(t, nil)
      end
    end
  end
  if genericVisit and not anyVisit then
    markFloor(chData.defaultFloor)
  end
  if anyVisit and runs == 0 then runs = 1 end

  -- Finalize status strings
  local memories = {}
  for _, bm in pairs(bossMap) do
    local parts = {}
    parts[#parts + 1] = (bm.kills or 1) > 1 and string.format(L["Defeated %d times"], bm.kills) or L["Defeated"]
    if bm.lastT and bm.lastT > 0 then parts[#parts + 1] = ns.Lang.Date(bm.lastT) end
    if bm.lv then parts[#parts + 1] = string.format(L["level %d"], bm.lv) end
    bm.status = table.concat(parts, " · ")
    memories[#memories + 1] = bm
  end
  for _, vm in pairs(visitMap) do
    local parts = {}
    parts[#parts + 1] = (vm.count or 1) > 1 and string.format(L["Visited %d times"], vm.count) or L["Visited"]
    if vm.lastT and vm.lastT > 0 then parts[#parts + 1] = ns.Lang.Date(vm.lastT) end
    if vm.lv then parts[#parts + 1] = string.format(L["level %d"], vm.lv) end
    vm.status = table.concat(parts, " · ")
    memories[#memories + 1] = vm
  end
  for _, om in ipairs(otherMems) do memories[#memories + 1] = om end

  -- Summary string (UC4)
  local summaryText
  if not anyVisit then
    summaryText = L["Not yet entered"]
  else
    local parts = {}
    if firstT and firstT > 0 then parts[#parts + 1] = string.format(L["First entered %s"], ns.Lang.Date(firstT)) end
    if runs > 0 then parts[#parts + 1] = string.format(runs == 1 and L["%d run"] or L["%d runs"], runs) end
    if clears > 0 then parts[#parts + 1] = string.format(clears == 1 and L["%d clear"] or L["%d clears"], clears) end
    if lastLv or firstLv then parts[#parts + 1] = string.format(L["Lv %d"], lastLv or firstLv) end
    summaryText = parts[1] and table.concat(parts, " · ") or L["Entered"]
  end

  return {
    visited = visitedFloors,
    anyVisit = anyVisit,
    memories = memories,
    summary = summaryText,
  }
end

local function spreadPins(pins, mapW, mapH)
  -- Deterministic pixel-space de-overlap so clickable PIN_HIT (18x18) pin buttons never collide.
  local w = math.max(180, mapW or 300)
  local h = math.max(120, mapH or 200)
  local sep = PIN_HIT + 2
  local minX, maxX = 12, w - 12
  local minY, maxY = 12, h - 12
  local out, placed = {}, {}

  local function free(px, py)
    if px < minX or px > maxX or py < minY or py > maxY then return false end
    for _, q in ipairs(placed) do
      if math.abs(px - q[1]) < sep and math.abs(py - q[2]) < sep then return false end
    end
    return true
  end

  for _, p in ipairs(pins) do
    local bx = math.max(minX, math.min(maxX, p.u * w))
    local by = math.max(minY, math.min(maxY, p.v * h))
    local px, py = bx, by
    if not free(px, py) then
      local foundSpot = false
      for ring = 1, 5 do
        local rad = sep * ring
        local steps = 6 * ring + 2
        for s = 0, steps - 1 do
          local ang = s * (2 * math.pi / steps)
          local cx = bx + math.cos(ang) * rad
          local cy = by + math.sin(ang) * rad
          if free(cx, cy) then
            px, py, foundSpot = cx, cy, true
            break
          end
        end
        if foundSpot then break end
      end
    end
    placed[#placed + 1] = { px, py }
    local copy = {}
    for k, val in pairs(p) do copy[k] = val end
    copy.du, copy.dv = px / w, py / h
    out[#out + 1] = copy
  end
  return out
end

local function atlasPinsForFloor(ck, chData, floorId, undiscOnly, state)
  local idx = ns.Book and ns.Book.Index and ns.Book.Index() or nil
  local store = ns.Collection and ns.Collection.Store and ns.Collection.Store() or nil
  local have = (store and store.found) or {}
  local keys = idx and idx.chapters and idx.chapters[ck] and idx.chapters[ck].keys or {}
  local raw, undiscTotal = {}, 0
  local chName = chapterTitle(ck, chData)
  local floorName = DM.FloorName(floorId) or chName
  local blankKinds = {
    npc = L["Someone"], boss = L["Someone"], subzone = L["A place"], dungeon = L["A place"],
    item = L["An item"], quest = L["A quest"],
  }
  local blankKindKey = { npc = "people", boss = "people", subzone = "places", dungeon = "places", item = "items", quest = "quests" }

  local emitted = {}
  for _, k in ipairs(keys) do
    local a = chData.anchors[k]
    if a and a.f == floorId then
      local e = entries()[k]
      if e then
        emitted[k] = true
        local isFound = have[k] ~= nil
        local isHeard = isFound and ns.Voice and ns.Voice.Heard and ns.Voice.Heard(k)
        local stateName = not isFound and "unfound" or (isHeard and "heard" or "found")
        if stateName == "unfound" then undiscTotal = undiscTotal + 1 end
        if not undiscOnly or stateName == "unfound" then
          local why
          if stateName == "unfound" then
            why = string.format(L["Explore %s."], floorName) .. " " .. (ns.Book and ns.Book.BlankHint and ns.Book.BlankHint(blankKindKey[e.t] or "places") or "")
          else
            local sl = ns.Page and ns.Page.Storyline and ns.Page.Storyline(k)
            why = (sl and (L["Storyline"] .. ": " .. sl.name)) or (e.h and e.h ~= "" and e.h) or chName
          end
          raw[#raw + 1] = {
            id = k, key = k, floorId = floorId, u = a.u, v = a.v,
            state = stateName, kind = stateName,
            title = stateName == "unfound" and (blankKinds[e.t] or L["Undiscovered"]) or e.n,
            status = stateName == "unfound" and L["Not found yet"] or (stateName == "heard" and L["Heard"] or L["Found"]),
            why = why,
          }
        end
      end
    end
  end

  local char = ns.Journey and ns.Journey.Char and ns.Journey.Char() or nil
  local seenBoss = char and char.seen and char.seen.boss or {}
  local activeMems = {}
  for _, mem in ipairs((state and state.memories) or {}) do
    if mem.id then activeMems[mem.id] = mem end
  end
  local floorVisited = state and state.visited and state.visited[floorId]
  local anchorKeys = {}
  for k, a in pairs(chData.anchors or {}) do
    if a.f == floorId and not emitted[k] then anchorKeys[#anchorKeys + 1] = k end
  end
  table.sort(anchorKeys)
  for _, k in ipairs(anchorKeys) do
    local a = chData.anchors[k]
    local e = entries()[k]
    local mem = activeMems[k]
    local isBoss = a.k == "boss"
    local isDone = have[k] ~= nil or (mem ~= nil)
    if not isDone and isBoss and a.n and seenBoss[a.n] then isDone = true end
    if not isDone and (a.k == "subzone" or a.k == "dungeon") and floorVisited then isDone = true end
    local isHeard = isDone and e ~= nil and ns.Voice and ns.Voice.Heard and ns.Voice.Heard(k)
    local stateName = not isDone and "unfound" or (isHeard and "heard" or "found")
    if stateName == "unfound" then undiscTotal = undiscTotal + 1 end
    if not undiscOnly or stateName == "unfound" then
      local why
      if stateName == "unfound" then
        why = string.format(L["Explore %s."], floorName) .. " " .. (ns.Book and ns.Book.BlankHint and ns.Book.BlankHint(blankKindKey[a.k] or "places") or "")
      else
        local sl = e and ns.Page and ns.Page.Storyline and ns.Page.Storyline(k)
        why = (sl and (L["Storyline"] .. ": " .. sl.name)) or (e and e.h and e.h ~= "" and e.h) or chName
      end
      local dispName = (e and e.n) or a.n or floorName
      local doneStatus = isHeard and L["Heard"] or (have[k] and L["Found"] or (isBoss and L["Defeated"] or L["Visited"]))
      raw[#raw + 1] = {
        id = k, key = e and k or nil, floorId = floorId, u = a.u, v = a.v,
        state = stateName, kind = stateName,
        title = stateName == "unfound" and (blankKinds[a.k] or L["Undiscovered"]) or dispName,
        status = stateName == "unfound" and L["Not found yet"] or doneStatus,
        why = why,
      }
    end
  end

  local rank = { unfound = 1, found = 2, heard = 3 }
  table.sort(raw, function(a, b)
    if a.state ~= b.state then return rank[a.state] < rank[b.state] end
    return a.id < b.id
  end)
  return raw, undiscTotal
end

-- Pin art & interactive widget ---------------------------------------------------------------------------------------

local function createPinButton(parent, onSelect)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(PIN_HIT, PIN_HIT)
  local disc = T.HasTexture(T.DISC)
  local function piece(layer, sub, size, role)
    local t = b:CreateTexture(nil, layer, nil, sub)
    if disc then t:SetTexture(T.DISC) else t:SetColorTexture(1, 1, 1, 1) end
    t:SetPoint("CENTER")
    t:SetSize(size, size)
    t:SetVertexColor(T.rgba(T.color[role]))
    return t
  end
  b.selRing = piece("BACKGROUND", 0, 20, "gold")
  b.selRing:Hide()
  b.shadow = piece("BACKGROUND", 1, 15, "mapBead")
  b.core = piece("ARTWORK", 1, 10, "gold")
  b.tick = T.HeardTick(b, 9, "OVERLAY")
  b.tick:Hide()
  b.qmark = ink(b:CreateFontString(nil, "OVERLAY", T.font.small), "inkLight", "CENTER")
  b.qmark:SetPoint("CENTER", 0, 0)
  b.qmark:SetText("?")
  b.qmark:Hide()
  b.dashes = {}
  for i = 1, DASHES do
    local d = T.Area(b, "gold", "ARTWORK")
    local ang = (i - 1) * 2 * math.pi / DASHES
    d:SetSize(2.5, 2.5)
    d:SetPoint("CENTER", b, "CENTER", math.cos(ang) * 7, math.sin(ang) * 7)
    b.dashes[i] = d
  end
  local hl = b:CreateTexture(nil, "HIGHLIGHT")
  hl:SetPoint("CENTER")
  hl:SetSize(22, 22)
  if disc then hl:SetTexture(T.DISC) end
  hl:SetVertexColor(1, 0.92, 0.65, 0.35)

  b:SetScript("OnClick", function(self)
    if self.pin and onSelect then onSelect(self.pin, self) end
  end)
  b:SetScript("OnEnter", function(self)
    local p = self.pin
    if not p then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(esc(p.title))
    if p.status and p.status ~= "" then T.Tip(esc(p.status), p.state == "heard" and "tipGood" or "tipText") end
    if p.why and p.why ~= "" then T.Tip(esc(p.why), "tipDim", true) end
    T.Tip(L["Click for details"], "tipDim", true)
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  return b
end

local function stylePin(b, p, selected)
  b.pin = p
  local isUnfound = p.kind == "unfound"
  b.selRing:SetShown(selected and true or false)
  b.shadow:SetShown(not isUnfound)
  b.core:SetShown(not isUnfound)
  b.tick:SetShown(p.kind == "heard")
  b.qmark:SetShown(isUnfound)
  for _, d in ipairs(b.dashes) do d:SetShown(isUnfound) end
  if not isUnfound then
    local role = "gold"
    local sz = 10
    if p.kind == "heard" then role = "dotGreen"; sz = 10
    elseif p.kind == "found" then role = "waxHi"; sz = 10
    elseif p.kind == "boss" then role = "waxHi"; sz = 12
    elseif p.kind == "quest" then role = "inkLink"; sz = 10
    elseif p.kind == "death" then role = "inkWarn"; sz = 9 end
    b.core:SetSize(sz, sz)
    b.core:SetVertexColor(T.rgba(T.color[role]))
    b.shadow:SetSize(sz + 5, sz + 5)
  end
end

local function createPopover(parent, w)
  local pop = T.Backdrop(CreateFrame("Frame", nil, parent, T.BACKDROP_TEMPLATE), "paper")
  pop:SetFrameLevel((tonumber((parent:GetFrameLevel())) or 1) + 12)
  pop:EnableMouse(true)
  local bg = pop:CreateTexture(nil, "BACKGROUND", nil, 0)
  bg:SetColorTexture(0.933, 0.875, 0.737, 0.97)
  bg:SetPoint("TOPLEFT", 3, -3)
  bg:SetPoint("BOTTOMRIGHT", -3, 3)
  pop:SetSize(224, 128)

  local close = T.Button(pop, "×", "paper")
  close:SetSize(20, 20)
  close:SetPoint("TOPRIGHT", -6, -6)
  pop.closeButton = close

  pop.title = ink(pop:CreateFontString(nil, "OVERLAY", T.font.body), "inkAccent")
  pop.title:SetPoint("TOPLEFT", 10, -8)
  pop.title:SetPoint("RIGHT", close, "LEFT", -4, 0)
  if pop.title.SetMaxLines then pop.title:SetMaxLines(2) end

  pop.status = ink(pop:CreateFontString(nil, "OVERLAY", T.font.small), "inkNote")
  pop.status:SetPoint("TOPLEFT", pop.title, "BOTTOMLEFT", 0, -4)
  pop.status:SetPoint("RIGHT", pop, "RIGHT", -10, 0)

  pop.why = ink(pop:CreateFontString(nil, "OVERLAY", T.font.small), "ink")
  pop.why:SetPoint("TOPLEFT", pop.status, "BOTTOMLEFT", 0, -4)
  pop.why:SetPoint("RIGHT", pop, "RIGHT", -10, 0)
  if pop.why.SetMaxLines then pop.why:SetMaxLines(3) end

  pop.readBtn = T.Button(pop, L["Read Page"], "paper")
  pop.readBtn:SetHeight(22)
  fitBtn(pop.readBtn, 72, 18)
  pop.readBtn:SetPoint("BOTTOMLEFT", 10, 8)

  pop.listenBtn = T.Button(pop, L["Listen"], "primary")
  pop.listenBtn:SetHeight(22)
  fitBtn(pop.listenBtn, 68, 18)
  pop.listenBtn:SetPoint("LEFT", pop.readBtn, "RIGHT", 6, 0)

  pop:Hide()
  return pop
end

local function layoutPopover(w, pin, pinBtn)
  local pop = w.popover
  if not (pop and pin) then
    if pop then pop:Hide() end
    return
  end
  pop.title:SetText(esc(pin.title))
  pop.status:SetText(esc(pin.status or ""))
  pop.why:SetText(esc(pin.why or ""))

  local key = pin.kind ~= "unfound" and pin.key and entries()[pin.key] and pin.key or nil
  local canRead = key ~= nil
  local canListen = key ~= nil and ns.UI and ns.UI.StoryAudio and ns.UI.StoryAudio(key) ~= nil
  pop.readBtn:SetShown(canRead)
  pop.listenBtn:SetShown(canListen)
  if canRead then
    pop.readBtn:SetScript("OnClick", function()
      DM.HideBigMap()
      if ns.UI and ns.UI.OpenChronicle then ns.UI.OpenChronicle(key, "road") end
    end)
  end
  if canListen then
    local playing = ns.UI.IsPlayingTarget and ns.UI.IsPlayingTarget(ns.UI.EntryTarget(key))
    pop.listenBtn:SetText(playing and L["Stop"] or L["Listen"])
    fitBtn(pop.listenBtn, 68, 18)
    pop.listenBtn:ClearAllPoints()
    if canRead then
      pop.listenBtn:SetPoint("LEFT", pop.readBtn, "RIGHT", 6, 0)
    else
      pop.listenBtn:SetPoint("BOTTOMLEFT", 10, 8)
    end
    pop.listenBtn:SetScript("OnClick", function()
      local isPlaying = ns.UI.IsPlayingTarget and ns.UI.IsPlayingTarget(ns.UI.EntryTarget(key))
      if isPlaying then ns.UI.StopAll(true) else ns.UI.PlayEntry(key) end
      layoutPopover(w, pin, pinBtn)
    end)
  end

  local th = tonumber(pop.title.GetStringHeight and pop.title:GetStringHeight()) or 16
  local sh = (pin.status and pin.status ~= "") and (tonumber(pop.status.GetStringHeight and pop.status:GetStringHeight()) or 14) or 0
  local wh = (pin.why and pin.why ~= "") and (tonumber(pop.why.GetStringHeight and pop.why:GetStringHeight()) or 14) or 0
  local btnH = (canRead or canListen) and 30 or 6
  local h = math.max(74, math.min(170, 14 + th + sh + wh + btnH + 14))
  local mapW = w.map.w or 300
  local pw = math.min(236, math.max(176, mapW - 16))
  pop:SetSize(pw, h)
  pop:ClearAllPoints()
  -- Place on opposite side of the pin inside the map canvas so the pin stays uncovered
  local u = pin.du or pin.u or 0.5
  if u > 0.52 then
    pop:SetPoint("BOTTOMLEFT", w.map, "BOTTOMLEFT", 8, 8)
  else
    pop:SetPoint("BOTTOMRIGHT", w.map, "BOTTOMRIGHT", -8, 8)
  end
  pop:Show()
end

-- Public Widget API --------------------------------------------------------------------------------------------------

function DM.CreateWidget(parent, opts)
  opts = opts or {}
  local w = CreateFrame("Frame", nil, parent)
  w.opts = opts
  w.mode = "journey"
  w.undiscOnly = false
  w.floorTabs = {}
  w.pinPool = {}
  w.legendItems = {}

  -- Mode toggle row: [My Journey | Lore Atlas] + [Undiscovered (N)]
  w.modeBar = CreateFrame("Frame", nil, w)
  w.modeBar:SetHeight(24)
  local onDark = opts.large and true or false
  w.journeyTab = makeChip(w.modeBar, function()
    w.mode = "journey"
    w.selectedId = nil
    DM.RefreshWidget(w)
  end, onDark)
  w.atlasTab = makeChip(w.modeBar, function()
    w.mode = "atlas"
    w.selectedId = nil
    DM.RefreshWidget(w)
  end, onDark)
  w.undiscChip = makeChip(w.modeBar, function()
    w.undiscOnly = not w.undiscOnly
    w.selectedId = nil
    DM.RefreshWidget(w)
  end, onDark)
  w.undiscChip:Hide()

  -- Floor / Wing tabs row
  w.floorBar = CreateFrame("Frame", nil, w)
  w.floorBar:SetHeight(24)

  -- Map canvas via JourneyMap
  local m = ns.JourneyMap.Create(w, {
    large = opts.large,
    onExpand = opts.onExpand,
  })
  m.wholeButton:Hide()
  m.prevButton:Hide()
  m.nextButton:Hide()
  m.caption:Hide()
  if m.captionBar then m.captionBar:Hide() end
  for _, t in ipairs({ m.glow, m.ring, m.pulseRing, m.startRing, m.endRing, m.linkRing, m.cap }) do
    if t then t:Hide() end
  end
  w.map = m

  -- Unvisited Soft Sepia status cue inside map
  w.unvisitedBadge = T.Backdrop(CreateFrame("Frame", nil, m.hud, T.BACKDROP_TEMPLATE), "paper")
  local ubg = T.Fill(w.unvisitedBadge:CreateTexture(nil, "BACKGROUND"), "cardFill")
  ubg:SetPoint("TOPLEFT", 2, -2)
  ubg:SetPoint("BOTTOMRIGHT", -2, 2)
  w.unvisitedText = ink(w.unvisitedBadge:CreateFontString(nil, "OVERLAY", T.font.small), "inkNote", "CENTER")
  w.unvisitedText:SetPoint("CENTER")
  w.unvisitedText:SetText(L["Not yet entered"])
  w.unvisitedBadge:SetSize(math.max(110, math.ceil((T.TextWidth(w.unvisitedText) or 90) + 18)), 22)
  w.unvisitedBadge:SetPoint("TOP", m.hud, "TOP", 0, -8)
  w.unvisitedBadge:Hide()

  -- Pin layer over map surface
  w.pinsLayer = CreateFrame("Frame", nil, m.surface)
  w.pinsLayer:SetAllPoints()
  w.pinsLayer:SetFrameLevel((tonumber((m.surface:GetFrameLevel())) or 1) + 6)
  w.pinsLayer:SetScript("OnSizeChanged", function() DM.PlacePins(w) end)

  -- Popover
  w.popover = createPopover(m.hud, w)
  w.popover.closeButton:SetScript("OnClick", function()
    w.selectedId = nil
    w.popover:Hide()
    DM.PlacePins(w)
  end)

  -- Footer: run summary + legend swatches
  local footRole = onDark and "muted" or "inkNote"
  w.summary = ink(w:CreateFontString(nil, "OVERLAY", T.font.small), footRole)
  w.legendBar = CreateFrame("Frame", nil, w)
  w.legendBar:SetHeight(18)
  for i = 1, 3 do
    local sw = CreateFrame("Frame", nil, w.legendBar)
    sw:SetSize(12, 12)
    local d = sw:CreateTexture(nil, "ARTWORK")
    if T.HasTexture(T.DISC) then d:SetTexture(T.DISC) else d:SetColorTexture(1, 1, 1, 1) end
    d:SetAllPoints()
    local tick = T.HeardTick(sw, 8, "OVERLAY")
    tick:Hide()
    local dashes = {}
    for j = 1, 6 do
      local da = T.Area(sw, "gold", "ARTWORK")
      local ang = (j - 1) * 2 * math.pi / 6
      da:SetSize(2, 2)
      da:SetPoint("CENTER", sw, "CENTER", math.cos(ang) * 4.5, math.sin(ang) * 4.5)
      da:Hide()
      dashes[j] = da
    end
    local lbl = ink(w.legendBar:CreateFontString(nil, "OVERLAY", T.font.small), footRole)
    w.legendItems[i] = { frame = sw, dot = d, tick = tick, dashes = dashes, text = lbl }
  end

  return w
end

function DM.PlacePins(w)
  if not (w and w.map and w.pins) then return end
  local m = w.map
  local W, H = (m.w or 1) * (m.zoom or 1), (m.h or 1) * (m.zoom or 1)
  local selectedPin, selectedBtn
  for i, p in ipairs(w.pins) do
    local b = w.pinPool[i]
    if not b then
      b = createPinButton(w.pinsLayer, function(pin, btn)
        w.selectedId = pin.id
        DM.PlacePins(w)
        layoutPopover(w, pin, btn)
      end)
      w.pinPool[i] = b
    end
    local sel = (w.selectedId ~= nil and p.id == w.selectedId)
    stylePin(b, p, sel)
    b:ClearAllPoints()
    b:SetPoint("CENTER", w.pinsLayer, "TOPLEFT", (p.du or p.u) * W, -(p.dv or p.v) * H)
    b:Show()
    if sel then selectedPin, selectedBtn = p, b end
  end
  for i = #w.pins + 1, #w.pinPool do
    w.pinPool[i].pin = nil
    w.pinPool[i]:Hide()
  end
  if selectedPin then layoutPopover(w, selectedPin, selectedBtn) else w.popover:Hide() end
end

local function applyTileStyle(m, visited)
  for _, list in ipairs({ m.tiles, m.overlays }) do
    for _, t in ipairs(list or {}) do
      if t.SetDesaturated then t:SetDesaturated(not visited) end
      if visited then
        t:SetVertexColor(1, 1, 1, 1)
      else
        t:SetVertexColor(SEPIA[1], SEPIA[2], SEPIA[3], 1)
      end
    end
  end
end

function DM.RefreshWidget(w, ck, x, y, maxW, maxH)
  if not w then return end
  ck = ck or w.ck
  x = x or w.x or 0
  y = y or w.y or 0
  maxW = maxW or w.maxW or 360
  maxH = maxH or w.maxH or 400
  local chData = DM.ForChapter(ck)
  if not chData then w:Hide(); return end

  local prevCk = w.ck
  w.ck, w.x, w.y, w.maxW, w.maxH = ck, x, y, maxW, maxH
  if prevCk ~= ck then
    w.mode = "journey"
    w.undiscOnly = false
    w.selectedId = nil
  end
  local state = collectChapterState(ck)
  w.state = state

  -- Pick default floor (first visited floor with memories, else first visited floor, else defaultFloor)
  if not w.floorId or DM.ChapterOfFloor(w.floorId) ~= ck then
    local memFloors = {}
    for _, mem in ipairs(state.memories or {}) do
      if mem.floorId then memFloors[mem.floorId] = true end
    end
    local pick
    for _, fl in ipairs(chData.floors) do
      if state.visited[fl.id] and memFloors[fl.id] then pick = fl.id; break end
    end
    if not pick then
      for _, fl in ipairs(chData.floors) do
        if state.visited[fl.id] then pick = fl.id; break end
      end
    end
    w.floorId = pick or chData.defaultFloor
  end

  local curFloor = floorById(chData, w.floorId)
  w.floorId = curFloor.id

  -- Layout mode bar
  w.modeBar:ClearAllPoints()
  w.modeBar:SetPoint("TOPLEFT", w, "TOPLEFT", 0, 0)
  w.modeBar:SetWidth(maxW)
  setChip(w.journeyTab, L["My Journey"], w.mode == "journey", false)
  setChip(w.atlasTab, L["Lore Atlas"], w.mode == "atlas", false)
  w.journeyTab:ClearAllPoints()
  w.journeyTab:SetPoint("TOPLEFT", 0, 0)
  w.atlasTab:ClearAllPoints()
  w.atlasTab:SetPoint("LEFT", w.journeyTab, "RIGHT", 6, 0)

  local allFloorPins, undiscCount = atlasPinsForFloor(ck, chData, curFloor.id, w.undiscOnly, state)
  if w.mode == "atlas" and undiscCount > 0 then
    setChip(w.undiscChip, string.format(L["Undiscovered (%d)"], undiscCount), w.undiscOnly, false)
    w.undiscChip:ClearAllPoints()
    w.undiscChip:SetPoint("TOPRIGHT", w.modeBar, "TOPRIGHT", 0, 0)
    w.undiscChip:Show()
  else
    w.undiscChip:Hide()
  end

  -- Layout floor/wing tabs (wrapping cleanly if > 4 floors like SFK)
  local fy = 26
  local hasFloors = #chData.floors > 1
  w.floorBar:SetShown(hasFloors)
  local floorBarH = 0
  if hasFloors then
    w.floorBar:ClearAllPoints()
    w.floorBar:SetPoint("TOPLEFT", w, "TOPLEFT", 0, -fy)
    w.floorBar:SetWidth(maxW)
    local fx, frow = 0, 0
    for i, fl in ipairs(chData.floors) do
      local tb = w.floorTabs[i]
      if not tb then
        tb = makeChip(w.floorBar, function(self)
          w.floorId = self.floorId
          w.selectedId = nil
          DM.RefreshWidget(w)
        end, w.opts.large)
        w.floorTabs[i] = tb
      end
      tb.floorId = fl.id
      local fLabel = (#chData.floors <= 4 and chData.wings) and L[fl.name]
        or (tostring(i) .. " · " .. L[fl.name])
      local fVisited = (state.visited[fl.id] or ns.previewMapsFull) and true or false
      setChip(tb, fLabel, fl.id == w.floorId, not fVisited)
      local bw = tb:GetWidth() or 70
      if fx > 0 and fx + bw > maxW then fx, frow = 0, frow + 24 end
      tb:ClearAllPoints()
      tb:SetPoint("TOPLEFT", fx, -frow)
      tb:Show()
      fx = fx + bw + 4
    end
    for i = #chData.floors + 1, #w.floorTabs do w.floorTabs[i]:Hide() end
    floorBarH = frow + 24
    w.floorBar:SetHeight(floorBarH)
  else
    for _, tb in ipairs(w.floorTabs) do tb:Hide() end
  end

  local mapTop = fy + floorBarH + 4
  local footH = 38
  local capW = w.opts.large and maxW or math.min(maxW, 430)
  local mapW = math.max(190, math.min(capW, math.floor((maxH - mapTop - footH) / ASPECT)))
  local mapH = math.floor(mapW * ASPECT)

  w:ClearAllPoints()
  w:SetPoint("TOPLEFT", w:GetParent(), "TOPLEFT", x, -y)
  w:SetSize(maxW, mapTop + mapH + footH)

  local m = w.map
  ns.JourneyMap.SetWidth(m, mapW)
  m:ClearAllPoints()
  m:SetPoint("TOPLEFT", w, "TOPLEFT", 0, -mapTop)
  m:Show()

  local floorVisited = (state.visited[curFloor.id] or ns.previewMapsFull) and true or false
  local focusSpot = {
    zoneName = L[curFloor.name] or curFloor.name,
    spot = { zone = curFloor.id, zx = 0.5, zy = 0.5 },
    ev = { t = 0 },
    title = "",
  }
  ns.JourneyMap.Focus(m, {}, focusSpot, false, false)
  for _, t in ipairs({ m.glow, m.ring, m.pulseRing, m.startRing, m.endRing, m.linkRing, m.cap }) do
    if t then t:Hide() end
  end
  applyTileStyle(m, floorVisited)
  w.unvisitedBadge:SetShown(not floorVisited)

  -- Pins for active mode (spread in actual pixel coordinates so HIT boxes never overlap)
  local activePins = {}
  if w.mode == "journey" then
    if floorVisited then
      local raw = {}
      for _, mem in ipairs(state.memories) do
        if mem.floorId == curFloor.id then raw[#raw + 1] = mem end
      end
      activePins = spreadPins(raw, mapW, mapH)
    end
  else
    activePins = spreadPins(allFloorPins, mapW, mapH)
  end
  w.pins = activePins
  DM.PlacePins(w)

  -- Footer: run summary + legend
  w.summary:ClearAllPoints()
  w.summary:SetPoint("TOPLEFT", w, "TOPLEFT", 0, -(mapTop + mapH + 6))
  w.summary:SetWidth(mapW)
  w.summary:SetText(esc(state.summary))

  w.legendBar:ClearAllPoints()
  w.legendBar:SetPoint("TOPLEFT", w, "TOPLEFT", 0, -(mapTop + mapH + 22))
  w.legendBar:SetWidth(mapW)
  local specs
  if w.mode == "journey" then
    specs = {
      { role = "waxHi", label = L["Boss defeated"] },
      { role = "gold", label = L["Visited"] },
      { role = "inkLink", label = L["Quest"] },
    }
  else
    specs = {
      { role = "dotGreen", tick = true, label = L["Heard"] },
      { role = "waxHi", label = L["Found"] },
      { unfound = true, label = L["Not found yet"] },
    }
  end
  local lx = 0
  for i, it in ipairs(w.legendItems) do
    local sp = specs[i]
    it.frame:SetShown(sp ~= nil)
    it.text:SetShown(sp ~= nil)
    if sp then
      it.dot:SetShown(not sp.unfound)
      it.tick:SetShown(sp.tick == true)
      for _, da in ipairs(it.dashes) do da:SetShown(sp.unfound == true) end
      if sp.role then it.dot:SetVertexColor(T.rgba(T.color[sp.role])) end
      it.text:SetText(sp.label)
      it.frame:ClearAllPoints()
      it.frame:SetPoint("TOPLEFT", lx, 0)
      it.text:ClearAllPoints()
      it.text:SetPoint("TOPLEFT", lx + 16, 0)
      lx = lx + 16 + math.ceil(T.TextWidth(it.text) or 48) + 12
    end
  end

  w:Show()
  -- Keep Bigger Map synced if currently open on this chapter
  if not w.opts.large and DM.bigWin and DM.bigWin:IsShown() and DM.bigWin.widget then
    local bw = DM.bigWin.widget
    if bw.ck == ck then
      bw.mode, bw.floorId, bw.undiscOnly, bw.selectedId = w.mode, w.floorId, w.undiscOnly, w.selectedId
      DM.RefreshBigMap()
    end
  end
end

-- Bigger Map modal for Dungeons --------------------------------------------------------------------------------------

function DM.RefreshBigMap()
  local win = DM.bigWin
  if not (win and win:IsShown() and win.widget) then return end
  local ck = win.widget.ck or (ns.Road and ns.Road.chapter)
  local chData = DM.ForChapter(ck)
  if not chData then win:Hide(); return end
  local sw, sh = tonumber((UIParent:GetWidth())) or 1024, tonumber((UIParent:GetHeight())) or 768
  local mapW = math.floor(math.max(420, math.min(sw - 100, (sh - 180) / ASPECT)))
  local topPad = (#chData.floors > 1) and 86 or 58
  local winW = mapW + 28
  local winH = math.floor(mapW * ASPECT) + topPad + 44
  win:SetSize(winW, winH)
  T.PlaceMovable(win)
  if win.titleText then win.titleText:SetText(esc(chapterTitle(ck, chData))) end
  DM.RefreshWidget(win.widget, ck, 14, 34, mapW, winH - 42)
end

local function panelEscapes(on)
  local list = _G.UISpecialFrames
  if type(list) ~= "table" then return end
  for i = #list, 1, -1 do
    if list[i] == "LoreForeverFrame" then table.remove(list, i) end
  end
  if on then table.insert(list, "LoreForeverFrame") end
end

function DM.ShowBigMap(ck)
  ck = ck or (ns.Road and ns.Road.chapter)
  local chData = DM.ForChapter(ck)
  if not chData then return false end
  if not DM.bigWin then
    local win = T.Window("LoreForeverDungeonMapWindow", UIParent, chapterTitle(ck, chData))
    win:SetFrameStrata("DIALOG")
    if win.SetToplevel then win:SetToplevel(true) end
    win:EnableMouse(true)
    win:Hide()
    win.closeButton:SetScript("OnClick", function() win:Hide() end)
    win:SetScript("OnShow", function() panelEscapes(false) end)
    win:SetScript("OnHide", function()
      GameTooltip:Hide()
      if C_Timer and C_Timer.After then
        C_Timer.After(0, function() if not win:IsShown() then panelEscapes(true) end end)
      else
        panelEscapes(true)
      end
    end)
    if type(_G.UISpecialFrames) == "table" then table.insert(UISpecialFrames, "LoreForeverDungeonMapWindow") end
    T.Movable(win, "dungeonBigMap")
    win.widget = DM.CreateWidget(win, { large = true })
    DM.bigWin = win
  end
  local src = ns.Road and ns.Road.view and ns.Road.view.dungeonMap
  if src and src.ck == ck then
    DM.bigWin.widget.mode = src.mode
    DM.bigWin.widget.floorId = src.floorId
    DM.bigWin.widget.undiscOnly = src.undiscOnly
    DM.bigWin.widget.selectedId = src.selectedId
  else
    DM.bigWin.widget.mode = "journey"
    DM.bigWin.widget.floorId = nil
    DM.bigWin.widget.undiscOnly = false
    DM.bigWin.widget.selectedId = nil
  end
  DM.bigWin.widget.ck = ck
  DM.bigWin:Show()
  DM.RefreshBigMap()
  return true
end

function DM.HideBigMap()
  if DM.bigWin and DM.bigWin:IsShown() then DM.bigWin:Hide() end
end

-- Bidirectional jumps (UC6) ------------------------------------------------------------------------------------------

function DM.OpenChapter(ck, opts)
  opts = opts or {}
  if not DM.ForChapter(ck) then return false end
  if ns.UI and ns.UI.frame and not ns.UI.frame:IsShown() then ns.UI.frame:Show() end
  if ns.UI and ns.UI.ShowTab then ns.UI.ShowTab("road") end
  if ns.Road then
    ns.Road.backTo = opts.backTo
    ns.Road.Open(ck, true)
    local w = ns.Road.view and ns.Road.view.dungeonMap
    if w then
      w.mode = opts.mode or "atlas"
      if opts.floorId then w.floorId = opts.floorId end
      w.undiscOnly = false
      w.selectedId = opts.selectedId
      DM.RefreshWidget(w, ck)
    end
  end
  return true
end

function DM.OpenEntryOnMap(key, pageSnap)
  local a = DM.AnchorForKey(key)
  if not a then return false end
  local e = entries()[key]
  local label = pageSnap and e and string.format(L["Back to %s's page"], esc(e.n)) or L["Back to Page"]
  return DM.OpenChapter(a.ck, {
    mode = "atlas",
    floorId = a.floorId,
    selectedId = key,
    backTo = { tab = "found", page = pageSnap, label = label },
  })
end

-- Hook Journey.ShowBigMap cleanly with zero extra locals in Journey.lua
if ns.Journey and type(ns.Journey.ShowBigMap) == "function" then
  local origBigMap = ns.Journey.ShowBigMap
  ns.Journey.ShowBigMap = function(...)
    if ns.Road and ns.Road.ChapterOpen and ns.Road.ChapterOpen() and DM.ForChapter(ns.Road.chapter) then
      return DM.ShowBigMap(ns.Road.chapter)
    end
    return origBigMap(...)
  end
end
