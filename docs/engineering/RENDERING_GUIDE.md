# Rendering engineering guide

**Status:** applied engineering guidance derived from PR #75 and the PR #77 instrument alignment, not a new game-design specification or a mandatory renderer. Read this before designing a substantial custom instrument or substantially revising one. The [presentation development contract](../../ARCHITECTURE.md#presentation-development-contract) owns requirements; [MFD_INTERFACE.md](../../MFD_INTERFACE.md) owns interaction and layout; [TECHNICAL_BASELINE.md](../../TECHNICAL_BASELINE.md#graphical-performance-comparisons) owns measurement guidance and [measured evidence](../../TECHNICAL_BASELINE.md#rendering-investigation-findings). This guide translates that evidence into implementation choices. Do not read or repeat the [full research archive](../research/PR75_RENDERING_INVESTIGATION.md) for ordinary feature work.

## Start here: design before optimizing

For a new complex instrument, establish the following in the feature design or implementation plan before code. A short paragraph or table is sufficient; a small normal control needs no formal exercise.

1. **Workload:** today's and plausible next equipment/route counts, text density, local vs simultaneous state changes, 1x/5x publication cadence, animation and entry/resize frequency. Consider 1024×600 ARM64 primary target, low-end Windows laptop and desktop fidelity; 60 FPS is a practical reference, not a universal promise or CI threshold.
2. **Authority:** use focused detached observations, preserving unavailable/stale/unknown distinctions and command revalidation. Never advance gameplay in a draw callback. Separate exact simulation state from display-formatted values, local interaction and decorative motion. Do not broaden model publication or query costs just to simplify rendering.
3. **Composition:** map natural authored sections, order, coordinate space, masks/clipping, text and artwork, hit identity and expected update cadence. Start with ordinary controls and native drawing. Separate stable structure, telemetry, interaction and animation conceptually; introduce independent CanvasItems where their dependencies genuinely differ. Avoid a layer per primitive or arbitrary grid.
4. **Invalidation and lifetime:** identify what changes a section, when work is scheduled, who owns resources and what happens on resize, theme change, hide, detach and rapid navigation. Coalesce publications; exact visible dependencies and coherent displayed state govern retention. Prefer local immutable asset reuse to retained hidden instrument trees.
5. **Verification:** choose focused correctness/lifecycle tests, a representative live workload and target-resolution visual checks. Use quantitative comparisons for material or uncertain cost; do not make a synthetic benchmark or alternate renderer a prerequisite for each feature.

Record only consequential choices in the owning specification. The goal is to avoid obviously unnecessary recurring work from the first implementation, not to front-load every optimization in PR #75.

## Choose a technique by workload

| Situation | First choice | Consider only when justified |
| --- | --- | --- |
| Standard form, settings, list or text register | Native controls, shared theme/font, targeted value updates | Virtualization or narrower projection if list size/update cost matters |
| Mostly static custom schematic | Native retained draw list, natural authored sections, independent text/selection if needed | Ordered regions if localized changes repeatedly replace expensive lists |
| Complex geometry, many short strokes | Measure full native path; ordered compatible batches | Prepared AA triangle runs if script grouping fails to reduce actual backend work; use tested eligibility/fallback |
| Frequent local telemetry or state changes | Coalesced local dependency keys and independent ordered draw regions | Previous-generation prepared-run reuse for costly repeated preparation |
| Frequent changing segmented gauges | Independent overlay or exact span preparation if authoring/ordering permits | Mask texture or fill layer only after verifying coverage, provenance, update frequency and benefit |
| Many moving markers, particles or indicators | Retained geometry with transform/modulation/instance updates; gate activity | Bounded MultiMesh or other concrete batching when justified |
| Large mostly static terrain or artwork | Retain native geometry or immutable asset; pan with transforms | Raster cache if real measurement and visual fidelity support it, not by default |
| Repeated expensive mesh construction | First reduce unnecessary draw-list replacement | Retained mesh resources if combined construction/replay, broad changes and lifetime justify them |

