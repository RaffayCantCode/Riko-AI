extends CanvasLayer

# The HUD and simulation stay on the normal pausable branch. Only the
# launcher, its miniature evolving stage, and the HTTP bridge run during setup.
const Preferences = preload("res://launcher/preferences.gd")
const Session = preload("res://launcher/session.gd")
const ART = preload("res://launcher/valley.gd")
const SIGN = preload("res://launcher/sign.gd")
const WOOD := Color("512b34")
const INK := Color("582f32")
const LOCALE := {
	"Play": "Jugar", "Resume": "Continuar", "Settings": "Ajustes", "Exit": "Salir",
	"Return to Main Menu": "Volver al inicio", "Audio": "Audio", "Graphics": "Gráficos",
	"Downloads": "Descargas", "General": "General", "Back": "Volver", "Retry": "Reintentar",
	"Repair": "Reparar", "Retry Download": "Reintentar", "Select Model": "Elegir modelo",
	"Master": "Principal", "Music": "Música", "Effects": "Sonidos", "Voice": "Voz", "Ambience": "Ambiente",
	"Window mode": "Pantalla", "Resolution": "Resolución", "Pixel scaling": "Escala de píxeles",
	"Animation": "Animación", "Visual effects": "Efectos", "Language": "Idioma",
	"Check for updates": "Buscar actualizaciones", "Local model": "Modelo local", "Later": "Después",
	"Install": "Instalar", "Paused": "En pausa", "Moving in": "La mudanza", "Bundled": "Incluido",
	"Windowed": "Ventana", "Fullscreen": "Pantalla completa", "Borderless": "Sin bordes",
	"Fit": "Ajustar", "Integer": "Entera", "Checking the room...": "Revisando la casa...",
	"Restoring memories...": "Recuperando recuerdos...", "Unpacking books...": "Ordenando libros...",
	"Checking model files...": "Verificando archivos...", "Starting local AI...": "Iniciando IA local...",
	"Opening the door...": "Abriendo la puerta...", "Day": "Día", "Exit game": "Salir del juego",
	"Model status: Not installed": "Estado del modelo: No instalado",
	"Download source": "Origen de descarga", "Speed limit": "Límite de velocidad",
	"Parallel connections": "Conexiones paralelas", "Auto-retry on drop": "Reintento automático",
	"Auto-resume partial": "Reanudar descargas", "Auto-download updates": "Descargar actualizaciones",
	"Manual model file": "Archivo .gguf manual", "Select .gguf Model": "Elegir archivo .gguf",
	"What's New": "Novedades", "Quiet book imports": "Importar libros en silencio",
}

const FALLBACK_WHATS_NEW := [
	"Evolving pixel-art main menu",
	"Faster resumable downloads + mirrors",
	"PDF, DOCX, DOC, MD, TXT & manga books",
	"Doorbell book deliveries & expanding shelves",
	"Pick-up, carry & throw physics",
	"Realistic moods, better recall & new animations",
]

var prefs := Preferences.new()
var session := Session.new()
var stage := ART.new()
var sign_board := SIGN.new()
var front := Control.new()
var shade := ColorRect.new()
var menu := Control.new()
var transition := ColorRect.new()
var model_dialog: FileDialog

var notice: Label
var setup_title: Label
var status: Label
var metrics: Label
var instructions: Label
var progress: ProgressBar
var tip: Label
var action: Button
var repair: Button
var select_model_btn: Button
var setup_settings_btn: Button
var cancel_btn: Button
var setup_gear_btn: Button
var whats_new_btn: Button
var whats_new_card: PanelContainer
var whats_new_title: Label
var whats_new_body: Label
var _whats_new_unread_dot: ColorRect
var _hovering_whats_new: bool = false
var _upgrade_announced: bool = false

var editor = preload("res://launcher/settings.gd").new()
var page := ""
var return_page := "title"
var tab := "Audio"
var phase := 0.0
var in_room := false
var closing := false
var dismissed := false
var pending_load := false
var saved := false
var model_changed := false
var setup_timer := 0.0
var launch_count := 1
var default_env := OS.get_environment("RIKO_MODEL")

@onready var room = get_parent()
@onready var brain: BrainClient = $"../BrainClient"
@onready var hud: CanvasLayer = $"../HUD"


func trm(key: String) -> String:
	return LOCALE.get(key, key) if prefs.read("locale", "en") == "es" else key


func is_quiet_book_imports() -> bool:
	return bool(prefs.read("quiet_book_imports", false))


