extends Node
## Furby Connect x Grindworks bridge, running as a Grindworks mod.
##
## The bridge itself lives in scripts/ (a GDScript port of
## https://github.com/Meowmers45/Furby-Connect-Toontown-Rewritten).
## Press F9 in game to open the local control panel.

const LOG_NAME := "Meowmers45-FurbyConnectToontown:Main"
const ServiceScript = preload("res://mods-unpacked/Meowmers45-FurbyConnectToontown/scripts/furby_service.gd")
const PanelScript = preload("res://mods-unpacked/Meowmers45-FurbyConnectToontown/scripts/furby_panel_server.gd")

var service = null
var panel = null
var panel_url := ""


func _init() -> void:
	ModLoaderLog.info("Init", LOG_NAME)


func _ready() -> void:
	set_process_input(true)
	# Keep the Bluetooth link, panel and reaction queue alive while the game is paused.
	process_mode = Node.PROCESS_MODE_ALWAYS
	service = ServiceScript.new()
	service.name = "FurbyConnectService"
	add_child(service)
	if service.settings.panel_enabled:
		panel = PanelScript.new()
		panel.name = "FurbyConnectPanel"
		add_child(panel)
		var result: Dictionary = panel.start(service, service.settings.panel_port)
		if result.ok:
			panel_url = String(result.url)
			ModLoaderLog.info("Control panel: %s (press F9 to open it)" % panel_url, LOG_NAME)
			if service.settings.open_panel_on_start:
				OS.shell_open(panel_url)
		else:
			ModLoaderLog.warning(String(result.get("error", "The control panel did not start.")), LOG_NAME)
	ModLoaderLog.info("Ready", LOG_NAME)


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F9:
		if not panel_url.is_empty():
			OS.shell_open(panel_url)
