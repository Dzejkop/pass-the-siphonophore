extends SceneTree
## Run with godot --headless --script res://sim/test_puzzle.gd
const Pond = preload("pond.gd")
const Puzzle = preload("puzzle.gd")
const Habitat = preload("habitat.gd")

var errors := 0


func _initialize() -> void:
	_test_scaling()
	_test_roles_and_depth_lock()
	_test_push_asymmetry_and_torque()
	_test_wall_collision()
	_test_goal_solve()
	print("Puzzle checks complete, %d failures" % errors)
	quit(1 if errors else 0)


func _check(ok: bool, msg: String) -> void:
	if not ok:
		errors += 1
		push_error(msg)


func _test_scaling() -> void:
	var small := Puzzle.generate(1, 2, 42)
	var target := Puzzle.generate(2, 6, 42)
	var medium := Puzzle.generate(3, 18, 42)
	var large := Puzzle.generate(4, 80, 42)

	_check(small.piece.mass < target.piece.mass, "Target (6) mass should exceed small (2)")
	_check(target.piece.mass < medium.piece.mass, "Medium (18) mass should exceed target (6)")
	_check(medium.piece.mass < large.piece.mass, "Large (80) mass should exceed medium (18)")
	_check(small.walls.size() < large.walls.size(), "Large puzzle should have more walls than small")
	_check(large.piece.capsules.size() > target.piece.capsules.size(), "Large puzzle should add extra branch")
	# Determinism check
	var dup := Puzzle.generate(2, 6, 42)
	_check(dup.goal.pos == target.goal.pos and dup.walls == target.walls, "Seeded generation must be deterministic")
	# Goal must never overlap any Habitat.REEF rock across seeds.
	for s in range(1, 21):
		var p := Puzzle.generate(s, 6, s * 19 + 3)
		for rock: Vector3 in Habitat.REEF:
			var d: float = p.goal.pos.distance_to(Vector2(rock.x, rock.y))
			_check(d >= rock.z + p.goal.radius, "Goal overlaps reef rock on seed %d (d=%.1f)" % [s, d])


func _test_roles_and_depth_lock() -> void:
	var sim := Pond.new()
	sim.start_puzzle(1, 6, 101)
	for i in range(1, 8):
		sim.add_player(i)
	var thrusters := 0
	var flares := 0
	for id in sim.state.players:
		if sim.state.players[id].role == Puzzle.ROLE_FLARE:
			flares += 1
		else:
			thrusters += 1
	_check(sim.state.segments.is_empty(), "Puzzle mode should clear stray sandbox starter cells")
	_check(sim.state.players[1].role == Puzzle.ROLE_THRUSTER, "Player 1 should be thruster")
	_check(sim.state.players[2].role == Puzzle.ROLE_FLARE, "Player 2 should be flare")
	_check(thrusters == 5 and flares == 2, "7 players should split 5 thrusters / 2 flares, got %d/%d" % [thrusters, flares])

	# Depth changes must be ignored while puzzle mode is active.
	var cmds := {1: {"move": Vector2.ZERO, "depth": 3, "flash": 1, "press": 0, "recall": 0}}
	sim.step(1.0 / 60.0, cmds)
	_check(sim.state.players[1].z == Habitat.MID, "Depth should remain locked to MID in puzzle mode")
	_check(sim.state.players[1].ping_age == 0.0, "Flashing should trigger a ping wave")


func _test_push_asymmetry_and_torque() -> void:
	# Compare how far a single thruster vs a single flare pushes the T-shape in 1.5s.
	var thruster_disp := _measure_push(Puzzle.ROLE_THRUSTER, 0.0)
	var flare_disp := _measure_push(Puzzle.ROLE_FLARE, 0.0)
	_check(thruster_disp > 18.0, "Thruster should meaningfully move T-shape, got %.2f" % thruster_disp)
	_check(thruster_disp > flare_disp * 4.0, "Thruster (%.2f) should push much harder than Flare (%.2f)" % [thruster_disp, flare_disp])

	# Pushing off-center on the top crossbar arm should produce clockwise rotation.
	var sim := Pond.new()
	sim.start_puzzle(1, 6, 7)
	sim.add_player(1, Puzzle.ROLE_THRUSTER)
	var piece: Dictionary = sim.state.puzzle.piece
	# Position thruster just to the left of the top end of the crossbar capsule.
	var crossbar: Vector4 = Puzzle.world_capsules(piece)[0]
	sim.state.players[1].pos = Vector2(crossbar.x - 62.0, crossbar.y)
	var cmds := {1: {"move": Vector2.RIGHT, "depth": 0, "flash": 0, "press": 0, "recall": 0}}
	for _t in 90:
		sim.step(1.0 / 60.0, cmds)
	_check(absf(piece.angle) > 0.12, "Off-center thruster push should rotate T-shape, angle=%.3f" % piece.angle)


func _measure_push(role: String, y_offset: float) -> float:
	var sim := Pond.new()
	sim.start_puzzle(1, 6, 7)
	sim.add_player(1, role)
	var piece: Dictionary = sim.state.puzzle.piece
	var start_x: float = piece.pos.x
	sim.state.players[1].pos = piece.pos + Vector2(-95.0, y_offset)
	var cmds := {1: {"move": Vector2.RIGHT, "depth": 0, "flash": 0, "press": 0, "recall": 0}}
	for _t in 90:
		sim.step(1.0 / 60.0, cmds)
	return piece.pos.x - start_x


func _test_wall_collision() -> void:
	var sim := Pond.new()
	sim.start_puzzle(1, 6, 7)
	var piece: Dictionary = sim.state.puzzle.piece
	# Place a solid vertical wall right in front of the piece and shove the piece toward it.
	sim.state.puzzle.walls = [Vector4(piece.pos.x + 240.0, -700.0, piece.pos.x + 240.0, 700.0)]
	piece.vel = Vector2(220.0, 0.0)
	for _t in 120:
		piece.vel.x = maxf(piece.vel.x, 120.0)
		sim.step(1.0 / 60.0, {})
	_check(piece.pos.x < sim.state.puzzle.walls[0].x, "T-shape must not tunnel through a solid wall")


func _test_goal_solve() -> void:
	var sim := Pond.new()
	sim.start_puzzle(1, 6, 7)
	var puz: Dictionary = sim.state.puzzle
	puz.piece.pos = puz.goal.pos
	puz.piece.vel = Vector2.ZERO
	for _t in 90:  # 1.5s > SOLVE_HOLD (1.2s)
		sim.step(1.0 / 60.0, {})
	_check(puz.solved == true, "Resting in goal for >1.2s should mark puzzle solved")
	_check(puz.reset_timer > 0.0, "Solved puzzle should start reset countdown")
