extends "res://ui/communications_page.gd"
## First graphical operations instrument; reuses the established equipment readings.
signal command_requested(command: Dictionary)
const ArtGeometry = preload("res://ui/comms_asset_geometry.gd")
const Alerts = preload("res://simulation/station_alerts.gd")
const Conditions = preload("res://simulation/communications/communications_conditions.gd")
const CompactCap = preload("res://ui/instrumentation/compact_instrument_button.gd")
const InstrumentDraw = preload("res://ui/instrumentation/instrument_draw.gd")
const PanelPalette = preload("res://ui/palettes.gd")
const Typography = preload("res://ui/instrumentation/instrument_typography.gd")
const Profiler = preload("res://simulation/debug/simulation_profiler.gd")
const PresentationResources = preload("res://ui/presentation_resources.gd")
var shared_resources: PresentationResources
# Query the current owner attachment at draw time; never keep an ended capture.
var draw_profiler_source: Callable
const UPLINKS := ["SAT-01", "SAT-02", "HF-01"]
const PULSE_SECONDS := 0.82
const ICE_ONSET := 0.05
const ART := {
	"satellite": preload("res://assets/illustrations/comms_satellite.svg"),
	"hf": preload("res://assets/illustrations/comms_hf.svg"),
	"vhf": preload("res://assets/illustrations/comms_vhf.svg"),
	"processor": preload("res://assets/illustrations/comms_processor.svg"),
}
const CANVAS := Vector2(960, 450)
const HEADER_HEIGHT := 38.0
const ANTENNAS := ["SAT-01", "SAT-02", "HF-01", "VHF-01"]
const RACKS := ["NET-01", "NET-02"]
const COLUMN_WIDTH := 240.0
const ANTENNA_STATUS_WIDTH := 230.0
const ANTENNA_ART_SIZE := 148.0
const ANTENNA_BANK_X := 162.0
const ANTENNA_BANK_Y := [106.0, 130.0, 156.0, 180.0, 204.0, 230.0]
const ANTENNA_BAY_TOP := 44.0
const ANTENNA_BAY_BOTTOM := 256.0
const ROUTE_CORRIDOR := Rect2(4, 258, 952, 45)
const ROUTE_FIELD_RIGHT := 588.0
const ROUTE_LANE_TOP := 270.0
const ROUTE_LANE_PITCH := 12.0
const RACK_BAY_ORIGIN := Vector2(4, 305)
const RACK_BAY_SIZE := Vector2(178, 139)
const RACK_BAY_PITCH := 184.0
const RACK_STACK_WIDTH := 84.0
const RACK_ART_SIZE := 110.0
const RACK_ART_WELL_WIDTH := 88.0
const RACK_INDICATOR_TOP := 79.0
const RACK_POWER_Y := 113.0
# Lower instrument row: two-across/five-down condition matrix.
const DETAIL_FRAME := Rect2(372, 305, 216, 131)
const ANNUNCIATOR_FRAME := Rect2(592, 305, 156, 131)
const ACTIVITY_FRAME := Rect2(752, 305, 204, 131)
const FEEDBACK_FRAME := Rect2(372, 436, 584, 14)
const DETAIL_LEFT := 380.0
const DETAIL_WIDTH := 200.0
const ANNUNCIATOR_COLUMNS := 2
const ANNUNCIATOR_ROWS := 5
const ANNUNCIATOR_CAPTIONS := ["ELEC PWR", "HEAT PWR", "POST FAIL", "ICE LOCK", "DRV FAIL"]
const ACTIVITY_LEFT := 758.0
const ACTIVITY_WIDTH := 192.0
const ACTIVITY_ROW_TOP := 324.0
const ACTIVITY_ROW_PITCH := 30.0
var _holder: Control
var _canvas: Control
var _header_canvas: Control
# Ordered body surfaces inherit the same logical canvas as the original.
var _body_canvas: Control
var _routes_canvas: Control
var _pair_canvas: Control
var _equipment_root: Control
var _register_canvas: Control
var _equipment_canvases: Dictionary = {}
var _equipment_order: Array[String] = []
var _body_keys: Dictionary = {}
var _header_key: Array = []
var _header_power: Array = ["--", "--", false]
var _header_readouts: Dictionary = {}
var _reading_faces: Dictionary = {}
var _faceplates: Dictionary = {}
# Shared immutable styles; controls and command bindings remain instance-local.
var _compact_styles: Dictionary = {}
var _traffic_canvas: Control
var _rf_wave_canvas: Control
var _path_glyphs: Array[Node2D] = []
var _traffic_visual_key: Array = []
var _controls: Dictionary = {}
var _cap_banks: Dictionary = {}
var _panel_cap_bank: AntennaCapBank
var _panel_face_bank: EquipmentFaceBank
var _panel_comparison := ""
var _panel_cap_ids: Array[String] = []
var _panel_header_skin: SkinRegion
var _panel_header_plan: Dictionary = {}
var _panel_header_active := false
var _panel_header_test := false
var _panel_header_calls := 0
var _panel_header_us := 0
var _panel_header_skin_calls := 0
var _panel_header_skin_us := 0
var _panel_supply_bank: SupplyHousingBank
var _panel_supply_faces: Array[ReadingFace] = []
var _panel_body_skin: SkinRegion
var _panel_body_plan: Array = []
var _panel_body_key: Array = []
var _panel_body_active := false
var _panel_body_test := false
var _panel_register_grouped := false
var _panel_body_calls := 0
var _panel_body_us := 0
var _panel_body_skin_calls := 0
var _panel_body_skin_us := 0
var _panel_register_calls := 0
var _panel_register_us := 0
var _heat_labels: Dictionary = {}
var _vhf_supply: Label
var _rack_supply: Dictionary = {}
var _predictions: Array = []
var _shared_sat: Dictionary = {}
var _assignment := ""
var _assignment_original := ""
var _assignment_generation := 0
const CHOICES_PER_PAGE := 2
var _choice_source := ""
var _choice_key := ""
var _choice_original := ""
var _choice_values: Array[String] = []
var _choice_candidate := ""
var _choice_page := 0
var _choice_page_label: Label
var _exchange_rows: Array[Label] = []
var _exchange_phases: Array[Label] = []
const ACTIVITY_ROWS := 3
var _activity_canvas: Control
var _annunciator_canvas: Control
var _annunciator_report: Dictionary = {}
var _annunciator_key: Array = []
# Negative means no observable byte fraction; zero is real zero progress.
var _activity_progress: Array[float] = [-1.0, -1.0, -1.0]
var _sat_observation: Label
var _rack_detail: Label
var _hint: Label
var _explicitly_deselected := false
var _bank := 0
var _active_exchanges := 0
var _exchange_label: Label
var _traffic_interval := -2
var _traffic_age := 0.0
var _traffic_pulses: Dictionary = {}
var _fitted_art_cache: Dictionary = {}
var _anchor_cache: Dictionary = {}
var _path_cache: Dictionary = {}
var _region_cache: Dictionary = {}
var _hatch_cache: Dictionary = {}
var _stale_faults: Dictionary = {}
var _stale_ice: Dictionary = {}

func _ready() -> void:
	if shared_resources == null:
		shared_resources = PresentationResources.new()
	_compact_styles = shared_resources.comms_styles
	_fitted_art_cache = shared_resources.comms_fitted_art
	_anchor_cache = shared_resources.comms_anchors
	_region_cache = shared_resources.comms_regions
	_path_cache = shared_resources.comms_paths
	_hatch_cache = shared_resources.comms_hatches
	set_process(false)
	visibility_changed.connect(_visibility_changed)
	_holder = Control.new()
	_holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(_holder)
	_canvas = Control.new()
	_canvas.size = CANVAS
	_holder.add_child(_canvas)
	_canvas.gui_input.connect(_diagram_input)
	_create_body_layers()
	_header_canvas = HeaderFace.new()
	_header_canvas.name = "CommsHeader"
	_header_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_header_canvas.size = Vector2(CANVAS.x, HEADER_HEIGHT)
	_holder.add_child(_header_canvas)
	_header_canvas.draw.connect(_draw_header)
	# Only the small live effects rebuild their draw commands each frame.
	# Inherit the diagram's logical coordinates and scaling; stay below controls.
	_traffic_canvas = Control.new()
	_traffic_canvas.name = "TrafficEffects"
	_traffic_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_traffic_canvas.size = CANVAS
	_canvas.add_child(_traffic_canvas)
	_traffic_canvas.draw.connect(_draw_traffic)
	_rf_wave_canvas = Control.new()
	_rf_wave_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rf_wave_canvas.size = CANVAS
	_traffic_canvas.add_child(_rf_wave_canvas)
	_rf_wave_canvas.draw.connect(_draw_rf_waves)
	# Maximum three arrows per direction per physical uplink.
	for i in range(UPLINKS.size() * 6):
		var glyph := TrafficGlyph.new()
		glyph.ink = _ink("text_bright")
		_traffic_canvas.add_child(glyph)
		glyph.hide()
		_path_glyphs.append(glyph)
	_holder.gui_input.connect(_blank_workspace_input)
	_holder.resized.connect(_fit_canvas)
	_fit_canvas()
	_register = VBoxContainer.new()
	_register.hide()
	_canvas.add_child(_register)
	# EQUIP's shared row refresh owns the supply aggregation; only the
	# independent header presents it on COMMS.
	_summary = _placed_label(Rect2(), 11, "muted")
	_summary.hide()
	# Global navigation occupies the right end of the routing corridor.
	_make_button("catalogue", "open", Rect2(845, 266, 107, 28))
	_detail_title = _placed_label(Rect2(DETAIL_LEFT, 320, DETAIL_WIDTH, 14), 12, "text_bright")
	_status = _placed_label(Rect2(DETAIL_LEFT, 334, DETAIL_WIDTH, 13), 10, "accent")
	_power = _placed_label(Rect2(DETAIL_LEFT, 347, DETAIL_WIDTH, 13), 10, "text")
	# EQUIP owns the full POST widgets. COMMS only draws the local POST bar.
	_hf_detail = _detail_group()
	_hf_status = _label(_hf_detail, "", 10, "text_bright")
	_hf_config = _label(_hf_detail, "", 10, "text")
	_hf_signal = _label(_hf_detail, "", 10, "text")
	_hf_activity = _label(_hf_detail, "", 10, "text")
	_hf_record = _label(_hf_detail, "", 10, "muted")
	_sat_detail = _detail_group()
	_sat_status = _label(_sat_detail, "", 10, "text_bright")
	_sat_heat = _label(_sat_detail, "", 10, "text")
	_sat_pass = _label(_sat_detail, "", 10, "text")
	_sat_observation = _label(_sat_detail, "", 10, "text")
	for group in [_hf_detail, _sat_detail]:
		for child in group.get_children():
			if child is Label:
				child.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_rack_detail = _placed_label(Rect2(DETAIL_LEFT, 360, DETAIL_WIDTH, 42), 10, "text")
	_hint = _placed_label(Rect2(DETAIL_LEFT, 403, DETAIL_WIDTH, 13), 10, "muted")
	_exchange_label = _placed_label(Rect2(ACTIVITY_LEFT, 307, ACTIVITY_WIDTH, 15), 11, "text_bright")
	_activity_canvas = _new_body_layer(_canvas, "ActivityProgress")
	_activity_canvas.draw.connect(_draw_activity_progress)
	_annunciator_canvas = SkinRegion.new()
	_annunciator_canvas.name = "ConditionAnnunciators"
	_annunciator_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_annunciator_canvas.size = CANVAS
	_canvas.add_child(_annunciator_canvas)
	_annunciator_canvas.draw.connect(_draw_annunciators)
	for i in range(ACTIVITY_ROWS):
		var y := ACTIVITY_ROW_TOP + float(i)*ACTIVITY_ROW_PITCH
		_exchange_rows.append(_placed_label(Rect2(ACTIVITY_LEFT, y, ACTIVITY_WIDTH, 13), 10, "text_bright"))
		_exchange_phases.append(_placed_label(Rect2(ACTIVITY_LEFT, y+12, ACTIVITY_WIDTH, 13), 10, "text"))
	_make_button("activity", "network", Rect2(ACTIVITY_LEFT, 416, ACTIVITY_WIDTH, 19))
	_set_control(_controls["activity/network"], "NETWORK / ACTIVITY", {"domain":"navigation", "action":"network", "target":"", "value":""}, true)
	# Use the actual line height (including font metrics), not a 12-unit
	# nominal label inside a 13-unit strip.
	_result = _placed_label(Rect2(DETAIL_LEFT, FEEDBACK_FRAME.position.y, FEEDBACK_FRAME.size.x-16, FEEDBACK_FRAME.size.y), 9, "muted")
	for i in range(CHOICES_PER_PAGE):
		_make_button("choice","row"+str(i),Rect2(DETAIL_LEFT,360+i*22,DETAIL_WIDTH,20))
		_controls["choice/row"+str(i)].hide()
	_make_button("choice","prev",Rect2(DETAIL_LEFT,403,52,15))
	_make_button("choice","next",Rect2(DETAIL_LEFT+DETAIL_WIDTH-52,403,52,15))
	_controls["choice/prev"].hide()
	_controls["choice/next"].hide()
	_choice_page_label = _placed_label(Rect2(DETAIL_LEFT+56,403,DETAIL_WIDTH-112,15),10,"muted")
	_choice_page_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_choice_page_label.hide()
	for i in range(3):
		var button_width := (DETAIL_WIDTH - 8.0) / 3.0
		_make_button("register", ["inspect", "detail", "equip"][i], Rect2(DETAIL_LEFT+float(i)*(button_width+4.0), 418, button_width, 17))
		_controls["register/"+["inspect","detail","equip"][i]].hide()
	for id in UPLINKS + RACKS:
		var at := _routing_port(id)
		_make_button(id, "port", Rect2(at-Vector2(9,9),Vector2(18,18)))
	_result.text = "COMMAND CHANNEL READY"
	for id in ANTENNAS:
		var x := float(ANTENNAS.find(id)) * 240.0
		if id.begins_with("SAT"):
			_make_button_row(id, ["off", "anti", "deice"], 81, 72)
			_heat_labels[id] = _placed_label(Rect2(x+10, 104, 144, 18), 10, "text")
			_heat_labels[id].horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
			_make_antenna_bank(id, ["target", "track", "connect", "assign", "upload", "power"])
		elif id == "HF-01":
			_make_antenna_bank(id, ["channel", "connect", "assign", "query", "", "power"])
		else:
			_make_antenna_bank(id, ["", "", "", "", "", "power"])
			# Only actual local supply is available for this receiver.
			_vhf_supply = _placed_label(Rect2(x+ANTENNA_BANK_X, 121, 68, 34), 10, "text")
	for id in RACKS:
		var bay := _rack_bay_rect(id)
		var x := bay.position.x + 90.0
		_rack_supply[id] = _placed_label(Rect2(bay.position + Vector2(94, 48), Vector2(80, 30)), 10, "text")
		_make_button(id, "power", Rect2(Vector2(x, bay.position.y + RACK_POWER_Y), Vector2(RACK_STACK_WIDTH, 22)))
	_create_antenna_cap_banks()

# Group the dense, nonoverlapping antenna command banks. Remaining caps
# use their own prepared skin; socket/preview and hit ownership stay native.
func _create_antenna_cap_banks() -> void:
	for id in UPLINKS:
		var bank := AntennaCapBank.new()
		bank.name = "CapBank_"+id.replace("-","_")
		bank.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bank.size = CANVAS
		_canvas.add_child(bank)
		for key in _controls:
			if String(key).begins_with(id+"/") and _controls[key] is CompactCap:
				bank.add_cap(_controls[key])
		bank.set_grouped(true)
		_cap_banks[id] = bank

