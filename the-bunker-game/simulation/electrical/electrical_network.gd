extends RefCounted
## Two AC buses, one reversible rated tie. No waveform/transient simulation.
## Flow sign: positive A -> B, negative B -> A.
const Config = preload("res://simulation/electrical/electrical_config.gd")
const BUS_A := "A"
const BUS_B := "B"
const BUSES := [BUS_A, BUS_B]
var tie_closed := false
var tie_kw := 0.0
var tie_capacity_kw := Config.TIE_KW

func reset_flow() -> void:
	tie_kw = 0.0

func transfer_headroom(from_bus: String, to_bus: String) -> float:
	if from_bus not in BUSES or to_bus not in BUSES:
		return 0.0
	if from_bus == to_bus:
		return INF
	if not tie_closed:
		return 0.0
	var signed_flow := tie_kw if from_bus == BUS_A else -tie_kw
	return maxf(0.0, tie_capacity_kw - signed_flow)

func deliver(from_bus: String, to_bus: String, requested_kw: float) -> float:
	var delivered := minf(maxf(0.0, requested_kw), transfer_headroom(from_bus, to_bus))
	if from_bus != to_bus:
		tie_kw += delivered if from_bus == BUS_A else -delivered
	return delivered
