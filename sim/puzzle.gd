extends RefCounted
## Adaptive T-shape cooperative puzzle generator and deterministic 2D rigid-body solver.
## The relic is represented as exact smooth capsules (crossbar + stem + optional branch)
## so physics collision and the optical shader match 1:1 with zero gaps.

const Habitat = preload("habitat.gd")
const ROLE_THRUSTER := "thruster"
const ROLE_FLARE := "flare"

const THRUSTER_PUSH := 1.0
const FLARE_PUSH := 0.08
const DEFAULT_DURATION := 3600.0  # 1 hour for testing; configurable on server
const RESET_DELAY := 15.0         # Seconds to celebrate after solve before next puzzle
const SOLVE_HOLD := 1.2           # Seconds the piece must rest inside the goal

const BOUNDS_MIN := Vector2(-1050.0, -720.0)
const BOUNDS_MAX := Vector2(3300.0, 720.0)


static func generate(
	puzzle_id: int = 1,
	peak_players: int = 6,
	seed_value: int = 0,
	duration: float = DEFAULT_DURATION
) -> Dictionary:
	var eff_peak := clampi(peak_players, 1, 100)
	var actual_seed := seed_value if seed_value != 0 else (puzzle_id * 2654435761 + eff_peak * 97 + 1337)
	var rng := RandomNumberGenerator.new()
	rng.seed = actual_seed

	var gate_count := 1
	var scale := 0.88
	var mass := 2.8
	var extra_branch := false
	if eff_peak <= 4:
		gate_count = 1
		scale = 0.88
		mass = 2.6 + eff_peak * 0.2
	elif eff_peak <= 9:
		# Primary target: 5-7 players.
		gate_count = 2
		scale = 1.0
		mass = 3.8 + (eff_peak - 4) * 0.45
	elif eff_peak <= 25:
		gate_count = 3
		scale = 1.12
		mass = 6.5 + (eff_peak - 9) * 0.35
	else:
		gate_count = 4
		scale = 1.22
		mass = 12.0 + (eff_peak - 25) * 0.22
		extra_branch = true

	var cap_r := 30.0 * scale
	var crossbar_half := 162.0 * scale
	var stem_len := 168.0 * scale
	var capsules := _build_t_capsules(crossbar_half, stem_len, extra_branch, scale)

	# Compute moment of inertia by sampling evenly along each capsule.
	var samples := _sample_local_points(capsules, 7)
	var inertia := 0.0
	var smass := mass / float(maxi(1, samples.size()))
	for pt: Vector2 in samples:
		inertia += smass * (pt.length_squared() + 0.5 * cap_r * cap_r)
	inertia = maxf(inertia, mass * 9500.0)

	# Guarantee each baffle gate blocks the straight crossbar but fits when rotated 90 deg.
	var crossbar_span := crossbar_half * 2.0 + cap_r * 2.0
	var stem_span := stem_len + cap_r * 2.0
	var gate_gap := clampf(stem_span + 78.0 * scale, stem_span + 64.0, crossbar_span - 52.0)

	var walls: Array = []
	var wall_radius := 28.0
	var start_x := -320.0
	var end_x := 2520.0
	var course_span := end_x - start_x
	var step_x := course_span / float(gate_count + 1)

	for g in gate_count:
		var gx := start_x + step_x * float(g + 1) + rng.randf_range(-55.0, 55.0)
		var side := -1.0 if (g % 2 == 0) else 1.0
		var max_shift := 720.0 - gate_gap * 0.5 - 110.0
		var gap_y := side * rng.randf_range(max_shift * 0.25, max_shift * 0.72)
		var top_end := gap_y - gate_gap * 0.5
		var bot_start := gap_y + gate_gap * 0.5
		if top_end > BOUNDS_MIN.y + 40.0:
			walls.append(Vector4(gx, BOUNDS_MIN.y, gx, top_end))
		if bot_start < BOUNDS_MAX.y - 40.0:
			walls.append(Vector4(gx, bot_start, gx, BOUNDS_MAX.y))
		if gate_count >= 2 and g < gate_count - 1:
			var mid_x := gx + step_x * 0.5
			var fin_y := -side * rng.randf_range(240.0, 410.0)
			var fin_half := 95.0 + rng.randf_range(0.0, 45.0)
			var tilt := side * rng.randf_range(0.25, 0.55)
			var dir := Vector2.from_angle(tilt) * fin_half
			walls.append(Vector4(mid_x - dir.x, fin_y - dir.y, mid_x + dir.x, fin_y + dir.y))

	var goal_radius := 185.0 * clampf(scale, 0.95, 1.15)
	var goal_pos := _pick_clear_pos(rng, Vector2(2620.0, -140.0), Vector2(2920.0, 280.0), goal_radius + 45.0, walls, wall_radius)
	var start_pos := _pick_clear_pos(rng, Vector2(-620.0, -140.0), Vector2(-460.0, 140.0), crossbar_half + cap_r + 20.0, walls, wall_radius)

	return {
		"id": puzzle_id,
		"seed": actual_seed,
		"peak_players": eff_peak,
		"duration": duration,
		"elapsed": 0.0,
		"solved": false,
		"solve_hold": 0.0,
		"solved_at": -1.0,
		"reset_timer": 0.0,
		"wall_radius": wall_radius,
		"walls": walls,
		"goal": {
			"pos": goal_pos,
			"radius": goal_radius,
		},
		"piece": {
			"pos": start_pos,
			"angle": 0.0,
			"vel": Vector2.ZERO,
			"ang_vel": 0.0,
			"mass": mass,
			"inertia": inertia,
			"radius": cap_r,
			"capsules": capsules,
			"push_energy": 0.0,
			"push_point": Vector2.ZERO,
		},
	}


