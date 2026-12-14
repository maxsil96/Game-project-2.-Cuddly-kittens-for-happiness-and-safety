extends ColorRect
## Native local confirmation surface; no simulation state or route search.
signal confirmed
signal canceled
const Palettes = preload("res://ui/palettes.gd")
const Draw = preload("res://ui/instrumentation/instrument_draw.gd")
const Recess = preload("res://ui/instrumentation/recessed_screen.gd")
const DESIGN_EXTENT := Vector2(400,320)
const EDGE_CLEARANCE := 8.0
const Capacity = preload("res://ui/instrumentation/route_capacity.gd")
const CommandButton = preload("res://ui/command_button.gd")
var palette_id: String
var preview: Dictionary = {}
var _panel: Panel
var _scroll: ScrollContainer
var _identity: Label
var _payload: Label
var _route: Label
var _rate: Label
var _limit: Label
var _estimate: Label
var _lamps: Control
var _states: Array = [0,0,0]
var _confirm: CommandButton
var _cancel: CommandButton

func _init(palette: String) -> void:
	palette_id = palette
	color = Color(0,0,0,0.40)
	mouse_filter = Control.MOUSE_FILTER_STOP

func _label(parent: Control, text: String, pixels: int, role: String) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size",pixels)
	label.add_theme_color_override("font_color",Palettes.color(palette_id,role))
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(label)
	return label

func _heading(parent: Control, caption: String) -> Label:
	var label := _label(parent,caption,10,"text_bright")
	var style := Palettes.style(palette_id,"panel_alt","border")
	style.set_border_width_all(0)
	style.border_width_bottom = 1
	style.content_margin_left = 5
	style.content_margin_right = 5
	style.content_margin_top = 2
	style.content_margin_bottom = 2
	label.add_theme_stylebox_override("normal",style)
	return label

func _button(parent: Control, text: String, primary: bool) -> CommandButton:
	var button := CommandButton.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.custom_minimum_size = Vector2(70,34)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.add_theme_font_size_override("font_size",12)
	for state in ["normal","hover","pressed","hover_pressed","disabled","focus"]:
		button.add_theme_stylebox_override(state,StyleBoxEmpty.new())
	for role in ["font_color","font_hover_color","font_pressed_color","font_hover_pressed_color","font_disabled_color","font_focus_color"]:
		button.add_theme_color_override(role,Color.TRANSPARENT)
	parent.add_child(button)
	button.draw.connect(func():
		Draw.draw_compact_button(button,Rect2(Vector2.ZERO,button.size),text,palette_id,Palettes.technical_font(),12,button.get_draw_mode(),"",primary,primary))
	button.resized.connect(button.queue_redraw)
	return button

