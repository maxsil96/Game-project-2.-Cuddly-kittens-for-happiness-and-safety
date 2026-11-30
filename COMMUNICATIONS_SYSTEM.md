# Communications system

## Design intent and scope

Communications is both station infrastructure and the operator's interface to the outside world. Establishing and maintaining useful services, diagnosing failures, exploiting redundancy and obtaining information should remain meaningful after the initial outage is investigated. Information is an operational resource: incomplete, delayed, stale or contradictory records can affect decisions elsewhere in the station.

Meridian normally uses persistent, relatively low-bandwidth terrestrial relays and intermittent high-capacity satellite links. The scenario begins after three days without normal external service. Its cause is undecided; successful auxiliary links do not establish normal-service recovery. Outage duration is conceptually distinct from scenario elapsed time; the current counter assumes the original outage continues because normal-service restoration is not modeled. Initial external interaction is with automated installations, not live conversations. Historical records and indirect evidence of human activity are appropriate; do not define the wider threat through communications.

Follow [DESIGN_PRINCIPLES.md](DESIGN_PRINCIPLES.md), [SETTING_BRIEF.md](SETTING_BRIEF.md), [ARCHITECTURE.md](ARCHITECTURE.md), [ELECTRICAL_SYSTEM.md](ELECTRICAL_SYSTEM.md), [ALERT_SYSTEM.md](ALERT_SYSTEM.md), [MFD_INTERFACE.md](MFD_INTERFACE.md) and [VISUAL_DIRECTION.md](VISUAL_DIRECTION.md). The sections on equipment, links, routing and current alert policy describe implemented behavior unless marked otherwise. The overview redesign is agreed working direction, not yet implemented. Numerical values are provisional balance inputs; source constants govern actual simulation.

## Installed equipment and electrical dependencies

| Equipment | Role | Supply demand per unit | Default priority |
| --- | --- | ---: | ---: |
| NET-01/02 | Two independent processing racks | 2.0 kW | 3/4 |
| SAT-01/02 | Mechanically tracking satellite terminals | 0.40 kW | 5/6 |
| HF-01 | Long-range terrestrial transceiver | 0.12 kW | 7 |
| VHF-01 | Regional transceiver; local electronics/POST only so far | 0.08 kW | 8 |
| HTG-01/02 | Independent satellite antenna heating | OFF 0 / ANTI-ICE 1 / DE-ICE 3 kW | 9/10 |

All default to FDR-01; feeder assignments and priorities are configurable through electrical distribution. Six electronics consumers replace 5 kW of the provisional 100 kW demand, leaving 95 kW residual. Heater demand is additional, not another residual deduction; initial ANTI-ICE on both brings station demand to 102 kW. Ratings describe electrical supply, not RF output; separate drive or radio-mode loads only when meaningful.

The communications models own operating intent, useful demand and equipment response. Electrical owns allocation, connectivity and priority. Use each consumer's actual delivered supply, never station-wide power status. Electronics require binary sufficient supply; heating uses partial delivered power proportionally. Electronics readings include current delivered power, cumulative supplied seconds and last elapsed-interval allocation; distinguish these from the next-interval forecast. Preserve the coherent elapsed-interval and command-refresh contract in ARCHITECTURE.md. Power ratings should be plausible rather than inflated to force shortages.

### Local equipment operation

All six electronics units start powered and READY, with healthy completed POST records seeded as scenario prehistory, not replayed operating time. External sessions are not configured automatically. Distinguish requested operation, OFF/UNPOWERED/POWERED, initialization, observed equipment condition and actual link state.

START enables demand and requests initialization; STOP withdraws demand and cancels startup. START can wait for supply. AUTO restart (default) retains requested operation through power loss and repeats POST on restoration; MANUAL requires a new START. A deliberately stopped unit never auto-starts. Loss of supply invalidates readiness and retains historical checks as stale. Electrical restoration alone does not recover a remote session.

In `simulation/communications/communications_system.gd`, POST tests controller, memory and local interface (2 s each), then rack storage or radio receiver (3 s), or satellite modem (3 s) and drive controller (4 s). Nominal totals are 9 s or 13 s respectively. Critical failures stop the sequence; unexecuted checks remain NOT RUN. A noncritical satellite drive-controller failure permits DEGRADED stationary RF operation. POST checks electronics, not mechanical alignment, movement or remote connectivity. A repeat POST from powered READY/DEGRADED/FAULT removes readiness temporarily and cannot repair the underlying fault. Continuous component monitoring is not yet implemented; scenario faults can become apparent through a fresh test.

