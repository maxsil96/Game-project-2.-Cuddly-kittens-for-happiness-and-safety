extends VBoxContainer
## Predicted sky contacts and measured antenna/receiver state.
const Palettes = preload("res://ui/palettes.gd")

class SkyPlot extends Control:
	const Colors = preload("res://ui/palettes.gd")
	var palette_id := "amber"
	var unit: Dictionary = {}
	var predictions: Array[Dictionary] = []

	func refresh(terminal: Dictionary, passes: Array[Dictionary]) -> void:
		unit = terminal
		predictions = passes
		queue_redraw()

	func _point(azimuth: float, elevation: float, center: Vector2, radius: float) -> Vector2:
		var a := deg_to_rad(azimuth)
		return center + Vector2(sin(a), -cos(a)) * radius * (90.0 - elevation) / 90.0

	func _draw() -> void:
		var radius := maxf(1.0, minf(size.x, size.y) * 0.5 - 27.0)
		var center := size * 0.5
		var border := Colors.color(palette_id, "border")
		var muted := Colors.color(palette_id, "muted")
		var accent := Colors.color(palette_id, "accent")
		var bright := Colors.color(palette_id, "text_bright")
		var font := get_theme_default_font()
		for elevation in [0.0, 30.0, 60.0]:
			draw_arc(center, radius * (90.0 - elevation) / 90.0, 0, TAU, 64, border, 1.0, true)
		draw_line(center - Vector2(radius, 0), center + Vector2(radius, 0), border)
		draw_line(center - Vector2(0, radius), center + Vector2(0, radius), border)
		draw_string(font, center + Vector2(-5, -radius - 7), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, muted)
		draw_string(font, center + Vector2(radius + 7, 5), "E", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, muted)
		draw_string(font, center + Vector2(-5, radius + 17), "S", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, muted)
		draw_string(font, center + Vector2(-radius - 17, 5), "W", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, muted)
		for contact in predictions:
			var p := _point(contact.azimuth_deg, contact.elevation_deg, center, radius)
			var color := accent if contact.id == unit.get("target", "") else muted
			if contact.visible:
				draw_circle(p, 4.0, color)
			else:
				draw_arc(p, 5.0, 0, TAU, 12, color, 1.0, true)
			var label_pos := p + Vector2(8, -5)
			if p.x > center.x:
				label_pos.x = p.x - 59.0
			draw_string(font, label_pos, contact.id, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, color)
		if unit.get("azimuth_deg") != null and unit.get("elevation_deg") != null:
			var actual := _point(unit.azimuth_deg, unit.elevation_deg, center, radius)
			draw_rect(Rect2(actual - Vector2(6, 6), Vector2(12, 12)), bright, false, 2.0)
			draw_line(actual - Vector2(10, 0), actual + Vector2(10, 0), bright)
			draw_line(actual - Vector2(0, 10), actual + Vector2(0, 10), bright)

var palette_id: String
var terminal_id: String
var _unit: Dictionary = {}
var _headline: Label
var _sky: SkyPlot
var _passes: Label
var _target: Label
var _orientation: Label
var _receiver: Label
var _heater: Label
var _ice: Label
var _ice_bar: ProgressBar
var _result: Label

func _init(palette: String, id: String) -> void:
	palette_id = palette
	terminal_id = id

func _label(parent: Control, value: String, font_size: int, role: String) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", Palettes.color(palette_id, role))
	parent.add_child(label)
	return label

func _panel(parent: Container, ratio: float) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_stretch_ratio = ratio
	parent.add_child(panel)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 5)
	panel.add_child(stack)
	return stack

func _ready() -> void:
	add_theme_constant_override("separation", 6)
	_headline = _label(self, "", 16, "text_bright")
	add_child(HSeparator.new())
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 10)
	add_child(body)
	var left := _panel(body, 1.0)
	_label(left, "// PREDICTED SKY CONTACTS", 13, "accent")
	_sky = SkyPlot.new()
	_sky.palette_id = palette_id
	_sky.custom_minimum_size = Vector2(220, 215)
	_sky.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_child(_sky)
	_label(left, "DOT: IN PASS  RING: NEXT AOS  BOX: DISH", 11, "muted")
	_passes = _label(left, "", 13, "text")
	var right := _panel(body, 1.1)
	_label(right, "// TRACK CONTROL", 13, "accent")
	_target = _label(right, "", 14, "text_bright")
	_orientation = _label(right, "", 13, "text")
	right.add_child(HSeparator.new())
	_label(right, "// RECEIVER", 13, "accent")
	_receiver = _label(right, "", 13, "text")
	right.add_child(HSeparator.new())
	_label(right, "// ANTENNA HEATING", 13, "accent")
	_heater = _label(right, "", 13, "text")
	_ice = _label(right, "", 13, "text_bright")
	_ice_bar = ProgressBar.new()
	_ice_bar.custom_minimum_size.y = 12
	_ice_bar.show_percentage = false
	_ice_bar.max_value = 100.0
	_ice_bar.add_theme_stylebox_override("background", Palettes.style(palette_id, "panel_alt", "border"))
	_ice_bar.add_theme_stylebox_override("fill", Palettes.style(palette_id, "active_bg", "accent"))
	right.add_child(_ice_bar)
	_result = _label(self, "COMMAND CHANNEL READY", 13, "muted")
	_result.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS

