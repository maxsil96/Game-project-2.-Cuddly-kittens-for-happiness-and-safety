# Network authoring utility (draft v1)

Double-click `Network Editor.bat` in the repository root on Windows (Python 3 required, no packages). Or run `python3 tools/network_authoring/server.py` from any platform. A loopback-only local HTTP server opens your default browser. Keep its terminal open while editing; save explicitly, then close the server. If browser opening fails, use the URL printed in the terminal. No cloud service or automatic commit; saved drafts do not activate themselves.

Do **not** double-click editor.html: a file:// tab cannot access the local API. The launcher opens an http://127.0.0.1:PORT/ tab. Startup errors appear in a banner; controls remain inactive until the draft, terrain and all approved icon masks load. If launch fails, copy the server URL printed in the terminal or report the exact banner and terminal output. Browser testing in CI uses a disposable draft.

- The original seed contained only Meridian; the editor now opens the saved owner layout. Choose category, **Place installation**, click terrain. Select/drag nodes or posts; select from register to centre map. Zoom, scroll or fit the full ground panorama. The editor crops the artwork above its y=150 horizon and opens zoomed to use the available map height. Saved positions remain in the original 2880 × 450 SVG coordinates; new placements and drags use y=150–450. Older above-horizon objects can be selected in the register and moved via their coordinate properties. Dragging retains artwork and updates the moved glyph and incident lines at most once per animation frame.
- The editor uses the installed game SVG foreground/backing masks directly: Meridian 44 units, installation classes 32 units, and the independent installed-SAT modifier at 0.8 scale with the runtime anchor and research/logistics rotation. No copied icon library or Godot atlas is needed in the browser. The legacy station illustration is no longer used by the editor. Authoring colors distinguish initially known/hidden installations and the explicit OFFLINE initial condition; selection, link endpoint and LEO-ruler rings are editing aids, not live reachability indicators. Small monitoring diamonds retain larger editing hit targets.
- Draw connection: click two installations, initially enables their shared HF/VHF bands; select the link to edit either band. HF is dashed (7/7), VHF solid, and dual compatibility uses parallel tracks: one authored pair, two logical bands at integration. Links are not auto-generated.
- Select WX/OBS centre, place monitoring posts. Posts are subordinate map objects, not routing nodes. Delete a centre only after confirming deletion of dependent links/posts; undo restores them.
- Edit IDs, names, coordinates, capabilities, forwarding, starting knowledge/online state and author notes. Meridian's equipment and placement are fixed. No authored content, firmware mechanics or actual services yet.
- LEO ruler shows dish-equipped installations in an adjustable horizontal interval. Default 960 map units is **provisional**, not runtime physics or guaranteed simultaneous contact. Centre position is workspace-only; width is saved as authoring metadata. HEO not modeled by the ruler.
- Validate checks shape, IDs, endpoints, bands, category constraints, posts and fixed Meridian. Warnings include the intended sparse Meridian neighbourhood, unconnected non-satellite stations and initially known military sites. Save validates, refuses invalid data, and atomically replaces only the draft file. A file revision prevents overwriting an externally changed file; reload if another instance saved first. Undo/redo is local to the browser session. Save before closing.

Commit/push only the intended `tools/network_authoring/network.json` changes after authoring. Tell the integration chat which version to use. The existing game network remains unchanged until integration.

## Draft schema

Version 1: `schema_version`, `coverage_width` (SVG units), `nodes`, `edges`, `posts`. The checked-in draft is the canonical example. Coordinates are absolute SVG viewBox units (2880 × 450). IDs are unique across all objects and stable; renaming updates references in the draft but should be avoided once used in game content. Node `kind` is one of MERIDIAN/RLY/GTE/WX/OBS/RES/LOG/CTL/MIL. `hf`, `vhf`, `forwarding`, `initially_known`, `online` are booleans; `sat_dishes` is an integer 0–16 (editor guard, not a game balance limit). `name` and `notes` are optional in meaning but always stored as strings. Each edge has ID, endpoints a/b, HF/VHF booleans and notes. Each post has ID, parent WX/OBS node, name, x/y, online and notes. Notes are developer-only. Category presets are editable except mandatory relay/gateway constraints and fixed Meridian.

Runtime coverage/rates and installed capabilities are compiled for the provisional scenario; final balance, services, discovery and additional faults remain separate work. The draft is deliberately not a production save format.

Run validation unit tests from root: `python -m unittest discover -s tools/network_authoring -p "test_*.py"`.

## Integration preview and persistent identity

Run `python tools/network_authoring/compile_network.py` to validate and preview the deterministic manifest (stdout; warnings on stderr). `--output PATH` optionally writes a separate manifest. No game resource or authoring input is changed. The current draft remains the owner's workspace. `installation_identities.json` is managed separately when commissioning content; a unique name/alias maps to a reserved stable ID. A deleted installation leaves its registry entry intact and a recreated matching name restores that ID. Do not edit registry identities to fix an ambiguous match: use the intended name, an explicit alias, or a different layout ID. Name matching ignores case and repeated whitespace. Duplicate nonempty installation names are rejected at compilation. The compiler also rejects post IDs colliding with remapped or reserved installation IDs (including absent registrations) or reserved orbital protocol identities. The compiler emits separate actual/initial-known directories, per-band edges, local uplink candidates and subordinate posts. Provisional rates and visibility assumptions are not production balance. No automatic game activation; commission explicitly below.


## Full authored scenario smoke and diagnostic benchmark

From the repository root, with the pinned Godot executable available:

    python tools/network_authoring/compile_network.py --output authored-network-test.json
    godot --headless --path the-bunker-game --script res://tests/authored_scenario_smoke.gd -- ../authored-network-test.json --scale

Prefer an **absolute** manifest path after the double dash (the relative path above assumes Godot's project working directory). Use a temporary output outside the tracked source tree for CI and delete local test output after use. This is a developer-only scenario injection, not a game launcher or save-file migration. The tests exercise the current draft plus a deterministic mixed-band and orbital transport fixture. The optional scale run reports headless idle station-step and map-projection measurements for 25, 50, 100 and 200 remote installations, plus configured 25/50-site chains and cached/uncached partition equivalence. The current draft also gets direct-radio acquisition and active-session timing samples. Run the same smoke script with the absolute path to the committed `the-bunker-game/simulation/communications/authored_network.json` to additionally exercise real mixed/orbital acquisition, concurrent exchanges, live persistence, retune and interruption/recovery. CI runs both inputs. No FPS, sleep-skip or hardware acceptance is inferred.

## Commissioning the authored map

The ordinary game now loads the separately compiled resource `the-bunker-game/simulation/communications/authored_network.json`. To commission a reviewed layout, run from the repository root:

    python tools/network_authoring/compile_network.py --output the-bunker-game/simulation/communications/authored_network.json

Commit the generated resource with the reviewed change. Draft edits alone do not silently change the game scenario. Launch with `-- --legacy-network` for the legacy development scenario. Authored save/load and full VHF instrument integration are implemented; saved slots are bound to the commissioned manifest digest (no migration). The commissioned NETWORK shows the predicted regional strip only for the selected ordinary LEO. Known posts disclose parent/position only, not operating status. See [current scenario contract](../../COMMUNICATIONS_SYSTEM.md#ground-network-authoring--implementation-and-commissioning-comms-12) and [performance checkpoint](../../TECHNICAL_BASELINE.md#authored-network-and-pan-retention--pr-89).
