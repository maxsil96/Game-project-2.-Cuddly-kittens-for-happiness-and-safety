# MFD interface and architecture

## Intent and hardware contract

The game is a standalone Godot application. The DFCD-MFD desktop program is a physical-hardware reference only; the game's graphical direction is independent (see [VISUAL_DIRECTION.md](VISUAL_DIRECTION.md)); do not import its Python/Qt code, use IPC, or depend on its installation. The owner already configured that program to release grabs and hide its overlay for selected applications. No handover code belongs in this game.

The player operates machinery through a diegetic unified display. MFD buttons are fixed physical positions whose captions and commands change with the current screen. Empty slots do nothing. Activation of the same softkey by pointer, touch or keyboard must dispatch the same command, and the physical slot arrangement remains consistent on all supported displays. Do not invent simulation features simply to fill empty slots.

## Interaction priority and fallback

Follow the pointer-first principle in [DESIGN_PRINCIPLES.md](DESIGN_PRINCIPLES.md). Design the primary instrument around direct mouse/trackball interaction combined with contextual softkeys, rather than constraining its controls or graphical composition to ten physical buttons.

Provide a complete path using native MFD buttons alone for every gameplay command, selection, configuration, meaningful reading and navigation action, including confirmation and cancellation. Additional menus, sequential selection, pagination or simplified registers are acceptable. Information conveyed by hover, tooltips or pointer selection must also be available through a button-accessible path where it matters to gameplay. Reuse primary controls and views where practical; do not create a separate input mode or duplicate equipment logic merely to satisfy the fallback. Both routes use the existing navigation architecture and validated equipment commands.

## Physical key mapping

| Slot (zero-based) | Position | Native | Optional regular keyboard |
|---:|---|---|---|
| 0 | Bottom left | F15 | F1 |
| 1 | Bottom 2 | F16 | F2 |
| 2 | Bottom 3 | F17 | F3 |
| 3 | Bottom 4 | F18 | F4 |
| 4 | Bottom 5 | F19 | F5 |
| 5 | Bottom 6 | F20 | F6 |
| 6 | Bottom right | F21 | F7 |
| 7 | Right top | F24 | F8 |
| 8 | Right middle | F23 | F9 |
| 9 | Right bottom | F22 | F10 |

The right rail is deliberately in descending native key order. Compatibility mode adds F1–F10 in physical reading order; it never removes native keys. Modified chords and key echo do not activate commands. Labels show the active regular/native key hints.

Right-click anywhere inside the game viewport is an alias for the active top-right BACK or CANCEL softkey (slot 7), independent of keyboard compatibility. The controller consumes the right-button press and release before page controls receive them, dispatching only on press. On MAIN or any screen without an active BACK/CANCEL caption, right-click does nothing. Future pages should use the top-right slot for contextual back/cancel navigation; right-click must not invoke unrelated commands.

## Layout

Logical base viewport: 1024 × 600, canvas_items stretch with expand. The lower bar is anchored to the bottom, 102 logical px high, seven equal-width horizontal slots with 5 px gaps. The right rail is independently anchored to the middle of the right edge: 23 × 69 logical px tiles, 99 px center pitch, 2 px right margin, captions rotated −90°. These are reference-derived starting dimensions, not immutable art specifications. Leave the rail clear of content; the workspace reserves 38 logical px at right and 116 at bottom. At 1024 × 600 native fullscreen these dimensions match the reference defaults, not necessarily the owner's calibrated hardware offsets. Actual chassis alignment must be verified on hardware. Other resolutions scale/expand the layout, without hardcoding screen coordinates for individual game modules.

## Implementation

All paths below are relative to the Godot project directory, the-bunker-game/.

