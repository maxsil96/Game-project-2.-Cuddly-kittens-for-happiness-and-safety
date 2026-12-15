extends SceneTree
const Sweep = preload("res://simulation/communications/leo_strip_projection.gd")
const Catalogue = preload("res://simulation/communications/orbital_catalogue.gd")
const Infrastructure = preload("res://simulation/communications/external_infrastructure.gd")
const Contacts = preload("res://simulation/communications/satellite_contacts.gd")
const Router = preload("res://simulation/communications/network_router.gd")
const Geometry = preload("res://simulation/communications/orbital_geometry.gd")
var failures := 0

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)

func _initialize() -> void:
	var east: Array[Dictionary] = [{"start": 1000, "end": 1480, "direction": 1}]
	var west: Array[Dictionary] = [{"start": 1000, "end": 1480, "direction": -1}]
	check(Sweep.windows_for(east, 1344.0) == [[1000, 1480]], "Meridian timing exact")
	check(Sweep.windows_for(east, 864.0) == [[760, 1240]], "West gateway begins before eastbound local AOS")
	check(Sweep.windows_for(east, 1824.0) == [[1240, 1720]], "East gateway continues past LOS")
	check(Sweep.windows_for(west, 864.0) == [[1240, 1720]], "Westbound direction reverses timing")
	check(Sweep.windows_for(west, 1824.0) == [[760, 1240]], "Westbound leading site")
	check(is_equal_approx(Sweep.center_at(east[0], 1000.0), 864.0), "Leading edge at Meridian AOS")
	check(is_equal_approx(Sweep.center_at(east[0], 1480.0), 1824.0), "Trailing edge at Meridian LOS")
	var seam: Array[Dictionary] = [{"start": 50, "end": 530, "direction": 1}]
	check(Sweep.windows_for(seam, 864.0) == [[Geometry.CYCLE_SECONDS - 190, Geometry.CYCLE_SECONDS + 290]], "Cycle seam preserved")
	var overlapping: Array[Dictionary] = [{"start": 1000, "end": 1480, "direction": 1}, {"start": 1485, "end": 1965, "direction": -1}]
	check(Sweep.windows_for(overlapping, 1824.0) == [[1240, 1725]], "Overlapping projections merged")

	# Exact continuous display geometry from the same model: pre-AOS,
	# AOS/LOS and post-LOS, both directions, and a cycle seam.
	var offset: int = Catalogue.Baseline.SCENARIO_PHASE_OFFSET
	var before := Sweep.active_spans(east,880-offset)
	var after := Sweep.active_spans(east,1600-offset)
	check(before.size() == 1 and is_equal_approx(before[0].right,1104.0), "Eastbound strip before local AOS")
	check(after.size() == 1 and is_equal_approx(after[0].left,1584.0), "Eastbound strip past local LOS")
	var strip_aos := Sweep.active_spans(east,1000-offset)
	var strip_los := Sweep.active_spans(east,1480-offset)
	check(strip_aos.size() == 1 and is_equal_approx(strip_aos[0].right,Sweep.MERIDIAN_X), "Strip leading edge at local AOS")
	check(strip_los.size() == 1 and is_equal_approx(strip_los[0].left,Sweep.MERIDIAN_X), "Strip trailing edge at local LOS")
	var west_before := Sweep.active_spans(west,880-offset)
	check(west_before.size() == 1 and west_before[0].direction == -1 and is_equal_approx(west_before[0].left,1584.0), "Westbound strip reverses direction")
	var extension_west := Sweep.active_spans(east,500-offset)
	var extension_east := Sweep.active_spans(east,2700-offset)
	check(extension_west.size()==1 and is_equal_approx(extension_west[0].right,344.0), "V09 west extension retains true footprint")
	check(extension_east.size()==1 and is_equal_approx(extension_east[0].left,3784.0), "V09 east extension retains true footprint")
	check(Sweep.active_spans(east,328-offset).is_empty() and Sweep.active_spans(east,2728-offset).is_empty(), "V09 outer bounds exclude nonintersecting strips")
	check(Sweep.windows_for(east,0.0)==[[328,808]] and Sweep.windows_for(east,3840.0)==[[2248,2728]], "Both V09 extremes receive valid contact windows")
	check(Sweep.windows_for(east,1344.0)==[[1000,1480]], "Meridian canonical contact interval preserved")
	var seam_span := Sweep.active_spans(seam,-offset)
	check(seam_span.size() == 1 and is_equal_approx(seam_span[0].right,1244.0) and seam_span == Sweep.active_spans(seam,Geometry.CYCLE_SECONDS-offset), "Strip repeats across cycle seam")
	var narrow := Sweep.active_spans(east,1000-offset,1.0)
	check(narrow.size() > 1, "Narrow authored width considers all intersecting cycle copies")
	check(Sweep.active_spans(overlapping,1500-offset).size() == 2, "Overlapping passes retain both footprints")
	for direction_passes in [east,west]:
		var typed_passes: Array[Dictionary] = []
		typed_passes.assign(direction_passes)
		for x in [864.0,1344.0,1824.0]:
			var window: Array = Sweep.windows_for(typed_passes,x)[0]
			for phase in [int(window[0])-1,int(window[0])+1,int(window[1])-1,int(window[1])+1]:
				var covered := false
				for span in Sweep.active_spans(typed_passes,phase-offset):
					covered = covered or (x > span.left and x < span.right)
				check(covered == Catalogue.contact_at([window],phase-offset,offset).visible, "Footprint agrees with site prediction away from rounded boundary")
	var catalogue := Catalogue.new(true)
	var pass_count := 0
	var east_count := 0
	var west_count := 0
	var site_windows := 0
	var excluded := 0
	var shortest := Geometry.CYCLE_SECONDS
	var longest := 0
	for id in catalogue.ids():
		var passes := Sweep.passes(catalogue, id)
		if catalogue.protocol_id(id).begins_with("HEO-"):
			check(passes.is_empty(), "HEO exempt")
			continue
		var retained: Array = []
		for window in catalogue.local_cycle_windows(id):
			if window[1] - window[0] >= Sweep.MIN_SWEEP_SECONDS:
				retained.append(window)
			else:
				excluded += 1
		check(Sweep.windows_for(passes, Sweep.MERIDIAN_X) == retained, "Exact retained native windows: " + id)
		for p in passes:
			pass_count += 1
			if p.direction == 1:
				east_count += 1
			else:
				west_count += 1
			shortest = mini(shortest, p.end - p.start)
			longest = maxi(longest, p.end - p.start)
		for x in [0.0, 159.9, 829.8, 1031.7, 1344.0, 1920.0, 3360.0, 3840.0]:
			var windows := Sweep.windows_for(passes, x)
			site_windows += windows.size()
			check(Catalogue.valid_windows(windows), "Canonical projected windows: " + id)
			for window in windows:
				var aos: int = int(window[0]) - Catalogue.Baseline.SCENARIO_PHASE_OFFSET
				var los: int = int(window[1]) - Catalogue.Baseline.SCENARIO_PHASE_OFFSET
				var at_aos := Catalogue.contact_at(windows, aos, Catalogue.Baseline.SCENARIO_PHASE_OFFSET)
				var at_los := Catalogue.contact_at(windows, los, Catalogue.Baseline.SCENARIO_PHASE_OFFSET)
				check(at_aos.visible and at_aos.seconds_remaining == los - aos and not at_los.visible, "Projected half-open window")
	check(pass_count == 798 and excluded == 20 and east_count > 0 and west_count > 0 and shortest >= 60, "Calibrated baseline sweep counts")
	print("LEO strip study: %d passes (%d east / %d west), %d–%d s local duration, %d projected windows across eight sample positions" % [pass_count, east_count, west_count, shortest, longest, site_windows])
	_test_authored_edges(catalogue)
	_test_repository_sites(catalogue)
	print("LEO strip smoke: %d failure(s)" % failures)
	quit(0 if failures == 0 else 1)


