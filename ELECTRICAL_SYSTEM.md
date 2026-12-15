# Electrical system

## Design intent and scope

Electricity is a shared resource on which Meridian Station's other systems depend. The operator supervises generation, storage and distribution, maintains equipment and reconfigures installed supply paths in response to changing demand, faults and resource scarcity. Healthy machinery should normally operate autonomously; intervention should arise from meaningful conditions and competing priorities, not arbitrary maintenance chores.

Follow [DESIGN_PRINCIPLES.md](DESIGN_PRINCIPLES.md), [SETTING_BRIEF.md](SETTING_BRIEF.md) and [ARCHITECTURE.md](ARCHITECTURE.md). This document describes the implemented electrical model and its approved development direction. Ratings, initial resources, balancing parameters and diagnostic thresholds are provisional. Future behavior and unresolved decisions are identified explicitly rather than presented as existing capabilities.

The owner has chosen a power/energy abstraction: kW, kWh, equipment state and connectivity. Do not introduce a voltage, current, waveform, frequency or phase-synchronization solver. Retain meaningful AC/DC compatibility, conversion losses, transfer capacities and discrete protection constraints as equipment develops. Keep the solution proportional to the actual network rather than building a universal circuit simulator.

## Installed equipment and topology

| Equipment | Current configuration and provisional ratings |
| --- | --- |
| GT-01–03 | Three independent geothermal turbine-generator trains, 60 kW each, connected to primary AC bus A through individual contacts. |
| DG-01 | Diesel backup on reserve AC bus B; 150 kW, 2,000 L fuel capacity. |
| PV-01–03 / PV-CTRL | Three independently isolatable rooftop panels, 0.8 kW peak each (2.4 kW total); one DC controller with an exclusive selected storage destination or OFF. Approximately 3 m² per panel is a provisional physical-size target. |
| BAT-A / BAT-B | Independent primary and backup banks on A and B respectively; each 100 kWh, 25 kW input, 100 kW AC export. |
| BT-01 | Reversible, lossless 150 kW bus tie. Positive transfer is A to B. |
| FDR-01–04 | Four distribution feeders, each 250 kW, individually isolated and assignable to A or B. |
| AUX-01 | Short-duration station buffer; 3 kWh, 150 kW shared output, 10 kW AC charging input; independent A/B inverter ports and a DC recovery output. |
| AUX-CTRL | Protected local control reserve; 1 kWh, 0.25 kW input/output. |
| AUX-DG | Diesel starter reserve; 0.5 kWh, 1 kW input, 10 kW output. |
| AUX-GEO | Shared geothermal starter reserve; 2 kWh, 2 kW input, 15 kW output. |

All storage conversion uses 95% efficiency in each direction. Exact electrical ratings and startup parameters are defined in `simulation/electrical/electrical_config.gd`.

The intended primary plant is a binary-cycle Organic Rankine Cycle (ORC) system. The three units are parallel generating machines, not stages of one turbine; they can be operated or taken offline independently, including for future maintenance. Their combined capacity should comfortably support normal station operation, with progressive capacity loss as units become unavailable. Shared heat exchange, circulation and heat rejection can constrain multiple trains. A suitable underground heat source is a deliberate setting assumption; its precise geology and location remain undecided. The detailed plant is planned, not currently modeled.

BAT-A provides routine storage and bridging; BAT-B can remain isolated to preserve an independent recovery reserve. Independent battery condition tracking is an intended equipment-development capability, not currently modeled.

