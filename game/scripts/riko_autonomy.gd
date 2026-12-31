extends Node
class_name RikoAutonomy

## Fully Autonomous Living Room AI (Utility-Based + AStarGrid2D Pathfinding).
## - Sleeps cleanly ON TOP of his bed, sits properly in both his desk chair and armchair.
## - Browses his bookshelf by reaching out and scrolling through books, and sometimes
##   picks a book off the shelf, carries it to his armchair, and reads it!
## - Gradually unlocks richer habits & hidden quirks as he settles in (not everything in the first 5 minutes).

signal needs_updated(needs: Dictionary)
signal activity_chosen(activity_name: String)

@export var enabled: bool = true

# Internal needs (0.0 .. 1.0)
var energy: float = 0.76
var curiosity: float = 0.45
var comfort: float = 0.65
var restlessness: float = 0.55

var current_activity_id: String = "boot"
var current_activity_label: String = "hanging out in his room"
var has_unread_books: bool = false
var is_nighttime: bool = false
var day_number: int = 1
var session_seconds: float = 0.0

var _riko: RikoController
var _paused_for_chat: bool = false
var _activity_timer: float = 0.8
var _cooldowns: Dictionary = {}
var _last_activity_id: String = ""
var _rng := RandomNumberGenerator.new()

# Multi-step activity sequence (e.g. browse bookshelf -> pick book -> carry to armchair -> read)
var _sequence_stage: String = ""
var _sequence_timer: float = 0.0

# A* Grid for smooth, obstacle-free pathfinding around furniture
var _astar := AStarGrid2D.new()
const GRID_ORIGIN := Vector2(112.0, 100.0)
const CELL_SIZE := 8.0
const GRID_W := 32 # x: 112..368
const GRID_H := 13 # y: 100..204

# Furniture solid footprints in world coordinates (padded slightly for smooth clearance)
const OBSTACLE_RECTS: Array[Rect2] = [
	Rect2(108, 82, 50, 44),  # Bed
	Rect2(164, 86, 20, 18),  # Lamp 1
	Rect2(192, 86, 20, 18),  # Plant 2
	Rect2(216, 86, 52, 26),  # Desk
	Rect2(314, 82, 46, 28),  # Bookshelf
	Rect2(300, 162, 20, 18), # Lamp 2
	Rect2(110, 182, 20, 18), # Plant 1
]

