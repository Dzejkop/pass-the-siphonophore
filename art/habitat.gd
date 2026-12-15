extends Node3D
## Orthographic stage. Logical world Y runs down toward the seabed.
## Each cell surface is lit in camera space while its contents circulate.
const Segments = preload("res://sim/segments.gd")
const PALETTE = [
	Color("20e2dc"), Color("fb697a"), Color("8d96ff"), Color("aff378"), Color("fba86f"), Color("ec7cff")
]
const LANTERN = Color("ff9b19")
const ECHO = Color("ac64ff")
const TISSUE = preload("tissue.png")
const BENTHIC = preload("colony.gdshader")
var camera := Camera3D.new()
var bed := MeshInstance3D.new()
var ocean := ShaderMaterial.new()
var pool: Array[MeshInstance3D] = []
var used := 0
var center := Vector2(-270, 62)
var focus := 1.0
var zoom := 1.32
var inspecting := false
var closeup := 0.
var _travel := 0.
var _wide := 1.32
var _magnification := 4.38
var span := Vector2(1440, 900)
var current := preload("current.gd").new()
var drift := preload("drift.gd").new()
var cells := preload("cells.gd").new()
var hover := 0
var state := {}
var who := 1
var quad := QuadMesh.new()
var lens := ColorRect.new()
var plate := BackBufferCopy.new()
var optics := ShaderMaterial.new()
var lamp := Vector2.ZERO
var intensity := 0.
var tracking := Vector2.ZERO
var _loose_bias := Vector2.ZERO


func _ready():
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.position.z = 500
	camera.far = 2000
	add_child(camera)
	bed.mesh = quad
	ocean.shader = preload("ocean.gdshader")
	ocean.set_shader_parameter("reef", preload("abyss.webp"))
	ocean.set_shader_parameter("plankton", preload("plankton.webp"))
	ocean.set_shader_parameter("tissue", TISSUE)
	ocean.set_shader_parameter("currents", current.texture)
	bed.material_override = ocean
	add_child(bed)
	add_child(drift)
	add_child(cells)
	# The focus pass needs a new mip pyramid after the glass is drawn.
	plate.copy_mode = BackBufferCopy.COPY_MODE_VIEWPORT
	add_child(plate)
	optics.shader = preload("lens.gdshader")
	lens.material = optics
	lens.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(lens)


func screen(pt: Vector2) -> Vector2:
	return (pt - center) * zoom + span * .5


func world(pt: Vector2) -> Vector2:
	return (pt - span * .5) / zoom + center


func _rock(at: Vector2, radius: float, dye: Color, spin: float, seed_value: float):
	var offset: Vector2 = (at - center).abs() - span * .5 / zoom
	if offset.x > 1.78 * radius or offset.y > radius * 1.78:
		return
	if used == pool.size():
		var next := MeshInstance3D.new()
		next.material_override = ShaderMaterial.new()
		next.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		pool.append(next)
		add_child(next)
	var item := pool[used]
	var m: ShaderMaterial = item.material_override
	if m.shader != BENTHIC:
		m.shader = BENTHIC
		m.set_shader_parameter("tissue", TISSUE)
		item.mesh = quad
	item.visible = true
	item.position = Vector3(at.x, -at.y, 6. + used * .24)
	var size := radius * 2.56
	item.scale = Vector3(size, size, 1.)
	m.render_priority = mini(-1, used - 121)
	used += 1
	m.set_shader_parameter("angle", spin)
	m.set_shader_parameter("seed", seed_value)
	m.set_shader_parameter("pigment", dye)
	m.set_shader_parameter("radius", radius)
	m.set_shader_parameter("viewport_span", span / zoom)
	m.set_shader_parameter("defocus", minf(1., absf(.6 - focus) * .61))
	m.set_shader_parameter("source", (lamp - at) / radius)
	m.set_shader_parameter("radiance", intensity)


