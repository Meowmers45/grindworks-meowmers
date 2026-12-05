extends "res://mods-unpacked/Meowmers45-FurbyConnectToontown/scripts/furby_transport.gd"
## Bluetooth LE transport for a Furby Connect, backed by the GDBLE GDExtension
## (addons/gdble). Mirrors furby_toontown/furby.py.

const Protocol = preload("res://mods-unpacked/Meowmers45-FurbyConnectToontown/scripts/furby_protocol.gd")

const OUT_OF_RANGE := {15: "input", 16: "index", 17: "subindex", 18: "specific"}

var host: Node
var manager = null
var device = null

var _adapter_ready := false
var _adapter_error := ""
var _adapter_waiting := false
var _devices: Array = []
var _device_connected := false
var _device_error := ""
var _connect_settled := false
var _services_ready := false
var _read_results := {}
var _waiters: Array = []
var _keepalive: Timer
var _last_write := 0.0
var _action_busy := false
var _manual_disconnect := false
var _bound_device_id := 0


func setup(host_node: Node) -> void:
	host = host_node
	_create_manager()


func backend_name() -> String:
	return "ble" if manager != null else "none"


func is_available() -> bool:
	return manager != null


func _create_manager() -> void:
	if not ClassDB.class_exists("BluetoothManager"):
		return
	manager = ClassDB.instantiate("BluetoothManager")
	if manager == null:
		return
	host.add_child(manager)
	manager.connect("adapter_initialized", Callable(self, "_on_adapter_initialized"))
	manager.connect("device_discovered", Callable(self, "_on_device_discovered"))
	manager.connect("error_occurred", Callable(self, "_on_manager_error"))


func _wait(seconds: float) -> void:
	if is_instance_valid(host) and host.is_inside_tree():
		await host.get_tree().create_timer(seconds).timeout


func _now() -> float:
	return Time.get_ticks_msec() / 1000.0


func _on_adapter_initialized(success: bool, error: String) -> void:
	_adapter_ready = success
	_adapter_error = "" if success else (error if not error.is_empty() else "Bluetooth is unavailable.")


func _on_manager_error(message: String) -> void:
	_adapter_error = message


func _ensure_adapter() -> Dictionary:
	if manager == null:
		return {"ok": false, "error": "Bluetooth LE support is not loaded. Install the gdble addon in addons/gdble (it ships with this mod)."}
	if manager.is_initialized():
		_adapter_ready = true
		return {"ok": true}
	if not _adapter_waiting:
		_adapter_waiting = true
		manager.initialize()
	var deadline := _now() + 12.0
	while not _adapter_ready and _adapter_error.is_empty() and _now() < deadline:
		await _wait(0.1)
	_adapter_waiting = false
	if not _adapter_ready:
		return {"ok": false, "error": _adapter_error if not _adapter_error.is_empty() else "Bluetooth did not start. Check Bluetooth permissions for this app."}
	return {"ok": true}


func _on_device_discovered(info: Dictionary) -> void:
	var address_value := str(info.get("address", ""))
	if address_value.is_empty():
		return
	for index in range(_devices.size()):
		if str(_devices[index].get("address", "")) == address_value:
			_devices[index] = info
			return
	_devices.append(info)


func scan(timeout: float, show_all: bool) -> Dictionary:
	var ready: Dictionary = await _ensure_adapter()
	if not ready.ok:
		return {"ok": false, "error": ready.error, "devices": []}
	_devices.clear()
	manager.start_scan(maxf(2.0, timeout))
	await _wait(maxf(2.0, timeout) + 0.3)
	manager.stop_scan()
	var found: Array = []
	for info: Dictionary in _devices:
		var device_label := str(info.get("name", "Unknown"))
		if not show_all and not device_label.to_lower().contains("furby"):
			continue
		found.append({
			"address": str(info.get("address", "")),
			"name": device_label,
			"rssi": info.get("rssi", null),
		})
	found.sort_custom(func(a, b): return int(a.get("rssi", -999) if a.get("rssi") != null else -999) > int(b.get("rssi", -999) if b.get("rssi") != null else -999))
	return {"ok": true, "devices": found}


