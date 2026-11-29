# Visual direction

## Intent and authority

This is the working guide to the game's interface and graphic language. It complements [DESIGN_PRINCIPLES.md](DESIGN_PRINCIPLES.md), [SETTING_BRIEF.md](SETTING_BRIEF.md) and the hardware contract in [MFD_INTERFACE.md](MFD_INTERFACE.md). It describes the intended direction, not the current implementation or a finalized art specification.

The UI is the game's graphical world: a diegetic, purpose-built technical workstation for a hardened scientific station, with a technological lineage rooted in Cold War cassette futurism. It should feel practical, austere and physically grounded, not like a conventional game HUD wearing a retro skin. The visual interest comes from the equipment, its behavior and the information it presents.

## Reference images

The owner's [visual reference collection](Visual%20reference%20images/) is the primary visual reference. Study the relevant images when designing a new page or substantially changing the shared interface.

| Reference | What to draw from it |
| --- | --- |
| [Ship diagnostics](Visual%20reference%20images/ship-diagnostics.png) | Isometric wireframe, equipment inventory, aligned status indicators, explicit links between selected components and their physical locations. |
| [Deployment overview](Visual%20reference%20images/deployment-overview.png) | Equipment illustrations, compact specification fields, distinct visual grouping, selective schematic highlighting. |
| [Remote link](Visual%20reference%20images/remote-link.png) | Timestamped operation sequences, segmented progress bars and an overlay that illustrates an actual connection being established. |
| [Drone schematic](Visual%20reference%20images/drone-schematic.png) | Operational topology, room and equipment identifiers, geometric symbols, hatching, command feedback and per-unit telemetry traces. |
| [Colony analysis](Visual%20reference%20images/colony-analysis.png) | Trend plots, layered analytical graphics, event logs, selective color and information-rich composition. |
| [Alien: Isolation — rewire interface](Visual%20reference%20images/AI%20In-World%20Interface%202.jpg) | Installed industrial equipment character, strong local hierarchy, chunky technical lettering, resource counters and a spatial schematic paired with system controls. |

The Duskers 2 references establish the principal graphical language; Alien: Isolation reinforces the physical, industrial character. Interpret these references rather than copying their layouts, assets or fictional systems. Reference files are for design study, not game assets.

## Graphic language and composition

- Favor black or near-black fields in dark palettes, crisp geometric linework, sharp-cornered frames, restrained fills and structured compartments. The existing light palette is an intentional exception; preserve the same contrast hierarchy using its light background.
- Use line weight, brightness, scale, grouping and alignment to establish hierarchy. Not every section needs its own box. Avoid repetitive grids of oversized cards when a compact list, annunciator matrix or diagram communicates more effectively.
- Prefer technical illustrations, isometric wireframes, topology maps, block diagrams, connection paths, charts, segmented bars, hatching and distinctive geometric glyphs. The interface need not be exclusively flat or two-dimensional: rendered technical imagery is welcome where useful.
- Let each page's function determine its composition. A schematic may dominate a control page; a plot or table may dominate a diagnostic page. Use headers, secondary readings, logs and contextual detail where they help. Do not force every page into the same dashboard template.
- Design the primary instruments for direct pointer interaction combined with contextual softkeys: let graphical equipment, schematics and registers support intuitive selection and control. Do not simplify the primary visual composition merely to fit an identical button-only interaction sequence; a simpler MFD-accessible register or selection menu is acceptable where needed. See [DESIGN_PRINCIPLES.md](DESIGN_PRINCIPLES.md) and [MFD_INTERFACE.md](MFD_INTERFACE.md).
- Preserve the seven bottom and three right MFD softkey positions and reserved content space. Integrate action labels into the equipment's visual language. Respect the existing input and layout contract rather than reproducing the physical bezel or keyboards depicted in references. The game has its own graphical softkey design; the DFCD-MFD desktop application's appearance is not a requirement.

## Instrumentation and information

Graphics should convey what equipment does, where it is, how it is connected, what the operator has selected and what the equipment reports. Where appropriate, selecting a component should highlight its corresponding physical or logical location. Schematics may simplify geometry but should remain consistent with the station's established structure and exposed equipment state.

Keep readings, logs, charts, indicators and meaningful animation tied to actual available data. Do not fabricate live telemetry or imply that an unimplemented system is operational. Decorative ambient effects are acceptable when they cannot be mistaken for instrument readings. Distinguish unknown, unavailable and stale information from confirmed faults. The interface must not reveal world information that the station cannot observe or infer.

Use concise technical nomenclature, recognizable units, stable identifiers and aligned values. Show selection, equipment state, available commands and command results distinctly. Dense displays are encouraged where useful, but never at the expense of an operator's ability to understand the current situation.

## Typography and symbology

Prefer compact technical monospace or near-monospace lettering, with clear numerals, distinct ambiguous characters and good readability at small sizes. Use restrained uppercase headings, terse labels, aligned numeric columns and consistent hierarchy; longer messages may use ordinary sentence case. Avoid novelty sci-fi fonts, consumer-app typography and authoritarian display lettering.

