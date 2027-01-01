extends Node2D

# A 320 x 180 painted pixel-art stage behind the launcher menu that gradually evolves:
#   scene_mode 0: Moving In / Cottage front (first launch & first-time setup)
#   scene_mode 1: Cozy Top-Down World Overview of Riko's cottage, garden & curling chimney smoke
#   scene_mode 2: Cozy Live Peek Inside Riko's actual bedroom (reuses existing room sprites!)
var rng = RandomNumberGenerator.new()
var seconds = 0.0
var moving_in = false
var scene_mode := 0 # 0 = cottage front / moving in, 1 = world overview, 2 = inside house
var motion = true
var effects = true
var actor: RikoController
var weather = Node2D.new()
var action_at = 3.0
var step = 0.0
var parcel = Node2D.new()
var interior_root = Node2D.new()
var _lamp_glow_a: Sprite2D
var _lamp_glow_b: Sprite2D
var _fx_redraw_acc: float = 0.0


func _ready() -> void:
	scale = Vector2(4, 4)
	rng.seed = 337
	_build_interior_preview()
	add_child(interior_root)
	interior_root.visible = false

	actor = preload("res://scenes/riko/riko.tscn").instantiate()
	actor.collision_layer = 0
	actor.collision_mask = 0
	actor.scale = Vector2(1.25, 1.25)
	actor.position = Vector2(231, 148)
	add_child(actor)
	add_child(weather)
	weather.draw.connect(_air)
	add_child(parcel)
	parcel.draw.connect(_crate)
	_apply_mode_layout()


func set_scene_mode(mode: int) -> void:
	var clamped := clampi(mode, 0, 2)
	if scene_mode == clamped and interior_root.visible == (clamped == 2 and not moving_in):
		return
	scene_mode = clamped
	_apply_mode_layout()
	queue_redraw()


func _effective_mode() -> int:
	if moving_in:
		return 0
	return scene_mode


func _apply_mode_layout() -> void:
	var m := _effective_mode()
	interior_root.visible = (m == 2)
	if not is_instance_valid(actor):
		return
	match m:
		0:
			actor.scale = Vector2(1.25, 1.25)
			actor.position = Vector2(229, 147)
		1:
			actor.scale = Vector2(0.72, 0.72)
			actor.position = Vector2(235, 128)
		2:
			actor.scale = Vector2(1.05, 1.05)
			actor.position = Vector2(236, 122)


func _build_interior_preview() -> void:
	# Reuses the existing cozy room artwork for Stage 2 (Inside His House)
	var offset := Vector2(24, -18)
	var backdrop := Sprite2D.new()
	backdrop.texture = preload("res://assets/sprites/room_backdrop.png")
	backdrop.position = Vector2(214, 114) + offset
	interior_root.add_child(backdrop)

	var rug := Sprite2D.new()
	rug.texture = preload("res://assets/sprites/rug.png")
	rug.position = Vector2(210, 144) + offset
	interior_root.add_child(rug)

	var sprites := [
		["res://assets/sprites/bed.png", Vector2(108, 90)],
		["res://assets/sprites/lamp.png", Vector2(148, 74)],
		["res://assets/sprites/plant.png", Vector2(176, 78)],
		["res://assets/sprites/desk.png", Vector2(216, 84)],
		["res://assets/sprites/chair.png", Vector2(216, 100)],
		["res://assets/sprites/bookshelf.png", Vector2(312, 70)],
		["res://assets/sprites/lamp.png", Vector2(284, 150)],
		["res://assets/sprites/armchair.png", Vector2(316, 160)],
	]
	for item in sprites:
		var s := Sprite2D.new()
		s.texture = load(item[0])
		s.position = item[1] + offset
		interior_root.add_child(s)

	var mat := CanvasItemMaterial.new()
	mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	_lamp_glow_a = Sprite2D.new()
	_lamp_glow_a.texture = preload("res://assets/sprites/warm_glow.png")
	_lamp_glow_a.material = mat
	_lamp_glow_a.modulate = Color(1.0, 0.9, 0.68, 0.42)
	_lamp_glow_a.position = Vector2(148, 72) + offset
	interior_root.add_child(_lamp_glow_a)

	_lamp_glow_b = Sprite2D.new()
	_lamp_glow_b.texture = preload("res://assets/sprites/warm_glow.png")
	_lamp_glow_b.material = mat
	_lamp_glow_b.modulate = Color(1.0, 0.9, 0.68, 0.46)
	_lamp_glow_b.position = Vector2(284, 148) + offset
	interior_root.add_child(_lamp_glow_b)


