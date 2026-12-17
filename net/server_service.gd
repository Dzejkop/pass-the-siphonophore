extends Node
## Shared dedicated-server entry point for standalone script and packaged --server mode.
const PondServer = preload("res://net/pond_server.gd")
const Puzzle = preload("res://sim/puzzle.gd")

var server := PondServer.new()
var _accum := 0.0


func _ready() -> void:
	Engine.max_fps = 60
	var port := OS.get_environment("PORT").to_int()
	if port <= 0:
		port = 9080
	var bind := OS.get_environment("BIND_ADDRESS")
	if bind.is_empty():
		bind = "*"
	var data_dir := OS.get_environment("DATA_DIR")
	var duration_env := OS.get_environment("PUZZLE_DURATION").to_float()
	var duration := duration_env if duration_env >= 10.0 else Puzzle.DEFAULT_DURATION
	var peak_env := OS.get_environment("DEFAULT_PEAK").to_int()
	var initial_peak := peak_env if peak_env > 0 else 6
	server.auto_render_replays = OS.get_environment("RENDER_REPLAYS") in ["1", "true", "yes"]

	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--port="):
			port = arg.trim_prefix("--port=").to_int()
		elif arg.begins_with("--bind="):
			bind = arg.trim_prefix("--bind=")
		elif arg.begins_with("--data="):
			data_dir = arg.trim_prefix("--data=")
		elif arg.begins_with("--duration="):
			duration = maxf(10.0, arg.trim_prefix("--duration=").to_float())
		elif arg.begins_with("--peak="):
			initial_peak = clampi(arg.trim_prefix("--peak=").to_int(), 1, PondServer.MAX_PLAYERS)
		elif arg == "--render-replays":
			server.auto_render_replays = true

	if port <= 0 or port > 65535 or server.start(port, bind, data_dir, duration, initial_peak) != OK:
		printerr("Cannot start Siphonophore pond server on %s:%d" % [bind, port])
		get_tree().quit(1)
		return
	print(
		"Siphonophore pond server on ws://%s:%d  •  puzzle #%d (target %d players, %.0fs)  •  data=%s"
		% [bind, port, server.puzzle_id, server.sim.state.puzzle.peak_players, duration, data_dir if not data_dir.is_empty() else "memory"]
	)


func _process(delta: float) -> void:
	server.poll_network()
	_accum = minf(_accum + delta, PondServer.TICK_DT * 4.0)
	while _accum >= PondServer.TICK_DT:
		server.step_tick(PondServer.TICK_DT)
		_accum -= PondServer.TICK_DT


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_PREDELETE:
		server.shutdown()
