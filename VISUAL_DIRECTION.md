# Visual direction

## Intent and authority

This is the working guide to the game's interface and graphic language. It complements [DESIGN_PRINCIPLES.md](DESIGN_PRINCIPLES.md), [SETTING_BRIEF.md](SETTING_BRIEF.md) and the hardware contract in [MFD_INTERFACE.md](MFD_INTERFACE.md). It records shared visual guidance and implemented artwork integration contracts; it is not a finalized art specification. Instrument-specific behavior belongs to the system documents. The owner selected the [COMMS overview](COMMUNICATIONS_SYSTEM.md#comms-tactile-instrumentation) as the first production pilot. Its iteratively accepted component language is the working reference for future instrument modernization (below). This is approval of the visual convention, not a blanket authorization to migrate every instrument or a claim that final cross-palette/hardware verification is complete.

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

Use the accepted COMMS production treatments as the working visual baseline when modernizing other instruments. The objective is a coherent, physically grounded technical workstation, not a universal dashboard template. An instrument's function, existing composition, observation and input contracts govern its adaptation. No blanket production migration is authorized; adopt components in the scope of the requested instrument work.

Run [visual_workshop.tscn](the-bunker-game/workshops/visual_workshop.tscn) standalone (F6 in the editor). COMPONENTS contains the shared compact production specimens; MFD + PANELS and REGISTERS retain reference and comparison specimens; MOTION holds the approved COMP ACT footer specimen and unselected motion studies; SHELL holds the single approved B2.1 reference assembly. Inspect the live [COMMS overview](the-bunker-game/ui/communications_overview.gd) as well as the workshop: isolated attractive components can become noisy when repeated at production density. The workshop uses synthetic data and does not issue station commands. Unselected alternatives are not approved designs.

### Visual hierarchy and physical roles

| Element | Working convention |
| --- | --- |
| Printed information | Conventional technical lettering, subdued labels/units and readable values. Permanent equipment class designations may use a small printed badge and quiet rule; not a button. |
| Electronic numeric instrument | Dedicated recessed window with seven-segment numerals; stable housing, external printed legends and restrained local illumination. |
| Contextual register | Conventional lettering throughout, including numbers. Use spacing, alignment and semantic ink roles rather than framing every field. |
| Command | Mounted tactile cap with press depression; enabled/disabled/hover/focus distinguish interaction availability, not equipment health. |
| Observation | Annunciator lens, bracketed state, local marker or progress indication appropriate to the information; never an invented reading. |
| Selection | Narrow accent stripe, outline or existing graphical selection highlight. Selection must not compete with fault indications or be mistaken for an alarm. |

The lesson from COMMS is restraint: not every value is an electronic display, not every status is a lamp and not every group needs another frame. Assess repeated components together, at the smallest supported view. Preserve meaningful empty space, common geometry and alignment across states rather than adding decorative filler or reflowing a whole register for a short record.

### Numerical displays: when to use seven-segment digits

Choose typography by the physical role of the field, **not** by whether the number is dynamic, important, measured or a counter. Seven-segment digits are reserved for dedicated electronic instrument windows with a contrasting recessed backplate/housing. Ordinary inline/contextual values use the conventional technical font, even if they change frequently. A number should not acquire a frame merely to justify segmented lettering.

| Use seven-segment numerals | Use conventional numerals |
| --- | --- |
| Dedicated power, voltage, temperature, pressure, capacity or other measurement windows, when a dedicated display serves the instrument | The same measurements embedded in a detail register, table, diagnostic record, plot label or summary sentence |
| Dedicated timers/countdowns and setpoints with an installed window | Inline timers, percentages, counts, transfer amounts and timestamps |
| Both terms of an installed delivered/requested or quantity/capacity pair, including a static denominator | Equipment/asset identifiers, versions, key hints, command captions, headings, statuses, units and ordinary records |
| COMMS: SAT heater, NET/VHF DEL/REQ, header AOS/LOS countdowns, DEL/DEMAND and UNSERVED | COMMS: EQUIPMENT/LINK/PROCESSING/EXCHANGES counts, selected and deselected registers, ACTIVITY count and byte quantities |