The current diesel model provides backup generation capable of supporting normal station demand, limited by its finite fuel stock. This is a provisional backup configuration; the eventual technology or replenishment mechanism must be reconsidered under the [station-wide resource philosophy](LOGISTICS_SYSTEM.md#resource-philosophy--station-wide) before detailed backup machinery development. Solar makes a small supplementary contribution appropriate to polar conditions and provides a DC recovery path even without main AC supply. The panels correspond to the station exterior illustration.

### Initial scenario

GT-01/02 run and are connected; GT-03 and DG-01 are stopped and disconnected. BT-01 is open. BAT-A is AC-connected at 87 kWh; BAT-B is AC-isolated at 100 kWh. Diesel starts with 2,000 L. All PV contacts are closed, PV-CTRL selects BAT-A, and the explicit scenario irradiance factor is 0.2 (0.48 kW initially available, subject to acceptance). This is not a weather or daylight simulation.

FDR-01/03 are on A, FDR-02/04 on B, all closed with priorities 1–4. FDR-01 contains the initial consumer registry; other feeders start empty. All auxiliary stores start full; their default modes and routes are specified below. Initial health and shared geothermal availability are nominal.

### Connectivity and isolation

Installed equipment has stable identities and explicit connections. Operating state, condition, contact position, energization and actual power flow are independent: a running generator may be isolated, a charged bank inaccessible, an energized bus unloaded and healthy equipment unpowered. A feeder connects to exactly one bus and must be open before bus transfer. Neither auxiliary inverter ports nor isolated charger inputs create another bus tie.

Compatible AC generators and inverters are assumed synchronized for accepted switching. A bus is energized when a connected grid-forming source has available output; a closed tie propagates that state to the other bus. An open contact is not interchangeable with a closed, dead connection. Solar feeds storage independently of main-bank AC isolation.

Reconfiguration means operating installed, compatible and rated paths, not arbitrary physical rewiring. Do not bind consumers to individual generators or allow connections between arbitrary ports. Future topology changes must update the model and its schematic together. Physical rewiring procedures and availability remain undecided.

## Electrical simulation and accounting

The electrical owner (`simulation/electrical/electrical_system.gd`) solves supply, integrates energy and exposes validated commands and detached readings. `electrical_config.gd` defines installed ratings and defaults; `electrical_network.gd` implements the two-bus tie. The diagnostic observer is separate (see below). Station composition and time ownership are defined in [ARCHITECTURE.md](ARCHITECTURE.md).

### Solve order and elapsed time

The electrical owner establishes a coherent next-interval forecast at initialization, after accepted model inputs or commands, and after each completed one-second interval. It executes the full solver when required, or retains the existing valid forecast under the [conditional solving contract](#conditional-electrical-solving-implemented). Solving does not integrate time or consume resources, but is not a pure query: it may update the AUTO interruption episode or abort a startup when immediate interlocks fail. Only the elapsed step integrates energy, fuel and timed progression; telemetry queries do not advance or mutate the simulation.

1. Reset flows, calculate generator and PV availability, and prepare local auxiliary loads and startup interlocks.
2. Allocate ordinary consumer service using normal sources, without the station buffer.
3. Evaluate the AUTO buffer interruption episode against connected-load deficits; recalculate consumer allocation with available buffer capacity where applicable.
4. Allocate protected and explicit AC recovery charging after ordinary feasible consumer service.
5. Commit normal source dispatch in configured order, then buffer output as required; establish the resulting signed tie flow.
6. Allocate PV input to the selected destination.
7. Charge local auxiliary reserves from their configured eligible paths, including surplus AC or manual buffer DC.
8. Recharge the station buffer from eligible spare generation.
9. Charge main banks from spare geothermal generation, then permitted diesel generation.
10. Publish coherent equipment, bus and consumer readings.

The elapsed interval integrates the preceding allocation, including fuel, storage losses, auxiliary consumption and startup countdowns, then establishes the next forecast by conditional reuse or a full solve. Energy is integrated as kW × elapsed hours = kWh. Resources are bounded by their available energy, remaining capacity and power limits; newly achieved startup readiness cannot retroactively generate power during the preceding interval.

The last-interval audit records generation, PV production, served facility demand, local dedicated consumption, net storage change, conversion losses, fuel used and balance error. Internal transfers are not additional generation or consumption. The energy identity is AC generation plus solar energy = served facility energy + local dedicated load energy + net stored-energy change + conversion losses. Tie transfer is lossless in the current model.

### Advancement optimization constraints

The electrical model is the first implemented example of the [simulation development contract](ARCHITECTURE.md#simulation-development-contract). Preserve the following electrical-specific constraints in subsequent model changes:

- The solve is not a pure derived calculation: local startup interlocks can abort operations and normal-service assessment can start or clear an AUTO interruption episode. Preserve these transitions, including the unbuffered assessment.
- Unchanged demand and topology alone do not establish forecast validity. Fuel, reserve and charge-target headroom, PV-assisted discharge, auxiliary capacity and recharge, control consumption, startup interlocks and timers can change next-interval limits. Limits use the existing one-second energy feasibility envelope; increasing its duration changes allocation semantics. Preserve partial final-interval service and the next forecast.
- Conditional reuse depends on effective constraints and transition preconditions, not raw stored-energy equality or command-only invalidation. Retain the full fallback, command and restore boundaries, and owner-local observation invalidation. Do not introduce a generic cache framework.
- Multi-second or analytical integration is not implemented for electrical resources. Any future change must respect allocation changes and observation thresholds, retain latest completed interval audit semantics (not multi-second totals), preserve resource balances and command/restore behavior, and demonstrate independent equivalence.

When changing allocation or the validity rule, compare identical inputs against the unconditional reference, including delivered power, flow and forecast readings, saved state, history, alerts and independent energy balances. Exercise exact and near-boundary fuel depletion, reserve/target limits, PV-assisted discharge, local control and startup reserve exhaustion, AUTO episodes, simultaneous transitions and restoration. See the [verification contract](ARCHITECTURE.md#simulation-verification-contract).

#### Conditional electrical solving (implemented)

Ordinary elapsed steps now reuse the preceding coherent electrical forecast only when the same conservative validity rule passes before and after the original one-second resource integration. No separate cache, prediction horizon, new clock, or saved validity metadata is needed. The installed owner retains its existing derived allocation. Before and after effective ceilings must match exactly; topology, configuration, demand and route changes still take the original immediate solve path through validated mutators (unchanged demand batches remain no-ops). On a rejected start boundary, skip the second signature construction and perform the full solve. Do not infer eligibility from elapsed time, low demand, unchanged commands or raw resource stability alone.

The valid regime has no active startup, non-AUTO buffer configuration or normal-supply interruption episode. With those guards, effective source, storage, local load and recharge constraints determine the same deterministic allocation and local charging reasons. PV input ceiling depends on retained inverter discharge: unchanged export constraints and the unchanged pre-charge allocation determine that discharge before solar charging. A changed constraint or guard uses the full solver. Every interval retains the original resource arithmetic, latest-interval conservation audit, and observation revision increment. Coherent station observations and alert hysteresis run unchanged. Restore always reconstructs the forecast by a full solve; the next interval independently evaluates eligibility. The rule is owner-local and relies on all physical/configuration mutations going through the validated electrical boundary.

The test-only runtime override `force_full_solve_for_test` disables reuse, with no serialization or player command. Ordinary profiling reports elapsed reused/fallback counts and fallback reasons, separate from full solve scope invocations (which also include commands). Existing reference comparisons now use unconditional solving; extended tests check exact electrical forecast, persistent state, resource conservation, diagnostic history and alerts across both execution branches, near resource boundaries, startup completion, AUTO timeout, recovery and restore. The headless paired bulk comparison and graphical controlled reference also compare the derived electrical readings, not just saved inputs. The original shadow eligibility experiment is documented in [TECHNICAL_BASELINE.md](TECHNICAL_BASELINE.md#conditional-electrical-solver-shadow-experiment-historical). Its temporary comparison code and UI were retired after paired execution measurements. The implemented rule reduced short nominal bulk processing time by approximately 12%, and repeated distress measurements showed no material wall-time penalty. A same-build ten-hour nominal bulk comparison reduced wall time by 13.51% with exact final state and electrical forecast equivalence. These results are workload-specific, not proof for every command schedule or resource regime. See the [technical baseline](TECHNICAL_BASELINE.md#final-ten-hour-nominal-checkpoint) for measurements and limitations. Retain the conservative guard and independent reference tests when changing electrical allocation or transition rules.

### Power and energy reporting

Distinguish installed capacity, presently available generation, actual generation, requested and served demand, unserved demand, available export, reserve and curtailed PV. Station AC availability counts connected generators, not storage or PV as separate AC generators. Total capacity does not guarantee accessible local supply. Disconnected requested loads remain unmet.

Each bus reports generation, connected available and installed generation, requested/served/unserved demand, storage and auxiliary flows, local charger sinks and signed net import. Accessible generation headroom is unused online generation locally plus reachable unused generation through remaining tie capacity; it excludes battery export and reclaimable charging. Headroom for different buses is not additive. Station demand and served/unserved totals sum registered feeder consumers only. Dedicated auxiliary loads and storage charging are accounted for separately, including local charger sinks on each bus. Generation can therefore exceed requested facility demand without an accounting error. All flows and losses still enter the energy balance.

All readings are detached snapshots. Preserve the distinction between actual model state and reported telemetry if sensor faults or unavailable measurements are introduced. Do not invent machinery behavior in the presentation.

## Distribution and consumers

Feeders are distribution groups, not additional source buses or permanent station departments. Each has one assigned bus, an isolation contact, a rating and priority. Each registered consumer has a stable ID, optional installed-equipment description, one feeder assignment, internal priority, requested power, minimum useful power and actual delivered power. A consumer may represent a subsystem or individual equipment port where useful. Do not prescribe permanent group names or assignments before the equipment is defined.

Assignment and both priority levels are operator-configurable. Lower positive integer priorities take precedence; ties break by stable ID. Adjacent moves and stable-ID rank drops normalize the affected list atomically and solve once, including preexisting ties or gaps. Cross-feeder drops use the validated assignment command, preserve numeric consumer priority and sort by priority and ID. Assignment is atomic with no dual connection or simulated switching transient. Bus transfer still requires isolation. Adjustable feeder caps are not yet implemented; any later operator cap must not exceed installed rating.

### Allocation and load shedding

Allocate in feeder priority order, then consumer priority order, respecting feeder capacity and the exact two-bus feasibility envelope: combined served demand cannot exceed combined accessible supply, and service on either bus cannot exceed its local source capacity plus the rated tie transfer. An open tie has zero transfer capacity. When available, the buffer's shared output enters the combined constraint once and the applicable local constraint only where its port is enabled.

The policy is opportunistic: serve the full request where feasible, otherwise provide partial power only if the declared minimum can be met. If it cannot, release the tentative allocation completely and continue to lower-priority consumers able to use the remaining supply. Binary loads declare their request as the minimum; proportional loads may declare zero. Reconsider all requests on every solve, restoring supply when feasible. Priority cannot override physical limits or create a path through an open contact.

Commit source flows only after service is allocated. Dispatch order must not cause a lower-priority load to block reachable higher-priority service by prematurely consuming the tie's capacity. The current solver bounds each bus's generation by local allocated demand plus permitted export, then resolves signed net transfer from the committed balance.

### Consumer registry and demand budget

The standalone electrical model registers RESIDUAL at 100 kW on FDR-01 as an explicitly unmodeled load, not a fictional list of installed machinery. Station composition replaces 5 kW with six real communications electronics consumers, 12 kW with the three service-center consumers 4 kW with six warehouse consumers and 7 kW with seven reclamation consumers, leaving 72 kW residual. Two separately assignable antenna heaters, HTG-01/02, add 0/1/3 kW each according to mode, with proportional allocation and no further residual deduction. Both begin in ANTI-ICE (1 kW each). Initial docked drone charging adds another 20 kW, yielding 122 kW requested station demand. See [COMMUNICATIONS_SYSTEM.md](COMMUNICATIONS_SYSTEM.md) and [logistics consumers](#logistics-consumers).

As real equipment is introduced, explicitly deduct its nominal replacement from the residual budget atomically at registration; additional dynamic consumption is not automatically deducted. Derive aggregate demand from the registry, never from a second authoritative load total. Synthetic test consumers are fixtures, not station equipment.

### Logistics consumers

StationState registers IBAY-01 (inspection drone bay), RBAY-01 (repair drone bay) and MAT-01 (material pickup station) as separate consumers, all initially on FDR-03. Each has a provisional 4 kW base demand; bay charging and active replacement construction add dynamic demand according to [LOGISTICS_SYSTEM.md](LOGISTICS_SYSTEM.md#provisional-electrical-demand-and-bay-concurrency), which owns the facility ratings and operating behavior. Individual drones and bay sub-components are not separate registered consumers at this stage. Warehouse registers HND-01/02, RCV-01, DSP-01 and DCK-01/02 on FDR-03 (priorities 4–9); passive racks are not consumers. Each handler requests 1/5 kW, each transfer station 0.5/2 kW, each dock 0.5/3 kW at standby/active work, subject to owner gates. See [warehouse power and supervision](LOGISTICS_SYSTEM.md#warehouse-power-and-supervision). Retain ordinary configurable feeder assignment and priority.

The three service-center consumers replace 12 kW of residual demand and warehouse standby replaces a further 4 kW, leaving 79 kW before reclamation's further 7 kW replacement (72 kW now). Charging is dynamic demand. At the present initial communications/heater demand, the base station demand remains 102 kW, rising initially to 122 kW with ten drones charging (126 kW if all twelve charge). Replacement construction is implemented as one additional 4 kW request per operable bay with a head construction job, subject to reserved slot capacity and actual delivered power. These are requested consumer totals, not guaranteed delivery or total generation including separate storage/auxiliary flows.

**Installed reclamation integration:** seven separately configurable consumers IMP-01, RCL-01, PRC-01/02, FAB-01/02 and EXP-01; BUF-01–04 passive. See [reclamation power and local maintenance](LOGISTICS_SYSTEM.md#reclamation-power-and-local-maintenance) for provisional per-machine ratings and recovery loads. Default FDR-03 assignment after existing warehouse consumers (IMP-01, EXP-01, RCL-01, PRC-01/02, FAB-01/02 in priority order); 7 kW total standby replaces residual demand (79 → 72 kW); up to 80 kW nominal active plant demand adds 73 kW above idle. With otherwise base station load of 102 kW this is approximately 175 kW requested before additional warehouse activity/charging; normal two-train 120 kW generation cannot supply unrestricted maximum load alone. Fast and pure-strategic batches have identical active power per line and different durations. A committed otherwise eligible operation retains its active request when shed rather than oscillating through standby; a strategic batch additionally requires actual IMP-01 supply, with no second feedstock load or allocator. Primary work and local maintenance requests are mutually exclusive. Verify allocation and meaningful degraded operation without changing generator ratings, feeder capacities or solver rules. Initial total requested demand remains unchanged; normal production admission is enabled after competing claims and active-transfer persistence prerequisite CI passed. Normal production, local maintenance and developer fixtures use actual allocation; the buffered carrier has no additional registered consumer.

The approved **temporary binary supply policy** for initial LOGISTICS integration declares the full request as minimum useful power; see [station integration and power](LOGISTICS_SYSTEM.md#station-integration-and-power). Replace this policy once ELECTRICAL has designed and implemented compound-consumer sub-component allocation. The contemplated expandable consumer capability could centrally allocate/prioritize sub-components (such as bay control, chargers and production); its interface, solver change and operator controls remain exploratory. Do not commit LOGISTICS to a fixed local priority order in advance of that decision. Preserve atomic demand collection, actual interval allocation, power conservation and existing feeder/consumer ownership; do not double count a parent's demand or delivery in any future sub-component representation.

## Generation, storage and power management

Default normal dispatch is geothermal → BAT-A → BAT-B → diesel; the four groups are reorderable. Geothermal trains share group dispatch proportionally to available output. Source preference and charging policy are independent. AUX-01 is outside this order and supports remaining feasible deficits. Diesel does not start automatically.

Each generator has an absolute output limit from zero to its rating, defaulting to rated output. Operating limits do not constitute condition faults. Available output depends on operation, health, shared geothermal input and the operator limit; diesel is also bounded by interval fuel availability. A zero limit does not stop a running unit or remove diesel idle consumption. Diesel burns 3 L/h when running plus 0.25 L per generated kWh, including energy produced for charging, and stops when fuel is depleted.

Solar availability depends on panel contact, health and the explicit irradiance factor. Shared geothermal availability and generator/PV health are validated model inputs, not automatic wear or detailed environmental/machinery models.

### Main-bank policy

Each bank independently sets charge and AC export limits (0 to hardware rating), protected reserve and charge target (0–100%, reserve ≤ target), and permissions for geothermal and diesel AC charging. Defaults are hardware limits, reserve 0%, target 100%, geothermal enabled and diesel inhibited. Policy is persisted with the session; reusable policy presets remain future work.

Lowering a target does not discard stored energy. Raising reserve above stored energy inhibits cell discharge without creating energy. AC isolation blocks AC charge/export but not independent DC solar input. PV can support the connected inverter at or below reserve, including an empty bank, and offset export at or above target. PV input is curtailed only as required by input limits and permitted net storage gain. AC and PV share the input limit; AC export has its own limit.

Terminal power (`power_kw`) is AC input + PV input − AC export. Net stored power (`storage_power_kw`) is (AC input + PV input) × efficiency − AC export / efficiency. Positive net stored power increases energy; negative depletes it. Battery status and the overview signed kW reading reflect net stored power; details distinguish input and output paths. Input and inverter losses both apply to PV passing through the DC link.

No simultaneous opposing AC converter flows or battery-to-battery charging. While a bank or buffer exports into an electrical island, automatic AC charging in that island is inhibited; isolated islands may charge and discharge independently. After feasible service and auxiliary recharge, spare generation charges main banks in primary/backup order, geothermal before permitted diesel. Infeasible consumer requests do not block useful surplus charging.

## Auxiliary power and recovery

### Station buffer (AUX-01)

The buffer bridges short shortages, not a replacement for main generation or a bypass around open feeders. Its two independently enabled AC inverter ports (both initially enabled) share one energy and output ceiling. Both ports serve local deficits first; a single enabled port can serve the other bus only through BT-01.

- **AUTO (default):** on the first connected-load deficit in the normal-only solve, start a 30-second window, including deficits caused by sudden demand increases. Count elapsed seconds even if no useful output is possible. Stop early when normal service covers connected demand; do not retrigger until that service is restored. Duration is configurable from 1–120 seconds; editing can shorten but not extend an active window. Changing mode cancels the window.
- **MANUAL:** supplies feasible deficits without timeout until disabled or depleted; explicit override for sustained shortage. Enables the independent DC recovery output.
- **STANDBY:** charges without exporting.
- **ISOLATED:** inhibits charging and export, retaining port/feed configuration.

The AC charging feed is selectable A/B/OFF (default A). Recharge from unused geothermal then diesel follows ordinary service and local auxiliary charging, before routine main-bank AC charging. Do not charge while exporting from either AC port or DC recovery output, or while a main bank exports in the selected island. OFF inhibits charging. There are no sub-second switching transients.

### Local supplies and provisional startup

AUX-CTRL continuously requests 0.1 kW for protected controls, independent of main AC. Delivered power is bounded by stored energy. Loss is reported but does not disable the terminal or impose game over; that consequence is undecided.

AUX-GEO supports one 30-second, 8 kW geothermal startup at a time. AUX-DG supports a 5-second, 10 kW diesel startup. The existing start interlock requires positive equipment health, available thermal input or fuel, sufficient stored starter energy at the output rating, and no concurrent startup of the same kind. Stop cancels a pending startup; fault or insufficient local supply aborts it. Spent energy is not refunded. Generator contact state is independent of startup or operation. Initial running machines are scenario state, not operator shortcuts.

These startup sequences are provisional and must migrate to the appropriate machinery owner as detailed equipment models are introduced. Main inverter and PV-controller startup remain implicit.

### Local recharge routes

Each local reserve selects exactly one route. The default routes are AUX-CTRL PROTECTED, AUX-DG AUTO-B and AUX-GEO AUTO-A.

| Route | Current behavior |
| --- | --- |
| AUTO-A/B | Charge from surplus geothermal then diesel accessible to the selected bus, inhibited by main-bank or buffer export in its island. |
| REC-A/B | Deliberate AC recovery load using remaining feasible capacity after ordinary consumer service, with normal dispatch and active buffer support as applicable. |
| PV | Exclusive PV-controller destination; selecting it releases the previous destination. |
| AUX-01 | Independent DC recovery converter, MANUAL mode only; shares buffer energy/output ceiling after AC service, even when its AC ports are disabled. |
| OFF | No input. |
| PROTECTED | AUX-CTRL only: two isolated A/B charger inputs with one shared 0.25 kW limit, allocated before other deliberate AC recovery loads. Aim for equal contributions where feasible, then use either available path for the remainder. Main batteries and active AUX-01 may contribute. |

Local charger priority is CTRL, DG, GEO. No recovery route bypasses isolation, reserve, source or tie limits. Local AC charger flows are separate bus sinks, not feeder requests, and do not trigger AUTO ride-through. Shed nonessential facility loads to free recovery capacity where necessary.

A local store may accept charge while supplying its dedicated load; AC and DC routes remain mutually exclusive, with input bounded by rating and interval energy room. Report per-bus AC input, DC input, delivered local load and signed net storage power. Distinguish CHARGING, DISCHARGING, MAINTAINING, READY and EMPTY from input availability or restriction reasons. All local stores and internal flows participate in the conservation audit.

Recovery from main-bus blackout is conditional on surviving equipment, installed paths and energy/fuel reserves, not guaranteed.

## Diagnostics and telemetry

Electrical diagnostics are read-only assessments of coherent electrical readings, not independent equipment state or dispatch rules.

The first observation-cost optimization provides `observation_readings()`, a detached projection of the facts required by the electrical observer. Instrument callers retain full `readings()` and `summarize()` contracts; both detailed and observation assessments use the same condition/resilience policy and derived flow status. The observer omits formatted detail, presentation-only findings and unused totals. Alert-relevant findings retain their existing deterministic relative order.

Every completed electrical solve increments an owner-local runtime observation revision; effective configuration mutations solve through that boundary, every elapsed step advances the revision (including retained-forecast intervals), and successful electrical restore increments it after installing a coherent forecast. The station records the last history-sampled revision. A pre-advance history sample is redundant only when that revision is unchanged: direct scenario inputs that change the forecast are still observed before stepping at the original scenario timestamp. Full coherent observation (including reserve hysteresis, alert source reconciliation and history) still runs at the same boundaries; the stamp never suppresses these observations. The owner and observer remain station-owned; model changes must use validated owner mutations. After successful station restore the validated forecast/history establish the stamp anew; it is not saved. This observation optimization is independent of conditional solver execution, and is not a new timestep, reduced-fidelity observation mode or generic dependency framework.

Station regression coverage compares the optimized path with full detached readings, detailed assessment and unconditional pre-advance history, including direct input timing, fractional/bulk progression, reserve hysteresis, faults, startup, isolation and restore/continue. Full-state, instrument-report and detached-projection comparisons remain exact. Actual performance benefit requires repeated matched target-hardware profiles.

- **Service:** SERVED, PARTIAL, OUTAGE or IDLE from total requested and delivered facility demand, including isolated requests.
- **Condition:** HEALTHY, DEGRADED or FAULT from generator/PV health and shared geothermal availability. Intentional isolation, operator limits and fuel exhaustion are not condition faults.
- **Resilience:** NOMINAL, REDUCED or CRITICAL according to the conditions below. CRITICAL takes precedence; otherwise any reduced condition yields REDUCED, and none yields NOMINAL.

| Resilience condition | Assessment |
| --- | --- |
| Connected-load deficit | CRITICAL |
| Normal supply insufficient for connected demand, even if buffered | CRITICAL |
| Protected control supply insufficient or AUX-CTRL SOC ≤10% | CRITICAL |
| Generation-only shortfall | REDUCED |
| Main-bank usable energy ≤25% of nameplate or export limit zero | REDUCED |
| Local reserve SOC ≤25% | REDUCED |
| Buffer SOC ≤25%, mode other than AUTO, or neither AC output port enabled | REDUCED |
| Diesel fuel ≤25% of capacity | REDUCED |
| No ready alternate generator | REDUCED |

These provisional assessments are not protection interlocks or global alert severities. Individual findings can have different severity from the aggregate resilience assessment.

Generation-only shortfall is a topology-aware lower bound excluding storage, charging, feeder caps and binary minima. Connected and isolated usable main-bank energy are reported per bus without double counting; export-inhibited banks are excluded. Alternate candidates are running isolated generators or individually start-capable stopped machines with positive output limits and sufficient local supply, subject to startup interlocks. They do not guarantee simultaneous starts or successful recovery.

Current findings are generated by the assessment from active conditions, with stable target/code ID, equipment target, caption and severity; sorted by descending severity then ID. They cover equipment health, connected/isolated feeder deficits, main/local reserve restrictions, control supply, buffer readiness and normal supply, generation shortfall, low fuel and alternate availability. They are not necessarily a one-to-one representation of aggregate assessment severity. Cleared conditions disappear on refresh.

The station-owned observer records up to 128 discrete observed transitions with sequence, scenario timestamp, target, channel, previous/current value and severity. The initial baseline is unlogged. Sampling occurs after command-driven refresh and at whole-second boundaries, including direct scenario input changes; numeric changes within an observed band are not events. Channels cover assessment axes, generator condition/operation/contact, panel condition/contact, bank reserve/flow/contact, local reserve/route, buffer reserve/mode/output, control supply, fuel, tie contact, bus/feeder supply and feeder bus assignment. No invented prehistory or inferred hidden causes.

MAIN power status derives from service; its displayed summary also distinguishes served-but-degraded condition or resilience. Electrical annunciators report the three axes; diagnostics provides active findings and historical transitions separately. The global alert framework consumes the electrical-domain policy in electrical_diagnostics.gd, using the same coherent assessment as the history observer; historical events never become the active alert queue. Diagnostic severity is not automatically global alert severity. See [ALERT_SYSTEM.md](ALERT_SYSTEM.md) for the shared contract.

Initial electrical alerts: a single POWER/SUPPLY warning for connected unserved load or insufficient normal supply requiring auxiliary support (not each affected feeder); generator fault/degradation cautions; low usable main-bank reserve cautions at 25% of capacity above configured reserve, clearing above 30%, omitted if export is intentionally inhibited; AUX-CTRL caution at 25% SOC and warning at 10% or insufficient control supply, de-escalating above 15% with supply restored and clearing above 30%. Hysteresis belongs to alert policy; the existing local diagnostic bands are unchanged. Deliberate isolation alone, standby, normal startup and ordinary command feedback are not alerts. These initial thresholds are provisional balancing values.

## Integration and command boundaries

Follow the [cross-system power contract](ARCHITECTURE.md#cross-system-electrical-power-contract--model-interface-implemented). Equipment-specific startup demand, surges, thresholds, interruption consequences and local reserve use belong to the machinery owner; electrical allocation accounts for actual power and energy on installed paths.

The focused model interface consists of:

- `register_consumer(id, feeder, requested, minimum, priority, replace_residual_kw, description)`: validate and register a stable consumer with an explicit residual replacement.
- `set_consumer_request(id, requested, minimum)` updates one consumer through the same validation as a batch.
- `set_consumer_requests(requests)` validates an array of records with `id`, `requested_kw` and `minimum_kw`, then commits all changed values and solves once. IDs must be unique and registered. Any invalid entry rejects the entire batch. Empty and unchanged batches succeed without solving.
- `consumer_reading(id)` returns a detached consumer reading, including its actual allocated supply.
- `consumer_delivered_kw(id)` returns only the current forecast delivered kW for a known installed consumer. Use this scalar for dependency checks that do not need the full consumer record. Unknown IDs are a wiring/programming error, not a valid zero allocation. It does not solve, observe or advance time. Consumer identity lookup uses an owner-local index of the same registry records; registration updates it and validated restoration rebuilds it. The ordered registry still owns allocation and persistence; no cached forecast or new saved authority.
- `readings()`: detached electrical telemetry, including feeders, consumers, equipment and interval audit.

Operator commands enter through `StationSession.electrical_command(action, target, value)` for installed controls: generator start/stop, contacts, isolated feeder bus transfer, assignment/priority, PV routing, source order, power policy and auxiliary settings/routes. Model validation is authoritative; acceptance refreshes dependent equipment without advancing time, rejection reports a reason without changing state. Scenario condition, resource and demand setters are not player commands.

The station's coordinated interval and dependency refresh are specified in [ARCHITECTURE.md](ARCHITECTURE.md#coordinated-whole-second-interval-implemented). In particular, AUX AUTO evaluates the normal-only connected-load deficit only after the complete demand batch across participating consumers has been applied; intermediate demand edits must not trigger fictitious interruption episodes.

### Instrument contract

The live overview shows actual topology, equipment condition/operation, contacts, directional flow, generation/availability, consumer balance, reserves and fuel. Equipment bodies inspect/select rather than directly operate machinery; dedicated controls request validated commands and display outcomes. Shared station balance and diagnostic annunciators, read-only bus composition, equipment controls, power management, distribution, auxiliary routing and diagnostic inspection are implemented.

Follow [MFD_INTERFACE.md](MFD_INTERFACE.md) for pointer-first interaction, physical shortcuts, navigation and previews; [VISUAL_DIRECTION.md](VISUAL_DIRECTION.md) owns shared graphics conventions. Animated traces represent reported nonzero flow, with decorative rather than magnitude-dependent speed; they are not current measurements. Do not expose controls for unimplemented machinery or invent equipment telemetry.

The initial read-only application of [maintenance mode](MAINTENANCE_INTERFACE.md) is the ELECTRICAL overview: normal contact operation is retained, and separately selectable equipment/component zones open contextual details popups. Generating machinery bodies remain deferred; output contacts use distinct read-only maintenance identities. Equipment identities, observation coverage and actual fault/repair behavior remain subject to the electrical owner and shared servicing integration contract; the layer itself does not establish them.

### First discrete equipment fault: BT-01 welded closed

BT-01 retains actual contact position in the electrical network, last accepted commanded position and a separate latent welded-closed fault owned by ELECTRICAL. A weld can form only on a closed contact. It leaves conductivity and the existing 150 kW transfer model unchanged; it does not independently report a fault. An accepted OPEN command does not move a welded contact. The actual position remains CLOSED and the operator sees POSITION MISMATCH, not a diagnosis. Command acceptance and achieved physical movement are distinct; actual position alone determines topology and allocation. Overview and switchgear controls reverse the retained commanded position, so CLOSE can withdraw a failed OPEN before repair. Withdrawing the command resolves the mismatch but does not remove a weld or invalidate its received diagnosis. A change to the command binding invalidates a held operation even if the earlier binding returns before release. The initial scenario remains healthy and open.

Physical inspection acquisition for this target can distinguish CONTACT WELDED CLOSED from NO WELD DETECTED (coverage limited to this mechanism). Acquisition itself is not received evidence. A repair completion removes the weld and immediately restores the actual contact to its last accepted commanded position. Thus a previously failed OPEN takes effect at the physical repair boundary without another operator action. The changed topology is reconciled with the next demand vector in one forecast, even when demand is unchanged; elapsed-interval allocation is preserved. Successful repair does not imply overall health. The current repair requires the existing repair-drone work timer, matching staged supplies and actual fault at completion. ELECTRICAL defines a provisional five-electrical-unit contact assembly replacement cost from the received unresolved weld diagnosis; requesting repair authorizes the logistics fulfillment order, and automatic dispatch waits for full staging, actual pickup readiness and valid diagnosis. Successful physical replacement consumes the assigned supplies and follows the retained command; failure returns unused supplies. See [material-dependent servicing implementation](LOGISTICS_SYSTEM.md#material-dependent-servicing-implementation) for exact custody, observations and recovery constraints. The successful replacement yields five provisional damaged electrical units carried by the returning drone to the reserved passive reclamation return terminal, with actual powered import/diversion following the logistics contract. Emergency direct extraction and strategic supply are restricted to restoring logistics equipment; electrical equipment including BT-01 requires ordinary material fulfillment and drone servicing. See [material-dependent servicing implementation](LOGISTICS_SYSTEM.md#material-dependent-servicing-implementation). Additional equipment-specific isolation/access interlocks remain separate design work.

The paused CONFIG → DEBUG → ELECTRICAL action CLOSE + WELD BT-01 prepares a closed contact, injects a weld and resumes ELECTRICAL on the current station. It is an explicit developer mutation, not a simulated lightning or overload event, and persists if the current station is saved. Normal commands cannot inject this fault. The model stores the latent weld and last command in the station save format; restore rejects an impossible welded-open contact or a healthy contact with mismatched command/position. There is no independent fault polling, RNG or per-second contact simulation. Surge remains a candidate exposure, lightning an undecided source; excessive-current welding is provisionally dropped. No autonomous electrical fault generation is installed.

BT-01 is registered in the production roster and the owner receives detached inspection findings and service outcomes. Repair dispatch requires a received weld finding not superseded by a received successful repair; a position mismatch alone does not establish a diagnosis. Authorization does not consult latent fault truth. At work completion the actual weld is checked independently. The owner saves the latest inspection and latest outcome per operation, with acquisition/completion times retained across reporting interruptions; station restore validates receipt consistency with LOGISTICS. The first inspection covers only weld condition, requires no additional modeled target power or isolation, and reports via the inspection bay. Physical work precedes routine inspection at a shared interval boundary, so a clear routine finding acquired in the same second as successful repair is valid post-repair verification. The production command and observation interfaces are implemented under the [shared servicing integration contract](LOGISTICS_SYSTEM.md#shared-servicing-integration); the maintenance popup consumes that boundary and distinguishes received weld, no weld reported and verify after repair. Normal schematic and switchgear detail indications use the received classification or position mismatch, not hidden fault truth. The main electrical schematic animates an observed mismatch by alternating retained red open and closed contact glyphs every 0.5 seconds, with a synchronized stepped POS MISMATCH caption. A faint static contact trace remains visible beneath both glyphs to indicate actual position. The reported CLOSED/OPEN text and actual power flow remain authoritative and steady. The lazily created effect applies glyph visibility and caption opacity only at displayed phase changes, stops processing while hidden or resolved and never issues commands, changes topology or rebuilds the static schematic for the blink.

A single electrical CAUTION with source-local identity `BT-01/CONTACT_FAULT` is active while reported position differs from the accepted command or the received weld diagnosis remains unresolved. Its caption distinguishes position mismatch from a weld reported by inspection; when both are present the description includes both. The electrical diagnostic assessment/history uses the same observations. It routes to the maintenance popup for BT-01. Latent or undelivered findings do not raise a caution. Physical repair restores the outstanding commanded position and clears the position mismatch immediately at the coherent observation boundary. A successful received repair outcome supersedes the earlier weld diagnosis for authorization/alert purposes. Until that receipt or a newer clear inspection, an unresolved received diagnosis remains active even when the observed position has recovered. Inspection bay outage does not erase the locally received unresolved finding: the alert describes that historical evidence, not live physical truth. No new fault generation, reporting network, or generic telemetry gating is introduced; position feedback follows the existing electrical observation contract. Retain simple switchgear as an appropriate abstraction: Meridian can infer position mismatch from command and electrical observations without a distinct telemetry component. A mismatch does not authorize external repair without actionable diagnosis (see [repair authorization](LOGISTICS_SYSTEM.md#repair-escalation-and-authorization)).

### Shared electrical contact model and servicing (PR #98; format 73)

BT-01 and the existing PV-01/DC-ISOLATOR identity share a small electrical-owned position-command/weld state helper. Actual conductive position remains authoritative in the existing electrical network/panel record. Each successful weld admission allocates a monotonically increasing target-local occurrence serial; zero means no active weld. Physical replacement of a contact requires the matching active occurrence, restores the retained commanded position and requests coherent next-allocation reconciliation when topology changes. Neither latent weld nor occurrence is exposed in instrument readings. PV-01 projects actual and commanded position plus mismatch. Other contacts retain their current behavior. No per-second scan, random generation or new topology solver.

Both BT-01 and PV-01/DC-ISOLATOR now participate in the installed inspection roster and explicit inspection/ordinary field replacement commands. Both use a provisional five electrical units and produce five damaged electrical units upon successful replacement. PV-01 is commissioned in the electrical overview and solar controls. Both reverse the retained command; glyphs and power flow continue to reflect actual connectivity. An observed mismatch or received unresolved weld adds a steady warning-colored contact/caption (no new blink effect); the detail instrument shows command, feedback and received inspection. H1 exposes external inspection/repair for PV-01/DC-ISOLATOR only, not the panel body or other isolators. The paused electrical DEBUG action CLOSE + WELD PV-01 explicitly prepares and welds that contact; normal commands do not introduce faults. A single CAUTION with local identity PV-01/DC-ISOLATOR/CONTACT_FAULT uses the same observed symptom/received diagnosis/verification semantics as BT-01 and routes directly to the contact popup; diagnostic feedback and inspection history use the contact identity. Contact inspection captures the occurrence at physical acquisition, carries it separately from the finding text, and retains it on receipt. Ordinary repair authorization stores the diagnosed occurrence; reciprocal job, cargo and mission identities preserve it through fulfillment. New evidence of the same occurrence can refresh the diagnosis, but another occurrence cannot substitute. At work the station validates received diagnosis and actual occurrence separately; an obsolete in-flight job fails without consuming intact supplies. Format 73 persists per-contact diagnostic observations, evidence, physical and independent material/scrap identities and validates impossible positions and invalid serials atomically on detached restoration; older save formats remain unsupported under the existing version contract. Natural fault generation and additional fault mechanisms remain deferred.

## Expanded electrical faults — agreed direction, not implemented

BT-01 is the reference physical servicing integration, now including real material fulfillment and scrap recovery. Expand real electrical fault capabilities incrementally, not a universal equipment framework. The near-term priority is meaningful station events and their concrete consequences; implement only the equipment faults and servicing extensions needed to exercise those events. The broader catalogue below is retained for later selection, not a commitment to implement all entries now. General equipment condition, deterioration-related fault generation and routine preventative maintenance are explicitly deferred until the other systems and gameplay are mature enough to judge their value; revisit whether to include them at all. Do not make them dependencies of event-driven faults.

### Event-driven faults

Prefer abstract events and simple condition proxies over detailed electrical transients, current, voltage or thermal models. Distinguish implemented sources, hypothetical sources and controlled developer injection; listing a possible cause does not authorize its producer. No autonomous electrical fault generation is installed. Provisionally drop excessive-current contact welding: the solver limits transfers and no compelling separate overcurrent mechanic has been established. Do not relax solver limits to manufacture faults.

An abstract surge is a candidate exposure event, not an instruction to weld a contact. A concrete producer may supply an affected domain/entry point and severity through a focused owner boundary. Evaluate eligible outcomes against pre-event actual topology, connection paths, component state and susceptibility, then apply them together at a coherent boundary. A connected unloaded path can be exposed; zero flow is not isolation. A weld requires an actually closed contact. Independent paths (e.g. AC and DC) retain independent exposure. Prefer one damage roll followed by selection of an eligible mutually exclusive outcome; independent functional faults may coexist. Exact probability, severity, damage budget, protection/trip behavior and event sources remain open. Ordinary rated operations should not be intrinsically hazardous; good station configuration should reduce risk.

Lightning is an undecided candidate source of surges, not an approved weather feature. If adopted, anomalous atmospheric activity and weather-station reports could support the setting mystery. Do not commit to a dynamic weather model, specific narrative or lightning frequency. Other candidate sources include abnormal control/electrical events, cooling or actuator-supply failures and environmental damage; implement interfaces only for concrete producers. Rare spontaneous faults remain a planned secondary source, not the majority of failures: prefer subsystem-level scheduled opportunities with weighted eligible targets, substantially lower susceptibility for critical equipment and no automatic rate increase from adding catalogue entries. Spontaneous faults are optional for early event development and not a prerequisite for implementing events; timing, rates and inclusion in a concrete increment remain open. Tune through playtesting.

### Candidate equipment catalogue

Use stable existing equipment/contact identities. Distinct physical faults may share symptoms and repair procedures. The effects and provisional repair methods below are design candidates, not installed capabilities or final recipes. Detailed equipment development is deferred except for bounded integrations needed by concrete events.

| Equipment / fault | Abstract physical effect | Candidate cause | Candidate repair / material |
| --- | --- | --- | --- |
| Switchgear — welded closed | Cannot open | Surge | Contact replacement / electrical (BT-01 installed: 5 units) |
| Switchgear — jammed open or closed | Cannot move from corresponding position | Wear, mechanical damage | Clear obstruction, adjust / none |
| Switchgear — actuator failure | Retains actual position despite commands | Surge, mechanical/control damage | Replace actuator / mechanical |
| Switchgear — high contact resistance | Reduced safe transfer ceiling | Wear, contamination | Refurbish contacts / provisionally none |
| Switchgear — position sensor failure | Incorrect position indication | Surge, electronics damage | Replace sensor / electronic |
| BAT-A/B — inverter failure | AC discharge unavailable | Surge, thermal stress | Converter replacement / electrical |
| BAT-A/B — charger failure | AC charging unavailable | Surge, electronics failure | Charger replacement / electrical |
| BAT-A/B — partial converter failure | Reduced charge/discharge rating | Thermal stress, deterioration | Procedure undecided |
| BAT-A/B — storage module failure | Reduced usable capacity | Thermal stress, deterioration | Procedure undecided |
| BAT-A/B — battery management failure | Protective storage shutdown | Surge, controller malfunction | Procedure undecided |
| PV-01–03 — panel damage | Reduced output ceiling | Severe weather, physical damage | Procedure undecided |
| PV-01–03 — panel electrical failure | No output | Surge, physical damage | Procedure undecided |
| PV-CTRL — controller failure | Solar charging unavailable | Surge, electronics failure | Procedure undecided |
| PV-CTRL — partial controller failure | Reduced charging capability | Thermal stress, deterioration | Procedure undecided |
| PV-CTRL — stuck routing contact | Cannot change actual storage destination | Surge, actuator failure | Procedure undecided |
| AUX-01, AUX-GEO, AUX-DG — charger failure | Failed recharge capability unavailable | Surge, deterioration | Procedure undecided |
| AUX-01, AUX-GEO, AUX-DG — output converter failure | Affected output unavailable; AUX-01 A/B paths may fail independently | Surge, thermal stress | Procedure undecided |

Switchgear includes BT-01, generator output contacts, feeder isolators, battery AC isolators and panel DC isolators. Mechanical locks can share actuation logic but retain distinct diagnoses; incompatible physical position locks must not coexist. Feeder transfer respects actual isolation. High contact resistance uses a real solver ceiling, not an instrument-only limit; no new loss model initially. Its applicability by contact type needs review. Position sensing differs from telemetry transmission: simple switchgear need not acquire a distinct telemetry module. Actual topology remains authoritative for allocation. Independently measured flow contradicting a reported open contact produces TELEMETRY INCONSISTENCY, not a hidden sensor diagnosis; zero flow alone proves neither position. Do not leak actual position via a glyph, control or query. Automatic investigation of inconsistency is undecided; the installed RCL-01 unexpected telemetry-loss policy is not automatically applicable.

Battery module faults must account explicitly for inaccessible energy rather than silently deleting stored energy. Preserve independent AC/DC paths and conservation. Snow/ice obstruction is an operating condition, not automatically damage. Defer additional auxiliary degradation and autonomous AUX-CTRL hardware failures until minimum recovery alternatives are demonstrated. Detailed generating machinery faults belong to future machinery development; output contacts remain electrical targets.

### Repair procedures and recovery

Distinguish physical fault from supported procedure. A procedure may address different compatible diagnoses without duplicating implementation; define target, actionable received diagnosis, physical prerequisites, material requirement, effect, removed components and, if eventually implemented, bounded condition restoration. Use existing single-category or material-free procedures, no individual parts inventory or multi-category recipes. The table's new material classifications are candidates; quantities, scrap, interlocks and exact costs remain open. No new materials are charged until a concrete procedure is implemented.

Support independent concurrent faults but initially serialize authorized corrective procedures per servicing target; unrelated targets can be serviced concurrently. Bind authorization and materials to the specific procedure and evidence, revalidate physical continuity at completion, clear only the supported fault and preserve unrelated evidence/condition. Generalize BT-01-specific routing, material and restore checks only as real targets require; reuse the current fleet, fulfillment, scrap and receipt contracts. External electrical repair uses ordinary supply, never logistics-only emergency delivery. Follow [shared servicing](LOGISTICS_SYSTEM.md#shared-servicing-integration) and [material-dependent servicing](LOGISTICS_SYSTEM.md#material-dependent-servicing-implementation).

Distinguish ordinary, important and recovery-critical capabilities when enabling natural faults; each implementation increment must identify its admitted failure combinations and demonstrate credible independent recovery paths for relevant cases before enabling them. Rare-failure weighting alone is insufficient. Do not introduce a magical last-working-unit immunity or bypass the installed emergency-supply restriction. Retain the current inspection rota initially and evaluate actual workload as the roster grows.

### Deferred condition and preventative maintenance concept

Retain this concept for reconsideration after the broader gameplay matures; do not implement condition/wear infrastructure now or treat inclusion as final. General physical condition and discrete capability faults would be separate. Events may cause either or both; selected persistent faults may cause additional deterioration through applicable elapsed exposure (limited secondary damage, not instantaneous unbounded cascades). Normal wear would be slow, with scheduled conditional checks only below a threshold, increasing risk (prefer accelerating initially), and a lower threshold guaranteeing an eligible deterioration fault rather than total failure. Requalification after repair, absent eligible faults, wear laws, rates and thresholds need design.

Corrective repair would clear the supported fault and could restore a predetermined bounded condition amount without blanket refurbishment or clearing independent faults. Preventative maintenance would restore condition, not silently repair unrelated faults; inspection only acquires evidence. Future routine external preventative servicing would be automatic, minor corrective procedures could be explicitly eligible for automation, and significant corrective repairs would retain operator authorization. Most routine work should be inexpensive or material-free where appropriate and fit fleet capacity, leaving room for exceptional work. This is future policy, not a change to the installed authorization rules. Decide whether to implement condition, wear and preventative maintenance together only after gameplay review.

### Advancement and development scope

Begin with event design and a concrete end-to-end fault slice (developer injection, physical consequence, observation, diagnosis, repair, recovery) using installed servicing infrastructure. Expand event handling and additional physical fault procedures as justified by actual event/gameplay needs; no broad equipment, condition or deterioration pass is authorized by this catalogue. Natural events should be enabled only with adequate management and recovery paths. Use simulation-owned deterministic scheduling/random state or equivalent event identities, stable ordering, pre-event eligibility and one authoritative resolution; no rerolls in queries, solver re-entry, UI or restore. Preserve elapsed allocation, coherent next-interval reconciliation, save validation and equivalent outcomes across time partitions, 5x and unattended advancement. Verify actual/reported topology, energy balance, evidence, materials/custody, simultaneous faults, recovery and relevant performance under the established verification contracts.

## Remaining development

**Deferred machinery development — detailed geothermal ORC plant:** migrate provisional geothermal operating state, startup/interlocks and achievable output into a machinery owner for the three parallel trains and shared plant. Machinery owns intent, readiness, startup/shutdown, achievable output, condition and auxiliary requests; electrical retains installed connections, dispatch, feeder feasibility, storage/auxiliary energy accounting and conservation. Advance machinery using actual interval generator loading and auxiliary allocation, then publish next-interval limits. Extend interfaces only for concrete dependencies; preserve the validated command boundary. Distinguish stopped, held, starting, running, tripped and degraded operation; support degraded configurations and observed diagnostics. Maintenance requests follow the [LOGISTICS system](LOGISTICS_SYSTEM.md#inspection-maintenance-and-ownership); integrated automated inspection and repair are the agreed direction for heavy generating machinery (including the eventual backup generator), with external inspection when integrated coverage is unavailable/insufficient or unexpected telemetry loss requires independent investigation. Follow the [equipment capability convention](ARCHITECTURE.md#equipment-capabilities-and-observation-agreed-development-convention) for primary, control, telemetry and maintenance capabilities, refined into actual geothermal subassemblies as needed. Follow the [equipment-integrated maintenance direction](LOGISTICS_SYSTEM.md#equipment-integrated-automated-maintenance); exact mechanisms and faults remain to be designed. Exact components, interlocks, ratings and graphical asset contract need design; candidate variables include working-fluid/thermal conditions, shaft speed, bearings and circulation. No speculative universal equipment framework.

Apply the same ownership and interval contract to the eventual detailed backup machinery. The implemented finite diesel fuel stock is a legacy exception to the [station-wide resource philosophy](LOGISTICS_SYSTEM.md#resource-philosophy--station-wide); revisit its replenishment or replacement before committing to detailed diesel machinery. The existing model remains authoritative until a replacement is agreed. Resolve circular black-start dependencies through explicit timing or an agreed startup contract; diagnostics should consume owner facts rather than reconstruct interlocks independently. Preserve atomic demand batches when integrating several dynamic consumers.

For major machinery or allocation changes, the archived `electrical_random.gd` independent cut-based allocation and energy oracle and `electrical_boundaries.gd` startup/AUX investigations are useful comparative tests. See [TECHNICAL_BASELINE.md](TECHNICAL_BASELINE.md#historical-audit-evidence) for archive reuse and limitations.

Other established directions and open decisions:

- Detailed backup machinery (diesel preheat, cranking, stabilization, starter energy, fuel and coolant behavior if retained), converter/switchgear expansion and discrete protection. Backup technology and resource replenishment remain open; automatic diesel startup is not implemented.
- Shared-environment solar availability (season, daylight, weather, icing/snow and panel condition); no automatic wear or converter hardware faults yet.
- See the expanded electrical fault direction above for event-first development and the explicitly deferred condition/maintenance concept. Physical rewiring and operator access remain to be designed.
- Other real facility consumers and dependencies, including heating, ventilation and research; geothermal waste heat as a possible later heating source.
- Optional strict capacity reservation, restoration delays, hysteresis, manual shedding or automation policies are exploratory, not current allocation rules.
- Control-loss consequences, detailed inverter/PV startup and policy presets remain unresolved or unimplemented.

Retain the existing two-bus/four-feeder power abstraction unless a concrete gameplay requirement warrants changing it. Tune provisional ratings against actual station demand and desired gameplay timescale, not illustrative endurance figures treated as specifications.

## Persistence

The electrical owner persists mutable equipment configuration, resources, startup progress, consumer requests/assignments, AUX interruption state and last completed interval accounting. Installed definitions remain outside the snapshot; restore requires the same registered consumer identities. Validate a detached candidate and rebuild the forecast without advancing time or changing startup/AUTO latches. The diagnostic observer separately preserves prior observations, bounded history, sequence and reserve hysteresis. See [ARCHITECTURE.md](ARCHITECTURE.md#persistence-and-developer-tools) for session validation, compatibility and verification.

## Verification

Retain headless electrical regression coverage for connection/isolation, tie and feeder limits, competing priorities across the tie, rejection of infeasible high-priority demand without residual allocation, restoration, source reallocation, variable requests, loss of individual generators and shared geothermal availability, reserve policy, charging paths, energy conservation, fuel and storage bounds, auxiliary ride-through/recovery, startup interlocks and diagnostics. Verify per-bus, feeder and consumer balances and absence of double counting, including alternative source routing. Include station integration tests for consistent elapsed-interval allocations and command refresh without time advancement. Verify that active page does not affect simulation progression, and that real UI commands/readings match the model. Check native and pointer interaction, all palettes and 1024 × 600 readability separately from headless tests.

After importing Godot, from the repository root:

- `godot --headless --path the-bunker-game --script res://tests/electrical_smoke.gd`
- Station and interface smoke tests are part of the existing CI workflow; see [TECHNICAL_BASELINE.md](TECHNICAL_BASELINE.md) for the verification policy.
