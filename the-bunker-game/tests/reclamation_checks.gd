extends RefCounted
## Controlled counterpart: no normal-game cargo, station composition or UI.
const Plant = preload("res://simulation/logistics/reclamation_system.gd")
const E := "ELECTRICAL"
const T := "ELECTRONIC"
const M := "MECHANICAL"
const P1 := "PRC-01"
const P2 := "PRC-02"

static func _counts(n: int) -> Dictionary:
	var result := {}
	for category in Plant.CATEGORIES:
		result[category] = n
	return result

static func _supply(owner: Plant, shed: Array = []) -> Dictionary:
	var result := {}
	for id in Plant.IDS:
		result[id] = 0.0 if id in shed else owner.requested_kw(id)
	return result

static func _tick(owner: Plant, stored: Dictionary, allowance: Dictionary, now: int, shed: Array = []) -> bool:
	return owner.reconcile(stored, allowance, _supply(owner, shed), now) and owner.advance_interval(_supply(owner, shed), now + 1)

static func _work(owner: Plant, id: String) -> Dictionary:
	return owner.export_state().machines[id].work

static func _seed_return(owner: Plant, category: String, units: int, now: int) -> bool:
	if owner.begin_return(category, units) != units:
		return false
	for i in range(5):
		if not owner.advance_interval(_supply(owner), now + i + 1):
			return false
	var job := owner.ready_handoff(Plant.IMP)
	return not job.is_empty() and owner.accept_handoff(Plant.IMP, job)