func _connect_device_signals() -> void:
	if device == null:
		return
	# BleDevice has its own is_connected() method, which shadows Object's signal
	# query. Track the bound handle instead and connect once per device object.
	var device_id: int = device.get_instance_id()
	if device_id == _bound_device_id:
		return
	_bound_device_id = device_id
	device.connect("connected", Callable(self, "_on_device_connected"))
	device.connect("disconnected", Callable(self, "_on_device_disconnected"))
	device.connect("connection_failed", Callable(self, "_on_device_connection_failed"))
	device.connect("services_discovered", Callable(self, "_on_services_discovered"))
	device.connect("characteristic_notified", Callable(self, "_on_characteristic_notified"))
	device.connect("characteristic_read", Callable(self, "_on_characteristic_read"))
	device.connect("operation_failed", Callable(self, "_on_operation_failed"))


func _on_device_connected() -> void:
	_device_connected = true
	_connect_settled = true


func _on_device_connection_failed(error: String) -> void:
	_device_connected = false
	_device_error = error
	_connect_settled = true


func _on_operation_failed(operation: String, error: String) -> void:
	if operation == "connect":
		_device_error = error
		_connect_settled = true
	if operation == "discover_services":
		_services_ready = true


func _on_device_disconnected() -> void:
	if _device_connected:
		_device_connected = false
		connected = false
		if not _manual_disconnect:
			s_disconnected.emit(false)


func _on_services_discovered(_services: Array) -> void:
	_services_ready = true


func _on_characteristic_notified(_char_uuid: String, data: PackedByteArray) -> void:
	_handle_packet(data)


func _on_characteristic_read(char_uuid: String, data: PackedByteArray) -> void:
	_read_results[Protocol.uuid_simple(char_uuid)] = data


func _handle_packet(packet: PackedByteArray) -> void:
	if packet.is_empty():
		return
	for waiter: Dictionary in _waiters:
		if bool(waiter.get("done", false)):
			continue
		var predicate: Callable = waiter.get("predicate")
		if predicate.is_valid() and bool(predicate.call(packet)):
			waiter["packet"] = packet
			waiter["done"] = true
	if int(packet[0]) == 0x21:
		var state := Protocol.parse_sensor_state(packet)
		if not state.is_empty():
			s_sensor_state.emit(state)


func _is_discovered(target: String) -> bool:
	var wanted := target.to_lower()
	for info: Dictionary in _devices:
		if str(info.get("address", "")).to_lower() == wanted:
			return true
	if manager != null:
		for info in manager.get_discovered_devices():
			if info is Dictionary and str(info.get("address", "")).to_lower() == wanted:
				return true
	return false


func connect_to(target_address: String, name: String) -> Dictionary:
	if connected:
		return {"ok": true}
	if target_address.strip_edges().is_empty():
		return {"ok": false, "error": "No Furby address was given. Scan first, then connect."}
	var ready: Dictionary = await _ensure_adapter()
	if not ready.ok:
		return {"ok": false, "error": ready.error}
	var wanted := target_address.strip_edges()
	# A fresh manager has not seen the device yet. Discover it on this manager
	# before opening the handle; CoreBluetooth cannot connect by UUID alone.
	if not _is_discovered(wanted):
		await scan(5.0, true)
	if not _is_discovered(wanted):
		await scan(3.0, true)
	_manual_disconnect = false
	_device_connected = false
	_device_error = ""
	_connect_settled = false
	_services_ready = false
	device = manager.get_or_create_device(wanted)
	if device == null:
		return {"ok": false, "error": "Could not open a Bluetooth connection to %s." % target_address}
	_connect_device_signals()
	device.connect_async()
	var deadline := _now() + 20.0
	while not _connect_settled and _now() < deadline:
		await _wait(0.1)
	if not _device_connected:
		var reason := _device_error if not _device_error.is_empty() else "timed out"
		return {"ok": false, "error": "Could not connect to Furby: %s" % reason}
	device.discover_services()
	deadline = _now() + 10.0
	while not _services_ready and _now() < deadline:
		await _wait(0.1)
	var service_uuid := Protocol.uuid_full(Protocol.FLUFF_SERVICE)
	device.subscribe_characteristic(service_uuid, Protocol.uuid_full(Protocol.GP_LISTEN))
	device.subscribe_characteristic(service_uuid, Protocol.uuid_full(Protocol.NORDIC_LISTEN))
	await _wait(0.5)
	connected = true
	address = target_address.strip_edges()
	device_name = name.strip_edges() if not name.strip_edges().is_empty() else "Furby"
	_last_write = _now()
	_start_keepalive()
	var firmware_text := await _read_text(Protocol.DEVICE_INFO_SERVICE, Protocol.FIRMWARE_REVISION)
	if not firmware_text.is_empty():
		firmware = firmware_text
	var gap_name := await _read_text(Protocol.GAP_SERVICE, Protocol.DEVICE_NAME)
	if gap_name.length() > 1:
		device_name = gap_name
	var model := await _read_text(Protocol.DEVICE_INFO_SERVICE, Protocol.MODEL_NUMBER)
	if model.length() > 1 and model.to_lower() != device_name.to_lower():
		device_name = model
	return {"ok": true}


