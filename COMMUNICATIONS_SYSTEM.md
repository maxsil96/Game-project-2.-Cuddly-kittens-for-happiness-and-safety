# Communications system

## Status and intent

This document records the agreed foundational direction for communications at Meridian Station. It is a working design, not an immutable specification. Implemented scope is recorded below; the remaining sections describe intended behavior. The equipment inventory and mechanics below establish the direction; numerical ratings, detailed protocols, balance, instrument layouts and implementation stages remain subject to review and iteration. Follow [DESIGN_PRINCIPLES.md](DESIGN_PRINCIPLES.md), [SETTING_BRIEF.md](SETTING_BRIEF.md), [ARCHITECTURE.md](ARCHITECTURE.md), [ELECTRICAL_SYSTEM.md](ELECTRICAL_SYSTEM.md), [MFD_INTERFACE.md](MFD_INTERFACE.md) and [VISUAL_DIRECTION.md](VISUAL_DIRECTION.md).

Communications is both station infrastructure and a means of interacting with the outside world. Its purposes are to operate sophisticated equipment, diagnose and work around failures, discover external infrastructure, exchange information and progressively establish useful remote services. Connectivity should remain valuable after the initial outage is investigated. Information is an operational resource: it may be incomplete, delayed, stale, contradictory or unavailable.

Meridian normally uses terrestrial relay networks for persistent, relatively low-bandwidth communications and passing satellites for intermittent high-capacity data exchange. The opening situation is a station cut off from its normal external communications for three days. The cause remains undecided; local equipment health and end-to-end connectivity must not be conflated. The player should encounter automated relays, beacons, satellite services and other autonomous installations, not live conversations with other people in the initial design. Indirect evidence of people, vehicles and manned facilities, including historical records and expected transmissions, is appropriate. Do not establish the nature of the wider threat through this subsystem design.

## Current implementation — power foundation

The station timeline begins at T+72 hours, with the existing calendar start and zero playable elapsed time. Station state composes the communications electronics model in `simulation/communications/communications_system.gd` and registers six binary electrical consumers. The initial provisional electronics ratings are NET-01/02 2.0 kW each, SAT-01/02 0.40 kW each, HF-01 0.12 kW and VHF-01 0.08 kW. All start with power requested on FDR-01, priorities 3–8 in that listed order; the 5.0 kW nominal total replaces residual demand, leaving 95.0 kW residual. Feeder assignment and priorities remain configurable through the existing electrical distribution instrument. These are provisional electronics supply ratings, not RF output or full future terminal-mode ratings.

The model distinguishes OFF, UNPOWERED and POWERED, retains requested power intent across interruptions, and records cumulative supplied seconds and the last elapsed interval allocation. POWERED makes no claim of completed startup or usable communications. The station snapshots allocations before the electrical energy step, advances communications for that same interval and refreshes forecast supply afterwards. Accepted electrical commands update current supply immediately without elapsed-time integration. The normal external outage still represents the initial scenario condition. The auxiliary HF link and satellite tracking/heating slice are implemented below. Normal-service restoration and generalized network routing remain future work.

### Equipment operation — implemented

MAIN → COMMS opens the installed equipment register and selected-unit POST instrument. All six units begin powered and locally READY, with completed healthy POST records seeded as scenario prehistory (no simulated elapsed time or energy credited). Initial electronics demand is unchanged; external links still require player configuration. START enables demand and requests initialization, STOP withdraws demand and cancels startup. A requested start can wait for supply. Local readiness is independent of external connectivity. Each unit has an explicit AUTO/MANUAL restart setting (default AUTO); a power interruption invalidates current readiness, retains the last test record as stale and restarts the full sequence on restoration if automatic restart was enabled and operation had been requested. Manual restart requires a new START. A stopped unit never automatically starts.

Local POST advances one second per supplied interval, testing controller, memory and local interface (2 seconds each), then rack storage or radio receiver (3 seconds), or satellite modem (3 seconds) and drive controller (4 seconds). Total nominal duration is 9 seconds for racks/HF/VHF and 13 seconds for satellites. These are provisional timings and modeled binary local component checks; the drive test is electronics-only, not mechanical motion, alignment or RF verification. A critical failure stops the sequence and leaves later checks NOT RUN. A noncritical drive-controller failure permits DEGRADED local readiness. Otherwise a complete pass yields READY. The operator can request a fresh POST from READY, DEGRADED or FAULT; it temporarily removes local readiness and cannot repair the underlying condition. Component fault inputs exist for scenarios/tests, are not operator commands and are not revealed as latent health in readings. Faults introduced after a successful check are detected by a subsequent POST in this initial model; continuous runtime component monitoring remains future work.

