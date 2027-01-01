extends Node3D
class_name Riko3DAnimator

## Articulated 3D chibi companion rig & procedural animation controller.
## Designed to render into a low-res pixel SubViewport with flat/toon shading.
## Later, a custom Blender .glb rig can replace the procedural mesh parts cleanly.

enum AnimState {
	IDLE,
	WALK,
	SIT,
	READ,
	SLEEP,
	TALK,
	THINK,
	HAPPY,
	CURIOUS,
	SLEEPY,
	BROWSE_SHELF,
	PICK_BOOK,
	CARRY_WALK,
	STRETCH,
	HUM,
	WRITE,
	HELD,
	THROWN,
	DIZZY,
	CARRY_BOX,
	SAD,
	GRUMPY,
	WAVE,
	CHUCKLE,
	NOD_LISTEN,
	LOOK_AROUND,
	SHY_FIDGET,
	DAYDREAM,
}

var current_state: AnimState = AnimState.IDLE
var target_yaw: float = 0.0 # 0 = facing camera (+Z)
var current_yaw: float = 0.0

var _t: float = 0.0
var _blink_timer: float = 2.6
var _blink_duration: float = 0.0

# Articulated rig nodes
var rig_root: Node3D
var body_pivot: Node3D
var head_pivot: Node3D
var hair_tuft: Node3D
var left_arm: Node3D
var right_arm: Node3D
var left_leg: Node3D
var right_leg: Node3D
var left_eye: MeshInstance3D
var right_eye: MeshInstance3D
var left_catchlight: MeshInstance3D
var right_catchlight: MeshInstance3D
var mouth_mesh: MeshInstance3D
var held_book: Node3D


const BLENDER_MODEL_PATH := "res://assets/models/riko_chibi.glb"

func _ready() -> void:
	if not _try_load_blender_rig():
		_build_chibi_rig()


func _try_load_blender_rig() -> bool:
	if not ResourceLoader.exists(BLENDER_MODEL_PATH):
		return false
	var packed := load(BLENDER_MODEL_PATH) as PackedScene
	if packed == null:
		return false
	var inst := packed.instantiate() as Node3D
	if inst == null:
		return false
	add_child(inst)

	# Bind named Blender pivots/parts
	rig_root = inst.find_child("RigRoot", true, false) as Node3D
	body_pivot = inst.find_child("BodyPivot", true, false) as Node3D
	head_pivot = inst.find_child("HeadPivot", true, false) as Node3D
	hair_tuft = inst.find_child("HairTuft", true, false) as Node3D
	left_arm = inst.find_child("LeftArm", true, false) as Node3D
	right_arm = inst.find_child("RightArm", true, false) as Node3D
	left_leg = inst.find_child("LeftLeg", true, false) as Node3D
	right_leg = inst.find_child("RightLeg", true, false) as Node3D
	left_eye = inst.find_child("LeftEye", true, false) as MeshInstance3D
	right_eye = inst.find_child("RightEye", true, false) as MeshInstance3D
	left_catchlight = inst.find_child("LeftCatchlight", true, false) as MeshInstance3D
	right_catchlight = inst.find_child("RightCatchlight", true, false) as MeshInstance3D
	mouth_mesh = inst.find_child("Mouth", true, false) as MeshInstance3D
	held_book = inst.find_child("HeldBook", true, false) as Node3D

	if rig_root == null or body_pivot == null or head_pivot == null or left_arm == null or right_arm == null or left_leg == null or right_leg == null or left_eye == null or right_eye == null or left_catchlight == null or right_catchlight == null or mouth_mesh == null or held_book == null or hair_tuft == null:
		inst.queue_free()
		return false

	# Harmonize imported Blender materials to flat toon shading for pixel-art cohesion
	_apply_toon_shading_recursive(inst)
	held_book.visible = false
	return true


func _apply_toon_shading_recursive(node: Node) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		var mesh := mi.mesh
		if mesh:
			for s in range(mesh.get_surface_count()):
				var src_mat := mi.get_active_material(s)
				if src_mat is StandardMaterial3D:
					var toon := src_mat.duplicate() as StandardMaterial3D
					toon.diffuse_mode = BaseMaterial3D.DIFFUSE_TOON
					toon.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
					toon.roughness = 1.0
					toon.metallic = 0.0
					mi.set_surface_override_material(s, toon)
	for child in node.get_children():
		_apply_toon_shading_recursive(child)