# Standalone comparison only. The production/default path retains its
# original regions. The fresh benchmark fixture never switches ownership
# while a command is held; ordinary gameplay does not call this method.
func configure_panel_comparison(mode: String, allow_headless_for_test: bool = false) -> String:
	if not _panel_comparison.is_empty() or mode not in ["reference","caps","faceplates","combined","header","supply","displays","bays","registers","body"]:
		return "invalid or repeated panel comparison"
	var group_caps := mode in ["caps","combined","header","supply","displays","bays","registers","body"]
	var group_faces := mode in ["faceplates","combined","header","supply","displays","bays","registers","body"]
	var cap_plans: Array = []
	var candidate_caps: Array[CompactCap] = []
	for id in ANTENNAS + RACKS:
		for key in _controls:
			var cap = _controls[key]
			if String(key).begins_with(id+"/") and cap is CompactCap:
				if cap.get_parent() != _canvas or cap.rotation != 0.0 or cap.scale != Vector2.ONE:
					return "unsupported authored cap placement"
				var plan := InstrumentDraw.compact_button_plan(Rect2(cap.position,cap.size),cap.text,palette_id,PanelPalette.technical_font(),cap.get_theme_font_size("font_size"),cap.get_draw_mode(),cap.lamp,cap.indicator_on,cap.has_focus())
				if plan.is_empty():
					return "empty authored cap plan"
				# Hidden coupled-mode controls still reserve authored footprints;
				# the bank skips their paint until they become visible again.
				cap_plans.append(plan)
				candidate_caps.append(cap)
				_panel_cap_ids.append(String(key))
	var face_plans: Array = []
	for id in ANTENNAS + RACKS:
		var face: EquipmentFace = _faceplates.get(id)
		if not is_instance_valid(face):
			return "missing authored faceplate "+id
		var row := face.get_parent() as Button
		if row == null or row.get_parent() != _canvas or not row.visible or row.rotation != 0.0 or row.scale != Vector2.ONE or face.position != Vector2.ZERO or face.size != row.size or face.rotation != 0.0 or face.scale != Vector2.ONE:
			return "unsupported authored faceplate placement "+id
		var plan := face.plan(row.position)
		if plan.is_empty():
			return "empty authored faceplate plan "+id
		face_plans.append(plan)
	if candidate_caps.is_empty() or face_plans.size() != ANTENNAS.size()+RACKS.size() or not InstrumentDraw.compact_bank_disjoint(cap_plans+face_plans):
		return "panel paint footprints overlap or unsupported source"
	if not allow_headless_for_test:
		if group_caps and InstrumentDraw.panel_cap_phases(cap_plans).is_empty():
			return "unsupported panel cap paint source or font envelope"
		if group_faces and InstrumentDraw.faceplate_bank_phases(face_plans).is_empty():
			return "unsupported panel faceplate paint source or font envelope"
	# Native physical hairlines need at least one projected pixel per
	# logical unit for the existing one-unit disjoint footprint guard.
	if mode != "reference" and not allow_headless_for_test and not InstrumentDraw.compact_matrix_supported(_canvas):
		return "panel comparison requires supported unit-or-larger Compatibility projection"
	_panel_comparison = mode
	for bank in _cap_banks.values():
		bank.paint_probe = true
	for cap in _controls.values():
		if cap is CompactCap:
			cap.paint_probe = true
	for face in _faceplates.values():
		face.paint_probe = true
	if group_caps:
		_panel_cap_bank = AntennaCapBank.new()
		_panel_cap_bank.name = "PanelCapPilot"
		_panel_cap_bank.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_panel_cap_bank.size = CANVAS
		_panel_cap_bank.panel_grouping = true
		_panel_cap_bank.paint_probe = true
		_canvas.add_child(_panel_cap_bank)
		# The old banks stay available as reference owners but submit no
		# paint in this detached case. Native controls are never reparented.
		for bank in _cap_banks.values():
			bank.hide()
		for cap in candidate_caps:
			_panel_cap_bank.add_cap(cap)
		_panel_cap_bank.set_grouped(true)
	if group_faces:
		_panel_face_bank = EquipmentFaceBank.new()
		_panel_face_bank.name = "PanelFaceplatePilot"
		_panel_face_bank.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_panel_face_bank.size = CANVAS
		_canvas.add_child(_panel_face_bank)
		for id in ANTENNAS + RACKS:
			_panel_face_bank.add_face(_faceplates[id])
	# The five authored power/heat labels stay in their original positions.
	# Their native value surfaces retain their original texture filter.
	for label in [_heat_labels["SAT-01"],_heat_labels["SAT-02"],_vhf_supply,_rack_supply["NET-01"],_rack_supply["NET-02"]]:
		var face: ReadingFace = _reading_faces.get(label)
		if not is_instance_valid(face):
			return "missing authored supply readout"
		face.paint_probe = true
		_panel_supply_faces.append(face)
	if mode in ["header","displays","bays","registers","body"]:
		_panel_header_test = allow_headless_for_test
		_panel_header_skin = SkinRegion.new()
		_panel_header_skin.name = "HeaderHousingPilot"
		_panel_header_skin.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_panel_header_skin.size = _header_canvas.size
		_panel_header_skin.show_behind_parent = true
		_header_canvas.add_child(_panel_header_skin)
		_panel_header_skin.draw.connect(_draw_panel_header_skin)
		_sync_panel_header()
		if not _panel_header_active and not allow_headless_for_test:
			return "unsupported header panel footprint or projection"
	if mode in ["supply","displays","bays","registers","body"]:
		_panel_supply_bank = SupplyHousingBank.new()
		_panel_supply_bank.name = "SupplyHousingPilot"
		_panel_supply_bank.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_panel_supply_bank.size = CANVAS
		_panel_supply_bank.allow_headless_for_test = allow_headless_for_test
		_canvas.add_child(_panel_supply_bank)
		# Behind the earliest supply label, still above the original body
		# and traffic layers. All intervening authored controls are separate.
		var first := _canvas.get_child_count()-1
		for face in _panel_supply_faces:
			first = mini(first,face.get_parent().get_index())
		_canvas.move_child(_panel_supply_bank,first)
		for face in _panel_supply_faces:
			_panel_supply_bank.add_face(face)
		_panel_supply_bank.refresh()
		if not _panel_supply_bank.active and not allow_headless_for_test:
			return "unsupported supply panel footprint or projection"
	if mode in ["bays","body"]:
		_panel_body_test = allow_headless_for_test
		_panel_body_skin = SkinRegion.new()
		_panel_body_skin.name = "FixedBayPilot"
		_panel_body_skin.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_panel_body_skin.size = CANVAS
		_equipment_root.add_child(_panel_body_skin)
		_equipment_root.move_child(_panel_body_skin,0)
		_panel_body_skin.draw.connect(_draw_panel_body_skin)
		_sync_panel_body_skin()
		if not _panel_body_active:
			return "unsupported fixed bay paint order or projection"
	if mode in ["registers","body"]:
		_panel_register_grouped = true
		_register_canvas.queue_redraw()
	return ""

# Snapshot only at benchmark boundaries. Counts/times include actual
# painted cap/face callbacks (preparation + submission, not GPU timing).
func panel_comparison_metrics() -> Dictionary:
	var cap_calls := 0
	var cap_us := 0
	var face_calls := 0
	var face_us := 0
	for bank in _cap_banks.values():
		cap_calls += int(bank.paint_calls)
		cap_us += int(bank.paint_us)
	for cap in _controls.values():
		if cap is CompactCap:
			cap_calls += cap.paint_calls
			cap_us += cap.paint_us
	for face in _faceplates.values():
		face_calls += int(face.paint_calls)
		face_us += int(face.paint_us)
	if is_instance_valid(_panel_cap_bank):
		cap_calls += _panel_cap_bank.paint_calls
		cap_us += _panel_cap_bank.paint_us
	if is_instance_valid(_panel_face_bank):
		face_calls += _panel_face_bank.paint_calls
		face_us += _panel_face_bank.paint_us
	var supply_calls := 0
	var supply_us := 0
	for face in _panel_supply_faces:
		supply_calls += face.paint_calls
		supply_us += face.paint_us
	if is_instance_valid(_panel_supply_bank):
		supply_calls += _panel_supply_bank.paint_calls
		supply_us += _panel_supply_bank.paint_us
	return {"cap_calls":cap_calls,"cap_us":cap_us,"face_calls":face_calls,"face_us":face_us,
		"header_calls":_panel_header_calls,"header_us":_panel_header_us,"header_skin_calls":_panel_header_skin_calls,"header_skin_us":_panel_header_skin_us,
		"supply_calls":supply_calls,"supply_us":supply_us,
		"body_calls":_panel_body_calls,"body_us":_panel_body_us,"body_skin_calls":_panel_body_skin_calls,"body_skin_us":_panel_body_skin_us,
		"register_calls":_panel_register_calls,"register_us":_panel_register_us}

func _make_button_row(id: String, keys: Array, y: float, button_width: float) -> void:
	var gap := 4.0
	var width := keys.size()*button_width + (keys.size()-1)*gap
	var left := ANTENNAS.find(id)*COLUMN_WIDTH + (COLUMN_WIDTH-width)*0.5
	for i in range(keys.size()):
		_make_button(id, keys[i], Rect2(left+i*(button_width+gap), y, button_width, 20))

func _make_antenna_bank(id: String, keys: Array) -> void:
	var x := float(ANTENNAS.find(id)) * COLUMN_WIDTH
	for i in range(keys.size()):
		# Deliberate empty slots retain a common power-control location.
		if not String(keys[i]).is_empty():
			_make_button(id, keys[i], Rect2(x+ANTENNA_BANK_X, ANTENNA_BANK_Y[i], 68, 22))

func _antenna_bay_rect(id: String) -> Rect2:
	return Rect2(float(ANTENNAS.find(id))*COLUMN_WIDTH+4, ANTENNA_BAY_TOP,
		COLUMN_WIDTH-8, ANTENNA_BAY_BOTTOM-ANTENNA_BAY_TOP)

func _rack_bay_rect(id: String) -> Rect2:
	return Rect2(RACK_BAY_ORIGIN + Vector2(float(RACKS.find(id))*RACK_BAY_PITCH, 0), RACK_BAY_SIZE)

func _rack_art_well(id: String) -> Rect2:
	var bay := _rack_bay_rect(id)
	return Rect2(bay.position, Vector2(RACK_ART_WELL_WIDTH, bay.size.y))

func _rack_indicator_rect(id: String) -> Rect2:
	var bay := _rack_bay_rect(id)
	return Rect2(bay.position + Vector2(90, RACK_INDICATOR_TOP), Vector2(RACK_STACK_WIDTH, RACK_POWER_Y - RACK_INDICATOR_TOP))

func _rack_io_point(id: String) -> Vector2:
	return _rack_indicator_rect(id).position + Vector2(57, 28)

func _routing_port(id: String) -> Vector2:
	if id in RACKS:
		# Independent socket at the upper face of the artwork compartment.
		# Its short internal lead meets the authored cabinet port.
		return Vector2(_anchor(id, "data_port").x, _rack_bay_rect(id).position.y + 10.0)
	# Align all three source sockets along the bottom of their instrument
	# frames. The original asset anchor stays the physical lead endpoint.
	return Vector2(_anchor(id, "data_port").x, ANTENNA_BAY_BOTTOM - 10.0)

func _fit_canvas() -> void:
	# Match Electrical and Logistics: width-limited chrome, independent
	# of the height-fitted schematic and its local hit geometry.
	var chrome := minf(1.0, _holder.size.x / CANVAS.x)
	if chrome <= 0.0:
		return
	var header_pixels := HEADER_HEIGHT * chrome
	var body_height := CANVAS.y - HEADER_HEIGHT
	var available := maxf(0.0, _holder.size.y - header_pixels)
	var factor := maxf(0.001, minf(_holder.size.x / CANVAS.x, available / body_height))
	var next_scale := Vector2.ONE * factor
	var next_position := Vector2((_holder.size.x - CANVAS.x * factor) * 0.5,
		header_pixels + (available - body_height * factor) * 0.5 - HEADER_HEIGHT * factor)
	if _canvas.scale != next_scale:
		_canvas.scale = next_scale
	if _canvas.position != next_position:
		_canvas.position = next_position
	var header_size := Vector2(_holder.size.x / chrome, HEADER_HEIGHT)
	if _header_canvas.size != header_size:
		_header_canvas.size = header_size
	if _header_canvas.scale != Vector2.ONE * chrome:
		_header_canvas.scale = Vector2.ONE * chrome
		_header_canvas.queue_redraw()
	_invalidate_header_if_changed()
	if is_instance_valid(_panel_header_skin):
		_panel_header_skin.size = _header_canvas.size
		_sync_panel_header()
	if is_instance_valid(_panel_supply_bank):
		_panel_supply_bank.refresh()
	if is_instance_valid(_panel_body_skin):
		_sync_panel_body_skin()

func _placed_label(rect: Rect2, font_size: int, role: String) -> Label:
	var label := _label(_canvas, "", font_size, role)
	label.position = rect.position
	label.size = rect.size
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label

func _detail_group() -> VBoxContainer:
	var group := VBoxContainer.new()
	group.position = Vector2(DETAIL_LEFT, 360)
	group.size = Vector2(DETAIL_WIDTH, 58)
	group.clip_contents = true
	group.mouse_filter = Control.MOUSE_FILTER_IGNORE
	group.add_theme_constant_override("separation", 0)
	_canvas.add_child(group)
	return group

# The shared theme has 8 px horizontal padding on each side. Compact
# local controls use smaller margins so captions cannot expand their bays.
func _compact_button(b: Button) -> void:
	b.clip_text = true
	for state in ["normal", "hover", "pressed", "disabled"]:
		var style: StyleBox = b.get_theme_stylebox(state)
		if style.content_margin_left != 3.0 or style.content_margin_top != 2.0:
			var key := [palette_id, state]
			var cached: Dictionary = shared_resources.comms_source_styles.get(key, {})
			if cached.is_empty() or not is_same(cached.source, style):
				var compact := style.duplicate() as StyleBox
				compact.content_margin_left = 3.0
				compact.content_margin_right = 3.0
				compact.content_margin_top = 2.0
				compact.content_margin_bottom = 2.0
				cached = {"source": style, "compact": compact}
				shared_resources.comms_source_styles[key] = cached
			b.add_theme_stylebox_override(state, cached.compact)

# Reuse final compact resources, not full-margin styles followed by a
# second override. Only replace a theme slot when its resource changes.
func _set_compact_style(b: Button, state: String, fill: String, border: String) -> void:
	var key := [palette_id, fill, border]
	if not _compact_styles.has(key):
		var style := Palettes.style(palette_id, fill, border)
		style.content_margin_left = 3.0
		style.content_margin_right = 3.0
		style.content_margin_top = 2.0
		style.content_margin_bottom = 2.0
		_compact_styles[key] = style
	var retained: StyleBox = _compact_styles[key]
	if not b.has_theme_stylebox_override(state) or not is_same(b.get_theme_stylebox(state), retained):
		b.add_theme_stylebox_override(state, retained)

func _make_button(id: String, key: String, rect: Rect2) -> void:
	# Sockets and preview rows/paging are specialized interaction surfaces.
	# Caps deliberately retain this instrument's single existing dispatcher.
	var tactile := key != "port" and id != "choice"
	var b: Button = CompactCap.new() if tactile else Button.new()
	if b is CompactCap:
		b.palette_id = palette_id
		b.lamp = id.begins_with("SAT") and key in ["off", "anti", "deice"]
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 9 if rect.size.y < 20.0 or (b is CompactCap and b.lamp) else 10)
	_canvas.add_child(b)
	if b is CompactCap and id not in UPLINKS:
		b.set_prepared_individual(true)
	if not tactile:
		_compact_button(b)
	b.position = rect.position
	b.size = rect.size
	b.button_down.connect(_capture_command.bind(b))
	b.pressed.connect(_pointer_command.bind(b))
	_controls[id + "/" + key] = b

func _capture_command(b: Button) -> void:
	b.set_meta("held_command", b.get_meta("command", {}).duplicate(true))
	b.set_meta("held_generation", _assignment_generation)

func _pointer_command(b: Button) -> void:
	var cmd: Dictionary = b.get_meta("held_command", {})
	if b.has_meta("held_command"):
		b.remove_meta("held_command")
	if b.disabled or not b.visible or cmd.is_empty() or cmd != b.get_meta("command", {}) or b.get_meta("held_generation", -1) != _assignment_generation:
		return
	if cmd.action not in ["assign_to","cancel","unassign","choice_pick","choice_apply","choice_page"] and cmd.target in ANTENNAS + RACKS:
		select_device(cmd.target)
	execute_command(cmd)

func _set_control(b: Button, caption: String, cmd: Dictionary, enabled: bool) -> void:
	if b.has_meta("held_command") and (not enabled or b.get_meta("held_command") != cmd):
		b.remove_meta("held_command")
	var visual_changed := b.text != caption or b.disabled == enabled
	if b.text != caption:
		b.text = caption
	if b.disabled == enabled:
		b.disabled = not enabled
	if visual_changed and b is CompactCap:
		b.refresh_appearance()
	if not b.has_meta("command") or b.get_meta("command") != cmd:
		b.set_meta("command",cmd)

func _button(id: String, key: String, caption: String, domain: String, action: String, value: String, enabled: bool, binding: Array = []) -> void:
	var b: Button = _controls[id + "/" + key]
	var command := {"domain": domain, "action": action, "target": id, "value": value}
	if not binding.is_empty():
		command["binding"] = binding
	_set_control(b, caption, command, enabled and not _preview_active())

func _preview_active() -> bool:
	return not _assignment.is_empty() or not _choice_source.is_empty()

func _choice_options(key: String) -> Array[String]:
	var values: Array[String] = []
	if key == "channel":
		values.assign(["A","B"])
	elif key == "target":
		for prediction in _predictions:
			values.append(str(prediction.id))
	return values

func _setting_value(id: String, key: String) -> String:
	if key == "channel":
		return str(_hf_snapshot.get("channel",""))
	return str(_sat_snapshot.get(id,{}).get("target",""))

func _setting_available(id: String, key: String) -> bool:
	if _coupled() and key == "target":
		return false
	if (key == "channel" and id != "HF-01") or (key == "target" and not _sat_snapshot.has(id)) or key not in ["target","channel"]:
		return false
	var data := _uplink_data(id)
	return not data.is_empty() and not data.get("active",false) and (key != "target" or not _sat_snapshot[id].track_requested)

func _choice_valid() -> bool:
	return not _choice_source.is_empty() and selected_id == _choice_source and _setting_available(_choice_source,_choice_key) and _setting_value(_choice_source,_choice_key) == _choice_original and _choice_options(_choice_key) == _choice_values

func _choose_setting(id: String, key: String) -> void:
	if _preview_active() or not _setting_available(id,key):
		return
	var values := _choice_options(key)
	if values.is_empty():
		return
	select_device(id)
	_choice_source = id
	_choice_key = key
	_choice_original = _setting_value(id,key)
	_choice_candidate = _choice_original
	_choice_values = values
	_choice_page = maxi(0,_choice_values.find(_choice_original))/CHOICES_PER_PAGE
	_assignment_generation += 1
	_sync_rows()
	_update_detail()
	selection_changed.emit()

func _clear_choice() -> void:
	_choice_source = ""
	_choice_key = ""
	_choice_original = ""
	_choice_candidate = ""
	_choice_values.clear()
	_choice_page = 0
	_assignment_generation += 1

func _cancel_choice() -> void:
	if _choice_source.is_empty():
		return
	_clear_choice()
	_sync_rows()
	_update_detail()
	selection_changed.emit()

func _pick_choice(value: String) -> void:
	if not _choice_valid() or value not in _choice_values:
		return
	if value != _choice_candidate:
		_choice_candidate = value
		_assignment_generation += 1
		_update_detail()
		selection_changed.emit()

func _change_choice_page(value: String) -> void:
	if not _choice_valid():
		return
	var page_count := ceili(float(_choice_values.size())/CHOICES_PER_PAGE)
	var next := clampi(value.to_int(),0,page_count-1)
	if next != _choice_page:
		_choice_page = next
		_assignment_generation += 1
		_update_detail()
		selection_changed.emit()

