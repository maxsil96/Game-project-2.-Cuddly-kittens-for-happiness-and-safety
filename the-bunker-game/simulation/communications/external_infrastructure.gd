extends RefCounted
## Actual remote conditions. The directory is an independent historical record.
const NODES := {
	"RLY-01": {"kind": "RELAY", "position": Vector2(0.235294, 0.026316), "dishes": 0, "forward": true},
	"RLY-02": {"kind": "RELAY", "position": Vector2(0.47, 0.27), "dishes": 0, "forward": true},
	"RLY-03": {"kind": "RELAY", "position": Vector2(0.68, 0.65), "dishes": 1, "forward": true},
	"RLY-04": {"kind": "RELAY", "position": Vector2(0.20, 0.34), "dishes": 0, "forward": true},
	"WX-01": {"kind": "WEATHER", "position": Vector2(0.82, 0.37), "dishes": 1, "forward": false},
}
# Bidirectional compatible potential links. Remote contact schedules use the
# same scenario-clock cycle as the local orbital directory.
const EDGES := {
	"T02": {"a": "RLY-02", "b": "RLY-03", "rate": 128, "latency": 1, "windows": []},
	"T03": {"a": "RLY-02", "b": "WX-01", "rate": 256, "latency": 1, "windows": []},
	# T01 is retired. RLY-01 now occupies the unobstructed channel A site;
	# T04 serves the occluded RLY-04 site and T05 serves the regional relay.
	"T04": {"a": "RLY-01", "b": "RLY-04", "rate": 80, "latency": 1, "windows": []},
	"T05": {"a": "RLY-01", "b": "RLY-02", "rate": 128, "latency": 1, "windows": []},
}
const Sweep = preload("res://simulation/communications/leo_strip_projection.gd")
const AuthoredGround = preload("res://simulation/communications/authored_ground_directory.gd")
const Catalogue = preload("res://simulation/communications/orbital_catalogue.gd")
const RemoteConfiguration = preload("res://simulation/communications/network_remote_configuration.gd")
const RemoteServices = preload("res://simulation/communications/remote_service_records.gd")
const WeatherPackage = preload("res://simulation/data/weather_reporting_package.gd")
const WeatherReport = preload("res://simulation/data/weather_routine_report.gd")
const RegionalWeather = preload("res://simulation/environment/regional_weather.gd")
const WeatherTrajectory = preload("res://simulation/environment/weather_trajectory.gd")
const WeatherForecast = preload("res://simulation/environment/weather_forecast.gd")
const EVENT_REPORT_LIMIT := 3
var regional_weather: RegionalWeather
var _configuration: RemoteConfiguration
var orbital_catalogue: Catalogue
var _scenario_fixture: RefCounted
var _authored_manifest: Dictionary = {}
var _ground_incident: Dictionary = {}
var _definitions: Dictionary
var _edge_definitions: Dictionary
var _nodes: Dictionary = {}
var _edges: Dictionary = {}
var _relay_seconds := 0
var _uploads: Dictionary = {}
# Remote committed capability, independent of any returned ACK.
var _weather_installations: Dictionary = {}
# Latest undelivered routine per installed source. Schedule is derived from
# immutable install anchors and station time; no per-node tick or route poll.
var _weather_reports: Dictionary = {}
# Bounded private issue evidence: at most three event entries per source.
# Retain the report plus its original plan/admission solely for detached
# validation; never put the plan in a transport payload or known reading.
var _weather_event_reports: Dictionary = {}
# Derived first pending report per source; updated only at issue/receipt/purge.
var _weather_event_pending: Dictionary = {}
var _weather_attempt_issue: Dictionary = {}
# One bounded immutable remote payload pinned while the shared scheduler
# owns its transfer. New observations may replace the outbox, not this pin.
var _weather_attempt: Dictionary = {}
var _weather_next_due := -1

# Explicit fixture and compiled manifest are separate scenario inputs.
# The application explicitly supplies the commissioned manifest; omitted
# manifest retains the legacy regression scenario.
func _init(catalogue: Catalogue = null, scenario_fixture: RefCounted = null, authored_manifest: Dictionary = {}) -> void:
	assert(scenario_fixture == null or authored_manifest.is_empty(), "Choose one scenario input")
	_scenario_fixture = scenario_fixture
	_authored_manifest = authored_manifest.duplicate(true)
	orbital_catalogue = catalogue if catalogue != null or scenario_fixture != null else Catalogue.new(true)
	var definitions := directory_for(orbital_catalogue, scenario_fixture, _authored_manifest, false)
	_definitions = definitions.nodes
	_edge_definitions = definitions.edges
	regional_weather = RegionalWeather.new(_weather_coordinates(),_weather_sources())
	_configuration = RemoteConfiguration.new(definitions)
	for id in _definitions:
		_nodes[id] = {"online": true, "beacon": true, "receiver": true,
			"forward": _definitions[id].forward, "dishes": _definitions[id].dishes, "loss": 0.0}
	if not _authored_manifest.is_empty():
		var conditions := AuthoredGround.initial_conditions(_authored_manifest)
		for id in conditions:
			_nodes[id] = conditions[id]
	for id in _edge_definitions:
		_edges[id] = true
		var edge: Dictionary = _edge_definitions[id]
		if not edge.has("orbital_id") and not edge.has("crosslink") and edge.windows.is_empty() and _definitions[edge.a].kind != "ORBITAL" and _definitions[edge.b].kind != "ORBITAL":
			for endpoint in [edge.a, edge.b]:
				if not _ground_incident.has(endpoint):
					_ground_incident[endpoint] = []
				_ground_incident[endpoint].append(id)
	# Hidden failures in regression scenarios are injected separately from
	# the directory. All production terrestrial links start physically available.
	if _scenario_fixture != null and _scenario_fixture.has_method("initial_disabled_edges"):
		for id in _scenario_fixture.call("initial_disabled_edges"):
			set_edge_enabled(id, false)