static func run(check: Callable) -> void:
	var owner := Plant.new()
	var stored := _counts(100)
	var allowance := _counts(0)
	var total := 0.0
	for id in Plant.IDS:
		total += owner.requested_kw(id)
	check.call(is_equal_approx(total, 7.0), "Reclamation installed-definition standby total")
	var initial := owner.export_state()
	check.call(not owner.set_enabled("UNKNOWN", false) and not owner.set_policy(0, M) and owner.begin_return(E, 0) == 0 and not owner.advance_interval({}, 1) and owner.export_state() == initial, "Reclamation invalid command/allocation leaves state unchanged")
	check.call(_seed_return(owner, E, 1, 0), "Reclamation timed return acceptance")
	for now in range(5, 10):
		check.call(_tick(owner, stored, allowance, now), "Reclamation credit-only interval")
	var state := owner.export_state()
	check.call(state.raw[E] == 0 and state.prepared[E] == 0 and state.credit[E] == 3, "Reclamation one raw unit retains fractional credit")
	check.call(_seed_return(owner, E, 7, 10), "Reclamation second return")
	for now in range(15, 20):
		_tick(owner, stored, allowance, now)
	state = owner.export_state()
	check.call(state.prepared[E] == 6 and state.credit[E] == 0 and state.raw[E] == 0, "Reclamation partitioned yield exact")
	stored[E] = 90
	allowance[E] = 10
	check.call(owner.set_policy(0, E) and owner.set_enabled(Plant.IMP, false), "Reclamation manual concentration and independent import isolation")
	check.call(_tick(owner, stored, allowance, 20), "Reclamation fast admission")
	check.call(_work(owner, P1).units == 5 and _work(owner, P2).units == 1 and owner.committed_output(E) == 6, "Reclamation concurrent lines reserve distinct prepared feed")
	var saved := owner.export_state()
	var restored := Plant.new()
	check.call(restored.restore_state(saved, 21) and restored.export_state() == saved, "Reclamation restores committed batches")
	var bad := saved.duplicate(true)
	bad.prepared[E] = 0
	check.call(not restored.restore_state(bad, 21) and restored.export_state() == saved, "Reclamation rejects overclaimed prepared feed atomically")
	for now in range(21, 40):
		check.call(_tick(owner, stored, allowance, now) and _tick(restored, stored, allowance, now), "Reclamation continuation interval")
	check.call(owner.export_state() == restored.export_state() and owner.export_state().finished[E] == 6, "Reclamation exact restored continuation and passive finished staging")
	check.call(owner.begin_export(), "Reclamation handoff admission")
	for now in range(40, 45):
		_tick(owner, stored, allowance, now)
	var handoff := owner.ready_handoff(Plant.EXP)
	check.call(handoff.get("units") == 6 and owner.committed_output(E) == 6, "Reclamation ready handoff retains source stock")
	check.call(owner.accept_handoff(Plant.EXP, handoff) and not owner.accept_handoff(Plant.EXP, handoff), "Reclamation acceptance exactly once")
	# Fixture destination accounts for the received material immediately.
	stored[E] = 96
	allowance[E] = 4
	for now in range(45, 140):
		_tick(owner, stored, allowance, now)
	check.call(_work(owner, P1).is_empty() and _work(owner, P2).is_empty(), "Reclamation no manufacture without IMP")
	check.call(owner.set_enabled(Plant.IMP, true), "Reclamation import recovery")
	_tick(owner, stored, allowance, 140)
	var strategic := _work(owner, P1)
	check.call(strategic.get("mode") == "STRATEGIC" and strategic.get("units") == 4 and owner.committed_output(E) == 4, "Reclamation expired delay and global allowance bound")
	var remaining: int = strategic.get("remaining", -1)
	_tick(owner, stored, allowance, 141, [Plant.IMP])
	check.call(_work(owner, P1).get("remaining") == remaining and owner.requested_kw(P1) == 12.0, "Reclamation strategic dependency shedding retains active demand and progress")
	check.call(owner.set_enabled(P1, false) and owner.set_enabled(P1, true), "Reclamation pending shutdown cancel")
	check.call(owner.fail_for_scenario(P1) and owner.fail_for_scenario(P1, true), "Reclamation combined latent failure")
	var now := 142
	for i in range(335):
		_tick(owner, stored, allowance, now + i)
	state = owner.export_state()
	check.call(not state.machines[P1].primary_fault and not state.machines[P1].tooling_fault and state.machines[P1].work.remaining == remaining, "Reclamation protected tooling-first recovery preserves batch")
	check.call(state.machines[P1].repair_at == now + 335, "Reclamation exact recovery duration")
	for i in range(remaining):
		_tick(owner, stored, allowance, now + 335 + i)
	check.call(owner.export_state().finished[E] == 4, "Reclamation resumes interrupted manufacture")
	check.call(owner.begin_export(), "Reclamation remaining handoff")
	now += 335 + remaining
	for i in range(5):
		_tick(owner, stored, allowance, now + i)
	handoff = owner.ready_handoff(Plant.EXP)
	check.call(owner.accept_handoff(Plant.EXP, handoff), "Reclamation final accepted handoff")
	stored[E] = 100
	allowance[E] = 0
	_tick(owner, stored, allowance, now + 5)
	state = owner.export_state()
	check.call(state.policy[0] == "AUTO" and state.deadline[E] == -1, "Reclamation actual full stock releases override and cycle")
	stored[E] = 99
	allowance[E] = 1
	_tick(owner, stored, allowance, now + 6)
	check.call(owner.export_state().policy[0] == "AUTO" and owner.export_state().deadline[E] == now + 126, "Reclamation later deficit starts fresh cycle without priority resurrection")

	var fairness := Plant.new()
	stored = _counts(80)
	allowance = _counts(20)
	check.call(fairness.set_enabled(P2, false), "Reclamation single-line fixture")
	for time in range(121):
		_tick(fairness, stored, allowance, time)
	check.call(_work(fairness, P1).get("category") == E, "Reclamation AUTO initial deterministic assignment")
	for time in range(121, 181):
		_tick(fairness, stored, allowance, time)
	check.call(_work(fairness, P1).get("category") == T, "Reclamation AUTO surviving line alternates")
	# Separate fixture exercises bounded staging and raw overflow, independent
	# of real station sources and warehouse recipients.
	var overflow := Plant.new()
	for i in range(20):
		check.call(_seed_return(overflow, M, 10, i * 5), "Reclamation raw hopper chunk")
	check.call(overflow.begin_return(M, 10) == 10, "Reclamation full hopper selects diversion")
	for time in range(100, 105):
		overflow.advance_interval(_supply(overflow), time + 1)
	var diverted := overflow.ready_handoff(Plant.IMP)
	check.call(diverted.get("mode") == "DIVERT" and overflow.accept_handoff(Plant.IMP, diverted) and overflow.export_state().raw[M] == 200 and overflow.export_state().credit[M] == 0, "Reclamation overflow does not create recovery credit")

	var replay := Plant.new()
	check.call(replay.begin_return(E, 1) == 1, "Reclamation first identical return")
	for i in range(5):
		replay.advance_interval(_supply(replay), i + 1)
	var old_handoff := replay.ready_handoff(Plant.IMP)
	check.call(replay.accept_handoff(Plant.IMP, old_handoff), "Reclamation first return accepted")
	check.call(replay.begin_return(E, 1) == 1, "Reclamation repeated identical return")
	for i in range(5):
		replay.advance_interval(_supply(replay), i + 6)
	var new_handoff := replay.ready_handoff(Plant.IMP)
	check.call(not replay.accept_handoff(Plant.IMP, old_handoff) and replay.accept_handoff(Plant.IMP, new_handoff)
		and replay.export_state().raw[E] == 2, "Reclamation stale acceptance cannot consume newer identical cargo")

	var blocked := Plant.new()
	stored = _counts(80)
	allowance = _counts(20)
	check.call(blocked.set_enabled(Plant.EXP, false) and blocked.set_policy(0, E), "Reclamation export isolated, manual priority")
	for time in range(121):
		_tick(blocked, stored, allowance, time)
	check.call(_work(blocked, P1).get("category") == E and _work(blocked, P2).get("category") == E, "Reclamation manual pair concentration")
	check.call(blocked.set_enabled(P1, false), "Reclamation pending shutdown during active production")
	var pending := blocked.export_state()
	check.call(pending.machines[P1].shutdown and pending.machines[P1].enabled, "Reclamation safe shutdown retains active job")
	for time in range(121, 180):
		_tick(blocked, stored, allowance, time)
	state = blocked.export_state()
	check.call(not state.machines[P1].enabled and state.finished[E] == 10 and not blocked.begin_export(), "Reclamation blocked export permits completed output and safe shutdown")
	for time in range(180, 240):
		_tick(blocked, stored, allowance, time)
	check.call(blocked.committed_output(E) == 10 and _work(blocked, P2).is_empty(), "Reclamation full staging blocks new work without deleting output")
	var saturated := blocked.export_state()
	var invalid := saturated.duplicate(true)
	invalid.finished[E] += 1
	check.call(not blocked.restore_state(invalid, 240) and blocked.export_state() == saturated, "Reclamation rejects aggregate staging overflow")
	check.call(blocked.set_enabled(Plant.EXP, true) and blocked.begin_export(), "Reclamation restored export can dispatch")
	for time in range(240, 245):
		_tick(blocked, stored, allowance, time)
	var release := blocked.ready_handoff(Plant.EXP)
	check.call(blocked.accept_handoff(Plant.EXP, release), "Reclamation releases actual staged capacity")
	# Fixture warehouse accepts the released batch and charges its capacity.
	var category: String = release.get("category", E)
	var units: int = release.get("units", 0)
	stored[category] += units
	allowance[category] -= units
	# Cover all outstanding Electrical allowance while leaving physical
	# stock deficient, so the latched override must serve Electronic.
	allowance[E] = blocked.committed_output(E)
	_tick(blocked, stored, allowance, 245)
	check.call(_work(blocked, P2).get("category") == T and blocked.export_state().policy[0] == E, "Reclamation blocked priority serves other category without clearing latch")