static func _pick_clear_pos(
	rng: RandomNumberGenerator,
	lo: Vector2,
	hi: Vector2,
	clearance: float,
	walls: Array,
	wall_radius: float
) -> Vector2:
	var best := (lo + hi) * 0.5
	var best_margin := -1.0e9
	for _i in 48:
		var cand := Vector2(rng.randf_range(lo.x, hi.x), rng.randf_range(lo.y, hi.y))
		var margin := 1.0e9
		for rock: Vector3 in Habitat.REEF:
			margin = minf(margin, cand.distance_to(Vector2(rock.x, rock.y)) - (rock.z + clearance))
		for w: Vector4 in walls:
			var cp := closest_point_on_segment(cand, Vector2(w.x, w.y), Vector2(w.z, w.w))
			margin = minf(margin, cand.distance_to(cp) - (wall_radius + clearance))
		if margin >= 0.0:
			return cand
		if margin > best_margin:
			best_margin = margin
			best = cand
	return best


static func _build_t_capsules(
	crossbar_half: float,
	stem_len: float,
	extra_branch: bool,
	scale: float
) -> Array:
	var raw: Array[Vector4] = [
		Vector4(0.0, -crossbar_half, 0.0, crossbar_half),
		Vector4(0.0, 0.0, stem_len, 0.0),
	]
	if extra_branch:
		raw.append(Vector4(stem_len, 0.0, stem_len, 86.0 * scale))

	# Center around length-weighted centroid so torque pivots naturally.
	var total_len := 0.0
	var centroid := Vector2.ZERO
	for c in raw:
		var a := Vector2(c.x, c.y)
		var b := Vector2(c.z, c.w)
		var l := a.distance_to(b)
		centroid += (a + b) * 0.5 * l
		total_len += l
	if total_len > 1.0e-4:
		centroid /= total_len

	var centered: Array = []
	for c in raw:
		centered.append(Vector4(c.x - centroid.x, c.y - centroid.y, c.z - centroid.x, c.w - centroid.y))
	return centered


