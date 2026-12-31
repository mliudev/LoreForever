#!/usr/bin/env python3
"""Single source of truth for Lore Forever build inputs, pack lists, and release boundaries.

Public-safe module: synced to the public repository by scripts/publish-public.sh, so it must
never reference internal hosts, private URLs, tokens, or secrets.
"""
from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

CORE_ADDON = "LoreForever"

CORE_PACKS: tuple[str, ...] = (
    "LoreForever_Voice_Default",
    "LoreForever_Voice_Default_Alliance",
    "LoreForever_Voice_Default_Horde",
    "LoreForever_Voice_QuestGivers_Start",
)

RELEASE_PACKS: tuple[str, ...] = (
    "LoreForever_Lang_deDE",
    "LoreForever_Lang_esES",
    "LoreForever_Lang_frFR",
    "LoreForever_Lang_ptBR",
    "LoreForever_Lang_ruRU",
    "LoreForever_Lang_ukUA",
    "LoreForever_Lang_itIT",
    "LoreForever_Lang_zhCN",
    "LoreForever_Lang_roRO",
    "LoreForever_Lang_svSE",
    "LoreForever_Lang_plPL",
    "LoreForever_Lang_koKR",
    "LoreForever_Voice_Default_ukUA",
    "LoreForever_Voice_Default_Quests",
    "LoreForever_Voice_Female",
    "LoreForever_Voice_Female_Alliance",
    "LoreForever_Voice_Female_Horde",
    "LoreForever_Voice_Female_Quests",
    "LoreForever_Voice_QuestGivers",
    "LoreForever_Voice_QuestGivers2",
    "LoreForever_Voice_QuestGivers3",
    "LoreForever_Voice_QuestGivers4",
    "LoreForever_Voice_Default_Quests2",
    "LoreForever_Voice_Default_Quests3",
    "LoreForever_Voice_Default_Quests4",
    "LoreForever_Voice_Female_Quests2",
    "LoreForever_Voice_Female_Quests3",
    "LoreForever_Voice_Female_Quests4",
    "LoreForever_Voice_Default_MorePlaces",
    "LoreForever_Voice_Default_MorePeople",
    "LoreForever_Voice_Female_MorePlaces",
    "LoreForever_Voice_Female_MorePeople",
    "LoreForever_Voice_Default_MoreItems",
    "LoreForever_Voice_Female_MoreItems",
    "LoreForever_Voice_Default_MoreQuests0",
    "LoreForever_Voice_Female_MoreQuests0",
    "LoreForever_Voice_Default_MoreQuests1",
    "LoreForever_Voice_Female_MoreQuests1",
    "LoreForever_Voice_Default_MoreQuests2",
    "LoreForever_Voice_Female_MoreQuests2",
    "LoreForever_Voice_Default_MoreQuests3",
    "LoreForever_Voice_Female_MoreQuests3",
    "LoreForever_Voice_Original",
    "LoreForever_Voice_Original_Alliance",
    "LoreForever_Voice_Original_Horde",
    "LoreForever_Voice_Original_MorePlaces",
    "LoreForever_Voice_Original_MorePeople",
    "LoreForever_Voice_Original_Quests",
    "LoreForever_Voice_Default_deDE",
    "LoreForever_Voice_Female_deDE",
    "LoreForever_Voice_Default_esES",
    "LoreForever_Voice_Female_esES",
    "LoreForever_Voice_Default_MorePeople_deDE",
    "LoreForever_Voice_Female_MorePeople_deDE",
    "LoreForever_Voice_Default_MoreItems_deDE",
    "LoreForever_Voice_Female_MoreItems_deDE",
    "LoreForever_Voice_Default_MoreQuests1_deDE",
    "LoreForever_Voice_Female_MoreQuests1_deDE",
    "LoreForever_Voice_Default_MoreQuests2_deDE",
    "LoreForever_Voice_Female_MoreQuests2_deDE",
    "LoreForever_Voice_Default_MoreQuests3_deDE",
    "LoreForever_Voice_Female_MoreQuests3_deDE",
    "LoreForever_Voice_Default_MorePeople_esES",
    "LoreForever_Voice_Female_MorePeople_esES",
    "LoreForever_Voice_Default_MoreItems_esES",
    "LoreForever_Voice_Female_MoreItems_esES",
    "LoreForever_Voice_Default_MoreQuests1_esES",
    "LoreForever_Voice_Female_MoreQuests1_esES",
    "LoreForever_Voice_Default_MoreQuests2_esES",
    "LoreForever_Voice_Female_MoreQuests2_esES",
    "LoreForever_Voice_Default_MoreQuests3_esES",
    "LoreForever_Voice_Female_MoreQuests3_esES",
    "LoreForever_Voice_Default_MorePeople_ptBR",
    "LoreForever_Voice_Female_MorePeople_ptBR",
    "LoreForever_Voice_Default_ptBR",
    "LoreForever_Voice_Female_ptBR",
    "LoreForever_Voice_Default_MoreItems_ptBR",
    "LoreForever_Voice_Female_MoreItems_ptBR",
    "LoreForever_Voice_Default_MoreQuests1_ptBR",
    "LoreForever_Voice_Female_MoreQuests1_ptBR",
    "LoreForever_Voice_Default_MoreQuests2_ptBR",
    "LoreForever_Voice_Female_MoreQuests2_ptBR",
    "LoreForever_Voice_Default_MoreQuests3_ptBR",
    "LoreForever_Voice_Female_MoreQuests3_ptBR",
    "LoreForever_Voice_Default_MorePeople_frFR",
    "LoreForever_Voice_Female_MorePeople_frFR",
    "LoreForever_Voice_Default_frFR",
    "LoreForever_Voice_Female_frFR",
    "LoreForever_Voice_Default_MoreItems_frFR",
    "LoreForever_Voice_Female_MoreItems_frFR",
    "LoreForever_Voice_Default_MoreQuests1_frFR",
    "LoreForever_Voice_Female_MoreQuests1_frFR",
    "LoreForever_Voice_Default_MoreQuests2_frFR",
    "LoreForever_Voice_Female_MoreQuests2_frFR",
    "LoreForever_Voice_Default_MoreQuests3_frFR",
    "LoreForever_Voice_Female_MoreQuests3_frFR",
    "LoreForever_Voice_Default_itIT",
    "LoreForever_Voice_Female_itIT",
    "LoreForever_Voice_Default_MorePeople_itIT",
    "LoreForever_Voice_Female_MorePeople_itIT",
    "LoreForever_Voice_Default_MoreItems_itIT",
    "LoreForever_Voice_Female_MoreItems_itIT",
    "LoreForever_Voice_Default_MoreQuests1_itIT",
    "LoreForever_Voice_Female_MoreQuests1_itIT",
    "LoreForever_Voice_Default_MoreQuests2_itIT",
    "LoreForever_Voice_Female_MoreQuests2_itIT",
    "LoreForever_Voice_Default_MoreQuests3_itIT",
    "LoreForever_Voice_Female_MoreQuests3_itIT",
    "LoreForever_Voice_Default_zhCN",
    "LoreForever_Voice_Female_zhCN",
    "LoreForever_Voice_Default_MorePeople_zhCN",
    "LoreForever_Voice_Female_MorePeople_zhCN",
    "LoreForever_Voice_Default_MoreItems_zhCN",
    "LoreForever_Voice_Female_MoreItems_zhCN",
    "LoreForever_Voice_Default_MoreQuests1_zhCN",
    "LoreForever_Voice_Female_MoreQuests1_zhCN",
    "LoreForever_Voice_Default_MoreQuests2_zhCN",
    "LoreForever_Voice_Female_MoreQuests2_zhCN",
    "LoreForever_Voice_Default_MoreQuests3_zhCN",
    "LoreForever_Voice_Female_MoreQuests3_zhCN",
    "LoreForever_Voice_Default_koKR",
    "LoreForever_Voice_Female_koKR",
    "LoreForever_Voice_Default_MorePeople_koKR",
    "LoreForever_Voice_Female_MorePeople_koKR",
    "LoreForever_Voice_Default_MoreItems_koKR",
    "LoreForever_Voice_Female_MoreItems_koKR",
    "LoreForever_Voice_Default_MoreQuests1_koKR",
    "LoreForever_Voice_Female_MoreQuests1_koKR",
    "LoreForever_Voice_Default_MoreQuests2_koKR",
    "LoreForever_Voice_Female_MoreQuests2_koKR",
    "LoreForever_Voice_Default_MoreQuests3_koKR",
    "LoreForever_Voice_Female_MoreQuests3_koKR",
    "LoreForever_Voice_Default_esMX",
    "LoreForever_Voice_Female_esMX",
    "LoreForever_Voice_Default_MorePeople_esMX",
    "LoreForever_Voice_Female_MorePeople_esMX",
    "LoreForever_Voice_Default_MoreItems_esMX",
    "LoreForever_Voice_Female_MoreItems_esMX",
    "LoreForever_Voice_Default_MoreQuests1_esMX",
    "LoreForever_Voice_Female_MoreQuests1_esMX",
    "LoreForever_Voice_Default_MoreQuests2_esMX",
    "LoreForever_Voice_Female_MoreQuests2_esMX",
    "LoreForever_Voice_Default_MoreQuests3_esMX",
    "LoreForever_Voice_Female_MoreQuests3_esMX",
    "LoreForever_Voice_Default_zhTW",
    "LoreForever_Voice_Female_zhTW",
    "LoreForever_Voice_Default_MorePeople_zhTW",
    "LoreForever_Voice_Female_MorePeople_zhTW",
    "LoreForever_Voice_Default_MoreItems_zhTW",
    "LoreForever_Voice_Female_MoreItems_zhTW",
    "LoreForever_Voice_Default_MoreQuests1_zhTW",
    "LoreForever_Voice_Female_MoreQuests1_zhTW",
    "LoreForever_Voice_Default_MoreQuests2_zhTW",
    "LoreForever_Voice_Female_MoreQuests2_zhTW",
    "LoreForever_Voice_Default_MoreQuests3_zhTW",
    "LoreForever_Voice_Female_MoreQuests3_zhTW",
    "LoreForever_Voice_Default_ruRU",
    "LoreForever_Voice_Female_ruRU",
    "LoreForever_Voice_Default_MorePeople_ruRU",
    "LoreForever_Voice_Female_MorePeople_ruRU",
    "LoreForever_Voice_Default_MoreItems_ruRU",
    "LoreForever_Voice_Female_MoreItems_ruRU",
    "LoreForever_Voice_Default_MoreQuests1_ruRU",
    "LoreForever_Voice_Female_MoreQuests1_ruRU",
    "LoreForever_Voice_Default_MoreQuests2_ruRU",
    "LoreForever_Voice_Female_MoreQuests2_ruRU",
    "LoreForever_Voice_Default_MoreQuests3_ruRU",
    "LoreForever_Voice_Female_MoreQuests3_ruRU",
    "LoreForever_Voice_Default_Quests_deDE",
    "LoreForever_Voice_Female_Quests_deDE",
    "LoreForever_Voice_Default_Quests_esES",
    "LoreForever_Voice_Female_Quests_esES",
    "LoreForever_Voice_Default_Quests_frFR",
    "LoreForever_Voice_Female_Quests_frFR",
    "LoreForever_Voice_Default_Quests_ptBR",
    "LoreForever_Voice_Female_Quests_ptBR",
    "LoreForever_Voice_Default_Quests2_deDE",
    "LoreForever_Voice_Female_Quests2_deDE",
    "LoreForever_Voice_Default_Quests3_deDE",
    "LoreForever_Voice_Female_Quests3_deDE",
    "LoreForever_Voice_Default_Quests4_deDE",
    "LoreForever_Voice_Female_Quests4_deDE",
    "LoreForever_Voice_Default_Quests2_esES",
    "LoreForever_Voice_Female_Quests2_esES",
    "LoreForever_Voice_Default_Quests3_esES",
    "LoreForever_Voice_Female_Quests3_esES",
    "LoreForever_Voice_Default_Quests4_esES",
    "LoreForever_Voice_Female_Quests4_esES",
    "LoreForever_Voice_Default_Quests2_frFR",
    "LoreForever_Voice_Female_Quests2_frFR",
    "LoreForever_Voice_Default_Quests3_frFR",
    "LoreForever_Voice_Female_Quests3_frFR",
    "LoreForever_Voice_Default_Quests4_frFR",
    "LoreForever_Voice_Female_Quests4_frFR",
    "LoreForever_Voice_Default_Quests_esMX",
    "LoreForever_Voice_Female_Quests_esMX",
    "LoreForever_Voice_Default_Quests2_esMX",
    "LoreForever_Voice_Female_Quests2_esMX",
    "LoreForever_Voice_Default_Quests3_esMX",
    "LoreForever_Voice_Female_Quests3_esMX",
    "LoreForever_Voice_Default_Quests4_esMX",
    "LoreForever_Voice_Female_Quests4_esMX",
    "LoreForever_Voice_Default_Quests_zhCN",
    "LoreForever_Voice_Female_Quests_zhCN",
    "LoreForever_Voice_Default_Quests2_zhCN",
    "LoreForever_Voice_Female_Quests2_zhCN",
    "LoreForever_Voice_Default_Quests3_zhCN",
    "LoreForever_Voice_Female_Quests3_zhCN",
    "LoreForever_Voice_Default_Quests4_zhCN",
    "LoreForever_Voice_Female_Quests4_zhCN",
    "LoreForever_Voice_Default_Quests2_ptBR",
    "LoreForever_Voice_Female_Quests2_ptBR",
    "LoreForever_Voice_Default_Quests3_ptBR",
    "LoreForever_Voice_Female_Quests3_ptBR",
    "LoreForever_Voice_Default_Quests4_ptBR",
    "LoreForever_Voice_Female_Quests4_ptBR",
    "LoreForever_Voice_Default_Quests_koKR",
    "LoreForever_Voice_Female_Quests_koKR",
    "LoreForever_Voice_Default_Quests2_koKR",
    "LoreForever_Voice_Female_Quests2_koKR",
    "LoreForever_Voice_Default_Quests3_koKR",
    "LoreForever_Voice_Female_Quests3_koKR",
    "LoreForever_Voice_Default_Quests4_koKR",
    "LoreForever_Voice_Female_Quests4_koKR",
    "LoreForever_Voice_Default_Quests_zhTW",
    "LoreForever_Voice_Female_Quests_zhTW",
    "LoreForever_Voice_Default_Quests2_zhTW",
    "LoreForever_Voice_Female_Quests2_zhTW",
    "LoreForever_Voice_Default_Quests3_zhTW",
    "LoreForever_Voice_Female_Quests3_zhTW",
    "LoreForever_Voice_Default_Quests4_zhTW",
    "LoreForever_Voice_Female_Quests4_zhTW",
    "LoreForever_Voice_Default_Quests_ruRU",
    "LoreForever_Voice_Female_Quests_ruRU",
    "LoreForever_Voice_Default_Quests2_ruRU",
    "LoreForever_Voice_Female_Quests2_ruRU",
    "LoreForever_Voice_Default_Quests3_ruRU",
    "LoreForever_Voice_Female_Quests3_ruRU",
    "LoreForever_Voice_Default_Quests4_ruRU",
    "LoreForever_Voice_Female_Quests4_ruRU",
    "LoreForever_Voice_Default_Gossip_deDE",
    "LoreForever_Voice_Female_Gossip_deDE",
    "LoreForever_Voice_Default_Books_deDE",
    "LoreForever_Voice_Female_Books_deDE",
    "LoreForever_Voice_Default_Gossip_frFR",
    "LoreForever_Voice_Female_Gossip_frFR",
    "LoreForever_Voice_Default_Books_frFR",
    "LoreForever_Voice_Female_Books_frFR",
    "LoreForever_Voice_Default_Gossip_esES",
    "LoreForever_Voice_Female_Gossip_esES",
    "LoreForever_Voice_Default_Books_esES",
    "LoreForever_Voice_Female_Books_esES",
    "LoreForever_Voice_Default_Gossip_zhCN",
    "LoreForever_Voice_Female_Gossip_zhCN",
    "LoreForever_Voice_Default_Books_zhCN",
    "LoreForever_Voice_Female_Books_zhCN",
    "LoreForever_Voice_Default_Gossip_esMX",
    "LoreForever_Voice_Female_Gossip_esMX",
    "LoreForever_Voice_Default_Books_esMX",
    "LoreForever_Voice_Female_Books_esMX",
    "LoreForever_Voice_Default_Gossip_zhTW",
    "LoreForever_Voice_Female_Gossip_zhTW",
    "LoreForever_Voice_Default_Books_zhTW",
    "LoreForever_Voice_Female_Books_zhTW",
    "LoreForever_Voice_Default_Gossip_ruRU",
    "LoreForever_Voice_Female_Gossip_ruRU",
    "LoreForever_Voice_Default_Books_ruRU",
    "LoreForever_Voice_Female_Books_ruRU",
    "LoreForever_Voice_Default_Gossip_koKR",
    "LoreForever_Voice_Female_Gossip_koKR",
    "LoreForever_Voice_Default_Books_koKR",
    "LoreForever_Voice_Female_Books_koKR",
    "LoreForever_Voice_NpcGreetings",
)

