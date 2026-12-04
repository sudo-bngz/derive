extends Node3D
## A map of the surroundings, shown on a small panel.
##
## The picture covers 4 km by 4 km around the player, north up: relief,
## lakes, forests, roads, villages, towns and cities (parks in green, industry
## in brown), with a 1 km grid. A red
## arrow shows where you are and which way you look.
##
## The picture is drawn from the world generator on a background thread and
## redrawn when you get far from its centre. In the headset the panel sits on
## the left hand; on a computer it floats in front of the camera.

const WorldGen := preload("res://scripts/world_gen.gd")

const PIXELS := 256
const SPAN := 4096.0               # metres across: 16 m per pixel
const PANEL := 0.30                # panel width in metres
const REDRAW_DISTANCE := 900.0     # redraw when this far from the centre

const COL_WATER := Color(0.20, 0.42, 0.58)
const COL_ROAD := Color(0.16, 0.16, 0.18)
const COL_TOWN := Color(0.66, 0.64, 0.62)
const COL_CORE := Color(0.40, 0.42, 0.48)
const COL_PARK := Color(0.36, 0.62, 0.30)
const COL_STREET := Color(0.50, 0.49, 0.48)
const COL_INDUSTRY := Color(0.56, 0.46, 0.38)
## open ground, park, water, rails, street, building, tower (real_city.gd)
const REAL_COLORS := [Color(0.50, 0.49, 0.48), Color(0.36, 0.62, 0.30), Color(0.20, 0.42, 0.58), Color(0.42, 0.38, 0.36),
		Color(0.30, 0.30, 0.32), Color(0.66, 0.64, 0.62), Color(0.40, 0.42, 0.48)]
const COL_VILLAGE := Color(0.62, 0.22, 0.14)

var gen: WorldGen

var _texture: ImageTexture
var _marker: MeshInstance3D
var _label: Label3D
var _center := Vector2.ZERO
var _has_picture := false
var _thread: Thread
var _mutex := Mutex.new()
var _finished: Image
var _finished_center := Vector2.ZERO


func setup(p_gen: WorldGen) -> void:
	gen = p_gen
	visible = false

	var blank := Image.create(PIXELS, PIXELS, false, Image.FORMAT_RGB8)
	blank.fill(Color(0.12, 0.13, 0.15))
	_texture = ImageTexture.create_from_image(blank)

	var quad := QuadMesh.new()
	quad.size = Vector2(PANEL, PANEL)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_texture = _texture
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var panel := MeshInstance3D.new()
	panel.mesh = quad
	panel.material_override = mat
	panel.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(panel)

	# a dark frame behind the picture
	var frame := MeshInstance3D.new()
	var frame_quad := QuadMesh.new()
	frame_quad.size = Vector2(PANEL + 0.02, PANEL + 0.02)
	frame.mesh = frame_quad
	var frame_mat := StandardMaterial3D.new()
	frame_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	frame_mat.albedo_color = Color(0.08, 0.08, 0.09)
	frame_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	frame.material_override = frame_mat
	frame.position = Vector3(0.0, 0.0, -0.001)
	add_child(frame)

	# the "you are here" arrow: a triangle pointing up (north) by default
	var arrow := ArrayMesh.new()
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([
		Vector3(0.0, 0.011, 0.0), Vector3(0.006, -0.007, 0.0), Vector3(-0.006, -0.007, 0.0)])
	arrow.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var arrow_mat := StandardMaterial3D.new()
	arrow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	arrow_mat.albedo_color = Color(0.95, 0.10, 0.10)
	arrow_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	arrow_mat.no_depth_test = true
	arrow_mat.render_priority = 2
	_marker = MeshInstance3D.new()
	_marker.mesh = arrow
	_marker.material_override = arrow_mat
	add_child(_marker)

	_label = Label3D.new()
	_label.pixel_size = 0.0005
	_label.font_size = 32
	_label.outline_size = 8
	_label.position = Vector3(0.0, -PANEL * 0.5 - 0.022, 0.001)
	_label.text = "drawing the map..."
	add_child(_label)


func _exit_tree() -> void:
	if _thread != null:
		_thread.wait_to_finish()
		_thread = null


## Call every frame while the map may be shown. `pos` is the player's
## absolute x/z, `forward` the horizontal direction they look in.
func update(pos: Vector2, forward: Vector2) -> void:
	# a finished picture waiting to be shown?
	if _thread != null:
		var image: Image = null
		_mutex.lock()
		if _finished != null:
			image = _finished
			_finished = null
		_mutex.unlock()
		if image != null:
			_thread.wait_to_finish()
			_thread = null
			_texture.update(image)
			_center = _finished_center
			_has_picture = true

	if not visible:
		return
	if _thread == null and (not _has_picture or pos.distance_to(_center) > REDRAW_DISTANCE):
		_thread = Thread.new()
		_thread.start(_draw.bind(pos))

	var rel := (pos - _center) / SPAN
	_marker.visible = _has_picture and absf(rel.x) < 0.5 and absf(rel.y) < 0.5
	_marker.position = Vector3(rel.x * PANEL, -rel.y * PANEL, 0.002)
	_marker.rotation = Vector3(0.0, 0.0, atan2(-forward.x, -forward.y))
	if _has_picture:
		_label.text = "N is up  -  1 km grid  -  x %d  z %d" % [roundi(pos.x), roundi(pos.y)]