# Fixed actual ground geography, including unknown installations. Meridian
# is not a remote forwarding node; use the authoritative authored anchor
# shared with orbital geometry. The legacy fixture uses normalized x.
func _weather_coordinates() -> Dictionary:
	# Legacy regression geography is deliberately unchanged. Authored
	# geography uses the full V09 axis, including its new extensions.
	var meridian_fraction := 0.3 if _authored_manifest.is_empty() else Sweep.MERIDIAN_X / Sweep.MAP_WIDTH
	var result := {"MERIDIAN":roundi(meridian_fraction * WeatherTrajectory.REGION_SPAN)}
	for source in _definitions:
		var definition: Dictionary = _definitions[source]
		if definition.kind == "ORBITAL":
			continue
		var fraction: float
		if definition.has("ground_anchor"):
			var anchor: Vector2 = definition.ground_anchor
			fraction = anchor.x / Sweep.MAP_WIDTH
		else:
			var position: Vector2 = definition.position
			fraction = position.x
		result[source] = roundi(clampf(fraction,0.0,1.0)*WeatherTrajectory.REGION_SPAN)
	return result

func _weather_sources() -> Array[String]:
	var result: Array[String] = []
	for source in _definitions:
		if _definitions[source].kind == WeatherPackage.TARGET_KIND:
			result.append(source)
	result.sort()
	return result

# Initial scenario topology from the supplied catalogue, independent of world
# equipment state. The router calls this with the station-known catalogue.
static func directory_for(catalogue: Catalogue = null, scenario_fixture: RefCounted = null, authored_manifest: Dictionary = {}, known_only: bool = true) -> Dictionary:
	var ground := {"nodes": NODES.duplicate(true), "edges": EDGES.duplicate(true)} if authored_manifest.is_empty() else AuthoredGround.directory(authored_manifest, known_only)
	var nodes: Dictionary = ground.nodes
	var edges: Dictionary = ground.edges
	if scenario_fixture != null:
		return scenario_fixture.call("augment_directory", {"nodes": nodes, "edges": edges})
	if catalogue == null:
		return {"nodes": nodes, "edges": edges}
	for id in catalogue.ids():
		var key := catalogue.protocol_id(id)
		var serial := int(id.get_slice("-", 1)) - 1
		nodes[key] = {"kind": "ORBITAL", "position": Vector2(0.65 + float(serial % 5) * 0.075, 0.0),
			"dishes": 0, "forward": true, "orbital_id": id, "designation": catalogue.definition(id).designation, "orbit_class": "HEO" if key.begins_with("HEO-") else "LEO"}
	# Only the independently known directory needs presentation sweep metadata.
	var coverage := {}
	# Legacy remote contact windows belong to the legacy layout only.
	# Authored scenarios derive remote windows from known or actual ground
	# definitions separately. Never consult actual equipment for predictions.
	if authored_manifest.is_empty():
		for site in catalogue.remote_sites():
			for id in catalogue.remote_ids(site):
				var key := catalogue.protocol_id(id)
				var edge_id := "S%02d%s" % [int(id.get_slice("-", 1)), "W" if site == "WX-01" else "R"]
				edges[edge_id] = {"a": key, "b": site, "rate": 16384, "latency": 1,
					"orbital_id": id, "site": site, "windows": []}
	else:
		var width := float(authored_manifest.get("coverage_width", Sweep.DEFAULT_WIDTH))
		# Compute each satellite pass list once, then translate by site X.
		# The resulting immutable schedules are used by both timed exchanges
		# and known predictions; no orbital geometry work in the tick loop.
		for id in catalogue.ids():
			var key := catalogue.protocol_id(id)
			if not key.begins_with("LEO-"):
				continue
			var passes := Sweep.passes(catalogue, id)
			if known_only:
				coverage[key] = passes
			for site in ground.nodes:
				var definition: Dictionary = nodes[site]
				if definition.kind == "ORBITAL" or int(definition.dishes) <= 0:
					continue
				var anchor: Vector2 = definition.ground_anchor
				var windows := Sweep.windows_for(passes, anchor.x, width)
				var edge_id := "SAT:%s:%s" % [key, site]
				edges[edge_id] = {"a": key, "b": site, "rate": 16384, "latency": 1,
					"orbital_id": id, "site": site, "windows": [], "projected_windows": windows}
	for id in catalogue.crosslink_ids():
		var pair := catalogue.crosslink_definition(id)
		edges[id] = {"a": catalogue.protocol_id(pair.a), "b": catalogue.protocol_id(pair.b), "rate": 512, "latency": 1, "crosslink": id, "windows": []}
	var result := {"nodes": nodes, "edges": edges}
	if known_only and not authored_manifest.is_empty():
		result["coverage"] = {"width": float(authored_manifest.get("coverage_width", Sweep.DEFAULT_WIDTH)), "passes": coverage}
	return result

