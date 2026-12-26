"""CI only: talks to the bundled browser helper the way Chrome does, with the real Savelark behind it."""
import json, os, re, struct, subprocess, sys, time
app = sys.argv[1]
helper = app + "/Contents/Helpers/DogearBridge"
src = open(os.path.join(os.path.dirname(__file__), "../Sources/Dogear/Logic/BridgeMailbox.swift")).read()
ext = re.search(r'extensionIDs = \["([a-p]{32})"', src).group(1)
library = os.path.expanduser("~/Library/Application Support/com.inertiaprojects.dogear/library.json")

def call(message, origin=f"chrome-extension://{ext}/"):
    b = json.dumps(message).encode()
    t = time.time()
    out = subprocess.run([helper, origin], input=struct.pack("=I", len(b)) + b, capture_output=True, timeout=60).stdout
    assert struct.unpack("=I", out[:4])[0] == len(out) - 4, out[:80]
    return json.loads(out[4:]), time.time() - t

def running(): return subprocess.run(["pgrep", "-x", "Savelark"], capture_output=True).returncode == 0

r, _ = call({"v": 1, "action": "status"}, origin="chrome-extension://" + "a" * 32 + "/")
assert r["error"] == "forbidden", r
one = {"v": 1, "action": "save", "url": "https://helper.example/one", "title": "One", "tags": ["ci"], "note": "n"}
r, took = call(one)
assert r["ok"] and r["isNew"] and r["bookmark"]["tags"] == ["ci"], r
print(f"helper: saved through the running app in {took * 1000:.0f} ms")
times = [call({"v": 1, "action": "status"})[1] for _ in range(5)]
print("helper: later answers in ms:", [round(t * 1000) for t in times])
assert max(times) < 0.55, "Savelark doesn't notice messages by itself"
r, _ = call({"v": 1, "action": "status", "url": "http://www.helper.example/one/?utm_source=x"})
assert r["bookmark"]["title"] == "One", r
r, _ = call({"v": 1, "action": "highlight", "url": one["url"], "text": "some words", "prefix": "a ", "suffix": " b"})
assert r["ok"] and r["isNew"], r

subprocess.run(["pkill", "-x", "Savelark"])
for _ in range(50):
    if not running(): break
    time.sleep(0.2)
assert not running()
r, took = call({"v": 1, "action": "save", "url": "https://helper.example/two"})
assert r["ok"], r
print(f"helper: Savelark was closed; answer after {took:.1f} s: {'started it and saved' if 'bookmark' in r else 'waiting in the mailbox'}")
for _ in range(60):
    if os.path.exists(library) and "helper.example\\/two" in open(library).read(): break
    time.sleep(0.5)
lib = json.load(open(library))
urls = [b["url"] for b in lib["bookmarks"]]
assert urls.count("https://helper.example/one") == 1 and "https://helper.example/two" in urls, urls
assert [h["text"] for h in lib["highlights"]] == ["some words"]
assert running(), "the helper didn't start Savelark"
print("helper check ok")
