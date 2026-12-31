extends Node
## Sound effects and music, all synthesised by tools/make_audio.py.
## Effects are raw stereo PCM, music is Ogg Vorbis; both are loaded as plain
## bytes so Godot's importer is not involved.
##
## The mix: effects go through a touch of room reverb, music has its own bus
## (muffled while paused, ducked for a moment on a knock-out), ambience sits
## quietly underneath, and a limiter on the master keeps it all from clipping.

const RATE := 44100
const EFFECTS := ["jump", "stomp", "out", "pickup", "bump", "throw", "gem", "bounce", "crack", "spawn",
	"win", "count", "go", "streak", "land", "hup", "yay", "waa", "ooh", "cheer", "tick", "ok", "back",
	"alarm", "roll", "tink"]
const TRACKS := ["moss", "frost", "ember", "cloud", "ruin", "neon", "menu"]
const VOICE_PITCH := [0.88, 1.0, 1.16, 1.32]

var _streams := {}
var _voices: Array = []
var _next := 0
var _music: AudioStreamPlayer
var _amb: AudioStreamPlayer
var _track := ""
var _bus := 0
var _muffle: AudioEffectLowPassFilter
var _muffled := false
var _tense := false
var _hype := 0.0
var _duck := 0.0


func _ogg(file: String) -> AudioStreamOggVorbis:
	var bytes := FileAccess.get_file_as_bytes("res://assets/audio/%s.mus" % file)
	if bytes.is_empty():
		return null
	var o := AudioStreamOggVorbis.load_from_buffer(bytes)
	if o != null:
		o.loop = true
	return o


func _bus_add(bus_name: String) -> int:
	var i := AudioServer.bus_count
	AudioServer.add_bus(i)
	AudioServer.set_bus_name(i, bus_name)
	AudioServer.set_bus_send(i, "Master")
	return i


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for n in EFFECTS:
		var bytes := FileAccess.get_file_as_bytes("res://assets/audio/%s.pcm" % n)
		if bytes.is_empty():
			continue
		var s := AudioStreamWAV.new()
		s.format = AudioStreamWAV.FORMAT_16_BITS
		s.mix_rate = RATE
		s.stereo = true
		s.data = bytes
		_streams[n] = s
	for n in TRACKS:
		var base := _ogg(n)
		if base == null:
			continue
		var extra := _ogg(n + "_hype")
		if extra == null:
			_streams[n] = base
		else:
			# two recordings kept in step; the second one is faded in and out
			var both := AudioStreamSynchronized.new()
			both.stream_count = 2
			both.set_sync_stream(0, base)
			both.set_sync_stream(1, extra)
			both.set_sync_stream_volume(1, -60.0)
			_streams[n] = both
		var air := _ogg(n + "_air")
		if air != null:
			_streams[n + "_air"] = air

	AudioServer.add_bus_effect(0, AudioEffectHardLimiter.new())
	_bus = _bus_add("Music")
	_muffle = AudioEffectLowPassFilter.new()
	_muffle.cutoff_hz = 20000.0
	AudioServer.add_bus_effect(_bus, _muffle)
	var fx := _bus_add("Fx")
	var room := AudioEffectReverb.new()
	room.room_size = 0.35
	room.damping = 0.6
	room.wet = 0.1
	room.dry = 1.0
	AudioServer.add_bus_effect(fx, room)

	# effects are placed left to right like the things that make them
	for i in 14:
		var p := AudioStreamPlayer2D.new()
		p.bus = "Fx"
		p.max_distance = 100000.0
		p.attenuation = 0.00001
		p.panning_strength = 1.6
		add_child(p)
		_voices.append(p)
	_music = AudioStreamPlayer.new()
	_music.bus = "Music"
	_music.volume_db = -7.0
	add_child(_music)
	_amb = AudioStreamPlayer.new()
	_amb.bus = "Music"
	_amb.volume_db = -15.0
	add_child(_amb)


func _process(dt: float) -> void:
	var want := 600.0 if _muffled else 20000.0
	_muffle.cutoff_hz = lerpf(_muffle.cutoff_hz, want, minf(1.0, dt * 8.0))
	_duck = maxf(0.0, _duck - dt * 16.0)
	AudioServer.set_bus_volume_db(_bus, -_duck)
	_hype = move_toward(_hype, 1.0 if _tense else 0.0, dt * 0.9)
	if _music.stream is AudioStreamSynchronized:
		_music.stream.set_sync_stream_volume(1, linear_to_db(maxf(_hype, 0.001)))


## `x` is where on the 640 wide screen the sound comes from (-1: the middle).
func play(n: String, pitch := 1.0, volume_db := -3.0, x := -1.0) -> void:
	if not Cfg.sfx_on or not _streams.has(n):
		return
	var p: AudioStreamPlayer2D = _voices[_next]
	p.global_position = Vector2(x if x >= 0.0 else 320.0, 180.0)
	_next = (_next + 1) % _voices.size()
	p.stream = _streams[n]
	p.pitch_scale = pitch * randf_range(0.96, 1.04)
	p.volume_db = volume_db
	p.play()


## A puff says something. Every puff has its own pitch.
func voice(n: String, slot: int, x := -1.0, volume_db := -7.0) -> void:
	play(n, VOICE_PITCH[clampi(slot, 0, 3)], volume_db, x)


func music(n: String) -> void:
	_track = n
	_tense = false
	_muffled = false
	_hype = 0.0
	if not Cfg.music_on or not _streams.has(n):
		_music.stop()
		_amb.stop()
		return
	if _music.stream == _streams[n] and _music.playing:
		return
	_music.stream = _streams[n]
	_music.play()
	if _streams.has(n + "_air"):
		_amb.stream = _streams[n + "_air"]
		_amb.play()
	else:
		_amb.stop()


## Dulls the music, for the pause menu.
func muffle(on: bool) -> void:
	_muffled = on


## Brings in the extra layer of the music when a match is about to be decided.
func tension(on: bool) -> void:
	_tense = on


## Pulls the music back for a moment so an impact can be heard.
func duck(db := 8.0) -> void:
	_duck = maxf(_duck, db)


## Call after the music setting changed.
func refresh() -> void:
	music(_track)
