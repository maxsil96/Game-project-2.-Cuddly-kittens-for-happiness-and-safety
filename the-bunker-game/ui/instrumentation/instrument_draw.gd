extends RefCounted
## Palette-aware native CanvasItem drawing primitives. No input or simulation ownership.
const P = preload("res://ui/palettes.gd")

# Full-size workshop cap: reference specimens 44 px (momentary), 56 px (lamp).
# The caller owns hit geometry, state and redraw scheduling.
# Compact profile shares the same housing/cap/depression treatment, with
# reduced fixed insets and an actual separate two-pixel lamp gutter.
static func compact_button_layout(extent: Vector2, lamp: bool, depressed: bool) -> Dictionary:
	var outer := Rect2(Vector2(0.5, 0.5), extent - Vector2.ONE)
	var recess := outer.grow(-1.0)
	var cap := recess.grow(-1.0)
	if depressed:
		cap.position.y += 1.0
		cap.size.y -= 1.0
	var label_area := cap
	var lamp_rect := Rect2()
	if lamp:
		var lamp_width := minf(24.0, cap.size.x - 6.0)
		lamp_rect = Rect2(Vector2(cap.get_center().x - lamp_width * 0.5, cap.position.y + 1.0), Vector2(lamp_width, 2.0))
		label_area.position.y += 4.0
		label_area.size.y -= 4.0
	return {"outer":outer, "recess":recess, "cap":cap, "label":label_area, "lamp":lamp_rect}

# Compact optical profile only. Full-size reference caps keep their bevels.
static func compact_cap_inks(palette_id: String, mode: int, lamp: bool, indicator_on: bool) -> Dictionary:
	var bg := P.color(palette_id,"background")
	var border := P.color(palette_id,"border")
	var disabled := mode == BaseButton.DRAW_DISABLED
	var depressed := mode == BaseButton.DRAW_PRESSED or mode == BaseButton.DRAW_HOVER_PRESSED
	var hover := mode == BaseButton.DRAW_HOVER or mode == BaseButton.DRAW_HOVER_PRESSED
	var face := P.color(palette_id,"active_bg" if hover else "panel_alt")
	if disabled:
		face = bg.lerp(face,0.4)
	face = face.lerp(bg,0.12 if depressed else 0.04)
	var rim := bg.lerp(border,0.48 if disabled else 0.85)
	var recess_edge := bg.lerp(border,0.18 if disabled else 0.40)
	var highlight := face.lerp(border,0.30) if disabled else face.lerp(P.color(palette_id,"border_bright"),0.62 if hover or depressed else 0.48)
	var shadow := bg.lerp(border,0.45) if bg.get_luminance()>0.5 else bg.darkened(0.35)
	var ink := P.color(palette_id,"muted" if disabled and not (lamp and indicator_on) else "text_bright")
	var lamp_ink := P.color(palette_id,"accent") if indicator_on else face.lerp(border,0.23)
	return {"rim":rim,"recess_edge":recess_edge,"highlight":highlight,"shadow":shadow,"face":face,"ink":ink,"lamp":lamp_ink}

# The same compact native painter serves an individual cap and a disjoint
# authored bank. Plans carry positions in the caller's coordinate space.
static func compact_button_plan(rect: Rect2, caption: String, palette_id: String, font: Font, fs: int, mode: int, lamp: bool, indicator_on: bool, focused: bool) -> Dictionary:
	if rect.size.x < 16.0 or rect.size.y < 16.0:
		return {}
	var depressed := mode == BaseButton.DRAW_PRESSED or mode == BaseButton.DRAW_HOVER_PRESSED
	var layout := compact_button_layout(rect.size,lamp,depressed)
	for field in ["outer","recess","cap","label","lamp"]:
		var part: Rect2 = layout[field]
		part.position += rect.position
		layout[field] = part
	var label_area: Rect2 = layout.label
	while fs > 9 and (font.get_height(fs) > label_area.size.y or font.get_string_size(caption,HORIZONTAL_ALIGNMENT_LEFT,-1,fs).x > label_area.size.x-2.0):
		fs -= 1
	var baseline := label_area.position.y+(label_area.size.y-font.get_height(fs))*0.5+font.get_ascent(fs)
	return {"rect":rect,"layout":layout,"inks":compact_cap_inks(palette_id,mode,lamp,indicator_on),"bg":P.color(palette_id,"background"),"focus_ink":P.color(palette_id,"accent"),"depressed":depressed,"lamp":lamp,"indicator_on":indicator_on,"focused":focused,"caption":caption,"pixels":fs,"baseline":baseline}

# Single ordered source for the native and prepared compact cap paths.
# Filled rects and width-one non-AA outlines/lines only. The selected
# lamp's native negative-width hairline is a deliberate batch barrier.
static func compact_geometry_source(plan: Dictionary) -> Array:
	var layout: Dictionary = plan.layout
	var inks: Dictionary = plan.inks
	var outer: Rect2 = layout.outer
	var recess: Rect2 = layout.recess
	var cap: Rect2 = layout.cap
	var hi: Color = inks.shadow if plan.depressed else inks.highlight
	var lo: Color = inks.highlight if plan.depressed else inks.shadow
	var source: Array = [
		["fill",outer,plan.bg],
		["outline",outer,inks.rim],
		["fill",recess,inks.shadow],
		["outline",recess,inks.recess_edge],
		["fill",cap,inks.face],
		["line",cap.position,Vector2(cap.end.x,cap.position.y),hi],
		["line",cap.position,Vector2(cap.position.x,cap.end.y),hi],
		["line",Vector2(cap.position.x,cap.end.y),cap.end,lo],
		["line",Vector2(cap.end.x,cap.position.y),cap.end,lo]]
	if plan.lamp:
		var lamp_rect: Rect2 = layout.lamp
		var lamp_ink: Color = inks.lamp
		source.append_array([["fill",lamp_rect.grow(1.0),inks.shadow],["outline",lamp_rect.grow(0.5),inks.rim],["fill",lamp_rect,lamp_ink]])
		if plan.indicator_on:
			source.append(["hairline",lamp_rect.position+Vector2(1,0),Vector2(lamp_rect.end.x-1,lamp_rect.position.y),lamp_ink.lightened(0.35)])
	return source

