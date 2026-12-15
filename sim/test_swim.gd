extends SceneTree
## Reproduce reversals, glides and rapid grabs without rendering.
const Pond = preload("pond.gd")
var errors := 0


func _initialize() -> void:
	for n in [0, 2, 8]:
		_carry(n)
	for n in [1, 2, 5, 8]:
		_reversal(n)
	_throw()
	_dock()
	_obstacles()
	_long_turn()
	_impact()
	print("Swim checks complete, %d failures" % errors)
	quit(1 if errors else 0)


func _check(ok: bool, context: String) -> void:
	if not ok:
		errors += 1
		push_error(context)


func _carry(count: int) -> void:
	# Full keyboard input. Use a clear patch of water so that measured
	# braking, coast and turning radius come entirely from fluid forces.
	var sim := Pond.new()
	sim.add_player(1)
	var s := sim.state
	var p: Dictionary = s.players[1]
	p.pos = Vector2(980, -190)
	for i in count:
		sim.segments.give(s, 1, "echo", p.pos - Vector2(71 * (i + 1), 0))
	var launch := PackedFloat32Array()
	for t in 120:
		sim.step(1.0 / 60, {1: {"move": Vector2.RIGHT}})
		launch.append(p.vel.x)
	var cruise: float = p.vel.x
	var t90 := 0
	for i in launch.size():
		if launch[i] >= cruise * 0.9:
			t90 = i + 1
			break
	_check(t90 >= 18 and t90 <= 30, "Acceleration too abrupt or sluggish")
	_check(cruise >= 300 and cruise <= 330, "Cruise outside expected range")
	var start: Vector2 = p.pos
	var carry := 0.0
	var max_turn := 0.0
	for t in 48:
		var direction: Vector2 = p.dir
		sim.step(1.0 / 60, {1: {"move": Vector2.DOWN}})
		max_turn = maxf(max_turn, absf(direction.angle_to(p.dir)))
		if t == 5:
			carry = p.vel.x / cruise
			_check(p.dir.x > 0.9, "Heading snapped to new input")
	var arc: Vector2 = p.pos - start
	_check(carry > 0.5 and carry < 0.85, "Lost momentum in a right-angle turn")
	_check(arc.x > 53 and arc.x < 113 and arc.y > 140, "Expected broad turn")
	_check(max_turn < 0.18 and p.dir.y > 0.93, "Unstable turn")
	var release: Vector2 = p.pos
	for t in 120:
		sim.step(1.0 / 60, {})
	var glide: float = p.pos.distance_to(release)
	_check(glide > 85 and glide < 110, "Coast after turn")
	var settled: Vector2 = p.pos
	for t in 180:
		sim.step(1.0 / 60, {})
	var drift: float = p.pos.distance_to(settled)
	_check(drift < 15, "Resting links propelled the head")
	print(
		(
			"%d links, cruise %.1f t90 %.2fs, carry %.0f%%, turn %s, coast %.1f, drift %.1f"
			% [count, cruise, t90 / 60.0, 100 * carry, arc.round(), glide, drift]
		)
	)


