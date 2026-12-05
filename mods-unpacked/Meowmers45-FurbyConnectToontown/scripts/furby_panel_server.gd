extends Node
## Local HTTP + Server-Sent-Events control panel (port of furby_toontown/app.py).
## Serves the original static panel from the mod folder and the JSON API it uses.

const WEB_DIR := "res://mods-unpacked/Meowmers45-FurbyConnectToontown/web/"
const BIND_ADDRESS := "127.0.0.1"

var service = null
var server := TCPServer.new()
var clients: Array = []
var sse_clients: Array = []
var port := 0
var base_url := ""

var _latest_state_json := "{}"
var _ping_countdown := 15.0


func start(service_node, requested_port: int) -> Dictionary:
	process_mode = Node.PROCESS_MODE_ALWAYS
	service = service_node
	for offset in range(10):
		var candidate := requested_port + offset
		if server.listen(candidate, BIND_ADDRESS) == OK:
			port = candidate
			break
	if port == 0:
		return {"ok": false, "error": "Could not open the control panel on port %d." % requested_port}
	base_url = "http://%s:%d" % [BIND_ADDRESS, port]
	_latest_state_json = _json_text(service.snapshot())
	service.subscribe(_on_state)
	return {"ok": true, "port": port, "url": base_url}


func _json_text(payload: Dictionary) -> String:
	var text := JSON.stringify(payload)
	var result := ""
	for index in range(text.length()):
		var code := text.unicode_at(index)
		if code < 32:
			result += "\\u%04x" % code
		else:
			result += text[index]
	return result


func _on_state(state: Dictionary) -> void:
	_latest_state_json = _json_text(state)
	for client: Dictionary in sse_clients.duplicate():
		_sse_write(client, "event: state\ndata: %s\n\n" % _latest_state_json)


func _process(delta: float) -> void:
	while server.is_connection_available():
		var peer := server.take_connection()
		if peer == null:
			break
		peer.set_no_delay(true)
		clients.append({"peer": peer, "buffer": PackedByteArray(), "sse": false, "done": false})
	_ping_countdown -= delta
	var ping := false
	if _ping_countdown <= 0.0:
		_ping_countdown = 15.0
		ping = true
	for index in range(clients.size() - 1, -1, -1):
		var client: Dictionary = clients[index]
		var peer: StreamPeerTCP = client.peer
		if peer.get_status() != StreamPeerTCP.STATUS_CONNECTED or bool(client.done):
			_drop_client(index)
			continue
		var available := peer.get_available_bytes()
		if available > 0:
			var chunk = peer.get_partial_data(available)
			if int(chunk[0]) != OK:
				_drop_client(index)
				continue
			var buffer: PackedByteArray = client.buffer
			buffer.append_array(chunk[1])
			client.buffer = buffer
		_consume_requests(client)
		if bool(client.sse) and ping:
			_sse_write(client, ": ping\n\n")


func _drop_client(index: int) -> void:
	var client: Dictionary = clients[index]
	if bool(client.get("sse", false)):
		sse_clients.erase(client)
	var peer: StreamPeerTCP = client.get("peer")
	if peer != null and peer.get_status() == StreamPeerTCP.STATUS_CONNECTED:
		peer.disconnect_from_host()
	clients.remove_at(index)


func _consume_requests(client: Dictionary) -> void:
	while true:
		var buffer: PackedByteArray = client.buffer
		var header_end := _find_header_end(buffer)
		if header_end < 0:
			return
		var header_text := buffer.slice(0, header_end).get_string_from_utf8()
		var lines := header_text.split("\r\n")
		if lines.is_empty():
			client.buffer = PackedByteArray()
			return
		var request_line := lines[0].split(" ")
		if request_line.size() < 2:
			client.buffer = PackedByteArray()
			return
		var method := request_line[0].to_upper()
		var path := request_line[1]
		var headers := {}
		for line_index in range(1, lines.size()):
			var line := lines[line_index]
			var separator := line.find(":")
			if separator > 0:
				headers[line.substr(0, separator).strip_edges().to_lower()] = line.substr(separator + 1).strip_edges()
		var content_length := int(headers.get("content-length", "0"))
		var total := header_end + 4 + content_length
		if buffer.size() < total:
			return
		var body := buffer.slice(header_end + 4, total)
		client.buffer = buffer.slice(total)
		_handle_request(client, method, path, body)


func _find_header_end(buffer: PackedByteArray) -> int:
	if buffer.size() < 4:
		return -1
	for index in range(buffer.size() - 3):
		if buffer[index] == 13 and buffer[index + 1] == 10 and buffer[index + 2] == 13 and buffer[index + 3] == 10:
			return index
	return -1