static func _sample_local_points(capsules: Array, per_capsule: int) -> Array[Vector2]:
	var pts: Array[Vector2] = []
	for c: Vector4 in capsules:
		var a := Vector2(c.x, c.y)
		var b := Vector2(c.z, c.w)
		for i in per_capsule:
			var t := float(i) / float(maxi(1, per_capsule - 1))
			pts.append(a.lerp(b, t))
	return pts


static func world_capsules(piece: Dictionary) -> Array[Vector4]:
	var out: Array[Vector4] = []
	var pos: Vector2 = piece.pos
	var ang: float = piece.angle
	var ca := cos(ang)
	var sa := sin(ang)
	for c: Vector4 in piece.capsules:
		var ax := pos.x + c.x * ca - c.y * sa
		var ay := pos.y + c.x * sa + c.y * ca
		var bx := pos.x + c.z * ca - c.w * sa
		var by := pos.y + c.z * sa + c.w * ca
		out.append(Vector4(ax, ay, bx, by))
	return out


static func _local_pt_to_world(piece: Dictionary, local_pt: Vector2) -> Vector2:
	var pos: Vector2 = piece.pos
	var ang: float = piece.angle
	var ca := cos(ang)
	var sa := sin(ang)
	return Vector2(pos.x + local_pt.x * ca - local_pt.y * sa, pos.y + local_pt.x * sa + local_pt.y * ca)


static func closest_point_on_segment(p: Vector2, a: Vector2, b: Vector2) -> Vector2:
	var ab := b - a
	var denom := ab.length_squared()
	if denom <= 1.0e-6:
		return a
	var t := clampf((p - a).dot(ab) / denom, 0.0, 1.0)
	return a + ab * t


static func closest_points_segments(a1: Vector2, b1: Vector2, a2: Vector2, b2: Vector2) -> Array[Vector2]:
	# Check endpoint-to-segment pairs and interior crossing for exact 2D segment distance.
	var best_p1 := a1
	var best_p2 := closest_point_on_segment(a1, a2, b2)
	var best_d2 := best_p1.distance_squared_to(best_p2)

	var candidates := [
		[b1, closest_point_on_segment(b1, a2, b2)],
		[closest_point_on_segment(a2, a1, b1), a2],
		[closest_point_on_segment(b2, a1, b1), b2],
	]
	for pair in candidates:
		var p1: Vector2 = pair[0]
		var p2: Vector2 = pair[1]
		var d2 := p1.distance_squared_to(p2)
		if d2 < best_d2:
			best_d2 = d2
			best_p1 = p1
			best_p2 = p2

	# Check exact segment intersection (distance = 0).
	var r := b1 - a1
	var s := b2 - a2
	var rxs := r.cross(s)
	if absf(rxs) > 1.0e-6:
		var qp := a2 - a1
		var t := qp.cross(s) / rxs
		var u := qp.cross(r) / rxs
		if t >= 0.0 and t <= 1.0 and u >= 0.0 and u <= 1.0:
			var hit := a1 + r * t
			return [hit, hit]
	return [best_p1, best_p2]


