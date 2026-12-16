# Instrument rendering — retained backing playbook

**Start here for a new dense, custom-drawn instrument or a substantial redesign.** Consolidated production guidance from [PR #99 (research)](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/pull/99), [#100 (experiments and decision)](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/pull/100) and [#101 (implementation and target trials)](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/pull/101). The [presentation development contract](../../ARCHITECTURE.md#presentation-development-contract), [general rendering guide](RENDERING_GUIDE.md), [MFD contract](../../MFD_INTERFACE.md) and [offline baking playbook](OFFLINE_BAKING_GUIDE.md) still apply. This is a reusable engineering pattern, not a universal renderer or a new game-design principle.

**The central finding:** the unit we author, the unit we update, and the unit we submit every frame need not be the same. Keep readable native painters with local dependencies; render the costly, rarely changing *opaque prefix* of their existing paint order into a single optional native-resolution texture on change. Leave everything later live, including normal native input and simulation. The same painters constitute the complete native fallback. Do not write a second renderer.

[Fast path](#1-fast-path-for-feature-development) · [Authoring recipe](#2-author-for-independent-change-and-ordered-composition) · [Existing implementation/API](#3-reuse-the-one-existing-helper) · [Eligibility and failure rules](#4-correctness-contract) · [Baking relationship](#5-offline-baking-and-source-provenance) · [Verification](#6-verify-the-actual-production-path) · [Target status and evidence](#7-measured-evidence-and-current-activation) · [Further work and archive](#8-further-work-and-research-archive)

## 1. Fast path for feature development

Read §§1–4 before writing a substantial instrument. Consult §5 when touching installed artwork, §6 when verifying, §§7–8 for evidence/limits. Do not load the historical diaries for routine work.

| Expected work | First implementation |
| --- | --- |
| Simple settings, register or cheap MAIN-like page | Native Godot controls/drawing, shared resources and targeted value updates; no backing. |
| Dense stable chassis/schematic and independent dynamic readouts | Author the opaque construction prefix and live foreground separately from day one. If expensive and infrequently changing, integrate the existing opt-in helper directly. |
| Continuously changing map/sky/document/media or animated machinery | Retain geometry/assets, transform rigid parts, use ordered batches/atlases/culling where warranted. Retain only separately proven stationary chrome. |
| Accepted offline banks | Preserve banks, native fallback and identity; measure backing incrementally with normal coverage. |

**Implementation sequence:**

1. Map realistic equipment count, topology, text density, local vs broad changes, 1×/5× publication, active motion and target layout. Establish authoritative observation/command boundaries.
2. Author natural ordered sections, local display dependency keys, explicit layout/source lifetime. Put costly stable construction early *if the original visual order permits*. Separate independent live stages. Keep native drawing and input complete.
3. For an eligible expensive prefix, register the actual roots, native readiness and commit signals with the application policy (§3). Do not build another painter, input overlay, surface per region, hidden page pool or universal cache system.
4. Verify the final adapter with a short matched native/backed active comparison, real command/change and lifecycle checks (§6). Accept, trim or leave native on evidence.

The decision is avoided steady rendering cost versus natural misses, entry/interaction latency and memory. Hit rate, area, node count, primitive count and omission FPS alone do not decide. For an uncertain new candidate, one scoped omission/reference or short matched comparison is enough to start; no compulsory isolation matrix, G1/G3 repeat or new framework. For familiar adjacent pages, the mechanism is already demonstrated. Keep simulation and visual fidelity unchanged.

## 2. Author for independent change and ordered composition

### Separate responsibilities, not necessarily surfaces

| Stage (illustrative) | Dependencies and work |
| --- | --- |
| Shared ground and physical fascia | Effective layout, palette, actual installed shell art. Use current opaque shell; do not draw a second ground. |
| Structural instrument art | Installed topology, geometry, observed positions/selection, static legends, style, valid skin. Native authored regions; explicit change keys; optional retained prefix. A real switch or condition change may require one refresh. |
| Dynamic instrumentation | Actual displayed values, thresholds, command/observation state. Direct typography, changing gauges/indicators/progress where independent. |
| Interaction and feedback | Native hit identities, hover/press, command eligibility, selected equipment, maintenance. Invalidate included artwork if it really changes, never move feedback across occluders. |
| Frame-driven activity | Flow, fault, traffic, camera, time-dependent effects. Retain fixed geometry/resources, move transforms or instances, gate inactive work. Keep live in original order. |

Example: a dense coolant schematic may use early pipes, pump housings and stable fascia; true valve movement may dirty that art while live text, flow and fault pulses remain independent. This is a composition example, not an approved coolant model. No prescribed five-layer tree.

**A prefix means the first contiguous paint span of the entire original participating window canvas.** It starts with a full-covering opaque ground and ends before the first independent live painter. Shared ancestors must be neutral and paint-free. Include intentional behind-parent source skins in their original subtrees. Disjoint or translucent layers, and parents with independently moving descendants, do not qualify. If desirable static elements occur after live content, leave them native unless a paint-only sibling can be separated preserving exact original order, clips, depth and input.

| Implemented reference | Roots after shell ground/fascia | Live foreground |
| --- | --- | --- |
| [COMMS](../../the-bunker-game/ui/communications_overview.gd) | `_body_canvas` (OrderedBody: routes, pair, equipment and register including behind-parent skins) | TrafficEffects below later button/header/faceplate occluders; RF motion, controls, matrix, values and alerts live (some foregrounds use accepted offline banks). |
| [Electrical](../../the-bunker-game/ui/electrical_overview.gd) | `backing_geometry_roots()` — four existing supply/distribution/storage/register geometry ranges | Direct text, interaction, continuous particle/halo flow, fault effects and maintenance. Neutral clipped overview ancestor preserved. |

**Native authoring:** use actual local displayed dependency keys, coalesce changes and commit one coherent snapshot. A publication that changes no included pixels does not invalidate. A real gauge/position/state change must invalidate; don't suppress it for a hit rate. Keep exact thresholds, observed/commanded distinctions and hit/command identities. Formatting may gate visually equivalent text, but command authority never depends on raster equality. No duplicate simulation, cache-specific physics or broader publication.

### Make native drawing efficient too

- `queue_redraw()` coalesces command replacement; retained CanvasItems avoid reconstruction, not canvas traversal, batching and submission on visible frames. Fewer nodes/primitives/commands need not mean fewer backend draws or quicker frames.
- Prefer compatible **consecutive** filled/textured quad runs, shared padded atlases (white patch for exact fills), consistent filters/materials and per-command tint when equivalent. Texture, clip, material, command type, item modulation and order can split runs. Retain exact native AA, stroke/corner/hairline coverage and clipping. Never globally sort.
- Outlines/polygons/meshes may split rect runs; triangle arrays/lower-level server calls are not automatically faster. Prefer one compatible ordered run over a mesh per symbol; retained transforms or measured MultiMesh for identical moving glyphs.
- Preparation, renderer resource reuse, retained displayed lists and raster replay save distinct work. Do not add independent experiment gains. CanvasGroup, many active SubViewports, custom engines and backend switches are not remedies established by this study.

Pinned Godot 4.7.2 Compatibility mechanisms: [retained commands](https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/scene/main/canvas_item.cpp#L143-L180), [canvas culling](https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/servers/rendering/renderer_canvas_cull.cpp#L304-L490), [batch recording](https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/drivers/gles3/rasterizer_canvas_gles3.cpp#L590-L681), [attribute setup](https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/drivers/gles3/rasterizer_canvas_gles3.cpp#L1594-L1606). Source establishes plausible costs, not exclusive Godot/ANGLE/driver/GPU times or a particular hitch's cause.

## 3. Reuse the one existing helper

Read [retained_backing.gd](../../the-bunker-game/ui/instrumentation/retained_backing.gd) (generic mechanism), [comms_retained_backing.gd](../../the-bunker-game/ui/instrumentation/comms_retained_backing.gd) (shared application-owned policy for **COMMS and Electrical**, historical filename), [main.gd](../../the-bunker-game/ui/main.gd) (bind/unbind, B/P and status), and [mfd_shell.gd](../../the-bunker-game/ui/mfd_shell.gd) (ground/fascia readiness/signals). Copy the integration boundary, not the entire existing page.

### Adapter integration checklist

1. **Register** the actual active view with existing `bind_view(view, shell, bake, instrument)`. Extend policy `_eligible()`, `_ready_to_capture()` and `_try_attach()` matches for the page and actual roots. The latter already starts with `_shell._background`, `_shell.fascia`. Return actual geometry roots in native order as Electrical does. Keep target/mode eligibility and single application ownership; no per-page helper or redundant controller.
2. **Notify at commits.** Expose the two existing signals:
   ```gdscript
   signal backing_paint_changed(reason: String)
   signal backing_structure_changing(reason: String)
   ```
   Emit paint on actual changed coherent included pixels, before affected redraw. Emit structure *before* actual layout/projection/order/visibility/topology/skin/resource-identity mutations so policy releases and rearms. Existing COMMS `_invalidate_body_layer`, projection/membership/skin setters, Electrical `_prepare_regions` (one event for touched regions) and `_region_layout_request` (equivalent layout early out), and shell setters demonstrate where. Audit new visible property dependencies; draw signals alone cannot detect every mutation.
3. **Settle and attach.** Use actual deferred preparation state, e.g. Electrical `backing_capture_ready()`: no pending rebuild/resize/size requests and coherent displayed regions. Policy waits for shell/bake acquisition, queued deletion and coherent native frame; no fixed sleep or blocked first input. Keep expensive coherence acquisition-only, steady eligibility cheap/pure. Foreground-only changes must not defer attachment. Known continuous included repaint phases should remain native with explicit eligibility/rearm on settlement.
4. **Own lifetime.** Bind after construction when requested; unbind *before* rebuild, bank/source teardown and exit. B request survives navigation; texture resources do not. Unsafe rejection stays native; relevant explicit mutation, reentry or request can rearm, not a spin on each frame.

| Real helper API | Contract |
| --- | --- |
| `attach(window: Window, replay_parent: CanvasItem, roots: Array[CanvasItem], readiness: Callable) -> String` | Owner certifies original roots, neutral paint-free ancestry, fixed order/resources and pure readiness. Empty string attached; other result native. Policy passes `_eligible` after separate acquisition readiness. |
| `invalidate(reason)` | Advance wanted generation, reject old resident, restore native source mode; coalesce multiple actual changes to one latest capture. |
| `release(reason)` | Restore owned masks synchronously, cancel old lease/callbacks, hide/disable then queue replay/target destruction. Safe on failure/departure. |
| `status()`, `main.retained_backing_status()` | Actual attached/replaying, wanted/resident/pending generation, hits, requests, confirmed, fallbacks, lease, extent and policy requested/waiting/reason/instrument. Request does not establish replay. |

**Hit:** one replay RECT at the original start of paint order plus live native foreground, no child render. **Initial or dirty miss:** root displays correct native source immediately while child captures latest ready generation once (native + child work). Post-draw checks server update mode consumed, same valid target RID, positive child draws, live lease, matching generation/projection, no structural conflict. Only a subsequent confirmed hit replays. Old pixels never substitute for fresh native. This is deliberately safer than the G3 same-frame pilot. Submission acknowledgement is not GPU completion/display latency; no play-time CPU readbacks/fence.

One opaque physical-size SubViewport shares original World2D, no 2D logical override, 3D or GUI input. Nearest replay uses inverse effective parent projection. Original hierarchy and native commands/input stay in the root. Exclusive source/replay masks managed by helper (native bit 0, BACKING bit 17, REPLAY bit 18); no other renderer owns reserved bits. The window owner metadata/lease prevents competing or stale callbacks. No persistent hidden rasters per page.

## 4. Correctness contract

**Eligibility is intentionally conservative.** Passing helper structural checks does not prove arbitrary source properties are safe. Author/caller obligations still matter.

- Start with an unmodulated fully opaque full-frame ColorRect ground; declared roots are visible, continuous original-canvas CanvasItem branches in verified paint order. Shared ancestors are paint-free, neutral, normal z/order, no materials or special compositing. Source/ancestor default mask is bit 0 before attaching. Reject independent canvas layers/viewports, CanvasGroup, y-sort, order crossings, non-continuous ancestry and reserved-bit collisions. Inspect earlier siblings outside the page too.
- Match actual physical extent, root world/final and canvas transforms, source and replay projection, settings and sane visible owner. No HDR 2D, MSAA, transparent root, pixel snapping or unsupported projection in current helper. Don't infer framebuffer density from the reported ViewportTexture size (Godot #110922); read actual physical size, transforms and readback dimensions when verifying.
- Keep original painter order, clip, materials, transforms, modulation, texture identity/state and ancestor behavior stable or explicitly notify before changing. Draw-signal safety net is not a property dependency tracker. Time shaders and untracked mutable textures do not qualify. A hidden earlier item becoming visible or changing order can invalidate the prefix even without new draw commands.
- A paint-free neutral Control **below** the replay parent can clip its original source descendants (Electrical); shared world/extent/projection and original clip/masks preserve the native rectangle. Current helper guards clip flag, effective transform and size. Clip at/above the whole-frame replay parent, CanvasGroup or clip_children compositor is not supported. See [pinned cull/clip behavior](https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/servers/rendering/renderer_canvas_cull.cpp#L408-L490).
- Whole-window structure scan on attach or meaningful tree-change revalidation only; steady frames inspect bounded owned masks/ancestry/root projections, not a recursive live foreground scan. Guard underlying mutable properties at owner setters. Never add continuous whole-tree snapshots or per-frame pixel checks.
- Validate before editing masks; roll back partial installs, concurrent lease/mask conflicts, interrupted capture and unexpected target rejection. Release before page or structure destruction, restore original native bits while preserving unrelated external bits, cancel pending callbacks before teardown and discard stale lease IDs. Don't hide bad frames via a stale texture, fixed delays or forced synchronization. Native fallback must remain correct and responsive.
- Pin/version caveat: acknowledgement relies on [Godot 4.7.2 viewport rendering and UPDATE_ONCE processing](https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/servers/rendering/renderer_viewport.cpp#L815-L957) plus [server update mode query](https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/doc/classes/RenderingServer.xml#L4150-L4157). A global post-draw signal or SubViewport node property alone does not prove a valid capture. Recheck these assumptions and target behavior after meaningful engine/backend changes.

## 5. Offline baking and source provenance

Runtime retention and offline baking solve overlapping but not identical costs. Runtime captures the actual source artwork at the current target physical projection without producing a new atlas per state/target. Offline banks can reduce direct native submission, misses/fallback and expensive live foregrounds, but impose acquisition, atlas residency, finite variant and identity maintenance costs; native page entry can become slower rather than faster. A warm backing avoids the recurring submission cost of source drawing *inside its prefix*, not all bank artwork or all remaining foreground cost. [P7's four-way comparison](#p7--incremental-value-of-comms-offline-banks) demonstrates a useful additional baking benefit with backing enabled, as well as a faster-to-enter retained-only alternative. Do not assign the gain to a particular bank/role or to dirty capture without more evidence. Keep procedural design iteration and all accepted bank policies. Routine offline generation retains its existing workflow pending a deliberate policy decision; neither technique mandates the other. P/CONFIG controls offline banks independently of B/backing. Never disable a bank just to improve the apparent backing win.

If considering a future change in baking scope, compare the affected complete bank group with **backing still enabled** and valid reference coverage; COMMS matrix requires its static register. Include entry, miss, live foreground cost, memory, fidelity and development/target cost, not just cached hit. Discuss material changes and obtain owner approval. Do not add a speculative per-target COMMS bank for this rollout.

Changes to fingerprinted source may invalidate accepted installed banks even when only orchestration changes (PR #98). `main.gd` covers COMMS static/matrix, SAT compact/static/detail and DATA compact; `mfd_shell.gd` also covers shared shell and DATA cartridges; COMMS overview covers both COMMS banks. Inspect actual SOURCES lists and inherited paths, not guessed filenames. Reuse separate policy/helper code where possible, keep required hooks narrow. Follow [dependency/identity rules](OFFLINE_BAKING_GUIDE.md#source-fingerprints-and-exports). If paint-equivalent, independently verify old normalized digests, audit the diff, update only affected metadata via approved workflow and verify exact reversal/inventory plus relevant rendered gates. If artwork really changes, regenerate. No weakening fail-closed checks or automatic blind hash refresh. The implementation audited 84 descriptors / 132 digest lines for P2 and 40 descriptors for P4; no atlas/crop/geometry/identity change. Broader artwork-vs-orchestration fingerprint separation is a future improvement, not a prerequisite to every page.

## 6. Verify the actual production path

Do not reproduce historical research stages for every adopter. Validate proportionally, using the existing shared diagnostics, smoke tests and [automated Windows runner](RENDERING_GUIDE.md#automated-windows-graphical-comparison-preferred-workflow).

| Question | Minimum useful check for a new substantial prefix |
| --- | --- |
| Native path remains real | Actual authoring, layout and commands with backing off; headless owner/lease/mask rollback, generation/invalidation on real changes and unchanged input, P independence, native fallback on conflict. CI import/bake inventory. |
| Fidelity | Separate untimed reference poses: exact first/settled native vs backed at same effective layout, real operation and selection during motion, hover/press/release and actual command state, foreground animation/fault and maintenance/BACK as applicable. Preserve existing exact cases and exact untouched pixels; only existing explicitly justified 1/255 limits elsewhere. No generic tolerance increase. |
| Lifecycle | Enter/reenter/depart, same-helper transfer, real palette/projection/layout/bank changes where material, changed generation before confirmation, unsafe order and pending teardown. Check original masks, state and texture accounting restored, no stale replay. On new target use actual OS geometry transition (not just logical override) where applicable. |
| Substantial performance | Short counterbalanced A/C/C/A representative active/live workload (normal free-running physics; choose rate and motion to answer the decision, reverse contexts on second repeat), same target/revision/preferences/coverage. No timed readbacks, artificial suppression, fixed FPS or forced freeze in live test. Include real active exposure, unchanged keys, natural refreshes, p50/p95/p99/max, whole root+child draws, entry/operation-to-submission and release/memory. |
| Target adoption | Actual backend + physical extent + platform, expected native/baked coverage, visual first and settled, active and lifecycle evidence. Source-run is not export certification; headless is not graphical or GPU acceptance. Keep unsupported/unverified targets native. |

Compare frame **interval** reduction and achieved FPS, not just FPS ratios. Record actual simulated seconds/publications/query counts, motion/fault exposure, equal authoritative starts, native/retained state in deterministic parity. Different free-running live end digests can be valid if exposure differs; do not claim matched simulated work merely from requested rate. Use raw per-block means and percentiles with correct denominators (averaging block percentiles is descriptive, not pooled). Inspect repeat control drift, active-only intervals, dirty/following gaps and maxima, memory release/hits/refreshes. Frame-start gaps include simulation, preparation and backend work; not GPU durations. Engine texture counters are accounting, not driver residency. No FPS target or draw threshold is universal. A suggested 20% representative interval reduction was used for P3; owner explicitly accepted P4 Electrical below it. A useful smaller gain with correct lifecycle and little extra complexity may warrant retention, but say so explicitly; reject sustained correctness issues, costly misses/hitches, memory growth or idle-only gains. Do not run repeats simply to chase a round number.

**Reusable fixtures** (from repository root, pinned Godot console executable, native fullscreen amber, uncapped/VSync off, close other instances). Specific commands below are reference tools, not compulsory repetitions and not benchmarks of arbitrary new pages. Adapt the existing workload/adapter instead of inventing new infrastructure.

```powershell
# Laptop paired production COMMS / Electrical, respectively:
.\benchmarks\tools\run_render_comparison.ps1 -GodotExe $godot -SharedTier Comms -RetainedProduction
.\benchmarks\tools\run_render_comparison.ps1 -GodotExe $godot -SharedTier Comms -RetainedElectrical
# Desktop P5 actual production helper in standalone diagnostic host:
& $godot --path the-bunker-game --rendering-method gl_compatibility --rendering-driver opengl3 --render-thread safe res://tests/shared_graphics_compare.tscn -- --shared-tier=comms --retained-portability-compare
```

```bash
# Cyberdeck P5 (use actual installed Godot 4.7.2 ARM64 executable)
godot --path the-bunker-game --rendering-method gl_compatibility --rendering-driver opengl3_es --render-thread safe res://tests/shared_graphics_compare.tscn -- --shared-tier=comms --retained-portability-compare
```

Standalone diagnostic writes normal JSON/TXT under benchmarks/results; keep actual interrupted receipts and errors. The supplemental `--retained-portability-resize-only` arg (alongside P5) runs only native-control and retained window round trips and exact endpoint checks. Use only if resolving a meaningful resize blocker. Original full gates are unchanged. Headless checks validate plan/ownership; Windows runner additionally has completion/log and sample validation. Direct standalone results do not have a separate Windows sampler receipt.

## 7. Measured evidence and current activation

### Production status — do not confuse evidence with enablement

Ordinary session B / launch user arg `--retained-backing` currently admits only **standalone fullscreen 1366×768 Compatibility ANGLE**, authored COMMS/Electrical, no interfering isolation/profile/capture. Default off, nonpersistent, P independent. Desktop GL Windows 2560×1440 and Linux ARM64 GLES 1024×600 are admitted **only** by the real standalone comparison host with P5 argument. Unsupported size/windowed/embedded/headless/native-ineligible cases stay native. No new game configuration is enabled by documentation. Any expansion or changing the default requires a separate owner disposition and policy change. No new source or export verification is implied.

### Why the approach was chosen (research PRs #99–100)

The PR #99 headless probe found OrderedBody only 1/600 idle draw frames and zero in a dual traffic burst, vs TrafficEffects 150/600 at 1×; this established potential, not GPU benefit. Real laptop tests (Godot 4.7.2 Compatibility, N4200/HD505 ANGLE D3D11, fullscreen 1366×768, amber, uncapped) then established:

| Experiment | Measured result | Engineering implication |
| --- | --- | --- |
| [G1 frozen same picture](../../benchmarks/results/profile_2026-12-15T15-36-11_8720_79689829.json) | Mean of two pass medians: production 19.61 ms, one flat image 3.04, 1,920 compatible rects ~1 draw 3.87, same rects split into 320 draws 11.85. Exact pixels. | Batching matters, but production is ~7.76 ms slower than split despite similar draw count. Draw totals alone are not a cost model. |
| [G3 opaque prefix](../../benchmarks/results/profile_2026-12-15T16-18-44_2440_76610541.json) | Mean interval direct 20.60 ms, omit prefix 14.24, warm replay 14.31, refresh every frame 22.39. Whole draws 342→205; replay recovered ~99% of omission saving, exact pixels, +8.004 MiB released. | Warm backing eliminates expensive repeated submission; continuous repaint loses to direct. Omission is intentionally different artwork and only a diagnostic. |
| [G4 active pilot](../../benchmarks/results/profile_2026-12-15T16-38-32_7924_115356820.json) | Controlled 1× idle 46.57→67.11 FPS, dual traffic1 37.03→51.63, traffic5 31.86→44.14, still ~100 ms p99 at 5× and zero traffic updates. | Useful active evidence, but combined report incomplete due navigation fixture failure; [separate navigation check](../../benchmarks/results/profile_2026-12-15T16-46-57_13780_26379538.json) passed. Native entry/selection remained costly. Production uses actual free-running physics and safer native-on-miss. |

### P3–P5 actual production comparisons

Arithmetic means of two active blocks for each treatment; five-second ordinary physics, reversed contexts, VSync off. Laptop uses accepted shell 12/12 + COMMS 20/20 with 30 native cap roles; desktop/cyberdeck shell 12/12 + **COMMS 0/20 native fallback** with all native caps, unchanged across each pair. The original P5 top-level shell-policy label misreported 20/20; actual coverage receipts are authoritative. Compare within each pair, not across hardware/coverage. Desktop numbers are uncapped software throughput, not monitor refresh.

| Target and workload | FPS direct → backed | Mean interval reduction | Mean p99 ms direct → backed |
| --- | ---: | ---: | ---: |
| Laptop COMMS idle1 | 43.10 → 59.54 | 27.6% | 42.37 → 37.83 |
| Laptop COMMS traffic1 | 34.89 → 47.89 | 27.2% | 97.27 → 65.55 |
| Laptop COMMS traffic5 | 26.39 → 36.98 | 28.6% | 113.12 → 101.19 |
| Laptop Electrical healthy1 | 60.11 → 75.11 | 19.962% | 28.96 → 24.57 |
| Laptop Electrical fault5 | 54.61 → 66.37 | 17.709% | 37.90 → 36.28 |
| Desktop GL COMMS traffic1 | 926.38 → 1373.86 | 32.60% | 2.08 → 1.34 |
| Desktop GL Electrical fault5 | 1578.50 → 1838.74 | 14.15% | 1.24 → 1.02 |
| Cyberdeck GLES COMMS traffic1 | 60.28 → 75.09 | 19.71% | 48.21 → 44.23 |
| Cyberdeck GLES Electrical fault5 | 58.38 → 72.24 | 19.18% | 37.79 → 35.00 |

All ordinary matched scene parity/operation/entry/transfer comparisons exact (max channel delta 0). Equal authoritative starts and similar actual exposure; P5 desktop second native fault block 24 vs 25 simulated seconds, not all live end digests equal. Motion-only refreshes zero, one confirmed Electrical fault5 capture per active block for a real changed geometry commit, P3 idle one per block, one selection capture in matched command test. >99% replay on representative backed P4/P5 blocks; no timed lease fallback. All measured departure memory released: laptop +8.004 MiB, desktop +28.125 MiB, cyberdeck +4.6875 MiB engine texture accounting. Approximate per-target storage depends on backend format; not a universal reservation or physical VRAM measurement. No second surface for a second instrument. Measured ordinary draw reductions exemplify the change: P3 COMMS traffic1 ~382→230, P4 Electrical fault5 270→196, P5 desktop COMMS ~465→278, cyberdeck Electrical 305→196.

| Evidence / disposition | Source |
| --- | --- |
| **Laptop accepted opt-in**: P3 tested bda1eab, matched normal live COMMS, exact first/settled selection and command, palette, logical projection and B/P release. P4 tested 9ab7bf1, same helper transfer to Electrical, exact flow/fault/failed OPEN/maintenance, owner accepted useful improvement below 20%. Physical laptop OS resize/export not certified by these runs. | [P3 raw](../../benchmarks/results/profile_2026-12-15T18-26-25_10312_121096673.json), [P3 accepted Windows receipt](../../benchmarks/results/render_sampler_20261215T182329780Z-9276.json), [P4 raw](../../benchmarks/results/profile_2026-12-15T23-12-28_8156_82471304.json), [P4 accepted Windows receipt](../../benchmarks/results/render_sampler_20261215T231010620Z-9276.json) |
| **Cyberdeck complete source diagnostic**: tested 84646be on Mali-T860 Panfrost GLES / ARM64 X11; exact normal checks and actual 1024×600→864×510→1024×600 transition, exact native fallback, recovery and release. Recommend opt-in retention; both mean reductions marginally under suggested 20%, no export proof or ordinary admission expansion yet. | [P5 cyberdeck raw](../../benchmarks/results/profile_2026-12-16T00-09-50_2647_101080472.json) |
| **Desktop timing and ordinary parity supported, physical-resize acceptance qualified**: tested 84646be on RX 9070 Windows GL. Actual 2560×1440→2400×1350→2560×1440, exact unsupported-window fallback and restored native vs backed, correct lease, state, masks, release. Original full report interrupted solely on pre/post cross-resize max delta 1. Supplemental tested 9d419c4: independent native-only round trip differed by 1/255 at 56 pixels, zero over 1; retained cycle pre/post exactly matched, control windowed/after exact, same state/geometry, but initial control-vs-retained endpoint delta 1. Strict supplemental gate still rejected. Native resize can itself produce drift; not sufficient to certify strict every-endpoint equality or attribute every pixel to native variation. No observed larger or stale backing defect. Keep desktop diagnostic/native in ordinary game rather than relabel a failed gate. No third test absent a new actionable question/owner decision. | [P5 desktop raw](../../benchmarks/results/profile_2026-12-16T00-01-23_4208_52057819.json), [supplemental raw](../../benchmarks/results/profile_2026-12-16T00-33-57_11868_8554668.json) |

**Limits that matter in future development:** P3 heavy laptop traffic still ~37 FPS and ~101 ms p99, even with no timed refreshes. Native COMMS entry ~0.6–0.7 seconds and selection ~150 ms are not solved; backing acquisition adds readiness work after native first frame (P3 ~55–58 ms). P3 idle dirty intervals ~49–52 ms, Electrical P4 ~42–45 ms, P5 cyberdeck Electrical ~18–26 ms; native+child miss includes other work, not isolated capture GPU cost. Cyberdeck COMMS max intervals rose to ~125.5–128.5 ms from ~116.7–118.2 ms across both repeats, despite improved p95/p99 and zero timed refresh. P5 cyberdeck actual COMMS active intervals still average ~16.9 ms, not a guarantee of locked 60 FPS. Electrical fault tails vary. Gains apply only to tested workloads, not every palette, layout, later feature density, driver, CPU/GPU or packaged build. Ordinary source-run performance alone is not activation approval.

### P7 — incremental value of COMMS offline banks

[Raw JSON](../../benchmarks/results/profile_2026-12-16T00-59-38_9860_99815006.json) / [TXT](../../benchmarks/results/profile_2026-12-16T00-59-38_9860_99815006.txt), tested `ef4cba6`, [Godot CI passed](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/actions/runs/49688076723). Complete `comms-retained-bank-policy-v1` on the laptop, same 1366×768 fullscreen amber Compatibility ANGLE, uncapped, normal physics dual HF/VHF 1×. Eight 5-second blocks A/B/C/D/D/C/B/A, two repeats (no timed readbacks); separate frozen command/pose and entry/reentry checks. Both COMMS banks switch together before construction (matrix certified over static register). Actual shell 12/12 and native grouped caps fixed; bank-on 20/20, bank-off no controller/profile/replay (not a failed request or global P). Compare arithmetic means of the two blocks; entry times are separate two-visit means in the same process, not cold boot or GPU-only time. MiB are engine texture accounting relative to HOME.

| Treatment | FPS (repeat 1 / 2) | Mean FPS | Mean gap ms | p95 / p99 ms | Whole draws/frame | First / ready ms | Extra MiB |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| A direct baked | 36.40 / 31.32 | 33.86 | 29.70 | 42.40 / 89.98 | 380.87 | 551.76 / 574.17 | 4.83 |
| B direct native | 29.91 / 26.70 | 28.30 | 35.45 | 44.28 / 97.18 | 464.71 | 476.67 / 504.55 | 0 |
| C retained baked | 50.27 / 45.82 | 48.05 | 20.86 | 32.74 / 62.15 | 229.05 | 549.00 / 603.01 | 12.84 |
| D retained native | 42.75 / 42.94 | 42.84 | 23.34 | 32.64 / 68.14 | 276.00 | 463.26 / 528.62 | 8.00 |

- Retention without banks B→D: +51.38% FPS, −34.15% mean interval, −29.88% p99. Retention on accepted banks A→C: +41.90% FPS, −29.78% mean interval, −30.93% p99. Retained native D beats direct baked A by +26.54% FPS, −21.42% mean interval and ~45.55 ms faster ready.
- Offline banks without retention B→A: +19.63% FPS, −16.21% mean interval. Incremental banks with retention D→C: +12.15% FPS, −10.64% mean interval, −8.79% p99, −17.01% whole draws. The incremental FPS advantage appears in both repeats, though p95 is essentially tied and mean max gap is slightly worse with C than D (110.80 vs 107.73 ms). Both C/D remain below locked 60 FPS. C costs ~74.39 ms additional ready time and +4.83 MiB relative to D; the two baked visits' controller acquisition totals ~82–85 ms. Do not infer a general entry benefit from baking.
- Each start digest matches; 4 query commands and both actual moving pulse streams per block, about 1.34–1.42 seconds active exposure. Seven blocks advanced 5 simulated seconds/9 publications; B repeat 2 advanced 4/8. End digests differ with ordinary free-running scheduling. The result is a short representative active workload, not equal-duration forced end-state equivalence or statistically robust across all contexts.
- All six matched pose/selection/command frames and both navigation references within each bank state are exact (0 channel delta); cross-bank native references max 1/255 in all eight frames with matching frozen authoritative state. Whole-frame screen passes, not fresh per-bank certification. Both retained treatments had zero timed captures or fallbacks, 910 resident hits across 914 sampled frames; no motion-only regeneration. Real selection confirmed one capture; real heater command needed none. Selection first redraw ~141–158 ms (one check per treatment); ready ~196–215 ms. Do not claim a sustained dirty/miss cost advantage from this traffic workload. All eight entry/exit checks restored the exact HOME texture accounting, masks/state and correct ownership.
- **Interpretation:** retention and offline banks are complementary, not interchangeable, and an eligible dense prefix often deserves first consideration in new work. Existing COMMS banks add measurable value to actual retained play and also help ordinary direct fallback; recommend preserving them. Future bank selection should weigh the *incremental* effect with the intended runtime path, exact fidelity, entry, misses, memory, target coverage and maintenance. No new bank is automatically necessary because a surface can be baked. Do not extrapolate this combined-bank laptop result to other pages, targets, palettes, refresh-heavy workloads or packaged builds, nor remove installed assets or expand B eligibility. This evidence supports a proposed policy refinement, not a change to the owner-directed routine or game activation until agreed.

The JSON is authoritative: the generic TXT banner still prints historical warmup/duration wording and zeros for unrelated generic counter columns; use the explicit fixture/sample and root/child/whole counters in the JSON rather than these TXT defaults. No additional full benchmark or repeat for the settled COMMS incremental question.

## 8. Further work and research archive

**Apply the pattern first when developing the next dense instrument.** Logistics has likely candidates (header/infrastructure before moving effects), but preserve the exact authored order and quantify benefit; not an approved migration. Service/Reclamation use existing regional geometry and moving actors; choose only an eligible expensive prefix. DATA/SOFTWARE should keep controls, media and independently moving bay/arm stages; do not capture moving ancestors. SAT CTRL retain accepted banks and sky/track ordering, consider stationary face only if warranted. NETWORK retain terrain/atlas/culling and moving/panning layers; do not generalize a full-map backing. MAIN and small cheap screens can remain native.

Separate residual problems: source construction and initial bank acquisition, synchronous readings/publication, selection and motion. Existing profiler/scopes should distinguish these. The historical hypothesis of repeated antialiased HF/VHF arc polygon buffers remains unproven; only a specific residual-cost measurement (identical retained-command vs actual wave redraw, publications held fixed) warrants persistent geometry work. A second backing surface, pooling, engine/backend changes, bank retirement, source identity refactor and export verification are separate decisions. The method is deliberately not universal or mandatory across already working pages.

**Preserve provenance, do not read experiment diaries during routine implementation.**

- [PR #99 original engine analysis, headless probe and hypotheses](../research/RASTER_RETENTION_INVESTIGATION.md) (immutable original: [2512c18](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/blob/2512c18ca5dd2b50afdf594ae17c97ed41730439/docs/research/RASTER_RETENTION_INVESTIGATION.md)).
- [PR #100 final architectural review and research receipt index](../research/INTERFACE_RENDERING_DECISION.md) ([c875a5c](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/blob/c875a5c5f97115d16b182924ce531c5c179aaaf3/docs/research/INTERFACE_RENDERING_DECISION.md)); old pilot's mutation-before-validation, old same-frame replay and last-mode behavior are not production instructions. [PR #100 description](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/pull/100) contains G0–G4 experiments/commands.
- [Archived P0–P5 detailed integration/evidence before consolidation](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/blob/c2640a11d515ff4185d354afc2caf8a01952dcf6/docs/engineering/RETAINED_BACKING_INTEGRATION.md), [archived temporary handoff](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/blob/c2640a11d515ff4185d354afc2caf8a01952dcf6/docs/engineering/RETAINED_BACKING_HANDOFF.md), [PR #101 review and checkpoints](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/pull/101). Preserve all raw reports, including interrupted tests; use pinned historical source/revision, not old next-step instructions. The prior P0–P5 section-by-section IDs, CI, metrics, and bake audit are preserved there rather than repeated as another active contract.
- [General rendering guide](RENDERING_GUIDE.md) owns broader native/geometry and workflow guidance; this playbook owns opaque-prefix authoring, real helper integration, evidence and its limits.
