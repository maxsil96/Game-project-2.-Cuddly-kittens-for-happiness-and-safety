# COMMS 13 — temporary development checkpoint

Baseline: merged PR #89. Remove this file before merge after integrating durable decisions in owning documents.

## Approved scope (owner, 11 December 2026)

- Routed propagation: 200 ms per ordinary hop; 400 ms coupled SAT-LR hop. Investigate active-transport-only substeps or scheduled events within the station's existing one-second synchronization boundary; no fivefold station or route-planning cadence. Preserve rate, contention, actual/known separation, persistence, contact loss and 1x/5x equivalence. Retain existing verification/registration timers and rates pending playtesting.
- Automatically exploit permanent unique-path configured ground scopes; retain general alternative/orbital search. Meridian-centric routes may branch but usually have one selected path. Reuse paths across unchanged configuration. Do not prohibit eventual remote-to-remote periodic exchanges; these are a future feature, not part of this PR.
- Independently compare timing and routing changes with baseline. Preserve owner-authored draft, commissioned resource, accepted instruments and design principles.

## First slice: routing (implemented, CI pending)

The timing audit found broader dependencies in transport phase advancement, per-second byte budgets, remote issue/commit/receipt times, control chain dispatch, contact-fit estimates, traffic publication and strict reciprocal save validation. To isolate risk, the unique-ground-route fast path is first, before changing timing. At a permanent ground cache miss, traverse reachable confirmed edges once; stop at non-forwarding terminals and fall back on any reconvergence/cycle/parallel edge. Preserve candidate ordering, current checks and original general search. No timing changes. Added line/branch/cycle/parallel fixtures comparing exact candidates, order, 60-second state and map continuation. Existing forced-uncached reference deliberately bypasses the fast path.

## Next slice: transport timing design and implementation

Use integer subsecond units rather than float equality; distinguish propagation latency from elapsed TX/RX and timeout. Audit all path latency producers/consumers (manifest/legacy fixtures, orbital definitions, native bindings, route estimates, UI and persistence). Prefer a common transport-only phase clock, with exact integer capacity apportionment and shared bidirectional budgets; no native occupied-interval leakage. Preserve deterministic arrival/ACK ordering, explicit chain semantics, no delivery at LOS, eligible-time timeout and actual received bytes. Specify how subsecond arrivals, command eligibility and observation/publication are quantized against the station coordinator, including save schema compatibility. Do not invent subsecond world changes from interval-end observations. Run exact boundary, contention, interruption, restore and partition tests before claiming behavior; use existing authored and suspension benchmarks, same host/revision/workload. Existing whole-second latency remains implemented until that slice lands.

References: COMMUNICATIONS_SYSTEM.md, ARCHITECTURE.md, TECHNICAL_BASELINE.md, AGENTS.md. PR #89 manual hardware acceptance remains deferred. Draft; do not merge without explicit owner approval.
