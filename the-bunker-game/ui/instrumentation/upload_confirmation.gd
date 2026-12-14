extends ColorRect
## Shared software confirmation; detached preview only, no route search or model authority.
signal confirmed
signal canceled
const Palettes = preload("res://ui/palettes.gd")
const Capacity = preload("res://ui/instrumentation/route_capacity.gd")
const CommandButton = preload("res://ui/command_button.gd")
const DESIGN_EXTENT := Vector2(480,300)
const EDGE_CLEARANCE := 8.0
const MAX_INTERMEDIATE_NODES := 6
var palette_id: String
var preview: Dictionary = {}
var _panel: Panel
var _body: VBoxContainer
var _fit_pending := false
var _identity: Label
var _recipient: Label
var _name: Label
var _payload: Label
var _route_heading: Label
var _route: Control
var _route_nodes: Array[String] = []
var _rate: Label
var _limit: Label
var _estimate: Label
var _rtt: Label
var _lamps: Control
var _states: Array = [0,0,0]
var _confirm: CommandButton
var _cancel: CommandButton

func _init(palette: String) -> void:
	palette_id = palette
	color = Color(0,0,0,0.40)
	mouse_filter = Control.MOUSE_FILTER_STOP

func _label(parent: Control, caption: String, pixels: int, role: String, wrap: bool = false) -> Label:
	var label := Label.new()
	label.text = caption
	label.add_theme_font_size_override("font_size",pixels)
	label.add_theme_color_override("font_color",Palettes.color(palette_id,role))
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if wrap else TextServer.AUTOWRAP_OFF
	label.clip_text = not wrap
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(label)
	return label

func _stack(parent: Control, separation: int = 0) -> VBoxContainer:
	var stack := VBoxContainer.new()
	stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stack.add_theme_constant_override("separation",separation)
	parent.add_child(stack)
	return stack

func _flat_style(fill: String, border: String) -> StyleBoxFlat:
	var style := Palettes.style(palette_id,fill,border)
	style.content_margin_left = 4
	style.content_margin_right = 4
	style.content_margin_top = 1
	style.content_margin_bottom = 1
	return style

func _button(parent: Control, caption: String, primary: bool) -> CommandButton:
	var button := CommandButton.new()
	button.text = caption
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.custom_minimum_size.y = 26
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.clip_text = true
	button.add_theme_font_size_override("font_size",13)
	button.add_theme_stylebox_override("normal",_flat_style("panel_alt" if primary else "panel","border_bright" if primary else "border"))
	button.add_theme_stylebox_override("hover",_flat_style("active_bg","border_bright"))
	button.add_theme_stylebox_override("pressed",_flat_style("active_bg","accent"))
	button.add_theme_stylebox_override("hover_pressed",_flat_style("active_bg","text_bright"))
	button.add_theme_stylebox_override("disabled",_flat_style("background","border"))
	button.add_theme_color_override("font_color",Palettes.color(palette_id,"text_bright" if primary else "text"))
	for role in ["font_hover_color","font_pressed_color","font_hover_pressed_color","font_focus_color"]:
		button.add_theme_color_override(role,Palettes.color(palette_id,"text_bright"))
	button.add_theme_color_override("font_disabled_color",Palettes.color(palette_id,"muted"))
	parent.add_child(button)
	return button

func _metric(parent: Control, caption: String, separator: bool) -> Label:
	if separator:
		parent.add_child(VSeparator.new())
	var cell := _stack(parent,1)
	_label(cell,caption,10,"muted")
	return _label(cell,"",18,"text_bright")

# Compact display projection only. Keep both endpoints, and treat satellites
# and relays alike as intermediate hops. The original preview is never edited.
static func route_display_nodes(path_nodes: Array, target: String) -> Array[String]:
	var intermediates: Array[String] = []
	for node in path_nodes:
		intermediates.append(String(node))
	if not intermediates.is_empty() and intermediates[0] == "MERIDIAN":
		intermediates.pop_front()
	if not intermediates.is_empty() and intermediates[-1] == target:
		intermediates.pop_back()
	var result: Array[String] = ["MERIDIAN"]
	if intermediates.size() <= MAX_INTERMEDIATE_NODES:
		result.append_array(intermediates)
	else:
		result.append_array(intermediates.slice(0,3))
		result.append("...")
		result.append_array(intermediates.slice(-3))
	result.append(target)
	return result

