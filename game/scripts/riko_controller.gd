extends CharacterBody2D
class_name RikoController

## Autonomous character body, 2D-to-3D movement controller, hover highlight,
## carried package prop, and playful pick-up / carry / drop / throw sandbox physics!

signal state_changed(state_name: String)
signal arrived_at_destination()
signal physical_landed(interaction_kind: String, was_dizzy: bool)
signal physical_recovered()

@export var move_speed: float = 52.0
@export var waypoint_reach_dist: float = 4.0

@onready var sub_viewport: SubViewport = $SubViewport
@onready var animator_3d: Riko3DAnimator = $SubViewport/Riko3D
@onready var sprite_2d: Sprite2D = $PixelSprite
@onready var shadow_sprite: Sprite2D = $ShadowSprite
@onready var emote_label: Label = $EmoteLabel
@onready var body_collider: CollisionShape2D = $CollisionShape2D

var _waypoints: PackedVector2Array = PackedVector2Array()
var _waypoint_idx: int = 0
var _has_path: bool = false
var _arrival_state: Riko3DAnimator.AnimState = Riko3DAnimator.AnimState.IDLE
var _walk_state: Riko3DAnimator.AnimState = Riko3DAnimator.AnimState.WALK
var _arrival_facing: Vector2 = Vector2.DOWN
var _arrival_snap_pos: Vector2 = Vector2.ZERO
var _use_arrival_snap: bool = false
var _arrival_z_index: int = 0
var _exit_pos: Vector2 = Vector2.ZERO
var _has_exit_pos: bool = false

var _is_attending_user: bool = false
var _stuck_timer: float = 0.0
var _last_pos: Vector2 = Vector2.ZERO

# Hover outline highlight state
var _is_hovered: bool = false
var _hover_alpha: float = 0.0

# Carried delivered package / book stack visual flags
var carrying_parcel: bool = false
var carrying_book_stack: bool = false

# Playful pick-up, carry, drop & throw state machine
enum PhysicsMode { NONE, HELD, AIRBORNE, DIZZY }
var physics_mode: PhysicsMode = PhysicsMode.NONE
var _air_height: float = 0.0
var _air_vz: float = 0.0
var _throw_vel: Vector2 = Vector2.ZERO
var _drag_samples: Array[Dictionary] = []
var _dizzy_timer: float = 0.0
var _was_thrown: bool = false
var _was_already_dizzy: bool = false
var _nearest_floor_cb: Callable = Callable()
var _trail_puffs: Array[Dictionary] = []
var _trail_spawn_acc: float = 0.0
var _base_sprite_pos: Vector2 = Vector2(0.0, -11.0)

const ROOM_BOUNDS := Rect2(114.0, 102.0, 250.0, 96.0)
const GRAVITY := 460.0
const THROW_SPEED_THRESHOLD := 125.0
const MAX_THROW_SPEED := 310.0

