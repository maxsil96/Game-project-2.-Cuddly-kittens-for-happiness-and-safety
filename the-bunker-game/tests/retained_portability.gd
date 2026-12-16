extends RefCounted
## P5 portability. Existing P3/P4 actual production samples and parity
## routines, one representative active context per instrument. No new painter.
const Comms = preload("res://tests/comms_backing_production.gd")
const Electrical = preload("res://tests/electrical_backing_production.gd")
const Helper = preload("res://ui/instrumentation/retained_backing.gd")
const ORDER := ["A","C","C","A"]
var host
var app
var comms: Comms
var electrical: Electrical
var stage := "not started"
var receipts: Array[Dictionary] = []
var navigation: Array[Dictionary] = []

func _init(owner) -> void:
	host = owner
	app = owner.app
	comms = Comms.new(owner)
	electrical = Electrical.new(owner)

static func plan() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for i in range(ORDER.size()):
		var contexts := ["communications","electrical"]
		if i >= 2:
			contexts.reverse()
		for page in contexts:
			result.append({"page":page,"mode":ORDER[i],"workload":"traffic1" if page == "communications" else "fault5","repeat":1 if i < 2 else 2,"rate":1 if page == "communications" else 5})
	return result

func release() -> void:
	comms.release()
	electrical.release()

func _wait_geometry(window: Window, full: bool, extent: Vector2i) -> bool:
	var start := Time.get_ticks_usec()
	while Time.get_ticks_usec()-start < 5000000:
		await host.get_tree().process_frame
		await RenderingServer.frame_post_draw
		var fullscreen := window.mode in [Window.MODE_FULLSCREEN,Window.MODE_EXCLUSIVE_FULLSCREEN]
		if full and fullscreen and window.size == extent:
			return true
		if not full and window.mode == Window.MODE_WINDOWED and window.size != extent and window.size.x > 1 and window.size.y > 1:
			return true
	return false

# Supplemental native-only control; use the identical frozen Electrical
# fixture and OS round trip, without ever requesting a retained backing.
func _native_resize_control() -> Dictionary:
	stage = "P5 native-only physical window control"
	var issue := await electrical._prepare({"mode":"A","workload":"healthy1","repeat":1,"rate":1})
	if not issue.is_empty():
		return {"error":issue}
	var window: Window = host.get_window()
	var extent := window.size
	var original_mode := window.mode
	var original_mask := window.canvas_cull_mask
	var state: Dictionary = app.station_session.state.export_state()
	var view: Control = app._electrical_overview
	electrical._pose(view,0.25,0.0)
	await electrical._frames(3)
	var before: Image = host._backing_read_root()
	await host.get_tree().process_frame
	window.mode = Window.MODE_WINDOWED
	await electrical._frames(3)
	window.size = Vector2i(maxi(640,extent.x-160),maxi(400,extent.y-90))
	var changed := await _wait_geometry(window,false,extent)
	var windowed := window.size
	var middle: Image
	if changed:
		await electrical._frames(4)
		windowed = window.size
		electrical._pose(view,0.25,0.0)
		await electrical._frames(3)
		middle = host._backing_read_root()
	window.mode = original_mode
	var restored := await _wait_geometry(window,true,extent)
	var after: Image
	if restored:
		await electrical._frames(4)
		electrical._pose(view,0.25,0.0)
		await electrical._frames(3)
		after = host._backing_read_root()
	var coverage: Dictionary = host._production_coverage("electrical")
	var native_only: bool = not electrical._status().attached and not electrical._status().requested and window.canvas_cull_mask == original_mask and not window.has_meta(Helper.OWNER_META)
	var state_equal: bool = app.station_session.state.export_state() == state
	var delta: int = host._backing_delta(before,after)
	var receipt := {"mode":"native_resize_control","original":str(extent),"windowed":str(windowed),"restored":str(window.size),"native_delta":delta,"native_only":native_only,"state_equal":state_equal,"coverage":coverage,"details":host._backing_pixel_failure(before,after)}
	receipts.append(receipt)
	if not changed or not restored or not native_only or not state_equal or not coverage.valid or before == null or middle == null or after == null:
		return {"error":"P5 native-only resize control failed: "+str(receipt)}
	issue = electrical._problem()
	if not issue.is_empty():
		return {"error":issue}
	return {"error":"","before":before,"middle":middle,"after":after,"windowed":str(windowed),"state":state}

