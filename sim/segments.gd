extends RefCounted
## Every segment has a single id for its lifetime. A tail only stores references
## to those ids, so a lit Lantern keeps its state when another swimmer picks it up.
const Habitat = preload("habitat.gd")
const Swim = preload("swim.gd")
const REACH := 465.0
const SNAP := 98.0
const BREAK_DISTANCE := 32.0
const RADIUS := 30.0
const SPACING := Swim.PITCH
const LOOP_SECONDS := 3.0

var next_id := 1
var pulls := {}  # player -> {id, start, detached}
var recordings := {}  # Echo id -> {player, clock, pulses}
var hands := {}  # segment -> hand target (including a short settle on release)
var swim := Swim.new()


func spawn(world: Dictionary, kind: String, pos: Vector2, depth := Habitat.MID) -> int:
	var i := next_id
	next_id += 1
	world.segments[i] = {
		"kind": kind,
		"pos": pos,
		"vel": Vector2.ZERO,
		"z": depth,
		"owner": 0,
		"holder": 0,
		"on": false,
		"glow": 0.0,
		"recording": false,
		"id": i,
		"dir": Vector2.RIGHT,
		"phase": 0.7 * i,
		"squeeze": Vector2.ZERO,
		"squeeze_rate": Vector2.ZERO,
		"stretch": 0.0,
		"pop": 0.0,
		"effort": 0.0,
		"reeling": false,
	}
	return i


func give(world: Dictionary, who: int, kind: String, pos: Vector2) -> int:
	var p: Dictionary = world.players[who]
	var i := spawn(world, kind, pos, p.z)
	world.segments[i].dir = p.dir
	world.segments[i].phase = p.phase
	_attach(world, who, i)
	return i


func drop_chain(world: Dictionary, who: int, first: int) -> void:
	var tail: Array = world.players[who].tail
	for n in range(first, tail.size()):
		var body: Dictionary = world.segments[tail[n]]
		body.owner = 0
		body.holder = 0
		body.reeling = false
		body.pop = 1.0
		body.vel *= 0.56
		if n > first:
			var side := -1.0 if (n - first) % 2 == 1 else 1.0
			body.vel += body.dir.rotated(side * 1.98) * 192.0
	tail.resize(first)


func release_all(world: Dictionary, who: int) -> void:
	if pulls.has(who):
		world.segments[pulls[who].id].holder = 0
		hands.erase(pulls[who].id)
		pulls.erase(who)
	drop_chain(world, who, 0)


func _activate(world: Dictionary, who: int, i: int) -> void:
	var body: Dictionary = world.segments[i]
	body.on = not body.on
	match body.kind:
		"echo":
			body.recording = body.on
			if body.on:
				recordings[i] = {"player": who, "clock": 0.0, "pulses": []}
			else:
				recordings.erase(i)


func _update_light(world: Dictionary, i: int, dt: float) -> void:
	var body: Dictionary = world.segments[i]
	var lit: bool = body.on
	if recordings.has(i):
		var track: Dictionary = recordings[i]
		track.clock += dt
		if track.clock >= LOOP_SECONDS:
			body.recording = false
			track.clock -= LOOP_SECONDS
		if body.recording:
			var source: Dictionary = world.players.get(track.player, {})
			lit = source.get("glow", 0.0) > 0.5
			if lit:
				track.pulses.append(track.clock)
		elif track.pulses.is_empty():
			# An empty loop still gives a visible hint of the Echo's purpose.
			lit = track.clock < 0.2 or (track.clock > 0.43 and track.clock < 0.63)
		else:
			lit = false
			for moment: float in track.pulses:
				if absf(track.clock - moment) < dt:
					lit = true
					break
	body.glow = move_toward(body.glow, 1.0 if lit else 0.0, dt * 14.0)


func _can_grab(p: Dictionary, body: Dictionary, who: int) -> bool:
	return (
		body.holder == 0
		and (body.owner == 0 or body.owner == who)
		and p.z == body.z
		and p.pos.distance_to(body.pos) <= REACH + 0.1
	)


