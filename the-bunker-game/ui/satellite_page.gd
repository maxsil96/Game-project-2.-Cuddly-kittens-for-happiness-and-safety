extends VBoxContainer
## Predicted sky contacts and measured antenna/receiver state.
const Palettes = preload("res://ui/palettes.gd")
signal shortcut_requested(slot: int)
signal navigation_requested(instrument: String, terminal: String)
signal command_requested(command: Dictionary)
signal slots_changed

class SkyPlot extends Control:
	signal target_requested(id: String)
	const Colors = preload("res://ui/palettes.gd")
	const Geometry = preload("res://simulation/communications/orbital_geometry.gd")
	var register_ids: Array[String] = []
	var trajectory: Array[Dictionary] = []
	var heo_trajectories: Dictionary = {}
	var show_terrain := false:
		set(value):
			if show_terrain != value:
				show_terrain = value
				_sync_grid()
	var _grid_layer: Node2D
	var _grid_key: Array = []
	var palette_id := "amber"
	var unit: Dictionary = {}
	var predictions: Array[Dictionary] = []
	var pending := ""
	var selectable := false
	var long_range := false
	var show_leo := true
	var leo_ids: Array[String] = []
	var _held := ""
	var _generation := 0

	func _ready() -> void:
		_grid_layer = Node2D.new()
		_grid_layer.name = "SkyReferenceGrid"
		_grid_layer.show_behind_parent = true
		add_child(_grid_layer)
		_grid_layer.draw.connect(_draw_grid)
		resized.connect(_sync_grid)
		theme_changed.connect(_sync_grid)
		_sync_grid()

	func _sync_grid() -> void:
		if not is_instance_valid(_grid_layer):
			return
		var key: Array = [size, palette_id, show_terrain, get_theme_default_font()]
		if key != _grid_key:
			_grid_key = key
			_grid_layer.queue_redraw()

	func set_selection(enabled: bool, candidate: String, generation: int) -> void:
		if not enabled or generation != _generation or candidate != pending:
			_held = ""
		_generation = generation
		selectable = enabled
		pending = candidate
		queue_redraw()

	func refresh(terminal: Dictionary, passes: Array[Dictionary]) -> void:
		if terminal.get("target","") != unit.get("target","") or terminal.get("track_requested",false) != unit.get("track_requested",false) or terminal.get("data",{}).get("active",false) != unit.get("data",{}).get("active",false):
			_held = ""
		unit = terminal
		predictions = passes
		queue_redraw()

	func _show_contact(contact: Dictionary) -> bool:
		if long_range and not contact.get("long_range", false):
			return show_leo and contact.id in leo_ids
		return contact.get("long_range", false) or contact.id in register_ids or contact.id == unit.get("target", "") or contact.id == pending

	func _radius() -> float:
		return maxf(1.0, minf(size.x, size.y) * 0.5 - 20.0)

	func _marker_caption(contact: Dictionary) -> String:
		var id: String = contact.id
		return id.get_slice("-", 1) if contact.has("orbital_id") else id

	func _point(azimuth: float, elevation: float, center: Vector2, radius: float) -> Vector2:
		var a := deg_to_rad(azimuth)
		return center + Vector2(sin(a), -cos(a)) * radius * (90.0 - elevation) / 90.0

	# Resolve only unambiguous hits on predicted markers, never the measured
	# dish crosshair. Overlap opens the contact register for explicit disambiguation.
	func _hit(point: Vector2) -> String:
		var radius := _radius()
		var hits: Array[String] = []
		for contact in predictions:
			if bool(contact.get("long_range", false)) != long_range or not _show_contact(contact):
				continue
			var p := _point(contact.azimuth_deg,contact.elevation_deg,size*0.5,radius)
			if p.distance_to(point) <= 13.0:
				hits.append(str(contact.id))
		return hits[0] if hits.size() == 1 else ("AMBIGUOUS" if hits.size() > 1 else "")

	func _gui_input(event: InputEvent) -> void:
		if not event is InputEventMouseButton or event.button_index != MOUSE_BUTTON_LEFT:
			return
		if event.pressed:
			_held = _hit(event.position) if selectable else ""
		else:
			var released := _hit(event.position) if selectable else ""
			var chosen := _held
			_held = ""
			if not chosen.is_empty() and chosen == released:
				target_requested.emit("" if chosen == "AMBIGUOUS" else chosen)
		accept_event()

	func _draw_grid() -> void:
		var radius := _radius()
		var center := size * 0.5
		var border := Colors.color(palette_id, "border")
		var muted := Colors.color(palette_id, "muted")
		var font := get_theme_default_font()
		# Separate directional terrain from the circular antenna floor.
		if show_terrain:
			var terrain_color := Color("#69b9ec") if palette_id == "amber" else Colors.color(palette_id, "alert_advisory")
			var horizon := PackedVector2Array()
			for az in range(0, 361, 3):
				var angle := float(az)
				var elevation := maxf(float(Geometry.MERIDIAN.floor_deg), Geometry.terrain_horizon(angle))
				var inner := _point(angle, elevation, center, radius)
				horizon.append(inner)
				if elevation > float(Geometry.MERIDIAN.floor_deg) + 0.1 and az % 6 == 0:
					_grid_layer.draw_line(_point(angle - 3.0, float(Geometry.MERIDIAN.floor_deg), center, radius), inner, Color(terrain_color, 0.65), 1.0, true)
			_grid_layer.draw_polyline(horizon, terrain_color, 1.0, true)
			var floor_radius := radius * (90.0 - float(Geometry.MERIDIAN.floor_deg)) / 90.0
			for i in range(48):
				_grid_layer.draw_arc(center, floor_radius, TAU * float(i) / 48.0, TAU * (float(i) + 0.55) / 48.0, 3, muted, 1.0, true)
		for elevation in [0.0, 30.0, 60.0]:
			var ring: float = radius * (90.0 - float(elevation)) / 90.0
			_grid_layer.draw_arc(center,ring,0,TAU,64,border,1.0,true)
			_grid_layer.draw_string(font,center+Vector2(4,-ring+11),"%d°" % int(elevation),HORIZONTAL_ALIGNMENT_LEFT,-1,9,muted)
		_grid_layer.draw_line(center - Vector2(radius, 0), center + Vector2(radius, 0), border)
		_grid_layer.draw_line(center - Vector2(0, radius), center + Vector2(0, radius), border)
		_grid_layer.draw_string(font, center + Vector2(-5, -radius - 7), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, muted)
		_grid_layer.draw_string(font, center + Vector2(radius + 7, 5), "E", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, muted)
		_grid_layer.draw_string(font, center + Vector2(-5, radius + 17), "S", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, muted)
		_grid_layer.draw_string(font, center + Vector2(-radius - 17, 5), "W", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, muted)

	func _draw() -> void:
		var radius := _radius()
		var center := size * 0.5
		var muted := Colors.color(palette_id, "muted")
		var accent := Colors.color(palette_id, "accent")
		var bright := Colors.color(palette_id, "text_bright")
		var font := get_theme_default_font()
		# Thin dotted HEO pass traces remain secondary to the selected LEO track.
		for points in heo_trajectories.values():
			for i in range(1, points.size(), 3):
				var a: Dictionary = points[i - 1]
				var b: Dictionary = points[i]
				draw_line(_point(a.azimuth_deg, a.elevation_deg, center, radius),
					_point(b.azimuth_deg, b.elevation_deg, center, radius), muted, 1.0, true)
		for i in range(1, trajectory.size()):
			if i % 2 == 1:
				var a: Dictionary = trajectory[i - 1]
				var b: Dictionary = trajectory[i]
				draw_line(_point(a.azimuth_deg, a.elevation_deg, center, radius),
					_point(b.azimuth_deg, b.elevation_deg, center, radius), accent, 1.1, true)
		for contact in predictions:
			if not _show_contact(contact):
				continue
			var p := _point(contact.azimuth_deg, contact.elevation_deg, center, radius)
			var color := accent if contact.id == unit.get("target", "") else muted
			if contact.get("long_range", false):
				# Larger diamond: HEO class is readable without relying on palette.
				var diamond := PackedVector2Array([p + Vector2(0, -8), p + Vector2(8, 0), p + Vector2(0, 8), p + Vector2(-8, 0)])
				color = bright if contact.visible else muted
				if contact.visible:
					draw_colored_polygon(diamond, color)
				diamond.append(diamond[0])
				draw_polyline(diamond, color, 1.5, true)
			elif contact.visible:
				draw_circle(p, 4.0, color)
			else:
				draw_arc(p, 5.0, 0, TAU, 12, color, 1.0, true)
			if contact.id == unit.get("target",""):
				draw_arc(p,12 if contact.get("long_range", false) else 9,0,TAU,24,accent,1.2,true)
			if contact.id == pending:
				draw_rect(Rect2(p-Vector2(12,12),Vector2(24,24)),bright,false,1.0)
			var caption := _marker_caption(contact)
			var label_width := font.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
			var gap := 10.0 if contact.get("long_range", false) else 7.0
			var label_pos := p + Vector2(gap, -5)
			if p.x > center.x:
				label_pos.x = p.x - gap - label_width
			draw_string(font, label_pos, caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, color)
		if unit.get("azimuth_deg") != null and unit.get("elevation_deg") != null:
			var actual := _point(unit.azimuth_deg, unit.elevation_deg, center, radius)
			draw_rect(Rect2(actual - Vector2(6, 6), Vector2(12, 12)), bright, false, 2.0)
			draw_line(actual - Vector2(10, 0), actual + Vector2(10, 0), bright)
			draw_line(actual - Vector2(0, 10), actual + Vector2(0, 10), bright)