# Dynamic room activities with gradual progression tiers (0 = start, 1 = settling in, 2 = hidden quirks)
var actions: Array[Dictionary] = [
	# --- Tier 0: Cozy basics right from the start ---
	{
		"id": "nap_bed",
		"label": "taking a nap in bed",
		"tier": 0,
		"walk_to": Vector2(142, 134),
		"snap_pos": Vector2(134, 110),
		"use_snap": true,
		"z_index": 2,
		"state": Riko3DAnimator.AnimState.SLEEP,
		"facing": Vector2.DOWN,
		"duration": Vector2(10.0, 16.0),
		"cooldown": 38.0,
	},
	{
		"id": "browse_bookshelf",
		"label": "scrolling through the bookshelf",
		"tier": 0,
		"walk_to": Vector2(338, 122),
		"use_snap": false,
		"z_index": 0,
		"state": Riko3DAnimator.AnimState.BROWSE_SHELF,
		"facing": Vector2.UP,
		"duration": Vector2(5.5, 9.0),
		"cooldown": 18.0,
	},
	{
		"id": "sit_desk",
		"label": "sitting at the desk",
		"tier": 0,
		"walk_to": Vector2(242, 126),
		"snap_pos": Vector2(242, 119),
		"use_snap": true,
		"z_index": 1,
		"state": Riko3DAnimator.AnimState.SIT,
		"facing": Vector2.UP,
		"duration": Vector2(7.0, 12.0),
		"cooldown": 22.0,
	},
	{
		"id": "look_window",
		"label": "looking out the window",
		"tier": 0,
		"walk_to": Vector2(190, 118),
		"use_snap": false,
		"z_index": 0,
		"state": Riko3DAnimator.AnimState.CURIOUS,
		"facing": Vector2.UP,
		"duration": Vector2(4.5, 8.0),
		"cooldown": 18.0,
	},
	{
		"id": "wander",
		"label": "wandering around the room",
		"tier": 0,
		"walk_to": Vector2.ZERO,
		"use_snap": false,
		"z_index": 0,
		"state": Riko3DAnimator.AnimState.IDLE,
		"facing": Vector2.RIGHT,
		"duration": Vector2(2.5, 4.5),
		"cooldown": 6.0,
	},

	# --- Tier 1: Settling in (armchair, picking books to read, checking decor) ---
	{
		"id": "chill_armchair",
		"label": "lounging in the armchair",
		"tier": 1,
		"walk_to": Vector2(332, 184),
		"snap_pos": Vector2(342, 183),
		"use_snap": true,
		"z_index": 1,
		"state": Riko3DAnimator.AnimState.SIT,
		"facing": Vector2(-0.15, 1.0).normalized(),
		"duration": Vector2(7.0, 12.0),
		"cooldown": 24.0,
	},
	{
		"id": "pick_and_read",
		"label": "picking a book to read",
		"tier": 1,
		"walk_to": Vector2(338, 122),
		"use_snap": false,
		"z_index": 0,
		"state": Riko3DAnimator.AnimState.BROWSE_SHELF,
		"facing": Vector2.UP,
		"duration": Vector2(12.0, 18.0),
		"cooldown": 28.0,
	},
	{
		"id": "check_painting",
		"label": "admiring the flower painting",
		"tier": 1,
		"walk_to": Vector2(168, 120),
		"use_snap": false,
		"z_index": 0,
		"state": Riko3DAnimator.AnimState.CURIOUS,
		"facing": Vector2.UP,
		"duration": Vector2(4.0, 7.0),
		"cooldown": 24.0,
	},
	{
		"id": "admire_plant",
		"label": "checking on the potted plant",
		"tier": 1,
		"walk_to": Vector2(138, 188),
		"use_snap": false,
		"z_index": 0,
		"state": Riko3DAnimator.AnimState.CURIOUS,
		"facing": Vector2.LEFT,
		"duration": Vector2(4.0, 7.0),
		"cooldown": 24.0,
	},

	# --- Tier 2: Hidden quirks & cozy details unlocked over time ---
	{
		"id": "doodle_desk",
		"label": "doodling in a notebook at the desk",
		"tier": 2,
		"walk_to": Vector2(242, 126),
		"snap_pos": Vector2(242, 119),
		"use_snap": true,
		"z_index": 1,
		"state": Riko3DAnimator.AnimState.WRITE,
		"facing": Vector2.UP,
		"duration": Vector2(8.0, 13.0),
		"cooldown": 32.0,
	},
	{
		"id": "stretch_rug",
		"label": "doing a big cozy stretch on the rug",
		"tier": 2,
		"walk_to": Vector2(236, 154),
		"use_snap": false,
		"z_index": 0,
		"state": Riko3DAnimator.AnimState.STRETCH,
		"facing": Vector2(0.3, 0.95).normalized(),
		"duration": Vector2(3.8, 5.2),
		"cooldown": 45.0,
	},
	{
		"id": "hum_sway",
		"label": "humming a little tune to himself",
		"tier": 2,
		"walk_to": Vector2(220, 158),
		"use_snap": false,
		"z_index": 0,
		"state": Riko3DAnimator.AnimState.HUM,
		"facing": Vector2(-0.4, 0.9).normalized(),
		"duration": Vector2(5.5, 8.5),
		"cooldown": 48.0,
	},
	{
		"id": "inspect_lamp",
		"label": "zoning out at the warm lamp glow",
		"tier": 2,
		"walk_to": Vector2(292, 174),
		"use_snap": false,
		"z_index": 0,
		"state": Riko3DAnimator.AnimState.CURIOUS,
		"facing": Vector2.RIGHT,
		"duration": Vector2(4.5, 7.0),
		"cooldown": 42.0,
	},
]


func setup(riko_ctrl: RikoController) -> void:
	_riko = riko_ctrl
	_rng.randomize()
	_build_nav_grid()
	_activity_timer = 0.6


func get_activity_tier() -> int:
	if day_number >= 3 or session_seconds >= 480.0:
		return 2
	if day_number >= 2 or session_seconds >= 180.0:
		return 1
	return 0


