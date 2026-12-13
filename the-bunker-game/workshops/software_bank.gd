extends Control
## Presentation-only lift. Read a local copy into RAM, then reshelve it.
## The carriage tracks a fixed bay even when the visible drawer changes.
signal staged(item: int)
signal parked
const P = preload("res://ui/palettes.gd")
const Recess = preload("res://ui/instrumentation/recessed_screen.gd")
const LIFT_X := 333.0
const DOCK_Y := 389.0
const DURATION := 4.8
const READ_END := 3.75
const SECTIONS := ["UPLOAD PACKAGES", "STATION SOFTWARE", "TOOLS / UTILITIES"]
var palette := "phosphor"
var selected := 0
var slots: Array[int] = []
var drawer: Array[int] = []
var pages: Array[int] = []
var packages: Array
var states: Array[String]
var moving := -1
var bay_index := -1
var reading := false
var elapsed := 0.0

static func slot(index: int) -> Rect2:
	return Rect2(9 + 151*(index % 2), 50 + 109*floori(index / 2.0), 145, 74)

static func arrow(row: int, next: bool) -> Rect2:
	return Rect2(267 if next else 151, 24 + row*109, 39, 25)

func configure(id: String, item: int, visible_items: Array[int], positions: Array[int], counts: Array[int], catalogue: Array, status: Array[String]) -> void:
	palette = id
	selected = item
	slots = visible_items
	drawer = positions
	pages = counts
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
	if elapsed >= (READ_END+3.3 if reading else DURATION):
		stop()
		parked.emit()
	else:
		queue_redraw()

# Reuse the same continuous lift path in reverse for retrieval. Hold the
# cassette in the reader during the copy, then return it to its original bay.
func _position_time() -> float:
	if not reading:
		return elapsed
	if elapsed < 2.25:
		return lerpf(DURATION,1.5,elapsed/2.25)
	if elapsed < READ_END:
		return 1.5
	return 1.5 + elapsed - READ_END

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
		_rect(7,y,300,24,"panel_alt")
		_rect(7,y+23,300,1,"border")
		_text(13,y+16,SECTIONS[row],"text_bright",11)
		_text(208,y+16,"%02d/%02d" % [drawer[row]+1,pages[row]],"text",11)
		for next in [false,true]:
			var button := arrow(row,next)
			var enabled := drawer[row]+1 < pages[row] if next else drawer[row] > 0
			_rect(button.position.x,y,39,23,"active_bg" if enabled else "panel_alt")
			_text(button.position.x+15,y+17,">" if next else "<","accent" if enabled else "border",15)
		_rect(9,y+102,300,6,"background")
		_rect(10,y+104,298,1,"border_bright")
		for x in range(13,307,9):
			_rect(x,y+105,2,2,"border")
	for n in slots.size():
		if slots[n] >= 0:
			_cartridge(n,slots[n])
		else:
			draw_rect(slot(n),_c("background"))
	_writer()
	_carriage()

