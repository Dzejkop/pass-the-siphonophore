extends RefCounted
## Host-only simulation. The state dictionary is also a complete render snapshot
## for late joins. Commands carry cumulative edge counts for taps between ticks.
const Habitat = preload("habitat.gd")
const Segments = preload("segments.gd")
const RADIUS := 35.0
const SPEED := Segments.Swim.MAX_SPEED

var segments := Segments.new()
var previous := {}
var state := {
	"players": {},
	"segments": {},
	"rocks": Habitat.REEF,
	"time": 0.0
}


func _init() -> void:
	# Both cells belong to the pond. Joining, leaving and swimming past them
	# never grant extra copies. Drag onto the end of a colony or whistle.
	segments.spawn(state, "lantern", Vector2(-204, -18))
	segments.spawn(state, "echo", Vector2(-120, 125))


func add_player(id: int) -> void:
	if id in state.players or id <= 0:
		return
	var offset := Vector2(-92 * (state.players.size() / 4.0), -92 * (state.players.size() % 4))
	state.players[id] = {
		"pos": Vector2(-380, 70) + offset,
		"dir": Vector2.RIGHT,
		"vel": Vector2.ZERO,
		"z": Habitat.MID,
		"tail": [],
		"glow": 0.0,
		"whistle": 0.0,
		"held": 0,
		"pulse": 0.0,
		"phase": 0.7 * id,
		"squeeze": Vector2.ZERO,
		"squeeze_rate": Vector2.ZERO,
		"turn": 0.0,
		"drive": Vector2.ZERO,
		"effort": 0.0,
	}
	previous[id] = {}


func remove_player(id: int) -> void:
	if state.players.has(id):
		segments.release_all(state, id)
		state.players.erase(id)
		previous.erase(id)


func _count(cmd: Dictionary, key: String, fallback := 0) -> int:
	var value = cmd.get(key, fallback)
	return value if value is int else fallback


func _vector(cmd: Dictionary, key: String, fallback: Vector2) -> Vector2:
	var value = cmd.get(key)
	return value if value is Vector2 and value.is_finite() else fallback


func _input(who: int, cmd: Dictionary, dt: float) -> void:
	var p: Dictionary = state.players[who]
	var old: Dictionary = previous[who]
	var edges := {}
	for key in ["press", "depth", "flash", "recall"]:
		edges[key] = _count(cmd, key, old.get(key, 0))
	var dz: int = edges.depth - old.get("depth", 0)
	p.whistle = maxf(0.0, p.whistle - dt * 1.55)
	p.pulse = maxf(0.0, p.pulse - dt)
	if dz and not segments.pulls.has(who):
		p.z = clampi(p.z + dz, Habitat.LOW, Habitat.HIGH)
		for i in p.tail:
			state.segments[i].z = p.z
	if edges.flash != old.get("flash", 0):
		p.pulse = 0.23
	var lit: bool = p.pulse > 0.0 or cmd.get("signal_on", false)
	p.glow = move_toward(p.glow, 1.0 if lit else 0.0, dt * (13.0 if lit else 6.0))
	if edges.recall != old.get("recall", 0):
		segments.whistle(state, who)
	segments.pointer(
		state,
		who,
		edges.press != old.get("press", 0),
		bool(cmd.get("down", false)),
		_count(cmd, "target"),
		_vector(cmd, "aim", p.pos)
	)
	previous[who] = edges

	p.drive = _vector(cmd, "move", Vector2.ZERO).limit_length(1.0)


func step(dt: float, commands: Dictionary) -> void:
	if dt <= 0.0:
		return
	state.time += dt
	for who in state.players:
		_input(who, commands.get(who, {}), dt)
	segments.step(state, dt)