# The scenario supplies independent initial knowledge, not the actual world
# directory or mutable equipment conditions. Catalogue revisions only change
# the orbital membership; ground definitions stay with the selected scenario.
func known_directory(catalogue: Catalogue, scenario_fixture: RefCounted = null) -> Dictionary:
	return directory_for(catalogue, scenario_fixture, _authored_manifest, true)

# A detached list from scenario-known definitions only, not receiver state.
func known_orbital_sites(catalogue: Catalogue, id: String) -> Array[String]:
	var sites: Array[String] = []
	if _authored_manifest.is_empty():
		for site in catalogue.remote_sites():
			if id in catalogue.remote_ids(site):
				sites.append(site)
	elif catalogue.protocol_id(id).begins_with("LEO-"):
		for site in _authored_manifest.initial_known.nodes:
			if int(_authored_manifest.initial_known.nodes[site].dishes) > 0:
				sites.append(site)
	sites.sort()
	return sites

# Known static post locations only; actual activation/health belongs to future
# service owners. Posts are not network nodes or routable edges.
func known_monitoring_posts() -> Dictionary:
	var result := {}
	if _authored_manifest.is_empty():
		return result
	for id in _authored_manifest.initial_known.get("posts", {}):
		var post: Dictionary = _authored_manifest.initial_known.posts[id]
		result[id] = {"parent": post.parent, "designation": post.designation,
			"anchor": Vector2(float(post.anchor[0]), float(post.anchor[1]))}
	return result

func has_authored_manifest() -> bool:
	return not _authored_manifest.is_empty()

func repository_scope() -> String:
	return "authored" if has_authored_manifest() else "legacy"

func known_local_links() -> Dictionary:
	if _authored_manifest.is_empty():
		return {}
	return AuthoredGround.local_links(_authored_manifest, true)

func actual_local_links() -> Dictionary:
	if _authored_manifest.is_empty():
		return {}
	return AuthoredGround.local_links(_authored_manifest, false)

# Retained for explicit developer fixtures, not a source of known predictions.
func directory() -> Dictionary:
	return {"nodes": _definitions.duplicate(true), "edges": _edge_definitions.duplicate(true)}

func set_node_online(id: String, online: bool) -> bool:
	if not _nodes.has(id):
		return false
	_nodes[id].online = online
	return true

func set_dishes(id: String, count: int) -> bool:
	if not _nodes.has(id) or count < 0 or count > int(_definitions[id].dishes):
		return false
	_nodes[id].dishes = count
	return true

func set_edge_enabled(id: String, enabled: bool) -> bool:
	if not _edges.has(id):
		return false
	_edges[id] = enabled
	return true

func set_beacon(id: String, enabled: bool) -> bool:
	if not _nodes.has(id):
		return false
	_nodes[id].beacon = enabled
	return true

func set_receiver(id: String, enabled: bool, loss: float = 0.0) -> bool:
	if not _nodes.has(id) or not is_finite(loss) or loss < 0.0:
		return false
	_nodes[id].receiver = enabled
	_nodes[id].loss = loss
	return true

func beacon_available(id: String) -> bool:
	return _nodes.has(id) and _nodes[id].online and _nodes[id].beacon

func receiver_available(id: String) -> bool:
	return _nodes.has(id) and _nodes[id].online and _nodes[id].receiver

func uplink_loss(id: String) -> float:
	return float(_nodes.get(id, {}).get("loss", 0.0))

func set_relay_condition(beacon: bool, receiver: bool, upstream: bool) -> void:
	set_beacon("RLY-01", beacon)
	set_receiver("RLY-01", receiver)
	for id in _relay_upstream_edges():
		set_edge_enabled(id, upstream)

func advance_interval() -> void:
	_relay_seconds = _relay_seconds + 1 if receiver_available("RLY-01") else 0

func relay_uptime() -> int:
	return _relay_seconds

# Native HF status describes physical upstream availability at its direct
# relay, not a configured or verified route to a distant service.
func _relay_upstream_edges() -> Array[String]:
	var result: Array[String] = []
	result.assign(_ground_incident.get("RLY-01", []))
	return result

func ground_upstream(id: String) -> bool:
	for edge_id in _ground_incident.get(id, []):
		var edge: Dictionary = _edge_definitions[edge_id]
		var neighbor: String = edge.b if edge.a == id else edge.a
		if _edges[edge_id] and receiver_available(neighbor):
			return true
	return false

