extends CharacterBody2D
class_name RikoController

## Fully autonomous character body & 2D-to-3D movement controller for Riko.
## Uses AStarGrid2D waypoint following so Riko smoothly walks around furniture
## without ever getting stuck, and only turns toward the camera when chatting.

signal state_changed(state_name: String)
signal arrived_at_destination()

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
}


func _ready() -> void:
	sprite_2d.texture = sub_viewport.get_texture()
	_last_pos = global_position
	_set_state(Riko3DAnimator.AnimState.IDLE)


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
	# If Riko was tucked into bed/chair, step cleanly back to exit spot first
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
		"curious": _set_state(Riko3DAnimator.AnimState.CURIOUS)
		"sleepy": _set_state(Riko3DAnimator.AnimState.SLEEPY)
		"think": _set_state(Riko3DAnimator.AnimState.THINK)
		_: _set_state(Riko3DAnimator.AnimState.TALK)


func finish_conversation() -> void:
	_is_attending_user = false
	if _has_exit_pos:
		global_position = _exit_pos
		_has_exit_pos = false
		body_collider.disabled = false
	z_index = 0
	_set_state(Riko3DAnimator.AnimState.IDLE)


func set_pose_only(state: Riko3DAnimator.AnimState) -> void:
	if _is_attending_user:
		return
	_set_state(state)


func _physics_process(delta: float) -> void:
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

	# Safety guard: if somehow blocked for >0.8s, skip to arrival cleanly
	if global_position.distance_to(_last_pos) < 0.25:
		_stuck_timer += delta
		if _stuck_timer > 0.8:
			_finish_arrival()
	else:
		_stuck_timer = 0.0
	_last_pos = global_position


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
