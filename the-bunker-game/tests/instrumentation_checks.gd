extends RefCounted
## Headless integration checks for the shared native instrumentation library.
const Typography = preload("res://ui/instrumentation/instrument_typography.gd")
const InstrumentButton = preload("res://ui/instrumentation/instrument_button.gd")
const CompactCap = preload("res://ui/instrumentation/compact_instrument_button.gd")
const Draw = preload("res://ui/instrumentation/instrument_draw.gd")
const Softkey = preload("res://ui/instrumentation/instrument_softkey.gd")
const Shell = preload("res://ui/mfd_shell.gd")
const ExecutionIndicator = preload("res://ui/instrumentation/execution_indicator.gd")
const ConsoleFascia = preload("res://ui/instrumentation/console_fascia.gd")
const TactileAlertBar = preload("res://ui/instrumentation/instrument_alert_bar.gd")
const TactileMaintenance = preload("res://ui/instrumentation/instrument_maintenance_toggle.gd")
const Workshop = preload("res://workshops/visual_workshop.tscn")
const P = preload("res://ui/palettes.gd")
const Resources = preload("res://ui/presentation_resources.gd")
const BakeProbe = preload("res://tests/shell_bake_probe.gd")
const BakeGenerator = preload("res://tests/shell_bake_generate.gd")
const BakeVerifier = preload("res://tests/shell_bake_verify.gd")
const BakedProfile = preload("res://ui/instrumentation/shell_baked_profile.gd")