var palette_id: String
var terminal_id: String
var _nav_buttons: Dictionary = {}
var _unit: Dictionary = {}
var _pair: Dictionary = {}
var _long_range := false
var _mode_button: Button
var _mode_status: Label
var _role_button: Button
var _leo_toggle: Button
var show_leo := true
var _partner: Label
var _headline: Label
var _rack_box: Button
var _terminal_box: Button
var _orb_box: Button
var _local_wire: Label
var _remote_wire: Label
var _sky: SkyPlot
var _passes: Label
var _target: Label
var _orientation: Label
var _receiver: Label
var _heater: Label
var _ice: Label
var _ice_bar: ProgressBar
var _result: Label
var _predictions: Array[Dictionary] = []
var _target_preview := false
var _rack_preview := false
var _rack_conditions: Dictionary = {}
var _choice_heading: Label
var _original_target := ""
var _candidate := ""
var _choice_ids: Array[String] = []
var _preview_generation := 0
var _target_rows: Array[Button] = []
var _normal_readings: VBoxContainer
var _selection_overlay: Control
var _choice_status: Label
var _apply: Button
var _cancel: Button
var _track_button: Button
var _session_button: Button
var _heat_buttons: Array[Button] = []
const SMART_ROWS := 5
var _smart_ids: Array[String] = []
var _smart_rows: Array[Button] = []
var _smart_heading: Label
var _smart_status: Label
var _smart_cancel: Button
var _forecast: Callable
var _now := 0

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
	stack.add_theme_constant_override("separation", 2)
	panel.add_child(stack)
	return stack