static func _native_cap_command(target: CanvasItem, command: Array) -> void:
	match command[0]:
		"fill": target.draw_rect(command[1],command[2])
		"outline": target.draw_rect(command[1],command[2],false,1.0)
		"hairline_outline": target.draw_rect(command[1],command[2],false)
		"line": target.draw_line(command[1],command[2],command[3],1.0)
		"hairline": target.draw_line(command[1],command[2],command[3])

static func draw_compact_geometry(target: CanvasItem, plan: Dictionary) -> void:
	for command in compact_geometry_source(plan):
		_native_cap_command(target,command)

# Narrow non-AA opaque geometry, not a general tessellator. The rectangle
# ring has the same half-width mitered coverage as the pinned engine's
# closed rectangular polyline. Axis-aligned lines have butt ends.
static func _cap_quad(points: PackedVector2Array, colors: PackedColorArray, indices: PackedInt32Array, a: Vector2, b: Vector2, c: Vector2, d: Vector2, ink: Color) -> void:
	var base := points.size()
	points.append_array(PackedVector2Array([a,b,c,d]))
	colors.append_array(PackedColorArray([ink,ink,ink,ink]))
	indices.append_array(PackedInt32Array([base,base+1,base+2,base+3,base,base+2]))

static func _cap_fill(points: PackedVector2Array, colors: PackedColorArray, indices: PackedInt32Array, rect: Rect2, ink: Color) -> void:
	_cap_quad(points,colors,indices,rect.position,Vector2(rect.position.x,rect.end.y),rect.end,Vector2(rect.end.x,rect.position.y),ink)

static func _cap_outline(points: PackedVector2Array, colors: PackedColorArray, indices: PackedInt32Array, rect: Rect2, ink: Color) -> void:
	var outer := rect.grow(0.5)
	var inner := rect.grow(-0.5)
	if not inner.has_area():
		_cap_fill(points,colors,indices,outer,ink)
		return
	var corners := [outer.position,Vector2(outer.end.x,outer.position.y),outer.end,Vector2(outer.position.x,outer.end.y)]
	var inset := [inner.position,Vector2(inner.end.x,inner.position.y),inner.end,Vector2(inner.position.x,inner.end.y)]
	for edge in range(4):
		var next := (edge+1)%4
		_cap_quad(points,colors,indices,corners[edge],inset[edge],inset[next],corners[next],ink)

static func _cap_eligible(command: Array) -> bool:
	if command[0] in ["fill","outline"]:
		var rect: Rect2 = command[1]
		var ink: Color = command[2]
		return rect.position.is_finite() and rect.size.is_finite() and rect.has_area() and ink.a == 1.0
	if command[0] == "line":
		var a: Vector2 = command[1]
		var b: Vector2 = command[2]
		var ink: Color = command[3]
		return a.is_finite() and b.is_finite() and a != b and (a.x == b.x or a.y == b.y) and ink.a == 1.0
	return false

static func prepare_compact_geometry(source: Array) -> Array:
	var output: Array = []
	var points := PackedVector2Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	for command in source:
		if not _cap_eligible(command):
			if not indices.is_empty():
				output.append(["triangles",indices,points,colors])
				points = PackedVector2Array()
				colors = PackedColorArray()
				indices = PackedInt32Array()
			output.append(command)
			continue
		match command[0]:
			"fill": _cap_fill(points,colors,indices,command[1],command[2])
			"outline": _cap_outline(points,colors,indices,command[1],command[2])
			"line":
				var a: Vector2 = command[1]
				var b: Vector2 = command[2]
				var edge := (a-b).orthogonal().normalized()*0.5
				_cap_quad(points,colors,indices,a+edge,a-edge,b-edge,b+edge,command[3])
	if not indices.is_empty():
		output.append(["triangles",indices,points,colors])
	return output

# Same guarded Compatibility projection as the earlier rendering research.
# Native geometry is available under every unsupported environment.
static func compact_geometry_supported(target: CanvasItem) -> bool:
	var viewport := target.get_viewport()
	var window := viewport as Window
	if window == null or window != target.get_tree().root or DisplayServer.get_name() == "headless" or Engine.is_embedded_in_editor() or window.is_embedded() or window.content_scale_mode != Window.CONTENT_SCALE_MODE_CANVAS_ITEMS or viewport.msaa_2d != Viewport.MSAA_DISABLED or viewport.is_snap_2d_transforms_to_pixel_enabled() or viewport.is_snap_2d_vertices_to_pixel_enabled() or RenderingServer.get_current_rendering_method() != "gl_compatibility":
		return false
	var screen := viewport.get_final_transform()*target.get_global_transform_with_canvas()
	return screen.x.is_finite() and screen.y.is_finite() and screen.origin.is_finite() and screen.x.x > 0.0 and screen.y.y > 0.0 and is_zero_approx(screen.x.y) and is_zero_approx(screen.y.x)

static func replay_compact_geometry(target: CanvasItem, commands: Array) -> void:
	for command in commands:
		if command[0] == "triangles":
			RenderingServer.canvas_item_add_triangle_array(target.get_canvas_item(),command[1],command[2],command[3])
		else:
			_native_cap_command(target,command)

# A narrow skin replay over the same ordered source as native painting.
# Negative-width closed borders remain native line strips. Consecutive
# opaque negative-width lines retain their endpoints/ink in a native
# PRIMITIVE_LINES list; they never become logical-width quads.
static func draw_ordered_skin(target: CanvasItem, source: Array, prepared: bool = false) -> void:
	if not prepared or not compact_geometry_supported(target):
		for command in source:
			_native_cap_command(target,command)
		return
	var points := PackedVector2Array()
	var colors := PackedColorArray()
	for command in prepare_compact_geometry(source):
		if command[0] == "hairline":
			var ink: Color = command[3]
			var start_point: Vector2 = command[1]
			var end_point: Vector2 = command[2]
			if ink.a == 1.0 and start_point.is_finite() and end_point.is_finite():
				points.append(start_point)
				points.append(end_point)
				colors.append(ink)
				continue
		if not points.is_empty():
			_draw_skin_hairlines(target,points,colors)
			points.clear()
			colors.clear()
		if command[0] == "triangles":
			RenderingServer.canvas_item_add_triangle_array(target.get_canvas_item(),command[1],command[2],command[3])
		else:
			_native_cap_command(target,command)
	if not points.is_empty():
		_draw_skin_hairlines(target,points,colors)

