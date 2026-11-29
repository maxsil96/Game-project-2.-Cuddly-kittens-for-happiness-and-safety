extends RefCounted
## Provisional development ratings, separate from mutable equipment state.
const STEP_SECONDS := 1.0
const GEO_KW := 60.0
const DIESEL_KW := 150.0
const PV_KW := 0.8
const BATTERY_KWH := 100.0
const BATTERY_CHARGE_KW := 25.0
const BATTERY_DISCHARGE_KW := 100.0
const BATTERY_EFFICIENCY := 0.95
const TIE_KW := 150.0
const FUEL_CAPACITY_L := 2000.0
const DIESEL_IDLE_L_PER_H := 3.0
const DIESEL_L_PER_KWH := 0.25
const INITIAL_PRIMARY_KWH := 87.0
const INITIAL_BACKUP_KWH := 100.0
const FEEDER_KW := 250.0
const INITIAL_RESIDUAL_KW := 100.0
# Explicit scenario irradiance fraction; not a weather or daylight simulation.
const INITIAL_SOLAR_FACTOR := 0.2

# Operator-configurable default dispatch; charging is independent.
const DEFAULT_SOURCE_ORDER := ["geothermal", "BAT-A", "BAT-B", "diesel"]

# Short-duration station buffer, independent of normal dispatch.
const AUX_KWH := 3.0
const AUX_OUTPUT_KW := 150.0
const AUX_CHARGE_KW := 10.0
const AUX_EFFICIENCY := 0.95
const AUX_AUTO_SECONDS := 30
const AUX_MAX_AUTO_SECONDS := 120

# Provisional local energy stores and startup loads. Replace the startup
# sequences with equipment-specific behavior when detailed machinery exists.
const LOCAL_AUX_SPECS := [
	{"id": "AUX-CTRL", "capacity_kwh": 1.0, "max_output_kw": 0.25, "max_charge_kw": 0.25, "route": "PROTECTED"},
	{"id": "AUX-DG", "capacity_kwh": 0.5, "max_output_kw": 10.0, "max_charge_kw": 1.0, "route": "AUTO-B"},
	{"id": "AUX-GEO", "capacity_kwh": 2.0, "max_output_kw": 15.0, "max_charge_kw": 2.0, "route": "AUTO-A"}]
const LOCAL_AUX_ROUTES := ["AUTO-A", "AUTO-B", "REC-A", "REC-B", "PV", "AUX-01", "OFF"]
const CTRL_ROUTE := "PROTECTED"
const CTRL_LOAD_KW := 0.1
const GEO_START_KW := 8.0
const GEO_START_SECONDS := 30
const DIESEL_START_KW := 10.0
const DIESEL_START_SECONDS := 5
