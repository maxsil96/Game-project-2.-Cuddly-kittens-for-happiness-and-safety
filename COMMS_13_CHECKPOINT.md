# COMMS 13 — temporary development checkpoint

Baseline: merged PR #89. Remove before merge after transferring any remaining durable decisions to owning documents.

## Approved scope

200/400 ms routed propagation with whole-second station synchronization, automatic unique-route optimization, general routing retained for redundancy and future remote-to-remote services; no autonomous remote traffic now. Leave bandwidth, verification, registration, native direct exchange timers and content unchanged until playtesting. Preserve owner draft, commissioned resource and design principles.

## Implemented

- `835b84e` and `6f1b20e`: automatic unique permanent ground traversal, general fallback and regression; full CI passed at `65ddb92`.
- `7ff2a67`: authored transport advances in five 200 ms slices only while active, exact per-slice bidirectional budgets, integer transit/timeout/turn/RX clocks, whole-second scheduling and publication, no delivery at LOS, actual byte aggregation and UI latency readings. Save format 56; older files incompatible. Legacy explicit fixture timings unchanged. Full CI passed at `7ff2a67`.
- `97e59d9`: focused timing/causal validation tests, refined minimum byte-time restore bound and owner-supplied UI unit. Targeted injected radio test initially lacked required authored channel identity; CI failed. `c0aba87` corrects binding, adds contention and cached/uncached continuation tests, and reuses actual delivery checks within the authorized interval (invalidated at control mutations and boundaries). Full CI passed at c0aba87 (48750079343) and docs head 0090f54 (48750472487).
- First transport CI suggested longer 25/50-site chain cost; runner variation and faster exchange completion confound raw comparisons. See TECHNICAL_BASELINE.md. Matched laptop and Linux comparisons now identify automatic scheduling as the dominant cost (see technical baseline).

## Matched performance investigation

The shared authored_transport_benchmark.gd probe runs on exact pinned baseline 65ddb92 and candidate revisions, using the existing simulation profiler. Four workloads: authored idle, actual commissioned ground/orbit, synthetic configured 25 and 50 sites. Same-host alternating plain repetitions plus separate scoped capture; repeat fingerprints within each revision, no cross-policy equality or wall-time gate. The Python runner creates/removes detached worktrees and retains reports without switching the owner's checkout. CI and owner laptop comparison both completed successfully; 32 matched samples per host, within-revision fingerprints agree. Raw laptop report committed at b9073c5. Baseline/candidate 25-site medians 2.479/4.655 s, 50-site 6.871/15.011 s, commissioned 1.666/1.766 s. Candidate 50-site automatic scheduler exclusive 12.324 s of 15.024 s profiled wall, exchange advancement 0.122 s. Starts 32→92 on stress, 36→40 commissioned; idle effectively unchanged. Linux reproduces the effect. All benchmark runner CI passed.

## Scheduler optimization

`6a5b0d5` implements cheap due/cooldown/occupancy and primary-rank gates, indexed path keys and reuse of validated fit metrics. Keeps exact original ordering and a temporary reference scheduler. All code smoke/Windows tooling/benchmark workflows passed (48755396737/48755396122/48755396214). Matched Linux 120 s candidate-vs-candidate medians (8652801/6a5b0d5): idle 149.469/148.807 ms, commissioned 283.409/264.561, 25 sites 679.717/434.141, 50 sites 2495.788/619.045. All four initial/final fingerprints and exchange counts match across revisions; separate per-second exact reference tests passed. 50-site scheduler exclusive 2065.411/216.962 ms; local invalidation 191.232/169.592 ms. See TECHNICAL_BASELINE.md.

## Ground evidence invalidation optimization

`ae4a72f` reuses successful permanent terrestrial evidence proofs while exact eligible native binding/configured membership snapshots and immutable evidence path identity match, bounded 1024 entries. Conservatively clears on dependency changes, directory replacement and restore. Retains dynamic validation for timed/orbital paths and all active transactions. Matched CI 48842647040 passed exact fingerprints and starts; Linux 120 s medians old/new idle 128.577/129.079 ms, commissioned 221.232/216.473, loaded 25 374.764/281.413, loaded 50 526.800/451.479. Invalidation exclusive 37.835/34.559, 146.347/54.271, 151.519/77.645 ms respectively. Full smoke 48842647077 and documentation-head smoke 48843011478 passed. Laptop repeat `python benchmarks/tools/run_transport_comparison.py --godot "$godot" --baseline 6a5b0d5c2676e9c9b1111736d0a168797452b37f --require-equivalence --repeats 1`.

## Final laptop verification

Owner evidence `54069d3`, `benchmarks/results/transport_20261211T180449Z/report.json`: all 16 samples complete and exact cross-revision fingerprints/starts match. 120 s plain old/new idle 0.970/0.980 s, commissioned 1.623/1.572 s, 25 sites 2.795/1.948 s, 50 sites 3.466/2.789 s. Exclusive invalidation commissioned 289.911/248.254 ms, 25 sites 1221.460/388.990 ms, 50 sites 1254.220/546.861 ms. 50-site p95 step 35.230→28.492 ms; worst 39.975→32.999 ms. Retain both optimizations; conclude targeted performance investigation, no further optimization justified before gameplay acceptance.

## Final review and acceptance checkpoint

`24a0453` removes the temporary duplicate scheduler/reference switch, retains cache-bypass tests, per-second hidden fault/recovery and partition/restore regression, and adds explicit automatic verification priority/cooldown/expiry/window assertions. Review of live transport, exact capacity, local/actual dependency boundaries, phase stamps and restore validation found ordinary pending saves accepted impossible phase/byte combinations. Tightened validation symmetrically with configuration controls and added atomic corrupt-state rejection tests. No changes to valid format 56 state, schedule, physical timing, topology, graphics assets or player-facing policy. Matched CI 48844855585 compares pre-cleanup `ae4a72f` with mandatory equivalence, smoke 48844855599; verify both.

Next: manual gameplay acceptance at 1× and 5×, using a new station or format 56 save. See owning communications verification checklist. Start with VHF-01/NET-01 RLY-01→RLY-04 (VHF)→RLY-05 (HF), branch/manage/STATUS, then simultaneous ordinary satellite/NET-02 bridge, LOS/reacquisition and retained reports, SAT-LR if suitable window, save/load while active. Report UI issues and perceived delays separately for native registration, configuration, VERIFY and STATUS. No additional benchmarking requested absent concrete defect. Final consolidation remove this checkpoint before merge; keep reusable benchmark runner/raw evidence and retire branch-local investigation CI trigger as appropriate. No merge without explicit owner approval.
