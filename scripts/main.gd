extends Node3D
## Entry point: starts OpenXR when a headset is present (falls back to a
## normal window otherwise), builds sky, light, water, terrain and player.

const WorldGen := preload("res://scripts/world_gen.gd")
const Terrain := preload("res://scripts/terrain.gd")
const Player := preload("res://scripts/player.gd")
const TownLife := preload("res://scripts/town_life.gd")
const Interiors := preload("res://scripts/interiors.gd")
const WorldMap := preload("res://scripts/map.gd")
const Audio := preload("res://scripts/audio.gd")
const FALLBACK_CITIES: Array[String] = ["monaco"]
const SkyDome := preload("res://scripts/sky.gd")
const Skyline := preload("res://scripts/skyline.gd")
const Perf := preload("res://scripts/perf.gd")

const RECENTER_DISTANCE := 2048.0

## Change the seed to get a completely different world.
@export var world_seed := 20261130
## View distance in 64 m chunks. 10 = 640 m. Try 8 if the Quest drops frames.
@export_range(5, 16) var view_radius := 10
## A real city at the centre of the world: the name of a file in
## assets/cities (made from OpenStreetMap by tools/osm). If that file is
## missing, the first of FALLBACK_CITIES that exists; "" for none.
@export var real_city := "paris"
## Real-time sun shadows are too expensive on a Quest 2; fine on a computer.
@export var sun_shadows := false
## Hour at which the game starts, 0 to 24. -1: the hour it is where you are.
@export_range(-1.0, 24.0) var start_hour := -1.0
## Minutes of play for a whole day and night. 0 stops the clock.
@export_range(0.0, 240.0) var day_minutes := 24.0
## Overall loudness of the game, 0 to 1.
@export_range(0.0, 1.0) var sound_volume := 0.8
## Loudness of the music alone, 0 to 1. 0 turns the music off.
@export_range(0.0, 1.0) var music_volume := 0.6

var gen: WorldGen
var terrain: Terrain
var player: Player
var water: MeshInstance3D
var town_life: TownLife
var interiors: Interiors
var world_map: WorldMap
var audio: Audio
var sky: SkyDome
var skyline: Skyline
var perf: Perf
var _env: Environment
var _sun: DirectionalLight3D


func _ready() -> void:
	var xr_active := _start_xr()
	gen = WorldGen.new(world_seed)
	if real_city != "":
		for city: String in [real_city] + FALLBACK_CITIES:
			if gen.set_real_city(city):
				print("Dérive: the city of %s, %d buildings (map data © OpenStreetMap contributors)" % [city, gen.real_town().real.building_count])
				break
	_build_sky_and_sun()

	terrain = Terrain.new()
	terrain.name = "Terrain"
	terrain.setup(gen, view_radius)
	add_child(terrain)

	player = Player.new()
	player.name = "Player"
	player.setup(gen, terrain, xr_active)
	add_child(player)
	var spawn := gen.find_spawn()
	var spawn_pos: Vector2 = spawn[0]
	var spawn_look: Vector2 = spawn[1]
	_recenter_on(spawn_pos)
	player.place(spawn_pos, spawn_look)

	_build_water()

	town_life = TownLife.new()
	town_life.name = "TownLife"
	town_life.setup(gen, terrain)
	add_child(town_life)

	skyline = Skyline.new()
	skyline.name = "Skyline"
	skyline.setup(gen, terrain)
	add_child(skyline)

	var outside: Array[Node3D] = [terrain, water, town_life, sky, skyline]
	interiors = Interiors.new()
	interiors.name = "Interiors"
	interiors.setup(gen, terrain, player, _env, _sun, outside)
	add_child(interiors)

	perf = Perf.new()
	perf.name = "Perf"
	add_child(perf)
	perf.setup(self)

	world_map = WorldMap.new()
	world_map.name = "Map"
	world_map.setup(gen)
	player.attach_map(world_map)

	audio = Audio.new()
	audio.name = "Audio"
	audio.volume = sound_volume
	audio.music_volume = music_volume
	audio.setup(gen, player, interiors)
	add_child(audio)
	print("Dérive: seed %d, XR %s, start at %s" % [world_seed, "on" if xr_active else "off (desktop mode)", spawn_pos])


func _start_xr() -> bool:
	var xr := XRServer.find_interface("OpenXR")
	if xr != null and xr.is_initialized():
		# the headset paces the frames, not the monitor
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		get_viewport().use_xr = true
		return true
	return false


func _build_sky_and_sun() -> void:
	var env := Environment.new()
	# the sky is a dome of our own (sky.gd): nothing for the engine to
	# compute behind the scene
	env.background_mode = Environment.BG_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	# The world's own shaders fade into the haze by themselves
	# (shaders/fog.gdshaderinc); this fog is for the water, kept in step.
	var reach := view_radius * WorldGen.CHUNK_SIZE
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_density = 1.0
	env.fog_depth_begin = reach * 0.35
	env.fog_depth_end = reach - 24.0
	env.fog_sky_affect = 0.0
	env.fog_sun_scatter = 0.0

	var world_env := WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)
	_env = env

	var sun := DirectionalLight3D.new()
	sun.shadow_enabled = sun_shadows
	_sun = sun
	add_child(sun)

	sky = SkyDome.new()
	sky.name = "Sky"
	sky.day_minutes = day_minutes
	sky.setup(gen, env, sun, view_radius, start_hour)
	add_child(sky)


func _build_water() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(4000.0, 4000.0)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.05, 0.13, 0.19, 0.86)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.roughness = 0.45
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	water = MeshInstance3D.new()
	water.name = "Water"
	water.mesh = plane
	water.material_override = mat
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	water.position = Vector3(0.0, WorldGen.WATER_LEVEL, 0.0)
	add_child(water)


func _process(delta: float) -> void:
	player.step(delta)
	interiors.update(delta)
	audio.update(delta)
	# hold T to watch the day go by
	sky.update(delta, player.head_position(), player.world_position(), Input.is_physical_key_pressed(KEY_T))
	if interiors.active:
		# indoors the outside world is hidden and stands still
		world_map.update(Vector2(interiors.entrance_position()), player.heading())
		return
	world_map.update(player.world_position(), player.heading())

	# Far from the scene origin 32-bit rendering coordinates get imprecise,
	# so every ~2 km the whole scene is slid back around the origin.
	var p := player.position
	if absf(p.x) > RECENTER_DISTANCE or absf(p.z) > RECENTER_DISTANCE:
		var size := WorldGen.CHUNK_SIZE
		var shift := Vector2i(roundi(p.x / size), roundi(p.z / size))
		terrain.shift_origin(shift)
		player.position -= Vector3(shift.x * size, 0.0, shift.y * size)

	var head := player.head_position()
	terrain.update(head)
	town_life.update(player.world_position(), sky.night())
	skyline.update(player.world_position())
	water.position = Vector3(snappedf(head.x, 64.0), WorldGen.WATER_LEVEL, snappedf(head.z, 64.0))


## Makes the chunk containing `pos` the scene origin (used at start-up).
func _recenter_on(pos: Vector2) -> void:
	var size := WorldGen.CHUNK_SIZE
	terrain.shift_origin(Vector2i(floori(pos.x / size), floori(pos.y / size)) - terrain.origin_chunk)
