extends VBoxContainer
## B2 is the approved visual baseline. The production map and navigator can pan,
## but all operational text, paths and contacts below are specimens.
const P = preload("res://ui/palettes.gd")
const Page = preload("res://ui/network_page.gd")
const Recess = preload("res://ui/instrumentation/recessed_screen.gd")
const Cap = preload("res://ui/instrumentation/compact_instrument_button.gd")
const CANVAS := Vector2(970,468)
enum Layout { DOCK, INDEX, FASCIA, OVERLAY }
const LAYOUTS := ["A  /  DOCK 232", "B  /  INDEX 200", "B2  /  FASCIA 200  /  BASELINE", "C  /  OVERLAY"]
# The header, map and command strip share one electronic face.
const SCREENS := [Rect2(0,0,738,468),Rect2(0,0,770,468),Rect2(8,8,756,452),Rect2(0,0,970,468)]
const NAVIGATORS := [Rect2(744,368,220,44),Rect2(775,23,190,40),Rect2(780,24,180,40),Rect2(740,28,220,44)]
const HEADER := 20
const STRIP := 30
const CASES := ["RELAY", "OFFLINE", "ORBITAL", "BUILD"]
const FIRST := "GROUND:VHF:RLY-01:RLY-04"
const NEXT := "GROUND:VHF:RLY-04:RLY-05"
const PAN := 101.0

var palette_id := "phosphor"
var layout := Layout.FASCIA
var fixture := 0
var holder := Control.new()
var sample := Control.new()
var chart := Page.NetworkMap.new()
var navigator := Page.PanoramaOverview.new()
var overlay := Control.new()
var samples: Array[Button] = []
var variants: Array[Button] = []
var directory: Dictionary
# Local synthetic interaction state, never connected to the station.
var controls := {}
var chosen := "RLY-04"
var confirmed := {}
var draft_nodes: Array = []
var draft_edges: Array = []
var prefix := 0
var pending := false
var activity := false
var band := "AUTO"
var receipt := "PATH VERIFIED"
var completion := Timer.new()
var sample_ready := false

func _ready() -> void:
	var bar := HBoxContainer.new()
	add_child(bar)
	for group in [LAYOUTS, CASES]:
		var compare: bool = group == LAYOUTS
		for i in range(group.size()):
			var button := Button.new()
			button.text = group[i]
			button.toggle_mode = true
			button.add_theme_font_size_override("font_size",12)
			button.pressed.connect(_choose.bind(compare,i))
			bar.add_child(button)
			if compare:
				variants.append(button)
			else:
				samples.append(button)
		if compare:
			var spacer := Control.new()
			spacer.size_flags_horizontal = SIZE_EXPAND_FILL
			bar.add_child(spacer)
	holder.custom_minimum_size.y = CANVAS.y
	holder.clip_contents = true
	add_child(holder)
	sample.size = CANVAS
	sample.draw.connect(_paint_fascia)
	holder.add_child(sample)
	holder.resized.connect(_fit)
	chart.clip_contents = true
	sample.add_child(chart)
	overlay.size = CANVAS
	overlay.mouse_filter = MOUSE_FILTER_IGNORE
	overlay.draw.connect(_paint)
	sample.add_child(overlay)
	navigator.map = chart
	sample.add_child(navigator)
	chart.pan_changed.connect(func(_value: float): navigator.sync_viewport())
	chart.selected.connect(_select_sample)
	chart.ambiguous.connect(_ambiguous_sample)
	completion.one_shot = true
	completion.wait_time = 2.0
	completion.timeout.connect(_complete_sample)
	add_child(completion)
	_make_controls()
	var note := Label.new()
	note.text = "DEV ONLY / B2: select relay, BUILD, choose hops, CONNECT. Right-click cancels draft. Synthetic receipts only. A/B/C remain static comparisons."
	note.add_theme_font_size_override("font_size",11)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(note)
	_fit()
	visibility_changed.connect(_refresh)
	_refresh()

func _fit() -> void:
	var factor := minf(1.0, holder.size.x / CANVAS.x)
	sample.scale = Vector2.ONE * factor
	sample.position.x = floorf((holder.size.x - CANVAS.x * factor) / 2.0)

