extends RefCounted
## Builds the part of a real city (real_city.gd) that lies in one chunk:
## its ground, streets, buildings, parks and water.
##
## The plan comes from the map; the rest is the game's own city: faces of
## light, towers, neon, screens, lamps, parked cars. It borrows the tools
## of town.gd (given as `tools`, untyped: the two scripts cannot preload
## each other).

const WorldGen := preload("res://scripts/world_gen.gd")
const RealCity := preload("res://scripts/real_city.gd")
const Props := preload("res://scripts/props.gd")
const TownPlan := preload("res://scripts/town_plan.gd")

const ASPHALT := Color(0.15, 0.16, 0.18)
const MARKING := Color(0.80, 0.80, 0.74)
const LAWN := Color(0.20, 0.34, 0.17)
const WATER := Color(0.04, 0.09, 0.14)
const RAILS := Color(0.22, 0.20, 0.19)
const ROOF := Color(0.17, 0.18, 0.20)
const DOOR := Color(0.16, 0.11, 0.08)
const SHOP_LIGHT := Color(0.86, 0.68, 0.44, Props.WINDOW_LIT)
const BEACON := Color(1.0, 0.10, 0.08, Props.NEON)
const MANHOLE := Color(0.11, 0.11, 0.12)
const PARKING_SLOT := 5.8

var gen: WorldGen
var tools                       # the town.gd builder


func _init(p_gen: WorldGen, p_tools) -> void:
	gen = p_gen
	tools = p_tools


## Appends what the city has in the chunk whose corner is at `origin`.
func add_chunk(b: Props.Buf, town: WorldGen.Town, origin: Vector2, lod: int) -> void:
	var city: RealCity = town.real
	var local := origin - town.pos
	var cell := city.cell(roundi(local.x / RealCity.CELL), roundi(local.y / RealCity.CELL))
	var shift := Vector3(town.pos.x - origin.x, town.h, town.pos.y - origin.y)
	# what lies on the ground is lifted a little more far away, where two
	# surfaces a few centimetres apart can no longer be told apart
	var lift := 1.0 if lod <= 1 else 3.0

	for i in cell.tri_kind.size():
		var kind := cell.tri_kind[i]
		var col := LAWN if kind == RealCity.PARK else (WATER if kind == RealCity.WATER else RAILS)
		var p0 := cell.tri[i * 3]
		var p1 := cell.tri[i * 3 + 1]
		var p2 := cell.tri[i * 3 + 2]
		var y := (0.05 if kind != RealCity.WATER else 0.03) * lift
		Props.tri(b, shift + _v3(p0, y), shift + _v3(p1, y), shift + _v3(p2, y), Vector3.UP, col)
		if kind == RealCity.PARK and lod <= 2:
			_trees(b, p0, p1, p2, shift, lod)

	for i in cell.seg_a.size():
		_street(b, cell, i, shift, lod, lift)

	for bld in cell.buildings:
		_building(b, bld, shift, lod)


## Trees in a triangle of park: about one for 110 m².
func _trees(b: Props.Buf, p0: Vector2, p1: Vector2, p2: Vector2, shift: Vector3, lod: int) -> void:
	var area := absf((p1 - p0).cross(p2 - p0)) * 0.5
	var sx := roundi(p0.x * 3.0 + p1.x)
	var sz := roundi(p0.y * 3.0 + p2.y)
	var count := int(area / 110.0 + gen.rand_at(sx, sz, 80))
	for k in mini(count, 40):
		var u := gen.rand_at(sx + k, sz, 81)
		var v := gen.rand_at(sx, sz + k, 82)
		if u + v > 1.0:
			u = 1.0 - u
			v = 1.0 - v
		var p := p0 + (p1 - p0) * u + (p2 - p0) * v
		var spot := WorldGen.TreeSpot.new()
		spot.kind = WorldGen.BROADLEAF if gen.rand_at(sx + k, sz, 83) < 0.85 else WorldGen.PINE
		spot.scale = lerpf(0.9, 1.6, gen.rand_at(sx + k, sz, 84))
		spot.tall = 1.1
		spot.yaw = gen.rand_at(sx + k, sz, 85) * TAU
		spot.tint = k % 3
		tools._props.add_tree(b, spot, shift + _v3(p, 0.0), lod == 2)


