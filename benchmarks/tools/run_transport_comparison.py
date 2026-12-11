"""Matched authored transport throughput on one host. No timing gates."""
import argparse
import datetime
import hashlib
import json
import pathlib
import shutil
import statistics
import subprocess
import tempfile

ROOT = pathlib.Path(__file__).resolve().parents[2]
BASELINE = "65ddb929730f8833e966ab9c93a424b793f9be92"
PROBE = pathlib.Path("the-bunker-game/tests/authored_transport_benchmark.gd")
CASES = {"authored-idle", "commissioned-ground-orbit", "synthetic-loaded-25", "synthetic-loaded-50"}


def git(*args):
    return subprocess.check_output(["git", "-C", str(ROOT), *args], text=True).strip()


def run(command, log, timeout):
    with log.open("w", encoding="utf-8") as out:
        result = subprocess.run(command, stdout=out, stderr=subprocess.STDOUT, timeout=timeout)
    text = log.read_text(encoding="utf-8", errors="replace")
    if result.returncode or any("SCRIPT ERROR:" in line or line.startswith("ERROR:") for line in text.splitlines()):
        raise RuntimeError(f"Failed: {log}\n{text[-4000:]}")
    return text


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", required=True, help="Pinned Godot 4.7.2 console executable")
    parser.add_argument("--baseline", default=BASELINE)
    parser.add_argument("--candidate", default="HEAD")
    parser.add_argument("--require-equivalence", action="store_true", help="Require exact cross-revision workload fingerprints (unchanged simulation policy)")
    parser.add_argument("--output", type=pathlib.Path)
    parser.add_argument("--seconds", type=int, default=120, choices=[60, 120, 300, 600])
    parser.add_argument("--repeats", type=int, default=3, choices=[1, 2, 3])
    args = parser.parse_args()
    godot = shutil.which(args.godot) or str(pathlib.Path(args.godot).resolve())
    version = subprocess.check_output([godot, "--version"], text=True).strip()
    if not version.startswith("4.7.2.stable"):
        raise RuntimeError(f"Expected Godot 4.7.2 stable, got {version}")
    revisions = {name: git("rev-parse", f"{ref}^{{commit}}") for name, ref in
                 (("baseline", args.baseline), ("candidate", args.candidate))}
    # Use the probe from the pinned candidate, never uncommitted local source.
    probe = subprocess.check_output(["git", "-C", str(ROOT), "show", f"{revisions['candidate']}:{PROBE.as_posix()}"])
    stamp = datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    output = (args.output or ROOT / "benchmarks/results" / f"transport_{stamp}").resolve()
    output.mkdir(parents=True, exist_ok=False)
    report = {"revisions": revisions, "godot": version, "probe_sha256": hashlib.sha256(probe).hexdigest(),
              "seconds": args.seconds, "samples": [], "status": "incomplete"}
    import platform
    report["host"] = {"platform": platform.platform(), "processor": platform.processor(), "machine": platform.machine()}
    worktrees = {}
    try:
        with tempfile.TemporaryDirectory(prefix="comms-bench-") as directory:
            try:
                for name, revision in revisions.items():
                    path = pathlib.Path(directory) / name
                    git("worktree", "add", "--detach", str(path), revision)
                    worktrees[name] = path
                    (path / PROBE).write_bytes(probe)
                    run([godot, "--headless", "--path", str(path / "the-bunker-game"),
                         "--editor", "--import"], output / f"{name}-import.log", 300)
                def sample(name, label, profile):
                    print(f"{name} {label}", flush=True)
                    log = output / f"{name}-{label}.log"
                    text = run([godot, "--headless", "--path", str(worktrees[name] / "the-bunker-game"),
                                "--script", "res://tests/authored_transport_benchmark.gd", "--",
                                f"--seconds={args.seconds}", f"--profile={int(profile)}"], log, 300)
                    rows = [json.loads(line.split(" ", 1)[1]) for line in text.splitlines()
                            if line.startswith("TRANSPORT_BENCH ")]
                    if ("TRANSPORT_BENCH_RESULT failures=0" not in text.splitlines() or len(rows) != len(CASES)
                            or {row["case"] for row in rows} != CASES):
                        raise RuntimeError(f"Incomplete workload: {log}")
                    for row in rows:
                        row.update(revision=name, repetition=label)
                        report["samples"].append(row)
                    (output / "report.json").write_text(json.dumps(report, indent=2), encoding="utf-8")
                for i in range(args.repeats):
                    order = ("baseline", "candidate") if i % 2 == 0 else ("candidate", "baseline")
                    for name in order:
                        sample(name, str(i+1), False)
                for name in ("baseline", "candidate"):
                    sample(name, "profile", True)
                for name in revisions:
                    for case in CASES:
                        rows = [r for r in report["samples"] if r["revision"] == name and r["case"] == case]
                        for field in ("initial_fingerprint", "final_fingerprint", "exchanges_started"):
                            if len({r[field] for r in rows}) != 1:
                                raise RuntimeError(f"Nondeterministic repeated workload: {name} {case} {field}")
                if args.require_equivalence:
                    for case in CASES:
                        rows = [r for r in report["samples"] if r["case"] == case]
                        for field in ("initial_fingerprint", "final_fingerprint", "exchanges_started"):
                            if len({r[field] for r in rows}) != 1:
                                raise RuntimeError(f"Cross-revision workload differs: {case} {field}")
                report["cross_revision_equivalence"] = args.require_equivalence
                report["status"] = "complete"
            finally:
                for path in worktrees.values():
                    git("worktree", "remove", "--force", str(path))
    finally:
        (output / "report.json").write_text(json.dumps(report, indent=2), encoding="utf-8")
    print("MATCHED_TRANSPORT " + json.dumps({"revisions": revisions, "seconds": args.seconds, "godot": version}))
    for case in sorted(CASES):
        row = {"case": case}
        for name in revisions:
            samples = [r for r in report["samples"] if r["revision"] == name and r["case"] == case]
            plain = [r["wall_us"] for r in samples if not r["profiled"]]
            prof = next(r for r in samples if r["profiled"])
            row[name] = {"plain_us": plain, "median_us": statistics.median(plain),
                         "exchanges_started": prof["exchanges_started"], "profile_wall_us": prof["wall_us"],
                         "scopes": {s["scope"]: {"calls": s["calls"], "inclusive_us": s["inclusive_us"], "exclusive_us": s["exclusive_us"]}
                                    for s in prof["profile"]["scopes"] if s["scope"].startswith("network.")}}
        print("MATCHED_CASE " + json.dumps(row))
    print("REPORT", output / "report.json")


if __name__ == "__main__":
    main()
