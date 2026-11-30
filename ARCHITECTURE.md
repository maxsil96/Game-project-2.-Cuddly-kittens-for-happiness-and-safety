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
| Data and persistence | Define static specifications and scenario data separately from mutable session state; serialize and restore state through its owners when saving is implemented. |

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

The consumer distribution milestone in [ELECTRICAL_SYSTEM.md](ELECTRICAL_SYSTEM.md) establishes the first real cross-system dependency. Station state coordinates the participating subsystem instances and the electrical model; no instrument mediates their interaction.

- A subsystem owns its equipment behavior and computes requested and minimum useful operating power (kW) for its stable registered consumer ID(s). The electrical domain owns feeder assignment, connection, priority, allocation and reported delivered power. Registration and demand updates are model interfaces; operator configuration is a separate validated command path.
- For each elapsed simulation interval, collect the complete demand vector from participating models and apply changed requests atomically before resolving electrical allocation against the current topology and available resources, then advance energy accounting and dependent equipment using the same allocated interval. Publish coherent readings after the coordinated update. Define precise ordering in implementation; demand changes resulting from evolution affect the next allocation. A command may re-solve and refresh without integrating elapsed energy or advancing dependent equipment.
- Consumers respond to their own delivered power, not global power status or bus energization. Their own models determine partial operation, shutdown, startup, local reserves and recovery consequences. No circular UI calls or independently invented power availability. Prevent demand/response feedback from advancing time twice.
- Keep the initial interface small: stable ID registration, requested/minimum power update and delivered-power readings. Avoid a universal service registry, generic event bus or speculative scheduler. Preserve the provisional residual station load until real consumers replace it; aggregate demand is derived from the registry, not counted separately.
- The electrical model implements per-consumer registration, requested/minimum updates, delivered readings and priority-aware allocation. Communications electronics are the first registered subsystem consumers. Each whole-second station step collects changed requests, snapshots their resolved allocations, integrates electrical energy, advances HF and satellite tasks using interval-start equipment readiness and allocated heater power, advances communications equipment with the same power snapshot, then publishes the next allocation and resulting readiness. A POST completed at the end of an interval cannot retroactively supply link activity during it. Station state coordinates the provisional exclusive rack reservations of active HF and satellite sessions, refreshing availability after interruptions. Satellite data sessions consume the satellite model's resulting observation for that interval, with no delivery at LOS; retained local/remote data records are simulation-owned. The shared external infrastructure model advances once per station interval before link observation; the network router consumes the resulting local session readiness, capacity and busy state after native transfers, but before publication. It owns directory authorization, per-path verification evidence and one transaction per local uplink (one status query per destination); the world owns remote conditions. A common per-interval byte budget prevents simultaneous routed traffic from double-spending intermediate edge capacity. Routed elapsed, transit and reply-wait timing are separate; received report freshness is independent of connectivity and belongs to the service data, not the path. Native transfers that finish during the interval still occupy their own uplink for that interval. Accepted electrical commands refresh current communications power state without advancing time. See [ELECTRICAL_SYSTEM.md](ELECTRICAL_SYSTEM.md) and [COMMUNICATIONS_SYSTEM.md](COMMUNICATIONS_SYSTEM.md).

### Electrical observations

Station state owns the electrical diagnostic observer and bounded event history. It samples coherent electrical readings after command-driven supply refresh and completed intervals; current assessments are pure read-only queries. It does not own equipment state or influence allocation. Event history is separate from the station-wide active alert framework; see [ELECTRICAL_SYSTEM.md](ELECTRICAL_SYSTEM.md).

### Station-wide alerts

Station state owns a shared active alert framework and reconciles conditions returned by explicit subsystem collectors at coherent simulation boundaries. Owners update evidence and hysteresis during observation; collectors return detached conditions without changing state. Each source owns its diagnostic logic, alert policy and observable conditions; the framework handles only active records, lifecycle and ordering. Subsystem diagnostics and event history remain independent. See [ALERT_SYSTEM.md](ALERT_SYSTEM.md) for the producer contract, lifecycle and operator-facing design.

## Time and testing

Station calendar time, scenario elapsed time and playable elapsed time are views of one simulation timeline. The current provisional epoch is 2026-02-09 08:00 station time; gameplay begins at T+72 hours (2026-02-12 08:00), with zero playable elapsed time. Whole-second steps advance in sequence even during a multi-second update. Normal external service outage history is distinct from scenario time and remains a scenario condition until normal-service restoration is implemented; auxiliary HF link verification is modeled separately. The shared external environment is station-owned in `simulation/station_environment.gd`; explicit temperature and freezing-precipitation conditions drive antenna icing. Other inputs and dynamic weather are introduced when concrete consumers require them.

Simulation progression is independent of rendering frequency. When simulation is introduced, give it an explicit time input and a controlled update path; use fixed or otherwise well-defined steps where appropriate. Systems may advance at different rates if their interactions remain consistent. Document time units, ordering and assumptions where they affect system behavior. Do not choose a universal tick rate or introduce a scheduler before a real requirement exists.

Prefer models that can be instantiated, stepped and tested without a graphical scene. Test command validation, state transitions, important system interactions and time-dependent behavior. Where useful, use controlled inputs and seeded randomness to make scenarios repeatable; do not promise cross-platform bitwise determinism without evidence. Test UI and hardware behavior separately on the intended devices.

Begin with straightforward single-threaded execution. Profile actual workloads before introducing concurrency, caches or fidelity changes. If repeated reading construction is costly, reuse a coherent detached reading within the same publication boundary and avoid redundant refresh work; preserve observation boundaries and redraw signatures. Discuss material performance and compatibility compromises with the owner.