func _reversal(count: int) -> void:
	var sim := Pond.new()
	sim.add_player(1)
	var s: Dictionary = sim.state
	var p: Dictionary = s.players[1]
	p.pos = Vector2(980, 75)
	for i in count:
		sim.segments.give(s, 1, "lantern", p.pos - Vector2(71 * (i + 1), 0))
	var longest := 0.0
	var shortest := 1000.0
	var closest := 1000.0
	var stroke := Vector2.ZERO
	var glide := Vector2.ZERO
	var min_y := 1000.0
	var max_y := -1000.0
	var max_step := 0.0
	var brake_travel := 0.0
	var reversal_start := 0.0
	var brake_time := 0.0
	var start := Time.get_ticks_usec()
	for t in 440:
		var move := Vector2.RIGHT if t < 180 else Vector2.LEFT
		if t == 60:
			stroke = p.pos
		if t == 180:
			stroke = (p.pos - stroke) / 2.0
			reversal_start = p.pos.x
		if t == 338:
			glide = p.pos
		if t >= 338:
			move = Vector2.ZERO
		sim.step(1.0 / 60, {1: {"move": move}})
		if t >= 180 and brake_time == 0.0:
			brake_travel = maxf(brake_travel, p.pos.x - reversal_start)
			if p.vel.x <= 0:
				brake_time = (t - 179) / 60.0
		var prev: Vector2 = p.pos
		var outline: Array[Vector2] = [p.pos]
		var positions := ""
		for i in p.tail:
			var b: Dictionary = s.segments[i]
			var pos: Vector2 = b.pos
			longest = maxf(longest, pos.distance_to(prev))
			shortest = minf(shortest, pos.distance_to(prev))
			for other in outline:
				closest = minf(closest, other.distance_to(pos))
			prev = pos
			outline.append(pos)
			max_step = maxf(max_step, b.vel.length())
			if OS.get_cmdline_user_args().has("--trace"):
				positions += " " + str((pos - p.pos).round())
		if t > 60 and t < 180:
			min_y = minf(min_y, prev.y)
			max_y = maxf(max_y, prev.y)
		if OS.get_cmdline_user_args().has("--trace") and t % 10 == 0 and t >= 150:
			print(t, " ", p.pos.round(), " | ", positions)
	var elapsed := float(Time.get_ticks_usec() - start) / 440.0
	print(
		(
			"%d links, %.0f μs/step. Speed %.1f, lateral travel %.1f, coast %.1f, spacing %.1f..%.1f, min sep %.1f, peak vel %.1f"
			% [
				count,
				elapsed,
				stroke.x,
				max_y - min_y,
				p.pos.distance_to(glide),
				shortest,
				longest,
				closest,
				max_step
			]
		)
	)
	print("Counterthrust stopped the head in %.2fs and %.1f units" % [brake_time, brake_travel])
	_check(stroke.x >= 305 and stroke.x < 350, "Cruise speed outside range")
	_check(brake_time > 0.05 and brake_time < 0.24 and brake_travel < 34, "Reversal braking")
	_check(max_y - min_y > 6.0 and max_y - min_y < 38, "Cell movement lost or excessive")
	_check(longest <= 90 and shortest >= 56 and closest >= 55, "Folding collision in reversal")
	_check(p.pos.distance_to(glide) < 110 and p.pos.distance_to(glide) > 85, "Glide out of bounds")
	_check(s.segments[p.tail.back()].pos.x > p.pos.x + count * 60, "Reversal failed to unfurl")


func _throw() -> void:
	var sim := Pond.new()
	sim.add_player(1)
	var s: Dictionary = sim.state
	var p: Dictionary = s.players[1]
	p.pos = Vector2(1050, 0)
	p.z = 2
	var id: int = sim.segments.give(s, 1, "lantern", p.pos - Vector2(71, 0))
	var b: Dictionary = s.segments[id]
	var c := {"aim": b.pos, "down": true, "target": id, "press": 1}
	sim.step(1.0 / 60, {1: c})
	var dest := Vector2(1240, 220)
	c.aim = dest
	var farthest := 0.0
	for n in 22:
		var prev: Vector2 = b.pos
		c.down = n < 1
		sim.step(1.0 / 60, {1: c})
		farthest = maxf(farthest, prev.distance_to(b.pos))
	print(
		"Flick, max movement/frame %.2f, final error %.2f" % [farthest, b.pos.distance_to(dest)]
	)
	_check(b.pos.distance_to(dest) < 2, "Imprecise landing")
	_check(farthest <= 45, "Instant relocation during throw")
	c.aim = b.pos
	c.down = true
	c.press += 1
	sim.step(1.0 / 60, {1: c})
	c.aim = p.pos
	c.down = false
	for _n in 85:
		sim.step(1.0 / 60, {1: c})
	_check(b.owner == 1 and b.pos.distance_to(p.pos) < 80, "Snap on quick return failed")


