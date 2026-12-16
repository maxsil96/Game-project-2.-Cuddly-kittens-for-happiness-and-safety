extends RefCounted
## P3 acceptance of the actual application B policy. Reuse the commissioned
## radio setup, motion probe and silhouette hit testing, not the G3 adapter.
const Active = preload("res://tests/comms_backing_active.gd")
const ORDER := ["A","C","C","A"]
const WORKLOADS := ["idle","traffic1","traffic5"]
const SAMPLE_US := 5000000
var host
var app
var fixture: Active
var stage := "not started"
var receipts: Array[Dictionary] = []
var navigation: Array[Dictionary] = []
var _starts: Dictionary = {}
var _references: Dictionary = {}

func _init(owner) -> void:
	host = owner
	app = owner.app
	fixture = Active.new(owner)

static func plan() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for i in range(ORDER.size()):
		var contexts := WORKLOADS.duplicate()
		if i >= 2:
			contexts.reverse()
		for workload in contexts:
			result.append({"mode":ORDER[i],"workload":workload,"repeat":1 if i < 2 else 2,"rate":5 if workload == "traffic5" else 1})
	return result

# A/B/C/D: direct baked / direct native / retained baked / retained native.
# The reverse pass balances ordering; only one representative active workload.
static func bank_policy_plan() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var order := ["A","B","C","D","D","C","B","A"]
	for i in range(order.size()):
		var treatment: String = order[i]
		result.append({"treatment":treatment,"banks":treatment in ["A","C"],
			"mode":"C" if treatment in ["C","D"] else "A","workload":"traffic1","repeat":1 if i < 4 else 2,"rate":1})
	return result

func release() -> void:
	if not is_instance_valid(app) or not app.is_inside_tree():
		return
	app.station_session.set_config_paused(true)
	app._set_debug_retained_backing(false)
	fixture.release()

func _status() -> Dictionary:
	return app.retained_backing_status()

func _problem() -> String:
	return host._representation_problem()

func _memory() -> int:
	return RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED)

func _frames(count: int) -> void:
	for i in range(count):
		await host.get_tree().process_frame
	await RenderingServer.frame_post_draw

func _ready(mode: String) -> String:
	# Binds via production policy. Never call helper.attach directly here.
	var started := Time.get_ticks_usec()
	while Time.get_ticks_usec()-started < 4000000:
		await host.get_tree().process_frame
		await RenderingServer.frame_post_draw
		var issue := _problem()
		if not issue.is_empty():
			return issue
		var s := _status()
		if host._bank_policy_compare and app.page == "communications" and not host._production_coverage("communications").valid:
			continue
		if mode == "A" and not s.requested and not s.attached:
			return ""
		if mode == "C" and s.requested and s.attached and s.replaying and s.resident == s.generation and s.confirmed > 0:
			return ""
	return "Production path did not reach "+mode+": "+str(_status())

func _prepare(spec: Dictionary) -> String:
	release()
	var session = app.station_session
	session.set_physics_process(false)
	var issue: String = host.prepare_case({"page":"communications","rate":spec.rate,"repeat":spec.repeat,"frozen":true})
	if not issue.is_empty():
		return issue
	var view: Control = app._communications
	view.select_device("SAT-01")
	session.set_config_paused(false)
	if spec.workload != "idle":
		issue = fixture.setup_radios()
		if not issue.is_empty():
			return issue
	session.set_config_paused(true)
	await _frames(4)
	app._set_debug_retained_backing(spec.mode == "C")
	issue = await _ready(spec.mode)
	if not issue.is_empty():
		return issue
	await _frames(3)
	return "" if host._production_coverage("communications").valid else "Missing production bank coverage"

