extends Node
## Bridge service: owns the Furby link, the Grindworks observation loop,
## settings and the state the control panel shows.

const Protocol = preload("res://mods-unpacked/Meowmers45-FurbyConnectToontown/scripts/furby_protocol.gd")
const Reactions = preload("res://mods-unpacked/Meowmers45-FurbyConnectToontown/scripts/furby_reactions.gd")
const Settings = preload("res://mods-unpacked/Meowmers45-FurbyConnectToontown/scripts/furby_settings.gd")
const GameBridge = preload("res://mods-unpacked/Meowmers45-FurbyConnectToontown/scripts/furby_game.gd")
const DemoTransport = preload("res://mods-unpacked/Meowmers45-FurbyConnectToontown/scripts/furby_demo_transport.gd")
const BLETransport = preload("res://mods-unpacked/Meowmers45-FurbyConnectToontown/scripts/furby_ble_transport.gd")
const Keyboard = preload("res://mods-unpacked/Meowmers45-FurbyConnectToontown/scripts/furby_keyboard.gd")

const VERSION := "1.0.0"

signal s_state_changed

var settings
var transport = null
var game = null
var demo := false
var ble_available := false

var connection := "disconnected"
var furby_error := ""
var slots: Array = []
var dlc_reading := false
var personality_last_applied = null
var personality_applied_at := -1.0
var last_reaction_at := 0.0
var last_reaction_label = null
var last_reaction_message = null

var activity: Array = []
var last_events: Array = []
var _activity_id := 0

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

var _controller_active := false
var _controller_direction := "neutral"
var _controller_error := ""
var _controller_tongue_down := false
var _keyboard = null

var _started := false
var _game_countdown := 0.0
var _queue: Array = []
var _queue_busy := false
var _dlc_busy := false
var _no_dlc_warned := false
var _subscribers: Array = []
var _auto_connect_done := false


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
	_load_transport()
	_started = true
	_startup()


func _startup() -> void:
	_log("Furby bridge started. Waiting for a Grindworks run.")
	broadcast()
	await get_tree().create_timer(0.45).timeout
	if demo:
		await connect_furby("DEMO-FURBY", "Furby (demo)")
	elif not settings.auto_connect_address.is_empty() and not _auto_connect_done:
		_auto_connect_done = true
		await get_tree().create_timer(0.55).timeout
		await connect_furby(settings.auto_connect_address, "")


func _load_transport() -> void:
	ble_available = ClassDB.class_exists("BluetoothManager")
	demo = bool(settings.demo_furby) or not ble_available
	if transport != null:
		if transport.has_method("dispose"):
			transport.dispose()
		transport = null
	if demo:
		transport = DemoTransport.new()
		transport.setup(self)
		if not settings.demo_furby:
			_log("Bluetooth LE support was not found, so the simulated Furby is being used. Install the gdble addon to use hardware.", "warning")
	else:
		transport = BLETransport.new()
		transport.setup(self)
		if not transport.is_available():
			demo = true
			transport = DemoTransport.new()
			transport.setup(self)
			_log("Bluetooth LE could not start, so the simulated Furby is being used.", "warning")
	transport.s_disconnected.connect(_on_transport_disconnected)
	transport.s_sensor_state.connect(_on_sensor_state)
	_log("Furby backend: %s." % transport.backend_name())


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


func swapofwa_slot() -> Dictionary:
	for slot: Dictionary in slots:
		if bool(slot.get("swapofwa", false)):
			return slot
	return {}


func species_eggs_enabled() -> bool:
	return personality_last_applied == null or int(personality_last_applied) == 0


func personality_preview() -> Dictionary:
	if game == null or not game.linked:
		return {}
	return Protocol.personality_for_value(int(game.jellybeans), settings.personality_mapping, settings.personality_cycle_size)


func _on_transport_disconnected(manual: bool) -> void:
	if manual:
		return
	if connection != "connected":
		return
	connection = "disconnected"
	slots = []
	personality_last_applied = null
	_release_controller_keys()
	_controller_active = false
	furby_error = "The Furby disconnected. Wake it and connect again."
	_log(furby_error, "warning")
	broadcast()