# ---------------------------------------------------------------- drawing
# Runs on a background thread; only reads the world generator.

func _draw(center: Vector2) -> void:
	var image := Image.create(PIXELS, PIXELS, false, Image.FORMAT_RGB8)
	var step := SPAN / PIXELS
	var origin := center - Vector2(SPAN, SPAN) * 0.5

	# relief: ground colour, shaded by the slope toward the north-west
	var above := PackedFloat32Array()
	above.resize(PIXELS)
	for j in PIXELS:
		var z := origin.y + (j + 0.5) * step
		var west := 0.0
		for i in PIXELS:
			var x := origin.x + (i + 0.5) * step
			var h := gen.height(x, z)
			var col: Color
			if h < WorldGen.WATER_LEVEL:
				col = COL_WATER.darkened(clampf(-h / 30.0, 0.0, 0.4))
			else:
				col = gen.ground_color(x, z, h, 1.0)
				var slope := 0.0
				if i > 0:
					slope += h - west
				if j > 0:
					slope += h - above[i]
				var shade := clampf(1.0 + slope * 0.035, 0.6, 1.35)
				col = Color(col.r * shade, col.g * shade, col.b * shade)
			# 1 km grid
			if posmod(floori(x), 1000) < int(step) or posmod(floori(z), 1000) < int(step):
				col = col.darkened(0.18)
			image.set_pixel(i, j, col)
			west = h
			above[i] = h

	var reach := SPAN * 0.75
	var places := gen.settlements_near(center, reach + 1200.0)

	# roads
	var drawn := {}
	for town in places:
		for road in gen.roads_from(town):
			if drawn.has(road):
				continue
			drawn[road] = true
			for k in road.pts.size() - 1:
				_line(image, origin, step, road.pts[k], road.pts[k + 1], COL_ROAD)

	# towns and cities, pixel by pixel: streets, blocks, parks in green,
	# industry in brown, and the towers of a city in a darker tone
	for town in places:
		var reach_px := int(town.radius / step) + 2
		var centre := (town.pos - origin) / step
		for j in range(clampi(int(centre.y) - reach_px, 0, PIXELS), clampi(int(centre.y) + reach_px + 1, 0, PIXELS)):
			for i in range(clampi(int(centre.x) - reach_px, 0, PIXELS), clampi(int(centre.x) + reach_px + 1, 0, PIXELS)):
				var p := origin + Vector2(i + 0.5, j + 0.5) * step
				if gen.town_distance(p.x, p.y, town) > 0.0:
					continue
				if town.real != null:
					# a city read from a map: what is at the middle of the pixel
					var what: int = town.real.ground_at(p - town.pos)
					image.set_pixel(i, j, REAL_COLORS[what])
					continue
				var block := gen.block_at(p.x, p.y, town)
				var col := COL_STREET
				if block != null:
					col = COL_TOWN
					if block.park:
						col = COL_PARK
					elif block.industrial:
						col = COL_INDUSTRY
					elif block.core > 0.3:
						col = COL_TOWN.lerp(COL_CORE, block.core)
				image.set_pixel(i, j, col)

	# villages: a small red square
	var cells := int(ceil(SPAN / WorldGen.VILLAGE_CELL)) + 1
	var first := Vector2i(floori(origin.x / WorldGen.VILLAGE_CELL), floori(origin.y / WorldGen.VILLAGE_CELL))
	for dz in cells:
		for dx in cells:
			var v := gen.village_at((first.x + dx + 0.5) * WorldGen.VILLAGE_CELL, (first.y + dz + 0.5) * WorldGen.VILLAGE_CELL)
			if v != null:
				_rect(image, origin, step, v.pos - Vector2(24.0, 24.0), v.pos + Vector2(24.0, 24.0), COL_VILLAGE)

	_mutex.lock()
	_finished = image
	_finished_center = center
	_mutex.unlock()


func _rect(image: Image, origin: Vector2, step: float, from: Vector2, to: Vector2, col: Color) -> void:
	var x0 := maxi(floori((from.x - origin.x) / step), 0)
	var z0 := maxi(floori((from.y - origin.y) / step), 0)
	var x1 := mini(floori((to.x - origin.x) / step), PIXELS - 1)
	var z1 := mini(floori((to.y - origin.y) / step), PIXELS - 1)
	for j in range(z0, z1 + 1):
		for i in range(x0, x1 + 1):
			image.set_pixel(i, j, col)


func _line(image: Image, origin: Vector2, step: float, from: Vector2, to: Vector2, col: Color) -> void:
	var a := (from - origin) / step
	var b := (to - origin) / step
	var count := maxi(1, int(ceil(a.distance_to(b) * 2.0)))
	for k in count + 1:
		var p := a.lerp(b, float(k) / count)
		var i := floori(p.x)
		var j := floori(p.y)
		if i >= 0 and j >= 0 and i < PIXELS and j < PIXELS:
			image.set_pixel(i, j, col)