func _draw_route() -> void:
	if _route_nodes.size() < 2:
		return
	var font := Palettes.technical_font()
	var pitch := _route.size.x / float(_route_nodes.size())
	var fs := 11
	for node in _route_nodes:
		while fs > 8 and font.get_string_size(node,HORIZONTAL_ALIGNMENT_LEFT,-1,fs).x > pitch-3:
			fs -= 1
	var line_y := 9.0
	var first := Vector2(pitch*0.5,line_y)
	var last := Vector2(_route.size.x-pitch*0.5,line_y)
	_route.draw_line(first,last,Palettes.color(palette_id,"border_bright"))
	for i in range(_route_nodes.size()):
		var x := pitch*(float(i)+0.5)
		var endpoint := i == _route_nodes.size()-1
		var omitted := _route_nodes[i] == "..."
		var mark := Rect2(x-4,line_y-4,8,8)
		_route.draw_rect(mark,Palettes.color(palette_id,"accent" if endpoint else "background"))
		_route.draw_rect(mark,Palettes.color(palette_id,"border" if omitted else "border_bright"),false)
		_route.draw_string(font,Vector2(pitch*i+1,28),_route_nodes[i],HORIZONTAL_ALIGNMENT_CENTER,maxf(0,pitch-2),fs,Palettes.color(palette_id,"text_bright" if endpoint else ("muted" if omitted else "text")))

func _draw_media() -> void:
	var font := Palettes.technical_font()
	var pitch := _lamps.size.x/3.0
	for i in range(3):
		var state: int = _states[i]
		var rect := Rect2(pitch*i,0,pitch-2,_lamps.size.y)
		_lamps.draw_rect(rect,Palettes.color(palette_id,"accent" if state == 2 else ("active_bg" if state == 1 else "panel")))
		_lamps.draw_rect(rect,Palettes.color(palette_id,"border_bright" if state > 0 else "border"),false)
		var baseline := rect.get_center().y-font.get_height(11)*0.5+font.get_ascent(11)
		_lamps.draw_string(font,Vector2(rect.position.x,baseline),Capacity.MEDIA[i],HORIZONTAL_ALIGNMENT_CENTER,rect.size.x,11,Palettes.color(palette_id,"background" if state == 2 else ("text_bright" if state == 1 else "muted")))

func _ready() -> void:
	_panel = Panel.new()
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_panel.clip_contents = true
	_panel.add_theme_stylebox_override("panel",_flat_style("background","border_bright"))
	add_child(_panel)
	# Non-container outer frame prevents deferred label minimums from
	# moving the footer. The complete compact register fits without scrolling.
	var header := PanelContainer.new()
	header.add_theme_stylebox_override("panel",_flat_style("panel_alt","border"))
	_panel.add_child(header)
	header.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	header.offset_left = 1
	header.offset_right = -1
	header.offset_top = 1
	header.offset_bottom = 27
	var heading := HBoxContainer.new()
	heading.add_theme_constant_override("separation",8)
	header.add_child(heading)
	var tag := _label(heading,"UPLOAD",11,"background")
	tag.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	tag.custom_minimum_size.x = 53
	tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tag.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	tag.add_theme_stylebox_override("normal",_flat_style("accent","accent"))
	_label(heading,"TRANSFER CONFIRMATION",12,"text_bright").vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var ready := _label(heading,"[VERIFIED]",10,"text")
	ready.size_flags_horizontal = Control.SIZE_SHRINK_END
	ready.custom_minimum_size.x = 65
	ready.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	ready.vertical_alignment = VERTICAL_ALIGNMENT_CENTER

	_body = _stack(_panel,5)
	_body.position = Vector2(10,34)
	_body.minimum_size_changed.connect(_schedule_content_fit)
	var body := _body
	var manifest := HBoxContainer.new()
	manifest.add_theme_constant_override("separation",4)
	body.add_child(manifest)
	var source := _stack(manifest)
	_label(source,"SOURCE PACKAGE",10,"muted")
	_identity = _label(source,"",23,"text_bright")
	_name = _label(source,"",11,"text",true)
	var arrow := _label(manifest,"---->",14,"accent")
	arrow.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	arrow.custom_minimum_size.x = 42
	arrow.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	arrow.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var recipient := _stack(manifest)
	_label(recipient,"REMOTE RECIPIENT",10,"muted").horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_recipient = _label(recipient,"",23,"text_bright")
	_recipient.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_label(recipient,"WEATHER / VERIFIED",10,"text").horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT

	var metrics_panel := PanelContainer.new()
	var metric_style := _flat_style("panel","panel")
	metric_style.content_margin_top = 4
	metric_style.content_margin_bottom = 4
	metrics_panel.add_theme_stylebox_override("panel",metric_style)
	body.add_child(metrics_panel)
	var metrics := HBoxContainer.new()
	metrics.add_theme_constant_override("separation",4)
	metrics_panel.add_child(metrics)
	_payload = _metric(metrics,"PAYLOAD",false)
	_rate = _metric(metrics,"CAPACITY",true)
	_rtt = _metric(metrics,"RTT",true)
	_estimate = _metric(metrics,"EST. TIME",true)

	var route_header := PanelContainer.new()
	route_header.add_theme_stylebox_override("panel",_flat_style("panel_alt","border"))
	body.add_child(route_header)
	var route_title := HBoxContainer.new()
	route_header.add_child(route_title)
	_label(route_title,"PREFERRED TRANSMISSION PATH",10,"text_bright")
	_route_heading = _label(route_title,"",10,"text")
	_route_heading.size_flags_horizontal = Control.SIZE_SHRINK_END
	_route_heading.custom_minimum_size.x = 70
	_route_heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_route = Control.new()
	_route.custom_minimum_size.y = 34
	_route.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_route.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_child(_route)
	_route.draw.connect(_draw_route)
	_route.resized.connect(_route.queue_redraw)
	body.add_child(HSeparator.new())
	var analysis := HBoxContainer.new()
	analysis.add_theme_constant_override("separation",8)
	body.add_child(analysis)
	_lamps = Control.new()
	_lamps.custom_minimum_size = Vector2(138,22)
	_lamps.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_lamps.mouse_filter = Control.MOUSE_FILTER_IGNORE
	analysis.add_child(_lamps)
	_lamps.draw.connect(_draw_media)
	_lamps.resized.connect(_lamps.queue_redraw)
	var limiting := _stack(analysis)
	_label(limiting,"LIMITING SEGMENTS",9,"muted")
	_limit = _label(limiting,"",10,"text",true)
	_label(body,"Reusable source. Nominal estimate; contention may queue or reroute. Remote ACK required for installation confirmation.",9,"muted",true)

	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation",1)
	_panel.add_child(actions)
	actions.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	actions.offset_left = 1
	actions.offset_right = -1
	actions.offset_top = -27
	actions.offset_bottom = -1
	_cancel = _button(actions,"CANCEL",false)
	_confirm = _button(actions,"SEND",true)
	_cancel.command_pressed.connect(func(): canceled.emit())
	_confirm.command_pressed.connect(func(): confirmed.emit())
	hide()

