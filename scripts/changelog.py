#!/usr/bin/env python3
"""CHANGELOG.md is where release notes end up; this spreads them to the website, GitHub and CurseForge.

Each PR writes its player-facing notes in a fragment of its own, changelog.d/<branch>.md (- bullets), so PRs don't
collide in CHANGELOG.md (0.14.0: nearly every PR conflicted there). The next version's notes are whatever is under
"## Unreleased" in CHANGELOG.md (where the release notes pass puts the highlights), then each fragment's, in file-name
order. The stamp writes them into the version's section and deletes the fragments.

  changelog.py notes VERSION        print VERSION's notes (Markdown); falls back to the next version's notes (above)
                                    if VERSION has no section yet. Exit 1 if there's nothing to say.
  changelog.py curseforge VERSION   print VERSION's notes formatted as one tight Markdown '- ' bullet list for
                                    CurseForge (no blank lines between bullets; un-bulleted paragraphs prefixed).
                                    Exit 1 if there's nothing to say.
  changelog.py stamp VERSION        rename "## Unreleased" to "## VERSION (today)", with the fragments' notes after its
                                    own, start a fresh, empty Unreleased, and delete the fragments
  changelog.py site INDEX_HTML      write the website's copies from CHANGELOG.md: the landing page's version, its
                                    "New in" strip (and a changelog block, if the page has one), the What's new page
                                    (whats-new.html next to it) and the newest version in header.js (the What's new dot)
  changelog.py addon NOTES_LUA      write the newest version's notes for the add-on's What's new card (Notes.lua),
                                    without the changes about plans, prices or Willo accounts (NOT_FOR_ADDON)
  changelog.py merge-back VERSION SHIPPED BEFORE TARGET   a release branch's merge-back (release.sh): TARGET (main's
                                    CHANGELOG.md) gets SHIPPED's "## VERSION" section verbatim, above its newest version,
                                    and loses from its Unreleased the lines BEFORE (the release's, just before the stamp)
                                    had there, each as many times as it had it. Once TARGET has the section, nothing
  changelog.py lint VERSION         check VERSION's notes (as `notes` finds them) read like changelog.d/README.md asks;
                                    exit 1 with what to fix. The notes pass runs it; release.sh only warns

Standard library only: the public repo's release workflow runs it too.
"""

import datetime
import html
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CHANGELOG = ROOT / "CHANGELOG.md"
FRAGMENTS = ROOT / "changelog.d"   # one PR's notes per file (changelog.d/README.md)
HEADING = re.compile(r"^## (Unreleased|\d+\.\d+\.\d+)\b.*$", re.M)
BEGIN, END = "<!-- changelog:begin", "<!-- changelog:end -->"
WN_BEGIN, WN_END = "<!-- whatsnew:begin", "<!-- whatsnew:end -->"   # whats-new.html
NB_BEGIN, NB_END = "<!-- newbar:begin", "<!-- newbar:end -->"       # index.html, under the cover and the book
LATEST = re.compile(r'(const LATEST = ")[^"]*(";\s*// changelog)')   # header.js
DATED = re.compile(r"^## (\d+\.\d+\.\d+) \((\d{4})-(\d{2})-(\d{2})\)", re.M)
MONTHS = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October",
          "November", "December"]
HIGHLIGHTS = 3   # how many changes the strip and the What's new page lead with
# The add-on never talks about plans (LOR-790): its card leaves out a change that names a plan, a price or a Willo
# account; the website, GitHub and CurseForge keep it. The plan names are the site's (site/lib/billing.js PLANS; the
# public repo this also runs in has no site, so they're here: keep them the same).
PLAN_NAMES = ("Adventurer", "Hero", "Champion", "Legend")
NOT_FOR_ADDON = (re.compile(r"\b(?:" + "|".join(PLAN_NAMES) + r")\b"),
                 re.compile(r"\$\d|\bprices?\b|\bsubscri|\bplans?\b|\bper month\b|\bfree (?:answers|months?|trial)\b"
                            r"|\bbonus answers\b|\b(?:your|an?|Willo's) accounts?\b|\bsign(?:ed|s)? in\b|\binvit(?:e|es|ed)\b|\breferr", re.I))
