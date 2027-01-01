extends Node2D

## Main Room & Companion Coordinator:
## - Riko is 100% autonomous (zero manual movement controls).
## - Cozy floating WhisperPill at bottom-center replaces a plain chat bar.
## - Press Enter: your message literally arcs into his room as a sparkling parchment
##   bubble straight to Riko; he catches it with a chime, turns toward you, and
##   replies inside a bouncy in-world speech bubble floating right over his head!

@onready var riko: RikoController = $WorldYSort/Riko
@onready var bookshelf_visual: BookshelfVisual = $WorldYSort/Bookshelf/BookshelfVisual
@onready var day_night: DayNightCycle = $DayNightCycle
@onready var room_tint: CanvasModulate = $RoomTint
@onready var camera: Camera2D = $Camera2D
@onready var brain: BrainClient = $BrainClient
@onready var chirp: ChirpSynth = $ChirpSynth
@onready var autonomy: RikoAutonomy = $RikoAutonomy

@onready var lamp_glow_1: Sprite2D = $LightingLayer/LampGlow1
@onready var lamp_glow_2: Sprite2D = $LightingLayer/LampGlow2

@onready var top_status: MarginContainer = $HUD/TopStatus
@onready var status_label: Label = $HUD/TopStatus/StatusLabel
@onready var day_label: Label = $HUD/DayBadge/DayLabel
@onready var pause_button: Button = $HUD/PauseButton
@onready var update_pill: PanelContainer = $HUD/UpdatePill
@onready var update_label: Label = $HUD/UpdatePill/HBox/UpdateLabel
@onready var update_restart_btn: Button = $HUD/UpdatePill/HBox/RestartButton
@onready var update_dismiss_btn: Button = $HUD/UpdatePill/HBox/DismissButton
@onready var bubble_fx: MessageBubbleFX = $HUD/BubbleFX
@onready var speech_bubble: RikoSpeechBubble = $HUD/RikoSpeechBubble
@onready var whisper_pill: PanelContainer = $HUD/WhisperPill
@onready var chat_input: LineEdit = $HUD/WhisperPill/HBox/ChatInput
@onready var send_button: Button = $HUD/WhisperPill/HBox/SendButton

var _flicker_t: float = 0.0
var _brain_status_text: String = "Brain: Waking up..."
var _status_toast_text: String = ""
var _status_toast_timer: float = 0.0
var _riko_state_text: String = "Chilling"
var _companion_name: String = "Riko"
var _day_number: int = 1
var _setup_status := ""
var _setup_retry := false
var _brain_online: bool = false
var _ollama_connected: bool = false
var _update_dismissed: bool = false

const FUNNY_BRAIN_STATES := {
	Riko3DAnimator.AnimState.IDLE: "Dozing off",
	Riko3DAnimator.AnimState.WALK: "Wandering thoughts",
	Riko3DAnimator.AnimState.SIT: "Vibe check",
	Riko3DAnimator.AnimState.READ: "Absorbing lore",
	Riko3DAnimator.AnimState.SLEEP: "Dreaming in 8-bit",
	Riko3DAnimator.AnimState.TALK: "Yapping happily",
	Riko3DAnimator.AnimState.THINK: "Thinking deep...",
	Riko3DAnimator.AnimState.HAPPY: "Full of sparkles",
	Riko3DAnimator.AnimState.CURIOUS: "Brain cells firing",
	Riko3DAnimator.AnimState.SLEEPY: "Low battery mode",
	Riko3DAnimator.AnimState.BROWSE_SHELF: "Judging book covers",
	Riko3DAnimator.AnimState.PICK_BOOK: "Found a good one",
	Riko3DAnimator.AnimState.CARRY_WALK: "Precious cargo",
	Riko3DAnimator.AnimState.STRETCH: "Rebooting spine",
	Riko3DAnimator.AnimState.HUM: "Elevator music",
	Riko3DAnimator.AnimState.WRITE: "Doodling genius",
	Riko3DAnimator.AnimState.HELD: "Aaaah! Gravity?!",
	Riko3DAnimator.AnimState.THROWN: "Wheeeeee!!",
	Riko3DAnimator.AnimState.DIZZY: "Seeing pixel stars",
	Riko3DAnimator.AnimState.CARRY_BOX: "Special delivery!",
	Riko3DAnimator.AnimState.SAD: "In his feelings",
	Riko3DAnimator.AnimState.GRUMPY: "Slightly sulking",
	Riko3DAnimator.AnimState.WAVE: "Waving hello",
	Riko3DAnimator.AnimState.CHUCKLE: "Giggling to himself",
	Riko3DAnimator.AnimState.NOD_LISTEN: "Nodding along",
	Riko3DAnimator.AnimState.LOOK_AROUND: "Scanning the room",
	Riko3DAnimator.AnimState.SHY_FIDGET: "Being a bit bashful",
	Riko3DAnimator.AnimState.DAYDREAM: "Lost in daydreams",
}

# Book hover card, clickable bookshelf library button, doorstep parcel/stack prop, & playful grab/throw state
const BookHoverCardScript = preload("res://scripts/book_hover_card.gd")
var _book_hover_card: PanelContainer
var _library_popup: PanelContainer
var _library_count_label: Label
var _door_parcel: Node2D
var _door_parcel_is_stack: bool = false
var _delivery_queue: Array[Dictionary] = []
var _delivery_settle_timer: float = 0.0
var _delivery_max_wait: float = 0.0
var _window_focused: bool = true
var _is_grabbing_riko: bool = false
var _grab_prev_activity: String = ""
var _interact_react_cooldown: float = 0.0

# Dialogue & flying-bubble synchronization state
var _bubble_in_flight: bool = false
var _has_queued_reply: bool = false
var _queued_reply_text: String = ""
var _queued_reply_emotion: String = "talk"