func _path_box(parent: Control, tooltip: String) -> Button:
	var button := Button.new()
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.custom_minimum_size = Vector2(110, 36)
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_size_override("font_size", 13)
	button.tooltip_text = tooltip
	parent.add_child(button)
	return button

# Immutable variants are bounded by authored roles and margins.
var _register_styles: Dictionary = {}

func _register_style(fill: String, border: String, vertical: bool = false, horizontal: bool = false) -> StyleBoxFlat:
	var key := [palette_id, fill, border, vertical, horizontal]
	if not _register_styles.has(key):
		var style := Palettes.style(palette_id, fill, border)
		if vertical:
			style.content_margin_top = 2
			style.content_margin_bottom = 2
		if horizontal:
			style.content_margin_left = 3
			style.content_margin_right = 3
		_register_styles[key] = style
	return _register_styles[key]

func _path_status(button: Button, name: String, status: String, role: String) -> void:
	button.text = name + "\n" + status
	button.add_theme_color_override("font_color", Palettes.color(palette_id, role))
	button.add_theme_color_override("font_disabled_color", Palettes.color(palette_id, role))
	var style := _register_style("panel", "accent" if role == "accent" else "border")
	if not button.has_theme_stylebox_override("normal") or button.get_theme_stylebox("normal") != style:
		button.add_theme_stylebox_override("normal", style)
		button.add_theme_stylebox_override("disabled", style)

func _navigation_strip(active: String) -> void:
	var nav := HBoxContainer.new()
	nav.add_theme_constant_override("separation",4)
	add_child(nav)
	for item in [["COMMS","communications"],["SAT CTRL","satellite"],["SAT DATA","satellite_data"],["CATALOGUE","catalogue"]]:
		var button := Button.new()
		button.text = item[0]
		button.focus_mode = Control.FOCUS_NONE
		button.add_theme_font_size_override("font_size",12)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.disabled = item[1] == active
		button.add_theme_stylebox_override("disabled",Palettes.style(palette_id,"active_bg","accent"))
		button.add_theme_color_override("font_disabled_color",Palettes.color(palette_id,"text_bright"))
		button.pressed.connect(_navigate.bind(str(item[1]),terminal_id))
		_nav_buttons[item[1]] = button
		nav.add_child(button)
	nav.add_child(VSeparator.new())
	for id in ["SAT-01","SAT-02"]:
		var button := Button.new()
		button.text = id
		button.focus_mode = Control.FOCUS_NONE
		button.add_theme_font_size_override("font_size",12)
		button.disabled = id == terminal_id
		button.add_theme_stylebox_override("disabled",Palettes.style(palette_id,"active_bg","accent"))
		button.add_theme_color_override("font_disabled_color",Palettes.color(palette_id,"text_bright"))
		button.pressed.connect(_navigate.bind(active,id))
		_nav_buttons[id] = button
		nav.add_child(button)

func _navigate(instrument: String, id: String) -> void:
	navigation_requested.emit(instrument,id)