The dedicated instrument shows the register, current local/electrical states, supply/feeder, restart policy, timed check results and command acceptance. All commands are available through MFD softkeys. Selection and presentation do not advance equipment. Operational HF presets are implemented in the first link slice below; other radio/network configuration remains deferred until there are real functions to configure.

### First HF relay link — implemented

HF-01 can establish a direct link to an automated endpoint RLY-01. The local directory contains one known relay on fictional channel A; channel B is an alternate tuning preset with no modeled emitter. The operator selects a channel and explicitly assigns NET-01 or NET-02, starts both the HF terminal and the selected rack, and requests CONNECT. Both devices must have completed local POST and be READY. Configuration is locked during acquisition and connection. DROP cancels the active task; a lost link requires another CONNECT, not automatic failover. The rack can be reassigned after loss. The radio can observe a carrier with no ready rack.

The endpoint and link state are owned by `simulation/communications/hf_link.gd`, composed by station state. Remote beacon, receiver and upstream availability are separate scenario inputs; the endpoint's service uptime advances independently of Meridian's connection (initialized at zero for this provisional scenario). The relay starts with its beacon and receiver operational but no upstream route. It is a single automated service, not a human contact, network graph or restoration of the normal external network.

The numerical link uses nominal received levels -92 dBm locally and -94 dBm at the remote receiver, separate path-loss modifiers, local noise default -108 dBm and fixed remote noise -108 dBm. Carrier detection needs at least 3 dB local SNR; two-way data requires at least 6 dB in each direction, compatible channel and an accepting endpoint. Acquisition needs three consecutive successful one-second control exchanges within a twelve-second attempt. Link supervision checks the same conditions each elapsed second. Observations are available only on a ready tuned receiver; the instrument reports detected carrier, measured signal/noise/SNR and observed handshake outcomes, not latent remote condition or hidden uplink SNR. Model path/endpoint setters are scenario/test interfaces, not operator commands. This is a deterministic numerical abstraction; no RF waveform simulation, automatic discovery or live weather model is implied.

QUERY starts one outstanding application-level status request. Count the UTF-8 bytes of the request, advance transmission at 16–96 bytes/s per direction (linear in SNR above the data threshold), wait two simulated seconds for request/response transit, and receive the byte-counted report. The endpoint generates the payload from its own state when the request arrives. Its response includes the matching request ID as acknowledgment; only a fully received response becomes the last report. Source, issue/receipt scenario times and age are exposed. Loss of local readiness interrupts the link immediately without integrating time; loss of signal or remote response interrupts it on the next elapsed observation. Incomplete exchanges never replace the last successfully received report. Reports remain historical even after disconnection. Initial radio electronics consumption remains the existing 0.12 kW across this slice; distinct TX/RX power modes, retransmission/resumption, generalized message queues and richer remote services remain open.

The COMMS register reports HF link state separately from local equipment readiness, even when another unit is selected. HF-01 selection also shows a compact live summary below POST: relay, channel, assigned rack/readiness, receiver observation, acquisition or transfer status, last verification and report age. Satellite terminals report contact and data-session state separately from local readiness; other devices show no link telemetry until modeled. The dedicated HF LINK instrument is reachable from the HF-01 equipment register selection. It shows the configured rack/radio/relay path, observed signal, acquisition and transfer progress, last report and command feedback. MAIN retains the normal-network fault and adds the verified relay link when available; the three-day normal-service outage does not end merely because RLY-01 is reachable.

### Satellite tracking and heating — implemented

Station state owns explicit shared exterior conditions in `station_environment.gd`: temperature starts at -12 °C and freezing precipitation at 0.5 (normalized intensity). Scenario code can change these inputs, not the operator. No weather forecast, weather generator or exterior weather sensor UI yet; the initial consumer is antenna ice. Solar generation and HF propagation keep their existing configurable inputs until a shared model supplies the relevant quantities.

The two independent terminals can select ORB-01 or ORB-02 from a local predicted ephemeris directory. `satellite_contacts.gd` uses fictional repeating 7200-second schedule blocks with unevenly spaced, sometimes overlapping passes; the first AOS occurs 180 and 270 seconds after playable start respectively. Each pass has an azimuth sweep and sinusoidal elevation profile above 10 degrees; this is a gameplay schedule rather than physical orbits or finalized geography. AOS/LOS and predicted angles are available even with electronics off. Endpoint beacon availability is independent of the prediction and can change through scenario inputs.