func _apply_choice(value: String) -> void:
	if not _choice_valid() or value != _choice_candidate or value == _choice_original or value not in _choice_values:
		return
	var id := _choice_source
	var key := _choice_key
	_cancel_choice()
	command_requested.emit({"domain":"hf" if key == "channel" else "satellite","action":key,"target":id,"value":value})

func _choice_row_text(value: String) -> String:
	var prefix := "> " if value == _choice_candidate else "  "
	var identity := ("CH "+value) if _choice_key == "channel" else value
	var current := " *" if value == _choice_original else "  "
	if _choice_key == "target":
		for prediction in _predictions:
			if prediction.id == value:
				var seconds: int = prediction.seconds_remaining if prediction.visible else prediction.seconds_to_start
				return "%s%-8s%s  %s %02d:%02d" % [prefix,identity,current,"PRED LOS" if prediction.visible else "PRED AOS",seconds/60,seconds%60]
	return prefix+identity+current+(" / CURRENT PRESET" if value == _choice_original else "")

func _update_choice_register() -> void:
	_hf_detail.hide()
	_sat_detail.hide()
	_detail_title.text = _choice_source+" / "+("TARGET SELECT" if _choice_key == "target" else "CHANNEL SELECT")
	_status.text = "CURRENT: "+(_choice_original if not _choice_original.is_empty() else "--")
	_set_label_ink(_status, _ink("accent"))
	_power.text = "PENDING: "+(_choice_candidate if not _choice_candidate.is_empty() else "--")+"  (* CURRENT)"
	for i in range(CHOICES_PER_PAGE):
		var b: Button = _controls["choice/row"+str(i)]
		var index := _choice_page*CHOICES_PER_PAGE+i
		b.visible = index < _choice_values.size()
		if not b.visible:
			continue
		var value := _choice_values[index]
		_set_control(b,_choice_row_text(value),{"domain":"local","action":"choice_pick","target":_choice_source,"value":value},true)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		var chosen := value == _choice_candidate
		_set_compact_style(b, "normal", "active_bg" if chosen else "panel", "accent" if chosen else "border")
	var pages := ceili(float(_choice_values.size())/CHOICES_PER_PAGE)
	for key in ["prev","next"]:
		var b: Button = _controls["choice/"+key]
		var dest := _choice_page+(-1 if key == "prev" else 1)
		b.visible = pages > 1
		_set_control(b,"PREV" if key == "prev" else "NEXT",{"domain":"local","action":"choice_page","target":_choice_source,"value":str(dest)},dest >= 0 and dest < pages)
	_choice_page_label.visible = pages > 1
	_choice_page_label.text = "PAGE %d / %d" % [_choice_page+1,pages]
	_register_button("inspect","APPLY","choice_apply",not _choice_candidate.is_empty() and _choice_candidate != _choice_original,"local",_choice_candidate)
	_register_button("detail","CANCEL","cancel",true,"local")
	_register_button("equip","","",false)

func _hide_choice_register() -> void:
	for key in ["row0","row1","prev","next"]:
		_controls["choice/"+key].hide()
	_choice_page_label.hide()

func refresh(devices: Array[Dictionary], electrical: Dictionary, hf: Dictionary, scenario_now: int, satellite: Dictionary) -> void:
	_predictions = satellite.predictions
	var previous_mode := _coupled()
	var previous_tx: String = _shared_sat.get("tx", "")
	_shared_sat = satellite.get("long_range", {})
	if previous_mode != _coupled() or (_coupled() and previous_tx != _shared_sat.tx):
		if _assignment.begins_with("SAT"):
			_assignment = ""
			_assignment_original = ""
			_assignment_generation += 1
		if _choice_source.begins_with("SAT"):
			_clear_choice()
	var local := satellite
	if _coupled():
		# Keep dormant ordinary sessions out of the physical equipment view.
		# Paired controls and routing use the single shared reading separately.
		local = satellite.duplicate(true)
		for id in local.units:
			var view: Dictionary = local.units[id].data
			view.rack = ""
			view.state = "COUPLED"
			view.active = false
			view.can_connect = false
			view.can_transfer = false
			view.transfer = "IDLE"
	super.refresh(devices, electrical, hf, scenario_now, local)
	_invalidate_header_if_changed()

func _coupled() -> bool:
	return _shared_sat.get("mode", "STANDARD") == "LONG RANGE"

# These are phase-local observations, not end-to-end completion estimates.
# Waiting/handshake phases deliberately have no bar.
func _activity_entry(heading: String, phase: String, bytes: int = 0, total: int = 0, show_bar: bool = true) -> Dictionary:
	return {"heading":heading, "phase":phase + _byte_progress(bytes, total), "phase_name":phase,
		"byte_value":("%.1f/%.1f" % [bytes/1024.0,total/1024.0] if total >= 1024 else "%d/%d" % [bytes,total]) if total > 0 else "",
		"byte_unit":" KiB" if total >= 1024 else "B",
		"fraction":clampf(float(bytes) / float(total), 0.0, 1.0) if show_bar and total > 0 else -1.0}

func refresh_network(snapshot: Dictionary) -> void:
	var active: Array[Dictionary] = []
	if _hf_snapshot.get("transfer", "") in ["TX REQUEST", "WAIT REPLY", "RX RESPONSE"]:
		var h := _hf_snapshot
		var heading := "HF-01 / "+str(h.relay_id)+" STATUS"
		if h.transfer == "TX REQUEST":
			active.append(_activity_entry(heading, h.transfer, h.sent_bytes, h.request_bytes))
		elif h.transfer == "RX RESPONSE":
			active.append(_activity_entry(heading, h.transfer, h.received_bytes, h.response_bytes))
		else:
			active.append(_activity_entry(heading, h.transfer))
	for id in UPLINKS:
		if not _sat_snapshot.has(id):
			continue
		var sat: Dictionary = _sat_snapshot[id]
		var data: Dictionary = sat.data
		if data.transfer in ["REQUEST", "TRANSFER", "WAIT ACK"]:
			var heading: String = str(id)+" / "+str(sat.target)+" "+str(data.direction)
			active.append(_activity_entry(heading, data.transfer, data.bytes, data.total, data.transfer == "TRANSFER"))
	if _coupled():
		var shared: Dictionary = _shared_sat.data
		if shared.transfer in ["REQUEST", "TRANSFER", "WAIT ACK"]:
			active.append(_activity_entry("SAT-LR / "+str(shared.direction), shared.transfer,
				shared.bytes, shared.total, shared.transfer == "TRANSFER"))
	for txn in snapshot.get("pending", []):
		active.append(_activity_entry(str(txn.uplink)+" / "+str(txn.target)+" "+str(txn.kind),
			str(txn.phase), txn.bytes if txn.phase in ["TX","RX"] else 0,
			txn.total if txn.phase in ["TX","RX"] else 0))
	if _active_exchanges != active.size():
		_active_exchanges = active.size()
		_invalidate_header_if_changed()
	var caption := "ACTIVITY / %02d" % _active_exchanges
	if _active_exchanges > ACTIVITY_ROWS:
		caption += " (+%d)" % (_active_exchanges - ACTIVITY_ROWS)
	if _exchange_label.text != caption:
		_exchange_label.text = caption
	var count_fields: Array = [["ACTIVITY / ","text","text_bright"],["%02d" % _active_exchanges,"text","text_bright"]]
	if _active_exchanges > ACTIVITY_ROWS:
		count_fields.append([" (","text","muted"])
		count_fields.append(["+%d" % (_active_exchanges-ACTIVITY_ROWS),"text","text"])
		count_fields.append([")","text","muted"])
	_reading(_exchange_label,[count_fields])
	var progress: Array[float] = []
	for i in range(ACTIVITY_ROWS):
		var entry: Dictionary = active[i] if i < active.size() else {}
		var heading: String = entry.get("heading", "NO ACTIVE EXCHANGES" if i == 0 else "")
		var phase: String = entry.get("phase", "")
		if _exchange_rows[i].text != heading:
			_exchange_rows[i].text = heading
		if _exchange_phases[i].text != phase:
			_exchange_phases[i].text = phase
		_reading(_exchange_rows[i],[] if entry.is_empty() else [_activity_heading_fields(heading)])
		var byte_value: String = entry.get("byte_value","")
		var phase_fields: Array = []
		if not entry.is_empty() and not phase.is_empty():
			phase_fields = [[phase,"text","muted"]] if byte_value.is_empty() else [[str(entry.phase_name)+" ","text","text"],[byte_value,"text","text"],[entry.byte_unit,"text","muted"]]
		_reading(_exchange_phases[i],[] if phase_fields.is_empty() else [phase_fields])
		progress.append(float(entry.get("fraction", -1.0)))
	if _activity_progress != progress:
		_activity_progress = progress
		_activity_canvas.queue_redraw()

# Keep identifiers and exchange kinds conventional; distinguish origin
# from the remaining context without interpreting numbers in identifiers.
func _activity_heading_fields(heading: String) -> Array:
	var split := heading.find(" / ")
	if split < 0:
		return [[heading,"text","text_bright"]]
	return [[heading.left(split),"text","text_bright"],[" / ","text","muted"],[heading.substr(split+3),"text","text"]]

func _draw_activity_progress() -> void:
	for i in range(ACTIVITY_ROWS):
		var fraction := _activity_progress[i]
		if fraction < 0.0:
			continue
		var rect := Rect2(ACTIVITY_LEFT, ACTIVITY_ROW_TOP+25+float(i)*ACTIVITY_ROW_PITCH, ACTIVITY_WIDTH, 4)
		InstrumentDraw.draw_progress(_activity_canvas,rect,fraction,palette_id,24)

func _byte_progress(bytes: int, total: int) -> String:
	if total <= 0:
		return ""
	if total >= 1024:
		return " %.1f/%.1f KiB" % [bytes/1024.0,total/1024.0]
	return " %d/%dB" % [bytes,total]

func _register_caption(unit: Dictionary, _link: String, _selected: bool) -> String:
	var id: String = unit.id
	var link := "--"
	if id == "HF-01":
		link = _link_status()
		if not _hf_snapshot.channel.is_empty():
			link = "CH " + str(_hf_snapshot.channel) + " / " + link
	elif _sat_snapshot.has(id):
		var sat: Dictionary = _sat_snapshot[id]
		link = str(sat.data.state) if sat.data.state != "IDLE" else str(sat.contact)
		if not sat.target.is_empty():
			link = str(sat.target) + " / " + ("AUTO" if sat.track_requested else "HOLD") + " / " + link
		if _coupled():
			link = (String(sat.target) if not sat.target.is_empty() else "HEO --") + " / " + String(sat.contact)
	if id in ANTENNAS:
		var caption: String = id
		if _coupled() and _sat_snapshot.has(id):
			caption += " " + String(_sat_snapshot[id].role)
		return "%s / %s\n%s" % [caption, unit.operation_state, "LOCAL ONLY" if id == "VHF-01" else link]
	else:
		var owner := _rack_owner(id)
		var condition := "FREE" if owner.is_empty() and unit.operation_state == "READY" else (owner if not owner.is_empty() else "UNAVAILABLE")
		if not _assignment.is_empty() and id == _assignment_original:
			condition = "CURRENT"
		return "%s\n%s\n%s" % [id, unit.operation_state, condition]

func _sync_rows() -> void:
	if not _choice_source.is_empty() and not _choice_valid():
		_clear_choice()
	if not _assignment.is_empty() and not _assignment_valid():
		_assignment = ""
		_assignment_original = ""
		_assignment_generation += 1
	super._sync_rows()
	for unit in _devices:
		var id: String = unit.id
		var row: Button = _rows[id]
		if row.get_parent() != _canvas:
			row.reparent(_canvas, false)
			if row.pressed.is_connected(select_device.bind(id)):
				row.pressed.disconnect(select_device.bind(id))
			row.button_down.connect(_capture_row.bind(id,row))
			row.pressed.connect(_row_pressed.bind(id,row))
			row.add_theme_font_size_override("font_size", 11 if id in ANTENNAS else 10)
			row.alignment = HORIZONTAL_ALIGNMENT_CENTER
			row.custom_minimum_size = Vector2.ZERO
			_compact_button(row)
			if id in ANTENNAS:
				# The status/navigation surface is the bay's inset faceplate,
				# not an additional floating frame above the instrument.
				row.position = Vector2(ANTENNAS.find(id)*COLUMN_WIDTH+(COLUMN_WIDTH-ANTENNA_STATUS_WIDTH)*0.5, 45)
				row.size = Vector2(ANTENNA_STATUS_WIDTH, 34)
				row.alignment = HORIZONTAL_ALIGNMENT_LEFT
			else:
				var bay := _rack_bay_rect(id)
				row.position = bay.position + Vector2(90, 4)
				row.size = Vector2(RACK_STACK_WIDTH, 43)
				row.alignment = HORIZONTAL_ALIGNMENT_LEFT
		# Native text, style and input remain available to the existing
		# dispatcher; the child owns only the visible instrument face.
		row.disabled = not _choice_source.is_empty() or (not _assignment.is_empty() and (id not in RACKS or id == _assignment_original))
		var face: EquipmentFace = _faceplates.get(id)
		if face == null:
			face = EquipmentFace.new()
			face.name = "EquipmentFace"
			face.mouse_filter = Control.MOUSE_FILTER_IGNORE
			row.add_child(face)
			face.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			_faceplates[id] = face
			row.self_modulate = Color(1,1,1,0)
		var lines := row.text.split("\n")
		var identity := lines[0].trim_suffix(" / "+str(unit.operation_state)) if id in ANTENNAS else lines[0]
		var context: String = lines[1] if id in ANTENNAS else lines[2]
		face.publish(id in RACKS,identity,str(unit.operation_state),context,palette_id,_role(unit.operation_state),row.get_theme_color("font_color"),id == selected_id,row.disabled)
	_update_buttons()
	_invalidate_diagram_if_changed()

func _summary_caption(_ready: int, _degraded: int, _powered: int, delivered: float, demand: float) -> String:
	var unserved := maxf(0.0, demand - delivered)
	_header_power = ["%.2f / %.2f kW" % [delivered, demand],
		"%.2f kW" % unserved, unserved > 0.000001]
	return "SUPPLY %.2f / %.2f kW" % [delivered, demand]

func _apply_row_style(row: Button, selected: bool) -> void:
	_set_compact_style(row, "normal", "active_bg" if selected else "panel", "accent" if selected else "border")

func _capture_row(id: String, row: Button) -> void:
	row.set_meta("held_generation", _assignment_generation)
	row.set_meta("held_source", _assignment)
	row.set_meta("held_rack", id)

func _row_pressed(id: String, row: Button) -> void:
	var held_source: String = row.get_meta("held_source","")
	var matching_press: bool = row.get_meta("held_generation",-1) == _assignment_generation and row.get_meta("held_rack","") == id
	for key in ["held_source","held_generation","held_rack"]:
		if row.has_meta(key):
			row.remove_meta(key)
	if row.disabled or not _choice_source.is_empty():
		return
	if not _assignment.is_empty():
		if matching_press and held_source == _assignment:
			_assign_to(id)
	elif held_source.is_empty():
		if matching_press:
			select_device(id)
			var action := "satellite" if id.begins_with("SAT") else ("hf_link" if id == "HF-01" else "equipment")
			command_requested.emit({"domain":"navigation","action":action,"target":id})

func _rack_condition(id: String) -> String:
	if id.is_empty():
		return "UNASSIGNED"
	var owner := _rack_owner(id)
	if not owner.is_empty():
		return "USED BY "+owner
	for unit in _devices:
		if unit.id == id:
			return "FREE" if unit.operation_state == "READY" else str(unit.operation_state)
	return "NOT READY"

func _register_button(key: String, caption: String, action: String, enabled: bool, domain: String = "navigation", value: String = "") -> void:
	var b: Button = _controls["register/"+key]
	b.visible = not caption.is_empty()
	_set_control(b,caption,{"domain":domain,"action":action,"target":selected_id,"value":value},enabled)

func _update_unselected_register() -> void:
	_detail_title.text = "NO EQUIPMENT SELECTED"
	_status.text = "SYSTEM SUMMARY"
	_set_label_ink(_status, _ink("muted"))
	_power.text = "VHF: LOCAL CONTROL ONLY"
	_hf_detail.hide()
	_sat_detail.hide()
	# Count logical uplinks once, including a coupled SAT-LR session.
	var configured := 0
	var reserved := 0
	var sources: Array = ["SAT-LR", "HF-01"] if _coupled() else UPLINKS
	for source in sources:
		var data := _uplink_data(str(source))
		if not String(data.get("rack", "")).is_empty():
			configured += 1
		if data.get("active", false):
			reserved += 1
	var heat_1: String = _sat_snapshot.get("SAT-01", {}).get("heater_mode", "--")
	var heat_2: String = _sat_snapshot.get("SAT-02", {}).get("heater_mode", "--")
	_rack_detail.text = "SAT MODE: %s\nROUTES: %d CONFIG / %d RESERVED\nHEAT: %s / %s" % [
		"LONG RANGE" if _coupled() else "STANDARD", configured, reserved, heat_1, heat_2]
	_reading(_rack_detail,[
		[["SAT MODE: ","text","muted"],["LONG RANGE" if _coupled() else "STANDARD","text","text"]],
		[["ROUTES: ","text","muted"],[str(configured),"text","text"],[" CONFIG / ","text","muted"],[str(reserved),"text","text"],[" RESERVED","text","muted"]],
		[["HEAT: ","text","muted"],[heat_1+" / "+heat_2,"text","text"]]])
	_hint.text = "SELECT ARTWORK FOR DETAIL"
	_hint.show()

func _update_detail() -> void:
	_update_detail_content()
	_update_detail_typography()

