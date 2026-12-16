extends RefCounted
## P4B: actual B policy, normal station physics and original Electrical UI.
## Reuse the accepted production readiness, frame and pixel helpers.
const Production = preload("res://tests/comms_backing_production.gd")
const ORDER := ["A","C","C","A"]
const SAMPLE_US := 5000000
var host
var app
var common: Production
var stage := "not started"
var receipts: Array[Dictionary] = []
var navigation: Array[Dictionary] = []
var _starts: Dictionary = {}

func _init(owner) -> void:
	host = owner
	app = owner.app
	common = Production.new(owner)

static func plan() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for i in range(ORDER.size()):
		var contexts := ["healthy1","fault5"]
		if i >= 2:
			contexts.reverse()
		for workload in contexts:
			result.append({"mode":ORDER[i],"workload":workload,"repeat":1 if i < 2 else 2,"rate":5 if workload == "fault5" else 1})
	return result

func release() -> void:
	common.release()

func _status() -> Dictionary:
	return common._status()

func _problem() -> String:
	return common._problem()

func _memory() -> int:
	return common._memory()

func _frames(count: int) -> void:
	await common._frames(count)

func _ready(mode: String) -> String:
	return await common._ready(mode)

# Shared with headless acceptance: operator commands run unpaused, the
# developer fault admission runs paused, and timed blocks start paused.
static func prepare_workload(application, workload: String) -> String:
	var session = application.station_session
	session.set_config_paused(true)
	if workload not in ["healthy1","latent","fault5"]:
		return "Unknown Electrical workload: "+workload
	if workload in ["fault5","latent"]:
		session.set_config_paused(false)
		if not session.state.electrical.readings().tie.closed:
			var close: Dictionary = session.electrical_command("close","BT-01")
			session.set_config_paused(true)
			if not close.accepted:
				return "Tie close rejected: "+str(close)
		session.set_config_paused(true)
		if not session.debug_weld_tie():
			return "Latent tie weld rejected while paused"
		if workload == "fault5":
			session.set_config_paused(false)
			application._dispatch_schematic_command("open","BT-01")
			session.set_config_paused(true)
	if bool(session.state.electrical.tie_position_mismatch()) != (workload == "fault5"):
		return "Electrical start fault exposure mismatch"
	return ""

func _prepare(spec: Dictionary) -> String:
	release()
	var session = app.station_session
	session.set_physics_process(false)
	var issue: String = host.prepare_case({"page":"home","rate":spec.rate,"repeat":spec.repeat,"frozen":true})
	if not issue.is_empty():
		return issue
	app._switch_subsystem("electrical")
	if app.page != "electrical":
		return "Electrical entry rejected"
	issue = prepare_workload(app,str(spec.workload))
	if not issue.is_empty():
		return issue
	await _frames(4)
	app._set_debug_retained_backing(spec.mode == "C")
	issue = await _ready(spec.mode)
	if not issue.is_empty():
		return issue
	await _frames(3)
	return "" if host._production_coverage("electrical").valid else "Missing Electrical shell coverage"