Native retained drawing is not free: engine rendering, blending, text and overdraw still occur while visible. Distinguish cold creation, steady rendering and actual updates. A technique can improve one and worsen another. Prefer the least complex technique that meets the feature's workload and quality.

## Dependency and retention recipe

For a complex instrument, a useful authoring pattern is a small table of sections and keys:

| Example section (illustrative only) | Changes that matter | Work |
| --- | --- | --- |
| Coolant loop structure | Layout, theme, installed topology, discrete observed valve/line state | Rebuild affected ordered geometry |
| Pump/valve readouts | Displayed flow, temperature, pressure, observed availability, alarm/threshold state | Refresh affected lettering/indicators |
| Selection and command feedback | Exact selected identity, hover, eligibility, commanded vs actual state | Update hit/command bindings independently of geometry, redraw local feedback |
| Flow/fault activity | Relevant exact reported injections/flow, fault state and layout | Recompute routes on change; move retained glyphs on frames only while active |

This is an illustrative future-feature example, not an approved coolant model. Keys must include every visible dependency, not just approximate rounded telemetry; thresholds, discrete states, eligibility, observation identity, actual/commanded distinctions and physical animation inputs remain exact where meaningful. Keep keys close to authors; do not duplicate large speculative predicates. Avoid treating unchanged display values as unchanged command bindings. A publication alone is not a reason to rebuild geometry or query the model every frame. Rebuild all affected geometry when a real broad change requires it; do not trade coherent state for locality.

A deferred coherent update can collect changed fragments, preserve ordered source and provenance, prepare affected plans, then request redraw only after the whole snapshot is ready. This is a conceptual sequence, not a required new shared API. A draw callback must replay the relevant coherent plan or conservative native source, not alter simulation. Independent layers must preserve the intended global painter order, inherited transforms and clipping. Spatial overlap may demand merging adjacent authored ranges; neither one region per equipment item nor a fixed number of regions is a rule.

Distinguish these levels of reuse:

- **Authored fragments:** avoid regenerating unchanged source/text. Flattening or comparing still has cost.
- **Prepared arrays:** avoid repeated tessellation of compatible unchanged ordered runs; submitting them again still replaces draw commands.
- **Renderer resources:** avoid constructing unchanged mesh/texture resources; references still have to be submitted and rendered.
- **Retained displayed lists:** unchanged CanvasItems need not replace their commands at all; still render on visible frames.
- **Raster caching:** reuses rendered pixels; extra render target allocation, offscreen submission, synchronization, scale/filter and memory costs can outweigh benefits.

Do not infer a downstream saving merely from an upstream cache hit. Avoid changing region count or introducing an additional renderer solely to improve a counter.

### Layout and lifecycle

A resize notification is not necessarily a change in effective layout. For costly retained rendering, coalesce requests and compare actual workspace size, design offset/scale, viewport and item transforms, supported projection, child target geometry, and current displayed generations. Skip only when all relevant inputs are exactly equivalent and the entire display is coherent; pending/empty/stale plans, real changes and visibility/reattach recovery must not be suppressed. Honor engine redraws. For projection-sensitive preparation, verify current transform again on submission and replay the original native source if assumptions are no longer valid, then request coherent preparation. Empty initial callbacks are not evidence of costly fallback.

Own immutable resources explicitly (e.g. controller lifetime for bounded palette-specific textures/styles, fixed mesh geometry, mask, read-only font); unique mutable buffers, hit controls, selection, readings and prepared lists belong to active instruments. No hidden page pools, gameplay state in caches or unbounded historical resource retention. In particular, if a new implementation submits mesh RIDs, keep strong resource references until all referencing draw commands have actually been replaced or freed, not merely until new preparation starts. Cancel/guard deferred work on detached/hidden/zero-sized pages; ensure recovery. Commands held across layout/state changes must still obey the MFD invalidation/confirmation rules.

## Production toolbox

Paths below point at current implementations, not retired experimental modes. Read the actual source and relevant tests before reusing a helper. Copy a principle, not the entire instrument.