func relay_upstream() -> bool:
	return ground_upstream("RLY-01")

# Pure predicted remaining time from the supplied catalogue and definition.
# -1 = persistent/continuous, 0 = unavailable at this scenario second.
static func remaining_for(edge: Dictionary, catalogue: Catalogue, now: int) -> int:
	if edge.is_empty():
		return 0
	if edge.has("crosslink"):
		if catalogue == null:
			return 0
		var link := catalogue.crosslink_contact(edge.crosslink, now)
		if link.is_empty() or not link.visible:
			return 0
		return -1 if link.continuous else int(link.seconds_remaining)
	if edge.has("orbital_id"):
		if catalogue == null:
			return 0
		if catalogue.protocol_id(edge.orbital_id).is_empty():
			return 0
		var reading := Catalogue.contact_at(edge.projected_windows, now, Catalogue.Baseline.SCENARIO_PHASE_OFFSET) if edge.has("projected_windows") else catalogue.remote_contact(edge.orbital_id, edge.site, now)
		if reading.is_empty() or not reading.visible:
			return 0
		return -1 if reading.continuous else int(reading.seconds_remaining)
	var windows: Array = edge.windows
	if windows.is_empty():
		return -1
	# Explicit scenario schedules declare their own cycle. No scripted
	# orbital period or fixture identity is part of production geometry.
	var period: int = edge.get("period", 0)
	if period <= 0:
		return 0
	var phase := posmod(now, period)
	for window in windows:
		if phase >= int(window[0]) and phase < int(window[1]):
			return int(window[1]) - phase
	return 0

# Actual geometry, not exposed to the known route planner.
func predicted_remaining(id: String, now: int) -> int:
	return remaining_for(_edge_definitions.get(id, {}), orbital_catalogue, now)

func predicted_edge(id: String, now: int) -> bool:
	return predicted_remaining(id, now) != 0

func edge_available(id: String, now: int) -> bool:
	if not predicted_edge(id, now) or not _edges.get(id, false):
		return false
	var edge: Dictionary = _edge_definitions[id]
	if not receiver_available(edge.a) or not receiver_available(edge.b):
		return false
	if edge.has("crosslink"):
		return orbital_catalogue.crosslink_visible(edge.crosslink, now) and beacon_available(edge.a) and beacon_available(edge.b)
	if edge.has("orbital_id") or not edge.windows.is_empty():
		return int(_nodes[edge.b].dishes) > 0 and beacon_available(edge.a)
	return true

func can_forward(id: String) -> bool:
	return receiver_available(id) and _nodes[id].forward

func status_payload(id: String, sequence: int, now: int) -> Dictionary:
	if not receiver_available(id):
		return {}
	var unit: Dictionary = _nodes[id]
	return {"source": id, "sequence": sequence, "issued_at": now,
		"equipment": {"functioning_sat_terminals": int(unit.dishes), "forwarding": bool(unit.forward)},
		"text": "%s / STATUS ACK %06d\nSERVICE: RESPONDING\nFUNCTIONING SAT TERMINALS: %d\nFORWARDING: %s" % [
			id, sequence, unit.dishes, "ENABLED" if unit.forward else "DISABLED"]}

# Application service reply at modeled outbound delivery only. Static
# authored descriptors are not part of the locally known topology directory.
func remote_service_reply(request: Dictionary, now: int) -> Dictionary:
	if not RemoteServices.valid_request(request) or not receiver_available(request.target):
		return {}
	if request.kind == "WEATHER":
		if not weather_attempt_matches(request.target,request.content):
			return {}
		return RemoteServices.reply_for(request,now,repository_scope(),_weather_attempt)
	if request.kind == "UPLOAD":
		if _definitions[request.target].kind != WeatherPackage.TARGET_KIND:
			return {}
		# A complete delivered attempt installs once; a repeated upload
		# returns the same committed capability without restarting it.
		if not _weather_installations.has(request.target):
			_weather_installations[request.target] = {"package": WeatherPackage.ID, "installed_at": now}
			var due := WeatherReport.next_deadline(now,now)
			if _weather_next_due < 0 or due < _weather_next_due:
				_weather_next_due = due
	return RemoteServices.reply_for(request, now, repository_scope())

# Authoritative state for the later reporting owner and detached validation.
# Never use this as a locally received operator observation.
func weather_installation(target: String) -> Dictionary:
	return _weather_installations.get(target, {}).duplicate(true)

func has_weather_installations() -> bool:
	return not _weather_installations.is_empty()

# The station is the only normal clock/admission authority. Do not retain
# a callable to the parent in the child owner; no reference cycle.
func admit_weather_event(plan: Dictionary, now: int) -> bool:
	return regional_weather.admit(plan,now,_commit_event_observation)