PAUSED_PACKS: tuple[str, ...] = ()

COMPANION_PATHS: tuple[str, ...] = (
    "companion",
    "data/pronunciation.json",
    ".github/workflows/companion.yml",
)

# Files outside addon/, data/, and pipeline/lore/ directly read during add-on/language compilation.
# Listing them here ensures both build caches and candidate reuse stay synchronized on the same boundary.
CROSS_BOUNDARY_BUILD_INPUTS: tuple[str, ...] = (
    "site/public/voices/voices.json",
    "site/lib/forever-services.js",
    "site/public/data/forever/quests.json",
    "site/lib/forever-zones.js",
    "site/lib/dungeon-spots.js",
    "site/lib/place-spots.js",
    "site/lib/subzone-spots.js",
    "docs/lore-style-guide.md",
    "pipeline/tests/client_assets.py",
)

CORE_BUILD_INPUTS: tuple[str, ...] = (
    "data",
    ":(exclude)data/i18n/*/**",
    ":(exclude)data/raw",
    "pipeline/lore",
    "pipeline/pyproject.toml",
    "pipeline/uv.lock",
    "addon",
    ":(exclude)addon/LoreForever/Notes.lua",
    "release/data-version.json",
    "release/curseforge.json",
    *CROSS_BOUNDARY_BUILD_INPUTS,
    "scripts/ops/__init__.py",
    "scripts/ops/manifest.py",
    "scripts/build_core.py",
    "scripts/load_order.py",
    "scripts/transport_assets.py",
    "scripts/curseforge_voices.py",
    "scripts/compile_languages.py",
)

