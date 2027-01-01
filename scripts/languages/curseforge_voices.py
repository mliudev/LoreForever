#!/usr/bin/env python3
"""What goes to CurseForge besides the add-on: the narration projects in release/curseforge.json, and the add-on's own
file without them. The public repo's release workflow runs it (its curseforge and curseforge-voices jobs).

Translation projects use `upload --from-release --languages`: their ZIPs come from the "languages" release, where
publish-language-packs.sh puts them with manifest.json, each pack's own version (they ship on their own, never with an
add-on release). The CurseForge languages workflow checks each one against the live add-on's data (the checkout's
core) and keeps its upload record in languages.json, separately from narration's voices.json. Default uploads select
narration only.

CurseForge's WoW site takes one file per project (additional files are refused, errorCode 1011), and its upload API
refuses files over about 500 MB (Cloudflare answers 413; 0.7.0's 701 MB zip got one). So each narrator is two
projects, its stories and its quest dialogue, and each project's file is some add-on folders of a release zip, byte
for byte. A project needs Lore Forever, and the CurseForge app installs that along with it. A project without an id
yet is skipped, so nothing uploads until it exists, and so is a paused one (narration taken back until it's recorded
again: "paused": true, never live).

A project uploads only when the narration in it changed since its last upload: CurseForge refuses an unchanged
re-upload, and players shouldn't download the same recordings with every release. Its files are fingerprinted with
the .toc files' "## Version:" lines left out (every release stamps the core's version into them), and each project's
last upload is recorded in voices.json on the public repo's "curseforge" release. Version numbers still follow the
core ("Lore Forever female narrator 0.7.0" is the narration that came with Lore Forever 0.7.0), and an older upload
keeps working with a newer add-on: a recording whose text has changed since just doesn't play. Projects only upload
with the newest release, never from a rebuild of an older tag.

Once a project is live (approved by CurseForge), the add-on's own file leaves its folders out and lists it as a
required or optional dependency. The app installs required dependencies with the add-on. Quest dialogue is always
optional and excluded from the add-on's file, even before its project is live. Other bundled narration stays until
its project is live, unless that would put the file over the limit; live required LoreForever.zip starter projects
must already be uploaded in voices.json with a matching folder fingerprint (upload --dir <dir> --only-main) or
`core` fails closed before stripping them. A project with "min_days" uploads a change at most that often (its first
upload never waits), so its players re-download it less.

A "bundle" project (a narrator's Complete, 10/26) holds no narration: its file is one small add-on folder with only a
.toc, made here, and it requires that narrator's story projects, so one click in the CurseForge app installs them all
(Spoken does the same). The .toc's Notes name the projects it brings that are live, so its file changes, and uploads
again, when another one goes live. It has no 'from' and nothing in it plays: the add-on doesn't read it.

  curseforge_voices.py core ZIP OUTDIR        the add-on's file: OUTDIR/<ZIP's name> without the folders that go to
                                              CurseForge on their own, OUTDIR/relations.json for its upload's
                                              "relations", OUTDIR/notes.md for its changelog (maybe empty). With
                                              core_upload "manual" in release/curseforge.json, only OUTDIR/manual
                                              (ZIP's size in MB): one package goes up by hand (see package)
  curseforge_voices.py package DIR OUT        that package, from the release's zips in DIR: the main zip and the
                                              female narrator's narration bundle, merged, excluding quest dialogue; without her
                                              only if that's over the website's 2 GB
  curseforge_voices.py upload --from-release  the projects' files from the zips of release $TAG (default: the newest);
                                              uploads the ones that changed and records them. Needs CF_API_TOKEN, and
                                              GH_TOKEN and GH_REPO for gh. $VERSION defaults to the tag's.
  curseforge_voices.py upload --dir DIR       the same from the zips in DIR (a local build)
  TAG=voices curseforge_voices.py upload --from-release   narration released on its own (scripts/release-narration.sh):
                                              each project at its newest file's version, from the newest
                                              narration-<version>.json on the "voices" release
  ... --dry-run [--state FILE]                only prints what would upload, with each upload's metadata

Standard library only, plus curl, gh and (if there) zip: the public repo's workflows run it.
"""

import argparse
import concurrent.futures
import contextlib
import hashlib
import http.client
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import threading
import time
import urllib.error
import urllib.request
import zipfile
from datetime import datetime, timedelta, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CONFIG = ROOT / "release" / "curseforge.json"
CORE_TOC = ROOT / "addon" / "LoreForever" / "LoreForever.toc"
API = "https://wow.curseforge.com/api"
CORE_ID, CORE_SLUG = 1715510, "lore-forever"
MAIN_ZIP = "LoreForever.zip"   # the release's main download, the add-on's own file's source
# The default voice the main download bundles: a project of its own must be required, or the add-on's file would drop
# it without the CurseForge app installing it, and players would lose their narrator.
DEFAULT_VOICE = {
    "LoreForever_Voice_Default",
    "LoreForever_Voice_Default_Alliance",
    "LoreForever_Voice_Default_Horde",
    "LoreForever_Voice_QuestGivers_Start",
}
CAP = 480 * 1024 * 1024      # under CurseForge's upload limit (about 500 MB; 0.6.0's 388 MB went through)
WEB_CAP = 2 * 1000 ** 3      # what the website takes by hand (2 GB), for core_upload "manual"
PACKAGE_WITH = ["LoreForever_Voice_Female-complete.zip"]   # merged into the main zip for that one package
FOREVER = 88568              # CurseForge's "Forever" game version type
SITE = "https://loreforeverwow.com"
STATE_TAG, STATE_FILE = "curseforge", "voices.json"
STATE_NOTES = ("Bookkeeping for the release workflow, not a download. voices.json and languages.json record the last "
               "uploads of narration and translation projects on CurseForge, so unchanged packs aren't uploaded again "
               "(scripts/curseforge_voices.py).")
VERSION_LINE = re.compile(rb"^## Version:[^\n]*(\n|$)", re.M)
RELEASE_TAG = re.compile(r"^v(\d+)\.(\d+)\.(\d+)$")
MB = 1024 * 1024


class Failure(Exception):
    pass


def sources(project: dict, version: str | None = None) -> list[str]:
    """The release zips a project's folders come from ('from': one name, or a list; none for a bundle or packager_repo)."""
    if project.get("bundle") or (project.get("packager_repo") and project.get("from") is None):
        return []
    names = [project["from"]] if isinstance(project["from"], str) else list(project["from"])
    return [s.format(v=version) for s in names] if version else names


def language_project(project: dict) -> bool:
    return all(f.startswith("LoreForever_Lang_") for f in project["folders"])


def is_main_zip_project(project: dict) -> bool:
    """True for starter voice projects whose folders are sliced from the add-on's main release zip (LoreForever.zip)."""
    return MAIN_ZIP in sources(project)


def project_locale(project: dict) -> str | None:
    """A translation project's pack id, its key in the languages manifest (LoreForever_Lang_deDE -> deDE; a second pack
    of a language, LoreForever_Lang_ruRU_LF -> ruRU-lf, lore.i18n.pack_name), so each listing gets only its own pack."""
    m = re.fullmatch(r"LoreForever_Lang_([a-z]{2}[A-Z]{2})(?:_([A-Z]{2,8}))?", project["folders"][0]) \
        if project.get("folders") else None
    return m and m[1] + (f"-{m[2].lower()}" if m[2] else "")


def validate_translation(zip_path: Path, project: dict, version: str, *, toc: Path | None = None) -> None:
    """A translation must be the pack's released version, built for the checkout's core data (the live add-on's),
    before it can reach CurseForge."""
    index = (toc or CORE_TOC).parent / "Data" / "Index.lua"
    match = re.search(r'ns\.DB\s*=\s*\{\s*version\s*=\s*"([^"]+)"', index.read_text(encoding="utf-8"))
    if not match:
        raise Failure("core has no data version")
    with zipfile.ZipFile(zip_path) as z:
        for folder in project["folders"]:
            text = z.read(f"{folder}/{folder}.toc").decode("utf-8")
            fields = dict(re.findall(r"^## ([\w-]+):[ \t]*(.*?)\r?$", text, re.M))
            if fields.get("Version") != version or fields.get("X-LoreForever-DataVersion") != match.group(1):
                raise Failure(f"{folder}: isn't version {version} built for this add-on's data ({match.group(1)}); "
                              "publish it again: scripts/publish-language-packs.sh")


def quest_dialogue(folder: str) -> bool:
    """Quest dialogue folders that players install deliberately, including language and quest giver packs."""
    return bool(re.fullmatch(r"LoreForever_Voice_QuestGivers[234]?", folder)) or bool(re.fullmatch(
        r"LoreForever_Voice_(Default|Female)_Quests[234]?(?:_[a-z]{2}[A-Z]{2})?", folder))


def own_locale_packs(path: Path | None = None) -> dict[str, str]:
    """Client locale -> our own unfrozen i18n pack id from release/curseforge.json (stdlib-only for public workflows)."""
    cfg = path or CONFIG
    raw = json.loads(cfg.read_text(encoding="utf-8")).get("own_locale_pack")
    if raw is None:
        return {}
    if not isinstance(raw, dict) or not all(isinstance(k, str) and isinstance(v, str) and k and v for k, v in raw.items()):
        raise Failure(f"{cfg.name}: own_locale_pack must map non-empty locale strings to pack ids")
    return dict(raw)