func scan_devices(show_all: bool) -> Dictionary:
	if connection == "connected":
		return {"ok": false, "error": "Disconnect from your Furby before scanning again.", "devices": []}
	var result: Dictionary = await transport.scan(8.0, show_all)
	if not result.ok:
		furby_error = str(result.get("error", "Bluetooth scan failed."))
		_log(furby_error, "error")
		broadcast()
		return result
	furby_error = ""
	var devices: Array = result.get("devices", [])
	if devices.is_empty():
		_log("No Furby found. Wake it, then try again.", "warning")
	else:
		_log("Found %d Bluetooth device(s) nearby." % devices.size())
	broadcast()
	return {"ok": true, "devices": devices}


func connect_furby(address: String, device_label: String) -> Dictionary:
	if connection == "connected" and transport.connected:
		return {"ok": true}
	connection = "connecting"
	furby_error = ""
	_log("Connecting to Furby over Bluetooth LE...")
	broadcast()
	var result: Dictionary = await transport.connect_to(address, device_label)
	if not result.ok:
		connection = "error"
		furby_error = str(result.get("error", "Could not connect to Furby."))
		_log(furby_error, "error")
		broadcast()
		return {"ok": false, "error": furby_error}
	connection = "connected"
	personality_last_applied = null
	_no_dlc_warned = false
	dlc_reading = true
	_log("Connected to %s." % transport.device_name, "success")
	broadcast()
	transport.set_antenna_color(80, 220, 190)
	await transport.play_action([34, 0, 0, 0], 2.0)
	if settings.furby_controller:
		await _enable_controller(true)
	_finish_connect()
	_deliver_pending_species()
	broadcast()
	return {"ok": true}


func _finish_connect() -> void:
	await get_tree().create_timer(0.6).timeout
	if connection != "connected":
		dlc_reading = false
		return
	_log("Reading the Furby DLC slots. The first replies can be slow.")
	broadcast()
	await refresh_dlc(true)
	if connection == "connected" and settings.personality_follow:
		await _apply_current_personality(true)
	dlc_reading = false
	broadcast()


func disconnect_furby() -> Dictionary:
	await _disable_controller(false)
	if transport != null:
		transport.disconnect_link()
	connection = "disconnected"
	furby_error = ""
	slots = []
	dlc_reading = false
	personality_last_applied = null
	_log("Furby disconnected.")
	broadcast()
	return {"ok": true}


func refresh_dlc(announce: bool) -> Dictionary:
	if connection != "connected":
		return {"ok": false, "error": "Connect to a Furby first."}
	if _dlc_busy:
		return {"ok": false, "error": "The bridge is already reading DLC slots. Give it a moment."}
	_dlc_busy = true
	dlc_reading = true
	broadcast()
	var result: Dictionary = await transport.read_slots(15.0)
	dlc_reading = false
	if not result.ok:
		_dlc_busy = false
		furby_error = "Could not read DLC slots: %s" % str(result.get("error", "unknown error"))
		_log(furby_error, "warning")
		broadcast()
		return {"ok": false, "error": furby_error}
	slots = result.get("slots", [])
	furby_error = ""
	var swap := swapofwa_slot()
	if not slots.is_empty() and swap.is_empty():
		if announce or not _no_dlc_warned:
			_log("SWAPOFWA.DLC was not found. Personality switching is locked until that DLC is installed on the Furby.", "warning")
		_no_dlc_warned = true
	elif slots.is_empty():
		if announce:
			_log("The Furby did not report any DLC slots. It may still be busy; try Refresh DLC in a moment.", "warning")
		_no_dlc_warned = false
	elif not swap.is_empty():
		var state := "active" if bool(swap.active) else "installed but inactive"
		if announce:
			_log("SWAPOFWA.DLC found in slot %d (%s)." % [int(swap.slot), state], "success")
	_dlc_busy = false
	broadcast()
	return {"ok": true, "slots": slots}


