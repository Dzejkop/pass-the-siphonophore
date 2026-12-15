extends SceneTree
## Exercise complete routes with WASD steering at three input intervals.
const Pond = preload("res://sim/pond.gd")
const Habitat = preload("res://sim/habitat.gd")
var game
var p: Dictionary
var c: Dictionary
var checks := 0
var failures := 0
var trial := ""


func _initialize():
	for depth in [Habitat.LOW, Habitat.MID, Habitat.HIGH]:
		for beat in [5, 7, 9]:
			_run(depth, beat)
	print("Discrete keyboard routes, ", checks, " checks, ", failures, " failures")
	quit(1 if failures > 0 else 0)


func _start():
	game = Pond.new()
	game.add_player(1)
	p = game.state.players[1]
	c = {
		"move": Vector2.ZERO,
		"aim": p.pos,
		"press": 0,
		"down": false,
		"target": 0,
		"signal_on": false,
		"flash": 0,
		"depth": 0,
		"recall": 0
	}


func _check(ok: bool, name: String) -> bool:
	checks += 1
	if not ok:
		print(
			"FAIL ",
			trial,
			" at ",
			name,
			" t=",
			game.state.time,
			" x=",
			p.pos,
			" v=",
			p.vel,
			" z=",
			p.z
		)
		failures += 1
	return ok


func _frames(keys: Vector2, count: int):
	assert(keys.x in [-1., 0., 1.] and keys.y in [-1., 0., 1.])
	c.move = keys.normalized()
	for n in count:
		game.step(1. / 60., {1: c})


func _wait(frames: int):
	_frames(Vector2.ZERO, frames)


func _depth(d: int):
	c.depth += d
	_wait(8)


func _mouse(id: int, target: Vector2, drag: bool):
	var grab: Vector2 = game.state.segments[id].pos
	c.aim = grab
	c.target = id
	c.down = true
	c.press += 1
	_wait(4)
	if drag:
		for n in 24:
			c.aim = grab.lerp(target, (n + 1) / 24.)
			_wait(1)
	c.down = false
	_wait(16)


func _go_to(goal: Vector2, beat: int, tolerance: float) -> bool:
	# Reconsider keys in chunks of 83–150 ms, with one coast estimate and
	# discrete movement only. No simulation correction or teleport.
	for n in 90:
		var gap: Vector2 = goal - p.pos - p.vel * .26
		var x := signf(gap.x) if absf(gap.x) > tolerance else 0.
		var y := signf(gap.y) if absf(gap.y) > tolerance else 0.
		if x == 0. and y == 0.:
			_wait(40)
			return true
		_frames(Vector2(x, y), beat)
	return false


func _run(depth: int, beat: int):
	trial = "plane %d, %d-frame holds" % [depth, beat]
	_start()
	var s: Dictionary = game.state
	c.recall += 1
	_wait(100)
	if not _check(p.tail == [1, 2], "collect both"):
		return
	_depth(depth - p.z)
	_check(p.z == depth and s.segments[1].z == depth and s.segments[2].z == depth, "chain depth")
	# Cross the pond's center, then pass well away from the horizontal axis.
	# All three planes should be open and the entire tail must follow.
	for at in [Vector2.ZERO, Vector2(1450, 120)]:
		if not _check(_go_to(at, beat, 28.) and p.pos.distance_to(at) < 58., "reach " + str(at)):
			return
		_check(p.pos.distance_to(s.segments[2].pos) < 160., "tail held back")
	var drop := Vector2(1770, 98)
	_mouse(2, drop, true)
	_check(p.tail == [1] and s.segments[2].pos.distance_to(drop) < 2., "place Echo")
	if not _check(_go_to(Vector2(1930, -96), beat, 28.), "pass Echo"):
		return
	_check(s.segments[1].pos.x > 1750. and p.tail == [1], "free passage with Lantern")
	_mouse(2, s.segments[1].pos, true)
	_check(p.tail == [1, 2], "retrieve Echo")
	_mouse(1, p.pos, false)
	_check(s.segments[1].on, "activate Lantern")
	# Move through every depth in both directions in the eastern half.
	for z in [Habitat.HIGH, Habitat.MID, Habitat.LOW, Habitat.MID, Habitat.HIGH, Habitat.LOW]:
		_depth(z - p.z)
		_check(p.z == z and s.segments[1].z == z and s.segments[2].z == z, "change depth")
	_check(_go_to(Vector2(2140, 0), beat, 28.) and p.pos.x > 2100., "far water")
	_check(p.tail == [1, 2] and s.segments.size() == 2, "unrequested cells")
	print("PASS ", trial, " at ", snappedf(game.state.time, .01), " s")
