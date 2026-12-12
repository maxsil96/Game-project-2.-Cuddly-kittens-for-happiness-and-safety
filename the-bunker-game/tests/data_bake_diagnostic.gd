extends Control
## Native-window cartridge-only developer capture. Real application, real
## archive fixture, no synthetic approximation of shelf layout or backing.
const Shared = preload("res://tests/shared_graphics_compare.gd")
const BakeRun = preload("res://tests/bake_diagnostic_run.gd")
var _timing := BakeRun.new()
const Generator = preload("res://tests/shell_bake_generate.gd")
const Profile = preload("res://ui/instrumentation/data_baked_profile.gd")
const DataPage = preload("res://ui/data_page.gd")
const InstrumentDraw = preload("res://ui/instrumentation/instrument_draw.gd")
const ShellProfile = preload("res://ui/instrumentation/shell_baked_profile.gd")
const P = preload("res://ui/palettes.gd")
const Report = preload("res://simulation/debug/profile_report.gd")
const CONTEXTS := ["data_dashboard", "data_browser", "data_reader"]
# selected, hovered, pressed; visual-only state override, not commands.
const SKIN_STATES := [[false,false,false], [false,true,false], [false,false,true], [false,true,true]]
const FULL_STATES := [[false,false,false], [false,true,false], [true,false,false],
	[false,false,true], [false,true,true], [true,false,true]]
@export var verify_only := false
var _fixture: Shared
var _view: DataPage
var _physical := Vector2i.ZERO
var _logical := Vector2.ZERO
var _driver := ""
var _output := ""
var _report := {}
var _complete := false

func _diagnostic_kind() -> String:
	return "verify" if verify_only else "generate"

func _diagnostic_protocol() -> String:
	return "data-bake-verify-v1" if verify_only else "data-bake-generate-v1"

func _ready() -> void:
	if DisplayServer.get_name() == "headless" or Engine.is_embedded_in_editor() or RenderingServer.get_current_rendering_method() != "gl_compatibility":
		push_error("DATA bake diagnostic requires a standalone Compatibility display")
		get_tree().quit(2)
		return
	_driver = RenderingServer.get_current_rendering_driver_name()
	_output = Report.directory().path_join("data_bake_%s_%s_%d" % [_diagnostic_kind(), Time.get_datetime_string_from_system(true).replace(":", "-"), OS.get_process_id()])
	_report = Report.metadata()
	_report.merge({"protocol":_diagnostic_protocol(),
		"driver":_driver, "gpu":RenderingServer.get_video_adapter_name(), "complete":false,
		"profiles":[], "inventory":[], "cases":[], "compact_inventory":[], "sources":Profile.source_hashes()})
	var selection_error := _timing.configure(_diagnostic_kind() in ["verify","compact_verify"],P.IDS)
	if DirAccess.make_dir_recursive_absolute(_output) != OK:
		_fail("Cannot create report directory")
		return
	if _report.sources.is_empty():
		_fail("Source fingerprint inventory unavailable")
		return
	if not selection_error.is_empty():
		_fail(selection_error)
		return
	_fixture = Shared.new()
	_fixture.test_mode = true
	_fixture._shared_tier = "data"
	add_child(_fixture)
	_fixture.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fixture.set_process_input(false)
	_fixture.app.preferences.show_fps = false
	_fixture.app.shell.set_fps_overlay_enabled(false)
	_timing.configure_fixture(_fixture.app,_report)
	# No incidental pointer interaction during synthetic appearance captures.
	get_viewport().gui_disable_input = true
	await get_tree().create_timer(1.0).timeout
	_physical = get_window().size
	_logical = get_viewport_rect().size
	_report["physical"] = str(_physical)
	_report["logical"] = str(_logical)
	_report["projection"] = str(get_viewport().get_final_transform())
	if not _timing.target_matches(_driver,_physical,_logical):
		_fail("Actual display/driver differs from requested native target")
		return
	if _physical not in Generator.TARGETS or _logical != Vector2(Generator.logical_size(_physical)):
		_fail("Set the actual supported native fullscreen resolution in CONFIG first")
		return
	if not verify_only and DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(Profile.DIRECTORY)) != OK:
		_fail("Cannot create DATA asset directory")
		return
	await _run()

func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		if not _complete:
			_report["interrupted"] = true
			_write_report(true)
		get_tree().quit(0 if _complete else 2)

func _write_report(force: bool = false) -> void:
	_timing.checkpoint(_report,_output.path_join("manifest.json"),force)

