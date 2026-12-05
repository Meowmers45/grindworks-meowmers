extends RefCounted
## One connected (or connecting) Furby, with its own transport and DLC state.

const Protocol = preload("res://mods-unpacked/Meowmers45-FurbyConnectToontown/scripts/furby_protocol.gd")

var transport = null
var state := "disconnected"
var error := ""
var slots: Array = []
var dlc_reading := false
var personality_applied = null
var personality_applied_at := -1.0
var order := -1
var address := ""
var name := "Furby"


func setup(link_transport, target_address: String, target_name: String) -> void:
	transport = link_transport
	address = target_address
	name = target_name if not target_name.is_empty() else "Furby"


func is_connected_to_furby() -> bool:
	return state == "connected" and transport != null and bool(transport.connected)


func display_name() -> String:
	if transport != null and not str(transport.device_name).is_empty():
		return str(transport.device_name)
	return name


func display_address() -> String:
	if transport != null and not str(transport.address).is_empty():
		return str(transport.address)
	return address


func firmware() -> String:
	return str(transport.firmware) if transport != null else ""


func swapofwa_slot() -> Dictionary:
	for slot: Dictionary in slots:
		if bool(slot.get("swapofwa", false)):
			return slot
	return {}


func find_slot(slot_number: int) -> Dictionary:
	for slot: Dictionary in slots:
		if int(slot.slot) == slot_number:
			return slot
	return {}


func personality_snapshot() -> Dictionary:
	var applied = null
	if personality_applied != null:
		var info := Protocol.personality_by_index(int(personality_applied))
		if not info.is_empty():
			applied = {
				"index": int(info.index),
				"key": str(info.key),
				"name": str(info.name),
				"emoji": str(info.emoji),
				"color": str(info.color),
			}
	return {
		"available": not swapofwa_slot().is_empty(),
		"slot": int(swapofwa_slot().slot) if not swapofwa_slot().is_empty() else null,
		"active": bool(swapofwa_slot().get("active", false)),
		"applied": applied,
		"applied_at": personality_applied_at if personality_applied_at >= 0.0 else null,
	}


func snapshot() -> Dictionary:
	var swap := swapofwa_slot()
	var slot_rows: Array = []
	for slot: Dictionary in slots:
		slot_rows.append(Protocol.slot_to_dict(slot))
	return {
		"address": display_address(),
		"name": display_name(),
		"state": state,
		"connected": is_connected_to_furby(),
		"firmware": firmware(),
		"error": error,
		"order": order,
		"dlc_reading": dlc_reading,
		"slots": slot_rows,
		"swapofwa": {
			"found": not swap.is_empty(),
			"slot": int(swap.slot) if not swap.is_empty() else null,
			"active": bool(swap.get("active", false)),
			"name": str(swap.name) if not swap.is_empty() else null,
		},
		"personality": personality_snapshot(),
	}


func dispose() -> void:
	if transport != null:
		if transport.has_method("dispose"):
			transport.dispose()
		transport = null
	state = "disconnected"
