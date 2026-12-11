extends SceneTree
const Sweep = preload("res://simulation/communications/leo_strip_projection.gd")
const Catalogue = preload("res://simulation/communications/orbital_catalogue.gd")
const Geometry = preload("res://simulation/communications/orbital_geometry.gd")
var failures := 0

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)

func _initialize() -> void:
	var east: Array[Dictionary] = [{"start": 1000, "end": 1480, "direction": 1}]
	var west: Array[Dictionary] = [{"start": 1000, "end": 1480, "direction": -1}]
	check(Sweep.windows_for(east, 864.0) == [[1000, 1480]], "Meridian timing exact")
	check(Sweep.windows_for(east, 384.0) == [[760, 1240]], "West gateway begins before eastbound local AOS")
	check(Sweep.windows_for(east, 1344.0) == [[1240, 1720]], "East gateway continues past LOS")
	check(Sweep.windows_for(west, 384.0) == [[1240, 1720]], "Westbound direction reverses timing")
	check(Sweep.windows_for(west, 1344.0) == [[760, 1240]], "Westbound leading site")
	check(is_equal_approx(Sweep.center_at(east[0], 1000.0), 384.0), "Leading edge at Meridian AOS")
	check(is_equal_approx(Sweep.center_at(east[0], 1480.0), 1344.0), "Trailing edge at Meridian LOS")
	var seam: Array[Dictionary] = [{"start": 50, "end": 530, "direction": 1}]
	check(Sweep.windows_for(seam, 384.0) == [[Geometry.CYCLE_SECONDS - 190, Geometry.CYCLE_SECONDS + 290]], "Cycle seam preserved")
	var overlapping: Array[Dictionary] = [{"start": 1000, "end": 1480, "direction": 1}, {"start": 1485, "end": 1965, "direction": -1}]
	check(Sweep.windows_for(overlapping, 1344.0) == [[1240, 1725]], "Overlapping projections merged")
	var catalogue := Catalogue.new(true)
	var pass_count := 0
	var east_count := 0
	var west_count := 0
	var site_windows := 0
	var shortest := Geometry.CYCLE_SECONDS
	var longest := 0
	for id in catalogue.ids():
		var passes := Sweep.passes(catalogue, id)
		if catalogue.protocol_id(id).begins_with("HEO-"):
			check(passes.is_empty(), "HEO exempt")
			continue
		check(Sweep.windows_for(passes, Sweep.MERIDIAN_X) == catalogue.local_cycle_windows(id), "Exact native windows: " + id)
		for p in passes:
			pass_count += 1
			if p.direction == 1:
				east_count += 1
			else:
				west_count += 1
			shortest = mini(shortest, p.end - p.start)
			longest = maxi(longest, p.end - p.start)
		for x in [0.0, 159.9, 349.8, 551.7, 864.0, 1440.0, 2160.0, 2880.0]:
			var windows := Sweep.windows_for(passes, x)
			site_windows += windows.size()
			check(Catalogue.valid_windows(windows), "Canonical projected windows: " + id)
			for window in windows:
				var aos: int = int(window[0]) - Catalogue.Baseline.SCENARIO_PHASE_OFFSET
				var los: int = int(window[1]) - Catalogue.Baseline.SCENARIO_PHASE_OFFSET
				var at_aos := Catalogue.contact_at(windows, aos, Catalogue.Baseline.SCENARIO_PHASE_OFFSET)
				var at_los := Catalogue.contact_at(windows, los, Catalogue.Baseline.SCENARIO_PHASE_OFFSET)
				check(at_aos.visible and at_aos.seconds_remaining == los - aos and not at_los.visible, "Projected half-open window")
	check(pass_count > 0 and east_count > 0 and west_count > 0, "Both directions represented")
	print("LEO strip study: %d passes (%d east / %d west), %d–%d s local duration, %d projected windows across eight sample positions" % [pass_count, east_count, west_count, shortest, longest, site_windows])
	print("LEO strip smoke: %d failure(s)" % failures)
	quit(0 if failures == 0 else 1)
