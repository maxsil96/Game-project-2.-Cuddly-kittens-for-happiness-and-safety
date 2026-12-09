extends RefCounted
## Detached material custody checks. Called by the existing station smoke.
const Inventory = preload("res://simulation/logistics/warehouse_inventory.gd")
const E := "ELECTRICAL"
const M := "MECHANICAL"
const H1 := "HND-01"
const H2 := "HND-02"

# Independent physical count, deliberately excluding all claims and external
# receipt reservations. A claimed but unpicked batch still lives at source.
static func _physical(owner: Inventory, category: String) -> int:
	var state := owner.export_state()
	var units: int = state.stored[category] + state.receiving[category] + state.dispatch[category]
	for job in state.handlers.values():
		if job.category == category and job.picked:
			units += int(job.units)
	return units

static func run(check: Callable) -> void:
	_check_emergency_claim(check)
	var owner := Inventory.new()
	for category in Inventory.CATEGORIES:
		check.call(_physical(owner, category) == 80 and owner.production_allowance(category) == 20
			and owner.available_stored(category) == 80, "Warehouse initial stock and allowance")
	var initial := owner.export_state()
	check.call(not owner.reserve_receipt(E, 21) and not owner.reserve_handler(H1, Inventory.INBOUND, E, 1)
		and not owner.reserve_release(E, 1) and owner.export_state() == initial, "Warehouse rejects invalid admissions atomically")
	check.call(owner.reserve_receipt(E, 20) and owner.production_allowance(E) == 0
		and _physical(owner, E) == 80, "Warehouse receipt commits capacity but not custody")
	check.call(not owner.reserve_receipt(M, 1) and owner.cancel_receipt()
		and owner.export_state() == initial, "Warehouse receiving serialization and cancellation")
	check.call(owner.reserve_receipt(E, 20) and owner.complete_receipt()
		and _physical(owner, E) == 100 and owner.production_allowance(E) == 0, "Warehouse receipt accepts physical custody once")
	check.call(not owner.complete_receipt() and owner.reserve_receipt(M, 20) and owner.complete_receipt(),
		"Warehouse independent material receipts fill mixed staging")
	check.call(not owner.reserve_receipt("ELECTRONIC", 1), "Warehouse shared receiving capacity")
	check.call(owner.reserve_handler(H1, Inventory.INBOUND, E, 15)
		and not owner.reserve_handler(H2, Inventory.INBOUND, E, 6)
		and owner.reserve_handler(H2, Inventory.INBOUND, E, 5), "Warehouse shared source reservations")
	check.call(owner.cancel_handler(H2) and owner.reserve_handler(H2, Inventory.INBOUND, M, 20),
		"Warehouse pre-pickup cancellation releases reservation")
	check.call(owner.pickup(H1) and owner.pickup(H2) and not owner.pickup(H1)
		and not owner.cancel_handler(H1) and _physical(owner, E) == 100
		and _physical(owner, M) == 100 and owner.production_allowance(E) == 0,
		"Warehouse two loaded handlers conserve physical custody and commitments")
	var snapshot := owner.export_state()
	var restored := Inventory.new()
	check.call(restored.restore_state(snapshot) and restored.export_state() == snapshot,
		"Warehouse restores simultaneous loaded batches")
	snapshot.handlers[H1].units = 99
	check.call(owner.export_state() == restored.export_state() and not restored.restore_state(snapshot)
		and owner.export_state() == restored.export_state(), "Warehouse detached and atomic malformed restore")
	check.call(not owner.reserve_receipt(E, 1) and owner.place(H1) and owner.place(H2)
		and not owner.place(H1), "Warehouse shelving consumes commitment exactly once")
	check.call(restored.place(H1) and restored.place(H2) and restored.export_state() == owner.export_state(),
		"Warehouse loaded restore continues identically")
	check.call(owner.available_stored(E) == 95 and owner.production_allowance(E) == 0
		and owner.available_stored(M) == 100, "Warehouse shelf versus unshelved output")
	check.call(owner.reserve_handler(H1, Inventory.OUTBOUND, E, 20)
		and owner.reserve_handler(H2, Inventory.OUTBOUND, M, 20)
		and owner.available_stored(E) == 75 and _physical(owner, E) == 100,
		"Warehouse outbound reservations do not remove physical stock")
	check.call(not owner.place(H1) and owner.pickup(H1) and owner.place(H1)
		and not owner.reserve_handler(H1, Inventory.OUTBOUND, E, 1),
		"Warehouse shared dispatch staging includes both pending and placed batches")
	check.call(owner.pickup(H2) and owner.place(H2) and owner.production_allowance(E) == 0
		and _physical(owner, E) == 100, "Warehouse dispatch staging retains rack charge")
	check.call(owner.reserve_release(E, 12) and not owner.reserve_release(M, 1)
		and owner.cancel_release() and owner.reserve_release(E, 12), "Warehouse release serialization and cancellation")
	var releasing := owner.export_state()
	check.call(restored.restore_state(releasing) and restored.complete_release()
		and owner.complete_release() and owner.export_state() == restored.export_state(),
		"Warehouse release restore equivalence")
	check.call(owner.production_allowance(E) == 12 and _physical(owner, E) == 88
		and not owner.complete_release(), "Warehouse accepted dispatch frees capacity once")
	var good := owner.export_state()
	var bad := good.duplicate(true)
	bad.receipt = {"category": E, "units": 13}
	check.call(not owner.restore_state(bad) and owner.export_state() == good,
		"Warehouse rejects inbound capacity overcommit")
	bad = good.duplicate(true)
	bad.handlers[H1] = {"direction": Inventory.INBOUND, "category": E, "units": 6, "picked": false}
	check.call(not owner.restore_state(bad) and owner.export_state() == good,
		"Warehouse rejects source overreservation")
	bad = good.duplicate(true)
	bad.release = {"category": E, "units": 9}
	check.call(not owner.restore_state(bad) and owner.export_state() == good,
		"Warehouse rejects release exceeding staged custody")
	bad = good.duplicate(true)
	bad.stored[E] = -1
	check.call(not owner.restore_state(bad) and owner.export_state() == good,
		"Warehouse rejects negative quantities")

	# Recipient-tagged release has no legacy implicit sink.
	check.call(owner.reserve_release(E, 4, 17), "Warehouse reserves an identified recipient batch")
	var tagged := owner.export_state()
	check.call(not owner.complete_release() and not owner.complete_release({"category": E, "units": 4, "recipient_serial": 16}) and owner.export_state() == tagged, "Warehouse rejects unacknowledged and stale tagged release")
	check.call(restored.restore_state(tagged) and restored.export_state() == tagged, "Warehouse tagged release restore")
	var expected := owner.handoff_job(false)
	check.call(owner.complete_release(expected) and restored.complete_release(expected) and not owner.complete_release(expected) and owner.export_state() == restored.export_state(), "Warehouse exact recipient acceptance removes stock once")
	check.call(owner.production_allowance(E) == 16 and _physical(owner, E) == 84, "Tagged release frees capacity only at acceptance")
	bad = tagged.duplicate(true)
	bad.release.recipient_serial = 0
	check.call(not restored.restore_state(bad), "Warehouse rejects invalid recipient identity")