func _prepare(s: Dictionary, p: Dictionary, dt: float):
	span = get_viewport().get_visible_rect().size
	# Frame nearby loose cells when stationary. As the player swims away,
	# follow their velocity in any direction across the whole pond.
	tracking = tracking.lerp(p.vel, 1. - exp(-dt * 3.6))
	var speed := minf(1., tracking.length() / 320.)
	var drift_center := Vector2.ZERO
	var weight := 2.
	var grabbing := false
	for body in s.segments.values():
		if body.holder == who:
			grabbing = true
			break
		if body.owner or body.holder or body.z != p.z:
			continue
		var delta: Vector2 = body.pos - p.pos
		var influence := 1. - smoothstep(Segments.REACH * .62, Segments.REACH, delta.length())
		drift_center += delta * influence
		weight += influence
	# Keep the camera's framing offset fixed throughout a mouse press.
	# A camera move under a still cursor would turn a click into a drag.
	if not grabbing:
		_loose_bias = drift_center / weight * (1. - speed)
	var target: Vector2 = p.pos + tracking * .24 + _loose_bias
	# Ease into a close view of the whole attached chain. Stay focused
	# on the swimmer if a segment gets left behind or is being recalled.
	_travel = move_toward(_travel, 1. if inspecting else 0., dt * 1.55)
	closeup = smoothstep(0., 1., _travel)
	_wide = lerpf(_wide, 1.37 - .042 * speed, 1. - exp(-dt * 2.4))
	var frame := Rect2(p.pos, Vector2.ZERO)
	for id in p.tail:
		var relative: Vector2 = s.segments[id].pos - p.pos
		frame = frame.expand(p.pos + relative.limit_length(175.))
	var close_target := frame.get_center() + tracking * .069
	target = target.lerp(close_target, closeup)
	var fit := span / (frame.size + Vector2(157, 155))
	var magnification := minf(4.38, minf(fit.x, fit.y))
	# A detachment can shrink the framing bounds by two cells in one
	# tick. Pull out faster than we push in, and keep the scale continuous.
	var rate := 17. if magnification < _magnification else 6.8
	_magnification = lerpf(_magnification, magnification, 1. - exp(-dt * rate))
	zoom = lerpf(_wide, _magnification, closeup)
	var half := span * .5 / zoom
	var edge: Vector2 = Vector2(maxf(0, 2250. - half.x), maxf(0, 810. - half.y))
	target = (target - Vector2(1125, 0)).clamp(-edge, edge) + Vector2(1125, 0)
	center = center.lerp(target, 1. - exp(-dt * lerpf(6.7, 12.5, closeup)))
	focus = lerpf(focus, p.z, 1. - exp(-dt * 7.7))
	camera.position = Vector3(center.x, -center.y, 500.)
	camera.size = span.y / zoom
	bed.position = Vector3(center.x, -center.y, 0.)
	bed.scale = Vector3(span.x / zoom + 3., span.y / zoom + 3., 1.)
	lamp = Vector2.ZERO
	intensity = 0.
	for b in s.segments.values():
		if b.kind == "lantern" and b.glow > intensity:
			lamp = b.pos
			intensity = b.glow
	ocean.set_shader_parameter("center", center)
	ocean.set_shader_parameter("span", span / zoom)
	ocean.set_shader_parameter("focus", focus)
	ocean.set_shader_parameter("lamp", lamp)
	ocean.set_shader_parameter("power", intensity)
	ocean.set_shader_parameter("glow_color", PALETTE[(who - 1) % 6])
	var tip: Vector2 = p.pos if p.tail.is_empty() else s.segments[p.tail.back()].pos
	ocean.set_shader_parameter("grab", Vector3(tip.x, tip.y, 1. if p.held else 0.))
	ocean.set_shader_parameter(
		"pulse", Vector4(p.pos.x, p.pos.y, p.glow, 1. - p.whistle if p.whistle > 0. else 0.)
	)


func _draw_reef():
	for rock: Vector3 in state.rocks:
		var at := Vector2(rock.x, rock.y)
		var shade := Color("318ca6").lerp(Color("a476a4"), .5 + .34 * cos(at.x))
		_rock(at, rock.z, shade, at.y, at.x * .015)
		for j in 6:
			var angle := at.y + j * 2.4
			var extent := rock.z * (.13 + .19 * absf(sin(angle)))
			_rock(at + Vector2.from_angle(angle) * .78 * rock.z, extent, shade, angle, angle * .01)


func _focus_lens(me: Dictionary):
	lens.size = span
	optics.set_shader_parameter("span", span)
	optics.set_shader_parameter("zoom", zoom)
	optics.set_shader_parameter("eye", screen(me.pos))
	optics.set_shader_parameter("depth", focus)
	optics.set_shader_parameter("focus_kick", minf(absf(focus - me.z), 1.))
	var subjects := PackedVector4Array()
	for b in state.players.values() + state.segments.values():
		var pt := screen(b.pos)
		subjects.append(Vector4(pt.x, pt.y, 60. * zoom, b.z))
	optics.set_shader_parameter("count", mini(10, subjects.size()))
	subjects.resize(10)
	optics.set_shader_parameter("subjects", subjects)


func present(snapshot: Dictionary, player: int, dt: float):
	if not snapshot.players.has(player):
		return
	state = snapshot
	who = player
	var me: Dictionary = state.players[who]
	current.step(state, dt)
	_prepare(state, me, dt)
	used = 0
	_draw_reef()
	cells.present(self, dt)
	for n in range(used, pool.size()):
		pool[n].visible = false
	drift.update_flow(self, dt)
	_focus_lens(me)
