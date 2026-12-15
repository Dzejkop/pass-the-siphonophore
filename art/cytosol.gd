extends RefCounted
## A low-order flow inside a spherical membrane. Local coordinates use cell
## radii, positive Y down and positive Z towards the viewer. Kept off the wire.
## beads: centres and radii. wobble: surface harmonic (xy), bulk offset (zw).
const COUNT := 6
const SIZES := [0.102, 0.045, 0.072, 0.058, 0.039, 0.086]
const AZIMUTHS := [0.0, 0.33, 1.21, 2.28, 2.56, 4.53]
const HEIGHTS := [0.18, 0.21, -0.26, 0.31, 0.29, -0.12]
const SHELLS := [0.598, 0.697, 0.635, 0.538, 0.696, 0.615]

var beads := PackedVector4Array()
var wobble := Vector4.ZERO

var _points := PackedVector3Array()
var _speeds := PackedVector3Array()
var _phase := 0.0
var _hand := 1.0
var _last := Vector2.ZERO
var _contact := Vector2.ZERO
var _strain := Vector2.ZERO
var _last_pop := 0.0
var _flow := Vector2.ZERO
var _flow_rate := Vector2.ZERO
var _wave := Vector2.ZERO
var _wave_rate := Vector2.ZERO
var _spin := 0.0


func _fill(identity: int, velocity: Vector2) -> void:
	# A loose doublet, a denser pair and two solitary vesicles.
	# Rotate and tilt the initial grouping independently for each organism.
	_phase = fposmod(identity * 2.399963 + 0.66, TAU)
	_hand = -1.0 if identity % 2 == 0 else 1.0
	_last = velocity
	beads.resize(COUNT)
	_points.resize(COUNT)
	_speeds.resize(COUNT)
	for i in COUNT:
		var planar: Vector2 = Vector2.from_angle(_phase + _hand * AZIMUTHS[i]) * SHELLS[i]
		var z: float = HEIGHTS[i] + 0.046 * sin(_phase + 2.1 * i)
		_points[i] = Vector3(planar.x, planar.y, z)


func step(
	velocity: Vector2, contact: Vector2, strain: Vector2, pop: float, dt: float, seed: int
) -> void:
	# Clamp the incoming sample, not the position. A dropped frame, tab
	# suspension or a reparenting jump cannot launch particles across a cell.
	var sample_v := velocity.limit_length(750.0) if velocity.is_finite() else Vector2.ZERO
	if beads.is_empty():
		_fill(seed, sample_v)
	var elapsed := clampf(dt, 0.0, 0.067) if is_finite(dt) else 0.0
	var steps := clampi(ceili(elapsed * 90.0), 1, 6)
	var h := elapsed / steps
	var pressure := contact.limit_length(1.0) if contact.is_finite() else Vector2.ZERO
	var shape := strain.limit_length(0.18) if strain.is_finite() else Vector2.ZERO
	var event := clampf(pop, 0.0, 1.0) if is_finite(pop) else 0.0
	var impulse := event - _last_pop
	_last_pop = event
	if impulse > 0.12:
		_spin += _hand * impulse * 1.42
		_wave_rate += Vector2.from_angle(_phase * 2.0) * (impulse * 1.85)
		for i in COUNT:
			_speeds[i] += _points[i] * (impulse * (0.89 if i % 2 else -0.58))
	for _n in steps:
		_slosh(sample_v, pressure, shape, h)
		_advect(h)
		_collide()
	for i in COUNT:
		var p := _points[i]
		beads[i] = Vector4(p.x, p.y, p.z, SIZES[i])
	wobble = Vector4(_wave.x, _wave.y, _flow.x, _flow.y)