func activate_dlc(slot: int) -> Dictionary:
	if connection != "connected":
		return {"ok": false, "error": "Connect to a Furby first."}
	var target := _find_slot(slot)
	if target.is_empty():
		await refresh_dlc(false)
		target = _find_slot(slot)
	if target.is_empty():
		return {"ok": false, "error": "No DLC was reported in slot %d." % slot}
	_log("Activating %s in slot %d. The Furby may restart its audio." % [str(target.name), slot])
	broadcast()
	var result: Dictionary = await transport.activate_slot(slot)
	if not result.ok:
		_log("Could not activate slot %d: %s" % [slot, str(result.get("error", "unknown error"))], "error")
		broadcast()
		return result
	await get_tree().create_timer(1.0).timeout
	await refresh_dlc(false)
	_log("%s is now the active DLC." % str(target.name), "success")
	broadcast()
	return {"ok": true}


func _find_slot(slot: int) -> Dictionary:
	for item: Dictionary in slots:
		if int(item.slot) == slot:
			return item
	return {}

func _apply_current_personality(force: bool) -> bool:
	var preview := personality_preview()
	if preview.is_empty():
		return false
	return await _apply_personality(int(preview.index), "jellybeans", force)


func _apply_personality(index: int, _reason: String, force: bool = false) -> bool:
	if not force and not settings.personality_follow:
		return false
	if swapofwa_slot().is_empty():
		if not _no_dlc_warned:
			_log("Personality follow is on, but SWAPOFWA.DLC is not installed on the Furby.", "warning")
			_no_dlc_warned = true
		return false
	if not force and personality_last_applied != null and int(personality_last_applied) == index:
		return false
	var info := Protocol.personality_by_index(index)
	if info.is_empty():
		return false
	if not transport.connected:
		return false
	var result: Dictionary = await transport.send_personality(index)
	if not result.ok:
		_log("Could not switch personality: %s" % str(result.get("error", "unknown error")), "error")
		broadcast()
		return false
	var previous = personality_last_applied
	personality_last_applied = index
	personality_applied_at = _now()
	if index != 0:
		_pending_species = null
		if previous == null or int(previous) == 0:
			_log("Species easter eggs paused while the Furby is not Base.", "info")
	var detail := ""
	if game != null and game.linked:
		detail = "Personality set to %s %s (73/0/0/%d) for %d jellybeans." % [str(info.emoji), str(info.name), index, int(game.jellybeans)]
	else:
		detail = "Personality set to %s %s (73/0/0/%d)." % [str(info.emoji), str(info.name), index]
	_log(detail, "action")
	_record_event("personality", "%s personality applied" % str(info.name))
	broadcast()
	return true


func test_personality(index: int) -> Dictionary:
	if connection != "connected":
		return {"ok": false, "error": "Connect to a Furby first."}
	if swapofwa_slot().is_empty():
		return {"ok": false, "error": "SWAPOFWA.DLC must be installed before personalities can change."}
	if index < 0 or index > 6:
		return {"ok": false, "error": "Personality index must be 0-6."}
	var info := Protocol.personality_by_index(index)
	_log("Testing %s personality (73/0/0/%d)..." % [str(info.name), index])
	broadcast()
	var result: Dictionary = await transport.send_personality(index)
	if not result.ok:
		_log("Personality test failed: %s" % str(result.get("error", "unknown error")), "error")
		broadcast()
		return {"ok": false, "error": str(result.get("error", "Personality test failed."))}
	var previous = personality_last_applied
	personality_last_applied = index
	personality_applied_at = _now()
	if index != 0:
		_pending_species = null
		if previous == null or int(previous) == 0:
			_log("Species easter eggs paused while the Furby is not Base.", "info")
	_log("%s %s personality sent to the Furby." % [str(info.emoji), str(info.name)], "action")
	_record_event("personality", "%s personality sent manually" % str(info.name))
	broadcast()
	return {"ok": true}


