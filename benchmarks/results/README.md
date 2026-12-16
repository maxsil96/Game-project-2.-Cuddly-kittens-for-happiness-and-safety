# Simulation profiler results

The in-game CONFIG → DEBUG → PROFILER instrument exports timestamped JSON and TXT reports here when running from a repository checkout. LOGISTICS BENCH and GRAPHICS ISOLATION automatically export on completion or interruption and return to PROFILER. Exported games use a writable user-data directory instead. Use OPEN FOLDER to find the actual destination. Commit only captures relevant to the investigation; the game does not perform Git operations.

Report files contain timing aggregates and hardware/engine/build metadata, not gameplay saves. A Git revision may be unknown outside a readable checkout (for example exported builds); loose/packed refs and linked worktrees are supported. Note the exact tested commit and any local changes in the PR when contributing measurements. Compare like-for-like workloads, profiling settings and execution modes. Graphical sliced runs include frame scheduling; headless bulk runs are the raw-throughput baseline. See [TECHNICAL_BASELINE.md](../../TECHNICAL_BASELINE.md).

## Rendering alignment (PR #77, 2026-12-04)

- Main `e9b023c`: [JSON](profile_2026-12-04T01-32-47_7968_201554343.json) / [TXT](profile_2026-12-04T01-32-47_7968_201554343.txt).
- Candidate `2418420`: [JSON](profile_2026-12-04T01-37-38_14104_213091095.json) / [TXT](profile_2026-12-04T01-37-38_14104_213091095.txt).