LANG_BUILD_SHARED_INPUTS: tuple[str, ...] = (
    "addon/LoreForever",
    "release/data-version.json",
    "release/curseforge.json",
    *CROSS_BOUNDARY_BUILD_INPUTS,
    "site/public/translate/blocklist.js",
    "scripts/ops/__init__.py",
    "scripts/ops/manifest.py",
    "scripts/build_core.py",
    "pipeline/lore",
    "pipeline/pyproject.toml",
    "pipeline/uv.lock",
    "data",
    ":(exclude)data/i18n/*/**",
    ":(exclude)data/raw",
    "scripts/compile_languages.py",
    "scripts/load_order.py",
    "scripts/check_sims.py",
)

ADDON_NOT_INPUT_PREFIXES: tuple[str, ...] = (
    "companion/",
    "mobile/",
    "dashboard/",
    "workers/",
    "docs/",
    "tools/",
    ".github/",
    ".claude/",
    ".agents/",
    "eval/willo/",
    "pipeline/tests/",
    "site/",
    "release/narration-index.json",
    "AGENTS.md",
    "CLAUDE.md",
    "CONTRIBUTING.md",
    "README.md",
)

_PUBLIC_AND_CATALOG_BUILD_INPUTS: tuple[str, ...] = (
    "site/public/voices/voices.json",
    "site/public/voices/clips.csv",
    "site/public/voices/lines.json",
    "site/public/voices/lines/",
    "site/public/translate/blocklist.js",
    "site/public/install.ps1",
    "site/public/screenshots/",
)

