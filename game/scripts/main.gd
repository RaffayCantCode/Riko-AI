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
var _riko_state_text: String = "Chilling"
var _companion_name: String = "Riko"
var _day_number: int = 1
var _setup_status := ""
var _setup_retry := false
var _brain_online: bool = false
var _update_dismissed: bool = false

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
		Engine.max_fps = 10
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN:
		Engine.max_fps = 30


func _ready() -> void:
	riko.state_changed.connect(_on_riko_state_changed)
	day_night.phase_changed.connect(func(_p, _i): _update_day_badge())
	autonomy.setup(riko)
	autonomy.needs_updated.connect(func(n): brain.save_state({"needs": n, "time_of_day": day_night.time_of_day}))

	brain.health_updated.connect(_on_brain_health)
	brain.setup_changed.connect(_on_setup_changed)
	brain.reply_received.connect(_on_brain_reply)
	brain.request_failed.connect(_on_brain_error)
	brain.state_loaded.connect(_on_state_loaded)
	brain.book_ingested.connect(_on_book_ingested)
	brain.book_ingest_failed.connect(_on_book_ingest_failed)
	brain.books_updated.connect(_on_books_updated)
	brain.reading_progressed.connect(_on_reading_progressed)
	brain.update_status_changed.connect(_on_update_status_changed)
	brain.update_apply_started.connect(func(): get_tree().quit())

	update_restart_btn.pressed.connect(func():
		update_restart_btn.disabled = true
		update_label.text = "Restarting..."
		brain.apply_update()
	)
	update_dismiss_btn.pressed.connect(func():
		_update_dismissed = true
		update_pill.visible = false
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
	if _book_sync_timer >= 5.0:
		_book_sync_timer = 0.0
		brain.fetch_books(_private_safe_mode)

	# Real gradual reading: whenever Riko is actively sitting/standing and reading,
	# advance his progress through an unread/in-progress book on his shelf!
	if riko.animator_3d.current_state == Riko3DAnimator.AnimState.READ and not riko.is_walking() and bookshelf_visual.has_unfinished_books():
		_read_tick_timer += delta
		if _read_tick_timer >= 5.5:
			_read_tick_timer = 0.0
			brain.send_read_tick()
	else:
		_read_tick_timer = 0.0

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
			_post_chat_timer = maxf(5.5, _full_reply.length() / 15.0)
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

	# Clicking while Riko is mid-sentence finishes revealing text cleanly
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var screen_mouse := get_viewport().get_mouse_position()
		if whisper_pill.get_global_rect().has_point(screen_mouse):
			return
		if _is_typing_reply:
			_shown_chars = _full_reply.length()
			speech_bubble.set_revealed_chars(-1)
			_is_typing_reply = false
			_post_chat_timer = maxf(5.5, _full_reply.length() / 15.0)
		elif speech_bubble.visible and speech_bubble.has_more_pages():
			var next_page := speech_bubble.advance_page()
			if next_page != "":
				_full_reply = next_page
				_shown_chars = 0
				_char_timer = 0.0
				_is_typing_reply = true
				_post_chat_timer = 0.0
				chirp.play_notice_chirp()
		elif chat_input.has_focus():
			chat_input.release_focus()
		else:
			# Clicking the bookshelf gives a quick peek at what books Riko has & his reading progress
			var world_mouse := get_global_mouse_position()
			if Rect2(Vector2(316, 56), Vector2(44, 58)).has_point(world_mouse):
				_brain_status_text = bookshelf_visual.get_tooltip_summary()
				_update_status_bar()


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
	if files.is_empty():
		return
	var path := files[0]
	var filename := path.get_file()
	# Places the new book onto Riko's bookshelf as UNREAD (he'll check it out on his own!)
	chirp.play_send_whoosh()
	_brain_status_text = "Placed '%s' on Riko's bookshelf..." % filename
	_update_status_bar()
	brain.ingest_book(path, false)


func _on_book_ingested(title: String, _chunks: int) -> void:
	_brain_status_text = "New book on shelf: '%s' (unread)" % title
	_update_status_bar()
	brain.fetch_books(_private_safe_mode)


func _on_book_ingest_failed(reason: String) -> void:
	_brain_status_text = "Shelf error: %s" % reason
	_update_status_bar()


func _on_books_updated(books: Array) -> void:
	bookshelf_visual.set_books(books)
	autonomy.has_unread_books = bookshelf_visual.has_unfinished_books()


func _on_reading_progressed(book: Dictionary) -> void:
	brain.fetch_books(_private_safe_mode)
	var title := str(book.get("title", "a book"))
	var pct := int(book.get("progress_pct", 0))
	if bool(book.get("just_finished", false)):
		_brain_status_text = "Riko finished '%s'!" % title
		_update_status_bar()
	elif pct > 0:
		_brain_status_text = "Riko is reading '%s' (%d%%)" % [title, pct]
		_update_status_bar()


func _on_brain_reply(reply: String, emotion: String, model_name: String) -> void:
	chat_input.editable = true
	send_button.disabled = false
	if model_name != "":
		_brain_status_text = "Brain: %s" % model_name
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
	_brain_status_text = "Brain Error: %s" % reason
	_update_status_bar()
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


func _on_brain_health(online: bool, ollama_connected: bool, model_name: String, day_number: int, comp_name: String) -> void:
	var just_came_online := online and not _brain_online
	_brain_online = online
	if comp_name != "" and comp_name != _companion_name:
		_companion_name = comp_name
		get_window().title = "%s - My Little AI Companion" % _companion_name
		chat_input.placeholder_text = "toss a note into %s's room..." % _companion_name
	if day_number > 0:
		_day_number = day_number
		_update_day_badge()
	if _setup_status != "":
		chat_input.placeholder_text = _setup_status
		_brain_status_text = "First launch: " + _setup_status
	elif not online:
		_brain_status_text = "Brain: Waking up..."
	elif not ollama_connected:
		_brain_status_text = "Brain: Waiting for Ollama"
	else:
		_brain_status_text = "Brain: %s" % model_name
	_update_status_bar()
	if just_came_online:
		brain.load_state()
		brain.fetch_books(_private_safe_mode)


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
	status_label.text = "%s: %s   |   %s%s   |   F2: Record  F3: Zoom  F4: Safe  F5: Time" % [_companion_name, _riko_state_text, _brain_status_text, rec_flags]
