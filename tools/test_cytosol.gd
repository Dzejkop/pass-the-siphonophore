extends SceneTree
const Cytosol = preload("res://art/cytosol.gd")
const ZERO := Vector2.ZERO
const H := 1.0 / 60.0
var errors := 0
var closest := INF
var core := INF
var farthest := 0.0
var gap := INF
var max_jump := 0.0
var max_wave := 0.0
var max_slosh := 0.0
var max_idle := 0.0
var max_depth := 0.0
var previous := PackedVector4Array()


func _initialize() -> void:
	for seed_id in [0, 1, 2, -1, -3, -1000000]:
		_stress(seed_id)
	_jitter()
	_check(closest >= 0.22, "nucleus penetration")
	_check(core >= 0.22, "moving nucleus penetration")
	print("Minimum distance to shifted nucleus center %.3f" % core)
	_check(farthest <= 0.965, "wall penetration")
	_check(gap >= -0.0001, "vesicle coalescence")
	_check(max_jump < 0.085, "sudden jump in fixed update")
	_check(max_idle < 0.0045, "idle too frenetic")
	_check(max_wave <= 0.1301 and max_slosh <= 0.2101, "deformation out of range")
	print(
		(
			"Inner clearance %.3f, outer bound %.3f, minimum pair gap %.4f, max frame jump %.4f / %.4f idle, wave peak %.3f, slosh peak %.3f, z travel %.3f"
			% [closest, farthest, gap, max_jump, max_idle, max_wave, max_slosh, max_depth]
		)
	)
	_lag()
	_parity()
	_profile()
	print("Cytosol done, %d errors" % errors)
	quit(1 if errors else 0)


func _check(ok: bool, context: String):
	if not ok:
		errors += 1
		if errors < 5:
			push_error(context)


func _point(x: Vector4) -> Vector3:
	return Vector3(x.x, x.y, x.z)


func _jitter():
	var rng := RandomNumberGenerator.new()
	rng.seed = 39281
	for sid in 20:
		var sim := Cytosol.new()
		var angle := rng.randf_range(0, TAU)
		for t in 600:
			angle += rng.randf_range(-0.7, 0.7)
			var dt := rng.randf_range(.004, .04)
			var v := Vector2.from_angle(angle) * rng.randf_range(190, 2620)
			var strain := Vector2.from_angle(angle * 2.0) * rng.randf_range(-.16, .16)
			var pressure := Vector2.from_angle(angle) if t % 37 < 8 else ZERO
			sim.step(v, pressure, strain, 1.0 if t % 87 == 0 else 0.0, dt, sid)
			for i in 6:
				var b := sim.beads[i]
				var pos := _point(b)
				_check(b.is_finite(), "jitter produced invalid geometry")
				farthest = maxf(farthest, pos.length() + b.w)
				closest = minf(closest, pos.length() - b.w)
				core = minf(core, pos.distance_to(Vector3(sim.wobble.z, sim.wobble.w, 0)) - b.w)
				for j in i:
					gap = minf(gap, pos.distance_to(_point(sim.beads[j])) - b.w - sim.beads[j].w)


func _stress(id: int) -> void:
	var sim := Cytosol.new()
	previous.clear()
	for t in 1320:
		var v := ZERO
		var contact := ZERO
		var strain := ZERO
		var pop := 0.0
		var dt := H
		if t in [302, 528, 545, 550, 703, 767, 1002]:
			pop = 1.0
		if t >= 120 and t < 300:
			v = Vector2(322, 0)
			strain = Vector2(0.07, -0.02)
		if t >= 300 and t < 580:
			v = Vector2.from_angle(t * 0.069) * 315.0
			strain = Vector2.from_angle(t * 0.138) * 0.083
		if t >= 580 and t < 620:
			contact = Vector2(1, 0)
			strain = Vector2(-0.16, 0)
		if t >= 620 and t <= 929:
			v = Vector2.from_angle(t * 0.263) * (2540.0 if t % 17 >= 6 else 0.0)
			contact = Vector2.from_angle(t * 0.174) if t % 29 < 11 else ZERO
			strain = Vector2.from_angle(t * 0.324) * 0.155
		if t in [961, 962]:
			v = Vector2(1e16, -1e16)
			dt = 2.4
		if t == 964:
			v = Vector2(NAN, INF)
			dt = 0
		sim.step(v, contact, strain, pop, dt, id)
		_check(sim.beads.size() == 6, "incorrect count")
		_check(sim.wobble.is_finite(), "wobble became non-finite")
		max_wave = maxf(max_wave, Vector2(sim.wobble.x, sim.wobble.y).length())
		max_slosh = maxf(max_slosh, Vector2(sim.wobble.z, sim.wobble.w).length())
		for i in 6:
			var b := sim.beads[i]
			var pos := _point(b)
			_check(b.is_finite() and b.w >= .035 and b.w <= .11, "bad sphere")
			farthest = maxf(farthest, pos.length() + b.w)
			closest = minf(closest, pos.length() - b.w)
			core = minf(core, pos.distance_to(Vector3(sim.wobble.z, sim.wobble.w, 0)) - b.w)
			for j in i:
				gap = minf(gap, pos.distance_to(_point(sim.beads[j])) - b.w - sim.beads[j].w)
			if previous.size() == 6 and dt == H:
				var jump := pos.distance_to(_point(previous[i]))
				max_jump = maxf(max_jump, jump)
				if t > 1100 or t < 115:
					max_idle = maxf(max_idle, jump)
				max_depth = maxf(max_depth, absf(pos.z))
		previous = sim.beads.duplicate()
	_check(Vector2(sim.wobble.z, sim.wobble.w).length() < 0.001, "residual slosh")


func _lag():
	var sim := Cytosol.new()
	var steady := Cytosol.new()
	var peak := 0.0
	var excursion := 0.0
	var drift := 0.0
	for t in 260:
		var v := Vector2(320, 0) if t >= 30 else ZERO
		sim.step(v, ZERO, ZERO, 0.0, H, 1)
		steady.step(ZERO, ZERO, ZERO, 0.0, H, 1)
		if t > 30 and t < 65:
			peak = minf(peak, sim.wobble.z)
			for i in 6:
				excursion = maxf(excursion, sim.beads[i].distance_to(steady.beads[i]))
		if t > 200:
			drift = maxf(drift, absf(sim.wobble.z))
	_check(peak < -0.12 and drift < 0.001, "bulk fluid should lag acceleration and settle")
	_check(excursion > 0.08 and excursion < 0.39, "insufficient or excessive advection")
	print(
		(
			"Velocity step: displacement %.3f peak, final residual %.4f, max excursion %.3f"
			% [peak, drift, excursion]
		)
	)


func _parity():
	var final := PackedVector4Array()
	var worst := 0.0
	for fps in [30, 60, 120]:
		var sim := Cytosol.new()
		for t in fps * 2:
			var dir := Vector2.from_angle(t * 2.0 / fps)
			sim.step(dir * 310, ZERO, Vector2(.02, .02), 0.0, 1.0 / fps, -2)
		for i in final.size():
			worst = maxf(worst, final[i].distance_to(sim.beads[i]))
		final = sim.beads
	print("Maximum deviation at 30/60/120 Hz: %.4f" % worst)
	_check(worst < .085, "frame dependence")


func _profile():
	var sim := Cytosol.new()
	var start := Time.get_ticks_usec()
	for i in 5000:
		sim.step(Vector2.from_angle(i * 0.04) * 300, ZERO, Vector2(.05, .05), 0.0, H, -2)
	print("Average 60 Hz update for one cell %.2f us" % ((Time.get_ticks_usec() - start) / 5000.0))