const STATE_NAMES := {
	Riko3DAnimator.AnimState.IDLE: "Chilling",
	Riko3DAnimator.AnimState.WALK: "Walking",
	Riko3DAnimator.AnimState.SIT: "Sitting",
	Riko3DAnimator.AnimState.READ: "Reading",
	Riko3DAnimator.AnimState.SLEEP: "Sleeping",
	Riko3DAnimator.AnimState.TALK: "Talking",
	Riko3DAnimator.AnimState.THINK: "Thinking",
	Riko3DAnimator.AnimState.HAPPY: "Happy",
	Riko3DAnimator.AnimState.CURIOUS: "Curious",
	Riko3DAnimator.AnimState.SLEEPY: "Sleepy",
	Riko3DAnimator.AnimState.BROWSE_SHELF: "Browsing books",
	Riko3DAnimator.AnimState.PICK_BOOK: "Picking a book",
	Riko3DAnimator.AnimState.CARRY_WALK: "Carrying a book",
	Riko3DAnimator.AnimState.STRETCH: "Stretching",
	Riko3DAnimator.AnimState.HUM: "Vibing",
	Riko3DAnimator.AnimState.WRITE: "Doodling",
	Riko3DAnimator.AnimState.HELD: "Picked up!",
	Riko3DAnimator.AnimState.THROWN: "Flying!",
	Riko3DAnimator.AnimState.DIZZY: "Dizzy",
	Riko3DAnimator.AnimState.CARRY_BOX: "Delivering package",
	Riko3DAnimator.AnimState.SAD: "Feeling down",
	Riko3DAnimator.AnimState.GRUMPY: "A bit grumpy",
	Riko3DAnimator.AnimState.WAVE: "Waving",
	Riko3DAnimator.AnimState.CHUCKLE: "Laughing",
	Riko3DAnimator.AnimState.NOD_LISTEN: "Chatting",
	Riko3DAnimator.AnimState.LOOK_AROUND: "Looking around",
	Riko3DAnimator.AnimState.SHY_FIDGET: "Bashful",
	Riko3DAnimator.AnimState.DAYDREAM: "Daydreaming",
}

const STATE_EMOTES := {
	Riko3DAnimator.AnimState.IDLE: "",
	Riko3DAnimator.AnimState.WALK: "",
	Riko3DAnimator.AnimState.SIT: "",
	Riko3DAnimator.AnimState.READ: "",
	Riko3DAnimator.AnimState.SLEEP: "zZz",
	Riko3DAnimator.AnimState.TALK: "",
	Riko3DAnimator.AnimState.THINK: "...",
	Riko3DAnimator.AnimState.HAPPY: "♥",
	Riko3DAnimator.AnimState.CURIOUS: "?",
	Riko3DAnimator.AnimState.SLEEPY: "zz",
	Riko3DAnimator.AnimState.BROWSE_SHELF: "",
	Riko3DAnimator.AnimState.PICK_BOOK: "!",
	Riko3DAnimator.AnimState.CARRY_WALK: "",
	Riko3DAnimator.AnimState.STRETCH: "~",
	Riko3DAnimator.AnimState.HUM: "♪",
	Riko3DAnimator.AnimState.WRITE: "",
	Riko3DAnimator.AnimState.HELD: "?!",
	Riko3DAnimator.AnimState.THROWN: "!!",
	Riko3DAnimator.AnimState.DIZZY: "@",
	Riko3DAnimator.AnimState.CARRY_BOX: "!",
	Riko3DAnimator.AnimState.SAD: "...",
	Riko3DAnimator.AnimState.GRUMPY: "hmph",
	Riko3DAnimator.AnimState.WAVE: "hi!",
	Riko3DAnimator.AnimState.CHUCKLE: "heh",
	Riko3DAnimator.AnimState.NOD_LISTEN: "",
	Riko3DAnimator.AnimState.LOOK_AROUND: "?",
	Riko3DAnimator.AnimState.SHY_FIDGET: "ehh",
	Riko3DAnimator.AnimState.DAYDREAM: "~",
}


func _ready() -> void:
	sprite_2d.texture = sub_viewport.get_texture()
	_base_sprite_pos = sprite_2d.position
	if sprite_2d.material is ShaderMaterial:
		sprite_2d.material = (sprite_2d.material as ShaderMaterial).duplicate()
	_last_pos = global_position
	_set_state(Riko3DAnimator.AnimState.IDLE)


func is_physically_interacting() -> bool:
	return physics_mode != PhysicsMode.NONE


func is_dizzy() -> bool:
	return physics_mode == PhysicsMode.DIZZY


func is_point_on_riko(world_pos: Vector2) -> bool:
	var visual_center := global_position + Vector2(0.0, -14.0 - _air_height)
	return world_pos.distance_to(visual_center) <= 18.0


func set_hovered(hovered: bool) -> void:
	_is_hovered = hovered