func set_anim_state(state: AnimState) -> void:
	if current_state != state:
		current_state = state
		_t = 0.0


func set_facing_vector_2d(dir: Vector2) -> void:
	if dir.length_squared() < 0.001:
		return
	# In our 3D rig, +Z faces the viewer (down in 2D), +X is right in 2D.
	target_yaw = atan2(dir.x, dir.y)


func face_viewer() -> void:
	target_yaw = 0.0


func _process(delta: float) -> void:
	_t += delta
	current_yaw = lerp_angle(current_yaw, target_yaw, clampf(delta * 10.0, 0.0, 1.0))
	rig_root.rotation.y = current_yaw

	_update_blink(delta)
	_apply_animation(delta)


func _update_blink(delta: float) -> void:
	if current_state == AnimState.SLEEP:
		_set_eye_scale(0.14)
		return
	if current_state == AnimState.HAPPY or current_state == AnimState.CHUCKLE:
		_set_eye_scale(0.32)
		return
	if current_state == AnimState.WAVE:
		_set_eye_scale(0.45 if sin(_t * 4.0) > 0.2 else 1.0)
		return
	if current_state == AnimState.HELD or current_state == AnimState.THROWN:
		_set_eye_scale(1.28)
		return
	if current_state == AnimState.DIZZY:
		_set_eye_scale(0.42 + sin(_t * 9.0) * 0.16)
		return
	if current_state == AnimState.SAD:
		_set_eye_scale(0.62)
		return
	if current_state == AnimState.GRUMPY:
		_set_eye_scale(0.48)
		return

	if _blink_duration > 0.0:
		_blink_duration -= delta
		_set_eye_scale(0.14)
		return

	_blink_timer -= delta
	if _blink_timer <= 0.0:
		_blink_duration = 0.12
		_blink_timer = randf_range(2.2, 5.2)

	var open_scale := 0.58 if current_state == AnimState.SLEEPY else 1.0
	_set_eye_scale(open_scale)


func _set_eye_scale(sy: float) -> void:
	left_eye.scale.y = sy
	right_eye.scale.y = sy
	var show_shine := sy > 0.45
	left_catchlight.visible = show_shine
	right_catchlight.visible = show_shine