static func run(tree: SceneTree, check: Callable) -> void:
	_check_bake_probe_math(check)
	_check_baked_profile(check)
	_check_sat_identity(check)
	_check_bake_diagnostic_tooling(check)
	# Native compact plans retain exact translated geometry and all state inks.
	for palette in P.IDS:
		for mode in [BaseButton.DRAW_NORMAL,BaseButton.DRAW_HOVER,BaseButton.DRAW_PRESSED,BaseButton.DRAW_DISABLED]:
			var local := Draw.compact_button_plan(Rect2(0,0,72,20),"ANTI-ICE",palette,P.technical_font(),9,mode,true,true,false)
			var moved := Draw.compact_button_plan(Rect2(80,24,72,20),"ANTI-ICE",palette,P.technical_font(),9,mode,true,true,false)
			check.call(local.inks == moved.inks and local.pixels == moved.pixels and is_equal_approx(float(moved.baseline)-float(local.baseline),24.0),"Bank plan retains the native compact cap style and baseline")
			for field in ["outer","recess","cap","label","lamp"]:
				var expected: Rect2 = local.layout[field]
				expected.position += Vector2(80,24)
				check.call(expected == moved.layout[field],"Bank geometry is the exact translated native cap "+field)
			check.call(Draw.compact_bank_disjoint([local,moved]) and not Draw.compact_bank_disjoint([local,local]),"Only disjoint caps can reorder lettering past geometry")
	# Prepared cap geometry preserves source order, native hairlines and
	# the mitered ring/butt-ended line coverage for width-one primitives.
	var source: Array = [["fill",Rect2(0,0,10,8),Color.RED],
		["outline",Rect2(0,0,10,8),Color.GREEN],
		["line",Vector2(2,2),Vector2(8,2),Color.BLUE],
		["hairline",Vector2(3,3),Vector2(7,3),Color.WHITE],
		["fill",Rect2(2,2,4,4),Color.BLACK]]
	var prepared := Draw.prepare_compact_geometry(source)
	check.call(prepared.size() == 3 and prepared[0][0] == "triangles" and prepared[1] == source[3] and prepared[2][0] == "triangles","Hairline remains an ordered native barrier")
	var vertices: PackedVector2Array = prepared[0][2]
	var indices: PackedInt32Array = prepared[0][1]
	var colors: PackedColorArray = prepared[0][3]
	var coverage := {}
	for index in range(0,indices.size(),3):
		var a := vertices[indices[index]]
		var b := vertices[indices[index+1]]
		var c := vertices[indices[index+2]]
		var ink := colors[indices[index]]
		coverage[ink] = float(coverage.get(ink,0.0))+absf((b-a).cross(c-a))*0.5
	check.call(is_equal_approx(float(coverage.get(Color.RED,0.0)),80.0) and is_equal_approx(float(coverage.get(Color.GREEN,0.0)),36.0) and is_equal_approx(float(coverage.get(Color.BLUE,0.0)),6.0),"Prepared rectangle, mitered outline and butt-ended line preserve expected area")
	var translucent := ["fill",Rect2(0,0,8,8),Color(1,1,1,0.5)]
	check.call(Draw.prepare_compact_geometry([translucent]) == [translucent],"Unsupported alpha falls back to native")
	# Skin source uses the exact native hairline borders rather than
	# silently replacing them with logical width-one outlines.
	for palette in P.IDS:
		var housing_source := Draw.display_housing_source(Rect2(10,20,64,18),palette)
		var housing_prepared := Draw.prepare_compact_geometry(housing_source)
		check.call(housing_source.size() == 6 and housing_prepared.size() == 4 and housing_prepared[0][0] == "triangles" and housing_prepared.slice(1) == housing_source.slice(3),"Housing preserves the ordered shadow/lip hairlines after its prepared face")
		var lens_plans: Array = []
		for index in range(10):
			lens_plans.append(Draw.compact_annunciator_plan(Draw.compact_matrix_cell(index),"TEST",palette,"alert_caution" if index == 1 or index == 2 else "",9,index == 2,index >= 5))
		var phases := Draw.compact_annunciator_phases(lens_plans)
		check.call(phases.size() == 4 and phases[0].size() == 10 and phases[1].size() == 10 and phases[2].size() == 20 and phases[3].size() == 10,"Disjoint matrix groups matching stages without dropping lenses")
		for index in range(10):
			var lens_source: Array = lens_plans[index].source
			check.call([phases[0][index],phases[1][index],phases[2][index*2],phases[2][index*2+1],phases[3][index]] == lens_source and lens_source[1][0] == "hairline_outline","Prepared phases preserve per-lens painter order and native border")
		check.call(Draw.compact_annunciator_phases([lens_plans[0],lens_plans[0]]).is_empty(),"Overlapping cells reject stage reordering")
	# Panel grouping uses the same authored source, never drops paint, and
	# refuses overlap. Physical hairlines remain a suffix / native strip.
	for palette in P.IDS:
		var caps: Array = []
		for i in range(3):
			caps.append(Draw.compact_button_plan(Rect2(i*80,0,72,20),"ANTI-ICE",palette,P.technical_font(),9,BaseButton.DRAW_NORMAL,true,true,false))
		var cap_phases := Draw.panel_cap_phases(caps)
		check.call(cap_phases.size() == 2 and cap_phases[0].size() == 36 and cap_phases[1].size() == 3,"Panel cap phases retain all opaque commands and native lamp suffixes")
		if cap_phases.size() == 2:
			for i in range(3):
				check.call(cap_phases[0].slice(i*12,i*12+12)+[cap_phases[1][i]] == Draw.compact_geometry_source(caps[i]),"Panel cap phases preserve per-cap order")
		check.call(Draw.panel_cap_phases([caps[0],caps[0]]).is_empty(),"Overlapping panel caps reject reordering")
		var plates: Array = []
		for i in range(3):
			plates.append(Draw.faceplate_plan(Rect2(i*240,45,230,34),false,"SAT-01","READY","TRACK",palette,"accent",Color.WHITE,i==1,BaseButton.DRAW_NORMAL))
		var plate_phases := Draw.faceplate_bank_phases(plates)
		check.call(plate_phases.size() == 4 and plate_phases[0].size() == 3 and plate_phases[1].size() == 3 and plate_phases[2].size() == 4 and plate_phases[3].size() == 3,"Faceplate stages preserve frames, wells, selection and native outlines")
		for i in range(3):
			var local := Draw.faceplate_plan(Rect2(0,0,230,34),false,"SAT-01","READY","TRACK",palette,"accent",Color.WHITE,i==1,BaseButton.DRAW_NORMAL)
			for field in ["identity","state","state_text","state_marker","context","status_face","selection"]:
				var translated: Rect2 = local.layout[field]
				translated.position += Vector2(i*240,45)
				check.call(translated == plates[i].layout[field],"Faceplate translation retains authored field "+field)
		check.call(Draw.faceplate_bank_phases([plates[0],plates[0]]).is_empty(),"Overlapping faceplates reject reordering")
	# Disjoint housing bank uses exactly the same per-window opaque and
	# native hairline source, rejects overlapping windows.
	for palette in P.IDS:
		var windows := [{"rect":Rect2(10,20,64,18),"palette":palette},{"rect":Rect2(90,20,40,30),"palette":palette}]
		var phases := Draw.display_housing_phases(windows)
		check.call(phases.size() == 2 and phases[0].size() == 6 and phases[1].size() == 6,"Housing bank preserves six commands per window")
		if phases.size() == 2:
			for i in range(windows.size()):
				check.call(phases[0].slice(i*3,i*3+3)+phases[1].slice(i*3,i*3+3) == Draw.display_housing_source(windows[i].rect,palette),"Housing phases preserve native source order")
		check.call(Draw.display_housing_phases([windows[0],windows[0]]).is_empty(),"Overlapping display housings reject grouping")
	# Native punctuation may sample one fully opaque white texel of the
	# unchanged digit mask, but must not use a ghost or halo texel.
	for metric in [Vector3i(3,5,1),Vector3i(6,10,1),Vector3i(8,14,2)]:
		var mask := Typography.compact_digit_bitmap(metric)
		var solid := Typography.compact_solid_region(metric)
		check.call(solid.size == Vector2i.ONE and mask.get_pixelv(solid.position) == Color.WHITE,"Atlas punctuation samples exact constant white")
	var pool := Resources.new()
	var pool_metric := Vector3i(6,10,1)
	var first := pool.compact_digit_atlas(pool_metric,Typography.compact_digit_bitmap)
	var second := pool.compact_digit_atlas(pool_metric,Typography.compact_digit_bitmap)
	var other := pool.compact_digit_atlas(Vector3i(7,10,1),Typography.compact_digit_bitmap)
	check.call(first == second and first != other and pool.comms_digit_atlases.size() == 2,"Immutable pool reuses identical metrics only")
	var isolated := Resources.new()
	check.call(isolated.compact_digit_atlas(pool_metric,Typography.compact_digit_bitmap) != first,"Independent resource owners do not share mutable global state")
	var atlas_face_a := Control.new()
	var atlas_face_b := Control.new()
	atlas_face_a.set_meta("_instrument_digit_pool",pool)
	atlas_face_b.set_meta("_instrument_digit_pool",pool)
	check.call(Typography._compact_atlas(atlas_face_a,pool_metric) == first and Typography._compact_atlas(atlas_face_b,pool_metric) == first,"Distinct surfaces retain same shared metric texture")
	atlas_face_b.remove_meta("_instrument_digit_atlases")
	atlas_face_b.remove_meta("_instrument_digit_pool")
	check.call(Typography._compact_atlas(atlas_face_b,pool_metric) != first,"Unpooled surface keeps independent native atlas")
	atlas_face_a.free()
	atlas_face_b.free()
	# Actual completion must not round up to a fully lit track.
	for count in [6,8,24]:
		check.call(Draw.progress_segment_count(-1.0,count) == -1 and Draw.progress_segment_count(0.0,count) == 0,"Unknown progress and known zero remain distinct")
		check.call(Draw.progress_segment_count(0.5,count) == count/2.0 and Draw.progress_segment_count(0.999999,count) == count-1 and Draw.progress_segment_count(1.0,count) == count,"Segmented progress never rounds incomplete work up to completion")
		var track := Rect2(4,7,32 if count==6 else (45 if count==8 else 192),5 if count==8 else 4)
		var previous_end := track.position.x
		for index in range(count):
			var segment := Draw.progress_segment_rect(track,index,count)
			check.call(track.grow(-1.0).encloses(segment) and segment.has_area() and segment.position.x >= previous_end+1.0,"Compact progress segments fit the common inset with clear gaps")
			previous_end = segment.end.x
	for rack in [false,true]:
		var extent := Vector2(84,43) if rack else Vector2(230,34)
		var plate := Draw.faceplate_layout(extent,rack)
		for field in ["identity","state","context","status_face","selection"]:
			check.call(Rect2(Vector2.ZERO,extent).encloses(plate[field]) and plate[field].has_area(),"Compact faceplate keeps "+field+" inside native hit rectangle")
		check.call(not plate.identity.intersects(plate.state) and not plate.identity.intersects(plate.context) and not plate.state.intersects(plate.context),"Faceplate separates printed identity, state and context")
		check.call(plate.state.encloses(plate.state_text) and plate.state.encloses(plate.state_marker) and not plate.state_text.intersects(plate.state_marker),"Status text and marker retain separate contained areas")
		if rack:
			check.call(plate.state_alignment == HORIZONTAL_ALIGNMENT_LEFT and plate.state_text.position.x == plate.state.position.x,"Rack status remains left aligned")
			check.call(not plate.recessed and plate.identity.position.x == plate.state.position.x and plate.state.position.x == plate.context.position.x,"Rack uses one flat plate with aligned lettering")
		else:
			check.call(plate.state_alignment == HORIZONTAL_ALIGNMENT_CENTER and is_equal_approx(plate.state_text.get_center().x,plate.status_face.get_center().x),"Antenna status uses symmetrical marker clearance and centered alignment")
			for legend in ["[READY]","[INITIALIZING]","[FAULT]"]:
				var width := minf(plate.state_text.size.x,P.technical_font().get_string_size(legend,HORIZONTAL_ALIGNMENT_LEFT,-1,11).x)
				var x := Draw.faceplate_text_x(plate.state_text,width,plate.state_alignment)
				check.call(is_equal_approx(x+width*0.5,plate.status_face.get_center().x),"Antenna fitted legend is centered: "+legend)
			check.call(plate.recessed and plate.status_face.size.x == 104.0 and plate.status_face.end.x == extent.x-2.0 and plate.identity.end.x <= plate.status_face.position.x-4.0,"Antenna status well is compact and fixed to the right edge")
	var pair := Typography.layout_readout("080 / 100", 11, "text", 77.0)
	var digits := 0
	for run in pair.runs:
		if run.segment and str(run.text).is_valid_int():
			digits += 1
	check.call(digits == 6, "Instrument readout segments both terms of a quantity/capacity pair")
	check.call(float(pair.width) * float(pair.fit) <= 77.01, "Measured instrument reading fits its allocation")
	var advances := 0.0
	for run in pair.runs:
		advances += float(run.advance)
	check.call(is_equal_approx(advances, float(pair.width)), "Prepared readout retains measured advances for replay")
	var mixed := Typography.layout_fields([["SAT-01 ","text","muted"],["02:03","number","text"],["READY","status","accent"]],11,160)
	check.call(mixed.runs[0].text == "SAT-01 " and not mixed.runs[0].segment and mixed.runs[1].segment and mixed.runs.back().get("marker",false), "Semantic fields preserve conventional identifiers, segmented values and status marker")
	check.call(float(mixed.width)*float(mixed.fit)<=160.01,"Mixed semantic fields fit measured bounds")
	# Equal physical segment geometry at fractional canvas scales, including
	# the two horizontal joins in digit 2. Bars stay inside the glyph.
	for fs in [9,10,11,12,13]:
		for scale in [Vector2(0.73,0.85),Vector2.ONE,Vector2(1.35,1.6)]:
			var metrics := Typography.compact_digit_metrics(fs,scale)
			var bounds := Rect2i(0,0,metrics.x,metrics.y)
			for index in range(7):
				var bar := Typography.compact_digit_bar(index,metrics)
				check.call(bounds.encloses(bar) and bar.has_area(),"Compact seven-segment bar has nonzero integer pixel geometry")
			var top := Typography.compact_digit_bar(0,metrics)
			var middle := Typography.compact_digit_bar(6,metrics)
			var bottom := Typography.compact_digit_bar(3,metrics)
			check.call(top.position.x == middle.position.x and top.size.x == middle.size.x and bottom.size.x == middle.size.x,"Compact horizontal segments retain equal full width")
	var metric := Typography.compact_digit_metrics(10,Vector2.ONE)
	var bitmap := Typography.compact_digit_bitmap(metric)
	var zero := Typography.compact_atlas_region(0,metric,false)
	var one := Typography.compact_atlas_region(1,metric,false)
	var one_ghost := Typography.compact_atlas_region(1,metric,true)
	for y in range(metric.y):
		check.call(bitmap.get_pixel(zero.position.x,zero.position.y+y).a == bitmap.get_pixel(zero.end.x-1,zero.position.y+y).a,"Zero has equal side strokes in raster mask")
		check.call(bitmap.get_pixel(one.end.x-1,one.position.y+y).a == 1.0,"One occupies the full height of its digit cell")
	check.call(bitmap.get_pixel(one.position.x,one.position.y).a == 0.0 and absf(bitmap.get_pixel(one_ghost.position.x,one_ghost.position.y).a-Typography.COMPACT_GHOST_ALPHA) <= 1.0/255.0,"Ghost segments are subtle and restricted to display atlas row")
	# The halo adds no lit core pixels and has only a one-pixel reach.
	for digit in range(10):
		var core := Typography.compact_atlas_region(digit,metric,false)
		var ghost := Typography.compact_atlas_region(digit,metric,true)
		var halo := Typography.compact_halo_region(digit,metric)
		check.call(halo.size == core.size+Vector2i(2,2),"LED halo has a one-pixel padded region")
		for y in range(halo.size.y):
			for x in range(halo.size.x):
				var p := Vector2i(x,y)-Vector2i.ONE
				var lit := Rect2i(Vector2i.ZERO,core.size).has_point(p) and bitmap.get_pixelv(core.position+p).a == 1.0
				var alpha := bitmap.get_pixelv(halo.position+Vector2i(x,y)).a
				if lit:
					check.call(alpha == 0.0 and bitmap.get_pixelv(ghost.position+p).a == 1.0,"Halo and ghosts preserve opaque core pixels")
				if alpha > 0.0:
					var adjacent := false
					for dy in range(-1,2):
						for dx in range(-1,2):
							var q := p+Vector2i(dx,dy)
							if Rect2i(Vector2i.ZERO,core.size).has_point(q) and bitmap.get_pixelv(core.position+q).a == 1.0:
								adjacent = true
					check.call(adjacent and alpha <= Typography.COMPACT_HALO_EDGE_ALPHA+1.0/255.0,"Halo derives only from nearby lit pixels")
	for palette in P.IDS:
		check.call(Typography.compact_led_halo(palette,"text_bright") == P.color(palette,"accent") and Typography.compact_led_halo(palette,"warning") == P.color(palette,"warning"),"LED halo preserves palette and warning semantics")
		check.call(Typography.compact_led_halo(palette,"muted").a == 0.0 and Typography.compact_led_core(palette,"muted") == P.color(palette,"muted"),"Muted readings do not acquire emissive treatment")
	var display_rows := [[["2.02","number","text"],[" kW DEL","text","muted"]],[["0.08","number","text"],[" kW REQ","text","muted"]]]
	var recessed := Typography.layout_recessed_display(display_rows,10,Vector2(80,30),40)
	check.call(not recessed.is_empty() and Rect2(0,0,80,30).encloses(recessed.window) and recessed.window.encloses(recessed.inner) and recessed.layouts.size() == 2,"Paired supply uses one contained numeric window")
	var heat := Typography.layout_recessed_display([[["ANTI-ICE","text","muted"],["1.0 / 1.0","number","text"],["kW","text","muted"]]],10,Vector2(144,18),68,"ANTI-ICE")
	var heat_off := Typography.layout_recessed_display([[["OFF","text","muted"],["0.0 / 0.0","number","text"],["kW","text","muted"]]],10,Vector2(144,18),68,"ANTI-ICE")
	check.call(not heat.is_empty() and heat.window == heat_off.window and Rect2(0,0,144,18).encloses(heat.window),"Heater mode changes retain the same recessed numeric window")
	var widest := maxf(float(recessed.layouts[0].width)*float(recessed.layouts[0].fit),float(recessed.layouts[1].width)*float(recessed.layouts[1].fit))
	check.call(is_equal_approx(float(recessed.anchor_x)-widest*0.5,recessed.inner.get_center().x),"Paired readings are centered as a shared right-aligned block")
	check.call(float(heat.baseline)-9.0 >= heat.inner.position.y and float(heat.baseline) < heat.inner.end.y,"Heater digits retain vertical inset clearance")
	# Compare the fitted digit block to the inset, including both rows.
	for display in [recessed,heat,Typography.layout_recessed_display([[["290:21","number","text_bright"]]],12,Vector2(58,18),58),Typography.layout_recessed_display([[["7.00 / 7.00","number","accent"],["kW","text","muted"]]],13,Vector2(115,18),115)]:
		var top := float(display.baseline)-float(display.digit_height)
		var bottom := float(display.baseline)+float(display.pitch)*float(display.layouts.size()-1)
		check.call(top >= display.inner.position.y and bottom <= display.inner.end.y,"Fitted digits fit vertically within the inset")
		check.call(absf((top+bottom)*0.5-display.inner.get_center().y)<=1.5,"Recessed block centers on digit height with restrained optical bias")
	var paired := Typography.layout_field_lines([[["2.00","number","text"],[" kW DEL","text","muted"]],[["0.00","number","text"],[" kW REQ","text","muted"]]],10,80)
	check.call(paired[0].fit == paired[1].fit and paired[0].runs[0].pixels == paired[1].runs[0].pixels and paired[0].runs[0].advance == paired[1].runs[0].advance,"Paired supply readouts share digit geometry")
	var fallback := Typography.layout_readout("080 / 100", 11, "text", 77.0, true)
	check.call(fallback.runs.size() == 1 and not fallback.runs[0].segment, "Explicit conventional numeric exception")
	var unknown := Typography.layout_readout("— / —", 11, "text", 77.0)
	check.call(unknown.runs.size() == 1 and not unknown.runs[0].segment and unknown.runs[0].text == "— / —", "Unknown instrument readings remain explicit")
	var button := InstrumentButton.new()
	button.text = "ENABLE"
	button.custom_minimum_size = Vector2(150, 56)
	button.lamp = true
	tree.root.add_child(button)
	var count := [0]
	button.command_pressed.connect(func() -> void: count[0] += 1)
	button.set_command_binding(["enable", "SAT-01"])
	button.button_down.emit()
	button.set_command_binding(["enable", "SAT-02"])
	button.pressed.emit()
	check.call(count[0] == 0, "Tactile command control rejects a held command after rebinding")
	button.button_down.emit()
	button.pressed.emit()
	check.call(count[0] == 1 and not button.indicator_on, "Valid command does not fabricate observed lamp state")
	button.indicator_on = true
	check.call(button.indicator_on, "Observed lamp can be set independently")
	button.indicator_on = true
	check.call(button.indicator_on, "Equivalent observed state remains valid")
	button.free()
	# Compact fit uses the same geometry function as the live painter.
	for extent in [Vector2(68,22), Vector2(72,20), Vector2(64,17)]:
		for depressed in [false,true]:
			var lamp: bool = extent == Vector2(72,20)
			var geometry := Draw.compact_button_layout(extent, lamp, depressed)
			check.call(Rect2(Vector2.ZERO,extent).encloses(geometry.cap) and geometry.cap.encloses(geometry.label), "Compact cap retains label inside mounted face")
			if lamp:
				check.call(geometry.cap.encloses(geometry.lamp) and not geometry.lamp.intersects(geometry.label), "Compact lamp and label occupy separate gutters")
	var compact := CompactCap.new()
	compact.text = "ANTI-ICE"
	compact.lamp = true
	compact.size = Vector2(72,20)
	tree.root.add_child(compact)
	compact.disabled = true
	compact.indicator_on = true
	check.call(compact.indicator_on and compact.disabled and not compact.has_signal("command_pressed"), "Compact cap retains independent lamp and native dispatch ownership")
	compact.free()
	for palette in P.IDS:
		var normal := Draw.compact_cap_inks(palette,BaseButton.DRAW_NORMAL,false,false)
		var disabled := Draw.compact_cap_inks(palette,BaseButton.DRAW_DISABLED,false,false)
		var selected := Draw.compact_cap_inks(palette,BaseButton.DRAW_DISABLED,true,true)
		var bg := P.color(palette,"background")
		check.call(absf(disabled.rim.get_luminance()-bg.get_luminance()) < absf(normal.rim.get_luminance()-bg.get_luminance()),"Disabled cap rim recedes in every palette")
		check.call(selected.lamp == P.color(palette,"accent") and selected.ink == P.color(palette,"text_bright"),"Disabled selected heater retains observed mode lamp and legible legend")
		var functional := Draw.compact_annunciator_inks(palette,"",false)
		var reserved := Draw.compact_annunciator_inks(palette,"",false,true)
		var confirmed := Draw.compact_annunciator_inks(palette,"alert_caution",false)
		var stale := Draw.compact_annunciator_inks(palette,"alert_caution",true)
		var invalid_reserved := Draw.compact_annunciator_inks(palette,"alert_caution",false,true)
		check.call(not functional.on and not reserved.on and not reserved.unresolved and reserved == invalid_reserved,"Reserved lens never illuminates even if a role is supplied")
		check.call(functional.ink == P.color(palette,"muted").lerp(P.color(palette,"text"),0.45) and absf(reserved.rim.get_luminance()-bg.get_luminance()) < absf(functional.rim.get_luminance()-bg.get_luminance()),"Functional unlit legend and reserved rim have distinct hierarchy")
		check.call(confirmed.on and confirmed.face == P.color(palette,"alert_caution") and stale.unresolved and not stale.on and stale.rim == P.color(palette,"alert_caution") and stale.ink == stale.rim,"Confirmed and stale semantic treatments remain distinct")
	var status_area := Rect2(120,100,36,12)
	var status_layout := Draw.local_status_layout(status_area)
	check.call(status_area.encloses(status_layout.marker) and status_area.encloses(status_layout.text) and not status_layout.marker.intersects(status_layout.text),"Local status legend fits independently of its marker")
	var footer := Draw.compact_matrix_legend_rect()
	check.call(Rect2(0,0,156,131).encloses(footer) and P.technical_font().get_height(9) <= footer.size.y,"Matrix footer provides full legend height")
	for index in range(10):
		var matrix_cell := Draw.compact_matrix_cell(index)
		check.call(matrix_cell.end.y+2.0 <= footer.position.y and not matrix_cell.intersects(footer),"Matrix cells clear footer legend")
	var cell := Draw.compact_matrix_cell(0)
	var lens_geometry := Draw.compact_annunciator_layout(cell)
	check.call(cell.encloses(lens_geometry.socket) and lens_geometry.socket.encloses(lens_geometry.lens) and lens_geometry.lens.encloses(lens_geometry.label) and lens_geometry.lens.encloses(lens_geometry.marker) and not lens_geometry.label.intersects(lens_geometry.marker) and lens_geometry.label.get_center().is_equal_approx(lens_geometry.lens.get_center()), "Compact legend is centered on the lens with independent state marker clearance")
	for legend in ["ELEC PWR","HEAT PWR","POST FAIL","ICE LOCK","DRV FAIL","RSVD 10"]:
		check.call(P.technical_font().get_string_size(legend,HORIZONTAL_ALIGNMENT_LEFT,-1,9).x <= lens_geometry.label.size.x and P.technical_font().get_height(9) <= lens_geometry.label.size.y, "Compact lens caption fits actual pilot dimensions")
	var workshop = Workshop.instantiate()
	tree.root.add_child(workshop)
	await tree.process_frame
	await tree.process_frame
	check.call(workshop.mfd_keys.size() == 7 and workshop.mfd_side_keys.size() == 3, "Workshop retains all ten MFD specimens")
	check.call(workshop.mfd_keys[0] is Softkey and workshop.latch is InstrumentButton, "Workshop uses the shared native controls")
	check.call(workshop.register_samples.size() == 12, "All three register groups retain four comparisons")
	check.call(workshop.compact_specimens.size() == 10 and workshop.compact_specimens[0] is CompactCap, "Workshop exercises the same compact caps as COMMS")
	var tabs := {}
	for node in workshop.find_children("*", "Button", true, false):
		var control := node as Button
		if control.text in ["COMPONENTS", "MFD + PANELS", "REGISTERS", "WAREHOUSE", "LOGISTICS", "ELECTRICAL", "MOTION", "SHELL", "SOFTWARE"]:
			# The toolbar and register group selectors are native text buttons.
			if control.get_script() == null:
				tabs[control.text] = control
	check.call(tabs.size() == 9, "Workshop tab and register group controls exist")
	if tabs.size() == 9:
		for id in P.IDS:
			workshop._apply_palette(id)
			for tab in ["COMPONENTS", "MFD + PANELS", "REGISTERS"]:
				tabs[tab].pressed.emit()
				await tree.process_frame
			for group in ["WAREHOUSE", "LOGISTICS", "ELECTRICAL"]:
				tabs[group].pressed.emit()
				await tree.process_frame
			check.call(workshop.latch.palette_id == id and workshop.mfd_keys[0].palette_id == id and workshop.register_samples[0].palette_id == id and workshop.compact_specimens[0].palette_id == id and workshop.compact_matrix.palette_id == id, "Shared specimens follow palette " + id)
		await _check_motion_workshop(tree, check, workshop, tabs)
		await _check_shell_workshop(tree, check, workshop, tabs)
		await _check_software_workshop(tree, check, workshop, tabs)
	workshop.free()
	await tree.process_frame
	await _check_live_shell(tree, check)

