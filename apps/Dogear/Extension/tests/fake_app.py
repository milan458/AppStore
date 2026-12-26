"""Stands in for the Mac app: answers the mailbox (see BridgeMailbox.swift) from a list in memory. For run.cjs only."""
import json, os, sys, time, uuid
root = sys.argv[1]
req, rep = os.path.join(root, "requests"), os.path.join(root, "replies")
os.makedirs(req, exist_ok=True); os.makedirs(rep, exist_ok=True)
state = {"bookmarks": {}, "highlights": [], "log": []}
CODE = {"id": "6F9619FF-8B86-D011-B42D-00C04FC964FF", "name": "Code", "depth": 0}
def handle(m):
    state["log"].append(m)
    b = state["bookmarks"].get(m.get("url"))
    locked = os.path.exists(os.path.join(root, "locked"))
    if locked and m["action"] in ("save", "highlight"): return {"ok": False, "error": "locked", "message": "Savelark needs a licence to save new links."}
    if m["action"] == "status":
        r = {"ok": True, "collections": [CODE], "tags": ["swift", "design"], "readLater": False, **({"locked": "Savelark needs a licence to save new links."} if locked else {})}
        return {**r, "bookmark": b} if b else r
    if m["action"] == "save":
        new = b is None
        if new or m.get("update"):
            b = {"id": b["id"] if b else str(uuid.uuid4()), "title": m.get("title", ""), "note": m.get("note", ""), "tags": m.get("tags", []), "readLater": m.get("readLater", False)}
            if m.get("collectionID"): b.update(collectionID=m["collectionID"], collection="Code")
            state["bookmarks"][m["url"]] = b
        return {"ok": True, "isNew": new, "bookmark": b}
    if m["action"] == "highlight":
        state["highlights"].append(m)
        return {"ok": True, "isNew": True, "bookmark": {"id": str(uuid.uuid4()), "title": "", "note": "", "tags": [], "readLater": False}}
    return {"ok": True}
while True:
    for n in sorted(os.listdir(req)):
        if n.startswith("."): continue
        r = handle(json.load(open(os.path.join(req, n))))
        t = os.path.join(rep, "." + n); json.dump(r, open(t, "w")); os.rename(t, os.path.join(rep, n)); os.remove(os.path.join(req, n))
        json.dump(state, open(os.path.join(root, "state.json.t"), "w")); os.rename(os.path.join(root, "state.json.t"), os.path.join(root, "state.json"))
    time.sleep(0.02)
