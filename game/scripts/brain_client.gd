extends Node
class_name BrainClient

## Unified Local Brain Manager + HTTP Client:
## - Automatically launches Riko's Python Brain invisibly (via pythonw.exe, no console window!)
##   on startup if not already running, and cleanly shuts it down when you close the app.
## - Also ensures local Ollama is awake in the background.
## - Exposes clean async signals for chat, state, Day counter, and living bookshelf.

signal setup_changed(info: Dictionary)
signal profile_updated(info: Dictionary)
signal health_updated(online: bool, ollama_connected: bool, model_name: String, day_number: int, companion_name: String)
signal reply_received(reply: String, emotion: String, model_name: String)
signal request_failed(reason: String)
signal state_loaded(state: Dictionary, day_info: Dictionary)
signal book_ingested(title: String, chunks: int)
signal book_ingest_failed(reason: String)
signal books_updated(books: Array)
signal book_deliveries_arrived(deliveries: Array)
signal book_indexing_updated(jobs: Array, capabilities: Dictionary)
signal spontaneous_reaction(reply: String, emotion: String)
signal reading_progressed(book: Dictionary)
signal update_status_changed(info: Dictionary)
signal update_apply_started()

@export var base_url: String = "http://127.0.0.1:8765"
@export var auto_manage_backend: bool = true

var _health_req: HTTPRequest
var _chat_req: HTTPRequest
var _state_get_req: HTTPRequest
var _state_post_req: HTTPRequest
var _book_req: HTTPRequest
var _books_list_req: HTTPRequest
var _deliveries_req: HTTPRequest
var _read_tick_req: HTTPRequest
var _update_apply_req: HTTPRequest

var _managed_brain_pid: int = -1
var _managed_ollama_pid: int = -1
var _weight_digest := ""
var _model_cache_dir: String = ""
var _spawn_attempted: bool = false
var is_busy: bool = false
var books_dir: String = ""
var _book_ingest_queue: Array[Dictionary] = []


func _ready() -> void:
	_health_req = HTTPRequest.new()
	_health_req.timeout = 3.0
	add_child(_health_req)
	_health_req.request_completed.connect(_on_health_completed)

	_chat_req = HTTPRequest.new()
	_chat_req.timeout = 90.0
	add_child(_chat_req)
	_chat_req.request_completed.connect(_on_chat_completed)

	_state_get_req = HTTPRequest.new()
	_state_get_req.timeout = 4.0
	add_child(_state_get_req)
	_state_get_req.request_completed.connect(_on_state_loaded)

	_state_post_req = HTTPRequest.new()
	_state_post_req.timeout = 4.0
	add_child(_state_post_req)

	_book_req = HTTPRequest.new()
	_book_req.timeout = 120.0
	add_child(_book_req)
	_book_req.request_completed.connect(_on_book_ingested)

	_books_list_req = HTTPRequest.new()
	_books_list_req.timeout = 5.0
	add_child(_books_list_req)
	_books_list_req.request_completed.connect(_on_books_listed)

	_deliveries_req = HTTPRequest.new()
	_deliveries_req.timeout = 4.0
	add_child(_deliveries_req)
	_deliveries_req.request_completed.connect(_on_deliveries_completed)

	_read_tick_req = HTTPRequest.new()
	_read_tick_req.timeout = 5.0
	add_child(_read_tick_req)
	_read_tick_req.request_completed.connect(_on_read_tick_completed)

	_update_apply_req = HTTPRequest.new()
	_update_apply_req.timeout = 5.0
	add_child(_update_apply_req)
	_update_apply_req.request_completed.connect(_on_update_apply_completed)

	# Boot Riko's invisible local brain right away on app launch (no separate window!)
	# Probe before spawning so an existing service keeps its ownership.
	if get_parent().has_node("Launcher") and not Array(OS.get_cmdline_user_args()).any(func(arg): return arg.begins_with("--screenshot=") or arg.begins_with("--record-demo=")):
		OS.set_environment("RIKO_LAUNCHER", "1")
	check_health()