func _ready() -> void:
	if not "--launcher" in OS.get_cmdline_user_args() and Array(OS.get_cmdline_user_args()).any(func(arg): return arg.begins_with("--screenshot=") or arg.begins_with("--record-demo=")):
		queue_free()
		return
	get_tree().auto_accept_quit = false
	get_tree().paused = true
	hud.hide()
	prefs.boot(self)
	launch_count = int(prefs.read("launch_count", 0)) + 1
	prefs.write("launch_count", launch_count)
	$"../ChirpSynth".process_mode = Node.PROCESS_MODE_ALWAYS

	add_child(session)
	session.bind(brain)
	session.changed.connect(_sync)
	session.room_ready.connect(_load_room)
	brain.state_loaded.connect(_restored)

	add_child(front)
	front.size = Vector2(1280, 720)
	front.mouse_filter = Control.MOUSE_FILTER_STOP
	front.add_child(stage)
	front.add_child(sign_board)
	sign_board.scale = Vector2(4, 4)
	front.add_child(shade)
	shade.size = front.size
	front.add_child(menu)
	menu.size = front.size
	menu.mouse_filter = Control.MOUSE_FILTER_IGNORE
	front.add_child(transition)
	transition.size = front.size
	transition.color = Color("392130")
	transition.mouse_filter = Control.MOUSE_FILTER_IGNORE
	transition.modulate.a = 1.0

	model_dialog = FileDialog.new()
	model_dialog.title = "Select a compatible GGUF AI model"
	model_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	model_dialog.access = FileDialog.ACCESS_FILESYSTEM
	model_dialog.use_native_dialog = true
	model_dialog.filters = PackedStringArray(["*.gguf ; GGUF AI Models"])
	model_dialog.size = Vector2i(760, 480)
	model_dialog.file_selected.connect(_on_model_file_selected)
	add_child(model_dialog)

	get_viewport().size_changed.connect(_layout)
	_layout()
	_apply_art()
	_update_evolving_stage()
	_show_page("title")
	_fade()
	if not _check_cli_menu_screenshot():
		brain.check_health()


func _check_cli_menu_screenshot() -> bool:
	var out_path := ""
	var record_dir := ""
	var settings_tab := ""
	var stage_override := -1
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--screenshot-menu="):
			out_path = arg.trim_prefix("--screenshot-menu=")
		elif arg.begins_with("--record-menu="):
			record_dir = arg.trim_prefix("--record-menu=")
		elif arg.begins_with("--settings-tab="):
			settings_tab = arg.trim_prefix("--settings-tab=")
		elif arg.begins_with("--menu-stage="):
			stage_override = int(arg.trim_prefix("--menu-stage="))
	if out_path == "" and record_dir == "":
		return false
	brain.auto_manage_backend = false
	session.polling = false
	transition.modulate.a = 0.0
	if stage_override >= 0:
		stage.moving_in = false
		stage.set_scene_mode(stage_override)
	if settings_tab != "":
		tab = settings_tab
		_show_page("settings")
	if record_dir != "":
		_record_menu_frames(record_dir, stage_override)
	else:
		_capture_menu_frame(out_path, stage_override)
	return true


func _record_menu_frames(out_dir: String, stage_override: int) -> void:
	for _i in range(6):
		await get_tree().process_frame
	if stage_override >= 0:
		stage.set_scene_mode(stage_override)
	for step in range(44):
		for _f in range(3):
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		img.resize(720, 405, Image.INTERPOLATE_BILINEAR)
		img.save_png(out_dir.path_join("m_%03d.png" % step))
	get_tree().quit()


func _capture_menu_frame(out_path: String, stage_override: int) -> void:
	for _i in range(10):
		await get_tree().process_frame
	if stage_override >= 0:
		stage.set_scene_mode(stage_override)
		stage.queue_redraw()
		stage.weather.queue_redraw()
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(out_path)
	get_tree().quit()


func _layout() -> void:
	var view := get_viewport().get_visible_rect().size
	var zoom := minf(view.x / 1280.0, view.y / 720.0)
	front.scale = Vector2.ONE * zoom
	front.position = ((view - front.size * zoom) * 0.5).round()


func _apply_art() -> void:
	stage.motion = prefs.read("motion", true)
	stage.effects = prefs.read("effects", true)
	stage.actor.animator_3d.set_process(stage.motion)
	stage.weather.visible = stage.effects
	if not stage.motion:
		stage.actor.position = Vector2(228, 147)
		stage.parcel.hide()


func _update_evolving_stage() -> void:
	# Gradually evolve the main menu backdrop as Riko settles in:
	#   First launch / moving in -> Stage 0 (cottage front + moving in)
	#   Settled in (early days)  -> Stage 1 (top-down valley overview + chimney smoke)
	#   Long-term cozy home      -> alternates Stage 2 (inside his house) & Stage 1 (world overview)
	var data: Dictionary = session.profile
	var has_save := saved or bool(data.get("launcher", {}).get("saved", false))
	var day_num := int(data.get("day_info", {}).get("day_number", 1))
	if page == "setup" or not has_save or not session.model_installed:
		stage.set_scene_mode(0)
	elif day_num >= 3 or launch_count >= 4:
		stage.set_scene_mode(2 if ((launch_count + day_num) % 2 == 0) else 1)
	else:
		stage.set_scene_mode(1)