SAT CTRL selects a target and enables TRACK or HOLD. Tracking prepositions to the next AOS when outside a pass and follows predicted pointing during the pass; provisional drive limits are 6°/s azimuth and 3°/s elevation. HOLD stops motion but permits stationary reception. Tracking intent persists over power interruptions and resumes after POST when the drive is usable. A degraded drive-controller POST permits stationary RF operation, not movement. No rack is required for this local receiver/carrier task; satellite data sessions require explicit processing allocation. Existing terminal draw remains fixed at 0.4 kW in this slice, including abstracted drive operation.

Each dish has an independently registered heater (HTG-01/02, FDR-01 priorities 9/10 by default), OFF 0 kW, ANTI-ICE 1 kW, DE-ICE 3 kW. Heaters start in ANTI-ICE at 1 kW each, raising initial station demand to 102 kW; their demand is dynamic rather than a second residual deduction. Initial ice fractions and pass timings are unchanged. They operate independently of terminal startup; actual delivered power, including partial supply, melts ice. Initial ice fractions are 0.8 and 0.35; accumulation below freezing is 0.002 times precipitation intensity per second, melt is 0.002 per delivered kW per second, plus 0.001 per second above freezing. These provisional rates favor playable preparation times. At 2% accumulation the drive interlocks and remains locked until fully thawed (a small trace threshold prevents immediate chatter). RF incurs no ice attenuation through 55% ice; above that loss rises to 28 dB at full icing. Thus RF can recover while the dish remains immobilized. Heater modes are continuous demands, not thermostatically cycled in this slice. Antenna ice/position telemetry requires initialized terminal electronics; heater request/supply remains available through its independent control path.

During a predicted pass the receiver models alignment-dependent attenuation (3 dB per degree angular pointing error, capped at 45 dB) plus ice loss against nominal -76 dBm and -100 dBm noise. Carrier requires 6 dB SNR and an emitting beacon; LOCKED requires three consecutive observed seconds at >=10 dB SNR and <=2.5° pointing error. LOCKED means local carrier acquisition only, not two-way communication, registration or data delivery. Motion uses interval-start power/readiness/interlock; ice evolution uses that interval's actual heater allocation. End-of-interval observation uses resulting angle and ice, so thaw cannot retroactively permit movement. Power loss clears live receiver and antenna telemetry; no hidden remote state appears in instruments. COMMS shows both satellite contact states and selected-device heating/prediction detail. SAT CTRL provides a predicted sky plot, actual dish marker, acquisition, motion, heat and ice readings, and explicit controls. Satellite data registration and exchange are implemented in the following section.

### Satellite data sessions — implemented

SAT DATA is accessible from the selected terminal’s SAT CTRL instrument. SAT CTRL shows a compact processor–terminal–target path with real local readiness, reservation and observed contact/session status. Click the rack box or use the NET softkey (right-middle) to cycle processors while the session is inactive; click the terminal box to open SAT DATA, or the target box to select the alternate target while HOLD and session inactive. These use the same validated commands as the MFD. Unassigned targets/racks are shown explicitly. The operator assigns NET-01 or NET-02 and manually requests CONNECT when the carrier is locked. The selected processor must be ready and unreserved. Station state coordinates exclusive reservations across HF-01 and both satellite sessions; acquisition/registration and active links reserve one rack until failure, disconnect or loss. Merely assigning a rack does not reserve it. Two different racks can support parallel sessions. This is a provisional service-level allocation rule, not a finalized processing-capacity model. Rack readiness is distinct from reservation availability; local carrier reception and antenna operation do not require a rack.

The data session model (`satellite_data_session.gd`) checks the separate remote receiver and modeled uplink loss in addition to observed downlink carrier lock. Registration takes three consecutive successful seconds within an eight-second timeout. Data requires at least 12 dB SNR both ways; the provisional uplink estimate is downlink SNR minus 3 dB and an independently configurable additional loss. Remote availability and uplink loss are scenario inputs, not operator controls or observed telemetry. Session supervision uses current end-of-interval observations and interval-start powered readiness. Loss of local equipment cancels immediately; loss of carrier, remote reply or contact visibility cancels on the next observation. No bytes are credited at LOS. Recovery is manual; carrier tracking can continue independently. Existing 0.4 kW terminal and 2 kW rack electronics ratings are unchanged.

