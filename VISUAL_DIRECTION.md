# Visual direction

## Intent and authority

This is the working guide to the game's interface and graphic language. It complements [DESIGN_PRINCIPLES.md](DESIGN_PRINCIPLES.md), [SETTING_BRIEF.md](SETTING_BRIEF.md) and the hardware contract in [MFD_INTERFACE.md](MFD_INTERFACE.md). It records shared visual guidance and implemented artwork integration contracts; it is not a finalized art specification. Instrument-specific behavior belongs to the system documents.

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
- Design instruments for direct pointer interaction: let graphical equipment, schematics and registers support intuitive selection and control. Physical MFD softkeys complement the pointer interface with persistent subsystem access and useful contextual commands. Do not constrain graphical composition or introduce duplicate UI solely to support button-only operation. See [DESIGN_PRINCIPLES.md](DESIGN_PRINCIPLES.md) and [MFD_INTERFACE.md](MFD_INTERFACE.md).
- Preserve the seven bottom and three right MFD softkey positions and reserved content space. Integrate action labels into the equipment's visual language. Respect the existing input and layout contract rather than reproducing the physical bezel or keyboards depicted in references. The game has its own graphical softkey design; the DFCD-MFD desktop application's appearance is not a requirement.

## Instrumentation and information

Graphics should convey what equipment does, where it is, how it is connected, what the operator has selected and what the equipment reports. Where appropriate, selecting a component should highlight its corresponding physical or logical location. Schematics may simplify geometry but should remain consistent with the station's established structure and exposed equipment state.

Keep readings, logs, charts, indicators and meaningful animation tied to actual available data. Do not fabricate live telemetry or imply that an unimplemented system is operational. Decorative ambient effects are acceptable when they cannot be mistaken for instrument readings. Distinguish unknown, unavailable and stale information from confirmed faults. The interface must not reveal world information that the station cannot observe or infer.

Use concise technical nomenclature, recognizable units, stable identifiers and aligned values. Show selection, equipment state, available commands and command results distinctly. Dense displays are encouraged where useful, but never at the expense of an operator's ability to understand the current situation.

For maintenance mode, see [MAINTENANCE_INTERFACE.md](MAINTENANCE_INTERFACE.md) for the agreed dot-matrix overlay with faint cross-shaped falloff, outward-offset double workspace perimeter frame and header annotation, selectable equipment zones, shared maintenance window/button style and footer toggle with hazard-striped end caps and depressed active treatment. The current palette remains in use; the stripes identify maintenance interaction rather than an alarm. Refine the exact graphic treatment against actual instruments and all supported palettes.

## Typography and symbology

Prefer compact technical monospace or near-monospace lettering, with clear numerals, distinct ambiguous characters and good readability at small sizes. Use restrained uppercase headings, terse labels, aligned numeric columns and consistent hierarchy; longer messages may use ordinary sentence case. Avoid novelty sci-fi fonts, consumer-app typography and authoritarian display lettering.

Use a coherent family of simple geometric symbols for equipment, states and connections. Reuse meanings across pages. Combine symbols with labels, shapes, patterns or other cues where meaning would otherwise be ambiguous. The implemented shared theme (`ui/palettes.gd`) uses a system monospace fallback list, not a bundled or final typeface. A complete symbol catalog is not yet selected; establish and reuse conventions as instruments develop.

## Tactile instrument language

The owner-selected component workshop establishes the next visual baseline, not a station-wide production migration. Run [visual_workshop.tscn](the-bunker-game/workshops/visual_workshop.tscn) as a standalone scene (F6 in the editor). COMPONENTS, MFD + PANELS, REGISTERS and MOTION contain the reference specimens; production comparisons and unselected alternatives are not approved designs. The MOTION tab's default R2 footer preview is the approved station execution indicator design described below. The workshop uses synthetic data and does not issue station commands.

