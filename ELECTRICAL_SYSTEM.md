# Electrical system

## Scope and intent

This is the working design for Meridian Station's electrical system, agreed in principle with the owner. The implementation baseline below distinguishes current modeled behavior from intended future equipment. Follow [DESIGN_PRINCIPLES.md](DESIGN_PRINCIPLES.md), [ARCHITECTURE.md](ARCHITECTURE.md) and [SETTING_BRIEF.md](SETTING_BRIEF.md). Exact ratings, initial resource quantities, balancing parameters and detailed failure models remain open.

Electricity is a shared resource on which other station systems depend. The player supervises generation, storage and distribution, maintains equipment and reconfigures the network in response to changing demand, faults and resource scarcity. Healthy equipment should normally operate autonomously. Intervention should arise from meaningful conditions and competing priorities rather than arbitrary maintenance chores.

## Equipment

| Equipment | Intended configuration and role |
| --- | --- |
| Geothermal plant | Primary generation: three independently controllable turbine-generator units in parallel, using a binary-cycle Organic Rankine Cycle (ORC) plant. Combined capacity comfortably supports normal station operation; loss of units progressively reduces available capacity. |
| Shared geothermal infrastructure | Geothermal resource, heat exchange, circulation and heat rejection. Shared equipment can constrain or disable several generating units at once. |
| Solar array | Three individually modeled rooftop photovoltaic panels, corresponding to the exterior illustration. Small auxiliary contribution, especially limited by Arctic daylight and weather. Charge control allows useful energy to reach storage even when the main AC supply is unavailable, if the required equipment and connections remain functional. |
| Emergency diesel generator | High-output, relatively low-maintenance backup capable of supporting the whole station under normal demand. Finite fuel; consumption depends on operation and load. |
| Primary battery bank | Routine energy storage and bridging interruptions, connected to its own electrical bus through appropriate conversion equipment. |
| Backup battery bank | Independent reserve on a different bus. Can remain isolated to preserve energy or support recovery; separately tracked capacity, charge, limits and condition. |
| Distribution and conversion | Buses, breakers, disconnectors, transfer connections, charge controllers and inverter/chargers as required to connect and isolate equipment. |

The geothermal units are separate generating machines, not stages of one turbine. They may be operated or taken offline individually for maintenance. The shared geothermal resource is a deliberate setting assumption; Meridian must have access to a suitable underground heat source, but its precise geology and location remain undecided.

Future equipment behavior should include meaningful operating conditions, startup and shutdown sequences, degradation, maintenance and faults. Candidate geothermal variables include working-fluid/thermal conditions, shaft speed, bearing condition and circulation availability; diesel candidates include preheating, cranking, stabilization, fuel, starter energy and coolant condition. Solar availability should reflect season, daylight, weather, snow or icing, and panel condition as those environmental models become available. These are intended development directions, not a commitment to simulate every variable in the first version.

## Network and reconfiguration

Model electrical topology from the outset, rather than assuming all generation and loads share a single supply. Equipment has stable identities and explicit connections to buses; connection state and equipment operating state are independent.

The initial working topology uses two electrical buses: primary A and reserve B, each with a separately isolatable battery bank and its own conversion equipment. Geothermal generation normally feeds A; diesel normally feeds B. A controllable bus tie provides a transfer path between them. Solar feeds storage through charge control, with the intended ability to direct charging to either bank. The precise converter arrangement, switchgear, feeder paths, normal switch positions and ratings are implementation-design decisions; this topology is a starting point, not a fixed limit on future network expansion.

The operator must ultimately be able to reconfigure supply paths, isolate damaged sections, transfer loads, redirect charging and use alternate feeds. Distinguish remote operation of installed switches from physical changes to wiring; the latter's operator procedure and availability remain to be designed. Do not hardwire consumer ownership to a single generator or assume that any pair of ports can be connected without compatibility, conversion or capacity constraints.

Electrical isolation matters: energy stored or generated on one disconnected section is not automatically available elsewhere. A running generator can be disconnected, a charged battery isolated, a healthy consumer unpowered, and an energized bus carrying no load. Represent these conditions separately. Closing a tie or changing a connection is a command with consequences, not simply a graphical edit.

Preserve a plausible recovery path from a main-bus blackout, conditional on surviving equipment and energy/fuel reserves. Independent emergency control and generator starter supplies are the preferred design direction; the exact arrangement and behavior of the operator interface during total power loss are not yet settled.

## Simulation model

The electrical simulation is authoritative and runs as part of the background station session, regardless of which MFD page is open. See ARCHITECTURE.md for the game-wide simulation/presentation boundary.

| Responsibility | Model behavior |
| --- | --- |
| Sources | Track operating state, available output, delivered electrical output and relevant equipment conditions. Respond to commands, events, demand and dependencies. |
| Storage | Track stored energy in kWh, usable capacity, independent charge and discharge power limits in kW, current signed power flow and relevant condition. |
| Connectivity | Track buses, equipment ports/connections, actual switch states, availability and isolation. Determine connected electrical sections and permissible transfer paths. |
| Conversion | Enforce modeled conversion direction, transfer capacity and losses. |
| Consumers | Expose requested demand and receive delivered power; account for priorities and unmet demand as distribution develops. |
| Network balance | Resolve source dispatch, transfers, storage flows and served/unserved demand from current topology and equipment state. Expose coherent readings and events. |

