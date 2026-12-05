extends Node
## Bridge service: owns one or more Furby links, the Grindworks observation
## loop, settings and the state the control panel shows.

const Protocol = preload("res://mods-unpacked/Meowmers45-FurbyConnectToontown/scripts/furby_protocol.gd")
const Reactions = preload("res://mods-unpacked/Meowmers45-FurbyConnectToontown/scripts/furby_reactions.gd")
const Settings = preload("res://mods-unpacked/Meowmers45-FurbyConnectToontown/scripts/furby_settings.gd")
const GameBridge = preload("res://mods-unpacked/Meowmers45-FurbyConnectToontown/scripts/furby_game.gd")
const DemoTransport = preload("res://mods-unpacked/Meowmers45-FurbyConnectToontown/scripts/furby_demo_transport.gd")
const BLETransport = preload("res://mods-unpacked/Meowmers45-FurbyConnectToontown/scripts/furby_ble_transport.gd")
const Keyboard = preload("res://mods-unpacked/Meowmers45-FurbyConnectToontown/scripts/furby_keyboard.gd")
const FurbyLink = preload("res://mods-unpacked/Meowmers45-FurbyConnectToontown/scripts/furby_link.gd")

const VERSION := "1.0.0"

signal s_state_changed

var settings
var game = null
var demo := false
var ble_available := false

var links: Array = []
var activity: Array = []
var last_events: Array = []
var last_reaction_at := 0.0
var last_reaction_label = null
var last_reaction_message = null

var player_visible := false
var _health_last = null
var _health_dead := false
var _health_low := false
var _health_full := false
var _species_seen := {}
var _pending_species = null
var _players_last := -1
var _battle_active := false
var _game_sig := ""
var _last_bean_source := -1

var _controller_link = null
var _controller_active := false
var _controller_direction := "neutral"
var _controller_error := ""
var _controller_tongue_down := false
var _keyboard = null

var _started := false
var _game_countdown := 0.0
var _queue: Array = []
var _queue_busy := false
var _no_dlc_warned := {}
var _subscribers: Array = []
var _auto_connect_done := false
var _activity_id := 0
var _reaction_cursor := 0
var _connection_seq := 0


func _ready() -> void:
	# Pausing the game must not stop the Furby keepalive or the panel polling.
	process_mode = Node.PROCESS_MODE_ALWAYS
	settings = Settings.load_config()
	game = GameBridge.new()
	game.name = "FurbyGameBridge"
	add_child(game)
	game.s_battle_started.connect(_on_battle_started)
	game.s_battle_ended.connect(_on_battle_ended)
	game.s_gag_used.connect(_on_gag_used)
	game.s_item_used.connect(_on_item_used)
	ble_available = ClassDB.class_exists("BluetoothManager")
	demo = bool(settings.demo_furby) or not ble_available
	_log("Furby backend: %s." % ("demo" if demo else "ble"))
	_started = true
	_startup()


func _startup() -> void:
	_log("Furby bridge started. Waiting for a Grindworks run.")
	broadcast()
	await get_tree().create_timer(0.45).timeout
	if demo:
		await connect_furby("", "")
	elif not settings.auto_connect_address.is_empty() and not _auto_connect_done:
		_auto_connect_done = true
		await connect_furby(settings.auto_connect_address, "")


func _process(delta: float) -> void:
	if not _started:
		return
	_game_countdown -= delta
	if _game_countdown <= 0.0:
		_game_countdown = 0.5
		_poll_game()
	if not _queue_busy and not _queue.is_empty():
		var entry: Dictionary = _queue.pop_front()
		_run_queued(entry)


func _now() -> float:
	return Time.get_unix_time_from_system()


func _fmt_number(value: int) -> String:
	var text := str(absi(value))
	var grouped := ""
	var count := 0
	for index in range(text.length() - 1, -1, -1):
		grouped = text[index] + grouped
		count += 1
		if count % 3 == 0 and index > 0:
			grouped = "," + grouped
	return ("-" if value < 0 else "") + grouped


func _fmt_signed(value: int) -> String:
	return ("+" if value >= 0 else "-") + _fmt_number(absi(value))


func _log(message: String, level: String = "info") -> void:
	_activity_id += 1
	activity.append({"id": _activity_id, "at": _now(), "level": level, "message": message})
	while activity.size() > 150:
		activity.pop_front()


func _record_event(kind: String, message: String) -> void:
	last_events.append({"kind": kind, "message": message, "at": _now()})
	while last_events.size() > 14:
		last_events.pop_front()


