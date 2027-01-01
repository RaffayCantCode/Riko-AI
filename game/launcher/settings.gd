extends RefCounted

var menu
var prefs
var session
var y := 0

# Panel spans x = 273..1007 (width 734, exact center = 640)
const PANEL_X := 273
const PANEL_W := 734
const CENTER_X := 640
const LABEL_X := 346
const LABEL_W := 244
const CTRL_X := 606
const CTRL_W := 328
const INK := Color("582f32")

const CONN_VALUES := [1, 2, 4, 8]


func row(title: String) -> void:
	var l: Label = menu._label(title, LABEL_X, y, LABEL_W, 42, 20, false)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT


func _style_toggle(btn: Button, active: bool, active_fill := "8fb059", active_border := "4a6331") -> void:
	var fill := active_fill if active else "d8a876"
	var hover := "a3c46c" if active else "e9bd8c"
	var border := active_border if active else "68303a"
	var ink_col := Color("fff9e8") if active else INK
	for key in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
		btn.add_theme_color_override(key, ink_col)
	btn.add_theme_stylebox_override("normal", menu._style(fill, border, 3, 4))
	btn.add_theme_stylebox_override("hover", menu._style(hover, border, 3, 4))
	btn.add_theme_stylebox_override("pressed", menu._style(fill, border, 3, 1))
	btn.add_theme_stylebox_override("hover_pressed", menu._style(hover, border, 3, 1))


func toggle_pill(x: int, w: int, current_val: bool, on_label: String, off_label: String, cb: Callable) -> Button:
	var b := Button.new()
	b.position = Vector2(x, y)
	b.size = Vector2(w, 40)
	b.pivot_offset = b.size * 0.5
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.add_theme_font_size_override("font_size", 17)
	b.set_meta("active", current_val)
	b.text = on_label if current_val else off_label
	_style_toggle(b, current_val)
	menu.menu.add_child(b)
	b.pressed.connect(func():
		prefs.sound.play()
		var next_val := not bool(b.get_meta("active", false))
		b.set_meta("active", next_val)
		b.text = on_label if next_val else off_label
		_style_toggle(b, next_val)
		cb.call(next_val)
	)
	return b


func pref_toggle(key: String, default_value: bool, cb: Callable) -> void:
	var cur := bool(prefs.read(key, default_value))
	toggle_pill(CTRL_X, 148, cur, "On", "Off", func(val: bool):
		prefs.write(key, val)
		cb.call()
	)


func option(items: Array, index: int, cb: Callable) -> void:
	var choice := OptionButton.new()
	choice.position = Vector2(CTRL_X, y)
	choice.size = Vector2(CTRL_W, 40)
	choice.alignment = HORIZONTAL_ALIGNMENT_CENTER
	choice.add_theme_font_size_override("font_size", 18)
	choice.add_theme_color_override("font_color", Color("fff4d2"))
	choice.add_theme_stylebox_override("normal", menu._style("77423c", "51293a", 3, 0))
	choice.add_theme_stylebox_override("hover", menu._style("8a4f47", "51293a", 3, 0))
	choice.add_theme_stylebox_override("pressed", menu._style("653733", "51293a", 3, 0))
	for title in items:
		choice.add_item(str(title))
	choice.select(maxi(index, 0))
	choice.item_selected.connect(cb)
	menu.menu.add_child(choice)


func segmented_buttons(labels: Array, values: Array, current_val, cb: Callable) -> void:
	var n := labels.size()
	var gap := 8
	var btn_w := int((CTRL_W - gap * (n - 1)) / n)
	var btns: Array[Button] = []
	for i in range(n):
		var b := Button.new()
		b.text = str(labels[i])
		b.position = Vector2(CTRL_X + i * (btn_w + gap), y)
		b.size = Vector2(btn_w, 40)
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		b.add_theme_font_size_override("font_size", 16)
		var is_sel: bool = (values[i] == current_val)
		_style_toggle(b, is_sel, "fff0a8", "955735")
		if is_sel:
			for key in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
				b.add_theme_color_override(key, INK)
		menu.menu.add_child(b)
		btns.append(b)
		var idx := i
		b.pressed.connect(func():
			prefs.sound.play()
			for j in range(btns.size()):
				var sel := (j == idx)
				_style_toggle(btns[j], sel, "fff0a8", "955735")
				if sel:
					for key in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
						btns[j].add_theme_color_override(key, INK)
			cb.call(values[idx])
		)