func _build_nav_grid() -> void:
	_astar.region = Rect2i(0, 0, GRID_W, GRID_H)
	_astar.cell_size = Vector2(CELL_SIZE, CELL_SIZE)
	_astar.offset = GRID_ORIGIN + Vector2(CELL_SIZE * 0.5, CELL_SIZE * 0.5)
	_astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	_astar.update()

	for y in range(GRID_H):
		for x in range(GRID_W):
			var world_pt := _cell_to_world(Vector2i(x, y))
			for rect in OBSTACLE_RECTS:
				if rect.has_point(world_pt):
					_astar.set_point_solid(Vector2i(x, y), true)
					break


func _world_to_cell(pos: Vector2) -> Vector2i:
	var gx := clampi(int(floor((pos.x - GRID_ORIGIN.x) / CELL_SIZE)), 0, GRID_W - 1)
	var gy := clampi(int(floor((pos.y - GRID_ORIGIN.y) / CELL_SIZE)), 0, GRID_H - 1)
	return Vector2i(gx, gy)


func _cell_to_world(cell: Vector2i) -> Vector2:
	return GRID_ORIGIN + Vector2((cell.x + 0.5) * CELL_SIZE, (cell.y + 0.5) * CELL_SIZE)


func _find_nearest_walkable_cell(cell: Vector2i) -> Vector2i:
	if not _astar.is_point_solid(cell):
		return cell
	for radius in range(1, 6):
		for dy in range(-radius, radius + 1):
			for dx in range(-radius, radius + 1):
				var c := Vector2i(clampi(cell.x + dx, 0, GRID_W - 1), clampi(cell.y + dy, 0, GRID_H - 1))
				if not _astar.is_point_solid(c):
					return c
	return Vector2i(GRID_W / 2, GRID_H / 2)


func compute_path(from_world: Vector2, to_world: Vector2) -> PackedVector2Array:
	var start_cell := _find_nearest_walkable_cell(_world_to_cell(from_world))
	var end_cell := _find_nearest_walkable_cell(_world_to_cell(to_world))
	var pts := _astar.get_point_path(start_cell, end_cell)
	if pts.size() == 0:
		return PackedVector2Array([to_world])
	return pts


func pause_for_chat() -> void:
	_paused_for_chat = true
	_sequence_stage = ""


func resume_from_chat() -> void:
	if not _paused_for_chat:
		return
	_paused_for_chat = false
	curiosity = clampf(curiosity + 0.12, 0.0, 1.0)
	comfort = clampf(comfort + 0.08, 0.0, 1.0)
	restlessness = clampf(restlessness + 0.25, 0.0, 1.0)
	_activity_timer = _rng.randf_range(0.8, 1.8)


func start_book_reading() -> void:
	## Called when a user drags a book/PDF into his room.
	_paused_for_chat = false
	_sequence_stage = ""
	current_activity_id = "read_armchair"
	current_activity_label = "reading the book you just gave him"
	_cooldowns["pick_and_read"] = 28.0
	_activity_timer = 14.0
	var walk_spot := Vector2(332, 184)
	var path := compute_path(_riko.global_position, walk_spot)
	_riko.follow_path(
		path,
		Riko3DAnimator.AnimState.READ,
		Vector2(-0.15, 1.0).normalized(),
		Vector2(342, 183),
		true,
		walk_spot,
		1,
		Riko3DAnimator.AnimState.CARRY_WALK
	)


func load_needs(data: Dictionary) -> void:
	if data.has("energy"):
		energy = clampf(float(data["energy"]), 0.0, 1.0)
	if data.has("curiosity"):
		curiosity = clampf(float(data["curiosity"]), 0.0, 1.0)
	if data.has("comfort"):
		comfort = clampf(float(data["comfort"]), 0.0, 1.0)
	if data.has("restlessness"):
		restlessness = clampf(float(data["restlessness"]), 0.0, 1.0)


func get_needs_dict() -> Dictionary:
	return {
		"energy": snappedf(energy, 0.01),
		"curiosity": snappedf(curiosity, 0.01),
		"comfort": snappedf(comfort, 0.01),
		"restlessness": snappedf(restlessness, 0.01),
	}