static func _check_emergency_claim(check: Callable) -> void:
	var owner := Inventory.new()
	check.call(owner.reserve_handler(H1, Inventory.OUTBOUND, E, 20) and owner.reserve_emergency(E, 20, 1), "Emergency claim coexists with distinct ordinary stock commitment")
	var reserved := owner.export_state()
	check.call(owner.available_stored(E) == 40 and _physical(owner, E) == 80 and owner.production_allowance(E) == 20, "Emergency claim reserves without consuming stock or capacity")
	check.call(not owner.reserve_emergency(E, 1, 2) and not owner.complete_emergency({"category": E, "units": 20, "recipient_serial": 2}) and owner.export_state() == reserved, "Reject duplicate and unrelated emergency claim atomically")
	var restored := Inventory.new()
	check.call(restored.restore_state(reserved) and restored.export_state() == reserved, "Emergency rack reservation restores")
	var malformed := reserved.duplicate(true)
	malformed.stored[E] = 39
	check.call(not restored.restore_state(malformed) and restored.export_state() == reserved, "Reject competing source commitments exceeding physical stock")
	check.call(owner.complete_emergency(reserved.emergency) and restored.complete_emergency(reserved.emergency) and owner.export_state() == restored.export_state() and _physical(owner, E) == 60 and owner.production_allowance(E) == 40 and not owner.complete_emergency(reserved.emergency), "Emergency extraction withdraws exactly once while retaining ordinary commitment")
