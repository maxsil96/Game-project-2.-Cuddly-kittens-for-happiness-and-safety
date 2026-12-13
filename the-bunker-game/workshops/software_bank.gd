extends Control
## Front elevation of Meridian's local cassette store. The replay illustrates
## one completed network receipt. Neither inspection nor installation awaits it.
const P = preload("res://ui/palettes.gd")
const Recess = preload("res://ui/instrumentation/recessed_screen.gd")
const LIFT_X := 333.0
const DOCK_Y := 389.0
const DURATION := 4.8
const SECTIONS := ["01   REMOTE / LOCAL FIRMWARE","02   MERIDIAN SYSTEMS","03   OPERATOR TOOLS"]
var palette := "phosphor"
var selected := 0
var names: Array
var codes: Array
var versions: Array
var states: Array[String]
var receiving := -1
var source := ""
var package := ""
var elapsed := 0.0

static func slot(index: int) -> Rect2:
	return Rect2(9 + 151*(index % 2), 46 + 109*floori(index / 2.0), 145, 78)

func configure(id: String, item: int, titles: Array, ids: Array, revisions: Array, status: Array[String]) -> void:
	palette = id
	selected = item
	names = titles
	codes = ids
	versions = revisions
	states = status
	queue_redraw()

func _ready() -> void:
	set_process(false)

func receive(index: int, origin: String, code: String) -> void:
	receiving = index
	source = origin
	package = code
	elapsed = 0.0
	set_process(true)
	queue_redraw()

func stop() -> void:
	receiving = -1
	set_process(false)
	queue_redraw()

func _process(delta: float) -> void:
	elapsed += delta
	if elapsed >= DURATION:
		stop()
	else:
		queue_redraw()

func _c(role: String) -> Color:
	return P.color(palette,role)

func _rect(x: float, y: float, w: float, h: float, role: String) -> void:
	draw_rect(Rect2(x,y,w,h),_c(role))

func _text(x: float, y: float, label: String, role := "text", fs := 11) -> void:
	draw_string(P.technical_font(),Vector2(x,y),label,HORIZONTAL_ALIGNMENT_LEFT,-1,fs,_c(role))

func _draw() -> void:
	if states.is_empty():
		return
	draw_rect(Rect2(Vector2.ZERO,size),Recess.fascia_ink(palette))
	_text(10,17,"MERIDIAN  /  CASSETTE BANK","text_bright",13)
	_text(260,17,"AUTO", "accent",11)
	_rect(295,9,10,5,"accent")
	# Common lift rail with travel marks, and a cross slide below each shelf.
	Recess.draw_recess(self,Rect2(312,5,43,414),palette,3,true)
	for x in [323,339]:
		_rect(x,12,4,398,"border")
		_rect(x,12,1,398,"border_bright")
	for y in range(18,410,8):
		_rect(330,y,6 if y % 32 == 18 else 3,1,"border")
	for row in SECTIONS.size():
		var y := 24 + row*109
		_rect(7,y,300,20,"panel_alt")
		_rect(7,y+19,300,1,"border")
		_text(13,y+14,SECTIONS[row],"text_bright",11)
		_rect(9,y+102,300,6,"background")
		_rect(10,y+104,298,1,"border_bright")
		for x in range(13,307,9):
			_rect(x,y+105,2,2,"border")
	for i in names.size():
		_cartridge(i)
	_writer()
	_carriage()

