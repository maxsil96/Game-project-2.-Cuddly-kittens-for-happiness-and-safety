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

### Electrical observations

StationState owns the electrical observer and reconciles it at coherent command and elapsed-time boundaries. Direct scenario-input transitions are captured in history before the first whole-second step of an advance that crosses a whole-second boundary; they do not independently update alert hysteresis. Assessment queries are pure, and observations never affect allocation. See [ELECTRICAL_SYSTEM.md](ELECTRICAL_SYSTEM.md#diagnostics-and-telemetry).

### Station-wide alerts

StationState owns the active alert framework and explicit source registration. Reconcile detached source conditions after domain observation and before publication; the framework owns lifecycle, not domain diagnosis or hysteresis. See [ALERT_SYSTEM.md](ALERT_SYSTEM.md) for the producer contract.

## Time and testing

Station calendar time, scenario elapsed time and playable elapsed time are views of one simulation timeline. The current provisional epoch is 2026-02-09 08:00 station time; gameplay begins at T+72 hours (2026-02-12 08:00), with zero playable elapsed time. Whole-second steps advance in sequence even during a multi-second update. Normal external service outage history is distinct from scenario time and remains a scenario condition until normal-service restoration is implemented; auxiliary HF link verification is modeled separately. The shared external environment is station-owned in `simulation/station_environment.gd`; explicit temperature and freezing-precipitation conditions drive antenna icing. Other inputs and dynamic weather are introduced when concrete consumers require them.

Use explicit time input and controlled steps independent of rendering. Systems may advance at different rates if their interactions remain consistent; document time units, causal ordering and assumptions. Do not introduce a scheduler without a concrete requirement.

Prefer models that can be instantiated, stepped and tested without a graphical scene. Test command validation, state transitions, important system interactions and time-dependent behavior. Where useful, use controlled inputs and seeded randomness to make scenarios repeatable; do not promise cross-platform bitwise determinism without evidence. Test UI and hardware behavior separately on the intended devices.

Begin with straightforward single-threaded execution. Profile actual workloads before introducing concurrency, caches or fidelity changes. If repeated reading construction is costly, reuse a coherent detached reading within the same publication boundary and avoid redundant refresh work; preserve observation boundaries and redraw signatures. Discuss material performance and compatibility compromises with the owner.

For measured graphical bottlenecks, separate static geometry, native text, interaction highlights and animated effects by update frequency. Retain or batch geometry and use on-demand render targets selectively; invalidate on all visible-state changes, including threshold and observation transitions. Keep caches presentation-owned, bounded and disposable with the instrument. Use narrow detached readings when a page consumes only a subset. The electrical overview and distribution instruments use cached geometry with direct lettering and independent activity/interaction layers; COMMS and NETWORK retain independent drawing layers and selective redraws. Electrical detail instruments reuse one detached reading per UI publication; schematic invalidation uses visible precision while contact states, policy markers and command identities remain exact. These are techniques for demonstrated workloads, not requirements for every page.

Session time control pauses simulation while CONFIG is active (without pausing the scene tree) and supports 1x and 5x real-time progression. The fixed physics callback scales elapsed input; StationState retains its fractional time and executes the same ordered whole-second steps. Explicit simulated-time advances remain unscaled and respect CONFIG pause. Speed is session-local and defaults to 1x. Long advances must remain bounded in execution time and preserve the authoritative ordered transitions. The current whole-second implementation is the reference during investigation; it is not a permanent requirement that every model perform all its work every second.

### Simulation advancement efficiency (agreed direction; investigation)

Terminal suspension feasibility testing exposed a general simulation-throughput limitation, not primarily a graphical one. See [measured advancement baseline](TECHNICAL_BASELINE.md#simulation-advancement-baseline). Defer sleep implementation while investigating a shared hybrid advancement approach benefiting ordinary operation, 5x, long advances and future domains. Preserve one authoritative timeline and the same model behavior at all time rates. The current ordered whole-second implementation remains in service and is the regression reference; no hybrid coordinator or analytical migration is implemented yet. The electrical owner implements conditional forecast reuse within those same ordered intervals; this is a contained hybrid example, not a required pattern for new subsystems. Its validity and measured benefit are documented in the electrical specification and technical baseline.

For new or substantially revised models, choose and document a proportionate advancement strategy: time units, physical evolution, observation cadence, relevant input dependencies, transition boundaries, cross-system ordering and persisted timing state. Do not equate render frequency, observation frequency and physical integration frequency. Avoid expensive unconditional work where a model can establish that its inputs or operating regime have not changed. Queries must not advance authoritative time or create observations merely because an instrument is visible. Preserve actual sensor availability, observation timestamps, hysteresis, resource accounting and autonomous behavior across all time modes. Do not silently coarsen existing models or skip events to meet a performance objective.

Candidate techniques (not mandatory implementations):

- Change-driven reuse of derived solutions and narrowly scoped dependency reconciliation.
- Fixed-step models for genuinely time-sensitive processes; periodic sampling at explicitly justified model-specific cadences.
- Analytical integration over unchanged operating regimes, bounded by resource limits, control changes and other transitions; scheduled completion/deadline processing for naturally discrete operations.
- Conservative advancement to the earliest relevant cross-system boundary, if evidence warrants skipping the inexpensive global clock loop. A domain unable to establish a safe interval must retain its existing step behavior. Preserve deterministic ordering for simultaneous transitions and the interval-start versus interval-end distinctions documented above.

#### Future feature development conventions

Choose the simplest model that supports the intended gameplay and credible cross-system consequences. Reuse existing owner interfaces and the station's coordination boundary; a fixed-step implementation is acceptable when appropriate and inexpensive. For each new or substantially revised domain, record its timing and dependencies in its existing system specification, or in this document if no dedicated specification is warranted:

- Identify the gameplay-relevant state, resource balances, control/physical transitions, observations and autonomous operations. Separate derived values from authoritative state.
- Choose fixed-step, periodic, analytical or scheduled evolution as appropriate to the process; combine methods only when useful. Justify required time resolution and observation cadence independently. Avoid unnecessary polling, repeated solves, large allocations or wall-clock work on every simulation step. Where useful, provide a narrow detached observation input distinct from the full instrument report; share assessment rules and derived values rather than maintain competing diagnostic models. Only elide observation work when the owner can establish that the observable state and observation obligations are unchanged.
- Specify what changes invalidate a derived solution, how incoming dependencies are applied, when results become available to other owners, and how coincident transitions are ordered. Use local, explicit mechanisms rather than a universal dependency registry.
- Preserve the timing state needed for persistence and deterministic continuation. Add focused regression cases for partitioning, boundary transitions, command effects and cross-system behavior; measure cost when the workload or growth warrants it.

An optimization that preserves existing semantics is distinct from a deliberate simplification of the model. Provisional gameplay need not receive a speculative detailed model or expensive optimization. Once a feature's gameplay is sufficiently established, review whether finer-grained internal behavior contributes to player decisions, station interactions, latent failures, monitoring, evidence, autonomous actions or planned extensions. If not, a simpler model or lower integration/sampling frequency may be appropriate for every time mode. Demonstrate the relevant behavior and acceptable error bounds with representative scenarios and playtesting; assess save compatibility and future dependencies. Discuss material changes to fidelity, gameplay or technical plausibility with the owner before adopting them. Do not equate lack of a visible instrument with lack of simulation value, or use time acceleration itself as justification for a lower-fidelity substitute.

#### Incremental migration plan (working plan; partially implemented)

Retain the one-second coordinator initially. Prefer small, reversible changes within existing owners; no requirement to migrate every model to a new interface or algorithm. Keep unrelated gameplay development possible through the existing station contract.

| Stage | Scope and completion evidence |
| --- | --- |
| 1. Measure | Profile representative short workloads for invocation counts, sustained cost and latency tails. Retain the uninstrumented laptop baseline; establish repeatable comparison and correctness checks. |
| 2. Electrical pilot | Implemented narrow observations, redundant-history elimination and conservative [conditional solving](ELECTRICAL_SYSTEM.md#conditional-electrical-solving-implemented). Preserve integration and observation cadence. Paired tests show approximately 12% short nominal bulk improvement, 13.51% ten-hour nominal improvement with exact final state/forecast equivalence, and no reproducible distress penalty. The pilot is consolidated; see the [technical baseline](TECHNICAL_BASELINE.md#final-ten-hour-nominal-checkpoint). Retain exact reference comparisons and electrical regressions when extending the model. |
| 3. Shared coordination and observation | First narrow demand/allocation pass implemented and measured; investigate additional demonstrated redundant readiness, demand reconciliation, diagnostic or alert work at existing boundaries. Maintain source clocks, stale evidence, transition order and persisted state; distinguish model work from instrument publication. |
| 4. Selective hybrid adoption | Pilot analytical resource evolution or scheduled transitions in suitable mature models or concrete new features. Expand only where measured benefit or simpler modelling warrants it. Keep inexpensive or time-sensitive fixed-step processes unchanged. |
| 5. Review and consolidate | Reassess the remaining cost, complexity and new-feature conventions. Remove experimental scaffolding that is not needed. Consider global safe-interval skipping only if the residual one-second loop is a demonstrated bottleneck; avoid a generic scheduler, universal event bus or parallel model execution without a concrete requirement. |
| 6. Revisit suspension | Reassess representative long advances on actual hardware and the feasibility of the provisional target. Resume sleep development only after the owner reviews the findings; no mandatory full-station rewrite or completion of all future domains. |

Current domain dispositions: the first electrical pilot and narrow shared coordination pass are implemented; no additional migration is required before developing new gameplay. For future domains, define the needed gameplay state, observations, dependencies, transition ordering and persistence first. Choose ordinary steps, analytical evolution, scheduled transitions or conditional reuse according to those requirements. The electrical pilot illustrates the useful pattern of a coherent derived result, explicit validity conditions, conservative fallback, exact reference tests and measured net benefit, not a shared base class or obligatory algorithm. Revisit existing model costs only when profiles or concrete feature requirements justify the complexity. The environment's present explicit inputs and inexpensive clock progression can remain as-is. Existing communications equipment, satellite mechanics and routing may retain their current interval behavior; optimize proven shared dependencies where worthwhile, without rewriting provisional gameplay. Specifically defer archive-generation/data-transfer-specific optimization while satellite data gameplay remains provisional, despite the measured blocking spike and suspected archive cost in [TECHNICAL_BASELINE.md](TECHNICAL_BASELINE.md#simulation-advancement-baseline). Record this as known debt, not a resolved responsiveness issue. Reassess when the feature is redesigned, retained or removed, or sooner if it materially blocks normal gameplay or representative validation. For other retained bottlenecks, record the reason for deferral and a concrete reconsideration condition in the owning specification or relevant performance baseline; no separate backlog framework is required.

Compare identical starting states and equivalent command schedules across advancement partitions and save/restore continuation. Require discrete transitions, observations and event ordering to match; exact snapshot equality is the initial oracle. Analytical floating-point differences may require explicitly justified tolerances and independent conservation checks, not blanket approximate comparisons. Test threshold crossings, changed dependencies, simultaneous events, transient alerts, fractional clocks and interruption. Separate wall-clock execution budgeting from simulated-time advancement: yielding between steps does not bound latency inside one expensive step.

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