# Lore Forever's notes are the add-on's alone (Mike, 11/18, of the site's What's new: "also has Willo. It's kinda
# weird... Need to move it to Willo"). Her changes wait in changelog.d/willo/ for her own release (release-willo.sh).
WILLO = re.compile(r"\bWillo\b")
MAX_ITEMS, MAX_CHARS = 8, 220   # a few lines, one per theme, none technical (Mike, 2026-10-22). 0.26.0's notes were
                                # fine but for the 290-character line naming a setting


def sections(text: str) -> list[tuple[str, str]]:
    """[(version or 'Unreleased', body)], newest first, in file order."""
    marks = list(HEADING.finditer(text))
    return [(m.group(1), text[m.end():marks[i + 1].start() if i + 1 < len(marks) else len(text)].strip())
            for i, m in enumerate(marks)]


def fragments() -> list[Path]:
    """The fragments waiting for the next release, in file-name order (no git needed: qa-artifact.sh stamps an archive,
    and its Notes.lua has to be the release's byte for byte)."""
    return sorted(p for p in FRAGMENTS.glob("*.md") if p.name != "README.md") if FRAGMENTS.is_dir() else []


def unreleased(text: str) -> str:
    """The next version's notes: CHANGELOG.md's under "## Unreleased", then each fragment's. A heading line in a
    fragment would start a section of its own there, so it's left out."""
    parts = [dict(sections(text)).get("Unreleased", "")]
    parts += ["\n".join(line for line in p.read_text().splitlines() if not line.startswith("#")).strip()
              for p in fragments()]
    return "\n\n".join(part for part in parts if part)


def notes(version: str) -> str:
    text = CHANGELOG.read_text()
    return dict(sections(text)).get(version) or unreleased(text)


def notes_at_ref(version: str, ref: str) -> str:
    """Notes for VERSION read from git commit/ref without modifying the working tree."""
    text = subprocess.check_output(["git", "-C", str(ROOT), "show", f"{ref}:CHANGELOG.md"], text=True)
    existing = dict(sections(text)).get(version)
    if existing:
        return existing
    parts = [dict(sections(text)).get("Unreleased", "")]
    listed = subprocess.run(
        ["git", "-C", str(ROOT), "ls-tree", "--name-only", ref, "changelog.d/"],
        capture_output=True, text=True, check=False,
    )
    if listed.returncode == 0:
        for path in sorted(listed.stdout.splitlines()):
            if not path.endswith(".md") or path.endswith("/README.md"):
                continue
            frag = subprocess.check_output(["git", "-C", str(ROOT), "show", f"{ref}:{path}"], text=True)
            cleaned = "\n".join(line for line in frag.splitlines() if not line.startswith("#")).strip()
            if cleaned:
                parts.append(cleaned)
    return "\n\n".join(part for part in parts if part)


def curseforge_notes(body: str) -> str:
    """Format release notes as one tight Markdown '- ' bullet list for CurseForge (LOR-1648).

    Blank lines between bullets render as loose list items (`<li><p>...</p></li>`) on curseforge.com, putting the
    bullet dot above the text, and un-bulleted paragraphs break out of `<ul>`. Collapse wrapped continuations onto
    their item, prefix un-bulleted paragraphs with '- ', and emit no blank lines between bullets.
    """
    items: list[str] = []
    in_item = False
    for line in body.splitlines():
        stripped = line.strip()
        if not stripped:
            in_item = False
            continue
        if re.match(r"^\s*[-*]\s+", line):
            items.append(re.sub(r"^\s*[-*]\s+", "", line).strip())
            in_item = True
        elif in_item and items:
            items[-1] += " " + stripped
        else:
            items.append(stripped)
            in_item = True
    return "\n".join(f"- {item}" for item in items if item)


