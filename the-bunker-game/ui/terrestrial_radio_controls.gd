extends RefCounted
## Pure presentation helpers; the station validates the exact target command.
static func next_channel(reading: Dictionary) -> String:
	if reading.is_empty() or reading.get("active",false):
		return ""
	var channels: Array = reading.get("channels",[])
	if channels.is_empty():
		return ""
	var current: String = reading.get("channel","")
	var index := channels.find(current)
	var next: String = channels[(index+1)%channels.size()]
	return "" if next == current else next

static func channel_caption(reading: Dictionary) -> String:
	var channel: String = reading.get("channel","")
	return "CH --" if channel.is_empty() else ("CH "+channel if reading.get("legacy_channels",true) else channel)