func present(value: Dictionary) -> void:
	preview = value.duplicate(true)
	_identity.text = value.code+" "+value.rev
	_recipient.text = value.target
	_name.text = value.name
	_payload.text = "%d B" % value.size
	_rate.text = "%d B/s" % value.path.rate
	_rtt.text = "%.1f s" % (2.0*float(value.path.latency_seconds))
	_estimate.text = "%.1f s" % value.seconds
	_route_heading.text = value.path.uplink
	_route_nodes = route_display_nodes(value.path.nodes,value.target)
	_route.queue_redraw()
	_states = Capacity.states(value.path)
	_lamps.queue_redraw()
	_limit.text = Capacity.limit_text(value.path).trim_prefix("LIMIT // ")
	_confirm.set_command_binding(["upload",preview])
	_cancel.set_command_binding(["cancel_upload",preview.target,preview.package])
	show()
	_schedule_content_fit()

func close() -> void:
	_confirm.cancel_command_press()
	_cancel.cancel_command_press()
	_confirm.set_command_binding([])
	_cancel.set_command_binding([])
	preview.clear()
	hide()

func _schedule_content_fit() -> void:
	if _fit_pending or not visible:
		return
	_fit_pending = true
	_refit_content.call_deferred()

func _refit_content() -> void:
	_fit_pending = false
	if visible:
		fit(size)

func fit(workspace: Vector2) -> void:
	size = workspace
	if not visible:
		return
	# Transform the actual logical viewport center into the overlay's local
	# coordinates. The map and terminal may have different parent offsets.
	# Fit symmetrically within the modal host; keep the MFD rail uncovered.
	var center := get_global_transform_with_canvas().affine_inverse() * get_viewport_rect().get_center()
	center = center.clamp(Vector2.ZERO,workspace)
	var half_room := center.min(workspace-center)-Vector2.ONE*EDGE_CLEARANCE
	var available := (workspace-Vector2.ONE*EDGE_CLEARANCE*2.0).max(Vector2.ZERO)
	var symmetric := (half_room*2.0).max(Vector2.ZERO)
	var width := minf(DESIGN_EXTENT.x,available.x)
	# Set the body width before measuring; deferred minimum changes trigger
	# a coalesced refit. Only real content/layout changes request another fit.
	_body.size.x = maxf(0.0,width-20.0)
	var body_height := _body.get_combined_minimum_size().y
	_body.size.y = body_height
	var height := minf(maxf(DESIGN_EXTENT.y,body_height+68.0),available.y)
	var extent := Vector2(width,height)
	# Prefer exact viewport centering. If content exceeds symmetric room,
	# use remaining workspace before clipping or covering MFD commands.
	if extent.x > symmetric.x or extent.y > symmetric.y:
		var low := extent*0.5+Vector2.ONE*EDGE_CLEARANCE
		var high := workspace-low
		center = center.clamp(low,high.max(low))
	_panel.size = extent
	_panel.position = center-extent*0.5
