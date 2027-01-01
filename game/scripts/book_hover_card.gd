extends PanelContainer
class_name BookHoverCard

## Cozy parchment tooltip card shown when hovering over any book spine on Riko's bookshelf!
## Displays:
## - Real cover thumbnail (fetched & cached from /books/cover/{doc_id}) or cute spine-matched mini cover
## - Book title, format & type badge (PDF, DOCX, MANGA, ILLUSTRATED, MD, TXT)
## - Reading status (Waiting to read / Reading · XX% / Finished) + progress bar
## - Visual/OCR status note for illustrated books & manga

var _cover_rect: TextureRect
var _fallback_cover: ColorRect
var _title_lbl: Label
var _meta_lbl: Label
var _status_lbl: Label
var _progress_bar: ProgressBar
var _extra_lbl: Label

var _cover_cache: Dictionary = {} # doc_id -> ImageTexture
var _cover_pending: Dictionary = {}
var _current_doc_id: int = -1
var _base_url: String = "http://127.0.0.1:8765"


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(256, 86)

	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.97, 0.93, 0.85, 0.97)
	sb.border_color = Color(0.27, 0.17, 0.15, 1.0)
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(12)
	sb.shadow_color = Color(0.08, 0.04, 0.03, 0.35)
	sb.shadow_size = 6
	sb.shadow_offset = Vector2(0, 3)
	sb.content_margin_left = 10
	sb.content_margin_right = 12
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	add_theme_stylebox_override("panel", sb)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 10)
	hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(hbox)

	# Cover thumbnail container
	var cover_box := Control.new()
	cover_box.custom_minimum_size = Vector2(46, 64)
	cover_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hbox.add_child(cover_box)

	_fallback_cover = ColorRect.new()
	_fallback_cover.size = Vector2(46, 64)
	_fallback_cover.color = Color("#d95b52")
	_fallback_cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cover_box.add_child(_fallback_cover)

	var spine_stripe := ColorRect.new()
	spine_stripe.position = Vector2(0, 0)
	spine_stripe.size = Vector2(7, 64)
	spine_stripe.color = Color(0, 0, 0, 0.22)
	spine_stripe.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fallback_cover.add_child(spine_stripe)

	var label_band := ColorRect.new()
	label_band.position = Vector2(10, 12)
	label_band.size = Vector2(30, 10)
	label_band.color = Color(0.98, 0.94, 0.85, 0.85)
	label_band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fallback_cover.add_child(label_band)

	_cover_rect = TextureRect.new()
	_cover_rect.size = Vector2(46, 64)
	_cover_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_cover_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_cover_rect.visible = false
	_cover_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cover_box.add_child(_cover_rect)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 3)
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hbox.add_child(vbox)

	_title_lbl = Label.new()
	_title_lbl.add_theme_font_size_override("font_size", 14)
	_title_lbl.add_theme_color_override("font_color", Color(0.20, 0.12, 0.10, 1.0))
	_title_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_title_lbl.custom_minimum_size = Vector2(180, 0)
	_title_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(_title_lbl)

	_meta_lbl = Label.new()
	_meta_lbl.add_theme_font_size_override("font_size", 11)
	_meta_lbl.add_theme_color_override("font_color", Color(0.47, 0.30, 0.24, 1.0))
	_meta_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(_meta_lbl)

	_status_lbl = Label.new()
	_status_lbl.add_theme_font_size_override("font_size", 11)
	_status_lbl.add_theme_color_override("font_color", Color(0.32, 0.48, 0.30, 1.0))
	_status_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(_status_lbl)

	_progress_bar = ProgressBar.new()
	_progress_bar.custom_minimum_size = Vector2(170, 7)
	_progress_bar.show_percentage = false
	_progress_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.82, 0.72, 0.58, 1.0)
	bg.set_corner_radius_all(3)
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(0.45, 0.65, 0.43, 1.0)
	fill.set_corner_radius_all(3)
	_progress_bar.add_theme_stylebox_override("background", bg)
	_progress_bar.add_theme_stylebox_override("fill", fill)
	vbox.add_child(_progress_bar)

	_extra_lbl = Label.new()
	_extra_lbl.add_theme_font_size_override("font_size", 10)
	_extra_lbl.add_theme_color_override("font_color", Color(0.50, 0.38, 0.30, 1.0))
	_extra_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_extra_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(_extra_lbl)


