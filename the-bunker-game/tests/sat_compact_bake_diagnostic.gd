extends Control
## Real standalone application framebuffer; same source painter, capture
## prefix, padded packing and independent sibling replay as DATA compact.
## Never run a capture or readback during ordinary gameplay.
const Shared = preload("res://tests/shared_graphics_compare.gd")
const BakeRun = preload("res://tests/bake_diagnostic_run.gd")
var _timing := BakeRun.new()
const Generator = preload("res://tests/shell_bake_generate.gd")
const Pixels = preload("res://tests/data_bake_diagnostic.gd")
const Profile = preload("res://ui/instrumentation/sat_compact_profile.gd")
const Geometry = preload("res://ui/instrumentation/data_compact_profile.gd")
const Match = preload("res://ui/instrumentation/data_baked_profile.gd")
const P = preload("res://ui/palettes.gd")
const Report = preload("res://simulation/debug/profile_report.gd")
const Page = preload("res://ui/satellite_page.gd")
# Capture both physical dishes, both operating modes and the two
# mutually exclusive preview contexts. No synthetic gameplay data.
const CONTEXTS := [["sat_ctrl_01","std"],["sat_ctrl_02","std"],["sat_ctrl_01","lr"],
	["sat_ctrl_02","lr"],["sat_ctrl_01","target"],["sat_ctrl_02","rack"]]
@export var verify_only := false
var _fixture: Shared
var _view: Page
var _physical := Vector2i.ZERO
var _logical := Vector2.ZERO
var _driver := ""
var _output := ""
var _report := {}
var _complete := false
var _error := ""

func _ready() -> void:
	if DisplayServer.get_name() == "headless" or Engine.is_embedded_in_editor() or RenderingServer.get_current_rendering_method() != "gl_compatibility":
		push_error("SAT compact bake requires standalone Compatibility")
		get_tree().quit(2)
		return
	_driver = RenderingServer.get_current_rendering_driver_name()
	_output = Report.directory().path_join("sat_compact_bake_%s_%s_%d" % ["verify" if verify_only else "generate",Time.get_datetime_string_from_system(true).replace(":","-"),OS.get_process_id()])
	_report = Report.metadata()
	_report.merge({"protocol":"sat-compact-bake-v1","verify_only":verify_only,"complete":false,"profiles":[],"cases":[],"sources":Profile.source_hashes()})
	var selection_error := _timing.configure(verify_only,P.IDS)
	if DirAccess.make_dir_recursive_absolute(_output) != OK or _report.sources.is_empty():
		_finish("Source identity or report directory unavailable")
		return
	if not selection_error.is_empty():
		_finish(selection_error)
		return
	_fixture = Shared.new()
	_fixture.test_mode = true
	_fixture._shared_tier = "comms"
	add_child(_fixture)
	_fixture.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fixture.set_process_input(false)
	_fixture.app.preferences.show_fps = false
	_fixture.app.shell.set_fps_overlay_enabled(false)
	_timing.configure_fixture(_fixture.app,_report)
	get_viewport().gui_disable_input = true
	await get_tree().create_timer(1.0).timeout
	_physical = get_window().size
	_logical = get_viewport_rect().size
	_report["physical"] = str(_physical)
	_report["logical"] = str(_logical)
	_report["driver"] = _driver
	_report["projection"] = str(get_viewport().get_final_transform())
	if not _timing.target_matches(_driver,_physical,_logical):
		_finish("Actual display/driver differs from requested native target")
		return
	if _physical not in Generator.TARGETS or _logical != Vector2(Generator.logical_size(_physical)):
		_finish("Select supported native fullscreen resolution in CONFIG")
		return
	if not verify_only and DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(Profile.DIRECTORY)) != OK:
		_finish("Cannot create SAT compact bank directory")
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

func _finish(reason: String = "") -> void:
	_complete = reason.is_empty()
	_report["complete"] = _complete
	_report["error"] = reason
	_write_report(true)
	var backdrop := ColorRect.new()
	backdrop.color = Color("#15110b")
	add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var label := Label.new()
	label.text = ("SAT COMPACT BAKE COMPLETE" if _complete else "SAT COMPACT BAKE FAILED / "+reason)+"\n"+_output+"\nESC TO EXIT"
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	backdrop.add_child(label)
	label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	get_viewport().gui_disable_input = false
	if not _complete:
		push_error(reason)
	if _timing.auto_exit:
		get_tree().quit(0 if _complete else 2)