static func _check_software_workshop(tree: SceneTree, check: Callable, workshop, tabs: Dictionary) -> void:
	tabs["SOFTWARE"].pressed.emit()
	await tree.process_frame
	await tree.process_frame
	var study = workshop.software_study
	var buttons: Dictionary = study.controls
	var bank = study.bank
	check.call(study.is_visible_in_tree() and study.mechanical and study.sample.size == Vector2(970,468), "Software opens on B at DATA workspace size")
	check.call(buttons.stage.visible and not bank.is_processing(), "Selecting a package starts no transfer")
	check.call(buttons.stage.get_script() == null and buttons.software is CompactCap, "Display commands are flat while the header retains hardware keys")
	check.call(bank.slots.size() == 10 and not buttons.has("select_1"), "A full bank shows five pairs from one category")
	for n in bank.PAGE_SIZE:
		var contact: Dictionary = bank.pose(n,bank.INSERT)
		var seated: Dictionary = bank.pose(n,bank.RELEASE)
		check.call(contact.tip == bank.mouth(n) and contact.media == contact.tip and contact.grip == 1.0 and contact.depth == 1.0, "Closed jaws align with bay %d" % n)
		check.call(seated.tip == contact.tip and seated.media == contact.tip and seated.depth == 0.0 and seated.grip == 1.0, "Bay %d seats before release" % n)
		var approach_a: Dictionary = bank.pose(n,lerpf(bank.RETURN+0.13,bank.LOWER,0.75))
		var approach_b: Dictionary = bank.pose(n,lerpf(bank.RETURN+0.13,bank.LOWER,0.25))
		check.call(approach_a.tip.y == approach_b.tip.y and approach_a.tip.x > approach_b.tip.x and approach_a.tip.x < bank.RETRACT and approach_b.tip.x > bank.mouth(n).x, "Bay %d reverse approach extends continuously at aligned height" % n)
	check.call(not buttons.has("overview") and bank.levels[0] == 0.0, "Selection alone leaves the upload lens dark")
	buttons.stage.pressed.emit()
	check.call(bank.levels[0] == 0.0 and bank.moving == 0, "Fetching is distinct from staging")
	buttons.bank_page_1.pressed.emit()
	check.call(bank.slots.size() == 2 and bank.slots[0] == 16 and not buttons.select_0.visible, "Second page hides first-page hits")
	buttons.category_1.pressed.emit()
	check.call(study.staged == -1 and bank.moving == 0 and bank.slots[0] == 1, "Browsing a different category cannot redirect or complete the read")
	buttons.category_0.pressed.emit()
	check.call(study.selected == 16 and bank.page == 1, "Returning to uploads restores the selected package and page")
	bank._process(bank.READ_END)
	check.call(study.staged == 0 and bank.is_processing() and bank.levels[0] == 1.0 and bank.levels[16] == 0.0, "Working copy is ready before the cassette returns")
	bank._process(bank.DURATION)
	buttons.memory.pressed.emit()
	check.call(not bank.is_processing() and study.selected == 0 and bank.slots[0] == 0 and bank.page == 0, "RAM shortcut reveals the staged package in its original bay")
	buttons.select_6.pressed.emit()
	check.call(buttons.memory_link.visible and not buttons.stage.visible, "Staging does not silently replace another package")
	buttons.memory_link.pressed.emit()
	buttons.clear.pressed.emit()
	check.call(study.staged == -1 and study._status(0) == "AVAILABLE" and bank.levels[0] == 0.0, "Clearing RAM keeps the archive copy")
	buttons.category_1.pressed.emit()
	check.call(study.selected == 1 and bank.levels[1] == 0.5 and bank.levels[2] == 0.0 and bank.levels[3] == 1.0, "Drive coverage, stored software and installations are distinct")
	buttons.target_0.pressed.emit()
	buttons.review.pressed.emit()
	buttons.commit.pressed.emit()
	check.call(buttons.review.disabled and study.revisions[0] == "2.1" and bank.levels[1] == 1.0, "Flashing the remaining drive completes the firmware lamp")
	buttons.select_2.pressed.emit()
	buttons.install.pressed.emit()
	check.call(bank.levels[2] == 1.0 and study._status(2).contains("OFF"), "Unpowered hardware keeps its installation lamp")
	study.replay.pressed.emit()
	buttons.category_2.pressed.emit()
	check.call(bank.levels[4] == 1.0 and bank.levels[5] == 0.0 and buttons.open.visible, "Only installed tools are ready")
	buttons.open.pressed.emit()
	check.call(buttons.decode.visible, "The explicit tool command opens the decoder")
	buttons.back.pressed.emit()
	var double_click := InputEventMouseButton.new()
	double_click.button_index = MOUSE_BUTTON_LEFT
	double_click.pressed = true
	double_click.double_click = true
	buttons.select_5.pressed.emit()
	buttons.select_5.gui_input.emit(double_click)
	buttons.select_5.pressed.emit()
	check.call(buttons.install.visible, "A double-click on a stored tool does not install it")
	buttons.select_4.pressed.emit()
	buttons.select_4.gui_input.emit(double_click)
	buttons.select_4.pressed.emit()
	check.call(buttons.decode.visible and bank.moving == 2 and not bank.reading and study._status(4) == "READY", "Launching a tool does not redirect the automatic writer")
	buttons.keys.pressed.emit()
	buttons.choose_1.pressed.emit()
	buttons.decode.pressed.emit()
	check.call(not study.decoded[0], "Incorrect sample key leaves the original sealed")
	buttons.keys.pressed.emit()
	buttons.choose_0.pressed.emit()
	buttons.decode.pressed.emit()
	study.variants[0].pressed.emit()
	await tree.process_frame
	check.call(study.decoded[0] and not bank.is_processing() and study.staged == -1, "Register preserves results and ends a download replay without staging")
	buttons.back.pressed.emit()
	buttons.review.pressed.emit()
	buttons.commit.pressed.emit()
	check.call(study._status(4) == "STORED" and buttons.install.visible, "Uninstall retains the package")
	study.variants[1].pressed.emit()
	check.call(bank.levels[4] == 0.0 and buttons.install.visible, "Removing a tool extinguishes its lamp across layouts")
	study.variants[0].pressed.emit()
	buttons.page_1.pressed.emit()
	buttons.select_8.pressed.emit()
	study.variants[1].pressed.emit()
	check.call(bank.slots[3] == 8 and study.selected == 8, "Register and bank share package identity")
	study._reset()
	for id in P.IDS:
		workshop._apply_palette(id)
		for variant in study.variants:
			variant.pressed.emit()
			await tree.process_frame
			check.call(bank.palette == id or not study.mechanical, "Bank follows palette " + id)
			for button in buttons.values():
				if button.visible:
					check.call(Rect2(Vector2.ZERO,study.sample.size).encloses(button.get_rect()), "Software control fits workspace " + button.text)
	study.replay.pressed.emit()
	tabs["COMPONENTS"].pressed.emit()
	check.call(not bank.is_processing(), "Hidden software workshop stops its replay")