func test_action(parts: Array) -> Dictionary:
	if connection != "connected":
		return {"ok": false, "error": "Connect to a Furby first."}
	if parts.size() != 4:
		return {"ok": false, "error": "An action needs exactly four bytes."}
	var action: Array = []
	for part in parts:
		if not (part is int or part is float) or int(part) < 0 or int(part) > 255:
			return {"ok": false, "error": "Action bytes must be 0-255."}
		action.append(int(part))
	var result: Dictionary = await transport.play_action(action, 6.0)
	if not result.ok:
		_log("Action %s failed: %s" % [Protocol.action_label(action), str(result.get("error", "unknown error"))], "error")
		broadcast()
		return result
	_log("Test action %s: %s." % [Protocol.action_label(action), str(result.get("result", "sent"))], "action")
	broadcast()
	return result


func test_reaction(key: String) -> Dictionary:
	var event := Reactions.event(key)
	if event.is_empty():
		return {"ok": false, "error": "Unknown reaction event: %s" % key}
	var code = settings.reaction_actions.get(key, event.default)
	return await test_action(code)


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
		if updated.furby_controller and transport.connected:
			await _enable_controller(true)
		elif not updated.furby_controller:
			await _disable_controller(true)
	if updated.reaction_actions != previous.reaction_actions:
		_log("Reaction choices saved.")
	if updated.personality_follow and (not previous.personality_follow or updated.personality_mapping != previous.personality_mapping or updated.personality_cycle_size != previous.personality_cycle_size):
		_apply_current_personality(true)
	broadcast()
	return {"ok": true, "settings": settings.to_dict()}


func _switch_backend() -> void:
	await disconnect_furby()
	_load_transport()
	if demo:
		await connect_furby("DEMO-FURBY", "Furby (demo)")


func _reset_game_tracking() -> void:
	_health_last = null
	_health_dead = false
	_health_low = false
	_health_full = false
	_players_last = -1
	_battle_active = false
	_game_sig = ""
	_last_bean_source = -1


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
	if personality_last_applied != null and int(personality_last_applied) == int(preview.index):
		return
	_apply_current_personality(false)


