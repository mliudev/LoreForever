#!/usr/bin/env bash
# Build the public download: dist/LoreForever-<version>.zip with one top-level folder per add-on inside:
#   LoreForever/                 the core: the files its .toc loads (LoreForever.xml and every file it loads, in
#                                scripts/load_order.py's reading), Bindings.xml and the credits file
#   LoreForever_Voice_Default/   the default narration voice pack: its .toc, the files that .toc loads, CREDITS.txt
#                                and the recordings under Audio/ (WoW plays those by path, so they're never in a .toc)
#   LoreForever_Voice_Default_Alliance/, _Horde/    the default voice's lands packs (every subzone and NPC narration)
# A story whose current complete recording (Transport.json, whole-recording-v1) is what the add-on plays leaves its
# shorter overview recording out of the zip; addon/ keeps both. The pack's sample clip keeps its overview. That keeps
# the zip under CurseForge's 480 MiB per file, and the build fails if it isn't (the zip's own bytes, recordings deflated).
# Packs that ship in the main download are listed in PACKS below. Nothing else goes in, so pipeline code,
# eval data and key helpers can never slip into the zip. Every folder gets the same checks: Interface 16001, no
# missing files, notes for files left out, audio paths named in the code exist, and a secret scan. Shipped packs
# must follow the core's version and declare themselves as Lore Forever voice or language packs; voice packs also
# need their recordings and every clip their list names, and language packs must be built from the core's lore data
# (## X-LoreForever-DataVersion is the core's ns.DB.version; if not, rebuild them with compile_lua --lang).
# Usage: scripts/build-release.sh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# In lore-heavy.slice (scripts/heavy.sh), capped, so a runaway or a pile-up of builds can't take the machine (10/25: six at
# once froze WSL). One build peaks near 2 GB (measured 10/25), so 8G leaves it room. No-op where the slice isn't (the fixture copy of this script, macOS, CI).
[ -n "${LORE_HEAVY:-}" ] || [ ! -x "$ROOT/scripts/heavy.sh" ] \
  || LORE_HEAVY_MAX="${LORE_HEAVY_MAX:-8G}" exec "$ROOT/scripts/heavy.sh" "$0" "$@"
# A sparse worktree without the language folders would do English only: stop, with the line that adds them.
[ ! -f "$ROOT/scripts/need_langs.py" ] || python3 "$ROOT/scripts/need_langs.py" "${0##*/}" || exit 1   # (a fixture copy of this script has no checkout)
# A sparse worktree (scripts/new-worktree.sh) has no voice audio or translated lore, and the main checkout no voice
# audio: refuse rather than build without them.
{ [ "$(git -C "$ROOT" config --get lore.sparse 2>/dev/null)" != true ] \
    || [ "$(git -C "$ROOT" config --bool core.sparseCheckout 2>/dev/null)" != true ]; } \
  && [ "$(git -C "$ROOT" ls-files -t -- addon/LoreForever_Voice_Default/Audio/ 2>/dev/null | head -c 1)" != S ] \
  || { echo "${0##*/}: this checkout is sparse. In your own worktree, run 'git sparse-checkout disable' first; or make" \
         "a full one: scripts/new-worktree.sh --pointers <path>" \
         "(and 'python3 scripts/audio_store.py hydrate' there for the recordings)" >&2; exit 1; }
