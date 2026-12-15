# Can we afford to draw the whole interface every frame?

**PR #99 · Research checkpoint · 15 December 2026**

Game baseline [b45bb6a][game], Godot [4.7.2-stable][godot]. The branch starts with identical game code. These are testable proposals. The [presentation contract][contract], [rendering guide][guide] and accepted native and baked paths remain in force.

## Recommendation

**Measure the cost of the same pixels in three representations before building a cache system.** Keep Godot, Compatibility, GDScript and native controls for the experiment. A substantial part of the laptop cost is plausibly the repeated processing and submission of a fragmented drawing sequence. The evidence supports investigating this first. It cannot yet tell us the share due to Godot, ANGLE, the graphics driver, GPU work or waiting.

1. **Run one short representation test.** Compare production COMMS with one frozen image of that exact frame, then with the same image divided into 1,920 rectangles. Force those rectangles into either one batch or 320 batches without changing their pixels, texture, nodes or order. This measures the practical floor in this application and separates the price of many submissions from the price of many cheap shapes.
2. **Only pursue the cost that is large.** If the rectangles are cheap together and expensive apart, make contiguous runs of compatible drawing commands a serious competitor to runtime caching. If even the grouped work is expensive, or the real scene remains much slower than the fragmented rectangles, removing whole sequences has more potential. Test one real layer before generalizing either finding.
3. **For that layer, try one opaque backing with native foregrounds.** A second view of the existing canvas can capture an ordered part of it on change. Leave the painters, controls, font sizing, selection and layout in the root window. Never send live pixels through the CPU. Measure navigation and the frames that change the backing as carefully as the cheap frames between them.

My earlier suggestion of broad runtime raster caching was premature. A high cache hit rate tells us how often work could be skipped. It says nothing about how expensive the skipped work is, what replacing it costs, or whether the expensive frames occur exactly when the player clicks. In particular, COMMS equipment may be very stable **and too small a share of the total**. The first experiment can rule out a large engineering effort.

**What would count as substantial?** A steady 45 FPS corresponds to 22.22 ms per frame. Getting to 60 needs 5.56 ms back, or 25% of that interval. Reaching 12.5 ms would leave about 4.17 ms for additional work at 60. Use measured frame intervals and tail distributions for decisions. These examples express ambition, with no new shipping threshold.