func subscribe(callback: Callable) -> void:
	if not _subscribers.has(callback):
		_subscribers.append(callback)


func unsubscribe(callback: Callable) -> void:
	_subscribers.erase(callback)


func broadcast() -> void:
	if not _started:
		return
	var state := snapshot()
	for callback: Callable in _subscribers.duplicate():
		if callback.is_valid():
			callback.call(state)
	s_state_changed.emit()


func _configured_backend_name() -> String:
	return "demo" if demo else "ble"


func _make_transport():
	if demo:
		var demo_transport := DemoTransport.new()
		demo_transport.setup(self)
		return demo_transport
	var transport := BLETransport.new()
	transport.setup(self)
	if not transport.is_available():
		demo = true
		_log("Bluetooth LE could not start, so the simulated Furby is being used.", "warning")
		var fallback := DemoTransport.new()
		fallback.setup(self)
		return fallback
	return transport


func _make_link(target_address: String, target_name: String):
	var link = FurbyLink.new()
	var transport = _make_transport()
	link.setup(transport, target_address, target_name)
	links.append(link)
	transport.s_disconnected.connect(_on_link_disconnected.bind(link))
	transport.s_sensor_state.connect(_on_link_sensor.bind(link))
	return link


func _connected_links() -> Array:
	var result: Array = []
	for link in links:
		if link.is_connected_to_furby():
			result.append(link)
	result.sort_custom(func(a, b): return int(a.order) < int(b.order))
	return result


func _primary_link():
	var connected := _connected_links()
	if not connected.is_empty():
		return connected[0]
	if not links.is_empty():
		return links[0]
	return null


func _resolve_link(address: String):
	var wanted := address.strip_edges()
	if wanted.is_empty():
		return _primary_link()
	for link in links:
		if link.display_address() == wanted or String(link.address) == wanted:
			return link
	return null


func _next_link():
	var targets := _connected_links()
	if targets.is_empty():
		return null
	var index := _reaction_cursor % targets.size()
	_reaction_cursor = (index + 1) % targets.size()
	return targets[index]


func _first_base_link():
	for link in _connected_links():
		if link.personality_applied == null or int(link.personality_applied) == 0:
			return link
	return null


func _next_demo_address() -> String:
	var number := 1
	while true:
		var candidate := "DEMO-FURBY" if number == 1 else "DEMO-FURBY-%d" % number
		var used := false
		for link in links:
			if link.display_address() == candidate:
				used = true
				break
		if not used:
			return candidate
		number += 1
	return "DEMO-FURBY"


func scan_devices(show_all: bool) -> Dictionary:
	var probe = _make_transport()
	var result: Dictionary = await probe.scan(8.0, show_all)
	if probe.has_method("dispose"):
		probe.dispose()
	if not result.ok:
		_log(String(result.get("error", "Bluetooth scan failed.")), "error")
		broadcast()
		return result
	var devices: Array = result.get("devices", [])
	if devices.is_empty():
		_log("No Furby found. Wake it, then try again.", "warning")
	else:
		_log("Found %d Bluetooth device(s) nearby." % devices.size())
	broadcast()
	return {"ok": true, "devices": devices}


func connect_furby(address: String, device_label: String) -> Dictionary:
	var target := address.strip_edges()
	if demo:
		if target.is_empty() or target.begins_with("DEMO-FURBY"):
			target = _next_demo_address()
	else:
		if target.is_empty():
			return {"ok": false, "error": "Scan for a Furby first, then connect."}
		for link in links:
			if link.display_address() == target:
				return {"ok": true}
	var link = _make_link(target, device_label)
	link.state = "connecting"
	_log("Connecting to %s over Bluetooth LE..." % target)
	broadcast()
	var result: Dictionary = await link.transport.connect_to(target, device_label)
	if not result.ok:
		link.state = "error"
		link.error = String(result.get("error", "Could not connect to Furby."))
		links.erase(link)
		link.dispose()
		_log(link.error, "error")
		broadcast()
		return {"ok": false, "error": link.error}
	link.state = "connected"
	link.order = _connection_seq
	_connection_seq += 1
	link.name = link.display_name()
	link.address = link.display_address()
	_log("Connected to %s." % link.display_name(), "success")
	broadcast()
	link.transport.set_antenna_color(80, 220, 190)
	await link.transport.play_action([34, 0, 0, 0], 2.0)
	_finish_connect(link)
	if settings.furby_controller and _controller_link == null:
		await _enable_controller_for(link, true)
	_deliver_pending_species(link)
	broadcast()
	return {"ok": true}


