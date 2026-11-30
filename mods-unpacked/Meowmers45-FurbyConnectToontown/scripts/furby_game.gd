extends Node
## Reads the Grindworks game state the Furby bridge reacts to.
##
## This replaces the Toontown Rewritten public API and Companion App clients:
## everything now comes from the running game.

signal s_battle_started
signal s_battle_ended
signal s_gag_used(action)
signal s_item_used(item)

const POLL_INTERVAL := 0.5

var linked := false
var player_name := ""
var species := ""
var species_key := ""
var laff_current := 0
var laff_max := 0
var jellybeans := 0
var floor_name := ""
var in_battle := false
var players := 1
var session_active := false

var _player = null
var _player_seen_at := 0.0
var _countdown := 0.0
var _last_gag_at := 0.0


func _ready() -> void:
	set_process(true)
	if BattleService:
		BattleService.s_battle_started.connect(_on_battle_started)
		BattleService.s_battle_ended.connect(_on_battle_ended)
		BattleService.s_action_started.connect(_on_action_started)
	if ItemService:
		ItemService.s_item_applied.connect(_on_item_applied)


func _process(delta: float) -> void:
	_countdown -= delta
	if _countdown > 0.0:
		return
	_countdown = POLL_INTERVAL
	_poll_state()


func _now() -> float:
	return Time.get_ticks_msec() / 1000.0


func _poll_state() -> void:
	players = _session_players()
	session_active = _session_is_active()
	var player = Util.get_player()
	linked = player != null
	if not linked:
		_player = null
		player_name = ""
		species = ""
		species_key = ""
		laff_current = 0
		laff_max = 0
		jellybeans = 0
		floor_name = ""
		in_battle = false
		return
	if player != _player:
		_player = player
		_player_seen_at = _now()
	player_name = "Your Toon"
	var character = player.character
	if character != null:
		if not str(character.random_character_stored_name).is_empty():
			player_name = str(character.random_character_stored_name)
		elif not str(character.character_name).is_empty():
			player_name = str(character.character_name)
		var dna = character.dna
		if dna != null:
			var species_index := int(dna.species)
			var species_names: Array = ToonDNA.ToonSpecies.keys()
			if species_index >= 0 and species_index < species_names.size():
				species = str(species_names[species_index]).capitalize()
				species_key = species.to_lower()
	var stats = player.stats
	if stats != null:
		laff_current = int(stats.hp)
		laff_max = int(stats.max_hp)
		jellybeans = int(stats.money)
	floor_name = ""
	var floor_manager = Util.floor_manager
	if is_instance_valid(floor_manager) and floor_manager.floor_variant != null:
		floor_name = str(floor_manager.floor_variant.floor_name)
	in_battle = BattleService.ongoing_battle != null


func _session_players() -> int:
	if MultiplayerService:
		return int(MultiplayerService.player_count)
	return 1


func _session_is_active() -> bool:
	# MultiplayerService counts 1 for the local Toon; a session is only active
	# once somebody else is in it.
	return _session_players() > 1


func get_state() -> Dictionary:
	return {
		"linked": linked,
		"name": player_name,
		"species": species,
		"species_key": species_key,
		"laff_current": laff_current,
		"laff_max": laff_max,
		"jellybeans": jellybeans,
		"floor": floor_name,
		"in_battle": in_battle,
		"players": players,
		"session_active": session_active,
	}


func _on_battle_started(_manager) -> void:
	in_battle = true
	s_battle_started.emit()


func _on_battle_ended() -> void:
	in_battle = false
	s_battle_ended.emit()


func _on_action_started(action) -> void:
	if not linked:
		return
	var player = Util.get_player()
	if player == null:
		return
	if action is ToonAttack and action.user == player:
		var now := _now()
		if now - _last_gag_at < 0.4:
			return
		_last_gag_at = now
		s_gag_used.emit(action)


func _on_item_applied(item) -> void:
	if not linked or item == null:
		return
	# Starting items are applied while the Toon is still loading; skip those.
	if _now() - _player_seen_at < 2.0:
		return
	s_item_used.emit(item)
