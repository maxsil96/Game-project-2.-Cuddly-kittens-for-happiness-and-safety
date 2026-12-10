extends Control
## Developer-only actual application framebuffer comparison after PNG import.
const AppScene = preload("res://main.tscn")
const Shell = preload("res://ui/mfd_shell.gd")
const Profile = preload("res://ui/instrumentation/shell_baked_profile.gd")
const Generator = preload("res://tests/shell_bake_generate.gd")
const Probe = preload("res://tests/shell_bake_probe.gd")
const ProbeKey = preload("res://tests/shell_bake_probe_key.gd")
const AlertCap = preload("res://ui/instrumentation/instrument_alert_bar.gd")
const MaintenanceCap = preload("res://ui/instrumentation/instrument_maintenance_toggle.gd")
@export var diagnose_only := false
const P = preload("res://ui/palettes.gd")
const Report = preload("res://simulation/debug/profile_report.gd")
var _app
var _shell: Shell
var _output := ""
var _report := {}
var _driver := ""
var _completed := false

func _ready() -> void:
	if DisplayServer.get_name() == "headless" or Engine.is_embedded_in_editor() or RenderingServer.get_current_rendering_method() != "gl_compatibility":
		push_error("Verify requires a real standalone Compatibility display, not embedded")
		get_tree().quit(2)
		return
	_driver = RenderingServer.get_current_rendering_driver_name()
	_output = Report.directory().path_join(("shell_bake_diagnose_%s_%d" if diagnose_only else "shell_bake_verify_%s_%d") % [Time.get_datetime_string_from_system(true).replace(":","-"),OS.get_process_id()])
	_report = Report.metadata()
	_report.merge({"protocol":("shell-bake-diagnose-v2" if diagnose_only else "shell-bake-verify-v5"),"driver":_driver,"gpu":RenderingServer.get_video_adapter_name(),
		"imports":[],"cases":[],"complete":false})
	if DirAccess.make_dir_recursive_absolute(_output) != OK:
		_fail("Cannot create report directory")
		return
	if not _check_imports():
		_fail("Imported atlas missing or differs from source PNG; inspect manifest")
		return
	_app = AppScene.instantiate()
	add_child(_app)
	_app.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_app.set_process_input(false)
	_app.station_session.set_config_paused(true)
	_app.station_session.set_physics_process(false)
	_shell = _app.shell
	_shell.set_baked_pilot_enabled(false)
	for button in _shell.buttons:
		button.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_shell.alert_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_shell.maintenance_toggle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Allow the normal app startup resolution/preferences to settle.
	await get_tree().create_timer(1.0).timeout
	_shell._fps_timer.stop()
	_report["physical"] = str(get_window().size)
	_report["logical"] = str(get_viewport_rect().size)
	_report["root_final"] = str(get_viewport().get_final_transform())
	_report["fixture"] = "actual main application; station frozen; native controls retained; synthetic appearance states"
	if get_window().size not in Generator.TARGETS:
		_fail("Use a supported actual window resolution before verifying")
		return
	if diagnose_only:
		await _diagnose()
	else:
		await _run()

func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		get_tree().quit(0 if _completed else 2)

func _write_report() -> void:
	var file := FileAccess.open(_output.path_join("manifest.json"),FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(_report,"\t"))
		file.close()

func _message(message: String) -> void:
	var background := ColorRect.new()
	background.color = Color("#15110b")
	add_child(background)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var label := Label.new()
	label.text = message + "\n" + _output + "\nESC TO EXIT"
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_color_override("font_color",Color("#ffe0a3"))
	background.add_child(label)
	label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

func _fail(reason: String) -> void:
	_report["error"] = reason
	_write_report()
	_message("SHELL BAKE VERIFY FAILED\n"+reason)
	push_error(reason)