ADDON_IN_THE_BUILD: tuple[str, ...] = tuple(
    dict.fromkeys((*_PUBLIC_AND_CATALOG_BUILD_INPUTS, *CROSS_BOUNDARY_BUILD_INPUTS))
)

# Client locale -> our own unfrozen i18n pack id (ruRU's community pack is frozen; our own translation is ruRU-lf).
OWN_LOCALE_PACK: dict[str, str] = {"ruRU": "ruRU-lf"}


def pack_name(pack_id: str) -> str:
    """Return the language add-on folder for an i18n pack id (deDE -> LoreForever_Lang_deDE, ruRU-lf -> LoreForever_Lang_ruRU_LF)."""
    loc, _, name = pack_id.partition("-")
    return f"LoreForever_Lang_{loc}" + (f"_{name.upper()}" if name else "")


def own_locale_pack(locale: str) -> str:
    """Return our own unfrozen i18n pack id for a client locale (ruRU -> ruRU-lf; all others unchanged)."""
    return OWN_LOCALE_PACK.get(locale, locale)


def own_pack_name(locale: str) -> str:
    """Return the language add-on folder for our own pack of a client locale (ruRU -> LoreForever_Lang_ruRU_LF)."""
    return pack_name(own_locale_pack(locale))


def is_not_addon_input(name: str, dev_scripts: frozenset[str] = frozenset()) -> bool:
    """Return True when a repo-relative path does not affect add-on release builds."""
    return (name.startswith(ADDON_NOT_INPUT_PREFIXES) and not name.startswith(ADDON_IN_THE_BUILD)) or name in dev_scripts