func begin_grab(world_pos: Vector2) -> bool:
	if _is_attending_user:
		return false
	_was_already_dizzy = (physics_mode == PhysicsMode.DIZZY)
	_has_path = false
	_has_exit_pos = false
	carrying_parcel = false
	carrying_book_stack = false
	velocity = Vector2.ZERO
	body_collider.disabled = true
	z_index = 6
	physics_mode = PhysicsMode.HELD
	_air_height = maxf(_air_height, 12.0)
	_air_vz = 0.0
	_throw_vel = Vector2.ZERO
	_drag_samples.clear()
	_record_drag_sample(world_pos)
	animator_3d.face_viewer()
	_set_state(Riko3DAnimator.AnimState.HELD)
	return _was_already_dizzy


func update_grab(world_pos: Vector2, delta: float) -> void:
	if physics_mode != PhysicsMode.HELD:
		return
	var clamped := Vector2(
		clampf(world_pos.x, ROOM_BOUNDS.position.x, ROOM_BOUNDS.end.x),
		clampf(world_pos.y + 8.0, ROOM_BOUNDS.position.y, ROOM_BOUNDS.end.y)
	)
	global_position = global_position.lerp(clamped, clampf(delta * 26.0, 0.0, 1.0))
	_air_height = lerpf(_air_height, 15.0, clampf(delta * 14.0, 0.0, 1.0))
	_record_drag_sample(clamped)


func release_grab(nearest_floor_cb: Callable) -> String:
	## Releases Riko into a gentle drop OR a playful cartoony throw based on mouse speed.
	if physics_mode != PhysicsMode.HELD:
		return "none"
	_nearest_floor_cb = nearest_floor_cb
	var release_vel := _compute_release_velocity()
	var speed := release_vel.length()

	if speed >= THROW_SPEED_THRESHOLD:
		_was_thrown = true
		var capped := release_vel.normalized() * minf(speed * 0.85, MAX_THROW_SPEED)
		_throw_vel = capped
		_air_vz = clampf(95.0 + speed * 0.35, 110.0, 210.0)
		physics_mode = PhysicsMode.AIRBORNE
		_set_state(Riko3DAnimator.AnimState.THROWN)
		return "thrown"
	else:
		_was_thrown = false
		_throw_vel = release_vel * 0.25
		_air_vz = 25.0
		physics_mode = PhysicsMode.AIRBORNE
		_set_state(Riko3DAnimator.AnimState.HELD)
		return "gentle_drop"


func _record_drag_sample(pos: Vector2) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	_drag_samples.append({"t": now, "p": pos})
	while _drag_samples.size() > 8 or (_drag_samples.size() > 2 and now - float(_drag_samples[0]["t"]) > 0.11):
		_drag_samples.pop_front()


func _compute_release_velocity() -> Vector2:
	if _drag_samples.size() < 2:
		return Vector2.ZERO
	var first: Dictionary = _drag_samples[0]
	var last: Dictionary = _drag_samples[_drag_samples.size() - 1]
	var dt := float(last["t"]) - float(first["t"])
	if dt <= 0.008:
		return Vector2.ZERO
	return (last["p"] - first["p"]) / dt


func follow_path(
	path: PackedVector2Array,
	on_arrive_state: Riko3DAnimator.AnimState,
	on_arrive_facing: Vector2,
	snap_pos: Vector2 = Vector2.ZERO,
	use_snap: bool = false,
	exit_pos: Vector2 = Vector2.ZERO,
	arrival_z_index: int = 0,
	walk_state: Riko3DAnimator.AnimState = Riko3DAnimator.AnimState.WALK
) -> void:
	if physics_mode != PhysicsMode.NONE:
		return
	if _has_exit_pos:
		global_position = _exit_pos
		_has_exit_pos = false
		body_collider.disabled = false
	z_index = 0

	_is_attending_user = false
	_waypoints = path
	_waypoint_idx = 0
	_has_path = path.size() > 0
	_arrival_state = on_arrive_state
	_walk_state = walk_state
	_arrival_facing = on_arrive_facing
	_arrival_snap_pos = snap_pos
	_use_arrival_snap = use_snap
	_arrival_z_index = arrival_z_index
	_exit_pos = exit_pos
	_stuck_timer = 0.0

	if not _has_path:
		_finish_arrival()


