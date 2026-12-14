extends RefCounted
## Isolated trajectory checks, invoked by the normal station smoke suite.
const Trajectory = preload("res://simulation/environment/weather_trajectory.gd")
const SPAN := Trajectory.REGION_SPAN

static func _plan(direction: int = 1, width: int = 200000, speed: int = 100000, hold: Dictionary = {}) -> Dictionary:
	return {"id":"fixture.storm.01","type":"STORM","start":100,"direction":direction,
		"width":width,"speed":speed,"intensity":500,"hold":hold.duplicate(true)}

# Independent test oracle: sample a continuous strip only at integer times.
# The production model never performs this scan. Use small bounded fixtures
# with short lifetimes, and continuous real-valued travel/hold anchors.
static func _sample(plan: Dictionary, x: int, now: int) -> bool:
	var elapsed := float(now - int(plan.start))
	if elapsed < 0.0:
		return false
	var speed := float(plan.speed)
	var distance := elapsed * speed
	var hold: Dictionary = plan.hold
	if not hold.is_empty():
		var entry := float(hold.distance) / speed
		var exit := entry + float(hold.seconds)
		if elapsed >= exit:
			if hold.dissipate:
				return false
			distance = float(hold.distance) + (elapsed - exit) * speed
		elif elapsed >= entry:
			distance = float(hold.distance)
	# Floating oracle uses a small tolerance at exact crossings.
	var target := float(x if plan.direction == 1 else SPAN-x)
	return distance + 0.000001 >= target and distance < target + float(plan.width) - 0.000001