func get_context_summary() -> String:
	var feelings: Array[String] = []
	if energy < 0.30:
		feelings.append("feeling pretty sleepy")
	elif energy > 0.78:
		feelings.append("feeling wide awake")
	if curiosity < 0.35:
		feelings.append("feeling curious")
	if comfort > 0.72:
		feelings.append("feeling cozy")
	var feel_str := ", ".join(feelings) if feelings.size() > 0 else "feeling chill"
	return "Currently %s." % feel_str


func _process(delta: float) -> void:
	if not enabled or _riko == null:
		return

	session_seconds += delta

	for k in _cooldowns.keys():
		_cooldowns[k] = maxf(0.0, float(_cooldowns[k]) - delta)

	_update_needs(delta)

	if _paused_for_chat:
		return

	if _riko.is_walking():
		return

	# Handle multi-step pick-and-read sequence
	if _sequence_stage != "":
		_sequence_timer -= delta
		if _sequence_timer <= 0.0:
			_advance_sequence()
		return

	_activity_timer -= delta
	if _activity_timer <= 0.0:
		_choose_next_action()


func _advance_sequence() -> void:
	match _sequence_stage:
		"pick_book":
			_riko.set_pose_only(Riko3DAnimator.AnimState.PICK_BOOK)
			_sequence_stage = "carry_to_chair"
			_sequence_timer = 1.5
		"carry_to_chair":
			_sequence_stage = ""
			current_activity_label = "reading a book in the armchair"
			var walk_spot := Vector2(332, 184)
			var path := compute_path(_riko.global_position, walk_spot)
			_riko.follow_path(
				path,
				Riko3DAnimator.AnimState.READ,
				Vector2(-0.15, 1.0).normalized(),
				Vector2(342, 183),
				true,
				walk_spot,
				1,
				Riko3DAnimator.AnimState.CARRY_WALK
			)
			_activity_timer = _rng.randf_range(9.0, 15.0)
			activity_chosen.emit(current_activity_label)
		_:
			_sequence_stage = ""


func _update_needs(delta: float) -> void:
	var st := _riko.animator_3d.current_state
	match st:
		Riko3DAnimator.AnimState.SLEEP:
			energy = clampf(energy + delta * 0.030, 0.0, 1.0)
			comfort = clampf(comfort + delta * 0.012, 0.0, 1.0)
			restlessness = clampf(restlessness - delta * 0.010, 0.0, 1.0)
		Riko3DAnimator.AnimState.READ, Riko3DAnimator.AnimState.BROWSE_SHELF:
			energy = clampf(energy - delta * 0.006, 0.0, 1.0)
			curiosity = clampf(curiosity + delta * 0.020, 0.0, 1.0)
			comfort = clampf(comfort + delta * 0.010, 0.0, 1.0)
			restlessness = clampf(restlessness + delta * 0.012, 0.0, 1.0)
		Riko3DAnimator.AnimState.SIT, Riko3DAnimator.AnimState.WRITE:
			energy = clampf(energy + delta * 0.005, 0.0, 1.0)
			comfort = clampf(comfort + delta * 0.010, 0.0, 1.0)
			restlessness = clampf(restlessness + delta * 0.014, 0.0, 1.0)
		Riko3DAnimator.AnimState.WALK, Riko3DAnimator.AnimState.CARRY_WALK:
			energy = clampf(energy - delta * 0.010, 0.0, 1.0)
			restlessness = clampf(restlessness - delta * 0.028, 0.0, 1.0)
		Riko3DAnimator.AnimState.HUM, Riko3DAnimator.AnimState.STRETCH:
			comfort = clampf(comfort + delta * 0.018, 0.0, 1.0)
			restlessness = clampf(restlessness - delta * 0.015, 0.0, 1.0)
		_:
			energy = clampf(energy - delta * 0.005, 0.0, 1.0)
			curiosity = clampf(curiosity - delta * 0.010, 0.0, 1.0)
			restlessness = clampf(restlessness + delta * 0.018, 0.0, 1.0)