These examples guide new instruments; they are not instructions to add a voltage/temperature/etc. readout without an established measurement or to frame every header metric. Keep labels, identifiers and units conventional outside the numeric housing. Use explicit semantic field declarations rather than scanning text and replacing every digit. Use conventional dashes for unavailable readings; known zero is a live measurement and normally remains illuminated. Distinguish genuine inactive/unavailable, nominal and warning roles; do not make normal zero look like a dead display. Prefer conventional lettering if a dedicated segmented field cannot be made readable at the supported scale.

**Recessed housing/backplate.** Use one shared housing per related measurement group (e.g. stacked DEL/REQ or a single delivered/requested pair), not a border around each value. The thin outer edge, contrasting inset face, subdued inner shadow and restrained lower lip should suggest an installed display rather than a raised button. Reserve printed legend space independently of numeric layout; keep the window fixed as values, mode captions or identifiers change. Center the widest stacked numeric block and right-align its rows within that block at a common size/fit. Center digits vertically against their fitted height with a slight optical upward bias; align external legends to the same baseline. Check that the digits and halo clear the lower lip and other edges. Do not copy dimensions blindly: the COMMS 18-unit single-line heater/header housing and paired supply allocations are compact reference specimens.

**Digit geometry and light.** Preserve crisp, pixel-consistent strokes before attempting stylization. The accepted compact mask uses equal left/right strokes, continuous horizontal joins and a full-height narrow 1 with a stable cell/advance. Individually rasterized thin bars and decorative segment gaps produced inconsistent 0s, clipped-looking 2s and undersized 1s at 1024 × 600. Restore segmented character optically, not by returning to that geometry. Use the existing ghost segments (15% alpha in the installed compact mask), palette/role-specific lit tint and restrained cached one-physical-pixel halo beneath the unchanged opaque core. Decimal points/separators keep their crisp coloring without a separate halo. Unknown/muted values retain their appropriate non-emissive treatment. No scene bloom, per-frame bitmap generation or arbitrary new effect layer. The accepted values live in the shared painter; use them rather than tuning a different set of constants for every page.

### Tactile commands and visual noise

Use sharp rectangular mounted caps, a restrained bevel/recess and actual depression on press. Full-size reference heights are 44/56 logical units (without/with lamp); the COMMS compact profile covers dense 17–28-unit controls. Use the compact profile for banks of small adjacent commands rather than shrinking the full-size bezel. Repeated bright outer/recess/inner outlines dominated the equipment: the accepted compact painter removes the extra inner outline, reduces mounting/recess contrast and softens highlights while retaining visible press/hover/focus states. Disabled caps have quieter faces and rims and readable muted legends. Do not make them disappear, alter the hit region, or dim a selected mode's observed lamp merely because its no-op command is disabled.

Latching/mode controls use a dedicated lamp gutter; the lamp reports supplied equipment/configuration state, not the success of a click. Keep observed state, selection, availability, accepted command and actual completion independent. Reuse native controls and the owning validated press/release dispatcher, including input identity and cancellation. Specialized routing sockets, preview/paging controls and artwork hit regions need not become generic caps.

**MFD:** retain the hardware-aligned slot geometry in [MFD_INTERFACE.md](MFD_INTERFACE.md). Horizontal keys use the mounted cartridge, inset upper-right indicator (or contextual detail), no lower light rail and a single centered vertical light at each end for subsystem selection. Side keys use a shallow flush cap with mounting shoulders and a recessed longitudinal light channel. Do not copy the full-size bezel into the narrow rail. The shared shell uses the accepted horizontal and side-key renderer on all screens; this adoption is independent of individual instrument modernization.

### Annunciators, progress and equipment status

