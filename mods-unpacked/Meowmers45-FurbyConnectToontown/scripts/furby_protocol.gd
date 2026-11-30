extends RefCounted
## Furby Connect BLE protocol helpers (port of furby_toontown/protocol.py).
##
## UUIDs and packet formats come from the bluefluff/PyFluff reverse
## engineering work. Only the subset this bridge needs lives here.

const FLUFF_SERVICE := "dab91435b5a1e29cb041bcd562613bde"
const GP_WRITE := "dab91383b5a1e29cb041bcd562613bde"
const GP_LISTEN := "dab91382b5a1e29cb041bcd562613bde"
const NORDIC_WRITE := "dab90757b5a1e29cb041bcd562613bde"
const NORDIC_LISTEN := "dab90756b5a1e29cb041bcd562613bde"
const FILE_WRITE := "dab90758b5a1e29cb041bcd562613bde"

const DEVICE_NAME := "00002a00-0000-1000-8000-00805f9b34fb"
const MANUFACTURER_NAME := "00002a29-0000-1000-8000-00805f9b34fb"
const MODEL_NUMBER := "00002a24-0000-1000-8000-00805f9b34fb"
const FIRMWARE_REVISION := "00002a26-0000-1000-8000-00805f9b34fb"
const GAP_SERVICE := "00001800-0000-1000-8000-00805f9b34fb"
const DEVICE_INFO_SERVICE := "0000180a-0000-1000-8000-00805f9b34fb"

const KEEPALIVE_BYTES := [0x20, 0x06]
const START_SENSOR_BYTES := [0x20, 0x0d]
const STOP_SENSOR_BYTES := [0x20, 0x0e]
const DLC_SLOT_COUNT := 14
const SWAPOFWA := "SWAPOFWA"

const PERSONALITIES := [
	{"index": 0, "key": "base", "name": "Base", "emoji": "🌀", "color": "#8f9dff", "blurb": "The classic Furby you know."},
	{"index": 1, "key": "dj", "name": "DJ", "emoji": "🎧", "color": "#4ed9c1", "blurb": "Drops beats and remixes everything."},
	{"index": 2, "key": "princess", "name": "Princess", "emoji": "👑", "color": "#ff86c8", "blurb": "Royal, sparkly, and a little extra."},
	{"index": 3, "key": "ninja", "name": "Ninja", "emoji": "🥷", "color": "#a7b6ff", "blurb": "Quiet paws. Lightning reactions."},
	{"index": 4, "key": "pirate", "name": "Pirate", "emoji": "🏴‍☠️", "color": "#ffb15c", "blurb": "Yo-ho-ho and a belly full of snacks."},
	{"index": 5, "key": "cat", "name": "Cat", "emoji": "🐱", "color": "#ffd166", "blurb": "Meows, purrs, and knocks things over."},
	{"index": 6, "key": "popstar", "name": "Popstar", "emoji": "⭐", "color": "#ff6b8b", "blurb": "Stage lights on. Furby is ready."},
]

const JELLYBEAN_BANDS := [
	[0, 499, 0],
	[500, 999, 1],
	[1000, 1499, 2],
	[1500, 1999, 3],
	[2000, 2499, 4],
	[2500, 2999, 5],
	[3000, 1000000000, 6],
]


static func personality_by_index(index: int) -> Dictionary:
	for info: Dictionary in PERSONALITIES:
		if int(info.index) == index:
			return info
	return {}


static func personality_by_key(key: String) -> Dictionary:
	for info: Dictionary in PERSONALITIES:
		if str(info.key) == key:
			return info
	return {}


static func make_action(input: int, index: int, subindex: int, specific: int) -> Array:
	return [clampi(input, 0, 255), clampi(index, 0, 255), clampi(subindex, 0, 255), clampi(specific, 0, 255)]