# Debug commands operate on the actual owner and its normal observation
# path. A faster full traversal makes every installed source testable.
func trigger_weather_for_debug(now: int) -> bool:
	if regional_weather.has_plan():
		return false
	var plan := {"id":regional_weather.next_event_id(),"type":"STORM","start":now+120,
		"direction":1 if posmod(int(regional_weather.export_state().sequence),2)==0 else -1,
		"width":250000,"speed":2500,"intensity":500,"hold":{}}
	return admit_weather_event(plan,now)

func cancel_weather_for_debug(now: int) -> bool:
	var plan: Dictionary = regional_weather.exposure_reading().plan
	if plan.is_empty() or not regional_weather.cancel(now):
		return false
	# Bounded issue provenance records actual early retirement. Payloads,
	# delivery flags, pinned frames and local receipts are not modified.
	for entries in _weather_event_reports.values():
		for entry in entries:
			if entry.report.event==plan.id:
				entry["cancelled_at"]=now
	if _weather_attempt.get("event","")==plan.id and not _weather_attempt_issue.is_empty():
		_weather_attempt_issue["cancelled_at"]=now
	return true

func advance_regional_weather(now: int) -> void:
	if regional_weather.has_due(now):
		regional_weather.advance_to(now,_commit_event_observation)
	if regional_weather.generation_due(now):
		regional_weather.advance_generation(now,_commit_event_observation)

func _commit_event_observation(plan: Dictionary, admitted_at: int, source: String, x: int, meridian_x: int, stage: String, now: int) -> void:
	if not _weather_installations.has(source) or int(_weather_installations[source].installed_at) > now or not receiver_available(source):
		return
	var report := WeatherForecast.observe(plan,admitted_at,source,x,meridian_x,stage,now,true)
	if report.is_empty():
		return
	var entries: Array = _weather_event_reports.get(source,[])
	if not entries.is_empty() and int(entries[-1].report.issued_at) > now:
		return
	for entry in entries:
		if entry.report.id == report.id:
			return
	entries.append({"report":report,"plan":plan.duplicate(true),"admitted_at":admitted_at,"delivered":false,"cancelled_at":-1})
	while entries.size() > EVENT_REPORT_LIMIT:
		entries.pop_front()
	_weather_event_reports[source] = entries
	_refresh_event_pending(source)
	# A fresh observation supersedes any queued routine. An already
	# pinned routine transfer remains immutable and may complete.
	_weather_reports.erase(source)

# Private retained issue register, including delivered evidence.
# Issue provenance never leaves this owner.
func weather_event_outbox() -> Dictionary:
	var result := {}
	for source in _weather_event_reports:
		var reports: Array[Dictionary] = []
		for entry in _weather_event_reports[source]:
			reports.append(entry.report.duplicate(true))
		result[source] = reports
	return result

func _event_knowledge_relevant(source: String, now: int) -> bool:
	var entries: Array = _weather_event_reports.get(source,[])
	if entries.is_empty():
		return false
	var latest: Dictionary = entries[-1].report
	var until: int = latest.valid_until
	# A locally cleared upstream station may still forecast Meridian
	# exposure. Keep that evidence until validity and reported forecast
	# horizons have passed, not until hidden regional truth changes.
	for label in ["LOCAL ARRIVAL LATEST","LOCAL CLEARANCE LATEST","MERIDIAN ARRIVAL LATEST","MERIDIAN CLEARANCE LATEST"]:
		until = maxi(until,int(latest.fields.get(label,-1)))
	return now <= until

# Called once at each authorized station interval before transport. No
# observation is created on installation, restore, query or reconnection.
func advance_weather_reports(now: int) -> void:
	if _weather_next_due < 0 or now < _weather_next_due:
		return
	var sources := _weather_installations.keys()
	sources.sort()
	_weather_next_due = -1
	for source in sources:
		var installed: int = _weather_installations[source].installed_at
		if WeatherReport.is_due(installed,now):
			# Provisional actual remote operational prerequisite. Local route,
			# ACK knowledge and Meridian radio/power state are irrelevant.
			# Only actual operational cadence can issue a new all-clear.
			# Preserve event evidence through its latest relevant horizon.
			if receiver_available(source) and not regional_weather.is_exposed(source) and not _event_knowledge_relevant(source,now):
				_weather_reports[source] = WeatherReport.observation(source,now)
				_weather_event_reports.erase(source)
				_weather_event_pending.erase(source)
		var due := WeatherReport.next_deadline(installed,now)
		if _weather_next_due < 0 or due < _weather_next_due:
			_weather_next_due = due

# Simulation-internal outbox; never add this to known directory/UI readings.
func weather_outbox() -> Dictionary:
	return _weather_reports.duplicate(true)

func has_weather_reports() -> bool:
	return not _weather_reports.is_empty()

func _refresh_event_pending(source: String) -> void:
	_weather_event_pending.erase(source)
	for entry in _weather_event_reports.get(source,[]):
		if not entry.delivered:
			_weather_event_pending[source] = entry.report
			return

func has_weather_delivery() -> bool:
	return not _weather_reports.is_empty() or not _weather_event_pending.is_empty()

func weather_delivery_candidates() -> Dictionary:
	var result := _weather_reports.duplicate(true)
	for source in _weather_event_pending:
		result[source] = _weather_event_pending[source].duplicate(true)
	return result