Diagnostics establish particular facts, not omniscient causes. Future local loopback, drive checks, receiver noise/spectrum analysis and service verification should test their actual dependencies. Distinguish command acceptance from completion, and unavailable measurements from faults. Equipment should operate autonomously within explicitly configured tasks rather than require repetitive manual upkeep.

## Local links and processing

`hf_link.gd`, `satellite_system.gd` and `satellite_data_session.gd` own local link, antenna and session behavior. Shared remote endpoint conditions belong to `external_infrastructure.gd`. Scenario setters are not operator commands. All gameplay actions use the validated station/session interfaces; the UI does not own simulation.

Station state coordinates exclusive rack reservations across HF-01 and SAT-01/02. A configured assignment alone does not reserve a rack; acquisition/registration and active sessions do. The rack must be READY and free to establish a session. Two racks permit two independent sessions; loss or deliberate disconnection releases the reservation. Local reception, antenna tracking and heating do not require a rack. This is a provisional service-level allocation rule, not modeled CPU utilization. Redundant racks should eventually support reassignment of services, potentially at reduced capacity after failure; avoid low-level processor management without useful gameplay. HF and VHF are complementary: HF supports variable long-range propagation; regional VHF is constrained more by distance, terrain and radio horizon. Do not make them interchangeable presets.

### HF-01

The known direct endpoint is RLY-01 on fictional channel A; B has no modeled emitter. Select channel and NET rack, then CONNECT with local radio and rack ready. Configuration is locked during acquisition and connection. DROP cancels the task; recovery after link loss requires a new CONNECT. A carrier can be observed independently of rack availability.

The numerical RF model uses nominal received levels -92 dBm locally/-94 dBm remotely, independent path-loss modifiers and nominal -108 dBm noise. Local carrier detection requires 3 dB SNR; two-way data requires 6 dB both ways and compatible, responding equipment. Acquisition requires three consecutive successful seconds within 12 s; supervision checks each second. Only ready tuned receivers provide observations. Do not expose hidden uplink SNR or remote conditions.

The direct QUERY service permits one outstanding request and transfers actual UTF-8 request/reply bytes at 16–96 B/s per direction (SNR-dependent) with a two-second modeled transit. The endpoint generates its reply from its state when the request arrives; reports acknowledge the request ID and retain source, issue/receipt times and relay service information. The relay begins with working beacon/receiver but no upstream route; service uptime advances independently of local connection, starting at zero for this scenario. Direct status is independent of network forwarding. Loss of local readiness interrupts immediately; signal or remote-response loss interrupts on the next observation. Only complete replies replace the retained report.

### Satellite tracking, contacts and heating

`satellite_contacts.gd` supplies local predictions for ORB-01/02 using fictional 7200 s repeating schedules with uneven, sometimes overlapping passes. First AOS is 180/270 s after playable start; azimuth sweeps and elevation profiles above 10° are coherent with these windows. Predictions exist without powered electronics and do not guarantee actual beacon reception. This is a gameplay schedule, not finalized geography or orbital dynamics. Comparable independent dishes enable parallel operations, advance preparation and workarounds; identical versus complementary final specifications remain open. Overlapping passes should create meaningful choices of target, rack and transfer priority.

Each terminal selects a target and TRACK/HOLD. Automatic tracking prepositions for the next pass and follows the predicted trajectory at nominal drive limits 6°/s azimuth and 3°/s elevation. HOLD permits stationary reception. Tracking intent survives interrupted power and resumes after successful local restart if the drive is usable. Target changes are constrained by tracking and active session state. Distinguish prediction, actual pointing, carrier acquisition and data registration.

Station-owned `station_environment.gd` supplies temperature (initially -12 °C) and normalized freezing precipitation (0.5). Antenna icing is its current consumer; solar and HF propagation retain separate explicit inputs until shared conditions are developed. No dynamic weather generator, forecast or exterior sensor UI exists. Future shared inputs (wind, irradiance, ionospheric disturbance as relevant) should drive actual subsystem responses; local weather and ionospheric conditions need not be the same phenomenon. Avoid duplicate environmental truth or a global weather engine. Instruments expose available measurements and forecasts, not hidden conditions.