func _finish(message: String) -> void:
	_write_report(true)
	var backdrop := ColorRect.new()
	backdrop.color = Color("#15110b")
	add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var label := Label.new()
	label.text = message + "\n" + _output + "\nESC TO EXIT"
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_color_override("font_color", Color("#ffe0a3"))
	backdrop.add_child(label)
	label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	get_viewport().gui_disable_input = false
	if _timing.auto_exit:
		get_tree().quit(0 if _complete else 2)

func _fail(reason: String) -> void:
	_report["error"] = reason
	_finish("DATA BAKE FAILED\n" + reason)
	push_error(reason)

func _settle(frames: int = 4) -> void:
	var begin := Time.get_ticks_usec()
	for i in range(frames):
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	_timing.record("frame_wait",begin)

func _capture(frames: int = 4) -> Image:
	await _settle(frames)
	var begin := Time.get_ticks_usec()
	var image := get_viewport().get_texture().get_image()
	_timing.record("framebuffer_readback",begin)
	if image == null or image.is_empty() or image.get_size() != _physical or get_window().size != _physical or get_viewport_rect().size != _logical:
		return null
	begin = Time.get_ticks_usec()
	image.convert(Image.FORMAT_RGBA8)
	_timing.record("image_format",begin)
	return image

func _prepare(palette: String, context: String) -> bool:
	_fixture.app.preferences.palette = palette
	var begin := Time.get_ticks_usec()
	var reason := _fixture.prepare_case({"page":context, "rate":1, "frozen":true},_timing.record_fixture)
	_timing.record("fixture_prepare",begin)
	if not reason.is_empty():
		_report["fixture_error"] = reason
		return false
	_view = _fixture.app._archive_page as DataPage
	if not is_instance_valid(_view):
		return false
	_view.set_cartridge_baking(false)
	_view.set_compact_baking(false)
	_fixture.app.shell._fps_timer.stop()
	await _settle()
	return _fixture._data_case_matches(context)

func _crops(entries: Dictionary) -> Array[Rect2i]:
	var result: Array[Rect2i] = []
	if entries.size() != Profile.SLOT_COUNT:
		return result
	for slot in range(Profile.SLOT_COUNT):
		var entry: Dictionary = entries.get(str(slot), {})
		var crop: Rect2i = entry.get("crop", Rect2i())
		if crop.size.x <= 0 or crop.size.y <= 0 or not Rect2i(Vector2i.ZERO, _physical).encloses(crop):
			return []
		for other in result:
			if other.intersects(crop):
				return []
		result.append(crop)
	return result

static func same_geometry(a: Dictionary, b: Dictionary) -> bool:
	if a.size() != Profile.SLOT_COUNT or b.size() != Profile.SLOT_COUNT:
		return false
	for slot in range(Profile.SLOT_COUNT):
		if not Profile.matches(a.get(str(slot), {}), b.get(str(slot), {})):
			return false
	return true

# Compare the actual full-viewport captures; no omitted outside regions.
# Inside the cartridge crop use the established one-channel-level tolerance.
static func crop_delta(a: Image, b: Image, crop: Rect2i) -> int:
	return BakeRun.crop_delta(a,b,crop)

static func uniform_backing(image: Image, crop: Rect2i, expected: Color) -> bool:
	var sample := image.get_region(crop)
	var color := sample.get_pixel(0, 0)
	if absf(color.r - expected.r) > 1.0/255.0 or absf(color.g - expected.g) > 1.0/255.0 or absf(color.b - expected.b) > 1.0/255.0 or color.a != 1.0:
		return false
	var flat := Image.create_empty(crop.size.x, crop.size.y, false, Image.FORMAT_RGBA8)
	flat.fill(color)
	return sample.get_data() == flat.get_data()

# Inventory only: actual native controls, no new painting or profile schema.
# Lamp and focus remain native. Confirm the nine ordered cap commands do
# not depend on selector lamp state before proposing a separate skin.
static func compact_prefix_invariant(extent: Vector2, palette: String, caption: String, pixels: int, lamp: bool) -> bool:
	var font := P.technical_font()
	for mode in [BaseButton.DRAW_NORMAL, BaseButton.DRAW_HOVER, BaseButton.DRAW_PRESSED, BaseButton.DRAW_HOVER_PRESSED, BaseButton.DRAW_DISABLED]:
		var off := InstrumentDraw.compact_button_plan(Rect2(Vector2.ZERO, extent), caption, palette, font, pixels, mode, lamp, false, false)
		var on := InstrumentDraw.compact_button_plan(Rect2(Vector2.ZERO, extent), caption, palette, font, pixels, mode, lamp, lamp, true)
		if off.is_empty() or on.is_empty():
			return false
		var first := InstrumentDraw.compact_geometry_source(off)
		var second := InstrumentDraw.compact_geometry_source(on)
		if first.size() < 9 or second.size() < 9 or first.slice(0, 9) != second.slice(0, 9):
			return false
	return true