Use a coherent family of simple geometric symbols for equipment, states and connections. Reuse meanings across pages. Combine symbols with labels, shapes, patterns or other cues where meaning would otherwise be ambiguous. A specific typeface and complete symbol catalog are not yet selected; establish and reuse conventions as actual instruments are developed.

## Color and focus

Retain the four selectable presentation palettes documented in MFD_INTERFACE.md. Separate theme roles (background, framing, text, emphasis) from operational meanings (state, severity and selection). Exact color values may vary by palette.

| Meaning | Preferred treatment |
| --- | --- |
| Nominal | Readable normal or positive accent; concise status text. |
| Selection / focus | High-contrast inversion, outline or another unmistakable focus cue. Selection is not an alarm. |
| Active / pending operation | Distinct activity indication, progress or explicit state label; amber is a reference-inspired option. |
| Warning / degraded | Restrained warning accent plus explicit status. |
| Critical fault / danger | Strong, sparingly used emphasis; red where appropriate. |
| Inactive / unavailable / unknown | Muted but legible treatment and an explicit state distinction. |

No critical meaning should depend on hue alone. Use text, symbols, line patterns or shape as reinforcement. Ensure that warnings and selected states remain distinguishable in every palette, including amber and avionics white. Exact semantic color mappings remain to be established and tested.

## Motion and display character

Animate real activity where it improves comprehension or atmosphere: signal propagation, changing measurements, operation sequences, progress, cursor movement and equipment state transitions. Use restrained ambient motion; avoid gratuitous transitions, distracting flashing and perpetual activity that implies nonexistent system behavior.

Subtle scanlines, phosphor glow, softness, noise or minor display imperfections may reinforce the reference aesthetic. Treat these as adjustable presentation effects, not prerequisites for the visual identity. Keep critical text and symbols sharp and usable, including with effects disabled. Profile expensive effects on target hardware before imposing them or reducing game functionality.

## Asset workflow

Develop static artwork independently of live instruments. Keep production assets under `the-bunker-game/assets/`, grouped by purpose as needed; reference screenshots stay outside the Godot project. Prefer editable SVG for monochrome technical illustrations, transparent PNG for raster imagery and GLB for 3D models where useful. Use original or appropriately licensed assets, not copied reference artwork. Keep source files and necessary Godot import metadata in version control; do not commit the generated .godot cache or every artistic iteration.

For a replaceable asset, record its path, dimensions, color/transparency convention, coordinate system and any connection anchors here (or in a dedicated asset specification only when the collection grows enough to justify it). Asset workshops can iterate on standalone files without modifying game code. Replace the production file only when the owner approves it; retain the same contract for a drop-in replacement. If dimensions, anchors or integration requirements need to change, coordinate that change with development. The game owns live text, state-dependent colors, connections, progress and other instrumentation; do not bake these into static artwork.

### Station exterior asset

- Production file: [station_exterior.svg](the-bunker-game/assets/illustrations/station_exterior.svg), Godot path `res://assets/illustrations/station_exterior.svg`.
- SVG canvas: width/height 512 × 512, viewBox `0 0 512 512`, transparent background, white (#ffffff) linework with optional varying opacity. Use self-contained paths and shapes supported by Godot's SVG importer; avoid embedded fonts, external references and filter-dependent effects.
- Isometric above-ground installation symbol, not an approved physical floor plan. Keep all art within the canvas with padding; reserve the area above the roof for the communications route. The antenna terminal must meet the exact point **(208, 64)** in SVG coordinates (40.625%, 12.5% from top left). Keep the route extending rightward from this point clear of artwork, within the asset at y=64; the terminal mark itself is drawn by the game.
- No labels, background grid, connection paths, colored status or fault symbols in the asset. The game tints the illustration with the active palette's bright-text role. In the overview, a shared virtual canvas places the illustration and its separately drawn communications overlay using the same scale and origin.
- Verify a replacement by opening it in Godot and checking the anchor, palette tint, legibility and bounds at the base 1024 × 600 layout. No code change is needed when the contract is preserved.

## Implementation and review

Apply the direction incrementally to shared themes, typography, instrumentation and individual pages. Favor reusable visual components when they solve actual recurring needs, without imposing a speculative universal UI framework. Keep rendering and interface behavior separate from simulation ownership as described in [ARCHITECTURE.md](ARCHITECTURE.md).

For significant visual changes, review an actual rendered page at the 1024 × 600 base layout as well as the other supported resolutions, with all palettes and relevant input methods. Check legibility, contrast, clipping, focus, MFD clearance and the accuracy of displayed information. Compare against the relevant reference images, and distinguish desktop inspection from actual cyberdeck hardware validation. Follow [TECHNICAL_BASELINE.md](TECHNICAL_BASELINE.md) for performance trade-offs.

Avoid glossy holographic HUDs, rounded consumer-app styling, excessive ornamental grunge, decorative diagrams with no purpose, undisciplined color, and overtly militarized or authoritarian visual clichés. Keep the station's identity scientific, robust and understated. Visual refinement should support gameplay and proceed alongside it, not postpone system development until the interface is perfect.
