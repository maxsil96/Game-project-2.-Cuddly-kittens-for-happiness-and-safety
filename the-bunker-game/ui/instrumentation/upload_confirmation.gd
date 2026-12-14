extends ColorRect
## Native local confirmation surface; no simulation state or route search.
signal confirmed
signal canceled
const Palettes = preload("res://ui/palettes.gd")
const Draw = preload("res://ui/instrumentation/instrument_draw.gd")
const Capacity = preload("res://ui/instrumentation/route_capacity.gd")
const CommandButton = preload("res://ui/command_button.gd")
var palette_id: String
var preview: Dictionary = {}
var _panel: PanelContainer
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

func _button(parent: Control, text: String, primary: bool) -> CommandButton:
	var button := CommandButton.new()
	button.text = text
	button.custom_minimum_size.y = 25
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.add_theme_font_size_override("font_size",12)
	button.add_theme_stylebox_override("normal",Palettes.style(palette_id,"accent" if primary else "panel_alt","border_bright"))
	button.add_theme_stylebox_override("hover",Palettes.style(palette_id,"active_bg","accent"))
	button.add_theme_stylebox_override("pressed",Palettes.style(palette_id,"active_bg","text_bright"))
	button.add_theme_color_override("font_color",Palettes.color(palette_id,"background" if primary else "text_bright"))
	parent.add_child(button)
	return button

func _ready() -> void:
	_panel = PanelContainer.new()
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_panel.clip_contents = true
	var style := Palettes.style(palette_id,"background","border_bright")
	style.content_margin_left = 12
	style.content_margin_right = 12
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	_panel.add_theme_stylebox_override("panel",style)
	add_child(_panel)
	# A fixed, bounded viewport breaks the wrapped-label minimum-size feedback
	# loop. Long route text scrolls, while both command caps stay pinned.
	var frame := VBoxContainer.new()
	frame.add_theme_constant_override("separation",4)
	_panel.add_child(frame)
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	frame.add_child(_scroll)
	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation",4)
	_scroll.add_child(body)
	_label(body,"// CONFIRM SOFTWARE UPLOAD",12,"accent")
	_identity = _label(body,"",16,"text_bright")
	_payload = _label(body,"",12,"text")
	body.add_child(HSeparator.new())
	_label(body,"// PREFERRED VERIFIED ROUTE",10,"muted")
	_route = _label(body,"",11,"text")
	var capacity := HBoxContainer.new()
	body.add_child(capacity)
	_rate = _label(capacity,"",14,"text_bright")
	_lamps = Control.new()
	_lamps.custom_minimum_size = Vector2(126,20)
	_lamps.mouse_filter = Control.MOUSE_FILTER_IGNORE
	capacity.add_child(_lamps)
	_lamps.draw.connect(func(): Draw.draw_compact_annunciator_bank(_lamps,Capacity.plans(_lamps.size,_states,palette_id),true))
	_lamps.resized.connect(_lamps.queue_redraw)
	_limit = _label(body,"",10,"muted")
	_estimate = _label(body,"",11,"text")
	_label(body,"Nominal estimate; contention may queue or reroute. Installation confirmed on receipt of remote ACK.",10,"muted")
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation",6)
	frame.add_child(actions)
	_cancel = _button(actions,"CANCEL",false)
	_confirm = _button(actions,"SEND",true)
	_cancel.command_pressed.connect(func(): canceled.emit())
	_confirm.command_pressed.connect(func(): confirmed.emit())
	hide()

func present(value: Dictionary) -> void:
	preview = value.duplicate(true)
	_identity.text = "%s  >  %s" % [value.code+" "+value.rev,value.target]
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

func fit(workspace: Vector2, map_rect: Rect2) -> void:
	size = workspace
	if not visible:
		return
	# Never measure wrapped label heights at the old (possibly zero) width.
	# A scrolling body can settle asynchronously without growing the panel.
	var extent := Vector2(minf(350.0,maxf(0.0,map_rect.size.x-16.0)),
		minf(280.0,maxf(0.0,map_rect.size.y-16.0)))
	_panel.size = extent
	_panel.position = map_rect.get_center()-extent*0.5
