#!/usr/bin/env python3
"""Keep paper/ and an Overleaf project in step without Overleaf's paid Git features, using zip downloads.

    .venv/bin/python scripts/build/overleaf_sync.py pack            # zip of paper/ to create the Overleaf project
    .venv/bin/python scripts/build/overleaf_sync.py pull [ZIP]      # bring Overleaf edits back (default: newest
                                                                    #   matching zip in ~/Downloads)
    .venv/bin/python scripts/build/overleaf_sync.py status          # files changed here that Overleaf lacks

How it works. paper/.overleaf-base/ holds, for every synced file, the last version known to be in Overleaf (the
"base"); paper/.overleaf-sync.json records which zip was pulled last. On `pull` each file is compared three ways
(here, base, Overleaf zip):
  - Overleaf changed it, here did not   -> the Overleaf version is copied in;
  - here changed it, Overleaf did not   -> kept; listed under "upload to Overleaf";
  - both changed it                     -> merged line by line (git merge-file); where the same lines changed on both
                                           sides, both versions are kept between conflict markers in the file, to be
                                           resolved by hand (pull and status refuse to run while markers remain);
  - generated files (tables/, figures/, numbers_tariff.tex) are never copied in: scripts write them. An Overleaf
    edit to one is reported, so it can be moved into the script that writes the file.
New files made in Overleaf (a new chapter, an uploaded image) are copied in. Deletions are never carried out, only
reported, and a file deleted on one side but edited on the other is kept. Safety checks: a zip from another project
(fewer than half of the synced files; --force) or downloaded before the last pull or the pack (--allow-older) is
refused. Files whose names differ only in letter case are never merged into one another. Paths git ignores (e.g. the signed
declaration) are never copied. `pull` needs a clean paper/ and changes the working tree only: review
`git diff -- paper`, then commit (base and .overleaf-sync.json included).
"""
import argparse
import datetime as dt
import fnmatch
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import unicodedata
import zipfile
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent.parent
PAPER = ROOT / "paper"
BASE = PAPER / ".overleaf-base"
STATE = PAPER / ".overleaf-sync.json"
PACK = PAPER / "build" / "overleaf-upload.zip"
DOWNLOADS = Path.home() / "Downloads"
MARKER = re.compile(rb"^(<<<<<<< here \(repo\)|>>>>>>> Overleaf)\s*$", re.M)
CONFLICT_DIR = PAPER / "build" / "overleaf-conflicts"

# Written by scripts, never taken back from Overleaf.
GENERATED = ["tables/*", "figures/*", "numbers_tariff.tex"]
# Repo-only files: not sent to Overleaf, ignored if they appear in a zip. latexmkrc stays local: its out_dir is for the
# local build, and Overleaf picks pdfLaTeX + biber by itself (the pack compiles to the same PDF without it).
LOCAL_ONLY = ["Makefile", "README.md", "revision.md", ".gitignore", "latexmkrc", ".overleaf-sync.json",
              ".overleaf-base/*", "build/*"]
# Overleaf / LaTeX / OS clutter that may sit in a downloaded zip.
JUNK = ["__MACOSX/*", "*.DS_Store", "Thumbs.db", "._*", "*/._*", "output.*", "*_Masterarbeit_Abgabeversion_*.pdf",
        *[f"*.{e}" for e in ("aux", "log", "out", "toc", "bbl", "blg", "bcf", "run.xml", "fls", "fdb_latexmk",
                             "synctex.gz", "synctex", "lof", "lot", "loa", "xdv", "nav", "snm", "vrb", "idx", "ind",
                             "ilg", "glo", "gls", "glg", "ist", "thm", "pdfsync", "dvi", "bak", "swp")]]
TEXT = {".tex", ".bib", ".sty", ".cls", ".bst", ".txt", ".md", ".cfg"}


def nfc(s):
    return unicodedata.normalize("NFC", s)


def match(path, patterns):
    return any(fnmatch.fnmatch(path, p) for p in patterns)


def is_generated(path):
    return match(path.casefold(), GENERATED)


def is_text(path):
    return Path(path).suffix.lower() in TEXT


def git(*args, input=None):
    return subprocess.run(["git", *args], cwd=ROOT, capture_output=True, input=input, check=True)


def git_paths(*args):
    out = git(*args, "-z", "--", "paper").stdout.decode("utf-8").split("\0")
    return {nfc(p[len("paper/"):]) for p in out if p.startswith("paper/") and len(p) > len("paper/")}


