extends RefCounted
## G4 controlled active-use comparison. Use actual station commands and
## publications, with identical simulation steps paced by a real-time clock.
## No production cache policy or additional backing regions.
const Pilot = preload("res://tests/comms_backing_pilot.gd")
const ORDER := ["A","C","C","A"]
const WORKLOADS := ["idle","traffic1","traffic5"]
const SECONDS := 5
var host
var app
var pilot: Pilot
var error := ""
var pairs: Dictionary = {}
var receipts: Array[Dictionary] = []
var navigation: Array[Dictionary] = []
var _state_ref: Dictionary = {}
var _command_count := 0
var stage := "not started"

func _init(fixture) -> void:
	host = fixture
	app = fixture.app

func _problem() -> String:
	var problem: String = host._representation_problem()
	if problem.is_empty() and pilot != null:
		problem = pilot.error
	return problem

func release() -> void:
	if is_instance_valid(host) and host.is_inside_tree() and DisplayServer.get_name() != "headless":
		host.set_process_input(true)
		host.get_viewport().gui_disable_input = true
	if pilot != null:
		pilot.release()
		pilot = null

func _install(mode: String) -> String:
	if mode == "A":
		return ""
	pilot = Pilot.new()
	pilot.track_reasons = true
	var problem := pilot.install(host,app)
	if problem.is_empty():
		pilot.select("C")
	return problem

# Start from ordinary commissioned station configuration. Discover reachable
# channels through the same public commands as the operator (no truth edits).
func setup_radios() -> String:
	var session = app.station_session
	for id in ["HF-01","VHF-01"]:
		var radio = session.state.terrestrial_radio(id)
		var rack: String = "NET-01" if id == "HF-01" else "NET-02"
		if radio.assigned_rack() != rack and not session.terrestrial_command(id,"rack",rack).accepted:
			return "Radio rack configuration rejected: "+id
		var channels: Array = radio.available_channels()
		if channels.is_empty():
			return "No known radio channel: "+id
		var linked := false
		for channel in channels:
			if radio.active():
				session.terrestrial_command(id,"disconnect")
			if radio.readings().channel != channel and not session.terrestrial_command(id,"channel",channel).accepted:
				continue
			if not session.terrestrial_command(id,"connect").accepted:
				continue
			for i in range(12):
				session.advance(1.0)
				if radio.is_linked():
					linked = true
					break
				if not radio.active():
					break
			if linked:
				break
		if not linked:
			return "No linked authored channel: "+id
	return ""

func _query_ready() -> String:
	for id in ["HF-01","VHF-01"]:
		var radio = app.station_session.state.terrestrial_radio(id)
		if not radio.is_linked():
			return "Traffic lost linked radio: "+id
		if radio.can_query():
			if not app.station_session.terrestrial_command(id,"query").accepted:
				return "Ready query rejected: "+id
			_command_count += 1
	return ""

func _motion(view: Control) -> Array:
	var result := []
	for glyph in view._path_glyphs:
		if glyph.visible:
			result.append([glyph.position,glyph.rotation])
	return result

func _distribution(values: Array[int]) -> Dictionary:
	if values.is_empty():
		return {"count":0}
	var total := 0
	for v in values:
		total += v
	values.sort()
	return {"count":values.size(),"mean_us":float(total)/values.size(),"p50_us":host._percentile(values,0.5),"p95_us":host._percentile(values,0.95),"p99_us":host._percentile(values,0.99),"max_us":values[-1]}

func _counts(updated: bool) -> Dictionary:
	if pilot != null:
		return pilot.counters_for_frame(updated)
	var root_counts: Dictionary = host._representation_counters()
	return {"root":root_counts,"child":{"draws":0,"objects":0,"primitives":0},"whole":{
		"draws":RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
		"objects":RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME),
		"primitives":RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)}}

