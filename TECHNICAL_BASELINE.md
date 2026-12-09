# Technical baseline

This document records the intended development environment, target platforms and hardware considerations. It is a practical engineering reference, separate from the creative principles in DESIGN_PRINCIPLES.md.

## Engine and platforms

- Game engine. The project declares Godot 4.7 features, uses the GL Compatibility renderer and is implemented in GDScript. The regression baseline pins Godot 4.7.2 stable. Individual editor builds are unrecorded.
- Primary desktop target: Windows, x86-64.
- Low-end target: the owner's DFCD cyberdeck, running Debian Linux on ARM64.

## Cyberdeck

The cyberdeck is built around a Radxa ROCK 4 SE single-board computer, with an RK3399-T processor and Mali-T860 integrated graphics. Its native display resolution is 1024 × 600.

The device has a touchscreen, physical keyboard, trackball and programmable physical interface buttons. Consider these input options when designing the interface; do not assume a large desktop display or conventional mouse-only interaction.

The cyberdeck's limited CPU and GPU performance should inform technical decisions. Compatibility and actual performance must ultimately be established through testing on the hardware, rather than inferred from desktop testing.

## Supported display resolutions

| Device | Native target resolution |
| --- | --- |
| Cyberdeck | 1024 × 600 |
| Laptop | 1366 × 768 |
| Desktop | 2560 × 1440 (1440p) |

The interface should remain usable and legible at all three resolutions, accounting for their differing aspect ratios. Avoid fixed layouts that clip controls or information on smaller displays. The cyberdeck's native resolution is the minimum intended layout target, not a requirement that all platforms use an identical layout.

## Low-end support and development priorities

The cyberdeck is the intended low-end hardware target, but its limitations must not unnecessarily constrain the development of the game as a whole.

Prefer shared game logic and adjustable presentation or performance settings where practical. If meaningful features, simulation complexity or technical requirements make full-featured operation on the cyberdeck impractical, a separate reduced-feature or optimized cyberdeck edition is an acceptable option.

Raise substantial compatibility or performance trade-offs with the owner before removing features, reducing simulation fidelity or restricting the main desktop edition. Do not silently compromise the general game to meet the low-end target.

No fixed general performance budget, frame-rate target or requirement to maintain separate editions has been established. For planned terminal suspension, a provisional feasibility objective is to advance ten simulated hours in less than 30 real-world seconds on the owner's low-spec laptop (including normal suspension overhead). With the current one-second coordinator, ten hours involves 36,000 synchronization boundaries (more than 1,200 per wall-clock second before overhead); this is not a requirement for each owner to execute full work at every boundary, nor a constraint on future boundary-aware multi-second advancement. The ROCK 4 SE remains a low-end target, but acceptable suspension duration and any hardware-specific compromises are to be evaluated on actual hardware. Preserve correct simulation results and responsive interruption on all targets; this objective is not a measured result or permission to reduce simulation fidelity. See the [simulation development contract](ARCHITECTURE.md#simulation-development-contract) and [terminal suspension design](ARCHITECTURE.md#terminal-suspension-agreed-gameplay-direction-not-implemented). Substantial new or revised features must consider cumulative recurring work over hours and worst-operation latency, not merely interactive FPS. For scale, an additional 0.1 ms of work each simulated second adds 3.6 s to a ten-hour advance if the one-second cadence is retained. Use representative short measurements in development and integrated long advances at milestones; the shared target is not a fixed per-owner budget, hardware-dependent CI gate or prerequisite to new gameplay.

### Simulation advancement baseline