| Heating / ice parameter | Current provisional value |
| --- | --- |
| Initial SAT-01/02 ice fraction | 0.80 / 0.35 |
| Accumulation at or below freezing | 0.002 × precipitation intensity per second |
| Melt | 0.002 per delivered kW per second; additional 0.001 per second above freezing |
| Mechanical interlock | Engage at 2% ice; release at effectively zero |
| RF ice loss | None through 55%, rising to 28 dB at full ice |

Heater modes are continuous requests, independent of terminal electronics; actual delivered power governs recovery. RF can recover before mechanical movement is permitted. A failed drive is distinct from ice. Motion uses interval-start readiness and interlock; ice evolves from actual interval heater supply; end-of-interval observation reflects resulting position and ice. No retroactive movement from thawing. Ice/position telemetry requires initialized electronics; independent heater demand and delivery remain visible. Heater preparation creates a real power/time trade-off: prioritize one dish or risk missing a pass. Thermostatic regulation and further exposure effects are future options.

During predicted visibility, alignment attenuation is 3 dB/degree of modeled angular error (cap 45 dB), plus ice loss, against nominal -76 dBm signal and -100 dBm noise. Carrier requires 6 dB SNR and emitting beacon; LOCKED requires three consecutive seconds at >=10 dB SNR and <=2.5° pointing error. LOCKED is not a registered two-way session. Loss of supply removes live receiver/antenna telemetry.

### Satellite sessions and data

A selected compatible rack and locked carrier permit CONNECT. Registration requires three consecutive successful seconds within 8 s, with both directions >=12 dB SNR; provisional uplink estimate is downlink SNR minus 3 dB and additional modeled loss. The actual remote receiver must respond. DROP or loss of local readiness interrupts immediately; contact/carrier/remote reply loss interrupts on the next observation. No delivery at LOS. Recovery is manual; tracking can continue. Capacity is 8–32 KiB/s per direction, based on modeled SNR.

One native application exchange per terminal:
- GET EPH downloads an actual 24-hour predicted ephemeris CSV (one-second azimuth/elevation samples within both known orbital contact windows). Retain contents, byte/record counts, source, sequence and timestamps. It does not yet update local predictions or unlock targets.
- SEND DIAG captures actual detached local equipment readings and scenario time as JSON and sends their bytes. Remote storage retains the last accepted upload per endpoint/terminal pair; local last-upload confirmation requires acknowledgment.

Transfers account for actual payload sizes, request, transfer, acknowledgment and interruption. Partial payloads are discarded; fully received archives survive loss before final acknowledgment. A remotely accepted upload can remain unconfirmed locally; do not roll it back. No persistent file system, resumable transfer or automatic native retry yet.

## External network and observations

The implemented topology is a small expandable graph with data-driven definitions and stable node/edge IDs. Keep definitions distinct from mutable conditions; future nodes must not require rewriting routing or hand-redrawing the map. `external_infrastructure.gd` owns actual remote node/edge conditions, functioning dish counts, beacon/receiver availability, forwarding, relay uptime and received uploads. `network_router.gd` owns Meridian's detached known directory, authorizations, preferred uplinks, path evidence and routed exchanges. Keep actual world state, known directory, observations and justified inference separate. Additional undiscovered nodes must not appear in instruments before discovery.

Remote installations need economical abstractions (availability, capabilities, functioning compatible dish count, forwarding and service state), not full copies of Meridian's electrical, mechanical or maintenance simulation.

### Initial topology

Known nodes: RLY-01 long-range relay, RLY-02 regional relay, RLY-03 remote relay, WX-01 weather observatory, ORB-01/02 satellite relays. RLY-03 and WX-01 each have one installed and initially functioning satellite terminal; WX-01 is an endpoint, not a forwarding node. The initial known edges are bidirectional and unauthorized:

| Edge | Endpoints | Nominal B/s | First remote window (playable seconds) |
| --- | --- | ---: | --- |
| T01 | RLY-01 – RLY-02 | 80 | Persistent; initially physically down |
| T02 | RLY-02 – RLY-03 | 128 | Persistent |
| T03 | RLY-02 – WX-01 | 256 | Persistent |
| S01 | ORB-01 – WX-01 | 16384 | 230–355 |
| S02 | ORB-02 – RLY-03 | 16384 | 315–505 |

