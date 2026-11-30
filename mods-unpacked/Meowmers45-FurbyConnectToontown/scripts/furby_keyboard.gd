extends RefCounted
## Maps the Furby antenna joystick onto the game inputs (port of controller.py).
##
## The desktop bridge pressed global arrow keys for Toontown Rewritten. Inside
## Godot we press the game actions instead, which keeps the same antenna feel
## without needing OS-level key injection.

## The toy reports its vertical axis inverted relative to the physical antenna
## direction on tested units, so the vertical mapping is swapped here too.
const MOVEMENT_ACTIONS := {
	"forward": "move_back",
	"back": "move_forward",
	"left": "move_left",
	"right": "move_right",
}

const JUMP_ACTION := "jump"

var host: Node
var error := ""

var _held: Array = []


func setup(host_node: Node) -> void:
	host = host_node


func available() -> bool:
	for action in MOVEMENT_ACTIONS.values():
		if not InputMap.has_action(action):
			return false
	return true


func _desired_actions(directions: Array) -> Array:
	var desired: Array = []
	for direction in directions:
		if MOVEMENT_ACTIONS.has(direction):
			var action: String = MOVEMENT_ACTIONS[direction]
			if InputMap.has_action(action) and not action in desired:
				desired.append(action)
	return desired


func hold(directions: Array) -> bool:
	var desired := _desired_actions(directions)
	for action in _held:
		if not action in desired:
			Input.action_release(action)
	for action in desired:
		if not action in _held:
			Input.action_press(action)
	_held = desired
	return true


func tap_jump() -> void:
	if not InputMap.has_action(JUMP_ACTION):
		error = "The game has no jump action to press."
		return
	Input.action_press(JUMP_ACTION)
	if is_instance_valid(host) and host.is_inside_tree():
		await host.get_tree().create_timer(0.06).timeout
	Input.action_release(JUMP_ACTION)


func release_all() -> void:
	for action in _held:
		Input.action_release(action)
	_held.clear()
