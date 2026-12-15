extends Node
## The loop and cues are original, pre-rendered samples so the browser and
## desktop versions use the same sounds without needing a live synthesizer.

const CUES := ["tide", "pulse", "whistle", "detach", "join", "toggle", "depth"]
const TIDE_DB := -6.0

var _players := {}
var _last_play := {}
var _started := false
var _muted := false
var _fade: Tween


func _ready() -> void:
	# Allow headless simulations to run before any editor imports.
	if DisplayServer.get_name() == "headless":
		return
	for cue in CUES:
		var path := "res://audio/%s.wav" % cue
		if not ResourceLoader.exists(path):
			continue
		var sound := AudioStreamPlayer.new()
		sound.name = cue
		sound.stream = load(path)
		sound.max_polyphony = 1 if cue == "tide" else 2
		add_child(sound)
		_players[cue] = sound


func start() -> void:
	# Called on the first user gesture, respecting browser autoplay policies.
	_started = true
	if _muted or not _players.has("tide"):
		return
	var tide: AudioStreamPlayer = _players.tide
	if tide.playing:
		return
	tide.volume_db = -48.0
	tide.play()
	_fade = create_tween()
	_fade.tween_property(tide, "volume_db", TIDE_DB, 1.1).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)


func play(cue: String) -> void:
	if _muted or not _started or cue == "tide" or not _players.has(cue):
		return
	# Multiple segments can be released on precisely the same tick.
	var now := Time.get_ticks_msec()
	if now - _last_play.get(cue, -200) < 90:
		return
	_last_play[cue] = now
	var sound: AudioStreamPlayer = _players[cue]
	sound.play()


func set_muted(muted: bool) -> void:
	_muted = muted
	if muted:
		if _fade and _fade.is_valid():
			_fade.kill()
		for sound: AudioStreamPlayer in _players.values():
			sound.stop()
	elif _started:
		start()