- main.tscn: launchable Control scene; no external dependencies.
- ui/main.gd: navigation, per-page slot-to-command assignments, shared keyboard and right-click dispatch, settings changes, and window mode/size. The MAIN station overview, ELECTRICAL, electrical subsystem controls and CONFIG pages exist at this stage.
- ui/electrical_overview.gd: live electrical single-line and power register; consumes detached telemetry and emits explicit operator-command requests from scaled, independently identified machine and contact hit regions.
- ui/power_management.gd: source order and equipment policy instrument with pointer and native MFD access.
- ui/electrical_distribution.gd: live feeder selector and detail instrument; emits navigation and contextual command descriptions, with selection and assignment state separate from model state.
- ui/electrical_control_page.gd: shared subsystem equipment register, selected-unit telemetry, explicit command captions and command outcomes; the controller dispatches through the session's restricted electrical command interface.
- ui/station_overview.gd: read-only technical overview with a compact system register, station name, calendar clock, status counts and communications fault summary; refreshes from the station session without owning or advancing its state.
- ui/station_link_diagram.gd: composes a replaceable station exterior SVG, grid and labels with the live communications overlay on a shared virtual canvas. See [VISUAL_DIRECTION.md](VISUAL_DIRECTION.md) for the asset contract.
- ui/station_comms_overlay.gd: independent logical link layer. A stepped route joins the antenna terminal to an abstract network diamond. Solid means nominal; dashed with a break and cross means lost; dashed without the cross means unknown. During a fault, the broken route and register's communications status text pulse together at 1 Hz from a single overview-owned presentation phase, with a short phosphor-like decay, a faint residual trace, a subtle local halo and brief reillumination. Animation processing is enabled only during the communications fault. Endpoint symbols, labels, fault event details and other readings remain steady. The diagram does not identify a physical route or localized fault.
- ui/mfd_softkey.gd: custom-drawn command tiles with separate key hints, inactive markings and inverted feedback, using ordinary Button activation; right rail uses rotated drawing.
- ui/mfd_shell.gd: reusable visual shell; builds persistent controls and a content container; emits slot_pressed for pointer/touch activation; renders captions and feedback. Knows no game commands.
- ui/mfd_keys.gd: single source of truth for physical key order and compatibility aliases.
- ui/palettes.gd: four retained palette IDs, names and color roles, tuned for the game's own display; constructs Godot themes with a technical system-monospace font fallback list.
- ui/preferences.gd: validates and persists interface preferences via ConfigFile at user://interface.cfg. Missing or invalid values use defaults; I/O errors are reported by the controller.

The controller owns the active screen and command table. Both keyboard and pointer input reach the same dispatch function. Future game pages should supply content and command assignments to this shell rather than registering their own competing function key handlers. Keep simulation/state logic in separate modules; game commands should call those modules, not implement simulation inside widgets. The overview displays the session's readings and advancing clock. Meridian Station, the starting date/time (2026-02-12 08:00 station time) and three-day initial communications outage are provisional implementation choices, not finalized lore. Power service is derived from aggregate electrical demand served; the MAIN power row also identifies served-but-degraded equipment or resilience ([ELECTRICAL_SYSTEM.md](ELECTRICAL_SYSTEM.md)); normal external communications remains a scenario fault (a verified auxiliary HF relay is shown separately), and other overview categories display NO TELEMETRY until modeled. The electrical overview displays the network's actual state; subsystem pages expose implemented operator commands through the session.

## Configuration

MAIN: ELECTRICAL on bottom-left (F15/F1); COMMS on bottom position 2 (F16/F2); CONFIG on bottom-right (F21/F7) or middle-right (F23/F9).
ELECTRICAL: bottom positions 1–7 open GEO, DIESEL, SOLAR, STORAGE, SWITCHGEAR, DISTRIB. and POWER MGT. Equipment bodies select without operating (generators, batteries, feeders, panels, PV controller and AUX-01). A contextual register replaces the two local bus registers while selected; it shows relevant telemetry, explicit operation commands where applicable, INSPECT and CLEAR SELECTION. Contacts remain independent direct commands, including the tie, separate PV contacts and solar branches. Hover and selection are visually distinct; matching press/release executes a command and the overview shows its outcome. INSPECT opens the corresponding equipment instrument with the selected ID; BACK returns to the originating overview selection, including directly inspected feeders. The normal DISTRIB. selector retains its existing BACK hierarchy and fixed native slots. Direct body selection is optional; all readings and commands remain available through the native subsystem pages. Top-right BACK returns to MAIN.
Electrical control pages: bottom positions 1–2 select previous/next equipment (or select a register row by pointer), position 3 requests generator startup, stop or startup abort, position 4 opens/closes contacts, position 5 routes solar to BAT-A, positions 6–7 route solar to BAT-B or OFF when the controller is selected. Unavailable actions remain inactive. BACK returns to ELECTRICAL. Command acceptance/rejection is displayed separately from equipment state.
CONFIG: bottom positions 1, 2, 3 cycle the palette, resolution, and keyboard compatibility. Top-right BACK returns to MAIN. Settings apply immediately and save. Native keys always work; when regular mode is disabled, re-enable it with a mouse/touch or native F17.

Four palette choices: PHOSPHOR GREEN, TERMINAL AMBER (default), SPACECRAFT BLUE, AVIONICS WHITE. Defaults: 1024 × 600, regular keyboard aliases enabled. Resolution choices are 1024 × 600, 1366 × 768 and 2560 × 1440. The selected resolution is a requested window client size, not a change to OS display mode. If it equals the physical screen size, use fullscreen for hardware alignment. Otherwise use a centered window; if it cannot fit, reduce it to fit and report the limitation while preserving the saved selection. Internal logical scaling remains independent of this setting.

