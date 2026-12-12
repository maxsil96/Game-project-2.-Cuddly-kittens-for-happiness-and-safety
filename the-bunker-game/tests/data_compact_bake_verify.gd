extends "res://tests/data_compact_bake_probe.gd"
## Imported textures, real production replay, shell and cartridge baking
## fixed across the native/baked compact comparison. Never installs the
## transient probe callbacks or modifies native command state.
func _diagnostic_kind() -> String:
	return "compact_verify"

func _diagnostic_protocol() -> String:
	return "data-compact-bake-verify-v1"

func _coverage(expected: int, requested: bool, cartridges: int) -> Dictionary:
	var compact := _view.compact_bake_status()
	var cartridge := _view.cartridge_bake_status()
	var shell: Dictionary = _fixture.app._baked_rendering_status()
	var valid: bool = compact.total == expected and compact.baked == (expected if requested else 0) and compact.requested == requested and cartridge.total == cartridges and cartridge.baked == cartridges and cartridge.requested and shell.total == 12 and shell.baked == 12
	return {"valid":valid,"compact":compact,"cartridges":cartridge,"shell":shell}

func _compare_state(palette: String, context: String, crops: Array[Rect2i], roles: Array, mode: int, indicator: bool, focus: bool) -> bool:
	var count := roles.size()
	var cartridges := 0 if context == "expanded_reader" else 6
	_view.set_compact_baking(false)
	_view.set_compact_capture(mode, indicator, focus)
	var native := await _capture(_timing.comparison_frames)
	var native_status := _coverage(count, false, cartridges)
	if native == null or not bool(native_status.valid) or int(_view.compact_acquisition_status().retained_slots) != 0:
		_report["verify_error"] = "Native reference activation or resource release failed"
		return false
	_view.set_compact_baking(true)
	var first := await _capture(1)
	var first_status := _coverage(count, true, cartridges)
	var settled := await _capture(_timing.comparison_frames)
	var settled_status := _coverage(count, true, cartridges)
	var compare_begin := Time.get_ticks_usec()
	var first_max := 0
	var settled_max := 0
	var deltas := {}
	for i in range(count):
		var a := _timing.compare_crop(native, first, crops[i])
		var b := _timing.compare_crop(native, settled, crops[i])
		deltas[roles[i]] = [a,b]
		first_max = maxi(first_max, a)
		settled_max = maxi(settled_max, b)
	var outside: bool = Generator.outside_bank_matches(first, native, crops) and Generator.outside_bank_matches(settled, native, crops)
	_timing.record("pixel_compare",compare_begin)
	var passed: bool = bool(first_status.valid) and bool(settled_status.valid) and first_max <= 1 and settled_max <= 1 and outside
	_report.cases.append({"palette":palette,"context":context,"mode":mode,"indicator":indicator,"focus":focus,"roles":deltas,
		"first_max_delta":first_max,"settled_max_delta":settled_max,"outside_exact":outside,
		"native_coverage":native_status,"first_coverage":first_status,"settled_coverage":settled_status,"passed":passed})
	_write_report()
	return passed

func _verify_context(palette: String, context: String, profile: Resource) -> bool:
	if not await _prepare(palette, "data_reader" if context == "expanded_reader" else context):
		return false
	if context == "expanded_reader":
		_view._toggle_reader_expanded()
		await _settle()
	_view.set_cartridge_baking(true)
	await _settle()
	var roles := _roles_for_context(context)
	var controls := _controls()
	var entries: Dictionary = profile.get_meta("entries", {})
	var crops: Array[Rect2i] = []
	for role in roles:
		var button := controls.get(role) as Button
		var actual := CompactProfile.geometry(button)
		if not Profile.matches(entries.get(role, {}), actual):
			_report["verify_error"] = "Imported geometry mismatch: " + str(role)
			return false
		crops.append(actual.crop)
	for mode in MODES:
		for indicator in [false, true]:
			if not await _compare_state(palette, context, crops, roles, int(mode), indicator, indicator):
				return false
	# Ordinary live native states, not just synthetic state mapping.
	if not await _compare_state(palette, context, crops, roles, -1, false, false):
		return false
	var button := controls.get(roles[0]) as Button
	var original := button.scale
	button.scale = Vector2(1.0, 0.95)
	await _settle()
	var fallback := _view.compact_bake_status()
	button.scale = original
	await _settle()
	var restored := _coverage(roles.size(), true, 0 if context == "expanded_reader" else 6)
	var passed: bool = fallback.baked == roles.size() - 1 and int(fallback.counts.get("geometry_mismatch", 0)) == 1 and bool(restored.valid)
	_report.cases.append({"palette":palette,"context":context,"geometry_fallback":fallback,"restored":restored,"passed":passed})
	_view.set_compact_baking(false)
	_view.set_compact_capture()
	return passed and int(_view.compact_acquisition_status().retained_slots) == 0

func _run() -> void:
	_fixture.app._baked_rendering_requested = true
	_fixture.app.shell.set_baked_pilot_enabled(true)
	_report["compact_sources"] = CompactProfile.source_hashes()
	for palette in _timing.selected_palettes(P.IDS):
		var profile := CompactProfile.load_profile(_driver, _physical, palette)
		if profile == null:
			_fail("Missing/stale imported compact profile: " + palette)
			return
		var atlas := profile.get_meta("atlas", null) as Texture2D
		var imported := atlas.get_image()
		var path := CompactProfile.profile_path(_driver, _physical, palette)
		var png := Image.load_from_file(path.get_basename() + ".png")
		if imported == null or png == null or imported.is_empty() or png.is_empty():
			_fail("Cannot inspect imported atlas: " + palette)
			return
		imported.convert(Image.FORMAT_RGBA8)
		png.convert(Image.FORMAT_RGBA8)
		var exact := imported.get_size() == png.get_size() and imported.get_data() == png.get_data()
		_report.profiles.append({"palette":palette,"resource":path,"regions":40,"import_exact":exact})
		if not exact:
			_fail("Imported compact atlas is not lossless: " + palette)
			return
		for context in PROBE_CONTEXTS:
			print("DATA COMPACT VERIFY: ", palette, " / ", context)
			if not await _verify_context(palette, context, profile):
				_fail("Compact runtime verification rejected: %s / %s / %s" % [palette, context, _report.get("verify_error", "inspect manifest")])
				return
	_complete = _report.profiles.size() == _timing.selected_palettes(P.IDS).size()
	_report["complete"] = _complete
	_finish("DATA COMPACT BAKE VERIFICATION COMPLETE")