func _capture(frames: int = 4) -> Image:
	var begin := Time.get_ticks_usec()
	for i in range(frames):
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	_timing.record("frame_wait",begin)
	begin = Time.get_ticks_usec()
	var image := get_viewport().get_texture().get_image()
	_timing.record("framebuffer_readback",begin)
	if image == null or image.is_empty() or image.get_size() != _physical or get_window().size != _physical or get_viewport_rect().size != _logical or not get_window().has_focus():
		return null
	begin = Time.get_ticks_usec()
	image.convert(Image.FORMAT_RGBA8)
	_timing.record("image_format",begin)
	return image

func _prepare(palette: String, context: Array) -> bool:
	if is_instance_valid(_view):
		_view.set_compact_bake_profile(null)
	_fixture.app.preferences.palette = palette
	var begin := Time.get_ticks_usec()
	_error = _fixture.prepare_case({"page":context[0],"frozen":true,"rate":1},_timing.record_fixture)
	_timing.record("fixture_prepare",begin)
	if not _error.is_empty():
		return false
	_view = _fixture.app._satellite as Page
	if not is_instance_valid(_view):
		return false
	_fixture.app.shell._fps_timer.stop()
	if context[1] == "lr":
		var outcome: Dictionary = _fixture.app.station_session.satellite_command("mode",_view.terminal_id,"LONG RANGE")
		if not outcome.accepted:
			_error = "LONG RANGE command rejected: "+str(outcome)
			return false
		_fixture.app._refresh_overview()
		if not _view._long_range:
			return false
	elif context[1] == "target":
		_view._open_target("LEO-017")
		if not _view._target_preview:
			return false
	elif context[1] == "rack":
		_view._open_rack()
		if not _view._rack_preview:
			return false
	return await _capture() != null

func _stage(controls: Dictionary, stage: String, mode: int = -1, indicator: bool = false) -> void:
	for button in controls.values():
		button.set_bake_capture(stage,mode,indicator,indicator)

func _geometry(controls: Dictionary) -> Dictionary:
	var entries := {}
	var crops: Array[Rect2i] = []
	for role in controls:
		if role not in Profile.ROLES:
			_error = "Unexpected role: "+str(role)
			return {}
		var actual := Geometry.geometry(controls[role])
		if actual.is_empty():
			_error = "Projection/clip rejected: "+str(role)
			return {}
		var crop: Rect2i = actual.crop
		for prior in crops:
			if prior.intersects(crop):
				_error = "Simultaneous crops overlap: "+str(role)
				return {}
		crops.append(crop)
		entries[role] = actual
	return {"entries":entries,"crops":crops}

func _capture_prefixes(controls: Dictionary, installed: Dictionary, canonical: Dictionary) -> bool:
	var entries: Dictionary = installed.entries
	var crops: Array[Rect2i] = installed.crops
	_stage(controls,"blank")
	var blank := await _capture()
	if blank == null:
		return false
	for role in entries:
		var entry: Dictionary = entries[role]
		var backing := blank.get_region(entry.crop)
		if canonical.has(role):
			if not Match.matches(canonical[role].entry,entry) or canonical[role].backing.get_data() != backing.get_data():
				_error = "Backing or projection differs across contexts: "+str(role)
				return false
		else:
			canonical[role] = {"entry":entry,"backing":backing,"states":{}}
	for mode in Profile.MODES:
		_stage(controls,"prefix",int(mode))
		var image := await _capture()
		if image == null or not Generator.outside_bank_matches(image,blank,crops):
			_error = "Physical prefix spills outside reserved crops"
			return false
		for role in entries:
			var clipped := image.get_region(entries[role].crop)
			var prior: Dictionary = canonical[role]
			if clipped.get_data() == prior.backing.get_data():
				_error = "Blank prefix: "+str(role)
				return false
			if prior.states.has(int(mode)):
				if prior.states[int(mode)].get_data() != clipped.get_data():
					_error = "Prefix differs across contexts: "+str(role)
					return false
			else:
				prior.states[int(mode)] = clipped
	_stage(controls,"native")
	return true