func _handle_request(client: Dictionary, method: String, raw_path: String, body: PackedByteArray) -> void:
	var path := raw_path.split("?")[0]
	if method == "GET" and path == "/api/events":
		_start_sse(client)
		return
	if method == "GET" and (path == "/" or path == "/favicon.svg" or path.begins_with("/static/")):
		_serve_static(client, path)
		return
	var payload = null
	if body.size() > 0:
		payload = JSON.parse_string(body.get_string_from_utf8())
		if payload == null:
			_send_json(client, 400, {"detail": "Request body is not valid JSON."})
			return
	if not payload is Dictionary:
		payload = {}
	await _handle_api(client, method, path, payload)


func _serve_static(client: Dictionary, path: String) -> void:
	var name := ""
	var content_type := "application/octet-stream"
	if path == "/" or path == "/index.html":
		name = "index.html"
		content_type = "text/html; charset=utf-8"
	elif path == "/favicon.svg":
		name = "favicon.svg"
		content_type = "image/svg+xml"
	elif path.begins_with("/static/"):
		name = path.substr(8)
		if name.contains("/") or name.contains("..") or name.is_empty():
			_send_text(client, 404, "Not found")
			return
		if name.ends_with(".css"):
			content_type = "text/css; charset=utf-8"
		elif name.ends_with(".js"):
			content_type = "application/javascript; charset=utf-8"
		elif name.ends_with(".svg"):
			content_type = "image/svg+xml"
		elif name.ends_with(".html"):
			content_type = "text/html; charset=utf-8"
	else:
		_send_text(client, 404, "Not found")
		return
	var full_path := WEB_DIR + name
	if not FileAccess.file_exists(full_path):
		_send_text(client, 404, "Not found")
		return
	var data := FileAccess.get_file_as_bytes(full_path)
	if data.is_empty():
		_send_text(client, 404, "Not found")
		return
	_send_response(client, 200, "OK", content_type, data, "Cache-Control: no-cache\r\n")


func _handle_api(client: Dictionary, method: String, path: String, payload: Dictionary) -> void:
	if path == "/api/health" and method == "GET":
		var connected := 0
		for link in service.links:
			if link.is_connected_to_furby():
				connected += 1
		_send_json(client, 200, {"ok": true, "demo": bool(service.demo), "furbies": connected, "game": bool(service.player_visible)})
		return
	if path == "/api/state" and method == "GET":
		_send_json(client, 200, service.snapshot())
		return
	if path == "/api/scan" and method == "POST":
		var result: Dictionary = await service.scan_devices(bool(payload.get("show_all", false)))
		if not result.ok:
			_send_json(client, 400, {"detail": str(result.get("error", "Scan failed."))})
			return
		_send_json(client, 200, {"ok": true, "devices": result.get("devices", []), "state": service.snapshot()})
		return
	if path == "/api/connect" and method == "POST":
		var address := str(payload.get("address", "") if payload.get("address") != null else "")
		var device_label := str(payload.get("name", "") if payload.get("name") != null else "")
		var result: Dictionary = await service.connect_furby(address, device_label)
		if not result.ok:
			_send_json(client, 400, {"detail": str(result.get("error", "Could not connect."))})
			return
		_send_json(client, 200, {"ok": true, "state": service.snapshot()})
		return
	if path == "/api/disconnect" and method == "POST":
		var disconnect_address := str(payload.get("address", "") if payload.get("address") != null else "")
		await service.disconnect_furby(disconnect_address)
		_send_json(client, 200, {"ok": true, "state": service.snapshot()})
		return
	if path == "/api/dlc/refresh" and method == "POST":
		var refresh_address := str(payload.get("address", "") if payload.get("address") != null else "")
		var result: Dictionary = await service.refresh_dlc(refresh_address, true)
		if not result.ok:
			_send_json(client, 400, {"detail": str(result.get("error", "Could not read DLC."))})
			return
		_send_json(client, 200, {"ok": true, "state": service.snapshot()})
		return
	if path == "/api/dlc/activate" and method == "POST":
		var slot_result := _int_field(payload, "slot", 0, 13)
		if not slot_result.ok:
			_send_json(client, 400, {"detail": slot_result.error})
			return
		var activate_address := str(payload.get("address", "") if payload.get("address") != null else "")
		var result: Dictionary = await service.activate_dlc(activate_address, int(slot_result.value))
		if not result.ok:
			_send_json(client, 400, {"detail": str(result.get("error", "Could not activate DLC."))})
			return
		_send_json(client, 200, {"ok": true, "state": service.snapshot()})
		return
	if path == "/api/personality/test" and method == "POST":
		var index_result := _int_field(payload, "index", 0, 6)
		if not index_result.ok:
			_send_json(client, 400, {"detail": index_result.error})
			return
		var personality_address := str(payload.get("address", "") if payload.get("address") != null else "")
		var result: Dictionary = await service.test_personality(personality_address, int(index_result.value))
		if not result.ok:
			_send_json(client, 400, {"detail": str(result.get("error", "Personality test failed."))})
			return
		_send_json(client, 200, {"ok": true, "state": service.snapshot()})
		return
	if path == "/api/reactions/test" and method == "POST":
		var reaction_address := str(payload.get("address", "") if payload.get("address") != null else "")
		var result: Dictionary = await service.test_reaction(str(payload.get("event", "")), reaction_address)
		if not result.ok:
			_send_json(client, 400, {"detail": str(result.get("error", "Reaction test failed."))})
			return
		_send_json(client, 200, {"ok": true, "result": str(result.get("result", "sent")), "state": service.snapshot()})
		return
	if path == "/api/reactions/reset" and method == "POST":
		await service.reset_reactions()
		_send_json(client, 200, {"ok": true, "state": service.snapshot()})
		return
	if path == "/api/actions/test" and method == "POST":
		var parts: Array = []
		for field in ["input", "index", "subindex", "specific"]:
			var part := _int_field(payload, field, 0, 255)
			if not part.ok:
				_send_json(client, 400, {"detail": part.error})
				return
			parts.append(int(part.value))
		var action_address := str(payload.get("address", "") if payload.get("address") != null else "")
		var result: Dictionary = await service.test_action(action_address, parts)
		if not result.ok:
			_send_json(client, 400, {"detail": str(result.get("error", "Action test failed."))})
			return
		_send_json(client, 200, {"ok": true, "result": str(result.get("result", "sent")), "state": service.snapshot()})
		return
	if path == "/api/settings" and method == "POST":
		var result: Dictionary = await service.update_settings(payload)
		if not result.ok:
			_send_json(client, 400, {"detail": str(result.get("error", "Invalid setting."))})
			return
		_send_json(client, 200, {"ok": true, "settings": result.get("settings", {}), "state": service.snapshot()})
		return
	if path == "/api/activity/clear" and method == "POST":
		await service.clear_activity()
		_send_json(client, 200, {"ok": true, "state": service.snapshot()})
		return
	if path.begins_with("/api/"):
		_send_json(client, 405 if method != "GET" else 404, {"detail": "Unknown endpoint."})
		return
	_send_text(client, 404, "Not found")