func weather_attempt_payload() -> Dictionary:
	return _weather_attempt.duplicate(true)

func weather_attempt_active() -> bool:
	return not _weather_attempt.is_empty()

func weather_attempt_matches(source: String, id: String) -> bool:
	return _weather_attempt.get("source","") == source and _weather_attempt.get("id","") == id

func pin_weather_attempt(source: String, report: Dictionary) -> bool:
	if weather_attempt_active():
		return false
	if _weather_reports.get(source,{}) == report and not report.is_empty():
		_weather_attempt = report.duplicate(true)
		return true
	for entry in _weather_event_reports.get(source,[]):
		if not entry.delivered and entry.report == report:
			_weather_attempt = report.duplicate(true)
			_weather_attempt_issue = {"plan":entry.plan.duplicate(true),"admitted_at":entry.admitted_at,"cancelled_at":entry.cancelled_at}
			return true
	return false

func finish_weather_attempt(source: String, id: String, delivered: bool) -> bool:
	if not weather_attempt_matches(source,id):
		return false
	if delivered:
		if _weather_attempt_issue.is_empty():
			retire_weather_report(source,_weather_attempt)
		else:
			for entry in _weather_event_reports.get(source,[]):
				if entry.report == _weather_attempt:
					entry.delivered = true
					break
			_refresh_event_pending(source)
	_weather_attempt = {}
	_weather_attempt_issue = {}
	return true

# Acknowledging an older in-flight observation must not remove a newer one.
# Only the coordinator may retire a successfully delivered exact report.
func retire_weather_report(source: String, report: Dictionary) -> bool:
	if not _weather_reports.has(source) or _weather_reports[source] != report:
		return false
	_weather_reports.erase(source)
	return true

func _rebuild_weather_deadline(now: int) -> void:
	_weather_next_due = -1
	for installation in _weather_installations.values():
		var due := WeatherReport.next_deadline(installation.installed_at,now)
		if _weather_next_due < 0 or due < _weather_next_due:
			_weather_next_due = due

func accept_upload(destination: String, terminal: String, sequence: int, payload: PackedByteArray, now: int) -> void:
	_uploads[destination + "/" + terminal] = {"sequence": sequence, "received_at": now, "payload": payload.duplicate()}

func uploaded_record(destination: String, terminal: String) -> Dictionary:
	return _uploads.get(destination + "/" + terminal, {}).duplicate(true)

# Configuration receipt is an internal delivery boundary, not a local
# equipment command. The exchange engine must validate delivery first.
func receive_connection_request(request: Dictionary, now: int) -> Dictionary:
	return _configuration.receive_delivered(request, now)

func configured_edge_state(id: String) -> String:
	return _configuration.state(id)

# For detached cross-owner validation only; not operator telemetry.
func export_connection_configuration() -> Dictionary:
	return _configuration.export_records()

# Static topology and orbital definitions come from the scenario. Preserve
# remote conditions and accepted upload records even without local ACK.
func export_state() -> Dictionary:
	return {"nodes": _nodes.duplicate(true), "edges": _edges.duplicate(true),
		"relay_seconds": _relay_seconds, "uploads": _uploads.duplicate(true),
		"connection_configuration": _configuration.export_records(), "weather_installations": _weather_installations.duplicate(true),
		"weather_reports": _weather_reports.duplicate(true), "weather_attempt": _weather_attempt.duplicate(true),
		"regional_weather": regional_weather.export_state(), "weather_event_reports": _weather_event_reports.duplicate(true), "weather_attempt_issue":_weather_attempt_issue.duplicate(true)}

