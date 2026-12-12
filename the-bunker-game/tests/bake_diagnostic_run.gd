extends RefCounted
## Developer-only run options and exclusive stage timings. No game/atlas
## ownership and no changes to capture projection or comparison tolerances.
var tier := "full"
var requested_palette := ""
var target := ""
var auto_exit := false
var uncapped := false
var run_id := ""
var comparison_frames := 4
var pixel_policy := "chunked"
var fixture_breakdown := {}
var started := Time.get_ticks_usec()
var stages := {}
var _last_checkpoint := -1

func configure(verify: bool, palettes: Array) -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--bake-tier="):
			tier = arg.get_slice("=",1)
		elif arg.begins_with("--bake-palette="):
			requested_palette = arg.get_slice("=",1)
		elif arg.begins_with("--bake-target="):
			target = arg.get_slice("=",1)
		elif arg.begins_with("--bake-settle="):
			var value := arg.get_slice("=",1)
			if not value.is_valid_int():
				return "Invalid settling frame count"
			comparison_frames = int(value)
		elif arg.begins_with("--bake-pixels="):
			pixel_policy = arg.get_slice("=",1)
		elif arg == "--bake-auto-exit":
			auto_exit = true
		elif arg == "--bake-uncapped":
			uncapped = true
	run_id = OS.get_environment("MERIDIAN_BAKE_RUN_ID")
	if not target.is_empty() and target_info(target).is_empty():
		return "Unknown native target: "+target
	var treatment_error := validate_treatment(comparison_frames,pixel_policy,verify)
	if not treatment_error.is_empty():
		return treatment_error
	return validate_selection(tier,requested_palette,verify,palettes)

static func validate_treatment(frames: int, pixels: String, verify: bool) -> String:
	if frames not in [2,4] or pixels not in ["reference","chunked"]:
		return "Unsupported bake comparison treatment"
	if not verify and frames != 4:
		return "Generation requires four-frame settling"
	return ""

static func target_info(name: String) -> Dictionary:
	match name:
		"laptop": return {"driver":"opengl3_angle","physical":Vector2i(1366,768),"logical":Vector2(1067,600)}
		"desktop": return {"driver":"opengl3","physical":Vector2i(2560,1440),"logical":Vector2(1066,600)}
		"cyberdeck": return {"driver":"opengl3_es","physical":Vector2i(1024,600),"logical":Vector2(1024,600)}
		_: return {}

func target_matches(driver: String,physical: Vector2i,logical: Vector2) -> bool:
	if target.is_empty():
		return true
	var info := target_info(target)
	return not info.is_empty() and info.driver == driver and info.physical == physical and info.logical == logical

static func validate_selection(mode: String, palette: String, verify: bool, palettes: Array) -> String:
	if mode not in ["full","quick","regression"]:
		return "Unknown baking tier: "+mode
	if not verify and (mode != "full" or not palette.is_empty()):
		return "Generation requires full coverage of all palettes"
	if mode == "regression":
		if palette.is_empty() or palette not in palettes:
			return "Regression requires one supported explicit palette"
	elif not palette.is_empty():
		return "Explicit palette requires regression tier"
	if mode == "quick" and "amber" not in palettes:
		return "Quick tier requires Amber"
	return ""

func selected_palettes(palettes: Array) -> Array:
	if tier == "quick":
		return ["amber"]
	if tier == "regression":
		return [requested_palette]
	return palettes.duplicate()

func configure_fixture(app: Control, report: Dictionary) -> void:
	report["bake_tier"] = tier
	report["selected_palette"] = requested_palette
	report["full_matrix"] = tier == "full"
	report["run_id"] = run_id
	report["requested_target"] = target
	report["selected_palettes"] = selected_palettes(preload("res://ui/palettes.gd").IDS)
	report["pacing_before"] = {"max_fps":Engine.max_fps,"vsync":int(DisplayServer.window_get_vsync_mode())}
	if uncapped:
		app.set("_graphics_uncapped",true)
		app.preferences.vsync_enabled = false
		app._apply_rendering_preferences()
	report["pacing"] = {"uncapped_requested":uncapped,"max_fps":Engine.max_fps,"vsync":int(DisplayServer.window_get_vsync_mode())}
	report["timing_note"] = "Wall-time stages; frame wait includes rendering/scheduling, readback includes synchronization. No GPU attribution."