func _dock() -> void:
	var sim := Pond.new()
	sim.add_player(1)
	var s: Dictionary = sim.state
	var p: Dictionary = s.players[1]
	p.pos = Vector2(800, 0)
	var id: int = sim.segments.give(s, 1, "echo", p.pos + Vector2(71, 0))
	var b: Dictionary = s.segments[id]
	sim.segments.drop_chain(s, 1, 0)
	b.pos = p.pos + Vector2(345, 90)
	var c := {"aim": b.pos, "down": true, "target": id, "press": 1}
	var farthest := 0.0
	for n in 120:
		var prev: Vector2 = b.pos
		c.aim = c.aim.move_toward(p.pos, 15.0) if n > 0 else prev
		c.down = n < 36
		sim.step(1.0 / 60, {1: c})
		farthest = maxf(farthest, b.pos.distance_to(prev))
	_check(b.owner == 1 and b.pos.distance_to(p.pos) < 80, "Docking failed")
	_check(farthest < 24.0, "Popped too abruptly on reattach")
	print("Docking, max movement/frame %.1f" % farthest)


func _obstacles() -> void:
	var sim := Pond.new()
	sim.add_player(1)
	var s: Dictionary = sim.state
	var p: Dictionary = s.players[1]
	p.pos = Vector2(840, -365)
	p.dir = Vector2.LEFT
	for n in 4:
		sim.segments.give(s, 1, "echo", p.pos + Vector2((n + 1) * 71, 0))
	var far := 0.0
	var closest := 1000.0
	for t in 900:
		var move := Vector2.LEFT if t < 200 else Vector2.from_angle(PI * (t - 200) / 163.0)
		sim.step(1.0 / 60, {1: {"move": move}})
		var prev: Vector2 = p.pos
		for i in p.tail:
			var pos: Vector2 = s.segments[i].pos
			far = maxf(far, prev.distance_to(pos))
			for rock: Vector3 in s.rocks:
				closest = minf(closest, pos.distance_to(Vector2(rock.x, rock.y)) - rock.z)
			prev = pos
	print("Obstacle course, reef clearance %.2f max pitch %.2f" % [closest, far])
	_check(closest >= 29.8 and closest < 31.0 and far <= 105, "Obstacle snag or missed contact")


func _impact() -> void:
	var sim := Pond.new()
	sim.add_player(1)
	var p: Dictionary = sim.state.players[1]
	# Hit the west flank of the reef centered at (435,-428) with radius 113.
	p.pos = Vector2(142., -428.)
	var largest := 0.
	for t in 110:
		sim.step(1. / 60., {1: {"move": Vector2.RIGHT if t < 65 else Vector2.LEFT}})
		largest = maxf(largest, p.squeeze.x)
		_check(p.squeeze.length() <= 1.001 and p.pos.x <= 287.01, "Impact overshoot")
	_check(largest > .32 and p.squeeze.length() < .01, "Contact should compress and release")
	print("Contact strain %.2f, after recovery %.4f" % [largest, p.squeeze.length()])


func _long_turn() -> void:
	var sim := Pond.new()
	sim.add_player(1)
	var s: Dictionary = sim.state
	# Isolate a single outcrop to exercise sustained contact through several
	# full turns without the boundaries and other rocks breaking the loop.
	var center := Vector2(810, 0)
	s.rocks = [Vector3(center.x, center.y, 200)]
	var p: Dictionary = s.players[1]
	p.pos = center + Vector2(0, 235)
	p.dir = Vector2.LEFT
	for n in 7:
		sim.segments.give(s, 1, "echo", p.pos + Vector2((n + 1) * 71, 0))
	var longest := 0.0
	var pitch_min := 1000.0
	for t in 1300:
		var radial: Vector2 = (p.pos - center).normalized()
		var tangent := radial.orthogonal() if t < 515 or t >= 1050 else -radial.orthogonal()
		sim.step(1.0 / 60, {1: {"move": (tangent - radial * 0.48).normalized()}})
		var prev: Vector2 = p.pos
		for i in p.tail:
			var pos: Vector2 = s.segments[i].pos
			longest = maxf(longest, prev.distance_to(pos))
			pitch_min = minf(pitch_min, prev.distance_to(pos))
			prev = pos
	print("Long tail circle, spacing %.1f..%.1f" % [pitch_min, longest])
	_check(longest < 105 and pitch_min > 47, "Long tail compressed against rock")
