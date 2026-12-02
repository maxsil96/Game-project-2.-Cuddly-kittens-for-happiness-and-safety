# Logistics system

## Design intent and scope

**Status:** graphical overview, preliminary facility instruments and developer activity preview implemented; logistics simulation and operational controls not implemented.

LOGISTICS is Meridian's major subsystem for automated warehousing, solid-material reclamation, internal distribution, equipment inspection and physical maintenance. It owns the shared servicing infrastructure, including distinct dedicated inspection and repair drone fleets (agreed design, not implemented). It does not imply that drones perform all maintenance or that every machine requires an external service unit. The facility arrangement and instrument direction below are agreed working designs, subject to revision as the station's systems and overall gameplay become a more coherent experience.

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
| Service center | Coordinates shared inspection and physical servicing; operates separate inspection and repair drone bays and a material handoff station. See [service center design](#service-center-and-drone-operations). |
| Shared distribution infrastructure | Transfers materials and assemblies between facilities and the wider station, including return flows; not a fourth primary facility. |

Preserve meaningful partial independence between the facilities and distinguish unavailable capacity from ordinary inactivity. Do not apply a single logistics-wide condition value as the sole gate for every function. For example, a warehouse interruption need not prevent an inspection requiring no supplied parts, and an unavailable reclamation center need not immediately stop service units or dispatch of existing usable warehouse stock. The depot is an abstracted supply source, not a general resource economy. Installed capacities, detailed equipment mechanisms, transport mechanics and unresolved dependencies remain open; the conceptual arrangement is not a physical floor plan.

## Warehousing, reclamation and distribution

The automated warehouse provides usable supplies and replacement assemblies. Its availability, capacity and fulfillment of requests depend on functioning equipment and relevant dependencies. Reservation, dispatch, delivery and return may be modeled when meaningful; do not require individual routine authorizations or a fully simulated warehouse.

Meridian's solid-material reclamation infrastructure recovers damaged assemblies and discarded or spent materials. Recovered material is returned to usable stock through abstracted processing or refurbishment. The strategic depot supplies material to the reclamation center and directly to the warehouse, compensating for material that is lost, inaccessible or not recoverable. This establishes the intended material-flow direction, not detailed processing recipes or a decision about every possible degraded-mode supply path.

**Returned materials accelerate replenishment; they are not a mandatory input.** When the necessary service infrastructure is functioning, replenishment from strategic reserves alone must remain possible. Recovery of discarded materials can improve fulfillment time or throughput. Even with no returned materials, including when discarded materials are inaccessible, an otherwise functioning replenishment service must retain a positive replenishment capability when stock needs restoring. Unavailable service infrastructure may interrupt replenishment; lack of returns alone must not. Operational stocks should increase over simulated time according to actual available service rather than appear instantaneously as a UI effect. The exact relationship between returns, processing and replenishment remains open.

Internal distribution delivers supplies and replacement assemblies and returns material for reclamation. The working transport concept combines overhead suspended cargo carriers between logistics facilities, floor-based transport to and from the wider station, and local automated handling bots or machinery within facilities. Dedicated service units remain visually and functionally distinct. Detailed transport mechanics and local handling equipment are deferred. Model service time, accessibility and transport availability only to the extent required by actual gameplay. Physical vehicle movement, detailed routing, recipes, material composition and a universal manufacturing or transport simulation are not requirements. Normal deliveries and reclamation should be autonomous; expose meaningful priorities, interruptions and service status.

Ammunition is the established example of a future quantitative operational stock. If the contemplated sentry systems are developed, preserve the gameplay intent of visible decreasing local ammunition counters, limited ready-to-use warehouse reserves, and replenishment over simulated time through logistics. Temporary exhaustion is meaningful; campaign-wide material exhaustion is not intended. Recovery of spent materials follows the same abstracted reclamation policy. Defensive equipment, its behavior, capacities and details of resupply remain undecided; this example does not authorize implementation.

## Inspection, maintenance and ownership

The following is agreed working design, not implemented gameplay. Healthy equipment and servicing infrastructure should operate largely autonomously. The operator intervenes when faults, diagnostic uncertainty, degraded maintenance capabilities, competing service demands or significant damage warrant it; maintenance is not an independent repetitive task economy.

LOGISTICS owns shared physical servicing infrastructure, distinct inspection and repair drone fleets, external inspection schedules, shared service orders, assignments, service availability, progress and fulfillment. Equipment owners retain authority over actual physical condition, failure behavior, local interlocks, operational readiness, local maintenance mechanisms and equipment observations. LOGISTICS coordinates work and supplies but does not independently diagnose hidden equipment truth or reset equipment health.

### Equipment-integrated automated maintenance

Reserve integrated automated physical repair for major heavy machinery rather than every station device. The initial equipment direction is:

| Equipment | Agreed maintenance direction |
| --- | --- |
| Geothermal generating machinery | Integrated automatic inspection and repair capabilities |
| Diesel backup generator or its eventual replacement | Integrated automatic inspection and repair capabilities |
| Major TECHNICAL machinery | Integrated capabilities where appropriate; identify the specific installations during technical-system design |
| Inspection and repair drone bays | Integrated maintenance with an exceptional powered minimum-recovery capability; see [bay recovery](#bay-recovery-and-fleet-replacement) |
| Simpler equipment, e.g. switchgear | External routine physical inspection and repair; built-in operational monitoring/diagnostics as supported |

The list establishes the intended distinction, not a complete equipment inventory or a universal fault model. Sophisticated diagnostics alone do not imply physical self-repair. Exact local mechanisms, supported fault classes and the remaining heavy machinery equipped with them are equipment-specific decisions.

An integrated maintenance system automatically inspects and reports the conditions within its coverage, and repairs supported faults when prerequisites permit. It may request an abstract material delivery from the warehouse for a local repair or request external inspection/repair when its capabilities are insufficient. Routine requests should generally be autonomous. Local work does not inherently depend on LOGISTICS availability unless a real service or supply is required.

The maintenance hardware itself can fail or degrade independently of the primary machinery. Loss of local inspection or repair does not necessarily stop the primary machine; surviving operational sensors may still report useful evidence. External inspection drones must be able to examine both the machine and its integrated maintenance hardware, and external repair drones must be able to service supported failures of that hardware. Include the integrated maintenance systems in the routine external inspection rota even when their local capabilities are healthy. External findings can identify a need for further investigation or intervention rather than revealing all hidden conditions.

### Observations and fault discovery

Separate actual physical condition, observable operational symptoms and diagnosed causes. For example, a switchgear contact that fails to move as commanded may immediately produce a position mismatch or unexpected circuit behavior. The equipment owner reports that evidence without revealing the precise mechanical cause until an applicable physical inspection or other sufficiently capable diagnostic method identifies it. Do not prescribe a particular installed contact or fault mechanism here.

Local monitoring, local automated inspection and external drone inspection are distinct evidence sources. Record the last successfully acquired external inspection and its acquisition timestamp for each covered equipment target; show the latest received result and its original acquisition time when viewing that equipment. A completed inspection whose report has not yet been received does not update operator knowledge. Retain the last known physical findings and their age when inspection becomes overdue or unavailable, clearly distinguishing stale/unverified information from current operational telemetry. Do not refresh an observation merely because a scheduled deadline has elapsed. Inspection reveals only conditions within its actual coverage; a fault can exist before it is detected.

### External inspection service

Inspection drones are a distinct type from repair drones. Routinely inspect all equipment requiring external physical inspection, including the integrated maintenance hardware above. Equipment-specific cadence and coverage can differ. The service center coordinates the external schedule autonomously; the operator can also request a targeted inspection without waiting for the normal rota. Such a request is expedited work, not instantaneous diagnosis: it remains subject to available capacity, dispatch/travel time and inspection prerequisites.

Routine inspections may be abstracted as scheduled equipment inspections fulfilled through available service capacity, without individual persistent work orders or explicit drone journeys for every ordinary check. Individually modeled inspection drones assigned to abstract routine duty contribute effective inspection capacity, rather than following explicit equipment-to-equipment journeys. Effective capacity includes ordinary travel, charging and turnaround. Sufficient capacity maintains the intended schedule; fewer contributing drones delay work, and zero usable capacity prevents new inspection fulfillment. Already distributed routine work can continue autonomously during a service center outage within its endurance and other prerequisites; see [outage behavior](#autonomous-operations-and-observation-loss). Do not require the entire installed fleet to be available for any work to progress. Targeted work and routine work must share the same capacity without double-counting committed units.

The service center must expose aggregate schedule health so the operator does not have to inspect every instrument to discover overdue work. Report inspection delays and overdue coverage, with a means of identifying affected equipment; exact register fields, delay statistics and prioritization rules remain to be designed. Preserve the distinction between intended due time and delayed fulfillment so overdue work is not hidden by pushing the schedule forward. Restored capacity permits overdue work to resume; it does not instantly refresh every equipment observation.

### Repair escalation and authorization

Use the following capability hierarchy where applicable; it is not a mandatory sequence for every fault.

| Service | Intended behavior |
| --- | --- |
| Autonomous local repair | Integrated maintenance corrects supported faults with local capability. |
| Material-assisted local repair | Local maintenance obtains abstract replacement supplies and completes the supported repair itself. |
| External repair | Dedicated repair drones or another explicitly supported shared mechanism perform work the equipment cannot do locally. |
| Significant recovery | Severe degradation may require operator investigation, authorization, reconfiguration or restoration of prerequisites before repair is possible. Exact mechanics deferred. |

Do not require every repair to consume materials, use a drone or take a common duration. Ordinary integrated maintenance and appropriate external requests/dispatches should operate autonomously; some equipment and faults require manual repair requests, and significant external repairs generally warrant operator authorization. Leave room for meaningful manual recovery after major failures or events. The exact automatic/manual classification, dispatch priorities, required materials and eligibility are equipment-specific design decisions.

Distinguish diagnosis, operational recovery (restart or reconfiguration), workaround (degraded operation) and physical repair. Work may require diagnosis, isolation, access, delivered power, available service capacity, equipment readiness or logistics fulfillment. Validate the applicable prerequisites and apply physical repair outcomes through the equipment owner. A completed service is not permission to repair unrelated faults or expose unobserved conditions. Subsequent observations establish the resulting known condition.

### Shared servicing integration

Develop the service center first, with real shared servicing behavior and explicit equipment-owner boundaries. A minimal integration contract should cover stable target identity, supported service, eligibility/prerequisites, inspection outcome, accepted completion and subsequent observations. These are responsibilities, not finalized method signatures. The station coordinator mediates explicit requests and outcomes; equipment owners need not duplicate the shared schedule or repair queue, and LOGISTICS need not know the internal workings of every machine.

Use clearly identified development/test fixtures where other equipment owners do not yet implement faults and servicing. Integrate at least one real equipment owner early enough to validate the contract before broad adoption by other subsystem development work. Do not introduce permanent fictional test equipment, a universal component-level damage model, or a generic repair framework in advance of demonstrated need. Concrete interfaces, fleet sizes, scheduling algorithm, dispatch/travel/turnaround durations and electrical ratings remain open.

## Service center and drone operations

Agreed working design; not yet implemented. The service center is the first functional logistics facility to develop. Model its equipment and individually identifiable drones, but abstract routine operations and physical travel. No detailed robot navigation, component-level damage simulation or general manufacturing economy is required.

### Physical equipment and capacity

| Equipment | Responsibilities |
| --- | --- |
| Inspection drone bay | Accommodates its assigned inspection fleet; docking, charging, diagnostics, specialized repair and replacement assembly. |
| Repair drone bay | Corresponding functions for the distinct repair fleet. |
| Material handoff station | Receives and stages abstracted supplies delivered from the warehouse for collection by drones and use by bay machinery. |

The bays have integrated automated maintenance and independently meaningful availability. Distinguish charging, repair, production and dispatch capabilities where their loss has different operational consequences. A failed material handoff may interrupt material-dependent operations without necessarily stopping inspection or work that already has the required materials. Shared coordination and reporting are service center functions; exact controller hardware and division of electrical consumers remain to be designed.

Each bay has a finite assigned fleet capacity, not merely a count of occupied physical docks. Deployed, returning, disabled and repair-bound drones continue to occupy their assigned slots. Reserve an available slot for each accepted replacement production operation until resolved; do not allow existing assigned units plus reserved production slots to exceed installed capacity. Each produced unit has its own identity and cannot inherit an abandoned unit's outstanding assignments or inspection evidence.

### Drone state and readiness

Model stable individual identity, drone type, assigned bay, condition/readiness, operational state and any explicit assignment. The normal operational distinctions are:

| State | Meaning |
| --- | --- |
| Ready | Available for assignment. |
| Routine | Contributing to an abstract routine service pool (initially inspection). |
| Assigned | Committed to an explicit inspection, repair or retrieval operation, including required travel. |
| Returning | Returning to the assigned bay. |
| Turnaround | Docked, restoring charge and ordinary readiness. |
| Disabled | Unable to return or work independently; awaiting recovery or abandonment. |
| Retrieving | Disabled drone is the subject of an active retrieval operation. |
| Bay repair | Undergoing specialized repair in its bay. |

These are operational distinctions rather than required enum names or a complete transition graph. Keep task progress separate from unit availability where needed. A drone may contribute to only one capacity-consuming operation at a time; a targeted assignment removes its routine contribution for the period of commitment. Do not equate an available fleet slot with an available drone.

Initially abstract energy as readiness, timed powered turnaround and bounded autonomous endurance rather than continuous individual battery charge. Explicit dispatches require sufficient readiness for the supported assignment. Normal charging and travel of routine drones are included in effective capacity; do not simulate every charging cycle. Loss of sustained charging capability must eventually reduce routine capacity (e.g. through endurance deadlines), not stop all drones instantaneously or permit indefinite activity. Exact duration, recharge and interruption rules remain to be designed. Detailed battery modeling is deferred unless justified by gameplay.

### Disabled drone retrieval and abandonment

Drones are complex equipment: full repair is performed only in the appropriate bay. A repair drone can recover a disabled drone in the field by restoring sufficient mobility for its return; it does not restore normal service readiness there.

The operator can request retrieval of a disabled drone. Abstract retrieval as a timed operation that occupies one available repair drone until the disabled unit has been returned to its bay. Then release the retrieving repair drone for ordinary readiness/turnaround and begin the recovered unit's timed bay repair when prerequisites permit. The disabled unit retains its slot throughout. Interrupted retrieval must not silently complete or free capacity before the relevant outcome; exact interruption and recovery rules follow the operation design.

The operator may instead explicitly **ABANDON** a disabled drone after confirmation. This irreversibly removes it from the recoverable fleet and releases its assigned slot. Abandonment authorizes replacement production in that slot, including reservation of capacity while production is pending or active. Validate identity, eligibility and conflicting retrieval commitments; abandonment must not leave an orphaned assignment or allow a later recovery of the removed unit. Replacement is a timed bay operation, not immediate respawn. Producing a new drone from scratch should take longer than ordinary retrieval and bay repair under comparable functioning conditions. Exact durations, material costs, cancellation semantics and automatic replenishment of other empty slots remain open.

### Bay recovery and fleet replacement

The two drone bays have an exceptional autonomous minimum-recovery guarantee. Given sufficient delivered electrical power over time, each must restore enough of its own functionality to enable the player to recover the fleet, even if no drones are available. This minimum recovery cannot require an external drone or an unavailable external material delivery. Represent it as a credible local maintenance capability with elapsed progress; do not grant instantaneous restoration or require the player to solve the same circular dependency first.

Distinguish inoperative, minimum-functional and fully operational capability. Minimum functionality must permit drone production and specialized servicing at least at limited capacity, with the essential readiness/dispatch capabilities needed to recover the fleet. Full functionality may require further servicing or supplies. Drone production uses abstracted warehouse materials as appropriate; distinguish the guaranteed local recovery of the bay from ordinary supply-dependent fleet production. Check that the actual minimum fleet recovery path is feasible under its material and other station dependencies; do not introduce a requirement for an existing drone to manufacture its replacement. The guarantee concerns powered bay recovery and avoiding drone-fleet deadlocks, not unconditional restoration of the entire station or its electrical supply. Exact recovery mechanisms, throughput and power requirements remain to be designed.

Together, powered autonomous bay recovery and operator-authorized abandonment/replacement address the case in which every drone of a fleet is disabled and every slot remains assigned. Test both a full disabled fleet with a working bay and loss of all repair drones with damaged bays. Preserve meaningful loss, repair time and degraded capacity; do not silently create extra units or delete disabled units to make recovery possible.

### Autonomous operations and observation loss

Dispatched drones are autonomous. A service center power or reporting outage is not by itself a reason to stop already committed inspections, repairs, retrieval or return travel. They can continue within their remaining endurance, actual task prerequisites and local capabilities. Existing distributed routine inspection work likewise continues while its drones can sustain it; do not distribute new assignments through unavailable coordination infrastructure. New dispatch requires functioning dispatch capability. Charging, bay repair and production require their actual powered machinery and applicable supplies. A drone's own failure or loss of a task prerequisite can interrupt work independently of the center.

Distinguish completion of physical work from receipt of its report. Retain inspection findings acquired during an outage pending delivery through the relevant functioning observation path. On restoration, reconcile the actual fleet and service state and deliver retained valid findings with their original acquisition timestamps; do not resample past conditions as if observed earlier. The equipment owner may independently report current operational evidence (including restored functionality) through its own functioning telemetry.

When the service center's relevant telemetry is unavailable, live drone assignments, service progress, countdowns and ETAs must be unavailable in the service center and in equipment instruments that depend on those readings. Previously received information may remain visible if marked stale with its observation time; do not extrapolate it as live progress or expose hidden completions. Preserve pending reports and distinguish completed, reported and still-pending work across save/load. Exact reporting path, retention bounds and delivery ordering follow the concrete integration contract.

## Relationship to TECHNICAL systems

TECHNICAL is the planned domain for station physical utilities and infrastructure: coolant circulation, thermal management, ventilation, compressed air, plumbing, water reclamation, life support and associated control systems. LOGISTICS handles material and component reclamation, shared inspection and servicing, warehousing and distribution. Water reclamation belongs to TECHNICAL, solid-material reclamation to LOGISTICS.

Use explicit dependency interfaces. For example, logistics machinery may require electrical supply and cooling, while utility machinery may require logistics servicing. This division does not move equipment-specific control, condition or built-in maintenance out of its owner. Exact technical subsystem boundaries and interfaces follow concrete equipment design.

## Recoverability

Design shared servicing infrastructure with credible recovery paths so a single damaged service dependency does not inadvertently prevent all further repairs. Identify circular dependencies during design and verify meaningful degraded operation and recovery as applicable. Possible approaches include redundancy, independently serviceable modules, local servicing mechanisms and limited autonomous recovery.

Slow autonomous restoration of a severely degraded warehouse to a minimum functional level is an exploratory option, not an approved mechanic. Such a capability could permit gradual recovery without immediately restoring full service or every other subsystem. Any implementation must have a credible modeled basis and defined prerequisites rather than spontaneous regeneration. The agreed general objective is to avoid unintended dependency deadlocks, not unconditional recovery from all failures. The [powered drone-bay minimum recovery and fleet replacement guarantee](#bay-recovery-and-fleet-replacement) is an explicit exception to the otherwise equipment-specific recovery design; the warehouse recovery option remains exploratory. Other minimum capabilities and dependencies remain undecided.

## Unattended operation, observations and persistence

Logistics processes use the same station timeline and causal rules during attended operation and terminal suspension. Configured inspections, replenishment, distribution and servicing progress only when their actual prerequisites permit. Failures, interruptions and completion remain meaningful when the operator is absent. Do not use sleep-specific repair shortcuts or infer that elapsed time alone guarantees successful work.

Apply the [simulation development contract](ARCHITECTURE.md#simulation-development-contract) before implementing each substantial model. Prefer scheduled inspection deadlines and capacity-aware fulfillment for routine work, and explicit deadlines or accumulated active progress for targeted inspections, repairs, retrieval, turnaround, bay recovery and replacement production. Account for endurance, capacity, delivered power and observation-path transitions at their actual boundaries. Use proportionate analytical advancement where justified; avoid modeling individual vehicle journeys or creating work orders merely to represent routine activity. Account for changes in dependencies at their actual boundaries, avoid unnecessary per-second scans and preserve coherent state and progress across save/load. Integrate actual delivered power through the existing electrical contract when a consumer is introduced. Use observed conditions for alerts and resumption reports; do not expose hidden truth or invent events. Follow the established persistence and verification contracts.

## Operator instruments and development scope

The implemented overview is an equipment-oriented flow schematic with reclamation, warehouse and service center in one row. The subordinate strategic depot above reclamation feeds both reclamation and warehouse. The wider station is represented by station-facing activity registers, not another facility. This is a functional topology, not a literal floor plan or a map of individual destinations.

### Overview flow and activity

The implemented schematic represents the following directed relationships; actual transfers are not yet simulated.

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

The preliminary readout layout provides the following presentation targets. All numerical readings are currently unavailable; the fields do not establish mandatory model quantities.

| Region | Readings |
| --- | --- |
| Facility footers | Local availability and operating status |
| Supervision | Internal moves, service queue, next inspection |
| Material returns | In transit, next receipt ETA |
| Supply dispatch | In transit, next delivery ETA |
| Service drones | Away (inspection / repair), returning / due back, next return ETA |

As mechanics become available, distinguish idle, active, constrained, interrupted and unavailable evidence. Count only operations in the relevant scope: internal moves are distinct from station-facing dispatches/returns; returning units are a subset of away units, and returning and expected-back counts must not be added together. ETAs estimate the next relevant arrival or return in station simulated time, not a guarantee of work without prerequisites. Unknown readings remain unavailable, not zero or idle. No aggregate strategic reserve percentage is shown. Docked/available units and other summary readings may be added when justified; detailed destinations, assignments and work orders belong in the relevant facility instruments. Refine or remove fields when concrete gameplay establishes useful semantics.

### Service center supervision (agreed direction)

The functional service center instrument will expose separate bay capabilities, fleet slot occupancy and individual drone readiness/assignments, material handoff availability, explicit operation status (including retrieval, bay repair and production), and routine inspection schedule health with overdue coverage/delays and affected equipment. Provide eligible retrieval and confirmed abandonment/replacement controls. Equipment instruments show their own external inspection timestamp and applicable findings, and expose supported inspection/repair requests through validated interfaces. Mark service information unavailable or stale when its reporting path fails, as specified above. The overview remains aggregate. Exact controls, layouts and readings follow the concrete model; the current graphical draft has no live servicing telemetry.

### Facility navigation

Each primary facility opens its dedicated preliminary instrument directly. The depot and station-facing registers are informational, not additional selectable facilities. Facility detail pages currently show artwork and static role descriptions, with unavailable telemetry and no operational controls. Follow the [MFD logistics navigation contract](MFD_INTERFACE.md#logistics-navigation) for pointer and softkey behavior.

### Preliminary graphical implementation boundary

The overview uses external facility captions, compact status footers and aspect-fitted illustrations. The reserved command strip is noninteractive until validated operator commands exist. Normal gameplay displays NO TELEMETRY and unavailable values; it does not fabricate healthy equipment, transfers, work orders or progress. No logistics simulation owner, electrical demand, alert producer or persisted logistics state is introduced by this instrument.

#### Facility artwork contract

Production directory: `the-bunker-game/assets/illustrations/` (Godot: `res://assets/illustrations/`).

| Facility | Replaceable SVG |
| --- | --- |
| Reclamation center | `logistics_reclamation.svg` |
| Warehouse | `logistics_warehouse.svg` |
| Service center | `logistics_service.svg` |

Use self-contained white/alpha artwork on a transparent background. Recommended intrinsic size is 624 × 320 px with a zero-origin 156 × 80 viewBox; other positive dimensions and aspect ratios are supported. Keep linework legible at 1024 × 600. The preloaded texture is centered, aspect-fitted and palette-tinted in both overview and detail instruments. The game owns captions, borders, status and route geometry; panel-level connections do not require embedded anchors or selection metadata. Replace the SVG at its existing path, preserve import metadata and follow the [asset workflow](VISUAL_DIRECTION.md#asset-workflow).

#### Transport presentation and developer preview

Suspended cargo rails use cross-ties; station-facing floor guideways use diagonal hatching, with locally distinct service-unit lanes. Static routes have no arrowheads. Moving carriers convey direction; outer-edge highlights illuminate during activity, with a source glow at dispatch and a destination glow at acceptance. The base track remains visible when idle. Highlighting indicates activity, not route health or power.

The [developer preview](MFD_INTERFACE.md#retained-instrument-controls-contextual-mode) demonstrates all eight routes using staggered dispatch, length-sensitive transit, acceptance and idle phases. Its label distinguishes it from live operations. Presentation timing constants reside in `ui/logistics_page.gd`; they are not simulated travel durations or gameplay timers.

Retain the static schematic independently of effects. Cache route geometry and lengths; allocate the bounded carrier/halo/highlight pool only on visible preview activation, reuse the objects, and update transforms, opacity and visibility without per-frame static redraws. Disable recurring work on hidden instruments or when preview is off. Live effects must eventually consume detached owner observations, not initiate or advance transfers. Use bounded representative glyphs rather than requiring a graphical object or physical movement model for every simulated vehicle. The preview does not supply numerical telemetry or mutate station state.

### Incremental gameplay development

Begin with the service center and its shared inspection and repair capabilities, following the integration direction above. A candidate first end-to-end equipment slice is a persistent failed switching operation, observable symptom, external diagnosis, validated repair request, timed fulfillment and equipment-owner restoration verified by subsequent observations. The candidate does not establish a particular installed contact, initiating event, repair method or required first integration target. Establish the concrete simulation contract, capacity/timing model and equipment dependencies before implementation; develop detailed warehouse/reclamation mechanics when needed for meaningful supply-dependent work.

## Deferred decisions

- Installed warehouse and reclamation machinery; capacities, operational stock categories, processing and return benefits; detailed service center machinery and concurrency limits.
- Fleet sizes and initial composition, exact readiness/transition rules, endurance and turnaround values, electrical demand and allocation, integrated maintenance mechanisms and remaining eligible machinery.
- Inspection cadence/coverage, capacity accounting, overdue metrics, travel and operation timings, interruption, prioritization, and fault-specific automatic/manual authorization rules.
- Minimum bay recovery mechanism, power/time/throughput and viable supply dependencies; replacement and retrieval costs, abandonment eligibility and production cancellation/other empty-slot policy.
- Concrete equipment-owner servicing and reporting interfaces, bounded pending evidence retention/delivery, simulation/persistence contract and initial integration target.
- Preventative maintenance, repair outcomes, distribution abstraction, spatial accessibility and recovery of other logistics infrastructure.
- Future security integration and detailed utility dependencies.
- Detailed facility instruments, observable flow/count semantics, final visual composition and gameplay balancing.

Resolve these when the relevant feature is designed. No implementation is authorized merely by listing a candidate.
