extends Control
## Offline developer generator: real MFD shell layout at supported logical
## extents, explicit physical projection, no app/session/preferences.
const Shell = preload("res://ui/mfd_shell.gd")
const ProbeKey = preload("res://tests/shell_bake_probe_key.gd")
const AlertCap = preload("res://ui/instrumentation/instrument_alert_bar.gd")
const MaintenanceCap = preload("res://ui/instrumentation/instrument_maintenance_toggle.gd")
const Profile = preload("res://ui/instrumentation/shell_baked_profile.gd")
const P = preload("res://ui/palettes.gd")
const Report = preload("res://simulation/debug/profile_report.gd")
const TARGETS := [Vector2i(1024,600),Vector2i(1366,768),Vector2i(2560,1440)]
const PAGE_WIDTH := 2048
const PAGE_HEIGHT := 2048
const PAD := 2
var _layout_view: SubViewport
var _shell: Shell
var _capture_view: SubViewport
var _background: ColorRect
var _fascia_background: ColorRect
var _keys: Array[ProbeKey] = []
var _compact: Array[Control] = []
var _compact_bounds: Array[Rect2] = []
var _compact_palette := "amber"
var _compact_state := "normal"
var _label: Label
var _driver := ""
var _report := {}
var _output := ""
var _assets := ""
var _completed := false

func _ready() -> void:
	if DisplayServer.get_name() == "headless" or RenderingServer.get_current_rendering_method() != "gl_compatibility":
		push_error("Real Compatibility display required")
		get_tree().quit(2)
		return
	_driver = RenderingServer.get_current_rendering_driver_name()
	_label = Label.new()
	add_child(_label)
	_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label.text = "MERIDIAN // GENERATING MFD ATLAS"
	_layout_view = SubViewport.new()
	_layout_view.size = Vector2i(1024,600)
	_layout_view.disable_3d = true
	_layout_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_layout_view)
	_shell = Shell.new()
	_layout_view.add_child(_shell)
	_shell.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_shell.configure_slots(["MAIN","ELECTRICAL","COMMS","TECHNICAL","LOGISTICS","DATA","TACTICAL","CONFIG","NETWORK","BACK"],true,0)
	_shell.configure_time_rate("TIME / 1X",1,true)
	_shell.set_fps_overlay_enabled(true)
	_capture_view = SubViewport.new()
	_capture_view.disable_3d = true
	_capture_view.transparent_bg = false
	_capture_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_capture_view)
	_background = ColorRect.new()
	_background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_capture_view.add_child(_background)
	_capture_view.size_2d_override_stretch = true
	_fascia_background = ColorRect.new()
	_fascia_background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_capture_view.add_child(_fascia_background)
	for slot in range(10):
		var key := ProbeKey.new()
		key.mouse_filter = Control.MOUSE_FILTER_IGNORE
		key.paint_path = ProbeKey.Path.SKIN_ONLY
		key.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		_capture_view.add_child(key)
		key.hide()
		_keys.append(key)
	for slot in range(2):
		var cap := Control.new()
		cap.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_capture_view.add_child(cap)
		cap.hide()
		_compact.append(cap)
		_compact_bounds.append(Rect2())
		cap.draw.connect(_draw_compact.bind(slot))
	_output = Report.directory().path_join("shell_bake_generate_v4_%s_%d" % [Time.get_datetime_string_from_system(true).replace(":","-"),OS.get_process_id()])
	_assets = ProjectSettings.globalize_path(Profile.DIRECTORY)
	_report = Report.metadata()
	_report.merge({"protocol":"shell-bake-generate-v4","driver":_driver,"gpu":RenderingServer.get_video_adapter_name(),
		"sources":Profile.source_hashes(),"generator_sha256":FileAccess.get_sha256("res://tests/shell_bake_generate.gd"),"profiles":[],"complete":false})
	if DirAccess.make_dir_recursive_absolute(_output) != OK or DirAccess.make_dir_recursive_absolute(_assets) != OK:
		_fail("Cannot create output directories")
		return
	await _run()

func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		get_tree().quit(0 if _completed else 2)

func _write_report() -> void:
	var file := FileAccess.open(_output.path_join("manifest.json"),FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(_report,"\t"))
		file.close()

func _fail(reason: String) -> void:
	_report["error"] = reason
	_write_report()
	_label.text = "GENERATOR FAILED\n%s\nESC TO EXIT" % reason
	push_error(reason)
	_capture_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_layout_view.render_target_update_mode = SubViewport.UPDATE_DISABLED