func sample(mode: String, workload: String, repeat: int) -> String:
	release()
	var rate := 5 if workload == "traffic5" else 1
	var traffic := workload != "idle"
	var session = app.station_session
	# Keep deterministic whole-second steps in the timed interval, not an
	# unobserved variable number of automatic physics publications.
	session.set_physics_process(false)
	var problem: String = host.prepare_case({"page":"communications","rate":rate,"repeat":repeat,"frozen":true})
	if not problem.is_empty():
		return problem
	var view: Control = app._communications
	view.select_device("SAT-01")
	session.set_config_paused(false)
	if traffic:
		problem = setup_radios()
		if not problem.is_empty():
			return problem
	session.set_config_paused(true)
	await host._compact_frame(4)
	# Install after ordinary page construction, outside timed steady state.
	problem = _install(mode)
	if not problem.is_empty():
		return problem
	await host._compact_frame(4)
	await host.get_tree().create_timer(0.5).timeout
	if not _problem().is_empty():
		return _problem()
	var cover_start: Dictionary = host._production_coverage("communications")
	if not cover_start.valid:
		return "Missing production coverage at live start"
	var start_state: Dictionary = session.state.export_state()
	var start_second: int = session.state.elapsed_seconds()
	var pub_start: int = host.publications
	var before: int = pilot.completed if pilot != null else 0
	var wanted_before: int = pilot.wanted if pilot != null else 0
	if pilot != null:
		pilot.invalidation_reasons.clear()
	_command_count = 0
	var updates := 0
	var last_update := before
	var gaps: Array[int] = []
	var active_gaps: Array[int] = []
	var dirty_gaps: Array[int] = []
	var following_gaps: Array[int] = []
	var hit_gaps: Array[int] = []
	var active_frames := 0
	var moving_frames := 0
	var pulse_frames := {"HF-01":0,"VHF-01":0}
	var previous_motion: Array = []
	var previous_active := false
	var previous_dirty := false
	var root_total := 0
	var child_total := 0
	var whole_total := 0
	var count_samples := 0
	var published_ticks := 0
	var tick_late_max := 0
	var ticks := SECONDS*rate
	var start_unix := Time.get_unix_time_from_system()
	var drawn_start := Engine.get_frames_drawn()
	var start := Time.get_ticks_usec()
	var last := start
	session.set_config_paused(false)
	if traffic:
		problem = _query_ready()
		if not problem.is_empty():
			return problem
	# Start at one simulated second per interval, so every final tick is
	# included in the observed frame distribution and exact state comparison.
	while published_ticks < ticks or last-start < SECONDS*1000000:
		await host.get_tree().process_frame
		var now := Time.get_ticks_usec()
		problem = _problem()
		if not problem.is_empty():
			return problem
		var gap := now-last
		gaps.append(gap)
		last = now
		var completed: int = pilot.completed if pilot != null else 0
		var dirty := completed > last_update
		if completed-last_update > 1:
			return "More than one capture per observed process interval"
		last_update = completed
		if dirty:
			dirty_gaps.append(gap)
			updates += 1
		elif previous_dirty:
			following_gaps.append(gap)
		else:
			hit_gaps.append(gap)
		previous_dirty = dirty
		var motion := _motion(view)
		var active := not motion.is_empty()
		if active:
			for id in pulse_frames:
				if view._traffic_pulses.has(id):
					pulse_frames[id] += 1
			active_frames += 1
			active_gaps.append(gap)
			if previous_active and motion != previous_motion:
				moving_frames += 1
		previous_active = active
		previous_motion = motion
		if gaps.size() % 15 == 0:
			var counts := _counts(dirty)
			if counts.whole.draws != counts.root.draws+counts.child.draws:
				return "Active root/child/whole draw accounting mismatch"
			root_total += int(counts.root.draws)
			child_total += int(counts.child.draws)
			whole_total += int(counts.whole.draws)
			count_samples += 1
		var due := mini(ticks,floori(float(now-start)*rate/1000000.0)+1)
		while published_ticks < due:
			tick_late_max = maxi(tick_late_max,int(now-start-published_ticks*1000000.0/rate))
			session.advance(1.0)
			published_ticks += 1
			if traffic and published_ticks < ticks:
				problem = _query_ready()
				if not problem.is_empty():
					return problem
		if last-start > (SECONDS+2)*1000000:
			return "Controlled publication deadline exceeded"
	session.set_config_paused(true)
	var end_unix := Time.get_unix_time_from_system()
	var end_state: Dictionary = session.state.export_state()
	var published: int = host.publications-pub_start
	var drawn := Engine.get_frames_drawn()-drawn_start
	var cover_end: Dictionary = host._production_coverage("communications")
	if not cover_end.valid or count_samples <= 0 or drawn <= 0 or session.state.elapsed_seconds()-start_second != ticks or published != ticks+_command_count:
		return "Live coverage or deterministic publication mismatch"
	if traffic and (active_frames < 5 or moving_frames < 2 or _command_count < 2 or pulse_frames["HF-01"] <= 0 or pulse_frames["VHF-01"] <= 0):
		return "No verified moving real radio traffic"
	if not traffic and active_frames != 0:
		return "Idle context unexpectedly rendered traffic"
	if pilot != null and (pilot.completed-before != updates or pilot.submitted != pilot.completed or pilot.fallbacks != 0):
		return "Active cache generation accounting mismatch"
	# Equality within each workload, independent of render and wall timing.
	var signature := {"start":start_state,"end":end_state,"publications":published,"commands":_command_count}
	if not pairs.has(workload):
		pairs[workload] = signature
	elif pairs[workload] != signature:
		return "Matched active state or command sequence differs: "+workload
	var state_digest := JSON.stringify(end_state).sha256_text()
	var stats := _distribution(gaps)
	host.rows.append({"page":"communications","workload":workload,"backing_mode":mode,"repeat":repeat,"frozen":false,"rate":rate,
		"sample_us":SECONDS*1000000,"wall_us":last-start,"frames":gaps.size(),"drawn_frames":drawn,"mean_fps":float(gaps.size())*1000000.0/float(last-start),
		"p50_us":stats.p50_us,"p95_us":stats.p95_us,"p99_us":stats.p99_us,"max_gap_us":stats.max_us,"mean_gap_us":stats.mean_us,
		"advanced_seconds":ticks,"publications":published,"query_commands":_command_count,"state_digest":state_digest,"max_tick_lateness_us":tick_late_max,
		"active_frames":active_frames,"moving_frames":moving_frames,"pulse_frames":pulse_frames,"active_gaps":_distribution(active_gaps),
		"hit_gaps":_distribution(hit_gaps),"dirty_gaps":_distribution(dirty_gaps),"following_gaps":_distribution(following_gaps),
		"refresh_submissions":updates,"invalidations":pilot.wanted-wanted_before if pilot != null else 0,"invalidation_reasons":pilot.invalidation_reasons.duplicate() if pilot != null else {},"fallbacks":pilot.fallbacks if pilot != null else 0,
		"canvas_samples":count_samples,"canvas_draw_calls_mean":float(root_total)/count_samples,"root_draws_mean":float(root_total)/count_samples,
		"child_draws_mean":float(child_total)/count_samples,"whole_draws_mean":float(whole_total)/count_samples,
		"sample_start_unix_seconds":start_unix,"sample_end_unix_seconds":end_unix,"production_start":cover_start,"production_end":cover_end})
	release()
	return ""