func _apply_animation(delta: float) -> void:
	# Target transforms (smoothly interpolated for lifelike transitions)
	var root_pos := Vector3.ZERO
	var root_rot := Vector3.ZERO
	var body_pos := Vector3(0.0, 0.46, 0.0)
	var body_rot := Vector3.ZERO
	var head_rot := Vector3.ZERO
	var l_arm_rot := Vector3(0.0, 0.0, -0.20)
	var r_arm_rot := Vector3(0.0, 0.0, 0.20)
	var l_leg_rot := Vector3.ZERO
	var r_leg_rot := Vector3.ZERO
	var show_book := false
	var mouth_scale := Vector3(1.0, 0.45, 1.0)

	match current_state:
		AnimState.IDLE:
			var breath := sin(_t * 2.4)
			body_pos.y = 0.46 + breath * 0.018
			head_rot.z = sin(_t * 1.1) * 0.05
			head_rot.y = sin(_t * 0.7) * 0.08
			l_arm_rot.z = -0.20 - breath * 0.03
			r_arm_rot.z = 0.20 + breath * 0.03

		AnimState.WALK:
			var step := sin(_t * 11.5)
			var bounce := absf(sin(_t * 11.5))
			body_pos.y = 0.46 + bounce * 0.065
			body_rot.x = 0.10
			body_rot.z = step * 0.06
			head_rot.x = -0.06
			head_rot.z = -step * 0.04
			l_leg_rot.x = step * 0.75
			r_leg_rot.x = -step * 0.75
			l_arm_rot.x = -step * 0.65
			r_arm_rot.x = step * 0.65
			l_arm_rot.z = -0.24
			r_arm_rot.z = 0.24

		AnimState.SIT:
			var sway := sin(_t * 1.8)
			body_pos.y = 0.34 + sway * 0.01
			l_leg_rot.x = -1.35
			r_leg_rot.x = -1.35
			l_arm_rot = Vector3(-0.35, 0.0, -0.18)
			r_arm_rot = Vector3(-0.35, 0.0, 0.18)
			head_rot.z = sway * 0.04

		AnimState.READ:
			show_book = true
			var read_nod := sin(_t * 2.0)
			body_pos.y = 0.35 + read_nod * 0.008
			l_leg_rot.x = -1.30
			r_leg_rot.x = -1.30
			head_rot.x = 0.24 + read_nod * 0.035
			head_rot.y = sin(_t * 1.3) * 0.07
			l_arm_rot = Vector3(-0.88, -0.28, -0.12)
			r_arm_rot = Vector3(-0.88, 0.28, 0.12)

		AnimState.SLEEP:
			var slow_breath := sin(_t * 1.35)
			root_pos = Vector3(0.0, 0.28, 0.0)
			root_rot = Vector3(-1.48, 0.0, 0.06)
			body_pos.y = 0.44 + slow_breath * 0.016
			l_arm_rot = Vector3(-0.25, 0.0, -0.26)
			r_arm_rot = Vector3(-0.25, 0.0, 0.26)
			head_rot = Vector3(0.08, 0.18, 0.12)

		AnimState.TALK:
			var chatter := sin(_t * 9.5)
			var gesture := sin(_t * 4.2)
			body_pos.y = 0.46 + absf(chatter) * 0.025
			head_rot.x = chatter * 0.07
			head_rot.z = gesture * 0.08
			l_arm_rot = Vector3(-0.45 + gesture * 0.20, 0.0, -0.28)
			r_arm_rot = Vector3(-0.45 - gesture * 0.20, 0.0, 0.28)
			mouth_scale = Vector3(1.15, 0.45 + absf(chatter) * 0.95, 1.0)

		AnimState.THINK:
			var ponder := sin(_t * 1.6)
			body_pos.y = 0.46 + ponder * 0.012
			head_rot = Vector3(-0.08, 0.16, 0.16 + ponder * 0.04)
			l_arm_rot = Vector3(-0.15, 0.0, -0.22)
			r_arm_rot = Vector3(-0.92, 0.28, 0.24)

		AnimState.HAPPY:
			# 1-2 cute little celebratory hops with arms flared WIDE outside his head (zero clipping!)
			var hop_env := clampf(1.0 - maxf(0.0, _t - 0.85) * 1.8, 0.0, 1.0)
			var hop := absf(sin(_t * 7.2)) * hop_env
			var sway := sin(_t * 3.8)
			body_pos.y = 0.46 + hop * 0.13 + absf(sway) * 0.02
			body_rot.z = sway * 0.07
			head_rot = Vector3(-0.04, sway * 0.10, sway * 0.08)
			l_arm_rot = Vector3(0.24, 0.0, lerpf(-0.48, -1.92, hop_env) + sway * 0.14)
			r_arm_rot = Vector3(0.24, 0.0, lerpf(0.48, 1.92, hop_env) + sway * 0.14)
			l_leg_rot.x = -hop * 0.32
			r_leg_rot.x = -hop * 0.32
			mouth_scale = Vector3(1.30, 1.05, 1.0)

		AnimState.CURIOUS:
			var peek := sin(_t * 2.2)
			body_pos.y = 0.46 + peek * 0.012
			body_rot.x = 0.12
			head_rot = Vector3(-0.05, 0.0, -0.24 + peek * 0.04)
			l_arm_rot = Vector3(-0.25, 0.0, -0.28)
			r_arm_rot = Vector3(-0.25, 0.0, 0.28)

		AnimState.SLEEPY:
			var nod := sin(_t * 1.4)
			body_pos.y = 0.44 + nod * 0.012
			body_rot.x = 0.08
			head_rot = Vector3(0.18 + maxf(0.0, nod) * 0.14, 0.0, sin(_t * 0.8) * 0.08)
			l_arm_rot = Vector3(0.05, 0.0, -0.18)
			r_arm_rot = Vector3(0.05, 0.0, 0.18)

		AnimState.BROWSE_SHELF:
			var scan := sin(_t * 1.65)
			var shelf_bob := sin(_t * 3.3) * 0.012
			body_pos.y = 0.46 + shelf_bob
			body_rot.x = 0.08
			head_rot = Vector3(-0.14, scan * 0.28, scan * 0.06)
			l_arm_rot = Vector3(-0.20, 0.0, -0.24)
			r_arm_rot = Vector3(-1.18 + sin(_t * 3.3) * 0.08, -0.15 + scan * 0.42, 0.34)

		AnimState.PICK_BOOK:
			var pull := clampf(_t * 1.2, 0.0, 1.0)
			show_book = pull > 0.45
			body_pos.y = 0.46 + sin(pull * PI) * 0.04
			head_rot = Vector3(lerpf(-0.18, 0.12, pull), 0.0, 0.0)
			l_arm_rot = Vector3(lerpf(-1.25, -0.85, pull), -0.22, -0.28)
			r_arm_rot = Vector3(lerpf(-1.25, -0.85, pull), 0.22, 0.28)

		AnimState.CARRY_WALK:
			show_book = true
			var step := sin(_t * 10.5)
			var bounce := absf(sin(_t * 10.5))
			body_pos.y = 0.46 + bounce * 0.055
			body_rot.x = 0.08
			body_rot.z = step * 0.045
			head_rot.x = 0.06
			l_leg_rot.x = step * 0.70
			r_leg_rot.x = -step * 0.70
			l_arm_rot = Vector3(-0.85, -0.26, -0.14)
			r_arm_rot = Vector3(-0.85, 0.26, 0.14)

		AnimState.STRETCH:
			# Wide cozy V-stretch outward (hands stay cleanly outside his big chibi head!)
			var arch := sin(clampf(_t * 0.9, 0.0, PI))
			body_pos.y = 0.46 + arch * 0.05
			body_rot.x = -arch * 0.12
			head_rot = Vector3(-arch * 0.18, 0.0, sin(_t * 1.5) * 0.05)
			l_arm_rot = Vector3(0.18 * arch, 0.0, -0.24 - arch * 1.88)
			r_arm_rot = Vector3(0.18 * arch, 0.0, 0.24 + arch * 1.88)
			mouth_scale = Vector3(1.1, 0.45 + arch * 0.75, 1.0)

		AnimState.HUM:
			var beat := sin(_t * 4.4)
			var hop := absf(sin(_t * 4.4))
			body_pos.y = 0.46 + hop * 0.045
			body_rot.z = beat * 0.11
			head_rot = Vector3(hop * 0.08, beat * 0.14, -beat * 0.08)
			l_arm_rot = Vector3(-0.35 + beat * 0.22, 0.0, -0.34 - beat * 0.12)
			r_arm_rot = Vector3(-0.35 - beat * 0.22, 0.0, 0.34 - beat * 0.12)

		AnimState.WRITE:
			var scribble := sin(_t * 11.0)
			body_pos.y = 0.34 + sin(_t * 2.0) * 0.008
			body_rot.x = 0.14
			l_leg_rot.x = -1.35
			r_leg_rot.x = -1.35
			head_rot = Vector3(0.26, sin(_t * 1.4) * 0.08, 0.06)
			l_arm_rot = Vector3(-0.75, -0.15, -0.18)
			r_arm_rot = Vector3(-0.92 + scribble * 0.08, 0.18 + scribble * 0.12, 0.18)

		AnimState.HELD:
			# Surprised & dangling in mid-air with kicking legs and arms flailing WIDE outside his head!
			var kick := sin(_t * 20.0)
			var flail := sin(_t * 16.0)
			body_pos.y = 0.48 + sin(_t * 8.0) * 0.025
			body_rot = Vector3(0.10, 0.0, flail * 0.14)
			head_rot = Vector3(-0.12, flail * 0.16, -flail * 0.10)
			l_arm_rot = Vector3(0.22, 0.0, -1.75 + flail * 0.35)
			r_arm_rot = Vector3(0.22, 0.0, 1.75 + flail * 0.35)
			l_leg_rot = Vector3(kick * 0.95, 0.0, -0.14)
			r_leg_rot = Vector3(-kick * 0.95, 0.0, 0.14)
			mouth_scale = Vector3(1.15, 1.35, 1.0)

		AnimState.THROWN:
			var panic := sin(_t * 24.0)
			root_pos = Vector3(0.0, 0.22, 0.0)
			root_rot = Vector3(sin(_t * 9.0) * 0.35, 0.0, _t * 11.5)
			body_pos.y = 0.46
			l_arm_rot = Vector3(0.20, 0.0, -1.90 + panic * 0.25)
			r_arm_rot = Vector3(0.20, 0.0, 1.90 - panic * 0.25)
			l_leg_rot = Vector3(panic * 0.85, 0.0, -0.22)
			r_leg_rot = Vector3(-panic * 0.85, 0.0, 0.22)
			mouth_scale = Vector3(1.25, 1.45, 1.0)

		AnimState.DIZZY:
			var wobble := sin(_t * 5.2)
			var wobble_z := cos(_t * 5.2)
			body_pos.y = 0.35 + absf(wobble) * 0.015
			body_rot = Vector3(0.08 + wobble_z * 0.08, 0.0, wobble * 0.16)
			head_rot = Vector3(0.14 + wobble_z * 0.14, wobble * 0.25, wobble * 0.26)
			l_leg_rot.x = -1.20
			r_leg_rot.x = -1.20
			l_arm_rot = Vector3(-0.35, 0.0, -0.52 + wobble * 0.15)
			r_arm_rot = Vector3(-0.35, 0.0, 0.52 + wobble * 0.15)
			mouth_scale = Vector3(0.85, 0.75 + absf(wobble) * 0.35, 1.0)

		AnimState.CARRY_BOX:
			var step := sin(_t * 10.0)
			var bounce := absf(sin(_t * 10.0))
			body_pos.y = 0.46 + bounce * 0.055
			body_rot.x = 0.06
			body_rot.z = step * 0.05
			head_rot = Vector3(-0.04, sin(_t * 3.0) * 0.08, 0.0)
			l_leg_rot.x = step * 0.68
			r_leg_rot.x = -step * 0.68
			l_arm_rot = Vector3(-1.05, -0.24, -0.20)
			r_arm_rot = Vector3(-1.05, 0.24, 0.20)

		AnimState.SAD:
			var sigh := sin(_t * 1.4)
			body_pos.y = 0.43 + sigh * 0.012
			body_rot.x = 0.12
			head_rot = Vector3(0.24 + sigh * 0.03, 0.0, 0.08)
			l_arm_rot = Vector3(0.08, 0.0, -0.16)
			r_arm_rot = Vector3(0.08, 0.0, 0.16)
			mouth_scale = Vector3(0.75, 0.32, 1.0)

		AnimState.GRUMPY:
			# Mildly sulky / huffy with hands on hips / outward stance & turned head
			var huff := sin(_t * 3.0)
			body_pos.y = 0.46 + absf(huff) * 0.012
			body_rot = Vector3(-0.04, 0.12, huff * 0.03)
			head_rot = Vector3(0.08, -0.22, -0.08)
			l_arm_rot = Vector3(-0.42, 0.0, -0.46)
			r_arm_rot = Vector3(-0.42, 0.0, 0.46)
			mouth_scale = Vector3(0.92, 0.30, 1.0)

		AnimState.WAVE:
			# Clean outward one-handed wave beside his cheek (hand at x=+0.45, NEVER clips into his head!)
			var wag := sin(_t * 8.5)
			body_pos.y = 0.46 + absf(sin(_t * 3.0)) * 0.02
			body_rot.z = -0.05
			head_rot = Vector3(-0.04, 0.08, -0.10 + wag * 0.03)
			l_arm_rot = Vector3(-0.12, 0.0, -0.24)
			r_arm_rot = Vector3(0.32, 0.0, 1.98 + wag * 0.28)
			mouth_scale = Vector3(1.25, 0.95, 1.0)

		AnimState.CHUCKLE:
			# Adorable giggling / laughing with soft shoulder bounces (arms comfortably low at tummy)
			var giggle := sin(_t * 14.0)
			var bob := absf(sin(_t * 7.0))
			body_pos.y = 0.46 + bob * 0.038
			body_rot = Vector3(-0.05, 0.0, giggle * 0.05)
			head_rot = Vector3(-0.12 + bob * 0.08, 0.0, giggle * 0.07)
			l_arm_rot = Vector3(-0.62 + bob * 0.14, -0.18, -0.24)
			r_arm_rot = Vector3(-0.62 + bob * 0.14, 0.18, 0.24)
			mouth_scale = Vector3(1.30, 0.70 + bob * 0.65, 1.0)

		AnimState.NOD_LISTEN:
			var nod := sin(_t * 4.8)
			var gest := sin(_t * 2.7)
			body_pos.y = 0.46 + absf(nod) * 0.018
			body_rot.x = 0.06
			head_rot = Vector3(0.08 + nod * 0.12, gest * 0.10, gest * 0.05)
			l_arm_rot = Vector3(-0.48 + gest * 0.22, 0.0, -0.28)
			r_arm_rot = Vector3(-0.48 - gest * 0.22, 0.0, 0.28)
			mouth_scale = Vector3(1.12, 0.48 + absf(sin(_t * 8.5)) * 0.65, 1.0)

		AnimState.LOOK_AROUND:
			var sweep := sin(_t * 1.45)
			body_pos.y = 0.46 + sin(_t * 2.9) * 0.014
			body_rot = Vector3(0.10, sweep * 0.18, sweep * 0.05)
			head_rot = Vector3(-0.06, sweep * 0.46, -sweep * 0.10)
			l_arm_rot = Vector3(-0.20, 0.0, -0.28)
			r_arm_rot = Vector3(-0.20, 0.0, 0.28)

		AnimState.SHY_FIDGET:
			# Cute bashful toe-tap & shy sway (hands cleanly down by waist/tummy)
			var sway := sin(_t * 2.8)
			var tap := maxf(0.0, sin(_t * 6.5))
			body_pos.y = 0.45 + absf(sway) * 0.012
			body_rot = Vector3(0.05, sway * 0.14, sway * 0.06)
			head_rot = Vector3(0.14, -sway * 0.12, 0.16)
			l_arm_rot = Vector3(-0.45, -0.25, -0.18)
			r_arm_rot = Vector3(-0.45, 0.25, 0.18)
			r_leg_rot.x = -tap * 0.26
			mouth_scale = Vector3(0.82, 0.42, 1.0)

		AnimState.DAYDREAM:
			var drift := sin(_t * 1.2)
			body_pos.y = 0.46 + sin(_t * 2.0) * 0.018
			body_rot = Vector3(-0.06, drift * 0.10, drift * 0.07)
			head_rot = Vector3(-0.24 + sin(_t * 0.9) * 0.05, drift * 0.22, drift * 0.12)
			l_arm_rot = Vector3(-0.14, 0.0, -0.32 - drift * 0.08)
			r_arm_rot = Vector3(-0.14, 0.0, 0.32 + drift * 0.08)

	var k := clampf(delta * 12.0, 0.0, 1.0)
	rig_root.position = rig_root.position.lerp(root_pos, k)
	rig_root.rotation.x = lerp_angle(rig_root.rotation.x, root_rot.x, k)
	rig_root.rotation.z = lerp_angle(rig_root.rotation.z, root_rot.z, k)
	body_pivot.position = body_pivot.position.lerp(body_pos, k)
	body_pivot.rotation = body_pivot.rotation.lerp(body_rot, k)
	head_pivot.rotation = head_pivot.rotation.lerp(head_rot, k)
	left_arm.rotation = left_arm.rotation.lerp(l_arm_rot, k)
	right_arm.rotation = right_arm.rotation.lerp(r_arm_rot, k)
	left_leg.rotation = left_leg.rotation.lerp(l_leg_rot, k)
	right_leg.rotation = right_leg.rotation.lerp(r_leg_rot, k)
	mouth_mesh.scale = mouth_mesh.scale.lerp(mouth_scale, k)
	held_book.visible = show_book

	# Cute bouncy hair tuft lag
	hair_tuft.rotation.z = sin(_t * 4.0) * 0.14 - body_rot.z * 0.8


