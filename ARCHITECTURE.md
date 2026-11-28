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

Equipment commands represent what the player can actually operate. Presentation must not bypass equipment rules by arbitrarily changing model variables. Equipment readings may differ from underlying state if required by the game design. Models must not depend on an active page, widget or display refresh; navigating away from an instrument must not stop its equipment.

## State and communication

- Each mutable piece of simulation state has one authoritative owner. Other systems consume its exposed values or issue requests to that owner; avoid independently maintained copies of authoritative state.
- Make dependencies explicit. Supply references or inputs from the owning composition/controller rather than discovering unrelated nodes by scene-tree paths or assuming global state.
- Prefer direct, focused methods for commands and queries. Use signals for meaningful notifications and state changes; keep their origin and consumers traceable. Do not introduce a universal event bus or broad autoload registry by default.
- Coordinate cross-system interactions and update ordering where they matter. Avoid circular initialization dependencies and implicit ordering based on unrelated scene-tree processing.
- Keep configuration/definitions separate from live instances. Godot Resources are suitable for reusable definitions; do not accidentally mutate shared definitions as per-instance state.

## Time and testing

Simulation progression is independent of rendering frequency. When simulation is introduced, give it an explicit time input and a controlled update path; use fixed or otherwise well-defined steps where appropriate. Systems may advance at different rates if their interactions remain consistent. Document time units, ordering and assumptions where they affect system behavior. Do not choose a universal tick rate or introduce a scheduler before a real requirement exists.

Prefer models that can be instantiated, stepped and tested without a graphical scene. Test command validation, state transitions, important system interactions and time-dependent behavior. Where useful, use controlled inputs and seeded randomness to make scenarios repeatable; do not promise cross-platform bitwise determinism without evidence. Test UI and hardware behavior separately on the intended devices.

Begin with straightforward single-threaded execution. Profile actual workloads before introducing concurrency, caches or fidelity changes. Discuss material performance and compatibility compromises with the owner.

## Godot organization

Use scenes for reusable UI and other scene-tree objects, scripts for focused behavior, RefCounted or similarly lightweight objects for models that do not need scene-tree lifecycle, and Resources for reusable data. Use autoloads only for genuinely application-wide lifetime requirements. Keep related scenes, scripts and assets close together; create directories as features justify them.

The existing `ui/` and `tests/` directories are the starting point. Potential future areas include simulation, equipment, data, assets and persistence. Their exact structure should follow implemented features, not a speculative folder plan.

Keep controllers focused. As pages and systems grow, move their content and behavior into dedicated modules instead of accumulating unrelated responsibilities in the entry script. Introduce abstractions when they remove actual duplication or solve a demonstrated problem, not simply to anticipate possible future features.

## Current baseline and open decisions

The native MFD shell, page navigation, input mapping, palette and interface preferences are implemented; [MFD_INTERFACE.md](MFD_INTERFACE.md) is the authoritative reference for their specific contracts. The first simulation/session components are `simulation/station_state.gd` (authoritative initial station conditions and calendar clock) and `simulation/station_session.gd` (lifetime and explicit elapsed-time stepping from Godot's physics callback). The entry controller composes the session and the overview consumes its readings; navigation does not affect progression. Updates are emitted on simulated whole-second boundaries, with 1:1 elapsed time for this initial session. Detailed equipment models, equipment command interfaces and session saving are not implemented. The initial power and communications statuses are scenario conditions, not results of detailed models.

The game concept, simulation domains, equipment definitions, time scale, update frequencies, save format and precise subsystem APIs remain undecided. Establish these in response to concrete gameplay requirements. No generic scheduler, plugin framework, ECS, event bus, persistence framework or empty module scaffolding is required at this stage.