func _ready() -> void:
	_panel = Panel.new()
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_panel.clip_contents = true
	var style := Palettes.style(palette_id,"panel","border_bright")
	style.bg_color = Recess.fascia_ink(palette_id)
	style.border_width_bottom = 2
	_panel.add_theme_stylebox_override("panel",style)
	add_child(_panel)
	# Panel (not PanelContainer) owns the fitted outer rectangle. Deferred
	# minimum-size changes from initially hidden/wrapped labels must never
	# resize it or push SEND/CANCEL below the workspace on first opening.
	var header := HBoxContainer.new()
	_panel.add_child(header)
	header.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	header.offset_left = 9
	header.offset_right = -9
	header.offset_top = 8
	header.offset_bottom = 30
	_label(header,"SOFTWARE TRANSFER",15,"text_bright")
	var mode := _label(header,"UPLOAD / CONFIRM",10,"accent")
	mode.size_flags_horizontal = Control.SIZE_SHRINK_END
	mode.autowrap_mode = TextServer.AUTOWRAP_OFF
	mode.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	# Reuse the accepted COMMS recess; scrolling is confined to its
	# electronic display while the physical header and command caps stay fixed.
	var recess := Control.new()
	recess.clip_contents = true
	_panel.add_child(recess)
	recess.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	recess.offset_left = 9
	recess.offset_right = -9
	recess.offset_top = 35
	recess.offset_bottom = -47
	recess.draw.connect(func(): Recess.draw_recess(recess,Rect2(Vector2.ZERO,recess.size),palette_id,3.0,true))
	recess.resized.connect(recess.queue_redraw)
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_RESERVE
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.add_theme_constant_override("scrollbar_h_separation",3)
	recess.add_child(_scroll)
	_scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_scroll.offset_left = 10
	_scroll.offset_right = -5
	_scroll.offset_top = 5
	_scroll.offset_bottom = -5
	var bar := _scroll.get_v_scroll_bar()
	bar.custom_minimum_size.x = 8
	for state in ["scroll","scroll_focus","grabber","grabber_highlight","grabber_pressed"]:
		var track: bool = state in ["scroll","scroll_focus"]
		var fill := "background" if track else ("border_bright" if state == "grabber" else "accent")
		var scroll_style := Palettes.style(palette_id,fill,"border")
		scroll_style.content_margin_left = 2
		scroll_style.content_margin_right = 2
		bar.add_theme_stylebox_override(state,scroll_style)
	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation",4)
	_scroll.add_child(body)
	_heading(body,"01 / STAGED PAYLOAD")
	_identity = _label(body,"",16,"text_bright")
	_payload = _label(body,"",12,"text")
	_heading(body,"02 / PREFERRED VERIFIED ROUTE")
	_route = _label(body,"",11,"text")
	_heading(body,"03 / TRANSFER CAPACITY")
	var capacity := HBoxContainer.new()
	body.add_child(capacity)
	_rate = _label(capacity,"",15,"text_bright")
	_lamps = Control.new()
	_lamps.custom_minimum_size = Vector2(138,22)
	_lamps.mouse_filter = Control.MOUSE_FILTER_IGNORE
	capacity.add_child(_lamps)
	_lamps.draw.connect(func(): Draw.draw_compact_annunciator_bank(_lamps,Capacity.plans(_lamps.size,_states,palette_id),true))
	_lamps.resized.connect(_lamps.queue_redraw)
	_limit = _label(body,"",10,"muted")
	_estimate = _label(body,"",11,"text")
	_label(body,"Nominal estimate; contention may queue or reroute. Installation confirmed on receipt of remote ACK.",10,"muted")
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation",6)
	_panel.add_child(actions)
	actions.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	actions.offset_left = 9
	actions.offset_right = -9
	actions.offset_top = -42
	actions.offset_bottom = -8
	_cancel = _button(actions,"CANCEL",false)
	_confirm = _button(actions,"SEND",true)
	_cancel.command_pressed.connect(func(): canceled.emit())
	_confirm.command_pressed.connect(func(): confirmed.emit())
	hide()

func present(value: Dictionary) -> void:
	preview = value.duplicate(true)
	_identity.text = "%s   >   %s" % [value.code+" "+value.rev,value.target]
	_payload.text = "%s\nPAYLOAD %d B / REUSABLE SOURCE" % [value.name,value.size]
	_route.text = value.path.uplink+" / MERIDIAN > "+" > ".join(PackedStringArray(value.path.nodes))
	_rate.text = "CAP %d B/s" % value.path.rate
	_states = Capacity.states(value.path)
	_lamps.queue_redraw()
	_limit.text = Capacity.limit_text(value.path)
	_estimate.text = "EST. %.1f s  /  RTT %.1f s" % [value.seconds,2.0*float(value.path.latency_seconds)]
	_confirm.set_command_binding(["upload",preview])
	_cancel.set_command_binding(["cancel_upload",preview.target,preview.package])
	show()
	_scroll.set_deferred("scroll_vertical",0)

func close() -> void:
	_confirm.cancel_command_press()
	_cancel.cancel_command_press()
	_confirm.set_command_binding([])
	_cancel.set_command_binding([])
	preview.clear()
	hide()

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
	var extent := DESIGN_EXTENT.min((half_room*2.0).max(Vector2.ZERO))
	# An exceptionally small or offset host still gets a bounded panel.
	if extent.x < 160.0 or extent.y < 120.0:
		extent = DESIGN_EXTENT.min((workspace-Vector2.ONE*EDGE_CLEARANCE*2.0).max(Vector2.ZERO))
		center = workspace*0.5
	# Never measure wrapped label heights at the old (possibly zero) width.
	_panel.size = extent
	_panel.position = center-extent*0.5
