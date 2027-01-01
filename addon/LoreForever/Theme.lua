-- The panel's look in one place: colours, fonts, borders and the themed button, so every frame (the panel, the
-- player, the queue, Journey, the report dialog) reads as one window. "Gilded Night": the game's gold dialog border on
-- a dark ground, gold headings, dark gold-rimmed buttons. Only the game's own textures and font objects, nothing
-- bundled; font objects (not font files) so other clients' alphabets still render.
--
-- Readability floors (the accessibility pass): secondary text no darker than 0.78 grey on the dark ground, body text
-- at least GameFontHighlight (12px), click targets at least 22px, Morpheus only for headings of 14px and up. Panel
-- size (Options) scales the whole panel; nothing here calls SetScale.

local _, ns = ...
local T = {}
ns.Theme = T

-- Inline colour codes for text.
T.code = {
  gold = "|cffffd100",    -- stories, headings, what's yours
  grey = "|cff9d9d9d",    -- quest text, done, tags (≈ 6:1 on the panel; don't go darker)
  blue = "|cff88ccff",
  link = "|cff88ccff",    -- clickable names in answers (≈ 9:1 on an answer card); its own role so it can be retuned
  white = "|cffffffff",
  green = "|cff7fdf7f",   -- heard or done, only
  zone = "|cffffd100",    -- a zone's name (a chapter in Found)
  heard = "|cffcccccc",   -- a story you've heard
  faint = "|cff9d9d9d",   -- notes after a choice, a choice you can't pick (Options)
  warn = "|cffff7070",    -- why something can't be used
  stale = "|cffff7070",   -- outdated recordings (warn: it can't be used as it is)
}

-- Colours as {r, g, b, a}.
T.color = {
  gold = { 1, 0.82, 0, 1 },
  muted = { 0.8, 0.8, 0.8, 1 },          -- secondary text (notes, hints, empty states)
  faint = { 0.616, 0.616, 0.616, 1 },       -- a setting that can't be used yet (Options: Willo's, without Willo)
  rim = { 0.80, 0.62, 0.20, 0.95 },      -- button and panel rims
  rimHover = { 1, 0.82, 0, 1 },
  rimOff = { 0.616, 0.616, 0.616, 0.6 },    -- a disabled button's rim
  rule = { 1, 0.82, 0, 0.35 },           -- the line under a heading
  divider = { 1, 0.82, 0, 0.25 },        -- between sidebar and conversation
  hover = { 1, 0.82, 0, 0.14 },          -- row highlight
  select = { 1, 0.82, 0, 0.18 },         -- type-ahead selection
  target = { 1, 0.82, 0, 0.10 },         -- your target's row
  flash = { 1, 0.82, 0, 0.35 },          -- something was added
  window = { 0.059, 0.047, 0.035, 1 },     -- the window's ground where the stone texture is missing
  stoneWash = { 0.08, 0.06, 0.03, 0.40 },-- a warm darkening over the stone, so text stays readable on it
  vignette = { 0, 0, 0, 0.50 },          -- the window's edges, fading to nothing 70px in
  glow = { 0.45, 0.34, 0.16, 0.16 },     -- the warm light from the top left
  tabTop = { 1, 0.82, 0, 0.22 },         -- a selected tab's gold, fading down
  tabText = { 0.8, 0.8, 0.8, 1 },        -- an unselected tab's label
  disc = { 0.800, 0.620, 0.200, 1 },  -- the round play buttons: gilt, the one filled control
  discRing = { 0.478, 0.349, 0.071, 1 },
  discGlyph = { 0.071, 0.039, 0.016, 1 }, -- the play/pause/stop sign on them (ink)
  side = { 0, 0, 0, 0.35 },              -- the sidebar column
  bar = { 0, 0, 0, 0.30 },               -- behind the message box
  tab = { 0.200, 0.161, 0.078, 0.35 },
  tabOn = { 0.200, 0.161, 0.078, 0.9 },
  row = { 0.200, 0.161, 0.078, 0.45 },      -- list rows (Journey, history)
  chip = { 0.200, 0.161, 0.078, 0.60 },     -- suggested replies, "N more"
  button = { 0.102, 0.078, 0.051, 0.95 },
  buttonHi = { 0.200, 0.161, 0.078, 0.9 }, -- the primary button (Play)
  now = { 1, 0.82, 0, 0.22 },               -- what's playing, in the queue: gold, as everything live
  sheet = { 0.059, 0.047, 0.035, 1 },       -- the queue over the sidebar: opaque, or the list underneath shows
  overlay = { 0.059, 0.047, 0.035, 1 },    -- History and Journey over the conversation: opaque, or the chat shows through
  dock = { 0.102, 0.078, 0.051, 0.96 },     -- the player
  track = { 0.200, 0.161, 0.078, 1 },       -- the player's progress line, unfilled
  fill = { 1, 0.82, 0, 0.9 },
  toast = { 0.059, 0.047, 0.035, 0.95 },
  popup = { 0.059, 0.047, 0.035, 0.96 },    -- type-ahead, menus
  bubbleUser = { 0.45, 0.31, 0.12, 0.20 },  -- the conversation is on parchment: your question, a tan strip
  bubbleLore = { 0.949, 0.890, 0.749, 0.55 },  -- an answer, a lighter card
  bubbleHero = { 0.800, 0.620, 0.200, 0.28 },  -- the welcome card, gilt-tinted
  bubbleEdge = { 0.631, 0.478, 0.271, 0.90 },  -- an answer's edge
  none = { 0, 0, 0, 0 },
  -- Tooltip lines (on the game's tooltip, not the panel).
  tipText = { 1, 1, 1, 1 },
  tipDim = { 0.616, 0.616, 0.616, 1 },      -- hints: what a click does
  tipGood = { 0.498, 0.875, 0.498, 1 }, -- heard or done, only
  tipLive = { 1, 0.82, 0, 1 },             -- playing now, or new (gold: everything live)
  -- Elsewhere.
  playing = { 1, 0.82, 0, 1 },             -- the minimap ring while something plays
  mapMark = { 1, 0.92, 0.7, 0.9 },       -- marks on the journey map: the road
  mapEdge = { 0, 0, 0, 0.75 },           -- the road's soft dark edge
  mapBead = { 0, 0, 0, 0.65 },           -- the dark ring around a moment's bead
  mapShine = { 1, 1, 1, 0.55 },          -- the light on a bead, and its glow under the mouse
  mapRing = { 1, 1, 1, 0.9 },            -- the ring around the moment the map shows
  mapCount = { 0.08, 0.06, 0.02, 1 },    -- how many moments a bead stands for, on the bead
  mapPinRim = { 1, 0.88, 0.52, 0.95 },   -- warm moonwell rim highlight on hovered/focused pins (LOR-1813)
  willo = { 0.498, 0.878, 0.863, 1 },    -- Willo, on the dark ground
  inkWillo = { 0.114, 0.420, 0.400, 1 }, -- Willo, on parchment
  url = { 1, 1, 1, 1 },                  -- addresses to copy (Options)

  -- Ink on parchment: the book's pages (the "Illuminated Page" look) and what's written on them. Every ink below
  -- holds 4.5:1 or better on the page's darkest corner. What carries meaning (new, heard, sealed, blank) also
  -- differs by shape, never by colour alone.
  -- The paper is aged cream and tan (0.27.x was a brighter yellow, and Mike found it too bright), and the inks sit
  -- darker so each holds the contrast it had on the brighter page.
  parchment = { 0.824, 0.753, 0.616, 1 },   -- the page's ground
  paperTint = { 0.96, 0.91, 0.80, 1 },   -- QuestBG is a saturated orange; this takes it toward a softer parchment
  paperWash = { 0.91, 0.85, 0.72, 0.42 },-- a light veil over the art, so ink stays readable on its darkest parts
  gutter = { 0.27, 0.16, 0.04, 0.40 },   -- the shadow along the spine where two pages meet
  pageEdge = { 0.25, 0.14, 0.05, 0.26 }, -- a page's outer edges darken gently toward the edge (Media/Paper/EdgeX, EdgeY)
  pageGrain = { 0.30, 0.20, 0.10, 0.11 },-- a very light grain and a few fibres (Media/Paper/Grain)
  pageGround = { 0.12, 0.10, 0.07, 1 },  -- the window's ground at a page's rounded corners (Media/Paper/Corners)
  pageFadeTop = { 0.808, 0.714, 0.549, 1 },  -- the page as it looks under the conversation's top edge (its fade)
  pageFadeFoot = { 0.765, 0.671, 0.518, 1 }, -- and above its foot, where the page has darkened a little
  ink = { 0.086, 0.047, 0.020, 1 },     -- body text, names
  inkAccent = { 0.271, 0.067, 0.031, 1 }, -- titles, the row or tab you chose, what's yours (oxblood)
  inkNote = { 0.180, 0.102, 0.035, 1 },  -- sub lines, counts, notes
  inkFaded = { 0.251, 0.161, 0.067, 1 }, -- what isn't there yet (a blank page's kind), a row you can't use
  inkGreen = { 0.037, 0.22, 0.033, 1 },  -- heard or done, only
  inkAmber = { 0.48, 0.27, 0.03, 1 },    -- unheard narration indicator on parchment (>= 4.5:1 contrast)
  cardPlay = { 0.20, 0.14, 0.07, 0.94 }, -- dark espresso/bronze play pill on codex cards
  inkLight = { 1, 0.929, 0.780, 1 },       -- text on an inked fill (a chosen chip, a ribbon)
  inkLink = { 0.071, 0.200, 0.420, 1 },  -- a lore link in an answer, on parchment
  inkHint = { 0.251, 0.161, 0.067, 1 },    -- a box's placeholder on parchment
  inkWarn = { 0.53, 0.14, 0.085, 1 },    -- why something can't be used, in words
  inkRule = { 0.631, 0.478, 0.271, 0.7 },  -- a line on parchment
  inkRim = { 0.631, 0.478, 0.271, 1 },   -- a card's edge on parchment (the Line)
  inkButton = { 0.180, 0.102, 0.035, 0.7 }, -- a paper button's edge: drawn in ink, so it reads as one to press (11/4)
  inkHover = { 0.271, 0.067, 0.031, 0.12 }, -- a row under the mouse, on parchment
  inkSelect = { 0.271, 0.067, 0.031, 0.12 },-- the row you chose
  inkTarget = { 0.271, 0.067, 0.031, 0.10 },-- your target's row
  inkRow = { 0.45, 0.31, 0.12, 0.14 },   -- list rows on parchment
  inkFlash = { 0.271, 0.067, 0.031, 0.25 }, -- something was added
  inkNow = { 0.800, 0.620, 0.200, 0.25 },          -- what's playing, in the queue on parchment: gilt
  cardFill = { 0.933, 0.875, 0.737, 0.90 }, -- a page's card in Found today (until the cards of V2)
  cardBlank = { 0.949, 0.890, 0.749, 0.45 },
  tileFill = { 0.933, 0.875, 0.737, 0.94 }, -- a found page's card
  tileBlank = { 0.35, 0.16, 0.05, 0.10 },-- a page not found yet
  chipFill = { 0.741, 0.639, 0.439, 0.70 }, -- a filter chip on parchment
  chipOn = { 0.271, 0.067, 0.031, 0.9 },   -- the chosen one
  meterTrack = { 0.227, 0.114, 0.039, 0.42 },
  meterTrackClassic = { 0.35, 0.16, 0.05, 0.15 },
  meterTrackDark = { 0.059, 0.047, 0.035, 1 },
  meterRim = { 0.349, 0.196, 0.082, 0.90 },
  meterCatchlight = { 1.0, 0.969, 0.878, 0.55 },
  inkCount = { 0.231, 0.125, 0.055, 1 },
  tileSocketBot = { 0.125, 0.090, 0.059, 1 },
  tileSocketTop = { 0.208, 0.153, 0.102, 1 },
  tileBrass = { 0.541, 0.392, 0.173, 1 },
  goldPlaque = { 1.0, 0.847, 0.400, 1 },
  wax = { 0.620, 0.161, 0.102, 1 },         -- the seal's wax (a sealed passage, every story heard)
  waxHi = { 0.800, 0.302, 0.220, 1 },       -- its highlight
  gilt = { 0.788, 0.604, 0.231, 1 },        -- the gold seal (#C99A3B, every place found)
  giltRim = { 0.431, 0.310, 0.106, 1 },     -- 1px dark-bronze engraved rim (#6E4F1B)
  giltHi = { 0.922, 0.800, 0.439, 1 },
  heardRim = { 0.620, 0.482, 0.204, 1 },    -- 1px antique gold rim (#9E7B34) on Heard Emerald Medallion
  ringSepia = { 0.557, 0.408, 0.169, 1 },   -- hollow antique-sepia ring (#8E682B) for Unheard card status
  ringGreen = { 0.180, 0.478, 0.200, 1 },
  newMark = { 0.800, 0.620, 0.200, 1 },     -- new: a card's ring, the count on a bookmark, the New pages row (gilt)
  newMarkText = { 0.071, 0.039, 0.016, 1 }, -- a count on it
  dotGreen = { 0.180, 0.478, 0.200, 1 },  -- a heard page's dot (with a light tick on it)
  dotTick = { 1, 0.929, 0.780, 1 },      -- the tick on it
  ribbon = { 0.48, 0.12, 0.08, 1 },      -- a bookmark's ribbon: red, and gold while it's the open one
  ribbonLo = { 0.35, 0.08, 0.05, 1 },
  ribbonOn = { 0.800, 0.620, 0.200, 1 },
  ribbonOnLo = { 0.478, 0.349, 0.071, 1 },
  ribbonText = { 1, 0.929, 0.780, 1 },
  meterBrass = { 0.784, 0.569, 0.157, 1 },  -- pages found, on parchment: burnished gold (LOR-1905 2A)
  meterBrassHi = { 0.953, 0.812, 0.463, 1 },
  meterBrassClassic = { 0.651, 0.482, 0.180, 1 },
  meterBrassHiClassic = { 0.851, 0.690, 0.302, 1 },
  meterGreen = { 0.180, 0.478, 0.200, 1 },  -- pages heard
  meterGreenHi = { 0.42, 0.75, 0.35, 1 },
  meterGold = { 0.800, 0.620, 0.200, 1 },   -- on the dark ground
  meterGoldHi = { 1, 0.82, 0, 1 },
}

local function rgba(c) return c[1], c[2], c[3], c[4] or 1 end
T.rgba = rgba

local function classicButtons()
  return ns.Appearance and ns.Appearance.ClassicButtons and ns.Appearance.ClassicButtons() or false
end

local function classicParchment()
  return ns.Appearance and ns.Appearance.ClassicParchment and ns.Appearance.ClassicParchment() or false
end

local function isClassicButtons(b)
  if b and b._forceClassic ~= nil then return b._forceClassic and true or false end
  return classicButtons()
end

local function isClassicParchment(flag)
  if flag ~= nil then return flag and true or false end
  return classicParchment()
end

-- Inline colour codes for the inks, made from the colours above (one place to retune them).
for role, code in pairs({ ink = "ink", inkAccent = "inkAccent", inkNote = "inkNote", inkFaded = "inkFaded",
    inkGreen = "inkGreen", inkLink = "inkLink", inkWarn = "inkWarn", wax = "wax" }) do
  local c = T.color[role]
  T.code[code] = string.format("|cff%02x%02x%02x", math.floor(c[1] * 255 + 0.5), math.floor(c[2] * 255 + 0.5),
    math.floor(c[3] * 255 + 0.5))
end

-- Font objects by role. Headings are Morpheus, the game's quest-title face, made from QuestTitleFontBlackShadow so
-- clients in other alphabets get their own version of it; UI/body roles are private copies of GameFont* / ChatFont* /
-- QuestFont* so language font overrides (SetLanguageFonts) never mutate Blizzard globals.
local fontSpecs = {}
local activeLocale, applyLocaleToFont

local HEADING_ROLES = {
  title = true,
  place = true,
  banner = true,
  heading = true,
  headingChrome = true,
  answerTitle = true,
  initial = true,
}

local function fontFlagsFor(role)
  local vec = ns.Appearance and ns.Appearance.VectorText and ns.Appearance.VectorText() or false
  if role == "title" or role == "primaryButton" then
    return vec and "OUTLINE, SLUG" or "OUTLINE"
  end
  return vec and "SLUG" or ""
end
T.FontFlags = fontFlagsFor

function T.RegisterFontSpec(name, file, size, role, flags, baseName)
  if not (type(name) == "string" and file) then return end
  local bodySpec = role == "subtitle" and T.font and T.font.body and fontSpecs[T.font.body] or nil
  local base = baseName or (bodySpec and bodySpec.base) or (role == "subtitle" and "GameFontHighlight" or nil)
  local nativeFile = (role == "subtitle" and bodySpec and bodySpec.file) or file
  fontSpecs[name] = {
    base = base,
    file = nativeFile,
    size = size or 12,
    flags = flags ~= nil and flags or fontFlagsFor(role),
    role = role,
    kind = HEADING_ROLES[role] and "heading" or "ui",
  }
  if activeLocale then applyLocaleToFont(name) end
end

local CHROME_HEADING_ROLES = { title = true, banner = true, headingChrome = true }

local function stripSlugFlags(flags)
  if type(flags) ~= "string" or flags == "" then return "" end
  local out = {}
  for tok in flags:gmatch("[^,%s]+") do
    if tok ~= "SLUG" then out[#out + 1] = tok end
  end
  return table.concat(out, ", ")
end

local function setFontSafe(f, file, size, flags)
  if not (f and f.SetFont and file and size) then return false, flags or "" end
  local want = flags or ""
  local ok, res = pcall(f.SetFont, f, file, size, want)
  if ok and res ~= false then return true, want end
  local fb = stripSlugFlags(want)
  if fb ~= want then
    local ok2, res2 = pcall(f.SetFont, f, file, size, fb)
    if ok2 and res2 ~= false then return true, fb end
  end
  return false, fb
end
T.SetFontSafe = setFontSafe

local function morpheus(name, size, fallback, role)
  local baseName = (_G.QuestTitleFontBlackShadow and _G.QuestTitleFontBlackShadow.GetFont) and "QuestTitleFontBlackShadow"
    or "QuestTitleFont"
  local base = _G[baseName]
  if not (CreateFont and base and base.GetFont) then return fallback end
  local file = base:GetFont()
  if not file then return fallback end
  local f = _G[name] or CreateFont(name)
  if f.CopyFontObject then f:CopyFontObject(base) elseif f.SetFontObject then f:SetFontObject(base) end
  local targetFlags = fontFlagsFor(role)
  local _, actualFlags = setFontSafe(f, file, size, targetFlags)
  f:SetTextColor(rgba(T.color.gold))
  if CHROME_HEADING_ROLES[role] then
    if f.SetShadowColor then f:SetShadowColor(0, 0, 0, 1) end
    if f.SetShadowOffset then f:SetShadowOffset(1, -1) end
  else
    if f.SetShadowColor then f:SetShadowColor(0, 0, 0, 0) end
    if f.SetShadowOffset then f:SetShadowOffset(0, 0) end
  end
  fontSpecs[name] = { base = baseName, file = file, size = size, flags = actualFlags, role = role, kind = "heading" }
  return name
end

local function cloneFont(name, baseNames, role, sizeOverride)
  local bases = type(baseNames) == "table" and baseNames or { baseNames }
  local fallback = bases[1]
  local base
  for _, bn in ipairs(bases) do
    local candidate = _G[bn]
    if candidate and candidate.GetFont then
      base, fallback = candidate, bn
      break
    end
  end
  if not (CreateFont and base) then
    if not base then
      for _, bn in ipairs(bases) do
        if _G[bn] then fallback = bn break end
      end
    end
    return fallback
  end
  local bFile, bSize, bFlags = base:GetFont()
  if not bFile then return fallback end
  local f = _G[name] or CreateFont(name)
  if f.CopyFontObject then f:CopyFontObject(base) elseif f.SetFontObject then f:SetFontObject(base) end
  local targetSize = sizeOverride or bSize or 12
  local targetFlags = fontFlagsFor(role)
  local actualFlags = bFlags or ""
  if targetSize ~= bSize or targetFlags ~= actualFlags then
    local _, applied = setFontSafe(f, bFile, targetSize, targetFlags)
    actualFlags = applied
  end
  fontSpecs[name] = { base = fallback, file = bFile, size = targetSize, flags = actualFlags, role = role, kind = "ui" }
  return name
end

T.font = {
  title = morpheus("LoreForeverFontTitle", 15, "GameFontNormal", "title"),         -- the window's name in its banner
  place = morpheus("LoreForeverFontPlace", 18, "GameFontNormalLarge", "place"),    -- where you are (parchment)
  banner = morpheus("LoreForeverFontBanner", 18, "GameFontNormalLarge", "banner"), -- where you are (dark stone chrome)
  heading = morpheus("LoreForeverFontHeading", 15, "GameFontNormal", "heading"),     -- section headers on parchment
  headingChrome = morpheus("LoreForeverFontHeadingChrome", 15, "GameFontNormal", "headingChrome"), -- section headers on dark stone chrome
  answerTitle = morpheus("LoreForeverFontAnswer", 15, "GameFontNormal", "answerTitle"),  -- an answer's first line
  initial = morpheus("LoreForeverFontInitial", 34, "GameFontNormalHuge", "initial"),  -- a paragraph's illuminated first letter
  control = cloneFont("LoreForeverFontControl", "GameFontNormal", "control"),        -- gold labels that aren't headings
  body = cloneFont("LoreForeverFontBody", "GameFontHighlight", "body"),
  small = cloneFont("LoreForeverFontSmall", "GameFontHighlightSmall", "small"),
  label = cloneFont("LoreForeverFontLabel", "GameFontNormalSmall", "label"),
  hint = cloneFont("LoreForeverFontHint", "GameFontDisable", "hint"),                -- the message box placeholder only
  hintSmall = cloneFont("LoreForeverFontHintSmall", "GameFontDisableSmall", "hintSmall"),
  large = cloneFont("LoreForeverFontLarge", "GameFontNormalLarge", "large"),
  bodyLarge = cloneFont("LoreForeverFontBodyLarge", "GameFontHighlightLarge", "bodyLarge"),
  chat = cloneFont("LoreForeverFontChat", "ChatFontNormal", "chat"),
  quest = cloneFont("LoreForeverFontQuest", "QuestFont", "quest"),
  questSmall = cloneFont("LoreForeverFontQuestSmall", { "QuestFontNormalSmall", "QuestFont" }, "questSmall"),
  -- The "10" inside the player's 10-second jumps: the game's small face, smaller (it sits inside a 26-unit ring).
  digits = cloneFont("LoreForeverFontDigits", "GameFontNormalSmall", "digits", 8),
}

local ALEGREYA_BOLD = "Interface\\AddOns\\LoreForever\\Fonts\\Alegreya-Bold.ttf"
local ALEGREYA_SANS = "Interface\\AddOns\\LoreForever\\Fonts\\AlegreyaSans-Regular.ttf"
local CYRILLIC_FRIZ = "Fonts\\FRIZQT___CYR.TTF"
local LOCALE_FONT_MODE = {
  ukUA = "cyrillic_all",
  bgBG = "cyrillic_all",
  ruRU = "cyrillic_ui",
  plPL = "latin_ext",
  huHU = "latin_ext",
  trTR = "latin_ext",
}
-- Alegreya Sans has a smaller x-height (458/1000 vs Friz/DejaVu) and cap-height (641/1000); +1 pt on small/body/UI
-- roles preserves readability while keeping digits (8pt inside 26px ring), subtitles, headings, and large roles untouched.
local BUMP_ROLES = {
  small = true, label = true, hintSmall = true, body = true, control = true, hint = true, chat = true,
  quest = true, questSmall = true, paperButton = true, primaryButton = true,
}

local function captureFontStyle(f)
  if not f then return nil end
  local style = {}
  if f.GetTextColor then
    local r, g, b, a = f:GetTextColor()
    if r ~= nil then style.color = { r, g, b, a } end
  end
  if f.GetShadowColor then
    local sr, sg, sb, sa = f:GetShadowColor()
    local sx, sy = 0, 0
    if f.GetShadowOffset then sx, sy = f:GetShadowOffset() end
    if (sa or 0) == 0 and (sx or 0) == 0 and (sy or 0) == 0 then
      style.shadow = { 0, 0, 0, 0, 0, 0 }
    else
      style.shadow = { sr or 0, sg or 0, sb or 0, sa or 0, sx or 0, sy or 0 }
    end
  end
  if f.GetSpacing then style.spacing = f:GetSpacing() end
  if f.GetJustifyH then style.justifyH = f:GetJustifyH() end
  if f.GetJustifyV then style.justifyV = f:GetJustifyV() end
  return style
end

local function applyFontStyle(target, style)
  if not (target and style) then return end
  if style.color and target.SetTextColor then
    target:SetTextColor(style.color[1], style.color[2], style.color[3], style.color[4])
  end
  if style.shadow then
    if target.SetShadowColor then
      target:SetShadowColor(style.shadow[1], style.shadow[2], style.shadow[3], style.shadow[4])
    end
    if target.SetShadowOffset then
      target:SetShadowOffset(style.shadow[5], style.shadow[6])
    end
  end
  if style.spacing ~= nil and target.SetSpacing then target:SetSpacing(style.spacing) end
  if style.justifyH and target.SetJustifyH then target:SetJustifyH(style.justifyH) end
  if style.justifyV and target.SetJustifyV then target:SetJustifyV(style.justifyV) end
end

local function applyPlainFont(f, scratchName, file, size, flags)
  if not (f and f.GetFont) then return false end
  local _, curSize, curFlags = f:GetFont()
  local targetSize = size or curSize or 12
  local targetFlags = flags ~= nil and flags or (curFlags or "")
  local plain = _G[scratchName] or CreateFont(scratchName)
  local ok, actualFlags = setFontSafe(plain, file, targetSize, targetFlags)
  if not ok then return false end
  applyFontStyle(plain, captureFontStyle(f))
  -- A plain font object replaces any FontFamily variants inherited from Blizzard globals before SetFont locks the file.
  if f.CopyFontObject then f:CopyFontObject(plain) end
  local ok2 = setFontSafe(f, file, targetSize, actualFlags)
  return ok2 and true or false
end

local function restoreFont(f, spec)
  if not (f and spec) then return end
  local style = captureFontStyle(f)
  local base = spec.base and _G[spec.base]
  local bFile, bSize, bFlags
  if base and base.GetFont then
    bFile, bSize, bFlags = base:GetFont()
    if f.CopyFontObject then f:CopyFontObject(base) elseif f.SetFontObject then f:SetFontObject(base) end
    applyFontStyle(f, style)
  end
  if not base or not bFile or bFile ~= spec.file or bSize ~= spec.size or (bFlags or "") ~= (spec.flags or "") then
    if spec.file then setFontSafe(f, spec.file, spec.size, spec.flags) end
  end
end

function applyLocaleToFont(name)
  if type(name) ~= "string" or not name:find("^LoreForever") then return end
  local spec = fontSpecs[name]
  local f = _G[name]
  if not (spec and f) then return end

  local mode = activeLocale and LOCALE_FONT_MODE[activeLocale]
  if not mode then
    restoreFont(f, spec)
    return
  end

  if mode == "latin_ext" then
    local file = spec.kind == "heading" and ALEGREYA_BOLD or ALEGREYA_SANS
    local size = spec.kind == "heading" and spec.size or (spec.size + (BUMP_ROLES[spec.role] and 1 or 0))
    if not applyPlainFont(f, name .. "LatinExt", file, size, spec.flags) then
      restoreFont(f, spec)
    end
    return
  end

  if mode == "cyrillic_all" or (mode == "cyrillic_ui" and spec.kind ~= "heading") then
    local tag = mode == "cyrillic_all" and "Ukrainian" or "Cyrillic"
    if not applyPlainFont(f, name .. tag, CYRILLIC_FRIZ, spec.size, spec.flags) then
      restoreFont(f, spec)
    end
    return
  end

  restoreFont(f, spec)
end

-- Choose language-appropriate fonts on our private LoreForeverFont* objects only (never mutate Blizzard globals).
-- ukUA / bgBG: swap headings and UI/body/subtitles/buttons to Cyrillic Friz (MORPHEUS_CYR lacks і ї є ґ / ѝ, and
-- copying a plain font strips Blizzard's FontFamily on enUS/multi-alphabet clients).
-- ruRU: preserve Blizzard QuestTitleFontBlackShadow FontFamily on headings and swap UI roles to Cyrillic Friz.
-- plPL / huHU / trTR: swap headings to Alegreya-Bold and UI/body/subtitles/paper buttons to AlegreyaSans-Regular.
-- All other locales (enUS, koKR, zhCN, zhTW, etc.): restore Blizzard's multi-alphabet FontFamily via CopyFontObject.
function T.SetLanguageFonts(locale)
  if not CreateFont then return end
  local nextLocale = LOCALE_FONT_MODE[locale] and locale or nil
  if not activeLocale and not nextLocale then return end
  activeLocale = nextLocale
  for name in pairs(fontSpecs) do
    applyLocaleToFont(name)
  end
end

function T.ApplyFontFlags()
  for _, spec in pairs(fontSpecs) do
    spec.flags = fontFlagsFor(spec.role)
  end
  for name in pairs(fontSpecs) do
    applyLocaleToFont(name)
  end
end

local ADDON_TEX_PREFIX = "Interface\\AddOns\\LoreForever\\"

-- Whether the client has a texture (GetFileIDFromPath where it exists; bundled add-on paths bypass CASC index).
function T.HasTexture(path)
  if type(path) == "string" and path:sub(1, #ADDON_TEX_PREFIX) == ADDON_TEX_PREFIX then return true end
  if not GetFileIDFromPath then return true end
  local ok, id = pcall(GetFileIDFromPath, path)
  return ok and id ~= nil and id ~= 0
end

-- A vertical or horizontal gradient from c1 (bottom/left) to c2 (top/right); a flat average where the client can't.
function T.Gradient(tex, orient, c1, c2)
  c1, c2 = T.color[c1] or c1, T.color[c2] or c2
  tex:SetColorTexture(1, 1, 1, 1)
  if CreateColor and tex.SetGradient
      and pcall(tex.SetGradient, tex, orient, CreateColor(rgba(c1)), CreateColor(rgba(c2))) then
    return tex
  end
  if tex.SetGradientAlpha and pcall(tex.SetGradientAlpha, tex, orient, c1[1], c1[2], c1[3], c1[4] or 1,
      c2[1], c2[2], c2[3], c2[4] or 1) then
    return tex
  end
  tex:SetColorTexture((c1[1] + c2[1]) / 2, (c1[2] + c2[2]) / 2, (c1[3] + c2[3]) / 2, ((c1[4] or 1) + (c2[4] or 1)) / 2)
  return tex
end

local function resolveColor(caller, role)
  local c = T.color[role]
  if c then return c end
  if type(role) ~= "table" then
    error(caller .. ": unknown color role " .. tostring(role), 3)
  end
  return role
end

-- A flat colour texture in a role.
function T.Fill(tex, role)
  tex:SetColorTexture(rgba(resolveColor("Theme.Fill", role)))
  return tex
end

function T.Area(parent, role, layer)
  return T.Fill(parent:CreateTexture(nil, layer or "BACKGROUND"), role)
end

-- A line on the game tooltip in a role (tipText, tipDim, tipGood, gold).
function T.Tip(text, role, wrap)
  local r, g, b = rgba(T.color[role] or T.color.tipText)
  GameTooltip:AddLine(text, r, g, b, wrap)
end

-- The chat prefix every Lore Forever message starts with.
T.CHAT_PREFIX = T.code.gold .. "Lore Forever:|r "

function T.Muted(fs)
  fs:SetTextColor(rgba(T.color.muted))
  return fs
end

-- How wide a font string's text is on one line, whatever its box: GetStringWidth can report only what fits in the
-- string's own width (a label measured in a narrow tab comes back cut, so the tab stays too narrow for it).
function T.TextWidth(fs)
  if not fs then return nil end
  if fs.GetUnboundedStringWidth then return tonumber((fs:GetUnboundedStringWidth())) end
  return fs.GetStringWidth and tonumber((fs:GetStringWidth())) or nil
end

-- Borders. window: the game's gold dialog frame; popup: a slim gold-edged box (type-ahead, menus, the floating
-- player); dock: just a gold rim.
local BACKDROPS = {
  -- Just the border: the ground under it is T.Ground (stone).
  window = { edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Gold-Border", edgeSize = 24,
    insets = { left = 7, right = 7, top = 7, bottom = 7 } },
  popup = { bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 12,
    insets = { left = 3, right = 3, top = 3, bottom = 3 } },
  dock = { edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 12,
    insets = { left = 3, right = 3, top = 3, bottom = 3 } },
  -- A field on parchment (the sidebar's search box): just the edge, in ink; fill it with a paper colour.
  paper = { edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 12,
    insets = { left = 3, right = 3, top = 3, bottom = 3 } },
}
T.BACKDROPS = BACKDROPS
T.BACKDROP_TEMPLATE = BackdropTemplateMixin and "BackdropTemplate" or nil

function T.Backdrop(frame, kind)
  if not frame.SetBackdrop then return frame end
  frame:SetBackdrop(BACKDROPS[kind] or BACKDROPS.popup)
  if kind == "popup" and frame.SetBackdropColor then frame:SetBackdropColor(rgba(T.color.popup)) end
  if kind ~= "window" and frame.SetBackdropBorderColor then
    frame:SetBackdropBorderColor(rgba(T.color[kind == "paper" and "inkRim" or "rim"]))
  end
  return frame
end

-- The window's ground, inside its border: dark stone (the game's rock tile, repeated rather than stretched so it holds
-- at any size), a warm wash over it so text stays readable, the edges darkening and a warm light from the top left.
-- Solid all the way through, so nothing behind the window shows. Without the stone texture: a flat dark colour.
T.STONE = "Interface\\FrameGeneral\\UI-Background-Rock"

function T.Ground(f, inset)
  inset = inset or 6
  local function layer(sub)
    local t = f:CreateTexture(nil, "BACKGROUND", nil, sub)
    t:SetPoint("TOPLEFT", inset, -inset)
    t:SetPoint("BOTTOMRIGHT", -inset, inset)
    return t
  end
  local ground = layer(-8)
  local stone = T.HasTexture(T.STONE)
  if stone then
    ground:SetTexture(T.STONE, "REPEAT", "REPEAT")
    if ground.SetHorizTile then ground:SetHorizTile(true) end
    if ground.SetVertTile then ground:SetVertTile(true) end
  else
    T.Fill(ground, "window")
  end
  f.ground, f.stone = ground, stone
  if stone then f.wash = T.Fill(layer(-7), "stoneWash") end
  -- Edges: each side fades from the vignette colour to nothing.
  local clear = { 0, 0, 0, 0 }
  local edges = {}
  local function edge(side, a1, x1, y1, a2, x2, y2, orient, from, to)
    local t = f:CreateTexture(nil, "BACKGROUND", nil, -6)
    t:SetPoint(a1, x1, y1)
    t:SetPoint(a2, x2, y2)
    if orient == "VERTICAL" then t:SetHeight(70) else t:SetWidth(70) end
    T.Gradient(t, orient, from, to)
    edges[side] = t
  end
  edge("top", "TOPLEFT", inset, -inset, "TOPRIGHT", -inset, -inset, "VERTICAL", clear, "vignette")
  edge("bottom", "BOTTOMLEFT", inset, inset, "BOTTOMRIGHT", -inset, inset, "VERTICAL", "vignette", clear)
  edge("left", "TOPLEFT", inset, -inset, "BOTTOMLEFT", inset, inset, "HORIZONTAL", "vignette", clear)
  edge("right", "TOPRIGHT", -inset, -inset, "BOTTOMRIGHT", -inset, inset, "HORIZONTAL", clear, "vignette")
  f.vignette = edges
  local glow = f:CreateTexture(nil, "BACKGROUND", nil, -5)
  glow:SetPoint("TOPLEFT", inset, -inset)
  glow:SetPoint("TOPRIGHT", f, "TOP", 80, -inset)
  glow:SetHeight(160)
  T.Gradient(glow, "VERTICAL", clear, "glow")
  f.glow = glow
  return ground
end

-- A window: the gold dialog frame on stone, a title banner across the top edge (the Game Menu's), and a close button.
-- Returns the frame; frame.titleText is the banner's text.
function T.Window(name, parent, title)
  local f = CreateFrame("Frame", name, parent or UIParent, T.BACKDROP_TEMPLATE)
  T.Backdrop(f, "window")
  T.Ground(f)
  local banner = f:CreateTexture(nil, "ARTWORK")
  banner:SetTexture("Interface\\DialogFrame\\UI-DialogBox-Header")
  banner:SetSize(220, 50)
  banner:SetPoint("TOP", 0, 11)
  local text = f:CreateFontString(nil, "OVERLAY", T.font.title)
  text:SetPoint("TOP", banner, "TOP", 0, -11)
  text:SetText(title or "")
  f.banner, f.titleText = banner, text
  f.TitleText = text   -- the name Blizzard's frame templates use, so callers can set it either way
  -- Small enough to sit in the corner above a header row that starts 30px down.
  local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
  close:SetSize(24, 24)
  close:SetPoint("TOPRIGHT", -4, -4)
  f.closeButton = close
  return f
end

-- Pop-ups the player can drag (LOR-1367): a left-drag on any empty part moves one, and it opens there from then on, on
-- every character of the account. Its place is settings.popupPlaces[key], its top middle as a share of the screen (x
-- across, y up), so it stays on the same side of a smaller screen. It can't leave the screen; one that wouldn't fit is
-- held on it by the game, and the saved place stays until the player drags it again. home is where it starts:
-- { point, x, y } on the screen, CENTER when left out. Call this after the frame's own OnShow and OnHide are set: SetScript
-- drops hooks. f.onDropped, if set, runs after a drop. Options' Reset windows and /lore reset forget them all
-- (T.ResetMovable).
local movable = {}

local function popupPlaces(make)
  local s = LoreForeverDB and LoreForeverDB.settings
  if not s then return nil end
  if make and type(s.popupPlaces) ~= "table" then s.popupPlaces = {} end
  return s.popupPlaces
end

local function screenSize()
  local w, h = tonumber((UIParent:GetWidth())), tonumber((UIParent:GetHeight()))
  if w and h and w > 0 and h > 0 then return w, h end
end

function T.PlaceMovable(f)
  if f.held then return end   -- (in the player's hand: the drop places it)
  local saved = (popupPlaces() or {})[f.placeKey]
  local sw, sh = screenSize()
  f:ClearAllPoints()
  if type(saved) == "table" and tonumber(saved.x) and tonumber(saved.y) and sw then
    f:SetPoint("TOP", UIParent, "BOTTOMLEFT", tonumber(saved.x) * sw, tonumber(saved.y) * sh)
  else
    local home = f.placeHome
    f:SetPoint(home[1], UIParent, home[1], home[2] or 0, home[3] or 0)
  end
end

local function letGo(f)
  f:StopMovingOrSizing()
  f.held = nil
  if f.SetUserPlaced then f:SetUserPlaced(false) end   -- ours alone: the game's layout cache mustn't put it elsewhere
end

local function dropped(f)
  letGo(f)
  local l, r, t = f:GetLeft(), f:GetRight(), f:GetTop()
  local sw, sh = screenSize()
  local places = popupPlaces(true)
  if l and r and t and sw and places then
    places[f.placeKey] = { x = math.floor((l + r) / 2 / sw * 10000 + 0.5) / 10000,
                           y = math.floor(t / sh * 10000 + 0.5) / 10000 }
  end
  T.PlaceMovable(f)
  if f.onDropped then f.onDropped(f) end
end

-- The move cursor while the mouse is on a part that drags, where the client has one (the game says nothing if not).
local function moveCursor() if SetCursor then pcall(SetCursor, "UI_MOVE_CURSOR") end end
local function plainCursor() if ResetCursor then pcall(ResetCursor) end end

function T.Movable(f, key, home)
  f.placeKey, f.placeHome = key, home or { "CENTER" }
  movable[#movable + 1] = f
  f:SetMovable(true)
  if f.SetUserPlaced then f:SetUserPlaced(false) end   -- (a place the game saved before this was ours)
  f:EnableMouse(true)
  f:SetClampedToScreen(true)
  if f.banner and f.SetClampRectInsets then f:SetClampRectInsets(0, 0, 14, 0) end   -- the title banner stays on screen too
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", function(self) self.held = true; self:StartMoving() end)
  f:SetScript("OnDragStop", dropped)
  f:HookScript("OnShow", T.PlaceMovable)
  f:HookScript("OnHide", function(self) if self.held then letGo(self) end end)   -- closed while held (Escape, a timer)
  f:HookScript("OnEnter", moveCursor)
  f:HookScript("OnLeave", plainCursor)
  T.PlaceMovable(f)
end

-- Options' Reset windows and /lore reset: every pop-up back to its own start.
-- keys: only these (Move's Put them back); every one when left out.
function T.ResetMovable(keys)
  local s = LoreForeverDB and LoreForeverDB.settings
  local only = {}
  for _, k in ipairs(keys or {}) do only[k] = true end
  if s and keys then
    if type(s.popupPlaces) == "table" then for k in pairs(only) do s.popupPlaces[k] = nil end end
  elseif s then
    s.popupPlaces = nil
  end
  for _, f in ipairs(movable) do if not keys or only[f.placeKey] then T.PlaceMovable(f) end end
end

-- A resized window or a new UI scale: what's up goes to its place on the new screen, a tick later, once UIParent has its
-- new size. (What's hidden goes there when it next shows.)
do
  local watcher = CreateFrame("Frame")
  watcher:SetScript("OnEvent", function()
    local function again()
      for _, f in ipairs(movable) do if f:IsShown() then T.PlaceMovable(f) end end
    end
    if C_Timer and C_Timer.After then C_Timer.After(0, again) else again() end
  end)
  for _, e in ipairs({ "DISPLAY_SIZE_CHANGED", "UI_SCALE_CHANGED" }) do pcall(watcher.RegisterEvent, watcher, e) end
end

-- The themed button: a UIPanelButtonTemplate (same text, fonts, sounds, enable/disable and fit-to-text widths) with
-- the red art swapped for a dark fill and a gold rim. kind "primary" is a brighter fill (the player's Play).
local function rimTex(b, layer)
  local t = b:CreateTexture(nil, layer or "BORDER")
  return t
end

local function setRim(b, c)
  for _, t in ipairs(b.rim or {}) do t:SetColorTexture(rgba(c)) end
end

local function createButtonFont(name, role, color, shadowColor, shadowOffset)
  local ctrlSpec = fontSpecs[T.font.control]
  local baseName = (ctrlSpec and ctrlSpec.base) or "GameFontNormal"
  local base = _G[baseName] or _G[T.font.control] or _G.GameFontNormal
  if not (CreateFont and base) then return nil end
  local f = _G[name] or CreateFont(name)
  if f.CopyFontObject then f:CopyFontObject(base) elseif f.SetFontObject then f:SetFontObject(base) end
  local pfile, psize, pflags
  if f.GetFont then pfile, psize, pflags = f:GetFont() end
  local targetSize = (ctrlSpec and ctrlSpec.size) or psize or 12
  local targetFlags = fontFlagsFor(role)
  local actualFlags = pflags or ""
  if pfile and (targetSize ~= psize or targetFlags ~= actualFlags) then
    local _, applied = setFontSafe(f, pfile, targetSize, targetFlags)
    actualFlags = applied
  end
  f:SetTextColor(rgba(color))
  if f.SetShadowColor then f:SetShadowColor(shadowColor[1], shadowColor[2], shadowColor[3], shadowColor[4]) end
  if f.SetShadowOffset then f:SetShadowOffset(shadowOffset[1], shadowOffset[2]) end
  fontSpecs[name] = {
    base = baseName,
    file = (ctrlSpec and ctrlSpec.file) or pfile,
    size = targetSize,
    flags = actualFlags,
    role = role,
    kind = "ui",
  }
  if activeLocale then applyLocaleToFont(name) end
  return f
end

-- A paper button's label: our private control font in oxblood, no shadow; faded when it can't be pressed.
function T.PaperButtonFont()
  if T.paperFont then return T.paperFont end
  local fOn = createButtonFont("LoreForeverPaperButton", "paperButton", T.color.inkAccent, { 0, 0, 0, 0 }, { 0, 0 })
  if not fOn then return nil end
  T.paperFont = fOn
  T.paperFontOff = createButtonFont("LoreForeverPaperButtonOff", "paperButton", T.color.inkHint, { 0, 0, 0, 0 }, { 0, 0 })
  return T.paperFont
end

function T.SetChatFont(eb)
  if not (eb and eb.SetFontObject) then return eb end
  local f = _G[T.font.chat] or _G.ChatFontNormal
  if f then eb:SetFontObject(f) end
  return eb
end

-- Burnished Crimson CTA label: warm gold ink with subtle dark shadow for high contrast on crimson wood.
function T.PrimaryButtonFont()
  if T.primaryFont then return T.primaryFont end
  T.primaryFont = createButtonFont("LoreForeverPrimaryButton", "primaryButton",
    { 1.0, 0.847, 0.400, 1 }, { 0.08, 0.02, 0.01, 0.80 }, { 1, -1 })
  return T.primaryFont
end

function T.ApplyButtonFonts(b)
  if not (b and b.SetNormalFontObject) then return b end
  local normal = _G[T.font.control] or GameFontNormal
  local highlight = _G[T.font.body] or GameFontHighlight
  local disabled = _G[T.font.hint] or GameFontDisable
  if normal then b:SetNormalFontObject(normal) end
  if highlight and b.SetHighlightFontObject then b:SetHighlightFontObject(highlight) end
  if disabled and b.SetDisabledFontObject then b:SetDisabledFontObject(disabled) end
  return b
end

local function applyPaperButtonFonts(b)
  if b and b.SetNormalFontObject and T.PaperButtonFont() then
    b:SetNormalFontObject(T.paperFont)
    if b.SetHighlightFontObject then b:SetHighlightFontObject(T.paperFont) end
    if b.SetDisabledFontObject then b:SetDisabledFontObject(T.paperFontOff) end
  end
end

local function applyPrimaryButtonFonts(b)
  if b and b.SetNormalFontObject and T.PrimaryButtonFont() then
    b:SetNormalFontObject(T.primaryFont)
    if b.SetHighlightFontObject then b:SetHighlightFontObject(T.primaryFont) end
  end
end

local PLAQUE_PALETTES = {
  vellum = {
    bot = { 0.804, 0.643, 0.361, 1 }, top = { 0.969, 0.914, 0.784, 1 },
    botOff = { 0.72, 0.63, 0.46, 0.65 }, topOff = { 0.82, 0.75, 0.60, 0.65 },
    rim = { 0.298, 0.137, 0.055, 1 }, rimOff = { 0.43, 0.28, 0.15, 0.55 },
    hi = { 1.0, 0.988, 0.933, 0.90 }, lo = { 0.376, 0.165, 0.047, 0.48 },
  },
  primary = {
    bot = { 0.275, 0.039, 0.024, 1 }, top = { 0.545, 0.118, 0.086, 1 },
    botOff = { 0.16, 0.08, 0.07, 0.85 }, topOff = { 0.24, 0.12, 0.10, 0.85 },
    rim = { 0.788, 0.616, 0.231, 1 }, rimOff = { 0.55, 0.47, 0.35, 0.45 },
    hi = { 1.0, 0.863, 0.569, 0.48 }, lo = { 0.137, 0.020, 0.008, 0.72 },
  },
  wax = {
    bot = { 0.267, 0.063, 0.031, 1 }, top = { 0.420, 0.114, 0.067, 1 },
    botOff = { 0.18, 0.10, 0.08, 0.75 }, topOff = { 0.25, 0.14, 0.11, 0.75 },
    rim = { 0.788, 0.616, 0.231, 1 }, rimOff = { 0.55, 0.47, 0.35, 0.45 },
    hi = { 1.0, 0.863, 0.569, 0.38 }, lo = { 0.10, 0.02, 0.01, 0.68 },
  },
  dark = {
    bot = { 0.110, 0.078, 0.043, 1 }, top = { 0.208, 0.153, 0.086, 1 },
    botOff = { 0.10, 0.08, 0.06, 0.65 }, topOff = { 0.16, 0.13, 0.10, 0.65 },
    rim = { 0.788, 0.616, 0.231, 1 }, rimOff = { 0.45, 0.36, 0.18, 0.45 },
    hi = { 1.0, 0.839, 0.471, 0.30 }, lo = { 0.0, 0.0, 0.0, 0.72 },
  },
}

local function makeEdge(f, layer, sub)
  local t = f:CreateTexture(nil, layer or "BORDER", nil, sub or 0)
  t:SetColorTexture(1, 1, 1, 1)
  return t
end

local function dimColor(c, factor)
  return { c[1] * factor, c[2] * factor, c[3] * factor, c[4] or 1 }
end

local CLASSIC_PLAQUES = {
  vellum = { bg = "chipFill", rim = "inkRim", rimOff = "inkRule" },
  wax = { bg = "chipOn", rim = "inkAccent", rimOff = "inkRule" },
  primary = { bg = "buttonHi", bgOff = "button", rim = "rimHover", rimOff = "rimOff" },
  dark = { bg = "button", bgOff = "button", rim = "rim", rimOff = "rimOff" },
}

local function renderPlaque(b)
  local pal = PLAQUE_PALETTES[b._plaqueStyle] or PLAQUE_PALETTES.dark
  local enabled = not (b.IsEnabled and not b:IsEnabled())
  local pressed = enabled and b._pressed and true or false
  if not enabled then b._pressed = false end
  local isClassic = isClassicButtons(b)
  if isClassic then
    local spec = CLASSIC_PLAQUES[b._plaqueStyle] or CLASSIC_PLAQUES.dark
    if b.bevel then
      for _, t in pairs(b.bevel) do t:SetShown(false) end
    end
    if b.skinBg then
      local c = T.color[enabled and spec.bg or (spec.bgOff or spec.bg)]
      if not enabled then
        c = { c[1] * 0.72, c[2] * 0.72, c[3] * 0.72, (c[4] or 1) * 0.75 }
      elseif pressed then
        c = dimColor(c, 0.84)
      end
      b.skinBg:SetColorTexture(rgba(c))
      b.skinBg:SetShown(true)
    end
    if b.rim then setRim(b, T.color[enabled and spec.rim or spec.rimOff]) end
    return pal
  end
  if b.skinBg then
    local bot = enabled and (pressed and dimColor(pal.bot, 0.82) or pal.bot) or pal.botOff
    local top = enabled and (pressed and dimColor(pal.top, 0.82) or pal.top) or pal.topOff
    T.Gradient(b.skinBg, "VERTICAL", bot, top)
    b.skinBg:SetShown(true)
  end
  if b.rim then setRim(b, enabled and pal.rim or pal.rimOff) end
  if b.bevel then
    local hi, lo
    if not enabled then
      hi = { pal.hi[1], pal.hi[2], pal.hi[3], (pal.hi[4] or 1) * 0.35 }
      lo = { pal.lo[1], pal.lo[2], pal.lo[3], (pal.lo[4] or 1) * 0.35 }
    elseif pressed then
      hi = pal.lo
      lo = { pal.hi[1], pal.hi[2], pal.hi[3], (pal.hi[4] or 1) * 0.55 }
    else
      hi = pal.hi
      lo = pal.lo
    end
    b.bevel.top:SetColorTexture(hi[1], hi[2], hi[3], hi[4])
    b.bevel.left:SetColorTexture(hi[1], hi[2], hi[3], hi[4] * 0.85)
    b.bevel.bottom:SetColorTexture(lo[1], lo[2], lo[3], lo[4])
    b.bevel.right:SetColorTexture(lo[1], lo[2], lo[3], lo[4] * 0.85)
    for _, t in pairs(b.bevel) do t:SetShown(true) end
  end
  return pal
end

function T.StylePlaque(b, style)
  b._plaqueStyle = style
  return renderPlaque(b)
end

function T.AttachPlaque(b, style, opts)
  opts = opts or {}
  if opts.forceClassic ~= nil then b._forceClassic = opts.forceClassic end
  local bg = opts.bg or b:CreateTexture(nil, "BACKGROUND")
  bg:SetPoint("TOPLEFT", 1, -1)
  bg:SetPoint("BOTTOMRIGHT", -1, 1)
  b.skinBg = bg
  if not b.rim then
    local top, bottom, left, right = rimTex(b), rimTex(b), rimTex(b), rimTex(b)
    top:SetPoint("TOPLEFT"); top:SetPoint("TOPRIGHT"); top:SetHeight(1)
    bottom:SetPoint("BOTTOMLEFT"); bottom:SetPoint("BOTTOMRIGHT"); bottom:SetHeight(1)
    left:SetPoint("TOPLEFT"); left:SetPoint("BOTTOMLEFT"); left:SetWidth(1)
    right:SetPoint("TOPRIGHT"); right:SetPoint("BOTTOMRIGHT"); right:SetWidth(1)
    b.rim = { top, bottom, left, right }
  end
  if not b.bevel then
    local bt, bl, bb, br = makeEdge(b, "BORDER", 2), makeEdge(b, "BORDER", 2), makeEdge(b, "BORDER", 2), makeEdge(b, "BORDER", 2)
    bt:SetPoint("TOPLEFT", 1, -1); bt:SetPoint("TOPRIGHT", -1, -1); bt:SetHeight(1)
    bl:SetPoint("TOPLEFT", 1, -1); bl:SetPoint("BOTTOMLEFT", 1, 1); bl:SetWidth(1)
    bb:SetPoint("BOTTOMLEFT", 1, 1); bb:SetPoint("BOTTOMRIGHT", -1, 1); bb:SetHeight(1)
    br:SetPoint("TOPRIGHT", -1, -1); br:SetPoint("BOTTOMRIGHT", -1, 1); br:SetWidth(1)
    b.bevel = { top = bt, left = bl, bottom = bb, right = br }
  end
  if not opts.static and not b._plaqueHooked and b.HookScript then
    b._plaqueHooked = true
    b:HookScript("OnMouseDown", function(self)
      if self.IsEnabled and not self:IsEnabled() then return end
      self._pressed = true
      renderPlaque(self)
    end)
    b:HookScript("OnMouseUp", function(self)
      if not self._pressed then return end
      self._pressed = false
      renderPlaque(self)
    end)
    b:HookScript("OnHide", function(self)
      if not self._pressed then return end
      self._pressed = false
      renderPlaque(self)
    end)
    b:HookScript("OnEnable", function(self) renderPlaque(self) end)
    b:HookScript("OnDisable", function(self)
      self._pressed = false
      renderPlaque(self)
    end)
  end
  return T.StylePlaque(b, style)
end

-- Option 1A Tome Hybrid:
--   kind == "paper"   -> Tier 2 Engraved Antique Vellum bevel + gilt rim + #4b150b ink
--   kind == "primary" -> Tier 1 Burnished Crimson gradient + gilt rim + warm gold label
--   kind == nil       -> Tier 4 Tarnished Brass bevel on dark stone chrome
function T.SkinButton(b, kind)
  if not b or b.themed then return b end
  b.themed = true
  local paper = kind == "paper"
  b.paper = paper
  for _, k in ipairs({ "Left", "Middle", "Right" }) do
    local t = rawget(b, k)
    if type(t) == "table" and t.SetAlpha then t:SetAlpha(0) end
  end
  for _, get in ipairs({ "GetNormalTexture", "GetPushedTexture", "GetDisabledTexture" }) do
    local t = b[get] and b[get](b)
    if type(t) == "table" and t.SetAlpha then t:SetAlpha(0) end
  end
  local isClassic = isClassicButtons(b)
  if isClassic then
    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetPoint("TOPLEFT", 1, -1)
    bg:SetPoint("BOTTOMRIGHT", -1, 1)
    T.Fill(bg, kind == "primary" and "buttonHi" or "button")
    bg:SetShown(not paper)
    b.skinBg = bg
    local sheen = b:CreateTexture(nil, "BORDER")
    sheen:SetPoint("TOPLEFT", 1, -1)
    sheen:SetPoint("RIGHT", -1, 0)
    sheen:SetPoint("BOTTOM", b, "CENTER", 0, 0)
    sheen:SetColorTexture(1, 1, 1, 0.04)
    sheen:SetShown(not paper)
    b.sheen = sheen
    local top, bottom, left, right = rimTex(b), rimTex(b), rimTex(b), rimTex(b)
    top:SetPoint("TOPLEFT"); top:SetPoint("TOPRIGHT"); top:SetHeight(1)
    bottom:SetPoint("BOTTOMLEFT"); bottom:SetPoint("BOTTOMRIGHT"); bottom:SetHeight(1)
    left:SetPoint("TOPLEFT"); left:SetPoint("BOTTOMLEFT"); left:SetWidth(1)
    right:SetPoint("TOPRIGHT"); right:SetPoint("BOTTOMRIGHT"); right:SetWidth(1)
    b.rim = { top, bottom, left, right }
    local on = paper and T.color.inkButton or (kind == "primary" and T.color.rimHover or T.color.rim)
    local off = paper and T.color.inkRule or T.color.rimOff
    setRim(b, on)
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetPoint("TOPLEFT", 1, -1)
    hl:SetPoint("BOTTOMRIGHT", -1, 1)
    local ox = T.color.inkAccent
    if paper then hl:SetColorTexture(ox[1], ox[2], ox[3], 0.08) else T.Fill(hl, "hover") end
    if b.SetHighlightTexture then b:SetHighlightTexture(hl) end
    if paper then
      applyPaperButtonFonts(b)
    else
      T.ApplyButtonFonts(b)
    end
    if b.HookScript then
      b:HookScript("OnEnable", function(self)
        if self._isPlaying then return end
        setRim(self, self.selected and T.color.rimHover or on)
      end)
      b:HookScript("OnDisable", function(self) setRim(self, off) end)
    end
    return b
  end
  local style = (kind == "primary" and "primary") or (paper and "vellum") or "dark"
  T.AttachPlaque(b, style)
  local hl = b:CreateTexture(nil, "HIGHLIGHT")
  hl:SetPoint("TOPLEFT", 2, -2)
  hl:SetPoint("BOTTOMRIGHT", -2, 2)
  if paper then hl:SetColorTexture(1.0, 0.96, 0.82, 0.25) else hl:SetColorTexture(1.0, 0.88, 0.50, 0.14) end
  if b.SetHighlightTexture then b:SetHighlightTexture(hl) end
  if kind == "primary" and b.SetNormalFontObject and T.PrimaryButtonFont() then
    applyPrimaryButtonFonts(b)
    if b.SetDisabledFontObject then b:SetDisabledFontObject(_G[T.font.hint] or GameFontDisable) end
  elseif paper then
    applyPaperButtonFonts(b)
  else
    T.ApplyButtonFonts(b)
  end
  return b
end

function T.Button(parent, label, kind)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  if label then b:SetText(label) end
  return T.SkinButton(b, kind)
end

-- A page over the conversation (History, Journey): while it's open the chat underneath is hidden, so nothing of it
-- shows through, and it comes back when no such page is open.
function T.CoverChat(page)
  page:HookScript("OnShow", function()
    local UI = ns.UI
    if UI and UI.scroll then UI.scroll:Hide() end
    if UI and UI.input and UI.input.ClearFocus then UI.input:ClearFocus() end   -- the page covers the message box
  end)
  page:HookScript("OnHide", function()
    local UI = ns.UI
    if not (UI and UI.scroll) then return end
    for _, other in ipairs({ UI.historyFrame, UI.journeyPage, UI.storyPage, UI.foundPage, UI.plView }) do
      if other ~= page and other:IsShown() then return end
    end
    UI.scroll:Show()
  end)
end

-- A list's scroll bar on the book's page (UIPanelScrollFrameTemplate's, redrawn; Design Lead, 11/4): one slim bar in
-- ink, a tan track and a dark thumb, no arrows, `x` px right of the list (4 by default), and hidden while everything
-- fits. The wheel and dragging the thumb work as before.
function T.PaperScroll(sf, x)
  local name = sf and sf.GetName and sf:GetName()
  local bar = sf and (sf.ScrollBar or (name and _G[name .. "ScrollBar"]))
  if type(bar) ~= "table" or bar.paper then return nil end
  bar.paper = true
  local bname = bar.GetName and bar:GetName()
  for _, k in ipairs({ "ScrollUpButton", "ScrollDownButton" }) do
    local b = bar[k] or (bname and _G[bname .. k])
    if b then
      b:SetAlpha(0)
      if b.EnableMouse then b:EnableMouse(false) end
    end
  end
  local thumb = bar.ThumbTexture or (bar.GetThumbTexture and bar:GetThumbTexture())
  for _, r in ipairs({ bar:GetRegions() }) do
    if r ~= thumb and r.GetObjectType and r:GetObjectType() == "Texture" then r:SetAlpha(0) end
  end
  local track = bar:CreateTexture(nil, "BACKGROUND", nil, 1)
  track:SetPoint("TOP")
  track:SetPoint("BOTTOM")
  track:SetWidth(2)
  T.Fill(track, "inkRim")
  if thumb then
    thumb:SetColorTexture(rgba(T.color.inkNote))
    thumb:SetSize(5, 32)
  end
  bar:SetWidth(9)
  bar:ClearAllPoints()
  bar:SetPoint("TOPLEFT", sf, "TOPRIGHT", x or 4, -2)
  bar:SetPoint("BOTTOMLEFT", sf, "BOTTOMRIGHT", x or 4, 2)
  local function fit(self)
    local r = self.GetVerticalScrollRange and tonumber((self:GetVerticalScrollRange())) or 0
    bar:SetShown(r >= 1)
  end
  sf:HookScript("OnScrollRangeChanged", fit)
  fit(sf)
  return bar
end

-- An outline in a role, drawn inside the frame's edges (`thick` px wide, 1 by default). `grow` pushes it out past the
-- edges by that many px, for a ring around a card. Returns something with SetShown and SetColor.
function T.Outline(frame, role, layer, thick, grow)
  thick, grow = thick or 1, grow or 0
  local lines = {}
  for i = 1, 4 do lines[i] = T.Area(frame, role, layer or "BORDER") end
  local top, bottom, left, right = lines[1], lines[2], lines[3], lines[4]
  top:SetPoint("TOPLEFT", -grow, grow); top:SetPoint("TOPRIGHT", grow, grow); top:SetHeight(thick)
  bottom:SetPoint("BOTTOMLEFT", -grow, -grow); bottom:SetPoint("BOTTOMRIGHT", grow, -grow); bottom:SetHeight(thick)
  left:SetPoint("TOPLEFT", -grow, grow); left:SetPoint("BOTTOMLEFT", -grow, -grow); left:SetWidth(thick)
  right:SetPoint("TOPRIGHT", grow, grow); right:SetPoint("BOTTOMRIGHT", grow, -grow); right:SetWidth(thick)
  local o = { lines = lines }
  function o:SetShown(v) for _, t in ipairs(lines) do t:SetShown(v) end end
  function o:SetColor(c) for _, t in ipairs(lines) do T.Fill(t, c) end end
  return o
end

-- Your target's row: a faint gold wash (the returned texture) and a gold bar down its left edge (wash.bar). Show and
-- hide both with T.ShowMark. `ink`: on parchment, in ink red.
function T.TargetMark(row, ink)
  local wash = T.Area(row, ink and "inkTarget" or "target")
  wash:SetAllPoints()
  local bar = T.Area(row, ink and "inkAccent" or "gold", "BORDER")
  bar:SetPoint("TOPLEFT")
  bar:SetPoint("BOTTOMLEFT")
  bar:SetWidth(2)
  wash.bar = bar
  T.ShowMark(wash, false)
  return wash
end

-- The row you chose in a list on parchment (Found's chapters, the Road's zones, Storylines): an oxblood wash and the
-- oxblood bar down its left edge, the same in every list (Design Lead, 11/4). Show and hide it with T.ShowMark.
function T.SelectMark(row)
  local wash = T.Area(row, "inkSelect")
  wash:SetAllPoints()
  local bar = T.Area(row, "inkAccent", "BORDER")
  bar:SetPoint("TOPLEFT")
  bar:SetPoint("BOTTOMLEFT")
  bar:SetWidth(2)
  wash.bar = bar
  T.ShowMark(wash, false)
  return wash
end

-- Where you are, on a list of chapters (Found, Road): a thin tan bar down the row's left edge, no wash, so it never
-- reads as a second selected row (Design Lead, 11/4); its tooltip says "You are here". Show it with T.ShowMark.
function T.HereMark(row)
  local bar = T.Area(row, "inkRim", "BORDER")
  bar:SetPoint("TOPLEFT")
  bar:SetPoint("BOTTOMLEFT")
  bar:SetWidth(2)
  bar:Hide()
  return bar
end

function T.ShowMark(mark, shown)
  mark:SetShown(shown and true or false)
  if mark.bar then mark.bar:SetShown(shown and true or false) end
end

-- Sidebar tabs. Selected: gold fading down from its top, a gold rim and underline, gold text. The others: no fill,
-- muted gold text. T.TabDecor adds the pieces once; T.SetTabSelected switches them. `ink`: a filter chip on
-- parchment, as Found's are (a pick looks the same everywhere, the palette of 11/3): a tan chip, oxblood once picked,
-- its label light on it.
function T.TabDecor(tab, ink)
  if tab._tabDecor then return end
  tab._tabDecor = true
  tab.ink = ink and true or false
  T.AttachPlaque(tab, tab.ink and "vellum" or "dark", { studSize = 2 })
end

function T.SetTabSelected(tab, selected)
  selected = selected and true or false
  if tab.bg then tab.bg:SetShown(false) end
  if tab._tabDecor then
    T.StylePlaque(tab, selected and (tab.ink and "wax" or "primary") or (tab.ink and "vellum" or "dark"), 2)
  else
    if tab.top then tab.top:SetShown(selected) end
    if tab.rim then tab.rim:SetShown(selected) end
    if tab.chip then tab.chip:SetShown(not selected) end
  end
  if tab.on then tab.on:SetShown(selected) end
  if tab.text and tab.text.SetTextColor then
    local role = tab.ink and (selected and "inkLight" or "ink") or (selected and "gold" or "tabText")
    tab.text:SetTextColor(rgba(T.color[role]))
  end
  tab.selected = selected
end

function T.SetButtonSelected(b, selected)
  if not (b and b.skinBg) then return end
  selected = selected and true or false
  local isClassic = isClassicButtons(b)
  if isClassic then
    if b.paper then
      local enabled = not (b.IsEnabled and not b:IsEnabled())
      if selected then
        T.Fill(b.skinBg, "tabOn")
        b.skinBg:SetShown(true)
        setRim(b, T.color.rimHover)
        applyPrimaryButtonFonts(b)
      else
        b.skinBg:SetShown(false)
        setRim(b, enabled and T.color.inkButton or T.color.inkRule)
        applyPaperButtonFonts(b)
      end
    else
      T.Fill(b.skinBg, selected and "tabOn" or "button")
      b.skinBg:SetShown(true)
      setRim(b, selected and T.color.rimHover or T.color.rim)
      T.ApplyButtonFonts(b)
    end
    b.selected = selected
    return
  end
  T.StylePlaque(b, selected and "primary" or (b.paper and "vellum" or "dark"))
  if selected then
    applyPrimaryButtonFonts(b)
  elseif b.paper then
    applyPaperButtonFonts(b)
  else
    T.ApplyButtonFonts(b)
  end
  b.selected = selected
end

-- Instant Play <-> Stop button helper (LOR-1905 7A): preserves idle width while swapping to crimson ■ Stop.
function T.SetStopButton(b, playing, idleLabel, idleStyle)
  if not b then return end
  playing = playing and true or false
  local fs = b.GetFontString and b:GetFontString()
  if not b._idleWidth then
    b._idleWidth = tonumber((b:GetWidth())) or 70
  end
  if not b.stopMark then
    local sq = b:CreateTexture(nil, "ARTWORK")
    sq:SetSize(8, 8)
    sq:SetColorTexture(rgba(T.color.goldPlaque))
    sq:Hide()
    b.stopMark = sq
  end
  b._isPlaying = playing
  local classic = classicButtons()
  local style = playing and "primary" or (idleStyle or (b.paper and "vellum") or "dark")
  if classic and b.skinBg then
    if playing then
      T.Fill(b.skinBg, "buttonHi")
      b.skinBg:SetShown(true)
      setRim(b, T.color.rimHover)
    elseif b.paper then
      b.skinBg:SetShown(false)
      setRim(b, T.color.inkButton)
    else
      T.Fill(b.skinBg, style == "primary" and "buttonHi" or "button")
      b.skinBg:SetShown(true)
      setRim(b, style == "primary" and T.color.rimHover or T.color.rim)
    end
  elseif b.skinBg then
    T.StylePlaque(b, style)
  end
  if playing then
    applyPrimaryButtonFonts(b)
    b:SetText(ns.L and ns.L["Stop"] or "Stop")
    if b.mark then b.mark:Hide() end
    local w = b._idleWidth
    if fs then
      fs:SetWidth(0)
      local tw = T.TextWidth(fs) or 30
      local totalW = 8 + 5 + tw
      local xOff = math.max(8, math.floor((w - totalW) / 2))
      b.stopMark:ClearAllPoints()
      b.stopMark:SetPoint("LEFT", b, "LEFT", xOff, 0)
      b.stopMark:Show()
      fs:ClearAllPoints()
      fs:SetPoint("LEFT", b.stopMark, "RIGHT", 5, 0)
    else
      b.stopMark:ClearAllPoints()
      b.stopMark:SetPoint("CENTER", 0, 0)
      b.stopMark:Show()
    end
  else
    if style == "primary" and not classic then
      applyPrimaryButtonFonts(b)
    elseif b.paper then
      applyPaperButtonFonts(b)
    else
      T.ApplyButtonFonts(b)
    end
    b.stopMark:Hide()
    if idleLabel ~= nil then b:SetText(idleLabel) end
    if b.mark then b.mark:Show() end
    if fs then
      fs:ClearAllPoints()
      if b.mark then
        fs:SetPoint("LEFT", b.mark, "RIGHT", 3, 0)
      else
        fs:SetPoint("CENTER", 0, 0)
      end
    end
  end
  b:SetWidth(b._idleWidth)
end

-- The light tick on a heard dot (our own art, Media/Paper/Tick), size px, centred on `parent`, over its green.
-- (T.PAPER_ART is set further down: the path is looked up when a tick is made)
function T.HeardTick(parent, size, layer)
  local t = parent:CreateTexture(nil, layer or "OVERLAY", nil, 3)
  t:SetTexture(T.PAPER_ART .. "Tick")
  t:SetSize(size, size)
  t:SetPoint("CENTER")
  t:SetVertexColor(rgba(T.color.dotTick))
  return t
end

-- A round icon button: a gold disc with a dark sign on it (play, pause or stop; T.SetIcon). The sign is drawn, so
-- nothing but the disc depends on a texture; without that texture it's a gold square. `label` is a hidden text for
-- what it does (its tooltip says it too). look "paper": drawn in the page's ink as the pill's one half is (T.Pill): a
-- thin tan ring, no fill, an oxblood sign, a faint oxblood wash and an oxblood ring under the mouse; gilt with an ink
-- stop square while it plays. look "stone": the pill's round half on the dark ground (the player's previous and next,
-- the quest window's play on its dark title band): a dark fill in the gold rim, a gold sign; gilt with an ink stop
-- square while it plays. The player's own play stays the plain gilt disc, its one filled control.
T.DISC = "Interface\\CHARACTERFRAME\\TempPortraitAlphaMask"
T.WILLO_PIN_TEX = "Interface\\AddOns\\LoreForever\\Media\\Map\\WilloPin"
T.STATUSBAR = "Interface\\TargetingFrame\\UI-StatusBar"   -- the player's progress line
T.ARROW = "Interface\\ChatFrame\\ChatFrameExpandArrow"

local PIN_GLOW = "Interface\\GLUES\\Models\\UI_Draenei\\GenericGlow64"
local PIN_RING = "Interface\\Cooldown\\ping4"

local function smoothTex(t)
  if t.SetSnapToPixelGrid then t:SetSnapToPixelGrid(false) end
  if t.SetTexelSnappingBias then t:SetTexelSnappingBias(0) end
  return t
end

-- Shared Willo map pin medallion (LOR-1813): renders Media/Map/WilloPin.tga with centered hit bounds,
-- hover/focus scale-up + warm moonwell rim highlight, GameTooltip details, and PinArrive right-click removal.
function T.CreateWilloPin(parent, opts)
  opts = opts or {}
  local restSize = opts.size or 22
  local hoverSize = opts.hoverSize or 28
  local hitSize = math.max(opts.hitSize or (restSize + 4), 22)
  local b = CreateFrame(opts.kind or "Frame", nil, parent)
  b:SetSize(hitSize, hitSize)

  local hasGlow = T.HasTexture(PIN_GLOW)
  b.glow = smoothTex(b:CreateTexture(nil, "ARTWORK", nil, -1))
  b.glow:SetTexture(hasGlow and PIN_GLOW or T.DISC)
  if b.glow.SetBlendMode then b.glow:SetBlendMode("ADD") end
  b.glow:SetPoint("CENTER")
  b.glow:SetSize(hoverSize + 14, hoverSize + 14)
  b.glow:SetVertexColor(1, 0.86, 0.54, 0.55)
  b.glow:Hide()

  local hasRing = T.HasTexture(PIN_RING)
  b.rim = smoothTex(b:CreateTexture(nil, "ARTWORK", nil, 0))
  b.rim:SetTexture(hasRing and PIN_RING or T.DISC)
  if b.rim.SetBlendMode then b.rim:SetBlendMode("ADD") end
  b.rim:SetPoint("CENTER")
  b.rim:SetSize(hoverSize + 8, hoverSize + 8)
  b.rim:SetVertexColor(rgba(T.color.mapPinRim))
  b.rim:Hide()

  b.medallion = smoothTex(b:CreateTexture(nil, "ARTWORK", nil, 1))
  b.medallion:SetTexture(T.WILLO_PIN_TEX)
  b.medallion:SetPoint("CENTER")
  b.medallion:SetSize(restSize, restSize)

  function b:SetPinFocus(focused)
    local on = focused and true or false
    local sz = on and hoverSize or restSize
    self.medallion:SetSize(sz, sz)
    self.rim:SetShown(on)
    self.glow:SetShown(on)
  end

  if b.EnableMouse then b:EnableMouse(true) end
  b:SetScript("OnEnter", function(self)
    local pin = self.pin
    if not pin then return end
    self:SetPinFocus(true)
    if not GameTooltip then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(pin.title or "")
    if pin.sub and pin.sub ~= "" then T.Tip(pin.sub, "tipText", true) end
    if pin.foot and pin.foot ~= "" then T.Tip(pin.foot, "tipDim", true) end
    local L = ns.L
    T.Tip((L and L["Right-click to remove"]) or "Right-click to remove", "tipDim", true)
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function(self)
    self:SetPinFocus(false)
    if GameTooltip then GameTooltip:Hide() end
  end)
  b:SetScript("OnHide", function(self) self:SetPinFocus(false) end)
  b:SetScript("OnMouseUp", function(self, button)
    if ns.PinArrive then ns.PinArrive.PinMouseUp(self, button) end
  end)
  b:Hide()
  return b
end

function T.RoundButton(parent, size, look)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(size, size)
  b.themed, b.look = true, look
  local hasDisc = T.HasTexture(T.DISC)
  local function circle(layer, sub, inset, role)
    local t = b:CreateTexture(nil, layer, nil, sub)
    t:SetPoint("TOPLEFT", inset, -inset)
    t:SetPoint("BOTTOMRIGHT", -inset, inset)
    if hasDisc then
      t:SetTexture(T.DISC)
      t:SetVertexColor(rgba(T.color[role] or role))
    else
      T.Fill(t, role)
    end
    return t
  end
  b.ring = circle("BACKGROUND", 0, 0, "discRing")
  b.disc = circle("BACKGROUND", 1, 1.5, "disc")
  local hl = circle("HIGHLIGHT", 0, 1.5, { 1, 1, 1, 0.25 })
  if hl.SetBlendMode then hl:SetBlendMode("ADD") end
  -- The signs: an arrow (texture, tinted dark), two bars, a square.
  local s = size
  local arrow = b:CreateTexture(nil, "ARTWORK")
  arrow:SetSize(s * 0.5, s * 0.5)
  arrow:SetPoint("CENTER", s * 0.06, 0)
  if T.HasTexture(T.ARROW) then
    arrow:SetTexture(T.ARROW)
    if arrow.SetDesaturated then arrow:SetDesaturated(true) end
    arrow:SetVertexColor(rgba(T.color.discGlyph))
  else
    T.Fill(arrow, "discGlyph")
    arrow:SetSize(s * 0.3, s * 0.3)
  end
  local bar1, bar2 = T.Area(b, "discGlyph", "ARTWORK"), T.Area(b, "discGlyph", "ARTWORK")
  bar1:SetSize(math.max(2, s * 0.12), s * 0.4); bar1:SetPoint("CENTER", -s * 0.1, 0)
  bar2:SetSize(math.max(2, s * 0.12), s * 0.4); bar2:SetPoint("CENTER", s * 0.1, 0)
  local square = T.Area(b, "discGlyph", "ARTWORK")
  square:SetSize(s * 0.34, s * 0.34)
  square:SetPoint("CENTER")
  b.signs = { play = { arrow }, pause = { bar1, bar2 }, stop = { square } }
  -- Previous and next: the arrow (turned round for previous) against a bar.
  if look == "stone" then
    for _, dir in ipairs({ "prev", "next" }) do
      local back = dir == "prev"
      local a = b:CreateTexture(nil, "ARTWORK")
      a:SetSize(s * 0.42, s * 0.42)
      a:SetPoint("CENTER", (back and 1 or -1) * s * 0.06, 0)
      if T.HasTexture(T.ARROW) then
        a:SetTexture(T.ARROW)
        if back then a:SetTexCoord(1, 0, 0, 1) end
        if a.SetDesaturated then a:SetDesaturated(true) end
        a.file = T.ARROW
      end
      local bar = b:CreateTexture(nil, "ARTWORK")
      bar:SetSize(math.max(2, s * 0.09), s * 0.34)
      bar:SetPoint("CENTER", (back and -1 or 1) * s * 0.17, 0)
      b.signs[dir] = { a, bar }
    end
    -- The 10-second jumps: a curved arrow (ours, Media/Paper/Skip; turned round for forward) around a small "10".
    for _, dir in ipairs({ "back10", "forward10" }) do
      local a = b:CreateTexture(nil, "ARTWORK")
      a:SetSize(s * 0.86, s * 0.86)
      a:SetPoint("CENTER", 0, 0)
      a:SetTexture(T.PAPER_ART .. "Skip")
      if dir == "forward10" then a:SetTexCoord(1, 0, 0, 1) end
      a.file = true
      b.signs[dir] = { a }
    end
  end
  -- What it does, as text (hidden: the sign shows it; read by the tooltip and tests).
  local label = b:CreateFontString(nil, "OVERLAY", T.font.small)
  label:SetAlpha(0)
  if b.SetFontString then b:SetFontString(label) end
  b.labelText = label
  b:SetScript("OnMouseDown", function(self)
    if not (self.IsEnabled and not self:IsEnabled()) then self.disc:SetPoint("TOPLEFT", 2.5, -2.5) end
  end)
  b:SetScript("OnMouseUp", function(self) self.disc:SetPoint("TOPLEFT", 1.5, -1.5) end)
  b:SetScript("OnHide", function(self) self.disc:SetPoint("TOPLEFT", 1.5, -1.5) end)
  if look then
    b.ring:SetTexture(T.RING)
    b.ring:SetPoint("TOPLEFT")
    b.ring:SetPoint("BOTTOMRIGHT")
    b.disc:SetPoint("TOPLEFT", 1, -1)
    b.disc:SetPoint("BOTTOMRIGHT", -1, 1)
    hl:Hide()
    if T.HasTexture(T.ARROW) then b.signs.play[1].file = T.ARROW end
    b:SetScript("OnMouseDown", nil)
    b:SetScript("OnMouseUp", nil)
    b:SetScript("OnHide", nil)
    b:HookScript("OnEnter", function(self) self.hover = true; T.SetIcon(self, self.icon) end)
    b:HookScript("OnLeave", function(self) self.hover = false; T.SetIcon(self, self.icon) end)
    b:HookScript("OnEnable", function(self) T.SetIcon(self, self.icon) end)
    b:HookScript("OnDisable", function(self) T.SetIcon(self, self.icon) end)
  end
  T.SetIcon(b, look == "stone" and "next" or "play")
  return b
end

function T.TransportButton(parent, size, style)
  if classicButtons() then
    return T.RoundButton(parent, style == "primary" and 28 or size, style == "dark" and "stone" or nil)
  end
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(size, size)
  b.themed, b._transport = true, true
  style = style or "dark"
  T.AttachPlaque(b, style)
  local hl = b:CreateTexture(nil, "HIGHLIGHT")
  hl:SetPoint("TOPLEFT", 2, -2)
  hl:SetPoint("BOTTOMRIGHT", -2, 2)
  hl:SetColorTexture(1.0, 0.88, 0.50, 0.16)
  if b.SetHighlightTexture then b:SetHighlightTexture(hl) end
  local s = size
  local arrow = b:CreateTexture(nil, "ARTWORK")
  arrow:SetSize(math.floor(s * 0.46 + 0.5), math.floor(s * 0.46 + 0.5))
  arrow:SetPoint("CENTER", 1, 0)   -- +1px optical right shift
  if T.HasTexture(T.ARROW) then
    arrow:SetTexture(T.ARROW)
    if arrow.SetDesaturated then arrow:SetDesaturated(true) end
    arrow.file = T.ARROW
  else
    arrow:SetColorTexture(rgba(T.color.goldPlaque))
    arrow:SetSize(math.floor(s * 0.30 + 0.5), math.floor(s * 0.30 + 0.5))
  end
  local bar1, bar2 = T.Area(b, "goldPlaque", "ARTWORK"), T.Area(b, "goldPlaque", "ARTWORK")
  local bw = math.max(2, math.floor(s * 0.11 + 0.5))
  local bh = math.floor(s * 0.42 + 0.5)
  bar1:SetSize(bw, bh); bar1:SetPoint("CENTER", -math.max(2, math.floor(s * 0.11 + 0.5)), 0)
  bar2:SetSize(bw, bh); bar2:SetPoint("CENTER", math.max(2, math.floor(s * 0.11 + 0.5)), 0)
  local square = T.Area(b, "goldPlaque", "ARTWORK")
  local sq = math.floor(s * 0.35 + 0.5)
  square:SetSize(sq, sq)
  square:SetPoint("CENTER", 0, 0)
  b.signs = { play = { arrow }, pause = { bar1, bar2 }, stop = { square } }
  if style == "dark" then
    for _, dir in ipairs({ "prev", "next" }) do
      local back = dir == "prev"
      local a = b:CreateTexture(nil, "ARTWORK")
      a:SetSize(math.floor(s * 0.42 + 0.5), math.floor(s * 0.42 + 0.5))
      a:SetPoint("CENTER", (back and 1 or -1) * math.max(1, math.floor(s * 0.06 + 0.5)), 0)
      if T.HasTexture(T.ARROW) then
        a:SetTexture(T.ARROW)
        if back then a:SetTexCoord(1, 0, 0, 1) end
        if a.SetDesaturated then a:SetDesaturated(true) end
        a.file = T.ARROW
      end
      local bar = b:CreateTexture(nil, "ARTWORK")
      bar:SetSize(math.max(2, math.floor(s * 0.09 + 0.5)), math.floor(s * 0.38 + 0.5))
      bar:SetPoint("CENTER", (back and -1 or 1) * math.floor(s * 0.17 + 0.5), 0)
      b.signs[dir] = { a, bar }
    end
    for _, dir in ipairs({ "back10", "forward10" }) do
      local a = b:CreateTexture(nil, "ARTWORK")
      a:SetSize(math.floor(s * 0.84 + 0.5), math.floor(s * 0.84 + 0.5))
      a:SetPoint("CENTER", 0, 0)
      a:SetTexture(T.PAPER_ART .. "Skip")
      if dir == "forward10" then a:SetTexCoord(1, 0, 0, 1) end
      a.file = true
      b.signs[dir] = { a }
    end
  end
  local label = b:CreateFontString(nil, "OVERLAY", T.font.small)
  label:SetAlpha(0)
  if b.SetFontString then b:SetFontString(label) end
  b.labelText = label
  if b.HookScript then
    b:HookScript("OnEnable", function(self) T.SetIcon(self, self.icon) end)
    b:HookScript("OnDisable", function(self) T.SetIcon(self, self.icon) end)
  end
  T.SetIcon(b, style == "dark" and "next" or "play")
  return b
end

function T.SetIcon(b, kind)
  for k, parts in pairs(b.signs or {}) do
    for _, t in ipairs(parts) do t:SetShown(k == kind) end
  end
  b.icon = kind
  if b._transport then
    local sign = T.color.goldPlaque
    local off = b.IsEnabled and not b:IsEnabled()
    for _, parts in pairs(b.signs or {}) do
      for _, t in ipairs(parts) do
        if t.file then t:SetVertexColor(rgba(sign)) else t:SetColorTexture(rgba(sign)) end
        t:SetAlpha(off and 0.35 or 1)
      end
    end
    if b.ten and b.ten.SetAlpha then b.ten:SetAlpha(off and 0.35 or 1) end
    return
  end
  if not b.look then return end
  -- Paper: gilt with an ink sign while it plays (a stop), else no fill (a faint wash under the mouse), the page's ink.
  -- Stone: a dark fill, the gold rim (brighter under the mouse), a gold sign, dimmed while it can't be pressed.
  local C = T.color
  local edge, fill, sign
  if b.look == "stone" and kind == "stop" then
    edge, fill, sign = C.discRing, C.gilt, C.ink
  elseif b.look == "stone" then
    edge, fill, sign = b.hover and C.rimHover or C.rim, C.button, C.gold
  else
    local playing, o = kind == "stop", C.inkAccent
    edge = playing and C.ribbonOnLo or (b.hover and o or C.inkRim)
    fill = playing and C.gilt or (b.hover and { o[1], o[2], o[3], 0.08 } or nil)
    sign = playing and C.ink or o
  end
  b.ring:SetVertexColor(rgba(edge))
  b.disc:SetShown(fill ~= nil)
  if fill then b.disc:SetVertexColor(rgba(fill)) end
  local off = b.IsEnabled and not b:IsEnabled()
  for _, parts in pairs(b.signs) do
    for _, t in ipairs(parts) do
      if t.file then t:SetVertexColor(rgba(sign)) else t:SetColorTexture(rgba(sign)) end
      t:SetAlpha(off and 0.35 or 1)
    end
  end
  if b.ten then
    if b.ten.SetTextColor then b.ten:SetTextColor(rgba(sign)) end
    if b.ten.SetAlpha then b.ten:SetAlpha(off and 0.35 or 1) end
  end
end

-- What a row that opens something ends in: "›" in the ink of the label beside it (`role`, plain ink by default). A
-- shadow of that same ink a pixel over thickens its stroke: the thin glyph alone reads paler than the word next to it
-- (Mike, 11/4). ▶ only ever means play (Design Lead, 11/4).
function T.OpenMark(parent, role)
  role = role or "ink"
  local fs = T.Ink(parent:CreateFontString(nil, "OVERLAY", T.font.body), role)
  if fs.SetShadowColor then fs:SetShadowColor(rgba(T.color[role])) end
  if fs.SetShadowOffset then fs:SetShadowOffset(1, 0) end
  fs:SetText("\226\128\186")
  return fs
end

-- The book's kit (v2 "Your Chronicle"): parchment pages, ribbons, cards, meters, seals, chips and the illuminated
-- initial, for every view that becomes a page. Nothing here runs until a view calls it, and a view builds its pieces
-- the first time it opens, never at login. Only the game's own textures (by path), nothing bundled. Keep what you
-- click at a low frame level: at the TOOLTIP strata, levels over 10000 take no clicks.

-- Writes text on parchment: ink colour in a role, no shadow. Returns the font string.
function T.Ink(fs, role)
  fs:SetTextColor(rgba(resolveColor("Theme.Ink", role or "ink")))
  if fs.SetShadowColor then fs:SetShadowColor(0, 0, 0, 0) end
  return fs
end

-- The inks the add-on writes in on its dark ground, and the ink each one is on parchment. The conversation on the Here
-- page is written once, in the dark ground's codes; T.OnPaper turns them into ink as the text is set (same length, so
-- the typing animation's cuts still land).
local ON_PAPER = {
  ffd100 = T.code.inkAccent,   -- gold: headings, stories
  ["9d9d9d"] = T.code.inkNote, -- grey: notes, tags
  ["88ccff"] = T.code.inkLink, -- lore links
  ffffff = T.code.ink,         -- white: the text itself
  ["7fdf7f"] = T.code.inkGreen,-- heard or done
  e6cc80 = T.code.inkAccent,   -- a zone's name
  d8d8d8 = T.code.ink,         -- a story you've heard
  ["888888"] = T.code.inkFaded,-- what can't be picked
  ff7070 = T.code.inkWarn,     -- why something can't be used
  ffb347 = "|cff694004",       -- outdated recordings
}
function T.OnPaper(text)
  if type(text) ~= "string" or not text:find("|c", 1, true) then return text end
  return (text:gsub("|c[fF][fF](%x%x%x%x%x%x)", function(hex) return ON_PAPER[hex:lower()] end))
end

-- Text on parchment for a font string that gets dark-ground codes (the conversation): in ink, and its codes turned to
-- ink as it's set. Returns the font string.
function T.PaperText(fs, role)
  T.Ink(fs, role or "ink")
  if not fs.paperText then
    fs.paperText = true
    local set = fs.SetText
    fs.SetText = function(self, text, ...) return set(self, T.OnPaper(text), ...) end
  end
  return fs
end

-- A parchment page on `p` (the right page's own ground: QuestBG tinted toward paper, a gilt edge), under everything
-- else drawn on it, made to look like a page of a bound book: aged cream paper, the outer edges darkening gently, a soft
-- shadow along the spine, a very light grain, and corners that are rounded and a little worn (alpha pieces in the window's
-- ground colour over the square corner, so the curve holds at any page size). side "left" or "right" adds the spine's
-- shadow along the edge that meets the other page and keeps that edge's corners square, as they meet; a page with no
-- side is a page of its own: all four corners round. The page is p.paper, its edge p.edge (p.edge:SetShown), the
-- spine p.fold, the darkened edges p.vignette. Calling it again changes nothing. Our own art, Media/Paper
-- (scripts/paper_textures.py); `opts` { round = false, edge = units, radius = units, grain = false } for a note that
-- floats over the game world (no ground to cut the corners in) or is small.
T.PAPER = "Interface\\QuestFrame\\QuestBG"
T.PAPER_ART = "Interface\\AddOns\\LoreForever\\Media\\Paper\\"
T.PARCHMENT_TILE = T.PAPER_ART .. "ParchmentTile"
local FOLD_W, EDGE_W, CORNER_R = 16, 18, 16
-- Where each corner sits in the Corners and CornerRim sheets (left, right, top, bottom).
local CORNER_UV = { TOPLEFT = { 0, 0.5, 0, 0.5 }, TOPRIGHT = { 0.5, 1, 0, 0.5 },
  BOTTOMLEFT = { 0, 0.5, 0.5, 1 }, BOTTOMRIGHT = { 0.5, 1, 0.5, 1 } }

local function art(p, layer, sub, file, role)
  local t = p:CreateTexture(nil, layer, nil, sub)
  t:SetTexture(T.PAPER_ART .. file)
  t:SetVertexColor(rgba(T.color[role]))
  return t
end

-- A band along one edge of `p`, fading from that edge: `file` is EdgeX (across) or EdgeY (down), `flip` turns it round
-- for the right or bottom edge.
local function band(p, sub, file, role, anchor, size, flip)
  local across = file == "EdgeX"
  local t = art(p, "BACKGROUND", sub, file, role)
  if anchor == "TOP" then t:SetPoint("TOPLEFT"); t:SetPoint("TOPRIGHT")
  elseif anchor == "BOTTOM" then t:SetPoint("BOTTOMLEFT"); t:SetPoint("BOTTOMRIGHT")
  elseif anchor == "LEFT" then t:SetPoint("TOPLEFT"); t:SetPoint("BOTTOMLEFT")
  else t:SetPoint("TOPRIGHT"); t:SetPoint("BOTTOMRIGHT") end
  if across then t:SetWidth(size) else t:SetHeight(size) end
  if across then t:SetTexCoord(flip and 1 or 0, flip and 0 or 1, 0, 1) else t:SetTexCoord(0, 1, flip and 1 or 0, flip and 0 or 1) end
  return t
end

function T.Parchment(p, side, opts)
  if p.isParchment then return p end
  p.isParchment = true
  opts = opts or {}
  local classic = isClassicParchment(opts.forceClassic)
  local bg = p:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  T.Fill(bg, "parchment")
  p.paper = bg
  if not classic and T.HasTexture(T.PARCHMENT_TILE) then
    local paper = p:CreateTexture(nil, "BACKGROUND", nil, 1)
    paper:SetAllPoints()
    paper:SetTexture(T.PARCHMENT_TILE, "REPEAT", "REPEAT")
    if paper.SetHorizTile then paper:SetHorizTile(true) end
    if paper.SetVertTile then paper:SetVertTile(true) end
    paper:SetVertexColor(1, 1, 1, 1)
    p.paper = paper
  elseif T.HasTexture(T.PAPER) then
    local paper = p:CreateTexture(nil, "BACKGROUND", nil, 1)
    paper:SetAllPoints()
    paper:SetTexture(T.PAPER)
    paper:SetTexCoord(0, 0.586, 0, 0.655)   -- the part of QuestBG that is paper
    paper:SetVertexColor(rgba(T.color.paperTint))
    p.paper = paper
    -- The art alone runs dark in places (a 3.0:1 to 3.9:1 for the darkest ink); a light wash over it keeps every ink
    -- at 4.5:1 or better and the paper's grain still shows through.
    local wash = p:CreateTexture(nil, "BACKGROUND", nil, 2)
    wash:SetAllPoints()
    T.Fill(wash, "paperWash")
    p.wash = wash
  end
  p.edge = T.Outline(p, "rim")
  -- The spine: a soft shadow along the edge that meets the other page.
  local foldW = classic and 24 or FOLD_W
  if side == "left" or side == "right" then
    p.fold = band(p, 3, "EdgeX", "gutter", side == "left" and "RIGHT" or "LEFT", foldW, side == "left")
  end
  -- The outer edges, darker: not along the spine.
  local w = opts.edge or (classic and 30 or EDGE_W)
  p.vignette = {
    top = band(p, 4, "EdgeY", "pageEdge", "TOP", w, false),
    bottom = band(p, 4, "EdgeY", "pageEdge", "BOTTOM", w, true),
  }
  if side ~= "right" then p.vignette.left = band(p, 4, "EdgeX", "pageEdge", "LEFT", w, false) end
  if side ~= "left" then p.vignette.right = band(p, 4, "EdgeX", "pageEdge", "RIGHT", w, true) end
  -- A very light grain, tiled at its own size.
  if opts.grain ~= false then
    local grain = art(p, "BACKGROUND", 5, "Grain", "pageGrain")
    grain:SetAllPoints()
    grain:SetTexture(T.PAPER_ART .. "Grain", "REPEAT", "REPEAT")
    if grain.SetHorizTile then grain:SetHorizTile(true) end
    if grain.SetVertTile then grain:SetVertTile(true) end
    p.grain = grain
  end
  -- Rounded, slightly worn corners, but not along the spine (the pages meet there).
  if opts.round ~= false then
    local r = opts.radius or CORNER_R
    p.corners = {}
    for corner, uv in pairs(CORNER_UV) do
      local atSpine = (side == "left" and corner:find("RIGHT", 1, true)) or (side == "right" and corner:find("LEFT", 1, true))
      if not atSpine then
        local cut = art(p, "BORDER", 5, "Corners", "pageGround")
        local rim = art(p, "BORDER", 6, "CornerRim", "rim")
        for _, t in ipairs({ cut, rim }) do
          t:SetSize(r, r)
          t:SetPoint(corner)
          t:SetTexCoord(uv[1], uv[2], uv[3], uv[4])
        end
        p.corners[#p.corners + 1] = cut
        p.corners[#p.corners + 1] = rim
      end
    end
  end
  return p
end

-- The icons of the five kinds of page (LOR-1762 Phase 2). Places, people, quests and storylines use our bundled
-- 64x64 painterly RGBA crests under Media\Codex; items use Blizzard item icons (or INV_Misc_Bag_08 fallback).
-- Bundled add-on paths bypass GetFileIDFromPath (which only indexes Blizzard CASC files).
T.CODEX_ART = "Interface\\AddOns\\LoreForever\\Media\\Codex\\"
T.KIND_ICON = {
  place = T.CODEX_ART .. "PlaceCrest",
  person = T.CODEX_ART .. "PersonFallback",
  quest = T.CODEX_ART .. "QuestScroll",
  storyline = T.CODEX_ART .. "LoreTome",
  item = "Interface\\Icons\\INV_Misc_Bag_08",
}
local UNKNOWN_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"

local function isCodexArt(path)
  return type(path) == "string" and path:sub(1, #T.CODEX_ART) == T.CODEX_ART
end

function T.KindIcon(kind)
  local path = T.KIND_ICON[kind] or kind
  if type(path) == "number" then return path > 0 and path or UNKNOWN_ICON end
  if type(path) ~= "string" then return UNKNOWN_ICON end
  if path:sub(1, #ADDON_TEX_PREFIX) == ADDON_TEX_PREFIX then return path end
  return T.HasTexture(path) and path or UNKNOWN_ICON
end

-- A bookmark tab on the book's edge: the four are one size with even gaps (Mike's pick, 11/4), each a drawn sign in
-- the add-on's line art (Mike's pick, 11/6, LOR-1235: Here a map pin, Found an open book, Road a winding road,
-- Storylines stacked tomes; scripts/paper_textures.py), and its name on hover, in the reading language. The open one is
-- the page's own paper (RibbonSheet) with an oxblood sign, and joins the page; the others are stone in a gold rim with
-- light grey signs. "New" is one small gold dot near the tab's outer end, never a number.
--   r:SetIcon(name)  r:SetLabel(text)  r:SetOn(bool)  r:SetCount(n)   (n > 0 shows the dot; the count stays in Found)
-- Anchor it by its top left. `icon` is the sign's texture under Media\Paper ("TabHere").
T.RIBBON_W, T.RIBBON_H = 26, 40                -- as wide as the room beside the book (UI's BOOK_R) leaves
local RIBBON_ICON = 20
local RIBBON_JOIN = 3                           -- how far the open tab's paper runs onto the page, over the page's rim
T.color.tabStone = { 0.200, 0.161, 0.078, 1 }   -- the others: stone (#332914)

local RibbonMixin = {}

function RibbonMixin:Fit()
  self:SetSize(T.RIBBON_W, T.RIBBON_H)
  self.icon:SetVertexColor(rgba(T.color[self.on and "inkAccent" or "tabText"]))
end

function RibbonMixin:SetIcon(name)
  self.icon:SetTexture(T.PAPER_ART .. name)
end

-- The name: the hover's, and the open page's title (UI.ShowTab).
function RibbonMixin:SetLabel(text)
  self.label = text or ""
end

function RibbonMixin:SetOn(on)
  self.on = on and true or false
  self.bg:SetShown(not self.on)
  for _, t in ipairs(self.sheet) do t:SetShown(self.on) end
  for _, t in ipairs(self.rim) do T.Fill(t, self.on and "inkRim" or "rim") end
  self:Fit()
end

function RibbonMixin:SetCount(n)
  self.countN = tonumber(n) or 0
  self.dot:SetShown(self.countN > 0)
end

-- The "new" dot: small, gold, at the tab's outer corner (its top right), in the room above the sign, so it never
-- touches it.
function RibbonMixin:NewDot()
  local d = self:CreateTexture(nil, "OVERLAY", nil, 2)
  d:SetSize(5, 5)
  d:SetPoint("TOPRIGHT", -3, -2)
  if T.HasTexture(T.DISC) then
    d:SetTexture(T.DISC)
    d:SetVertexColor(rgba(T.color.newMark))
  else
    T.Fill(d, "newMark")
  end
  d:Hide()
  return d
end

-- The open tab's paper: T.Parchment's own layers, so it matches the page in game whatever the page's art does (a flat
-- colour matched it only in renders: Mike, 11/4): a strip of the art at about the page's scale, its tint, its wash, the
-- page's edge at its darkest (as the page is where the two meet) and the grain. It runs RIBBON_JOIN onto the page and
-- covers the page's rim there, so the tab and the page are one sheet.
local function RibbonSheet(r)
  local out = {}
  local function layer(sub)
    local t = r:CreateTexture(nil, "BACKGROUND", nil, sub)
    t:SetPoint("TOPLEFT", -RIBBON_JOIN, 0)
    t:SetPoint("BOTTOMRIGHT")
    t:Hide()
    out[#out + 1] = t
    return t
  end
  T.Fill(layer(0), "parchment")
  if not classicParchment() and T.HasTexture(T.PARCHMENT_TILE) then
    local paper = layer(1)
    paper:SetTexture(T.PARCHMENT_TILE, "REPEAT", "REPEAT")
    if paper.SetHorizTile then paper:SetHorizTile(true) end
    if paper.SetVertTile then paper:SetVertTile(true) end
    paper:SetVertexColor(1, 1, 1, 1)
  elseif T.HasTexture(T.PAPER) then
    local paper = layer(1)
    paper:SetTexture(T.PAPER)
    paper:SetTexCoord(0.50, 0.536, 0.20, 0.31)
    paper:SetVertexColor(rgba(T.color.paperTint))
    T.Fill(layer(2), "paperWash")
  end
  T.Fill(layer(4), "pageEdge")
  local grain = layer(5)
  grain:SetTexture(T.PAPER_ART .. "Grain", "REPEAT", "REPEAT")
  grain:SetVertexColor(rgba(T.color.pageGrain))
  if grain.SetHorizTile then grain:SetHorizTile(true) end
  if grain.SetVertTile then grain:SetVertTile(true) end
  return out
end

function T.Ribbon(parent, label, icon)
  local r = CreateFrame("Button", nil, parent)
  r.bg = T.Area(r, "tabStone")
  r.bg:SetAllPoints()
  r.sheet = RibbonSheet(r)
  -- The rim: top, bottom and the free end (not the side that meets the book).
  local top, bottom, right = r:CreateTexture(nil, "BORDER"), r:CreateTexture(nil, "BORDER"), r:CreateTexture(nil, "BORDER")
  top:SetPoint("TOPLEFT"); top:SetPoint("TOPRIGHT"); top:SetHeight(1)
  bottom:SetPoint("BOTTOMLEFT"); bottom:SetPoint("BOTTOMRIGHT"); bottom:SetHeight(1)
  right:SetPoint("TOPRIGHT"); right:SetPoint("BOTTOMRIGHT"); right:SetWidth(1)
  r.rim = { top, bottom, right }
  local hl = r:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints()
  hl:SetColorTexture(1, 0.95, 0.75, 0.12)
  r.icon = r:CreateTexture(nil, "OVERLAY")
  r.icon:SetSize(RIBBON_ICON, RIBBON_ICON)
  r.icon:SetPoint("CENTER")
  for k, v in pairs(RibbonMixin) do r[k] = v end
  if icon then r:SetIcon(icon) end
  r.dot = r:NewDot()
  r.label, r.countN, r.on = label or "", 0, false
  r:SetScript("OnEnter", function(self)
    -- Beside its own ribbon, level with it (a one-line tooltip is about 28 tall), not above it by the next one's.
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT", 2, -math.floor((T.RIBBON_H + 28) / 2))
    GameTooltip:AddLine(self.label)
    GameTooltip:Show()
  end)
  r:SetScript("OnLeave", function() GameTooltip:Hide() end)
  r:SetOn(false)
  return r
end

-- A person's card shows the whole person, standing: a model in the card, not a head. Models cost, so a card gets one
-- when it asks (card:SetFigure(creature display id)), from a small pool, and gives it back when it is shown nothing
-- (SetFigure(nil)), hidden or blank. Until the model has loaded, and for good when the client has none for that id (a
-- display it doesn't know, a model it hasn't got), the card keeps its PersonFallback crest, so it is never empty.
local FIGURE_MAX = 40   -- models alive at once: a screenful of cards
local figures = { free = {}, made = 0 }

local function ask(m, method, ...)
  local f = m[method]
  if type(f) == "function" then return pcall(f, m, ...) end
  return false
end

-- Whether the model has loaded. A client with no way to ask goes by its loaded event.
local function figureReady(m)
  if type(m.GetModelFileID) == "function" then
    local ok, id = pcall(m.GetModelFileID, m)
    return ok and type(id) == "number" and id > 0
  end
  return m.loadedEvent == true
end

-- The whole body, a little turned toward the viewer, standing still.
local function frameFigure(m)
  ask(m, "SetPortraitZoom", 0)
  ask(m, "SetCamDistanceScale", 1)
  ask(m, "SetPosition", 0, 0, 0)
  ask(m, "SetRotation", 0.5)
end

local function standFigure(m)
  local tile = m.tile
  if not (tile and tile.figureID == m.figureID and figureReady(m)) then return end
  frameFigure(m)
  ask(m, "SetAnimation", 0)
  ask(m, "SetPaused", true)
  m:SetAlpha(1)
  m.standing = true
  if tile.icon then tile.icon:SetShown(false) end
end

local function releaseFigure(tile)
  local m = tile.figure
  if not m then return end
  tile.figure, m.tile, m.figureID, m.standing = nil, nil, nil, false
  m:Hide()
  m:SetScript("OnModelLoaded", nil)
  ask(m, "ClearModel")
  m:ClearAllPoints()
  m:SetParent(UIParent)
  figures.free[#figures.free + 1] = m
  if tile.icon then tile.icon:SetShown(true) end
end

local function takeFigure()
  local m = table.remove(figures.free)
  if m then return m end
  if figures.broken or figures.made >= FIGURE_MAX then return nil end
  local ok, f = pcall(CreateFrame, "PlayerModel", nil, UIParent)
  if not (ok and f and type(f.SetDisplayInfo) == "function") then   -- a client with no way to show one: drawn figures only
    figures.broken = true
    return nil
  end
  figures.made = figures.made + 1
  return f
end

-- A card for one page: the kind's icon on a paper square. Set what it shows with tile:SetState(...):
--   "found"            the page (the default): its icon in colour
--   { new = true }     a green ring round it, not yet opened or heard
--   { heard = true }   a green dot in the corner
--   { sealed = true }  a wax disc at its foot: a passage waits further along a storyline
--   { blank = true }   not found yet: a dashed edge, an icon with no colour in it, and no name (give it none)
-- new, heard and sealed can be set together ({ new = true, sealed = true }); a state name alone ("new") sets just that
-- one. tile:SetKind(kind) changes the picture (place, person, item, quest, storyline, or a texture path): a place, a
-- person and a quest are drawn (tile.glyph), the others are the texture tile.icon. tile:SetFigure(display id) stands a
-- person's model in the card (nil takes it away). tile.over is a frame above the picture, for marks that must show over
-- a figure. Size it with SetSize (36 by default). It is a Button: add OnClick and OnEnter.
local TileMixin = {}

-- The dashed edge: 3px dashes, 3px gaps, laid out for the tile's size.
local function tileDashes(b)
  local fallback = classicParchment() and 36 or 40
  local w, h = tonumber((b:GetWidth())) or fallback, tonumber((b:GetHeight())) or fallback
  b.dashes = b.dashes or {}
  local n = 0
  local function dash(x, y, across, len)
    n = n + 1
    local t = b.dashes[n]
    if not t then t = T.Area(b, "inkFaded", "BORDER"); b.dashes[n] = t end
    t:ClearAllPoints()
    t:SetPoint("TOPLEFT", x, -y)
    t:SetSize(across and len or 1, across and 1 or len)
    t:Show()
  end
  for x = 0, w - 1, 6 do
    dash(x, 0, true, math.min(3, w - x))
    dash(x, h - 1, true, math.min(3, w - x))
  end
  for y = 6, h - 1, 6 do
    dash(0, y, false, math.min(3, h - y))
    dash(w - 1, y, false, math.min(3, h - y))
  end
  for i = n + 1, #b.dashes do b.dashes[i]:Hide() end
end

function TileMixin:SetKind(kind)
  self.kind = kind
  if self.picture == kind then return end   -- (a list sets the same kind again at every refresh: keep the figure standing)
  self.picture = kind
  self:SetFigure(nil)
  local path = T.KindIcon(kind)
  self.icon:SetShown(true)
  self.icon:SetTexture(path)
  if isCodexArt(path) then
    self.icon:SetTexCoord(0.02, 0.98, 0.02, 0.98)
  else
    self.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  end
end

-- Stands the person with this creature display id in the card (nothing, or nil, takes the figure away). A blank card
-- never has one. It keeps the fallback cameo crest when there is no model to show: no free model, no such display in
-- the client, or a model that hasn't loaded.
function TileMixin:SetFigure(id)
  id = tonumber(id)
  if id and (id <= 0 or self.picture ~= "person" or (self.state and self.state.blank)) then id = nil end
  if id and self.figure and self.figureID == id then return end
  if not id and not self.figure then self.figureID = nil return end
  releaseFigure(self)
  self.figureID = id
  self.icon:SetShown(true)
  local m = id and takeFigure()
  if not m then return end
  self.figure, m.tile, m.figureID, m.standing = m, self, id, false
  m:SetParent(self)
  m:SetFrameLevel(self:GetFrameLevel() + 1)
  m:ClearAllPoints()
  local inset = isClassicParchment(self._forceClassic) and 3 or 4
  m:SetPoint("TOPLEFT", self, "TOPLEFT", inset, -inset)
  m:SetPoint("BOTTOMRIGHT", self, "BOTTOMRIGHT", -inset, inset)
  m:SetAlpha(0)   -- unseen until it has loaded: no half-dressed model, no empty card
  m.loadedEvent = false
  m:SetScript("OnModelLoaded", function(model) model.loadedEvent = true standFigure(model) end)
  m:Show()
  ask(m, "ClearModel")
  ask(m, "SetDisplayInfo", id)
  frameFigure(m)
  standFigure(m)   -- a model the client already had is ready now
end

function TileMixin:SetState(s)
  local flags = type(s) == "table" and s or ((type(s) == "string" and s ~= "found") and { [s] = true } or {})
  self.state = flags
  local blank = flags.blank and true or false
  local classic = isClassicParchment(self._forceClassic)
  if blank then
    T.Fill(self.bg, "tileBlank")
  elseif classic then
    T.Fill(self.bg, "tileFill")
  else
    T.Gradient(self.bg, "VERTICAL", "tileSocketBot", "tileSocketTop")
  end
  self.edge:SetShown(not blank)
  if self.bevel then
    local showBevel = not blank and not classic
    for _, t in pairs(self.bevel) do t:SetShown(showBevel) end
  end
  self.icon:SetDesaturated(blank)
  if blank then
    self:SetFigure(nil)
    self.icon:SetVertexColor(0.55, 0.48, 0.38, 0.55)
    tileDashes(self)
  else
    self.icon:SetVertexColor(1, 1, 1, 1)
    for _, d in ipairs(self.dashes or {}) do d:Hide() end
  end
  self.ring:SetShown(flags.new and not blank and true or false)
  self.dot:SetShown(flags.heard and not blank and true or false)
  self.wax:SetShown(flags.sealed and not blank and true or false)
end

function T.Tile(parent, kind, opts)
  opts = opts or {}
  local classic = isClassicParchment(opts.forceClassic)
  local sz = classic and 36 or 40
  local b = CreateFrame("Button", nil, parent)
  b._forceClassic = opts.forceClassic
  b:SetSize(sz, sz)
  b.bg = b:CreateTexture(nil, "BACKGROUND")
  if classic then
    b.bg:SetAllPoints()
  else
    b.bg:SetPoint("TOPLEFT", 1, -1)
    b.bg:SetPoint("BOTTOMRIGHT", -1, 1)
  end
  b.edge = T.Outline(b, classic and "inkRim" or "tileBrass")
  local bt, bl, bb, br = makeEdge(b, "BORDER", 2), makeEdge(b, "BORDER", 2), makeEdge(b, "BORDER", 2), makeEdge(b, "BORDER", 2)
  bt:SetPoint("TOPLEFT", 1, -1); bt:SetPoint("TOPRIGHT", -1, -1); bt:SetHeight(1)
  bl:SetPoint("TOPLEFT", 1, -1); bl:SetPoint("BOTTOMLEFT", 1, 1); bl:SetWidth(1)
  bb:SetPoint("BOTTOMLEFT", 1, 1); bb:SetPoint("BOTTOMRIGHT", -1, 1); bb:SetHeight(1)
  br:SetPoint("TOPRIGHT", -1, -1); br:SetPoint("BOTTOMRIGHT", -1, 1); br:SetWidth(1)
  bt:SetColorTexture(1.0, 0.855, 0.518, 0.32)
  bl:SetColorTexture(1.0, 0.855, 0.518, 0.27)
  bb:SetColorTexture(0.04, 0.02, 0.01, 0.72)
  br:SetColorTexture(0.04, 0.02, 0.01, 0.62)
  b.bevel = { top = bt, left = bl, bottom = bb, right = br }
  if classic then
    for _, t in pairs(b.bevel) do t:SetShown(false) end
  end
  local iconInset = classic and 5 or 4
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetPoint("TOPLEFT", iconInset, -iconInset)
  b.icon:SetPoint("BOTTOMRIGHT", -iconInset, iconInset)
  b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  local hl = b:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints()
  hl:SetColorTexture(1, 0.95, 0.75, 0.30)
  -- New: a 2px gilt ring just outside the card.
  b.ring = T.Outline(b, "newMark", "OVERLAY", 2, 2)
  -- Heard: a green dot with a light tick on it, strictly inside 2px top-right corner.
  b.dot = CreateFrame("Frame", nil, b)
  b.dot:SetSize(11, 11)
  b.dot:SetPoint("TOPRIGHT", -2, -2)
  local core = b.dot:CreateTexture(nil, "OVERLAY", nil, 1)
  core:SetAllPoints()
  if T.HasTexture(T.DISC) then
    core:SetTexture(T.DISC); core:SetVertexColor(rgba(T.color.dotGreen))
  else
    T.Fill(core, "dotGreen")
  end
  T.HeardTick(b.dot, 9)
  -- Sealed: a wax disc at the foot (centered bottom in Classic, bottom-right in Tome).
  b.wax = T.Seal(b, "wax", classic and 12 or 11)
  if classic then
    b.wax:SetPoint("BOTTOM", 0, 3)
  else
    b.wax:SetPoint("BOTTOMRIGHT", -2, 2)
  end
  -- A person's model is a frame, and a frame draws over the card's own textures: the marks that must show over it
  -- (the dot, the wax, and b.over for a caller's own) sit on frames above it.
  b.over = CreateFrame("Frame", nil, b)
  b.over:SetAllPoints()
  local level = b:GetFrameLevel()
  b.over:SetFrameLevel(level + 4)
  b.dot:SetFrameLevel(level + 3)
  b.wax:SetFrameLevel(level + 3)
  for k, v in pairs(TileMixin) do b[k] = v end
  b:SetScript("OnSizeChanged", function(self)
    if self.state and self.state.blank then tileDashes(self) end
  end)
  b:HookScript("OnHide", function(self) self:SetFigure(nil) end)   -- a hidden card gives its model back
  b:SetKind(kind)
  b:SetState("found")
  return b
end

-- A progress bar: `kind` "found" (rust) or "heard" (green) on parchment, "gold" on the dark ground, or a pair of
-- colour roles { dark, light }. Size it with SetSize (100 x 8 by default).
--   m:SetProgress(have, total)   how far, e.g. 14 of 21 (total 0: empty)
--   m:SetValue(fraction)         0 to 1
--   m:SetKind(kind)
local METERS = {
  found = { "meterBrass", "meterBrassHi", "meterTrack", "meterRim", "meterCatchlight" },
  heard = { "meterGreen", "meterGreenHi", "meterTrack", "meterRim", "meterCatchlight" },
  gold = { "meterGold", "meterGoldHi", "meterTrackDark", "rim" },
}
local METERS_CLASSIC = {
  found = { "meterBrassClassic", "meterBrassHiClassic", "meterTrackClassic", "inkRule" },
  heard = { "meterGreen", "meterGreenHi", "meterTrackClassic", "inkRule" },
  gold = { "meterGold", "meterGoldHi", "meterTrackDark", "rim" },
}

local MeterMixin = {}

function MeterMixin:SetValue(v)
  v = math.max(0, math.min(1, tonumber(v) or 0))
  self.value = v
  local w = (tonumber((self:GetWidth())) or 100) - 2
  self.fill:SetShown(v > 0)
  if v > 0 then self.fill:SetWidth(math.max(2, math.floor(w * v + 0.5))) end
end

function MeterMixin:SetProgress(have, total)
  have, total = tonumber(have) or 0, tonumber(total) or 0
  self:SetValue(total > 0 and have / total or 0)
end

function MeterMixin:SetKind(kind)
  local classic = classicParchment()
  local tableSet = classic and METERS_CLASSIC or METERS
  local spec = type(kind) == "table" and {
    kind[1], kind[2],
    classic and "meterTrackClassic" or "meterTrack",
    classic and "inkRule" or "meterRim",
    not classic and "meterCatchlight" or nil,
  } or tableSet[kind] or tableSet.found
  T.Gradient(self.fill, "HORIZONTAL", spec[1], spec[2])
  T.Fill(self.track, spec[3])
  self.rim:SetColor(spec[4])
  if self.catchlight then
    if spec[5] then
      T.Fill(self.catchlight, spec[5])
      self.catchlight:Show()
    else
      self.catchlight:Hide()
    end
  end
end

function T.Meter(parent, kind)
  local classic = classicParchment()
  local m = CreateFrame("Frame", nil, parent)
  m:SetSize(100, 8)
  m.track = T.Area(m, classic and "meterTrackClassic" or "meterTrack", "BACKGROUND")
  m.track:SetAllPoints()
  m.rim = T.Outline(m, classic and "inkRule" or "meterRim")
  m.catchlight = m:CreateTexture(nil, "BORDER", nil, -1)
  m.catchlight:SetPoint("TOPLEFT", m, "BOTTOMLEFT", 1, 0)
  m.catchlight:SetPoint("TOPRIGHT", m, "BOTTOMRIGHT", -1, 0)
  m.catchlight:SetHeight(1)
  m.fill = m:CreateTexture(nil, "ARTWORK")
  m.fill:SetPoint("TOPLEFT", 1, -1)
  m.fill:SetPoint("BOTTOMLEFT", 1, 1)
  for k, v in pairs(MeterMixin) do m[k] = v end
  m:SetKind(kind)
  m:SetValue(0)
  m:SetScript("OnSizeChanged", function(self) self:SetValue(self.value) end)
  return m
end

-- A seal medallion: a round disc with a highlight or engraved rim/tick when filled (earned, or a sealed passage),
-- and an ink ring when empty so the two never differ by colour alone.
--   kind: "wax" (red, default), "gilt" (burnished antique gold + bronze rim), "heard" (emerald + gold rim + tick)
--   s:SetFilled(bool)   s:SetKind("wax" | "gilt" | "heard")
-- 14 x 14 by default (the third argument, or SetSize, changes it).
local SEAL_KINDS = {
  wax = { base = "wax", hi = "waxHi" },
  gilt = { base = "gilt", hi = "giltHi", rim = "giltRim" },
  heard = { base = "dotGreen", rim = "heardRim", tick = true },
}
local SealMixin = {}

function SealMixin:Layout()
  local size = math.min(tonumber((self:GetWidth())) or 14, tonumber((self:GetHeight())) or 14)
  local spec = SEAL_KINDS[self.kind] or SEAL_KINDS.wax
  -- One size, earned or not, so a row's marks don't jump (Design Lead, 11/4): an empty seal is the ring it fills.
  local inset = (self.filled and spec.rim and T.HasTexture(T.DISC)) and 1
    or ((self.filled or self.ring) and 0 or math.floor(size * 0.22 + 0.5))
  self.base:ClearAllPoints()
  self.base:SetPoint("TOPLEFT", inset, -inset)
  self.base:SetPoint("BOTTOMRIGHT", -inset, inset)
  self.shine:ClearAllPoints()
  self.shine:SetSize(math.max(2, size * 0.34), math.max(2, size * 0.34))
  self.shine:SetPoint("TOPLEFT", size * 0.2, -size * 0.2)
  if self.tick then
    local ts = math.max(7, math.floor(size * 0.68 + 0.5))
    self.tick:SetSize(ts, ts)
  end
end

function SealMixin:SetKind(kind)
  self.kind = SEAL_KINDS[kind] and kind or "wax"
  local spec = SEAL_KINDS[self.kind]
  local base = T.color[spec.base]
  if self.filled then
    self.base:SetVertexColor(base[1], base[2], base[3], 1)
  else
    local e = T.color.inkFaded   -- an empty seal is ink-coloured whichever kind: only a full one has its wax, gold or emerald
    self.base:SetVertexColor(e[1], e[2], e[3], self.ring and 0.9 or 0.6)
  end
  local hasRim = self.filled and spec.rim ~= nil and T.HasTexture(T.DISC)
  if self.rim then
    self.rim:SetShown(hasRim)
    if hasRim then self.rim:SetVertexColor(rgba(T.color[spec.rim])) end
  end
  local hasHi = self.filled and spec.hi ~= nil
  self.shine:SetShown(hasHi)
  if hasHi then
    local hi = T.color[spec.hi]
    self.shine:SetVertexColor(hi[1], hi[2], hi[3], 0.9)
  end
  if self.tick then self.tick:SetShown(self.filled and spec.tick == true) end
  self:Layout()
end

function SealMixin:SetFilled(filled)
  self.filled = filled and true or false
  -- (the ring is our own art; without the disc art an empty seal stays the smaller square it was)
  self.ring = not self.filled and T.HasTexture(T.DISC) and T.RING ~= nil
  if T.HasTexture(T.DISC) then self.base:SetTexture(self.ring and T.RING or T.DISC) end
  self:SetKind(self.kind)
end

function T.Seal(parent, kind, size)
  size = size or 14
  local s = CreateFrame("Frame", nil, parent)
  s:SetSize(size, size)
  s.base = s:CreateTexture(nil, "ARTWORK", nil, 0)
  s.shine = s:CreateTexture(nil, "OVERLAY", nil, 0)
  if T.HasTexture(T.DISC) then
    s.base:SetTexture(T.DISC)
    s.shine:SetTexture(T.DISC)
  else
    s.base:SetColorTexture(1, 1, 1, 1)
    s.shine:SetColorTexture(1, 1, 1, 1)
  end
  s.rim = s:CreateTexture(nil, "OVERLAY", nil, 1)
  s.rim:SetTexture(T.RING)
  s.rim:SetAllPoints()
  s.tick = T.HeardTick(s, math.max(7, math.floor(size * 0.68 + 0.5)), "OVERLAY")
  for k, v in pairs(SealMixin) do s[k] = v end
  s.kind, s.filled = SEAL_KINDS[kind] and kind or "wax", true
  s:SetScript("OnSizeChanged", function(self) self:Layout() end)
  s:SetFilled(true)
  return s
end

-- A small pill with an icon and a line: "Sentinel Hill", "Listen · the Chronicler", a filter. `icon` is a kind
-- (place, person, item, quest, storyline), a texture path or nil. It sizes itself to its text.
--   c:SetText(text)  c:SetIcon(icon)  c:SetActive(bool)  (active: inked fill, light text; the chosen filter)
local ChipMixin = {}

function ChipMixin:Fit()
  local pad = self.hasIcon and 28 or 14   -- icon and gap in front, a margin behind
  self:SetWidth(math.max(36, math.ceil((T.TextWidth(self.text) or 30) + pad)))
end

function ChipMixin:SetText(text)
  self.text:SetText(text or "")
  self:Fit()
end

function ChipMixin:SetIcon(icon)
  self.hasIcon = icon ~= nil
  self.icon:SetShown(self.hasIcon)
  if self.hasIcon then
    local path = T.KindIcon(icon)
    self.icon:SetTexture(path)
    if isCodexArt(path) then
      self.icon:SetTexCoord(0.02, 0.98, 0.02, 0.98)
    else
      self.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    end
  end
  self.text:ClearAllPoints()
  self.text:SetPoint("LEFT", self.hasIcon and 20 or 6, 0)
  self.text:SetPoint("RIGHT", -6, 0)
  self:Fit()
end

function ChipMixin:SetActive(on)
  self.active = on and true or false
  T.StylePlaque(self, self.active and "wax" or "vellum", 2)
  T.Ink(self.text, self.active and "inkLight" or "ink")
end

function T.Chip(parent, icon, text)
  local c = CreateFrame("Button", nil, parent)
  c:SetHeight(20)
  c.bg = c:CreateTexture(nil, "BACKGROUND")
  c.bg:SetPoint("TOPLEFT", 1, -1); c.bg:SetPoint("BOTTOMRIGHT", -1, 1)
  T.AttachPlaque(c, "vellum", { bg = c.bg, studSize = 2 })
  local hl = c:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints()
  hl:SetColorTexture(1, 0.95, 0.75, 0.25)
  c.icon = c:CreateTexture(nil, "ARTWORK")
  c.icon:SetSize(13, 13)
  c.icon:SetPoint("LEFT", 5, 0)
  c.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  c.text = T.Ink(c:CreateFontString(nil, "OVERLAY", T.font.label), "ink")
  c.text:SetJustifyH("LEFT")
  if c.text.SetWordWrap then c.text:SetWordWrap(false) end
  for k, v in pairs(ChipMixin) do c[k] = v end
  c:SetIcon(icon)
  c:SetText(text)
  c:SetActive(false)
  return c
end

-- An illuminated initial: a paragraph whose first letter stands large beside its first `lines` lines, the rest
-- running on under it at full width. A game font string can't wrap round a float, so this lays the paragraph out in
-- three: d.cap (the letter), d.lead (the lines beside it) and d.rest (under it).
--   local d = T.DropCap(parent, bodyFont)
--   d:SetParagraph(text, width, lines)     lays it out and sets d's size; call again for another text or width
--   d:SetInk(role)                         the body's ink (default "ink"); the initial is always inkAccent
-- Anchor d like any frame. For several paragraphs, one DropCap for the first and plain font strings after it.
local DropMixin = {}

function DropMixin:SetInk(role)
  self.ink = role or "ink"
  T.Ink(self.lead, self.ink)
  T.Ink(self.rest, self.ink)
  T.Ink(self.cap, "inkAccent")
end

local function lineHeight(fs)
  fs:SetWidth(2000)
  fs:SetText("Mg")
  return math.max(8, fs:GetStringHeight() or 12)
end

function DropMixin:SetParagraph(text, width, lines)
  lines = lines or 3
  width = math.max(120, width or 300)
  local first, tail = tostring(text or ""):match("^%s*([%z\1-\127\194-\244][\128-\191]*)(.*)$")
  if not first then
    self.cap:SetText(""); self.lead:SetText(""); self.rest:SetText("")
    self:SetSize(width, 1)
    return
  end
  self.cap:SetText(first)
  local capW = math.ceil(T.TextWidth(self.cap) or 24) + 2   -- (close up to the letter: no gap before the word, 11/4)
  local lh = lineHeight(self.lead)
  local room = lines * lh
  self.lead:SetWidth(math.max(60, width - capW))
  -- The rest of the first word follows the initial ("ryan" after its "G"); then the most whole words that fit
  -- beside it.
  local frag, after = tail:match("^(%S*)(.*)$")
  local words = {}
  for w in after:gmatch("%S+") do words[#words + 1] = w end
  local function head(n)
    if n < 1 then return frag end
    return frag .. (frag ~= "" and " " or "") .. table.concat(words, " ", 1, n)
  end
  local lo, hi = 0, #words
  while lo < hi do
    local mid = math.ceil((lo + hi) / 2)
    self.lead:SetText(head(mid))
    if (self.lead:GetStringHeight() or 0) <= room + 1 then lo = mid else hi = mid - 1 end
  end
  self.lead:SetText(head(lo))
  local leadH = self.lead:GetStringHeight() or lh
  local restText = lo < #words and table.concat(words, " ", lo + 1) or ""
  self.rest:SetWidth(width)
  self.rest:SetText(restText)
  local restH = restText ~= "" and (self.rest:GetStringHeight() or 0) or 0
  local topH = math.max(leadH, math.ceil(lh * 2.2))   -- never shorter than the initial
  self.lead:ClearAllPoints()
  self.lead:SetPoint("TOPLEFT", self, "TOPLEFT", capW, 0)
  self.cap:ClearAllPoints()
  self.cap:SetPoint("TOPLEFT", self, "TOPLEFT", 0, 6)
  self.rest:ClearAllPoints()
  self.rest:SetPoint("TOPLEFT", self, "TOPLEFT", 0, -topH)
  self:SetSize(width, topH + restH)
end

function T.DropCap(parent, bodyFont)
  local d = CreateFrame("Frame", nil, parent)
  d.cap = d:CreateFontString(nil, "OVERLAY", T.font.initial)
  d.lead = d:CreateFontString(nil, "OVERLAY", bodyFont or T.font.body)
  d.rest = d:CreateFontString(nil, "OVERLAY", bodyFont or T.font.body)
  for _, fs in ipairs({ d.lead, d.rest }) do
    fs:SetJustifyH("LEFT")
    fs:SetJustifyV("TOP")
    if fs.SetWordWrap then fs:SetWordWrap(true) end
  end
  d.cap:SetJustifyH("LEFT")
  for k, v in pairs(DropMixin) do d[k] = v end
  d:SetInk("ink")
  return d
end


-- The Listen + playlist pill (Design Lead, 11/3, option D; Mike: "the colors are a bit too much"): one round-ended
-- control, play on its left half and the playlist's list-plus on its right, under a thin edge with a divider between.
-- On paper it's drawn in the page's ink: no fill, a tan edge, oxblood signs. On stone: a dark fill, the gold rim, gold
-- signs. Under the mouse it washes faintly and its edge darkens; while its story plays its play half fills gilt with
-- an ink stop square and the playlist half stays (T.SetPill). h: 24 by a heading (56 wide), 18 on a row (44 wide): Mike,
-- 11/4, "a bit big". p.play and p.add are its buttons: the caller gives them OnClick, and their tooltips as
-- b.onEnter / b.onLeave (the pill keeps OnEnter for its hover). p.play.icon says "play" or "stop" as on T.RoundButton.
-- The edge is our own art (Media/Paper/Ring), cut in halves for the ends.
T.RING = T.PAPER_ART .. "Ring"

-- A card with round corners, as the pages and the pill have (Design Lead, 11/4: one card radius): a fill and a 1px
-- edge, each made of pieces that don't overlap (the corners are quarters of a disc and of our own ring,
-- Media/Paper/CardRing; the rest plain). Returns fill, edge: each with SetColor(role) and SetShown(on).
T.CARD_R = 8
local QUARTERS = { { "TOPLEFT", 0, 0.5, 0, 0.5 }, { "TOPRIGHT", 0.5, 1, 0, 0.5 }, { "BOTTOMLEFT", 0, 0.5, 0.5, 1 },
  { "BOTTOMRIGHT", 0.5, 1, 0.5, 1 } }
function T.RoundBox(frame)
  local r = T.CARD_R
  local disc = T.HasTexture(T.DISC) and T.DISC or nil
  local function group(layer, corner)
    local g = { parts = {} }
    local function piece(file)
      local t = frame:CreateTexture(nil, layer)
      if file then t:SetTexture(file) end
      t.file = file
      g.parts[#g.parts + 1] = t
      return t
    end
    for _, q in ipairs(QUARTERS) do
      local t = piece(corner)
      t:SetSize(r, r)
      t:SetPoint(q[1])
      if corner then t:SetTexCoord(q[2], q[3], q[4], q[5]) end
    end
    g.piece = piece
    function g:SetColor(role)
      local c = T.color[role] or role
      for _, t in ipairs(self.parts) do
        if t.file then t:SetVertexColor(rgba(c)) else t:SetColorTexture(rgba(c)) end
      end
    end
    function g:SetShown(on) for _, t in ipairs(self.parts) do t:SetShown(on and true or false) end end
    return g
  end
  local fill = group("BACKGROUND", disc)
  local mid = fill.piece()
  mid:SetPoint("TOPLEFT", r, 0); mid:SetPoint("BOTTOMRIGHT", -r, 0)
  local left, right = fill.piece(), fill.piece()
  left:SetPoint("TOPLEFT", 0, -r); left:SetPoint("BOTTOMLEFT", 0, r); left:SetWidth(r)
  right:SetPoint("TOPRIGHT", 0, -r); right:SetPoint("BOTTOMRIGHT", 0, r); right:SetWidth(r)
  local edge = group("BORDER", T.PAPER_ART .. "CardRing")
  local top, bottom, l, rr = edge.piece(), edge.piece(), edge.piece(), edge.piece()
  top:SetPoint("TOPLEFT", r, 0); top:SetPoint("TOPRIGHT", -r, 0); top:SetHeight(1)
  bottom:SetPoint("BOTTOMLEFT", r, 0); bottom:SetPoint("BOTTOMRIGHT", -r, 0); bottom:SetHeight(1)
  l:SetPoint("TOPLEFT", 0, -r); l:SetPoint("BOTTOMLEFT", 0, r); l:SetWidth(1)
  rr:SetPoint("TOPRIGHT", 0, -r); rr:SetPoint("BOTTOMRIGHT", 0, r); rr:SetWidth(1)
  return fill, edge
end

-- A close × on the book's page (Design Lead, 11/4): the pill's thin tan ring with an oxblood cross in it (our own art,
-- Media/Paper/Ring and Cross); under the mouse the ring turns oxblood over a faint wash. The game's red × stays on the
-- stone frame and the floating player. The caller gives it OnClick and its tooltip.
function T.InkClose(parent, size)
  size = size or 20
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(size, size)
  local function tex(layer, file, role, inset)
    local t = b:CreateTexture(nil, layer)
    t:SetPoint("TOPLEFT", inset or 0, -(inset or 0))
    t:SetPoint("BOTTOMRIGHT", -(inset or 0), inset or 0)
    t:SetTexture(file)
    t:SetVertexColor(rgba(T.color[role] or role))
    return t
  end
  local o = T.color.inkAccent
  b.ring = tex("BORDER", T.RING, "inkRim")
  b.cross = tex("ARTWORK", T.PAPER_ART .. "Cross", "inkAccent", math.floor(size * 0.27))
  tex("HIGHLIGHT", T.DISC, { o[1], o[2], o[3], 0.08 }, 1)
  tex("HIGHLIGHT", T.RING, "inkAccent")
  return b
end

local function pillTint(t, c, file)
  if file then t:SetVertexColor(rgba(c)) else t:SetColorTexture(rgba(c)) end
  t:Show()
end

local PILL_SIGN_CLASSIC = { [24] = 12, [18] = 10 }

local function setClassicPill(p, playing, canAdd, queued, canPlay, repeatMode)
  if playing ~= nil then p.playing = playing end
  if canAdd ~= nil then p.canAdd = canAdd end
  if queued ~= nil then p.queued = queued end
  if canPlay ~= nil then p.canPlay = canPlay end
  local h, r = p.h, p.h / 2
  local offer = p.offer and not p.playing
  local hasPlay = p.playing or p.canPlay ~= false or (offer and true or false)
  local hasAdd = p.canAdd and true or false
  local repOff = ns.RepeatControl and ns.RepeatControl.Layout(p, hasPlay and not offer, repeatMode) or 0
  local two = hasPlay and hasAdd
  local pillW = two and 2 * p.half or p.half
  local w = repOff + pillW
  p:SetSize(w, h); p.w = w
  p.play:ClearAllPoints(); p.play:SetPoint("TOPLEFT", repOff, 0); p.play:SetWidth(p.half); p.play:SetShown(hasPlay and not offer)
  p.get:ClearAllPoints(); p.get:SetPoint("TOPLEFT", repOff, 0); p.get:SetShown(offer and true or false)
  p.add:ClearAllPoints(); p.add:SetPoint("TOPRIGHT"); p.add:SetShown(hasAdd)
  p.play.icon = p.playing and "stop" or "play"
  local fl, fm, fr, el, em, er = p.fill[1], p.fill[2], p.fill[3], p.edge[1], p.edge[2], p.edge[3]
  for _, t in ipairs({ fl, el }) do t:ClearAllPoints(); t:SetPoint("TOPLEFT", repOff, 0); t:SetSize(r, h) end
  for _, t in ipairs({ fr, er }) do t:ClearAllPoints(); t:SetPoint("TOPRIGHT"); t:SetSize(r, h) end
  for _, t in ipairs({ fm, em }) do t:ClearAllPoints(); t:SetPoint("TOPLEFT", repOff + r, 0); t:SetPoint("BOTTOMRIGHT", -r, 0) end
  local run = pillW > h
  p.divider:ClearAllPoints(); p.divider:SetSize(1, math.floor(h * 0.47 + 0.5)); p.divider:SetPoint("CENTER", p, "LEFT", repOff + p.half, 0)
  local C = T.color
  local edge, fill, sign
  if p.stone then edge, fill, sign = p.hover and C.rimHover or C.rim, C.button, C.gold
  else local o = C.inkAccent; edge, sign, fill = p.hover and o or C.inkRim, o, p.hover and { o[1], o[2], o[3], 0.08 } or nil end
  for _, t in ipairs(p.fill) do if fill then pillTint(t, fill, t.file) else t:Hide() end end
  if not run then fm:Hide() end
  local ll, lm, lr = p.lit[1], p.lit[2], p.lit[3]
  for _, t in ipairs(p.lit) do t:Hide() end
  if p.playing then
    ll:ClearAllPoints(); ll:SetPoint("TOPLEFT", repOff, 0); ll:SetSize(r, h); pillTint(ll, C.newMark, ll.file)
    local reach = two and p.half or pillW - r
    if reach > r then lm:ClearAllPoints(); lm:SetPoint("TOPLEFT", repOff + r, 0); lm:SetSize(reach - r, h); pillTint(lm, C.newMark) end
    if not two then lr:ClearAllPoints(); lr:SetPoint("TOPRIGHT"); lr:SetSize(r, h); pillTint(lr, C.newMark, lr.file) end
  end
  for _, t in ipairs(p.edge) do pillTint(t, edge, t.file) end
  if not run then em:Hide() end
  if two then pillTint(p.divider, edge) else p.divider:Hide() end
  for _, t in ipairs(p.signs) do pillTint(t, sign, t.file) end
  if p.playing then pillTint(p.square, C.ink) end
  pillTint(p.getDim, sign, p.getDim.file)
  p.getDim:SetAlpha(p.hover and 0.85 or 0.55)
  pillTint(p.getBack, C.ink, p.getBack.file)
  p.arrow:ClearAllPoints()
  p.arrow:SetPoint("CENTER", p.play, "CENTER", p.arrow.file and 1 or 0, 0)
  p.square:ClearAllPoints()
  p.square:SetPoint("CENTER", p.play, "CENTER")
  p.arrow:SetShown(not p.playing)
  p.square:SetShown(p.playing)
  p.upright:SetShown(not p.queued)
  p.list[4]:SetShown(not p.queued)
  p.tick:SetShown(p.queued and true or false)
end

local function createClassicPill(parent, h, stone)
  local p = CreateFrame("Frame", nil, parent)
  p.h, p.half, p.stone, p._classicPill = h, h >= 24 and 28 or 22, stone and true or false, true
  p:SetSize(2 * p.half, h)
  if ns.RepeatControl then ns.RepeatControl.Attach(p, h >= 24 and 24 or 20, true) end
  local disc = T.HasTexture(T.DISC) and T.DISC or nil
  local function piece(layer, sub, file, left, right)
    local t = p:CreateTexture(nil, layer, nil, sub)
    if file then t:SetTexture(file); t:SetTexCoord(left, right, 0, 1) end
    t.file = file
    return t
  end
  p.fill = { piece("BACKGROUND", 0, disc, 0, 0.5), piece("BACKGROUND", 0), piece("BACKGROUND", 0, disc, 0.5, 1) }
  p.lit = { piece("BACKGROUND", 1, disc, 0, 0.5), piece("BACKGROUND", 1), piece("BACKGROUND", 1, disc, 0.5, 1) }
  p.edge = { piece("BORDER", 0, T.RING, 0, 0.5), piece("BORDER", 0, T.RING, 0.48, 0.52), piece("BORDER", 0, T.RING, 0.5, 1) }
  p.divider = piece("BORDER", 1)
  local function half()
    local b = CreateFrame("Button", nil, p)
    b:SetSize(p.half, h)
    b:SetScript("OnEnter", function(self) p.hover = true; T.SetPill(p); if self.onEnter then self.onEnter(self) end end)
    b:SetScript("OnLeave", function(self) p.hover = false; T.SetPill(p); if self.onLeave then self.onLeave(self) end end)
    return b
  end
  local s = PILL_SIGN_CLASSIC[h] or math.floor(h * 0.47)
  p.play = half()
  local arrow = p.play:CreateTexture(nil, "ARTWORK")
  arrow:SetSize(s, s)
  if T.HasTexture(T.ARROW) then
    arrow:SetTexture(T.ARROW)
    if arrow.SetDesaturated then arrow:SetDesaturated(true) end
    arrow.file = T.ARROW
  else
    arrow:SetSize(s * 0.6, s * 0.6)
  end
  local square = p.play:CreateTexture(nil, "ARTWORK")
  square:SetSize(math.floor(s * 0.6), math.floor(s * 0.6))
  p.arrow, p.square = arrow, square
  p.add = half()
  local u = s / 14
  local function bar(w, bh, x, y)
    local t = p.add:CreateTexture(nil, "ARTWORK")
    t:SetSize(w * u, bh * u)
    t:SetPoint("TOPLEFT", p.add, "CENTER", (x - 7) * u, (7 - y) * u)
    return t
  end
  p.list = { bar(7, 1.6, 1.2, 2.2), bar(7, 1.6, 1.2, 6.2), bar(4, 1.6, 1.2, 10.2), bar(5, 1.6, 7.7, 9.7) }
  p.upright = bar(1.6, 5, 10.2, 7.2)
  p.plusH, p.plusV = p.list[4], p.upright
  p.tick = bar(6.4, 6.4, 7.6, 6.6)
  p.tick:SetTexture(T.PAPER_ART .. "Tick")
  p.tick.file = true
  p.signs = { arrow, square, p.upright, p.tick, unpack(p.list) }
  local get = CreateFrame("Button", nil, p)
  get:SetSize(p.half, h)
  get:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  get:SetScript("OnEnter", function(self) p.hover = true; T.SetPill(p); ns.VoiceOffer.Tip(self, p.offer) end)
  get:SetScript("OnLeave", function() p.hover = false; T.SetPill(p); GameTooltip:Hide() end)
  get:SetScript("OnClick", function(_, button) ns.VoiceOffer.Click(button) end)
  local dim = get:CreateTexture(nil, "ARTWORK")
  dim:SetSize(arrow:GetWidth(), arrow:GetHeight())
  dim:SetPoint("CENTER", -2, 1)
  local small = math.max(10, math.floor(s * 0.85))
  local down = get:CreateTexture(nil, "OVERLAY")
  down:SetSize(small, small)
  down:SetPoint("BOTTOMRIGHT", 0, 0)
  down:SetTexture("Interface\\Buttons\\Arrow-Down-Up")
  local back = get:CreateTexture(nil, "ARTWORK", nil, 1)
  back:SetSize(small, small)
  back:SetPoint("CENTER", down, "CENTER", 0, 4)
  if disc then back:SetTexture(disc); back.file = true end
  p.getBack = back
  if arrow.file then
    dim:SetTexture(T.ARROW)
    if dim.SetDesaturated then dim:SetDesaturated(true) end
    dim.file = true
  end
  p.get, p.getDim, p.getDown = get, dim, down
  T.SetPill(p, false, true, false)
  return p
end

-- Two stud-free B1 beveled mini-plaques separated by a 2px gap (LOR-1918 18C):
--   Row size (h <= 20):     22x20 Play/Stop ("primary") + 2px + 20x20 Queue ("vellum" / "dark") -> 44px
--   Heading size (h >= 24): 26x24 Play/Stop ("primary") + 2px + 24x24 Queue ("vellum" / "dark") -> 52px
function T.Pill(parent, h, stone)
  if classicButtons() then return createClassicPill(parent, h, stone) end
  local p = CreateFrame("Frame", nil, parent)
  local heading = h >= 24
  local ph = heading and 24 or 20
  local playW = heading and 26 or 22
  local addW = heading and 24 or 20
  local gap = 2
  p.h, p.half, p.stone = ph, playW, stone and true or false
  p.playW, p.addW, p.gap = playW, addW, gap
  p:SetSize(playW + gap + addW, ph)
  if ns.RepeatControl then ns.RepeatControl.Attach(p, addW, false) end
  local disc = T.HasTexture(T.DISC) and T.DISC or nil

  local function miniPlaque(w, style, hlColor)
    local b = CreateFrame("Button", nil, p)
    b:SetSize(w, ph)
    T.AttachPlaque(b, style)
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetPoint("TOPLEFT", 2, -2)
    hl:SetPoint("BOTTOMRIGHT", -2, 2)
    hl:SetColorTexture(rgba(hlColor))
    if b.SetHighlightTexture then b:SetHighlightTexture(hl) end
    return b
  end

  local function wireHover(b)
    b:SetScript("OnEnter", function(self) p.hover = true; T.SetPill(p); if self.onEnter then self.onEnter(self) end end)
    b:SetScript("OnLeave", function(self) p.hover = false; T.SetPill(p); if self.onLeave then self.onLeave(self) end end)
  end

  local queueStyle = p.stone and "dark" or "vellum"
  local playHl = { 1.0, 0.92, 0.72, 0.18 }
  local queueHl = p.stone and { 1.0, 0.88, 0.50, 0.14 } or { 1.0, 0.96, 0.82, 0.25 }

  -- Play/Stop crimson mini-plaque: centered gold/cream arrow (+1px optical) swapping to Stop square.
  p.play = miniPlaque(playW, "primary", playHl)
  wireHover(p.play)
  local arrowSize = heading and 11 or 10
  local arrow = p.play:CreateTexture(nil, "OVERLAY")
  arrow:SetSize(arrowSize, arrowSize)
  if T.HasTexture(T.ARROW) then
    arrow:SetTexture(T.ARROW)
    if arrow.SetDesaturated then arrow:SetDesaturated(true) end
    arrow.file = T.ARROW
  else
    arrow:SetSize(heading and 7 or 6, heading and 7 or 6)
  end
  local stopSize = heading and 8 or 7
  local square = p.play:CreateTexture(nil, "OVERLAY")
  square:SetSize(stopSize, stopSize)
  p.arrow, p.square = arrow, square

  -- Queue mini-plaque: crisp crossed '+' bars swapping to Tick.tga when queued.
  p.add = miniPlaque(addW, queueStyle, queueHl)
  wireHover(p.add)
  local arm = heading and 11 or 9
  local plusH = p.add:CreateTexture(nil, "OVERLAY")
  plusH:SetSize(arm, 2)
  plusH:SetPoint("CENTER", 0, 0)
  local plusV = p.add:CreateTexture(nil, "OVERLAY")
  plusV:SetSize(2, arm)
  plusV:SetPoint("CENTER", 0, 0)
  p.plusH, p.plusV = plusH, plusV
  local tickSize = heading and 12 or 10
  p.tick = p.add:CreateTexture(nil, "OVERLAY")
  p.tick:SetSize(tickSize, tickSize)
  p.tick:SetPoint("CENTER", 0, 0)
  p.tick:SetTexture(T.PAPER_ART .. "Tick")
  p.tick.file = true

  -- Quiet download offer button (VoiceOffer.lua, T.SetPillOffer): dimmed play arrow with gold download indicator.
  local get = miniPlaque(playW, queueStyle, queueHl)
  get:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  get:SetScript("OnEnter", function(self) p.hover = true; T.SetPill(p); ns.VoiceOffer.Tip(self, p.offer) end)
  get:SetScript("OnLeave", function() p.hover = false; T.SetPill(p); GameTooltip:Hide() end)
  get:SetScript("OnClick", function(_, button) ns.VoiceOffer.Click(button) end)
  local dim = get:CreateTexture(nil, "OVERLAY")
  dim:SetSize(arrow:GetWidth(), arrow:GetHeight())
  dim:SetPoint("CENTER", -2, 1)
  local small = math.max(10, math.floor((heading and 12 or 10) * 0.85))
  local down = get:CreateTexture(nil, "OVERLAY", nil, 2)
  down:SetSize(small, small)
  down:SetPoint("BOTTOMRIGHT", -1, 1)
  down:SetTexture("Interface\\Buttons\\Arrow-Down-Up")
  local back = get:CreateTexture(nil, "OVERLAY", nil, 1)
  back:SetSize(small, small)
  back:SetPoint("CENTER", down, "CENTER", 0, 4)
  if disc then back:SetTexture(disc); back.file = true end
  p.getBack = back
  if arrow.file then
    dim:SetTexture(T.ARROW)
    if dim.SetDesaturated then dim:SetDesaturated(true) end
    dim.file = true
  end
  p.get, p.getDim, p.getDown = get, dim, down
  T.SetPill(p, false, true, false)
  return p
end

-- Shows a pill's play half as the quiet download button (kind: "quest" or "story"), or as itself (nil). Call T.SetPill
-- after, as a state change does; a pill that's playing is never offered.
function T.SetPillOffer(p, kind)
  p.offer = kind
end

-- Sets a pill's state (any argument left out keeps what it was): playing, canAdd (the + is there at all), queued
-- (the + is a tick) and canPlay (the play half is there; a row that can only be queued has none), then lays it out and
-- colours it.
function T.SetPill(p, playing, canAdd, queued, canPlay, repeatMode)
  if p._classicPill or classicButtons() then return setClassicPill(p, playing, canAdd, queued, canPlay, repeatMode) end
  if playing ~= nil then p.playing = playing end
  if canAdd ~= nil then p.canAdd = canAdd end
  if queued ~= nil then p.queued = queued end
  if canPlay ~= nil then p.canPlay = canPlay end
  local offer = p.offer and not p.playing
  local hasPlay = (p.playing or p.canPlay ~= false or offer) and true or false
  local hasAdd = p.canAdd and true or false
  local repOff = ns.RepeatControl and ns.RepeatControl.Layout(p, hasPlay and not offer, repeatMode) or 0
  local two = hasPlay and hasAdd
  local w = repOff + (two and (p.playW + p.gap + p.addW) or (hasAdd and not hasPlay and p.addW) or p.playW)
  p:SetSize(w, p.h); p.w = w
  p.play:ClearAllPoints(); p.play:SetPoint("TOPLEFT", repOff, 0); p.play:SetSize(p.playW, p.h); p.play:SetShown(hasPlay and not offer)
  p.get:ClearAllPoints(); p.get:SetPoint("TOPLEFT", repOff, 0); p.get:SetSize(p.playW, p.h); p.get:SetShown(offer and true or false)
  p.add:ClearAllPoints(); p.add:SetPoint(two and "TOPRIGHT" or "TOPLEFT", two and 0 or repOff, 0); p.add:SetSize(p.addW, p.h); p.add:SetShown(hasAdd)
  p.play.icon = p.playing and "stop" or "play"

  local C = T.color
  local playGlyph = C.goldPlaque
  local addGlyph = p.stone and C.goldPlaque or C.inkAccent
  local dimSign = p.stone and C.gold or C.inkAccent
  pillTint(p.arrow, playGlyph, p.arrow.file)
  pillTint(p.square, playGlyph)
  pillTint(p.plusH, addGlyph)
  pillTint(p.plusV, addGlyph)
  pillTint(p.tick, addGlyph, p.tick.file)
  pillTint(p.getDim, dimSign, p.getDim.file)
  p.getDim:SetAlpha(p.hover and 0.85 or 0.55)
  pillTint(p.getBack, C.ink, p.getBack.file)

  p.arrow:ClearAllPoints()
  p.arrow:SetPoint("CENTER", p.play, "CENTER", p.arrow.file and 1 or 0, 0)
  p.square:ClearAllPoints()
  p.square:SetPoint("CENTER", p.play, "CENTER", 0, 0)
  p.arrow:SetShown(not p.playing)
  p.square:SetShown(p.playing)
  p.plusH:SetShown(not p.queued)
  p.plusV:SetShown(not p.queued)
  p.tick:SetShown(p.queued and true or false)
end