# Exact sampled regions INCLUDING their two-pixel guard bands are mandatory.
# RGB differences at zero alpha outside those regions cannot affect replay.
# Keep full-byte equality as evidence; never waive visible or padding changes.
static func compare_atlas_import(source: Image, imported: Image, entries: Dictionary) -> Dictionary:
	var result := {"exact":false,"pass":false,"padded_regions":0,"padded_regions_exact":0,
		"unused_transparent_rgb_differences":0,"other_differences":0}
	if source == null or imported == null or source.is_empty() or imported.is_empty() or source.get_size() != imported.get_size():
		result["reason"] = "image dimensions mismatch"
		return result
	if source.get_format() != Image.FORMAT_RGBA8 or imported.get_format() != Image.FORMAT_RGBA8:
		result["reason"] = "expected RGBA8"
		return result
	var bounds := Rect2i(Vector2i.ZERO,source.get_size())
	var a := source.get_data()
	var b := imported.get_data()
	result.exact = a == b
	for slot in entries:
		var entry: Dictionary = entries[slot]
		for state in entry.get("regions",{}):
			var region: Rect2i = entry.regions[state]
			var padded := region.grow(Generator.PAD)
			result.padded_regions += 1
			if not bounds.encloses(padded) or region.size.x <= 0 or region.size.y <= 0:
				result["reason"] = "invalid padded region"
				return result
			if source.get_region(padded).get_data() == imported.get_region(padded).get_data():
				result.padded_regions_exact += 1
	if not result.exact:
		for i in range(0,a.size(),4):
			if a[i] == b[i] and a[i+1] == b[i+1] and a[i+2] == b[i+2] and a[i+3] == b[i+3]:
				continue
			if a[i+3] == 0 and b[i+3] == 0:
				result.unused_transparent_rgb_differences += 1
			else:
				result.other_differences += 1
	# A transparent padding difference still fails the region check.
	result.pass = result.padded_regions > 0 and result.padded_regions_exact == result.padded_regions and result.other_differences == 0
	return result

func _check_imports() -> bool:
	var passed := true
	for physical in Generator.TARGETS:
		for palette in P.IDS:
			var path := Profile.profile_path(_driver,physical,palette)
			var resource := Profile.load_profile(_driver,physical,palette)
			var entry := {"profile":path,"exact":false}
			_report.imports.append(entry)
			if resource == null:
				entry["reason"] = "missing or invalid profile"
				passed = false
				continue
			var atlas := resource.get_meta("atlas") as Texture2D
			var imported := atlas.get_image()
			var png := Image.load_from_file(path.get_basename()+".png")
			if imported == null or png == null or imported.is_empty() or png.is_empty():
				entry["reason"] = "missing image bytes"
				passed = false
				continue
			imported.convert(Image.FORMAT_RGBA8)
			png.convert(Image.FORMAT_RGBA8)
			entry.merge(compare_atlas_import(png,imported,resource.get_meta("entries",{})),true)
			entry["bytes"] = imported.get_data_size()
			passed = passed and bool(entry.pass) and entry.padded_regions == Profile.REGION_COUNT
	return passed

func _state(state: String) -> void:
	for slot in range(_shell.buttons.size()):
		var button = _shell.buttons[slot]
		button.configure("" if state == "disabled" else ("MAIN" if slot < 7 else "BACK"),"F15" if slot < 7 else "F22","")
		button.subsystem_active = state in ["selected","selected_pressed"]
		button.flashing = state in ["pressed","selected_pressed"]
		button.queue_redraw()
	var alert := _shell.alert_bar as AlertCap
	alert._hover = state in ["selected","selected_pressed"]
	alert._hover_key = ""
	alert._pressed = state in ["pressed","selected_pressed"]
	alert._pressed_key = ""
	alert.queue_redraw()
	var maintenance := _shell.maintenance_toggle as MaintenanceCap
	maintenance.configure(state != "disabled",state in ["selected","selected_pressed"])
	maintenance._hover = state in ["selected","selected_pressed"]
	maintenance._held = state in ["pressed","selected_pressed"]
	maintenance.queue_redraw()

func _capture(baked: bool) -> Image:
	_shell.set_baked_pilot_enabled(baked)
	return await _capture_frame()

func _capture_frame() -> Image:
	for i in range(4):
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	if image != null and not image.is_empty():
		image.convert(Image.FORMAT_RGBA8)
	return image

