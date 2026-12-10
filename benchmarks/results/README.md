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

First matched QUICK A/B laptop screening (2026-12-10): [combined JSON](render_sampler_20261210T023110592Z-12936.json) / [TXT](render_sampler_20261210T023110592Z-12936.txt); [A JSON](profile_2026-12-10T02-32-53_9072_40012829.json) / [TXT](profile_2026-12-10T02-32-53_9072_40012829.txt); [B artwork + diagnostics JSON](profile_2026-12-10T02-33-34_15700_39602182.json) / [TXT](profile_2026-12-10T02-33-34_15700_39602182.txt). All six cases per revision completed; see [interpretation and projection observations](../../TECHNICAL_BASELINE.md#shared-shell-modernization-and-offline-pilot). Raw reports unchanged; no baked candidate or ARM64 measurement yet.

Offline feasibility evidence: [V1 manifest](shell_bake_probe_2026-12-10T02-50-07_17848/manifest.json) and [V2 manifest](shell_bake_probe_v2_2026-12-10T03-01-17_14444/manifest.json); corresponding PNG atlases and montages in each directory. Desktop native GL, V2 all 240 isolated skin comparisons exact, all 240 full comparisons within 1/255; no installed runtime assets or throughput evidence. See [interpretation](../../TECHNICAL_BASELINE.md#shared-shell-modernization-and-offline-pilot). Preserve raw files.

Real-shell candidate evidence (laptop ANGLE): [generation](shell_bake_generate_2026-12-10T03-21-34_10808/manifest.json), [initial import failure](shell_bake_verify_2026-12-10T03-22-44_11716/manifest.json), [corrected imports and failed shell fidelity](shell_bake_verify_2026-12-10T03-27-47_10896/manifest.json), [root diagnosis and montages](shell_bake_diagnose_2026-12-10T03-32-22_14812/manifest.json). Ordinary sibling playback exact against source in 20/20 cases; generation differs from root-native, low-level child RID also differs for vertical slots. No benchmark or adoption. See technical baseline for attribution.

Corrected schema-2 candidate: [V2 generation](shell_bake_generate_v2_2026-12-10T03-40-42_14768/manifest.json) and [V3 verification](shell_bake_verify_2026-12-10T03-41-12_9632/manifest.json). Laptop actual 1366×768 ANGLE: 12/12 exact imported atlases, 600/600 exact padded regions, 200/200 baked activations and full keys within 1/255, 50/50 exact first-frame transition crops; fidelity screening passed. B/C QUICK next. No other hardware or throughput evidence yet.

First MFD-only B/C QUICK (laptop ANGLE): [combined JSON](render_sampler_20261210T034531261Z-14460.json) / [TXT](render_sampler_20261210T034531261Z-14460.txt); [B raw](profile_2026-12-10T03-47-20_3012_41734235.json) and [C raw](profile_2026-12-10T03-48-03_6532_41830595.json). All matched cases complete and all candidate slot checks baked. −43 frozen draws/frame, −3.25–3.52 ms frozen median; normal FPS +14.4–25.9%. Short single-order screening, not final adoption. See technical baseline for limitations and next stage.

Twelve-control schema-3 screening: [V3 generation](shell_bake_generate_v3_2026-12-10T03-57-09_7648/manifest.json), [V4 verification](shell_bake_verify_2026-12-10T03-57-46_11648/manifest.json). 708/708 padded regions exact, 240/240 activations, 60/60 exact first-frame checks, fallback/recovery passed; 232/240 key crops within tolerance. ALERTS hover/hover-pressed rightmost column differs (46 pixels over tolerance, max 16/255). Generator lacked native alert clipping; schema-4 correction pending hardware verification. No performance run yet.

Complete schema-4 laptop gate: [V4 generation](shell_bake_generate_v4_2026-12-10T04-01-18_13056/manifest.json), [V5 verification](shell_bake_verify_2026-12-10T04-02-01_10560/manifest.json). 12/12 exact imports, 708/708 padded regions, 240/240 baked activations and control crops within 1/255 (66 exact), 60/60 exact first-frame checks, all five extras pass. Clipping correction verified at actual laptop 1366×768. STANDARD B/C next, candidate-first; other hardware and adoption gates remain open.

Complete command-skin STANDARD laptop B/C: [combined JSON](render_sampler_20261210T040620145Z-12552.json) / [TXT](render_sampler_20261210T040620145Z-12552.txt), [C raw](profile_2026-12-10T04-10-12_6604_164078755.json), [B raw](profile_2026-12-10T04-12-58_9328_163982943.json). All 48 rows and 576 candidate endpoint skin checks valid. All 24 matched FPS/median improvements; six frozen pages −67 draws/frame, −4.09–6.46 ms median, normal +21.3–46.4% FPS. Candidate first, two reversed workload passes. See technical baseline for limitations and remaining adoption gates.
