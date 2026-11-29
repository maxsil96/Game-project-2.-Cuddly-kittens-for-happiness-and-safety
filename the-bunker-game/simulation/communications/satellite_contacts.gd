extends RefCounted
## Station-local predicted pass ephemerides. Fictional schedule, not orbital physics.
const PERIOD := 7200
const TARGETS := ["ORB-01", "ORB-02"]
const PASSES := {
	"ORB-01": [
		{"start": 180, "duration": 180, "az_start": 40.0, "az_end": 210.0, "peak": 65.0},
		{"start": 3300, "duration": 200, "az_start": 300.0, "az_end": 120.0, "peak": 48.0}],
	"ORB-02": [
		{"start": 270, "duration": 200, "az_start": 280.0, "az_end": 100.0, "peak": 72.0},
		{"start": 4100, "duration": 200, "az_start": 60.0, "az_end": 240.0, "peak": 54.0}],
}
var _beacons := {"ORB-01": true, "ORB-02": true}
var _receivers := {"ORB-01": true, "ORB-02": true}
var _uplink_loss := {"ORB-01": 0.0, "ORB-02": 0.0}
var _uploads: Dictionary = {}

# Scenario input: a predicted contact is not evidence of an emitting endpoint.
func set_beacon(id: String, enabled: bool) -> bool:
	if not _beacons.has(id):
		return false
	_beacons[id] = enabled
	return true

func beacon_available(id: String) -> bool:
	return _beacons.get(id, false)

func prediction(id: String, now: int) -> Dictionary:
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
	for id in TARGETS:
		result.append(prediction(id, now))
	return result

# Remote receive capability and asymmetric propagation are scenario conditions.
func set_receiver(id: String, enabled: bool, loss_db: float = 0.0) -> bool:
	if not _receivers.has(id) or not is_finite(loss_db) or loss_db < 0.0:
		return false
	_receivers[id] = enabled
	_uplink_loss[id] = loss_db
	return true

func receiver_available(id: String) -> bool:
	return _receivers.get(id, false)

func uplink_snr(id: String, downlink_snr: float) -> float:
	return downlink_snr - 3.0 - float(_uplink_loss.get(id, 0.0))

# Build an actual 24-hour ephemeris table at one-second resolution during
# contact windows. Skip gaps rather than sample the whole day.
func ephemeris_archive(source: String, now: int) -> Dictionary:
	var lines := PackedStringArray(["source,scenario_s,target,az_deg,el_deg"])
	var rows := 0
	for id in TARGETS:
		var time := now
		var limit := now + 86400
		while time < limit:
			var pass_info := prediction(id, time)
			if not pass_info.visible:
				time = pass_info.start
				continue
			lines.append("%s,%d,%s,%.2f,%.2f" % [source, time, id, pass_info.azimuth_deg, pass_info.elevation_deg])
			rows += 1
			time += 1
	return {"payload": ("\n".join(lines) + "\n").to_utf8_buffer(), "rows": rows}

# The actual received upload is stored at the remote endpoint before its
# acknowledgment reaches Meridian. This is a last-record store, not a queue.
func accept_upload(destination: String, terminal: String, sequence: int, payload: PackedByteArray, now: int) -> void:
	_uploads[destination + "/" + terminal] = {"sequence": sequence, "received_at": now, "payload": payload.duplicate()}

func uploaded_record(destination: String, terminal: String) -> Dictionary:
	return _uploads.get(destination + "/" + terminal, {}).duplicate(true)
