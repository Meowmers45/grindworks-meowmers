extends RefCounted
## Shared interface for a Furby link. The BLE backend and the demo backend
## implement the same methods so the service does not care which one is used.

signal s_disconnected(manual: bool)
signal s_sensor_state(state: Dictionary)

var connected := false
var device_name := "Furby"
var address := ""
var firmware := ""


func is_linked() -> bool:
	return connected


func backend_name() -> String:
	return "none"


func scan(_timeout: float, _show_all: bool) -> Dictionary:
	return {"ok": false, "error": "This Furby backend cannot scan.", "devices": []}


func connect_to(_target_address: String, _name: String) -> Dictionary:
	return {"ok": false, "error": "This Furby backend cannot connect."}


func disconnect_link() -> void:
	connected = false


func dispose() -> void:
	connected = false


func read_slots(_timeout: float) -> Dictionary:
	return {"ok": false, "error": "This Furby backend cannot read DLC slots.", "slots": []}


func play_action(_action: Array, _patience: float) -> Dictionary:
	return {"ok": false, "error": "This Furby backend cannot play actions."}


func send_personality(_index: int) -> Dictionary:
	return {"ok": false, "error": "This Furby backend cannot change personality."}


func set_antenna_color(_red: int, _green: int, _blue: int) -> Dictionary:
	return {"ok": true}


func activate_slot(_slot: int) -> Dictionary:
	return {"ok": false, "error": "This Furby backend cannot activate DLC."}


func start_sensor_stream() -> Dictionary:
	return {"ok": true}


func stop_sensor_stream() -> Dictionary:
	return {"ok": true}
