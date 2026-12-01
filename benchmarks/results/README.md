# Simulation profiler results

The in-game CONFIG → DEBUG → PROFILER instrument exports timestamped JSON and TXT reports here when running from a repository checkout. Exported games use a writable user-data directory instead. Use OPEN FOLDER to find the actual destination. Commit only captures relevant to the investigation; the game does not perform Git operations.

Report files contain timing aggregates and hardware/engine/build metadata, not gameplay saves. A Git revision may be unknown (for example packed refs or exported builds); note the exact tested commit and any local changes in the PR when contributing measurements. Compare like-for-like workloads, profiling settings and execution modes. Graphical sliced runs include frame scheduling; headless bulk runs are the raw-throughput baseline. See [TECHNICAL_BASELINE.md](../../TECHNICAL_BASELINE.md).