func _fade() -> void:
	var tw := create_tween()
	tw.tween_property(transition, "modulate:a", 0.0, 0.42 if stage.motion else 0.01)


func _process(delta: float) -> void:
	if not visible:
		return
	if stage.motion:
		phase += delta
	sign_board.position = Vector2(99, 86 + roundf(sin(phase * 1.4) * 4))
	if page == "setup":
		setup_timer += delta
		if is_instance_valid(tip) and tip.visible:
			var hints := [
				"Drag a PDF into the room to give Riko a book.",
				"Riko keeps reading a little each day.",
				"Press F5 to peek at sunset.",
				"Press Escape to take a break.",
			]
			if prefs.read("locale", "en") == "es":
				hints = [
					"Arrastra un PDF al cuarto para darle un libro.",
					"Riko lee un poco cada día.",
					"Pulsa F5 para ver el atardecer.",
					"Pulsa Escape para descansar.",
				]
			tip.text = hints[int(setup_timer / 5.0) % hints.size()]


func _input(event: InputEvent) -> void:
	if closing:
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("ui_cancel") and not closing:
		get_viewport().set_input_as_handled()
		if page == "game":
			if room.chat_input.has_focus():
				room.chat_input.release_focus()
			get_tree().paused = true
			session.polling = true
			_show_page("pause")
		elif page == "pause":
			_resume()
		elif page == "settings":
			_back()
		elif page == "setup" and not pending_load:
			_exit_setup_to_title()
	elif visible and event is InputEventKey and event.pressed and not event.echo:
		if event.keycode in [KEY_UP, KEY_DOWN, KEY_W, KEY_S] and page in ["title", "pause", "setup"]:
			var targets := menu.find_children("*", "Button", true, false).filter(func(n): return n.is_visible_in_tree() and not n.disabled)
			if targets.size():
				var index := targets.find(get_viewport().gui_get_focus_owner())
				targets[posmod(index + (-1 if event.keycode in [KEY_UP, KEY_W] else 1), targets.size())].grab_focus()
				get_viewport().set_input_as_handled()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and is_node_ready():
		_leave(true)


func _paper(x: int, y: int, w: int, h: int) -> void:
	var panel := Panel.new()
	panel.position = Vector2(x, y)
	panel.size = Vector2(w, h)
	panel.add_theme_stylebox_override("panel", _style("ffe7ae", "64333a", 7, 9))
	menu.add_child(panel)
	for pt in [Vector2(18, 18), Vector2(w - 27, 18), Vector2(18, h - 27), Vector2(w - 27, h - 27)]:
		var tack := ColorRect.new()
		tack.size = Vector2(9, 9)
		tack.position = pt
		tack.color = Color("b57345")
		panel.add_child(tack)