func sample(spec: Dictionary) -> String:
	stage = "sample "+str(spec)
	var issue := await _prepare(spec)
	if not issue.is_empty():
		return issue
	var session = app.station_session
	var view: Control = app._electrical_overview
	var faulted: bool = spec.workload == "fault5"
	var cached: bool = spec.mode == "C"
	var start_state: Dictionary = session.state.export_state()
	if _starts.has(spec.workload) and _starts[spec.workload] != start_state:
		return "Matched starting state differs"
	_starts[spec.workload] = start_state
	var cover_start: Dictionary = host._production_coverage("electrical")
	var initial := _status()
	var start_mem := _memory()
	var first_second: int = session.state.elapsed_seconds()
	var first_publication: int = host.publications
	var before: int = initial.get("confirmed",0)
	var confirmed := before
	var previous_hits: int = initial.get("hits",0)
	var gaps: Array[int] = []
	var active_gaps: Array[int] = []
	var dirty_gaps: Array[int] = []
	var hit_gaps: Array[int] = []
	var following_gaps: Array[int] = []
	var native_gaps: Array[int] = []
	var previous_motion: Array = []
	var moving := 0
	var fault_frames := 0
	var fault_transitions := 0
	var previous_pose := -1
	var particle_max := 0
	var active_us := 0
	var root_total := 0
	var child_total := 0
	var whole_total := 0
	var count_samples := 0
	var previous_dirty := false
	var updates := 0
	var replay_frames := 0
	var drawn_start := Engine.get_frames_drawn()
	var start_unix := Time.get_unix_time_from_system()
	var start := Time.get_ticks_usec()
	var last := start
	# Ordinary physics owns simulated seconds in this timed interval.
	session.set_physics_process(true)
	session.set_config_paused(false)
	while last-start < SAMPLE_US:
		await host.get_tree().process_frame
		var now := Time.get_ticks_usec()
		var gap := now-last
		last = now
		issue = _problem()
		if not issue.is_empty():
			return issue
		var s := _status()
		if cached and (not s.attached or s.lease != initial.lease or s.fallbacks != initial.fallbacks):
			return "Production backing detached during live sample: "+str(s)
		if not cached and (s.requested or s.attached):
			return "Native treatment acquired backing"
		var completion: int = s.get("confirmed",0)
		var dirty := completion > confirmed
		if completion-confirmed > 1:
			return "Multiple confirmations in one observed process interval"
		confirmed = completion
		var hits: int = s.get("hits",0)
		var replayed := hits > previous_hits
		if hits-previous_hits > 1 or (replayed and dirty):
			return "Inconsistent submitted native/retained frame counts"
		previous_hits = hits
		gaps.append(gap)
		if dirty:
			dirty_gaps.append(gap)
			updates += 1
		elif previous_dirty:
			following_gaps.append(gap)
		elif replayed:
			hit_gaps.append(gap)
		else:
			native_gaps.append(gap)
		if replayed:
			replay_frames += 1
		previous_dirty = dirty
		var dots: int = view._effects._particles.dot_count
		particle_max = maxi(particle_max,dots)
		if dots > 0:
			var motion: Array = [view._effects.phase,dots]
			active_gaps.append(gap)
			active_us += gap
			if not previous_motion.is_empty() and motion[0] != previous_motion[0]:
				moving += 1
			previous_motion = motion
		var effect = view._contact_fault_effects.get("BT-01")
		if is_instance_valid(effect) and effect.visible:
			fault_frames += 1
			var pose: int = effect._applied_pose
			if previous_pose >= 0 and pose != previous_pose:
				fault_transitions += 1
			previous_pose = pose
		if gaps.size()%15 == 0:
			var root_counts: Dictionary = host._representation_counters()
			var child_draws := 0
			if dirty and cached:
				child_draws = app._retained_backing._helper._child.get_render_info(Viewport.RENDER_INFO_TYPE_CANVAS,Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME)
			var whole := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
			if whole != int(root_counts.draws)+child_draws:
				return "Root/child/whole draw accounting mismatch"
			root_total += int(root_counts.draws)
			child_total += child_draws
			whole_total += whole
			count_samples += 1
	session.set_config_paused(true)
	session.set_physics_process(false)
	var end_unix := Time.get_unix_time_from_system()
	var end_state: Dictionary = session.state.export_state()
	var advanced: int = session.state.elapsed_seconds()-first_second
	var published: int = host.publications-first_publication
	var drawn := Engine.get_frames_drawn()-drawn_start
	var final := _status()
	var cover_end: Dictionary = host._production_coverage("electrical")
	if not cover_end.valid or count_samples <= 0 or drawn != gaps.size() or advanced <= 0 or published <= 0:
		return "Free-running timing, publication or bank coverage rejected"
	if cached and (final.confirmed-before != updates or final.requests != final.confirmed or final.hits-initial.hits != replay_frames):
		return "Unconfirmed capture or no resident replay"
	if moving < 2 or particle_max <= 0 or (faulted and (fault_frames <= 0 or fault_transitions < 2)) or (not faulted and fault_frames != 0):
		return "Electrical flow/fault exposure rejected"
	if bool(session.state.electrical.tie_position_mismatch()) != faulted:
		return "Unexpected final tie mismatch state"
	var stats := common.fixture._distribution(gaps)
	host.rows.append({"page":"electrical","workload":spec.workload,"backing_mode":spec.mode,"repeat":spec.repeat,"rate":spec.rate,"frozen":false,"physics_free_running":true,
		"sample_us":SAMPLE_US,"wall_us":last-start,"frames":gaps.size(),"drawn_frames":drawn,"mean_fps":float(gaps.size())*1000000.0/float(last-start),"mean_gap_us":stats.mean_us,
		"p50_us":stats.p50_us,"p95_us":stats.p95_us,"p99_us":stats.p99_us,"max_gap_us":stats.max_us,
		"advanced_seconds":advanced,"publications":published,"start_digest":JSON.stringify(start_state).sha256_text(),"end_digest":JSON.stringify(end_state).sha256_text(),
		"active_frames":active_gaps.size(),"active_us":active_us,"moving_frames":moving,"particle_max":particle_max,"fault_frames":fault_frames,"fault_transitions":fault_transitions,"active_gaps":common.fixture._distribution(active_gaps),
		"hit_gaps":common.fixture._distribution(hit_gaps),"dirty_gaps":common.fixture._distribution(dirty_gaps),"following_gaps":common.fixture._distribution(following_gaps),"native_gaps":common.fixture._distribution(native_gaps),
		"refresh_submissions":updates,"replay_frames":replay_frames,"initial_backing":initial,"final_backing":final,
		"canvas_samples":count_samples,"root_draws_mean":float(root_total)/count_samples,"child_draws_mean":float(child_total)/count_samples,"whole_draws_mean":float(whole_total)/count_samples,
		"texture_before":start_mem,"texture_after":_memory(),"sample_start_unix_seconds":start_unix,"sample_end_unix_seconds":end_unix,"production_start":cover_start,"production_end":cover_end})
	release()
	return ""