func _read_text(service_uuid: String, characteristic_uuid: String) -> String:
	if device == null:
		return ""
	var key := Protocol.uuid_simple(characteristic_uuid)
	_read_results.erase(key)
	device.read_characteristic(Protocol.uuid_full(service_uuid), characteristic_uuid)
	var deadline := _now() + 4.0
	while not _read_results.has(key) and _now() < deadline:
		await _wait(0.05)
	if not _read_results.has(key):
		return ""
	var data: PackedByteArray = _read_results[key]
	_read_results.erase(key)
	return _strip_nul_space(data.get_string_from_utf8())


func _strip_nul_space(value: String) -> String:
	var text := value
	while not text.is_empty() and (text.unicode_at(0) == 0 or text.unicode_at(0) == 32):
		text = text.substr(1)
	while not text.is_empty() and (text.unicode_at(text.length() - 1) == 0 or text.unicode_at(text.length() - 1) == 32):
		text = text.substr(0, text.length() - 1)
	return text


func _write(data: PackedByteArray) -> Dictionary:
	if device == null or not connected:
		return {"ok": false, "error": "Furby is not connected"}
	device.write_characteristic(Protocol.uuid_full(Protocol.FLUFF_SERVICE), Protocol.uuid_full(Protocol.GP_WRITE), data, false)
	_last_write = _now()
	return {"ok": true}


func _request(payload: PackedByteArray, predicate: Callable, timeout: float) -> PackedByteArray:
	var waiter := {"predicate": predicate, "done": false, "packet": PackedByteArray()}
	_waiters.append(waiter)
	_write(payload)
	var deadline := _now() + timeout
	while not bool(waiter.done) and _now() < deadline:
		await _wait(0.03)
	var index := _waiters.find(waiter)
	if index >= 0:
		_waiters.remove_at(index)
	if not bool(waiter.done):
		return PackedByteArray()
	return waiter.packet


func _start_keepalive() -> void:
	if _keepalive == null:
		_keepalive = Timer.new()
		_keepalive.wait_time = 3.0
		_keepalive.autostart = false
		_keepalive.process_mode = Node.PROCESS_MODE_ALWAYS
		_keepalive.timeout.connect(_on_keepalive_tick)
		host.add_child(_keepalive)
	_keepalive.start()


func _on_keepalive_tick() -> void:
	if connected and _now() - _last_write >= 2.8:
		_write(Protocol.keepalive_packet())


func read_slots(timeout: float) -> Dictionary:
	if not connected:
		return {"ok": false, "error": "Connect to a Furby first", "slots": []}
	await _wait(0.8)
	var filled = null
	var active: Array = []
	for _attempt in range(2):
		var map_matcher := func(data: PackedByteArray) -> bool: return data.size() >= 1 and int(data[0]) == 0x72
		var map_packet: PackedByteArray = await _request(PackedByteArray([0x72]), map_matcher, 4.0)
		var parsed: Dictionary = Protocol.parse_slot_map(map_packet) if not map_packet.is_empty() else {}
		if not parsed.is_empty():
			filled = parsed.filled
			active = parsed.active
			break
		await _wait(0.7)
	if filled == null:
		filled = range(Protocol.DLC_SLOT_COUNT)
	if filled.is_empty():
		return {"ok": true, "slots": []}
	var ordered: Array = []
	for slot in filled:
		if slot in active:
			ordered.append(slot)
	for slot in filled:
		if not slot in active:
			ordered.append(slot)
	var rows: Array = []
	for slot in ordered:
		while _action_busy:
			await _wait(0.05)
		var wanted := int(slot)
		var slot_matcher := func(data: PackedByteArray) -> bool:
			return data.size() >= 2 and int(data[0]) == 0x73 and int(data[1]) == wanted
		var packet: PackedByteArray = await _request(PackedByteArray([0x73, wanted]), slot_matcher, timeout)
		if packet.is_empty():
			continue
		var parsed_slot := Protocol.parse_slot_info(packet)
		if not parsed_slot.is_empty():
			parsed_slot["active"] = wanted in active
			rows.append(parsed_slot)
		await _wait(0.1)
	rows.sort_custom(func(a, b): return int(a.slot) < int(b.slot))
	return {"ok": true, "slots": rows}


