extends RefCounted
## Station-owned external conditions. Explicit scenario inputs, not forecasts.
var _temperature_c := -12.0
var _freezing_precipitation := 0.5

func set_conditions(temperature_c: float, freezing_precipitation: float) -> bool:
	if not is_finite(temperature_c) or not is_finite(freezing_precipitation):
		return false
	if freezing_precipitation < 0.0 or freezing_precipitation > 1.0:
		return false
	_temperature_c = temperature_c
	_freezing_precipitation = freezing_precipitation
	return true

func conditions() -> Dictionary:
	return {"temperature_c": _temperature_c, "freezing_precipitation": _freezing_precipitation}

# The environment owns its scenario inputs; restore is all-or-nothing.
func export_state() -> Dictionary:
	return conditions()

func restore_state(snapshot: Dictionary) -> bool:
	if snapshot.size() != 2 or not snapshot.get("temperature_c") is float or not snapshot.get("freezing_precipitation") is float:
		return false
	return set_conditions(snapshot.temperature_c, snapshot.freezing_precipitation)