static func step(world: Dictionary, dt: float) -> void:
	if not world.has("puzzle") or world.puzzle.is_empty():
		return
	var puz: Dictionary = world.puzzle
	var piece: Dictionary = puz.piece
	var walls: Array = puz.walls
	var wall_r: float = puz.wall_radius
	var cap_r: float = float(piece.radius)

	puz.elapsed += dt
	if puz.solved:
		puz.reset_timer = maxf(0.0, puz.reset_timer - dt)

	# 1. Keep players outside puzzle walls.
	for p: Dictionary in world.players.values():
		var pr := 35.0
		for w: Vector4 in walls:
			var cp := closest_point_on_segment(p.pos, Vector2(w.x, w.y), Vector2(w.z, w.w))
			var diff: Vector2 = p.pos - cp
			var min_d := pr + wall_r
			var d2 := diff.length_squared()
			if d2 < min_d * min_d:
				var d := sqrt(d2)
				var n := diff / d if d > 1.0e-4 else Vector2.RIGHT
				p.pos = cp + n * min_d
				var vn: float = p.vel.dot(n)
				if vn < 0.0:
					p.vel -= n * vn

	# 2. Substepped rigid-body integration for the capsule T-shape piece.
	var substeps := 4
	var h := dt / float(substeps)
	var inv_m: float = 1.0 / maxf(0.1, float(piece.mass))
	var inv_i: float = 1.0 / maxf(1.0, float(piece.inertia))
	var push_energy := 0.0
	var push_accum := Vector2.ZERO
	var push_weight := 0.0

	for _s in substeps:
		var force := Vector2.ZERO
		var torque := 0.0
		var caps := world_capsules(piece)

		# Player-vs-capsule contact: smooth continuous surface along the entire T-shape!
		for p: Dictionary in world.players.values():
			var role: String = p.get("role", ROLE_THRUSTER)
			var strength := THRUSTER_PUSH if role == ROLE_THRUSTER else FLARE_PUSH
			var pr := 35.0
			for c: Vector4 in caps:
				var cp := closest_point_on_segment(p.pos, Vector2(c.x, c.y), Vector2(c.z, c.w))
				var diff: Vector2 = p.pos - cp
				var min_d := pr + cap_r
				var dist2 := diff.length_squared()
				if dist2 < min_d * min_d:
					var dist := sqrt(dist2)
					var n := diff / dist if dist > 1.0e-4 else Vector2.RIGHT
					var pen := min_d - dist
					p.pos += n * pen
					var into := -n
					var drive: Vector2 = p.get("drive", Vector2.ZERO)
					var drive_push := maxf(0.0, drive.dot(into))
					var r_arm: Vector2 = (cp + n * cap_r) - piece.pos
					var rel_vel: Vector2 = p.vel - (
						piece.vel + Vector2(-piece.ang_vel * r_arm.y, piece.ang_vel * r_arm.x)
					)
					var approach := maxf(0.0, rel_vel.dot(into))
					var mag := strength * (drive_push * 1350.0 + approach * 1.8 + pen * 24.0)
					if mag > 0.0:
						var f := into * mag
						force += f
						torque += r_arm.cross(f)
						push_energy += mag
						push_accum += (cp + n * cap_r) * mag
						push_weight += mag
					var vn: float = p.vel.dot(n)
					if vn < 0.0:
						p.vel -= n * vn * 0.85

		piece.vel += force * inv_m * h
		piece.ang_vel += torque * inv_i * h
		piece.vel *= exp(-2.0 * h)
		piece.ang_vel *= exp(-2.6 * h)
		piece.vel = piece.vel.limit_length(240.0)
		piece.ang_vel = clampf(piece.ang_vel, -1.8, 1.8)

		piece.pos += piece.vel * h
		piece.angle = wrapf(piece.angle + piece.ang_vel * h, -PI, PI)

		_resolve_piece_environment(piece, walls, wall_r, world.get("rocks", []), inv_m, inv_i)

	if push_weight > 0.0:
		piece.push_point = push_accum / push_weight
	piece.push_energy = move_toward(
		piece.get("push_energy", 0.0),
		clampf(push_energy / 900.0, 0.0, 1.0),
		dt * 6.0
	)

	# 3. Win condition
	if not puz.solved:
		var goal: Dictionary = puz.goal
		var dist_goal: float = piece.pos.distance_to(goal.pos)
		if dist_goal <= goal.radius * 0.65:
			puz.solve_hold += dt
			if puz.solve_hold >= SOLVE_HOLD:
				puz.solved = true
				puz.solved_at = puz.elapsed
				puz.reset_timer = RESET_DELAY
		else:
			puz.solve_hold = maxf(0.0, puz.solve_hold - dt * 1.5)