| Reference | Use | Limits |
| --- | --- | --- |
| [Electrical overview](../../the-bunker-game/ui/electrical_overview.gd) | Authored section dependency keys, four contiguous geometry ranges, coherent deferred preparation, exact layout equality, original native fallback, separate direct text and effects | Specialized complex schematic; four regions and Electrical's dependency keys are not universal |
| [Service Center](../../the-bunker-game/ui/service_center_page.gd) | Five authored structural regions and independent overlays; nineteen retained logical composition fragments; inherited transform; shared exact fractional gauge mask | Reuse only matching fragment inputs, preserve ordered cold source and independently validated command bindings; no forced prepared triangles or raster caching |
| [COMMS overview](../../the-bunker-game/ui/communications_overview.gd) | Ordered equipment/route/pair/register regions, independent matrix and byte-progress surfaces, local prepared readouts, fixed artwork/style reuse and independent RF/traffic effects | Preserve painter order; isolate matrix category-state, readout and progress-fraction invalidation from equipment and selection; exact observations still govern controls |
| [NETWORK / remote map](../../the-bunker-game/ui/network_page.gd) | Retained backdrop, independent ground/orbital marks, prepared ordered visible-edge inventory, coherent hit directory and bounded traffic candidates | Distinguish pan-dependent and fixed coordinates; keep hit preparation coherent; traffic keys derive from observed valid directed routes, not speculative graph state |
| [Logistics MAIN](../../the-bunker-game/ui/logistics_page.gd) | Independent header, retained schematic and register text, fixed guideways/artwork and bounded physical/abstract effects; native hit controls | No navigation footer; maintain fitted transforms and actual reporting/custody gates |
| [Reclamation](../../the-bunker-game/ui/reclamation_page.gd) | Native grouped schematic and lamps; eleven ordered register sections; bounded motion | Section inputs drive invalidation and actual drawing; preserve group order, overlap guards, exact progress and independent telemetry |
| [SAT-CTRL](../../the-bunker-game/ui/satellite_page.gd), [HF-CTRL](../../the-bunker-game/ui/hf_link_page.gd) | Retained static sky reference grid; exact path-visible key; idempotent meter/style updates | Preserve time-dependent forecasts and command eligibility independently of visual equality |
| [DATA](../../the-bunker-game/ui/data_page.gd) | Per-publication detached ID/count index, filtered-order cache, stable native row/reader updates and bounded styles | Preserve record identity, expiry, unread state, scroll, sorting and held commands; cache only view projections, not authoritative records |
| [StrokeBatch](../../the-bunker-game/ui/stroke_batch.gd) | Consecutive compatible ordered stroke/outline runs | Style, AA, width, transforms and intervening commands are barriers; no global sort |
| [PreparedStroke](../../the-bunker-game/ui/prepared_stroke.gd) | Guarded AA stroke/circle/authorized shape conversion, exact ordered run reuse, triangle-array plans | Pinned Godot Compatibility semantics; native fallback for unsupported primitives, no general tessellator; measure actual backend costs |
| [GaugeBatch](../../the-bunker-game/ui/gauge_batch.gd) | Explicit span validation, guarded projected gaps, source/provenance remapping | Not general rectangle reordering; respect unsupported projection, snapping/MSAA/embedding and low-density fallback; headless cannot certify real projection |
| [PresentationResources](../../the-bunker-game/ui/presentation_resources.gd), [palettes](../../the-bunker-game/ui/palettes.gd), [MFD shell](../../the-bunker-game/ui/mfd_shell.gd) | Bounded immutable reuse, shared font, idempotent palette application | Never share mutable per-instrument state or mutate a shared style/font in place |
| [Interface smoke tests](../../the-bunker-game/tests/interface_smoke.gd) | Source/plan equivalence, actual affected regions, lifecycle and command regression patterns | Headless tests verify logic and accounting, not visual/GPU parity |
| [Simulation profiler](../../the-bunker-game/simulation/debug/simulation_profiler.gd), [report](../../the-bunker-game/simulation/debug/profile_report.gd) | Opt-in scoped timing, frame gaps, preparation/region/submission evidence | Scope CPU work is not GPU time; keep measurement overhead off ordinary path |