def local_files(untracked=True):
    """Files under paper/ that belong in Overleaf: tracked, plus untracked-but-not-ignored ones."""
    files = git_paths("ls-files")
    if untracked:
        files |= git_paths("ls-files", "--others", "--exclude-standard")
    return sorted(p for p in files if not match(p, LOCAL_ONLY) and (PAPER / p).is_file())


def git_ignored(paths):
    if not paths:
        return set()
    stdin = b"\0".join(f"paper/{p}".encode() for p in paths) + b"\0"
    r = subprocess.run(["git", "check-ignore", "--stdin", "-z"], cwd=ROOT, input=stdin, capture_output=True)
    return {nfc(p[len("paper/"):]) for p in r.stdout.decode().split("\0") if p.startswith("paper/")}


def base_files():
    if not BASE.exists():
        return []
    return sorted(nfc(str(p.relative_to(BASE))) for p in BASE.rglob("*") if p.is_file())


def read(root, path, exact):
    """Bytes of root/path, but only if path is one of the exact names in `exact` (the Mac file system ignores case)."""
    return (root / path).read_bytes() if path in exact else None


def write(root, path, data):
    f = root / path
    f.parent.mkdir(parents=True, exist_ok=True)
    f.write_bytes(data)


def exact_exists(root, path):
    """True only if every part of path exists with exactly this letter case (the Mac file system ignores case)."""
    d = root
    for part in Path(path).parts:
        if not d.is_dir() or part not in {nfc(x) for x in os.listdir(d)}:
            return False
        d = d / part
    return True


def case_clash(root, path):
    """The first existing folder or file whose name equals a part of path except in letter case, else None."""
    d = root
    for part in Path(path).parts:
        if not d.is_dir():
            return None
        names = {nfc(x) for x in os.listdir(d)}
        if part not in names:
            other = next((x for x in names if x.casefold() == part.casefold()), None)
            return str((d / other).relative_to(root)) if other else None
        d = d / part
    return None


def rename_base(old, new):
    """Move a base file to a name differing only in case, in two steps (safe on a case-insensitive disk)."""
    tmp = BASE / (old + ".case-rename-tmp")
    (BASE / old).rename(tmp)
    write(BASE, new, tmp.read_bytes())
    tmp.unlink()


def remove_base(path):
    if not exact_exists(BASE, path):
        return
    f = BASE / path
    f.unlink()
    for d in f.parents:
        if d == BASE or any(d.iterdir()):
            break
        d.rmdir()


def paper_dirty():
    return git("status", "--porcelain", "--", "paper").stdout.decode().strip()


def refuse_markers():
    left = [p for p in local_files() if MARKER.search((PAPER / p).read_bytes())]
    if left:
        sys.exit("unresolved Overleaf conflict markers in:\n  " + "\n  ".join(left) + "\nresolve them first.")


def load_state():
    return json.loads(STATE.read_text()) if STATE.exists() else {}


# ---------------------------------------------------------------------------------------------------------- pack
def cmd_pack(args):
    if paper_dirty() and not args.allow_dirty:
        sys.exit("paper/ has uncommitted changes; commit them first (or pass --allow-dirty).\n" + paper_dirty())
    refuse_markers()
    if base_files() and not args.reset:
        sys.exit("paper/.overleaf-base/ already exists: the Overleaf project was set up before.\n"
                 "Use `status` to see what to upload, or pass --reset to start a new Overleaf project from scratch.")
    files = local_files()
    PACK.parent.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(PACK, "w", zipfile.ZIP_DEFLATED) as z:
        for p in files:
            z.write(PAPER / p, p)
    if BASE.exists():
        shutil.rmtree(BASE)
    for p in files:
        write(BASE, p, (PAPER / p).read_bytes())
    STATE.write_text(json.dumps({"packed": dt.datetime.now().isoformat(timespec="seconds")}, indent=1) + "\n")
    print(f"wrote {PACK.relative_to(ROOT)} ({len(files)} files, {PACK.stat().st_size / 1e6:.1f} MB)")
    print("In Overleaf: New project > Upload project > choose that zip. If Overleaf did not pick main.tex as the main")
    print("document, set it in Menu > Main document; the compiler is pdfLaTeX (the default).")
    print("Then commit paper/.overleaf-base/ and paper/.overleaf-sync.json: they record what Overleaf holds.")