The electrical simulation intentionally uses power (kW), stored energy (kWh), equipment state and connectivity. Do not model actual voltage, amperage, AC waveforms or phase synchronization dynamics; the owner has explicitly chosen the power/energy abstraction. Preserve electrical-domain compatibility (AC/DC), transfer ratings and protection rules as discrete equipment constraints when relevant, without introducing a voltage or current solver. The initial solution should be proportional to the implemented network, extensible without a speculative universal circuit simulator.

Required accounting and behavior:
- Distinguish installed/rated capacity, presently available capacity, actual delivered generation, requested demand, served demand, available reserve and curtailed or unserved power. Reserve on an isolated section is not necessarily usable by another.
- Conserve energy across modeled connections, generation, consumption, storage and losses. Integrate energy over elapsed simulation time (kW × hours = kWh); never charge or discharge beyond available energy, remaining capacity or power limits. No simultaneous contradictory charge/discharge of a bank.
- A battery's signed terminal power must have a documented convention and distinguish charging, discharging and idle. Charge/discharge efficiency, if modeled, affects stored energy rather than creating energy. Diesel fuel is consumed by operation according to the implemented fuel model and cannot become negative.
- Resolve balances for each connected section and honor transfer limits; total station capacity alone cannot establish whether a particular bus or consumer is supplied.
- Commands and external events affect model state through explicit interfaces. Generator health, operating state, support-system availability, weather and other inputs affect achievable output through the simulation; the presentation must not invent or independently calculate equipment behavior.
- Equipment readings and status are derived from the same coherent model state. Distinguish actual state from reported telemetry if sensor faults or unavailable readings are introduced.
- Document time units, update order, source dispatch/charging policy and simplifications when implementing them. A first implementation may use a clearly identified provisional aggregate load until real station consumers exist. It must not claim detailed consumer systems or unimplemented maintenance, protection or environmental behavior.

Normal operation should prefer renewable primary generation and preserve emergency resources, with operator commands and automation able to influence that policy. Exact dispatch priorities, automatic diesel startup conditions, reserve charging policy and manual override behavior remain to be designed. Do not hide those choices inside incidental UI logic.

## Operator interface

Assign an ELECTRICAL command to an available MAIN softkey, preserving the physical MFD contract in [MFD_INTERFACE.md](MFD_INTERFACE.md). Its landing page is a live electrical single-line/network overview, not a generator-only list.

The overview should expose, at a glance:
- Actual equipment connections, bus membership, breaker/tie positions and energized or isolated sections.
- Each generating unit's coarse operating/fault status, available capacity and actual output; individual solar panel readings or a clear aggregate with access to details.
- Both battery banks' charge remaining, current power flow and charging/discharging/idle/isolated state; remaining diesel fuel.
- Network and relevant per-bus power balance, demand, reserve, unmet demand and important faults.

Represent the actual current network using consistent symbols and stable equipment identifiers. Distinguish an open switch from a closed but unenergized connection, and available capacity from actual flow. Static artwork may depict equipment; live lines, switches, status labels and flow indications come from reported simulation data. Do not draw a fixed topology that contradicts model connectivity. Use [VISUAL_DIRECTION.md](VISUAL_DIRECTION.md) for layout, symbology, contrast and readability.

Subsequent pages can expose geothermal, diesel, solar, storage and switchgear/distribution controls and diagnostics. Navigation and controls should be added only when their associated functionality exists. Operator inputs request validated actions; the resulting state and command acceptance/rejection are shown from the model or equipment-control interface. The MAIN station power indicator must ultimately derive from actual electrical service, not a separately maintained nominal flag.

## Development scope and verification

Initial implementation target: a real, independently stepped electrical network with two buses, three geothermal units, three solar panels, one diesel generator, two battery banks, explicit connections, actual power allocation, energy and fuel accounting, and the live electrical overview. The initial configuration, numerical parameters and supported operator switching/control subset must be stated in the implementation proposal. Defer more elaborate equipment pages, maintenance, startup sequences, protection, physical rewiring and real consumer integration until their behavior is defined; establish no fake controls or readings for them.

Keep numerical balancing adjustable and separate from live state. Previous illustrative ratings and endurance figures are not approved specifications. Tune them against actual station demand and the desired gameplay timescale once those are established.

Headless model tests should cover isolation and tie changes, loss of generating units and shared dependencies as implemented, charge/discharge and fuel bounds, transfer limits, conservation, unmet demand and recovery behavior within the implemented scope. Verify that stepping the session produces the same electrical results regardless of the active page, and that overview readings, connection graphics and commands reflect model state. Test interface readability and physical input separately.

Potential later cross-system interactions include weather affecting solar availability, electrical failures interrupting heating, ventilation or research, shared plant auxiliaries requiring power, and geothermal waste heat contributing to station heating. Define these when the corresponding systems are developed, not as simulated capabilities that already exist.