func _statuses() -> Array[String]:
	var statuses: Array[String] = []
	for button in _shell.buttons:
		statuses.append(button.baked_skin_status())
	statuses.append((_shell.alert_bar as AlertCap).baked_skin_status())
	statuses.append((_shell.maintenance_toggle as MaintenanceCap).baked_skin_status())
	return statuses

func _slot_crop(slot: int) -> Rect2i:
	if slot < 10:
		var button: Control = _shell.buttons[slot]
		return Profile.crop_for(Profile.project(button),button.size)
	if slot == 10:
		var alert := _shell.alert_bar as AlertCap
		var bounds := alert.register_rect()
		return Profile.crop_for(Profile.project(alert).translated_local(bounds.position),bounds.size)
	return Profile.crop_for(Profile.project(_shell.maintenance_toggle),_shell.maintenance_toggle.size)

func _run() -> void:
	var exact := 0
	var max_delta := 0
	var coverage_ok := true
	var comparisons_ok := true
	var dims := get_window().size
	var target_rect := Rect2i(Vector2i.ZERO,dims)
	var root_projection := get_viewport().get_final_transform()
	var footer_y := floori((root_projection * _shell.fascia.get_global_rect().position).y)
	var rail_x := floori((root_projection * (_shell.content.get_global_rect().end + Vector2(7,0))).x)
	var footer := Rect2i(0,footer_y,dims.x,dims.y-footer_y)
	var rail := Rect2i(rail_x,0,dims.x-rail_x,footer_y)
	if not target_rect.encloses(footer) or not target_rect.encloses(rail):
		_fail("Invalid actual shell bounds")
		return
	for palette in P.IDS:
		_shell.apply_palette(palette)
		for state in Profile.STATES:
			_state(state)
			var native := await _capture(false)
			var native_status := _statuses()
			var baked := await _capture(true)
			var baked_status := _statuses()
			if native == null or baked == null or native.get_size() != dims or baked.get_size() != dims:
				_report["native_capture_size"] = str(native.get_size()) if native != null else "missing"
				_report["baked_capture_size"] = str(baked.get_size()) if baked != null else "missing"
				_fail("Root framebuffer readback is not actual physical size")
				return
			var row := {"palette":palette,"state":state,"native_status":native_status,"baked_status":baked_status,
				"footer":Probe.compare_pixels(native.get_region(footer),baked.get_region(footer)),
				"rail":Probe.compare_pixels(native.get_region(rail),baked.get_region(rail)),"slots":[]}
			_report.cases.append(row)
			coverage_ok = coverage_ok and native_status.count("procedural") == Profile.SLOT_COUNT and baked_status.count("baked") == Profile.SLOT_COUNT
			for slot in range(Profile.SLOT_COUNT):
				var crop := _slot_crop(slot)
				if not target_rect.encloses(crop):
					_fail("Actual key outside framebuffer")
					return
				var diff := Probe.compare_pixels(native.get_region(crop),baked.get_region(crop))
				if not diff.valid:
					_fail("Invalid slot comparison")
					return
				exact += int(diff.exact)
				max_delta = maxi(max_delta,diff.max_channel_delta)
				row.slots.append({"slot":slot,"crop":str(crop),"comparison":diff})
			for region in [row.footer,row.rail]:
				comparisons_ok = comparisons_ok and region.valid and region.max_channel_delta <= 1
			_write_report()
	# Explicit first-rendered-frame check while baking stays enabled.
	# Settled captures alone cannot detect a one-frame skin/foreground lag.
	var transitions_ok := await _verify_transitions(dims)
	var compact_ok := await _verify_compact_extras(dims,footer)
	_shell.set_baked_pilot_enabled(false)
	_report["compact_extras_ok"] = compact_ok
	_report["transition_frames_ok"] = transitions_ok
	_report["complete"] = _report.cases.size() == P.IDS.size()*Profile.STATES.size() and _report.get("transition_cases",[]).size() == 5 and _report.get("compact_extra_cases",[]).size() == 5
	_report["coverage_ok"] = coverage_ok
	_report["full_shell_within_one"] = comparisons_ok
	_report["exact_slot_comparisons"] = exact
	_report["max_slot_channel_delta"] = max_delta
	_report["pass"] = coverage_ok and comparisons_ok and max_delta <= 1 and transitions_ok and compact_ok
	_completed = _report.complete
	_write_report()
	_message("SHELL BAKE VERIFY %s\nCoverage: %s | max slot delta: %d | shell within one: %s\nTransition frames: %s | compact extras: %s" % ["PASS" if _report.pass else "COMPLETED WITH DIFFERENCES",str(coverage_ok),max_delta,str(comparisons_ok),str(transitions_ok),str(compact_ok)])