func _update_detail_content() -> void:
	# Activity remains independent of selection and configuration previews.
	# Its navigation obeys the same preview lock as CATALOGUE.
	_set_control(_controls["activity/network"], "NETWORK / ACTIVITY",
		{"domain":"navigation", "action":"network", "target":"", "value":""}, not _preview_active())
	_rack_detail.text = ""
	_hint.text = ""
	_hint.hide()
	if not _choice_source.is_empty():
		_update_choice_register()
		return
	_hide_choice_register()
	if selected_id.is_empty():
		for key in ["inspect","detail","equip"]:
			_register_button(key,"","",false)
		_update_unselected_register()
		return
	super._update_detail()
	var unit := _device()
	if unit.is_empty():
		return
	var supply: Dictionary = _consumers.get(selected_id,{})
	_detail_title.text = selected_id + " / " + ("PROCESSOR" if selected_id in RACKS else ("SAT TERMINAL" if selected_id.begins_with("SAT") else "RADIO"))
	_power.text = "%s  %.2f/%.2f kW / %s" % [supply.get("feeder_id","--"),unit.delivered_kw,supply.get("requested_kw",0.0),"AUTO" if unit.auto_restart else "MANUAL"]
	if not _assignment.is_empty():
		_hf_detail.hide()
		_sat_detail.hide()
		_detail_title.text = "ROUTE / "+("SAT-LR" if _coupled() and _assignment.begins_with("SAT") else _assignment)
		_status.text = "CURRENT: "+(_assignment_original if not _assignment_original.is_empty() else "UNASSIGNED")
		_set_label_ink(_status, _ink("accent"))
		_power.text = "SELECT PROCESSOR PORT OR ROW"
		_rack_detail.text = "NET-01 / "+_rack_condition("NET-01")+"\nNET-02 / "+_rack_condition("NET-02")
		_hint.text = "CONFIG ONLY / NO RESERVATION"
		_hint.show()
		_register_button("inspect","UNASSIGN","unassign",not _assignment_original.is_empty(),"local")
		_register_button("detail","CANCEL","cancel",true,"local")
		_register_button("equip","","",false)
		return
	if selected_id not in UPLINKS:
		_register_button("inspect","","",false)
		_register_button("detail","","",false)
	if selected_id in RACKS:
		var configured: Array[String] = []
		for id in UPLINKS:
			if _coupled() and id.begins_with("SAT"):
				continue
			if _uplink_data(id).get("rack","") == selected_id:
				configured.append(id)
		if _coupled() and _shared_sat.data.rack == selected_id:
			configured.append("SAT-LR")
		_rack_detail.text = "OWNER: "+(_rack_owner(selected_id) if not _rack_owner(selected_id).is_empty() else "NONE")+"\nCONFIG: "+(", ".join(configured) if not configured.is_empty() else "NONE")
	elif selected_id == "HF-01":
		var h := _hf_snapshot
		# Consolidate the relay state into the existing status line; the four
		# remaining detail lines fit above the dedicated inspection controls.
		_hf_status.hide()
		_status.text = "%s / %s / %s" % [unit.operation_state, unit.power_state, _link_status()]
		_hf_config.text = "CH "+(h.channel if not h.channel.is_empty() else "--")+" / "+(h.rack if not h.rack.is_empty() else "NO NET")+" / "+_rack_condition(h.rack)
		var obs: Dictionary = h.measurement
		if obs.get("carrier",false):
			_hf_signal.text = "RX %.1f dBm / %.1f dB" % [obs.signal_dbm,obs.snr_db]
		_register_button("inspect","HF LINK","hf_link",true)
		_register_button("detail","","",false)
	elif _sat_snapshot.has(selected_id):
		var sat: Dictionary = _sat_snapshot[selected_id]
		var data: Dictionary = _shared_sat.data if _coupled() else sat.data
		_sat_status.text = (sat.target if not sat.target.is_empty() else "ORB --")+" / "+sat.motion+" / "+sat.contact
		_sat_heat.text = "HEAT %.2f/%.2f kW / ICE %s" % [sat.heater_kw,sat.heater_requested_kw,"--" if sat.ice == null else "%.1f%%" % (float(sat.ice)*100.0)]
		_sat_observation.text = _sat_pass.text
		if sat.measurement.get("carrier",false):
			_sat_observation.text = "RX %.1f dBm / SNR %.1f dB" % [sat.measurement.signal_dbm,sat.measurement.snr_db]
		_sat_pass.text = (data.rack if not data.rack.is_empty() else "NO NET")+" / "+_rack_condition(data.rack)+" / "+data.state
		if data.active:
			_status.text += " / DROP FIRST"
		elif sat.track_requested:
			_status.text += " / HOLD FIRST"
		_register_button("inspect","SAT CTRL","satellite",true)
		_register_button("detail","SAT DATA","satellite_data",true)
	if selected_id in UPLINKS:
		var data := _uplink_data(selected_id)
		var blocked := ""
		if not data.get("active",false) and not data.get("can_connect",false):
			if data.get("rack","").is_empty():
				blocked = "ASSIGN NET"
			elif not data.get("rack_ready",false):
				blocked = "NET NOT READY"
			elif not data.get("rack_free",false):
				blocked = "NET RESERVED"
			elif selected_id == "HF-01":
				blocked = "CHECK HF / CH"
			else:
				blocked = "NO CARRIER LOCK"
		if not blocked.is_empty():
			if selected_id == "HF-01":
				_status.text = "%s / %s / %s" % [unit.operation_state,unit.power_state,blocked]
			else:
				# The rack/session line already identifies the current rack; use its
				# remaining space for the connection inhibitor instead of adding a row.
				_sat_pass.text = (data.rack if not data.rack.is_empty() else "NO NET")+" / "+blocked
		elif selected_id == "HF-01" and data.get("active",false):
			_status.text += " / DROP FIRST"
	if _coupled() and _sat_snapshot.has(selected_id):
		var shared: Dictionary = _shared_sat.data
		var sat: Dictionary = _sat_snapshot[selected_id]
		# Keep both physical roles in the detail group, rather than overlaying
		# a separate pair hint on the final observation line.
		_detail_title.text = selected_id + " / SAT-LR / " + String(sat.role)
		_sat_status.text = "TX " + String(_shared_sat.tx) + " / RX " + String(_shared_sat.rx) + " / " + String(sat.contact)
		_sat_pass.text = "SAT-LR / " + (shared.rack if not shared.rack.is_empty() else "NO NET") + " / " + String(shared.state)
	_register_button("equip","EQUIP","equipment",true)

# Keep native Label text/layout and accessibility, but draw explicit
# semantic fields on its noninteractive child. Self-modulate hides only
# the parent's native glyphs, not the child's prepared drawing.
func _reading(label: Label, lines: Array, display_width: float = 0.0, prefix_reserve: String = "") -> void:
	var face: ReadingFace = _reading_faces.get(label)
	if lines.is_empty():
		if face != null:
			face.hide()
			label.self_modulate = Color.WHITE
		return
	if face == null:
		face = ReadingFace.new()
		face.name = "ElectronicReadout"
		face.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.add_child(face)
		face.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_reading_faces[label] = face
	label.self_modulate = Color(1,1,1,0)
	face.show()
	face.publish(lines,palette_id,label.get_theme_font_size("font_size"),display_width,prefix_reserve)

func _power_fields(supply: Dictionary, suffix: String, role: String = "text") -> Array:
	var known := supply.has("delivered_kw") and supply.has("requested_kw")
	return [
		[["%.2f" % float(supply.delivered_kw) if known else "--","number",role],[suffix+" DEL","text","muted"]],
		[["%.2f" % float(supply.requested_kw) if known else "--","number",role],[suffix+" REQ","text","muted"]]]

# Explicit printed key/value rows; IDs, ownership and configuration
# are never passed to the numeric renderer.
func _register_caption_fields(line: String) -> Array:
	var split := line.find(": ")
	if split < 0:
		return [[line,"text","text"]]
	return [[line.left(split+2),"text","muted"],[line.substr(split+2),"text","text"]]

func _update_detail_typography() -> void:
	# Hidden groups retain their layouts. Configuration/empty selections
	# return to their ordinary instructional lettering, not stale telemetry.
	var unit := _device()
	if _preview_active() or unit.is_empty() or selected_id.is_empty():
		_reading(_power,[])
		_reading(_status,[])
		if _preview_active() or not selected_id.is_empty():
			_reading(_rack_detail,[])
		return
	var supply: Dictionary = _consumers.get(selected_id,{})
	var known := supply.has("requested_kw") and supply.has("delivered_kw")
	var power_role := "muted" if not known else ("warning" if float(supply.delivered_kw)+0.000001 < float(supply.requested_kw) else "text")
	_reading(_power,[[[str(supply.get("feeder_id","--"))+" ","text","muted"],
		["%.2f/%.2f" % [unit.delivered_kw,supply.requested_kw] if known else "--","text",power_role],
		[" kW / ","text","muted"],["AUTO" if unit.auto_restart else "MANUAL","text","text"]]])
	var state: String = unit.operation_state
	var state_role := _role(state)
	# Preserve existing warning/inactive semantics; only separate nominal context.
	var context_role := "text" if state_role == "accent" else state_role
	_reading(_status,[[[state,"status",state_role],[_status.text.trim_prefix(state),"text",context_role]]])
	if selected_id in RACKS:
		var rows: Array = []
		for line in _rack_detail.text.split("\n",false):
			rows.append(_register_caption_fields(line))
		_reading(_rack_detail,rows)
	else:
		_reading(_rack_detail,[])
	if selected_id == "HF-01":
		var h := _hf_snapshot
		var obs: Dictionary = h.measurement
		if obs.get("carrier",false):
			_reading(_hf_signal,[[["RX ","text","muted"],["%.1f" % obs.signal_dbm,"text","text"],[" dBm / ","text","muted"],["%.1f" % obs.snr_db,"text","text"],[" dB","text","muted"]]])
		elif not obs.is_empty() and obs.has("noise_dbm"):
			_reading(_hf_signal,[[["RX: NO CARRIER / NOISE ","text","muted"],["%.1f" % obs.noise_dbm,"text","text"],[" dBm","text","muted"]]])
		else:
			_reading(_hf_signal,[])
		if h.state == "ACQUIRING":
			_reading(_hf_activity,[[["ACQ ","text","muted"],["%d/%d" % [h.acquire_elapsed,h.acquire_timeout],"text","text"],[" s / VERIFY ","text","muted"],["%d/%d" % [h.handshake_seconds,h.handshake_required],"text","text"],[" s","text","muted"]]])
		elif h.state == "LINKED" and h.transfer in ["TX REQUEST","RX RESPONSE"]:
			var pair := "%d/%d" % [h.sent_bytes,h.request_bytes] if h.transfer == "TX REQUEST" else "%d/%d" % [h.received_bytes,h.response_bytes]
			_reading(_hf_activity,[[[str(h.transfer)+" ","text","text"],[pair,"text","text"],[" B","text","muted"]]])
		else:
			_reading(_hf_activity,[])
	elif _sat_snapshot.has(selected_id):
		var sat: Dictionary = _sat_snapshot[selected_id]
		_reading(_sat_heat,[[["HEAT ","text","muted"],["%.2f/%.2f" % [sat.heater_kw,sat.heater_requested_kw],"text","text"],[" kW / ICE ","text","muted"],["--" if sat.ice == null else "%.1f%%" % (float(sat.ice)*100.0),"text","muted" if sat.ice == null else "text"]]])
		var obs: Dictionary = sat.measurement
		var prediction: Dictionary = sat.prediction
		if obs.get("carrier",false):
			_reading(_sat_observation,[[["RX ","text","muted"],["%.1f" % obs.signal_dbm,"text","text"],[" dBm / SNR ","text","muted"],["%.1f" % obs.snr_db,"text","text"],[" dB","text","muted"]]])
		elif not prediction.is_empty():
			var visible_pass: bool = prediction.visible
			_reading(_sat_observation,[[["PREDICTED LOS IN " if visible_pass else "PREDICTED AOS IN ","text","muted"],[str(prediction.seconds_remaining if visible_pass else prediction.seconds_to_start),"text","text"],[" s / NO LOCK" if visible_pass else " s","text","muted"]]])
		else:
			_reading(_sat_observation,[])

func _update_buttons() -> void:
	_set_control(_controls["catalogue/open"], "CATALOGUE", {"domain":"navigation", "action":"catalogue", "target":selected_id, "value":""}, not _preview_active())
	for unit in _devices:
		var id: String = unit.id
		var stopping: bool = unit.run_requested
		_button(id, "power", "STOP" if stopping else "START", "equipment", "stop" if stopping else "start", "", unit.power_requested if stopping else not unit.run_requested)
		if _sat_snapshot.has(id):
			var s: Dictionary = _sat_snapshot[id]
			var data: Dictionary = _uplink_data(id)
			var link_binding := [s.target, data.rack, _coupled(), _shared_sat.get("tx", "") if _coupled() else ""]
			var pair_binding := [_coupled(), _shared_sat.get("tx", "") if _coupled() else ""]
			for i in range(3):
				var mode: String = ["OFF", "ANTI-ICE", "DE-ICE"][i]
				_button(id, ["off", "anti", "deice"][i], mode, "satellite", "heater", mode, mode != s.heater_mode)
			_heat_labels[id].text = "%s %.1f / %.1f kW" % [s.heater_mode, s.heater_kw, s.heater_requested_kw]
			_reading(_heat_labels[id],[[[str(s.heater_mode)+" ","text","muted"],["%.1f / %.1f" % [s.heater_kw,s.heater_requested_kw],"number","warning" if float(s.heater_kw)+0.000001 < float(s.heater_requested_kw) else "text"],[" kW","text","muted"]]],68.0,"ANTI-ICE")
			# Retain the timing fixture's compact target selector until test migration.
			var expanded: bool = not _predictions.is_empty() and _predictions[0].has("orbital_id")
			_button(id,"target","CAT" if expanded else (s.target if not s.target.is_empty() else "ORB --"),"navigation" if expanded else "local","catalogue" if expanded else "choose_target",s.target,expanded or (not s.track_requested and not data.active and not _predictions.is_empty()))
			var shared_bay := _coupled() and id == "SAT-02"
			# Publish each final binding once. Transient ordinary bindings on the
			# shared bay used to cancel unchanged held navigation commands.
			if shared_bay:
				_button(id, "track", "SAT CTRL", "navigation", "satellite", "", true, pair_binding)
				_button(id, "connect", "SAT DATA", "navigation", "satellite_data", "", true, pair_binding)
			else:
				_button(id, "track", "HOLD" if s.track_requested else "TRACK", "satellite", "hold" if s.track_requested else "track", "", not s.target.is_empty(), [s.target] + pair_binding)
				_button(id, "connect", "DROP" if data.active else "CONNECT", "data", "disconnect" if data.active else "connect", "", data.active or data.can_connect, link_binding)
				_button(id, "assign", data.rack if not data.rack.is_empty() else "NO NET", "local", "assign", data.rack, not data.active, pair_binding)
				_button(id, "upload", "SEND DIAG", "data", "upload", "", data.can_transfer, link_binding)
			for key in ["assign", "upload"]:
				var button: Button = _controls[id+"/"+key]
				button.visible = not shared_bay
				if shared_bay:
					_set_control(button, "", {}, false)
		elif id == "HF-01":
			var h := _hf_snapshot
			var link_binding := [h.channel, h.rack]
			_button(id,"channel","CH "+(h.channel if not h.channel.is_empty() else "--"),"local","choose_channel",h.channel,not h.active)
			_button(id, "connect", "DROP" if h.active else "CONNECT", "hf", "disconnect" if h.active else "connect", "", h.active or h.can_connect, link_binding)
			_button(id, "assign", h.rack if not h.rack.is_empty() else "NO NET", "local", "assign", h.rack, not h.active)
			_button(id, "query", "QUERY", "hf", "query", "", h.can_query, link_binding)
		if id in UPLINKS:
			var data := _uplink_data(id)
			var port: Button = _controls[id+"/port"]
			var binding: Array = [] if id == "HF-01" else [_coupled(), _shared_sat.get("tx", "") if _coupled() else ""]
			_set_control(port,"+" if data.get("rack","").is_empty() else "o",{"domain":"local","action":"assign","target":id,"value":data.get("rack",""),"binding":binding},not _preview_active() and not data.get("active",false))
			var source_preview: bool = id == _assignment or (_coupled() and id.begins_with("SAT") and _assignment.begins_with("SAT"))
			var reserved: bool = data.get("active", false)
			_set_compact_style(port, "normal", "panel", "border_bright" if not String(data.get("rack", "")).is_empty() else "border")
			_set_compact_style(port, "disabled", "active_bg" if source_preview or reserved else "background", "accent" if source_preview or reserved else "border")
		elif id in RACKS:
			var supply: Dictionary = _consumers.get(id, {})
			var caption: String = "%.2f kW DEL\n%.2f kW REQ" % [float(supply.delivered_kw), float(supply.requested_kw)] if supply.has("delivered_kw") and supply.has("requested_kw") else "-- kW DEL\n-- kW REQ"
			var reading: Label = _rack_supply[id]
			if reading.text != caption:
				reading.text = caption
			var role := "warning" if supply.has("delivered_kw") and supply.has("requested_kw") and float(supply.delivered_kw) + 0.000001 < float(supply.requested_kw) else "text"
			_set_label_ink(reading, _ink(role))
			_reading(reading,_power_fields(supply," kW",role),40.0)
			var port: Button = _controls[id+"/port"]
			var routing := not _assignment.is_empty()
			_set_control(port,"+" if routing and id != _assignment_original else "o",{"domain":"local","action":"assign_to" if routing else "select","target":id,"value":id},_choice_source.is_empty() and (not routing or id != _assignment_original))
			_set_compact_style(port, "normal", "active_bg" if routing and id != _assignment_original else "panel", "accent" if routing and id != _assignment_original else "border")
		if id == "VHF-01":
			var supply: Dictionary = _consumers.get(id, {})
			var caption: String = "%.2f DEL\n%.2f REQ" % [float(supply.delivered_kw), float(supply.requested_kw)] if supply.has("delivered_kw") and supply.has("requested_kw") else "-- DEL\n-- REQ"
			if _vhf_supply.text != caption:
				_vhf_supply.text = caption
			_reading(_vhf_supply,_power_fields(supply,""),40.0)
		if _sat_snapshot.has(id):
			for i in range(3):
				var heater: CompactCap = _controls[id+"/"+["off","anti","deice"][i]]
				heater.indicator_on = _sat_snapshot[id].heater_mode == ["OFF","ANTI-ICE","DE-ICE"][i]