func _ready() -> void:
	add_theme_constant_override("separation", 3)
	_navigation_strip("satellite")
	var path := HBoxContainer.new()
	path.add_theme_constant_override("separation", 3)
	add_child(path)
	_rack_box = _path_box(path, "Open processor selection register. Drop active session first.")
	_rack_box.pressed.connect(_open_rack)
	_local_wire = _label(path, "----", 14, "muted")
	_terminal_box = _path_box(path, "Open satellite data terminal")
	_terminal_box.pressed.connect(_navigate.bind("satellite_data",terminal_id))
	_remote_wire = _label(path, "----", 14, "muted")
	_orb_box = _path_box(path, "Open target selection register")
	_orb_box.pressed.connect(_target_shortcut)
	add_child(HSeparator.new())
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 10)
	add_child(body)
	var left := _panel(body, 1.45)
	_sky = SkyPlot.new()
	_sky.palette_id = palette_id
	_sky.custom_minimum_size = Vector2(250, 155)
	_sky.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_child(_sky)
	_sky.target_requested.connect(_sky_target)
	var register := _panel(body, 0.72)
	_smart_heading = _label(register, "// CONTACT REGISTER", 12, "accent")
	for i in range(SMART_ROWS):
		var row := _control(register)
		row.alignment = HORIZONTAL_ALIGNMENT_LEFT
		row.custom_minimum_size = Vector2(158, 25)
		_smart_rows.append(row)
	_passes = _label(register, "", 11, "muted")
	_passes.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var register_space := Control.new()
	register_space.size_flags_vertical = Control.SIZE_EXPAND_FILL
	register.add_child(register_space)
	_mode_status = _label(register, "", 11, "text_bright")
	_mode_status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_mode_button = _control(register)
	_partner = _label(register, "", 11, "muted")
	_partner.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_role_button = _control(register)
	_leo_toggle = _control(register)
	_leo_toggle.hide()
	_smart_status = _label(register, "", 11, "text_bright")
	var target_actions := HBoxContainer.new()
	target_actions.add_theme_constant_override("separation", 3)
	register.add_child(target_actions)
	_smart_cancel = _control(target_actions)
	var right := _panel(body, 1.1)
	_normal_readings = right
	_label(right, "// TRACK CONTROL", 13, "accent")
	_target = _label(right, "", 12, "text_bright")
	_orientation = _label(right, "", 12, "text")
	var track_actions := HBoxContainer.new()
	track_actions.add_theme_constant_override("separation", 3)
	right.add_child(track_actions)
	_track_button = _control(track_actions)
	_session_button = _control(track_actions)
	right.add_child(HSeparator.new())
	_label(right, "// RECEIVER", 13, "accent")
	_receiver = _label(right, "", 12, "text")
	right.add_child(HSeparator.new())
	_label(right, "// ANTENNA HEATING", 13, "accent")
	_heater = _label(right, "", 12, "text")
	var heaters := HBoxContainer.new()
	heaters.add_theme_constant_override("separation",3)
	right.add_child(heaters)
	for i in range(3):
		_heat_buttons.append(_control(heaters))
	_ice = _label(right, "", 12, "text_bright")
	_ice_bar = ProgressBar.new()
	_ice_bar.custom_minimum_size.y = 12
	_ice_bar.show_percentage = false
	_ice_bar.max_value = 100.0
	_ice_bar.add_theme_stylebox_override("background", Palettes.style(palette_id, "panel_alt", "border"))
	_ice_bar.add_theme_stylebox_override("fill", Palettes.style(palette_id, "active_bg", "accent"))
	right.add_child(_ice_bar)
	_build_target_register(right.get_parent())
	var footer := HBoxContainer.new()
	add_child(footer)
	_headline = _label(footer, "", 13, "text_bright")
	_headline.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_headline.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	footer.add_child(VSeparator.new())
	_result = _label(footer, "COMMAND CHANNEL READY", 13, "muted")
	_result.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_result.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS

# A plain overlay contributes no minimum size. The normal readout stack
# stays in the layout (transparent and its controls disabled during rack selection),
# so opening the processor register cannot resize or shift the sky plot.
func _build_target_register(panel: Control) -> void:
	_selection_overlay = Control.new()
	_selection_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.add_child(_selection_overlay)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation",4)
	_selection_overlay.add_child(stack)
	stack.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_choice_heading = _label(stack,"// PROCESSOR SELECT",13,"accent")
	_choice_status = _label(stack,"",12,"text_bright")
	stack.add_child(HSeparator.new())
	for i in range(3):
		var row := _control(stack)
		row.alignment = HORIZONTAL_ALIGNMENT_LEFT
		row.custom_minimum_size.y = 25
		_target_rows.append(row)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stack.add_child(spacer)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation",4)
	stack.add_child(actions)
	_apply = _control(actions)
	_cancel = _control(actions)
	_selection_overlay.hide()

func _duration(seconds: int) -> String:
	return "%02d:%02d" % [floori(float(seconds) / 60.0), seconds % 60]

func _control(parent: Control) -> Button:
	var button := Button.new()
	button.focus_mode = Control.FOCUS_NONE
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.clip_text = true
	button.add_theme_font_size_override("font_size",11)
	parent.add_child(button)
	for role in ["normal","pressed","hover","disabled"]:
		var style := button.get_theme_stylebox(role).duplicate() as StyleBox
		style.content_margin_top = 2
		style.content_margin_bottom = 2
		style.content_margin_left = 3
		style.content_margin_right = 3
		button.add_theme_stylebox_override(role,style)
	button.button_down.connect(_capture_control.bind(button))
	button.pressed.connect(_release_control.bind(button))
	return button

func _capture_control(button: Button) -> void:
	button.set_meta("held",button.get_meta("command",{}).duplicate(true))
	button.set_meta("generation",_preview_generation)

func _release_control(button: Button) -> void:
	var cmd: Dictionary = button.get_meta("held",{})
	if button.has_meta("held"):
		button.remove_meta("held")
	if not button.is_visible_in_tree() or button.disabled or cmd.is_empty() or cmd != button.get_meta("command",{}) or button.get_meta("generation",-1) != _preview_generation:
		return
	execute_command(cmd)

func _set_button(button: Button, caption: String, action: String, value: String, enabled: bool) -> void:
	var command := _command("", action, value)
	if button.has_meta("held") and (not enabled or button.get_meta("held") != command):
		button.remove_meta("held")
	button.text = caption
	button.disabled = not enabled
	button.set_meta("command", command)