# Deterministic poses only in untimed checks. Timing uses ordinary motion.
func _pose(view: Control, phase: float, fault_phase: float) -> void:
	view._effects.set_process(false)
	view._effects.phase = phase
	view._effects._update_layers()
	var effect = view._contact_fault_effects.get("BT-01")
	if is_instance_valid(effect):
		effect.set_process(false)
		effect.phase = fault_phase
		effect._update_pose()

func _pixel(mode: String, key: String, image: Image) -> int:
	if image == null:
		return 256
	if mode == "A":
		common._references[key] = image
		return 0
	return common._compare(key,image)

func parity(mode: String) -> String:
	stage = "Electrical parity "+mode
	var issue := await _prepare({"mode":mode,"workload":"latent","repeat":1,"rate":1})
	if not issue.is_empty():
		return issue
	var session = app.station_session
	var view: Control = app._electrical_overview
	_pose(view,0.25,0.0)
	await _frames(3)
	var before := _status()
	var first: Image = host._backing_read_root()
	_pose(view,0.75,0.0)
	await _frames(3)
	var second: Image = host._backing_read_root()
	var after := _status()
	var foreground_updates: int = after.get("confirmed",0)-before.get("confirmed",0)
	if view._effects._particles.dot_count <= 0 or host._backing_delta(first,second) <= 1 or (mode == "C" and (foreground_updates != 0 or not after.replaying or after.lease != before.lease)):
		return "Particle motion did not move or unnecessarily regenerated"
	var deltas := {"flow1":_pixel(mode,"flow1",first),"flow2":_pixel(mode,"flow2",second)}
	# Real native schematic hit-testing and release, same path as P4A smoke.
	await host.get_tree().process_frame
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	var scale := minf(view.size.x/960.0,view.size.y/450.0)
	event.position = (view.size-Vector2(960,450)*scale)*0.5+Vector2(480,157)*scale
	event.pressed = true
	view._gui_input(event)
	event.pressed = false
	var command_before := _status()
	var started := Time.get_ticks_usec()
	session.set_config_paused(false)
	view._gui_input(event)
	session.set_config_paused(true)
	_pose(view,0.75,0.0)
	await RenderingServer.frame_post_draw
	var command_us := Time.get_ticks_usec()-started
	var command_first: Image = host._backing_read_root()
	if not session.state.electrical.tie_position_mismatch():
		return "Real failed-position command did not expose weld"
	issue = await _ready(mode)
	if not issue.is_empty():
		return issue
	await _frames(3)
	var command_settled: Image = host._backing_read_root()
	var command_after := _status()
	var command_updates: int = command_after.get("confirmed",0)-command_before.get("confirmed",0)
	if host._backing_delta(second,command_first) <= 1 or (mode == "C" and command_updates != 1):
		return "Failed-position command not visible or capture not coalesced"
	deltas["command_first"] = _pixel(mode,"command_first",command_first)
	deltas["command_settled"] = _pixel(mode,"command_settled",command_settled)
	var effect = view._contact_fault_effects.get("BT-01")
	if not is_instance_valid(effect):
		return "Fault effect absent"
	_pose(view,0.75,0.75)
	await _frames(3)
	var blink: Image = host._backing_read_root()
	var fault_updates: int = _status().get("confirmed",0)-command_after.get("confirmed",0)
	if host._backing_delta(command_settled,blink) <= 1 or fault_updates != 0:
		return "Fault blink did not change pixels independently"
	deltas["fault_blink"] = _pixel(mode,"fault_blink",blink)
	var state: Dictionary = session.state.export_state()
	app._set_maintenance_mode(true)
	if not view.open_maintenance_target("BT-01"):
		return "Maintenance popup unavailable"
	_pose(view,0.75,0.75)
	issue = await _ready(mode)
	if not issue.is_empty():
		return issue
	await _frames(3)
	var maintenance: Image = host._backing_read_root()
	if host._backing_delta(blink,maintenance) <= 1 or session.state.export_state() != state:
		return "Maintenance overlay missing or changed truth"
	deltas["maintenance"] = _pixel(mode,"maintenance",maintenance)
	if mode == "A":
		common._references["electrical_state"] = state
	elif common._references["electrical_state"] != state:
		return "Electrical parity state differs"
	for key in deltas:
		if deltas[key] > 1:
			return "Electrical pixel parity rejected: "+key
	receipts.append({"mode":mode,"deltas":deltas,"foreground_updates":foreground_updates,"fault_updates":fault_updates,"command_updates":command_updates,"command_us":command_us,"fault_exposed":true,"maintenance":true,"coverage":host._production_coverage("electrical")})
	app._set_maintenance_mode(false)
	release()
	return ""

