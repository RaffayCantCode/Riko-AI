extends Node
class_name ChirpSynth

## Procedural retro 8-bit dialogue voice synthesizer (Undertale / Stardew Valley vibe).
## Plays short square/triangle electronic chirps whose pitch & tone shift with Riko's mood.

var _player: AudioStreamPlayer
var _playback: AudioStreamGeneratorPlayback
var _sample_rate: float = 22050.0
var _phase: float = 0.0

# Active chirp envelope state
var _remaining_samples: int = 0
var _total_samples: int = 1
var _freq_start: float = 440.0
var _freq_end: float = 460.0
var _volume: float = 0.14
var _use_triangle: bool = false


func _ready() -> void:
	_player = AudioStreamPlayer.new()
	var stream := AudioStreamGenerator.new()
	stream.mix_rate = _sample_rate
	stream.buffer_length = 0.08
	_player.stream = stream
	_player.volume_db = -6.0
	add_child(_player)
	_player.play()
	_playback = _player.get_stream_playback() as AudioStreamGeneratorPlayback


func play_letter_chirp(ch: String, emotion: String = "talk") -> void:
	if ch.strip_edges() == "":
		return
	if ch in [".", ",", "!", "?", ";", ":", "-", "'"]:
		return

	# Base recognizable "Riko voice" pitch + slight per-character variation
	var char_offset := float(ch.unicode_at(0) % 7 - 3) * 14.0
	var base_freq := 490.0
	var pitch_slide := 18.0
	var dur_sec := 0.038
	_use_triangle = false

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
			_use_triangle = true
		"think":
			base_freq = 415.0
			pitch_slide = -10.0
			dur_sec = 0.042
			_use_triangle = true
		_:
			base_freq = 490.0
			pitch_slide = 16.0
			dur_sec = 0.036

	_freq_start = base_freq + char_offset + randf_range(-10.0, 10.0)
	_freq_end = _freq_start + pitch_slide
	_total_samples = maxi(1, int(dur_sec * _sample_rate))
	_remaining_samples = _total_samples


func play_notice_chirp() -> void:
	# Cute upward "oh!" blip when Riko catches your message
	_use_triangle = false
	_freq_start = 480.0
	_freq_end = 740.0
	_total_samples = int(0.075 * _sample_rate)
	_remaining_samples = _total_samples


func play_send_whoosh() -> void:
	# Soft ascending retro sparkle chirp when a message bubble launches into the room
	_use_triangle = true
	_freq_start = 340.0
	_freq_end = 620.0
	_total_samples = int(0.095 * _sample_rate)
	_remaining_samples = _total_samples


func _process(_delta: float) -> void:
	if _playback == null:
		return
	var frames_available := _playback.get_frames_available()
	if frames_available <= 0:
		return

	for i in range(frames_available):
		var sample := 0.0
		if _remaining_samples > 0:
			var progress := 1.0 - (float(_remaining_samples) / float(_total_samples))
			var freq := lerpf(_freq_start, _freq_end, progress)
			_phase = fmod(_phase + freq / _sample_rate, 1.0)

			var wave := 0.0
			if _use_triangle:
				wave = 4.0 * absf(_phase - 0.5) - 1.0
			else:
				# Soft 8-bit pulse wave (25% duty cycle sounds super cute & retro!)
				wave = 1.0 if _phase < 0.28 else -1.0

			# Smooth attack/decay envelope to prevent clicks
			var env := 1.0
			if progress < 0.12:
				env = progress / 0.12
			else:
				env = maxf(0.0, 1.0 - (progress - 0.12) / 0.88)

			sample = wave * env * _volume
			_remaining_samples -= 1

		_playback.push_frame(Vector2(sample, sample))
