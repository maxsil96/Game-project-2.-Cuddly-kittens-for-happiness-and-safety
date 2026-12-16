extends RefCounted
## Machine-readable results and compact human-readable summaries.
const USER_DIRECTORY := "user://benchmarks/results"

static func _repo_root() -> String:
	var root := ProjectSettings.globalize_path("res://").path_join("..").simplify_path()
	if not OS.has_feature("template") and FileAccess.file_exists(root.path_join("TECHNICAL_BASELINE.md")):
		return root
	return ""

static func directory() -> String:
	var root := _repo_root()
	return ProjectSettings.globalize_path(USER_DIRECTORY) if root.is_empty() else root.path_join("benchmarks/results")

static func _git_path(base: String, path: String) -> String:
	return path.simplify_path() if path.is_absolute_path() else base.path_join(path).simplify_path()

static func _revision_at(root: String) -> String:
	var git_dir := root.path_join(".git")
	if FileAccess.file_exists(git_dir):
		var pointer := FileAccess.get_file_as_string(git_dir).strip_edges()
		if not pointer.begins_with("gitdir: "):
			return "unknown"
		git_dir = _git_path(root, pointer.trim_prefix("gitdir: "))
	var head := git_dir.path_join("HEAD")
	if not FileAccess.file_exists(head):
		return "unknown"
	var common_dir := git_dir
	var common_pointer := git_dir.path_join("commondir")
	if FileAccess.file_exists(common_pointer):
		common_dir = _git_path(git_dir, FileAccess.get_file_as_string(common_pointer).strip_edges())
	var value := FileAccess.get_file_as_string(head).strip_edges()
	# Follow a bounded number of symbolic references; detached HEAD needs none.
	for _depth in range(4):
		if not value.begins_with("ref: "):
			break
		var ref_name := value.trim_prefix("ref: ")
		value = ""
		for directory_path in [git_dir, common_dir]:
			var ref_path: String = str(directory_path).path_join(ref_name)
			if FileAccess.file_exists(ref_path):
				value = FileAccess.get_file_as_string(ref_path).strip_edges()
				break
		if value.is_empty():
			var packed := common_dir.path_join("packed-refs")
			if FileAccess.file_exists(packed):
				for line in FileAccess.get_file_as_string(packed).split("\n"):
					var fields: PackedStringArray = line.strip_edges().split(" ", false, 1)
					if fields.size() == 2 and fields[1] == ref_name:
						value = fields[0]
						break
	return value if value.length() == 40 and value.is_valid_hex_number() else "unknown"

static func _revision() -> String:
	var root := _repo_root()
	return "unknown" if root.is_empty() else _revision_at(root)

static func metadata() -> Dictionary:
	return {"schema": 1, "utc": Time.get_datetime_string_from_system(true),
		"engine": Engine.get_version_info().string, "os": OS.get_name(),
		"cpu": OS.get_processor_name(), "logical_cpus": OS.get_processor_count(),
		"display_driver": DisplayServer.get_name(), "max_fps": Engine.max_fps,
		"revision": _revision()}

