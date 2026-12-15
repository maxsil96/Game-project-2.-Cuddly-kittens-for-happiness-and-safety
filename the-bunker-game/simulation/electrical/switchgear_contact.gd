extends RefCounted
## Electrical-owned position command and bounded weld occurrence state.
## The host owns the actual conductive position (network or equipment record).
## This helper never solves power, acquires evidence, or authorizes servicing.
const SERIAL_LIMIT := 2147483647

var commanded_closed: bool
var welded := false
var serial := 0

func _init(initial_closed: bool = false) -> void:
	commanded_closed = initial_closed

# An accepted command can leave actual position unchanged.
func command(closed: bool, actual_closed: bool) -> bool:
	commanded_closed = closed
	return actual_closed if welded else closed

func mismatch(actual_closed: bool) -> bool:
	return commanded_closed != actual_closed

func can_weld(actual_closed: bool) -> bool:
	return actual_closed and not welded and serial < SERIAL_LIMIT

func weld(actual_closed: bool) -> bool:
	if not can_weld(actual_closed):
		return false
	serial += 1
	welded = true
	return true

# Zero denotes no active occurrence. Serials are local to the stable target;
# a later occurrence must not reuse an earlier authorization's identity.
func occurrence() -> int:
	return serial if welded else 0

func clear_weld(expected_occurrence: int) -> bool:
	if not welded or expected_occurrence <= 0 or expected_occurrence != serial:
		return false
	welded = false
	return true

func export_state() -> Dictionary:
	return {"commanded_closed": commanded_closed, "welded": welded, "serial": serial}

# Validate before touching state; actual connectivity belongs to the host.
func restore_state(data: Variant, actual_closed: bool) -> bool:
	if not data is Dictionary or data.size() != 3 or not data.get("commanded_closed") is bool or not data.get("welded") is bool or not data.get("serial") is int:
		return false
	if data.serial < 0 or data.serial > SERIAL_LIMIT or (data.welded and (data.serial == 0 or not actual_closed)):
		return false
	if not data.welded and data.commanded_closed != actual_closed:
		return false
	commanded_closed = data.commanded_closed
	welded = data.welded
	serial = data.serial
	return true