static func action_label(parts: Array) -> String:
	var pieces: PackedStringArray = []
	for part in parts:
		pieces.append(str(int(part)))
	return "/".join(pieces)


static func action_command(parts: Array) -> PackedByteArray:
	var command := PackedByteArray([0x13, 0x00, 0x00, 0x00, 0x00, 0x00])
	for i in range(4):
		command[i + 2] = int(parts[i]) & 0xFF
	return command


static func keepalive_packet() -> PackedByteArray:
	return PackedByteArray(KEEPALIVE_BYTES)


static func start_sensor_packet() -> PackedByteArray:
	return PackedByteArray(START_SENSOR_BYTES)


static func stop_sensor_packet() -> PackedByteArray:
	return PackedByteArray(STOP_SENSOR_BYTES)


static func personality_action(index: int) -> PackedByteArray:
	return action_command([73, 0, 0, index])


static func personality_for_value(value: int, mapping: String = "cycle", cycle_size: int = 50) -> Dictionary:
	if value < 0 or cycle_size < 1:
		return {}
	var index := 0
	if mapping == "cycle":
		index = int(value / cycle_size) % 7
	elif mapping == "bands":
		index = 6
		for band: Array in JELLYBEAN_BANDS:
			if value >= int(band[0]) and value <= int(band[1]):
				index = int(band[2])
				break
	else:
		return {}
	return personality_by_index(index)


static func normalize_dlc_name(value: String) -> String:
	var cleaned := value.strip_edges().to_upper()
	if cleaned.ends_with(".DLC"):
		cleaned = cleaned.substr(0, cleaned.length() - 4)
	while not cleaned.is_empty() and _is_padding(cleaned.unicode_at(0)):
		cleaned = cleaned.substr(1)
	while not cleaned.is_empty() and _is_padding(cleaned.unicode_at(cleaned.length() - 1)):
		cleaned = cleaned.substr(0, cleaned.length() - 1)
	return cleaned


static func _is_padding(code: int) -> bool:
	return code == 95 or code == 32 or code == 0


static func looks_like_swapofwa(value: String) -> bool:
	return normalize_dlc_name(value) == SWAPOFWA


static func parse_slot_info(packet: PackedByteArray) -> Dictionary:
	if packet.size() < 13 or packet[0] != 0x73:
		return {}
	var slot := int(packet[1])
	if slot < 0 or slot >= DLC_SLOT_COUNT:
		return {}
	var raw_name := ""
	for i in range(2, 10):
		var byte := int(packet[i])
		raw_name += String.chr(byte) if byte > 0 and byte < 128 else "_"
	var name := normalize_dlc_name(raw_name)
	var size := (int(packet[10]) << 16) | (int(packet[11]) << 8) | int(packet[12])
	var checksum := 0
	if packet.size() >= 17:
		checksum = (int(packet[13]) << 24) | (int(packet[14]) << 16) | (int(packet[15]) << 8) | int(packet[16])
	if name.is_empty() and size == 0:
		return {}
	return {"slot": slot, "name": name, "size": size, "checksum": checksum, "active": false, "swapofwa": name == SWAPOFWA}


static func parse_slot_map(packet: PackedByteArray) -> Dictionary:
	if packet.size() < 9 or packet[0] != 0x72:
		return {}
	var filled := (int(packet[3]) << 8) | int(packet[4])
	var active := (int(packet[7]) << 8) | int(packet[8])
	var filled_slots: Array = []
	var active_slots: Array = []
	for slot in range(DLC_SLOT_COUNT):
		if filled & (1 << slot):
			filled_slots.append(slot)
		if active & (1 << slot):
			active_slots.append(slot)
	return {"filled": filled_slots, "active": active_slots}