Each remote edge and local uplink adds 1 s nominal one-way latency. Remote windows repeat on the shared 7200 s cycle. Satellite forwarding requires overlapping local and remote coverage, a registered local session and at least one functioning compatible remote dish. Intermediate nodes must support forwarding; the final destination need not. Local sessions can outlast remote LOS. No asynchronous forwarding is assumed. Definitions and later windows are in source; geography and balance remain provisional.

### Routing and evidence

The operator establishes local sessions, explicitly authorizes/revokes known connections and can prefer an uplink. Once authorized, route selection, verification and retries are automatic; manual verification is also available. No automatic authorization, discovery or service provisioning. Candidate ranking uses preference, current verification, estimated completion time, remaining window, full nominal capacity and a stable tie-break. Estimates use request length and nominal reply sizes, not hidden remote payloads. Path throughput is constrained by the slowest link and latency accumulates. Status queries require a verified path. Predictions and ranking must never consume hidden availability.

Evidence is per complete path (uplink, nodes, edges). A failed alternative does not invalidate another working path. Locally observable loss of a dependency interrupts affected exchanges and invalidates evidence; reconnection or reauthorization requires fresh verification. Destination reachability derives from valid verified alternatives. Missing replies and expiry do not establish a remote fault cause: a silent endpoint may still be operating normally.

Automatic verification targets 15 s per path, prioritizes due evidence nearing its 45 s expiry, then older attempts; unsuccessful paths have a 15 s retry cooldown. Avoid occupied uplinks and windows too short for estimated exchanges. Congestion can age evidence to STALE, not fabricate NO REPLY. One routed exchange per local uplink, distinct paths to the same destination can run independently, one status query per destination. Queued manual requests take scheduling priority. Native transfers take priority on their own uplink (including their final interval); a rotating service order shares each remote edge's bidirectional byte budget per second. No packet simulation or guaranteed QoS. Simple path enumeration is sufficient for this graph; profile before substantial expansion.

Routed exchanges send actual request bytes, model round-trip transit, and receive acknowledgment or actual UTF-8 remote status. Hidden remote failure does not stop local transmission counters or reveal the failed hop. Elapsed time, transit and reply waiting are separate; transit proceeds despite local contention. Twelve eligible receive seconds without response progress after transit produce NO REPLY; progress resets the timeout. A locally known dependency loss produces INTERRUPTED; queued work that cannot fit its window can expire. Do not expose pending remote payloads or private loss flags.

### Independent information records

| Record | Meaning |
| --- | --- |
| Directory | Known installation, installed capabilities, potential connections and predictions |
| Connectivity | Configured authorization/preference, per-path evidence, derived reachability |
| Equipment observation | Actual received status report, source, sequence, issue/receipt time, reported functioning dishes and forwarding |
| Service | Explicit configuration and validity of received data; currently on-demand STATUS only for routed services (native HF/satellite exchanges above) |

KNOWN, PREDICTED, REACHABLE, NO ROUTE, NO REPLY, STALE and reported FAULT are different aspects of knowledge, not a universal exclusive enum. A received report persists independently of route loss. Current STATUS report freshness is provisionally 300 s from issue time; successful probes do not refresh it. Future services own their respective validity and interpretation. No fictitious weather subscriptions or forecasts.

## Station-wide alerts

Follow ALERT_SYSTEM.md for framework, severity and lifecycle. Current communications conditions are observed local POST failures (caution with stable ID per failed check) and observed satellite ice interlocks (caution per terminal, using initialized RF telemetry and interlock hysteresis). A current PASS clears its corresponding failure; power loss, repeat POST or an aborted later check retains the previous unresolved observation as stale. Ice interlocks clear only upon confirmed release; lost telemetry retains stale evidence. Normal external outage is a separate station-owned advisory. Auxiliary connections do not clear it.

Routine contact gaps, unauthorized/unreachable destinations, ordinary failed probes, deliberate shutdown and initialization are not global alerts. Query failure belongs in command feedback. Future loss of important subscribed services may warrant a service-specific alert; received environmental warnings belong to their consuming service, not routing. Loss of the carrying link does not by itself clear a received warning. No new global network conditions are approved for implementation at this stage.