func restore_state(snapshot: Dictionary, scenario_seconds: int, playable_seconds: int) -> bool:
	if playable_seconds < 0 or scenario_seconds < playable_seconds or snapshot.size() != 11 or not snapshot.get("weather_attempt_issue") is Dictionary or not snapshot.get("weather_event_reports") is Dictionary or not snapshot.get("regional_weather") is Dictionary or not snapshot.get("weather_attempt") is Dictionary or not snapshot.get("weather_reports") is Dictionary or not snapshot.get("weather_installations") is Dictionary or not snapshot.get("connection_configuration") is Dictionary or not snapshot.get("nodes") is Dictionary or not snapshot.get("edges") is Dictionary or not snapshot.get("uploads") is Dictionary or not snapshot.get("relay_seconds") is int:
		return false
	if snapshot.relay_seconds < 0 or snapshot.relay_seconds > playable_seconds:
		return false
	var nodes: Dictionary = snapshot.nodes
	var edges: Dictionary = snapshot.edges
	var uploads: Dictionary = snapshot.uploads
	if nodes.size() != _definitions.size() or edges.size() != _edge_definitions.size():
		return false
	for id in _definitions:
		var node: Variant = nodes.get(id)
		if not node is Dictionary or node.size() != 6:
			return false
		for field in ["online", "beacon", "receiver", "forward"]:
			if not node.get(field) is bool:
				return false
		if node.forward != _definitions[id].forward or not node.get("dishes") is int or node.dishes < 0 or node.dishes > _definitions[id].dishes:
			return false
		if not node.get("loss") is float or not is_finite(node.loss) or node.loss < 0.0:
			return false
	for id in _edge_definitions:
		if not edges.get(id) is bool:
			return false
	for key in uploads:
		if not key is String or key.get_slice_count("/") != 2 or not nodes.has(key.get_slice("/", 0)) or key.get_slice("/", 1) not in ["SAT-01", "SAT-02", "SAT-LR"]:
			return false
		var record: Variant = uploads[key]
		if not record is Dictionary or record.size() != 3 or not record.get("sequence") is int or record.sequence < 1 or not record.get("received_at") is int or record.received_at < 0 or record.received_at > scenario_seconds:
			return false
		if not record.get("payload") is PackedByteArray or record.payload.is_empty():
			return false
	for id in snapshot.weather_installations:
		var installation: Variant = snapshot.weather_installations[id]
		if not _definitions.has(id) or _definitions[id].kind != WeatherPackage.TARGET_KIND or not installation is Dictionary or installation.size() != 2 or installation.get("package") != WeatherPackage.ID or not installation.get("installed_at") is int or installation.installed_at < scenario_seconds - playable_seconds or installation.installed_at > scenario_seconds:
			return false
	for source in snapshot.weather_reports:
		if not source is String or not snapshot.weather_installations.has(source) or not WeatherReport.valid_observation(snapshot.weather_reports[source],source,snapshot.weather_installations[source].installed_at,scenario_seconds):
			return false
	var attempt: Dictionary = snapshot.weather_attempt
	if attempt.is_empty() and not snapshot.weather_attempt_issue.is_empty():
		return false
	if not attempt.is_empty() and snapshot.weather_attempt_issue.is_empty():
		if not attempt.get("source") is String or not snapshot.weather_installations.has(attempt.source) or not WeatherReport.valid_observation(attempt,attempt.source,snapshot.weather_installations[attempt.source].installed_at,scenario_seconds):
			return false
		if snapshot.weather_reports.has(attempt.source):
			if attempt.issued_at > snapshot.weather_reports[attempt.source].issued_at:
				return false
		elif not snapshot.weather_event_reports.has(attempt.source):
			return false
	var configuration := RemoteConfiguration.new({"nodes": _definitions, "edges": _edge_definitions})
	if not configuration.restore_records(snapshot.connection_configuration, scenario_seconds):
		return false
	var weather_candidate := RegionalWeather.new(_weather_coordinates(),_weather_sources())
	if not weather_candidate.restore_state(snapshot.regional_weather,scenario_seconds,scenario_seconds-playable_seconds):
		return false
	if not _valid_event_register(snapshot,scenario_seconds,scenario_seconds-playable_seconds):
		return false
	regional_weather = weather_candidate
	_configuration = configuration
	_nodes = nodes.duplicate(true)
	_edges = edges.duplicate(true)
	_relay_seconds = snapshot.relay_seconds
	_uploads = uploads.duplicate(true)
	_weather_installations = snapshot.weather_installations.duplicate(true)
	_weather_reports = snapshot.weather_reports.duplicate(true)
	_weather_event_reports = snapshot.weather_event_reports.duplicate(true)
	_weather_event_pending.clear()
	for source in _weather_event_reports:
		_refresh_event_pending(source)
	_weather_attempt = attempt.duplicate(true)
	_weather_attempt_issue = snapshot.weather_attempt_issue.duplicate(true)
	_rebuild_weather_deadline(scenario_seconds)
	return true