- **Commands:** sharp rectangular mounted caps, recessed housings, restrained edge highlights/shadows and visible depression on press. Latching controls have a separate indicator gutter above the legend. Keep interaction feedback distinct from actual equipment state, command acceptance and availability; preserve the existing input and press/release identity contracts.
- **MFD:** retain the hardware-aligned slot geometry in MFD_INTERFACE.md. Horizontal keys use the mounted cartridge, inset upper-right indicator (or contextual detail), no lower light rail and a single centered vertical light at each end for subsystem selection. Side keys use a shallow flush cap with mounting shoulders and a recessed longitudinal light channel. Do not copy the full-size instrument-button bezel into the narrow rail.
- **Annunciators:** individual recessed lenses in a common housing, readable unlit legends and selective backlighting with contrasting text. Illumination follows the actual observed state and appropriate palette/severity role, never decoration or inferred hidden faults. A lamp-test specimen is a workshop aid, not live station behavior.
- **Meters:** retain the selected segmented capacity, digital readout and bipolar transfer geometry from COMPONENTS; the numerical typography convention below also applies to their readouts. Missing telemetry must remain explicitly unavailable, not zero or an invented reading.
- **Registers:** retain restrained production framing and distinguish printed lettering from electronic readings through typography and hierarchy. General frame redesigns and segmented mode-selector treatments remain exploratory. The selected status treatment is conventional-font bracketed text with a small trailing rectangular marker, e.g. `[ACTIVE] ▪`; align as a complete group and use the owning semantic color role. Brackets-only and marker-only remain comparison specimens.

**Numerical lettering.** Select typography by the information's function, not whether a number changes. Use conventional technical lettering for headings, labels, equipment names and identifiers (HANDLER 01, SAT-02), key hints, commands, units, statuses and ordinary textual records (including dates/timestamps in logs). Use seven-segment digits for numerical instrument readouts: measured values, counts, percentages, countdowns, setpoints, limits and both terms of quantity/capacity or delivered/requested pairs. Static denominators inside a numerical readout are not an exception. Use conventional lettering for surrounding labels and units. Do not automatically convert digits in arbitrary text. Keep unknowns legible and distinct from zero. Readability takes priority: refine glyph geometry/spacing and available size first, then allow explicit field-level conventional-font exceptions when necessary. No general minimum size or complete exception list is established.

**Reuse and adoption.** The shared native drawing/control library lives in `the-bunker-game/ui/instrumentation/`. The workshop consumes it directly; production adoption is incremental. Use `instrument_button.gd` (CommandButton-derived, with explicitly supplied lamp state) for full-size controls; use `instrument_draw.gd` for mounted caps, annunciator lenses, segmented capacity and bipolar tracks; use `instrument_typography.gd` for conventional labels, measured segmented readouts (explicit conventional fallback), and bracketed status with trailing marker. `instrument_softkey.gd` provides the approved MFD renderer with existing command binding behavior; shell migration is separate. Native helpers draw during a CanvasItem draw callback; callers with a custom draw transform must pass it to the helpers that change transforms, and retain responsibility for redraw invalidation. Do not copy geometry into subsystem scripts or import workshop scenes from production. Keep existing render backends, layout, observation and input contracts; adapt retained/batched backends deliberately rather than force a new node framework. Follow the [rendering engineering guide](docs/engineering/RENDERING_GUIDE.md): retain ordered displayed regions when visible dependencies are unchanged; update only affected readouts, lamps and controls, not whole instruments on each publication or frame. For costly repeated lettering, `layout_readout` and `draw_prepared_readout` permit instrument-local current-layout reuse keyed by formatted value, size, role, available width and fallback choice. Palette tint is applied on replay. Prepared reuse does not avoid draw-list replacement or GPU rendering; no global mutable cache, new shader or renderer is required. Full-size cap reference heights are 44/56 logical px (without/with lamp); compact geometry requires its own fit review, not indiscriminate scaling. The workshop is the shared reference and regression surface. Pilot on a limited instrument before wider migration; check base resolution, all palettes, input and performance. Compact button/lens geometry, digit legibility, additional gauge types, animation and transitions remain iterative, not silently standardized by subsystem work.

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

No critical meaning should depend on hue alone. Use text, symbols, line patterns or shape as reinforcement. Ensure that warnings and selected states remain distinguishable in every palette, including amber and avionics white. Shared palette roles and dedicated alert-severity colors are implemented in `ui/palettes.gd`; broader semantic mappings and rendered contrast still require iterative verification.

## Motion and display character

