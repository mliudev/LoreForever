-- Books, letters and plaques (LOR-49, LOR-1542, Spoken International Parity Phase 4):
-- Each recorded page opened or turned to joins the narration queue in visited order (quests -> book pages -> zone
-- lore), never cutting off what plays; closing the book leaves the reading and all queued pages in the player.
-- Like quest dialogue, a page plays once each time the book opens (Voice.PageFresh), one this character has heard
-- doesn't play again by itself while "Skip what you've heard" is on, and nothing cuts off something you started.
-- On English sessions, resolves against ns.DB.clipHash and ns.DB.bookWords as before.
-- On non-English sessions, resolves ONLY against active-locale voice packs' P.bookVoice (+ P.clips, optional
-- P.bookText / P.bookTitle), never falling back to English ns.DB.clipHash / ns.DB.bookWords or other-locale packs.

local _, ns = ...
local Voice = ns.Voice
local L = ns.L
local BV = {}
ns.BookVoice = BV

local BOOK_PREFIX = "booktext:"
local BOOK_MOST_PAGES = 40   -- the longest book recorded has 19
BV.PREFIX = BOOK_PREFIX
BV.MOST_PAGES = BOOK_MOST_PAGES

local function S() return (LoreForeverDB and LoreForeverDB.settings) or {} end

