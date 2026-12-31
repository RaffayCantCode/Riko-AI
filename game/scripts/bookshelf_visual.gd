extends Node2D
class_name BookshelfVisual

## Renders user-added books (from the `books/` folder or drag-and-drop)
## directly onto Riko's pixel-art wooden bookshelf!
## - Unread books show a gentle golden twinkle on top of their spine.
## - In-progress books show a tiny coral bookmark ribbon.
## - Finished books sit cleanly settled on the shelf.

var _books: Array = []
var _t: float = 0.0

const SPINE_COLORS := [
	Color("#d95b52"), # warm crimson
	Color("#5c94bd"), # cozy denim
	Color("#6ea872"), # forest sage
	Color("#e3ad4b"), # honey gold
	Color("#a86eb5"), # plum
	Color("#e68a5c"), # tangerine
]

# Local pixel coordinates relative to Bookshelf node (matches bookshelf.png shelves!)
const SHELF_SLOTS: Array[Vector2] = [
	# Top shelf (6 slots)
	Vector2(-13, -31), Vector2(-8, -31), Vector2(-3, -31), Vector2(2, -31), Vector2(7, -31), Vector2(12, -31),
	# Middle shelf (6 slots)
	Vector2(-13, -19), Vector2(-8, -19), Vector2(-3, -19), Vector2(2, -19), Vector2(7, -19), Vector2(12, -19),
	# Bottom shelf (6 slots)
	Vector2(-13, -7), Vector2(-8, -7), Vector2(-3, -7), Vector2(2, -7), Vector2(7, -7), Vector2(12, -7),
]


func set_books(books: Array) -> void:
	_books = books
	queue_redraw()


func has_unfinished_books() -> bool:
	for b in _books:
		if typeof(b) == TYPE_DICTIONARY:
			var st := str(b.get("status", "unread"))
			if st == "unread" or st == "reading":
				return true
	return false


func get_tooltip_summary() -> String:
	if _books.is_empty():
		return "Bookshelf (empty — drop PDFs into Documents/Riko AI/books)"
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
	return "Bookshelf: " + ", ".join(parts)


func _process(delta: float) -> void:
	if _books.is_empty():
		return
	_t += delta
	queue_redraw()


func _draw() -> void:
	var count := mini(_books.size(), SHELF_SLOTS.size())
	for i in range(count):
		var b = _books[i]
		if typeof(b) != TYPE_DICTIONARY:
			continue
		var slot := SHELF_SLOTS[i]
		var st := str(b.get("status", "unread"))
		var col: Color = SPINE_COLORS[i % SPINE_COLORS.size()]
		var outline := Color("#2b1e1c")

		# Crisp 4x9 pixel book spine standing out cleanly on the shelf
		draw_rect(Rect2(slot + Vector2(-1, -10), Vector2(6, 11)), outline)
		draw_rect(Rect2(slot + Vector2(0, -9), Vector2(4, 9)), col)
		draw_rect(Rect2(slot + Vector2(0, -7), Vector2(4, 1)), Color("#f6eedc"))

		if st == "unread":
			# Subtle warm golden twinkle pixel so new unread books catch the eye!
			var pulse := 0.55 + 0.45 * sin(_t * 3.5 + float(i) * 1.1)
			draw_rect(Rect2(slot + Vector2(1, -12), Vector2(2, 2)), Color(1.0, 0.92, 0.55, pulse))
		elif st == "reading":
			# Tiny dangling coral bookmark ribbon showing Riko is partway through it
			draw_rect(Rect2(slot + Vector2(1, 0), Vector2(2, 2)), Color("#e86a58"))