static func _resolve_piece_environment(
	piece: Dictionary,
	walls: Array,
	wall_r: float,
	rocks: Array,
	inv_m: float,
	inv_i: float
) -> void:
	var cap_r: float = float(piece.radius)
	var min_x := BOUNDS_MIN.x + cap_r
	var max_x := BOUNDS_MAX.x - cap_r
	var min_y := BOUNDS_MIN.y + cap_r
	var max_y := BOUNDS_MAX.y - cap_r

	for _iter in 4:
		var any_hit := false
		for cap_idx in piece.capsules.size():
			var lc: Vector4 = piece.capsules[cap_idx]
			var a := _local_pt_to_world(piece, Vector2(lc.x, lc.y))
			var b := _local_pt_to_world(piece, Vector2(lc.z, lc.w))

			# Capsule vs puzzle wall capsules
			for w: Vector4 in walls:
				var pair := closest_points_segments(a, b, Vector2(w.x, w.y), Vector2(w.z, w.w))
				if _push_piece_out(piece, pair[0], cap_r, pair[1], wall_r, inv_m, inv_i):
					any_hit = true
					a = _local_pt_to_world(piece, Vector2(lc.x, lc.y))
					b = _local_pt_to_world(piece, Vector2(lc.z, lc.w))

			# Capsule endpoints vs world bounds
			for end_pt: Vector2 in [a, b]:
				var ep := end_pt
				if ep.x < min_x:
					if _push_piece_plane(piece, ep, Vector2.RIGHT, min_x - ep.x, inv_m, inv_i):
						any_hit = true
				elif ep.x > max_x:
					if _push_piece_plane(piece, ep, Vector2.LEFT, ep.x - max_x, inv_m, inv_i):
						any_hit = true
				if ep.y < min_y:
					if _push_piece_plane(piece, ep, Vector2.DOWN, min_y - ep.y, inv_m, inv_i):
						any_hit = true
				elif ep.y > max_y:
					if _push_piece_plane(piece, ep, Vector2.UP, ep.y - max_y, inv_m, inv_i):
						any_hit = true

			# Capsule vs outer reef rocks
			a = _local_pt_to_world(piece, Vector2(lc.x, lc.y))
			b = _local_pt_to_world(piece, Vector2(lc.z, lc.w))
			for rock: Vector3 in rocks:
				var rc := Vector2(rock.x, rock.y)
				var cp := closest_point_on_segment(rc, a, b)
				if _push_piece_out(piece, cp, cap_r, rc, rock.z, inv_m, inv_i):
					any_hit = true
					a = _local_pt_to_world(piece, Vector2(lc.x, lc.y))
					b = _local_pt_to_world(piece, Vector2(lc.z, lc.w))
		if not any_hit:
			break


static func _push_piece_out(
	piece: Dictionary,
	piece_pt: Vector2,
	piece_r: float,
	obs_pt: Vector2,
	obs_r: float,
	inv_m: float,
	inv_i: float
) -> bool:
	var diff := piece_pt - obs_pt
	var min_d := piece_r + obs_r
	var d2 := diff.length_squared()
	if d2 >= min_d * min_d:
		return false
	var d := sqrt(d2)
	var n := diff / d if d > 1.0e-4 else Vector2.RIGHT
	return _push_piece_plane(piece, piece_pt, n, min_d - d, inv_m, inv_i)


static func _push_piece_plane(
	piece: Dictionary,
	contact_pt: Vector2,
	n: Vector2,
	pen: float,
	inv_m: float,
	inv_i: float
) -> bool:
	if pen <= 0.0:
		return false
	var r_arm: Vector2 = contact_pt - piece.pos
	var rn := r_arm.cross(n)
	var denom := inv_m + rn * rn * inv_i
	if denom <= 1.0e-9:
		return false
	var lambda := pen / denom
	piece.pos += n * (lambda * inv_m)
	piece.angle = wrapf(piece.angle + rn * lambda * inv_i, -PI, PI)

	var v_pt: Vector2 = piece.vel + Vector2(-piece.ang_vel * r_arm.y, piece.ang_vel * r_arm.x)
	var vn := v_pt.dot(n)
	if vn < 0.0:
		var j := -(1.0 + 0.08) * vn / denom
		piece.vel += n * (j * inv_m)
		piece.ang_vel += rn * j * inv_i
	return true