def own_pack_name(locale: str, packs: dict[str, str] | None = None) -> str:
    """Language add-on folder for our own pack of a client locale (ruRU -> LoreForever_Lang_ruRU_LF)."""
    mapping = own_locale_packs() if packs is None else packs
    loc, _, name = mapping.get(locale, locale).partition("-")
    return f"LoreForever_Lang_{loc}" + (f"_{name.upper()}" if name else "")


def load_config(path: Path | None = None) -> list[dict]:
    """The projects in release/curseforge.json, checked."""
    path = path or CONFIG
    own_locale_packs(path)
    projects = json.loads(path.read_text(encoding="utf-8")).get("projects")
    if not isinstance(projects, list):
        raise Failure(f"{path.name}: no 'projects' list")
    keys = [p.get("key") for p in projects]
    for p in projects:
        name = p.get("key") or p
        for k in ("key", "name", "about", "file"):
            if not isinstance(p.get(k), str) or not p[k].strip():
                raise Failure(f"{path.name}: {name} needs '{k}'")
        if "{v}" not in p["file"]:
            raise Failure(f"{path.name}: {name}'s 'file' needs {{v}} for the version")
        if type(p.setdefault("bundle", False)) is not bool:
            raise Failure(f"{path.name}: {name}'s 'bundle' is true or false")
        packager_repo = p.get("packager_repo")
        if packager_repo is not None:
            if not isinstance(packager_repo, str) or not re.fullmatch(r"[A-Za-z0-9._-]+/[A-Za-z0-9._-]+", packager_repo):
                raise Failure(f"{path.name}: {name}'s 'packager_repo' must be 'owner/repo', not {packager_repo!r}")
            if p["bundle"] or p.get("handover") or p.get("core") != "optional":
                raise Failure(f"{path.name}: {name}: 'packager_repo' must be an optional non-bundle project without 'handover'")
        src = p.get("from")
        if p["bundle"]:
            if src is not None or p.get("handover") or not p.get("requires") or p.get("core") != "optional" or not (
                    isinstance(p.get("folders"), list) and len(p["folders"]) == 1
                    and re.fullmatch(r"LoreForever_Complete_\w+", str(p["folders"][0]))):
                raise Failure(f"{path.name}: {name} is a bundle: one folder LoreForever_Complete_<narrator>, no 'from' "
                              "or 'handover', optional for the core, and the projects it brings in 'requires'")
        elif packager_repo is not None:
            if src is not None and not ((isinstance(src, str) and src.endswith(".zip")) or (isinstance(src, list) and src and all(
                    isinstance(s, str) and s.endswith(".zip") for s in src) and len(set(src)) == len(src))):
                raise Failure(f"{path.name}: {name}'s 'from' must be omitted or a release zip")
        elif not ((isinstance(src, str) and src.endswith(".zip")) or (isinstance(src, list) and src and all(
                isinstance(s, str) and s.endswith(".zip") for s in src) and len(set(src)) == len(src))):
            raise Failure(f"{path.name}: {name}'s 'from' is a release zip, like LoreForever.zip, or a list of them")
        p.setdefault("suggests", [])
        if not (isinstance(p["suggests"], list) and all(s in keys and s != p["key"] for s in p["suggests"])):
            raise Failure(f"{path.name}: {name}'s 'suggests' names other projects' keys")
        folders = p.get("folders")
        if not p["bundle"] and not (isinstance(folders, list) and folders and all(isinstance(f, str) and re.fullmatch(
                r"LoreForever_(?:Voice_\w+|Lang_[a-z]{2}[A-Z]{2}(?:_[A-Z]{2,8})?)", f) for f in folders)):
            raise Failure(f"{path.name}: {name}'s 'folders' are add-on folders, like LoreForever_Voice_Female")
        if p.get("core") not in ("required", "optional"):
            raise Failure(f"{path.name}: {name}'s 'core' is required or optional")
        if any(f.startswith("LoreForever_Lang_") for f in folders):
            if not language_project(p) or p["core"] != "optional":
                raise Failure(f"{path.name}: {name}: translations must be a separate optional project")
        if any(quest_dialogue(f) for f in folders) and p["core"] != "optional":
            raise Failure(f"{path.name}: {name}: quest dialogue must be optional for the core")
        if any(f in DEFAULT_VOICE for f in folders) and p["core"] != "required":
            raise Failure(f"{path.name}: {name}: the default voice must be required, so the CurseForge app installs "
                          "it with the add-on")
        if not (isinstance(p.get("requires"), list) and all(r in keys and r != p["key"] for r in p["requires"])):
            raise Failure(f"{path.name}: {name}'s 'requires' names other projects' keys")
        pid, slug = p.get("id"), p.get("slug")
        if pid is not None and not (type(pid) is int and pid > 0):
            raise Failure(f"{path.name}: {name}'s id must be a project number or null, not {pid!r}")
        if pid == CORE_ID or slug == CORE_SLUG:
            raise Failure(f"{path.name}: {name}: that's the add-on's own project")
        if slug is not None and not (isinstance(slug, str) and re.fullmatch(r"[a-z0-9]+(-[a-z0-9]+)*", slug)):
            raise Failure(f"{path.name}: {name}'s slug must be the project's address, like lore-forever-x")
        if type(p.get("live")) is not bool:
            raise Failure(f"{path.name}: {name}'s 'live' is true or false")
        if p["live"] and not (pid and slug):
            raise Failure(f"{path.name}: {name} is live, so it needs its id and slug")
        if not (type(p.setdefault("min_days", 0)) is int and p["min_days"] >= 0):
            raise Failure(f"{path.name}: {name}'s 'min_days' is a number of days")
        if type(p.setdefault("paused", False)) is not bool:
            raise Failure(f"{path.name}: {name}'s 'paused' is true or false")
        if p["paused"] and p["live"]:
            raise Failure(f"{path.name}: {name} is paused, so it isn't live (the add-on's file mustn't name it)")
        has_r2_version = "r2_version" in p
        if has_r2_version:
            r2_ver = p["r2_version"]
            if not isinstance(r2_ver, str) or not r2_ver.strip() or r2_ver != r2_ver.strip():
                raise Failure(f"{path.name}: {name}'s 'r2_version' must be a non-empty string")
            if r2_ver in (".", "..") or "/" in r2_ver or "\\" in r2_ver or "{v}" in r2_ver or any(c.isspace() for c in r2_ver):
                raise Failure(f"{path.name}: {name}'s 'r2_version' is invalid: {r2_ver!r}")
            if p["bundle"] or language_project(p) or packager_repo is not None:
                raise Failure(f"{path.name}: {name}: 'r2_version' is only for narration projects, not bundles, translations, or packager_repo")
            from_names = [src] if isinstance(src, str) else list(src)
            if any("{v}" in s for s in from_names):
                raise Failure(f"{path.name}: {name}: 'r2_version' requires literal 'from' filenames without {{v}}")
        if "sha256" in p:
            if not has_r2_version:
                raise Failure(f"{path.name}: {name}'s 'sha256' requires 'r2_version'")
            from_names = [src] if isinstance(src, str) else list(src)
            sha = p["sha256"]
            if isinstance(sha, str):
                if len(from_names) != 1:
                    raise Failure(f"{path.name}: {name} has multiple 'from' zips, so 'sha256' must map each filename to its digest")
                if not re.fullmatch(r"[0-9a-fA-F]{64}", sha):
                    raise Failure(f"{path.name}: {name}'s 'sha256' must be a 64-char hex digest")
            elif isinstance(sha, dict):
                if set(sha.keys()) != set(from_names):
                    raise Failure(f"{path.name}: {name}'s 'sha256' keys must match 'from' filenames")
                for fname, digest in sha.items():
                    if not isinstance(digest, str) or not re.fullmatch(r"[0-9a-fA-F]{64}", digest):
                        raise Failure(f"{path.name}: {name}'s 'sha256' for {fname} must be a 64-char hex digest")
            else:
                raise Failure(f"{path.name}: {name}'s 'sha256' must be a 64-char hex string or a filename->digest map")
    for k in ("key", "name", "id", "slug"):
        seen = [p[k] for p in projects if p.get(k) is not None]
        if len(seen) != len(set(seen)):
            raise Failure(f"{path.name}: two projects have the same {k}")
    folders = [f for p in projects for f in p["folders"]]
    if len(folders) != len(set(folders)):
        raise Failure(f"{path.name}: a folder can only belong to one project")
    # "handover": {key: [folders]}: folders that moved to project `key` stay in this project's file until `key` is live,
    # then leave it, and this project requires `key`, so the CurseForge app installs it for everyone who has this one
    # and no player loses a recording on the way (the female narrator's Alliance lands, 10/26).
    by_key = {p["key"]: p for p in projects}
    for p in projects:
        handover = p.setdefault("handover", {})
        if not (isinstance(handover, dict) and all(k in by_key and k != p["key"] and isinstance(fs, list) and fs
                                                   and all(f in by_key[k]["folders"] for f in fs)
                                                   for k, fs in handover.items())):
            raise Failure(f"{path.name}: {p['key']}'s 'handover' maps other projects' keys to folders of theirs")
        if any(p["key"] in by_key[k]["requires"] for k in handover):
            raise Failure(f"{path.name}: {p['key']} will require the project it hands folders to, so that one "
                          "mustn't require it back")
        if any(p["key"] in by_key[k]["requires"] for k in p["requires"]):
            raise Failure(f"{path.name}: {p['key']} and a project it requires require each other: one suggests the "
                          "other instead (the female narrator brings her Horde lands, 10/26)")
        if any(by_key[k]["bundle"] for k in p["requires"] + p["suggests"]):
            raise Failure(f"{path.name}: {p['key']} names a bundle: nothing requires or suggests one")
    for p in projects:
        for k, fs in p["handover"].items():
            if by_key[k]["live"]:
                p["requires"] = p["requires"] + [k] * (k not in p["requires"])
            else:
                p["folders"] = p["folders"] + [f for f in fs if f not in p["folders"]]
    return projects


