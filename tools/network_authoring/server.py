"""Local-only network authoring utility; no third-party packages."""
import hashlib
import json
import math
import os
from pathlib import Path
import re
import secrets
import tempfile
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import webbrowser

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
DATA = HERE / "network.json"
ART = ROOT / "the-bunker-game/assets/illustrations"
# Only the installed monochrome masks are served, never arbitrary repo files.
ICON_STEMS = ("meridian", "relay", "gateway", "weather", "observatory",
              "research", "logistics", "control", "military", "sat_modifier")
ICON_ROUTES = {
    f"/icons/{stem}{suffix}.svg": (ART / f"network_{stem}{suffix}.svg", "image/svg+xml")
    for stem in ICON_STEMS for suffix in ("", "_backing")
}
KINDS = {"MERIDIAN", "RLY", "GTE", "WX", "OBS", "RES", "LOG", "CTL", "MIL"}
ID = re.compile(r"[A-Z][A-Z0-9_-]{0,63}\Z")
MAX_BYTES = 2_000_000
TOKEN = secrets.token_urlsafe(24)

def validate(d):
    """Return errors and advisory warnings; never silently repair a draft."""
    errors, warnings = [], []
    def err(message):
        errors.append(message)
    def exact(obj, keys, label):
        if not isinstance(obj, dict) or set(obj) != set(keys.split()):
            err(label + ": incorrect fields")
            return False
        return True
    def number(v, lo, hi):
        return type(v) in (int, float) and lo <= v <= hi and math.isfinite(v)
    def identity(v):
        return isinstance(v, str) and ID.fullmatch(v) is not None
    def strings(obj, names, label):
        for key in names:
            if not isinstance(obj[key], str) or len(obj[key]) > (4000 if key == "notes" else 160):
                err(label + ": invalid " + key)
    if not exact(d, "schema_version coverage_width nodes edges posts", "Draft"):
        return errors, warnings
    if type(d["schema_version"]) is not int or d["schema_version"] != 2:
        err("Unsupported schema version: V09 requires draft version 2 (old draft needs explicit +480 X conversion)")
    if not number(d["coverage_width"], 1, 3840):
        err("Coverage width must be 1–3840")
    if any(not isinstance(d[k], list) for k in ("nodes", "edges", "posts")):
        return errors + ["Nodes, edges and posts must be arrays"], warnings
    if sum(len(d[k]) for k in ("nodes", "edges", "posts")) > 5000:
        return errors + ["Draft exceeds 5000 objects"], warnings
    nodes, ids = {}, set()
    for n in d["nodes"]:
        if not exact(n, "id kind name x y hf vhf sat_dishes forwarding initially_known online notes", "Installation"):
            continue
        i = n["id"]
        if not identity(i):
            err("Invalid installation ID")
            continue
        if i in ids:
            err("Duplicate ID: " + i)
        ids.add(i)
        nodes[i] = n
        strings(n, ("name", "notes"), i)
        if not isinstance(n["kind"], str) or n["kind"] not in KINDS:
            err(i + ": invalid category")
        if not number(n["x"], 0, 3840) or not number(n["y"], 0, 563):
            err(i + ": outside map")
        elif n["y"] < 127.5:
            warnings.append(i + ": above editor horizon; adjust Map Y in register")
        if any(type(n[k]) is not bool for k in ("hf", "vhf", "forwarding", "initially_known", "online")):
            err(i + ": invalid boolean")
        if type(n["sat_dishes"]) is not int or not 0 <= n["sat_dishes"] <= 16:
            err(i + ": invalid dish count")
        elif n["kind"] == "RLY" and n["sat_dishes"] != 0:
            err(i + ": RLY cannot have dishes")
        elif n["kind"] == "GTE" and n["sat_dishes"] == 0:
            err(i + ": GTE needs a dish")
        if n["kind"] in ("RLY", "GTE") and (n["forwarding"] is not True or not (n["hf"] or n["vhf"])):
            err(i + ": relay/gateway needs ground radio and forwarding")
        if n["kind"] == "MIL" and n["initially_known"] is not False:
            warnings.append(i + ": military installation is initially known")
        if (i == "MERIDIAN") != (n["kind"] == "MERIDIAN"):
            err(i + ": invalid Meridian identity")
    fixed = nodes.get("MERIDIAN")
    if not fixed or any(fixed[k] != v for k,v in {"x":1344,"y":318,"hf":True,"vhf":True,"sat_dishes":2,"forwarding":False,"initially_known":True,"online":True}.items()):
        err("Meridian location and installed capabilities are fixed")
    pairs, neighbours, adjacent = set(), [], set()
    for e in d["edges"]:
        if not exact(e, "id a b hf vhf notes", "Connection"):
            continue
        i, a, b = e["id"], e["a"], e["b"]
        if not identity(i) or i in ids:
            err("Invalid or duplicate connection ID")
            continue
        ids.add(i)
        strings(e, ("notes",), i)
        if not identity(a) or not identity(b) or a == b or a not in nodes or b not in nodes:
            err(i + ": invalid endpoints")
            continue
        pair = tuple(sorted((a,b)))
        if pair in pairs:
            err(i + ": duplicate endpoint pair")
        pairs.add(pair)
        adjacent.update(pair)
        if type(e["hf"]) is not bool or type(e["vhf"]) is not bool or not (e["hf"] or e["vhf"]):
            err(i + ": choose at least one valid band")
        for band in ("hf", "vhf"):
            if e[band] and not (nodes[a][band] and nodes[b][band]):
                err(i + ": incompatible " + band.upper() + " endpoints")
        if "MERIDIAN" in pair:
            neighbours.append((e["hf"],e["vhf"]))
    if sorted(neighbours, key=str) != sorted([(True,True),(True,False)], key=str):
        warnings.append("Meridian target: one dual-band and one HF-only direct neighbour")
    for p in d["posts"]:
        if not exact(p, "id parent name x y online notes", "Monitoring post"):
            continue
        i = p["id"]
        if not identity(i) or i in ids:
            err("Invalid or duplicate monitoring post ID")
            continue
        ids.add(i)
        strings(p, ("name", "notes"), i)
        if not identity(p["parent"]) or p["parent"] not in nodes or nodes[p["parent"]]["kind"] not in ("WX","OBS"):
            err(i + ": parent must be a WX or OBS centre")
        if not number(p["x"],0,3840) or not number(p["y"],0,563) or type(p["online"]) is not bool:
            err(i + ": invalid position or condition")
        elif p["y"] < 127.5:
            warnings.append(i + ": above editor horizon; adjust Map Y in register")
    for i,n in nodes.items():
        if i != "MERIDIAN" and i not in adjacent and n["sat_dishes"] == 0:
            warnings.append(i + ": no terrestrial connection or satellite dishes")
    return errors, warnings

