extends Node2D
class_name BookshelfVisual

## Dynamic Expanding Living Bookshelf!
## - Never lets a single book overflow outside the wooden shelf.
## - 0..18 books: 1 cozy walnut bookshelf (3 shelves x 6 slots = 18 slots).
## - 19..36 books: Automatically adds a 2nd matching walnut bookshelf right beside it (36 slots).
## - 37+ books: Upgrades both shelves with an upper 4th library tier (48 slots + clean overflow badge).
## - Tracks per-spine hover hitboxes so hovering over ANY book highlights its spine
##   and feeds the rich parchment BookHoverCard (cover thumbnail, title, format, progress)!

var _books: Array = []
var _t: float = 0.0
var _redraw_acc: float = 0.0
var _has_unread: bool = false
var _hovered_idx: int = -1
var _shelf_hovered: bool = false
var _slot_rects: Array[Rect2] = []
var _slot_books: Array[Dictionary] = []

const SPINE_COLORS := [
	Color("#d95b52"), # warm crimson
	Color("#5c94bd"), # cozy denim
	Color("#6ea872"), # forest sage
	Color("#e3ad4b"), # honey gold
	Color("#a86eb5"), # plum
	Color("#e68a5c"), # tangerine
	Color("#5ea39d"), # muted teal
	Color("#c77b8b"), # dusty rose
]

# Base 18 slots inside the main bookshelf sprite (local coords relative to Bookshelf node)
const BASE_SLOTS: Array[Vector2] = [
	# Top shelf (6)
	Vector2(-13, -31), Vector2(-8, -31), Vector2(-3, -31), Vector2(2, -31), Vector2(7, -31), Vector2(12, -31),
	# Middle shelf (6)
	Vector2(-13, -19), Vector2(-8, -19), Vector2(-3, -19), Vector2(2, -19), Vector2(7, -19), Vector2(12, -19),
	# Bottom shelf (6)
	Vector2(-13, -7), Vector2(-8, -7), Vector2(-3, -7), Vector2(2, -7), Vector2(7, -7), Vector2(12, -7),
]

const SECOND_SHELF_OFFSET := Vector2(-42, 0)
const EXTRA_TIER_Y := -43.0


func set_books(books: Array) -> void:
	_books = books
	_has_unread = false
	for b in _books:
		if typeof(b) == TYPE_DICTIONARY and str(b.get("status", "unread")) == "unread":
			_has_unread = true
			break
	_rebuild_layout()
	queue_redraw()


func has_second_shelf() -> bool:
	return _books.size() > 18


func has_grand_upgrade() -> bool:
	return _books.size() > 36


func has_unfinished_books() -> bool:
	for b in _books:
		if typeof(b) == TYPE_DICTIONARY:
			var st := str(b.get("status", "unread"))
			if st == "unread" or st == "reading":
				return true
	return false


func has_reading_books() -> bool:
	for b in _books:
		if typeof(b) == TYPE_DICTIONARY and str(b.get("status", "")) == "reading":
			return true
	return false


func get_book_count() -> int:
	return _books.size()


func _all_slots() -> Array[Vector2]:
	var slots: Array[Vector2] = []
	for pt in BASE_SLOTS:
		slots.append(pt)
	if has_second_shelf():
		for pt in BASE_SLOTS:
			slots.append(pt + SECOND_SHELF_OFFSET)
	if has_grand_upgrade():
		for x in [-13.0, -8.0, -3.0, 2.0, 7.0, 12.0]:
			slots.append(Vector2(x, EXTRA_TIER_Y))
		for x in [-13.0, -8.0, -3.0, 2.0, 7.0, 12.0]:
			slots.append(Vector2(x, EXTRA_TIER_Y) + SECOND_SHELF_OFFSET)
	return slots


func _rebuild_layout() -> void:
	_slot_rects.clear()
	_slot_books.clear()
	var slots := _all_slots()
	var count := mini(_books.size(), slots.size())
	for i in range(count):
		var b = _books[i]
		if typeof(b) != TYPE_DICTIONARY:
			continue
		var slot := slots[i]
		_slot_rects.append(Rect2(slot + Vector2(-1, -10), Vector2(6, 11)))
		_slot_books.append(b)


func update_hover(world_mouse: Vector2) -> Dictionary:
	## Checks if the mouse is over the bookshelf or any individual book spine; returns that book dict or {}.
	var local_pt := to_local(world_mouse)
	var over_shelf := is_mouse_over_shelf(world_mouse)
	var found := -1
	for i in range(_slot_rects.size()):
		if _slot_rects[i].grow(1.5).has_point(local_pt):
			found = i
			break
	if found != _hovered_idx or over_shelf != _shelf_hovered:
		_hovered_idx = found
		_shelf_hovered = over_shelf
		queue_redraw()
	if found >= 0 and found < _slot_books.size():
		var info: Dictionary = _slot_books[found].duplicate()
		info["_spine_color"] = SPINE_COLORS[found % SPINE_COLORS.size()]
		return info
	return {}


func is_mouse_over_shelf(world_mouse: Vector2) -> bool:
	var local_pt := to_local(world_mouse)
	var min_x := -62.0 if has_second_shelf() else -22.0
	var min_y := -56.0 if has_grand_upgrade() else -46.0
	return Rect2(Vector2(min_x, min_y), Vector2(22.0 - min_x, 54.0 - min_y)).has_point(local_pt)