var _full_reply: String = ""
var _shown_chars: int = 0
var _char_timer: float = 0.0
var _char_interval: float = 0.016
var _active_emotion: String = "talk"
var _is_typing_reply: bool = false
var _post_chat_timer: float = 0.0
var _health_poll_timer: float = 0.0
var _book_sync_timer: float = 0.0
var _read_tick_timer: float = 0.0
var _pill_tween: Tween

# Clean Recording Mode (F2 toggles clean UI + cinematic follow; F3 cycles crisp integer zoom; F4 toggles Safe Mode)
var _recording_mode: bool = false
var _private_safe_mode: bool = false
var _camera_zoom_idx: int = 0 # 0 = Full Room (3x), 1 = Cozy Close-up (4x), 2 = Tight Shorts Follow (5x)
const CAMERA_ZOOMS := [3.0, 4.0, 5.0]
const ROOM_CENTER := Vector2(240.0, 128.0)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_window_focused = false
		Engine.max_fps = 8
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN:
		_window_focused = true
		Engine.max_fps = 30
		# Give the user a cozy breathing beat after closing File Explorer so they actually watch the delivery!
		if not _delivery_queue.is_empty():
			_delivery_settle_timer = maxf(_delivery_settle_timer, 2.2)
			_delivery_max_wait = maxf(_delivery_max_wait, 3.2)


func _is_quiet_book_imports() -> bool:
	if has_node("Launcher") and $Launcher.has_method("is_quiet_book_imports"):
		return bool($Launcher.is_quiet_book_imports())
	return false


func _ready() -> void:
	riko.state_changed.connect(_on_riko_state_changed)
	riko.physical_landed.connect(_on_riko_physical_landed)
	riko.physical_recovered.connect(_on_riko_physical_recovered)
	day_night.phase_changed.connect(func(_p, _i): _update_day_badge())
	autonomy.setup(riko)
	autonomy.needs_updated.connect(func(n): brain.save_state({"needs": n, "time_of_day": day_night.time_of_day}))
	autonomy.delivery_parcel_on_porch.connect(_set_door_parcel_visible)
	autonomy.delivery_unboxed.connect(_on_delivery_unboxed)

	brain.health_updated.connect(_on_brain_health)
	brain.setup_changed.connect(_on_setup_changed)
	brain.reply_received.connect(_on_brain_reply)
	brain.request_failed.connect(_on_brain_error)
	brain.state_loaded.connect(_on_state_loaded)
	brain.book_ingested.connect(_on_book_ingested)
	brain.book_ingest_failed.connect(_on_book_ingest_failed)
	brain.books_updated.connect(_on_books_updated)
	brain.book_deliveries_arrived.connect(_on_book_deliveries_arrived)
	brain.book_indexing_updated.connect(_on_book_indexing_updated)
	brain.spontaneous_reaction.connect(_on_spontaneous_reaction)
	brain.reading_progressed.connect(_on_reading_progressed)
	brain.update_status_changed.connect(_on_update_status_changed)
	brain.update_apply_started.connect(func(): get_tree().quit())

	# Rich parchment hover card for inspecting any book spine on the bookshelf
	_book_hover_card = BookHoverCardScript.new()
	_book_hover_card.set_base_url(brain.base_url)
	$HUD.add_child(_book_hover_card)
	_build_library_popup()

	# Cozy wrapped delivery parcel by the front doorway (visible when doorbell rings!)
	_door_parcel = Node2D.new()
	_door_parcel.position = Vector2(238, 198)
	_door_parcel.visible = false
	_door_parcel.draw.connect(_draw_door_parcel)
	$WorldYSort.add_child(_door_parcel)

	update_restart_btn.pressed.connect(func():
		update_restart_btn.disabled = true
		update_label.text = "Saving & restarting..."
		brain.save_state({
			"room_saved": true,
			"needs": autonomy.get_needs_dict(),
			"time_of_day": day_night.time_of_day,
			"room_position": [riko.position.x, riko.position.y],
		})
		get_tree().create_timer(0.25).timeout.connect(func(): brain.apply_update())
	)
	update_dismiss_btn.pressed.connect(func():
		_update_dismissed = true
		update_pill.visible = false
	)
	if is_instance_valid(pause_button):
		pause_button.pressed.connect(func():
			if has_node("Launcher"):
				$Launcher.open_pause()
		)

	bubble_fx.bubble_arrived.connect(_on_message_bubble_arrived)
	get_window().files_dropped.connect(_on_files_dropped)

	# Soft bouncy hover/focus feel on the floating WhisperPill (never interrupts Riko!)
	chat_input.focus_entered.connect(func(): _animate_pill_scale(Vector2(1.03, 1.03), 1.0))
	chat_input.focus_exited.connect(func(): _animate_pill_scale(Vector2.ONE, 0.52 if _recording_mode else 0.94))
	chat_input.text_submitted.connect(_on_chat_submitted)
	send_button.pressed.connect(func(): _on_chat_submitted(chat_input.text))

	whisper_pill.pivot_offset = Vector2(225.0, 24.0)
	whisper_pill.modulate.a = 0.94

	_update_status_bar()
	_update_day_badge()
	# Give our auto-launched silent brain ~0.75s to bind port 8765 before the first health check
	get_tree().create_timer(0.75).timeout.connect(func(): brain.check_health())
	_check_cli_screenshot()


func _world_to_screen(world_pos: Vector2) -> Vector2:
	return get_viewport().get_canvas_transform() * world_pos


func _get_riko_head_screen_pos() -> Vector2:
	return _world_to_screen(riko.global_position + Vector2(0.0, -24.0))


func _animate_pill_scale(target_scale: Vector2, target_alpha: float) -> void:
	if _pill_tween and _pill_tween.is_valid():
		_pill_tween.kill()
	_pill_tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_pill_tween.tween_property(whisper_pill, "scale", target_scale, 0.2)
	_pill_tween.tween_property(whisper_pill, "modulate:a", target_alpha, 0.18)


