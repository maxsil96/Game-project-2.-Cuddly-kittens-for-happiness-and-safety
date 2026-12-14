extends Control
## Shared DATA cassette bank. Every shelf mouth and the drive share the same pickup
## geometry. Changing pages never rebinds the cassette in the moving jaw.
signal staged(item: int)
signal parked
const P = preload("res://ui/palettes.gd")
const Recess = preload("res://ui/instrumentation/recessed_screen.gd")
const CATEGORIES := ["UPLOADS", "STATION", "TOOLS"]
const PAGE_SIZE := 10
const DRIVE := Vector2(240,388)
const RAIL := 332.0
const RETRACT := 289.0
# One path from drive to shelf and back to the parked position, in seconds.
const GRAB := 0.38
const LIFT := 0.70
const TRAVEL := 1.04
const EXTEND := 1.84
const INSERT := 2.35
const RELEASE := 2.69
const RETURN := 2.91
const LOWER := 4.02
const HOME := 5.12
const IO_TIME := 1.20
const READ_END := HOME + IO_TIME
const DURATION := IO_TIME + HOME

var palette := "phosphor"
var selected := 0
var slots: Array[int] = []
var category := 0
var page := 0
var counts: Array[int] = []
var packages: Array
var states: Array[String]
var levels: Array[float]
var moving := -1
var bay_index := -1
var reading := false
var elapsed := 0.0
# Production staging is a projection of authoritative station seconds.
# The sub-second interpolation is presentation only and never emits staged.
var _external_upload := false
var _station_position := 0.0
var _station_limit := 0.0
var _station_rate := 1.0
# Ordered retained native surfaces. All share the bank's local coordinates;
# only the moving parts use translations. No texture/render-target cache.
var _bays_layer := Node2D.new()
var _drive_layer := Node2D.new()
var _media_layer := Node2D.new()
var _arm_layer := Node2D.new()
var _hub_layer := Node2D.new()
var _canvas: CanvasItem
var _static_key: Array = []
var _bay_key: Array = []
var _bay_activity: Array = []
var _drive_key: Array = []
var _media_key: Array = []
var _arm_key: Array = []
var _hub_key: Array = []
var _drive_phase := "STANDBY"
var _drive_caption := "AUTOMATIC"
var _drive_segments := 0
var _drive_media := false
var _media_depth := 0.0
var _arm_x := RETRACT
var _arm_gap := 27.0
var _arm_closed := false
var _hub_y := DRIVE.y-13
var _draw_revisions := {"static":0,"bays":0,"drive":0,"media":0,"arm":0,"hub":0}

static func slot(index: int) -> Rect2:
	return Rect2(7 + 150*(index % 2), 68 + 56*floori(index / 2.0), 145, 53)

static func mouth(index: int) -> Vector2:
	var face := slot(index)
	return Vector2(floorf(face.get_center().x),face.end.y-9)

static func tab(index: int) -> Rect2:
	return Rect2(6+116*index,5,115,31)

static func arrow(next: bool) -> Rect2:
	return Rect2(310 if next else 209,38,43,27)

func configure(id: String, item: int, visible_items: Array[int], group: int, position_index: int, totals: Array[int], catalogue: Array, status: Array[String], lamps: Array[float]) -> void:
	palette = id
	selected = item
	slots = visible_items
	category = group
	page = position_index
	counts = totals
	packages = catalogue
	states = status
	levels = lamps
	_refresh_layers(true)

func _ready() -> void:
	for entry in [[_bays_layer,_draw_bays],[_drive_layer,_draw_drive_telemetry],[_media_layer,_draw_moving_media],[_arm_layer,_draw_arm],[_hub_layer,_draw_hub]]:
		var layer: Node2D = entry[0]
		add_child(layer)
		layer.draw.connect(entry[1])
	resized.connect(func() -> void: _refresh_layers(true))
	set_process(false)
	_refresh_layers(true)

func _invalidate(layer: CanvasItem, name: String) -> void:
	_draw_revisions[name] += 1
	layer.queue_redraw()

