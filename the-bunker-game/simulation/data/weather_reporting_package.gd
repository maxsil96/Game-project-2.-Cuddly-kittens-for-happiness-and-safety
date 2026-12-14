extends RefCounted
## Canonical initial local package; fictional immutable content, not host code.
const ID := "software.wxr.v1"
const BYTES := 4096
const TARGET_KIND := "WEATHER"
const MANIFEST := {"group":0, "code":"WXR", "rev":"1.0", "short_name":"Weather reporting",
	"unit":"WEATHER STATION", "effect":"Installs automatic meteorological reporting to Meridian.",
	"note":"Requires a compatible reachable weather installation. Reports and forecasts depend on its operational sensors."}

static func definition() -> Dictionary:
	return {"title":"Weather Reporting Service", "category":"SOFTWARE", "size":BYTES,
		"body":"WXR / REV 1.0\n\nRegional meteorological reporting service.\n\nStage the cassette in DATA, then select a compatible weather installation in NETWORK. A complete remote installation enables reporting to Meridian. The original cassette is reusable."}