func _check_cli_screenshot() -> void:
	var wait_frames := 3
	var out_path := ""
	var demo_bubble := ""
	var demo_time := -1.0
	var record_mode := ""
	var record_dir := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--screenshot="):
			out_path = arg.trim_prefix("--screenshot=")
		elif arg.begins_with("--wait-frames="):
			wait_frames = int(arg.trim_prefix("--wait-frames="))
		elif arg.begins_with("--demo-bubble="):
			demo_bubble = arg.trim_prefix("--demo-bubble=")
		elif arg.begins_with("--demo-time="):
			demo_time = float(arg.trim_prefix("--demo-time="))
		elif arg.begins_with("--record-demo="):
			record_mode = arg.trim_prefix("--record-demo=")
		elif arg.begins_with("--record-dir="):
			record_dir = arg.trim_prefix("--record-dir=")

	if record_mode != "" and record_dir != "":
		await _run_gif_capture(record_mode, record_dir)
		get_tree().quit()
		return

	if out_path != "":
		if demo_time >= 0.0:
			day_night.set_time_of_day(demo_time)
		if demo_bubble != "":
			speech_bubble.show_full_text_immediately(demo_bubble)
		for _i in range(wait_frames):
			await get_tree().process_frame
		if demo_time >= 0.0:
			day_night.set_time_of_day(demo_time)
		await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		img.save_png(out_path)
		print("UNIFIED_CHECK brain_online=", _brain_online, " status=", _brain_status_text, " day=", _day_number, " phase=", day_night.get_phase_name())
		get_tree().quit()
		return


func _run_gif_capture(mode: String, out_dir: String) -> void:
	# Hide debug chrome for clean promotional captures while keeping the Day badge!
	top_status.visible = false
	brain.auto_manage_backend = false
	var frame_idx := 0

	if mode == "chat":
		day_night.set_time_of_day(0.32)
		bookshelf_visual.set_books([
			{"title": "The Hobbit", "status": "reading", "progress_pct": 50},
			{"title": "Dune", "status": "unread", "progress_pct": 0},
		])
		var prompt := "hey riko!"
		var reply := "oh hey! was just chilling in my room—what's up?"
		for step in range(88):
			# Step 6..18: type "hey riko!" into the floating Whisper Pill
			if step >= 6 and step <= 18:
				var chars := mini(prompt.length(), step - 5)
				chat_input.text = prompt.substr(0, chars)
			# Step 20: launch flying note bubble into his room!
			elif step == 20:
				chat_input.clear()
				_bubble_in_flight = true
				_has_queued_reply = true
				_queued_reply_text = reply
				_queued_reply_emotion = "happy"
				var pill_rect := whisper_pill.get_global_rect()
				var launch_pos := pill_rect.position + Vector2(pill_rect.size.x * 0.5, 4.0)
				bubble_fx.launch_message_bubble(prompt, launch_pos, _get_riko_head_screen_pos)

			for _f in range(3):
				await get_tree().process_frame
			await RenderingServer.frame_post_draw
			var img := get_viewport().get_texture().get_image()
			img.resize(720, 405, Image.INTERPOLATE_BILINEAR)
			img.save_png(out_dir.path_join("f_%03d.png" % frame_idx))
			frame_idx += 1

	elif mode == "world":
		bookshelf_visual.set_books([
			{"title": "Starlight Fox", "status": "unread", "progress_pct": 0},
			{"title": "The Hobbit", "status": "reading", "progress_pct": 50},
			{"title": "Dune", "status": "finished", "progress_pct": 100},
		])
		for step in range(96):
			# Smooth sweep from Morning (0.14) -> Day (0.38) -> Golden Evening (0.63) -> Starry Night (0.88)
			var tod := lerpf(0.14, 0.90, float(step) / 95.0)
			day_night.set_time_of_day(tod)
			for _f in range(3):
				await get_tree().process_frame
			await RenderingServer.frame_post_draw
			var img := get_viewport().get_texture().get_image()
			img.resize(720, 405, Image.INTERPOLATE_BILINEAR)
			img.save_png(out_dir.path_join("f_%03d.png" % frame_idx))
			frame_idx += 1


