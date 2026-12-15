extends SceneTree
## Explicit target only. Headless identity/schema/geometry-inventory gate,
## not actual display projection, imported raster or framebuffer proof.
const Run = preload("res://tests/bake_diagnostic_run.gd")
const Shell = preload("res://ui/instrumentation/shell_baked_profile.gd")
const Palettes = preload("res://ui/palettes.gd")
const Compact = preload("res://ui/instrumentation/sat_compact_profile.gd")
const Static = preload("res://ui/instrumentation/sat_static_profile.gd")
const Detail = preload("res://ui/instrumentation/sat_detail_profile.gd")
const Cartridge = preload("res://ui/instrumentation/data_baked_profile.gd")
const DataCompact = preload("res://ui/instrumentation/data_compact_profile.gd")
const CommsAnnunciator = preload("res://ui/instrumentation/comms_annunciator_profile.gd")
const CommsStatic = preload("res://ui/instrumentation/comms_static_profile.gd")

func _initialize() -> void:
	if "--production-inventory" in OS.get_cmdline_user_args():
		_production_inventory()
		return
	var run := Run.new()
	var problem := run.configure(true,Palettes.IDS)
	var target := Run.target_info(run.target)
	var bank := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--bake-bank="):
			bank = arg.get_slice("=",1)
	if problem.is_empty() and (target.is_empty() or bank not in ["sat_compact","sat_static","sat_detail","data","data_compact","comms_static","comms_annunciator"]):
		problem = "Preflight requires a supported target and one bank"
	if not problem.is_empty():
		push_error(problem)
		quit(2)
		return
	var driver: String = target.driver
	var physical: Vector2i = target.physical
	var logical: Vector2 = target.logical
	var banks: Array = [bank]
	if bank == "sat_static":
		banks = ["sat_compact","sat_static"]
	elif bank == "sat_detail":
		banks = ["sat_compact","sat_static","sat_detail"]
	elif bank == "comms_annunciator":
		banks = ["comms_static","comms_annunciator"]
	elif bank == "data_compact":
		banks = ["data","data_compact"]
	var rows := []
	var passed := true
	for name in banks:
		for palette in run.selected_palettes(Palettes.IDS):
			var row := _check_profile(name, driver, physical, logical, palette)
			passed = passed and row.pass
			rows.append(row)
	print(JSON.stringify({"protocol":"bake-preflight-v1","target":run.target,"tier":run.tier,"pass":passed,"rows":rows}))
	quit(0 if passed else 2)

# Required committed bank/target inventory. An absent descriptor is a
# regression too, not a reason to shrink the denominator. The shell
# deliberately covers all nine driver/extent combinations; other banks
# only cover their accepted target matrices. No actual display required.
func _production_inventory() -> void:
	var rows := []
	for driver in ["opengl3", "opengl3_angle", "opengl3_es"]:
		for physical in [Vector2i(1024,600), Vector2i(1366,768), Vector2i(2560,1440)]:
			for palette in Palettes.IDS:
				rows.append(_check_profile("shell", driver, physical, Vector2.ZERO, palette))
	for target_name in ["laptop", "desktop"]:
		var target := Run.target_info(target_name)
		var banks := ["data","data_compact","sat_compact","sat_static","sat_detail"]
		if target_name == "laptop":
			banks.append_array(["comms_static","comms_annunciator"])
		for bank in banks:
			for palette in Palettes.IDS:
				rows.append(_check_profile(bank, target.driver, target.physical, target.logical, palette))
	var passed := 0
	var counts := {}
	var expected_paths := {}
	for row in rows:
		var bank: String = row.bank
		if not counts.has(bank):
			counts[bank] = {"eligible":0,"total":0}
		counts[bank].total += 1
		expected_paths[row.path] = true
		if row.pass:
			passed += 1
			counts[bank].eligible += 1
	# New committed bank profiles must be added explicitly to the matrix,
	# not silently ignored. PNGs are checked by the individual loaders.
	var unexpected := []
	for folder in DirAccess.get_directories_at("res://generated"):
		if not folder.ends_with("_bake"):
			continue
		var directory := "res://generated/" + folder
		for file in DirAccess.get_files_at(directory):
			if file.ends_with(".tres") and not expected_paths.has(directory + "/" + file):
				unexpected.append(directory + "/" + file)
				push_error("Bake profile outside required inventory: " + directory + "/" + file)
	for bank in counts:
		print("BAKE INVENTORY %s %d/%d" % [bank, counts[bank].eligible, counts[bank].total])
	var success := passed == rows.size() and rows.size() == expected_paths.size() and not rows.is_empty() and unexpected.is_empty()
	print(JSON.stringify({"protocol":"bake-production-inventory-v1","pass":success,"eligible":passed,"total":rows.size(),"banks":counts,"unexpected":unexpected,"rows":rows}))
	print("BAKE_INVENTORY_RESULT eligible=%d total=%d unexpected=%d pass=%s" % [passed,rows.size(),unexpected.size(),str(success)])
	quit(0 if success else 2)