def read_draft():
    raw = DATA.read_bytes()
    draft = json.loads(raw)
    errors, _ = validate(draft)
    if errors:
        raise ValueError("Invalid network draft: " + "; ".join(errors))
    return draft, hashlib.sha256(raw).hexdigest()

def write_draft(d, revision):
    _, current = read_draft()
    if revision != current:
        raise ValueError("File changed on disk; reload before saving")
    errors, warnings = validate(d)
    if errors:
        raise ValueError("\n".join(errors))
    raw = (json.dumps(d, indent=2, ensure_ascii=False, allow_nan=False) + "\n").encode("utf-8")
    fd, temp = tempfile.mkstemp(prefix=".network-", suffix=".tmp", dir=DATA.parent)
    try:
        with os.fdopen(fd, "wb") as stream:
            stream.write(raw)
            stream.flush()
            os.fsync(stream.fileno())
        os.replace(temp, DATA)
    finally:
        if os.path.exists(temp):
            os.unlink(temp)
    return hashlib.sha256(raw).hexdigest(), warnings

class Handler(BaseHTTPRequestHandler):
    def respond(self, status, content, mime):
        self.send_response(status)
        self.send_header("Content-Type", mime)
        self.send_header("Content-Length", str(len(content)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("Content-Security-Policy", "default-src 'self'; style-src 'self' 'unsafe-inline'; img-src 'self'; frame-ancestors 'none'; base-uri 'none'")
        self.end_headers()
        self.wfile.write(content)
    def json(self, status, obj):
        self.respond(status, json.dumps(obj).encode(), "application/json")
    def allowed(self):
        return self.headers.get("Host") == "127.0.0.1:" + str(self.server.server_port)
    def do_GET(self):
        if not self.allowed():
            return self.json(403, {"error":"Invalid host"})
        routes = {"/":(HERE/"editor.html","text/html; charset=utf-8"),"/editor.js":(HERE/"editor.js","text/javascript; charset=utf-8"),"/terrain.svg":(ART/"network_terrain.svg","image/svg+xml"),**ICON_ROUTES}
        try:
            if self.path == "/api/state":
                with self.server.draft_lock:
                    draft, rev = read_draft()
                return self.json(200, {"draft":draft,"revision":rev,"token":TOKEN})
            if self.path in routes:
                path, mime = routes[self.path]
                return self.respond(200,path.read_bytes(),mime)
            return self.json(404,{"error":"Not found"})
        except (OSError,ValueError) as exc:
            return self.json(500,{"error":str(exc)})
    def do_POST(self):
        if not self.allowed() or self.headers.get("X-Editor-Token") != TOKEN or self.headers.get("Origin") != "http://127.0.0.1:"+str(self.server.server_port):
            return self.json(403,{"error":"Unauthorized local request"})
        if self.path not in ("/api/save","/api/validate"):
            return self.json(404,{"error":"Not found"})
        try:
            length = int(self.headers.get("Content-Length","0"))
            if not 0 < length <= MAX_BYTES:
                raise ValueError("Invalid request size")
            body = json.loads(self.rfile.read(length))
            if not isinstance(body,dict) or "draft" not in body:
                raise ValueError("Invalid request")
            if self.path == "/api/validate":
                errors,warnings = validate(body["draft"])
                return self.json(200,{"errors":errors,"warnings":warnings})
            with self.server.draft_lock:
                rev,warnings = write_draft(body["draft"],body.get("revision"))
            return self.json(200,{"revision":rev,"warnings":warnings})
        except (OSError,ValueError,TypeError) as exc:
            return self.json(400,{"error":str(exc)})

def main():
    import threading
    with ThreadingHTTPServer(("127.0.0.1",0),Handler) as server:
        server.draft_lock = threading.Lock()
        url = "http://127.0.0.1:"+str(server.server_port)+"/"
        print("Network editor:",url,"\nSave in browser, then close this window to stop.", flush=True)
        if not webbrowser.open(url):
            print("Open the URL above manually in your browser.", flush=True)
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            pass

if __name__ == "__main__":
    main()
