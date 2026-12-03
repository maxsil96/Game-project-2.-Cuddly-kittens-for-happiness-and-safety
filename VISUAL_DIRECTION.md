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

## Typography and symbology

Prefer compact technical monospace or near-monospace lettering, with clear numerals, distinct ambiguous characters and good readability at small sizes. Use restrained uppercase headings, terse labels, aligned numeric columns and consistent hierarchy; longer messages may use ordinary sentence case. Avoid novelty sci-fi fonts, consumer-app typography and authoritarian display lettering.

Use a coherent family of simple geometric symbols for equipment, states and connections. Reuse meanings across pages. Combine symbols with labels, shapes, patterns or other cues where meaning would otherwise be ambiguous. The implemented shared theme (`ui/palettes.gd`) uses a system monospace fallback list, not a bundled or final typeface. A complete symbol catalog is not yet selected; establish and reuse conventions as instruments develop.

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

## Asset workflow

Develop static artwork independently of live instruments. Keep production assets under `the-bunker-game/assets/`, grouped by purpose as needed; reference screenshots stay outside the Godot project. Prefer editable SVG for monochrome technical illustrations, transparent PNG for raster imagery and GLB for 3D models where useful. Use original or appropriately licensed assets, not copied reference artwork. Keep source files and necessary Godot import metadata in version control; do not commit the generated .godot cache or every artistic iteration.