static func logical_size(physical: Vector2i) -> Vector2i:
	# Window canvas-items/expand uses truncated expanded logical extents.
	# 2560×1440 is 1066×600, not the nearest integer 1067×600.
	return Vector2i(floori(float(physical.x)*600.0/physical.y),600)

# Compare outside-crop capture pixels to an actual backdrop sample.
static func outside_matches(image: Image, backdrop: Image, crop: Rect2i) -> bool:
	if image == null or backdrop == null or image.get_size() != backdrop.get_size() or not Rect2i(Vector2i.ZERO,image.get_size()).encloses(crop):
		return false
	for y in range(image.get_height()):
		for x in range(image.get_width()):
			if not crop.has_point(Vector2i(x,y)) and image.get_pixel(x,y) != backdrop.get_pixel(x,y):
				return false
	return true

func _draw_compact(index: int) -> void:
	var mode := Profile.compact_mode(_compact_state)
	if index == 0:
		# ALERTS has no disabled state; skip that crop during packing.
		AlertCap.paint_register_skin(_compact[index],_compact_bounds[index],_compact_palette,BaseButton.DRAW_NORMAL if mode == BaseButton.DRAW_DISABLED else mode)
	else:
		MaintenanceCap.paint_maintenance_skin(_compact[index],_compact_bounds[index],_compact_palette,mode)

func _capture() -> Image:
	for key in _keys:
		key.queue_redraw()
	for cap in _compact:
		cap.queue_redraw()
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var image := _capture_view.get_texture().get_image()
	if image != null and not image.is_empty():
		image.convert(Image.FORMAT_RGBA8)
	return image

func _state(state: String) -> void:
	_compact_state = state
	for key in _keys:
		key.configure("" if state == "disabled" else "MAIN","F15","F15")
		key.subsystem_active = state in ["selected","selected_pressed"]
		key.flashing = state in ["pressed","selected_pressed"]

# Mask legal crops with their exact backdrop bytes before testing
# the whole framebuffer. No O(pixels * slots) script loop.
static func outside_bank_matches(image: Image, backdrop: Image, crops: Array[Rect2i]) -> bool:
	if image == null or backdrop == null or image.is_empty() or image.get_size() != backdrop.get_size():
		return false
	var masked := image.duplicate() as Image
	var bounds := Rect2i(Vector2i.ZERO,image.get_size())
	for crop in crops:
		if not bounds.encloses(crop):
			return false
		masked.blit_rect(backdrop,crop,crop.position)
	return masked.get_data() == backdrop.get_data()

# Deterministic shelf packing with two pixels reserved around every region.
static func pack_sizes(sizes: Array[Vector2i], page_width: int = PAGE_WIDTH, page_height: int = PAGE_HEIGHT) -> Dictionary:
	var regions: Array[Rect2i] = []
	var x := 0
	var y := 0
	var row_height := 0
	var used_width := 0
	for extent in sizes:
		var padded := extent + Vector2i(PAD*2,PAD*2)
		if padded.x > page_width or padded.y > page_height or extent.x <= 0 or extent.y <= 0:
			return {}
		if x+padded.x > page_width:
			x = 0
			y += row_height
			row_height = 0
		if y+padded.y > page_height:
			return {}
		regions.append(Rect2i(Vector2i(x+PAD,y+PAD),extent))
		x += padded.x
		row_height = maxi(row_height,padded.y)
		used_width = maxi(used_width,x)
	return {"regions":regions,"size":Vector2i(used_width,y+row_height)}

static func blit_padded(atlas: Image, image: Image, region: Rect2i) -> void:
	atlas.blit_rect(image,Rect2i(Vector2i.ZERO,image.get_size()),region.position)
	for y in range(-PAD,image.get_height()+PAD):
		for x in range(-PAD,image.get_width()+PAD):
			if x < 0 or y < 0 or x >= image.get_width() or y >= image.get_height():
				atlas.set_pixelv(region.position+Vector2i(x,y),image.get_pixel(clampi(x,0,image.get_width()-1),clampi(y,0,image.get_height()-1)))

static func projection_matches(transform: Transform2D, factor: Vector2) -> bool:
	return Profile.near(transform.x,Vector2(factor.x,0)) and Profile.near(transform.y,Vector2(0,factor.y)) and Profile.near(transform.origin,Vector2.ZERO)

