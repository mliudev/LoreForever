-- Multi-Device Add-on Sync (Layer B PR 4, sa-multi-device-sync-design-spec-2026-12-21.md §3.2):
-- Folds Companion-delivered _G.LoreForeverCloudSync (from Interface/AddOns/LoreForever_Willo/CloudSync.lua)
-- into this character's local LoreForeverDB on login / /reload, matched strictly by authoritative UnitGUID("player").
--
-- Guarantees:
--   1. Atomic copy-then-swap: computes every merged table on fresh copies first, commits together, and never touches
--      LoreForeverDB.settings, world, texts, quests, history, questions, historyArchive, or collection.chars[key].new.
--   2. Zero double-counting (G-Counter CRDT): maintains char.originCounters[origin_id] per install origin (pointwise
--      max per origin, display = sum across origins for additive counters; pointwise max for derived words/heard).
--   3. Idempotent across repeated /reloads and N-machine ping-pong; prints Design Lead's approved single chat line
--      ONLY when remote progress from another computer actually folds into this character (mergedNew == true).
local _, ns = ...
local CloudSync = {}
ns.CloudSync = CloudSync

local L = ns.L
local T = ns.Theme

local MAX_EVENTS = 3600
local SEEN_BUCKETS = { "place", "npc", "mob", "boss", "book", "rare" }
local ADDITIVE_SCALARS = { "deaths", "online", "ride", "swim", "flown", "boats", "fish" }
local MAX_SCALARS = { "words", "heard" }
local ADDITIVE_MAPS = { "walk", "kinds", "ranks", "patrons", "inns", "flights", "time", "npcTalks", "levelTime" }
local GEAR_CAP = 40