func _process(delta: float) -> void:
	if not is_visible_in_tree() or not motion:
		return
	seconds += delta
	var m := _effective_mode()
	if interior_root.visible != (m == 2):
		_apply_mode_layout()
		queue_redraw()

	if moving_in:
		step = fmod(step + delta, 7.5)
		actor.scale = Vector2(1.25, 1.25)
		actor.position = Vector2(roundf(293 - 49 * smoothstep(0, 5, step)), 160 - roundf(19 * smoothstep(0, 5, step)))
		if step < 5.0:
			actor.set_pose_only(Riko3DAnimator.AnimState.CARRY_WALK)
		else:
			actor.set_pose_only(Riko3DAnimator.AnimState.HAPPY)
	elif m == 0:
		step = 0
		actor.position = Vector2(229, 147)
		if seconds > action_at:
			action_at = seconds + randf_range(3, 6)
			actor.set_pose_only([
				Riko3DAnimator.AnimState.IDLE,
				Riko3DAnimator.AnimState.WAVE,
				Riko3DAnimator.AnimState.HUM,
				Riko3DAnimator.AnimState.LOOK_AROUND,
				Riko3DAnimator.AnimState.DAYDREAM,
				Riko3DAnimator.AnimState.STRETCH,
				Riko3DAnimator.AnimState.CHUCKLE,
				Riko3DAnimator.AnimState.SHY_FIDGET,
			].pick_random())
	elif m == 1:
		# Cozy stroll along the cottage garden path in top-down overview
		var walk_t := fmod(seconds * 0.22, 2.0)
		var ping := walk_t if walk_t <= 1.0 else (2.0 - walk_t)
		var eased := smoothstep(0.0, 1.0, ping)
		actor.position = Vector2(roundf(lerpf(224.0, 248.0, eased)), roundf(lerpf(134.0, 122.0, eased)))
		if ping > 0.08 and ping < 0.92:
			actor.set_pose_only(Riko3DAnimator.AnimState.WALK)
			actor.animator_3d.set_facing_vector_2d(Vector2(1.0, -0.5) if walk_t <= 1.0 else Vector2(-1.0, 0.5))
		else:
			actor.set_pose_only(Riko3DAnimator.AnimState.CURIOUS if ping >= 0.92 else Riko3DAnimator.AnimState.IDLE)
			actor.animator_3d.set_facing_vector_2d(Vector2.DOWN)
	else:
		# Stage 2: Inside Riko's cozy room
		actor.position = Vector2(234, 122)
		if seconds > action_at:
			action_at = seconds + randf_range(3.5, 6.5)
			actor.set_pose_only([
				Riko3DAnimator.AnimState.IDLE,
				Riko3DAnimator.AnimState.READ,
				Riko3DAnimator.AnimState.HUM,
				Riko3DAnimator.AnimState.DAYDREAM,
				Riko3DAnimator.AnimState.LOOK_AROUND,
				Riko3DAnimator.AnimState.STRETCH,
				Riko3DAnimator.AnimState.CHUCKLE,
			].pick_random())
		if is_instance_valid(_lamp_glow_a):
			var glow := 0.36 + 0.07 * sin(seconds * 2.4)
			_lamp_glow_a.modulate.a = glow
			_lamp_glow_b.modulate.a = glow + 0.05

	parcel.visible = moving_in and step > 0.05
	parcel.position = actor.position + Vector2(-7, -10 + roundf(sin(seconds * 8))) if step < 5.0 else Vector2(251, 134)
	# Throttle ambient particle/weather redraws to ~15 FPS to keep CPU/GPU usage tiny on low-end PCs
	_fx_redraw_acc += delta
	if _fx_redraw_acc >= 0.066:
		_fx_redraw_acc = 0.0
		if parcel.visible:
			parcel.queue_redraw()
		weather.queue_redraw()


func _crate() -> void:
	for block in [[0, 0, 14, 10, "552e32"], [1, 1, 12, 8, "da8650"], [1, 2, 12, 2, "ffcb77"], [6, 1, 2, 8, "ffe1a0"]]:
		parcel.draw_rect(Rect2(block[0], block[1], block[2], block[3]), Color(block[4]))


