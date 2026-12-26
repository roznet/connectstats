#!/usr/bin/env python3
"""ConnectStats/exercise_muscles.json: which muscles each strength exercise works.

    python3 scripts/exercise_muscles.py            what the build phase "Exercise muscles" runs
    python3 scripts/exercise_muscles.py --check    release pre-flight: is it the real table, and up to date?

The table is kept elsewhere and changes over time, so the file is gitignored and written by every
build. Where from: `EXERCISE_MUSCLES_EXPORT` in the environment or in <repo root>/.env, the path of a
script that writes the file when run as `python3 <script> <file>`.

Without that setting the build uses exercise_muscles.sample.json, a short table of our own: enough to
build and to run the tests (CI does), not to ship. With it, any problem fails the build: an old table
must not pass for the new one.

The schema (version 1) is in designs/ui-modern-foundation.md, "Muscles worked". Standard library only,
Python 3.9: Xcode's build phases find the system's.
"""
import json
import os
import subprocess
import sys
import tempfile
from pathlib import Path

VERSION = 1
SETTING = "EXERCISE_MUSCLES_EXPORT"
ROOT = Path(__file__).resolve().parent.parent
FILE = ROOT / "ConnectStats" / "exercise_muscles.json"
SAMPLE = ROOT / "ConnectStats" / "exercise_muscles.sample.json"
NAMES = ROOT / "ConnectStats" / "exercise_names.json"


class Problem(Exception):
    pass


def export_script():
    """The path set in the environment or in .env, None when there is none. Reads that one line of .env."""
    value = os.environ.get(SETTING, "")
    env = ROOT / ".env"
    if not value and env.exists():
        for line in env.read_text(encoding="utf-8").splitlines():
            key, _, text = line.partition("=")
            if key.strip().split(" ")[-1] == SETTING:  # also "export KEY=value"
                value = text.strip().strip("'\"")
    return Path(value).expanduser() if value else None


def problems(data) -> list:
    """What the app couldn't read, or would leave out without a word."""
    if not isinstance(data, dict) or data.get("version") != VERSION:
        found = data.get("version") if isinstance(data, dict) else None
        return [f"schema version {found}, this app reads {VERSION}: update the export script's checkout"]
    rv = []
    muscles, names = data["muscles"], json.loads(NAMES.read_text(encoding="utf-8"))
    # The sample lists every muscle the app knows (a test compares it with `Muscle`)
    unknown = sorted(set(muscles) - set(json.loads(SAMPLE.read_text(encoding="utf-8"))["muscles"]))
    if unknown:
        rv.append(f"muscles the app doesn't know: {', '.join(unknown)}")
    entries = [(f"{c}/{n}", e) for c, t in data["exercises"].items() for n, e in t.items()]
    rv += [f"{key}: not in exercise_names.json" for key, _ in entries
           if key.split("/")[1] not in names.get(key.split("/")[0], {})]
    rv += [f"{c}: no such category" for c in data["fallbacks"] if c not in names]
    for key, (main, helping) in entries + list(data["fallbacks"].items()):
        both = main + helping
        if not main or len(set(both)) < len(both) or not all(0 <= i < len(muscles) for i in both):
            rv.append(f"{key}: no main muscle, one that is there twice, or a wrong position")
    return rv


def exported(script: Path) -> str:
    if not script.exists():
        raise Problem(f"{SETTING} points to a file that isn't there")
    with tempfile.TemporaryDirectory() as folder:
        target = Path(folder) / "exercise_muscles.json"
        run = subprocess.run([sys.executable, str(script), str(target)], capture_output=True, text=True)
        if run.returncode or not target.exists():
            raise Problem(f"the export script failed: {(run.stderr or run.stdout).strip()[-500:]}")
        return target.read_text(encoding="utf-8")


def validated(text: str) -> dict:
    data = json.loads(text)
    found = problems(data)
    if found:
        raise Problem("; ".join(found[:5]) + (f"; and {len(found) - 5} more" if len(found) > 5 else ""))
    return data


def is_sample(path: Path) -> bool:
    return json.loads(path.read_text(encoding="utf-8")).get("revision") == "sample"


def main() -> int:
    check = "--check" in sys.argv[1:]
    script = export_script()
    if script is None:
        if check:
            raise Problem(f"{SETTING} isn't set: a build would ship the sample table")
        if not FILE.exists() or is_sample(FILE):
            text = SAMPLE.read_text(encoding="utf-8")
            validated(text)
            if not FILE.exists() or FILE.read_text(encoding="utf-8") != text:
                FILE.write_text(text, encoding="utf-8")
            print(f"warning: {SETTING} isn't set, the app gets the sample table of exercise muscles")
        else:
            print(f"warning: {SETTING} isn't set, exercise_muscles.json is left as it was")
        return 0
    text = exported(script)
    data = validated(text)
    current = FILE.read_text(encoding="utf-8") if FILE.exists() else None
    if check and current != text:
        raise Problem("exercise_muscles.json is missing or out of date: build, or run this without --check")
    if current != text:
        FILE.write_text(text, encoding="utf-8")
    print(f"exercise_muscles.json: revision {data['revision']}, {sum(map(len, data['exercises'].values()))} exercises")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (Problem, ValueError, KeyError, TypeError) as problem:
        # Xcode shows a line that starts with "error:" as a build error
        print(f"error: exercise muscles: {type(problem).__name__ + ': ' if not isinstance(problem, Problem) else ''}{problem}")
        sys.exit(1)
