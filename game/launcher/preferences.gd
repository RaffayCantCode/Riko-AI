extends RefCounted

const BUSES := ["Master", "Music", "Effects", "Voice", "Ambience"]
const WINDOWS := [Vector2i(960,540),Vector2i(1280,720),Vector2i(1600,900),Vector2i(1920,1080)]
var values := ConfigFile.new()
var path := "user://roommate.cfg"
var sound := AudioStreamPlayer.new()

func read(key: String, fallback):
	return values.get_value("room",key,fallback)

func write(key: String, value: Variant) -> void:
	values.set_value("room",key,value)
	values.save(path)

func boot(node: Node) -> void:
	var profile := OS.get_environment("RIKO_DATA_DIR")
	if profile != "":
		DirAccess.make_dir_recursive_absolute(profile)
		path = profile.path_join("launcher.cfg")
	values.load(path)
	for bus in BUSES:
		if AudioServer.get_bus_index(bus) < 0:
			AudioServer.add_bus()
			AudioServer.set_bus_name(AudioServer.bus_count-1,bus)
			AudioServer.set_bus_send(AudioServer.bus_count-1,"Master")
		volume(bus)
	sound.bus = "Effects"
	var wave := AudioStreamWAV.new()
	wave.mix_rate = 22050
	wave.format = AudioStreamWAV.FORMAT_16_BITS
	var pcm := PackedByteArray()
	pcm.resize(4800)
	for i in 2400:
		var pitch := 660 if i < 980 else 880
		pcm.encode_s16(i*2,int(2300*sin(TAU*i*pitch/22050.0)*pow(1.0-i/2400.0,2)))
	wave.data = pcm
	sound.stream = wave
	node.add_child(sound)
	apply_display(node.get_window())
	apply_startup()

func volume(bus: String) -> void:
	var index := AudioServer.get_bus_index(bus)
	AudioServer.set_bus_volume_db(index,linear_to_db(maxf(.00001,float(read(bus,75))/100)))
	AudioServer.set_bus_mute(index,read(bus+"Mute",false))

func apply_startup() -> void:
	OS.set_environment("RIKO_CHECK_UPDATES","1" if read("updates",true) else "0")
	if read("model","") != "":
		OS.set_environment("RIKO_MODEL",read("model",""))

func apply_display(win: Window) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var mode := int(read("mode",0))
	win.content_scale_stretch = Window.CONTENT_SCALE_STRETCH_INTEGER if read("integer",false) else Window.CONTENT_SCALE_STRETCH_FRACTIONAL
	win.mode = Window.MODE_FULLSCREEN if mode == 1 else Window.MODE_WINDOWED
	win.borderless = mode == 2
	if mode != 1 and values.has_section_key("room","size"):
		win.size = WINDOWS[int(read("size",1))]
		win.move_to_center()

