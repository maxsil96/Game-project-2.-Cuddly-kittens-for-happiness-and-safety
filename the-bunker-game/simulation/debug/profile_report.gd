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

static func _revision() -> String:
	var root := _repo_root()
	if root.is_empty():
		return "unknown"
	var head := root.path_join(".git/HEAD")
	if not FileAccess.file_exists(head):
		return "unknown"
	var value := FileAccess.get_file_as_string(head).strip_edges()
	if value.begins_with("ref: "):
		var ref_path := root.path_join(".git").path_join(value.trim_prefix("ref: "))
		value = FileAccess.get_file_as_string(ref_path).strip_edges() if FileAccess.file_exists(ref_path) else ""
	return value if value.length() == 40 else "unknown"

static func metadata() -> Dictionary:
	return {"schema": 1, "utc": Time.get_datetime_string_from_system(true),
		"engine": Engine.get_version_info().string, "os": OS.get_name(),
		"cpu": OS.get_processor_name(), "logical_cpus": OS.get_processor_count(),
		"display_driver": DisplayServer.get_name(), "max_fps": Engine.max_fps,
		"revision": _revision()}

static func _scale_summary(result: Dictionary) -> String:
	var lines: Array[String] = ["MERIDIAN // PRESENTATION SCALE BENCHMARK / " + str(result.get("workload", "isolated")).to_upper(), "Status: %s / fixture v%s / wall %.3f s / station unchanged: %s" % [result.get("status", ""), result.get("fixture_version", 0), float(result.get("wall_us", 0)) / 1000000.0, result.get("station_unchanged", false)],
		"Engine: %s / %s / %s / rev %s" % [result.get("engine", ""), result.get("os", ""), result.get("cpu", ""), result.get("revision", "unknown")],
		"Renderer: %s / GPU: %s / window: %s / cap: %s / VSync: %s" % [result.get("rendering_method", ""), result.get("gpu", ""), result.get("window_size", ""), result.get("max_fps", 0), result.get("vsync", "")],
		"Frame-start gaps, not GPU timings. Entry and phase transition samples are separate."]
	for case_row in result.get("cases", []):
		lines.append("\n%dX / %d UNITS / %s / %s / %s / %s" % [case_row.scale, case_row.modules, case_row.backend, case_row.get("partition", "WHOLE"), case_row.get("entry_policy", "FORCE"), case_row.status])
		for phase in case_row.phases:
			var frames: Dictionary = phase.frames
			lines.append("%s | %.2fs | frames %d | P50/P95/P99/max %.3f/%.3f/%.3f/%.3f ms | updates %d/%d" % [phase.phase, float(phase.wall_us) / 1000000.0, frames.count, frames.p50_us / 1000.0, frames.p95_us / 1000.0, frames.p99_us / 1000.0, frames.max_us / 1000.0, phase.completed_updates, phase.applied_updates])
			if phase.has("layout"):
				var layout: Dictionary = phase.layout
				lines.append("  source %d | text %d (%d chars) | projection %s" % [layout.source_entries, layout.text_entries, layout.text_characters, layout.projected_scale])
			if phase.has("first_draw_callback_us"):
				lines.append("  entry construct %.3f ms | draw callbacks %.3f ms | next observed frame %.3f ms" % [phase.construct_us / 1000.0, phase.first_draw_callback_us / 1000.0, phase.first_observed_frame_us / 1000.0])
			if frames.canvas_samples > 0:
				lines.append("  root draws mean/max %.1f/%d | samples %d" % [frames.canvas_draw_calls_mean, frames.canvas_draw_calls_max, frames.canvas_samples])
			if phase.has("work"):
				lines.append("  work: " + str(phase.work))
			for scope in phase.scope_report.scopes:
				lines.append("  %s | calls %d | incl/excl %.3f/%.3f ms | max %.3f ms" % [scope.scope, scope.calls, scope.inclusive_us / 1000.0, scope.exclusive_us / 1000.0, scope.max_us / 1000.0])
	return "\n".join(lines) + "\n"

static func summary(result: Dictionary) -> String:
	if result.get("mode") == "presentation_scale":
		return _scale_summary(result)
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
