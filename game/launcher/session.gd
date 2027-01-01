extends Node

# The room still owns its needs and time. The launcher coordinates setup,
# model downloads, cancellation, manual GGUF import, and settings cleanly.
var brain: BrainClient
var profile := {}
var details := {}
var download_prefs := {}
var _pending_download_prefs := {}
var providers := []
var installing := false
var cancelled := false
var selecting_model := false
var model_installed := false
var can_resume := false
var partial_bytes := 0
var offline_for := 0.0
var poll_in := 0.0
var polling := true
var error := ""
var want_enter_room := false

signal changed
signal room_ready


func bind(client: BrainClient) -> void:
	brain = client
	brain.process_mode = Node.PROCESS_MODE_ALWAYS
	brain.profile_updated.connect(on_profile)
	brain.health_updated.connect(func(online, _linked, _model, _day, _name):
		if not online:
			profile = {}
	)
	brain.update_apply_started.connect(func(): get_tree().quit())


func _process(delta: float) -> void:
	if not polling or not is_instance_valid(brain):
		return
	if profile.is_empty():
		offline_for += delta
		if offline_for > 14 and error == "":
			error = "Room service unavailable. Extract the full ZIP and try Repair."
			changed.emit()
	poll_in -= delta
	if poll_in <= 0:
		brain.check_health()
		var st_now := str(details.get("state", ""))
		var fast := installing or selecting_model or profile.is_empty() or st_now in ["downloading", "verifying", "loading", "checking", "connecting"]
		poll_in = 0.55 if fast else 5.0


func on_profile(data: Dictionary) -> void:
	var first := profile.is_empty()
	offline_for = 0
	profile = data
	details = data.get("setup", {})
	var launcher_meta: Dictionary = data.get("launcher", {})
	if launcher_meta.has("download_prefs") and launcher_meta["download_prefs"] is Dictionary:
		download_prefs = launcher_meta["download_prefs"]
	if not _pending_download_prefs.is_empty():
		var queued := _pending_download_prefs.duplicate()
		_pending_download_prefs.clear()
		update_download_settings(queued)
	if launcher_meta.has("providers") and launcher_meta["providers"] is Array:
		providers = launcher_meta["providers"]

	model_installed = bool(details.get("model_installed", launcher_meta.get("model_installed", false)))
	can_resume = bool(details.get("can_resume", launcher_meta.get("can_resume", false)))
	partial_bytes = int(details.get("partial_bytes", launcher_meta.get("partial_bytes", 0)))

	# Fallback check: if using a local Ollama model that is already present in available_models
	if not model_installed and data.get("ollama_connected", false):
		var entries: Array = data.get("available_models", [])
		var active := str(data.get("model", "")).to_lower()
		if active != "" and entries.any(func(v): return str(v).to_lower() in [active, active + ":latest"]):
			model_installed = true

	if first:
		error = ""

	var st := str(details.get("state", "waiting"))
	# If the backend auto-started the first-time download on launch, surface the setup UI automatically
	if st in ["downloading", "verifying"] and not cancelled and not installing and not selecting_model:
		installing = true

	if st == "cancelled":
		cancelled = true
		installing = false
		error = str(details.get("error", "Download cancelled. A compatible AI model is required to use Riko AI."))
	elif st in ["failed", "error"]:
		installing = false
		error = str(details.get("error", "Check your connection and retry."))
	elif st == "ready":
		cancelled = false
		if installing or want_enter_room:
			if data.get("ollama_connected", false) and model_installed:
				installing = false
				want_enter_room = false
				room_ready.emit()
			else:
				installing = false
				error = "Lost contact with Ollama. Retry the connection."
	elif installing and st == "waiting" and first:
		request("/launcher/start")

	changed.emit()


func is_actively_downloading() -> bool:
	var st := str(details.get("state", ""))
	return st in ["downloading", "verifying", "checking", "installing"] and not cancelled


