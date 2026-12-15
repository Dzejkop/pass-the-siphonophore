extends RefCounted
## A shared water column for the local renderer. Vortices travel with the water
## and widen as they fade. Only stamp their footprints, never sweep the whole
## pond in GDScript. The field changes no authoritative game state.
##
## Shader: uv = (world + vec2(1280.,960.))/vec2(4800.,1920.);
## velocity = texture(currents, uv).rg * 255. - 128.;  // linear, clamp, +Y down

const ORIGIN := Vector2(-1280., -960.)
const COLS := 200
const ROWS := 80
const CELL := 24.
const ZERO := Vector2(128., 128.)
const MAX_WAKES := 48


class Eddy:
	var pos: Vector2
	var strength: float
	var radius: float


var texture: ImageTexture
var _tide := PackedVector2Array()
var _plumes := PackedVector2Array()
var _plume_time := -1.
var _flow := PackedVector2Array()
var _eddies: Array[Eddy] = []
var _elapsed := 0.
var _strokes := {}
var _previous := {}


func _init() -> void:
	# Crossed broad currents with a small upward drift. The same normalized
	# buffer feeds both CPU samples and the linear WebGL-compatible RG texture.
	_tide.resize(COLS * ROWS)
	for y in ROWS:
		var u := 7. * cos(y * .18) + 4. * sin(y * .33)
		for x in COLS:
			var v := -4. + 7. * sin(x * .157) + 3. * cos(x * .34)
			_tide[y * COLS + x] = (ZERO + Vector2(u, v)) / 255.
	_flow = _tide.duplicate()
	texture = ImageTexture.create_from_image(_image())


func _image() -> Image:
	var data := Image.create_from_data(COLS, ROWS, false, Image.FORMAT_RGF, _flow.to_byte_array())
	data.convert(Image.FORMAT_RG8)
	return data


func sample(pt: Vector2) -> Vector2:
	var p := (pt - ORIGIN) / CELL - Vector2(.5, .5)
	var x := clampf(p.x, 0., COLS - 1.001)
	var y := clampf(p.y, 0., ROWS - 1.001)
	var index := int(y) * COLS + int(x)
	var a := _flow[index].lerp(_flow[index + 1], x - int(x))
	var b := _flow[index + COLS].lerp(_flow[index + COLS + 1], x - int(x))
	return (a.lerp(b, y - int(y)) * 255. - ZERO).clampf(-128., 127.)


func step(s: Dictionary, dt: float) -> void:
	_elapsed += minf(dt, .09)
	if _elapsed < 1. / 30. - .00001:
		return
	dt = _elapsed
	_elapsed = 0.
	# Advect in the previous velocity field. Opposite spins push each other
	# back in a jet, so wakes keep moving after their swimmer turns or stops.
	var decay := exp(-1.92 * dt)
	for i in range(_eddies.size() - 1, -1, -1):
		var eddy := _eddies[i]
		eddy.strength *= decay
		if absf(eddy.strength) < 2.:
			_eddies.remove_at(i)
			continue
		eddy.pos += (sample(eddy.pos) + Vector2.UP * 8.) * dt
		eddy.radius += 29. * dt

	# Slow rising plumes move less than a quarter texel between refreshes.
	if absf(s.time - _plume_time) >= .16:
		_plume_time = s.time
		_flow = _tide.duplicate()
		for i in 9:
			var age := fposmod(s.time * (.025 + .005 * sin(i)) + i * .38, 1.)
			var point := Vector2(-860. + 490. * i + 89. * sin(age * TAU + i), 650. - 1090. * age)
			_spin(point, 207., (8. if i % 2 == 0 else -8.) * sin(age * PI))
		_plumes = _flow
	_flow = _plumes.duplicate()
	for id in s.players:
		var p: Dictionary = s.players[id]
		var tip: Dictionary = p if p.tail.is_empty() else s.segments[p.tail.back()]
		var phase: float = tip.get("phase", p.get("phase", s.time * 10.))
		var effort: float = minf(1., p.vel.length() / 324.)
		var thrust := maxf(0., sin(phase))
		_displace(p.pos, p.vel, 103., 1.)
		# Shed vortices according to the last cell’s motion through the water.
		var old: float = _strokes.get(id, 0.)
		_strokes[id] = thrust
		if old < .72 and thrust >= .72:
			var axis: Vector2 = tip.vel.normalized() if tip.vel.length() > 14. else p.dir
			var aft: Vector2 = tip.pos - 57. * axis
			var across := axis.orthogonal()
			var turn: float = p.get("turn", 0.)
			for side: float in [-1., 1.]:
				var e := Eddy.new()
				e.pos = aft + across * side * 40.
				e.strength = -side * (5. + 37. * effort) * (1. + side * turn * .38)
				e.radius = 96.
				_eddies.append(e)
	for id in s.segments:
		var b: Dictionary = s.segments[id]
		var vel: Vector2 = b.vel
		if b.holder:
			vel = (b.pos - _previous.get(id, b.pos)) / dt
		_previous[id] = b.pos
		_displace(b.pos, vel, 86., .57)
	while _eddies.size() > MAX_WAKES:
		_eddies.pop_front()
	for eddy in _eddies:
		_spin(eddy.pos, eddy.radius, eddy.strength)
	texture.update(_image())


func _displace(pos: Vector2, vel: Vector2, radius: float, scale: float) -> void:
	var speed := minf(vel.length(), 420.)
	if speed < 3.:
		return
	var offset := vel.normalized().orthogonal() * (.32 * radius)
	# A bound vortex pair moves water ahead of the swimmer and back along its sides.
	_spin(pos + offset, radius, speed * .155 * scale)
	_spin(pos - offset, radius, -speed * .155 * scale)


func _spin(pos: Vector2, radius: float, strength: float) -> void:
	var at := (pos - ORIGIN) / CELL - Vector2(.5, .5)
	var r := radius / CELL
	var inv_r2 := 1. / (r * r)
	# |v| peaks at r/sqrt(5). Scale the smooth compact kernel to velocity units.
	var gain := strength * 3.494 / (255. * r)
	var left := maxi(0, ceili(at.x - r))
	var right := mini(COLS, ceili(at.x + r))
	for y in range(maxi(0, ceili(at.y - r)), mini(ROWS, ceili(at.y + r))):
		var row := y * COLS
		for x in range(left, right):
			var d := Vector2(x - at.x, y - at.y)
			var k := 1. - d.length_squared() * inv_r2
			if k > 0.:
				_flow[row + x] += d.orthogonal() * (k * k * gain)