When running embedded in the Godot editor, the editor owns window geometry. Resolution selections still cycle and persist, but native window size, position, mode and minimum size are not changed. The status bar explicitly indicates that the selected resolution is saved for standalone execution. For actual window-resolution testing, disable Embed Game on Next Play in the editor's Game view, or run an exported build.

## Communications navigation

COMMS shows the installed electronics register with separate local operation and implemented link-status columns, selected unit power and POST checks. Selecting HF-01 also shows its current relay, configuration, measured carrier/signal quality, acquisition or transfer status and age of last verification/report. SAT-01/02 report predicted-contact or data-session state and selected-device motion, heater allocation and ice/receiver detail. Other equipment has no link indication until a link model exists. Bottom 1–2 PREV/NEXT select equipment (pointer register rows also select); 3 START requests startup, 4 STOP removes power intent, 5 POST reruns local diagnostics when eligible, 6 MANUAL/AUTO selects the alternate power-restoration policy, 7 HF LINK opens the dedicated HF instrument when HF-01 is selected; SAT CTRL opens the selected satellite terminal instrument. Right-top BACK returns to MAIN. Inapplicable commands are inactive. The model owns initialization and test outcomes, including interruption and stale records; switching pages does not interrupt operation. See [COMMUNICATIONS_SYSTEM.md](COMMUNICATIONS_SYSTEM.md) for scope.

The HF LINK instrument uses bottom 1 to select channel A/B, 2 to assign NET-01/02, 3 CONNECT/DROP, 4 QUERY for the automated relay status service. Right-top BACK returns to COMMS with HF-01 selected. Unavailable controls are inactive. Configuration is locked while acquisition or a link is active. Acquisition, observation and transfers continue while viewing other instruments; the last report remains available after disconnect. See [COMMUNICATIONS_SYSTEM.md](COMMUNICATIONS_SYSTEM.md).

SAT CTRL uses bottom 1–2 to select ORB-01/02, 3 TRACK/HOLD, 4 HEAT OFF, 5 ANTI-ICE, 6 DE-ICE, 7 SAT DATA. Top-right BACK returns to COMMS with the same terminal selected (including right-click alias). The sky plot distinguishes predicted current/next positions from measured antenna position. A compact NET–SAT–ORB path above it displays live processor, terminal and contact/session status. Right-middle NET cycles processing rack when no session is active; clicking its box uses the same command. The SAT box opens SAT DATA; the ORB box selects the alternate target when HOLD and session inactive. Heater controls are independent of terminal startup; unavailable live readings are explicitly indicated. Carrier lock is not a data connection. See [COMMUNICATIONS_SYSTEM.md](COMMUNICATIONS_SYSTEM.md).

SAT DATA uses bottom 1–2 to assign NET-01/02, 3 CONNECT/DROP, 4 GET EPH to receive the predicted ephemeris archive, 5 SEND DIAG to transmit the current local equipment diagnostics. Available commands follow carrier lock, processor readiness/reservation and session/transfer state. Top-right BACK (including right-click) returns to SAT CTRL for the same terminal. Data exchange continues off-page; last received archive and acknowledged upload summaries remain after disconnect. The two processing racks are provisionally exclusive to active HF or satellite sessions; a ready but reserved rack is shown as unavailable. See [COMMUNICATIONS_SYSTEM.md](COMMUNICATIONS_SYSTEM.md).

## Electrical diagnostics navigation

ELECTRICAL bottom-right (F22/F10) DIAG or the schematic DIAG header opens the read-only assessment and detected-event register. Service, condition and resilience have separate labeled severity glyphs (+ nominal, ! advisory, X critical/fault); header glyphs follow that order. MAIN reports DEGRADED / SERVED when service is complete but equipment condition or resilience is not nominal. The DIAG page lists per-bus connected and isolated usable energy, generation shortfall, alternate candidates, control/buffer charge and fuel. Six events per page, newest first; bottom 1/2 and pointer NEWER/OLDER buttons navigate with inactive boundaries, top-right BACK/right-click returns to ELECTRICAL. History is station-owned and independent of screen navigation.

## Auxiliary power navigation

ELECTRICAL middle-right (F23/F9) AUX POWER or AUX-01 body opens auxiliary instrumentation. BUFFER shows actual energy, per-port AC output, direct DC recovery output, charging, unbuffered deficit, AUTO timeout and endurance. Pointer mode/port/feed buttons and timeout −/+ remain direct. Native bottom 1 cycles modes, 2–3 adjust duration, 4 isolates, 5–6 toggle AC ports, 7 cycles charge feed. Middle-right LOCAL AUX changes tabs. LOCAL RESERVES provides CTRL/DG/GEO selection, live energy/load/input readings, per-bus AC inputs, signed net storage power and charging reason. Seven direct route buttons plus the AUX-CTRL-only PROTECTED / A+B mode (default) are available as applicable; selected route has an asterisk. Native bottom 1–2 select reserve, 3–4 preview a route, 5 applies it; preview does not change routing. Middle-right BUFFER returns to the buffer tab. Top-right BACK/right-click returns to ELECTRICAL. The overview reports buffer power, local AC charging taps, selected local PV destination and timed generator progress; no invented tie or PV-to-main-bank flow. Generator detail shows startup reserve and remaining seconds, with STOP/ABORT cancelling pending startup. Local control power exhaustion is reported but terminal lockout remains undecided.