func set_base_url(url: String) -> void:
	_base_url = url.rstrip("/")


func show_book(book: Dictionary, screen_pos: Vector2, viewport_size: Vector2) -> void:
	var doc_id := int(book.get("id", -1))
	var title := str(book.get("title", "Book"))
	var fmt := str(book.get("file_format", "txt")).to_upper().replace("MANGA_FOLDER", "MANGA")
	var dtype := str(book.get("doc_type", "book")).capitalize()
	var pages := int(book.get("page_count", 1))
	var st := str(book.get("status", "unread"))
	var pct := int(book.get("progress_pct", 0))
	var vstat := str(book.get("visual_status", "text_only"))

	_title_lbl.text = title
	_meta_lbl.text = "%s · %s · %d %s" % [fmt, dtype, pages, "page" if pages == 1 else "pages"]

	match st:
		"finished":
			_status_lbl.text = "Finished ✓"
			_status_lbl.add_theme_color_override("font_color", Color(0.28, 0.50, 0.28, 1.0))
		"reading":
			_status_lbl.text = "Reading · %d%%" % pct
			_status_lbl.add_theme_color_override("font_color", Color(0.76, 0.38, 0.24, 1.0))
		_:
			_status_lbl.text = "Waiting to be read"
			_status_lbl.add_theme_color_override("font_color", Color(0.56, 0.42, 0.22, 1.0))
	_progress_bar.value = pct

	var extra_parts: Array[String] = []
	if vstat == "analyzed":
		extra_parts.append("Visual AI analyzed")
	elif vstat == "ocr_only":
		extra_parts.append("OCR text ready · Add vision model for art")
	elif vstat == "needs_vision_model":
		extra_parts.append("Pages saved · Add vision model to view art")
	var chars = book.get("characters", [])
	if chars is Array and chars.size() > 0:
		var preview: Array[String] = []
		for i in range(mini(3, chars.size())):
			preview.append(str(chars[i]))
		extra_parts.append("Cast: " + ", ".join(preview))
	_extra_lbl.text = " · ".join(extra_parts)
	_extra_lbl.visible = _extra_lbl.text != ""

	var spine_col = book.get("_spine_color", Color("#d95b52"))
	if spine_col is Color:
		_fallback_cover.color = spine_col

	if doc_id != _current_doc_id:
		_current_doc_id = doc_id
		if _cover_cache.has(doc_id):
			_cover_rect.texture = _cover_cache[doc_id]
			_cover_rect.visible = true
			_fallback_cover.visible = false
		else:
			_cover_rect.visible = false
			_fallback_cover.visible = true
			var cover_url := str(book.get("cover_url", ""))
			if cover_url != "" and not _cover_pending.has(doc_id):
				_fetch_cover_async(doc_id, _base_url + cover_url)

	visible = true
	reset_size()
	var card_sz := size
	var px := screen_pos.x - card_sz.x - 16.0
	if px < 14.0:
		px = screen_pos.x + 18.0
	var py := clampf(screen_pos.y - card_sz.y * 0.45, 42.0, viewport_size.y - card_sz.y - 78.0)
	position = Vector2(clampf(px, 14.0, viewport_size.x - card_sz.x - 14.0), py)


func hide_card() -> void:
	visible = false


func _fetch_cover_async(doc_id: int, url: String) -> void:
	_cover_pending[doc_id] = true
	var req := HTTPRequest.new()
	req.timeout = 4.0
	add_child(req)
	req.request_completed.connect(func(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray):
		_cover_pending.erase(doc_id)
		req.queue_free()
		if result != HTTPRequest.RESULT_SUCCESS or code != 200 or body.is_empty():
			return
		var img := Image.new()
		if img.load_png_from_buffer(body) == OK:
			var tex := ImageTexture.create_from_image(img)
			_cover_cache[doc_id] = tex
			if _current_doc_id == doc_id and visible:
				_cover_rect.texture = tex
				_cover_rect.visible = true
				_fallback_cover.visible = false
	)
	if req.request(url) != OK:
		_cover_pending.erase(doc_id)
		req.queue_free()