func _choose(compare: bool, index: int) -> void:
	if compare:
		layout = index
	else:
		fixture = index
		sample_ready = false
	_refresh()

func set_palette(id: String) -> void:
	palette_id = id
	_refresh()

# Use only the known directory. Never instantiate a session, issue a
# command, advance the clock or import undiscovered installations.
func _fixture_snapshot() -> Dictionary:
	if directory.is_empty():
		var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://simulation/communications/authored_network.json"))
		directory = manifest.initial_known
	var nodes := {}
	for id in directory.nodes:
		var definition: Dictionary = directory.nodes[id].duplicate()
		var anchor := Vector2(definition.anchor[0],definition.anchor[1])
		definition["ground_anchor"] = anchor
		definition["position"] = anchor / Page.NetworkMap.PANORAMA
		nodes[id] = {"definition":definition,"status":"KNOWN","path":{}}
	for serial in [3,6,9,12,16,19,21,22]:
		var orbit := "HEO" if serial > 20 else "LEO"
		var id := "HEO-%02d" % (serial-20) if serial > 20 else "LEO-%03d" % serial
		nodes[id] = {"status":"KNOWN","path":{},"definition":{"position":Vector2.ZERO,
			"kind":"ORBITAL","orbital_id":"orbital-%03d" % serial,"orbit_class":orbit}}
	var links := []
	if not sample_ready:
		_reset_sample()
	var connected := fixture != 1
	if connected:
		links.append({"id":"VHF-01","target":"RLY-01","configured":true,"linked":true})
		nodes["RLY-01"].status = "REACHABLE"
		nodes["RLY-01"].path = {"uplink":"VHF-01","edges":[]}
		nodes["RLY-04"].status = "REACHABLE"
		nodes["RLY-04"].path = {"uplink":"VHF-01","edges":[FIRST]}
	if layout == Layout.FASCIA:
		for id in confirmed:
			nodes[id].status = "REACHABLE"
			nodes[id].path = {"uplink":"VHF-01","edges":confirmed[id].edges.duplicate()}
	if fixture == 2:
		links.append({"id":"SAT-01","target":"LEO-006","configured":true,"linked":true})
		nodes["LEO-006"].status = "REACHABLE"
		nodes["LEO-006"].path = {"uplink":"SAT-01","edges":[]}
	var edges: Dictionary = directory.edges.duplicate(true)
	var verified: Array = [FIRST] if connected else []
	if layout == Layout.FASCIA:
		for entry in confirmed.values():
			for edge_id in entry.edges:
				if edge_id not in verified:
					verified.append(edge_id)
	for id in edges:
		edges[id].merge({"configured":id in verified,"predicted":true,"connection":{"operation":{}}})
	var posts: Dictionary = directory.posts.duplicate(true)
	for post in posts.values():
		post.anchor = Vector2(post.anchor[0],post.anchor[1])
	return {"authored_layout":true,"nodes":nodes,"edges":edges,"chains":[],"uplinks":links,
		"native_candidates":directory.local_links,"monitoring_posts":posts,"bridges":{},"now":0}