# Packs in the asset store (LOR-440): their recordings into the gitignored Audio/ first, every clip checked against
# its manifest. Only the packs this zip bundles (PACKS below): the rest ship as their own zips
# (build-voice-packs.sh hydrates those). The public repo has no store (its workflow puts recordings back with
# audio_assets.py fetch).
if [ -f "$ROOT/scripts/audio_store.py" ] && [ -d "$ROOT/release/audio-store" ]; then
  mapfile -t BUNDLED < <(python3 -c 'import re, sys
m = re.search(r"^PACKS = \[(.*?)\]", open(sys.argv[1]).read(), re.M | re.S)
print("\n".join(re.findall(r"\"([^\"]+)\"", m.group(1))))' "$0")
  [ -n "${BUNDLED[*]}" ] || { echo "build-release.sh: couldn't read its own PACKS" >&2; exit 1; }
  python3 "$ROOT/scripts/audio_store.py" hydrate --quiet "${BUNDLED[@]/#/--pack=}" \
    || { echo "build-release.sh: couldn't fill in the asset store's recordings (above)" >&2; exit 1; }
fi
exec python3 - "$ROOT" "$@" <<'PY'
import atexit, hashlib, multiprocessing, re, shutil, sys, tempfile, zipfile, zlib
from collections import defaultdict, deque
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

root = Path(sys.argv[1])
sys.path.insert(0, str(root / "scripts"))
from transport_assets import (TransportError, clip_ids, complete_only, dedup_transport, index_fullclips, pause_split,
                              pause_split_coverage, split_note, stem, validate as validate_transport,
                              whole_replaces_overview)
from load_order import LoadError, addon_files   # the .toc and the XML load files it lists, as the client reads them
addons = root / "addon"
dist = root / "dist"
CORE = "LoreForever"
# Packs bundled with the core download, in zip order (voice or language).
PACKS = ["LoreForever_Voice_Default", "LoreForever_Voice_Default_Alliance", "LoreForever_Voice_Default_Horde",
         "LoreForever_Voice_QuestGivers_Start"]   # the starting zones' quest givers (LOR-1408)
# Not in the zip, but released with every version as their own zips (scripts/build-voice-packs.sh), so
# scripts/release.sh stamps the core's version into them too. One not in addon/ yet is skipped by both: the quest
# givers' voices until their recordings land, and the narrators in the language packs' languages (LOR-177,
# LoreForever_Voice_<Default|Female>_<locale>) and their quest dialogue in those languages (LOR-226,
# LoreForever_Voice_<Default|Female>_Quests_<locale>) until they're recorded, and each narrator's more places and
# more people, item stories and quest stories (LoreForever_Voice_<Default|Female>_MorePlaces/_MorePeople/_MoreItems/
# _MoreQuests0 to _MoreQuests3, complete stories only) until register_full_stories.py makes them with their first stories, and each narrator's
# more quest dialogue (LoreForever_Voice_<Default|Female>_Quests2/_Quests3/_Quests4, the quests of levels 1-60 without a lore entry)
# until it is recorded. The answers packs (LOR-227) are retired (LOR-561):
# Willo reads the short answers aloud. The original male narrator's packs (LoreForever_Voice_Original*) hold his
# complete stories from before the Chronicler took over the default packs (Mike, 10/17: "the old male narrator a
# separate pack").
RELEASE_PACKS = ["LoreForever_Lang_deDE", "LoreForever_Lang_esES", "LoreForever_Lang_frFR", "LoreForever_Lang_ptBR",
                 "LoreForever_Lang_ruRU", "LoreForever_Lang_ukUA", "LoreForever_Lang_itIT", "LoreForever_Lang_zhCN",
                 "LoreForever_Lang_roRO", "LoreForever_Lang_svSE", "LoreForever_Lang_plPL", "LoreForever_Lang_koKR",
                 "LoreForever_Voice_Default_ukUA",
                 "LoreForever_Voice_Default_Quests", "LoreForever_Voice_Female",
                 "LoreForever_Voice_Female_Alliance", "LoreForever_Voice_Female_Horde",
                 "LoreForever_Voice_Female_Quests", "LoreForever_Voice_QuestGivers",
                 "LoreForever_Voice_QuestGivers2", "LoreForever_Voice_QuestGivers3", "LoreForever_Voice_QuestGivers4",
                 "LoreForever_Voice_Default_Quests2", "LoreForever_Voice_Default_Quests3", "LoreForever_Voice_Default_Quests4",
                 "LoreForever_Voice_Female_Quests2", "LoreForever_Voice_Female_Quests3", "LoreForever_Voice_Female_Quests4",
                 "LoreForever_Voice_Default_MorePlaces", "LoreForever_Voice_Default_MorePeople",
                 "LoreForever_Voice_Female_MorePlaces", "LoreForever_Voice_Female_MorePeople",
                 "LoreForever_Voice_Default_MoreItems", "LoreForever_Voice_Female_MoreItems",
                 "LoreForever_Voice_Default_MoreQuests0", "LoreForever_Voice_Female_MoreQuests0",
                 "LoreForever_Voice_Default_MoreQuests1", "LoreForever_Voice_Female_MoreQuests1",
                 "LoreForever_Voice_Default_MoreQuests2", "LoreForever_Voice_Female_MoreQuests2",
                 "LoreForever_Voice_Default_MoreQuests3", "LoreForever_Voice_Female_MoreQuests3",
                 "LoreForever_Voice_Original", "LoreForever_Voice_Original_Alliance", "LoreForever_Voice_Original_Horde",
                 "LoreForever_Voice_Original_MorePlaces", "LoreForever_Voice_Original_MorePeople",
                 "LoreForever_Voice_Original_Quests",
                 "LoreForever_Voice_Default_deDE", "LoreForever_Voice_Female_deDE",
                 "LoreForever_Voice_Default_esES", "LoreForever_Voice_Female_esES",
                 "LoreForever_Voice_Default_MorePeople_deDE", "LoreForever_Voice_Female_MorePeople_deDE",
                 "LoreForever_Voice_Default_MoreItems_deDE", "LoreForever_Voice_Female_MoreItems_deDE",   # German v3, in six parts (LOR-1082)
                 "LoreForever_Voice_Default_MoreQuests1_deDE", "LoreForever_Voice_Female_MoreQuests1_deDE",
                 "LoreForever_Voice_Default_MoreQuests2_deDE", "LoreForever_Voice_Female_MoreQuests2_deDE",
                 "LoreForever_Voice_Default_MoreQuests3_deDE", "LoreForever_Voice_Female_MoreQuests3_deDE",
                 "LoreForever_Voice_Default_MorePeople_esES", "LoreForever_Voice_Female_MorePeople_esES",
                 "LoreForever_Voice_Default_MoreItems_esES", "LoreForever_Voice_Female_MoreItems_esES",   # Spanish P5b, in six parts
                 "LoreForever_Voice_Default_MoreQuests1_esES", "LoreForever_Voice_Female_MoreQuests1_esES",
                 "LoreForever_Voice_Default_MoreQuests2_esES", "LoreForever_Voice_Female_MoreQuests2_esES",
                 "LoreForever_Voice_Default_MoreQuests3_esES", "LoreForever_Voice_Female_MoreQuests3_esES",
                 "LoreForever_Voice_Default_MorePeople_ptBR", "LoreForever_Voice_Female_MorePeople_ptBR",
                 "LoreForever_Voice_Default_ptBR", "LoreForever_Voice_Female_ptBR",   # recast narrators, back (LOR-567)
                 "LoreForever_Voice_Default_MoreItems_ptBR", "LoreForever_Voice_Female_MoreItems_ptBR",   # Portuguese P5b, in six parts
                 "LoreForever_Voice_Default_MoreQuests1_ptBR", "LoreForever_Voice_Female_MoreQuests1_ptBR",
                 "LoreForever_Voice_Default_MoreQuests2_ptBR", "LoreForever_Voice_Female_MoreQuests2_ptBR",
                 "LoreForever_Voice_Default_MoreQuests3_ptBR", "LoreForever_Voice_Female_MoreQuests3_ptBR",
                 "LoreForever_Voice_Default_MorePeople_frFR", "LoreForever_Voice_Female_MorePeople_frFR",
                 "LoreForever_Voice_Default_frFR", "LoreForever_Voice_Female_frFR",
                 "LoreForever_Voice_Default_MoreItems_frFR", "LoreForever_Voice_Female_MoreItems_frFR",   # French v3, in six parts (LOR-1082)
                 "LoreForever_Voice_Default_MoreQuests1_frFR", "LoreForever_Voice_Female_MoreQuests1_frFR",
                 "LoreForever_Voice_Default_MoreQuests2_frFR", "LoreForever_Voice_Female_MoreQuests2_frFR",
                 "LoreForever_Voice_Default_MoreQuests3_frFR", "LoreForever_Voice_Female_MoreQuests3_frFR",
                 "LoreForever_Voice_Default_itIT", "LoreForever_Voice_Female_itIT",   # Italian, in six parts (LOR-1375)
                 "LoreForever_Voice_Default_MorePeople_itIT", "LoreForever_Voice_Female_MorePeople_itIT",
                 "LoreForever_Voice_Default_MoreItems_itIT", "LoreForever_Voice_Female_MoreItems_itIT",
                 "LoreForever_Voice_Default_MoreQuests1_itIT", "LoreForever_Voice_Female_MoreQuests1_itIT",
                 "LoreForever_Voice_Default_MoreQuests2_itIT", "LoreForever_Voice_Female_MoreQuests2_itIT",
                 "LoreForever_Voice_Default_MoreQuests3_itIT", "LoreForever_Voice_Female_MoreQuests3_itIT",
                 "LoreForever_Voice_Default_zhCN", "LoreForever_Voice_Female_zhCN",   # Chinese, in six parts (LOR-1318)
                 "LoreForever_Voice_Default_MorePeople_zhCN", "LoreForever_Voice_Female_MorePeople_zhCN",
                 "LoreForever_Voice_Default_MoreItems_zhCN", "LoreForever_Voice_Female_MoreItems_zhCN",
                 "LoreForever_Voice_Default_MoreQuests1_zhCN", "LoreForever_Voice_Female_MoreQuests1_zhCN",
                 "LoreForever_Voice_Default_MoreQuests2_zhCN", "LoreForever_Voice_Female_MoreQuests2_zhCN",
                 "LoreForever_Voice_Default_MoreQuests3_zhCN", "LoreForever_Voice_Female_MoreQuests3_zhCN",
                 "LoreForever_Voice_Default_koKR", "LoreForever_Voice_Female_koKR",   # Korean, in six parts (Phase 2)
                 "LoreForever_Voice_Default_MorePeople_koKR", "LoreForever_Voice_Female_MorePeople_koKR",
                 "LoreForever_Voice_Default_MoreItems_koKR", "LoreForever_Voice_Female_MoreItems_koKR",
                 "LoreForever_Voice_Default_MoreQuests1_koKR", "LoreForever_Voice_Female_MoreQuests1_koKR",
                 "LoreForever_Voice_Default_MoreQuests2_koKR", "LoreForever_Voice_Female_MoreQuests2_koKR",
                 "LoreForever_Voice_Default_MoreQuests3_koKR", "LoreForever_Voice_Female_MoreQuests3_koKR",
                 "LoreForever_Voice_Default_esMX", "LoreForever_Voice_Female_esMX",   # Latin American Spanish, in six parts
                 "LoreForever_Voice_Default_MorePeople_esMX", "LoreForever_Voice_Female_MorePeople_esMX",
                 "LoreForever_Voice_Default_MoreItems_esMX", "LoreForever_Voice_Female_MoreItems_esMX",
                 "LoreForever_Voice_Default_MoreQuests1_esMX", "LoreForever_Voice_Female_MoreQuests1_esMX",
                 "LoreForever_Voice_Default_MoreQuests2_esMX", "LoreForever_Voice_Female_MoreQuests2_esMX",
                 "LoreForever_Voice_Default_MoreQuests3_esMX", "LoreForever_Voice_Female_MoreQuests3_esMX",
                 "LoreForever_Voice_Default_zhTW", "LoreForever_Voice_Female_zhTW",   # Traditional Chinese, in six parts (Phase 2)
                 "LoreForever_Voice_Default_MorePeople_zhTW", "LoreForever_Voice_Female_MorePeople_zhTW",
                 "LoreForever_Voice_Default_MoreItems_zhTW", "LoreForever_Voice_Female_MoreItems_zhTW",
                 "LoreForever_Voice_Default_MoreQuests1_zhTW", "LoreForever_Voice_Female_MoreQuests1_zhTW",
                 "LoreForever_Voice_Default_MoreQuests2_zhTW", "LoreForever_Voice_Female_MoreQuests2_zhTW",
                 "LoreForever_Voice_Default_MoreQuests3_zhTW", "LoreForever_Voice_Female_MoreQuests3_zhTW",
                 "LoreForever_Voice_Default_ruRU", "LoreForever_Voice_Female_ruRU",   # Russian (ruRU-lf), in six parts (Phase 2)
                 "LoreForever_Voice_Default_MorePeople_ruRU", "LoreForever_Voice_Female_MorePeople_ruRU",
                 "LoreForever_Voice_Default_MoreItems_ruRU", "LoreForever_Voice_Female_MoreItems_ruRU",
                 "LoreForever_Voice_Default_MoreQuests1_ruRU", "LoreForever_Voice_Female_MoreQuests1_ruRU",
                 "LoreForever_Voice_Default_MoreQuests2_ruRU", "LoreForever_Voice_Female_MoreQuests2_ruRU",
                 "LoreForever_Voice_Default_MoreQuests3_ruRU", "LoreForever_Voice_Female_MoreQuests3_ruRU",
                 "LoreForever_Voice_Default_Quests_deDE", "LoreForever_Voice_Female_Quests_deDE",
                 "LoreForever_Voice_Default_Quests_esES", "LoreForever_Voice_Female_Quests_esES",
                 "LoreForever_Voice_Default_Quests_frFR", "LoreForever_Voice_Female_Quests_frFR",
                 "LoreForever_Voice_Default_Quests_ptBR", "LoreForever_Voice_Female_Quests_ptBR",
                 "LoreForever_Voice_Default_Quests2_deDE", "LoreForever_Voice_Female_Quests2_deDE",
                 "LoreForever_Voice_Default_Quests3_deDE", "LoreForever_Voice_Female_Quests3_deDE",
                 "LoreForever_Voice_Default_Quests4_deDE", "LoreForever_Voice_Female_Quests4_deDE",
                 "LoreForever_Voice_Default_Quests2_esES", "LoreForever_Voice_Female_Quests2_esES",
                 "LoreForever_Voice_Default_Quests3_esES", "LoreForever_Voice_Female_Quests3_esES",
                 "LoreForever_Voice_Default_Quests4_esES", "LoreForever_Voice_Female_Quests4_esES",
                 "LoreForever_Voice_Default_Quests2_frFR", "LoreForever_Voice_Female_Quests2_frFR",
                 "LoreForever_Voice_Default_Quests3_frFR", "LoreForever_Voice_Female_Quests3_frFR",
                 "LoreForever_Voice_Default_Quests4_frFR", "LoreForever_Voice_Female_Quests4_frFR",
                 "LoreForever_Voice_Default_Quests_esMX", "LoreForever_Voice_Female_Quests_esMX",
                 "LoreForever_Voice_Default_Quests2_esMX", "LoreForever_Voice_Female_Quests2_esMX",
                 "LoreForever_Voice_Default_Quests3_esMX", "LoreForever_Voice_Female_Quests3_esMX",
                 "LoreForever_Voice_Default_Quests4_esMX", "LoreForever_Voice_Female_Quests4_esMX",
                 "LoreForever_Voice_Default_Quests_zhCN", "LoreForever_Voice_Female_Quests_zhCN",
                 "LoreForever_Voice_Default_Quests2_zhCN", "LoreForever_Voice_Female_Quests2_zhCN",
                 "LoreForever_Voice_Default_Quests3_zhCN", "LoreForever_Voice_Female_Quests3_zhCN",
                 "LoreForever_Voice_Default_Quests4_zhCN", "LoreForever_Voice_Female_Quests4_zhCN",
                 "LoreForever_Voice_Default_Quests2_ptBR", "LoreForever_Voice_Female_Quests2_ptBR",
                 "LoreForever_Voice_Default_Quests3_ptBR", "LoreForever_Voice_Female_Quests3_ptBR",
                 "LoreForever_Voice_Default_Quests4_ptBR", "LoreForever_Voice_Female_Quests4_ptBR",
                 "LoreForever_Voice_Default_Quests_koKR", "LoreForever_Voice_Female_Quests_koKR",
                 "LoreForever_Voice_Default_Quests2_koKR", "LoreForever_Voice_Female_Quests2_koKR",
                 "LoreForever_Voice_Default_Quests3_koKR", "LoreForever_Voice_Female_Quests3_koKR",
                 "LoreForever_Voice_Default_Quests4_koKR", "LoreForever_Voice_Female_Quests4_koKR",
                 "LoreForever_Voice_Default_Quests_zhTW", "LoreForever_Voice_Female_Quests_zhTW",
                 "LoreForever_Voice_Default_Quests2_zhTW", "LoreForever_Voice_Female_Quests2_zhTW",
                 "LoreForever_Voice_Default_Quests3_zhTW", "LoreForever_Voice_Female_Quests3_zhTW",
                 "LoreForever_Voice_Default_Quests4_zhTW", "LoreForever_Voice_Female_Quests4_zhTW",
                 "LoreForever_Voice_Default_Quests_ruRU", "LoreForever_Voice_Female_Quests_ruRU",
                 "LoreForever_Voice_Default_Quests2_ruRU", "LoreForever_Voice_Female_Quests2_ruRU",
                 "LoreForever_Voice_Default_Quests3_ruRU", "LoreForever_Voice_Female_Quests3_ruRU",
                 "LoreForever_Voice_Default_Quests4_ruRU", "LoreForever_Voice_Female_Quests4_ruRU",
                 "LoreForever_Voice_Default_Gossip_deDE", "LoreForever_Voice_Female_Gossip_deDE",
                 "LoreForever_Voice_Default_Books_deDE", "LoreForever_Voice_Female_Books_deDE",
                 "LoreForever_Voice_Default_Gossip_frFR", "LoreForever_Voice_Female_Gossip_frFR",
                 "LoreForever_Voice_Default_Books_frFR", "LoreForever_Voice_Female_Books_frFR",
                 "LoreForever_Voice_Default_Gossip_esES", "LoreForever_Voice_Female_Gossip_esES",
                 "LoreForever_Voice_Default_Books_esES", "LoreForever_Voice_Female_Books_esES",
                 "LoreForever_Voice_Default_Gossip_zhCN", "LoreForever_Voice_Female_Gossip_zhCN",
                 "LoreForever_Voice_Default_Books_zhCN", "LoreForever_Voice_Female_Books_zhCN",
                 "LoreForever_Voice_Default_Gossip_esMX", "LoreForever_Voice_Female_Gossip_esMX",
                 "LoreForever_Voice_Default_Books_esMX", "LoreForever_Voice_Female_Books_esMX",
                 "LoreForever_Voice_Default_Gossip_zhTW", "LoreForever_Voice_Female_Gossip_zhTW",
                 "LoreForever_Voice_Default_Books_zhTW", "LoreForever_Voice_Female_Books_zhTW",
                 "LoreForever_Voice_Default_Gossip_ruRU", "LoreForever_Voice_Female_Gossip_ruRU",
                 "LoreForever_Voice_Default_Books_ruRU", "LoreForever_Voice_Female_Books_ruRU",
                 "LoreForever_Voice_Default_Gossip_koKR", "LoreForever_Voice_Female_Gossip_koKR",
                 "LoreForever_Voice_Default_Books_koKR", "LoreForever_Voice_Female_Books_koKR",
                 "LoreForever_Voice_NpcGreetings"]
# Narration taken back until it's recorded again: out of RELEASE_PACKS, never built (alone or in a bundle,
# scripts/build-voice-packs.sh), synced to the public repo (publish-public.sh) or uploaded (release/curseforge.json:
# live false), off /downloads (voices.json: soon) and silent in game (addon/LoreForever/Packs.lua WITHDRAWN, so an
# installed copy shows text). The folders stay in addon/ and their recordings in the asset store. Nothing is paused now:
# LOR-567's Brazilian Portuguese narrators (the "male" voice was a woman, both had a European accent) are back with new
# native recordings, male 10/19 and female 10/21. To bring a paused one back, take it out of here and put it back in
# RELEASE_PACKS; leave its WITHDRAWN entry, which keeps the old copies silent (the release stamps a newer version into
# the new one).
PAUSED_PACKS = []
if sys.argv[2:]:
    sys.exit(f"build-release: unknown arguments: {' '.join(sys.argv[2:])} (the one zip carries every bundled pack; "
             "there's no --complete build any more)")
AUDIO = {".mp3", ".ogg"}
ART = {".tga", ".blp"}    # textures the add-on draws by path (Media/: Willo's sky), never in a .toc
FONTS = {".ttf", ".txt"}  # bundled fonts and SIL OFL notice (Fonts/: Latin-Extended locales)
MAX_ZIP = 480 * 1024**2   # CurseForge's per-file upload limit

def fail(msg):
    sys.exit(f"build-release: {msg}")

def read_toc(folder, where=None):
    where = where or addons / folder
    toc = where / f"{folder}.toc"
    if not toc.is_file():
        fail(f"missing {toc}")
    try:
        meta, lua, xml = addon_files(where)
    except (LoadError, OSError) as e:
        fail(f"{folder}: {e}")
    if meta.get("Interface") != "16001":
        fail(f"{toc.name}: ## Interface is {meta.get('Interface')!r}, expected 16001 (WoW Forever)")
    # Files the client loads: the XML load files, then the Lua files they name, in load order.
    return meta, xml + lua

# folder -> [(source path, path inside the folder)]
ship = {}

meta, listed = read_toc(CORE)
version = meta.get("Version") or fail(f"no ## Version in {CORE}.toc")
src = addons / CORE
ship[CORE] = [(src / f"{CORE}.toc", f"{CORE}.toc")] + [(src / p, p) for p in listed]
ship[CORE] += [(src / "Bindings.xml", "Bindings.xml"), (root / "release" / "CREDITS.txt", "CREDITS.txt"),
               (src / "THIRD_PARTY.txt", "THIRD_PARTY.txt")]   # licence notices for Data/Vectors_*.lua
ship[CORE] += [(p, p.relative_to(src).as_posix()) for p in sorted((src / "Media").rglob("*"))
               if p.suffix.lower() in ART]   # our own art (scripts/sky_textures.py)
ship[CORE] += [(p, p.relative_to(src).as_posix()) for p in sorted((src / "Fonts").rglob("*"))
               if p.suffix.lower() in FONTS]  # bundled SIL OFL fonts for Latin-Extended locales
# The lore data's version (ns.DB = { version = "..." } in Data/Index.lua); bundled language packs must match it.
index = (src / "Data" / "Index.lua").read_text(encoding="utf-8")
m = re.search(r'ns\.DB\s*=\s*\{\s*version\s*=\s*"([^"]+)"', index)
data_version = m.group(1) if m else fail(f"no ns.DB version in addon/{CORE}/Data/Index.lua")
fullclips = index_fullclips(index)   # the complete stories this core plays, by hash

VOICE_PACKS = []   # the bundled packs that carry recordings (X-LoreForever-Pack: voice); language packs have none
REPLACED = {}      # pack -> overview recording stems left out because a current complete story plays instead
WHOLE_ONLY = {}    # pack -> stems of stories it holds only as a complete story, with no overview recording (LOR-424)
SPLIT = {}         # pack -> recordings shipped as pieces split at their pauses instead (pause and resume)
DEDUPED = {}       # pack -> Transport MP3s deduplicated via assetPack from another bundled pack in STAGE
DEDUP_SOURCE = {"LoreForever_Voice_Default_Horde": "LoreForever_Voice_Default_Alliance"}
STAGED_PACKS = {}  # pack -> staged (or source) directory after pause_split
STAGE = None       # where those packs' split/deduplicated copies are made (transport_assets)
for pack in PACKS:
    pmeta, plisted = read_toc(pack)
    if pmeta.get("Version") != version:
        fail(f"{pack}.toc has ## Version {pmeta.get('Version')!r}; bundled packs follow the core ({version})")
    if pmeta.get("Dependencies") != CORE:
        fail(f"{pack}.toc needs '## Dependencies: {CORE}' (has {pmeta.get('Dependencies')!r})")
    kind = pmeta.get("X-LoreForever-Pack")
    if kind not in ("voice", "lang"):
        fail(f"{pack}.toc needs '## X-LoreForever-Pack: voice' or 'lang' (has {kind!r})")
    psrc = addons / pack
    if kind == "voice":
        try:
            manifest = validate_transport(psrc)
            stories, cut = pause_split_coverage(manifest)
            # Pause and resume (LOR-346): a recording with cut points (a complete story, an answer, quest dialogue or
            # an overview) ships as its pieces.
            if (manifest or {}).get("cuts"):
                if STAGE is None:
                    dist.mkdir(exist_ok=True)
                    STAGE = Path(tempfile.mkdtemp(prefix=".pause-split-", dir=dist))
                    atexit.register(shutil.rmtree, STAGE, True)
                psrc, split, SPLIT[pack] = pause_split(psrc, STAGE)
                if split:
                    manifest = validate_transport(psrc)
                    pmeta, plisted = read_toc(pack, psrc)   # it may load Transport.lua now
                    print(f"{pack}: {split_note(manifest, split)}")
            source_name = DEDUP_SOURCE.get(pack)
            if source_name and source_name in STAGED_PACKS:
                if STAGE is None:
                    dist.mkdir(exist_ok=True)
                    STAGE = Path(tempfile.mkdtemp(prefix=".pause-split-", dir=dist))
                    atexit.register(shutil.rmtree, STAGE, True)
                psrc, deduped_clips, DEDUPED[pack], saved_bytes = dedup_transport(
                    psrc, STAGED_PACKS[source_name], STAGE
                )
                if DEDUPED[pack]:
                    manifest = validate_transport(psrc, source_root=STAGED_PACKS[source_name].parent)
                    pmeta, plisted = read_toc(pack, psrc)
                    print(f"{pack}: deduplicated {len(DEDUPED[pack])} Transport MP3s "
                          f"({len(deduped_clips)} clips, {saved_bytes / 1024**2:.1f} MB) via {source_name}")
            STAGED_PACKS[pack] = psrc
            if stories and not cut:
                print(f"{pack}: none of its {stories} complete stories has cut points, so they play whole "
                      "(cd pipeline && uv run python -m lore.transport cuts ../addon/<pack>)")
        except TransportError as e:
            fail(str(e))
    files = [(psrc / f"{pack}.toc", f"{pack}.toc")] + [(psrc / p, p) for p in plisted]
    if kind == "voice":
        VOICE_PACKS.append(pack)
        if (psrc / "Transport.json").is_file():
            files.append((psrc / "Transport.json", "Transport.json"))
        files += [(psrc / "CREDITS.txt", "CREDITS.txt")]
        audio = [(p, p.relative_to(psrc).as_posix()) for p in sorted((psrc / "Audio").rglob("*")) if p.suffix.lower() in AUDIO]
        if not audio:
            fail(f"{pack} has no recordings in Audio/")
        # The add-on plays a current complete story in place of its overview (Voice.Transport(key, pack, true)), so
        # the overview stays out; English packs only (fullclips are English). The sample keeps its short overview
        # (in pieces, if it's long).
        whole = whole_replaces_overview(psrc, manifest, fullclips) if pmeta.get("X-LoreForever-Locale", "enUS") == "enUS" else set()
        REPLACED[pack] = {stem(k).lower() for k in whole - {pmeta.get("X-LoreForever-Sample")}}
        # A story recorded only in full has no overview to ship, current or stale (stale, the add-on shows its text).
        WHOLE_ONLY[pack] = {stem(k).lower() for k in complete_only(manifest)}
        left = [(p, a) for p, a in audio if Path(a).parent.as_posix() == "Audio" and p.stem.lower() in REPLACED[pack]]
        if left:
            audio = [x for x in audio if x not in left]
            print(f"{pack}: left out {len(left)} overview recordings ({sum(p.stat().st_size for p, _ in left) / 1024**2:.1f} MB)"
                  " that current complete stories replace")
        files += audio
    elif pmeta.get("X-LoreForever-DataVersion") != data_version:
        fail(f"{pack} was built from lore data {pmeta.get('X-LoreForever-DataVersion')!r}, not the core's "
             f"{data_version!r}; rebuild it: cd pipeline && uv run python -m lore.compile_lua --lang "
             f"{pmeta.get('X-LoreForever-Locale', '<locale>')}")
    ship[pack] = files

# Drop duplicates (a .toc could list CREDITS.txt too), then make sure everything exists.
for folder, files in ship.items():
    seen, unique = set(), []
    for path, arc in files:
        if arc.lower() not in seen:
            seen.add(arc.lower()); unique.append((path, arc))
    ship[folder] = unique
    for path, _ in unique:
        if not path.is_file():
            fail(f"missing {path.relative_to(root)}")

# Add-on audio lived in Git LFS until 10/18: a checkout of an older commit has small pointer files ("version
# https://git-lfs...") where the recordings should be, and a zip of those would play nothing.
LFS_POINTER = b"version https://git-lfs"
pointers = [path for files in ship.values() for path, _ in files
            if path.suffix.lower() in AUDIO and path.stat().st_size <= 1024
            and path.read_bytes().startswith(LFS_POINTER)]
if pointers:
    fail(f"{len(pointers)} audio files are Git LFS pointers, not recordings (e.g. {pointers[0].relative_to(root)}). "
         "Fetch them first: python3 scripts/audio_store.py hydrate")
text_files = [(path, f"{folder}/{arc}", folder) for folder, files in ship.items()
              for path, arc in files if path.suffix.lower() not in AUDIO | ART]

# Anything in an add-on folder that isn't shipped is probably a mistake worth seeing.
for folder, files in ship.items():
    shipped = {p.resolve() for p, _ in files} | {(addons / folder / a).resolve() for _, a in files}
    for p in sorted((addons / folder).rglob("*")):
        if p.is_file() and p.resolve() not in shipped and not (
                p.parent == addons / folder / "Audio" and p.stem.lower() in REPLACED.get(folder, ())) and (
                p.relative_to(addons / folder).as_posix() not in SPLIT.get(folder, ())) and (
                p.relative_to(addons / folder).as_posix() not in DEDUPED.get(folder, ())):
            print(f"note: not shipped: {p.relative_to(root)}")

# The checks below read every text file (~140 MB of Lua) with these patterns. Each file is read and scanned once, by a
# pool of forked workers (they inherit the patterns), in place of three passes one after another: 13 s down to ~2 s.
AUDIO_REF = re.compile(r"(?:AddOns[\\/]+([\w\-]+)[\\/]+)?Audio[\\/]+([\w\-. ]+\.(?:mp3|ogg))", re.I)
# Key shapes are matched exactly and case-sensitively, as whole tokens: the generated search index is a long
# base64-like blob, and a loose "AIza..." pattern finds false hits in it.
KEY = re.compile(r"(?<![\w-])(?:AIza[\w-]{35}|sk-(?:ant|proj)-[\w-]{20,}|sk_[0-9a-f]{40,}|sk-[A-Za-z0-9]{40,})(?![\w-])")
NAME = re.compile(r"op://|GEMINI_API_KEY|ANTHROPIC_API_KEY|OPENAI_API_KEY|ELEVENLABS_API_KEY|xi-api-key"
                  r"|-----BEGIN [A-Z ]*PRIVATE KEY", re.I)
SCAN_WORKER_MB = 200   # a scan worker's peak RSS, 172 MB (measured 10/25, 16 workers; most of it pages shared with this process)
def scan(item):
    """(audio paths named, clip ids listed (bundled voice packs' Lua only), the first secret-looking string or None)"""
    path, _, folder = item
    body = path.read_text(encoding="utf-8", errors="replace")
    clips = clip_ids(body) if folder in VOICE_PACKS and path.suffix.lower() == ".lua" else []
    m = KEY.search(body) or NAME.search(body)
    return AUDIO_REF.findall(body), clips, m.group(0) if m else None
import build_jobs   # sized by free memory too, so builds started together can't take it all (scripts/build_jobs.py)
with build_jobs.reserve("build-release", SCAN_WORKER_MB, tasks=len(text_files)) as slot, \
        multiprocessing.get_context("fork").Pool(slot.workers) as pool:
    scans = pool.map(scan, text_files, chunksize=1)

# Audio files the code names literally must be in the zip, in the folder that ships them. AddOns\<Folder>\Audio\x.mp3
# must be in that add-on's Audio/; a bare Audio\x.mp3 in its own folder's, or, from a folder with no audio of its own
# (the core, which plays pack files), in some bundled folder's. Names built at runtime aren't checked here (bundled
# packs' clip lists are, below), nor are paths into add-ons outside this zip.
audio_names = {folder: {a.lower() for _, a in files if Path(a).suffix.lower() in AUDIO} for folder, files in ship.items()}
for (path, arc, folder), (refs, _, _) in zip(text_files, scans):
    for owner, ref in refs:
        if owner:
            where = [f for f in ship if f.lower() == owner.lower()]
            if not where:
                continue
        else:
            where = [folder] if audio_names[folder] else list(ship)
        if not any("audio/" + ref.lower() in audio_names[f] for f in where):
            fail(f"{arc} names {owner + '/' if owner else ''}Audio/{ref}, which isn't in "
                 + " or ".join(f"addon/{f}/Audio" for f in where))

# A bundled pack's clip list (P.clips["zone:stormwind#faq3"] = "hash", or via a local alias of P.clips) names files
# by derived path (Audio/zone_stormwind__faq3.mp3): every listed clip needs its recording (or a current complete
# story in its place, REPLACED, or its pieces, SPLIT, or it's a story recorded only in full, WHOLE_ONLY), and
# recordings no clip names are noted.
# Quest dialogue clips (quest:176#detail, #progress, #complete) live in the voices' quest packs: quest_176__detail.mp3.
for pack in VOICE_PACKS:
    # Audio/Transport/ files are listed in Transport.lua (validated above), not in the clip list.
    have = {Path(a).stem.lower(): a for a in audio_names[pack] if a.startswith("audio/") and not a.startswith("audio/transport/")}
    named = set()
    for (path, arc, folder), (_, clips, _) in zip(text_files, scans):
        if folder != pack:
            continue
        for cid in clips:
            s = stem(cid).lower()
            if (s not in have and s not in REPLACED[pack] and s not in WHOLE_ONLY[pack]
                    and f"Audio/{stem(cid)}.mp3" not in SPLIT.get(pack, ())):
                fail(f"{arc} lists clip {cid}, but {pack}/Audio has no {stem(cid)}.mp3 or .ogg")
            named.add(s)
    for s in sorted(set(have) - named):
        print(f"note: {pack}/{have[s]} isn't in the pack's clip list, so it never plays")

# Refuse to ship anything that looks like a credential or a pointer to one (KEY and NAME, above).
for (path, arc, _), (_, _, secret) in zip(text_files, scans):
    if secret:
        fail(f"{arc} contains something that looks like a secret: {secret[:12]}...")

ZIP_WORKER_MB = 64   # thread-pool pre-compression buffer per worker (deflate releases the GIL)
def _compress_zip_entry(item):
    path, arc = item
    raw = path.read_bytes()
    crc = zlib.crc32(raw)
    comp = zlib.compressobj(6, zlib.DEFLATED, -15)
    return arc, len(raw), crc, comp.compress(raw) + comp.flush()

zip_entries = [(path, f"{folder}/{arc}") for folder, files in ship.items() for path, arc in files]
dist.mkdir(exist_ok=True)
out = dist / f"LoreForever-{version}.zip"
with zipfile.ZipFile(out, "w") as z, \
        build_jobs.reserve("build-release zip", ZIP_WORKER_MB, tasks=len(zip_entries)) as slot, \
        ThreadPoolExecutor(max_workers=slot.workers) as pool:
    pending = deque()
    it = iter(zip_entries)
    window = max(1, slot.workers * 4)
    for _ in range(window):
        item = next(it, None)
        if item is None:
            break
        pending.append(pool.submit(_compress_zip_entry, item))
    while pending:
        arc, file_size, crc, packed = pending.popleft().result()
        item = next(it, None)
        if item is not None:
            pending.append(pool.submit(_compress_zip_entry, item))
        info = zipfile.ZipInfo(arc, date_time=(2026, 1, 1, 0, 0, 0))  # stable bytes per version
        # Everything deflated at zlib's level 6, recordings too (11/15: our MP3s are 24 kHz renders encoded at
        # 44.1/48 kHz, so deflate still finds 6-10%, lossless; level 9 saved 0.1% more). Unzipping gives the game
        # the same bytes; every reader (Willo's updater, Windows tar and Expand-Archive, macOS ditto) inflates.
        # The same zlib makes the same bytes: the rehearsal and the public workflow both build with Ubuntu
        # 24.04's python3 (zlib 1.3), and the workflow refuses a zip that isn't the candidate's sha256.
        info.compress_type = zipfile.ZIP_DEFLATED
        info.external_attr = 0o644 << 16
        info.file_size = file_size
        info.compress_size = len(packed)
        info.CRC = crc
        info.flag_bits = 0x00
        zip64 = file_size * 1.05 > zipfile.ZIP64_LIMIT
        if not zip64 and (file_size > zipfile.ZIP64_LIMIT or len(packed) > zipfile.ZIP64_LIMIT):
            raise RuntimeError("File size too large, try using force_zip64")
        z._writecheck(info)
        z._didModify = True
        z.fp.seek(z.start_dir)
        info.header_offset = z.fp.tell()
        z.fp.write(info.FileHeader(zip64))
        z.fp.write(packed)
        z.start_dir = z.fp.tell()
        z.filelist.append(info)
        z.NameToInfo[info.filename] = info

# Sizes per add-on folder and subfolder, e.g. "LoreForever/Data/", "LoreForever_Voice_Default/Audio/".
groups = defaultdict(lambda: [0, 0, 0])
with zipfile.ZipFile(out) as z:
    for i in z.infolist():
        parts = i.filename.split("/")
        g = groups[parts[0] + "/" + (parts[1] + "/" if len(parts) > 2 else "(top level)")]
        g[0] += 1; g[1] += i.file_size; g[2] += i.compress_size
width = max(len(n) for n in groups)
for name, (n, raw, packed) in sorted(groups.items()):
    print(f"  {name:<{width}} {n:>4} files  {raw / 1024**2:7.1f} MB -> {packed / 1024**2:6.1f} MB in zip")
size = out.stat().st_size
if size > MAX_ZIP:
    out.unlink()   # so no later step uploads it
    fail(f"{out.name} would be {size / 1024**2:.1f} MiB, over CurseForge's {MAX_ZIP / 1024**2:.0f} MiB per file "
         f"(sizes above). Move a pack out of PACKS into its own download, or leave more recordings out of the main zip.")
digest = hashlib.sha256(out.read_bytes()).hexdigest()
print(f"built {out.relative_to(root)} ({size / 1024**2:.1f} MB) sha256 {digest}")
PY