## Operator instruments

### Current interface and scope of redesign

MAIN → COMMS opens the graphical operations overview; the former equipment register is retained as EQUIP for full POST and restart policy. HF LINK provides channel/rack configuration, connection, signal/acquisition and direct status; SAT CTRL provides sky plot, target/tracking, heaters and rack assignment; SAT DATA provides sessions, native transfer commands and received records. NETWORK is a separate functional topology instrument. COMMS is undergoing its first graphical implementation; NETWORK remains a functional graphical placeholder. Preserve their simulation capabilities while replacing presentation; MFD_INTERFACE.md records current navigation and control contracts.

### COMMS overview — agreed working redesign direction (next milestone)

Use the electrical overview as an interaction and shared-header reference, not as a mandatory schematic layout. The owner wants one graphical operations page handling most routine subsystem functions, with deeper instruments offering more detailed controls and telemetry. Four antenna illustrations dominate the upper workspace, with NET-01 and NET-02 directly below SAT-01 and SAT-02 respectively, leaving the lower-right workspace for a wider information register. Their visual placement does not imply fixed assignments. Avoid six oversized repetitive cards. Let equipment drawings, annotations, controls and connection paths establish hierarchy.

Proposed composition, approved in direction; proportions and precise control placement remain flexible:

- Top strip: instrument identification at left, compact titleless communications diagnostic cells and right-aligned operational information (predicted upcoming AOS/LOS, established sessions and active exchanges; exact presentation remains iterative). Retain local communications delivered/requested supply. Do not hardwire the header to two known orbital targets: the current satellite directory is provisional and may expand through later discovery and received orbital data. Match the electrical header's height, alignment, typography and framing conventions, not its electrical assessment logic; see MFD_INTERFACE.md. Keep the shared alert bar and shell unchanged.
- Antenna field: SAT-01/02, HF-01 and VHF-01 as distinct technical illustrations. Put OFF/ANTI-ICE/DE-ICE controls above each satellite dish; place other useful equipment-specific controls above/below their illustrations. Display local readiness, target/channel, interlock, tracking, carrier/session or relevant signal status without implying unimplemented VHF functionality. Expose requested versus delivered power where operationally significant, especially when heater delivery is restricted.
- Processing area: NET-01/02 drawings with readiness and actual reservation ownership, nearby power/inspection controls and logical connections to assigned terminals. Distinguish configured assignment (dashed or thin), active reservation (solid/highlighted), and actual transfer (motion driven by real bytes). Assignment is not a physical cable. Local RF reception without an assigned rack remains possible.
- Bottom-right information register: contextual equipment detail, active transfer progress, path/readiness information and command feedback. Exact contents and priority among concurrent activities remain to be settled; use compact, predictable space.
- Preserve graphical selection independently of equipment condition. An ordinary click on equipment selects it; explicit controls operate it. Use an explicit ASSIGN command followed by rack selection; right-click or the native CANCEL key discards the preview without a command. Never silently break an active reservation.

Working annunciator axes: EQUIPMENT (observed local health/readiness), LINK (observed operational link condition), PROCESSING (rack readiness/reservation availability). Establish compact placeholder cells and only rudimentary assessments supported by current readings; mark unimplemented assessments explicitly. A comprehensive communications diagnostic system, analogous to electrical diagnostics, is deferred until its criteria and inspection needs are developed. Keep normal idle states, deliberate shutdown and predicted contact gaps distinct from abnormal conditions. No invented CPU percentage or aggregate health score. Prefer communications-owned read-only assessments rather than diagnostic logic in drawing code. These annunciators summarize subsystem observations, not duplicate the global alert strip; apply the alert policy above separately. Clickable diagnostic access is desirable; agree semantics and destination before implementing.

Routine operations should be available from COMMS without mandatory navigation through detail instruments: start/stop, rack assignment, satellite target, TRACK/HOLD and heater modes, HF channel, connect/drop, transfer progress and convenient HF query/satellite transfer actions. Full POST results and restart policy, detailed signal/sky plots, transfer records and eventual maintenance can reside in deeper inspection instruments. Keep POST and restart policy in a deeper COMMS equipment menu; exact hierarchy and which controls fit directly remain implementation-design decisions. Retain HF LINK, SAT CTRL, SAT DATA and NETWORK functionality and hierarchical BACK unless an agreed replacement covers it.