func _finish_connect(link) -> void:
	await get_tree().create_timer(0.6).timeout
	if not link.is_connected_to_furby():
		return
	_log("Reading %s DLC slots. The first replies can be slow." % link.display_name())
	broadcast()
	await refresh_dlc(link.display_address(), true)
	if link.is_connected_to_furby() and settings.personality_follow:
		var preview := personality_preview()
		if not preview.is_empty():
			await _apply_personality(link, int(preview.index), true)
	link.dlc_reading = false
	broadcast()


func disconnect_furby(address: String = "") -> Dictionary:
	if address.strip_edges().is_empty():
		await _disconnect_all()
	else:
		var link = _resolve_link(address)
		if link != null:
			await _disconnect_link(link)
	broadcast()
	return {"ok": true}


func _disconnect_all() -> void:
	for link in links.duplicate():
		await _disconnect_link(link)


func _disconnect_link(link) -> void:
	if _controller_link == link:
		await _disable_controller(false)
	var name: String = link.display_name()
	if link.transport != null:
		link.transport.disconnect_link()
	link.state = "disconnected"
	links.erase(link)
	link.dispose()
	_log("%s disconnected." % name)
	if settings.furby_controller and _controller_link == null:
		var remaining := _connected_links()
		if not remaining.is_empty():
			await _enable_controller_for(remaining[0], false)
	broadcast()


func _on_link_disconnected(manual: bool, link) -> void:
	if manual:
		return
	if link.state != "connected":
		return
	var name: String = link.display_name()
	link.state = "disconnected"
	link.error = "The Furby disconnected. Wake it and connect again."
	_log("%s disconnected. Wake it and connect again." % name, "warning")
	if _controller_link == link:
		_release_controller_keys()
		_controller_link = null
		_controller_active = false
	links.erase(link)
	link.dispose()
	if settings.furby_controller and _controller_link == null:
		var remaining := _connected_links()
		if not remaining.is_empty():
			_enable_controller_for(remaining[0], false)
	broadcast()

func refresh_dlc(address: String = "", announce: bool = true) -> Dictionary:
	var link = _resolve_link(address)
	if link == null or not link.is_connected_to_furby():
		return {"ok": false, "error": "Connect to a Furby first."}
	if link.dlc_reading:
		return {"ok": false, "error": "The bridge is already reading DLC slots. Give it a moment."}
	link.dlc_reading = true
	broadcast()
	var result: Dictionary = await link.transport.read_slots(15.0)
	link.dlc_reading = false
	if not result.ok:
		link.error = "Could not read DLC slots: %s" % String(result.get("error", "unknown error"))
		_log("%s: %s" % [link.display_name(), link.error], "warning")
		broadcast()
		return {"ok": false, "error": link.error}
	link.slots = result.get("slots", [])
	link.error = ""
	var swap: Dictionary = link.swapofwa_slot()
	var key: String = link.display_address()
	if not link.slots.is_empty() and swap.is_empty():
		if announce or not _no_dlc_warned.has(key):
			_log("%s: SWAPOFWA.DLC was not found. Personality switching is locked for this Furby." % link.display_name(), "warning")
		_no_dlc_warned[key] = true
	elif link.slots.is_empty():
		if announce:
			_log("%s did not report any DLC slots. It may still be busy; try Refresh DLC in a moment." % link.display_name(), "warning")
		_no_dlc_warned.erase(key)
	else:
		var state := "active" if bool(swap.active) else "installed but inactive"
		if announce:
			_log("%s: SWAPOFWA.DLC found in slot %d (%s)." % [link.display_name(), int(swap.slot), state], "success")
		_no_dlc_warned.erase(key)
	broadcast()
	return {"ok": true, "slots": link.slots}


func activate_dlc(address: String, slot: int) -> Dictionary:
	var link = _resolve_link(address)
	if link == null or not link.is_connected_to_furby():
		return {"ok": false, "error": "Connect to a Furby first."}
	var target: Dictionary = link.find_slot(slot)
	if target.is_empty():
		await refresh_dlc(link.display_address(), false)
		target = link.find_slot(slot)
	if target.is_empty():
		return {"ok": false, "error": "No DLC was reported in slot %d." % slot}
	_log("Activating %s in slot %d on %s. The Furby may restart its audio." % [str(target.name), slot, link.display_name()])
	broadcast()
	var result: Dictionary = await link.transport.activate_slot(slot)
	if not result.ok:
		_log("Could not activate slot %d on %s: %s" % [slot, link.display_name(), String(result.get("error", "unknown error"))], "error")
		broadcast()
		return result
	await get_tree().create_timer(1.0).timeout
	await refresh_dlc(link.display_address(), false)
	_log("%s is now the active DLC on %s." % [str(target.name), link.display_name()], "success")
	broadcast()
	return {"ok": true}


