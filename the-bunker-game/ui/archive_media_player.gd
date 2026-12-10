extends VBoxContainer
## Active reader-local player. Fictional archive identity is distinct from
## external payload availability; never enumerate host directories.
const Palettes = preload("res://ui/palettes.gd")
const CommandButton = preload("res://ui/command_button.gd")
const InstrumentDraw = preload("res://ui/instrumentation/instrument_draw.gd")
const PresentationResources = preload("res://ui/presentation_resources.gd")
const DIRECTORY := "Bunker game media"
const CONTROL_RAIL_WIDTH := 144.0
const PROGRESS_HEIGHT := 7.0
const VOLUME_THUMB_SIZE := Vector2i(9, 13)
# Provisional development bindings in owner-supplied order. Keys and visible
# VTR titles must both match; nothing here grants possession of a record.
const LOCAL_FILES := {
	"narrative.entertainment.media.01.v1": ["D7C04004808.VTR", "Child Showcases.ogv"],
	"narrative.entertainment.media.02.v1": ["D7C04004812.VTR", "Choo Choo Train - Casey Tatum.ogv"],
	"narrative.entertainment.media.03.v1": ["D7C04004841.VTR", "Live with My Dad - Song Karaoke Legends.ogv"],
	"narrative.entertainment.media.04.v1": ["D7C04004852.VTR", "Midi Organizer - Cinco.ogv"],
}

var palette_id: String
var shared_resources: PresentationResources
var _empty_style: StyleBox
var _aperture_style: StyleBox
var _eligible: Callable
var _directory: String
var record_id := ""
var record_title := ""
var _path := ""
var _status := ""
var _duration := 0.0
var _elapsed := 0.0
var _generation := 0
var _volume := 0.65
var _video: VideoStreamPlayer
var _aspect: AspectRatioContainer
var _aperture: Control
var _rail: VBoxContainer
var _provenance: Label
var _technical: Label
var _info_scroll: ScrollContainer
var _progress_row: HBoxContainer
var _placeholder: Label
var _details: Label
var _state: Label
var _time: Label
var _progress: ProgressBar
var _volume_control: HSlider
var _volume_label: Label
var _buttons: Dictionary = {}
var _clock: Timer

static func media_directory() -> String:
	var documents := OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS)
	return documents.path_join(DIRECTORY) if not documents.is_empty() else ""

static func filename_for(id: String, title: String) -> String:
	var pair: Array = LOCAL_FILES.get(id, [])
	return pair[1] if pair.size() == 2 and pair[0] == title else ""

static func resolve_path(id: String, title: String, directory: String) -> String:
	var name := filename_for(id, title)
	return directory.path_join(name) if not directory.is_empty() and not name.is_empty() else ""

func _init(palette: String, eligible: Callable, empty_style: StyleBox, aperture_style: StyleBox, directory: String = "") -> void:
	palette_id = palette
	_eligible = eligible
	_empty_style = empty_style
	_aperture_style = aperture_style
	_directory = directory if not directory.is_empty() else media_directory()

func _label(parent: Control, value: String, pixels: int, role: String) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_font_size_override("font_size", pixels)
	label.add_theme_color_override("font_color", Palettes.color(palette_id, role))
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(label)
	return label