Pointer-first interaction is authoritative under DESIGN_PRINCIPLES.md. Provide all meaningful readings, operations and navigation through the pointer interface, including on-screen softkeys. Retain useful native PREV/NEXT and contextual controls, including the existing MORE banks during instrument refinement, but do not require complete MFD-only operation or add duplicate controls solely for it. Do not constrain composition to seven bottom slots or invent features to fill slots. Hover must not be the only way to obtain meaningful readings. All input paths use existing session commands. Keep selection, command acceptance and completion distinct; validate availability from current state. Respect the permanent alert strip and right rail; apply the acceptance criteria below.

### Artwork and live overlays

The four installed replaceable monochrome SVGs are the authoritative source of semantic geometry; see the [communications asset contract](VISUAL_DIRECTION.md#communications-equipment-assets--proposed-v1-integration-contract). The game applies palette tint, annotations and effects. Use the existing asset transforms consistently for artwork, overlays and pointer hit regions; do not hardcode asset-specific coordinates. Shared dish/rack assets do not share equipment state.

#### Live indications — current iteration

Build on the implemented graphical COMMS overview. Preserve its composition, existing commands, independent heater controls, direct selection/inspection, shared navigation and station alerts. Refine effects iteratively at 1024 × 600; exact glyphs, density, colors, durations and placement are implementation choices subject to visual review. Use geometry, line patterns and explicit state text as well as palette.

- Equipment: distinguish intentional OFF, UNPOWERED, NEED START, INITIALIZING, READY, DEGRADED and FAULT using linework intensity and small state marks, not full-equipment flashing. Show actual initialization/POST progression from existing local readings; never invent per-module activity. Localize confirmed reported faults only where the metadata and observed check support that localization; otherwise use an equipment-level indication. Stale reported failure must be distinct from a current observation. Selection remains independent of equipment condition; steady ready/idle equipment does not imply activity.
- Mechanical/ice: use the dish ice_region for an illustrative hatch/stipple whose density or intensity reflects the observed scalar ice fraction, visible from 5% observed coverage; it is not a spatial sensor map. Hide coverage when telemetry is null. Use the actual motion state and ice_interlock (not a threshold recomputed in UI; interlock has hysteresis). Distinguish HOLD, PREPOSITION/SLEW, TRACK, ICE LOCK, DRIVE FAULT and NO CONTROL; small drive-local motion indications are symbolic, not an articulated simulation. Use drive_region for observed interlock/drive fault marks; reuse station-owned stale interlock evidence where useful rather than reveal hidden ice or infer recovery. Heater requested/delivered power and mode stay visible independently of RF electronics; do not imply heat delivery from mode alone.
- RF: observed carrier reception may be present without a rack or verified session. Distinguish no measurement, observed no carrier, observed carrier/lock, registration/acquisition and established session. Use rf_origin/rf_axis for directional satellite graphics; fixed art represents symbolic direction, not measured azimuth/elevation. Use the HF origin and optional rf_region for compact non-directional indication. Overlay TX/RX traffic only from recorded actual local byte activity, separately from reception/lock. Abstract registration, handshake, supervision and acknowledgment steps without byte accounting may display their real state/progress but must not fabricate traffic. VHF remains local electronics only until a receiver/link model exists.
- Logical paths: configured assignment is a thin/dashed connection from terminal data_port to rack data_port; active acquiring/registering or linked reservation is solid/highlighted. Idle, waiting, propagation and contention without actual bytes do not show moving data. TX pulses travel rack to antenna; RX pulses antenna to rack. Make direction legible without relying on color, avoid drawing through control panels, and keep visual distinction between logical path and RF graphic. The rack itself may show small activity marks only from associated observed data movement; no invented CPU utilization. Show assignment and reservations separately, including a configured rack that is unavailable or reserved by another terminal.

#### Transfer observation boundary

Existing native counters report transaction progress, while available rate is capacity rather than actual throughput. Routed pending transactions can disappear on completion or reset counters when changing phase. Do not reconstruct current interval traffic from UI polling of these counters.

Record actual local TX/RX byte increments in HF native transfer, satellite native transfer and router TX/RX service branches, before any phase transition, reset or completion removes their evidence. Include final short chunks and local TX even when remote delivery ultimately fails; RX only where the simulation actually processes received bytes. Do not count abstract waiting/handshake/ACK steps or multiply bytes across remote hops. Router edge_bytes_last_interval is not directional local uplink evidence. Preserve all existing budgets, priorities, phase timing, local contention rules and remote outcomes; this is observation-only instrumentation, not new protocol or capacity mechanics.

At each completed one-second station interval, expose a detached, bounded snapshot keyed by uplink with interval-end scenario timestamp, actual rack identity associated with that interval, native TX/RX bytes and routed TX/RX bytes (nonnegative integers, zero when absent). Record the identity used when bytes moved, not a later reassignment. Zero-time command refresh must not advance, clear or replay the interval. Initialize with no traffic; reset interval counters at the next actual simulation step. Station composition combines the owning models' observations, without transferring simulation decisions to UI. If advance() processes several seconds, the live snapshot is the latest completed interval only, not a historical queue. It is an activity sample, not a durable traffic ledger. Preserve native priority even in the final native transfer interval; do not allow routed traffic to consume newly freed capacity in that same interval contrary to existing rules.

The overview consumes the snapshot using the existing readings refresh boundary. Trigger transient effects at most once per fresh interval, only for paths/units whose present identity and local capability still match the observation; never continue showing a terminated or reassigned path as active. On entry/resume establish the current interval baseline without replaying old samples. Bound pulse count, lifetime and draw work; intensity or count can use coarse byte bands rather than literal byte particles. No animation for zero-byte intervals, paused/hidden instruments, or repeated zero-time refreshes; expire residual traces promptly when activity stops. Use one presentation clock and cached paths/regions, redraw while needed only. Exact visual cadence is provisional and independent of simulation time advancement.

#### Acceptance for the live-indications iteration

- Simulation tests: idle/no bytes, HF and both satellite native directions, routed TX and successful RX (including a transaction completing within one tick), failed remote delivery with local TX but no invented RX, waiting/contention, final native interval precedence, power loss/LOS/disconnect, independent terminals and rack identity, multiple stepped seconds, and zero-time refresh stability. Existing service outcomes and alert semantics must remain unchanged.
- Interface tests: correct path direction and selection, current vs stale/no telemetry, real POST/drive/ice states, VHF without fictional activity, bounded effects and no replay on navigation or repeated refresh. Test direct pointer commands and cancellation in default SYS mode, retained CTX shortcuts, and preserve shared workspace ownership.
- Local rendered verification: all palettes, 1024 × 600, configured/active/idle paths and concurrent transfers, overlays aligned to supplied art, no obscured controls or misleading activity. Verify low-end performance on target hardware before claiming it.

The first implementation uses five cached hatch bands, up to three path chevrons per direction and a provisional 0.82-second effect lifetime. Rendered readability and actual target performance remain to be verified. Further pointer refinement (data-port assignment gestures, direct EQUIP/HF inspection and information register expansion) can follow organically under the revised pointer-first policy. Preserve existing access until equivalent direct interaction is available; no standalone MFD migration. Comprehensive communications diagnostics, NETWORK redesign, new RF/remote services and articulated graphics remain outside this iteration.

### NETWORK — functional placeholder, later graphical pass

Retain the routed network and existing map functionality while COMMS is redesigned. The agreed visual direction for a later pass is a not-to-scale oblique ground schematic with modest Meridian illustration (reuse the exact MAIN production SVG), compact remote glyphs, and smaller upper-right orbital region with AOS/LOS and actual session indications. Show known potential connections, authorized edges, verified and interrupted routes; selected-item register exposes evidence, preference, predicted window, report/service status. Future detailed node/service inspection may open from the map. Distinguish glyph type, observed status and selection by geometry, labels and line patterns as well as palette. RWR-inspired geometric economy, not military semantics. Support direct pointer selection/inspection and useful contextual MFD shortcuts; future zoom/pan/focus as the graph grows. Final symbols and layout are not approved. Do not conflate local equipment overview with external topology or imply precise geography.

MAIN's normal-link illustration represents end-to-end service, not a localized physical fault. Eventually derive its outage counter from observed normal-service history. Use shared reference artwork and visual standards rather than duplicating the reference descriptions here.

## Remaining development

**Current: COMMS live indications and transfer visualization**, described above, building on the implemented graphical overview. Refine direct interaction and the information register in subsequent passes. NETWORK graphical refinement and new remote services belong to separate subsequent PRs.

**Remote services:** weather observations, forecasts and environmental alert subscriptions are the first planned substantial services. Establish access and explicitly configure polling/subscriptions, then receive and process updates autonomously when paths permit. Source, observation/issue time, reception time and validity matter independently of connectivity. A storm warning can enable preparation (e.g. heat dishes before freezing conditions); the storm occurs whether or not the report is received. Delay, missed messages, inaccurate forecasts and stale data should have meaningful consequences. Other subsystems consume the same evidence rather than inventing their own. Later consider remote records/directories, scientific exchange, discovery through signals and records, and compatible remote controls only with established authority/capability.

**Further equipment/environment:** regional VHF links, receiver monitoring/recording and spectrum/waterfall history based on powered, configured receiver observations; shared environmental inputs, richer equipment faults, processing capacity/failover, queueing/resumption and eventual asynchronous forwarding. Use causal numerical models: transmit levels, antenna characteristics, path loss, noise, alignment and receiver limits should inform acquisition, SNR, errors and throughput rather than arbitrary success/failure rolls. Seeded variability may represent propagation and measurement uncertainty, not decorative telemetry. No physical waveforms, detailed atmospheric physics or individual packet simulation without a concrete mechanic. Remote endpoints evolve independently of local connectivity. Manual positioning/diagnostic overrides are optional future capabilities; routine manual steering is not required. Do not introduce active controls without modeled functions.

**Maintenance and narrative:** distinguish recovery (restart/reconfigure), workaround (redundancy/reduced service), and physical repair (future shared station system with time/resources). No special repair currency, arbitrary remote repair or leaving the unified interface. Degradation should allow partial operation and consequential prioritization. Immediate repair should not always be rational; prolonged operation with faulty equipment may be preferable to spending scarce time/resources. Potential faults include controller/modem failure, degraded amplifier, jammed drive, sensor failure, interference and stale configuration; distinguish observed faults from hidden causes. Develop external events and indirect evidence without prematurely defining the threat; tune operating effort and pressure through playtesting.

Open decisions include precise geography, satellite/radio specifications and balance, diagnostic/maintenance mechanics, rack capacity/failover, future service provisioning and normal-service restoration. Time, pause, persistence and cross-system ownership are governed by ARCHITECTURE.md. Establish acceptance criteria before each major slice; do not resolve material open decisions through implementation assumptions or introduce a speculative universal equipment framework.

## Verification

Maintain simulation-first tests for real allocation and startup/interruption, POST and stale observation lifecycle, pass/icing/tracking behavior, rack contention, acquisition and actual transfer/acknowledgment. Exercise authorized-only routes, overlapping/non-overlapping windows, zero remote dishes, multi-hop and shared capacity, concurrent uplinks, alternate-route failure, local contention versus timeout, evidence and independent report freshness, interruption and retained records. Hidden conditions must not leak into observations or presentation. Future services need delivery, validity and missed-warning tests. Simulation progresses independently of instantiated pages.

### COMMS redesign acceptance criteria

- All existing commands and meaningful readings remain available through the pointer interface; existing useful physical controls are retained, with shared navigation and contextual assignments governed by MFD_INTERFACE.md. Routine HF connection and satellite preparation/session operations are possible without mandatory detail-page navigation; preserve deeper inspection and NETWORK access.
- Test actual hit regions, selection persistence, validated assignments, CANCEL/BACK, command feedback and coherent immediate refresh. Disabled/inapplicable controls must not bypass model validation.
- Verify that graphical states distinguish assignment, reservation, actual transfer, predicted visibility, carrier lock, session readiness and observed faults; heater delivery restrictions and missing/stale observations remain legible. No fabricated telemetry or new global alert conditions.
- Check the header, artwork, controls, bottom-right register and permanent alert strip at 1024 × 600, all supported palettes and larger target resolutions, including concurrent transfers and long reports. Preserve global alert access and selection across navigation.
- Run station/interface regression suites and inspect actual rendering. Distinguish desktop acceptance from cyberdeck hardware testing; coordinate any provisional assets and metadata with the asset workshop rather than treating examples as finalized requirements.
