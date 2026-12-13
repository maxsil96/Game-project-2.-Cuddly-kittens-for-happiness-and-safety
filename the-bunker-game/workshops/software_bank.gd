extends Control
## Workshop elevation. Every shelf mouth and the drive share the same pickup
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
const LOWER := 3.35
const HOME := 4.12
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
var moving := -1
var bay_index := -1
var reading := false
var elapsed := 0.0

static func slot(index: int) -> Rect2:
	return Rect2(7 + 150*(index % 2), 68 + 56*floori(index / 2.0), 145, 53)

static func mouth(index: int) -> Vector2:
	var face := slot(index)
	return Vector2(floorf(face.get_center().x),face.end.y-9)

static func tab(index: int) -> Rect2:
	return Rect2(6+116*index,5,115,31)

static func arrow(next: bool) -> Rect2:
	return Rect2(310 if next else 209,38,43,27)

func configure(id: String, item: int, visible_items: Array[int], group: int, position_index: int, totals: Array[int], catalogue: Array, status: Array[String]) -> void:
	palette = id
	selected = item
	slots = visible_items
	category = group
	page = position_index
	counts = totals
	packages = catalogue
	states = status
	queue_redraw()

func _ready() -> void:
	set_process(false)

func play(item: int, to_ram: bool) -> void:
	if moving >= 0 or not slots.has(item):
		return
	moving = item
	bay_index = slots.find(item)
	reading = to_ram
	elapsed = 0.0
	set_process(true)
	queue_redraw()

func stop() -> void:
	moving = -1
	reading = false
	set_process(false)
	queue_redraw()

func _process(delta: float) -> void:
	var previous := elapsed
	elapsed += delta
	if reading and previous < READ_END and elapsed >= READ_END:
		staged.emit(moving)
	if elapsed >= (READ_END+HOME if reading else DURATION):
		stop()
		parked.emit()
	else:
		queue_redraw()

func _position_time() -> float:
	if reading:
		return maxf(0.0,maxf(HOME-elapsed,elapsed-READ_END))
	return maxf(0.0,elapsed-IO_TIME)

func _c(role: String) -> Color:
	return P.color(palette,role)

func _rect(x: float, y: float, w: float, h: float, role: String) -> void:
	draw_rect(Rect2(x,y,w,h),_c(role))

func _text(x: float, y: float, label: String, role := "text", fs := 11) -> void:
	draw_string(P.technical_font(),Vector2(x,y),label,HORIZONTAL_ALIGNMENT_LEFT,-1,fs,_c(role))

func _header() -> void:
	for i in CATEGORIES.size():
		var rect := tab(i)
		var x := rect.position.x
		var active := i == category
		draw_rect(rect,_c("active_bg" if active else "background"))
		_text(x+10,25,CATEGORIES[i],"text_bright" if active else "text",12)
		_text(x+89,25,"%02d" % counts[i],"accent" if active else "muted",11)
		if active:
			_rect(x,34,rect.size.x,2,"accent")
	_text(10,56,"CASSETTE BANK","text_bright",12)
	var total := ceili(counts[category]/float(PAGE_SIZE))
	_text(265,56,"%d / %d" % [page+1,total],"text",11)
	for next in [false,true]:
		var button := arrow(next)
		var enabled := page+1 < total if next else page > 0
		draw_rect(button,_c("panel_alt" if enabled else "panel"))
		_text(button.position.x+17,56,">" if next else "<","accent" if enabled else "border",15)

func _draw() -> void:
	if states.is_empty():
		return
	draw_rect(Rect2(Vector2.ZERO,size),Recess.fascia_ink(palette))
	_header()
	Recess.draw_recess(self,Rect2(308,66,47,353),palette,3,true)
	for x in [321,339]:
		_rect(x,71,4,341,"border")
		_rect(x,71,1,341,"border_bright")
	for y in range(75,410,8):
		_rect(328,y,7 if y % 32 == 11 else 4,1,"border")
	for n in PAGE_SIZE:
		_bay(n)
	_drive()
	_carriage()

func _bay(n: int) -> void:
	var face := slot(n)
	var x := face.position.x
	var y := face.position.y
	draw_rect(face,_c("background"))
	if n >= slots.size():
		draw_rect(face.grow(-2),_c("panel"))
		_rect(x+49,y+42,46,3,"background")
		return
	var i := slots[n]
	var active := i == selected
	var edge := "accent" if active else "border"
	draw_rect(face.grow(-2),_c("active_bg" if active else "panel_alt"))
	_rect(x+3,y+2,139,1,"accent" if active else "border_bright")
	_rect(x+3,y+50,139,1,"border")
	if active:
		_rect(x+1,y+4,3,44,"accent")
	var data: Dictionary = packages[i]
	_text(x+10,y+18,data.short_name,"text_bright" if active else "text",12)
	var status := states[i]
	if i == moving and _position_time() < RELEASE:
		status = "RETURNING" if reading and elapsed >= READ_END else ("READING" if reading else "LOADING")
	# Upload eligibility is already conveyed by the category. Show only exceptions.
	if status == "AVAILABLE":
		_text(x+10,y+33,"REV "+data.rev,"muted",10)
	else:
		_text(x+10,y+33,status,"muted" if status in ["STORED","CURRENT"] else "accent",10)
	for dx in [11,121]:
		for tooth in 4:
			_rect(x+dx+tooth*4,y+41,2,5,"border")
	_throat(mouth(n),edge)
	if i != moving:
		_cassette(mouth(n),0.0,edge)

