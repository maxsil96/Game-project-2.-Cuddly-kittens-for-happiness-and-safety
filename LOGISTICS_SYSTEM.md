# Logistics system

## Design intent and scope

**Implemented:** logistics overview and preliminary warehouse/reclamation instruments; live service-center fleet supervision, charging, dock repair, retrieval, abandonment, construction, powered minimum bay recovery, electrical integration and persistence. Routine duty, the inspection roster and explicit inspection/repair missions are implemented, with BT-01 the first production target. Material pickup exposes observed power and condition only. Diagnostics and the detailed schedule remain placeholders; warehouse, reclamation and actual material transport are not simulated.

LOGISTICS owns shared automated warehousing, solid-material reclamation, distribution, equipment inspection and physical servicing. Equipment-specific condition, mechanisms and observations remain with their respective owners. The facility arrangement and provisional parameters are working designs, not final balance or detailed machinery specifications.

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
| Service availability | Functioning machinery, material-free work and workshop/warehouse fulfillment | Model capability, meaningful delay and actual prerequisites |
| Quantitative operational stocks | Abstract categories of usable repair supplies and, eventually, specialized operational supplies | Limited per-category warehouse stocks; may reach zero, replenishable through logistics. See [material categories](#material-categories-and-repair-costs). |

Do not introduce inventories of individual bearings, motors, circuit boards, fasteners or other routine parts by default. A repair may simply require an available service capability. Operational availability is distinct from the existence of sufficient strategic reserves.

## Physical infrastructure

The working facility concept comprises three primary logistics facilities, supported by a large strategic depot and shared internal distribution infrastructure. Distinguish the strategic reserve depot from the operational warehouse: the depot holds the long-term reserves from which replenishment is supported, while the warehouse provides ready-to-use operational supplies. The depot does not introduce a tracked finite inventory or a fourth equally prominent operator instrument.

| Facility | Primary responsibilities |
| --- | --- |
| Strategic depot | Untracked long-term reserve feedstock; supplies the reclamation center for slow manufacture and accepts surplus recovered material diverted by its handling machinery. No ordinary direct replenishment of usable warehouse stocks. |
| Warehouse | Automated storage and retrieval of usable operational supplies and replacement assemblies; receives reclamation output and fulfills dispatches to the service center or other station equipment. |
| Reclamation center | Receives recovered station materials and strategic depot feedstock; category-specific reclamation buffers, automatic reclamation/manufacture and usable output to the warehouse. Has an independent local restoration path. |
| Service center | Coordinates shared inspection and physical servicing; operates separate inspection and repair drone bays and a material handoff station. See [service center design](#service-center-and-drone-operations). |
| Shared distribution infrastructure | Transfers materials and assemblies between facilities and the wider station, including return flows; not a fourth primary facility. |

Preserve meaningful partial independence between the facilities and distinguish unavailable capacity from ordinary inactivity. Do not apply a single logistics-wide condition value as the sole gate for every function. For example, a warehouse interruption need not prevent an inspection requiring no supplied parts, and an unavailable reclamation center need not immediately stop service units or dispatch of existing usable warehouse stock. The depot is an abstracted supply source, not a general resource economy. Installed capacities, detailed equipment mechanisms, transport mechanics and unresolved dependencies remain open; the conceptual arrangement is not a physical floor plan.

## Warehousing, reclamation and distribution

**Agreed working direction; not implemented.** The material cycle is warehouse → servicing/consuming equipment → recovered components → reclamation → warehouse. Strategic depot feedstock enters through reclamation only; surplus recovered components can leave the tracked operational cycle through a successful return to the depot. This supersedes direct ordinary depot-to-warehouse replenishment; the existing overview still depicts the old connection until the topology is revised. The warehouse remains able to dispatch accessible existing stock during a reclamation outage. The plant's independent restoration requirement is described under [recoverability](#recoverability).

### Material categories and repair costs

Use a small number of quantitative, highly abstracted categories rather than individual parts, mass, recipes or general crafting. Material stocks, requirements, reservations, staged supplies and cargo quantities are whole nonnegative integer units. Fractional reclamation yield is retained as internal integer credit, not fractional stock. The provisional starting catalogue is:

| Category | Illustrative coverage |
| --- | --- |
| Electrical | Power equipment, contacts, windings and converters |
| Electronic | Control electronics, sensors, computing and communication equipment |
| Mechanical | Moving machinery, pumps, bearings, turbines and actuators |
| Structural | Housings, frames, tanks, pipework and structural assemblies |

These are working categories, not final balance or an exhaustive classification. A fault may require multiple categories or no material. The equipment owner defines the requirement of its supported repair method; the operator does not choose recipes or individual parts. For example, five electrical units for a fused contact and fifty mechanical units for turbine damage illustrate relative scale only; neither fault, cost nor payload is approved as an installed definition. Avoid shortages that merely impose unavoidable waiting: consider workarounds, alternative equipment, priorities and replenishment capacity when designing actual faults.

Reserve ammunition as a future distinct quantitative operational stock; do not implement its production, storage counters, consumption or transport in this initial material-system scope. If the contemplated sentry systems are developed, preserve limited ready-to-use reserves, replenishment and recovery of spent materials without permanent strategic exhaustion. Its processing compatibility and resupply mechanics remain open.

### Warehouse equipment and operational composition

**Agreed working design; not implemented.** The warehouse is an autonomous industrial installation, not an inventory-management minigame. Develop it first, then reclamation against real warehouse demand, then material-dependent servicing in later reviewed increments. Initialize the warehouse with relatively full real usable stocks (exact quantities undecided). Until reclamation is implemented, stock depletion is not automatically replenished by a fictional producer. Developer scenarios may exercise real accounting boundaries with explicitly controlled inputs and withdrawals; no fake normal-game deliveries.

| Assembly | Quantity | Agreed function |
| --- | ---: | --- |
| Dedicated storage sections | 4 | One per material category; each represents its shelves, container racks, local handler rails and associated storage infrastructure as one equipment component with one condition rating. |
| Universal automated material handlers | 2 | Both independently powered, both able to access all four storage sections and perform inbound placement and outbound retrieval/dispatch preparation. Neither is specialized by material or direction. |
| Receiving station | 1 | Independent inbound acceptance/transfer machinery; receives usable supplies from reclamation. |
| Dispatch station | 1 | Independent outbound handoff machinery for service center and wider station supply. |

The same handler can collect incoming material from receiving, place it in storage, retrieve requested stored material and bring it to dispatch. The two handlers may work concurrently, with autonomous work allocation; one surviving handler retains access to all otherwise accessible categories at reduced potential throughput. Normal operation does not require player assignment of individual tasks. Manual isolation/disable for power conservation is a desired operator capability; exact controls and delivered-power requirements remain open. No individual shelf, container, rail vehicle or internal pathfinding simulation is required. Internal handling is abstracted to the extent useful for gameplay.

Storage quantity, accessibility and condition are distinct. A storage section can become inaccessible without automatically destroying its contents or reducing its physical stock capacity; concrete faults and any explicit loss behavior will be designed later. Losing receiving prevents normal inbound acceptance while existing accessible stock can still be dispatched; losing dispatch blocks normal outbound handoff without necessarily preventing inbound storage. Loss of both handlers prevents ordinary storage/retrieval, while an individual storage fault need not stop other categories. Actual in-progress cargo remains accountable during interruption. Detailed task phases, throughput, queueing, simultaneous operations, finite staging, machinery ratings, condition-to-capability rules and fault definitions are unresolved.

The preferred maintenance direction is integrated maintenance for the two handlers, consistent with major automated machinery; the exact local inspection/repair coverage, material requirements, independent maintenance-hardware failure and external escalation remain to be agreed. Other assemblies' maintenance coverage is open. Recovery should combine handler self-repair where supported with direct emergency drone retrieval as described under [recoverability](#recoverability).

### Warehouse stock and fulfillment

The warehouse stores usable supplies with a fixed maximum quantity per category, also the normal replenishment target. Actual limits, exact initial fill (relatively full) and handling rates remain undecided. The warehouse requests restoration of stock autonomously; normal work must not require individual operator delivery authorizations. Distinguish accessible stock, physically stored but reserved stock, cargo committed to transfer and material accepted by its recipient. Accessibility and handling/dispatch capability are distinct from the existence of stock. Do not silently duplicate a commitment or count dispatched material as still available.

The agreed flow is request, reserve, prepare, transfer and acceptance; exact order records, scheduling, transport and reservation policy remain to be designed. Account for usable output already committed to the warehouse when admitting processing work. For a category with capacity C, physically stored stock S (including reserved units) and committed usable output O, the remaining production allowance is max(0, C − S − O). Include output reserved for active batches and usable output awaiting or undergoing inbound transfer in O exactly once; a physical receipt increases S and retires its corresponding commitment atomically. Reservation of outgoing warehouse stock does not free storage space until dispatch. Both lines must use the same remaining allowance, not independently reserve the same space. Do not start a batch that would exceed this allowance. Exact batch size and the storage reservation/transfer representation remain implementation decisions. A recipient cannot use material until physically delivered. Define how competing orders, insufficient stock, cancellations, interruptions, inaccessible stock and material held in transit are reconciled. Routine fulfillment is autonomous; meaningful operator prioritization is a candidate when competing demands warrant it.

The agreed implementation order does not require reclamation processing, real drone material consumption or the full distribution network to exist in the warehouse increment. Establish authoritative warehouse stock, accessibility and coherent fulfillment/capacity boundaries first. Resolve the ownership of staging and receipt, reservation/commitment identity, cancellation, competing requests and large orders before implementing dependent flows; do not introduce a general order framework solely for future possibilities.

### Reclamation buffers and automatic replenishment

Provide one bounded recovered-material input buffer per material category. The agreed initial control approach is **delayed strategic manufacturing with automatic surplus diversion**. It deliberately avoids predicting future drone returns, repair outcomes or transport arrivals to decide ordinary replenishment. Occasional inefficient manufacture before a late return is an accepted trade-off for a simpler, more robust controller; evaluate this behavior in playtests and revisit if necessary.

For each category independently:

- Latch a replenishment cycle when a physical stock deficit develops. Start a bounded manufacturing-inhibition interval once for that cycle. Subsequent withdrawals, arrivals, empty buffers, interruptions or processing-line reassignment do not restart the delay. Use the shared simulated timeline; expiry permits manufacture but does not itself produce material.
- Prefer reclaiming available recovered input when there is eligible processing capacity and uncommitted warehouse output space. Reclamation is not inhibited by the manufacturing delay. When the relevant buffer is empty, wait until the inhibition deadline has elapsed, then automatically permit slower manufacture from strategic feedstock for the remaining uncovered stock deficit.
- Continue towards the fixed full-stock target, respecting the shared output commitment allowance. A deficit already fully covered by committed usable output permits no further production. Keep the cycle latched until physical stock reaches the target; a pause or outage does not start a new cycle. Replenishment and manufacture permission release at cycle completion and a later new deficit starts a fresh cycle.
- A missing, delayed, stranded or lost return cannot postpone manufacturing indefinitely. Manufacturing does not require checking incoming damaged cargo or an expected recovery forecast. Actual in-transit cargo still has a physical identity and is accounted for at handoff; it is not counted as usable warehouse stock.

Strategic reserves have no tracked exhaustion limit. Manufacture remains possible without recoverable returns when the necessary infrastructure is functional. Both paths require actual eligible processing time and supply; no instant restock or UI-side work. Exact inhibition duration, rates, batch size, supply and energy differences, and any future hysteresis or expedited-manufacture policy remain open. No minimum-stock deadband is established; ordinary autonomous replenishment aims at full stock.

#### Integer recovery accounting

Reclamation has a provisional **75% usable yield**; manufacturing replaces losses and is significantly slower than reclaiming equivalent usable stock. Successful material-replacement repairs normally generate the equivalent quantity and category of damaged components for return, unless actual loss or the applicable repair method dictates otherwise. Apply yield only to actually processed recovered input, not again during collection or repair. For n processed whole units and retained category credit r (0–3), usable output is floor((3n + r) / 4) and new credit is (3n + r) mod 4. For example, five input units produce three usable units with three credits left; processing another one produces one with two credits left; processing another two produces two with no credit left (six usable units from eight damaged units). Use exact integer arithmetic.

The credit is persistent per category, not per line; it survives batches, reallocation, ordinary interruption and save/restore. Simultaneous lines must commit recovery and credit changes coherently in a deterministic order so each input unit and credit is accounted for once. Reserve adequate whole-unit output capacity for the batch under the accounting contract; select the concrete batch-admission method during implementation design. Manufacturing neither uses nor changes recovery credit. The unrecoverable fraction is abstracted as loss; no waste inventory or material composition model is required. Final yield and balance remain provisional.

#### Automatic surplus diversion

Accept returned recovered material up to the relevant input buffer's free capacity. Automatically divert the excess to strategic bulk storage, using the reclamation center's actual receiving/handling capability. For example, a buffer holding 90 of 100 units receives 40: ten enter the buffer and thirty go to the depot. On successful overflow handoff, the diverted units leave the tracked operational economy and become part of the untracked strategic reserve. They can support future slow manufacture, but are no longer available for fast reclamation; no direct depot-to-warehouse path is introduced and no recovery credit is earned for diverted input.

Do not require the player to purge full buffers or release stranded drones solely because normal returns exceed operational storage. Overflow should be an autonomous handling function, not an additional individually modeled transport fleet. A real failure of receiving/diversion machinery may delay physical acceptance: retain ownership of undelivered material in its current cargo or bounded staging state until a valid handoff (or explicitly modeled loss) occurs. No material teleportation, silent deletion, unbounded queues or magical acceptance through failed equipment. Define the actual route, handling prerequisites, finite staging/backpressure and recovery behavior before implementation. Buffer capacity, yield and delay together determine how much fast recovery is retained; saturation itself is not a permanent resource failure.

### Processing capacity and configuration

**Agreed initial working design (not implemented):** four configurable parallel processing lines in two specialized pairs, electrical/electronic processing and mechanical/structural fabrication. Each line in a pair can serve either supported category. Both lines may concentrate on one category (nominal double single-line throughput, subject to actual supply and dependencies); the other category receives no capacity from that pair while that assignment applies. Reclamation versus manufacture remains an automatic category-local decision, not a manual source selector.

The default AUTO allocation is autonomous and work-conserving. At a batch/assignment boundary, a category is eligible for processing when it needs uncommitted usable output and has a viable processing regime (recoverable input, or permitted strategic manufacture), subject to real dependencies. With both categories eligible and two available lines, normally allocate one to each. With only one eligible, allocate both to it where useful; with neither, enter standby. A single surviving line can serve either eligible category; under AUTO, provide deterministic fairness so persistent demand from one does not indefinitely starve the other. Exact tie-break/rotation and batch duration are implementation decisions. Do not continually retool or assign a line to work it cannot perform merely because a stock counter is below target.

The operator may manually concentrate a pair on a selected material category to address a strategic shortage. The override is latched and may be explicitly canceled. Automatically release the override to AUTO when the selected category reaches its full physical stock target, not when both categories are full. Release is an actual state transition, not a temporary display change: a subsequent deficit does not resurrect the old override. Do not require manual configuration changes for ordinary buffer depletion, arrivals or replenishment. Define safe behavior when the selected objective is blocked (unavailable machinery, inhibited manufacture or no uncommitted output space) and the other category has useful work; avoid indefinite unintended starvation or idle capacity. Exact override choices, opportunistic allocation while blocked, any exceptional release conditions and the graphical configuration menu remain to be refined; no requirement to implement the illustrative controls from design discussion.

Latch started processing batches to their committed input/output and line assignment until completion or a defined interruption. Changes in policy, power or category demand cannot discard progress, consume the same input again or retroactively change elapsed work. Reevaluate allocation and mode on relevant events/deadlines (cycle start/end, inhibition expiry, actual input or output commitment changes, batch boundaries, capability or configuration changes); no per-frame control and no predictive transport polling. If repeated tiny deficits or retooling cause excessive switching, consider batch-boundary coalescing, a short debounce or hysteresis; no numeric thresholds or retooling costs are approved. Preserve latches and coherent progress across save/restore and unattended operation. Installed machinery, rates, independent failures, shared bottlenecks, electrical loads and detailed interface remain future design. Follow the common [maintenance interface](MAINTENANCE_INTERFACE.md) for eventual component access.

### Material transport and repair staging

Internal distribution uses the established overhead suspended cargo carrier and station-facing floor transport concept, with local handling machinery. Use abstract timed fulfillment and real committed cargo rather than per-item movement, physical pathfinding or collision simulation. Exact route capacities, availability, loading/acceptance times, and the division between direct bulk delivery to integrated maintenance and delivery through service-center MAT-01 remain open.

**Initial external-repair material model:** one assigned repair drone can carry the entire material requirement of its work order (effectively unlimited payload within this abstraction). Obtain and stage all required supplies before physical repair; do not dispatch a drone merely to wait indefinitely for warehouse fulfillment. The same drone collects the resulting damaged material and drops it off for reclamation. Model physical arrival/acceptance separately from usable stock, without requiring additional payload-limited trips. The exact return handoff/route (direct to reclamation or service-center transfer), timing, order lifecycle and treatment of unsuccessful work remain to be defined. Material-free repairs need no supply or material return. Local integrated maintenance can use an appropriate material fulfillment path without implying that all heavy assemblies are externally repaired by drones.

Treat one fault's physical repair as a single successful or unsuccessful completion, not a series of partly repaired states as material arrives. The equipment owner validates the actual fault and applicable repair prerequisites at work completion; consume the applicable staged material and generate recoverable output only through the agreed transactional boundary. An authorization, reservation, transit, UI selection or outcome receipt is not a physical repair.

**Deferred likely extension:** finite abstract drone payload, several timed deliveries to a target, staging materials independently of any one sortie, and possibly several drones cooperating on a repair order. Compare a single persistent assigned drone, cooperative sorties and bulk cargo delivery for large integrated-maintenance work. This would give repair fleet availability a stronger effect on major recovery without a detailed vehicle simulation. Keep this direction in mind when choosing material/order identity and ownership, but do not implement payload limits, multi-trip scheduling, cooperative dispatch, incremental repair or a speculative universal order framework now. A large order exceeding warehouse capacity raises a staging/fulfillment question even with unlimited drone payload: decide how it can be supplied without exceeding physical stock limits or permanently blocking the order before finalizing order admission.

### Implementation planning and verification (required before material integration)

The installed service mission is an immediate single-drone dispatch with a 30/10/30-second travel/work/return cycle, no waiting queue or material dependency, and an equipment-owned completion callback. BT-01 is the first production target; its current repair does not consume materials. Work completion releases the target reservation, while otherwise eligible handoff remains subject to receipt and reporting rules; the drone is committed through return. Preserve these distinctions when extending the material-dependent contract. Introducing material-dependent work is a deliberate extension, not existing behavior; see [shared servicing integration](#shared-servicing-integration). A waiting material order independent of the actual sortie is a candidate so no healthy drone is occupied indefinitely awaiting parts. Define the transaction and dispatch boundary, stable identities, ownership, staged/committed/returned balances, interruption and cancellation handling, and completion versus report receipt before connecting real equipment or changing drone construction.

Use bounded category quantities and active job records, conditional processing and event/deadline-based decisions where practical within the existing coordinator. No per-material-unit entities, whole-catalogue polling every second or UI-clock progression. Plan actual delivered-power integration, replacing appropriate existing residual demand rather than double counting loads; define independent availability and recovery paths, and preserve the existing bay first-replacement guarantee. Decide coherent save/restore and observation semantics under [ARCHITECTURE.md](ARCHITECTURE.md#simulation-development-contract). Before implementation review, specify tests for material conservation (including integer yield/remainder and strategic inputs), reservations and shared capacity commitments, simultaneous batch admission and delivery, delayed manufacture with late/missing returns and no timer reset under sustained withdrawals, full buffers and successful/blocked surplus diversion, AUTO allocation/fairness and latched manual reset without resurrection, loss and blocked paths, uninterrupted versus restored/partitioned execution, failed/canceled repair without duplicated consumption/returns, power/reporting outages, concurrent work and recovery from severe logistics failure. Verify bounded work over extended simulation; no measured performance claim or requirement for a new general scheduler follows from this outline.

## Inspection, maintenance and ownership

The following establishes shared ownership and the agreed direction for equipment integration; the service-center mechanisms described below are implemented and BT-01 is the first registered production equipment target. Healthy equipment and servicing infrastructure should operate largely autonomously. The operator intervenes when faults, diagnostic uncertainty, degraded maintenance capabilities, competing service demands or significant damage warrant it; maintenance is not an independent repetitive task economy.

LOGISTICS owns shared physical servicing infrastructure, distinct inspection and repair drone fleets, external inspection schedules, shared service orders, assignments, service availability, progress and fulfillment. Equipment owners retain authority over actual physical condition, failure behavior, local interlocks, operational readiness, local maintenance mechanisms and equipment observations. LOGISTICS coordinates work and supplies but does not independently diagnose hidden equipment truth or reset equipment health.

### Equipment-integrated automated maintenance

Reserve integrated automated physical repair for major heavy machinery rather than every station device. The initial equipment direction is:

| Equipment | Agreed maintenance direction |
| --- | --- |
| Geothermal generating machinery | Integrated automatic inspection and repair capabilities |
| Diesel backup generator or its eventual replacement | Integrated automatic inspection and repair capabilities |
| Major TECHNICAL machinery | Integrated capabilities where appropriate; identify the specific installations during technical-system design |
| Inspection and repair drone bays | Integrated maintenance with an exceptional powered minimum-recovery capability; see [bay recovery](#bay-recovery-and-fleet-replacement) |
| Warehouse universal handlers | Preferred integrated maintenance, with coverage and prerequisites to be refined; external escalation and direct emergency material access are part of the warehouse recovery design. |
| Reclamation center | Integrated autonomous restoration of processing capability without external drones or ordinary warehouse deliveries; detailed mechanism and prerequisites deferred, see [recoverability](#recoverability) |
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

For the provisional initial equipment workload, six inspection drones continuously contributing to routine duty provide a nominal 120-second full-rota cycle. Use proportional throughput for reduced contributing capacity: at a constant N active drones (1–6), the equivalent cycle is 720 / N simulated seconds; zero contributors suspend fulfillment. Preserve accumulated work across capacity changes rather than restarting or arbitrarily shifting all target timers. Distribute observations across the rota rather than refreshing the entire station simultaneously. The 120-second value is a full-active-fleet reference, not a guaranteed wall-clock or sustained cycle including charging. The initial equal-work cyclic algorithm is implemented as described under [routine advancement](#routine-advancement); heterogeneous cadence, priorities and equipment-specific coverage remain open.

The service center must expose aggregate schedule health so the operator does not have to inspect every instrument to discover overdue work. Report inspection delays and overdue coverage, with a means of identifying affected equipment; exact register fields, delay statistics and prioritization rules remain to be designed. Preserve the distinction between intended due time and delayed fulfillment so overdue work is not hidden by pushing the schedule forward. Restored capacity permits overdue work to resume; it does not instantly refresh every equipment observation.

### Repair escalation and authorization

Use the following capability hierarchy where applicable; it is not a mandatory sequence for every fault.

| Service | Intended behavior |
| --- | --- |
| Autonomous local repair | Integrated maintenance corrects supported faults with local capability. |
| Material-assisted local repair | Local maintenance obtains abstract replacement supplies and completes the supported repair itself. |
| External repair | Dedicated repair drones or another explicitly supported shared mechanism perform work the equipment cannot do locally. |
| Significant recovery | Severe degradation may require operator investigation, authorization, reconfiguration or restoration of prerequisites before repair is possible. Exact mechanics deferred. |

Do not require every repair to consume materials, use a drone or take a common duration. Follow the [material costs and staging direction](#material-transport-and-repair-staging) when defining a material-dependent repair. The initial repair remains a single physical completion after all necessary supplies are staged. Ordinary integrated maintenance and appropriate external requests/dispatches should operate autonomously; some equipment and faults require manual repair requests, and significant external repairs generally warrant operator authorization. Leave room for meaningful manual recovery after major failures or events. The exact automatic/manual classification, dispatch priorities, required materials and eligibility are equipment-specific design decisions.

Distinguish diagnosis, operational recovery (restart or reconfiguration), workaround (degraded operation) and physical repair. Work may require diagnosis, isolation, access, delivered power, available service capacity, equipment readiness or logistics fulfillment. Validate the applicable prerequisites and apply physical repair outcomes through the equipment owner. A completed service is not permission to repair unrelated faults or expose unobserved conditions. Subsequent observations establish the resulting known condition.

### Shared servicing integration

Station composition defines stable target identities, supported operations and narrowly scoped equipment-owner eligibility, acquisition, completion and receipt callbacks. Physical repairs and evidence belong to the equipment owner; LOGISTICS owns assignments, timing and pending delivery. Do not duplicate the shared schedule, assignments or service queues inside equipment owners. BT-01 is registered for routine and explicit inspection and explicit repair; StationSession exposes the validated targeted-service command. The maintenance popup consumes the target observation and submits the validated command.

#### Installed provisional servicing interface

The following interfaces are implemented in [logistics_system.gd](the-bunker-game/simulation/logistics/logistics_system.gd) and [inspection_rota.gd](the-bunker-game/simulation/logistics/inspection_rota.gd), exercised by [service_mission_checks.gd](the-bunker-game/tests/service_mission_checks.gd) and [inspection_rota_checks.gd](the-bunker-game/tests/inspection_rota_checks.gd). Reuse or deliberately extend this boundary for the first actual equipment integration; it is not a finalized universal maintenance API.

| Interface | Contract |
| --- | --- |
| `Logistics.new(inspection_targets, roster_start, repair_targets)` | Composition supplies deterministic ordered inspection target IDs, supported repair target IDs and the scenario-relative schedule anchor. |
| `service_availability(kind, target, now, allocation, eligible)` | Read-only detached `{available, reason}` using the same validation as actual dispatch; no reservation, candidate drone identity or time advancement. Gate live bay capacity and assignment details on bay availability. Recheck at command activation. |
| `request_service(kind, target, now, allocation, eligible)` | Immediate assignment of INSPECT or REPAIR using current solved allocation; returns `{order, drone}` on acceptance or an empty dictionary on rejection. No waiting queue. |
| `eligible(kind, target, now)` | Read-only equipment authorization for explicit dispatch. Return true only if the requested operation is supported and its applicable prerequisites are met. Rejection must not mutate equipment. |
| `acquire(target, now)` | At a routine attempt or explicit inspection work boundary, validate actual inspection prerequisites and return a nonempty finding string (maximum 128 characters); otherwise return no valid finding. Acquisition is not receipt. Routine attempts do not call the explicit dispatch eligibility callback. |
| `complete_repair(target, now)` | At explicit repair work completion, revalidate actual fault, access and equipment prerequisites; apply only the supported physical repair and return true on success. A rejected completion must not partially repair the equipment. Dispatch acceptance alone does not guarantee completion. |
| `deliver(report)` | Atomically accept detached inspection evidence (`target, acquired_at, finding`); return true to retire it. Preserve its acquisition timestamp. False leaves the report pending for retry. |
| `deliver_service(report)` | Atomically accept a separate detached service outcome (`order, kind, target, drone, completed_at, success`). False leaves it pending. Never repeat physical work at receipt. A successful outcome is not blanket evidence of healthy equipment. |
| `received_inspections(now)` | Detached latest received evidence, due times and overdue ages per roster target. Last-known findings are not live physical truth. |

StationState supplies the four acquisition/completion/receipt callbacks to `advance_interval(allocation, now, acquire, deliver, complete_repair, deliver_service)` at the existing completed-interval timestamp, using actual elapsed-interval allocation. Callbacks must not recursively advance time, solve electricity, publish readings or initiate unrelated commands; reconcile resulting demand, readiness, observations and alerts at the coherent station boundary. Decide causal ordering and elapsed-versus-next-interval effects with the first real owner, especially when routine inspection and repair affect the same equipment. See [station integration and power](#station-integration-and-power).

#### Integrating an equipment owner

- Define stable model-owned target identities and supported operations (including integrated maintenance hardware where applicable). Do not register UI objects as targets. Compose the same deterministic catalogues and scheduling anchor before detached restore validation; never serialize callbacks. The current station registers only BT-01, with the schedule anchored to the playable start at scenario T+72 h, first due at start + 120 seconds and no prior finding. Preserve explicit anchoring and initial evidence policy as the roster grows.
- Define equipment-specific fault truth, observable symptoms, inspection coverage/finding codes, repair eligibility and completion effects. Evaluate routine acquisition prerequisites only at actual attempt boundaries; do not scan every target each second, resample on UI access or duplicate LOGISTICS' progress. Keep local maintenance, physical work and received observations distinct. Define which results persist and how they reconcile with existing equipment diagnostics and the [alert producer contract](ALERT_SYSTEM.md#producer-contract-implemented).
- Extend the validated station command boundary for targeted inspection and repair; `StationSession.equipment_service_command(kind, target)` handles targeted servicing separately from `logistics_command()` fleet recovery and BUILD. Equipment instruments submit observed eligible intent, not direct owner mutations. Validate current target/operation, observation and authorization, pass current solved allocation to LOGISTICS, then reconcile and publish an accepted command once without advancing time. Rejected requests leave state unchanged. Display progress only from an appropriately gated detached observation, never from an independent UI countdown.
- Verify a real cross-owner slice with routine and targeted acquisition, dispatch rejection, repair completion/rejection, loss and restoration of reporting, save/restore before work and with pending receipts, actual power and alert reconciliation, and no duplicate completion or early knowledge. Preserve the shared [simulation development contract](ARCHITECTURE.md#simulation-development-contract); no mandatory additional benchmark suite for each target.

#### First integration: externally serviced switchgear

BT-01 welded closed is the agreed first external target; see [ELECTRICAL_SYSTEM.md](ELECTRICAL_SYSTEM.md#first-discrete-equipment-fault-bt-01-welded-closed) for the owner fault and position semantics. The first repair uses the existing dispatch/work/return mission timing and revalidates the actual weld at work completion. No modeled isolation procedure or material dependency is introduced in this slice. Station composition uses the shared callback and receipt contract above. Electrical's received inspection matches the rota's scheduling record; detached restore validates this and completion-outcome continuity. The focused target projection provides power-gated arrival/work countdowns, reporting flags, shared dispatch availability, historical evidence and due time without constructing the full fleet or roster projection. The [maintenance interface](MAINTENANCE_INTERFACE.md) consumes that projection. See [explicit missions and outcomes](#explicit-missions-and-outcomes) for work reservation release, returning fleet occupancy and unreceived completion restrictions. Future access/interlocks and material delivery requirements remain equipment-specific design decisions.

Validate one actual equipment owner before broad adoption. Do not introduce permanent fictional test equipment, a universal component-level damage model or a generic repair framework in advance of demonstrated need.

## Service center and drone operations

The installed service center models individually identifiable drones and bay capabilities while abstracting routine operations and physical travel. No detailed robot navigation, component-level damage simulation or general manufacturing economy is required.

### Physical equipment and capacity

| Equipment | Responsibilities |
| --- | --- |
| Inspection drone bay | Accommodates its assigned inspection fleet; docking, charging, diagnostics, specialized repair and replacement assembly. |
| Repair drone bay | Corresponding functions for the distinct repair fleet. |
| Material handoff station | Receives and stages abstracted supplies delivered from the warehouse for collection by drones and use by bay machinery. |

The bays have integrated automated maintenance and independently meaningful availability. Distinguish charging, repair, production and dispatch capabilities where their loss has different operational consequences. A failed material handoff may interrupt material-dependent operations without necessarily stopping inspection or work that already has the required materials. Shared coordination and reporting are service center functions; exact controller hardware remains to be designed. The installed electrical integration uses three consumers as specified below. Material fulfillment remains abstracted, including replacement production; MAT-01 currently has no stock, transfer or production dependency.

Each bay has six assigned fleet slots; the provisional initial station has six inspection drones (ID-01–06) and six repair drones (RD-01–06). Assigned fleet capacity is not merely a count of occupied physical docks. Deployed, returning, disabled and repair-bound drones continue to occupy their assigned slots. Reserve an available slot for each accepted replacement production operation until resolved; do not allow existing assigned units plus reserved production slots to exceed installed capacity. Each produced unit has its own identity and cannot inherit an abandoned unit's outstanding assignments or inspection evidence.

### Provisional electrical demand and bay concurrency

These provisional ratings define the three installed consumers, all initially assigned to FDR-03. Charging and replacement construction demand are implemented. Feeder assignment and priority remain operator-configurable through ELECTRICAL.

| Consumer | Base demand | Dynamic demand |
| --- | ---: | --- |
| Inspection drone bay | 4 kW | 2 kW per charging drone; +4 kW during active replacement construction |
| Repair drone bay | 4 kW | 2 kW per charging drone; +4 kW during active replacement construction |
| Material pickup / handoff station | 4 kW | None initially |

The bay base demand covers telemetry, processing, integrated maintenance and initially specialized bay repair. Charging six drones requests 12 kW in addition to the bay's base demand (16 kW total). Production requests its flat load for the head construction job in an operable bay; additional queued reservations add no demand. Insufficient delivered power pauses progress; an inoperative bay requests only its recovery base supply. Individual drones and internal bay functions are not separate electrical consumers. Both bays fully charging with no production plus the material pickup request 36 kW; base facility demand is 12 kW. Account for each load once and use actual delivered power for elapsed work.

Charging and specialized repair may proceed concurrently, including charging a drone undergoing repair. A drone may not depart before its required repairs are complete and its assignment readiness requirements are met. Construction in a reserved empty slot may proceed concurrently with charging and repair; it cannot exceed assigned fleet capacity. Allow one active replacement construction per bay, with further authorized replacements queued, and independent concurrent repairs of docked drones in their assigned slots. With one construction per bay occupying one of six slots, the corresponding maximum is 18 kW per bay (4 + 5 × 2 + 4), or 40 kW for the service center.

Follow the [electrical integration and residual budget](ELECTRICAL_SYSTEM.md#logistics-consumers). Use the approved **temporary whole-consumer binary supply policy** in [station integration and power](#station-integration-and-power). Distribution of partial delivered power among bay functions is deferred to a future ELECTRICAL sub-component allocation design. Do not introduce local charging/production priorities or a hierarchical solver here. Replace the temporary policy when that electrical design is implemented.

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

The initial station is fully docked with deterministic staggered charge values (defined in `logistics_system.gd`); initial operational states and balance remain provisional. A full-power uninterrupted recharge restores five seconds of equivalent routine endurance per simulated second (2 kW × 120 s / 3600 = 0.0667 kWh ideal input per full recharge). Represent charge or remaining endurance through bounded elapsed progress/deadlines where possible. Do not add a separate battery-chemistry or per-frame update model. Drones return to their bay for charging after their routine endurance is consumed; account for this within their supported operating period so normal return remains feasible. While on routine duty, inspections themselves remain abstracted; while charging, the drone draws through its bay and contributes no routine capacity. At uninterrupted full power, ignoring other turnaround time, the 600:120 duty cycle is 5/6 (approximately 83%), giving an ideal sustained six-drone rota of about 144 seconds rather than the peak 120 seconds. Actual throughput depends on real availability and interruptions.

Initially consume one second of equivalent endurance per second of explicit mission operation, including travel and return. Explicit dispatch requires sufficient endurance for the complete planned mission; do not make a drone begin work it cannot normally return from. Routine duty starts fully charged; explicit dispatch permits partial charge sufficient for the whole mission. Field interruptions that exhaust endurance, turnaround beyond charging and sub-component allocation remain open. Loss of sustained charging capability must eventually reduce routine capacity, not stop all autonomous drones instantaneously or permit indefinite activity. Do not advance charging without applicable delivered power.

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

Drones are complex equipment: full repair is performed in their own bay. A repair drone can recover a stranded unit's mobility but does not restore normal service readiness in the field.

RETRIEVE assigns one healthy docked repair drone with at least 70 seconds of endurance through an operable, powered repair bay. The target retains its assigned slot and is exclusively reserved; conflicting retrieval or abandonment is rejected. The operation takes 70 seconds and continues autonomously through bay outages. Both units return at completion; the recovered drone requires 10 eligible seconds of specialized dock repair, with ordinary charging permitted concurrently. Neither can charge or repair retroactively in the return interval.

Confirmed ABANDON irreversibly removes a disabled, unreserved unit and atomically reserves its exact slot for replacement; it requires observed eligibility and usable supply at its bay. BUILD independently reserves an observed, genuinely vacant slot. An unavailable or stranded unit is not a vacancy. Each operable bay advances one head construction job for 300 powered seconds at +4 kW; additional jobs wait at full duration. Production can proceed concurrently with charging and repair. A completed replacement receives a new monotonic identity and zero charge; the next job and the new drone's charging cannot progress in that interval.

Scenario-only damage/stranding inputs do not authorize operator fault creation. Stranding accepts uncommitted or routine-duty drones, not active external missions, retrieval commitments or units with undelivered external results. Permanent scenario loss can leave a true vacancy. Random degradation, interruption of active field work, cancellation, recall and retargeting are not implemented.

### Bay recovery and fleet replacement

Both bays have an exceptional autonomous minimum-recovery guarantee. Given sufficient delivered electrical power for 300 eligible seconds, an inoperative bay restores minimum functionality without an external drone or material delivery. Recovery does not imply restoration of the whole station or its electrical supply. No dock work or new dispatch uses capability that was absent at the start of the elapsed interval.

| Capability | Charging slots | Concurrent dock repairs | Active construction |
| --- | ---: | ---: | ---: |
| FULL | 6 | 6 | 1 |
| MINIMUM | 1 | 1 | 1 |
| INOPERATIVE | 0 | 0 | 0 |

Minimum capability also supports dispatch and reporting when sufficiently powered. Charging and repairs consume separate capacity in stable slot order. Queued work has no guaranteed ETA. Full restoration from minimum, concrete recovery machinery and detailed degraded dependencies remain open.

Powered minimum recovery and operator-authorized replacement must allow recovery from zero usable repair drones, including a full disabled fleet or a completely vacant bay. Current construction has no MAT-01 or warehouse dependency. Preserve a feasible first-replacement path when introducing material dependencies; do not require an existing drone to manufacture its replacement. Do not silently add capacity or remove disabled units to break a deadlock.

### Autonomous operations and observation loss

Dispatched drones are autonomous. A service center power or reporting outage is not by itself a reason to stop already committed inspections, repairs, retrieval or return travel. They can continue within their remaining endurance, actual task prerequisites and local capabilities. Existing distributed routine inspection work likewise continues while its drones can sustain it; do not distribute new assignments through unavailable coordination infrastructure. New dispatch requires functioning dispatch capability. Charging, bay repair and production require their actual powered machinery and applicable supplies. A drone's own failure or loss of a task prerequisite can interrupt work independently of the center.

Distinguish completion of physical work from receipt of its report. Retain inspection findings acquired during an outage pending delivery through the relevant functioning observation path. On restoration, reconcile the actual fleet and service state and deliver retained valid findings with their original acquisition timestamps; do not resample past conditions as if observed earlier. The equipment owner may independently report current operational evidence (including restored functionality) through its own functioning telemetry.

When the service center's relevant telemetry is unavailable, live drone assignments, service progress, countdowns and ETAs must be unavailable in the service center and in equipment instruments that depend on those readings. Previously received information may remain visible if marked stale with its observation time; do not extrapolate it as live progress or expose hidden completions. Preserve pending reports and distinguish completed, reported and still-pending work across save/load. The current reporting and retention rules are specified under [routine advancement](#routine-advancement) and [explicit missions and outcomes](#explicit-missions-and-outcomes).

## Relationship to TECHNICAL systems

TECHNICAL is the planned domain for station physical utilities and infrastructure: coolant circulation, thermal management, ventilation, compressed air, plumbing, water reclamation, life support and associated control systems. LOGISTICS handles material and component reclamation, shared inspection and servicing, warehousing and distribution. Water reclamation belongs to TECHNICAL, solid-material reclamation to LOGISTICS.

Use explicit dependency interfaces. For example, logistics machinery may require electrical supply and cooling, while utility machinery may require logistics servicing. This division does not move equipment-specific control, condition or built-in maintenance out of its owner. Exact technical subsystem boundaries and interfaces follow concrete equipment design.

## Recoverability

Design shared servicing infrastructure with credible recovery paths so a single damaged service dependency does not inadvertently prevent all further repairs. Identify circular dependencies during design and verify meaningful degraded operation and recovery as applicable. Possible approaches include redundancy, independently serviceable modules, local servicing mechanisms and limited autonomous recovery.

With ordinary replenishment routed through reclamation, the plant must have an integrated autonomous repair/restoration capability that can restore usable processing without external drones or ordinary warehouse supplies. Its direct access to strategic feedstock and integrated tooling provide the physical rationale. Define actual power, reserve access, recoverable failure coverage, restored minimum versus full capability, duration and other prerequisites before implementation; this is not unconditional regeneration or a guarantee against every possible station failure. The warehouse can still dispatch existing accessible supplies while reclamation is unavailable.

**Agreed warehouse recovery direction:** combine supported integrated handler repair with emergency direct material retrieval by a repair drone. Provide a credible service-access path to physical stored supplies that can bypass ordinary warehouse handler/dispatch machinery when the normal supply path is unavailable. Retrieval is an actual timed physical operation, not instant material generation, invisible stock access or an alternate replenishment path. Material must exist and be accessible to the emergency method; account for withdrawals, reservations, cargo and acceptance once. Define the drone access prerequisites (including inaccessible/damaged storage), authorization, capacity/rate, power and service availability, dispatch/work/return or delivery semantics, conflicts with normal operations, and failure coverage before implementation. This may permit emergency repair supplies even when both normal handlers or dispatch machinery are unavailable; it does not guarantee recovery from all failures. The emergency operation can be designed now but actual drone-material integration may follow the standalone warehouse increment. A similar access mechanism for reclamation is a candidate only, not a replacement for its agreed independent restoration capability.

Generic slow autonomous restoration of an entire warehouse and protected local recovery-supply buffers remain exploratory, not approved additional mechanisms. The [powered drone-bay minimum recovery and fleet replacement guarantee](#bay-recovery-and-fleet-replacement) remains an explicit exception to otherwise equipment-specific recovery design. Verify the combined recovery paths against circular dependencies and credible prerequisites rather than spontaneous regeneration.

## Unattended operation, observations and persistence

Logistics processes use the same station timeline and causal rules during attended operation and terminal suspension. Configured inspections, replenishment, distribution and servicing progress only when their actual prerequisites permit. Failures, interruptions and completion remain meaningful when the operator is absent. Do not use sleep-specific repair shortcuts or infer that elapsed time alone guarantees successful work.

Apply the [simulation development contract](ARCHITECTURE.md#simulation-development-contract) before implementing each substantial model. Prefer scheduled inspection deadlines and capacity-aware fulfillment for routine work, and explicit deadlines or accumulated active progress for targeted inspections, repairs, retrieval, turnaround, bay recovery and replacement production. Account for endurance, capacity, delivered power and observation-path transitions at their actual boundaries. Use proportionate analytical advancement where justified; avoid modeling individual vehicle journeys or creating work orders merely to represent routine activity. Account for changes in dependencies at their actual boundaries, avoid unnecessary per-second scans and preserve coherent state and progress across save/load. Integrate actual delivered power through the existing electrical contract when a consumer is introduced. Use observed conditions for alerts and resumption reports; do not expose hidden truth or invent events. Follow the established persistence and verification contracts.

## Operator instruments and development scope

The [maintenance mode](MAINTENANCE_INTERFACE.md) convention provides contextual component selection, observed condition, inspection records and servicing requests within equipment instruments (the electrical overview and first production BT-01 servicing integration are implemented; LOGISTICS maintenance-mode coverage remains future work). This document retains authority over servicing ownership, coverage, work and reporting; the maintenance interface specification owns presentation and interaction. The service center remains the shared infrastructure and schedule supervision instrument.

The implemented overview is an equipment-oriented flow schematic with reclamation, warehouse and service center in one row. The currently drawn subordinate strategic depot above reclamation feeds both reclamation and warehouse. The agreed material topology removes the direct depot-to-warehouse link and adds reclamation-to-depot surplus diversion when the material instruments are implemented; retain the distinction between current art and planned flow. The wider station is represented by station-facing activity registers, not another facility. This is a functional topology, not a literal floor plan or a map of individual destinations.

### Overview flow and activity

The implemented schematic represents the following directed relationships; actual transfers are not yet simulated.

| From | To | Meaning |
| --- | --- | --- |
| Strategic depot | Reclamation center | Strategic reserve inputs for processing |
| Strategic depot | Warehouse | Legacy graphical connection only; remove for the agreed depot-through-reclamation topology |
| Wider station | Reclamation center | Returned materials and recoverable assemblies |
| Reclamation center | Warehouse | Recovered or processed usable stock |
| Warehouse | Service center | Supplies and replacement assemblies for servicing |
| Warehouse | Wider station | Direct supply dispatches to station systems |
| Service center | Wider station | Outbound inspection and repair drones |
| Wider station | Service center | Returning service units |

The preliminary readout layout provides the following presentation targets. Service drone observations are live as described below; unsupported numerical fields remain unavailable and do not establish mandatory model quantities.

| Region | Readings |
| --- | --- |
| Facility footers | Local availability and operating status |
| Supervision | Internal moves, service queue, next inspection |
| Material returns | In transit, next receipt ETA |
| Supply dispatch | In transit, next delivery ETA |
| Service drones | Away (inspection / repair), returning / due back, next return ETA |

As mechanics become available, distinguish idle, active, constrained, interrupted and unavailable evidence. Count only operations in the relevant scope: internal moves are distinct from station-facing dispatches/returns; returning units are a subset of away units, and returning and expected-back counts must not be added together. ETAs estimate the next relevant arrival or return in station simulated time, not a guarantee of work without prerequisites. Unknown readings remain unavailable, not zero or idle. No aggregate strategic reserve percentage is shown. Docked/available units and other summary readings may be added when justified; detailed destinations, assignments and work orders belong in the relevant facility instruments. Refine or remove fields when concrete gameplay establishes useful semantics.

### Service center supervision (implemented)

The service center uses a three-column, equipment-oriented 960 × 440 logical canvas. Its 38-unit header is anchored independently of the height-fitted body, matching ELECTRICAL's width scaling, left-aligned title and right-shifted 270 × 34 annunciator. The remaining body is uniformly aspect-fitted below this header; native hit regions follow their respective drawing transforms. Inspection and repair bay windows remain visible on either side of the central task panel, with six assigned slots per bay. Each card includes an aspect-fitted replaceable drone illustration, ten-segment charge/progress bar (the small-scale counterpart to ELECTRICAL's storage gauges), status and applicable countdown. Use semantic palette roles for task status (warning red for disabled, caution for charging/repair/construction, normal text otherwise). Physical presence is independent of task status: docked units retain their normal task-tinted artwork, while away units (routine duty, dispatch, work, return, retrieval or disabled) retain a muted palette-tinted silhouette in their assigned slot. Deployment alone is not a fault. Reserved construction slots use a muted silhouette with their distinct queue/progress status and no installed identity; a genuinely vacant slot has no drone artwork. Selected slot details explicitly report BAY: DOCKED, AWAY or EMPTY. Observed bay headers distinguish ASSIGNED from DOCKED and production queue counts; unavailable telemetry asserts neither occupancy nor unit artwork. Bay headers also display supply and capability; use compact 14-unit section headings, muted labels, aligned delivered/requested power readings to one decimal place, thin palette borders and restrained fills. Graphical bay emblems are deferred.

Single-click a bay, unit, vacant/reserved slot or material pickup for contextual information; empty space clears selection to the aggregate routine schedule summary. No individual drone or bay sub-instrument is necessary initially. Bay-local footer controls RETRIEVE and ABANDON are enabled only for the selected, currently observed eligible disabled drone. ABANDON changes to CONFIRM with an irreversible-loss prompt and CANCEL; BACK/right-click cancels the pending confirmation before navigating. A selection change, lost telemetry or navigation invalidates the confirmation and held command. BUILD appears in the bay footer for a selected observed vacant slot, sharing CANCEL's mutually exclusive control position. BUILD reserves the exact slot without a second confirmation; repeated or stale requests are rejected. Recall and resume remain deferred; abandonment already reserves replacement production.

The header contains a single clickable three-window diagnostics annunciator, visually analogous to ELECTRICAL but simpler. The provisional INSPECTION, REPAIR and MATERIAL windows show neutral NO DATA until diagnostic assessment is implemented; they do not imply healthy equipment, faults or live status. Clicking anywhere in the register (or using the existing DIAG. contextual key) opens the diagnostics placeholder. SCHEDULE opens its explicitly labeled placeholder instrument. MAT. STATUS opens the material pickup instrument, also accessible by double-clicking its prominent central lower panel. It uses replaceable artwork and actual observed condition/supply, but configuration and transfer behavior remain deferred. Equipment-specific external findings and inspection/repair requests will follow real equipment integration. The logistics overview remains the aggregate schematic; observed service drone traffic and return estimates are live, while material activity and other unsupported readings remain unavailable.

The detached `StationState.logistics_readings()` projection reads the three installed consumers and asks LOGISTICS for observed slot, task, schedule and material data. It is generated for the fleet supervision instrument on publication, not every frame or internal simulation step. The material instrument uses a narrow material-only projection; the static diagnostics and schedule placeholders request no fleet readings. The fleet instrument coalesces changes into a single deferred command collection, caching geometry and artwork in one screen-density-matched on-demand SubViewport, following ELECTRICAL's geometry-cache precedent. Native lettering, live gauge fills and hit controls remain in the main viewport; the geometry and live overlay command lists invalidate independently, and native held-command bindings change only with identity, selection, confirmation or eligibility. Gauge outlines stay in the geometry cache; exact proportional fills use one shared white segmented mask and at most one cropped texture and one partial rectangle per card. Ordinary charge and construction progression therefore changes the live overlay without re-rendering the geometry texture. Discrete status/selection/artwork changes still invalidate geometry where necessary. Geometry is refreshed only when its commands or render dimensions change, and the hidden render target is disabled. Resize the cache when viewport density or workspace dimensions change. No per-frame script loop is required. The owner derives each observed slot's `docked` boolean from physical dock presence (false for away and empty slots), and each observed bay's `docked` count from those slots, separately from assigned capacity and charger/repair limits. Presence is derived only during projection, not saved or advanced independently. Discrete presence changes invalidate cached artwork, not ordinary timer or charge progression. Bay supply/condition gates telemetry, including dock counts and individual presence. This projection blanks unavailable bay data and invalidates unit selection rather than retaining stale fleet snapshots; persistent last-known fleet observations can be added later. Disabled charge is unavailable rather than a guessed live value: a static hatched gauge distinguishes it from known zero charge and construction progress. Retrieval progress of a disabled target also requires repair-bay reporting. Queued or unsupplied work has no guaranteed ETA. No full authoritative owner snapshot is exposed to UI. `StationSession.logistics_command()` revalidates the target observation, capability and action at the current supply boundary, requires abandonment confirmation, reconciles and publishes accepted changes once without advancing time. Rejected actions do not mutate or publish. Presentation, held-command state and geometry caches are not persisted.

### Service center developer scenarios

CONFIG → DEBUG → SERVICE CENTER TEST starts or restarts an explicitly isolated, fresh production-composed station with one of two repeatable fleet initializations. MIXED FLEET strands ID-01/02/03 and RD-01 and damages docked ID-04; other drones retain their normal staggered initial charge. FLEET LOSS strands ID-01 and RD-02 through RD-06, permanently removes RD-01 to leave one unreserved vacancy, damages RBAY-01 and faults MAT-01. Use the existing owner scenario inputs and real electrical supply; these presets do not fabricate external targets, reports or live readings. The wider station uses its ordinary production initialization (orbital catalogue may differ between runs); the fleet fixture itself is fixed.

Selecting either preset automatically opens the service center and resumes the normal selected time rate. Actual retrieval, abandonment, charging, construction, outages and bay recovery use the installed owner and existing commands. In FLEET LOSS, the bay remains unobserved until powered minimum recovery (300 eligible seconds); select vacant repair slot 1 and BUILD to authorize RD-07; charging and retrieval can then be exercised despite the material pickup fault. Other disabled repair drones retain their assigned slots. Re-select a preset to reset the test station. CONFIG → DEBUG → END TEST discards the test station and restores the original paused station object without elapsed-time or state changes. The gameplay SAVE / LOAD entry is disabled during the test, and session operations independently reject it; the common time indicator explicitly displays TEST. Navigation workspaces reset on test entry/exit. Live capture metadata identifies the active preset; controlled benchmark metadata does not attribute that preset to the separate workload. This developer facility is session-local and has no save schema change. See [MFD_INTERFACE.md](MFD_INTERFACE.md#implementation).

### Facility navigation

Each primary facility opens its dedicated instrument directly. The depot and station-facing registers are informational, not additional selectable facilities. Warehouse and reclamation detail pages remain preliminary, with artwork, static role descriptions and unavailable telemetry. Service center has live supervision as above. Follow the [MFD logistics navigation contract](MFD_INTERFACE.md#logistics-navigation) for pointer and softkey behavior.

### Preliminary graphical implementation boundary

The overview follows the common ELECTRICAL/service-center instrument chrome: a separately width-scaled 38-unit top strip with left-anchored title/subtitle, right-anchored compact supervision metrics and a full-width separator; a bottom-anchored 28-unit footer with a thin rule and navigation hints. The body is uniformly aspect-fitted between those strips. Local facility panels use the service center's 12-unit outer margins, internal headings, restrained borders, compact status footers and aspect-fitted illustrations. The station activity register shares those margins. Native facility hit targets, guideways, live traffic and preview effects share the same body transform. No inactive command wells or unsupported commands are shown. Normal gameplay leaves unsupported facility and material readings unavailable; it does not fabricate healthy equipment, transfers, work orders or progress. The service drone register reports observed away counts (including disabled assigned units), due-back counts (units with an observed timed return, including routine duty and a retrieval target when both relevant reporting paths are available), and earliest known return ETA. An unobservable bay is shown as unavailable, not zero; the earliest known return is not a prediction about hidden units. The overview itself does not own simulation or advance work.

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

Live service traffic uses the existing OUT and RETURN guideways and service-unit glyph style. Explicit repair missions show a single drone across each 30-second travel phase, with no lane glyph during the 10-second work phase. Retrieval uses the same provisional 30/10/30 presentation split of its existing authoritative 70-second timer; return shows a linked pair (performing drone plus muted recovered unit). This is symbolic progress along a station schematic, not a physical route or independent recovery transition. Routine duty and targeted inspection travel remain unanimated: a targeted inspection may retask a drone already in the field, and origin is not retained. Revisit this distinction during real equipment integration; do not imply false departures. Their observed return estimates may still appear in the register.

The narrow `StationState.logistics_traffic_readings()` projection derives counts and travel progress from the bounded fleet and existing mission timers, using each bay's current supply/reporting gate. It does not construct full fleet/roster readings, advance time or expose hidden work. Retrieve progress and travel are observable through the repair bay; the target's due-back count additionally requires its assigned bay reporting. Positions refresh at actual whole-second station publications, including multiple elapsed seconds per update at accelerated time. Navigation, restored saves and telemetry recovery reconstruct actual progress; no wall-clock extrapolation or additional persisted animation state.

Retain the static schematic independently of effects. Cache route geometry and lengths; allocate the bounded preview carrier/halo/highlight pool only on visible preview activation. The independent live pool is allocated only on observed travel, with one retained glyph per repair slot and two route highlights; concurrent operations can share a lane. Update transforms, visibility and paired-glyph geometry only as required. Keep changing return-estimate text in its own retained overlay. No live per-frame script loop or static schematic redraw for timer changes; suspend effects when hidden or unavailable. The explicitly labelled developer preview replaces live movement and blanks live service values rather than mixing simulated and demo activity. The preview neither supplies numerical telemetry nor mutates station state.

## Service center simulation contract

The lightweight RefCounted owner `simulation/logistics/logistics_system.gd` is composed by StationState; `inspection_rota.gd` owns roster progress and inspection evidence. Follow the [simulation development contract](ARCHITECTURE.md#simulation-development-contract). The current one-second station synchronization boundary is not a requirement to recalculate every derived quantity each second.

| Boundary | Installed contract |
| --- | --- |
| Authoritative state | Bays, assigned fleet and slot reservations, endurance, condition, mission/retrieval phases, dock repair/recovery/construction progress, roster and pending outcomes. Equipment owners own latent faults and physical acquisition/completion. |
| Definitions | Installed identities, target catalogues, ratings and durations are composition definitions. Demand, activity summaries, ETA and UI state are derived, not independent saved truth. |
| Commands | StationSession exposes validated retrieval, confirmed abandonment, BUILD and targeted external inspection/repair requests for installed equipment. Accepted station commands reconcile and publish once without advancing time; rejected commands leave state unchanged. |
| Time | One shared simulated timeline at 1×, 5× and bulk advancement; actual authorized interval inputs and integer eligible progress. No separate wall clock, per-drone scene-tree nodes or sleep-specific shortcuts. |
| Observations | Acquisition, delivery and publication are distinct. Read-only detached observations do not disclose unavailable physical truth. Electrical alerts cover delivered supply; logistics-specific alerts and persistent stale fleet telemetry remain deferred. |

### Routine advancement

The deterministic equal-work cyclic roster uses a cursor and integer work credit. With M equally weighted targets, each active drone contributes M credits per second; 720 credits complete one attempt. Preserve the remainder across capacity changes; no targets or contributors generate no work. Initial due times are staggered in roster order across the nominal 120-second cycle. Subsequent due times are the last received successful acquisition timestamp plus 120 seconds. Failed attempts consume work without moving due evidence.

Healthy fully charged inspection drones depart through an operable powered bay with a nonempty roster and no pending inspection evidence. They retain their slot and consume one endurance second per simulated second, including abstracted return; after 600 seconds they dock and can charge in the next interval. Existing duty continues through outages. A targeted and routine attempt coinciding on the same target at one boundary sample once, while both consume their allocated work.

At an attempt boundary the equipment callback returns a nonempty finding code of at most 128 characters, or no valid finding. Delivery is separate and ordered by acquisition; rejected delivery preserves the original report and blocks new routine dispatch while already deployed work finishes. The finite deployed fleet bounds undelivered evidence (five nominal cycles plus a boundary and up to six already assigned targeted acquisitions). Do not overwrite intervening pending fault evidence with newer healthy evidence. The latest received register is last-known evidence, not live truth. Observed schedule summary reports routine capacity and overdue count; detailed schedule remains a placeholder.

### Explicit missions and outcomes

Against a supported installed or controlled target, immediate dispatch validates eligibility and current bay supply, excludes conflicting outbound/on-site work (not return travel) and selects a healthy docked unit with sufficient endurance for the 70-second mission, using stable slot order. If appropriate, a suitable routine inspection drone can be reassigned, immediately removing its routine capacity. Partial charge is permitted; there is no waiting order queue. New dispatch of a kind is blocked by its retained unreceived outcomes. Cross-kind dispatch for the same target remains unconfirmed while a completion outcome is undelivered, including after work or return. Use the same TARGET STATUS UNCONFIRMED reason as an unobservable conflicting assignment; restoration of supply alone is not receipt. A successfully reported work completion permits otherwise eligible handoff without waiting for return. A unit remains assigned to its bay slot and does not request charging while away.

One endurance second is consumed per elapsed mission second. At 40 seconds (30 outbound + 10 work), use the common inspection acquisition path or validated equipment-owned repair completion. Rejected completion records failure, not repaired equipment; return travel continues. The 40-second work boundary releases the target reservation for subsequent eligible dispatches. The 70-second boundary releases the drone assignment for subsequent dock work. Preserve autonomous committed work through ordinary bay outages; active field damage/interruption is deferred.

Pending service outcomes retain order, target, unit, original completion time and success/failure, separately from inspection findings. Deliver detached outcomes in completion order within each functioning reporting bay; rejection or outage of one bay does not block the other. Retry receipt, never physical completion. Bounded assignments and blocked new dispatch bound outstanding results. Receipt callbacks must accept atomically and retain equipment-owned observations themselves. Production composition registers BT-01; controlled callbacks additionally verify the owner contract without fictional station equipment.

### Station integration and power

IBAY-01, RBAY-01 and MAT-01 initially occupy FDR-03 with default priorities 1–3. Their nominal 12 kW replaces part of residual demand (83 kW remains); ten initially charging drones add 20 kW and anti-ice adds 2 kW, giving 122 kW initial station demand. See [electrical integration](ELECTRICAL_SYSTEM.md#logistics-consumers) and [provisional ratings](#provisional-electrical-demand-and-bay-concurrency).

All requests join the station's atomic demand batch. Capture actual allocation before `electrical.step()`, advance logistics once with that elapsed-interval supply and the completed timestamp, then reconcile demand/readiness for the following interval. Preserve other owners' ordering and alert reconciliation. Do not add a separate electrical solve, clock or extra time advance from UI.

**Temporary binary whole-consumer policy:** minimum useful power equals the full request, using the electrical solver's numerical tolerance. Inoperative bays request only 4 kW recovery/base supply. Insufficient delivered supply pauses local work and blanks live telemetry; previously dispatched autonomous work can continue. This can shed base servicing when a larger dynamic request cannot be met. Replace the localized policy when ELECTRICAL implements centralized sub-component allocation; do not encode independent local priorities.

Derived bay demand and pending dock activity use a disposable owner-local summary. Reuse across stable charge/timer decrements; invalidate on charge/repair completion, bay damage/recovery, assignment/return, stranding/loss, construction authorization/completion and successful restore. Settled bays skip dock iteration while retaining interval allocation validation, active autonomous missions, reporting and routine dispatch obligations. Avoid full telemetry construction in advancement loops. These are local conditional operations within the current coordinator, not implemented station-wide multi-second skipping. Bounded linear work and deadlines remain suitable for future boundary-aware advancement.

### Equipment-owner boundary and persistence

The current save format (see [ARCHITECTURE.md](ARCHITECTURE.md#persistence-and-developer-tools)) includes LOGISTICS in StationState's owner-key schema, detached candidate restoration and supply validation; prior versions are incompatible without migration. Persist actual identities, slot reservations, phases, endurance, local progress, roster cursor/credit, latest observations and pending reports. Validate slot and identity uniqueness, canonical serials, legal state combinations, queue order and progress, reciprocal retrieval relationships, supported targets, non-overlapping target dispatch/work windows (returning missions may coexist with a new assignment), elapsed bounds, report times/order, retention bounds and deployed endurance. Successful retained inspection outcomes require corresponding acquisition evidence or a received observation at least as recent. Station restore also requires exactly one pending or received matching completion outcome for every returning BT-01 mission; an absent receipt must not silently erase completed work. No callbacks are serialized.

Operation IDs and per-bay serial counters use 2,147,483,647 as an exhausted sentinel, not an issuable identity. Reserve sufficient remaining serial capacity for the entire construction queue; reject dependent commands cleanly at exhaustion. This is a defensive persistence boundary, not a practical gameplay resource. Rebuild derived demand without starting work, receiving reports or observing new faults. Reject inconsistent restored electrical requests; require detached round-trip and continuation equivalence.

### Verification

The station smoke suite invokes `logistics_owner_checks.gd`, `inspection_rota_checks.gd`, `service_mission_checks.gd`, `fleet_recovery_checks.gd` and `service_center_checks.gd`. Preserve exact interval power accounting, concurrent dock progress, partition/restoration equivalence, capacity and reservation invariants, evidence acquisition versus receipt, rejection without mutation, and recovery from zero usable fleet. The independent test-only demand oracle checks the cached requests against exported physical state across representative transitions. Interface smoke covers navigation, held commands, telemetry gating, debug isolation, supported layouts and rendering-cache invalidation. Retain the existing manual CI workflow and unrelated station/electrical/COMMS checks.

The existing `logistics.advance` profiler scope is installed. Dedicated logistics profiling scopes, active-service/outage benchmark workloads and long advancement/publication measurements are deferred until the subsystem is more complete. Revisit with real equipment and material dependencies under the shared verification contract; do not introduce hardware-dependent CI timing thresholds. See [technical baseline](TECHNICAL_BASELINE.md#logistics-performance-checkpoint) for the informal graphical checkpoint.

## Deferred decisions

- **Further equipment integration:** extend the demonstrated BT-01 production servicing contract to other real targets, with appropriate owner callbacks, validated requests, findings and alerts. Define simultaneous cross-owner operation ordering as needed, fault-specific authorization, heterogeneous inspection cadence/coverage and dispatch priorities.
- **Warehouse:** agreed [equipment composition and warehouse-first sequence](#warehouse-equipment-and-operational-composition), with four dedicated storage components, two independently powered universal handlers, independent receiving and dispatch. Resolve capacities/initial fill, timed handling and staging, order/commitment semantics, concurrency, power, maintenance coverage, emergency access prerequisites and interface before implementation. Actual material-dependent drone servicing follows separately.
- **Reclamation and material-dependent servicing:** resolve remaining [material-cycle design questions](#warehousing-reclamation-and-distribution) at the relevant increment: delay/rates/batches, blocked-overflow acceptance, AUTO fairness and blocked manual objectives, machinery/power, transport, autonomous plant recovery and large-order staging. The delayed-manufacture/diversion policy, integer recovery credit and paired AUTO/manual allocation with latched reset are agreed working designs. Material pickup transfers, concrete fault costs and material-dependent servicing remain unimplemented. Finite drone payloads, cooperative multi-trip servicing and protected local recovery buffers remain deferred candidates.
- **Fleet and equipment mechanisms:** final initial states, balance, readiness/turnaround beyond charging, field damage during active missions, recall/resume/cancellation, recovery beyond minimum capability, integrated heavy-machinery maintenance and preventative maintenance. Replace binary supply with centralized sub-component allocation when ELECTRICAL supports it.
- **Operator instruments:** assessed diagnostics and schedule detail, stale fleet observation retention, material transport and remaining unsupported overview telemetry, bay header artwork and logistics-specific alerts. Concurrent service glyphs may overlap on shared guideways; aggregation or count markers remain optional future presentation work if traffic density warrants them.
- **Further integration and verification:** technical/security dependencies, representative logistics profiling and long-advance measurements when warranted by actual workloads.


Resolve these when the relevant feature is designed. No implementation is authorized merely by listing a candidate.
