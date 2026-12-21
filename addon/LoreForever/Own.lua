-- What they carry, wear and have on cooldown, live, for Willo (LOR-1516). The add-on's save (Stock.lua) reaches the disk
-- only at login, /reload or logout, so "how many do I have?" after looting, "what am I holding?" after a swap and "how
-- long until my Hearthstone is ready?" had nothing current to go on: one player had about nine of her answers about
-- their own things wrong in one evening (11/13). While the sky is up for an ask (Strip.Asking), its outer ring carries
-- these pages, taking turns with the purse and the spot (Strip.lua ringFor), only to a Willo that says she reads them
-- (LoreForeverJourneyData.skyOwn): an older one takes an unknown page as an answer gone. Kind 3, low bits after NPC
-- talk's 8-23:
--   27 the header, first at each ask: byte 1 how many item cooldowns are running (at most 255), byte 2 how many slots
--      changed since the save, bytes 3-4 how many kinds of item in the bags changed since the save. Willo knows what she
--      read at that ask is whole when she has read that many of each.
--   26 "ready": 32 bits, the item id (20 bits) and its time left in 10 s steps, rounded up (12 bits; 4095 that or more):
--      every item in the bags or worn whose own cooldown is running.
--   25 "worn": 32 bits, either a slot (5 bits, 1-19), the item id (20 bits; 0 the slot is empty), 7 bits 0 (every slot
--      that changed since the save), or a passive gear-sweep header ("own_gear_head": 5 bits 0, 8-bit count <= 19,
--      12-bit gen > 0, 7 bits 1).
--   24 "bag": 32 bits, the item id (20 bits) and how many they carry now (12 bits; 4095 that or more, 0 none left): every
--      kind whose count changed since the save, those not carried since their last change first, then the newest; a
--      kind back at the save's count leaves once that count has been carried (carry).
-- "The save" is what Stock.Take read at login or the /reload (Own.Baseline), which is what Willo's copy of the save
-- holds. Ids that don't fit 20 bits (none today: Forever's highest is 289560) aren't sent. Only numbers leave the game.

local _, ns = ...
local Own = {}
ns.Own = Own

local ID_MAX, COUNT_MAX, STEPS_MAX = 0xFFFFF, 0xFFF, 0xFFF
local GCD = 1.5   -- seconds: a cooldown this short is the global one, not the item's own
local GEAR_SYNC_EVERY, GEAR_GEN_MAX = 30, 4095
local COOLDOWN_SYNC_EVERY, READY_TOLERANCE = 2, 5

local function try(fn, ...)
  if type(fn) ~= "function" then return nil end
  local r = { pcall(fn, ...) }
  if r[1] then return unpack(r, 2) end
end
local function now() return (GetTime and GetTime()) or 0 end

local base = nil          -- the save: { bags = { [id] = count }, gear = { [slot] = id } }, nil until Stock.Take
local bagsSeen = {}       -- the last count of the bags, { [id] = count }
local lastGear = {}       -- the last worn gear, { [slot] = id }
local changedAt = {}      -- { [id] = GetTime() } of each kind's last change since the save
local carried = {}        -- { [id] = changedAt[id] } as last carried round the ring
local queue, pos = nil, 0 -- this ask's pages and the place of the one up now
local passive, ppos = {}, 0 -- passive bag/gear delta pages trickled between asks (LOR-1769 Wave A1b)
local lastGearSync, gearGen = -math.huge, 0
local lastCooldowns, lastCooldownSync = {}, -math.huge

-- Whether the Willo on this PC reads these pages (LoreForeverJourneyData.skyOwn, written by Willo).
function Own.FromWillo()
  local data = ns.Strip and ns.Strip.FromWilloLately and ns.Strip.FromWilloLately()
  return type(data) == "table" and data.skyOwn == true
end

-- Every item in the bags, { [id] = count }, as Stock.lua counts them: all bags, stacks added up.
local function bagCounts()
  local out, CC = {}, _G.C_Container
  for bag = 0, (NUM_BAG_SLOTS or 4) do
    for slot = 1, (CC and try(CC.GetContainerNumSlots, bag)) or try(GetContainerNumSlots, bag) or 0 do
      local info = CC and try(CC.GetContainerItemInfo, bag, slot)
      local id = type(info) == "table" and tonumber(info.itemID)
      if id and id > 0 then out[id] = (out[id] or 0) + (tonumber(info.stackCount) or 1) end
    end
  end
  return out
end
local function worn()
  local out = {}
  for slot = 1, 19 do out[slot] = tonumber((try(GetInventoryItemID, "player", slot))) or 0 end
  return out
end

local function page(low, v)
  return { 0xC0 + low, math.floor(v / 16777216) % 256, math.floor(v / 65536) % 256, math.floor(v / 256) % 256, v % 256 }