static func summary(result: Dictionary) -> String:
	if result.get("mode") == "shared_graphics_compare":
		return _shared_graphics_summary(result)
	if result.get("mode") in ["graphical_isolation", "logistics_benchmark", "logistics_isolation", "logistics_timing"]:
		return _isolation_summary(result)
	var lines: Array[String] = ["MERIDIAN // SIMULATION PROFILE",
		"Mode: %s / workload: %s / instrumented: %s" % [result.get("mode", ""), result.get("case", ""), result.get("instrumented", false)],
		"Completed seconds: %s / wall seconds: %.3f / measured work seconds: %.3f" % [result.get("completed_seconds", 0), float(result.get("wall_us", 0)) / 1000000.0, float(result.get("work_us", 0)) / 1000000.0],
		"Correctness: %s / interrupted: %s" % [result.get("correctness", "not checked"), result.get("interrupted", false)],
		"Engine: %s / %s / %s / rev %s" % [result.get("engine", ""), result.get("os", ""), result.get("cpu", ""), result.get("revision", "unknown")]]
	if result.has("solver_mode"):
		lines.append("Electrical solver mode: " + str(result.solver_mode))
	var wall := float(result.get("wall_us", 0))
	if wall > 0.0:
		lines.append("Simulated s / wall s: %.2f" % (float(result.get("completed_seconds", 0)) * 1000000.0 / wall))
	if result.has("max_batch_us"):
		lines.append("Batches: %s / max batch %.3f ms / max frame-start gap %.3f ms" % [result.get("batches", 0), float(result.max_batch_us) / 1000.0, float(result.get("max_frame_gap_us", 0)) / 1000.0])
	var profile: Dictionary = result.get("profile", {})
	if not profile.is_empty():
		var steps: Dictionary = profile.steps
		lines.append("Steps: %d / median %.3f ms / P95 %.3f ms / P99 %.3f ms / max %.3f ms" % [steps.count, steps.median_us / 1000.0, steps.p95_us / 1000.0, steps.p99_us / 1000.0, steps.max_us / 1000.0])
		lines.append("Frame max gap: %.3f ms; step percentile samples: %d%s" % [profile.frames.max_gap_us / 1000.0, steps.sample_count, " (truncated)" if steps.samples_truncated else ""])
		var navigation: Dictionary = profile.frames.get("navigation", {})
		if not navigation.is_empty():
			lines.append("NAVIGATION (first/repeat in capture; next two frame gaps, not GPU timings)")
			for bucket in navigation:
				var entry: Dictionary = navigation[bucket]
				lines.append("%s | visits %d | sampled gaps %d | max %.3f ms" % [bucket, entry.visits, entry.gaps, entry.max_gap_us / 1000.0])
		var graphics: Dictionary = profile.frames.get("graphics", {})
		if not graphics.is_empty():
			lines.append("GRAPHICS / main viewport counters only; steady gaps exclude first two after entry")
			lines.append("Renderer: %s / %s / GPU: %s / window: %s / reported root texture: %s / effective cap: %s" % [
				result.get("rendering_method", "unknown"), result.get("rendering_driver", "unknown"),
				result.get("gpu", "unknown"), result.get("window_size", "unknown"),
				result.get("root_texture_size", "unknown"), result.get("max_fps", "unknown")])
			if result.has("production_renderers"):
				lines.append("Production rendering paths: " + str(result.production_renderers))
			else:
				# Historical reports used selectable experimental factors.
				lines.append("OMIT (NATIVE diagnostic only): " + str(result.get("render_omit", "none")))
				lines.append("Prepared geometry backend: " + str(result.get("mesh_backend", "none")))
				lines.append("Ordered shape factor: " + str(result.get("shape_factor", "none")))
				lines.append("Narrow invalidation: " + str(result.get("narrow_invalidation", false)))
				lines.append("Section invalidation: " + str(result.get("section_invalidation", false)))
				lines.append("Prepared run reuse: " + str(result.get("prepared_reuse", false)))
				lines.append("Regional geometry: " + str(result.get("regional_geometry", false)))
				lines.append("Retained mesh resources: " + str(result.get("retained_mesh_resources", false)))
			lines.append("Canvas primitives are backend topology counts; legacy canvas_vertices fields alias them.")
			if result.has("resolution_audit"):
				lines.append("Resolution audit: " + str(result.resolution_audit))
				lines.append(str(result.get("root_texture_size_note", "")))
			for bucket in graphics:
				var entry: Dictionary = graphics[bucket]
				lines.append("%s | gaps %d | samples %d | p50/p95/p99/max %.3f / %.3f / %.3f / %.3f ms" % [
					bucket, entry.gap_count, entry.sample_count, entry.p50_us / 1000.0,
					entry.p95_us / 1000.0, entry.p99_us / 1000.0, entry.max_gap_us / 1000.0])
				lines.append("  compositions %d | geometry updates %d | text updates %d | latest commands %s | text entries %d" % [
					entry.composition_count, entry.geometry_updates, entry.text_updates,
					str(entry.geometry_commands), entry.text_commands])
				lines.append("  layout: " + str(entry.layout))
				if entry.has("gauge_guard_replay_fallbacks"):
					lines.append("  transient gauge guard native replays: %d" % entry.gauge_guard_replay_fallbacks)
					lines.append("  guard reasons: %s | resize pending %d | rebuild pending %d" % [str(entry.get("gauge_guard_reasons", {})), entry.get("gauge_guard_resize_pending", 0), entry.get("gauge_guard_rebuild_pending", 0)])
					lines.append("  guard empty source callbacks: %d" % entry.get("gauge_guard_empty_source", 0))
				if entry.has("invalidation_requests"):
					lines.append("  invalidation requests: " + str(entry.invalidation_requests))
				if entry.has("invalidation_passes"):
					lines.append("  coalesced invalidation passes: " + str(entry.invalidation_passes))
				if entry.has("geometry_change_kinds"):
					lines.append("  geometry changes: " + str(entry.geometry_change_kinds) + " | gauges: " + str(entry.changed_gauges))
					lines.append("  fill-only with all spans accepted: %d" % entry.get("fill_only_all_spans_accepted", 0))
				if entry.has("region_work"):
					lines.append("  regional work: " + str(entry.region_work))
				if entry.has("preparation_work"):
					lines.append("  preparation generated/reused work: " + str(entry.preparation_work))
				if entry.has("section_assembly_passes"):
					lines.append("  section assemblies %d | collected %d | reused %d" % [entry.section_assembly_passes, entry.sections_collected, entry.sections_reused])
					lines.append("  section counts: " + str(entry.section_counts))
					if entry.has("section_change_kinds"):
						lines.append("  collected section changes: " + str(entry.section_change_kinds))
				if entry.has("partial_text_passes"):
					lines.append("  partial text passes %d | header %d | footer %d" % [entry.partial_text_passes, entry.partial_header_passes, entry.partial_footer_passes])
				if entry.has("prepared_replays"):
					lines.append("  prepared replays %d | total requests %d | triangle-array %d | mesh %d | submitted vertices %d | indices %d" % [entry.prepared_replays, entry.prepared_submission_requests, entry.triangle_submission_requests, entry.mesh_submission_requests, entry.submitted_vertices, entry.submitted_indices])
				elif entry.has("triangle_replays"):
					lines.append("  triangle replays %d | submission requests %d | submitted vertices %d | indices %d" % [entry.triangle_replays, entry.triangle_submission_requests, entry.submitted_vertices, entry.submitted_indices])
				if entry.has("mesh_resource_work"):
					lines.append("  retained mesh work: " + str(entry.mesh_resource_work))
				if int(entry.canvas_samples) > 0:
					lines.append("  root canvas samples %d | mean/max draws %.1f/%d | mean objects %.1f | mean primitives %.1f" % [
						entry.canvas_samples, entry.canvas_draw_calls_mean, entry.canvas_draw_calls_max,
						entry.canvas_objects_mean, entry.get("canvas_primitives_mean", entry.get("canvas_vertices_mean", 0.0))])
				else:
					lines.append("  root canvas counters unavailable / no valid samples")
		lines.append("SCOPE | CALLS | INCLUSIVE ms | EXCLUSIVE ms | MEAN ms | MAX ms | EXCLUSIVE %")
		for row in profile.scopes:
			lines.append("%s | %d | %.3f | %.3f | %.3f | %.3f | %.1f%%" % [row.scope, row.calls, row.inclusive_us / 1000.0, row.exclusive_us / 1000.0, row.mean_us / 1000.0, row.max_us / 1000.0, row.exclusive_percent])
		if profile.has("solver_execution"):
			var execution: Dictionary = profile.solver_execution
			lines.append("Elapsed solver intervals: %d / reused %d / fallback %d / reference %d" % [execution.steps, execution.reused, execution.fallback, execution.reference])
			for reason in execution.fallback_reasons:
				lines.append("Fallback / %s: %d" % [reason, execution.fallback_reasons[reason]])
		lines.append("SLOWEST STEPS / SCENARIO SECOND | ms")
		for spike in steps.worst:
			lines.append("%d | %.3f" % [spike.station_second, spike.us / 1000.0])
	return "\n".join(lines) + "\n"