Two application services are implemented, each requested manually on a registered session. GET EPH requests a remote 24-hour CSV predicted ephemeris archive with one-second azimuth/elevation records within contact windows for both known endpoints. The actual UTF-8 payload is generated on the remote request interval and received over time; it is a prediction dataset, not invented measured history. The retained last archive includes actual contents, record/byte count, source, sequence, issue/receipt times and a first-record preview. It does not yet update the local ephemeris directory or unlock new targets. SEND DIAG captures the current detached local equipment register and scenario timestamp as JSON, transmits its actual bytes, and stores the full upload at the remote endpoint. The local last-upload record is created only after a subsequent acknowledgment interval. The endpoint retains the last accepted upload per terminal/source pair; no simulated human response is implied.

Transfer throughput is 8–32 KiB/s per direction based on the respective modeled SNR (provisional, much faster than HF). One outstanding operation per terminal; the state tracks request, transfer, acknowledgment and interruption, using the real payload length and time-based byte counts. Partial payloads are discarded on interruption; the last fully received archive and last acknowledged upload remain available. An upload received remotely immediately before link loss may be unconfirmed locally; the remote store is not rolled back. A received archive is retained even if the final acknowledgment interval is interrupted. No packet-level simulation, persistent file system, automatic retry/resumption or generalized message queue yet. SAT DATA presents session/rack state, remaining predicted window, capacity, transfer progress, last-record summaries and command acceptance. COMMS and SAT CTRL report the actual data-session state alongside local reception. The normal external service outage remains independent of auxiliary satellite sessions.

## Shared time and world conditions

Station time is a common simulation dependency, not a clock owned by communications. Distinguish:

- Station calendar time: the diegetic time used for timestamps, schedules and equipment records.
- Scenario elapsed time: time since a defined scenario reference epoch; a new game begins at T+72 hours.
- Session elapsed time: time since the playable scenario began, initially zero, not real-world time since application launch.

These are different views of one advancing simulation timeline, not independently ticking clocks. Preserve the current provisional playable start of 2026-02-12 08:00 station time unless the scenario is revised; this implies a reference epoch three days earlier. Initialize appropriate equipment conditions, remote conditions and historical records rather than replaying three days of simulation at every new game. A historical record must describe an actual scenario condition or event, not pretend to be a live observation. Future save/load must preserve scenario progression. Pause, acceleration and detailed calendar conventions remain station-wide decisions. The current one-second station stepping is an appropriate starting point.

Communications outage duration is separate from scenario time. Track actual service availability, the last successful verification and the start of an observed continuous outage. Recovering one emergency link does not necessarily restore the normal communications service. The initial three-day outage is a scenario condition, not an indefinitely increasing timer after connectivity has returned.

The external environment should have a single station-level owner, exposing shared conditions through explicit interfaces. Candidate inputs include temperature, wind, freezing precipitation, irradiance, ionospheric disturbance and other externally evolving events. Communications owns its equipment-specific response to those inputs; electrical generation, habitat and future exterior systems can consume the same relevant conditions and determine their own responses. Local weather and ionospheric disturbance need not be modeled as the same phenomenon.

Initially use explicit scenario values and controlled time-varying inputs, developing richer shared weather/environment behavior when needed. Avoid a speculative global weather engine or duplicated independent environmental states. The existing electrical solar factor is an explicit input and can later be driven by the environment. Station instruments report only available measurements and forecasts, not hidden environmental truth.

## Installed equipment

Working identifiers below are stable conceptual equipment IDs; final ratings, exact hardware and initial configuration remain to be defined.

| Equipment | Role |
| --- | --- |
| SAT-01, SAT-02 | Two independently controllable, mechanically tracking satellite terminals for high-volume intermittent data exchange. |
| HF-01 | Long-range terrestrial transceiver for distant relay stations, low-bandwidth data and signal monitoring. |
| VHF-01 | Regional transceiver for local and regional relays, beacons and compatible external equipment. |
| NET-01, NET-02 | Proposed pair of communications processing racks for decoding, routing, monitoring, transfer management and message handling. One or two racks are acceptable pending detailed equipment design; independent operation and redundancy are desirable. |
| Antenna heating | Independently powered environmental protection for exposed antenna equipment, particularly satellite dishes and their drives. |

The two satellite terminals should preferably be broadly comparable and independently configurable, supporting alternative contacts, parallel operations, preparation for upcoming passes and workarounds for failed equipment. Whether they have identical specifications or complementary capabilities is open. Simultaneous operation must respect installed equipment, processing resources and other actual dependencies.