static func build_slot_info_packet(slot: int, name: String, size: int, checksum: int = -1) -> PackedByteArray:
	var base := normalize_dlc_name(name)
	if base.length() > 8:
		base = base.substr(0, 8)
	var padded := base
	while padded.length() < 8:
		padded = "_" + padded
	var packet := PackedByteArray([0x73, slot & 0xFF])
	for i in range(8):
		packet.append(padded.unicode_at(i) & 0xFF)
	packet.append((size >> 16) & 0xFF)
	packet.append((size >> 8) & 0xFF)
	packet.append(size & 0xFF)
	if checksum < 0:
		checksum = adler32(packet.slice(2))
	packet.append((checksum >> 24) & 0xFF)
	packet.append((checksum >> 16) & 0xFF)
	packet.append((checksum >> 8) & 0xFF)
	packet.append(checksum & 0xFF)
	return packet


static func build_slot_map_packet(filled: Array, active: Array) -> PackedByteArray:
	var filled_bits := 0
	var active_bits := 0
	for slot in filled:
		filled_bits |= 1 << int(slot)
	for slot in active:
		active_bits |= 1 << int(slot)
	return PackedByteArray([0x72, 0x00, 0x00, (filled_bits >> 8) & 0xFF, filled_bits & 0xFF, 0x00, 0x00, (active_bits >> 8) & 0xFF, active_bits & 0xFF])


static func parse_sensor_state(packet: PackedByteArray) -> Dictionary:
	if packet.size() < 5 or packet[0] != 0x21:
		return {}
	var left := (int(packet[1]) & 0x02) != 0
	var right := (int(packet[1]) & 0x01) != 0
	var down := int(packet[2]) == 0xC0
	var forward := not down and (int(packet[2]) & 0x40) != 0
	var back := not down and (int(packet[2]) & 0x80) != 0
	var tongue := (int(packet[2]) & 0x20) != 0
	var orientation := ""
	var flags := int(packet[4])
	for entry: Array in [[0x01, "upright"], [0x02, "upside-down"], [0x04, "right-side"], [0x08, "left-side"], [0x20, "leaning-back"], [0x40, "tilted-right"], [0x80, "tilted-left"]]:
		if flags & int(entry[0]):
			orientation = str(entry[1])
			break
	return {"left": left, "right": right, "forward": forward, "back": back, "down": down, "tongue_pushed": tongue, "orientation": orientation}


static func sensor_directions(state: Dictionary) -> Array:
	var result: Array = []
	if bool(state.get("forward", false)):
		result.append("forward")
	if bool(state.get("back", false)):
		result.append("back")
	if bool(state.get("left", false)):
		result.append("left")
	if bool(state.get("right", false)):
		result.append("right")
	return result


static func sensor_label(state: Dictionary) -> String:
	var directions := sensor_directions(state)
	if not directions.is_empty():
		var pieces := PackedStringArray()
		for direction in directions:
			pieces.append(str(direction))
		return "-".join(pieces)
	if bool(state.get("down", false)):
		return "down"
	return "neutral"


static func slot_to_dict(slot: Dictionary) -> Dictionary:
	var checksum := int(slot.get("checksum", 0))
	return {
		"slot": int(slot.get("slot", 0)),
		"name": str(slot.get("name", "")),
		"size": int(slot.get("size", 0)),
		"checksum": "0x%08x" % checksum,
		"active": bool(slot.get("active", false)),
		"swapofwa": bool(slot.get("swapofwa", false)),
	}


static func adler32(data: PackedByteArray) -> int:
	var a := 1
	var b := 0
	for byte in data:
		a = (a + int(byte)) % 65521
		b = (b + a) % 65521
	return ((b << 16) | a) & 0xFFFFFFFF


static func uuid_full(simple: String) -> String:
	if simple.length() == 32 and not simple.contains("-"):
		return "%s-%s-%s-%s-%s" % [simple.substr(0, 8), simple.substr(8, 4), simple.substr(12, 4), simple.substr(16, 4), simple.substr(20, 12)]
	return simple


static func uuid_simple(uuid: String) -> String:
	return uuid.replace("-", "").to_lower()