## Power management navigation

ELECTRICAL bottom position 7 (F21/F7) opens POWER MGT. Select source rows, reorder with adjacent up/down buttons, and operate limits through sliders or direct −/+ buttons and AC charging toggles. Sliders commit on release; selected source and setting remain highlighted, with a short explanation of the selected setting below the controls. Bottom 1–2 select previous/next source in dispatch order, 3–4 move it up/down, 5–6 select previous/next setting, 7 toggles selected binary permission or switches between fine and coarse numeric adjustment. Right-middle/right-bottom decrease/increase selected numeric setting; top-right BACK (right-click alias) returns to ELECTRICAL. Numeric buttons default to unit steps, with optional coarse steps of 5 percentage points or 5 kW output/export (charge remains 1 kW); pointer sliders use unit increments. All pointer-selectable numeric values remain reachable using only MFD keys. Boundaries are inactive. Generator and storage details show configured limits. Both input routes invoke the same validated electrical commands.

## Distribution navigation

ELECTRICAL bottom position 6 (F20/F6) DISTRIB. opens a selector with fixed FDR-01–04 slots (bottom positions 1–4). Clicking a feeder body on the overview opens the same detailed instrument directly; its adjacent contact operates isolation without leaving the overview. The overview uses four branch bays on each bus, with full IDs, delivered/requested power and priority order. Station totals occupy the header; fuel is adjacent to diesel, bus readings are local to their corresponding bus, and DC contribution appears on the charge route. The footer displays command results and contextual pointer action hints. SWITCHGEAR operates the bus tie.

Feeder detail: bottom positions 1–2 select previous/next consumer in priority order; 3–4 move the selected consumer up/down; 5 ASSIGN enters a destination selector using positions 1–4 (current feeder inactive); 6 opens/closes the feeder; 7 transfers an isolated feeder to the other bus. Right-middle F23/F9 and right-bottom F22/F10 move the feeder up/down in station priority order. Right-top BACK returns to the selector and then ELECTRICAL; in assignment mode CANCEL returns to the same feeder without changing anything. Successful assignment opens the destination and selects the moved consumer. Boundary/empty/invalid actions are inactive. Pointer rows select consumers or destination feeders without changing the physical key contract. Fixed FDR-01–04 tabs in the detail header switch directly between feeders without altering assignments; tabs are absent in assignment mode. The normal selector displays feeder priority order while its native slots retain fixed IDs. Drag a feeder or consumer grip onto another row to commit its final rank once; the preview marks the before/after insertion edge and names the intended action; drag a consumer grip onto another feeder tab to assign it. Wheel pagination remains available while dragging a consumer. Invalid drops, mouse exit or right-click cancel the drag without changing allocation. Consumer register pages follow selection in groups of six; wheel over the register or PREV/NEXT page buttons select the first consumer on the adjacent page and stop at boundaries. MFD previous/next selection remains unchanged. LIVE text pulses gently; downward supply-path traces and consumer activity dots indicate actual delivered power, with animation paused on inactive or hidden instruments.

Priority moves normalize the relevant order atomically; selection is maintained by stable ID. Feeder and consumer priorities are independent. The interface displays real model readings, including explicitly labeled unmodeled residual demand, and command results. No consumer equipment physics or adjustable feeder cap is invented.

## Verification

Open the project in the Godot editor and run the main scene. Verify all pages and all active/inactive slots, all palettes, all resolution selections on each target display, regular keyboard on/off, native F15–F24 in both modes, mouse/touch, right-click BACK/CANCEL (including assignment cancellation without a second navigation on release), press feedback, and saved settings after restart. For new or changed interactions, verify the primary pointer-plus-softkey workflow for clarity and convenience, then complete the corresponding workflows using native MFD buttons alone, including access to meaningful information, confirmation, cancellation and return paths. Neither a pointer nor regular keyboard aliases should be necessary for the fallback. Check that no contents clip at 1024 × 600 and compare rail centers against the actual bezel. Test with the desktop MFD configured to release its grabs. Do not claim hardware validation from desktop or headless checks.

Headless smoke test (from the repository root):
```sh
godot --headless --path the-bunker-game --script res://tests/interface_smoke.gd
godot --headless --path the-bunker-game --script res://tests/station_smoke.gd
```