# Exact paired first/settled frames, with actual native selection command
# delivered through Viewport.push_input, not Button signal emission.
func _click(local: Vector2, pressed: bool) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = local
	motion.global_position = local
	if pressed:
		host.get_viewport().push_input(motion,true)
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	event.position = local
	event.global_position = local
	event.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	host.get_viewport().push_input(event,true)

# Pick an interior point of the actual equipment selection polygon, not
# its status row (which opens a sub-instrument on a single click).
func selection_point(view: Control, id: String) -> Vector2:
	var poly: PackedVector2Array = view._region(id,"selection_region")
	if poly.is_empty():
		return Vector2.INF
	var bounds := Rect2(poly[0],Vector2.ZERO)
	for point in poly:
		bounds = bounds.expand(point)
	var best := Vector2.INF
	var clearance := -1.0
	for y in range(1,12):
		for x in range(1,12):
			var point := bounds.position + bounds.size*Vector2(x,y)/12.0
			if view._body_at(point) != id:
				continue
			var distance := INF
			for i in range(poly.size()):
				distance = minf(distance,point.distance_to(Geometry2D.get_closest_point_to_segment(point,poly[i],poly[(i+1)%poly.size()])))
			if distance > clearance:
				clearance = distance
				best = point
	return best

func interaction(mode: String) -> String:
	stage = "navigation "+mode+" prepare home"
	release()
	var problem: String = host.prepare_case({"page":"home","rate":1,"repeat":1,"frozen":true})
	if not problem.is_empty():
		return problem
	app.station_session.set_physics_process(false)
	await host._compact_frame(3)
	var before_state: Dictionary = app.station_session.state.export_state()
	var memory_before: int = RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED)
	for entry in range(2):
		stage = "navigation "+mode+" entry "+str(entry+1)
		var started := Time.get_ticks_usec()
		app._switch_subsystem("communications")
		app.station_session.set_config_paused(true)
		if app.page != "communications":
			return "COMMS navigation failed"
		# Native first presented frame is retained during layout settling.
		await RenderingServer.frame_post_draw
		var first_us := Time.get_ticks_usec()-started
		var view: Control = app._communications
		if not is_instance_valid(view):
			return "COMMS entry has no original view"
		view.select_device("SAT-01")
		var native: Image = await host._compact_frame(4)
		if native == null or not _problem().is_empty():
			return "Navigation native frame unavailable: "+_problem()
		var settled_native_us := Time.get_ticks_usec()-started
		var install_us := 0
		var capture_us := 0
		var allocation_before: int = RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED)
		if mode == "C":
			var install_start := Time.get_ticks_usec()
			problem = _install(mode)
			install_us = Time.get_ticks_usec()-install_start
			if not problem.is_empty():
				return problem
			await RenderingServer.frame_post_draw
			capture_us = Time.get_ticks_usec()-install_start
			var captured: Image = host._backing_read_root()
			if host._backing_delta(native,captured) > 1 or pilot.completed != 1:
				return "Navigation first cached frame mismatch"
		var ready_us := settled_native_us+capture_us
		stage = "navigation "+mode+" pointer "+str(entry+1)
		var point := selection_point(view,"HF-01")
		if not point.is_finite():
			return "No interior HF equipment selection point"
		var local: Vector2 = view._canvas.get_global_transform_with_canvas()*point
		# Inject only in a normal process callback, outside frame_post_draw.
		await host.get_tree().process_frame
		var selection_start := Time.get_ticks_usec()
		var submitted_before: int = pilot.completed if pilot != null else 0
		# Fixture blocks arbitrary input normally. Enable only around
		# synthetic Viewport events; ordinary button hit-testing runs.
		host.set_process_input(false)
		host.get_viewport().gui_disable_input = false
		_click(local,true)
		await RenderingServer.frame_post_draw
		var press_us := Time.get_ticks_usec()-selection_start
		if app.page != "communications" or not is_instance_valid(view) or app._communications != view:
			return "Pointer unexpectedly opened another instrument"
		var selected: Image = host._backing_read_root()
		var first_updates: int = pilot.completed-submitted_before if pilot != null else 0
		if view.selected_id != "HF-01" or selected == null:
			return "Silhouette press did not select HF-01 in COMMS"
		await host.get_tree().process_frame
		var release_start := Time.get_ticks_usec()
		_click(local,false)
		await RenderingServer.frame_post_draw
		var selection_us := Time.get_ticks_usec()-release_start
		host.get_viewport().gui_disable_input = true
		host.set_process_input(true)
		if app.page != "communications" or not is_instance_valid(view) or view.selected_id != "HF-01":
			return "Pointer release did not preserve original selection"
		var settled: Image = await host._compact_frame(3)
		var key := "entry"+str(entry)
		var delta := 0
		var settled_delta := 0
		if mode == "A":
			_state_ref[key] = {"first":selected,"settled":settled}
		else:
			delta = host._backing_delta(_state_ref[key].first,selected)
			settled_delta = host._backing_delta(_state_ref[key].settled,settled)
			if delta > 1 or settled_delta > 1:
				host.environment["failed_pixels"] = host._backing_pixel_failure(_state_ref[key].first,selected) if delta > 1 else host._backing_pixel_failure(_state_ref[key].settled,settled)
				return "Matched pointer first/settled parity rejected"
		problem = _problem()
		if not problem.is_empty():
			return problem
		var held_memory: int = RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED)
		stage = "navigation "+mode+" leave "+str(entry+1)
		var leave_start := Time.get_ticks_usec()
		release()
		var adapter_released_memory: int = RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED)
		app._switch_subsystem("home")
		app.station_session.set_config_paused(true)
		await RenderingServer.frame_post_draw
		var leave_us := Time.get_ticks_usec()-leave_start
		var released_memory: int = RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED)
		if app.page != "home" or app.station_session.state.export_state() != before_state:
			return "Navigation or interaction changed frozen authoritative state"
		navigation.append({"mode":mode,"entry":entry+1,"native_first_us":first_us,"install_us":install_us,"capture_us":capture_us,"ready_us":ready_us,
			"pointer_press_us":press_us,"pointer_first_us":press_us,"pointer_release_us":selection_us,"leave_us":leave_us,"selected":"HF-01","first_delta":delta,"settled_delta":settled_delta,"selection_updates":first_updates,
			"memory_before":memory_before,"allocation_before":allocation_before,"held_texture_memory":held_memory,"adapter_released_texture_memory":adapter_released_memory,"released_texture_memory":released_memory})
		await host._compact_frame(3)
	return ""