func _compact_inventory(palette: String, context: String) -> void:
	# Identity by authored role, not caption or anonymous generated node name.
	var candidates := {
		"workspace_archive":_view._workspace_buttons.get("ARCHIVE"),
		"workspace_software":_view._workspace_buttons.get("SOFTWARE"),
		"register_prev":_view._generated_prev, "register_next":_view._generated_next,
		"register_open":_view._generated_open, "header_sort":_view._header_sort,
		"header_expand":_view._reader_expand, "header_index":_view._index_button,
		"browser_prev":_view._newer, "browser_next":_view._older,
		"browser_open":_view._open, "reader_prev":_view._reader_prev, "reader_next":_view._reader_next}
	var controls := {}
	var crops: Dictionary = {}
	var screen := Rect2i(Vector2i.ZERO, _physical)
	for role in candidates:
		var button := candidates[role] as Button
		if not is_instance_valid(button) or not button.is_visible_in_tree():
			continue
		var t := ShellProfile.project(button)
		var crop := ShellProfile.crop_for(t, button.size)
		var contained: bool = crop.has_area() and screen.encloses(crop)
		var ancestor: Node = button
		while ancestor is Control:
			var control := ancestor as Control
			if control.clip_contents:
				contained = contained and Profile.interior(ShellProfile.project(control), Rect2(Vector2.ZERO, control.size)).encloses(crop)
			ancestor = control.get_parent()
		var lamp: bool = str(role).begins_with("workspace_")
		var axis_aligned: bool = t.x.x > 0.0 and t.y.y > 0.0 and is_zero_approx(t.x.y) and is_zero_approx(t.y.x)
		controls[role] = {"caption":button.text, "lamp":lamp, "mode":int(button.get_draw_mode()), "disabled":button.disabled,
			"focused":button.has_focus(), "extent":[button.size.x, button.size.y], "clip_contents":button.clip_contents,
			"axis_x":[t.x.x,t.x.y], "axis_y":[t.y.x,t.y.y], "origin":[t.origin.x,t.origin.y],
			"crop":[crop.position.x,crop.position.y,crop.size.x,crop.size.y],
			"within_clip":contained, "axis_aligned":axis_aligned,
			"prefix_invariant":compact_prefix_invariant(button.size, palette, button.text, button.get_theme_font_size("font_size"), lamp),
			"overlapping_roles":[]}
		crops[role] = crop
	var cartridge_entries := _view.cartridge_geometry()
	for role in crops:
		var crop: Rect2i = crops[role]
		for other in crops:
			if role != other and crop.intersects(crops[other]):
				controls[role].overlapping_roles.append(other)
		for slot in cartridge_entries:
			var cartridge: Dictionary = cartridge_entries[slot]
			if not cartridge.is_empty() and crop.intersects(cartridge.crop):
				controls[role].overlapping_roles.append("cartridge_" + str(slot))
	_report.compact_inventory.append({"palette":palette, "context":context, "controls":controls})

func _inventory(palette: String) -> Dictionary:
	var reference := {}
	for context in CONTEXTS:
		if not await _prepare(palette, context):
			return {}
		_compact_inventory(palette, context)
		var entries := _view.cartridge_geometry()
		var valid := _crops(entries).size() == Profile.SLOT_COUNT
		var same: bool = context == CONTEXTS[0] or same_geometry(reference, entries)
		_report.inventory.append({"palette":palette, "context":context, "valid":valid, "matches_dashboard":same,
			"geometry":var_to_str(entries)})
		if context == CONTEXTS[0]:
			reference = entries
		if not valid or not same:
			return {}
		if context == "data_reader":
			_view._toggle_reader_expanded()
			await _settle()
			var hidden: bool = _view.cartridge_geometry().is_empty() and int(_view.cartridge_bake_status().get("total", -1)) == 0
			_report.inventory.append({"palette":palette, "context":"expanded_reader", "no_visible_slots":hidden})
			_compact_inventory(palette, "expanded_reader")
			if not hidden:
				return {}
			_view._toggle_reader_expanded()
			await _settle()
			if not same_geometry(reference, _view.cartridge_geometry()):
				return {}
	return reference

