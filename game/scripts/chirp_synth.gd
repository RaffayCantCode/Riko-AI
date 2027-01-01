extends Node
class_name ChirpSynth

## Procedural retro 8-bit dialogue & world SFX synthesizer (Undertale / Stardew Valley vibe).
## Supports letter chirps, doorbell chimes, unboxing sparkles, and playful pickup/throw/dizzy SFX!

var _player: AudioStreamPlayer
var _playback: AudioStreamGeneratorPlayback
var _sample_rate: float = 22050.0
var _phase: float = 0.0

# Active chirp envelope state + lightweight note sequence queue
var _remaining_samples: int = 0
var _total_samples: int = 1
var _freq_start: float = 440.0
var _freq_end: float = 460.0
var _volume: float = 0.14
var _use_triangle: bool = false
var _note_queue: Array[Dictionary] = []


func _ready() -> void:
	_player = AudioStreamPlayer.new()
	_player.bus = "Voice"
	var stream := AudioStreamGenerator.new()
	stream.mix_rate = _sample_rate
	stream.buffer_length = 0.08
	_player.stream = stream
	_player.volume_db = -6.0
	add_child(_player)
	_player.play()
	_playback = _player.get_stream_playback() as AudioStreamGeneratorPlayback


func _play_tone(f0: float, f1: float, dur: float, triangle: bool = false, vol: float = 0.14) -> void:
	_note_queue.clear()
	_freq_start = f0
	_freq_end = f1
	_use_triangle = triangle
	_volume = vol
	_total_samples = maxi(1, int(dur * _sample_rate))
	_remaining_samples = _total_samples


func _play_sequence(notes: Array[Dictionary]) -> void:
	_note_queue.clear()
	if notes.is_empty():
		return
	var first: Dictionary = notes[0]
	_freq_start = float(first.get("f0", 440.0))
	_freq_end = float(first.get("f1", _freq_start))
	_use_triangle = bool(first.get("tri", false))
	_volume = float(first.get("vol", 0.14))
	_total_samples = maxi(1, int(float(first.get("dur", 0.08)) * _sample_rate))
	_remaining_samples = _total_samples
	for i in range(1, notes.size()):
		_note_queue.append(notes[i])


func play_letter_chirp(ch: String, emotion: String = "talk") -> void:
	if ch.strip_edges() == "":
		return
	if ch in [".", ",", "!", "?", ";", ":", "-", "'"]:
		return

	var char_offset := float(ch.unicode_at(0) % 7 - 3) * 14.0
	var base_freq := 490.0
	var pitch_slide := 18.0
	var dur_sec := 0.038
	var tri := false

	match emotion:
		"happy":
			base_freq = 585.0
			pitch_slide = 45.0
			dur_sec = 0.036
		"curious":
			base_freq = 520.0
			pitch_slide = 70.0
			dur_sec = 0.040
		"sleepy":
			base_freq = 345.0
			pitch_slide = -28.0
			dur_sec = 0.052
			tri = true
		"think":
			base_freq = 415.0
			pitch_slide = -10.0
			dur_sec = 0.042
			tri = true
		"sad":
			base_freq = 365.0
			pitch_slide = -36.0
			dur_sec = 0.050
			tri = true
		"grumpy":
			base_freq = 330.0
			pitch_slide = -22.0
			dur_sec = 0.034
			tri = false
		_:
			base_freq = 490.0
			pitch_slide = 16.0
			dur_sec = 0.036

	var f0 := base_freq + char_offset + randf_range(-10.0, 10.0)
	_play_tone(f0, f0 + pitch_slide, dur_sec, tri, 0.14)


func play_notice_chirp() -> void:
	_play_tone(480.0, 740.0, 0.075, false, 0.15)


func play_send_whoosh() -> void:
	_play_tone(340.0, 620.0, 0.095, true, 0.14)


func play_doorbell() -> void:
	## Classic cozy two-tone retro Ding-Dong! (E5 -> C5)
	_play_sequence([
		{"f0": 659.25, "f1": 659.25, "dur": 0.19, "tri": true, "vol": 0.19},
		{"f0": 523.25, "f1": 518.0, "dur": 0.30, "tri": true, "vol": 0.18},
	])


func play_package_open() -> void:
	## Cheerful 3-note unboxing sparkle!
	_play_sequence([
		{"f0": 523.25, "f1": 540.0, "dur": 0.075, "tri": false, "vol": 0.14},
		{"f0": 659.25, "f1": 680.0, "dur": 0.075, "tri": false, "vol": 0.15},
		{"f0": 783.99, "f1": 840.0, "dur": 0.13, "tri": false, "vol": 0.15},
	])


func play_pickup_squeak() -> void:
	## Cute surprised squeak when picked up!
	_play_sequence([
		{"f0": 480.0, "f1": 860.0, "dur": 0.085, "tri": false, "vol": 0.16},
		{"f0": 780.0, "f1": 940.0, "dur": 0.065, "tri": false, "vol": 0.14},
	])


func play_throw_whoosh() -> void:
	## Playful cartoon toss sweep!
	_play_sequence([
		{"f0": 740.0, "f1": 460.0, "dur": 0.09, "tri": true, "vol": 0.16},
		{"f0": 460.0, "f1": 240.0, "dur": 0.11, "tri": true, "vol": 0.14},
	])


func play_soft_land() -> void:
	## Soft cartoon boing/thump on landing!
	_play_sequence([
		{"f0": 210.0, "f1": 310.0, "dur": 0.06, "tri": true, "vol": 0.17},
		{"f0": 310.0, "f1": 175.0, "dur": 0.085, "tri": true, "vol": 0.15},
	])


func play_dizzy_wobble() -> void:
	## Comical wobbling retro dizzy warble!
	_play_sequence([
		{"f0": 420.0, "f1": 520.0, "dur": 0.075, "tri": true, "vol": 0.13},
		{"f0": 520.0, "f1": 370.0, "dur": 0.075, "tri": true, "vol": 0.13},
		{"f0": 370.0, "f1": 480.0, "dur": 0.085, "tri": true, "vol": 0.12},
	])


func _process(_delta: float) -> void:
	if _playback == null:
		return
	var frames_available := _playback.get_frames_available()
	if frames_available <= 0:
		return

	for i in range(frames_available):
		var sample := 0.0
		if _remaining_samples <= 0 and not _note_queue.is_empty():
			var nxt: Dictionary = _note_queue.pop_front()
			_freq_start = float(nxt.get("f0", 440.0))
			_freq_end = float(nxt.get("f1", _freq_start))
			_use_triangle = bool(nxt.get("tri", false))
			_volume = float(nxt.get("vol", 0.14))
			_total_samples = maxi(1, int(float(nxt.get("dur", 0.08)) * _sample_rate))
			_remaining_samples = _total_samples

		if _remaining_samples > 0:
			var progress := 1.0 - (float(_remaining_samples) / float(_total_samples))
			var freq := lerpf(_freq_start, _freq_end, progress)
			_phase = fmod(_phase + freq / _sample_rate, 1.0)

			var wave := 0.0
			if _use_triangle:
				wave = 4.0 * absf(_phase - 0.5) - 1.0
			else:
				wave = 1.0 if _phase < 0.28 else -1.0

			var env := 1.0
			if progress < 0.12:
				env = progress / 0.12
			else:
				env = maxf(0.0, 1.0 - (progress - 0.12) / 0.88)

			sample = wave * env * _volume
			_remaining_samples -= 1

		_playback.push_frame(Vector2(sample, sample))