- **Annunciators:** individual shallow recessed lenses in a common housing, one restrained highlight, centered legends with symmetric marker clearance. Confirmed conditions use selective backlighting with contrasting text and an explicit marker (! in COMMS); stale evidence uses an unlit caution outline/legend and ? rather than confirmed illumination. Unlit functional lenses remain readable, not proof of health. Reserved lenses are quieter and permanently unlit/unbound. Give the explanatory key its own full-height strip. COMMS uses 73 × 18-unit lenses, two-unit row gaps and a 13-unit footer; these are reference dimensions, not a required grid for every system. The workshop lamp test is synthetic, not a live control.
- **Progress and meters:** retain selected segmented capacity, digital and bipolar transfer geometry from COMPONENTS. Use `draw_progress` for actual completion, not the rounded capacity painter: common rim, separated lit/unlit cells, no individual bright cell outlines. Count completed fractions conservatively; the last cell illuminates only at actual completion. Known zero has an unlit track; missing totals or waiting/non-progress phases have no track. Do not invent progress to fill a panel. COMMS references are six/eight cells for antenna/NET POST and 24 for byte progress; adapt count to available geometry and workload, not by copying these counts universally.
- **Equipment faceplates:** printed identity, bracketed conventional-font observed state with trailing rectangular marker, and separate configuration/ownership context. Prefer compact fixed state wells with centered legends and balanced marker clearance in wide plates, and a single flat plate with a quiet identity separator in narrow plates. The nested NET state box was visually messy beside its recessed numeric display; removing it improved hierarchy. Use a narrow selection stripe/perimeter instead of flooding the entire plate with accent color. Preserve native button captions and geometry, and render any appearance-only child without intercepting input.
- **Local indications and registers:** small unframed semantic markers can distinguish local observed conditions without another housing. Use terse but unambiguous nomenclature (COMMS ICE LK/ICE LK? is an interlock, not tracking lock). Keep dense secondary records legible; distinguish printed keys/units, identifiers, actual values, state and context through ink roles. Do not add a status marker or lamp that implies unobserved state. Retain fixed register allocations across equipment selections.
- **Schematics and traffic:** keep meaningful empty space, configured vs reserved vs actual activity distinct, and arrow shapes consistent with the key. Follow the actual path direction, including orthogonal bends; do not add junction dots or decorative traces implying nonexistent connectivity. Use each subsystem's own topology and observation semantics.

General frame redesigns, additional gauge types, segmented mode-selector alternatives, animations and transitions remain separate iterative work.

### Shared implementation and adoption workflow

Use the existing [ui/instrumentation](the-bunker-game/ui/instrumentation/) library, not duplicated painter code or production imports of workshop scenes.

| Reference | Use |
| --- | --- |
| `instrument_button.gd`, `compact_instrument_button.gd` | Full-size validated CommandButton or appearance-only native Button for an existing validated dispatcher. |
| `instrument_draw.gd` | Cap/lens profiles, recessed backplate, faceplate, equipment designation, local marker, route arrow, capacity/bipolar and completion painters. |
| `instrument_typography.gd` | `layout_fields` / `layout_field_lines` for explicit conventional/status/numeric fields, `layout_recessed_display` / `draw_recessed_display` for installed numeric windows, `draw_prepared_readout` for retained replay. Use conventional text runs for inline numerical values. |
| `instrument_softkey.gd` | Shared production and workshop MFD renderer, with existing command binding behavior. |
| [COMMS overview](the-bunker-game/ui/communications_overview.gd), [workshop](the-bunker-game/workshops/visual_workshop.gd), [instrumentation checks](the-bunker-game/tests/instrumentation_checks.gd) | Actual compact production composition, matching synthetic specimens, geometry/semantic and retention assertions. |

For a requested modernization:

