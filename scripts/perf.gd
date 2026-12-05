extends Node3D
## Performance, for testing on the headset: an overlay of the frame rate,
## three quality levels to switch between without rebuilding, and a
## recorded flight that measures the same views every time.
##
##                     Headset                     Computer
##   overlay           click the left stick        F3
##   quality level     click the right stick       F2
##   recorded flight   hold the left stick 2 s     F4
##
## The chosen level is kept in user://settings.cfg. The flight's results
## stay on the overlay, are printed to the log (`adb logcat -s godot`) and
## written to user://benchmark.txt. See docs/quest-setup.md.

const WorldGen := preload("res://scripts/world_gen.gd")

## view: chunks in each direction (64 m each); detail: textures (0 off);
## skyline: the towers of distant cities.
const LEVELS := [
	{"name": "Low", "view": 6, "detail": 0.0, "msaa": Viewport.MSAA_DISABLED, "skyline": false},
	{"name": "Medium", "view": 8, "detail": 1.0, "msaa": Viewport.MSAA_2X, "skyline": true},
	{"name": "High", "view": 10, "detail": 1.0, "msaa": Viewport.MSAA_2X, "skyline": true},
]
const SETTINGS := "user://settings.cfg"
const HOLD := 2.0            # seconds the left stick is held to start the flight
const SETTLE := 2.0          # seconds ignored at the start of each view (loading)
const MEASURE := 6.0         # seconds measured in each view
const FLIGHT_HOUR := 22.0

var main                     # main.gd
var level := 2

var _label: Label3D
var _shown := false
var _frames := 0
var _window := 0.0
var _worst := 0.0
var _keys := {}
var _left_down := -1.0
var _flight: Array = []      # the views still to measure
var _view_time := 0.0
var _samples: Array = []
var _results: Array = []
var _was: Dictionary = {}


func setup(p_main) -> void:
	main = p_main
	_label = Label3D.new()
	_label.font_size = 30
	_label.outline_size = 8
	_label.pixel_size = 0.00042
	_label.no_depth_test = true
	_label.render_priority = 10
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_label.modulate = Color(0.85, 1.0, 0.9)
	_label.visible = false
	var player = main.player
	if player.xr_active:
		# on the right wrist, turned toward the face
		player.right_hand().add_child(_label)
		_label.position = Vector3(0.0, 0.06, 0.05)
		_label.rotation_degrees = Vector3(-50.0, 0.0, 0.0)
		player.left_hand().button_pressed.connect(_on_left_pressed)
		player.left_hand().button_released.connect(_on_left_released)
		player.right_hand().button_pressed.connect(_on_right_pressed)
	else:
		player.camera.add_child(_label)
		_label.position = Vector3(-0.30, 0.16, -0.5)

	var saved := ConfigFile.new()
	var default := 1 if OS.has_feature("android") else 2
	if saved.load(SETTINGS) == OK:
		default = clampi(int(saved.get_value("quality", "level", default)), 0, LEVELS.size() - 1)
	apply(default)


## Switches to a quality level (0 Low, 1 Medium, 2 High) and keeps it.
func apply(index: int) -> void:
	level = posmod(index, LEVELS.size())
	var l: Dictionary = LEVELS[level]
	main.terrain.set_view_radius(l["view"])
	main.sky.set_reach(l["view"])
	main.skyline.visible = l["skyline"]
	RenderingServer.global_shader_parameter_set("dr_detail", l["detail"])
	get_viewport().msaa_3d = l["msaa"]
	var saved := ConfigFile.new()
	saved.set_value("quality", "level", level)
	saved.save(SETTINGS)


func _process(delta: float) -> void:
	_frames += 1
	_window += delta
	_worst = maxf(_worst, delta)
	if _pressed_once(KEY_F3):
		_shown = not _shown
	if _pressed_once(KEY_F2) and _flight.is_empty():
		apply(level + 1)
		_shown = true
	if _pressed_once(KEY_F4):
		start_flight()
	if _left_down >= 0.0 and Time.get_ticks_msec() / 1000.0 - _left_down > HOLD:
		_left_down = -1.0
		start_flight()
	if not _flight.is_empty():
		_fly(delta)
	_label.visible = _shown or not _flight.is_empty() or not _results.is_empty()
	if _window >= 0.5:
		if _label.visible:
			_label.text = _text()
		_frames = 0
		_window = 0.0
		_worst = 0.0


func _text() -> String:
	var lines: Array[String] = []
	if not _flight.is_empty():
		var view: Dictionary = _flight[0]
		lines.append("RECORDED FLIGHT: %s  (%d left)" % [view["name"], _flight.size()])
	var fps := _frames / maxf(_window, 0.001)
	lines.append("%d fps   %.1f ms   worst %.1f ms" % [roundi(fps), 1000.0 / maxf(fps, 0.001), _worst * 1000.0])
	lines.append("draws %d   triangles %dk   chunks %d" % [
			Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
			Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1000.0,
			main.terrain.chunk_count()])
	var l: Dictionary = LEVELS[level]
	lines.append("video memory %d MB   quality %s (sees %d m)" % [
			Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1e6, l["name"], l["view"] * WorldGen.CHUNK_SIZE])
	if not _results.is_empty():
		lines.append("")
		lines.append_array(_results)
	if _flight.is_empty():
		lines.append("")
		if main.player.xr_active:
			lines.append("left stick: hide   right stick: quality   hold left stick: flight")
		else:
			lines.append("F3 hide   F2 quality   F4 recorded flight")
	return "\n".join(lines)