func is_walking() -> bool:
	return _has_path


func attend_to_user_message() -> void:
	## Called ONLY when the user actually submits a message (Enter / Send).
	if physics_mode != PhysicsMode.NONE:
		_force_settle_floor()
	_is_attending_user = true
	_has_path = false
	velocity = Vector2.ZERO
	animator_3d.face_viewer()
	_set_state(Riko3DAnimator.AnimState.THINK)


func set_conversation_mood(emotion: String) -> void:
	_is_attending_user = true
	_has_path = false
	velocity = Vector2.ZERO
	animator_3d.face_viewer()
	match emotion:
		"happy": _set_state(Riko3DAnimator.AnimState.HAPPY)
		"wave": _set_state(Riko3DAnimator.AnimState.WAVE)
		"chuckle": _set_state(Riko3DAnimator.AnimState.CHUCKLE)
		"nod": _set_state(Riko3DAnimator.AnimState.NOD_LISTEN)
		"shy": _set_state(Riko3DAnimator.AnimState.SHY_FIDGET)
		"curious": _set_state(Riko3DAnimator.AnimState.CURIOUS)
		"sleepy": _set_state(Riko3DAnimator.AnimState.SLEEPY)
		"think": _set_state(Riko3DAnimator.AnimState.THINK)
		"sad": _set_state(Riko3DAnimator.AnimState.SAD)
		"grumpy": _set_state(Riko3DAnimator.AnimState.GRUMPY)
		_: _set_state(Riko3DAnimator.AnimState.NOD_LISTEN if randf() < 0.45 else Riko3DAnimator.AnimState.TALK)


func finish_conversation() -> void:
	_is_attending_user = false
	if _has_exit_pos:
		global_position = _exit_pos
		_has_exit_pos = false
		body_collider.disabled = false
	z_index = 0
	_set_state(Riko3DAnimator.AnimState.IDLE)


func set_pose_only(state: Riko3DAnimator.AnimState) -> void:
	if _is_attending_user or physics_mode != PhysicsMode.NONE:
		return
	_set_state(state)


func _force_settle_floor() -> void:
	physics_mode = PhysicsMode.NONE
	_air_height = 0.0
	_air_vz = 0.0
	_throw_vel = Vector2.ZERO
	body_collider.disabled = false
	z_index = 0
	sprite_2d.position = _base_sprite_pos
	shadow_sprite.scale = Vector2(0.85, 0.85)


func _process(delta: float) -> void:
	# Smooth warm-gold hover outline transition
	var target_hover := 1.0 if (_is_hovered and not _is_attending_user and physics_mode in [PhysicsMode.NONE, PhysicsMode.DIZZY]) else 0.0
	if absf(_hover_alpha - target_hover) > 0.005:
		_hover_alpha = lerpf(_hover_alpha, target_hover, clampf(delta * 14.0, 0.0, 1.0))
		if sprite_2d.material is ShaderMaterial:
			(sprite_2d.material as ShaderMaterial).set_shader_parameter("hover_amount", _hover_alpha)

	# Update trail/dust puffs
	if not _trail_puffs.is_empty():
		for i in range(_trail_puffs.size() - 1, -1, -1):
			_trail_puffs[i]["life"] = float(_trail_puffs[i]["life"]) - delta
			if float(_trail_puffs[i]["life"]) <= 0.0:
				_trail_puffs.remove_at(i)
		queue_redraw()
	elif carrying_parcel or carrying_book_stack:
		queue_redraw()

	# Update visual lift offset & floor shadow scale when held/airborne
	sprite_2d.position = _base_sprite_pos + Vector2(0.0, -_air_height)
	emote_label.position = Vector2(-20.0, -46.0 - _air_height)
	var shadow_scale := clampf(0.85 - _air_height * 0.012, 0.35, 0.85)
	shadow_sprite.scale = Vector2(shadow_scale, shadow_scale)


