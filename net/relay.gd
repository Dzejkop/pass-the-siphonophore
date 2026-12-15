extends SceneTree
## Run from the project directory with godot --headless --script res://net/relay.gd

func _initialize() -> void:
	root.add_child(preload("res://net/relay_service.gd").new())