static func _draw_skin_hairlines(target: CanvasItem, points: PackedVector2Array, colors: PackedColorArray) -> void:
	if colors.size() == 1:
		target.draw_line(points[0],points[1],colors[0])
	else:
		target.draw_multiline_colors(points,colors,-1.0,false)

static func draw_compact_caption(target: CanvasItem, plan: Dictionary, font: Font) -> void:
	var label_area: Rect2 = plan.layout.label
	target.draw_string(font,Vector2(label_area.position.x+1.0,plan.baseline),plan.caption,HORIZONTAL_ALIGNMENT_CENTER,label_area.size.x-2.0,plan.pixels,plan.inks.ink)
	if plan.focused:
		var outer: Rect2 = plan.layout.outer
		target.draw_rect(outer.grow(-2.0),plan.focus_ink,false,1.0)

# The antenna banks have authored, separated rectangles. Keep every cap's
# native primitive order; only move its lettering past disjoint caps.
# A one-unit guard covers native hairlines and the clipped text allocation.
# If geometry overlaps, replay each cap in its original local order.
static func compact_bank_disjoint(plans: Array) -> bool:
	for i in range(plans.size()):
		var first: Rect2 = plans[i].rect
		for j in range(i+1,plans.size()):
			var second: Rect2 = plans[j].rect
			if first.grow(1.0).intersects(second.grow(1.0)):
				return false
	return true

static func draw_compact_bank(target: CanvasItem, plans: Array, font: Font, prepared: bool = false) -> void:
	if not compact_bank_disjoint(plans):
		for plan in plans:
			draw_compact_geometry(target,plan)
			draw_compact_caption(target,plan,font)
		return
	var sizes: Array[int] = []
	var source: Array = []
	var use_prepared := prepared and compact_geometry_supported(target)
	for plan in plans:
		if use_prepared:
			source.append_array(compact_geometry_source(plan))
		else:
			draw_compact_geometry(target,plan)
		var pixels: int = plan.pixels
		if pixels not in sizes:
			sizes.append(pixels)
	if use_prepared:
		replay_compact_geometry(target,prepare_compact_geometry(source))
	for pixels in sizes:
		for plan in plans:
			if plan.pixels == pixels:
				draw_compact_caption(target,plan,font)

# Panel cap pilot: consolidate all compatible opaque runs before the
# native suffix hairlines, but only across disjoint unit-scale footprints.
# Preserve each cap's original ordered geometry and native caption painter.
static func panel_cap_phases(plans: Array) -> Array:
	if not compact_bank_disjoint(plans):
		return []
	var phases: Array = [[],[]]
	var font := P.technical_font()
	for plan in plans:
		var rect: Rect2 = plan.rect
		var pixels: int = plan.pixels
		if float(plan.baseline)-font.get_ascent(pixels) < rect.position.y or float(plan.baseline)+font.get_descent(pixels) > rect.end.y:
			return []
		var suffix := false
		for command in compact_geometry_source(plan):
			if command[0] == "hairline":
				suffix = true
				phases[1].append(command)
			elif suffix or not _cap_eligible(command):
				return []
			else:
				phases[0].append(command)
	return phases

static func draw_panel_cap_bank(target: CanvasItem, plans: Array, font: Font) -> void:
	var phases := panel_cap_phases(plans) if compact_matrix_supported(target) else []
	if phases.is_empty():
		draw_compact_bank(target,plans,font,true)
		return
	for phase in phases:
		draw_ordered_skin(target,phase,true)
	var sizes: Array[int] = []
	for plan in plans:
		if int(plan.pixels) not in sizes:
			sizes.append(int(plan.pixels))
	for pixels in sizes:
		for plan in plans:
			if int(plan.pixels) == pixels:
				draw_compact_caption(target,plan,font)

static func draw_button(target: CanvasItem, rect: Rect2, caption: String, palette_id: String, font: Font, fs: int, mode: int, lamp: bool = false, indicator_on: bool = false, focused: bool = false, base_transform: Transform2D = Transform2D.IDENTITY, compact: bool = false) -> void:
	var extent := rect.size
	if extent.x < 16.0 or extent.y < 16.0:
		return
	target.draw_set_transform_matrix(base_transform * Transform2D(0.0, rect.position))
	if compact:
		var plan := compact_button_plan(Rect2(Vector2.ZERO,extent),caption,palette_id,font,fs,mode,lamp,indicator_on,focused)
		draw_compact_geometry(target,plan)
		draw_compact_caption(target,plan,font)
		target.draw_set_transform_matrix(base_transform)
		return
	var depressed := mode == BaseButton.DRAW_PRESSED or mode == BaseButton.DRAW_HOVER_PRESSED
	var unavailable := mode == BaseButton.DRAW_DISABLED
	var bg := P.color(palette_id, "background")
	var rim := P.color(palette_id, "border")
	var light := P.color(palette_id, "border_bright")
	var dark := bg.darkened(0.55)
	var face := P.color(palette_id, "panel_alt")
	if mode == BaseButton.DRAW_HOVER or mode == BaseButton.DRAW_HOVER_PRESSED:
		face = P.color(palette_id, "active_bg")
	if unavailable:
		face = bg.lerp(face, 0.4)
		light = rim
	var outer := Rect2(Vector2(0.5, 0.5), extent - Vector2.ONE)
	var recess := outer.grow(-3.0)
	var cap := recess.grow(-3.0)
	var bevel := 2.0
	if depressed:
		cap.position.y += 1.0
		cap.size.y -= 1.0
	face = face.lerp(bg, 0.12 if depressed else 0.04)
	target.draw_rect(outer, bg)
	target.draw_rect(outer, rim, false, 1.0)
	target.draw_rect(recess, dark)
	target.draw_rect(recess, rim, false, 1.0)
	target.draw_rect(cap, face)
	var hi := dark if depressed else light
	var lo := light if depressed else dark
	target.draw_line(cap.position, Vector2(cap.end.x, cap.position.y), hi, bevel)
	target.draw_line(cap.position, Vector2(cap.position.x, cap.end.y), hi, bevel)
	target.draw_line(Vector2(cap.position.x, cap.end.y), cap.end, lo, bevel)
	target.draw_line(Vector2(cap.end.x, cap.position.y), cap.end, lo, bevel)
	target.draw_rect(cap.grow(-2.0), face.lerp(rim, 0.35), false, 1.0)
	var ink := P.color(palette_id, "muted" if unavailable else "text_bright")
	var label_area := cap
	if lamp:
		var lamp_width := 38.0
		var lamp_rect := Rect2(Vector2(cap.get_center().x - lamp_width * 0.5, cap.position.y + 4.0), Vector2(lamp_width, 4.0))
		var lamp_color := P.color(palette_id, "accent") if indicator_on else face.lerp(rim, 0.23)
		target.draw_rect(lamp_rect.grow(2.0), dark)
		target.draw_rect(lamp_rect.grow(1.0), rim, false, 1.0)
		target.draw_rect(lamp_rect, lamp_color)
		if indicator_on:
			target.draw_line(lamp_rect.position + Vector2(1, 0), Vector2(lamp_rect.end.x - 1, lamp_rect.position.y), lamp_color.lightened(0.35))
		label_area.position.y += 13.0
		label_area.size.y -= 15.0
	var baseline := label_area.position.y + (label_area.size.y - font.get_height(fs)) * 0.5 + font.get_ascent(fs)
	target.draw_string(font, Vector2(0.0, baseline), caption, HORIZONTAL_ALIGNMENT_CENTER, extent.x, fs, ink)
	if focused:
		target.draw_rect(outer.grow(-2.0), P.color(palette_id, "accent"), false, 1.0)
	target.draw_set_transform_matrix(base_transform)

