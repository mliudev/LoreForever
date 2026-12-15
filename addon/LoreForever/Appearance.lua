-- Single source of truth for visual appearance settings and boot snapshot (LOR-1936).
-- Controls button style ("tome" | "classic"), parchment/card style ("tome" | "classic"),
-- and optional GPU SLUG vector font rendering (off by default for sharpest 1080p bitmap text).
-- Pure read accessors never mutate LoreForeverDB.

local _, ns = ...
local Appearance = {}
ns.Appearance = Appearance

Appearance.DEFAULTS = {
  preset = "tome",     -- "tome" | "classic" | "custom"
  buttons = "tome",    -- "tome" | "classic"
  parchment = "tome",  -- "tome" | "classic"
  vectorText = false,  -- false (default: "" / "OUTLINE" bitmap) | true ("SLUG" / "OUTLINE, SLUG")
}

local boot

local function derivePreset(buttons, parchment, vectorText)
  if buttons == "tome" and parchment == "tome" and not vectorText then
    return "tome"
  end
  if buttons == "classic" and parchment == "classic" and not vectorText then
    return "classic"
  end
  return "custom"
end

local function normalize(raw, forceDerive)
  local t = type(raw) == "table" and raw or {}
  local buttons = t.buttons == "classic" and "classic" or "tome"
  local parchment = t.parchment == "classic" and "classic" or "tome"
  local vectorText = t.vectorText == true
  local preset = (not forceDerive and t.preset == "custom") and "custom" or derivePreset(buttons, parchment, vectorText)
  return {
    preset = preset,
    buttons = buttons,
    parchment = parchment,
    vectorText = vectorText,
  }
end

local function savedAppearance()
  if type(LoreForeverDB) ~= "table" then return nil end
  if type(LoreForeverDB.settings) ~= "table" then return nil end
  return LoreForeverDB.settings.appearance
end

local function ensureStore()
  LoreForeverDB = type(LoreForeverDB) == "table" and LoreForeverDB or {}
  LoreForeverDB.settings = type(LoreForeverDB.settings) == "table" and LoreForeverDB.settings or {}
  local norm = normalize(LoreForeverDB.settings.appearance, false)
  LoreForeverDB.settings.appearance = norm
  return norm
end

local function applyFonts()
  if ns.Theme and ns.Theme.ApplyFontFlags then
    ns.Theme.ApplyFontFlags()
  end
end

function Appearance.Init(settings)
  if type(settings) ~= "table" then return end
  local norm = normalize(settings.appearance, true)
  settings.appearance = norm
  boot = { buttons = norm.buttons, parchment = norm.parchment }
  applyFonts()
end

function Appearance.Get()
  return normalize(savedAppearance(), false)
end

function Appearance.VectorText()
  local raw = savedAppearance()
  return type(raw) == "table" and raw.vectorText == true or false
end

function Appearance.ClassicButtons()
  return ((boot and boot.buttons) or Appearance.Get().buttons) == "classic"
end

function Appearance.ClassicParchment()
  return ((boot and boot.parchment) or Appearance.Get().parchment) == "classic"
end

function Appearance.NeedsReload()
  if not boot then return false end
  local cur = Appearance.Get()
  return cur.buttons ~= boot.buttons or cur.parchment ~= boot.parchment
end

function Appearance.SetPreset(preset)
  local store = ensureStore()
  if preset == "tome" then
    store.preset = "tome"
    store.buttons = "tome"
    store.parchment = "tome"
    store.vectorText = false
    applyFonts()
  elseif preset == "classic" then
    store.preset = "classic"
    store.buttons = "classic"
    store.parchment = "classic"
    store.vectorText = false
    applyFonts()
  elseif preset == "custom" then
    store.preset = "custom"
    applyFonts()
  end
  return Appearance.Get()
end

function Appearance.SetPart(field, value)
  local store = ensureStore()
  if field == "buttons" or field == "parchment" then
    if value ~= "tome" and value ~= "classic" then return Appearance.Get() end
    store[field] = value
  elseif field == "vectorText" then
    store.vectorText = value == true
  else
    return Appearance.Get()
  end
  store.preset = derivePreset(store.buttons, store.parchment, store.vectorText)
  if field == "vectorText" then
    applyFonts()
  end
  return Appearance.Get()
end