func _test_authored_edges(catalogue: Catalogue) -> void:
	var visible := {"kind": "GATEWAY", "designation": "Western gateway", "anchor": [120, 520],
		"hf": true, "vhf": true, "dishes": 1, "forward": true}
	var hidden := visible.duplicate(true)
	hidden.anchor = [3750, 150]
	var plain := visible.duplicate(true)
	plain.dishes = 0
	var actual_nodes := {"GTE-01": visible.duplicate(true), "MIL-01": hidden, "RLY-01": plain.duplicate(true)}
	for id in actual_nodes:
		actual_nodes[id]["online"] = true
	var manifest := {"coverage_width": 960, "actual": {"nodes": actual_nodes, "edges": {}, "local_links": {}, "posts": {}},
		"initial_known": {"nodes": {"GTE-01": visible, "RLY-01": plain}, "edges": {}, "local_links": {}}}
	var world := Infrastructure.new(catalogue, null, manifest)
	var router := Router.new(world)
	var directory := world.directory()
	var known := world.known_directory(Catalogue.new())
	var count := 0
	for id in directory.edges:
		if id.begins_with("SAT:"):
			count += 1
			check(not id.begins_with("SAT:HEO") and not id.ends_with(":RLY-01"), "No HEO or dishless compatibility")
	check(count == 40, "All ordinary LEOs compatible with two equipped sites")
	var id := "SAT:LEO-001:GTE-01"
	check(known.edges.has(id) and not known.edges.has("SAT:LEO-001:MIL-01"), "Known directory excludes hidden orbital link")
	var edge: Dictionary = known.edges[id]
	check(edge == directory.edges[id], "Known and actual compatible definitions agree")
	var canonical_passes := Sweep.passes(catalogue,"orbital-001")
	check(edge.projected_windows==Sweep.windows_for(canonical_passes,120.0),"Actual western extension gateway uses canonical contact windows")
	check(directory.edges["SAT:LEO-001:MIL-01"].projected_windows==Sweep.windows_for(canonical_passes,3750.0),"Hidden eastern extension gateway participates without leaking into known directory")
	var windows: Array = edge.projected_windows
	var aos := int(windows[0][0]) - Catalogue.Baseline.SCENARIO_PHASE_OFFSET
	var los := int(windows[0][1]) - Catalogue.Baseline.SCENARIO_PHASE_OFFSET
	check(world.edge_available(id, aos) and not world.edge_available(id, los), "Actual projected half-open contact")
	check(Infrastructure.remaining_for(edge, Catalogue.new(), aos) == los - aos, "Known projected remaining matches actual geometry")
	check(world.configured_edge_state(id) == "ABSENT", "Coverage is not established configuration")
	check(world.set_dishes("GTE-01", 0) and not world.edge_available(id, aos), "Actual dish fault gates exchange")
	check(Infrastructure.remaining_for(edge, Catalogue.new(), aos) == los - aos, "Hidden dish fault does not change known prediction")
	check(world.set_dishes("GTE-01", 1) and world.edge_available(id, aos), "Restore functioning dish")
	var contacts := Contacts.new(world, Catalogue.new())
	check(contacts.catalogue_record("LEO-001", aos).sites == ["GTE-01"], "Satellite catalogue reports only known authored compatibility")
	check(contacts.catalogue_record("HEO-001", aos).sites.is_empty(), "No ordinary HEO ground sites")
	var reduced := Catalogue.new(false, ["orbital-002"])
	router.replace_known_catalogue(reduced, aos)
	check(not router.readings().edges.has(id), "Withdrawing known orbit removes projected edge")
	router.replace_known_catalogue(Catalogue.new(), aos)
	check(router.readings().edges.has(id), "Reintroducing orbit regenerates stable edge")
	check(not router.readings().edges[id].has("projected_windows"), "Full UI reading excludes schedule array")

	# Readings expose compact active geometry, not pass lists or hidden
	# equipment. Same timestamp is detached and catalogue changes clear it.
	var pass_record: Dictionary = Sweep.passes(catalogue,"orbital-001")[0]
	var sweep_now: int = int(pass_record.start) - Catalogue.Baseline.SCENARIO_PHASE_OFFSET
	var no_links: Array[Dictionary] = []
	router.refresh_local(sweep_now,no_links)
	var projected: Dictionary = router.map_readings().leo_coverage
	check(projected.has("LEO-001") and not projected.has("HEO-001"), "Known LEO coverage projection only")
	check(projected == router.readings().leo_coverage, "Full and compact projections agree")
	var expected := Sweep.active_spans(Sweep.passes(catalogue,"orbital-001"),sweep_now)
	check(projected.get("LEO-001",[]) == expected, "Published strip uses canonical pass model")
	projected["LEO-001"].clear()
	check(router.map_readings().leo_coverage.get("LEO-001",[]) == expected, "Coverage publication is detached")
	world.set_dishes("GTE-01",0)
	check(router.map_readings().leo_coverage.get("LEO-001",[]) == expected, "Actual remote fault cannot change known footprint")
	world.set_dishes("GTE-01",1)
	router.replace_known_catalogue(reduced,sweep_now)
	check(not router.map_readings().leo_coverage.has("LEO-001"), "Withdrawn known satellite loses footprint immediately")
	router.replace_known_catalogue(Catalogue.new(),sweep_now)
	check(router.readings().leo_coverage.get("LEO-001",[]) == expected, "Reintroduced known satellite restores prediction")