func _run() -> void:
	for physical in TARGETS:
		var logical := logical_size(physical)
		_layout_view.size = logical
		_capture_view.size = physical
		_capture_view.size_2d_override = logical
		_background.size = Vector2(logical)
		await get_tree().process_frame
		await get_tree().process_frame
		await get_tree().process_frame
		var factor := Vector2(physical)/Vector2(logical)
		var root_projection := _capture_view.get_final_transform()
		if not projection_matches(root_projection,factor):
			_fail("Viewport stretch projection mismatch")
			return
		for palette in P.IDS:
			_label.text = "MERIDIAN // GENERATING MFD ATLAS\n%s / %s" % [str(physical),palette]
			_shell.apply_palette(palette)
			await get_tree().process_frame
			await get_tree().process_frame
			if _shell.size != Vector2(logical):
				_fail("Shell layout size mismatch")
				return
			var entries := {}
			var captures: Array[Image] = []
			var sizes: Array[Vector2i] = []
			var occupied: Array[Rect2i] = []
			_background.color = P.color(palette,"background")
			_fascia_background.color = P.color(palette,"panel").lerp(P.color(palette,"panel_alt"),0.45)
			_fascia_background.position = _shell.fascia.get_global_rect().position
			_fascia_background.size = _shell.fascia.size
			var by_slot: Array = []
			for slot in range(_shell.buttons.size()):
				_label.text = "MERIDIAN // GENERATING MFD ATLAS\n%s / %s / SLOT %d" % [str(physical),palette,slot+1]
				var button: Control = _shell.buttons[slot]
				var transform := root_projection * button.get_global_transform_with_canvas()
				var crop := Profile.crop_for(transform,button.size)
				var rect := button.get_global_rect()
				if not Rect2i(Vector2i.ZERO,physical).encloses(crop) or crop.size.x <= 0 or crop.size.y <= 0:
					_fail("Key crop outside screen")
					return
				if slot < 7:
					if rect.position.y < _shell.footer_row.get_global_rect().end.y or rect.end.y > float(logical.y):
						_fail("Bottom crop intersects footer or screen edge")
						return
				else:
					if rect.position.x < _shell.content.get_global_rect().end.x + 7.0 or rect.end.y > _shell.fascia.get_global_rect().position.y:
						_fail("Side crop intersects workspace or fascia")
						return
				for other in occupied:
					if other.intersects(crop):
						_fail("Physical key crops overlap")
						return
				occupied.append(crop)
				var key := _keys[slot]
				key.palette_id = palette
				key.theme = P.make_theme(palette)
				key.position = button.get_global_transform_with_canvas().origin
				key.scale = Vector2.ONE
				key.size = button.size
				key.vertical = slot >= 7
				key.hide()
				if not Profile.near(Profile.project(key).origin,transform.origin) or key.size != button.size:
					_fail("Capture key geometry mismatch")
					return
				entries[str(slot)] = {"axis_x":transform.x,"axis_y":transform.y,"origin":transform.origin,
					"extent":button.size,"vertical":slot>=7,"crop":crop,"regions":{}}
				by_slot.append([])
			# Compact crop geometry is the actual register hit rect and
			# maintenance control extent; reflow-dependent mismatch falls back.
			_compact_palette = palette
			var controls: Array[Control] = [_shell.alert_bar,_shell.maintenance_toggle]
			for index in range(controls.size()):
				var control := controls[index]
				var bounds := (_shell.alert_bar as AlertCap).register_rect() if index == 0 else Rect2(Vector2.ZERO,control.size)
				var transform := root_projection * control.get_global_transform_with_canvas()
				var local := transform.translated_local(bounds.position)
				var crop := Profile.crop_for(local,bounds.size)
				if not Rect2i(Vector2i.ZERO,physical).encloses(crop) or crop.size.x <= 0 or crop.size.y <= 0 or not Rect2(Vector2.ZERO,control.size).encloses(bounds):
					_fail("Compact cap outside reserved control")
					return
				for other in occupied:
					if other.intersects(crop):
						_fail("Compact cap crop overlaps another skin")
						return
				occupied.append(crop)
				_compact[index].position = control.get_global_transform_with_canvas().origin
				_compact[index].size = control.size
				# Control's native clip is rounded at physical rasterization.
				# Mirror it on the actual full-size owner, not the hit rect.
				_compact[index].clip_contents = control.clip_contents
				_compact[index].hide()
				_compact_bounds[index] = bounds
				entries[str(index+10)] = {"axis_x":local.x,"axis_y":local.y,"origin":local.origin,
					"extent":bounds.size,"vertical":false,"crop":crop,"regions":{},"clip_contents":control.clip_contents}
				by_slot.append([])
			var backdrop := await _capture()
			if backdrop == null or backdrop.is_empty() or backdrop.get_size() != physical:
				_fail("Full framebuffer backdrop capture invalid")
				return
			for key in _keys:
				key.show()
			for cap in _compact:
				cap.show()
			for state in Profile.STATES:
				_label.text = "MERIDIAN // GENERATING MFD ATLAS V2\n%s / %s / %s" % [str(physical),palette,state]
				_state(state)
				var image := await _capture()
				if image == null or image.is_empty() or image.get_size() != physical or not outside_bank_matches(image,backdrop,occupied):
					_fail("Skin exceeded reserved bank or full capture invalid: %s" % state)
					return
				for slot in range(Profile.SLOT_COUNT):
					if state not in Profile.slot_states(slot):
						continue
					var crop: Rect2i = occupied[slot]
					var clipped := image.get_region(crop)
					var data := clipped.get_data()
					if data == backdrop.get_region(crop).get_data():
						_fail("Blank skin capture: slot %d %s" % [slot,state])
						return
					for prior: Image in by_slot[slot]:
						if data == prior.get_data():
							_fail("Duplicate skin capture: slot %d %s" % [slot,state])
							return
					by_slot[slot].append(clipped)
			# Preserve existing slot-major packing order.
			for slot in range(Profile.SLOT_COUNT):
				for clipped: Image in by_slot[slot]:
					captures.append(clipped)
					sizes.append(clipped.get_size())
			var packing := pack_sizes(sizes)
			if packing.is_empty():
				_fail("Atlas exceeds bounded page")
				return
			var atlas := Image.create_empty(packing.size.x,packing.size.y,false,Image.FORMAT_RGBA8)
			# Unused atlas space is opaque too: no importer alpha-edge repair.
			atlas.fill(Color.BLACK)
			var n := 0
			for slot in range(Profile.SLOT_COUNT):
				for state in Profile.slot_states(slot):
					var region: Rect2i = packing.regions[n]
					blit_padded(atlas,captures[n],region)
					entries[str(slot)].regions[state] = region
					n += 1
			if n != Profile.REGION_COUNT:
				_fail("Unexpected region count")
				return
			var resource_path := Profile.profile_path(_driver,physical,palette)
			var png_path := resource_path.get_basename()+".png"
			if atlas.save_png(ProjectSettings.globalize_path(png_path)) != OK:
				_fail("Atlas save failed")
				return
			var loaded := Image.load_from_file(ProjectSettings.globalize_path(png_path))
			if loaded == null or loaded.is_empty():
				_fail("Atlas PNG reload failed")
				return
			loaded.convert(Image.FORMAT_RGBA8)
			if loaded.get_data() != atlas.get_data():
				_fail("Atlas PNG roundtrip differs")
				return
			var meta := {"schema":Profile.SCHEMA,"driver":_driver,"palette":palette,"physical":physical,
				"logical":Vector2(logical),"sources":Profile.source_hashes(),"atlas_size":atlas.get_size(),"entries":entries}
			var file := FileAccess.open(ProjectSettings.globalize_path(resource_path),FileAccess.WRITE)
			if file == null:
				_fail("Profile save failed")
				return
			file.store_string("[gd_resource type=\"Resource\" load_steps=2 format=3]\n\n[ext_resource type=\"Texture2D\" path=\"%s\" id=\"1_atlas\"]\n\n[resource]\nmetadata/atlas = ExtResource(\"1_atlas\")\n" % png_path)
			for field in meta:
				file.store_string("metadata/%s = %s\n" % [field,var_to_str(meta[field])])
			file.close()
			_report.profiles.append({"resource":resource_path,"png":png_path,"sha256":FileAccess.get_sha256(png_path),
				"physical":str(physical),"logical":str(logical),"palette":palette,"size":str(atlas.get_size()),"rgba8_bytes":atlas.get_width()*atlas.get_height()*4,
				"slots":entries.size(),"regions":n,"geometry":entries,"viewport_projection":str(root_projection),"capture_mode":"full_stretched_viewport","skin_passes":Profile.STATES.size()})
			_write_report()
	_layout_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_capture_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_report["complete"] = _report.profiles.size() == TARGETS.size()*P.IDS.size()
	_completed = _report.complete
	_write_report()
	_label.text = "MERIDIAN // MFD ATLAS GENERATION COMPLETE\n%d profiles\n%s\nESC TO EXIT" % [_report.profiles.size(),_output]
