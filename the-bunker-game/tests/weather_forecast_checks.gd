extends RefCounted
const Forecast = preload("res://simulation/environment/weather_forecast.gd")
const Trajectory = preload("res://simulation/environment/weather_trajectory.gd")

static func _plan() -> Dictionary:
	return {"id":"weather.event/1","type":"STORM","start":1000,"direction":1,
		"width":200000,"speed":1000,"intensity":500,"hold":{}}

static func _range_valid(fields: Dictionary, label: String, actual: int, now: int) -> bool:
	var first: int = fields.get(label+" EARLIEST",-1)
	var estimate: int = fields.get(label+" ESTIMATE",-1)
	var last: int = fields.get(label+" LATEST",-1)
	return first >= now and first <= estimate and estimate <= last and first <= actual and actual <= last and first < last

static func _width(fields: Dictionary, label: String) -> int:
	return int(fields[label+" LATEST"])-int(fields[label+" EARLIEST"])

static func run(check: Callable) -> void:
	var plan := _plan()
	var source := "WX-UP"
	var x := 100000
	var meridian := 600000
	var admitted := 900
	var expected: Array[Dictionary] = [{"source":source,"stage":"EARLY","time":980},
		{"source":source,"stage":"LEADING","time":1100},
		{"source":source,"stage":"TRAILING","time":1240},
		{"source":source,"stage":"CLEARANCE","time":1300}]
	var opportunities := Forecast.opportunities(plan,admitted,source,x)
	check.call(opportunities==expected,"Four distinct analytical forecast opportunities")
	check.call(Forecast.opportunities(plan,1000,source,x)==expected.slice(1),"Immediate plan cannot backfill missed early warning")
	var one_second := plan.duplicate(true)
	one_second.width = 1000
	var short := Forecast.opportunities(one_second,admitted,source,x)
	check.call(short.size()==3 and short[2].stage=="CLEARANCE","No fabricated trailing milestone for one-second exposure")
	var seen := {}
	var arrival_widths: Array[int] = []
	var clearance_widths: Array[int] = []
	for row in opportunities:
		var report := Forecast.observe(plan,admitted,source,x,meridian,row.stage,row.time,true)
		check.call(not report.is_empty() and report.issued_at==row.time and report.stage==row.stage and report.size==Forecast.BYTES and report.valid_until==row.time+Forecast.VALID_SECONDS,"Issue immutable stage report")
		if report.is_empty():
			continue
		var fields: Dictionary = report.fields
		check.call(not seen.has(report.id) and not report.has("plan") and not fields.has("ACTUAL MERIDIAN ARRIVAL") and not fields.has("ACTUAL MERIDIAN CLEARANCE"),"Stage identity unique and no hidden plan in report")
		seen[report.id] = true
		check.call(_range_valid(fields,"MERIDIAN ARRIVAL",1600,row.time),"Upstream arrival is future bounded uncertain estimate")
		arrival_widths.append(_width(fields,"MERIDIAN ARRIVAL"))
		if row.stage!="EARLY":
			check.call(_range_valid(fields,"MERIDIAN CLEARANCE",1800,row.time),"Future Meridian clearance carries nonzero uncertainty")
			clearance_widths.append(_width(fields,"MERIDIAN CLEARANCE"))
		check.call(Forecast.observe(plan,admitted,source,x,meridian,row.stage,row.time,false).is_empty(),"Unavailable service misses opportunity without report")
		check.call(Forecast.observe(plan,admitted,source,x,meridian,row.stage,row.time+1,true).is_empty(),"Late observation is not backdated or regenerated")
		var restored: Dictionary = bytes_to_var(var_to_bytes(plan))
		check.call(Forecast.observe(restored,admitted,source,x,meridian,row.stage,row.time,true)==report,"Forecast is stable through restore and repeated sampling")
		report.fields.clear()
		check.call(not Forecast.observe(plan,admitted,source,x,meridian,row.stage,row.time,true).fields.is_empty(),"Returned report is detached")
	check.call(arrival_widths.size()==4 and arrival_widths[0]>arrival_widths[1] and arrival_widths[1]>arrival_widths[2] and arrival_widths[2]>arrival_widths[3],"Upstream arrival uncertainty narrows at successive stages")
	check.call(clearance_widths.size()==3 and clearance_widths[0]>clearance_widths[1] and clearance_widths[1]>clearance_widths[2],"Clearance uncertainty narrows at successive stages")
	var normal := Forecast.observe(plan,admitted,source,x,meridian,"LEADING",1100,true)
	var degraded := Forecast.observe(plan,admitted,source,x,meridian,"LEADING",1100,true,500)
	check.call(_width(degraded.fields,"MERIDIAN ARRIVAL")>_width(normal.fields,"MERIDIAN ARRIVAL"),"Degraded observation capability increases uncertainty")
	var near := Forecast.observe(plan,admitted,source,x,200000,"LEADING",1100,true)
	check.call(_width(near.fields,"MERIDIAN ARRIVAL")<_width(normal.fields,"MERIDIAN ARRIVAL"),"Nearby source narrows geographic timing uncertainty")
	var downstream := Forecast.observe(plan,admitted,"WX-DOWN",700000,meridian,"LEADING",1700,true)
	check.call(downstream.fields["MERIDIAN STATUS"]=="EXPOSURE MAY BE IN PROGRESS" and not downstream.fields.has("MERIDIAN ARRIVAL ESTIMATE") and downstream.fields.has("MERIDIAN CLEARANCE ESTIMATE"),"Downstream observation does not fabricate future arrival")
	var downstream_clear := Forecast.observe(plan,admitted,"WX-DOWN",700000,meridian,"CLEARANCE",1900,true)
	check.call(downstream_clear.fields["MERIDIAN STATUS"]=="CLEARANCE MAY HAVE OCCURRED" and not downstream_clear.fields.has("MERIDIAN ARRIVAL ESTIMATE") and not downstream_clear.fields.has("MERIDIAN CLEARANCE ESTIMATE"),"Past Meridian exposure not a future forecast")
	check.call(downstream_clear.fields["LOCAL CLEARANCE OBSERVED AT"]==1900,"Actual local clearance is observed, not forecast")
	var reverse := plan.duplicate(true)
	reverse.direction = -1
	check.call(Forecast.opportunities(reverse,admitted,source,900000)==expected,"Reverse direction mirrors milestones")
	var reverse_report := Forecast.observe(reverse,admitted,source,900000,400000,"LEADING",1100,true)
	check.call(_range_valid(reverse_report.fields,"MERIDIAN ARRIVAL",1600,1100),"Reverse upstream estimate uses correct target timing")
	var held := plan.duplicate(true)
	held.hold = {"distance":200000,"seconds":300,"dissipate":true}
	check.call(Forecast.opportunities(held,admitted,"WX-UNVISITED",700000).is_empty(),"Dissipating event never invents local exposure opportunities")
	var held_report := Forecast.observe(held,admitted,source,x,meridian,"LEADING",1100,true)
	check.call(held_report.fields["MERIDIAN STATUS"]=="EXPOSURE NOT ESTABLISHED" and not held_report.fields.has("MERIDIAN ARRIVAL ESTIMATE"),"Hold and dissolution do not promise unvisited Meridian exposure")
	var held_rows := Forecast.opportunities(held,admitted,source,x)
	check.call(held_rows[-1].time==1500 and held_rows[-2].time==1440,"Dissipation uses actual held clearance deadline")
	var scheduled := Forecast.schedule(plan,admitted,{"WX-B":x,"WX-A":x})
	check.call(scheduled.size()==8 and scheduled[0].source=="WX-A" and scheduled[1].source=="WX-B" and scheduled==Forecast.schedule(plan,admitted,{"WX-A":x,"WX-B":x}),"Stable opportunity ordering independent of source insertion order")
	check.call(Forecast.observe(plan,admitted,source,x,meridian,"UNKNOWN",1100,true).is_empty() and Forecast.observe(plan,admitted,source,x,meridian,"LEADING",1100,true,0).is_empty(),"Reject invalid stage or unavailable quality")