# The live shell and workshop must use the same accepted painter.
# Existing interface smoke tests separately check layout and real input.
static func _check_live_shell(tree: SceneTree, check: Callable) -> void:
	var shell := Shell.new()
	tree.root.add_child(shell)
	var captions: Array[String] = ["MAIN", "ELECTRICAL", "COMMS", "", "LOGISTICS", "DATA", "CONFIG", "BACK", "", "DIAG"]
	shell.configure_slots(captions, false, 2)
	shell.buttons[5].set_detail("03 NEW")
	check.call(shell.buttons.size() == 10, "Production shell retains ten physical keys")
	check.call(shell.alert_bar.get_script() == TactileAlertBar and shell.maintenance_toggle.get_script() == TactileMaintenance, "Live shell adopts the approved B2.1 painters")
	check.call(shell.fascia.mouse_filter == Control.MOUSE_FILTER_IGNORE, "Fascia backing is input transparent")
	check.call(shell.execution_indicator.get_script() == ExecutionIndicator and shell.execution_indicator.mouse_filter == Control.MOUSE_FILTER_IGNORE and shell.execution_indicator._cells.mouse_filter == Control.MOUSE_FILTER_IGNORE, "Live COMP ACT uses shared input-transparent painter")
	for palette_id in P.IDS:
		shell.apply_palette(palette_id)
		await tree.process_frame
		check.call(shell.execution_indicator.palette_id == palette_id and shell.alert_bar.palette_id == palette_id and shell.maintenance_toggle.palette_id == palette_id, "All live shell painters follow palette")
		for mode in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
			check.call(shell.station_clock.get_theme_stylebox(mode) is StyleBoxEmpty, "Station clock has no separate frame or fill in any interaction state")
		check.call(shell.station_clock.get_theme_color("font_color") == P.color(palette_id, "text") and shell.station_clock.get_theme_color("font_pressed_color") == P.color(palette_id, "accent"), "Clock lettering and pointer feedback follow palette")
		_check_footer_priority(shell, palette_id, check)
		for slot in range(shell.buttons.size()):
			var tile := shell.buttons[slot]
			check.call(tile.get_script() == Softkey and tile.palette_id == palette_id, "Production slot uses the accepted tactile renderer and palette")
			check.call(tile.vertical == (slot >= 7) and tile.command == captions[slot] and tile.disabled == captions[slot].is_empty() and tile.subsystem_active == (slot == 2), "Tactile adoption preserves physical slot and command state")
		check.call(shell.buttons[5].detail == "03 NEW", "Tactile adoption retains contextual detail")
	shell.free()
	await tree.process_frame

