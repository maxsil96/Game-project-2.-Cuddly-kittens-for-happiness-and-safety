# Technical baseline

This document records the intended development environment, target platforms and hardware considerations. It is a practical engineering reference, separate from the creative principles in DESIGN_PRINCIPLES.md.

## Engine and platforms

- Game engine. The project declares Godot 4.7 features, uses the GL Compatibility renderer and is implemented in GDScript. The regression baseline pins Godot 4.7.2 stable. Individual editor builds are unrecorded.
- Primary desktop target: Windows, x86-64.
- Low-end target: the owner's DFCD cyberdeck, running Debian Linux on ARM64.

## Cyberdeck

The cyberdeck is built around a Radxa ROCK 4 SE single-board computer, with an RK3399-T processor and Mali-T860 integrated graphics. Its native display resolution is 1024 × 600.

The device has a touchscreen, physical keyboard, trackball and programmable physical interface buttons. Consider these input options when designing the interface; do not assume a large desktop display or conventional mouse-only interaction.

The cyberdeck's limited CPU and GPU performance should inform technical decisions. Compatibility and actual performance must ultimately be established through testing on the hardware, rather than inferred from desktop testing.

## Supported display resolutions

| Device | Native target resolution |
| --- | --- |
| Cyberdeck | 1024 × 600 |
| Laptop | 1366 × 768 |
| Desktop | 2560 × 1440 (1440p) |

The interface should remain usable and legible at all three resolutions, accounting for their differing aspect ratios. Avoid fixed layouts that clip controls or information on smaller displays. The cyberdeck's native resolution is the minimum intended layout target, not a requirement that all platforms use an identical layout.

## Low-end support and development priorities

The cyberdeck is the intended low-end hardware target, but its limitations must not unnecessarily constrain the development of the game as a whole.

Prefer shared game logic and adjustable presentation or performance settings where practical. If meaningful features, simulation complexity or technical requirements make full-featured operation on the cyberdeck impractical, a separate reduced-feature or optimized cyberdeck edition is an acceptable option.

Raise substantial compatibility or performance trade-offs with the owner before removing features, reducing simulation fidelity or restricting the main desktop edition. Do not silently compromise the general game to meet the low-end target.

No fixed performance budget, frame-rate target or requirement to maintain separate editions has been established.

## Distribution — future verification

Audit PLAT-001 identified incomplete export configuration, not demonstrated platform incompatibility. Before distribution, establish reproducible Windows x86-64 and Linux ARM64 presets with matching engine templates and explicit out-of-tree output paths. Verify actual builds, Compatibility rendering, MFD input and performance on the intended platforms. A successful Linux host resource-pack run does not establish ARM64 or Windows operation.

## Historical audit evidence

The immutable [v0.1.2.1 release](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/releases/tag/v0.1.2.1) retains `Meridian-Station-Audit-Archive.zip`, including the index, original report, evidence runner, diagnostic fixtures, benchmark logs and rendered captures. The [readable report](https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/blob/1691b40e788a912094e81e09d145b8b66a5f97cb/Meridian-Station-Technical-Audit.md) concerns pre-remediation `be3e368`, not the released `197205d` code.

For major changes, reuse relevant investigation scripts and comparative workloads instead of reconstructing the audit. See the archive's INDEX.md and evidence/README.md. The original runner intentionally checks out the audited commit; adapt fixtures, baseline and expected outcomes for newer code. Some probes count reproduction of the original defect as success; the merged smoke regressions test the corrected behavior. Do not treat all archived experiments as required CI checks.

Historical headless median timings on the Linux x86-64 audit host include electrical step 0.106 ms, nominal station step 0.958 ms, active HF/SAT station step 1.175 ms, COMMS refresh 2.519 ms and COMMS construction 18.483 ms. Use comparable workloads and environments before interpreting differences. These are not frame times, performance budgets or evidence of cyberdeck performance. The archive retains more detailed profiles, endurance results and routing scaling data; profile actual workloads before optimizing.

## Continuous integration

The workflow runs only on pushes to main, normally after a PR merge. On Ubuntu Linux it checks the COMMS geometry and runs the geometry validator regressions before installing the SHA-256-verified Godot 4.7.2 stable release. It then imports the project and runs the station, electrical and interface smoke tests. Nonzero exit status, missing smoke success summaries or reported engine/script errors fail the job. Superseded runs for the same ref are canceled. Keep the engine pin and checksum in sync. See the [Godot smoke tests workflow](.github/workflows/godot-smoke.yml).

Before merging, run `python3 tools/generate_comms_geometry.py --check` and `python3 -m unittest discover -s tools -p 'test_generate_comms_geometry.py'` from the repository root, then import the project and run the three Godot smoke scripts. CI covers headless Linux regressions. Graphical, Windows-export and cyberdeck hardware validation are separate. Keep generated script UIDs and asset import metadata in Git and keep the `.godot` cache out of it.