func _refresh() -> void:
	if not navigator.is_inside_tree() or not is_visible_in_tree():
		return
	for i in range(variants.size()):
		variants[i].set_pressed_no_signal(layout == i)
	for i in range(samples.size()):
		samples[i].set_pressed_no_signal(fixture == i)
	var first_view := chart.snapshot.is_empty()
	var screen: Rect2 = SCREENS[layout]
	chart.position = screen.position + Vector2(0,HEADER)
	chart.size = screen.size - Vector2(0,HEADER+STRIP)
	chart.palette_id = palette_id
	var snapshot := _fixture_snapshot()
	var interactive := layout == Layout.FASCIA
	chart.preview_nodes = draft_nodes.duplicate() if interactive else (["RLY-01","RLY-04","RLY-05"] if fixture == 3 else [])
	chart.preview_edges = draft_edges.duplicate() if interactive else ([FIRST,NEXT] if fixture == 3 else [])
	chart.preview_prefix_count = prefix if interactive else (1 if fixture == 3 else 0)
	chart.preview_uplink = "VHF-01" if not chart.preview_nodes.is_empty() else ""
	chart.eligible_nodes.clear()
	chart.eligible_edges.clear()
	if interactive:
		for edge_id in _extensions():
			chart.eligible_edges.append(edge_id)
			var dest := _other(edge_id)
			if dest not in chart.eligible_nodes:
				chart.eligible_nodes.append(dest)
	_sync_controls()
	var contacts: Array[Dictionary] = []
	for n in [3,6,9,12,16,19]:
		contacts.append({"id":"LEO-%03d" % n,"visible":n in [6,12,16],"seconds_to_start":90})
	contacts.append({"id":"HEO-01","visible":true})
	chart.refresh(snapshot,contacts,"node",chosen if interactive else ["RLY-04","MERIDIAN","LEO-006","RLY-05"][fixture])
	if first_view:
		chart.set_pan(PAN)
	navigator.palette_id = palette_id
	navigator.position = NAVIGATORS[layout].position
	navigator.size = NAVIGATORS[layout].size
	navigator.sync_viewport()
	# The viewport outline and fill are cached independently of the marks.
	for layer in navigator.get_children():
		layer.queue_redraw()
	navigator.queue_redraw()
	sample.queue_redraw()
	overlay.queue_redraw()

func _ink(role: String) -> Color:
	return P.color(palette_id,role)

func _box(x: float,y: float,w: float,h: float,role: String) -> void:
	overlay.draw_rect(Rect2(x,y,w,h),_ink(role))

func _text(x: float,y: float,s: String,role: String = "text",fs: int = 12,right: bool = false) -> void:
	var font := P.technical_font()
	if right:
		x -= font.get_string_size(s,HORIZONTAL_ALIGNMENT_LEFT,-1,fs).x
	overlay.draw_string(font,Vector2(x,y),s,HORIZONTAL_ALIGNMENT_LEFT,-1,fs,_ink(role))

func _pair(x: int,r: int,y: int,key: String,value: String,role: String = "text_bright") -> void:
	_text(x,y,key,"muted",11)
	_text(r,y,value,role,12,true)

func _section(x: int,r: int,y: int,title: String) -> void:
	_box(x,y-12,3,13,"accent")
	_text(x+9,y-1,title,"accent",11)
	_box(x,y+5,r-x,1,"border")

# Draw the plate behind the actual map and navigator. Leave the input
# surfaces unobstructed and keep the shaded wall outside their bounds.
func _paint_fascia() -> void:
	if layout != Layout.FASCIA:
		return
	var face := Recess.fascia_ink(palette_id)
	var edge := _ink("border")
	var shade := _ink("background").darkened(0.35)
	sample.draw_rect(Rect2(Vector2.ZERO,CANVAS),face)
	sample.draw_rect(Rect2(0.5,0.5,969,467),edge,false,1)
	var glint := face.lerp(_ink("border_bright"),0.45)
	sample.draw_line(Vector2(1,1.5),Vector2(969,1.5),glint)
	sample.draw_line(Vector2(1.5,2),Vector2(1.5,466),glint)
	sample.draw_line(Vector2(1,466.5),Vector2(969,466.5),shade)
	sample.draw_line(Vector2(968.5,2),Vector2(968.5,466),shade)
	Recess.draw_recess(sample,SCREENS[layout].grow(4),palette_id,3.0,true)
	Recess.draw_recess(sample,NAVIGATORS[layout].grow(3),palette_id,2.0,true)
	Recess.draw_recess(sample,Rect2(777,101,186,270),palette_id,2.0,true)
	Recess.draw_recess(sample,Rect2(777,395,186,68),palette_id,2.0,true)