func _throat(center: Vector2, edge: String) -> void:
	_rect(center.x-31,center.y-5,62,10,"background")
	_rect(center.x-31,center.y+5,62,1,edge)
	_rect(center.x-25,center.y-2,50,4,"panel")

func _drive() -> void:
	Recess.draw_recess(self,Rect2(5,350,300,69),palette,3,true)
	var phase := "STANDBY"
	var caption := "AUTOMATIC"
	var progress := 0.0
	if moving >= 0:
		var data: Dictionary = packages[moving]
		if reading:
			phase = "FETCH" if elapsed < HOME else ("READ" if elapsed < READ_END else "RETURN")
			progress = clampf((elapsed-HOME)/IO_TIME,0.0,1.0)
			caption = "%s  >  RAM" % data.code
		else:
			phase = "WRITE" if elapsed < IO_TIME else ("SORT" if _position_time() < RELEASE else "RETURN")
			progress = minf(elapsed/IO_TIME,1.0)
			caption = "%s  >  %s" % [data.source,data.code]
	_text(14,370,"DRIVE  /  "+phase,"text_bright",11)
	_text(14,389,caption,"text",11)
	for i in 20:
		_rect(14+i*8,400,6,5,"accent" if i < progress*20 else "border")
	_rect(184,360,112,49,"panel_alt")
	_rect(185,361,110,1,"border_bright")
	_text(207,375,"READ / WRITE","muted",10)
	_throat(DRIVE,"border_bright")
	_rect(228,401,24,3,"accent" if phase in ["WRITE","READ"] else "border")
	if moving >= 0 and not _visible_job() and phase in ["WRITE","READ"]:
		_cassette(DRIVE,0.0,"accent")

func _visible_job() -> bool:
	return moving >= 0 and bay_index < slots.size() and slots[bay_index] == moving

# Open jaws straddle the pull. Close before extraction, clear the throat
# before travelling, then seat the same cassette before releasing. Running
# the curve backwards retrieves the shelf copy with identical contact points.
static func pose(index: int, t: float) -> Dictionary:
	var bay := mouth(index)
	var y := lerpf(DRIVE.y,bay.y,smoothstep(TRAVEL,EXTEND,t)-smoothstep(LOWER,HOME,t))
	var x := RETRACT
	x += (DRIVE.x-RETRACT)*(smoothstep(0.0,GRAB,t)-smoothstep(LIFT,TRAVEL,t))
	x += (bay.x-RETRACT)*(smoothstep(EXTEND,INSERT,t)-smoothstep(RETURN,LOWER,t))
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
	_rect(x-22,y+extension-3,44,6,"background")
	_rect(x-20,y+extension-2,40,4,edge)
	_rect(x-11,y+extension-1,22,2,"panel")

func _carriage() -> void:
	var tip := Vector2(RETRACT,DRIVE.y)
	var grip := 0.0
	if _visible_job():
		var motion := pose(bay_index,_position_time())
		tip = motion.tip
		grip = motion.grip
		_cassette(motion.media,motion.depth,"accent")
		tip.y += roundf(8*motion.depth)
	var y := tip.y
	# Telescoping beam and a two-finger clamp around the exposed pull.
	var gap := 27-roundf(6*grip)
	var clamp_ink := "accent" if grip > 0.5 else "border_bright"
	_rect(tip.x+gap,y-3,RAIL-tip.x-gap,6,"background")
	_rect(tip.x+gap,y-2,RAIL-tip.x-gap,4,"border_bright")
	_rect(tip.x+gap,y-1,RAIL-tip.x-gap,2,"panel_alt")
	_rect(tip.x-gap-2,y-9,2*gap+4,3,"background")
	_rect(tip.x-gap,y-8,2*gap,2,"border_bright")
	for side in [-1,1]:
		var finger: float = tip.x+side*gap
		_rect(finger-2,y-9,4,14,"background")
		_rect(finger-1,y-8,2,12,clamp_ink)
		_rect(finger-1 if side < 0 else finger-3,y+3,5,2,clamp_ink)
	_rect(317,y-16,31,32,"background")
	_rect(319,y-14,27,28,"active_bg")
	_rect(319,y-14,27,1,"border_bright")
	for dx in [-9,9]:
		for dy in [-10,10]:
			draw_circle(Vector2(RAIL+dx,y+dy),2,_c("border_bright"))
	draw_circle(Vector2(RAIL,y),8,_c("background"))
	draw_circle(Vector2(RAIL,y),6,_c("border_bright"),false,1.5)
	_rect(328,y-2,8,4,"accent" if moving >= 0 else "border")
