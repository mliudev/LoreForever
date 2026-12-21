-- Audio playlist state machine, saved-playback persistence, and narration transport.
-- Separated from UI.lua so queue scheduling, playback holds, and transport start/stop
-- logic remain isolated from chat panel layout and widgets.

local _, ns = ...
local UI = ns.UI
local L = ns.L
local T = ns.Theme

local GOLD, GREY, WHITE = T.code.gold, T.code.grey, T.code.white
local function faqID(key, idx) return ns.Lang.FaqID(key, idx) end
local function faqIndex(key, original) return ns.Lang.FaqIndex(key, original) end
local function esc(s) return UI._esc(s) end
local function settings() return UI._settings() end
local function sectionOne(target) return UI._sectionOne(target) end
local function nextPassage(target) return UI._nextPassage(target) end
local function validProgress(p, key) return UI._validProgress(p, key) end
local function herePlace(ctx) return UI._herePlace(ctx) end

-- What a playlist id is about, so every + for a thing follows any row for it, whatever put it there (Mike, 11/11:
-- "all of the add to playlist places for that item are properly synchronized"): a quest (its quest giver's page that
-- came by itself, "questtext:150:detail"; the quest its + added, "quest:150"; its story's key), a book (a page that
-- came by itself, "booktext:<title>#2"; the book its + added, "book:<title>"), else the id itself.
local function thingOf(id)
  if type(id) ~= "string" then return id end
  -- (a quest giver's page goes by the quest's own +: a quest that shares another's lore entry, 4601's quest:2951, too)
  local qt = id:match("^questtext:(%d+):")
  if qt then id = UI.QuestItemId(qt) end
  local q = id:match("^quest:(%d+)$")
  if q then return "quest:" .. q end
  local stem = id:match("^booktext:(.-)#%d+$") or id:match("^book:(.+)$")
  if stem then return "book:" .. stem end
  local e = UI.engine and UI.engine.db.entries[id]
  if e and e.t == "quest" and e.m and tonumber(e.m.id) then return "quest:" .. tonumber(e.m.id) end
  -- A letter or book you carry is an item page and a book you read: one thing (the plan's N9).
  if e and e.t == "item" and type(e.n) == "string" and ns.Voice.HasAudio("booktext:" .. e.n:lower() .. "#1") then
    return "book:" .. e.n:lower()
  end
  return id
end

-- The list's row for what id is about (thingOf), playing or waiting (not one played already, behind the current one):
-- the current row if it's for that, else id's own row, else any row for the same quest or book.
function UI.QueuedIndex(id)
  local pl, thing = UI.pl, thingOf(id)
  local cur = pl.items[pl.pos]
  if cur and thingOf(cur.id) == thing and not (cur.declined and not cur.started) then return pl.pos end
  local same
  for j = math.max(pl.pos, 1), #pl.items do
    local it = pl.items[j]
    -- (an offer you declined only waits to leave, quietly, at its turn: its + is plain at once, the plan's E3f)
    if not (it.declined and not it.started) then
      if it.id == id then return j end
      if not same and thingOf(it.id) == thing then same = j end
    end
  end
  return same
end

-- What the playlist button does for a story or answer right now (Mike, 2026-10-02: it always names an action, never
-- a state like "In playlist"): "add" it, "remove" it, or "stop" it when it's the one playing. A quest or book follows
-- its rows that came by themselves too (UI.QueuedIndex).
function UI.QueueAction(id)
  local i = UI.QueuedIndex(id)
  if not i then return "add" end
  local playing = UI.speaking and (UI.playingId == id or (i == UI.pl.pos and UI.playingId == UI.pl.items[i].id))
  return playing and "stop" or "remove"
end

-- Every row for what id is about (thingOf) leaves the list, waiting or stopped at: one press takes a quest out, its
-- quest giver's page and the row you added, or its offer and hand-in (the Architect, LOR-1388 change 3).
function UI.RemoveQueued(id)
  local pl, thing = UI.pl, thingOf(id)
  for i = #pl.items, math.max(pl.pos, 1), -1 do
    local it = pl.items[i]
    if it and (it.id == id or thingOf(it.id) == thing) then UI.PlaylistRemove(i) end
  end
end

function UI.DoQueueAction(key, idx, deferStart)
  local id = idx and (faqID(key, idx)) or key
  local action = UI.QueueAction(id)
  if action == "add" then UI.QueueLink(key, idx, deferStart)   -- (a note if it can't go in after all: a quest Forever rewrote)
  elseif action == "stop" then UI.StopAll(true)
  else UI.RemoveQueued(id) end
end


-- Reset the buttons once playback ends, checked each second. Recordings report when they stop (Voice.IsPlaying); on a
-- client that can't tell, estimate the length from the text (about 15 characters a second). Ending by itself moves
-- the playlist on, then gives an arrival story waiting for it its turn (Voice.OnNarrationEnded).
local function watchPlayback(estimate)
  local wholeDuration = ns.Voice.lastClip and ns.Voice.lastClip.duration
  if type(wholeDuration) ~= "number" or wholeDuration <= 0 or wholeDuration > 600 then wholeDuration = nil end
  if wholeDuration then estimate = wholeDuration + 2 end
  local limit = wholeDuration and wholeDuration + 5 or 300
  local started = GetTime and GetTime() or 0
  local token = {}
  UI.playToken = token
  local function check()
    if UI.playToken ~= token or not UI.speaking then return end
    if ns.Voice.failed then
      UI.StopAll()   -- preserves the failed segment boundary and pauses the queue
      return
    end
    local playing = ns.Voice.IsPlaying()
    local elapsed = (GetTime and GetTime() or 0) - started
    if playing == false or (playing == nil and elapsed > estimate) or (not ns.Voice.transport and elapsed > limit) then
      local target = UI.activeTarget
      -- Its title has been said: on to the story itself.
      if target and target.leading then
        target.leading = nil
        if UI.StartPassage(target, target.fromPlaylist) then return end
      end
      -- A story with opened passages goes straight on to the next one, as one story (no gap, no playlist step).
      local more = target and nextPassage(target)
      if more then
        UI.progress[target.key] = nil
        if UI.StartPassage(more, target.fromPlaylist) then return end
      end
      if target then
        UI.progress[target.key] = nil
        ns.Log.Use("done", ns.Log.NarrationKind(target.key))   -- heard to the end (LOR-413)
        -- ... and the same split as its start (LOR-420: startTarget's target.started)
        if target.started then ns.Log.Use(target.started .. "done", ns.Log.NarrationKind(target.key)) end
      end
      UI.activeTarget, UI.resumeTarget, UI.stoppedTarget = nil, nil, nil
      UI.speaking, UI.playingId, UI.playingNpc = false, nil, nil
      UI.UpdateListen()
      UI.OnClipEnded()
      ns.Voice.OnNarrationEnded(target)
    else
      -- (a line from the list with a known length moves the bar as smoothly as a story's pieces do: Mike's pick A)
      local moving = not ns.Voice.transport and UI.pl.state == "playing" and UI.ListLineShare() ~= nil
      if ns.Voice.transport then UI.UpdateNowPlaying() elseif moving then UI.MovePlayerBars() end
      C_Timer.After((ns.Voice.transport or moving) and 0.25 or 1, check)
    end
  end
  C_Timer.After(ns.Voice.transport and 0.25 or 1, check)
end


local function playbackStore()
  if type(LoreForeverDB) ~= "table" then return nil end
  if type(LoreForeverDB.playback) ~= "table" then LoreForeverDB.playback = {} end
  local who = ns.Journey and ns.Journey.CharKey and ns.Journey.CharKey() or "?"
  return LoreForeverDB.playback, who
end

-- A queue row as SavedVariables keep it: its plain fields and its pages, what of it was heard, and a quest giver's page
-- as the window had it (it.target); not what only means something in this session (when it joined, the greeting it
-- waited out, how often it was paused). nil: a row that can't come back (a book page: its book is closed after a
-- /reload, since a reload closes the book window; one that stood in for an item's story, UI.TakePlace, brings that story back instead).
local SESSION_ONLY = { at = true, notBefore = true, holdRestarts = true, pauses = true, paused = true,
  windowClosed = true, outcome = true, why = true }
local ROWS_MAX = 256   -- the most queue rows saved, and read back
local function savedRow(it)
  if it.how == "book" and it.byItself then return it.replaced and not it.started and savedRow(it.replaced) or nil end
  local row = {}
  for k, v in pairs(it) do
    local kind = type(v)
    if not SESSION_ONLY[k] and (kind == "string" or kind == "number" or kind == "boolean") then row[k] = v end
  end
  if type(it.pages) == "table" then
    row.pages = {}
    for i, p in ipairs(it.pages) do row.pages[i] = p end
  end
  if type(it.heard) == "table" then
    row.heard = {}
    for clip, yes in pairs(it.heard) do if type(clip) == "string" and yes == true then row.heard[clip] = true end end
  end
  if type(it.target) == "table" then
    local t = it.target
    row.target = { id = t.id, key = t.key, label = t.label, text = t.text, story = t.story }
  end
  return row
end

-- quick: keep what's saved up to date as the queue changes (UI.UpdateListen), without asking the sound where it is.
-- SavedVariables reach the disk at a /reload, a logout or a disconnect, from whatever is in them then; a crash writes
-- nothing, so what comes back after one is the queue as the last of those left it (LOR-1475).
function UI.SavePlayback(quick)
  if not quick then UI.RememberProgress() end
  local store, who = playbackStore()
  if not store then return end
  local progress, any = {}, false
  for key, p in pairs(UI.progress) do
    if validProgress(p, key) then progress[key], any = p, true end
  end
  local edition = ns.lang and ns.lang.edition
  if edition and (#UI.pl.items > 0 or UI.activeTarget) then any = true end
  -- The whole queue, what came by itself too, in its order and at its place (LOR-1475, Mike 11/12: "We need some way to
  -- keep track of the previous narrations even on a game crash"); what already played behind it only if you added it
  -- (Previous goes back to it).
  -- At most ROWS_MAX rows (what RestorePlayback reads): from the row it's at on, then as many played ones behind it as fit.
  local pl, behind, ahead, here = UI.pl, {}, {}, false
  for i, it in ipairs(pl.items) do
    if i < pl.pos then
      local row = not it.byItself and savedRow(it)
      if row then behind[#behind + 1] = row end
    elseif #ahead < ROWS_MAX then
      local row = savedRow(it)
      if row then
        ahead[#ahead + 1] = row
        here = here or i == pl.pos
      end
    end
  end
  -- Nothing kept from the row it's at on (the list ends with a book page reading at the /reload): no queue comes back,
  -- so a story already heard behind it doesn't play again (the Architect's #3933 review, fix 1).
  local items, pos = {}, 0
  if #ahead > 0 then
    for i = math.max(1, #behind - (ROWS_MAX - #ahead) + 1), #behind do items[#items + 1] = behind[i] end
    pos = #items + 1
    for _, row in ipairs(ahead) do items[#items + 1] = row end
    any = true
  end
  if not any then store[who] = nil return end
  local target = UI.resumeTarget or (edition and UI.activeTarget)
  local paused = #items > 0 and UI.ListPaused()
  local state = pl.state == "held" and pl.heldFrom or pl.state
  store[who] = { version = 1, edition = ns.Lang.EditionKey(), progress = progress, target = target and {
    id = target.id, key = target.key, label = target.label, story = target.story, text = target.text,
    fromPlaylist = target.fromPlaylist }, items = items, pos = pos, closed = UI.miniClosed or nil,
    -- (stopped by you, it comes back stopped and takes what comes by itself at its end; playing at the row it's at, it
    -- carries on after login; anything else comes back stopped as it always has: UI.RestorePlayback)
    paused = paused or nil,
    playing = not paused and here and (state == "playing" or state == "waiting") or nil }
end

-- Whether a saved queue row (savedRow) can come back: its fields what the queue expects of them.
local ROW_HOW = { arrival = true, found = true, recap = true, passage = true, handin = true, newquest = true }
local function restorableRow(it)
  if type(it) ~= "table" or type(it.id) ~= "string" or type(it.label) ~= "string"
      or (it.key ~= nil and type(it.key) ~= "string") then return false end
  if it.pages ~= nil then
    if type(it.pages) ~= "table" or #it.pages > 40 then return false end
    if it.page ~= nil and (type(it.page) ~= "number" or it.page % 1 ~= 0 or it.page < 1 or it.page > #it.pages) then return false end
    if it.book ~= nil then   -- a book's: page numbers
      if type(it.book) ~= "string" then return false end
      for _, page in ipairs(it.pages) do
        if type(page) ~= "number" or page % 1 ~= 0 or page < 1 then return false end
      end
    else                     -- a quest giver's: which of its three pages
      if type(it.quest) ~= "number" or #it.pages > 3 then return false end
      for _, kind in ipairs(it.pages) do
        if kind ~= "detail" and kind ~= "progress" and kind ~= "complete" then return false end
      end
    end
  end
  if it.heard ~= nil and type(it.heard) ~= "table" then return false end
  if it.how ~= nil and not ROW_HOW[it.how] then return false end
  local t = it.target
  if t ~= nil and (type(t) ~= "table" or type(t.id) ~= "string" or type(t.key) ~= "string" or type(t.label) ~= "string"
      or (t.text ~= nil and (type(t.text) ~= "string" or #t.text >= 65536))
      or (t.story ~= nil and type(t.story) ~= "string")) then return false end
  if (it.how == "handin" or it.how == "newquest") and (type(it.quest) ~= "number" or t == nil) then return false end
  return true
end

local LOGIN_RESUME = 4   -- seconds after login before a queue that was playing carries on (an arrival's settle, about)

function UI.RestorePlayback()
  UI.restored = true   -- (from here on the saved queue follows the queue: UI.UpdateListen)
  local store, who = playbackStore()
  local saved = store and store[who]
  if type(saved) ~= "table" or saved.version ~= 1 or type(saved.progress) ~= "table" then return end
  if (saved.edition or "stock") ~= ns.Lang.EditionKey() then return end
  UI.miniClosed = saved.closed == true or nil
  for key, p in pairs(saved.progress) do
    local qid, kind = ns.Voice.ParseQuestClip(key)
    if qid then ns.Voice.QuestClip(tonumber(qid), kind, nil, true) end
    if type(key) == "string" and validProgress(p, key) then UI.progress[key] = p end
  end
  local target = saved.target
  if type(target) == "table" and type(target.key) == "string" and type(target.id) == "string"
      and type(target.label) == "string" and type(target.text) == "string" and #target.text < 65536
      and (validProgress(UI.progress[target.key], target.key)
        or (ns.lang and ns.lang.edition and ns.Voice.HasAudio(target.key) and ns.Voice.CanPlay(target.key))) then
    target.fromPlaylist = target.fromPlaylist == true
    if ns.lang and ns.lang.edition then
      local key, original = target.key:match("^(.-)#faq(%d+)$")
      target = key and UI.FaqTarget(key, faqIndex(key, original)) or UI.EntryTarget(target.key)
    end
    UI.resumeTarget = target
  end
  if type(saved.items) == "table" and type(saved.pos) == "number"
      and saved.pos >= 1 and saved.pos <= #saved.items and saved.pos % 1 == 0 then
    -- A row that can't be read is left out, the rest come back (it used to drop the whole queue); a save longer than
    -- ROWS_MAX comes back as its first ROWS_MAX rows (one used to come back empty).
    local items, pos, n = {}, nil, math.min(#saved.items, ROWS_MAX)
    for i = 1, n do
      local it = saved.items[i]
      if restorableRow(it) then
        items[#items + 1] = it
        if i >= saved.pos and not pos then pos = #items end
        local qid, kind = ns.Voice.ParseQuestClip(it.target and it.target.key)
        if qid then ns.Voice.QuestClip(tonumber(qid), kind, nil, true) end   -- (a quest giver's page: its recording)
        if it.byItself then it.at = GetTime and GetTime() or 0 end   -- (its waits count from now: turnCheck)
      end
    end
    if not pos then items, pos = {}, 0 end
    if ns.lang and ns.lang.edition then
      items, pos = {}, nil
      for i = 1, n do
        local it, base, original = saved.items[i], nil, nil
        if restorableRow(it) then base, original = it.id:match("^(.-)#faq(%d+)$") end
        local idx = base and faqIndex(base, original)
        local target = restorableRow(it) and (base and idx and UI.FaqTarget(base, idx) or (not base and UI.EntryTarget(it.id)))
        if target and ns.Voice.HasAudio(target.key) and ns.Voice.CanPlay(target.key) then
          items[#items + 1] = { id = target.key, key = base or target.key, idx = idx, label = target.label }
          if i >= saved.pos and not pos then pos = #items end
        end
      end
      if not pos then items, pos = {}, 0 end
    end
    UI.pl.items, UI.pl.pos, UI.pl.state = items, pos, "paused"
    UI.PlaylistVoiceChanged()
    -- Playing when it was saved, it carries on by itself once you're in the world, as it was (LOR-1475); stopped by you,
    -- it stays stopped, and what comes by itself joins it (UI.Admit). (A save from before this has neither: stopped, as
    -- it always came back.)
    if saved.paused == true and UI.pl.items[UI.pl.pos] then
      UI.pl.youPaused = true
    elseif saved.playing == true and UI.pl.items[UI.pl.pos] then
      UI.pl.state, UI.pl.gate = "waiting", true
      C_Timer.After(LOGIN_RESUME, function() UI.Kick() end)
    end
  end
  UI.UpdateNowPlaying()
end


-- A recording of the current safe story can use the entry's headings, links and spoiler controls. Other
-- recordings keep their own transcript; matching a key alone must never substitute different story text.
local function recordedStoryMatches(key, text)
  local e = UI.engine.db.entries[key]
  if not e then return false end
  local parts = { e.n .. ". " .. e.s }
  for _, sec in ipairs(e.sec or {}) do
    if (sec.sp or 0) == 0 then parts[#parts + 1] = sec.b end
  end
  return ns.Voice.Plain(table.concat(parts, " ")) == ns.Voice.Plain(text)
end

-- The words a story's recording says while it plays, when they aren't today's page: a community voice keeps the words
-- it recorded (Voice.ScopedClip), and 24 of the first German one's 67 takes read an older text (pack layering check,
-- 11/13).
-- Its card and its Found page show these then, so what you read is what you hear; nil otherwise.
function UI.HeardWords(key)
  local clip = ns.Voice.lastClip
  if not (key and UI.speaking and UI.playingKey == key and clip and clip.id == key) then return nil end
  local text, e = clip.text, UI.engine.db.entries[key]
  if type(text) ~= "string" or text == "" or not e then return nil end
  -- Words that are part of today's page (often only its summary, without the story's name) aren't different: the
  -- page keeps its headings and links then.
  local parts = { e.n .. ". " .. e.s }
  for _, sec in ipairs(e.sec or {}) do
    if (sec.sp or 0) == 0 then parts[#parts + 1] = sec.b end
  end
  local said = ns.Voice.Plain(text)
  if said == "" or ns.Voice.Plain(table.concat(parts, " ")):find(said, 1, true) then return nil end
  return text
end

-- Every recording that really starts adds its matching words to the conversation, even with the panel closed.
-- A Listen button on the current answer already has those words on screen. Quest dialogue has its own target
-- text: never substitute the quest's lore summary for what its giver says.
function UI.ReadAlong(target, fromPlaylist)
  local history = fromPlaylist and UI.historyFrame and UI.historyFrame:IsShown()
  local journey = fromPlaylist and UI.journeyPage and UI.journeyPage:IsShown()
  local last = UI.msgs[#UI.msgs]
  local key, idx = target.key:match("^(.-)#faq(%d+)$")
  local canonical = ns.Voice.lastClip and ns.Voice.lastClip.id == target.key and ns.Voice.lastClip.text
  if canonical == "" then canonical = nil end
  local story = canonical and recordedStoryMatches(target.key, canonical)
  local shownText = story and UI.EntryTarget(target.key).text or canonical or target.text
  if not target.asked and last and last.target and last.target.key == target.key
      and last.target.text == shownText and (not story or last.entry == true) then return end
  if story then
    UI.ShowEntry(target.key, "listen", target.asked)
  elseif canonical then
    if idx and not (ns.lang and ns.lang.edition) then UI.AddMessage("user", WHITE .. esc(target.label or "") .. "|r")
    elseif target.asked then UI.AddMessage("user", WHITE .. esc(target.asked) .. "|r") end
    UI.AddMessage("lore", GOLD .. esc(target.label or "") .. "|r\n" .. WHITE .. esc(canonical) .. "|r", target)
  elseif key and UI.engine.db.entries[key] then
    UI.ShowFaq(key, faqIndex(key, idx), "listen")
  elseif target.id == target.key and UI.engine.db.entries[target.key] then
    UI.ShowEntry(target.key, "listen", target.asked)
  else
    local text = GOLD .. esc(target.label or "") .. "|r"
    if target.text and target.text ~= "" then text = text .. "\n" .. WHITE .. esc(target.text) .. "|r" end
    UI.AddMessage("lore", text, target)
  end
  if history then UI.historyFrame:Show() end
  if journey then UI.journeyPage:Show() end
end

-- Start a target's recording, replacing whatever plays now. Returns true if it started; without a recording nothing
-- plays (Voice.Narrate). The playlist leaves an open History list alone (it moves on by itself; you didn't just press
-- anything).
local function startTarget(target, fromPlaylist, keepProgress)
  if not target or not ns.Voice.CanPlay(target.key) then return false end
  -- Whether it starts by itself (LOR-420): an arrival, a quest giver's or a book's page say so on their target (Voice
  -- sets target.byItself before UI.ListenTo; its markAuto only comes after this has counted the start), and a flight's
  -- zone story is its playlist item's. Read once: the same target played again later is the player's doing.
  local byItself = target.byItself
  target.byItself = nil
  if fromPlaylist then
    local cur = UI.pl.items[UI.pl.pos]
    byItself = byItself or (cur and (cur.flight or cur.byItself))
  end
  if ns.lang and ns.lang.edition then
    local key, original = target.key:match("^(.-)#faq(%d+)$")
    local canonical = key and UI.FaqTarget(key, faqIndex(key, original)) or UI.EntryTarget(target.key)
    if not canonical then return false end
    canonical.asked, canonical.fromPlaylist = target.asked, target.fromPlaylist
    target = canonical
  end
  if not keepProgress then UI.RememberProgress() end
  ns.Voice.Stop()
  UI.speaking, UI.playingId = false, nil
  local progress = target and UI.progress[target.key]
  local resumed = target and validProgress(progress, target.key) and progress
  local options
  if resumed then
    options = {}
    for k, v in pairs(resumed) do options[k] = v end
    options.rate = ns.Voice.PlaybackRate()
  end
  local fresh = not (keepProgress or resumed)   -- from its start
  -- A story heard from its start opens with its title, when the voice telling the story has it: the title's recording
  -- plays first, then the story's (watchPlayback), as one story to the player.
  local served = ns.Voice.servedBy or {}
  local lead = fresh and not target.skipTitle and target.title and ns.Voice.CanPlay(target.title.id)
    and served[target.title.id] ~= nil and served[target.title.id] == served[target.key] and target.title or nil
  target.skipTitle = nil
  -- ... then the story from its section 1 (UI.StoryFrom), right away or once its title has been said.
  if fresh then
    target.afterTitle = lead and sectionOne(target) or nil
    if not lead then options = sectionOne(target) end
  elseif not resumed and target.afterTitle then
    options, target.afterTitle = target.afterTitle, nil
  end
  local clipId = lead and lead.id or target.key
  local function play(opts)
    local playOpts = {}
    if type(opts) == "table" then
      for k, v in pairs(opts) do playOpts[k] = v end
    end
    if not byItself then playOpts.manual = true end
    if target.npcId ~= nil and playOpts.npcId == nil then playOpts.npcId = target.npcId end
    if target.npcName ~= nil and playOpts.npcName == nil then playOpts.npcName = target.npcName end
    return fromPlaylist and ns.Voice.Play(clipId, playOpts) or ns.Voice.Narrate(clipId, playOpts)
  end
  local started = play(options)
  -- A title that won't start is left out: the story plays without it (LOR-1084: a broken or partial install).
  if not started and lead then
    lead, clipId, options, target.afterTitle = nil, target.key, target.afterTitle, nil
    started = play(options)
  end
  -- One that can't start at section 1 (a stale or broken piece) plays from its start, as before.
  if not started and options and options.section then started = play(nil) end
  if not started then return false end
  target.leading = lead and true or nil
  -- A quest giver's page started for a quest with a Chronicle page (target.story, its lore entry): that page is heard,
  -- as a story is once its recording starts (Voice.Play). The page's own clip isn't kept (Voice.ForgetQuestPages), so
  -- a quest's page stayed new and unticked however often its words played, from Play what's new too (LOR-1193).
  local _, qpart = ns.Voice.ParseQuestClip(target.key)
  if target.story and target.story ~= target.key and qpart then
    ns.Voice.MarkHeard(target.story)
  end
  if fresh then
    local kind = ns.Log.NarrationKind(target.key)
    target.started = byItself and "auto" or "user"   -- (watchPlayback counts its end the same way)
    ns.Log.Use("play", kind)
    ns.Log.Use(target.started .. "play", kind)
  elseif resumed and not target.started and (resumed.started == "auto" or resumed.started == "user") then
    target.started = resumed.started   -- picked up where it paused: as it started then (UI.RememberProgress)
  end
  UI.speaking, UI.playingId, UI.playingLabel = true, target.id, target.label
  UI.playingKey, UI.playingStory = target.key, target.story
  UI.playingNpc = (target.npcId or target.npcName) and { npcId = target.npcId, npcName = target.npcName } or nil
  target.fromPlaylist = fromPlaylist == true
  UI.activeTarget, UI.stoppedTarget = target, nil
  if ns.Voice.transport then UI.resumeTarget = target
  else UI.progress[target.key], UI.resumeTarget = nil, nil end
  local clip = ns.Voice.lastClip   -- a recording started: name it in its report box (ClipReport.lua)
  if clip and (clip.id == target.key or (lead and clip.id == lead.id)) then
    clip.label = target.label
    if target.npcId ~= nil and clip.npcId == nil then clip.npcId = target.npcId end
    if target.npcName ~= nil and clip.npcName == nil then clip.npcName = target.npcName end
    if clip.id == target.key and clip.text then
      local copy = {}
      for k, v in pairs(target) do copy[k] = v end
      -- A community recording's own words, and the name or question it was recorded with (Voice.ScopedClip).
      copy.text, copy.label, target = clip.text, clip.title or copy.label, copy
      UI.activeTarget, UI.resumeTarget = target, target
    end
  end
  if UI.historyFrame and not fromPlaylist then UI.historyFrame:Hide() end
  watchPlayback(#ns.Voice.Plain((lead or target).text) / 15 + 3)
  if fromPlaylist then
    local cur = UI.pl.items[UI.pl.pos]
    if cur and cur.flight then ns.Voice.autoSession[target.key] = true end
  end
  if not keepProgress then UI.ReadAlong(target, fromPlaylist) end
  target.asked = nil
  return true
end

-- A story's next passage, right after its recording ends (watchPlayback): keeps the story's read-along and counts.
function UI.StartPassage(target, fromPlaylist)
  return startTarget(target, fromPlaylist, true)
end

-- A seek/rate change restarts an actual segment, keeping queue position and one read-along item.
function UI.RestartTransport(target)
  local started = startTarget(target, target.fromPlaylist, true)
  if not started and target.fromPlaylist then UI.pl.state = "paused" end
  UI.UpdateListen()
  return started
end

-- Whether a target is what plays now: the same recording, started here or somewhere else. Quest passage keys
-- (#detail/#progress/#complete/#objectives) match quest:<id> for unified bubble/card triggers; Page.lua keeps
-- its separate "Listen to the story" pill idle while the quest giver speaks.
local QUEST_DIALOGUE_PASSAGES = {
  detail = true,
  progress = true,
  complete = true,
  objectives = true,
}

local function questPassageSuffix(key, prefix)
  if type(key) ~= "string" or type(prefix) ~= "string" then return nil end
  if key:sub(1, #prefix + 1) ~= (prefix .. "#") then return nil end
  local suf = key:sub(#prefix + 2)
  local part = suf:match("^(%a+):[mf]$") or suf
  return QUEST_DIALOGUE_PASSAGES[part] and part or nil
end

local function hasPassageKey(t, key)
  if type(t) ~= "table" or type(key) ~= "string" then return false end
  if t.title and t.title.id == key then return true end
  if type(t.passages) ~= "table" then return false end
  for _, p in ipairs(t.passages) do
    if p.id == key then return true end
  end
  return false
end

local function matchQuestPassage(tKey, playingKey)
  if type(tKey) ~= "string" or not tKey:match("^quest:%d+$") then return false end
  return questPassageSuffix(playingKey, tKey) ~= nil
end

function UI.IsPlayingTarget(t)
  if not (UI.speaking and t) then return false end
  local qMatch = matchQuestPassage(t.key, UI.playingKey)
  local matchKey = UI.playingKey == t.key or hasPassageKey(t, UI.playingKey) or qMatch
  if UI.playingKey and not matchKey then return false end
  if UI.playingId == t.id or qMatch then return true end
  return t.key ~= t.id and matchKey and ns.Voice.HasAudio(UI.playingKey or t.key)
end

-- Play a target. Pressing the one that's playing stops it; pressing anything else switches to it. A playing playlist
-- carries on by itself after something played by hand (LOR-1176; Mike, 11/5: "Should carry on by itself"), and a paused
-- one stays paused. The playlist's own current item resumes it. What starts by itself never comes over a playing
-- playlist (Voice.lua's rules), and pauses it if it ever does.
function UI.ListenTo(target, forcePlay)
  if not target then return end
  local pl = UI.pl
  if not forcePlay and UI.IsPlayingTarget(target) then return UI.StopAll(true) end
  local cur = pl.items[pl.pos]
  -- A quest page's playlist item has its lore entry's id, but pressing Listen on that lore starts another recording.
  if cur and cur.id == target.id and not cur.pages then
    pl.state = "playing"
    if not startTarget(target) then pl.state = "paused" end
  else
    local wasPlaying = pl.state == "playing"
    if wasPlaying then pl.state = target.byItself and "paused" or "waiting" end
    -- (nothing to play: the playlist's clip plays on, if it's still going)
    if not startTarget(target) and wasPlaying then pl.state = UI.speaking and "playing" or "paused" end
  end
  -- A quest giver's page you play by hand: its copy that came by itself and waits leaves, quietly (no double).
  if UI.speaking and UI.playingKey == target.key and type(target.key) == "string" and target.key:match("^quest:%d+#") then
    for j = #pl.items, math.max(pl.pos, 1), -1 do
      local it = pl.items[j]
      if it and it.target and it.target.key == target.key and not it.started
          and not (j == pl.pos and pl.state == "playing") then
        UI.LeaveQueue(it, L["already heard"], true)
      end
    end
  end
  UI.UpdateListen()
end

-- Stop any narration, whatever started it. A playlist pauses at the item it was on. A whole recording played by hand
-- (no saved position) is remembered so Shift-click can play it again (UI.ResumeStopped).
-- byYou: the player's own Stop or pause. On a list with more to play than a lone line that came by itself, it's the
-- player's pause (pl.youPaused): what comes by itself then joins its end and waits (UI.Admit, LOR-1475).
function UI.StopAll(byYou)
  local pl = UI.pl
  local cur = pl.items[pl.pos]
  if byYou and cur and pl.state ~= "paused" and (pl.items[pl.pos + 1] or not cur.byItself) then pl.youPaused = true end
  UI.pl.heldSolo, UI.pl.heldFrom = nil, nil   -- Stop during a hold wins: nothing carries on when it ends (UI.Release)
  UI.RememberProgress()
  local t = UI.activeTarget
  if UI.speaking and t and not t.fromPlaylist and not ns.Voice.transport then UI.stoppedTarget = t end
  ns.Voice.Stop()
  UI.playToken, UI.pl.token, UI.pl.holdAt = nil, nil, nil   -- (the queue is paused here now: UI.PlayNext's hold is over)
  UI.speaking, UI.playingId, UI.playingNpc = false, nil, nil
  if UI.pl.state ~= "paused" then UI.pl.state = "paused" end
  UI.UpdateListen()
end

-- Pick up what was stopped, before anything new (Shift-click, the play/pause key and the player's Play; Mike,
-- 2026-10-09: "I expect shift-clicking to simply play and pause and play again"). A story played by hand resumes from
-- its saved place (or, without one, starts again). One stopped with at least 90% played counts as done ("only remove
-- it if you've listened to most of it"): a story played by hand isn't picked up again, and the playlist moves on to
-- its next item. Returns true when it handled the click, even if the recording couldn't start (a missing segment
-- never falls through to something else); false leaves it to the playlist.
local DONE_SHARE = 0.9
local function heardMost(state)   -- (of what a full listen plays: from section 1, UI.StoryFrom)
  local from = UI.StoryFrom(state.target, state.row)
  return state.duration and state.duration > 0 and state.offset >= from + DONE_SHARE * (state.duration - from)
end
function UI.ResumeStopped()
  if UI.IsBusy() then return false end
  local state = UI.TransportState()
  if state and heardMost(state) then
    UI.progress[state.target.key], UI.resumeTarget = nil, nil
    if state.target.fromPlaylist then
      UI.PlaylistNext()
      return UI.IsBusy()
    end
    state = nil
  end
  if state and not state.target.fromPlaylist then
    UI.stoppedTarget = nil
    UI.ListenTo(state.target)
    return true
  end
  local t = UI.stoppedTarget
  if t and not state then
    UI.stoppedTarget = nil
    UI.ListenTo(t)
    return true
  end
  return false
end

-- Whether Shift-click would pick something up again (UI.ResumeStopped) rather than start the playlist or what's here.
function UI.HasStopped()
  if UI.IsBusy() then return false end
  local state = UI.TransportState()
  if state then
    return not state.target.fromPlaylist and not heardMost(state)
  end
  return UI.stoppedTarget ~= nil
end

-- Whether anything is playing, or a playlist is between two items.
function UI.IsBusy()
  return UI.speaking or UI.pl.state == "playing"
end

-- Stop what plays outside the queue (an arrival story making way: Voice keeps its place for later), leaving the queue
-- as it is.
function UI.StopSolo()
  if not UI.speaking or UI.pl.state == "playing" then return end
  UI.RememberProgress()
  ns.Voice.Stop()
  UI.speaking, UI.playingId, UI.playToken, UI.playingNpc = false, nil, nil, nil
end

-- Play an entry's narration and show its story in the chat, so what you hear is always on screen. Pressing it
-- again while it plays stops it (without posting the story twice).
function UI.PlayEntry(key, asked, forcePlay)
  local t = UI.EntryTarget(key)
  if not t then return end
  if not forcePlay and UI.IsPlayingTarget(t) then return UI.ListenTo(t) end
  t.asked = asked
  UI.ListenTo(t, forcePlay)
end


-- Playlist ---------------------------------------------------------------------------------------------------------
-- A queue of recorded narrations you build with + (Found, Here) or "Add to playlist" (chat). It plays them in
-- order with a short gap between. Stop anywhere pauses it at the current item; playing something by hand pauses it;
-- flight narration waits for it. State is in UI.pl (top of the file).
-- A quest is one item (UI.QueueQuest; on Mike's stream, 2026-10-04, only place stories would go in): its quest giver's
-- recorded pages one after another (it.quest, it.pages, and it.page, the one it's on), else its story's recording.

local GAP = 1.5   -- seconds between two items
local function clock() return GetTime and GetTime() or 0 end

-- The one queue (LOR-1388; the Design Lead's rules, ~/handoffs/audio-queue-review-1111.md, and Mike's pick, 11/11:
-- "every quest giver you click takes a turn in the order clicked"). A line that came by itself and can't play now
-- waits in the list, where the player sees it, instead of in a private slot it could be dropped from without a word.
local EARLIER_MAX = 50      -- Earlier keeps the last 50 of the session
local QUEST_WAIT = 600      -- a quest line waiting longer than this from its click is out of step: "waited too long"
local MAX_HOLD_RESTARTS = 2 -- a line in one recording a hold restarted this often gives up
local SKIP_NOTE = 4         -- seconds the player says what left
local QUEST_LINE = { handin = true, newquest = true, gossip = true }
local function questLine(it) return it ~= nil and QUEST_LINE[it.how] == true end
UI.IsQuestLine = questLine
local function bookLine(it) return it ~= nil and it.how == "book" end

-- Item `it` goes under Earlier, newest first: "played", or "skipped" and why. note: the player says so once, for a
-- few seconds (only for what the player didn't just do themselves: Design Lead, 11/11).
local function retire(it, outcome, why, note)
  local e = UI.pl.earlier
  it.outcome, it.why, it.paused, it.resume, it.resumePassage, it.resumeAfterLead = outcome, why, nil, nil, nil, nil
  for i = #e, 1, -1 do
    if e[i].id == it.id then table.remove(e, i) end
  end
  table.insert(e, 1, it)
  while #e > EARLIER_MAX do table.remove(e) end
  if note and outcome == "skipped" then
    local token = {}
    UI.skipNote = { text = string.format(L["Skipped: %s · %s"], it.label, why), title = it.label, why = why,
      token = token }
    C_Timer.After(SKIP_NOTE, function()
      if UI.skipNote and UI.skipNote.token == token then UI.skipNote = nil; UI.UpdateNowPlaying() end
    end)
  end
end

-- Whether item `it`, a line that came by itself, still makes sense at its turn: nil, or why it leaves and whether that
-- goes without a note (the player did it). A hand-in only ever waits too long; a new quest also leaves once it's done,
-- declined or abandoned. Built so a wrong guess is the mild one (the Architect, 11/11): a hand-in is never judged
-- declined, and an offer in your log (a chain that accepts by itself) counts as taken.
-- Anything else that came by itself (an arrival story, a book page, a recap or passage) asks Voice (Voice.LineCheck),
-- which may also say wait: a fight or a talk is on, so the list waits at it and goes on when that ends (UI.Kick).
local function turnCheck(it)
  if not questLine(it) then
    if not it.how or it.how == "flight" then return nil end
    return ns.Voice.LineCheck(it)
  end
  if clock() - (it.at or clock()) > QUEST_WAIT then return L["waited too long"] end
  if (ns.Voice.IsMuted and ns.Voice.IsMuted()) or ns.Voice.OnDemand() or not ns.Voice.QuestDialogue() then
    return L["turned off"], true
  end   -- (quest voices turned off while it waited)
  if it.target and ns.Voice.IsNpcMuted and ns.Voice.IsNpcMuted(it.target.npcId, it.target.npcName) then
    return L["muted"], true
  end
  if it.quest and ((ns.Voice.IsQuestExcluded and ns.Voice.IsQuestExcluded(it.quest))
      or (settings().skipRepeatableQuests == true and it.repeatable == true)) then
    return L["muted"], true
  end
  -- Taken while its quest giver was still greeting you (Voice's keepWaiting): its turn waits out the greeting.
  if it.notBefore and clock() < it.notBefore then return nil, nil, true end
  if it.how ~= "newquest" then return nil end
  local state = ns.Voice.QuestState(it.quest)
  -- Done counts as taken: a quest whose item comes with it, one whose item you carry, or a talk-to is done the moment
  -- you take it, and one handed in before its offer's turn was taken too. Its offer plays (Mike's stream 11/11, items 3
  -- and 5: "already done" skipped them).
  if state == "log" or state == "done" then it.inLog = true return nil end
  if state == nil then return nil end   -- (the client can't say; it plays)
  -- You clicked Accept and the log hasn't caught up, or the game refused it (a full log): the mild side, it plays.
  -- "Abandoned" needs the log to have had it (the Architect, 11/12).
  if it.taken and it.accepted and not it.inLog then return nil end
  if it.taken then return L["you abandoned it"], true end
  if it.declined then return L["you declined it"], true end
end

-- Where a quest line goes: after what's next ("Hear this next" keeps the front) and the quest lines already waiting,
-- ahead of book pages, stories and what you added. `first`: the first index still to begin.
local function questSlot(first)
  local items, slot = UI.pl.items, first
  while items[slot] and (items[slot].next or questLine(items[slot])) do slot = slot + 1 end
  return slot
end

-- Where a book page goes: after what's next, quest lines and earlier book pages (FIFO), ahead of zone lore and stories.
-- Even if a paused story sits ahead of earlier queued book pages, keep new book pages after those earlier pages.
local function bookSlot(first, limit)
  local items = UI.pl.items
  local stop = math.min(#items + 1, limit or (#items + 1))
  local slot = first
  while slot < stop and (items[slot].next or questLine(items[slot]) or bookLine(items[slot])) do
    slot = slot + 1
  end
  for i = slot, stop - 1 do
    if bookLine(items[i]) then slot = i + 1 end
  end
  return slot
end

local function hasQueuedBook(from)
  for i = from, #UI.pl.items do
    if bookLine(UI.pl.items[i]) then return true end
  end
  return false
end

-- Whether a hold stops what plays (UI.Hold): cutscenes and Willo stop everything; a fight in a group dungeon or raid
-- only what came by itself (the Design Lead, 11/11: someone who presses Listen in a dungeon meant it).
local function held() return next(UI.pl.holds) ~= nil end

-- Whether you paused the list and it has rows still to play: stopped there, or stopped behind what speaks now (a quest
-- giver you clicked, a story you asked to hear next: pl.holdAt), or a hold over it began while it was stopped. Only your
-- own pause or Stop counts (pl.youPaused, UI.StopAll): a start that failed, or Stop on a lone line that came by itself,
-- leaves the list as it always has been (the Architect's #3933 review, fix 2).
function UI.ListPaused()
  local pl = UI.pl
  if not (pl.youPaused and pl.items[pl.pos]) then return false end
  if pl.holdAt then return true end
  return pl.state == "paused" or (pl.state == "held" and pl.heldFrom == "paused")
end

-- The entry key and FAQ index behind a play target ("zone:elwynn#faq2" -> "zone:elwynn", 2), or nil for targets
-- that aren't a recorded story or answer (read-aloud answers have no key). A story's target names its entry (story):
-- a quest's plays its quest giver's words, under another key.
function UI.QueueRef(t)
  local key = t and (t.story or t.key)
  if not key then return nil end
  local base, fi = key:match("^(.-)#faq(%d+)$")
  if base then return base, faqIndex(base, fi) end
  return key, nil
end

-- Whether a story or answer can go in the playlist: it's recorded, and not a spoiler you haven't chosen to see. A
-- quest's story can when its quest giver's words are recorded, too (UI.CanQueueQuest).
function UI.CanQueue(key, idx)
  if not key then return false end
  if type(key) == "string" and key:sub(1, 6) == "recap:" and not idx then
    local t = ns.Storyline and ns.Storyline.RecapTargetForKey and ns.Storyline.RecapTargetForKey(key)
    return t ~= nil and ns.Voice.HasAudio(key) and ns.Voice.CanPlay(key)
  end
  local e = UI.engine and UI.engine.db.entries[key]
  if not e then return false end
  if not (ns.lang and ns.lang.edition) and not idx and e.t == "quest" and e.m
      and UI.CanQueueQuest(tonumber(e.m.id)) then return true end
  if not ns.Voice.HasAudio(idx and (faqID(key, idx)) or key) then return false end
  local f = idx and e.faq and e.faq[idx]
  if idx and not f then return false end
  return ns.Voice.CanPlay(idx and (faqID(key, idx)) or key)
end

function UI.PlaylistIndex(id)
  for i, it in ipairs(UI.pl.items) do
    if it.id == id then return i end
  end
end

-- The recording of page `p` of item `it` (a book's or a quest giver's), or nil when no voice you have read it. peek:
-- not to be played yet (UI.QuestPageClip).
local function itemPageClip(it, p, peek)
  if it.book then
    local clip = it.book .. "#" .. tostring(it.pages[p])
    return ns.Voice.HasAudio(clip) and clip or nil
  end
  return UI.QuestPageClip(it.quest, it.pages[p], peek, it.asked)
end

-- What item `it` plays now, as a target, or nil when nothing of it can (the voice changed since it was queued, say): a
-- story's or answer's recording, or a book's or quest's page it.page (else the next one that plays: it.page moves on to it).
-- Whether quest row `it` (one you added) heard recording clip already: its quest giver's page spoke by itself while this
-- row waited (it.heard, set in playCurrent), so it doesn't play again here (the Architect, LOR-1388 change 2: Mike heard
-- an offer twice). Only rows waiting then: one you add afterwards plays in full (#3817 review, fix 1).
local function questHeardKey(clip)
  return type(clip) == "string" and (clip:match("^(quest:%d+#%a+):[mf]$") or clip) or clip
end

local function rowHeard(it, clip)
  return clip ~= nil and it.heard ~= nil and (it.heard[clip] == true or it.heard[questHeardKey(clip)] == true)
end

-- Whether every recorded page of quest row `it` from page `from` on was heard that way.
local function restHeard(it, from)
  if not (it.pages and it.quest and it.heard and not it.book and not it.asked) then return false end
  for p = from or 1, #it.pages do
    local clip = itemPageClip(it, p, true)
    if clip and not rowHeard(it, clip) then return false end
  end
  return true
end


local function questObjectiveText(qid)
  if _G.QuestFrame and QuestFrame:IsShown() and ns.Voice.questKind == "detail" and GetQuestID and GetQuestID() == qid then
    local ok, raw = false, nil
    if _G.GetObjectiveText then ok, raw = pcall(GetObjectiveText) end
    if ok and type(raw) == "string" and raw:find("%S") then return raw end
  end
  local _, obj, sure = UI._logText(qid)
  if sure and type(obj) == "string" and obj:find("%S") then return obj end
  local q = ns.Log.KeptQuest(qid)
  local kept = q and q.objectives
  if type(kept) == "string" and kept:find("%S") then return ns.Capture.Personal(kept) end
  return nil
end

-- Restore paused segment state (skipping an already-heard title or stepping to the paused passage).
local function applyResumeTarget(t, it)
  if not t then return nil end
  if it.resumeAfterLead then t.skipTitle = true end
  local p = it.resumePassage
  if p and p > 0 then
    local step = t
    while step and (step.passage or 0) < p do step = nextPassage(step) end
    if step then return step end
    it.resumePassage = nil
    return nil
  end
  return t
end

local function itemTarget(it, byHand)
  if it.target then   -- a quest giver's page that came by itself: as the window had it (Voice.OnQuestFrame)
    if not ns.Voice.HasAudio(it.target.key) then return nil end
    local t = {}
    for k, v in pairs(it.target) do t[k] = v end
    if t.passages and not ns.Voice.QuestObjectives() then t.passages = nil end
    return applyResumeTarget(t, it)
  end
  if not it.pages then
    if not ns.Voice.HasAudio(it.id) or not UI.CanQueue(it.key, it.idx) then return nil end
    return applyResumeTarget(it.idx and UI.FaqTarget(it.key, it.idx) or UI.EntryTarget(it.key), it)
  end
  for p = it.page or 1, #it.pages do
    local clip = itemPageClip(it, p)
    if clip and not byHand and not it.asked and it.quest and rowHeard(it, clip) then clip = nil end   -- (heard: change 2)
    if clip then
      it.page = p
      if it.book then
        return { id = it.id, key = clip, label = it.label, text = ns.Voice.BookPageText(it.label, it.pages[p]) }
      end
      local kind = it.pages[p]
      local passages = kind == "detail" and ns.Voice.QuestObjectivesPassage(it.quest, clip, questObjectiveText(it.quest), it.asked) or nil
      local npcId, npcName
      if ns.Voice and ns.Voice.QuestNpc then npcId, npcName = ns.Voice.QuestNpc(it.quest, kind) end
      local res = applyResumeTarget({ id = it.id, key = clip, label = ns.Voice.questTitles[clip] or it.label,   -- (its language's, Voice.QuestClip)
        text = UI.QuestPageText(it.quest, kind), story = it.key, passages = passages,
        npcId = npcId, npcName = npcName }, it)
      if res then return res end
    end
  end
end

-- Whether item `it` can still play with the voices you have (UI.PlaylistVoiceChanged): a book or quest one of its pages.
local function playable(it)
  if it.target then return ns.Voice.HasAudio(it.target.key) end
  if not it.pages then return ns.Voice.HasAudio(it.id) end
  for p = 1, #it.pages do
    if itemPageClip(it, p, true) then return true end
  end
  return false
end

-- Go to item i, from its start (a quest from its first page). fade: what plays fades out (Next; rule 13).
local function goTo(i, replacing, fade)
  local pl = UI.pl
  if replacing then
    local prev = pl.items[pl.pos]
    if prev then prev.resume, prev.resumePassage, prev.resumeAfterLead = nil, nil, nil end
    UI.RememberProgress()
    ns.Voice.Stop(fade)
    UI.speaking, UI.playingId, UI.playToken, UI.activeTarget, UI.playingNpc = false, nil, nil, nil, nil
  end
  pl.pos = i
  if pl.items[i] then
    local it = pl.items[i]
    it.page = nil
    -- A story a quest giver or a hold paused carries on from its piece (it.resume, once); anything else from its start.
    if it.resume and not replacing then it.resume = nil return end
    it.resume, it.resumePassage, it.resumeAfterLead = nil, nil, nil
    UI.progress[it.id] = nil
    if it.pages then
      for p = 1, #it.pages do
        local clip = itemPageClip(it, p)
        if clip then UI.progress[clip] = nil end
      end
    end
  end
end

-- Remove the item at pl.pos, retire it, and pause if the next item is pl.holdAt (returns false when paused).
local function dropAtPos(it, outcome, why, note)
  local pl = UI.pl
  table.remove(pl.items, pl.pos)
  if it == pl.holdAt then pl.holdAt = pl.items[pl.pos] end
  retire(it, outcome, why, note)
  if pl.items[pl.pos] == pl.holdAt and pl.holdAt then   -- what you stopped stays stopped (UI.Admit)
    pl.state, pl.holdAt = "paused", nil
    UI.UpdateListen()
    return false
  end
  goTo(pl.pos)
  return true
end

-- Play items[pos]; startTarget posts the matching words only after its recording starts.
local function playCurrent(byHand)
  local pl = UI.pl
  pl.gate = nil
  local it = pl.items[pl.pos]
  -- A flight story may have been disabled (OnDemand) or heard another way while waiting, and a line that came by
  -- itself may be out of step by its turn (turnCheck) or restarted too often by holds (MAX_HOLD_RESTARTS). Explicit
  -- Play/Next/Previous/Jump (byHand) still replays whatever the player chooses.
  while it and not byHand do
    if it.flight and ((ns.Voice.IsMuted and ns.Voice.IsMuted()) or ns.Voice.OnDemand()
        or ns.Voice.autoSession[it.id] or (settings().skipHeard ~= false and ns.Voice.Heard(it.id))) then
      if ns.Voice.OnDemand() or (ns.Voice.IsMuted and ns.Voice.IsMuted()) then
        if not dropAtPos(it, "skipped", L["turned off"], false) then return end
      else
        goTo(pl.pos + 1)
      end
      it = pl.items[pl.pos]
    elseif it.byItself then
      local why, quiet, wait = turnCheck(it)
      if wait then   -- its turn, but a fight or a talk is on: the list waits here, and goes on when it ends (UI.Kick)
        pl.state, pl.gate = "waiting", true
        return UI.UpdateListen()
      end
      if not why and ((it.holdRestarts and it.holdRestarts > MAX_HOLD_RESTARTS) or it.fightCut) then
        why = L["interrupted"]
      end
      if not why then break end
      if why == L["interrupted"] or why == L["waited too long"] then ns.Log.Use("pl", "late") end
      if not dropAtPos(it, "skipped", why, not quiet) then return end
      it = pl.items[pl.pos]
    else
      break
    end
  end
  -- A quest you added whose quest giver already said all of it while it waited leaves as played (change 2); the next
  -- row gets the same turn checks (#3817 review, fix 3: a story that came by itself started in a fight).
  if it and not byHand and not it.started and restHeard(it, 1) then
    if not dropAtPos(it, "played") then return end
    return playCurrent(byHand)
  end
  if not it then return UI.PlaylistClear() end
  pl.token = nil
  if byHand then pl.holdAt, pl.youPaused = nil, nil end   -- you pressed Play or Next: the whole queue goes on (UI.PlayNext)
  -- A line you played by hand is yours from then on, as one that joined while you'd paused (it.kept): a quest giver
  -- who cuts in doesn't make it leave for where you are (LOR-1475, for LOR-1480: Mike 02:08, Play pressed in Darnassus
  -- on a stopped list, a hand-in cut in, and the story left "you left").
  if byHand and it.byItself then it.kept = true end
  -- Recorded narrations only (the voice may have changed since it was queued: then it has nothing to play).
  local function advanceCompleted()
    if pl.pos >= #pl.items then return UI.PlaylistClear() end
    if pl.items[pl.pos + 1] == pl.holdAt then
      pl.pos, pl.state, pl.holdAt = pl.pos + 1, "paused", nil
      return UI.UpdateListen()
    end
    goTo(pl.pos + 1)
    return playCurrent(byHand)
  end
  local hadResume = it.resumePassage ~= nil
  local target = itemTarget(it, byHand)
  if not target and not byHand and it.started and restHeard(it, it.page or 1) then
    -- What's left of a quest row you added was heard while it waited: it's done, and the list goes on (fix 2: it
    -- stopped here).
    return advanceCompleted()
  end
  if not target and hadResume and not it.resumePassage then
    it.resume, it.resumeAfterLead = nil, nil
    if byHand then target = itemTarget(it, true) else return advanceCompleted() end
  end
  if not target then
    pl.state = "paused"
    return UI.UpdateListen()
  end
  -- State first: if the clip ends at once, its end handler must see the playlist as playing.
  pl.state = "playing"
  if startTarget(target, true) then
    it.resume, it.resumePassage, it.resumeAfterLead = nil, nil, nil
    local first = not it.started
    it.started = true
    if it.byItself and it.quest and target.key then   -- (a quest giver's page: heard by the rows of it waiting now)
      for j = pl.pos + 1, #pl.items do
        local row = pl.items[j]
        if row.quest == it.quest and row.pages and not row.book then
          row.heard = row.heard or {}
          row.heard[questHeardKey(target.key)] = true
        end
      end
    end
    if it.byItself and it.how and not byHand then ns.Voice.OnLineStarted(it, first) end
  else
    pl.state = "paused"
  end
  UI.UpdateListen()
end

-- A fight or a talk the list waited at ended (Voice: after the settle): the line waiting there gets its turn again.
function UI.Kick()
  local pl = UI.pl
  if pl.gate and pl.state == "waiting" and not UI.speaking then playCurrent() end
end

-- Line `it`, waiting (or the one playing now), leaves for Earlier: skipped, and why. quiet: no note (the player did it).
function UI.LeaveQueue(it, why, quiet)
  local pl = UI.pl
  local i = it and UI.PlaylistIndex(it.id)
  if not i or i < pl.pos then return end
  if i == pl.pos and pl.state == "playing" and UI.speaking then return UI.DropCurrent(why) end
  table.remove(pl.items, i)
  if it == pl.holdAt then pl.holdAt = pl.items[i] end
  retire(it, "skipped", why, not quiet)
  if not pl.items[pl.pos] then
    UI.PlaylistClear()
  elseif i == pl.pos then
    goTo(pl.pos)
    if pl.items[pl.pos] == pl.holdAt then pl.state, pl.holdAt = "paused", nil
    elseif pl.gate then UI.Kick() end
  end
  UI.UpdateListen()
end

-- A clip ended on its own (watchPlayback). Move the playlist on after a short gap, unless something else starts first:
-- to a quest's next page, else the next item.
function UI.OnClipEnded()
  local pl = UI.pl
  if pl.state ~= "playing" and pl.state ~= "waiting" then return end
  if pl.state == "playing" then
    local it = pl.items[pl.pos]
    if it and it.pages and (it.page or 1) < #it.pages then
      it.page = (it.page or 1) + 1
    else
      if pl.pos >= #pl.items then return UI.PlaylistClear() end   -- that was the last one: the playlist is done
      -- The queue was paused here (UI.PlayNext): it stays paused, at its place and without losing a saved position.
      if pl.items[pl.pos + 1] == pl.holdAt then
        pl.pos, pl.state, pl.holdAt = pl.pos + 1, "paused", nil
        return UI.UpdateListen()
      end
      goTo(pl.pos + 1)
    end
    UI.UpdateListen()
  end
  local token = {}
  pl.token = token
  C_Timer.After(GAP, function()
    if pl.token ~= token or UI.speaking or (pl.state ~= "playing" and pl.state ~= "waiting") then return end
    playCurrent()
  end)
end

local function showToast(text)
  local t = UI.toast
  if not t then return end
  local token = {}
  t.token = token
  t.text:SetText(text)
  t:Show()
  C_Timer.After(3, function() if t.token == token then t:Hide() end end)
end

-- A short note about the playlist: over the conversation while the panel is open, else in the chat window (the quest
-- log's Lore button, the floating player).
local function note(text)
  if UI.frame and UI.frame:IsShown() then return showToast(GREY .. text .. "|r") end
  DEFAULT_CHAT_FRAME:AddMessage(T.CHAT_PREFIX .. text)
end

-- A quest's name when the caller has none: its story's, the one you read, the game's, else "Quest 123".
local function questName(qid, key)
  local e = key and UI.engine.db.entries[key]
  if e then return e.n end
  local kept = ns.Log.KeptQuest(qid)
  if type(kept) == "table" and type(kept.title) == "string" and kept.title ~= "" then return kept.title end
  local QL = _G.C_QuestLog
  local ok, t = false, nil
  if QL and QL.GetTitleForQuestID then ok, t = pcall(QL.GetTitleForQuestID, qid) end
  if ok and type(t) == "string" and t ~= "" then return t end
  return string.format(L["Quest %d"], qid)
end

-- The playlist item for quest qid, or nil when nothing of it is recorded: its quest giver's pages (UI.QuestPages) when
-- a voice has them, else its story when that's narrated. key: its lore entry (by default the quest's); title: its name
-- as the game shows it. asked: the player pressed Listen for its quest giver's words (UI.PlayQuestDialogue): only those.
-- page: only this page of theirs, as the quest window's and the log's + queues what their play plays.
local function questItem(qid, title, key, asked, page)
  local db = UI.engine.db
  key = key or db.index.quest[qid]
  if not (key and db.entries[key]) then key = nil end
  local it = { id = key or ("quest:" .. qid), key = key, quest = qid, label = title or questName(qid, key) }
  if page then asked = true end
  local pages = not page and UI.QuestPages(qid, false, asked) or {}
  if page and UI.QuestPageClip(qid, page, false, true) then pages[1] = page end
  if #pages > 0 then
    it.pages = pages
    it.asked = asked or nil
    return it
  end
  if not asked and key and ns.Voice.HasAudio(key) then return it end
end

-- A new item for a story (idx nil) or narrated answer, or nil when it can't be queued (a quest's story is its quest).
local function newItem(key, idx)
  if type(key) == "string" and key:sub(1, 6) == "recap:" and not idx then
    local t = ns.Storyline and ns.Storyline.RecapTargetForKey and ns.Storyline.RecapTargetForKey(key)
    if not (t and UI.CanQueue(key)) then return nil end
    return { id = key, key = key, label = t.label, how = "recap" }
  end
  local e = key and UI.engine.db.entries[key]
  if not e then return nil end
  local qid = not (ns.lang and ns.lang.edition) and not idx and e.t == "quest" and e.m and tonumber(e.m.id)
  if qid then return questItem(qid, nil, key) end
  if not UI.CanQueue(key, idx) then return nil end
  return { id = idx and (faqID(key, idx)) or key, key = key, idx = idx, label = idx and e.faq[idx].q or e.n }
end

-- Add item `it` to the end. The first item normally starts now or after what's playing; with a story paused outside the
-- queue it waits under that one (UI.RefreshPlaylist), which Play picks up first (UI.ResumeStopped).
-- deferStart keeps a stopped player paused when queuing from the composer. quiet omits the flash and note.
local function addItem(it, quiet, deferStart)
  local pl = UI.pl
  if not it or UI.QueuedIndex(it.id) then return false end   -- (one row per quest or book: UI.QueuedIndex)
  local played = UI.PlaylistIndex(it.id)
  if played then   -- played already, behind the current row: it joins again at the end (one row per id)
    table.remove(pl.items, played)
    if played < pl.pos then pl.pos = pl.pos - 1 end
  end
  pl.items[#pl.items + 1] = it
  UI.miniClosed = nil   -- the floating player's X put it away until something joins the queue (UI.ClosePlayer)
  if not quiet then
    UI.FlashPlayer()
    showToast(GOLD .. L["Added to your playlist:"] .. "|r " .. WHITE .. esc(it.label) .. "|r"
      .. GREY .. "  (" .. string.format(L["%d of %d"], #pl.items, #pl.items) .. ")|r")
  end
  if #pl.items == 1 then
    pl.pos = 1
    if pl.state == "held" or ((it.flight or it.byItself) and held()) then
      pl.state = "held"
      pl.heldFrom = (deferStart or (not pl.heldSolo and UI.PlayerSolo())) and (pl.heldFrom or "paused")
        or (pl.heldFrom == "playing" and "playing" or "waiting")
    elseif UI.speaking then pl.state = "waiting"
    elseif deferStart or UI.PlayerSolo() then pl.state = "paused"
    else return playCurrent() or true end
  end
  UI.UpdateListen()
  return true
end

-- Add a story (idx nil) or narrated answer to the end (addItem). Returns true if it was added.
function UI.PlaylistAdd(key, idx, quiet, deferStart)
  if not key or UI.QueuedIndex(idx and (faqID(key, idx)) or key) then return false end
  local added = addItem(newItem(key, idx), quiet, deferStart)
  if added and not quiet then ns.Log.Use("pl", "add") end   -- usage counts (LOR-435); QueueHere counts its own
  return added
end

local function placeAdmitted(it, quest, book)
  local pl = UI.pl
  local speakingHere = UI.speaking and pl.state == "playing"
  local cur = pl.items[pl.pos]
  -- Priority: quests first, then book pages (FIFO), then zone lore / stories.
  local first = speakingHere and pl.pos + 1 or math.max(pl.pos, 1)
  local keepPaused = book and pl.state == "paused" and cur and (questLine(cur) or bookLine(cur) or hasQueuedBook(pl.pos))
  local limit
  if pl.state == "paused" and cur and not keepPaused then
    -- What you stopped stays stopped (the Design Lead's (g), 11/11): this line speaks in its turn, ahead of the
    -- stopped rows, and the list stops again there. (Over a story you play outside the list too: the list it
    -- paused stays paused.)
    pl.holdAt = pl.holdAt or cur
    limit = UI.PlaylistIndex(pl.holdAt.id)
  elseif pl.holdAt and not quest then
    -- The same while a quest giver speaks over the list you stopped: a book or story found now speaks before it stops again.
    limit = UI.PlaylistIndex(pl.holdAt.id)
  end
  local slot = quest and questSlot(first) or book and bookSlot(first, limit) or (#pl.items + 1)
  if limit and limit < slot then slot = limit end
  table.insert(pl.items, slot, it)
  -- The list waits at a line a fight or a talk keeps back (pl.gate): a quest line or book going ahead of it plays now.
  local gated = pl.gate and pl.state == "waiting" and not UI.speaking and slot <= pl.pos
  if gated then goTo(pl.pos); playCurrent() end
  if pl.state == "paused" and not keepPaused then
    if held() then pl.state, pl.heldFrom = "held", "playing"
    elseif UI.speaking then pl.state = "waiting"
    else goTo(pl.pos); playCurrent() end
  end
end

-- A line that came by itself joins the queue (LOR-1388). A quest giver's goes after what's next and the quest lines
-- already waiting, ahead of stories and what you added (questSlot); anything else at the end. It never cuts off what
-- speaks, except a story that came by itself, which a quest giver pauses: the story carries on after the run, from
-- its piece, however many runs come (rule 3; Mike 11/11, the zone story waits through the run and carries on after).
-- Rule 12's three-pause limit (LOR-673) is gone (cleanup 11/15, item 14; the Design Lead, ledger 30571): only leaving
-- its zone ends it then. With nothing playing it starts now, unless a hold is on (UI.Hold). A stopped list
-- stays stopped: a quest giver still speaks, then the list stops again where you stopped it (pl.holdAt; the Design
-- Lead's answer e, 11/11). Returns true if it joined.
function UI.Admit(it)
  local pl = UI.pl
  if not it then return false end
  -- The same quest giver's page, played already and still behind the current one (Previous keeps it): it goes to
  -- Earlier, and this one joins (a quest abandoned and taken again speaks again: docs/qa/narration-queue.md, 27b).
  local old = UI.PlaylistIndex(it.id)
  if old and old < pl.pos and questLine(it) and pl.items[old].byItself then
    retire(table.remove(pl.items, old), "played")
    pl.pos, old = pl.pos - 1, nil
  end
  if old then return false end
  it.byItself, it.at = true, it.at or clock()
  UI.miniClosed = nil   -- (joining the queue brings a closed player back, as addItem)
  local quest, book = questLine(it), bookLine(it)
  -- One queue (LOR-1475; Mike's stream 11/12, 23:07: "When I paused the player and then I went to an area that had a
  -- narration I didn't hear, it started its own queue... And then at the end, my previous queue is still waiting"). With
  -- the list paused, nothing starts by itself but a quest giver you clicked or a book you opened: a story joins the end
  -- and waits for your Play, wherever you are by then (it.kept: Voice.LineCheck).
  if not quest and not book and UI.ListPaused() then
    it.kept = true
    pl.items[#pl.items + 1] = it
    UI.FlashPlayer()
    UI.UpdateListen()
    return true
  end
  local soloGossip = quest and it.how ~= "gossip" and UI.speaking
    and ns.GossipVoice and ns.GossipVoice.IsGossipClip and ns.GossipVoice.IsGossipClip(UI.playingKey)
  if #pl.items == 0 then
    pl.items[1], pl.pos = it, 1
    if soloGossip then
      ns.Voice.Stop(true)
      UI.speaking, UI.playingId, UI.playToken = false, nil, nil
      if held() then pl.state, pl.heldFrom = "held", "playing" else playCurrent() end
      if ns.GossipVoice.OnClosed then ns.GossipVoice.OnClosed() end
    elseif held() then pl.state, pl.heldFrom = "held", "playing"
    elseif UI.speaking then pl.state = "waiting"   -- behind what plays outside the list
    else playCurrent() end
    UI.FlashPlayer()
    UI.UpdateListen()
    return true
  end
  local speakingHere = UI.speaking and pl.state == "playing"
  local cur = pl.items[pl.pos]
  if quest and speakingHere and cur and (cur.byItself or cur.flight) and not questLine(cur) then
    -- A story that came by itself makes way for the quest giver (it fades: rule 13), and carries on after the run, as
    -- often as a run comes (no count: cleanup 11/15, item 14).
    local t = UI.activeTarget
    UI.RememberProgress()
    ns.Voice.Stop(true)
    UI.speaking, UI.playingId, UI.playToken = false, nil, nil
    cur.paused, cur.resume = true, true
    if t and t.passage then cur.resumePassage = t.passage end
    table.insert(pl.items, pl.pos, it)
    goTo(pl.pos)
    if held() then pl.state, pl.heldFrom = "held", "playing" else playCurrent() end
  elseif quest and it.how ~= "gossip" and ((speakingHere and cur and cur.how == "gossip") or soloGossip) then
    -- A recorded quest voice takes over immediately from active gossip (auto or manual solo; no overlap, no arrival flash).
    ns.Voice.Stop(true)
    UI.speaking, UI.playingId, UI.playToken = false, nil, nil
    if speakingHere and cur and cur.how == "gossip" then
      retire(table.remove(pl.items, pl.pos), "skipped", L["window closed"])
    elseif pl.state == "paused" and cur then
      pl.holdAt = pl.holdAt or cur
    end
    table.insert(pl.items, pl.pos, it)
    goTo(pl.pos)
    if held() then pl.state, pl.heldFrom = "held", "playing" else playCurrent() end
    if ns.GossipVoice and ns.GossipVoice.OnClosed then ns.GossipVoice.OnClosed() end
  else
    placeAdmitted(it, quest, book)
  end
  UI.FlashPlayer()
  UI.UpdateListen()
  return true
end

-- The quest line `id` (waiting or playing): its item and index, or nil.
function UI.QueuedLine(id)
  local i = UI.PlaylistIndex(id)
  if i and i >= UI.pl.pos then return UI.pl.items[i], i end
end

-- A book's page that came by itself takes the place of the story of the item it is (a letter you looted, then opened),
-- waiting or playing: one row for one thing (the plan's N9). When waiting, it moves to book priority if needed.
-- Returns true if it did.
function UI.TakePlace(it)
  local pl, thing = UI.pl, thingOf(it.id)
  for j = math.max(pl.pos, 1), #pl.items do
    local row = pl.items[j]
    if row.how == "found" and thingOf(row.id) == thing then
      it.byItself, it.at = true, clock()
      if j == pl.pos and UI.speaking and pl.state == "playing" then
        ns.Voice.Stop(true)
        UI.speaking, UI.playingId, UI.playToken = false, nil, nil
        retire(row, "skipped", L["you opened it"])   -- (no note: you did it)
        pl.items[j] = it
        goTo(pl.pos, true)
        playCurrent()
      elseif j == pl.pos or row == pl.holdAt then
        it.replaced = row
        pl.items[j] = it
        if pl.holdAt == row then pl.holdAt = it end
        if j == pl.pos and pl.gate and pl.state == "waiting" and not UI.speaking then
          goTo(pl.pos)
          playCurrent()
        end
      else
        it.replaced = row
        table.remove(pl.items, j)
        placeAdmitted(it, false, true)
      end
      UI.UpdateListen()
      return true
    end
  end
  return false
end

-- The line playing now leaves for good: skipped, and why (no note: the player did it), or just ended. The list goes on.
function UI.DropCurrent(why)
  local pl = UI.pl
  local cur = pl.items[pl.pos]
  if not (cur and pl.state == "playing") then
    if UI.speaking then UI.StopAll() end
    return
  end
  ns.Voice.Stop()
  UI.speaking, UI.playingId, UI.playToken, UI.playingNpc = false, nil, nil, nil
  table.remove(pl.items, pl.pos)
  if why then retire(cur, "skipped", why) else retire(cur, "played") end
  local nxt = pl.items[pl.pos]
  if nxt and nxt == pl.holdAt then
    pl.state, pl.holdAt = "paused", nil
  elseif nxt then
    goTo(pl.pos)
    playCurrent()
  else
    UI.PlaylistClear()
  end
  UI.UpdateListen()
end

-- Hold what speaks (cutscenes, Willo, a fight in a group dungeon or raid; why: "cutscene", "willo", "fight"): it stops,
-- keeps its place and its piece, and carries on when every hold is released (UI.Release). onlyByItself: what you
-- started plays on (a fight). A line in one recording starts over after a hold, so it gives up after a few (playCurrent's
-- MAX_HOLD_RESTARTS), and one 90% heard counts as done. A dungeon pull ends a story outright (fightCut). Pressing Stop
-- during a hold wins: the list stays stopped.
local HOLD_MAX = { willo = 120, spoken = 300, othervoice = 180, cutscene = 300, fight = 600 }   -- a hold the game never ends lets go by itself
function UI.Hold(why, onlyByItself)
  local pl = UI.pl
  local token = {}
  pl.holds[why] = token
  C_Timer.After(HOLD_MAX[why] or 300, function() if pl.holds[why] == token then UI.Release(why) end end)
  if pl.state == "held" then return end
  if UI.speaking then
    if onlyByItself and not ns.Voice.AutoPlayingNow() then return end
    local fromList = pl.state == "playing"
    local cur = fromList and pl.items[pl.pos]
    local t = UI.activeTarget
    local clipKey = (t and t.leading and t.title and t.title.id) or UI.playingKey
    local share = ns.Voice.HeardShare and ns.Voice.HeardShare(clipKey)
    UI.RememberProgress()
    ns.Voice.Stop(true)   -- (it fades: rule 13)
    UI.speaking, UI.playingId, UI.playToken = false, nil, nil
    if cur then
      local more = share and share >= 0.9 and t and not t.leading and nextPassage(t) or nil
      if share and share >= 0.9 and t and t.leading then
        cur.resume, cur.resumeAfterLead = true, true
      elseif more then
        UI.progress[t.key] = nil
        cur.resume, cur.resumePassage = true, more.passage
      elseif share and share >= 0.9 and cur.pages and (cur.page or 1) < #cur.pages then
        cur.page = (cur.page or 1) + 1
        cur.resume, cur.resumePassage = true, nil
      elseif share and share >= 0.9 then   -- heard all but the end: done
        if pl.pos >= #pl.items then UI.PlaylistClear(); UI.UpdateListen(); return end
        goTo(pl.pos + 1)
      else
        cur.resume = true
        if t and t.passage then cur.resumePassage = t.passage end
        if not (t and UI.progress[t.key]) and why ~= "spoken" and why ~= "othervoice" then
          cur.holdRestarts = (cur.holdRestarts or 0) + 1
        end
        -- A dungeon pull ends a story that came by itself: it doesn't start over at the next calm (playCurrent sends it
        -- to Earlier, where Play plays it). Pulls come every few seconds, and on stream the Crag of the Everliving's story
        -- started and stopped three times, then Shadowfang Keep's was told again from the top (Mike, 11/10). A quest
        -- giver's line still waits for the calm, and so does a row you played yourself (kept: it's yours, rev 5).
        if why == "fight" and not questLine(cur) and not cur.kept then cur.fightCut = true end
      end
      pl.heldFrom = "playing"
    else
      local solo = t
      if share and share >= 0.9 then
        if t and t.leading then
          solo = {}
          for k, v in pairs(t) do solo[k] = v end
          solo.leading, solo.skipTitle = nil, true
        else
          solo = t and nextPassage(t) or nil
        end
      end
      pl.heldSolo, pl.heldFrom = solo, pl.state
    end
    pl.state = "held"
  elseif pl.state == "playing" or pl.state == "waiting" then   -- between two lines
    local cur = pl.items[pl.pos]
    if onlyByItself and cur and not cur.byItself and not cur.flight then return end
    pl.heldFrom, pl.state = pl.state, "held"
  end
  UI.UpdateListen()
end

-- A hold ends; once none is left, what it held carries on (the callers wait out the settle first: Voice.lua).
function UI.Release(why)
  local pl = UI.pl
  pl.holds[why] = nil
  if held() or pl.state ~= "held" then return end
  local solo, from = pl.heldSolo, pl.heldFrom
  pl.heldSolo, pl.heldFrom = nil, nil
  if solo then
    local autoSolo = solo.byItself or solo.started == "auto"
    local allowed = not autoSolo or not ns.Voice.AutoTargetAllowed or ns.Voice.AutoTargetAllowed(solo)
    pl.state = from == "playing" and "waiting" or (from or "paused")
    if allowed and startTarget(solo) then
      UI.UpdateListen()
      return
    end
    if pl.state == "waiting" and pl.items[pl.pos] and not UI.speaking then
      pl.state = "playing"
      playCurrent()
    elseif pl.state == "waiting" and not UI.speaking then
      pl.state = "paused"
    end
  elseif pl.items[pl.pos] then
    if UI.speaking then
      pl.state = "waiting"
    else
      pl.state = "playing"
      playCurrent()
    end
  else
    pl.state = "paused"
  end
  UI.UpdateListen()
end

-- Next on what plays now: it ends for good (Earlier keeps it, to replay) and the list goes on. Returns true if it did.
function UI.SkipCurrent()
  local pl = UI.pl
  if pl.state == "playing" or pl.state == "held" then return UI.PlaylistNext() end
  if UI.speaking then   -- a story outside the list: it goes, and a list waiting for it goes on
    UI.PlayerClearStory()
    return true
  end
  return UI.PlaylistNext()
end

-- Clear waiting (/lore clear, its key): every waiting line that came by itself leaves, the paused story too; what you
-- added stays. Returns how many left.
function UI.ClearWaiting()
  local pl, n = UI.pl, 0
  for i = #pl.items, pl.pos + 1, -1 do
    local it = pl.items[i]
    if it.byItself then
      table.remove(pl.items, i)
      if it == pl.holdAt then pl.holdAt = pl.items[i] end
      retire(it, "skipped", L["cleared"])
      n = n + 1
    end
  end
  local cur = pl.items[pl.pos]
  if cur and cur.byItself and pl.state ~= "playing" and not UI.speaking then   -- the one about to begin
    table.remove(pl.items, pl.pos)
    retire(cur, "skipped", L["cleared"])
    n = n + 1
    if #pl.items == 0 or pl.pos > #pl.items then UI.PlaylistClear() else goTo(pl.pos) end
  end
  if pl.heldSolo and (pl.heldSolo.byItself or pl.heldSolo.started == "auto") then
    pl.heldSolo = nil
    if pl.state == "held" and not pl.items[pl.pos] then pl.state, pl.heldFrom = "paused", nil end
    n = n + 1
  end
  if n > 0 then ns.Log.Use("pl", "clearwait") end
  UI.UpdateListen()
  return n
end

-- A row under Earlier from before this list (pl.earlier): it plays now, as one you added, and the list carries on.
function UI.PlayEarlier(k)
  local old = UI.pl.earlier[k]
  if not old then return end
  local it = {}
  for key, v in pairs(old) do it[key] = v end
  it.outcome, it.why, it.byItself, it.at, it.how, it.started, it.pauses, it.holdRestarts = nil, nil, nil, nil, nil, nil, nil, nil
  it.declined, it.taken, it.next, it.resume, it.resumePassage, it.resumeAfterLead, it.paused, it.fightCut =
    nil, nil, nil, nil, nil, nil, nil, nil
  local pl = UI.pl
  local at = UI.PlaylistIndex(it.id)
  if at then table.remove(pl.items, at); if at < pl.pos then pl.pos = pl.pos - 1 end end
  at = math.min(pl.pos, #pl.items) + 1
  table.insert(pl.items, at, it)
  UI.miniClosed = nil
  goTo(at, true)
  playCurrent(true)
end

-- Shift-click on a quest wherever the add-on lists one (its Lore button in the quest log and the quest window, Your
-- quests, the Journey page and its Completed list, the player while its quest giver speaks): its narration joins the
-- playlist (questItem), or a short note says it's there already, or that nothing of it is recorded: never a silent
-- item, since the playlist plays recordings only. title: its name as the game shows it. page: only that page of its
-- quest giver's (questItem). Returns true if it was added.
function UI.QueueQuest(qid, title, page)
  qid = tonumber(qid)
  if not (qid and UI.engine) then return false end
  local key = UI.engine.db.index.quest[qid]
  if not UI.engine.db.entries[key or ""] then key = nil end
  local label = title or questName(qid, key)
  if UI.QueuedIndex(key or ("quest:" .. qid)) then
    note(string.format(L["%s is already in your playlist."], esc(label)))
    return false
  end
  local it = questItem(qid, title, key, nil, page)
  if not (it and addItem(it)) then
    note(string.format(L["%s isn't narrated yet."], esc(label)))
    return false
  end
  ns.Log.Use("pl", "quest")
  -- With the panel closed the note over the conversation can't show: the chat says it.
  if not (UI.frame and UI.frame:IsShown()) then
    DEFAULT_CHAT_FRAME:AddMessage(T.CHAT_PREFIX .. L["Added to your playlist:"] .. " " .. WHITE .. esc(it.label)
      .. "|r")
  end
  return true
end

-- Whether adding quest qid would work now, words checked as adding checks them: the quest window's and the log's + only
-- shows then, so it never just says it isn't narrated.
function UI.CanAddQuest(qid)
  qid = tonumber(qid)
  return qid ~= nil and UI.engine ~= nil and questItem(qid) ~= nil
end

-- The id quest qid's item has in the playlist (questItem).
function UI.QuestItemId(qid)
  local key = UI.engine.db.index.quest[tonumber(qid)]
  return UI.engine.db.entries[key or ""] and key or ("quest:" .. tostring(qid))
end

-- The + on a quest's pill, as UI.DoQueueAction on a row's: adds it (only `page`, if given), takes it out, or stops it.
function UI.DoQueueQuest(qid, title, page)
  local id = UI.QuestItemId(qid)
  local action = UI.QueueAction(id)
  if action == "add" then UI.QueueQuest(qid, title, page)
  elseif action == "stop" then UI.StopAll(true)
  else UI.RemoveQueued(id) end
end

-- The + on a book's pill: the book (Voice.OpenBook) goes in as one item, its recorded pages in order, wherever you are
-- in it; takes it out again, or stops it while it plays. A book plays on with its window closed, as a playlist does.
function UI.DoQueueBook(book)
  local action = UI.QueueAction(book.id)
  if action == "stop" then return UI.StopAll(true) end
  if action ~= "add" then return UI.RemoveQueued(book.id) end
  if addItem({ id = book.id, label = book.title, book = book.stem, pages = book.pages }) then
    ns.Log.Use("pl", "book")
    if not (UI.frame and UI.frame:IsShown()) then
      DEFAULT_CHAT_FRAME:AddMessage(T.CHAT_PREFIX .. L["Added to your playlist:"] .. " " .. WHITE .. esc(book.title) .. "|r")
    end
  end
end

-- Whether quest qid can go in the playlist, at a quick look (tooltips and the +; adding checks its words against the
-- game's too, UI.QueueQuest): a voice recorded its quest giver's words, or its story.
function UI.CanQueueQuest(qid)
  qid = tonumber(qid)
  if not (qid and UI.engine) then return false end
  if #UI.QuestPages(qid, true) > 0 then return true end
  local key = UI.engine.db.index.quest[qid]
  return key ~= nil and ns.Voice.HasAudio(key) or false
end

-- Whether a voice recorded what quest qid's giver said, so its Chronicle page has a Listen for it (and so
-- UI.PlayQuestDialogue plays): whatever Speak quest dialogue says. Never on a contributor's edition (no quest dialogue).
function UI.HasQuestDialogue(qid)
  qid = tonumber(qid)
  return qid ~= nil and UI.engine ~= nil and #UI.QuestPages(qid, true, true) > 0
end

-- Listen on a quest's Chronicle page, for what its quest giver said: the recorded offer, then what they said when you
-- handed it in once you have, as one playlist item that plays now, after the item you were on. Pressed on purpose, so it
-- plays with Speak quest dialogue off (that setting is for what plays by itself): UI.QuestPageClip, asked. Pressing it
-- while it plays stops it. Returns true when it plays or stopped; false when nothing of it is recorded.
function UI.IsPlayingQuestDialogue(qid)
  qid = tonumber(qid)
  if not (qid and UI.speaking) then return false end
  local pl = UI.pl
  local cur = pl and pl.items and pl.items[pl.pos]
  local key = UI.engine and UI.engine.db and UI.engine.db.index.quest[qid]
  local id = key or ("quest:" .. qid)
  if UI.playingId == id and cur and cur.id == id and cur.pages then return true end
  return questPassageSuffix(UI.playingKey, "quest:" .. qid) ~= nil
end

function UI.PlayQuestDialogue(qid)
  qid = tonumber(qid)
  if not (qid and UI.engine) then return false end
  local pl = UI.pl
  local key = UI.engine.db.index.quest[qid]
  local id = key or ("quest:" .. qid)
  local cur = pl.items[pl.pos]
  if UI.speaking and UI.playingId == id and cur and cur.id == id and cur.pages and cur.asked then
    UI.StopAll(true)
    return true
  end
  local it = questItem(qid, nil, key, true)
  if not (it and it.pages) then return false end
  local at = UI.PlaylistIndex(id)
  if at then
    pl.items[at] = it   -- (its pages as they stand now)
  else
    at = math.min(pl.pos, #pl.items) + 1
    table.insert(pl.items, at, it)
  end
  UI.miniClosed = nil
  goTo(at, true)
  playCurrent(true)
  return pl.state == "playing"
end

-- Flight narration: a zone's recorded story joins the playlist instead of cutting into what's playing, so zones
-- crossed quickly play one after another. If you paused the list, it joins the end and waits for your Play, as
-- everything that comes by itself does then (one queue: LOR-1475, UI.Admit).
function UI.PlaylistAddFlight(key)
  if not UI.CanQueue(key) or UI.PlaylistIndex(key) then return false end
  local it = newItem(key)
  if it then it.flight = true end
  return addItem(it)
end

-- The narration key while something else plays (LOR-1176; Mike, 11/5: "just move it up to the beginning of the queue.
-- I don't think anyone really wants their recording to be interrupted"): what plays carries on to its end and this
-- story goes right after it, moved up if it's queued already, never in twice. A story playing outside a paused queue:
-- this one plays after it, then the queue stops again at the place it was paused (pl.holdAt, OnClipEnded). Returns
-- true, with a short note, when it's next; false when it has no recording to queue.
function UI.PlayNext(key)
  local pl = UI.pl
  local at = UI.PlaylistIndex(key)
  local it = at and pl.items[at] or newItem(key)
  if not it then return false end
  if pl.state == "paused" then
    pl.holdAt = pl.holdAt or pl.items[pl.pos]
    pl.state = "waiting"
  end
  -- The hold marks the first of what was paused: this story leaving that spot hands it to the one behind.
  if at and it == pl.holdAt then pl.holdAt = pl.items[at + 1] end
  -- Playing, items[pos] is what plays, so this goes after it. Waiting, or in the gap between two, items[pos] only
  -- begins next, so this goes in its place: what the note says is what plays.
  local slot = pl.state == "playing" and UI.speaking and pl.pos + 1 or math.max(pl.pos, 1)
  it.next = true   -- (quest lines that come by themselves go behind it: UI.Admit)
  if not at then
    table.insert(pl.items, slot, it)
  elseif at ~= pl.pos and at ~= slot then
    table.remove(pl.items, at)
    if at < pl.pos then pl.pos, slot = pl.pos - 1, slot - 1 end
    table.insert(pl.items, slot, it)
  end
  pl.pos = math.max(pl.pos, 1)
  UI.miniClosed = nil   -- (joining the queue brings a closed player back, as addItem)
  ns.Log.Use("pl", "add")
  UI.FlashPlayer()
  note(string.format(L["%s plays next."], esc(it.label)))
  UI.UpdateListen()
  return true
end

-- Shift-click or the play key with an empty playlist (Mike, 2026-09-30): queue everything narrated where you are
-- and start it. The area's story, then its answers; the zone's story, then its answers; in a dungeon, its bosses in
-- encounter order. A story playing already isn't queued again: the rest waits for it to end (Core's
-- playlistPlayPause). Returns how many were queued (0: nothing else here is narrated).
function UI.QueueHere()
  local db, n = UI.engine.db, 0
  local _, z, zkey, sub, place = herePlace(ns.Context.Snapshot())
  local function add(key, idx)
    if UI.speaking and UI.playingId == (idx and (faqID(key, idx)) or key) then return end
    if UI.PlaylistAdd(key, idx, true) then n = n + 1 end
  end
  for _, k in ipairs({ sub or false, zkey or false }) do
    if k then
      add(k)
      for i in ipairs(db.entries[k].faq or {}) do add(k, i) end
    end
  end
  for _, bk in ipairs(z and z.t == "dungeon" and z.b or {}) do add(bk) end
  if n > 0 then
    ns.Log.Use("pl", "here")
    UI.FlashPlayer()
    showToast(GOLD .. L["Playing everything narrated here:"] .. "|r " .. WHITE .. esc(place or "") .. "|r"
      .. GREY .. "  (" .. string.format(n == 1 and L["%d narration"] or L["%d narrations"], n) .. ")|r")
  end
  return n
end

-- A chapter's green + in Found (LOR-582, Mike on stream: "I kinda wanna have an ability to queue all of these"): the
-- stories join the playlist in that order, a dungeon's bosses right after its own story (as QueueHere does) unless
-- `exact` (Found lists only the bosses you've met). Spoilers and what's queued already stay out; the first one starts
-- if nothing plays. Returns how many joined.
function UI.QueueGroup(keys, label, exact)
  local zones, n = UI.engine.db.zones, 0
  local function add(k)
    if UI.CanQueue(k) and not UI.QueuedIndex(k) and UI.PlaylistAdd(k, nil, true) then n = n + 1 end
  end
  for _, k in ipairs(keys or {}) do
    add(k)
    local z = zones[k:match("^zone:(.+)$") or ""]
    for _, bk in ipairs(not exact and z and z.t == "dungeon" and z.b or {}) do add(bk) end
  end
  if n > 0 then
    ns.Log.Use("pl", "add")
    UI.FlashPlayer()
    showToast(GOLD .. L["Added to your playlist:"] .. "|r " .. WHITE .. esc(label or "") .. "|r"
      .. GREY .. "  (" .. string.format(n == 1 and L["%d narration"] or L["%d narrations"], n) .. ")|r")
  else
    note(L["Everything here is already in your playlist."])
  end
  if ns.Book.OnTab() then ns.Book.Changed() end
  return n
end

-- Play or pause the playlist. Segmented clips retain their boundary; whole files restart the current item,
-- replacing anything played by hand. Returns false with nothing queued.
function UI.PlaylistToggle()
  if #UI.pl.items == 0 then return false end
  if UI.pl.state == "playing" then UI.StopAll(true) else ns.Log.Use("pl", "play"); playCurrent(true) end
  return true
end

-- The next item; after the last one the playlist ends. Returns false with nothing queued.
function UI.PlaylistNext()
  local pl = UI.pl
  if #pl.items == 0 then return false end
  ns.Log.Use("pl", "next")
  if pl.pos >= #pl.items then
    if pl.state == "playing" and UI.speaking then ns.Voice.Stop(true) end   -- (it fades: rule 13)
    UI.PlaylistClear()
  else
    goTo(pl.pos + 1, true, true)
    playCurrent(true)
  end
  return true
end

-- The previous item (the first one starts again).
function UI.PlaylistPrev()
  local pl = UI.pl
  if #pl.items == 0 then return false end
  ns.Log.Use("pl", "prev")
  goTo(math.max(1, pl.pos - 1), true)
  playCurrent(true)
  return true
end

function UI.PlaylistJump(i)
  local pl = UI.pl
  if not pl.items[i] then return end
  ns.Log.Use("pl", "jump")
  goTo(i, true)
  playCurrent(true)
end

-- Empty the playlist. Stops the playlist's own clip, not something you played by hand.
function UI.PlaylistClear()
  local pl = UI.pl
  -- What played goes under Earlier for the session (LOR-1388); what never began just goes.
  for i = 1, #pl.items do
    local it = pl.items[i]
    if (i < pl.pos or it.started) and not it.outcome then retire(it, "played") end
  end
  if pl.state == "playing" and UI.speaking then
    ns.Voice.Stop()
    UI.speaking, UI.playingId = false, nil
  end
  if UI.resumeTarget and UI.resumeTarget.fromPlaylist then
    UI.progress[UI.resumeTarget.key], UI.resumeTarget = nil, nil
  end
  if UI.activeTarget and UI.activeTarget.fromPlaylist then UI.activeTarget = nil end
  pl.items, pl.pos, pl.state, pl.token, pl.holdAt, pl.heldFrom, pl.heldSolo = {}, 0, "paused", nil, nil, nil, nil
  pl.gate, pl.youPaused = nil, nil
  UI.UpdateListen()
end

-- The queue's Clear all and the player's Clear playlist: the playlist empties, and a story played outside it, playing
-- or paused, goes too (the queue shows it on top, UI.RefreshPlaylist). Nothing is left to come back after /reload
-- (UI.SavePlayback), and Play doesn't pick a stopped one up again.
function UI.QueueClearAll()
  UI.PlaylistClear()   -- first: the playlist paused, a story ahead of it can't hand over to it
  UI.PlayerClearStory()
  local t = UI.resumeTarget   -- one the player can't show now (its voice turned off) goes too
  if t and not UI.speaking then UI.progress[t.key], UI.resumeTarget = nil, nil end
  UI.stoppedTarget = nil
  UI.UpdateListen()
end

-- Take item i out. Removing the one that's playing moves on to the next.
function UI.PlaylistRemove(i)
  local pl = UI.pl
  if not pl.items[i] then return end
  local wasPlaying = i == pl.pos and pl.state == "playing"
  if #pl.items == 1 then return UI.PlaylistClear() end
  if i == pl.pos and i == #pl.items then return UI.PlaylistClear() end   -- nothing after it: the playlist is done
  if pl.items[i] == pl.holdAt then pl.holdAt = pl.items[i + 1] end
  table.remove(pl.items, i)
  if i < pl.pos then
    pl.pos = pl.pos - 1
  elseif i == pl.pos then
    goTo(pl.pos, wasPlaying)   -- the next one takes its place, from its start
    if wasPlaying then return playCurrent() end
  end
  UI.UpdateListen()
end

-- The voice changed (Options or /lore voice): drop what the new voice has no recording of, so the playlist never
-- holds something it can't play.
function UI.PlaylistVoiceChanged()
  local pl = UI.pl
  local kept, pos, dropped, curDropped = {}, nil, 0, false
  for i, it in ipairs(pl.items) do
    if playable(it) then
      kept[#kept + 1] = it
      if i >= pl.pos and not pos then pos = #kept end
    else
      dropped = dropped + 1
      curDropped = curDropped or i == pl.pos
    end
  end
  if dropped == 0 then return end
  if curDropped and pl.state == "playing" then UI.StopAll() end
  if #kept == 0 or not pos then
    UI.PlaylistClear()
  else
    pl.items, pl.pos = kept, pos
    if curDropped then goTo(pos) end
  end
  showToast(GREY .. string.format(L["%d left your playlist: this voice has no recording of them."], dropped) .. "|r")
end

-- Move item i up (-1) or down (+1) among the ones still to come.
function UI.PlaylistMove(i, delta)
  local pl = UI.pl
  local j = i + delta
  if i <= pl.pos or j <= pl.pos or not pl.items[i] or not pl.items[j] then return end
  pl.items[i], pl.items[j] = pl.items[j], pl.items[i]
  UI.UpdateListen()
end


UI._note = note
UI._held = held
UI._itemTarget = itemTarget
UI._showToast = showToast