static func draw_centered_label(target: CanvasItem, rect: Rect2, legend: String, ink: Color, fs: int = 14) -> void:
	var font := P.technical_font()
	var baseline := rect.position.y + (rect.size.y - font.get_height(fs)) * 0.5 + font.get_ascent(fs)
	target.draw_string(font, Vector2(rect.position.x, baseline), legend, HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, fs, ink)

# Identification is printed; state/context are observed, not command lamps.
# The same native selection surface owns all hit testing.
static func faceplate_layout(extent: Vector2, rack: bool, split_context: bool = false) -> Dictionary:
	var inner := Rect2(Vector2(5,2),extent-Vector2(7,4))
	var identity := Rect2(inner.position,Vector2(inner.size.x,13))
	var status_face := Rect2(inner.position+Vector2(0,14),Vector2(inner.size.x,inner.size.y-14))
	var context := Rect2(inner.position+Vector2(0,16),Vector2(inner.size.x,inner.size.y-16))
	var state: Rect2
	if rack:
		# One flat plate with a printed ID and a single separating rule.
		# No second boxed module inside the already narrow rack plate.
		state = Rect2(inner.position+Vector2(0,14),Vector2(inner.size.x,12))
		context = Rect2(inner.position+Vector2(0,27),Vector2(inner.size.x,inner.size.y-27))
	else:
		# A fixed right-mounted well sized for the longest operational
		# legend, not the whole remaining width. IDs retain the left field.
		var well_width := minf(104.0,inner.size.x*0.5)
		status_face = Rect2(Vector2(inner.end.x-well_width,inner.position.y),Vector2(well_width,15))
		identity.size.x = status_face.position.x-inner.position.x-4.0
		if split_context:
			context.size.x = identity.size.x
		state = status_face.grow(-1.0)
	var state_text := state
	state_text.size.x -= 5.0
	var marker := Rect2(state_text.end.x+1,state_text.get_center().y-2,3,4)
	if not rack:
		# Match the right marker gutter on the left so the legend is
		# centered on the physical well rather than pulled off-center.
		state_text.position.x += 5.0
		state_text.size.x -= 5.0
	return {"identity":identity,"state":state,"state_text":state_text,"state_marker":marker,"state_alignment":HORIZONTAL_ALIGNMENT_LEFT if rack else HORIZONTAL_ALIGNMENT_CENTER,"context":context,"status_face":status_face,"recessed":not rack,"selection":Rect2(1,2,2,extent.y-4)}

static func faceplate_text_x(area: Rect2, fitted_width: float, alignment: HorizontalAlignment) -> float:
	if alignment == HORIZONTAL_ALIGNMENT_CENTER:
		return area.get_center().x-fitted_width*0.5
	if alignment == HORIZONTAL_ALIGNMENT_RIGHT:
		return area.end.x-fitted_width
	return area.position.x

static func _faceplate_text(target: CanvasItem, area: Rect2, value: String, ink: Color, fs: int, alignment: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT, direct: bool = false) -> void:
	if value.is_empty() or not area.has_area():
		return
	var font := P.technical_font()
	var width := font.get_string_size(value,HORIZONTAL_ALIGNMENT_LEFT,-1,fs).x
	while fs > 9 and (width > area.size.x or font.get_height(fs) > area.size.y):
		fs -= 1
		width = font.get_string_size(value,HORIZONTAL_ALIGNMENT_LEFT,-1,fs).x
	var fit := minf(1.0,area.size.x/maxf(1.0,width))
	var baseline := area.position.y+(area.size.y-font.get_height(fs))*0.5+font.get_ascent(fs)
	var x := faceplate_text_x(area,width*fit,alignment)
	if direct and fit == 1.0:
		target.draw_string(font,Vector2(x,baseline),value,HORIZONTAL_ALIGNMENT_LEFT,-1,fs,ink)
		return
	target.draw_set_transform_matrix(Transform2D(0.0,Vector2(fit,1),0.0,Vector2(x,baseline)))
	target.draw_string(font,Vector2.ZERO,value,HORIZONTAL_ALIGNMENT_LEFT,-1,fs,ink)
	target.draw_set_transform_matrix(Transform2D.IDENTITY)