func _air() -> void:
	var m := _effective_mode()
	if m == 2:
		# Warm floating dust motes inside his cozy house
		if not effects:
			return
		for i in 18:
			var dx := int(fmod(120 + i * 37 + sin(seconds * 0.7 + i) * 14, 315))
			var dy := int(fmod(22 + i * 29 + seconds * 3.5, 165))
			weather.draw_rect(Rect2(dx, dy, 1, 1), Color(1.0, 0.93, 0.72, 0.35 + 0.25 * sin(seconds * 2.0 + i)))
		return

	if m == 1:
		# Top-down world overview: gentle drifting clouds + curling chimney smoke + drifting leaves
		for i in 3:
			var cx := int(fmod(95 * i + seconds * (2.5 + i), 380)) - 48
			var cy := 10 + i * 24
			weather.draw_rect(Rect2(cx, cy, 34, 4), Color(1, 0.96, 0.85, 0.36))
			weather.draw_rect(Rect2(cx + 6, cy - 3, 20, 4), Color(1, 0.96, 0.85, 0.30))
		if not effects:
			return
		# Cozy chimney smoke rising from top-down chimney at (256, 62)
		for i in 6:
			var t := fmod(seconds * 0.55 + i * 0.34, 2.0)
			var sx := 256 + int(t * 10 + sin(seconds * 1.6 + i) * 2.5)
			var sy := 62 - int(t * 22)
			var sz := 3 + int(t * 2.8)
			var alpha := clampf(0.55 * (1.0 - t / 2.0), 0.0, 0.55)
			weather.draw_rect(Rect2(sx, sy, sz, max(2, sz - 1)), Color(1.0, 0.94, 0.84, alpha))
		# Soft autumn leaves drifting across the valley
		for i in 16:
			var lx := int(fmod(321 + i * 53 - fmod(seconds * 6, 320) + 5 * sin(seconds + i), 320))
			var ly := int(fmod(i * 39 + seconds * 7, 176))
			weather.draw_rect(Rect2(lx, ly, 2, 1), Color("ffd679") if i % 2 else Color("ea8848"))
		# Pond shimmer
		for i in 3:
			var rx := 172 + i * 8 + int(sin(seconds * 2.2 + i) * 2)
			var ry := 136 + i * 4
			weather.draw_rect(Rect2(rx, ry, 5, 1), Color(0.92, 0.98, 1.0, 0.55))
		return

	# Stage 0: Classic cottage front sky, clouds, chimney smoke, leaves & fireflies
	for i in 5:
		var x = int(fmod(71 * i + seconds * (2 + i % 2), 391)) - 55
		var y = 13 + (i * 23) % 42
		for a in [[0, 0, 42, 2], [4, -3, 31, 4], [9, -6, 16, 4], [13, -9, 9, 4], [24, -4, 5, 2], [46, 0, 6, 1]]:
			weather.draw_rect(Rect2(x + a[0], y + a[1], a[2], a[3]), Color("fff1cd"))
	if not effects:
		return
	for i in 4:
		var x = 258 - 2 * i + int(sin(seconds + i) * 3)
		var y = 42 - int(fmod(seconds * 4 + i * 5, 20))
		weather.draw_rect(Rect2(x, y, 4 + i, 3), Color(1, 0.89, 0.75, 0.42))
	for i in 28:
		var x = int(fmod(321 + i * 47 - fmod(seconds * 7, 320) + 6 * sin(seconds + i), 320))
		var y = int(fmod(i * 33 + seconds * 10, 176))
		weather.draw_rect(Rect2(x, y, 2, 1), Color("ffd679") if i % 3 else Color("ea8848"))
		weather.draw_rect(Rect2(x + 1, y + 1, 1, 1), Color("e7ab55"))
	for pt in [Vector2(193, 111), Vector2(285, 108), Vector2(246, 71)]:
		weather.draw_rect(Rect2(pt, Vector2(2, 3)), Color(1, 1, 0.7, 0.7 + 0.29 * sin(seconds * 3 + pt.x)))


func box(x, y, w, h, col):
	draw_rect(Rect2(int(x), int(y), int(w), int(h)), Color(col))


func oval(x, y, w, h, col):
	for i in range(-h, h + 1):
		var dx = roundi(w * sqrt(maxf(0, 1.0 - pow(float(i) / (h + 0.45), 2))))
		box(x - dx, y + i, 2 * dx + 1, 1, col)