func _refresh_layers(catalogue_changed: bool = false) -> void:
	if not is_node_ready() or counts.is_empty():
		return
	var fixed := [palette,size]
	if fixed != _static_key:
		_static_key = fixed
		_invalidate(self,"static")
	var visible := _visible_job()
	var activity := [moving if visible else -1,reading if visible else false,visible and _position_time() < RELEASE]
	if catalogue_changed or activity != _bay_activity:
		_bay_activity = activity
		# Compare the actual visible bay fields, not mutable input-array
		# identities. Off-page inventory changes do not replace this list.
		var next_bays: Array = [palette,category,page,counts.duplicate(),activity]
		for item in slots:
			next_bays.append([item,item == selected,packages[item].short_name,packages[item].rev,states[item],levels[item]])
		if next_bays != _bay_key:
			_bay_key = next_bays
			_invalidate(_bays_layer,"bays")
	var drive := _drive_reading()
	if drive != _drive_key:
		_drive_key = drive
		_drive_phase = drive[1]
		_drive_caption = drive[2]
		_drive_segments = drive[3]
		_drive_media = drive[4]
		_invalidate(_drive_layer,"drive")
	# Preserve the original rounded pose and exact painter order. Translate
	# retained media/jaw/hub vertically rather than rebuilding on travel.
	var tip := Vector2(RETRACT,DRIVE.y-13)
	var grip := 0.0
	var depth := 0.0
	var media := Vector2.ZERO
	if visible:
		var motion := pose(bay_index,_position_time())
		tip = motion.tip
		grip = motion.grip
		depth = motion.depth
		media = motion.media
		tip.y += roundf(8*depth)
	_media_layer.visible = visible
	if visible:
		_media_layer.position = media
		var next_media := [palette,roundf(8*depth)]
		if next_media != _media_key:
			_media_key = next_media
			_media_depth = depth
			_invalidate(_media_layer,"media")
	var next_arm := [palette,tip.x,27-roundf(6*grip),grip > 0.5]
	_arm_layer.position = Vector2(0,tip.y)
	if next_arm != _arm_key:
		_arm_key = next_arm
		_arm_x = tip.x
		_arm_gap = next_arm[2]
		_arm_closed = next_arm[3]
		_invalidate(_arm_layer,"arm")
	_hub_layer.position = Vector2(0,tip.y)
	# The original hub's indicator angle depends on y; preserve it exactly.
	var next_hub := [palette,tip.y,grip > 0.5]
	if next_hub != _hub_key:
		_hub_key = next_hub
		_hub_y = tip.y
		_invalidate(_hub_layer,"hub")

func play(item: int, to_ram: bool) -> void:
	if moving >= 0 or not slots.has(item):
		return
	moving = item
	bay_index = slots.find(item)
	reading = to_ram
	elapsed = 0.0
	set_process(true)
	_refresh_layers()

func present_upload(item: int, station_elapsed: int, copy_seconds: int, cycle_seconds: int, rate: int) -> void:
	if item < 0 or item >= packages.size() or station_elapsed >= cycle_seconds:
		stop()
		return
	var continuing := _external_upload and moving == item and absi(station_elapsed-floori(_station_position)) <= 2
	moving = item
	bay_index = slots.find(item)
	reading = true
	_external_upload = true
	_station_rate = float(rate)
	# Ordinary whole-second updates must not skip the horizontal stroke.
	# Follow the next authoritative interval from the existing visual pose;
	# only a fresh entry or a genuine large clock jump seeks directly.
	if not continuing:
		_station_position = float(station_elapsed)
	_station_limit = minf(float(cycle_seconds),float(station_elapsed)+0.999)
	# Scale the shared read/return curve to the authoritative two boundaries.
	elapsed = _upload_curve(_station_position,copy_seconds,cycle_seconds)
	_copy_seconds = copy_seconds
	_cycle_seconds = cycle_seconds
	set_process(true)
	_refresh_layers()

var _copy_seconds := 6
var _cycle_seconds := 10

func _upload_curve(seconds: float, copy_seconds: int, cycle_seconds: int) -> float:
	if seconds <= copy_seconds:
		return READ_END*seconds/float(copy_seconds)
	return READ_END+HOME*(seconds-copy_seconds)/float(cycle_seconds-copy_seconds)

func externally_driven() -> bool:
	return _external_upload

func stop() -> void:
	_external_upload = false
	moving = -1
	reading = false
	set_process(false)
	_refresh_layers()