# Plans preserve the single-component source, including physical-pixel
# outline strips and exact native text fit. Translation is caller-owned.
static func faceplate_plan(rect: Rect2, rack: bool, identity: String, state: String, context: String, palette_id: String, state_role: String, context_ink: Color, selected: bool, mode: int, split_context: bool = false) -> Dictionary:
	var layout := faceplate_layout(rect.size,rack,split_context)
	var frame := rect
	for field in ["identity","state","state_text","state_marker","context","status_face","selection"]:
		var area: Rect2 = layout[field]
		area.position += rect.position
		layout[field] = area
	var edge := P.color(palette_id,"border")
	var panel := P.color(palette_id,"panel")
	var accent := P.color(palette_id,"accent")
	var active := mode == BaseButton.DRAW_PRESSED or mode == BaseButton.DRAW_HOVER_PRESSED
	var hover := mode == BaseButton.DRAW_HOVER or active
	var disabled := mode == BaseButton.DRAW_DISABLED
	var source: Array = [["fill",frame,panel.lerp(P.color(palette_id,"panel_alt"),0.55 if active else (0.25 if hover else 0.0))],
		["hairline_outline",frame,accent if selected else (P.color(palette_id,"border_bright") if hover and not disabled else edge)]]
	if selected:
		source.append(["fill",layout.selection,accent])
	var well: Rect2 = layout.status_face
	if layout.recessed:
		source.append(["fill",well,P.color(palette_id,"background").lerp(panel,0.2)])
		source.append(["hairline_outline",well,edge])
	else:
		# Quiet rule only: selection perimeter, ID and legends share one plate.
		source.append(["hairline",Vector2(well.position.x,well.position.y-0.5),Vector2(well.end.x,well.position.y-0.5),edge.lerp(panel,0.3)])
	var state_ink := P.color(palette_id,state_role)
	var secondary_ink := P.color(palette_id,"muted") if rack and context in ["FREE","UNAVAILABLE"] else context_ink
	return {"rect":rect,"layout":layout,"source":source,"rack":rack,"identity":identity,"state":"["+state+"]","context":context,"identity_ink":P.color(palette_id,"text_bright"),"state_ink":state_ink,"context_ink":secondary_ink}

static func _faceplate_identity(target: CanvasItem, plan: Dictionary, direct: bool) -> void:
	_faceplate_text(target,plan.layout.identity,plan.identity,plan.identity_ink,11,HORIZONTAL_ALIGNMENT_LEFT,direct)

static func _faceplate_state(target: CanvasItem, plan: Dictionary, direct: bool) -> void:
	_faceplate_text(target,plan.layout.state_text,plan.state,plan.state_ink,10 if plan.rack else 11,plan.layout.state_alignment,direct)

static func _faceplate_context(target: CanvasItem, plan: Dictionary, direct: bool) -> void:
	_faceplate_text(target,plan.layout.context,plan.context,plan.context_ink,10 if plan.rack else 11,HORIZONTAL_ALIGNMENT_LEFT,direct)

static func _draw_faceplate_plan(target: CanvasItem, plan: Dictionary, prepared: bool) -> void:
	draw_ordered_skin(target,plan.source,prepared)
	_faceplate_identity(target,plan,prepared)
	_faceplate_state(target,plan,prepared)
	target.draw_rect(plan.layout.state_marker,plan.state_ink)
	_faceplate_context(target,plan,prepared)

static func draw_faceplate(target: CanvasItem, extent: Vector2, rack: bool, identity: String, state: String, context: String, palette_id: String, state_role: String, context_ink: Color, selected: bool, mode: int, prepared: bool = false, split_context: bool = false) -> void:
	var plan := faceplate_plan(Rect2(Vector2.ZERO,extent),rack,identity,state,context,palette_id,state_role,context_ink,selected,mode,split_context)
	_draw_faceplate_plan(target,plan,prepared and compact_geometry_supported(target))

# Cross-component reordering is restricted to disjoint authored plates.
# Preserve each plate's source order: face, perimeter, inset fills, lip.
static func faceplate_bank_phases(plans: Array) -> Array:
	if not compact_bank_disjoint(plans):
		return []
	var phases: Array = [[],[],[],[]]
	var font := P.technical_font()
	for plan in plans:
		var rect: Rect2 = plan.rect
		for field in ["identity","state_text","context"]:
			var area: Rect2 = plan.layout[field]
			var value: String = plan.state if field == "state_text" else plan[field]
			if value.is_empty():
				continue
			var fs := 11 if field == "identity" or not plan.rack else 10
			while fs > 9 and (font.get_string_size(value,HORIZONTAL_ALIGNMENT_LEFT,-1,fs).x > area.size.x or font.get_height(fs) > area.size.y):
				fs -= 1
			# The original painter may vertically overhang a small field;
			# only group if the font metric envelope stays in its plate.
			var half_height := font.get_height(fs)*0.5
			if area.get_center().y-half_height < rect.position.y or area.get_center().y+half_height > rect.end.y:
				return []
		var source: Array = plan.source
		if source.size() < 3 or source[0][0] != "fill" or source[1][0] != "hairline_outline" or source[-1][0] not in ["hairline_outline","hairline"]:
			return []
		phases[0].append(source[0])
		phases[1].append(source[1])
		for i in range(2,source.size()-1):
			if source[i][0] != "fill":
				return []
			phases[2].append(source[i])
		phases[3].append(source[-1])
	return phases

static func draw_faceplate_bank(target: CanvasItem, plans: Array) -> void:
	var phases := faceplate_bank_phases(plans) if compact_matrix_supported(target) else []
	if phases.is_empty():
		var prepared := compact_geometry_supported(target)
		for plan in plans:
			_draw_faceplate_plan(target,plan,prepared)
		return
	# Keep all native outline strips. Compatible opaque fills are grouped
	# by authored phase; glyphs retain native draw_string and exact fit.
	for phase in phases:
		draw_ordered_skin(target,phase,true)
	for plan in plans:
		_faceplate_identity(target,plan,true)
	for plan in plans:
		_faceplate_state(target,plan,true)
	# Preserve marker-after-state and context-after-marker for each plate.
	var markers: Array = []
	for plan in plans:
		markers.append(["fill",plan.layout.state_marker,plan.state_ink])
	draw_ordered_skin(target,markers,true)
	for plan in plans:
		_faceplate_context(target,plan,true)