func _process(delta: float) -> void:
	# Cozy warm lamp glow + Day/Night room ambient lighting
	_flicker_t += delta
	var pulse := 0.88 + sin(_flicker_t * 2.1) * 0.06 + sin(_flicker_t * 5.3) * 0.03
	var lamp_power := day_night.get_lamp_intensity()
	lamp_glow_1.modulate.a = pulse * lamp_power
	lamp_glow_2.modulate.a = (pulse + 0.04) * lamp_power * 1.08
	room_tint.color = day_night.get_room_ambient_tint()
	autonomy.is_nighttime = day_night.is_nighttime()

	# Smooth cinematic camera framing
	var target_zoom: float = CAMERA_ZOOMS[_camera_zoom_idx]
	camera.zoom = camera.zoom.lerp(Vector2(target_zoom, target_zoom), clampf(delta * 5.0, 0.0, 1.0))
	if _recording_mode or _camera_zoom_idx > 0:
		var follow_pos := riko.global_position + Vector2(0.0, -8.0)
		follow_pos.x = clampf(follow_pos.x, 150.0, 330.0)
		follow_pos.y = clampf(follow_pos.y, 100.0, 180.0)
		camera.position = camera.position.lerp(follow_pos, clampf(delta * 4.5, 0.0, 1.0))
	else:
		camera.position = camera.position.lerp(ROOM_CENTER, clampf(delta * 4.5, 0.0, 1.0))

	# Keep Riko's in-world speech bubble rock-steady above his head
	if speech_bubble.visible:
		speech_bubble.update_anchor(_get_riko_head_screen_pos(), get_viewport_rect().size, delta)

	# Faster polling while auto-started brain is booting (1.5s), then relaxed 6s checks
	_health_poll_timer += delta
	var poll_interval := 1.0 if not _brain_online or _setup_status != "" else 6.0
	if _health_poll_timer >= poll_interval:
		_health_poll_timer = 0.0
		if not brain.is_busy:
			brain.check_health()

	_book_sync_timer += delta
	if _book_sync_timer >= 4.0:
		_book_sync_timer = 0.0
		brain.fetch_books(_private_safe_mode)

	if _interact_react_cooldown > 0.0:
		_interact_react_cooldown = maxf(0.0, _interact_react_cooldown - delta)

	# Process queued book deliveries cleanly as either 1 book OR 1 combined stack (never rings repeatedly!)
	# Waits until the window is back in focus + gives a natural breathing pause so you actually see Riko's reaction.
	if not _delivery_queue.is_empty():
		if _is_quiet_book_imports():
			_delivery_queue.clear()
			_delivery_settle_timer = 0.0
			_delivery_max_wait = 0.0
			brain.fetch_books(_private_safe_mode)
		elif _window_focused:
			if _delivery_settle_timer > 0.0:
				_delivery_settle_timer = maxf(0.0, _delivery_settle_timer - delta)
			if _delivery_max_wait > 0.0:
				_delivery_max_wait = maxf(0.0, _delivery_max_wait - delta)
			var settled := (_delivery_settle_timer <= 0.0 or _delivery_max_wait <= 0.0)
			if settled and not autonomy.is_in_delivery() and not brain.is_busy and not _is_typing_reply and not _bubble_in_flight and not riko.is_physically_interacting():
				var batch: Array[Dictionary] = _delivery_queue.duplicate()
				_delivery_queue.clear()
				_delivery_settle_timer = 0.0
				_delivery_max_wait = 0.0
				var is_stack := batch.size() > 1
				chirp.play_doorbell()
				if is_stack:
					_show_status_toast("Ding-dong! A stack of books arrived at the door!", 4.5)
				else:
					_show_status_toast("Ding-dong! A package arrived at the door...", 4.0)
				autonomy.start_book_delivery(batch[0], bookshelf_visual.has_reading_books(), is_stack)

	# Live hover detection: Riko grab outline + individual book spine hover card!
	var screen_mouse := get_viewport().get_mouse_position()
	var world_mouse := get_global_mouse_position()
	var over_pill := whisper_pill.visible and whisper_pill.get_global_rect().has_point(screen_mouse)
	var over_library_popup := is_instance_valid(_library_popup) and _library_popup.visible and _library_popup.get_global_rect().has_point(screen_mouse)

	if _is_grabbing_riko:
		riko.update_grab(world_mouse, delta)
		_book_hover_card.hide_card()
	elif not over_pill and not over_library_popup and not _recording_mode:
		var over_riko := riko.is_point_on_riko(world_mouse) and not brain.is_busy and not _bubble_in_flight
		riko.set_hovered(over_riko)
		if over_riko:
			_book_hover_card.hide_card()
		else:
			var hovered_book := bookshelf_visual.update_hover(world_mouse)
			if not hovered_book.is_empty() and not (is_instance_valid(_library_popup) and _library_popup.visible):
				_book_hover_card.show_book(hovered_book, screen_mouse, get_viewport_rect().size)
			else:
				_book_hover_card.hide_card()
	else:
		riko.set_hovered(false)
		bookshelf_visual.update_hover(Vector2(-9999, -9999))
		_book_hover_card.hide_card()

	# Real gradual reading: whenever Riko is actively sitting/standing and reading,
	# advance his progress through an unread/in-progress book on his shelf!
	if riko.animator_3d.current_state == Riko3DAnimator.AnimState.READ and not riko.is_walking() and bookshelf_visual.has_unfinished_books():
		_read_tick_timer += delta
		if _read_tick_timer >= 5.5:
			_read_tick_timer = 0.0
			brain.send_read_tick()
	else:
		_read_tick_timer = 0.0

	# Temporary status toast countdown (e.g. bookshelf updates)
	if _status_toast_timer > 0.0:
		_status_toast_timer -= delta
		if _status_toast_timer <= 0.0:
			_status_toast_text = ""
			_update_status_bar()

	# Letter-by-letter reveal via visible_characters (zero box resizing or shaking!)
	if _is_typing_reply:
		_char_timer += delta
		while _char_timer >= _char_interval and _shown_chars < _full_reply.length():
			_char_timer -= _char_interval
			var ch := _full_reply[_shown_chars]
			_shown_chars += 1
			speech_bubble.set_revealed_chars(_shown_chars)
			if _shown_chars % 2 == 1:
				chirp.play_letter_chirp(ch, _active_emotion)

		if _shown_chars >= _full_reply.length():
			_is_typing_reply = false
			_post_chat_timer = _calc_page_wait_time()
	elif _post_chat_timer > 0.0 and not brain.is_busy and not _bubble_in_flight:
		_post_chat_timer -= delta
		if _post_chat_timer <= 0.0:
			if speech_bubble.has_more_pages():
				var next_page := speech_bubble.advance_page()
				if next_page != "":
					_full_reply = next_page
					_shown_chars = 0
					_char_timer = 0.0
					_is_typing_reply = true
					chirp.play_notice_chirp()
			else:
				speech_bubble.hide_bubble()
				if not autonomy.is_in_delivery() and not riko.is_physically_interacting():
					riko.finish_conversation()
					autonomy.resume_from_chat()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_F2:
			_toggle_recording_mode()
			return
		elif event.keycode == KEY_F3:
			_camera_zoom_idx = (_camera_zoom_idx + 1) % CAMERA_ZOOMS.size()
			_update_status_bar()
			return
		elif event.keycode == KEY_F4:
			_private_safe_mode = not _private_safe_mode
			_update_status_bar()
			return
		elif event.keycode == KEY_F5:
			day_night.advance_phase_preview()
			return
		elif event.keycode == KEY_ESCAPE:
			_hide_library_popup()
			if chat_input.has_focus():
				chat_input.release_focus()
			if not brain.is_busy and not _is_typing_reply and not _bubble_in_flight:
				speech_bubble.hide_bubble()
				_post_chat_timer = 0.0
				riko.finish_conversation()
				autonomy.resume_from_chat()
			return
		# Just start typing anywhere to wake the floating WhisperPill!
		elif not chat_input.has_focus() and chat_input.editable and event.unicode >= 32 and not event.ctrl_pressed and not event.alt_pressed:
			chat_input.grab_focus()
			chat_input.text += char(event.unicode)
			chat_input.caret_column = chat_input.text.length()
			return

	# Mouse press/release: playful pick-up/carry/throw on Riko OR click-to-advance dialogue
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		var screen_mouse := get_viewport().get_mouse_position()
		var world_mouse := get_global_mouse_position()

		if not event.pressed:
			if _is_grabbing_riko:
				_is_grabbing_riko = false
				var kind := riko.release_grab(autonomy.find_nearest_valid_floor_pos)
				if kind == "thrown":
					chirp.play_throw_whoosh()
			return

		if whisper_pill.get_global_rect().has_point(screen_mouse):
			_hide_library_popup()
			return
		if is_instance_valid(pause_button) and pause_button.visible and pause_button.get_global_rect().has_point(screen_mouse):
			_hide_library_popup()
			return
		if is_instance_valid(_library_popup) and _library_popup.visible and _library_popup.get_global_rect().has_point(screen_mouse):
			return

		if _is_typing_reply:
			_hide_library_popup()
			_shown_chars = _full_reply.length()
			speech_bubble.set_revealed_chars(-1)
			_is_typing_reply = false
			_post_chat_timer = _calc_page_wait_time()
		elif speech_bubble.visible and speech_bubble.has_more_pages():
			_hide_library_popup()
			var next_page := speech_bubble.advance_page()
			if next_page != "":
				_full_reply = next_page
				_shown_chars = 0
				_char_timer = 0.0
				_is_typing_reply = true
				_post_chat_timer = 0.0
				chirp.play_notice_chirp()
		elif not brain.is_busy and not _bubble_in_flight and riko.is_point_on_riko(world_mouse):
			# Pick up Riko! Interrupts activity & starts playful carry/throw physics
			_hide_library_popup()
			if chat_input.has_focus():
				chat_input.release_focus()
			_grab_prev_activity = autonomy.current_activity_label
			var was_dizzy := riko.begin_grab(world_mouse)
			_is_grabbing_riko = true
			autonomy.pause_for_grab()
			chirp.play_pickup_squeak()
			_update_status_bar()
			# Occasionally trigger a personality-driven pickup reaction (cooldown-gated)
			if _interact_react_cooldown <= 0.0 and randf() < 0.55:
				_interact_react_cooldown = 16.0
				brain.request_interact_reaction("picked_up", _grab_prev_activity, autonomy.energy, was_dizzy)
		elif bookshelf_visual.is_mouse_over_shelf(world_mouse) and not _recording_mode:
			if chat_input.has_focus():
				chat_input.release_focus()
			_toggle_library_popup(screen_mouse)
		elif chat_input.has_focus():
			_hide_library_popup()
			chat_input.release_focus()
		else:
			_hide_library_popup()