func _int_field(payload: Dictionary, key: String, minimum: int, maximum: int) -> Dictionary:
	var value = payload.get(key, null)
	if value == null or not (value is int or value is float):
		return {"ok": false, "error": "%s must be a number." % key}
	var number := int(value)
	if number < minimum or number > maximum:
		return {"ok": false, "error": "%s must be between %d and %d." % [key, minimum, maximum]}
	return {"ok": true, "value": number}


func _start_sse(client: Dictionary) -> void:
	client.sse = true
	var peer: StreamPeerTCP = client.peer
	var header := "HTTP/1.1 200 OK\r\nContent-Type: text/event-stream\r\nCache-Control: no-cache\r\nConnection: keep-alive\r\nX-Accel-Buffering: no\r\n\r\n"
	peer.put_data(header.to_utf8_buffer())
	_sse_write(client, "event: state\ndata: %s\n\n" % _latest_state_json)
	if not sse_clients.has(client):
		sse_clients.append(client)


func _sse_write(client: Dictionary, text: String) -> void:
	var peer: StreamPeerTCP = client.get("peer")
	if peer == null or peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
		return
	peer.put_data(text.to_utf8_buffer())


func _send_json(client: Dictionary, code: int, payload: Dictionary) -> void:
	var body := _json_text(payload).to_utf8_buffer()
	_send_response(client, code, _reason(code), "application/json", body, "Cache-Control: no-store\r\n")


func _send_text(client: Dictionary, code: int, text: String) -> void:
	_send_response(client, code, _reason(code), "text/plain; charset=utf-8", text.to_utf8_buffer(), "Cache-Control: no-store\r\n")


func _reason(code: int) -> String:
	match code:
		200: return "OK"
		400: return "Bad Request"
		404: return "Not Found"
		405: return "Method Not Allowed"
		500: return "Internal Server Error"
	return "OK"


func _send_response(client: Dictionary, code: int, reason: String, content_type: String, body: PackedByteArray, extra_headers: String = "") -> void:
	var peer: StreamPeerTCP = client.get("peer")
	if peer == null or peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
		client.done = true
		return
	var header := "HTTP/1.1 %d %s\r\nContent-Type: %s\r\nContent-Length: %d\r\nConnection: close\r\n%s\r\n" % [code, reason, content_type, body.size(), extra_headers]
	peer.put_data(header.to_utf8_buffer())
	peer.put_data(body)
	peer.disconnect_from_host()
	client.done = true