func record(stage: String, since: int) -> void:
	_record_into(stages,stage,since)

func record_fixture(stage: String, since: int) -> void:
	_record_into(fixture_breakdown,stage,since)

static func _record_into(dest: Dictionary,stage: String,since: int) -> void:
	var elapsed := Time.get_ticks_usec()-since
	var bucket: Dictionary = dest.get(stage,{"calls":0,"total_us":0,"max_us":0})
	bucket.calls = int(bucket.calls)+1
	bucket.total_us = int(bucket.total_us)+elapsed
	bucket.max_us = maxi(int(bucket.max_us),elapsed)
	dest[stage] = bucket

func checkpoint(report: Dictionary, path: String, force: bool = false) -> bool:
	report["run_id"] = run_id
	report["bake_tier"] = tier
	report["full_matrix"] = tier == "full"
	report["comparison_frames"] = comparison_frames
	report["pixel_compare_policy"] = pixel_policy
	report["reference_treatment"] = comparison_frames == 4 and pixel_policy == "reference"
	report["certification_settling"] = comparison_frames == 4
	var count: int = report.get("cases",[]).size()
	# Preserve a partial manifest with a bounded loss window on hard process
	# termination. Failure and normal completion always force a checkpoint.
	if not force and _last_checkpoint >= 0 and count-_last_checkpoint < 8:
		return true
	var begin := Time.get_ticks_usec()
	report["elapsed_us"] = begin-started
	report["timing"] = stages.duplicate(true)
	# These timings are nested inside fixture_prepare, not extra wall time.
	report["fixture_breakdown"] = fixture_breakdown.duplicate(true)
	var file := FileAccess.open(path,FileAccess.WRITE)
	if file == null:
		push_error("Cannot write bake manifest: "+path)
		return false
	file.store_string(JSON.stringify(report,"\t"))
	file.close()
	record("report_write",begin)
	_last_checkpoint = count
	if force and not run_id.is_empty():
		print("BAKE_MANIFEST: ",path)
	return true

func compare_crop(a: Image,b: Image,crop: Rect2i) -> int:
	return crop_delta(a,b,crop,pixel_policy == "chunked")

static func crop_delta(a: Image,b: Image,crop: Rect2i,chunked: bool = false) -> int:
	if a == null or b == null or a.get_size() != b.get_size() or not Rect2i(Vector2i.ZERO,a.get_size()).encloses(crop):
		return 256
	var left := a.get_region(crop).get_data()
	var right := b.get_region(crop).get_data()
	if left.size() != right.size():
		return 256
	return byte_delta(left,right,chunked)

static func byte_delta(left: PackedByteArray,right: PackedByteArray,chunked: bool = false) -> int:
	if left.size() != right.size():
		return 256
	if left == right:
		return 0
	var worst := 0
	if not chunked or left.size() < 256:
		for i in range(left.size()):
			worst = maxi(worst,absi(int(left[i])-int(right[i])))
		return worst
	# Native exact array equality skips whole identical blocks. Every byte
	# in every differing leaf is inspected, including alpha and tail bytes.
	# No approximation, threshold exit, checksum or sampled comparison.
	for outer in range(0,left.size(),4096):
		var end := mini(outer+4096,left.size())
		if left.slice(outer,end) == right.slice(outer,end):
			continue
		for inner in range(outer,end,256):
			var stop := mini(inner+256,end)
			if left.slice(inner,stop) == right.slice(inner,stop):
				continue
			for i in range(inner,stop):
				worst = maxi(worst,absi(int(left[i])-int(right[i])))
	return worst