func traffic_parity() -> String:
	release()
	var problem: String = host.prepare_case({"page":"communications","rate":1,"repeat":1,"frozen":true})
	if not problem.is_empty():
		return problem
	var session = app.station_session
	session.set_physics_process(false)
	var view: Control = app._communications
	view.select_device("SAT-01")
	session.set_config_paused(false)
	problem = setup_radios()
	if not problem.is_empty():
		return problem
	_command_count = 0
	problem = _query_ready()
	if not problem.is_empty():
		return problem
	session.advance(1.0)
	session.set_config_paused(true)
	view.set_process(false)
	if view._traffic_pulses.is_empty():
		return "No traffic pulse for parity capture"
	# Native and cached views of the same real traffic interval and poses.
	view._traffic_age = 0.1
	view._animate_traffic()
	var native_first: Image = await host._compact_frame(4)
	var native_motion := _motion(view)
	view._traffic_age = 0.35
	view._animate_traffic()
	var native_second: Image = await host._compact_frame(3)
	var second_motion := _motion(view)
	if native_first == null or native_second == null or native_motion.is_empty() or native_motion == second_motion:
		return "Native traffic poses did not move"
	view._traffic_age = 0.1
	view._animate_traffic()
	await host._compact_frame(3)
	problem = _install("C")
	if not problem.is_empty():
		return problem
	await RenderingServer.frame_post_draw
	var cached_first: Image = host._backing_read_root()
	var first_delta: int = host._backing_delta(native_first,cached_first)
	var before: int = pilot.completed
	view._traffic_age = 0.35
	view._animate_traffic()
	await RenderingServer.frame_post_draw
	var cached_second: Image = host._backing_read_root()
	var second_delta: int = host._backing_delta(native_second,cached_second)
	var updates: int = pilot.completed-before
	receipts.append({"first_delta":first_delta,"second_delta":second_delta,"motion_matched":_motion(view)==second_motion,"foreground_only_updates":updates,"real_pulses":view._traffic_pulses.keys()})
	if first_delta > 1 or second_delta > 1 or updates != 0 or _motion(view) != second_motion or not _problem().is_empty():
		return "Active traffic pose parity or unnecessary capture rejected"
	release()
	return ""

func run(navigation_only: bool = false) -> String:
	if navigation_only:
		return await run_navigation()
	for i in range(ORDER.size()):
		var mode: String = ORDER[i]
		var repeat := 1 if i < 2 else 2
		var workloads := WORKLOADS.duplicate()
		if repeat == 2:
			workloads.reverse()
		for workload in workloads:
			var problem := await sample(mode,workload,repeat)
			if not problem.is_empty():
				return problem
	var parity_problem := await traffic_parity()
	if not parity_problem.is_empty():
		return parity_problem
	return await run_navigation()

func run_navigation() -> String:
	for mode in ["A","C"]:
		var problem := await interaction(mode)
		if not problem.is_empty():
			return problem
	stage = "complete"
	return ""