func _render_speed_limit_bar() -> void:
	var dp: Dictionary = session.download_prefs
	var cur_kbps := int(dp.get("speed_limit_kbps", prefs.read("dl_speed_limit_kbps", 0)))
	var saved_unit := str(prefs.read("dl_speed_unit", "MB/s"))
	if cur_kbps > 0 and cur_kbps < 1024 and not prefs.values.has_section_key("room", "dl_speed_unit"):
		saved_unit = "KB/s"

	# Custom numeric speed input bar
	var input := LineEdit.new()
	input.position = Vector2(CTRL_X, y)
	input.size = Vector2(114, 40)
	input.alignment = HORIZONTAL_ALIGNMENT_CENTER
	input.placeholder_text = "Unlimited"
	input.add_theme_font_size_override("font_size", 17)
	input.add_theme_color_override("font_color", Color("fff4d2"))
	input.add_theme_color_override("font_placeholder_color", Color("c9a489"))
	input.add_theme_color_override("caret_color", Color("ffe7ae"))
	var sb_in: StyleBoxFlat = menu._style("6e3b36", "4d2732", 3, 0)
	sb_in.content_margin_left = 6
	sb_in.content_margin_right = 6
	input.add_theme_stylebox_override("normal", sb_in)
	input.add_theme_stylebox_override("focus", menu._style("7d453f", "fff0a8", 3, 0))
	menu.menu.add_child(input)

	# Unit switcher button: MB/s <-> KB/s
	var unit_btn := Button.new()
	unit_btn.text = saved_unit
	unit_btn.position = Vector2(CTRL_X + 122, y)
	unit_btn.size = Vector2(78, 40)
	unit_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	unit_btn.add_theme_font_size_override("font_size", 16)
	unit_btn.tooltip_text = "Switch between MB/s and KB/s"
	_style_toggle(unit_btn, true, "f6c57c", "68303a")
	for key in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
		unit_btn.add_theme_color_override(key, INK)
	menu.menu.add_child(unit_btn)

	# Apply button
	var apply_btn := Button.new()
	apply_btn.text = "Set"
	apply_btn.position = Vector2(CTRL_X + 208, y)
	apply_btn.size = Vector2(58, 40)
	apply_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	apply_btn.add_theme_font_size_override("font_size", 16)
	_style_toggle(apply_btn, true, "8fb059", "4a6331")
	menu.menu.add_child(apply_btn)

	# Quick Unlimited (∞) button
	var unlim_btn := Button.new()
	unlim_btn.text = "∞"
	unlim_btn.tooltip_text = "Unlimited speed"
	unlim_btn.position = Vector2(CTRL_X + 272, y)
	unlim_btn.size = Vector2(56, 40)
	unlim_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	unlim_btn.add_theme_font_size_override("font_size", 20)
	_style_toggle(unlim_btn, cur_kbps == 0, "fff0a8", "955735")
	if cur_kbps == 0:
		for key in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
			unlim_btn.add_theme_color_override(key, INK)
	menu.menu.add_child(unlim_btn)

	var format_input := func(kbps: int, unit: String) -> String:
		if kbps <= 0:
			return ""
		if unit == "MB/s":
			var mb := float(kbps) / 1024.0
			return str(int(round(mb))) if absf(mb - roundf(mb)) < 0.02 else ("%.2f" % mb).rstrip("0").rstrip(".")
		return str(kbps)

	input.text = format_input.call(cur_kbps, saved_unit)

	var commit_speed := func() -> void:
		var raw := input.text.strip_edges()
		var unit := unit_btn.text
		var kbps := 0
		if raw != "":
			# Strip non-numeric characters cleanly except one decimal dot
			var clean := ""
			var has_dot := false
			for i in range(raw.length()):
				var ch := raw[i]
				if ch >= "0" and ch <= "9":
					clean += ch
				elif ch == "." and not has_dot:
					clean += ch
					has_dot = true
			var num := float(clean) if clean != "" and clean != "." else 0.0
			if num > 0.0:
				kbps = int(round(num * 1024.0)) if unit == "MB/s" else int(round(num))
				kbps = clampi(kbps, 16, 1000000)
		input.text = format_input.call(kbps, unit)
		prefs.write("dl_speed_unit", unit)
		prefs.write("dl_speed_limit_kbps", kbps)
		session.update_download_settings({"speed_limit_kbps": kbps})
		var is_unlim := (kbps == 0)
		_style_toggle(unlim_btn, is_unlim, "fff0a8", "955735")
		if is_unlim:
			for key in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
				unlim_btn.add_theme_color_override(key, INK)

	apply_btn.pressed.connect(func():
		prefs.sound.play()
		commit_speed.call()
	)
	input.text_submitted.connect(func(_t):
		prefs.sound.play()
		commit_speed.call()
		input.release_focus()
	)
	input.focus_exited.connect(func():
		commit_speed.call()
	)
	unit_btn.pressed.connect(func():
		prefs.sound.play()
		var next_unit := "KB/s" if unit_btn.text == "MB/s" else "MB/s"
		unit_btn.text = next_unit
		prefs.write("dl_speed_unit", next_unit)
		var existing_kbps := int(session.download_prefs.get("speed_limit_kbps", prefs.read("dl_speed_limit_kbps", 0)))
		if input.text.strip_edges() != "":
			# Convert currently typed speed nicely to the new unit
			commit_speed.call()
		elif existing_kbps > 0:
			input.text = format_input.call(existing_kbps, next_unit)
	)
	unlim_btn.pressed.connect(func():
		prefs.sound.play()
		input.text = ""
		commit_speed.call()
	)