func sample(spec: Dictionary) -> String:
	stage = "sample "+str(spec)
	var issue := await _prepare(spec)
	if not issue.is_empty():
		return issue
	var session = app.station_session
	var view: Control = app._communications
	var traffic: bool = spec.workload != "idle"
	var cached: bool = spec.mode == "C"
	var start_state: Dictionary = session.state.export_state()
	if _starts.has(spec.workload) and _starts[spec.workload] != start_state:
		return "Matched starting state differs"
	_starts[spec.workload] = start_state
	var cover_start: Dictionary = host._production_coverage("communications")
	var initial := _status()
	var start_mem := _memory()
	var first_second: int = session.state.elapsed_seconds()
	var last_second := first_second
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
	var pulse_frames := {"HF-01":0,"VHF-01":0}
	var active_us := 0
	var root_total := 0
	var child_total := 0
	var whole_total := 0
	var count_samples := 0
	var previous_dirty := false
	var updates := 0
	var replay_frames := 0
	fixture._command_count = 0
	var drawn_start := Engine.get_frames_drawn()
	var start_unix := Time.get_unix_time_from_system()
	var start := Time.get_ticks_usec()
	var last := start
	# Ordinary physics owns simulated seconds in this timed interval.
	session.set_physics_process(true)
	session.set_config_paused(false)
	if traffic:
		issue = fixture._query_ready()
		if not issue.is_empty():
			return issue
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
		var motion := fixture._motion(view)
		if not motion.is_empty():
			active_gaps.append(gap)
			active_us += gap
			if not previous_motion.is_empty() and motion != previous_motion:
				moving += 1
			for id in pulse_frames:
				if view._traffic_pulses.has(id):
					pulse_frames[id] += 1
		previous_motion = motion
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
		var second: int = session.state.elapsed_seconds()
		if traffic and second != last_second and last-start < SAMPLE_US:
			issue = fixture._query_ready()
			if not issue.is_empty():
				return issue
		last_second = second
	session.set_config_paused(true)
	session.set_physics_process(false)
	var end_unix := Time.get_unix_time_from_system()
	var end_state: Dictionary = session.state.export_state()
	var advanced: int = session.state.elapsed_seconds()-first_second
	var published: int = host.publications-first_publication
	var drawn := Engine.get_frames_drawn()-drawn_start
	var final := _status()
	var cover_end: Dictionary = host._production_coverage("communications")
	if not cover_end.valid or count_samples <= 0 or drawn != gaps.size() or advanced <= 0 or published < fixture._command_count:
		return "Free-running timing, publication or bank coverage rejected"
	if cached and (final.confirmed-before != updates or final.requests != final.confirmed or final.hits-initial.hits != replay_frames or replay_frames == 0):
		return "Unconfirmed capture or no resident replay"
	if traffic and (moving < 2 or pulse_frames["HF-01"] <= 0 or pulse_frames["VHF-01"] <= 0 or fixture._command_count < 2):
		return "Both real traffic streams must move during sample"
	if not traffic and not active_gaps.is_empty():
		return "Idle workload unexpectedly produced visible traffic"
	var stats := fixture._distribution(gaps)
	host.rows.append({"page":"communications","workload":spec.workload,"backing_mode":spec.mode,"repeat":spec.repeat,"rate":spec.rate,"frozen":false,"physics_free_running":true,
		"sample_us":SAMPLE_US,"wall_us":last-start,"frames":gaps.size(),"drawn_frames":drawn,"mean_fps":float(gaps.size())*1000000.0/float(last-start),"mean_gap_us":stats.mean_us,
		"p50_us":stats.p50_us,"p95_us":stats.p95_us,"p99_us":stats.p99_us,"max_gap_us":stats.max_us,
		"advanced_seconds":advanced,"publications":published,"query_commands":fixture._command_count,"start_digest":JSON.stringify(start_state).sha256_text(),"end_digest":JSON.stringify(end_state).sha256_text(),
		"active_frames":active_gaps.size(),"active_us":active_us,"moving_frames":moving,"pulse_frames":pulse_frames,"active_gaps":fixture._distribution(active_gaps),
		"hit_gaps":fixture._distribution(hit_gaps),"dirty_gaps":fixture._distribution(dirty_gaps),"following_gaps":fixture._distribution(following_gaps),"native_gaps":fixture._distribution(native_gaps),
		"refresh_submissions":updates,"replay_frames":replay_frames,"initial_backing":initial,"final_backing":final,
		"canvas_samples":count_samples,"root_draws_mean":float(root_total)/count_samples,"child_draws_mean":float(child_total)/count_samples,"whole_draws_mean":float(whole_total)/count_samples,
		"texture_before":start_mem,"texture_after":_memory(),"sample_start_unix_seconds":start_unix,"sample_end_unix_seconds":end_unix,"production_start":cover_start,"production_end":cover_end})
	release()
	return ""