end

local function headPage(count, gen) return page(25, count * 524288 + gen * 128 + 1) end

local function hasGearDiff(gear)
  if not base then return false end
  for slot = 1, 19 do
    if (gear[slot] or 0) ~= (base.gear[slot] or 0) then return true end
  end
  return false
end

-- The save Willo holds, as Stock.Take has just read it at login or a /reload (stock: char.stock): changes count from
-- here.
function Own.Baseline(stock)
  local bags, gear = {}, {}
  if type(stock) == "table" then
    for id, v in pairs(type(stock.bags) == "table" and stock.bags or {}) do
      if tonumber(id) and type(v) == "table" then bags[tonumber(id)] = tonumber(v[1]) or 0 end
    end
    for slot = 1, 19 do
      local v = type(stock.gear) == "table" and stock.gear[slot]
      gear[slot] = type(v) == "table" and tonumber(v[1]) or 0
    end
  end
  base, changedAt, carried, queue, pos, passive, ppos = { bags = bags, gear = gear }, {}, {}, nil, 0, {}, 0
  lastGearSync, gearGen = -math.huge, 0
  lastCooldowns, lastCooldownSync = {}, -math.huge
  bagsSeen = bagCounts()
  lastGear = worn()
  local t = now()
  for id, n in pairs(bagsSeen) do if n ~= (bags[id] or 0) then changedAt[id] = t end end
  for id in pairs(bags) do if not bagsSeen[id] then changedAt[id] = t end end
  if hasGearDiff(lastGear) then pcall(Own.SyncGear, { wake = true }) end
end

-- Which kinds changed since the last look, and when.
function Own.BagsChanged()
  if not base then return end
  local seen, t = bagCounts(), now()
  for id, n in pairs(seen) do if n ~= bagsSeen[id] then changedAt[id] = t end end
  for id in pairs(bagsSeen) do if not seen[id] then changedAt[id] = t end end
  bagsSeen = seen
end