# ---------------------------------------------------------------------------------------------------------- pull
def zip_entries(zpath):
    """({path relative to the project root: ZipInfo}, newest entry time) after dropping junk and one top folder."""
    try:
        z = zipfile.ZipFile(zpath)
    except (zipfile.BadZipFile, OSError) as e:
        sys.exit(f"cannot open {zpath}: {e}")
    entries = {}
    for i in z.infolist():
        if i.is_dir():
            continue
        name = i.filename
        if not i.flag_bits & 0x800:                          # not flagged UTF-8: Mac/Windows zippers mislabel it
            try:
                name = name.encode("cp437").decode("utf-8")
            except (UnicodeEncodeError, UnicodeDecodeError):
                pass
        name = nfc(name)
        if match(name, JUNK):
            continue
        entries[name] = i
    if "main.tex" not in entries:
        tops = {n.split("/", 1)[0] for n in entries}
        if len(tops) == 1 and all("/" in n for n in entries) and f"{next(iter(tops))}/main.tex" in entries:
            pre = next(iter(tops)) + "/"
            entries = {n[len(pre):]: i for n, i in entries.items()}
    entries = {n: i for n, i in entries.items() if not match(n, LOCAL_ONLY)}
    newest = max((dt.datetime(*i.date_time) for i in entries.values()), default=None)
    return z, entries, newest


def overlap(entries, base):
    return len(set(entries) & set(base)) / max(len(base), 1)


def find_zip(arg, base):
    if arg:
        z = Path(arg).expanduser()
        if not z.is_file():
            sys.exit(f"no such file: {z}")
        return z
    cands = sorted((p for p in DOWNLOADS.glob("*.zip") if p.is_file()), key=lambda p: p.stat().st_mtime, reverse=True)
    for z in cands:
        try:
            with zipfile.ZipFile(z) as zz:
                names = {nfc(n) for n in zz.namelist()}
        except (zipfile.BadZipFile, OSError):
            continue
        stripped = {n.split("/", 1)[1] if "/" in n else n for n in names}
        if "main.tex" in names | stripped and max(overlap(names, base), overlap(stripped, base)) >= 0.5:
            return z
    sys.exit(f"no zip of this thesis found in {DOWNLOADS} (Overleaf: Menu > Download > Source); "
             "or pass the path of the zip")


def merge3(local, base, theirs):
    """git merge-file on three byte strings; returns (merged bytes, clean?)."""
    with tempfile.TemporaryDirectory() as d:
        paths = []
        for name, data in (("local", local), ("base", base), ("overleaf", theirs)):
            p = Path(d) / name
            p.write_bytes(data)
            paths.append(str(p))
        r = subprocess.run(["git", "merge-file", "-p", "-L", "here (repo)", "-L", "last sync", "-L", "Overleaf",
                            *paths], capture_output=True)
        if r.returncode < 0 or r.returncode > 127:
            sys.exit(f"git merge-file failed: {r.stderr.decode(errors='replace')}")
        return r.stdout, r.returncode == 0


def is_utf8(*blobs):
    try:
        for b in blobs:
            b.decode("utf-8")
        return True
    except UnicodeDecodeError:
        return False


