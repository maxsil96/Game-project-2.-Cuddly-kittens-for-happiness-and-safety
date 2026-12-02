extends RefCounted
## Timing-specific regression data only. Never instantiated by the game.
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

const NODES := {
	"ORB-01": {"kind": "ORBITAL", "position": Vector2(0.70, 0.13), "dishes": 0, "forward": true},
	"ORB-02": {"kind": "ORBITAL", "position": Vector2(0.90, 0.13), "dishes": 0, "forward": true},
}
const EDGES := {
	"S01": {"a": "ORB-01", "b": "WX-01", "rate": 16384, "latency": 1, "windows": [[230, 355], [3370, 3560]]},
	"S02": {"a": "ORB-02", "b": "RLY-03", "rate": 16384, "latency": 1, "windows": [[315, 505], [4170, 4370]]},
}

# Retain the former small ground graph only for deterministic legacy
# timing/contention tests. New acquisition tests use the current scenario
# ground graph with these same independent orbital windows.
var legacy_topology: bool

func _init(use_legacy_topology: bool = true) -> void:
	legacy_topology = use_legacy_topology

static func legacy_ground(directory: Dictionary) -> Dictionary:
	var result := directory.duplicate(true)
	result.nodes.erase("RLY-04")
	result.edges.erase("T04")
	result.edges.erase("T05")
	result.edges["T01"] = {"a": "RLY-01", "b": "RLY-02", "rate": 80, "latency": 1, "windows": []}
	return result

func initial_disabled_edges() -> Array[String]:
	var disabled: Array[String] = []
	if legacy_topology:
		disabled.append("T01")
	return disabled

func targets() -> Array[String]:
	var result: Array[String] = []
	result.assign(TARGETS)
	return result

func augment_directory(directory: Dictionary) -> Dictionary:
	var result := legacy_ground(directory) if legacy_topology else directory.duplicate(true)
	result.nodes.merge(NODES.duplicate(true))
	result.edges.merge(EDGES.duplicate(true))
	for id in EDGES:
		result.edges[id]["period"] = PERIOD
	return result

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

