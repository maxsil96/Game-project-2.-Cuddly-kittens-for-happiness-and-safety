extends RefCounted
## Pure, private forecast preparation. Actual trajectory is an input to
## the abstract sensor model, never part of its returned report.
const Trajectory = preload("res://simulation/environment/weather_trajectory.gd")
const EARLY_LEAD := 120
const TRAILING_LEAD := 60
const VALID_SECONDS := 360
const BYTES := 512
const PREFIX := "weather.event-report/"
const STAGES := ["EARLY","LEADING","TRAILING","CLEARANCE"]
const ARRIVAL_RADIUS := [180,90,45,20]
const CLEARANCE_RADIUS := [240,150,60,25]
const DISTANCE_WEIGHT := [50,35,20,10]

# The reporting owner passes actual immutable geometry at admission.
# A late admission cannot manufacture a missed early warning; short
# exposures may have no distinct pre-clearance boundary.
static func opportunities(plan: Dictionary, admitted_at: int, source: String, x: int) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if source.is_empty() or admitted_at < 0 or not Trajectory.valid_plan(plan) or admitted_at > int(plan.start):
		return result
	var visit := Trajectory.exposure(plan,x)
	if visit.is_empty():
		return result
	var early: int = visit.arrival - EARLY_LEAD
	if early >= admitted_at:
		result.append({"source":source,"stage":"EARLY","time":early})
	result.append({"source":source,"stage":"LEADING","time":visit.arrival})
	var trailing: int = maxi(int(visit.arrival)+1,int(visit.clearance)-TRAILING_LEAD)
	if trailing < int(visit.clearance):
		result.append({"source":source,"stage":"TRAILING","time":trailing})
	result.append({"source":source,"stage":"CLEARANCE","time":visit.clearance})
	return result