func _pressed_once(key: Key) -> bool:
	var down := Input.is_physical_key_pressed(key)
	var was: bool = _keys.get(key, false)
	_keys[key] = down
	return down and not was


func _on_left_pressed(button: String) -> void:
	if button == "primary_click":
		_left_down = Time.get_ticks_msec() / 1000.0


func _on_left_released(button: String) -> void:
	if button == "primary_click" and _left_down >= 0.0:
		_left_down = -1.0
		if not _results.is_empty() and _flight.is_empty():
			_results.clear()
		_shown = not _shown


func _on_right_pressed(button: String) -> void:
	if button == "primary_click" and _flight.is_empty():
		apply(level + 1)
		_shown = true


# ------------------------------------------------------------ the flight

## Measures five views around the starting point at 22:00, the same every
## time: two on the street, a walk down it, above the roofs, high above.
func start_flight() -> void:
	if not _flight.is_empty() or main.interiors.active:
		return
	var spawn: Array = main.gen.find_spawn()
	var at: Vector2 = spawn[0]
	var ahead: Vector2 = (spawn[1] - at).normalized()
	var player = main.player
	_was = {"pos": player.world_position(), "heading": player.heading(), "flying": player.flying,
			"hour": main.sky.hour, "minutes": main.sky.day_minutes}
	main.sky.hour = FLIGHT_HOUR
	main.sky.day_minutes = 0.0
	_results.clear()
	_flight = [
		{"name": "street, ahead", "at": at, "dir": ahead, "up": 0.0, "speed": 0.0},
		{"name": "street, behind", "at": at, "dir": -ahead, "up": 0.0, "speed": 0.0},
		{"name": "walking the street", "at": at, "dir": ahead, "up": 0.0, "speed": 5.0},
		{"name": "above the roofs", "at": at, "dir": ahead, "up": 120.0, "speed": 0.0},
		{"name": "high above", "at": at - ahead * 300.0, "dir": ahead, "up": 420.0, "speed": 0.0},
	]
	_begin_view()
	print("Dérive benchmark: started, quality %s" % LEVELS[level]["name"])


func _begin_view() -> void:
	_view_time = 0.0
	_samples.clear()
	_place(_flight[0], 0.0)


func _place(view: Dictionary, t: float) -> void:
	var player = main.player
	var dir: Vector2 = view["dir"]
	var at: Vector2 = view["at"] + dir * (view["speed"] * t)
	var up: float = view["up"]
	player.flying = up > 0.0
	var size := WorldGen.CHUNK_SIZE
	var origin: Vector2i = main.terrain.origin_chunk
	var y: float = main.gen.height(at.x, at.y) + up
	player.teleport(Vector3(at.x - origin.x * size, y, at.y - origin.y * size), dir)


func _fly(delta: float) -> void:
	var view: Dictionary = _flight[0]
	_view_time += delta
	if view["speed"] > 0.0 or view["up"] > 0.0:
		_place(view, _view_time)
	if _view_time > SETTLE:
		_samples.append([delta,
				Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
				Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)])
	if _view_time < SETTLE + MEASURE:
		return
	_results.append(_summary(view["name"]))
	_flight.pop_front()
	if not _flight.is_empty():
		_begin_view()
		return
	_finish()


func _summary(name: String) -> String:
	var times: Array[float] = []
	var draws := 0.0
	var tris := 0.0
	for s: Array in _samples:
		times.append(s[0])
		draws += s[1]
		tris += s[2]
	var n := maxi(times.size(), 1)
	var total := 0.0
	for d in times:
		total += d
	times.sort()
	var p95: float = times[mini(int(times.size() * 0.95), times.size() - 1)] if not times.is_empty() else 0.0
	return "%-19s %3d fps  95%% under %4.1f ms  draws %3d  tris %4dk" % [
			name, roundi(n / maxf(total, 0.001)), p95 * 1000.0, roundi(draws / n), roundi(tris / n / 1000.0)]


func _finish() -> void:
	var player = main.player
	var pos: Vector2 = _was["pos"]
	player.flying = _was["flying"]
	var size := WorldGen.CHUNK_SIZE
	var origin: Vector2i = main.terrain.origin_chunk
	player.teleport(Vector3(pos.x - origin.x * size, main.gen.height(pos.x, pos.y), pos.y - origin.y * size), _was["heading"])
	main.sky.hour = _was["hour"]
	main.sky.day_minutes = _was["minutes"]
	var device := "Quest (Android)" if OS.has_feature("android") else OS.get_name()
	var head := "Dérive benchmark, %s, %s, quality %s, %s" % [
			Time.get_datetime_string_from_system(false, true), device, LEVELS[level]["name"],
			main.gen.real_town().real.name if main.gen.real_town() != null else "invented cities"]
	_results.push_front(head)
	var file := FileAccess.open("user://benchmark.txt", FileAccess.WRITE)
	if file != null:
		file.store_string("\n".join(_results) + "\n")
	for line: String in _results:
		print(line)