func _paint() -> void:
	if chart.snapshot.is_empty():
		return
	var area := Rect2(Vector2.ZERO,CANVAS)
	if layout == Layout.FASCIA:
		area = SCREENS[layout]
	_paint_bars(area)
	match layout:
		Layout.DOCK: _dock()
		Layout.INDEX: _index()
		Layout.FASCIA:
			_mounted_index()
			# Shade the face after its opaque terrain and software bars.
			for i in range(4):
				var shadow := Color(0,0,0,0.07*(4-i))
				overlay.draw_rect(Rect2(area.position+Vector2(0,i),Vector2(area.size.x,1)),shadow)
				overlay.draw_rect(Rect2(area.position+Vector2(i,0),Vector2(1,area.size.y)),shadow)
		Layout.OVERLAY: _floating()

func _paint_bars(area: Rect2) -> void:
	var left := int(area.position.x)
	var right := int(area.end.x)
	var top := int(area.position.y)
	var bottom := int(area.end.y)-STRIP
	_box(left,top,area.size.x,HEADER,"panel_alt")
	_box(left,top,90,HEADER,"accent")
	_text(left+9,top+14,"NETWORK","background",14)
	_text(left+102,top+14,"REGIONAL TOPOLOGY","text_bright")
	var mode: String = ("BUILD" if not draft_nodes.is_empty() else "INSPECT") if layout == Layout.FASCIA else ["INSPECT","LOCAL","INSPECT","BUILD"][fixture]
	_text(left+293,top+14,"/   " + mode,"muted",11)
	if layout != Layout.FASCIA:
		_text(right-13,top+14,"[ MERIDIAN ]     [ ALL SAT ]     [ ACTIVITY ]","text",11,true)
	_box(left,bottom,area.size.x,STRIP,"panel_alt")
	_box(left,bottom,area.size.x,1,"border_bright")
	var narrow := layout == Layout.FASCIA
	for i in range(4):
		var linked: bool = (i == 3 and fixture != 1) or (i == 0 and fixture == 2)
		var x := left+10+(54 if narrow else 64)*i
		_box(x,bottom+12,5,7,"accent" if linked else "border")
		_text(x+9,bottom+19,["SAT-1","SAT-2","HF","VHF"][i],"text_bright" if linked else "muted",11)
	if narrow:
		return # Fixed B2 strip uses native controls.
	_text(left+270,bottom+19,["PATH VERIFIED","NO ACTIVE UPLINK","CONTACT  04:32","PREVIEW  /  1 NEW HOP"][fixture],"text",11)
	var actions: Array = [["OPEN","BUILD","QUERY","TEST"],["NODES"],["OPEN","BUILD","QUERY","TEST"],["UNDO","CONNECT","CANCEL"]][fixture]
	var pitch := 82 if narrow else 94
	for i in range(actions.size()):
		var x: int = right-pitch*(actions.size()-i)
		var primary: bool = actions[i] in ["OPEN","CONNECT"]
		_box(x,bottom+4,1,22,"border_bright")
		if primary:
			_box(x,bottom+4,pitch-4,22,"active_bg")
		_text(x+9,bottom+19,actions[i],"text_bright" if primary else "text")

func _path(x: int,r: int,top: int) -> void:
	var stops := ["MERIDIAN","RLY-01","RLY-04"]
	var media := ["LOCAL","VHF-01","VHF","+ VHF"]
	if fixture == 3:
		stops.append("RLY-05")
	if fixture == 2:
		stops = ["MERIDIAN","LEO-006"]
		media[1] = "SAT-01"
	for i in range(stops.size()):
		var y := top+i*22
		var pending := fixture == 3 and i == 3
		var ink := "text_bright" if i == stops.size()-1 else "text"
		if i > 0:
			_box(x+4,y-22,1,14,"muted" if pending else "accent")
		_box(x+1,y-8,7,7,"text_bright" if pending else "accent")
		if pending:
			_box(x+2,y-7,5,5,"panel")
		_text(x+17,y,stops[i],ink)
		_text(r,y,media[i],"muted",11,true)

func _identity(x: int,r: int,y: int) -> void:
	_text(x,y,["RLY-04","MERIDIAN","LEO-006","RLY-05"][fixture],"text_bright",18)
	_text(r,y-1,["[REACHABLE]","[LOCAL]","[LINKED]","[PREVIEW]"][fixture],"accent",11,true)

