extends "res://mods-unpacked/Meowmers45-FurbyConnectToontown/scripts/furby_transport.gd"
## Simulated Furby used by demo mode and by the tests (port of DemoFurby).

const Protocol = preload("res://mods-unpacked/Meowmers45-FurbyConnectToontown/scripts/furby_protocol.gd")

var host: Node

var _slots: Array = [
	{"slot": 0, "name": "TU003410", "size": 146240, "checksum": 0x51F2AB10, "active": false, "swapofwa": false},
	{"slot": 2, "name": "SWAPOFWA", "size": 38912, "checksum": 0xA1B2C3D4, "active": true, "swapofwa": true},
	{"slot": 5, "name": "SPICY", "size": 72128, "checksum": 0x09FA31C2, "active": false, "swapofwa": false},
]


func setup(host_node: Node) -> void:
	host = host_node
	device_name = "Furby (demo)"
	address = "DEMO-FURBY"
	firmware = "DEMO-1.0"


func backend_name() -> String:
	return "demo"


func _wait(seconds: float) -> void:
	if is_instance_valid(host) and host.is_inside_tree():
		await host.get_tree().create_timer(seconds).timeout


func scan(_timeout: float, _show_all: bool) -> Dictionary:
	await _wait(0.2)
	return {"ok": true, "devices": [{"address": address, "name": device_name, "rssi": -42}]}


func connect_to(target_address: String, name: String) -> Dictionary:
	await _wait(0.4)
	if not target_address.is_empty():
		address = target_address
	if not name.is_empty():
		device_name = name
	connected = true
	return {"ok": true}


func disconnect_link() -> void:
	connected = false
	s_disconnected.emit(true)


func read_slots(_timeout: float) -> Dictionary:
	await _wait(0.2)
	var slots: Array = []
	for slot: Dictionary in _slots:
		slots.append(slot.duplicate(true))
	return {"ok": true, "slots": slots}


func play_action(action: Array, _patience: float) -> Dictionary:
	await _wait(0.05)
	return {"ok": true, "result": "played", "action": action}


func send_personality(index: int) -> Dictionary:
	await _wait(0.05)
	return {"ok": true, "index": index}


func set_antenna_color(red: int, green: int, blue: int) -> Dictionary:
	return {"ok": true, "color": [red, green, blue]}


func activate_slot(slot: int) -> Dictionary:
	for index in range(_slots.size()):
		if int(_slots[index].slot) == slot:
			_slots[index].active = true
		else:
			_slots[index].active = false
	return {"ok": true}


func start_sensor_stream() -> Dictionary:
	return {"ok": true}


func stop_sensor_stream() -> Dictionary:
	return {"ok": true}