func _verify_transitions(dims: Vector2i) -> bool:
	_report["transition_cases"] = []
	_shell.apply_palette("amber")
	_state("normal")
	await _capture(true)
	var passed := true
	for state in ["pressed","normal","selected","selected_pressed","selected"]:
		_state(state)
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var first := get_viewport().get_texture().get_image()
		var first_status := _statuses()
		var settled := await _capture_frame()
		if first == null or settled == null or first.get_size() != dims or settled.get_size() != dims:
			return false
		first.convert(Image.FORMAT_RGBA8)
		var row := {"state":state,"first_status":first_status,"settled_status":_statuses(),"slots":[]}
		_report.transition_cases.append(row)
		passed = passed and first_status.count("baked") == Profile.SLOT_COUNT and row.settled_status.count("baked") == Profile.SLOT_COUNT
		for slot in range(Profile.SLOT_COUNT):
			var crop := _slot_crop(slot)
			if not Rect2i(Vector2i.ZERO,dims).encloses(crop):
				return false
			var diff := Probe.compare_pixels(first.get_region(crop),settled.get_region(crop))
			row.slots.append({"slot":slot,"comparison":diff})
			passed = passed and diff.valid and diff.exact
		_write_report()
	return passed

# Lamp engagement is independent of pointer state. The fifth case
# exercises a deliberately widened register hit (synthetic reflow), with
# procedural fallback, removal of stale pixels, and recovery.
func _verify_compact_extras(dims: Vector2i, footer: Rect2i) -> bool:
	_report["compact_extra_cases"] = []
	_shell.apply_palette("amber")
	var alert := _shell.alert_bar as AlertCap
	var maintenance := _shell.maintenance_toggle as MaintenanceCap
	var passed := true
	for state in ["normal","selected","pressed","selected_pressed"]:
		_state(state)
		maintenance.engaged = state not in ["selected","selected_pressed"]
		maintenance.queue_redraw()
		var native := await _capture(false)
		var baked := await _capture(true)
		if native == null or baked == null or native.get_size() != dims or baked.get_size() != dims:
			return false
		var diff := Probe.compare_pixels(native.get_region(footer),baked.get_region(footer))
		var status := _statuses()
		var alert_diff := Probe.compare_pixels(native.get_region(_slot_crop(10)),baked.get_region(_slot_crop(10)))
		var maintenance_diff := Probe.compare_pixels(native.get_region(_slot_crop(11)),baked.get_region(_slot_crop(11)))
		_report.compact_extra_cases.append({"state":state,"lamp":maintenance.lamp_on(),"comparison":diff,"status":status,
			"alert_comparison":alert_diff,"maintenance_comparison":maintenance_diff})
		passed = passed and diff.valid and diff.max_channel_delta <= 1 and status.count("baked") == Profile.SLOT_COUNT
		_write_report()
	_state("normal")
	await _capture(true)
	var original := alert.register_rect()
	alert._hits.back()["rect"] = Rect2(original.position-Vector2(8,0),original.size+Vector2(8,0))
	alert.queue_redraw()
	var fallback := await _capture(true)
	var fallback_status := _statuses()
	var reference := await _capture(false)
	if fallback == null or reference == null or fallback.get_size() != dims or reference.get_size() != dims:
		return false
	var fallback_diff := Probe.compare_pixels(reference.get_region(footer),fallback.get_region(footer))
	alert._hits.back()["rect"] = original
	alert.queue_redraw()
	var recovered := await _capture(true)
	var recovered_status := _statuses()
	if recovered == null or recovered.get_size() != dims:
		return false
	_report.compact_extra_cases.append({"state":"synthetic_register_reflow","fallback_status":fallback_status,"comparison":fallback_diff,"recovered_status":recovered_status})
	_write_report()
	return passed and fallback_diff.valid and fallback_diff.max_channel_delta <= 1 and fallback_status[10] == "geometry_mismatch" and fallback_status.count("baked") == 11 and recovered_status.count("baked") == Profile.SLOT_COUNT

