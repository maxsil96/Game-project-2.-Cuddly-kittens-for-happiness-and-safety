extends RefCounted
## Preview data for the visual workshop and the explicit SOFTWARE SAMPLES
## action. The station never starts with these packages or their capabilities.
enum Item { CHANNEL, SERVO, RADIO, DISPATCH, DECODER, SIGNAL, WEATHER, ROUTE, LOGGER, TRACK,
	BEACON, ROSTER, LOGGER_WX, SYNC, SCHEDULE, HOUSE, RECORDS, WIND }
enum Group { UPLOAD, STATION, TOOL }
# Workshop indices are local to the study. Only the versioned IDs enter saves.
const DATA := [
	{ "id":"sample.bank.rcb.v1", "size":32000, "title":"Relay channel bank", "short_name":"Relay channels", "code":"RCB", "rev":"3.2", "source":"RLY-04",
	  "effect":"Enables military HF channels on R-series relays.", "note":"Station addresses must be acquired separately.", "unit":"R-SERIES RELAY" },
	{ "id":"sample.bank.dsc.v1", "size":64000, "title":"Dish servo control", "short_name":"Dish servo", "code":"DSC", "rev":"2.1", "source":"LOG-01",
	  "effect":"Updates tracking on SAT-series drives.", "note":"The drive must be idle during service.", "unit":"DISH DRIVE" },
	{ "id":"sample.bank.hfc.v1", "size":128000, "title":"HF transceiver control", "short_name":"HF control", "code":"HFC", "rev":"1.8", "source":"RLY-01",
	  "effect":"Restores tuning and link control for HF-01.", "note":"The antenna requires a separate power supply.", "unit":"HF-01" },
	{ "id":"sample.bank.svc.v1", "size":180000, "title":"Service dispatch", "short_name":"Dispatch", "code":"SVC", "rev":"4.0", "source":"LOG-01",
	  "effect":"Restores inspection and repair drone dispatch.", "note":"The service center must be powered.", "unit":"SERVICE" },
	{ "id":"sample.bank.dec.v1", "size":84000, "title":"Record decoder", "short_name":"Decoder", "code":"DEC", "rev":"2.7", "source":"RES-01",
	  "effect":"Decodes sealed messages using a local key.", "note":"The original stays in ARCHIVE.", "unit":"DATA" },
	{ "id":"sample.bank.sig.v1", "size":76000, "title":"Signal analysis", "short_name":"Signal analysis", "code":"SIG", "rev":"1.3", "source":"OBS-01",
	  "effect":"Compares recorded signals for repeated patterns.", "note":"Requires a retained signal recording.", "unit":"DATA" },
	{ "id":"sample.bank.wxt.v1", "size":32000, "title":"Weather station telemetry", "short_name":"WX telemetry", "code":"WXT", "rev":"1.4", "source":"WX-01",
	  "effect":"Adds pressure reports to weather stations.", "note":"Requires a compatible remote sensor.", "unit":"WEATHER STATION" },
	{ "id":"sample.bank.fwd.v1", "size":48000, "title":"Relay forwarding service", "short_name":"Forwarding", "code":"FWD", "rev":"2.3", "source":"RLY-01",
	  "effect":"Restores forwarding on compatible relays.", "note":"The remote radio must be operational.", "unit":"R-SERIES RELAY" },
	{ "id":"sample.bank.obs.v1", "size":32000, "title":"Observation recorder", "short_name":"Recorder", "code":"OBS", "rev":"1.5", "source":"OBS-01",
	  "effect":"Enables remote observation logging.", "note":"Requires a compatible observatory.", "unit":"OBSERVATORY" },
	{ "id":"sample.bank.acq.v1", "size":96000, "title":"Satellite acquisition", "short_name":"Acquisition", "code":"ACQ", "rev":"2.0", "source":"RLY-04",
	  "effect":"Restores satellite acquisition controls.", "note":"Requires a working dish drive.", "unit":"SAT-01" },
	{ "id":"sample.bank.tim.v1", "size":12000, "title":"Timing beacon", "short_name":"Timing beacon", "code":"TIM", "rev":"1.2", "source":"RLY-03",
	  "effect":"Provides time marks for remote instruments.", "note":"Requires a relay clock.", "unit":"RELAY" },
	{ "id":"sample.bank.dir.v1", "size":20000, "title":"Contact directory", "short_name":"Directory", "code":"DIR", "rev":"4.1", "source":"GTE-01",
	  "effect":"Updates the remote station directory.", "note":"Retains locally entered call signs.", "unit":"GATEWAY" },
	{ "id":"sample.bank.wxl.v1", "size":32000, "title":"Weather recorder", "short_name":"Weather log", "code":"WXL", "rev":"2.1", "source":"WX-01",
	  "effect":"Records daily pressure and wind measurements.", "note":"Requires a remote logger.", "unit":"WEATHER STATION" },
	{ "id":"sample.bank.syn.v1", "size":16000, "title":"Clock synchronization", "short_name":"Clock sync", "code":"SYN", "rev":"1.7", "source":"RLY-04",
	  "effect":"Aligns remote logs to station time.", "note":"Requires a timing beacon.", "unit":"OBSERVATORY" },
	{ "id":"sample.bank.sch.v1", "size":18000, "title":"Observation schedule", "short_name":"Survey schedule", "code":"SCH", "rev":"1.1", "source":"OBS-01",
	  "effect":"Updates the winter observation schedule.", "note":"Existing observations are retained.", "unit":"OBSERVATORY" },
	{ "id":"sample.bank.hsk.v1", "size":24000, "title":"Housekeeping reports", "short_name":"Status reports", "code":"HSK", "rev":"2.4", "source":"RES-01",
	  "effect":"Adds routine equipment status reports.", "note":"Requires a compatible service terminal.", "unit":"RESEARCH STATION" },
	{ "id":"sample.bank.idx.v1", "size":28000, "title":"Archive index", "short_name":"Archive index", "code":"IDX", "rev":"2.0", "source":"RES-01",
	  "effect":"Indexes local survey records at remote sites.", "note":"Existing records are retained.", "unit":"RESEARCH STATION" },
	{ "id":"sample.bank.wnd.v1", "size":14000, "title":"Anemometer control", "short_name":"Wind control", "code":"WND", "rev":"1.6", "source":"WX-01",
	  "effect":"Enables remote wind instrument calibration.", "note":"Requires a compatible weather mast.", "unit":"WEATHER STATION" }
]
const SHELVES := [
	[Item.CHANNEL, Item.WEATHER, Item.ROUTE, Item.LOGGER, Item.BEACON, Item.ROSTER,
	 Item.LOGGER_WX, Item.SYNC, Item.SCHEDULE, Item.HOUSE, Item.RECORDS, Item.WIND],
	[Item.SERVO, Item.RADIO, Item.DISPATCH, Item.TRACK],
	[Item.DECODER, Item.SIGNAL]
]

