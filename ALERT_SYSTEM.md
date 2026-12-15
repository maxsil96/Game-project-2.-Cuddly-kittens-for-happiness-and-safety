# Station-wide alert system

## Purpose and scope

The station alerts draw the operator's attention to currently warranted abnormal conditions across systems, regardless of which instrument is open. They are diegetic station instrumentation, not transient notifications, a chronological event log, or a general diagnostic program.

The shared alert framework, persistent bar and active register are implemented, with headless station and interface regression coverage for electrical, communications and station sources. Domain owners define further conditions and balancing.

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

Severity represents operational significance, not simply component fault status. A redundant generator failure need not be a warning; actual loss of essential supply may be. The shared framework defines the three severity categories, but never assigns a severity to a specific condition. No active alert is needed for normal states. Unread documentation or an ordinary DATA receipt is not a warning, caution or advisory; show its unread count in DATA navigation. Future imported environmental warnings or service conditions require their consuming domain's explicit observable alert policy (see [DATA_SYSTEM.md](DATA_SYSTEM.md)).

Use persistence and hysteresis where appropriate to avoid chattering. Do not alert solely because a unit is intentionally stopped, a backup is isolated, solar input is absent at night, equipment is undergoing normal startup, an orbital contact ends as predicted, an unimplemented system has no telemetry, or an ordinary operator command succeeds or fails. A deliberate configuration can still have consequences that warrant alerts. Avoid flooding the global bar with redundant symptoms of the same problem; retain useful detailed findings in local diagnostics. No generic cross-system suppression or causal inference is implemented.

## Producer contract (implemented)

The shared manager (`simulation/station_alerts.gd`) exposes severity enums in increasing order (ADVISORY, CAUTION, WARNING) and CONFIRMED/STALE observations. StationState owns one manager per session.

