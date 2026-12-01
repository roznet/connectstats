#!/usr/bin/env python3
"""Sanity-check a hand-edited project.pbxproj without Xcode.

Cloud agents have no Xcode, so a broken project file only shows up at the
first build on the Mac (or in CI). This parses the old-style plist and checks
what hand edits usually get wrong:

  - the file parses (balanced braces, quoting, `;` and `,` in place)
  - no object id is defined twice
  - every 24-hex id referenced somewhere is defined in `objects`
  - every PBXBuildFile points at an existing file reference
  - each file reference is in a group's children
  - with --expect FILE (repeatable, or the default: source files added
    since origin/master), the file has a PBXFileReference and is compiled
    by at least one target; the targets are printed so you can check them

    python3 scripts/check_pbxproj.py [--project PATH] [--base REF] [--expect FILE ...]

Exit 0 = OK, 1 = problem found. Standard library only. It does not replace
`plutil -lint` and a build on the Mac; it catches the obvious breakage early.
Not covered: headers, xibs, storyboards, asset catalogs and .strings (only
source files are expected by default), renamed files, and files that share
a basename with another file in the project (matched by basename; a warning
is printed).
"""
from __future__ import annotations

import argparse
import re
import subprocess
import sys
from pathlib import Path

DEFAULT_PROJECT = "ConnectStats.xcodeproj/project.pbxproj"
SOURCE_EXT = (".swift", ".m", ".mm", ".c", ".cpp")
ID_RE = re.compile(r"^[0-9A-F]{24}$")


class ParseError(Exception):
    pass


def tokenize(text: str):
    i, n = 0, len(text)
    while i < n:
        c = text[i]
        if c.isspace():
            i += 1
        elif text.startswith("//", i):
            j = text.find("\n", i)
            i = n if j < 0 else j + 1
        elif text.startswith("/*", i):
            j = text.find("*/", i + 2)
            if j < 0:
                raise ParseError(f"unterminated comment at offset {i}")
            i = j + 2
        elif c in "{}()=;,":
            yield c, i
            i += 1
        elif c == '"':
            j, buf = i + 1, []
            while j < n and text[j] != '"':
                if text[j] == "\\" and j + 1 < n:
                    buf.append(text[j : j + 2])
                    j += 2
                else:
                    buf.append(text[j])
                    j += 1
            if j >= n:
                raise ParseError(f"unterminated string at offset {i}")
            yield ("str", "".join(buf)), i
            i = j + 1
        else:
            j = i
            while (j < n and not text[j].isspace() and text[j] not in '{}()=;,"'
                   and not text.startswith("/*", j) and not text.startswith("//", j)):
                j += 1
            if j == i:
                raise ParseError(f"unexpected character {c!r} at offset {i}")
            yield ("str", text[i:j]), i
            i = j


def parse(text: str):
    # The "// !$*UTF8*$!" header is a // comment, so the tokenizer skips it
    # and offsets stay those of the original file.
    toks = list(tokenize(text))
    pos = 0

    def where(p):
        off = toks[p][1] if p < len(toks) else len(text)
        return f"line {text.count(chr(10), 0, off) + 1}"

    def expect(sym):
        nonlocal pos
        if pos >= len(toks) or toks[pos][0] != sym:
            got = toks[pos][0] if pos < len(toks) else "end of file"
            raise ParseError(f"expected {sym!r}, got {got!r} at {where(pos)}")
        pos += 1

    def value():
        nonlocal pos
        if pos >= len(toks):
            raise ParseError("unexpected end of file")
        t = toks[pos][0]
        if t == "{":
            pos += 1
            d = {}
            while pos < len(toks) and toks[pos][0] != "}":
                k = toks[pos][0]
                if not isinstance(k, tuple):
                    raise ParseError(f"expected a key, got {k!r} at {where(pos)}")
                pos += 1
                expect("=")
                v = value()
                expect(";")
                if k[1] in d:
                    raise ParseError(f"duplicate key {k[1]} at {where(pos)}")
                d[k[1]] = v
            expect("}")
            return d
        if t == "(":
            pos += 1
            arr = []
            while pos < len(toks) and toks[pos][0] != ")":
                arr.append(value())
                if pos < len(toks) and toks[pos][0] == ",":
                    pos += 1
                elif pos < len(toks) and toks[pos][0] != ")":
                    raise ParseError(f"expected ',' or ')' at {where(pos)}")
            expect(")")
            return arr
        if isinstance(t, tuple):
            pos += 1
            return t[1]
        raise ParseError(f"unexpected {t!r} at {where(pos)}")

    root = value()
    if pos != len(toks):
        raise ParseError(f"trailing content at {where(pos)}")
    return root