func _process(delta: float) -> void:
	if _external_upload:
		var next := minf(_station_limit,_station_position+delta*_station_rate*(1.15 if _station_limit-_station_position > 1.0 else 1.0))
		if next != _station_position:
			_station_position = next
			elapsed = _upload_curve(next,_copy_seconds,_cycle_seconds)
			_refresh_layers()
		return
	var previous := elapsed
	elapsed += delta
	if reading and previous < READ_END and elapsed >= READ_END:
		staged.emit(moving)
	if elapsed >= (READ_END+HOME if reading else DURATION):
		stop()
		parked.emit()
	else:
		_refresh_layers()

func _position_time() -> float:
	if reading:
		return maxf(0.0,maxf(HOME-elapsed,elapsed-READ_END))
	return maxf(0.0,elapsed-IO_TIME)

func _c(role: String) -> Color:
	return P.color(palette,role)

func _rect(x: float, y: float, w: float, h: float, role: String) -> void:
	_canvas.draw_rect(Rect2(x,y,w,h),_c(role))

func _text(x: float, y: float, label: String, role := "text", fs := 11) -> void:
	_canvas.draw_string(P.technical_font(),Vector2(x,y),label,HORIZONTAL_ALIGNMENT_LEFT,-1,fs,_c(role))

# The inset lens is distinct from the selection edge. A split lens shows
# the fraction of drive targets that already have the package revision.
func _lamp(x: float, y: float, level: float) -> void:
	_rect(x-2,y-2,22,10,"background")
	_rect(x-1,y+8,20,1,"border_bright")
	_rect(x,y,18,6,"border")
	_rect(x+1,y+1,16,4,"panel")
	if level > 0.0:
		var width := roundf(18*level)
		_rect(x,y,width,6,"accent")
		_rect(x+1,y+1,width-2,2,"text_bright")
		if level < 1:
			_rect(x+width,y,1,6,"background")

func _header() -> void:
	for i in CATEGORIES.size():
		var rect := tab(i)
		var x := rect.position.x
		var active := i == category
		_canvas.draw_rect(rect,_c("active_bg" if active else "background"))
		_text(x+10,25,CATEGORIES[i],"text_bright" if active else "text",12)
		_text(x+89,25,"%02d" % counts[i],"accent" if active else "muted",11)
		if active:
			_rect(x,34,rect.size.x,2,"accent")
	_text(10,56,"CASSETTE BANK","text_bright",12)
	var total := ceili(counts[category]/float(PAGE_SIZE))
	var lit := 0
	for item in slots:
		if levels[item] > 0.0:
			lit += 1
	# Match the bay lenses on this page. The RAM shortcut still names
	# the staged package when it is on another page or in another category.
	var x := 118 if total > 1 else 260
	_lamp(x,49,1.0 if lit > 0 else 0.0)
	_text(x+26,56,"STAGED" if category == 0 else "INSTALLED","text" if lit > 0 else "muted",11)
	if total <= 1:
		return
	_text(265,56,"%d / %d" % [page+1,total],"text",11)
	for next in [false,true]:
		var button := arrow(next)
		var enabled := page+1 < total if next else page > 0
		_canvas.draw_rect(button,_c("panel_alt" if enabled else "panel"))
		_text(button.position.x+17,56,">" if next else "<","accent" if enabled else "border",15)

func _draw() -> void:
	if counts.is_empty():
		return
	_canvas = self
	draw_rect(Rect2(Vector2.ZERO,size),Recess.fascia_ink(palette))
	Recess.draw_recess(self,Rect2(308,66,47,353),palette,3,true)
	for x in [321,339]:
		_rect(x,71,4,341,"border")
		_rect(x,71,1,341,"border_bright")
		_rect(x+3,71,1,341,"panel_alt")
		for y in [75,407]:
			_rect(x-3,y-2,10,5,"border_bright")
			_rect(x-1,y-1,6,3,"background")
	for y in range(75,410,8):
		_rect(328,y,7 if y % 32 == 11 else 4,1,"border")
	_draw_drive_housing()

func _draw_bays() -> void:
	if counts.is_empty():
		return
	_canvas = _bays_layer
	_header()
	for n in PAGE_SIZE:
		_bay(n)