Register an explicit read-only collector in station composition with `register_alert_source(source, collector)`. Source names are stable nonempty trimmed strings without slashes. The domain updates evidence and hysteresis during observation; the collector returns detached conditions without changing either. Registration reconciles once at a coherent boundary. Subsequent reconciliation follows [ARCHITECTURE.md](ARCHITECTURE.md#coordinated-whole-second-interval-implemented); UI reads and fractional frames do not sample evidence.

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

A POST failure observed during a powered interval is reconciled before the next supply refresh (see the coordinated interval in ARCHITECTURE.md). If power is then lost, retain the newly observed failure as stale at its actual check time. A completed passing check clears its prior failure; publish only the final reconciled result.

### Readings and lifecycle

`readings()` returns detached records including `source`, local `id`, globally unique `key` (source/id), equipment, severity, caption, description, destination and observation quality. All timestamps are station scenario seconds: `raised_at` (first detection in this lifecycle), `severity_changed_at` (initial detection or last severity transition), and `last_confirmed_at` (last confirmed submission). Initial detection does not invent earlier history.

Order by severity descending, first detection ascending, then key ascending. Description or measurement changes do not reorder equal-severity conditions. Resolved conditions that recur start a new lifecycle. Neither acknowledgement (future) nor passage of time clears an active condition.

## Operator instruments

The global alert bar occupies the reserved strip of the shared MFD shell; see [MFD_INTERFACE.md](MFD_INTERFACE.md) for physical layout. The [maintenance control](MAINTENANCE_INTERFACE.md#persistent-footer-control) occupies the right end; ALERTS is immediately to its left. Use the installed [B2.1 display and register cap](VISUAL_DIRECTION.md#shared-console-fascia--approved-b21-production-direction). The alert bar retains its severity order, overflow indication, register access and alert interactions within the remaining width. The alert bar is persistent across station instruments, displays static severity-ordered text, adds and removes alerts dynamically, and never scrolls, rotates messages automatically, or shifts the workspace. Combine severity color with geometric symbols; use dedicated palette roles with sufficient contrast in all four palettes. Indicate stale observations distinctly. Fit whole captions within available space at readable sizes; use an explicit overflow count rather than hiding conditions without indication or shrinking type to illegibility. The empty state must describe the active alert collection without claiming unobserved equipment is healthy.

The active register exposes all conditions, severity, origin, detection time, descriptions and observation quality, retaining selection by stable key where possible. Clicking a visible bar alert selects it and opens its valid inspection destination, otherwise its register record; the persistent ALERTS footer link opens the register directly, even when no alerts are active. ALERTS has no bottom shortcut; all commands are pointer-accessible. See [MFD_INTERFACE.md](MFD_INTERFACE.md#alert-navigation) for contextual shortcuts and fixed BACK behavior; shared workspace rules apply. Reopening the register retains the selected alert if active. Inspection is navigation only, not a command. The controller (`ui/main.gd`) resolves existing compatible logical system/instrument/equipment destinations; new destinations extend its resolver, not the manager. Require an installed compatible target for equipment-specific routes; station overview and electrical overview/diagnostics require an empty equipment ID. Do not rebuild visual content solely because last-confirmed timestamps advance.

## Initial integration and extension

Current sources: `electrical` (diagnostic assessments, reserves and observed BT-01/PV-01 DC isolator contact faults), `communications.electronics` (observed POST failures), `communications.antenna` (observed ice interlocks) and `station` (normal external communications outage advisory and RCL-01 confirmed unexpected telemetry loss advisory). RCL-01 raises only after five seconds of expected-supply reporting loss and clears on restored reporting or expected unavailability; it never asserts a diagnosed cause. The RCL-01 advisory routes to its maintenance popup through a detached operator alert projection; navigation selects the target without issuing a command. Separately, the external communications outage becomes stale on unknown status and clears only on confirmed normal service. Initial scenario has the outage and SAT-01 ice interlock; SAT-02 starts clear. Domain policies and initial equipment conditions are specified in [ELECTRICAL_SYSTEM.md](ELECTRICAL_SYSTEM.md) and [COMMUNICATIONS_SYSTEM.md](COMMUNICATIONS_SYSTEM.md). Each commissioned electrical contact (BT-01 and PV-01/DC-ISOLATOR) has an independent caution based on reported mismatch or unresolved received inspection evidence. Its maintenance destination opens the exact target's popup without commanding it. Latent or unreceived diagnoses do not raise a caution; the existing verification and receipt semantics apply.

When introducing a subsystem or extending an existing one, document its substantive alert conditions and recovery criteria in its own system specification. Register its collector at the station boundary and test raise, escalation, de-escalation, clearing and unobservable states without modifying the shared manager. Do not duplicate domain rules here.

Future work may include acknowledgement, distinct sounds for newly raised or escalated alerts, bounded station-wide alert transition history, alarm grouping and cross-system diagnostic sources. Preserve stable identities and lifecycle metadata to support these additions; do not implement them speculatively. Active conditions remain separate from history and acknowledgement.

### Sleep wake policy (planned)

Terminal suspension may end early on player-configured alerts; see [ARCHITECTURE.md](ARCHITECTURE.md#terminal-suspension-agreed-gameplay-direction-not-implemented). Wake eligibility is a separate operator policy, not a change to an alert's severity, visibility, detection or lifecycle. Base it exclusively on conditions reported through working station instrumentation, not hidden simulation truth. Reliable monitoring should make unattended operation safer. The exact configuration granularity, defaults, persistence and interface are deferred; severity, source and individual stable alert identities are candidate selectors.

Wake on qualifying transitions: a newly active alert, escalation to a qualifying severity, or reappearance after clearing. A qualifying alert already active when suspension begins does not wake the operator merely by remaining active; ordinary reading updates do not retrigger it. Existing qualifying conditions should be made apparent before suspension. Evaluate transitions at each accepted source reconciliation at the actual observation boundary, including multiple reconciliations at the same simulated timestamp, so a brief alert cannot be lost in a long advancement batch or within an interval. Final active-alert snapshots alone are insufficient. When suspension is implemented, the session must retain a qualifying wake decision and its observed evidence until the earliest coherent stopping boundary as specified in [ARCHITECTURE.md](ARCHITECTURE.md#terminal-suspension-agreed-gameplay-direction-not-implemented), even if later reconciliation at that boundary changes the active set. This is a future transition-consumption requirement, not an implemented event stream or a requirement for permanent alert history. Verify a transient raise/clear or escalation within one boundary as well as across successive seconds. Reuse domain hysteresis and tune nuisance interruptions against evidence rather than adding an artificial cooldown. The alert framework remains independent of session time control; the session consumes observations and owns the decision to resume.

## Persistence

The shared manager persists its active records (including stale evidence and lifecycle timestamps) and each source's reconciliation clock, including sources with no active conditions. Domain owners separately preserve the evidence and hysteresis needed to reproduce their collectors. Restoration validates the manager and checks collector consistency on a detached candidate without recording new observations or advancing clocks. New producers must participate in the station owner-state and save-compatibility contract in [ARCHITECTURE.md](ARCHITECTURE.md#persistence-and-developer-tools).

## Verification

Maintain the existing station smoke tests for source isolation, atomic invalid-batch rejection, stale observations, stable ordering, lifecycle timestamps, detached records, independent sessions and coherent update timing. Test actual production source transitions without UI, including intentional normal states, recovery, POST completion coinciding with supply loss, and restoration of alert evidence and hysteresis. For the instruments, verify overflow, selection on list updates, destination routing, hierarchical BACK, complete pointer access and supported physical shortcuts across palettes and target resolutions. See [MFD_INTERFACE.md](MFD_INTERFACE.md) for the hardware and visual verification contract.