func _make_toon_mat(col: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.diffuse_mode = BaseMaterial3D.DIFFUSE_TOON
	m.roughness = 1.0
	m.metallic = 0.0
	m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	return m


func _add_part(parent: Node3D, mesh: Mesh, mat: Material, pos: Vector3, scale_v: Vector3 = Vector3.ONE, rot_v: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.scale = scale_v
	mi.rotation = rot_v
	parent.add_child(mi)
	return mi


func _build_chibi_rig() -> void:
	# Warm cozy materials matching the 2D room palette
	var mat_skin := _make_toon_mat(Color("#f7d6bc"))
	var mat_blush := _make_toon_mat(Color("#e88c78"))
	var mat_hair := _make_toon_mat(Color("#473028"))
	var mat_sweater := _make_toon_mat(Color("#6f9974")) # Cozy sage sweater
	var mat_scarf := _make_toon_mat(Color("#d97354"))   # Warm terracotta scarf/collar
	var mat_pants := _make_toon_mat(Color("#4a3a36"))
	var mat_shoes := _make_toon_mat(Color("#7a4c38"))
	var mat_eye := _make_toon_mat(Color("#2b1e1c"))
	var mat_white := _make_toon_mat(Color("#fff8eb"))
	var mat_book_cover := _make_toon_mat(Color("#c45c47"))
	var mat_book_pages := _make_toon_mat(Color("#f6eedc"))

	rig_root = Node3D.new()
	add_child(rig_root)

	body_pivot = Node3D.new()
	body_pivot.position = Vector3(0.0, 0.46, 0.0)
	rig_root.add_child(body_pivot)

	# Torso (cozy rounded chibi sweater)
	var torso_mesh := CapsuleMesh.new()
	torso_mesh.radius = 0.21
	torso_mesh.height = 0.50
	_add_part(body_pivot, torso_mesh, mat_sweater, Vector3(0.0, 0.06, 0.0), Vector3(1.05, 0.92, 0.92))

	# Cozy scarf ring around neck
	var scarf_mesh := TorusMesh.new()
	scarf_mesh.inner_radius = 0.12
	scarf_mesh.outer_radius = 0.22
	_add_part(body_pivot, scarf_mesh, mat_scarf, Vector3(0.0, 0.26, 0.0), Vector3(1.0, 0.72, 1.0))

	# Head pivot (big adorable chibi head!)
	head_pivot = Node3D.new()
	head_pivot.position = Vector3(0.0, 0.30, 0.0)
	body_pivot.add_child(head_pivot)

	var head_sphere := SphereMesh.new()
	head_sphere.radius = 0.36
	head_sphere.height = 0.72
	_add_part(head_pivot, head_sphere, mat_skin, Vector3(0.0, 0.30, 0.0), Vector3(1.08, 0.96, 1.0))

	# Little ears
	var ear_sphere := SphereMesh.new()
	ear_sphere.radius = 0.075
	ear_sphere.height = 0.15
	_add_part(head_pivot, ear_sphere, mat_skin, Vector3(-0.37, 0.28, -0.02))
	_add_part(head_pivot, ear_sphere, mat_skin, Vector3(0.37, 0.28, -0.02))

	# Hair dome + cozy bangs
	var hair_sphere := SphereMesh.new()
	hair_sphere.radius = 0.38
	hair_sphere.height = 0.76
	_add_part(head_pivot, hair_sphere, mat_hair, Vector3(0.0, 0.35, -0.05), Vector3(1.10, 0.98, 1.04))

	# Side hair puffs & front bangs
	var bang_sphere := SphereMesh.new()
	bang_sphere.radius = 0.14
	bang_sphere.height = 0.28
	_add_part(head_pivot, bang_sphere, mat_hair, Vector3(-0.22, 0.44, 0.22), Vector3(1.1, 0.85, 0.75))
	_add_part(head_pivot, bang_sphere, mat_hair, Vector3(0.0, 0.48, 0.26), Vector3(1.3, 0.75, 0.75))
	_add_part(head_pivot, bang_sphere, mat_hair, Vector3(0.22, 0.44, 0.22), Vector3(1.1, 0.85, 0.75))
	_add_part(head_pivot, bang_sphere, mat_hair, Vector3(-0.34, 0.25, 0.08), Vector3(0.75, 1.25, 0.85))
	_add_part(head_pivot, bang_sphere, mat_hair, Vector3(0.34, 0.25, 0.08), Vector3(0.75, 1.25, 0.85))

	# Cute bouncy hair tuft (ahoge) on top
	hair_tuft = Node3D.new()
	hair_tuft.position = Vector3(0.0, 0.69, 0.02)
	head_pivot.add_child(hair_tuft)
	var tuft_mesh := CapsuleMesh.new()
	tuft_mesh.radius = 0.045
	tuft_mesh.height = 0.18
	_add_part(hair_tuft, tuft_mesh, mat_hair, Vector3(0.03, 0.07, 0.0), Vector3.ONE, Vector3(0.0, 0.0, -0.45))

	# Expressive eyes + catchlights
	var eye_mesh := SphereMesh.new()
	eye_mesh.radius = 0.055
	eye_mesh.height = 0.13
	left_eye = _add_part(head_pivot, eye_mesh, mat_eye, Vector3(-0.14, 0.27, 0.33), Vector3(0.95, 1.0, 0.55))
	right_eye = _add_part(head_pivot, eye_mesh, mat_eye, Vector3(0.14, 0.27, 0.33), Vector3(0.95, 1.0, 0.55))

	var shine_mesh := SphereMesh.new()
	shine_mesh.radius = 0.022
	shine_mesh.height = 0.044
	left_catchlight = _add_part(head_pivot, shine_mesh, mat_white, Vector3(-0.125, 0.30, 0.365))
	right_catchlight = _add_part(head_pivot, shine_mesh, mat_white, Vector3(0.155, 0.30, 0.365))

	# Rosy cheeks
	var blush_mesh := SphereMesh.new()
	blush_mesh.radius = 0.055
	blush_mesh.height = 0.07
	_add_part(head_pivot, blush_mesh, mat_blush, Vector3(-0.23, 0.20, 0.30), Vector3(1.15, 0.65, 0.4))
	_add_part(head_pivot, blush_mesh, mat_blush, Vector3(0.23, 0.20, 0.30), Vector3(1.15, 0.65, 0.4))

	# Cute little mouth
	var m_mesh := SphereMesh.new()
	m_mesh.radius = 0.038
	m_mesh.height = 0.06
	mouth_mesh = _add_part(head_pivot, m_mesh, mat_eye, Vector3(0.0, 0.17, 0.345), Vector3(1.0, 0.45, 0.5))

	# Arms
	var arm_mesh := CapsuleMesh.new()
	arm_mesh.radius = 0.068
	arm_mesh.height = 0.28
	var hand_mesh := SphereMesh.new()
	hand_mesh.radius = 0.062
	hand_mesh.height = 0.124

	left_arm = Node3D.new()
	left_arm.position = Vector3(-0.23, 0.20, 0.0)
	body_pivot.add_child(left_arm)
	_add_part(left_arm, arm_mesh, mat_sweater, Vector3(0.0, -0.11, 0.0))
	_add_part(left_arm, hand_mesh, mat_skin, Vector3(0.0, -0.23, 0.0))

	right_arm = Node3D.new()
	right_arm.position = Vector3(0.23, 0.20, 0.0)
	body_pivot.add_child(right_arm)
	_add_part(right_arm, arm_mesh, mat_sweater, Vector3(0.0, -0.11, 0.0))
	_add_part(right_arm, hand_mesh, mat_skin, Vector3(0.0, -0.23, 0.0))

	# Legs & tiny shoes
	var leg_mesh := CapsuleMesh.new()
	leg_mesh.radius = 0.075
	leg_mesh.height = 0.26
	var shoe_mesh := BoxMesh.new()
	shoe_mesh.size = Vector3(0.14, 0.09, 0.20)

	left_leg = Node3D.new()
	left_leg.position = Vector3(-0.10, -0.15, 0.0)
	body_pivot.add_child(left_leg)
	_add_part(left_leg, leg_mesh, mat_pants, Vector3(0.0, -0.11, 0.0))
	_add_part(left_leg, shoe_mesh, mat_shoes, Vector3(0.0, -0.23, 0.03))

	right_leg = Node3D.new()
	right_leg.position = Vector3(0.10, -0.15, 0.0)
	body_pivot.add_child(right_leg)
	_add_part(right_leg, leg_mesh, mat_pants, Vector3(0.0, -0.11, 0.0))
	_add_part(right_leg, shoe_mesh, mat_shoes, Vector3(0.0, -0.23, 0.03))

	# Open tiny book prop (shown when reading)
	held_book = Node3D.new()
	held_book.position = Vector3(0.0, 0.08, 0.34)
	held_book.rotation = Vector3(-0.45, 0.0, 0.0)
	held_book.visible = false
	body_pivot.add_child(held_book)

	var cover_box := BoxMesh.new()
	cover_box.size = Vector3(0.19, 0.025, 0.24)
	var page_box := BoxMesh.new()
	page_box.size = Vector3(0.17, 0.025, 0.21)
	_add_part(held_book, cover_box, mat_book_cover, Vector3(-0.09, 0.0, 0.0), Vector3.ONE, Vector3(0.0, 0.0, 0.22))
	_add_part(held_book, cover_box, mat_book_cover, Vector3(0.09, 0.0, 0.0), Vector3.ONE, Vector3(0.0, 0.0, -0.22))
	_add_part(held_book, page_box, mat_book_pages, Vector3(-0.085, 0.018, 0.0), Vector3.ONE, Vector3(0.0, 0.0, 0.22))
	_add_part(held_book, page_box, mat_book_pages, Vector3(0.085, 0.018, 0.0), Vector3.ONE, Vector3(0.0, 0.0, -0.22))