# Keep selected-rate emphasis local and resource-stable on routine refresh.
static func _check_footer_priority(shell, palette_id: String, check: Callable) -> void:
	var button: Button = shell.time_status
	shell.configure_time_rate("TIME 1×", 1, true)
	var normal := button.get_theme_stylebox("normal") as StyleBoxFlat
	var disabled := button.get_theme_stylebox("disabled") as StyleBoxFlat
	check.call(normal != null and normal.bg_color == P.color(palette_id, "panel"), "TIME retains its independent tactile cap")
	check.call(shell.fps_status.get_theme_color("font_color") == P.color(palette_id, "muted"), "FPS uses subordinate diagnostic ink")
	shell.configure_time_rate("TIME 5×", 5, true)
	var selected := button.get_theme_stylebox("normal") as StyleBoxFlat
	check.call(selected.bg_color == P.color(palette_id, "panel").lerp(P.color(palette_id, "active_bg"), 0.65) and selected.border_color == P.color(palette_id, "border_bright").lerp(P.color(palette_id, "accent"), 0.35), "5x steady selection emphasis follows palette")
	check.call(selected.get_minimum_size() == normal.get_minimum_size() and (button.get_theme_stylebox("disabled") as StyleBoxFlat).bg_color == disabled.bg_color, "Rate styling preserves geometry and unavailable treatment")
	shell.configure_time_rate("PAUSED / 5×", 5, true)
	check.call(button.get_theme_stylebox("normal") == selected, "Routine caption/availability refresh retains style resources")
	shell.configure_time_rate("TIME 5×", 5, false)
	check.call(button.disabled and button.get_theme_stylebox("normal") == selected, "Inhibited rate stays disabled without rebuilding styling")
	shell.configure_time_rate("TIME 1×", 1, true)
	check.call((button.get_theme_stylebox("normal") as StyleBoxFlat).bg_color == normal.bg_color, "Returning to 1x restores neutral cap")

