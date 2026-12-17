extends SceneTree
## Run from the project directory:
##   godot --headless --script res://net/server.gd -- --port=9080 --data=/data --duration=3600

func _initialize() -> void:
	root.add_child(preload("res://net/server_service.gd").new())