func _pack(canonical: Dictionary) -> Dictionary:
	var sizes: Array[Vector2i] = []
	var roles: Array = canonical.keys()
	roles.sort()
	for role in roles:
		for mode in Profile.MODES:
			var image: Image = canonical[role].states[int(mode)]
			sizes.append(image.get_size())
	var packed := Generator.pack_sizes(sizes)
	if packed.is_empty():
		return {}
	var extent: Vector2i = packed.size
	var atlas := Image.create_empty(extent.x,extent.y,false,Image.FORMAT_RGBA8)
	atlas.fill(Color.BLACK)
	var entries := {}
	var index := 0
	for role in roles:
		var entry: Dictionary = canonical[role].entry.duplicate(true)
		entry["regions"] = {}
		for mode in Profile.MODES:
			var region: Rect2i = packed.regions[index]
			Generator.blit_padded(atlas,canonical[role].states[int(mode)],region)
			entry.regions[str(mode)] = region
			index += 1
		entries[role] = entry
	return {"image":atlas,"entries":entries,"extent":extent}

func _metadata(palette: String, packed: Dictionary) -> Dictionary:
	return {"schema":Profile.SCHEMA,"driver":_driver,"physical":_physical,"logical":_logical,"palette":palette,
		"sources":_report.sources,"atlas_size":packed.extent,"entries":packed.entries}

func _transient(palette: String, packed: Dictionary) -> Resource:
	var profile := Resource.new()
	var metadata := _metadata(palette,packed)
	for key in metadata:
		profile.set_meta(key,metadata[key])
	profile.set_meta("atlas",ImageTexture.create_from_image(packed.image))
	return profile

func _compare(palette: String, context: Array, controls: Dictionary, installed: Dictionary, profile: Resource) -> bool:
	var entries: Dictionary = profile.get_meta("entries",{})
	for role in controls:
		if not Match.matches(entries.get(role,{}),installed.entries[role]):
			_error = "Profile geometry mismatch: "+str(role)
			return false
	_view.set_compact_bake_profile(profile)
	var crops: Array[Rect2i] = installed.crops
	var modes: Array = Profile.MODES.duplicate()
	if _timing.tier == "quick":
		modes = [BaseButton.DRAW_NORMAL,BaseButton.DRAW_PRESSED,BaseButton.DRAW_DISABLED]
	modes.append(-1)
	for mode in modes:
		for indicator in ([false] if mode == -1 else [false,true]):
			_stage(controls,"native",int(mode),indicator)
			var native := await _capture(_timing.comparison_frames)
			_stage(controls,"replay",int(mode),indicator)
			var first := await _capture(1)
			var first_status := _view.compact_bake_status()
			var settled := await _capture(_timing.comparison_frames)
			var settled_status := _view.compact_bake_status()
			var compare_begin := Time.get_ticks_usec()
			var worst_first := 0
			var worst_settled := 0
			var deltas := {}
			for role in controls:
				var crop: Rect2i = installed.entries[role].crop
				var a := _timing.compare_crop(native,first,crop)
				var b := _timing.compare_crop(native,settled,crop)
				deltas[role] = [a,b]
				worst_first = maxi(worst_first,a)
				worst_settled = maxi(worst_settled,b)
			var outside: bool = native != null and first != null and settled != null and Generator.outside_bank_matches(first,native,crops) and Generator.outside_bank_matches(settled,native,crops)
			_timing.record("pixel_compare",compare_begin)
			var passed: bool = outside and worst_first <= 1 and worst_settled <= 1 and int(first_status.baked) == controls.size() and int(settled_status.baked) == controls.size()
			_report.cases.append({"palette":palette,"context":context,"mode":mode,"indicator":indicator,"roles":deltas,
				"first_max_delta":worst_first,"settled_max_delta":worst_settled,"outside_exact":outside,
				"first_coverage":first_status,"settled_coverage":settled_status,"passed":passed})
			_write_report()
			if not passed:
				_error = "Native/replay framebuffer or coverage mismatch"
				return false
	_view.set_compact_bake_profile(null)
	_stage(controls,"")
	return true