HF and VHF are complementary, not interchangeable ranges of a universal radio. HF offers variable long-range propagation; regional VHF links are more constrained by distance, terrain and radio horizon. Terrestrial networks are intended for sustained routine communications where a compatible path is available, not guaranteed uninterrupted worldwide coverage. Satcom provides high-capacity transfer opportunities, not a permanent internet connection by default.

Processing racks provide installed services rather than an abstract global capability unlocked by their mere existence. A future service-level capacity model may let the operator allocate decoding, routing, recording, transfer and other tasks to available racks. Redundant racks can take over responsibilities when one fails, potentially with reduced capacity. Exact service ownership, automatic failover, capacity units and local functions that remain available without a rack are open decisions. Avoid low-level processor management unless it produces useful gameplay.

## Equipment operation, startup and diagnostics

Normal equipment operation is largely autonomous once the player has powered, started and configured the equipment. The player initiates startup, selects operating presets, establishes links, provisions services and intervenes when equipment or external conditions prevent normal operation. Routine tracking, monitoring, retries and regulation may be automated within an explicitly configured task. Do not require repetitive manual actions merely to keep healthy systems operating.

Separate operator command intent, delivered power, initialization progress, equipment health, enabled functions and observed connection status. A requested ON state is not proof of operation. Useful operational indications include OFF, UNPOWERED, INITIALIZING, HELD, STANDBY, OPERATING, DEGRADED and FAULT; use separate readings for overlapping conditions rather than forcing mutually compatible facts into one exclusive state.

Startup is an actual timed model process, not an animation around an instantaneous transition. A terminal might initialize its controller, perform POST, start its modem, test its drive and environmental interlocks, then become ready for configured acquisition. Separate locally available equipment startup from external acquisition and network registration: an otherwise healthy terminal must not necessarily fail POST merely because no satellite is visible or the remote service is down. Incomplete or failed checks may permit limited operation where the equipment supports it. Equipment can be held by an interlock; indicate the reason and valid recovery actions.

Diagnostic operations should establish specific facts. Examples:

| Operation | Evidence provided |
| --- | --- |
| Built-in self-test / POST | Locally testable equipment and monitored component condition |
| Local loopback | Function of the tested local processing/data path |
| Antenna drive check | Commanded versus reported movement and interlocks |
| Noise measurement | Observed receiver noise or interference |
| Beacon or carrier acquisition | Detectable external signal or synchronization |
| Remote echo / acknowledgment | Evidence of two-way communication |
| Service verification | Response from the intended remote application |

Diagnostics do not automatically repair faults or reveal their hidden causes. Their availability and results depend on actual model state and measurement capabilities. A passed local test is not proof of remote availability; an unavailable measurement is not proof of failure. The player can restart, reconfigure or isolate equipment and use alternate paths. Command acceptance must be distinct from successful completion of an operation.

Power loss may interrupt startup, tracking, reception, transfers or service availability. Electrical restoration alone does not instantly recover network links; local restart and reacquisition take time. Define the intended restart policy per equipment, including whether an already configured system resumes automatically or needs a manual restart. Avoid self-sustaining boot/load-shedding loops through consistent demand intent and appropriate equipment transitions.

## Electrical integration

Communications will be the first real consumer subsystem using the implemented electrical contract. Follow the model interfaces in [ELECTRICAL_SYSTEM.md](ELECTRICAL_SYSTEM.md). Register independently useful and independently assignable loads, such as terminal electronics, processing racks and antenna heating, using stable IDs. Split antenna drive or other loads further only when justified by their operation and installed distribution paths.

- The communications model owns operating modes, requested/minimum useful power, local equipment behavior and recovery. The electrical model owns feeder assignment, priority, connection and delivered power.
- Register consumers with explicit nominal residual replacement amounts, reducing the existing 100 kW provisional load without double counting. Additional dynamic demand above the nominal baseline is real additional demand. Final ratings and default feeder assignments are not established here.
- Use binary thresholds for equipment that cannot use partial supply and proportional or threshold-based demands where lower power has a meaningful physical or operational effect. Heating can use partial allocated power; radio behavior depends on equipment design, not an arbitrary station-wide supply percentage.
- Station state coordinates demand collection, electrical resolution, energy integration and dependent simulation advancement for the same elapsed interval. The current electrical step re-solves for the next interval; retain the allocation actually used during the elapsed interval for dependent equipment. Demand changes caused by evolution apply to the following allocation. Commands may re-solve and publish results without advancing time. No duplicate integration or UI-driven allocation.
- Use each consumer's actual delivered power, never aggregate station power status or mere bus energization. Equipment can be shed or isolated while other station functions remain operational. Keep requested intent distinct from service, and allow existing feeder and priority controls to produce meaningful workarounds.

