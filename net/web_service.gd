extends Node
## Optional companion for the native build. Only the local Web export is served.
const MIME := {
	"/index.html": "text/html; charset=utf-8",
	"/index.js": "text/javascript; charset=utf-8",
	"/index.audio.worklet.js": "text/javascript; charset=utf-8",
	"/index.audio.position.worklet.js": "text/javascript; charset=utf-8",
	"/index.wasm": "application/wasm",
	"/index.pck": "application/octet-stream",
	"/index.png": "image/png",
	"/index.icon.png": "image/png",
	"/index.apple-touch-icon.png": "image/png",
}


class Request:
	var tcp: StreamPeerTCP
	var last_activity := Time.get_ticks_msec()
	var header := ""
	var file: FileAccess
	var pending := PackedByteArray()
	var responding := false


var _port := 9176
var _root := OS.get_executable_path().get_base_dir().path_join("web")
var _server := TCPServer.new()
var _clients: Array[Request] = []


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--www=") and arg.trim_prefix("--www=").is_absolute_path():
			_root = arg.trim_prefix("--www=")
	if not FileAccess.file_exists(_root.path_join("index.html")):
		printerr("Missing web export in " + _root)
		get_tree().quit(1)
	elif _server.listen(_port, "127.0.0.1") != OK:
		printerr("Cannot listen on 127.0.0.1:%d. Is the web server already running?" % _port)
		get_tree().quit(1)
	else:
		print("Siphonophore  •  http://127.0.0.1:%d/" % _port)


func _process(_delta: float) -> void:
	while _clients.size() < 32 and _server.is_connection_available():
		var client := Request.new()
		client.tcp = _server.take_connection()
		_clients.append(client)
	for i in range(_clients.size() - 1, -1, -1):
		var client := _clients[i]
		if not _step(client):
			client.tcp.disconnect_from_host()
			_clients.remove_at(i)


func _step(client: Request) -> bool:
	client.tcp.poll()
	var now := Time.get_ticks_msec()
	if client.tcp.get_status() != StreamPeerTCP.STATUS_CONNECTED or now - client.last_activity > 10000:
		return false
	if not client.responding:
		var count := client.tcp.get_available_bytes()
		if count <= 0:
			return true
		if client.header.length() + count > 16384:
			return false
		client.header += client.tcp.get_string(count)
		if not client.header.contains("\r\n\r\n"):
			return true
		_respond(client)
	# Bound the work per socket so a large WASM download can't stall the relay.
	for _i in 8:
		if client.pending.is_empty():
			if client.file == null:
				return false
			var remaining := client.file.get_length() - client.file.get_position()
			if remaining <= 0:
				return false
			client.pending = client.file.get_buffer(mini(131072, remaining))
		var sent := client.tcp.put_partial_data(client.pending)
		if sent[0] != OK:
			return false
		if sent[1] == 0:
			return true
		client.last_activity = now
		client.pending = client.pending.slice(sent[1])
	return true


func _respond(client: Request) -> void:
	var request := client.header.get_slice("\r\n", 0).split(" ", false)
	var status := "404 Not Found"
	var length := 0
	var mime := "text/plain"
	if request.size() == 3 and request[0] in ["GET", "HEAD"]:
		var path := request[1].get_slice("?", 0)
		if path == "/":
			path = "/index.html"
		if MIME.has(path):
			var file := FileAccess.open(_root.path_join(path.substr(1)), FileAccess.READ)
			if file:
				mime = MIME[path]
				length = file.get_length()
				status = "200 OK"
				if request[0] == "GET":
					client.file = file
	var headers := "HTTP/1.1 %s\r\nContent-Type: %s\r\nContent-Length: %d\r\n" % [status, mime, length]
	headers += "Connection: close\r\nCache-Control: no-store\r\nX-Content-Type-Options: nosniff\r\n\r\n"
	client.pending = headers.to_ascii_buffer()
	client.responding = true
