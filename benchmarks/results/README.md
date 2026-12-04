# Simulation profiler results

The in-game CONFIG → DEBUG → PROFILER instrument exports timestamped JSON and TXT reports here when running from a repository checkout. Exported games use a writable user-data directory instead. Use OPEN FOLDER to find the actual destination. Commit only captures relevant to the investigation; the game does not perform Git operations.

Report files contain timing aggregates and hardware/engine/build metadata, not gameplay saves. A Git revision may be unknown (for example packed refs or exported builds); note the exact tested commit and any local changes in the PR when contributing measurements. Compare like-for-like workloads, profiling settings and execution modes. Graphical sliced runs include frame scheduling; headless bulk runs are the raw-throughput baseline. See [TECHNICAL_BASELINE.md](../../TECHNICAL_BASELINE.md).

## Rendering alignment (PR #77, 2026-12-04)

- Main `e9b023c`: [JSON](profile_2026-12-04T01-32-47_7968_201554343.json) / [TXT](profile_2026-12-04T01-32-47_7968_201554343.txt).
- Candidate `2418420`: [JSON](profile_2026-12-04T01-37-38_14104_213091095.json) / [TXT](profile_2026-12-04T01-37-38_14104_213091095.txt).

Same Windows N4200/HD505 and Godot 4.7.2 settings, but actual main lacks the new per-instrument capture buckets and workloads differ. See the [technical interpretation](../../TECHNICAL_BASELINE.md#existing-instrument-alignment--pr-77-2026-12-04) and [full historical record](../../docs/engineering/INSTRUMENT_ALIGNMENT_PLAN.md). Preserve these raw reports without rewriting them. Cyberdeck graphical acceptance deferred; no ARM64 measurement implied.
