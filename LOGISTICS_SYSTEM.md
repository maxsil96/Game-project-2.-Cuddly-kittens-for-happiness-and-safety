# Logistics system

## Design intent and scope

**Status:** graphical overview, preliminary facility instruments and developer activity preview implemented. Initial service-center model is installed in StationState with electrical demand, charging, dock repair, powered minimum bay recovery and persistence. Routine inspection scheduling, autonomous duty and explicit inspection/repair missions are implemented against controlled owner targets; production roster and service target catalogue remain empty pending real equipment integration. Fleet recovery, abandonment and replacement construction are implemented, with a functional service center instrument and validated recovery commands. The detailed schedule, diagnostics and material configuration instruments remain placeholders; no real external equipment target is registered yet.

LOGISTICS is Meridian's major subsystem for automated warehousing, solid-material reclamation, internal distribution, equipment inspection and physical maintenance. It owns the shared servicing infrastructure, including distinct dedicated inspection and repair drone fleets (initial docked fleet implemented; field services planned). It does not imply that drones perform all maintenance or that every machine requires an external service unit. The facility arrangement and instrument direction below are agreed working designs, subject to revision as the station's systems and overall gameplay become a more coherent experience.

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

Routine inspections may be abstracted as scheduled equipment inspections fulfilled through available service capacity, without individual persistent work orders or explicit drone journeys for every ordinary check. Individually modeled inspection drones assigned to abstract routine duty contribute effective inspection capacity, rather than following explicit equipment-to-equipment journeys. Effective routine-duty capacity abstracts travel and inspection work; drones undergoing actual bay charging or turnaround do not contribute until they resume routine duty. Sufficient capacity maintains the intended schedule; fewer contributing drones delay work, and zero usable capacity prevents new inspection fulfillment. Already distributed routine work can continue autonomously during a service center outage within its endurance and other prerequisites; see [outage behavior](#autonomous-operations-and-observation-loss). Do not require the entire installed fleet to be available for any work to progress. Targeted work and routine work must share the same capacity without double-counting committed units.

For the provisional initial equipment workload, six inspection drones continuously contributing to routine duty provide a nominal 120-second full-rota cycle. Use proportional throughput for reduced contributing capacity: at a constant N active drones (1–6), the equivalent cycle is 720 / N simulated seconds; zero contributors suspend fulfillment. Preserve accumulated work across capacity changes rather than restarting or arbitrarily shifting all target timers. Distribute observations across the rota rather than refreshing the entire station simultaneously. The 120-second value is a full-active-fleet reference, not a guaranteed wall-clock or sustained cycle including charging. Rebalance workload and equipment-specific cadence as more equipment is introduced; the precise scheduling algorithm and priority rules remain open.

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

Use clearly identified development/test fixtures where other equipment owners do not yet implement faults and servicing. Integrate at least one real equipment owner early enough to validate the contract before broad adoption by other subsystem development work. Do not introduce permanent fictional test equipment, a universal component-level damage model, or a generic repair framework in advance of demonstrated need. Concrete interfaces, scheduling algorithm, remaining operation timing details and partial-power allocation remain open; the provisional fleet, charging, power and operation parameters are specified below.

## Service center and drone operations

Agreed working design, partially implemented in the station owner as described in the simulation contract below. The service center is the first functional logistics facility to develop. Model its equipment and individually identifiable drones, but abstract routine operations and physical travel. No detailed robot navigation, component-level damage simulation or general manufacturing economy is required.

### Physical equipment and capacity

| Equipment | Responsibilities |
| --- | --- |
| Inspection drone bay | Accommodates its assigned inspection fleet; docking, charging, diagnostics, specialized repair and replacement assembly. |
| Repair drone bay | Corresponding functions for the distinct repair fleet. |
| Material handoff station | Receives and stages abstracted supplies delivered from the warehouse for collection by drones and use by bay machinery. |

The bays have integrated automated maintenance and independently meaningful availability. Distinguish charging, repair, production and dispatch capabilities where their loss has different operational consequences. A failed material handoff may interrupt material-dependent operations without necessarily stopping inspection or work that already has the required materials. Shared coordination and reporting are service center functions; exact controller hardware remains to be designed. The initial electrical integration uses three consumers as specified below.

Each bay provisionally has six assigned fleet slots; the initial station has six inspection drones and six repair drones (12 total). Assigned fleet capacity is not merely a count of occupied physical docks. Deployed, returning, disabled and repair-bound drones continue to occupy their assigned slots. Reserve an available slot for each accepted replacement production operation until resolved; do not allow existing assigned units plus reserved production slots to exceed installed capacity. Each produced unit has its own identity and cannot inherit an abandoned unit's outstanding assignments or inspection evidence.

### Provisional electrical demand and bay concurrency

These provisional ratings define the three installed consumers, all initially assigned to FDR-03. Charging and replacement construction demand are implemented. Feeder assignment and priority remain operator-configurable through ELECTRICAL.

| Consumer | Base demand | Dynamic demand |
| --- | ---: | --- |
| Inspection drone bay | 4 kW | 2 kW per charging drone; +4 kW during active replacement construction |
| Repair drone bay | 4 kW | 2 kW per charging drone; +4 kW during active replacement construction |
| Material pickup / handoff station | 4 kW | None initially |

The bay base demand covers telemetry, processing, integrated maintenance and initially specialized bay repair. Charging six drones requests 12 kW in addition to the bay's base demand (16 kW total). Production requests its flat load for the head construction job in an operable bay; additional queued reservations add no demand. Insufficient delivered power pauses progress; an inoperative bay requests only its recovery base supply. Individual drones and internal bay functions are not separate electrical consumers. Both bays fully charging with no production plus the material pickup request 36 kW; base facility demand is 12 kW. Account for each load once and use actual delivered power for elapsed work.

Charging and specialized repair may proceed concurrently, including charging a drone undergoing repair. A drone may not depart before its required repairs are complete and its assignment readiness requirements are met. Construction in a reserved empty slot may proceed concurrently with charging and repair; it cannot exceed assigned fleet capacity. Allow one active replacement construction per bay, with further authorized replacements queued, and independent concurrent repairs of docked drones in their assigned slots. With one construction per bay occupying one of six slots, the corresponding maximum is 18 kW per bay (4 + 5 × 2 + 4), or 40 kW for the service center.

Follow the [electrical integration and residual budget](ELECTRICAL_SYSTEM.md#planned-logistics-consumers). Use the approved **temporary whole-consumer binary supply policy** described in the station integration contract below. Distribution of partial delivered power among bay functions is deferred to a future ELECTRICAL sub-component allocation design. Do not introduce local charging/production priorities or a hierarchical solver here. Replace the temporary policy when that electrical design is implemented.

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

Use a lightweight charge/endurance abstraction rather than detailed battery chemistry or per-vehicle movement. The provisional parameters are:

| Parameter | Value |
| --- | ---: |
| Full-charge routine endurance | 600 simulated seconds |
| Full recharge from empty at 2 kW | 120 simulated seconds |
| Initial charge of each drone | Varied within 20–100% |

Use deterministic, staggered initial charge values for a given scenario; the exact values and initial operational states remain to be designed. A full-power uninterrupted recharge restores five seconds of equivalent routine endurance per simulated second (2 kW × 120 s / 3600 = 0.0667 kWh ideal input per full recharge). Represent charge or remaining endurance through bounded elapsed progress/deadlines where possible. Do not add a separate battery-chemistry or per-frame update model. Drones return to their bay for charging after their routine endurance is consumed; account for this within their supported operating period so normal return remains feasible. While on routine duty, inspections themselves remain abstracted; while charging, the drone draws through its bay and contributes no routine capacity. At uninterrupted full power, ignoring other turnaround time, the 600:120 duty cycle is 5/6 (approximately 83%), giving an ideal sustained six-drone rota of about 144 seconds rather than the peak 120 seconds. Actual throughput depends on real availability and interruptions.

Initially consume one second of equivalent endurance per second of explicit mission operation, including travel and return. Explicit dispatch requires sufficient endurance for the complete planned mission; do not make a drone begin work it cannot normally return from. Initial dispatch policy, interruptions that exhaust endurance, turnaround beyond charging and partial-power rules remain open. Loss of sustained charging capability must eventually reduce routine capacity, not stop all autonomous drones instantaneously or permit indefinite activity. Do not advance charging without applicable delivered power.

### Provisional explicit operation durations

All durations below are initial gameplay parameters in simulated seconds, subject to balancing and equipment-specific refinement. They specify required elapsed eligible work, not guaranteed completion times.

| Operation or phase | Provisional duration |
| --- | ---: |
| Outbound dispatch/travel for a targeted inspection | 30 s |
| Targeted inspection at equipment | 10 s |
| Outbound dispatch/travel for a repair | 30 s |
| Repair work (including specialized bay drone repair) | 10 s |
| Return travel for targeted inspection or repair | 30 s |
| Disabled drone retrieval (complete outbound, recovery and return operation) | 70 s |
| Replacement drone construction | 300 s |
| Autonomous minimum bay recovery | 300 s |

A targeted inspection or external repair can therefore finish its on-site work 40 seconds after dispatch under uninterrupted eligible conditions, excluding queuing, material delivery and reporting delays. The assigned drone remains committed through required return travel; availability is restored only after the applicable return and readiness/turnaround requirements. With 30 seconds of return travel, an uninterrupted explicit inspection or repair mission occupies a drone for 70 seconds before turnaround. Retrieval occupies one repair drone for 70 seconds; the recovered drone then requires the ordinary 10-second bay repair, subject to prerequisites. Exceptional minimum bay recovery requires 300 seconds of eligible powered work. The ordinary 10-second repair value does not establish a universal fault model or override the distinct autonomous minimum-recovery guarantee. Preserve actual elapsed progress and prerequisites across interruption, save/load and sleep; never complete work merely because an estimate expires.

### Disabled drone retrieval and abandonment

Drones are complex equipment: full repair is performed only in the appropriate bay. A repair drone can recover a disabled drone in the field by restoring sufficient mobility for its return; it does not restore normal service readiness there.

The operator can request retrieval of a disabled drone. Abstract retrieval as a timed operation that occupies one available repair drone until the disabled unit has been returned to its bay. Then release the retrieving repair drone for ordinary readiness/turnaround and begin the recovered unit's timed bay repair when prerequisites permit. The disabled unit retains its slot throughout. Interrupted retrieval must not silently complete or free capacity before the relevant outcome; exact interruption and recovery rules follow the operation design.

The operator may instead explicitly **ABANDON** a disabled drone after confirmation. This irreversibly removes it from the recoverable fleet and releases its assigned slot. Abandonment authorizes replacement production in that slot, including reservation of capacity while production is pending or active. Validate identity, eligibility and conflicting retrieval commitments; abandonment must not leave an orphaned assignment or allow a later recovery of the removed unit. Replacement is a timed bay operation, not immediate respawn. Producing a new drone from scratch should take longer than ordinary retrieval and bay repair under comparable functioning conditions. Replacement construction has a provisional duration of 300 seconds; material costs, cancellation semantics and automatic replenishment of other empty slots remain open. A genuinely vacant, unreserved assigned-capacity slot also permits explicit BUILD once its bay is observable and operable; this uses the same timed construction queue. A disabled or unobserved drone is not a vacancy.

### Bay recovery and fleet replacement

The two drone bays have an exceptional autonomous minimum-recovery guarantee. Given sufficient delivered electrical power over time, each must restore enough of its own functionality to enable the player to recover the fleet, even if no drones are available. This minimum recovery cannot require an external drone or an unavailable external material delivery. Represent it as a credible local maintenance capability with elapsed progress; do not grant instantaneous restoration or require the player to solve the same circular dependency first.

Distinguish inoperative, minimum-functional and fully operational capability. Minimum functionality must permit drone production and specialized servicing at least at limited capacity, with the essential readiness/dispatch capabilities needed to recover the fleet. Full functionality may require further servicing or supplies. Drone production uses abstracted warehouse materials as appropriate; distinguish the guaranteed local recovery of the bay from ordinary supply-dependent fleet production. Check that the actual minimum fleet recovery path is feasible under its material and other station dependencies; do not introduce a requirement for an existing drone to manufacture its replacement. The guarantee concerns powered bay recovery and avoiding drone-fleet deadlocks, not unconditional restoration of the entire station or its electrical supply. Use the provisional 300-second powered minimum-recovery duration. Exact recovery mechanism, degraded throughput and partial-power eligibility remain to be designed.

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

### Service center supervision (implemented)

The service center uses a three-column, equipment-oriented 960 × 440 logical canvas. Its 38-unit header is anchored independently of the height-fitted body, matching ELECTRICAL's width scaling, left-aligned title and right-shifted 270 × 34 annunciator. The remaining body is uniformly aspect-fitted below this header; native hit regions follow their respective drawing transforms. Inspection and repair bay windows remain visible on either side of the central task panel, with six assigned slots per bay. Each card includes an aspect-fitted replaceable drone illustration, ten-segment charge/progress bar (the small-scale counterpart to ELECTRICAL's storage gauges), status and applicable countdown. Use semantic palette roles (warning red for disabled, caution for charging/repair/construction, normal equipment tint otherwise), with status text independent of hue. Empty reserved slots represent actual queued or active replacement construction, not an installed drone. An unreserved empty slot is explicitly labelled VACANT and has no drone artwork. Unavailable telemetry remains distinct from both states. Bay headers display supply, capability and fleet/production counts; use compact 14-unit section headings, muted labels, aligned delivered/requested power readings to one decimal place, thin palette borders and restrained fills. Graphical bay emblems are deferred.

Single-click a bay, unit, vacant/reserved slot or material pickup for contextual information; empty space clears selection to the aggregate routine schedule summary. No individual drone or bay sub-instrument is necessary initially. Bay-local footer controls RETRIEVE and ABANDON are enabled only for the selected, currently observed eligible disabled drone. ABANDON changes to CONFIRM with an irreversible-loss prompt and CANCEL; BACK/right-click cancels the pending confirmation before navigating. A selection change, lost telemetry or navigation invalidates the confirmation and held command. BUILD appears in the bay footer for a selected observed vacant slot, sharing CANCEL's mutually exclusive control position. BUILD reserves the exact slot without a second confirmation; repeated or stale requests are rejected. Recall and resume remain deferred; abandonment already reserves replacement production.

The header replaces the ordinary DIAGNOSTICS button with a single clickable, three-window annunciator, visually analogous to ELECTRICAL but simpler. The provisional INSPECTION, REPAIR and MATERIAL windows show neutral NO DATA until diagnostic assessment is implemented; they do not imply healthy equipment, faults or live status. Clicking anywhere in the register (or using the existing DIAG. contextual key) opens the diagnostics placeholder. SCHEDULE opens its explicitly labeled placeholder instrument. MAT. STATUS opens the material pickup instrument, also accessible by double-clicking its prominent central lower panel. It uses replaceable artwork and actual observed condition/supply, but configuration and transfer behavior remain deferred. Equipment-specific external findings and inspection/repair requests will follow real equipment integration. The logistics overview remains the aggregate schematic, with its currently unavailable activity fields.

The detached `StationState.logistics_readings()` projection reads the three installed consumers and asks LOGISTICS for observed slot, task, schedule and material data. It is generated for the fleet supervision instrument on publication, not every frame or internal simulation step. The material instrument uses a narrow material-only projection; the static diagnostics and schedule placeholders request no fleet readings. The fleet instrument coalesces changes into a single deferred command collection, caching geometry and artwork in one screen-density-matched on-demand SubViewport, following ELECTRICAL's geometry-cache precedent. Native lettering, live gauge fills and hit controls remain in the main viewport; the geometry and live overlay command lists invalidate independently, and native held-command bindings change only with identity, selection, confirmation or eligibility. Gauge outlines stay in the geometry cache; exact proportional fills use one shared white segmented mask and at most one cropped texture and one partial rectangle per card. Ordinary charge and construction progression therefore changes the live overlay without re-rendering the geometry texture. Discrete status/selection/artwork changes still invalidate geometry where necessary. Geometry is refreshed only when its commands or render dimensions change, and the hidden render target is disabled. Layout, palette, gauge fill precision and displayed readings are unchanged. No per-frame script loop is required. Bay supply/condition gates telemetry. This initial projection blanks unavailable bay data and invalidates unit selection rather than retaining stale fleet snapshots; persistent last-known fleet observations can be added later. Disabled charge is unavailable rather than a guessed live value: a static hatched gauge distinguishes it from known zero charge and construction progress. Retrieval progress of a disabled target also requires repair-bay reporting. Queued or unsupplied work has no guaranteed ETA. No full authoritative owner snapshot is exposed to UI. `StationSession.logistics_command()` revalidates the target observation, capability and action at the current supply boundary, requires abandonment confirmation, reconciles and publishes accepted changes once without advancing time. Rejected actions do not mutate or publish. No save schema change is required for these presentation and command boundaries.

### Service center developer scenarios

CONFIG → DEBUG → SERVICE CENTER TEST starts or restarts an explicitly isolated, fresh production-composed station with one of two repeatable fleet initializations. MIXED FLEET strands ID-01/02/03 and RD-01 and damages docked ID-04; other drones retain their normal staggered initial charge. FLEET LOSS strands ID-01 and RD-02 through RD-06, permanently removes RD-01 to leave one unreserved vacancy, damages RBAY-01 and faults MAT-01. Use the existing owner scenario inputs and real electrical supply; these presets do not fabricate external targets, reports or live readings. The wider station uses its ordinary production initialization (orbital catalogue may differ between runs); the fleet fixture itself is fixed.

Selecting either preset automatically opens the service center and resumes the normal selected time rate. Actual retrieval, abandonment, charging, construction, outages and bay recovery use the installed owner and existing commands. In FLEET LOSS, the bay remains unobserved until powered minimum recovery (300 eligible seconds); select vacant repair slot 1 and BUILD to authorize RD-07; charging and retrieval can then be exercised despite the material pickup fault. Other disabled repair drones retain their assigned slots. Re-select a preset to reset the test station. CONFIG → DEBUG → END TEST discards the test station and restores the original paused station object without elapsed-time or state changes. The gameplay SAVE / LOAD entry is disabled during the test, and session operations independently reject it; the common time indicator explicitly displays TEST. Navigation workspaces reset on test entry/exit. Live capture metadata identifies the active preset; controlled benchmark metadata does not attribute that preset to the separate workload. This developer facility is session-local and has no save schema change. See [MFD_INTERFACE.md](MFD_INTERFACE.md#implementation).

### Facility navigation

Each primary facility opens its dedicated instrument directly. The depot and station-facing registers are informational, not additional selectable facilities. Warehouse and reclamation detail pages remain preliminary, with artwork, static role descriptions and unavailable telemetry. Service center has live supervision as above. Follow the [MFD logistics navigation contract](MFD_INTERFACE.md#logistics-navigation) for pointer and softkey behavior.

### Preliminary graphical implementation boundary

The overview uses external facility captions, compact status footers and aspect-fitted illustrations. The reserved command strip is noninteractive until validated operator commands exist. Normal gameplay displays NO TELEMETRY and unavailable values; it does not fabricate healthy equipment, transfers, work orders or progress. The overview itself does not own simulation or advance work. Its service center destination reads the installed logistics owner.

#### Facility artwork contract

Production directory: `the-bunker-game/assets/illustrations/` (Godot: `res://assets/illustrations/`).

| Facility | Replaceable SVG |
| --- | --- |
| Reclamation center | `logistics_reclamation.svg` |
| Warehouse | `logistics_warehouse.svg` |
| Service center (overview) | `logistics_service.svg` |
| Inspection drone (unit cards) | `logistics_inspection_drone.svg` |
| Repair drone (unit cards) | `logistics_repair_drone.svg` |
| Material pickup (supervision and status) | `logistics_material_pickup.svg` |

Use self-contained white/alpha artwork on a transparent background. For the three overview facility illustrations the recommended intrinsic size is 624 × 320 px with a zero-origin 156 × 80 viewBox. Both installed drone SVGs use 240 × 180 px with viewBox `0 0 120 90` (4:3); the installed material pickup SVG uses 624 × 280 px with viewBox `0 0 156 70`. These are recommended drop-in proportions, not hard requirements: other positive dimensions and matching zero-origin viewBox aspect ratios are supported. Drone art fits a 48 × 43 logical-pixel window per card; the central material pickup graphic fits 252 × 72, and its status-page illustration fits 366 × 158. Prioritize a clear silhouette and readable white linework at the smallest fitted size. Do not embed IDs, captions, charge bars, task progress or state-dependent colors. Use self-contained paths/shapes compatible with Godot’s SVG importer; no external resources, fonts or filter-dependent effects are needed. Keep linework legible at 1024 × 600. The preloaded texture is centered, aspect-fitted and palette-tinted in its instrument. Drone artwork is fitted independently of the card's status and charge bar; material pickup artwork is fitted independently of its live condition and transfer readouts. The game owns captions, borders, status and route geometry; panel-level connections do not require embedded anchors or selection metadata. Replace the SVG at its existing path, preserve import metadata and follow the [asset workflow](VISUAL_DIRECTION.md#asset-workflow).

#### Transport presentation and developer preview

Suspended cargo rails use cross-ties; station-facing floor guideways use diagonal hatching, with locally distinct service-unit lanes. Static routes have no arrowheads. Moving carriers convey direction; outer-edge highlights illuminate during activity, with a source glow at dispatch and a destination glow at acceptance. The base track remains visible when idle. Highlighting indicates activity, not route health or power.

The [developer preview](MFD_INTERFACE.md#retained-instrument-controls-contextual-mode) demonstrates all eight routes using staggered dispatch, length-sensitive transit, acceptance and idle phases. Its label distinguishes it from live operations. Presentation timing constants reside in `ui/logistics_page.gd`; they are not simulated travel durations or gameplay timers.

Retain the static schematic independently of effects. Cache route geometry and lengths; allocate the bounded carrier/halo/highlight pool only on visible preview activation, reuse the objects, and update transforms, opacity and visibility without per-frame static redraws. Disable recurring work on hidden instruments or when preview is off. Live effects must eventually consume detached owner observations, not initiate or advance transfers. Use bounded representative glyphs rather than requiring a graphical object or physical movement model for every simulated vehicle. The preview does not supply numerical telemetry or mutate station state.

### Incremental gameplay development

Begin with the service center, under the following planned simulation contract. Establish fleet and bay state, electrical integration and charging, routine inspection, explicit service operations, recovery/replacement and live instruments in reviewable increments, with owner validation and tests alongside each increment. Warehouse and reclamation simulation are a separate future PR. Initially abstract material fulfillment; do not invent inventory or fictional delivered supplies in operator telemetry. Defer hierarchical consumer allocation, random degradation, detailed drone navigation and comprehensive integration across existing subsystems. Validate at least one real equipment-owner integration before broad adoption. A failed switching operation remains a candidate for the first cross-domain slice, not a decision to implement a particular contact or fault mechanism.

## Service center simulation contract (planned)

This contract describes the initial implementation direction; the docked-fleet, station integration, routine-duty and explicit-mission increments below are implemented. Use a lightweight RefCounted logistics owner composed by StationState. Preserve the existing whole-second synchronization boundary; no independent process, wall clock or general-purpose event scheduler. Follow [ARCHITECTURE.md](ARCHITECTURE.md#simulation-development-contract).

| Boundary | Implementation direction |
| --- | --- |
| Authoritative state | LOGISTICS owns bays, assigned fleet and slot reservations, stable non-reused drone/order IDs, endurance and condition, assignment phases, bay recovery/repair/production progress, routine rota and acquired-but-undelivered inspection evidence. Equipment owners own latent equipment faults and the results they can physically acquire or apply. |
| Static definitions | Keep installed bay and drone type definitions, ratings, initial scenario charge distribution and durations separate from mutable state. Do not persist derived demand, ETA, capacity totals or UI state as independent truth. |
| Commands | StationSession validates operator intent through station/owner commands, including targeted inspection, repair, retrieval and confirmed abandonment. Validate identity, available observations, conflicting reservations and eligibility; rejected commands leave state unchanged. Scenario damage remains separate. Accepted commands reconcile present demand/readiness and publish once without advancing time. |
| Time | Use station simulated seconds and explicit remaining eligible work or anchored deadlines. Advance autonomous missions using interval-start readiness and actual task prerequisites; use interval-start delivered power for dock work. A completed phase may enable the next phase at the boundary, not retroactively within elapsed work. |
| Capacity | Keep each assigned unit and production reservation mutually exclusive within its bay slot. One explicit job per performing drone; a retrieval binds both performing and recovered unit. Charging and bay repair are orthogonal concurrent progress, but departure requires both readiness and completed repair. |
| Observations | Acquire equipment findings at actual successful inspection boundaries. Distinguish acquisition, delivery and publication. Queries are read-only; unavailable telemetry is not idle or zero. Alerts use the existing confirmed/stale producer contract, not latent damage. |

### Routine advancement

Use a bounded fleet scan (initially 12 units) or anchored deadlines for endurance and active work; do not scan all equipment each station second. Use a deterministic cyclic roster with a cursor and accumulated integer work credit. For an initial roster of M equally weighted targets, each active drone contributes M credits per second; 720 credits complete one inspection attempt, so six continuously contributing drones complete one full cycle in 120 seconds. Preserve remainder through contributor changes; zero roster or capacity cannot create credit. Evaluate target eligibility and acquire evidence only at actual attempt boundaries. Failed attempts consume the allocated work but do not update successful inspection evidence. Do not bank unlimited unused work. Initial due times are staggered across the nominal cycle in roster order; subsequent due times are the last received successful acquisition time plus 120 seconds. Unsuccessful attempts never move due times. Targeted inspection uses the same acquisition and receipt mechanism; if a targeted and routine attempt coincide on the same target at one boundary, sample once while consuming the scheduled routine work. Heterogeneous cadence remains to be designed; do not claim a completed inspection from a timer alone. A finite deterministic roster is sufficient initially; future cadence weights require a concrete need.

Use scheduled deadlines or integer active seconds for explicit dispatch, work, return, retrieval, bay repair and production. Keep independently concurrent charging and repair progress separate. Use the same advancement for 1x, 5x, bulk and future suspension. No per-frame work, per-drone scene tree nodes or per-routine-journey allocation. Avoid constructing full telemetry dictionaries in interval loops; maintain narrow facts and detach readings only at observation/publication boundaries. Bound pending evidence by the finite authorized autonomous work during an outage and flush on restoration; retain distinct acquired findings in acquisition order, do not overwrite intervening fault evidence merely with a newer healthy sample.

### Station integration and power

Extend StationState's existing power-request collection and reconciliation to include the three new consumers in the same atomic batch. Capture delivered allocations before electrical.step(), advance logistics once with those inputs, apply equipment-owner outcomes at the completed timestamp, then reconcile demand and readiness for the next interval. Preserve COMMS readiness passes, intermediate POST observations, network recovery and alert order. No extra electrical.step(), separate logistics solve or extra time advance from UI. Use the existing consumer registration, assignment and minimum-useful-power contracts and nominal residual replacement. FDR-03 already defaults to bus A.

**Approved provisional supply policy — replace when electrical sub-component allocation is designed and implemented.** Use binary whole-consumer requests (minimum equals request); an inoperative bay requests only its 4 kW recovery/base load and starts no dynamic dock work until eligible. An under-supplied bay does not progress powered work or supply live telemetry; previously dispatched autonomous work remains subject to its own prerequisites. This uses the current solver without internal priorities or hierarchy, but may shed base servicing when a larger charging/construction request cannot be met. Keep this policy localized at the demand/supply boundary so it can be removed without rewriting fleet or service semantics. Do not count unallocated power or introduce hidden priority rules. Abstract supply fulfillment initially; keep a clear boundary for later real warehouse/material handoff dependencies.

### Equipment-owner boundary and persistence

Use explicit station-mediated target definitions with stable owner/target IDs, supported operation and eligibility, and narrowly scoped acquisition/completion methods. Do not save callables or register arbitrary UI objects as service targets. The equipment owner validates the actual task at the completion boundary and returns the permitted outcome; rejected or unavailable completion must not count as a successful inspection/repair. Local and external evidence remain distinct. Use controlled fixture targets first and validate an actual equipment owner before generalizing the interface. Preserve the original acquisition time when delivering a report after an outage; retain pending findings across saves and do not resample hidden conditions on restoration.

StationState includes the logistics owner in its owner-key schema, export, detached candidate restore and supply validation. Save format 16 is incompatible with prior saves (no migration). Extend readiness and alert consistency checks when those observations are implemented. Validate finite values and exact identity/slot counts, unique reservations, reciprocal retrieval relationships, legal state/phase/charge combinations, elapsed progress bounds, monotonic IDs, observation/acquisition times, roster cursor/credit and pending report consistency. Rebuild derived demand/readings without starting work, receiving reports or observing new faults. Require exact detached snapshot round-trip equality and continuation equivalence.

### Docked fleet and station integration (implemented)

`simulation/logistics/logistics_system.gd` owns the two six-slot bays, twelve uniquely identified docked drones, their bounded endurance and repair progress, and the independent material pickup condition. Pure requests expose three stable consumer IDs and nominal replacement metadata. The owner advances exactly one supplied interval, charges and repairs concurrently, and restores an inoperative bay to minimum capability after 300 eligible powered seconds. As a provisional degraded-capacity rule, minimum functionality supports one charging slot and one repair slot at a time; ordinary full-capability bays support all six. Scenario-only damage inputs and strict detached export/restore support focused checks; no player commands or observations expose physical truth. Initial staggered charge values and all-docked state are for this increment, not a finalized dispatch scenario. StationState registers IBAY-01, RBAY-01 and MAT-01 on FDR-03 with default priorities 1–3, deducting 12 kW nominal from residual. Ten drones initially charge (20 kW dynamic), so the station requests 122 kW including anti-ice. The owner advances once with the captured interval allocation and publishes next demand through the existing common reconciliation; the owner uses the electrical solver's numerical supply tolerance. The existing electrical alert source covers supply deficits; logistics-specific alerts remain deferred. Save format 16 persists the owner and validates demand on restore. Focused owner and station integration checks run within station smoke. The service instrument consumes the detached projection; no separate clock. Bay demand and whether powered dock work is eligible are derived from a disposable owner-local work summary. Reuse it across stable charge/timer decrements; invalidate on charge/repair completion, bay damage/recovery, assignment/return, stranding/loss, construction authorization/completion and successful restore. Idle powered bays skip dock iteration, but current interval allocation validation, active autonomous missions, reporting and routine dispatch obligations remain intact. Summaries are not persisted, and reads do not change authoritative state. This is local conditional advancement inside the present one-second coordination boundary, not a new global scheduler or permission to advance past dependency changes. The bounded linear/timed operations and integer-credit rota remain suitable for future boundary-aware multi-second advancement; that station-wide mechanism is not implemented.

### Routine duty and inspection roster (implemented, controlled targets only)

`inspection_rota.gd` holds the immutable scenario-defined target order, integer cursor/work credit, latest received findings and undelivered reports. LOGISTICS advances routine contributors once per supplied interval even when the inspection bay loses supply. Initially docked healthy inspection drones depart when fully charged through a powered operable bay and a nonempty roster; after 600 seconds of duty they return (routine travel included in endurance) and can charge only in subsequent intervals. No launch occurs on the interval that restores an inoperative bay. A failed delivery retains original reports, stops further dispatch until delivery succeeds, and permits existing autonomous work to finish; at most five nominal cycles plus a boundary and six already assigned targeted acquisitions of undelivered evidence can accrue from the finite deployed fleet. At an attempt boundary the owner callback returns a bounded finding code or no finding; a second callback accepts detached reports in acquisition order. No callback or target fiction is serialized. Restore validates cursor, credit, identity, report times/order, backlog bounds and deployed endurance. Received inspection readings are last-known evidence, not live physical truth. The service summary reports observed routine capacity and overdue count; detailed schedule and logistics-specific alerts remain deferred.

Production currently constructs an empty inspection roster: no equipment owner has yet supplied a validated inspection target or reporting interface. The autonomous duty and roster tests use explicitly controlled targets with separate acquisition/delivery callbacks, preserving existing initial station demand and avoiding fictional production equipment. Install the first actual owner/target and compose its callbacks in StationState before enabling production dispatch. Initial charge/dispatch states and future heterogeneous cadence remain provisional.

### Explicit service missions (implemented, controlled targets only)

The logistics owner accepts an immediate validated inspection or repair assignment against its scenario-defined supported targets. The station supplies the current solved allocation and a pure equipment-owner eligibility callback. Select a healthy docked drone with sufficient endurance for the entire 70-second mission (partial charge is permitted); otherwise a suitable routine inspection drone can be reassigned. Stable slot order breaks ties. Reject unknown, unsupported, duplicate-target, unpowered, ineligible or capacity-constrained requests without mutation. No waiting order queue is implemented; the initial immediate-dispatch policy remains provisional. Reassignment removes routine capacity immediately. The selected unit retains its assigned bay slot and does not request charger power while away.

One active mission consumes one endurance second per simulated second, with 30 seconds outbound, 10 seconds work and 30 seconds return. At the 40-second work boundary, acquire the finding via the common inspection path or call the equipment owner's validated repair completion method. A rejected completion records failure rather than changing equipment truth; return travel still consumes the unit's remaining assigned time. The 70-second boundary releases the assignment, permitting charging in the following interval. Scenario stranding supports uncommitted and routine-duty drones; interruption of active external missions or retrievals by field damage, explicit cancellation, work pause and retargeting remain deferred. Ordinary bay outages do not interrupt already authorized autonomous work. Materials remain abstracted; owner eligibility/completion is the boundary for real task prerequisites.

Physical completion and service-result receipt are distinct. Pending outcome records retain order, target, drone, original completion time and success/failure; inspection findings separately retain their acquisition time. Deliver accepted detached outcomes in completion order within each powered reporting bay, without one bay blocking the other. Unreceived outcomes prevent new explicit dispatches of the same kind while existing work can finish. Failed delivery is retried, not physical completion. A bounded active fleet and blocked new dispatch bound outstanding results; monotonic order IDs are not reused. The next order and per-bay serial counters use 2,147,483,647 as a defensive exhausted sentinel, not an issuable identity. Construction authorization reserves sufficient remaining serial capacity for the entire queue; exhausted identities reject new dependent commands. This limit is solely a persistence safety boundary, not a practical gameplay resource. Persist active missions and pending outcomes, validating identity, exclusive assignments, supported targets, phase/time/endurance and report relationships. For a retained successful inspection outcome, restored evidence must contain the acquisition at its completion timestamp or received evidence at least as recent. No callbacks are serialized. Receipt callbacks must accept atomically and retain any equipment-owned observations themselves; physical repair must be applied by the owner at completion.

The production target catalogue remains empty; external equipment-service command exposure and real equipment-owner integration follow. The service terminal can display assigned missions once targets are connected. Tests exercise controlled owner callbacks and fixture-owned physical faults, including continuation after a completed but unreported repair.

### Fleet recovery and replacement (implemented)

The scenario-only stranding input marks an existing drone disabled without deleting it or freeing its slot. It can affect a routine contributor or an uncommitted unit; it rejects active external missions, retrieving units and undelivered external results so it cannot silently discard service outcomes. No random degradation or interruption of an active mission by field damage is installed yet.

The validated owner retrieval request assigns one healthy docked repair drone with at least 70 seconds of endurance, subject to the repair bay's current usable supply. The stranded target keeps its slot and remains exclusively reserved for that retrieval; conflicting retrieval or abandonment is rejected. Retrieval advances autonomously even if either bay loses power. At 70 seconds the performing unit is released and the recovered unit returns to its own bay for 10 seconds of powered repair and ordinary charging. Neither returned unit can charge or repair retroactively in the retrieval completion interval.

Confirmed abandonment of a disabled, unreserved unit requires usable supply at its assigned bay. It deletes the recoverable identity and atomically reserves that exact slot for replacement. An empty slot can be unreserved (VACANT) or have exactly one construction reservation. BUILD accepts only an observed unreserved vacant slot in a functioning powered bay. Save validation permits unreserved vacancies while continuing to reject duplicate reservations, occupied-slot construction and orphaned drones; assigned counts reflect actual identities, not capacity minus queued jobs. The existing save structure is unchanged. One head job per operable bay requests +4 kW and consumes 300 eligible powered seconds, alongside any independently eligible charging or repairs. Additional jobs wait at full remaining duration. Loss of delivered power pauses construction, and an inoperative bay requests recovery power only. At completion create a new canonical monotonic fleet identity with zero charge; the next job and the new drone's charging cannot progress in that same elapsed interval. The full/minimum bay capability distinction still limits dock work to six/one units respectively, with one construction supported in either operable condition. New identities never inherit abandoned work. Materials remain abstracted, including minimum recovery production; there is no stock or material pickup dependency yet.

Save format 16 validates slot/identity uniqueness, canonical per-bay serial counters, empty-slot reservations, queue progress, retrieval exclusivity and remaining endurance/time, and external mission compatibility before replacing live state. Owner tests cover all repair drones stranded with healthy and failed bays, including recovery without working material pickup, and station tests cover construction demand, delivered supply and save continuation. Recovery commands and player-facing confirmation are connected through the service center's power-aware projection and StationSession. Full bay restoration and field damage during active jobs remain further work.

### Verification

Add focused owner tests before station integration: initial identities/capacity, exact charge and operation boundaries, simultaneous charging/repair, interruption and partitioning, rejection without mutation, routine capacity at 0–6 contributors, unchanged due evidence during missed inspections, and completion versus report delivery. Exercise disabled fleet retrieval, abandonment without duplicates, slot reservation and sequential production, powered recovery with no repair drones, and autonomy/telemetry loss. Add continuous-versus-restored runs including active work and pending findings. At integration, update existing station/interface expectations for residual demand, installed consumers, save format and formerly empty FDR-03; retain empty-feeder/pagination coverage through controlled fixtures, not weakened assertions. Verify actual interval power and conservation, unaffected COMMS behavior, and live instrument commands. Extend existing profiler with focused logistics scopes and a deterministic active-service/outage workload; measure nominal and active long advancement and publication cost separately. Keep manual CI workflow and existing smoke suites; graphical testing and hardware benchmarks remain separate.

## Deferred decisions

- Installed warehouse and reclamation machinery (separate PR); capacities, operational stock categories, processing and return benefits; detailed service center machinery.
- Final initial operational states, readiness/transition rules, interrupted explicit missions and turnaround beyond charging, replacement of provisional binary allocation with centralized sub-component allocation, integrated maintenance mechanisms and remaining eligible machinery.
- Concrete inspection cadence/coverage and scheduler algorithm using the provisional throughput, overdue metrics, remaining interruption, prioritization, and fault-specific automatic/manual authorization rules.
- Minimum bay recovery mechanism, power/throughput and viable supply dependencies; replacement and retrieval costs, abandonment eligibility and production cancellation/other empty-slot policy.
- Concrete equipment-owner servicing and reporting interfaces, bounded pending evidence retention/delivery, simulation/persistence contract and initial integration target.
- Preventative maintenance, repair outcomes, distribution abstraction, spatial accessibility and recovery of other logistics infrastructure.
- Future security integration and detailed utility dependencies.
- Detailed diagnostics and inspection schedule instruments, material pickup configuration, recall/resume commands, optional stale fleet observation retention, bay header artwork, overview flow/count semantics, final visual composition and gameplay balancing.

Resolve these when the relevant feature is designed. No implementation is authorized merely by listing a candidate.
