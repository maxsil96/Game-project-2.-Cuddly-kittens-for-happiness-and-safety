# Logistics system

## Design intent and scope

**Agreed working design; preliminary graphical instruments implemented, logistics simulation not implemented.** LOGISTICS is Meridian's planned major subsystem for automated warehousing, solid-material reclamation, internal distribution, equipment inspection and physical maintenance. It owns the shared servicing infrastructure, including any dedicated automated inspection and repair drones that are eventually introduced. It does not imply that drones perform all maintenance or that every machine requires an external service unit. The facility arrangement and instrument direction below are agreed working designs, subject to revision as the station's systems and overall gameplay become a more coherent experience.

Meridian was provisioned for years, potentially decades, of isolation. Extensive strategic stores, workshops and reclamation infrastructure provide the setting justification for continued servicing without a general material economy. Healthy logistics should operate largely autonomously. The operator supervises capabilities and intervenes when condition, throughput, accessibility or competing priorities warrant it.

Follow [DESIGN_PRINCIPLES.md](DESIGN_PRINCIPLES.md), [SETTING_BRIEF.md](SETTING_BRIEF.md), [ARCHITECTURE.md](ARCHITECTURE.md), [ALERT_SYSTEM.md](ALERT_SYSTEM.md), [MFD_INTERFACE.md](MFD_INTERFACE.md) and [VISUAL_DIRECTION.md](VISUAL_DIRECTION.md). This document owns the agreed resource philosophy and logistics domain direction; equipment-specific faults and operating behavior remain in their respective system specifications.

## Resource philosophy — station-wide

The intended game-wide direction is that modeled consumable resources are renewable or replenishable. Operational stocks may become exhausted; restoring them may require time, energy, functioning infrastructure and operator decisions. Do not introduce permanently depletable material inventories without the owner's explicit reconsideration of this direction. Gameplay also draws on limited operational capacity, equipment availability, information and simulated time. Strategic material reserves are assumed sufficient and have no modeled depletion limit, hidden exhaustion timer or player-managed raw-material inventory. This is a deliberate gameplay abstraction, not a claim of infinite physical supplies or perfect recycling.

Do not introduce a general extraction, mining, crafting or manufacturing economy. Where a physical stock is useful, model only the operational quantity, capacity and replenishment that support meaningful decisions. Scarcity should arise primarily from service capacity, competing demand, outages, time and dependencies rather than cumulative material expenditure. Information and newly available station capabilities remain important forms of progression; see [DATA_SYSTEM.md](DATA_SYSTEM.md).

This policy does not guarantee recovery from every possible station failure, require every resource to be immediately available or prohibit irreversible narrative consequences. Avoid hidden irreversible campaign failure caused by material expenditure. Evaluate dependency deadlocks and the consequences of unrecoverable equipment loss as concrete systems develop.