func _rows(x: int,r: int,y: int) -> void:
	var entries: Array = [
		[["RLY-01","VHF   CONFIRMED"],["RLY-05","HF / VHF   KNOWN"]],
		[["SAT-01","NO TARGET"],["SAT-02","NO TARGET"],["HF-01","NO NET"],["VHF-01","NO NET"]],
		[["LOCAL LOS","04:32"],["COVERAGE","IN REGION"],["ACCESS","SAT-01"]],
		[["CTL-01","HF / VHF"],["GTE-01","HF / VHF"],["LOG-01","HF / VHF"]]
	][fixture]
	for i in range(entries.size()):
		_pair(x,r,y+i*20,entries[i][0],entries[i][1],"text")

func _dock() -> void:
	_box(738,20,232,418,"panel")
	_box(738,20,1,418,"border_bright")
	var x := 750
	var r := 958
	_identity(x,r,48)
	_text(x,66,["RELAY   /   VERIFIED 5 s AGO","LOCAL STATION","LOW EARTH ORBIT","ROUTE CONSTRUCTION"][fixture],"muted",11)
	_section(x,r,93,["ACCESS PATH","NATIVE UPLINKS","ACCESS PATH","PROPOSED PATH"][fixture])
	if fixture == 1:
		_rows(x,r,119)
	else:
		_path(x,r,119)
		_pair(x,r,211,"CAPACITY","1,024 B/s" if fixture == 2 else "2,048 B/s")
		_pair(x,r,231,"DELAY",["0.4 s","","0.2 s","0.6 s"][fixture])
	_section(x,r,257,["CONNECTIONS","NETWORK","PREDICTED CONTACT","NEXT HOPS"][fixture])
	if fixture == 1:
		_pair(x,r,284,"ACTIVE NODES","00")
		_pair(x,r,304,"ACCESS","NO LINK")
	else:
		_rows(x,r,282)
	_box(x,362,r-x,1,"border")
	_pair(x,r,427,"REGION","PAN  <>","muted")

func _index() -> void:
	_box(770,20,200,418,"background")
	_box(770,20,1,418,"border")
	var x := 781
	var r := 959
	_pair(x,r,80,"REGION","PAN  <>","muted")
	_box(771,94,199,26,"active_bg")
	_identity(x,r,113)
	_index_fields(x,r)
	_box(x,377,r-x,1,"border")
	_route_summary(x,398)

func _mounted_index() -> void:
	_text(781,17,"REGION","text",12)
	_text(958,17,"PAN  <>","muted",11,true)
	_plate_label(97,"ACTIVITY" if activity else "NODE INDEX")
	var x := 787
	var r := 954
	if activity:
		_section(x,r,126,"WORKSHOP EXCHANGE")
		_text(x,150,"CONNECT" if pending else "LAST RECEIPT","text_bright")
		_text(x,171,receipt,"accent",11)
		_pair(x,r,195,"ENDPOINT",chosen)
		_pair(x,r,219,"STATE","IN PROGRESS" if pending else "IDLE")
	else:
		_box(782,108,176,26,"active_bg")
		_text(x,127,chosen,"text_bright",18)
		var status := "LOCAL" if chosen == "MERIDIAN" else ("REACHABLE" if confirmed.has(chosen) or (fixture == 2 and chosen == "LEO-006") else "KNOWN")
		if not draft_nodes.is_empty():
			status = "PREVIEW" if draft_edges.size() > prefix else "SOURCE"
		_pair(x,r,150,"STATE",status)
		_pair(x,r,172,"VIA","VHF-01" if confirmed.has(chosen) or not draft_nodes.is_empty() else ("SAT-01" if status == "REACHABLE" else "--"))
		if not draft_nodes.is_empty():
			_pair(x,r,194,"NEW HOPS",str(draft_edges.size()-prefix))
			_section(x,r,218,"NEXT HOP / BAND")
			var destinations: Array = []
			for edge_id in _extensions():
				var dest := _other(edge_id)
				if dest not in destinations:
					destinations.append(dest)
			for i in range(mini(4,destinations.size())):
				_text(x,265+i*20,destinations[i],"text_bright",12)
			if destinations.is_empty():
				_text(x,265,"CONNECTING" if pending else "NO NEXT HOP","muted",11)
		else:
			_section(x,r,218,"CONTROL ACCESS")
			_text(x,243,"BUILD AVAILABLE" if _can_build() else "NO BUILD ACCESS","text",11)
	_plate_label(389,"ROUTE / RECEIPT")
	_text(x,412,receipt,"accent",11)
	var path: Array = draft_nodes if not draft_nodes.is_empty() else confirmed.get(chosen,{}).get("nodes",[])
	if not path.is_empty():
		var tail: Array = path.slice(maxi(0,path.size()-2))
		_text(x,434," > ".join(tail),"muted",11)
	else:
		_text(x,434,chosen,"muted",11)

