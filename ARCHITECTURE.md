# Architecture

## Direction

The game is a modular monolith: one Godot application containing cooperating subsystems with explicit responsibilities. Use Godot's native scenes, nodes, scripts, resources and signals rather than constructing a general-purpose framework inside the engine. The conventions below are agreed development guidance, not a specification of gameplay mechanics. Creative authority remains with [DESIGN_PRINCIPLES.md](DESIGN_PRINCIPLES.md); platform constraints are in [TECHNICAL_BASELINE.md](TECHNICAL_BASELINE.md).

## Responsibilities and boundaries

| Area | Responsibility |
| --- | --- |
| Application/session | Compose subsystems, manage their lifetimes, and coordinate session startup and shutdown. |
| Presentation | MFD pages, instruments, input, visual and audio feedback. Show readings and request actions; do not own or advance simulation state. |
| Equipment control | Translate operator actions into equipment commands, validate against equipment state and expose readings, status and results. |
| Simulation | Own evolving state, model system behavior and interactions, and coordinate simulation time and update order. |
| Data and persistence | Define static specifications and scenario data separately from mutable session state; serialize and restore state through its owners. |

These are logical responsibilities, not mandatory separate folders, classes or runtime services. A small feature can keep closely related responsibilities together where that does not compromise the boundaries.

```text
Application/session composition
             |
       Presentation
       |         ^
    commands   readings/events
       v         |
      Equipment control
             |
       Simulation systems <--> explicit system interactions
             |
      Data and persistence
```

### Simulation-first contract

All gameplay systems follow the same direction of authority: the background station simulation evolves equipment and world state in response to elapsed time, events, dependencies and accepted commands; instruments display its reported results; operator inputs request changes through equipment-control interfaces. This applies to generation, distribution and every future simulation domain, not only the electrical system.

The station session owns simulation lifetime and advances models independently of rendering, page visibility or instrument refresh. Background means logically independent of the UI, not necessarily a separate thread or process. A display must neither create its own evolving copy of gameplay state nor generate plausible-looking readings that are not supplied by a model. It may format, interpolate for presentation, animate or visually highlight reported values without changing their meaning. Where telemetry differs from actual state (for example a failed sensor), that distinction belongs to the model or equipment-control layer.

Equipment commands represent what the player can actually operate. Presentation must not bypass equipment rules by arbitrarily changing model variables. Validate commands at the owning model or equipment-control boundary, apply their effects through the controlled simulation update path or an explicitly defined command transition, and report acceptance, rejection and resulting readings. Cross-system effects flow through explicit model interfaces, not through display widgets. A system must remain testable with no instruments instantiated.

## Simulation development contract

Apply this contract before implementing a new or substantially revised simulation domain, not only after a performance problem is discovered. Establish the model's gameplay purpose and consequences first, then choose the simplest credible and computationally proportionate implementation. Record consequential timing, dependency and verification decisions in the owning system specification, or here if no separate specification is warranted. A small inexpensive feature needs only proportionate reasoning and tests; no mandatory design form, additional handoff document or approval process for routine details.