[Evidence](#what-the-game-already-tells-us) · [Engine](#where-the-time-can-go-in-godot) · [Prior art](#what-transfers-from-other-renderers) · [Local probe](#what-actually-changed-on-comms) · [Test 1](#test-1--same-picture-different-work) · [Test 2](#test-2--one-real-layer) · [Rollout decision](#what-would-generalize)

## What the game already tells us

**Measured on the N4200 / HD 505 laptop.** Read across each row. Workloads, revisions, enabled banks and sessions differ between rows. These numbers cannot be chained to predict today's production FPS.

| Question | Existing result | Consequence |
| --- | --- | --- |
| Is the machine simply limited to ~45 FPS? | In one [shared-shell comparison][shellrun], baked candidate live 1× repeats gave MAIN 83.06 / 80.54 FPS at 116 canvas draws, Electrical 59.14 / 57.09 at 264, COMMS 47.35 / 47.70 at 322. | The same executable and window can present much faster. MAIN still has its own content and the common shell. It is an imperfect floor. |
| Is station simulation the leading steady cost? | In the [matrix comparison][matrixrun] with static artwork enabled, standard live versus frozen with matrix replay averaged 46.61 vs 47.89 FPS. Mean of the two pass medians was ~20.87 vs 20.67 ms, mean of p99s ~41.93 vs 28.26 ms. Frozen had zero advancement and publication. | Similar typical cost survives freezing. Live work can still dominate bad frames. Each pass has its own distribution. The difference cannot isolate simulation time. |
| CPU or GPU? | An older [frozen sampled run][sample] used ~98.3% of one core at 49.34 FPS and averaged 49% on the process 3D engine. [Viewport measurements and limits][cpu] show CPU-side elapsed time moving with frame time. | Strong reason to test CPU and driver submission. Busy time can include waits. The GPU counter is neither bandwidth nor a synchronized GPU duration. |
| Where was the expensive art? | [Older reversed omissions][omit] gave ~36 FPS full, ~62 without instrumentation, ~43–44 without body, ~36 without antenna art and ~113 shell alone. | A striking illustration can be cheap. Replacing only the body could leave most cost intact. Omission changes the image and batching. Savings overlap. |
| What did baking buy? | [Independent standard live comparisons][banks] gave static 428 → 393 draws, 30.56 → 34.81 FPS. With static fixed, matrix 393 → 345, 41.01 → 46.61. Compact caps removed 912 primitives at 393 draws, 41.12 → 40.81 FPS. [SAT][sat] static added ~38–41% over compact. | Removing repeated state changes looks productive. Removing primitives inside an already cheap run can fail completely. Neither observation isolates draw cost. |
| Can animation improve without reducing draws? | [DATA Software][software] active 1× rose 41.84 → 56.82 FPS, p95 fell 34.50 → 21.76 ms at 221 → 222 draws. Active 5× rose 39.59 → 52.51. [NETWORK][network] improved frozen 41.60 → 47.68 with masks and ordered runs at unchanged primitives. Separate 5× scoping found ~44.69 ms of publication vs 10.18 ms of station step per simulated second before the follow-up. | Command replacement, synchronous presentation work and steady submission are distinct. A faster compositor will leave unnecessary publication and rebuild work in place. |
| Did runtime caching already fail? | [Electrical comparison][pr75] CACHED vs REGION median 15.64 vs 19.10 ms, p99 40.16 vs 32.41, first entry max gap 404 vs 151 ms and repeat 267 vs 117. Different live captures. [The shared target and bridge][bridge] still hitched and looked softer. | An idle win with a worse first action is a loss. Pooling alone has already been tried. The new proposal changes capture ownership, projection and submission on a miss. It still has to beat these objections. |

The exact cost of **current combined production** remains open. The [screening fixture][fixture] makes COMMS production conditional on an explicit argument. Bank-local comparisons and [activation checks][accept] answer different questions. Correct the baseline once as planned. Preserve the earlier negative results on [small reorders, glyph packing, driver choice and separate threading][history]. Ten fewer draws and 44 fewer instances gave ambiguous results. Requested GL fell back to ANGLE. Separate rendering crashed at initialization. None is a useful rerun here.

## Where the time can go in Godot

**Source-verified in ed1daf0bf.** The relevant path is the GLES3 Compatibility canvas renderer, including on the Windows ANGLE route. The project also names D3D12 for RenderingDevice. The [active Compatibility method][project] uses a separate path.

1. **Retained commands.** [`queue_redraw`][queue] coalesces requests. The [deferred callback][callback] clears old commands when dirty, establishes text oversampling, issues the draw notification and signal, then calls the script painter. A stationary control may do none of this on the next frame.
2. **Repeated playback.** Each rendered canvas still [traverses visible items][cull], computes order, clipping, transforms and modulation, and [collects commands into batches][record]. For non-web builds it maps a buffer, copies instance data and unmaps it. The [instance struct][instance] is 128 bytes. A native list of 1,920 ordinary rectangles means 240 KiB of instance data per playback even when its script never runs again.
3. **Batch boundaries.** The renderer looks at the current run in painter order. [Clip owner and material][record], [filtering, repeat, lighting, blend, item color, command type and texture][rect] can divide it. Ordinary RECT color is multiplied into instance data. Crucially, `blend_color` starts at `final_modulate` and is compared even for normal MIX. Alternating item-level tints can split an otherwise identical run. Moving an equivalent tint into the draw command may preserve it. This is the basis of the controlled test below.
4. **Submission.** For a [RECT, polygon or primitive batch][submit], the [attribute setup][attrib] programs slots 8 through 15. Each gets an enable, a pointer call and a divisor. That is **24 GL entry calls per such batch** before counting the draw, bindings or other state. At 320 such batches the loop alone issues 7,680 calls. This is source arithmetic, neither a trace of COMMS nor 7,680 GPU operations. [ANGLE's D3D11 code][angle] illustrates dirty tracking and translation of active vertex attributes. It can eliminate redundant work. The exact bundled ANGLE version and cost per call are unknown.

**Consequences for instrument authors if confirmed**

| Authoring operation | What survives into Compatibility | Useful alternative |
| --- | --- | --- |
| Ordinary non-AA filled rectangles or atlas regions | Compatible adjacent RECTs can span items. A solid rectangle and a textured one normally differ in texture. | Use one real atlas RID including a padded white patch for solid fills and existing ink masks. Use per-command tint, consistent filter and material where visually equivalent. |
| A typical unfilled `draw_rect`, even a thin border | [Five-point polyline][outline] → [CommandPolygon][polyline] → [independent batch][polygon]. One outline can interrupt two large runs of fills. | Where exact, emit a border in the same quad vocabulary. Leave hairline, AA and corner-sensitive paths native unless verified. |
| Separate polygons, triangle arrays or `draw_mesh` per symbol | [Triangle arrays][triangles] are also polygons. Mesh and MultiMesh commands create boundaries. [Primitive commands][polygon] can group compatible point counts. | Build **one** indexed array per compatible run if quads are insufficient. Instance many copies of one moving shape in one MultiMesh. Avoid a mesh per control. |
| More Controls, fewer Controls, direct RenderingServer commands | The same resulting command stream still goes through the canvas backend. A [CanvasGroup][groups] can introduce backbuffer work during rendering. | Use nodes for lifetime, input and independent updates. Measure the resulting runs. A group or a lower-level call alone does not provide persistent pixels. |

**A reason to limit offscreen passes.** The [canvas entry][fence] checks a rotating instance buffer fence. An unsignalled recent slot can [grow the buffer pool][allocate]. An older one can request a wait of up to 100 ms on this path. [Rotation][rotate] happens per canvas render invocation, so another active canvas can advance it again within a frame. The [default][defaultbuf] is [three initial 2 MiB instance buffers][buffers] plus state and light buffers. This pool is shared across viewports. Neither the wait nor pool growth has been observed in a laptop trace. Do not attribute a historical 100 ms gap to the matching number.

## What transfers from other renderers

**Published reports and designs.** These are reference points for mechanisms and attainable classes of work. I found no controlled N4200 / HD 505 ANGLE result for a comparable instrument display that would support an FPS promise.

| Reference | What worked or failed | Relevance here |
| --- | --- | --- |
| [Godot benchmark run 4d10419ca][bench], Rendering columns | On Fedora, i5-12400 / UHD 730, 10,000 Sprite2Ds report 0.78 ms render CPU / 3.78 ms GPU. 10,000 shapes drawn once report 2.99 / 14.54 ms, redrawn every frame 2.84 / 14.86. | Simple repeated sprites can be extraordinarily cheap. Recording shapes once still leaves real playback cost. Different hardware, content and benchmark renderer context. Each column measures only part of a frame. |
| [Godot issue #117312][issue] and [#104194][mobile] | A macOS reproduction reports ten rectangles in one draw but ten simple meshes in ten draws. Mobile reports around the 4.4 batching change show very different device responses to mitigations. | The pinned code independently explains the mesh result. The Android discussion includes RD-specific costs and extreme viewport counts. It cannot diagnose Windows GLES3. |
| [Factorio rendering investigation][factorio] | Resizing a streaming buffer caused hitches. Larger queued runs helped CPU submission. Geometry shaders slowed older machines. A frozen ~25,000-sprite test showed little improvement on some integrated GPUs. | Copy the controlled frozen-frame idea and bounded allocation. Godot already streams instance buffers. A custom engine or smaller payload is no guarantee on integrated graphics. |
| [Qt Quick renderer][qt], [layer costs][qtlayer], [Unreal Slate][slate] | Qt atlases allow different pictures to batch. Qt warns that layers break batching. Slate distinguishes retaining widget work from flattening children into a render target and flags high repaint cost. | Try compatible runs first where feasible. Retain the pixels of a few costly, stable ranges. A texture per widget recreates fragmentation. Avoid frame-rate division on animated elements. |
| [Android display lists and layers][android], [Dan Lew's three-way Galaxy Nexus experiment][dan] | Transforming a stable texture improved animation. Invalidating the parent during animation lost much of the benefit. | Move a stable part of the DATA arm if needed. A moving child is a reason to keep its parent backing independent. |
| [Mozilla WebRender picture caching][moz], [clip failure investigation][mozclip] | Grouping by useful pictures can avoid repainting static content. Discovering layers dynamically, creating them and accounting for complex clip hierarchies carries substantial cost. | Use the game's authored spans and known dependencies. Avoid a general display-list differ, automatic tiling or a per-frame scene scan. |
| [Qt for MCUs hardware layers][mcu], [Khronos attachment measurements][khr] | A display controller can combine independent planes. In a separate Vulkan sample, skipping an unnecessary color load saved ~600 MiB/s of external reads. | The structural split transfers. Ordinary Godot viewports are GPU render targets, without free display-plane composition. Preserving and patching old contents can cost bandwidth, especially on the Mali target. The Vulkan number is illustrative. |

**Assessment.** This is a surprisingly expensive way to show a mostly still picture compared with our own MAIN and shell controls. A few hundred heterogeneous state changes on a low-power CPU are a different workload from thousands of compatible sprites. There is no evidence of a fixed Godot ceiling around 45 FPS. There is also no basis for calling the observed cost an engine bug. The best comparator is this exact artwork on the same laptop.

## What actually changed on COMMS

**New local diagnostic, 8679c9b, official 4.7.2, headless.** I counted frames with at least one `CanvasItem.draw` signal on the initially registered descendants. Each column counts a frame just once if any member redrew. **These counts measure painter activity only.** No real framebuffer, production baking or hardware throughput was available.

| 600 fixed 1/60 s steps per row | Whole COMMS page | Page excluding TrafficEffects | OrderedBody | TrafficEffects subtree |
| --- | ---: | ---: | ---: | ---: |
| Idle 1× | 10 | 10 | 1 | 0 |
| Idle 5× | 50 | 50 | 0 | 0 |
| Dual query 1× | 157 | 10 | 0 | 150 |
| Dual query 5× | 105 | 50 | 0 | 65 |

Reproduction recipe for the observation, if needed. Start `main.tscn` at 1366×768, SAT-01 selected, FPS overlay off, physics processing off on the session. Settle ten process frames. Record by process-frame index, call `advance_realtime(1.0/60.0)` once per step at the indicated rate, advance one process frame. Run the rows in order after the frozen control. Use `--headless --fixed-fps 60` only for this diagnostic. Never use fixed FPS for the throughput tests. Before traffic, assign HF-01 / VHF-01 to NET-01 / NET-02 respectively, connect both to their initial DAT-01, advance three seconds, settle six frames. Issue both accepted queries before each traffic row and settle three frames. The jobs finish sooner at 5×. These figures describe a burst. The page excludes the shell. Frozen control 120 steps had no draw signals. Selecting HF-01 changed two equipment painters in one frame. Explicit route and header redraws were detected.

A second run added visibility signals and snapshots of transforms, visibility, modulation, sibling index, z and control size. Body unions stayed 1 / 0 / 0 / 0. Traffic had 117 and 65 steps of sampled property changes in the active rows. The [traffic glyphs][traffic] can move without replacing their drawing commands. **Never infer pixel validity solely from draw signals.** Headless native paths, newly added children, resource edits, shaders, fault states and different fixtures can all change these results.

With `1 << 17` as an isolated test bit, a disabled child SubViewport sharing the root World2D and a masked body, the body still returned the root Window as its viewport. Matching final transforms gave scales (1.280225, 1.28) in both views. Two separate synthetic click pairs delivered through `root.push_input` at HF-01 then SAT-01 selected the correct devices. This verifies scene ownership and a real hit path only. No offscreen image, actual ordering, GPU cost, pressed appearance or full input parity was verified.

## Test 1 — Same picture, different work

**Question.** How much of today's cost can be removed by changing representation? Of that opportunity, how much is consistent with ordinary batch fragmentation? Use one fixture with four treatments.

**Harness.** Extend the [existing shared comparison][fixture] and [Windows runner][runner] in an opt-in research mode. Use a single revision, standalone 4.7.2, verified actual ANGLE D3D11 / Safe, amber, fullscreen 1366×768, foreground, overlay off, uncapped and VSync off. Record build kind, actual driver, physical and logical sizes, transforms, settings, revision and fixture identity. Restore preferences. The current fixture needs `--comms-production` passed through to the game in the COMMS tier. Run test mode only for harness checks. Keep commissioned network, standard COMMS and SAT-01 fixed. Confirm production shell **12/12** and COMMS **20/20** on the laptop at both boundaries, including grouped foreground eligibility. Keep controls, scripts and state alive in every treatment. Reuse a short production live sample as context. The ceiling comparison itself freezes station, publication **and all visible time dependence**, including shell animation. Verify two separated production frames agree before proceeding.

| Mode | Work submitted for the frozen image | What the difference measures |
| --- | --- | --- |
| A · Production | Exact ordinary window | Reference. Record real draws, objects and primitives. |
| F · Flat | One full-size opaque texture, one RECT | A − F estimates avoidable steady time in this scene. F includes game loop, window, presentation and a textured draw. It is an empirical reference, never a theoretical hardware limit. |
| G · Grouped | 320 adjacent items × 6 disjoint RECTs, same texture, expected ~1 draw | G − F measures the combined cost of traversal, instances, vertex work and extra edges at low draw count. |
| S · Split | Same items, same 1,920 RECTs and texture, expected ~320 draws | S − G estimates sensitivity to batch breaks and associated state setup with color output, coverage and ordering fixed. It includes backend and GPU consequences. |

**Implementation details**

1. Borrow [`_compact_frame`][capture] for preflight only. After `frame_post_draw`, read the settled root image once, require image dimensions equal the physical window, check opacity, upload to one ordinary RGBA8 ImageTexture without mipmaps. Keep it resident across all modes, including A. No readback, file IO, image comparison or per-frame rebuild during sampling. Never sample the live root attachment into itself.
2. Use a test-only sibling on the same canvas outside the application subtree. Park the app behind an excluded visibility bit in F/G/S, retaining native state and processing. Check for other top-level canvases or overlays. Replay under inverse effective projection, nearest filtering, neutral ancestry, no clipping or lights. Use the same image and phase in each mode. Verify the approved framebuffer comparison on every representation. A flipped, blurred, shifted, clipped, double-painted or changing reference invalidates the run.
3. Divide the physical image into 60 columns × 32 rows using integer endpoints `floor(i * extent / count)`. Arrange into 20 × 16 groups of 3 × 2 cells. One plain Node2D per group, six `draw_texture_rect_region` calls with identical source and destination pixel rectangles. All cells together cover every pixel once. Set transforms once. No material, individual clip, per-item shader or unrelated state changes.
4. In G, use white item and command colors. In S, for every other group in **actual traversal order**, use `self_modulate = Color(0.5, 1, 1, 1)` and command tint `Color(2, 1, 1, 1)` on all six rectangles. Other groups stay white. The [culler][finalcolor] and [ordinary RECT path][rect] multiply to exactly white in float, while the item color forces a batch boundary. This trick is diagnostic only. If the observed counts or colors disagree, reject that pair. An alternative is alternating two identical resident texture RIDs, labelled as **including texture switches**. Keep the second texture resident in both cases.
5. Preflight identical output, expected draws and near-zero residual work. In G and S the [RECT counters][submit] should add exactly 1,920 objects and 3,840 primitives each. Record and explain any fixed overhead. Explicitly label the source as parked in F/G/S. Coverage metadata for the retained source alone cannot prove it was submitted. Require production counts to return after restoration.

**Sampling and interpretation.** One invocation, e.g. A F G S then S G F A, ~1 s warm-up and 5 s timed per block. Preserve individual pass results, frame-start p50/p95/p99/max, total frames and elapsed time, actual drawn frames, counters, frozen invariants and start/end coverage. Start without tracing. Use existing optional CPU/GPU sampling only if it resolves a decision. A short p99 represents very few observations. Repeat only a decision-changing close or anomalous pair.

For each pass use median frame milliseconds. Let `D = A − F` and `J = S − G`. Compare both directions and the drift of repeated controls. Treat differences comparable to drift as unresolved. The contrasts compare whole workloads. Adding them would double-count costs.

| Observation | Action |
| --- | --- |
| F itself near A, or too slow for meaningful headroom | Stop the interface rewrite. Confirm actual presentation settings, duplicate rendering and build type. If necessary use a single clear-only diagnostic to distinguish a textured pass from fixed loop/present cost. Investigate backend or frame pacing only with this evidence. |
| D large, G close to F, J large relative to D | The machine handles many compatible quads. Prefer a run-based representation where many existing barriers can really be removed. Use the conditional pilot below. |
| D large and G costly, or S still much faster than A | The simple split cannot explain the total. Real clips, textures, polygons, material switches, overdraw and scene work differ. Prioritize Test 2, which removes most of those together for a real span. |
| D large but J small | Reject draw-count-only work. The artificial split does not exercise texture changes, polygon uploads or deep clip trees. Test 2 can still win. |
| Frozen good, live poor | Separate affected ticks and animation rebuilds in existing scopes. Do not prescribe raster retention for a publication spike. |

**Conditional direct pilot, only on the strong J branch.** Look at the actual residual draw count for a large contiguous bank using one untimed omission or the child counters in Test 2. Estimate scale with `J / (draws_S − draws_G)` times removable boundaries. This is a plausibility check, never a portable cost per draw. For example, **hypothetical** J = 10 ms across 319 extra draws suggests that eliminating 50 similar breaks might recover ~1.57 ms. A 5.56 ms goal would need about 178 such breaks. If even the total eligible population falls far short, skip this conversion and test the backing. The [cap and face banks][banksource] are already grouped, so check before converting them.

For a large eligible span, take the existing [ordered painter data][draw] and emit compatible fills, ink-mask regions and exactly representable rules as tinted RECTs from a common padded white/mask atlas. Stop at a clip, incompatible sampling, text, blend, material, overlapping reorder or unsupported command. Preserve order and native fallback, including fine borders and font shaping. Compare **that same span** live and frozen to A under the checks below. Keep this as a competing approach only if it recovers substantial time at real density without bespoke redrawing of each instrument. If it wins enough, skip the cache. If parity needs an alternate font engine, many target exceptions or major restyling, stop. For a mixed signal, choose the backing test first. It also measures how much real work is available to remove in that span.

## Test 2 — One real layer

**Question.** Can we reuse a large piece of a real frame while the rest animates at full cadence, with the original input, pixel placement and response on the very first changed frame? This tests a different mechanism from the old geometry-only bridge.

### Choose an opaque prefix

Start with the [shell background and ConsoleFascia][shell] and the entire [OrderedBody subtree][body], including its behind-parent [static skins][skins]. In the local baseline the body was first through each parent up to the shell content. The only visible earlier shell siblings were the background and fascia. Recheck under production baking, including z, behind-parent children, clipping, top-level items and ancestor paint. Require that this is a single opaque beginning of the actual draw order. A whole-window backing here **replaces** the original background pass.

Leave [traffic and RF][traffic], later native labels, activity, [matrix skin and foreground siblings][matrix], [equipment banks][banksource], header, shell clock, execution, alerts, input and popups on their existing side of the boundary. Do not flatten everything except the particles. Traffic is below some controls. Replaying all static pixels first could put an arrow on top of a button. Selection, initialization, ice, faults and motion can all change the body itself.

### Capture existing commands without moving the controls

**Source-supported design, unproven graphical result.** The [compact guard][guard] requires the root Window. Reparenting painters into a SubViewport changes this eligibility, their oversampling context and potentially their input and sizing. Instead use [a shared World2D][world] to give a child viewport another view of the same canvas. [Culling][mask] rejects a masked parent before traversing its descendants. [GUI picking][picking] tests visible nodes, clipping, hit geometry and mouse filtering independently of that render mask.

1. In a test adapter, create one child SubViewport under the root Window, outside the application subtree, with no SubViewportContainer. Disable 3D and GUI input. Set `world_2d = root.find_world_2d()`, opaque background, clear always when updated, `UPDATE_DISABLED` initially. Check matching filtering, repeat, snapping, 2D MSAA and HDR. No separate scene, test painter or simulation copy. Limit this proof to the default canvas.
2. Reserve two unused bits B for the backing and R for replay. Save affected masks. Assign B **only** to the source items and their participating descendants. Add B alongside the original bits on shared paint-free ancestors. The child sees only B. The root sees ordinary items and either B for direct drawing or R for replay, never both. Set the input-transparent replay item to R only at the original prefix position, e.g. first child of the shell under neutral ancestors. Pre-record one quad referencing the stable child texture. A hidden or reparented source is unnecessary. Reject leaking ancestor paint, unclassified added children, an independent CanvasLayer, feedback into the child or an intervening live draw. Restore all masks on fallback, including original exclusions.
3. Match actual raster geometry. For this full-window trial set `child.size = root.size` in physical pixels after checking the reference image. Disable logical size override/stretch. Set `child.global_canvas_transform = root.get_final_transform()` and `child.canvas_transform = root.canvas_transform` on the shared default canvas. [The engine multiplies them][composition]. Check [the actual projected basis and origin][projection] for the source and draw the replay quad over the physical extent under inverse replay projection. A root [ViewportTexture size query][size] can multiply by stretch again. The local 1067×600 logical canvas already had slightly different x/y scales. Do not round it to a uniform 1.28, refit to logical dimensions or inherit the laptop's [specific −0.5 px bake correction][phase] for a new texture.
4. Dirty the backing from the existing [body invalidations][keys], fascia/background changes, actual skin installation or replacement, and geometry, palette, resource, visibility and order changes. For the proof, connect source draw signals as a conservative extra trigger and observe the few known transform/visibility owners. Increment a generation per change, coalesce to one request per rendered frame. Avoid cloning simulation state, polling every node or hashing all draw commands. If dependencies cannot be enumerated simply, keep that content live.
5. The [pre-draw signal][predraw] precedes renderer submission. All painter and layout updates must have settled before committing a generation. [Children render before parents][order], so an [UPDATE_ONCE][once] child can supply the parent's quad in the same frame. Check this with real pixels. The server resets once internally. [The node stores its own mode][mode], so explicitly reissue the setter on each miss. Treat post-draw as a submission boundary, never proof of GPU completion. No forced draw, synchronous wait or screenshot in the live path. [Non-swapping GL frame end][finish] can call `glFinish`.

Illustrative state machine, with all masks and the replay quad prepared before the decision point.

```text
on visible dependency change
    wanted_generation += 1

on frame_pre_draw
    if inactive or unready or order/projection/source changed unexpectedly
        select direct source, disable capture, invalidate resident generation
    else if resident_generation == wanted_generation
        select replay, leave capture disabled
    else
        submitted_generation = wanted_generation
        request child UPDATE_ONCE
        select replay for this parent draw

on frame_post_draw for a submitted capture
    if still attached and same lease, size, source and generation
        record submitted_generation as resident
    clear pending submission
```

An unavailable or unproven same-frame path must show the current native state. Do not display stale pixels while building a replacement. A generation mismatch stays dirty. Cancel on leave, restore native rendering before release, invalidate the lease on resize or re-entry and release references and connections on teardown. Check that the parent never samples an uninitialized or recycled texture. A second full paint on every miss would reintroduce the old bridge.

### Measure the amount saved and the bill for changing it

Use the same production fixture A and candidate C. First do a frozen warm hit and an isolated forced refresh with identical pixels. If warm C barely differs from A, stop here. Large F savings with small C savings implicate residual work or the price of compositing, even at a perfect hit rate. Check how many draws actually left the root. Do not respond by creating a viewport for every remaining control.

For a promising C, run one matched short sequence in both orders. Reuse the production live idle, then both radio queries at 1× and 5× with the same accepted commands and elapsed-state checks. Require observed moving frames, traffic start/end and matching publication counts. Report active-only intervals so a shorter 5× job cannot win by finishing early. Exercise HOME → COMMS → HOME → COMMS, one HF/SAT selection pair, a hover/press/release and a simultaneous change during traffic. Include a real body-changing operation or slew. Use a short deterministic invalidation burst on consecutive frames as a worst-case control if the operation rarely dirties the backing. Compare at matched state or animation pose, separate from free-running timing.

| Record | Why |
| --- | --- |
| Root draws / objects / primitives, child counts **on updates only**, requested vs rendered generations and reasons, direct fallbacks | [Per-viewport counters][counters] are reset while drawing. Compare with [whole-frame aggregation][totals]. A skipped viewport may still report its last draw. Check actual frame totals and the return to baseline. Never claim savings from moving the same work to another viewport. |
| Paired frame distributions, clean frames, dirty frames and following gaps, consecutive misses, navigation first/repeat, click to first correct rendered frame | Attribute allocation, warm hit, recapture and delayed stalls separately. Record the worst affected frame. Software frame boundaries give only a proxy for display latency. |
| First allocation and first use, bytes resident before/after, peak and repeat-navigation plateau, release on shutdown | Preallocation can move a hitch to startup. Charge it there. Preserve the cold case before warming any diagnostic textures. Run cold comparisons in fresh launches if needed. |
| First and settled output, same-frame changes, stationary edges during motion, actual device/command outcomes, input capture, BACK, modal ordering and masks after fallback | Use [existing acceptance patterns][acceptcode] in untimed checks. Require exact outside and the existing ≤1/255 per-channel standard where applicable. Log error locations and counts. Check plate highlights, one-pixel lines, digits, skin boundaries and ghost trails. Reject a persistent shift or stale frame. |

For a useful simple estimate use **arithmetic means** over comparable presented work. Let H be a clean hit, M a refresh including follow-on cost, N direct cost, and q the fraction of refreshes. Estimate `H + q × (M − H) + one_time_cost / frames_used`. With M > H the break-even fraction before setup is `(N − H) / (M − H)`. Assign following gaps once. If refreshes correlate with expensive simulation ticks, compare matched event windows and actual full runs instead. Never average percentiles with this formula. A positive mean saving cannot excuse a bad click.

**Suggested research gate.** Seek roughly a quarter less typical frame time at the reported starting point, or a clear route to that scale supported by remaining measurable work. Report the absolute ms left to 16.67 and 12.5. Require consistent direction above drift in active use, no new material navigation or input hitch, preserved cadence and fidelity, bounded memory and simple ownership. A tiny gain, miss storms, a parity exception per widget or an idle-only win ends the generalization effort. A large hit win with expensive bursts supports testing direct playback **during** frequent changes and recapturing only once stable, provided a stable boundary is already known. Avoid speculative caching heuristics.

### Resource budget and portability

The [ordinary GL target allocation][storage] uses four bytes per pixel for non-HDR color (opaque RGB10_A2 or transparent RGBA8) and four for depth/stencil, even on this 2D route. [Size][resize] and [transparency][transparent] changes can recreate storage. A SubViewport also [sets an initial size][create]. A persistent fixed size for one active screen limits churn. These are storage estimates, excluding driver alignment, pool growth, swapchain, extra buffers, copies, imported art and any diagnostic images.

| Target | One 4-byte image | One ordinary color + depth target | One uncompressed color read per pixel at 60 Hz |
| --- | ---: | ---: | ---: |
| 1366×768 laptop, ANGLE | 4.00 MiB | 8.00 MiB | 240 MiB/s |
| 2560×1440 desktop, GL | 14.06 MiB | 28.13 MiB | 844 MiB/s |
| 1024×600 ARM64 cyberdeck, GLES | 2.34 MiB | 4.69 MiB | 141 MiB/s |

The last column estimates scale. Actual bus traffic remains unmeasured. Texture caching, compression and tile storage matter. Prefer the opaque prefix first because it includes its own background, keeps the same target format where supported and avoids a second alpha interpretation. For a later transparent span use transparent black and [premultiplied replay][dist] for ordinary source-over, [verify blend behavior][blend] and allow for intermediate quantization. Destination-dependent effects, LCD blending, backdrop reads or masks can invalidate the whole equivalence. Stop on visual differences. Only crop after a win, translating the projection by the negative integer crop origin with conservative coverage. A smaller rerasterized window can change sampling and clipping.

## What would generalize

**Proposed authoring rule if measurements support it.** Keep one source painter per natural section and explicit visible dependencies. Choose how to replay the resulting work independently of how to update it. Native ordered commands remain the baseline. Use a shared atlas or one prepared run when state is compatible. Give a large expensive stable span an optional raster backing only when its hit saving, refresh behavior and ownership justify one. No second artwork definition, mandatory scene scan, target-specific layout fork or parallel input tree.

| Screen | Stable work worth costing | Work to keep independent |
| --- | --- | --- |
| COMMS | The tested opaque prefix. Later instrument faces only if order permits and measurements justify them. | RF waves and moving glyphs at original cadence and depth, changing readings, interactions and matrix transitions. |
| [Electrical][electrical] | Existing prepared structural regions with verified provenance. This is the best second instrument for testing transfer because of the earlier cache failure. | Existing [tail and dot MultiMeshes][particles], retained fault effects, live ink, switching, selection and maintenance overlays. No compositing scheme should repaint the board for a particle. |
| [DATA Software][arm] | Stationary housing and unchanged bays, respecting slot and media overlap. | Continue retained transforms for vertical travel, exact tip extension, grip and depth changes, y-dependent hub angle and drive telemetry. A rigid moving texture only makes sense if its own native submission remains expensive. |
| MAIN, NETWORK and future pages | Keep inexpensive screens simple. Prefer ordered native marks for frequently panned or zoomed content. A fixed side panel can qualify separately. | Map camera, paths and labels at the accepted scale, hit geometry, clock and live shell. Address synchronous publication separately. |

**Lower priority alternatives**

- A permanent whole-page screenshot, a cache per control and a generic dirty-tile compositor all have serious drawbacks here. The first couples the entire page to the fastest change. The second introduces many textures and passes. The third needs correct old and new damage bounds, occlusion, overlap, clip dependencies and preserved contents. Only revisit tiles if an expensive backing misses often for measurably small, isolated damage.
- [`DrawableTexture2D`][drawable] is an intriguing 4.7 facility for a persistent atlas fed by a shared scratch target. It blits textures, with an experimental API. [Compatibility binds a framebuffer and issues a draw per blit][blit]. It cannot directly capture existing CanvasItem lists. Consider it only if multiple proven backings need bounded storage and their extra copies and synchronization can be paid for.
- [Low-processor mode][low] can reduce unchanged idle work. It does not reduce the cost of a required frame during motion. A CPU software compositor plus full image upload would add raster, copying and synchronization on the target with the weakest CPU. A full-screen procedural shader would put detailed text, edges and compositing semantics in a second renderer.
- A GDExtension can reduce measured construction cost. Submitting the same canvas sequence still incurs the stock backend path. An engine change to reduce redundant attribute work or improve batching becomes interesting only after a strong isolated submission result and profiling. An alternative graphics backend would first need an actual supported laptop path, like-for-like output and an ARM64 fallback. Preserve working driver selection. No custom engine deployment, renderer migration or language rewrite is justified yet.

**Decisions for the subsequent research review**

1. Bring the raw paired results, actual activation and representation counters, parity evidence, first-use costs and event-aligned tails. State which predicted effects failed and whether the remaining cost is large enough to matter. Stop after Test 1 if it eliminates the opportunity.
2. If a candidate wins, replicate just the winning mechanism on Electrical with continuous particles and one switch/fault change. Use the existing DATA active fixture if the proposed change affects moving parts. Test one representative navigation/active sequence on the Linux ARM64 Mali-T860 and native desktop GL when available before claiming portability. Keep the native path wherever equivalence or benefit fails.
3. Defer replacing any bake bank, choosing a permanent pool, renderer policy, cross-page framework or automatic thresholds. To assess baking dependence **after** a raster win, repeat just the candidate with the covered static bank procedural and the rest fixed where valid. Account for coupled bank prerequisites. Compare first use, misses, memory, pixel parity and developer effort. A warm hit alone hides both the cost and the possible benefit of baking.
4. Decide whether this is simple enough to reuse. If a second instrument needs a bespoke order solver, capture painter, mirrored controls or per-target recertification of many hand-placed crops, it fails the development-speed objective even if COMMS becomes faster.

The immediate handoff is one production-correct measurement and the four frozen representations. Retain the smallest implementation capable of falsifying the hypothesis. No production architecture is selected in this checkpoint.

[game]: https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/tree/b45bb6ad13a865be373eaf7ddc8b60ea200b4dfb
[godot]: https://github.com/godotengine/godot/tree/ed1daf0bf001b61586d9930840f2f1394092c079
[contract]: ../../ARCHITECTURE.md#presentation-development-contract
[guide]: ../engineering/RENDERING_GUIDE.md
[shellrun]: ../../benchmarks/results/render_sampler_20261210T053422874Z-12136.txt
[matrixrun]: ../../benchmarks/results/comms_annunciator_bake_compare/profile_2026-12-12T23-12-16_9536_125932153.json
[sample]: ../../benchmarks/results/render_sampler_20261209T213712256Z-14188.txt
[cpu]: https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/blob/b45bb6ad13a865be373eaf7ddc8b60ea200b4dfb/TECHNICAL_BASELINE.md#L147-L165
[omit]: ../../benchmarks/results/profile_2026-12-09T17-52-40_16224_175081242.txt
[banks]: https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/blob/b45bb6ad13a865be373eaf7ddc8b60ea200b4dfb/benchmarks/results/README.md#L289-L346
[sat]: https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/blob/b45bb6ad13a865be373eaf7ddc8b60ea200b4dfb/benchmarks/results/README.md#L189-L202
[software]: https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/blob/b45bb6ad13a865be373eaf7ddc8b60ea200b4dfb/TECHNICAL_BASELINE.md#L520-L523
[network]: https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/blob/b45bb6ad13a865be373eaf7ddc8b60ea200b4dfb/TECHNICAL_BASELINE.md#L507-L518
[pr75]: https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/blob/b45bb6ad13a865be373eaf7ddc8b60ea200b4dfb/TECHNICAL_BASELINE.md#L228-L257
[bridge]: https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/blob/b45bb6ad13a865be373eaf7ddc8b60ea200b4dfb/docs/research/PR75_RENDERING_INVESTIGATION.md#L92-L109
[fixture]: https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/blob/b45bb6ad13a865be373eaf7ddc8b60ea200b4dfb/the-bunker-game/tests/shared_graphics_compare.gd#L349-L374
[accept]: https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/blob/b45bb6ad13a865be373eaf7ddc8b60ea200b4dfb/benchmarks/results/README.md#L357-L365
[history]: https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/blob/b45bb6ad13a865be373eaf7ddc8b60ea200b4dfb/TECHNICAL_BASELINE.md#L167-L194
[project]: https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/blob/b45bb6ad13a865be373eaf7ddc8b60ea200b4dfb/the-bunker-game/project.godot#L28-L37
[queue]: https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/scene/main/canvas_item.cpp#L553-L564
[callback]: https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/scene/main/canvas_item.cpp#L143-L180
[cull]: https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/servers/rendering/renderer_canvas_cull.cpp#L304-L490
[record]: https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/drivers/gles3/rasterizer_canvas_gles3.cpp#L590-L681
[instance]: https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/drivers/gles3/rasterizer_canvas_gles3.h#L201-L228
[rect]: https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/drivers/gles3/rasterizer_canvas_gles3.cpp#L814-L1010
[submit]: https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/drivers/gles3/rasterizer_canvas_gles3.cpp#L1299-L1379
[attrib]: https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/drivers/gles3/rasterizer_canvas_gles3.cpp#L1594-L1606
[angle]: https://chromium.googlesource.com/angle/angle/%2B/fc4712b5ed270436f2993bfda9e916d4f92684a4/src/libANGLE/renderer/d3d/d3d11/VertexArray11.cpp
[outline]: https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/scene/main/canvas_item.cpp#L917-L943
[polyline]: https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/servers/rendering/renderer_canvas_cull.cpp#L980-L1024
[polygon]: https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/drivers/gles3/rasterizer_canvas_gles3.cpp#L1091-L1198
[triangles]: https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/servers/rendering/renderer_canvas_cull.cpp#L1779-L1797
[groups]: https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/drivers/gles3/rasterizer_canvas_gles3.cpp#L468-L532
[fence]: https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/drivers/gles3/rasterizer_canvas_gles3.cpp#L108-L142
[allocate]: https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/drivers/gles3/rasterizer_canvas_gles3.cpp#L2594-L2616
[rotate]: https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/drivers/gles3/rasterizer_canvas_gles3.cpp#L564-L574
[defaultbuf]: https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/servers/rendering/rendering_server.cpp#L3688
[buffers]: https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/drivers/gles3/rasterizer_canvas_gles3.cpp#L2782-L2816
[bench]: https://benchmarks.godotengine.org/benchmark/2026-10-16_4d10419ca/
[issue]: https://github.com/godotengine/godot/issues/117312
[mobile]: https://github.com/godotengine/godot/issues/104194
[factorio]: https://www.factorio.com/blog/post/fff-251
[qt]: https://doc.qt.io/qt-6/qtquick-visualcanvas-scenegraph-renderer.html
[qtlayer]: https://doc.qt.io/qt-6/qml-qtquick-item.html
[slate]: https://dev.epicgames.com/documentation/en-us/unreal-engine/invalidation-in-slate-and-umg-for-unreal-engine
[android]: https://developer.android.com/topic/performance/views/hardware-accel-views
[dan]: https://blog.danlew.net/2015/10/20/using-hardware-layers-to-improve-animation-performance/
[moz]: https://mozillagfx.wordpress.com/2018/11/02/webrender-picture-caching/
[mozclip]: https://bugzilla.mozilla.org/show_bug.cgi?id=1933527
[mcu]: https://doc.qt.io/QtForMCUs/qtul-improving-performance-with-hardware-layers.html
[khr]: https://docs.vulkan.org/samples/latest/samples/performance/render_passes/README.html
[traffic]: https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/blob/b45bb6ad13a865be373eaf7ddc8b60ea200b4dfb/the-bunker-game/ui/communications_overview.gd#L2217-L2309
[runner]: ../../benchmarks/tools/run_render_comparison.ps1
[capture]: https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/blob/b45bb6ad13a865be373eaf7ddc8b60ea200b4dfb/the-bunker-game/tests/shared_graphics_compare.gd#L498-L523
[finalcolor]: https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/servers/rendering/renderer_canvas_cull.cpp#L260-L273
[banksource]: https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/blob/b45bb6ad13a865be373eaf7ddc8b60ea200b4dfb/the-bunker-game/ui/communications_overview.gd#L349-L391
[draw]: https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/blob/b45bb6ad13a865be373eaf7ddc8b60ea200b4dfb/the-bunker-game/ui/instrumentation/instrument_draw.gd#L140-L217
[shell]: https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/blob/b45bb6ad13a865be373eaf7ddc8b60ea200b4dfb/the-bunker-game/ui/mfd_shell.gd#L57-L95
[body]: https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/blob/b45bb6ad13a865be373eaf7ddc8b60ea200b4dfb/the-bunker-game/ui/communications_overview.gd#L2622-L2655
[skins]: https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/blob/b45bb6ad13a865be373eaf7ddc8b60ea200b4dfb/the-bunker-game/ui/communications_overview.gd#L2793-L2856
[matrix]: https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/blob/b45bb6ad13a865be373eaf7ddc8b60ea200b4dfb/the-bunker-game/ui/instrumentation/comms_annunciator_replay.gd#L36-L68
[guard]: https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/blob/b45bb6ad13a865be373eaf7ddc8b60ea200b4dfb/the-bunker-game/ui/instrumentation/instrument_draw.gd#L166-L171
[world]: https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/scene/main/viewport.cpp#L1324-L1367
[mask]: https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/servers/rendering/renderer_canvas_cull.cpp#L304-L319
[picking]: https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/scene/main/viewport.cpp#L1844-L1885
[composition]: https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/servers/rendering/renderer_viewport.cpp#L53-L96
[projection]: https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/blob/b45bb6ad13a865be373eaf7ddc8b60ea200b4dfb/the-bunker-game/ui/instrumentation/shell_baked_profile.gd#L68-L73
[size]: https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/scene/main/viewport.cpp#L151-L183
[phase]: https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/blob/b45bb6ad13a865be373eaf7ddc8b60ea200b4dfb/TECHNICAL_BASELINE.md#L210-L212
[keys]: https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/blob/b45bb6ad13a865be373eaf7ddc8b60ea200b4dfb/the-bunker-game/ui/communications_overview.gd#L2656-L2712
[predraw]: https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/servers/rendering/rendering_server_default.cpp#L442-L452
[order]: https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/servers/rendering/renderer_viewport.cpp#L98-L135
[once]: https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/servers/rendering/renderer_viewport.cpp#L818-L960
[mode]: https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/scene/main/viewport.cpp#L5686-L5696
[finish]: https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/drivers/gles3/rasterizer_gles3.cpp#L123-L129
[counters]: https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/servers/rendering/renderer_viewport.cpp#L356-L361
[acceptcode]: https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/blob/b45bb6ad13a865be373eaf7ddc8b60ea200b4dfb/the-bunker-game/tests/comms_bake_acceptance.gd
[storage]: https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/drivers/gles3/storage/texture_storage.cpp#L2547-L2665
[resize]: https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/drivers/gles3/storage/texture_storage.cpp#L2946-L2963
[transparent]: https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/drivers/gles3/storage/texture_storage.cpp#L3142-L3155
[create]: https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/scene/main/viewport.cpp#L5832-L5835
[dist]: https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/blob/b45bb6ad13a865be373eaf7ddc8b60ea200b4dfb/the-bunker-game/ui/electrical_distribution.gd#L78-L126
[blend]: https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/drivers/gles3/rasterizer_canvas_gles3.cpp#L753-L799
[electrical]: https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/blob/b45bb6ad13a865be373eaf7ddc8b60ea200b4dfb/the-bunker-game/ui/electrical_overview.gd#L343-L449
[particles]: https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/blob/b45bb6ad13a865be373eaf7ddc8b60ea200b4dfb/the-bunker-game/ui/electrical_overview.gd#L2038-L2159
[arm]: https://github.com/maxsil96/Game-project-2.-Cuddly-kittens-for-happiness-and-safety/blob/b45bb6ad13a865be373eaf7ddc8b60ea200b4dfb/the-bunker-game/ui/instrumentation/software_bank.gd#L110-L173
[drawable]: https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/doc/classes/DrawableTexture2D.xml#L3-L24
[blit]: https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/drivers/gles3/storage/texture_storage.cpp#L1371-L1498
[low]: https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/main/main.cpp#L5084-L5096
[totals]: https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/servers/rendering/renderer_viewport.cpp#L955-L968