func _plate_label(y: int,caption: String) -> void:
	_text(781,y,caption,"text",12)
	_box(876,y-6,82,1,"background")
	_box(876,y-5,82,1,"border")

func _index_fields(x: int,r: int) -> void:
	_pair(x,r,143,"TYPE",["RELAY","STATION","LEO","RELAY"][fixture])
	if fixture == 1:
		_pair(x,r,165,"UPLINKS","0 / 4")
		_pair(x,r,187,"ACTIVE NODES","00")
		_pair(x,r,209,"ACCESS","NO LINK")
	else:
		_pair(x,r,165,"VIA","SAT-01" if fixture == 2 else "VHF-01")
		_pair(x,r,187,"CAP","1,024 B/s" if fixture == 2 else "2,048 B/s")
		_pair(x,r,209,"DELAY",["0.4 s","","0.2 s","0.6 s"][fixture])
		_pair(x,r,231,"WINDOW","04:32" if fixture == 2 else "PERSISTENT")
	_section(x,r,258,["CONNECTIONS","NATIVE UPLINKS","PREDICTION","NEXT HOPS"][fixture])
	_rows(x,r,283)

func _route_summary(x: int,y: int) -> void:
	_text(x,y,["VERIFIED  5 s AGO","NO ACTIVE NODES","VERIFIED  2 s AGO","READY TO SUBMIT"][fixture],"accent",11)
	_text(x,y+22,["VHF-01 > RLY-01 > RLY-04","MERIDIAN / LOCAL","SAT-01 > LEO-006","RLY-01 > RLY-04 > RLY-05"][fixture],"muted",11)

func _floating() -> void:
	# Leave most of the orbit strip and lower terrain visible. The tradeoff
	# of hiding underlying sites can be evaluated directly by panning.
	_box(740,28,220,44,"background")
	var y := 158
	_box(740,y,220,219,"background")
	_box(740,y,220,1,"accent")
	_box(740,y,1,219,"border_bright")
	var x := 751
	var r := 949
	_identity(x,r,y+26)
	if fixture == 1:
		_pair(x,r,y+50,"ACTIVE NODES","00")
		_pair(x,r,y+71,"ACCESS","NO LINK")
	else:
		_pair(x,r,y+50,"VIA","SAT-01" if fixture == 2 else "VHF-01")
		_pair(x,r,y+71,"CAP","1,024 B/s" if fixture == 2 else "2,048 B/s")
	_section(x,r,y+99,["CONNECTIONS","NATIVE UPLINKS","PREDICTION","NEXT HOPS"][fixture])
	_rows(x,r,y+125)

# Native controls for B2. Other layouts keep the static comparison.
func _make_controls() -> void:
	for name in ["MERIDIAN","ALL SAT","NODES","OPEN","QUERY","TEST","UNDO","CONNECT","BUILD","INSPECT","ACTIVITY","AUTO","HF","VHF"]:
		var button: Button = Cap.new() if name in ["INSPECT","ACTIVITY"] else Button.new()
		button.text = name
		button.focus_mode = Control.FOCUS_NONE
		button.add_theme_font_override("font",P.technical_font())
		button.add_theme_font_size_override("font_size",11 if name != "BUILD" else 14)
		button.pressed.connect(_command.bind(name))
		sample.add_child(button)
		controls[name] = button
	for name in ["BUILD","ALL SAT","INSPECT","ACTIVITY","AUTO","HF","VHF"]:
		controls[name].toggle_mode = true

