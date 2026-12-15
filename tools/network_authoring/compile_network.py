"""Compile an editor draft to a deterministic ground-network integration manifest.

No changes to the draft or production scenario. No orbital predictions or service
implementation. The identity registry is independently authored and retained
even when an installation is absent from the draft.
"""
import argparse
import json
from pathlib import Path
import re
import sys
import unicodedata

from server import HERE, validate

RESERVED = re.compile(r"^(MERIDIAN|SAT[-_].*|HEO[-_].*|LEO[-_].*)$")
IDENTITY = re.compile(r"[A-Z][A-Z0-9_-]{0,63}\Z")
# Deliberately provisional integration values, not balance acceptance.
BANDS = {"HF": {"rate": 128, "latency": 1}, "VHF": {"rate": 2048, "latency": 1}}

def name_key(name):
    return " ".join(unicodedata.normalize("NFKC", name).casefold().split())

def compile_network(draft, registry):
    errors, warnings = validate(draft)
    if errors:
        raise ValueError("; ".join(errors))
    if not isinstance(registry, dict) or set(registry) != {"schema_version", "installations"} or type(registry["schema_version"]) is not int or registry["schema_version"] != 1 or not isinstance(registry["installations"], list):
        raise ValueError("Invalid identity registry schema")
    by_name, by_id = {}, {}
    for entry in registry["installations"]:
        if not isinstance(entry, dict) or set(entry) != {"id", "name", "aliases"}:
            raise ValueError("Invalid identity registry entry")
        ident, name, aliases = entry["id"], entry["name"], entry["aliases"]
        if not isinstance(ident, str) or not IDENTITY.fullmatch(ident) or RESERVED.fullmatch(ident) or ident in by_id:
            raise ValueError("Invalid or duplicate persistent identity: " + str(ident))
        if not isinstance(name, str) or not name_key(name) or not isinstance(aliases, list):
            raise ValueError("Invalid registry name: " + ident)
        by_id[ident] = entry
        for alias in [name, *aliases]:
            if not isinstance(alias, str) or not name_key(alias):
                raise ValueError("Invalid registry alias: " + ident)
            key = name_key(alias)
            if key in by_name:
                raise ValueError("Ambiguous registry name or alias: " + alias)
            by_name[key] = ident

    remap, used, matched, seen_names = {"MERIDIAN": "MERIDIAN"}, {"MERIDIAN"}, set(), set()
    for node in sorted(draft["nodes"], key=lambda n: n["id"]):
        if node["id"] == "MERIDIAN":
            continue
        key = name_key(node["name"])
        if key and key in seen_names:
            raise ValueError("Duplicate installation name: " + node["name"])
        if key:
            seen_names.add(key)
        persistent = by_name.get(key)
        if not persistent and node["id"] in by_id:
            raise ValueError("Layout ID %s is reserved by a registered installation; restore its name or use a different ID" % node["id"])
        ident = persistent or node["id"]
        if RESERVED.fullmatch(ident) or ident in used:
            raise ValueError("Reserved or duplicate runtime identity: " + ident)
        if persistent:
            matched.add(persistent)
        remap[node["id"]] = ident
        used.add(ident)

    nodes, edges, local_links, posts = {}, {}, {}, {}
    for node in draft["nodes"]:
        ident = remap[node["id"]]
        if ident == "MERIDIAN":
            continue
        nodes[ident] = {
            "kind": {"RLY":"RELAY", "DAT":"REPOSITORY", "GTE":"GATEWAY", "WX":"WEATHER", "OBS":"OBSERVATORY", "RES":"RESEARCH", "LOG":"LOGISTICS", "CTL":"CONTROL", "MIL":"MILITARY"}[node["kind"]],
            "designation": node["name"] or ident,
            "anchor": [node["x"], node["y"]],
            "hf": node["hf"], "vhf": node["vhf"], "dishes": node["sat_dishes"],
            "forward": node["forwarding"], "initially_known": node["initially_known"], "online": node["online"],
        }
    for edge in draft["edges"]:
        a, b = sorted((remap[edge["a"]], remap[edge["b"]]))
        for band, defaults in BANDS.items():
            if not edge[band.lower()]:
                continue
            # Endpoint-and-band identity is independent of editor edge ID or
            # drawing direction. No band inherits another band's configuration.
            ident = "GROUND:%s:%s:%s" % (band, a, b)
            record = {"a": a, "b": b, "band": band, **defaults}
            if "MERIDIAN" in (a, b):
                target = b if a == "MERIDIAN" else a
                local_links[ident] = {"target": target, "band": band, **defaults}
            else:
                edges[ident] = record
    for post in draft["posts"]:
        ident = post["id"]
        # Layout IDs were validated before persistent installation remapping.
        # Posts share the runtime identity namespace, including absent reserved
        # installations and protocol identities supplied by the orbital catalogue.
        if ident in used or ident in by_id or RESERVED.fullmatch(ident):
            raise ValueError("Reserved or duplicate runtime monitoring post identity: " + ident)
        used.add(ident)
        posts[ident] = {"parent": remap[post["parent"]], "designation": post["name"] or ident, "anchor": [post["x"], post["y"]], "online": post["online"]}
    missing = sorted(set(by_id) - matched)
    warnings += ["Registered installation absent; identity and content retained: " + ident for ident in missing]
    # The known ground directory contains no online state, developer notes,
    # registry, hidden post data or link incident to an unknown installation.
    # Known parent-centre diagrams disclose static post identity/position only.
    known_ids = {i for i,n in nodes.items() if n["initially_known"]}
    known_nodes = {i:{k:v for k,v in n.items() if k not in ("online","initially_known")} for i,n in nodes.items() if i in known_ids}
    known_edges = {i:e for i,e in edges.items() if e["a"] in known_ids and e["b"] in known_ids}
    known_local = {i:e for i,e in local_links.items() if e["target"] in known_ids}
    known_posts = {i:{k:v for k,v in p.items() if k != "online"} for i,p in posts.items() if p["parent"] in known_ids}
    manifest = {
        "schema_version": 2, "coverage_width": draft["coverage_width"], "actual": {"nodes": nodes, "edges": edges, "local_links": local_links, "posts": posts},
        "initial_known": {"nodes": known_nodes, "edges": known_edges, "local_links": known_local, "posts": known_posts},
        "layout_to_identity": remap, "absent_registered": missing,
    }
    return manifest, warnings

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--draft", type=Path, default=HERE / "network.json")
    parser.add_argument("--registry", type=Path, default=HERE / "installation_identities.json")
    parser.add_argument("--output", type=Path, help="Optional integration manifest path; default stdout")
    args = parser.parse_args()
    try:
        manifest, warnings = compile_network(json.loads(args.draft.read_text(encoding="utf-8")), json.loads(args.registry.read_text(encoding="utf-8")))
        raw = json.dumps(manifest, indent=2, ensure_ascii=False, sort_keys=True, allow_nan=False) + "\n"
        for warning in warnings:
            print("WARNING:", warning, file=sys.stderr)
        if args.output:
            if args.output.resolve() in (args.draft.resolve(), args.registry.resolve()):
                raise ValueError("Output must not overwrite authoring inputs")
            args.output.write_text(raw, encoding="utf-8")
        else:
            print(raw, end="")
    except (OSError, ValueError, TypeError) as exc:
        print("ERROR:", exc, file=sys.stderr)
        return 1
    return 0

if __name__ == "__main__":
    sys.exit(main())
