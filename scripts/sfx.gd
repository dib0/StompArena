extends Node
## Sound effects and music, all synthesised by tools/make_audio.py.
## Effects are raw stereo PCM, music is Ogg Vorbis; both are loaded as plain
## bytes so Godot's importer is not involved.

const RATE := 44100
const EFFECTS := ["jump", "stomp", "out", "pickup", "bump", "throw", "gem", "bounce", "crack", "spawn",
	"blip", "win", "count", "go", "streak", "land"]
const TRACKS := ["moss", "frost", "ember", "cloud", "ruin", "neon", "menu"]

var _streams := {}
var _voices: Array = []
var _next := 0
var _music: AudioStreamPlayer
var _track := ""
var _bus := 0
var _muffle: AudioEffectLowPassFilter
var _muffled := false
var _tense := false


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
		var bytes := FileAccess.get_file_as_bytes("res://assets/audio/%s.mus" % n)
		if bytes.is_empty():
			continue
		var o := AudioStreamOggVorbis.load_from_buffer(bytes)
		if o != null:
			o.loop = true
			_streams[n] = o

	# music has its own bus so it can be muffled while the game is paused
	_bus = AudioServer.bus_count
	AudioServer.add_bus(_bus)
	AudioServer.set_bus_name(_bus, "Music")
	AudioServer.set_bus_send(_bus, "Master")
	_muffle = AudioEffectLowPassFilter.new()
	_muffle.cutoff_hz = 20000.0
	AudioServer.add_bus_effect(_bus, _muffle)

	# effects are placed left to right like the things that make them
	for i in 12:
		var p := AudioStreamPlayer2D.new()
		p.max_distance = 100000.0
		p.attenuation = 0.00001
		p.panning_strength = 1.6
		add_child(p)
		_voices.append(p)
	_music = AudioStreamPlayer.new()
	_music.bus = "Music"
	_music.volume_db = -7.0
	add_child(_music)


func _process(dt: float) -> void:
	var want := 600.0 if _muffled else 20000.0
	_muffle.cutoff_hz = lerpf(_muffle.cutoff_hz, want, minf(1.0, dt * 8.0))
	_music.pitch_scale = lerpf(_music.pitch_scale, 1.07 if _tense else 1.0, minf(1.0, dt * 2.0))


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


func music(n: String) -> void:
	_track = n
	_tense = false
	_muffled = false
	if not Cfg.music_on or not _streams.has(n):
		_music.stop()
		return
	if _music.stream == _streams[n] and _music.playing:
		return
	_music.stream = _streams[n]
	_music.play()


## Dulls the music, for the pause menu.
func muffle(on: bool) -> void:
	_muffled = on


## Speeds the music up a touch when a match is about to be decided.
func tension(on: bool) -> void:
	_tense = on


## Call after the music setting changed.
func refresh() -> void:
	music(_track)