func _ready() -> void:
	if shared_resources == null:
		shared_resources = PresentationResources.new()
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	mouse_filter = Control.MOUSE_FILTER_PASS
	add_theme_constant_override("separation", 3)
	var row := HBoxContainer.new()
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 6)
	row.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(row)
	# Keep all commands and file information in a bounded left rail.
	# The aperture, not the information rail, takes surplus width/height.
	_rail = VBoxContainer.new()
	_rail.custom_minimum_size.x = CONTROL_RAIL_WIDTH
	_rail.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_rail.add_theme_constant_override("separation", 3)
	_rail.mouse_filter = Control.MOUSE_FILTER_PASS
	row.add_child(_rail)
	_details = _label(_rail, "", 11, "text_bright")
	_details.clip_text = true
	_details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_details.max_lines_visible = 2
	_details.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_state = _label(_rail, "", 11, "accent")
	_state.clip_text = true
	_state.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_state.max_lines_visible = 2
	var housing := PanelContainer.new()
	housing.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	housing.add_theme_stylebox_override("panel", _aperture_style)
	housing.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(housing)
	_aperture = Control.new()
	_aperture.clip_contents = true
	_aperture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	housing.add_child(_aperture)
	# Letterbox with neutral black in every palette; never tint video.
	var black := ColorRect.new()
	black.color = Color.BLACK
	black.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_aperture.add_child(black)
	black.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_placeholder = _label(_aperture, "", 12, "text_bright")
	_placeholder.add_theme_color_override("font_color", Color(0.75, 0.75, 0.75))
	_placeholder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_placeholder.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_placeholder.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_placeholder.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# Two rows instead of four keep the rail usable at 1024 x 600
	# without spending the video height on a separate transport header.
	var transport := GridContainer.new()
	transport.columns = 2
	transport.add_theme_constant_override("h_separation", 3)
	transport.add_theme_constant_override("v_separation", 3)
	transport.mouse_filter = Control.MOUSE_FILTER_PASS
	var controls_heading := _label(_rail, "PLAYBACK CONTROLS", 11, "muted")
	controls_heading.clip_text = true
	_rail.add_child(transport)
	for action in ["play", "stop", "back", "forward"]:
		var button := CommandButton.new()
		button.focus_mode = Control.FOCUS_NONE
		button.custom_minimum_size = Vector2(58, 23)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.add_theme_font_size_override("font_size", 11)
		for state in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
			button.add_theme_stylebox_override(state, _empty_style)
		for role in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_disabled_color", "font_focus_color"]:
			button.add_theme_color_override(role, Color.TRANSPARENT)
		transport.add_child(button)
		button.draw.connect(_draw_cap.bind(button))
		button.resized.connect(button.queue_redraw)
		button.mouse_entered.connect(button.queue_redraw)
		button.mouse_exited.connect(button.queue_redraw)
		button.button_down.connect(button.queue_redraw)
		button.button_up.connect(button.queue_redraw)
		button.command_pressed.connect(_command.bind(action))
		_buttons[action] = button
	_buttons.stop.text = "STOP"
	_buttons.back.text = "-10 S"
	_buttons.forward.text = "+10 S"
	var volume_row := HBoxContainer.new()
	volume_row.add_theme_constant_override("separation", 4)
	volume_row.mouse_filter = Control.MOUSE_FILTER_PASS
	_rail.add_child(volume_row)
	_volume_label = _label(volume_row, "VOL 65%", 10, "muted")
	# Stable caption lane so changing 0–100% cannot move the thumb track.
	_volume_label.custom_minimum_size.x = ceilf(Palettes.technical_font().get_string_size("VOL 100%", HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x)
	_volume_control = HSlider.new()
	_volume_control.min_value = 0.0
	_volume_control.max_value = 1.0
	_volume_control.step = 0.05
	_volume_control.value = _volume
	_volume_control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_volume_control.custom_minimum_size.x = 45
	_volume_control.focus_mode = Control.FOCUS_NONE
	_style_volume_slider()
	volume_row.add_child(_volume_control)
	_volume_control.value_changed.connect(_set_volume)
	# Additional information scrolls inside the rail, never enlarges the
	# aperture's minimum height. No decoder or metadata scan on entry.
	_info_scroll = ScrollContainer.new()
	_info_scroll.custom_minimum_size.y = 36
	_info_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_info_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_info_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_RESERVE
	_rail.add_child(_info_scroll)
	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 3)
	_info_scroll.add_child(info)
	_label(info, "FILE INFORMATION", 10, "muted")
	_technical = _label(info, "", 10, "text")
	_technical.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_provenance = _label(info, "", 10, "muted")
	_provenance.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# Keep the time readout and observational progress at the bottom,
	# outside the video aperture. No continuous seek interaction.
	_progress_row = HBoxContainer.new()
	_progress_row.add_theme_constant_override("separation", 6)
	_progress_row.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(_progress_row)
	_progress = ProgressBar.new()
	_progress.show_percentage = false
	_progress.custom_minimum_size = Vector2(20, PROGRESS_HEIGHT)
	_progress.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_progress.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_progress.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var track := Palettes.style(palette_id, "background", "border")
	track.set_content_margin_all(0)
	var fill := StyleBoxFlat.new()
	fill.bg_color = Palettes.color(palette_id, "accent")
	_progress.add_theme_stylebox_override("background", track)
	_progress.add_theme_stylebox_override("fill", fill)
	_progress_row.add_child(_progress)
	_time = _label(_progress_row, "", 10, "muted")
	_time.custom_minimum_size.x = 87
	_time.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_time.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_clock = Timer.new()
	_clock.wait_time = 0.25
	_clock.timeout.connect(_tick)
	add_child(_clock)
	visibility_changed.connect(_on_visibility_changed)
	_sync_transport()