func _slosh(sample_v: Vector2, pressure: Vector2, shape: Vector2, h: float) -> void:
	_phase += h * (0.73 + 0.00045 * _last.length())
	var change := ((sample_v - _last) * (1.0 - exp(-h * 36.0))).limit_length(h * 5300.0)
	# A turn carries angular momentum into the fluid. Straight acceleration
	# excites the dipole. A constant speed does not keep adding impulses.
	_spin = clampf((_spin - _last.cross(change) * 0.000016) * exp(-h * 2.9), -1.9, 1.9)
	_last += change
	_contact = _contact.lerp(pressure, 1.0 - exp(-h * 17.0))
	_strain = _strain.lerp(shape, 1.0 - exp(-h * 15.0))
	_flow_rate -= change * 0.009
	_flow_rate += (-_flow * 65.0 - _flow_rate * 7.2 - _contact * 3.1) * h
	_flow_rate = _flow_rate.limit_length(2.45)
	_flow = (_flow + _flow_rate * h).limit_length(0.21)

	# The product of a dipole and the traceless strain excites the third
	# harmonic. The contact term has the same triple-angle symmetry.
	var squeezed := _strain.rotated(_flow.angle()) * _flow.length()
	var dent := _contact.rotated(2.0 * _contact.angle())
	var target := Vector2.from_angle(_phase * _hand) * 0.015 + squeezed * 1.9 - dent * 0.079
	_wave_rate += ((target - _wave) * 269.0 - _wave_rate * 10.4) * h
	_wave = (_wave + _wave_rate * h).limit_length(0.13)


func _advect(h: float) -> void:
	var bulk := Vector3(_flow_rate.x, _flow_rate.y, 0)
	var axis := Vector3(
		0.061 * sin(_phase) - _flow.y * 4.6,
		0.051 * cos(_phase * 0.81) + _flow.x * 4.6,
		_spin + _hand * 0.098
	)
	for i in COUNT:
		var p := _points[i]
		var v := _speeds[i]
		var d := p.length()
		var n := p / d
		var r: float = SIZES[i]
		# A divergence-free recirculation mode in the unit ball, tangent
		# at its surface. Fluid rolls back on itself near the outer shell.
		var flow := (1.0 - 2.0 * d * d) * bulk + p * p.dot(bulk) + axis.cross(p)
		# Larger inclusions respond more slowly than their small satellites.
		var drag := 16.5 - 86.0 * r
		var k: float = (SHELLS[i] + 0.034 - d) * 9.0
		v += ((flow - v) * drag + n * k) * h
		v = v.limit_length(1.84)
		p += v * h

		# Project out of the nucleus and the indented wall. Keep tangential
		# motion on contact, and leave clearance for the optical surface.
		d = p.length()
		n = p / d
		var xy := Vector2(n.x, n.y)
		var radial := Vector2(n.x * n.x - n.y * n.y, 2.0 * n.x * n.y)
		var cut := 0.16 * maxf(0, _contact.dot(xy)) - minf(0, _strain.dot(radial))
		var outer := 0.909 - r - cut
		var inner := 0.26 + r
		if d < inner or d > outer:
			p = n * clampf(d, inner, outer)
			var speed := n.dot(v)
			if (d < inner and speed < 0) or (d > outer and speed > 0):
				v -= n * speed * 1.08
		_points[i] = p
		_speeds[i] = v


func _collide() -> void:
	for i in COUNT:
		var a: float = SIZES[i]
		for j in range(i):
			var b: float = SIZES[j]
			var gap := _points[i] - _points[j]
			var minimum := a + b + 0.018
			if gap.length_squared() >= minimum * minimum:
				continue
			var d := gap.length()
			var n := gap / d if d > 0.00001 else Vector3.FORWARD
			var w := b * b / (a * a + b * b)
			var correction := n * (minimum - d)
			_points[i] += correction * w
			_points[j] -= correction * (1.0 - w)
			var closing := minf((_speeds[i] - _speeds[j]).dot(n), 0.0)
			_speeds[i] -= n * (w * closing)
			_speeds[j] += n * ((1.0 - w) * closing)