func _cartridge(i: int) -> void:
	var face := slot(i)
	var x := face.position.x
	var y := face.position.y
	var active := selected == i
	var edge := "accent" if active else "border_bright"
	var state: String = states[i]
	var lit := state not in ["STORED","UNVERIFIED","NO LIVE UPDATE","CURRENT"]
	# Machined bay, sloped shoulder, recessed paper legend, pull and teeth.
	draw_rect(face,_c("background"))
	draw_rect(face.grow(-2),_c("active_bg" if active else "panel_alt"))
	if i == receiving and elapsed < 3.2:
		# Keep the destination label legible during the automatic write.
		draw_rect(face.grow(-3),_c("background"))
		draw_rect(face.grow(-5),_c("border"),false,1.0)
		_text(x+14,y+23,"%02d   /   %s" % [i+1, codes[i]],edge,11)
		_text(x+14,y+41,names[i],"text_bright",12)
		_text(x+14,y+61,"[AUTO WRITE]" if elapsed < 1.5 else "[LOADING]", "accent",11)
		if active:
			_rect(x+1,y+8,3,57,"accent")
		return
	_rect(x+3,y+3,139,1,edge)
	_rect(x+3,y+4,1,70,edge)
	_rect(x+141,y+4,1,70,"border")
	_rect(x+4,y+73,137,2,"border")
	if active:
		_rect(x+1,y+8,3,57,"accent")
	_rect(x+9,y+9,127,37,"background")
	_rect(x+9,y+45,127,1,"border")
	_text(x+15,y+23,"%02d  %s  /  %s" % [i+1,codes[i],versions[i]],edge,10)
	_text(x+15,y+39,names[i],"text_bright",12)
	_rect(x+11,y+51,10,8,"background")
	_rect(x+12,y+52,8,6,"accent" if lit else "border")
	_text(x+27,y+59,state,"accent" if lit else "muted",11)
	for dx in [11,124]:
		for tooth in 3:
			_rect(x+dx+tooth*4,y+64,2,5,"border")
	_rect(x+36,y+64,73,9,"background")
	_rect(x+40,y+66,65,4,"border")
	_rect(x+40,y+66,65,1,edge)

func _writer() -> void:
	Recess.draw_recess(self,Rect2(5,355,303,64),palette,3,true)
	var phase := "STANDBY"
	if receiving >= 0:
		if elapsed < 1.5:
			phase = "WRITE"
		elif elapsed < 3.2:
			phase = "SORT"
		else:
			phase = "RETURN"
	_text(14,374,"RAM > CASSETTE   /   "+phase,"text_bright",11)
	_text(14,392,"LOCAL WRITER" if receiving < 0 else "%s > %s   BAY %02d" % [source,package,receiving+1],"text",10)
	for i in 20:
		_rect(14+i*8,400,6,6,"accent" if receiving >= 0 and i < elapsed/1.5*20 else "border")
	# Writer throat beside the lift's home stop.
	_rect(188,365,110,43,"panel_alt")
	_rect(190,367,106,1,"border_bright")
	_rect(196,378,95,20,"background")
	_rect(199,395,89,1,"border")
	for i in 10:
		_rect(202+i*9,371,5,2,"border")
	if receiving >= 0 and elapsed < 1.5:
		_rect(199,381,89,12,"active_bg")
		_rect(200,383,87,2,"accent")

func _phase(start: float, end: float) -> float:
	return smoothstep(start,end,elapsed)

func _carriage() -> void:
	var y := DOCK_Y
	var reach := 34.0
	var carrying := false
	if receiving >= 0:
		var bay := slot(receiving)
		var travel := _phase(1.7,2.6)-_phase(3.9,4.7)
		y = roundf(lerpf(DOCK_Y,bay.end.y+4,travel))
		reach += roundf(55*(_phase(1.1,1.5)-_phase(1.5,1.7)))
		reach -= roundf(25*travel)
		reach += roundf((LIFT_X-bay.get_center().x-9)*(_phase(2.6,3.2)-_phase(3.3,3.9)))
		carrying = elapsed >= 1.5 and elapsed < 3.2
	var tip := LIFT_X-reach
	_rect(tip,y-3,reach,7,"background")
	_rect(tip,y-2,reach,4,"border_bright")
	_rect(tip,y-1,reach,2,"panel_alt")
	for dy in [-7,5]:
		_rect(tip-7,y+dy,17,3,"accent" if carrying else "border_bright")
	if carrying:
		_rect(tip-11,y-4,22,9,"accent")
		_rect(tip-7,y-2,14,4,"active_bg")
	_rect(317,y-17,32,34,"background")
	_rect(319,y-15,28,30,"active_bg")
	_rect(319,y-15,28,1,"border_bright")
	for dx in [-9,9]:
		for dy in [-10,10]:
			draw_circle(Vector2(LIFT_X+dx,y+dy),2,_c("border_bright"))
	draw_circle(Vector2(LIFT_X,y),8,_c("background"))
	draw_circle(Vector2(LIFT_X,y),6,_c("border_bright"),false,1.5)
	_rect(329,y-2,8,4,"accent" if receiving >= 0 else "border")
