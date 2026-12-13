extends "res://tests/data_bake_diagnostic.gd"
## Developer-only feasibility gate. Native buttons retain layout/input;
## temporarily replace their draw callback, never the production painter.
## Test packed candidate pixels in independent sibling CanvasItems.
const CompactProfile = preload("res://ui/instrumentation/data_compact_profile.gd")
const ROLES = CompactProfile.ROLES
const MODES = CompactProfile.MODES
@export var write_profiles := false
const PROBE_CONTEXTS := ["data_dashboard", "data_browser", "data_reader", "expanded_reader"]
var _buttons := {}
var _skins := {}
var _regions := {}
var _atlas: ImageTexture
var _stage := "blank"
var _mode := BaseButton.DRAW_NORMAL
var _indicator := false
var _focus := false

func _diagnostic_kind() -> String:
	return "compact_generate" if write_profiles else "compact_probe"

func _diagnostic_protocol() -> String:
	return "data-compact-bake-generate-v1" if write_profiles else "data-compact-bake-probe-v1"

func _roles_for_context(context: String) -> Array:
	return CompactProfile.roles_for_reader(context not in ["data_dashboard", "data_browser"])

func _lamp(role: String) -> bool:
	return role.begins_with("workspace_")

func _controls() -> Dictionary:
	return {"workspace_archive":_view._workspace_buttons.get("ARCHIVE"),
		"workspace_software":_view._workspace_buttons.get("SOFTWARE"),
		"register_prev":_view._generated_prev, "register_next":_view._generated_next,
		"register_open":_view._generated_open, "header_sort":_view._header_sort,
		"header_expand":_view._reader_expand, "header_index":_view._index_button}

func _paint(role: String) -> void:
	var button: Button = _buttons[role]
	if _stage == "blank":
		return
	var lamp := _lamp(role)
	var font := P.technical_font()
	var pixels := button.get_theme_font_size("font_size")
	var rect := Rect2(Vector2.ZERO, button.size)
	if _stage == "native":
		# Compare the real shared full painter, not a second hand-written reference.
		InstrumentDraw.draw_button(button, rect, button.text, _view.palette_id, font, pixels, int(_mode), lamp, lamp and _indicator, _focus, Transform2D.IDENTITY, true)
		return
	var plan := InstrumentDraw.compact_button_plan(rect, button.text, _view.palette_id, font, pixels, int(_mode), lamp, lamp and _indicator, _focus)
	var commands := InstrumentDraw.compact_geometry_source(plan)
	if _stage == "prefix":
		InstrumentDraw.draw_ordered_skin(button, commands.slice(0, 9), false)
	elif _stage == "replay":
		InstrumentDraw.draw_ordered_skin(button, commands.slice(9), false)
		InstrumentDraw.draw_compact_caption(button, plan, font)

func _paint_skin(role: String) -> void:
	if _atlas == null or _stage != "replay":
		return
	var button: Button = _buttons[role]
	var skin: Node2D = _skins[role]
	var t := ShellProfile.project(button)
	var crop := ShellProfile.crop_for(t, button.size)
	var destination: Rect2 = t.affine_inverse() * Rect2(crop)
	var region: Rect2i = _regions[role][int(_mode)]
	skin.draw_texture_rect_region(_atlas, destination, Rect2(region), Color.WHITE, false, true)

func _set_stage(stage: String, mode: int = BaseButton.DRAW_NORMAL, indicator: bool = false, focus: bool = false) -> void:
	_stage = stage
	_mode = mode
	_indicator = indicator
	_focus = focus
	for role in _buttons:
		var button: Button = _buttons[role]
		button.queue_redraw()
		if _skins.has(role):
			var skin: Node2D = _skins[role]
			skin.visible = stage == "replay"
			skin.queue_redraw()

func _clear_probe() -> void:
	for role in _buttons:
		var button: Button = _buttons[role]
		var callback := _paint.bind(role)
		if is_instance_valid(button) and button.draw.is_connected(callback):
			button.draw.disconnect(callback)
			button.draw.connect(_view._draw_archive_command.bind(button, _lamp(role)))
			button.queue_redraw()
	for skin in _skins.values():
		if is_instance_valid(skin):
			skin.hide()
			skin.queue_free()
	_buttons.clear()
	_skins.clear()
	_regions.clear()
	_atlas = null