const SOURCE := "SOFTWARE SAMPLE"

static func find_id(id: String) -> int:
	for i in DATA.size():
		if DATA[i].id == id:
			return i
	return -1

static func definition(index: int) -> Dictionary:
	var data: Dictionary = DATA[index]
	var effect: String = data.effect
	var note: String = data.note
	var status := "Local inspection sample. No supported operation."
	if index == Item.SERVO:
		effect = "Commits a local controller firmware image and restarts the controller."
		note = "Tracking performance is unchanged. Hold the dish and end connections before service."
		status = "Local firmware demonstration. No remote transfer."
	elif index == Item.DECODER:
		status = "Local decoder demonstration. Two noncanonical sealed samples; no actual narrative unlock."
	return {"category":"SOFTWARE", "title":data.title, "size":data.size,
		"body":"SOFTWARE SAMPLE   /   %s   /   REV %s\n\n%s\n%s\n\nTarget   %s\n\n%s" % [
			data.code,data.rev,effect,note,data.unit,status]}

static func manifest(id: String) -> Dictionary:
	if id == "sample.software.v1":
		return {"group":Group.STATION, "code":"NET", "rev":"1", "short_name":"Network control",
			"unit":"MERIDIAN", "effect":"Network control demonstration package.",
			"note":"No equipment state changes on inspection."}
	var index := find_id(id)
	if index < 0:
		return {}
	var data: Dictionary = DATA[index]
	var group := Group.UPLOAD if index in SHELVES[Group.UPLOAD] else (Group.TOOL if index in SHELVES[Group.TOOL] else Group.STATION)
	return {"group":group,"code":data.code,"rev":data.rev,"short_name":data.short_name,
		"unit":data.unit,"effect":data.effect,"note":data.note}