func _compare(key: String, image: Image) -> int:
	var reference: Image = _references.get(key)
	var delta: int = host._backing_delta(reference,image)
	if delta > 1:
		host.environment["failed_pixels"] = host._backing_pixel_failure(reference,image)
		host.environment["failed_pixel_case"] = key
	return delta

func _capture_pose(view: Control, age: float) -> Image:
	view._traffic_age = age
	view._animate_traffic()
	await _frames(3)
	return host._backing_read_root()

func parity(mode: String) -> String:
	stage = "traffic and equipment parity "+mode
	var issue := await _prepare({"mode":mode,"workload":"traffic1","repeat":1,"rate":1})
	if not issue.is_empty():
		return issue
	var session = app.station_session
	var view: Control = app._communications
	# Explicit steps are only for deterministic pose/command equivalence,
	# never part of a free-running timing block.
	session.set_config_paused(false)
	fixture._command_count = 0
	issue = fixture._query_ready()
	if not issue.is_empty():
		return issue
	session.advance(1.0)
	session.set_config_paused(true)
	view.set_process(false)
	if view._traffic_pulses.is_empty():
		return "No traffic for matched poses"
	var first: Image = await _capture_pose(view,0.1)
	issue = await _ready(mode)
	if not issue.is_empty():
		return issue
	first = host._backing_read_root()
	var before := _status()
	var motion_before := fixture._motion(view)
	var second: Image = await _capture_pose(view,0.35)
	var motion_after := fixture._motion(view)
	var after := _status()
	var cached := mode == "C"
	if first == null or second == null or motion_before.is_empty() or motion_before == motion_after or (cached and (not after.replaying or after.lease != before.lease or after.confirmed != before.confirmed)):
		return "Traffic pose did not move or unnecessarily regenerated"
	var deltas := {"pose1":0,"pose2":0,"selection_first":0,"selection_settled":0,"command_first":0,"command_settled":0}
	if mode == "A":
		_references["pose1"] = first
		_references["pose2"] = second
	else:
		deltas.pose1 = _compare("pose1",first)
		deltas.pose2 = _compare("pose2",second)
	# Real native silhouette hit-testing while traffic is visibly present.
	await host.get_tree().process_frame
	var point := fixture.selection_point(view,"HF-01")
	if not point.is_finite():
		return "No equipment selection point"
	var local: Vector2 = view._canvas.get_global_transform_with_canvas()*point
	host.set_process_input(false)
	host.get_viewport().gui_disable_input = false
	var select_before := _status()
	var started := Time.get_ticks_usec()
	fixture._click(local,true)
	await RenderingServer.frame_post_draw
	var selected_us := Time.get_ticks_usec()-started
	if app.page != "communications" or not is_instance_valid(view) or view.selected_id != "HF-01":
		return "Actual silhouette input rejected"
	var selection_first: Image = host._backing_read_root()
	await host.get_tree().process_frame
	fixture._click(local,false)
	host.get_viewport().gui_disable_input = true
	host.set_process_input(true)
	issue = await _ready(mode)
	if not issue.is_empty():
		return issue
	var selection_ready_us := Time.get_ticks_usec()-started
	await _frames(3)
	var selection_settled: Image = host._backing_read_root()
	var selection_updates: int = _status().get("confirmed",0)-select_before.get("confirmed",0)
	if cached and selection_updates != 1:
		return "Selection must coalesce into one confirmed capture"
	# An actual station equipment command, not direct mutation of truth.
	await host.get_tree().process_frame
	var command_before := _status()
	started = Time.get_ticks_usec()
	var outcome: Dictionary = session.satellite_command("heater","SAT-01","OFF")
	if not outcome.accepted:
		return "Actual heater command rejected: "+str(outcome)
	# refresh_live may re-enable animation after a publication; hold the
	# same real traffic pose in both untimed graphical references.
	view.set_process(false)
	view._traffic_age = 0.35
	view._animate_traffic()
	await RenderingServer.frame_post_draw
	var command_us := Time.get_ticks_usec()-started
	var command_first: Image = host._backing_read_root()
	issue = await _ready(mode)
	if not issue.is_empty():
		return issue
	var command_ready_us := Time.get_ticks_usec()-started
	await _frames(3)
	var command_settled: Image = host._backing_read_root()
	var command_updates: int = _status().get("confirmed",0)-command_before.get("confirmed",0)
	if host._backing_delta(second,selection_first) <= 1 or host._backing_delta(selection_settled,command_first) <= 1:
		return "Actual selection/command did not change visible image"
	var images := {"selection_first":selection_first,"selection_settled":selection_settled,"command_first":command_first,"command_settled":command_settled}
	for key in images:
		if images[key] == null:
			return "Missing "+key+" image"
		if mode == "A":
			_references[key] = images[key]
		else:
			deltas[key] = _compare(key,images[key])
	var state: Dictionary = session.state.export_state()
	if mode == "A":
		_references["state"] = state
	elif _references["state"] != state:
		return "Matched parity command state differs"
	receipts.append({"mode":mode,"deltas":deltas,"motion":true,"foreground_updates":after.get("confirmed",0)-before.get("confirmed",0),
		"selection_updates":selection_updates,"command_updates":command_updates,"selection_us":selected_us,"command_us":command_us,"selected":"HF-01","command":"heater SAT-01 OFF","coverage":host._production_coverage("communications")})
	if host._bank_policy_compare:
		receipts[-1]["selection_ready_us"] = selection_ready_us
		receipts[-1]["command_ready_us"] = command_ready_us
	for key in deltas:
		if deltas[key] > 1:
			return "Production pixel parity rejected: "+key
	if cached and command_updates > 1:
		return "Unnecessary repeated command capture"
	release()
	return ""