local function isBookText(id)
  return type(id) == "string" and id:sub(1, #BOOK_PREFIX) == BOOK_PREFIX
end
Voice.IsBookText = isBookText

local function isEnglish()
  local loc = Voice.ReadingLocale and Voice.ReadingLocale() or "enUS"
  return (Voice.SameLanguage and Voice.SameLanguage(loc, "enUS")) or loc:sub(1, 2) == "en"
end

local function gameInEnglish()
  if Voice.GameInEnglish then return Voice.GameInEnglish() end
  local ok, loc = false, nil
  if GetLocale then ok, loc = pcall(GetLocale) end
  local gl = ok and loc or "enUS"
  return (Voice.SameLanguage and Voice.SameLanguage(gl, "enUS")) or gl:sub(1, 2) == "en"
end

-- Build the playlist playback target for page index `p` of queued book item `it`.
function Voice.BookTarget(it, clip, p)
  local label = (Voice.bookTitles and Voice.bookTitles[clip]) or it.label
  local text = (Voice.bookWords and Voice.bookWords[clip]) or Voice.BookPageText(it.label, it.pages[p])
  return { id = it.id, key = clip, label = label, text = text }
end

-- A page's words without its markup (some books are HTML).
local function bookWords(text)
  return (text:gsub("<[^>]+>", " "):gsub("&nbsp;", " "):gsub("&amp;", "&"):gsub("%s+", " "):match("^%s*(.-)%s*$"))
end

local function bookFingerprint(text)
  if isEnglish() then
    return Voice.Djb2((text:lower():gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")))
  end
  return Voice.Djb2Utf8(text)
end
BV.Fingerprint = bookFingerprint

local function bookPage()
  local function get(fn)
    local f = _G[fn]
    if not f then return nil end
    local ok, v = pcall(f)
    return ok and v or nil
  end
  local title, text, page = get("ItemTextGetItem"), get("ItemTextGetText"), get("ItemTextGetPage")
  if type(text) ~= "string" then return nil end
  text = bookWords(text)
  if not text:find("%S") then return nil end
  title = type(title) == "string" and title ~= "" and title or L["Book"]
  local pageNum = tonumber(page) or 1
  local titleLower = ns.Engine.lower(title)
  local id = BOOK_PREFIX .. titleLower .. "#" .. tostring(pageNum)
  return id, title, text, titleLower, pageNum
end

local function bookStem(clipId)
  return type(clipId) == "string" and clipId:match("^(booktext:.-)#%d+$") or nil
end

-- Resolve a localized book page `(titleLower, pageNum)` against active-locale packs' `P.bookVoice`.
-- When `expectedFp` is non-nil (open page), the pack entry's fingerprint must match strictly.
-- When `expectedFp` is nil (unread sibling page lookup for OpenBook), only checks that a valid clip exists.
-- Returns `clipId, title, text` (and populates Voice.bookPaths / bookServed / bookWords / bookTitles).
local function resolveLocalizedPage(titleLower, pageNum, expectedFp, matchStem, givers, narrators)
  if not Voice or (ns.lang and ns.lang.edition) or isEnglish() then return nil end
  if Voice.Current and Voice.Current() == "none" then return nil end
  if not Voice.ready and Voice.Refresh then Voice.Refresh() end
  if not (titleLower and pageNum) then return nil end
  local titleKey = titleLower .. "#" .. tostring(pageNum)
  if givers == nil and narrators == nil then
    givers, narrators = Voice.CandidatePacks(S().voiceMatchGender ~= false, true)
  end
  local paths, served, clipId, ownText, ownTitle

  local function considerPack(pack)
    local data = Voice.Ensure and Voice.Ensure(pack)
    if not (data and type(data.bookVoice) == "table" and type(data.clips) == "table") then return end
    local entry = data.bookVoice[titleKey]
    if type(entry) ~= "table" then return end
    local cid, fp = entry[1], entry[2]
    if not (isBookText(cid) and type(fp) == "string" and fp ~= "") then return end
    local h = data.clips[cid]
    if type(h) ~= "string" or h == "" then return end
    if expectedFp ~= nil and fp ~= expectedFp then return end
    if matchStem and bookStem(cid) ~= matchStem then return end
    if not clipId then
      clipId = cid
    elseif clipId ~= cid then
      return
    end
    paths = paths or {}
    paths[#paths + 1] = Voice.ClipPath(pack, cid, data.ext)
    if not served then served = pack end
    if ownText == nil and type(data.bookText) == "table" and type(data.bookText[cid]) == "string"
        and data.bookText[cid] ~= "" then
      ownText = data.bookText[cid]
    end
    local stem = bookStem(cid)
    if ownTitle == nil and stem and type(data.bookTitle) == "table" and type(data.bookTitle[stem]) == "string"
        and data.bookTitle[stem] ~= "" then
      ownTitle = data.bookTitle[stem]
    end
  end

  for _, pack in ipairs(givers or {}) do considerPack(pack) end
  for _, pack in ipairs(narrators or {}) do considerPack(pack) end

  if not (clipId and paths and #paths > 0) then return nil end
  Voice.bookPaths = Voice.bookPaths or {}
  Voice.bookServed = Voice.bookServed or {}
  Voice.bookWords = Voice.bookWords or {}
  Voice.bookTitles = Voice.bookTitles or {}
  Voice.bookPaths[clipId] = paths
  Voice.bookServed[clipId] = served
  Voice.bookWords[clipId] = ownText or nil
  Voice.bookTitles[clipId] = ownTitle or nil
  return clipId, ownTitle, ownText
end

-- Resolve ordered candidate audio paths for a localized `booktext:<id>#<page>` clip across active-locale packs'
-- P.bookVoice + P.clips, repopulating Voice.bookPaths / bookServed / bookWords / bookTitles after Voice.Refresh().
function BV.PathsFor(clipId)
  if not (Voice and isBookText(clipId)) then return nil end
  if (ns.lang and ns.lang.edition) or isEnglish() then return nil end
  if Voice.Current and Voice.Current() == "none" then return nil end
  if not Voice.ready and Voice.Refresh then Voice.Refresh() end
  local givers, narrators = Voice.CandidatePacks(S().voiceMatchGender ~= false, true)
  local paths, served, ownText, ownTitle
  local stem = bookStem(clipId)

  local function considerPack(pack)
    local data = Voice.Ensure and Voice.Ensure(pack)
    if not (data and type(data.bookVoice) == "table" and type(data.clips) == "table") then return end
    local h = data.clips[clipId]
    if type(h) ~= "string" or h == "" then return end
    local declared = false
    for _, entry in pairs(data.bookVoice) do
      if type(entry) == "table" and entry[1] == clipId and type(entry[2]) == "string" and entry[2] ~= "" then
        declared = true
        break
      end
    end
    if not declared then return end
    paths = paths or {}
    paths[#paths + 1] = Voice.ClipPath(pack, clipId, data.ext)
    if not served then served = pack end
    if ownText == nil and type(data.bookText) == "table" and type(data.bookText[clipId]) == "string"
        and data.bookText[clipId] ~= "" then
      ownText = data.bookText[clipId]
    end
    if ownTitle == nil and stem and type(data.bookTitle) == "table" and type(data.bookTitle[stem]) == "string"
        and data.bookTitle[stem] ~= "" then
      ownTitle = data.bookTitle[stem]
    end
  end

  for _, pack in ipairs(givers or {}) do considerPack(pack) end
  for _, pack in ipairs(narrators or {}) do considerPack(pack) end

  if not (paths and #paths > 0) then return nil end
  Voice.bookPaths = Voice.bookPaths or {}
  Voice.bookServed = Voice.bookServed or {}
  Voice.bookWords = Voice.bookWords or {}
  Voice.bookTitles = Voice.bookTitles or {}
  Voice.bookPaths[clipId] = paths
  Voice.bookServed[clipId] = served
  Voice.bookWords[clipId] = ownText or nil
  Voice.bookTitles[clipId] = ownTitle or nil
  return paths, served
end

-- Check whether any active-locale pack declares a fingerprint-matching P.bookVoice entry for the open page.
local function localizedRecorded(titleLower, pageNum, fp)
  if not Voice or (ns.lang and ns.lang.edition) or isEnglish() then return false end
  if not (titleLower and pageNum and fp) then return false end
  local titleKey = titleLower .. "#" .. tostring(pageNum)
  local givers, narrators = Voice.CandidatePacks(true, true)
  local function check(pack)
    local data = Voice.Ensure and Voice.Ensure(pack)
    local entry = data and type(data.bookVoice) == "table" and data.bookVoice[titleKey]
    return type(entry) == "table" and isBookText(entry[1]) and entry[2] == fp
      and type(data.clips) == "table" and type(data.clips[entry[1]]) == "string" and data.clips[entry[1]] ~= ""
  end
  for _, pack in ipairs(givers or {}) do if check(pack) then return true end end
  for _, pack in ipairs(narrators or {}) do if check(pack) then return true end end
  return false
end

-- The recording of the page on screen (its clip id), or nil when no voice recorded it: the book's button shows only
-- for a page that can play.
function Voice.BookPageClip()
  if ns.lang and ns.lang.edition then return nil end
  local id, _, text, titleLower, pageNum = bookPage()
  if not id then return nil end
  if not isEnglish() then
    local cid = resolveLocalizedPage(titleLower, pageNum, bookFingerprint(text))
    return cid
  end
  if not gameInEnglish() then return nil end
  return Voice.HasAudio(id) and id or nil
end

-- Whether a recording of the page on screen reads the words on it (ns.DB.bookWords on EN; active-locale P.bookVoice
-- on non-EN): then the page's Contribute button has nothing to ask for (Capture.BookLine).
function Voice.BookPageRecorded()
  if ns.lang and ns.lang.edition then return false end
  local id, _, text, titleLower, pageNum = bookPage()
  if not id then return false end
  local fp = bookFingerprint(text)
  if not isEnglish() then
    return localizedRecorded(titleLower, pageNum, fp)
  end
  if not gameInEnglish() then return false end
  local words = ns.DB and ns.DB.bookWords and ns.DB.bookWords[id]
  return words ~= nil and fp == words
end

-- The book on screen as the playlist takes it, or nil when no voice recorded any of it: { id, title, page ids' stem,
-- pages = its recorded page numbers, in order }.
function Voice.OpenBook()
  if ns.lang and ns.lang.edition then return nil end
  local id, title, text, titleLower, curPage = bookPage()
  if not id then return nil end
  if not isEnglish() then
    if Voice.Current and Voice.Current() == "none" then return nil end
    if not Voice.ready and Voice.Refresh then Voice.Refresh() end
    local givers, narrators = Voice.CandidatePacks(S().voiceMatchGender ~= false, true)
    local fp = bookFingerprint(text)
    local curCid, curTitle = resolveLocalizedPage(titleLower, curPage, fp, nil, givers, narrators)
    local stem = curCid and bookStem(curCid)
    local prefix = titleLower .. "#"
    local seen = {}
    local function scan(packs)
      for _, pack in ipairs(packs or {}) do
        local data = Voice.Ensure and Voice.Ensure(pack)
        if data and type(data.bookVoice) == "table" and type(data.clips) == "table" then
          for key, entry in pairs(data.bookVoice) do
            if type(key) == "string" and key:sub(1, #prefix) == prefix then
              local n = tonumber((key:sub(#prefix + 1)))
              if n and n >= 1 and n <= BOOK_MOST_PAGES and n == math.floor(n) and not seen[n]
                  and type(entry) == "table" and isBookText(entry[1]) and type(entry[2]) == "string" and entry[2] ~= "" then
                seen[n] = true
              end
            end
          end
        end
      end
    end
    scan(givers)
    scan(narrators)
    if curCid and curPage >= 1 and curPage <= BOOK_MOST_PAGES then seen[curPage] = true end
    local pages = {}
    for n = 1, BOOK_MOST_PAGES do
      if seen[n] then
        local cid, pTitle
        if n == curPage then
          cid, pTitle = curCid, curTitle
        else
          cid, pTitle = resolveLocalizedPage(titleLower, n, nil, stem, givers, narrators)
        end
        if cid then
          if not stem then
            stem = bookStem(cid)
            if pTitle then curTitle = pTitle end
          end
          if stem and cid == stem .. "#" .. tostring(n) then
            pages[#pages + 1] = n
          end
        end
      end
    end
    if not stem or #pages == 0 then return nil end
    return { id = "book:" .. stem:sub(#BOOK_PREFIX + 1), title = curTitle or title, stem = stem, pages = pages }
  end
  if not gameInEnglish() then return nil end
  local stem = id:match("^(.*)#%d+$")
  if not stem then return nil end
  local pages = {}
  for n = 1, BOOK_MOST_PAGES do
    if Voice.HasAudio(stem .. "#" .. n) then pages[#pages + 1] = n end
  end
  if #pages == 0 then return nil end
  return { id = "book:" .. stem:sub(#BOOK_PREFIX + 1), title = title, stem = stem, pages = pages }
end

-- What page `page` of a book says, as far as you've seen it (the game only gives the page on screen): "" before that.
function Voice.BookPageText(title, page)
  local books = LoreForeverDB and LoreForeverDB.texts and LoreForeverDB.texts.books
  local kept = type(books) == "table" and type(books[ns.Log.ScrubName(title)]) == "table"
    and books[ns.Log.ScrubName(title)][page]
  if type(kept) ~= "string" then return "" end
  return bookWords(ns.Capture.Personal(kept))
end

-- A page is showing. byHand: the book's button (plays even if heard, stops it if it's this page).
function Voice.ReadBookPage(byHand)
  local UI = ns.UI
  if not (UI and UI.frame) then return end
  Voice.bookOpen = true
  if Voice.IsMuted() or (not byHand and (S().readBooks == false or Voice.OnDemand())) then return end
  if ns.lang and ns.lang.edition then return end
  local id, title, text, titleLower, pageNum = bookPage()
  if not id then return end
  local label, words = title, text
  if not isEnglish() then
    local cid, ownTitle, ownText = resolveLocalizedPage(titleLower, pageNum, bookFingerprint(text))
    if not cid then return end
    id, label, words = cid, ownTitle or title, ownText or text
  elseif not gameInEnglish() then
    return
  end
  if byHand and UI.speaking and (UI.playingId == id or UI.playingKey == id) then return UI.StopAll(true) end
  local stem = id:match("^booktext:(.-)#%d+$")
  if not byHand and (UI.playingId == id or UI.playingKey == id or UI.QueuedLine(id)
      or (stem and UI.QueuedLine("book:" .. stem))) then
    return
  end
  if not Voice.HasAudio(id) or (not byHand and not Voice.PageFresh(id)) then
    return
  end
  Voice.openPages[id] = true
  local target = { id = id, key = id, label = label, text = words }
  if byHand then
    UI.ListenTo(target)
    if UI.speaking and UI.playingId == id then Voice.MarkHeard(id) end
    return
  end
  -- By itself it joins the queue (LOR-1388, LOR-1542): after quests and earlier book pages, ahead of zone lore; never
  -- cuts off what plays. Revisiting a queued or playing page adds no duplicate.
  local line = { id = id, key = id, label = label, how = "book", target = target }
  if UI.TakePlace(line) then return end   -- (a letter whose item story waits or plays: the reading takes its row)
  if UI.PlaylistIndex(id) then return end
  UI.Admit(line)   -- (over a page you played by hand it waits: a turn never cuts a voice)
end

-- The book closed: keep its current reading and all queued pages in the player, and never restart if stopped.
function Voice.OnBookClosed()
  Voice.bookOpen = nil
  Voice.ClosePages(BOOK_PREFIX)
end
