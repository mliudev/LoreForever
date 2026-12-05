-- The newest version's notes, for the What's new card (WhatsNew.lua). Written by scripts/changelog.py addon
-- from CHANGELOG.md at each release: edit that, not this.

local _, ns = ...
ns.Notes = {
  version = "1.27.0",
  released = "2026-12-05",
  items = {
    { "Faster companion sync", "moved live bag, gear, quest, and talent sync to passive background updates, eliminating voice-button delay and keeping bag updates current.", "Faster companion sync:" },
    { "Live dungeon party tracking", "added real-time party position and instance tracking for in-dungeon map views.", "Live dungeon party tracking:" },
    { "Polish font & translation support", "bundled Polish/Latin-Extended Alegreya fonts and expanded Polish, Italian, Simplified Chinese, German, Portuguese, French, and Spanish translations.", "Polish font & translation support:" },
    { "New Orc voices & community lore", "added new Orc quest-giver narration voices and 64 new community-contributed lore entries (108 lines).", "New Orc voices & community lore:" },
    { "", "Corrected lore in 19 entries.", "" },
  },
}