func _spawn_puff(world_pos: Vector2, radius: float = 3.0, col: Color = Color(1.0, 0.96, 0.86, 0.85)) -> void:
	_trail_puffs.append({"pos": world_pos, "r": radius, "col": col, "life": 0.36, "max": 0.36})
	queue_redraw()


func _physics_process(delta: float) -> void:
	if physics_mode == PhysicsMode.HELD:
		velocity = Vector2.ZERO
		return

	if physics_mode == PhysicsMode.AIRBORNE:
		_air_vz -= GRAVITY * delta
		_air_height += _air_vz * delta
		global_position += _throw_vel * delta
		_throw_vel = _throw_vel.lerp(Vector2.ZERO, clampf(delta * 1.4, 0.0, 1.0))

		# Soft playful room-wall bounces so Riko NEVER leaves the room!
		if global_position.x < ROOM_BOUNDS.position.x:
			global_position.x = ROOM_BOUNDS.position.x
			_throw_vel.x = absf(_throw_vel.x) * 0.62
			_spawn_puff(global_position + Vector2(0, -_air_height), 4.0)
		elif global_position.x > ROOM_BOUNDS.end.x:
			global_position.x = ROOM_BOUNDS.end.x
			_throw_vel.x = -absf(_throw_vel.x) * 0.62
			_spawn_puff(global_position + Vector2(0, -_air_height), 4.0)
		if global_position.y < ROOM_BOUNDS.position.y:
			global_position.y = ROOM_BOUNDS.position.y
			_throw_vel.y = absf(_throw_vel.y) * 0.62
			_spawn_puff(global_position + Vector2(0, -_air_height), 4.0)
		elif global_position.y > ROOM_BOUNDS.end.y:
			global_position.y = ROOM_BOUNDS.end.y
			_throw_vel.y = -absf(_throw_vel.y) * 0.62
			_spawn_puff(global_position + Vector2(0, -_air_height), 4.0)

		# Cute pixel motion trail while thrown!
		if _was_thrown:
			_trail_spawn_acc += delta
			if _trail_spawn_acc >= 0.032:
				_trail_spawn_acc = 0.0
				_spawn_puff(global_position + Vector2(0, -10.0 - _air_height), 3.0)

		# Landing!
		if _air_height <= 0.0:
			_air_height = 0.0
			_air_vz = 0.0
			_throw_vel = Vector2.ZERO
			if _nearest_floor_cb.is_valid():
				global_position = _nearest_floor_cb.call(global_position)
			body_collider.disabled = false
			z_index = 0
			for ox in [-7.0, 0.0, 7.0]:
				_spawn_puff(global_position + Vector2(ox, -2.0), 3.5, Color(0.95, 0.88, 0.74, 0.9))

			if _was_thrown:
				physics_mode = PhysicsMode.DIZZY
				_dizzy_timer = 2.1
				animator_3d.face_viewer()
				_set_state(Riko3DAnimator.AnimState.DIZZY)
				physical_landed.emit("thrown", _was_already_dizzy)
			else:
				physics_mode = PhysicsMode.DIZZY
				_dizzy_timer = 0.55
				animator_3d.face_viewer()
				_set_state(Riko3DAnimator.AnimState.HAPPY)
				physical_landed.emit("gentle_drop", _was_already_dizzy)
		return

	if physics_mode == PhysicsMode.DIZZY:
		_dizzy_timer -= delta
		if _dizzy_timer <= 0.0:
			physics_mode = PhysicsMode.NONE
			_set_state(Riko3DAnimator.AnimState.IDLE)
			physical_recovered.emit()
		return

	if _is_attending_user or not _has_path:
		velocity = Vector2.ZERO
		return

	if _waypoint_idx >= _waypoints.size():
		_finish_arrival()
		return

	var target := _waypoints[_waypoint_idx]
	var to_target := target - global_position
	if to_target.length() <= waypoint_reach_dist:
		_waypoint_idx += 1
		if _waypoint_idx >= _waypoints.size():
			_finish_arrival()
		return

	var dir := to_target.normalized()
	velocity = dir * move_speed
	move_and_slide()
	animator_3d.set_facing_vector_2d(dir)
	_set_state(_walk_state)

	if global_position.distance_to(_last_pos) < 0.25:
		_stuck_timer += delta
		if _stuck_timer > 0.8:
			_finish_arrival()
	else:
		_stuck_timer = 0.0
	_last_pos = global_position


