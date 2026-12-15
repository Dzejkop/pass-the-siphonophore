extends MultiMeshInstance3D
## A sparse layer of plankton and a local pool of air expelled on each stroke.
## The network only transmits the state that triggers a release. Each observer
## advects its own drifting particles through their local fluid field.
const MAX_PARTICLES := 540
var spray: Array[Dictionary] = []
var diatoms: Array[Dictionary] = []
var prev: Dictionary = {}
var stream := RandomNumberGenerator.new()
var film := ShaderMaterial.new()
var count := 0


func _ready():
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_colors = true
	batch.use_custom_data = true
	batch.mesh = QuadMesh.new()
	batch.instance_count = MAX_PARTICLES
	batch.visible_instance_count = 0
	multimesh = batch
	film.shader = preload("drift.gdshader")
	film.render_priority = 119
	material_override = film
	position.z = 14
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	stream.seed = 33411
	# Soft aggregations with occasional diatom chains.
	for i in 184:
		var colony := Vector2(stream.randf_range(-1300., 3500.), stream.randf_range(-930., 930.))
		var dir := stream.randf_range(-PI, PI)
		var radius := stream.randf_range(5., 24.)
		var depth := stream.randf_range(-.81, 2.73)
		for j in stream.randi_range(1, 4):
			var offset := Vector2.from_angle(dir + j * .32) * radius * 1.43 * j
			diatoms.append(
				{
					"home": colony + offset,
					"angle": dir + j * .54,
					"radius": radius * stream.randf_range(.45, 1.2),
					"z": depth,
					"s": stream.randf_range(0., TAU)
				}
			)


func _spawn(pos: Vector2, v: Vector2, c: Color, r: float, z: float):
	if spray.size() > 320:
		spray.pop_front()
	var time := stream.randf_range(.51, 1.38)
	spray.append({"pos": pos, "v": v, "tint": c, "r": r, "life": time, "total": time, "z": z})


func _spritz(at: Vector2, color: Color, number: int, z: float):
	for i in number:
		var d := Vector2.from_angle(stream.randf_range(0., TAU))
		_spawn(
			at + d * stream.randf_range(18., 35.),
			d * stream.randf_range(50., 270.),
			color,
			stream.randf_range(1.6, 7.),
			z
		)


func _emit(view, s: Dictionary, dt: float):
	var latest: Dictionary = {}
	for id in s.players:
		var p: Dictionary = s.players[id]
		var tip: Dictionary = p if p.tail.is_empty() else s.segments[p.tail.back()]
		var color: Color = view.PALETTE[(id - 1) % 6]
		if p.glow > .64 and prev.get(id, 0.) <= .64:
			_spritz(p.pos, color, 18, p.z)
		latest[id] = p.glow
		var speed := clampf(tip.vel.length() / 335., 0., 1.)
		if speed > .11 and absf(tip.pos.x - view.center.x) < 1110.:
			var rate: float = dt * speed * speed * (29. + 13. * maxf(0., sin(tip.phase)))
			for i in int(rate + stream.randf()):
				var across := stream.randf_range(-1., 1.)
				var trail: Vector2 = tip.vel.normalized()
				var lateral: Vector2 = trail.orthogonal() * across
				var pos: Vector2 = tip.pos - trail * 30. + lateral * 26.
				var v: Vector2 = -trail * stream.randf_range(22., 81.) + lateral * 56.
				_spawn(pos, v, color, stream.randf_range(.9, 3.9), p.z)
	for id in s.segments:
		var b: Dictionary = s.segments[id]
		var c: Color = view.ECHO if b.kind == "echo" else view.LANTERN
		if b.pop > .72 and prev.get(-id, 0.) <= .72:
			_spritz(b.pos, c, 15, b.z)
		if prev.get(str(id), 0.) < .5 and b.glow >= .5:
			_spritz(b.pos, c, 19, b.z)
		latest[-id] = b.pop
		latest[str(id)] = b.glow
	prev = latest


func _particle(pt: Vector2, angle: float, width: float, c: Color, custom: Color):
	if count >= MAX_PARTICLES:
		return
	var basis := Basis(Vector3.FORWARD, angle).scaled(Vector3(width, width, 1.))
	multimesh.set_instance_transform(count, Transform3D(basis, Vector3(pt.x, -pt.y, 0.)))
	multimesh.set_instance_color(count, c)
	multimesh.set_instance_custom_data(count, custom)
	count += 1


func update_flow(view, dt: float):
	var s: Dictionary = view.state
	var clock: float = s.time
	dt = minf(dt, .062)
	_emit(view, s, dt)
	count = 0
	var half: Vector2 = view.span * .5 / view.zoom + Vector2(100., 100.)
	for m in diatoms:
		var rel: Vector2 = m.home - view.center
		if absf(rel.x) > half.x + 200. or absf(rel.y) > half.y + 180.:
			continue
		var a: float = m.angle + .23 * sin(clock * .37 + m.s)
		var wobble := Vector2(sin(clock * .21 + m.s), cos(clock * .24 + m.s)) * 23.
		var pos: Vector2 = m.home + rel * .082 * (m.z - 1.) + wobble
		pos += view.current.sample(pos) * .19
		var off := minf(1., absf(view.focus - m.z) * .7)
		var separation: float = pos.distance_to(s.players[view.who].pos)
		var alpha := .62 * smoothstep(104., 240., separation)
		_particle(pos, a, m.radius * 2.62, Color(.33, .88, 1., alpha), Color(.8, off, m.s / TAU, .8))
	for i in range(spray.size() - 1, -1, -1):
		var m := spray[i]
		m.life -= dt
		if m.life <= 0.:
			spray.remove_at(i)
			continue
		var t: float = m.life / m.total
		m.v = m.v.lerp(view.current.sample(m.pos) * .93 + Vector2.UP * 19., 1. - exp(-dt * 3.17))
		m.pos += m.v * dt
		var c: Color = m.tint
		c.a = smoothstep(0., .56, t) * .93
		var blur := minf(1., absf(view.focus - m.z) * .66)
		_particle(m.pos, 0., m.r * 2.7 * (.62 + .38 * t), c, Color(.1, blur, .5, t))
	multimesh.visible_instance_count = count