static func _check_motion_workshop(tree: SceneTree, check: Callable, workshop, tabs: Dictionary) -> void:
	var motion = workshop.motion_study
	check.call(motion.timer.is_stopped(), "Hidden motion tab has no running timer")
	tabs["MOTION"].pressed.emit()
	await tree.process_frame
	await tree.process_frame
	check.call(not motion.timer.is_stopped() and motion.samples.size() == 5, "Visible motion workshop runs five comparisons")
	check.call(motion.preview.study == 4 and motion.preview.palette_id == P.IDS.back(), "R2 default preview follows workshop palette")
	var serial_preview = motion.preview.serial
	check.call(serial_preview.get_script() == ExecutionIndicator and motion.samples[4].serial.get_script() == ExecutionIndicator, "Both R2 specimens use the production painter")
	check.call(serial_preview.SERIAL_LEGEND == "COMP ACT", "Selected execution indicator legend")
	check.call(is_equal_approx(serial_preview.serial_divider_x() - 5.0 - serial_preview.serial_text_width, 3.0), "Compact legend has a three-pixel gap before divider")
	check.call(is_equal_approx(serial_preview.custom_minimum_size.x, serial_preview.serial_housing_width()) and is_equal_approx(serial_preview.serial_housing_width(), motion.preview_keys[0].size.x), "Housing fits measured legend and matches MAIN width")
	var rightward := true
	for p in range(128):
		var current := ExecutionIndicator.serial_mask(p)
		var following := ExecutionIndicator.serial_mask(p + 1)
		if ((current << 1) & 511) != (following & 510) or current == 0:
			rightward = false
	check.call(rightward and ExecutionIndicator.serial_mask(128) == ExecutionIndicator.serial_mask(0), "Serial word shifts right through a nonblank circular cycle")
	check.call(ExecutionIndicator.SERIAL_BITS.length() == 128 and ExecutionIndicator.serial_mask(0) == 97, "Exact approved word and initial mask")
	var before: int = motion.phase
	motion.advance_phase()
	check.call(motion.phase == (before + 1) % motion.PHASE_PERIOD and serial_preview.phase == motion.phase % 128, "Motion phase and shared footer preview agree")
	motion.set_paused(true)
	before = motion.phase
	motion.advance_phase()
	check.call(motion.timer.is_stopped() and motion.phase == before, "Workshop pause freezes phase")
	motion.set_paused(false)
	check.call(not motion.timer.is_stopped(), "Workshop resume restores timer")
	tabs["COMPONENTS"].pressed.emit()
	check.call(motion.timer.is_stopped(), "Leaving motion tab stops timer")

static func _check_shell_workshop(tree: SceneTree, check: Callable, workshop, tabs: Dictionary) -> void:
	var shell = workshop.shell_study
	check.call(shell.timer.is_stopped(), "Hidden shell comparison has no running timer")
	tabs["SHELL"].pressed.emit()
	await tree.process_frame
	await tree.process_frame
	var sample = shell.sample
	check.call(is_instance_valid(sample) and shell.side_keys.size() == 3 and not shell.timer.is_stopped(), "Approved B2.1 reference and side rail")
	check.call(sample.alert_bar.get_script() == TactileAlertBar and sample.maintenance.get_script() == TactileMaintenance, "Approved controls share production-capable renderers")
	check.call(sample.activity.get_script() == ExecutionIndicator and sample.activity.CELL_COUNT == 9, "Shell uses PR86 nine-cell painter")
	check.call(sample.keys.size() == 7 and is_equal_approx(sample.activity.serial_housing_width(), sample.keys[0].size.x), "COMP ACT matches MAIN slot width")
	check.call(sample.status_display_rect().position.x > sample.activity.serial_housing_width() + ConsoleFascia.MARGIN, "Separate status recess clears COMP ACT")
	check.call(is_equal_approx(sample.key_row.position.y + sample.key_row.size.y, sample.size.y - ConsoleFascia.KEY_BOTTOM), "Shell preserves bottom key offset")
	check.call(sample.activity.palette_id == P.IDS.back(), "Shell activity follows palette")
	check.call(sample.station_clock.get_script() == preload("res://ui/instrumentation/station_clock.gd") and sample.station_clock.text == "12:34:56", "Workshop uses the shared station clock with synthetic time")
	sample.station_clock.toggle_format()
	await tree.process_frame
	await tree.process_frame
	check.call(sample.station_clock.text == "12:34:56  2042-06-21" and sample.status_display_rect().encloses(Rect2(sample.station_clock.get_global_rect().position - sample.get_global_rect().position, sample.station_clock.size)), "Workshop date format fits approved recess")
	var upper_gap: float = sample.alert_bar.position.y - (sample.size.y - ConsoleFascia.HEIGHT)
	var lower_gap: float = sample.status_display_rect().position.y - sample.alert_bar.get_rect().end.y
	check.call(is_equal_approx(upper_gap, 3.0) and is_equal_approx(upper_gap, lower_gap), "Alert row centered between upper edge and status display")
	check.call(is_equal_approx(sample.maintenance.position.y, sample.alert_bar.position.y) and is_equal_approx(sample.maintenance.size.y, sample.alert_bar.size.y), "Maintenance and register align with centered alert row")
	shell.set_alert_case(3)
	var bar = sample.alert_bar
	check.call(bar.hidden_count > 0 and bar.display_rect().end.x < bar._hits.back().rect.position.x, "Alert display ends before overflow register command")
	shell.set_alert_case(0)
	check.call(bar.hidden_count == 0 and bar.display_rect().end.x < bar._hits.back().rect.position.x, "Alert display ends before normal register command")
	var toggle = sample.maintenance
	shell.set_maintenance(0)
	toggle._held = true
	check.call(not toggle.lamp_on(), "Held press does not imply engagement")
	toggle.cancel_press()
	shell.set_maintenance(1)
	check.call(toggle.lamp_on(), "Maintenance lamp follows engagement")
	shell.set_maintenance(2)
	check.call(not toggle.available and not toggle.lamp_on(), "Unavailable maintenance is dark")
	shell._select_slot(2)
	check.call(sample.keys[2].subsystem_active and sample.keys[2].command == "COMMS", "Fixed SYS keys retained")
	shell.set_time_rate(5)
	check.call((sample.time_status.get_theme_stylebox("normal") as StyleBoxFlat).bg_color == P.color(sample.palette_id, "panel").lerp(P.color(sample.palette_id, "active_bg"), 0.65) and sample.fps.get_theme_color("font_color") == P.color(sample.palette_id, "muted"), "Workshop shares live rate emphasis and muted diagnostic ink")
	shell.set_fps_visible(false)
	shell.set_notice_visible(true)
	await tree.process_frame
	await tree.process_frame
	check.call(sample.time_status.text == "TIME 5×" and not sample.fps.visible and sample.notice.text == "DISPLAY LIMIT / TEST", "Clean TIME/FPS and optional right notice")
	check.call(absf(sample.center_group.get_rect().get_center().x - sample.status_row.size.x * 0.5) <= 1.0, "TIME remains centered when FPS hidden")
	var before: int = shell.phase
	shell.advance_phase()
	check.call(sample.activity.phase == (before + 1) % 128, "Shared activity phase")
	shell.set_paused(true)
	before = shell.phase
	shell.advance_phase()
	check.call(shell.timer.is_stopped() and shell.phase == before, "Pause freezes shell animation")
	shell.set_paused(false)
	tabs["COMPONENTS"].pressed.emit()
	check.call(shell.timer.is_stopped(), "Leaving shell stops timer")