local function try(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, a, b, c = pcall(fn, ...)
  if ok then return a, b, c end
end

local function isFinite(n)
  return type(n) == "number" and n == n and n > -math.huge and n < math.huge
end

local function round2(n)
  if not isFinite(n) or n <= 0 then return 0 end
  return math.floor(n * 100 + 0.5) / 100
end

local function validOrigin(s)
  return type(s) == "string" and #s >= 1 and #s <= 64
    and s:match("^[A-Za-z0-9_%.%:%-]+$") ~= nil and not s:find("%.%.", 1, true)
end

local function validGuid(s)
  return type(s) == "string" and s:match("^Player%-%d+%-[0-9A-Fa-f]+$") ~= nil
end

local function copyOf(v)
  if type(v) ~= "table" then return v end
  local out = {}
  for k, x in pairs(v) do out[k] = copyOf(x) end
  return out
end

local function generateOrigin()
  local parts = { "lf", tostring(math.floor(tonumber((try(time))) or 0)) }
  for _ = 1, 6 do
    parts[#parts + 1] = string.format("%04x", math.random(0, 65535))
  end
  return table.concat(parts, "-")
end

-- Stable per-install origin ID. Reuses LoreForeverDB.historyArchive.install when present so existing installs keep
-- the exact origin_id Companion PR 3 already uploaded under.
function CloudSync.EnsureOrigin()
  if type(LoreForeverDB) ~= "table" then return nil end
  if validOrigin(LoreForeverDB.syncOrigin) then
    return LoreForeverDB.syncOrigin
  end
  local archive = LoreForeverDB.historyArchive
  if type(archive) == "table" and validOrigin(archive.install) then
    LoreForeverDB.syncOrigin = archive.install
    return LoreForeverDB.syncOrigin
  end
  LoreForeverDB.syncOrigin = generateOrigin()
  return LoreForeverDB.syncOrigin
end

local function isQuestHeardClip(id)
  if type(id) ~= "string" then return true end
  if id:find("^questtext:") then return true end
  if ns.Voice and ns.Voice.ParseQuestClip then
    return ns.Voice.ParseQuestClip(id) ~= nil
  end
  local qid, part = id:match("^quest:(%d+)#(%a+):[mf]$")
  if not qid then qid, part = id:match("^quest:(%d+)#(%a+)$") end
  return qid ~= nil and (part == "detail" or part == "progress" or part == "complete" or part == "objectives")
end

local function foundTime(entry)
  if type(entry) ~= "string" then return 0 end
  local head = entry:match("^(%d+)")
  local n = tonumber(head)
  return (n and n > 0) and math.floor(n) or 0
end

local function eventKey(e)
  local detail = ""
  if e.id ~= nil then detail = tostring(e.id)
  elseif e.n ~= nil then detail = tostring(e.n)
  elseif e.z ~= nil then detail = tostring(e.z) end
  return tostring(math.floor(tonumber(e.t) or 0)) .. "|" .. tostring(e.k or "") .. "|" .. detail
end

local function countFields(tbl)
  local n = 0
  for _ in pairs(tbl) do n = n + 1 end
  return n
end

local function emptySlice()
  return { kills = {}, tally = {}, gearTenure = {} }
end

local function copyGearItem(raw)
  if isFinite(raw) and raw >= 0 then
    return { secs = round2(raw) }
  end
  if type(raw) ~= "table" then return nil end
  local secs = tonumber(raw.secs)
  if not isFinite(secs) or secs < 0 then return nil end
  local out = { secs = round2(secs) }
  if isFinite(raw.id) and raw.id > 0 then out.id = math.floor(raw.id) end
  if type(raw.n) == "string" and raw.n ~= "" then out.n = raw.n end
  if isFinite(raw.slot) and raw.slot >= 0 and raw.slot <= 30 then out.slot = math.floor(raw.slot) end
  if isFinite(raw.lvFrom) and raw.lvFrom >= 1 and raw.lvFrom <= 100 then out.lvFrom = math.floor(raw.lvFrom) end
  if isFinite(raw.lvTo) and raw.lvTo >= 1 and raw.lvTo <= 100 then out.lvTo = math.floor(raw.lvTo) end
  if isFinite(raw.tFrom) and raw.tFrom >= 0 then out.tFrom = math.floor(raw.tFrom) end
  if isFinite(raw.tTo) and raw.tTo >= 0 then out.tTo = math.floor(raw.tTo) end
  return out
end

local function minOpt(a, b)
  if a == nil then return b end
  if b == nil then return a end
  return math.min(a, b)
end

local function maxOpt(a, b)
  if a == nil then return b end
  if b == nil then return a end
  return math.max(a, b)
end

local function minPositiveOpt(a, b)
  local ap = a ~= nil and a > 0
  local bp = b ~= nil and b > 0
  if ap and bp then return math.min(a, b) end
  if ap then return a end
  if bp then return b end
  return a ~= nil and a or b
end

-- Exact parity with site/lib/addon-sync.js combineGearEntry (mode = "max" within an origin, "sum" across origins).
local function combineGear(prev, nextItem, mode)
  local p = copyGearItem(prev)
  local n = copyGearItem(nextItem)
  if not p then return n end
  if not n then return p end
  local pT, nT = tonumber(p.tTo) or 0, tonumber(n.tTo) or 0
  local pickNext = nT > pT or (nT == pT and tostring(n.n or "") > tostring(p.n or ""))
  local secs = mode == "sum" and round2((p.secs or 0) + (n.secs or 0)) or round2(math.max(p.secs or 0, n.secs or 0))
  local out = { secs = secs }
  out.id = pickNext and (n.id ~= nil and n.id or p.id) or (p.id ~= nil and p.id or n.id)
  out.n = pickNext and (n.n ~= nil and n.n or p.n) or (p.n ~= nil and p.n or n.n)
  out.slot = pickNext and (n.slot ~= nil and n.slot or p.slot) or (p.slot ~= nil and p.slot or n.slot)
  out.lvFrom = minOpt(p.lvFrom, n.lvFrom)
  out.lvTo = maxOpt(p.lvTo, n.lvTo)
  out.tFrom = minPositiveOpt(p.tFrom, n.tFrom)
  out.tTo = maxOpt(p.tTo, n.tTo)
  return out
end

local function gearChanged(before, after)
  if before == nil then return after ~= nil end
  if after == nil then return false end
  return (after.secs or 0) > (before.secs or 0)
    or (after.lvFrom ~= nil and (before.lvFrom == nil or after.lvFrom < before.lvFrom))
    or (after.lvTo ~= nil and (before.lvTo == nil or after.lvTo > before.lvTo))
    or (after.tFrom ~= nil and after.tFrom > 0 and (before.tFrom == nil or before.tFrom <= 0 or after.tFrom < before.tFrom))
    or (after.tTo ~= nil and (before.tTo == nil or after.tTo > before.tTo))
end

local function sanitizeSlice(raw)
  local s = emptySlice()
  if type(raw) ~= "table" then return s end
  if type(raw.kills) == "table" then
    for k, v in pairs(raw.kills) do
      if type(k) == "string" and k ~= "" and isFinite(v) and v > 0 then
        s.kills[k] = round2(v)
      end
    end
  end
  if type(raw.tally) == "table" then
    for _, sk in ipairs(ADDITIVE_SCALARS) do
      local v = raw.tally[sk]
      if isFinite(v) and v > 0 then s.tally[sk] = round2(v) end
    end
    for _, sk in ipairs(MAX_SCALARS) do
      local v = raw.tally[sk]
      if isFinite(v) and v > 0 then s.tally[sk] = round2(v) end
    end
    for _, mk in ipairs(ADDITIVE_MAPS) do
      local m = raw.tally[mk]
      if type(m) == "table" then
        local dst = {}
        local any = false
        for k, v in pairs(m) do
          local key = type(k) == "number" and tostring(math.floor(k)) or k
          if type(key) == "string" and key ~= "" and isFinite(v) and v > 0 then
            dst[key] = round2(v)
            any = true
          end
        end
        if any then s.tally[mk] = dst end
      end
    end
  end
  local gtRaw = raw.gearTenure
  if type(gtRaw) == "table" then
    local items = type(gtRaw.items) == "table" and gtRaw.items or gtRaw
    for k, v in pairs(items) do
      local key = type(k) == "number" and tostring(math.floor(k)) or k
      if type(key) == "string" and key ~= "" then
        local it = copyGearItem(v)
        if it and ((it.secs or 0) > 0 or it.id ~= nil) then
          s.gearTenure[key] = it
        end
      end
    end
  end
  return s
end

-- Snapshot a character's existing display counters as a single origin slice (for pre-PR-4 baseline bootstrap).
local function snapshotDisplayCounters(c)
  return sanitizeSlice({
    kills = type(c.kills) == "table" and c.kills or {},
    tally = type(c.tally) == "table" and c.tally or {},
    gearTenure = type(c.gearTenure) == "table" and c.gearTenure.items or {},
  })
end

-- Seed char.originCounters[myOrigin] once for characters created before Layer B PR 4.
function CloudSync.BootstrapOrigin(c)
  if type(c) ~= "table" then return nil end
  local myOrigin = CloudSync.EnsureOrigin()
  if not myOrigin then return nil end
  if type(c.originCounters) ~= "table" then
    c.originCounters = { [myOrigin] = snapshotDisplayCounters(c) }
  elseif type(c.originCounters[myOrigin]) ~= "table" then
    -- Existing multi-origin table that somehow lacks myOrigin: start empty so remote slices are never double-counted.
    c.originCounters[myOrigin] = emptySlice()
  end
  return myOrigin
end

-- Sum all origins EXCEPT `skipOrigin` (nil = sum every origin).
local function sumOrigins(originCounters, skipOrigin)
  local kills, tally, gear = {}, {}, {}
  for _, mk in ipairs(ADDITIVE_MAPS) do tally[mk] = {} end
  for oid, slice in pairs(originCounters) do
    if oid ~= skipOrigin and type(slice) == "table" then
      if type(slice.kills) == "table" then
        for k, v in pairs(slice.kills) do
          if type(k) == "string" and isFinite(v) and v > 0 then
            kills[k] = round2((kills[k] or 0) + v)
          end
        end
      end
      if type(slice.tally) == "table" then
        for _, sk in ipairs(ADDITIVE_SCALARS) do
          local v = slice.tally[sk]
          if isFinite(v) and v > 0 then tally[sk] = round2((tally[sk] or 0) + v) end
        end
        for _, sk in ipairs(MAX_SCALARS) do
          local v = slice.tally[sk]
          if isFinite(v) and v > 0 then tally[sk] = math.max(tally[sk] or 0, round2(v)) end
        end
        for _, mk in ipairs(ADDITIVE_MAPS) do
          local m = slice.tally[mk]
          if type(m) == "table" then
            local dst = tally[mk]
            for k, v in pairs(m) do
              local key = type(k) == "number" and tostring(math.floor(k)) or k
              if type(key) == "string" and isFinite(v) and v > 0 then
                dst[key] = round2((dst[key] or 0) + v)
              end
            end
          end
        end
      end
      if type(slice.gearTenure) == "table" then
        for k, v in pairs(slice.gearTenure) do
          local key = type(k) == "number" and tostring(math.floor(k)) or k
          if type(key) == "string" then
            gear[key] = combineGear(gear[key], v, "sum")
          end
        end
      end
    end
  end
  return kills, tally, gear
end

-- Compute local origin delta cleanly from display minus remoteSum, preserving G-Counter monotonicity.
-- Called before CloudSync.Apply(), on PLAYER_LOGOUT, and on Journey.OnToggle() off.
function CloudSync.SyncLocalOrigin(c)
  if type(c) ~= "table" then return end
  local myOrigin = CloudSync.BootstrapOrigin(c)
  if not myOrigin then return end
  local oc = c.originCounters
  local oldLocal = sanitizeSlice(oc[myOrigin])
  local remKills, remTally, remGear = sumOrigins(oc, myOrigin)
  local nextLocal = emptySlice()

  -- Kills
  local seenKills = {}
  if type(c.kills) == "table" then
    for k, v in pairs(c.kills) do
      if type(k) == "string" and isFinite(v) and v > 0 then
        seenKills[k] = true
        local delta = round2(math.max(oldLocal.kills[k] or 0, v - (remKills[k] or 0)))
        if delta > 0 then nextLocal.kills[k] = delta end
      end
    end
  end
  for k, v in pairs(oldLocal.kills) do
    if not seenKills[k] and v > 0 then nextLocal.kills[k] = v end
  end

  -- Tally scalars and maps
  local dispTally = type(c.tally) == "table" and c.tally or {}
  for _, sk in ipairs(ADDITIVE_SCALARS) do
    local disp = isFinite(dispTally[sk]) and dispTally[sk] or 0
    local delta = round2(math.max(oldLocal.tally[sk] or 0, disp - (remTally[sk] or 0)))
    if delta > 0 then nextLocal.tally[sk] = delta end
  end
  for _, sk in ipairs(MAX_SCALARS) do
    local disp = isFinite(dispTally[sk]) and dispTally[sk] or 0
    local val = round2(math.max(oldLocal.tally[sk] or 0, disp))
    if val > 0 then nextLocal.tally[sk] = val end
  end
  for _, mk in ipairs(ADDITIVE_MAPS) do
    local dispMap = type(dispTally[mk]) == "table" and dispTally[mk] or {}
    local oldMap = type(oldLocal.tally[mk]) == "table" and oldLocal.tally[mk] or {}
    local remMap = remTally[mk] or {}
    local dst, seen, any = {}, {}, false
    for k, v in pairs(dispMap) do
      local key = type(k) == "number" and tostring(math.floor(k)) or k
      if type(key) == "string" and key ~= "" and isFinite(v) and v > 0 then
        seen[key] = true
        local delta = round2(math.max(oldMap[key] or 0, v - (remMap[key] or 0)))
        if delta > 0 then dst[key] = delta; any = true end
      end
    end
    for k, v in pairs(oldMap) do
      if not seen[k] and v > 0 then dst[k] = v; any = true end
    end
    if any then nextLocal.tally[mk] = dst end
  end

  -- GearTenure items
  local dispGear = type(c.gearTenure) == "table" and type(c.gearTenure.items) == "table" and c.gearTenure.items or {}
  local seenGear = {}
  for k, v in pairs(dispGear) do
    local key = type(k) == "number" and tostring(math.floor(k)) or k
    local dispItem = copyGearItem(v)
    if type(key) == "string" and key ~= "" and dispItem then
      seenGear[key] = true
      local oldItem = oldLocal.gearTenure[key]
      local remItem = remGear[key]
      local remSecs = remItem and remItem.secs or 0
      local oldSecs = oldItem and oldItem.secs or 0
      local localSecs = round2(math.max(oldSecs, (dispItem.secs or 0) - remSecs))
      if localSecs > 0 or oldItem ~= nil or remItem == nil then
        local out = copyOf(dispItem)
        out.secs = localSecs
        nextLocal.gearTenure[key] = out
      end
    end
  end
  for k, v in pairs(oldLocal.gearTenure) do
    if not seenGear[k] then nextLocal.gearTenure[k] = copyOf(v) end
  end

  oc[myOrigin] = nextLocal
end

-- Pointwise max of `incoming` slice into `dst` slice; returns true if anything grew.
local function foldOriginSlice(dst, incoming)
  local inc = sanitizeSlice(incoming)
  local grew = false
  for k, v in pairs(inc.kills) do
    local prev = dst.kills[k] or 0
    if v > prev then dst.kills[k] = v; grew = true end
  end
  for _, sk in ipairs(ADDITIVE_SCALARS) do
    local v = inc.tally[sk]
    if v and v > (dst.tally[sk] or 0) then dst.tally[sk] = v; grew = true end
  end
  for _, sk in ipairs(MAX_SCALARS) do
    local v = inc.tally[sk]
    if v and v > (dst.tally[sk] or 0) then dst.tally[sk] = v; grew = true end
  end
  for _, mk in ipairs(ADDITIVE_MAPS) do
    local m = inc.tally[mk]
    if type(m) == "table" then
      local dm = dst.tally[mk]
      for k, v in pairs(m) do
        local prev = dm and dm[k] or 0
        if v > prev then
          if not dm then dm = {}; dst.tally[mk] = dm end
          dm[k] = v
          grew = true
        end
      end
    end
  end
  for k, v in pairs(inc.gearTenure) do
    local prev = dst.gearTenure[k]
    local merged = combineGear(prev, v, "max")
    if gearChanged(prev, merged) then
      dst.gearTenure[k] = merged
      grew = true
    end
  end
  return grew
end

-- Add two slices (used ONLY for same-machine rename carry-over of myOrigin).
local function addOriginSlice(dst, extra)
  local inc = sanitizeSlice(extra)
  for k, v in pairs(inc.kills) do
    dst.kills[k] = round2((dst.kills[k] or 0) + v)
  end
  for _, sk in ipairs(ADDITIVE_SCALARS) do
    if inc.tally[sk] then dst.tally[sk] = round2((dst.tally[sk] or 0) + inc.tally[sk]) end
  end
  for _, sk in ipairs(MAX_SCALARS) do
    if inc.tally[sk] then dst.tally[sk] = math.max(dst.tally[sk] or 0, inc.tally[sk]) end
  end
  for _, mk in ipairs(ADDITIVE_MAPS) do
    local m = inc.tally[mk]
    if type(m) == "table" then
      dst.tally[mk] = dst.tally[mk] or {}
      for k, v in pairs(m) do
        dst.tally[mk][k] = round2((dst.tally[mk][k] or 0) + v)
      end
    end
  end
  for k, v in pairs(inc.gearTenure) do
    dst.gearTenure[k] = combineGear(dst.gearTenure[k], v, "sum")
  end
end

local function pruneGearItems(items, active)
  local protected, list, total = {}, {}, 0
  if type(active) == "table" then
    for _, act in pairs(active) do
      if type(act) == "table" and act.id then protected[tostring(act.id)] = true end
    end
  end
  for k, it in pairs(items) do
    if type(it) == "table" then
      total = total + 1
      if not protected[tostring(k)] then
        list[#list + 1] = { k = k, secs = tonumber(it.secs) or 0 }
      end
    else
      items[k] = nil
    end
  end
  if total <= GEAR_CAP or #list == 0 then return end
  table.sort(list, function(a, b)
    if a.secs ~= b.secs then return a.secs < b.secs end
    return tostring(a.k) < tostring(b.k)
  end)
  for i = 1, math.min(total - GEAR_CAP, #list) do
    items[list[i].k] = nil
  end
end

-- Project originCounters onto display kills, tally (preserving non-counter fields), and gearTenure.items.
local function buildDisplayCounters(originCounters, prevTally, prevGear)
  local sumKills, sumTally, sumGear = sumOrigins(originCounters, nil)
  local newTally = type(prevTally) == "table" and copyOf(prevTally) or { v = 2 }
  for _, sk in ipairs(ADDITIVE_SCALARS) do
    if sumTally[sk] ~= nil then
      newTally[sk] = sumTally[sk]
    elseif sk == "deaths" or sk == "online" then
      newTally[sk] = newTally[sk] or 0
    end
  end
  for _, sk in ipairs(MAX_SCALARS) do
    if sumTally[sk] ~= nil then
      -- sumTally already carries the pointwise max across all origins including myOrigin (via SyncLocalOrigin/FoldRename).
      newTally[sk] = sumTally[sk]
    end
  end
  for _, mk in ipairs(ADDITIVE_MAPS) do
    newTally[mk] = sumTally[mk] or {}
  end

  local newGear
  if type(prevGear) == "table" or next(sumGear) ~= nil then
    newGear = {
      active = type(prevGear) == "table" and type(prevGear.active) == "table" and copyOf(prevGear.active) or {},
      items = sumGear,
    }
    pruneGearItems(newGear.items, newGear.active)
  end
  return sumKills, newTally, newGear
end

-- Recompute days/streak/best monotonically from login events so multi-PC days appear accurately without inflation.
local function mergeDaysFromEvents(tally, events)
  if type(tally) ~= "table" or type(events) ~= "table" then return end
  local daySet = {}
  local hasDate = type(date) == "function"
  if not hasDate then return end
  for _, e in ipairs(events) do
    if type(e) == "table" and e.k == "login" and isFinite(e.t) and e.t > 0 then
      local ok, d = pcall(date, "%Y-%m-%d", math.floor(e.t))
      if ok and type(d) == "string" and d:match("^%d+%-%d+%-%d+$") then
        daySet[d] = true
      end
    end
  end
  local days = {}
  for d in pairs(daySet) do days[#days + 1] = d end
  if #days == 0 then return end
  table.sort(days)
  local function dayBefore(d)
    local y, m, dd = d:match("^(%d+)-(%d+)-(%d+)$")
    if not y then return nil end
    local ok, prev = pcall(function()
      return date("%Y-%m-%d", time({ year = tonumber(y), month = tonumber(m), day = tonumber(dd), hour = 12 }) - 86400)
    end)
    return ok and prev or nil
  end
  local streak, best, lastDay = 0, 0, nil
  for _, d in ipairs(days) do
    if lastDay and lastDay == dayBefore(d) then streak = streak + 1 else streak = 1 end
    if streak > best then best = streak end
    lastDay = d
  end
  tally.days = math.max(tonumber(tally.days) or 0, #days)
  tally.best = math.max(tonumber(tally.best) or 0, best)
  if not tally.lastDay or lastDay > tostring(tally.lastDay) then
    tally.lastDay = lastDay
    tally.streak = streak
  elseif lastDay == tostring(tally.lastDay) then
    tally.streak = math.max(tonumber(tally.streak) or 0, streak)
  end
end

-- Keep originCounters consistent across character renames (called by Journey.lua foldRecord).
function CloudSync.FoldRename(set, into, old)
  if type(into) ~= "table" or type(old) ~= "table" then return end
  if type(into.originCounters) ~= "table" and type(old.originCounters) ~= "table" then return end
  local myOrigin = CloudSync.EnsureOrigin()
  if not myOrigin then return end
  local merged = {}
  local intoOC = type(into.originCounters) == "table" and into.originCounters or { [myOrigin] = snapshotDisplayCounters(into) }
  local oldOC = type(old.originCounters) == "table" and old.originCounters or { [myOrigin] = snapshotDisplayCounters(old) }
  for oid, slice in pairs(intoOC) do
    if validOrigin(oid) then merged[oid] = sanitizeSlice(slice) end
  end
  for oid, slice in pairs(oldOC) do
    if validOrigin(oid) then
      if not merged[oid] then
        merged[oid] = sanitizeSlice(slice)
      elseif oid == myOrigin then
        addOriginSlice(merged[oid], slice)
      else
        foldOriginSlice(merged[oid], slice)
      end
    end
  end
  set.originCounters = merged
  local newKills, newTally, newGear = buildDisplayCounters(merged, set.tally or into.tally, set.gearTenure or into.gearTenure)
  set.kills, set.tally = newKills, newTally
  if newGear then set.gearTenure = newGear end
end

local function mergeEarliestMap(dst, src)
  local changed = false
  if type(src) ~= "table" then return false end
  for k, v in pairs(src) do
    if type(k) == "string" and k ~= "" and isFinite(v) and v >= 0 then
      local val = math.floor(v)
      local cur = dst[k]
      if cur == nil then
        dst[k] = val
        changed = true
      elseif type(cur) == "number" and val > 0 and (cur <= 0 or val < cur) then
        dst[k] = val
        changed = true
      end
    end
  end
  return changed
end

local function mergeEvents(localEvents, cloudEvents)
  local byKey = {}
  local touched = {}
  if type(localEvents) == "table" then
    for _, e in ipairs(localEvents) do
      if type(e) == "table" and isFinite(e.t) and type(e.k) == "string" and e.k ~= "" then
        local ek = eventKey(e)
        local prev = byKey[ek]
        if not prev or countFields(e) > countFields(prev) then
          local cp = copyOf(e)
          if prev and prev.archiveId and not cp.archiveId then cp.archiveId = prev.archiveId end
          byKey[ek] = cp
        end
      end
    end
  end
  if type(cloudEvents) == "table" then
    for _, e in ipairs(cloudEvents) do
      if type(e) == "table" and isFinite(e.t) and type(e.k) == "string" and e.k ~= "" then
        local ek = eventKey(e)
        local prev = byKey[ek]
        if not prev then
          byKey[ek] = copyOf(e)
          touched[ek] = true
        else
          -- Only fill in missing fields from cloud; preserve local archiveId and never flip changed for identical events.
          local grew = false
          for fk, fv in pairs(e) do
            if prev[fk] == nil then
              prev[fk] = copyOf(fv)
              grew = true
            end
          end
          if grew then touched[ek] = true end
        end
      end
    end
  end
  local list = {}
  for ek, e in pairs(byKey) do list[#list + 1] = { e = e, k = ek } end
  table.sort(list, function(a, b)
    local ta, tb = tonumber(a.e.t) or 0, tonumber(b.e.t) or 0
    if ta ~= tb then return ta < tb end
    local ka, kb = tostring(a.e.k or ""), tostring(b.e.k or "")
    if ka ~= kb then return ka < kb end
    return a.k < b.k
  end)
  local out = {}
  local changed = false
  local startIdx = #list > MAX_EVENTS and (#list - MAX_EVENTS + 1) or 1
  for i = startIdx, #list do
    local item = list[i]
    out[#out + 1] = item.e
    if touched[item.k] then changed = true end
  end
  return out, changed
end

-- Atomic fold of _G.LoreForeverCloudSync into LoreForeverDB for the currently logged-in character (by UnitGUID).
-- Returns true when remote progress folded in, false otherwise.
function CloudSync.Apply()
  if type(LoreForeverDB) ~= "table" then return false end
  local myOrigin = CloudSync.EnsureOrigin()
  if not myOrigin then return false end

  local cloud = rawget(_G, "LoreForeverCloudSync")
  if type(cloud) ~= "table" or cloud.v ~= 1 or type(cloud.byGuid) ~= "table" then return false end

  local guid = try(UnitGUID, "player")
  if not validGuid(guid) then return false end

  local entry = cloud.byGuid[guid]
  if type(entry) ~= "table" then return false end

  if not (ns.Journey and ns.Journey.CharKey) then return false end
  local key, charName = ns.Journey.CharKey()
  if type(key) ~= "string" or key == "" or key:sub(1, 2) == "?-" then return false end

  -- Determine whether this payload actually carries remote origin data (not just our own install echoed back).
  -- Only consult legacy entry.counters when explicit origin metadata (byOrigin / origins) is absent.
  local hasByOrigin = type(entry.byOrigin) == "table" and next(entry.byOrigin) ~= nil
  local hasOrigins = type(entry.origins) == "table" and #entry.origins > 0
  local hasRemoteOrigin = false
  if hasByOrigin then
    for oid in pairs(entry.byOrigin) do
      if type(oid) == "string" and oid ~= myOrigin then hasRemoteOrigin = true; break end
    end
  end
  if not hasRemoteOrigin and hasOrigins then
    for _, oid in ipairs(entry.origins) do
      if type(oid) == "string" and oid ~= myOrigin then hasRemoteOrigin = true; break end
    end
  end
  if not hasRemoteOrigin and not hasByOrigin and not hasOrigins and type(entry.counters) == "table" then
    local ec = entry.counters
    if (type(ec.kills) == "table" and next(ec.kills) ~= nil)
        or (type(ec.tally) == "table" and next(ec.tally) ~= nil)
        or (type(ec.gearTenure) == "table" and next(ec.gearTenure) ~= nil) then
      hasRemoteOrigin = true
    end
  end

  local changed = false
  local charChanged = false
  local eventsChanged = false
  local remoteCounterGrew = false

  -- 1. Stage Journey record merge on copies (when this character has a Journey record).
  local jChars = type(LoreForeverDB.journey) == "table" and type(LoreForeverDB.journey.chars) == "table" and LoreForeverDB.journey.chars
  local c = jChars and type(jChars[key]) == "table" and jChars[key] or nil
  local stagedChar = nil

  if c then
    -- Capture any pre-merge local counters before folding remote slices.
    CloudSync.SyncLocalOrigin(c)

    -- Seen buckets
    local newSeen = type(c.seen) == "table" and copyOf(c.seen) or {}
    for _, b in ipairs(SEEN_BUCKETS) do
      newSeen[b] = type(newSeen[b]) == "table" and newSeen[b] or {}
      if type(entry.seen) == "table" and mergeEarliestMap(newSeen[b], entry.seen[b]) then
        charChanged = true
      end
    end

    -- Flights
    local newFlights = type(c.flights) == "table" and copyOf(c.flights) or {}
    if mergeEarliestMap(newFlights, entry.flights) then
      charChanged = true
    end

    -- Events
    local newEvents
    newEvents, eventsChanged = mergeEvents(c.events, entry.events)
    if eventsChanged then charChanged = true end

    -- Identity earliest start metadata (and fill missing region/game if absent locally)
    local newFirst, newStartLevel, newStartCompleted, newStartUnsure = c.first, c.startLevel, c.startCompleted, c.startUnsure
    local newIdentity = type(c.identity) == "table" and copyOf(c.identity) or nil
    if type(entry.identity) == "table" then
      if newIdentity then
        if newIdentity.region == nil and entry.identity.region ~= nil then
          newIdentity.region = entry.identity.region
          charChanged = true
        end
        if newIdentity.game == nil and type(entry.identity.game) == "string" and entry.identity.game ~= "" then
          newIdentity.game = entry.identity.game
          charChanged = true
        end
      end
      local cf = tonumber(entry.identity.first)
      local lf = tonumber(c.first)
      if isFinite(cf) and cf > 0 and (not isFinite(lf) or lf <= 0 or cf < lf) then
        newFirst = math.floor(cf)
        if isFinite(entry.identity.startLevel) then newStartLevel = math.floor(entry.identity.startLevel) end
        if entry.identity.startCompleted ~= nil then newStartCompleted = entry.identity.startCompleted end
        newStartUnsure = nil
        charChanged = true
      end
    end

    -- G-Counter originCounters merge (pointwise max per origin)
    local newOC = {}
    for oid, slice in pairs(type(c.originCounters) == "table" and c.originCounters or {}) do
      if validOrigin(oid) then newOC[oid] = sanitizeSlice(slice) end
    end
    if not newOC[myOrigin] then newOC[myOrigin] = emptySlice() end

    if type(entry.byOrigin) == "table" and next(entry.byOrigin) ~= nil then
      for oid, slice in pairs(entry.byOrigin) do
        if validOrigin(oid) and type(slice) == "table" then
          local isNewOrigin = newOC[oid] == nil
          newOC[oid] = newOC[oid] or emptySlice()
          local grew = foldOriginSlice(newOC[oid], slice)
          if grew or (isNewOrigin and oid ~= myOrigin and (next(newOC[oid].kills) ~= nil or next(newOC[oid].tally) ~= nil or next(newOC[oid].gearTenure) ~= nil)) then
            charChanged = true
            if oid ~= myOrigin then remoteCounterGrew = true end
          end
        end
      end
    elseif type(entry.counters) == "table" and next(entry.counters) ~= nil then
      local legacyKey = ("cloud:" .. tostring(entry.charId or "legacy"):gsub("[^A-Za-z0-9_%.%:%-]", "_")):sub(1, 64)
      if validOrigin(legacyKey) then
        newOC[legacyKey] = newOC[legacyKey] or emptySlice()
        if foldOriginSlice(newOC[legacyKey], entry.counters) then
          charChanged = true
          remoteCounterGrew = true
        end
      end
    end

    if charChanged then
      changed = true
      local prevOnline = tonumber(type(c.tally) == "table" and c.tally.online) or 0
      local newKills, newTally, newGear = buildDisplayCounters(newOC, c.tally, c.gearTenure)
      local newOnline = tonumber(newTally.online) or 0
      -- Advance playedAt by remote online delta so JourneyRecord.Numbers() never adds remote PC hours on top of server /played.
      if newOnline > prevOnline and tonumber(newTally.played) ~= nil then
        newTally.playedAt = (tonumber(newTally.playedAt) or prevOnline) + (newOnline - prevOnline)
      end
      mergeDaysFromEvents(newTally, newEvents)

      stagedChar = {
        seen = newSeen,
        flights = newFlights,
        events = newEvents,
        first = newFirst,
        startLevel = newStartLevel,
        startCompleted = newStartCompleted,
        startUnsure = newStartUnsure,
        identity = newIdentity,
        originCounters = newOC,
        kills = newKills,
        tally = newTally,
        gearTenure = newGear,
      }
    end
  end

  -- 2. Stage Collection merge on copies (NEVER touches collection.new!).
  local colStore = ns.Collection and ns.Collection.Store and ns.Collection.Store() or nil
  local stagedFound, stagedQ, colChanged = nil, nil, false
  if colStore and type(entry.collection) == "table" then
    stagedFound = type(colStore.found) == "table" and copyOf(colStore.found) or {}
    stagedQ = type(colStore.q) == "table" and copyOf(colStore.q) or {}
    if type(entry.collection.found) == "table" then
      for k, raw in pairs(entry.collection.found) do
        if type(k) == "string" and k ~= "" and type(raw) == "string" and raw ~= "" then
          local prev = stagedFound[k]
          if prev == nil then
            stagedFound[k] = raw
            colChanged = true
          else
            local tNew, tPrev = foundTime(raw), foundTime(prev)
            if tNew > 0 and (tPrev <= 0 or tNew < tPrev) then
              stagedFound[k] = raw
              colChanged = true
            end
          end
        end
      end
    end
    if type(entry.collection.q) == "table" then
      for k, v in pairs(entry.collection.q) do
        if type(k) == "string" and k ~= "" and isFinite(v) and v >= 0 then
          local qv = math.floor(v)
          local curQ = tonumber(stagedQ[k])
          if curQ == nil or qv > curQ then
            stagedQ[k] = qv
            colChanged = true
          end
        end
      end
    end
    if colChanged then changed = true end
  end

  -- 3. Stage Heard merge on a copy (earliest positive timestamp wins; skip legacy quest clip IDs).
  local stagedHeard, heardChanged = nil, false
  if type(entry.heard) == "table" and next(entry.heard) ~= nil then
    local existingHeard = type(LoreForeverDB.heard) == "table" and type(LoreForeverDB.heard[key]) == "table" and LoreForeverDB.heard[key] or {}
    stagedHeard = copyOf(existingHeard)
    for id, v in pairs(entry.heard) do
      if type(id) == "string" and id ~= "" and not isQuestHeardClip(id) and isFinite(v) and v >= 0 then
        local val = math.floor(v)
        local cur = stagedHeard[id]
        if cur == nil then
          stagedHeard[id] = val
          heardChanged = true
        elseif type(cur) == "number" and val > 0 and (cur <= 0 or val < cur) then
          stagedHeard[id] = val
          heardChanged = true
        end
      end
    end
    if heardChanged then changed = true end
  end

  -- 4. Atomic commit (all staged copies verified clean above; swap stores first, then refresh Journey baselines/BackfillZones).
  if c and stagedChar then
    c.seen = stagedChar.seen
    c.flights = stagedChar.flights
    if eventsChanged then c.events = stagedChar.events end
    c.first = stagedChar.first
    c.startLevel = stagedChar.startLevel
    c.startCompleted = stagedChar.startCompleted
    c.startUnsure = stagedChar.startUnsure
    if stagedChar.identity then c.identity = stagedChar.identity end
    c.originCounters = stagedChar.originCounters
    c.kills = stagedChar.kills
    c.tally = stagedChar.tally
    if stagedChar.gearTenure then c.gearTenure = stagedChar.gearTenure end
  end

  if colStore and colChanged then
    colStore.found = stagedFound
    if next(stagedQ) ~= nil then colStore.q = stagedQ end
    if ns.Collection and ns.Collection.BumpRevision then
      ns.Collection.BumpRevision()
    end
    if ns.Book and ns.Book.Forget then
      pcall(ns.Book.Forget)
    end
  end

  if heardChanged and stagedHeard then
    if type(LoreForeverDB.heard) ~= "table" then LoreForeverDB.heard = {} end
    local existing = LoreForeverDB.heard[key]
    if type(existing) == "table" then
      for id, v in pairs(stagedHeard) do existing[id] = v end
    else
      LoreForeverDB.heard[key] = stagedHeard
    end
    if ns.Voice and ns.Voice.BumpHeardRevision then
      ns.Voice.BumpHeardRevision()
    end
  end

  -- Refresh Journey baselines & BackfillZones AFTER colStore.found is swapped, and ONLY when Journey or Collection changed.
  if c and (charChanged or colChanged) and ns.Journey and ns.Journey.OnCloudSyncApplied then
    pcall(ns.Journey.OnCloudSyncApplied, c, key, eventsChanged, charChanged, colChanged)
  end

  -- 5. Single reassuring chat line ONLY when remote progress actually folded in for a new incoming rev.
  LoreForeverDB.cloudSync = type(LoreForeverDB.cloudSync) == "table" and LoreForeverDB.cloudSync or {}
  LoreForeverDB.cloudSync.applied = type(LoreForeverDB.cloudSync.applied) == "table" and LoreForeverDB.cloudSync.applied or {}
  local applied = LoreForeverDB.cloudSync.applied
  local incomingRev = isFinite(entry.rev) and math.floor(entry.rev) or 0
  local prevRev = tonumber(applied[guid]) or 0
  local isNewRev = incomingRev == 0 or incomingRev > prevRev
  local mergedNew = changed and (hasRemoteOrigin or remoteCounterGrew) and isNewRev

  if incomingRev > prevRev and (hasRemoteOrigin or changed) then
    applied[guid] = incomingRev
  end

  if mergedNew then
    local displayName = (type(charName) == "string" and charName ~= "" and charName ~= "?") and charName
      or (type(entry.identity) == "table" and type(entry.identity.name) == "string" and entry.identity.name ~= "" and entry.identity.name)
      or key:match("^(.-)%-") or key
    if DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.AddMessage and T and T.CHAT_PREFIX then
      DEFAULT_CHAT_FRAME:AddMessage(T.CHAT_PREFIX .. string.format(
        L["Synced %s's journey and Chronicle from another computer."], displayName))
    end
  end

  return mergedNew
end