static func _isolation_summary(result: Dictionary) -> String:
	var benchmark: bool = result.get("mode") == "logistics_benchmark"
	var focused: bool = result.get("mode") == "logistics_isolation"
	var timing: bool = result.get("mode") == "logistics_timing"
	var fixture: Dictionary = result.get("fixture", {})
	var lines: Array[String] = ["MERIDIAN // LOGISTICS TIMING" if timing else ("MERIDIAN // LOGISTICS BENCHMARK" if benchmark else ("MERIDIAN // LOGISTICS ISOLATION" if focused else "MERIDIAN // GRAPHICAL ISOLATION")),
		"Engine: %s / %s / %s / rev %s" % [result.get("engine", ""), result.get("os", ""), result.get("cpu", ""), result.get("revision", "unknown")],
		"GPU: %s / %s / %s / window %s / cap %s / VSync %s" % [result.get("gpu", ""), result.get("rendering_method", ""), result.get("rendering_driver", ""), result.get("window_size", ""), result.get("max_fps", ""), result.get("vsync_reported", "")],
		"Interrupted: %s / original station restored: %s / %s" % [result.get("interrupted", true), result.get("original_station_restored", false), result.get("error", "")],
		"Fixture: %s. %.1f s warmup / %.1f s sample. %s" % [fixture.get("scenario", "fresh idle station"), float(fixture.get("warmup_us", 1500000)) / 1000000.0, float(fixture.get("sample_us", 5000000)) / 1000000.0, "Paired instrumented/plain sampling." if timing else "No simulation timing instrumentation."],
		"Mean FPS includes all sampled gaps; steady percentiles omit first two. Canvas counters are root viewport samples, not GPU timings.",
		"CASE | FPS | p50/p95/p99/max ms | simulated s | draw calls / primitives (mean)"]
	if result.has("original_max_fps"):
		lines.insert(3, "Original effective cap: %s / restored: %s (0 = uncapped; saved preference unchanged)" % [result.original_max_fps, result.get("original_max_fps_restored", false)])
	for row in result.get("isolation", []):
		var graph: Dictionary = row.graphics
		lines.append("%s | %.2f | %.2f / %.2f / %.2f / %.2f | %d | %s" % [
			row.id, row.mean_fps, float(graph.get("p50_us", 0)) / 1000.0, float(graph.get("p95_us", 0)) / 1000.0,
			float(graph.get("p99_us", 0)) / 1000.0, float(graph.get("max_gap_us", 0)) / 1000.0, row.advanced_seconds,
			"%.1f / %.1f" % [graph.get("canvas_draw_calls_mean", 0.0), graph.get("canvas_primitives_mean", 0.0)] if graph.get("canvas_samples", 0) > 0 else "unavailable"])
	if timing:
		lines.append("Adjacent identical fixture pairs alternate instrumentation order. Only timed cases attach scopes during sampling. Full scope/step/graphics profiles in JSON; exclusive sums do not represent total CPU/GPU work.")
		for row in result.get("isolation", []):
			if not row.has("profile"):
				continue
			var profile: Dictionary = row.profile
			lines.append("%s: step p95 %.3f ms / max %.3f ms" % [row.id, float(profile.steps.p95_us) / 1000.0, float(profile.steps.max_us) / 1000.0])
			for scope in profile.scopes.slice(0, 8):
				lines.append("  %s: %d calls, exclusive %.3f ms total, inclusive max %.3f ms" % [scope.scope, scope.calls, float(scope.exclusive_us) / 1000.0, float(scope.max_us) / 1000.0])
	elif benchmark:
		lines.append("Case IDs identify page, nominal/active and time rate. Current VSync and cap retained; capped samples cannot establish headroom. JSON includes workload observations before warmup and at sample end.")
	elif focused:
		lines.append("Two reversed-order passes; compare both normal/frozen pairs and repeat spread. Frozen stops simulation/publications, not rendering; no layer omissions or alternate renderers.")
	else:
		lines.append("Omissions are independent comparisons; differences are not additive. Capped samples cannot establish headroom.")
	return "\n".join(lines) + "\n"

