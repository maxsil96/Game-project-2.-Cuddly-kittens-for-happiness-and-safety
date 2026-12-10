extends Control
## Standalone developer-only experiment. No production capture, no save or
## preference changes. Output is evidence, not installed runtime artwork.
const P = preload("res://ui/palettes.gd")
const ProbeKey = preload("res://tests/shell_bake_probe_key.gd")
const Report = preload("res://simulation/debug/profile_report.gd")
const STATES := ["disabled", "normal", "selected", "pressed", "selected_pressed"]
const MARGIN := 4
# All four share the same sibling CanvasItem and differ only in filter
# and transform. The v1 same-item linear path is a separate control.
const METHODS := [
	{"id":"M1","filter":CanvasItem.TEXTURE_FILTER_LINEAR,"physical":false},
	{"id":"M2","filter":CanvasItem.TEXTURE_FILTER_NEAREST,"physical":false},
	{"id":"M3","filter":CanvasItem.TEXTURE_FILTER_LINEAR,"physical":true},
	{"id":"M4","filter":CanvasItem.TEXTURE_FILTER_NEAREST,"physical":true}
]
# Laptop exact first-slot observation from PR #87 QUICK. Other targets are
# synthetic first-slot projections, not measured hardware/layout signatures.
const TARGETS := [
	{"id":"1024x600", "logical":Vector2(1024,600), "physical":Vector2(1024,600), "extent":Vector2(139,38), "origin":Vector2(8,557), "observed":false},
	{"id":"1366x768", "logical":Vector2(1067,600), "physical":Vector2(1366,768), "extent":Vector2(145,38), "origin":Vector2(8,557), "observed":true},
	{"id":"2560x1440", "logical":Vector2(1067,600), "physical":Vector2(2560,1440), "extent":Vector2(145,38), "origin":Vector2(8,557), "observed":false}
]
var _viewport: SubViewport
var _back: ColorRect
var _playback: Node2D
var _playback_rect := Rect2()
var _key: ProbeKey
var _label: Label
var _output := ""
var _report: Dictionary = {}
var _aborted := false

# Capture integer-aligned pixels around the actual fractional physical origin.
# The same local transform is used for native painting and texture playback.
static func projection(target: Dictionary) -> Dictionary:
	var factor: Vector2 = target.physical / target.logical
	var projected: Vector2 = target.origin * factor
	var phase := projected - projected.floor()
	var local_origin := Vector2(MARGIN, MARGIN) + phase
	var span: Vector2 = target.extent * factor
	var dims := Vector2i((local_origin + span).ceil()) + Vector2i(MARGIN, MARGIN)
	return {"scale":factor, "phase":phase, "origin":local_origin, "size":dims,
		"destination":Rect2(-local_origin / factor, Vector2(dims) / factor)}

# Compare all RGB and alpha bytes, not just a mean or a perceptual threshold.
static func compare_pixels(a: Image, b: Image) -> Dictionary:
	if a == null or b == null or a.is_empty() or b.is_empty() or a.get_size() != b.get_size():
		return {"valid":false,"exact":false}
	var x := a.get_data()
	var y := b.get_data()
	if x.size() != y.size() or x.size() != a.get_width() * a.get_height() * 4:
		return {"valid":false,"exact":false}
	var different := 0
	var different_over_one := 0
	var max_delta := 0
	var total := 0
	var min_xy := Vector2i(a.get_width(), a.get_height())
	var max_xy := Vector2i(-1,-1)
	for offset in range(0,x.size(),4):
		var changed := false
		var pixel_max := 0
		for channel in range(4):
			var delta := absi(int(x[offset+channel]) - int(y[offset+channel]))
			if delta > 0:
				changed = true
				max_delta = maxi(max_delta,delta)
				pixel_max = maxi(pixel_max,delta)
				total += delta
		if changed:
			different += 1
			if pixel_max > 1:
				different_over_one += 1
			var point := Vector2i((offset >> 2) % a.get_width(), floori(float(offset >> 2) / a.get_width()))
			min_xy = min_xy.min(point)
			max_xy = max_xy.max(point)
	return {"valid":true,"exact":different == 0,"different_pixels":different,
		"pixels":a.get_width()*a.get_height(),"max_channel_delta":max_delta,
		"pixels_over_one":different_over_one,
		"mean_absolute_channel_delta":float(total)/x.size(),
		"diff_bounds":str(Rect2i(min_xy,max_xy-min_xy+Vector2i.ONE)) if different > 0 else ""}