func lifecycle(mode: String, extended: bool = true) -> String:
	stage = "entry / reentry "+mode
	release()
	var issue: String = host.prepare_case({"page":"home","rate":1,"repeat":1,"frozen":true})
	if not issue.is_empty():
		return issue
	app.station_session.set_physics_process(false)
	await _frames(4)
	app._set_debug_retained_backing(mode == "C")
	var home_memory := _memory()
	var root_mask: int = host.get_window().canvas_cull_mask
	var state: Dictionary = app.station_session.state.export_state()
	for entry in range(2):
		await host.get_tree().process_frame
		var started := Time.get_ticks_usec()
		app._switch_subsystem("communications")
		app.station_session.set_config_paused(true)
		await RenderingServer.frame_post_draw
		var first_us := Time.get_ticks_usec()-started
		issue = await _ready(mode)
		if not issue.is_empty():
			return issue
		var ready_us := Time.get_ticks_usec()-started
		await _frames(3)
		var view: Control = app._communications
		var image: Image = host._backing_read_root()
		var key := "entry"+str(entry)
		var delta := 0
		if mode == "A":
			_references[key] = image
		else:
			delta = _compare(key,image)
		var coverage: Dictionary = host._production_coverage("communications")
		if image == null or delta > 1 or not coverage.valid:
			return "Entry parity/coverage rejected"
		var held := _memory()
		var attached := _status()
		await host.get_tree().process_frame
		started = Time.get_ticks_usec()
		app._switch_subsystem("home")
		app.station_session.set_config_paused(true)
		var released: bool = not _status().attached and host.get_window().canvas_cull_mask == root_mask
		await RenderingServer.frame_post_draw
		var leave_us := Time.get_ticks_usec()-started
		await _frames(3)
		var released_memory := _memory()
		if not released or released_memory != home_memory or state != app.station_session.state.export_state():
			return "Navigation release/memory/state rejected"
		navigation.append({"mode":mode,"entry":entry+1,"native_first_us":first_us,"ready_us":ready_us,"leave_us":leave_us,"delta":delta,
			"home_memory":home_memory,"held_memory":held,"released_memory":released_memory,"attached":attached})
		if host._bank_policy_compare:
			navigation[-1]["coverage"] = coverage
	# Re-enter and exercise both independent application switches. Preserve
	# actual bake coverage on restoration; no persistence of preferences.
	if mode == "C" and extended:
		stage = "B/P and unsafe composition fallback"
		await host.get_tree().process_frame
		app._switch_subsystem("communications")
		app.station_session.set_config_paused(true)
		issue = await _ready("C")
		if not issue.is_empty():
			return issue
		app._set_debug_baked_rendering(false)
		if _status().attached or not _status().requested:
			return "P failed to release retained backing"
		issue = await _ready("C")
		if not issue.is_empty():
			return issue
		app._set_debug_baked_rendering(true)
		issue = await _ready("C")
		if not issue.is_empty():
			return issue
		await _frames(3)
		if not host._production_coverage("communications").valid:
			return "P failed to restore production coverage"
		# Actual application palette rebuild using session-local fixture
		# preferences (do not write the owner's saved settings).
		stage = "palette transition"
		var before_palette: String = app.preferences.palette
		app.preferences.palette = "phosphor"
		app._render()
		app.station_session.set_config_paused(true)
		issue = await _ready("C")
		if not issue.is_empty():
			return issue
		await _frames(3)
		var other_cached: Image = host._backing_read_root()
		app._set_debug_retained_backing(false)
		await _frames(3)
		var other_native: Image = host._backing_read_root()
		var palette_delta: int = host._backing_delta(other_native,other_cached)
		if palette_delta > 1 or not host._production_coverage("communications").valid:
			return "Alternate palette backing/coverage rejected"
		app._set_debug_retained_backing(true)
		issue = await _ready("C")
		if not issue.is_empty():
			return issue
		app.preferences.palette = before_palette
		app._render()
		app.station_session.set_config_paused(true)
		issue = await _ready("C")
		if not issue.is_empty():
			return issue
		await _frames(3)
		if not host._production_coverage("communications").valid:
			return "Amber bank restoration rejected"
		# Logical resize exercises real root projection/layout and bank changes
		# without moving the owner's physical fullscreen window.
		stage = "logical projection change"
		var window: Window = host.get_window()
		var original_logical := window.content_scale_size
		var lease_before: int = _status().lease
		await host.get_tree().process_frame
		window.content_scale_size = original_logical + Vector2i(16,12)
		await _frames(3)
		var changed_logical: bool = window.content_scale_size != original_logical
		var retired: bool = not _status().attached or _status().lease != lease_before
		window.content_scale_size = original_logical
		await _frames(4)
		# Explicit B rearm after returning to the supported projection, as
		# permitted by the opt-in policy for an unsafe attachment failure.
		app._set_debug_retained_backing(false)
		await _frames(2)
		app._set_debug_retained_backing(true)
		issue = await _ready("C")
		if not issue.is_empty():
			return issue
		await _frames(3)
		if not changed_logical or not retired or not host._production_coverage("communications").valid:
			return "Logical projection fallback/restoration rejected"
		stage = "status row navigation and BACK"
		await host.get_tree().process_frame
		var comms: Control = app._communications
		var hf_row: Control = comms._rows["HF-01"]
		var row_point := hf_row.get_global_rect().get_center()
		host.set_process_input(false)
		host.get_viewport().gui_disable_input = false
		fixture._click(row_point,true)
		await RenderingServer.frame_post_draw
		await host.get_tree().process_frame
		fixture._click(row_point,false)
		host.get_viewport().gui_disable_input = true
		host.set_process_input(true)
		app.station_session.set_config_paused(true)
		await _frames(3)
		if app.page != "hf_link" or _status().attached or host.get_window().canvas_cull_mask != root_mask:
			return "Actual status-row navigation retained wrong owner"
		app._navigate_parent()
		app.station_session.set_config_paused(true)
		issue = await _ready("C")
		if not issue.is_empty():
			return issue
		await _frames(3)
		if app.page != "communications" or not host._production_coverage("communications").valid:
			return "BACK failed to restore COMMS and bank coverage"
		stage = "unsafe composition fallback"
		# Unsafe topology is intentionally introduced outside timing.
		var earlier := ColorRect.new()
		earlier.color = Color.TRANSPARENT
		app.shell.add_child(earlier)
		app.shell.move_child(earlier,0)
		await _frames(2)
		if _status().attached or host.get_window().canvas_cull_mask != root_mask:
			return "Unsafe earlier painter did not restore native masks"
		earlier.free()
		app._set_debug_retained_backing(false)
		await _frames(2)
		app._set_debug_retained_backing(true)
		issue = await _ready("C")
		if not issue.is_empty():
			return issue
		app._set_debug_retained_backing(false)
		await _frames(3)
		var restored: Image = host._backing_read_root()
		receipts.append({"mode":"lifecycle","switches":true,"unsafe_fallback":true,"recovered":true,"native_restored":not _status().attached and host.get_window().canvas_cull_mask == root_mask,"coverage":host._production_coverage("communications"),"image_present":restored != null,"palette_delta":palette_delta,"palette_restored":app.preferences.palette == "amber","projection_restored":changed_logical and retired,"status_row_back":true})
	release()
	return ""