func _install(context: String) -> Dictionary:
	var controls := _controls()
	var entries := {}
	var crops: Array[Rect2i] = []
	var screen := Rect2i(Vector2i.ZERO, _physical)
	for role in _roles_for_context(context):
		var button := controls.get(role) as Button
		if not is_instance_valid(button) or not button.is_visible_in_tree():
			_report["probe_error"] = "Missing visible role: " + str(role)
			return {}
		var t := ShellProfile.project(button)
		var crop := ShellProfile.crop_for(t, button.size)
		if t.x.x <= 0.0 or t.y.y <= 0.0 or not is_zero_approx(t.x.y) or not is_zero_approx(t.y.x) or not crop.has_area() or not screen.encloses(crop):
			return {}
		var ancestor: Node = button
		while ancestor is Control:
			var control := ancestor as Control
			if control.clip_contents and not Profile.interior(ShellProfile.project(control), Rect2(Vector2.ZERO, control.size)).encloses(crop):
				_report["probe_error"] = "Clip containment failed: " + str(role)
				return {}
			ancestor = control.get_parent()
		for other in crops:
			if crop.intersects(other):
				return {}
		crops.append(crop)
		var original := _view._draw_archive_command.bind(button, _lamp(role))
		if not button.draw.is_connected(original):
			_report["probe_error"] = "Original painter not connected: " + str(role)
			return {}
		button.draw.disconnect(original)
		_buttons[role] = button
		button.draw.connect(_paint.bind(role))
		entries[role] = {"axis_x":t.x, "axis_y":t.y, "origin":t.origin, "extent":button.size,
			"crop":crop, "vertical":false, "clip_contents":button.clip_contents}
	return {"entries":entries, "crops":crops}

# Canonical images belong to one palette, eight authored roles, five states.
# Compare actual backing and captured prefix across every applicable context.
func _probe_context(palette: String, context: String, canonical: Dictionary) -> bool:
	if not await _prepare(palette, "data_reader" if context == "expanded_reader" else context):
		return false
	if context == "expanded_reader":
		_view._toggle_reader_expanded()
		await _settle()
	var installed := _install(context)
	if installed.is_empty():
		_clear_probe()
		return false
	var entries: Dictionary = installed.entries
	var crops: Array[Rect2i] = installed.crops
	_set_stage("blank")
	var blank := await _capture()
	if blank == null:
		return false
	for role in entries:
		var entry: Dictionary = entries[role]
		var backing := blank.get_region(entry.crop)
		if canonical.has(role):
			var prior: Dictionary = canonical[role]
			if not Profile.matches(prior.entry, entry) or backing.get_data() != prior.backing.get_data():
				_report["probe_error"] = "Backing or geometry varies across contexts: " + str(role)
				return false
		else:
			canonical[role] = {"entry":entry, "backing":backing, "states":{}}
	for mode in MODES:
		_set_stage("prefix", int(mode))
		var capture := await _capture()
		if capture == null or not Generator.outside_bank_matches(capture, blank, crops):
			_report["probe_error"] = "Prefix spills outside reserved crops"
			return false
		for role in entries:
			var clipped := capture.get_region(entries[role].crop)
			var prior: Dictionary = canonical[role]
			if clipped.get_data() == prior.backing.get_data():
				_report["probe_error"] = "Blank prefix: " + str(role)
				return false
			if prior.states.has(int(mode)):
				var previous: Image = prior.states[int(mode)]
				if clipped.get_data() != previous.get_data():
					_report["probe_error"] = "Prefix pixels vary across contexts: " + str(role)
					return false
			else:
				for previous: Image in prior.states.values():
					if clipped.get_data() == previous.get_data():
						_report["probe_error"] = "Duplicate prefix state: " + str(role)
						return false
				prior.states[int(mode)] = clipped
	var sizes: Array[Vector2i] = []
	for role in entries:
		for mode in MODES:
			var image: Image = canonical[role].states[int(mode)]
			sizes.append(image.get_size())
	var packed := Generator.pack_sizes(sizes)
	if packed.is_empty():
		return false
	var atlas := Image.create_empty(packed.size.x, packed.size.y, false, Image.FORMAT_RGBA8)
	atlas.fill(Color.BLACK)
	var n := 0
	for role in entries:
		_regions[role] = {}
		for mode in MODES:
			var region: Rect2i = packed.regions[n]
			Generator.blit_padded(atlas, canonical[role].states[int(mode)], region)
			_regions[role][int(mode)] = region
			n += 1
	# Developer-only transient texture, not a runtime rasterization path.
	_atlas = ImageTexture.create_from_image(atlas)
	for role in entries:
		var button: Button = _buttons[role]
		var skin := Node2D.new()
		skin.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		skin.hide()
		skin.transform = button.get_transform()
		skin.draw.connect(_paint_skin.bind(role))
		button.get_parent().add_child(skin)
		button.get_parent().move_child(skin, button.get_index())
		_skins[role] = skin
	# Native full painter vs baked prefix + native lamp/caption/focus.
	# Every mode with both lamp states; alternate focus state as a suffix probe.
	for mode in MODES:
		for indicator in [false, true]:
			_set_stage("native", int(mode), indicator, indicator)
			var native := await _capture()
			_set_stage("replay", int(mode), indicator, indicator)
			var first := await _capture(1)
			var settled := await _capture()
			var compare_begin := Time.get_ticks_usec()
			var first_max := 0
			var settled_max := 0
			var role_deltas := {}
			for role in entries:
				var crop: Rect2i = entries[role].crop
				var a := _timing.compare_crop(native, first, crop)
				var b := _timing.compare_crop(native, settled, crop)
				role_deltas[role] = [a,b]
				first_max = maxi(first_max, a)
				settled_max = maxi(settled_max, b)
			var outside: bool = Generator.outside_bank_matches(first, native, crops) and Generator.outside_bank_matches(settled, native, crops)
			_timing.record("pixel_compare",compare_begin)
			_report.cases.append({"palette":palette,"context":context,"mode":int(mode),"lamp_on":indicator,
				"focus":indicator,"roles":role_deltas,"first_max_delta":first_max,"settled_max_delta":settled_max,"outside_exact":outside})
			_write_report()
			if first_max > 1 or settled_max > 1 or not outside:
				_report["probe_error"] = "Compact replay differs from full native painter"
				return false
	_clear_probe()
	return true