Power ratings should be plausible for a scientific facility. Do not inflate electronics loads just to force electrical shortages; exposed heaters and abnormal supply conditions can naturally create trade-offs. Keep the existing kW/kWh abstraction; no electrical waveform or RF circuit solver is needed.

## Satellite contacts and tracking

Satellites are moving automated relay endpoints with intermittent, varying contact windows. They provide high-quality, high-bandwidth links while conditions and terminal configuration permit. During a pass the operator may upload accumulated research data, download records or establish other data services. A visible satellite is an opportunity, not a guarantee of successful communication.

Use numerical or scheduled trajectories and visibility windows; full orbital dynamics are not required. Pass timing should vary between satellites and successive contacts, remain consistent with scenario time, and supply coherent azimuth/elevation and predicted contact information where available. Prediction and actual contact can differ if data is outdated or conditions change. Do not finalize geography or satellite fleet specifications prematurely.

A terminal must have suitable delivered power, initialized electronics, compatible configuration, usable antenna condition and alignment, and an available compatible endpoint to exchange data. Automatic tracking and acquisition may run after the player selects a target and configures the task. Manual positioning or diagnostic overrides are useful where installed equipment supports them; routine manual steering should not be mandatory.

Model acquisition, synchronization, registration, data transfer, loss of contact and reacquisition as meaningful states and transitions. A missed pass or interrupted transfer may delay access to important information. Queueing, resumption and acknowledgments should reflect actual transfer results rather than a scripted success animation. Simultaneous passes can create decisions about which satellite to acquire, which dish to use and which payloads to prioritize.

## Terrestrial relays and network expansion

Represent external infrastructure as a small evolving graph of compatible endpoints and links. Nodes may include automated relay stations, weather stations, research installations, navigation beacons and satellite services. Each owns its availability, advertised services, schedules and relevant remote state. It can continue operating independently of Meridian's current connectivity. A relay can be reachable locally while its upstream connection is unavailable.

Distinguish the actual external graph, Meridian's known directory/topology, configured links and presently verified reachability. Discoverable information may come from historical records, received signals, identifiers, remote directories or routing advertisements. Known equipment is not necessarily reachable, and a discovered endpoint is not automatically a configured or usable link. One-way reception is not equivalent to a two-way session.

**Network expansion is player-directed.** Establishing one connection should reveal opportunities, not automatically grant every available remote service. The operator selects targets and compatible local equipment, configures or selects a link preset, initiates establishment and explicitly provisions the desired relay routes or services. Once configured, routine link maintenance, routing through authorized paths, retries and scheduled polling can be automated. Do not turn automatic path selection within configured infrastructure into automatic discovery, provisioning or progression.

Direct links connect Meridian to a compatible remote endpoint; indirect reachability depends on actual intermediate relays and their forwarding capabilities. Represent link direction, current availability, latency and capacity where they matter. Routing must respect the available configured graph, and loss of an intermediate link must affect dependent paths. Avoid manually configuring every protocol detail or packet hop if a meaningful service-level control suffices.

### Remote services and expanded capabilities

The network should provide concrete operational benefits for the effort spent establishing and maintaining it. Examples:

- Obtain remote weather observations and forecasts, improving preparation for storms, icing or deteriorating operating conditions.
- Subscribe to remote environmental event alerts. An installation experiencing an event before Meridian may provide advance warning if its report arrives in time.
- Query automated station status, relay directories, equipment records and historical observations to improve situational awareness.
- Exchange scientific data and retrieve useful records, instructions or other scenario-relevant data through available services.
- Later, communicate with compatible remote equipment where the station has an actual command interface and authority to do so.

The player must establish access and set up each desired service, polling task or alert subscription. After that, it is reasonable for the equipment to receive and process updates autonomously while the operator works elsewhere. The resulting benefit comes from functioning infrastructure, not a permanent unlock or an omniscient notification system.

Remote observations and forecasts must carry source and observation/issue time; distinguish reception time, forecast validity and data age where useful. A warning depends on the source detecting or predicting the event, an available communications path and successful delivery. Delay, outages, inaccurate predictions and stale information can reduce or eliminate its value. A missed warning does not prevent the event itself from occurring. The station should not receive information it has no means of obtaining.

A useful emergent example is a remote weather station reporting a developing freezing storm through a configured relay. The player can preheat a dish and arrange a data transfer before the storm arrives. If the relay is disconnected or the service was never configured, the same weather event occurs but the player may receive no advance warning. Other systems may benefit from the same forecast without owning or independently inventing it.