def stamp(version: str) -> None:
    text = CHANGELOG.read_text()
    if any(v == version for v, _ in sections(text)):
        return   # already stamped (rerun after a failure)
    today = datetime.date.today().isoformat()
    head = re.search(r"^## Unreleased\b.*$", text, flags=re.M)
    if not head:
        sys.exit(f"changelog: no '## Unreleased' section in {CHANGELOG.name}")
    after = HEADING.search(text, head.end())
    body = unreleased(text)
    CHANGELOG.write_text(text[:head.start()] + f"## Unreleased\n\n## {version} ({today})\n\n"
                         + (body + "\n\n" if body else "") + (text[after.start():] if after else ""))
    for p in fragments():
        p.unlink()


def merge_back(version: str, shipped: str, before: str, target: str) -> str:
    """main's CHANGELOG.md (target) after a release that shipped from its own branch: the version's section as shipped,
    and main's Unreleased without the lines that went out in it (by count: the nightly "Corrected lore in N entries."
    repeats on different days), never matched against the stamped text, which the notes pass may have reworded."""
    if any(v == version for v, _ in sections(target)):
        return target
    marks = list(HEADING.finditer(shipped))
    i = next((k for k, m in enumerate(marks) if m.group(1) == version), None)
    if i is None:
        sys.exit(f"changelog: the shipped CHANGELOG.md has no '## {version}' section")
    section = shipped[marks[i].start():marks[i + 1].start() if i + 1 < len(marks) else len(shipped)].rstrip() + "\n\n"
    gone: dict[str, int] = {}
    for line in dict(sections(before)).get("Unreleased", "").splitlines():
        if line.strip():
            gone[line.rstrip()] = gone.get(line.rstrip(), 0) + 1
    head = re.search(r"^## Unreleased\b.*$", target, flags=re.M)
    if not head:
        sys.exit("changelog: main's CHANGELOG.md has no '## Unreleased' section")
    after = HEADING.search(target, head.end())
    kept = []
    for line in target[head.end():after.start() if after else len(target)].splitlines():
        if line.strip() and gone.get(line.rstrip(), 0) > 0:
            gone[line.rstrip()] -= 1
            continue
        kept.append(line)
    body = "\n".join(kept).strip()
    return (target[:head.end()] + "\n\n" + (body + "\n\n" if body else "") + section
            + (target[after.start():] if after else ""))


def _bullets(body: str) -> list[str]:
    """Markdown '- item' lines (with indented continuation lines) -> item texts."""
    items: list[str] = []
    for line in body.splitlines():
        if re.match(r"^\s*[-*] ", line):
            items.append(re.sub(r"^\s*[-*] ", "", line).strip())
        elif line.strip() and items:
            items[-1] += " " + line.strip()
    return items


def _inline(text: str) -> str:
    text = html.escape(text, quote=False)
    text = re.sub(r"\*\*(.+?)\*\*", r"<strong>\1</strong>", text)
    return re.sub(r"`(.+?)`", r"<code>\1</code>", text)