static func run(check: Callable) -> void:
	var moving := _plan()
	check.call(Trajectory.valid_plan(moving) and Trajectory.end_at(moving)==112,"Weather traversal plan and exact final clearance")
	check.call(Trajectory.exposure(moving,0)=={"arrival":100,"clearance":102},"Leading map endpoint entered immediately")
	check.call(Trajectory.exposure(moving,300000)=={"arrival":103,"clearance":105},"Continuous strip traversal interior")
	check.call(Trajectory.exposure(moving,SPAN)=={"arrival":110,"clearance":112},"Trailing map endpoint clears after full width")
	check.call(Trajectory.bounds_at(moving,99).is_empty() and Trajectory.bounds_at(moving,112).is_empty(),"No strip before activation or at final clearance")
	check.call(Trajectory.bounds_at(moving,103)=={"leading":300000,"trailing":100000},"Exact moving geometry at station boundary")

	var hold := _plan(1,200000,100000,{"distance":400000,"seconds":5,"dissipate":false})
	check.call(Trajectory.end_at(hold)==117 and Trajectory.bounds_at(hold,104)==Trajectory.bounds_at(hold,108),"Hold retains both boundaries and extends lifetime")
	check.call(Trajectory.exposure(hold,200000)=={"arrival":102,"clearance":104},"Node on trailing boundary at hold start already cleared")
	check.call(Trajectory.exposure(hold,300000)=={"arrival":103,"clearance":110},"Node inside stationary strip retains exposure")
	check.call(Trajectory.exposure(hold,400000)=={"arrival":104,"clearance":111},"Node on held leading boundary is exposed")
	check.call(Trajectory.exposure(hold,500000)=={"arrival":110,"clearance":112},"Onward travel delays unvisited downstream node")
	check.call(Trajectory.bounds_at(hold,110)=={"leading":500000,"trailing":300000},"Motion resumes after hold")
	var dissolve := hold.duplicate(true)
	dissolve.hold.dissipate = true
	check.call(Trajectory.end_at(dissolve)==109 and Trajectory.bounds_at(dissolve,109).is_empty(),"Dissipation ends event at prescribed boundary")
	check.call(Trajectory.exposure(dissolve,300000)=={"arrival":103,"clearance":109} and Trajectory.exposure(dissolve,400000)=={"arrival":104,"clearance":109},"Dissipation clears all currently affected sources together")
	check.call(Trajectory.exposure(dissolve,500000).is_empty() and Trajectory.exposure(dissolve,SPAN).is_empty(),"Unvisited downstream nodes have no exposure")

	var coordinates := {"WX-B":400000,"WX-A":300000,"MERIDIAN":200000,"WX-C":500000,"WX-D":400000}
	var schedule := Trajectory.exposure_schedule(dissolve,coordinates)
	var expected: Array[Dictionary] = [
		{"event":dissolve.id,"source":"MERIDIAN","kind":"ARRIVAL","time":102},
		{"event":dissolve.id,"source":"WX-A","kind":"ARRIVAL","time":103},
		{"event":dissolve.id,"source":"MERIDIAN","kind":"CLEARANCE","time":104},
		{"event":dissolve.id,"source":"WX-B","kind":"ARRIVAL","time":104},
		{"event":dissolve.id,"source":"WX-D","kind":"ARRIVAL","time":104},
		{"event":dissolve.id,"source":"WX-A","kind":"CLEARANCE","time":109},
		{"event":dissolve.id,"source":"WX-B","kind":"CLEARANCE","time":109},
		{"event":dissolve.id,"source":"WX-D","kind":"CLEARANCE","time":109}]
	check.call(schedule==expected,"Schedule includes affected nodes only with stable simultaneous transition ordering")
	var reordered := {"WX-D":400000,"WX-C":500000,"MERIDIAN":200000,"WX-A":300000,"WX-B":400000}
	var restored: Dictionary = bytes_to_var(var_to_bytes(dissolve))
	check.call(Trajectory.exposure_schedule(restored,reordered)==expected,"Detached plan roundtrip and reversed input ordering reconstruct identical schedule")
	if not schedule.is_empty():
		schedule[0].time = 999
	check.call(Trajectory.exposure_schedule(dissolve,coordinates)==expected and dissolve.hold.seconds==5 and coordinates["WX-B"]==400000,"Schedule queries do not mutate inputs or retain caller-owned rows")

	var reverse := hold.duplicate(true)
	reverse.direction = -1
	for x in [0,200000,300000,400000,500000,SPAN]:
		check.call(Trajectory.exposure(reverse,SPAN-x)==Trajectory.exposure(hold,x),"Reverse direction mirrors exposure "+str(x))
	check.call(Trajectory.bounds_at(reverse,104)=={"leading":600000,"trailing":800000},"Reverse strip has correct trailing boundary")
	var fractional := _plan(1,200000,300000,{"distance":350000,"seconds":3,"dissipate":false})
	check.call(Trajectory.exposure(fractional,100000).is_empty(),"Entirely sub-second exposure has no whole-second transition")
	check.call(Trajectory.exposure(fractional,350000)=={"arrival":102,"clearance":105},"Fractional hold entry and exit round exact crossings consistently")
	var immediate := _plan(-1,SPAN,100000,{"distance":0,"seconds":2,"dissipate":true})
	check.call(Trajectory.exposure(immediate,SPAN)=={"arrival":100,"clearance":102} and Trajectory.exposure(immediate,SPAN-1).is_empty(),"Immediate hold/dissolution visits entry boundary only")

	# Cross-check a bounded family against independent sampled geometry.
	for direction in [-1,1]:
		for width in [1,200000,SPAN]:
			for speed in [123457,300000,SPAN]:
				for stationary in [{},{"distance":0,"seconds":2,"dissipate":false},{"distance":350000,"seconds":3,"dissipate":false},{"distance":400000,"seconds":5,"dissipate":true},{"distance":SPAN,"seconds":2,"dissipate":true}]:
					var plan := _plan(direction,width,speed,stationary)
					for x in [0,1,100000,350000,400000,999999,SPAN]:
						var visit := Trajectory.exposure(plan,x)
						for time in range(99,130):
							var active: bool = not visit.is_empty() and time >= int(visit.arrival) and time < int(visit.clearance)
							check.call(active==_sample(plan,x,time),"Analytical weather exposure matches continuous sample: %s / %d / %d" % [str(plan),x,time])
							var bounds := Trajectory.bounds_at(plan,time)
							var inside: bool = not bounds.is_empty() and (x<=int(bounds.leading) and x>int(bounds.trailing) if direction==1 else x>=int(bounds.leading) and x<int(bounds.trailing))
							check.call(inside==active,"Private bounds agree with scheduled exposure")
	# Strict plan shape, bounded arithmetic and coordinate validation.
	for pair in [["start",-1],["start",Trajectory.MAX_TIME],["direction",0],["width",0],["width",SPAN+1],["speed",0],["speed",1.5],["intensity",0],["id",""],["type"," "],["hold",{"distance":SPAN+1,"seconds":1,"dissipate":true}],["hold",{"distance":0,"seconds":0,"dissipate":false}]]:
		var bad := moving.duplicate(true)
		bad[pair[0]]=pair[1]
		check.call(not Trajectory.valid_plan(bad) and Trajectory.end_at(bad)==-1 and Trajectory.exposure_schedule(bad,coordinates).is_empty(),"Reject invalid weather plan field "+str(pair[0]))
	check.call(Trajectory.exposure(moving,-1).is_empty() and Trajectory.exposure_schedule(moving,{"WX":SPAN+1}).is_empty(),"Reject coordinates outside fixed ground region")
	check.call(Trajectory.exposure_schedule(moving,{"WX":0.0}).is_empty(),"Reject unquantized schedule coordinates")