func _rack_owner(id: String) -> String:
	if _coupled() and _shared_sat.data.active and _shared_sat.data.rack == id:
		return "SAT-LR"
	if _hf_snapshot.get("active", false) and _hf_snapshot.get("rack", "") == id:
		return "HF-01"
	for terminal in _sat_snapshot:
		var data: Dictionary = _sat_snapshot[terminal].data
		if data.active and data.rack == id:
			return terminal
	return ""

func _kind(id: String) -> String:
	if id in RACKS:
		return "processor"
	if id.begins_with("SAT"):
		return "satellite"
	return "hf" if id == "HF-01" else "vhf"

func _art_rect(id: String) -> Rect2:
	if id in RACKS:
		# Center the actual cabinet silhouette, not the transparent square
		# source. The hit polygon is the authored padded silhouette.
		var geometry: Dictionary = ArtGeometry.GEOMETRY["processor"]
		var points: Array = geometry.regions.selection_region
		var first: Array = points[0]
		var bounds := Rect2(Vector2(float(first[0]), float(first[1])), Vector2.ZERO)
		for xy in points:
			bounds = bounds.expand(Vector2(float(xy[0]), float(xy[1])))
		var dims: Array = geometry.size
		var art_size := Vector2.ONE * RACK_ART_SIZE
		var center_in_art := bounds.get_center() / Vector2(float(dims[0]), float(dims[1])) * art_size
		return Rect2(_rack_art_well(id).get_center() - center_in_art, art_size)
	# Use the full left artwork well. The original source geometry,
	# hit polygon and RF/ice anchors all follow this fitted rectangle.
	return Rect2(6+240*ANTENNAS.find(id), 104, ANTENNA_ART_SIZE, ANTENNA_ART_SIZE)

func _fitted_art(id: String) -> Rect2:
	if not _fitted_art_cache.has(id):
		var rect := _art_rect(id)
		var dims: Array = ArtGeometry.GEOMETRY[_kind(id)]["size"]
		var source := Vector2(dims[0], dims[1])
		var scaled := source * minf(rect.size.x/source.x, rect.size.y/source.y)
		_fitted_art_cache[id] = Rect2(rect.get_center()-scaled*0.5, scaled)
	return _fitted_art_cache[id]

func _point(id: String, xy: Array) -> Vector2:
	var rect := _fitted_art(id)
	var dims: Array = ArtGeometry.GEOMETRY[_kind(id)]["size"]
	return rect.position + Vector2(float(xy[0])/dims[0], float(xy[1])/dims[1]) * rect.size

func _anchor(id: String, role: String) -> Vector2:
	var key := id + "/" + role
	if not _anchor_cache.has(key):
		_anchor_cache[key] = _point(id, ArtGeometry.GEOMETRY[_kind(id)].anchors[role])
	return _anchor_cache[key]

func _region(id: String, role: String) -> PackedVector2Array:
	var key := id + "/" + role
	if not _region_cache.has(key):
		var result := PackedVector2Array()
		for xy in ArtGeometry.GEOMETRY[_kind(id)].regions.get(role, []):
			result.append(_point(id, xy))
		_region_cache[key] = result
	var cached: PackedVector2Array = _region_cache[key]
	return cached.duplicate()

func _body_at(point: Vector2) -> String:
	for id in ANTENNAS + RACKS:
		var poly := _region(id,"selection_region")
		if (not poly.is_empty() and Geometry2D.is_point_in_polygon(point,poly)) or (poly.is_empty() and _fitted_art(id).has_point(point)):
			return id
	return ""

var _held_body := ""
var _held_body_generation := -1

func _diagram_input(event: InputEvent) -> void:
	if not event is InputEventMouseButton or event.button_index != MOUSE_BUTTON_LEFT:
		return
	var id := _body_at(event.position)
	if not _choice_source.is_empty():
		if event.pressed and id.is_empty():
			_cancel_choice()
		_canvas.accept_event()
		return
	if not _assignment.is_empty():
		if event.pressed:
			_held_body = id
			_held_body_generation = _assignment_generation
			if id.is_empty():
				_deselect()
		elif id in RACKS and id == _held_body and _held_body_generation == _assignment_generation:
			_assign_to(id)
		_canvas.accept_event()
		return
	if not event.pressed:
		_held_body = ""
		return
	if id.is_empty():
		_deselect()
	else:
		select_device(id)
		if event.double_click:
			var action := "satellite" if id.begins_with("SAT") else ("hf_link" if id == "HF-01" else "equipment")
			_canvas.accept_event()
			command_requested.emit({"domain":"navigation","action":action,"target":id})
			return
	_canvas.accept_event()

func _blank_workspace_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		if not _choice_source.is_empty():
			_cancel_choice()
		else:
			_deselect()
		_holder.accept_event()

func _deselect() -> void:
	if not _assignment.is_empty():
		_cancel_assignment()
	_explicitly_deselected = true
	_bank = 0
	selected_id = ""
	_sync_rows()
	_update_detail()
	selection_changed.emit()

func _select_default_on_refresh() -> bool:
	return not _explicitly_deselected

func cycle_selection(direction: int) -> void:
	if selected_id.is_empty() and not _devices.is_empty():
		select_device(_devices[0 if direction > 0 else _devices.size()-1].id)
	else:
		super.cycle_selection(direction)

func select_device(id: String) -> void:
	if _preview_active():
		return
	if id != selected_id:
		_bank = 0
	_explicitly_deselected = false
	super.select_device(id)

func _assignment_valid() -> bool:
	var data := _uplink_data(_assignment)
	return _assignment in UPLINKS and not data.is_empty() and not data.get("active",false) and data.get("rack","") == _assignment_original

func execute_command(cmd: Dictionary) -> void:
	match cmd.action:
		"more":
			_bank = (_bank + 1) % (3 if selected_id.begins_with("SAT") else 2)
			selection_changed.emit()
		"assign":
			var id: String = cmd.target
			if id not in UPLINKS or _preview_active() or _uplink_data(id).get("active",false):
				return
			select_device(id)
			_assignment = id
			_assignment_original = _uplink_data(id).get("rack","")
			_assignment_generation += 1
			_sync_rows()
			_update_detail()
			selection_changed.emit()
		"assign_to":
			_assign_to(cmd.value)
		"unassign":
			_assign_to("")
		"cancel":
			if not _choice_source.is_empty():
				_cancel_choice()
			else:
				_cancel_assignment()
		"choice_pick":
			_pick_choice(cmd.value)
		"choice_apply":
			_apply_choice(cmd.value)
		"choice_page":
			_change_choice_page(cmd.value)
		"choose_target","choose_channel":
			_choose_setting(cmd.target,"target" if cmd.action == "choose_target" else "channel")
		"select":
			select_device(cmd.target)
		_:
			command_requested.emit(cmd)

func _assign_to(rack: String) -> void:
	if _assignment.is_empty() or not _assignment_valid() or rack == _assignment_original or (not rack.is_empty() and rack not in RACKS):
		return
	var terminal := _assignment
	_cancel_assignment()
	command_requested.emit({"domain":"hf" if terminal == "HF-01" else "data","action":"rack","target":terminal,"value":rack})

func _cancel_assignment() -> void:
	_assignment = ""
	_assignment_original = ""
	_assignment_generation += 1
	_sync_rows()
	_update_detail()
	selection_changed.emit()

func command_context() -> Array:
	return [_assignment, _choice_source, _choice_key, _bank, _coupled() if selected_id.begins_with("SAT") else false,
		_shared_sat.get("tx", "") if _coupled() and selected_id.begins_with("SAT") else ""]

func command_slots() -> Dictionary:
	if not _choice_source.is_empty():
		var slots := {7: {"caption":"CANCEL","action":"cancel"}}
		for i in range(CHOICES_PER_PAGE):
			var index := _choice_page*CHOICES_PER_PAGE+i
			if index < _choice_values.size():
				var value := _choice_values[index]
				slots[i] = {"caption":("CH "+value) if _choice_key == "channel" else value,"domain":"local","action":"choice_pick","target":_choice_source,"value":value}
		if not _choice_candidate.is_empty() and _choice_candidate != _choice_original:
			slots[2] = {"caption":"APPLY","domain":"local","action":"choice_apply","target":_choice_source,"value":_choice_candidate}
		if _choice_page > 0:
			slots[3] = {"caption":"PREV PG","domain":"local","action":"choice_page","target":_choice_source,"value":str(_choice_page-1)}
		if (_choice_page+1)*CHOICES_PER_PAGE < _choice_values.size():
			slots[4] = {"caption":"NEXT PG","domain":"local","action":"choice_page","target":_choice_source,"value":str(_choice_page+1)}
		return slots
	if not _assignment.is_empty():
		var choices := {7: {"caption":"CANCEL","action":"cancel"}}
		for i in range(RACKS.size()):
			if RACKS[i] != _assignment_original:
				choices[i] = {"caption":RACKS[i],"action":"assign_to","value":RACKS[i]}
		if not _assignment_original.is_empty():
			choices[2] = {"caption":"UNASSIGN","action":"unassign"}
		return choices
	var slots := super.command_slots()
	if selected_id.is_empty():
		return {0: {"caption":"PREV", "action":"prev"}, 1: {"caption":"NEXT", "action":"next"}, 6: {"caption":"CATALOGUE", "action":"catalogue"}, 8: {"caption":"NETWORK", "action":"network"}}
	slots.erase(4)
	slots.erase(5)
	slots[5] = {"caption": "EQUIP", "action": "equipment"}
	if selected_id == "HF-01" or selected_id.begins_with("SAT"):
		slots[9] = {"caption": "MORE", "action": "more"}
		if _bank == 0:
			_native_control(slots, 4, "assign")
		else:
			for i in range(2, 7):
				slots.erase(i)
			var keys: Array
			if selected_id == "HF-01":
				keys = ["channel", "connect", "assign", "query"]
			elif _bank == 1:
				keys = ["target", "track", "off", "anti", "deice"]
			else:
				keys = ["connect", "assign", "", "upload"]
			for i in range(keys.size()):
				_native_control(slots, i+2, keys[i])
			if keys.size() < 5:
				slots[6] = {"caption": "HF LINK" if selected_id == "HF-01" else "SAT CTRL", "action": "hf_link" if selected_id == "HF-01" else "satellite"}
	return slots

func _native_control(slots: Dictionary, slot: int, key: String) -> void:
	var source := "SAT-01" if _coupled() and selected_id.begins_with("SAT") and key in ["track", "connect", "assign", "upload"] else selected_id
	var b: Button = _controls.get(source + "/" + key)
	if b != null and b.visible and not b.disabled:
		var cmd: Dictionary = b.get_meta("command").duplicate()
		cmd["caption"] = b.text
		if key == "assign":
			cmd["caption"] = "ASSIGN"
		elif key == "channel":
			cmd = {"caption":"SET "+("B" if _hf_snapshot.channel == "A" else "A"),"domain":"hf","action":"channel","target":selected_id,"value":"B" if _hf_snapshot.channel == "A" else "A"}
		elif key == "target":
			if not _predictions.is_empty() and _predictions[0].has("orbital_id"):
				cmd = {"caption":"CATALOGUE","domain":"navigation","action":"catalogue","target":selected_id,"value":""}
				slots[slot] = cmd
				return
			var targets: Array[String] = []
			for prediction in _predictions:
				targets.append(prediction.id)
			if targets.is_empty():
				return
			var target := targets[posmod(targets.find(_sat_snapshot[selected_id].target)+1,targets.size())]
			if target == _sat_snapshot[selected_id].target:
				return
			cmd = {"caption":"SET "+target,"domain":"satellite","action":"target","target":selected_id,"value":target}
		slots[slot] = cmd

func _ink(role: String) -> Color:
	return Palettes.color(palette_id, role)

func _text_at(target: Control, pos: Vector2, value: String, font_size: int, role: String) -> void:
	target.draw_string(get_theme_default_font(), pos, value, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, _ink(role))

# Only new completed intervals can start pulses. Current readings gate any
# residual effect after a command, including disconnect or local supply loss.
func _uplink_data(id: String) -> Dictionary:
	if _coupled() and id in ["SAT-01", "SAT-02", "SAT-LR"]:
		return _shared_sat.data
	return _hf_snapshot if id == "HF-01" else _sat_snapshot.get(id, {}).get("data", {})

func _traffic_ids() -> Array[String]:
	# Conditional array literals are untyped in GDScript; populate a typed
	# array explicitly to keep the runtime return contract valid.
	var ids: Array[String] = []
	ids.assign(["HF-01", "SAT-LR"] if _coupled() else ["SAT-01", "SAT-02", "HF-01"])
	return ids

# One logical traffic sample, projected onto the physical roles only at draw time.
func _terminal_pulse(id: String) -> Dictionary:
	if _coupled() and id in ["SAT-01", "SAT-02"]:
		var sample: Dictionary = _traffic_pulses.get("SAT-LR", {})
		if sample.is_empty():
			return {}
		return {"rack": sample.rack, "tx": sample.tx if id == _shared_sat.tx else 0,
			"rx": sample.rx if id == _shared_sat.rx else 0}
	return _traffic_pulses.get(id, {})

func _traffic_matches(id: String, sample: Dictionary) -> bool:
	if id not in _traffic_ids():
		return false
	var data := _uplink_data(id)
	return data.get("state", "") == "LINKED" and data.get("rack", "") == sample.get("rack", "") and sample.get("rack", "") in RACKS

func refresh_live(traffic: Dictionary, active_alerts: Array[Dictionary]) -> void:
	_refresh_annunciators(active_alerts)
	var faults: Dictionary = {}
	var ice: Dictionary = {}
	for item in active_alerts:
		if item.observation != Alerts.Observation.STALE:
			continue
		if item.source == "communications.electronics":
			faults[item.equipment_id] = true
		elif item.source == "communications.antenna" and item.id.ends_with("/ICE"):
			ice[item.equipment_id] = true
	# refresh()/selection already check equipment/routing keys. A live
	# interval alone does not change the body; only changed stale flags do.
	if faults != _stale_faults or ice != _stale_ice:
		_stale_faults = faults
		_stale_ice = ice
		_invalidate_diagram_if_changed()
	var interval: int = traffic.get("interval_end", -1)
	if _traffic_interval == -2:
		# On first entry/resume the previous interval is history, not live traffic.
		_traffic_interval = interval
	elif interval > _traffic_interval:
		_traffic_interval = interval
		_traffic_age = 0.0
		_traffic_pulses.clear()
		if is_visible_in_tree():
			for id in _traffic_ids():
				var sample: Dictionary = traffic.get("uplinks", {}).get(id, {})
				var tx := int(sample.get("native_tx", 0)) + int(sample.get("routed_tx", 0))
				var rx := int(sample.get("native_rx", 0)) + int(sample.get("routed_rx", 0))
				if (tx > 0 or rx > 0) and _traffic_matches(id, sample):
					_traffic_pulses[id] = {"rack": sample.rack, "tx": tx, "rx": rx}
	for id in _traffic_pulses.keys():
		if not _traffic_matches(id, _traffic_pulses[id]):
			_traffic_pulses.erase(id)
	set_process(not _traffic_pulses.is_empty() and is_visible_in_tree())
	_sync_traffic_visuals()

func _visibility_changed() -> void:
	if not is_visible_in_tree():
		_traffic_pulses.clear()
		_traffic_interval = -2
		set_process(false)
		if is_instance_valid(_traffic_canvas):
			_sync_traffic_visuals()

func _process(delta: float) -> void:
	if not is_visible_in_tree() or not can_process():
		_traffic_pulses.clear()
	else:
		_traffic_age += delta
		if _traffic_age >= PULSE_SECONDS:
			_traffic_pulses.clear()
	if _traffic_pulses.is_empty():
		set_process(false)
		_sync_traffic_visuals()
	else:
		_animate_traffic()

# Fixed orthogonal bays: exit the terminal beneath its data port, then use
# the side gutter and three distinct lanes above the rack drawings.
func _logical_path(id: String, rack: String) -> Dictionary:
	var key := id + "/" + rack
	if not _path_cache.has(key):
		var a := _routing_port(id)
		var b := _routing_port(rack)
		var column := ANTENNAS.find(id)
		# Fixed terminal-specific lanes: both preview and committed routing
		# use the same immutable socket-to-socket geometry. Internal leads
		# connect the sockets to the original artwork anchors.
		var lane := ROUTE_LANE_TOP + float(column)*ROUTE_LANE_PITCH
		var points := PackedVector2Array([a, Vector2(a.x,lane), Vector2(b.x,lane), b])
		var length := 0.0
		var spans := PackedFloat32Array()
		for i in range(points.size()-1):
			var span := points[i].distance_to(points[i+1])
			spans.append(span)
			length += span
		var path := {"points": points, "length": length, "spans": spans}
		path.make_read_only()
		_path_cache[key] = path
	return _path_cache[key]

func _path_position(path: Dictionary, fraction: float) -> Vector2:
	var remaining: float = clampf(fraction,0.0,1.0)*float(path.length)
	var points: PackedVector2Array = path.points
	for i in range(points.size()-1):
		var span: float = path.spans[i]
		if remaining <= span and span > 0.0:
			return points[i].lerp(points[i+1],remaining/span)
		remaining -= span
	return points[points.size()-1]

# Use the tangent of the current span rather than a chord across an
# orthogonal corner. TX and RX remain opposite along the same path.
func _path_direction(path: Dictionary, fraction: float, tx: bool) -> Vector2:
	var remaining: float = clampf(fraction,0.0,1.0)*float(path.length)
	var points: PackedVector2Array = path.points
	for i in range(points.size()-1):
		var span: float = path.spans[i]
		if span > 0.0 and (remaining <= span or i == points.size()-2):
			var direction := (points[i+1]-points[i]).normalized()
			return -direction if tx else direction
		remaining -= span
	return Vector2.ZERO