# Printed equipment designation, not another command or status display.
static func draw_equipment_designation(target: CanvasItem, area: Rect2, kind: String, description: String, palette_id: String) -> void:
	var badge := Rect2(area.position,Vector2(27,area.size.y))
	var edge := P.color(palette_id,"border")
	target.draw_rect(badge,P.color(palette_id,"panel"))
	target.draw_rect(badge,edge,false,1.0)
	_faceplate_text(target,badge.grow(-1),kind,P.color(palette_id,"text"),10,HORIZONTAL_ALIGNMENT_CENTER)
	var legend := Rect2(area.position+Vector2(32,0),Vector2(area.size.x-32,area.size.y))
	_faceplate_text(target,legend,description,P.color(palette_id,"muted"),10)
	var width := P.technical_font().get_string_size(description,HORIZONTAL_ALIGNMENT_LEFT,-1,10).x
	var start := legend.position.x+width+5.0
	if start < area.end.x-3.0:
		target.draw_line(Vector2(start,area.get_center().y),Vector2(area.end.x,area.get_center().y),edge.lerp(P.color(palette_id,"background"),0.35))

# A compact unframed marker and legend share the same semantic ink.
static func local_status_layout(area: Rect2) -> Dictionary:
	return {"marker":Rect2(area.position+Vector2(0,area.size.y*0.5-2),Vector2(3,4)),"text":Rect2(area.position+Vector2(5,0),Vector2(area.size.x-5,area.size.y))}

static func draw_local_status(target: CanvasItem, area: Rect2, caption: String, palette_id: String, role: String) -> void:
	var layout := local_status_layout(area)
	var ink := P.color(palette_id,role)
	target.draw_rect(layout.marker,ink)
	_faceplate_text(target,layout.text,caption,ink,10)

# A single arrow geometry for both the live retained glyph and its key.
static func draw_route_arrow(target: CanvasItem, tip: Vector2, ink: Color) -> void:
	target.draw_polyline(PackedVector2Array([tip+Vector2(-5.0,2.6),tip,tip+Vector2(-5.0,-2.6)]),ink,1.7,true)

# Shallow recess preserves a readable single-line legend in dense matrices.
static func compact_annunciator_layout(rect: Rect2) -> Dictionary:
	var socket := rect.grow(-1.0)
	var lens := socket.grow(-1.0)
	# Symmetric clearance keeps the legend centered on the physical lens
	# in every state, including unlit spares. The right gutter alone carries
	# the state glyph; the matching left gutter is deliberately empty.
	var label := Rect2(lens.position + Vector2(7,1), lens.size - Vector2(14,2))
	var marker := Rect2(Vector2(lens.end.x-6.5, label.position.y), Vector2(6,label.size.y))
	return {"socket":socket, "lens":lens, "label":label, "marker":marker}

# The pilot matrix keeps two columns and five rows. A one-unit reduction
# in lens height preserves two-unit row gaps and frees the footer legend.
static func compact_matrix_cell(index: int) -> Rect2:
	return Rect2(4+floori(float(index)/5.0)*75,17+(index%5)*20,73,18)

static func compact_matrix_legend_rect() -> Rect2:
	return Rect2(4,117,148,13)

static func compact_annunciator_inks(palette_id: String, role: String, stale: bool, reserved: bool = false) -> Dictionary:
	var bg := P.color(palette_id,"background")
	var border := P.color(palette_id,"border")
	var on := not reserved and not role.is_empty() and not stale
	var unresolved := not reserved and not role.is_empty() and stale
	var face := P.color(palette_id,role) if on else P.color(palette_id,"panel_alt")
	var rim := P.color(palette_id,role) if unresolved else border
	var ink := P.color(palette_id,role) if unresolved else P.color(palette_id,"muted").lerp(P.color(palette_id,"text"),0.45)
	if reserved:
		face = bg.lerp(face,0.48)
		rim = bg.lerp(border,0.60)
		ink = P.color(palette_id,"muted").lerp(face,0.22)
	elif on:
		ink = Color("#101810") if face.get_luminance()>0.35 else Color("#fff9eb")
	var highlight := face.lightened(0.35) if on else rim.lerp(face,0.65)
	return {"face":face,"rim":rim,"ink":ink,"highlight":highlight,"on":on,"unresolved":unresolved}

static func draw_annunciator(target: CanvasItem, rect: Rect2, legend: String, palette_id: String, role: String, fs: int = 14, compact: bool = false, stale: bool = false, reserved: bool = false) -> void:
	if compact:
		_draw_compact_annunciator(target, rect, legend, palette_id, role, fs, stale, reserved)
		return
	var bg := P.color(palette_id, "background")
	target.draw_rect(rect, P.color(palette_id, "border"), false, 1.0)
	var socket := rect.grow(-3.0)
	target.draw_rect(socket, bg.darkened(0.4))
	var lens_rect := socket.grow(-2.0)
	var on := role != ""
	var face := P.color(palette_id, role) if on else P.color(palette_id, "panel_alt")
	var ink := P.color(palette_id, "muted")
	if on:
		ink = Color("#101810") if face.get_luminance() > 0.35 else Color("#fff9eb")
	target.draw_rect(lens_rect, face)
	target.draw_line(lens_rect.position + Vector2(2, 2), Vector2(lens_rect.end.x - 2, lens_rect.position.y + 2), face.lightened(0.35) if on else P.color(palette_id, "border").lerp(face, 0.65), 2.0)
	draw_centered_label(target, lens_rect, legend, ink, fs)

# One plan for both the production matrix and the individual workshop lens.
static func compact_annunciator_plan(rect: Rect2, legend: String, palette_id: String, role: String, fs: int, stale: bool, reserved: bool) -> Dictionary:
	var layout := compact_annunciator_layout(rect)
	var lens: Rect2 = layout.lens
	var inks := compact_annunciator_inks(palette_id,role,stale,reserved)
	var bg := P.color(palette_id,"background")
	var source: Array = [["fill",rect,bg],
		["hairline_outline",rect,inks.rim],
		["fill",layout.socket,bg.darkened(0.4)],
		["fill",lens,inks.face],
		["hairline",lens.position+Vector2(1,0.5),Vector2(lens.end.x-1,lens.position.y+0.5),inks.highlight]]
	return {"rect":rect,"source":source,"layout":layout,"inks":inks,"legend":legend,"pixels":fs}