| Obligation | Required design decision |
| --- | --- |
| Authoritative state | Identify the owner of physical resources/conditions, operational progress, operator intent and observed evidence. Distinguish derived quantities and static definitions from mutable truth. Define relevant balances, bounds and autonomous operations. |
| Time semantics | Use explicit station-supplied time and consistent units. Establish physical integration resolution, operation deadlines, observation cadence and causally relevant transition boundaries independently of rendering. |
| Advancement strategy | Select fixed-step, periodic, analytical, scheduled or conditional computation (or a useful combination) according to the actual process, dependency volatility, precision and expected workload. Justify substantial recurring work before implementing it. |
| Dependencies and ordering | Identify inputs, outputs, interval-start versus interval-end effects, command transitions and simultaneous-event ordering. Integrate with existing owners and the station's explicit coordination boundary. |
| Derived calculations | Recompute expensive results only when necessary if validity can be established economically. Define invalidation, fallback and reconstruction; never treat unchanged raw inputs or UI visibility alone as proof that all obligations are unchanged. |
| Observations | Define what instrumentation can actually report, when evidence is sampled, how freshness, unavailable telemetry, hysteresis and alert transitions evolve. Keep queries and instrument publication distinct from observation. |
| Persistence | Preserve mutable truth, timing phase, pending operations, observation evidence and any relevant random-generator state. Validate and restore through the owner; rebuild disposable derived data. Follow the [persistence contract](#persistence-and-developer-tools). |
| Verification | Establish independent correctness evidence, boundary and continuation tests, integration coverage, and proportional performance verification. Follow the [simulation verification contract](#simulation-verification-contract). |

### Choosing an advancement strategy

The current one-second station coordinator is a synchronization boundary, not a requirement to recalculate every derived quantity or perform every internal operation once per second. New owners may use different methods inside the existing coordinator; they must not independently advance beyond the inputs and transitions authorized by it. A more general cross-system interval-skipping mechanism is not implemented or required.

| Process characteristic | Suitable starting technique (illustrative, not gameplay decisions) |
| --- | --- |
| Inexpensive or time-sensitive dynamics | Direct fixed-step evolution at the justified resolution. A few arithmetic operations may be cheaper and safer than caching. |
| Slow physical evolution under stable inputs | Analytical integration or periodic numerical evolution, with explicit anchors, elapsed time and bounded errors. A thermal or reservoir model could use a piecewise trajectory rather than repeatedly solve unchanged parameters. |
| Discrete, timed operation | Scheduled deadlines or accumulated active progress, e.g. a maintenance task or inspection. Reevaluate completion, interruption and assignment when their prerequisites change; retain deadlines/progress across save/load. |
| Expensive derived allocation or feasibility | Conditional recomputation under an owner-local validity rule; reuse a coherent result when the effective constraints and transition obligations remain equivalent. Electrical solving is the implemented example. |
| Periodic measurement or autonomous check | Explicit sample/check schedule distinct from physics and UI. Preserve actual sample timestamps, evidence and missed-observation semantics. |

Prefer straightforward single-threaded execution, focused scalar or narrow detached inputs where sufficient, and cheap local invalidation over speculative generalized optimization. Avoid avoidable polling, repeated solves, large temporary collections, exhaustive searches, unbounded evidence growth or synchronous wall-clock work on every simulation step. Consider expected equipment counts and simultaneous operations, not just the first installed unit. Do not introduce complex caches, concurrency, generic schedulers or broader frameworks without a demonstrated need. Measure costs before adding substantial optimization complexity.

For analytical or scheduled advancement, account for the old regime up to the actual change boundary, then apply new inputs; do not apply a new supply or condition retroactively. Define how elapsed progress, resource depletion, capacity/threshold crossings, deadlines and simultaneous transitions are handled. If a trajectory is evaluated lazily, materialize it before a command or dependency change that needs its present state, and reconstruct its coherent value without side effects for queries. A physical transition, observation of that transition and publication of its evidence may occur at different times. Never invent subsecond ordering or skip an intervening dependency or observable transition merely to simplify computation. If the current coordinator cannot express a necessary boundary, discuss the concrete requirement and extend it deliberately.

For conditional reuse, distinguish changes in physical state from changes in effective computational constraints. Check validity at the required causal boundary, including resource limits and timers, commands, dependency changes and restore. A method that also changes operational state is not a pure derived calculation; retain those transitions or prove they are unchanged before omitting the call. Fall back to the complete calculation when uncertain. Keep invalidation owner-local and derived data disposable; preserve evidence and physical-state invalidation even if an allocation is reused. Where useful, share narrow observation projections and full instrument assessment rules rather than maintaining competing diagnoses. Do not elide observation work unless both observable state and observation obligations are satisfied, including freshness, scheduled observations and transient conditions.

An optimization that preserves semantics is distinct from a deliberate simplification. Provisional gameplay does not require speculative physical detail. Choose or revise resolution according to gameplay-relevant consequences, credible interactions, latent failures, monitoring, evidence and autonomous behavior; absence of a visible instrument does not imply absence of simulation value. Justify acceptable error bounds with representative scenarios and assess save compatibility and future dependencies. Discuss material changes to fidelity, gameplay or technical plausibility with the owner. Never introduce a lower-fidelity accelerated mode or silently coarsen an established model to meet a performance objective.

## State and communication

- Each mutable piece of simulation state has one authoritative owner. Other systems consume its exposed values or issue requests to that owner; avoid independently maintained copies of authoritative state.
- Make dependencies explicit. Supply references or inputs from the owning composition/controller rather than discovering unrelated nodes by scene-tree paths or assuming global state.
- Prefer direct, focused methods for commands and queries. Use signals for meaningful notifications and state changes; keep their origin and consumers traceable. Do not introduce a universal event bus or broad autoload registry by default.
- Coordinate cross-system interactions and update ordering where they matter. Avoid circular initialization dependencies and implicit ordering based on unrelated scene-tree processing.
- Keep configuration/definitions separate from live instances. Godot Resources are suitable for reusable definitions; do not accidentally mutate shared definitions as per-instance state.

### Cross-system electrical power contract — model interface implemented

StationState coordinates subsystem power dependencies; [ELECTRICAL_SYSTEM.md](ELECTRICAL_SYSTEM.md) owns the allocation, accounting and consumer interface specification.

- A subsystem owns its equipment behavior and computes requested and minimum useful operating power (kW) for its stable registered consumer ID(s). The electrical domain owns feeder assignment, connection, priority, allocation and reported delivered power. Registration and demand updates are model interfaces; operator configuration is a separate validated command path.
- Collect the complete demand vector across participating subsystems, apply changed requests in one atomic batch before resolving supply against current topology and resources, and use the same interval allocation for energy accounting and dependent equipment. Demand changes caused by evolution affect the next interval. Commands may re-solve and reconcile dependencies without integrating time.
- Consumers respond to their own delivered power, not global power status or bus energization. Their own models determine partial operation, shutdown, startup, local reserves and recovery consequences. No circular UI calls or independently invented power availability. Prevent demand/response feedback from advancing time twice.
- Keep stable-ID registration, requested/minimum power updates and delivered-power readings focused; no universal service registry is needed. Aggregate demand comes from the registry; explicitly replace the residual station budget as real consumers are introduced. Separate installation metadata from routine request records when useful. At a coherent boundary, reuse the submitted demand IDs to read the current solved allocation; use scalar delivered-power queries when only supply is needed. Never reuse an earlier boundary's allocation as current supply without proving validity. Communications uses this narrow access path, preserving both readiness passes, atomic demand validation, and the original interval-start allocation for elapsed integration.

### Coordinated whole-second interval (implemented)

The sequence in `simulation/station_state.gd` is the authoritative integration boundary:

1. Collect communications electronics and heater requests in one batch. Capture allocated supply and refresh interval-start local readiness and exclusive processor-rack reservations.
2. Integrate the electrical solution for that interval. The electrical owner then forecasts its next solution.
3. Capture interval-start link occupancy and rack assignments. Advance the external world once, then HF and satellite mechanics, RF observations and native sessions at the interval-end scenario timestamp, using interval-start readiness and allocated heater power.
4. Advance routed exchanges with the resulting local link observations; preserve native-transfer occupancy even if a transfer finishes during this interval. Capture actual native/routed byte counts with the interval-start rack assignments.
5. Advance communications electronics/POST using the captured allocation. Advance the station whole-second clock; reconcile newly observed POST failures before supply changes can make them stale.
6. Recollect demand, publish next-interval supply and local readiness, reconcile reservations after interruptions, refresh router local dependencies, diagnostics and alerts. StationSession emits `readings_changed` once after an advance crossing whole-second boundaries, not on fractional-only frames or during intermediate transitions.

Newly completed POST cannot retroactively enable link activity, generator startup cannot retroactively supply generation, and thawing cannot retroactively enable dish movement. Satellite RF observations use interval-end geometry, position and ice state; RF recovery need not wait for mechanical movement. There is no delivery at LOS. Accepted electrical and communications commands reconcile present dependencies and publish readings without spending resources or advancing operations. See [COMMUNICATIONS_SYSTEM.md](COMMUNICATIONS_SYSTEM.md) for session, routing, evidence and remote-world ownership; those domain algorithms do not belong in this integration sequence.

### Installing a new simulation domain

Use the existing explicit composition, commands and update order rather than adding an independent process callback or a second station clock. The following are logical integration responsibilities, not a new interface, mandatory class hierarchy or fixed universal phase scheduler:

1. Compose the owner in `StationState`; initialize definitions and mutable state before dependent systems observe them. Register stable consumer IDs and alert sources where applicable, with a coherent initial allocation and observation. Replace the appropriate residual electrical demand when adding real consumers; follow the [power contract](#cross-system-electrical-power-contract--model-interface-implemented).
2. Route player requests through validated session/owner command boundaries; route cross-system effects through explicit model interfaces. Apply accepted changes and reconcile their present dependencies at the same simulated time, without an extra elapsed step. Rejected commands leave state unchanged. Keep scenario/developer mutations distinct from operator knowledge and commands.
3. At interval start, collect the complete participating demand/input set and capture the supply and other dependency values governing elapsed work. Advance each owner only for the authorized elapsed interval, using its chosen method and the established inputs. Account for resources and operation progress once.
4. Process relevant physical and operational transitions and any observations that must occur before later effects can obscure them. Establish next-interval dependencies and reconcile readiness, reservations and outgoing effects in explicit order. Do not let later readiness retroactively authorize earlier work; preserve existing domain-specific ordering (including the intermediate POST failure observation).
5. Sample evidence at the domain's defined observation boundaries; submit detached conditions through the alert producer contract. Reconcile the resulting coherent model state before the session publishes readings. Publication is independent of evidence acquisition and may be coalesced; it must not suppress observations.
6. Extend the station's detached export/restore composition, owner validation, compatibility decisions, regression cases and relevant profiler attachment/workload definitions. UI navigation and instrument state remain separate from simulation ownership.

In the current implementation, `simulation/station_state.gd` has communications-specific names (`refresh_communications_power()`, `_collect_communications_requests()`, `_communications_allocation()`) even though reconciliation includes station diagnostics and alerts. When a new domain requires shared integration, extend or reorganize these explicit responsibilities proportionately. Do not add a separate domain power batch that bypasses complete atomic demand collection, assume the existing communications reconciliation is a pure query, or call the full reconciliation repeatedly from UI or each owner. Preserve the actual [ordered interval](#coordinated-whole-second-interval-implemented) and its command/restore semantics; update its documented sequence when the installed domains or dependencies change. No preparatory coordinator rewrite is required.

### Electrical observations

StationState owns the electrical observer and reconciles it at coherent command and elapsed-time boundaries. Direct scenario-input transitions are captured in history before the first whole-second step of an advance that crosses a whole-second boundary; they do not independently update alert hysteresis. Assessment queries are pure, and observations never affect allocation. See [ELECTRICAL_SYSTEM.md](ELECTRICAL_SYSTEM.md#diagnostics-and-telemetry).

### Station-wide alerts

StationState owns the active alert framework and explicit source registration. Reconcile detached source conditions after domain observation and before publication; the framework owns lifecycle, not domain diagnosis or hysteresis. See [ALERT_SYSTEM.md](ALERT_SYSTEM.md) for the producer contract.

## Time and testing

Station calendar time, scenario elapsed time and playable elapsed time are views of one simulation timeline. The current provisional epoch is 2026-02-09 08:00 station time; gameplay begins at T+72 hours (2026-02-12 08:00), with zero playable elapsed time. Whole-second steps advance in sequence even during a multi-second update. Normal external service outage history is distinct from scenario time and remains a scenario condition until normal-service restoration is implemented; auxiliary HF link verification is modeled separately. The shared external environment is station-owned in `simulation/station_environment.gd`; explicit temperature and freezing-precipitation conditions drive antenna icing. Other inputs and dynamic weather are introduced when concrete consumers require them.

Use explicit time input and controlled steps independent of rendering. The [simulation development contract](#simulation-development-contract) governs model resolution, dependency ordering and efficient advancement.

For measured graphical bottlenecks, separate static geometry, native text, interaction highlights and animated effects by update frequency. Retain or batch geometry and use on-demand render targets selectively; invalidate on all visible-state changes, including threshold and observation transitions. Keep caches presentation-owned, bounded and disposable with the instrument. Use narrow detached readings when a page consumes only a subset. The electrical overview and distribution instruments use cached geometry with direct lettering and independent activity/interaction layers; COMMS and NETWORK retain independent drawing layers and selective redraws. Electrical detail instruments reuse one detached reading per UI publication; schematic invalidation uses visible precision while contact states, policy markers and command identities remain exact. These are techniques for demonstrated workloads, not requirements for every page.

Session time control pauses simulation while CONFIG is active (without pausing the scene tree) and supports 1x and 5x real-time progression. The fixed physics callback scales elapsed input; StationState retains its fractional time and executes the same ordered whole-second steps. Explicit simulated-time advances remain unscaled and respect CONFIG pause. Speed is session-local and defaults to 1x. Long advances must remain bounded in execution time and preserve the authoritative ordered transitions. The current whole-second implementation is the reference during investigation; it is not a permanent requirement that every model perform all its work every second.

### Simulation verification contract

Use headless owner and station regression tests with repeatable scenario inputs and controlled randomness where relevant. Verify actual transitions and observable outputs, not merely that the model advances without errors. Do not promise cross-platform bitwise determinism without evidence. For substantial new or revised models, cover the applicable cases:

| Verification | Evidence |
| --- | --- |
| Model behavior | Independent physical/behavioral expectations, balances, bounds, accepted/rejected commands and meaningful operational states. |
| Time and partitioning | Same initial state and command/dependency schedule under different advance-call sizes (including fractional boundaries), equivalent discrete transitions and coherent outputs. |
| Dependencies | Changes at interval boundaries, interruption/recovery, simultaneous transitions, resource/threshold crossings and no retroactive work or double accounting. |
| Observations | Sampling times, unavailable/stale evidence, hysteresis, transient alerts, and read-only instrument queries. |
| Persistence | Continuous versus restored execution, including pending deadlines/progress, timing phase, invalid snapshot rejection and rebuilt derived values. |
| Cost | For substantial recurring or scalable work, identify expected scaling and expensive paths, then measure representative active and adverse regimes where relevant. Confirm intended optimization benefits rather than infer them from architecture. |

For changes preserving existing behavior, compare with the prior or unconditional reference implementation using identical initial state, commands and inputs. Compare intermediate transitions where meaningful as well as final exported state, derived readings, evidence/history and resource accounting; endpoint equality alone cannot prove transient behavior. Exact snapshot equality is the initial oracle for equivalent implementations. Justify any analytical floating-point tolerances narrowly and use independent conservation and boundary checks; do not use blanket approximate comparisons. New models may instead use analytical reference solutions, independent fixtures and known transition outcomes. A second full implementation is not mandatory.

Use the existing [profiler and reproducible benchmarks](TECHNICAL_BASELINE.md#simulation-profiler) to expose meaningful recurring cost, invocation counts and worst-case latency. Add focused scopes and representative fixtures when a substantial new workload is not exercised by existing scenarios. Keep captures explicit, opt-in and out of simulation decisions and saved state. Compare uninstrumented throughput separately from instrumentation, frame scheduling and reference verification. Use short runs during normal development and long integrated runs at milestones; host-dependent performance is not a CI pass/fail threshold. Small inexpensive changes need focused correctness tests, not automatic new scopes or extensive laptop benchmarking. Test UI, exports and target hardware separately.

### Simulation advancement efficiency

The initial hybrid investigation is complete: narrow electrical observations, redundant-history elimination, narrow shared demand/allocation access and conservative conditional electrical solving are implemented within the ordered one-second coordinator. The [electrical pilot](ELECTRICAL_SYSTEM.md#conditional-electrical-solving-implemented) is a practical example of owner-local validity, full fallback, exact reference tests and measured net benefit, not a required pattern for new subsystems. See the [current performance baseline](TECHNICAL_BASELINE.md#simulation-advancement-baseline). Terminal suspension remains deferred; the current timeline and model semantics apply at every supported speed.

No additional migration is required before developing new gameplay. Apply the development contract from inception and revisit existing costs when measured bottlenecks or concrete gameplay requirements justify complexity. Keep the environment and inexpensive clock progression straightforward; existing communications and orbital mechanics may retain their current interval behavior. Defer archive-generation/data-transfer-specific optimization while that gameplay remains provisional, despite the measured blocking spike and suspected archive cost in the [historical baseline](TECHNICAL_BASELINE.md#initial-advancement-measurements). Reassess when the feature is retained, redesigned or removed, or sooner if the spike materially blocks ordinary gameplay or representative validation. Record the reason and reconsideration condition for other deferred bottlenecks in the owning specification or performance baseline, not a separate backlog framework.

Selective analytical or scheduled evolution is appropriate when a concrete new or mature domain benefits. Only consider skipping the global clock loop if the residual loop is shown to matter and all relevant cross-system boundaries can be respected; an owner unable to establish a safe interval must retain its required step behavior. Preserve deterministic causal order. Separate execution budgeting from simulated-time advancement: yielding between steps does not bound latency inside one expensive operation. Before resuming suspension work, reassess integrated long advances, active workloads, bounded execution, responsiveness, early termination and equivalence on intended hardware with the owner.

### Terminal suspension (agreed gameplay direction; not implemented)

Retain 1x and 5x interactive operation. To allow station and world processes to develop over hours and days without making the operator wait in real time, the player may voluntarily suspend the terminal (sleep) at any time for a positive duration of up to ten simulated hours. No fatigue system, mandatory rest, cooldown, artificial penalty or restriction on repeated suspension is required. Existing faults are not a prohibition on sleeping. Suspension represents absence from the workstation, not suspension of the station itself.

The same authoritative station timeline and causal simulation govern attended and unattended operation. World events, resource accounting, equipment behavior, observations, alerts and player-configured autonomous operations continue normally; no special sleep-only hazards, automatic strategic decisions or lower-fidelity substitute. Reliable monitoring and good station management should reward the player with confidence in unattended operation. Evaluate gameplay pacing and timers against simulated opportunity costs, and assess whether substantial active decision-making remains during playtesting rather than imposing a target ratio of active to unattended time.

The session owns suspension lifetime and advances the authoritative simulation in bounded execution batches, suppressing unnecessary intermediate instrument refreshes without suppressing observations, alert evaluation or other model transitions. Do not also advance from the normal real-time callback. End at the requested deadline, a qualifying observed alert transition (see [ALERT_SYSTEM.md](ALERT_SYSTEM.md#sleep-wake-policy-planned)), or manual interruption; retain all elapsed state and return to 1x. Check wake conditions at each relevant simulation boundary rather than only after a batch; do not overshoot a wake event or roll back an interval. Keep the application responsive and ordinary equipment commands unavailable while suspended. The interface and report are described in [MFD_INTERFACE.md](MFD_INTERFACE.md#terminal-suspension-planned).

Initial feasibility testing is recorded in [TECHNICAL_BASELINE.md](TECHNICAL_BASELINE.md#simulation-advancement-baseline). Sleep gameplay, its UI, wake configuration and recovery slot are deferred while the shared advancement architecture is investigated. Before resuming development, evaluate representative long advances including active workloads, bounded execution, responsiveness, early termination and equivalence; the provisional performance objective remains unchanged. Do not introduce a second simulation or silently reduce fidelity.

## Persistence and developer tools

Persistence (format version 8) uses five fixed slots under `user://saves`, an object-free Variant envelope preserving integer and byte-array data, length and SHA-256 corruption checks, and a provisional 64 MiB payload limit. Verify same-directory temporary-file writes and read-back equality; preserve the previous primary as `.bak` (or retain a readable recovery copy), install only to an absent primary path, verify again, then remove the backup. A primary with a valid envelope takes precedence over a backup; a readable backup is offered when the primary is absent or its envelope is invalid. The slot register checks the envelope, not complete owner consistency; owner validation occurs at load. Content identity includes both files and is rechecked at the file-operation boundary. This protects interrupted replacement, not arbitrary power-loss durability or simultaneous external writers. Reject incompatible scenario identities and format versions; no version migration is implemented. Historical save-system requirements originate in SAVE-001; see [TECHNICAL_BASELINE.md](TECHNICAL_BASELINE.md#historical-audit-evidence) for archive context, not a second specification.

Each authoritative owner defines and validates its detached state. Any change to mutable simulation state, installed definitions or scenario rules must assess save compatibility, maintain the owner schema and continuation tests, and increment the format version or scenario identity for incompatible changes unless an intentional migration is provided. Preserve latent conditions, fractional time, equipment configuration/resources, operation progress, pending exchange phases and payloads, byte offsets, remote delivery versus local acknowledgment, historical observations, retry clocks and hysteresis. Derived geometry and the next electrical forecast are rebuilt rather than accepted as independent truths. See [electrical](ELECTRICAL_SYSTEM.md#persistence), [communications](COMMUNICATIONS_SYSTEM.md#persistence) and [alert](ALERT_SYSTEM.md#persistence) owner-specific persistence contracts.

StationState aggregates the installed owners, scenario status, fractional clock and latest completed traffic sample. Restore catalogue membership before dependent owners; validate current power requests, allocation and local readiness/reservations on a detached candidate without recording new observations. Restore the router using derived local links, then diagnostic and alert evidence. Validate alert collector consistency on a throwaway manager and retain historical traffic rack assignments independently of current configuration. The complete restored snapshot must equal its input.

StationSession exposes gameplay file operations only while CONFIG is paused and rejects persistence for injected test scenarios. It validates a candidate before writing, checks playable-time metadata on load and swaps state only after all checks succeed. Failed loads leave the live session and signals untouched; successful loads emit one readings notification. CONFIG remains paused and the selected time rate remains unchanged. Application preferences are independent. Test corrupt data, invalid IDs/bounds, and continuous-versus-restored execution. The CONFIG slot register exposes these operations; see [MFD_INTERFACE.md](MFD_INTERFACE.md). Headless station, electrical and interface regression coverage is implemented; graphical interaction, exported-build and target-hardware validation are separate from CI.

**Pre-sleep autosave (agreed direction; not implemented).** Provide one dedicated recovery slot separate from the five manual slots, updated immediately before each suspension and loadable through the normal save interface. Preserve the pre-sleep recovery point on resumption; do not overwrite a manual save. Capture the complete valid pre-suspension state and reuse the validated save transport, replacement/recovery behavior and load boundary. Extend the session's paused save transaction deliberately rather than bypassing it. Decide autosave failure handling, exact slot presentation and serialization of wake preferences during implementation; assess save-format compatibility and test restoration and failed writes.

For future developer tools, use validated owner inputs and explicit station transactions; distinguish scenario truth from observed telemetry. Group simultaneous demand edits atomically, and respect timed observation and POST rather than instantly revealing changed latent conditions. Keep developer operations separate from normal player commands. Record reproducible scenario inputs and provide explicit pause/step semantics when those tools are designed.

## Godot organization

Use scenes for reusable UI and other scene-tree objects, scripts for focused behavior, RefCounted or similarly lightweight objects for models that do not need scene-tree lifecycle, and Resources for reusable data. Use autoloads only for genuinely application-wide lifetime requirements. Keep related scenes, scripts and assets close together; create directories as features justify them.

The Godot project (`the-bunker-game/`) contains `ui/` (application controller and instruments), `simulation/` (station composition, environment, alerts and domain models), `persistence/` (save-file transport), `assets/` (production artwork) and `tests/` (headless regression suites and explicit fixtures). Extend this organization as concrete features require; do not introduce a speculative folder hierarchy.

Keep controllers focused. As pages and systems grow, move their content and behavior into dedicated modules instead of accumulating unrelated responsibilities in the entry script. Introduce abstractions when they remove actual duplication or solve a demonstrated problem, not simply to anticipate possible future features.

## Current baseline and open decisions

Current entry points are `simulation/station_session.gd` (session, timing, operator commands and paused save/load), `simulation/station_state.gd` (model composition and coordinated steps), and `ui/main.gd` (active instrument, navigation and readings notifications).

Implemented domains are electrical generation/storage/distribution and diagnostics, communications equipment and links, known/actual orbital catalogues, external infrastructure and routed services, the shared alert framework and session persistence. See [ELECTRICAL_SYSTEM.md](ELECTRICAL_SYSTEM.md), [COMMUNICATIONS_SYSTEM.md](COMMUNICATIONS_SYSTEM.md), [ALERT_SYSTEM.md](ALERT_SYSTEM.md) and [MFD_INTERFACE.md](MFD_INTERFACE.md) for their current capabilities and remaining design. MAIN power status derives from delivered versus requested demand. Normal external service outage and unmodeled facility statuses remain scenario conditions, not simulated equipment.

Detailed machinery, additional station domains and the planned terminal suspension mode remain to be developed against concrete gameplay requirements. No generic scheduler, plugin framework, ECS, event bus or empty module scaffolding is required.