func _pulse_count(bytes: int) -> int:
	if bytes <= 0:
		return 0
	if bytes < 128:
		return 1
	if bytes < 4096:
		return 2
	return 3

func _animate_path_pulses(path: Dictionary, bytes: int, tx: bool, index: int) -> int:
	var progress := clampf(_traffic_age/PULSE_SECONDS,0.0,1.0)
	var count := _pulse_count(bytes)
	for i in range(count):
		var t := progress*1.30-float(i)*0.13
		if t < 0.0 or t > 1.0:
			continue
		# Paths are stored antenna -> rack. TX travels the reverse direction.
		var fraction := 1.0-t if tx else t
		var tip := _path_position(path,fraction)
		var forward := _path_direction(path,fraction,tx)
		if forward.is_zero_approx():
			continue
		var glyph := _path_glyphs[index]
		glyph.position = tip
		glyph.rotation = forward.angle()
		glyph.show()
		index += 1
	return index

func _draw_route_legend(target: Control) -> void:
	var frame := _ink("border")
	target.draw_rect(ROUTE_CORRIDOR, frame, false)
	target.draw_line(Vector2(ROUTE_FIELD_RIGHT, ROUTE_CORRIDOR.position.y), Vector2(ROUTE_FIELD_RIGHT, ROUTE_CORRIDOR.end.y), frame)
	target.draw_line(Vector2(839, ROUTE_CORRIDOR.position.y), Vector2(839, ROUTE_CORRIDOR.end.y), frame)
	_text_at(target, Vector2(598, 269), "LOGICAL ROUTING", 10, "text_bright")
	target.draw_dashed_line(Vector2(598, 280), Vector2(622, 280), _ink("muted"), 1.0, 5.0)
	_text_at(target, Vector2(627, 284), "CONFIGURED", 10, "muted")
	target.draw_line(Vector2(728, 280), Vector2(752, 280), _ink("accent"), 1.5)
	_text_at(target, Vector2(757, 284), "RESERVED", 10, "text")
	target.draw_line(Vector2(598, 294), Vector2(622, 294), _ink("border"), 1.0)
	InstrumentDraw.draw_route_arrow(target,Vector2(612,294),_ink("text_bright"))
	_text_at(target, Vector2(627, 298), "ACTUAL DATA", 10, "muted")

func _draw_route_line(target: Control, points: PackedVector2Array, ink: Color, reserved: bool, dash: float) -> void:
	if reserved:
		target.draw_polyline(points, ink, 1.5, true)
	else:
		for i in range(points.size()-1):
			target.draw_dashed_line(points[i], points[i+1], ink, 1.0, dash)

# Draw order expresses priority, not a joined data bus. Shared destination
# stems may overlap, but crossings never imply a new junction.
func _committed_route_entries() -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	for reserved in [false,true]:
		for id in UPLINKS:
			var data := _uplink_data(id)
			var rack: String = data.get("rack","")
			if rack in RACKS and bool(data.get("active",false)) == reserved:
				entries.append({"source":id,"rack":rack,"reserved":reserved})
	return entries

func _draw_logical_paths(target: Control) -> void:
	_draw_route_legend(target)
	# Candidate lines never overwrite the committed route. Paint ordinary
	# configured paths first and active reservations last for legibility.
	if not _assignment.is_empty() and _assignment_valid():
		for rack in RACKS:
			if rack == _assignment_original:
				continue
			var sources: Array = ["SAT-01", "SAT-02"] if _coupled() and _assignment.begins_with("SAT") else [_assignment]
			for source in sources:
				var preview: PackedVector2Array = _logical_path(source,rack).points
				_draw_route_line(target, preview, Color(_ink("accent"),0.3), false, 3.0)
	for entry in _committed_route_entries():
		var path := _logical_path(entry.source,entry.rack)
		var points: PackedVector2Array = path.points
		var reserved: bool = entry.reserved
		var ink := _ink("accent") if reserved else _ink("muted")
		_draw_route_line(target, points, ink, reserved, 5.0)

# Five cached hatch densities; even the first observed 5% is visible.
func _ice_band(ice: Variant) -> int:
	if ice == null or float(ice) < ICE_ONSET:
		return 0
	return clampi(ceili(float(ice)*5.0),1,5)

func _hatches(id: String, band: int) -> Array:
	var key := id + "/" + str(band)
	if not _hatch_cache.has(key):
		var clipped: Array = []
		var poly := _region(id,"ice_region")
		if not poly.is_empty() and band > 0:
			var bounds := Rect2(poly[0],Vector2.ZERO)
			for point in poly:
				bounds = bounds.expand(point)
			var spacing: float = [15.0,11.0,8.0,5.5,3.5][band-1]
			var x := bounds.position.x-bounds.size.y
			while x <= bounds.end.x:
				var line := PackedVector2Array([Vector2(x,bounds.end.y),Vector2(x+bounds.size.y,bounds.position.y)])
				clipped.append_array(Geometry2D.intersect_polyline_with_polygon(line,poly))
				x += spacing
		clipped.make_read_only()
		_hatch_cache[key] = clipped
	return _hatch_cache[key]

func _outline(target: Control, poly: PackedVector2Array, ink: Color, dashed: bool = false) -> void:
	if poly.size() < 3:
		return
	poly.append(poly[0])
	if dashed:
		for i in range(poly.size()-1):
			target.draw_dashed_line(poly[i],poly[i+1],ink,1.4,3.0)
	else:
		target.draw_polyline(poly,ink,1.4,true)

func _status_point(id: String) -> Vector2:
	if id in RACKS:
		# POST text is confined to the first row of the indicator band.
		return _rack_indicator_rect(id).position + Vector2(4, 13)
	var anchors: Dictionary = ArtGeometry.GEOMETRY[_kind(id)].anchors
	var at := _anchor(id,"status_anchor") if anchors.has("status_anchor") else _fitted_art(id).position + Vector2(_fitted_art(id).size.x*0.75,16)
	if id in ANTENNAS:
		# Keep the widest status/POST/drive legend clear of the control bank.
		at.x = minf(at.x, float(ANTENNAS.find(id))*COLUMN_WIDTH + 120.0)
	return at

func _ice_hatch_color() -> Color:
	return Color.html("#69b9ec") if palette_id == "amber" else _ink("warning")

# Preserve precedence and observed-only semantics of the original mechanical
# overlays. ICE LK is an ice interlock, not an acquired RF tracking lock.
func _mechanical_status(id: String, s: Dictionary) -> Dictionary:
	if s.ice_interlock == true:
		return {"caption":"ICE LK","role":"warning"}
	if _stale_ice.has(id):
		return {"caption":"ICE LK?","role":"muted"}
	if s.motion == "DRIVE FAULT":
		return {"caption":"DRV X","role":"alert_warning"}
	if s.get("azimuth_deg") != null:
		if s.motion in ["SLEW","PREPOSITION"]:
			return {"caption":"MOV","role":"accent"}
		if s.motion == "TRACK":
			return {"caption":"TRK","role":"accent"}
		if s.motion == "HOLD":
			return {"caption":"HOLD","role":"muted"}
	return {}

func _local_status_area(id: String, baseline: Vector2) -> Rect2:
	var boundary := float(ANTENNAS.find(id))*COLUMN_WIDTH+158.0
	return Rect2(baseline-Vector2(0,10),Vector2(minf(48.0,boundary-baseline.x-2.0),12))

func _draw_mechanical(target: Control, id: String, s: Dictionary) -> void:
	var band := _ice_band(s.get("ice"))
	for segment in _hatches(id,band):
		target.draw_polyline(segment,Color(_ice_hatch_color(),0.8),1.0,true)
	var drive := _region(id,"drive_region")
	var at := _status_point(id)
	var status := _mechanical_status(id,s)
	if status.is_empty():
		return
	if s.ice_interlock == true:
		_outline(target, drive,_ink("warning"),true)
	elif _stale_ice.has(id):
		_outline(target, drive,_ink("muted"),true)
	elif s.motion == "DRIVE FAULT":
		_outline(target, drive,_ink("alert_warning"))
	InstrumentDraw.draw_local_status(target,_local_status_area(id,at+Vector2(0,16)),status.caption,palette_id,status.role)
	if status.caption == "MOV":
		# Symbolic activity advances with observed whole-second motion, not a fake pointing angle.
		var phase := posmod(_scenario_now,3)
		for i in range(3):
			var mark := at + Vector2(i*7,21)
			target.draw_line(mark,mark+Vector2(4,0),_ink("accent" if i == phase else "border"),1.5)

# POST completion uses the published sequence only; no inferred total.
func _post_fraction(unit: Dictionary) -> float:
	var total := float(unit.get("sequence_total",0))
	if unit.operation_state != "INITIALIZING" or total <= 0.0:
		return -1.0
	return clampf(float(unit.get("sequence_elapsed",0))/total,0.0,1.0)

func _draw_rack_indicators(target: Control, unit: Dictionary) -> void:
	var id: String = unit.id
	var band := _rack_indicator_rect(id)
	var at := _status_point(id)
	# READY/OFF/FAULT are already explicit in the status faceplate.
	# Reserve this band for transient information, not a second state glyph.
	if unit.operation_state == "INITIALIZING":
		_text_at(target, at, "POST", 10, "accent")
		var bar := Rect2(band.position + Vector2(35, 7), Vector2(45, 5))
		InstrumentDraw.draw_progress(target,bar,_post_fraction(unit),palette_id,8)
	if _stale_faults.has(id):
		_text_at(target, band.position + Vector2(4, 28), "POST?", 10, "muted")
	# Idle is visibly subdued. The existing traffic surface highlights
	# this exact location only for an observed, currently active pulse.
	_text_at(target, _rack_io_point(id), "I/O", 10, "muted")

func _draw_equipment_state(target: Control, unit: Dictionary) -> void:
	var id: String = unit.id
	var at := _status_point(id)
	var role := "muted"
	var label := ""
	match unit.operation_state:
		"OFF": label = "OFF"
		"UNPOWERED": label = "NO PWR"
		"NEED START": label = "START"
		"INITIALIZING":
			label = "POST"
			role = "accent"
			InstrumentDraw.draw_progress(target,Rect2(at+Vector2(0,4),Vector2(32,4)),_post_fraction(unit),palette_id,6)
		"READY":
			label = "+"
			role = "accent"
		"DEGRADED":
			label = "!"
			role = "warning"
		"FAULT":
			label = "X"
			role = "alert_warning"
	if label == "POST":
		InstrumentDraw.draw_local_status(target,_local_status_area(id,at),label,palette_id,role)
	else:
		_text_at(target, at,label,11,role)
	if _stale_faults.has(id):
		_text_at(target, at+Vector2(0,29),"POST?",10,"muted")

func _draw_rf(target: Control, id: String, measurement: Dictionary) -> void:
	if not measurement.get("carrier",false):
		return
	var origin := _anchor(id,"rf_origin")
	var ink := _ink("accent")
	if id == "HF-01":
		target.draw_arc(origin,10,PI,TAU,16,ink,1.0,true)
	else:
		var d := (_anchor(id,"rf_axis")-origin).normalized()
		var side := d.orthogonal()
		target.draw_line(origin,origin+d*31.0+side*10.0,Color(ink,0.55),1.0,true)
		target.draw_line(origin,origin+d*31.0-side*10.0,Color(ink,0.55),1.0,true)

# Rebuild the static traffic register/cones only when observed samples change.
func _sync_traffic_visuals() -> void:
	var key: Array = []
	for id in UPLINKS:
		key.append(_terminal_pulse(id))
	if key != _traffic_visual_key:
		_traffic_visual_key = key
		_traffic_canvas.queue_redraw()
		_animate_traffic()
	elif not _traffic_pulses.is_empty():
		# A fresh interval may have the same counts but a reset phase.
		_animate_traffic()

func _animate_traffic() -> void:
	var index := 0
	for id in UPLINKS:
		var sample := _terminal_pulse(id)
		if sample.is_empty() or sample.rack not in RACKS:
			continue
		var path := _logical_path(id,sample.rack)
		index = _animate_path_pulses(path,sample.tx,true,index)
		index = _animate_path_pulses(path,sample.rx,false,index)
	for i in range(index, _path_glyphs.size()):
		_path_glyphs[i].hide()
	# RF wave radius/width changes, unlike fixed link arrows. Keep their
	# small isolated draw to preserve constant stroke thickness at all phases.
	var rf_active := false
	for id in UPLINKS:
		var sample := _terminal_pulse(id)
		if sample.get("tx",0)>0 or sample.get("rx",0)>0:
			rf_active = true
			break
	_rf_wave_canvas.visible = rf_active
	if rf_active:
		_rf_wave_canvas.queue_redraw()

func _draw_rf_waves() -> void:
	var capture: Profiler = draw_profiler_source.call() if draw_profiler_source.is_valid() else null
	if capture != null:
		capture.begin_scope("ui.comms_draw_rf")
	for id in UPLINKS:
		var sample := _terminal_pulse(id)
		var tx: bool = sample.get("tx",0)>0
		var rx: bool = sample.get("rx",0)>0
		if not tx and not rx:
			continue
		var origin := _anchor(id,"rf_origin")
		if id == "HF-01":
			var radius := lerpf(8.0,25.0,_traffic_age/PULSE_SECONDS if tx else 1.0-_traffic_age/PULSE_SECONDS)
			_rf_wave_canvas.draw_arc(origin,radius,PI,TAU,20,_ink("text_bright"),1.6,true)
		else:
			var d := (_anchor(id,"rf_axis")-origin).normalized()
			var side := d.orthogonal()
			var t := clampf(_traffic_age/PULSE_SECONDS,0.0,1.0)
			var distance := lerpf(5.0,30.0,t if tx else 1.0-t)
			var mid := origin+d*distance
			var width := distance*0.32
			var forward := d if tx else -d
			_rf_wave_canvas.draw_polyline(PackedVector2Array([mid-forward*3.0+side*width,mid,mid-forward*3.0-side*width]),_ink("text_bright"),1.4,true)
	if capture != null:
		capture.end_scope()

func _draw_traffic() -> void:
	var capture: Profiler = draw_profiler_source.call() if draw_profiler_source.is_valid() else null
	if capture != null:
		capture.begin_scope("ui.comms_draw_traffic")
	for id in UPLINKS:
		var sample := _terminal_pulse(id)
		var tx: bool = sample.get("tx",0)>0
		var rx: bool = sample.get("rx",0)>0
		if not tx and not rx:
			continue
		var origin := _anchor(id,"rf_origin")
		if id != "HF-01":
			var d := (_anchor(id,"rf_axis")-origin).normalized()
			var side := d.orthogonal()
			_traffic_canvas.draw_colored_polygon(PackedVector2Array([origin,origin+d*31.0+side*10.0,origin+d*31.0-side*10.0]),Color(_ink("accent"),0.16))
		_traffic_canvas.draw_string(get_theme_default_font(),origin+Vector2(-14,-12),"TX/RX" if tx and rx else ("TX" if tx else "RX"),HORIZONTAL_ALIGNMENT_LEFT,-1,10,_ink("text_bright"))
	for id in RACKS:
		for terminal in _traffic_pulses:
			if _traffic_pulses[terminal].rack == id:
				_traffic_canvas.draw_string(get_theme_default_font(),_rack_io_point(id),"I/O",HORIZONTAL_ALIGNMENT_LEFT,-1,10,_ink("accent"))
				break
	if capture != null:
		capture.end_scope()

# Keep changing countdowns and exchange counts out of the equipment canvas.
func _header_text(pos: Vector2, value: String, font_size: int, role: String) -> void:
	_header_canvas.draw_string(get_theme_default_font(), pos, value, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, _ink(role))

func _header_right(pos: Vector2, value: String, font_size: int, role: String) -> void:
	var width := get_theme_default_font().get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	_header_text(pos - Vector2(width, 0), value, font_size, role)

# One exact rendered-value signature supplies the draw callback. No redraw
# for unchanged countdowns/counts, even on repeated command publications.
func _header_values() -> Array:
	var ready := 0
	var linked := 0
	var free := 0
	for u in _devices:
		if u.operation_state == "READY":
			ready += 1
			if u.id in RACKS and _rack_owner(u.id).is_empty():
				free += 1
	if _hf_snapshot.get("state", "") == "LINKED":
		linked += 1
	if _coupled():
		if _shared_sat.data.state == "LINKED":
			linked += 1
	else:
		for s in _sat_snapshot.values():
			if s.data.state == "LINKED":
				linked += 1
	var values := ["%d/%d READY" % [ready,_devices.size()], "%d LINKED" % linked, "%d FREE" % free]
	var next_aos: Dictionary = {}
	var next_los: Dictionary = {}
	for p in _predictions:
		if p.visible:
			if next_los.is_empty() or p.seconds_remaining < next_los.seconds_remaining:
				next_los = p
		elif next_aos.is_empty() or p.seconds_to_start < next_aos.seconds_to_start:
			next_aos = p
	for i in range(2):
		var p: Dictionary = next_aos if i==0 else next_los
		var seconds: int = p.get("seconds_to_start" if i==0 else "seconds_remaining",0)
		values.append("--" if p.is_empty() else "%s %02d:%02d" % [p.id, seconds/60, seconds%60])
	values.append("%02d" % _active_exchanges)
	values.append_array(_header_power)
	values.append(maxf(0.0, _holder.size.x - CANVAS.x))
	return values

func _invalidate_header_if_changed() -> void:
	var key := _header_values()
	if key != _header_key:
		_header_key = key
		if is_instance_valid(_panel_header_skin):
			_sync_panel_header()
		_header_canvas.queue_redraw()

# Inline header counts and display fallbacks use conventional lettering.
# Only _header_display creates segmented numeric fields.
func _header_fields(index: int, value: String, role: String) -> Array:
	if value == "--":
		return [[value,"text","muted"]]
	if index < 3:
		var split := value.find(" ")
		if split >= 0:
			return [[value.left(split),"text",role],[value.substr(split),"text","muted"]]
	elif index < 5:
		var split := value.rfind(" ")
		if split >= 0:
			return [[value.left(split+1),"text","muted"],[value.substr(split+1),"text",role]]
	return [[value,"text",role]]