func _style(fill: String, border: String, width: int, depth: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(fill)
	sb.border_color = Color(border)
	sb.set_border_width_all(width)
	sb.set_corner_radius_all(width * 2)
	sb.anti_aliasing = false
	sb.shadow_color = Color("4e2934")
	sb.shadow_size = 0
	sb.expand_margin_bottom = depth
	sb.border_width_bottom = width + depth
	return sb


func _label(value: String, x: int, y: int, w: int, h: int, sz: int = 23, center := true) -> Label:
	var l := Label.new()
	l.text = trm(value)
	l.position = Vector2(x, y)
	l.size = Vector2(w, h)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER if center else HORIZONTAL_ALIGNMENT_LEFT
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", sz)
	l.add_theme_color_override("font_color", INK)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	menu.add_child(l)
	return l


const ICONS := {
	"Play": ["1100000", "1111000", "1111110", "1111111", "1111110", "1111000", "1100000"],
	"Resume": ["0011100", "0111110", "1100011", "1100011", "1111111", "1110111", "1110111"],
	"Settings": ["0011100", "1011101", "1111111", "1100011", "1111111", "1011101", "0011100"],
	"Exit": ["1111100", "1000100", "1000110", "1011111", "1000110", "1000100", "1111100"],
}


func _button(title: String, x: int, y: int, w: int, h: int, callback: Callable, large := false) -> Button:
	var b := Button.new()
	b.text = trm(title)
	b.position = Vector2(x, y)
	b.size = Vector2(w, h)
	b.pivot_offset = b.size * 0.5
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.add_theme_font_size_override("font_size", 27 if large else 18)
	for key in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
		b.add_theme_color_override(key, INK)
	b.add_theme_color_override("font_disabled_color", Color("995f42"))
	for k in ["normal", "hover", "pressed", "disabled", "hover_pressed"]:
		var fill := "ffe9ae" if k in ["hover", "hover_pressed"] else "f6c57c"
		if k == "pressed":
			fill = "e79c58"
		if k == "disabled":
			fill = "dca66e"
		var skin := _style(fill, "68303a", 4 if not large else 5, 5 if k != "pressed" else 2)
		skin.content_margin_top = 1
		skin.content_margin_bottom = 1
		b.add_theme_stylebox_override(k, skin)
	var focus := _style("00000000", "fff7bd", 3, 0)
	focus.expand_margin_left = -5
	focus.expand_margin_right = -5
	focus.expand_margin_top = -5
	focus.expand_margin_bottom = -5
	b.add_theme_stylebox_override("focus", focus)
	menu.add_child(b)
	if large:
		b.set_meta("icon_key", title)
		b.draw.connect(func():
			var icon_name := str(b.get_meta("icon_key", title))
			var rows: Array = ICONS.get(icon_name, ICONS["Play"])
			for i in rows.size():
				for j in 7:
					if rows[i][j] == "1":
						b.draw_rect(Rect2(32 + j * 4, h / 2 - 14 + i * 4, 4, 4), INK)
			for i in 5:
				var sx := w - 42 + mini(i, 4 - i) * 4
				b.draw_rect(Rect2(sx, h / 2 - 10 + i * 4, 6, 4), INK if b.has_focus() else Color("a75e37"))
			b.draw_rect(Rect2(12, 7, w - 24, 3), Color("fff1bc"))
		)
	b.mouse_entered.connect(func():
		if b.disabled:
			return
		b.grab_focus()
		if stage.motion:
			create_tween().tween_property(b, "scale", Vector2(1.045, 1.045), 0.14).set_trans(Tween.TRANS_BACK)
	)
	b.mouse_exited.connect(func():
		create_tween().tween_property(b, "scale", Vector2.ONE, 0.12)
	)
	b.pressed.connect(func():
		prefs.sound.play()
		if stage.motion:
			b.scale = Vector2(0.965, 0.965)
			create_tween().tween_property(b, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_BACK)
		callback.call()
	)
	return b


func _icon_button(glyph: String, tip_text: String, x: int, y: int, callback: Callable, danger := false) -> Button:
	var b := Button.new()
	b.text = glyph
	b.tooltip_text = tip_text
	b.position = Vector2(x, y)
	b.size = Vector2(40, 38)
	b.pivot_offset = b.size * 0.5
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.add_theme_font_size_override("font_size", 20)
	var ink_col := Color("fff4e2") if danger else INK
	for key in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
		b.add_theme_color_override(key, ink_col)
	for k in ["normal", "hover", "pressed", "disabled", "hover_pressed"]:
		var fill := "c95443" if danger else "f6c57c"
		if k in ["hover", "hover_pressed"]:
			fill = "e06652" if danger else "ffe9ae"
		elif k == "pressed":
			fill = "a33c2e" if danger else "e79c58"
		var skin := _style(fill, "68303a", 3, 4 if k != "pressed" else 1)
		b.add_theme_stylebox_override(k, skin)
	menu.add_child(b)
	b.pressed.connect(func():
		prefs.sound.play()
		callback.call()
	)
	return b


func _format_speed(bps: int) -> String:
	if bps <= 0:
		return ""
	if bps >= 1024 * 1024:
		return "%.1f MB/s" % (float(bps) / (1024.0 * 1024.0))
	return "%d KB/s" % int(bps / 1024.0)


func _format_eta(sec: int) -> String:
	if sec < 0:
		return ""
	if sec < 60:
		return "%ds left" % sec
	var mins := sec / 60
	var rem := sec % 60
	if mins < 60:
		return "%dm %02ds left" % [mins, rem]
	var hrs := mins / 60
	return "%dh %02dm left" % [hrs, mins % 60]


func open_pause() -> void:
	if closing or page != "game":
		return
	if room.chat_input.has_focus():
		room.chat_input.release_focus()
	get_tree().paused = true
	session.polling = true
	_show_page("pause")


func _has_existing_save() -> bool:
	return saved or bool(session.profile.get("launcher", {}).get("saved", false))


func _on_play_pressed() -> void:
	# Never allow entering normal AI gameplay without a valid installed model.
	if session.cancelled or (not session.model_installed and not session.profile.is_empty() and str(session.details.get("state", "")) in ["cancelled", "failed", "not_installed"]):
		_show_page("setup")
		return
	# Returning user ("Resume") -> step straight into Riko's room (no moving-in animation!)
	if _has_existing_save() and session.model_installed and session.profile.get("ollama_connected", false):
		session.start()
		_enter_room_directly()
		return
	# First-time user ("Play") -> plays the charming Moving-In sequence while setting up!
	session.start()
	_show_page("setup")


func _enter_room_directly() -> void:
	if pending_load:
		return
	pending_load = true
	brain.load_state()
	await get_tree().create_timer(4.0).timeout
	if pending_load:
		pending_load = false
		_resume()


func _fresh_status() -> void:
	if page != "title" or not is_instance_valid(action):
		return
	var health: Dictionary = session.profile
	if health.is_empty():
		return
	var has_save := _has_existing_save()
	var base_key := "Resume" if has_save else "Play"
	action.set_meta("icon_key", base_key)
	action.queue_redraw()
	if not session.model_installed and has_save and not session.installing:
		if not health.get("ollama_connected", false) and session.offline_for < 12:
			return
		action.text = trm("Resume") + "  ·  " + trm("Repair")
	else:
		action.text = trm(base_key)


func _show_page(next: String) -> void:
	menu.modulate.a = 1.0
	page = next
	if menu.has_meta("offered"):
		menu.remove_meta("offered")
	show()
	for n in menu.get_children():
		menu.remove_child(n)
		n.queue_free()
	stage.visible = not in_room or next == "setup"
	sign_board.visible = next == "title" or next == "setup"
	# Moving-in crate animation ONLY plays for first-time Play (never for Resume!)
	stage.moving_in = (next == "setup" and not _has_existing_save())
	_update_evolving_stage()
	shade.color = Color(0.18, 0.08, 0.12, 0.59) if next in ["settings", "pause"] else Color.TRANSPARENT
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	menu.modulate.a = 1.0
	if stage.motion:
		menu.modulate.a = 0.0
		create_tween().tween_property(menu, "modulate:a", 1.0, 0.20)
	match next:
		"title":
			var initial_label := "Resume" if _has_existing_save() else "Play"
			action = _button(initial_label, 174, 342, 365, 67, _on_play_pressed, true)
			_button("Settings", 174, 428, 365, 67, _open_settings_from.bind("title", "Audio"), true)
			_button("Exit", 174, 514, 365, 67, _leave.bind(true), true)
			_build_whats_new_widget()
			action.grab_focus()
			_sync()
		"setup":
			_paper(40, 300, 624, 360)
			setup_title = _label("Moving in", 64, 318, 468, 44, 30, false)
			# Small Settings (⚙) button beside the download interface + Cross (✕) cancel button beside it
			setup_gear_btn = _icon_button("⚙", "Download Settings", 554, 320, _open_settings_from.bind("setup", "Downloads"), false)
			cancel_btn = _icon_button("✕", "Cancel Download", 602, 320, _on_cancel_download_pressed, true)

			status = _label("", 64, 368, 576, 56, 19)
			status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

			progress = ProgressBar.new()
			progress.position = Vector2(72, 434)
			progress.size = Vector2(560, 26)
			progress.add_theme_stylebox_override("background", _style("c58c5a", "723a3b", 3, 0))
			progress.add_theme_stylebox_override("fill", _style("96bb57", "526738", 2, 0))
			progress.show_percentage = false
			menu.add_child(progress)

			metrics = _label("", 64, 466, 576, 30, 16)
			instructions = _label("", 64, 432, 576, 86, 16)
			instructions.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			instructions.visible = false

			tip = _label("", 60, 504, 584, 36, 16)

			# Action buttons row for Setup / Cancelled / Not-Installed states
			repair = _button("Retry Download", 60, 568, 178, 48, _on_retry_download_pressed)
			select_model_btn = _button("Select Model", 248, 568, 152, 48, _open_model_picker)
			setup_settings_btn = _button("Settings", 410, 568, 118, 48, _open_settings_from.bind("setup", "Downloads"))
			_button("Back", 538, 568, 106, 48, _exit_setup_to_title)
			_sync()
		"pause":
			_paper(421, 110, 438, 487)
			_label("Paused", 448, 135, 384, 55, 36)
			_button("Resume", 475, 212, 330, 63, _resume).grab_focus()
			_button("Settings", 475, 300, 330, 63, _open_settings_from.bind("pause", "Audio"))
			_button("Return to Main Menu", 475, 388, 330, 63, _leave.bind(false))
			_button("Exit game", 475, 476, 330, 63, _leave.bind(true))
			notice = _label("", 435, 540, 410, 37, 15)
		"settings":
			_settings_page()


func _sync() -> void:
	if (session.installing or session.is_actively_downloading()) and page == "title":
		_show_page("setup")
		return
	var data: Dictionary = session.profile
	var meta: Dictionary = data.get("launcher", {})
	var progress_info: Dictionary = session.details
	var up: Dictionary = data.get("update", {})
	var st := str(up.get("status", "idle"))

	_update_evolving_stage()

	if page == "title":
		var available := _has_existing_save()
		var base_key := "Resume" if available else "Play"
		action.disabled = false
		action.set_meta("icon_key", base_key)
		action.text = trm(base_key)
		action.queue_redraw()
		if not get_viewport().gui_get_focus_owner():
			action.grab_focus()
		_fresh_status()
		_refresh_whats_new_content()
		if prefs.read("updates", true) and st in ["ready", "available", "downloading", "error"] and not dismissed and not menu.has_node("Updates"):
			var u := _button("Update", 748, 18, 206, 36, _install)
			u.name = "Updates"
			_button("Later", 962, 18, 136, 36, _skip)
		if menu.has_node("Updates"):
			var u := menu.get_node("Updates") as Button
			u.text = "Restart" if st == "ready" else "Update v" + str(up.get("latest_version", ""))
			if up.get("model_change", false) and st == "available":
				u.text = "App + model update"
			if st == "error":
				u.text = "Retry update"
			u.disabled = st == "downloading"
			if u.disabled:
				u.text = "Updating %d%%" % int(up.get("progress_pct", 0))
	elif page == "setup":
		var st_model := str(progress_info.get("state", "waiting"))
		var is_cancelled := session.cancelled or st_model == "cancelled"
		var is_failed := (session.error != "" or st_model in ["failed", "error", "not_installed"]) and not is_cancelled
		var is_blocked := is_cancelled or is_failed
		var is_downloading := st_model == "downloading" and not is_blocked
		var is_verifying := st_model == "verifying" and not is_blocked

		cancel_btn.visible = (is_downloading or is_verifying or st_model in ["checking", "installing"]) and not pending_load
		setup_gear_btn.visible = true

		if is_blocked:
			setup_title.text = trm("Model status: Not installed")
			progress.visible = false
			metrics.visible = false
			tip.visible = false
			instructions.visible = true

			if is_cancelled:
				status.text = "Download cancelled. A compatible AI model is required to use Riko AI."
			else:
				status.text = session.error if session.error != "" else "No compatible AI model is installed yet."
			status.add_theme_font_size_override("font_size", 18)

			var partial_note := ""
			if session.can_resume and session.partial_bytes > 0:
				var mb := int(float(session.partial_bytes) / (1024.0 * 1024.0))
				partial_note = " (%d MB saved — Retry Download will resume where you left off.)" % mb
			instructions.text = "To add a model manually: download a compatible .gguf file (such as Llama 3.2 3B) and click Select Model, or pick an existing Ollama model in Settings." + partial_note

			repair.visible = true
			select_model_btn.visible = true
			setup_settings_btn.visible = true
			if not menu.has_meta("offered"):
				menu.set_meta("offered", true)
				repair.grab_focus()
		else:
			if _has_existing_save():
				setup_title.text = "Visiting Riko"
			elif session.can_resume:
				setup_title.text = "Resuming download"
			else:
				setup_title.text = trm("Moving in")
			stage.moving_in = not _has_existing_save()
			progress.visible = true
			metrics.visible = true
			tip.visible = true
			instructions.visible = false
			repair.visible = false
			select_model_btn.visible = false
			setup_settings_btn.visible = false
			status.add_theme_font_size_override("font_size", 19)

			progress.indeterminate = not st_model in ["downloading", "verifying", "ready"]
			if pending_load:
				status.text = trm("Restoring memories...")
				metrics.text = ""
				progress.value = 100
			elif is_downloading:
				var done_mb := float(progress_info.get("received", 0)) / (1024.0 * 1024.0)
				var total_mb := float(progress_info.get("total", 0)) / (1024.0 * 1024.0)
				var pct := float(progress_info.get("percent", 0.0))
				var retry_n := int(progress_info.get("retry_attempt", 0))
				if total_mb > 0.0:
					status.text = "Downloading model  ·  %.1f%%  (%.0f / %.0f MB)" % [pct, done_mb, total_mb]
					progress.value = pct
				else:
					status.text = "Connecting to model server..."
					progress.indeterminate = true

				var parts: Array[String] = []
				var sp_str := _format_speed(int(progress_info.get("speed_bps", 0)))
				if sp_str != "":
					parts.append(sp_str)
				var eta_str := _format_eta(int(progress_info.get("eta_seconds", -1)))
				if eta_str != "":
					parts.append(eta_str)
				var prov := str(progress_info.get("provider_label", ""))
				var conns := int(progress_info.get("active_connections", 0))
				if prov != "":
					parts.append("%s (%dx)" % [prov, maxi(1, conns)])
				if retry_n > 0:
					parts.append("Retrying (%d)..." % retry_n)
				metrics.text = "  ·  ".join(parts)
			elif is_verifying:
				var pct := float(progress_info.get("percent", 0.0))
				var msg := str(progress_info.get("message", ""))
				status.text = msg if msg != "" else ("Verifying model checksum...  %.0f%%" % pct)
				progress.indeterminate = pct <= 0.0
				progress.value = pct
				metrics.text = "Checking file integrity before installing..."
			else:
				status.text = trm({
					"connecting": "Starting local AI...",
					"loading": "Starting local AI...",
					"ready": "Opening the door...",
				}.get(st_model, "Checking the room..."))
				progress.value = 100 if st_model == "ready" else (96 if st_model == "loading" else 0)
				metrics.text = ""


func _on_cancel_download_pressed() -> void:
	session.cancel_download()


func _on_retry_download_pressed() -> void:
	session.retry_download()


func _open_model_picker() -> void:
	model_dialog.popup_centered()


func _on_model_file_selected(file_path: String) -> void:
	if page != "setup":
		_show_page("setup")
	session.select_manual_model(file_path)


func _install() -> void:
	if session.profile.get("update", {}).get("status") == "ready":
		if menu.has_node("Updates"):
			var u := menu.get_node("Updates") as Button
			u.disabled = true
			u.text = "Restarting..."
		brain.apply_update()
	else:
		session.request("/launcher/update")


func _skip() -> void:
	dismissed = true
	_show_page("title")


func _open_settings_from(origin: String, initial_tab: String) -> void:
	return_page = origin
	tab = initial_tab
	_show_page("settings")


func _back() -> void:
	if model_changed and not in_room:
		model_changed = false
		session.restart()
	_show_page(return_page if return_page in ["title", "pause", "setup"] else "title")


func _load_room() -> void:
	if page != "setup" or pending_load:
		return
	if not session.model_installed:
		return
	pending_load = true
	brain.load_state()
	await get_tree().create_timer(7.0).timeout
	if pending_load and page == "setup":
		pending_load = false
		session.error = "Could not restore the save. Check storage and retry."
		_sync()


func _restored(_state: Dictionary, _day: Dictionary) -> void:
	if not pending_load or not page in ["setup", "title"]:
		return
	if _state.has("room_position"):
		var pos = _state["room_position"]
		if pos is Array and pos.size() == 2 and (pos[0] is float or pos[0] is int) and (pos[1] is float or pos[1] is int):
			var dest := Vector2(float(pos[0]), float(pos[1]))
			if Rect2(0, 0, 480, 270).has_point(dest):
				room.riko.position = dest
	pending_load = false
	saved = true
	brain.fetch_books(room._private_safe_mode)
	brain.save_state({"room_saved": true})
	await get_tree().create_timer(0.12).timeout
	if page in ["setup", "title"]:
		_resume()


func _resume() -> void:
	if closing:
		return
	session.polling = false
	page = "game"
	hide()
	in_room = true
	hud.show()
	get_tree().paused = false
	room._update_status_bar()
	brain.check_health()


func _exit_setup_to_title() -> void:
	if pending_load:
		return
	# Keep backend running cleanly (and preserve any partial download!); cancel active download if still running
	saved = saved or session.profile.get("launcher", {}).get("saved", false)
	if session.is_actively_downloading():
		session.cancel_download()
	session.installing = false
	session.want_enter_room = false
	_show_page("title")


func _leave(quit: bool) -> void:
	if closing:
		return
	closing = true
	if quit:
		# Silently save & exit when clicking the window's X button or Exit — never flash the pause menu
		get_tree().paused = true
		get_window().hide()
		if in_room and room._brain_online:
			await session.save_room(room, 1.5)
		if session.is_actively_downloading():
			await session.cancel_download()
		session.polling = false
		brain.shutdown_managed_backend()
		get_tree().quit()
		return
	if page == "game":
		get_tree().paused = true
		_show_page("pause")
	if in_room and page == "settings":
		_show_page("pause")
	if in_room:
		for control in menu.get_children():
			if control is Button:
				control.disabled = true
		notice.text = "Saving..."
		while brain.is_busy or room._bubble_in_flight:
			await get_tree().create_timer(0.1).timeout
			if room._bubble_in_flight and not brain.is_busy:
				break
		if not await session.save_room(room):
			closing = false
			_show_page("pause")
			notice.text = "Save failed. Check the local service and retry."
			return
	if model_changed:
		model_changed = false
	# Safely stop active download before exiting so partial download is cleanly flushed & preserved!
	if session.is_actively_downloading():
		await session.cancel_download()
	session.polling = false
	brain.shutdown_managed_backend()
	room._brain_online = false
	session.details = {}
	session.error = ""
	hud.hide()
	in_room = false
	closing = false
	session.profile = {}
	_show_page("title")


func _build_whats_new_widget() -> void:
	## Compact top-right pixel-art capsule button that reveals concise bullet-point notes on hover!
	whats_new_btn = Button.new()
	whats_new_btn.text = "✦ " + trm("What's New")
	whats_new_btn.position = Vector2(1108, 18)
	whats_new_btn.size = Vector2(150, 34)
	whats_new_btn.pivot_offset = whats_new_btn.size * 0.5
	whats_new_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	whats_new_btn.add_theme_font_size_override("font_size", 14)
	for key in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
		whats_new_btn.add_theme_color_override(key, INK)
	for k in ["normal", "hover", "pressed", "disabled", "hover_pressed"]:
		var fill := "ffe9ae" if k in ["hover", "hover_pressed"] else "f6c57c"
		if k == "pressed":
			fill = "e79c58"
		var sb := _style(fill, "68303a", 3, 3 if k != "pressed" else 1)
		sb.set_corner_radius_all(16)
		whats_new_btn.add_theme_stylebox_override(k, sb)
	menu.add_child(whats_new_btn)

	# Tiny coral "new" dot until hovered once for this version
	_whats_new_unread_dot = ColorRect.new()
	_whats_new_unread_dot.size = Vector2(8, 8)
	_whats_new_unread_dot.position = Vector2(138, 3)
	_whats_new_unread_dot.color = Color("e0533c")
	_whats_new_unread_dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	whats_new_btn.add_child(_whats_new_unread_dot)

	# Sleek, compact pixel-art parchment hover popover beneath the capsule
	whats_new_card = PanelContainer.new()
	whats_new_card.position = Vector2(936, 58)
	whats_new_card.custom_minimum_size = Vector2(322, 80)
	whats_new_card.visible = false
	whats_new_card.z_index = 20
	var card_sb := _style("ffe7ae", "64333a", 4, 5)
	card_sb.content_margin_left = 14
	card_sb.content_margin_right = 14
	card_sb.content_margin_top = 10
	card_sb.content_margin_bottom = 10
	whats_new_card.add_theme_stylebox_override("panel", card_sb)
	menu.add_child(whats_new_card)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 5)
	whats_new_card.add_child(vbox)

	whats_new_title = Label.new()
	whats_new_title.add_theme_font_size_override("font_size", 15)
	whats_new_title.add_theme_color_override("font_color", Color("512b34"))
	vbox.add_child(whats_new_title)

	whats_new_body = Label.new()
	whats_new_body.add_theme_font_size_override("font_size", 13)
	whats_new_body.add_theme_color_override("font_color", INK)
	whats_new_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	whats_new_body.custom_minimum_size = Vector2(290, 0)
	vbox.add_child(whats_new_body)

	whats_new_btn.mouse_entered.connect(func():
		_hovering_whats_new = true
		_show_whats_new_popover()
	)
	whats_new_btn.mouse_exited.connect(func():
		_hovering_whats_new = false
		_schedule_hide_whats_new()
	)
	whats_new_btn.pressed.connect(func():
		prefs.sound.play()
		if is_instance_valid(whats_new_card) and whats_new_card.visible:
			whats_new_card.visible = false
		else:
			_show_whats_new_popover()
	)
	whats_new_card.mouse_entered.connect(func():
		_hovering_whats_new = true
	)
	whats_new_card.mouse_exited.connect(func():
		_hovering_whats_new = false
		_schedule_hide_whats_new()
	)
	_refresh_whats_new_content()