## Signal and data model

Use numerical abstractions and equipment constants, weighted by gameplay-relevant conditions. Do not simulate physical electromagnetic fields, individual RF waveforms, detailed atmospheric physics or every network packet. Models must still have causal, internally consistent behavior and be testable independently of instruments.

A link model may derive received strength from transmit level, antenna gains, path attenuation, environmental modifiers and alignment. Noise, compatibility and receiver limits determine usable signal quality. SNR, error rates, throughput, latency and acquisition behavior can be derived or approximated using documented equipment/propagation relationships rather than universal arbitrary success rolls. Exact equations and calibration remain implementation-design work.

A spectrum or channel monitor consumes modeled emissions and noise from the relevant receiver/environment. Signal recordings and waterfall history must be tied to what the powered, configured receiver actually observed. Seeded variability can represent propagation and measurement uncertainty without creating independent decorative telemetry.

Messages and data transfers should distinguish pending, queued, in progress, interrupted, sent, received, acknowledged, failed and expired as applicable. Transmitting is not confirmation of delivery. Account for link capacity, session availability, transfer duration, buffering and retry behavior. Store-and-forward operation and incomplete receptions are useful for the intended atmosphere. Do not simulate individual packets unless a concrete mechanic requires it.

The world owns actual external events and endpoint conditions; communications exposes observations and received reports. The operator may infer a cause from evidence, but the interface must not reveal unobserved world state. Absence of a scheduled beacon, failed queries, archived records and delayed automated telemetry can convey events without live human contact.

## Icing and environmental protection

Exposed antennas accumulate ice under relevant conditions. Heating is a genuine electrical consumer with an ongoing cost and a recovery delay if icing was allowed to accumulate. Model accumulation and thawing numerically using environmental conditions and actual heater power; detailed thermodynamics are unnecessary.

The intended staged behavior is:

| Condition | RF operation | Mechanical dish tracking |
| --- | --- | --- |
| Clear / sufficiently thawed | Nominal if otherwise healthy | Available |
| Partially frozen | Normal RF performance possible at the current usable orientation | Inhibited |
| Heavily frozen | Impaired RF performance | Inhibited |

A dish must be sufficiently thawed at its mechanical interfaces before movement is permitted. RF recovery can occur earlier. Fixed antennas have no dish-tracking interlock. A partly thawed dish may transmit or receive if its existing alignment permits, but cannot follow a moving contact while immobilized. Whether antenna surface ice and mechanical ice share one scalar condition or have distinct state is an implementation decision; represent both effects consistently. Use sensible thresholds and, where appropriate, hysteresis to prevent unstable interlock transitions. A failed drive or obstruction is distinct from ice.

Prefer a low-power anti-icing mode to prevent accumulation and a higher-power de-icing mode to restore a frozen installation, if justified by equipment design. Automatic thermostatic regulation within the selected mode is desirable. Delivered rather than requested heating power governs recovery. Under supply restrictions the operator may prioritize heating one dish, allow another to freeze or schedule preparation before a pass. Precise power, rates and thresholds remain balancing decisions.

Wind, cold, interference, ionospheric conditions and other exposure effects may later affect appropriate equipment and links. Avoid arbitrary penalties unrelated to a modeled condition.

## Degradation, redundancy and maintenance

Failure and degradation should create alternative operating configurations, not just require the player to clear an alarm. Distinguish recovery (restart, recalibrate or reconfigure), workaround (redundant equipment, alternate routes, reduced services) and physical repair.

Installed station equipment should ultimately be repairable with appropriate time and resources. Immediate repair should not always be the rational choice. The operator may need to operate with faulty or degraded systems for extended periods, prioritizing repair against other station needs. Physical maintenance is a future general station system; do not implement a communications-only repair currency, arbitrary remote repair button or requirement to leave the unified operator interface. Repairing remote installations requires a separately justified capability.

Potential failure modes include interrupted supply, controller or modem faults, degraded amplifier output, jammed drives, failed sensors, icing, interference, stale configuration, unavailable remote nodes and broken upstream routes. Distinguish actual equipment condition, detected faults, telemetry loss and observed service failures. A healthy local device can fail to establish a link. A fault can allow useful partial functionality. Use causal model behavior and controlled variability rather than independent arbitrary failure rolls for every component. Exact fault generation, wear rates, spares and maintenance procedures are deferred.

## Operator instruments