func foliage(x, y, w, h, pal):
	for i in range(4):
		oval(x - i, y - i * 2, w - i * 2, h - i, pal[i])
	for i in 25:
		var a = rng.randf_range(0, TAU)
		var px = x + roundi(cos(a) * w * 0.82)
		var py = y + roundi(sin(a) * h * 0.82)
		oval(px, py, 5, 4, pal[0])
		oval(px, py - 1, 4, 3, pal[1 if py > y + 2 else 2])
		box(px - 2, py - 3, 3, 1, pal[3])
	for i in 38:
		box(x + rng.randi_range(-w + 2, w - 3), y + rng.randi_range(-h, h - 2), 2, 1, pal[rng.randi_range(1, 3)])


func tree(x, y, h, w, colors):
	box(x - 4, y - h, 10, h, "573344")
	box(x - 2, y - h, 5, h, "945043")
	box(x - 1, y - h, 2, h - 5, "c47844")
	for i in 16:
		box(x - 3 - i, y - h + 8 - i, 4, 5, "673945")
		box(x + 3 + i, y - h + 13 - i, 3, 5, "6c3e39")
	oval(x, y, 9, 2, "59614a")
	foliage(x, y - h - 4, w, roundi(w * 0.78), colors)
	foliage(x - 7, y - h - 17, roundi(w * 0.68), roundi(w * 0.49), colors)


func window(x, y):
	box(x - 2, y - 2, 20, 21, "713c3b")
	box(x - 1, y - 1, 18, 19, "9c5641")
	box(x, y, 16, 17, "ffad4f")
	box(x + 2, y, 12, 11, "ffea96")
	box(x, y + 7, 16, 2, "97503d")
	box(x + 7, y, 2, 17, "97503d")
	box(x - 2, y + 17, 20, 2, "f8b864")
	for i in 6:
		box(x + i * 3 - 1, y + 16 - i % 3, 3, 3, "507044")
		box(x + i * 3, y + 14 - i % 3, 2, 2, "f07957" if i % 2 else "fff0a0")


func cabin():
	oval(242, 136, 66, 9, "687044")
	box(197, 81, 90, 52, "52303d")
	for i in 10:
		box(199, 83 + i * 5, 86, 4, "c87b46")
		box(199, 83 + i * 5, 86, 1, "f2ac5b")
	for x in [197, 225, 258, 283]:
		box(x, 84, 4, 48, "73393a")
		box(x, 85, 1, 44, "ab5740")
	box(197, 130, 90, 5, "62404a")
	for i in 16:
		box(198 + 6 * i, 131, 5, 3, "a77363")
	box(260, 41, 12, 25, "55313a")
	for i in 6:
		box(261, 42 + i * 4, 10, 3, "b64b35")
	box(258, 39, 16, 4, "633343")
	box(259, 39, 14, 1, "ffb353")
	for i in 40:
		var y = 51 + i
		var x = 209 - roundi(i * 0.58)
		var w = 270 - x + int(i * 0.62)
		box(x - 2, y, w + 4, 6, "542c3b")
		box(x, y, w, 2, ["f79046", "e97540", "d75938", "be4335", "973341", "842d39"][i % 6])
		if i % 6 > 0:
			for u in range(0, w - 1, 8):
				box(x + u + (i / 6) % 2 * 3, y, 1, 1, "9c3734")
	box(185, 90, 115, 4, "65303a")
	box(185, 90, 115, 1, "f6a455")
	for row in 37:
		var half = int(row * 0.92)
		box(242 - half, 54 + row, half * 2 + 1, 4, "66313c")
		box(242 - half, 54 + row, half * 2 + 1, 1, "f4ab61" if row % 4 else "c96a3e")
	for row in 42:
		for sign_x in [-1, 1]:
			var x = 242 + sign_x * roundi(row * 0.95)
			box(x - 4, 48 + row, 9, 5, "55283a")
			box(x - 3, 47 + row, 7, 3, "f59b4f")
			box(x - 2, 46 + row, 5, 2, "ffe195")
	oval(242, 73, 10, 10, "6c3740")
	oval(242, 73, 8, 8, "ffa939")
	oval(242, 73, 6, 6, "ffed9c")
	box(241, 65, 2, 16, "974333")
	box(234, 72, 16, 2, "974333")
	window(205, 104)
	window(263, 104)
	oval(242, 107, 11, 12, "583242")
	box(231, 106, 23, 27, "583242")
	oval(242, 107, 9, 10, "7e4838")
	for i in 5:
		box(233 + i * 4, 107, 3, 24, "975139")
	oval(242, 106, 5, 5, "592b38")
	oval(242, 106, 4, 4, "ffe893")
	box(236, 118, 2, 2, "ffd054")
	for i in 3:
		box(230 - i * 3, 132 + i * 3, 26 + 6 * i, 4, "714239")
		box(230 - i * 3, 132 + i * 3, 26 + 6 * i, 2, "f8b76d")
	for x in [192, 285]:
		box(x - 1, 99, 2, 9, "512c38")
		box(x - 3, 106, 6, 9, "713043")
		box(x - 2, 108, 4, 5, "ffb04e")
		box(x - 3, 115, 6, 1, "562e33")