Record enduring replaceable-asset integration contracts here (path, dimensions, color/transparency, coordinate system and anchors). For NETWORK terrain artwork, see the [NETWORK reconstruction and further development](COMMUNICATIONS_SYSTEM.md#network--reconstruction-and-further-development). The installed `network_terrain.svg` is the owner's unmodified v07 panorama (2880 × 450, white/translucent relief, hidden design guides); `network_station.svg` is a separate provisional rear-view monochrome icon (128 × 96, ground anchor 64,67 and communications anchor 86.36,36.43; rear-view interpretation of the MAIN station's raised wings, central repository and roof equipment). Replace either independently while preserving its declared dimensions and anchors. Live topology and palette tint are code-owned. A separate asset specification is justified only by a lasting need. Asset workshops can iterate on standalone files without modifying game code. Replace the production file only when the owner approves it; retain the same contract for a drop-in replacement. If dimensions, anchors or integration requirements need to change, coordinate that change with development. The game owns live text, state-dependent colors, connections, progress and other instrumentation; do not bake these into static artwork.

### Standalone SVG illustration workshops

Use this workflow for independently replaceable technical illustrations. It supplements the asset-specific integration contracts below; it does not authorize a change to game behavior, an artwork replacement or a new mechanical design.

**Establish the brief and baseline**

- Read the guiding design principles, setting, relevant visual references, owning system document and actual consuming instrument. For an asset being developed alongside an open implementation PR, read the current PR head rather than assuming main contains the newest contract. Confirm the production filename, coordinate space, aspect-fit rectangle, palette treatment and required metadata/anchors. Distinguish recommended dimensions from hard requirements.
- Determine what the illustration is meant to communicate before deciding its appearance: an exterior installation symbol, equipment portrait, internal facility overview, topological schematic or environmental base layer have different purposes. Inspect related installed and owner-approved assets for perspective, silhouette, line weight, opacity, density and shared mechanical vocabulary. Real equipment photographs and diagrams can inform physical construction; the project's visual references remain the principal style reference.
- For a revision, obtain and inspect the actual approved editable SVG and render it. The latest draft is not necessarily the accepted baseline. If the baseline exists only as a workshop attachment, recover that source or ask the owner for it; do not reconstruct it from a thumbnail, prose description or assumed conversation memory. Identify the source/version and the parts that must remain unchanged. Preserve a local copy before editing.

**Author and iterate**

- Deliver directly authored, independently editable SVG source for each monochrome illustration iteration. Use vector paths and shapes, named groups for mechanical assemblies, and programmatic projection or geometry construction where useful. A raster concept, embedded raster, automatic trace of generated imagery or visually similar redraw is not a substitute for this workflow. Raster previews are rendered from the delivered SVG, not independently generated approximations. Discuss any proposed departure from this workflow with the owner before proceeding.
- Keep intermediate versions as standalone files, outside production paths. Use distinguishable iteration names or directories while retaining the expected production filename for drop-in delivery. Do not edit game code, replace installed artwork or commit workshop iterations merely to produce an illustration. The owner selects the accepted version; integration is a separate authorized operation.
- Scope a refinement to the requested geometry. Reuse untouched groups from the approved source rather than redrawing the entire image in its supposed style. Verify preserved geometry and metadata by comparison where practical. If a substantial redesign is intended, establish that explicitly and retain the prior option. Offer alternatives when a consequential visual choice is unresolved; meaningful alternatives differ in structure or presentation, not merely decorative details.
- Build equipment from an intelligible physical concept. Establish axes, load paths, mechanical supports, moving parts, clearances, interfaces and intended material or signal paths. Use a consistent projection; construct repeated or symmetric parts in their underlying geometry before projecting them. Remove lines hidden by opaque assemblies rather than allowing transparent wireframe intersections to suggest impossible construction. Use white/alpha surfaces or geometric occlusion instead of opaque dark masks that break palette tinting. A schematic may deliberately abstract depth and scale, but disclose that abstraction rather than presenting it as engineering truth.
- Keep visual state separate from game state. Named groups are useful for editing but are not automatically an integration API. Include machine-readable geometry only where the relevant asset contract requires or permits it. Do not introduce new telemetry, state meanings, routes, gameplay restrictions, capacity or manufacturing recipes through static artwork.

**Review and deliver**

- Render the exact SVG on a representative background at a useful inspection scale and at the actual smallest aspect-fitted instrument size. For small equipment cards, inspect the native fitted footprint, not only an enlarged image. Compare with the accepted baseline and neighboring assets at equal display scale; use representative normal and alternate palette tints when applicable. Distinguish illustrative palette previews from actual in-game validation.
- Inspect silhouette, primary/secondary line hierarchy, clipping and padding, occlusion, perspective, function, mechanical continuity and density. Simplify repeated fittings, minor seams and secondary lines before removing defining forms. Maintain a strong functional focal point and enough negative space for live overlays. Do not use extra detail as a substitute for identifiable mechanical purpose.
- Check valid XML, positive intrinsic dimensions, declared zero-origin viewBox where required, matching aspect ratios, transparency, white/alpha palette compatibility, self-contained Godot-compatible geometry and absence of embedded fonts, external resources or baked state indications. For semantic metadata, validate the schema, coordinate bounds and polygon validity, then render the anchor/region overlay for inspection; check reserved route clearance and agreement with geometry. For a metadata-only revision, check that the artwork renders unchanged. Use any existing asset-specific validators. Do not claim Godot import/export, palette behavior in game, runtime performance or target hardware results unless actually tested.
- Return the editable SVG and its rendered preview, with a concise account of what changed, what was preserved, design assumptions and checks actually performed. A comparison or guide-only preview is useful when it clarifies the change. Note untested integration and any unresolved issues. If source or rendering access is missing, disclose the limitation instead of substituting an image or claiming verification.
- On approval, make the accepted source available for subsequent work. The production repository is the durable baseline after authorized integration; until then preserve and hand off the actual approved files and pending drafts separately, identifying their approval/integration status. A new workshop must not depend on transient file paths, earlier chats or a remembered iteration number. Use the PR description for temporary handoff status, not a growing permanent iteration log. Integrate the accepted SVG and necessary import/derived geometry changes under the owning asset contract, then check the rendered instrument at the base display resolution.

### Illustration lessons and working conventions

These are practical lessons from the existing artwork, not a universal projection standard or a commitment to particular simulated equipment. Preserve an accepted asset family unless deliberately exploring a different direction.

| Asset family | Working visual convention and lessons |
| --- | --- |
| MAIN station and COMMS equipment | Consistent elevated technical illustrations, robust geometric industrial construction, recognizable equipment silhouettes and restrained detail. Station scale can be ambiguous: heavy bunker gates and minimal human-scale cues suit the exterior. Keep rooftop and dedicated antenna illustrations consistent. A parabolic reflector's receiver and support structure must follow its own projected boresight, not the pedestal's horizontal axes; construct radial supports in the reflector plane and check how they meet the receiver and rim. Preserve existing anchor and overlay contracts. |
| NETWORK terrain | A continuous oblique panoramic ground layer with a straight horizon, clear orbital space above and foreground continuing beyond the viewport. Preserve the accepted local cliffs and station placement when refining other regions. Related ridges, valleys, relief shading and topographic contours should describe coherent geography rather than scattered decorative outlines. A shared artistic elevation field can produce consistent relief and contour geometry; it is not simulation terrain. Use subdued cartographic details and quiet areas, with terrestrial infrastructure and live links more prominent than the background. Keep station artwork separate and retain hidden development guides as non-authoritative placement suggestions. |
| LOGISTICS overview | Frontal orthographic or sectional facility illustrations, not three exterior buildings or an immersive view inside a corridor. Show internal industrial infrastructure: repetitive storage and automated retrieval for the warehouse, substantial enclosed processing machinery with returned-material and reserve-stock intakes and usable-stock dispatch for reclamation, and mobile-unit docks plus fixed workshop machinery for service. Use shared industrial framing, line hierarchy and proportions. Preserve the warehouse's sense of scale through repetition; an extended retrieval platform can communicate function, but must have a plausible relationship to rails, supported cargo, storage bays and handoff hardware. Avoid arbitrary rollers, unsupported conveyors, lines crossing solid machinery and generic boxes with no implied purpose. Simplify repeated cassette details to balance the other facilities. |
| LOGISTICS individual equipment | Treat the small drone cards as equipment identifiers rather than miniature facility scenes. A common chassis is a useful visual family for inspection and repair variants; distinct task equipment should establish role at the smallest fitted size. Optical instrumentation and its mechanical support suggest inspection; an articulated manipulator and tool housing suggest repair. Prefer industrial, non-anthropomorphic forms and clear silhouettes over numerous tiny fittings. These are working concepts, not final locomotive or sensor capabilities. Material pickup should be recognizable as a physical handoff assembly rather than another generic machine or a complete facility. Consult the current owning contract for its two display contexts. |

The most useful review question is whether a viewer can infer the purpose of each major assembly from its form. If not, improve the underlying concept before adding more geometry. Compare multiple assets together when establishing a shared family: a successful isolated illustration may still be inconsistent in perspective, scale or visual density. The art should support the station's operational identity and gameplay readability, not force simulation design to conform to incidental illustrative detail.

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

The replaceable facility illustrations, aspect fitting, palette tint and connection ownership are specified in [LOGISTICS_SYSTEM.md](LOGISTICS_SYSTEM.md#facility-artwork-contract). These panel-level assets require no embedded anchor metadata. Keep SVG source and import metadata under version control; verify replacements in the game at its base display size.

### Remote-node visual identity

The common remote-node instrument should retain Meridian's legible operating-system framing, palette, stable command placement and readable observation/command feedback. Within that shared structure, use distinct known node-class and organization iconography, header markings and restrained visual accents; satellite instruments may have a different character from terrestrial installations, with military satellites especially distinctive when their affiliation is known. Do not imply unknown affiliation, capabilities or successful access through decoration. No organization branding, specific symbols or full alternate themes are finalized. Keep variation proportional and avoid separate expensive rendering paths.

The right-docked layout retains a narrow read-only live NETWORK map strip to the left of the local remote terminal. The communication model and navigation contracts are defined in [COMMUNICATIONS_SYSTEM.md](COMMUNICATIONS_SYSTEM.md#unified-remote-node-interaction) and [MFD_INTERFACE.md](MFD_INTERFACE.md#remote-node-instrument). The terminal uses a compact class-insignia/identity/connectivity header, separate route metrics and path text, reduced-width service register with local cache counts, dominant contextual service workspace with selected document metadata, and compact passive console/exchange log below. Preserve map framing and palette; no underlying construction controls compete with terminal commands. Make offline state prominent without disabling local navigation or obscuring previously received information. Show actual acquisition phases, bytes/progress when known and meaningful transitions; no decorative loading delays, fabricated traffic or shell interaction. Console entries are bounded, relevant node-specific observations and command events, not per-tick messages. Node ID, map-consistent relay/weather glyphs, and distinct LEO/HEO iconography provide the first differentiating header; four explicitly draft organization insignias are used for visual iteration: Regional Relay Service (RRS), Polar Meteorological Office (PMO), Orbital Network Authority (ONA), and Strategic Comms Directorate (SCD). These are class-based noncanonical placeholders, not actual known affiliations or evidence of military status. Replace with authored known identity metadata in a later worldbuilding pass. Service-specific icons, latest-interval TX/RX byte annunciators, received equipment tiles, and a compact/expanded scrollable exchange log are implemented. The expanded view temporarily replaces the service workspace instead of squeezing it at base resolution. Exact proportions, labels and contextual keys are iterative; verify legibility at 1024 × 600 and across established palettes. See [COMMUNICATIONS_SYSTEM.md](COMMUNICATIONS_SYSTEM.md#unified-remote-node-interaction).

## Implementation and review

Apply the direction incrementally to shared themes, typography, instrumentation and individual pages. Favor reusable visual components when they solve actual recurring needs, without imposing a speculative universal UI framework. Keep rendering and interface behavior separate from simulation ownership as described in [ARCHITECTURE.md](ARCHITECTURE.md).

For significant visual changes, review an actual rendered page at the 1024 × 600 base layout as well as the other supported resolutions, with all palettes and relevant input methods. Check legibility, contrast, clipping, focus, MFD clearance and the accuracy of displayed information. Compare against the relevant reference images, and distinguish desktop inspection from actual cyberdeck hardware validation. Follow [TECHNICAL_BASELINE.md](TECHNICAL_BASELINE.md) for performance trade-offs.

Avoid glossy holographic HUDs, rounded consumer-app styling, excessive ornamental grunge, decorative diagrams with no purpose, undisciplined color, and overtly militarized or authoritarian visual clichés. Keep the station's identity scientific, robust and understated. Visual refinement should support gameplay and proceed alongside it, not postpone system development until the interface is perfect.