func _bay(n: int) -> void:
	var face := slot(n)
	var x := face.position.x
	var y := face.position.y
	_canvas.draw_rect(face,_c("background"))
	if n >= slots.size():
		_canvas.draw_rect(face.grow(-2),_c("panel"))
		_rect(x+49,y+42,46,3,"background")
		return
	var i := slots[n]
	var active := i == selected
	var edge := "accent" if active else "border"
	_canvas.draw_rect(face.grow(-2),_c("active_bg" if active else "panel_alt"))
	_rect(x+3,y+2,139,1,"accent" if active else "border_bright")
	_rect(x+3,y+50,139,1,"border")
	if active:
		_rect(x+1,y+4,3,44,"accent")
	var data: Dictionary = packages[i]
	_text(x+10,y+18,data.short_name,"text_bright" if active else "text",12)
	var status := states[i]
	var transfer := _visible_job() and i == moving and _position_time() < RELEASE
	if transfer and levels[i] == 0.0:
		status = "READING" if reading else "LOADING"
	if status == "AVAILABLE":
		_text(x+10,y+33,"REV "+data.rev,"muted",10)
	else:
		_text(x+10,y+33,status,"muted" if status == "STORED" else "accent",10)
	_lamp(x+115,y+25,levels[i])
	for dx in [11,119]:
		for tooth in range(0,16,4):
			_rect(x+dx+tooth,y+41,2,5,"border")
	if transfer:
		edge = "accent"
	_throat(mouth(n),edge)
	if not _visible_job() or i != moving:
		_cassette(mouth(n),0.0,edge)

func _throat(center: Vector2, edge: String) -> void:
	_rect(center.x-31,center.y-5,62,10,"background")
	_rect(center.x-31,center.y+5,62,1,edge)
	_rect(center.x-25,center.y-2,50,4,"panel")
	for dx in [-30,28]:
		_rect(center.x+dx,center.y-4,2,8,edge)

func _drive_reading() -> Array:
	var phase := "STANDBY"
	var caption := "AUTOMATIC"
	var progress := 0.0
	if moving >= 0:
		var data: Dictionary = packages[moving]
		if reading:
			phase = "FETCH" if elapsed < HOME else ("READ" if elapsed < READ_END else "RETURN")
			progress = clampf((elapsed-HOME)/IO_TIME,0.0,1.0)
			caption = "%s  >  RAM" % data.code if elapsed < READ_END else "%s  >  BANK" % data.code
		else:
			phase = "WRITE" if elapsed < IO_TIME else ("SORT" if _position_time() < RELEASE else "RETURN")
			progress = minf(elapsed/IO_TIME,1.0)
			caption = "%s  >  %s" % [data.source,data.code]
	return [palette,phase,caption,ceili(progress*20),moving >= 0 and not _visible_job() and phase in ["WRITE","READ"]]

func _draw_drive_housing() -> void:
	Recess.draw_recess(self,Rect2(5,350,300,69),palette,3,true)
	_rect(184,360,112,49,"panel_alt")
	_rect(185,361,110,1,"border_bright")
	_text(192,375,"R / W","muted",10)
	_throat(DRIVE,"border_bright")
	_rect(224,402,32,2,"border")

func _draw_drive_telemetry() -> void:
	if counts.is_empty():
		return
	_canvas = _drive_layer
	_text(14,370,"DRIVE  /  "+_drive_phase,"text_bright",11)
	_text(14,389,_drive_caption,"text",11)
	for i in 20:
		_rect(14+i*8,400,6,5,"accent" if i < _drive_segments else "border")
	_rect(227,370,23,3,"accent" if _drive_phase in ["WRITE","READ"] else "border")
	if _drive_media:
		_cassette(DRIVE,0.0,"accent")

func _visible_job() -> bool:
	return moving >= 0 and bay_index >= 0 and bay_index < slots.size() and slots[bay_index] == moving

# Open jaws straddle the pull. Close before extraction, clear the throat
# before travelling, then seat the same cassette before releasing. Running
# the curve backwards retrieves the shelf copy with identical contact points.
static func pose(index: int, t: float) -> Dictionary:
	var bay := mouth(index)
	var y := lerpf(DRIVE.y,bay.y,smoothstep(TRAVEL,EXTEND,t)-smoothstep(LOWER,HOME,t))
	var x := RETRACT
	# Approach above the slot, lower onto the pull, then close. After
	# insertion raise the open jaw clear before crossing any other bay.
	# The shelf-side open-jaw stroke lasts almost one full second in
	# either direction; vertical motion waits for horizontal retraction.
	y -= 13.0*(1.0-smoothstep(GRAB-0.13,GRAB,t)+smoothstep(RETURN,RETURN+0.13,t))
	x += (DRIVE.x-RETRACT)*(smoothstep(0.0,GRAB-0.13,t)-smoothstep(LIFT,TRAVEL,t))
	x += (bay.x-RETRACT)*(smoothstep(EXTEND,INSERT,t)-smoothstep(RETURN+0.13,LOWER,t))
	var grip := smoothstep(GRAB,GRAB+0.12,t)-smoothstep(RELEASE,RETURN,t)
	var depth := smoothstep(GRAB+0.12,LIFT,t)-smoothstep(INSERT,RELEASE,t)
	var tip := Vector2(x,y).round()
	var media := DRIVE if t < GRAB else (bay if t >= RELEASE else tip)
	return {"tip":tip,"media":media,"grip":grip,"depth":depth}

