extends SceneTree
## Starts an isolated loopback relay, a host and two guests. No existing relay needed.

const Relay := preload("res://net/room_relay.gd")
const Session := preload("res://net/session.gd")
const Pond := preload("res://sim/pond.gd")
const LANTERN := 1
const ECHO := 2
var pond := Pond.new()
var relay := Relay.new()
var host := Session.new()
var guest := Session.new()
var other := Session.new()
var joins: Array[int] = []
var departures: Array[int] = []
var inputs: Array = []
var states: Dictionary = {}
var steps := 0
var started := 0
var url := ""


func _initialize() -> void:
	Engine.max_fps = 120
	if relay.listen(0) != OK:
		printerr("Could not bind local test relay")
		quit(1)
		return
	url = "ws://127.0.0.1:%d" % relay.server.get_local_port()
	for node in [host, guest, other]:
		root.add_child(node)
	host.player_joined.connect(func(id): joins.append(id))
	host.player_left.connect(func(id): departures.append(id))
	host.player_joined.connect(pond.add_player)
	host.player_left.connect(pond.remove_player)
	host.input_received.connect(_on_input)
	guest.state_received.connect(func(state): states[guest.local_id] = state)
	other.state_received.connect(func(state): states[other.local_id] = state)
	pond.add_player(1)
	if not _valid_pool(pond.state, 0, false):
		printerr("Expected one loose Lantern and one loose Echo before room creation")
		quit(1)
		return
	started = Time.get_ticks_msec()
	host.host_room(url)


func _on_input(id: int, command: Dictionary) -> void:
	inputs.append(id)
	pond.step(1.0 / 60.0, {id: command})


func _grab(down: bool, aim: Vector2, press := 1) -> Dictionary:
	return {
		"move": Vector2.ZERO, "aim": aim, "down": down, "press": press,
		"target": LANTERN, "signal_on": false, "flash": 0,
		"depth": 0, "recall": 0, "extra": "allowed"
	}


func _valid_pool(snapshot: Dictionary, owner_id: int, lit: bool) -> bool:
	var pool: Dictionary = snapshot.segments
	if pool.size() != 2 or not pool.has(LANTERN) or not pool.has(ECHO):
		return false
	if pool[LANTERN].kind != "lantern" or pool[ECHO].kind != "echo":
		return false
	if pool[LANTERN].owner != owner_id or pool[LANTERN].on != lit:
		return false
	if pool[ECHO].owner or pool[ECHO].on or pool[ECHO].holder or pool[LANTERN].holder:
		return false
	for id in snapshot.players:
		var expected := [LANTERN] if id == owner_id else []
		if snapshot.players[id].tail != expected:
			return false
	return owner_id == 0 or snapshot.players.has(owner_id)


func _received_twice(owner_id: int, lit := true) -> bool:
	if states.size() != 2 or not _valid_pool(pond.state, owner_id, lit):
		return false
	for snapshot in states.values():
		if not _valid_pool(snapshot, owner_id, lit):
			return false
		if snapshot.players.keys() != pond.state.players.keys():
			return false
		for id in [LANTERN, ECHO]:
			if snapshot.segments[id].pos != pond.state.segments[id].pos:
				return false
	states.clear()
	return true


func _process(_delta: float) -> bool:
	relay.poll()
	if Time.get_ticks_msec() - started > 7500:
		printerr("Timed out at step %d: %s / %s / %s" % [steps, host.status, guest.status, other.status])
		quit(1)
		return false
	match steps:
		0:
			if host.role == "host" and host.code.length() == 5:
				guest.join_room(url, "ZZZZZ" if host.code != "ZZZZZ" else "AAAAA")
				steps += 1
		1:
			if guest.role == "solo" and guest.status == "Room not found":
				guest.join_room(url, host.code.to_lower())
				steps += 1
		2:
			if guest.role == "guest" and joins == [guest.local_id]:
				other.join_room(url, host.code)
				steps += 1
		3:
			if other.role == "guest" and joins == [2, 3]:
				host.send_state(pond.state)
				steps += 1
		4:
			if _received_twice(0, false):
				other.send_input({"aim": Vector2.ZERO})
				guest.send_input(_grab(true, pond.state.segments[LANTERN].pos))
				steps += 1
		5:
			if inputs == [2] and pond.state.segments[LANTERN].holder == 2:
				guest.send_input(_grab(false, pond.state.players[2].pos))
				steps += 1
		6:
			if inputs == [2, 2] and pond.state.players[2].tail == [LANTERN]:
				guest.send_input(_grab(false, pond.state.segments[LANTERN].pos, 2))
				steps += 1
		7:
			if inputs == [2, 2, 2] and pond.state.segments[LANTERN].on:
				host.send_state(pond.state)
				steps += 1
		8:
			if _received_twice(2):
				guest.leave()
				steps += 1
		9:
			if departures == [2] and host.role == "host" and other.role == "guest":
				guest.join_room(url, host.code)
				steps += 1
		10:
			if guest.local_id == 4 and joins == [2, 3, 4]:
				host.send_state(pond.state)
				steps += 1
		11:
			if _received_twice(0):
				host.leave()
				steps += 1
		12:
			if other.role == "solo" and guest.role == "solo" and guest.status == "Host left the room":
				print("PASS: room and input validation, two shared bodies, Lantern grab and toggle, drop, rejoin, closure")
				quit(0)
	return false