The implemented finite diesel fuel stock is a legacy exception to be revisited before detailed backup-generator development; see [ELECTRICAL_SYSTEM.md](ELECTRICAL_SYSTEM.md#remaining-development). Its replacement or replenishment mechanism is undecided. Do not silently change the current electrical simulation.

## Strategic reserves and operational availability

| Abstraction | Meaning | Intended treatment |
| --- | --- | --- |
| Strategic reserves | Long-term material supply, including replacement for unrecoverable losses | Assumed sufficient; no tracked remaining quantity or material management |
| Service availability | Ordinary replacement assemblies and workshop/warehouse fulfillment | Model whether a service can be supplied and any meaningful delay or prerequisites; no mandatory part inventory |
| Quantitative operational stocks | Specific ready-to-use supplies where a counter creates meaningful gameplay, such as future ammunition reserves | Limited, may reach zero, replenishable through logistics; model quantities only where justified |

Do not introduce inventories of individual bearings, motors, circuit boards, fasteners or other routine parts by default. A repair may simply require an available service capability. Operational availability is distinct from the existence of sufficient strategic reserves.

## Physical infrastructure

The working facility concept comprises three primary logistics facilities, supported by a large strategic depot and shared internal distribution infrastructure. Distinguish the strategic reserve depot from the operational warehouse: the depot holds the long-term reserves from which replenishment is supported, while the warehouse provides ready-to-use operational supplies. The depot does not introduce a tracked finite inventory or a fourth equally prominent operator instrument.

| Facility | Primary responsibilities |
| --- | --- |
| Strategic depot | Long-term strategic material reserves; supplies both reclamation and warehouse directly for replenishment without requiring recovered materials. |
| Warehouse | Automated storage and retrieval of usable operational supplies and replacement assemblies; receives reclamation output and fulfills dispatches to the service center or other station equipment. |
| Reclamation center | Receives recovered station materials and strategic depot inputs; processes, recovers or refurbishes materials and returns usable output to the warehouse. |
| Service center | Coordinates shared inspection and physical servicing; controls, houses, maintains and dispatches dedicated service units, including inspection and repair drones. May include fixed workshop and servicing machinery. |
| Shared distribution infrastructure | Transfers materials and assemblies between facilities and the wider station, including return flows; not a fourth primary facility. |

Preserve meaningful partial independence between the facilities and distinguish unavailable capacity from ordinary inactivity. Do not apply a single logistics-wide condition value as the sole gate for every function. For example, a warehouse interruption need not prevent an inspection requiring no supplied parts, and an unavailable reclamation center need not immediately stop service units or dispatch of existing usable warehouse stock. The depot is an abstracted supply source, not a general resource economy. The exact equipment, installed capacities, internal transport methods, dependencies and recovery provisions remain open; the conceptual arrangement is not a physical floor plan.

## Warehousing, reclamation and distribution

The automated warehouse provides usable supplies and replacement assemblies. Its availability, capacity and fulfillment of requests depend on functioning equipment and relevant dependencies. Reservation, dispatch, delivery and return may be modeled when meaningful; do not require individual routine authorizations or a fully simulated warehouse.

Meridian's solid-material reclamation infrastructure recovers damaged assemblies and discarded or spent materials. Recovered material is returned to usable stock through abstracted processing or refurbishment. The strategic depot supplies material to the reclamation center and directly to the warehouse, compensating for material that is lost, inaccessible or not recoverable. This establishes the intended material-flow direction, not detailed processing recipes or a decision about every possible degraded-mode supply path.

**Returned materials accelerate replenishment; they are not a mandatory input.** When the necessary service infrastructure is functioning, replenishment from strategic reserves alone must remain possible. Recovery of discarded materials can improve fulfillment time or throughput. Even with no returned materials, including when discarded materials are inaccessible, an otherwise functioning replenishment service must retain a positive replenishment capability when stock needs restoring. Unavailable service infrastructure may interrupt replenishment; lack of returns alone must not. Operational stocks should increase over simulated time according to actual available service rather than appear instantaneously as a UI effect. The exact relationship between returns, processing and replenishment remains open.

Internal distribution delivers supplies and replacement assemblies and returns material for reclamation. The working transport concept combines overhead suspended cargo carriers for inter-facility material flows with local automated handling bots or machinery within facilities; service drones remain visually and functionally distinct. Detailed transport mechanics and local handling equipment are deferred. Model service time, accessibility and transport availability only to the extent required by actual gameplay. Physical vehicle movement, detailed routing, recipes, material composition and a universal manufacturing or transport simulation are not requirements. Normal deliveries and reclamation should be autonomous; expose meaningful priorities, interruptions and service status.

Ammunition is the established example of a future quantitative operational stock. If the contemplated sentry systems are developed, preserve the gameplay intent of visible decreasing local ammunition counters, limited ready-to-use warehouse reserves, and replenishment over simulated time through logistics. Temporary exhaustion is meaningful; campaign-wide material exhaustion is not intended. Recovery of spent materials follows the same abstracted reclamation policy. Defensive equipment, its behavior, capacities and details of resupply remain undecided; this example does not authorize implementation.

## Inspection, maintenance and ownership

LOGISTICS owns shared physical servicing operations and infrastructure, including dedicated automated inspection drones, repair drones and other shared automated service units if introduced. These are logistics assets even when assigned to another subsystem. For shared services, LOGISTICS owns inspection schedules, work orders, assignments, service availability, progress and fulfillment. Distinguish the service performer and coordinator from the owner of the serviced equipment.

The actual physical repair method is deliberately undecided. Plausible alternatives include dedicated mobile service units, fixed servicing machinery, equipment-integrated inspection and maintenance mechanisms, and combinations of these. Major machinery may have built-in servicing capabilities. Do not assume every repair requires a drone, a replacement part, a warehouse transaction or a common repair duration. No specific unit counts, movement system or mandatory fleet-management mechanic are approved.

Equipment owners retain authority over their physical condition, failure behavior, local interlocks, operational readiness and observations. Equipment-integrated mechanisms remain within the relevant equipment owner unless a concrete shared service responsibility warrants another boundary. LOGISTICS may coordinate or supply those operations where appropriate without duplicating their progress or state. Equipment-integrated servicing does not inherently depend on LOGISTICS availability; require that dependency only where the mechanism actually needs a logistics service. Establish one authoritative owner for each operation and state variable; a shared service request is not permission to arbitrarily reset equipment health.

Distinguish routine monitoring and built-in self-diagnostics from a physical inspection service. Equipment-specific monitoring remains with the equipment owner; automated inspection units and shared inspection coordination belong to LOGISTICS. Meridian is intended to perform routine automated equipment inspections where appropriate, independently of player repair requests. The inspection method, coverage and cadence remain deferred; inspection can be performed by shared or built-in mechanisms as justified by the equipment. Inspections may reveal previously undetected conditions only to the extent that functioning inspection capability can observe them. Operational failures, continuous monitoring and targeted diagnostics may provide other evidence. An inspection result is not proof of conditions beyond its actual coverage. Keep physical truth separate from reported evidence, including stale or missing observations.

Distinguish diagnosis, operational recovery (restart or reconfiguration), workaround (degraded operation), and physical repair. A repair may require diagnosis, isolation, access, delivered power, available service capacity, equipment readiness or logistics fulfillment. Use validated equipment-owner commands and outcomes; the affected instrument may initiate or inspect a work order without owning it. Preventative maintenance and the degree of automatic repair authorization remain open.

Maintenance supports operation and preservation of Meridian, not an independent repetitive task economy. Healthy systems should require little routine intervention. Meaningful decisions emerge from actual equipment conditions, diagnostic uncertainty, dependencies, competing service priorities, temporary workarounds and the consequences of unavailable equipment. Do not introduce arbitrary degradation or unnecessary servicing interactions solely to occupy the player's time.

## Relationship to TECHNICAL systems

TECHNICAL is the planned domain for station physical utilities and infrastructure: coolant circulation, thermal management, ventilation, compressed air, plumbing, water reclamation, life support and associated control systems. LOGISTICS handles material and component reclamation, shared inspection and servicing, warehousing and distribution. Water reclamation belongs to TECHNICAL, solid-material reclamation to LOGISTICS.

Use explicit dependency interfaces. For example, logistics machinery may require electrical supply and cooling, while utility machinery may require logistics servicing. This division does not move equipment-specific control, condition or built-in maintenance out of its owner. Exact technical subsystem boundaries and interfaces follow concrete equipment design.

## Recoverability

Design shared servicing infrastructure with credible recovery paths so a single damaged service dependency does not inadvertently prevent all further repairs. Identify circular dependencies during design and verify meaningful degraded operation and recovery as applicable. Possible approaches include redundancy, independently serviceable modules, local servicing mechanisms and limited autonomous recovery.

Slow autonomous restoration of a severely degraded warehouse to a minimum functional level is an exploratory option, not an approved mechanic. Such a capability could permit gradual recovery without immediately restoring full service or every other subsystem. Any implementation must have a credible modeled basis and defined prerequisites rather than spontaneous regeneration. The agreed objective is to avoid unintended dependency deadlocks, not unconditional recovery from all failures. Exact recovery guarantees, minimum capabilities and dependencies remain undecided.

## Unattended operation, observations and persistence

Logistics processes use the same station timeline and causal rules during attended operation and terminal suspension. Configured inspections, replenishment, distribution and servicing progress only when their actual prerequisites permit. Failures, interruptions and completion remain meaningful when the operator is absent. Do not use sleep-specific repair shortcuts or infer that elapsed time alone guarantees successful work.

Apply the [simulation development contract](ARCHITECTURE.md#simulation-development-contract) before implementing each substantial model. Prefer explicit deadlines, accumulated active progress, periodic observations or proportionate analytical advancement where appropriate. Account for changes in dependencies at their actual boundaries, avoid unnecessary per-second scans and preserve coherent state and progress across save/load. Integrate actual delivered power through the existing electrical contract when a consumer is introduced. Use observed conditions for alerts and resumption reports; do not expose hidden truth or invent events. Follow the established persistence and verification contracts.

## Operator instruments and development scope

LOGISTICS is intended as a major subsystem of the unified MFD. Its agreed first overview is an equipment-oriented flow schematic, centered on graphical representations of the WAREHOUSE, RECLAMATION CENTER and SERVICE CENTER. Show the strategic depot as a subordinate supply source and the wider station as an abstract external destination/source within the schematic; neither requires an equally prominent facility graphic. This is a functional topology, not a literal floor plan or a detailed map of every destination.

### Overview flow and activity

Illustrate the following directed relationships. Use graphical paths and directional indications that distinguish material movement from service-unit movement. The wider station may be represented by separate inbound and outbound boundary indications rather than named equipment nodes.

| From | To | Meaning |
| --- | --- | --- |
| Strategic depot | Reclamation center | Strategic reserve inputs for processing |
| Strategic depot | Warehouse | Direct strategic reserve supply |
| Wider station | Reclamation center | Returned materials and recoverable assemblies |
| Reclamation center | Warehouse | Recovered or processed usable stock |
| Warehouse | Service center | Supplies and replacement assemblies for servicing |
| Warehouse | Wider station | Direct supply dispatches to station systems |
| Service center | Wider station | Outbound inspection and repair drones |
| Wider station | Service center | Returning service units |

Show observable facility availability and operational activity, and distinguish idle, active, constrained, interrupted and unavailable evidence where the underlying models support those distinctions. Material-flow graphics should show actual dispatches, transfers or receipt activity when implemented, not merely the existence of a conceptual connection. At overview level show aggregate service-unit activity: numbers being dispatched and expected back, distinguishing inspection and repair units where meaningful; docked/available counts and other relevant summary readings may be added when supported. Distinguish a unit awaiting return from a unit actively returning where that information is available. Do not require per-drone destinations, pathfinding or movement simulation merely to animate the overview. Exact units, transfer-rate/count semantics, animation and visual composition remain subject to the concrete models and instrument design.

The current exploratory overview replaces the passive wider-station label with a compact station-facing activity register aligned under the material-return, supply-dispatch and service-drone paths. Candidate fields are inbound/outbound transfers in transit, next receipt/delivery ETA, dispatched inspection and repair units still away, returning and expected-back counts, and next return ETA. The upper-right supervision readouts cover internal transfers, pending service work and the next scheduled inspection. These are presentation targets, not fixed simulation requirements. Count only operations in the relevant scope; internal facility-to-facility transfers are distinct from station-facing dispatches and returns. A returning unit is a subset of away units, not an additional dispatched unit; expected-back and returning are distinct observations and must not be added together. ETAs are estimates of the next relevant arrival or return in station simulated time, not guaranteed deadlines or an indication that work progresses without prerequisites. Unknown/unimplemented readings remain unavailable (dash), not zero or idle. No aggregate strategic reserve percentage is shown. Refine or remove these fields as concrete gameplay establishes useful semantics.

### Facility navigation

Each of the three primary facility graphics is a direct pointer navigation target opening its corresponding dedicated instrument (WAREHOUSE, RECLAMATION CENTER or SERVICE CENTER). Selection is navigation, not an equipment command; do not require a separate confirmation to open the instrument. Retain the existing shared MFD shell, remembered workspace behavior and fixed BACK hierarchy; BACK from a facility instrument returns to LOGISTICS overview, as does the active subsystem shortcut under the normal MFD rules. Use the existing pointer-first interaction and physical softkey conventions. The depot and station-boundary graphics are informational in the initial overview; dedicated depot/distribution workspaces are not required. The preliminary instrument uses bottom position 5 (F19 / F5 alias); position 4 is reserved for TECHNICAL but remains inactive until that domain has an instrument. DATA remains in position 6 (F20 / F6 alias). Detailed sub-instrument contents remain deferred.

### Preliminary graphical implementation boundary

The first graphical draft establishes the overview, three primary facility graphics in one row (reclamation, warehouse, service center), a subordinate depot directly above reclamation, feeding both reclamation and warehouse, compact upper-right supervision readouts, a station-facing activity register, directed flow paths and navigable preliminary facility instruments. Facility illustrations are preloaded from `the-bunker-game/assets/illustrations/logistics_reclamation.svg`, `logistics_warehouse.svg` and `logistics_service.svg` in that directory. Replace the three placeholder files at the same paths; use white/alpha artwork on a transparent background, preferably landscape near the 156:80 design aspect (placeholder viewBox 156 × 80, 624 × 320 intrinsic pixels). The renderer preserves source aspect ratio, centers art in the available rectangle, tints it by palette, and uses the same texture on the facility detail page. Keep labels, borders, status and route geometry outside the SVG; no asset metadata or exact connection anchors are required for these panel-level connections. The overview depicts inter-facility transport as suspended cargo rails with cross-ties, and all station-facing transport as diagonally marked floor guideways, with service-unit lanes distinguished locally. These are working visual abstractions, not commitments to detailed vehicle routing. External facility captions, compact status footers and aspect-fitted artwork prioritize facility graphics. A narrow reserved command strip below the activity register leaves space for future validated operator controls; empty wells are not interactive. Static routes have no arrowheads; directional activity is conveyed by moving cargo and service-unit glyphs. `CONFIG → DEBUG → LOGISTICS ACTIVITY → PREVIEW ON/OFF` enables an explicitly labelled demonstration over all eight routes using one retained glyph per route, cached arc-length geometry and transform-only frame updates. It is off by default, session-local, reset on successful load, and runs only while the overview is visible. The preview does not populate telemetry, advance actual transfers or mutate/save station state. Normal gameplay routes remain static until owner evidence exists. Keep the distinction between static facility descriptions/topology and unavailable live telemetry explicit. Do not fabricate active transfers, healthy equipment, drone counts, stock levels, work orders or progress, or offer nonfunctional equipment commands as working controls. Live activity and animations must be driven by detached model readings when implemented; any separate developer demonstration must be clearly identified and must not affect gameplay state. Follow the established visual, resolution, palette, input and performance contracts. Detailed facility controls and live simulation are subsequent design work; this graphical draft does not require new persisted simulation state.

Develop incrementally against concrete gameplay. A possible first slice is a persistent equipment fault, observable discovery, a validated maintenance request, timed servicing and equipment-owner restoration. A candidate for design discussion is an electrical contact that fails to move as commanded: distinguish requested switching, actual contact position, latent fault condition and observed evidence under electrical ownership. Shared servicing, if selected for that scenario, must have explicit prerequisites and progress, with restoration applied through the equipment owner and verified by subsequent observations. The candidate does not establish a particular installed contact, initiating event, repair method, timing or required first implementation. Establish the specific servicing concept and equipment dependencies before committing to the mechanic; the preliminary overview does not settle those decisions. Do not build generic repair, inventory, transport or equipment frameworks in advance of a demonstrated need.

## Deferred decisions

- Installed warehouse, workshop and reclamation machinery; capacities, operational stock categories, processing and return benefits.
- Dedicated service units versus fixed or equipment-integrated mechanisms; their actual capabilities, ownership boundaries, power and other dependencies.
- Inspection methods and cadence; fault coverage, service prerequisites, operation progress, interruption, prioritization and automation policy.
- Preventative maintenance, repair outcomes, distribution abstraction and spatial accessibility.
- Recovery mechanisms for the logistics infrastructure itself.
- Future security integration and detailed utility dependencies.
- Detailed facility instruments, refinement of overview composition and graphical assets, observable flow/count semantics, performance measurements and gameplay balancing.

Resolve these when the relevant feature is designed. No implementation is authorized merely by listing a candidate.