## Current implementation baseline

The initial simulation lives in `simulation/electrical/`: `electrical_config.gd` contains provisional ratings and scenario inputs; `electrical_network.gd` owns the two-bus tie and signed transfer capacity; `electrical_system.gd` owns equipment, load feeders, allocation, energy accounting and command validation. The station state owns the model and steps it once per elapsed whole simulation second. The MAIN power status is computed from whether requested aggregate demand is served. The live electrical overview and basic operator control pages are implemented. The overview supports selection-only pointer interaction; selecting an equipment symbol opens its control page with that device selected. The instrument uses detached readings on session notifications and page entry, including per-device switches, dynamic load bus membership, selected solar charge paths, directional tie/storage flow and separate AC generation/solar readings. Its two-bus schematic layout matches the current installed network; future topology changes must extend the layout together with the model. The right-hand register shows accessible online generation headroom per bus, not a sum of reserve capacity. A presentation-only overlay softly pulses energized buses and active equipment, and draws moving traces in the direction of nonzero reported power. Net flow on the drawn ideal-bus segments is derived from reported injections at the displayed taps, not a physical AC current measurement. Trace speed is decorative and does not encode magnitude; open or zero-flow paths have no moving traces. Static readings remain legible, and the overlay stops processing when no activity is present or the page is hidden. Motion redraws follow rendered frames, without a second redraw-rate accumulator; telemetry refresh retains full precision but invalidates static drawings only for visible changes and regenerates motion geometry only when flow/state inputs change.

- Initial scenario: GT-01 and GT-02 running/connected to A, GT-03 standby/disconnected; DG-01 stopped/disconnected on B; tie open; BAT-A AC-connected, BAT-B AC-isolated; three solar panels connected to an independent DC controller selecting BAT-A. Provisional aggregate load ports LOAD-A (100 kW) and LOAD-B (0 kW) can be transferred between buses while disconnected.
- Ratings: 60 kW per geothermal unit, 150 kW diesel, 0.8 kW peak per PV panel (three panels, 2.4 kW total; approximately 3 m² each is a provisional physical-size target), 150 kW tie; each bank 100 kWh, 25 kW input / 100 kW output, 95% conversion efficiency each direction. Initial storage A 87 kWh, B 100 kWh; diesel 2,000 L. Fuel consumption is 3 L/h running plus 0.25 L per generated kWh. Scenario solar factor 0.2 is an explicit input, not simulated Arctic weather; initial available array output is 0.48 kW, subject to charge acceptance.
- Allocation: geothermal first (equal proportional sharing of available capacity on each bus), diesel second if running/connected, then primary and released backup storage. Generator classes serve local loads before remote loads; batteries prioritize primary before backup, then local before remote demand. Tie flow is positive A→B, negative B→A, with a bounded net transfer. Solar charges the selected bank even when its AC feeder is isolated. Renewable spare AC generation charges connected banks after demand, unless connected demand in their section remains unmet. No diesel charging, battery-to-battery transfer or simultaneous charge/discharge in this policy.
- Battery terminal power is positive charging, negative discharging. AC input and direct solar input share the bank's charge limit. Efficiency affects stored energy; conversion losses are accounted for. The one-second energy/fuel availability bounds prevent crossing resource limits. The solver forecasts the next interval after initialization, each accepted command and each completed step; a detached last-interval audit records integrated generation, solar, load, storage change, losses and fuel used. Commands do not integrate energy by themselves.
- Readings expose equipment state, actual connection positions, bus energization, per-bus balance, installed/available/output AC generation, accessible generation headroom (unused online AC generation with remaining tie capacity; excludes batteries and reclaimable charging), PV availability/output/curtailment, fuel and SOC. Headroom for different buses is not additive. The station-wide AC availability is not a guarantee of accessible supply. Disconnected requested loads count as unmet.
- Shared geothermal availability and individual generator/PV health and solar input are explicit validated inputs. No automatic wear, weather, startup delay, automatic diesel start, detailed ORC machinery, voltage/frequency dynamics, protection or starter/control supply consumption yet. AC sources and battery inverters are assumed compatible and already synchronized for accepted switches; the tie is lossless. Bus energization is modeled as the presence of a connected available grid-forming source, propagated through a closed tie. No arbitrary physical rewiring or converter hardware faults yet.
- `readings()` returns detached data. Model methods validate source operation, connection commands, feeder transfer, condition inputs, charge selection, demand and scenario resource inputs. The station session exposes a restricted electrical command boundary for generator start/stop, contact open/close, isolated load-feeder transfer and solar charge routing. Accepted commands notify instruments immediately without advancing simulation time; rejected commands report a reason and leave state unchanged. Scenario health, resource and demand setters are not operator commands. Control pages show selected equipment and live telemetry; start/stop remains independent of connection state. No startup delay, protection or additional maintenance behavior is added by these controls.

Headless electrical regression: `godot --headless --path the-bunker-game --script res://tests/electrical_smoke.gd` (from repository root, after Godot import).
