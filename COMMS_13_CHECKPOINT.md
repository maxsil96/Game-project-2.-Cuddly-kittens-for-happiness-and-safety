# COMMS 13 — temporary development checkpoint

Baseline: merged PR #89. Remove before merge after transferring any remaining durable decisions to owning documents.

## Approved scope

200/400 ms routed propagation with whole-second station synchronization, automatic unique-route optimization, general routing retained for redundancy and future remote-to-remote services; no autonomous remote traffic now. Leave bandwidth, verification, registration, native direct exchange timers and content unchanged until playtesting. Preserve owner draft, commissioned resource and design principles.

## Implemented

- `835b84e` and `6f1b20e`: automatic unique permanent ground traversal, general fallback and regression; full CI passed at `65ddb92`.
- `7ff2a67`: authored transport advances in five 200 ms slices only while active, exact per-slice bidirectional budgets, integer transit/timeout/turn/RX clocks, whole-second scheduling and publication, no delivery at LOS, actual byte aggregation and UI latency readings. Save format 56; older files incompatible. Legacy explicit fixture timings unchanged. Full CI passed at `7ff2a67`.
- `97e59d9`: focused timing/causal validation tests, refined minimum byte-time restore bound and owner-supplied UI unit. Targeted injected radio test initially lacked required authored channel identity; CI failed. `c0aba87` corrects binding, adds contention and cached/uncached continuation tests, and reuses actual delivery checks within the authorized interval (invalidated at control mutations and boundaries). Latest CI not yet verified.
- First transport CI suggested longer 25/50-site chain cost; runner variation and faster exchange completion confound raw comparisons. See TECHNICAL_BASELINE.md. Need evaluate same-state cache measurements and matched before/after laptop headless timings before performance claims.

## Next steps

Verify latest CI and remedy concrete failures. Assess cache benefit and profile representative authored idle, active and configured routes at matched revision/host; preserve exact behavior and focus on measured hot paths. Playtest BUILD, STATUS, SAT-LR, native contention, and responsiveness; review verification interval only after evaluation. PR #89 final manual hardware acceptance remains deferred. No merge without explicit owner approval.
