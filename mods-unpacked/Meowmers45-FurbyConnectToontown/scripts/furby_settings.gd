extends RefCounted
## Settings for the Furby x Grindworks bridge.

const Reactions = preload("res://mods-unpacked/Meowmers45-FurbyConnectToontown/scripts/furby_reactions.gd")

const DEFAULT_CONFIG_PATH := "user://furby_connect/config.json"

var reaction_cooldown := 10
var population_threshold := 1
var react_to_population := true
var react_to_battles := true
var personality_follow := false
var personality_mapping := "cycle"
var personality_cycle_size := 50
var paused := false
var furby_controller := false
var auto_connect_address := ""
var reaction_actions := {}

var demo_furby := false
var panel_enabled := true
var panel_port := 8764
var open_panel_on_start := false


func _init() -> void:
	reaction_actions = Reactions.default_reaction_actions()


static func config_path() -> String:
	return DEFAULT_CONFIG_PATH


static func _as_bool(value, fallback: bool) -> bool:
	if value is bool:
		return value
	if value is String:
		var lowered: String = value.strip_edges().to_lower()
		if lowered in ["1", "true", "yes", "on"]:
			return true
		if lowered in ["0", "false", "no", "off"]:
			return false
	return fallback


static func _as_int(value, fallback: int) -> int:
	if value is int:
		return value
	if value is float:
		return int(value)
	if value is String and value.is_valid_int():
		return int(value)
	return fallback


func sanitized():
	personality_mapping = personality_mapping if personality_mapping in ["cycle", "bands"] else "cycle"
	auto_connect_address = auto_connect_address.strip_edges().substr(0, 120)
	reaction_cooldown = clampi(reaction_cooldown, 0, 600)
	population_threshold = clampi(population_threshold, 1, 1000)
	personality_cycle_size = clampi(personality_cycle_size, 1, 1000)
	panel_port = clampi(panel_port, 1024, 65535)
	reaction_actions = Reactions.clean_reaction_actions(reaction_actions)
	return self


func to_dict() -> Dictionary:
	return {
		"reaction_cooldown": reaction_cooldown,
		"population_threshold": population_threshold,
		"react_to_population": react_to_population,
		"react_to_battles": react_to_battles,
		"personality_follow": personality_follow,
		"personality_mapping": personality_mapping,
		"personality_cycle_size": personality_cycle_size,
		"paused": paused,
		"furby_controller": furby_controller,
		"auto_connect_address": auto_connect_address,
		"reaction_actions": reaction_actions.duplicate(true),
		"demo_furby": demo_furby,
		"panel_enabled": panel_enabled,
		"panel_port": panel_port,
		"open_panel_on_start": open_panel_on_start,
	}


func _apply_dict(data: Dictionary) -> void:
	for key in to_dict().keys():
		if not data.has(key):
			continue
		var value = data[key]
		match key:
			"reaction_cooldown", "population_threshold", "personality_cycle_size", "panel_port":
				set(key, _as_int(value, int(get(key))))
			"react_to_population", "react_to_battles", "personality_follow", "paused", "furby_controller", "demo_furby", "panel_enabled", "open_panel_on_start":
				set(key, _as_bool(value, bool(get(key))))
			"reaction_actions":
				if value is Dictionary:
					reaction_actions = value.duplicate(true)
			"personality_mapping":
				if value is String:
					personality_mapping = value
			"auto_connect_address":
				if value is String:
					auto_connect_address = value


static func from_dict(data: Dictionary):
	var settings = new()
	settings._apply_dict(data)
	return settings.sanitized()


func patched(patch: Dictionary):
	var clean := {}
	var allowed := to_dict().keys()
	for key in patch.keys():
		if str(key) in allowed and patch[key] != null:
			clean[key] = patch[key]
	if clean.has("reaction_actions") and clean["reaction_actions"] is Dictionary:
		var merged: Dictionary = reaction_actions.duplicate(true)
		for key in clean["reaction_actions"].keys():
			merged[key] = clean["reaction_actions"][key]
		clean["reaction_actions"] = merged
	var candidate = duplicate_settings()
	candidate._apply_dict(clean)
	return candidate.sanitized()


func duplicate_settings():
	var copy = new()
	copy._apply_dict(to_dict())
	return copy


func save_config(path: String = "") -> String:
	var destination := path if not path.is_empty() else config_path()
	var directory := destination.get_base_dir()
	if not directory.is_empty() and not DirAccess.dir_exists_absolute(directory):
		DirAccess.make_dir_recursive_absolute(directory)
	var file := FileAccess.open(destination, FileAccess.WRITE)
	if file == null:
		return ""
	file.store_string(JSON.stringify(to_dict(), "  ") + "\n")
	file.close()
	return destination


static func load_config(path: String = ""):
	var source := path if not path.is_empty() else config_path()
	if not FileAccess.file_exists(source):
		return new()
	var file := FileAccess.open(source, FileAccess.READ)
	if file == null:
		return new()
	var parsed = JSON.parse_string(file.get_as_text())
	file.close()
	if not parsed is Dictionary:
		return new()
	return from_dict(parsed)
