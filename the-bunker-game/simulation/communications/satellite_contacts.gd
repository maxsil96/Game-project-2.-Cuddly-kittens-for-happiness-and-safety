extends RefCounted
## Station-known pass predictions, actual RF geometry and public ephemeris service.
## Scripted schedule constants are retained for explicit regression fixtures.
const PERIOD := 7200
const TARGETS := ["ORB-01", "ORB-02"]
const PASSES := {
	"ORB-01": [
		{"start": 15, "duration": 345, "az_start": 40.0, "az_end": 210.0, "peak": 65.0},
		{"start": 3300, "duration": 200, "az_start": 300.0, "az_end": 120.0, "peak": 48.0}],
	"ORB-02": [
		{"start": 270, "duration": 200, "az_start": 280.0, "az_end": 100.0, "peak": 72.0},
		{"start": 4100, "duration": 200, "az_start": 60.0, "az_end": 240.0, "peak": 54.0}],
}
const Infrastructure = preload("res://simulation/communications/external_infrastructure.gd")
var world: Infrastructure
const Catalogue = preload("res://simulation/communications/orbital_catalogue.gd")
var _known: Catalogue
var _published: Catalogue
var _targets: Array[String] = []

func _init(infrastructure: Infrastructure = null, known: Catalogue = null) -> void:
	world = infrastructure if infrastructure != null else Infrastructure.new()
	_known = known
	if _known == null:
		_targets.assign(TARGETS)
	else:
		# Initial independently provisioned remote public ephemeris service.
		_published = Catalogue.new()
		_update_targets()

func _update_targets() -> void:
	_targets.clear()
	for id in _known.ids():
		_targets.append(_known.protocol_id(id))

# Station-owned membership transaction only; published service is independent.
func replace_known_catalogue(candidate: Catalogue) -> void:
	_known = candidate
	_track_cache.clear()
	_update_targets()

func targets() -> Array[String]:
	return _targets.duplicate()

func _orbital_prediction(catalogue: Catalogue, id: String, now: int) -> Dictionary:
	if catalogue == null:
		return {}
	var object_id := catalogue.object_id(id)
	var contact := catalogue.prediction(object_id, now)
	if contact.is_empty() or not contact.has_contact or contact.continuous:
		# This first live constellation consists exclusively of intermittent LEOs.
		# No unsupported long-range or no-window target is exposed to the terminal.
		return {}
	var marker: Dictionary = contact.marker
	return {"id": id, "orbital_id": object_id, "designation": contact.designation,
		"start": contact.start, "end": contact.end, "visible": contact.visible,
		"azimuth_deg": marker.azimuth_deg, "azimuth_valid": marker.azimuth_valid,
		"elevation_deg": marker.elevation_deg, "range_km": marker.range_km,
		"seconds_to_start": contact.seconds_to_start, "seconds_remaining": contact.seconds_remaining}

func actual_prediction(id: String, now: int) -> Dictionary:
	if _known == null:
		return prediction(id, now)
	# Actual current direction, never a future marker. Not returned to the UI.
	var catalogue := world.orbital_catalogue
	# At integer-second boundaries actual geometry is evaluated directly.
	return catalogue.pointing_at(catalogue.object_id(id), now)

# Scenario input: a predicted contact is not evidence of an emitting endpoint.
func set_beacon(id: String, enabled: bool) -> bool:
	return id in _targets and world.set_beacon(id, enabled)

func beacon_available(id: String) -> bool:
	return id in _targets and world.beacon_available(id)

func prediction(id: String, now: int) -> Dictionary:
	if _known != null:
		return _orbital_prediction(_known, id, now) if id in _targets else {}
	if not PASSES.has(id):
		return {}
	var cycle_start := now - posmod(now, PERIOD)
	var chosen: Dictionary = {}
	var start := 0
	for offset in range(2):
		for entry in PASSES[id]:
			var candidate: int = cycle_start + offset * PERIOD + int(entry.start)
			if now < candidate + int(entry.duration):
				chosen = entry
				start = candidate
				break
		if not chosen.is_empty():
			break
	var end: int = start + int(chosen.duration)
	var visible := now >= start and now < end
	var phase := clampf(float(now - start) / float(chosen.duration), 0.0, 1.0)
	var azimuth := fposmod(lerpf(chosen.az_start, chosen.az_end, phase), 360.0)
	var elevation := 10.0 + (float(chosen.peak) - 10.0) * sin(PI * phase)
	return {"id": id, "start": start, "end": end, "visible": visible,
		"azimuth_deg": azimuth, "elevation_deg": elevation,
		"seconds_to_start": maxi(0, start - now), "seconds_remaining": end - now if visible else 0}

