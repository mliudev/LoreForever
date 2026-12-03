#!/usr/bin/env python3
"""The narration recordings, kept out of the public repo's git history (LOR-133).

The public repo (mliudev/LoreForever) keeps the add-on's code and data and each voice pack's .toc and Clips.lua, but
not its recordings: every re-recording would stay in its git history for good (its .git was 1.3 GB on 2026-10-03).
The recordings go to its "audio" release instead, one zip per voice pack and version of its recordings, named by
their content (LoreForever_Voice_Female-3fa9c1d2e4b5a6f7.zip), so an upload never replaces a zip an older tag needs.
release/audio.json, written and committed with each release, says which zip holds each pack's recordings. The public
release workflow puts those back into addon/<pack>/Audio/ before it builds, so its zips come out byte for byte the
same as the private build that QA tested.

  audio_assets.py manifest                   write release/audio.json for the recordings in addon/ (no network)
  audio_assets.py upload [--repo OWNER/NAME] upload the zips release/audio.json names that the audio release doesn't
                                             have yet (gh); --dry-run lists them, --out DIR writes them there instead,
                                             --ahead uploads them for a candidate, and stands aside near GitHub's limit
  audio_assets.py fetch [--base URL]         put the recordings release/audio.json names into addon/<pack>/Audio/.
                                             A pack whose Audio/ has recordings already is left alone (tags from
                                             before LOR-133 kept them in git), and so is a pack this checkout lacks.
  audio_assets.py prune [--keep-releases N]  delete the audio release's zips that neither this checkout's
                                             release/audio.json nor the one at any of the last N (10) releases' tags
                                             or a draft release's names, unless uploaded in the last 24 hours (gh).
                                             GitHub takes 1,000 files per release. --dry-run lists them with sizes.
                                             It deletes nothing unless it read every one of those manifests.
                                             scripts/post-release.sh runs it after each release.

Upload caches verified bundles in $XDG_CACHE_HOME/lore-forever/audio-bundles (default ~/.cache), up to 8 GiB.
--cache-dir / LORE_AUDIO_CACHE_DIR overrides that directory; --no-cache / LORE_AUDIO_CACHE=0 disables it.
The cache never evicts files: when full, new bundles are built without retention. Remove the dedicated directory
to reclaim its space. Every reuse checks the source recordings and cached archive; outputs are independent copies.

The packs are the voice packs a release ships: PACKS and RELEASE_PACKS in scripts/build-release.sh whose folder is in
addon/ with recordings. Standard library only, plus gh to upload: the public repo's workflow runs fetch.
"""

import argparse
import contextlib
import datetime
import hashlib
import json
import multiprocessing
import os
import re
import shutil
import subprocess
import sys
import tempfile
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
import zipfile
from concurrent.futures import ProcessPoolExecutor, ThreadPoolExecutor
from pathlib import Path

import build_jobs

ROOT = Path(__file__).resolve().parents[1]
ADDONS = ROOT / "addon"
MANIFEST = ROOT / "release" / "audio.json"
REPO, TAG = "mliudev/LoreForever", "audio"
GITHUB_BASE = f"https://github.com/{REPO}/releases/download/{TAG}"
UA = "LoreForever-audio-assets (bot)"


def r2_base() -> str:
    return f"{(os.environ.get('LORE_DOWNLOADS_PUBLIC_URL') or 'https://downloads.loreforeverwow.com').rstrip('/')}/{TAG}"


BASE = r2_base()
AUDIO = {".mp3", ".ogg"}
DATE = (2026, 1, 1, 0, 0, 0)   # fixed, so a pack's zip is the same bytes whenever its recordings are
BUNDLE_FORMAT = "stored-audio-v1"
CACHE_LIMIT = 8 * 1024**3
LFS_POINTER = b"version https://git-lfs"
PACK = r"LoreForever_(?:Voice_[A-Za-z0-9_]+|Edition_[A-Za-z0-9_]+_Audio)"
KEEP_RELEASES = 10   # prune keeps every zip the last this many releases' tags name, so those can still be rebuilt
AHEAD_MAX_ASSETS = 800   # upload --ahead leaves the rest of GitHub's 1,000 files per release to real releases
GRACE = 24 * 3600    # and every zip uploaded within this many seconds: a release in progress uploads before it tags
FETCH_WORKERS = 4    # packs fetched side by side
UPLOAD_WORKERS = 4   # zips uploaded side by side
VALIDATE_WORKER_MB = 200   # one worker of check_transport
README = ("Which zip on the public repo's \"audio\" release holds each voice pack's recordings, which aren't in its "
          "git history (LOR-133). scripts/release.sh writes it with each release (scripts/audio_assets.py manifest); "
          "the release workflow puts the recordings back from it (fetch). Don't edit it by hand.")