func _check_profile(name: String, driver: String, physical: Vector2i, logical: Vector2, palette: String) -> Dictionary:
	var profile: Resource
	var path := ""
	var hashes := {}
	match name:
		"shell":
			path = Shell.profile_path(driver,physical,palette)
			profile = Shell.load_profile(driver,physical,palette)
			# Source CI must require every actual input, not the packed
			# shell template's intentionally permissive missing-file path.
			hashes = Shell.source_hashes()
		"sat_compact":
			path = Compact.path_for(driver,physical,palette)
			profile = Compact.load_profile(driver,physical,logical,palette)
		"sat_static":
			path = Static.path_for(driver,physical,palette)
			profile = Static.load_profile(driver,physical,logical,palette)
		"sat_detail":
			path = Detail.path_for(driver,physical,palette)
			profile = Detail.load_profile(driver,physical,logical,palette)
		"comms_annunciator":
			path = CommsAnnunciator.path_for(driver,physical,palette)
			profile = CommsAnnunciator.load_profile(driver,physical,logical,palette)
		"comms_static":
			path = CommsStatic.path_for(driver,physical,palette)
			profile = CommsStatic.load_profile(driver,physical,logical,palette)
		"data":
			path = Cartridge.profile_path(driver,physical,palette)
			profile = Cartridge.load_profile(driver,physical,palette)
		"data_compact":
			path = DataCompact.profile_path(driver,physical,palette)
			profile = DataCompact.load_profile(driver,physical,palette)
	var valid := profile != null and FileAccess.file_exists(path.get_basename()+".png")
	if name == "shell" and valid:
		for source in Shell.SOURCES:
			if not FileAccess.file_exists(source):
				valid = false
		valid = valid and profile.get_meta("sources",{}) == hashes
	var reason := ""
	if not valid:
		reason = _profile_failure(name,path)
		push_error("Missing or stale bake profile: " + path + " / " + reason)
	return {"bank":name,"palette":palette,"path":path,"pass":valid,"reason":reason}

# Report the actual mismatched source names without refreshing metadata.
func _profile_failure(name: String, path: String) -> String:
	if not FileAccess.file_exists(path):
		return "descriptor missing"
	if not FileAccess.file_exists(path.get_basename()+".png"):
		return "atlas PNG missing"
	var resource := ResourceLoader.load(path) as Resource
	if resource == null:
		return "resource load failed"
	var current := {}
	match name:
		"shell": current = Shell.source_hashes()
		"data": current = Cartridge.source_hashes()
		"data_compact": current = DataCompact.source_hashes()
		"sat_compact": current = Compact.source_hashes()
		"sat_static": current = Static.source_hashes()
		"sat_detail": current = Detail.source_hashes()
		"comms_static": current = CommsStatic.source_hashes()
		"comms_annunciator": current = CommsAnnunciator.source_hashes()
	var stored: Variant = resource.get_meta("sources",{})
	if not stored is Dictionary or current.is_empty():
		return "source identity unavailable"
	var mismatches: PackedStringArray = []
	for source in current:
		if not FileAccess.file_exists(source) or stored.get(source) != current[source]:
			mismatches.append(source)
	for source in stored:
		if not current.has(source):
			mismatches.append(source)
	if not mismatches.is_empty():
		return "source identity differs: " + ", ".join(mismatches)
	return "schema, target, region inventory or imported atlas rejected"