def walk_ids(v, out: set[str]):
    if isinstance(v, dict):
        for k, x in v.items():
            if ID_RE.match(k):
                out.add(k)
            walk_ids(x, out)
    elif isinstance(v, list):
        for x in v:
            walk_ids(x, out)
    elif isinstance(v, str) and ID_RE.match(v):
        out.add(v)


def added_sources(base: str) -> list[str] | None:
    try:
        out = subprocess.run(
            ["git", "diff", "--name-only", "--diff-filter=A", f"{base}...HEAD"],
            capture_output=True, text=True, check=True,
        ).stdout
    except (subprocess.CalledProcessError, FileNotFoundError) as e:
        print(f"FAIL could not diff against {base} ({e.__class__.__name__}): "
              "fetch it, or pass --base / --expect explicitly")
        return None
    return [p for p in out.split() if p.endswith(SOURCE_EXT) and not p.startswith("HealthStats/")]


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--project", default=DEFAULT_PROJECT)
    ap.add_argument("--base", default="origin/master")
    ap.add_argument("--expect", action="append", default=None)
    args = ap.parse_args()

    path = Path(args.project)
    raw = path.read_text(encoding="utf-8")
    try:
        root = parse(raw)
    except ParseError as e:
        print(f"FAIL parse: {e}")
        return 1

    objects = root.get("objects", {})
    problems: list[str] = []

    # Duplicate ids: the dict parser rejects duplicate keys inside one dict,
    # which covers `objects`. Referenced-but-undefined ids:
    referenced: set[str] = set()
    for oid, obj in objects.items():
        walk_ids(obj, referenced)
    walk_ids({k: v for k, v in root.items() if k != "objects"}, referenced)
    for oid in sorted(referenced - set(objects)):
        problems.append(f"id {oid} is referenced but not defined")

    in_group: set[str] = set()
    for obj in objects.values():
        if obj.get("isa") in ("PBXGroup", "PBXVariantGroup", "XCVersionGroup"):
            in_group.update(obj.get("children", []))

    for oid, obj in objects.items():
        isa = obj.get("isa")
        if isa == "PBXBuildFile":
            ref = obj.get("fileRef") or obj.get("productRef")
            if ref is None or ref not in objects:
                problems.append(f"PBXBuildFile {oid} points at missing ref {ref}")
        elif isa == "PBXFileReference" and oid not in in_group:
            name = obj.get("path") or obj.get("name")
            if obj.get("sourceTree") != "BUILT_PRODUCTS_DIR":
                problems.append(f"file reference {oid} ({name}) is in no group")

    # Which targets compile which file reference.
    compiled_by: dict[str, list[str]] = {}
    for obj in objects.values():
        if obj.get("isa") != "PBXNativeTarget":
            continue
        for phase_id in obj.get("buildPhases", []):
            phase = objects.get(phase_id, {})
            if phase.get("isa") != "PBXSourcesBuildPhase":
                continue
            for bf in phase.get("files", []):
                ref = objects.get(bf, {}).get("fileRef")
                if ref:
                    compiled_by.setdefault(ref, []).append(obj.get("name", "?"))

    expected = args.expect if args.expect is not None else added_sources(args.base)
    if expected is None:
        return 1
    for f in expected:
        base = Path(f).name
        refs = [oid for oid, o in objects.items() if o.get("isa") == "PBXFileReference"
                and Path(o.get("path", "")).name == base]
        if not refs:
            problems.append(f"{f}: no PBXFileReference (Xcode won't see it)")
            continue
        if len(refs) > 1:
            print(f"warn {f}: {len(refs)} file references named {base}; targets below are for all of them")
        targets = sorted({t for r in refs for t in compiled_by.get(r, [])})
        if f.endswith(SOURCE_EXT) and not targets:
            problems.append(f"{f}: has a file reference but no target compiles it")
        else:
            print(f"ok  {f}: {', '.join(targets) or 'not compiled (resource?)'}")

    for p in problems:
        print(f"FAIL {p}")
    if not problems:
        print(f"OK {path}: {len(objects)} objects, {len(expected)} expected files checked")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
