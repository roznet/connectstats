#!/usr/bin/env python3
"""Fetch the reviewed text of a bug report, for the /bugreport skill.

    bugreport_fetch.py ID CODE                 the text the admin read on the report's page, as report.txt
    bugreport_fetch.py ID CODE --databases     also its .db files, whose content nobody has reviewed

CODE is on the report's page (bugreport/list?id=ID): the first 16 hex digits of the SHA-256 of the text shown there. The server sends the
text only while it is still that one, so what is analysed is what was read. Reports are sent by anyone.

Needs CS_PASSWORD in the environment (CS_USER, default brice). Prints the folder with the files.
"""
from __future__ import annotations

import argparse
import base64
import hashlib
import io
import os
import re
import sys
import tempfile
import urllib.error
import urllib.request
import zipfile
from pathlib import Path

BASE = os.environ.get("CS_BUGREPORT_URL", "https://connectstats.app/prod/bugreport")
MAX_DATABASE = 512 * 1024 * 1024
# What a hidden character would be: the server writes them all as [U+200B], so there must be none
UNEXPECTED = re.compile(r"[\x00-\x08\x0b-\x1f\x7f-\xa0\u00ad\u061c\u200b-\u200f\u2028-\u202f\u2060-\u206f\ufe00-\ufe0f\ufeff\U000e0000-\U000e0fff]")


class Refused(Exception):
    pass


class NoRedirect(urllib.request.HTTPRedirectHandler):
    """A redirect would get the password too: answer it like any other error."""

    def redirect_request(self, *args, **kwargs):
        return None


def get(query: str) -> bytes:
    if not re.match(r"https://|http://(127\.0\.0\.1|localhost)[:/]", BASE):
        raise Refused("CS_BUGREPORT_URL must be https")
    password = os.environ.get("CS_PASSWORD")
    if not password:
        raise Refused("CS_PASSWORD is not set")
    login = base64.b64encode(f"{os.environ.get('CS_USER', 'brice')}:{password}".encode()).decode()
    try:
        with urllib.request.build_opener(NoRedirect).open(urllib.request.Request(f"{BASE}/export?{query}", headers={"Authorization": f"Basic {login}"}), timeout=120) as r:
            return r.read()
    except urllib.error.HTTPError as e:
        why = {401: "wrong user or password", 404: "no such report or file",
               409: "the code is not the one of this report: it changed since it was read, or was mistyped. Read its page again"}
        raise Refused(why.get(e.code, f"HTTP {e.code}")) from None
    except urllib.error.URLError as e:
        raise Refused(f"can't reach the server: {e.reason}") from None


def check_text(body: bytes, code: str) -> str:
    """The text, if it is the one the code stands for and has nothing hidden in it."""
    if hashlib.sha256(body).hexdigest()[:16] != code:
        raise Refused("the text doesn't match the code")
    try:
        text = body.decode("utf-8")
    except UnicodeDecodeError:
        raise Refused("the text is not valid UTF-8: the server should have made that visible") from None
    if UNEXPECTED.search(text):
        raise Refused("the text has hidden characters: the server should have made them visible")
    return text


def databases(body: bytes, text: str, folder: Path) -> list[str]:
    """Extract the .db files of the zip the text was made from, under plain names only."""
    want = re.search(r"^zip sha256: ([0-9a-f]{64})$", text, re.M)
    if not want or hashlib.sha256(body).hexdigest() != want[1]:
        raise Refused("the zip is not the one of the reviewed text")
    done: list[str] = []
    with zipfile.ZipFile(io.BytesIO(body)) as z:
        for info in z.infolist():
            if not info.filename.lower().endswith(".db"):
                continue
            if not re.fullmatch(r"[A-Za-z0-9_][A-Za-z0-9_.-]*", info.filename):
                raise Refused("a database has an unusual name")
            if f"\n| {info.filename} (database, " not in text:
                raise Refused("a database is not named in the reviewed text")
            if info.filename.lower() in (n.lower() for n in done):
                raise Refused(f"two databases are called {info.filename}")
            if info.file_size > MAX_DATABASE:
                raise Refused(f"{info.filename} is too large")
            (folder / info.filename).write_bytes(z.read(info))  # a plain file, also if the zip says it's a link
            done.append(info.filename)
    return done


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("id", type=int)
    ap.add_argument("code")
    ap.add_argument("--databases", action="store_true")
    a = ap.parse_args()
    try:
        if a.id <= 0 or not re.fullmatch(r"[0-9a-f]{16}", a.code):
            raise Refused("needs the report's number and the 16 character code from its page")
        text = check_text(get(f"id={a.id}&review={a.code}"), a.code)
        folder = Path(tempfile.mkdtemp(prefix=f"bugreport_{a.id}_"))
        (folder / "report.txt").write_text(text, encoding="utf-8")
        print(folder)
        print("report.txt: the reviewed text")
        if a.databases:
            for name in databases(get(f"id={a.id}&zip"), text, folder):
                print(f"{name}: NOT reviewed")
    except zipfile.BadZipFile as e:
        print(f"refused: the zip is damaged: {e}", file=sys.stderr)
        return 1
    except Refused as e:
        print(f"refused: {e}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