func _place(name: String, rect: Rect2, disabled: bool, pressed: bool = false) -> void:
	var button: Button = controls[name]
	button.position = rect.position
	button.size = rect.size
	button.disabled = disabled
	if button.toggle_mode:
		button.set_pressed_no_signal(pressed)
	if name in ["INSPECT","ACTIVITY"]:
		var cap = controls[name]
		cap.palette_id = palette_id
		cap.lamp = true
		cap.indicator_on = pressed
		button.queue_redraw()
		return
	var primary := name == "BUILD"
	for state in ["normal","hover","pressed","hover_pressed","disabled","focus"]:
		var fill := "panel_alt"
		var border := "border"
		if state == "disabled":
			fill = "background"
		elif state in ["pressed","hover_pressed"] or pressed:
			fill = "active_bg"
			border = "accent"
		elif primary:
			fill = "accent"
			border = "text_bright"
		elif state == "hover":
			fill = "active_bg"
			border = "border_bright"
		var style := P.style(palette_id,fill,border)
		style.content_margin_left = 2
		style.content_margin_right = 2
		style.content_margin_top = 0
		style.content_margin_bottom = 0
		button.add_theme_stylebox_override(state,style)
	for role in ["font_color","font_hover_color","font_pressed_color","font_hover_pressed_color","font_disabled_color","font_focus_color"]:
		var ink := "muted" if role == "font_disabled_color" else ("background" if primary and not pressed and not disabled and role in ["font_color","font_hover_color","font_focus_color"] else "text_bright")
		button.add_theme_color_override(role,P.color(palette_id,ink))

func _sync_controls() -> void:
	var active := layout == Layout.FASCIA
	for button in controls.values():
		button.visible = active
	if not active:
		return
	var building := not draft_nodes.is_empty()
	_place("MERIDIAN",Rect2(523,9,83,18),false)
	_place("ALL SAT",Rect2(609,9,76,18),false,chart.show_all_satellites)
	_place("NODES",Rect2(688,9,75,18),true)
	_place("OPEN",Rect2(278,434,68,22),true)
	_place("QUERY",Rect2(349,434,68,22),true)
	_place("TEST",Rect2(420,434,64,22),true)
	_place("UNDO",Rect2(487,434,65,22),pending or not building or draft_edges.size() <= prefix)
	_place("CONNECT",Rect2(555,434,97,22),pending or not building or draft_edges.size() <= prefix)
	_place("BUILD",Rect2(655,432,105,26),pending or (not building and not _can_build()),building and not pending)
	_place("INSPECT",Rect2(779,68,88,23),false,not activity)
	_place("ACTIVITY",Rect2(872,68,89,23),false,activity)
	for i in range(3):
		var name: String = ["AUTO","HF","VHF"][i]
		controls[name].visible = building and not activity and not pending
		_place(name,Rect2(787+i*56,228,52,21),false,band == name)

func _reset_sample() -> void:
	completion.stop()
	pending = false
	activity = false
	band = "AUTO"
	draft_nodes.clear()
	draft_edges.clear()
	prefix = 0
	confirmed.clear()
	chosen = ["RLY-04","MERIDIAN","LEO-006","RLY-05"][fixture]
	receipt = ["PATH VERIFIED","NO ACTIVE UPLINK","CONTACT  04:32","READY TO SUBMIT"][fixture]
	if fixture != 1:
		confirmed["RLY-01"] = {"nodes":["RLY-01"],"edges":[]}
		confirmed["RLY-04"] = {"nodes":["RLY-01","RLY-04"],"edges":[FIRST]}
	if fixture == 3:
		draft_nodes = ["RLY-01","RLY-04","RLY-05"]
		draft_edges = [FIRST,NEXT]
		prefix = 1
	chart.show_all_satellites = false
	sample_ready = true

func _can_build() -> bool:
	return confirmed.has(chosen) and bool(directory.nodes.get(chosen,{}).get("forward",false))

