extends SceneTree
## Optical regression capture. Run from the imported Godot project in a
## graphical session at 1440x900. The chart exists only in this test.
##
##   godot --resolution 1440x900 --script res://tools/test_optics.gd
##   python tools/assess_optics.py
##
## Both commands use CAPTURE_DIR (an absolute path) or build/optics by default.
## A successful run writes eight PNGs and optics.json. The second command
## checks for a displaced image through one and two layers of living tissue.

const AT := Vector2(650., -20.)
const BACK := AT + Vector2(25., 6.)
const ZOOM := 2.84
const CHART := Vector2i(512, 320)
const PATCH := 3

var dest := OS.get_environment("CAPTURE_DIR")
var board := StandardMaterial3D.new()
var game


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		printerr("Optics capture requires a graphical session. Omit --headless.")
		quit(1)
		return
	if dest.is_empty():
		dest = ProjectSettings.globalize_path("res://build/optics")
	if not dest.is_absolute_path() or DirAccess.make_dir_recursive_absolute(dest) != OK:
		printerr("Set CAPTURE_DIR to a writable absolute path.")
		quit(1)
		return
	# Prevent a failed capture from leaving a valid manifest for stale frames.
	if not _manifest({"incomplete": true}):
		quit(1)
		return
	_run.call_deferred()


func _manifest(values: Dictionary) -> bool:
	var out := FileAccess.open(dest.path_join("optics.json"), FileAccess.WRITE)
	if out == null:
		printerr("Cannot write optics.json in ", dest)
		return false
	out.store_string(JSON.stringify(values))
	out.close()
	return true


func _chart(reverse: bool) -> ImageTexture:
	# Differencing complementary random fields isolates background detail from
	# additive highlights. The registration marks sit outside the test area.
	var rng := RandomNumberGenerator.new()
	rng.seed = 241873
	var img := Image.create(CHART.x, CHART.y, false, Image.FORMAT_RGB8)
	for y in range(0, CHART.y, PATCH):
		for x in range(0, CHART.x, PATCH):
			var c := Color(
				rng.randf_range(.07, .86), rng.randf_range(.07, .86), rng.randf_range(.07, .86)
			)
			var bounds := Rect2i(x, y, mini(PATCH, CHART.x - x), mini(PATCH, CHART.y - y))
			img.fill_rect(bounds, c.inverted() if reverse else c)
	for i in range(1, 6):
		img.fill_rect(Rect2i(12 + i * 9, 12, 5, 4 * i), Color.BLACK)
		img.fill_rect(Rect2i(238, 24 + 5 * i, 8 * i, 2), Color.WHITE)
	img.fill_rect(Rect2i(18, 65, 5, 205), Color("e2f655"))
	img.fill_rect(Rect2i(376, 293, 117, 6), Color("ff6344"))
	return ImageTexture.create_from_image(img)


func _mount() -> void:
	# The chart replaces a patch of seabed in actual 3D world coordinates.
	var stage := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(CHART) * .72
	stage.mesh = quad
	stage.position = Vector3(AT.x, -AT.y, 3.)
	board.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	board.cull_mode = BaseMaterial3D.CULL_DISABLED
	board.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	stage.material_override = board
	game.view.add_child(stage)


func _pair(label: String, charts: Array) -> bool:
	for index in charts.size():
		board.albedo_texture = charts[index]
		# Let changes in texture and backbuffer visibility reach the renderer.
		for k in 2:
			await process_frame
		await RenderingServer.frame_post_draw
		var img := root.get_texture().get_image()
		var name := label + ("_a.png" if index == 0 else "_b.png")
		if img == null or img.is_empty() or img.save_png(dest.path_join(name)) != OK:
			printerr("Capture failed for ", name)
			return false
		print("Saved ", name, " ", img.get_size())
	return true


func _run() -> void:
	game = load("res://game/pond.tscn").instantiate()
	root.add_child(game)
	game.set_process(false)
	game.set_physics_process(false)
	game.set_process_input(false)
	game.hud.hide()
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
	await process_frame

	var v = game.view
	v.drift.visible = false
	v.lens.visible = false
	v.center = AT
	v.zoom = ZOOM
	v._wide = ZOOM
	v.focus = 1.
	var s: Dictionary = game.sim.state
	s.players[1].pos = AT
	s.players[1].z = 1
	# Isolate the test pair from loose cells in the starter pond.
	s.segments.clear()
	s.time = 2.
	_mount()
	var charts := [_chart(false), _chart(true)]
	board.albedo_texture = charts[0]
	v.present(s, 1, 0.)
	Engine.time_scale = 0.
	var pos: Vector2 = v.screen(AT)
	var behind: Vector2 = v.screen(BACK)
	var metadata := {
		"span": [v.span.x, v.span.y],
		"front": [pos.x, pos.y],
		"rear": [behind.x, behind.y],
		"radius": v.cells.HEAD_RADIUS * v.zoom,
		"zoom": v.zoom
	}
	for i in 4:
		await process_frame
	v.cells.visible = false
	if not (await _pair("bare", charts)):
		quit(1)
		return
	v.cells.visible = true
	if not (await _pair("front", charts)):
		quit(1)
		return
	game.sim.add_player(2)
	s.players[2].pos = BACK
	s.players[2].z = 0
	s.players[2].dir = Vector2.LEFT
	v.cells.present(v, 0.)
	if not (await _pair("both", charts)):
		quit(1)
		return

	# Retain observer identity and camera focus for the rear-only reference.
	s.players[1].pos = Vector2(-385., 0.)
	v.cells.present(v, 0.)
	if not (await _pair("rear", charts)):
		quit(1)
		return
	print("Optics captures in ", dest)
	quit(0 if _manifest(metadata) else 1)