func _header_readout(index: int, at: Vector2, value: String, fs: int, role: String, width: float, align: HorizontalAlignment) -> void:
	var fields := _header_fields(index,value,role)
	var key := [fields,fs,width]
	var retained: Dictionary = _header_readouts.get(index,{})
	if retained.is_empty() or retained.key != key:
		retained = {"key":key,"layout":Typography.layout_fields(fields,fs,width)}
		_header_readouts[index] = retained
	Typography.draw_prepared_readout(_header_canvas,at,retained.layout,palette_id,align)

# Fixed installed countdown windows keep printed orbital identity outside.
# Keep the entire power pair in one window, with the printed unit outside.
func _header_display(index: int, value: String, role: String, width: float) -> Dictionary:
	var key := [value,role,width]
	var retained: Dictionary = _header_readouts.get(index,{})
	if not retained.is_empty() and retained.key == key and retained.has("display"):
		return retained
	var contact := index in [3,4]
	var identity := ""
	var number := value
	var display_width := width
	if contact:
		var split := value.rfind(" ")
		if split >= 0:
			identity = value.left(split)
			number = value.substr(split+1)
		display_width = minf(58.0,width)
	else:
		number = value.trim_suffix(" kW")
	var fields: Array = [[number,"number",role]]
	if not contact:
		fields.append(["kW","text","muted"])
	var display := Typography.layout_recessed_display([fields],12 if contact else 13,Vector2(display_width,18),display_width)
	var offset_x := width-display_width
	var identity_layout := Typography.layout_fields([[identity,"text","muted"]],11,maxf(0.0,offset_x-3.0))
	retained = {"key":key,"display":display,"offset_x":offset_x,"identity_layout":identity_layout}
	_header_readouts[index] = retained
	return retained

func _draw_header_display(index: int, at: Vector2, value: String, role: String, width: float, paint_housing: bool = true) -> void:
	var retained := _header_display(index,value,role,width)
	if retained.display.is_empty():
		_header_readout(index,at+Vector2(width,14),value,12,role,width,HORIZONTAL_ALIGNMENT_RIGHT)
		return
	if index in [3,4]:
		Typography.draw_prepared_readout(_header_canvas,at+Vector2(float(retained.offset_x)-3.0,float(retained.display.baseline)),retained.identity_layout,palette_id,HORIZONTAL_ALIGNMENT_RIGHT)
	Typography.draw_recessed_display(_header_canvas,retained.display,palette_id,at+Vector2(float(retained.offset_x),0),true,paint_housing)

func _header_value_role(index: int, value: String, shortfall: bool) -> String:
	if value == "--":
		return "muted"
	if index in [6,7]:
		if shortfall:
			return "warning"
		# Known zero is a live measurement, not an inactive display.
		return "accent" if index == 6 else "text_bright"
	return "text_bright"

# Header-only authored compartments; the unchanged foreground painter
# still submits all captions and values at the original positions.
func _header_skin_plan(values: Array) -> Dictionary:
	var shift: float = values[9]
	var border := _ink("border")
	var source: Array = []
	var windows: Array = []
	for i in range(3):
		var x := 190.0 + i*88.0 + shift
		source.append(["hairline_outline",Rect2(x,1,84,34),border])
	var starts := [458.0,572.0,686.0,758.0,884.0]
	var ends := [565.0,679.0,751.0,877.0,950.0]
	for i in range(starts.size()):
		var x: float = starts[i]+shift
		var right: float = ends[i]+shift
		source.append(["hairline",Vector2(x,3),Vector2(x,34),border])
		if i == 2:
			continue
		var retained := _header_display(i+3,values[i+3],_header_value_role(i+3,values[i+3],bool(values[8])),right-x-4.0)
		if retained.display.is_empty():
			continue
		var window: Rect2 = retained.display.window
		window.position += Vector2(x+4.0+float(retained.offset_x),16)
		if window.position.x < x+1.0 or window.end.x > right or window.position.y < 15.0 or window.end.y > HEADER_HEIGHT-2.0:
			return {}
		windows.append({"rect":window,"palette":palette_id})
	if InstrumentDraw.display_housing_phases(windows).is_empty():
		return {}
	return {"source":source,"windows":windows}

func _sync_panel_header() -> void:
	if not is_instance_valid(_panel_header_skin):
		return
	var plan := _header_skin_plan(_header_key if not _header_key.is_empty() else _header_values())
	var supported := not plan.is_empty() and (_panel_header_test or InstrumentDraw.compact_matrix_supported(_header_canvas))
	var changed := plan != _panel_header_plan or supported != _panel_header_active
	_panel_header_plan = plan
	_panel_header_active = supported
	_panel_header_skin.visible = supported
	if changed:
		_panel_header_skin.queue_redraw()
		_header_canvas.queue_redraw()

func _draw_panel_header_skin() -> void:
	if not _panel_header_active:
		return
	var started := Time.get_ticks_usec()
	InstrumentDraw.draw_ordered_skin(_panel_header_skin,_panel_header_plan.source,true)
	InstrumentDraw.draw_display_housing_bank(_panel_header_skin,_panel_header_plan.windows)
	_panel_header_skin_calls += 1
	_panel_header_skin_us += Time.get_ticks_usec()-started

func _draw_header() -> void:
	var started := Time.get_ticks_usec() if not _panel_comparison.is_empty() else 0
	var capture: Profiler = draw_profiler_source.call() if draw_profiler_source.is_valid() else null
	if capture != null:
		capture.begin_scope("ui.comms_draw_header")
	var frame := _ink("border")
	_header_text(Vector2(0, 17), "COMMUNICATIONS", 20, "text_bright")
	_header_text(Vector2(0, 32), "SYSTEM OPERATIONS", 11, "muted")
	var values := _header_key if not _header_key.is_empty() else _header_values()
	var shift: float = values[9]
	# Operational counts, not diagnostic health assessments.
	for i in range(3):
		var x := 190.0 + i * 88.0 + shift
		if not _panel_header_active:
			_header_canvas.draw_rect(Rect2(x, 1, 84, 34), frame, false)
		_header_text(Vector2(x + 5, 12), ["EQUIPMENT", "LINK", "PROCESSING"][i], 10, "muted")
		_header_readout(i,Vector2(x+5,28),values[i],12,"text_bright",74.0,HORIZONTAL_ALIGNMENT_LEFT)
	# Contact forecasts and live exchange count retain their original meanings.
	var starts := [458.0, 572.0, 686.0, 758.0, 884.0]
	var ends := [565.0, 679.0, 751.0, 877.0, 950.0]
	var captions := ["NEXT AOS / PRED", "NEXT LOS / PRED", "EXCHANGES", "DEL / DEMAND", "UNSERVED"]
	for i in range(starts.size()):
		var x: float = starts[i] + shift
		var right: float = ends[i] + shift
		if not _panel_header_active:
			_header_canvas.draw_line(Vector2(x, 3), Vector2(x, 34), frame)
		_header_right(Vector2(right, 12), captions[i], 10, "muted")
		var value: String = values[3 + i]
		var role := _header_value_role(i+3,value,bool(values[8]))
		if i == 2:
			_header_readout(i+3,Vector2(right,30),value,15,role,right-x-4.0,HORIZONTAL_ALIGNMENT_RIGHT)
		else:
			_draw_header_display(i+3,Vector2(x+4.0,16),value,role,right-x-4.0,not _panel_header_active)
	_header_canvas.draw_line(Vector2(0, HEADER_HEIGHT - 1), Vector2(CANVAS.x + shift, HEADER_HEIGHT - 1), frame)
	if capture != null:
		capture.end_scope()
	if started > 0:
		_panel_header_calls += 1
		_panel_header_us += Time.get_ticks_usec()-started

# The container and all drawing children ignore input; native controls and
# the original canvas retain exactly the same hit coordinates. Device order
# is the model's existing authored order, not a style or spatial sort.
func _new_body_layer(parent: Control, layer_name: String) -> Control:
	var layer := Control.new()
	layer.name = layer_name
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.size = CANVAS
	parent.add_child(layer)
	return layer

func _create_body_layers() -> void:
	_body_canvas = _new_body_layer(_canvas, "OrderedBody")
	_routes_canvas = _new_body_layer(_body_canvas, "LogicalRoutes")
	_routes_canvas.draw.connect(_draw_body_region.bind("routes", _routes_canvas))
	_pair_canvas = _new_body_layer(_body_canvas, "LongRangePair")
	_pair_canvas.draw.connect(_draw_body_region.bind("pair", _pair_canvas))
	_equipment_root = _new_body_layer(_body_canvas, "Equipment")
	_register_canvas = _new_body_layer(_body_canvas, "InformationFrame")
	_register_canvas.draw.connect(_draw_body_region.bind("register", _register_canvas))

func _sync_equipment_layers() -> void:
	var order: Array[String] = []
	for unit in _devices:
		order.append(str(unit.id))
	if order == _equipment_order:
		return
	for id in _equipment_canvases.keys():
		if id not in order:
			var old: Control = _equipment_canvases[id]
			_equipment_root.remove_child(old)
			old.queue_free()
			_equipment_canvases.erase(id)
			_body_keys.erase(id)
	for index in range(order.size()):
		var id := order[index]
		if not _equipment_canvases.has(id):
			var layer := _new_body_layer(_equipment_root, id)
			layer.draw.connect(_draw_body_region.bind(id, layer))
			_equipment_canvases[id] = layer
		_equipment_root.move_child(_equipment_canvases[id], index)
	_equipment_order = order

func _route_signature() -> Array:
	var key: Array = [_assignment, _assignment_original, _assignment_valid(), _coupled()]
	for id in UPLINKS:
		var data := _uplink_data(id)
		key.append([data.get("rack", ""), data.get("active", false)])
	return key

func _pair_signature() -> Array:
	return [_coupled(), _shared_sat.get("data", {}).get("active", false) if _coupled() else false]

func _register_signature() -> Array:
	# The lower frames are independent of selection and preview state.
	return ["lower_registers"]

# Only data consumed by the corresponding device's draw callback. Keep exact
# command/observation inputs in the control path rather than visual rounding.
func _equipment_signature(unit: Dictionary) -> Array:
	var id: String = unit.id
	var key: Array = [unit.operation_state,
		unit.get("sequence_elapsed", 0) if unit.operation_state == "INITIALIZING" else 0,
		unit.get("sequence_total", 0) if unit.operation_state == "INITIALIZING" else 0,
		_stale_faults.has(id), id == selected_id or (not _assignment.is_empty() and id in RACKS and id != _assignment_original)]
	if _sat_snapshot.has(id):
		var sat: Dictionary = _sat_snapshot[id]
		key.append([_ice_band(sat.get("ice")), sat.get("ice_interlock"), _stale_ice.has(id), sat.get("motion"),
			sat.get("azimuth_deg") != null, sat.get("measurement", {}).get("carrier", false),
			posmod(_scenario_now, 3) if sat.get("motion") in ["SLEW", "PREPOSITION"] else 0])
	elif id == "HF-01":
		key.append(_hf_snapshot.get("measurement", {}).get("carrier", false))
	return key

func _invalidate_body_layer(id: String, target: Control, key: Array) -> void:
	if not _body_keys.has(id) or _body_keys[id] != key:
		_body_keys[id] = key
		target.queue_redraw()

func _invalidate_diagram_if_changed() -> void:
	_sync_equipment_layers()
	if is_instance_valid(_panel_body_skin):
		_sync_panel_body_skin()
	_invalidate_body_layer("routes", _routes_canvas, _route_signature())
	_invalidate_body_layer("pair", _pair_canvas, _pair_signature())
	for unit in _devices:
		var id: String = unit.id
		_invalidate_body_layer(id, _equipment_canvases[id], _equipment_signature(unit))
	_invalidate_body_layer("register", _register_canvas, _register_signature())

func _draw_body_region(id: String, target: Control) -> void:
	var started := Time.get_ticks_usec() if not _panel_comparison.is_empty() and (id == "register" or id in _equipment_order) else 0
	var capture: Profiler = draw_profiler_source.call() if draw_profiler_source.is_valid() else null
	if capture != null:
		capture.begin_scope("ui.comms_draw_body")
		capture.begin_scope("ui.comms_draw_region." + id)
	match id:
		"routes": _draw_logical_paths(target)
		"pair": _draw_pair(target)
		"register": _draw_information_frame(target)
		_:
			for unit in _devices:
				if unit.id == id:
					_draw_equipment(target, unit)
					break
	if capture != null:
		capture.end_scope()
		capture.end_scope()
	if started > 0:
		if id == "register":
			_panel_register_calls += 1
			_panel_register_us += Time.get_ticks_usec()-started
		else:
			_panel_body_calls += 1
			_panel_body_us += Time.get_ticks_usec()-started

func _draw_pair(target: Control) -> void:
	var accent := _ink("accent")
	var muted := _ink("muted")
	if _coupled():
		# Pair bracket is above the first horizontal routing lane, while
		# its captions occupy the legend column, never a data path.
		var pair_ink := accent if _shared_sat.data.active else muted
		var pair_role := "accent" if _shared_sat.data.active else "text"
		target.draw_polyline(PackedVector2Array([Vector2(182,258),Vector2(182,263),Vector2(298,263),Vector2(298,258)]),pair_ink,1.3,true)
		_text_at(target, Vector2(728,269),"SAT-LR PAIRED",10,pair_role)
		_text_at(target, Vector2(728,298),"CTRL SAT-01",10,"muted")

# Fixed equipment prefix, before its AA lead/artwork/observations.
# The same plan drives the ordinary individual painter and the pilot.
func _fixed_bay_plan(id: String) -> Dictionary:
	var frame := _ink("border")
	var bay: Rect2
	var dividers: Array = []
	var designation: Array = []
	var lettering: Array = []
	if id in ANTENNAS:
		bay = _antenna_bay_rect(id)
		var x := bay.position.x-4.0
		dividers = [["hairline",Vector2(x+158,103),Vector2(x+158,252),frame],
			["hairline",Vector2(x+ANTENNA_BANK_X,227),Vector2(x+230,227),frame]]
		if not id.begins_with("SAT"):
			designation = [Rect2(x+10,81,144,16),"HF" if id == "HF-01" else "VHF","LONG RANGE" if id == "HF-01" else "LOCAL CONTROL"]
		if id == "VHF-01":
			lettering = [Vector2(x+ANTENNA_BANK_X,117),"SUPPLY kW",10,"muted"]
	elif id in RACKS:
		bay = _rack_bay_rect(id)
		var indicators := _rack_indicator_rect(id)
		dividers = [["hairline",bay.position+Vector2(RACK_ART_WELL_WIDTH,4),bay.position+Vector2(RACK_ART_WELL_WIDTH,bay.size.y-4),frame],
			["hairline",indicators.position,Vector2(indicators.end.x,indicators.position.y),frame]]
	else:
		return {}
	return {"id":id,"rect":bay,"outline":["hairline_outline",bay,frame],"dividers":dividers,"designation":designation,"lettering":lettering,"palette":palette_id}

func _draw_fixed_bay_print(target: Control, plan: Dictionary) -> void:
	var designation: Array = plan.designation
	if not designation.is_empty():
		InstrumentDraw.draw_equipment_designation(target,designation[0],designation[1],designation[2],plan.palette)
	var lettering: Array = plan.lettering
	if not lettering.is_empty():
		_text_at(target,lettering[0],lettering[1],lettering[2],lettering[3])

func _draw_fixed_bay(target: Control, plan: Dictionary) -> void:
	if plan.is_empty():
		return
	InstrumentDraw.draw_ordered_skin(target,[plan.outline]+plan.dividers)
	_draw_fixed_bay_print(target,plan)

# Moving a later fixed prefix before earlier live equipment is safe only
# if it cannot intersect earlier paint. Use the complete authored bay
# and texture rectangle, plus conservative lead/RF/status envelopes.
func _bay_live_envelope(id: String, bay: Rect2) -> Rect2:
	var extent := bay.merge(_fitted_art(id))
	var at := _status_point(id)
	if id in ANTENNAS:
		extent = extent.merge(Rect2(at-Vector2(2,15),Vector2(64,55)))
	if id in UPLINKS or id in RACKS:
		extent = extent.expand(_anchor(id,"data_port")).expand(_routing_port(id))
	if id in UPLINKS:
		var origin := _anchor(id,"rf_origin")
		extent = extent.merge(Rect2(origin-Vector2(35,35),Vector2(70,70)))
	return extent.grow(2.0)

func _fixed_bay_bank_plan() -> Array:
	var plans: Array = []
	var earlier: Array[Rect2] = []
	# Device iteration order is authoritative; never spatially sort layers.
	for id in _equipment_order:
		var plan := _fixed_bay_plan(id)
		if plan.is_empty():
			return []
		var footprint: Rect2 = plan.rect
		for envelope in earlier:
			if footprint.grow(1.0).intersects(envelope):
				return []
		# Printed captions have bounded authored footprints. Preserve the
		# native font/fit instead of changing them to a substitute font.
		if not plan.designation.is_empty() and not footprint.encloses(plan.designation[0]):
			return []
		if not plan.lettering.is_empty():
			var caption: Array = plan.lettering
			var font := get_theme_default_font()
			var pixels: int = caption[2]
			var area := Rect2(caption[0]-Vector2(0,font.get_ascent(pixels)),Vector2(font.get_string_size(caption[1],HORIZONTAL_ALIGNMENT_LEFT,-1,pixels).x,font.get_height(pixels)))
			if not footprint.encloses(area):
				return []
		earlier.append(_bay_live_envelope(id,footprint))
		plans.append(plan)
	if plans.size() != ANTENNAS.size()+RACKS.size() or not InstrumentDraw.compact_bank_disjoint(plans):
		return []
	return plans