# Native HSlider retains hit testing, drag, wheel, range and quantization.
# All three thumb states have identical geometry; cache only immutable
# palette variants (four possible keys), never a rendered panel or value.
func _style_volume_slider() -> void:
	if not shared_resources.data_volume_skins.has(palette_id):
		var track := Palettes.style(palette_id, "background", "border")
		track.content_margin_left = 0
		track.content_margin_right = 0
		track.content_margin_top = 2
		track.content_margin_bottom = 3
		var active := track.duplicate() as StyleBoxFlat
		active.bg_color = Palettes.color(palette_id, "active_bg")
		var active_hover := active.duplicate() as StyleBoxFlat
		active_hover.border_color = Palettes.color(palette_id, "border_bright")
		shared_resources.data_volume_skins[palette_id] = {
			"slider": track, "grabber_area": active, "grabber_area_highlight": active_hover,
			"grabber": _volume_thumb("panel_alt", "accent", "border_bright"),
			"grabber_highlight": _volume_thumb("active_bg", "text_bright", "accent"),
			"grabber_disabled": _volume_thumb("panel", "border", "muted")}
	var skin: Dictionary = shared_resources.data_volume_skins[palette_id]
	for style in ["slider", "grabber_area", "grabber_area_highlight"]:
		_volume_control.add_theme_stylebox_override(style, skin[style])
	for icon in ["grabber", "grabber_highlight", "grabber_disabled"]:
		_volume_control.add_theme_icon_override(icon, skin[icon])
	_volume_control.add_theme_constant_override("center_grabber", 0)
	_volume_control.add_theme_constant_override("grabber_offset", 0)
	_volume_control.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

# Small authored coverage at logical pixel size, not a capture of UI.
func _volume_thumb(face: String, edge: String, mark: String) -> ImageTexture:
	var image := Image.create_empty(VOLUME_THUMB_SIZE.x, VOLUME_THUMB_SIZE.y, false, Image.FORMAT_RGBA8)
	image.fill(Palettes.color(palette_id, "background"))
	image.fill_rect(Rect2i(1, 0, 7, 12), Palettes.color(palette_id, edge))
	image.fill_rect(Rect2i(2, 1, 5, 10), Palettes.color(palette_id, face))
	image.fill_rect(Rect2i(4, 3, 1, 6), Palettes.color(palette_id, mark))
	return ImageTexture.create_from_image(image)

func cancel_transport_presses() -> void:
	for button in _buttons.values():
		button.cancel_command_press()

func _draw_cap(button: Button) -> void:
	InstrumentDraw.draw_button(button, Rect2(Vector2.ZERO, button.size), button.text, palette_id, Palettes.technical_font(), 11, int(button.get_draw_mode()), false, false, false, Transform2D.IDENTITY, true)