func _preview_active() -> bool:
	return _target_preview or _rack_preview

func _rack_value(id: String) -> String:
	return "" if id == "UNASSIGNED" else id

func _open_rack() -> void:
	if _unit.is_empty() or _unit.data.active or _preview_active():
		return
	_rack_preview = true
	_choice_ids.assign(["NET-01","NET-02","UNASSIGNED"])
	_original_target = _unit.data.rack if not _unit.data.rack.is_empty() else "UNASSIGNED"
	_candidate = _original_target
	_preview_generation += 1
	_update_controls()
	slots_changed.emit()

func _target_allowed() -> bool:
	return not _unit.is_empty() and not _unit.track_requested and not _unit.data.active

func _directory() -> Array[String]:
	var ids: Array[String] = []
	for prediction in _predictions:
		ids.append(str(prediction.id))
	return ids

func _preview_valid() -> bool:
	if _rack_preview:
		return not _unit.is_empty() and not _unit.data.active and _unit.data.rack == _rack_value(_original_target)
	return _target_preview and _target_allowed() and _unit.target == _original_target and _directory() == _choice_ids

func _target_shortcut() -> void:
	_open_target("")

func _sky_target(id: String) -> void:
	_confirm_contact(id)

# Same two deliberate activations for sky, list and contextual selection.
# No timer: touch and physical softkeys may confirm at their own pace.
func _confirm_contact(id: String) -> void:
	if _rack_preview or not _target_allowed():
		return
	if not _target_preview:
		_open_target(id)
	elif not id.is_empty() and _preview_valid() and id in _choice_ids:
		if id != _candidate:
			_pick_target(id)
			return
		var changed: bool = id != _original_target
		cancel_preview()
		if changed:
			command_requested.emit(_command("", "target", id))

func _open_target(id: String) -> void:
	if not _target_allowed() or _preview_active():
		return
	_choice_ids = _directory()
	if _choice_ids.is_empty():
		return
	_target_preview = true
	_original_target = _unit.target
	_candidate = id if id in _choice_ids else _original_target
	_preview_generation += 1
	_update_controls()
	slots_changed.emit()

func cancel_preview() -> bool:
	if not _preview_active():
		return false
	_target_preview = false
	_rack_preview = false
	_candidate = ""
	_original_target = ""
	_choice_ids.clear()
	_sky._held = ""
	_preview_generation += 1
	_update_controls()
	slots_changed.emit()
	return true

func _pick_target(id: String) -> void:
	if not _preview_valid() or id not in _choice_ids:
		return
	if _candidate != id:
		_candidate = id
		_preview_generation += 1
		_update_controls()
		slots_changed.emit()

func execute_command(cmd: Dictionary) -> void:
	match cmd.action:
		"leo_overlay":
			if _long_range:
				show_leo = cmd.value == "ON"
				_sky.show_leo = show_leo
				_update_leo_toggle()
				_sky.queue_redraw()
		"smart_pick":
			_confirm_contact(cmd.value)
		"target_pick":
			if _rack_preview:
				_pick_target(cmd.value)
			else:
				_confirm_contact(cmd.value)
		"target_apply":
			# APPLY remains for processor assignment only.
			if _rack_preview and _preview_valid() and cmd.value == _candidate and _candidate in _choice_ids and _candidate != _original_target:
				var value := _rack_value(_candidate)
				cancel_preview()
				command_requested.emit(_command("", "rack", value))
		"cancel":
			cancel_preview()
		_:
			if not _preview_active():
				command_requested.emit(cmd)

# Pin configured target, prioritize visible duration and closest AOS.
static func smart_ids(predictions: Array[Dictionary], target: String, limit: int = SMART_ROWS) -> Array[String]:
	var sorted := predictions.duplicate()
	sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a.id == b.id:
			return false
		if a.id == target or b.id == target:
			return a.id == target
		if a.visible != b.visible:
			return a.visible
		var at: int = a.seconds_remaining if a.visible else a.seconds_to_start
		var bt: int = b.seconds_remaining if b.visible else b.seconds_to_start
		if at == bt:
			return String(a.id) < String(b.id)
		return at > bt if a.visible else at < bt)
	var result: Array[String] = []
	for contact in sorted.slice(0, limit):
		result.append(String(contact.id))
	return result