NOTES = ("The recordings of Lore Forever's voice packs, one zip per pack and version of its recordings. They aren't in "
         "this repo's git history: the release workflow takes the zips each tag's release/audio.json names "
         "(scripts/audio_assets.py fetch). Not a download for players: get the add-on from the latest release.")


class Failure(Exception):
    pass


def _build_release_packs(pattern: str) -> list[str]:
    src = (ROOT / "scripts" / "build-release.sh").read_text(encoding="utf-8")
    names = [n for m in re.findall(pattern, src, re.M | re.S) for n in re.findall(r'"([^"]+)"', m)]
    return [n for n in dict.fromkeys(names)
            if (n.startswith("LoreForever_Voice_") or n.startswith("LoreForever_Edition_") and n.endswith("_Audio"))
            and (ADDONS / n).is_dir()]


def shipped_packs() -> list[str]:
    """The voice pack folders a release ships (build-release.sh PACKS and RELEASE_PACKS) that are in addon/."""
    return _build_release_packs(r"^(?:RELEASE_)?PACKS = \[(.*?)\]")


def core_packs() -> list[str]:
    """The voice pack folders bundled in the core zip (build-release.sh PACKS) that are in addon/."""
    return _build_release_packs(r"^PACKS = \[(.*?)\]")


def recordings(pack: str) -> list[tuple[str, Path]]:
    """[(path under the pack's Audio/, file)] in name order."""
    audio = ADDONS / pack / "Audio"
    if not audio.is_dir():
        return []
    return sorted((p.relative_to(audio).as_posix(), p) for p in audio.rglob("*")
                  if p.is_file() and p.suffix.lower() in AUDIO)


def fingerprint(files: list[tuple[str, Path]]) -> str:
    """The recordings' names and contents, as one sha256."""
    h = hashlib.sha256()
    for name, path in files:
        h.update(hashlib.sha256(name.encode()).digest() + hashlib.sha256(path.read_bytes()).digest())
    return h.hexdigest()


def load_manifest() -> dict:
    if not MANIFEST.is_file():
        raise Failure(f"no {MANIFEST.relative_to(ROOT)}")
    try:
        data = json.loads(MANIFEST.read_text(encoding="utf-8"))
    except (ValueError, UnicodeError) as e:
        raise Failure(f"invalid {MANIFEST.relative_to(ROOT)}: {e}") from e
    if not isinstance(data, dict) or not isinstance(data.get("packs"), dict):
        raise Failure(f"{MANIFEST.relative_to(ROOT)} has no 'packs'")
    for pack, entry in data["packs"].items():
        if not re.fullmatch(PACK, pack):
            raise Failure(f"invalid audio pack name: {pack!r}")
        fp = entry.get("fingerprint") if isinstance(entry, dict) else None
        if (not isinstance(fp, str) or not re.fullmatch(r"[0-9a-f]{64}", fp)
                or entry.get("asset") != f"{pack}-{fp[:16]}.zip"
                or type(entry.get("files")) is not int or entry["files"] < 1
                or type(entry.get("bytes")) is not int or entry["bytes"] < 0):
            raise Failure(f"invalid audio manifest entry for {pack}")
    return data


def bundle(pack: str, files: list[tuple[str, Path]], out: Path) -> Path:
    """A pack's recordings as a zip of Audio/<name> entries, stored as they are, the same bytes every time."""
    with zipfile.ZipFile(out, "w") as z:
        for name, path in files:
            info = zipfile.ZipInfo(f"Audio/{name}", date_time=DATE)
            info.compress_type = zipfile.ZIP_STORED
            info.external_attr = 0o644 << 16
            z.writestr(info, path.read_bytes())
    return out


def reject_pointers(pack: str, files: list[tuple[str, Path]]) -> None:
    pointers = [n for n, p in files if p.stat().st_size <= 1024 and p.read_bytes().startswith(LFS_POINTER)]
    if pointers:
        raise Failure(f"{len(pointers)} files in addon/{pack}/Audio are Git LFS pointers, not recordings (e.g. "
                      f"{pointers[0]}). Fetch them first: python3 scripts/audio_store.py hydrate")


def checked_recordings(pack: str, entry: dict) -> list[tuple[str, Path]]:
    files = recordings(pack)
    fp, size = hashlib.sha256(), 0
    for name, path in files:
        content = path.read_bytes()
        if len(content) <= 1024 and content.startswith(LFS_POINTER):
            raise Failure(f"addon/{pack}/Audio/{name} contains Git LFS pointers, not recordings. "
                          "Fetch them first: python3 scripts/audio_store.py hydrate")
        size += len(content)
        fp.update(hashlib.sha256(name.encode()).digest() + hashlib.sha256(content).digest())
    if len(files) != entry["files"] or size != entry["bytes"] or fp.hexdigest() != entry["fingerprint"]:
        raise Failure(f"addon/{pack}/Audio changed since {MANIFEST.relative_to(ROOT)} was written; run "
                      "audio_assets.py manifest again")
    return files


