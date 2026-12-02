# Logistics system

## Design intent and scope

**Agreed working design; not implemented.** LOGISTICS is Meridian's planned major subsystem for automated warehousing, solid-material reclamation, internal distribution, equipment inspection and physical maintenance. It owns the shared servicing infrastructure, including any dedicated automated inspection and repair drones that are eventually introduced. It does not imply that drones perform all maintenance or that every machine requires an external service unit.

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

## Warehousing, reclamation and distribution

The automated warehouse provides usable supplies and replacement assemblies. Its availability, capacity and fulfillment of requests depend on functioning equipment and relevant dependencies. Reservation, dispatch, delivery and return may be modeled when meaningful; do not require individual routine authorizations or a fully simulated warehouse.

Meridian's solid-material reclamation infrastructure recovers damaged assemblies and discarded or spent materials. Recovered material is returned to usable stock through abstracted processing or refurbishment. The strategic reserves compensate for material that is lost, inaccessible or not recoverable.

**Returned materials accelerate replenishment; they are not a mandatory input.** When the necessary service infrastructure is functioning, replenishment from strategic reserves alone must remain possible. Recovery of discarded materials can improve fulfillment time or throughput. Even with no returned materials, including when discarded materials are inaccessible, an otherwise functioning replenishment service must retain a positive replenishment capability when stock needs restoring. Unavailable service infrastructure may interrupt replenishment; lack of returns alone must not. Operational stocks should increase over simulated time according to actual available service rather than appear instantaneously as a UI effect. The exact relationship between returns, processing and replenishment remains open.

Internal distribution delivers supplies and replacement assemblies and returns material for reclamation. Model service time, accessibility and transport availability only to the extent required by actual gameplay. Physical vehicle movement, detailed routing, recipes, material composition and a universal manufacturing or transport simulation are not requirements. Normal deliveries and reclamation should be autonomous; expose meaningful priorities, interruptions and service status.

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

LOGISTICS is intended as a major subsystem of the unified MFD. Candidate workspaces are warehouse/service availability, reclamation, distribution and maintenance/inspection. These are possible groupings, not required separate pages. Exact layout, navigation and softkey assignment are deferred. Provide useful operational readings, status, configuration and intervention where warranted; do not add controls without underlying capabilities.

Develop incrementally against concrete gameplay. A possible first slice is a persistent equipment fault, observable discovery, a validated maintenance request, timed servicing and equipment-owner restoration. A candidate for design discussion is an electrical contact that fails to move as commanded: distinguish requested switching, actual contact position, latent fault condition and observed evidence under electrical ownership. Shared servicing, if selected for that scenario, must have explicit prerequisites and progress, with restoration applied through the equipment owner and verified by subsequent observations. The candidate does not establish a particular installed contact, initiating event, repair method, timing or required first implementation. Establish the initial logistics infrastructure and servicing concept before committing to the mechanic or instrument layout. Do not build generic repair, inventory, transport or equipment frameworks in advance of a demonstrated need.

## Deferred decisions

- Installed warehouse, workshop and reclamation machinery; capacities, operational stock categories, processing and return benefits.
- Dedicated service units versus fixed or equipment-integrated mechanisms; their actual capabilities, ownership boundaries, power and other dependencies.
- Inspection methods and cadence; fault coverage, service prerequisites, operation progress, interruption, prioritization and automation policy.
- Preventative maintenance, repair outcomes, distribution abstraction and spatial accessibility.
- Recovery mechanisms for the logistics infrastructure itself.
- Future security integration and detailed utility dependencies.
- Instrument organization, presentation, performance measurements and gameplay balancing.

Resolve these when the relevant feature is designed. No implementation is authorized merely by listing a candidate.