func _save(palette: String, packed: Dictionary) -> Dictionary:
	var path := Profile.path_for(_driver,_physical,palette)
	var png_path := path.get_basename()+".png"
	var image: Image = packed.image
	if image.save_png(ProjectSettings.globalize_path(png_path)) != OK:
		return {}
	var reload := Image.load_from_file(ProjectSettings.globalize_path(png_path))
	if reload == null or reload.is_empty():
		return {}
	reload.convert(Image.FORMAT_RGBA8)
	if reload.get_data() != image.get_data():
		return {}
	var file := FileAccess.open(ProjectSettings.globalize_path(path),FileAccess.WRITE)
	if file == null:
		return {}
	file.store_string("[gd_resource type=\"Resource\" load_steps=2 format=3]\n\n[ext_resource type=\"Texture2D\" path=\"%s\" id=\"1_atlas\"]\n\n[resource]\nmetadata/atlas = ExtResource(\"1_atlas\")\n" % png_path)
	var metadata := _metadata(palette,packed)
	for key in metadata:
		file.store_string("metadata/%s = %s\n" % [key,var_to_str(metadata[key])])
	file.close()
	return {"resource":path,"png":png_path,"png_exact":true,"sha256":FileAccess.get_sha256(png_path)}

func _run() -> void:
	# Complete the generation and transient replay checks for every palette
	# before writing any permanent assets.
	var pending := {}
	for palette in _timing.selected_palettes(P.IDS):
		var canonical := {}
		var packed := {}
		var profile: Resource
		if verify_only:
			profile = Profile.load_profile(_driver,_physical,_logical,palette)
			if profile == null:
				_finish("Missing or stale imported profile: "+palette)
				return
			var path := Profile.path_for(_driver,_physical,palette)
			var atlas: Texture2D = profile.get_meta("atlas")
			var imported := atlas.get_image()
			var png := Image.load_from_file(path.get_basename()+".png")
			if imported == null or png == null or imported.is_empty() or png.is_empty():
				_finish("Cannot inspect imported atlas: "+palette)
				return
			imported.convert(Image.FORMAT_RGBA8)
			png.convert(Image.FORMAT_RGBA8)
			if imported.get_size() != png.get_size() or imported.get_data() != png.get_data():
				_finish("Lossless import mismatch: "+palette)
				return
		else:
			for context in CONTEXTS:
				print("SAT COMPACT CAPTURE: ",palette," / ",context)
				if not await _prepare(palette,context):
					_finish("Cannot prepare context: "+str(context)+" / "+_error)
					return
				var controls := _view.compact_bake_roles()
				var installed := _geometry(controls)
				if installed.is_empty() or not await _capture_prefixes(controls,installed,canonical):
					_finish("Capture rejected: "+palette+" / "+str(context)+" / "+_error)
					return
			packed = _pack(canonical)
			if packed.is_empty() or not Profile.regions_valid(packed.entries,packed.extent,_physical):
				_finish("Incomplete or oversized bank: "+palette+" roles "+str(canonical.keys()))
				return
			profile = _transient(palette,packed)
		for context in CONTEXTS:
			print("SAT COMPACT VERIFY: ",palette," / ",context)
			if not await _prepare(palette,context):
				_finish("Cannot prepare verification context: "+str(context))
				return
			var controls := _view.compact_bake_roles()
			var installed := _geometry(controls)
			if installed.is_empty() or not await _compare(palette,context,controls,installed,profile):
				_finish("Replay rejected: "+palette+" / "+str(context)+" / "+_error)
				return
		if verify_only:
			_report.profiles.append({"palette":palette,"import_exact":true,"roles":Profile.ROLES.size()})
		else:
			pending[palette] = packed
		_write_report()
	for palette in pending:
		var saved := _save(palette,pending[palette])
		if saved.is_empty():
			_finish("Profile write failed; do not commit partial outputs: "+palette)
			return
		saved.merge({"palette":palette,"roles":Profile.ROLES.size(),"atlas_size":str(pending[palette].extent)})
		_report.profiles.append(saved)
	_finish()