Animate real activity where it improves comprehension or atmosphere: signal propagation, changing measurements, operation sequences, progress, cursor movement and equipment state transitions. Use restrained ambient motion; avoid gratuitous transitions, distracting flashing and perpetual activity that implies nonexistent system behavior.

Subtle scanlines, phosphor glow, softness, noise or minor display imperfections may reinforce the reference aesthetic. Treat these as adjustable presentation effects, not prerequisites for the visual identity. Keep critical text and symbols sharp and usable, including with effects disabled. Profile expensive effects on target hardware before imposing them or reducing game functionality.

### Station execution indicator — approved workshop baseline

A compact, non-interactive serial-word indicator (R2 with the refined B housing) is the owner-approved visual baseline. Its in-chat design is accepted and a standalone Godot workshop specimen is implemented; integrated graphical and performance acceptance remain outstanding. It is not yet a production shell feature. Replace the leftmost decorative MFD workspace heading in the existing footer row between alerts and bottom softkeys, without increasing the shell height or losing meaningful context/status/command feedback. Inspect current heading uses before replacement.

Use the selected B housing with the permanent conventional-font legend `COMP ACT` and ten evenly spaced rectangular bit cells in a single shallow recessed rectangular instrument. Use a dark inset, restrained lower-edge highlight and a thin divider between legend and bit register; do not make it look like a clickable cap. Keep the 16 logical px height, 7 × 8 px cells at 9 px pitch and palette accent for lit bits with subdued panel fill for unlit bits. No individual bright outlines, trails, reel icons, apparent progress scale or alarm colors. Set the legend at x=5 with 10 px technical lettering; measure its actual rendered advance, then place the divider 3 px after the measured text end and the 95 px register another 3 px later, with 3 px right housing margin. This avoids a fixed empty gap after ACT across font fallbacks; overall width follows the measured legend rather than a fixed 160 px allocation. The indicator represents supervisory execution, not actual traffic, storage I/O, CPU load or random equipment telemetry. Its synthetic serial pattern deliberately resembles digital logic.

Use the selected fixed circular sequence of 128 bits (45 lit bits), shown below in 16-bit groups for readability. Concatenate the lines without spaces; at phase `p`, cell `i` (numbered from left to right) displays bit `posmod(i - p, 128)` for `i = 0..9`. Advance the phase by one to scroll **left to right**: each bit moves one cell right, a new bit enters at the left, and the rightmost bit leaves the visible window. Wrap seamlessly. Unequal groups of one to three lit bits and one to five dark bits give an irregular appearance without a random generator or changing duty cycle between loops.

```text
1000011001000111
0000100101000110
0001001110010000
0110100001001100
0100000111010001
1001000011010010
0000111000100110
0001000110010000
```

The workshop default is 350 ms per step (44.8 s per complete loop); evaluate at actual footer size and across all palettes before finalizing production cadence and fit. The selected COMP ACT legend and B housing supersede SHIFT and the unframed specimen. The [MOTION study](the-bunker-game/workshops/motion_study.gd) implements R2 as its default footer preview alongside four unselected comparisons, using one visibility-gated synthetic timer. Production must not import the workshop; extract the selected geometry and phase logic into a shared instrumentation component when integrating the shell. Production progression must reflect actual station execution, not merely terminal responsiveness. Bound the visible cadence at accelerated time, freeze the current phase when paused and resume without resetting it. Use a small independent retained CanvasItem and redraw only on visible state changes; no per-frame processing, shader, new texture, or shell-wide invalidation. Do not introduce model work or broaden publication for this indicator. Preserve the existing shell's status, time, FPS overlay, alert/maintenance controls and command bindings. Verify pause/resume, accelerated time, navigation, palette changes and base-resolution fit under the [MFD interface contract](MFD_INTERFACE.md) and [rendering engineering guide](docs/engineering/RENDERING_GUIDE.md). Production integration and performance/graphical acceptance are still pending.

### Shared console fascia — approved direction, exploratory treatments