def unsynced_paused_projects(local_projects: list[dict], public_projects: list[dict]) -> list[str]:
    """Return keys (in local order) of locally paused projects that are still unpaused in public_projects."""
    public_by_key = {p["key"]: p for p in public_projects if isinstance(p, dict) and p.get("key")}
    return [
        p["key"]
        for p in local_projects
        if isinstance(p, dict)
        and p.get("key")
        and bool(p.get("paused")) is True
        and p["key"] in public_by_key
        and not public_by_key[p["key"]].get("paused")
    ]


# --- zips ----------------------------------------------------------------------------------------------------------

def tops(zip_path: Path) -> list[str]:
    """The zip's top-level folders, in zip order."""
    with zipfile.ZipFile(zip_path) as z:
        return list(dict.fromkeys(n.split("/")[0] for n in z.namelist() if "/" in n))


def subset(src: Path, out: Path, keep: list[str] | None = None, drop: list[str] | None = None) -> Path:
    """`out`: `src` with only the top-level folders in `keep`, or without those in `drop`; the files that stay are
    byte for byte the same (zip -d), or the same contents where zip isn't installed."""
    have = tops(src)
    if keep is not None:
        missing = [f for f in keep if f not in have]
        if missing:
            raise Failure(f"{src.name} has no {', '.join(missing)}")
        drop = [f for f in have if f not in keep]
    drop = [f for f in (drop or []) if f in have]
    out.parent.mkdir(parents=True, exist_ok=True)
    out.unlink(missing_ok=True)
    if shutil.which("zip"):
        shutil.copyfile(src, out)
        if drop:
            run(["zip", "-q", "-d", str(out), *[f"{f}/*" for f in drop]])
        return out
    with zipfile.ZipFile(src) as zin, zipfile.ZipFile(out, "w") as zout:
        for info in zin.infolist():
            if info.filename.split("/")[0] not in drop:
                zout.writestr(info, zin.read(info))
    return out


def fingerprint(zip_path: Path) -> str:
    """The zip's files, names and contents, as one sha256; .toc files without their ## Version line."""
    h = hashlib.sha256()
    with zipfile.ZipFile(zip_path) as z:
        for info in sorted(z.infolist(), key=lambda i: i.filename):
            if info.is_dir():
                continue
            data = z.read(info)
            if info.filename.lower().endswith(".toc"):
                data = VERSION_LINE.sub(b"", data)
            h.update(hashlib.sha256(info.filename.encode()).digest() + hashlib.sha256(data).digest())
    return h.hexdigest()



def source_fingerprints(projects: list[dict], files: dict[str, Path], version: str) -> dict:
    """Fingerprint each project's exact selected files without repacking its immutable source archives."""
    packs = own_locale_packs()
    result = {}
    for project in projects:
        wanted = sources(project, version)
        have = [n for n in wanted if n in files]
        entries, found = {}, set()
        for archive in have:
            with zipfile.ZipFile(files[archive]) as z:
                available = {i.filename.split('/')[0] for i in z.infolist() if not i.is_dir()}
                keep = set(project['folders']) & available
                found.update(keep)
                locales = {m.group(1) for f in keep if (m := re.search(r'_([a-z]{2}[A-Z]{2})$', f))}
                keep.update(own_pack_name(loc, packs) for loc in locales if own_pack_name(loc, packs) in available)
                for info in z.infolist():
                    if info.is_dir() or info.filename.split('/')[0] not in keep:
                        continue
                    data = z.read(info)
                    if info.filename.lower().endswith('.toc'):
                        data = VERSION_LINE.sub(b'', data)
                    digest = hashlib.sha256(data).digest()
                    if info.filename in entries and entries[info.filename] != digest:
                        raise Failure('Conflicting source file: ' + info.filename)
                    entries[info.filename] = digest
        if not entries or (len(have) == len(wanted) and set(project['folders']) - found):
            continue   # the ordinary preparation path reports absent/missing packs
        h = hashlib.sha256()
        for filename, digest in sorted(entries.items()):
            h.update(hashlib.sha256(filename.encode()).digest() + digest)
        result[str(project['id'])] = {'key': project['key'], 'folders': sorted(project['folders']),
                                     'sources': wanted, 'archives': have, 'fingerprint': h.hexdigest()}
    return result


def release_fingerprints(tag: str) -> dict:
    """Read only a small server-digest-verified catalog; old releases keep their existing preparation path."""
    repo = os.environ.get('GH_REPO', 'mliudev/LoreForever')
    release = json.loads(run(['gh', 'api', f'repos/{repo}/releases/tags/{tag}']).stdout)
    remote = {a['name']: a for a in release['assets']}
    asset = remote.get('release-manifest.json')
    if asset is None:
        return {}
    body = run(['gh', 'release', 'download', tag, '-R', repo, '-p', 'release-manifest.json', '-O', '-']).stdout
    if asset.get('digest') != 'sha256:' + hashlib.sha256(body.encode()).hexdigest():
        raise Failure('Release fingerprint manifest digest differs')
    manifest = json.loads(body)
    bound = manifest.get('binding', {})
    if (manifest.get('version'), bound.get('tag'), bound.get('repository')) != (1, tag, repo) or release.get('draft'):
        raise Failure('Release fingerprint catalog binding differs')
    rows = {r['name']: r for r in manifest['assets']}
    for n, r in rows.items():
        actual = remote.get(n, {})
        if (actual.get('state'), actual.get('size'), actual.get('digest')) != ('uploaded', r['bytes'], 'sha256:' + r['sha256']):
            raise Failure('Release fingerprint source asset differs: ' + n)
    return {'projects': manifest['curseforge'], 'assets': rows}


def unchanged_projects(projects: list[dict], catalog: dict, state: dict, version: str) -> list[dict]:
    """Accepted file IDs stay intact, including files still awaiting moderation."""
    unchanged = []
    for p in projects:
        entry = catalog.get('projects', {}).get(str(p['id']), {})
        last = state.get(str(p['id']), {})
        if (entry.get('key'), entry.get('folders'), entry.get('sources')) != (p['key'], sorted(p['folders']), sources(p, version)):
            continue
        if not entry.get('archives') or any(n not in catalog.get('assets', {}) for n in entry['archives']):
            continue
        if (type(last.get('file')) is int and last['file'] > 0 and last.get('fingerprint') == entry.get('fingerprint')):
            unchanged.append({'project': p, 'action': 'unchanged', 'last': last, 'fingerprint': entry['fingerprint']})
    return unchanged

def contents(zip_path: Path) -> list[tuple[str, str, int]]:
    """[(folder, its .toc's title, recordings)] for each add-on folder in the zip, in zip order."""
    titles, counts = {}, {}
    with zipfile.ZipFile(zip_path) as z:
        for name in z.namelist():
            parts = name.split("/")
            folder = parts[0]
            counts.setdefault(folder, 0)
            if len(parts) >= 3 and parts[1] == "Audio" and parts[-1]:
                counts[folder] += 1
            elif parts[1:] == [f"{folder}.toc"]:
                m = re.search(r"^## Title:[ \t]*(.+?)[ \t]*\r?$", z.read(name).decode("utf-8", "replace"), re.M)
                if m:
                    titles[folder] = m.group(1)
    return [(f, titles.get(f, f), n) for f, n in counts.items()]


# --- the add-on's own file -----------------------------------------------------------------------------------------

def core_upload(path: Path | None = None) -> str:
    """How the add-on's own file gets to CurseForge (release/curseforge.json's core_upload): "auto", the release
    workflow uploads it, leaving out what doesn't fit under the API's limit; or "manual", one package, the whole
    release zip, uploaded by hand on the website, which takes up to 2 GB (the API about 500 MB)."""
    path = path or CONFIG
    mode = json.loads(path.read_text(encoding="utf-8")).get("core_upload", "auto")
    if mode not in ("auto", "manual"):
        raise Failure(f"{path.name}: core_upload is auto or manual, not {mode!r}")
    return mode


def core(zip_path: Path, outdir: Path, projects: list[dict]) -> tuple[Path, dict, str]:
    """The add-on's file for CurseForge (from the release's main zip, `zip_path`), its upload's relations and the lines
    for its changelog."""
    mine = [p for p in projects if MAIN_ZIP in sources(p)]
    live = [p for p in mine if p["live"]]
    dialogue = [f for f in tops(zip_path) if quest_dialogue(f)]
    out = subset(zip_path, outdir / zip_path.name, drop=dialogue + [f for p in live for f in p["folders"]])
    notes = []
    if out.stat().st_size > CAP:
        later = [p for p in mine if not p["live"]]
        if later:
            size = out.stat().st_size
            out = subset(zip_path, out, drop=dialogue + [f for p in live + later for f in p["folders"]])
            print(f"::warning::{size // MB} MB is over CurseForge's upload limit: uploading "
                  f"{out.stat().st_size // MB} MB, without {', '.join(f for p in later for f in p['folders'])}")
            notes.append("Too big for CurseForge's file limit, so this download leaves out: "
                         + "; ".join(p["about"] for p in later) + f". Get the full download at {SITE}")
        if out.stat().st_size > CAP:
            raise Failure(f"{out.stat().st_size // MB} MB{' without them' if later else ''} is over CurseForge's "
                          "upload limit. Give another pack a project of its own in release/curseforge.json.")
    relations = {"projects": [{"slug": p["slug"], "type": ("optionalDependency" if any(
        quest_dialogue(f) for f in p["folders"]) else f"{p['core']}Dependency")} for p in projects if p["live"]]}
    return out, relations, "".join(f"\n{n}\n" for n in notes)