func _refresh_smart() -> void:
	if not _target_preview:
		_smart_ids = smart_ids(_predictions, _unit.target)
	var visible := 0
	var by_id := {}
	for contact in _predictions:
		by_id[contact.id] = contact
		if contact.visible:
			visible += 1
	_smart_heading.text = ("HEO " if _long_range else "") + ("CONTACTS %02d/%02d" % [visible, _predictions.size()])
	for i in range(_smart_rows.size()):
		var row := _smart_rows[i]
		var id: String = _smart_ids[i] if i < _smart_ids.size() else ""
		var contact: Dictionary = by_id.get(id, {})
		row.visible = not _long_range or i < _smart_ids.size()
		if contact.is_empty():
			_set_button(row, "--", "smart_pick", "", false)
			continue
		var mark := "*" if id == _unit.target else (">" if id == _candidate else " ")
		var timing := _duration(contact.seconds_remaining if contact.visible else contact.seconds_to_start)
		_set_button(row, "%s%s %s %s" % [mark, id, "LOS" if contact.visible else "AOS", timing],
			"smart_pick", id, _target_allowed() and not _rack_preview)
		var style := _register_style("active_bg" if id == _unit.target or id == _candidate else "panel", "accent" if id == _unit.target or id == _candidate else "border", true, true)
		if not row.has_theme_stylebox_override("normal") or row.get_theme_stylebox("normal") != style:
			row.add_theme_stylebox_override("normal", style)
			row.add_theme_stylebox_override("disabled", style)
		row.add_theme_color_override("font_disabled_color", Palettes.color(palette_id, "text" if id != _unit.target else "text_bright"))
	_smart_status.text = "RESELECT %s" % (_candidate if not _candidate.is_empty() else "CONTACT") if _target_preview else ("DROP FIRST" if _unit.data.active else ("HOLD FIRST" if _unit.track_requested else "SELECT TWICE"))
	_smart_status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_smart_cancel.visible = _target_preview
	_set_button(_smart_cancel,"CANCEL","cancel","",_target_preview)
	_sky.register_ids = _smart_ids.duplicate()
	_sky.show_terrain = not _sky.predictions.is_empty() and _sky.predictions[0].has("orbital_id")
	_sky.trajectory.clear()
	_sky.heo_trajectories.clear()
	if _forecast.is_valid():
		for contact in _sky.predictions:
			if contact.get("long_range", false) and contact.id != (_candidate if _target_preview and not _candidate.is_empty() else _unit.target):
				_sky.heo_trajectories[contact.id] = _forecast.call(contact.id, _now)
	var target: String = _candidate if _target_preview and not _candidate.is_empty() else _unit.target
	if _forecast.is_valid() and not target.is_empty():
		_sky.trajectory.assign(_forecast.call(target, _now))
	_sky.queue_redraw()

func _update_leo_toggle() -> void:
	_leo_toggle.visible = _long_range
	_set_button(_leo_toggle, "LEO DISPLAY: ON" if show_leo else "LEO DISPLAY: OFF", "leo_overlay", "OFF" if show_leo else "ON", _long_range)
	_leo_toggle.tooltip_text = "Show or hide secondary LEO predictions; only HEO targets are selectable in LONG RANGE."

func _update_controls() -> void:
	if _unit.is_empty():
		return
	_refresh_smart()
	_mode_status.text = "MODE: " + ("LONG RANGE" if _long_range else "STANDARD")
	var blocker: String = _pair.get("mode_blocker", "")
	_mode_status.tooltip_text = blocker
	_set_button(_mode_button, ("SET STANDARD" if _long_range else "SET LONG RANGE") if blocker.is_empty() else blocker, "mode", "STANDARD" if _long_range else "LONG RANGE", not _preview_active() and blocker.is_empty())
	_mode_button.tooltip_text = "Reconfigure both satellite terminals. Both must be held and disconnected."
	_update_leo_toggle()
	_role_button.visible = _long_range
	_partner.visible = _long_range
	if _long_range:
		_set_button(_role_button, "SWAP TX / RX", "tx", String(_pair.rx), not _preview_active() and bool(_pair.can_swap))
	_sky.set_selection(_target_allowed() and not _rack_preview,_candidate if _target_preview else "",_preview_generation)
	_orb_box.disabled = not _target_allowed() or _preview_active()
	_rack_box.disabled = _unit.data.active or _preview_active()
	_set_button(_track_button,"HOLD" if _unit.track_requested else "TRACK","hold" if _unit.track_requested else "track","",not _preview_active() and not _unit.target.is_empty())
	var data: Dictionary = _unit.data
	_set_button(_session_button, "DROP" if data.active else "CONNECT", "disconnect" if data.active else "connect", "", not _preview_active() and (data.active or data.can_connect))
	_session_button.tooltip_text = "Drop active session" if data.active else ("Connect selected target" if data.can_connect else "Requires assigned ready processor and RF readiness; see SAT DATA")
	for i in range(3):
		var mode: String = ["OFF","ANTI-ICE","DE-ICE"][i]
		var chosen: bool = _unit.heater_mode == mode
		var b := _heat_buttons[i]
		_set_button(b,mode,"heater",mode,not _preview_active() and not chosen)
		var style := _register_style("active_bg" if chosen else "background","accent" if chosen else "border", true)
		if not b.has_theme_stylebox_override("disabled") or b.get_theme_stylebox("disabled") != style:
			b.add_theme_stylebox_override("disabled",style)
		b.add_theme_color_override("font_disabled_color",Palettes.color(palette_id,"text_bright" if chosen else "muted"))
	_normal_readings.modulate.a = 0.0 if _rack_preview else 1.0
	_selection_overlay.visible = _rack_preview
	if not _rack_preview:
		return
	_choice_status.text = "CURRENT %s\nPENDING %s" % [_original_target if not _original_target.is_empty() else "--",_candidate if not _candidate.is_empty() else "--"]
	for i in range(_target_rows.size()):
		var row := _target_rows[i]
		row.visible = i < _choice_ids.size()
		if not row.visible:
			continue
		var id := _choice_ids[i]
		var caption := id
		if _rack_preview and id != "UNASSIGNED":
			caption += " / "+str(_rack_conditions.get(id,"--"))
		_set_button(row,("> " if id == _candidate else "  ")+caption+(" *" if id == _original_target else ""),"target_pick",id,true)
		var style := _register_style("active_bg" if id == _candidate else "panel","accent" if id == _candidate else "border", true)
		if not row.has_theme_stylebox_override("normal") or row.get_theme_stylebox("normal") != style:
			row.add_theme_stylebox_override("normal",style)
	_set_button(_apply,"APPLY","target_apply",_candidate,not _candidate.is_empty() and _candidate != _original_target)
	_set_button(_cancel,"CANCEL","cancel","",true)


