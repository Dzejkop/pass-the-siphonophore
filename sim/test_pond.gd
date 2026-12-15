extends SceneTree
## Run with godot --headless --path . --script res://sim/test_pond.gd
const Pond = preload("pond.gd")
const Habitat = preload("habitat.gd")
var sim
var s: Dictionary
var commands: Dictionary
var errors := 0


func _initialize() -> void:
	_startup()
	_proximity()
	_collection()
	_sharing()
	_echo()
	_tail()
	_collisions()
	_bounds()
	print("Pond checks complete, %d failures" % errors)
	quit(1 if errors else 0)


func _check(ok: bool, context: String) -> void:
	if not ok:
		errors += 1
		push_error(context)


func _start(count: int) -> void:
	sim = Pond.new()
	s = sim.state
	commands = {}
	for i in count:
		sim.add_player(i + 1)
		commands[i + 1] = {"move": Vector2.ZERO, "press": 0, "depth": 0, "recall": 0}


func _run(frames := 1) -> void:
	for _t in frames:
		sim.step(1.0 / 60.0, commands)


func _swim(to: Vector2, who := 1) -> void:
	var head: Dictionary = s.players[who]
	for _t in 500:
		var delta: Vector2 = to - head.pos
		# Test pilot starts braking before the waypoint now that a released
		# key leaves enough momentum to coast over a full body length.
		commands[who].move = ((delta - head.vel * 0.21) / 61.0).limit_length()
		_run()
		if delta.length() <= 5.0:
			break
	commands[who].move = Vector2.ZERO
	_run(20)
	_check(head.pos.distance_to(to) < 20, "Missed %s from %s" % [to, head.pos])


func _drag(target: int, dest: Vector2, who := 1) -> void:
	var c: Dictionary = commands[who]
	c.press += 1
	c.target = target
	c.aim = s.segments[target].pos
	c.down = true
	_run()
	c.aim = dest
	_run()
	c.down = false
	_run(13) # Include the critically damped landing of a one-frame flick.


func _click(target: int, who := 1) -> void:
	var c: Dictionary = commands[who]
	c.press += 1
	c.target = target
	c.aim = s.segments[target].pos
	c.down = false
	_run(3)


func _startup() -> void:
	_start(0)
	_check(s.segments.keys() == [1, 2], "Expected exactly two cells before anyone joins")
	sim.add_player(1)
	sim.add_player(2)
	sim.remove_player(2)
	sim.add_player(2)
	_check(s.players[1].pos == Vector2(-380, 70), "Player spawn moved")
	_run(1800)
	_check(s.segments.keys() == [1, 2], "A join or disconnect duplicated cells")
	_check(s.players[1].tail.is_empty() and s.players[2].tail.is_empty(), "Automatic pickup")
	for id in [1, 2]:
		var b: Dictionary = s.segments[id]
		var at := Vector2(-204, -18) if id == 1 else Vector2(-120, 125)
		_check(b.kind == ("lantern" if id == 1 else "echo"), "Wrong cell type")
		_check(b.z == Habitat.MID and b.pos == at and b.vel == Vector2.ZERO, "Idle drift")
		_check(not b.on and not b.recording and b.glow == 0 and not b.owner and not b.holder, "Not loose")
		_check(b.phase > 1., "Idle cells should still pulse")
	# Far from origin, rounding must not sustain motion after a bump.
	var extra: int = sim.segments.spawn(s, "echo", Vector2(2830, 0), Habitat.LOW)
	var b: Dictionary = s.segments[extra]
	b.vel = Vector2(61, 15)
	_run(180)
	var rest: Vector2 = b.pos
	_run(600)
	_check(b.pos == rest and b.vel == Vector2.ZERO and b.z == Habitat.LOW, "Persistent drift after a bump")


func _proximity() -> void:
	_start(1)
	var p: Dictionary = s.players[1]
	var lamp: Dictionary = s.segments[1]
	var initial: Vector2 = lamp.pos
	commands[1].signal_on = true
	_swim(initial)
	_check(lamp.pos.distance_to(initial) >= 60, "Head didn't push a loose cell")
	_check(p.tail.is_empty() and not lamp.owner and not lamp.on, "Contact or glow auto-collected a cell")
	_swim(Vector2(720, 0))
	_drag(1, p.pos)
	commands[1].recall += 1
	_run()
	_check(p.tail.is_empty() and not lamp.holder, "Grab or whistle exceeded reach")


