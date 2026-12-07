extends RefCounted
## Isolated developer workload. Only real owner receipt, demand and release
## transactions; no synthetic job readings, stock edits or power bypass.
## Called at observed whole-second boundaries of the test session.
const Warehouse = preload("res://simulation/logistics/warehouse_system.gd")
const IDLE_SECONDS := 4
# Each adjacent pair restores its two categories to their initial stock.
# Unequal totals and multiple batches exercise staggered assignments,
# successive trips, empty/loaded movement and quiet parking windows.
const CYCLES := [
	["ELECTRICAL", 20, "MECHANICAL", 40],
	["MECHANICAL", 40, "ELECTRICAL", 20],
	["ELECTRONIC", 20, "STRUCTURAL", 40],
	["STRUCTURAL", 40, "ELECTRONIC", 20],
]
var cycle := 0
var completed_cycles := 0
var _receipt_remaining := 0
var _idle_until := -1

func start(owner: Warehouse) -> bool:
	return _begin_cycle(owner)

func _begin_cycle(owner: Warehouse) -> bool:
	var spec: Array = CYCLES[cycle]
	if not owner.request_outbound(str(spec[2]), int(spec[3])):
		return false
	_receipt_remaining = int(spec[1])
	_idle_until = -1
	return true

# Called once per publication boundary, not per rendered frame. If the
# station clock coalesces seconds, test inputs are issued at the next
# observed boundary; this fixture does not change ordinary time stepping.
func tick(owner: Warehouse, second: int) -> bool:
	var snapshot := owner.export_state()
	var inventory: Dictionary = snapshot.inventory
	if _idle_until >= 0:
		if second < _idle_until:
			return false
		cycle = (cycle + 1) % CYCLES.size()
		return _begin_cycle(owner)
	var changed := false
	var spec: Array = CYCLES[cycle]
	if _receipt_remaining > 0 and inventory.receipt.is_empty():
		var units := mini(_receipt_remaining, Warehouse.Inventory.HANDLER_CAPACITY)
		if owner.begin_receipt(str(spec[0]), units):
			_receipt_remaining -= units
			changed = true
	if inventory.release.is_empty():
		# Accept each staged batch through the real, timed release path.
		for category in Warehouse.Inventory.CATEGORIES:
			var units := int(inventory.dispatch[category])
			if units > 0 and owner.begin_release(category, units):
				changed = true
				break
	if not changed and _receipt_remaining == 0 and inventory.receipt.is_empty() and inventory.release.is_empty() and inventory.handlers.is_empty() and snapshot.timers.is_empty():
		for category in Warehouse.Inventory.CATEGORIES:
			if int(inventory.receiving[category]) != 0 or int(inventory.dispatch[category]) != 0 or int(snapshot.demand[category]) != 0:
				return false
		completed_cycles += 1
		_idle_until = second + IDLE_SECONDS
	return changed