func _on_chat_submitted(raw_text: String) -> void:
	if _setup_status != "":
		if _setup_retry:
			brain.retry_model_setup()
		return
	var msg := raw_text.strip_edges()
	if msg == "" or brain.is_busy or _bubble_in_flight:
		return

	var prev_activity := autonomy.current_activity_label
	var room_ctx := "It is currently %s in your room. %s" % [day_night.get_phase_name().to_lower(), autonomy.get_context_summary()]
	chat_input.clear()
	chat_input.editable = false
	send_button.disabled = true

	# Cute spring recoil on the pill + sparkle launch whoosh!
	whisper_pill.scale = Vector2(0.95, 0.92)
	_animate_pill_scale(Vector2(1.03, 1.03) if chat_input.has_focus() else Vector2.ONE, 1.0)
	chirp.play_send_whoosh()

	_bubble_in_flight = true
	_has_queued_reply = false
	_is_typing_reply = false
	_post_chat_timer = 0.0
	speech_bubble.hide_bubble()

	# Launch the glowing note bubble arcing into Riko's room while Ollama starts thinking in parallel!
	var pill_rect := whisper_pill.get_global_rect()
	var launch_pos := pill_rect.position + Vector2(pill_rect.size.x * 0.5, 4.0)
	bubble_fx.launch_message_bubble(msg, launch_pos, _get_riko_head_screen_pos)
	brain.send_message(msg, prev_activity, room_ctx, _private_safe_mode)
	_update_status_bar()


func _on_message_bubble_arrived() -> void:
	_bubble_in_flight = false
	autonomy.pause_for_chat()
	riko.attend_to_user_message()
	chirp.play_notice_chirp()

	if _has_queued_reply:
		_has_queued_reply = false
		_begin_typing_reply(_queued_reply_text, _queued_reply_emotion)
	else:
		speech_bubble.update_anchor(_get_riko_head_screen_pos(), get_viewport_rect().size)
		speech_bubble.show_thinking()


