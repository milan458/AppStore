"""Starts the bundled app with a v1.1 configuration and checks it from outside. CI only."""
import json, os, pathlib, subprocess, sys, time, urllib.error, urllib.request, uuid

if os.environ.get("CI") != "true":
    sys.exit("smoke.py replaces LagoonBar's configuration and only runs on CI")

root = pathlib.Path(__file__).resolve().parents[3]
app = root / "dist/LagoonBar.app"
binary = app / "Contents/MacOS/LagoonBar"
support = pathlib.Path.home() / "Library/Application Support/com.inertiaprojects.lagoonbar"
former = support.with_name("com.inertiaprojects.switchboard")   # the app's name up to 1.2
work = pathlib.Path(os.environ.get("RUNNER_TEMP", "/tmp")) / "lagoonbar-smoke"
watched, shared, marks = work / "watched", work / "shared", work / "marks"
if support.exists():   # left by the unit tests
    support.rename(support.with_name(f"lagoonbar-before-smoke-{int(time.time())}"))
if former.exists():
    former.rename(former.with_name(f"switchboard-before-smoke-{int(time.time())}"))
for d in (former, watched, shared, marks):
    d.mkdir(parents=True, exist_ok=True)

failures = 0
def check(name, ok, detail=""):
    global failures
    failures += not ok
    print(f"{'ok  ' if ok else 'FAIL'}: {name}" + (f"  {detail}" if detail and not ok else ""), flush=True)
    return ok

def wait(test, seconds=15):
    end = time.time() + seconds
    while time.time() < end:
        try:
            if v := test():
                return v
        except Exception:
            pass
        time.sleep(0.3)
    return None

def ident(): return str(uuid.uuid4()).upper()
def shell(text, **k): return {"id": ident(), "type": "shellScript", "text": text, "output": "none", "shellEnvironment": "minimal", **k}
def node(title, steps, **k): return {"id": ident(), "kind": "action", "title": title, "steps": steps, "children": [], **k}

hello, onfile = ident(), ident()
live = lambda mark: {"enabled": True, "script": f'touch "{marks}/{mark}"; echo hi', "interpreter": "zsh", "shellEnvironment": "minimal", "intervalSeconds": 1}
own = {"id": ident(), "name": "Mine", "symbol": "bolt", "live": live("local-ran"), "nodes": [
    {**node("Hello", [shell("echo from-the-app")]), "id": hello},
    {**node("On file", [shell(f'echo "$SB_TRIGGER_VALUE" > "{marks}/file"')], triggers=[{"id": ident(), "kind": "fileChanged", "enabled": True, "value": str(watched)}]), "id": onfile},
]}
(former / "config.json").write_text(json.dumps({
    "format": "switchboard", "version": 2, "bars": [own], "profiles": [],
    "settings": {"onboardingDone": True, "assistant": {"enabled": True, "port": 8399}, "clipboard": {"enabled": True},
                 "meetings": {"enabled": True}, "sync": {"enabled": True, "folder": str(shared)}}}))

# Another Mac's file: one harmless menu and one live script that must not start by itself.
apple = time.time() - 978307200
def record(payload, **k): return {"payload": json.dumps(payload), "deleted": False, "modified": apple, "moved": apple, **k}
rbar = ident()
(shared / "lagoonbar-OTHER.json").write_text(json.dumps({
    "format": "lagoonbar-sync", "version": 1, "deviceID": "OTHER", "deviceName": "Other Mac", "writtenAt": apple,
    "records": {"order:bars": record([rbar]), f"bar:{rbar}": record({"id": rbar, "name": "Remote", "symbol": "star",
        "live": live("remote-ran")})}}))

log = open(work / "app.log", "w")
p = subprocess.Popen(["open", "-W", "--stdout", str(work / "out.log"), "--stderr", str(work / "err.log"), str(app)], stdout=log, stderr=log)
running = lambda: subprocess.run(["pgrep", "-x", "LagoonBar"], capture_output=True).returncode == 0