# A repository is an ordinary forwarding facility, not a bespoke satellite
# class. Only installed dishes create ordinary orbital compatibility.
func _test_repository_sites(catalogue: Catalogue) -> void:
	var equipped := {"kind":"REPOSITORY","designation":"Test repository","anchor":[3800,500],
		"hf":true,"vhf":true,"dishes":2,"forward":true}
	var terrestrial := equipped.duplicate(true)
	terrestrial.anchor = [100,550]
	terrestrial.dishes = 0
	var actual_nodes := {"DAT-01":equipped.duplicate(true),"DAT-02":terrestrial.duplicate(true)}
	for id in actual_nodes:
		actual_nodes[id]["online"] = true
	var manifest := {"schema_version":2,"coverage_width":960,
		"actual":{"nodes":actual_nodes,"edges":{},"local_links":{},"posts":{}},
		"initial_known":{"nodes":{"DAT-01":equipped,"DAT-02":terrestrial},"edges":{},"local_links":{}}}
	var world := Infrastructure.new(catalogue,null,manifest)
	var directory := world.directory()
	check(directory.nodes["DAT-01"].kind=="REPOSITORY" and directory.nodes["DAT-01"].forward,"Repository directory preserves category and forwarding")
	check(directory.nodes["DAT-02"].dishes==0 and directory.nodes["DAT-02"].forward,"Dishless repository remains a forwarding site")
	var count := 0
	for id in directory.edges:
		if id.begins_with("SAT:") and id.ends_with(":DAT-01"):
			count += 1
			check(id.begins_with("SAT:LEO-"),"Equipped repository has ordinary LEO compatibility")
		check(not (id.begins_with("SAT:") and id.ends_with(":DAT-02")),"Dishless repository has no orbital edges")
	check(count==20,"Repository with installed dishes has all ordinary LEO edges")
	var windows: Array = directory.edges["SAT:LEO-001:DAT-01"].projected_windows
	var aos := int(windows[0][0])-Catalogue.Baseline.SCENARIO_PHASE_OFFSET
	check(world.edge_available("SAT:LEO-001:DAT-01",aos),"Repository uses actual projected contact window")
	check(world.set_dishes("DAT-01",0) and not world.edge_available("SAT:LEO-001:DAT-01",aos),"Actual dish loss gates repository orbital delivery")
	var discover := {"target":"DAT-01","kind":"DISCOVER","content":"","size":0,"offset":0}
	var reply := world.remote_service_reply(discover,259200)
	check(reply.get("data",{}).get("services",[])==["STATUS"],"Uncommissioned repository category does not fabricate content or service discovery")