func bind_record(id: String, title: String, provenance: String = "") -> void:
	if _provenance.text != provenance:
		_provenance.text = provenance
	if record_id == id and record_title == title:
		return
	_release_decoder()
	_generation += 1
	record_id = id
	record_title = title
	_path = resolve_path(id, title, _directory)
	_elapsed = 0.0
	_duration = 0.0
	_details.text = title
	_info_scroll.scroll_vertical = 0
	_set_technical()
	_set_status("NO PAYLOAD MAPPING" if filename_for(id, title).is_empty() else ("READY" if not _path.is_empty() and FileAccess.file_exists(_path) else "PAYLOAD UNAVAILABLE"))

# The format name is fictional; frame dimensions and mean aggregate
# container bitrate come from the actual successfully opened payload.
# Do not display a guessed codec, frame rate or simulated transfer size.
func _set_technical(width: int = 0, height: int = 0, bytes: int = 0) -> void:
	var format := "Video Track Record" if record_title.get_extension().to_upper() == "VTR" else "Media"
	var details := "FORMAT\n%s\nFRAME —\nAVG RATE —" % format
	if width > 0 and height > 0 and bytes > 0 and _duration > 0.0:
		details = "FORMAT\n%s\nFRAME %d × %d\nAVG RATE %.0f kb/s" % [format, width, height, float(bytes) * 0.008 / _duration]
	if _technical.text != details:
		_technical.text = details

func _set_status(value: String) -> void:
	_status = value
	if _state.text != value:
		_state.text = value
	_placeholder.text = "VTR / " + value
	_sync_transport()

func _is_eligible() -> bool:
	return is_inside_tree() and is_visible_in_tree() and not record_id.is_empty() and _eligible.is_valid() and bool(_eligible.call(record_id, record_title))

func _loaded() -> bool:
	return is_instance_valid(_video) and _video.stream != null

func _command(action: String) -> void:
	if not _is_eligible():
		_release_decoder()
		_set_status("RECORD UNAVAILABLE")
		return
	match action:
		"play":
			if _loaded():
				_video.paused = not _video.paused
				if _video.paused:
					_clock.stop()
					_set_status("PAUSED")
				else:
					_clock.start()
					_set_status("PLAYING")
			else:
				_start_playback()
		"stop":
			_release_decoder()
			_elapsed = 0.0
			_set_status("READY")
		"back":
			_seek(-10.0)
		"forward":
			_seek(10.0)

func _start_playback() -> void:
	# Open only on explicit PLAY/RETRY, not on browsing or publication.
	if _path.is_empty() or not FileAccess.file_exists(_path):
		_set_status("PAYLOAD UNAVAILABLE")
		return
	var file := FileAccess.open(_path, FileAccess.READ)
	if file == null:
		_set_status("PAYLOAD UNAVAILABLE")
		return
	var bytes := file.get_length()
	var magic := file.get_buffer(4).get_string_from_ascii()
	file.close()
	_set_technical()
	if magic != "OggS":
		_set_status("UNSUPPORTED PAYLOAD")
		return
	_aspect = AspectRatioContainer.new()
	_aspect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_aspect.stretch_mode = AspectRatioContainer.STRETCH_FIT
	_aperture.add_child(_aspect)
	_aspect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_video = VideoStreamPlayer.new()
	_video.expand = true
	_video.autoplay = false
	_video.loop = false
	_video.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_video.volume = _volume
	_aspect.add_child(_video)
	var stream := VideoStreamTheora.new()
	stream.file = _path
	_video.stream = stream
	var texture := _video.get_video_texture()
	_duration = _video.get_stream_length()
	# The pinned native decoder supplies actual duration and dimensions.
	# Reject unreadable or non-Theora streams; no guessed format/metadata.
	if texture == null or texture.get_width() <= 0 or texture.get_height() <= 0 or not is_finite(_duration) or _duration <= 0.0:
		_release_decoder()
		_duration = 0.0
		_set_status("UNREADABLE PAYLOAD")
		return
	_aspect.ratio = float(texture.get_width()) / float(texture.get_height())
	_video.finished.connect(_finished)
	_elapsed = 0.0
	_placeholder.hide()
	_video.play()
	if not _video.is_playing():
		_release_decoder()
		_set_status("UNREADABLE PAYLOAD")
		return
	_set_technical(texture.get_width(), texture.get_height(), bytes)
	_clock.start()
	_set_status("PLAYING")