func predictions(now: int) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for id in _targets:
		result.append(prediction(id, now))
	return result

# Remote receive capability and asymmetric propagation are scenario conditions.
func set_receiver(id: String, enabled: bool, loss_db: float = 0.0) -> bool:
	return id in _targets and world.set_receiver(id, enabled, loss_db)

func receiver_available(id: String) -> bool:
	return id in _targets and world.receiver_available(id)

func uplink_snr(id: String, downlink_snr: float) -> float:
	return downlink_snr - 3.0 - world.uplink_loss(id)

# Build an actual 24-hour ephemeris table at one-second resolution during
# contact windows. Skip gaps rather than sample the whole day.
func ephemeris_archive(source: String, now: int) -> Dictionary:
	var lines := PackedStringArray(["source,scenario_s,target,az_deg,el_deg"])
	var rows := 0
	var archive_ids: Array[String] = _targets.duplicate()
	if _published != null:
		archive_ids.clear()
		for object_id in _published.ids():
			archive_ids.append(_published.protocol_id(object_id))
	for id in archive_ids:
		var time := now
		var limit := now + 86400
		var object_id := _published.object_id(id) if _published != null else ""
		while time < limit:
			var pass_info := prediction(id, time) if _published == null else _orbital_prediction(_published, id, time)
			if pass_info.is_empty():
				break
			if not pass_info.visible:
				time = int(pass_info.start)
				continue
			# One window search per pass, not per sample. Keep the 1 s CSV contract.
			var end := mini(limit, int(pass_info.end))
			while time < end:
				var point := prediction(id, time) if _published == null else _published.pointing_at(object_id, time)
				lines.append("%s,%d,%s,%.2f,%.2f" % [source, time, id, point.azimuth_deg, point.elevation_deg])
				rows += 1
				time += 1
	return {"payload": ("\n".join(lines) + "\n").to_utf8_buffer(), "rows": rows}

# The actual received upload is stored at the remote endpoint before its
# acknowledgment reaches Meridian. This is a last-record store, not a queue.
func accept_upload(destination: String, terminal: String, sequence: int, payload: PackedByteArray, now: int) -> void:
	world.accept_upload(destination, terminal, sequence, payload, now)

func uploaded_record(destination: String, terminal: String) -> Dictionary:
	return world.uploaded_record(destination, terminal)

# Presentation receives only the known record, not actual world definitions.
func catalogue_record(id: String, now: int) -> Dictionary:
	if _known == null:
		return {}
	var object_id := _known.object_id(id)
	var definition := _known.definition(object_id)
	if definition.is_empty():
		return {}
	var geometry = preload("res://simulation/communications/orbital_geometry.gd")
	var axis: float = geometry.semi_major_axis(int(definition.rev))
	var sites: Array[String] = []
	for site in _known.remote_sites():
		if object_id in _known.remote_ids(site):
			sites.append(site)
	return {"id": id, "designation": definition.designation, "class": "LEO",
		"altitude_km": axis - geometry.EARTH_RADIUS_KM,
		"period_seconds": float(geometry.CYCLE_SECONDS) / int(definition.rev),
		"inclination": definition.inclination, "eccentricity": definition.eccentricity,
		"raan": definition.raan, "periapsis": definition.periapsis, "phase": definition.phase,
		"sites": sites, "windows": _known.local_forecast(object_id, now, 43200)}

var _track_cache: Dictionary = {}

func pass_track(id: String, now: int) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if _known == null:
		return result
	var prediction := prediction(id, now)
	if prediction.is_empty():
		return result
	var key := [id, prediction.start, prediction.end]
	if _track_cache.get("key", []) == key:
		result.assign(_track_cache.points.duplicate(true))
		return result
	var start: int = prediction.start
	var end: int = prediction.end
	var step := maxi(5, ceili(float(end - start) / 96.0))
	for t in range(start, end, step):
		var point := _known.pointing_at(prediction.orbital_id, t)
		result.append({"azimuth_deg": point.azimuth_deg, "elevation_deg": point.elevation_deg})
	var last := _known.pointing_at(prediction.orbital_id, end - 1)
	result.append({"azimuth_deg": last.azimuth_deg, "elevation_deg": last.elevation_deg})
	_track_cache = {"key": key, "points": result.duplicate(true)}
	return result
