"""Check a brief JSON file has the shape build.py expects. Exit 1 with a reason if not."""
import json
import sys
from urllib.parse import urlsplit

STORY_KEYS = {"title", "region", "priority", "confidence", "what_happened", "why_australia",
              "lens_actor", "state_media_framing", "angle", "sources"}


def fail(msg):
    sys.exit(f"invalid brief: {msg}")


path, date = sys.argv[1], sys.argv[2]
try:
    b = json.load(open(path, encoding="utf-8"))
except Exception as e:
    fail(f"not JSON ({e})")
if b.get("date") != date:
    fail(f"date is {b.get('date')!r}, expected {date}")
if not isinstance(b.get("bluf"), list) or not b["bluf"]:
    fail("bluf missing")
if not isinstance(b.get("stories"), list) or not 3 <= len(b["stories"]) <= 8:
    fail("stories missing or wrong count")
for i, s in enumerate(b["stories"]):
    missing = STORY_KEYS - set(s)
    if missing:
        fail(f"story {i} missing {sorted(missing)}")
    for field in STORY_KEYS - {"priority", "sources"}:
        if not isinstance(s[field], str) or not s[field].strip():
            fail(f"story {i} needs {field}")
    if not isinstance(s["sources"], list) or not s["sources"]:
        fail(f"story {i} needs a source")
    hosts = set()
    for source in s["sources"]:
        url = source.get("url") if isinstance(source, dict) else None
        if not isinstance(url, str) or any(c.isspace() for c in url):
            fail(f"story {i} has a bad source URL")
        try:
            parsed = urlsplit(url)
            host = parsed.hostname
            port = parsed.port
        except ValueError:
            fail(f"story {i} has a malformed source")
        if (parsed.scheme not in ("http", "https") or not host or "." not in host
                or parsed.username is not None or "\\" in url):
            fail(f"story {i} needs a web source")
        if not isinstance(source.get("label"), str) or not source["label"].strip():
            fail(f"story {i} needs a source label")
        hosts.add(host.removeprefix("www."))
    if len(hosts) < 2:
        print(f"Review story {i}: only one source host", file=sys.stderr)
if not isinstance(b.get("watch_list"), list):
    fail("watch_list missing")
print(f"ok: {len(b['stories'])} stories")