func _generate(palette: String, entries: Dictionary) -> bool:
	if not await _prepare(palette, "data_dashboard") or not same_geometry(entries, _view.cartridge_geometry()):
		return false
	var crops := _crops(entries)
	_view.set_cartridge_capture("blank", SKIN_STATES[0])
	var backdrop := await _capture()
	if backdrop == null:
		return false
	for crop in crops:
		if not uniform_backing(backdrop, crop, P.color(palette, "background")):
			_report["capture_error"] = "Cartridge crop is not uniformly backed by the native shelf"
			return false
	var by_slot: Array = []
	for slot in range(Profile.SLOT_COUNT):
		by_slot.append([])
	for visual in SKIN_STATES:
		_view.set_cartridge_capture("skin", visual)
		var image := await _capture()
		if image == null or not Generator.outside_bank_matches(image, backdrop, crops):
			_report["capture_error"] = "Native skin exceeds reserved crops or outside pixels changed"
			return false
		for slot in range(crops.size()):
			var clipped := image.get_region(crops[slot])
			var bytes := clipped.get_data()
			if bytes == backdrop.get_region(crops[slot]).get_data():
				return false
			for prior: Image in by_slot[slot]:
				if bytes == prior.get_data():
					_report["capture_error"] = "Duplicate native skin state for slot %d" % slot
					return false
			by_slot[slot].append(clipped)
	var sizes: Array[Vector2i] = []
	for slot in range(Profile.SLOT_COUNT):
		for image: Image in by_slot[slot]:
			sizes.append(image.get_size())
	var packed := Generator.pack_sizes(sizes)
	if packed.is_empty():
		return false
	var atlas := Image.create_empty(packed.size.x, packed.size.y, false, Image.FORMAT_RGBA8)
	atlas.fill(Color.BLACK)
	var n := 0
	for slot in range(Profile.SLOT_COUNT):
		entries[str(slot)]["regions"] = {}
		for state_index in range(Profile.STATES.size()):
			var region: Rect2i = packed.regions[n]
			Generator.blit_padded(atlas, by_slot[slot][state_index], region)
			entries[str(slot)].regions[Profile.STATES[state_index]] = region
			n += 1
	if not Profile.regions_valid(entries, atlas.get_size(), _physical):
		return false
	var path := Profile.profile_path(_driver, _physical, palette)
	var png_path := path.get_basename() + ".png"
	if atlas.save_png(ProjectSettings.globalize_path(png_path)) != OK:
		return false
	var loaded := Image.load_from_file(ProjectSettings.globalize_path(png_path))
	if loaded == null or loaded.is_empty():
		return false
	loaded.convert(Image.FORMAT_RGBA8)
	if loaded.get_data() != atlas.get_data():
		return false
	var file := FileAccess.open(ProjectSettings.globalize_path(path), FileAccess.WRITE)
	if file == null:
		return false
	var meta := {"schema":Profile.SCHEMA, "driver":_driver, "physical":_physical,
		"logical":_logical, "palette":palette, "sources":Profile.source_hashes(),
		"atlas_size":atlas.get_size(), "entries":entries}
	file.store_string("[gd_resource type=\"Resource\" load_steps=2 format=3]\n\n[ext_resource type=\"Texture2D\" path=\"%s\" id=\"1_atlas\"]\n\n[resource]\nmetadata/atlas = ExtResource(\"1_atlas\")\n" % png_path)
	for key in meta:
		file.store_string("metadata/%s = %s\n" % [key, var_to_str(meta[key])])
	file.close()
	_view.set_cartridge_capture("")
	_report.profiles.append({"palette":palette, "resource":path, "png":png_path,
		"sha256":FileAccess.get_sha256(png_path), "size":str(atlas.get_size()),
		"rgba8_bytes":atlas.get_data_size(), "regions":n, "png_exact":true})
	return true