# --- the projects' own files ---------------------------------------------------------------------------------------

def _legacy_built_for(version: str) -> str | None:
    """Only legacy coupled 4-part pack versions (< 2.0.0, e.g. 1.45.0.2) encode core in their first 3 segments."""
    parsed = parse_version(version)
    if parsed and len(parsed) == 4 and parsed[0] < 2:
        return ".".join(str(x) for x in parsed[:3])
    return None


def _entry_built_for(entry: dict | None, doc: dict | None = None, *, fallback_version: str = "",
                     toc: Path | None = None) -> str | None:
    for src in (entry, doc):
        if isinstance(src, dict):
            for key in ("built_for", "core"):
                raw = src.get(key)
                if isinstance(raw, str):
                    cleaned = raw.strip().removeprefix("v")
                    p = parse_version(cleaned)
                    if p and len(p) == 3:
                        return ".".join(str(x) for x in p)
    legacy = _legacy_built_for(fallback_version)
    if legacy:
        return legacy
    core_toc = toc or CORE_TOC
    if core_toc.is_file():
        try:
            v = toc_field(core_toc, "Version").strip().removeprefix("v")
            p = parse_version(v)
            if p and len(p) == 3:
                return ".".join(str(x) for x in p)
        except Failure:
            pass
    return None


def changelog(version: str, parts: list[tuple[str, str, int]], before: dict | None, *,
              built_for: str | None = None) -> str:
    """The upload's notes: what's in it, with the change in each part's count since the last upload."""
    if all(f.startswith("LoreForever_Lang_") for f, _, _ in parts):
        target = built_for or _legacy_built_for(version)
        heading = (f"Translations update {version}, for Lore Forever {target}." if target and version != target
                   else f"Translations for Lore Forever {version}.")
        return "\n".join([heading, "",
                          *[f"- {title}" for _, title, _ in parts], "",
                          "Needs Lore Forever (the CurseForge app installs it too). In game, type /reload after "
                          "installing, then choose your language in Options."])
    total = sum(n for _, _, n in parts)
    heading = (f"Narration {version} (for Lore Forever {built_for}): {total:,} recordings."
               if built_for and version != built_for
               else f"Narration for Lore Forever {version}: {total:,} recordings.")
    lines = [heading, ""]
    for folder, title, n in parts:
        was = (before or {}).get(folder)
        diff = "" if was is None or was == n else f" ({n - was:+,})"
        lines.append(f"- {title}: {n:,}{diff}")
    lines += ["", "Needs Lore Forever (the CurseForge app installs it too). In game, type /reload after installing, "
                  "then choose your voices in Options > Narration voices."]
    return "\n".join(lines)


def bundle_changelog(project: dict, projects: list[dict]) -> str:
    """A bundle's notes: the projects it brings."""
    return "\n".join([f"Installs {project['about']}:", "", *[f"- {p['name']}" for p in brings(project, projects)], "",
                      "The CurseForge app installs them, and Lore Forever, with this one. In game, type /reload, then "
                      "choose your voices in Options > Narration voices."])


def relations(project: dict, projects: list[dict]) -> dict:
    """The add-on, the projects it requires and the ones it suggests (CurseForge's optional dependencies: listed, not
    installed with it), each only once it's live (a file can only name an approved project)."""
    by_key = {p["key"]: p for p in projects}
    # A project the add-on requires names it back as optional: two files requiring each other is a loop the app needn't
    # resolve, and the add-on's file already brings this one.
    rel = [{"slug": CORE_SLUG, "type": "optionalDependency" if project["core"] == "required" else "requiredDependency"}]
    for kind, keys in (("requiredDependency", project["requires"]), ("optionalDependency", project.get("suggests", []))):
        rel += [{"slug": by_key[k]["slug"], "type": kind} for k in keys if by_key[k]["live"]]
    return {"projects": rel}


def metadata(project: dict, projects: list[dict], version: str, game_version: int, notes: str) -> dict:
    return {
        "displayName": project["file"].format(v=version),
        "gameVersions": [game_version],
        "releaseType": "release",
        "changelog": notes,
        "changelogType": "markdown",
        "relations": relations(project, projects),
    }


def merge(parts: list[Path], out: Path, drop: list[str] | None = None) -> Path:
    """Merge packages without duplicate translation files or any `drop` folders."""
    out.unlink(missing_ok=True)
    seen = {}
    with zipfile.ZipFile(out, "w") as zout:
        for part in parts:
            with zipfile.ZipFile(part) as zin:
                for info in zin.infolist():
                    if info.filename.split("/")[0] in (drop or []):
                        continue
                    data = zin.read(info)
                    digest = hashlib.sha256(data).digest()
                    if info.filename in seen:
                        if seen[info.filename] != digest:
                            raise Failure(f"conflicting shared file {info.filename} in {part.name}")
                        continue
                    seen[info.filename] = digest
                    zout.writestr(info, data)
    return out


def brings(project: dict, projects: list[dict]) -> list[dict]:
    """The live projects a bundle requires, in its order: what installing it brings."""
    by_key = {p["key"]: p for p in projects}
    return [by_key[k] for k in project["requires"] if by_key[k]["live"]]


def bundle_file(project: dict, projects: list[dict], out: Path, version: str, *, toc: Path | None = None) -> Path:
    """A bundle's file: its one folder with only a .toc, load-on-demand with nothing to load, whose Notes name the live
    projects it brings (so it changes, and goes up again, when one more goes live)."""
    folder = project["folders"][0]
    core_toc = toc or CORE_TOC
    toc_text = "\n".join([
        f"## Interface: {toc_field(core_toc, 'Interface')}",
        f"## Title: {project['name']}",
        f"## Notes: Installs {project['about']}: " + ", ".join(p["name"] for p in brings(project, projects)) + ".",
        f"## Author: {toc_field(core_toc, 'Author')}",
        f"## Version: {version}",
        "## Dependencies: LoreForever",
        "## LoadOnDemand: 1",
        ""])
    out.parent.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr(zipfile.ZipInfo(f"{folder}/{folder}.toc", (1980, 1, 1, 0, 0, 0)), toc_text.encode("utf-8"))
    return out


def prepare(projects: list[dict], source_dir: Path, work: Path, version: str,
            every: list[dict] | None = None, *, toc: Path | None = None) -> list[dict]:
    """Each project with an id: its file (its folders, from its release zips), or why there isn't one. A release
    without any of the project's zips is "absent" (a pack is only built once its folder exists), not an error; with
    some of them, the file has the folders those hold. A bundle's file is made here, once one project it brings is live.
    `every` is the whole config: a bundle looks up what it brings there, since `projects` may hold only the changed
    ones (1.0.0's upload failed on a bundle whose female-horde project hadn't changed)."""
    every = every or projects
    packs = own_locale_packs()
    steps = []
    for p in projects:
        if not p.get("id") or p.get("packager_repo"):
            continue
        if p.get("bundle"):
            if brings(p, every):
                steps.append({"project": p, "zip": bundle_file(p, every, work / f"{p['folders'][0]}-{version}.zip",
                                                               version, toc=toc)})
            else:
                steps.append({"project": p, "absent": "none of the projects it brings is live yet"})
            continue
        source_names = sources(p, version)
        have = [source_dir / s for s in source_names if (source_dir / s).is_file()]
        if not have:
            steps.append({"project": p, "absent": f"there's no {' or '.join(source_names)} (its pack isn't built yet)"})
            continue
        out = work / f"{p['folders'][0]}-{version}.zip"
        try:
            parts = []
            for i, src in enumerate(have):
                available = tops(src)
                keep = [f for f in p["folders"] if f in available]
                if keep:
                    # Translations are shared installation data, not uniquely owned voice folders. New foreign
                    # component zips include their matching language add-on. Older releases did not (their main
                    # zip already carried it), so an absent language folder remains backwards compatible.
                    locales = {m.group(1) for f in keep if (m := re.search(r"_([a-z]{2}[A-Z]{2})$", f))}
                    keep += [own_pack_name(loc, packs) for loc in sorted(locales)
                             if own_pack_name(loc, packs) in available and own_pack_name(loc, packs) not in keep]
                    parts.append(subset(src, work / f"part{i}-{out.name}", keep=keep))
            found = {f for part in parts for f in tops(part)}
            lacking = [f for f in p["folders"] if f not in found]
            if lacking and len(have) == len(sources(p)):
                raise Failure(f"{', '.join(sources(p))} hold no {', '.join(lacking)}")
            if not parts:
                raise Failure(f"{', '.join(s.name for s in have)} hold none of {', '.join(p['folders'])}")
            if len(parts) == 1:
                parts[0].replace(out)
            else:
                merge(parts, out)
                for part in parts:
                    part.unlink()
            if language_project(p):
                validate_translation(out, p, version, toc=toc)
        except Failure as e:
            steps.append({"project": p, "error": str(e)})
            continue
        if out.stat().st_size > CAP:
            steps.append({"project": p, "error": f"{out.stat().st_size // MB} MB is over CurseForge's upload limit; "
                                                 "split its folders into two projects"})
            continue
        steps.append({"project": p, "zip": out})
    return steps


def held_until(project: dict, last: dict | None) -> datetime | None:
    """When a changed project may upload again, for one with min_days whose last upload was sooner than that; None
    when it may upload now. A first upload (no last one, or one recorded before uploads had dates) never waits."""
    if not project.get("min_days") or not last or not last.get("at"):
        return None
    return datetime.fromisoformat(last["at"]) + timedelta(days=project["min_days"])