func _score_action(act: Dictionary) -> float:
	var id: String = act["id"]
	if int(act.get("tier", 0)) > get_activity_tier():
		return 0.0
	if id == _last_activity_id:
		return 0.01
	if float(_cooldowns.get(id, 0.0)) > 0.0:
		return 0.01

	var score := 0.25
	match id:
		"nap_bed":
			score = (1.0 - energy) * 1.55 + (0.35 if is_nighttime else 0.0)
			if energy > 0.68 and not is_nighttime:
				score *= 0.15
		"pick_and_read":
			score = (1.0 - curiosity) * 1.15 + (1.0 - comfort) * 0.40 + (0.45 if has_unread_books else 0.0)
		"browse_bookshelf":
			score = (1.0 - curiosity) * 1.05 + restlessness * 0.35 + (0.30 if has_unread_books else 0.0)
		"chill_armchair":
			score = (1.0 - energy) * 0.65 + (1.0 - comfort) * 0.70
		"sit_desk":
			score = (1.0 - energy) * 0.45 + (1.0 - curiosity) * 0.55
		"doodle_desk":
			score = (1.0 - curiosity) * 0.75 + comfort * 0.40
		"look_window":
			score = (1.0 - curiosity) * 0.70 + restlessness * 0.45
		"check_painting":
			score = (1.0 - curiosity) * 0.55 + restlessness * 0.35
		"admire_plant":
			score = (1.0 - curiosity) * 0.55 + (1.0 - comfort) * 0.35
		"stretch_rug":
			score = (1.0 - energy) * 0.45 + restlessness * 0.55
		"hum_sway":
			score = comfort * 0.65 + energy * 0.40
		"inspect_lamp":
			score = (1.0 - curiosity) * 0.60 + (0.35 if is_nighttime else 0.0)
		"wander":
			score = restlessness * 1.15 + 0.30

	score += _rng.randf_range(0.0, 0.38)
	return maxf(0.01, score)


func _choose_next_action() -> void:
	var scored: Array[Dictionary] = []
	for act in actions:
		var s := _score_action(act)
		if s > 0.0:
			scored.append({"act": act, "score": s})

	scored.sort_custom(func(a, b): return a["score"] > b["score"])
	var top_n := mini(4, scored.size())
	var total := 0.0
	for i in range(top_n):
		total += float(scored[i]["score"])

	var pick_val := _rng.randf_range(0.0, total)
	var chosen: Dictionary = scored[0]["act"]
	var acc := 0.0
	for i in range(top_n):
		acc += float(scored[i]["score"])
		if pick_val <= acc:
			chosen = scored[i]["act"]
			break

	var id: String = chosen["id"]
	_last_activity_id = id
	_cooldowns[id] = float(chosen["cooldown"])
	current_activity_id = id
	current_activity_label = str(chosen["label"])

	var walk_spot: Vector2 = chosen["walk_to"]
	var target_facing: Vector2 = chosen["facing"]
	var use_snap: bool = bool(chosen.get("use_snap", false))
	var snap_pos: Vector2 = chosen.get("snap_pos", walk_spot)
	var arrival_z: int = int(chosen.get("z_index", 0))

	if id == "wander":
		for _attempt in range(12):
			var rx := _rng.randi_range(2, GRID_W - 3)
			var ry := _rng.randi_range(2, GRID_H - 2)
			var cell := Vector2i(rx, ry)
			if not _astar.is_point_solid(cell):
				var candidate := _cell_to_world(cell)
				if candidate.distance_to(_riko.global_position) > 48.0:
					walk_spot = candidate
					break
		if walk_spot == Vector2.ZERO:
			walk_spot = Vector2(236, 158)
		var wander_facings := [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2(-0.8, -0.6).normalized(), Vector2(0.8, -0.6).normalized()]
		target_facing = wander_facings[_rng.randi() % wander_facings.size()]

	if id == "pick_and_read":
		_sequence_stage = "pick_book"
		_sequence_timer = _rng.randf_range(2.6, 4.0)
		_activity_timer = 12.0
	else:
		_sequence_stage = ""
		var dur_range: Vector2 = chosen["duration"]
		_activity_timer = _rng.randf_range(dur_range.x, dur_range.y)

	var path := compute_path(_riko.global_position, walk_spot)
	_riko.follow_path(path, chosen["state"], target_facing, snap_pos, use_snap, walk_spot, arrival_z)
	activity_chosen.emit(current_activity_label)
	needs_updated.emit(get_needs_dict())