func _draw() -> void:
	# Draw cute pixel motion-trail & landing dust puffs
	for puff in _trail_puffs:
		var ratio := clampf(float(puff["life"]) / maxf(0.01, float(puff["max"])), 0.0, 1.0)
		var local_pt := to_local(puff["pos"])
		var col: Color = puff["col"]
		col.a *= ratio
		var r := float(puff["r"]) * (0.6 + 0.5 * ratio)
		draw_rect(Rect2(local_pt - Vector2(r, r), Vector2(r * 2.0, r * 2.0)), col)

	# Draw cute carried big stack of books OR wrapped package box from the front door!
	if carrying_book_stack:
		var sx := -7.0
		var sy := -25.0
		var stack_cols := [
			Color("#5c94bd"), # top denim book
			Color("#e3ad4b"), # honey gold book
			Color("#6ea872"), # sage green book
			Color("#d95b52"), # warm crimson book
			Color("#a86eb5"), # bottom plum book
		]
		for i in range(stack_cols.size()):
			var ox := -1.0 if (i % 2 == 1) else 0.0
			var by_i := sy + float(i) * 3.0
			draw_rect(Rect2(sx + ox, by_i, 14, 4), Color("#2b1e1c"))
			draw_rect(Rect2(sx + ox + 1, by_i + 1, 12, 2), stack_cols[i])
			draw_rect(Rect2(sx + ox + 10, by_i + 1, 3, 2), Color("#f6eedc"))
		# Little twine ribbon holding the stack neatly together
		draw_rect(Rect2(sx + 6, sy, 2, 16), Color("#f3d28c"))
	elif carrying_parcel:
		var bx := -7.0
		var by := -18.0
		draw_rect(Rect2(bx, by, 14, 10), Color("#472a28"))
		draw_rect(Rect2(bx + 1, by + 1, 12, 8), Color("#d98b52"))
		draw_rect(Rect2(bx + 1, by + 2, 12, 2), Color("#f6c978"))
		draw_rect(Rect2(bx + 6, by + 1, 2, 8), Color("#e35f4d"))


func _finish_arrival() -> void:
	_has_path = false
	velocity = Vector2.ZERO
	if _use_arrival_snap:
		body_collider.disabled = true
		global_position = _arrival_snap_pos
		_has_exit_pos = true
	z_index = _arrival_z_index
	animator_3d.set_facing_vector_2d(_arrival_facing)
	_set_state(_arrival_state)
	arrived_at_destination.emit()


func _set_state(state: Riko3DAnimator.AnimState) -> void:
	var changed := animator_3d.current_state != state
	animator_3d.set_anim_state(state)
	shadow_sprite.visible = (state != Riko3DAnimator.AnimState.SLEEP)
	emote_label.text = STATE_EMOTES.get(state, "")
	if changed:
		state_changed.emit(STATE_NAMES.get(state, "Chilling"))