Same Windows N4200/HD505 and Godot 4.7.2 settings, but actual main lacks the new per-instrument capture buckets and workloads differ. See the [technical interpretation](../../TECHNICAL_BASELINE.md#existing-instrument-alignment--pr-77-2026-12-04) and [full historical record](../../docs/engineering/INSTRUMENT_ALIGNMENT_PLAN.md). Preserve these raw reports without rewriting them. Cyberdeck graphical acceptance deferred; no ARM64 measurement implied.

## Warehouse and shared instruments (PR #79, 2026-12-05–07)

Windows N4200 / HD505, Godot 4.7.2. See [interpretation and CI simulation evidence](../../TECHNICAL_BASELINE.md#warehouse-performance-and-acceptance--pr-79).

| Capture (revision) | JSON | TXT |
| --- | --- | --- |
| Cassette/idle retention, original rail isolation (`e0adc4c`) | [JSON](profile_2026-12-05T04-05-30_11100_169302576.json) | [TXT](profile_2026-12-05T04-05-30_11100_169302576.txt) |
| Rail atlas + same-run native reference (`4c4f13a`) | [JSON](profile_2026-12-05T04-16-45_15132_130120634.json) | [TXT](profile_2026-12-05T04-16-45_15132_130120634.txt) |
| Fixed caption grouping + same-run native reference (`5e09726`) | [JSON](profile_2026-12-05T04-36-10_12940_124576338.json) | [TXT](profile_2026-12-05T04-36-10_12940_124576338.txt) |
| Earlier candidate shared comparison (`ebad91c`, Dec 5) | [JSON](profile_2026-12-05T04-50-40_1520_304071198.json) | [TXT](profile_2026-12-05T04-50-40_1520_304071198.txt) |
| Matched main-derived comparison (`2e9a4ff`, Dec 7) | [JSON](profile_2026-12-07T15-31-10_15200_303043479.json) | [TXT](profile_2026-12-07T15-31-10_15200_303043479.txt) |
| Matched candidate (`2595c96`, Dec 7) | [JSON](profile_2026-12-07T15-39-44_12620_306197784.json) | [TXT](profile_2026-12-07T15-39-44_12620_306197784.txt) |

The second exports at 04:05:34, 04:16:47 and 04:36:28 contain identical parsed measurements to their respective first exports, not independent runs. Retain existing raw files unchanged. December 7 captures are the matched comparison; December 5 candidate illustrates host drift, not an additional baseline. No current ARM64 measurement or active-operation FPS guarantee.

## Material servicing (PR #82)

Use CONFIG → DEBUG → LOGISTICS BENCH for the 16-case nominal/active 1×/5× baseline. See [protocol and interpretation](../../TECHNICAL_BASELINE.md#graphical-performance-comparisons). Compare the same host/settings and inspect the JSON workload observations; preserve raw reports and add links once results have been evaluated. First laptop baseline (`4886d8e`): [JSON](profile_2026-12-09T02-13-47_15444_225682973.json) / [TXT](profile_2026-12-09T02-13-47_15444_225682973.txt). All sixteen cases completed; see [interpretation](../../TECHNICAL_BASELINE.md#material-servicing-checkpoint--pr-82). Follow up using LOGISTICS ISOL. (two reversed-order passes, uncapped nominal normal/frozen).

Paired laptop isolation (`682f35c`): [JSON](profile_2026-12-09T02-25-31_16084_214952860.json) / [TXT](profile_2026-12-09T02-25-31_16084_214952860.txt). All sixteen cases completed; original station and cap restored. The paired results demonstrate run variation and repeatable normal-mode frame tails; see [interpretation](../../TECHNICAL_BASELINE.md#material-servicing-checkpoint--pr-82). No further static rendering change justified by this evidence alone.

Paired laptop timing (`e4e4fbe`): [JSON](profile_2026-12-09T02-51-46_1480_281319597.json) / [TXT](profile_2026-12-09T02-51-46_1480_281319597.txt). Sixteen cases completed; instrumented/plain FPS pairs within 2%. Reclamation register draw and Service composition dominate instrument-specific measured update work. [Material servicing CI 48214619315](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/actions/runs/48214619315) passed matched throughput and 2 h/10 h checkpoint/restore comparisons; see [technical evidence](../../TECHNICAL_BASELINE.md#material-servicing-checkpoint--pr-82) for preserved timings and limitations. CI raw logs/artifacts are temporary.

Post-optimization timing (`8515120`): [JSON](profile_2026-12-09T03-06-42_15892_244113502.json) / [TXT](profile_2026-12-09T03-06-42_15892_244113502.txt). Matched evaluation in [technical baseline](../../TECHNICAL_BASELINE.md#material-servicing-checkpoint--pr-82): all 16 cases match workload endpoints/windows; lower target update costs and p99 frame times, broadly unchanged mean FPS. Raw reports unchanged; owner accepted optimized desktop presentation and waived controlled primary-target benchmarking based on qualitative exported-build testing. No new ARM64 performance measurement.

## COMMS instrumentation modernization and Windows sampling (PR #83)

See [measured evidence and interpretation](../../TECHNICAL_BASELINE.md#comms-modernization--paired-rendering-and-hardware-attribution-pr-83-2026-12-09) and [preferred automated comparison procedure](../../docs/engineering/RENDERING_GUIDE.md#automated-windows-graphical-comparison-preferred-workflow). The earlier G1–G5 individual experiments and rejected variants are linked in the technical baseline; do not revive the temporary modes. Same laptop N4200 / HD505, Godot 4.7.2 Compatibility ANGLE D3D11, 1366×768 fullscreen Amber, overlay on, uncapped VSync off.

| Evidence | JSON | TXT |
| --- | --- | --- |
| Ordinary main 2a0e539 | [report](profile_2026-12-09T20-17-01_15724_304989319.json) | [report](profile_2026-12-09T20-17-01_15724_304989319.txt) |
| Ordinary PR dd2ff71 | [report](profile_2026-12-09T20-23-45_12224_306026333.json) | [report](profile_2026-12-09T20-23-45_12224_306026333.txt) |
| Viewport timing main 1c5f23d | [report](profile_2026-12-09T20-39-51_13216_111070946.json) | [report](profile_2026-12-09T20-39-51_13216_111070946.txt) |
| Viewport timing PR d3f2c12 | [report](profile_2026-12-09T20-42-54_5828_111832553.json) | [report](profile_2026-12-09T20-42-54_5828_111832553.txt) |
| Automated runner first attempt (failed before cases) | [report](render_sampler_20261209T213116018Z-15732.json) | [report](render_sampler_20261209T213116018Z-15732.txt) |
| Automated main control | [report](profile_2026-12-09T21-39-03_6540_48439812.json) | [report](profile_2026-12-09T21-39-03_6540_48439812.txt) |
| Automated PR sampled | [report](profile_2026-12-09T21-39-51_2668_47584567.json) | [report](profile_2026-12-09T21-39-51_2668_47584567.txt) |
| Automated PR control | [report](profile_2026-12-09T21-40-39_12456_46782462.json) | [report](profile_2026-12-09T21-40-39_12456_46782462.txt) |
| Automated main sampled | [report](profile_2026-12-09T21-41-26_6696_46517002.json) | [report](profile_2026-12-09T21-41-26_6696_46517002.txt) |
| Automated consolidated (complete) | [report](render_sampler_20261209T213712256Z-14188.json) | [report](render_sampler_20261209T213712256Z-14188.txt) |

The automated raw scene protocol retains its historical ETW name; no ETW trace was started. Baseline 1c5f23d / candidate d45e4e1. All four complete, exact frozen workloads; 40 CPU intervals and GPU queries, no sampling errors. Preserve the failed attempt as tooling evidence only, not a hardware result. Push selected raw pairs and consolidated summaries, not temporary worktrees, local import logs or raw ETL. Do not rewrite raw files or treat hosted CI as target performance evidence.

G6 native-driver probe: [JSON](profile_2026-12-09T21-57-32_15600_47263813.json) / [TXT](profile_2026-12-09T21-57-32_15600_47263813.txt), 08ba01b. Confirmed engine fallback to ANGLE; not native performance. Consolidated bundle missing because the runner did not finish cleanup; raw pair is valid. Do not rerun G6 simply to recreate a missing summary.

G7 caption/value ordering (retired): [consolidated JSON](render_sampler_20261209T220736194Z-2960.json) / [TXT](render_sampler_20261209T220736194Z-2960.txt), 08ba01b vs 2c1aa28. [Baseline control](profile_2026-12-09T22-09-26_1812_47378407.json), [candidate sampled](profile_2026-12-09T22-10-14_10160_46792159.json), [candidate control](profile_2026-12-09T22-11-02_15980_46803078.json), [baseline sampled](profile_2026-12-09T22-11-50_4532_47076100.json), corresponding TXT pairs retained. Four valid cases; 10 fewer draws but no robust FPS gain. Do not revive the candidate by default.

G9 composed glyphs (retired): [consolidated JSON](render_sampler_20261209T222920343Z-2684.json) / [TXT](render_sampler_20261209T222920343Z-2684.txt), 08ba01b vs 7bb94d4. Four complete cases, unchanged 340 draws, 44 fewer instances and 88 fewer primitives, contradictory control/sample FPS deltas. Raw pairs:

| G9 case | JSON | TXT |
| --- | --- | --- |
| Baseline control | [report](profile_2026-12-09T22-31-17_276_47271071.json) | [report](profile_2026-12-09T22-31-17_276_47271071.txt) |
| Candidate sampled | [report](profile_2026-12-09T22-32-05_15368_47078337.json) | [report](profile_2026-12-09T22-32-05_15368_47078337.txt) |
| Candidate control | [report](profile_2026-12-09T22-32-53_15500_46886686.json) | [report](profile_2026-12-09T22-32-53_15500_46886686.txt) |
| Baseline sampled | [report](profile_2026-12-09T22-33-41_10572_46945065.json) | [report](profile_2026-12-09T22-33-41_10572_46945065.txt) |

Retain all raw pairs unchanged. See [interpretation and recovery checkpoint](../../TECHNICAL_BASELINE.md#comms-modernization--paired-rendering-and-hardware-attribution-pr-83-2026-12-09). G8 subsequently executed; see following entry.

G8 separate-render-thread diagnostic (failed at Separate startup, concluded on laptop): [consolidated JSON](render_sampler_20261209T224826051Z-13696.json) / [TXT](render_sampler_20261209T224826051Z-13696.txt), [Safe raw JSON](profile_2026-12-09T22-49-46_7572_47532518.json) / [TXT](profile_2026-12-09T22-49-46_7572_47532518.txt), same db70aae revision. Safe valid; Separate no report, access violation after GLAD initialization error (owner console); remaining cases skipped, cleanup successful. Not a performance comparison. No raw file from failed case expected; preserve existing four files unchanged. Do not rerun this failing configuration by default.

Optimization investigation closed by owner after G8. The retained game tree matches the measured optimized pre-G7 implementation; use the existing ordinary and sampler results for that runtime, not the retired G7/G9 variants. Residual laptop deficit (~20% vs main) accepted for phase closure, 60 FPS target not achieved. Final correctness/graphical/active review and merge approval separate. See [closure](../../TECHNICAL_BASELINE.md#comms-modernization--paired-rendering-and-hardware-attribution-pr-83-2026-12-09). No raw report modifications.

Historical scene aliases: `the-bunker-game/tests/comms_component_compare.tscn` and `comms_panel_compare.tscn` now use the default ordinary shared graphics protocol; the experimental component/panel modes have been retired. Do not launch them expecting the old comparisons. Use the existing shared graphics comparison or the explicit timing/frozen scenes as appropriate. Kept unchanged for measured game-tree identity. No additional idle benchmark requested during final review.

## Shared-shell offline baking pilot (PR #87)

All evidence below dates from 2026-12-10. [Technical baseline](../../TECHNICAL_BASELINE.md#shared-shell-modernization-and-offline-pilot) summarizes accepted interpretation and limitations; the [preserved full quantitative record](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/blob/f5a12934eabc3311ba231507ad072b0615c6dfc4/TECHNICAL_BASELINE.md#shared-shell-modernization-and-offline-pilot) retains exact historical findings; the [offline baking playbook](../../docs/engineering/OFFLINE_BAKING_GUIDE.md) owns the retained technique. Preserve historical failures as evidence, not current instructions.

| Capture | Raw reports |
| --- | --- |
| QUICK A/B modernization | [Combined JSON](render_sampler_20261210T023110592Z-12936.json) / [TXT](render_sampler_20261210T023110592Z-12936.txt); [A](profile_2026-12-10T02-32-53_9072_40012829.json) / [TXT](profile_2026-12-10T02-32-53_9072_40012829.txt); [B](profile_2026-12-10T02-33-34_15700_39602182.json) / [TXT](profile_2026-12-10T02-33-34_15700_39602182.txt) |
| Isolated skin probes | [V1](shell_bake_probe_2026-12-10T02-50-07_17848/manifest.json), [V2](shell_bake_probe_v2_2026-12-10T03-01-17_14444/manifest.json) |
| Initial laptop real-shell failures | [Generation](shell_bake_generate_2026-12-10T03-21-34_10808/manifest.json), [import failure](shell_bake_verify_2026-12-10T03-22-44_11716/manifest.json), [corrected imports / failed fidelity](shell_bake_verify_2026-12-10T03-27-47_10896/manifest.json), [root diagnosis](shell_bake_diagnose_2026-12-10T03-32-22_14812/manifest.json) |
| Corrected ten-key schema 2 | [Generation](shell_bake_generate_v2_2026-12-10T03-40-42_14768/manifest.json), [verification](shell_bake_verify_2026-12-10T03-41-12_9632/manifest.json) |
| MFD-only QUICK B/C | [Combined JSON](render_sampler_20261210T034531261Z-14460.json) / [TXT](render_sampler_20261210T034531261Z-14460.txt); [B](profile_2026-12-10T03-47-20_3012_41734235.json), [C](profile_2026-12-10T03-48-03_6532_41830595.json) |
| Schema 3 compact clipping failure | [Generation](shell_bake_generate_v3_2026-12-10T03-57-09_7648/manifest.json), [verification](shell_bake_verify_2026-12-10T03-57-46_11648/manifest.json) |
| Schema 4 laptop pass | [Generation](shell_bake_generate_v4_2026-12-10T04-01-18_13056/manifest.json), [verification](shell_bake_verify_2026-12-10T04-02-01_10560/manifest.json) |
| Twelve-control STANDARD B/C | [Combined JSON](render_sampler_20261210T040620145Z-12552.json) / [TXT](render_sampler_20261210T040620145Z-12552.txt); [C](profile_2026-12-10T04-10-12_6604_164078755.json), [B](profile_2026-12-10T04-12-58_9328_163982943.json) |
| Desktop projection mismatch | [Generation](shell_bake_generate_v4_2026-12-10T04-28-32_6056/manifest.json), [failed verification](shell_bake_verify_2026-12-10T04-28-45_8492/manifest.json) |
| Corrected desktop pass | [Generation](shell_bake_generate_v4_2026-12-10T04-34-33_6684/manifest.json), [verification](shell_bake_verify_2026-12-10T04-34-43_17488/manifest.json) |
| Cyberdeck pass | [Generation](shell_bake_generate_v4_2026-12-10T04-42-41_1623/manifest.json), [verification](shell_bake_verify_2026-12-10T04-43-31_1659/manifest.json) |
| FULL steady-state laptop B/C (1×/5×) | [Combined JSON](render_sampler_20261210T053422874Z-12136.json) / [TXT](render_sampler_20261210T053422874Z-12136.txt); [B](profile_2026-12-10T05-43-07_12928_453827575.json) / [TXT](profile_2026-12-10T05-43-07_12928_453827575.txt); [C](profile_2026-12-10T05-50-42_7192_453527099.json) / [TXT](profile_2026-12-10T05-50-42_7192_453527099.txt) |
| ANGLE projection correction / repeat native pass | [Generation](shell_bake_generate_v4_2026-12-10T05-52-44_14044/manifest.json), [verification](shell_bake_verify_2026-12-10T05-53-14_128/manifest.json) |
| Laptop runtime transition/resource gate | [Acceptance manifest](shell_bake_acceptance_2026-12-10T06-05-33_12052/manifest.json) |
| Windows exported runtime/resource gate | [Acceptance manifest](shell_bake_acceptance_2026-12-10T06-11-34_11004/manifest.json) |
| Production default startup / laptop runtime recheck | [V2 acceptance manifest](shell_bake_acceptance_2026-12-10T06-23-46_15452/manifest.json) |

## DATA offline baking (PR #88)

Accepted laptop evidence, 2026-12-10; [current baking procedure](../../docs/engineering/OFFLINE_BAKING_GUIDE.md) and [DATA contract](../../DATA_SYSTEM.md). All measurements are same-revision comparisons with an already baked shared shell (12/12) on the N4200/HD505 ANGLE D3D11 laptop at native 1366×768, Godot 4.7.2. No extrapolation to desktop or cyberdeck. Historical procedure and exact intermediate checkpoints are preserved at the [pre-consolidation guide](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/blob/f5a12934eabc3311ba231507ad072b0615c6dfc4/docs/engineering/RENDERING_GUIDE.md#data-offline-baking-pr-88); they are not current implementation instructions.

| Stage | Raw report(s) |
| --- | --- |
| Cartridge generation / fidelity | [generate](data_bake_generate_2026-12-10T09-25-47_6980/manifest.json), [verify](data_bake_verify_2026-12-10T09-26-29_14292/manifest.json) |
| Initial cartridge A/B | [32 cases](data_bake_compare/profile_2026-12-10T19-32-02_8584_159389075.json) |
| Entry-cost refinement / compact inventory | [reverification](data_bake_verify_2026-12-10T21-08-29_8360/manifest.json), [paired comparison](data_bake_compare/profile_2026-12-10T21-12-27_5436_151636159.json) |
| Compact prefix/backing/independent replay probe | [four palettes, 160 cases](data_bake_compact_probe_2026-12-10T21-21-53_8396/manifest.json) |
| Compact permanent assets and actual runtime | [generate](data_bake_compact_generate_2026-12-10T21-35-22_10920/manifest.json), [verify](data_bake_compact_verify_2026-12-10T21-36-56_8956/manifest.json) |
| Incremental compact A/B | [32 cases](data_compact_bake_compare/profile_2026-12-10T21-40-51_15172_153038268.json) |
| Production default and resource lifetime | [standalone 26/26](data_bake_acceptance_2026-12-10T22-11-02_13152/manifest.json), [export V1 navigation failure](data_bake_acceptance_2026-12-10T22-14-01_13300/manifest.json), [export V2 26/26](data_bake_acceptance_2026-12-10T22-24-18_14996/manifest.json) |

### Cartridge performance and acquisition

**Laptop evidence:** owner generation and verification at `f627fdd` (assets/reports pushed at `67b5a73`), 1366 × 768, ANGLE/HD 505, Godot 4.7.2. Four 1532 × 121 atlases, 741,488 raw RGBA8 bytes per palette; all 96 skin regions and imports exact. All 72 visual-state cases across the three visible contexts have 6/6 activation, exact first and settled crops (maximum channel delta zero), exact outside pixels; all four expand/collapse and twelve geometry fallback/recovery checks passed. See `benchmarks/results/data_bake_generate_2026-12-10T09-25-47_6980/manifest.json` and `benchmarks/results/data_bake_verify_2026-12-10T09-26-29_14292/manifest.json`. **Isolated laptop performance:** same-revision report `benchmarks/results/data_bake_compare/profile_2026-12-10T19-32-02_8584_159389075.json` (tested `c0ead31`, pushed `21c99f3`), amber, native 1366 × 768 ANGLE, uncapped/VSync off, 35 retained records, 32/32 complete, shell 12/12 and intended DATA coverage at both sample boundaries. Arithmetic means of the two repeats per treatment:

| Context | Normal 1× FPS native → baked | Frozen 1× FPS native → baked | Canvas draws native → baked |
|---|---:|---:|---:|
| Dashboard | 52.10 → 63.90 (+22.6%) | 53.63 → 64.71 (+20.7%) | 229 → 193 |
| Populated browser | 41.48 → 48.73 (+17.5%) | 43.63 → 49.54 (+13.5%) | 295 → 259 |
| Collapsed reader | 46.89 → 54.25 (+15.7%) | 46.47 → 54.57 (+17.4%) | 260 → 224 |
| Expanded reader (negative control) | 58.20 → 59.14 (+1.6%) | 59.74 → 58.28 (−2.4%) | 204 → 204 |

All twelve visible paired cases improved (+11.7% to +24.5% FPS); visible canvas counts fall by exactly 36 draws, 48 objects and 114 primitives. Median frame gaps improve in every visible context/mode mean; frozen browser p99 is slightly worse (+1.1%). Expanded reader has unchanged canvas counts and small mixed FPS differences, supporting attribution. Synchronous instrument entry/setup averages 96.18 → 121.51 ms across sixteen samples per treatment (+25.33 ms), including +18.8–21.6 ms on expanded-reader entry despite no visible cartridge. Time to next process callback averages 206.98 → 211.86 ms; this is not first-present or cold-start latency. Treat additional synchronous profile work as a demonstrated cost, not a proven source-hash or texture-upload bottleneck. Retain the verified cartridge approach. Entry refinement `37a85b1` skips hidden acquisition, caches immutable source identity per application and times each acquisition stage. Only three whole-file source hashes were refreshed in each of four laptop descriptors after verifying the original SHA-256 values; PNGs, geometry, regions, skin and foreground painters unchanged. Reverification at `8462b55` (`benchmarks/results/data_bake_verify_2026-12-10T21-08-29_8360/manifest.json`) passes all 88 cases, 72 visual states exact at first/settled, hidden resources 0/0 and reveal 6/6 in all palettes. Updated 32-case benchmark at `15fbba0` (`benchmarks/results/data_bake_compare/profile_2026-12-10T21-12-27_5436_151636159.json`, reports at `b4076c0`) confirms unchanged draw counts, expected acquisition counts, normal mean FPS +19.1% / +13.1% / +17.5% for dashboard/browser/collapsed reader; frozen +19.1% / +8.1% / +10.7%; expanded −2.2% / +2.0% with unchanged draws. Both native and baked absolute FPS improved vs the earlier run, so compare only paired treatments. Initial hash 11.35 ms, cached 0.015–0.018 ms, resource load on entry 9.2–12.1 ms, region validation 0.20–0.24 ms, bind 0.40–0.45 ms, collapse reacquisition 0.69–0.76 ms (already-loaded resource in verifier). Expanded normal setup overhead falls from 18.78 to 0.23 ms; frozen revised overhead −1.30 ms; initially expanded acquisition and retained slots both zero. Recurring resource loading now dominates measured profile setup; accept this bounded entry cost rather than retain textures across navigation. These historical captures establish neither other-platform nor 5× performance. Short paired laptop samples establish a useful screening result, not a universal performance estimate.

### Compact feasibility and incremental performance

Eight authored roles passed native crop/clip and stable backing tests. Four 2042×147 transient candidate banks, 40 regions each; all 160 context/mode/lamp-focus framebuffer comparisons passed (max channel delta 1/255 first/settled, outside exact). SORT and RECORD INDEX physically overlap but are mutually exclusive. Browser OPEN, reader NEXT and expanded PREV failed conservative clip checks; their entire navigation banks remain native.

**Laptop compact acceptance:** tested `29b0097`, pushed `a5c5185`; generation `benchmarks/results/data_bake_compact_generate_2026-12-10T21-35-22_10920/manifest.json`, runtime verification `benchmarks/results/data_bake_compact_verify_2026-12-10T21-36-56_8956/manifest.json`, paired comparison `benchmarks/results/data_compact_bake_compare/profile_2026-12-10T21-40-51_15172_153038268.json`. All 160 generated regions roundtrip and import exactly; four 2042 × 147 atlases, 1,200,696 raw RGBA8 bytes per active palette. All 176 framebuffer comparisons and 16 geometry fallback/recovery cases passed (first/settled maximum channel delta 1/255, outside exact), expected shell/cartridge/compact activation and disable release. All 32 benchmark cases completed with correct coverage and acquisition at the sample boundaries. Mean FPS across two repetitions per treatment, shell and cartridges held fixed:

| Context | Normal 1× native compact → baked | Frozen 1× native compact → baked | Canvas draws native compact → baked |
|---|---:|---:|---:|
| Dashboard | 66.08 → 76.57 (+15.9%) | 63.20 → 73.97 (+17.0%) | 193 → 162 |
| Populated browser | 50.67 → 55.80 (+10.1%) | 50.81 → 57.05 (+12.3%) | 259 → 228 |
| Collapsed reader | 51.51 → 62.91 (+22.1%) | 54.37 → 63.28 (+16.4%) | 224 → 187 |
| Expanded reader | 57.23 → 65.79 (+15.0%) | 57.86 → 66.94 (+15.7%) | 204 → 167 |

All sixteen individual paired FPS comparisons improved (+9.4% to +23.9%), median and p95 mean gaps improved in all eight context/mode pairs. Normal browser and expanded-reader p99 worsened slightly and substantially respectively (+0.2%, +20.1%); short samples do not establish tail-latency improvement. Exact incremental reduction: 31 draws/72 objects/168 primitives on dashboard/browser; 37/84/196 on readers. Combined DATA-only draw-count reductions vs the prior native baseline: 229→162, 295→228, 260→187, 204→167; do not compound FPS ratios across separate runs. Mean synchronous entry setup 103.66→123.58 ms (+19.92 ms), next process callback 189.63→201.74 ms (+12.11 ms; not first-present time). Initial acquisition 30.84 ms including 16.32 ms hash; subsequent 13.70–21.80 ms (mean 15.34), dominated by resource loading (11.98–19.64 ms across all acquisitions). Retain bounded page ownership rather than add persistent atlas caching for this cost. Total active DATA atlas bytes when both banks used: 1,942,184 (~1.85 MiB), excluding driver overhead. Lossless import verified even with default alpha repair on opaque images. Escape fix not explicitly owner-confirmed.

### Production acceptance and limits

Standalone source report at `f806ed4`, uploaded `ba12bc7`: all 26/26 cases passed, source hashes and all eight asset paths, fresh ten-record/four-unread library, media READY, actual viewport pointer/key events and held SORT across P, default startup, reader/workspace/palette/unsupported-resize recovery, zero resource objects after destruction. Export V1 proved identity/path presence but the initial synthetic pointer event left HOME active, so it did not test DATA replay. V2 uploaded `70370c2` uses deterministic native CommandButton signal order and application renderer switch in exports (real viewport input retained in source), all 26/26 cases passed, packed identity present, all eight paths, exact expected coverage/lifetime, media READY. Owner confirmed ordinary gameplay and new P notice. No actual exported framebuffer verification beyond the source graphical tests and ordinary gameplay, no exported GPU performance claim, no formal ARM64 DATA or desktop DATA acceptance. The initial benchmark Escape fix was not separately owner-confirmed. At this checkpoint other targets were deferred. No further laptop campaign indicated without consequential change.

### Desktop DATA profile verification (PR #89)

Owner-generated desktop source profiles at 2560×1440 OpenGL3 (Windows, all four palettes) are present at `c308a2c`, full CI [48738735474](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/actions/runs/48738735474). Eight atlas profiles (both banks × four palettes), with image/import/resource files, and four complete manifests:

| Bank | Generation | Verification | Cases / maximum first and settled channel delta |
| --- | --- | --- | --- |
| Cartridges | [manifest](data_bake_generate_2026-12-11T07-39-54_4116/manifest.json) | [manifest](data_bake_verify_2026-12-11T07-40-07_10560/manifest.json) | 88 / 0 |
| Compact controls | [manifest](data_bake_compact_generate_2026-12-11T07-42-30_4552/manifest.json) | [manifest](data_bake_compact_verify_2026-12-11T07-43-08_10256/manifest.json) | 192 / 1 |

No outside-region mismatches. Cartridge verification revision `85f26f2`; compact verification `5055562`. These manifests establish source graphical fidelity and profile availability, not desktop FPS, export acceptance or cyberdeck verification.



## Authored transport and routing (PR #90, 2026-12-11)

Windows N4200-class laptop, Godot 4.7.2, matched 120 s bulk probe, same authored fixtures and separate profiles. See [technical interpretation](../../TECHNICAL_BASELINE.md#network-transport-timing-and-unique-ground-routes--pr-90). Preserve raw reports and logs unchanged.

| Comparison | Report | Scope |
| --- | --- | --- |
| Routing-only to initial 200 ms (`65ddb92` / `8652801`) | [JSON](transport_20261211T092159Z/report.json) | Three plain pairs + profile; timing policy differs |
| Scheduler optimization, interrupted first repeat (`8652801` / `97ead8a`) | [JSON](transport_20261211T094205Z/report.json) | Incomplete, first pair only; subsequent abnormal timing excluded |
| Scheduler optimization, completed (`8652801` / `1429258`) | [JSON](transport_20261211T175050Z/report.json) | One plain pair + profile, exact state |
| Ground evidence proof reuse (`6a5b0d5` / `6503528`) | [JSON](transport_20261211T180449Z/report.json) | One plain pair + profile, exact state |

Use `benchmarks/tools/run_transport_comparison.py` with explicit pinned baseline/candidate; `--require-equivalence` is appropriate when policy is unchanged. These are headless simulation results, not graphics or suspension acceptance.

## SAT CTRL compact baking (PR #91, 2026-12-12)

Owner generation and imported verification at `1a0edcc`, assets/reports pushed `c1be1c9`. N4200 laptop, Godot 4.7.2 Compatibility, actual ANGLE, native 1366×768 physical / 1067×600 logical, four palettes. [Generation](sat_compact_bake_generate_2026-12-12T04-29-44_3308/manifest.json) and [imported replay verification](sat_compact_bake_verify_2026-12-12T04-34-28_8164/manifest.json): both 264/264 complete, maximum first/settled channel difference 1/255, outside exact in every case, PNG and import bytes exact. Four 2018×396 atlases, 3,196,512 raw RGBA8 bytes (~3.05 MiB) per active palette, 18 role-position identities × five modes, 360 regions total. Coverage both dishes STANDARD 11/11, both LONG RANGE 12/12, target preview 11/11 and rack preview 9/9. Heater trio excluded. This establishes graphical fidelity on the tested source display, not production activation, mode-transition lifetime or exported acceptance. The separate performance gate follows below.

**Same-revision compact performance gate:** [JSON](sat_compact_bake_compare/profile_2026-12-12T04-44-29_10228_117708875.json) / [TXT](sat_compact_bake_compare/profile_2026-12-12T04-44-29_10228_117708875.txt), candidate `c69b823`, evidence commit `f3e3fcd`. N4200/HD505 ANGLE, native 1366×768, Amber, uncapped/VSync off, overlay off; fixed shell 12/12. Sixteen complete cases (eight matched native/baked pairs, fully reversed repetition), 1 s settle/4 s measured, exact STANDARD SAT-01 / LONG RANGE SAT-02 idle fixtures. All normal cases advanced/published four seconds/four times; all frozen cases preserved authoritative state and zero publications. Actual intended compact coverage at both boundaries. Values below are arithmetic means of the two repetitions, not pooled percentiles.

| Context | Native → baked FPS | Gain | p50 ms | p95 ms | p99 ms | Canvas draws |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| STANDARD 1× | 30.734 → 35.020 | +13.94% | 30.485 → 26.644 | 60.756 → 55.837 | 63.770 → 61.851 | 550 → 493 |
| STANDARD frozen | 32.824 → 37.477 | +14.18% | 30.280 → 26.624 | 32.061 → 28.258 | 32.526 → 29.519 | 550 → 493 |
| LONG RANGE 1× | 30.447 → 35.125 | +15.37% | 30.815 → 26.745 | 59.721 → 53.969 | 62.357 → 57.710 | 558 → 496 |
| LONG RANGE frozen | 32.181 → 35.933 | +11.66% | 30.974 → 27.631 | 33.068 → 31.034 | 33.399 → 32.103 | 558 → 496 |

All eight matched pairs improved FPS, p50 and p95; seven of eight improved p99 and maximum (second frozen LR repetition exception). Frozen objects 3202→3070 / 3274→3130, primitives 8724→8416 / 8807→8471. Mean synchronous entry overhead ~49.5–52.5 ms, profile acquisition ~51.0–52.4 ms including hashing, load and binding; next-process callback not first presentation. No GPU attribution or extrapolation to other devices. This supports retaining the compact bank and using it as a fixed treatment in subsequent static construction comparisons, but not a claim of 60 FPS or completed production integration. Substantial live-update tail cost and remaining steady-state cost persist. The incremental static comparison is documented below. Implementation and current integration constraints belong to the [playbook](../../docs/engineering/OFFLINE_BAKING_GUIDE.md#sat-ctrl-offline-banks-pr-91).

## SAT CTRL static construction and sky reference (PR #91, 2026-12-12)

[Generation](sat_static_bake_generate_2026-12-12T04-53-06_11680/manifest.json) and [imported replay verification](sat_static_bake_verify_2026-12-12T04-57-34_7724/manifest.json), measured `89d7ec8`, assets/reports `18cc6b0`. N4200 laptop, ANGLE, native 1366×768 / 1067×600, four palettes, same six contexts. Both 92/92 cases passed: face 24 (5 regions), console 20 (1), sky grid 24 (1), combined ordinary 20 (7), combined rack preview 4 (6). Every first/settled maximum channel delta <=1/255, outside exact and imported atlas bytes exact. Fixed shell 12/12 and compact 11 STANDARD/target, 12 LR or 9 rack throughout. Four 1764×984 atlases, 6,943,104 RGBA8 bytes (~6.62 MiB) each, ~9.67 MiB combined raw SAT compact+static per active palette. No actual GPU memory measurement. Fidelity verified; incremental performance gate below. Ordinary activation remains pending. Incremental comparison uses same two idle contexts, normal/frozen, reversed paired treatments, compact fixed baked. No fingerprinted renderer changes in comparison.

**Same-revision incremental static performance gate:** [JSON](sat_static_bake_compare/profile_2026-12-12T05-06-17_4732_119071244.json) / [TXT](sat_static_bake_compare/profile_2026-12-12T05-06-17_4732_119071244.txt), measured `53dfca7`, evidence commit `42fd196`. N4200/HD505 ANGLE, native 1366×768, Amber, uncapped/VSync off, overlay off; fixed shell 12/12 and compact 11/11 STANDARD or 12/12 LONG RANGE. All 16 cases complete, 8 matched pairs, reverse repetition; actual native connections or static 7/7 verified at both boundaries. All frozen cases exact authoritative state and zero publications; normal cases advanced/published four times except second baked LR normal (five, boundary variation). No strict equal publication count claim for that pair. Arithmetic means of two repetitions:

| Context | Compact-only → combined FPS | Gain | p50 ms | p95 ms | p99 ms | Canvas draws |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| STANDARD 1× | 34.935 → 49.089 | +40.51% | 26.848 → 19.119 | 56.155 → 20.462 | 60.431 → 52.454 | 493 → 298 |
| STANDARD frozen | 37.084 → 51.006 | +37.54% | 26.880 → 19.664 | 28.590 → 21.009 | 32.196 → 21.591 | 493 → 298 |
| LONG RANGE 1× | 34.286 → 47.422 | +38.31% | 27.553 → 19.853 | 52.725 → 21.476 | 59.621 → 51.994 | 496 → 301 |
| LONG RANGE frozen | 36.306 → 50.011 | +37.75% | 27.484 → 19.951 | 28.858 → 20.938 | 29.770 → 22.066 | 496 → 301 |

Every pair improved mean FPS and p50/p95/p99/max. Normal objects 3067→2364 / 3127→2424, primitives 8410→4586 / 8465→4641. 195 fewer draws with static bank; combined reductions vs earlier native compact gate 252/257 draws, descriptive across gates. Static profile acquisition averages ~64.2–65.8 ms, synchronous entry increases ~63–67 ms over compact-only (combined acquisition includes ~50–52 ms compact). Next-process timing is not first-present time; it decreased in aggregate despite longer synchronous setup. No GPU attribution or extrapolated platform acceptance. Original screening had FPS overlay enabled, so cross-stage 29.8→49.1 FPS is descriptive rather than controlled. Retain both banks. Remaining typical frame time ~19–20ms, 1× p99 ~52ms. Actual laptop memory budget ~9.67 MiB raw active SAT textures, not measured VRAM. The detail candidate and current integration constraints are described in the [playbook](../../docs/engineering/OFFLINE_BAKING_GUIDE.md#sat-ctrl-offline-banks-pr-91). Original compact/static evidence is tied to the measured revisions; the later two-source descriptor refresh at `14296cd` requires re-verification, not a retroactive claim of new measured fidelity.

## SAT CTRL detail baking (PR #91, 2026-12-12)

Measured source revision `14296cd`, reports/assets merged at `fda9497`. Same N4200 laptop ANGLE, 1366×768 physical / 1067×600 logical, four palettes, six authored contexts. [Compact re-verification](sat_compact_bake_verify_2026-12-12T05-22-03_3360/manifest.json) 264/264 and [static re-verification](sat_static_bake_verify_2026-12-12T05-26-08_12920/manifest.json) 92/92 passed the two-source metadata-only refresh; original textures and region geometry unchanged. [Detail generation](sat_detail_bake_generate_2026-12-12T05-30-03_3112/manifest.json) and [imported verification](sat_detail_bake_verify_2026-12-12T05-35-26_5336/manifest.json) both 316/316 complete. Across all four runs (988 cases), maximum first/settled channel delta 1/255, outside exact, imported bytes exact. Detail coverage 13/13 STD and target, 16/16 LR, 5/5 rack. Compact/static/shell fixed verified in detail tests; combined SAT 31/35/31/20 respective active regions, shell separate 12/12. Four 2037×93 atlases, 757,764 raw RGBA8 bytes (~0.72 MiB) each; combined SAT compact/static/detail ~10.39 MiB raw per active palette, not actual VRAM. Same-item replay of these particular live recess/lens prefixes and heater skins over actual engine backing graphically accepted at the measured size/driver, not a blanket claim for other painters. Actual engine selected/blocked states and forced eligible appearance variants, ordinary actual readings, native captions/lamps/markers and suffixes preserved. Incremental comparison `tests/sat_detail_bake_compare.tscn` keeps compact/static/shell fixed and varies only detail (null native hooks vs verified imported profile). Same 16 reversed idle normal/frozen cases and entry timing; at this measured revision ordinary gameplay integration remained pending; see the current baking playbook.

Incremental detail comparison: [JSON](sat_detail_bake_compare/profile_2026-12-12T05-46-17_7492_121101144.json), [TXT](sat_detail_bake_compare/profile_2026-12-12T05-46-17_7492_121101144.txt), measured revision `161a0e0`, evidence commit `fbd8d1a`. Same laptop/native size/Amber, shell/compact/static fixed, detail native versus baked, 16 reversed cases/eight pairs. Actual JSON sample 4 s, fixture settle 1 s (the TXT generic heading was incorrect and has since been corrected).

| Context | FPS native → detail baked | Gain | P50 ms | P95 ms | P99 ms | Draws |
| --- | --- | --- | --- | --- | --- | --- |
| STD live | 49.150 → 56.059 | 14.06% | 19.065 → 16.601 | 21.510 → 19.282 | 52.357 → 50.189 | 298 → 263 |
| STD frozen | 52.358 → 58.756 | 12.22% | 19.087 → 17.069 | 20.182 → 18.041 | 21.172 → 18.794 | 298 → 263 |
| LR live | 47.585 → 55.172 | 15.95% | 19.806 → 17.031 | 21.895 → 18.431 | 51.234 → 48.784 | 301 → 263 |
| LR frozen | 50.372 → 58.941 | 17.01% | 19.943 → 16.990 | 20.816 → 17.932 | 21.745 → 18.494 | 301 → 263 |

Every pair improved mean FPS/P50/P95/P99/max; coverage and binding passed at both boundaries, 16/16 completed; frozen exact state and zero publications. One native LR live case published five times vs four for its pair. Additional detail acquisition ~42 ms, combined ~157 ms in the developer comparison; measured acquisition is not first-present time. Combined raw active atlas data ~10.39 MiB, not measured VRAM. All three banks retained. No GPU attribution, 60 FPS guarantee or other-target result. Production lifetime/identity improvements and acceptance are separate gates.

## SAT production source acceptance and baking workflow (PR #91)

Source revision `2da4c1f`, reports `c460b3e`, 2026-12-12. [Full batch summary](bake_runner_2026-12-12T08-34-37_9064/summary.json), actual N4200/HD505 ANGLE 1366×768 / 1067×600, Godot 4.7.2, all palettes, uncapped/VSync off (saved 60 limit, VSync off). Four preflights passed, all process exit codes zero, complete fresh matching manifests. Source graphical verification passes after descriptor refresh, no regeneration.

| Report | Cases passed | Runner wall s | Diagnostic wall s | Frame waits s | Pixel compare s | Fixture s | Readback s |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| [SAT compact](sat_compact_bake_verify_2026-12-12T08-34-56_6416/manifest.json) | 264/264 | 167.44 | 151.16 | 83.90 | 30.17 | 26.05 | 7.75 |
| [SAT static](sat_static_bake_verify_2026-12-12T08-37-44_9924/manifest.json) | 92/92 | 142.12 | 126.35 | 33.64 | 59.64 | 26.19 | 3.16 |
| [SAT detail](sat_detail_bake_verify_2026-12-12T08-40-06_8480/manifest.json) | 316/316 | 146.61 | 130.17 | 77.43 | 8.44 | 25.96 | 10.29 |
| [DATA compact](data_bake_compact_verify_2026-12-12T08-42-32_12248/manifest.json) | 192/192 | 72.25 | 56.12 | 36.06 | 9.23 | 3.19 | 5.28 |
| Total verifiers | 864/864 | 528.42 | 463.80 | 231.03 | 107.49 | 81.39 | 26.47 |

All 848 framebuffer comparisons (672 SAT, 176 DATA) first/settled maximum channel delta <=1/255, outside exact; all 16 imported profile byte checks exact. DATA includes 16 geometry fallback/recovery checks. [SAT production acceptance](sat_bake_acceptance_2026-12-12T08-43-44_4476/manifest.json) 25/25, 28.38 s, source files identity, viewport pointer/key events; default 31/31, LR 35/35, rack 20/20, shell independent 12/12. All preview/cancel, held mode, dish navigation, role swap, palette, unsupported resize/recovery, menu policy, navigation and release cases passed. Resource weakrefs 3 profiles/3 textures active, 0/0 native/hidden; not measured VRAM. First acquisition 107.556 ms, subsequent supported acquisitions 71.572–73.785 ms, same-session cached identity. Not first-present latency. Source acceptance is not actual export acceptance; fresh Windows export and real OS pointer/key test remain pending. Desktop DATA compact and other-target SAT remain deferred.

Combined stage duration 563.36 s including preflights (6.56 s) and source acceptance. Inside verifier elapsed: frame waits 49.8%, pixel comparison 23.2%, fixture preparation 17.5%, readback 5.7%; fixed profile acquisition 3.99 s, report writes 2.17 s, format conversion 0.009 s; remaining 11.25 s unclassified. Runner stage duration exceeds instrumented verifier wall by 64.62 s (~16 s per process), not yet attributed. No controlled prior timing, no quick/regression wall measurement, no GPU attribution. Static pixel compare 59.64 s particularly warrants exact fast-path investigation; fixture preparation ~1.09 s/context on SAT. See [workflow](../../docs/engineering/OFFLINE_BAKING_GUIDE.md#developer-batch-workflow-and-verification-tiers-pr-91).

## SAT baking tooling paired screening (PR #91)

Source revision `3faff50`, reports `8278db4`, 2026-12-12. [Runner summary](bake_runner_2026-12-12T08-59-55_9176/summary.json), actual laptop ANGLE, native 1366×768 / 1067×600, Amber, Quick, uncapped/VSync off, fixed reference-before-candidate order per bank. Reference native/settled waits four process frames and original exact byte comparator; candidate two frames and exact chunk comparator; first replay one frame in both. All three preflights and six verifier processes passed, 196/196 cases. Independently checked complete case rows identical for each pair (not equality of actual framebuffer byte arrays between runs), outside exact in every case, first/settled max channel delta <=1/255, all six profile import checks exact.

| Bank | Reference report | Candidate report | Cases each | Diagnostic s reference → candidate | Runner stage s reference → candidate |
| --- | --- | --- | ---: | ---: | ---: |
| SAT compact | [JSON](sat_compact_bake_verify_2026-12-12T09-00-13_12004/manifest.json) | [JSON](sat_compact_bake_verify_2026-12-12T09-00-58_8868/manifest.json) | 42 | 30.90 → 22.10 | 44.66 → 35.72 |
| SAT static | [JSON](sat_static_bake_verify_2026-12-12T09-01-34_11944/manifest.json) | [JSON](sat_static_bake_verify_2026-12-12T09-02-21_9140/manifest.json) | 23 | 34.22 → 18.22 | 47.80 → 31.98 |
| SAT detail | [JSON](sat_detail_bake_verify_2026-12-12T09-02-54_5060/manifest.json) | [JSON](sat_detail_bake_verify_2026-12-12T09-03-33_10264/manifest.json) | 33 | 24.54 → 22.12 | 38.94 → 36.04 |
| Total | | | 98 | 89.65 → 62.45 (−30.3%) | 131.40 → 103.74 (−21.1%) |

Combined pixel compare 21.44 → 3.54 s (−83.5%), frame waits 37.49 → 28.28 s (−24.5%), fixture preparation 20.43 → 20.39 s, framebuffer readback 3.61 → 3.65 s. Static comparison alone 15.45 → 1.50 s. Candidate fixture breakdown over 18 contexts: station construction 6.20 s, restore 11.70 s, validation 0.06 s, workspace reset 0.39 s, workspace render 2.04 s, other <0.01 s. Construction/restore account for ~88% of fixture cost. No reuse experiment yet. Direct manifest retrieval 0.33/0.15 s summed per treatment; output and validation together <0.2 s each. Godot process duration 130.90/103.53 s, ~41.25/41.09 s beyond internally measured diagnostic wall (~13.7 s/invocation), so residual overhead is inside process lifetime outside instrumented interval, not primarily runner manifest lookup. Startup/teardown not separately attributed. Fixed-order single paired screening, not an all-palette, other-target, generation, or export gate; no extrapolated full-matrix speed guarantee. Both CI workflows passed at measured revision. Retain four-frame reference certification; exact comparator and shorter settling are separate decisions. Candidate suitable for continued Quick experiments on tested SAT contexts. No production changes or new asset invalidation.

## Desktop SAT generation and all-bank verification (PR #91)

Source revision `c23a508`, asset/report commit `bf3975b`, 2026-12-12. Native 2560×1440 / 1066×600, actual OpenGL3, all four palettes, four-frame settling and exact chunk comparator. [Generation batch](bake_runner_2026-12-12T09-13-55_16020/summary.json) 197.53 s across stages, including generation, imports, preflights and full imported verification for all three SAT banks. [All-bank verification batch](bake_runner_2026-12-12T09-17-22_16020/summary.json) 94.83 s across stages, five preflights and 952/952 bank cases, zero exit failures. No same-hardware before/after speed comparison.

| Bank | Generation | First imported verification | Second imported verification | Actual atlas extent per palette |
| --- | --- | --- | --- | --- |
| SAT compact | [264/264](sat_compact_bake_generate_2026-12-12T09-13-59_13664/manifest.json) | [264/264](sat_compact_bake_verify_2026-12-12T09-14-42_10036/manifest.json) | [264/264](sat_compact_bake_verify_2026-12-12T09-17-29_6524/manifest.json) | 1980×1249 |
| SAT static | [92/92](sat_static_bake_generate_2026-12-12T09-15-07_5408/manifest.json) | [92/92](sat_static_bake_verify_2026-12-12T09-15-43_19712/manifest.json) | [92/92](sat_static_bake_verify_2026-12-12T09-17-54_7132/manifest.json) | 3887×1832 |
| SAT detail | [316/316](sat_detail_bake_generate_2026-12-12T09-16-02_14396/manifest.json) | [316/316](sat_detail_bake_verify_2026-12-12T09-16-51_372/manifest.json) | [316/316](sat_detail_bake_verify_2026-12-12T09-18-13_5596/manifest.json) | 1983×312 |
| DATA cartridge | Existing | — | [88/88](data_bake_verify_2026-12-12T09-18-38_13696/manifest.json) | Existing |
| DATA compact | Existing | — | [192/192](data_bake_compact_verify_2026-12-12T09-18-48_5580/manifest.json) | Existing |

All 2016 SAT generation/import comparisons and 248 DATA framebuffer comparisons passed first/settled <=1/255, outside exact; DATA cartridge max delta zero, 12 geometry fallback and four expand/collapse checks; DATA compact 16 geometry fallback/recovery checks. All 32 import-profile byte checks exact (12 SAT per verification batch plus eight DATA). Combined desktop SAT raw active per-palette atlas bytes ~38.96 MiB (compact 9.43, static 27.16, detail 2.36), not measured VRAM. Desktop wider static limit is required and actual extent is bounded within 4096×2048. Desktop graphical bank fidelity accepted; desktop production transition/throughput and export not measured. Scoped laptop static/detail re-verification of refreshed source identity, actual Windows export acceptance and cyberdeck SAT assets remain outstanding. No production painter/layout changes.

## COMMS overview static Quick fidelity (PR #91)

Laptop ANGLE 1366×768 / 1067×600, source `5e7c0e1`, report `33177ba`, 2026-12-12. [Manifest](comms_static_bake_probe_2026-12-12T10-17-50_13232/manifest.json), [runner summary](bake_runner_2026-12-12T10-17-38_9276/summary.json). Amber, exact chunk comparator, four-frame settling, nearest replay sampling with measured target-scoped -0.5 physical x / 0 y phase. All 56 capture groups passed (eight per context; ten roles). All 15 first/settled comparisons passed: eight individual owners in standard context and seven combined ten-role replays (standard, deselected, SAT/VHF assignment, LR, LR assignment, rack stopped). Outside exact in every row, real coverage complete on both frames, shell 12/12. Maximum per-role channel delta across contexts: routes 1, SAT-01 0, SAT-02 1, HF-01 0, VHF-01 1, all four NET recesses 0, register 1. Atlas 1905×426, 3,246,120 raw RGBA8 bytes (~3.10 MiB), transient, no permanent artwork. Runner 73.72 s, internal 60.094448 s: frame waits 38.902385 s, fixture 16.126452 s, readback 2.380881 s, pixel compare 0.280947 s; capture comparison/packing and other work not separately attributed. No FPS improvement measured. Earlier alignment sweep [manifest](comms_static_bake_probe_2026-12-12T10-13-19_10964/manifest.json) established exact -0.5 physical x on two roles; see playbook for rejected treatments and scope. No need to repeat the screening before full generation/import verification; other palettes, targets, dynamic traffic/fault-specific scenarios, runtime lifecycle and throughput remain outstanding.

### COMMS overview static alignment investigation (PR #91)

Historical evidence, not current step-by-step instructions. All attempts on laptop ANGLE 1366×768 / 1067×600, Amber, native shell fixed 12/12. Native backing/skin stable in all 56 groups on the first two attempts; outside pixels exact and actual replay coverage present even when raster fidelity failed. First and settled matched one another. Keep the failures as evidence; the reusable troubleshooting procedure is in the [playbook](../../docs/engineering/OFFLINE_BAKING_GUIDE.md#diagnosing-raster-replay-failures).

| Measured revision / report commit | Treatment | Result / manifest |
| --- | --- | --- |
| `23ea191` / `f1f3f98` | Same-item linear replay | [122/255 route](comms_static_bake_probe_2026-12-12T09-37-28_6020/manifest.json) |
| `8f18d86` / `190be6d` | Independent behind-parent replay, linear | [122/255 route](comms_static_bake_probe_2026-12-12T09-47-17_6272/manifest.json), 7755/44660 pixels >1; native and atlas red x600 y29/30 14/189, replay 90/120 |
| `a7245d5` / `d712467` | Nearest, fractional local rectangle; early standard probe | [158/255 route](comms_static_bake_probe_2026-12-12T09-55-20_8780/manifest.json), only 149/44660 pixels >1; horizontal highlight exact, narrow vertical edges shifted right |
| `8d76c9e` / `62351fb` | Integer physical rect via inverse draw transform | [158/255 route](comms_static_bake_probe_2026-12-12T10-02-29_13296/manifest.json), all four failure PNG blobs identical to previous run |
| `be51ad0` / `a5ff3f1` | Bounded multi-owner/treatment sweep | [15 diagnostic cases plus original failure](comms_static_bake_probe_2026-12-12T10-13-19_10964/manifest.json), 31.25 s wall; all eight ordinary owners reject (158–175/255), standalone texture/polygon/+0.5 x reject routes and SAT-01; absolute −0.5 x nearest exact 0/255 first/settled and outside on both |
| `5e7c0e1` / `33177ba` | Schema 2, laptop-specific −0.5 physical x/0 y phase, nearest | [56/56 captures, 15/15 Quick](comms_static_bake_probe_2026-12-12T10-17-50_13232/manifest.json), first/settled <=1/255 and outside exact, 10/10 combined in seven contexts |

All COMMS owners share measured body projection axes 1.336157/1.335922 and origin (27.56212,18.35495); atlas 1905×426. SAT static also has fractional axes (1.33143/1.33120) and fractional projected origins, but rounded local face position. COMMS has independently fitted body/header and fractional local body position. Precise backend mechanism is unconfirmed; neither standalone textures nor drawing primitive changes solve it. The phase treatment is bounded to the specific target and verified geometry, not an engine-wide compensation. Full four-palette/import and other-target fidelity remain separate. Earlier verbose investigation notes are preserved in [pre-consolidation playbook at 964bc45](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/blob/964bc4569d51b86699a9092b15422865ff9e1aa3/docs/engineering/OFFLINE_BAKING_GUIDE.md#comms-overview-static-construction-candidate-pr-91).

## COMMS overview static full laptop fidelity (PR #91)

Source revision `33177ba`, assets/reports `a454923`, merged with documentation `7fd6904`. Laptop ANGLE 1366×768 / 1067×600, schema 2 phase (−0.5, 0), all four palettes, chunked/four-frame. [Runner summary](bake_runner_2026-12-12T10-23-37_9276/summary.json), [generation](comms_static_bake_generate_2026-12-12T10-23-50_7868/manifest.json), [imported verification](comms_static_bake_verify_2026-12-12T10-30-41_4452/manifest.json).

224/224 capture groups, 252/252 generation and 252/252 imported comparisons; all first/settled <=1/255, outside exact, actual role coverage complete and shell 12/12. Four PNG roundtrips and four imported texture byte checks exact. Atlas extent 1905×426 (3,246,120 raw RGBA8 bytes per active palette, ~3.10 MiB, not VRAM). All four palette PNG/TRES/import sidecars present. Max delta by role across both matrices: routes/SAT-01/SAT-02/VHF-01/both NET displays/register 1; HF-01/both NET indicators 0. No production activation or throughput claim.

Runner stages generation 352.53 s, import 42.38 s, preflight 1.46 s, imported verification 198.30 s = 594.67 s. Internal generation 338.72 s (waits 246.99, fixture 66.16, readback 15.21, pixel compare 3.62 s), verification 170.27 s (waits 122.72, fixture 33.05, readback 7.83, pixel compare 3.56 s). Capture comparisons/packing not separately attributed. All stages exit zero, no errors. No like-for-like old generation timing comparison. Next same-revision native/baked benchmark; other targets/active traffic/fault/lifecycle/export remain unverified.

## COMMS overview static performance (PR #91)

Source revision `2f55de8`, reports `174e766`. [JSON](comms_static_bake_compare/profile_2026-12-12T19-37-01_11376_124456843.json) / [TXT](comms_static_bake_compare/profile_2026-12-12T19-37-01_11376_124456843.txt). Actual laptop N4200/HD505 ANGLE 1366×768 / 1067×600, Amber, uncapped, VSync off, overlay off, standalone F6. Fresh authored COMMS, SAT-01 selected, STANDARD/LR, 1× live/frozen, one-second settle/four-second sample, native vs imported ten-role static bank, two fully reversed passes. All 16 cases complete; shell 12/12, native profile/layers absent (0/0 active, ten eligible), baked 10/10 actual at both sample boundaries. Every live case advances/publishes four seconds/four times, frozen cases zero advancement/publication and unchanged state. Report wall 101.91 s.

Arithmetic means of the two per-case observations (not pooled percentiles):

| Context | FPS native → baked | Gain | P50 ms | P95 ms | P99 ms | Canvas draws |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Standard live | 30.56 → 34.81 | +13.9% | 30.65 → 27.82 | 42.37 → 30.53 | 60.14 → 51.86 | 428 → 393 |
| Standard frozen | 33.35 → 36.91 | +10.7% | 29.77 → 27.01 | 32.47 → 28.97 | 34.89 → 29.87 | 419 → 384 |
| LR live | 31.68 → 34.62 | +9.3% | 30.46 → 28.00 | 37.28 → 31.47 | 53.31 → 50.82 | 433 → 398 |
| LR frozen | 32.37 → 35.26 | +8.9% | 30.66 → 27.58 | 33.09 → 35.60 | 38.35 → 36.77 | 424 → 389 |

All eight individual FPS pairs improve (+7.85–19.48%); all medians improve. Frozen LR repeat 1 P95 33.484→41.402 ms and P99 41.513→41.682 ms are exceptions to otherwise improved per-pair tails. Acquisition 50.495–52.726 ms; synchronous entry/setup mean 162.8→210.8 ms (standard live), 174.5→224.5 ms (LR live), next process not first-present time. Raw active atlas ~3.10 MiB, not VRAM. Retain as fixed baseline for incremental COMMS compact-cap comparison; no ordinary production activation yet. Initial broad screening FPS is not the matched baseline. No measured active-transfer/5× or other-target result. Production lifetime/fallback, actual commands/export, active fault/traffic fidelity remain distinct. Owner reported PowerShell launch failed without error details; standalone F6 produced valid evidence. Do not repeat capture merely to resolve launch syntax.


## COMMS overview compact candidate — rejected for production (PR #91)

Full laptop capture/verification at `0193f63`, assets/reports `9d47afa`: [generation](comms_compact_bake_generate_2026-12-12T22-03-51_316/manifest.json), [imported verification](comms_compact_bake_verify_2026-12-12T22-08-55_9732/manifest.json), [runner](bake_runner_2026-12-12T22-03-37_9276/summary.json). 280/280 captures; 308/308 generation and 308/308 imported comparisons, <=1/255 first/settled, exact outside, 56/56 native clone checks exact, four lossless PNG/import checks. 30 installed caps, 28 visible in coupled contexts, 180 skins per palette; 2030×309 atlas (2,509,080 raw RGBA8 bytes, 2.39 MiB, not measured VRAM).

Matched performance at `cca1c47`, reports `9e478e8`: [JSON](comms_compact_bake_compare/profile_2026-12-12T22-21-05_5288_124866767.json) / [TXT](comms_compact_bake_compare/profile_2026-12-12T22-21-05_5288_124866767.txt). Laptop Amber, fixed shell 12/12 and static 10/10, actual event-driven adapter raster preflight 2/2 (<=1/255 outside exact), 16/16 matched cases and both-boundary coverage. Live advances/publishes 4/4, frozen 0/0. Two repeats, arithmetic mean FPS (not pooled):

| Context | Native caps → baked | Gain | Draws | Primitives |
| --- | ---: | ---: | ---: | ---: |
| Standard live | 41.12 → 40.81 | −0.74% | 393 → 393 | 6306 → 5394 |
| Standard frozen | 41.93 → 42.10 | +0.40% | 384 → 384 | 5952 → 5040 |
| LR live | 40.44 → 40.11 | −0.81% | 398 → 398 | 6332 → 5476 |
| LR frozen | 41.04 → 37.69 | −8.17% | 389 → 389 | 5978 → 5122 |

LR frozen repeat 1 −17.26% (41.19→34.08 FPS), repeat 2 +0.98%; possible external variance, cause unconfirmed. Excluding that repeat does not establish meaningful gains. Five of eight FPS pairs regress, seven of eight P99 regress; acquisition 57.745–59.878 ms. Draw counts identical throughout, geometry reduced by 912/856 primitives. Reject production integration on current evidence; retain native grouped cap renderer and static bank baseline. Preserve candidate evidence/assets temporarily for reproducibility; remove or exclude inactive generated assets and experimental runtime paths in final PR cleanup. Do not generate other target compact banks or repeat full fidelity. Absolute FPS across separate sessions is not a controlled comparison. Next screen central annunciators and local lens opportunities individually before full generation.


## COMMS central annunciator construction screen (PR #91)

Source `2fa96bb`, report `a0d0e1d`: [manifest](comms_annunciator_bake_probe_2026-12-12T22-31-56_7360/manifest.json). Amber laptop ANGLE, static 10/10 and shell 12/12 fixed, grouped native caps. Standard and LR actual matrix prefix (201×149 physical crop) replayed as one transient texture, captions and markers native. 2/2 first/settled <=1/255, outside exact, both native clones exact. Native matrix is not disjoint under prepared phase guard. Standard 384→336 draws (5952→5844 primitives), LR 389→341 (5978→5870); 48 fewer draws both. This is a whole-matrix upper-bound screen, not independently selectable cell replay or throughput evidence. Next independently selectable finite cell atlas; do not capture all combinations or promote whole-matrix actual-state textures to production.


### Independent central cells

Initial `b9ba7be` [manifest](comms_annunciator_cells_probe_2026-12-12T22-39-54_3524/manifest.json) passed actual and six uniform states, failed mixed states: 98 pixels on physical y=506, max 143/255. Measured isolated-state ownership correction `99f2dc5` (reports `8883ae5`), [manifest](comms_annunciator_cells_probe_2026-12-12T22-45-31_6968/manifest.json): 24 captures, 26/26 actual/mixed cases <=1/255 first/settled, outside exact and 10/10 coverage. Actual cut y=506 instead of nominal 507; identical across STD/LR. Shared 21-state atlas 1991×70, 557,480 raw RGBA bytes (~0.53 MiB). All cases −48 draws, −90 primitives; no throughput claim. Next four palettes/seven contexts, 364 generation and 364 imported comparisons; static fixed and compact native. No routine rebake of accepted banks.


Full generation `87f3c50` (reports/assets `d57e04b`): [generation](comms_annunciator_bake_generate_2026-12-12T22-52-44_7940/manifest.json), [runner](bake_runner_2026-12-12T22-52-30_9276/summary.json). 336/336 captures, 364/364 generation comparisons <=1/255 first/settled, outside exact and 10/10 coverage; four PNG roundtrips exact, all four 1991×70. Generation 263.28 s, import 37.98 s, static preflight 1.61 s. Annunciator preflight rejected three descriptors: replay working dictionary aliased pending regions and subsequent palette clear emptied them. Avionics White retained 21 regions. Recovery: deterministic 21-region shelf pack reconstructed from identical saved crops and matched surviving White descriptor exactly; restore three dictionaries, update only audited diagnostic source digest in four descriptors, preserve all PNG/import bytes. Fix replay dictionary ownership and validate all pending inventories before save. Full imported verification is still required; no regeneration justified by this metadata-only fault.


Imported verification `f4449ee` (reports `ad73793`): [manifest](comms_annunciator_bake_verify_2026-12-12T23-03-51_1140/manifest.json), [runner](bake_runner_2026-12-12T23-03-36_9276/summary.json). Preflight passed all static and matrix profiles; four lossless imported byte checks, 364/364 imported comparisons <=1/255 first/settled, outside exact, 10/10 actual coverage, −48 draws every case. Verification 158.42 s, preflight 1.68 s. No regeneration. Next actual publication-driven benchmark adapter with native-vs-replay raster preflight, fixed shell/static/native caps, 16 matched STD/LR live/frozen cases. No production activation yet.


### Central annunciator incremental performance — accepted for integration

Measured `ea968f6`, report `4e86647`: [JSON](comms_annunciator_bake_compare/profile_2026-12-12T23-12-16_9536_125932153.json) / [TXT](comms_annunciator_bake_compare/profile_2026-12-12T23-12-16_9536_125932153.txt). Laptop Amber, fixed shell 12/12, static 10/10, grouped native caps 30/28. Actual reading-publication-driven replay preflight 2/2 (first/settled <=1/255, outside exact), 16/16 matched cases and both-boundary coverage; live advances/publishes 4/4, frozen 0/0. Matrix key unchanged in sampled live fixtures; adapter refreshes 1→5 live, 1→1 frozen. Two reversed repeats, arithmetic mean FPS (not pooled):

| Context | Native matrix → baked | Gain | Draws | Primitives |
| --- | ---: | ---: | ---: | ---: |
| Standard live | 41.01 → 46.61 | +13.66% | 393 → 345 | 6306 → 6216 |
| Standard frozen | 42.86 → 47.89 | +11.74% | 384 → 336 | 5952 → 5862 |
| LR live | 40.47 → 44.78 | +10.65% | 398 → 350 | 6332 → 6242 |
| LR frozen | 41.23 → 47.66 | +15.59% | 389 → 341 | 5978 → 5888 |

All eight FPS and P50 pairs improved; P95 7/8 and P99 5/8 improved. Standard frozen repeat 1 and both LR live P99 regress; no universal tail claim. Acquisition 38.454–44.569 ms (not first present); 557,480 raw RGBA bytes per palette, not measured VRAM. Retain central matrix and static for integration, no more generation on verified laptop sources. Combined expected subtraction 83 draws; measure direct matched both-native vs A+C, do not compound percentage gains from separate sessions. No ordinary activation yet.

### Remaining artwork audit and combined comparison

Local condition lenses use `_local_condition_rect` and `draw_compact_annunciator_bank(...,true)` in mixed equipment owners. Authored 42-unit cells spaced at 45 units (and separately centered HF/VHF LINK) satisfy nominal one-unit expanded disjoint guard. Unlike the tightly spaced central matrix, this path is already eligible for phase grouping at supported target projection. Actual incremental local lens savings not measured. Defer expensive full local-lens baking; if revisited, screen marginal submissions before asset generation. Remaining artwork includes imported SVGs (already textures), actual route/traffic geometry, state-specific mechanical/RF indicators, equipment outlines and text. Do not blanket bake dynamic artwork or alter accepted design. Next direct 16-case same-revision combined A/C benchmark (shell fixed, native grouped caps), then scoped production integration and separate target/transition acceptance. Combined comparison uses previous actual matrix preflight with static baked; not a new combined full fidelity or production-transition certificate.


### COMMS production integration

The ordinary application policy now requests A+C on authored COMMS, standalone graphical Compatibility only; `--comms-procedural` opt-out and existing P switch. Page-owned controller acquires exact target/palette profiles, releases on navigation/hide/disable, uses the verified static owner hooks and independent matrix skin/foreground layers, with native plans for live lettering and markers. Matrix updates on changed published annunciator keys and projection events; no polling or runtime capture. Matrix requires the certified static register backing. Unsupported geometry/target/missing identity stays native. Compact bank remains rejected and never loaded by ordinary policy. Export plugin emits COMMS source identities; packaged verification pending. Shared comparison fixtures opt out unless explicitly requested via `--comms-production`. Audited main/overview changes are activation/lifecycle and extraction of unchanged native plan; 40 accepted descriptors refreshed for their changed source digests only (8 COMMS, 8 DATA compact, 24 SAT); old digests matched, artwork, geometry and import settings untouched. Rejected COMMS compact descriptors intentionally not refreshed. Shell and DATA cartridge source lists do not contain modified files. Source production acceptance F6 `res://tests/comms_bake_acceptance.tscn`, then scoped imported re-verification of existing A+C profiles; no generation. Acceptance tests policy, P, actual mode commands, projection fallback/recovery, SAT navigation, palettes, weak refs. It does not certify every command path, raster transition or exported application; separate gates remain.


Production acceptance `376ac77`, [report](comms_bake_acceptance_2026-12-12T23-53-28_1832/manifest.json) (`201c40f`): default 20/20, P native 0/20 and release 0/0, P baked 20/20, real STD/LR mode changes with unchanged acquisition count and correct lamp, unsupported projection 0/20 all passed. On restoration static recovered 10/10 but matrix remained native: refresh counter remained 5. Observer notification/rearm defect; exact engine mechanism not established. Correction uses an independently visible sibling projection observer, reads its global transform on notification, subscribes to owner rect and certified static register projection events, disconnects on release. Acceptance repeats two geometry fallback/recovery cycles without physics or reacquisition. No fingerprinted source, descriptor or artwork change. Remaining navigation/palette/lifetime acceptance not reached in initial report; rerun required.


### COMMS production source acceptance — passed

Measured `d06d0fa`, report `4b67e21`: [manifest](comms_bake_acceptance_2026-12-12T23-57-54_6696/manifest.json). Laptop standalone ANGLE 1366×768, ordinary application policy. 16/16 pass: default 20/20 A+C and shell 12/12; P native and resource release, P restore; actual LR/STD commands update the mode lamp with no reacquisition; two frozen geometry fallback/recovery cycles (0/20 → 20/20, refresh counter 4→8, acquisition remains 2); leave for SAT (COMMS weak refs 0/0, SAT coverage 31/31); return; all four palettes; leave HOME (COMMS weak refs 0/0). Combined profile acquisition 91.3–127.9 ms across ordinary page/palette entries, first 103.9 ms, P restoration 94.7 ms; not first present or VRAM. Weak refs indicate two profile/two atlas objects while active, zero on release. No evidence of ordinary game throughput or all command/raster transitions from this coverage/lifecycle gate alone. Previous CI run for measured source cancelled; current report-commit CI is separate. User observed correct ordinary P count. No regeneration; verify audited fingerprint refresh for accepted COMMS A+C, SAT and DATA compact profiles before closing laptop verification. Direct combined performance and packaged/other target validation remain distinct.


### Laptop refreshed-identity regression — interrupted SAT detail startup

Runner [summary](bake_runner_2026-12-13T00-02-34_9276/summary.json), reports `67c1ccc`: all six headless preflights passed; SAT compact [264/264](sat_compact_bake_verify_2026-12-13T00-02-58_12416/manifest.json) (149.11 s), SAT static [92/92](sat_static_bake_verify_2026-12-13T00-05-27_10156/manifest.json) (85.97 s). SAT detail process manually terminated after 177.87 s, exit 1, [engine log](bake_runner_2026-12-13T00-02-34_9276/sat_detail_verify.godot.log) contains only engine/ANGLE startup; no script error, context print, final receipt or committed partial manifest. Root cause unknown; no evidence of failed raster or source identity. DATA compact and COMMS A+C graphical stages not reached. Do not repeat completed SAT compact/static or regenerate. SAT detail diagnostic adds startup/fixture/profile/readback/byte-compare breadcrumbs and initial incomplete checkpoint (normal non-final receipt, unchanged tolerance/coverage); this test script is not a profile source dependency. Run isolated SAT detail Quick to localize any repeat, then Full; run remaining DATA compact and COMMS A+C separately. A clean Quick is not full certification. No production changes.


### Laptop refreshed-identity regression — completed

Reports `82665bb`. Initial interrupted batch measured `3ef9627`: [SAT compact](sat_compact_bake_verify_2026-12-13T00-02-58_12416/manifest.json) 264/264, [SAT static](sat_static_bake_verify_2026-12-13T00-05-27_10156/manifest.json) 92/92. Subsequent isolated runs measured `ce6f709` (diagnostic-only startup logging, unchanged profile sources): [SAT detail Quick](sat_detail_bake_verify_2026-12-13T00-15-38_12256/manifest.json) 33/33 and [Full](sat_detail_bake_verify_2026-12-13T00-17-03_11380/manifest.json) 316/316; [DATA compact](data_bake_compact_verify_2026-12-13T00-20-06_11156/manifest.json) 192/192; [COMMS static](comms_static_bake_verify_2026-12-13T00-21-11_12748/manifest.json) 252/252; [COMMS annunciators](comms_annunciator_bake_verify_2026-12-13T00-24-03_7752/manifest.json) 364/364. All six full matrices completed, total 1480/1480, first/settled <=1/255, outside exact, 24/24 palette imports lossless; all selected preflights passed. All three subsequent [Quick runner](bake_runner_2026-12-13T00-15-23_9276/summary.json), [Detail Full runner](bake_runner_2026-12-13T00-16-47_9276/summary.json), and [remaining banks runner](bake_runner_2026-12-13T00-19-49_9276/summary.json) completed without errors. Detail startup breadcrumbs reach target confirmation, profile load, texture readback, exact PNG and all six contexts per palette. Prior hang did not recur; root cause remains unknown. No regeneration or repeat of these six matrices needed at unchanged identities. Laptop ordinary COMMS source acceptance 16/16 already passed; separate production raster/command-transition and packaged acceptance and direct combined performance measurement remain distinct. Next desktop COMMS static transient Quick probe at native 2560×1440 opengl3, zero phase pending evidence; no assumption of laptop ANGLE offset. Existing desktop SAT and DATA assets not to be regenerated merely for metadata refresh. Cyberdeck separate native target.


## COMMS baking process retrospective (PR #91)

Review after laptop source acceptance and refreshed-identity regression; desktop/cyberdeck deferred by owner. Evidence: prior COMMS sections and SAT/DATA pilot sections above. Successful original full runner stages (not elapsed development time): static 594.67 s, compact 487.10 s (static preflight 1.50, generation 259.92, import 42.30, compact preflight 1.66, verification 181.72), matrix 462.97 s (static preflight 1.61, generation 263.28, import 37.98, matrix preflight 1.68, verification 158.42). Total 1544.74 s (~25.75 min), ~8.1 min / 31.5% for rejected compact alone, excluding failures and timing runs. Successful final imported regression graphical stages 780.37 s (~13.0 min), excluding headless preflights, Quick retry and interrupted process. Broad conservative main/overview fingerprints required refreshing 40 descriptors; no artwork changed. Static generation+verify internal frame waits 369.71 s of 508.99 s (~72.6%), fixture preparation 99.21 s (~19.5%), readback 23.04 s, pixel compare 7.18 s (~1.4%). Already-optimized exact comparator not the primary remaining bottleneck. Prior SAT tooling paired Quick measured 131.40→103.74 s runner time, 21.44→3.54 s compare, and construction/restore ~88% of fixture cost. No matched COMMS-vs-pilot development-time or universal savings estimate.

Main avoidable costs: full certification of already-grouped caps before submission/throughput screen; sequential single-treatment sampling experiments before bounded phase sweep; uniform-state partition probe before isolated-state dependency measurement; duplicated candidate/runtime paths and late lifecycle recovery test; mutable metadata alias across palettes; wide source fingerprints and manual refresh; separate launches/repeated owner pull-run-push cycles; late startup/partial logs. Genuine new work: fractional projected backing/phase at actual COMMS target, overlapping matrix rim ownership and real finite mixed states, native static painter ordering, independent target verification. Do not reduce correctness gates to save time. Use the post-pilot fast path and prioritized tooling backlog in the [offline playbook](../../docs/engineering/OFFLINE_BAKING_GUIDE.md#fast-path-after-the-pilots--screen-certify-once-integrate-the-same-adapter). No new runner or renderer implementation in this retrospective.


### PR #91 closure — rejected compact experiment retired

Owner accepted current COMMS performance and deferred further optimization, desktop/cyberdeck and fresh export tests. Removed the four rejected COMMS compact atlas PNGs, import sidecars and descriptors, the experimental profile/replay/probe scripts and scenes, and compact-only benchmark/runner/preflight paths. Native grouped cap coverage remains in the accepted matrix/combined comparison (same explicit 30-role inventory and 28 coupled visibility). Historical measured revision `cca1c47`, assets `9d47afa`, reports `9e478e8` preserve reproducibility and negative evidence. Accepted profile sources, generated assets, native controls, production renderers and export identity wiring remain unchanged; no rebake or repeat of existing graphical evidence required. Fresh export validation deferred by owner; no claim of package acceptance.


## NETWORK baseline and graphical isolation (PR #93)

Measured revision `00ce929`, reports `6304898`: [JSON](profile_2026-12-13T10-09-42_3044_196261352.json) / [runner TXT](render_sampler_20261213T100530765Z-9276.txt). Laptop N4200/HD505 ANGLE, 1366×768 physical / 1067×600 logical, Amber, VSync off, uncapped, FPS overlay on, shared shell 12/12. All 22 cases complete; four established mixed-band edges, 274 known edges, two-hop draft, selected LEO coverage, actual pan span ~1934–1938 units, finite traffic up to ten glyphs. Live 1× advances/publishes 5/5, 5× 25/25 or 26/26, frozen 0/0. Wall 176.39 s. Text profile header retains historical timing boilerplate; authoritative JSON and runner show 1 s settle / 5 s sample.

| Full workload | FPS | p50 / p95 / p99 ms |
| --- | ---: | --- |
| Fresh 1× | 42.99 | 21.82 / 25.58 / 71.95 |
| Reconstructed 1× | 37.39 | 24.81 / 35.73 / 88.46 |
| Reconstructed 5× | 28.27 | 23.95 / 85.67 / 88.90 |
| Reconstructed frozen (two means) | 41.28 | 23.97 / 26.54 / 27.94 |
| BUILD | 38.93 | 23.88 / 26.61 / 88.65 |
| Traffic 1× / 5× | 37.41 / 28.14 | 24.06 / 34.41 / 99.56; 23.44 / 86.09 / 90.22 |
| Pan live / frozen | 33.78 / 37.85 | 25.83 / 44.91 / 88.68; 26.12 / 31.60 / 38.40 |
| ACTIVITY | 39.06 | 23.28 / 30.30 / 90.28 |

Frozen controls 40.72 / 41.84 FPS, both 313 draws / 11537 primitives. Single omissions: ground marks 51.97 FPS / 188 draws / 9697 primitives; routes 47.14 / 313 / 4103; registers 44.85 / 284 / 10913; fascia 44.74 / 297 / 11503; annunciators 40.97 / 301 / 11381; terrain 42.04 / 311 / 11533; minimap 42.00 / 305 / 11431. Orbital live 38.76→42.38, traffic live 37.41→40.33. Omission changes are diagnostic, not additive or realizable gains; single observations, no direct GPU timing. Initial priority was publication/refresh efficiency, native ground mark submission and route geometry, with fascia a provisional bake candidate. Subsequent outcomes below supersede that priority; all NETWORK-specific baking is deferred. Recurring 5× tails suggest simulation/publication overhead, not separately attributed. Preserve regional retention and actual map fidelity. No performance claim for subsequent source changes until measured.

Pass A screening (`b3e3364`, reports `b00d6f7`): [JSON](profile_2026-12-13T14-17-39_12532_198556783.json) / [runner TXT](render_sampler_20261213T141317859Z-9276.txt). Same reported laptop environment and 22-case plan, all complete, unchanged frozen rendering counters. Reconstructed frozen mean 41.28→44.49 FPS (+7.8%) across separate sessions, so do not attribute ordinary FPS improvements to publication optimization. Reconstructed 1× 37.39→39.75; 5× 28.27→28.12 with P95 85.67→91.99 ms; traffic 5× 28.14→25.54 with P95 86.09→99.37 ms. Retain the tested structural work reduction; performance benefit inconclusive, residual model/publication attribution pending. Repeat omissions against 44.49 FPS control: ground marks 57.65 (+29.6%), routes 50.28 (+13.0%), registers 47.66 (+7.1%), fascia 44.34 (−0.3%), annunciators 45.01 (+1.2%). Ground marks/lines repeat as clear targets; fascia benefit inconsistent, lower priority. Pass B subsequently measured in the matched pair below. No claim of graphical fidelity or throughput from headless checks.

Pass B matched comparison (`b3e3364` → `85dc95b`, reports `cca9697`): [runner](render_sampler_20261213T205940633Z-9276.txt) / [baseline](profile_2026-12-13T21-04-37_2396_194490943.json) / [candidate](profile_2026-12-13T21-07-52_1476_193961029.json). All 44 cases complete; same laptop environment, shell 12/12, publication counts and fixture contexts. Frozen reconstructed 41.60→47.68 FPS (+14.6%), both repeats improved; draws 313→259 with effectively identical primitives (11537), ground-mark contribution 125→71 draws (−43.2%). Idle live 45.35→53.50, reconstructed 1× 38.13→45.62, 5× 27.17→34.66, BUILD 39.07→44.53, live pan 37.21→38.83, frozen pan 40.49→45.48, ACTIVITY 41.07→46.30. Ground-mark omission control 53.65→55.83 with 188 draws unchanged, indicating some residual session drift; all full cases improved but attribution is descriptive, not randomized. Source CI #1114 passed; retained for performance, live rendered fidelity on other targets not independently established. Candidate route omission 54.81 FPS / 4103 primitives vs full 47.68 / 11537, making routes the next candidate. Live p99 tails remain ~80–93 ms; defer precise model/publication attribution. Pass C subsequently measured in the quick pair below; preserves ordered native AA strokes.

Pass C quick pair (`85dc95b` → `62b87d9`, reports `2ee0041`): [runner](render_sampler_20261213T212517439Z-9276.txt) / [baseline](profile_2026-12-13T21-28-08_8260_68104904.json) / [candidate](profile_2026-12-13T21-29-16_8804_67267734.json). All 12 cases complete, matched fixture, advancement/publications, shell 12/12. Frozen reconstructed mean 45.96→44.75 FPS, 11537→11087 primitives, 259 draws unchanged; frozen pan 43.24→45.58 FPS, 10548→9603 primitives, P99 27.36→24.74 ms. Live reconstructed 43.76→45.51 (1×), 32.91→33.91 (5×); second frozen control tails worse, entry preparation ~9–13 ms higher. Provisionally retain tighter ordered stroke runs for panning; no further subdivision campaign. Owner deferred all NETWORK-specific screen baking in PR #93 because performance is sufficient and gameplay design will evolve. Investigate residual CPU tails with existing scope instrumentation; no timing/observation changes without evidence. Quick pair wall 98.76 s vs preceding full pair 351.83 s (excludes external import/cleanup).

NETWORK CPU attribution (`03f256a`, reports `558a3c1`): [JSON](profile_2026-12-13T21-51-40_14224_58213233.json) / [runner](render_sampler_20261213T214951947Z-9276.txt). All three 10 s live cases completed, 10/10/50 actual steps and publications, laptop ANGLE, shell 12/12. Mean inclusive station.step / session.readings_publication per simulated second: idle 9.45/40.10 ms, reconstructed 1× 10.11/44.51 ms, 5× 10.18/44.69 ms. In reconstructed 5×, full readings 27.93 ms (edges 15.63, nodes 9.16, registers 3.07 inclusive); map refresh 11.06 ms, predictions 1.56 ms, selection total 14.33 ms. Router advancement 1.82 ms; electrical solver reused all 50 steps. Publication 81.4% of combined step/publication time, not total frame time; no GPU timing or deferred redraw attribution from these samples. Live P95/P99 81.06/87.39 ms at 5×. Prioritize edge observation projection, then node and map preparation only if warranted; preserve simulation timing and save semantics. Candidate D1 uses immutable detached templates and exact projected schedule intervals; no measured gain yet.

D1 quick pair (`558a3c1` → `ddb18fc`, reports `f8eb413`): [runner](render_sampler_20261213T215923862Z-9276.txt) / [baseline](profile_2026-12-13T22-02-27_13332_67638184.json) / [candidate](profile_2026-12-13T22-03-35_2384_67066641.json). All 12 cases complete; same authored fixture, laptop/backend/settings, actual 5/5/25 live steps and frozen controls. Idle 53.30→53.90 FPS, reconstructed 1× 47.29→46.58, 5× 34.96→35.60; frozen controls 48.52→48.00 and 47.00→47.88. Live p99 67.39→59.26, 79.89→72.92 and 81.04→78.80 ms. Average FPS unchanged within control variation; modest descriptive tail improvement, not a directly measured reduction in projection CPU cost. D1 source CI #1123 passed; provisionally retain. D2 targets repeated node candidate-list materialization, verified ranking and boolean eligibility using one ephemeral list per node reading, preserving full rank/command policy and detached outputs. No persistent cache or map invalidation change; no D2 performance claim yet. Combined scope and final integrated results follow; both candidates retained.

Combined D1+D2 scoped acceptance (`03f256a` → `c33c1a5`, reports `ba37e43`): [candidate JSON](profile_2026-12-13T22-13-30_8324_59058483.json) / [runner](render_sampler_20261213T221141840Z-9276.txt). Same 3-case fixture and reported host/settings, exact observed start/end states, 10/10/50 steps and publications, shell 12/12. Separate instrumented sessions, not an uninstrumented matched FPS pair. Mean inclusive edge/node/full readings at reconstructed 5×: 15.628→8.779 / 9.164→8.077 / 27.930→20.000 ms per simulated second (−43.8% / −11.9% / −28.4%). Publication idle/1×/5×: 40.099→31.663 / 44.514→36.942 / 44.692→36.992 ms (−21.0% / −17.0% / −17.2%). Map refresh 11.055→11.165 ms and station step 10.183→10.558 ms at 5×, essentially similar; nested scopes overlap. 5× instrumented p99 87.39→77.27 ms. D2 CI #1125 passed; retain D1+D2 on combined evidence, without attributing individual timing savings from this combined capture. No D3 or further map preparation/caching campaign.

### Final integrated NETWORK comparison — accepted laptop performance

Matched `00ce929` → `ba37e43`, reports `2685708`: [runner](render_sampler_20261213T221533698Z-9276.txt) / [baseline](profile_2026-12-13T22-20-27_6128_194398235.json) / [candidate](profile_2026-12-13T22-23-43_14028_194927929.json). All 44 cases completed, identical fixture and reported laptop settings, shell geometry matched. All full-presentation workloads improved mean FPS and p99; both frozen reconstructed controls improved (45.45→47.64, 44.88→48.30). Use this same-invocation baseline rather than the earlier separate-session screening. No GPU timing. Selected uninstrumented full workloads:

| Workload | FPS before → after | p99 frame gap (ms) before → after |
| --- | ---: | ---: |
| Idle 1× | 48.12→53.78 | 72.28→58.83 |
| Reconstructed 1× | 42.93→46.46 | 82.27→71.41 |
| Reconstructed 5× | 31.30→37.09 | 84.46→72.87 |
| Orbital | 41.30→45.81 | 75.87→67.00 |
| BUILD | 40.79→46.23 | 85.24→72.84 |
| Traffic 1× | 40.76→47.48 | 81.69→76.92 |
| Traffic 5× | 29.80→35.73 | 90.90→76.68 |
| Pan live | 39.53→43.04 | 88.62→73.61 |
| Pan frozen | 42.14→46.21 | 27.66→24.91 |
| ACTIVITY | 42.89→47.11 | 89.79→78.48 |

Frozen reconstructed draws 313→259, primitives ~11537→11087; frozen pan primitives ~10731→9551. Ground-mark omission draws unchanged at 188 and FPS 56.95→56.30, while full controls improve; supports real retained rendering savings, not proof of no drift. Most synchronous preparation times slightly higher (first reconstructed frozen 131.07→139.50 ms; BUILD lower 216.61→208.10 ms). Traffic 5× advanced/published 25→26 seconds and visible traffic frame counts vary; pan distances ~1930–1940 logical units and endpoint positions differ slightly. Other non-pan start/end observations matched. Do not claim identical per-frame workload or measured cross-device gains. Pair in-process wall time 352.80 s, excluding external setup/import/cleanup. Retain A–D2 as a set; no further performance campaign, NETWORK-specific baking deferred. Actual rendered target fidelity and final source review separate from performance acceptance.

## SOFTWARE native animation retention (PR #94)

[Paired bundle JSON](render_sampler_20261214T015005289Z-9276.json) / [TXT](render_sampler_20261214T015005289Z-9276.txt); raw per-revision [baseline JSON](profile_2026-12-14T01-52-46_13532_55236668.json) / [TXT](profile_2026-12-14T01-52-46_13532_55236668.txt), [candidate JSON](profile_2026-12-14T01-53-41_2392_54523403.json) / [TXT](profile_2026-12-14T01-53-41_2392_54523403.txt). Complete paired `-SharedTier Software`, same fixture hashes, same laptop N4200/HD505 ANGLE, Godot 4.7.2, fullscreen 1366×768 (1067×600 logical), amber, overlay on, no cap/VSync. Baseline `597d3ac`, candidate `d4f6c31`. JSON fixture and paired report are authoritative (generic individual TXT preamble still describes the historical default timing, not this tier).

| Workload | Mean FPS before → after | p50 ms | p95 ms | p99 ms |
| --- | ---: | ---: | ---: | ---: |
| Idle 1× first | 70.09→67.74 | 14.02→14.40 | 15.76→16.60 | 22.47→22.82 |
| Stage 1× | 41.84→56.82 | 22.30→16.14 | 34.50→21.76 | 42.71→29.37 |
| Stage 5× | 39.59→52.51 | 21.93→18.74 | 43.19→29.90 | 44.42→38.93 |
| Idle 1× repeat | 62.34→62.95 | 15.55→15.69 | 18.70→17.20 | 26.56→26.01 |

All eight cases passed context validation, 12/12 shell skins baked at start/end, same 18 packages/ten visible slots, exact sample.bank.rcb.v1, 1 s warmup / 8 s measurement. Stage 1× 8 seconds/8 publications, 1 cycle started, 335/335→455/455 active frames; stage 5× 40 seconds/48 publications, 5 cycles started (four completed), 317/317→421/421 active frames. Idle 8/8, RAM empty. Canvas draws 221→222, mean primitives ~4186 idle / ~4163 staging 1× / ~4162 staging 5×, effectively unchanged. No GPU or scoped CPU attribution. The large active improvement outweighs idle drift; retain native invalidation/translation changes, no additional baking campaign indicated. Primary ARM64 and desktop performance, actual rendered parity and incoming animation timing unmeasured.


## Retained opaque-prefix rendering — PRs #99–101

The [implementation playbook's evidence section](../../docs/engineering/RETAINED_BACKING_INTEGRATION.md#7-measured-evidence-and-current-activation) is the consolidated quantitative index for G1/G3/G4 and P3/P4/P5, and [P7 four-way offline-bank policy evidence](../../docs/engineering/RETAINED_BACKING_INTEGRATION.md#p7--incremental-value-of-comms-offline-banks), including paired frame means/tails, actual coverage, correctness, memory, hardware scope, accepted/qualified dispositions and direct links to raw JSON and runner receipts. Preserve these files, including interrupted reports; do not retest historical experiments as routine development. For original reasoning see [PR #99 investigation](../../docs/research/RASTER_RETENTION_INVESTIGATION.md), [PR #100 review](../../docs/research/INTERFACE_RENDERING_DECISION.md), and [PR #101](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/pull/101).

P7, laptop `ef4cba6`: [JSON](profile_2026-12-16T00-59-38_9860_99815006.json) / [TXT](profile_2026-12-16T00-59-38_9860_99815006.txt). Complete four-way active COMMS comparison, actual fixed shell and both verified page banks on/off before construction; see the linked P7 interpretation and JSON (generic TXT banner/counters are not authoritative for this protocol).