func whistle(world: Dictionary, who: int) -> void:
	var p: Dictionary = world.players[who]
	p.whistle = 1.0
	for i in world.segments:
		var body: Dictionary = world.segments[i]
		if body.owner == 0 and not body.on and _can_grab(p, body, who):
			_attach(world, who, i)


func _attach(world: Dictionary, who: int, i: int) -> void:
	var p: Dictionary = world.players[who]
	var body: Dictionary = world.segments[i]
	body.owner = who
	body.reeling = true
	body.pop = 1.0
	body.vel = body.vel.limit_length(260.0)
	p.tail.append(i)
	hands.erase(i)


func pointer(world: Dictionary, who: int, pressed: bool, down: bool, target: int, aim: Vector2) -> void:
	var p: Dictionary = world.players[who]
	# A press reserves only an eligible body, before deciding click vs drag.
	if pressed:
		if pulls.has(who):
			_release(world, who, false)
		if target in world.segments and _can_grab(p, world.segments[target], who):
			world.segments[target].holder = who
			hands.erase(target)
			pulls[who] = {
				"id": target,
				"start": aim,
				"origin": world.segments[target].pos,
				"offset": Vector2.ZERO,
				"detached": false
			}
	if not pulls.has(who):
		return
	var grab: Dictionary = pulls[who]
	var body: Dictionary = world.segments[grab.id]
	grab.offset = aim - grab.start
	var threshold := BREAK_DISTANCE if body.owner else 8.0
	if not grab.detached and grab.offset.length() >= threshold:
		if body.owner:
			var index: int = p.tail.find(grab.id)
			var mate: Dictionary = p if index == 0 else world.segments[p.tail[index - 1]]
			mate.vel -= grab.offset.normalized() * (40.0 if index == 0 else 160.0)
			drop_chain(world, who, index)
		grab.detached = true
		body.holder = who
		p.held = grab.id
	# Keep a small margin for the recoil so a max-reach drop remains grabbable.
	var dest: Vector2 = p.pos + (aim - p.pos).limit_length(REACH - 7)
	if grab.detached:
		var tip: Vector2 = p.pos if p.tail.is_empty() else world.segments[p.tail.back()].pos
		var toward: Vector2 = dest - tip
		# Once inside the snap radius, slide the carried body against the
		# existing one instead of overlapping then jumping apart on release.
		if toward.length_squared() < 65.0 * 65.0:
			if toward.length_squared() < 24.0 * 24.0:
				toward = body.pos - tip
			dest = tip + (toward.normalized() if toward.length() > 0.1 else -p.dir) * 65.0
	hands[grab.id] = {
		"dest":
		(
			Habitat.terrain(world.rocks, dest, RADIUS)
			if grab.detached
			else grab.origin + grab.offset
		),
		"aim": aim,
		"pulling": not grab.detached,
		"released": false,
		"lifetime": 0.35
	}
	if not down:
		_release(world, who, true)


func _release(world: Dictionary, who: int, click: bool) -> void:
	var p: Dictionary = world.players[who]
	var grab: Dictionary = pulls[who]
	var body: Dictionary = world.segments[grab.id]
	if not grab.detached:
		hands.erase(grab.id)
		if click:
			_activate(world, who, grab.id)
	elif click:
		var tip: Vector2 = p.pos if p.tail.is_empty() else world.segments[p.tail.back()].pos
		if hands[grab.id].aim.distance_to(tip) <= SNAP:
			_attach(world, who, grab.id)
		else:
			hands[grab.id].released = true
			body.pop = 1.0
	else:
		hands.erase(grab.id)
	body.holder = 0
	p.held = 0
	pulls.erase(who)


func step(world: Dictionary, dt: float) -> void:
	for i in world.segments:
		_update_light(world, i, dt)
	swim.advance(world, hands, dt)
