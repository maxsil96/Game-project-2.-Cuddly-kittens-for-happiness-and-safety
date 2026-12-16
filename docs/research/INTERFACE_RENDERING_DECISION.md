# Interface rendering after the laptop trials

**PR #100 · Architectural recommendation · 15 December 2026**

Reviewed through [a9d0e7a][head]. [PR #99][original] preserves the original hypotheses and engine analysis. This is a decision for the next implementation, separate from [current production guidance][guide].

**Adopt the authoring pattern across instruments. Implement one optional opaque backing for COMMS. Prove reuse on Electrical before making it a shared default.** Keep Godot Compatibility, GDScript, the existing painters and native input. The transferable discovery is that *the unit we edit, the unit we update and the unit we submit every frame can differ*. Six independently changing equipment painters can remain six readable pieces of code while most frames submit their combined result once.

## What survived review

Official 4.7.2, N4200 / HD 505, ANGLE D3D11 Safe, 1366×768 fullscreen, amber, uncapped, VSync and FPS overlay off. I checked the raw rows, counters, revisions and runner outcomes against the fixture. The timed rows have matching drawn and sampled frame counts, valid shell 12/12, COMMS 20/20 and 30 native cap roles at both boundaries.

- **[Representation, accepted][g1].** Mean of pass medians in ms was 19.61 production, 3.04 flat, 3.87 for 1,920 compatible rectangles, 11.85 with the same rectangles in 320 batches. The [compensating tint][tints] preserves the pixels. Fragmentation matters greatly. Production still took ~7.76 ms longer than split with similar draw counts. Draw count alone is a poor predictor. The 3 ms image is a frozen reference.
- **[Backing, accepted][g3].** Mean frame interval was 20.60 ms direct, 14.24 omitting the prefix, 14.31 replaying it, 22.39 refreshing every frame. Replay removed 137 net draws (342 → 205) and recovered ~99% of the omission saving within drift. Only 300 of 2,008 reported canvas objects accounted for 138 child draws. This unusually fragmented slice was an excellent candidate. Prioritize measured time saved over area, node count or apparent visual complexity. Recapturing continuously loses to direct rendering.
- **[Active, qualified][g4].** All twelve timed blocks completed. State digests, simulated seconds, publications (5/9/39) and query counts (0/4/14) matched within workload. Two prescribed traffic poses compared exactly. The [runner rejected the combined report][rejected] before final log/shutdown acceptance because navigation receipts were absent. The old row click could open HF LINK. The original engine trace is unavailable. The [correction][fix] changed navigation and reporting, leaving timed sampling intact. The [separate navigation run][nav] [passed][passed]. Keep the combined run classified as incomplete.

**The traffic averages conceal the next bottleneck.** Recomputed from total wall time divided by total frames across each pair of five-second blocks. The last column weights each [glyph-visible subset][sample] by its actual count.

| Workload | Direct → backed mean gap | Backed refreshes | Visible glyph frames, backed | Visible mean gap, direct → backed |
| --- | ---: | ---: | ---: | ---: |
| Idle 1× | 21.47 → 14.90 ms | 1 + 1 | 0 / 672 | — |
| Dual query 1× | 27.01 → 19.37 ms | 0 + 0 | 142 / 517 | 33.42 → 25.70 ms |
| Dual query 5× | 31.38 → 22.66 ms | 0 + 0 | 162 / 442 | 41.25 → 31.44 ms |

The visible subset identifies intervals with a visible path glyph. It includes coincident work and excludes some RF activity. Faster playback changes sampling density. The fixture manually advances whole seconds and reissues queries. It samples draw counters every 15 frames. **The ~39–44% throughput gain is credible. Sustained 60 FPS during motion remains unproven.** Backed glyph-visible medians were 23.46–24.49 ms. Both 5× p99s were ~100 ms with **zero** backing updates. Even the remaining 5× intervals averaged ~17.57 ms. A second cached surface alone is a poor first response.

[Navigation][input] showed native content first in both treatments (547–648 ms). Capture later took 29–32 ms including installation. HF silhouette press to first submitted frame still took 109–116 ms across modes. First and settled selections matched exactly, with one refresh observed on each cached press. The two cached visits each added 8,392,704 engine-accounted texture bytes and released them. These are warm-process observations with readbacks around checks, two visits per mode in fixed order, and submission timings. They establish neither cold-entry speed nor physical display latency or driver residency.

## The production boundary

**Author in paint order.** Begin with opaque ground and costly, stable or occasionally changing construction. Stop at the first interleaved element needing frequent independent updates. Keep the remaining order, including all occluders. On COMMS this means shell background → fascia → [OrderedBody][body], including its installed behind-parent skins. Traffic remains **below** later buttons and instruments. Retain the matrix, labels, interaction, clock and alerts live. A selection or equipment change may refresh the entire backing once. Resist splitting every lamp into a new layer.

**Page responsibility.** Supply the ordered paint-only roots, a visual revision counter (generation) and a readiness check. Advance the generation at the same commit points that invalidate real paints, including [equipment and routes][keys], shell appearance, skin replacement and layout. Coalesce multiple changes into one refresh before drawing. Keep exact commands, input and simulation authoritative. Use native draw/visibility/rect signals as extra invalidation. An ordinary publication that changes no included pixels should cost no capture. Prefer a single early construction branch on new pages. Never require a second painter or a register of every telemetry field.

**One presentation owner per window.** Extract the working mechanism from the [pilot][pilot] into a small optional helper with attach, invalidate and release. Give the visible instrument exclusive use of one opaque SubViewport at physical resolution, sharing the root World2D. Disable input, 3D and logical size overrides. Preserve root canvas and final transforms, nearest one-to-one replay under the inverse effective projection, and original Window ownership. The [engine culls descendants with their parent][cull]. Give the child only the backing bit, include that bit on shared ancestors and keep every replay item out of the child. Select source or replay exclusively in the root. Reissue `UPDATE_ONCE` on each miss so the child renders before the parent in the same frame. No CPU readback during play. Start direct while layout and banks settle. Attach after a coherent native frame without delaying input or relying on a fixed timer. If a known phase would repaint the backing every frame, draw directly until it settles. Initially release on leave. Pool only if repeat acquisition measurably hurts response.

**Close these gaps before enabling it.**

1. **Constrain what can change.** In 4.7.2 [modulation][mod], [z order][z], [behind-parent and material changes][material] and [Node2D transforms][transform] can reach the renderer without a source redraw. The pilot's tree-change check misses property-only changes such as an earlier hidden sibling becoming visible. Keep order, masks, materials and resources fixed by construction or explicitly invalidate/revalidate at their setters. Keep time shaders, mutable textures without revision signals and independently moving descendants live. Electrical already [animates opacity][effects] this way.
2. **Protect the whole composition.** Require a contiguous prefix with opaque coverage and neutral, paint-free common ancestors. A shared ancestor can otherwise draw twice or tint the replay again. Validate the participating default canvas, including siblings outside the page, other views sharing it and reserved-bit collisions. Guard root size, world, settings, canvas and shell transforms, clipping and layout revision. Recompute inverse replay on rebind. A shell move without resizing can invalidate the install-time inverse. Reject unsafe order or projection and render directly. Avoid a per-frame tree walk.
3. **Make failure atomic.** Validate before mutating masks. Roll back even partial installation. The pilot writes masks before its final checks and caches the last mode. Switching to A can leave modified item masks in place. Verify owned bits remain intact, preserve unrelated bits and restore actual native visibility on every failure. In pre-draw submit at most once for the latest ready generation. Give each attachment a unique ID. Accept post-draw only for the same live ID, source, projection and generation. [The renderer may skip invalid targets][skip]. A global post-draw callback alone cannot prove fresh pixels. Never replay a known-stale generation.
4. **Own teardown explicitly.** Cancel pending work and restore direct drawing before [page removal][remove], bake swaps, resize, context loss or owner exit. Disconnect callbacks, drop replay references and free the target. Discard callbacks with an old attachment ID. Re-enter direct and reacquire from current state. Test loss of eligibility mid-refresh. Never preserve an old image to hide a stall.

## Where to apply it

| Instrument | First choice |
| --- | --- |
| [Electrical overview][electrical] | Second adopter. Use the same shell prefix plus the four ordered geometry targets. Invalidate once when [committed regions][regions] change. Many readings affect only text. Leave direct text, interaction, flow MultiMeshes, contact faults and maintenance live. Check gauges, switch operation and fault blinking. |
| [Logistics][logistics] | Header and infrastructure precede buttons and live activity. [Warehouse][warehouse] has a similar early structure before docks, stock and moving handlers. Use only a stable expensive prefix. Service Center already separates [geometry and text][service]. |
| [DATA][data] and [Software][arm] | Keep ordinary controls, document/media content and existing bay, drive, media, jaw and hub separation. Translate rigid parts. Preserve grip, depth and extension updates. The housing paints on a parent of live layers. Extract a paint-only sibling only if the residual cost justifies it. |
| [SAT CTRL][sat] | Keep accepted banks. The face owns live descendants and the sky grid has its own order. A future stable face sibling is viable. Never capture live tracking or move the grid across controls. |
| [NETWORK][map] | Keep panning, coverage, marks, routing, traffic and input independent. Prefer the existing atlas, ordered runs and viewport culling. Consider only stationary chrome with a proven order boundary. Leave cheap screens like MAIN direct. |

**Baking and further headroom.** Keep accepted banks, fallback, P/CONFIG and fingerprint checks intact. Use a separate diagnostic direct switch. The [static bank fingerprint][hash] includes `main.gd`, `mfd_shell.gd` and `communications_overview.gd`. Preserve verified coverage across integration. For new eligible art, author once at native resolution and measure runtime reuse before adding per-target assets, subject to owner approval of that workflow change. Retain offline assets for costly misses, direct fallback or frequently reused foregrounds. A hit hides their contribution. In the active fixture the two COMMS banks together took 92–100 ms to acquire outside the timed blocks. Check this separately from native construction. The [COMMS matrix requires the static register][dependency]. Removing static alone also changes live foreground cost. If considering retirement, compare the whole coupled pair against direct painters with retention still enabled.

**Next performance work.** Use existing scopes to separate page construction, bank acquisition, selection, [readings/publication][publish], draw replacement and frame submission. The 5× tail survives on hits. Preserve simulation and presentation cadence. For repeated motion use transforms, compatible tinted atlas runs or MultiMesh where appropriate. Add another surface only after a large residual, ordered span demonstrates savings over its own misses and memory cost.

One specific **hypothesis** merits a cheap check. [HF plus mirrored VHF][rf] redraw three antialiased arcs. Godot converts [each arc][arc] into a [polyline with two edge strips and a core][aa]. Compatibility [allocates and frees polygon buffers][buffers]. That can mean nine polygon buffers rebuilt per dual-wave redraw. The timing contribution is unknown. If motion remains expensive, hold one real visible pose and compare retained commands with redrawing **the identical waves** each frame, backing on and publications held fixed. Only a material gap warrants persistent geometry with radius-driven vertices and unchanged stroke/AA. Reject any visible difference. This probe need not block integration.

## Minimum rollout gate

1. **One opt-in COMMS path.** Reuse the runner and actual production adapter. Skip the historical representation matrix. In untimed deterministic checks compare direct and backed first/settled frames, including a real equipment change during traffic, hover/press/release, selection, BACK, rapid re-entry, palette/resize and baking toggle. Require exact existing reference cases, the existing ≤1/255 limit where applicable, exact untouched pixels, identical commands/state and no stale or double paint. Force a mask/order conflict and interrupted attach. Require immediate correct direct output, restored masks and no orphan target.
2. **One short laptop comparison.** Reverse direct/backed order with normal free-running physics at 1× and 5×. Match actual activity and publication exposure, report visible-motion intervals separately, and include first/repeat entry and selection without timed readbacks. Verify coverage, clean shutdown, whole-frame work, zero motion-only captures, one coalesced refresh for a changed backing and memory returning to baseline. Suggested adoption bar is ≥20% lower mean frame time in representative active use beyond control drift, no reproducible tail or response regression and no new capture hitch. Reject stale pixels, memory growth or a win confined to idle. Repeat only inconclusive decisions.
3. **One transfer check.** Use the same helper on Electrical with continuous particles and one switch/fault transition. If this needs custom compositing, a second artwork definition or substantial per-page bookkeeping, keep the optimization local. Before enabling each additional backend, compare one representative active and navigation sequence with its own supported native/baked baseline, same parity and response gates. Budget ~28.1 MiB per full target at 1440p GL and ~4.7 MiB at 1024×600 Mali GLES before other allocations. Keep unverified or slower configurations direct.

[head]: https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/tree/a9d0e7abcdc5813d52d8c507816fe21ce6ccb6ce
[original]: RASTER_RETENTION_INVESTIGATION.md
[guide]: ../engineering/RENDERING_GUIDE.md
[g1]: ../../benchmarks/results/profile_2026-12-15T15-36-11_8720_79689829.json
[tints]: https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/blob/a9d0e7abcdc5813d52d8c507816fe21ce6ccb6ce/the-bunker-game/tests/shared_graphics_compare.gd#L566-L618
[g3]: ../../benchmarks/results/profile_2026-12-15T16-18-44_2440_76610541.json
[g4]: ../../benchmarks/results/profile_2026-12-15T16-38-32_7924_115356820.json
[rejected]: ../../benchmarks/results/render_sampler_20261215T163543430Z-9276.json
[fix]: https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/compare/de129fab6d7e535244f0ffd37eea5c7558b4d4a7...a3480bf2dba785452527735bb8ad5974a0fcc225
[nav]: ../../benchmarks/results/profile_2026-12-15T16-46-57_13780_26379538.json
[passed]: ../../benchmarks/results/render_sampler_20261215T164537859Z-9276.json
[sample]: https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/blob/a9d0e7abcdc5813d52d8c507816fe21ce6ccb6ce/the-bunker-game/tests/comms_backing_active.gd#L188-L246
[input]: https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/blob/a9d0e7abcdc5813d52d8c507816fe21ce6ccb6ce/the-bunker-game/tests/comms_backing_active.gd#L315-L419
[body]: https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/blob/a9d0e7abcdc5813d52d8c507816fe21ce6ccb6ce/the-bunker-game/ui/communications_overview.gd#L2622-L2655
[keys]: https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/blob/a9d0e7abcdc5813d52d8c507816fe21ce6ccb6ce/the-bunker-game/ui/communications_overview.gd#L2657-L2705
[pilot]: https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/blob/a9d0e7abcdc5813d52d8c507816fe21ce6ccb6ce/the-bunker-game/tests/comms_backing_pilot.gd
[mod]: https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/scene/main/canvas_item.cpp#L575-L584
[z]: https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/scene/main/canvas_item.cpp#L769-L783
[material]: https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/scene/main/canvas_item.cpp#L1294-L1329
[transform]: https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/scene/2d/node_2d.cpp#L139-L177
[effects]: https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/blob/a9d0e7abcdc5813d52d8c507816fe21ce6ccb6ce/the-bunker-game/ui/electrical_overview.gd#L1928-L1993
[skip]: https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/servers/rendering/renderer_viewport.cpp#L815-L862
[remove]: https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/blob/a9d0e7abcdc5813d52d8c507816fe21ce6ccb6ce/the-bunker-game/ui/main.gd#L767-L808
[electrical]: https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/blob/a9d0e7abcdc5813d52d8c507816fe21ce6ccb6ce/the-bunker-game/ui/electrical_overview.gd#L97-L141
[regions]: https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/blob/a9d0e7abcdc5813d52d8c507816fe21ce6ccb6ce/the-bunker-game/ui/electrical_overview.gd#L343-L390
[logistics]: https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/blob/a9d0e7abcdc5813d52d8c507816fe21ce6ccb6ce/the-bunker-game/ui/logistics_page.gd#L134-L170
[warehouse]: https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/blob/a9d0e7abcdc5813d52d8c507816fe21ce6ccb6ce/the-bunker-game/ui/warehouse_page.gd#L156-L180
[service]: https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/blob/a9d0e7abcdc5813d52d8c507816fe21ce6ccb6ce/the-bunker-game/ui/service_center_page.gd#L418-L444
[data]: https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/blob/a9d0e7abcdc5813d52d8c507816fe21ce6ccb6ce/the-bunker-game/ui/data_page.gd#L268-L355
[arm]: https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/blob/a9d0e7abcdc5813d52d8c507816fe21ce6ccb6ce/the-bunker-game/ui/instrumentation/software_bank.gd#L97-L173
[sat]: https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/blob/a9d0e7abcdc5813d52d8c507816fe21ce6ccb6ce/the-bunker-game/ui/satellite_page.gd#L433-L480
[map]: https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/blob/a9d0e7abcdc5813d52d8c507816fe21ce6ccb6ce/the-bunker-game/ui/network_page.gd#L275-L315
[hash]: https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/blob/a9d0e7abcdc5813d52d8c507816fe21ce6ccb6ce/the-bunker-game/ui/instrumentation/comms_static_profile.gd#L16-L24
[dependency]: https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/blob/a9d0e7abcdc5813d52d8c507816fe21ce6ccb6ce/the-bunker-game/ui/instrumentation/comms_bake_controller.gd#L49-L75
[publish]: https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/blob/a9d0e7abcdc5813d52d8c507816fe21ce6ccb6ce/the-bunker-game/ui/main.gd#L1337-L1405
[rf]: https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/blob/a9d0e7abcdc5813d52d8c507816fe21ce6ccb6ce/the-bunker-game/ui/communications_overview.gd#L2195-L2279
[arc]: https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/scene/main/canvas_item.cpp#L877-L900
[aa]: https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/servers/rendering/renderer_canvas_cull.cpp#L1059-L1245
[buffers]: https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/drivers/gles3/rasterizer_canvas_gles3.cpp#L2424-L2589
[cull]: https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/servers/rendering/renderer_canvas_cull.cpp#L304-L320