func personality_preview() -> Dictionary:
	if game == null or not game.linked:
		return {}
	return Protocol.personality_for_value(int(game.jellybeans), settings.personality_mapping, settings.personality_cycle_size)


func _apply_current_personality(force: bool) -> bool:
	var preview := personality_preview()
	if preview.is_empty():
		return false
	var changed := false
	for link in _connected_links():
		if link.swapofwa_slot().is_empty():
			continue
		if await _apply_personality(link, int(preview.index), force):
			changed = true
	return changed


func _apply_personality(link, index: int, force: bool = false) -> bool:
	if not force and not settings.personality_follow:
		return false
	if link == null or not link.is_connected_to_furby():
		return false
	if link.swapofwa_slot().is_empty():
		var key: String = link.display_address()
		if not _no_dlc_warned.has(key):
			_log("%s: personality follow is on, but SWAPOFWA.DLC is not installed." % link.display_name(), "warning")
			_no_dlc_warned[key] = true
		return false
	if not force and link.personality_applied != null and int(link.personality_applied) == index:
		return false
	var info := Protocol.personality_by_index(index)
	if info.is_empty():
		return false
	var result: Dictionary = await link.transport.send_personality(index)
	if not result.ok:
		_log("Could not switch %s personality: %s" % [link.display_name(), String(result.get("error", "unknown error"))], "error")
		broadcast()
		return false
	var previous = link.personality_applied
	link.personality_applied = index
	link.personality_applied_at = _now()
	if index != 0:
		_pending_species = null
		if previous == null or int(previous) == 0:
			_log("%s is no longer Base; species easter eggs are paused there." % link.display_name(), "info")
	var detail := ""
	if game != null and game.linked:
		detail = "%s personality set to %s %s (73/0/0/%d) for %d jellybeans." % [link.display_name(), str(info.emoji), str(info.name), index, int(game.jellybeans)]
	else:
		detail = "%s personality set to %s %s (73/0/0/%d)." % [link.display_name(), str(info.emoji), str(info.name), index]
	_log(detail, "action")
	_record_event("personality", "%s personality applied to %s" % [str(info.name), link.display_name()])
	broadcast()
	return true


func test_personality(address: String, index: int) -> Dictionary:
	var link = _resolve_link(address)
	if link == null or not link.is_connected_to_furby():
		return {"ok": false, "error": "Connect to a Furby first."}
	if link.swapofwa_slot().is_empty():
		return {"ok": false, "error": "SWAPOFWA.DLC must be installed before personalities can change."}
	if index < 0 or index > 6:
		return {"ok": false, "error": "Personality index must be 0-6."}
	var info := Protocol.personality_by_index(index)
	_log("Testing %s personality (73/0/0/%d) on %s..." % [str(info.name), index, link.display_name()])
	broadcast()
	var result: Dictionary = await link.transport.send_personality(index)
	if not result.ok:
		_log("Personality test on %s failed: %s" % [link.display_name(), String(result.get("error", "unknown error"))], "error")
		broadcast()
		return {"ok": false, "error": String(result.get("error", "Personality test failed."))}
	var previous = link.personality_applied
	link.personality_applied = index
	link.personality_applied_at = _now()
	if index != 0:
		_pending_species = null
		if previous == null or int(previous) == 0:
			_log("%s is no longer Base; species easter eggs are paused there." % link.display_name(), "info")
	_log("%s %s personality sent to %s." % [str(info.emoji), str(info.name), link.display_name()], "action")
	_record_event("personality", "%s personality sent manually to %s" % [str(info.name), link.display_name()])
	broadcast()
	return {"ok": true}


func test_action(address: String, parts: Array) -> Dictionary:
	var link = _resolve_link(address)
	if link == null or not link.is_connected_to_furby():
		return {"ok": false, "error": "Connect to a Furby first."}
	if parts.size() != 4:
		return {"ok": false, "error": "An action needs exactly four bytes."}
	var action: Array = []
	for part in parts:
		if not (part is int or part is float) or int(part) < 0 or int(part) > 255:
			return {"ok": false, "error": "Action bytes must be 0-255."}
		action.append(int(part))
	var result: Dictionary = await link.transport.play_action(action, 6.0)
	if not result.ok:
		_log("Action %s on %s failed: %s" % [Protocol.action_label(action), link.display_name(), String(result.get("error", "unknown error"))], "error")
		broadcast()
		return result
	_log("Test action %s on %s: %s." % [Protocol.action_label(action), link.display_name(), String(result.get("result", "sent"))], "action")
	broadcast()
	return result


