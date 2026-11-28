extends Node
## Owns session lifetime and advances simulation independently of the UI.
signal readings_changed
const StationState = preload("res://simulation/station_state.gd")

var state := StationState.new()

func _physics_process(delta: float) -> void:
	advance(delta)

func advance(delta: float) -> void:
	var previous := state.elapsed_seconds()
	state.advance(delta)
	if state.elapsed_seconds() != previous:
		readings_changed.emit()