func _broadcast_game_changes(state: Dictionary) -> void:
	var signature := "%s|%d|%d|%s|%s|%d|%s" % [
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
	if not species_eggs_enabled():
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
		_log("Species reaction: %s Toon detected, queued %s." % [str(state.get("species", "")), key.replace("species_", "")], "action")
	elif _pending_species == null or str(_pending_species.get("key", "")) != key:
		_pending_species = {"key": key, "identity": identity, "message": message}
		_log("Species reaction waiting: %s Toon detected. Connect a Furby to hear it." % str(state.get("species", "")), "info")


func _deliver_pending_species() -> void:
	if _pending_species == null or not transport.connected:
		return
	if not species_eggs_enabled():
		_pending_species = null
		return
	var key := str(_pending_species.get("key", ""))
	var message := str(_pending_species.get("message", ""))
	if _queue_reaction(key, message):
		_species_seen[str(_pending_species.get("identity", ""))] = true
		_pending_species = null
		_log("Easter egg: %s queued." % key.replace("species_", ""), "action")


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

func _enable_controller(announce: bool) -> void:
	if not settings.furby_controller or not transport.connected:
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
	if not _controller_active:
		var result: Dictionary = await transport.start_sensor_stream()
		if not result.ok:
			_controller_error = "Could not start antenna sensor stream: %s" % str(result.get("error", "unknown error"))
			_controller_active = false
			if announce:
				_log(_controller_error, "warning")
			return
	_controller_active = true
	_controller_tongue_down = true
	_controller_error = ""
	if announce:
		_log("Antenna controller enabled. The antenna joystick now moves your Toon.", "success")


func _disable_controller(announce: bool) -> void:
	_release_controller_keys()
	if _controller_active and transport.connected:
		await transport.stop_sensor_stream()
	var was_active := _controller_active
	_controller_active = false
	_controller_direction = "neutral"
	if announce and was_active:
		_log("Antenna controller disabled.")


func _release_controller_keys() -> void:
	if _keyboard != null:
		_keyboard.release_all()
	_controller_direction = "neutral"
	_controller_tongue_down = false


func _on_sensor_state(state: Dictionary) -> void:
	var tongue_pressed := bool(state.get("tongue_pushed", false))
	if tongue_pressed and not _controller_tongue_down and _controller_active and settings.furby_controller and transport.connected and DisplayServer.window_is_focused():
		if _keyboard != null:
			_keyboard.tap_jump()
	_controller_tongue_down = tongue_pressed
	if not _controller_active or not settings.furby_controller:
		return
	if not transport.connected or not DisplayServer.window_is_focused():
		_release_controller_keys()
		return
	if _keyboard == null or not _keyboard.available():
		return
	_keyboard.hold(Protocol.sensor_directions(state))
	var label := Protocol.sensor_label(state)
	if label != _controller_direction:
		_controller_direction = label
		broadcast()


func _queue_reaction(key: String, message: String, delay_after: float = 0.0, respect_cooldown: bool = false) -> bool:
	if settings.paused or not transport.connected:
		return false
	var event := Reactions.event(key)
	if event.is_empty():
		return false
	var now := _now()
	if respect_cooldown and now - last_reaction_at < float(settings.reaction_cooldown):
		return false
	while _queue.size() >= 24:
		_queue.pop_front()
	_queue.append({"key": key, "message": message, "delay_after": maxf(0.0, delay_after)})
	last_reaction_at = now
	last_reaction_label = str(event.label)
	last_reaction_message = message
	return true


func _run_queued(entry: Dictionary) -> void:
	_queue_busy = true
	var key := str(entry.get("key", ""))
	var message := str(entry.get("message", ""))
	var delay_after := float(entry.get("delay_after", 0.0))
	if settings.paused or not transport.connected:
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
		var result: Dictionary = await transport.play_action(action, 8.0)
		if result.ok:
			_log("Reaction: %s — %s [%s] (%s)." % [str(event.label), message, Protocol.action_label(action), str(result.get("result", "sent"))], "action")
			_record_event(key, message)
		else:
			_log("Reaction failed: %s" % str(result.get("error", "unknown error")), "warning")
		if delay_after > 0.0:
			await get_tree().create_timer(delay_after).timeout
	_queue_busy = false
	broadcast()


func snapshot() -> Dictionary:
	var swap := swapofwa_slot()
	var preview := personality_preview()
	var applied = null
	if personality_last_applied != null:
		applied = Protocol.personality_by_index(int(personality_last_applied))
	var game_state: Dictionary = game.get_state() if game != null else {}
	return {
		"app": {
			"version": VERSION,
			"demo": demo,
			"backend": transport.backend_name() if transport != null else "none",
			"ble_available": ble_available,
			"now": _now(),
			"config_path": ProjectSettings.globalize_path(Settings.config_path()),
		},
		"furby": {
			"state": connection,
			"connected": transport.connected if transport != null else false,
			"name": transport.device_name if transport != null else "Furby",
			"address": transport.address if transport != null else "",
			"firmware": transport.firmware if transport != null else "",
			"error": furby_error,
			"dlc_reading": dlc_reading,
			"slots": _slots_for_ui(),
			"swapofwa": {
				"found": not swap.is_empty(),
				"slot": int(swap.slot) if not swap.is_empty() else null,
				"active": bool(swap.get("active", false)),
				"name": str(swap.name) if not swap.is_empty() else null,
			},
		},
		"game": game_state,
		"controller": {
			"enabled": settings.furby_controller,
			"active": _controller_active,
			"direction": _controller_direction,
			"error": _controller_error if not _controller_error.is_empty() else null,
		},
		"settings": settings.to_dict(),
		"personality": {
			"available": not swap.is_empty(),
			"enabled": settings.personality_follow,
			"mapping": settings.personality_mapping,
			"cycle_size": settings.personality_cycle_size,
			"preview": _personality_ui(preview, true) if not preview.is_empty() else null,
			"applied": _personality_ui(applied, false) if applied != null and not applied.is_empty() else null,
			"applied_at": personality_applied_at if personality_applied_at >= 0.0 else null,
			"switch_slot": int(swap.slot) if not swap.is_empty() else null,
			"switch_active": bool(swap.get("active", false)),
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


func _slots_for_ui() -> Array:
	var result: Array = []
	for slot: Dictionary in slots:
		result.append(Protocol.slot_to_dict(slot))
	return result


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