func _refresh_path(operation: String) -> void:
	var data: Dictionary = _unit.data
	var rack_status := "UNASSIGNED" if data.rack.is_empty() else ("NOT READY" if not data.rack_ready else ("IN USE" if data.active else ("AVAILABLE" if data.rack_free else "RESERVED ELSEWHERE")))
	_rack_box.disabled = data.active
	_path_status(_rack_box, data.rack if not data.rack.is_empty() else "NET --", rack_status, "accent" if data.rack_ready and data.rack_free else ("muted" if data.rack.is_empty() else "warning"))
	_path_status(_terminal_box, terminal_id + (" / " + String(_unit.role) if _long_range else ""), operation, "accent" if operation == "READY" else ("warning" if operation in ["DEGRADED", "FAULT", "UNPOWERED"] else "muted"))
	_orb_box.disabled = _unit.track_requested or data.active
	var contact_status: String = data.state if data.state in ["REGISTERING", "LINKED"] else _unit.contact
	_path_status(_orb_box, _unit.target if not _unit.target.is_empty() else "ORB --", contact_status, "accent" if contact_status in ["LOCKED", "LINKED", "REGISTERING", "ACQUIRING", "CARRIER"] else "muted")
	_local_wire.text = "----" if data.active else ("- - " if not data.rack.is_empty() else "  --")
	_local_wire.add_theme_color_override("font_color", Palettes.color(palette_id, "accent" if data.active else "muted"))
	_remote_wire.text = "<-->" if data.state == "LINKED" else ("<---" if _unit.measurement.get("carrier", false) else "- - ")
	_remote_wire.add_theme_color_override("font_color", Palettes.color(palette_id, "accent" if data.state == "LINKED" or _unit.measurement.get("carrier", false) else "muted"))

func refresh(snapshot: Dictionary, operation: String, rack_conditions: Dictionary = {}, now: int = 0, forecast: Callable = Callable()) -> void:
	_now = now
	_forecast = forecast
	_rack_conditions = rack_conditions
	var was_long_range := _long_range
	var previous_tx: String = _pair.get("tx", "")
	_pair = snapshot.get("long_range", {})
	_long_range = _pair.get("mode", "STANDARD") == "LONG RANGE"
	_unit = snapshot.units[terminal_id].duplicate(true)
	if _long_range:
		_unit.data = _pair.data
		var other_id := "SAT-02" if terminal_id == "SAT-01" else "SAT-01"
		var other: Dictionary = snapshot.units[other_id]
		_partner.text = "%s %s / %s" % [other_id, other.role, other.contact]
		_partner.tooltip_text = "%s / %s" % [_partner.text, other.motion]
	_predictions.clear()
	var leo_predictions: Array[Dictionary] = []
	for prediction in snapshot.predictions:
		if bool(prediction.get("long_range", false)) == _long_range:
			_predictions.append(prediction)
		if _long_range and not prediction.get("long_range", false):
			leo_predictions.append(prediction)
	_sky.leo_ids = smart_ids(leo_predictions, "")
	_sky.show_leo = show_leo
	_sky.long_range = _long_range
	if was_long_range != _long_range or (_long_range and previous_tx != _pair.tx):
		_preview_generation += 1
		_sky._held = ""
		if _preview_active():
			cancel_preview()
	_refresh_path(operation)
	_sky.refresh(_unit, snapshot.predictions)
	var rows: Array[String] = []
	var contacts: Array = _predictions.duplicate()
	if contacts.size() > 2:
		contacts.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			if a.visible != b.visible:
				return a.visible
			return int(a.seconds_remaining if a.visible else a.seconds_to_start) < int(b.seconds_remaining if b.visible else b.seconds_to_start))
	for contact in contacts.slice(0, 3):
		rows.append("%s   %s %s" % [contact.id, "LOS IN" if contact.visible else "AOS IN",
			_duration(contact.seconds_remaining if contact.visible else contact.seconds_to_start)])
	_passes.text = "\n".join(rows) if contacts.size() <= 2 else "/// TERRAIN / -- 10° FLOOR"
	for contact in _sky.predictions:
		if contact.get("long_range", false):
			_passes.text += "\nDIAMOND HEO / CIRCLE LEO" if _long_range else "\nCIRCLE LEO / DIAMOND HEO\nHEO PREDICTION ONLY"
			break
	_headline.text = "%s / %s / %s   DATA %s" % [terminal_id + (" " + String(_unit.role) if _long_range else ""), _unit.contact, _unit.motion, _unit.data.state]
	_headline.add_theme_color_override("font_color", Palettes.color(palette_id, "warning" if _unit.motion in ["ICE LOCK", "DRIVE FAULT", "NO CONTROL"] else "text_bright"))
	_target.text = "%s %s / %s" % ["PAIR" if _long_range else "TARGET", _unit.target if not _unit.target.is_empty() else "--", "AUTO TRACK" if _unit.track_requested else "HOLD"]
	if _unit.data.active:
		_target.text += " / DROP FIRST"
	elif _unit.track_requested:
		_target.text += " / HOLD FIRST"
	var prediction: Dictionary = _unit.prediction
	var actual := "AZ / EL     -- / --"
	if _unit.azimuth_deg != null:
		actual = "AZ / EL     %06.1f / %05.1f deg" % [_unit.azimuth_deg, _unit.elevation_deg]
	var predicted := "PREDICTED   -- / --"
	if not prediction.is_empty():
		predicted = "%s   %06.1f / %05.1f deg" % ["TRACK POS" if prediction.visible else "NEXT AOS ", prediction.azimuth_deg, prediction.elevation_deg]
	_orientation.text = actual + "\n" + predicted
	var obs: Dictionary = _unit.measurement
	if _long_range and _unit.role == "TX":
		_receiver.text = "TX / " + String(_unit.contact) + "\nNO RX MEASUREMENT"
	elif obs.is_empty():
		_receiver.text = "NO CURRENT RF OBSERVATION"
	elif obs.carrier:
		_receiver.text = "RX %.1f dBm / NOISE %.1f dBm\nSNR %.1f dB / LOCK %d/3 s" % [obs.signal_dbm,obs.noise_dbm,obs.snr_db,_unit.lock_seconds]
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
	if _preview_active() and not _preview_valid():
		cancel_preview()
	_update_controls()