# A full-button discrepancy outside native foreground coverage cannot
# be attributed solely to compositing the native text or indicator lights.
static func outside_foreground_differences(skin: Image, native_full: Image, replay_full: Image) -> int:
	if skin == null or native_full == null or replay_full == null or skin.get_size() != native_full.get_size() or skin.get_size() != replay_full.get_size():
		return -1
	var a := skin.get_data()
	var b := native_full.get_data()
	var c := replay_full.get_data()
	if a.size() != b.size() or a.size() != c.size() or a.size() != skin.get_width()*skin.get_height()*4:
		return -1
	var count := 0
	for offset in range(0,a.size(),4):
		var foreground := false
		var mismatch := false
		for channel in range(4):
			foreground = foreground or a[offset+channel] != b[offset+channel]
			mismatch = mismatch or b[offset+channel] != c[offset+channel]
		if mismatch and not foreground:
			count += 1
	return count

static func playback_geometry(method: Dictionary, item_transform: Transform2D, destination: Rect2, dims: Vector2i) -> Dictionary:
	return {"transform":Transform2D.IDENTITY if method.physical else item_transform,
		"rect":Rect2(Vector2.ZERO,Vector2(dims)) if method.physical else destination}

func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("Shell bake probe requires a graphical Compatibility context")
		get_tree().quit(2)
		return
	if RenderingServer.get_current_rendering_method() != "gl_compatibility":
		push_error("Shell bake probe requires Compatibility")
		get_tree().quit(2)
		return
	var backing := ColorRect.new()
	backing.color = Color("#15110b")
	add_child(backing)
	backing.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_label = Label.new()
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label.add_theme_color_override("font_color",Color("#ffe0a3"))
	backing.add_child(_label)
	_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_label.text = "MERIDIAN // OFFLINE SHELL BAKE PROBE\nPreparing..."
	_viewport = SubViewport.new()
	_viewport.disable_3d = true
	_viewport.transparent_bg = false
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_viewport)
	_back = ColorRect.new()
	_back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_viewport.add_child(_back)
	_playback = Node2D.new()
	_playback.hide()
	_playback.draw.connect(_draw_playback)
	_viewport.add_child(_playback)
	_key = ProbeKey.new()
	_key.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_key.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_key.theme = P.make_theme("amber")
	_viewport.add_child(_key)
	_output = Report.directory().path_join("shell_bake_probe_v2_%s_%d" % [Time.get_datetime_string_from_system(true).replace(":","-"),OS.get_process_id()])
	if DirAccess.make_dir_recursive_absolute(_output) != OK:
		_fail("Cannot create output directory")
		return
	_report = Report.metadata()
	_report.merge({"protocol":"shell-bake-probe-v2","renderer":RenderingServer.get_current_rendering_method(),
		"driver":RenderingServer.get_current_rendering_driver_name(),"gpu":RenderingServer.get_video_adapter_name(),
		"source_sha256":FileAccess.get_sha256("res://ui/instrumentation/instrument_softkey.gd"),
		"palette_sha256":FileAccess.get_sha256("res://ui/palettes.gd"),
		"filter":"four sibling replay modes; native foreground linear; v1 same-item linear control; opaque fascia crop",
		"methods":METHODS,"probe_sha256":FileAccess.get_sha256("res://tests/shell_bake_probe.gd"),
		"probe_key_sha256":FileAccess.get_sha256("res://tests/shell_bake_probe_key.gd"),
		"states":STATES,"targets":[],"palette_mapping":[],"complete":false})
	await _run()

func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		_aborted = true
		get_tree().quit(2 if not _report.get("complete",false) else 0)

func _fail(reason: String) -> void:
	_report["error"] = reason
	_report["complete"] = false
	if not _output.is_empty() and DirAccess.dir_exists_absolute(_output):
		_write_report()
	if is_instance_valid(_label):
		_label.text = "SHELL BAKE PROBE FAILED\n" + reason + "\n" + _output + "\nESC TO EXIT"
	push_error(reason)
	if is_instance_valid(_viewport):
		_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED

func _write_report() -> bool:
	var file := FileAccess.open(_output.path_join("manifest.json"),FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(_report,"\t"))
	file.close()
	return true

