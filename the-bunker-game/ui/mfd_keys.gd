extends RefCounted
## Slot order is physical reading order, not ascending HID number.
const NATIVE = [KEY_F15, KEY_F16, KEY_F17, KEY_F18, KEY_F19, KEY_F20, KEY_F21,
	KEY_F24, KEY_F23, KEY_F22]
const COMPAT = [KEY_F1, KEY_F2, KEY_F3, KEY_F4, KEY_F5, KEY_F6, KEY_F7,
	KEY_F8, KEY_F9, KEY_F10]
const NATIVE_NAMES = ["F15", "F16", "F17", "F18", "F19", "F20", "F21",
	"F24", "F23", "F22"]
const COMPAT_NAMES = ["F1", "F2", "F3", "F4", "F5", "F6", "F7",
	"F8", "F9", "F10"]

static func slot_for(key: Key, compatibility: bool) -> int:
	var native_slot := NATIVE.find(key)
	if native_slot >= 0:
		return native_slot
	return COMPAT.find(key) if compatibility else -1

static func caption_for(slot: int, compatibility: bool) -> String:
	return COMPAT_NAMES[slot] if compatibility else NATIVE_NAMES[slot]
