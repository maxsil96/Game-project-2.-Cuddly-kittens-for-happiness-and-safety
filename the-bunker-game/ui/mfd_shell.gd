extends Control
## Presentation only: fixed physical slots, a content area, and a shared signal.
signal slot_pressed(slot: int)
const Keys = preload("res://ui/mfd_keys.gd")
const Palettes = preload("res://ui/palettes.gd")
const Softkey = preload("res://ui/mfd_softkey.gd")

var content: VBoxContainer
var heading: Label
var status: Label
var buttons: Array[Softkey] = []
var _background: ColorRect
var _palette := "amber"
var _generation: Array[int] = [0,0,0,0,0,0,0,0,0,0]

func _ready() -> void:
	_background = ColorRect.new()
	add_child(_background)
	_background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_background.mouse_filter = Control.MOUSE_FILTER_IGNORE

	content = VBoxContainer.new()
	add_child(content)
	content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	content.offset_left = 16
	content.offset_top = 16
	content.offset_right = -38
	content.offset_bottom = -116
	content.add_theme_constant_override("separation", 12)

	var bottom := PanelContainer.new()
	var bottom_style := StyleBoxFlat.new()
	bottom_style.draw_center = false
	bottom_style.content_margin_left = 4
	bottom_style.content_margin_right = 4
	bottom_style.content_margin_top = 3
	bottom_style.content_margin_bottom = 5
	bottom.add_theme_stylebox_override("panel", bottom_style)
	add_child(bottom)
	bottom.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	bottom.offset_top = -102
	bottom.offset_bottom = 0
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 4)
	margin.add_theme_constant_override("margin_right", 4)
	bottom.add_child(margin)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 4)
	margin.add_child(stack)
	var header := HBoxContainer.new()
	stack.add_child(header)
	heading = Label.new()
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.add_theme_font_size_override("font_size", 12)
	header.add_child(heading)
	status = Label.new()
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status.add_theme_font_size_override("font_size", 11)
	status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	header.add_child(status)
	var row := HBoxContainer.new()
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 5)
	stack.add_child(row)
	for slot in range(7):
		var button := _new_button(slot)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.size_flags_vertical = Control.SIZE_EXPAND_FILL
		row.add_child(button)

	# Reference rail: 23 x 69 logical pixels, 99 px center pitch.
	for index in range(3):
		var button := _new_button(index + 7)
		add_child(button)
		button.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
		button.offset_left = -25
		button.offset_right = -2
		button.offset_top = -133.5 + index * 99.0
		button.offset_bottom = button.offset_top + 69
		button.vertical = true
	apply_palette(_palette)

func _new_button(slot: int) -> Softkey:
	var button := Softkey.new()
	button.pressed.connect(func() -> void: slot_pressed.emit(slot))
	buttons.append(button)
	return button

func apply_palette(id: String) -> void:
	_palette = id
	theme = Palettes.make_theme(id)
	_background.color = Palettes.color(id, "background")
	for button in buttons:
		button.palette_id = id
		button.queue_redraw()

func configure_slots(captions: Array[String], compatibility: bool) -> void:
	assert(captions.size() == 10)
	for slot in range(10):
		buttons[slot].configure(captions[slot], Keys.caption_for(slot, compatibility), Keys.NATIVE_NAMES[slot])

func flash(slot: int) -> void:
	_generation[slot] += 1
	var generation := _generation[slot]
	var button := buttons[slot]
	button.flashing = true
	button.queue_redraw()
	await get_tree().create_timer(0.16).timeout
	if generation == _generation[slot]:
		button.flashing = false
		button.queue_redraw()