The persistent alert strip, middle status row and MFD key bank should read as one computer-mounted assembly rather than neighboring self-contained panels. Use the open-bottom B2 direction: a continuous plate with a clear upper boundary, a recessed common alert display, quiet middle row with mounted COMP ACT, and individual tactile MFD keys terminating at the physical display edge. No additional enclosing border beneath the key bank. Keep the existing bottom alignment and hardware relationship, 108 px alert/footer envelope, workspace reserve and side rail geometry; see [MFD_INTERFACE.md](MFD_INTERFACE.md). Preserve warning/caution/advisory shapes, stale and overflow semantics, individual alert inspection, register link, maintenance toggle, contextual heading, status/commands and optional FPS. A structural housing must not intercept pointer input. Separate static fascia geometry from independent alert, control and activity redraws.

The SHELL workshop compares B2.1 (subdued plate), B2.2 (deeper alert recess) and B2.3 (darker open-ended key mounting channel) using actual alert/maintenance controls, approved MFD/COMP ACT renderers and synthetic fixtures. Surface contrast and exact recess treatment remain exploratory; no production shell migration is implied.

## Asset workflow

Develop static artwork independently of live instruments. Keep production assets under `the-bunker-game/assets/`, grouped by purpose as needed; reference screenshots stay outside the Godot project. Prefer editable SVG for monochrome technical illustrations, transparent PNG for raster imagery and GLB for 3D models where useful. Use original or appropriately licensed assets, not copied reference artwork. Keep source files and necessary Godot import metadata in version control; do not commit the generated .godot cache or every artistic iteration.

