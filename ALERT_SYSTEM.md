# Station-wide alert system

## Purpose and scope

The station alerts draw the operator's attention to currently warranted abnormal conditions across systems, regardless of which instrument is open. They are diegetic station instrumentation, not transient notifications, a chronological event log, or a general diagnostic program.

The compact MFD layout, shared alert framework, persistent alert bar and active register are implemented. Station and interface smoke suites cover the integration with electrical diagnostics, communications POST, antenna observations and normal external communications status. Further conditions and balancing remain the responsibility of their respective domains.

## Ownership and boundaries

- Subsystems assess their own observable conditions, decide whether an alert is warranted, determine its severity and text, and define thresholds, hysteresis, observation quality and recovery criteria. Each may reuse its local diagnostic assessments rather than duplicate equipment logic.
- The station composition owns the framework and explicitly registers source collectors. The framework manages source-scoped identity, active records, timestamps, reconciliation and ordering. It imports no subsystem models, diagnoses nothing, changes no equipment state and does not advance time.
- The presentation layer consumes detached alert readings. The navigation controller resolves logical inspection destinations; the alert framework neither opens pages nor executes equipment commands.
- Electrical diagnostics, the SERVICE/CONDITION/RESILIENCE annunciator, current electrical findings and electrical event history remain electrical-only. Reuse their assessments for electrical alert policy without equating local diagnostic severity with station-wide alert severity. Do not turn the event history into an active-alert queue.

A future master diagnostic instrument could assess observed cross-system relationships and report conditions as its own source. Neither a master diagnostic system nor a shared diagnostic framework is required for local alerts.

## Severity and condition policy

| Severity | Operational meaning | Alert presentation |
| --- | --- | --- |
| WARNING | Immediate or impending loss of important functionality; urgent attention warranted. | Red, triangle |
| CAUTION | Abnormal condition, degraded capability or reduced operational margin requiring attention. | Amber, square |
| ADVISORY | Noteworthy abnormal condition without immediate serious consequences. | Muted blue/neutral, circle |

Severity represents operational significance, not simply component fault status. A redundant generator failure need not be a warning; actual loss of essential supply may be. The shared framework defines the three severity categories, but never assigns a severity to a specific condition. No active alert is needed for normal states.

Use persistence and hysteresis where appropriate to avoid chattering. Do not alert solely because a unit is intentionally stopped, a backup is isolated, solar input is absent at night, equipment is undergoing normal startup, an orbital contact ends as predicted, an unimplemented system has no telemetry, or an ordinary operator command succeeds or fails. A deliberate configuration can still have consequences that warrant alerts. Avoid flooding the global bar with redundant symptoms of the same problem; retain useful detailed findings in local diagnostics. No generic cross-system suppression or causal inference is implemented.

## Producer contract (implemented)

`simulation/station_alerts.gd` exposes `Severity.ADVISORY`, `CAUTION`, `WARNING` in increasing order, and `Observation.CONFIRMED` and `STALE`. Station state owns one instance per session.

Register an explicit read-only collector in station composition with `register_alert_source(source, collector)`. Source names are stable nonempty trimmed strings without slashes. The owning domain records evidence and updates hysteresis during its observation step. The collector returns detached current conditions without changing evidence or policy state. Registration reconciles once at a coherent boundary. Subsequent whole-second and accepted-command updates reconcile after observation and before the session emits `readings_changed`. UI reads and fractional frames do not sample evidence.

A representative producer record (illustrative formatting):

```gdscript
{
    "id": "BAT-A/RESERVE",
    "severity": Alerts.Severity.CAUTION,
    "caption": "BAT-A USABLE RESERVE LOW",
    "description": "Usable reserve below operational threshold.",
    "equipment_id": "BAT-A",
    "destination": {
        "system": "electrical",
        "instrument": "storage",
        "equipment": "BAT-A"
    },
    "observation": Alerts.Observation.CONFIRMED
}
```

Required fields: stable source-local nonempty trimmed string `id`, integer severity from the shared enum, nonempty string caption and description. Optional: string equipment ID, logical destination dictionary (nonempty system and instrument strings, optional equipment string; empty dictionary means no inspection route), and observation (confirmed by default). Use the same ID when a condition changes severity or wording. IDs must be unique within a source, not across sources. Keep captions concise and descriptions meaningful without relying on hover.

### Reconciliation and observation

The framework's `replace_source_conditions(source, conditions, scenario_seconds)` atomically replaces that source's active set:

- A new ID raises an alert; a retained ID updates it without duplication. Omission clears the corresponding alert; an empty collection clears only that source. No submission does not clear any records.
- Invalid batches, including duplicate IDs, unsupported severity or observation, malformed fields and older timestamps, are rejected without changing any records or timestamps. Same-time submissions are allowed because accepted commands need not advance time.
- Loss of telemetry is not proof of recovery. The source must explicitly retain an unresolved previously observed condition with STALE observation until evidence supports clearing or confirming it again. A stale record uses the same complete record schema; the framework preserves its prior confirmed details, severity and timestamps, and rejects stale records for previously unknown IDs. It does not discover hidden faults or infer which observations became stale.

Only observable conditions should be submitted. Use available equipment readings (including confirmed POST findings), not latent scenario health or unavailable sensor values. A verified auxiliary communications link does not imply restoration of normal external service.