# Only repeat the unresolved resize gate; all existing full-run gates remain
# unchanged. To attribute drift to native resizing, demand exact endpoint
# parity against the native-only round trip, including the windowed frame.
func run_resize_only() -> String:
	var control := await _native_resize_control()
	if not str(control.error).is_empty():
		return str(control.error)
	var issue := await physical_resize(control)
	if issue.is_empty():
		stage = "complete"
	return issue

# Change the actual OS window mode and physical extent, not the logical
# stretch override. Compare unsupported-window native output and recovered
# fullscreen output, with original clip hierarchy and real flow still drawn.
func physical_resize(control: Dictionary = {}) -> String:
	stage = "P5 physical window transition"
	var issue := await electrical._prepare({"mode":"C","workload":"healthy1","repeat":1,"rate":1})
	if not issue.is_empty():
		return issue
	var window: Window = host.get_window()
	var extent := window.size
	var original_mode := window.mode
	var helper = app._retained_backing._helper
	var lease: int = electrical._status().lease
	var mask: int = helper._original_mask
	var state: Dictionary = app.station_session.state.export_state()
	var view: Control = app._electrical_overview
	electrical._pose(view,0.25,0.0)
	await electrical._frames(3)
	var before: Image = host._backing_read_root()
	if before == null:
		return "P5 fullscreen reference missing"
	var resize := {"original":str(extent),"windowed":"","restored":"","retired":false,"mask_restored":false,"unsupported_delta":256,"restored_delta":256,"native_delta":256,"reacquired":false,"state_equal":false,"memory_released":false}
	if not control.is_empty():
		resize["control_before_delta"] = host._backing_delta(control.before,before)
		resize["control_state_equal"] = state == control.state
		resize["control_windowed_delta"] = 256
		resize["control_after_delta"] = 256
		resize["control_extent_equal"] = false
	# Resize asynchronously on the actual desktop/display server; do not
	# trust the requested dimensions until the Window reports them.
	await host.get_tree().process_frame
	window.mode = Window.MODE_WINDOWED
	await electrical._frames(3)
	window.size = Vector2i(maxi(640,extent.x-160),maxi(400,extent.y-90))
	var changed := await _wait_geometry(window,false,extent)
	if changed:
		await electrical._frames(4)
		resize.windowed = str(window.size)
		var status := electrical._status()
		resize.retired = not status.attached and status.requested
		resize.mask_restored = window.canvas_cull_mask == mask and not window.has_meta(Helper.OWNER_META)
		electrical._pose(view,0.25,0.0)
		await electrical._frames(3)
		var fallback: Image = host._backing_read_root()
		app._set_debug_retained_backing(false)
		await electrical._frames(3)
		var native_window: Image = host._backing_read_root()
		resize.unsupported_delta = host._backing_delta(fallback,native_window)
		if not control.is_empty():
			resize.control_windowed_delta = host._backing_delta(control.middle,native_window)
			resize.control_extent_equal = resize.windowed == control.windowed
	# Always restore the owner's original mode, even after a failed check.
	app._set_debug_retained_backing(false)
	window.mode = original_mode
	var restored := await _wait_geometry(window,true,extent)
	if restored:
		await electrical._frames(4)
		resize.restored = str(window.size)
		electrical._pose(view,0.25,0.0)
		await electrical._frames(3)
		var native: Image = host._backing_read_root()
		var native_memory := electrical._memory()
		resize.native_delta = host._backing_delta(before,native)
		if not control.is_empty():
			resize.control_after_delta = host._backing_delta(control.after,native)
			resize["native_delta_details"] = host._backing_pixel_failure(before,native)
		app._set_debug_retained_backing(true)
		issue = await electrical._ready("C")
		if issue.is_empty():
			electrical._pose(view,0.25,0.0)
			await electrical._frames(3)
			resize.reacquired = electrical._status().lease != lease and electrical._status().replaying
			resize.restored_delta = host._backing_delta(native,host._backing_read_root())
		app._set_debug_retained_backing(false)
		await electrical._frames(4)
		resize.memory_released = electrical._memory() == native_memory and window.canvas_cull_mask == mask and not window.has_meta(Helper.OWNER_META)
		resize.state_equal = app.station_session.state.export_state() == state
	resize["mode"] = "physical_resize"
	resize["coverage"] = host._production_coverage("electrical")
	receipts.append(resize)
	var cross_resize_exact: bool = resize.native_delta == 0
	if not control.is_empty():
		# No numeric tolerance: require exact retained/native endpoint matches
		# against the independently native control, at the same actual sizes.
		cross_resize_exact = resize.control_state_equal and resize.control_extent_equal and resize.control_before_delta == 0 and resize.control_windowed_delta == 0 and resize.control_after_delta == 0
	if not changed or not restored or not resize.retired or not resize.mask_restored or not resize.reacquired or not resize.state_equal or not resize.memory_released or not resize.coverage.valid or resize.unsupported_delta != 0 or not cross_resize_exact or resize.restored_delta != 0:
		return "P5 physical resize rejected: "+str(resize)+" / "+issue
	return electrical._problem()

