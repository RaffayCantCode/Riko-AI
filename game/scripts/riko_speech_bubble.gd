extends Control
class_name RikoSpeechBubble

## In-world floating comic speech bubble anchored cleanly above Riko's head.
## Pre-measures the final reply size once and reveals characters via visible_characters
## so the bubble NEVER shakes, jumps, or re-wraps mid-sentence!

@onready var panel: Panel = $BubblePanel
@onready var text_label: Label = $BubblePanel/Margin/BubbleText

var _is_open: bool = false
var _is_thinking: bool = false
var _think_t: float = 0.0
var _tail_local_x: float = 40.0
var _locked_size: Vector2 = Vector2(96.0, 44.0)
var _has_anchor: bool = false
var _tween: Tween

const BG_COLOR := Color(0.97, 0.93, 0.85, 0.97)
const BORDER_COLOR := Color(0.24, 0.16, 0.14, 1.0)


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE


func show_thinking() -> void:
	_is_open = true
	_is_thinking = true
	_think_t = 0.0
	_has_anchor = false
	_lock_box_for_text("•  •  •")
	text_label.text = "•  •  •"
	text_label.visible_characters = -1
	visible = true
	_animate_pop_in()


func begin_reply(full_text: String) -> void:
	## Locks the exact final bubble dimensions ONCE before revealing letters one by one.
	_is_thinking = false
	_lock_box_for_text(full_text)
	text_label.text = full_text
	text_label.visible_characters = 0
	if not _is_open:
		_is_open = true
		_has_anchor = false
		visible = true
		_animate_pop_in()
	else:
		pulse_reply_start()


func set_revealed_chars(count: int) -> void:
	text_label.visible_characters = count


func show_full_text_immediately(full_text: String) -> void:
	_is_thinking = false
	_lock_box_for_text(full_text)
	text_label.text = full_text
	text_label.visible_characters = -1
	if not _is_open:
		_is_open = true
		_has_anchor = false
		visible = true
		scale = Vector2.ONE
		modulate.a = 1.0


func pulse_reply_start() -> void:
	if _tween and _tween.is_valid():
		_tween.kill()
	_tween = create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	scale = Vector2(0.95, 0.95)
	_tween.tween_property(self, "scale", Vector2.ONE, 0.16)


func hide_bubble() -> void:
	if not _is_open:
		return
	_is_open = false
	_is_thinking = false
	if _tween and _tween.is_valid():
		_tween.kill()
	_tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	_tween.tween_property(self, "scale", Vector2(0.75, 0.75), 0.18)
	_tween.tween_property(self, "modulate:a", 0.0, 0.18)
	_tween.chain().tween_callback(func():
		visible = false
		modulate.a = 1.0
		scale = Vector2.ONE
	)


func _lock_box_for_text(sample_text: String) -> void:
	var font := text_label.get_theme_font("font")
	var fsize := text_label.get_theme_font_size("font_size")
	var single_w := font.get_string_size(sample_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x
	var max_width := 315.0 if sample_text.length() < 280 else 540.0
	var target_text_w := clampf(ceilf(single_w) + 8.0, 68.0, max_width)

	# Measure exact wrapped height directly with Font API (accurate on the exact same frame!)
	var wrapped_sz := font.get_multiline_string_size(sample_text, HORIZONTAL_ALIGNMENT_LEFT, target_text_w, fsize)
	var target_text_h := maxf(ceilf(wrapped_sz.y) + 4.0, float(fsize) + 6.0)

	text_label.custom_minimum_size = Vector2(target_text_w, target_text_h)
	text_label.text = sample_text
	text_label.visible_characters = -1

	# MarginContainer padding (16 L/R, 10 T/B) + 3px border on each side
	_locked_size = Vector2(ceilf(target_text_w + 38.0), ceilf(target_text_h + 24.0))
	text_label.custom_minimum_size = Vector2.ZERO
	panel.custom_minimum_size = _locked_size
	panel.size = _locked_size


func _animate_pop_in() -> void:
	if _tween and _tween.is_valid():
		_tween.kill()
	modulate.a = 0.0
	scale = Vector2(0.5, 0.5)
	_tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_tween.tween_property(self, "scale", Vector2.ONE, 0.22)
	_tween.tween_property(self, "modulate:a", 1.0, 0.15)


func update_anchor(riko_screen_pos: Vector2, viewport_size: Vector2, delta: float = 0.016) -> void:
	if not visible:
		return
	var panel_sz := _locked_size
	var desired_x := roundf(riko_screen_pos.x - panel_sz.x * 0.5)
	var clamped_x := clampf(desired_x, 24.0, viewport_size.x - panel_sz.x - 24.0)
	var desired_y := roundf(riko_screen_pos.y - panel_sz.y - 36.0)
	var clamped_y := clampf(desired_y, 38.0, viewport_size.y - panel_sz.y - 96.0)
	var target_pos := Vector2(clamped_x, clamped_y)

	if not _has_anchor:
		position = target_pos
		_has_anchor = true
	else:
		# Smooth gentle tracking (only moves if >1.5px away so micro-bobbing never shakes the text)
		if position.distance_to(target_pos) > 1.5:
			position = position.lerp(target_pos, clampf(delta * 10.0, 0.0, 1.0))

	pivot_offset = Vector2(panel_sz.x * 0.5, panel_sz.y)
	_tail_local_x = clampf(riko_screen_pos.x - position.x, 22.0, panel_sz.x - 22.0)
	queue_redraw()


func _process(delta: float) -> void:
	if _is_thinking and visible:
		_think_t += delta
		var step := int(floor(_think_t * 3.8)) % 4
		match step:
			0: text_label.text = "•"
			1: text_label.text = "•  •"
			2: text_label.text = "•  •  •"
			_: text_label.text = "  •  •"


func _draw() -> void:
	if not visible:
		return
	var bottom_y := _locked_size.y - 2.0
	var tx := _tail_local_x
	var tip := Vector2(tx, bottom_y + 13.0)
	var left_pt := Vector2(tx - 9.0, bottom_y - 1.0)
	var right_pt := Vector2(tx + 9.0, bottom_y - 1.0)

	draw_colored_polygon(
		PackedVector2Array([left_pt + Vector2(-2.0, 0.0), right_pt + Vector2(2.0, 0.0), tip + Vector2(0.0, 2.5)]),
		BORDER_COLOR
	)
	draw_colored_polygon(
		PackedVector2Array([left_pt, right_pt, tip]),
		BG_COLOR
	)