func _cartridge(n: int, i: int) -> void:
	var face := slot(n)
	var data: Dictionary = packages[i]
	var x := face.position.x
	var y := face.position.y
	var active := selected == i
	var edge := "accent" if active else "border_bright"
	var state: String = states[i]
	var lit := state not in ["STORED","CURRENT","AVAILABLE"]
	# Machined bay, sloped shoulder, recessed paper legend, pull and teeth.
	draw_rect(face,_c("background"))
	draw_rect(face.grow(-2),_c("active_bg" if active else "panel_alt"))
	if i == moving and _position_time() < 3.2:
		# Keep the destination label legible during the automatic write.
		draw_rect(face.grow(-3),_c("background"))
		draw_rect(face.grow(-5),_c("border"),false,1.0)
		_text(x+14,y+23,"%02d   /   %s" % [i+1, data.code],edge,11)
		_text(x+14,y+41,data.short_name,"text_bright",12)
		var caption := "[AUTO WRITE]" if elapsed < 1.5 else "[LOADING]"
		if reading:
			caption = "[READING]" if elapsed < READ_END else "[RETURNING]"
		_text(x+14,y+61,caption,"accent",11)
		if active:
			_rect(x+1,y+8,3,57,"accent")
		return
	_rect(x+3,y+3,139,1,edge)
	_rect(x+3,y+4,1,66,edge)
	_rect(x+141,y+4,1,66,"border")
	_rect(x+4,y+69,137,2,"border")
	if active:
		_rect(x+1,y+8,3,57,"accent")
	_rect(x+9,y+9,127,37,"background")
	_rect(x+9,y+45,127,1,"border")
	_text(x+15,y+23,"%02d  %s  /  %s" % [i+1,data.code,data.rev],edge,10)
	_text(x+15,y+39,data.short_name,"text_bright",12)
	_rect(x+11,y+49,10,8,"background")
	_rect(x+12,y+50,8,6,"accent" if lit else "border")
	_text(x+27,y+57,state,"accent" if lit else "muted",11)
	for dx in [11,124]:
		for tooth in 3:
			_rect(x+dx+tooth*4,y+60,2,5,"border")
	_rect(x+36,y+60,73,9,"background")
	_rect(x+40,y+62,65,4,"border")
	_rect(x+40,y+62,65,1,edge)

func _writer() -> void:
	Recess.draw_recess(self,Rect2(5,355,303,64),palette,3,true)
	var phase := "STANDBY"
	var caption := "LOCAL DRIVE"
	var progress := 0.0
	if moving >= 0:
		var data: Dictionary = packages[moving]
		if reading:
			phase = "FETCH" if elapsed < 2.25 else ("READ" if elapsed < READ_END else "RETURN")
			progress = clampf((elapsed-2.25)/1.5,0.0,1.0)
			caption = "BAY %02d   %s > RAM" % [moving+1,data.code]
		else:
			phase = "WRITE" if elapsed < 1.5 else ("SORT" if elapsed < 3.2 else "RETURN")
			progress = minf(elapsed/1.5,1.0)
			caption = "%s > %s   BAY %02d" % [data.source,data.code,moving+1]
	var direction := "CASSETTE > RAM" if reading else "RAM > CASSETTE"
	_text(14,374,(direction if moving >= 0 else "CASSETTE DRIVE")+" / "+phase,"text_bright",11)
	_text(14,392,caption,"text",10)
	for i in 20:
		_rect(14+i*8,400,6,6,"accent" if i < progress*20 else "border")
	# Writer throat beside the lift's home stop.
	_rect(188,365,110,43,"panel_alt")
	_rect(190,367,106,1,"border_bright")
	_rect(196,378,95,20,"background")
	_rect(199,395,89,1,"border")
	for i in 10:
		_rect(202+i*9,371,5,2,"border")
	if phase in ["WRITE","READ"]:
		_rect(199,381,89,12,"active_bg")
		_rect(200,383,87,2,"accent")

func _phase(start: float, end: float) -> float:
	return smoothstep(start,end,_position_time())

func _carriage() -> void:
	var y := DOCK_Y
	var reach := 34.0
	var carrying := false
	if moving >= 0 and slots[bay_index] == moving:
		var bay := slot(bay_index)
		var travel := _phase(1.7,2.6)-_phase(3.9,4.7)
		y = roundf(lerpf(DOCK_Y,bay.end.y+4,travel))
		reach += roundf(55*(_phase(1.1,1.5)-_phase(1.5,1.7)))
		reach -= roundf(25*travel)
		reach += roundf((LIFT_X-bay.get_center().x-9)*(_phase(2.6,3.2)-_phase(3.3,3.9)))
		carrying = _position_time() >= 1.5 and _position_time() < 3.2 and not (reading and elapsed >= 2.25 and elapsed < READ_END)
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
	_rect(329,y-2,8,4,"accent" if moving >= 0 else "border")