func _seek(delta: float) -> void:
	if not _loaded() or _duration <= 0.0:
		return
	var target := clampf(_video.stream_position + delta, 0.0, maxf(0.0, _duration - 0.1))
	_video.stream_position = target
	_elapsed = target
	_sync_transport()

func _set_volume(value: float) -> void:
	_volume = clampf(value, 0.0, 1.0)
	_volume_label.text = "VOL %02d%%" % roundi(_volume * 100.0)
	if _loaded():
		_video.volume = _volume

func _tick() -> void:
	if not _is_eligible():
		_release_decoder()
		_set_status("RECORD UNAVAILABLE")
		return
	if _loaded() and not _video.paused:
		_elapsed = clampf(_video.stream_position, 0.0, _duration)
		_sync_time()
	else:
		_clock.stop()

func _finished() -> void:
	# Don't replace the stream while its native finished signal is executing.
	_finish_current.call_deferred(_generation)

func _finish_current(generation: int) -> void:
	if generation != _generation or not _loaded():
		return
	_elapsed = _duration
	_release_decoder()
	_set_status("END OF RECORD")

func _release_decoder() -> void:
	_generation += 1
	if is_instance_valid(_clock):
		_clock.stop()
	if is_instance_valid(_video):
		# Setting null stops playback and releases native file/decoder/texture.
		_video.stream = null
	if is_instance_valid(_aspect):
		_aspect.hide()
		if _aspect.get_parent() != null:
			_aspect.get_parent().remove_child(_aspect)
		_aspect.queue_free()
	_video = null
	_aspect = null
	if is_instance_valid(_placeholder):
		_placeholder.show()

func _on_visibility_changed() -> void:
	if not is_visible_in_tree() and _loaded():
		_release_decoder()
		_elapsed = 0.0
		_set_status("READY")

func _exit_tree() -> void:
	# The native child stops in its own EXIT_TREE notification. Release its
	# stream, but do not modify the scene hierarchy during parent teardown.
	_generation += 1
	if is_instance_valid(_clock):
		_clock.stop()
	if is_instance_valid(_video):
		_video.stream = null

static func _clock_text(seconds: float) -> String:
	var whole := maxi(0, floori(seconds))
	return "%02d:%02d" % [floori(whole / 60.0), whole % 60]

func _sync_time() -> void:
	_progress.max_value = _duration if _duration > 0 else 1.0
	_progress.value = _elapsed
	var value := "%s / %s" % [_clock_text(_elapsed), _clock_text(_duration) if _duration > 0 else "--:--"]
	if _time.text != value:
		_time.text = value

func _sync_transport() -> void:
	var loaded := _loaded()
	var mapped := not filename_for(record_id, record_title).is_empty()
	var caption := "PAUSE" if loaded and not _video.paused else ("RESUME" if loaded else ("RETRY" if _status in ["PAYLOAD UNAVAILABLE", "UNSUPPORTED PAYLOAD", "UNREADABLE PAYLOAD"] else "PLAY"))
	if _buttons.play.text != caption:
		_buttons.play.text = caption
	for action in _buttons:
		var button: CommandButton = _buttons[action]
		var enabled := mapped if action == "play" else loaded
		button.disabled = not enabled
		button.set_command_binding(["media", record_id, record_title, _generation, action, _status] if enabled else [])
	_sync_time()
