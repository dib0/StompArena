extends Node
## Sound effects and music. The audio is raw PCM made by tools/make_audio.py.

const RATE := 22050
const NAMES := ["jump", "stomp", "out", "pickup", "bump", "throw", "gem", "bounce", "crack", "spawn",
	"blip", "win", "battle", "menu"]
const LOOPS := ["battle", "menu"]

var _streams := {}
var _voices: Array = []
var _next := 0
var _music: AudioStreamPlayer
var _track := ""


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for n in NAMES:
		var bytes := FileAccess.get_file_as_bytes("res://assets/audio/%s.pcm" % n)
		if bytes.is_empty():
			continue
		var s := AudioStreamWAV.new()
		s.format = AudioStreamWAV.FORMAT_16_BITS
		s.mix_rate = RATE
		s.stereo = false
		s.data = bytes
		if n in LOOPS:
			s.loop_mode = AudioStreamWAV.LOOP_FORWARD
			s.loop_begin = 0
			s.loop_end = bytes.size() / 2
		_streams[n] = s
	for i in 8:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_voices.append(p)
	_music = AudioStreamPlayer.new()
	_music.volume_db = -9.0
	add_child(_music)


func play(n: String, pitch := 1.0) -> void:
	if not Cfg.sfx_on or not _streams.has(n):
		return
	var p: AudioStreamPlayer = _voices[_next]
	_next = (_next + 1) % _voices.size()
	p.stream = _streams[n]
	p.pitch_scale = pitch
	p.volume_db = -4.0
	p.play()


func music(n: String) -> void:
	_track = n
	if not Cfg.music_on or not _streams.has(n):
		_music.stop()
		return
	if _music.stream == _streams[n] and _music.playing:
		return
	_music.stream = _streams[n]
	_music.play()


## Call after the music setting changed.
func refresh() -> void:
	music(_track)