-- An item's own cooldown left in seconds, or nil when none runs. C_Container.GetItemCooldown: the plain
-- GetItemCooldown is missing in Forever (the QA Lead's 11/9 probe), kept only as the fallback.
local function itemLeft(id, slot)
  local start, duration
  if slot then start, duration = try(GetInventoryItemCooldown, "player", slot) end
  if not (tonumber(start) and tonumber(duration)) then
    local CC = _G.C_Container
    start, duration = try(CC and CC.GetItemCooldown, id)
    if not (tonumber(start) and tonumber(duration)) then start, duration = try(_G.GetItemCooldown, id) end
  end
  start, duration = tonumber(start), tonumber(duration)
  if not (start and duration) or start <= 0 or duration <= GCD then return nil end
  local left = start + duration - now()
  return left > 0 and left or nil
end
local function readyPage(id, left) return page(26, id * 4096 + math.min(STEPS_MAX, math.ceil(left / 10))) end

-- Every item they carry or wear whose own cooldown runs now, { [id] = seconds left }: the save keeps when each is ready
-- (Stock.lua), so a question typed after they quit still has the Hearthstone (the whole-path run, 11/15).
function Own.Running()
  local out, gear = {}, worn()
  for slot = 1, 19 do
    local id = gear[slot]
    if id > 0 and not out[id] then out[id] = itemLeft(id, slot) end
  end
  for id in pairs(bagCounts()) do
    if not out[id] then out[id] = itemLeft(id) end
  end
  return out
end

-- A new ask: its pages in order, the header, then cooldowns, slots and bags. None before there's a save to compare to.
function Own.Start()
  queue, pos, passive, ppos = nil, 0, {}, 0
  if not base then return end
  Own.BagsChanged()
  local ready, slots, kinds, seen = {}, {}, {}, {}
  local gear, t = worn(), now()
  lastGear = gear
  lastGearSync = t
  lastCooldowns = {}
  lastCooldownSync = t
  for slot = 1, 19 do
    local id = gear[slot]
    if id > 0 and id <= ID_MAX and not seen[id] then
      seen[id] = true
      local left = itemLeft(id, slot)
      if left then
        ready[#ready + 1] = readyPage(id, left)
        lastCooldowns[id] = { readyAt = t + left, steps = math.min(STEPS_MAX, math.ceil(left / 10)) }
      end
    end
    if id ~= (base.gear[slot] or 0) and id <= ID_MAX then slots[#slots + 1] = page(25, slot * 134217728 + id * 128) end
  end
  for id in pairs(bagsSeen) do
    if not seen[id] and id <= ID_MAX then
      seen[id] = true
      local left = itemLeft(id)
      if left then
        ready[#ready + 1] = readyPage(id, left)
        lastCooldowns[id] = { readyAt = t + left, steps = math.min(STEPS_MAX, math.ceil(left / 10)) }
      end
    end
  end
  for id, at in pairs(changedAt) do if id <= ID_MAX then kinds[#kinds + 1] = { id, at } end end
  table.sort(kinds, function(a, b)
    local fresh_a, fresh_b = carried[a[1]] ~= a[2], carried[b[1]] ~= b[2]
    if fresh_a ~= fresh_b then return fresh_a end
    if a[2] ~= b[2] then return a[2] > b[2] end
    return a[1] < b[1]
  end)
  while #ready > 255 do table.remove(ready) end
  queue = { { page = page(27, #ready * 16777216 + math.min(255, #slots) * 65536 + math.min(65535, #kinds)) } }
  for _, p in ipairs(ready) do queue[#queue + 1] = { page = p } end
  for _, p in ipairs(slots) do queue[#queue + 1] = { page = p } end
  for _, k in ipairs(kinds) do
    queue[#queue + 1] = { page = page(24, k[1] * 4096 + math.min(COUNT_MAX, bagsSeen[k[1]] or 0)), kind = k }
  end
end

local function queuePassive(key, item, force)
  local cur = not force and passive[ppos]
  if cur and cur.key == key then
    if cur.kind and item.kind and cur.kind[2] == item.kind[2] then return end
    if not cur.kind and not item.kind and cur.page[2] == item.page[2] and cur.page[3] == item.page[3]
       and cur.page[4] == item.page[4] and cur.page[5] == item.page[5] then return end
  end
  for i = ppos + 1, #passive do
    if passive[i].key == key then
      passive[i] = item
      return
    end
  end
  passive[#passive + 1] = item
end

local function wakeStrip()
  if ns.Strip and ns.Strip.Wake then ns.Strip.Wake()
  elseif ns.Strip and ns.Strip.Touch then ns.Strip.Touch() end
end

-- Passive bag deltas on BAG_UPDATE_DELAYED (matches Down.Emit): trickles only newly changed item kinds.
function Own.EmitBags()
  if queue or not base or not (ns.Strip and ns.Strip.On and ns.Strip.On()) or not Own.FromWillo() then return end
  Own.BagsChanged()
  local added = false
  for id, at in pairs(changedAt) do
    if id <= ID_MAX and carried[id] ~= at then
      local cur = passive[ppos]
      if not (cur and cur.kind and cur.kind[1] == id and cur.kind[2] == at) then
        queuePassive("b:" .. id, {
          key = "b:" .. id,
          page = page(24, id * 4096 + math.min(COUNT_MAX, bagsSeen[id] or 0)),
          kind = { id, at },
        })
        added = true
      end
    end
  end
  if added then wakeStrip() end
end

-- Passive gear sweep: emits own_gear_head + every slot differing from baseline so the companion converges atomically.
function Own.SyncGear(opts)
  if queue or not base or not (ns.Strip and ns.Strip.On and ns.Strip.On()) or not Own.FromWillo() then return false end
  local gear = worn()
  lastGear = gear
  local changed = {}
  for slot = 1, 19 do
    local id = gear[slot] or 0
    if id ~= (base.gear[slot] or 0) and id <= ID_MAX then
      changed[#changed + 1] = { slot, id }
    end
  end
  for i = #passive, ppos + 1, -1 do
    if passive[i].key:sub(1, 2) == "g:" then table.remove(passive, i) end
  end
  if ppos >= #passive and #passive == 0 then ppos = 0 end
  gearGen = (gearGen % GEAR_GEN_MAX) + 1
  queuePassive("g:head", { key = "g:head", page = headPage(#changed, gearGen) }, true)
  for _, item in ipairs(changed) do
    local slot, id = item[1], item[2]
    queuePassive("g:" .. slot, { key = "g:" .. slot, page = page(25, slot * 134217728 + id * 128) }, true)
  end
  lastGearSync = now()
  if opts and opts.wake then wakeStrip() end
  return true
end

-- Passive gear deltas on PLAYER_EQUIPMENT_CHANGED: emits a full changed-gear sweep with header.
function Own.EmitGear()
  if not base or not (ns.Strip and ns.Strip.On and ns.Strip.On()) or not Own.FromWillo() then return end
  local gear = worn()
  local diff = lastGearSync == -math.huge and hasGearDiff(gear)
  if not diff then
    for slot = 1, 19 do
      if (gear[slot] or 0) ~= (lastGear[slot] or 0) then
        diff = true
        break
      end
    end
  end
  if diff then Own.SyncGear({ wake = true }) end
end

local function collectCooldowns()
  local out, seen, gear = {}, {}, worn()
  for slot = 1, 19 do
    local id = gear[slot]
    if id > 0 and id <= ID_MAX and not seen[id] then
      seen[id] = true
      local left = itemLeft(id, slot)
      if left then out[id] = left end
    end
  end
  for id in pairs(bagCounts()) do
    if id <= ID_MAX and not seen[id] then
      seen[id] = true
      local left = itemLeft(id)
      if left then out[id] = left end
    end
  end
  return out
end

-- Passive item-cooldown deltas on BAG_UPDATE_COOLDOWN and Own.Tick: emits 0xDA only when an item enters,
-- significantly updates, or clears a notable cooldown (> GCD), never interfering with an active Own.Start queue.
function Own.EmitCooldowns(opts)
  if queue or not base or not (ns.Strip and ns.Strip.On and ns.Strip.On()) or not Own.FromWillo() then return false end
  local t = now()
  local current = collectCooldowns()
  local updates = {}
  for id, left in pairs(current) do
    local readyAt = t + left
    local prev = lastCooldowns[id]
    local steps = math.min(STEPS_MAX, math.ceil(left / 10))
    if not prev or (math.abs(readyAt - prev.readyAt) > READY_TOLERANCE
        and not (steps == STEPS_MAX and prev.steps == STEPS_MAX)) then
      updates[#updates + 1] = { id = id, left = left, readyAt = readyAt, steps = steps }
    end
  end
  for id in pairs(lastCooldowns) do
    if not current[id] then
      updates[#updates + 1] = { id = id, left = 0 }
    end
  end
  lastCooldownSync = t
  if #updates == 0 then return false end
  table.sort(updates, function(a, b) return a.id < b.id end)
  for _, u in ipairs(updates) do
    queuePassive("cd:" .. u.id, { key = "cd:" .. u.id, page = readyPage(u.id, u.left) })
    if u.left > 0 then
      lastCooldowns[u.id] = { readyAt = u.readyAt, steps = u.steps }
    else
      lastCooldowns[u.id] = nil
    end
  end
  if opts and opts.wake then wakeStrip() end
  return true
end

-- Periodic passive gear and cooldown convergence while the sky is already showing (never wakes a hidden sky).
function Own.Tick()
  if queue or not base or Own.Pending() then return end
  local t = now()
  if t - lastGearSync >= GEAR_SYNC_EVERY then
    Own.SyncGear({ wake = false })
  end
  if t - lastCooldownSync >= COOLDOWN_SYNC_EVERY then
    Own.EmitCooldowns({ wake = false })
  end
end

if ns.World and ns.World.Listen then
  ns.World.Listen("BAG_UPDATE_DELAYED", function() pcall(Own.EmitBags) end)
  ns.World.Listen("PLAYER_EQUIPMENT_CHANGED", function() pcall(Own.EmitGear) end)
  ns.World.Listen("BAG_UPDATE_COOLDOWN", function() pcall(Own.EmitCooldowns, { wake = true }) end)
  ns.World.Listen("PLAYER_ENTERING_WORLD", function()
    lastGearSync = -math.huge
    lastCooldownSync = -math.huge
    if base and hasGearDiff(worn()) then pcall(Own.SyncGear, { wake = true }) end
  end)
end

-- A bag page has been up its time: carried. A kind whose page said the save's count again (sold, used up, turned in, or
-- back to the stack the save had) and hasn't changed since leaves changedAt: Willo holds the save's count for it now,
-- so it isn't sent again at every ask until the next /reload (ask:63527: a long evening's every looted kind, one page
-- each, made each ask longer than Willo's wait). A later change brings it back (Own.BagsChanged).
local function carry(kind)
  local id, at = kind[1], kind[2]
  carried[id] = at
  if changedAt[id] == at and base and (bagsSeen[id] or 0) == (base.bags[id] or 0) then
    changedAt[id], carried[id] = nil, nil
  end
end

-- The next page of this ask (or passive delta), or nil when none left. The one before has been up its time: a bag page
-- counts as carried then (carry), so the next ask starts with what hasn't been.
function Own.Next()
  if queue then
    local done = queue[pos]
    if done and done.kind then carry(done.kind) end
    pos = pos + 1
    local item = queue[pos]
    if item then
      local p = item.page
      return { p[1], p[2], p[3], p[4], p[5] }
    end
    queue, pos = nil, 0
  end
  if #passive > 0 then
    local done = passive[ppos]
    if done and done.kind then carry(done.kind) end
    ppos = ppos + 1
    local item = passive[ppos]
    if item then
      local p = item.page
      return { p[1], p[2], p[3], p[4], p[5] }
    end
    passive, ppos = {}, 0
  end
  return nil
end

-- Whether an ask or passive delta still has pages to carry.
function Own.Pending() return queue ~= nil or #passive > 0 end