def parse_version(version: str | None) -> tuple[int, ...] | None:
    """Parse a dotted numeric version like '1.16.0.1' into a tuple of ints, or None."""
    if not isinstance(version, str):
        return None
    s = version.strip().removeprefix("v")
    if not re.fullmatch(r"\d+(?:\.\d+)*", s):
        return None
    return tuple(int(x) for x in s.split("."))


def is_older_version(candidate: str | None, last: dict | None) -> bool:
    """True when `last` already records a strictly newer numeric version than `candidate`."""
    cand_ver, last_ver = parse_version(candidate), parse_version((last or {}).get("version"))
    return cand_ver is not None and last_ver is not None and last_ver > cand_ver


def plan(steps: list[dict], state: dict, now: datetime | None = None, version: str | None = None) -> list[dict]:
    """Marks each prepared file upload, or older when CurseForge already holds a newer version, or unchanged
    (with its last upload) when its narration is what was sent, or held when it changed but its min_days since
    the last upload haven't passed."""
    now = now or datetime.now(timezone.utc)
    for s in steps:
        if "zip" not in s:
            s["action"] = "absent" if "absent" in s else "missing"
            continue
        s["fingerprint"], s["last"] = fingerprint(s["zip"]), state.get(str(s["project"]["id"]))
        if is_older_version(version, s["last"]):
            s["action"] = "older"
            continue
        same = bool(s["last"]) and s["last"].get("fingerprint") == s["fingerprint"]
        until = None if same else held_until(s["project"], s["last"])
        s["action"] = "unchanged" if same else "held" if until and now < until else "upload"
        if s["action"] == "held":
            s["until"] = until
    return steps


# --- the outside world: curl for CurseForge, gh for releases -------------------------------------------------------

def run(cmd: list[str], check: bool = True) -> subprocess.CompletedProcess:
    r = subprocess.run(cmd, capture_output=True, text=True)
    if check and r.returncode != 0:
        raise Failure(f"{' '.join(cmd[:3])} failed: {(r.stderr or r.stdout).strip()}")
    return r


def toc_field(toc: Path, field: str) -> str:
    m = re.search(rf"^## {field}:[ \t]*(\S+)", toc.read_text(encoding="utf-8"), re.M)
    if not m:
        raise Failure(f"no ## {field} in {toc.name}")
    return m.group(1)


def game_version(headers: Path, toc: Path | None = None) -> int:
    """CurseForge's id for the core's game version (## Interface 16001 -> Forever 1.60.1), or the newest Forever one."""
    iface = toc_field(toc or CORE_TOC, "Interface")
    name = f"{int(iface[:-4])}.{int(iface[-4:-2])}.{int(iface[-2:])}"
    out = run(["curl", "-sSf", "--retry", "3", "-H", f"@{headers}", f"{API}/game/wow/versions"]).stdout
    forever = [v for v in json.loads(out) if v.get("gameVersionTypeID") == FOREVER]
    exact = [v for v in forever if v.get("name") == name]
    if exact:
        return exact[0]["id"]
    if not forever:
        raise Failure("CurseForge lists no Forever game versions")
    newest = max(forever, key=lambda v: v["id"])
    print(f"::warning::CurseForge has no Forever version {name}; tagging the newest one, {newest['name']}")
    return newest["id"]


def upload(project: dict, zip_path: Path, meta: dict, headers: Path) -> int:
    with tempfile.TemporaryDirectory() as tmp:
        meta_path, out = Path(tmp, "metadata.json"), Path(tmp, "result.json")
        meta_path.write_text(json.dumps(meta), encoding="utf-8")
        r = run(["curl", "-sS", "--retry", "3", "--retry-delay", "10", "-o", str(out), "-w", "%{http_code}",
                 "-H", f"@{headers}", "-F", f"metadata=<{meta_path}", "-F", f"file=@{zip_path}",
                 f"{API}/projects/{project['id']}/upload-file"], check=False)
        body = out.read_text(encoding="utf-8", errors="replace").strip() if out.exists() else ""
        print(body)
        if r.returncode != 0 or r.stdout.strip() != "200":
            raise Failure(f"HTTP {r.stdout.strip() or '?'} {r.stderr.strip()}".strip())
        try:
            return int(json.loads(body)["id"])
        except (ValueError, KeyError, TypeError):
            raise Failure(f"no file id in CurseForge's answer: {body[:300]}") from None


def newest_release() -> str | None:
    rows = json.loads(run(["gh", "release", "list", "--limit", "100", "--json", "tagName,name,isDraft"]).stdout)
    # The add-on's releases only: a Willo-only one ("Willo X.Y.Z", v0.31.1-v0.34.0) has no packs to upload.
    tags = [r["tagName"] for r in rows if not r["isDraft"] and RELEASE_TAG.match(r["tagName"])
            and not str(r.get("name") or "").startswith("Willo")]
    return max(tags, key=lambda t: tuple(int(x) for x in RELEASE_TAG.match(t).groups()), default=None)


def fetch(names: set[str], tag: str, folder: Path) -> None:
    """These assets of release `tag` into `folder`; one the release doesn't have is left out."""
    have = {a["name"] for a in json.loads(run(["gh", "release", "view", tag, "--json", "assets"]).stdout)["assets"]}
    for name in sorted(names & have):
        run(["gh", "release", "download", tag, "-p", name, "-D", str(folder), "--clobber"])


def load_state(state_file: str = STATE_FILE) -> dict:
    r = run(["gh", "release", "view", STATE_TAG, "--json", "assets"], check=False)
    if r.returncode != 0:
        if "not found" in r.stderr.lower():
            return {}   # nothing uploaded yet
        raise Failure(f"couldn't read the {STATE_TAG} release: {r.stderr.strip()}")
    if state_file not in [a["name"] for a in json.loads(r.stdout).get("assets", [])]:
        return {}
    return json.loads(run(["gh", "release", "download", STATE_TAG, "-p", state_file, "-O", "-"]).stdout or "{}")


def save_state(state: dict, state_file: str = STATE_FILE) -> None:
    with tempfile.TemporaryDirectory() as tmp:
        path = Path(tmp, state_file)
        path.write_text(json.dumps(state, indent=2, sort_keys=True) + "\n", encoding="utf-8")
        if run(["gh", "release", "view", STATE_TAG], check=False).returncode != 0:
            # A prerelease is never the repo's Latest, which the site's download links follow.
            run(["gh", "release", "create", STATE_TAG, "--title", "CurseForge uploads", "--prerelease",
                 "--latest=false", "--notes", STATE_NOTES])
        run(["gh", "release", "upload", STATE_TAG, str(path), "--clobber"])


def summary(line: str) -> None:
    print(line)
    if os.environ.get("GITHUB_STEP_SUMMARY"):
        with open(os.environ["GITHUB_STEP_SUMMARY"], "a", encoding="utf-8") as f:
            f.write(line + "\n\n")


# --- commands ------------------------------------------------------------------------------------------------------

def with_files(projects: list[dict], zip_path: Path, state: dict | None = None) -> list[dict]:
    """Fail-closed gate for live required CurseForge projects: every live required project must have an uploaded file
    id in voices.json, and every live required LoreForever.zip starter project's recorded fingerprint must match the
    exact folder contents of `zip_path` before core strips its folders (LOR-1889)."""
    required = [p for p in projects if p["live"] and p["core"] == "required"]
    if not required:
        return projects
    if state is None:
        state = load_state()
    required_main = [p for p in required if is_main_zip_project(p)]
    actual_fps = source_fingerprints(required_main, {MAIN_ZIP: zip_path}, "") if required_main else {}
    for p in required:
        pid = str(p["id"])
        entry = state.get(pid)
        file_id = entry.get("file") if isinstance(entry, dict) else None
        if not (type(file_id) is int and file_id > 0):
            raise Failure(
                f"{p['key']} (project {p['id']}) is live and required, but {STATE_FILE} has no uploaded CurseForge "
                f"file id; run curseforge_voices.py upload --dir <dir> --only-main before core"
            )
        if is_main_zip_project(p):
            fp_row = actual_fps.get(pid)
            actual_fp = fp_row.get("fingerprint") if isinstance(fp_row, dict) else None
            if not actual_fp:
                raise Failure(
                    f"{zip_path.name} is missing required starter folders for {p['key']} ({', '.join(p['folders'])})"
                )
            recorded_fp = entry.get("fingerprint") if isinstance(entry, dict) else None
            if not isinstance(recorded_fp, str) or recorded_fp != actual_fp:
                raise Failure(
                    f"{p['key']} (project {p['id']}) in {STATE_FILE} is stale (recorded "
                    f"{(recorded_fp or 'missing')[:12]}, {zip_path.name} has {actual_fp[:12]}); "
                    f"run curseforge_voices.py upload --dir <dir> --only-main before core"
                )
    return projects


def cmd_core(args) -> int:
    outdir = Path(args.outdir)
    zip_path = Path(args.zip)
    if core_upload() == "manual":
        size = zip_path.stat().st_size // MB
        outdir.mkdir(parents=True, exist_ok=True)
        (outdir / "manual").write_text(f"{size}\n", encoding="utf-8")
        print(f"CurseForge gets one package, {zip_path.name} ({size} MB) with the female narrator merged in "
              "(curseforge_voices.py package): upload by hand on the website (release/curseforge.json, "
              "core_upload: manual)")
        return 0
    state = json.loads(Path(args.state).read_text(encoding="utf-8")) if getattr(args, "state", None) else None
    out, rel, notes = core(zip_path, outdir, with_files(load_config(), zip_path, state=state))
    (outdir / "relations.json").write_text(json.dumps(rel) + "\n", encoding="utf-8")
    (outdir / "notes.md").write_text(notes, encoding="utf-8")
    print(f"CurseForge's copy: {out} ({out.stat().st_size // MB} MB), "
          f"{len(rel['projects'])} narration project(s) as dependencies")
    return 0