# Diagnostic-only use of actual root projection and existing imported assets.
# Separate the source capture, ordinary sibling replay and raw retained RID
# playback; no mutation of the production painter or generated profiles.
func _diagnose() -> void:
	var palette := "amber"
	var dims := get_window().size
	var resource := Profile.load_profile(_driver,dims,palette)
	if resource == null:
		_fail("Missing diagnostic atlas")
		return
	var atlas := resource.get_meta("atlas") as Texture2D
	var source := atlas.get_image()
	source.convert(Image.FORMAT_RGBA8)
	var entries: Dictionary = resource.get_meta("entries")
	_shell.apply_palette(palette)
	var geometry: Array[Dictionary] = []
	for slot in range(_shell.buttons.size()):
		var button: Control = _shell.buttons[slot]
		var transform := button.get_global_transform_with_canvas()
		var projected := Profile.project(button)
		var entry: Dictionary = entries.get(str(slot),{})
		if not Profile.geometry_matches(entry,projected,button.size,slot>=7):
			_fail("Diagnostic actual geometry mismatch at slot %d" % slot)
			return
		geometry.append({"transform":transform,"projected":projected,"extent":button.size,"crop":entry.crop})
	_report["diagnostic_geometry"] = []
	for g in geometry:
		_report.diagnostic_geometry.append({"transform":str(g.transform),"projected":str(g.projected),"extent":str(g.extent),"crop":str(g.crop)})
	var overlay := Control.new()
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(overlay)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.hide()
	var background := ColorRect.new()
	background.color = P.color(palette,"background")
	overlay.add_child(background)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var fascia := ColorRect.new()
	fascia.color = P.color(palette,"panel").lerp(P.color(palette,"panel_alt"),0.45)
	overlay.add_child(fascia)
	fascia.position = _shell.fascia.get_global_rect().position
	fascia.size = _shell.fascia.size
	var clones: Array[ProbeKey] = []
	var replays: Array[Node2D] = []
	var playback_rects: Array[Rect2] = []
	var playback_regions: Array[Rect2] = []
	for slot in range(geometry.size()):
		var g: Dictionary = geometry[slot]
		var clone := ProbeKey.new()
		clone.mouse_filter = Control.MOUSE_FILTER_IGNORE
		clone.palette_id = palette
		clone.theme = P.make_theme(palette)
		overlay.add_child(clone)
		clone.position = g.transform.origin
		clone.size = g.extent
		clone.vertical = slot>=7
		clone.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		clone.paint_path = ProbeKey.Path.SKIN_ONLY
		clones.append(clone)
		var replay := Node2D.new()
		overlay.add_child(replay)
		replay.transform = g.transform
		replay.hide()
		replays.append(replay)
		playback_rects.append(g.projected.affine_inverse() * Rect2(g.crop))
		playback_regions.append(Rect2())
		replay.draw.connect(func() -> void:
			replay.draw_texture_rect_region(atlas,playback_rects[slot],playback_regions[slot],Color.WHITE,false,true))
	_report["diagnostic_cases"] = []
	for state in ["normal","pressed"]:
		overlay.hide()
		_app.show()
		_state(state)
		var native_full := await _capture(false)
		var repeat_full := await _capture(false)
		var baked_full := await _capture(true)
		var statuses := _statuses()
		var coverage := statuses.count("baked") == 10
		_shell.set_baked_pilot_enabled(false)
		_app.hide()
		overlay.show()
		for slot in range(clones.size()):
			var clone := clones[slot]
			clone.show()
			clone.set_baked_profile(null,slot,false)
			clone.configure("MAIN","F15","F15")
			clone.subsystem_active = false
			clone.flashing = state == "pressed"
			clone.queue_redraw()
			replays[slot].hide()
			playback_regions[slot] = Rect2(entries[str(slot)].regions[state])
		var native_skin := await _capture_frame()
		# Compare the actual root raster against the source crop, independent
		# of any atlas playback. Then render diagnostic and production siblings.
		for clone in clones:
			clone.hide()
		for replay in replays:
			replay.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
			replay.show()
			replay.queue_redraw()
		var sibling_linear := await _capture_frame()
		for replay in replays:
			replay.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
			replay.queue_redraw()
		var sibling_nearest := await _capture_frame()
		for replay in replays:
			replay.hide()
		for slot in range(clones.size()):
			clones[slot].show()
			clones[slot].set_baked_profile(resource,slot,true)
		var production_linear := await _capture_frame()
		var clone_status: Array[String] = []
		for clone in clones:
			clone_status.append(clone.baked_skin_status())
			if is_instance_valid(clone._skin_item):
				clone._skin_item.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		var production_nearest := await _capture_frame()
		for clone in clones:
			if is_instance_valid(clone._skin_item):
				clone._skin_item.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		var captures: Array[Image] = [native_full,repeat_full,baked_full,native_skin,sibling_linear,sibling_nearest,production_linear,production_nearest]
		for capture in captures:
			if capture == null or capture.is_empty() or capture.get_size() != dims:
				_fail("Invalid root diagnostic capture")
				return
		var row := {"state":state,"coverage":coverage,"clone_status":clone_status,"slots":[]}
		_report.diagnostic_cases.append(row)
		for slot in range(geometry.size()):
			var crop: Rect2i = geometry[slot].crop
			var texels := source.get_region(Rect2i(playback_regions[slot]))
			var native := native_skin.get_region(crop)
			var full := native_full.get_region(crop)
			var full_baked := baked_full.get_region(crop)
			var linear := sibling_linear.get_region(crop)
			var nearest := sibling_nearest.get_region(crop)
			var raw := production_linear.get_region(crop)
			var raw_nearest := production_nearest.get_region(crop)
			row.slots.append({"slot":slot,
				"native_repeat":Probe.compare_pixels(full,repeat_full.get_region(crop)),
				"full":Probe.compare_pixels(full,full_baked),
				"source_vs_root_native":Probe.compare_pixels(texels,native),
				"sibling_linear_vs_source":Probe.compare_pixels(texels,linear),
				"sibling_nearest_vs_source":Probe.compare_pixels(texels,nearest),
				"production_linear_vs_source":Probe.compare_pixels(texels,raw),
				"production_nearest_vs_source":Probe.compare_pixels(texels,raw_nearest),
				"sibling_linear_vs_root_native":Probe.compare_pixels(native,linear),
				"sibling_nearest_vs_root_native":Probe.compare_pixels(native,nearest),
				"production_linear_vs_root_native":Probe.compare_pixels(native,raw),
				"production_nearest_vs_root_native":Probe.compare_pixels(native,raw_nearest)})
			# Native full, baked full, native skin, source, sibling L/N,
			# production sibling linear/nearest. Native resolution; no image scaling.
			var montage := Image.create_empty(crop.size.x*4,crop.size.y*2,false,Image.FORMAT_RGBA8)
			var panels: Array[Image] = [full,full_baked,native,texels,linear,nearest,raw,raw_nearest]
			for i in range(panels.size()):
				montage.blit_rect(panels[i],Rect2i(Vector2i.ZERO,crop.size),Vector2i(i%4,(i>>2))*crop.size)
			if montage.save_png(_output.path_join("%s_slot_%02d.png" % [state,slot])) != OK:
				_fail("Failed to save diagnostic montage")
				return
		_write_report()
	overlay.queue_free()
	_app.show()
	_shell.set_baked_pilot_enabled(false)
	_report["montage_order"] = ["native_full","baked_full","native_skin","source","sibling_linear","sibling_nearest","production_linear","production_nearest"]
	_report["complete"] = _report.diagnostic_cases.size() == 2
	_completed = _report.complete
	_write_report()
	_message("SHELL BAKE DIAGNOSTIC COMPLETE\nTwo states / ten slots / source and playback isolation")
