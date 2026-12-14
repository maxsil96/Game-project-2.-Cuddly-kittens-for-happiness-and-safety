extends RefCounted
## Compact immutable routine observation. No event, local environment or route
## truth enters this definition. Pure integer sample anchors make retry/restore
## independent of call order and rendering.
const INTERVAL := 180
const INITIAL_DELAY := 5
const VALID_SECONDS := 360
const BYTES := 256
const PREFIX := "weather.routine/"

static func _source_seed(source: String) -> int:
	var seed := 0
	for i in range(source.length()):
		seed = posmod(seed * 31 + source.unicode_at(i), 10007)
	return seed

# Interpolate a slow triangle wave between deterministic integer samples.
# Units are tenths; neighboring reports share the same underlying trend.
static func _trend(issued: int, seed: int, period: int, amplitude: int) -> int:
	var phase := posmod(issued + seed, period)
	var half := period >> 1
	var triangle := phase if phase <= half else period - phase
	return roundi(float(2 * amplitude * triangle) / float(half)) - amplitude

static func report_id(source: String, issued: int) -> String:
	return "%s%s/%d" % [PREFIX,source,issued]

static func observation(source: String, issued: int) -> Dictionary:
	var seed := _source_seed(source)
	var temperature := -220 - posmod(seed, 81) + _trend(issued,seed,3600,15)
	var pressure := 9800 + posmod(seed, 261) + _trend(issued,seed * 3,5400,45)
	var wind := 45 + posmod(seed, 81) + _trend(issued,seed * 5,2400,20)
	var direction := posmod(seed + _trend(issued,seed * 7,3600,25),360)
	return {"id":report_id(source,issued),"source":source,"issued_at":issued,
		"size":BYTES,"valid_until":issued + VALID_SECONDS,
		"fields":{"TEMPERATURE C":float(temperature)/10.0,
			"PRESSURE hPa":float(pressure)/10.0,
			"WIND m/s":float(wind)/10.0,"WIND FROM DEG":direction,
			"FORECAST":"NO EVENTS FORECAST BY THIS STATION"}}

static func valid_observation(value: Variant, source: String, installed_at: int, now: int) -> bool:
	if not value is Dictionary or not value.get("issued_at") is int:
		return false
	var issued: int = value.issued_at
	if issued > now or not is_due(installed_at,issued):
		return false
	return value == observation(source,issued)

# One initial opportunity, then the original installation-anchored cadence.
# Existing saved regular observations remain valid; no new persisted timer.
static func is_due(installed_at: int, now: int) -> bool:
	var elapsed := now-installed_at
	return elapsed == INITIAL_DELAY or (elapsed >= INTERVAL and posmod(elapsed,INTERVAL) == 0)

static func next_deadline(installed_at: int, now: int) -> int:
	if now < installed_at+INITIAL_DELAY:
		return installed_at+INITIAL_DELAY
	return now + INTERVAL - posmod(now - installed_at,INTERVAL)

# Strict identity parser; this does not assert an observation was issued.
static func issued_from_id(source: String, id: String) -> int:
	var prefix := PREFIX + source + "/"
	if source.is_empty() or not id.begins_with(prefix):
		return -1
	var suffix := id.substr(prefix.length())
	if not suffix.is_valid_int():
		return -1
	var issued := suffix.to_int()
	return issued if issued >= 0 and report_id(source,issued) == id else -1

static func archive_content(report: Dictionary) -> Dictionary:
	return {"title":report.source+" / ROUTINE WEATHER","category":"ENVIRONMENTAL",
		"size":BYTES,"fields":report.fields.duplicate(true)}

static func valid_receipt(receipt: Dictionary, now: int) -> bool:
	if not receipt.get("source") is String or not receipt.get("issued_at") is int or receipt.issued_at < 0 or not receipt.get("received_at") is int or receipt.received_at < receipt.issued_at or receipt.received_at != now:
		return false
	var expected := observation(receipt.source,receipt.issued_at)
	expected["received_at"] = now
	return receipt == expected