func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE or (what == NOTIFICATION_WM_CLOSE_REQUEST and not get_parent().has_node("Launcher")):
		shutdown_managed_backend()


func _exit_tree() -> void:
	shutdown_managed_backend()


func _get_repo_root() -> String:
	var game_dir := ProjectSettings.globalize_path("res://").trim_suffix("/").trim_suffix("\\")
	return game_dir.get_base_dir()


func _try_spawn_brain_silently() -> void:
	if _spawn_attempted and _managed_brain_pid > 0 and not OS.is_process_running(_managed_brain_pid):
		_managed_brain_pid = -1
		shutdown_managed_backend()
	if not auto_manage_backend or _spawn_attempted:
		return
	_spawn_attempted = true

	var exe_dir := OS.get_executable_path().get_base_dir()
	var repo_root := _get_repo_root()

	# 1. Start bundled Ollama (prefers clean `brain/ollama/` layout, falls back to legacy root `ollama/`)
	var bundled_ollama := exe_dir.path_join("brain/ollama/ollama.exe")
	var bundled_models := exe_dir.path_join("brain/ollama/models")
	if not FileAccess.file_exists(bundled_ollama):
		bundled_ollama = exe_dir.path_join("ollama/ollama.exe")
		bundled_models = exe_dir.path_join("ollama/models")
	if FileAccess.file_exists(bundled_ollama):
		if DirAccess.dir_exists_absolute(bundled_models):
			# Cache weights outside the install folder so new versions reuse them.
			var cache_root := OS.get_environment("RIKO_DATA_DIR")
			if cache_root.is_empty():
				cache_root = OS.get_environment("LOCALAPPDATA").path_join("Riko AI")
			var cache := cache_root.path_join("models")
			_model_cache_dir = cache
			DirAccess.make_dir_recursive_absolute(cache)
			var manifest := bundled_models.path_join("manifests/registry.ollama.ai/library/llama3.2/3b")
			if FileAccess.file_exists(manifest):
				var image = JSON.parse_string(FileAccess.get_file_as_string(manifest))
				if image is Dictionary:
					for item in image.get("layers", []):
						if str(item.get("mediaType", "")).ends_with(".model"):
							_weight_digest = str(item.get("digest", "")).trim_prefix("sha256:")
			OS.set_environment("RIKO_MODEL_SEED", bundled_models)
			OS.set_environment("OLLAMA_MODELS", cache)
			OS.set_environment("OLLAMA_HOST", "127.0.0.1:11439")
			OS.set_environment("OLLAMA_NO_CLOUD", "1")
			OS.set_environment("OLLAMA_VULKAN", "1")
			OS.set_environment("OLLAMA_NUM_PARALLEL", "1")
			OS.set_environment("OLLAMA_MAX_LOADED_MODELS", "1")
			# Store attention history in 8-bit form while keeping the same weights and context length.
			OS.set_environment("OLLAMA_FLASH_ATTENTION", "1")
			OS.set_environment("OLLAMA_KV_CACHE_TYPE", "q8_0")
			OS.set_environment("RIKO_BUNDLED", "1")
		_managed_ollama_pid = OS.create_process(bundled_ollama, PackedStringArray(["serve"]), false)
	else:
		var local_app := OS.get_environment("LOCALAPPDATA")
		if local_app != "":
			var sys_ollama := local_app.path_join("Programs/Ollama/ollama.exe")
			if FileAccess.file_exists(sys_ollama):
				_managed_ollama_pid = OS.create_process(sys_ollama, PackedStringArray(["serve"]), false)

	# 2. Start bundled standalone brain_server.exe (prefers instant-boot `brain/server/brain_server.exe`)
	var parent_arg := "--parent-pid=%d" % OS.get_process_id()
	var bundled_brain := exe_dir.path_join("brain/server/brain_server.exe")
	if not FileAccess.file_exists(bundled_brain):
		bundled_brain = exe_dir.path_join("brain/brain_server.exe")
	if not FileAccess.file_exists(bundled_brain):
		bundled_brain = exe_dir.path_join("brain_server.exe")
	if FileAccess.file_exists(bundled_brain):
		_managed_brain_pid = OS.create_process(bundled_brain, PackedStringArray([parent_arg]), false)
		return

	var pythonw := repo_root.path_join(".venv/Scripts/pythonw.exe")
	var python_exe := pythonw if FileAccess.file_exists(pythonw) else repo_root.path_join(".venv/Scripts/python.exe")
	var script_path := repo_root.path_join("brain/run_silent.py")
	if FileAccess.file_exists(python_exe) and FileAccess.file_exists(script_path):
		_managed_brain_pid = OS.create_process(python_exe, PackedStringArray([script_path, parent_arg]), false)