func _sync_panel_body_skin() -> void:
	if not is_instance_valid(_panel_body_skin):
		return
	var key := [_equipment_order.duplicate(),palette_id]
	var plan := _panel_body_plan if key == _panel_body_key else _fixed_bay_bank_plan()
	_panel_body_key = key
	var supported := not plan.is_empty() and (_panel_body_test or InstrumentDraw.compact_matrix_supported(_equipment_root))
	var changed := plan != _panel_body_plan or supported != _panel_body_active
	_panel_body_plan = plan
	if _panel_body_active != supported:
		_panel_body_active = supported
		for layer in _equipment_canvases.values():
			layer.queue_redraw()
	_panel_body_skin.visible = supported
	if _panel_body_skin.get_index() != 0:
		_equipment_root.move_child(_panel_body_skin,0)
	if changed:
		_panel_body_skin.queue_redraw()

func _draw_panel_body_skin() -> void:
	if not _panel_body_active:
		return
	var started := Time.get_ticks_usec()
	var outlines: Array = []
	var dividers: Array = []
	for plan in _panel_body_plan:
		outlines.append(plan.outline)
		dividers.append_array(plan.dividers)
	# Preserve native closed outline strips; group only the compatible
	# open hairlines. Lettering retains original font and baseline.
	InstrumentDraw.draw_ordered_skin(_panel_body_skin,outlines,true)
	InstrumentDraw.draw_ordered_skin(_panel_body_skin,dividers,true)
	for plan in _panel_body_plan:
		_draw_fixed_bay_print(_panel_body_skin,plan)
	_panel_body_skin_calls += 1
	_panel_body_skin_us += Time.get_ticks_usec()-started

func _draw_equipment(target: Control, unit: Dictionary) -> void:
	var bright := _ink("text_bright")
	var muted := _ink("muted")
	var accent := _ink("accent")
	var id: String = unit.id
	var kind := _kind(id)
	if not _panel_body_active:
		_draw_fixed_bay(target,_fixed_bay_plan(id))
	# The original AA leads still precede the original artwork and live
	# overlays in each individual equipment canvas.
	if id in UPLINKS:
		target.draw_line(_anchor(id,"data_port"),_routing_port(id),_ink("border"),1.0,true)
	elif id in RACKS:
		target.draw_line(_routing_port(id),_anchor(id,"data_port"),_ink("border"),1.0,true)
	var tint := bright
	if unit.operation_state in ["OFF","UNPOWERED","NEED START"]:
		tint = Color(muted,0.55)
	elif unit.operation_state == "INITIALIZING":
		tint = Color(bright,0.72)
	elif unit.operation_state == "FAULT":
		tint = Color(muted,0.8)
	target.draw_texture_rect(ART[kind], _fitted_art(id), false, tint)
	if id in RACKS:
		_draw_rack_indicators(target, unit)
	else:
		_draw_equipment_state(target, unit)
	if _sat_snapshot.has(id):
		var s: Dictionary = _sat_snapshot[id]
		_draw_mechanical(target, id,s)
		_draw_rf(target, id,s.measurement)
	elif id == "HF-01":
		_draw_rf(target, id,_hf_snapshot.get("measurement",{}))
	if id == selected_id or (not _assignment.is_empty() and id in RACKS and id != _assignment_original):
		var poly := _region(id,"selection_region")
		if not poly.is_empty():
			poly.append(poly[0])
			target.draw_polyline(poly,accent,1.3,true)

func _refresh_annunciators(active_alerts: Array[Dictionary]) -> void:
	var report := Conditions.assess(_devices, _consumers, _sat_snapshot, active_alerts)
	var key: Array = []
	for category in Conditions.CATEGORIES:
		key.append(report[category].state)
	_annunciator_report = report
	if key != _annunciator_key:
		_annunciator_key = key
		_annunciator_canvas.queue_redraw()

func _annunciator_cell(index: int) -> Rect2:
	# Fill down the left column first; the right column remains reserved.
	var cell := InstrumentDraw.compact_matrix_cell(index)
	cell.position += ANNUNCIATOR_FRAME.position
	return cell

func _annunciator_legend_rect() -> Rect2:
	var rect := InstrumentDraw.compact_matrix_legend_rect()
	rect.position += ANNUNCIATOR_FRAME.position
	return rect

func _draw_annunciators() -> void:
	var plans: Array = []
	for i in range(ANNUNCIATOR_COLUMNS * ANNUNCIATOR_ROWS):
		var rect := _annunciator_cell(i)
		var defined := i < Conditions.CATEGORIES.size()
		var state: int = _annunciator_key[i] if defined and i < _annunciator_key.size() else Conditions.State.INACTIVE
		var caption: String = ANNUNCIATOR_CAPTIONS[i] if defined else "RSVD %02d" % (i+1)
		var role := "" if state == Conditions.State.INACTIVE else "alert_caution"
		# Spare positions never receive a state or backlighting.
		plans.append(InstrumentDraw.compact_annunciator_plan(rect,caption,palette_id,role,9,state == Conditions.State.STALE,not defined))
	InstrumentDraw.draw_compact_annunciator_bank(_annunciator_canvas,plans,true)
	InstrumentDraw.draw_centered_label(_annunciator_canvas, _annunciator_legend_rect(), "! ACTIVE / ? STALE", _ink("muted"), 9)

func _information_frame_rules() -> Array:
	var frame := _ink("border")
	var rules: Array = [
		["hairline",Vector2(DETAIL_FRAME.position.x,319),Vector2(DETAIL_FRAME.end.x,319),frame],
		["hairline",Vector2(ANNUNCIATOR_FRAME.position.x,319),Vector2(ANNUNCIATOR_FRAME.end.x,319),frame],
		["hairline",Vector2(ACTIVITY_FRAME.position.x,322),Vector2(ACTIVITY_FRAME.end.x,322),frame]]
	for i in range(1,ACTIVITY_ROWS):
		var y := ACTIVITY_ROW_TOP+float(i)*ACTIVITY_ROW_PITCH
		rules.append(["hairline",Vector2(ACTIVITY_LEFT,y-1),Vector2(ACTIVITY_LEFT+ACTIVITY_WIDTH,y-1),frame])
	return rules

func _draw_information_frame(target: Control) -> void:
	var frame := _ink("border")
	for rect in [DETAIL_FRAME, ANNUNCIATOR_FRAME, ACTIVITY_FRAME, FEEDBACK_FRAME]:
		target.draw_rect(rect,frame,false)
	_text_at(target,Vector2(DETAIL_LEFT,316),"SELECTED EQUIPMENT",10,"muted")
	_text_at(target,ANNUNCIATOR_FRAME.position+Vector2(6,11),"ANNUNCIATORS",10,"muted")
	# Same closed strips and captions, same rule endpoints and order;
	# only adjacent compatible open rules become a native line list.
	InstrumentDraw.draw_ordered_skin(target,_information_frame_rules(),_panel_register_grouped)

# Small bounded pool; fixed link arrows never regenerate their geometry.
# Instance-local current layouts; no per-frame preparation or mutable
# cross-instrument cache. Native Label retains its ordinary text.
class AntennaCapBank:
	extends Control
	const Cap = preload("res://ui/instrumentation/compact_instrument_button.gd")
	const D = preload("res://ui/instrumentation/instrument_draw.gd")
	const P = preload("res://ui/palettes.gd")
	var caps: Array[Cap] = []
	var grouped := false
	var prepared := true
	var panel_grouping := false
	var paint_probe := false
	var paint_calls := 0
	var paint_us := 0

	func _ready() -> void:
		set_notify_transform(true)

	func _notification(what: int) -> void:
		if what == NOTIFICATION_TRANSFORM_CHANGED and is_inside_tree():
			queue_redraw()

	func set_prepared(enabled: bool) -> void:
		if prepared != enabled:
			prepared = enabled
			queue_redraw()

	func add_cap(cap: Cap) -> void:
		caps.append(cap)
		cap.appearance_changed.connect(queue_redraw)

	func set_grouped(enabled: bool) -> void:
		grouped = enabled
		for cap in caps:
			cap.set_external_paint(enabled)
		queue_redraw()

	func plans() -> Array:
		var result: Array = []
		for cap in caps:
			if not is_instance_valid(cap) or not cap.visible:
				continue
			var plan := D.compact_button_plan(Rect2(cap.position,cap.size),cap.text,cap.palette_id,P.technical_font(),cap.get_theme_font_size("font_size"),cap.get_draw_mode(),cap.lamp,cap.indicator_on,cap.has_focus())
			if not plan.is_empty():
				result.append(plan)
		return result

	func _draw() -> void:
		if grouped:
			var started := Time.get_ticks_usec() if paint_probe else 0
			if panel_grouping:
				D.draw_panel_cap_bank(self,plans(),P.technical_font())
			else:
				D.draw_compact_bank(self,plans(),P.technical_font(),prepared)
			if paint_probe:
				paint_calls += 1
				paint_us += Time.get_ticks_usec()-started

# Transform-dependent native/prepared choice without frame polling.
class SkinRegion:
	extends Control

	func _ready() -> void:
		set_notify_transform(true)

	func _notification(what: int) -> void:
		if what == NOTIFICATION_TRANSFORM_CHANGED and is_inside_tree():
			queue_redraw()

class EquipmentFace:
	extends Control
	const Draw = preload("res://ui/instrumentation/instrument_draw.gd")
	signal appearance_changed
	var _key: Array = []
	var external_paint := false
	var _last_external_mode := -1
	var paint_probe := false
	var paint_calls := 0
	var paint_us := 0

	func _notification(what: int) -> void:
		if what == NOTIFICATION_TRANSFORM_CHANGED and is_inside_tree():
			refresh_appearance()

	func _ready() -> void:
		var row := get_parent() as Button
		set_notify_transform(true)
		resized.connect(refresh_appearance)
		visibility_changed.connect(refresh_appearance)
		row.mouse_entered.connect(refresh_appearance)
		row.mouse_exited.connect(refresh_appearance)
		row.button_down.connect(refresh_appearance)
		row.button_up.connect(refresh_appearance)
		row.focus_entered.connect(refresh_appearance)
		row.focus_exited.connect(refresh_appearance)

	func refresh_appearance() -> void:
		queue_redraw()
		if external_paint:
			appearance_changed.emit()

	func set_external_paint(enabled: bool) -> void:
		external_paint = enabled
		_last_external_mode = -1
		refresh_appearance()

	func publish(rack: bool, identity: String, state: String, context: String, palette: String, state_role: String, context_ink: Color, selected: bool, disabled: bool) -> void:
		var key := [rack,identity,state,context,palette,state_role,context_ink,selected,disabled]
		if key != _key:
			_key = key
			refresh_appearance()

	func plan(offset: Vector2) -> Dictionary:
		if _key.is_empty():
			return {}
		var row := get_parent() as Button
		return Draw.faceplate_plan(Rect2(offset,size),_key[0],_key[1],_key[2],_key[3],_key[4],_key[5],_key[6],_key[7],row.get_draw_mode())

	func _draw() -> void:
		if _key.is_empty():
			return
		var row := get_parent() as Button
		if external_paint:
			var mode := int(row.get_draw_mode())
			if mode != _last_external_mode:
				_last_external_mode = mode
				appearance_changed.emit()
			return
		var started := Time.get_ticks_usec() if paint_probe else 0
		Draw.draw_faceplate(self,size,_key[0],_key[1],_key[2],_key[3],_key[4],_key[5],_key[6],_key[7],row.get_draw_mode(),true)
		if paint_probe:
			paint_calls += 1
			paint_us += Time.get_ticks_usec()-started

class EquipmentFaceBank:
	extends Control
	const Draw = preload("res://ui/instrumentation/instrument_draw.gd")
	var faces: Array[EquipmentFace] = []
	var paint_calls := 0
	var paint_us := 0

	func _ready() -> void:
		set_notify_transform(true)

	func _notification(what: int) -> void:
		if what == NOTIFICATION_TRANSFORM_CHANGED and is_inside_tree():
			queue_redraw()

	func add_face(face: EquipmentFace) -> void:
		faces.append(face)
		face.appearance_changed.connect(queue_redraw)
		face.set_external_paint(true)
		queue_redraw()

	func plans() -> Array:
		var result: Array = []
		for face in faces:
			if not is_instance_valid(face) or not face.is_visible_in_tree():
				continue
			var row := face.get_parent() as Button
			var plan := face.plan(row.position)
			if not plan.is_empty():
				result.append(plan)
		return result

	func _draw() -> void:
		var started := Time.get_ticks_usec()
		Draw.draw_faceplate_bank(self,plans())
		paint_calls += 1
		paint_us += Time.get_ticks_usec()-started

class HeaderFace:
	extends Control

	func _ready() -> void:
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		set_notify_transform(true)

	func _notification(what: int) -> void:
		if what == NOTIFICATION_TRANSFORM_CHANGED and is_inside_tree():
			queue_redraw()

class SupplyHousingBank:
	extends Control
	const Draw = preload("res://ui/instrumentation/instrument_draw.gd")
	var faces: Array[ReadingFace] = []
	var allow_headless_for_test := false
	var active := false
	var current: Array = []
	var paint_calls := 0
	var paint_us := 0

	func _ready() -> void:
		set_notify_transform(true)

	func _notification(what: int) -> void:
		if what == NOTIFICATION_TRANSFORM_CHANGED and is_inside_tree():
			refresh()

	func add_face(face: ReadingFace) -> void:
		faces.append(face)
		face.housing_changed.connect(refresh)

	func plans() -> Array:
		var result: Array = []
		for face in faces:
			if not is_instance_valid(face) or not face.is_visible_in_tree() or face.display.is_empty():
				continue
			var label := face.get_parent() as Label
			if label == null or label.get_parent() != get_parent() or label.rotation != 0.0 or label.scale != Vector2.ONE or face.position != Vector2.ZERO or face.rotation != 0.0 or face.scale != Vector2.ONE:
				return []
			var window: Rect2 = face.display.window
			if not Rect2(Vector2.ZERO,face.size).encloses(window):
				return []
			window.position += label.position
			# Only the housing moves earlier; do not cross overlapping
			# visible siblings between this bank and its original label.
			for index in range(get_index()+1,label.get_index()):
				var sibling := get_parent().get_child(index) as Control
				if sibling == null or not sibling.is_visible_in_tree():
					continue
				if sibling.rotation != 0.0 or sibling.scale != Vector2.ONE or window.grow(1.0).intersects(Rect2(sibling.position,sibling.size).grow(1.0)):
					return []
			result.append({"rect":window,"palette":face._palette})
		return result

	func refresh() -> void:
		var next := plans()
		var supported := not next.is_empty() and not Draw.display_housing_phases(next).is_empty() and (allow_headless_for_test or Draw.compact_matrix_supported(self))
		if next == current and supported == active:
			return
		current = next
		active = supported
		for face in faces:
			if is_instance_valid(face):
				face.set_external_housing(active)
		queue_redraw()

	func _draw() -> void:
		if not active:
			return
		var started := Time.get_ticks_usec()
		Draw.draw_display_housing_bank(self,current)
		paint_calls += 1
		paint_us += Time.get_ticks_usec()-started

class ReadingFace:
	extends Control
	signal housing_changed
	var external_housing := false
	var paint_probe := false
	var paint_calls := 0
	var paint_us := 0
	const T = preload("res://ui/instrumentation/instrument_typography.gd")
	const P = preload("res://ui/palettes.gd")
	var _lines: Array = []
	var _palette := ""
	var _pixels := 10
	var _key: Array = []
	var layouts: Array = []
	var display: Dictionary = {}
	var _display_width := 0.0
	var _prefix_reserve := ""
	var _housing_key: Array = []
	func _ready() -> void:
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		resized.connect(_prepare)
		visibility_changed.connect(_housing_visibility_changed)
		set_notify_transform(true)

	func _notification(what: int) -> void:
		# Pixel-grid replay depends on the physical presentation transform,
		# not on the retained semantic layout. No polling or per-frame redraw.
		if what == NOTIFICATION_TRANSFORM_CHANGED and is_inside_tree():
			queue_redraw()
			housing_changed.emit()

	func _housing_visibility_changed() -> void:
		housing_changed.emit()

	func set_external_housing(enabled: bool) -> void:
		if enabled != external_housing:
			external_housing = enabled
			queue_redraw()

	func publish(lines: Array, palette: String, pixels: int, display_width: float, prefix_reserve: String) -> void:
		_lines = lines
		_palette = palette
		_pixels = pixels
		_display_width = display_width
		_prefix_reserve = prefix_reserve
		_prepare()

	func _prepare() -> void:
		var key := [_lines,_pixels,size.x,_display_width,_prefix_reserve,size.y if _display_width > 0.0 else 0.0]
		if key != _key:
			_key = key
			display = T.layout_recessed_display(_lines,_pixels,size,_display_width,_prefix_reserve) if _display_width > 0.0 else {}
			layouts = display.layouts if not display.is_empty() else T.layout_field_lines(_lines,_pixels,size.x)
		queue_redraw_if_changed()
		var housing_key := [display.get("window",Rect2()),_palette]
		if housing_key != _housing_key:
			_housing_key = housing_key
			housing_changed.emit()

	var _draw_key: Array = []
	func queue_redraw_if_changed() -> void:
		var key := [_key,_palette,size.y]
		if key != _draw_key:
			_draw_key = key
			queue_redraw()

	func _draw() -> void:
		var started := Time.get_ticks_usec() if paint_probe else 0
		_paint_readout()
		if paint_probe:
			paint_calls += 1
			paint_us += Time.get_ticks_usec()-started

	func _paint_readout() -> void:
		if not display.is_empty():
			T.draw_recessed_display(self,display,_palette,Vector2.ZERO,true,not external_housing)
			return
		var font := P.technical_font()
		var pitch := ceilf(font.get_height(_pixels))
		var y := roundf(maxf(0.0,(size.y-pitch*layouts.size())*0.5)+font.get_ascent(_pixels))
		for layout in layouts:
			T.draw_prepared_readout(self,Vector2(0,y),layout,_palette,HORIZONTAL_ALIGNMENT_LEFT)
			y += pitch

class TrafficGlyph:
	extends Node2D
	var ink := Color.WHITE
	func _draw() -> void:
		InstrumentDraw.draw_route_arrow(self,Vector2.ZERO,ink)
