# Equipment details layer

## Intent and authority

This document establishes the agreed working design for a station-wide equipment-details interaction convention, including physical inspection and servicing access. It is not yet implemented. Its purpose is to expose the depth of the station's machinery without sacrificing the immediacy, legibility or graphical character of its operating instruments.

[DESIGN_PRINCIPLES.md](DESIGN_PRINCIPLES.md) remains authoritative for creative intent; [MFD_INTERFACE.md](MFD_INTERFACE.md) owns shared input, navigation and hardware rules; [VISUAL_DIRECTION.md](VISUAL_DIRECTION.md) owns the general graphic language. [LOGISTICS_SYSTEM.md](LOGISTICS_SYSTEM.md#shared-servicing-integration) owns the external servicing and evidence contracts. [ARCHITECTURE.md](ARCHITECTURE.md) owns simulation, observation and persistence boundaries. Equipment specifications own actual machinery, measurements, condition and local maintenance. This document owns the common equipment-details presentation and interaction convention, not a second servicing model.

## Agreed interaction concept

Applicable equipment instruments provide two complementary views of the same installed equipment:

- **Normal operating instrument:** existing direct manipulation, controls, live process readings, schematics, selection and navigation. In particular, clicking a dedicated electrical contact continues to request its normal operation. Maintenance access does not require an extra selection or confirmation for normal operation.
- **DETAILS layer:** a deliberate, visibly distinct selectable overlay on the current instrument. It reveals equipment and component zones and their observable condition. Selecting a zone opens a contextual equipment-details popup rather than operating the component.

An explicit pointer-accessible DETAILS toggle occupies a consistent, readily identifiable location on applicable instruments. The graphical transition uses a subdued grid or dot-matrix overlay and recognizable zone treatment, retaining meaningful underlying equipment graphics and telemetry. The visual state makes it unmistakable that equipment clicks select rather than operate. DETAILS is separate from the MFD SYS/CTX softkey mode. Access does not depend on keyboard modifiers, right-click menus, long presses, hover or double-clicking operational controls.

The layer is a presentation and interaction state, not a physical operating state. Entering it, selecting equipment, reading a popup and leaving it do not change the simulation, issue equipment commands, start diagnostic work or pause the station. Existing safe direct navigation to dedicated equipment instruments can remain; DETAILS need not be the only route to equipment information. Non-equipment navigation and controls retain clear semantics without accidentally operating equipment through the overlay.

### Terminology

**DETAILS** means viewing/selecting equipment information; **INSPECTION** means acquisition of physical diagnostic evidence, and **REPAIR** means actual corrective work. Existing operator-facing INSPECT navigation captions, hints and equivalent equipment-information terminology become DETAILS as part of implementation. Built-in diagnostics, operational monitoring and POST remain distinct from physical inspection. Internal identifiers may be updated where helpful; unrelated refactoring and renaming genuine inspection operations are outside the terminology change.

## Spatial zones and equipment granularity

Each applicable instrument defines selectable zones in its own schematic or illustration coordinate space. A zone associates a graphical region with the stable identity of actual equipment or an assembly. Zones may use rectangles, polygons or other appropriate hit geometry; visible outlines and hit testing follow the same layout/scale transform as the equipment. Zones remain accessible at the supported minimum layout, with unambiguous resolution of overlaps. Art can be swapped or revised together with its zone geometry without changing equipment identity or simulation behavior.

A zone definition identifies the target and its geometry; a label and parent context may be provided by the relevant equipment metadata. Operational readings, observed condition and supported servicing resolve through the equipment/servicing observation interfaces, rather than hardcoded zone-local health, timers or eligibility. Multiple graphical representations of the same component resolve to the same target. Installed identities are independent of screen coordinates, array indices and transient UI object IDs.

The granularity of the layer follows the current instrument. An ELECTRICAL overview may expose a generating train and its separately serviceable output contact. A dedicated generating-train schematic may expose its individual pumps, turbines, valves, sensors and maintenance assemblies. An aggregate popup may provide a link to a more detailed machinery instrument. A deeper instrument uses the same DETAILS convention at its own granularity; no separate recursive mode system is needed.

Selection granularity is not necessarily servicing granularity. A component can have meaningful readings without being a separate external logistics target, and several components may be covered by an assembly's inspection or local maintenance. The popup identifies the applicable coverage and service target explicitly if a request is handled at assembly level, rather than silently redirecting a component-specific request to a different target. A schematic zone does not establish a new physical component, independent failure model, power consumer or entry in the logistics rota.

For example, the future geothermal ORC generating-train instrument might expose zones for the working-fluid/feed pump, individual turbines where applicable, heat exchanger, condenser, generator and integrated maintenance hardware, each linked to the relevant model observations. The actual component catalogue, machinery topology, operating readings, service capabilities and fault behavior are for the geothermal design to establish. These examples do not establish a particular machine layout or fault model.

## Equipment-details popup

Selecting a zone opens a compact, live, non-pausing equipment information panel in the context of the current instrument. Simple components should fit in a single panel; complex machinery may expose additional information or a link to its dedicated instrument. The panel has a consistent identification and servicing structure, with equipment-specific operational readings rather than a fixed universal list of sensors.

| Section | Required meaning, where applicable |
| --- | --- |
| Identification | Stable component/assembly identity, meaningful equipment name and parent context; unambiguous target of any command. |
| Operational monitoring | Available live or explicitly stale/unavailable readings, commanded and reported state where relevant, and owner-derived inferred status or observable symptoms. |
| Physical inspection | Latest received finding, acquisition timestamp, age/freshness, inspection coverage/source and intended next external inspection due time or overdue age. Distinguish no received report, unavailable reporting and unsupported inspection. |
| Servicing | Applicable local/external capabilities, observed availability, active order/phase and progress when reportable, latest received outcome when available, and appropriate request actions with feedback. |

REQUEST INSPECTION and REQUEST REPAIR (or equally explicit captions identifying local versus external work when necessary) express operator intent. An explicit inspection request expedites work through the actual servicing mechanism; it is not an instantaneous diagnostic query. Repairs are physical interventions, not a substitute for operational restart, reconfiguration or workaround. Supported but temporarily unavailable operations include an understandable reason; unmodeled capabilities are identified as such. A read-only or unsupported component can still have a details popup. Health percentages, countdowns, prior reports and success outcomes require actual model evidence.

The due time is an intended inspection deadline, not a promise of drone arrival. Overdue time is shown when appropriate; the due time does not reset merely because an inspection was attempted, a popup opened or a schedule elapsed. An estimated completion may be shown only when supported by the model and clearly identified as such. Acquisition time, not report receipt or UI refresh time, is the age basis for physical findings. Latest received evidence remains available through loss of reporting, with its limitations marked; unavailable live telemetry cannot be reconstructed from authoritative hidden state.

### Evidence and visible condition

Live operational evidence, inferred status, last received physical findings, freshness and servicing activity are independent. A component with no reported abnormality is not necessarily physically healthy. An overdue inspection is not itself a physical fault; a completed repair is not proof of overall health. Confirmed findings can be stale. The display is limited to evidence that the instrument is authorized to know under the equipment and logistics observation contracts.

For illustration, a stuck contact may still conduct normally until an OPEN command yields a reported position mismatch. The popup can show the mismatch and an unknown physical cause while retaining an earlier nominal inspection report. An applicable received inspection may identify a physical cause; only a validated repair request and owner-authorized completion can correct it. Subsequent observations establish the resulting known condition. This is a candidate gameplay example, not an established electrical fault, diagnosis requirement or repair prerequisite.

The DETAILS layer should offer a useful visual survey without conflating condition with selection or maintenance activity. The existing visual language of restrained outlines, text and glyphs distinguishes known nominal/abnormal/confirmed fault and unknown or stale evidence where supported, independently of overdue/active servicing indications. Exact symbology, density and the visibility of routine nominal indicators remain subject to graphical evaluation. Latent faults remain hidden when entering the layer.

### Interaction and navigation safeguards

The existing shared MFD input contract remains applicable, including pointer-first access, the top-right BACK/CANCEL key and its right-click alias, and stable command/target bindings. While DETAILS is active, equipment operation hit regions cannot fall through to normal operation. Dismissing a popup or switching modes cannot activate the underlying control. Held or previewed commands are cancelled if their binding, target, instrument or mode changes; selection and command eligibility are revalidated at activation.

A proposed first behavior to evaluate is: BACK closes the popup while retaining the layer, a further BACK exits the layer, and ordinary hierarchical BACK resumes afterward. Clicking outside dismisses the popup safely; another deliberate zone selection may open a different component. Requests leave the popup open to display feedback and subsequent observed progression. Leaving the instrument dismisses transient popup/interaction state; defaulting to normal operation on instrument changes is a conservative candidate, with mode retention still to be decided. Shared SYS navigation remains intact, without a second navigation stack; committed physical work continues after its popup closes. Exact placement, dismissal, mode retention and optional contextual softkeys require validation during the first implementation.

## Implementation boundary

Focused reusable presentation components for the mode/overlay/selection and the equipment popup are the preferred direction, with subsystem-specific zone geometry and readings. A universal page framework or a universal component/damage model is not required. Shared palette roles, active-instrument lifetime, controller dispatch and existing held-command protection remain applicable. Graphical geometry is rebuilt only on relevant layout or visible-state changes; per-zone processing nodes, independent countdowns, repeated hidden-instrument refresh and expensive full-station telemetry scans are unnecessary. The supported 1024 × 600 layout and the four palettes remain requirements, with assessment of the low-end target and larger layouts.

Station composition and equipment owners define real target identities and supported operations. Equipment owners produce actual operational observations and physical evidence; LOGISTICS manages external service capacity, missions, roster and pending delivery. StationState coordinates callbacks, power, time and persistence; StationSession validates commands, reconciles and publishes accepted actions through the established boundary. The UI consumes detached, appropriately gated readings and submits intent. A shared popup owns neither health, hidden faults, observation acquisition, service timing, eligibility policy nor persistence of work. Local integrated maintenance follows its owner-defined capabilities and command semantics, rather than routing all requests to drones.

The current production station has no registered external inspection/repair targets; the installed owner-level routines are tested using controlled targets. The current station session has no production external inspection/repair command path. The existing detailed LOGISTICS schedule is a placeholder. See the [servicing integration contract](LOGISTICS_SYSTEM.md#shared-servicing-integration) for the installed boundary and necessary real-equipment integration. Meaningful owner-derived rejection reasons and observed mission/outcome projections are needed as concrete integration requires, without duplicating validation logic in presentation.

## Initial development and verification

ELECTRICAL is the first intended application. A proposed incremental sequence is:

1. Preserve existing normal schematic interactions and rename equipment-information navigation terminology. Prototype the DETAILS toggle, grid/dot treatment, zones and popup with actual installed equipment identities and existing observable electrical readings. Inspection and servicing fields remain explicitly unavailable or unimplemented, and request buttons inactive until their model path exists.
2. Select and agree one real serviceable equipment integration, including observation coverage, fault behavior, repair authorization and component identity. Complete the cross-owner integration under LOGISTICS_SYSTEM.md. The first integration is not a justification for fictional production targets or extrapolating an untested fault model to all equipment.
3. Validate the complete operator workflow and generalize the proven presentation to other electrical instruments, then COMMS, TECHNICAL and detailed machinery instruments as they develop. The detailed LOGISTICS schedule is a complementary station-wide service supervision instrument, not a substitute for contextual equipment details; its implementation scope remains separate.

Verification covers unchanged normal contact actions, operation-free zone selection, cancellation of stale held commands on mode/selection changes, consistent BACK and subsystem navigation, and pointer access without CTX or hover. Graphical evaluation includes actual viewport sizing, overlapping/adjacent hit regions, palette contrast, live updates and safe popup dismissal. With the first production target, verification includes unavailable/overdue/stale observations, request acceptance and rejection, power/reporting outages, work versus receipt, repair outcome versus subsequent verification, save/load and time compression using the existing simulation verification contract. Rendering cost is assessed on the low-end target without adding hardware-dependent CI timing thresholds.

## Open design decisions

The common layer, graphical overlay, selectable zones, equipment popup and DETAILS terminology are agreed direction. Exact overlay pattern, toggle placement, condition and servicing glyphs, popup placement/dimensions, mode retention, nested instrument access and first real electrical fault/target remain to be refined. No new equipment mechanisms, inspection cadence, service order queue, local maintenance API, universal fault classification or fixed set of component IDs is established here. Alternatives remain useful where concrete layout or machinery constraints warrant them.