func _draw_world_overview() -> void:
	# Stage 1: Cozy top-down overview of Riko's valley, cottage roof, garden & pond!
	rng.seed = 409
	box(0, 0, 320, 180, "749449")
	# Warm meadow texture tufts
	for i in 1600:
		box(
			rng.randi_range(0, 319),
			rng.randi_range(0, 179),
			rng.randi_range(1, 5),
			1,
			["8fb04b", "5e8446", "a9bd51", "c1c65e"].pick_random()
		)

	# Soft rolling hilltop contour along the north edge
	for x in 320:
		var h := int(18 + 6 * sin(x * 0.04) + 3 * cos(x * 0.11))
		box(x, 0, 1, h, "57814e")
		box(x, h, 1, 3, "456c44")

	# Cozy little garden pond on the south-west clearing
	oval(180, 140, 28, 15, "587544")
	oval(180, 140, 25, 13, "62a2ad")
	oval(179, 138, 20, 9, "7dc2cc")
	oval(175, 136, 10, 4, "a8dce0")
	# Stepping stones near pond
	for st in [[156, 146], [164, 154], [204, 146]]:
		oval(st[0], st[1], 4, 2, "a78a6c")

	# Winding warm dirt path from bottom-left up to the cottage porch
	for i in range(95):
		var t := float(i) / 94.0
		var px := int(lerpf(118.0, 236.0, t) + sin(t * PI * 1.4) * 18.0)
		var py := int(lerpf(178.0, 118.0, t))
		oval(px, py, 9, 5, "d59a5d")
		oval(px, py, 7, 3, "ecc07c")

	# Garden fence enclosing Riko's cozy yard
	for fx in range(158, 306, 12):
		if fx > 218 and fx < 252:
			continue
		box(fx, 116, 11, 2, "884d3e")
		box(fx, 115, 11, 1, "ffce82")
		box(fx, 112, 4, 9, "6a363c")
		box(fx + 1, 113, 2, 7, "d28954")

	# Top-down cottage ground shadow + warm porch glow
	oval(236, 92, 54, 28, "566e3e")
	box(224, 108, 24, 9, "d79759")
	box(226, 109, 20, 6, "f5c176")

	# Top-down cottage walls peeking out at south edge + warm windows
	box(192, 92, 88, 17, "52303d")
	box(194, 94, 84, 13, "c87b46")
	box(194, 94, 84, 2, "f2ac5b")
	# Warm light spilling out of front door & windows
	box(204, 97, 13, 8, "ffcf6d")
	box(255, 97, 13, 8, "ffcf6d")
	box(229, 96, 14, 12, "8c4b39")
	oval(210, 110, 10, 4, "d9c46c")
	oval(261, 110, 10, 4, "d9c46c")

	# Top-down pitched terracotta roof (birds-eye shingles!)
	box(185, 50, 102, 46, "542c3b")
	for row in range(42):
		var ry := 52 + row
		var col: String = ["f28a44", "e06d3d", "cc5537", "b64234", "96333f"][row % 5]
		if row < 20:
			col = ["f79b4d", "e97d42", "d9633a", "c64c35"][row % 4]
		box(187, ry, 98, 1, col)
		if row % 4 == 0:
			for sx in range(190, 282, 9):
				box(sx + (row / 4) % 2 * 4, ry, 1, 2, "7e2b37")
	# Wooden ridge beam down the middle of the roof
	box(186, 70, 100, 5, "63303a")
	box(187, 71, 98, 2, "ffcf7c")
	# Top-down brick chimney (source of curling smoke!)
	box(251, 56, 14, 14, "542d38")
	box(253, 58, 10, 10, "b84c35")
	box(255, 60, 6, 6, "3c2028")

	# Lush top-down trees framing the valley
	var green = ["284b47", "427449", "73a544", "b4c74b"]
	var gold = ["783740", "b84c30", "e77a2d", "ffba3a"]
	for t in [
		[156, 54, 24, 18, green],
		[138, 86, 22, 16, gold],
		[298, 44, 26, 20, green],
		[308, 86, 22, 17, gold],
		[294, 142, 24, 18, green],
		[26, 140, 28, 22, gold],
		[52, 168, 24, 16, green],
		[120, 32, 20, 15, green],
	]:
		oval(t[0] + 4, t[1] + 5, t[2], t[3], "4f6b3d")
		foliage(t[0], t[1], t[2], t[3], t[4])

	# Scattered cozy garden wildflowers
	for i in 90:
		var fx := rng.randi_range(120, 314)
		var fy := rng.randi_range(108, 174)
		if Rect2(152, 122, 60, 36).has_point(Vector2(fx, fy)):
			continue
		box(fx, fy, 2, 2, ["fff3b0", "ffb62f", "ff9171", "ffd86b"].pick_random())