func shutdown_managed_backend() -> void:
	if _managed_brain_pid > 0 and OS.is_process_running(_managed_brain_pid):
		if OS.get_name() == "Windows":
			OS.execute("taskkill", PackedStringArray(["/PID", str(_managed_brain_pid), "/T", "/F"]))
		else:
			OS.kill(_managed_brain_pid)
		_managed_brain_pid = -1
	if _managed_ollama_pid > 0 and OS.is_process_running(_managed_ollama_pid):
		if OS.get_name() == "Windows":
			OS.execute("taskkill", PackedStringArray(["/PID", str(_managed_ollama_pid), "/T", "/F"]))
		else:
			OS.kill(_managed_ollama_pid)
		_managed_ollama_pid = -1
	# Preserve partial downloads (.part / .part.json) on app closure so users can resume safely on next launch!
	_managed_ollama_pid = -1
	_managed_brain_pid = -1
	_spawn_attempted = false


func check_health() -> void:
	if _health_req.get_http_client_status() != HTTPClient.STATUS_DISCONNECTED:
		return
	var err := _health_req.request(base_url + "/health")
	if err != OK:
		_try_spawn_brain_silently()
		health_updated.emit(false, false, "", 0, "")


func load_state() -> void:
	if _state_get_req.get_http_client_status() != HTTPClient.STATUS_DISCONNECTED:
		return
	_state_get_req.request(base_url + "/state")


func save_state(state_dict: Dictionary) -> void:
	if _state_post_req.get_http_client_status() != HTTPClient.STATUS_DISCONNECTED:
		return
	var payload := JSON.stringify({"state": state_dict})
	var headers := PackedStringArray(["Content-Type: application/json"])
	_state_post_req.request(base_url + "/state", headers, HTTPClient.METHOD_POST, payload)


func send_message(text: String, activity: String = "Idle", room_context: String = "", recording_safe: bool = false) -> void:
	if is_busy:
		return
	is_busy = true
	var payload := JSON.stringify({
		"message": text,
		"activity": activity,
		"room_context": room_context,
		"recording_safe": recording_safe,
	})
	var headers := PackedStringArray(["Content-Type: application/json"])
	var err := _chat_req.request(base_url + "/chat", headers, HTTPClient.METHOD_POST, payload)
	if err != OK:
		is_busy = false
		request_failed.emit("Riko's brain is still waking up—try again in a moment.")


func ingest_book(file_path: String, is_private: bool = false) -> void:
	_book_ingest_queue.append({"file_path": file_path, "is_private": is_private})
	_pump_book_ingest_queue()


func _pump_book_ingest_queue() -> void:
	if _book_ingest_queue.is_empty():
		return
	if _book_req.get_http_client_status() != HTTPClient.STATUS_DISCONNECTED:
		return
	var next_item: Dictionary = _book_ingest_queue.pop_front()
	var payload := JSON.stringify({
		"file_path": str(next_item.get("file_path", "")),
		"is_private": bool(next_item.get("is_private", false)),
	})
	var headers := PackedStringArray(["Content-Type: application/json"])
	var err := _book_req.request(base_url + "/books/ingest", headers, HTTPClient.METHOD_POST, payload)
	if err != OK:
		book_ingest_failed.emit("Could not reach Riko's bookshelf right now.")
		_book_ingest_queue.clear()


func fetch_books(recording_safe: bool = false) -> void:
	if _books_list_req.get_http_client_status() != HTTPClient.STATUS_DISCONNECTED:
		return
	var qs := "?recording_safe=true" if recording_safe else ""
	_books_list_req.request(base_url + "/books" + qs)


