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

## Next steps

Laptop scheduler verification complete at owner evidence `afbe4ea`: 16 samples, exact cross-revision fingerprints and starts. Plain 120 s old/new idle 0.988/0.984 s, commissioned 1.767/1.617 s, 25 sites 5.529/2.805 s, 50 sites 14.914/4.074 s. Prior incomplete run's first pair independently agrees; exclude interrupted timings. Candidate local invalidation exclusive 292/1226/1284 ms for commissioned/25/50 sites, 480 calls per case, now the largest network scope. Recommend one bounded optimization of repeated known ground dependency proofs; preserve immediate invalidation, no hidden conditions or altered evidence/schedule, full dynamic orbital and control checks. Verify exact reference continuation and matched timing against 6a5b0d5. Retire temporary scheduler reference before merge if no longer needed. No changes to timing/bandwidth/cadence or scheduler policy. Playtest BUILD, STATUS, SAT-LR, native contention, and responsiveness; review verification interval only after evaluation. PR #89 final manual hardware acceptance remains deferred. No merge without explicit owner approval.
