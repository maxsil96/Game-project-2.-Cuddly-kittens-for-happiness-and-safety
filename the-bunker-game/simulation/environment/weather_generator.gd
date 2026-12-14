extends RefCounted
## Pure prototype event generation. No mutable PRNG, clock, physics or UI.
## One deterministic admission per completed plan. Time is scenario seconds.
const Trajectory = preload("res://simulation/environment/weather_trajectory.gd")
const FIRST_GAP_MIN := 300
const FIRST_GAP_MAX := 600
const GAP_MIN := 480
const GAP_MAX := 1080
const APPROACH_SECONDS := 180
const WIDTH_MIN := 180000
const WIDTH_MAX := 350000
const SPEED_MIN := 900
const SPEED_MAX := 1800
const INTENSITY_MIN := 250
const INTENSITY_MAX := 800
const HOLD_DISTANCE_MIN := 300000
const HOLD_DISTANCE_MAX := 750000
const HOLD_SECONDS_MIN := 120
const HOLD_SECONDS_MAX := 300
# Maximum generated end offset from admission (conservative integer bound).
const MAX_PLAN_SECONDS := 1980

# Independently salted bounded integer mixing. No global random calls and
# no dependence on installation state, route state or frame partition.
static func _sample(sequence: int, anchor: int, salt: int, low: int, high: int) -> int:
	var value := posmod(sequence*48271 + posmod(anchor,2147483647)*69621 + salt*104729 + 17239,2147483647)
	for i in range(3):
		value = posmod(value*48271 + salt*13007 + i*7919,2147483647)
	return low + posmod(value,high-low+1)

static func admission_at(sequence: int, anchor: int) -> int:
	if sequence < 0 or sequence >= Trajectory.MAX_TIME or anchor < 0:
		return -1
	var gap := _sample(sequence,anchor,1,FIRST_GAP_MIN,FIRST_GAP_MAX) if sequence==0 else _sample(sequence,anchor,1,GAP_MIN,GAP_MAX)
	var due := anchor+gap
	# Stop scheduling at the representable trajectory horizon, not every tick.
	return due if due <= Trajectory.MAX_TIME-MAX_PLAN_SECONDS else -1

static func plan_for(sequence: int, anchor: int) -> Dictionary:
	var due := admission_at(sequence,anchor)
	if due<0:
		return {}
	var next := sequence+1
	var mode := _sample(next,anchor,6,0,3)
	var hold := {}
	if mode>=2:
		hold={"distance":_sample(next,anchor,7,HOLD_DISTANCE_MIN,HOLD_DISTANCE_MAX),
			"seconds":_sample(next,anchor,8,HOLD_SECONDS_MIN,HOLD_SECONDS_MAX),
			"dissipate":mode==3}
	var plan := {"id":"weather.event/%d" % next,"type":"STORM","start":due+APPROACH_SECONDS,
		"direction":-1 if _sample(next,anchor,2,0,1)==0 else 1,
		"width":_sample(next,anchor,3,WIDTH_MIN,WIDTH_MAX),
		"speed":_sample(next,anchor,4,SPEED_MIN,SPEED_MAX),
		"intensity":_sample(next,anchor,5,INTENSITY_MIN,INTENSITY_MAX),"hold":hold}
	return plan if Trajectory.valid_plan(plan) else {}
