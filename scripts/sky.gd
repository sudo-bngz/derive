extends Node3D
## The hour of the day, and everything that follows from it: the sky dome
## (sun, moon, stars, clouds), the colour and strength of the light, and
## the haze the world fades into.
##
## A day lasts `day_minutes` of play. The fog is shared with every shader
## of the outside world through global uniforms (shaders/fog.gdshaderinc).
## Near a city the air is thicker and, at night, glows with its lights.

const WorldGen := preload("res://scripts/world_gen.gd")
const SkyShader := preload("res://shaders/sky.gdshader")

const DOME_RADIUS := 7000.0
## Where the sky closes over the world: towers taller than this vanish
## into it (metres above sea level, where it starts and where it is solid).
const CEILING_FROM := 520.0
const CEILING_TO := 840.0

const DAY_TOP := Color(0.13, 0.22, 0.36)
const DAY_HAZE := Color(0.50, 0.52, 0.52)
const DAY_SMOG := Color(0.52, 0.46, 0.36)      # the haze over a city
const DUSK_TOP := Color(0.15, 0.11, 0.26)
const DUSK_HAZE := Color(0.80, 0.40, 0.20)
const NIGHT_TOP := Color(0.008, 0.012, 0.035)
const NIGHT_HAZE := Color(0.035, 0.045, 0.075)
const NIGHT_GLOW := Color(0.20, 0.09, 0.15)   # a city's lights in its own haze

## Hour of the day, 0 to 24.
var hour := 12.0
## Minutes of play for a whole day. 0 stops the clock.
var day_minutes := 24.0
## 0 in open country, 1 in the middle of a city.
var urban := 0.0

var gen: WorldGen
var _env: Environment
var _light: DirectionalLight3D
var _material: ShaderMaterial
var _reach := 640.0
var _elapsed_hours := 0.0


func setup(p_gen: WorldGen, env: Environment, light: DirectionalLight3D, view_radius: int, start_hour: float) -> void:
	gen = p_gen
	_env = env
	_light = light
	_reach = view_radius * WorldGen.CHUNK_SIZE
	if start_hour < 0.0:
		# the hour it is where you are
		var now := Time.get_time_dict_from_system()
		var h: int = now["hour"]
		var m: int = now["minute"]
		hour = h + m / 60.0
	else:
		hour = fposmod(start_hour, 24.0)

	var grain := FastNoiseLite.new()
	grain.seed = gen.seed_value
	grain.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	grain.frequency = 0.012
	grain.fractal_octaves = 5
	var noise := NoiseTexture2D.new()
	noise.width = 256
	noise.height = 256
	noise.seamless = true
	noise.generate_mipmaps = true
	noise.noise = grain

	_material = ShaderMaterial.new()
	_material.shader = SkyShader
	_material.set_shader_parameter("noise", noise)

	var ball := SphereMesh.new()
	ball.radius = DOME_RADIUS
	ball.height = DOME_RADIUS * 2.0
	ball.radial_segments = 32
	ball.rings = 16
	var dome := MeshInstance3D.new()
	dome.name = "Dome"
	dome.mesh = ball
	dome.material_override = _material
	dome.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	dome.extra_cull_margin = 16384.0
	add_child(dome)
	_apply()


## How far the world is drawn, in chunks: the haze ends there.
func set_reach(view_radius: int) -> void:
	_reach = view_radius * WorldGen.CHUNK_SIZE
	_env.fog_depth_end = _reach - 24.0
	_apply()


## Call every frame. `eye` is the viewer in the scene, `where` the player's
## absolute position; `fast` runs the clock at an hour per second.
func update(delta: float, eye: Vector3, where: Vector2, fast: bool) -> void:
	position = eye
	var step := 0.0
	if day_minutes > 0.0:
		step = delta * 24.0 / (day_minutes * 60.0)
	if fast:
		step = delta
	hour = fposmod(hour + step, 24.0)
	_elapsed_hours += step

	var goal := 0.0
	var town := gen.town_at(where.x, where.y)
	if town != null:
		var edge := gen.town_distance(where.x, where.y, town)
		goal = (1.0 - smoothstep(-120.0, 260.0, edge)) * (1.0 if town.city else 0.35)
	urban = move_toward(urban, goal, delta * 0.25)
	_apply()


## The direction of the sun at an hour: up in the east at 6, highest (55
## degrees) at noon, down in the west at 18.
static func sun_direction(at_hour: float) -> Vector3:
	var a := (at_hour - 6.0) / 24.0 * TAU
	return Vector3(cos(a), sin(a) * 0.82, sin(a) * 0.57).normalized()