func command_slots() -> Dictionary:
	var slots := {}
	if _unit.is_empty():
		return slots
	if _rack_preview:
		slots[7] = _command("CANCEL","cancel","")
		for i in range(3):
			slots[i] = _command(_choice_ids[i],"target_pick",_choice_ids[i])
		if _candidate != _original_target:
			slots[3] = _command("APPLY","target_apply",_candidate)
		return slots
	if _target_preview:
		slots[7] = _command("CANCEL","cancel","")
		for i in range(_smart_ids.size()):
			slots[i] = _command(_smart_ids[i],"target_pick",_smart_ids[i])
		return slots
	if not _unit.track_requested and not _unit.data.active:
		var ids := _directory()
		for i in range(mini(2,ids.size())):
			if _unit.target != ids[i]:
				slots[i] = _command(ids[i],"target",ids[i])
	if not _unit.target.is_empty():
		slots[2] = _command("HOLD" if _unit.track_requested else "TRACK", "hold" if _unit.track_requested else "track", "")
	if _unit.heater_mode != "OFF":
		slots[3] = _command("HEAT OFF", "heater", "OFF")
	if _unit.heater_mode != "ANTI-ICE":
		slots[4] = _command("ANTI-ICE", "heater", "ANTI-ICE")
	if _unit.heater_mode != "DE-ICE":
		slots[5] = _command("DE-ICE", "heater", "DE-ICE")
	# Keep the established SAT DATA navigation key available. When the
	# target-selection position is free, also offer the session shortcut.
	if not slots.has(0):
		if _unit.data.active:
			slots[0] = _command("DROP", "disconnect", "")
		elif _unit.data.can_connect:
			slots[0] = _command("CONNECT", "connect", "")
	slots[6] = _command("SAT DATA", "data", "")
	slots[9] = _command("CATALOGUE", "catalogue", "")
	if not _unit.data.active:
		slots[8] = _command("NET", "rack", "NET-02" if _unit.data.rack == "NET-01" else "NET-01")
	return slots

func _command(caption: String, action: String, value: String) -> Dictionary:
	var command := {"caption": caption, "action": action, "value": value}
	# Include ownership context in held controls, even when a rack/target
	# caption happens to be identical across mode or role changes.
	var binding: Array = [_long_range]
	if _long_range:
		binding.append(_pair.get("tx", ""))
	if action in ["track", "hold", "target", "smart_pick"] or (action in ["target_pick", "target_apply"] and not _rack_preview):
		binding.append(_unit.get("target", ""))
		if action == "smart_pick" or (action == "target_pick" and not _rack_preview):
			binding.append(_preview_generation)
	elif action in ["connect", "disconnect"]:
		binding.append(_unit.get("target", ""))
		binding.append(_unit.get("data", {}).get("rack", ""))
	elif action == "rack" or (action in ["target_pick", "target_apply"] and _rack_preview):
		binding.append(_unit.get("data", {}).get("rack", ""))
	elif action == "heater":
		binding = [terminal_id, _unit.get("heater_mode", "")]
	command["binding"] = binding
	return command

func show_result(result: Dictionary) -> void:
	_result.text = result.message
	_result.add_theme_color_override("font_color", Palettes.color(palette_id, "accent" if result.accepted else "warning"))