func _begin_typing_reply(reply: String, emotion: String) -> void:
	_active_emotion = emotion
	var first_page := speech_bubble.prepare_pages(reply)
	_full_reply = first_page
	_shown_chars = 0
	_char_timer = 0.0
	match emotion:
		"happy": _char_interval = 0.014
		"sleepy": _char_interval = 0.026
		"think": _char_interval = 0.020
		_: _char_interval = 0.016

	speech_bubble.begin_reply(first_page)
	speech_bubble.update_anchor(_get_riko_head_screen_pos(), get_viewport_rect().size, 0.016)
	_is_typing_reply = true
	riko.set_conversation_mood(emotion if emotion != "talk" else "talk")


func _on_state_loaded(state: Dictionary, day_info: Dictionary) -> void:
	if state.has("needs") and typeof(state["needs"]) == TYPE_DICTIONARY:
		autonomy.load_needs(state["needs"])
	if state.has("time_of_day"):
		day_night.set_time_of_day(float(state["time_of_day"]))
	if day_info.has("day_number"):
		_day_number = int(day_info["day_number"])
		autonomy.day_number = _day_number
		_update_day_badge()


func _on_files_dropped(files: PackedStringArray) -> void:
	if get_tree().paused:
		return
	if files.is_empty():
		return
	_hide_library_popup()
	chirp.play_send_whoosh()
	if files.size() == 1:
		var filename := files[0].get_file()
		_show_status_toast("Adding '%s' to Riko's library..." % filename, 4.0)
	else:
		_show_status_toast("Adding a stack of %d books to Riko's library..." % files.size(), 4.5)
	for path in files:
		brain.ingest_book(path, false)


func _build_library_popup() -> void:
	## Cute compact wooden popup button when clicking Riko's bookshelf -> opens Documents/Riko AI/books directly!
	_library_popup = PanelContainer.new()
	_library_popup.visible = false
	_library_popup.z_index = 25
	var panel_sb := StyleBoxFlat.new()
	panel_sb.bg_color = Color("#ffe7ae")
	panel_sb.border_color = Color("#64333a")
	panel_sb.set_border_width_all(3)
	panel_sb.border_width_bottom = 6
	panel_sb.set_corner_radius_all(10)
	panel_sb.anti_aliasing = false
	panel_sb.content_margin_left = 10
	panel_sb.content_margin_right = 10
	panel_sb.content_margin_top = 8
	panel_sb.content_margin_bottom = 8
	_library_popup.add_theme_stylebox_override("panel", panel_sb)
	$HUD.add_child(_library_popup)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 5)
	_library_popup.add_child(vbox)

	var open_btn := Button.new()
	open_btn.text = "📚  Open Library Folder"
	open_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	open_btn.add_theme_font_size_override("font_size", 14)
	for key in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color"]:
		open_btn.add_theme_color_override(key, Color("#582f32"))
	for k in ["normal", "hover", "pressed"]:
		var btn_sb := StyleBoxFlat.new()
		btn_sb.bg_color = Color("#ffe9ae") if k == "hover" else (Color("#e79c58") if k == "pressed" else Color("#f6c57c"))
		btn_sb.border_color = Color("#68303a")
		btn_sb.set_border_width_all(2)
		btn_sb.border_width_bottom = 4 if k != "pressed" else 2
		btn_sb.set_corner_radius_all(7)
		btn_sb.anti_aliasing = false
		btn_sb.content_margin_left = 10
		btn_sb.content_margin_right = 10
		btn_sb.content_margin_top = 5
		btn_sb.content_margin_bottom = 5
		open_btn.add_theme_stylebox_override(k, btn_sb)
	open_btn.pressed.connect(_open_books_folder)
	vbox.add_child(open_btn)

	_library_count_label = Label.new()
	_library_count_label.text = "Drop PDF, DOCX, TXT, MD or manga inside"
	_library_count_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_library_count_label.add_theme_font_size_override("font_size", 11)
	_library_count_label.add_theme_color_override("font_color", Color("#7b483f"))
	vbox.add_child(_library_count_label)


func _toggle_library_popup(screen_pos: Vector2) -> void:
	if not is_instance_valid(_library_popup):
		return
	if _library_popup.visible:
		_hide_library_popup()
		return
	_book_hover_card.hide_card()
	var cnt := bookshelf_visual.get_book_count()
	if cnt <= 0:
		_library_count_label.text = "Empty shelf · drop books into folder"
	elif cnt == 1:
		_library_count_label.text = "1 book on shelf · drop more in folder"
	else:
		_library_count_label.text = "%d books on shelf · drop more in folder" % cnt
	_library_popup.visible = true
	_library_popup.reset_size()
	var vp := get_viewport_rect().size
	var pop_sz := _library_popup.get_combined_minimum_size()
	var px := clampf(screen_pos.x - pop_sz.x * 0.5, 16.0, vp.x - pop_sz.x - 16.0)
	var py := clampf(screen_pos.y + 16.0, 56.0, vp.y - pop_sz.y - 84.0)
	_library_popup.position = Vector2(px, py)


func _hide_library_popup() -> void:
	if is_instance_valid(_library_popup):
		_library_popup.visible = false


func _open_books_folder() -> void:
	_hide_library_popup()
	var target_dir := brain.books_dir
	if target_dir == "":
		target_dir = OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS).path_join("Riko AI").path_join("books")
	if not DirAccess.dir_exists_absolute(target_dir):
		DirAccess.make_dir_recursive_absolute(target_dir)
	chirp.play_notice_chirp()
	OS.shell_open(target_dir)
	_show_status_toast("Opened Riko's Books folder — drop books inside!", 4.5)


func _on_book_ingested(title: String, _chunks: int) -> void:
	_show_status_toast("New book on shelf: '%s' (unread)" % title, 5.0)
	brain.fetch_books(_private_safe_mode)


func _on_book_ingest_failed(reason: String) -> void:
	_show_status_toast("Shelf error: %s" % reason, 5.0)


func _on_books_updated(books: Array) -> void:
	bookshelf_visual.set_books(books)
	autonomy.has_unread_books = bookshelf_visual.has_unfinished_books()
	autonomy.set_second_bookshelf_active(bookshelf_visual.has_second_shelf())