# Pure projection/byte comparison tests. Dummy/headless rendering is not
# permitted to certify the actual generated pixels.
static func _check_bake_probe_math(check: Callable) -> void:
	for target in BakeProbe.TARGETS:
		var g := BakeProbe.projection(target)
		var dest: Rect2 = g.destination
		var scale: Vector2 = g.scale
		var origin: Vector2 = g.origin
		check.call((origin + dest.position * scale).is_zero_approx(), "Bake crop playback begins at integer physical origin")
		check.call((dest.size * scale).is_equal_approx(Vector2(g.size)), "Bake crop playback has one-to-one physical extent")
		check.call(origin.x >= 4 and origin.y >= 4 and origin.x < 5 and origin.y < 5, "Bake crop preserves fractional phase")
	var laptop := BakeProbe.projection(BakeProbe.TARGETS[1])
	check.call(not is_equal_approx(laptop.scale.x,laptop.scale.y), "Laptop bake projection preserves unequal axes")
	var a := Image.create_empty(2,1,false,Image.FORMAT_RGBA8)
	a.fill(Color.BLACK)
	var b := a.duplicate() as Image
	var same := BakeProbe.compare_pixels(a,b)
	check.call(same.valid and same.exact and same.different_pixels == 0, "Bake comparison accepts identical pixel data")
	b.set_pixel(1,0,Color.WHITE)
	var diff := BakeProbe.compare_pixels(a,b)
	check.call(diff.valid and not diff.exact and diff.different_pixels == 1 and diff.max_channel_delta == 255 and diff.pixels_over_one == 1, "Bake comparison detects one changed pixel")
	check.call(BakeProbe.outside_foreground_differences(a,a,b) == 1 and BakeProbe.outside_foreground_differences(a,b,a) == 0, "Bake comparison isolates differences outside native foreground")
	var transform := Transform2D(0.0,laptop.scale,0.0,laptop.origin)
	for method in BakeProbe.METHODS:
		var placement := BakeProbe.playback_geometry(method,transform,laptop.destination,laptop.size)
		var actual: Rect2 = placement.transform * placement.rect
		check.call(actual.position.is_zero_approx() and actual.size.is_equal_approx(Vector2(laptop.size)), "All four replay modes target identical integer pixel coverage")
		check.call(placement.transform == (Transform2D.IDENTITY if method.physical else transform), "Physical playback cancels local projection rather than rounding original layout")
	var images: Array[Image] = [a,a,b,a]
	var lut := BakeProbe.palette_cardinality(images)
	check.call(lut.valid and lut.distinct_color_tuples == 2 and lut.ambiguous_amber_colors == 1 and lut.fits_8bit_index, "Palette tuple audit detects ambiguous reference colors")

static func _check_baked_profile(check: Callable) -> void:
	check.call(BakeGenerator.logical_size(Vector2i(1024,600)) == Vector2i(1024,600), "Bake generator preserves native logical size")
	check.call(BakeGenerator.logical_size(Vector2i(1366,768)) == Vector2i(1067,600), "Bake generator uses expanded logical size")
	check.call(BakeGenerator.logical_size(Vector2i(2560,1440)) == Vector2i(1066,600), "Bake generator truncates desktop expanded logical width")
	check.call(BakedProfile.state_id(false,false,true).is_empty() and BakedProfile.state_id(true,true,true) == "selected_pressed", "Unsupported disabled-selected state falls back")
	var t := Transform2D(0.0,Vector2(1.28,1.28),0.0,Vector2(10.24,712.96))
	var extent := Vector2(145,38)
	var crop := BakedProfile.crop_for(t,extent)
	var entry := {"axis_x":t.x,"axis_y":t.y,"origin":t.origin,"extent":extent,"vertical":false,"crop":crop}
	check.call(BakedProfile.geometry_matches(entry,t,extent,false) and not BakedProfile.geometry_matches(entry,t.translated(Vector2(0.25,0)),extent,false), "Baked skin requires matching absolute geometry")
	var sizes: Array[Vector2i] = [Vector2i(190,50),Vector2i(30,90)]
	var pack := BakeGenerator.pack_sizes(sizes)
	check.call(not pack.is_empty() and not pack.regions[0].grow(2).intersects(pack.regions[1].grow(2)), "Atlas packing separates padded regions")
	check.call(BakedProfile.region_valid(pack.regions[0],pack.size,Rect2i(Vector2i.ZERO,sizes[0])), "Atlas region extent matches crop")
	var a := Image.create_empty(8,8,false,Image.FORMAT_RGBA8)
	a.fill(Color.BLACK)
	var b := a.duplicate() as Image
	b.set_pixel(3,3,Color.WHITE)
	check.call(BakeGenerator.outside_matches(b,a,Rect2i(2,2,4,4)), "Opaque crop includes all changed pixels")
	b.set_pixel(0,0,Color.WHITE)
	check.call(not BakeGenerator.outside_matches(b,a,Rect2i(2,2,4,4)), "Opaque crop rejects spilled skin pixels")

	# Exact padded regions must survive import; only fully transparent RGB
	# outside the padding may differ. The fixture mimics legacy atlas space.
	var source := Image.create_empty(8,8,false,Image.FORMAT_RGBA8)
	source.fill(Color(0,0,0,0))
	source.fill_rect(Rect2i(1,1,6,6),Color.BLACK)
	var imported := source.duplicate() as Image
	var regions := {"0":{"regions":{"normal":Rect2i(3,3,2,2)}}}
	imported.set_pixel(0,0,Color(1,0,0,0))
	var audit := BakeVerifier.compare_atlas_import(source,imported,regions)
	check.call(audit.pass and not audit.exact and audit.unused_transparent_rgb_differences == 1, "Unused transparent RGB is not a sampled atlas discrepancy")
	imported.set_pixel(1,1,Color.WHITE)
	audit = BakeVerifier.compare_atlas_import(source,imported,regions)
	check.call(not audit.pass and audit.padded_regions_exact == 0, "Import audit rejects changes in guard bands")
	imported = source.duplicate() as Image
	imported.set_pixel(0,0,Color.WHITE)
	check.call(not BakeVerifier.compare_atlas_import(source,imported,regions).pass, "Import audit rejects visible changes even outside regions")

	var crops: Array[Rect2i] = [Rect2i(1,1,6,6)]
	check.call(BakeGenerator.outside_bank_matches(source,source,crops), "Bank crop audit accepts stable backdrop")
	check.call(not BakeGenerator.outside_bank_matches(imported,source,crops), "Bank crop audit rejects changes outside reserved crops")
	check.call(BakedProfile.SCHEMA == 4, "Old local-scaled profiles excluded")

	check.call(BakedProfile.slot_states(10).size() == 4 and BakedProfile.slot_states(11).size() == 5 and BakedProfile.REGION_COUNT == 59, "Compact cap state counts")
	for state in BakedProfile.STATES:
		check.call(BakedProfile.compact_state(BakedProfile.compact_mode(state)) == state, "Compact state mapping is reversible")

