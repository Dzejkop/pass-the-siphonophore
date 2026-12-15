extends Node
## Shared entry point for the packaged game and standalone script.

const Relay := preload("res://net/room_relay.gd")
var relay := Relay.new()


func _ready() -> void:
	Engine.max_fps = 120
	var port := 9080
	var address := "127.0.0.1"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--port="):
			port = arg.trim_prefix("--port=").to_int()
		elif arg.begins_with("--bind="):
			address = arg.trim_prefix("--bind=")
	if not Relay.accepts_bind(address):
		printerr("Use --bind=127.0.0.1 or an explicit private LAN IPv4 address.")
		get_tree().quit(1)
	elif port <= 0 or port > 65535 or relay.listen(port, address) != OK:
		printerr("Cannot listen on %s:%d. Check the interface and port." % [address, port])
		# A desktop host may already be providing the relay. The local Web
		# export still works, including solo, when that port is occupied.
		if OS.get_cmdline_user_args().has("--serve"):
			set_process(false)
		else:
			get_tree().quit(1)
	else:
		print("Siphonophore relay on ws://%s:%d  •  Ctrl+C to stop" % [address, port])


func _process(_delta: float) -> void:
	relay.poll()