static func _shared_graphics_summary(result: Dictionary) -> String:
	var compact: bool = result.get("protocol", "") == "data-compact-compare-v1"
	var data_bake: bool = compact or result.get("protocol", "") == "data-cartridge-compare-v1"
	var sat_bake: bool = str(result.get("protocol","")).begins_with("sat-")
	var retained: bool = result.get("protocol","") in ["comms-retained-production-v1","electrical-retained-production-v1","retained-portability-v1","retained-portability-resize-v1","comms-retained-bank-policy-v1"]
	var fixture: Dictionary = result.get("fixture",{})
	var fixture_note := "Two reversed-order passes; 2 s warmup / 10 s measurement. Frozen suspends simulation and publications, not rendering."
	if retained:
		fixture_note = "Same revision; %d planned cases; %.1f s warmup / %.1f s sample. Separate parity and lifecycle checks; actual coverage in JSON." % [int(fixture.get("case_count",0)),float(fixture.get("warmup_us",0))/1000000.0,float(fixture.get("sample_us",0))/1000000.0]
	elif sat_bake:
		fixture_note = "Same revision; two reversed-order passes; %.1f s warmup / %.1f s sample; fixed banks as recorded in JSON." % [float(fixture.get("warmup_us",1000000))/1000000.0,float(fixture.get("sample_us",4000000))/1000000.0]
	elif data_bake:
		fixture_note = "Same revision; two reversed-order passes; 1 s warmup / 3 s sample; shell baked in both treatments."
	elif result.get("case") == "comms_etw_trace":
		fixture_note = "One frozen 30 s capture; 2 s warmup. No viewport timing enabled."
	var lines: Array[String] = ["MERIDIAN // DATA COMPACT COMPARISON" if compact else ("MERIDIAN // DATA CARTRIDGE COMPARISON" if data_bake else "MERIDIAN // SHARED GRAPHICS COMPARISON"),
		"Protocol: %s / revision: %s / host: %s / GPU: %s" % [result.get("protocol", ""), result.get("revision", ""), result.get("cpu", ""), result.get("gpu", "")],
		"Window: %s / cap: %s / VSync: %s / palette: %s" % [result.get("window_size", ""), result.get("max_fps", ""), result.get("vsync_actual", ""), result.get("palette", "")],
		"Interrupted: %s / %s" % [result.get("interrupted", true), result.get("error", "")],
		fixture_note,
		"PAGE/WORKLOAD/TREATMENT | PASS | FROZEN | FPS | p50/p95/p99/max ms | simulated s / publications | root/child/whole draws" if retained else "PAGE | PASS | FROZEN | FPS | p50/p95/p99/max ms | simulated s / publications | draws / primitives"]
	for row in result.get("comparisons", []):
		var page_label: String = str(row.page)
		var counters := "unavailable"
		if retained:
			page_label = "%s/%s/%s" % [row.page,row.get("workload",""),row.get("treatment",row.get("backing_mode",""))]
			if row.get("canvas_samples",0) > 0 and row.has("root_draws_mean") and row.has("child_draws_mean") and row.has("whole_draws_mean"):
				counters = "%.1f / %.1f / %.1f" % [row.root_draws_mean,row.child_draws_mean,row.whole_draws_mean]
		elif row.canvas_samples > 0:
			counters = "%.1f / %.1f" % [row.get("canvas_draw_calls_mean",0.0),row.get("canvas_primitives_mean",0.0)]
		lines.append("%s | %d | %s | %.2f | %.2f / %.2f / %.2f / %.2f | %d / %d | %s" % [
			page_label, row.repeat, row.frozen, row.mean_fps, row.p50_us / 1000.0, row.p95_us / 1000.0, row.p99_us / 1000.0, row.max_gap_us / 1000.0,
			row.advanced_seconds, row.publications, counters])
		if data_bake:
			lines.append("  DATA %s | entry setup %.3f ms | next process %.3f ms | coverage %s" % ["BAKED" if row.data_baked else "PROCEDURAL", row.entry_prepare_us / 1000.0, row.entry_first_process_us / 1000.0, str(row.coverage_end.data)])
			if compact:
				lines.append("  COMPACT %s | coverage %s | acquisition %s" % ["BAKED" if row.compact_baked else "PROCEDURAL", str(row.coverage_end.compact), str(row.compact_acquisition)])
		if sat_bake:
			lines.append("  SAT compact=%s static=%s detail=%s | entry %.3f ms | coverage %s" % [row.get("sat_compact_baked",false),row.get("sat_static_baked",false),row.get("sat_detail_baked",false),row.get("entry_prepare_us",0)/1000.0,str(row.get("coverage_end",{}))])
		if row.has("viewport_timing"):
			lines.append("  Viewport timing: %s / UTC Unix seconds %.6f–%.6f / PID %s" % ["ON" if row.viewport_timing else "OFF",row.sample_start_unix_seconds,row.sample_end_unix_seconds,result.get("process_id","unknown")])
			if row.has("viewport_cpu"):
				var cpu: Dictionary = row.viewport_cpu
				lines.append("  Viewport CPU elapsed: valid %d / invalid %d / duplicate frame skips %d" % [cpu.valid_samples,cpu.invalid_samples,cpu.duplicate_drawn_frame_skips])
				if cpu.available:
					lines.append("  CPU elapsed mean/p50/p95/p99/max ms: %.3f / %.3f / %.3f / %.3f / %.3f" % [cpu.mean_us/1000.0,cpu.p50_us/1000.0,cpu.p95_us/1000.0,cpu.p99_us/1000.0,cpu.max_us/1000.0])
				else:
					lines.append("  CPU elapsed unavailable (no positive finite samples)")
	if result.has("timing_note"):
		lines.append(str(result.timing_note))
	if retained:
		lines.append("Viewport counters are not GPU timings. Compare matched workloads and repetitions; JSON contains actual coverage, traffic exposure, refreshes, parity and lifecycle evidence.")
	else:
		lines.append("Viewport counters are not GPU timings. Compare paired compact treatments with cartridges held fixed; expanded reader retains seven compact controls." if compact else ("Viewport counters are not GPU timings. Compare paired DATA treatments within the same page/mode and both repetitions; expanded reader is the negative control." if data_bake else "Viewport counters are not GPU timings. Compare same page/mode and both repetitions across branches; branch-local installed equipment differs."))
	return "\n".join(lines) + "\n"