def site(index_html: Path) -> None:
    released = [(v, b) for v, b in sections(CHANGELOG.read_text()) if v != "Unreleased"]
    if not released:
        sys.exit("changelog: no released versions in CHANGELOG.md")
    page = index_html.read_text()
    page, n = re.subn(r"(<li>Version <strong>)[^<]*(</strong></li>)", rf"\g<1>{released[0][0]}\g<2>", page)
    if n != 1:
        sys.exit(f"changelog: expected one '<li>Version <strong>...' in {index_html}")
    # The landing page dropped its Changelog tab in the 2026-10-15 revamp (What's new has every version), so the
    # block is filled only where a page still has one.
    start, end = page.find(BEGIN), page.find(END)
    if start >= 0 and end > start:
        line_start = page.rfind("\n", 0, start) + 1
        indent = page[line_start:start]
        out = [f"{BEGIN} (written by scripts/changelog.py from CHANGELOG.md; edit that instead) -->"]
        for version, body in released:
            out.append(f"<h3>{version}</h3>")
            out.append("<ul>")
            out += [f"  <li>{_inline(item)}</li>" for item in _bullets(body)]
            out.append("</ul>")
        out.append(END)
        page = page[:line_start] + "\n".join(indent + l for l in out) + page[end + len(END):]
    page = _fill(page, NB_BEGIN, NB_END, newbar(*released[0]), index_html)
    index_html.write_text(page)
    whats_new = index_html.with_name("whats-new.html")
    whats_new.write_text(_fill(whats_new.read_text(), WN_BEGIN, WN_END, whats_new_block(released), whats_new))
    header = index_html.with_name("header.js")
    script, n = LATEST.subn(rf"\g<1>{released[0][0]}\g<2>", header.read_text())
    if n != 1:
        sys.exit(f"changelog: expected one 'const LATEST = \"...\";   // changelog' in {header}")
    header.write_text(script)


def _fill(page: str, begin: str, end: str, lines: list[str], where: Path) -> str:
    """page with the block from `begin ... -->` to `end` replaced by lines, at the begin marker's indent."""
    start, stop = page.find(begin), page.find(end)
    if start < 0 or stop < start:
        sys.exit(f"changelog: {where} has no '{begin} ... {end}' block")
    line_start = page.rfind("\n", 0, start) + 1
    indent = page[line_start:start]
    block = [f"{begin} (written by scripts/changelog.py from CHANGELOG.md; edit that instead) -->", *lines, end]
    return page[:line_start] + "\n".join(indent + l for l in block) + page[stop + len(end):]


def _dates() -> dict[str, str]:
    """{version: "October 3, 2026"} for every dated version heading."""
    return {m.group(1): f"{MONTHS[int(m.group(3)) - 1]} {int(m.group(4))}, {m.group(2)}"
            for m in DATED.finditer(CHANGELOG.read_text())}


def _lead(item: str) -> tuple[str, str]:
    """A change's bold lead-in without its trailing punctuation, and the rest; ("", item) when it has none."""
    m = re.match(r"\*\*(.+?)\*\*\s*(.*)$", item)
    if not m:
        return "", item
    return m.group(1).rstrip(":,;. "), m.group(2)


def _first_sentence(text: str) -> str:
    text = re.split(r"(?<=[.!?])\s+(?=[A-Z])", text.strip(), maxsplit=1)[0]
    return text[:1].upper() + text[1:]


def _anchor(version: str) -> str:
    return "v" + version.replace(".", "-")


def highlights(body: str) -> list[tuple[str, str]]:
    """The first HIGHLIGHTS changes that have a bold lead-in: (lead, rest)."""
    return [x for x in map(_lead, _bullets(body)) if x[0]][:HIGHLIGHTS]


def addon_items(body: str) -> list[str]:
    """Bullets in body that reach the add-on's Notes.lua (excluding plan/Willo-account items)."""
    return [item for item in _bullets(body) if not any(r.search(item) for r in NOT_FOR_ADDON)]


def addon_highlights(version: str, body: str | None = None) -> list[tuple[str, str]]:
    """Non-excluded bullets with a bold lead-in (**...**) that populate Notes.lua / WhatsNew.lua."""
    text = notes(version) if body is None else body
    return [x for x in map(_lead, addon_items(text)) if x[0]][:HIGHLIGHTS]