func _on_book_deliveries_arrived(deliveries: Array) -> void:
	if deliveries.is_empty():
		return
	if _is_quiet_book_imports():
		# Quiet import mode: skip all doorbell/delivery sequences and put books straight onto the shelf!
		brain.fetch_books(_private_safe_mode)
		if deliveries.size() == 1:
			var t := str(deliveries[0].get("title", "New book")) if deliveries[0] is Dictionary else "New book"
			_show_status_toast("Shelved '%s' quietly." % t, 3.5)
		else:
			_show_status_toast("Shelved new books quietly.", 3.5)
		return
	if autonomy.is_in_delivery():
		# Already answering the door for this drop — coalesce into a stack silently instead of ringing again!
		autonomy.absorb_into_active_delivery()
		brain.fetch_books(_private_safe_mode)
		return
	for item in deliveries:
		if item is Dictionary:
			_delivery_queue.append(item)
	if not _delivery_queue.is_empty():
		# Comfortable breathing pause so the user has time to close File Explorer and see Riko react!
		_delivery_settle_timer = 3.0
		if _delivery_max_wait <= 0.0:
			_delivery_max_wait = 6.0


func _on_book_indexing_updated(jobs: Array, _capabilities: Dictionary) -> void:
	if jobs.is_empty():
		return
	var first = jobs[0]
	if first is Dictionary:
		var st := str(first.get("status", ""))
		var title := str(first.get("title", "book"))
		var pct := int(first.get("progress", 0))
		if st == "indexing":
			_show_status_toast("Indexing '%s' (%d%%)..." % [title, pct], 3.0)
		elif st == "waiting_copy":
			_show_status_toast("Waiting for '%s' to finish copying..." % title, 2.5)
		elif st == "error":
			_show_status_toast("Couldn't read '%s': %s" % [title, str(first.get("error", ""))], 5.5)


func _set_door_parcel_visible(show_parcel: bool, is_stack: bool = false) -> void:
	_door_parcel_is_stack = is_stack
	if is_instance_valid(_door_parcel):
		_door_parcel.visible = show_parcel
		if show_parcel:
			_door_parcel.queue_redraw()


func _draw_door_parcel() -> void:
	# Cute pixel book stack OR wrapped cardboard parcel waiting by Riko's front doorway!
	_door_parcel.draw_rect(Rect2(-8, -5, 16, 11), Color(0.10, 0.06, 0.05, 0.35))
	if _door_parcel_is_stack:
		var stack_cols := [
			Color("#5c94bd"),
			Color("#e3ad4b"),
			Color("#6ea872"),
			Color("#d95b52"),
			Color("#a86eb5"),
		]
		var sy := -17.0
		for i in range(stack_cols.size()):
			var ox := -1.0 if (i % 2 == 1) else 0.0
			var by_i := sy + float(i) * 3.0
			_door_parcel.draw_rect(Rect2(-7.0 + ox, by_i, 14, 4), Color("#2b1e1c"))
			_door_parcel.draw_rect(Rect2(-6.0 + ox, by_i + 1, 12, 2), stack_cols[i])
			_door_parcel.draw_rect(Rect2(3.0 + ox, by_i + 1, 3, 2), Color("#f6eedc"))
		_door_parcel.draw_rect(Rect2(-1.0, sy, 2, 16), Color("#f3d28c"))
	else:
		_door_parcel.draw_rect(Rect2(-7, -10, 14, 10), Color("#472a28"))
		_door_parcel.draw_rect(Rect2(-6, -9, 12, 8), Color("#d98b52"))
		_door_parcel.draw_rect(Rect2(-6, -8, 12, 2), Color("#f6c978"))
		_door_parcel.draw_rect(Rect2(-1, -9, 2, 8), Color("#e35f4d"))


func _on_delivery_unboxed(book_info: Dictionary, already_reading: bool, is_stack: bool = false) -> void:
	chirp.play_package_open()
	var title := str(book_info.get("title", "a new book"))
	var dtype := str(book_info.get("doc_type", "book"))
	var fmt := str(book_info.get("file_format", "pdf"))
	if is_stack:
		_show_status_toast("Riko shelved his new stack of books!", 4.5)
	else:
		_show_status_toast("Riko unboxed '%s'!" % title, 4.5)
	brain.fetch_books(_private_safe_mode)
	brain.request_book_reaction(title, dtype, fmt, already_reading, is_stack)


func _on_spontaneous_reaction(reply: String, emotion: String) -> void:
	# Show Riko's natural AI-generated delivery or pickup/throw reaction cleanly without hijacking chat
	if brain.is_busy or _bubble_in_flight or _is_typing_reply or reply.strip_edges() == "":
		return
	_active_emotion = emotion
	var first_page := speech_bubble.prepare_pages(reply)
	_full_reply = first_page
	_shown_chars = 0
	_char_timer = 0.0
	_char_interval = 0.016
	speech_bubble.begin_reply(first_page)
	speech_bubble.update_anchor(_get_riko_head_screen_pos(), get_viewport_rect().size, 0.016)
	_is_typing_reply = true


func _on_riko_physical_landed(interaction_kind: String, was_dizzy: bool) -> void:
	chirp.play_soft_land()
	if interaction_kind == "thrown":
		get_tree().create_timer(0.18).timeout.connect(func(): chirp.play_dizzy_wobble())
	if _interact_react_cooldown <= 0.0 and (interaction_kind == "thrown" or randf() < 0.45):
		_interact_react_cooldown = 16.0
		brain.request_interact_reaction(interaction_kind, _grab_prev_activity, autonomy.energy, was_dizzy)


func _on_riko_physical_recovered() -> void:
	autonomy.resume_from_grab()
	_update_status_bar()