Latest measured ten-hour electrical checkpoint: the consolidated electrical hybrid pilot at `1bdbf8f869e0ffef9cf4d28d52bb8b75fc5599e0`, Windows Intel Pentium N4200, Godot 4.7.2. The first pilot is complete. These measurements are evidence for the [simulation development contract](ARCHITECTURE.md#simulation-development-contract), not universal performance requirements or permission to simplify gameplay.

| Electrical checkpoint / workload | Result |
| --- | --- |
| Ten-hour nominal headless bulk | 145.324 s conditional vs 168.032 s unconditional (13.51% less wall time; exact final state and electrical forecast match) |
| Initial historical ten-hour checkpoint | 179.698 s; current conditional run is 19.13% shorter, subject to cross-revision variability |
| 600 s nominal same-build comparison | Approximately 12% less wall time; 600/600 reused in the instrumented run |
| 600 s distress repeated comparison | No reproducible material wall-time penalty; 22 reuse / 578 fallback intervals in the instrumented run |
| Provisional ten-hour suspension objective | Less than 30 s including normal suspension overhead; approximately 4.84x that measured raw throughput still needed |

See the [final ten-hour checkpoint](#final-ten-hour-nominal-checkpoint) and historical measurements for revision identity, full precision and limitations. The current coordinator still executes ordered one-second intervals; conditional electrical solving, narrow observation and power-coordination paths are implemented. Terminal suspension, actual wake responsiveness and analytical/global interval skipping are not implemented. Further optimization is driven by concrete new features and measured bottlenecks, not obligatory migration. ARM64/cyberdeck performance is not established by laptop results.

#### Current reproducible benchmark commands

Run from the repository root after import with the pinned engine (PowerShell; set `$godot` to the Godot console executable). The [headless benchmark](the-bunker-game/tests/suspension_benchmark.gd) supports nominal, active, remote, network and distress cases.

```powershell
# Compare advancement partitions, including publication and sliced execution.
& $godot --headless --path the-bunker-game --script res://tests/suspension_benchmark.gd -- --seconds=600 --case=nominal --mode=all
# Raw throughput, and paired electrical reference comparison.
& $godot --headless --path the-bunker-game --script res://tests/suspension_benchmark.gd -- --seconds=600 --case=nominal --mode=bulk --export=1
& $godot --headless --path the-bunker-game --script res://tests/suspension_benchmark.gd -- --seconds=600 --case=nominal --mode=bulk --solver-compare=1 --export=1
# Profile actual execution and solver outcomes.
& $godot --headless --path the-bunker-game --script res://tests/suspension_benchmark.gd -- --seconds=600 --case=distress --mode=bulk --solver-compare=1 --profile=1 --export=1
# Milestone only: long same-build comparison.
& $godot --headless --path the-bunker-game --script res://tests/suspension_benchmark.gd -- --seconds=36000 --case=nominal --mode=bulk --solver-compare=1 --export=1
```

The paired option is bulk-only; it measures conditional and unconditional electrical paths separately from the same reference-prepared fixture, checks final persisted station state and electrical forecast outside timing, and exports separate reports. It does not independently verify every new owner or all intermediate transitions. The active case exercises a satellite diagnostic upload and HF query; historical reports may refer to a retired native CSV download. Historical active workload measurements involved different work; do not compare them directly as a measured speedup. Preserve the historical reports.

### Simulation profiler

The opt-in development profiler instruments owner-local simulation boundaries in `simulation/debug/`, with explicit attachment to a station and its electrical owner. Timing is off by default, is not persisted or used in model decisions, and does not change the existing integration cadence. Measured scopes include station steps, demand/readiness, electrical solve and resource work, diagnostics/history, external infrastructure, HF/satellite/network and logistics advancement, observations/alerts and synchronous readings publication. Nested inclusive/exclusive timing separates child work from its caller; exclusive percentages are of total measured scope time, not total wall-clock or rendering time. Invocation counts, means, maxima, step percentiles (first 36,000 samples), slowest ten step timestamps and frame-start gaps are retained in bounded aggregates. Interactive measurements include ordinary command-triggered measured work and synchronous instrument updates, not GPU rendering times or every uninstrumented operation.

Use CONFIG → DEBUG → PROFILER for an interactive capture or controlled benchmark. Workload choices share the headless fixture definitions: nominal, active HF query/satellite diagnostic upload, remote (real WX-01 document partially receiving through a verified HF ground route), network (concurrent verified HF and SAT-02/LEO-010 weather routes), and electrical distress (explicit geothermal derating and low primary battery energy). All routed fixtures use production topology, catalogue, validated station commands and actual exchanges, not preseeded evidence. Preparation is outside measured execution; fixture setup fails if the intended state is not reached. A remote acquisition can finish during a run and an orbital route can expire; these are finite representative scenarios, not constant saturated stress tests. Controlled durations: 60, 600, 3,600 or 36,000 simulated seconds. The graphical runner advances single seconds with a 12 ms target wall-time batch budget, leaves the live station paused, and compares exported state and the derived electrical forecast to an independent uninstrumented single-step reference using unconditional electrical solving; setup, reference execution and reporting are excluded from measured wall/work times. This checks the measured path against the reference at the final boundary, including profiling noninterference and conditional electrical equivalence, not equivalence across different partitions or correctness of every gameplay feature. Cancelled or failed setup/verification is reported as such, never as a successful equivalence test. Individual operations and fixture preparation can still block; a wall-time batch budget is not a hard latency bound.

Use TIMINGS OFF for an uninstrumented graphical comparison. Compare identical workloads, duration, instrumentation setting and rendering settings. Graphical wall time includes scheduling and VSync/FPS cap effects; work time measures execution of batches. Interactive work time is the sum of measured exclusive scopes, rather than a whole-run CPU total. For raw headless throughput use the current benchmark commands above; for a detailed headless profile and report:

```powershell
& $godot --headless --path the-bunker-game --script res://tests/suspension_benchmark.gd -- --seconds=600 --case=nominal --mode=single --profile=1 --export=1
```

The existing comparative modes and synthetic wake probe remain available; `--profile=1` is optional and `--export=1` writes timestamped reports. The graphical profiler's isolated single-step batches omit the illustrative wake polling included in the original headless sliced workload. Do not compare their timings as if the work and frame scheduling were identical.

Export JSON/TXT from the GUI to [benchmarks/results](benchmarks/results/README.md) in a detected checkout, or the user's writable data directory for exported builds. Reports contain aggregate timing and engine/host metadata, not gameplay saves. Revision identification is best-effort from local Git HEAD (including loose/packed refs and linked worktrees); it may still be unknown outside a checkout. Annotate exact tested commit/local changes when contributing results. Commit selected result files manually. No timing threshold is a CI gate. Station and interface smoke coverage exercises equivalence, capture lifetime, reference verification, cancellation, isolation and report export without asserting wall-clock thresholds. Windows graphical captures and headless laptop comparisons have been performed; see the historical measurements below. Subjective ARM64 exported-build rendering acceptance is recorded below; instrumented cyberdeck overhead and simulation throughput remain unverified.

#### Graphical performance comparisons

For substantial custom presentation work, apply the [presentation development contract](ARCHITECTURE.md#presentation-development-contract). Compare the effective rendering path, engine/backend, host, actual display configuration, palette, VSync and frame cap, initial state and representative workload. A capped FPS reading cannot establish headroom; use controlled uncapped comparisons when appropriate as well as normal capped operation. Inspect frame-start gap percentiles, counts and worst gaps, distinguish first/repeated entry and sustained operation, and verify fine geometry, lettering and interaction visually at target resolutions. Prefer short comparable captures; repeat anomalous or small differences and use reproducible workloads for scaling or consequential architecture selection. Assess representative future equipment/text density, simultaneous changes and update frequency, not just today's static diagram. Verify low-resolution behavior and actual target hardware before declaring compatibility; headless CI verifies correctness, not graphical parity or hardware performance.

Use the existing opt-in profiler and preserve selected raw JSON/TXT reports with exact revision and settings; no host timing threshold in CI. Separate authored collection, preparation, resource construction and draw-list replay where material; count actual reuse, changes and submissions, and compare combined inclusive/exclusive work without double-counting nested scopes or mistaking moved work for savings. CPU draw-callback scopes measure command construction, not GPU rendering or actual present latency. Viewport canvas counters describe that viewport, not total work across other targets; command counts, rendered primitives, vertex/index counts and GPU draw calls are different measures. Report unsupported/stale counters as unavailable; reported viewport texture dimensions and item screen transforms do not necessarily establish physical framebuffer dimensions. Category omissions are diagnostic only and can change batching and overdraw; their frame-time differences are not additive or permission to reduce visual quality. Capture-only instrumentation is not normal-path cost; compare matching instrumentation and uninstrumented behavior when relevant. Distinguish retained authored/prepared work from actual avoided submissions; redraw callbacks may include empty or fallback passes. Normalize totals by comparable duration and workload where appropriate, and compare complete affected paths rather than unrelated callback means. For regional comparisons verify exact ordered source, affected regions, transformed geometry, text, resource lifecycle and representative local/broad transitions. A qualitative exported-build acceptance test is appropriate for the primary cyberdeck when quantitative comparisons already establish the candidate on other hardware; use targeted profiling if a material problem appears, and state what remains unmeasured.

**Unattended logistics workload benchmark:** CONFIG → DEBUG → LOGISTICS BENCH runs sixteen cases on detached scenario stations: overview, Reclamation, Warehouse and Service Center, each nominal/active at 1× and 5×. Nominal restores the shared fresh station snapshot; active builds material fulfillment plus two actual retrievals, seeded Reclamation processing, continuous Warehouse traversal loop, or mixed fleet plus two actual retrievals respectively. Use current effective FPS cap, VSync, resolution and palette; 2 s warmup / 10 s sample per case. Record mean FPS, frame-gap percentiles/worst gap, sparse root canvas counters, actual simulated seconds and pre-warmup/end compact traffic observations in JSON; these finite workloads need not remain continuously active. No owner timing instrumentation or GPU timing. Fixture setup failure interrupts rather than silently substituting idle; ESC/BACK/right-click, standalone focus loss or resizing interrupts. Restore original paused station and time rate/cap; return to PROFILER and automatically export JSON/TXT (OPEN FOLDER / EXPORT also available). Compare identical case, settings and revision and inspect actual workload coverage; capped results do not establish headroom. Headless CI validates lifecycle and fixture setup, not host performance. Use targeted logistics-only isolation later if evidence warrants it.

**Focused logistics sequences:** LOGISTICS ISOL. restores identical nominal fixtures across all four pages at 1×, temporarily uncapped, normal/frozen, two reversed-order passes. LOGISTICS TIMING preserves current cap and VSync, pairs plain/instrumented nominal/active Reclamation and Service workloads at 1×/5×, alternates pair order and attaches scopes only during timed sampling. Both use sixteen cases with 2 s warmup / 10 s sample and the same detached restoration/export lifecycle. Frozen removes simulation and publication together, not rendering; scope times are CPU work, not GPU attribution. Compare matched workloads and settings, account for host variation and instrumentation overhead, and sum exclusive scopes only where appropriate. Dedicated [material servicing CI](.github/workflows/material-servicing-benchmark.yml) covers alternating nominal throughput and repeated 2 h/10 h HND repair/restore; no wall-time acceptance threshold.

**COMMS rendering investigation (PR #83; temporary diagnostics retired):** Modernized instrumentation adds material steady presentation cost. On N4200/HD505 ANGLE D3D11, 1366×768 fullscreen Amber, VSync off, uncapped, broad isolation found FULL 36.14 FPS / 27.526 ms median / 429 draws and complete instrumentation omission 61.81 FPS / 16.173 ms / 229 draws. Constituent isolation found FULL 36.48 FPS / 27.444 ms; native digit regions 38.61 / 25.873 (identical counters); skin omission 46.01 / 21.594; conventional lettering omission 41.66 / 23.921; segmented cores 38.95 / 25.492; halos 37.14 / 26.669; complete omission 64.35 / 15.395. Independent omissions change batching/overdraw and are not additive or GPU timings. Full-fidelity follow-up after returning to native digit regions: reference 38.89 FPS / 25.563 ms / 429 draws / 5678 primitives; bounded opaque coverage reduction 38.74 / 25.871 / 429 / 5608; direct unfitted conventional text 39.17 / 25.384 / 429 / 5678; combined 38.84 / 25.558 / 429 / 5608. No meaningful improvement within repeat spread (39.53 vs 38.24 FPS); both candidates and temporary COMMS omission/reference modes retired. Retain proven prepared compact skin paths, original native digit texture regions, masks and halos. Raw [broad](benchmarks/results/profile_2026-12-09T17-52-35_16224_170134897.json), [constituent](benchmarks/results/profile_2026-12-09T18-10-51_10920_112631334.json), [full-fidelity](benchmarks/results/profile_2026-12-09T18-25-31_10740_86384315.json) evidence preserved. These are arithmetic means of two reversed frozen repetitions, not pooled percentiles; host variation across sessions prevents attributing all FPS change to code. Matched laptop comparison completed: normal main 53.59→PR 36.13 FPS, frozen 55.01→37.55, frozen draws 252→429; other tested pages stable. [Main](benchmarks/results/profile_2026-12-09T18-48-44_3556_305438921.json), [PR](benchmarks/results/profile_2026-12-09T18-42-37_4524_305980049.json). Target 60 FPS, active workload and graphical parity remain open; owner deferred cyberdeck testing until later. No new raster cache or quality tradeoff. Use ordinary shared graphics comparison below for matched branch tests.

**COMMS panel grouping pilot (PR #83 G1/G2, measured):** [Report](benchmarks/results/profile_2026-12-09T19-13-07_10188_209829622.json), runtime `9a4a53b`, N4200/HD505 ANGLE, 1366×768 fullscreen Amber, uncapped VSync off, 16 normal/frozen reversed cases. Reference normal/frozen 37.21/38.20 FPS; caps 39.38/40.71; faceplates 39.84/40.78; combined 41.58/42.15. Frozen draws 429→412/404/387, unchanged 5666 primitives. Combined +11.73% normal/+10.37% frozen. Frozen median 25.859→23.317 ms, p99 31.775→34.263; normal p95 32.726→28.205. Entry+warmup CPU paint totals 52.67→43.37 ms, but no cap/face redraws during samples; active/interactive cost and graphical parity unverified. Retain both provisionally as comparison reference, no production default change.

**COMMS display grouping pilot (G3, measured):** [Report](benchmarks/results/profile_2026-12-09T19-35-10_12148_210012062.json), runtime `66636bc`, same laptop/settings, protocol `comms-display-grouping-v2`, all 16 cases complete. G1/G2 reference normal/frozen 41.07/42.55 FPS; header 43.35/44.20; supply 41.72/43.48; displays 44.64/45.29. Frozen draws 387→377/379/369, unchanged 5666 primitives; combined +8.68% normal/+6.42% frozen, median 23.512→21.973 ms. Normal header callback 7.102→1.896 ms with 10 foreground callbacks/zero grouped skin callbacks. Supply/cap/face unchanged throughout samples; active/interactive cost and graphical parity unverified. Retain both provisionally as reference.

**COMMS body grouping pilot (G4, retired):** [Report](benchmarks/results/profile_2026-12-09T19-45-34_10468_209931423.json), runtime `df16c9d`, 16 complete cases. G1–G3 reference 40.37/42.32 normal/frozen FPS; bays 41.76/43.33; registers 41.83/42.27; both 42.20/43.06. Frozen draws 369→364/369/364, unchanged 5666 primitives. Bay benefit small relative to complexity/repeat spread; register no draw savings. Both retired, exact pre-G4 body painter and invalidation restored; raw evidence retained.

**COMMS atlas compatibility pilot (G5, measured):** [Report](benchmarks/results/profile_2026-12-09T19-59-40_4188_209892731.json), runtime `4e9f5c8`, 16 complete cases. G1–G3 reference 43.82/44.35 normal/frozen FPS; shared 42.68/43.65; punctuation 44.62/45.30; both 44.75/45.55. Frozen draws 369→369/339/339, unchanged 5666 primitives. Same-atlas punctuation removes 30 draws, modest FPS effect relative to repeat spread. Shared pool 7→3 unique textures across six surfaces, five supplies share metric (5,9,1); frozen supply inclusive paint 34.570→12.049 ms at 11 calls. Resource sharing is a construction optimization, not demonstrated steady FPS gain.

**Consolidated COMMS matched laptop results and timing diagnostic:** [Main](benchmarks/results/profile_2026-12-09T20-17-01_15724_304989319.json) (2a0e539) / [PR](benchmarks/results/profile_2026-12-09T20-23-45_12224_306026333.json) (dd2ff71; game tree identical to passing 63febb3). All 24 cases each; normal 55.194→43.989 FPS, frozen 56.915→45.222 FPS; frozen p50 17.370→21.906 ms; 252→340 draws, 1056→1993 objects, 3205→5666 primitives. Other screen counters effectively unchanged, session FPS variation. Consolidation preserves pilot benefit; still 5.239 ms above 60 FPS median budget. Opt-in `tests/comms_render_timing.tscn` protocol `comms-viewport-cpu-v1`: real COMMS, same fixture/preferences, timing OFF/ON × normal/frozen × reversed two passes, 2 s warmup/10 s sample. CPU viewport elapsed sampled on distinct observed drawn-frame counters, positive finite observations only; report invalid/duplicate counts and no percentiles if unavailable. Delayed backend timing observations are not synchronized per-frame decomposition; no GPU timestamp query or subtraction. Compare OFF/ON frame intervals to establish instrumentation overhead. `tests/comms_etw_capture.tscn` protocol `comms-etw-frozen-v1`: same unmodified renderer, one 2 s warmup/30 s frozen sample, timing disabled, process ID and UTC Unix sample bounds for external Windows ETW. Matched diagnostic-only branch `diagnostics/comms-render-timing-main` based on pinned main; no production renderer changes in diagnostic. Run both branches under the established laptop settings. Do not commit raw ETL traces (large and may contain unrelated system activity); export relevant process-filtered timing summaries or screenshots. See rendering guide for trace collection.

**COMMS consolidated native instrumentation (PR #83):** G1–G3 and G5 enabled in ordinary COMMS; one authored cap bank, one faceplate bank, header construction layer and five-window supply housing bank, independent live value painters. Layout/projection/appearance eligibility controls external paint ownership; invalid plans or unsupported scale return paint to local native controls. App-owned bounded immutable digit mask pool (24 entries, per-surface 8 retained references), exact nearest-filter same-atlas punctuation; original digit geometry, halo, slash, native fallback and body painter unchanged. G4 and rejected candidates removed; historical raw reports retained. Standalone experimental panel comparison retired; run ordinary `tests/shared_graphics_compare.tscn` on main and PR under same settings. Need graphical parity, native input/held identity, active 1×/5× workload and target verification. Existing laptop best candidate frozen median 21.781 ms still above 16.667 ms. Engine timing audit: Godot Compatibility GPU timestamps are collected only for GLES-over-desktop-GL; ANGLE laptop cannot supply valid GPU execution timestamps via viewport API. CPU viewport timing includes driver work/waits, not exclusive submission time; do not subtract from frame interval as GPU timing. No raster cache or MFD change. CPU/GPU attribution remains open; use controlled external GPU/CPU trace or explicitly qualified engine CPU diagnostic, not another speculative geometry pass.

**Broader graphical isolation:** CONFIG → DEBUG → GFX ISOL. runs a short unattended sequence on a fresh isolated idle station. Each case restores the same authoritative snapshot, uses 1× and retains current display/palette/VSync settings. The sequence temporarily sets the effective FPS cap to 0 (uncapped), records it and the original cap, and restores the exact original effective cap/debug override on completion or interruption; saved preferences are untouched. Disable VSync separately if headroom is required. Normal/frozen pairs cover warehouse, Service Center, Electrical, COMMS and Reclamation. The retained 14 cases include normal/frozen Reclamation and a frozen repeat. Reclamation's temporary omission, alternate renderer and stress cases are retired; their evidence remains below. The warehouse diagnostic includes a frozen native-rail reference to compare the imported rail atlas on the same host, and the full frozen warehouse repeats at the end for drift. The four investigation-only omission cases were retired after acceptance; their historical reports and measured results below are preserved. A frozen native-lettering reference compares the original interleaved fixed captions against grouped native fixed-caption submission with the rail atlas unchanged. Reports identify actual rail and lettering backends. After 1.5 s settling and 5 s sampling per case, record mean FPS, steady frame-gap percentiles, sparse viewport canvas counters and actual elapsed simulation time, without attaching timing instrumentation to owners. Freeze both advancement and publications, not rendering. ESC/right-click/BACK cancels; standalone focus loss or resize interrupts the sequence. Completion/cancellation restores the original paused station and time rate, returns to PROFILER and automatically exports JSON/TXT. This is diagnostic only; not a new renderer, GPU timing measurement, active-traffic workload or hardware CI gate.

#### Shared-instrument branch comparison (diagnostic scene)

Open `the-bunker-game/tests/shared_graphics_compare.tscn` in Godot and run **Current Scene (F6)** as a standalone window, or launch the scene directly with the pinned Godot executable. This does not open or modify a gameplay save. The ordinary runner/scene is now available on main and PR #83; the temporary COMMS-only component modes have been retired and the runner is identical to main. Historical Warehouse evidence used `feature/warehouse` and `benchmark/shared-graphics-main` (base `2e0254ad`); do not merge that historical diagnostic branch. Use matching saved resolution/palette/FPS-overlay preferences, ideally the laptop's 1366×768 amber fullscreen; the runner sets uncapped and VSync OFF in memory and rejects incompatible actual settings. Keep the window focused and pointer stationary. Two passes cover HOME, DATA, Electrical, COMMS, Logistics overview and Service Center, normal/frozen in forward then reverse page/mode order. Each restores the exact local fresh production snapshot (same baked catalogue, different installed equipment between branches), settles 2 seconds and measures 10 seconds, for 24 cases. Record wall-frame gaps, mean FPS, p50/p95/p99/max, sparse canvas counters, simulated seconds and publication count; frozen cases must preserve state and suppress publications. Normal cases must advance and publish. No owner timing instrumentation. Automatically export JSON/TXT once and show the result path; ESC cancels or exits. Compare both repetitions by page/mode across branches; frozen comparisons isolate continuing presentation, not GPU-only time. No timing thresholds. Collect main baseline result files by copying them to the feature checkout before committing, not committing reports to main or merging branch histories.

#### Extending the profiler for new simulation domains

Follow the [simulation development and verification contracts](ARCHITECTURE.md#simulation-development-contract). A substantial recurring or scalable operation should have a focused measurement when existing scopes do not expose its cost. Prefer explicit capture attachment via `StationState.set_profiler()` and existing owner references. The capture is nullable and session-local; balance `begin_scope("domain.operation")` and `end_scope()` on every path, and leave the ordinary path free of timing allocations and expensive reporting. Use stable descriptive scope names. Add counters only for meaningful invocation, reuse or fallback behavior. Do not make gameplay depend on profiler state or host time.

Add or extend reproducible fixture scenarios in `simulation/debug/profile_workloads.gd` when existing nominal, active, remote, network and distress cases do not exercise a substantial new workload. Construct a detached station using validated inputs and commands; verify that intended operating states, dependencies and pending operations are actually present. Keep the fixture setup outside measured execution. When appropriate exercise normal, active and adverse regimes at representative equipment/operation counts; do not require new scenarios for every small feature. Extend the owner and station regression tests (and reference comparisons where appropriate) separately from the benchmark. A fixture or reference that shares the same new algorithm cannot independently prove that algorithm's correctness.

Compare matching engine, revision, inputs, duration, execution mode and instrumentation. Examine absolute cost, invocation count, inclusive/exclusive timing, worst steps and scaling as well as total work and wall time. Compare uninstrumented throughput to establish actual benefit. Use short runs first; repeat anomalous or small differences and reserve long runs and target-hardware requests for substantial changes or milestones. Report what the workload verifies and what it does not. No hardware-dependent timing CI gate or fixed per-owner budget is established.

### Rendering investigation findings

For practical application in new feature development, see the [rendering engineering guide](docs/engineering/RENDERING_GUIDE.md). The [complete historical research archive](docs/research/PR75_RENDERING_INVESTIGATION.md) is retained in the working tree for selective lookup, including engine-source references and intermediate experiments. Its old handoff and experimental menus are superseded; use the current code and contracts.

Historical evidence from [PR #75](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/pull/75), 2026-12-03. The investigation addressed instrument navigation latency, native graphical clarity and future density on Godot 4.7.2 Compatibility. The measured laptop is Windows Pentium N4200/Intel HD Graphics 505 (ANGLE D3D11), 1366×768 fullscreen, amber, uncapped, VSync off for the comparisons below. Desktop visual checks are qualitative; no pixel-exact all-resolution/palette or ARM64 certification. The owner selected native regional rendering for Electrical and Service Center after primary-target subjective acceptance. The [presentation development contract](ARCHITECTURE.md#presentation-development-contract) owns durable requirements; this checkpoint is evidence, not a prescribed backend or timing gate.

| Experiment | Finding and interpretation |
| --- | --- |
| Shared offscreen target and direct bridge | Resource housekeeping is useful, but the bridge moved the apparent hitch into a frozen display and returned to visibly softer cached graphics; not an acceptable complete fix. Cached geometry at logical rather than projected density is a plausible contributor to softness, not a verified physical framebuffer measurement. |
| Native geometry and ordered batching | Native rendering improved visual clarity and navigation but initially lost settled headroom. Simple batching reduced Service geometry entries 197→89 with meaningful benefit; Electrical 251→216 did not materially improve sustained performance until compatible AA strokes, circles, gauge spans and selected authorized shapes were combined. No blanket primitive conversion. |
| Narrow text invalidation / separate fill layer | Isolated partial text path worked in tests but produced no partial passes in the tested live workload (coalesced full updates dominated). Only 1/30 noninitial geometry changes across the tested SECT/PREP captures was fill-only; additional Electrical fill-surface complexity was deferred. These are workload-specific findings, not prohibitions. |
| Authored section retention (SECT) | Measured collection-side CPU work reduced approximately 41% in one interaction comparison; preserve visible dependency keys and ordered fragments. |
| Previous-generation prepared runs (PREP) | Mean inclusive preparation 11.003→8.187 ms (−25.6%) in a matched 21-update comparison, not additive to SECT savings. |
| Retained mesh resources (RES) | Electrical actual reuse 406/547 interaction submissions; inclusive replay mean improved about 5–6%, idle similar, individual construction tails more expensive. Feasible conditional alternative, not a universally superior default. |
| Ordered regional draw lists (ROW) | Detached 4X sparse PREP mean next-observed frame 479.349→146.413 ms; RES 366.925→128.163 ms. Source scans 836→209 and prepared group submissions 64→16 per sparse event. Steady draws and broad work approximately unchanged. Distinguish avoided submissions from reused submissions. |
| Exact effective layout equality (EQUAL) | Detached 4X PREP mean of first and two repeat entries 611.905→414.632 ms; RES 609.915→493.080 ms. All six EQUAL entries eliminated one populated preparation/replay, preserving initial empty guards and actual layout changes. |
| Representative activity | At 8/16 modules, 16/32 retained markers added 0.23–0.52 ms median frame time and caused zero structural or lettering redraws in activity-only phases. PREP animated median 14.402/18.965 ms. Broad 16-module mixed updates still averaged 254.653 ms PREP and 300.202 ms RES; 4X is not a 60 FPS guarantee. Synthetic fixtures left live station paused and unchanged. |

Live instrument comparisons (manual 1× station operation; capture workloads/durations differ):

| Instrument / mode | Median frame ms | P95 ms | P99 ms | First / repeat entry max gap ms |
| --- | ---: | ---: | ---: | ---: |
| Electrical CACHED | 15.640 | 18.910 | 40.156 | 403.706 / 266.872 |
| Electrical whole PREP | 19.535 | 24.761 | 44.382 | 194.562 / 127.221 |
| Electrical REGION | 19.101 | 23.068 | 32.411 | 150.669 / 116.818 |
| Service CACHED | 12.316 | 15.327 | 33.383 | 288.570 / 207.558 |
| Service whole BATCHED | 17.095 | 19.846 | 36.939 | 102.991 / 79.416 |
| Service BATCHED + REGION | 16.858 | 19.277 | 32.554 | 105.296 / 85.446 |

Electrical REGION vs PREP actual triangle submission requests 574→223, prepare/replay CPU normalized by capture wall time approximately −56%; six visits/capture. Service regional prepare+replay+overlay cost 7.313→3.713 ms/capture-second (−49.2%), complete composition+replay+overlay −23.4%; four visits/capture, effectively unchanged root draw counts. Service entry improvement over whole BATCHED was not demonstrated. Native REGION vs CACHED first-entry maximum gaps reduced 62.7% Electrical and 63.5% Service; CACHED still has higher median-equivalent FPS (63.9/81.2 vs 52.4/59.3). The 60 FPS reference is not consistently achieved, broad updates and residual navigation gaps remain perceptible. These are frame-start proxies and CPU scopes, not GPU/present measurements or statistically controlled causal estimates. No independent proof of the prior hover-related FPS symptom's cause; legacy floating tooltips were removed by owner choice.

Evidence checkpoints: [regional locality](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/commit/fb82a265b6d5d8e08a3214db500ce45b75c8a50d), [EQUAL](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/commit/54da9f66996fe06d35f19ae939e5c507791dfea6), [representative activity](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/commit/32854ac702509542c21983e23509d5dee9e91633), [Electrical live](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/commit/51b5d7bdca6d7e8879fdd3627850347694f2807a), [Service live](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/commit/bce18436c795cbc4855e7c633534afda1c6bfa1f). Raw reports under `benchmarks/results/` at those commits; [full historical investigation through section 62](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/blob/86057db5c025f78f0c5acbe6e7a99a6314cdeb94/RENDERING_INVESTIGATION.md) preserved at its original immutable Git revision and in the separately labeled historical archive. Do not repeat the historical matrix by default. Primary 1024×600 Linux ARM64 exported-build subjective acceptance is complete (below), and the owner approved the production choice and cleanup. Existing profiler and focused correctness/lifecycle tests remain useful for future COMMS, NETWORK and other instruments.

Owner's subjective exported-build acceptance (2026-12-03): on the Radxa ROCK 4 SE ARM64 Debian cyberdeck at native 1024×600, the owner explicitly confirms SHAPES + REGION was active and CACHED was also tried. Electrical and Service Center, and ordinary screens other than the stated COMMS/NETWORK exceptions, reportedly held about 60 FPS; equipment operation, selection and interaction had no detectable hitches, with page transitions briefly around 57 FPS and immediate recovery. COMMS and NETWORK were around 50 FPS, approximately 45 at worst; NETWORK entry hitch was more noticeable but still judged very good. The owner subjectively preferred REGION over the also-performant CACHED and found the experience better than on the laptop. The agreed qualitative primary-target acceptance gate is satisfied for tested use. Exact exported revision/template, driver, cap/VSync, time rate, palette, timing distribution and 5× stress coverage were not separately recorded; no instrumented ARM64 headroom or broad compatibility certification follows. Lower nominal pixel area (41.4% fewer display pixels than 1366×768), standalone export/editor/profiling overhead and different graphics stack are plausible contributors, not isolated causal findings. No additional benchmark required by default. The owner subsequently approved native REGION for Electrical and Service Center. Selection commit [c3190a5](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/commit/c3190a5873c9f6c9ef3bdb189c25d17143c2e12f) and runtime cleanup [0f90991](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/commit/0f9099149f6f5e03b90c447287fa4f136772877e) passed strict CI. Electrical uses ordered native prepared regions; Service uses native ordered stroke batches and regional overlays. Distribution retains its original cached path. The historical comparison modes, shared viewport bridge, resource comparator and detached runner are retired, but cold source/provenance, local cold-plan, lifecycle, input and real instrument regression tests and the live profiler remain. Final consolidated-build graphical smoke is recommended before merge; no new quantitative benchmark required by default. COMMS and NETWORK were the focused follow-up priorities addressed by PR #77 below.

#### Existing instrument alignment — PR #77 (2026-12-04)

Follow-up to PR #75, [PR #77](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/pull/77) applies dependency-driven native retention to COMMS, NETWORK/shared remote map and Logistics MAIN; bounded secondary improvements cover SAT/HF, satellite data/catalogue and DATA. Electrical, Service Center and Distribution retain their existing renderers. No simulation, persistence, content or engine changes. See the [rendering guide](docs/engineering/RENDERING_GUIDE.md#production-toolbox) for reusable production patterns and the [historical alignment record](docs/engineering/INSTRUMENT_ALIGNMENT_PLAN.md) for source review, regressions, raw evidence and decisions.

Laptop live capture: Windows N4200/HD505, Godot 4.7.2 Compatibility/ANGLE D3D11, 1366×768, amber, uncapped, VSync off, 1×. Actual main `e9b023c` (155.454 s) versus candidate `2418420` (184.957 s); [main JSON](benchmarks/results/profile_2026-12-04T01-32-47_7968_201554343.json) / [TXT](benchmarks/results/profile_2026-12-04T01-32-47_7968_201554343.txt), [candidate JSON](benchmarks/results/profile_2026-12-04T01-37-38_14104_213091095.json) / [TXT](benchmarks/results/profile_2026-12-04T01-37-38_14104_213091095.txt). Main lacks the new destination-specific graphics/entry buckets; different visit mix, starting station time and durations prevent a controlled per-instrument FPS comparison. Activity preview was off at capture start; matched active preview, power/thermal conditions and equivalent starting state are unverified.

| Common CPU scope (inclusive unless noted) | Main | Candidate |
| --- | ---: | ---: |
| COMMS equipment body total | 221.324 ms | 94.986 ms (−57.1%) |
| COMMS combined drawing total | 364.238 ms | 278.037 ms (−23.7%) |
| COMMS refresh mean | 6.282 ms | 5.404 ms (−14.0%) |
| NETWORK map + backdrop total | 570.550 ms | 179.851 ms (−68.5%) |
| NETWORK combined drawing total | 779.096 ms | 407.586 ms (−47.7%) |
| NETWORK pan mean | 0.332 ms | 0.622 ms (+87.2%) |
| NETWORK combined drawing + pan total | 869.756 ms | 627.608 ms (−27.8%) |
| NETWORK page refresh incl. readings mean | 14.145 ms | 14.406 ms (+1.8%) |

Totals describe observed workloads, not equal-duration tests; candidate had more COMMS refreshes (60 vs 42) and NETWORK pans (354 vs 273). Region callbacks and map/backdrop splitting change scope boundaries. Compare combined outer scopes without double counting; hit preparation moved into pan, and traffic preparation can also occur during refresh. CPU timings are not GPU timing. Overall observed frames/wall time 54.76→58.58 FPS and worst frame gap 210.564→185.733 ms are descriptive only. Electrical/Service controls remained broadly stable; detailed distributions are in the historical record.

| Candidate instrument | Median / P95 / P99 frame gap (ms) | First / repeat entry max gap (ms) |
| --- | --- | --- |
| COMMS | 18.808 / 23.069 / 35.634 | 185.733 / 167.237 |
| NETWORK | 14.223 / 18.977 / 38.628 | 117.863 / 108.368 |
| Logistics MAIN | 14.748 / 17.030 / 21.976 | 67.681 / 65.679 |
| Remote node | 12.442 / 14.434 / 15.857 | 121.539 / 120.042 |

These are candidate-only references, not measured improvements over main. No quantified Logistics/DATA speedup or separate active/idle result. COMMS remains the largest measured primary entry cost. Evidence supports less repeated COMMS/NETWORK script drawing work; no further renderer research or repeat benchmark merely to fill missing buckets. If a controlled FPS comparison becomes necessary, use instrumentation-only baseline `34309e7` with matched workloads. The owner deferred new cyberdeck graphical/interaction acceptance on 2026-12-04; PR #75's earlier acceptance does not certify PR #77. Final PR review/merge authorization and green intended-head CI remain separate. Use the [deferred acceptance checklist](docs/engineering/INSTRUMENT_ALIGNMENT_PLAN.md#deferred-target-acceptance-and-resumption) when practical.

**Known Windows touch limitation:** rapid touch dragging progressively stalls on the owner's Windows laptop on main and PR #77, including in the Godot editor itself; trackpad and desktop tests did not reproduce it. Failed pointer coalescing mitigation was reverted. Strong match to upstream [Godot #122791](https://github.com/godotengine/godot/issues/122791), closed via [#122825](https://github.com/godotengine/godot/pull/122825); fixed-engine behavior on owner hardware not yet verified. Keep 4.7.2 pinned, use mouse/trackpad for Windows benchmark, do not claim a game fix or PR regression, and retest after a separately validated stable engine upgrade. Linux ARM64 touch is independently unverified for this PR.

### Logistics performance checkpoint

On the owner's low-spec Pentium N4200 laptop, informal graphical testing of the service center initially showed approximately 30 FPS. The on-demand geometry cache improved settled operation to 60 FPS but charging at 5× still fell to approximately 15–20 FPS (45–50 FPS at 1×). Separating live gauge fills from cached geometry at `f8356ba` yielded the owner's accepted checkpoint of stable 60 FPS during charging at 1× and approximately 53–55 FPS at 5×. MAIN remained at 60 FPS at 5×. These are informal observations, not controlled benchmark results; matching renderer settings and exact working-tree state were not recorded. No cyberdeck performance or long-advance throughput conclusion follows.

Preserve the [service center rendering and advancement contracts](LOGISTICS_SYSTEM.md#service-center-supervision--installed-h2-contract): independently invalidated structural geometry, directly rendered lettering and compact live gauge overlay, conditional owner-local demand and dock-work calculation. The later [rendering investigation findings](#rendering-investigation-findings) compare the historical cached default with native batched and regional paths; native regional presentation was subsequently selected. The existing `logistics.advance` scope measures owner advancement. Warehouse now has dedicated simulation and graphical workloads; see the following checkpoint. Material-dependent servicing is installed; later PR #82 active/idle, isolation and timing evidence is below. Keep correctness regression tests independent of performance measurements. No timing threshold is a CI gate.

### Warehouse performance and acceptance — PR #79

**Simulation evidence.** The pinned main baseline is `2e0254ad94f25e6272381b91291258081ce4fd9c`. [Warehouse benchmark workflow](.github/workflows/warehouse-benchmark.yml) runs three alternating uninstrumented 600-second nominal bulk samples per revision and instrumented nominal samples, then the candidate's active/recovery and endurance workloads. Headless measurements are CI-host-specific, not low-end hardware FPS or the 10-hour target. Raw workflow logs/CPU metadata are transient artifacts; preserve the key evidence here and raw laptop reports in [results index](benchmarks/results/README.md).

| Revision / CI | Nominal main median | Nominal candidate median | Relative elapsed overhead |
| --- | ---: | ---: | ---: |
| `e113387`, [47472965942](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/actions/runs/47472965942), EPYC 9V74 | 365.833 ms | 463.740 ms | +26.76% |
| `1e81841`, [47474219550](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/actions/runs/47474219550), Xeon Platinum 8573C | 498.200 ms | 525.587 ms | +5.50% |
| `e0adc4c`, [47474986511](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/actions/runs/47474986511), matched Xeon | 371.219 ms | 394.302 ms | +6.22% |

Initial exclusive added cost concentrated in station demand collection and readiness rather than electrical solves. Indexing the existing ordered electrical consumer records by ID, caching derived scalar warehouse demand and proving quiescent idle assignment eliminated most relative overhead without a new saved authority or changing owner ordering. Do not compare absolute timings across unlike runners. In `1e81841`, main/candidate throughput 1204.34/1141.58 steps/s; both reused elapsed solver 600 times with zero fallback. Nominal profiled p95 step 959/1006 µs; active 600 s model 0.635682 s (943.87 steps/s, 560 active seconds, 10 cycles, two routine receipts); recovery 600 s nine cycles, 57 recovery seconds, two routine receipts and one repair. Uninterrupted 3600 s model 3.772475 s versus uncached/linear reference restored every 600 s 4.525757 s (−16.64% elapsed; five restores not included in model timing). Both 3354 active seconds, 58 cycles, 114 recovery seconds, 20 routine receipts, two repairs, full exported state and next electrical forecast exact; bounded evidence and conservation passed. Reference differs in restore history as well as cache choices, not a cache-only microbenchmark. Active and recovery scenarios are not matched main workloads. Latest [47857054680](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/actions/runs/47857054680) and [clean smoke 47857054465](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/actions/runs/47857054465) passed on report commit `1e6a74c`.

**Laptop graphical evidence.** Windows Pentium N4200/Intel HD505, Godot 4.7.2 Compatibility ANGLE/D3D11, 1366×768 fullscreen amber, cap/VSync off. Idle warehouse initially ~37 FPS (informal), cassette masks/idle retention ~50.38 measured normal FPS, rail atlas 58.42, grouped lettering 59.53. Same-run frozen comparisons on the isolated fresh station:

| Experiment | Native/reference FPS | Optimized FPS | Median frame ms | Draw calls | Canvas primitives |
| --- | ---: | ---: | --- | --- | --- |
| Rail atlas, `4c4f13a` | 50.82 | 59.59 (+17.3%) | 19.439 → 16.673 | 261 → 220 | 6013 → 2545 |
| Grouped fixed native text, `5e09726` | 56.63 | 61.45 (+8.5%) | 17.372 → 16.200 | 220 → 203 | 2545 → 2545 |

Rail atlas repeat 59.51 FPS; no-rail case 59.30. Owner accepted rail appearance. Grouped text repeat 61.35 FPS; remaining frozen omissions stock 62.65, rails 62.00, lettering 64.62, equipment artwork 60.75. Omission differences are not additive, short samples vary. Normal grouped median/p95 16.398/20.246 ms. Keep production optimizations; owner accepted current warehouse stage. No additional text/rail optimization warranted. Earlier live 1×/5× after cassette pass ~50/49 warehouse, ~52/50 Service Center; latest idle results do not prove sustained active 5×/ARM64 FPS. No hardware-dependent CI gate.

**Shared instrument regression check (December 7).** Identical diagnostic runner/scene on main-derived `2e9a4ff` and candidate `2595c96` (game code identical to `ebad91c`); same host/settings, overlay ON, 24 cases per build, two reversed-order 10-second captures per page/mode after 2 seconds settle. All normal cases advanced/published ten times, frozen 0/0 and exact state retention. Arithmetic mean FPS of repetitions:

| Instrument | Main normal | PR normal | Main frozen | PR frozen |
| --- | ---: | ---: | ---: | ---: |
| HOME | 71.52 | 76.25 | 71.44 | 77.82 |
| DATA | 76.19 | 83.28 | 76.99 | 83.10 |
| Electrical | 56.08 | 57.63 | 58.68 | 58.44 |
| COMMS | 58.60 | 57.81 | 52.62 | 59.26 |
| Logistics overview | 65.64 | 71.93 | 73.34 | 69.89 |
| Service Center | 57.65 | 56.52 | 56.86 | 57.91 |

Shared canvas counts effectively identical. Main DATA repetitions 67.63/84.76 normal, frozen COMMS 46.17/59.07. Earlier Dec 5 candidate same source Electrical/COMMS/Service normal ~53.16/52.45/51.61 vs Dec 7 57.63/57.81/56.52: host drift comparable to initially suspected degradation. No repeatable material shared regression established; do not attribute positive differences to new common renderers or claim exactly zero overhead. Existing publication tails remain (mean p95 main→candidate Electrical 20.407→19.284 ms, COMMS 18.469→19.142, Service 18.654→19.825), not demonstrated new regression. Keep source/diagnostic evidence, no speculative new optimization. Diagnostic reference branch is not for merge. See [raw reports](benchmarks/results/README.md).

### Reclamation acceptance checkpoint — PR #81

Functional acceptance checkpoint: `710d551`. Owner accepted normal production and the full external servicing/Maintenance Mode in-game test; all intended-head CI suites passed. Earlier isolated transfer, header/diagnostic/navigation and first instrument acceptance remain valid; additional replenishment register deferred for lack of space. Final native rendering accepted by the owner after `ecbb3fc`; diagnostic cleanup `4d3c1d3` passed [CI 47996880941](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/actions/runs/47996880941).

Owner reported approximately **42 FPS idle, approximately equal during production** in Reclamation at `710d551`. Host, viewport, time rate, frame cap and measurement duration were not specified; this is informal comparative evidence, not a controlled benchmark or a claim about ARM64. Similar idle/active FPS does not identify a bottleneck. Owner also reports roughly 5 FPS loss while floating hover tooltips appear, alongside unwanted visual noise; removed native/custom floating tooltip sources across the game at owner request. This is separate from the instrument isolation experiment; post-removal performance is not yet measured.

| Evidence | Result |
| --- | --- |
| [Standalone owner smoke, 2779945](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/actions/runs/47910737343) | Passed |
| [Physical instrument refinement](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/actions/runs/47965470414) | Passed |
| [Overview topology](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/actions/runs/47966757677) | Passed |
| [Isolated transfer integration, 9768839](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/actions/runs/47975986261) | Passed |
| [Export status/navigation, 03823d4](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/actions/runs/47978033166) | Passed |
| [Diagnostic/header/navigation, ca43511](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/actions/runs/47980508038) | Passed; resolves import error in run 47980225811 |

CI covers import, station/electrical and interface smoke. [Normal commissioning](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/actions/runs/47983997380), [overview carrier](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/actions/runs/47984522879), [return/diversion](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/actions/runs/47987671901), [external servicing](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/actions/runs/47988305391) and [maintenance mode](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/actions/runs/47988574251) passed. Preserve prior warehouse/renderer evidence without extrapolation.

**Reclamation performance investigation (completed):** CONFIG → DEBUG → GRAPHICS ISOLATION retains normal/frozen and frozen repeat cases. The investigation also used independent static-mimic and register omissions and alternate native references; these are now retired. This isolates rendering layers, not GPU time; differences are non-additive and omissions are diagnostic only. Same display settings, fixture and one-times rate; no owner instrumentation. Live profiler now records reclamation navigation, frame/canvas bucket and draw/readings/refresh scopes for active workload follow-up. Measured results below; primary ARM64 acceptance remains unverified.

**Measured idle baseline:** [2026-12-08 report](benchmarks/results/profile_2026-12-08T05-03-13_13728_136594713.txt), revision `cbaa23a`, Windows N4200/HD 505 ANGLE, 1366×768, 60 FPS cap, VSync off. Normal 41.89 FPS; frozen 42.94 (repeat 42.81), 345 draws / 3597 primitives; without mimic 60.00 capped, 207/1994; without registers 53.56, 257/2783. Frozen median 23.10 ms vs 16.67 capped and 18.57 ms respectively. Duplicate export is not independent. Static mimic is the first target; register cost remains secondary. The first optimization used a full static one-shot SubViewport at estimated presentation-pixel density (`312cd87`); owner rejected its significantly degraded visuals despite improved performance. Full-schematic raster caching is removed; do not reintroduce it for this instrument without explicit owner approval and demonstrated fidelity. [Cached stress report](benchmarks/results/profile_2026-12-08T05-11-40_1076_67820996.txt), revision `f874515`, same N4200/HD505 ANGLE, 1366×768, 60 cap, VSync off: 1× 58.94 FPS, 5× 48.50 (repeat 53.78), frozen 59.86, 5× no-motion 54.40; 5× median 16.51 ms, p95 36.06 ms (repeat 33.44), no-motion p95 32.98. Short-run variation prevents confident attribution to motion. Duplicate exports are not independent. Cached results are historical rejected-path evidence, not native performance. Native first pass uses shared fixed caption grouping where measured font bounds fit explicit non-overlapping authored safe areas, conservative inline fallback, and native compatible hairline batching for disjoint recessed annunciator frames (parent plates and other painter order preserved). All other native geometry, masks, text, controls and live registers remain unchanged. The full original native reference is retained for temporary comparison in the 17-case idle sequence; stress workload is unchanged. [Native idle report](benchmarks/results/profile_2026-12-08T05-23-56_6696_142281232.txt) and [native stress report](benchmarks/results/profile_2026-12-08T05-24-40_6696_185934359.txt), revision `c7141e8`, same host/backend/window/cap/VSync/amber, both completed and restored the original station. Owner reports visual clarity restored; all CI suites passed ([run 47993429291](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/actions/runs/47993429291)). Normal 46.98 FPS vs original 41.89 (+12.1%); frozen 47.95/repeat 48.23 vs same-build original-order reference 42.99 (+11.5%/+12.2%); median frozen 20.68/20.58 vs reference 23.22 ms. Root canvas draws 345→303 (−12.2%), primitives unchanged at 3597. Omitting mimic or registers separately reaches 60 FPS cap (207/1994 and 214/2783 draws/primitives respectively); no headroom estimate or additive attribution. Stress 1× 45.32, frozen 45.92, 5× 41.25/repeat 40.97, 5× no-motion 41.99; p95 24.78/23.39/38.10/38.58/38.28 ms respectively. Motion omission shows little benefit; 5× tails need measured timing attribution if pursued. Duplicate exports are not independent. Native static optimization accepted visually on tested host, primary ARM64 and other display/palette combinations unverified. The accepted second pass groups the 18 native observed annunciator lens faces, compatible negative-width reflection/lip edges and same-size captions within the disjoint lamp bank only, preserving exact source geometry, colors, lettering and per-lens order. Actual font/edge footprint overlap falls back to original native order. Other registers and simulation remain unchanged. The final temporary idle sequence included an ungrouped register reference with the accepted grouped mimic (18 total). New sequences automatically remove the effective FPS cap and restore it afterward; compare new same-build uncapped references rather than treating historical capped omissions as headroom. Owner subsequently confirmed visual fidelity preserved.

**Uncapped annunciator checkpoint:** [idle report](benchmarks/results/profile_2026-12-08T05-38-49_3920_137884603.txt) and [stress report](benchmarks/results/profile_2026-12-08T05-39-32_3920_180069040.txt), revision `ecbb3fc`, same N4200/HD505 ANGLE, 1366×768, amber and VSync off; effective cap 0, original 60 restored, both original stations restored. Duplicate exports have identical case data, not independent samples. CI [47995324651](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/actions/runs/47995324651) passed. Full normal 53.74 FPS, frozen 46.63/repeat 55.07 vs same-build ungrouped registers 48.13 and ungrouped mimic 48.50. Frozen medians 20.88/18.05 vs ungrouped registers 20.69 ms. Grouped lamps reduce 303→253 canvas draws (−16.5%) with unchanged 3597 primitives; both optimizations reduce historical 345→253 (−26.7%). Frozen variation brackets both references, so exact FPS attribution is uncertain. Omission cases reach 77.95 FPS without mimic and 62.59 without registers; not additive or permission to remove content. Active stress 1× 50.80, frozen 52.18, 5× 45.96/repeat 45.59, no-motion 47.23; 5× p95 37.42/37.55/37.08 ms. Cross-revision comparisons with capped historical captures are indicative only, and the 5× tail remains unresolved without scoped timing. Retain the bounded native lamp grouping following owner visual acceptance; close the graphical investigation. Primary ARM64 remains unverified.

Historical temporary RCL STRESS sequence (retired): isolated station with third geothermal train and logistics priority, 160 raw units accepted through real terminal transactions, production admitted after strategic delay with four concurrent five-unit strategic batches, RCL preparation and further terminal import. Five cases restore the identical active snapshot: 1×, 5×, frozen, 5× without material-motion overlay, 5× repeat. No ordinary gameplay change or synthetic rendered telemetry; not every machine operates simultaneously because finished-stage reservations bound admission. Export identifies stress workload, preserves normal idle sequence and restores original station on completion/cancel. Stress entry/fixture and reclamation omission/reference modes have been retired; reports preserve the measured evidence. Production native fallback and primitive-equivalence tests remain.

### Material servicing checkpoint — PR #82

Functional/presentation checkpoint (9 December 2026), PR #82 (subsequently merged into main at `2c7c0b8`), branch `feature/material-servicing`, latest verified runtime `8fd890d`, save format 55, [smoke CI 48222083849](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/actions/runs/48222083849) and [material benchmark CI 48222083864](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/actions/runs/48222083864) passed. Material/endurance CI [48214619315](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/actions/runs/48214619315) passed at `e4e4fbe`; subsequent presentation optimization changes no simulation. A–G and H are installed and owner-accepted for representative scope. Workload, paired isolation/timing and matched headless/endurance verification are evaluated below. Owner-approved Service/Reclamation update optimization passed CI and matched follow-up laptop timing: lower update costs and frame tails at broadly unchanged mean FPS. Retain the native paths; no further presentation optimization warranted by these results. Owner accepted the optimized presentation on desktop and explicitly waived the controlled cyberdeck benchmark based on strong qualitative exported-build testing. Phase J review, bounded corrections and final intended-runtime CI completed; owner approved and merged; main smoke CI passed. [Logistics](LOGISTICS_SYSTEM.md) owns current domain/instrument contracts; [maintenance](MAINTENANCE_INTERFACE.md) owns popup interaction. Measurements are revision/host-specific.

| Verified runtime increment | Revision | Successful push CI |
| --- | --- | --- |
| Identified outbound handoff | `de292c5` | [48068926542](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/actions/runs/48068926542) |
| Bounded ordinary fulfillment | `d62b1ee` | [48076641689](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/actions/runs/48076641689) |
| Unused-stock return | `426a8a3` | [48078611897](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/actions/runs/48078611897) |
| BT-01 real repair | `07e6994` | [48081553365](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/actions/runs/48081553365) |
| Recovered contact cycle | Follow-up to `331362e` | [48086518630](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/actions/runs/48086518630) |
| Emergency extraction (BT-01 prototype, superseded) | `847f536` | [48088602521](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/actions/runs/48088602521) |
| Logistics-only delivery and local installation, compile fix | `5f4714b` | [48106330020](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/actions/runs/48106330020) |
| Actual debug launch and parked-handler selection, test compile fix | `5c3734e` | [48108768607](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/actions/runs/48108768607) |
| Direct strategic depot emergency delivery | `de89291` | [48119296970](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/actions/runs/48119296970) |
| Repairable debug fixtures and full recovery regression | `4e5c31f` | [48121460028](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/actions/runs/48121460028) |
| Independent repair authorization queue (format 44) | `5a18481` | [48129430052](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/actions/runs/48129430052) |
| Oldest-fulfillable batching and shipment manifest (format 45) | `6d76907` | [48131455177](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/actions/runs/48131455177) |
| Independent ordinary mission custody (format 46) | `321b036` | [48133382517](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/actions/runs/48133382517) |
| Shared-container allocation pickup (format 47) | `263f6bf` | [48134930793](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/actions/runs/48134930793) |
| Protected emergency admission/supersession (format 48) | `8d6c371` | [48136282807](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/actions/runs/48136282807) |
| Independent emergency rack return (format 49) | `54b01f2` | [48138579742](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/actions/runs/48138579742) |
| Independent ordinary return carrier (format 50) | `9b9a271` | [48140196491](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/actions/runs/48140196491) |
| Mixed ordinary returns and depot diversion (format 51; compile and fixture fixes) | `6f3afea` | [48149770207](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/actions/runs/48149770207) |
| Direct field scrap return (format 52) | `815a68d` | [48150821593](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/actions/runs/48150821593) |
| Autonomous dock scrap collection (format 53) | `306b8f7` | [48154154693](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/actions/runs/48154154693) |
| Combined delivery/scrap recovery and collapse/endurance/persistence regression (format 54) | `7b8fac4` | [48166176100](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/actions/runs/48166176100) |
| Representative RCL-01 independent telemetry and automatic investigation (format 55) | `72217c5` | [48168759684](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/actions/runs/48168759684) |
| RCL missing coverage popup correction and actual debug-scenario interface regression (format 55) | `a04426d` | [48170014289](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/actions/runs/48170014289) |
| H1 shared maintenance popup, contextual fault/register panels, cancellation and alert navigation (format 55) | `01de8ea` | [48178132637](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/actions/runs/48178132637) |
| H1 read-only electrical migration, removal of legacy renderer and neutral verification (format 55) | `37558d6` | [48180274949](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/actions/runs/48180274949) |
| H2 Service Center physical lanes, operations, cards and shared maintenance | `a8976ec` | Owner accepted after successful CI |
| H3a Reclamation direct return register and overflow animation | `9a2102e` | Owner accepted after successful CI |
| H3b Warehouse transfer registers, compact handlers, inventory and header | `c72616e` | Owner accepted after successful CI |
| H4b overview actual transport and retrieval regression | `df1e83c` | [48203203194](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/actions/runs/48203203194) |
| H4c live registers and type correction | `fe771ea` | [48204049564](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/actions/runs/48204049564) |
| H4c footer removal and extended station-facing guideways | `f64a1fa` | [48208776127](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/actions/runs/48208776127) |
| H4d aggregate power and active transfers | `c4fdf81` | [48209278869](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/actions/runs/48209278869) |
| I unattended logistics workload benchmark and debug cleanup | `4886d8e` | [48210542540](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/actions/runs/48210542540) |
| I paired logistics-only graphical isolation | `682f35c` | [48212288367](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/actions/runs/48212288367) |
| I paired timing capture | `5d0be9f` | [48214157341](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/actions/runs/48214157341) |
| I material endurance with active checkpoints | `e4e4fbe` | [smoke 48214619392](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/actions/runs/48214619392), [benchmark 48214619315](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/actions/runs/48214619315) |
| I targeted presentation update optimization | `8515120` | [48217353327](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/actions/runs/48217353327) |

Owner in-game evidence: ordinary BT-01 replacement/recovered-component cycle works; HANDLER PARTS and parked-handler selection corrected and accepted; direct depot delivery verified; repairable logistics fixtures retain actual recovery paths. RCL TELEMETRY initially crashed selecting the maintenance popup because unavailable local_coverage was absent; correction `a04426d` treats coverage as unconfirmed and owner reports it works. Specific in-game acceptance of every concurrent route, mixed return and F3 collapse case is not separately recorded; CI exercises those paths, including zero usable drones, both bays and plant tooling failed, real recovery, exact endurance, material conservation and deterministic restore. Combined F2 initially failed two repeated-disable fixture assertions; F3 fixes and two explicit Boolean type corrections produced green CI. G initially failed import on a debug-preset string typo; corrected before green G and popup CI. Failed run details remain in Git history. Laptop FPS/timing and matched CI throughput/endurance evidence for PR #82 is recorded below; qualitative ARM64 owner observation, no controlled ARM64 or multi-palette measurements. Owner accepted H1–H4 refinements in game; this does not establish comprehensive hardware or all-scenario acceptance. Phase I has completed workload, paired isolation/timing and repeated HND-01 repair/endurance verification on the recorded hosts. Separate emergency depot/overflow/collapse and concurrent material regression coverage remains in smoke; not all are sustained endurance cases. H4b initially failed two exact retrieval schema assertions; corrected at `df1e83c`. H4c initial import failed one reporting predicate inference; explicit Boolean correction `fe771ea` passed. No merge approval.

**Phase I laptop workload baseline (9 December 2026).** [JSON](benchmarks/results/profile_2026-12-09T02-13-47_15444_225682973.json) / [TXT](benchmarks/results/profile_2026-12-09T02-13-47_15444_225682973.txt), runtime `4886d8e`, Windows N4200/HD505 ANGLE, Godot 4.7.2, 1366×768 fullscreen amber, VSync OFF, cap 60, 16 cases completed, original station/cap restored. Each 1× sample advanced 10–11 s and each 5× sample 50–51 s. Mean FPS / p95 frame gap (ms):

| Page | Nominal 1× | Active 1× | Nominal 5× | Active 5× |
| --- | ---: | ---: | ---: | ---: |
| Overview | 60.01 / 16.77 | 56.88 / 21.88 | 48.35 / 31.63 | 45.33 / 34.03 |
| Reclamation | 35.00 / 37.53 | 36.24 / 32.26 | 36.29 / 49.43 | 42.65 / 42.49 |
| Warehouse | 40.61 / 27.83 | 36.52 / 31.44 | 52.57 / 28.75 | 47.14 / 34.17 |
| Service Center | 33.99 / 32.17 | 44.81 / 27.01 | 47.98 / 41.46 | 48.66 / 40.81 |

Actual start/end observations: overview and service two retrievals (outbound at 1×, paired return at 5× end); reclamation three initial primary processes, actual outbound stock carrier at both active endpoints; warehouse three initially active consumers/40 units demand, two/40 at 1× end and one/20 at 5× end. Overview material shipment is idle at both sampled endpoints; no sustained simultaneous three-carrier workload established. Nominal includes normal routine fleet dispatch as time advances. All endpoint observations fully supplied. The nominal Warehouse and Reclamation canvas counts are identical at 1×/5× (230/2978 and 267/3753 draws/primitives respectively), yet later 5× FPS improves; Service also varies. Fixed case order, short finite workloads, frame cap and known host drift preclude causal attribution or a controlled regression claim against earlier uncapped results. Reclamation slowest consistently; Service nominal 1× and Warehouse active tails warrant investigation. Worst observed frame gaps ~78–79 ms. No simulation throughput failure in this short run. Root canvas counters are not GPU timing. Primary hardware and long-duration verification remain open.

**Targeted follow-up:** CONFIG / DEBUG / LOGISTICS ISOL. performs two reversed-order passes of all four logistics pages, normal/frozen at 1×, identical restored nominal snapshot, no omissions or alternate renderer, 2 s settle / 10 s sample per case. Temporarily uncapped with current VSync unchanged (turn OFF for headroom); restore original effective cap and station on exit. Compare both repetitions before selecting any layer-specific isolation or optimization. Frozen stops simulation and publications, not rendering. Existing broad GRAPHICS ISOL. remains available. No production renderer modifications.

**Phase I paired laptop isolation (9 December 2026).** [JSON](benchmarks/results/profile_2026-12-09T02-25-31_16084_214952860.json) / [TXT](benchmarks/results/profile_2026-12-09T02-25-31_16084_214952860.txt), runtime `682f35c`, same Windows N4200/HD505 ANGLE, Godot 4.7.2, 1366×768 fullscreen amber, VSync OFF, cap 0 (original 60 restored). All 16 cases completed, all normal cases advanced ten seconds and frozen cases zero; original station restored. Actual accepted Warehouse mask atlas/grouped fixed text and Reclamation native grouped mimic/lamps verified. Mean FPS by pass and mode; p99 columns are arithmetic means of the two per-case percentiles, not pooled percentiles:

| Page | Normal p1 / p2 FPS | Frozen p1 / p2 FPS | Normal / frozen mean FPS | Normal / frozen mean p99 (ms) |
| --- | ---: | ---: | ---: | ---: |
| Overview | 55.24 / 63.76 | 55.65 / 64.32 | 59.50 / 59.98 | 28.05 / 19.27 |
| Reclamation | 49.71 / 55.34 | 56.86 / 57.09 | 52.53 / 56.97 | 38.01 / 20.47 |
| Warehouse | 62.47 / 63.29 | 63.99 / 63.55 | 62.88 / 63.77 | 25.13 / 18.42 |
| Service Center | 52.50 / 52.11 | 54.07 / 54.19 | 52.31 / 54.13 | 41.36 / 21.65 |

Overview gains 15.4% normal and 15.6% frozen in the second pass at unchanged per-mode canvas counts, establishing meaningful host/run variation without identifying its cause. Reclamation and Service Center frozen repetitions remain stable; Warehouse normal/frozen are close. Current idle normal FPS is broadly consistent with prior accepted uncapped evidence, not proof of no regression or a matched comparison against main. First capped workload report is not reliable causal evidence of a static renderer regression. The recurring normal-case tails are stronger: Service p99 41.32/41.41 ms vs frozen 21.90/21.40; Reclamation 39.44/36.58 vs frozen 21.22/19.72; all four normal modes have higher p99. Freeze removes advancement, publication and related presentation updates together; this does not attribute the cost to any particular owner or CPU/GPU path. Do not revive raster caches or alternate native renderers on these results. If pursuing tails, use existing live profiler scopes for station advancement/publication, focused readings/refresh, Service geometry preparation/replay and Reclamation draw callbacks at matched rates/workloads; retain uninstrumented measurements as comparison. No further graphics omissions currently justified. Primary 1024×600 host, representative emergency/blocked/local workloads, long-duration material lifecycle and suspension/throughput remain unverified.

**Automatic timing follow-up (phase I).** CONFIG / DEBUG / LOGISTICS TIMING uses the existing detached runner for Reclamation and Service Center, nominal/active at 1×/5×, adjacent plain/instrumented pairs with alternating pair order (16 cases, 2 s warmup / 10 s sample). Preserve host rendering settings; attach case-local owner and presentation timing only at sampling start and detach before fixture replacement or cancellation. JSON retains actual workload endpoints, frame statistics and instrumented scope/step profiles; TXT summarizes major scopes. Compare paired overhead, scope inclusive maxima and exclusive totals, not GPU timings or exact per-frame attribution. Headless simulation endurance and matched throughput use the dedicated CI workflow; primary cyberdeck verification deferred at owner's direction.

**Phase I paired laptop timing (9 December 2026).** [JSON](benchmarks/results/profile_2026-12-09T02-51-46_1480_281319597.json) / [TXT](benchmarks/results/profile_2026-12-09T02-51-46_1480_281319597.txt), runtime `e4e4fbe`, same Windows N4200/HD505 ANGLE, Godot 4.7.2, 1366×768 fullscreen amber, VSync OFF, cap 60. All 16 cases completed, all normal sample intervals advanced exactly 10/50 simulated seconds, original station/cap restored. Plain/timed FPS differences <2% for every pair. Scope attachment occurs after warmup. Table gives plain/timed mean FPS, instrumented mean inclusive station step and instrument-specific mean inclusive callback (ms; Reclamation observed-register draw, Service full geometry composition/refresh):

| Page / workload | 1× plain / timed FPS | 5× plain / timed FPS | Step mean 1× / 5× ms | Callback mean 1× / 5× ms |
| --- | ---: | ---: | ---: | ---: |
| Reclamation nominal | 55.73 / 54.81 | 47.48 / 47.79 | 10.20 / 10.43 | 6.34 / 6.70 |
| Reclamation active | 52.80 / 52.80 | 47.48 / 47.47 | 9.86 / 10.60 | 7.78 / 6.59 |
| Service nominal | 50.90 / 50.73 | 46.80 / 46.09 | 9.88 / 11.18 | 10.37 / 9.09 |
| Service active | 51.67 / 51.96 | 47.03 / 46.96 | 9.53 / 9.52 | 8.93 / 8.77 |

All timed cases reuse elapsed electrical solve (zero fallback). Station demand, inclusive ~2.10–3.01 ms per call, twice per stepped second, dominates measured shared simulation work; summed exclusive logistics/warehouse/reclamation advancement ~0.64–0.80 ms per step. Reclamation readings ~1.70–2.26 ms, refresh ~0.32–0.40 ms, observed-register draw every publication; active material traces 538 calls / 100.781 ms total at 1×, 154 / 20.080 at 5× (different finite fixture phase coverage, not rate-only comparison). Service readings ~1.03–1.22 ms, refresh callback ~0.28–0.29 ms; deferred full authored composition `ui.service.geometry.refresh` ~8.77–10.37 ms per publication despite actual regional preparation only 1/0/5/2 times in nominal 1×, active 1×, nominal 5×, active 5× respectively (10/10/50/50 composition calls); text overlay submissions much more frequent. The retained regional geometry layer is working; composing and comparing unchanged geometry remains potential CPU work. Plain p95 at 5× ~38–42 ms compared with ~20–21 ms at 1×; step and publication costs recur more frequently at higher rate. These scopes explain plausible contributors to tails, not a synchronized frame-by-frame causal trace or GPU time. Do not double count inclusive parent and exclusive children. Only ten step samples at 1×, so p95/max coincide. No new static raster cache or renderer alternative justified. Potential optional follow-up: semantic region input equality before full Service composition, and Reclamation observed-register subregion invalidation keyed to actual displayed values; preserve ordered native output, interactions and telemetry gating. No speculative scheduler changes; owner decision required before further optimization.

**Phase I matched headless and endurance verification.** Dedicated [material servicing workflow](.github/workflows/material-servicing-benchmark.yml), [CI 48214619315](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/actions/runs/48214619315), runtime `e4e4fbe`, fixed main `6bd25f274b94f9c95d1f0936729ae69d53b991d3`, Godot 4.7.2 pinned checksum, Linux Intel Xeon 6975P-C runner. Three alternating uninstrumented nominal 600 s bulk runs on each revision: main 0.695359/0.712561/0.689679 s (median 0.695359, 862.86 steps/s); candidate 0.721776/0.720204/0.722445 s (median 0.721776, 831.28 steps/s), +3.80% elapsed. Instrumented nominal 0.727788/0.757849 s; demand exclusive 274.694→291.208 ms; diagnostics 118.928→121.077 ms; no claim of cross-revision state equivalence or identical equipment. Raw logs/artifact retention 30 days; preserve revision-specific summary here.

| Endurance case | Model work s | Steps/s | Adopted restores | Repairs ordinary / emergency | Scrap accepted / diverted |
| --- | ---: | ---: | ---: | ---: | ---: |
| 2 h instrumented uninterrupted | 8.912347 | 807.87 | 0 | 1 / 1 | 10 / 0 |
| 2 h single-step reconstructed | 8.612042 | 836.04 | 20 | 1 / 1 | 10 / 0 |
| 10 h plain uninterrupted | 42.018434 | 856.77 | 0 | 5 / 5 | 50 / 0 |
| 10 h single-step reconstructed | 42.682695 | 843.43 | 100 | 5 / 5 | 50 / 0 |

All 20/100 checkpoints, final full exported state and electrical forecast match in both comparisons. Repeated actual HND-01 faults and explicit authorizations, alternating ordinary and emergency with ordinary dispatch/MAT disabled, real installation and exactly-once removed-module receipt, no remaining repair/cargo obligations at checked settled boundaries. Both ten-hour paths admit 37 exports, final all racks 100 units, serialized state 52,024 bytes (same size at 2 h; not proof of unbounded-memory absence). All emergency missions used rack stock; no depot extraction or scrap overflow in this particular long workload. Capacity and reciprocal owner validation at active and settled checkpoints; not an independent global mass balance of strategic inputs or a fault-free ten-hour nominal sleep test. Actual ten-hour total wall 44.814421/45.611691 s incl checks; model work separate, no hardware timing gate. Two-hour scoped profile mean step 1.232 ms, p95 1.480, max 2.355; demand 40.64% of measured exclusive time, diagnostics 16.57%, readiness 9.83%; logistics/warehouse/reclamation advancement combined 6.81%; elapsed solver reused 7198/7200 steps. First attempt failed incorrect handler inspection record count; corrected and active checkpoints added at `e4e4fbe`, successful intended-head workflow. CI performance is not laptop or ARM64 throughput.

**Owner-reported primary hardware smoke (9 December 2026).** Exported `c4e82c9` on ROCK 4 SE Debian ARM64, native 1024×600: around 120 FPS MAIN and 80–90 FPS most other screens, no perceptible Electrical feeder entry hitch seen on Windows desktop. This is a qualitative observation, not a matched benchmark; exact VSync/cap, driver/backend, template, rates, workload and percentile data unrecorded. Lower display pixel count, platform/driver path and exported execution environment may contribute; no isolated cause or desktop-wide superiority claim. Current graphical architecture appears suitable for intended hardware; owner explicitly waived the controlled cyberdeck benchmark during PR closeout, accepting this qualitative evidence. No quantified ARM64 benchmark is claimed. Windows feeder-entry investigation is separate scope.

**Phase I bounded update optimization (owner approved; CI passed).** `8515120` retains Service's five native regions and nineteen independently reusable logical fragments; Reclamation's eleven ordered native register sections derive invalidation from the actual displayed values. The [installed instrument contracts](LOGISTICS_SYSTEM.md#operator-instruments-and-development-scope) own details. Added fragment reuse/composition and register section retention counters plus section draw scopes; cold Service command equivalence and locality regressions passed. No simulation, schema, rasterization, palette or native order change. Follow-up timing reports pushed at `f020e57` and evaluated below; owner accepted the optimized presentation on desktop.

**Phase I post-optimization comparison (9 December 2026).** [JSON](benchmarks/results/profile_2026-12-09T03-06-42_15892_244113502.json) / [TXT](benchmarks/results/profile_2026-12-09T03-06-42_15892_244113502.txt), runtime `8515120` versus `e4e4fbe`. All 16 matched cases completed; JSON metadata differs only in runtime revision, timestamp and total wall time (apart from case measurements). Same host, renderer and fullscreen 1366×768 settings, cap 60, VSync off. All corresponding fixture start/end observations and sample time windows match exactly; this is not full-state equivalence. Cap and original station restored. Timed/plain mean FPS differs by at most 1.2% in the new run.

| Page / workload / rate | Plain FPS before → after | Plain p95 ms | Plain p99 ms | Target exclusive ms per simulated second (timed) |
| --- | ---: | ---: | ---: | ---: |
| Reclamation nominal 1× | 55.73 → 54.11 | 19.90 → 19.81 | 35.43 → 33.03 | 6.34 → 2.88 |
| Reclamation active 1× | 52.80 → 52.88 | 20.25 → 20.24 | 40.04 → 35.16 | 7.78 → 4.37 |
| Reclamation nominal 5× | 47.48 → 48.78 | 39.61 → 33.67 | 41.06 → 35.82 | 6.70 → 2.87 |
| Reclamation active 5× | 47.48 → 47.51 | 38.22 → 35.75 | 41.93 → 38.10 | 6.59 → 3.54 |
| Service nominal 1× | 50.90 → 50.51 | 21.27 → 21.51 | 42.66 → 37.31 | 10.28 → 6.63 |
| Service active 1× | 51.67 → 50.57 | 20.73 → 21.28 | 41.32 → 36.41 | 8.93 → 5.80 |
| Service nominal 5× | 46.80 → 46.75 | 42.26 → 37.07 | 48.75 → 43.31 | 9.01 → 6.10 |
| Service active 5× | 47.03 → 47.41 | 41.39 → 36.22 | 42.82 → 39.78 | 8.74 → 5.83 |

Target metric sums exclusive ObservedRegisters section draw scopes (old single callback versus all new section callbacks), or Service geometry.refresh exclusive scope; normalize by the actual 10/50 simulated seconds, not the number of section callbacks. Reclamation target drawing falls 44–57%; refresh rises from 0.32–0.40 to 0.77–0.92 ms/step (section comparison overhead), leaving combined draw+refresh reductions of approximately 35–49%. Four line sections still redraw each publication; nominal cases have no other section draw scope calls, active cases additionally redraw export and occasional equipment/raw/reclaim work. Section call counts support locality; dedicated per-section retention counters are not present in the exported Reclamation graphics bucket. Service composition exclusive falls 32–36%, text drawing exclusive per step falls from 3.27–3.95 to 1.30–1.75 ms; fragment reuse 80/190, 90/190, 476/950, 454/950 (42–50%) for nominal/active 1×/5× respectively. Geometry preparation remains 1/0/5/2, canvas counts essentially unchanged. Text draw timing is associated evidence, not proof that all savings derive from fragment reuse.

Across eight plain cases, arithmetic means: FPS 49.99 → 49.82 (−0.34%); p95 30.45 → 28.19 ms (−7.4%); p99 41.75 → 37.36 ms (−10.5%); maxima 46.21 → 42.92 ms (−7.1%). These are means of case summaries, not pooled frame percentiles. Every plain p99 and max improves; all four 5× plain p95 improve 6–15%. Small FPS shifts in both directions and unrelated station-step timing shifts demonstrate host/run variation; single before/after runs cannot isolate exact end-to-end attribution. Targeted scopes and fragment/section evidence establish reduced update work; no static renderer change or new gameplay work indicated. Retain the optimization and stop targeted presentation work unless owner graphical checks reveal a defect. Owner accepted the optimized presentation and waived controlled primary-target verification; no hardware timing gate.

**Phase J closeout (9 December 2026).** Reviewed PR #82 against main for physical custody, recovery, received evidence, bounded restore validation, command identity/eligibility, retained rendering lifecycle and diagnostic cleanup. No general refactor or new gameplay mechanism. Owner Windows export preset changes preserved. Corrections:

| Runtime increment | Review correction |
| --- | --- |
| `cdcf140` | Require exact failed BT-01 outcome/cargo reciprocity in returning missions and parked drone custody; ordinary HND rejection feedback no longer labels emergency. |
| `8d83c88` | Validate each mixed return and receiving manifest quantity before summation; malformed integer-overflow regression checks. |
| `70bd04f` | Export Reclamation register retention counters through the correct profiler bucket; [smoke CI 48221845769](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/actions/runs/48221845769) passed project import, station, electrical and MFD suites including new tests. |
| `8fd890d` | Remove three unreferenced pre-mixed-return methods and unused return restore lane; retain controlled MAT. TRANSFER fixture and real ordinary/emergency/assigned owner paths. |

No save-format increment (55); the new checks reject malformed custody, not legitimately completed repair state. Latest intended-runtime [smoke CI 48222083849](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/actions/runs/48222083849) and [material benchmark CI 48222083864](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/actions/runs/48222083864) both passed. Final two-hour continuations matched all 20 checkpoints and final full state/forecast; model work 8.855/8.560 s (instrumented uninterrupted/plain reconstructed). Ten-hour continuations matched all 100 checkpoints and final state/forecast; 41.757/42.351 s model work (862.13/850.04 steps/s), 5 ordinary + 5 emergency rack repairs, 50 scrap units accepted, 37 exports, all four racks at 100 and serialized snapshot 52,024 bytes. These are measurements on the final CI runner, not a controlled across-run speedup claim. Historical phase-I endurance verification remains valid evidence for its runtime; do not treat superseded/canceled workflow runs as passed. Retain automated workload, focused isolation, timing and headless endurance tools for future regressions; the dedicated CI workflow has a branch-scoped push trigger and manual dispatch, not a universal main timing gate. Broader static renderer experiments and shared station demand/Windows feeder-entry optimization are not new PR requirements. Owner approved presentation, accepted qualitative primary hardware smoke and explicitly waived a controlled cyberdeck benchmark. No merge without explicit owner approval.

### Communications performance verification

Use the same pinned engine and host as the prior low-end laptop measurements. Use uninstrumented 600-second bulk comparisons and separate instrumented profiles before and after a substantive change. Capture exact Git HEAD and keep the JSON/TXT reports. Do not compare instrumented times directly against uninstrumented throughput. Run the fixture regressions first; no host timing threshold in CI.

```powershell
foreach ($case in @("nominal", "active", "remote", "network")) {
    & $godot --headless --path the-bunker-game --script res://tests/suspension_benchmark.gd -- --seconds=600 --case=$case --mode=bulk --export=1
    & $godot --headless --path the-bunker-game --script res://tests/suspension_benchmark.gd -- --seconds=600 --case=$case --mode=bulk --profile=1 --export=1
}
```

For short interactive comparisons, arm a live capture from CONFIG → DEBUG → PROFILER, visit the intended page and remain there for a fixed representative duration; return to CONFIG to end capture and export. Use 1x, matching palette, resolution, VSync and frame cap. Record observed FPS separately on NETWORK (idle, panning and traffic), WX-01 remote terminal (idle and download), and COMMS idle. Match initial state, navigation, input frequency and duration where practical; an expanded console capture is optional. The isolated graphical benchmark does not render these instruments.

Focused scopes for integrated comparisons:

| Concern | Scopes |
| --- | --- |
| Route search and invalidation | `network.path_reconstruct`, `network.invalidate_local` |
| Exchange and scheduling | `network.exchange_advance`, `network.schedule_remote`, `network.schedule_auto` |
| Projections | `network.full_readings`, `network.map_readings`, `network.remote_readings`, `ui.network_predictions` |
| Synchronous instruments | `ui.network_page`, `ui.remote_map`, `ui.remote_terminal`, `ui.comms_page`, `ui.comms_readings`, `ui.comms_refresh` |
| Panning and deferred drawing | `ui.network_pan`, `ui.network_draw_map`, `ui.network_draw_orbitals`, `ui.network_draw_ground`, `ui.network_draw_minimap`, `ui.network_draw_minimap_marks`, `ui.comms_draw_body`, `ui.comms_draw_header`, `ui.comms_draw_traffic`, `ui.comms_draw_rf` |

Inclusive scopes may overlap; compare exclusive costs or matching inclusive boundaries, not sums of nested work. Deferred CanvasItem callbacks measure CPU draw-command construction, not GPU work, render submission or all engine layout. Capture attachment is nullable, nonpersistent and gameplay-neutral; resolve the current attachment at draw time rather than holding a stopped capture. Idle COMMS need not produce RF draws. Since retained ground/miniature layers split scopes, compare combined calls/time with historical totals. Small instrumented deltas require uninstrumented confirmation.

For planner-only scaling, run `& $godot --headless --path the-bunker-game --script res://tests/network_benchmark.gd` from the repository root. The opt-in benchmark compares reconstructed 22-satellite and synthetic 50-satellite planner batches at 1x/5x, with HF and explicitly selected HEO bridges. Planner-only timing does not measure integrated exchanges, rendered FPS or cyberdeck performance.

The communications specification owns the current [route validity](COMMUNICATIONS_SYSTEM.md#routing-and-evidence), [map layers](COMMUNICATIONS_SYSTEM.md#network--reconstruction-and-further-development), [remote projections](COMMUNICATIONS_SYSTEM.md#unified-remote-node-interaction) and [orbital lookup](COMMUNICATIONS_SYSTEM.md#analytical-predictions-and-terrain) contracts. Do not retain time-dependent route ranking across intervals without independent dependency analysis. Current regressions compare structural proof reuse against the original validator over ACTIVE (90 s), REMOTE (90 s) and NETWORK (240 s) workloads; compare detached map fields and selected-node/aggregate job projections; verify supply/style parity, held commands, contact boundaries against a linear oracle, crop/resize/lifetime and draw retention where headless callbacks execute. These are finite equivalence checks, not proof of arbitrary topologies or rendered parity.

#### Measured pre-optimization baseline

Owner-provided JSON/TXT captures in `benchmarks/results/`, Windows Pentium N4200, Godot 4.7.2. Headless revision `66f22cc`, 600 simulated seconds per case, bulk, zero reported benchmark failures (clock checks; not full-state cross-partition comparison). The timings-on/off pairs are separate runs and show host variability; use matched comparisons rather than treating their difference as instrumentation overhead.

| Workload | Uninstrumented wall (s) | Instrumented wall (s) | Invalidation exclusive (ms / share) |
| --- | ---: | ---: | ---: |
| NOMINAL | 3.236 | 2.637 | 117.682 / 4.48% |
| ACTIVE | 4.591 | 4.305 | 319.522 / 7.44% |
| REMOTE | 3.767 | 4.019 | 1082.458 / 27.03% |
| NETWORK | 5.688 | 5.932 | 1650.375 / 27.88% |

Each profile recorded 2400 invalidation calls. REMOTE starts during a partial download, not a sustained repeated-download workload. Route reconstruction was significant in ACTIVE and NETWORK; remote scheduler exclusive cost was below 0.15% in all four cases.

Interactive revision `cddd237`, reported viewport 1067 × 600, 1x, 60 FPS cap, VSync on. Capture labels supplied by owner, in report timestamp order (UTC, 2 December 2026). Approximate capture-average frame rate is recorded frame gaps divided by wall duration, including navigation; the maximum gap is not attributable to a particular operation. Scope costs are mean inclusive times per invocation, not whole-frame or GPU measurements.

| Capture / report UTC | Duration (s) | Approx. FPS | Max frame gap (ms) | Map/page refresh (ms) | Terminal refresh (ms) |
| --- | ---: | ---: | ---: | ---: | ---: |
| G1 scrolling / 04:58:31 | 45.6 | 56.4 | 154.1 | 24.91 | — |
| G1 idle / 04:59:42 | 41.5 | 58.6 | 146.2 | 23.82 | — |
| G2 traffic / 05:03:51 | 56.9 | 56.4 | 175.5 | 33.75 | — |
| G3 terminal idle / 05:05:58 | 54.2 | 57.7 | 171.9 | 27.07 | 4.12 |
| G4 download / 05:07:37 | 37.2 | 56.7 | 181.4 | 27.88 | 5.84 |
| G5 COMMS idle / 05:09:25 | 44.6 | 50.9 | 397.4 | — | — |

G1 scrolling includes pointer panning (reported FPS drops); G5 had no connections or traffic. G5 publication averaged 20.38 ms but its internal COMMS cost was not separately scoped in this baseline. Network prediction work averaged 12.40–14.00 ms per map refresh; docked map accounted for 83–87% of the combined map/terminal cost. At this baseline, drawing and input costs were not isolated. The measured first pass below addresses timing-only projections, narrower map reads, reconciliation and COMMS/panning presentation.

#### First optimization pass — comparative evidence (2 December 2026)

Owner-provided reports at `052b81e` on the same Windows N4200/Godot 4.7.2 laptop; original headless `66f22cc`, live `cddd237`. All 600-second bulk cases completed with zero reported failures (clock checks only). Manual CI passed on the first pass after pan restoration/runtime corrections, as reported by owner.

| Case | Uninstrumented wall before → after (s) | Instrumented wall before → after (s) | Invalidation exclusive before → after (ms) |
| --- | ---: | ---: | ---: |
| NOMINAL | 3.236 → 2.367 | 2.637 → 2.549 | 117.682 → 114.66 |
| ACTIVE | 4.591 → 4.058 | 4.305 → 4.276 | 319.522 → 273.97 |
| REMOTE | 3.767 → 3.449 | 4.019 → 3.734 | 1082.458 → 770.56 |
| NETWORK | 5.688 → 5.459 | 5.932 → 5.334 | 1650.375 → 1189.91 |

All instrumented runs retain 2400 invalidation calls. REMOTE/NETWORK exclusive invalidation fell 28.8%/27.9%; retain structural proof reuse. Overall headless throughput increased in these samples but host variation limits causal attribution, particularly NOMINAL. Still far from the suspension objective; deeper simulation work deferred to a dedicated pass.

| Capture (new timestamp UTC) | Duration before → after (s) | FPS before → after | Mean refresh before → after (ms) |
| --- | ---: | ---: | ---: |
| G1 scrolling (08:02:09) | 45.6 → 36.0 | 56.36 → 54.09 | 24.908 → 16.859 |
| G1 idle (08:02:43) | 41.5 → 22.0 | 58.59 → 58.43 | 23.821 → 16.962 |
| G2 traffic (08:05:49) | 56.9 → 32.1 | 56.44 → 57.63 | 33.755 → 21.540 |
| G3 terminal idle (08:06:51) | 54.2 → 31.2 | 57.70 → 58.33 | 27.073 → 14.038 (map) |
| G4 download (08:08:01) | 37.2 → 31.0 | 56.67 → 57.84 | 27.883 → 14.190 (map) |
| G5 COMMS idle (08:08:48) | 44.6 → 23.5 | 50.95 → 57.49 | — → 8.759 |

Live settings match reported 1067 × 600, 60 FPS cap, VSync on, 1x. Labels matched by chronological order; manual capture duration, route/time state, navigation and pan intensity are not controlled. Owner reports scrolling felt smoother with noticeably higher observed FPS and notes differing navigation/pan frequency may explain lower whole-capture G1 average. Treat this as positive playtest evidence; no confirmed panning regression. The measured 422 pan calls averaged 0.049 ms; 423 main map and miniature draws averaged 2.777 and 1.000 ms, respectively, and the orbital layer drew once. This confirms retained orbitals and cheap controller callbacks and motivates remaining presentation optimization independently of the ambiguous FPS comparison. Timing prediction scopes fell to ~6.6–6.9 ms from ~12.4–14.0 ms; remote map refresh roughly halved. G5 idle COMMS drew body once, header 24 times; mean reading and refresh 4.361/4.355 ms, header draw 1.801 ms. Maximum capture gap decreased from 397 to 217 ms, but cannot attribute max gaps to an operation. No GPU measurement or claim of locked 60 FPS.

#### Subsequent communications optimization checkpoint

Manual CI [46839976643](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/actions/runs/46839976643) passed at `8d90484`, including indexed contact-window and retained-layer regressions. Further comparative captures were deliberately deferred. Additional gains from indexed identity/window lookups and retained ground/miniature rendering are not yet measured; no claim of locked 60 FPS or target-hardware visual parity. For a future focused comparison, repeat G1 panning/idle and G3/G4, inspect combined map drawing scopes and prediction costs, and repeat connected headless cases. The earlier capture data and benchmark pairs remain evidence for the measured first pass, not for later revisions.

### Historical simulation performance evidence

The following records preserve the measurement sequence and reasoning from the initial investigation. They describe their tested revisions, not current requirements, pending work or a mandatory development sequence. Current instructions and baseline appear above; raw JSON/TXT reports are retained in [benchmarks/results](benchmarks/results/README.md).

#### Initial advancement measurements

Measured on 1 December 2026 by the owner on Windows, Intel Pentium N4200 @ 1.10 GHz (4 logical CPUs), Godot 4.7.2 stable official console executable, benchmark revision `d6982bc` (simulation baseline `72300b7`). These are headless wall-clock results, not exported-build or cyberdeck measurements. The opt-in [suspension benchmark](the-bunker-game/tests/suspension_benchmark.gd) remains the reproducible starting workload for broader simulation optimization.

| Workload / simulated duration | Bulk (s) | Single (s) | Publish (s) | Sliced (s) |
| --- | ---: | ---: | ---: | ---: |
| Nominal, 600 s | 3.236025 | 4.142853 | 4.539854 | 3.984964 |
| Active HF and satellite download, 600 s | 10.693048 | 11.502343 | 11.882954 | 11.591123 |
| Nominal, 36,000 s | 179.697984 | — | — | — |

The ten-hour nominal bulk run achieved 200.34 steps/s (about 4.99 ms/step), nearly six times the 30 s target even without autosave, graphical or wake-policy overhead. The 600 s nominal single-step run took 28% longer than bulk; repeated call/observation overhead is a profiling candidate, not an isolated measurement. Representative MAIN reading construction took 0.451 s nominal and 0.412 s active over 600 publications; UI rendering was not measured. Sliced execution used a 12 ms nominal wall-clock budget, with measured work time 3.950 s nominal and 11.554 s active.

| Sliced latency measurement | Nominal | Active |
| --- | ---: | ---: |
| Maximum individual step (ms) | 8.281 | 5916.902 |
| Maximum batch (ms) | 14.712 | 5916.904 |
| Maximum frame-yield gap (ms) | 14.808 | 5917.194 |

The active workload contains one severe blocking step accounting for approximately 51% of sliced runtime. Source inspection identifies synchronous 24-hour ephemeris CSV generation in `satellite_contacts.gd` as a strong but unprofiled suspect. That provisional CSV-generation mechanic was subsequently retired in the DATA implementation; the active workload has changed. This historical result is not a measurement of current blocking latency. The general finding is that batch budgets do not bound latency within an individual expensive operation.

All three runs reported zero benchmark failures. Both 600 s workloads matched complete exported owner states across bulk, single, publish and sliced modes, including the fractional clock. The isolated synthetic alert probe stopped at +3 s. The ten-hour run completed all steps, but did not compare ten-hour advancement partitions. Actual graphical/input latency, real early interruption, within-step alert transitions, pre-sleep save overhead and future machinery workload costs remain unverified.

#### First graphical profile measurements (1 December 2026)

Owner-run Windows N4200 / Godot 4.7.2 reports in [benchmarks/results](benchmarks/results/README.md), tested revision `ae864d050f6a8558f68928dcb07bc61fe055d7aa`. All used the graphical single-step sliced runner, 12 ms target budget, 60 FPS cap and VSync enabled. All four completed the requested duration, matched the full uninstrumented single-step reference, and reported no mismatched owners or cancellation.

| Workload / simulated duration | Timing instrumentation | Measured batch work (s) | Measured wall (s) | Maximum batch (ms) | Maximum frame-start gap (ms) |
| --- | --- | ---: | ---: | ---: | ---: |
| Nominal, 60 s | On | 0.538 | 0.983 | 21.670 | 41.599 |
| Nominal, 600 s | On | 4.695 | 8.707 | 17.602 | 42.883 |
| Nominal, 600 s | Off | 4.855 | 9.106 | 23.243 | 46.756 |
| Distress, 600 s | On | 4.965 | 8.966 | 21.297 | 41.622 |

The instrumented nominal 600 s run happened to be faster than the uninstrumented run; the single pair does not isolate profiler overhead. Repeat matched runs when overhead or small gains matter. The instrumented nominal and distress maximum model-step times were 7.898 and 10.144 ms respectively (the step scope excludes pre-advance history). VSync/frame scheduling and verification are distinct from batch work; no active satellite or long-duration graphical measurement was made.

Exclusive measured scope time, not total wall time (600 s captures):

| Scope | Nominal (ms / share) | Distress (ms / share) | Calls in each run |
| --- | ---: | ---: | ---: |
| Electrical pre-advance history | 1027.5 / 22.11% | 1108.7 / 22.54% | 600 |
| Electrical diagnostics | 916.2 / 19.71% | 1045.0 / 21.25% | 600 |
| Station readiness | 660.4 / 14.21% | 662.2 / 13.46% | 1200 |
| Electrical solve | 492.7 / 10.60% | 432.6 / 8.79% | 600 |
| Station demand | 294.1 / 6.33% | 293.4 / 5.97% | 1200 |
| Network advance and reconcile | 379.9 / 8.17% | 386.7 / 7.86% | 600 each |
| Satellite advance | 280.8 / 6.04% | 273.6 / 5.56% | 600 |
| Station alerts | 192.5 / 4.14% | 322.9 / 6.56% | 600 |

Electrical history plus diagnostics consume 41.82% nominal and 43.79% distress in these single-step profiles. Source inspection confirms both scopes currently construct full detached electrical readings and a diagnostic assessment, then build observation records; the pre-advance history path deliberately does not update alert hysteresis. These scope timings do not yet isolate reading construction, assessment and history comparison. Bulk advancement samples pre-advance history only once per call, so do not project its single-step share onto bulk runs. In the nominal profile diagnostics alone account for approximately 25.3% of the inclusive station-step time, against 13.6% for the solver.

These findings led to the narrow observation/history pass, then shared power coordination and conditional solver investigation. The original observation, command/restore and alert semantics were retained. No model simplification was established by this initial measurement.

#### First electrical observation optimization (implemented and measured)

The first pass uses narrow detached electrical observation inputs, shared assessment with presentation-only work omitted, and an owner-local forecast revision to skip redundant pre-advance history samples. No change to one-second integration, allocation, coherent observation cadence, alert hysteresis, persisted state or provisional communications behavior. See [ELECTRICAL_SYSTEM.md](ELECTRICAL_SYSTEM.md#diagnostics-and-telemetry). The original full-reading/detailed/unconditional observation path is exercised by a test reference. Existing smoke tests continue to validate electrical and station behavior; new tests compare complete exported states, detailed reports and pre-boundary history timestamps across the two routes.

Owner-run repeat profiles at tested revision `93bdfba5b171746a91c38af2ea7f0771c38fa0af` (reports exported 1 December 2026, 22:10–22:12 UTC) matched the original N4200, engine, workload duration, graphical execution mode, 12 ms target budget, VSync and 60 FPS settings. All three completed and passed full-state comparison against an uninstrumented single-step reference; no mismatched owners or cancellation. The prior CI run for this revision passed import, station, electrical and interface tests, including the dedicated full-reading observation regression. These are complementary checks: the graphical reference uses the same optimized code, not the pre-optimization implementation.

| 600 s workload | Prior work (s) | New work (s) | Work reduction | Prior wall (s) | New wall (s) |
| --- | ---: | ---: | ---: | ---: | ---: |
| Nominal, timings on | 4.695 | 3.580 | 23.75% | 8.707 | 6.678 |
| Nominal, timings off | 4.855 | 3.575 | 26.36% | 9.106 | 7.068 |
| Distress, timings on | 4.965 | 3.656 | 26.37% | 8.966 | 7.042 |

Both instrumented repeats omit the electrical.history scope entirely (zero samples in these workloads); electrical.diagnostics retains 600 invocations, with measured cost decreasing from 916.2 to 720.3 ms nominal and 1045.0 to 798.6 ms distress. The eliminated redundant sample is the dominant improvement. Mean inclusive station-step cost (which excludes pre-advance history) changed from 6.034 to 5.902 ms nominal and 6.349 to 6.029 ms distress; do not claim the full batch improvement as an equivalent per-step or bulk improvement. Nominal instrumented median/P95/P99/max model-step times changed from 5.914/6.708/7.061/7.898 to 5.840/6.903/7.303/7.610 ms; distress from 6.183/7.212/7.730/10.144 to 5.974/6.870/7.091/7.743 ms. Frame-start gaps remain variable (nominal 39.178 ms; distress 44.405 ms). The matched pair of new timings-on/off nominal work times is within 0.13%; this does not establish exact instrumentation overhead. Single runs are directional evidence, not statistical guarantees. Ten-hour throughput had not yet been measured at this stage.

Remaining exclusive costs (600 s):

| Scope | Nominal (ms / share) | Distress (ms / share) |
| --- | ---: | ---: |
| Station readiness + demand | 1055.0 / 29.79% | 993.9 / 27.48% |
| Electrical diagnostics | 720.3 / 20.34% | 798.6 / 22.08% |
| Electrical solve | 519.5 / 14.67% | 465.1 / 12.86% |
| Network advance + reconcile | 384.1 / 10.85% | 383.6 / 10.60% |
| Satellite advance | 277.3 / 7.83% | 267.0 / 7.38% |
| Station alerts | 185.9 / 5.25% | 312.8 / 8.65% |

The remaining costs motivated the narrow shared communications power-coordination pass. Repeated request metadata and full consumer readings were avoidable, but both readiness passes were retained to preserve POST, restart and reservation semantics.

#### Shared power coordination pass (implemented and measured)

Routine communications electronics and heater requests omit registration descriptions and nominal ratings; the full form remains available for installation. The station reuses the same submitted request batch to obtain solved delivery by ID rather than constructing a second request vector. Electrical exposes a scalar delivered-power query for installed consumers, used for both allocation snapshots and local heater readiness. No persistent cache, additional coordinator, solver change, or change to readiness-pass order. The existing atomic batch validation and interval-start versus next-interval allocation distinction remain intact. No changes to provisional satellite archive, link or orbital gameplay.

Station regression coverage compares the new access path against full request metadata, regenerated allocation IDs and detached consumer reads, including initial registration, detached request data, active links, rack contention, direct power reassignment, POST recovery, heater changes and save/restore. Both demand submissions and readiness passes retained their cadence. Conditional readiness reconciliation was not implemented.

Owner-run repeat profiles at revision `b837bda639f24b554f1ea46780c076fee44bdf55` (1 December 2026, 22:20–22:21 UTC) used the same N4200, engine, graphical mode, duration, batch budget, VSync and 60 FPS cap. All three completed, with exact full-state matches against uninstrumented single-step references and no cancellation or mismatched owners.

| 600 s workload | Previous work (s) | New work (s) | Work reduction | Previous wall (s) | New wall (s) |
| --- | ---: | ---: | ---: | ---: | ---: |
| Nominal, timings on | 3.580 | 3.711 | -3.68% | 6.678 | 7.544 |
| Nominal, timings off | 3.575 | 3.207 | 10.29% | 7.068 | 6.043 |
| Distress, timings on | 3.656 | 3.399 | 7.03% | 7.042 | 6.200 |

| Exclusive scope / 600 s | Previous nominal (ms) | New nominal (ms) | Previous distress (ms) | New distress (ms) |
| --- | ---: | ---: | ---: | ---: |
| Station readiness | 739.9 | 564.7 | 677.1 | 497.6 |
| Station demand | 315.0 | 297.8 | 316.9 | 257.2 |
| Combined | 1055.0 | 862.6 | 993.9 | 754.9 |

Combined demand/readiness costs fell 18.24% nominal and 24.05% distress, with unchanged invocation counts (1200 each). The instrumented nominal run nevertheless took 3.68% more total work, with increases in other scopes despite no intended changes there; host/run variability and instrumentation overhead are not isolated by a single pair. The uninstrumented nominal and instrumented distress runs indicate a useful net improvement but not a guaranteed speedup. Compared with the initial graphical baseline, uninstrumented nominal work fell 33.93% (1.51x throughput) and instrumented distress work fell 31.55% (1.46x throughput). Nominal median/P95/P99/max model-step times were 6.106/6.825/7.202/9.222 ms and distress 5.554/6.364/6.777/7.639 ms. Bulk/ten-hour checkpoint follows below.

Remaining nominal exclusive costs: electrical diagnostics 810.0 ms (22.11%), electrical solve 578.3 ms (15.79%), combined demand/readiness 862.6 ms (23.55%), network advancement/reconciliation 437.8 ms (11.95%). Distress: diagnostics 792.1 ms (23.59%), electrical solve 462.5 ms (13.77%), demand/readiness 754.9 ms (22.48%), network advancement/reconciliation 375.1 ms (11.17%). These costs motivated the subsequent bulk checkpoint and conditional solver pilot.

CI for the measured revision failed six station assertions (three identical assertions on each access path) in the new power-coordination fixture. Electrical and interface suites passed, and no optimized/reference state mismatch was reported. Source inspection identified the fixture assumption that bus B would be unpowered without explicitly isolating the destination feeder. The test-only correction isolates FDR-02 before rack reassignment, checks zero delivery and observed unpowered state, retains link-release and recovery assertions, and restores feeder configuration. No production changes were made to remediate this failure. Corrected CI subsequently passed; see the bulk checkpoint below.

#### Ten-hour bulk throughput checkpoint (1 December 2026)

Owner-reported console output from the Windows N4200 laptop, Godot 4.7.2 stable official, using `--seconds=36000 --case=nominal --mode=bulk --export=1` with scope timing disabled after both optimization passes. The exact tested Git revision was not included in the pasted output; the exported JSON/TXT report (`profile_2026-12-01T22-28-15_1172_161767133`) can establish revision metadata when contributed.

| Metric | Original headless baseline | Current checkpoint | Provisional objective |
| --- | ---: | ---: | ---: |
| Simulated seconds | 36,000 | 36,000 | 36,000 |
| Measured wall (s) | 179.697984 | 159.364458 | <30 |
| Measured work (s) | 179.697983 | 159.364457 | <30, leaving room for suspension overhead |
| Steps/s | 200.3361 | 225.8973 | >1,200 |
| Mean wall time per step (ms) | 4.992 | 4.427 | <0.833 |

The measured reduction is 20.333526 s (11.32% less wall time; 12.76% higher throughput), materially smaller than the 33.93% uninstrumented graphical single-step work reduction. The original bulk path already amortized pre-advance history; graphical results cannot be projected directly onto bulk execution. One run per revision is directional evidence, not a statistically controlled speedup estimate. At that checkpoint the model would have required another 5.31x throughput improvement (81.18% less wall time), before actual suspension overhead or future station complexity. Bulk mode completed 36,000 steps, synthetic wake probe stopped at +3, and the script reported zero failures. This is not a long-duration cross-partition comparison, a graphical responsiveness measurement, or an implemented wake/suspension test. Zero reported batch/frame/step maxima in uninstrumented bulk mode mean those metrics were not measured.

The corrected power-coordination fixture and complete regression suite passed CI at `0ec711064445b3a95be2dbaeb0670fd3892471e0` ([run 46759127796](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/actions/runs/46759127796)). Both passes were retained. The next historical measurement isolated bulk costs before the conditional solver experiment.

#### Short instrumented bulk profile (1 December 2026)

Owner-reported headless nominal profile, tested revision `0ec711064445b3a95be2dbaeb0670fd3892471e0`, Windows Pentium N4200, Godot 4.7.2, 600 simulated seconds, `--mode=bulk --profile=1 --export=1`. Report stem `profile_2026-12-01T22-34-35_3920_5226859`. Wall/work 2.821578 s, 212.647 steps/s; measured exclusive scopes total 2.808516 s. 600 completed steps, zero reported failures, synthetic wake +3; bulk clock checks, not cross-partition equivalence. Mean/median/P95/P99/max model-step times 4.681/4.657/4.928/5.166/5.577 ms. No graphical frame or batch latency measured. Ordinary pre-advance history scope absent; full coherent electrical diagnostic observation retained.

| Exclusive scope | Calls | Total (ms) | Share |
| --- | ---: | ---: | ---: |
| Electrical diagnostics | 600 | 655.603 | 23.34% |
| Electrical solve | 600 | 435.926 | 15.52% |
| Station readiness | 1200 | 427.456 | 15.22% |
| Station demand | 1200 | 209.747 | 7.47% |
| Network advance/reconcile | 600 each | 313.036 | 11.15% |
| Satellite advance | 600 | 247.846 | 8.82% |
| Station alerts | 600 | 160.582 | 5.72% |
| Other exclusive scopes | — | 358.320 | 12.76% |

Electrical diagnostics plus solver accounted for 38.86%; readiness plus demand 22.69%. Even removing all measured solver cost would yield only about 1.18x throughput, ignoring check overhead, against the then-remaining 5.31x objective. This justified a contained owner-local shadow experiment, rather than a universal scheduling framework or fidelity reduction.

#### Conditional electrical solver shadow experiment (historical)

Stage one was a measurement-only experiment, with the original solver executed on every interval. At the historical revision below, the optional SOLVER PROBE control and headless `--profile=1 --solver-probe=1 --export=1` enabled before/after effective-constraint checks and exact post-integration retained-forecast versus solved-forecast comparison, including raw local charge reasons and persistent owner state. Rejected intervals were not tested for missed opportunities. The report separated checking, comparison and solve costs; estimated net savings excluded shadow snapshots and recording. The probe was retired during consolidation; these historical reports and the tested revision preserve the evidence, not a current executable option.

Owner-run N4200 headless bulk shadow profiles at revision `2622a95c2172e3e1afba6cab6862320242311673` (1 December 2026, 22:52–22:53 UTC; JSON/TXT reports committed in `benchmarks/results/`) completed 600 steps each with zero benchmark failures. CI for that revision passed import and all station, electrical and interface suites ([run 46763666048](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/actions/runs/46763666048)).

| Shadow metric / 600 steps | Nominal | Distress |
| --- | ---: | ---: |
| Eligible / verified | 600 / 600 (100%) | 22 / 22 (3.67%) |
| False positives | 0 | 0 |
| Rejected: buffer interruption episode | 0 | 577 |
| Rejected: main storage constraint changed | 0 | 1 |
| Check time (ms) | 136.340 | 20.820 |
| Shadow comparison time (ms) | 1022.373 | 34.344 |
| Elapsed-step solver wall time (ms) | 503.512 | 396.718 |
| Verified solver wall time (ms) | 503.512 | 14.526 |
| Estimated net saving (ms; not achieved) | 367.172 | -6.294 |
| Nested electrical.solve scope (ms) | 460.850 | 388.791 |
| Total shadow-run wall time (s) | 4.360386 | 3.068737 |

The verified-solve wall timer includes surrounding profiling bookkeeping; the nominal nested solve scope minus check time gives a more conservative 324.510 ms of potential measured work savings. Nominal validity checking averaged 227.2 microseconds per interval, versus 768.1 microseconds of nested solver time; distress checking averaged 34.7 microseconds per interval because the interruption guard usually short-circuited. The nominal check therefore consumes about 29.6% of measured solver scope cost. Distress shows small negative estimated benefit, not a correctness problem. The earlier ordinary bulk profile measured 2.821578 s for 600 nominal steps; its cost distribution and these shadow measurements suggest only modest whole-station gains, not a precise speedup estimate. Shadow wall times are not production benchmarks, since they include snapshot comparison, timing and recording overhead. No cross-partition comparison was requested, and 622 verified candidates are finite evidence, not proof for all configurations. The tested interval covers only ten simulated minutes, not all resource regimes over ten hours.

These results justified the next contained conditional execution pilot, without widening the validity rule or introducing a general invalidation framework.

#### Conditional solver execution pilot (implemented and consolidated)

Ordinary execution uses the conservative owner-local validity rule from the shadow experiment. When effective constraints match, retain the previous derived forecast after the original one-second resource and audit integration; otherwise solve normally. Reject active startup, non-AUTO operation and active buffer interruptions. Changed configuration and restored forecasts always solve, and the observation revision advances even on reuse. Coherent observations, station order and persistence are unchanged. An early rejected starting signature avoids the second signature. Temporary shadow snapshots and selection controls were removed after the paired measurements; ordinary captures collect only actual solver execution outcomes.

The developer/test-only unconditional override is runtime state, not serialized. Controlled graphical verification runs against an unprofiled unconditional reference and compares both complete persisted station state and full electrical forecast readings. Headless `--solver-compare=1` runs matched conditional and unconditional bulk advancement from the same reference-prepared fixture, separately measures both, then compares complete exported station state and final derived electrical forecast outside the timing window. Both reports identify `solver_mode` and mismatched owners; a mismatch fails the benchmark. See the [current reproducible commands](#current-reproducible-benchmark-commands). The `profile.solver_execution` reports elapsed reused/fallback/reference counts and first fallback reasons (historical reports also include shadow counts). `electrical.reuse_check` measures normal eligibility-check work; `electrical.solve` includes command solves as before. Uninstrumented reports do not collect execution counters. Historical shadow runs are not throughput baselines. The measured short and long paired results are recorded below. Single-run ordering and host variability remain limitations; repeat if the measured difference is small.

New deterministic regressions exercise actual skipped solves and exactly one observation revision increment per elapsed interval, exact forecast/state/conservation through resource constraints and startup/AUTO transitions, uninstrumented restored continuation, and a mixed station trajectory with checkpoints, diagnostic history/alerts and restoration. No proof for every future configuration is implied; the test reference and full fallback remain. No analytical advancement or sleep feature is introduced. See [ELECTRICAL_SYSTEM.md](ELECTRICAL_SYSTEM.md#conditional-electrical-solving-implemented).

Owner-run paired headless bulk reports at revision `766695d699ddf491a8f4f3ddca1b20d051157e2f` (1 December 2026, 23:02–23:03 UTC, Windows N4200, Godot 4.7.2) completed all 600 steps in each run, with zero benchmark failures and exact exported station state and electrical forecast matches. Complete CI at this revision passed ([run 46765540776](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/actions/runs/46765540776)).

| Paired workload | Unconditional wall (s) | Conditional wall (s) | Wall reduction | Throughput change |
| --- | ---: | ---: | ---: | ---: |
| Nominal, uninstrumented | 2.753782 | 2.420879 | 12.09% | +13.75% |
| Nominal, instrumented | 2.936357 | 2.584647 | 11.98% | +13.61% |
| Distress, uninstrumented | 3.399582 | 4.867179 | -43.17% | -30.15% |

Nominal instrumented execution reused 600/600 intervals (zero fallback, shadow or reference steps), with zero `electrical.solve` invocations during measurement. The unconditional reference ran 600 solves costing 456.821 ms; conditional validity checks cost 133.466 ms, or 222.4 microseconds/step. Electrical step inclusive cost decreased from 521.270 to 192.858 ms (-63.00%); allocation calculation replaced by checking costs 70.78% less. Total measured wall savings 351.710 ms; other scope costs largely matched. Electrical diagnostics still invoked 600 times (675.898 vs 673.994 ms). Nominal median/P95/P99/max station step times improved from 4.893/5.069/5.278/5.994 to 4.286/4.531/4.694/5.090 ms. The two nominal pairs consistently support an approximately 12% short-workload wall-time reduction; see the subsequent ten-hour checkpoint below.

The initial distress pair had an additional 1.467597 s (2.446 ms/step) of conditional wall time, far beyond the measured shadow eligibility cost. Since that pair had no timing instrumentation, the cause could not be established.

Repeat paired headless bulk runs at `de606938ced3ac17470e699aecc24ea04aab3b50` (1 December 2026, 23:06–23:07 UTC; no production code changes since the first pair) did not reproduce the slowdown. All four reports completed 600 steps, with zero failures and exact final exported state and electrical forecast equivalence.

| Repeated distress workload | Unconditional wall (s) | Conditional wall (s) | Wall reduction |
| --- | ---: | ---: | ---: |
| Uninstrumented | 2.849479 | 2.830157 | 0.68% |
| Instrumented | 2.989012 | 2.989214 | -0.007% |

The instrumented conditional run reused 22 intervals and solved 578; fallback reasons were 577 buffer interruption episodes and one changed main storage constraint, exactly matching the shadow predictions. The solver scope fell from 390.202 to 375.595 ms; the check cost 14.685 ms, approximately offsetting that saving. Inclusive electrical step cost was 453.038 vs 462.195 ms; total wall difference only 0.202 ms. Median/P95/P99/max station step times were 4.920/5.281/5.598/7.691 ms unconditional vs 4.935/5.246/5.730/9.843 ms conditional. Latency tails remain variable; neither improvement nor regression in distress latency is established by this sample. The earlier outlier is consistent with run-to-run variation, not a reproducible 43% slowdown; its exact cause is unknown. Same-order paired runs remain susceptible to host effects.

Retain the conservative implementation: the approximately 12% nominal improvement is repeatable across the two instrumentation modes, distress has no reproducible material wall-time penalty, and the paired comparisons and regression tests pass. Consolidation removes the stage-one shadow-only snapshots, counters, UI and CLI option while retaining the actual validity rule, unconditional test reference, profiling counters, boundary regressions and report files. Exact raw local auxiliary records are also checked in the consolidated electrical regression. No new optimization or wider eligibility is introduced. The final consolidated revision passed CI as recorded below.

#### Final ten-hour nominal checkpoint

The owner ran the consolidated revision `1bdbf8f869e0ffef9cf4d28d52bb8b75fc5599e0` on the same Windows Pentium N4200 laptop with Godot 4.7.2, using uninstrumented headless bulk `--seconds=36000 --case=nominal --mode=bulk --solver-compare=1 --export=1`. Both reports (1 December 2026, 23:18:55 UTC) completed all 36,000 steps, with zero benchmark failures and exact final exported station state and electrical forecast equivalence.

| Ten-hour checkpoint | Wall (s) | Simulated seconds per real second |
| --- | ---: | ---: |
| Initial implementation | 179.697984 | 200.34 |
| After observation and coordination optimizations, before reuse | 159.364458 | 225.90 |
| Consolidated, unconditional reference | 168.031798 | 214.25 |
| Consolidated, conditional | 145.323949 | 247.72 |
| Provisional suspension objective | 30 | 1200 |

The same-build pair saves 22.707849 s (13.51% less wall time; 15.63% greater throughput), consistent with the earlier short nominal pairs. Against the initial historical checkpoint the conditional run is 19.13% shorter (23.65% greater throughput), and against the pre-reuse checkpoint it is 8.81% shorter. Cross-revision comparisons include host/run variability and are not an isolated measurement of solver reuse; the unconditional reference itself took longer than the earlier pre-reuse run. The same-build pair is the strongest estimate of conditional execution's benefit for this trajectory.

Both the consolidated revision and the subsequent report-upload revision `59e82de151c4f022de611f39eb52eba8178bb9d9` passed the complete geometry, import, station, electrical and interface CI checks (runs [46767390942](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/actions/runs/46767390942) and [46768660646](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/actions/runs/46768660646)).

The pilot is complete on the available evidence. The ten-hour comparison verifies final state and forecast, not each intermediate forecast, every possible command schedule, long-run reuse counts (timings were disabled), or graphical responsiveness. Short boundary regressions provide complementary intermediate checks. Retain the conservative validity rule, unconditional reference, and profiler. The provisional 30-second objective still requires approximately 4.84 times current throughput, before suspension-specific overhead or future station complexity; do not treat this result as a completed suspension implementation. Terminal suspension stays deferred. Future optimization should be driven by gameplay development and measured bottlenecks, not obligatory migration of every subsystem.

## Distribution — future verification

The repository contains a Linux ARM64 export preset in [`the-bunker-game/export_presets.cfg`](the-bunker-game/export_presets.cfg), with separate executable/PCK output and a machine-relative Desktop destination; no Windows preset is committed. The owner has successfully run an ARM64 export on the cyberdeck (see rendering investigation findings); the precise build configuration and reproducible distribution procedure remain unverified. Before distribution, establish reproducible Windows x86-64 and Linux ARM64 presets with matching engine templates and explicit out-of-tree output paths. Verify actual builds, Compatibility rendering, MFD input and performance on intended hardware. Audit PLAT-001 identified incomplete export configuration, not demonstrated platform incompatibility; a successful Linux host resource-pack run does not establish ARM64 or Windows operation.

## Historical audit evidence

The [30 November 2026 audit report](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/blob/1691b40e788a912094e81e09d145b8b66a5f97cb/Meridian-Station-Technical-Audit.md) reviewed `be3e368` and remains on branch `archive/audit-2026-11-30`. Remediation PRs #45–48 are included in the immutable [v0.1.2.1 release](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/releases/tag/v0.1.2.1) at `197205d`, with `Meridian-Station-Audit-Archive.zip` attached.

Reuse relevant investigations, benchmark workloads and rendered captures for major changes; see INDEX.md and evidence/README.md in the archive. The runner targets the original audited commit. Adapt the baseline, fixtures and expected outcomes for newer code: some probes count reproduction of old defects as success. The merged smoke regressions cover the corrections. Do not turn all archived experiments into routine CI checks.

Archived headless Linux x86-64 profiles and endurance results provide comparative evidence under matching workloads and environments, not frame times, performance budgets or evidence of cyberdeck performance.

## Continuous integration

The workflow runs automatically on every branch push (`push`), including documentation and benchmark pushes and merges to main; manual `workflow_dispatch` remains available. Branches created before the policy change must incorporate the updated workflow before their pushes trigger it. On Ubuntu Linux it checks the COMMS geometry and runs the geometry validator regressions before installing the SHA-256-verified Godot 4.7.2 stable release. It then imports the project and runs the station, electrical and interface smoke tests. Nonzero exit status, missing smoke success summaries or reported engine/script errors fail the job. Superseded runs for the same ref are canceled. Keep the engine pin and checksum in sync. See the [Godot smoke tests workflow](.github/workflows/godot-smoke.yml).

Before merging, verify a successful automatic Godot smoke CI run on the intended revision. The headless Linux workflow runs the COMMS geometry check (`python3 tools/generate_comms_geometry.py --check`), geometry validator tests (`python3 -m unittest discover -s tools -p 'test_generate_comms_geometry.py'`), project import and all three Godot smoke scripts on every push. Run equivalent checks locally where practical. Manual `workflow_dispatch` remains available (GitHub Actions → Godot smoke tests → Run workflow → select the tested branch, or `gh workflow run godot-smoke.yml --ref <branch>`); do not routinely request a manual run after a push. Rapid successive pushes cancel superseded runs on the same ref; verify the latest intended revision. Routine smoke tests should exercise short representative boundary workloads; reserve long-duration advances for opt-in benchmarks. The offline orbital-baseline generator has a separate `python3 tools/generate_orbital_baseline.py --check` mode (requires NumPy); use it when changing its inputs or generated orbital data. It is not currently a CI step. Graphical, Windows/Linux ARM64 export and target-hardware validation are separate. Keep generated script UIDs and asset import metadata in Git and keep the `.godot` cache out of it.