func _setup_state(state: String) -> void:
	_key.configure("" if state == "disabled" else "MAIN","F15","F15")
	_key.subsystem_active = state in ["selected","selected_pressed"]
	_key.flashing = state in ["pressed","selected_pressed"]
	_key.queue_redraw()

func _draw_playback() -> void:
	if _key.atlas != null:
		_playback.draw_texture_rect_region(_key.atlas,_playback_rect,_key.region,Color.WHITE,false,true)

func _configure_playback(method: Dictionary, dims: Vector2i) -> Dictionary:
	var geometry := playback_geometry(method,_key.get_global_transform_with_canvas(),_key.destination,dims)
	_playback.transform = geometry.transform
	_playback_rect = geometry.rect
	_playback.texture_filter = method.filter
	_playback.queue_redraw()
	return {"transform":str(_playback.get_global_transform_with_canvas()),"rect":str(_playback_rect),
		"filter":int(_playback.texture_filter),"foreground_filter":int(_key.texture_filter)}

func _capture(path: int) -> Image:
	_key.paint_path = path
	_playback.visible = path in [ProbeKey.Path.ATLAS_SKIN,ProbeKey.Path.ATLAS_FULL]
	_playback.queue_redraw()
	_key.queue_redraw()
	# Wait until queued CanvasItem redraws and actual viewport rendering have
	# completed. The offscreen target remains active only in this dev scene.
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var image := _viewport.get_texture().get_image()
	if image != null and not image.is_empty():
		image.convert(Image.FORMAT_RGBA8)
	return image

func _valid_capture(image: Image, dims: Vector2i) -> bool:
	return image != null and not image.is_empty() and image.get_size() == dims

# Test whether one reference palette's final color uniquely determines the
# other three, and count exact four-palette color tuples (index-LUT upper
# bound at this projection). No shader or runtime filtering claim.
static func palette_cardinality(images: Array[Image]) -> Dictionary:
	if images.size() != 4:
		return {"valid":false}
	var bytes: Array[PackedByteArray] = []
	for image in images:
		if image == null or image.is_empty() or images[0] == null or image.get_size() != images[0].get_size() or image.get_format() != Image.FORMAT_RGBA8:
			return {"valid":false}
		bytes.append(image.get_data())
	var tuples := {}
	var amber_map := {}
	var ambiguous := {}
	for offset in range(0,bytes[0].size(),4):
		var colors := Vector4i()
		for p in range(4):
			# 24-bit RGB (all captures must be opaque).
			var data := bytes[p]
			if data[offset+3] != 255:
				return {"valid":false,"reason":"nonopaque capture"}
			colors[p] = (int(data[offset]) << 16) | (int(data[offset+1]) << 8) | int(data[offset+2])
		tuples[colors] = true
		var amber := colors.y # palette order: phosphor, amber, blue, white
		if amber_map.has(amber) and amber_map[amber] != colors:
			ambiguous[amber] = true
		else:
			amber_map[amber] = colors
	return {"valid":true,"distinct_color_tuples":tuples.size(),"amber_distinct":amber_map.size(),
		"ambiguous_amber_colors":ambiguous.size(),"fits_8bit_index":tuples.size() <= 256}