static func write(result: Dictionary, override_directory: String = "") -> Dictionary:
	var folder := directory() if override_directory.is_empty() else ProjectSettings.globalize_path(override_directory)
	var error := DirAccess.make_dir_recursive_absolute(folder)
	if error != OK and override_directory.is_empty():
		folder = ProjectSettings.globalize_path(USER_DIRECTORY)
		error = DirAccess.make_dir_recursive_absolute(folder)
	if error != OK:
		return {"ok": false, "error": error_string(error)}
	var stem := "profile_%s_%d_%d" % [Time.get_datetime_string_from_system(true).replace(":", "-"), OS.get_process_id(), Time.get_ticks_usec()]
	var path := folder.path_join(stem)
	var json := FileAccess.open(path + ".json", FileAccess.WRITE)
	if json == null:
		return {"ok": false, "error": error_string(FileAccess.get_open_error())}
	json.store_string(JSON.stringify(result, "\t") + "\n")
	json.flush()
	error = json.get_error()
	json.close()
	if error != OK:
		return {"ok": false, "error": "JSON: " + error_string(error)}
	var txt := FileAccess.open(path + ".txt", FileAccess.WRITE)
	if txt == null:
		return {"ok": false, "error": "JSON saved; TXT: " + error_string(FileAccess.get_open_error()), "directory": folder}
	txt.store_string(summary(result))
	txt.flush()
	error = txt.get_error()
	txt.close()
	if error != OK:
		return {"ok": false, "error": "JSON saved; TXT: " + error_string(error), "directory": folder}
	return {"ok": true, "path": path + ".json", "directory": folder}