## The moon keeps opposite the sun, a little to one side: always full.
static func moon_direction(at_hour: float) -> Vector3:
	var a := (at_hour - 6.0) / 24.0 * TAU
	return Vector3(-cos(a), -sin(a) * 0.86 + 0.08, 0.5 - 0.2 * sin(a)).normalized()


## 0 by day, 1 at night, in between at dawn and dusk.
func night() -> float:
	return 1.0 - smoothstep(-0.14, 0.20, sun_direction(hour).y)


func _apply() -> void:
	var sun := sun_direction(hour)
	var moon := moon_direction(hour)
	var day := smoothstep(-0.14, 0.20, sun.y)
	var dusk := clampf(1.0 - absf(sun.y - 0.02) / 0.30, 0.0, 1.0)
	var night := 1.0 - day

	var day_haze := DAY_HAZE.lerp(DAY_SMOG, urban * 0.75)
	var night_haze := NIGHT_HAZE + NIGHT_GLOW * urban
	var haze := night_haze.lerp(day_haze, day).lerp(DUSK_HAZE, dusk * 0.62)
	var top := NIGHT_TOP.lerp(DAY_TOP, day).lerp(DUSK_TOP, dusk * 0.55)
	var cloud_lit := Color(0.09, 0.11, 0.17).lerp(Color(0.74, 0.74, 0.72), day).lerp(Color(0.95, 0.55, 0.36), dusk * 0.7)
	cloud_lit += NIGHT_GLOW * (urban * night * 0.9)
	var cloud_dark := Color(0.015, 0.018, 0.035).lerp(Color(0.30, 0.32, 0.36), day).lerp(Color(0.26, 0.17, 0.24), dusk * 0.6)
	cloud_dark += NIGHT_GLOW * (urban * night * 0.5)
	var sun_color := Color(1.0, 0.93, 0.80).lerp(Color(1.0, 0.45, 0.18), dusk) * smoothstep(-0.10, 0.02, sun.y)

	# weather: the cloud cover comes and goes over the hours
	var coverage := 0.52 + 0.20 * sin(_elapsed_hours * 0.23 + 1.0) + 0.08 * sin(_elapsed_hours * 0.71)
	var wind := Time.get_ticks_msec() / 1000.0 * 0.0016

	_material.set_shader_parameter("top_color", top)
	_material.set_shader_parameter("horizon_color", haze)
	_material.set_shader_parameter("cloud_lit", cloud_lit)
	_material.set_shader_parameter("cloud_dark", cloud_dark)
	_material.set_shader_parameter("sun_dir", sun)
	_material.set_shader_parameter("sun_color", sun_color)
	_material.set_shader_parameter("moon_dir", moon)
	_material.set_shader_parameter("night", night)
	_material.set_shader_parameter("coverage", coverage)
	_material.set_shader_parameter("drift", Vector2(wind, wind * 0.35))

	# the haze: thicker and closer in a city
	var begin := _reach * lerpf(0.35, 0.20, urban)
	var cloud := cloud_dark.lerp(cloud_lit, 0.45)
	RenderingServer.global_shader_parameter_set("dr_fog_color", haze)
	RenderingServer.global_shader_parameter_set("dr_cloud_color", cloud)
	RenderingServer.global_shader_parameter_set("dr_fog_range", Vector4(begin, _reach - 24.0, CEILING_FROM, CEILING_TO))
	RenderingServer.global_shader_parameter_set("dr_night", night)

	# indoors the environment and the light belong to interiors.gd
	if not _env.fog_enabled:
		return
	_env.fog_light_color = haze
	_env.fog_depth_begin = begin
	_env.background_color = haze
	var ambient := Color(0.17, 0.21, 0.36).lerp(Color(0.56, 0.60, 0.68), day).lerp(Color(0.60, 0.42, 0.40), dusk * 0.5)
	# a city lights its own streets
	ambient += Color(0.26, 0.19, 0.24) * (urban * night)
	_env.ambient_light_color = ambient
	_env.ambient_light_energy = lerpf(0.55, 0.62, day)

	# one light: the sun while it is up, then the moon
	var by_sun := sun.y > -0.06
	var from := sun if by_sun else moon
	_light.look_at_from_position(from * 100.0, Vector3.ZERO, Vector3.UP if absf(from.y) < 0.99 else Vector3.RIGHT)
	if by_sun:
		_light.light_color = Color(1.0, 0.92, 0.80).lerp(Color(1.0, 0.55, 0.30), dusk)
		_light.light_energy = 1.1 * smoothstep(-0.06, 0.22, sun.y)
	else:
		_light.light_color = Color(0.55, 0.66, 1.0)
		_light.light_energy = 0.30 * smoothstep(-0.02, 0.25, moon.y) * smoothstep(-0.06, -0.16, sun.y)