func _run() -> void:
	var total := 0
	var exact := 0
	var mapping_valid := true
	var control_exact := 0
	var repeat_exact := 0
	var method_totals := {}
	for method in METHODS:
		method_totals[method.id] = {"cases":0,"skin_exact":0,"full_exact":0,
			"skin_max_delta":0,"full_max_delta":0,"full_outside_foreground":0,"full_pixels_over_one":0}
	for target in TARGETS:
		var g := projection(target)
		var dims: Vector2i = g.size
		_viewport.size = dims
		_back.position = Vector2.ZERO
		_back.size = Vector2(dims)
		_key.position = g.origin
		_key.size = target.extent
		_key.scale = g.scale
		_key.destination = g.destination
		var entry := {"id":target.id,"observed_laptop_first_slot":target.observed,
			"logical":str(target.logical),"physical":str(target.physical),"extent":str(target.extent),
			"source_origin":str(target.origin),"scale":str(g.scale),"phase":str(g.phase),
			"capture_size":str(dims),"destination":str(g.destination),"palettes":[]}
		_report.targets.append(entry)
		var by_state := {}
		var palette_atlases: Array[Image] = []
		for state in STATES:
			by_state[state] = []
		for palette in P.IDS:
			_label.text = "MERIDIAN // OFFLINE SHELL BAKE PROBE\n%s / %s\nRendering five physical states..." % [target.id,palette]
			_key.palette_id = palette
			var panel := P.color(palette,"panel")
			_back.color = panel.lerp(P.color(palette,"panel_alt"),0.45)
			var atlas := Image.create_empty(dims.x, dims.y * STATES.size(),false,Image.FORMAT_RGBA8)
			var native: Array[Image] = []
			var skins: Array[Image] = []
			for i in range(STATES.size()):
				_setup_state(STATES[i])
				var skin := await _capture(ProbeKey.Path.SKIN_ONLY)
				if not _valid_capture(skin,dims):
					_fail("Invalid skin capture: %s %s %s" % [target.id,palette,STATES[i]])
					return
				# A stale or blank viewport must not yield a false exact pass.
				for previous in skins:
					if compare_pixels(previous,skin).get("exact",false):
						_fail("Distinct physical states returned identical skin pixels")
						return
				skins.append(skin)
				atlas.blit_rect(skin,Rect2i(Vector2i.ZERO,dims),Vector2i(0,i*dims.y))
				by_state[STATES[i]].append(skin)
				var full := await _capture(ProbeKey.Path.NATIVE_FULL)
				if not _valid_capture(full,dims):
					_fail("Invalid native capture")
					return
				if compare_pixels(skin,full).get("exact",false):
					_fail("Native foreground did not render")
					return
				native.append(full)
			entry["actual_item_transform"] = str(_key.get_global_transform_with_canvas())
			entry["actual_viewport_transform"] = str(_viewport.get_final_transform())
			if not _key.position.is_equal_approx(g.origin) or not _key.size.is_equal_approx(target.extent) or not _key.scale.is_equal_approx(g.scale):
				_fail("Actual control geometry differs from requested projection")
				return
			palette_atlases.append(atlas)
			var filename := "%s_%s.png" % [target.id,palette]
			var atlas_path := _output.path_join(filename)
			if atlas.save_png(atlas_path) != OK:
				_fail("Failed to save " + filename)
				return
			var loaded := Image.load_from_file(atlas_path)
			if loaded == null or loaded.is_empty():
				_fail("Failed to reload " + filename)
				return
			loaded.convert(Image.FORMAT_RGBA8)
			var png_check := compare_pixels(atlas,loaded)
			if not png_check.valid or not png_check.exact:
				_fail("PNG roundtrip changed bytes: " + filename)
				return
			_key.atlas = ImageTexture.create_from_image(loaded)
			var palette_entry := {"id":palette,"atlas":filename,"sha256":FileAccess.get_sha256(atlas_path),
				"rgba8_bytes":loaded.get_width()*loaded.get_height()*4,"png_roundtrip":png_check,"states":[]}
			entry.palettes.append(palette_entry)
			# One pair of montages per target/palette: native then M1–M4.
			# No display rescaling or recompression in the measured images.
			var full_montage := Image.create_empty(dims.x*(1+METHODS.size()),dims.y*STATES.size(),false,Image.FORMAT_RGBA8)
			var skin_montage := Image.create_empty(dims.x*(1+METHODS.size()),dims.y*STATES.size(),false,Image.FORMAT_RGBA8)
			for i in range(STATES.size()):
				_setup_state(STATES[i])
				_key.region = Rect2(0,i*dims.y,dims.x,dims.y)
				var repeated := await _capture(ProbeKey.Path.NATIVE_FULL)
				var repeat_diff := compare_pixels(native[i],repeated)
				var legacy := await _capture(ProbeKey.Path.LEGACY_FULL)
				var legacy_diff := compare_pixels(native[i],legacy)
				if not repeat_diff.valid or not legacy_diff.valid:
					_fail("Invalid reference/control capture")
					return
				repeat_exact += int(repeat_diff.exact)
				control_exact += int(legacy_diff.exact)
				var state_entry := {"state":STATES[i],"region":[0,i*dims.y,dims.x,dims.y],
					"native_repeat":repeat_diff,"legacy_v1_full":legacy_diff,"methods":[]}
				palette_entry.states.append(state_entry)
				full_montage.blit_rect(native[i],Rect2i(Vector2i.ZERO,dims),Vector2i(0,i*dims.y))
				skin_montage.blit_rect(skins[i],Rect2i(Vector2i.ZERO,dims),Vector2i(0,i*dims.y))
				for method_index in range(METHODS.size()):
					var method: Dictionary = METHODS[method_index]
					_label.text = "MERIDIAN // SHELL BAKE PROBE V2\n%s / %s / %s / %s" % [target.id,palette,STATES[i],method.id]
					var placement := _configure_playback(method,dims)
					var replay_skin := await _capture(ProbeKey.Path.ATLAS_SKIN)
					var replay_full := await _capture(ProbeKey.Path.ATLAS_FULL)
					var skin_diff := compare_pixels(skins[i],replay_skin)
					var full_diff := compare_pixels(native[i],replay_full)
					var outside := outside_foreground_differences(skins[i],native[i],replay_full)
					if not skin_diff.valid or not full_diff.valid or outside < 0:
						_fail("Invalid replay comparison")
						return
					total += 2
					exact += int(skin_diff.exact) + int(full_diff.exact)
					var summary: Dictionary = method_totals[method.id]
					summary.cases += 1
					summary.skin_exact += int(skin_diff.exact)
					summary.full_exact += int(full_diff.exact)
					summary.skin_max_delta = maxi(summary.skin_max_delta,skin_diff.max_channel_delta)
					summary.full_max_delta = maxi(summary.full_max_delta,full_diff.max_channel_delta)
					summary.full_outside_foreground += outside
					summary.full_pixels_over_one += int(full_diff.pixels_over_one)
					state_entry.methods.append({"id":method.id,"placement":placement,"skin":skin_diff,"full":full_diff,
						"full_differences_outside_native_foreground":outside})
					var offset := Vector2i((method_index+1)*dims.x,i*dims.y)
					full_montage.blit_rect(replay_full,Rect2i(Vector2i.ZERO,dims),offset)
					skin_montage.blit_rect(replay_skin,Rect2i(Vector2i.ZERO,dims),offset)
			var full_review := "%s_%s_full_compare.png" % [target.id,palette]
			var skin_review := "%s_%s_skin_compare.png" % [target.id,palette]
			if full_montage.save_png(_output.path_join(full_review)) != OK or skin_montage.save_png(_output.path_join(skin_review)) != OK:
				_fail("Failed to save visual comparisons")
				return
			palette_entry["full_comparison_image"] = full_review
			palette_entry["skin_comparison_image"] = skin_review
			_playback.hide()
			_key.atlas = null
		for state in STATES:
			var images: Array[Image] = []
			images.assign(by_state[state])
			var stats := palette_cardinality(images)
			stats["target"] = target.id
			stats["state"] = state
			_report.palette_mapping.append(stats)
			mapping_valid = mapping_valid and bool(stats.valid)
		var atlas_stats := palette_cardinality(palette_atlases)
		atlas_stats["target"] = target.id
		atlas_stats["state"] = "all_states"
		_report.palette_mapping.append(atlas_stats)
		mapping_valid = mapping_valid and bool(atlas_stats.valid)
		if _aborted:
			return
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_report["comparisons"] = total
	_report["exact_comparisons"] = exact
	_report["method_totals"] = method_totals
	_report["legacy_v1_full_exact"] = control_exact
	_report["native_repeat_exact"] = repeat_exact
	_report["montage_columns"] = ["native","M1","M2","M3","M4"]
	_report["palette_mapping_valid"] = mapping_valid
	_report["complete"] = total == TARGETS.size() * P.IDS.size() * STATES.size() * METHODS.size() * 2
	_report["all_pixel_exact"] = exact == total
	if not _write_report():
		_fail("Cannot write manifest")
		return
	var lines: Array[String] = ["MERIDIAN // SHELL BAKE PROBE V2 COMPLETE",
		"Native repeat exact: %d / 60   |   V1 control exact: %d / 60" % [repeat_exact,control_exact]]
	for method in METHODS:
		var s: Dictionary = method_totals[method.id]
		lines.append("%s: skin exact %d / %d | full exact %d / %d | max channel delta %d" % [method.id,s.skin_exact,s.cases,s.full_exact,s.cases,s.full_max_delta])
	lines.append(_output)
	lines.append("ESC TO EXIT")
	_label.text = "\n".join(lines)
	print(_label.text)