def cmd_pull(args):
    base_list = base_files()
    if not base_list:
        sys.exit("no paper/.overleaf-base/: run `pack` first (it records what the Overleaf project starts from).")
    if paper_dirty():
        sys.exit("paper/ has uncommitted changes; commit or stash them first, so the pull shows only Overleaf's "
                 "edits.\n" + paper_dirty())
    refuse_markers()
    zpath = find_zip(args.zip, base_list)
    zf, entries, newest = zip_entries(zpath)
    if "main.tex" not in entries:
        sys.exit(f"{zpath.name} has no main.tex at its root: is it the Overleaf project download (Download > Source)?")
    zip_sha = hashlib.sha256(zpath.read_bytes()).hexdigest()
    mtime = dt.datetime.fromtimestamp(zpath.stat().st_mtime)
    print(f"Overleaf zip: {zpath}\n  downloaded {mtime:%Y-%m-%d %H:%M}, {len(entries)} files\n")

    share = overlap(entries, base_list)
    if share < 0.5 and not args.force:
        sys.exit(f"only {share:.0%} of the synced files are in this zip: it looks like another project. "
                 "Nothing changed (--force to pull anyway).")
    state = load_state()
    last = state.get("zip_mtime") if state.get("zip_sha256") != zip_sha else None
    for when, what in ((last, "the zip pulled last"), (state.get("packed"), "the pack the Overleaf project was made from")):
        if when and mtime < dt.datetime.fromisoformat(when) and not args.allow_older:
            sys.exit(f"this zip was downloaded {mtime:%Y-%m-%d %H:%M:%S}, before {what} ({when}): pulling it could "
                     "undo newer Overleaf text. Download the project again. Nothing changed (--allow-older to pull "
                     "anyway).")

    try:
        remote = {n: zf.read(i) for n, i in entries.items()}
    except (zipfile.BadZipFile, zlib.error, EOFError, OSError) as e:
        sys.exit(f"cannot read {zpath.name}: {e}")
    for n in remote:
        if ".." in Path(n).parts or Path(n).is_absolute():
            sys.exit(f"refusing unsafe path in zip: {n}")

    local_set, base_set = set(local_files()), set(base_list)
    renamed = []
    for b in sorted(base_set - local_set - set(remote)):    # renamed here by case (git mv), as Overleaf has it
        new = next((n for n in local_set & set(remote) - base_set if n.casefold() == b.casefold()), None)
        if new:
            rename_base(b, new)
            base_set = (base_set - {b}) | {new}
            renamed.append(f"{b} -> {new}")
    known = local_set | base_set
    folded = {p.casefold(): p for p in known}
    keys = {k: [] for k in ("taken", "merged", "new_in", "new_generated", "conflict", "restored",
                            "generated_edited", "kept", "renamed_case", "ignored", "deleted_ol_clean",
                            "deleted_ol_edited", "deleted_here", "deleted_both", "case_synced", "case_folder",
                            "binary_conflict")}
    keys["case_synced"] = renamed
    skip = set()
    for n in list(remote):                                   # name differs from a known file only in case
        if n not in known and n.casefold() in folded:
            old = folded[n.casefold()]
            keys["renamed_case"].append(f"{old} -> {n}")
            skip |= {n, old}
    ignored = git_ignored([n for n in remote if n not in known])
    for n in sorted(ignored):
        keys["ignored"].append(n)
    skip |= ignored

    for p in sorted((set(remote) | base_set) - skip):
        theirs = remote.get(p)
        base = read(BASE, p, base_set)
        local = read(PAPER, p, local_set)
        if theirs is None:                                   # gone from Overleaf
            if local is None:
                remove_base(p)
                keys["deleted_both"].append(p)
            elif local == base:
                keys["deleted_ol_clean"].append(p)
            else:
                keys["deleted_ol_edited"].append(p)
            continue
        if local is None and base is None:                   # new in Overleaf
            clash = case_clash(PAPER, p) or case_clash(BASE, p)
            if clash:
                keys["case_folder"].append(f"{p}  (here: {clash})")
                continue
            write(PAPER, p, theirs)
            write(BASE, p, theirs)
            keys["new_generated" if is_generated(p) else "new_in"].append(p)
            continue
        if local is None:                                    # deleted here
            if theirs == base:
                keys["deleted_here"].append(p)
            else:
                write(PAPER, p, theirs)
                write(BASE, p, theirs)
                keys["restored"].append(p)
            continue
        if theirs == local:                                  # same on both sides
            if theirs != base:
                write(BASE, p, theirs)
            continue
        if theirs == base:                                   # only here changed
            keys["kept"].append(p)
            continue
        if is_generated(p):                                  # Overleaf edited a script-written file
            write(BASE, p, theirs)
            keys["generated_edited"].append(p)
            continue
        if local == base:                                    # only Overleaf changed
            write(PAPER, p, theirs)
            write(BASE, p, theirs)
            keys["taken"].append(p)
            continue
        base = base or b""                                   # changed on both sides (or added on both)
        if not (is_text(p) and is_utf8(local, base, theirs)):
            write(CONFLICT_DIR, p, theirs)
            keys["binary_conflict"].append(f"{p}  -> Overleaf's version: {(CONFLICT_DIR / p).relative_to(ROOT)}")
            continue
        merged, clean = merge3(local, base, theirs)
        write(PAPER, p, merged)                              # as git does: conflicts marked inside the file
        write(BASE, p, theirs)
        keys["merged" if clean else "conflict"].append(p)

    STATE.write_text(json.dumps({**state, "zip_name": zpath.name, "zip_sha256": zip_sha,
                                 "zip_mtime": mtime.isoformat(timespec="seconds"),
                                 "zip_newest_entry": newest.isoformat() if newest else None}, indent=1) + "\n")
    print_report(keys)
    if keys["conflict"]:
        print("\nIn each CONFLICT file, the lines both sides changed are marked <<<<<<< here (repo) / ======= / "
              ">>>>>>> Overleaf.\nKeep the right text, delete the markers, commit, then upload the file to Overleaf.")
    print("\nReview:  git diff --stat -- paper   |   accept: commit paper/ (with .overleaf-base and "
          ".overleaf-sync.json)   |   reject: git checkout -- paper && git clean -fd -- paper")