func _verify(palette: String, entries: Dictionary) -> bool:
	var profile := Profile.load_profile(_driver, _physical, palette)
	if profile == null or not same_geometry(profile.get_meta("entries", {}), entries):
		_report["verify_error"] = "Missing imported DATA profile or incompatible geometry"
		return false
	var atlas := profile.get_meta("atlas") as Texture2D
	var imported := atlas.get_image()
	var path := Profile.profile_path(_driver, _physical, palette)
	var png := Image.load_from_file(path.get_basename() + ".png")
	if imported == null or png == null or imported.is_empty() or png.is_empty():
		return false
	imported.convert(Image.FORMAT_RGBA8)
	png.convert(Image.FORMAT_RGBA8)
	var exact := imported.get_size() == png.get_size() and imported.get_data() == png.get_data()
	_report.profiles.append({"palette":palette, "resource":path, "import_exact":exact, "regions":24})
	if not exact:
		return false
	var crops := _crops(entries)
	for context in CONTEXTS:
		if not await _prepare(palette, context):
			return false
		for visual in FULL_STATES:
			_view.set_cartridge_baking(false)
			_view.set_cartridge_capture("full", visual)
			var reference := await _capture(_timing.comparison_frames)
			if reference == null or _view.cartridge_bake_status().baked != 0:
				return false
			_view.set_cartridge_baking(true)
			var first := await _capture(1)
			var first_status := _view.cartridge_bake_status()
			var settled := await _capture(_timing.comparison_frames)
			var status := _view.cartridge_bake_status()
			var compare_begin := Time.get_ticks_usec()
			var first_max := 0
			var settled_max := 0
			for crop in crops:
				first_max = maxi(first_max, _timing.compare_crop(reference, first, crop))
				settled_max = maxi(settled_max, _timing.compare_crop(reference, settled, crop))
			var outside := Generator.outside_bank_matches(settled, reference, crops) and Generator.outside_bank_matches(first, reference, crops)
			_timing.record("pixel_compare",compare_begin)
			var row := {"palette":palette, "context":context, "visual":visual,
				"first_coverage":first_status, "settled_coverage":status,
				"first_max_delta":first_max, "settled_max_delta":settled_max, "outside_exact":outside}
			_report.cases.append(row)
			_write_report()
			if first_status.baked != 6 or status.baked != 6 or first_max > 1 or settled_max > 1 or not outside:
				return false
		_view.set_cartridge_capture("")
		if context == "data_reader":
			var before := _view.cartridge_acquisition_status()
			_view._toggle_reader_expanded()
			await _settle()
			var hidden := _view.cartridge_bake_status()
			var hidden_resources := _view.cartridge_acquisition_status()
			_view._toggle_reader_expanded()
			await _settle()
			var recovered := _view.cartridge_bake_status()
			var recovered_resources := _view.cartridge_acquisition_status()
			_report.cases.append({"palette":palette, "context":"expand_collapse", "hidden":hidden, "recovered":recovered,
				"acquisition_before":before, "hidden_resources":hidden_resources, "recovered_resources":recovered_resources})
			if hidden.total != 0 or recovered.baked != 6 or hidden_resources.retained_slots != 0 or hidden_resources.attempts != before.attempts or hidden_resources.releases != int(before.releases) + 1 or recovered_resources.attempts != int(before.attempts) + 1 or recovered_resources.retained_slots != 6 or not bool(recovered_resources.last.get("hash_cache_hit", false)):
				return false
		# Deliberately move one native control off its approved raster phase.
		# Restore it immediately afterwards; no persistent layout change.
		var button := _view._categories[DataPage.FILTERS[0]] as Control
		var original := button.scale
		button.scale = Vector2(1.0, 0.95)
		await _settle()
		var fallback: String = button.baked_skin_status()
		button.scale = original
		await _settle()
		var restored := _view.cartridge_bake_status()
		_report.cases.append({"palette":palette, "context":context, "geometry_fallback":fallback, "recovered":restored})
		if fallback != "geometry_mismatch" or restored.baked != 6:
			return false
		_view.set_cartridge_baking(false)
		if int(_view.cartridge_acquisition_status().retained_slots) != 0:
			return false
	return true

func _run() -> void:
	for palette in _timing.selected_palettes(P.IDS):
		print("DATA BAKE: ", palette, " / ", "verify" if verify_only else "generate")
		var entries := await _inventory(palette)
		_write_report()
		if entries.is_empty():
			_fail("Production cartridge geometry inventory rejected: " + palette)
			return
		var passed := false
		if verify_only:
			passed = await _verify(palette, entries)
		else:
			passed = await _generate(palette, entries)
		_write_report()
		if not passed:
			_fail("Cartridge " + ("verification" if verify_only else "generation") + " rejected: " + palette)
			return
	_report["complete"] = _report.profiles.size() == _timing.selected_palettes(P.IDS).size()
	_complete = _report.complete
	_finish("DATA BAKE " + ("VERIFICATION" if verify_only else "GENERATION") + " COMPLETE")