1. Inspect the current instrument, authoritative subsystem specification, MFD input contract, visual references and production COMMS/workshop components. Identify which fields are printed information, dedicated measurements, command controls and observed states. Do not copy COMMS composition wholesale or add arbitrary telemetry.
2. Selectively adopt the shared components within existing functional/retained-rendering boundaries. Plan readability and density at 1024 × 600 first; keep equipment artwork, native hit regions, command binding, available observations and layout semantics coherent.
3. Render a dense representative section and then the whole page. Include repeated 0/1/2/8, long/short values, stacked pairs, zero/unavailable/warning, disabled/selected/pressed controls, and confirmed/stale/reserved indicators as applicable. Compare the live instrument and matching workshop specimen. Keep the workshop on the same painters and representative dimensions; use synthetic data only.
4. Verify all four palettes (including Avionics White), larger supported resolutions, interaction, resize/navigation and representative idle/active/accelerated workloads as material. Follow the [rendering guide](docs/engineering/RENDERING_GUIDE.md#shared-instrumentation-replay) and [technical baseline](TECHNICAL_BASELINE.md#graphical-performance-comparisons). Headless geometry and semantic tests do not certify rendered fit or FPS. Record accepted choices in the owning documents, remaining verification in the PR; do not claim a station-wide rollout or performance improvement merely from COMMS acceptance.

The owner accepted the COMMS visual iteration, including the final local legends/routing pass, in PR #83. Its shared visual conventions are the reference for future work; the complete proportional regression and target-hardware comparison remain separate from visual acceptance. Full-size reference designs are retained.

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

A compact, non-interactive serial-word indicator (R2 with the refined B housing) is the owner-approved visual baseline. Its in-chat design is accepted in PR #85; PR #86 adopts the same artwork at the left of the cleaned footer between alerts and bottom softkeys. Integrated graphical and performance acceptance remain outstanding. The 66 px lower bar and centered TIME/FPS group remain independent of its measured width.

Use the selected B housing with the permanent conventional-font legend `COMP ACT` and nine evenly spaced rectangular bit cells in a single shallow recessed rectangular instrument. Use a dark inset, restrained lower-edge highlight and a thin divider between legend and bit register; do not make it look like a clickable cap. Keep the 16 logical px height, 8 px cell height, nominal 7 px cell width at 9 px pitch and palette accent for lit bits with subdued panel fill for unlit bits. No individual bright outlines, trails, reel icons, apparent progress scale or alarm colors. Set the legend at x=5 with 10 px technical lettering; measure its actual rendered advance, then place the divider 3 px after the measured text end and the register another 3 px later, with 3 px right housing margin. The compact production and workshop footer housing matches the actual MAIN key width; adjust horizontal cell pitch and width to fit, rather than scaling the text or height. The standalone enlarged specimen retains nominal geometry. This avoids a fixed empty gap after ACT across font fallbacks; the measured legend retains its clearance even when the shared layout changes. The indicator represents supervisory execution, not actual traffic, storage I/O, CPU load or random equipment telemetry. Its synthetic serial pattern deliberately resembles digital logic.

Use the selected fixed circular sequence of 128 bits (45 lit bits), shown below in 16-bit groups for readability. Concatenate the lines without spaces; at phase `p`, cell `i` (numbered from left to right) displays bit `posmod(i - p, 128)` for `i = 0..8`. Advance the phase by one to scroll **left to right**: each bit moves one cell right, a new bit enters at the left, and the rightmost bit leaves the visible window. Wrap seamlessly. Unequal groups of one to three lit bits and one to five dark bits give an irregular appearance without a random generator or changing duty cycle between loops.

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

The initial production and workshop default is 350 ms per step (44.8 s per complete loop during continuous advancement); evaluate at actual footer size and across all palettes before finalizing cadence and fit. The selected COMP ACT legend and B housing supersede SHIFT and the unframed specimen. The [MOTION study](the-bunker-game/workshops/motion_study.gd) retains R2 as its default footer preview alongside four unselected comparisons, using one visibility-gated synthetic timer. Both R2 specimens and the live shell instantiate the same [execution indicator](the-bunker-game/ui/instrumentation/execution_indicator.gd); production never imports the workshop.

The live controller samples the existing accepted fractional session clock at 350 ms intervals, advancing at most one bit only when the same station has advanced since the last sample. This is supervisory execution atmosphere, not measured CPU work or completed model steps at subsecond precision. At 1× and 5× the visible cadence is bounded equally. CONFIG, external frozen-case pause and hidden shell stop the timer immediately; no phase reset or replay on resume. A clock/source replacement rebaselines without advancement. If physics processing is disabled without CONFIG pause, the bounded timer can sample but unchanged clock means no motion. No per-frame script processing, added simulation steps, telemetry graph queries or readings publications. The static housing and legend retain their own draw commands; the nine-bit child redraws only when its visible mask changes or its palette/geometry changes. Both ignore pointer input. No shaders, textures, SubViewport or shell-wide invalidation. The separate static housing is eligible for the later offline-baking pilot; the bit pattern remains live. Verify the supported resolutions/palettes, pause/resume, accelerated time, navigation, and target-hardware steady cost under the [MFD interface contract](MFD_INTERFACE.md) and [rendering engineering guide](docs/engineering/RENDERING_GUIDE.md). No performance claim until measured.

### Shared console fascia — approved B2.1 production direction

The persistent alert strip, middle status row and MFD bank read as one computer-mounted assembly. The owner approved the centered B2.1 subdued plate and its toned-down recessed display framing for production; R1/R2 and earlier B2.2/B2.3 alternatives are superseded. Use the existing palette panel blended 45% toward panel_alt, one clear upper highlight, and no enclosing border below or around the key bank. The actual display edge terminates the assembly. Preserve the 108 px alert/footer envelope, workspace reserve, physical slot alignment and right rail. The 38 px alert assembly is centered in the 44 px space above the middle recess (3 px clearance on each side). Move the inspection and command hit regions with their artwork.

The alert display uses a subdued two-pixel lip, background inset, restrained top shadow and thin lower-edge highlight, with no added outline. End it 3 px before the actual reflowed ALERTS register hit region; both ALERTS and MAINTENANCE MODE mount directly on the plate. Preserve alert severity shapes, stale and overflow semantics, individual inspection and register access. Use the approved compact tactile caps: ALERTS is momentary with no latched lamp; maintenance retains narrow striped shoulders and a centered 28 × 3 px recessed lamp tied only to available and engaged mode, never pointer feedback. See [maintenance interface](MAINTENANCE_INTERFACE.md).

The separate shallow middle display starts 5 px after the MAIN-width nine-cell COMP ACT housing and extends to the right margin (18 px outer height around the 16 px status row, one-pixel lip and lower highlight). Preserve centered TIME/FPS, optional FPS, actual right-hand notices (4 px inset), and the installed guarded TIME command. The selected 5× rate uses a restrained steady active-face tint and brighter rim in the current palette (also when CONFIG has selected 5× while paused); normal 1× is neutral. Disabled and actual press treatments remain independent. No flashing or warning colors. FPS uses the muted text role as a subordinate, out-of-universe diagnostic. The left edge of the status recess hosts a borderless 10 px technical-font station clock readout, inset 4 px from the recess edge. Clicking toggles `HH:MM:SS` and `HH:MM:SS  YYYY-MM-DD`, using the actual station timestamp shown on MAIN. Keep its format session-local and independent of simulation speed. Both widths remain within the left spacer without moving TIME/FPS or changing fascia/key geometry; narrow unsupported layouts may omit it instead of overlapping. Unlike TIME, the clock has no separate cap, border or background in any state; it reads as lettering on the shared display strip. Preserve its native command hit region and margins, with text-color-only hover/press feedback. Use the same clock control in SHELL with a fixed synthetic timestamp. Do not restore retired headings, CMDS, MODE or contextual bottom assignments. The common housing must be mouse-transparent. Retain the plate and middle recess independently of activity cells, alert content and interactive control redraws; alert recess geometry follows actual alert reflow. No new animation or simulation publication.

The approved artwork is now shared by the single [SHELL reference](the-bunker-game/workshops/shell_study.gd) and production-capable painters: [console fascia](the-bunker-game/ui/instrumentation/console_fascia.gd), [alert bar](the-bunker-game/ui/instrumentation/instrument_alert_bar.gd), [maintenance toggle](the-bunker-game/ui/instrumentation/instrument_maintenance_toggle.gd) and existing execution indicator/softkeys. The SHELL specimen uses synthetic fixtures; the live shell now instantiates the same approved alert and maintenance subclasses and paints the shared plate and status recess on an independent mouse-transparent backing. The actual footer row and COMP ACT extents determine the status recess and centered alert position; nominal geometry is retained, with height allowance for taller font metrics rather than squeezing the key bank. The existing dispatch and layout contracts remain authoritative. Native graphical fit, all palettes, interaction, and target performance remain acceptance checks before claiming production acceptance. The accepted procedural revision, not an earlier comparison, is the reference for the separately agreed offline-baking pilot.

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