func test_reaction(key: String, address: String = "") -> Dictionary:
	var event := Reactions.event(key)
	if event.is_empty():
		return {"ok": false, "error": "Unknown reaction event: %s" % key}
	var link = _resolve_link(address) if not address.strip_edges().is_empty() else _next_link()
	if link == null or not link.is_connected_to_furby():
		return {"ok": false, "error": "Connect to a Furby first."}
	var code = settings.reaction_actions.get(key, event.default)
	var result: Dictionary = await link.transport.play_action(code, 6.0)
	if not result.ok:
		_log("Reaction test on %s failed: %s" % [link.display_name(), String(result.get("error", "unknown error"))], "error")
		broadcast()
		return result
	_log("Test reaction %s on %s (%s): %s." % [str(event.label), link.display_name(), link.display_address(), String(result.get("result", "sent"))], "action")
	broadcast()
	return result


func reset_reactions() -> Dictionary:
	await update_settings({"reaction_actions": Reactions.default_reaction_actions()})
	_log("Reaction choices reset to the defaults.")
	broadcast()
	return {"ok": true}


func clear_activity() -> Dictionary:
	activity.clear()
	_log("Activity cleared.")
	broadcast()
	return {"ok": true}


func update_settings(patch: Dictionary) -> Dictionary:
	var previous = settings
	var updated = previous.patched(patch)
	if updated == null:
		return {"ok": false, "error": "Invalid setting."}
	settings = updated
	var saved: String = settings.save_config()
	if saved.is_empty():
		_log("Could not save settings to %s." % Settings.config_path(), "warning")
	if updated.paused != previous.paused:
		_log("Reactions paused." if updated.paused else "Reactions resumed.")
	if updated.personality_follow != previous.personality_follow:
		_log("Personality follow enabled." if updated.personality_follow else "Personality follow paused.", "success" if updated.personality_follow else "info")
	if updated.personality_mapping != previous.personality_mapping:
		_log("Personality mapping set to %s." % updated.personality_mapping)
	if updated.personality_cycle_size != previous.personality_cycle_size:
		_log("Personality cycle set to every %d jellybeans." % updated.personality_cycle_size)
	if updated.demo_furby != previous.demo_furby:
		await _switch_backend()
	if updated.furby_controller != previous.furby_controller:
		if updated.furby_controller:
			var connected := _connected_links()
			if not connected.is_empty():
				await _enable_controller_for(connected[0], true)
		else:
			await _disable_controller(true)
	if updated.reaction_actions != previous.reaction_actions:
		_log("Reaction choices saved.")
	if updated.personality_follow and (not previous.personality_follow or updated.personality_mapping != previous.personality_mapping or updated.personality_cycle_size != previous.personality_cycle_size):
		_apply_current_personality(true)
	broadcast()
	return {"ok": true, "settings": settings.to_dict()}


func _switch_backend() -> void:
	await _disconnect_all()
	ble_available = ClassDB.class_exists("BluetoothManager")
	demo = bool(settings.demo_furby) or not ble_available
	_log("Furby backend: %s." % _configured_backend_name())
	if demo:
		await connect_furby("", "")


func _reset_game_tracking() -> void:
	_health_last = null
	_health_dead = false
	_health_low = false
	_health_full = false
	_players_last = -1
	_battle_active = false
	_game_sig = ""
	_last_bean_source = -1


func _enable_controller_for(link, announce: bool) -> void:
	if not settings.furby_controller or link == null or not link.is_connected_to_furby():
		return
	if _keyboard == null:
		_keyboard = Keyboard.new()
		_keyboard.setup(self)
	if not _keyboard.available():
		_controller_error = _keyboard.error if not _keyboard.error.is_empty() else "Keyboard control unavailable."
		_controller_active = false
		if announce:
			_log(_controller_error, "warning")
		return
	if _controller_link != null and _controller_link != link:
		await _disable_controller(false)
	if not _controller_active:
		var result: Dictionary = await link.transport.start_sensor_stream()
		if not result.ok:
			_controller_error = "Could not start antenna sensor stream on %s: %s" % [link.display_name(), String(result.get("error", "unknown error"))]
			_controller_active = false
			if announce:
				_log(_controller_error, "warning")
			return
	_controller_link = link
	_controller_active = true
	_controller_tongue_down = true
	_controller_error = ""
	if announce:
		_log("Antenna controller enabled on %s. The antenna joystick now moves your Toon." % link.display_name(), "success")