def cmd_package(args) -> int:
    """core_upload "manual": merge the main zip and female narration bundle, excluding quest dialogue.
    Over the website's 2 GB, leave out the female bundle."""
    src, out = Path(args.dir), Path(args.out)
    if not (src / MAIN_ZIP).exists():
        raise Failure(f"{src} has no {MAIN_ZIP}")
    extra = [src / n for n in PACKAGE_WITH if (src / n).exists()]
    out.parent.mkdir(parents=True, exist_ok=True)
    # Older release zips can still contain dialogue; a core package always leaves it out.
    dialogue = [f for part in [src / MAIN_ZIP, *extra] for f in tops(part) if quest_dialogue(f)]
    merge([src / MAIN_ZIP, *extra], out, drop=dialogue)
    if extra and out.stat().st_size > WEB_CAP:
        print(f"::warning::{out.stat().st_size // MB} MB is over the website's 2 GB: the package leaves out "
              f"{', '.join(p.name for p in extra)}")
        extra = []
        merge([src / MAIN_ZIP], out, drop=dialogue)
    if out.stat().st_size > WEB_CAP:
        raise Failure(f"{out.stat().st_size // MB} MB is over the website's 2 GB even without the female narrator")
    with zipfile.ZipFile(out) as z:
        bad = z.testzip()
    if bad:
        raise Failure(f"{out.name}: {bad} doesn't read back")
    print(f"CurseForge package: {out} ({out.stat().st_size // MB} MB): {MAIN_ZIP}"
          + "".join(f" + {p.name}" for p in extra) + f"; folders: {', '.join(tops(out))}")
    return 0


def cmd_upload(args) -> int:
    only_main = bool(getattr(args, "only_main", False))
    if only_main and args.languages:
        raise Failure("--only-main cannot be combined with --languages")
    toc_arg = getattr(args, "toc", None)
    toc_path = Path(toc_arg) if toc_arg else None
    if toc_path is not None and not toc_path.is_file():
        raise Failure(f"--toc file not found: {toc_path}")
    projects = load_config()
    todo = [
        p for p in projects
        if p.get("id") and not p.get("paused") and not p.get("packager_repo") and language_project(p) == args.languages
        and (not only_main or is_main_zip_project(p))
    ]
    if not todo:
        print("No matching pack project has a CurseForge id yet (release/curseforge.json); nothing to upload.")
        return 0
    token = os.environ.get("CF_API_TOKEN", "")
    if not token and not args.dry_run:
        raise Failure("CF_API_TOKEN is empty, so nothing was uploaded. Set it (gh secret set CF_API_TOKEN) and rerun "
                      "this job.")
    if args.languages:
        return upload_languages(args, todo, projects, token, toc=toc_path)
    tag = os.environ.get("TAG", "")
    if tag == NARRATION_TAG:
        if only_main:
            raise Failure("--only-main cannot be used with TAG=voices (starter packs upload with add-on releases)")
        return upload_narration(args, todo, projects, token, toc=toc_path)
    if args.from_release or not args.dry_run:
        newest = newest_release()
        tag = tag or newest or ""
        if not tag:
            raise Failure("no release to upload from")
        if not args.dry_run and newest and tag != newest:
            print(f"{tag} isn't the newest release ({newest}); narration only uploads with the newest one.")
            return 0
    version = os.environ.get("VERSION") or tag.removeprefix("v")
    if not RELEASE_TAG.match(f"v{version}"):
        raise Failure(f"no version to upload as (TAG={tag!r}, VERSION={os.environ.get('VERSION')!r})")
    state = json.loads(Path(args.state).read_text(encoding="utf-8")) if args.state else load_state(STATE_FILE)
    with tempfile.TemporaryDirectory() as tmp:
        source_dir = Path(args.dir) if args.dir else Path(tmp, "release")
        if only_main and args.dir and not (source_dir / MAIN_ZIP).is_file():
            raise Failure(f"{source_dir} has no {MAIN_ZIP}")
        unchanged = []
        if args.from_release:
            unchanged = unchanged_projects(todo, release_fingerprints(tag), state, version)
            skipped = {s['project']['id'] for s in unchanged}
            todo = [p for p in todo if p['id'] not in skipped]
            source_dir.mkdir(parents=True, exist_ok=True)
            if todo:
                fetch({s for p in todo for s in sources(p, version)}, tag, source_dir)
        steps = unchanged + (plan(prepare(todo, source_dir, Path(tmp, "files"), version, projects, toc=toc_path),
                                  state, version=version) if todo else [])
        return send(steps, projects, state, version, token, args.dry_run, source=tag or str(source_dir), toc=toc_path)


LANGUAGES_TAG = "languages"
NARRATION_TAG = "voices"
DOWNLOADS_PUBLIC_BASE = "https://downloads.loreforeverwow.com"


def _public_downloads_base() -> str:
    return (os.environ.get("LORE_DOWNLOADS_PUBLIC_URL") or DOWNLOADS_PUBLIC_BASE).rstrip("/")


def _public_url(tag: str, name: str, explicit_url: str | None = None) -> str:
    base = _public_downloads_base()
    if isinstance(explicit_url, str) and explicit_url.startswith(base + "/"):
        return explicit_url
    return f"{base}/{tag}/{name}"


def fetch_public(
    url: str,
    dest: Path,
    expected_sha256: str | None = None,
    *,
    opener=urllib.request.urlopen,
    sleep_fn=time.sleep,
) -> Path:
    """Download public R2 asset <url> atomically to <dest>, retrying transient errors and verifying sha256."""
    explicit_base = bool((os.environ.get("LORE_DOWNLOADS_PUBLIC_URL") or "").strip())
    if not explicit_base and not url.startswith("https://"):
        raise Failure(f"refusing non-HTTPS public download URL: {url!r}")
    dest = Path(dest)
    dest.parent.mkdir(parents=True, exist_ok=True)
    req = urllib.request.Request(url, headers={"User-Agent": "LoreForever-curseforge-voices (bot)"})
    for attempt in range(1, 5):
        tmp = dest.with_name(f".{dest.name}.{os.getpid()}.{threading.get_ident()}.tmp")
        h = hashlib.sha256()
        size = 0
        try:
            with opener(req, timeout=600) as resp:
                raw_len = resp.headers.get("Content-Length") if getattr(resp, "headers", None) else None
                with tmp.open("wb") as fh:
                    while True:
                        chunk = resp.read(1 << 20)
                        if not chunk:
                            break
                        h.update(chunk)
                        size += len(chunk)
                        fh.write(chunk)
            if raw_len and str(raw_len).strip().isdigit() and size != int(str(raw_len).strip()):
                raise OSError(f"short read from {url}: {size} != {int(str(raw_len).strip())} bytes")
            if expected_sha256:
                got = h.hexdigest()
                want = str(expected_sha256).strip().lower()
                if got != want:
                    raise Failure(f"sha256 mismatch for {url}: got {got[:12]}, expected {want[:12]}")
            os.replace(tmp, dest)
            tmp = None
            return dest
        except urllib.error.HTTPError as e:
            if e.code == 404:
                raise FileNotFoundError(url) from None
            if (e.code != 429 and e.code < 500) or attempt == 4:
                raise Failure(f"HTTP {e.code} fetching {url}") from None
        except Failure:
            raise
        except (OSError, http.client.HTTPException) as e:
            if attempt == 4:
                raise Failure(f"couldn't fetch {url}: {e}") from None
        finally:
            if tmp is not None:
                with contextlib.suppress(OSError):
                    tmp.unlink()
        sleep_fn(5 * attempt)
    raise Failure(f"couldn't fetch {url}")


def _manifest_project_fingerprint(project: dict, zips: dict[str, dict]) -> str | None:
    """Return manifest fingerprint when the project keeps the raw R2 zip's exact folder set (no subsetting/merging)."""
    srcs = sources(project)
    if len(srcs) != 1:
        return None
    entry = zips.get(srcs[0])
    if not isinstance(entry, dict):
        return None
    fp = entry.get("fingerprint")
    folders = entry.get("folders")
    if not isinstance(fp, str) or not fp or not isinstance(folders, list) or not folders:
        return None
    own = set(project["folders"])
    packs = own_locale_packs()
    locales = {m.group(1) for f in own if (m := re.search(r"_([a-z]{2}[A-Z]{2})$", f))}
    allowed = own | {own_pack_name(loc, packs) for loc in locales}
    entry_folders = set(folders)
    if not (own <= entry_folders <= allowed):
        return None
    return fp


def _expected_sha256(project: dict, source_name: str) -> str | None:
    """Expected SHA-256 hex digest for a literal R2 source archive, if configured on the project."""
    sha = project.get("sha256")
    if isinstance(sha, str):
        return sha
    if isinstance(sha, dict):
        return sha.get(source_name)
    return None


def _source_sha256_map(project: dict) -> dict[str, str] | None:
    """Normalized {source_filename: sha256_hex} map when r2_version + sha256 cover every source."""
    if not project.get("r2_version") or "sha256" not in project:
        return None
    srcs = sources(project)
    if not srcs:
        return None
    out = {}
    for s in srcs:
        sha = _expected_sha256(project, s)
        if not sha:
            return None
        out[s] = sha.lower()
    return out