static func schedule(plan: Dictionary, admitted_at: int, sources: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for source in sources:
		if not source is String or not Trajectory.valid_coordinate(sources[source]):
			return []
		result.append_array(opportunities(plan,admitted_at,source,sources[source]))
	result.sort_custom(func(a: Dictionary,b: Dictionary) -> bool:
		if a.time != b.time:
			return a.time < b.time
		if a.stage != b.stage:
			return STAGES.find(a.stage) < STAGES.find(b.stage)
		return a.source < b.source)
	return result

static func _seed(key: String) -> int:
	# Bounded integer hash; no mutable PRNG, host hash or call order.
	var result := 17
	for i in range(key.length()):
		result = posmod(result*131+key.unicode_at(i),1000003)
	return result

static func _radius(stage: int, distance: int, speed: int, quality: int, clearance: bool) -> int:
	var base: int = CLEARANCE_RADIUS[stage] if clearance else ARRIVAL_RADIUS[stage]
	var travel := ceili(float(distance)/float(speed))
	var separation := ceili(float(travel)*float(DISTANCE_WEIGHT[stage])/100.0)
	return maxi(1,ceili(float(base+separation)*1000.0/float(quality)))

static func _confidence(stage: int, distance: int, quality: int) -> String:
	var score := stage*2 - ceili(float(distance)*3.0/Trajectory.REGION_SPAN) - ceili(float(1000-quality)/250.0)
	return "HIGH" if score >= 4 else ("MODERATE" if score >= 1 else "LOW")

# Conservative asymmetric forecast range. Keep a nonzero uncertainty even
# for a nearby source. The error sign and magnitude are independently
# salted by event, station, stage and forecasted quantity.
static func _put_range(fields: Dictionary, label: String, target: int, now: int, radius: int, key: String) -> void:
	var seed := _seed(key)
	var offset := roundi(float(radius)*float(posmod(seed,1501)-750)/1000.0)
	var estimate := clampi(target+offset,now+1,Trajectory.MAX_TIME)
	var first := maxi(now,estimate-radius)
	var last := mini(Trajectory.MAX_TIME,estimate+radius)
	fields[label+" EARLIEST"] = first
	fields[label+" ESTIMATE"] = estimate
	fields[label+" LATEST"] = last

# Correct only inverted central estimates, retaining the original uncertainty
# windows. Both contain their actual future boundaries, so a positive-duration
# pair exists within them even when the independently sampled estimates cross.
static func _order_meridian_estimates(fields: Dictionary) -> void:
	var arrival: int = fields["MERIDIAN ARRIVAL ESTIMATE"]
	var clearance: int = fields["MERIDIAN CLEARANCE ESTIMATE"]
	if arrival < clearance:
		return
	arrival = mini(arrival,int(fields["MERIDIAN CLEARANCE LATEST"])-1)
	fields["MERIDIAN ARRIVAL ESTIMATE"] = arrival
	fields["MERIDIAN CLEARANCE ESTIMATE"] = maxi(clearance,arrival+1)

static func report_id(event: String, source: String, stage: String) -> String:
	return PREFIX + event + "/" + source + "/" + stage

# A report can only be created at one of this site's exact scheduled
# opportunities. The caller supplies real installation/receiver eligibility
# at that boundary, never inferred from a locally known route or ACK.
static func observe(plan: Dictionary, admitted_at: int, source: String, x: int, meridian_x: int, stage: String, now: int, operational: bool, quality: int = 1000) -> Dictionary:
	if not operational or quality < 1 or quality > 1000 or not Trajectory.valid_coordinate(meridian_x):
		return {}
	var index := STAGES.find(stage)
	if index < 0:
		return {}
	var opportunity := {"source":source,"stage":stage,"time":now}
	if not opportunity in opportunities(plan,admitted_at,source,x):
		return {}
	var local := Trajectory.exposure(plan,x)
	var target := Trajectory.exposure(plan,meridian_x)
	var distance := absi(x-meridian_x)
	var key: String = str(plan.id)+"|"+source+"|"+stage
	var fields := {"EVENT":plan.id,"EVENT TYPE":plan.type,"MILESTONE":stage,
		"DIRECTION":"LOW TO HIGH" if plan.direction==1 else "HIGH TO LOW",
		"MERIDIAN CONFIDENCE":_confidence(index,distance,quality)}
	match stage:
		"EARLY":
			fields["LOCAL STATUS"] = "APPROACHING EVENT FORECAST"
			_put_range(fields,"LOCAL ARRIVAL",local.arrival,now,_radius(index,0,plan.speed,quality,false),key+"|local-arrival")
		"LEADING":
			fields["LOCAL STATUS"] = "EXPOSURE OBSERVED"
			fields["LOCAL ARRIVAL OBSERVED AT"] = now
			_put_range(fields,"LOCAL CLEARANCE",local.clearance,now,_radius(index,0,plan.speed,quality,true),key+"|local-clearance")
		"TRAILING":
			fields["LOCAL STATUS"] = "CLEARANCE APPROACHING"
			_put_range(fields,"LOCAL CLEARANCE",local.clearance,now,_radius(index,0,plan.speed,quality,true),key+"|local-clearance")
		"CLEARANCE":
			fields["LOCAL STATUS"] = "LOCAL CLEARANCE OBSERVED"
			fields["LOCAL CLEARANCE OBSERVED AT"] = now
	if target.is_empty():
		# Not a guarantee of safety or a perfect predicted dissolution point.
		fields["MERIDIAN STATUS"] = "EXPOSURE NOT ESTABLISHED"
	elif int(target.clearance) <= now:
		fields["MERIDIAN STATUS"] = "CLEARANCE MAY HAVE OCCURRED"
	elif int(target.arrival) <= now:
		fields["MERIDIAN STATUS"] = "EXPOSURE MAY BE IN PROGRESS"
		_put_range(fields,"MERIDIAN CLEARANCE",target.clearance,now,_radius(index,distance,plan.speed,quality,true),key+"|target-clearance")
	else:
		fields["MERIDIAN STATUS"] = "POSSIBLE APPROACHING EXPOSURE"
		_put_range(fields,"MERIDIAN ARRIVAL",target.arrival,now,_radius(index,distance,plan.speed,quality,false),key+"|target-arrival")
		if stage != "EARLY":
			_put_range(fields,"MERIDIAN CLEARANCE",target.clearance,now,_radius(index,distance,plan.speed,quality,true),key+"|target-clearance")
			_order_meridian_estimates(fields)
	return {"id":report_id(plan.id,source,stage),"source":source,"event":plan.id,
		"stage":stage,"issued_at":now,"valid_until":now+VALID_SECONDS,"size":BYTES,
		"fields":fields}

# Public payload validation deliberately does not require the hidden plan.
# The remote owner separately verifies exact issue provenance at restore.
static func event_number(event: String) -> int:
	if not event.begins_with("weather.event/"):
		return -1
	var number := event.get_slice("/",1).to_int()
	return number if number > 0 and number <= Trajectory.MAX_TIME and event == "weather.event/%d" % number else -1

static func identity_valid(source: String, id: String) -> bool:
	if source.is_empty() or source.contains("/") or id.get_slice_count("/") != 5 or not id.begins_with(PREFIX):
		return false
	var event := id.get_slice("/",1)+"/"+id.get_slice("/",2)
	var stage := id.get_slice("/",4)
	return event_number(event)>0 and stage in STAGES and id == report_id(event,source,stage)

static func _range_valid(fields: Dictionary, label: String, issued: int) -> bool:
	var a: Variant = fields.get(label+" EARLIEST")
	var b: Variant = fields.get(label+" ESTIMATE")
	var c: Variant = fields.get(label+" LATEST")
	return a is int and b is int and c is int and a >= issued and b > issued and a <= b and b <= c and c <= Trajectory.MAX_TIME and a < c

static func valid_report(value: Variant, now: int) -> bool:
	if not value is Dictionary or value.size()!=8:
		return false
	for key in ["id","source","event","stage"]:
		if not value.get(key) is String:
			return false
	if not identity_valid(value.source,value.id) or value.id != report_id(value.event,value.source,value.stage) or event_number(value.event)<1 or value.stage not in STAGES or not value.get("size") is int or value.size!=BYTES:
		return false
	if not value.get("issued_at") is int or value.issued_at<0 or value.issued_at>now or value.issued_at>Trajectory.MAX_TIME or not value.get("valid_until") is int or value.valid_until!=value.issued_at+VALID_SECONDS or not value.get("fields") is Dictionary:
		return false
	var fields: Dictionary = value.fields
	if fields.get("EVENT")!=value.event or fields.get("MILESTONE")!=value.stage or fields.get("DIRECTION") not in ["LOW TO HIGH","HIGH TO LOW"] or fields.get("MERIDIAN CONFIDENCE") not in ["LOW","MODERATE","HIGH"] or not fields.get("EVENT TYPE") is String or fields["EVENT TYPE"].strip_edges().is_empty() or fields["EVENT TYPE"].length()>128:
		return false
	var ranges: Array[String] = []
	var expected_count := 7
	match value.stage:
		"EARLY":
			if fields.get("LOCAL STATUS")!="APPROACHING EVENT FORECAST":
				return false
			ranges.append("LOCAL ARRIVAL")
		"LEADING":
			if fields.get("LOCAL STATUS")!="EXPOSURE OBSERVED" or fields.get("LOCAL ARRIVAL OBSERVED AT")!=value.issued_at:
				return false
			expected_count+=1
			ranges.append("LOCAL CLEARANCE")
		"TRAILING":
			if fields.get("LOCAL STATUS")!="CLEARANCE APPROACHING":
				return false
			ranges.append("LOCAL CLEARANCE")
		"CLEARANCE":
			if fields.get("LOCAL STATUS")!="LOCAL CLEARANCE OBSERVED" or fields.get("LOCAL CLEARANCE OBSERVED AT")!=value.issued_at:
				return false
			expected_count+=1
	match fields.get("MERIDIAN STATUS"):
		"POSSIBLE APPROACHING EXPOSURE":
			ranges.append("MERIDIAN ARRIVAL")
			if value.stage!="EARLY":
				ranges.append("MERIDIAN CLEARANCE")
		"EXPOSURE MAY BE IN PROGRESS":
			ranges.append("MERIDIAN CLEARANCE")
		"EXPOSURE NOT ESTABLISHED","CLEARANCE MAY HAVE OCCURRED":
			pass
		_:
			return false
	for label in ranges:
		if not _range_valid(fields,label,value.issued_at):
			return false
	if "MERIDIAN ARRIVAL" in ranges and "MERIDIAN CLEARANCE" in ranges and int(fields["MERIDIAN ARRIVAL ESTIMATE"])>=int(fields["MERIDIAN CLEARANCE ESTIMATE"]):
		return false
	return fields.size()==expected_count+3*ranges.size()

static func valid_receipt(receipt: Dictionary, now: int) -> bool:
	if not receipt.get("received_at") is int or receipt.received_at!=now or not receipt.get("issued_at") is int or receipt.issued_at>now:
		return false
	var report := receipt.duplicate()
	report.erase("received_at")
	return valid_report(report,now)

static func archive_content(report: Dictionary) -> Dictionary:
	return {"title":"%s / %s WEATHER" % [report.source,report.stage],"category":"ENVIRONMENTAL",
		"size":BYTES,"fields":report.fields.duplicate(true)}

# Ordering is by issue, then event identity and stage (not receipt order).
static func earlier(a: Dictionary,b: Dictionary) -> bool:
	if a.issued_at!=b.issued_at:
		return a.issued_at<b.issued_at
	var an := event_number(a.event)
	var bn := event_number(b.event)
	return an<bn if an!=bn else STAGES.find(a.stage)<STAGES.find(b.stage)
