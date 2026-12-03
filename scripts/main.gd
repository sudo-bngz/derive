extends Node3D
## Entry point: starts OpenXR when a headset is present (falls back to a
## normal window otherwise), builds sky, sun, water, terrain and player.

const WorldGen := preload("res://scripts/world_gen.gd")
const Terrain := preload("res://scripts/terrain.gd")
const Player := preload("res://scripts/player.gd")
const TownLife := preload("res://scripts/town_life.gd")
const Interiors := preload("res://scripts/interiors.gd")
const WorldMap := preload("res://scripts/map.gd")
const Audio := preload("res://scripts/audio.gd")

const HORIZON := Color(0.74, 0.83, 0.90)
const RECENTER_DISTANCE := 2048.0

## Change the seed to get a completely different world.
@export var world_seed := 20261130
## View distance in 64 m chunks. 10 = 640 m. Try 8 if the Quest drops frames.
@export_range(5, 16) var view_radius := 10
## Real-time sun shadows are too expensive on a Quest 2; fine on a computer.
@export var sun_shadows := false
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
var _env: Environment
var _sun: DirectionalLight3D


func _ready() -> void:
	var xr_active := _start_xr()
	gen = WorldGen.new(world_seed)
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

	var outside: Array[Node3D] = [terrain, water, town_life]
	interiors = Interiors.new()
	interiors.name = "Interiors"
	interiors.setup(gen, terrain, player, _env, _sun, outside)
	add_child(interiors)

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
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color(0.20, 0.42, 0.78)
	sky_material.sky_horizon_color = HORIZON
	sky_material.ground_horizon_color = HORIZON
	sky_material.ground_bottom_color = Color(0.40, 0.47, 0.50)
	var sky := Sky.new()
	sky.sky_material = sky_material

	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	# flat ambient colour: no sky radiance maps to compute on the headset
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.66, 0.74, 0.86)
	env.ambient_light_energy = 0.55
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	# distance fog fades the world into the horizon colour before chunks end
	var reach := view_radius * WorldGen.CHUNK_SIZE
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_light_color = HORIZON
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
	sun.rotation_degrees = Vector3(-40.0, 140.0, 0.0)
	sun.light_color = Color(1.0, 0.95, 0.86)
	sun.light_energy = 1.25
	sun.shadow_enabled = sun_shadows
	_sun = sun
	add_child(sun)


func _build_water() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(4000.0, 4000.0)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.13, 0.36, 0.48, 0.80)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.roughness = 0.2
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
	town_life.update(player.world_position())
	water.position = Vector3(snappedf(head.x, 64.0), WorldGen.WATER_LEVEL, snappedf(head.z, 64.0))


## Makes the chunk containing `pos` the scene origin (used at start-up).
func _recenter_on(pos: Vector2) -> void:
	var size := WorldGen.CHUNK_SIZE
	terrain.shift_origin(Vector2i(floori(pos.x / size), floori(pos.y / size)) - terrain.origin_chunk)