def newbar(version: str, body: str) -> list[str]:
    """The home page's "New in" strip: the newest version's headline changes, each a link to its notes. The inline
    script shows it before the page paints unless you've already caught up (lf-seen, see header.js). A version with no
    headline change (small fixes alone) has no strip: it would announce nothing."""
    if not highlights(body):
        return []
    links, sep = [], '<span class="newbar-sep" aria-hidden="true">&middot;</span>'
    for i, (lead, _) in enumerate(highlights(body)):
        cls = ' class="newbar-more"' if i else ""
        links.append(f'<a{cls} href="/whats-new#{_anchor(version)}">{_inline(lead)}</a>')
    return [
        f'<aside class="newbar" id="newbar" data-version="{version}" aria-label="New in {version}" hidden>',
        '  <div class="wrap newbar-in">',
        f'    <span class="tag tag-new">New in {version}</span>',
        f'    {sep.join(links)}',
        '    <a class="newbar-all" href="/whats-new">See what\'s new</a>',
        '  </div>',
        '  <button class="newbar-x" type="button" aria-label="Hide until the next version">&times;</button>',
        '</aside>',
        '<script>(() => { const bar = document.getElementById("newbar"); let seen = null;',
        '  try { seen = localStorage.getItem("lf-seen"); } catch (e) { /* no storage: always show it */ }',
        '  if (seen !== bar.dataset.version) bar.hidden = false; })();</script>',
    ]


def whats_new_block(released: list[tuple[str, str]]) -> list[str]:
    """The What's new page: the newest version open, its headline changes as cards, then every older one folded."""
    dates, out = _dates(), []
    for i, (version, body) in enumerate(released):
        items = _bullets(body)
        count = f"{len(items)} change{'s' if len(items) != 1 else ''}"
        when = f'<span class="wn-date">{dates[version]}</span>' if version in dates else ""
        out.append(f'<article class="wn-ver" id="{_anchor(version)}" data-version="{version}">')
        if i == 0:
            out.append(f'  <div class="wn-head"><h2>{version}</h2>{when}</div>')
            cards = highlights(body)
            if cards:   # a version of small fixes alone has none, and no empty row of cards
                out.append('  <div class="wn-hl">')
                for lead, rest in cards:
                    out.append(f'    <section class="wn-card"><h3>{_inline(lead)}</h3><p>{_inline(_first_sentence(rest))}</p></section>')
                out.append("  </div>")
            out.append(f'  <details class="wn-all" open><summary>All {count} in {version}</summary>')
        else:
            out.append(f'  <details class="wn-all"><summary><h2>{version}</h2>{when}'
                       f'<span class="wn-n">{count}</span></summary>')
        out.append("    <ul>")
        out += [f"      <li>{_inline(item)}</li>" for item in items]
        out.append("    </ul>")
        out.append("  </details>")
        out.append("</article>")
    return out


def lint(version: str) -> list[str]:
    """What breaks changelog.d/README.md's rules in VERSION's notes: too many lines, a long one, a quoted settings
    name, a theme twice, a line about Willo (hers go on her own page). A short plain line (\"Corrected lore in 22 entries.\") is fine. Empty when they read fine."""
    items, problems, leads = _bullets(notes(version)), [], set()
    if len(items) > MAX_ITEMS:
        problems.append(f"{len(items)} lines; keep at most {MAX_ITEMS}, one per theme (merge or drop the rest)")
    for item in items:
        lead, _ = _lead(item)
        plain = _plain(item)
        short = plain[:60]
        if len(plain) > MAX_CHARS:
            problems.append(f"{len(plain)} characters; keep it under {MAX_CHARS}: {short}")
        if re.search(r"[\"“”]", plain):
            problems.append(f"a quoted name (settings names are internals): {short}")
        if WILLO.search(plain):
            problems.append(f"names Willo: a change to her goes in changelog.d/willo/, her own What's new: {short}")
        if lead and lead.lower() in leads:
            problems.append(f"the same lead-in twice; one line per theme: {lead}")
        leads.add(lead.lower())
    return problems


def _lua(text: str) -> str:
    """A Lua string literal (double-quoted, escaped)."""
    return '"' + text.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n") + '"'


def _plain(text: str) -> str:
    """Markdown to the game's text: no ** or backticks, and > for the arrow the game's fonts may not have."""
    text = re.sub(r"\*\*(.+?)\*\*", r"\1", text)
    text = re.sub(r"`(.+?)`", r"\1", text)
    return text.replace("\u203a", ">").strip()


