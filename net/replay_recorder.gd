extends RefCounted
## Records compact JSONL replay snapshots for each puzzle period so a timelapse
## video of the swarming colony can be rendered when the puzzle completes.
const Puzzle = preload("res://sim/puzzle.gd")
const Pond = preload("res://sim/pond.gd")

const SAMPLE_INTERVAL := 0.5

var active_path := ""
var _file: FileAccess = null
var _accum := 0.0
var _frame_count := 0


func begin(data_dir: String, puzzle: Dictionary) -> String:
	close()
	if data_dir.is_empty():
		return ""
	var replays_dir := data_dir.path_join("replays")
	DirAccess.make_dir_recursive_absolute(replays_dir)
	var pid: int = int(puzzle.get("id", 1))
	active_path = replays_dir.path_join("puzzle_%04d.jsonl" % pid)
	_file = FileAccess.open(active_path, FileAccess.WRITE)
	if _file == null:
		push_error("ReplayRecorder: could not open %s" % active_path)
		active_path = ""
		return ""
	_accum = SAMPLE_INTERVAL
	_frame_count = 0

	var walls_json: Array = []
	for w: Vector4 in puzzle.walls:
		walls_json.append([_r(w.x), _r(w.y), _r(w.z), _r(w.w)])
	var caps_json: Array = []
	for c: Vector4 in puzzle.piece.capsules:
		caps_json.append([_r(c.x), _r(c.y), _r(c.z), _r(c.w)])
	var goal: Dictionary = puzzle.goal
	var header := {
		"type": "header",
		"puzzle_id": pid,
		"seed": int(puzzle.get("seed", 0)),
		"peak_players": int(puzzle.get("peak_players", 6)),
		"duration": _r(float(puzzle.get("duration", Puzzle.DEFAULT_DURATION))),
		"started_unix": int(Time.get_unix_time_from_system()),
		"bounds": [[Puzzle.BOUNDS_MIN.x, Puzzle.BOUNDS_MIN.y], [Puzzle.BOUNDS_MAX.x, Puzzle.BOUNDS_MAX.y]],
		"wall_radius": _r(float(puzzle.get("wall_radius", 28.0))),
		"walls": walls_json,
		"capsule_radius": _r(float(puzzle.piece.get("radius", 30.0))),
		"capsules": caps_json,
		"goal": [_r(goal.pos.x), _r(goal.pos.y), _r(goal.radius)],
	}
	_file.store_line(JSON.stringify(header))
	_file.flush()
	return active_path


func tick(state: Dictionary, dt: float, force: bool = false) -> void:
	if _file == null or not state.has("puzzle"):
		return
	if state.players.is_empty() and not force:
		return
	_accum += dt
	if not force and _accum < SAMPLE_INTERVAL:
		return
	_accum = 0.0
	var puz: Dictionary = state.puzzle
	var piece: Dictionary = puz.piece
	var players_arr: Array = []
	for id in state.players:
		var p: Dictionary = state.players[id]
		var role_int := 1 if p.get("role", Puzzle.ROLE_THRUSTER) == Puzzle.ROLE_FLARE else 0
		var pinging := 1 if p.get("ping_age", Pond.PING_LIFETIME) < 0.6 else 0
		players_arr.append([id, _r(p.pos.x), _r(p.pos.y), role_int, _r2(p.glow), pinging])
	var frame := {
		"type": "frame",
		"t": _r2(float(puz.elapsed)),
		"piece": [_r(piece.pos.x), _r(piece.pos.y), _r3(piece.angle), _r2(piece.get("push_energy", 0.0))],
		"players": players_arr,
	}
	_file.store_line(JSON.stringify(frame))
	_frame_count += 1
	if _frame_count % 20 == 0:
		_file.flush()


func finish(reason: String, puzzle: Dictionary, observed_peak: int) -> String:
	var finished_path := active_path
	if _file != null:
		var footer := {
			"type": "end",
			"reason": reason,
			"puzzle_id": int(puzzle.get("id", 1)),
			"elapsed": _r2(float(puzzle.get("elapsed", 0.0))),
			"solved": bool(puzzle.get("solved", false)),
			"observed_peak": observed_peak,
			"frames": _frame_count,
			"ended_unix": int(Time.get_unix_time_from_system()),
		}
		_file.store_line(JSON.stringify(footer))
		_file.flush()
	close()
	return finished_path


func close() -> void:
	if _file != null:
		_file.close()
		_file = null


static func _r(v: float) -> float:
	return snappedf(v, 0.1)


static func _r2(v: float) -> float:
	return snappedf(v, 0.01)


static func _r3(v: float) -> float:
	return snappedf(v, 0.001)