# Persist only the complete canonical bank after the already-proven
# per-context comparisons. Generated PNGs are opaque lossless native pixels.
func _save_profile(palette: String, canonical: Dictionary, packing: Dictionary) -> Dictionary:
	var extent: Vector2i = packing.size
	var atlas := Image.create_empty(extent.x, extent.y, false, Image.FORMAT_RGBA8)
	atlas.fill(Color.BLACK)
	var entries := {}
	var index := 0
	for role in ROLES:
		var entry: Dictionary = canonical[role].entry.duplicate(true)
		entry["regions"] = {}
		for mode in MODES:
			var region: Rect2i = packing.regions[index]
			Generator.blit_padded(atlas, canonical[role].states[int(mode)], region)
			entry.regions[str(mode)] = region
			index += 1
		entries[role] = entry
	if not CompactProfile.regions_valid(entries, extent, _physical):
		return {}
	var sources := CompactProfile.source_hashes()
	if sources.is_empty():
		return {}
	var path := CompactProfile.profile_path(_driver, _physical, palette)
	var png_path := path.get_basename() + ".png"
	if atlas.save_png(ProjectSettings.globalize_path(png_path)) != OK:
		return {}
	var reloaded := Image.load_from_file(ProjectSettings.globalize_path(png_path))
	if reloaded == null or reloaded.is_empty():
		return {}
	reloaded.convert(Image.FORMAT_RGBA8)
	if reloaded.get_data() != atlas.get_data():
		return {}
	var file := FileAccess.open(ProjectSettings.globalize_path(path), FileAccess.WRITE)
	if file == null:
		return {}
	var metadata := {"schema":CompactProfile.SCHEMA, "driver":_driver, "physical":_physical,
		"logical":_logical, "palette":palette, "sources":sources, "atlas_size":extent, "entries":entries}
	file.store_string("[gd_resource type=\"Resource\" load_steps=2 format=3]\n\n[ext_resource type=\"Texture2D\" path=\"%s\" id=\"1_atlas\"]\n\n[resource]\nmetadata/atlas = ExtResource(\"1_atlas\")\n" % png_path)
	for key in metadata:
		file.store_string("metadata/%s = %s\n" % [key, var_to_str(metadata[key])])
	file.close()
	return {"resource":path,"png":png_path,"sha256":FileAccess.get_sha256(png_path),"png_exact":true}

func _run() -> void:
	if write_profiles and DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(CompactProfile.DIRECTORY)) != OK:
		_fail("Cannot create compact asset directory")
		return
	_report["compact_sources"] = CompactProfile.source_hashes()
	for palette in P.IDS:
		var canonical := {}
		for context in PROBE_CONTEXTS:
			print("DATA COMPACT PROBE: ", palette, " / ", context)
			if not await _probe_context(palette, context, canonical):
				_clear_probe()
				_fail("Compact feasibility rejected: %s / %s / %s" % [palette, context, _report.get("probe_error", "inspect manifest")])
				return
		var sizes: Array[Vector2i] = []
		var geometry := {}
		for role in ROLES:
			if not canonical.has(role) or canonical[role].states.size() != MODES.size():
				_fail("Incomplete compact candidate bank")
				return
			geometry[role] = var_to_str(canonical[role].entry)
			for mode in MODES:
				var image: Image = canonical[role].states[int(mode)]
				sizes.append(image.get_size())
		var packing := Generator.pack_sizes(sizes)
		if packing.is_empty():
			_fail("Compact candidate bank exceeds bounded page")
			return
		var extent: Vector2i = packing.size
		var row := {"palette":palette,"roles":geometry,"regions":sizes.size(),
			"estimated_atlas_size":str(extent),"rgba8_bytes":extent.x*extent.y*4}
		if write_profiles:
			var saved := _save_profile(palette, canonical, packing)
			if saved.is_empty():
				_fail("Compact profile write/validation failed: " + palette)
				return
			row.merge(saved)
		_report.profiles.append(row)
		_write_report()
	_complete = _report.profiles.size() == P.IDS.size()
	_report["complete"] = _complete
	_finish("DATA COMPACT BAKE " + ("GENERATION" if write_profiles else "PROBE") + " COMPLETE")
