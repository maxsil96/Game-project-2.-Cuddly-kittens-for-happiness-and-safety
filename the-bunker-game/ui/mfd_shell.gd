extends Control
## Presentation only: fixed physical slots, a content area, and a shared signal.
signal slot_pressed(slot: int)
const Keys = preload("res://ui/mfd_keys.gd")
const Palettes = preload("res://ui/palettes.gd")

var content: VBoxContainer
var heading: Label
var status: Label
var buttons: Array[Button] = []
var side_labels: Array[Label] = []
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
	heading.add_theme_font_size_override("font_size", 14)
	header.add_child(heading)
	status = Label.new()
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status.add_theme_font_size_override("font_size", 12)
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
		var label := Label.new()
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.add_theme_font_size_override("font_size", 10)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		button.add_child(label)
		label.position = Vector2(0, 69)
		label.size = Vector2(69, 23)
		label.rotation = -PI / 2
		side_labels.append(label)
	apply_palette(_palette)

func _new_button(slot: int) -> Button:
	var button := Button.new()
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_size_override("font_size", 14)
	button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	button.pressed.connect(func() -> void: slot_pressed.emit(slot))
	buttons.append(button)
	return button

func apply_palette(id: String) -> void:
	_palette = id
	theme = Palettes.make_theme(id)
	_background.color = Palettes.color(id, "background")
	for label in side_labels:
		label.add_theme_color_override("font_color", Palettes.color(id, "text_bright"))

func configure_slots(captions: Array[String], compatibility: bool) -> void:
	assert(captions.size() == 10)
	for slot in range(10):
		var button := buttons[slot]
		var caption := captions[slot]
		var key_name := Keys.caption_for(slot, compatibility)
		button.disabled = caption.is_empty()
		button.tooltip_text = caption + " / " + Keys.NATIVE_NAMES[slot] if not caption.is_empty() else ""
		if slot < 7:
			button.text = caption + "\n" + key_name if not caption.is_empty() else key_name
		else:
			var label := side_labels[slot - 7]
			label.text = caption + " " + key_name if not caption.is_empty() else key_name
			label.add_theme_color_override("font_color", Palettes.color(_palette, "muted" if button.disabled else "text_bright"))

func flash(slot: int) -> void:
	# Use the same visible feedback for pointer and HID input. Generation prevents
	# a previous tap's timer from clearing a more recent tap.
	_generation[slot] += 1
	var generation := _generation[slot]
	var button := buttons[slot]
	button.add_theme_stylebox_override("normal", Palettes.style(_palette, "active_bg", "accent"))
	await get_tree().create_timer(0.16).timeout
	if generation == _generation[slot]:
		button.remove_theme_stylebox_override("normal")