def print_report(r):
    labels = [
        ("taken", "Edited in Overleaf, copied here"),
        ("merged", "Edited on both sides, merged cleanly (upload the merged file to Overleaf)"),
        ("new_in", "New in Overleaf, copied here"),
        ("new_generated", "New in Overleaf in a generated folder, copied here (scripts may overwrite it)"),
        ("conflict", "CONFLICT: same lines edited on both sides, marked in the file (resolve, then upload)"),
        ("restored", "Deleted here but edited in Overleaf since: Overleaf version restored (delete again on both "
                     "sides if intended)"),
        ("binary_conflict", "CONFLICT (binary, changed on both sides): kept here; compare with Overleaf's copy, "
                            "then upload the one to keep"),
        ("case_synced", "Renamed here by letter case as in Overleaf: sync record follows"),
        ("case_folder", "New in Overleaf but its folder or name differs here only in letter case: NOT copied "
                        "(rename the folder in Overleaf to match)"),
        ("generated_edited", "Generated file edited in Overleaf, NOT copied (move the edit into its script)"),
        ("kept", "Changed here only: upload these to Overleaf"),
        ("renamed_case", "Renamed in Overleaf by letter case only, nothing done (rename here with git mv)"),
        ("ignored", "In Overleaf but ignored by git here, not copied"),
        ("deleted_ol_clean", "Deleted in Overleaf, unchanged here: delete here too if intended (git rm)"),
        ("deleted_ol_edited", "Deleted in Overleaf but EDITED here since: kept; upload again if it should stay"),
        ("deleted_here", "Deleted here, unchanged in Overleaf: delete it there too"),
        ("deleted_both", "Deleted on both sides: dropped from the sync record"),
    ]
    shown = False
    for key, label in labels:
        if r[key]:
            shown = True
            print(f"{label}:")
            for p in r[key]:
                print(f"  {p}")
    if not shown:
        print("Overleaf and paper/ are identical.")


# ---------------------------------------------------------------------------------------------------------- status
def cmd_status(args):
    base_list = base_files()
    if not base_list:
        sys.exit("no paper/.overleaf-base/: run `pack` first.")
    refuse_markers()
    base, local = set(base_list), set(local_files())
    changed = sorted(p for p in local & base if (PAPER / p).read_bytes() != (BASE / p).read_bytes())
    new, gone = sorted(local - base), sorted(base - local)
    untracked = git_paths("ls-files", "--others", "--exclude-standard")
    if not (changed or new or gone):
        print("Nothing to upload: Overleaf has every file as it is here (as of the last pack or pull).")
        return
    for title, items in (("Changed here since Overleaf last had them (upload, replacing the file in the same folder)",
                          changed), ("New here (upload into the same folder in Overleaf)", new),
                         ("Deleted here (delete in Overleaf)", gone)):
        if items:
            print(f"{title}:")
            for p in items:
                print(f"  {p}" + ("   [not committed yet]" if p in untracked else ""))
    print("\nAfter uploading, the next `pull` sees they match and records them as synced.")


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    p = sub.add_parser("pack", help="zip paper/ for a new Overleaf project and record the base")
    p.add_argument("--reset", action="store_true", help="overwrite an existing base (new Overleaf project)")
    p.add_argument("--allow-dirty", action="store_true", help="pack even with uncommitted changes in paper/")
    p = sub.add_parser("pull", help="bring Overleaf edits back from a downloaded zip")
    p.add_argument("zip", nargs="?", help="path to the Overleaf zip (default: newest matching zip in ~/Downloads)")
    p.add_argument("--force", action="store_true", help="pull a zip although few synced files are in it")
    p.add_argument("--allow-older", action="store_true", help="pull a zip downloaded before the last pull or pack")
    sub.add_parser("status", help="files changed here that Overleaf does not have yet")
    args = ap.parse_args()
    {"pack": cmd_pack, "pull": cmd_pull, "status": cmd_status}[args.cmd](args)


if __name__ == "__main__":
    main()
