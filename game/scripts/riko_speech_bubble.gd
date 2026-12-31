extends Control
class_name RikoSpeechBubble

## In-world floating comic speech bubble anchored cleanly above Riko's head.
## - Splits long replies into cozy RPG-style pages so text NEVER overflows or covers Riko!
## - Pre-measures each page's exact dimensions once and reveals characters via visible_characters
##   so the bubble stays rock-steady while typing out.

@onready var panel: Panel = $BubblePanel
@onready var text_label: Label = $BubblePanel/Margin/BubbleText

var _is_open: bool = false
var _is_thinking: bool = false
var _think_t: float = 0.0
var _tail_local_x: float = 40.0
var _locked_size: Vector2 = Vector2(96.0, 44.0)
var _has_anchor: bool = false
var _tween: Tween

var _pages: Array[String] = []
var _page_idx: int = 0

const BG_COLOR := Color(0.97, 0.93, 0.85, 0.97)
const BORDER_COLOR := Color(0.24, 0.16, 0.14, 1.0)
const ACCENT_COLOR := Color(0.82, 0.48, 0.34, 1.0)
const MAX_BUBBLE_WIDTH := 340.0
const MAX_PAGE_CHARS := 145


func _split_into_cozy_pages(raw: String) -> Array[String]:
	## Splits longer replies evenly into balanced 2-3 line RPG pages, breaking cleanly
	## at sentence boundaries so every page is easy to read (no walls of text or 2-word orphans).
	var cleaned := raw.strip_edges().replace("\r\n", "\n")
	if cleaned == "":
		return ["..."]
	# Collapse multi-newlines into clean single spaces for smooth page balancing
	var flat := " ".join(cleaned.split("\n", false))
	while flat.find("  ") != -1:
		flat = flat.replace("  ", " ")

	if flat.length() <= MAX_PAGE_CHARS:
		return [flat]

	# Break into natural sentences first
	var sentences: Array[String] = []
	var buf := ""
	for i in range(flat.length()):
		var ch := flat[i]
		buf += ch
		var is_end := (ch == "." or ch == "!" or ch == "?")
		var next_is_space := (i + 1 >= flat.length() or flat[i + 1] == " ")
		if is_end and next_is_space and buf.strip_edges().length() >= 8:
			sentences.append(buf.strip_edges())
			buf = ""
	if buf.strip_edges() != "":
		sentences.append(buf.strip_edges())

	# Split any overly long single sentence at word boundaries
	var units: Array[String] = []
	for s in sentences:
		if s.length() <= MAX_PAGE_CHARS:
			units.append(s)
		else:
			var w_buf := ""
			for w in s.split(" ", false):
				var cand := w if w_buf == "" else (w_buf + " " + w)
				if cand.length() <= MAX_PAGE_CHARS:
					w_buf = cand
				else:
					if w_buf != "":
						units.append(w_buf)
					w_buf = w
			if w_buf != "":
				units.append(w_buf)

	# Divide evenly across pages so Page 1 and Page 2+ have balanced ~2-3 line lengths
	var num_pages := maxi(2, int(ceil(float(flat.length()) / 128.0)))
	var target_len := int(ceil(float(flat.length()) / float(num_pages)))

	var pages: Array[String] = []
	var cur := ""
	for u in units:
		var cand := u if cur == "" else (cur + " " + u)
		if cur == "":
			cur = u
		elif cand.length() <= MAX_PAGE_CHARS and (cand.length() <= target_len + 22 or pages.size() == num_pages - 1):
			cur = cand
		else:
			pages.append(cur)
			cur = u
	if cur != "":
		pages.append(cur)

	return pages if not pages.is_empty() else [flat.substr(0, MAX_PAGE_CHARS)]


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.clip_contents = true


func show_thinking() -> void:
	_is_open = true
	_is_thinking = true
	_think_t = 0.0
	_has_anchor = false
	_pages.clear()
	_page_idx = 0
	_lock_box_for_text("•  •  •")
	text_label.text = "•  •  •"
	text_label.visible_characters = -1
	visible = true
	_animate_pop_in()


func prepare_pages(full_text: String) -> String:
	## Splits a potentially long reply into cozy RPG pages and returns page 0 text.
	_pages = _split_into_cozy_pages(full_text)
	_page_idx = 0
	return _pages[0] if not _pages.is_empty() else ""


func has_more_pages() -> bool:
	return _page_idx + 1 < _pages.size()


func advance_page() -> String:
	if not has_more_pages():
		return ""
	_page_idx += 1
	var page_txt := _pages[_page_idx]
	begin_reply(page_txt)
	return page_txt


func begin_reply(page_text: String) -> void:
	## Locks the exact final bubble dimensions ONCE before revealing letters one by one.
	_is_thinking = false
	_lock_box_for_text(page_text)
	text_label.text = page_text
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
	var first_page := prepare_pages(full_text)
	_lock_box_for_text(first_page)
	text_label.text = first_page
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
	_pages.clear()
	_page_idx = 0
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


func _split_into_cozy_pages(raw: String) -> Array[String]:
	var cleaned := raw.strip_edges().replace("\r\n", "\n")
	if cleaned == "":
		return ["..."]
	if cleaned.length() <= MAX_PAGE_CHARS and cleaned.count("\n") <= 1:
		return [cleaned]

	var out: Array[String] = []
	var paragraphs := cleaned.split("\n", false)
	var current := ""
	for p in paragraphs:
		var para := p.strip_edges()
		if para == "":
			continue
		var words := para.split(" ", false)
		for w in words:
			var candidate := w if current == "" else (current + " " + w)
			if candidate.length() <= MAX_PAGE_CHARS:
				current = candidate
			else:
				if current != "":
					out.append(current)
				current = w
		if current != "":
			out.append(current)
			current = ""

	return out if not out.is_empty() else [cleaned.substr(0, MAX_PAGE_CHARS)]


func _lock_box_for_text(sample_text: String) -> void:
	var font := text_label.get_theme_font("font")
	var fsize := text_label.get_theme_font_size("font_size")
	var single_w := font.get_string_size(sample_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x
	var target_text_w := clampf(ceilf(single_w) + 10.0, 72.0, MAX_BUBBLE_WIDTH)

	# Measure exact wrapped height directly with Font API + generous line-spacing safety buffer
	var wrapped_sz := font.get_multiline_string_size(sample_text, HORIZONTAL_ALIGNMENT_LEFT, target_text_w, fsize)
	var est_lines := maxf(1.0, ceilf(wrapped_sz.y / maxf(1.0, float(fsize))))
	var target_text_h := clampf(ceilf(wrapped_sz.y + est_lines * 3.0) + 6.0, float(fsize) + 8.0, 148.0)

	text_label.text = sample_text
	text_label.visible_characters = -1

	# MarginContainer padding (16 L/R, 10 T/B) + 3px border + extra breathing room
	_locked_size = Vector2(ceilf(target_text_w + 40.0), ceilf(target_text_h + 28.0))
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
	elif visible and has_more_pages():
		_think_t += delta
		queue_redraw()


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

	# Cute bouncing terracotta "next page" triangle at bottom-right when reply has more pages!
	if has_more_pages():
		var bob := sin(_think_t * 5.0) * 2.0
		var cx := _locked_size.x - 16.0
		var cy := _locked_size.y - 12.0 + bob
		draw_colored_polygon(
			PackedVector2Array([Vector2(cx - 5, cy - 3), Vector2(cx + 5, cy - 3), Vector2(cx, cy + 4)]),
			ACCENT_COLOR
		)
