extends RefCounted
const P = preload("res://ui/palettes.gd")

# Enlarged cartridge face. The notched shell, ribbed pull and connector
# stay palette-driven, with live package identity printed inside the label.
var sample: Control
var palette_id: String

func _ink(role: String) -> Color:
	return P.color(palette_id,role)

func _box(rect: Rect2, role: String) -> void:
	sample.draw_rect(rect,_ink(role))

func _text(x: float, y: float, label: String, role: String, fs: int) -> void:
	sample.draw_string(P.technical_font(),Vector2(x,y),label,HORIZONTAL_ALIGNMENT_LEFT,-1,fs,_ink(role))

func paint(canvas: Control, palette: String, data: Dictionary, group: int, number: int,
		origin := Vector2(398,69), small := false) -> void:
	sample = canvas
	palette_id = palette
	var factor := 0.6 if small else 1.0
	sample.draw_set_transform(origin-Vector2(398,69)*factor,0.0,Vector2.ONE*factor)
	var edge := _ink("text" if small else "accent")
	_box(Rect2(398,77,119,82),"panel_alt")
	_box(Rect2(398,77,8,8),"background")
	_box(Rect2(510,148,8,12),"background")
	sample.draw_polyline([Vector2(398,85),Vector2(406,77),Vector2(517,77),Vector2(517,150),
		Vector2(508,159),Vector2(398,159),Vector2(398,85)],edge,2)
	_box(Rect2(426,69,64,9),"border_bright")
	_box(Rect2(429,71,58,5),"background")
	for x in range(433,485,5):
		_box(Rect2(x,72,2,3),"border_bright")
	for x in [409,505]:
		_box(Rect2(x,73,3,7),"accent")
		_box(Rect2(x-2,81,7,2),"border")
	_box(Rect2(405,87,105,38),"border_bright")
	_box(Rect2(406,88,103,36),"background")
	_box(Rect2(410,92,3,28),"accent")
	if small:
		for i in 3:
			_box(Rect2(421,95+i*8,67-13*i,3),"text")
	else:
		_text(418,104,"%s-%s" % [data.code,data.rev.replace(".","")],"text_bright",13)
		_text(418,118,["UPLINK","SYSTEM","UTILITY"][group],"text",10)
		for i in 8:
			_box(Rect2(471+i*4,94,2 if number & (1 << i) else 1,16),"text")
		_text(482,120,"%02d" % number,"muted",9)
	for x in [408,506]:
		sample.draw_circle(Vector2(x,144),3,edge,false,1)
		_box(Rect2(x-2,144,4,1),"border_bright")
		for y in range(130,138,3):
			_box(Rect2(x-3,y,7,1),"border")
	_box(Rect2(419,131,76,21),"background")
	_box(Rect2(420,132,74,1),"border_bright")
	for i in 12:
		var x := 423+i*6
		_box(Rect2(x,136,3,12 if i % 4 else 9),"border_bright")
		_box(Rect2(x,136,3,2),"accent")
	_box(Rect2(420,154,74,2),"border")
	sample.draw_set_transform(Vector2.ZERO,0.0,Vector2.ONE)
	sample = null