## One piece of street: the roadway, a round patch at its start so pieces
## join at any angle, and what stands along it.
func _street(b: Props.Buf, cell: RealCity.Cell, i: int, shift: Vector3, lod: int, lift: float) -> void:
	var a := cell.seg_a[i]
	var q := cell.seg_b[i]
	var width := cell.seg_width[i]
	var kind := cell.seg_kind[i]
	var length := a.distance_to(q)
	if length < 0.05:
		return
	var d := (q - a) / length
	var side := Vector2(-d.y, d.x)
	var half := width * 0.5
	var y := 0.09 * lift
	var paving := kind == RealCity.PEDESTRIAN
	var col := ASPHALT.lightened(0.10) if paving else ASPHALT
	Props.quad(b, shift + _v3(a - side * half, y), shift + _v3(a + side * half, y),
			shift + _v3(q + side * half, y), shift + _v3(q - side * half, y), Vector3.UP, col)
	if lod <= 2:
		tools.flat_disc(b, shift + _v3(a, y - 0.005), half, 8, col)
	if lod > 1:
		return

	var start := cell.seg_start[i]
	var street := cell.seg_street[i]
	# a dashed line down the middle of the larger streets
	if kind >= RealCity.PRIMARY and kind <= RealCity.TERTIARY and width >= 9.0:
		var s := ceilf(start / 9.0) * 9.0 - start
		while s + 3.0 <= length:
			var m0 := a + d * s
			var m1 := a + d * (s + 3.0)
			Props.quad(b, shift + _v3(m0 - side * 0.08, y + 0.02), shift + _v3(m0 + side * 0.08, y + 0.02),
					shift + _v3(m1 + side * 0.08, y + 0.02), shift + _v3(m1 - side * 0.08, y + 0.02), Vector3.UP, MARKING)
			s += 9.0
	if paving or kind == RealCity.MOTORWAY:
		return

	# lamps, one every 32 m of the street, on alternate sides
	var k := int(ceilf(start / 32.0))
	while k * 32.0 < start + length:
		var along := k * 32.0 - start
		var sign := 1.0 if k % 2 == 0 else -1.0
		var at := a + d * along + side * (sign * (half + 0.6))
		tools._lamp(b, shift + _v3(at, 0.0), -side * sign)
		k += 1

	# poles and wires along the smaller streets, as in a Japanese town: one
	# side of the street, a pole where each piece starts, wires to the next
	if kind >= RealCity.TERTIARY and kind <= RealCity.LIVING:
		var kerb := side * ((half + 0.9) * (1.0 if street % 2 == 0 else -1.0))
		var from := shift + _v3(a + kerb, 0.0)
		var to := shift + _v3(q + kerb, 0.0)
		if length >= 6.0:
			tools.utility_pole(b, from, d, gen.rand_at(street, int(start), 87) < 0.35)
		tools.wires(b, from, to)

	# a manhole here and there; town_life.gd makes some of them steam
	var hole := manhole(a, q, street)
	if hole.z >= 0.0:
		tools.flat_disc(b, shift + Vector3(hole.x, y + 0.02, hole.y), 0.45, 8, MANHOLE)

	# parked cars along the smaller streets, clear of the ends
	if kind >= RealCity.TERTIARY and kind <= RealCity.RESIDENTIAL and width >= 7.0 and length >= PARKING_SLOT + 9.0:
		var yaw := atan2(d.x, d.y)
		var slots := int((length - 9.0) / PARKING_SLOT)
		for n in slots:
			for way in 2:
				var roll := gen.rand_at(street * 7 + n, int(start) + way * 977, 86)
				if roll > 0.38:
					continue
				var models: Array = tools._parked_fine if lod == 0 else tools._parked
				var at := a + d * (4.5 + (n + 0.5) * PARKING_SLOT) + side * ((half - 1.05) * (1.0 if way == 0 else -1.0))
				tools.append(b, models[int(roll * 97.0) % models.size()], yaw + (0.0 if way == 0 else PI), shift + _v3(at, y))