func _draw_interior_backdrop() -> void:
	# Stage 2: Deep warm cozy wall frame behind the live room sprites
	box(0, 0, 320, 180, "2e1c1a")
	for y in range(0, 180, 6):
		box(0, y, 320, 1, "382320")


func _draw():
	var m := _effective_mode()
	if m == 2:
		_draw_interior_backdrop()
		return
	if m == 1:
		_draw_world_overview()
		return

	# Stage 0: Classic cottage front & moving-in valley
	rng.seed = 332
	for i in 98:
		box(0, i, 320, 1, Color("74bfcb").lerp(Color("ffdc9c"), i / 98.0).to_html())
	oval(201, 37, 22, 22, "ffe9ae")
	oval(201, 37, 19, 19, "fff5c0")
	for layer in 3:
		for x in 320:
			var top = int(74 + 16 * layer + 8 * sin(x * 0.056 + layer) + 6 * sin(x * 0.09 + layer) + 2 * sin(x * 0.35))
			box(x, top, 1, 128 - top, ["81afa8", "588e84", "3b7160"][layer])
	for x in range(0, 320, 5):
		var y = rng.randi_range(87, 114)
		for j in range(0, 26, 2):
			box(x - j / 4, y + j, 1 + j / 2, 4, "40745f")
	box(0, 120, 320, 64, "79974b")
	for i in 1100:
		box(rng.randi_range(0, 319), rng.randi_range(120, 179), rng.randi_range(1, 5), 1, ["9eb749", "5c8748", "baca51", "cbcd60"].pick_random())
	for i in 45:
		var middle = 242 - int(0.024 * i * i)
		box(middle - i / 2 - 9, 136 + i, 18 + i, 1, "eab475")
		for k in 4:
			box(middle + rng.randi_range(-8 - i / 2, 8 + i / 2), 136 + i, 2, 1, ["f7cd83", "d19659"].pick_random())
	for x in range(-1, 321, 13):
		if x > 203 and x < 272:
			continue
		box(x, 113, 14, 3, "653637")
		box(x, 114, 14, 1, "f2b872")
		box(x, 120, 14, 4, "884d3e")
		box(x, 120, 14, 1, "ffce82")
		box(x, 108, 5, 20, "703940")
		box(x + 1, 109, 3, 18, "d28954")
		box(x, 108, 5, 2, "ffdd87")
	var green = ["284b47", "427449", "73a544", "b4c74b"]
	var gold = ["783740", "b84c30", "e77a2d", "ffba3a"]
	tree(164, 129, 49, 23, green)
	tree(187, 135, 53, 21, gold)
	tree(302, 129, 72, 29, green)
	tree(322, 134, 47, 24, gold)
	tree(7, 135, 77, 34, gold)
	cabin()
	for v in [[11, 145], [34, 162], [46, 179], [133, 179], [158, 172], [175, 166], [291, 158], [313, 147], [314, 172], [280, 179]]:
		foliage(v[0], v[1], 22, 14, green)
	for i in 137:
		var x = rng.randi_range(0, 319)
		var y = rng.randi_range(135, 180)
		if abs(x - 242 + int(0.024 * (y - 136) * (y - 136))) < 12 + (y - 136) / 2:
			continue
		box(x, y - 3, 1, 4, "365844")
		box(x - 1, y - 4, 3, 2, ["fff3b0", "ffb62f", "ff9171", "fff3b0"].pick_random())
		box(x, y - 5, 1, 3, "ffda65")
	for i in 7:
		oval(308 - i * 6, 1, 19, 12, green[1])
		oval(297 - i * 6, 0, 16, 8, green[2])
