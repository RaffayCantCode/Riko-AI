extends Node2D
class_name DayNightCycle

## Riko's living in-world Day/Night cycle (independent of wall-clock time):
## - Smoothly transitions Morning -> Daytime -> Golden Sunset -> Starry Night
## - Renders an animated pixel sky (sun, drifting clouds, sunset, crescent moon & twinkling stars)
##   neatly behind the wooden window muntins + a soft floor sunbeam during daylight.
## - Smoothly modulates room ambient lighting and automatically brightens the warm lamps at dusk/night!

signal phase_changed(phase_name: String, icon: String)

# Full in-world day+night cycle duration in seconds (8 minutes = 480s)
@export var cycle_duration_seconds: float = 480.0

# 0.00..0.20 Dawn/Morning, 0.20..0.55 Daytime, 0.55..0.72 Sunset/Evening, 0.72..1.00 Starry Night
var time_of_day: float = 0.26 # Start in bright cozy morning/daytime!

var _cloud_t: float = 0.0
var _last_phase: String = ""

# Window glass rectangle in world coordinates (matches room_backdrop.png placed at (240, 122))
const WIN_RECT := Rect2(229, 43, 22, 24)
const WOOD_MUNTIN := Color("#683f2e")


func _ready() -> void:
	z_index = 1
	_emit_phase_if_changed()


func set_time_of_day(t: float) -> void:
	time_of_day = fposmod(t, 1.0)
	_emit_phase_if_changed()
	queue_redraw()


func advance_phase_preview() -> void:
	# Lets the user smoothly hop to the next time-of-day phase (Morning -> Day -> Sunset -> Night)
	if time_of_day < 0.20:
		time_of_day = 0.34
	elif time_of_day < 0.55:
		time_of_day = 0.63
	elif time_of_day < 0.72:
		time_of_day = 0.85
	else:
		time_of_day = 0.12
	_emit_phase_if_changed()
	queue_redraw()


func get_phase_name() -> String:
	if time_of_day < 0.20:
		return "Morning"
	elif time_of_day < 0.55:
		return "Daytime"
	elif time_of_day < 0.72:
		return "Evening"
	return "Night"


func get_phase_icon() -> String:
	if time_of_day < 0.20:
		return "☀"
	elif time_of_day < 0.55:
		return "☀"
	elif time_of_day < 0.72:
		return "◐"
	return "☾"


func is_nighttime() -> bool:
	return time_of_day >= 0.72 or time_of_day < 0.06


func get_room_ambient_tint() -> Color:
	# Cozy readable room lighting across all 4 phases (never too dark to see Riko!)
	var c_morning := Color(1.0, 0.96, 0.90, 1.0)
	var c_day := Color(1.0, 0.99, 0.96, 1.0)
	var c_sunset := Color(1.0, 0.85, 0.74, 1.0)
	var c_night := Color(0.74, 0.76, 0.90, 1.0)

	if time_of_day < 0.20:
		return c_night.lerp(c_morning, clampf(time_of_day / 0.12, 0.0, 1.0)) if time_of_day < 0.12 else c_morning.lerp(c_day, (time_of_day - 0.12) / 0.08)
	elif time_of_day < 0.55:
		return c_day
	elif time_of_day < 0.72:
		var k := (time_of_day - 0.55) / 0.17
		return c_day.lerp(c_sunset, clampf(k * 1.4, 0.0, 1.0)) if k < 0.65 else c_sunset.lerp(c_night, (k - 0.65) / 0.35)
	else:
		if time_of_day > 0.94:
			return c_night.lerp(c_morning, (time_of_day - 0.94) / 0.06)
		return c_night


func get_lamp_intensity() -> float:
	# Lamps glow softly during day and turn bright, warm, and cozy at dusk & night!
	if time_of_day >= 0.22 and time_of_day <= 0.54:
		return 0.14
	elif time_of_day > 0.54 and time_of_day < 0.72:
		return lerpf(0.14, 0.54, (time_of_day - 0.54) / 0.18)
	elif time_of_day >= 0.72 and time_of_day <= 0.94:
		return 0.56
	else:
		# Dawn transition
		var t := time_of_day if time_of_day < 0.22 else (time_of_day - 1.0)
		return lerpf(0.56, 0.14, clampf((t + 0.06) / 0.28, 0.0, 1.0))


func _process(delta: float) -> void:
	time_of_day = fposmod(time_of_day + delta / maxf(30.0, cycle_duration_seconds), 1.0)
	_cloud_t += delta
	_emit_phase_if_changed()
	queue_redraw()


func _emit_phase_if_changed() -> void:
	var p := get_phase_name()
	if p != _last_phase:
		_last_phase = p
		phase_changed.emit(p, get_phase_icon())