static func _draw_annunciator_caption(target: CanvasItem, plan: Dictionary) -> void:
	var inks: Dictionary = plan.inks
	draw_centered_label(target,plan.layout.label,plan.legend,inks.ink,plan.pixels)
	if inks.on or inks.unresolved:
		draw_centered_label(target,plan.layout.marker,"?" if inks.unresolved else "!",inks.ink,plan.pixels)

static func _draw_compact_annunciator(target: CanvasItem, rect: Rect2, legend: String, palette_id: String, role: String, fs: int, stale: bool, reserved: bool) -> void:
	var plan := compact_annunciator_plan(rect,legend,palette_id,role,fs,stale,reserved)
	draw_ordered_skin(target,plan.source)
	_draw_annunciator_caption(target,plan)

# Move corresponding paint stages across disjoint authored cells only.
# Keep the original intra-cell order and native closed rim line strips.
# At least unit physical scale is required for the one-unit clearance guard.
static func compact_annunciator_phases(plans: Array) -> Array:
	if not compact_bank_disjoint(plans):
		return []
	var phases: Array = [[],[],[],[]]
	for plan in plans:
		var source: Array = plan.source
		phases[0].append(source[0])
		phases[1].append(source[1])
		phases[2].append(source[2])
		phases[2].append(source[3])
		phases[3].append(source[4])
	return phases

static func compact_matrix_supported(target: CanvasItem) -> bool:
	if not compact_geometry_supported(target):
		return false
	var screen := target.get_viewport().get_final_transform()*target.get_global_transform_with_canvas()
	return screen.x.x >= 1.0 and screen.y.y >= 1.0

static func draw_compact_annunciator_bank(target: CanvasItem, plans: Array, prepared: bool = false) -> void:
	var phases := compact_annunciator_phases(plans) if prepared and compact_matrix_supported(target) else []
	if phases.is_empty():
		for plan in plans:
			draw_ordered_skin(target,plan.source)
			_draw_annunciator_caption(target,plan)
		return
	for phase in phases:
		draw_ordered_skin(target,phase,true)
	for plan in plans:
		_draw_annunciator_caption(target,plan)

# Quiet, recessed numeric window; no command affordance or illuminated rim.
# Preserve native one-width perimeter and physical hairline shadow/lip.
static func display_housing_source(rect: Rect2, palette_id: String) -> Array:
	var background := P.color(palette_id,"background")
	var edge := P.color(palette_id,"border")
	var face := background.darkened(0.05 if background.get_luminance()>0.5 else 0.4)
	var bezel := P.color(palette_id,"panel_alt").lerp(edge,0.18)
	var shadow := edge.lerp(face,0.65)
	var lip := edge.lerp(P.color(palette_id,"border_bright"),0.25)
	return [["fill",rect,bezel],["fill",rect.grow(-1.0),face],["outline",rect,edge],
		["hairline",rect.position+Vector2(1,rect.size.y-2),rect.position+Vector2(1,1),shadow],
		["hairline",rect.position+Vector2(1,1),Vector2(rect.end.x-2,rect.position.y+1),shadow],
		["hairline",rect.position+Vector2(1,rect.size.y-2),rect.end-Vector2(2,2),lip]]

static func draw_display_housing(target: CanvasItem, rect: Rect2, palette_id: String, prepared: bool = false) -> void:
	draw_ordered_skin(target,display_housing_source(rect,palette_id),prepared)

# One bounded authored bank of disjoint recessed windows. The source
# of each window is identical to draw_display_housing; no glyph changes.
static func display_housing_phases(plans: Array) -> Array:
	if not compact_bank_disjoint(plans):
		return []
	var phases: Array = [[],[]]
	for plan in plans:
		var rect: Rect2 = plan.rect
		if rect.size.x < 4.0 or rect.size.y < 4.0:
			return []
		var source := display_housing_source(rect,plan.palette)
		for i in range(3):
			if not _cap_eligible(source[i]):
				return []
			phases[0].append(source[i])
			phases[1].append(source[i+3])
	return phases

static func draw_display_housing_bank(target: CanvasItem, plans: Array) -> void:
	var phases := display_housing_phases(plans) if compact_matrix_supported(target) else []
	if phases.is_empty():
		for plan in plans:
			draw_display_housing(target,plan.rect,plan.palette,true)
		return
	for phase in phases:
		draw_ordered_skin(target,phase,true)

# value is normalized 0..1; unknown telemetry leaves all segments unlit.
static func draw_capacity(target: CanvasItem, track: Rect2, fraction: float, palette_id: String, known: bool = true, count: int = 20) -> void:
	if count <= 0 or track.size.x <= 0.0 or track.size.y <= 0.0:
		return
	var pitch := track.size.x / float(count)
	var filled := roundi(clampf(fraction, 0.0, 1.0) * count) if known else 0
	var on := P.color(palette_id, "accent")
	var off := P.color(palette_id, "panel_alt")
	var edge := P.color(palette_id, "border")
	for j in range(count):
		var segment := Rect2(track.position + Vector2(j * pitch, 0), Vector2(maxf(0.0, pitch - 2.0), track.size.y))
		target.draw_rect(segment, on if j < filled else off)
		target.draw_rect(segment, edge, false, 1.0)

# Completion is conservative, unlike the rounded capacity gauge above.
# A negative fraction is unavailable; a known zero is an unlit track.
static func progress_segment_count(fraction: float, count: int) -> int:
	if count <= 0 or fraction < 0.0:
		return -1
	if fraction >= 1.0:
		return count
	return mini(count-1,floori(fraction*float(count)))

# Integer logical boundaries, one-unit gaps and a shared one-unit rim.
# These compact tracks deliberately avoid individually outlined segments.
static func progress_segment_rect(track: Rect2, index: int, count: int) -> Rect2:
	var inner := track.grow(-1.0)
	var left := floorf(inner.size.x*float(index)/float(count))
	var right := floorf(inner.size.x*float(index+1)/float(count))
	return Rect2(inner.position+Vector2(left,0),Vector2(maxf(0.0,right-left-(1.0 if index<count-1 else 0.0)),inner.size.y))