func render(host: CanvasLayer) -> void:
	menu = host
	prefs = menu.prefs
	session = menu.session
	menu._paper(PANEL_X, 62, PANEL_W, 594)
	menu._label("Settings", PANEL_X, 76, PANEL_W, 52, 34, true)

	# 4 evenly centered tabs inside the parchment frame (x = 316..964, center = 640)
	var tabs := ["Audio", "Graphics", "Downloads", "General"]
	for i in range(tabs.size()):
		var title: String = tabs[i]
		var button: Button = menu._button(title, 316 + i * 166, 140, 150, 46, select_tab.bind(title))
		if title == menu.tab:
			button.grab_focus()
			button.add_theme_stylebox_override("normal", menu._style("fff3b4", "955735", 5, 5))

	y = 218
	match menu.tab:
		"Audio":
			# Centered Audio rows (330..950, width 620, exact center = 640)
			for bus in prefs.BUSES:
				var lbl: Label = menu._label(bus, 330, y, 120, 42, 20, false)
				lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
				var slider := HSlider.new()
				slider.size = Vector2(284, 38)
				slider.position = Vector2(466, y + 4)
				slider.step = 1
				slider.value = prefs.read(bus, 75)
				slider.add_theme_stylebox_override("slider", menu._style("bd754d", "733b39", 3, 0))
				slider.add_theme_stylebox_override("grabber_area", menu._style("92ac50", "556134", 3, 0))
				menu.menu.add_child(slider)
				var pct: Label = menu._label(str(int(slider.value)) + "%", 758, y, 66, 42, 18, true)
				slider.value_changed.connect(adjust.bind(bus, pct))
				var muted := bool(prefs.read(bus + "Mute", false))
				var b_name: String = bus
				toggle_pill(834, 114, muted, "Muted", "Mute", func(val: bool):
					prefs.write(b_name + "Mute", val)
					prefs.volume(b_name)
				)
				y += 60
		"Graphics":
			row("Window mode")
			option(["Windowed", "Fullscreen", "Borderless"], prefs.read("mode", 0), display.bind("mode"))
			y += 62
			row("Resolution")
			option(["960 × 540", "1280 × 720", "1600 × 900", "1920 × 1080"], prefs.read("size", 1), display.bind("size"))
			y += 62
			row("Pixel scaling")
			option(["Fit", "Integer"], 1 if prefs.read("integer", false) else 0, display.bind("integer"))
			y += 62
			row("Animation")
			pref_toggle("motion", true, menu._apply_art)
			y += 62
			row("Visual effects")
			pref_toggle("effects", true, menu._apply_art)
		"Downloads":
			var dp: Dictionary = session.download_prefs
			var cur_prov := str(dp.get("provider", prefs.read("dl_provider", "auto")))
			row("Download source")
			segmented_buttons(["Auto", "GitHub", "Ollama"], ["auto", "github", "ollama_registry"], cur_prov, func(pid):
				prefs.write("dl_provider", pid)
				session.update_download_settings({"provider": pid})
			)
			y += 62

			row("Speed limit")
			_render_speed_limit_bar()
			y += 62

			var cur_conn := int(dp.get("max_connections", prefs.read("dl_max_connections", 4)))
			if not cur_conn in CONN_VALUES:
				cur_conn = 4
			row("Parallel streams")
			segmented_buttons(["1", "2", "4", "8"], CONN_VALUES, cur_conn, func(val):
				prefs.write("dl_max_connections", int(val))
				session.update_download_settings({"max_connections": int(val)})
			)
			y += 62

			var cur_resume := bool(dp.get("auto_resume", prefs.read("dl_auto_resume", true)))
			row("Auto-resume")
			toggle_pill(CTRL_X, 148, cur_resume, "On", "Off", func(val: bool):
				prefs.write("dl_auto_resume", val)
				session.update_download_settings({"auto_resume": val})
			)
			y += 64

			row("Manual model file")
			menu._button("Select .gguf Model", CTRL_X, y, CTRL_W, 42, menu._open_model_picker)
		"General":
			y = 236
			row("Check for updates")
			pref_toggle("updates", true, update_preference)
			y += 68
			row("Quiet book imports")
			pref_toggle("quiet_book_imports", false, func(): pass)
			y += 68
			row("Local model")
			var tags := ["", "bundled"]
			var labels := ["Use config.json", "Bundled (Llama 3.2 3B)"]
			for tag in session.profile.get("launcher", {}).get("models", []):
				tags.append("local:" + str(tag))
				labels.append(str(tag))
			var current: String = prefs.read("model", "")
			if not current in tags:
				tags.append(current)
				labels.append(current + " (?)")
			option(labels, tags.find(current), func(i):
				prefs.write("model", tags[i])
				OS.set_environment("RIKO_MODEL", menu.default_env if tags[i] == "" else tags[i])
				if tags[i] == "" and menu.default_env == "":
					OS.unset_environment("RIKO_MODEL")
				menu.model_changed = true
			)
			y += 74
			menu._label(
				"Quiet book imports puts new books straight on the shelf (no doorbell).",
				PANEL_X + 36, y, PANEL_W - 72, 44, 15, true
			)

	# Perfectly centered Back button (640 - 110 = 530)
	menu._button("Back", CENTER_X - 110, 586, 220, 48, menu._back)


func display(i: int, key: String) -> void:
	prefs.write(key, i == 1 if key == "integer" else i)
	prefs.apply_display(menu.get_window())


func adjust(value: float, bus: String, label: Label) -> void:
	label.text = str(int(value)) + "%"
	prefs.write(bus, value)
	prefs.volume(bus)


func select_tab(title: String) -> void:
	menu.tab = title
	menu._show_page("settings")


func update_preference() -> void:
	prefs.apply_startup()
	menu.dismissed = not prefs.read("updates", true)
	if not menu.dismissed and not session.profile.is_empty():
		session.request("/launcher/check")