Session time control pauses simulation while CONFIG is active (without pausing the scene tree) and supports 1x and 5x real-time progression. The fixed physics callback scales elapsed input; StationState retains its fractional time and executes the same ordered whole-second steps. Explicit simulated-time advances remain unscaled and respect CONFIG pause. Speed is session-local and defaults to 1x. Future long advances must use bounded batches of the existing ordered steps; the audit found synchronous long advances block the calling thread, not a need for a general scheduler or concurrency.

## Persistence and developer tools

Persistence (audit SAVE-001) is being implemented in owner-defined slices. The initial file transport uses five fixed slots under user://saves, a versioned object-free Variant envelope, length and SHA-256 corruption checks, a provisional 64 MiB payload limit, and verified same-directory temporary-file replacement. It preserves integer and byte-array data and rejects unsupported versions; no gameplay save/load is exposed until the complete owner schema and detached restoration are implemented. The environment, alert manager, electrical equipment model, electrical diagnostic observer, communications electronics, HF link and external infrastructure export detached state and validate restoration. Communications persistence retains latent component health independently of POST evidence, partial POST and HF exchange phases, remote conditions and accepted uploads independently of local acknowledgments. Satellite owners preserve independent ordinary and shared long-range sessions, mechanical truth and observed RF/ice evidence, registration and transfer phase, pending and retained payloads. Restore uses the already installed known catalogue and actual world; an upload awaiting ACK must agree with the remote accepted record. No new RF sample, dish movement or transfer is executed during restoration. The router restores authorized known paths, historical reports (including withdrawn known nodes), evidence and retry clocks, queue order, in-flight exchange phases and latent loss flags, rotation and interval counters. Its saved local links must agree with restored owner links; validation uses known topology, not actual remote conditions. Catalogue membership and revision are restored on a fresh station against the fixed actual baseline before owner snapshots. Electrical restore requires the installed consumer registry, reconstructs the forecast on a detached model, and rejects snapshots whose startup or AUTO state changes during that solve; previous diagnostic observations, event sequence and reserve hysteresis are restored without publishing new observations. Define the complete coherent snapshot boundary and owner schemas before enabling gameplay saves. Serialize authoritative owner state, not public readings: fractional time, scenario inputs and hidden conditions, actual and known orbital catalogue membership/revision, energy/fuel, active machinery startup and AUX timers, control intent, POST progress, shared long-range satellite configuration/session state, pending exchange phases and payloads, byte offsets, remote delivery versus local acknowledgment, routing evidence/retry clocks, retained records and diagnostic/alert history including hysteresis and lifecycle timestamps. Restore into a detached candidate station before ticking or publishing; rebuild derived allocations and reservations deliberately, and swap only after validation. Failed restoration leaves the live session untouched. Define the last-interval traffic sample contract. Test corrupt data, invalid IDs/bounds, and continuous-versus-restored execution; support active-operation saves only for states with tested round trips. Full owner schemas, compatibility migrations and supported gameplay save operations remain to be implemented.

For future developer tools, use validated owner inputs and explicit station transactions; distinguish scenario truth from observed telemetry. Group simultaneous demand edits atomically, and respect timed observation and POST rather than instantly revealing changed latent conditions. Keep developer operations separate from normal player commands. Record reproducible scenario inputs and provide explicit pause/step semantics when those tools are designed.

## Godot organization

Use scenes for reusable UI and other scene-tree objects, scripts for focused behavior, RefCounted or similarly lightweight objects for models that do not need scene-tree lifecycle, and Resources for reusable data. Use autoloads only for genuinely application-wide lifetime requirements. Keep related scenes, scripts and assets close together; create directories as features justify them.

The existing `ui/` and `tests/` directories are the starting point. Potential future areas include simulation, equipment, data, assets and persistence. Their exact structure should follow implemented features, not a speculative folder plan.

Keep controllers focused. As pages and systems grow, move their content and behavior into dedicated modules instead of accumulating unrelated responsibilities in the entry script. Introduce abstractions when they remove actual duplication or solve a demonstrated problem, not simply to anticipate possible future features.

## Current baseline and open decisions

The native MFD shell, page navigation, input mapping, palette and interface preferences are implemented; [MFD_INTERFACE.md](MFD_INTERFACE.md) is the authoritative reference for their specific contracts. The first simulation/session components are `simulation/station_state.gd` (authoritative initial station conditions and calendar clock) and `simulation/station_session.gd` (lifetime and explicit elapsed-time stepping from Godot's physics callback). The entry controller composes the session and the overview consumes its readings; ordinary instrument navigation does not affect progression; CONFIG explicitly pauses at the session boundary. Updates are emitted after advances crossing simulated whole-second boundaries. The station state owns the electrical and communications models and coordinates them at whole simulated seconds. The main power status is derived from served versus requested electrical demand; communications electronics have real power state and timed local startup/POST through validated session commands. The station also owns the first direct HF link and automated relay model; acquisition, supervision and data exchange consume actual equipment readiness and advance independently of presentation. Normal external service status and other unmodeled states remain scenario conditions. The electrical model exposes detached readings and validated command/input methods. Basic electrical operator commands now pass through the station session and notify instruments immediately; detailed equipment behavior, other equipment models and session saving remain future work.

The electrical domain has an initial implemented power/energy model; [ELECTRICAL_SYSTEM.md](ELECTRICAL_SYSTEM.md) records its design and current scope. Other domain designs, detailed equipment definitions, future time modes, update frequencies, complete save schemas and precise subsystem APIs remain to be developed. Establish these in response to concrete gameplay requirements. No generic scheduler, plugin framework, ECS, event bus, persistence framework or empty module scaffolding is required at this stage.
