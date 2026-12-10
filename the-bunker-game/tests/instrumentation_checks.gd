extends RefCounted
## Headless integration checks for the shared native instrumentation library.
const Typography = preload("res://ui/instrumentation/instrument_typography.gd")
const InstrumentButton = preload("res://ui/instrumentation/instrument_button.gd")
const Softkey = preload("res://ui/instrumentation/instrument_softkey.gd")
const Workshop = preload("res://workshops/visual_workshop.tscn")
const P = preload("res://ui/palettes.gd")

static func run(tree: SceneTree, check: Callable) -> void:
	var pair := Typography.layout_readout("080 / 100", 11, "text", 77.0)
	var digits := 0
	for run in pair.runs:
		if run.segment and str(run.text).is_valid_int():
			digits += 1
	check.call(digits == 6, "Instrument readout segments both terms of a quantity/capacity pair")
	check.call(float(pair.width) * float(pair.fit) <= 77.01, "Measured instrument reading fits its allocation")
	var advances := 0.0
	for run in pair.runs:
		advances += float(run.advance)
	check.call(is_equal_approx(advances, float(pair.width)), "Prepared readout retains measured advances for replay")
	var fallback := Typography.layout_readout("080 / 100", 11, "text", 77.0, true)
	check.call(fallback.runs.size() == 1 and not fallback.runs[0].segment, "Explicit conventional numeric exception")
	var unknown := Typography.layout_readout("— / —", 11, "text", 77.0)
	check.call(unknown.runs.size() == 1 and not unknown.runs[0].segment and unknown.runs[0].text == "— / —", "Unknown instrument readings remain explicit")
	var button := InstrumentButton.new()
	button.text = "ENABLE"
	button.custom_minimum_size = Vector2(150, 56)
	button.lamp = true
	tree.root.add_child(button)
	var count := [0]
	button.command_pressed.connect(func() -> void: count[0] += 1)
	button.set_command_binding(["enable", "SAT-01"])
	button.button_down.emit()
	button.set_command_binding(["enable", "SAT-02"])
	button.pressed.emit()
	check.call(count[0] == 0, "Tactile command control rejects a held command after rebinding")
	button.button_down.emit()
	button.pressed.emit()
	check.call(count[0] == 1 and not button.indicator_on, "Valid command does not fabricate observed lamp state")
	button.indicator_on = true
	check.call(button.indicator_on, "Observed lamp can be set independently")
	button.indicator_on = true
	check.call(button.indicator_on, "Equivalent observed state remains valid")
	button.free()
	var workshop = Workshop.instantiate()
	tree.root.add_child(workshop)
	await tree.process_frame
	await tree.process_frame
	check.call(workshop.mfd_keys.size() == 7 and workshop.mfd_side_keys.size() == 3, "Workshop retains all ten MFD specimens")
	check.call(workshop.mfd_keys[0] is Softkey and workshop.latch is InstrumentButton, "Workshop uses the shared native controls")
	check.call(workshop.register_samples.size() == 12, "All three register groups retain four comparisons")
	var tabs := {}
	for node in workshop.find_children("*", "Button", true, false):
		var control := node as Button
		if control.text in ["COMPONENTS", "MFD + PANELS", "REGISTERS", "WAREHOUSE", "LOGISTICS", "ELECTRICAL", "MOTION", "SHELL"]:
			# The toolbar and register group selectors are native text buttons.
			if control.get_script() == null:
				tabs[control.text] = control
	check.call(tabs.size() == 8, "Workshop tab and register group controls exist")
	if tabs.size() == 8:
		for id in P.IDS:
			workshop._apply_palette(id)
			for tab in ["COMPONENTS", "MFD + PANELS", "REGISTERS"]:
				tabs[tab].pressed.emit()
				await tree.process_frame
			for group in ["WAREHOUSE", "LOGISTICS", "ELECTRICAL"]:
				tabs[group].pressed.emit()
				await tree.process_frame
			check.call(workshop.latch.palette_id == id and workshop.mfd_keys[0].palette_id == id and workshop.register_samples[0].palette_id == id, "Shared specimens follow palette " + id)
		var motion = workshop.motion_study
		check.call(motion.timer.is_stopped(), "Hidden motion tab has no running timer")
		tabs["MOTION"].pressed.emit()
		await tree.process_frame
		check.call(not motion.timer.is_stopped() and motion.samples.size() == 5, "Visible motion workshop runs five comparisons")
		check.call(motion.preview.palette_id == P.IDS.back(), "Motion preview follows workshop palette")
		check.call(motion.preview.study == 4, "R2 is the default footer study")
		motion.select_study(4)
		var serial = motion.samples[4]
		var compact = motion.preview
		check.call(compact.SERIAL_LEGEND == "COMP ACT", "Selected execution indicator legend")
		check.call(is_equal_approx(compact.serial_divider_x() - 5.0 - compact.serial_text_width, 3.0), "Compact legend has a three-pixel gap before divider")
		check.call(is_equal_approx(compact.custom_minimum_size.x, compact.serial_housing_width()) and is_equal_approx(compact.serial_housing_width() - compact.serial_divider_x(), 101.0), "Housing fits the measured legend and unchanged register")
		var rightward := true
		for p in range(128):
			var current: int = serial.serial_mask(p)
			var following: int = serial.serial_mask(p + 1)
			if ((current << 1) & 1023) != (following & 1022) or current == 0:
				rightward = false
		check.call(rightward and serial.serial_mask(128) == serial.serial_mask(0), "Serial word shifts right one cell through a complete nonblank circular cycle")
		check.call(serial.SERIAL_BITS.length() == 128 and serial.serial_mask(0) == 609, "Serial word matches documented initial visible bits")
		var before: int = motion.phase
		motion.advance_phase()
		check.call(motion.phase == (before + 1) % motion.PHASE_PERIOD and motion.preview.study == 4 and motion.preview.phase == motion.phase, "Motion phase and selected footer preview agree")
		motion.set_paused(true)
		before = motion.phase
		motion.advance_phase()
		check.call(motion.timer.is_stopped() and motion.phase == before, "Pause freezes phase and stops timer")
		motion.set_paused(false)
		check.call(not motion.timer.is_stopped(), "Resume restores visible motion timer")
		tabs["COMPONENTS"].pressed.emit()
		check.call(motion.timer.is_stopped(), "Leaving motion tab stops timer")
		var shell = workshop.shell_study
		check.call(shell.timer.is_stopped(), "Hidden shell comparison has no running timer")
		tabs["SHELL"].pressed.emit()
		await tree.process_frame
		await tree.process_frame
		check.call(shell.samples.size() == 3 and shell.side_keys.size() == 3 and not shell.timer.is_stopped(), "Three live open-bottom fascia variants and reference side rail")
		for sample in shell.samples:
			check.call(sample.keys.size() == 7 and sample.activity.study == 4 and sample.activity.palette_id == P.IDS.back(), "Shell uses approved controls and COMP ACT")
			check.call(is_equal_approx(sample.key_row.position.y + sample.key_row.size.y, sample.size.y - 5.0), "Shell preserves bottom key offset")
		shell.set_alert_case(3)
		check.call(shell.samples[0].alert_bar.hidden_count > 0, "Shell exercises actual alert overflow")
		shell.set_alert_case(0)
		check.call(shell.samples[0].alert_bar.hidden_count == 0, "Shell clears synthetic alerts")
		check.call(shell.SELECTED_VARIANT == 1, "B2.2 selected for refinement")
		check.call(shell.samples[1].alert_bar.register_draw_mode() == BaseButton.DRAW_NORMAL, "Alert register is a momentary command")
		shell.set_maintenance(0)
		var toggle = shell.samples[1].maintenance
		toggle._held = true
		check.call(not toggle.lamp_on(), "Press does not imply maintenance engagement")
		toggle.cancel_press()
		shell.set_maintenance(1)
		check.call(toggle.engaged and toggle.lamp_on(), "Maintenance lamp follows observed engagement")
		shell.set_maintenance(2)
		check.call(not shell.samples[1].maintenance.available and not shell.samples[1].maintenance.engaged and not toggle.lamp_on(), "Unavailable maintenance is disabled with lamp off")
		shell.set_contextual(true)
		check.call(shell.samples[2].keys[0].command == "PREV" and shell.samples[2].heading.text != "", "Context mode preserves useful heading")
		shell.set_contextual(false)
		shell._select_slot(2)
		check.call(shell.samples[0].keys[2].subsystem_active and not shell.samples[0].keys[1].subsystem_active, "Navigation selection stays synchronized")
		shell.set_fps_visible(false)
		check.call(not shell.samples[2].fps.visible, "FPS display can be hidden")
		var shell_phase: int = shell.phase
		shell.advance_phase()
		check.call(shell.samples[0].activity.phase == (shell_phase + 1) % 128 and shell.samples[2].activity.phase == shell.phase, "Shell activity phase stays synchronized")
		shell.set_paused(true)
		shell_phase = shell.phase
		shell.advance_phase()
		check.call(shell.timer.is_stopped() and shell.phase == shell_phase, "Shell pause stops animation")
		shell.set_paused(false)
		tabs["COMPONENTS"].pressed.emit()
		check.call(shell.timer.is_stopped(), "Leaving shell stops timer")
	workshop.free()
	await tree.process_frame