func _disable_controller(announce: bool) -> void:
	_release_controller_keys()
	var old_link = _controller_link
	if _controller_active and old_link != null and old_link.is_connected_to_furby():
		await old_link.transport.stop_sensor_stream()
	var was_active := _controller_active
	_controller_link = null
	_controller_active = false
	_controller_direction = "neutral"
	if announce and was_active:
		_log("Antenna controller disabled.")


func _release_controller_keys() -> void:
	if _keyboard != null:
		_keyboard.release_all()
	_controller_direction = "neutral"
	_controller_tongue_down = false


func _on_link_sensor(state: Dictionary, link) -> void:
	if link != _controller_link:
		return
	var tongue_pressed := bool(state.get("tongue_pushed", false))
	if tongue_pressed and not _controller_tongue_down and _controller_active and settings.furby_controller and link.is_connected_to_furby() and DisplayServer.window_is_focused():
		if _keyboard != null:
			_keyboard.tap_jump()
	_controller_tongue_down = tongue_pressed
	if not _controller_active or not settings.furby_controller:
		return
	if not link.is_connected_to_furby() or not DisplayServer.window_is_focused():
		_release_controller_keys()
		return
	if _keyboard == null or not _keyboard.available():
		return
	_keyboard.hold(Protocol.sensor_directions(state))
	var label := Protocol.sensor_label(state)
	if label != _controller_direction:
		_controller_direction = label
		broadcast()

func _poll_game() -> void:
	if game == null:
		return
	var state: Dictionary = game.get_state()
	var now_visible := bool(state.get("linked", false))
	var was_visible := player_visible
	player_visible = now_visible
	if now_visible and not was_visible:
		_reset_game_tracking()
		_players_last = int(state.players)
		if str(state.floor).is_empty():
			_log("Game linked: %s the %s." % [str(state.name), str(state.species)], "success")
		else:
			_log("Game linked: %s the %s in %s." % [str(state.name), str(state.species), str(state.floor)], "success")
		_handle_health(int(state.laff_current), int(state.laff_max))
		_maybe_species(state)
		broadcast()
		return
	if not now_visible and was_visible:
		_log("Game link lost.", "warning")
		_reset_game_tracking()
		_species_seen.clear()
		_pending_species = null
		broadcast()
		return
	if not now_visible:
		return
	_handle_population(state)
	_handle_health(int(state.laff_current), int(state.laff_max))
	_maybe_species(state)
	_handle_personality_source(int(state.get("jellybeans", 0)))
	_broadcast_game_changes(state)


func _handle_personality_source(source: int) -> void:
	if source == _last_bean_source:
		return
	_last_bean_source = source
	if not settings.personality_follow:
		return
	var preview := personality_preview()
	if preview.is_empty():
		return
	for link in _connected_links():
		if link.swapofwa_slot().is_empty():
			continue
		if link.personality_applied != null and int(link.personality_applied) == int(preview.index):
			continue
		_apply_personality(link, int(preview.index), false)


func _broadcast_game_changes(state: Dictionary) -> void:
	var signature := "%s|%d|%d|%d|%s|%s|%d|%s" % [
		str(state.get("linked", false)),
		int(state.get("laff_current", 0)),
		int(state.get("laff_max", 0)),
		int(state.get("jellybeans", 0)),
		str(state.get("floor", "")),
		str(state.get("in_battle", false)),
		int(state.get("players", 1)),
		str(state.get("species_key", "")),
	]
	if signature == _game_sig:
		return
	_game_sig = signature
	broadcast()


func _handle_population(state: Dictionary) -> void:
	var count := int(state.players)
	if _players_last < 0:
		_players_last = count
		return
	var change := count - _players_last
	_players_last = count
	if change == 0 or absi(change) < int(settings.population_threshold) or not settings.react_to_population:
		return
	var key := "population_up" if change > 0 else "population_down"
	var message := "%s Toon(s), %d in session" % [_fmt_signed(change), count]
	if _queue_reaction(key, message, 0.0, true):
		_log("Session Toons %s to %d." % [_fmt_signed(change), count], "success" if change > 0 else "warning")


