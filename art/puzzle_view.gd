extends Node2D
## Renders soft bioluminescent ping ripples, Flare halos, and directional edge-of-vision
## Flare beacons for Thrusters. Walls, goal, and T-shape relic are rendered in 3D shaders
## inside art/habitat.gd so they share the exact optical lighting of the reef and cells.
const Puzzle = preload("res://sim/puzzle.gd")
const Pond = preload("res://sim/pond.gd")

const FLARE_PING := Color("ffd96a")
const THRUSTER_PING := Color("5ef2e6")

var view
var debug_shapes := false


func _ready() -> void:
	var mat := CanvasItemMaterial.new()
	mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	material = mat


func present(stage) -> void:
	view = stage
	queue_redraw()


func _draw() -> void:
	if view == null or not view.state.has("puzzle"):
		return
	var puz: Dictionary = view.state.puzzle
	if puz.is_empty():
		return

	var zoom: float = view.zoom
	var me: Dictionary = view.state.players.get(view.who, {})
	var me_is_thruster: bool = me.get("role", Puzzle.ROLE_THRUSTER) == Puzzle.ROLE_THRUSTER
	var me_pos: Vector2 = me.get("pos", Vector2.ZERO)

	for id in view.state.players:
		var pl: Dictionary = view.state.players[id]
		var is_flare: bool = pl.get("role", Puzzle.ROLE_THRUSTER) == Puzzle.ROLE_FLARE
		var p_screen: Vector2 = view.screen(pl.pos)
		var g: float = float(pl.glow)

		# Soft layered golden bioluminescence around Flares.
		if is_flare:
			var base_r: float = (58.0 + 34.0 * g) * zoom
			draw_circle(p_screen, base_r * 1.45, Color(FLARE_PING, 0.035 + 0.055 * g))
			draw_circle(p_screen, base_r * 0.95, Color(FLARE_PING, 0.06 + 0.09 * g))

		# Expanding soft underwater ping wave when Space is tapped.
		var age: float = float(pl.get("ping_age", Pond.PING_LIFETIME))
		if age < Pond.PING_LIFETIME:
			var frac := age / Pond.PING_LIFETIME
			var max_r := 580.0 if is_flare else 240.0
			var ring_r := (36.0 + max_r * sqrt(frac)) * zoom
			var fade := (1.0 - frac) * (1.0 - frac)
			var col := FLARE_PING if is_flare else THRUSTER_PING
			var ping_s: Vector2 = view.screen(pl.get("ping_pos", pl.pos))
			# Soft diffused halo + crisp inner caustic crest
			draw_arc(ping_s, ring_r, 0.0, TAU, 56, Color(col, fade * (0.14 if is_flare else 0.10)), maxf(8.0, 18.0 * zoom), true)
			draw_arc(ping_s, ring_r, 0.0, TAU, 56, Color(col, fade * (0.48 if is_flare else 0.34)), maxf(2.0, 4.0 * zoom), true)
			if is_flare:
				draw_arc(ping_s, ring_r * 0.64, 0.0, TAU, 44, Color(col, fade * 0.24), maxf(1.5, 3.0 * zoom), true)

		# Soft directional Flare beacon on the Thruster's dark perimeter when a Flare signals.
		if me_is_thruster and is_flare and id != view.who:
			var flare_active: bool = g > 0.15 or age < Pond.PING_LIFETIME
			if flare_active:
				var delta: Vector2 = pl.pos - me_pos
				var dist := delta.length()
				if dist > 250.0:
					var dir := delta / dist
					var ring_w := 268.0
					var beacon_s: Vector2 = view.screen(me_pos + dir * ring_w)
					var ang := dir.angle()
					var strength := maxf(g, 1.0 - clampf(age / Pond.PING_LIFETIME, 0.0, 1.0))
					var center_s: Vector2 = view.screen(me_pos)
					draw_arc(center_s, ring_w * zoom, ang - 0.30, ang + 0.30, 20, Color(FLARE_PING, 0.14 * strength), maxf(10.0, 18.0 * zoom), true)
					draw_arc(center_s, ring_w * zoom, ang - 0.20, ang + 0.20, 16, Color(FLARE_PING, 0.42 * strength), maxf(2.5, 4.5 * zoom), true)
					draw_circle(beacon_s, (22.0 + 12.0 * strength) * zoom, Color(FLARE_PING, 0.16 * strength))
					draw_circle(beacon_s, (8.0 + 5.0 * strength) * zoom, Color(FLARE_PING, 0.42 * strength))

	if debug_shapes:
		_draw_debug(puz, zoom)


func _draw_debug(puz: Dictionary, zoom: float) -> void:
	# Exact physics capsules of the T-shape piece (bright green) + center of mass & +X stem axis.
	var piece: Dictionary = puz.piece
	var cap_r: float = float(piece.get("radius", 30.0)) * zoom
	for c: Vector4 in Puzzle.world_capsules(piece):
		var a: Vector2 = view.screen(Vector2(c.x, c.y))
		var b: Vector2 = view.screen(Vector2(c.z, c.w))
		var delta := b - a
		var length := delta.length()
		if length > 0.5:
			var n := Vector2(-delta.y, delta.x) / length * cap_r
			draw_line(a + n, b + n, Color(0.25, 1.0, 0.45, 0.9), 2.0, true)
			draw_line(a - n, b - n, Color(0.25, 1.0, 0.45, 0.9), 2.0, true)
		draw_arc(a, cap_r, 0.0, TAU, 24, Color(0.25, 1.0, 0.45, 0.9), 2.0, true)
		draw_arc(b, cap_r, 0.0, TAU, 24, Color(0.25, 1.0, 0.45, 0.9), 2.0, true)
	var c_s: Vector2 = view.screen(piece.pos)
	var axis_s: Vector2 = view.screen(piece.pos + Vector2.from_angle(float(piece.angle)) * 120.0)
	draw_circle(c_s, 5.0, Color(1.0, 0.25, 0.35, 0.95))
	draw_line(c_s, axis_s, Color(1.0, 0.25, 0.35, 0.95), 2.5, true)

	# Exact physics wall capsules (magenta).
	var wr: float = float(puz.get("wall_radius", 28.0)) * zoom
	for w: Vector4 in puz.walls:
		var a: Vector2 = view.screen(Vector2(w.x, w.y))
		var b: Vector2 = view.screen(Vector2(w.z, w.w))
		var delta := b - a
		var length := delta.length()
		if length > 0.5:
			var n := Vector2(-delta.y, delta.x) / length * wr
			draw_line(a + n, b + n, Color(1.0, 0.3, 0.9, 0.75), 1.5, true)
			draw_line(a - n, b - n, Color(1.0, 0.3, 0.9, 0.75), 1.5, true)
		draw_arc(a, wr, 0.0, TAU, 20, Color(1.0, 0.3, 0.9, 0.75), 1.5, true)
		draw_arc(b, wr, 0.0, TAU, 20, Color(1.0, 0.3, 0.9, 0.75), 1.5, true)

	# Exact player head collision circles (cyan).
	for pl: Dictionary in view.state.players.values():
		draw_arc(view.screen(pl.pos), 35.0 * zoom, 0.0, TAU, 24, Color(0.3, 0.95, 1.0, 0.8), 1.5, true)