func run() -> String:
	for spec in plan():
		stage = "P5 sample "+str(spec)
		print(stage)
		var issue: String
		if spec.page == "communications":
			issue = await comms.sample(spec)
		else:
			issue = await electrical.sample(spec)
		if not issue.is_empty():
			return stage+": "+issue
	# The original sample routines verify counters and equal initial
	# states; check the combined order and actual matched exposure too.
	var specs := plan()
	if host.rows.size() != specs.size():
		return "P5 incomplete timed plan"
	for i in range(specs.size()):
		var row: Dictionary = host.rows[i]
		var spec: Dictionary = specs[i]
		if row.page != spec.page or row.workload != spec.workload or row.backing_mode != spec.mode or row.repeat != spec.repeat or row.rate != spec.rate or not row.physics_free_running:
			return "P5 timed plan mismatch"
		if not row.production_start.valid or not row.production_end.valid or (spec.mode == "C" and row.replay_frames <= 0):
			return "P5 timed coverage/replay rejected"
	# Reuse matched traffic input/command and Electrical motion/fault/maintenance
	# checks, rather than recertify every laptop-only palette and SAT case.
	for mode in ["A","C"]:
		stage = "P5 COMMS parity "+mode
		print(stage)
		var issue := await comms.parity(mode)
		if not issue.is_empty():
			return issue
		var receipt: Dictionary = comms.receipts[-1].duplicate(true)
		receipt["instrument"] = "communications"
		receipts.append(receipt)
		stage = "P5 Electrical parity "+mode
		print(stage)
		issue = await electrical.parity(mode)
		if not issue.is_empty():
			return issue
		receipt = electrical.receipts[-1].duplicate(true)
		receipt["instrument"] = "electrical"
		receipts.append(receipt)
	for mode in ["A","C"]:
		stage = "P5 Electrical lifecycle "+mode
		print(stage)
		var issue := await electrical.lifecycle(mode)
		if not issue.is_empty():
			return issue
	navigation.assign(electrical.navigation)
	stage = "P5 same-helper COMMS transfer"
	var issue := await electrical.transfer()
	if not issue.is_empty():
		return issue
	receipts.append(electrical.receipts[-1].duplicate(true))
	issue = await physical_resize()
	if not issue.is_empty():
		return issue
	# Previously accepted exact matches remain exact on the new target.
	for receipt in receipts:
		for key in receipt.get("deltas",{}):
			if receipt.deltas[key] != 0:
				return "P5 exact graphical comparison rejected: "+str(receipt)
		if receipt.get("mode") == "transfer" and receipt.delta != 0:
			return "P5 transfer exact comparison rejected"
	for entry in navigation:
		if entry.delta != 0:
			return "P5 entry exact comparison rejected"
	stage = "complete"
	return ""