static func draw_progress(target: CanvasItem, track: Rect2, fraction: float, palette_id: String, count: int) -> void:
	var filled := progress_segment_count(fraction,count)
	if filled < 0 or track.size.y <= 2.0 or track.size.x < float(count)*2.0+2.0:
		return
	var edge := P.color(palette_id,"border")
	var on := P.color(palette_id,"accent")
	var off := P.color(palette_id,"panel_alt")
	target.draw_rect(track,P.color(palette_id,"background"))
	for index in range(count):
		target.draw_rect(progress_segment_rect(track,index,count),on if index<filled else off)
	target.draw_rect(track,edge,false,1.0)

# Signed fraction -1..1, centered zero. Unknown telemetry leaves track empty.
static func draw_bipolar(target: CanvasItem, track: Rect2, fraction: float, palette_id: String, known: bool = true) -> void:
	target.draw_rect(track, P.color(palette_id, "panel_alt"))
	target.draw_rect(track, P.color(palette_id, "border"), false, 1.0)
	var mid := track.get_center().x
	if known:
		var delta := clampf(fraction, -1.0, 1.0) * track.size.x * 0.5
		target.draw_rect(Rect2(minf(mid, mid + delta), track.position.y + 2, absf(delta), maxf(0.0, track.size.y - 4.0)), P.color(palette_id, "accent"))
	target.draw_line(Vector2(mid, track.position.y - 4), Vector2(mid, track.end.y + 4), P.color(palette_id, "text_bright"))

# Compact shell command cap; separate from 44/56 px full-size geometry.
# Optional side shoulders are reserved for the maintenance-specific motif.
# The lamp is an explicit observed state, never inferred from pointer feedback.
static func draw_compact_button(target: CanvasItem, rect: Rect2, caption: String, palette_id: String, font: Font, fs: int, mode: int, second_line: String = "", lamp: bool = false, indicator_on: bool = false, shoulders: float = 0.0) -> void:
	if rect.size.x < 32 or rect.size.y < 28:
		return
	draw_compact_skin(target,rect,palette_id,mode,shoulders)
	draw_compact_foreground(target,rect,caption,palette_id,font,fs,mode,second_line,lamp,indicator_on,shoulders)

static func compact_cap(rect: Rect2, down: bool, shoulders: float) -> Rect2:
	var cap := rect.grow(-3.0)
	cap.position.x += shoulders
	cap.size.x -= 2.0 * shoulders
	if down:
		cap.position.y += 1.0
		cap.size.y -= 1.0
	return cap

static func draw_compact_skin(target: CanvasItem, rect: Rect2, palette_id: String, mode: int, shoulders: float = 0.0) -> void:
	if rect.size.x < 32 or rect.size.y < 28:
		return
	var unavailable := mode == BaseButton.DRAW_DISABLED
	var down := mode == BaseButton.DRAW_PRESSED or mode == BaseButton.DRAW_HOVER_PRESSED
	var hot := mode == BaseButton.DRAW_HOVER or mode == BaseButton.DRAW_HOVER_PRESSED
	var bg := P.color(palette_id, "background")
	var edge := P.color(palette_id, "border")
	var light := edge if unavailable else P.color(palette_id, "border_bright")
	var dark := bg.darkened(0.35)
	var face := P.color(palette_id, "active_bg" if hot else "panel_alt")
	if unavailable:
		face = bg.lerp(face, 0.4)
	elif down:
		face = face.lerp(bg, 0.18)
	target.draw_rect(rect, bg)
	target.draw_rect(rect, edge, false)
	var cap := compact_cap(rect,down,shoulders)
	target.draw_rect(cap, face)
	var hi := dark if down else light
	var lo := light if down else dark
	target.draw_line(cap.position, Vector2(cap.end.x, cap.position.y), hi)
	target.draw_line(cap.position, Vector2(cap.position.x, cap.end.y), hi)
	target.draw_line(Vector2(cap.position.x, cap.end.y), cap.end, lo)
	target.draw_line(Vector2(cap.end.x, cap.position.y), cap.end, lo)

static func draw_compact_foreground(target: CanvasItem, rect: Rect2, caption: String, palette_id: String, font: Font, fs: int, mode: int, second_line: String = "", lamp: bool = false, indicator_on: bool = false, shoulders: float = 0.0) -> void:
	if rect.size.x < 32 or rect.size.y < 28:
		return
	var unavailable := mode == BaseButton.DRAW_DISABLED
	var down := mode == BaseButton.DRAW_PRESSED or mode == BaseButton.DRAW_HOVER_PRESSED
	var hot := mode == BaseButton.DRAW_HOVER or mode == BaseButton.DRAW_HOVER_PRESSED
	var bg := P.color(palette_id, "background")
	var edge := P.color(palette_id, "border")
	var dark := bg.darkened(0.35)
	var face := P.color(palette_id, "active_bg" if hot else "panel_alt")
	if unavailable:
		face = bg.lerp(face, 0.4)
	elif down:
		face = face.lerp(bg, 0.18)
	var cap := compact_cap(rect,down,shoulders)
	var label_area := cap.grow(-2.0)
	if lamp:
		var lens := Rect2(Vector2(cap.get_center().x - 14.0, cap.position.y + 2.0), Vector2(28, 3))
		target.draw_rect(lens.grow(1.0), dark)
		target.draw_rect(lens, P.color(palette_id, "accent") if indicator_on and not unavailable else face.lerp(edge, 0.3))
		label_area.position.y += 6.0
		label_area.size.y -= 6.0
	var ink := P.color(palette_id, "muted" if unavailable else "text_bright")
	var baseline := label_area.get_center().y - font.get_height(fs) * 0.5 + font.get_ascent(fs)
	if second_line.is_empty():
		target.draw_string(font, Vector2(label_area.position.x, baseline), caption, HORIZONTAL_ALIGNMENT_CENTER, label_area.size.x, fs, ink)
	else:
		var pitch := float(fs + 1)
		target.draw_string(font, Vector2(label_area.position.x, baseline - pitch * 0.5), caption, HORIZONTAL_ALIGNMENT_CENTER, label_area.size.x, fs, ink)
		target.draw_string(font, Vector2(label_area.position.x, baseline + pitch * 0.5), second_line, HORIZONTAL_ALIGNMENT_CENTER, label_area.size.x, fs, ink)
