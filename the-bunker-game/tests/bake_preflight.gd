extends SceneTree
## Explicit target only. Headless identity/schema/geometry-inventory gate,
## not actual display projection, imported raster or framebuffer proof.
const Run = preload("res://tests/bake_diagnostic_run.gd")
const Palettes = preload("res://ui/palettes.gd")
const Compact = preload("res://ui/instrumentation/sat_compact_profile.gd")
const Static = preload("res://ui/instrumentation/sat_static_profile.gd")
const Detail = preload("res://ui/instrumentation/sat_detail_profile.gd")
const Cartridge = preload("res://ui/instrumentation/data_baked_profile.gd")
const DataCompact = preload("res://ui/instrumentation/data_compact_profile.gd")
const CommsCompact = preload("res://ui/instrumentation/comms_compact_profile.gd")
const CommsAnnunciator = preload("res://ui/instrumentation/comms_annunciator_profile.gd")
const CommsStatic = preload("res://ui/instrumentation/comms_static_profile.gd")

func _initialize() -> void:
	var run := Run.new()
	var problem := run.configure(true,Palettes.IDS)
	var target := Run.target_info(run.target)
	var bank := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--bake-bank="):
			bank = arg.get_slice("=",1)
	if problem.is_empty() and (target.is_empty() or bank not in ["sat_compact","sat_static","sat_detail","data","data_compact","comms_static","comms_compact","comms_annunciator"]):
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
	elif bank == "comms_compact":
		banks = ["comms_static","comms_compact"]
	elif bank == "comms_annunciator":
		banks = ["comms_static","comms_annunciator"]
	elif bank == "data_compact":
		banks = ["data","data_compact"]
	var rows := []
	var passed := true
	for name in banks:
		for palette in run.selected_palettes(Palettes.IDS):
			var profile: Resource
			var path := ""
			match name:
				"sat_compact":
					path = Compact.path_for(driver,physical,palette)
					profile = Compact.load_profile(driver,physical,logical,palette)
				"sat_static":
					path = Static.path_for(driver,physical,palette)
					profile = Static.load_profile(driver,physical,logical,palette)
				"sat_detail":
					path = Detail.path_for(driver,physical,palette)
					profile = Detail.load_profile(driver,physical,logical,palette)
				"comms_compact":
					path = CommsCompact.path_for(driver,physical,palette)
					profile = CommsCompact.load_profile(driver,physical,logical,palette)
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
			passed = passed and valid
			rows.append({"bank":name,"palette":palette,"path":path,"pass":valid})
			if not valid:
				push_error("Missing or stale bake profile: "+path)
	print(JSON.stringify({"protocol":"bake-preflight-v1","target":run.target,"tier":run.tier,"pass":passed,"rows":rows}))
	quit(0 if passed else 2)
