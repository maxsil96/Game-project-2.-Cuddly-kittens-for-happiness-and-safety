# Technical baseline

This document records the intended development environment, target platforms and hardware considerations. It is a practical engineering reference, separate from the creative principles in DESIGN_PRINCIPLES.md.

## Engine and platforms

- Game engine: Godot. The current project declares Godot 4.7 features, uses the GL Compatibility renderer and is implemented in GDScript. The exact editor patch/build version is not yet recorded; these are current implementation choices, not immutable constraints.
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

## Continuous integration

The [Godot smoke tests workflow](.github/workflows/godot-smoke.yml) runs only on pushes to main (normally completed PR merges), not on feature-branch pushes, PR updates or manual dispatches. CI therefore checks the merged baseline, not a pre-merge gate. Test locally before merging. It uses one Ubuntu Linux runner and a pinned Godot 4.7.2 stable release, with SHA-256 verification of the official engine download. It imports the project before running the station, electrical and interface smoke tests. Nonzero exit status, missing success summaries or reported engine/script errors fail the job; superseded runs for the same ref are canceled. Keep the pinned engine and checksum in sync when changing the tested version.

CI is a headless regression check, not a graphical, Windows-export or cyberdeck hardware validation. The exact local editor build remains unrecorded. Review failures in the Actions job logs; run the same scripts locally after importing the project if needed. Keep generated script UID and asset import metadata in Git, not the .godot cache.
