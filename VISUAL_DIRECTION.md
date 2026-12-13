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

Run [visual_workshop.tscn](the-bunker-game/workshops/visual_workshop.tscn) standalone (F6 in the editor). COMPONENTS contains the shared compact production specimens; MFD + PANELS and REGISTERS retain reference and comparison specimens; MOTION holds the approved COMP ACT footer specimen and unselected motion studies; SHELL holds the single approved B2.1 reference assembly; DATA contains the approved ARCHIVE visual reference shared with the production instrument (see [DATA_SYSTEM.md](DATA_SYSTEM.md#composition-and-visual-treatment)). Inspect the live [COMMS overview](the-bunker-game/ui/communications_overview.gd) as well as the workshop: isolated attractive components can become noisy when repeated at production density. The workshop uses synthetic data and does not issue station commands. Unselected alternatives are not approved designs.

### Visual hierarchy and physical roles

| Element | Working convention |
| --- | --- |
| Printed information | Conventional technical lettering, subdued labels/units and readable values. Print equipment class directly on its fascia when space and hierarchy suffice; a separate badge is optional, not a button. |
| Electronic numeric instrument | Dedicated recessed window with seven-segment numerals; stable housing, external printed legends and restrained local illumination. |
| Electronic graphic or text screen | One recessed face for a coherent mimic, plot, or electronic register; conventional text and contextual numbers. Its fascia carries printed legends and tactile controls. |
| Contextual register | Conventional lettering throughout, including numbers. Use spacing, alignment and semantic ink roles rather than framing every field. A register may occupy a screen or be printed directly on a panel, according to its physical role. |
| Command | Mounted tactile cap with press depression; enabled/disabled/hover/focus distinguish interaction availability, not equipment health. |
| Observation | Annunciator lens, bracketed state, local marker or progress indication appropriate to the information; never an invented reading. |
| Selection | Narrow accent stripe, outline or existing graphical selection highlight. Selection must not compete with fault indications or be mistaken for an alarm. |

The lesson from COMMS is restraint: not every value is an electronic display, not every status is a lamp and not every group needs another frame. Assess repeated components together, at the smallest supported view. Preserve meaningful empty space, common geometry and alignment across states rather than adding decorative filler or reflowing a whole register for a short record.

### Operator-oriented instrumentation

Draw functional organization from industrial control panels and aerospace instruments, adapted to the game's actual abstractions and lone-operator workflow. Preserve the cassette-futurist physical language; do not copy modern consumer dashboards or introduce real-world procedures, telemetry or state solely for authenticity. The existing [design principles](DESIGN_PRINCIPLES.md) govern the scope.

- Group controls with the observed conditions and equipment they affect. Distinguish routine operation, configuration, physical hardware controls and diagnostic investigation. Consistent verbs, stable locations and familiar equipment identifiers reduce the need to remember command prerequisites.
- Make the operator's current situation legible before asking for action. Distinguish equipment readiness, physical conditions, configured intent, active allocation/session, observed traffic and completed or historical records. A short local condition bank can express related states; do not imply a strictly sequential process where the model supports independent conditions. Unknown/stale information is not a negative measurement; inactive operating states are not alarms.
- Keep command captions identifiable when inhibited, with a nearby readable reason. Separate the selected or latched state from the available action. Distinguish accepted command, actual progress, confirmed completion and interruption/failure using authoritative observations. An acknowledged command is not necessarily a completed operation.
- Keep actionable and current information prominent, secondary readings compact and detailed records accessible in deeper instruments. Avoid repeated diagnostic grids where local conditions or a concise register better convey the problem. Preserve stable geometry, independent condition/activity visibility and direct pointer access; use physical softkeys as complementary shortcuts.
- Reuse the established tactile caps, recessed display windows, conventional contextual lettering, lamps and progress styles. Judge legibility and information hierarchy at 1024 × 600 before adding decoration. These are working visual/interaction conventions, not a requirement to use identical layouts or new shared widgets on every page.

Design reference reading: [NASA crew interfaces](https://www.nasa.gov/reference/10-0-crew-interfaces-vol-2/) and [Nielsen Norman Group, usability heuristics for complex applications](https://www.nngroup.com/articles/usability-heuristics-complex-applications/). The [COMMS overview](COMMUNICATIONS_SYSTEM.md#comms-overview-layout), refined [SAT CTRL](COMMUNICATIONS_SYSTEM.md#sat-ctrl) and shared [HF/VHF control instrument](COMMUNICATIONS_SYSTEM.md#hf-link) are accepted production visual references. [SAT DATA](COMMUNICATIONS_SYSTEM.md#sat-data) and [CATALOGUE](COMMUNICATIONS_SYSTEM.md#catalogue) retain their detailed workflows in matching faces. Use these live instruments to adapt the convention to the actual operational context, not as a universal composition or permission to change other instruments. The [operator instrument direction](COMMUNICATIONS_SYSTEM.md#operator-instrument-direction) owns scope and remaining acceptance.

### Recessed screens and integrated fascias

**Working visual baseline: the owner-accepted COMMS overview.** The alert and clock recesses in the B2.1 shared console inspired this profile. Use it as a reference when modernizing other instruments, not as authorization to change every existing screen or rebake the shell.

![Annotated deep and shallow recessed-screen profiles, showing the common fascia, top shadow, left wall and lower highlight](docs/visual/recessed-screen-reference.svg)

*Illustrative vector reference, enlarged from the installed logical geometry in Amber; not a captured game frame or a runtime asset. The live COMMS overview is the reference for density and palette behavior.*

**Composition.** The fascia is the physical plate; the screen is a contrasting electronic face inset into it. Give the assembly one outer boundary, with enough uninterrupted plate surface for printed identifiers, native command caps and any local condition bank. Controls should look mounted on the plate, not enclosed in another generic frame. Center legends optically within the visible cap face, accounting for its bevel and actual depression rather than the whole hit rectangle; the shallow COMMS NETWORK / ACTIVITY cap uses a local one-unit downward correction to its uppercase caption. Do not frame every label, add nested bright rectangles, or put a new border around a group already separated by its spacing. Related electronic registers may share one screen with a quiet internal dividing rule (COMMS TX/RX and DOWNLOADS). Preserve genuinely distinct physical or operational regions. Keep the outer fascia edge continuous where recess paint meets it; paint that boundary last if needed.

**Reference geometry and paint order** (logical units, not fixed physical pixels):

| Feature | Deep equipment/graphic screen | Shallow status/measurement screen |
| --- | --- | --- |
| Fascia and outer lip | Shared, slightly brighter panel ink | Same fascia ink |
| Screen face | Palette background, inset 2 units | Palette background, inset 1 unit |
| Upper shadow | Thin line at inset top, background darkened 35% | Omit |
| Shaded left wall | 3 units wide: from outer x + 1 to x + 4 | 1.5 units wide: from outer x + 0.5 to x + 2 |
| Wall height | Start 1 unit below outer top; end at inset bottom | Same |
| Lower edge | Single restrained border-bright highlight at inset bottom | Same |

Paint plate/lip, screen face, upper shadow where applicable, shaded left wall and lower highlight in that order. Then paint actual contents; maintain clearance for lettering, art, graph lines, digit halos and hit regions. The left wall must reach the upper edge (one-unit gap in the reference), bridge the lip and slightly encroach on the screen. It is a shaded surface, not a second outline. Keep the lower highlight continuous and do not add a matching bright right wall for symmetry. Scale judiciously if the smallest supported view would otherwise lose the effect or crowd the content.

**Palette reference.** In COMMS, Terminal Amber fascia ink is `panel.lerp(panel_alt, 0.5)` (opaque, warm panel color rather than a neutral white lift). Other palettes retain `panel.lightened(0.035)`. The left wall is `panel_alt.lerp(background, 0.55)`, darkened by 12% in dark palettes and 3.5% when the mixed shade luminance exceeds 0.5 (Avionics White). The screen remains the existing palette background, including the deliberate light-palette exception. These are reference values, not new global palette roles or required universal dimensions. Keep the wall visually subordinate to live text, selection, and alarm indications. Do not brighten caps or lamp lenses simply because their plate is brighter.

**Distinguish physical roles.** A recessed screen need not use seven-segment lettering: equipment mimics, text registers and plots are valid screens. Use segmented numerals only for dedicated numeric instruments as described below. An annunciator is a separate observed-state lens, not a screen or button; keep its established painter. Native commands must remain recognizably actionable: the COMMS square DATA socket uses a raised contrasting face and geometric centered cross/ring, unlike elongated read-only lenses. Center adjacent controls and lamps on their shared footer geometry and keep their meaning and hit areas stable. Keep printed faceplates flush with the surrounding fascia except for meaningful hover, press or selection feedback.

**Implementation reference and adoption boundary.** [Recessed screen painter](the-bunker-game/ui/instrumentation/recessed_screen.gd) is the accepted shared implementation used by COMMS main, SAT CTRL and the modernized HF/VHF instrument. Each instrument owns its local geometry, content, and redraws; COMMS overview retains its integrated faceplate plans and shallow readout replay. [ConsoleFascia](the-bunker-game/ui/instrumentation/console_fascia.gd) remains the original B2.1 shell painter; it does not yet include the COMMS left wall or brighter lip. Do not silently substitute one for the other. The [existing shell and baked assets](#shared-console-fascia--approved-b21-production-direction), DATA recesses and other installed instruments remain unchanged until their own scoped modernization. When adopting the new profile in another instrument, reuse this small shared painter rather than creating divergent copies, preserve native input and local retained paint ownership, and verify any affected bake identities and derived assets using the [offline baking playbook](docs/engineering/OFFLINE_BAKING_GUIDE.md). The diagram is documentation only; do not import it as game art.

**Review:** check deep and shallow examples in the actual page at 1024 × 600, all four palettes and larger target resolutions. Inspect the top-wall junction, lower lip, continuous fascia edge, content clearance, adjacent command versus lamp distinction and selected/hover/disabled/active states. Keep static construction separate from live data invalidation; headless geometry checks do not certify rendered appearance. No blanket migration or performance claim follows from acceptance of the COMMS visual baseline.

### Numerical displays: when to use seven-segment digits

Choose typography by the physical role of the field, **not** by whether the number is dynamic, important, measured or a counter. Seven-segment digits are reserved for dedicated electronic instrument windows with a contrasting recessed backplate/housing. Ordinary inline/contextual values use the conventional technical font, even if they change frequently. A number should not acquire a frame merely to justify segmented lettering.

| Use seven-segment numerals | Use conventional numerals |
| --- | --- |
| Dedicated power, voltage, temperature, pressure, capacity or other measurement windows, when a dedicated display serves the instrument | The same measurements embedded in a detail register, table, diagnostic record, plot label or summary sentence |
| Dedicated timers/countdowns and setpoints with an installed window | Inline timers, percentages, counts, transfer amounts and timestamps |
| Both terms of an installed delivered/requested or quantity/capacity pair, including a static denominator | Equipment/asset identifiers, versions, key hints, command captions, headings, statuses, units and ordinary records |
| COMMS: SAT heater, NET DEL/REQ, aggregate DEL/DEMAND (legacy fixture also has AOS/LOS and UNSERVED windows) | COMMS: station/session/NET/exchange counts, selected contact predictions, selected and deselected registers, TX/RX and download counts and byte quantities |

These examples guide new instruments; they are not instructions to add a voltage/temperature/etc. readout without an established measurement or to frame every header metric. Keep labels, identifiers and units conventional outside the numeric housing. Use explicit semantic field declarations rather than scanning text and replacing every digit. Use conventional dashes for unavailable readings; known zero is a live measurement and normally remains illuminated. Distinguish genuine inactive/unavailable, nominal and warning roles; do not make normal zero look like a dead display. Prefer conventional lettering if a dedicated segmented field cannot be made readable at the supported scale.

**Recessed housing/backplate.** Use one shared housing per related measurement group (e.g. stacked DEL/REQ or a single delivered/requested pair), not a border around each value. Use the [recessed-screen and fascia convention](#recessed-screens-and-integrated-fascias) to suggest an installed display rather than a raised button. Reserve printed legend space independently of numeric layout; keep the window fixed as values, mode captions or identifiers change. Center the widest stacked numeric block and right-align its rows within that block at a common size/fit. Center digits vertically against their fitted height with a slight optical upward bias; align external legends to the same baseline. Check that the digits and halo clear the lower lip and other edges. Use the shallow recess on dense microdisplays (COMMS heater, rack and aggregate supply) rather than nested outlines. Do not copy dimensions blindly; the installed COMMS windows are compact reference specimens.

**Digit geometry and light.** Preserve crisp, pixel-consistent strokes before attempting stylization. The accepted compact mask uses equal left/right strokes, continuous horizontal joins and a full-height narrow 1 with a stable cell/advance. Individually rasterized thin bars and decorative segment gaps produced inconsistent 0s, clipped-looking 2s and undersized 1s at 1024 × 600. Restore segmented character optically, not by returning to that geometry. Use the existing ghost segments (15% alpha in the installed compact mask), palette/role-specific lit tint and restrained cached one-physical-pixel halo beneath the unchanged opaque core. Decimal points/separators keep their crisp coloring without a separate halo. Unknown/muted values retain their appropriate non-emissive treatment. No scene bloom, per-frame bitmap generation or arbitrary new effect layer. The accepted values live in the shared painter; use them rather than tuning a different set of constants for every page.

### Tactile commands and visual noise

Use sharp rectangular mounted caps, a restrained bevel/recess and actual depression on press. Full-size reference heights are 44/56 logical units (without/with lamp); the COMMS compact profile covers dense 17–28-unit controls. Use the compact profile for banks of small adjacent commands rather than shrinking the full-size bezel. Repeated bright outer/recess/inner outlines dominated the equipment: the accepted compact painter removes the extra inner outline, reduces mounting/recess contrast and softens highlights while retaining visible press/hover/focus states. Disabled caps have quieter faces and rims and readable muted legends. Do not make them disappear, alter the hit region, or dim a selected mode's observed lamp merely because its no-op command is disabled.

Latching/mode controls use a dedicated lamp gutter; the lamp reports supplied equipment/configuration state, not the success of a click. Keep observed state, selection, availability, accepted command and actual completion independent. Reuse native controls and the owning validated press/release dispatcher, including input identity and cancellation. Specialized routing sockets, preview/paging controls and artwork hit regions need not become generic caps.

**MFD:** retain the hardware-aligned slot geometry in [MFD_INTERFACE.md](MFD_INTERFACE.md). Horizontal keys use the mounted cartridge, inset upper-right indicator (or contextual detail), no lower light rail and a single centered vertical light at each end for subsystem selection. Side keys use a shallow flush cap with mounting shoulders and a recessed longitudinal light channel. Do not copy the full-size bezel into the narrow rail. The shared shell uses the accepted horizontal and side-key renderer on all screens; this adoption is independent of individual instrument modernization.

### Annunciators, progress and equipment status

- **Annunciators:** individual shallow recessed lenses in a common housing, one restrained highlight, centered legends with symmetric marker clearance. Confirmed conditions use selective backlighting with contrasting text and an explicit marker (! in COMMS); stale evidence uses an unlit caution outline/legend and ? rather than confirmed illumination. Unlit functional lenses remain readable, not proof of health. Reserved lenses are quieter and permanently unlit/unbound. A key, if needed, must have its own clear space; the authored COMMS matrix uses 73 × 21-unit cells on a 22-unit pitch with no footer. Normal local operating lenses and SAT-LR mode use no alarm marker. These are reference dimensions, not a required grid for every system. The workshop lamp test is synthetic, not a live control.
- **Progress and meters:** retain selected segmented capacity, digital and bipolar transfer geometry from COMPONENTS. Use `draw_progress` for actual completion, not the rounded capacity painter: common rim, separated lit/unlit cells, no individual bright cell outlines. Count completed fractions conservatively; the last cell illuminates only at actual completion. Known zero has an unlit track; missing totals or waiting/non-progress phases have no track. Do not invent progress to fill a panel. COMMS uses compact POST tracks and 16-cell authored byte-progress tracks; adapt count to available geometry and workload, not by copying these counts universally.
- **Equipment faceplates:** printed identity, bracketed conventional-font observed state with trailing rectangular marker, and separate configuration/ownership context. Prefer compact fixed state wells with centered legends and balanced marker clearance in wide plates, and a single flat plate with a quiet identity separator in narrow plates. The nested NET state box was visually messy beside its recessed numeric display; removing it improved hierarchy. Use a narrow selection stripe/perimeter instead of flooding the entire plate with accent color. Preserve native button captions and geometry, and render any appearance-only child without intercepting input.
- **Local indications and registers:** small unframed semantic markers can distinguish local observed conditions without another housing. Use terse but unambiguous nomenclature (COMMS ICE LK/ICE LK? is an interlock, not tracking lock). Keep dense secondary records legible; distinguish printed keys/units, identifiers, actual values, state and context through ink roles. Do not add a status marker or lamp that implies unobserved state. Retain fixed register allocations across equipment selections.
- **Schematics and traffic:** keep meaningful empty space, configured vs reserved vs actual activity distinct, and arrow shapes consistent with the key. Follow the actual path direction, including orthogonal bends; do not add junction dots or decorative traces implying nonexistent connectivity. Use each subsystem's own topology and observation semantics.

General frame redesigns, additional gauge types, segmented mode-selector alternatives, animations and transitions remain separate iterative work.

### Shared implementation and adoption workflow

Use the existing [ui/instrumentation](the-bunker-game/ui/instrumentation/) library where appropriate, not divergent painter copies or production imports of workshop scenes. For the newer COMMS recess profile, follow its [explicit adoption boundary](#recessed-screens-and-integrated-fascias).

| Reference | Use |
| --- | --- |
| `instrument_button.gd`, `compact_instrument_button.gd` | Full-size validated CommandButton or appearance-only native Button for an existing validated dispatcher. |
| `instrument_draw.gd` | Cap/lens profiles, recessed backplate, faceplate, equipment designation, local marker, route arrow, capacity/bipolar and completion painters. |
| `console_fascia.gd` / `recessed_screen.gd` | Installed B2.1 shell recess / accepted shared COMMS and SAT CTRL screen depth profile, respectively. See [recessed screens](#recessed-screens-and-integrated-fascias) before adoption. |
| `instrument_typography.gd` | `layout_fields` / `layout_field_lines` for explicit conventional/status/numeric fields, `layout_recessed_display` / `draw_recessed_display` for installed numeric windows, `draw_prepared_readout` for retained replay. Use conventional text runs for inline numerical values. |
| `instrument_softkey.gd` | Shared production and workshop MFD renderer, with existing command binding behavior. |
| [COMMS overview](the-bunker-game/ui/communications_overview.gd), [workshop](the-bunker-game/workshops/visual_workshop.gd), [instrumentation checks](the-bunker-game/tests/instrumentation_checks.gd) | Actual compact production composition, matching synthetic specimens, geometry/semantic and retention assertions. |

For a requested modernization:

1. Inspect the current instrument, authoritative subsystem specification, MFD input contract, visual references and production COMMS/workshop components. Identify which fields are printed information, dedicated measurements, command controls and observed states. Do not copy COMMS composition wholesale or add arbitrary telemetry.
2. Selectively adopt the shared components within existing functional/retained-rendering boundaries. Plan readability and density at 1024 × 600 first; keep equipment artwork, native hit regions, command binding, available observations and layout semantics coherent.
3. Render a dense representative section and then the whole page. Include repeated 0/1/2/8, long/short values, stacked pairs, zero/unavailable/warning, disabled/selected/pressed controls, and confirmed/stale/reserved indicators as applicable. Compare the live instrument and matching workshop specimen. Keep the workshop on the same painters and representative dimensions; use synthetic data only.
4. Verify all four palettes (including Avionics White), larger supported resolutions, interaction, resize/navigation and representative idle/active/accelerated workloads as material. Follow the [rendering guide](docs/engineering/RENDERING_GUIDE.md#shared-instrumentation-replay) and [technical baseline](TECHNICAL_BASELINE.md#graphical-performance-comparisons). Headless geometry and semantic tests do not certify rendered fit or FPS. Record accepted choices in the owning documents, remaining verification in the PR; do not claim a station-wide rollout or performance improvement merely from COMMS acceptance.
5. Keep visual design iterations procedural. At the accepted design-to-production handoff, consider baking stable, expensive artwork where justified; generate and verify derived assets then, not for each workshop revision. Follow the [offline baking playbook](docs/engineering/OFFLINE_BAKING_GUIDE.md).

The owner-accepted refined COMMS overview (PR #91), including the integrated fascia and shaded-left-wall screen profile, supersedes the earlier overview composition while retaining the shared cap, lens and numeral conventions developed in PR #83. Native design remains the reference for the detailed antenna instruments; rendered target-hardware verification remains separate from visual acceptance. Full-size component reference designs are retained.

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

The installed COMP ACT is a non-interactive supervisory-execution display, not measured CPU load, traffic, storage I/O or equipment telemetry. Its approved R2/B housing is a single shallow dark inset with restrained lower highlight, permanent 10 px technical-font legend and nine rectangular cells. No clickable cap, separate bright cell outlines, trails, progress scale or alarm colors. Height 16 px, cell height 8 px, nominal 7 px cell width at 9 px pitch. Measure the legend advance and leave 3 px clearance to the divider, then fit cell pitch/width to the actual MAIN key width without scaling the legend or height. Lit cells use accent, unlit cells panel_alt.

Preserve the exact approved 128-bit circular word (45 lit bits) in [execution_indicator.gd](the-bunker-game/ui/instrumentation/execution_indicator.gd), the authoritative artwork source. At phase p, cell i displays bit posmod(i − p, 128); advance one phase to move left-to-right, wrapping seamlessly. The deliberately irregular groups resemble digital logic without randomization. The installed cadence is 350 ms per step (nominal 44.8 s loop), equally bounded at 1× and 5×; advance only when the station has advanced, freeze during pause/hidden state and resume without catch-up. See the [rendering guide](docs/engineering/RENDERING_GUIDE.md#shared-shell-presentation) for the sampling and retention contract. [MOTION](the-bunker-game/workshops/motion_study.gd) retains the selected shared painter and synthetic comparisons; the enlarged specimen uses nominal geometry.

### Shared console fascia — approved B2.1 production direction

The installed B2.1 treatment unifies alerts, status strip and MFD bank as one computer-mounted assembly. Use panel blended 45% toward panel_alt, one clear upper highlight, and no enclosing bottom/side border. The screen edge terminates the assembly. [MFD_INTERFACE.md](MFD_INTERFACE.md#layout) owns fitted dimensions, hardware placement and footer interactions.

- **Alert display:** subdued 2 px lip, background inset, restrained top shadow and thin lower-edge highlight, no added outline. End 3 px before the actual reflowed ALERTS command hit region. Severity shapes, stale and overflow presentation follow [ALERT_SYSTEM.md](ALERT_SYSTEM.md#operator-instruments).
- **Command caps:** ALERTS and MAINTENANCE mount directly on the plate. ALERTS is momentary, with no latched lamp. Maintenance has narrow striped shoulders and a centered recessed 28 × 3 px lamp lit only for effective engagement; press/hover are independent. See [maintenance interface](MAINTENANCE_INTERFACE.md#persistent-footer-control).
- **Middle status recess:** shallow 1 px lip and lower highlight, no top shadow or extra outline. Clock is borderless 10 px lettering with no separate fill or frame in any state; text-color-only hover/press feedback. TIME retains a shallow tactile cap; selected 5× uses steady palette-aware active-face tint and brighter rim, also for a paused selected 5×. Normal 1× is neutral; disabled and actual press remain distinct. No flashing or warning colors. FPS uses muted diagnostic ink. Right notices and centered group remain independent.

[Console fascia](the-bunker-game/ui/instrumentation/console_fascia.gd), [alert bar](the-bunker-game/ui/instrumentation/instrument_alert_bar.gd), [maintenance toggle](the-bunker-game/ui/instrumentation/instrument_maintenance_toggle.gd), [station clock](the-bunker-game/ui/instrumentation/station_clock.gd), execution indicator and softkeys are the live artwork sources; [SHELL](the-bunker-game/workshops/shell_study.gd) uses the same painters with synthetic fixtures. The procedural painters and workshop remain permanently authoritative even when production uses baked graphics. Keep design iteration native; regenerate/reverify affected derived profiles at the accepted production stage for changed artwork or display configurations, never independently edit baked artwork. See the [offline baking playbook](docs/engineering/OFFLINE_BAKING_GUIDE.md). The common housing is input-transparent and independent of dynamic content. Preserve the approved appearance and [rendering boundaries](docs/engineering/RENDERING_GUIDE.md#shared-shell-presentation) in the separate offline-baking pilot. The newer [COMMS recess profile](#recessed-screens-and-integrated-fascias) is a working visual reference for future scoped adoption, not an already-installed shell change.

## Asset workflow

Develop static artwork independently of live instruments. Keep production assets under `the-bunker-game/assets/`, grouped by purpose as needed; reference screenshots stay outside the Godot project. Prefer editable SVG for monochrome technical illustrations, transparent PNG for raster imagery and GLB for 3D models where useful. Use original or appropriately licensed assets, not copied reference artwork. Keep source files and necessary Godot import metadata in version control; do not commit the generated .godot cache or every artistic iteration.

Record enduring replaceable-asset integration contracts here (path, dimensions, color/transparency, coordinate system and anchors). For NETWORK terrain artwork, see the [NETWORK reconstruction and further development](COMMUNICATIONS_SYSTEM.md#network--reconstruction-and-further-development). The installed `network_terrain.svg` is the owner's unmodified v07 panorama (2880 × 450, white/translucent relief, hidden design guides); `network_station.svg` is a legacy-regression rear-view monochrome icon (128 × 96, ground anchor 64,67 and communications anchor 86.36,36.43; rear-view interpretation of the MAIN station's raised wings, central repository and roof equipment). Replace either independently while preserving its declared dimensions and anchors. Live topology and palette tint are code-owned. A separate asset specification is justified only by a lasting need. Asset workshops can iterate on standalone files without modifying game code. Replace the production file only when the owner approves it; retain the same contract for a drop-in replacement. If dimensions, anchors or integration requirements need to change, coordinate that change with development. The game owns live text, state-dependent colors, connections, progress and other instrumentation; do not bake these into static artwork.

Warehouse storage, fixed dock and handler vehicle assets are separate white/alpha technical illustrations in `the-bunker-game/assets/illustrations/`. Replaceable SVG extents, logical slot/park/entrance and vehicle anchor contracts are recorded in [LOGISTICS_SYSTEM.md](LOGISTICS_SYSTEM.md#warehouse-implementation-boundary-and-verification). The dock and handler use matching orthographic plan views; only the instrument draws live stock, cargo, identities, status and selection.

The DATA ARCHIVE instrument uses Cartridge A spines and compact content-specific file representations as a graphical navigation metaphor, not a physical storage simulation. Shared [archive artwork](the-bunker-game/ui/instrumentation/archive_art.gd) supplies palette-relative mounting plates, S2 flush display recesses and editable procedural cartridge geometry for the production instrument and workshop. Live name/code/count/unread and selected/hover/pressed appearance stay local to the native full-spine command. Use six 46 × 90 spines, two unmarked future positions and actual library counts; the old binder SVG is not the installed artwork. Tactile commands use the existing shared compact cap painter without replacing validated command identity.

The I4 four-column index uses full-cell native hit regions, passive independent icon/title/state lanes, three bounded 11 logical px title lines, character fallback, fixed NEW/READ baseline, subtle local hover and selected stripe, no cap around ordinary cells. Correspondence uses an upright folded-corner document, not an envelope; archived software uses the horizontal cassette symbol at 40 × 31 in the common grid, with larger art in package inspection. Ordinary icons display at 38 × 38. Replaceable assets `the-bunker-game/assets/illustrations/data_manual.svg`, `data_message.svg`, `data_media.svg`, `data_directory.svg`, `data_research.svg` retain their 44 × 44 viewBox and 3× import; `data_package.svg` retains 88 × 68 viewBox and 3× import. Transparent, neutral white/alpha coverage with palette-relative runtime tinting; do not bake live text, selection or invented media thumbnails. Reader typography remains conventional, with quiet metadata and fixed footer, native scrollable content and a dedicated recessed media surface with left control/metadata rail, maximum remaining neutral-black video aperture and thin bottom progress strip (no duplicated reader headings). A compact PLAYBACK CONTROLS heading and independently scrollable FILE INFORMATION block stay within the left rail. SOFTWARE uses the same unboxed DATA header and tactile selectors with a blank body. Browser and reader scrollbars and the media volume slider use narrow square-edged palette instrument styling: recessed track, compact tactile thumb, contrasting native interaction states. Keep volume caption width stable and preserve native slider input. No floating hover tooltips. See [DATA_SYSTEM.md](DATA_SYSTEM.md#archive-instrument) for layout/interaction authority.

### Standalone SVG illustration workshops

Use this workflow for replaceable monochrome technical illustrations. The owning asset contract remains authoritative; see also [AGENTS.md](AGENTS.md) for collaboration and honest delivery.

**Brief and baseline**

- Read [DESIGN_PRINCIPLES.md](DESIGN_PRINCIPLES.md), [SETTING_BRIEF.md](SETTING_BRIEF.md), relevant visual reference images, the owning system document and the consuming instrument. Check the current head of any relevant implementation PR for newer contracts. Identify the production path, coordinate space, actual aspect-fit area, palette treatment and required semantic geometry; distinguish recommendations from requirements. Inspect the reference images themselves where accessible; disclose unavailable sources rather than claiming to have studied them.
- Define what the illustration must communicate before choosing its form or projection. Study related accepted artwork and use real machinery references for physical construction while retaining the project's visual language. Treat initial concepts as candidates, not commitments. Explore materially different approaches when the composition or mechanism is unsettled; do not endlessly polish a weak concept.
- For revisions, recover and render the actual owner-selected editable SVG, not necessarily the latest draft. Identify the baseline and requested changes. Preserve unrelated groups, geometry and metadata; compare with the baseline to verify preservation. Do not silently substitute a redraw from a thumbnail or description. If the approved source is unavailable, obtain it before claiming a faithful refinement.

**Construction**

- Author editable SVG paths and shapes directly, with named groups for meaningful assemblies. Programmatic geometry/projection is encouraged when useful; keep the delivered SVG self-contained. Do not use generative image tools for concept exploration, asset creation, refinement or comparison sheets in an SVG workshop unless the owner explicitly authorizes an exception. Generated raster artwork, embedded images and automatic tracing are not substitutes for editable vector construction. Ordinary SVG rasterization for previews and real-world reference images remain permitted. Render previews from the exact delivered SVG.
- Establish mechanical purpose first: axes, supports, joints, travel, clearances and material or signal paths. Check whether each major assembly's function is recognizable from its form. Project repeated or symmetric geometry consistently and remove unintended hidden-line intersections. Avoid opaque dark masks that interfere with palette tinting. Simplify detail before sacrificing characteristic forms. Technical illustrations can abstract depth and scale without specifying actual engineering or simulated capabilities.
- Keep iteration scope explicit: explore alternative structures when asked for alternatives, refine accepted geometry when asked for refinement. Keep separate versioned workshop files with the production filename intact; do not overwrite the accepted baseline without the owner's explicit selection of its replacement or commit intermediate artwork. Static art is not gameplay truth; named groups are editing aids, not an implied runtime API. Only include semantic geometry required or permitted by the owning contract.

**Interactive workshop comparisons**

- Present visual comparisons directly in the conversation by default. Prefer clean inline vector presentations for technical illustrations and iconography. If inline vector presentation is unavailable, use an embedded preview rendered from the actual SVG sources where supported. Download links supplement rather than replace the visual comparison; disclose presentation limitations when neither is available.
- Construct comparisons from the recovered editable sources. Preserve accepted and shortlisted geometry unless a change is explicitly intended. Keep presentation-only transformations, colors, backgrounds and annotations separate from the asset itself.
- Compare candidates at equivalent scale, alignment, anchors and visual context. Include the accepted or owner-selected baseline when refining existing artwork. Clearly distinguish enlarged inspection views from display-scale tests; use actual raster dimensions when claiming pixel-scale verification.
- Preserve independently tinted layers when demonstrating modular artwork, including foreground geometry, backing masks and capability modifiers. Use the intended compositing order and representative palette colors. Where relevant, demonstrate legibility against terrain, connections and other competing instrument graphics.
- Treat the comparison itself as a review deliverable. Inspect the rendered result before delivery and correct clipped or overlapping content, incorrect compositing, misleading scale, unintended geometry changes and excessive annotation. Do not claim visual verification that has not been performed.
- Keep iteration scope proportional to the owner's request. Carry forward accepted baselines, shortlisted alternatives, deferred work and established constraints. Explore materially different concepts when requested; make controlled refinements when requested.

**Review, delivery and integration**

- Render at inspection scale and at the smallest actual fitted footprint. Compare before/after and neighboring assets at equal scale; check silhouette, line hierarchy, padding, projection, occlusion, mechanical continuity, visual density and overlay clearance. Test representative palette tints, including light-background use where applicable. For pannable artwork inspect the full composition and representative viewport positions, not just its default crop.
- Validate XML, intrinsic dimensions, viewBox/aspect ratio, white/alpha transparency, self-contained Godot-compatible shapes and absence of external resources, embedded fonts, filters or baked live indications. Where applicable, check required metadata, bounds, polygon validity, geometry alignment, hidden guide visibility and route clearance; run existing validators. Metadata-only changes should leave visible rendering unchanged. Keep vector complexity proportional to the displayed result; avoid needless detail or new runtime dependencies.
- Deliver the actual editable SVG and an SVG-derived preview, with working file links and a textual summary of changes, preserved elements, assumptions and checks. Use comparison or guide previews where useful. Distinguish offline render checks from Godot import, integrated layout, palette, export and hardware tests. Review the complete instrument after authorized integration under the owning contract and the [implementation and review guidance](#implementation-and-review).
- Preserve approved but unintegrated sources and pending drafts separately, identifying their status for handoff. Installed production artwork is the durable baseline once approved and integrated; until then the next workshop needs the actual files from the owner, not expired links or remembered iteration numbers. Record temporary status in the relevant PR description, not a permanent iteration log. Owner approval of a visual concept alone is not authorization to commit it or finalize its underlying mechanics. When the owner explicitly establishes a baseline within an authorized asset-development PR, preserve that accepted editable source in the PR and update its checkpoint; keep unapproved candidates outside the repository. This does not authorize runtime integration, merging or unrelated changes.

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