def addon(notes_lua: Path) -> None:
    """The newest released version's notes as Lua, for the add-on's What's new card (WhatsNew.lua) and its release day
    (Updates.lua), when its heading has one: each change as
    {lead-in without its trailing punctuation, the rest, the lead-in as written}; a change with no bold lead-in has
    an empty first and third field."""
    released = [(v, b) for v, b in sections(CHANGELOG.read_text()) if v != "Unreleased"]
    if not released:
        sys.exit("changelog: no released versions in CHANGELOG.md")
    version, body = released[0]
    # Its release day too, from the heading: how old this build is tells the add-on it may be out of date (Updates.lua).
    day = next(("-".join(m.group(2, 3, 4)) for m in DATED.finditer(CHANGELOG.read_text()) if m.group(1) == version), None)
    out = ["-- The newest version's notes, for the What's new card (WhatsNew.lua). Written by scripts/changelog.py addon",
           "-- from CHANGELOG.md at each release: edit that, not this.", "", "local _, ns = ...", "ns.Notes = {",
           f"  version = {_lua(version)},"] + ([f"  released = {_lua(day)},"] if day else []) + ["  items = {"]
    for item in _bullets(body):
        if any(r.search(item) for r in NOT_FOR_ADDON):
            continue
        m = re.match(r"\*\*(.+?)\*\*\s*(.*)$", item)
        raw, rest = (m.group(1), m.group(2)) if m else ("", item)
        lead = raw.rstrip(":,;. ")
        out.append(f"    {{ {_lua(_plain(lead))}, {_lua(_plain(rest))}, {_lua(_plain(raw))} }},")
    out += ["  },", "}", ""]
    notes_lua.write_text("\n".join(out))


def main(argv: list[str]) -> int:
    if len(argv) == 5 and argv[0] == "merge-back":
        _, version, shipped, before, target = argv
        text = merge_back(version, Path(shipped).read_text(), Path(before).read_text(), Path(target).read_text())
        Path(target).write_text(text)
        return 0
    if len(argv) == 4 and argv[0] == "check-addon" and argv[2] == "--ref":
        version, ref = argv[1], argv[3]
        if not addon_highlights(version, notes_at_ref(version, ref)):
            print(f"changelog: {version} at {ref[:12]} has no add-on highlight (need at least one non-excluded "
                  f"**bold** bullet for Notes.lua / What's new card)", file=sys.stderr)
            return 1
        return 0
    if len(argv) != 2 or argv[0] not in ("notes", "curseforge", "stamp", "site", "addon", "lint", "check-addon"):
        print(__doc__, file=sys.stderr)
        return 2
    cmd, arg = argv
    if cmd == "check-addon":
        if not addon_highlights(arg):
            print(f"changelog: {arg} has no add-on highlight (need at least one non-excluded **bold** bullet for "
                  f"Notes.lua / What's new card)", file=sys.stderr)
            return 1
        return 0
    if cmd == "notes":
        body = notes(arg)
        if not body:
            print(f"changelog: nothing under '## {arg}' or '## Unreleased' in CHANGELOG.md, and no changelog.d/*.md",
                  file=sys.stderr)
            return 1
        print(body)
    elif cmd == "curseforge":
        body = curseforge_notes(notes(arg))
        if not body:
            print(f"changelog: nothing under '## {arg}' or '## Unreleased' in CHANGELOG.md, and no changelog.d/*.md",
                  file=sys.stderr)
            return 1
        print(body)
    elif cmd == "stamp":
        stamp(arg)
    elif cmd == "addon":
        addon(Path(arg))
    elif cmd == "lint":
        problems = lint(arg)
        for problem in problems:
            print(f"changelog: {problem}", file=sys.stderr)
        return 1 if problems else 0
    else:
        site(Path(arg))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
