extends Control
class_name MessageBubbleFX

## Launches the user's message as a cozy floating parchment bubble that arcs
## smoothly into Riko's room with trailing golden pixel sparkles and bursts
## into warm sparkles right as it reaches him!

signal bubble_arrived()

var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rng.randomize()


func launch_message_bubble(text: String, start_pos: Vector2, get_target_fn: Callable) -> void:
	# Build a compact, warm floating note bubble
	var bubble := PanelContainer.new()
	bubble.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.96, 0.87, 0.72, 0.96)
	style.border_width_left = 2
	style.border_width_top = 2
	style.border_width_right = 2
	style.border_width_bottom = 2
	style.border_color = Color(0.32, 0.20, 0.16, 1.0)
	style.corner_radius_top_left = 14
	style.corner_radius_top_right = 14
	style.corner_radius_bottom_right = 14
	style.corner_radius_bottom_left = 14
	style.content_margin_left = 14.0
	style.content_margin_right = 14.0
	style.content_margin_top = 7.0
	style.content_margin_bottom = 7.0
	bubble.add_theme_stylebox_override("panel", style)

	var lbl := Label.new()
	var preview := text if text.length() <= 42 else text.substr(0, 39) + "..."
	lbl.text = preview
	lbl.add_theme_color_override("font_color", Color(0.20, 0.13, 0.11, 1.0))
	lbl.add_theme_font_size_override("font_size", 15)
	bubble.add_child(lbl)
	add_child(bubble)

	var sz := bubble.get_combined_minimum_size()
	bubble.size = sz
	bubble.pivot_offset = sz * 0.5
	bubble.position = start_pos - sz * 0.5

	# Curved arc control point (sweeps gracefully left/right & upward into the room)
	var arc_side := _rng.randf_range(-90.0, 90.0)
	var last_sparkle := [0.0]

	var tw := create_tween()
	tw.set_trans(Tween.TRANS_CUBIC)
	tw.set_ease(Tween.EASE_IN_OUT)
	tw.tween_method(func(t: float) -> void:
		if not is_instance_valid(bubble):
			return
		var target_pos: Vector2 = get_target_fn.call()
		var mid := (start_pos + target_pos) * 0.5 + Vector2(arc_side, -95.0)
		# Quadratic Bezier arc
		var p0 := start_pos.lerp(mid, t)
		var p1 := mid.lerp(target_pos, t)
		var pos := p0.lerp(p1, t)

		bubble.position = pos - bubble.size * 0.5
		# Cute squash-pop on launch, then shrinks softly into Riko's space
		var sc := lerpf(1.05, 0.52, t * t)
		bubble.scale = Vector2(sc, sc)
		bubble.rotation = sin(t * PI * 2.0) * 0.06
		bubble.modulate.a = 1.0 if t < 0.8 else lerpf(1.0, 0.0, (t - 0.8) / 0.2)

		if t - last_sparkle[0] >= 0.09 and t < 0.92:
			last_sparkle[0] = t
			_spawn_sparkle(pos + Vector2(_rng.randf_range(-10, 10), _rng.randf_range(-6, 6)), 0.35)
	, 0.0, 1.0, 0.44)

	tw.tween_callback(func() -> void:
		var end_pos: Vector2 = get_target_fn.call()
		_spawn_burst(end_pos)
		if is_instance_valid(bubble):
			bubble.queue_free()
		bubble_arrived.emit()
	)


func _spawn_sparkle(pos: Vector2, dur: float = 0.45) -> void:
	var dot := ColorRect.new()
	dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sz := _rng.randf_range(4.0, 7.0)
	dot.size = Vector2(sz, sz)
	dot.color = Color(1.0, 0.88, 0.52, 0.95) if _rng.randf() > 0.35 else Color(0.98, 0.95, 0.86, 0.95)
	dot.position = pos - dot.size * 0.5
	add_child(dot)

	var drift := Vector2(_rng.randf_range(-18, 18), _rng.randf_range(-24, -6))
	var tw := create_tween().set_parallel(true).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	tw.tween_property(dot, "position", dot.position + drift, dur)
	tw.tween_property(dot, "modulate:a", 0.0, dur)
	tw.chain().tween_callback(dot.queue_free)


func _spawn_burst(center: Vector2) -> void:
	for i in range(9):
		var angle := (TAU / 9.0) * i + _rng.randf_range(-0.2, 0.2)
		var dist := _rng.randf_range(16.0, 34.0)
		var dot := ColorRect.new()
		dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var sz := _rng.randf_range(5.0, 8.0)
		dot.size = Vector2(sz, sz)
		dot.color = Color(1.0, 0.86, 0.48, 1.0) if i % 2 == 0 else Color(0.98, 0.72, 0.56, 1.0)
		dot.position = center - dot.size * 0.5
		add_child(dot)

		var target := dot.position + Vector2(cos(angle), sin(angle)) * dist
		var tw := create_tween().set_parallel(true).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
		tw.tween_property(dot, "position", target, 0.36)
		tw.tween_property(dot, "modulate:a", 0.0, 0.36)
		tw.chain().tween_callback(dot.queue_free)
