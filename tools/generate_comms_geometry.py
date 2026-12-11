#!/usr/bin/env python3
"""Validate authoritative SVG metadata and regenerate the Godot geometry resource."""
import argparse
import json
import math
import pathlib
import xml.etree.ElementTree as ET

ROOT = pathlib.Path(__file__).resolve().parents[1]
ART = ROOT / "the-bunker-game/assets/illustrations"
OUTPUT = ROOT / "the-bunker-game/ui/comms_asset_geometry.gd"
NS = "{http://www.w3.org/2000/svg}"
REQUIRED = {
    "satellite": (("data_port", "rf_origin", "rf_axis"), ("ice_region", "drive_region")),
    "hf": (("data_port", "rf_origin"), ()),
    "vhf": (("rf_origin", "data_port"), ()),
    "processor": (("data_port",), ()),
}

def cross(a, b, c):
    return (b[0]-a[0])*(c[1]-a[1]) - (b[1]-a[1])*(c[0]-a[0])

def intersects(a, b, c, d):
    return (cross(a,b,c)*cross(a,b,d) <= 0 and cross(c,d,a)*cross(c,d,b) <= 0
            and all(max(min(a[k],b[k]),min(c[k],d[k])) <= min(max(a[k],b[k]),max(c[k],d[k])) for k in (0,1)))

def extract(kind):
    path = ART / f"comms_{kind}.svg"

    def require(condition, message):
        if not condition:
            raise ValueError(f"{path.name}: {message}")

    try:
        root = ET.parse(path).getroot()
    except ET.ParseError as error:
        raise ValueError(f"{path.name}: invalid SVG XML: {error}") from error
    except OSError as error:
        raise ValueError(f"{path.name}: could not read SVG: {error.strerror}") from error
    require(root.tag == NS+"svg", "expected SVG")
    try:
        x, y, w, h = map(float, root.get("viewBox", "").split())
    except ValueError as error:
        raise ValueError(f"{path.name}: viewBox must contain four numbers") from error
    require(x == y == 0 and w > 0 and h > 0 and math.isfinite(w) and math.isfinite(h), "invalid viewBox")
    try:
        iw, ih = (float(root.get(k, "").removesuffix("px")) for k in ("width", "height"))
    except ValueError as error:
        raise ValueError(f"{path.name}: width and height must be numeric dimensions") from error
    require(0 < iw < math.inf and 0 < ih < math.inf, "invalid intrinsic dimensions")
    require(math.isclose(iw / ih, w / h), "intrinsic aspect ratio mismatch")
    markers = [m for m in root.findall(NS+"metadata") if m.attrib.get("id") == "meridian-comms"]
    require(len(markers) == 1, "expected one meridian-comms metadata element")
    try:
        m = json.loads(markers[0].text or "")
    except ValueError as error:
        raise ValueError(f"{path.name}: invalid meridian-comms JSON: {error}") from error
    require(isinstance(m, dict), "meridian-comms metadata must be a JSON object")
    require(type(m.get("version")) is int and m["version"] == 1 and m.get("kind") == kind, "invalid version or kind")
    anchors, regions = m.get("anchors"), m.get("regions")
    require(isinstance(anchors, dict) and isinstance(regions, dict), "missing anchors or regions")
    require(all(k in anchors for k in REQUIRED[kind][0]) and all(k in regions for k in REQUIRED[kind][1]), "missing required roles")
    def valid(p):
        return isinstance(p, list) and len(p) == 2 and all(type(v) in (int,float) and math.isfinite(v) for v in p) and 0 <= p[0] <= w and 0 <= p[1] <= h
    for key, p in anchors.items():
        require(valid(p), f"invalid anchor {key}")
    if "rf_axis" in anchors:
        require("rf_origin" in anchors and anchors["rf_axis"] != anchors["rf_origin"], "invalid rf_axis")
    for key, poly in regions.items():
        require(isinstance(poly,list) and len(poly)>=3 and all(valid(p) for p in poly), f"invalid region {key}")
        require(len(set(map(tuple,poly)))==len(poly), f"repeated vertex in {key}")
        n = len(poly)
        require(abs(sum(poly[i][0]*poly[(i+1)%n][1]-poly[i][1]*poly[(i+1)%n][0] for i in range(n)))>1e-8, f"zero area in {key}")
        for i in range(n):
            for j in range(i+2,n):
                if i == 0 and j == n-1:
                    continue
                require(not intersects(poly[i],poly[(i+1)%n],poly[j],poly[(j+1)%n]), f"self-intersection in {key}")
    return {"size":[w,h],"anchors":anchors,"regions":regions}

def normalize(value):
    if isinstance(value, float) and value.is_integer():
        return int(value)
    if isinstance(value, list):
        return [normalize(v) for v in value]
    if isinstance(value, dict):
        return {k:normalize(v) for k,v in value.items()}
    return value

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    try:
        data = normalize({kind:extract(kind) for kind in REQUIRED})
    except ValueError as error:
        parser.exit(1, f"{error}\n")
    result = "# Generated from the four SVG metadata elements. Run tools/generate_comms_geometry.py after editing artwork.\nextends RefCounted\n\nconst GEOMETRY := " + json.dumps(data, indent="\t", ensure_ascii=False) + "\n"
    if args.check:
        if OUTPUT.read_text(encoding="utf-8") != result:
            raise SystemExit("COMMS geometry is stale; regenerate it")
    else:
        OUTPUT.write_text(result, encoding="utf-8")
    print("COMMS geometry validated")

if __name__ == "__main__":
    main()