def digest(path: Path) -> str:
    with path.open("rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest()


def verify_bundle(path: Path, entry: dict) -> None:
    """Check actual recordings and deterministic ZIP metadata before admitting bytes to the cache."""
    fp, size = hashlib.sha256(), 0
    with zipfile.ZipFile(path) as z:
        infos = z.infolist()
        names = [i.filename for i in infos]
        if len(infos) != entry["files"] or names != sorted(set(names)) or z.comment:
            raise Failure("cached bundle has unexpected entries")
        for info in infos:
            name = info.filename.removeprefix("Audio/")
            if (name == info.filename or any(p in ("", ".", "..") for p in name.split("/"))
                    or "\\" in name or Path(name).suffix.lower() not in AUDIO
                    or info.compress_type != zipfile.ZIP_STORED or info.date_time != DATE
                    or info.external_attr != 0o644 << 16 or info.comment):
                raise Failure("cached bundle has unexpected ZIP metadata")
            with z.open(info) as recording:
                clip_digest = hashlib.file_digest(recording, "sha256").digest()
            fp.update(hashlib.sha256(name.encode()).digest() + clip_digest)
            size += info.file_size
    if size != entry["bytes"] or fp.hexdigest() != entry["fingerprint"]:
        raise Failure("bundle does not hold the manifest's recordings")


def cache_identity(pack: str, entry: dict) -> dict:
    # Python's ZIP writer is part of the format implementation. Changes to either tool invalidate old entries.
    return {"pack": pack, "entry": entry, "format": BUNDLE_FORMAT,
            "tool": digest(Path(__file__)), "zipfile": digest(Path(zipfile.__file__)), "python": sys.version}


@contextlib.contextmanager
def cache_lock(root: Path):
    """Serialize validation/publication and quota accounting across candidate processes."""
    root.mkdir(parents=True, exist_ok=True)
    with (root / ".lock").open("a+b") as lock:
        if os.name == "nt":
            import msvcrt
            if lock.seek(0, os.SEEK_END) == 0:
                lock.write(b"\0")
                lock.flush()
            lock.seek(0)
            msvcrt.locking(lock.fileno(), msvcrt.LK_LOCK, 1)
        else:
            import fcntl
            fcntl.flock(lock.fileno(), fcntl.LOCK_EX)
        try:
            yield
        finally:
            if os.name == "nt":
                lock.seek(0)
                msvcrt.locking(lock.fileno(), msvcrt.LK_UNLCK, 1)
            else:
                fcntl.flock(lock.fileno(), fcntl.LOCK_UN)


def atomic_copy(source: Path, out: Path) -> None:
    # A caller may overwrite its rehearsal output. Hardlinks would silently overwrite the shared cache too.
    with tempfile.TemporaryDirectory(prefix=".audio-copy-", dir=out.parent) as tmp:
        stage = Path(tmp) / out.name
        shutil.copyfile(source, stage)
        os.replace(stage, out)


def cached_bundle(pack: str, files: list[tuple[str, Path]], entry: dict, out: Path,
                  cache: Path | None) -> Path:
    """Reuse verified bytes, retaining at most 8 GiB. Full caches stop admitting entries, never evict them.

    This directory belongs only to audio_assets.py; operators can remove it to reclaim space. Overrides are
    --cache-dir/LORE_AUDIO_CACHE_DIR; --no-cache or LORE_AUDIO_CACHE=0 bypasses reads and writes entirely.
    A lock protects the two atomically replaced files: interrupted publication is a miss on the next read.
    """
    if cache is None:
        with tempfile.TemporaryDirectory(prefix=".audio-build-", dir=out.parent) as tmp:
            stage = bundle(pack, files, Path(tmp) / out.name)
            verify_bundle(stage, entry)
            os.replace(stage, out)
        return out
    identity = cache_identity(pack, entry)
    key = hashlib.sha256(json.dumps(identity, sort_keys=True).encode()).hexdigest()
    archive, receipt = cache / f"{key}.zip", cache / f"{key}.json"
    with cache_lock(cache):
        try:
            saved = json.loads(receipt.read_text(encoding="utf-8"))
            if saved["identity"] != identity or saved["sha256"] != digest(archive):
                raise Failure("cache receipt mismatch")
            # Admission checked every member against the source manifest. A whole-archive SHA binds those same
            # bytes to this identity without parsing and rehashing every recording a second time on each hit.
        except (Failure, OSError, ValueError, KeyError, TypeError, zipfile.BadZipFile, RuntimeError):
            pass  # Absent, old or corrupted entries are rebuilt from verified source recordings.
        else:
            atomic_copy(archive, out)
            print(f"  audio cache: reused {entry['asset']}")
            return out
        # Build outside the cache: its retained-size bound also holds while new entries are being prepared.
        with tempfile.TemporaryDirectory(prefix=".audio-build-", dir=out.parent) as tmp:
            stage = bundle(pack, files, Path(tmp) / out.name)
            verify_bundle(stage, entry)
            metadata = json.dumps({"identity": identity, "sha256": digest(stage)}, sort_keys=True) + "\n"
            occupied = sum(p.stat().st_size for p in cache.iterdir()
                           if re.fullmatch(r"[0-9a-f]{64}\.(?:zip|json)", p.name) and p.is_file()
                           and p not in (archive, receipt))
            if occupied + stage.stat().st_size + len(metadata.encode()) <= CACHE_LIMIT:
                atomic_copy(stage, archive)
                # Locking readers cannot observe a mixed pair; a crash between replacements fails validation.
                note = Path(tmp) / "receipt.json"
                note.write_text(metadata, encoding="utf-8")
                atomic_copy(note, receipt)
                print(f"  audio cache: stored {entry['asset']}")
            else:
                print(f"  audio cache: full; built {entry['asset']} without retaining it")
            os.replace(stage, out)
    return out


# --- commands ------------------------------------------------------------------------------------------------------

def check_transport(names: list[str]) -> None:
    """transport_assets.validate across all packs' segments in parallel."""
    from transport_assets import TransportError, _run_validate_task, finish_validate, prepare_validate
    preps = []
    prep_error = None
    for pack in names:
        try:
            preps.append((pack, prepare_validate(ROOT / "addon" / pack)))
        except TransportError as e:
            prep_error = e
            break
    all_tasks = [t for _, state in preps if state is not None for t in state.tasks]
    results = []
    if all_tasks:
        slot = build_jobs.reserve("audio_assets manifest", VALIDATE_WORKER_MB, tasks=len(all_tasks), cap=16)
        try:
            chunk = max(1, min(32, len(all_tasks) // (slot.workers * 4) or 1))
            with ProcessPoolExecutor(slot.workers, mp_context=multiprocessing.get_context("fork")) as pool:
                results = list(pool.map(_run_validate_task, all_tasks, chunksize=chunk))
        finally:
            slot.release()
    pos = 0
    for pack, state in preps:
        if state is None:
            continue
        n = len(state.tasks)
        try:
            finish_validate(state, results[pos:pos + n])
        except TransportError as e:
            raise Failure(str(e)) from e
        pos += n
    if prep_error is not None:
        raise Failure(str(prep_error)) from prep_error


def pack_fingerprint(pack: str, files: list[tuple[str, Path]], store: Path) -> str:
    """fingerprint(files). For an asset-store pack, from the sha256s hydrate recorded, reading again only a file whose
    size or time changed since: the same result without reading 15 GB of recordings at every stamp."""
    if not store.is_file():
        return fingerprint(files)
    from audio_store import Stamp, current, fingerprint as from_sha256s
    stamp = Stamp(ROOT, pack)
    return from_sha256s({name: [current(path, name, stamp)] for name, path in files})


def cmd_manifest(args) -> int:
    packs = {}
    names = core_packs() if getattr(args, "core", False) else shipped_packs()
    check_transport(names)
    for pack in names:
        files = recordings(pack)
        if not files:
            store = ROOT / "release" / "audio-store" / f"{pack}.json"
            try:   # an asset-store pack whose manifest names recordings must not drop out of release/audio.json unseen
                named = json.loads(store.read_text(encoding="utf-8")).get("files") or 0 if store.is_file() else 0
            except (OSError, ValueError):
                named = 0
            if named:
                raise Failure(f"addon/{pack}/Audio has no recordings, but {store.relative_to(ROOT)} names {named}. "
                              f"Fetch them first: python3 scripts/audio_store.py hydrate --pack {pack}")
            continue   # build-release.sh refuses a shipped voice pack without recordings
        reject_pointers(pack, files)
        store = ROOT / "release" / "audio-store" / f"{pack}.json"
        fp = pack_fingerprint(pack, files, store)
        if store.is_file():   # LOR-440: an asset-store pack must ship exactly the recordings its manifest names
            try:
                named = json.loads(store.read_text(encoding="utf-8"))["fingerprint"]
            except (OSError, ValueError, KeyError, TypeError) as e:
                raise Failure(f"can't read {store.relative_to(ROOT)}: {e!r}") from None
            if fp != named:
                raise Failure(f"addon/{pack}/Audio isn't what {store.relative_to(ROOT)} names; run "
                              "scripts/audio_store.py hydrate (or publish, for local changes)")
        packs[pack] = {"asset": f"{pack}-{fp[:16]}.zip", "fingerprint": fp, "files": len(files),
                       "bytes": sum(p.stat().st_size for _, p in files)}
    MANIFEST.write_text(json.dumps({"_readme": README, "packs": packs}, indent=2) + "\n", encoding="utf-8")
    total = sum(e["bytes"] for e in packs.values())
    print(f"{MANIFEST.relative_to(ROOT)}: {len(packs)} voice packs, {total / 1e6:.0f} MB of recordings")
    return 0


def gh(*args: str, check: bool = True) -> subprocess.CompletedProcess:
    r = subprocess.run(["gh", *args], capture_output=True, text=True)
    if check and r.returncode != 0:
        raise Failure(f"gh {' '.join(args[:3])} failed: {(r.stderr or r.stdout).strip()}")
    return r


def cmd_upload(args) -> int:
    packs = load_manifest()["packs"]
    if getattr(args, "core", False):
        core = set(core_packs())
        missing = sorted(p for p in core if p not in packs)
        if missing:
            raise Failure(f"{MANIFEST.relative_to(ROOT)} missing core pack(s): {', '.join(missing)}")
        packs = {k: v for k, v in packs.items() if k in core}
    target = getattr(args, "target", None) or os.environ.get("LORE_AUDIO_TARGET") or "r2"
    store = None
    if args.out:
        have = set()
    elif target == "r2":
        import downloads_r2
        try:
            store = downloads_r2.get_store(root=ROOT)
            have = set(store.list_tag(TAG))
        except Exception as e:
            raise Failure(f"couldn't reach R2 {TAG}/: {e}") from None
    else:
        r = gh("release", "view", TAG, "-R", args.repo, "--json", "assets", check=False)
        if r.returncode == 0:
            have = {a["name"] for a in json.loads(r.stdout)["assets"]}
        elif "not found" in r.stderr.lower():
            have = None   # no audio release yet
        else:
            raise Failure(f"couldn't read {args.repo}'s {TAG} release: {r.stderr.strip()}")
    # Only GitHub has a 1,000-file limit per release; candidates stay clear when targeting GitHub.
    if not args.out and target == "github" and args.ahead and have and len(have) + len(packs) > AHEAD_MAX_ASSETS:
        print(f"recordings: not uploading ahead, the {TAG} release has {len(have)} files; the real run uploads them")
        return 0
    dest_label = "out dir" if args.out else (f"R2 {TAG}/" if target == "r2" else f"{args.repo} {TAG} release")
    todo = [(pack, e) for pack, e in packs.items() if e["asset"] not in (have or set())]
    size = sum(e["bytes"] for _, e in todo)
    if not todo:
        print(f"recordings: {dest_label} has all {len(packs)} packs' zips already")
        return 0
    print(f"recordings: {len(todo)} of {len(packs)} packs to upload ({size / 1e6:.0f} MB): "
          + ", ".join(e["asset"] for _, e in todo))
    if args.dry_run:
        return 0
    if target == "github" and have is None and not args.out:
        # A prerelease is never the repo's Latest, which the site's download links follow.
        gh("release", "create", TAG, "-R", args.repo, "--title", "Narration recordings", "--prerelease",
           "--latest=false", "--notes", NOTES)
    cache = None if args.no_cache else Path(args.cache_dir).expanduser()
    if args.out:
        out = Path(args.out)
        for pack, e in todo:
            files = checked_recordings(pack, e)   # before anything is written
            out.mkdir(parents=True, exist_ok=True)
            cached_bundle(pack, files, e, out / e["asset"], cache)
            print(f"  {e['asset']} ({e['bytes'] / 1e6:.0f} MB)")
        return 0

    def send(path: Path, e: dict, clobber: bool = False) -> None:
        if target == "r2":
            try:
                store.put(TAG, path, name=e["asset"], clobber=clobber)
            except Exception as err:
                raise Failure(str(err)) from None
            return
        gh("release", "upload", TAG, str(path), "-R", args.repo, *(["--clobber"] if clobber else []))
        # An upload cut short could leave a partial asset that a rerun would skip as there already.
        assets = json.loads(gh("release", "view", TAG, "-R", args.repo, "--json", "assets").stdout)["assets"]
        size = next((a.get("size") for a in assets if a["name"] == e["asset"]), None)
        if size != path.stat().st_size:
            gh("release", "delete-asset", TAG, e["asset"], "-R", args.repo, "--yes", check=False)
            raise Failure(f"{e['asset']} reached the {TAG} release as {size} bytes, not "
                          f"{path.stat().st_size}; removed it, run the upload again")

    # The zips build one at a time (the bundle cache takes them in turn) while up to UPLOAD_WORKERS of them upload side
    # by side (0.17.0: 11 zips, 2.1 GB, one after another took 1m54s); at most one more than that waits on disk. One
    # that fails side by side goes again on its own, replacing whatever part of it reached the release.
    room = threading.BoundedSemaphore(UPLOAD_WORKERS + 1)
    failed = []

    def upload_one(path: Path, e: dict) -> None:
        try:
            send(path, e)
        except Failure as error:
            print(f"  {e['asset']}: {error}; trying it again on its own", flush=True)
            failed.append((path, e))   # its zip stays for that
            return
        finally:
            room.release()
        path.unlink()
        print(f"  {e['asset']} ({e['bytes'] / 1e6:.0f} MB)", flush=True)

    with tempfile.TemporaryDirectory() as tmp, ThreadPoolExecutor(UPLOAD_WORKERS) as pool:
        futures = []
        try:
            for pack, e in todo:
                room.acquire()
                path = cached_bundle(pack, checked_recordings(pack, e), e, Path(tmp) / e["asset"], cache)
                futures.append(pool.submit(upload_one, path, e))
        finally:
            for future in futures:
                future.result()
        for path, e in failed:
            send(path, e, clobber=True)
            print(f"  {e['asset']} ({e['bytes'] / 1e6:.0f} MB), on its own", flush=True)
    return 0


def download(url: str, out: Path, tries: int = 4, *, allow_not_found: bool = False) -> None:
    for attempt in range(1, tries + 1):
        try:
            req = urllib.request.Request(url, headers={"User-Agent": UA})
            with urllib.request.urlopen(req, timeout=120) as r, open(out, "wb") as f:
                while chunk := r.read(1 << 20):
                    f.write(chunk)
            return
        except urllib.error.HTTPError as e:
            if allow_not_found and e.code == 404:
                raise
            if (e.code < 500 and e.code != 429) or attempt == tries:
                raise Failure(f"couldn't download {url}: {e}") from None
            time.sleep(10 * attempt)
        except OSError as e:
            if attempt == tries:
                raise Failure(f"couldn't download {url}: {e}") from None
            time.sleep(10 * attempt)


def cmd_fetch(args) -> int:
    if not MANIFEST.is_file():
        print(f"no {MANIFEST.relative_to(ROOT)}: this checkout keeps its recordings in git")
        return 0
    packs = load_manifest()["packs"]
    selected = None
    if getattr(args, "core", False) or getattr(args, "pack", None):
        selected = set(args.pack or ())
        if getattr(args, "core", False):
            selected.update(core_packs())
        missing = sorted(p for p in selected if p not in packs and not recordings(p))
        if missing:
            raise Failure(f"{MANIFEST.relative_to(ROOT)} has no entry for: {', '.join(missing)}")
    kept = 0
    todo = []
    for pack, e in packs.items():
        if selected is not None and pack not in selected:
            continue
        if not (ADDONS / pack).is_dir():
            continue
        if recordings(pack):
            kept += 1
            continue
        todo.append((pack, e))
    explicit_base = args.base
    raw_base = explicit_base if explicit_base is not None else r2_base()
    base = urllib.parse.urlsplit(raw_base)
    local = base.scheme == "file" and base.netloc in ("", "localhost") and not (base.query or base.fragment)

    def put_back(pack: str, e: dict, tmp: str) -> int:
        path = (Path(urllib.request.url2pathname(base.path)) / e["asset"] if local
                else Path(tmp, e["asset"]))
        if not local:
            primary = f"{raw_base.rstrip('/')}/{e['asset']}"
            try:
                download(primary, path, allow_not_found=(explicit_base is None))
            except urllib.error.HTTPError as err:
                if explicit_base is None and err.code == 404:
                    download(f"{GITHUB_BASE}/{e['asset']}", path)
                else:
                    raise Failure(f"couldn't download {primary}: {err}") from None
        audio = ADDONS / pack / "Audio"
        with zipfile.ZipFile(path) as z:
            for info in z.infolist():
                name = info.filename
                if info.is_dir():
                    continue
                rel = name.removeprefix("Audio/")
                parts = rel.split("/")
                if rel == name or not rel or any(p in ("", ".", "..") for p in parts) or "\\" in rel:
                    raise Failure(f"{e['asset']}: unexpected entry {name!r}")
                target = audio.joinpath(*parts)
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_bytes(z.read(info))
        if not local:
            path.unlink()
        files = recordings(pack)
        if len(files) != e["files"] or fingerprint(files) != e["fingerprint"]:
            raise Failure(f"{e['asset']} doesn't hold the recordings {MANIFEST.relative_to(ROOT)} names for {pack}")
        return len(files)

    # Several packs at a time, the biggest first (the Release workflow's 33 packs, 7.8 GB, one after another took
    # 1m19s on its critical path); each is downloaded, unpacked into its own Audio/ and checked as before. Reported in
    # the manifest's order. A failure stops the rest that haven't started.
    with tempfile.TemporaryDirectory() as tmp, ThreadPoolExecutor(FETCH_WORKERS) as pool:
        futures = {pack: pool.submit(put_back, pack, e, tmp)
                   for pack, e in sorted(todo, key=lambda job: -job[1]["bytes"])}
        try:
            for pack, e in todo:
                print(f"  {pack}: {futures[pack].result()} recordings ({e['asset']})", flush=True)
        except BaseException:
            for future in futures.values():
                future.cancel()
            raise
    print(f"recordings: put back {len(todo)} packs' from the {TAG} release"
          + (f"; {kept} already had theirs" if kept else ""))
    return 0


def gh_json(*args: str):
    r = gh(*args)
    try:
        return json.loads(r.stdout)
    except ValueError as e:
        raise Failure(f"gh {' '.join(args[:3])} didn't answer JSON: {e}") from None


def release_tags(repo: str, count: int) -> tuple[list[str], list[str]]:
    """(the newest `count` published releases' tags, every draft release's), newest first, vX.Y.Z tags only. The
    Release workflow keeps a new tag's release a draft until it's done, and leaves it one when it fails, for a rerun."""
    published, drafts = [], []
    for rel in gh_json("release", "list", "-R", repo, "--limit", "1000", "--json", "tagName,isDraft"):
        m = re.fullmatch(r"v(\d+)\.(\d+)\.(\d+)", rel["tagName"])
        if m:
            (drafts if rel["isDraft"] else published).append((tuple(int(n) for n in m.groups()), rel["tagName"]))
    if not published:
        raise Failure(f"{repo} has no published releases")
    published = [tag for _, tag in sorted(published, reverse=True)[:count]]
    return published, [tag for _, tag in sorted(drafts, reverse=True) if tag not in published]


def tag_assets(repo: str, tag: str) -> set[str] | None:
    """The zips release/audio.json names at a release's tag: what rebuilding that tag fetches. None for a tag from before
    LOR-133, which kept its recordings in git: it has no scripts/audio_assets.py, so its build fetches nothing."""
    r = gh("api", f"repos/{repo}/contents/release/audio.json?ref={tag}",
           "-H", "Accept: application/vnd.github.raw+json", check=False)
    if r.returncode == 0:
        try:
            names = {entry["asset"] for entry in json.loads(r.stdout)["packs"].values()}
        except (ValueError, KeyError, TypeError, AttributeError) as e:
            raise Failure(f"{tag}'s release/audio.json doesn't say which zips it needs ({e!r})") from None
        if not all(isinstance(n, str) for n in names):
            raise Failure(f"{tag}'s release/audio.json doesn't say which zips it needs")
        return names
    # Having no manifest only counts for a tag that provably has no fetcher. Anything else (a GitHub error, an outage)
    # stops the prune.
    listing = gh("api", f"repos/{repo}/contents/scripts?ref={tag}", check=False)
    try:
        fetcher = listing.returncode != 0 or "audio_assets.py" in {f["name"] for f in json.loads(listing.stdout)}
    except (ValueError, KeyError, TypeError):
        fetcher = True
    if fetcher:
        raise Failure(f"couldn't read release/audio.json at {tag}: {(r.stderr or r.stdout).strip()}")
    return None


def gigabytes(assets: list[dict]) -> float:
    return sum(a["size"] for a in assets) / 1e9


def uploaded(asset: dict) -> float:
    """When an asset was uploaded, in seconds since the epoch; now if missing, so that it's kept."""
    if "created" in asset:
        created = asset["created"]
        return float(created) if isinstance(created, (int, float)) and created > 0 else time.time()
    try:
        return datetime.datetime.fromisoformat(asset["createdAt"].replace("Z", "+00:00")).timestamp()
    except (KeyError, AttributeError, ValueError):
        return time.time()


def cmd_prune(args) -> int:
    if args.keep_releases < 1:
        raise Failure("--keep-releases must be at least 1")
    target = getattr(args, "target", None) or os.environ.get("LORE_AUDIO_TARGET") or "r2"
    # This checkout's manifest: after a release, the one it just published, even before GitHub lists that release.
    keep = {e["asset"] for e in load_manifest()["packs"].values()}
    tags, drafts = release_tags(args.repo, args.keep_releases)
    in_git = []
    for tag in tags + drafts:   # all or nothing: a manifest that can't be read raises here, before anything is deleted
        names = tag_assets(args.repo, tag)
        if names is None:
            in_git.append(tag)
        keep |= names or set()
    store = None
    if target == "r2":
        import downloads_r2
        try:
            store = downloads_r2.get_store(root=ROOT)
            objs = store.list_tag(TAG)
        except Exception as e:
            raise Failure(f"couldn't read R2 {TAG}/ prefix: {e}") from None
        assets = [{"name": n, "size": m["size"], "created": m.get("created", 0)} for n, m in sorted(objs.items())]
        store_label = f"R2 {TAG}/ prefix"
    else:
        r = gh("release", "view", TAG, "-R", args.repo, "--json", "assets", check=False)
        if r.returncode != 0:
            if "not found" in r.stderr.lower():
                print(f"recordings: {args.repo} has no {TAG} release; nothing to prune")
                return 0
            raise Failure(f"couldn't read {args.repo}'s {TAG} release: {r.stderr.strip()}")
        try:
            assets = json.loads(r.stdout)["assets"]
        except (ValueError, KeyError, TypeError) as e:
            raise Failure(f"couldn't read {args.repo}'s {TAG} release's files: {e!r}") from None
        store_label = f"the {TAG} release"
    now = time.time()
    kept, recent, other, doomed = [], [], [], []
    for a in assets:
        if a["name"] in keep:
            kept.append(a)
        elif not re.fullmatch(rf"{PACK}-[0-9a-f]{{16}}\.zip", a["name"]):
            other.append(a)   # not a voice pack's zip, so not this command's to judge
        elif now - uploaded(a) < GRACE:
            recent.append(a)
        else:
            doomed.append(a)
    span = ", ".join(tags) if len(tags) <= 3 else f"{tags[0]} back to {tags[-1]}"
    if drafts:
        span += f", and the draft {', '.join(drafts)}"
    if in_git:
        span += f"; {', '.join(in_git)} keep their recordings in git"
    print(f"recordings: {store_label} has {len(assets)} files ({gigabytes(assets):.2f} GB). {len(kept)} stay, named "
          f"by this checkout's release/audio.json or the last {len(tags)} releases' ({span}).")
    if recent:
        print(f"  {len(recent)} more uploaded in the last {GRACE // 3600} hours stay too: a release in progress may "
              "need them")
    if other:
        print(f"  {len(other)} other files aren't voice pack zips; left alone: " + ", ".join(a["name"] for a in other))
    if not doomed:
        print("Nothing to delete.")
        return 0
    print(f"{'Would delete' if args.dry_run else 'Deleting'} {len(doomed)} zips ({gigabytes(doomed):.2f} GB):")
    for a in doomed:
        if not args.dry_run:
            if target == "r2":
                try:
                    store.delete(TAG, a["name"])
                except Exception as e:
                    raise Failure(f"couldn't delete R2 {TAG}/{a['name']}: {e}") from None
            else:
                gh("release", "delete-asset", TAG, a["name"], "-R", args.repo, "--yes")
        print(f"  {a['name']} ({a['size'] / 1e6:.0f} MB)")
    if args.dry_run:
        print("(dry run: nothing deleted)")
    return 0


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    sub = ap.add_subparsers(dest="cmd", required=True)
    ma = sub.add_parser("manifest")
    ma.add_argument("--core", action="store_true", help="only include voice packs bundled in the core zip (build-release.sh PACKS)")
    up = sub.add_parser("upload")
    up.add_argument("--core", action="store_true", help="only upload voice packs bundled in the core zip (build-release.sh PACKS)")
    up.add_argument("--repo", default=REPO)
    up.add_argument("--target", choices=("r2", "github"), default=None,
                    help="upload destination (default: $LORE_AUDIO_TARGET or r2)")
    up.add_argument("--dry-run", action="store_true")
    up.add_argument("--ahead", action="store_true", help="for a candidate: see AHEAD_MAX_ASSETS")
    up.add_argument("--out", help="write the zips here instead of uploading them")
    up.add_argument("--cache-dir", default=os.environ.get("LORE_AUDIO_CACHE_DIR") or str(
        Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache") / "lore-forever" / "audio-bundles"),
        help="verified local bundle cache (LORE_AUDIO_CACHE_DIR overrides the default)")
    up.add_argument("--no-cache", action="store_true", default=os.environ.get("LORE_AUDIO_CACHE") == "0",
                    help="bypass the bundle cache (also LORE_AUDIO_CACHE=0)")
    fe = sub.add_parser("fetch")
    fe.add_argument("--base", default=None, help="where the zips are (default: R2 audio/ with GitHub fallback)")
    fe.add_argument("--core", action="store_true", help="only fetch voice packs bundled in the core zip (build-release.sh PACKS)")
    fe.add_argument("--pack", action="append", default=[], help="only fetch named voice pack(s) (repeatable)")
    pr = sub.add_parser("prune")
    pr.add_argument("--repo", default=REPO)
    pr.add_argument("--target", choices=("r2", "github"), default=None,
                    help="prune target (default: $LORE_AUDIO_TARGET or r2)")
    pr.add_argument("--keep-releases", type=int, default=KEEP_RELEASES, metavar="N",
                    help=f"keep the zips the last N releases' tags name (default {KEEP_RELEASES})")
    pr.add_argument("--dry-run", action="store_true", help="list what it would delete, with sizes; delete nothing")
    args = ap.parse_args(argv)
    try:
        return {"manifest": cmd_manifest, "upload": cmd_upload, "fetch": cmd_fetch, "prune": cmd_prune}[args.cmd](args)
    except (Failure, OSError, zipfile.BadZipFile) as e:
        print(f"audio_assets: {e}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