func _refresh_whats_new_content() -> void:
	if not is_instance_valid(whats_new_card):
		return
	var cl: Dictionary = session.profile.get("changelog", {})
	var ver := str(cl.get("version", session.profile.get("version", "1.2.0")))
	var notes: Array = cl.get("notes", []) if cl.get("notes") is Array else []
	if notes.is_empty():
		notes = FALLBACK_WHATS_NEW

	var prev_ver := str(prefs.read("last_app_version", ""))
	var is_upgraded_save := _has_existing_save() and prev_ver != ver
	if not session.profile.is_empty():
		if is_upgraded_save and not _upgrade_announced:
			_upgrade_announced = true
			prefs.write("last_app_version", ver)
			whats_new_title.text = "✦  Updated to v%s — What's New" % ver
			var bullets_u: Array[String] = []
			for item in notes:
				var line_u := str(item).strip_edges()
				if line_u != "":
					bullets_u.append("•  " + line_u)
			whats_new_body.text = "\n".join(bullets_u)
			whats_new_card.visible = true
			whats_new_card.reset_size()
			# Gently auto-hide after 7 seconds if the user isn't hovering it
			get_tree().create_timer(7.0).timeout.connect(func():
				if not _hovering_whats_new and is_instance_valid(whats_new_card):
					whats_new_card.visible = false
			)
			return
		elif prev_ver == "":
			prefs.write("last_app_version", ver)

	whats_new_title.text = "✦  What's New in v%s" % ver
	var bullets: Array[String] = []
	for item in notes:
		var line := str(item).strip_edges()
		if line != "":
			bullets.append("•  " + line)
	whats_new_body.text = "\n".join(bullets)

	if is_instance_valid(_whats_new_unread_dot):
		_whats_new_unread_dot.visible = (str(prefs.read("seen_whats_new", "")) != ver)


func _show_whats_new_popover() -> void:
	if not is_instance_valid(whats_new_card):
		return
	_refresh_whats_new_content()
	var cl: Dictionary = session.profile.get("changelog", {})
	var ver := str(cl.get("version", session.profile.get("version", "1.2.0")))
	prefs.write("seen_whats_new", ver)
	if is_instance_valid(_whats_new_unread_dot):
		_whats_new_unread_dot.visible = false
	whats_new_card.visible = true
	whats_new_card.reset_size()


func _schedule_hide_whats_new() -> void:
	await get_tree().create_timer(0.14).timeout
	if not _hovering_whats_new and is_instance_valid(whats_new_card):
		whats_new_card.visible = false


func _settings_page() -> void:
	editor.render(self)