func _cassette(center: Vector2, depth: float, edge: String) -> void:
	var x := center.x
	var y := center.y
	var extension := roundf(8*depth)
	if extension > 0:
		_rect(x-22,y-3,44,extension+6,"background")
		_rect(x-20,y-2,40,extension+4,"border")
		_rect(x-16,y-1,32,extension,"panel_alt")
		for dx in [-14,12]:
			_rect(x+dx,y-1,2,extension,"border_bright")
	_rect(x-22,y+extension-3,44,6,"background")
	_rect(x-20,y+extension-2,40,4,edge)
	_rect(x-13,y+extension-1,26,2,"background")
	for dx in range(-10,12,4):
		_rect(x+dx,y+extension-1,2,2,edge)

func _draw_moving_media() -> void:
	if counts.is_empty():
		return
	_canvas = _media_layer
	_cassette(Vector2.ZERO,_media_depth,"accent")

func _draw_arm() -> void:
	if counts.is_empty():
		return
	_canvas = _arm_layer
	var tip := Vector2(_arm_x,0)
	var y := 0.0
	# Nested box sections run from the lift to the gripper. The hub
	# overlaps the last sleeve. Fingers travel with the exposed pull.
	var gap := _arm_gap
	var clamp_ink := "accent" if _arm_closed else "border_bright"
	var end := tip.x+gap
	for stage in 3:
		var x := roundf(lerpf(end,RAIL,float(stage)/3))
		var h := 3+stage
		_rect(x,y-h,RAIL-x,h*2,"background")
		_rect(x,y-h+1,RAIL-x,h*2-2,"border")
		_rect(x,y-h+1,RAIL-x,1,"border_bright")
		_rect(x,y-1,RAIL-x,2,"panel_alt")
		_rect(x,y-h,3,h*2,"border_bright")
	_rect(tip.x-gap-2,y-10,2*gap+4,4,"background")
	_rect(tip.x-gap,y-9,2*gap,2,"border_bright")
	_rect(tip.x-10,y-11,20,6,"background")
	_rect(tip.x-8,y-10,16,4,"border")
	_rect(tip.x-5,y-9,10,2,clamp_ink)
	for side in [-1,1]:
		var finger: float = tip.x+side*gap
		_rect(finger-2,y-10,4,15,"background")
		_rect(finger-1,y-9,2,13,clamp_ink)
		_rect(finger-1 if side < 0 else finger-3,y+3,5,2,clamp_ink)
		_rect(finger-2,y-9,4,3,"border_bright")
		_rect(finger-1,y-8,2,1,"background")

func _draw_hub() -> void:
	if counts.is_empty():
		return
	_canvas = _hub_layer
	var y := 0.0
	var closed := _arm_closed
	for x in [319,337]:
		_rect(x,y-19,9,38,"background")
		_rect(x+1,y-18,7,36,"border")
		_rect(x+2,y-17,1,34,"border_bright")
	_rect(316,y-15,33,30,"background")
	_rect(317,y-14,31,28,"border_bright")
	_rect(318,y-12,29,25,"panel_alt")
	for dx in [-11,11]:
		for dy in [-9,9]:
			_rect(RAIL+dx-1,y+dy-1,3,3,"border_bright")
	_canvas.draw_circle(Vector2(RAIL,y),9,_c("background"))
	_canvas.draw_circle(Vector2(RAIL,y),7,_c("border_bright"),false,1.5)
	var axis := Vector2.from_angle((_hub_y-DRIVE.y)/9.0)*5
	_canvas.draw_line(Vector2(RAIL,y)-axis,Vector2(RAIL,y)+axis,_c("border_bright"),2)
	_canvas.draw_circle(Vector2(RAIL,y),2,_c("accent" if closed else "muted"))
	_rect(327,y+10,10,2,"accent" if closed else "border")