func _handle_health(current: int, maximum: int) -> void:
	if maximum <= 0:
		return
	if _health_last == null:
		_health_last = current
		_health_dead = current <= 0
		_health_low = current > 0 and current * 4 < maximum
		_health_full = current >= maximum
		if current <= 0:
			_queue_zero_health_sequence(current, maximum)
			_health_dead = true
		return
	var previous := int(_health_last)
	if current <= 0:
		if not _health_dead:
			_queue_zero_health_sequence(current, maximum)
			_health_dead = true
		_health_low = true
		_health_full = false
		_health_last = current
		return
	_health_dead = false
	if current * 4 < maximum:
		if not _health_low:
			_queue_reaction("health_low", "laff %d/%d" % [current, maximum])
			_health_low = true
	else:
		_health_low = false
	var became_full := current >= maximum and previous < maximum
	if current >= maximum:
		if not _health_full:
			_queue_reaction("health_full", "laff %d/%d" % [current, maximum])
			_health_full = true
	else:
		_health_full = false
	if not became_full and current * 4 > maximum * 3 and previous * 4 <= maximum * 3:
		_queue_reaction("health_high", "laff %d/%d" % [current, maximum])
	if current - previous >= 30:
		_queue_reaction("health_gain", "laff %d -> %d/%d" % [previous, current, maximum])
	_health_last = current


func _queue_zero_health_sequence(current: int, maximum: int) -> void:
	if _queue_reaction("health_zero", "laff %d/%d" % [current, maximum], 5.0):
		_queue_reaction("health_zero_followup", "five seconds later")


func _maybe_species(state: Dictionary) -> void:
	if settings.paused:
		return
	var base_link = _first_base_link()
	if base_link == null:
		_pending_species = null
		return
	var species_key := str(state.get("species_key", ""))
	if species_key.is_empty():
		return
	var key := "species_other"
	if species_key == "mouse":
		key = "species_mouse"
	elif species_key == "cat":
		key = "species_cat"
	var identity := str(state.get("name", "")) + "|" + species_key
	if _species_seen.has(identity):
		return
	var message := "%s Toon detected" % str(state.get("species", "Unknown"))
	if _queue_reaction(key, message):
		_species_seen[identity] = true
		_pending_species = null
		_log("Species reaction: %s Toon detected, queued." % str(state.get("species", "")), "action")
	elif _pending_species == null or str(_pending_species.get("key", "")) != key:
		_pending_species = {"key": key, "identity": identity, "message": message}
		_log("Species reaction waiting: %s Toon detected. Connect a Furby to hear it." % str(state.get("species", "")), "info")


func _link_species_enabled(link) -> bool:
	return link != null and (link.personality_applied == null or int(link.personality_applied) == 0)


func _deliver_pending_species(link) -> void:
	if _pending_species == null or link == null or not link.is_connected_to_furby():
		return
	if not _link_species_enabled(link):
		return
	var key := str(_pending_species.get("key", ""))
	var message := str(_pending_species.get("message", ""))
	if _queue_reaction(key, message, 0.0, false, link.display_address()):
		_species_seen[str(_pending_species.get("identity", ""))] = true
		_pending_species = null
		_log("Easter egg: %s queued on %s." % [key.replace("species_", ""), link.display_name()], "action")


func _on_battle_started() -> void:
	_battle_active = true
	if not settings.react_to_battles:
		return
	var where := "a Cog battle"
	if game != null and not str(game.floor_name).is_empty():
		where = "%s battle" % str(game.floor_name)
	if _queue_reaction("battle_start", where, 0.0, true):
		_log("Cog battle started: %s." % where, "warning")


func _on_battle_ended() -> void:
	_battle_active = false
	if _queue_reaction("battle_end", "the Cog battle ended"):
		_log("Cog battle ended.", "success")


func _on_gag_used(action) -> void:
	var label := "a Gag"
	if action != null and not str(action.action_name).is_empty():
		label = str(action.action_name)
	_queue_reaction("gag_used", "used %s" % label)


func _on_item_used(item) -> void:
	var label := "an item"
	if item != null and not str(item.item_name).is_empty():
		label = str(item.item_name)
	_queue_reaction("item_used", "used %s" % label)


func _queue_reaction(key: String, message: String, delay_after: float = 0.0, respect_cooldown: bool = false, target_address: String = "") -> bool:
	if settings.paused or _connected_links().is_empty():
		return false
	var event := Reactions.event(key)
	if event.is_empty():
		return false
	var now := _now()
	if respect_cooldown and now - last_reaction_at < float(settings.reaction_cooldown):
		return false
	while _queue.size() >= 24:
		_queue.pop_front()
	_queue.append({"key": key, "message": message, "delay_after": maxf(0.0, delay_after), "address": target_address})
	last_reaction_at = now
	last_reaction_label = str(event.label)
	last_reaction_message = message
	return true