static func _check_sat_identity(check: Callable) -> void:
	var pool := Resources.new()
	var identity = preload("res://ui/instrumentation/data_bake_identity.gd")
	var sat_compact = preload("res://ui/instrumentation/sat_compact_profile.gd")
	var sat_static = preload("res://ui/instrumentation/sat_static_profile.gd")
	var sat_detail = preload("res://ui/instrumentation/sat_detail_profile.gd")
	var scripts := {"sat_compact":sat_compact,"sat_static":sat_static,"sat_detail":sat_detail}
	var missing := {}
	check.call(pool.acquire_sat_profile("sat_compact","unsupported_test_driver",Vector2i.ONE,Vector2.ONE,"amber",missing) == null and pool._sat_file_hashes.is_empty() and not missing.has("hash_us"),"Missing SAT profile avoids hashing")
	var union := {}
	for bank in scripts:
		var script = scripts[bank]
		var paths: Array = script.source_paths()
		var hashes: Dictionary = pool._sat_source_hashes(bank,paths)
		check.call(not hashes.is_empty() and hashes == script.source_hashes() and is_same(hashes,pool._sat_source_hashes(bank,paths)),"SAT cached identity matches disk: "+bank)
		check.call(identity.unpack(paths,bank,{"schema":identity.SCHEMA,bank:hashes}) == hashes and identity.unpack(paths,bank,{}).is_empty(),"SAT manifest bank validation: "+bank)
		for path in paths:
			union[path] = true
		for palette in P.IDS:
			var timing := {}
			var profile: Resource = pool.acquire_sat_profile(bank,"opengl3_angle",Vector2i(1366,768),Vector2(1067,600),palette,timing)
			var path: String = script.path_for("opengl3_angle",Vector2i(1366,768),palette)
			if not ResourceLoader.exists(path):
				continue
			var descriptor := ResourceLoader.load(path) as Resource
			check.call(descriptor != null and (profile != null) == (descriptor.get_meta("sources",{}) == hashes),"SAT accepts current and rejects stale descriptor: "+path)
			check.call(timing.get("hash_cache_hit",false),"SAT identity cache hit: "+bank)
	check.call(pool._sat_file_hashes.size() == union.size(),"SAT caches one digest per unique source")
	# Compile graphical acceptance without running it in headless CI.
	check.call(preload("res://tests/sat_bake_acceptance.gd") != null,"SAT production acceptance scene compiles")

static func _check_bake_diagnostic_tooling(check: Callable) -> void:
	var tool = preload("res://tests/bake_diagnostic_run.gd")
	check.call(preload("res://tests/bake_preflight.gd") != null,"Bake preflight script compiles")
	check.call(tool.validate_selection("full","",false,P.IDS).is_empty(),"Bake full generation allowed")
	check.call(not tool.validate_selection("quick","",false,P.IDS).is_empty(),"Bake quick cannot generate partial banks")
	check.call(not tool.validate_selection("full","amber",true,P.IDS).is_empty() and not tool.validate_selection("regression","",true,P.IDS).is_empty(),"Explicit palette requires regression tier")
	check.call(tool.validate_selection("regression","phosphor",true,P.IDS).is_empty() and not tool.validate_selection("regression","bad",true,P.IDS).is_empty(),"Regression validates palette")
	var run = tool.new()
	check.call(run.selected_palettes(P.IDS) == P.IDS,"Full retains all palettes")
	run.tier = "quick"
	check.call(run.selected_palettes(P.IDS) == ["amber"],"Quick is explicitly reduced")
	run.tier = "regression"
	run.requested_palette = "phosphor"
	check.call(run.selected_palettes(P.IDS) == ["phosphor"],"Regression uses selected palette")
	run.target = "laptop"
	check.call(run.target_matches("opengl3_angle",Vector2i(1366,768),Vector2(1067,600)) and not run.target_matches("opengl3",Vector2i(1366,768),Vector2(1067,600)),"Bake target rejects wrong driver")
	var a := Image.create_empty(4,4,false,Image.FORMAT_RGBA8)
	a.fill(Color8(20,40,60,255))
	var b := a.duplicate() as Image
	var crop := Rect2i(0,0,4,4)
	check.call(tool.crop_delta(a,b,crop) == 0,"Exact pixel fast path")
	b.set_pixel(1,1,Color8(21,40,60,255))
	check.call(tool.crop_delta(a,b,crop) == 1,"One-channel tolerance unchanged")
	b.set_pixel(2,2,Color8(20,40,60,253))
	check.call(tool.crop_delta(a,b,crop) == 2,"Alpha mismatch not hidden by exact path")
	check.call(tool.crop_delta(a,b,Rect2i(3,3,2,2)) == 256,"Invalid crop still rejected")

	# Exercise exact chunk equivalence across block and tail boundaries,
	# sparse/dense changes and alpha, including max differences > tolerance.
	check.call(tool.validate_treatment(4,"reference",false).is_empty() and tool.validate_treatment(4,"chunked",false).is_empty() and not tool.validate_treatment(2,"chunked",false).is_empty(),"Bake generation retains four-frame settling")
	check.call(tool.new().pixel_policy == "chunked","Exact chunk comparator is default")
	check.call(tool.validate_treatment(2,"chunked",true).is_empty() and not tool.validate_treatment(3,"reference",true).is_empty(),"Bake comparison treatment constrained")
	var rng := RandomNumberGenerator.new()
	rng.seed = 18791
	for length in [0,1,255,256,257,4095,4096,4097,8201]:
		var left := PackedByteArray()
		left.resize(length)
		for i in range(length):
			left[i] = rng.randi_range(0,255)
		var right := left.duplicate()
		check.call(tool.byte_delta(left,right,true) == 0,"Chunked exact equality "+str(length))
		for i in [0,255,256,4095,4096,length-1]:
			if i >= 0 and i < length:
				right[i] = 255-left[i]
		check.call(tool.byte_delta(left,right,true) == tool.byte_delta(left,right,false),"Chunked sparse boundary equivalence "+str(length))
		for i in range(length):
			right[i] = rng.randi_range(0,255)
		check.call(tool.byte_delta(left,right,true) == tool.byte_delta(left,right,false),"Chunked dense equivalence "+str(length))
	check.call(tool.byte_delta(PackedByteArray([0]),PackedByteArray(),true) == 256,"Chunked size mismatch rejected")
	check.call(tool.crop_delta(a,b,crop,true) == tool.crop_delta(a,b,crop,false),"Chunked image RGBA comparison equivalence")

	# SAT static desktop alone needs a wider native atlas. Test bounded
	# packing without changing the existing small-target shelf behavior.
	var static_profile = preload("res://ui/instrumentation/sat_static_profile.gd")
	var packer = preload("res://tests/shell_bake_generate.gd")
	var desktop_limit: Vector2i = static_profile.atlas_limit(Vector2i(2560,1440))
	check.call(desktop_limit == Vector2i(4096,2048) and static_profile.atlas_limit(Vector2i(1366,768)) == Vector2i(2048,2048),"SAT static desktop-only atlas bound")
	var native_header: Array[Vector2i] = [Vector2i(2385,102)]
	check.call(packer.pack_sizes(native_header).is_empty() and not packer.pack_sizes(native_header,desktop_limit.x,desktop_limit.y).is_empty(),"Wide native SAT header uses desktop bound")
	var oversized: Array[Vector2i] = [Vector2i(4096,102)]
	check.call(packer.pack_sizes(oversized,desktop_limit.x,desktop_limit.y).is_empty(),"Desktop SAT bound still rejects padded overflow")

	# COMMS phase is a bounded target-specific raster treatment, not a
	# general renderer offset. Unknown/other targets retain zero phase.
	var comms_static = preload("res://ui/instrumentation/comms_static_profile.gd")
	check.call(comms_static.replay_phase("opengl3_angle",Vector2i(1366,768),Vector2(1067,600)) == Vector2(-0.5,0.0),"COMMS laptop ANGLE phase candidate")
	check.call(comms_static.replay_phase("opengl3",Vector2i(1366,768),Vector2(1067,600)) == Vector2.ZERO,"COMMS phase not inherited by native OpenGL")
	check.call(comms_static.replay_phase("opengl3_angle",Vector2i(1366,768),Vector2(1066,600)) == Vector2.ZERO,"COMMS phase not inherited by changed projection")
	check.call(comms_static.replay_phase("opengl3",Vector2i(2560,1440),Vector2(1066,600)) == Vector2.ZERO and comms_static.replay_phase("opengl3_es",Vector2i(1024,600),Vector2(1024,600)) == Vector2.ZERO,"COMMS untested desktop and cyberdeck retain zero phase")