func request(route: String, payload := {}, timeout_sec: float = 8.0) -> Dictionary:
	var req := HTTPRequest.new()
	req.timeout = timeout_sec
	add_child(req)
	var code := req.request(
		brain.base_url + route,
		PackedStringArray(["Content-Type: application/json"]),
		HTTPClient.METHOD_POST,
		JSON.stringify(payload)
	)
	var parsed := {}
	if code == OK:
		var result = await req.request_completed
		if result[1] == 200:
			var body_str: String = result[3].get_string_from_utf8()
			var j = JSON.parse_string(body_str)
			if j is Dictionary:
				parsed = j
		else:
			error = "The room couldn't be reached. Try Repair."
			changed.emit()
	else:
		error = "The local service isn't responding. Try Repair."
		changed.emit()
	req.queue_free()
	poll_in = 0
	return parsed


func start() -> void:
	polling = true
	cancelled = false
	want_enter_room = true
	if installing and error == "":
		return
	installing = true
	if error != "" and (profile.is_empty() or not profile.get("ollama_connected", false)):
		restart()
		return
	error = ""
	if not profile.is_empty():
		request("/launcher/start")
	poll_in = 0
	changed.emit()


func retry_download() -> void:
	polling = true
	cancelled = false
	installing = true
	want_enter_room = true
	error = ""
	if profile.is_empty():
		restart()
		return
	request("/launcher/retry")
	poll_in = 0
	changed.emit()


func cancel_download() -> void:
	polling = true
	cancelled = true
	installing = false
	want_enter_room = false
	error = "Download cancelled. A compatible AI model is required to use Riko AI."
	changed.emit()
	if not profile.is_empty():
		var res := await request("/launcher/cancel", {}, 8.0)
		if not res.is_empty():
			details = res
			can_resume = bool(res.get("can_resume", can_resume))
			partial_bytes = int(res.get("partial_bytes", partial_bytes))
			changed.emit()


func update_download_settings(updates: Dictionary) -> void:
	for k in updates.keys():
		download_prefs[k] = updates[k]
	if profile.is_empty():
		for k in updates.keys():
			_pending_download_prefs[k] = updates[k]
		changed.emit()
		return
	var res := await request("/launcher/download-settings", updates, 6.0)
	if res.has("prefs") and res["prefs"] is Dictionary:
		download_prefs = res["prefs"]
	changed.emit()


func select_manual_model(file_path: String) -> void:
	if file_path.strip_edges() == "":
		return
	polling = true
	selecting_model = true
	cancelled = false
	installing = true
	want_enter_room = true
	error = ""
	details["state"] = "verifying"
	details["message"] = "Validating selected model..."
	changed.emit()

	var res := await request("/launcher/select-model", {"file_path": file_path}, 180.0)
	selecting_model = false
	if res.get("ok", false):
		model_installed = true
		cancelled = false
		installing = false
		error = ""
		if res.has("setup") and res["setup"] is Dictionary:
			details = res["setup"]
		changed.emit()
		brain.check_health()
		room_ready.emit()
	else:
		installing = false
		want_enter_room = false
		error = str(res.get("message", "Selected file is not a valid compatible GGUF model."))
		if res.has("setup") and res["setup"] is Dictionary:
			details = res["setup"]
		changed.emit()


func restart() -> void:
	profile = {}
	details = {}
	error = ""
	offline_for = 0
	polling = true
	brain.shutdown_managed_backend()
	poll_in = 0.6
	changed.emit()


func save_room(room: Node, timeout_sec: float = 5.0) -> bool:
	var request_node := HTTPRequest.new()
	add_child(request_node)
	request_node.timeout = timeout_sec
	var data := {
		"room_saved": true,
		"needs": room.autonomy.get_needs_dict(),
		"time_of_day": room.day_night.time_of_day,
		"room_position": [room.riko.position.x, room.riko.position.y],
	}
	var ok := request_node.request(
		brain.base_url + "/state",
		PackedStringArray(["Content-Type: application/json"]),
		HTTPClient.METHOD_POST,
		JSON.stringify({"state": data})
	) == OK
	if ok:
		var res = await request_node.request_completed
		ok = res[1] == 200
	request_node.queue_free()
	return ok