def all_shipped_packs() -> tuple[str, ...]:
    """Return all bundled and independent shipped packs without duplicates."""
    return tuple(dict.fromkeys((*CORE_PACKS, *RELEASE_PACKS)))


def voice_packs_in(addons_dir: Path, *, core_only: bool = False) -> list[str]:
    """Return present shipped voice/edition audio pack folder names under addons_dir."""
    source = CORE_PACKS if core_only else all_shipped_packs()
    return [
        pack
        for pack in source
        if (pack.startswith("LoreForever_Voice_") or (pack.startswith("LoreForever_Edition_") and pack.endswith("_Audio")))
        and (addons_dir / pack).is_dir()
    ]


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description="Inspect Lore Forever build & pack manifest constants.")
    ap.add_argument(
        "query",
        choices=("core-packs", "release-packs", "paused-packs", "all-packs", "companion-paths", "json"),
    )
    args = ap.parse_args(argv)
    mapping: dict[str, tuple[str, ...]] = {
        "core-packs": CORE_PACKS,
        "release-packs": RELEASE_PACKS,
        "paused-packs": PAUSED_PACKS,
        "all-packs": all_shipped_packs(),
        "companion-paths": COMPANION_PATHS,
    }
    if args.query == "json":
        print(
            json.dumps(
                {
                    "core_addon": CORE_ADDON,
                    "core_packs": CORE_PACKS,
                    "release_packs": RELEASE_PACKS,
                    "paused_packs": PAUSED_PACKS,
                    "companion_paths": COMPANION_PATHS,
                    "cross_boundary_build_inputs": CROSS_BOUNDARY_BUILD_INPUTS,
                },
                indent=2,
            )
        )
        return 0
    for item in mapping[args.query]:
        print(item)
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
