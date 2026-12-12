extends RefCounted
## Accepted COMMS recess profile, shared by overview and SAT CTRL.
## Pure palette-relative paint; no input, model, or redraw ownership.
## The original B2.1 shell and baked assets retain their own painter.
const P = preload("res://ui/palettes.gd")

static func fascia_ink(palette: String) -> Color:
	var panel := P.color(palette,"panel")
	# Terminal Amber needs chromatic contrast rather than a gray lift.
	# Both source palette inks are opaque; preserve the warm hue.
	if palette == "amber":
		return panel.lerp(P.color(palette,"panel_alt"),0.5)
	return panel.lightened(0.035)

static func strip_rect(rect: Rect2, lip: float, _top_shadow: bool = false) -> Rect2:
	var inset := rect.grow(-lip)
	# Meet the upper lip instead of starting below the face shadow.
	var top := rect.position.y+1.0
	var left := rect.position.x+lip*0.5
	var right := minf(inset.end.x,inset.position.x+lip)
	return Rect2(left,top,maxf(0.0,right-left),maxf(0.0,inset.end.y-top))

static func strip_ink(palette: String) -> Color:
	var shade := P.color(palette,"panel_alt").lerp(P.color(palette,"background"),0.55)
	# A modest reduction in the dark palettes; avoid an overly dark
	# stripe on the light avionics face.
	return shade.darkened(0.035 if shade.get_luminance() > 0.5 else 0.12)

static func draw_recess(target: CanvasItem, rect: Rect2, palette: String, lip: float, top_shadow: bool = false) -> void:
	if rect.size.x <= 2.0*lip or rect.size.y <= 2.0*lip:
		return
	var bg := P.color(palette,"background")
	var inset := rect.grow(-lip)
	target.draw_rect(rect,fascia_ink(palette))
	target.draw_rect(inset,bg)
	if top_shadow:
		target.draw_line(inset.position,Vector2(inset.end.x,inset.position.y),bg.darkened(0.35))
	var strip := strip_rect(rect,lip,top_shadow)
	if strip.has_area():
		target.draw_rect(strip,strip_ink(palette))
	target.draw_line(Vector2(inset.position.x,inset.end.y),inset.end,P.color(palette,"border_bright"))