func fetch_deliveries() -> void:
	if _deliveries_req.get_http_client_status() != HTTPClient.STATUS_DISCONNECTED:
		return
	_deliveries_req.request(base_url + "/books/deliveries")


func request_book_reaction(title: String, doc_type: String, file_format: String, already_reading: bool, is_stack: bool = false) -> void:
	var req := HTTPRequest.new()
	req.timeout = 25.0
	add_child(req)
	req.request_completed.connect(func(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray):
		req.queue_free()
		if result != HTTPRequest.RESULT_SUCCESS or code != 200:
			return
		var parsed = JSON.parse_string(body.get_string_from_utf8())
		if parsed is Dictionary and str(parsed.get("reply", "")).strip_edges() != "":
			spontaneous_reaction.emit(str(parsed["reply"]), str(parsed.get("emotion", "happy")))
	)
	var payload := JSON.stringify({
		"title": title,
		"doc_type": doc_type,
		"file_format": file_format,
		"already_reading": already_reading,
		"is_stack": is_stack,
	})
	if req.request(base_url + "/books/react", PackedStringArray(["Content-Type: application/json"]), HTTPClient.METHOD_POST, payload) != OK:
		req.queue_free()


func request_interact_reaction(interaction: String, prev_activity: String, energy: float, was_dizzy: bool) -> void:
	var req := HTTPRequest.new()
	req.timeout = 20.0
	add_child(req)
	req.request_completed.connect(func(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray):
		req.queue_free()
		if result != HTTPRequest.RESULT_SUCCESS or code != 200:
			return
		var parsed = JSON.parse_string(body.get_string_from_utf8())
		if parsed is Dictionary and str(parsed.get("reply", "")).strip_edges() != "":
			spontaneous_reaction.emit(str(parsed["reply"]), str(parsed.get("emotion", "talk")))
	)
	var payload := JSON.stringify({
		"interaction": interaction,
		"prev_activity": prev_activity,
		"energy": energy,
		"was_dizzy": was_dizzy,
	})
	if req.request(base_url + "/interact/react", PackedStringArray(["Content-Type: application/json"]), HTTPClient.METHOD_POST, payload) != OK:
		req.queue_free()


func send_read_tick() -> void:
	if _read_tick_req.get_http_client_status() != HTTPClient.STATUS_DISCONNECTED:
		return
	_read_tick_req.request(base_url + "/books/read_tick", PackedStringArray(), HTTPClient.METHOD_POST, "")


func apply_update() -> void:
	if _update_apply_req.get_http_client_status() != HTTPClient.STATUS_DISCONNECTED:
		return
	var payload := JSON.stringify({
		"app_dir": OS.get_executable_path().get_base_dir(),
		"app_pid": OS.get_process_id(),
	})
	var headers := PackedStringArray(["Content-Type: application/json"])
	_update_apply_req.request(base_url + "/update/apply", headers, HTTPClient.METHOD_POST, payload)


func _on_update_apply_completed(result: int, response_code: int, _headers: PackedStringArray, _body: PackedByteArray) -> void:
	if result == HTTPRequest.RESULT_SUCCESS and response_code == 200:
		update_apply_started.emit()