func lifecycle(mode: String) -> String:
	stage = "Electrical lifecycle "+mode
	release()
	var issue: String = host.prepare_case({"page":"home","rate":1,"repeat":1,"frozen":true})
	if not issue.is_empty():
		return issue
	app.station_session.set_physics_process(false)
	await _frames(4)
	var home_memory := _memory()
	var mask: int = host.get_window().canvas_cull_mask
	var state: Dictionary = app.station_session.state.export_state()
	app._set_debug_retained_backing(mode == "C")
	for entry in range(2):
		await host.get_tree().process_frame
		var started := Time.get_ticks_usec()
		app._switch_subsystem("electrical")
		app.station_session.set_config_paused(true)
		await RenderingServer.frame_post_draw
		var first_us := Time.get_ticks_usec()-started
		issue = await _ready(mode)
		if not issue.is_empty():
			return issue
		var ready_us := Time.get_ticks_usec()-started
		var view: Control = app._electrical_overview
		_pose(view,0.25,0.0)
		await _frames(3)
		var delta := _pixel(mode,"electrical_entry"+str(entry),host._backing_read_root())
		var held := _memory()
		var attached := _status()
		if delta > 1 or not host._production_coverage("electrical").valid:
			return "Electrical entry parity/coverage rejected"
		await host.get_tree().process_frame
		started = Time.get_ticks_usec()
		app._switch_subsystem("home")
		var released: bool = app.page == "home" and not _status().attached and host.get_window().canvas_cull_mask == mask and not host.get_window().has_meta(&"_retained_backing_owner")
		await RenderingServer.frame_post_draw
		var leave_us := Time.get_ticks_usec()-started
		await _frames(3)
		var released_memory := _memory()
		if not released or released_memory != home_memory or state != app.station_session.state.export_state():
			return "Electrical navigation release/memory/state rejected"
		navigation.append({"mode":mode,"entry":entry+1,"native_first_us":first_us,"ready_us":ready_us,"leave_us":leave_us,"delta":delta,"home_memory":home_memory,"held_memory":held,"released_memory":released_memory,"attached":attached})
	release()
	return ""

func transfer() -> String:
	stage = "shared helper transfer and COMMS pixel regression"
	var issue := await _prepare({"mode":"C","workload":"healthy1","repeat":1,"rate":1})
	if not issue.is_empty():
		return issue
	var helper = app._retained_backing._helper
	var lease: int = _status().lease
	var mask: int = helper._original_mask
	var state: Dictionary = app.station_session.state.export_state()
	app._switch_subsystem("communications")
	issue = await _ready("C")
	if not issue.is_empty():
		return issue
	var transferred: bool = helper == app._retained_backing._helper and _status().lease != lease and _status().instrument == "communications"
	await _frames(3)
	var cached: Image = host._backing_read_root()
	var before := _status()
	await _frames(3)
	var after := _status()
	app._set_debug_retained_backing(false)
	await _frames(3)
	var native: Image = host._backing_read_root()
	var delta: int = host._backing_delta(cached,native)
	var restored: bool = not _status().attached and host.get_window().canvas_cull_mask == mask and not host.get_window().has_meta(&"_retained_backing_owner")
	if not transferred or not restored or delta > 1 or after.confirmed != before.confirmed or after.hits <= before.hits or app.station_session.state.export_state() != state or not host._production_coverage("communications").valid:
		return "COMMS transfer or parity rejected"
	receipts.append({"mode":"transfer","same_helper":transferred,"native_restored":restored,"delta":delta,"hits":after.hits-before.hits,"coverage":host._production_coverage("communications")})
	release()
	return ""

func run() -> String:
	for spec in plan():
		print("P4B starting timed block: ",spec)
		var issue := await sample(spec)
		if not issue.is_empty():
			return issue
	for mode in ["A","C"]:
		print("P4B starting parity: ",mode)
		var issue := await parity(mode)
		if not issue.is_empty():
			return issue
	for mode in ["A","C"]:
		print("P4B starting lifecycle: ",mode)
		var issue := await lifecycle(mode)
		if not issue.is_empty():
			return issue
	var issue := await transfer()
	if not issue.is_empty():
		return issue
	stage = "complete"
	return ""