Distribution retains its existing cached implementation. The PR #77 production patterns above are implemented and covered by focused headless regressions; graphical acceptance on the cyberdeck is deferred. Inspect current code rather than starting from scratch. [Communications follow-up guidance](../../COMMUNICATIONS_SYSTEM.md) and [Logistics specification](../../LOGISTICS_SYSTEM.md) describe their owning contracts.

### Shared instrumentation replay

The [visual language](../../VISUAL_DIRECTION.md#tactile-instrument-language) owns component appearance; the [COMMS overview](../../the-bunker-game/ui/communications_overview.gd) is the first compact production pilot. Use [instrument_typography.gd](../../the-bunker-game/ui/instrumentation/instrument_typography.gd) to prepare explicit formatted numerical/conventional/status fields. In the accepted visual convention, segmented runs are reserved for dedicated recessed measurement windows; ordinary inline numeric values use conventional text runs. Do not auto-convert arbitrary digits or frame every numeric field. Retain current layouts on the owning instrument, keyed by displayed fields, size, available geometry, role and display mode; apply palette tint on replay. Paired DEL/REQ uses common size/fit and right alignment of a centered numerical block. Recessed windows reserve printed legend space independently of numeric layout and center vertically on fitted digit height. Retain stable geometry across values and fallback states. Prepared layout reuse avoids repeated measurement, not draw submission or GPU work.

Compact glyphs below the larger-digit threshold use integer screen-pixel cells and advances only with suitable positive axis-aligned transforms and adequate projected pitch. One core texture-region submission per numeral avoids independently rasterizing thin bars; an optional second submission replays a cached one-pixel LED halo beneath the core. The alpha-mask atlas contains all digits, a ghost row and a padded halo row derived only from lit pixels; reuse palette-independent resources per CanvasItem, bounded to eight metric entries. Larger glyphs and unsuitable transforms retain the native fallback. Keep nearest filtering for compact display surfaces and redraw on relevant transform changes without polling or re-preparing unchanged semantic fields. Do not globalize mutable view caches, add shader/renderer modes, or use stale pixel metrics after resizing. Preserve native-label geometry, input transparency and held-command dispatch; command appearance alone must not create another binding. Headless checks of masks, field fit, retention and geometry do not certify rendered pixel consistency or target FPS. Inspect the live display and workshop at actual scale. The COMMS iteration exposed uneven independently rasterized bars at base resolution; use the existing masks instead of reopening the geometry/segment-gap experiments without new evidence. Shared painters for compact cap, lens, faceplate and progress remain appearance-only. Preserve native command binding, natural regions, change-driven redraw and bounded resource ownership; do not introduce new surfaces merely for decoration. See the [adoption workflow](../../VISUAL_DIRECTION.md#shared-implementation-and-adoption-workflow).

### Geometry fidelity

Preserve painter order, exact coverage, line width and AA, transparency/blending, masks, transforms, glyph/text legibility, artwork and meaningful visual hierarchy. Native hairlines, wide AA lines, circles, polygon fills and rectangles do not necessarily share engine behavior. Only batch consecutive compatible commands or reorder with explicit authored provenance and proven equivalence. Do not infer safety from color or primitive type. A mask/background can intentionally cover previously drawn wiring. Fractional scale and projected segment gaps matter: a logical-size gauge that looks equivalent at desktop resolution may not be equivalent on the cyberdeck. Inspect the pinned engine/source and fallback rules when extending specialized primitives; retain original source and regression references. No new AA/filter/quality downgrade to get a performance number.

## Avoid rediscovering these traps

| Investigated approach | Lesson for new work |
| --- | --- |
| Repeated resource creation, then shared offscreen target/bridge (archive §§2–8) | Asset reuse is sensible, but viewport pooling did not resolve the freeze; direct bridge merely moved the apparent stall and returned to softer graphics. Do not hide a stall behind stale/blurred content, arbitrary delay or forced synchronization. The exact GPU/driver mechanism was not established. Corrected-density raster caching and measured warm-up remain conditional alternatives, not disproved techniques. |
| Native vs cached, category omission and resolution audit (§§9–14) | Native clarity/entry improved while settled headroom initially worsened. Omission changes batching/overdraw; savings cannot be added or treated as permission to remove content. Report actual transforms and settings, not assumed framebuffer density from texture size. |
| Primitive conversion (§§15–31) | Simple batching substantially helped Service but not Electrical initially; specialized mixed shapes and gauges helped Electrical. Fewer script calls are not equivalent to fewer actual draw calls. Stop when marginal gain or fidelity risk no longer justifies complexity. |
| Narrow text path (§§32–34) | Isolated partial path worked in tests but no partial passes occurred in live comparison due to coalescing/full dominance. Prefer naturally independent dependencies rather than elaborate invalidation flags without demonstrated need. |
| Section retention, prepared reuse and fill-only overlay (§§35–39) | Source collection and preparation savings were distinct, not additive. Only 1/30 noninitial changes was fill-only in the tested interaction workload; extra Electrical fill layer deferred. Reassess if a future workload materially differs. |
| Retained mesh resources (§§40–44) | Useful conditional reuse; construction tails and broad updates can offset gains. No universal superiority, no need to reimplement comparator by default. |
| Synthetic scale, ROW and EQUAL (§§45–53) | Local changes benefit from actual retained displayed regions; broad changes and visible density remain costly. Exact layout equality avoids duplicate populated work without weakening lifecycle guards. Detached fixture isolates presentation, not real live cost. |
| Active fixture and live integration (§§54–60) | Retained animated markers can avoid structural/text redraw, but have nonzero frame cost. Verify in real instruments. Tooltip removal was an owner UI decision, not proof of the hover symptom's cause. |
| Primary acceptance (§§61–62) | Laptop/desktop results guide engineering, but real ARM64 export matters. Subjective acceptance does not prove uncapped headroom, all palettes/resolutions or independent 5x stress. |

## Applying the guide to different feature sizes

These are illustrative engineering choices, not approved gameplay designs.

- **New dense thermal or life-support schematic:** follow both the [simulation development contract](../../ARCHITECTURE.md#simulation-development-contract) and this guide. Identify authoritative model advancement separately from display cadence. Design natural ordered sections and stable readout/interaction/effect boundaries immediately; choose batching or specialized gauge preparation only for geometry that benefits and satisfies the helpers' assumptions. Verify local and broad changes, command/fault behavior and visible motion at 1x/5x.
- **New warehouse register or ordinary settings panel:** start with standard controls and focused detached readings. Update changed values without rebuilding controls, focus, selection or scroll state unnecessarily. Inspect list size and publication cost before considering virtualization or custom drawing. No regional geometry framework or historical benchmark suite is needed simply because the feature belongs to a complex subsystem.
- **Existing COMMS or NETWORK extension:** start from current [COMMS](../../the-bunker-game/ui/communications_overview.gd) and [NETWORK](../../the-bunker-game/ui/network_page.gd) layers and signatures. Keep ground-relative panning, fixed orbital coordinates, route marks, labels, selection/hit geometry and traffic independent where their real dependencies allow. Preserve valid input mapping during pan/zoom/layout; do not rebuild terrain on every moving marker. The owner-specific [communications guidance](../../COMMUNICATIONS_SYSTEM.md) takes precedence. PR #77 laptop evidence shows reduced combined drawing work, but not controlled per-instrument FPS gains; see the [technical baseline](../../TECHNICAL_BASELINE.md#existing-instrument-alignment--pr-77-2026-12-04).

### Diagnose an existing performance problem before choosing a remedy

Identify whether the symptom is cold/repeat entry, settled frame cost, publication/command tails, pointer interaction, continuous motion, or simulation cost. Establish a comparable baseline using the existing profiler and actual symptom reproduction; inspect current layer structure, update frequency and ownership before proposing changes. For entry stalls distinguish synchronous construction, deferred composition and frame gaps; small script times do not exclude unmeasured engine work. For local-update spikes count changed vs rebuilt sections and actual submissions; for steady rendering inspect real visible workload and backend counters rather than assuming fewer callbacks improve GPU cost. For broad transitions measure the whole affected path, including any moved work. Change one material factor at a time where practical, verify fidelity and lifecycle, and keep only useful complexity. Escalate from simple fixes to experiments only when evidence warrants it. Do not revive the historical renderer menu or fixture just because it existed. PR #77 also illustrates why input-device and editor/engine reproduction should precede expensive renderer ablation: a touch-only Windows stall reproduced in the editor and an unsuccessful game-side mitigation was reverted. Compare whole paths when preparation moves between scopes; a lower draw time alone is insufficient.

## Verification from the first implementation

For substantial features, choose a proportional subset of these checks based on risk; cover impacted behaviors rather than mechanically running every historical test.

- **Correctness:** cold source/plan vs retained output and ordering; expected changed and untouched regions; native fallbacks, actual layout changes and equivalent notifications, zero/hidden/detach/reentry, rapid page transitions; exact partial/full/empty gauges if applicable; unchanged command identity and held-command rejection; unavailable readings, fault/repair, thresholds, pause and 1x/5x behavior as relevant.
- **Rendered behavior:** primary 1024×600, laptop 1366×768 and desktop where material; check fine lines/gaps/AA, text, art, clipping, palettes, pointer movement, hover/selection, valid operations, entry/reentry, resize and animation. Normal exported-build cap and VSync matter; uncapped tests expose headroom.
- **Performance:** separate idle/steady, cold/repeat entry, text-only/local changes, broad transitions and representative active motion. Compare same state/revision/host/settings and effective path, similar event counts and duration; keep controlled workload detached if it would otherwise mutate a real session. Scale realistic density and simultaneous changes, not merely meaningless overdraw. Measure tails and maximum frame-start gaps as well as median, not just FPS.
- **Attribution:** use existing profiler first, add bounded capture-only scopes only for uncovered material cost; keep synchronous begin/end balanced, resolve live capture at deferred execution, no capture retained after stop. Distinguish authoring, preparation, resources, actual submission, engine/GPU/pacing. Do not sum nested timings, confuse empty/fallback callbacks with populated replay, count reused resources as avoided submissions or infer physical GPU timings from script scopes. Normalize comparable totals by workload/duration and repeat close/anomalous results. No hardware timing gate in CI.
- **Delivery:** report exact tested revision, workload, hardware/settings, actual results and unverified assumptions. Preserve selected reports under [benchmarks/results](../../benchmarks/results/README.md). Headless correctness is necessary where relevant, not graphical certification; use targeted actual hardware verification for material decisions.

## Research lookup (on demand)

The [complete historical archive](../research/PR75_RENDERING_INVESTIGATION.md) preserves the reasoning and engine-source links, raw capture references, rejected options and prior CI corrections. Its opening handoff and old menus are historical, **not** instructions for current builds. Numbered sections:

- §§1–14: navigation stalls, cache/bridge, native tradeoffs, resolution and category isolation, basic batching.
- §§15–31: pinned native stroke coverage, Compatibility backend, circles, gauge spans, arrows and authorized backgrounds.
- §§32–44: invalidation, authored section retention, preparation and resource lifetime/reuse.
- §§45–55: detached workload construction, locality, equality-aware entry, animation and broad-update limits.
- §§56–62: live Electrical/Service integration, hover decision, owner acceptance and consolidation.

The [PR #77 alignment record](INSTRUMENT_ALIGNMENT_PLAN.md) preserves the later implementation review, rejected touch mitigation, evidence, and deferred target acceptance checklist. It is historical except for its explicitly labeled resumption section; obsolete benchmark plans are not current instructions.

The final production selection/cleanup is recorded in the [technical baseline](../../TECHNICAL_BASELINE.md#rendering-investigation-findings), not in those historical experiment plans. Investigate again only when a new workload, engine/backend change or measured regression makes it useful.