func _duration(seconds: int) -> String:
	return "%02d:%02d" % [floori(float(seconds) / 60.0), seconds % 60]

func refresh(snapshot: Dictionary) -> void:
	_unit = snapshot.units[terminal_id]
	_sky.refresh(_unit, snapshot.predictions)
	var rows: Array[String] = []
	for contact in snapshot.predictions:
		rows.append("%s   %s %s" % [contact.id, "LOS IN" if contact.visible else "AOS IN",
			_duration(contact.seconds_remaining if contact.visible else contact.seconds_to_start)])
	_passes.text = "\n".join(rows)
	_headline.text = "%s / %s / %s   DATA %s" % [terminal_id, _unit.contact, _unit.motion, _unit.data.state]
	_headline.add_theme_color_override("font_color", Palettes.color(palette_id, "warning" if _unit.motion in ["ICE LOCK", "DRIVE FAULT", "NO CONTROL"] else "text_bright"))
	_target.text = "TARGET %s   AUTO TRACK %s" % [_unit.target if not _unit.target.is_empty() else "--", "ON" if _unit.track_requested else "HOLD"]
	var prediction: Dictionary = _unit.prediction
	var actual := "AZ / EL     -- / --"
	if _unit.azimuth_deg != null:
		actual = "AZ / EL     %06.1f / %05.1f deg" % [_unit.azimuth_deg, _unit.elevation_deg]
	var predicted := "PREDICTED   -- / --"
	if not prediction.is_empty():
		predicted = "%s   %06.1f / %05.1f deg" % ["TRACK POS" if prediction.visible else "NEXT AOS ", prediction.azimuth_deg, prediction.elevation_deg]
	_orientation.text = actual + "\n" + predicted
	var obs: Dictionary = _unit.measurement
	if obs.is_empty():
		_receiver.text = "NO CURRENT RF OBSERVATION"
	elif obs.carrier:
		_receiver.text = "CARRIER   %.1f dBm / SNR %.1f dB\nLOCK      %d/3 s (RX ONLY)" % [obs.signal_dbm, obs.snr_db, _unit.lock_seconds]
	else:
		_receiver.text = "NO CARRIER / NOISE %.1f dBm" % obs.noise_dbm
	_heater.text = "%s / %s\nSUPPLY %.2f / %.2f kW" % [_unit.heater_id, _unit.heater_mode, _unit.heater_kw, _unit.heater_requested_kw]
	_ice_bar.visible = _unit.ice != null
	if _unit.ice == null:
		_ice.text = "ICE / INTERLOCK: NO TELEMETRY"
	else:
		var condition := "ICE RF LOSS" if float(_unit.ice) > 0.55 else "NO ICE RF LOSS"
		_ice.text = "ICE %5.1f%% / %s\nDRIVE %s" % [float(_unit.ice) * 100.0, condition, "INTERLOCKED" if _unit.ice_interlock else "ICE CLEAR"]
		_ice_bar.value = float(_unit.ice) * 100.0

func command_slots() -> Dictionary:
	var slots := {}
	if _unit.is_empty():
		return slots
	if not _unit.track_requested and not _unit.data.active:
		if _unit.target != "ORB-01":
			slots[0] = _command("ORB-01", "target", "ORB-01")
		if _unit.target != "ORB-02":
			slots[1] = _command("ORB-02", "target", "ORB-02")
	if not _unit.target.is_empty():
		slots[2] = _command("HOLD" if _unit.track_requested else "TRACK", "hold" if _unit.track_requested else "track", "")
	if _unit.heater_mode != "OFF":
		slots[3] = _command("HEAT OFF", "heater", "OFF")
	if _unit.heater_mode != "ANTI-ICE":
		slots[4] = _command("ANTI-ICE", "heater", "ANTI-ICE")
	if _unit.heater_mode != "DE-ICE":
		slots[5] = _command("DE-ICE", "heater", "DE-ICE")
	slots[6] = _command("SAT DATA", "data", "")
	return slots

func _command(caption: String, action: String, value: String) -> Dictionary:
	return {"caption": caption, "action": action, "value": value}

func show_result(result: Dictionary) -> void:
	_result.text = result.message
	_result.add_theme_color_override("font_color", Palettes.color(palette_id, "accent" if result.accepted else "warning"))