When a powered interval produces a POST failure, station state reconciles that evidence at the interval-end timestamp before refreshing supply for the next interval. The regular boundary reconciliation then applies the resulting availability. If supply is lost, a new failure is published as stale with the time of the completed check. A completed passing check clears its prior failure. The session emits only the reconciled result after the refresh.

### Readings and lifecycle

`readings()` returns detached records including `source`, local `id`, globally unique `key` (source/id), equipment, severity, caption, description, destination and observation quality. All timestamps are station scenario seconds: `raised_at` (first detection in this lifecycle), `severity_changed_at` (initial detection or last severity transition), and `last_confirmed_at` (last confirmed submission). Initial detection does not invent earlier history.

Order by severity descending, first detection ascending, then key ascending. Description or measurement changes do not reorder equal-severity conditions. Resolved conditions that recur start a new lifecycle. Neither acknowledgement (future) nor passage of time clears an active condition.

## Operator instruments

The global alert bar occupies the reserved strip of the shared MFD shell; see [MFD_INTERFACE.md](MFD_INTERFACE.md) for physical layout. It is persistent across station instruments, displays static severity-ordered text, adds and removes alerts dynamically, and never scrolls, rotates messages automatically, or shifts the workspace. Combine severity color with geometric symbols; use dedicated palette roles with sufficient contrast in all four palettes. Indicate stale observations distinctly. Fit whole captions within available space at readable sizes; use an explicit overflow count rather than hiding conditions without indication or shrinking type to illegibility. The empty state must describe the active alert collection without claiming unobserved equipment is healthy.

The full active alert register exposes all conditions, severity, origin, detection time, descriptions and observation quality. Selection follows stable identity where possible as the list updates. Pointer selection, inspection and overflow access are primary interactions; clicking a visible alert selects it and opens a valid inspection destination, otherwise opens its record. The ALERTS link opens the register. Subsystem mode provides ALERTS globally on bottom slot 4 (F18/F4); contextual mode retains opening the register from MAIN, sequential selection/paging, detail scrolling and BACK. See MFD_INTERFACE.md for shared navigation and workspace behavior. Inspection opens the corresponding existing equipment instrument when a valid destination exists; no command or fabricated destination is implied. Current destination instrument names are electrical: overview, diagnostics, geo, diesel, storage, solar, switchgear, distribution, auxiliary, power_management; communications: overview, equipment, hf_link, satellite, satellite_data; station: overview. Equipment-specific destinations must identify an installed compatible target; station/electrical overview and diagnostics take no equipment ID. New instruments extend the controller's route resolver, not the alert framework. BACK from an inspected instrument follows its fixed parent; BACK from ALERTS always opens MAIN. Shortcuts do not create return history. Explicitly reopening the register retains its selected alert if still active. Discard uncommitted drag, routing and assignment previews in accordance with the navigation contract in MFD_INTERFACE.md. Do not rebuild visual content solely because last-confirmed timestamps advance.

## Initial integration and extension

The `electrical` source consumes electrical assessments and reserve readings. The `communications.electronics` source reports observed POST failures and `communications.antenna` reports observed ice interlocks. The `station` source reports the known normal external communications outage as an advisory. That advisory becomes stale if the status is unknown and clears only on confirmed normal service. The scenario starts with the outage and an ice interlock on SAT-01. SAT-02 starts clear of its ice interlock. See [ELECTRICAL_SYSTEM.md](ELECTRICAL_SYSTEM.md) and [COMMUNICATIONS_SYSTEM.md](COMMUNICATIONS_SYSTEM.md).

When introducing a subsystem or extending an existing one, document its substantive alert conditions and recovery criteria in its own system specification. Register its collector at the station boundary and test raise, escalation, de-escalation, clearing and unobservable states without modifying the shared manager. Do not duplicate domain rules here.

Future work may include acknowledgement, distinct sounds for newly raised or escalated alerts, bounded station-wide alert transition history, alarm grouping and cross-system diagnostic sources. Preserve stable identities and lifecycle metadata to support these additions; do not implement them speculatively. Active conditions remain separate from history and acknowledgement.

## Persistence

The shared manager persists its active records (including stale evidence and lifecycle timestamps) and each source's reconciliation clock, including sources with no active conditions. Domain owners separately preserve the evidence and hysteresis needed to reproduce their collectors. Restoration validates the manager and checks collector consistency on a detached candidate without recording new observations or advancing clocks. New producers must participate in the station owner-state and save-compatibility contract in [ARCHITECTURE.md](ARCHITECTURE.md#persistence-and-developer-tools).

## Verification

Maintain the existing station smoke tests for source isolation, atomic invalid-batch rejection, stale observations, stable ordering, lifecycle timestamps, detached records, independent sessions and coherent update timing. Test actual production source transitions without UI, including intentional normal states, recovery, POST completion coinciding with supply loss, and restoration of alert evidence and hysteresis. For the instruments, verify overflow, selection on list updates, destination routing, hierarchical BACK, complete pointer access and supported physical shortcuts across palettes and target resolutions. See [MFD_INTERFACE.md](MFD_INTERFACE.md) for the hardware and visual verification contract.