func _other(edge_id: String) -> String:
	var edge: Dictionary = directory.edges[edge_id]
	return edge.b if edge.a == draft_nodes[-1] else edge.a

func _extensions() -> Array:
	var result: Array = []
	if draft_nodes.is_empty() or pending or not bool(directory.nodes.get(draft_nodes[-1],{}).get("forward",false)):
		return result
	for id in directory.edges:
		var edge: Dictionary = directory.edges[id]
		if edge.band not in ["HF","VHF"] or (band != "AUTO" and edge.band != band):
			continue
		if draft_nodes[-1] not in [edge.a,edge.b]:
			continue
		var dest := _other(id)
		if dest not in draft_nodes and not confirmed.has(dest):
			result.append(id)
	result.sort_custom(func(a: String,b: String) -> bool:
		var ar: int = directory.edges[a].rate
		var br: int = directory.edges[b].rate
		return ar > br if ar != br else a < b)
	return result

func _select_sample(kind: String, id: String) -> void:
	if layout != Layout.FASCIA or pending:
		return
	if draft_nodes.is_empty():
		if kind == "node":
			chosen = id
			activity = false
			receipt = "PATH VERIFIED" if confirmed.has(id) else "NODE SELECTED"
			_refresh()
		return
	for edge_id in _extensions():
		if (kind == "node" and _other(edge_id) == id) or (kind == "hop" and edge_id == id):
			chosen = _other(edge_id)
			draft_nodes.append(chosen)
			draft_edges.append(edge_id)
			receipt = "READY TO SUBMIT"
			activity = false
			_refresh()
			return

func _ambiguous_sample(candidates: Array) -> void:
	if layout != Layout.FASCIA or pending or draft_nodes.is_empty():
		return
	var matches: Array = []
	for candidate in candidates:
		if candidate.kind == "node" and candidate.id in chart.eligible_nodes and candidate.id not in matches:
			matches.append(candidate.id)
	if matches.size() == 1:
		_select_sample("node",matches[0])

func _cancel_sample() -> void:
	if draft_nodes.is_empty() or pending:
		return
	chosen = draft_nodes[prefix]
	draft_nodes.clear()
	draft_edges.clear()
	receipt = "DRAFT CANCELLED"
	activity = false
	_refresh()

func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or layout != Layout.FASCIA or draft_nodes.is_empty() or pending:
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
		if sample.get_global_rect().has_point(event.position):
			_cancel_sample()
			get_viewport().set_input_as_handled()

func _command(name: String) -> void:
	match name:
		"MERIDIAN":
			chart.focus_node("MERIDIAN")
		"ALL SAT":
			chart.show_all_satellites = not chart.show_all_satellites
		"INSPECT":
			activity = false
		"ACTIVITY":
			activity = true
		"AUTO","HF","VHF":
			band = name
		"BUILD":
			if pending:
				return
			if not draft_nodes.is_empty():
				_cancel_sample()
				return
			if not _can_build():
				return
			draft_nodes = confirmed[chosen].nodes.duplicate()
			draft_edges = confirmed[chosen].edges.duplicate()
			prefix = draft_edges.size()
			band = "AUTO"
			activity = false
			receipt = "SELECT NEXT HOP"
		"UNDO":
			if pending or draft_edges.size() <= prefix:
				return
			draft_edges.pop_back()
			draft_nodes.pop_back()
			chosen = draft_nodes[-1]
			receipt = "READY TO SUBMIT" if draft_edges.size() > prefix else "SELECT NEXT HOP"
		"CONNECT":
			if pending or draft_edges.size() <= prefix:
				return
			pending = true
			receipt = "CONNECTING..."
			completion.start()
	_refresh()

func _complete_sample() -> void:
	if not pending:
		return
	for i in range(prefix+1,draft_nodes.size()):
		confirmed[draft_nodes[i]] = {"nodes":draft_nodes.slice(0,i+1),"edges":draft_edges.slice(0,i)}
	chosen = draft_nodes[-1]
	draft_nodes.clear()
	draft_edges.clear()
	pending = false
	receipt = "PATH VERIFIED"
	# Retain destination, pan and current inspection/activity tab.
	_refresh()