def _r2_project_unchanged(project: dict, version: str, last: dict | None) -> bool:
    """True when last state proves an r2_version project's uploaded file, version, folders, and source sha256 match."""
    expected_map = _source_sha256_map(project)
    return bool(
        expected_map is not None
        and isinstance(last, dict)
        and type(last.get("file")) is int
        and last["file"] > 0
        and last.get("version") == version
        and isinstance(last.get("fingerprint"), str)
        and bool(last.get("fingerprint"))
        and last.get("source_sha256") == expected_map
        and last.get("folders") == sorted(project["folders"])
    )


def _file_sha256(path: Path) -> str:
    """Compute SHA-256 hex digest of a file in streaming chunks."""
    h = hashlib.sha256()
    with path.open("rb") as fh:
        while True:
            chunk = fh.read(1 << 20)
            if not chunk:
                break
            h.update(chunk)
    return h.hexdigest()


def upload_narration(args, todo: list[dict], projects: list[dict], token: str, *, now: datetime | None = None,
                     toc: Path | None = None) -> int:
    """Narration projects from the narration's own R2 release (scripts/release-narration.sh) or --dir:
    narration-latest.json points at the newest narration-<version>.json naming each download's newest file
    (<name>-<version>.zip, version <add-on>.<n>), and each project goes up at its newest source's or manifest's
    version (or its configured literal r2_version in R2 voices/). Starter packs from LoreForever.zip upload with
    add-on releases (release.yml --only-main) and are cleanly skipped here. One none of whose downloads is there yet
    is absent; one whose files match what was last sent is skipped."""
    now = now or datetime.now(timezone.utc)
    state = json.loads(Path(args.state).read_text(encoding="utf-8")) if args.state else load_state(STATE_FILE)
    todo = [p for p in todo if not is_main_zip_project(p) and not p.get("packager_repo")]
    has_r2_version = any(p.get("r2_version") for p in todo)
    newest = "narration-manifest"
    with tempfile.TemporaryDirectory() as tmp:
        source_dir = Path(args.dir) if args.dir else Path(tmp, "release")
        source_dir.mkdir(parents=True, exist_ok=True)
        if args.from_release:
            try:
                latest_path = fetch_public(_public_url(NARRATION_TAG, "narration-latest.json"),
                                           source_dir / "narration-latest.json")
            except FileNotFoundError:
                if not has_r2_version:
                    print(f"No narration-latest.json in R2 {NARRATION_TAG}/ yet; nothing to upload here.")
                    return 0
                doc, zips = {}, {}
            else:
                latest = json.loads(latest_path.read_text(encoding="utf-8"))
                newest = latest.get("manifest") if isinstance(latest, dict) else None
                if not isinstance(newest, str) or not re.fullmatch(r"narration-[\d.]+\.json", newest):
                    raise Failure(f"invalid narration-latest.json manifest pointer: {newest!r}")
                fetch_public(_public_url(NARRATION_TAG, newest, latest.get("url")), source_dir / newest,
                             expected_sha256=latest.get("sha256"))
                try:
                    doc = json.loads((source_dir / newest).read_text(encoding="utf-8"))
                    zips = doc.get("zips") if isinstance(doc, dict) else None
                except (OSError, ValueError, AttributeError):
                    doc, zips = None, None
                if not isinstance(zips, dict):
                    raise Failure(f"{newest} in R2 {NARRATION_TAG}/ is invalid")
        else:
            have = {f.name for f in source_dir.iterdir()}
            dated = [n for n in have if re.fullmatch(r"narration-[\d.]+\.json", n)]
            if not dated:
                if not has_r2_version:
                    print(f"No narration-<version>.json on the {NARRATION_TAG} release yet: narration still goes up with the "
                          "add-on's releases; nothing to upload here.")
                    return 0
                doc, zips = {}, {}
            else:
                doc, zips = None, None   # the newest manifest that reads whole (one cut off halfway is passed over)
                for newest in sorted(dated, key=lambda n: tuple(int(x) for x in re.findall(r"\d+", n)), reverse=True):
                    try:
                        doc = json.loads((source_dir / newest).read_text(encoding="utf-8"))
                        zips = doc.get("zips") if isinstance(doc, dict) else None
                    except (OSError, ValueError, AttributeError):
                        doc, zips = None, None
                    if isinstance(zips, dict):
                        break
                if not isinstance(zips, dict):
                    raise Failure(f"no narration-<version>.json in {source_dir} reads whole")
        manifest_ver = doc.get("version") if parse_version(doc.get("version")) else (
            newest[len("narration-"):-len(".json")] if newest.startswith("narration-") and newest.endswith(".json") else ""
        )
        groups, pre_steps, absent, want, want_meta, project_versions, project_built_for = {}, {}, [], {}, {}, {}, {}
        for p in todo:
            if p.get("bundle"):
                continue
            r2_ver = p.get("r2_version")
            if r2_ver:
                version = r2_ver
                known_fp = None
                built_for = _entry_built_for(None, doc, fallback_version=version, toc=toc)
            else:
                mine = [zips[s] for s in sources(p) if s in zips]
                if len(mine) < len(sources(p)):   # a file from some of its downloads would drop the others' narration
                    absent.append({"project": p, "absent": f"{', '.join(s for s in sources(p) if s not in zips)} not in "
                                   f"{newest} (it still ships with the add-on's releases)", "action": "absent"})
                    continue
                newest_entry = max(mine, key=lambda e: parse_version(e["version"]) or ())
                version = newest_entry["version"]
                known_fp = _manifest_project_fingerprint(p, zips)
                built_for = _entry_built_for(newest_entry, doc, fallback_version=version, toc=toc)
            project_versions[p["key"]] = version
            if built_for:
                project_built_for[p["key"]] = built_for
            last = state.get(str(p.get("id") or ""))
            if is_older_version(version, last):
                pre_steps.setdefault(version, []).append({"project": p, "action": "older", "last": last})
                continue
            if r2_ver and _r2_project_unchanged(p, version, last):
                pre_steps.setdefault(version, []).append({
                    "project": p, "action": "unchanged", "last": last, "fingerprint": last["fingerprint"],
                })
                continue
            if known_fp is not None and last and last.get("fingerprint") == known_fp:
                pre_steps.setdefault(version, []).append({
                    "project": p, "action": "unchanged", "last": last, "fingerprint": known_fp,
                })
                continue
            until = held_until(p, last)
            if until is not None and now < until:
                pre_steps.setdefault(version, []).append({
                    "project": p, "action": "held", "last": last, "until": until,
                })
                continue
            groups.setdefault(version, []).append(p)
            for s in sources(p):
                if r2_ver:
                    sha = _expected_sha256(p, s)
                    prev_meta = want_meta.get(s)
                    if s in want and (want[s] != s or (
                            sha and prev_meta and prev_meta.get("sha256")
                            and prev_meta["sha256"].lower() != sha.lower())):
                        raise Failure(f"conflicting source expectations for {s}")
                    want[s] = s
                    want_meta[s] = {"file": s, **({"sha256": sha} if sha else (
                        {"sha256": prev_meta["sha256"]} if prev_meta and prev_meta.get("sha256") else {}))}
                elif s in zips:
                    want[s] = zips[s]["file"]
                    want_meta[s] = zips[s]
        for p in todo:
            if not p.get("bundle"):
                continue
            brought = brings(p, projects)
            if not brought:
                absent.append({"project": p, "absent": "none of the projects it brings is live yet", "action": "absent"})
                continue
            candidates = [manifest_ver] if parse_version(manifest_ver) else []
            for req in brought:
                rv = project_versions.get(req["key"]) or state.get(str(req.get("id") or ""), {}).get("version")
                if parse_version(rv):
                    candidates.append(rv)
            if not candidates:
                absent.append({"project": p, "absent": f"no released version in {newest} for its required projects",
                               "action": "absent"})
                continue
            version = max(candidates, key=parse_version)
            groups.setdefault(version, []).append(p)
        if args.from_release:
            fetched_files = set()
            to_fetch = []
            for base_name, file_name in sorted(want.items()):
                if file_name in fetched_files:
                    continue
                fetched_files.add(file_name)
                entry = want_meta.get(base_name) or {}
                to_fetch.append((_public_url(NARRATION_TAG, file_name, entry.get("url")),
                                 source_dir / file_name, entry.get("sha256")))
            if to_fetch:
                with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
                    futures = [pool.submit(fetch_public, url, dest, expected_sha256=sha) for url, dest, sha in to_fetch]
                    for fut in futures:
                        fut.result()
        else:
            for group in groups.values():
                for p in group:
                    if not p.get("r2_version"):
                        continue
                    for s in sources(p):
                        expected = _expected_sha256(p, s)
                        path = source_dir / s
                        if expected and path.is_file():
                            got = _file_sha256(path)
                            if got != expected.lower():
                                raise Failure(f"sha256 mismatch for {path}: got {got[:12]}, expected {expected.lower()[:12]}")
        for base, file in want.items():   # prepare() reads each source by its plain name
            if (source_dir / file).is_file() and file != base:
                (source_dir / file).replace(source_dir / base)
        failed = send(absent, projects, state, "", token, args.dry_run, source=NARRATION_TAG, toc=toc)
        for version in sorted(set(pre_steps) | set(groups), key=lambda v: (parse_version(v) or (), v)):
            steps = list(pre_steps.get(version, []))
            if version in groups:
                prepared = plan(prepare(groups[version], source_dir, Path(tmp, "files", version), version, projects,
                                        toc=toc), state, now=now, version=version)
                for s in prepared:
                    bf = project_built_for.get(s["project"]["key"])
                    if bf:
                        s["built_for"] = bf
                steps.extend(prepared)
            failed |= send(steps, projects, state, version, token, args.dry_run, source=NARRATION_TAG, toc=toc)
        return failed