func _run_queued(entry: Dictionary) -> void:
	_queue_busy = true
	var key := str(entry.get("key", ""))
	var message := str(entry.get("message", ""))
	var delay_after := float(entry.get("delay_after", 0.0))
	var target_address := str(entry.get("address", ""))
	if settings.paused:
		_queue_busy = false
		return
	var target = _resolve_link(target_address)
	if target == null or not target.is_connected_to_furby():
		target = _next_link()
	if target == null:
		_queue_busy = false
		return
	if key.begins_with("species_") and not _link_species_enabled(target):
		_queue_busy = false
		return
	var event := Reactions.event(key)
	if not event.is_empty():
		var selected = settings.reaction_actions.get(key, event.default)
		var action: Array = []
		for part in selected:
			action.append(int(part))
		if key == "gag_used" and selected == event.default:
			var choices: Array = Reactions.GAG_RANDOM_ACTIONS
			var random_action: Array = choices[randi_range(0, choices.size() - 1)]
			action.clear()
			for part in random_action:
				action.append(int(part))
		var result: Dictionary = await target.transport.play_action(action, 8.0)
		if result.ok:
			_log("Reaction on %s (%s): %s — %s [%s] (%s)." % [target.display_name(), target.display_address(), str(event.label), message, Protocol.action_label(action), str(result.get("result", "sent"))], "action")
			_record_event(key, message)
		else:
			_log("Reaction on %s failed: %s" % [target.display_name(), String(result.get("error", "unknown error"))], "warning")
		if delay_after > 0.0:
			await get_tree().create_timer(delay_after).timeout
	_queue_busy = false
	broadcast()


func snapshot() -> Dictionary:
	var furbies: Array = []
	for link in links:
		furbies.append(link.snapshot())
	var primary = _primary_link()
	var primary_snapshot: Dictionary = primary.snapshot() if primary != null else _empty_furby_snapshot()
	var preview := personality_preview()
	var primary_personality: Dictionary = primary.personality_snapshot() if primary != null else {"available": false, "slot": null, "active": false, "applied": null, "applied_at": null}
	var applied = primary_personality.get("applied")
	var game_state: Dictionary = game.get_state() if game != null else {}
	return {
		"app": {
			"version": VERSION,
			"demo": demo,
			"backend": _configured_backend_name(),
			"ble_available": ble_available,
			"now": _now(),
			"config_path": ProjectSettings.globalize_path(Settings.config_path()),
		},
		"furby": primary_snapshot,
		"furbies": furbies,
		"game": game_state,
		"controller": {
			"enabled": settings.furby_controller,
			"active": _controller_active,
			"direction": _controller_direction,
			"error": _controller_error if not _controller_error.is_empty() else null,
			"name": _controller_link.display_name() if _controller_link != null else null,
		},
		"settings": settings.to_dict(),
		"personality": {
			"available": bool(primary_snapshot.get("swapofwa", {}).get("found", false)),
			"enabled": settings.personality_follow,
			"mapping": settings.personality_mapping,
			"cycle_size": settings.personality_cycle_size,
			"preview": _personality_ui(preview, true) if not preview.is_empty() else null,
			"applied": applied,
			"applied_at": primary_personality.get("applied_at"),
			"switch_slot": primary_personality.get("slot"),
			"switch_active": bool(primary_personality.get("active", false)),
			"source": int(game_state.get("jellybeans", 0)),
		},
		"reaction": {
			"last_at": last_reaction_at if last_reaction_at > 0.0 else null,
			"label": last_reaction_label,
			"message": last_reaction_message,
		},
		"reactions": {
			"events": Reactions.REACTION_EVENTS,
			"selected": settings.reaction_actions,
		},
		"events": last_events,
		"activity": activity,
	}


func _empty_furby_snapshot() -> Dictionary:
	return {
		"address": "", "name": "Furby", "state": "disconnected", "connected": false,
		"firmware": "", "error": "", "order": -1, "dlc_reading": false, "slots": [],
		"swapofwa": {"found": false, "slot": null, "active": false, "name": null},
		"personality": {"available": false, "slot": null, "active": false, "applied": null, "applied_at": null},
	}


func _personality_ui(info: Dictionary, with_blurb: bool) -> Dictionary:
	var result := {
		"index": int(info.get("index", 0)),
		"key": str(info.get("key", "")),
		"name": str(info.get("name", "")),
		"emoji": str(info.get("emoji", "")),
		"color": str(info.get("color", "")),
	}
	if with_blurb:
		result["blurb"] = str(info.get("blurb", ""))
	return result