func get_tooltip_summary() -> String:
	if _books.is_empty():
		return "Bookshelf (empty — drop PDF/DOCX/TXT/MD or manga folders into Documents/Riko AI/books)"
	var parts: Array[String] = []
	for i in range(mini(4, _books.size())):
		var b = _books[i]
		if typeof(b) != TYPE_DICTIONARY:
			continue
		var title := str(b.get("title", "Book"))
		var st := str(b.get("status", "unread"))
		var pct := int(b.get("progress_pct", 0))
		if st == "unread":
			parts.append("%s (unread)" % title)
		elif st == "reading":
			parts.append("%s (%d%%)" % [title, pct])
		else:
			parts.append("%s (done)" % title)
	var extra := " (+%d more)" % (_books.size() - 4) if _books.size() > 4 else ""
	return "Bookshelf (%d): %s%s" % [_books.size(), ", ".join(parts), extra]


func _process(delta: float) -> void:
	# Only animate/redraw when unread books are twinkling (throttled to ~10 Hz for low-end PCs!)
	if not _has_unread:
		return
	_t += delta
	_redraw_acc += delta
	if _redraw_acc >= 0.10:
		_redraw_acc = 0.0
		queue_redraw()


func _draw_extra_walnut_cabinet(origin: Vector2, tall_tier: bool) -> void:
	## Draws a pixel-matched walnut bookshelf unit beside the original (or an upper crown tier).
	var outline := Color("#2b1e1c")
	var wood_dark := Color("#543326")
	var wood_mid := Color("#784b36")
	var wood_darkest := Color("#3a231c")
	var shadow := Color(0.12, 0.07, 0.06, 0.35)

	if origin != Vector2.ZERO:
		# Shadow + full 40x52 matching second bookshelf cabinet
		draw_rect(Rect2(origin + Vector2(-17, 1), Vector2(34, 4)), shadow)
		draw_rect(Rect2(origin + Vector2(-18, -38), Vector2(36, 41)), outline)
		draw_rect(Rect2(origin + Vector2(-17, -37), Vector2(34, 39)), wood_dark)
		draw_rect(Rect2(origin + Vector2(-15, -35), Vector2(30, 35)), wood_darkest)
		# 3 shelves
		for sy in [-29.0, -17.0, -5.0]:
			draw_rect(Rect2(origin + Vector2(-15, sy), Vector2(30, 2)), wood_mid)
		# Cozy little wooden trim on top
		draw_rect(Rect2(origin + Vector2(-19, -40), Vector2(38, 3)), outline)
		draw_rect(Rect2(origin + Vector2(-18, -39), Vector2(36, 2)), wood_mid)

	if tall_tier:
		# Grand Library 4th upper shelf extension cleanly sitting on top of the cabinet!
		draw_rect(Rect2(origin + Vector2(-19, -53), Vector2(38, 15)), outline)
		draw_rect(Rect2(origin + Vector2(-18, -52), Vector2(36, 13)), wood_dark)
		draw_rect(Rect2(origin + Vector2(-15, -50), Vector2(30, 10)), wood_darkest)
		draw_rect(Rect2(origin + Vector2(-15, -41), Vector2(30, 2)), wood_mid)
		draw_rect(Rect2(origin + Vector2(-19, -54), Vector2(38, 2)), wood_mid)


func _draw() -> void:
	var second := has_second_shelf()
	var grand := has_grand_upgrade()

	# Draw dynamic bookshelf expansion units first so book spines sit cleanly inside them
	if second:
		_draw_extra_walnut_cabinet(SECOND_SHELF_OFFSET, grand)
	if grand:
		_draw_extra_walnut_cabinet(Vector2.ZERO, true)

	# Subtle warm golden rim on hover so players immediately feel the bookshelf is clickable
	if _shelf_hovered:
		var rim_x := -61.0 if second else -19.0
		var rim_y := -55.0 if grand else -41.0
		var rim_w := 19.0 - rim_x
		var rim_h := 4.0 - rim_y
		draw_rect(Rect2(Vector2(rim_x, rim_y), Vector2(rim_w, rim_h)), Color(1.0, 0.91, 0.62, 0.72), false, 1.0)

	var slots := _all_slots()
	var count := mini(_books.size(), slots.size())
	for i in range(count):
		var b = _books[i]
		if typeof(b) != TYPE_DICTIONARY:
			continue
		var slot := slots[i]
		var st := str(b.get("status", "unread"))
		var dtype := str(b.get("doc_type", "book"))
		var col: Color = SPINE_COLORS[i % SPINE_COLORS.size()]
		var outline := Color("#fff0a8") if i == _hovered_idx else Color("#2b1e1c")

		# Crisp 4x9 pixel book spine standing cleanly inside the shelf (never overflows!)
		draw_rect(Rect2(slot + Vector2(-1, -10), Vector2(6, 11)), outline)
		draw_rect(Rect2(slot + Vector2(0, -9), Vector2(4, 9)), col)

		# Manga books get a cute double-stripe spine accent so you can spot them on the shelf!
		if dtype == "manga":
			draw_rect(Rect2(slot + Vector2(0, -8), Vector2(4, 1)), Color("#fff6e0"))
			draw_rect(Rect2(slot + Vector2(0, -3), Vector2(4, 1)), Color("#fff6e0"))
		else:
			draw_rect(Rect2(slot + Vector2(0, -7), Vector2(4, 1)), Color("#f6eedc"))

		if st == "unread":
			var pulse := 0.55 + 0.45 * sin(_t * 3.5 + float(i) * 1.1)
			draw_rect(Rect2(slot + Vector2(1, -12), Vector2(2, 2)), Color(1.0, 0.92, 0.55, pulse))
		elif st == "reading":
			draw_rect(Rect2(slot + Vector2(1, 0), Vector2(2, 2)), Color("#e86a58"))
