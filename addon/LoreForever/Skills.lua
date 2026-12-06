-- Live profession skill rank-ups (LOR-1359, kind 3 low 30: 0xDE): gated on LoreForeverJourneyData.skySkills.
-- Baseline scans on PLAYER_ENTERING_WORLD populate lastSkills silently; subsequent SKILL_LINES_CHANGED calls emit
-- strict rank increases and newly learned professions (rank >= 1) via Strip.QueueRawPage.

local _, ns = ...
local Strip = ns.Strip
local Skills = {}
ns.Skills = Skills

local function now() return (GetTime and GetTime()) or 0 end

local lastSkills = {}   -- [charKey] = { [profId] = rank }
local pewAt = {}        -- [charKey] = GetTime() of last PLAYER_ENTERING_WORLD

-- Whether the Willo on this PC reads live skill pages (LoreForeverJourneyData.skySkills, written by Willo, LOR-1359).
function Skills.FromWillo()
  local data = Strip.FromWilloLately()
  return type(data) == "table" and data.skySkills == true
end
Strip.SkillsFromWillo = Skills.FromWillo

local function validCharKey()
  local J = ns.Journey
  if not (J and J.CharKey) then return nil end
  local key, name, realm = J.CharKey()
  if type(key) ~= "string" or not name or name == "" or name == "?" or not realm or realm == "" then return nil end
  return key
end

-- Emit a 5-byte live profession skill page (0xDE): { 0xDE, profId, w_hi, (w_lo<<4)|r_hi, r_lo }.
-- Skills.Scan only calls this on strict profession rank increases / newly learned professions, so waking a hidden
-- sky on every call ensures live skill reminders set mid-session fire immediately without /reload.
local function maxProfId()
  return (ns.Stock and ns.Stock.PROFESSIONS and #ns.Stock.PROFESSIONS) or 13
end

function Skills.Page(profId, rank, prevRank)
  if not (Strip.On() and Skills.FromWillo()) then return nil end
  profId, rank = tonumber(profId), tonumber(rank)
  if not (profId and profId >= 1 and profId <= maxProfId() and math.floor(profId) == profId) then return nil end
  if not (rank and rank >= 1 and rank <= 4095) then return nil end
  local charKey = validCharKey()
  if not charKey then return nil end
  local w = Strip.CRC32(charKey) % 4096
  local r = math.min(4095, math.max(0, math.floor(rank)))
  local page = { 0xDE, profId % 256, math.floor(w / 16) % 256, (w % 16) * 16 + math.floor(r / 256), r % 256 }
  Strip.QueueRawPage(page, true, false)
  return page
end
Strip.SkillPage = Skills.Page

-- Scan Context.Professions(); baseline (or first read for charKey) populates lastSkills silently, while subsequent
-- SKILL_LINES_CHANGED calls emit strict rank increases and newly learned professions (rank >= 1).
function Skills.Scan(baseline)
  if not (ns.Context and ns.Context.Professions and ns.Stock and ns.Stock.SkillId) then return end
  local charKey = validCharKey()
  if not charKey then return end
  if baseline then pewAt[charKey] = now() end
  local seen = {}
  for _, p in ipairs(ns.Context.Professions()) do
    local profId = ns.Stock.SkillId(p.name)
    local rank = ns.Context.Usable(p.rank) and tonumber(p.rank)
    rank = rank and math.floor(rank) or nil
    if profId and rank and rank >= 1 and rank <= 4095 then
      seen[profId] = rank
    end
  end
  -- Ignore empty reads (cold login before skill lines arrive, zoning/portal transitions, transient empty events).
  if next(seen) == nil then return end
  local prev = lastSkills[charKey]
  if baseline then
    lastSkills[charKey] = seen
    return
  end
  if not prev then
    -- Cold-login SKILL_LINES_CHANGED arriving after an empty PEW seeds silently (unless settled and newly learned at rank 1).
    local initial = not pewAt[charKey] or (now() - pewAt[charKey]) < 5
    if not initial then
      for _, r in pairs(seen) do
        if r > 1 then initial = true; break end
      end
    end
    if initial then
      lastSkills[charKey] = seen
      return
    end
    prev = {}
  end
  for profId = 1, maxProfId() do
    local rank = seen[profId]
    if rank then
      local old = prev[profId]
      if (old and rank > old) or (not old and rank >= 1) then
        Skills.Page(profId, rank, old or 0)
      end
    end
  end
  lastSkills[charKey] = seen
end
Strip.ScanSkills = Skills.Scan