## Where the manhole of a piece of street is, if it has one: x and y are
## its place (from the city's centre), z is 1 when steam rises from it, 0
## when not, -1 when there is none.
static func manhole(a: Vector2, q: Vector2, street: int) -> Vector3:
	var roll := fposmod(sin(a.x * 12.9898 + a.y * 78.233 + street) * 43758.5453, 1.0)
	if roll > 0.3 or a.distance_to(q) < 12.0:
		return Vector3(0, 0, -1)
	var d := (q - a).normalized()
	var at := a.lerp(q, 0.3 + roll) + Vector2(-d.y, d.x) * 1.6
	return Vector3(at.x, at.y, 1.0 if roll < 0.2 else 0.0)


## A building: walls whose windows the shader draws, a flat roof, and on
## the wall that faces a street a door, a shop window and a sign. A tower
## gets its lines of light; a giant one, screens on its long faces.
func _building(b: Props.Buf, bld: RealCity.Building, shift: Vector3, lod: int) -> void:
	var ring := bld.ring
	var n := ring.size()
	var h := bld.height
	for i in n:
		var p := ring[i]
		var q := ring[(i + 1) % n]
		var length := p.distance_to(q)
		if length < 0.05:
			continue
		_wall(b, p, q, shift, h, bld)
		if bld.mega and length > 24.0 and lod <= 2:
			var show := gen.rand_at(roundi(bld.seed * 8191.0), i, 93)
			if show < 0.5:
				var normal := TownPlan.normal(p, q)
				var foot := 9.0
				var high := minf(h * 0.46, 320.0) - foot
				var rows := maxi(1, roundi(high / ((length - 1.0) * 0.5625 * 1.6)))
				tools.lit_screen(b, shift + _v3((p + q) * 0.5 + normal * 0.35, foot + high * 0.5), Vector3(normal.x, 0.0, normal.y),
						length - 1.0, high, int(show * 97.0) % 2, fposmod(bld.seed * 5.0 + i * 0.31, 1.0), rows)
	var top := Vector3(0.0, h, 0.0)
	var lid := ROOF if not bld.tower else bld.wall.darkened(0.35)
	for t in range(0, bld.tris.size(), 3):
		Props.tri(b, shift + top + _v3(ring[bld.tris[t]], 0.0), shift + top + _v3(ring[bld.tris[t + 1]], 0.0),
				shift + top + _v3(ring[bld.tris[t + 2]], 0.0), Vector3.UP, lid)
	if bld.tower and lod <= 2:
		# a ring of light at the top, a beacon on the tallest
		var neon := Props.glowing(bld.neon, Props.NEON)
		var band := 1.6 if bld.mega else 0.7
		for i in n:
			var p := ring[i]
			var q := ring[(i + 1) % n]
			var out := TownPlan.normal(p, q) * 0.12
			Props.quad(b, shift + _v3(p + out, h - band), shift + _v3(q + out, h - band), shift + _v3(q + out, h), shift + _v3(p + out, h),
					Vector3(out.x, 0.0, out.y), neon)
		if bld.floors >= 20:
			Props.box(b, shift + _v3(bld.center, h), Vector3(1.2, 1.2, 1.2), BEACON, true)
	if lod <= 1 and bld.front >= 0 and not bld.special and bld.area >= 40.0 and ring[bld.front].distance_to(ring[(bld.front + 1) % n]) > 2.0:
		_front(b, bld, shift)


