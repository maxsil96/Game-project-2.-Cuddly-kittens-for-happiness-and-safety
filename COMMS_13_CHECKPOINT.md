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

## Next steps

Next optimize automatic verification eligibility/ranking: cheap age/cooldown gates before full route fit, reuse evidence and path keys, avoid redundant validity checks after successful fit. Compare exact ordered dispatch and authoritative state with reference, then matched timing vs 8652801. Follow with local invalidation only if material cost remains. No changes to timing/bandwidth/cadence or scheduler policy. Playtest BUILD, STATUS, SAT-LR, native contention, and responsiveness; review verification interval only after evaluation. PR #89 final manual hardware acceptance remains deferred. No merge without explicit owner approval.