try:
    check("app starts", wait(running, 30))
    config = lambda: json.loads((support / "config.json").read_text())
    check("configuration upgraded", wait(lambda: config()["version"] == 3))
    check("v1.1 backup kept", json.loads((support / "config-v2-backup.json").read_text())["version"] == 2)
    check("Switchboard's own files stay", json.loads((former / "config.json").read_text())["version"] == 2)
    check("menus kept", wait(lambda: any(b["id"] == own["id"] and len(b["nodes"]) == 2 for b in config()["bars"])))

    # Assistant server
    key = wait(lambda: (support / "assistant-key").read_text(), 20) or ""
    check("access key is private", oct((support / "assistant-key").stat().st_mode & 0o777) == "0o600")
    def post(body, headers=None):
        r = urllib.request.Request("http://127.0.0.1:8399/mcp", json.dumps(body).encode(), {"Content-Type": "application/json", **(headers or {})})
        try:
            with urllib.request.urlopen(r, timeout=30) as f: return f.status, json.loads(f.read() or b"{}")
        except urllib.error.HTTPError as e: return e.code, {}
    auth = {"Authorization": f"Bearer {key}"}
    ping = {"jsonrpc": "2.0", "id": 1, "method": "ping"}
    check("server answers", wait(lambda: post(ping, auth)[0] == 200, 20))
    check("no key: refused", post(ping)[0] == 401)
    check("web page: refused", post(ping, {**auth, "Origin": "https://example.com"})[0] == 403)
    listen = subprocess.run(["lsof", "-nP", "-iTCP:8399", "-sTCP:LISTEN"], capture_output=True, text=True).stdout
    check("listens on this Mac only", "127.0.0.1:8399" in listen and "*:8399" not in listen, listen)

    venv = work / "venv"
    subprocess.run([sys.executable, "-m", "venv", venv], check=True)
    subprocess.run([venv / "bin/pip", "-q", "install", "mcp==2.4.1"], check=True)
    client = work / "client.py"
    client.write_text('''
import asyncio, sys
from mcp import Client, StdioServerParameters
from mcp.client.stdio import stdio_client
async def main():
    for mode in ("auto", "legacy"):
        async with Client(stdio_client(StdioServerParameters(command=sys.argv[1], args=["--mcp-stdio"])), mode=mode) as c:
            tools = [t.name for t in (await c.list_tools()).tools]
            r = await c.call_tool("run_action", {"id": sys.argv[2]})
            bad = await c.call_tool("get_action", {"id": "x"})
            print(mode, c.protocol_version, len(tools), r.content[0].text, bad.is_error, flush=True)
asyncio.run(main())
''')
    r = subprocess.run([venv / "bin/python", client, binary, hello], capture_output=True, text=True, timeout=90)
    check("official MCP client, current protocol", "auto 2026-07-28 6 from-the-app True" in r.stdout, r.stdout + r.stderr[-1500:])
    check("official MCP client, older protocol", "legacy 2025-11-25 6 from-the-app True" in r.stdout, r.stdout + r.stderr[-1500:])

    # File trigger
    (watched / "new.txt").write_text("x")
    check("file trigger runs with the path", wait(lambda: (marks / "file").read_text().strip().endswith("new.txt")))

    # Clipboard
    def copy(text, extra="", pause=0):
        s = f'use framework "AppKit"\nuse scripting additions\nset pb to current application\'s NSPasteboard\'s generalPasteboard()\npb\'s clearContents()\ndelay {pause}\npb\'s setString:"{text}" forType:"public.utf8-plain-text"\n{extra}'
        subprocess.run(["osascript", "-e", s], check=True, capture_output=True)
        time.sleep(1.5)
    history = support / "clipboard-history.json"
    copy("ordinary text")
    copy("slow text", pause=2)   # emptied first, filled two seconds later: the app looks at it in between
    copy("top secret", 'pb\'s setString:"" forType:"org.nspasteboard.ConcealedType"')
    copy("after")
    saved = wait(lambda: "after" in history.read_text() and history.read_text()) or ""
    check("clipboard history remembers text", "ordinary text" in saved, saved)
    check("a copy that is filled in late is not lost", "slow text" in saved, saved)
    check("concealed copies are skipped", saved != "" and "secret" not in saved)
    check("history file is private", history.exists() and oct(history.stat().st_mode & 0o777) == "0o600")

    # Sync
    check("menu from the other Mac arrives", wait(lambda: any(b["name"] == "Remote" for b in config()["bars"])))
    mine = [f for f in shared.glob("lagoonbar-*.json") if "OTHER" not in f.name]
    check("this Mac wrote its own file", len(mine) == 1)
    text = mine[0].read_text() if mine else ""
    check("synced file holds the menus, no clipboard and no key", hello in text and "ordinary text" not in text and (key not in text))
    time.sleep(4)
    check("this Mac's live script runs", (marks / "local-ran").exists())
    check("the other Mac's live script did not run by itself", not (marks / "remote-ran").exists())
    check("app still running", running())

    # The same app the way the signed build runs: hardened runtime plus entitlements.
    subprocess.run(["pkill", "-x", "LagoonBar"])
    wait(lambda: not running())
    ent = root / "apps/Switchboard/Support/Switchboard.entitlements"
    hard = work / "hardened/LagoonBar.app"
    subprocess.run(["ditto", app, hard], check=True)
    subprocess.run(["codesign", "--force", "--options", "runtime", "--sign", "-", "--entitlements", ent, hard], check=True, capture_output=True)
    signed = subprocess.run(["codesign", "-d", "--entitlements", "-", "-v", hard], capture_output=True, text=True)
    signed = signed.stdout + signed.stderr
    check("hardened runtime with entitlements", "runtime" in signed and all(k in signed for k in ("apple-events", "calendars", "location")), signed)
    subprocess.Popen(["open", str(hard)])
    check("hardened app starts and answers", wait(lambda: post(ping, auth)[0] == 200, 30))
    run = {"jsonrpc": "2.0", "id": 2, "method": "tools/call", "params": {"name": "run_action", "arguments": {"id": hello}}}
    check("hardened app runs scripts", "from-the-app" in json.dumps(post(run, auth)[1]))
    check("held script still held after a restart", not (marks / "remote-ran").exists())

    # Without a licence nothing runs, and the setup is untouched.
    subprocess.run(["pkill", "-x", "LagoonBar"])
    wait(lambda: not running())
    before = config()["bars"]
    (marks / "local-ran").unlink()
    subprocess.run(["defaults", "write", "com.inertiaprojects.lagoonbar", "testBuildNeedsLicence", "-bool", "true"], check=True)
    subprocess.Popen(["open", str(app)])
    check("starts without a licence", wait(running, 20))
    time.sleep(8)
    (watched / "locked.txt").write_text("x")
    time.sleep(4)
    def closed():
        try: post(ping, auth)
        except OSError: return True
        return False
    check("no licence: assistant server is off", closed())
    check("no licence: live scripts and triggers don't run", not (marks / "local-ran").exists() and not (marks / "file").read_text().strip().endswith("locked.txt"))
    check("no licence: menus are kept", config()["bars"] == before and running())
except Exception as e:
    check("smoke test completed", False, repr(e))
finally:
    subprocess.run(["pkill", "-x", "LagoonBar"])
    time.sleep(1)
    if failures:
        for f in ("out.log", "err.log"):
            if (work / f).exists(): print(f"--- {f}\n" + (work / f).read_text()[-3000:])
        for f in sorted((pathlib.Path.home() / "Library/Logs/DiagnosticReports").glob("LagoonBar*"))[-1:]:
            print(f.read_text()[:6000])
print(f"{failures} failed")
sys.exit(failures != 0)