# Exact bounded provenance validation after the actual plan retires. This
# is a detached load operation, never a tick or a transport regeneration.
func _valid_event_register(snapshot: Dictionary, now: int, scenario_start: int) -> bool:
	var coordinates := _weather_coordinates()
	var region: Dictionary = snapshot.regional_weather
	var plans := {}
	if not region.plan.is_empty():
		plans[region.plan.id] = {"plan":region.plan,"admitted_at":region.admitted_at,"cancelled_at":-1}
	for source in snapshot.weather_event_reports:
		if not source is String or not snapshot.weather_installations.has(source) or not coordinates.has(source) or snapshot.weather_reports.has(source):
			return false
		var entries: Variant = snapshot.weather_event_reports[source]
		if not entries is Array or entries.is_empty() or entries.size() > EVENT_REPORT_LIMIT:
			return false
		var previous_time := -1
		var previous_sequence := -1
		var previous_stage := -1
		for entry in entries:
			if not entry is Dictionary or entry.size() != 5 or not entry.get("cancelled_at") is int or not entry.get("delivered") is bool or not entry.get("report") is Dictionary or not entry.get("plan") is Dictionary or not entry.get("admitted_at") is int:
				return false
			var report: Dictionary = entry.report
			var plan: Dictionary = entry.plan
			if not WeatherTrajectory.valid_plan(plan) or not plan.id.begins_with("weather.event/"):
				return false
			var sequence: int = plan.id.get_slice("/",1).to_int()
			if sequence < 1 or sequence > int(region.sequence) or plan.id != "weather.event/%d" % sequence:
				return false
			var admitted: int = entry.admitted_at
			if admitted < scenario_start or admitted > now or admitted > int(plan.start):
				return false
			var cancelled: int = entry.cancelled_at
			var provenance := {"plan":plan,"admitted_at":admitted,"cancelled_at":cancelled}
			if plans.has(plan.id) and plans[plan.id] != provenance:
				return false
			plans[plan.id] = provenance
			if not _valid_issue_retirement(plan,admitted,cancelled,region,now):
				return false
			if not report.get("issued_at") is int or not report.get("stage") is String:
				return false
			var issued: int = report.issued_at
			var stage := WeatherForecast.STAGES.find(report.stage)
			if issued < int(snapshot.weather_installations[source].installed_at) or issued > now or (cancelled>=0 and issued>cancelled) or issued < previous_time or sequence < previous_sequence or (sequence == previous_sequence and stage <= previous_stage):
				return false
			var expected := WeatherForecast.observe(plan,admitted,source,coordinates[source],coordinates["MERIDIAN"],report.stage,issued,true)
			if expected.is_empty() or report != expected:
				return false
			previous_time = issued
			previous_sequence = sequence
			previous_stage = stage
		if snapshot.weather_attempt.get("source","") == source and int(snapshot.weather_attempt.get("issued_at",-1)) > previous_time:
			return false
	var issue: Dictionary = snapshot.weather_attempt_issue
	if issue.is_empty():
		return true
	var pin: Dictionary = snapshot.weather_attempt
	if issue.size()!=3 or not issue.get("cancelled_at") is int or not issue.get("plan") is Dictionary or not issue.get("admitted_at") is int or not WeatherForecast.valid_report(pin,now) or not snapshot.weather_installations.has(pin.source):
		return false
	var source: String = pin.source
	var plan: Dictionary = issue.plan
	var admitted: int = issue.admitted_at
	if not WeatherTrajectory.valid_plan(plan) or plan.id!=pin.event or WeatherForecast.event_number(pin.event)>int(region.sequence) or admitted<scenario_start or admitted>now or admitted>int(plan.start) or pin.issued_at<int(snapshot.weather_installations[source].installed_at):
		return false
	if plans.has(plan.id) and plans[plan.id]!=issue:
		return false
	if not _valid_issue_retirement(plan,admitted,issue.cancelled_at,region,now) or (issue.cancelled_at>=0 and pin.issued_at>issue.cancelled_at):
		return false
	if WeatherForecast.observe(plan,admitted,source,coordinates[source],coordinates["MERIDIAN"],pin.stage,pin.issued_at,true)!=pin:
		return false
	var retained: Array = snapshot.weather_event_reports.get(source,[])
	for entry in retained:
		if entry.report.id==pin.id:
			return not entry.delivered and entry.report==pin and entry.plan==plan and entry.admitted_at==admitted and entry.cancelled_at==issue.cancelled_at
	# Pin may have been evicted by newer observations or purged by a
	# legitimate subsequent routine. Never require the old payload in queue.
	if not retained.is_empty():
		return WeatherForecast.earlier(pin,retained[0].report)
	return snapshot.weather_reports.has(source) and int(snapshot.weather_reports[source].issued_at)>int(pin.issued_at)

func _valid_issue_retirement(plan: Dictionary, admitted: int, cancelled: int, region: Dictionary, now: int) -> bool:
	if cancelled == -1:
		return region.plan.get("id","")==plan.id or WeatherTrajectory.end_at(plan)<=now
	return cancelled>=admitted and cancelled<=now and cancelled<WeatherTrajectory.end_at(plan) and region.plan.get("id","")!=plan.id

func valid_received_event(report: Dictionary, now: int) -> bool:
	if not WeatherForecast.valid_report(report,now) or not _weather_installations.has(report.source) or int(_weather_installations[report.source].installed_at)>int(report.issued_at):
		return false
	if WeatherForecast.event_number(report.event)>int(regional_weather.export_state().sequence) or weather_attempt_matches(report.source,report.id):
		return false
	for entry in _weather_event_reports.get(report.source,[]):
		if entry.report.id==report.id:
			return entry.delivered and entry.report==report
	return true

# Validate retained delivered flags against local history. A delivered
# entry can be absent locally only when three strictly newer receipts
# have displaced it. The two owners never need unbounded receipt history.
func valid_event_delivery_history(local: Array[Dictionary]) -> bool:
	var by_source := {}
	for report in local:
		if not by_source.has(report.source):
			by_source[report.source]=[]
		by_source[report.source].append(report)
	for source in _weather_event_reports:
		for entry in _weather_event_reports[source]:
			if not entry.delivered:
				continue
			var matched := false
			var newer := 0
			for report in by_source.get(source,[]):
				if report==entry.report:
					matched=true
				elif WeatherForecast.earlier(entry.report,report):
					newer+=1
			if not matched and newer<EVENT_REPORT_LIMIT:
				return false
	return true