func _collection() -> void:
	_start(1)
	var p: Dictionary = s.players[1]
	var lamp: Dictionary = s.segments[1]
	var echo: Dictionary = s.segments[2]
	var c: Dictionary = commands[1]
	c.depth += 1
	_run()
	_drag(1, p.pos)
	c.recall += 1
	_run()
	_check(p.tail.is_empty() and lamp.z == Habitat.MID, "Grab or recall across planes")
	c.depth -= 1
	_run()
	_drag(1, p.pos)
	_run(75)
	_check(p.tail == [1] and lamp.owner == 1, "Drag onto head")
	_drag(2, lamp.pos)
	_run(90)
	_check(p.tail == [1, 2] and echo.owner == 1, "Drag onto tail")
	_click(1)
	_run(12)
	_check(lamp.on and lamp.glow > 0.9, "Attached Lantern did not light")
	_drag(1, Vector2(-182, -72))
	_check(p.tail.is_empty() and not lamp.owner and not echo.owner, "Middle pull kept linked cells")
	_check(lamp.pos.distance_to(Vector2(-182, -72)) < 2, "Flick did not land on target")
	c.recall += 1
	_run(80)
	_check(p.tail == [2] and not lamp.owner and lamp.on, "Whistle moved a lit cell")
	_click(1)
	c.recall += 1
	_run(90)
	_check(p.tail == [2, 1] and not lamp.on, "Inactive Lantern did not return")


func _sharing() -> void:
	_start(2)
	var p: Dictionary = s.players[1]
	var guest: Dictionary = s.players[2]
	var lamp: Dictionary = s.segments[1]
	_click(1)
	for id in [1, 2]:
		commands[id].press += 1
		commands[id].target = 1
		commands[id].aim = lamp.pos
		commands[id].down = true
	_run()
	_check(lamp.holder == 1, "Overlapping grabs must have one winner")
	commands[1].aim = p.pos
	commands[1].down = false
	commands[2].down = false
	_run(80)
	_drag(1, guest.pos, 2)
	_check(p.tail == [1] and guest.tail.is_empty() and lamp.owner == 1, "Stole attached cell")
	_drag(1, Vector2(-244, -143))
	_drag(1, guest.pos, 2)
	_run(80)
	_check(guest.tail == [1] and p.tail.is_empty() and lamp.on, "Failed to share lit Lantern")
	commands[2].depth += 1
	_run()
	_check(lamp.z == Habitat.HIGH and p.z == Habitat.MID, "Depth leaked across colonies")
	sim.remove_player(2)
	_check(not lamp.owner and not lamp.holder and lamp.on, "Disconnect lost Lantern")
	commands[1].depth += 1
	_run()
	var c: Dictionary = commands[1]
	c.press += 1
	c.aim = lamp.pos
	c.down = true
	c.target = 1
	_run()
	c.aim += Vector2(52, 80)
	_run()
	_check(lamp.holder == 1 and p.held == 1, "Pickup after disconnect")
	sim.remove_player(1)
	_check(not lamp.holder and not sim.segments.hands.has(1), "Disconnect during drag kept reservation")


func _echo() -> void:
	_start(1)
	var echo: Dictionary = s.segments[2]
	var c: Dictionary = commands[1]
	_click(2)
	_check(echo.recording and echo.on and not echo.owner, "Loose Echo did not start recording")
	c.flash = 1
	_run(12)
	_check(echo.glow > .5, "Echo missed a flash")
	c.recall += 1
	_run(180)
	_check(not echo.recording and echo.glow > .5 and not echo.owner, "Whistle or playback displaced Echo")
	_run(55)
	_check(echo.glow == 0, "Playback lost the silent part of the loop")
	_run(125)
	_check(echo.glow > .5, "Echo did not repeat")
	_click(2)
	_run(12)
	_check(not echo.on and not echo.recording and echo.glow == 0, "Echo failed to stop")


func _tail() -> void:
	_start(1)
	var p: Dictionary = s.players[1]
	commands[1].recall += 1
	_run(120)
	_check(p.tail == [1, 2], "Whistle did not collect both starting cells")
	var extra: int = sim.segments.give(s, 1, "echo", s.segments[2].pos - Vector2(71, 0))
	_drag(2, Vector2(-1025, -85))
	_check(p.tail == [1] and not s.segments[2].owner and not s.segments[extra].owner, "Middle pull failed")
	_check(p.pos.distance_to(s.segments[2].pos) <= 466, "Reach exceeded")
	_drag(2, Vector2(-640, 0))
	commands[1].recall += 1
	_run(120)
	_check(p.tail.size() == 3, "Whistle missed dropped pieces")


func _collisions() -> void:
	_start(2)
	var guest: Dictionary = s.players[2]
	var tip := Vector2(-451, 70)
	var id: int = sim.segments.give(s, 1, "echo", tip)
	guest.pos = tip
	_run(12)
	_check(s.segments[id].pos.distance_to(guest.pos) >= 60.9, "Tail clipped through another player")
	commands[2].depth = 1
	_run(110)
	guest.pos = s.segments[id].pos
	_run(10)
	_check(s.segments[id].pos.distance_to(guest.pos) < 40, "Collision across depths")


func _bounds() -> void:
	_start(1)
	var p: Dictionary = s.players[1]
	for side in [Vector2.RIGHT, Vector2.LEFT, Vector2.DOWN, Vector2.UP]:
		var limit: Vector2 = Vector2(3300, 720) if side.x + side.y > 0 else Vector2(1050, 720)
		var edge: Vector2 = side * limit + Vector2(210 * absf(side.y), 0)
		p.pos = edge - 130 * side
		p.vel = Vector2.ZERO
		commands[1].move = side
		_run(75)
		_check(p.pos.distance_to(edge - 35 * side) < .1, "Wrong pond edge " + str(side))