func _wall(b: Props.Buf, p: Vector2, q: Vector2, shift: Vector3, h: float, bld: RealCity.Building) -> void:
	# lit_wall works from the town's centre: do the same here, with the shift
	var normal := TownPlan.normal(p, q)
	var hint := Vector3(normal.x, 0.0, normal.y)
	var w := p.distance_to(q)
	var extra := Vector2(bld.seed, 1.0 if tools.is_glass(bld.seed, bld.tower) and not bld.special else 0.0)
	var col := Color(bld.wall.r, bld.wall.g, bld.wall.b, 1.0)
	var a := shift + _v3(p, -0.5)
	var c := shift + _v3(q, h)
	tools.lit_tri(b, a, shift + _v3(q, -0.5), c, Vector2(0.0, -0.5), Vector2(w, -0.5), Vector2(w, h), hint, col, extra)
	tools.lit_tri(b, a, c, shift + _v3(p, h), Vector2(0.0, -0.5), Vector2(w, h), Vector2(0.0, h), hint, col, extra)


## The street front of a building: a door, and often a shop with its name
## in neon, or a vertical sign. Built as if the wall ran along x, then put
## in place.
func _front(b: Props.Buf, bld: RealCity.Building, shift: Vector3) -> void:
	var p := bld.ring[bld.front]
	var q := bld.ring[(bld.front + 1) % bld.ring.size()]
	var w := p.distance_to(q)
	var along := (q - p) / w
	var out := TownPlan.normal(p, q)
	var part := Props.Buf.new()
	var front := Vector2(0, -1)
	var wall := Vector3(0.0, 0.0, -0.07)
	# the door is where real_city.gd says it is: you can walk through it
	var shop := bld.seed < 0.55 and w >= 5.0
	var door_x := 0.0 if not shop else w * 0.5 - 1.2
	tools.face_quad(part, wall + Vector3(door_x, 1.15, -0.02), front, 1.3, 2.3, DOOR)
	if shop:
		tools.face_quad(part, wall + Vector3(-0.7, 1.5, 0.0), front, maxf(w - 3.6, 1.0), 2.2, SHOP_LIGHT)
		tools.face_quad(part, wall + Vector3(0.0, 3.42, 0.0), front, w - 0.8, 0.66, bld.wall.darkened(0.7))
		tools.face_quad(part, wall + Vector3(0.0, 3.07, -0.02), front, w - 0.8, 0.07, Props.glowing(bld.neon, Props.NEON))
		var fit := int((w - 1.6) / 0.6)
		if fit >= 2:
			var letters := clampi(fit, 2, 2 + int(bld.seed * 37.0) % 4)
			var word: String = tools.sign_word(tools.SHOP_WORDS, bld.seed, fit) if fposmod(bld.seed * 13.0, 1.0) < 0.5 else ""
			if word != "":
				letters = word.length()
			tools._sign_text(part, Vector3((letters - 1) * 0.3, 3.42, -0.1), Vector3(0, 0, -1), 0.6, letters, false, bld.neon, bld.seed, word)
	if fposmod(bld.seed * 7.0, 1.0) < 0.3 and bld.height > 9.0 and w >= 4.0:
		# a vertical sign standing out from the wall, read from both ways
		var size := 0.95
		var top := minf(bld.height - 0.8, 7.0 + bld.seed * 7.0)
		var count := clampi(int((top - 4.2) / size), 2, 6)
		var word: String = tools.sign_word(tools.BLADE_WORDS, bld.seed, count) if fposmod(bld.seed * 17.0, 1.0) < 0.45 else ""
		if word != "":
			count = word.length()
		var x := (w * 0.5 - 0.5) * (1.0 if bld.seed < 0.5 else -1.0)
		var first := Vector3(x, top - size * 0.5, -0.8)
		tools._sign_text(part, first + Vector3(0.07, 0.0, 0.0), Vector3(1, 0, 0), size, count, true, bld.neon, bld.seed, word)
		tools._sign_text(part, first - Vector3(0.07, 0.0, 0.0), Vector3(-1, 0, 0), size, count, true, bld.neon, bld.seed, word)
		tools.face_quad(part, Vector3(x, top - count * size * 0.5, -0.8 - size * 0.5), front, 0.14, count * size, Props.glowing(bld.neon, Props.NEON))
	tools.put(b, part, tools.frame((p + q) * 0.5, along, out, shift.y, Vector2(shift.x, shift.z)))


static func _v3(p: Vector2, y: float) -> Vector3:
	return Vector3(p.x, y, p.y)