Follow the native seven-bottom/three-right MFD softkey contract and the palette, layout and input conventions in [MFD_INTERFACE.md](MFD_INTERFACE.md). Design the primary instruments for direct pointer interaction combined with contextual softkeys. All gameplay operations, meaningful readings and navigation paths must also be accessible using physical MFD buttons alone, with simpler selection or additional menus where needed. The unified interface must remain legible at the 1024 × 600 minimum target, with larger resolutions allowed to make appropriate use of additional space.

Proposed instrument roles (not fixed pages or slot assignments):

- Communications overview: installed equipment and actual logical paths, local readiness, remote link and service status, power allocation and significant exceptions. Allow direct inspection of equipment. Keep normal state readable without excessive explanatory text.
- Terminal/radio control: equipment selection, power intent, startup, presets, target selection, operating modes and real command results; expose acquisition, tracking and signal readings where supported.
- Satellite tracking: visible/predicted contacts, sky plot, actual and commanded antenna position, acquisition progress, contact time remaining and heating/interlock state.
- Signal analysis: compact spectrum and waterfall history, channel selection, monitoring, recording and observed signal quality; no fake signals or synthetic histories masquerading as measurements.
- Network and services: known and verified nodes, configured links, routing, service availability, operator setup of routes/polling/subscriptions and data freshness. Use a logical topology before requiring geographical mapping.
- Message/data terminal: timestamped records, queues, partial reception, delivery and acknowledgment state, remote reports and transfer progress.
- Diagnostics: timed startup and test registers, observed failures, last valid readings and the conditions blocking commands.

The existing MAIN station link illustration represents end-to-end status, not a localized physical fault. Derive its eventual status and outage duration from observed communications service; consider how to represent partial or emergency connectivity without claiming restoration of normal service. Preserve the station illustration asset contract. Do not add live instruments or active commands until the corresponding functionality exists.

Use [the visual reference collection](Visual%20reference%20images/) and [VISUAL_DIRECTION.md](VISUAL_DIRECTION.md). The remote-link sequence suggests useful operation logs and connection progress; ship diagnostics and deployment overview demonstrate linking selected equipment to technical illustrations and distinguishing it from the rest of the installation. Drone schematic suggests readable operational topology, command feedback and per-device telemetry traces. Colony analysis suggests compact trend comparisons, historical event logs and analytical displays linked to a selected location or system. The Alien: Isolation rewire reference reinforces industrial local controls and explicit resource constraints. Translate these principles into original station instruments, not copied screens. Distinguish selection, severity, unknown, stale, unavailable and confirmed faults by more than hue.

## Development direction and verification

Develop vertical slices with actual equipment behavior and corresponding usable controls, rather than building an entire interface of placeholders. A provisional dependency-oriented sequence is:

1. Shared timeline and minimal external condition inputs; equipment state and real electrical consumers with coherent interval ordering.
2. Startup, POST, configuration/presets and basic diagnostics for selected equipment.
3. A functioning link slice with endpoint behavior, acquisition, observable signal state and a real transfer/acknowledgment. Develop satellite passes/tracking/heating and terrestrial links incrementally; the choice of first link type is open.
4. Expand external network topology, player-directed relay/service setup, reachability and message/data handling.
5. Add remote telemetry and warning services, redundancy, processing allocation and additional environmental/fault interactions as concrete gameplay warrants.
6. Integrate evolving external events and narrative evidence; tune automation, operational effort and pressure through playtesting.

These are development directions, not a complete implementation plan or an instruction to implement all mechanics at once. Establish precise equipment specifications and acceptance criteria before each substantial implementation slice. Document shared time and environment ownership and cross-system ordering in ARCHITECTURE.md when those contracts are implemented, and update electrical and MFD documentation where actual behavior changes.

Headless verification should exercise startup and interruption, real per-consumer power dependencies, residual-load migration, one-interval accounting and recovery; configured versus actual reachability; signal and transfer results; pass acquisition and loss; icing/heating and tracking interlocks; remote-service setup, delivery, staleness and missed alerts. Test that simulation progresses without the communications instrument instantiated and that operator commands are validated by model owners. Use reproducible inputs where useful. Check the actual MFD interface and target hardware separately.

Open decisions include exact station geography and external threat, satellite fleet and pass schedules, detailed radio specifications and protocols, processing-rack capacity and failover, initial equipment conditions, service provisioning workflow, numerical balance and maintenance mechanics. Do not resolve these through implementation assumptions that materially change the agreed design. Keep the document current as decisions are made and mechanics are implemented.