Record enduring replaceable-asset integration contracts here (path, dimensions, color/transparency, coordinate system and anchors). For NETWORK terrain artwork, see the [NETWORK reconstruction and further development](COMMUNICATIONS_SYSTEM.md#network--reconstruction-and-further-development). The installed `network_terrain.svg` is the owner's unmodified v07 panorama (2880 × 450, white/translucent relief, hidden design guides); `network_station.svg` is a separate provisional rear-view monochrome icon (128 × 96, ground anchor 64,67 and communications anchor 86.36,36.43; rear-view interpretation of the MAIN station's raised wings, central repository and roof equipment). Replace either independently while preserving its declared dimensions and anchors. Live topology and palette tint are code-owned. A separate asset specification is justified only by a lasting need. Asset workshops can iterate on standalone files without modifying game code. Replace the production file only when the owner approves it; retain the same contract for a drop-in replacement. If dimensions, anchors or integration requirements need to change, coordinate that change with development. The game owns live text, state-dependent colors, connections, progress and other instrumentation; do not bake these into static artwork.

Warehouse storage, fixed dock and handler vehicle assets are separate white/alpha technical illustrations in `the-bunker-game/assets/illustrations/`. Replaceable SVG extents, logical slot/park/entrance and vehicle anchor contracts are recorded in [LOGISTICS_SYSTEM.md](LOGISTICS_SYSTEM.md#warehouse-implementation-boundary-and-verification). The dock and handler use matching orthographic plan views; only the instrument draws live stock, cargo, identities, status and selection.

The DATA ARCHIVE instrument uses binder spines and compact content-specific file representations as a graphical navigation metaphor, not a physical storage simulation. Unlike the monochrome white equipment artwork contracts below, DATA interface illustrations should follow active palette roles (including fills and linework) and retain clear contrast in all supported palettes. Use editable, reusable SVG geometry; keep live identifiers, record counts, unread and selection states in presentation code. File-browser illustrations are standalone icon hit targets above separately anchored, passive title labels. Pack the icons into fixed-width cells with bounded two-line captions and genuine empty space between hit targets; do not spread them across the full panel. No rectangular plate around an unselected item. Correspondence uses an upright folded-corner text-document symbol, not an envelope. SOFTWARE uses a larger horizontal cassette/cartridge symbol with recessed label, housing details and connector inset, in a three-column browser. DATA browser and reader scrollbars are narrow square-edged palette instruments, with dark track, accent-bordered thumb and contrasting hover/pressed states; no rounded generic scrollbar styling. Hover/selection only highlights the icon area. No floating hover tooltips in DATA; keep contextual details in the visible interface. Media thumbnails retain actual content where applicable. See [DATA_SYSTEM.md](DATA_SYSTEM.md#archive-instrument) for the owning layout and interaction contract. Replaceable assets are under `the-bunker-game/assets/illustrations/data_*.svg`: `data_binder.svg` (46 × 90; full hit-slot beveled spine with a divided blank label plate and separate count plate for native live lettering) and `data_manual`, `data_message`, `data_media`, `data_directory`, `data_research` (44 × 44 source viewBox each; SVG import scale 3, 132 × 132 raster texture, displayed at 52 × 52 logical pixels and shared across items); `data_package.svg` is the independently replaceable 88 × 68 software cassette (3× import, 264 × 204 texture, displayed at 88 × 68). Transparent, neutral alpha/linework masks; the consuming native button applies active palette accent or selected contrast color. The binder itself is the entire command hit area: render the shared spine texture at slot dimensions and place vertical category lettering in the divided label plate with generous side clearance, and the record count in the lower plate, not as a separate button caption. These are interface symbols, not physical equipment assets or actual media thumbnails. Preserve the category's intrinsic dimensions/viewBox (44 × 44 for ordinary files, 88 × 68 for software), 3× import scale, transparent background and neutral white-alpha coverage for drop-in file-icon replacements. Favor clear bold integer-aligned linework at native logical size; no text or selection baked into artwork. Live text and selection remain code-owned.

### Standalone SVG illustration workshops

Use this workflow for replaceable monochrome technical illustrations. The owning asset contract remains authoritative; see also [AGENTS.md](AGENTS.md) for collaboration and honest delivery.

**Brief and baseline**

- Read [DESIGN_PRINCIPLES.md](DESIGN_PRINCIPLES.md), [SETTING_BRIEF.md](SETTING_BRIEF.md), relevant visual reference images, the owning system document and the consuming instrument. Check the current head of any relevant implementation PR for newer contracts. Identify the production path, coordinate space, actual aspect-fit area, palette treatment and required semantic geometry; distinguish recommendations from requirements. Inspect the reference images themselves where accessible; disclose unavailable sources rather than claiming to have studied them.
- Define what the illustration must communicate before choosing its form or projection. Study related accepted artwork and use real machinery references for physical construction while retaining the project's visual language. Treat initial concepts as candidates, not commitments. Explore materially different approaches when the composition or mechanism is unsettled; do not endlessly polish a weak concept.
- For revisions, recover and render the actual owner-selected editable SVG, not necessarily the latest draft. Identify the baseline and requested changes. Preserve unrelated groups, geometry and metadata; compare with the baseline to verify preservation. Do not silently substitute a redraw from a thumbnail or description. If the approved source is unavailable, obtain it before claiming a faithful refinement.

**Construction**

- Author editable SVG paths and shapes directly, with named groups for meaningful assemblies. Programmatic geometry/projection is encouraged when useful; keep the delivered SVG self-contained. Generated raster artwork, embedded images and automatic tracing are not substitutes for this workshop's vector workflow. Any departure requires agreement. Render previews from the exact delivered SVG.
- Establish mechanical purpose first: axes, supports, joints, travel, clearances and material or signal paths. Check whether each major assembly's function is recognizable from its form. Project repeated or symmetric geometry consistently and remove unintended hidden-line intersections. Avoid opaque dark masks that interfere with palette tinting. Simplify detail before sacrificing characteristic forms. Technical illustrations can abstract depth and scale without specifying actual engineering or simulated capabilities.
- Keep iteration scope explicit: explore alternative structures when asked for alternatives, refine accepted geometry when asked for refinement. Keep separate versioned workshop files with the production filename intact; do not overwrite the accepted baseline or commit intermediate artwork. Static art is not gameplay truth; named groups are editing aids, not an implied runtime API. Only include semantic geometry required or permitted by the owning contract.

**Review, delivery and integration**

- Render at inspection scale and at the smallest actual fitted footprint. Compare before/after and neighboring assets at equal scale; check silhouette, line hierarchy, padding, projection, occlusion, mechanical continuity, visual density and overlay clearance. Test representative palette tints, including light-background use where applicable. For pannable artwork inspect the full composition and representative viewport positions, not just its default crop.
- Validate XML, intrinsic dimensions, viewBox/aspect ratio, white/alpha transparency, self-contained Godot-compatible shapes and absence of external resources, embedded fonts, filters or baked live indications. Where applicable, check required metadata, bounds, polygon validity, geometry alignment, hidden guide visibility and route clearance; run existing validators. Metadata-only changes should leave visible rendering unchanged. Keep vector complexity proportional to the displayed result; avoid needless detail or new runtime dependencies.
- Deliver the actual editable SVG and an SVG-derived preview, with working file links and a textual summary of changes, preserved elements, assumptions and checks. Use comparison or guide previews where useful. Distinguish offline render checks from Godot import, integrated layout, palette, export and hardware tests. Review the complete instrument after authorized integration under the owning contract and the [implementation and review guidance](#implementation-and-review).
- Preserve approved but unintegrated sources and pending drafts separately, identifying their status for handoff. Installed production artwork is the durable baseline once approved and integrated; until then the next workshop needs the actual files from the owner, not expired links or remembered iteration numbers. Record temporary status in the relevant PR description, not a permanent iteration log. Owner approval of a visual concept is not authorization to commit it or finalize its underlying mechanics.

### Illustration lessons and working conventions

These conventions reflect accepted artwork and ongoing visual exploration, not universal projection rules or new simulation requirements.

| Asset family | Working convention |
| --- | --- |
| MAIN and COMMS | Elevated technical equipment illustrations with restrained industrial detail. Heavy bunker gates and few human-scale cues preserve the exterior's ambiguous scale. Keep dedicated and rooftop equipment consistent. For dishes, construct the radial receiver supports symmetrically in reflector geometry, align the receiver to the projected boresight, and check its attachment points. Do not orient it to the pedestal axes. |
| NETWORK | Continuous oblique terrain, straight horizon with orbital clearance, and foreground extending beyond the camera. Preserve the accepted cliffs behind Meridian, orientation and placement. Coherent ridges, valleys and contour lines should describe the same relief; a shared artistic elevation field is useful but is not simulation terrain. Use subdued cartographic marks, quiet overlay areas and separate station art. Preserve non-authoritative placement guides and the owning terrain contract. |
| LOGISTICS overview | Frontal orthographic or sectional illustrations of internal machinery rather than exterior buildings or immersive corridors. Warehouse: repeated rack modules, supported cassettes, mechanically coherent travelling retrieval gantry and handoff hardware; an extended platform suggests retrieval in progress. Reclamation: distinct returned-material and reserve-stock intakes, enclosed plant machinery and recognizable dispatch without prescribing recipes. Service: docking and fixed workshop equipment. Match framing, relative line weights and density across the set; reduce repetitive fittings before losing the warehouse's scale or function. |
| LOGISTICS equipment | Small unit-card illustrations prioritize silhouette over fine detail. The current drone concepts share a chassis, with offset optical instrumentation for inspection and articulated manipulation equipment for repair; prefer purpose-built industrial forms over anthropomorphic robots. Material pickup should convey physical cargo handoff and remain legible in both its display contexts. These are working visual concepts, not final mechanical or capability specifications. See [the owning contract](LOGISTICS_SYSTEM.md#facility-artwork-contract). |

### Station exterior asset

- Production file: [station_exterior.svg](the-bunker-game/assets/illustrations/station_exterior.svg), Godot path `res://assets/illustrations/station_exterior.svg`.
- SVG canvas: width/height 512 × 512, viewBox `0 0 512 512`, transparent background, white (#ffffff) linework with optional varying opacity. Use self-contained paths and shapes supported by Godot's SVG importer; avoid embedded fonts, external references and filter-dependent effects.
- Isometric above-ground installation symbol, not an approved physical floor plan. Keep all art within the canvas with padding; reserve the area above the roof for the communications route. The antenna terminal must meet the exact point **(208, 64)** in SVG coordinates (40.625%, 12.5% from top left). Keep the route extending rightward from this point clear of artwork, within the asset at y=64; the terminal mark itself is drawn by the game.
- No labels, background grid, connection paths, colored status or fault symbols in the asset. The game tints the illustration with the active palette's bright-text role. In the overview, a shared virtual canvas places the illustration and its separately drawn communications overlay using the same scale and origin.
- Verify a replacement by opening it in Godot and checking the anchor, palette tint, legibility and bounds at the base 1024 × 600 layout. No code change is needed when the contract is preserved.

### Communications equipment assets — v1 integration contract

Production directory: `the-bunker-game/assets/illustrations/` (Godot: `res://assets/illustrations/`). Use the following four replaceable SVGs; the paired terminals/racks share artwork, not state.

| File | Instances | Required semantic geometry |
| --- | --- | --- |
| `comms_satellite.svg` | SAT-01/02 | data_port, rf_origin, rf_axis, ice_region, drive_region |
| `comms_hf.svg` | HF-01 | data_port, rf_origin |
| `comms_vhf.svg` | VHF-01 | rf_origin |
| `comms_processor.svg` | NET-01/02 | data_port |

- Use a transparent canvas, white monochrome linework, consistent elevated technical perspective and self-contained SVG paths/shapes. Prefer a 512 × 512 canvas with `viewBox="0 0 512 512"`; other positive dimensions/aspect ratios are permitted if declared explicitly, with a zero-origin viewBox and matching intrinsic aspect ratio. Keep artwork legible at its intended small display size. Do not bake in equipment IDs, status, color, connections, ice, RF cones, controls or telemetry.
- Embed exactly one SVG `<metadata id="meridian-comms">` element as a direct child of the root SVG. Its text content is UTF-8 JSON (ordinary XML-escaped text or CDATA). This is the authoritative semantic geometry; do not maintain a separately authored coordinate file. Artwork editors must preserve it when saving.
- Schema v1: top-level `version` (integer 1), `kind` (one of satellite, hf, vhf, processor), `anchors` (object mapping names to points), `regions` (object mapping names to polygon arrays). Both objects are present, even if empty. Points are finite numeric `[x, y]` pairs in root viewBox units, x right, y down. All coordinates are within the viewBox, inclusive. Flatten any editor group transforms when recording coordinates. Polygons contain at least three vertices, all distinct, nonzero area and no self-intersections; closure is implicit. Multiple regions may be added in a later schema if needed.
- `data_port`: logical connection endpoint on/near the equipment edge, preferably bottom on terminals and top on racks; does not represent a physical cable. `rf_origin`: projected radiating origin. `rf_axis`: a second point defining the direction from rf_origin, not a vector; it must differ from rf_origin. Required for directional satellite dishes, optional for HF/VHF when a meaningful projected direction exists. RF graphics for other antennas need not be cones.
- `ice_region`: polygon approximating the dish surface for scalar icing visualization, not a spatial sensor map. `drive_region`: polygon around the mechanical drive for observed interlock/fault indication. Optional `status_anchor` point locates an annotation; optional `selection_region` polygon provides a tighter equipment-body hit area. If absent, the instrument uses its layout-defined annotation position or the fitted artwork rectangle for body selection. Controls remain separate layout hit regions. No artwork metadata defines commands, state, severity, timings or hidden simulation conditions.

Illustrative satellite metadata (coordinates are examples, not required anchor locations):

```xml
<metadata id="meridian-comms"><![CDATA[
{
  "version": 1,
  "kind": "satellite",
  "anchors": {
    "data_port": [256, 464],
    "rf_origin": [310, 148],
    "rf_axis": [390, 72],
    "status_anchor": [420, 320]
  },
  "regions": {
    "ice_region": [[98,132],[218,103],[341,196],[280,273],[140,240]],
    "drive_region": [[210,280],[290,280],[290,380],[210,380]]
  }
}
]]></metadata>
```

The four installed 256 × 256 SVGs use this format. Run `python3 tools/generate_comms_geometry.py` after any geometry change and commit the generated `the-bunker-game/ui/comms_asset_geometry.gd` with the artwork. The SVG remains authoritative. The `--check` option verifies agreement without writing and runs in the manual smoke-test workflow. The generated script avoids relying on raw SVG source availability in exported games. Windows and ARM64 export verification remains pending. The validator names the asset when it rejects malformed metadata or missing required roles. Unknown optional roles may be ignored. Apply the exact same viewBox-to-destination transform (including aspect-fit offsets) to artwork, anchors, polygons and artwork hit regions. Load the shared generated geometry once and cache transformed regions/paths for stable artwork instances; invalidate or recompute derived geometry if its transform changes. Track Godot import metadata in version control and keep the local cache out of Git.

The instrument owns all live effects and their observation gating. Missing telemetry must not reveal hidden ice or faults. Fixed-art RF direction is symbolic. Articulated geometry is outside v1. Verify metadata alignment, replacement behavior, palette tint and readability at 1024 × 600 before approving artwork. See COMMUNICATIONS_SYSTEM.md.

### Logistics facility artwork

The replaceable facility, inspection/repair drone and material pickup illustrations, aspect fitting, palette tint and connection ownership are specified in [LOGISTICS_SYSTEM.md](LOGISTICS_SYSTEM.md#facility-artwork-contract). These panel-level assets require no embedded anchor metadata. Keep SVG source and import metadata under version control; verify replacements in the game at its base display size.

### Remote-node visual identity

The common remote-node instrument should retain Meridian's legible operating-system framing, palette, stable command placement and readable observation/command feedback. Within that shared structure, use distinct known node-class and organization iconography, header markings and restrained visual accents; satellite instruments may have a different character from terrestrial installations, with military satellites especially distinctive when their affiliation is known. Do not imply unknown affiliation, capabilities or successful access through decoration. No organization branding, specific symbols or full alternate themes are finalized. Keep variation proportional and avoid separate expensive rendering paths.

The right-docked layout retains a narrow read-only live NETWORK map strip to the left of the local remote terminal. The communication model and navigation contracts are defined in [COMMUNICATIONS_SYSTEM.md](COMMUNICATIONS_SYSTEM.md#unified-remote-node-interaction) and [MFD_INTERFACE.md](MFD_INTERFACE.md#remote-node-instrument). The terminal uses a compact class-insignia/identity/connectivity header, separate route metrics and path text, reduced-width service register with local cache counts, dominant contextual service workspace with selected document metadata, and compact passive console/exchange log below. Preserve map framing and palette; no underlying construction controls compete with terminal commands. Make offline state prominent without disabling local navigation or obscuring previously received information. Show actual acquisition phases, bytes/progress when known and meaningful transitions; no decorative loading delays, fabricated traffic or shell interaction. Console entries are bounded, relevant node-specific observations and command events, not per-tick messages. Node ID, map-consistent relay/weather glyphs, and distinct LEO/HEO iconography provide the first differentiating header; four explicitly draft organization insignias are used for visual iteration: Regional Relay Service (RRS), Polar Meteorological Office (PMO), Orbital Network Authority (ONA), and Strategic Comms Directorate (SCD). These are class-based noncanonical placeholders, not actual known affiliations or evidence of military status. Replace with authored known identity metadata in a later worldbuilding pass. Service-specific icons, latest-interval TX/RX byte annunciators, received equipment tiles, and a compact/expanded scrollable exchange log are implemented. The expanded view temporarily replaces the service workspace instead of squeezing it at base resolution. Exact proportions, labels and contextual keys are iterative; verify legibility at 1024 × 600 and across established palettes. See [COMMUNICATIONS_SYSTEM.md](COMMUNICATIONS_SYSTEM.md#unified-remote-node-interaction).

## Implementation and review

Apply the direction incrementally to shared themes, typography, instrumentation and individual pages. Favor reusable visual components when they solve actual recurring needs, without imposing a speculative universal UI framework. Keep rendering and interface behavior separate from simulation ownership as described in [ARCHITECTURE.md](ARCHITECTURE.md).

For significant visual changes, review an actual rendered page at the 1024 × 600 base layout as well as the other supported resolutions, with all palettes and relevant input methods. Check legibility, contrast, clipping, focus, MFD clearance and the accuracy of displayed information. Compare against the relevant reference images, and distinguish desktop inspection from actual cyberdeck hardware validation. Follow [TECHNICAL_BASELINE.md](TECHNICAL_BASELINE.md) for performance trade-offs.

Avoid glossy holographic HUDs, rounded consumer-app styling, excessive ornamental grunge, decorative diagrams with no purpose, undisciplined color, and overtly militarized or authoritarian visual clichés. Keep the station's identity scientific, robust and understated. Visual refinement should support gameplay and proceed alongside it, not postpone system development until the interface is perfect.

Reclamation's replaceable RCL-01 placeholder is `the-bunker-game/assets/illustrations/reclamation_reclaimator.svg` (164 × 92 viewBox, 656 × 368 raster import, white linework on transparent background). The live instrument owns palette tint, captions, progress, selection, and process traces; artwork carries no telemetry or controls.