def upload_languages(args, todo: list[dict], projects: list[dict], token: str, *, toc: Path | None = None) -> int:
    """Translation projects, each at its pack's own version (from R2 languages-latest.json -> manifest-<v>.json, or --dir):
    a language with no released pack is absent; one whose file is what was last sent is unchanged."""
    state = json.loads(Path(args.state).read_text(encoding="utf-8")) if args.state else load_state("languages.json")
    with tempfile.TemporaryDirectory() as tmp:
        source_dir = Path(args.dir) if args.dir else Path(tmp, "release")
        source_dir.mkdir(parents=True, exist_ok=True)
        if args.from_release:
            try:
                latest_path = fetch_public(_public_url(LANGUAGES_TAG, "languages-latest.json"),
                                           source_dir / "languages-latest.json")
            except FileNotFoundError:
                latest_path = None
            if latest_path is None:
                manifest = {}
            else:
                latest = json.loads(latest_path.read_text(encoding="utf-8"))
                m_name = latest.get("manifest") if isinstance(latest, dict) else None
                if not isinstance(m_name, str) or not re.fullmatch(r"manifest(?:-[\d.]+)?\.json", m_name):
                    raise Failure(f"invalid languages-latest.json manifest pointer: {m_name!r}")
                manifest_path = fetch_public(_public_url(LANGUAGES_TAG, m_name, latest.get("url")),
                                             source_dir / m_name, expected_sha256=latest.get("sha256"))
                manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
                if not isinstance(manifest, dict):
                    raise Failure(f"{m_name} in R2 {LANGUAGES_TAG}/ is invalid")
        else:
            def newest(names):
                dated = [n for n in names if re.fullmatch(r"manifest-[\d.]+\.json", n)]
                return (max(dated, key=lambda n: tuple(int(x) for x in re.findall(r"\d+", n))) if dated
                        else "manifest.json" if "manifest.json" in names else None)
            def whole(path):
                try:
                    return json.loads(path.read_text(encoding="utf-8"))
                except (OSError, ValueError):
                    return None
            names = {p.name for p in source_dir.iterdir()}
            while newest(names) and not isinstance(whole(source_dir / newest(names)), dict):
                names.discard(newest(names))
            manifest_path = source_dir / (newest(names) or "manifest.json")
            manifest = (whole(manifest_path) or {}) if manifest_path.is_file() else {}
        groups, absent, project_built_for = {}, [], {}
        for p in todo:
            entry = manifest.get(project_locale(p) or "")
            if entry and entry.get("version"):
                groups.setdefault(entry["version"], []).append(p)
                bf = _entry_built_for(entry, None, fallback_version=entry["version"], toc=toc)
                if bf:
                    project_built_for[p["key"]] = bf
            else:
                absent.append({"project": p, "absent": "no released pack (publish-language-packs.sh)", "action": "absent"})
        if args.from_release:
            by_file = {e.get("file"): e for e in manifest.values() if isinstance(e, dict) and e.get("file")}
            for fname in sorted({s for v, ps in groups.items() for p in ps for s in sources(p, v)}):
                entry = by_file.get(fname) or {}
                fetch_public(_public_url(LANGUAGES_TAG, fname, entry.get("url")), source_dir / fname,
                             expected_sha256=entry.get("sha256"))
        failed = send(absent, projects, state, "", token, args.dry_run, source=LANGUAGES_TAG, state_file="languages.json",
                      toc=toc)
        for version, group in sorted(groups.items(), key=lambda kv: (parse_version(kv[0]) or (), kv[0])):
            steps = plan(prepare(group, source_dir, Path(tmp, "files", version), version, projects, toc=toc), state,
                         version=version)
            for s in steps:
                bf = project_built_for.get(s["project"]["key"])
                if bf:
                    s["built_for"] = bf
            failed |= send(steps, projects, state, version, token, args.dry_run, source=LANGUAGES_TAG,
                           state_file="languages.json", toc=toc)
        return failed


def send(steps: list[dict], projects: list[dict], state: dict, version: str, token: str, dry_run: bool,
         source: str, state_file: str = STATE_FILE, *, toc: Path | None = None) -> int:
    failed = 0
    for s in steps:
        p = s["project"]
        if s["action"] == "upload" and is_older_version(version, s.get("last") or state.get(str(p["id"]))):
            s["last"] = s.get("last") or state.get(str(p["id"]))
            s["action"] = "older"
        if s["action"] == "absent":
            print(f"::warning::{p['key']}: {source}: {s['absent']}, so nothing went to CurseForge project {p['id']}")
        elif s["action"] == "missing":
            print(f"::error::{p['key']}: {source}: {s['error']}, so nothing went to CurseForge project {p['id']}")
            failed += 1
        elif s["action"] == "older":
            summary(f"{p['key']}: older than CurseForge {s['last'].get('version')} ({version}), not uploaded")
        elif s["action"] == "unchanged":
            summary(f"{p['key']}: unchanged since {s['last'].get('version')} (CurseForge file "
                    f"{s['last'].get('file')}), not uploaded")
        elif s["action"] == "held":
            summary(f"{p['key']}: changed, but it uploads at most every {p['min_days']} days (last: "
                    f"{s['last'].get('version')}); it goes up with the first release from {s['until']:%Y-%m-%d %H:%M} UTC")
    todo = [s for s in steps if s["action"] == "upload"]
    if not todo:
        return 1 if failed else 0
    uploaded_entries: dict[str, dict] = {}
    with tempfile.TemporaryDirectory() as tmp:
        headers = Path(tmp, "headers")
        headers.write_text(f"X-Api-Token: {token}\n", encoding="utf-8")
        os.chmod(headers, 0o600)
        game = 0 if dry_run else game_version(headers, toc=toc)
        try:
            for s in todo:
                p, parts = s["project"], contents(s["zip"])
                notes = (bundle_changelog(p, projects) if p.get("bundle")
                         else changelog(version, parts, (s["last"] or {}).get("counts"),
                                        built_for=s.get("built_for")))
                meta = metadata(p, projects, version, game, notes)
                if dry_run:
                    print(f"{p['key']}: would upload {s['zip'].name} ({s['zip'].stat().st_size // MB} MB) to CurseForge "
                          f"project {p['id']} (fingerprint {s['fingerprint'][:12]})")
                    print(json.dumps(meta, indent=2))
                    continue
                try:
                    file_id = upload(p, s["zip"], meta, headers)
                except Failure as e:
                    print(f"::error::{p['key']}: the upload to CurseForge project {p['id']} failed: {e}")
                    failed += 1
                    continue
                entry = {"key": p["key"], "version": version, "file": file_id,
                         "fingerprint": s["fingerprint"], "counts": {f: n for f, _, n in parts},
                         "at": datetime.now(timezone.utc).isoformat(timespec="seconds")}
                expected_map = _source_sha256_map(p)
                if expected_map is not None:
                    entry["source_sha256"] = expected_map
                    entry["folders"] = sorted(p["folders"])
                state[str(p["id"])] = entry
                uploaded_entries[str(p["id"])] = entry
                where = f"https://www.curseforge.com/wow/addons/{p['slug']}" if p.get("slug") else f"project {p['id']}"
                summary(f"{p['key']}: uploaded {meta['displayName']} to {where} as CurseForge file {file_id}; it goes "
                        f"live after moderation")
        finally:
            if uploaded_entries:
                # Batch save_state once per send() (persisting partial progress on mid-batch failures) and merge into the
                # latest remote record so concurrent upload jobs never clobber each other's rows.
                fresh = load_state(state_file)
                fresh.update(uploaded_entries)
                save_state(fresh, state_file)
    return 1 if failed else 0


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    sub = ap.add_subparsers(dest="cmd", required=True)
    c = sub.add_parser("core")
    c.add_argument("zip")
    c.add_argument("outdir")
    c.add_argument("--state", help="read the upload record from this file instead of the curseforge release")
    pk = sub.add_parser("package")
    pk.add_argument("dir", help="a folder with the release's zips")
    pk.add_argument("out")
    up = sub.add_parser("upload")
    where = up.add_mutually_exclusive_group(required=True)
    where.add_argument("--from-release", action="store_true", help="the zips of GitHub release $TAG (default: newest)")
    where.add_argument("--dir", help="the zips in this folder")
    up.add_argument("--dry-run", action="store_true")
    up.add_argument("--state", help="read the upload record from this file instead of the curseforge release")
    up.add_argument("--languages", action="store_true",
                    help="only translation projects, from the languages release; narration is the default")
    up.add_argument("--only-main", action="store_true",
                    help="only required starter projects sliced from LoreForever.zip (for release.yml)")
    up.add_argument("--toc", help="path to LoreForever.toc for game version / data checks (default: addon/LoreForever/LoreForever.toc)")
    args = ap.parse_args(argv)
    try:
        return {"core": cmd_core, "package": cmd_package, "upload": cmd_upload}[args.cmd](args)
    except (Failure, OSError, zipfile.BadZipFile) as e:
        print(f"::error::curseforge_voices: {e}")
        return 1


if __name__ == "__main__":
    try:
        import need_langs   # absent when this file runs alone, as in the public repo's CI
    except ImportError:
        pass
    else:
        need_langs.require("curseforge_voices.py")
    sys.exit(main())
