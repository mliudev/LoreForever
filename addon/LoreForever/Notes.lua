-- The newest version's notes, for the What's new card (WhatsNew.lua). Written by scripts/changelog.py addon
-- from CHANGELOG.md at each release: edit that, not this.

local _, ns = ...
ns.Notes = {
  version = "1.41.0",
  released = "2026-12-21",
  items = {
    { "Upgraded Dwarf Male voices", "replaced all four Dwarf Male voices with new performances across 2,160 quest-giver, greeting, gossip, and book lines.", "Upgraded Dwarf Male voices:" },
    { "New Dryad voice", "added a dedicated female Dryad voice (81 lines) and matched Dryad NPCs so forest guardians speak in their own voice.", "New Dryad voice:" },
    { "", "Corrected lore in 9 entries.", "" },
    { "Matched NPC greeting voices", "NPCs whose model differs in gender or race from their mapped voice set (such as female Mountaineers and Winter Revelers) now play a voice that matches who you see instead of the wrong one.", "Matched NPC greeting voices:" },
    { "Smoother minimap pins", "your active pin now moves smoothly every frame on the minimap instead of stepping at 5 updates a second.", "Smoother minimap pins:" },
    { "Uninterrupted gossip narration", "gossip now finishes naturally when you close the window or open an unvoiced quest, and yields cleanly when a recorded quest voice or another NPC starts speaking.", "Uninterrupted gossip narration:" },
    { "Hidden Share button on voiced gossip", "gossip lines Lore Forever already has recorded no longer show the Share this text icon.", "Hidden Share button on voiced gossip:" },
  },
}