func _on_health_completed(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or response_code != 200:
		_try_spawn_brain_silently()
		health_updated.emit(false, false, "", 0, "")
		return
	var parsed = JSON.parse_string(body.get_string_from_utf8())
	if typeof(parsed) != TYPE_DICTIONARY:
		health_updated.emit(false, false, "", 0, "")
		return
	profile_updated.emit(parsed)
	setup_changed.emit(parsed.get("setup", {}))
	var day_num := 1
	if typeof(parsed.get("day_info")) == TYPE_DICTIONARY:
		day_num = int(parsed["day_info"].get("day_number", 1))
	if typeof(parsed.get("update")) == TYPE_DICTIONARY:
		update_status_changed.emit(parsed["update"])
	health_updated.emit(
		true,
		bool(parsed.get("ollama_connected", false)),
		str(parsed.get("model", "")),
		day_num,
		str(parsed.get("companion", "Riko"))
	)


func _on_book_ingested(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	var body_text := body.get_string_from_utf8()
	if result != HTTPRequest.RESULT_SUCCESS or response_code != 200:
		var detail := "Could not read that file."
		var err_parsed = JSON.parse_string(body_text)
		if typeof(err_parsed) == TYPE_DICTIONARY and err_parsed.has("detail"):
			detail = str(err_parsed["detail"])
		book_ingest_failed.emit(detail)
		call_deferred("_pump_book_ingest_queue")
		return
	var parsed = JSON.parse_string(body_text)
	if typeof(parsed) == TYPE_DICTIONARY:
		book_ingested.emit(str(parsed.get("title", "Book")), int(parsed.get("chunks", 0)))
	call_deferred("_pump_book_ingest_queue")


func _on_books_listed(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or response_code != 200:
		return
	var parsed = JSON.parse_string(body.get_string_from_utf8())
	if typeof(parsed) == TYPE_DICTIONARY and parsed.has("books") and typeof(parsed["books"]) == TYPE_ARRAY:
		if parsed.has("books_dir") and str(parsed["books_dir"]) != "":
			books_dir = str(parsed["books_dir"])
		books_updated.emit(parsed["books"])
		var jobs: Array = parsed.get("indexing_jobs", []) if parsed.get("indexing_jobs") is Array else []
		var caps: Dictionary = parsed.get("vision_capabilities", {}) if parsed.get("vision_capabilities") is Dictionary else {}
		book_indexing_updated.emit(jobs, caps)
		if int(parsed.get("pending_deliveries", 0)) > 0:
			fetch_deliveries()


func _on_deliveries_completed(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or response_code != 200:
		return
	var parsed = JSON.parse_string(body.get_string_from_utf8())
	if typeof(parsed) == TYPE_DICTIONARY and parsed.get("deliveries") is Array:
		var items: Array = parsed["deliveries"]
		if not items.is_empty():
			book_deliveries_arrived.emit(items)


func _on_read_tick_completed(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or response_code != 200:
		return
	var parsed = JSON.parse_string(body.get_string_from_utf8())
	if typeof(parsed) == TYPE_DICTIONARY and typeof(parsed.get("book")) == TYPE_DICTIONARY:
		reading_progressed.emit(parsed["book"])


func _on_state_loaded(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or response_code != 200:
		return
	var parsed = JSON.parse_string(body.get_string_from_utf8())
	if typeof(parsed) == TYPE_DICTIONARY and typeof(parsed.get("state")) == TYPE_DICTIONARY:
		var d_info: Dictionary = parsed.get("day_info", {}) if typeof(parsed.get("day_info")) == TYPE_DICTIONARY else {}
		state_loaded.emit(parsed["state"], d_info)


func _on_chat_completed(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	is_busy = false
	var body_text := body.get_string_from_utf8()
	if result != HTTPRequest.RESULT_SUCCESS or response_code != 200:
		var detail := "Brain waking up... try again in a second."
		var err_parsed = JSON.parse_string(body_text)
		if typeof(err_parsed) == TYPE_DICTIONARY and err_parsed.has("detail"):
			detail = str(err_parsed["detail"])
		elif response_code > 0:
			detail = "HTTP %d from brain server" % response_code
		request_failed.emit(detail)
		return
	var parsed = JSON.parse_string(body_text)
	if typeof(parsed) != TYPE_DICTIONARY:
		request_failed.emit("Invalid JSON response from brain server")
		return
	reply_received.emit(
		str(parsed.get("reply", "")),
		str(parsed.get("emotion", "talk")),
		str(parsed.get("model", ""))
	)

func retry_model_setup() -> void:
	var req := HTTPRequest.new()
	add_child(req)
	req.timeout = 5.0
	req.request_completed.connect(func(_result, _code, _headers, _body):
		req.queue_free()
		check_health()
	)
	if req.request(base_url + "/model/retry", PackedStringArray(), HTTPClient.METHOD_POST, "") != OK:
		req.queue_free()