func _get_sky_colors() -> Array[Color]:
	var top_morning := Color("#6ea4d6")
	var bot_morning := Color("#f5c29b")
	var top_day := Color("#5aa2e0")
	var bot_day := Color("#a8d8f5")
	var top_sunset := Color("#5b4a7a")
	var bot_sunset := Color("#eb8b5e")
	var top_night := Color("#202a4a")
	var bot_night := Color("#344570")

	if time_of_day < 0.14:
		var k := clampf(time_of_day / 0.14, 0.0, 1.0)
		return [top_night.lerp(top_morning, k), bot_night.lerp(bot_morning, k)]
	elif time_of_day < 0.24:
		var k := (time_of_day - 0.14) / 0.10
		return [top_morning.lerp(top_day, k), bot_morning.lerp(bot_day, k)]
	elif time_of_day < 0.54:
		return [top_day, bot_day]
	elif time_of_day < 0.65:
		var k := (time_of_day - 0.54) / 0.11
		return [top_day.lerp(top_sunset, k), bot_day.lerp(bot_sunset, k)]
	elif time_of_day < 0.74:
		var k := (time_of_day - 0.65) / 0.09
		return [top_sunset.lerp(top_night, k), bot_sunset.lerp(bot_night, k)]
	elif time_of_day > 0.94:
		var k := (time_of_day - 0.94) / 0.06
		return [top_night.lerp(top_morning, k), bot_night.lerp(bot_morning, k)]
	return [top_night, bot_night]


func _draw() -> void:
	var sky := _get_sky_colors()
	var top_c: Color = sky[0]
	var bot_c: Color = sky[1]

	# Draw 2-band pixel sky inside window panes
	draw_rect(Rect2(WIN_RECT.position, Vector2(WIN_RECT.size.x, 12)), top_c)
	draw_rect(Rect2(WIN_RECT.position + Vector2(0, 12), Vector2(WIN_RECT.size.x, 12)), bot_c)

	# Sun + drifting pixel clouds during Morning / Day / Sunset
	if time_of_day >= 0.08 and time_of_day <= 0.70:
		var sun_p := clampf((time_of_day - 0.08) / 0.62, 0.0, 1.0)
		var sun_x := roundf(WIN_RECT.position.x + 3.0 + sun_p * 14.0)
		var sun_y := roundf(WIN_RECT.position.y + 16.0 - sin(sun_p * PI) * 11.0)
		var sun_col := Color("#ffe99c") if sun_p < 0.78 else Color("#ffb26b")
		draw_rect(Rect2(sun_x, sun_y, 3, 3), sun_col)

		# Tiny drifting pixel cloud
		var cx := WIN_RECT.position.x + fposmod(_cloud_t * 1.4, WIN_RECT.size.x - 4.0)
		var cloud_alpha := 0.88 if time_of_day < 0.56 else 0.55
		draw_rect(Rect2(floorf(cx), WIN_RECT.position.y + 6, 5, 2), Color(0.98, 0.97, 0.95, cloud_alpha))
		draw_rect(Rect2(floorf(cx) + 1, WIN_RECT.position.y + 5, 3, 1), Color(0.98, 0.97, 0.95, cloud_alpha))

	# Twinkling stars + crescent moon at Dusk / Night
	if time_of_day >= 0.66 or time_of_day <= 0.12:
		var night_a := 1.0
		if time_of_day >= 0.66 and time_of_day < 0.74:
			night_a = (time_of_day - 0.66) / 0.08
		elif time_of_day > 0.04 and time_of_day <= 0.12:
			night_a = 1.0 - (time_of_day - 0.04) / 0.08

		var stars := [
			Vector2(3, 4), Vector2(10, 7), Vector2(17, 5), Vector2(6, 15), Vector2(15, 17)
		]
		for i in range(stars.size()):
			var tw := 0.55 + 0.45 * sin(_cloud_t * 2.4 + float(i) * 1.7)
			draw_rect(Rect2(WIN_RECT.position + stars[i], Vector2(1, 1)), Color(1.0, 0.96, 0.82, night_a * tw))

		# Crescent moon
		var mp := WIN_RECT.position + Vector2(15, 3)
		draw_rect(Rect2(mp, Vector2(4, 4)), Color(1.0, 0.93, 0.68, night_a))
		draw_rect(Rect2(mp + Vector2(-1, 0), Vector2(2, 2)), top_c)

	# Re-draw crisp wooden window muntins over the sky so the sky sits behind the glass!
	draw_rect(Rect2(239, 43, 2, 24), WOOD_MUNTIN)
	draw_rect(Rect2(229, 54, 22, 2), WOOD_MUNTIN)

	# Soft warm angled sunlight beam on the wooden floor during daytime & golden hour
	if time_of_day >= 0.12 and time_of_day <= 0.68:
		var beam_a := 0.11
		var beam_col := Color(1.0, 0.95, 0.78, beam_a)
		if time_of_day < 0.22:
			beam_a = lerpf(0.0, 0.12, (time_of_day - 0.12) / 0.10)
			beam_col = Color(1.0, 0.88, 0.70, beam_a)
		elif time_of_day > 0.54:
			beam_a = lerpf(0.14, 0.0, (time_of_day - 0.54) / 0.14)
			beam_col = Color(1.0, 0.72, 0.46, beam_a)

		var poly := PackedVector2Array([
			Vector2(229, 86),
			Vector2(251, 86),
			Vector2(272, 134),
			Vector2(224, 134),
		])
		draw_colored_polygon(poly, beam_col)