func play_action(action: Array, patience: float) -> Dictionary:
	if not connected:
		return {"ok": false, "error": "Furby is not connected"}
	while _action_busy:
		await _wait(0.05)
	_action_busy = true
	var result: Dictionary = await _play_action_inner(action, patience)
	_action_busy = false
	return result


func _play_action_inner(action: Array, patience: float) -> Dictionary:
	var deadline := _now() + maxf(2.0, patience)
	var matcher := func(data: PackedByteArray) -> bool:
		if data.size() < 2 or int(data[0]) != 0x20:
			return false
		return int(data[1]) in [7, 12, 15, 16, 17, 18]
	while _now() < deadline:
		var reply: PackedByteArray = await _request(Protocol.action_command(action), matcher, 1.2)
		if reply.is_empty():
			return {"ok": true, "result": "sent"}
		var code := int(reply[1])
		if code == 12:
			return {"ok": true, "result": "played"}
		if OUT_OF_RANGE.has(code):
			return {"ok": false, "error": "This Furby has no action with that %s" % OUT_OF_RANGE[code]}
		var remaining := deadline - _now()
		if remaining <= 0.0:
			return {"ok": true, "result": "silent"}
		await _wait_for_sequence_end(minf(remaining, 6.0))
		await _wait(0.15)
	return {"ok": true, "result": "silent"}


func _wait_for_sequence_end(timeout: float) -> void:
	var end_matcher := func(data: PackedByteArray) -> bool:
		return data.size() >= 2 and int(data[0]) == 0x20 and (int(data[1]) == 13 or int(data[1]) == 14)
	var waiter := {"predicate": end_matcher, "done": false, "packet": PackedByteArray()}
	_waiters.append(waiter)
	var deadline := _now() + timeout
	while not bool(waiter.done) and _now() < deadline:
		await _wait(0.04)
	var index := _waiters.find(waiter)
	if index >= 0:
		_waiters.remove_at(index)


func send_personality(index: int) -> Dictionary:
	if not connected:
		return {"ok": false, "error": "Furby is not connected"}
	while _action_busy:
		await _wait(0.05)
	_action_busy = true
	var result := _write(Protocol.personality_action(index))
	await _wait(0.08)
	_action_busy = false
	return result if not result.ok else {"ok": true}


func set_antenna_color(red: int, green: int, blue: int) -> Dictionary:
	if not connected:
		return {"ok": false, "error": "Furby is not connected"}
	return _write(PackedByteArray([0x14, clampi(red, 0, 255), clampi(green, 0, 255), clampi(blue, 0, 255)]))


func activate_slot(slot: int) -> Dictionary:
	if not connected:
		return {"ok": false, "error": "Furby is not connected"}
	if slot < 0 or slot >= Protocol.DLC_SLOT_COUNT:
		return {"ok": false, "error": "slot out of range"}
	_write(PackedByteArray([0x60, slot]))
	await _wait(1.8)
	_write(PackedByteArray([0x61]))
	await _wait(0.5)
	return {"ok": true}


func start_sensor_stream() -> Dictionary:
	return _write(Protocol.start_sensor_packet())


func stop_sensor_stream() -> Dictionary:
	return _write(Protocol.stop_sensor_packet())


func dispose() -> void:
	_manual_disconnect = true
	connected = false
	_device_connected = false
	if _keepalive != null:
		_keepalive.stop()
		_keepalive.queue_free()
		_keepalive = null
	if device != null:
		device.disconnect()
		device = null
	if manager != null:
		manager.queue_free()
		manager = null


func disconnect_link() -> void:
	_manual_disconnect = true
	if _keepalive != null:
		_keepalive.stop()
	connected = false
	_device_connected = false
	if device != null:
		device.disconnect()
	device = null
	s_disconnected.emit(true)
