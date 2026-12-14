extends RefCounted
## Shared nominal capacity/medium presentation; no transport authority.
const Palettes = preload("res://ui/palettes.gd")
const InstrumentDraw = preload("res://ui/instrumentation/instrument_draw.gd")
const MEDIA := ["SAT","HF","VHF"]

static func segment_medium(segment: Dictionary) -> String:
	var kind: String = segment.get("kind","")
	if kind == "NATIVE":
		var id: String = segment.get("id","")
		for medium in MEDIA:
			if id.begins_with(medium + "-"):
				return medium
	elif kind == "X-LINK":
		return "SAT"
	elif kind in MEDIA:
		return kind
	return ""

static func states(route: Dictionary) -> Array:
	var detail: Dictionary = route.get("capacity_detail",{})
	var result: Array = [0,0,0]
	if int(detail.get("rate",0)) > 0:
		for segment in detail.get("segments",[]):
			var index := MEDIA.find(segment_medium(segment))
			if index >= 0:
				result[index] = 1
		for segment in detail.get("limiting",[]):
			var index := MEDIA.find(segment_medium(segment))
			if index >= 0:
				result[index] = 2
	return result

static func plans(extent: Vector2, values: Array, palette: String) -> Array:
	var result: Array = []
	var pitch := extent.x / 3.0
	for i in range(MEDIA.size()):
		var state: int = values[i]
		var rect := Rect2(float(i)*pitch,0,maxf(0.0,pitch-2.0),extent.y)
		var plan := InstrumentDraw.compact_annunciator_plan(rect,MEDIA[i],palette,"accent" if state == 2 else ("active_bg" if state == 1 else ""),10,false,false)
		if state == 1:
			plan.inks.ink = Palettes.color(palette,"text_bright")
		plan.inks.on = false
		result.append(plan)
	return result

static func limit_text(route: Dictionary) -> String:
	var detail: Dictionary = route.get("capacity_detail",{})
	var limits: Array = detail.get("limiting",[])
	if route.is_empty() or limits.is_empty():
		return ""
	if limits[0].kind == "NATIVE":
		var line := "LIMIT // %s (NATIVE) / %d B/s" % [route.uplink,detail.uplink_rate]
		if limits.size() > 1:
			line += " + %d LINK(S)" % (limits.size()-1)
		return line
	var first: Dictionary = limits[0]
	var fraction := 100.0*float(detail.rate)/float(detail.uplink_rate)
	var ties := " + %d" % (limits.size()-1) if limits.size() > 1 else ""
	return "LIMIT // %s %s > %s%s / %s%% OF %s (%d B/s)" % [first.kind,first.from,first.to,ties,str(snappedf(fraction,0.01)),route.uplink,detail.uplink_rate]