func run() -> String:
	for spec in plan():
		print("P3 starting timed block: ",spec)
		var issue := await sample(spec)
		if not issue.is_empty():
			return issue
	for mode in ["A","C"]:
		print("P3 starting parity: ",mode)
		var issue := await parity(mode)
		if not issue.is_empty():
			return issue
	for mode in ["A","C"]:
		print("P3 starting lifecycle: ",mode)
		var issue := await lifecycle(mode)
		if not issue.is_empty():
			return issue
	stage = "complete"
	return ""

# Diagnostic-only policy factorial; no global P toggles or game policy mutations.
func run_bank_policy() -> String:
	for spec in bank_policy_plan():
		host.set_bank_policy_treatment(spec.banks)
		print("COMMS bank policy timed block: ",spec)
		var issue := await sample(spec)
		if not issue.is_empty():
			return issue
		host.rows[-1]["treatment"] = spec.treatment
		host.rows[-1]["comms_banks_requested"] = spec.banks
	var baked_references: Dictionary = {}
	for banks in [true,false]:
		host.set_bank_policy_treatment(banks)
		for mode in ["A","C"]:
			var treatment := ("A" if banks else "B") if mode == "A" else ("C" if banks else "D")
			print("COMMS bank policy parity and entry: ",treatment)
			# Native reference within each bank state, then actual retained path.
			var issue := await parity(mode)
			if not issue.is_empty():
				return issue
			receipts[-1]["treatment"] = treatment
			receipts[-1]["comms_banks_requested"] = banks
			issue = await lifecycle(mode,false)
			if not issue.is_empty():
				return issue
			for i in range(navigation.size()-2,navigation.size()):
				navigation[i]["treatment"] = treatment
				navigation[i]["comms_banks_requested"] = banks
			if mode == "A" and banks:
				baked_references = _references.duplicate()
	# Cross-bank native references also compare the actual source artwork.
	# Keep the established 1/255 whole-frame screen; not bank recertification.
	stage = "cross-bank native parity"
	var cross := {}
	var rejected := false
	for key in ["pose1","pose2","selection_first","selection_settled","command_first","command_settled","entry0","entry1"]:
		var reference: Image = baked_references.get(key)
		var current: Image = _references.get(key)
		var delta: int = host._backing_delta(reference,current) if current != null else 256
		cross[key] = {"max_delta":delta}
		if delta > 1:
			rejected = true
			cross[key]["failure"] = host._backing_pixel_failure(reference,current)
	var same_state: bool = baked_references.get("state") == _references.get("state")
	host.environment["bank_cross_parity"] = {"reference":"A","comparison":"B","images":cross,"state_equal":same_state}
	if rejected or not same_state:
		return "Cross-bank native image/state parity rejected"
	stage = "complete"
	return ""