func _on_reading_progressed(book: Dictionary) -> void:
	brain.fetch_books(_private_safe_mode)
	var title := str(book.get("title", "a book"))
	var pct := int(book.get("progress_pct", 0))
	if bool(book.get("just_finished", false)):
		_show_status_toast("Riko finished '%s'!" % title, 5.5)
	elif pct > 0:
		_show_status_toast("Riko is reading '%s' (%d%%)" % [title, pct], 4.0)


func _on_brain_reply(reply: String, emotion: String, _model_name: String) -> void:
	chat_input.editable = true
	send_button.disabled = false
	_update_status_bar()

	if _bubble_in_flight:
		_has_queued_reply = true
		_queued_reply_text = reply
		_queued_reply_emotion = emotion
	else:
		_begin_typing_reply(reply, emotion)


func _on_brain_error(reason: String) -> void:
	chat_input.editable = true
	send_button.disabled = false
	_bubble_in_flight = false
	_has_queued_reply = false
	speech_bubble.hide_bubble()
	_is_typing_reply = false
	_show_status_toast("Brain hiccup: %s" % reason, 6.0)
	riko.finish_conversation()
	autonomy.resume_from_chat()


func _on_setup_changed(info: Dictionary) -> void:
	var state := str(info.get("state", "ready"))
	if state == "ready" and _setup_status == "":
		return
	_setup_retry = state == "error"
	match state:
		"ready":
			_setup_status = ""
		"downloading":
			var done := int(float(info.get("received", 0)) / 1000000.0)
			var total := int(float(info.get("total", 0)) / 1000000.0)
			_setup_status = "First chat setup: downloading %d / %d MB from GitHub" % [done, total]
		"error":
			_setup_status = str(info.get("error", "Check your connection, then retry."))
		_:
			_setup_status = "Checking Riko's local model..."
	chat_input.editable = _setup_status == "" and not brain.is_busy
	chat_input.placeholder_text = _setup_status if _setup_status != "" else "toss a note into %s's room..." % _companion_name
	send_button.disabled = not chat_input.editable and not _setup_retry
	send_button.text = "Retry" if _setup_retry else "↗"


func _on_brain_health(online: bool, ollama_connected: bool, _model_name: String, day_number: int, comp_name: String) -> void:
	var just_came_online := online and not _brain_online
	_brain_online = online
	_ollama_connected = ollama_connected
	if comp_name != "" and comp_name != _companion_name:
		_companion_name = comp_name
		get_window().title = "%s - My Little AI Companion" % _companion_name
		chat_input.placeholder_text = "toss a note into %s's room..." % _companion_name
	if day_number > 0:
		_day_number = day_number
		_update_day_badge()
	if _setup_status != "":
		chat_input.placeholder_text = _setup_status
	_update_status_bar()
	if just_came_online and (not has_node("Launcher") or not get_tree().paused):
		brain.load_state()
		brain.fetch_books(_private_safe_mode)


func _calc_page_wait_time() -> float:
	## Natural reading beat between pages (no awkward 6-9s silence!), comfortable linger on the final page.
	if speech_bubble.has_more_pages():
		return clampf(float(_full_reply.length()) / 52.0, 1.25, 2.35)
	return clampf(float(_full_reply.length()) / 24.0, 4.0, 6.2)


func _show_status_toast(text: String, duration: float = 4.5) -> void:
	_status_toast_text = text
	_status_toast_timer = duration
	_update_status_bar()


func _get_funny_brain_status() -> String:
	if _status_toast_text != "":
		return _status_toast_text
	if _setup_status != "":
		return "First launch: " + _setup_status
	if not _brain_online:
		return "Waking up..."
	if not _ollama_connected:
		return "Rubbing sleepy eyes..."
	if brain.is_busy:
		return "Thinking deep..."
	if riko != null and riko.animator_3d != null:
		return FUNNY_BRAIN_STATES.get(riko.animator_3d.current_state, "Running on vibes")
	return "Running on vibes"


func _update_day_badge() -> void:
	day_label.text = "%s  Day %d · %s" % [day_night.get_phase_icon(), _day_number, day_night.get_phase_name()]


func _on_update_status_changed(info: Dictionary) -> void:
	if _update_dismissed or _recording_mode:
		update_pill.visible = false
		return
	var st := str(info.get("status", "idle"))
	var latest := str(info.get("latest_version", ""))
	var pct := int(info.get("progress_pct", 0))
	match st:
		"downloading":
			update_pill.visible = true
			update_restart_btn.visible = false
			update_label.text = "↓ Updating to v%s (%d%%)" % [latest, pct]
		"ready":
			update_pill.visible = true
			update_restart_btn.visible = true
			update_label.text = "✦ v%s ready — restart to update" % latest
		_:
			update_pill.visible = false


func _on_riko_state_changed(state_name: String) -> void:
	_riko_state_text = state_name
	_update_status_bar()


func _toggle_recording_mode() -> void:
	_recording_mode = not _recording_mode
	top_status.visible = not _recording_mode
	if is_instance_valid(pause_button):
		pause_button.visible = not _recording_mode
	if _recording_mode:
		_private_safe_mode = true
		if _camera_zoom_idx == 0:
			_camera_zoom_idx = 1
		if not chat_input.has_focus():
			_animate_pill_scale(Vector2.ONE, 0.52)
	else:
		_camera_zoom_idx = 0
		_animate_pill_scale(Vector2.ONE, 0.94)
	_update_status_bar()


func _update_status_bar() -> void:
	var rec_flags := ""
	if _private_safe_mode:
		rec_flags += "   |   [Safe Mode ON]"
	_brain_status_text = _get_funny_brain_status()
	status_label.text = "%s: %s   |   %s%s   |   F2: Record  F3: Zoom  F4: Safe  F5: Time" % [_companion_name, _riko_state_text, _brain_status_text, rec_flags]
