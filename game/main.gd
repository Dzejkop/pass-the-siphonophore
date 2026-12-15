extends Node
## Local and host use identical fixed-step rules. Guests transmit intents only.
const Pond = preload("res://sim/pond.gd")
const Session = preload("res://net/session.gd")
const Habitat = preload("res://art/habitat.gd")
const Hud = preload("res://ui/hud.gd")
const Choir = preload("res://audio/choir.gd")
var session
var sim
var view
var hud
var choir
var commands: Dictionary = {}
var control: Dictionary
var incoming: Dictionary = {}
var recent: Dictionary = {}
var tick := 0
var started := false
var local_relay


func _ready():
	var args := OS.get_cmdline_user_args()
	if (args.has("--relay") or args.has("--serve")) and not OS.has_feature("web"):
		set_process(false)
		set_physics_process(false)
		set_process_input(false)
		if args.has("--serve"):
			add_child(preload("res://net/web_service.gd").new())
			if DisplayServer.get_name() != "headless":
				add_child(preload("res://net/launcher.gd").new())
		add_child(preload("res://net/relay_service.gd").new())
		return
	session = Session.new()
	add_child(session)
	_reset()
	session.reset_session.connect(_reset)
	session.player_joined.connect(func(id): sim.add_player(id))
	session.player_left.connect(
		func(id):
			sim.remove_player(id)
			commands.erase(id)
	)
	session.input_received.connect(func(id, c): commands[id] = c)
	session.state_received.connect(_receive)
	view = Habitat.new()
	add_child(view)
	choir = Choir.new()
	add_child(choir)
	hud = Hud.new()
	hud.game = self
	add_child(hud)
	started = true


func host_room(url: String):
	# Desktop hosts can start a private relay when the launcher isn't running.
	if not OS.has_feature("web") and url == Session.DEFAULT_URL and not local_relay:
		var relay = preload("res://net/room_relay.gd").new()
		if relay.listen(9080) == OK:
			local_relay = relay
	session.host_room(url)


func _reset():
	sim = Pond.new()
	sim.add_player(1)
	commands = {}
	control = {
		"move": Vector2.ZERO,
		"aim": Vector2.ZERO,
		"down": false,
		"press": 0,
		"target": 0,
		"signal_on": false,
		"flash": 0,
		"depth": 0,
		"recall": 0
	}
	incoming = {}
	recent = {}


func _receive(s: Dictionary):
	if not s.has("players") or not s.players.has(session.local_id):
		return
	if incoming.is_empty():
		sim.state = s.duplicate(true)
		recent = {}
	incoming = s


func _smooth_guest(dt: float):
	if incoming.is_empty():
		return
	# Ease toward the latest sample for slow connections, keeping ownership exact.
	var s: Dictionary = sim.state
	for group in ["players", "segments"]:
		for id in s[group].keys():
			if not incoming[group].has(id):
				s[group].erase(id)
		for id in incoming[group]:
			var next: Dictionary = incoming[group][id]
			var old: Dictionary = s[group].get(id, next)
			var w := 1. - exp(-dt * 44.)
			var pose := next.duplicate(true)
			pose.pos = old.pos.lerp(next.pos, w)
			pose.phase = lerpf(old.phase, next.phase, w)
			pose.squeeze = old.squeeze.lerp(next.squeeze, w)
			pose.dir = Vector2.from_angle(lerp_angle(old.dir.angle(), next.dir.angle(), w))
			s[group][id] = pose
	for key in incoming:
		if key not in ["players", "segments"]:
			s[key] = incoming[key]


func _pick(pt: Vector2) -> int:
	var s: Dictionary = sim.state
	var me: int = session.local_id
	if not s.players.has(me):
		return 0
	var p: Dictionary = s.players[me]
	var best := 50.
	var choice := 0
	for i in s.segments:
		var b: Dictionary = s.segments[i]
		if b.z != p.z or (b.owner != 0 and b.owner != me) or (b.holder != 0 and b.holder != me):
			continue
		if b.pos.distance_to(p.pos) > 465.:
			continue
		var distance: float = pt.distance_to(b.pos)
		if distance < best:
			choice = i
			best = distance
	return choice


func _notification(what: int):
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and started:
		control.down = false


func _input(e: InputEvent):
	if not started:
		return
	if e is InputEventMouseButton or e is InputEventKey:
		if e.is_pressed():
			choir.start()
	if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT and not e.pressed:
		control.down = false
	if e is InputEventKey and e.pressed and not e.echo:
		if e.keycode == KEY_ESCAPE or (hud.panel == "help" and e.keycode in [KEY_H, KEY_F1]):
			hud.show_panel("help" if hud.panel == "" else "")
			return
		if hud.panel != "":
			return
		match e.keycode:
			KEY_Q:
				control.depth += 1
			KEY_E:
				control.depth -= 1
			KEY_R:
				control.recall += 1
			KEY_SPACE:
				control.flash += 1
			KEY_H, KEY_F1:
				hud.show_panel("help")
			KEY_M:
				hud.toggle_sound()
	if e is InputEventMouseButton and e.pressed and hud.panel == "":
		if hud.hit_ui(e.position):
			return
		match e.button_index:
			MOUSE_BUTTON_WHEEL_UP:
				control.depth += 1
			MOUSE_BUTTON_WHEEL_DOWN:
				control.depth -= 1
			MOUSE_BUTTON_LEFT:
				control.target = _pick(view.world(e.position))
				control.press += 1
				control.down = true


func _physics_process(dt: float):
	if not started:
		return
	tick += 1
	control.aim = view.world(get_viewport().get_mouse_position())
	if hud.panel == "":
		control.move = (
			Vector2(
				(
					float(Input.is_physical_key_pressed(KEY_D))
					- float(Input.is_physical_key_pressed(KEY_A))
				),
				float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W))
			)
			. normalized()
		)
		control.signal_on = Input.is_key_pressed(KEY_SPACE)
	else:
		control.move = Vector2.ZERO
		control.signal_on = false
		control.down = false
	if session.role == "guest":
		session.send_input(control)
		_smooth_guest(dt)
	else:
		commands[1] = control
		sim.step(dt, commands)
		if session.role == "host" and tick % 2 == 0:
			session.send_state(sim.state)


func _process(dt: float):
	if not started:
		return
	if local_relay:
		local_relay.poll()
	var s: Dictionary = sim.state
	if not s.players.has(session.local_id):
		return
	var pointer := get_viewport().get_mouse_position()
	view.hover = _pick(view.world(pointer)) if hud.panel == "" and not hud.hit_ui(pointer) else 0
	Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND if view.hover else Input.CURSOR_ARROW)
	view.inspecting = hud.panel == "" and Input.is_physical_key_pressed(KEY_SHIFT)
	view.present(s, session.local_id, dt)
	hud.refresh(s, session.local_id)
	_audio(s, s.players[session.local_id])


func _audio(s: Dictionary, p: Dictionary):
	var now := {"tail": p.tail.size(), "depth": p.z, "pulse": p.pulse, "whistle": p.whistle}
	if recent:
		if recent.depth != now.depth:
			choir.play("depth")
		for k in ["whistle", "pulse"]:
			if now[k] > recent[k]:
				choir.play(k)
		if recent.tail != now.tail:
			choir.play("join" if now.tail > recent.tail else "detach")
	for i in s.segments:
		now[i] = s.segments[i].on
		if recent.has(i) and now[i] != recent[i]:
			choir.play("toggle")
	recent = now
