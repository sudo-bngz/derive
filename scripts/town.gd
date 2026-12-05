extends RefCounted
## Street-level geometry for towns: road surface, sidewalks, buildings with
## shop fronts, parks, street lamps, traffic lights, signs, benches, road
## markings and parked cars.
##
## Like trees and houses, everything is appended to the chunk's props buffer
## (see props.gd), so a whole stretch of street is still one draw call.
## Each piece belongs to the chunk that contains its centre: nothing is
## clipped at chunk borders (except the road surface, cut per chunk).
##
## Streets are straight and blocks are polygons: see town_plan.gd for how
## a town is laid out, and add_chunk below for how it is drawn.

const WorldGen := preload("res://scripts/world_gen.gd")
const Props := preload("res://scripts/props.gd")
const TownPlan := preload("res://scripts/town_plan.gd")
const RealTown := preload("res://scripts/real_town.gd")

const ASPHALT := Color(0.15, 0.16, 0.18)
const PAVEMENT := Color(0.40, 0.40, 0.40)
const MARKING := Color(0.90, 0.90, 0.86)
const LAWN := Color(0.33, 0.55, 0.24)
const ZINC := Color(0.40, 0.45, 0.50)
const ROOF_FLAT := Color(0.34, 0.33, 0.33)
const GLASS := Color(0.17, 0.22, 0.29)
const DOOR := Color(0.22, 0.16, 0.12)
const METAL := Color(0.16, 0.20, 0.19)
const LAMP_GLOW := Color(1.0, 0.86, 0.55, Props.GLOW_NIGHT)
const WINDOW_WARM := Color(1.0, 0.74, 0.40, Props.WINDOW_LIT)
const WINDOW_COLD := Color(0.55, 0.78, 1.0, Props.WINDOW_LIT)
const SHOP_LIGHT := Color(0.86, 0.68, 0.44, Props.WINDOW_LIT)
const BEACON := Color(1.0, 0.10, 0.08, Props.NEON)
const MANHOLE := Color(0.13, 0.13, 0.14)
const GROUND := Color(0.30, 0.30, 0.31)      # between the streets of a city read from a map

## The characters of assets/signs/glyphs.png after the 64 Japanese ones.
const GLYPH_ORDER := "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789&-!+*/.'"
## What a shop can be called, and what a vertical sign can say.
const SHOP_WORDS := [
	"GROCERY", "DRUGS", "NOODLES", "BAR", "PAWN", "TATTOO", "VIDEO", "ARCADE", "BOOKS", "RAMEN",
	"CAFE", "LAUNDRY", "OPTICS", "CLINIC", "TOOLS", "PIZZA", "RECORDS", "SYNTHS", "LIQUOR", "BAKERY",
	"FLOWERS", "TAILOR", "PHARMACY", "HARDWARE", "24H MARKET", "SUSHI", "TEA", "KEYS", "REPAIRS", "VINYL",
	"BIKES", "TOYS", "RADIO", "FISH", "FRUIT", "CLOCKS", "DINER", "PHOTO", "MAPS", "SOUP",
]
const BLADE_WORDS := [
	"HOTEL", "BAR", "DRUGS", "PAWN", "RAMEN", "CAFE", "VIDEO", "OPEN", "24H", "SUSHI",
	"CLINIC", "ARCADE", "TATTOO", "VINYL", "DINER", "CLUB", "SAUNA", "NOODLE", "MOTEL", "LOANS",
]
const PLATE := Color(0.10, 0.22, 0.55)
const SIGN_BLUE := Color(0.10, 0.30, 0.70)
const SIGN_RED := Color(0.78, 0.10, 0.10)
const SIGN_WHITE := Color(0.95, 0.95, 0.95)
const LIGHT_RED := Color(0.85, 0.12, 0.10, Props.NEON)
const LIGHT_AMBER := Color(0.95, 0.65, 0.10, Props.GLOW_NIGHT)
const LIGHT_GREEN := Color(0.15, 0.75, 0.30, Props.GLOW_NIGHT)
const WATER := Color(0.25, 0.50, 0.62)
const STONE := Color(0.66, 0.64, 0.60)
const WOOD := Color(0.36, 0.25, 0.15)
const BIN_GREEN := Color(0.15, 0.35, 0.22)
const TYRE := Color(0.08, 0.08, 0.09)
const HEADLIGHT := Color(1.0, 0.97, 0.80, Props.GLOW_NIGHT)
const TAILLIGHT := Color(0.85, 0.08, 0.08, Props.GLOW_NIGHT)
const YARD := Color(0.34, 0.34, 0.34)
const STEEL_DOOR := Color(0.30, 0.33, 0.36)
const CONTAINER_COLORS := [
	Color(0.70, 0.22, 0.16), Color(0.16, 0.34, 0.60), Color(0.20, 0.48, 0.36),
	Color(0.85, 0.62, 0.16), Color(0.80, 0.80, 0.78), Color(0.48, 0.24, 0.14),
	Color(0.22, 0.56, 0.62),
]

const CAR_COLORS := [
	Color(0.82, 0.82, 0.84), Color(0.14, 0.15, 0.17), Color(0.55, 0.57, 0.60),
	Color(0.62, 0.12, 0.12), Color(0.14, 0.26, 0.48), Color(0.90, 0.88, 0.80),
	Color(0.20, 0.38, 0.30),
]

const CAR_LENGTH := 4.2
const PARKING_SLOT := 5.6
const LAMP_SPACING := 15.0

const SIDE_N := [Vector2(0, -1), Vector2(1, 0), Vector2(0, 1), Vector2(-1, 0)]
const SIDE_D := [Vector2(1, 0), Vector2(0, 1), Vector2(-1, 0), Vector2(0, -1)]

var gen: WorldGen
var _props: Props
var _real: RealTown
var _parked: Array[Props.Buf] = []
var _parked_fine: Array[Props.Buf] = []      # the same cars, for the chunks next to the player
var _lorry: Props.Buf


func _init(p_gen: WorldGen, p_props: Props) -> void:
	gen = p_gen
	_props = p_props
	for i in CAR_COLORS.size():
		var col: Color = CAR_COLORS[i]
		_parked.append(make_car(col))
		_parked_fine.append(make_fine_car(col, i, true))
	_lorry = make_lorry(Color(0.20, 0.36, 0.60))
	# paint and glass, not masonry: no texture on vehicles
	for vehicle: Props.Buf in _parked + _parked_fine + [_lorry]:
		Props.mark(vehicle, Props.PLAIN)


# ------------------------------------------------------------- primitives

## Vertical rectangle centred on `center`, facing the horizontal direction n.
static func face_quad(b: Props.Buf, center: Vector3, n: Vector2, w: float, h: float, col: Color) -> void:
	var t := Vector3(-n.y, 0.0, n.x) * (w * 0.5)
	var up := Vector3(0.0, h * 0.5, 0.0)
	Props.quad(b, center - t - up, center + t - up, center + t + up, center - t + up, Vector3(n.x, 0.0, n.y), col)


## Vertical disc (a fan of triangles) facing the horizontal direction n.
static func face_disc(b: Props.Buf, center: Vector3, n: Vector2, radius: float, sides: int, col: Color) -> void:
	var t := Vector3(-n.y, 0.0, n.x)
	var out := Vector3(n.x, 0.0, n.y)
	for i in sides:
		var a0 := TAU * i / sides
		var a1 := TAU * (i + 1) / sides
		var p0 := center + (t * cos(a0) + Vector3.UP * sin(a0)) * radius
		var p1 := center + (t * cos(a1) + Vector3.UP * sin(a1)) * radius
		Props.tri(b, center, p0, p1, out, col)


## Horizontal rectangle facing up.
static func flat_quad(b: Props.Buf, x0: float, z0: float, x1: float, z1: float, y: float, col: Color) -> void:
	Props.quad(b, Vector3(x0, y, z0), Vector3(x1, y, z0), Vector3(x1, y, z1), Vector3(x0, y, z1), Vector3.UP, col)


## Horizontal disc facing up.
static func flat_disc(b: Props.Buf, center: Vector3, radius: float, sides: int, col: Color) -> void:
	for i in sides:
		var a0 := TAU * i / sides
		var a1 := TAU * (i + 1) / sides
		var p0 := center + Vector3(cos(a0), 0.0, sin(a0)) * radius
		var p1 := center + Vector3(cos(a1), 0.0, sin(a1)) * radius
		Props.tri(b, center, p0, p1, Vector3.UP, col)


## Vertical wall of a cylinder standing on `base`.
static func ring(b: Props.Buf, base: Vector3, radius: float, height: float, sides: int, col: Color) -> void:
	var up := Vector3(0.0, height, 0.0)
	for i in sides:
		var a0 := TAU * i / sides
		var a1 := TAU * (i + 1) / sides
		var d0 := Vector3(cos(a0), 0.0, sin(a0))
		var d1 := Vector3(cos(a1), 0.0, sin(a1))
		Props.quad(b, base + d0 * radius, base + d1 * radius, base + d1 * radius + up, base + d0 * radius + up, d0 + d1, col)


## Appends a ready-made template, rotated around the vertical axis.
static func append(b: Props.Buf, tmpl: Props.Buf, yaw: float, at: Vector3) -> void:
	var rot := Basis(Vector3.UP, yaw)
	b.v.append_array(Transform3D(rot, at) * tmpl.v)
	b.n.append_array(Transform3D(rot, Vector3.ZERO) * tmpl.n)
	b.c.append_array(tmpl.c)


## A box whose long side follows the horizontal direction `along`.
static func box_along(b: Props.Buf, base: Vector3, along: Vector2, length: float, height: float, width: float, col: Color) -> void:
	if absf(along.x) > 0.5:
		Props.box(b, base, Vector3(length, height, width), col, true)
	else:
		Props.box(b, base, Vector3(width, height, length), col, true)


# -------------------------------------------------------------- templates

## A car, 4.2 m long, front toward +z, wheels on y = 0.
static func make_car(body: Color) -> Props.Buf:
	var b := Props.Buf.new()
	Props.box(b, Vector3(0.0, 0.32, 0.0), Vector3(1.8, 0.62, CAR_LENGTH), body, true)
	Props.box(b, Vector3(0.0, 0.94, -0.25), Vector3(1.58, 0.56, 2.2), GLASS, false)
	Props.box(b, Vector3(0.0, 1.50, -0.25), Vector3(1.62, 0.06, 2.24), body.darkened(0.08), true)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var wx: float = sx * 0.82
			var wz: float = sz * 1.32
			Props.box(b, Vector3(wx, 0.0, wz), Vector3(0.24, 0.64, 0.64), TYRE, true)
		var lx: float = sx * 0.62
		face_quad(b, Vector3(lx, 0.68, CAR_LENGTH * 0.5 + 0.02), Vector2(0, 1), 0.36, 0.16, HEADLIGHT)
		face_quad(b, Vector3(lx, 0.72, -CAR_LENGTH * 0.5 - 0.02), Vector2(0, -1), 0.36, 0.14, TAILLIGHT)
	return b


const CAR_MODELS := 3
const CAR_SILL := 0.21           # how far the body is from the road
const CAR_AXLES := [1.42, -1.36] # where the wheels are, from the middle
const CAR_HALF_WIDTH := 0.97
const CAR_HALF_LENGTH := 2.40

static var _car_bodies: Array = []
static var _car_bodies_low: Array = []
static var _car_wheel: Props.Buf


## A car with a shaped body, 4.8 m long, front toward +z, wheels on y = 0.
##
## The body and the wheel are made with alea (assets/cars/car.alea): the
## body is a relief seen from above, so what is done here is what a relief
## cannot hold. Its skirt is cut at the sill and arched over the wheels;
## the wheels are laid on their side; lights, mirrors, hubs and the
## underbody are added. `body` tints what alea left white. `low` uses the
## body with fewer points and plain wheels: a third of the triangles, for
## the many parked cars. Main thread only.
static func make_fine_car(body: Color, model: int, low: bool = false) -> Props.Buf:
	if _car_bodies.is_empty():
		for n in CAR_MODELS:
			_car_bodies.append(Props.load_model("res://assets/cars/body-%d.glb" % (n + 1), true))
			_car_bodies_low.append(Props.load_model("res://assets/cars/body-%d-low.glb" % (n + 1), true))
		_car_wheel = Props.load_model("res://assets/cars/wheel.glb")
	var shape: Props.Buf = (_car_bodies_low if low else _car_bodies)[posmod(model, CAR_MODELS)]
	var per_metre := 4.0 if low else 6.0
	if shape.v.is_empty():
		return make_car(body)
	var b := Props.Buf.new()
	var whiteness := {}
	for k in range(0, shape.v.size(), 3):
		var cell := _car_cell(shape, k, per_metre)
		whiteness[cell] = whiteness.get(cell, 0.0) + shape.c[k].r + shape.c[k + 1].r + shape.c[k + 2].r
	for k in range(0, shape.v.size(), 3):
		# the tile is 5 m wide with a corner at the origin: centre it
		var tri := [shape.v[k] + Vector3(-2.5, 0.0, 2.5), shape.v[k + 1] + Vector3(-2.5, 0.0, 2.5), shape.v[k + 2] + Vector3(-2.5, 0.0, 2.5)]
		# leave out the road around the car
		if tri[0].y < 0.03 and tri[1].y < 0.03 and tri[2].y < 0.03:
			continue
		# alea left the paint white and made the glass dark; one or the
		# other for the whole face, so the windows have an edge
		# (the two triangles of a square of the relief decide together)
		var paint: bool = whiteness[_car_cell(shape, k, per_metre)] > 3.0
		for i in 3:
			var p: Vector3 = tri[i]
			if p.y < 0.03:
				# the foot of the skirt: straight under the body's side
				p.x = clampf(p.x, -CAR_HALF_WIDTH, CAR_HALF_WIDTH)
				p.z = clampf(p.z, -CAR_HALF_LENGTH, CAR_HALF_LENGTH)
			var foot := CAR_SILL
			if absf(p.x) > 0.70:
				for axle: float in CAR_AXLES:
					var d := absf(p.z - axle)
					if d < 0.44:
						foot = maxf(foot, 0.30 + sqrt(0.44 * 0.44 - d * d) * 0.82)
			p.y = maxf(p.y, foot)
			b.v.push_back(p)
			b.n.push_back(shape.n[k + i])
			b.c.push_back(body if paint else GLASS.darkened(0.25))
	# what is under the car, so nothing shows through the arches
	Props.box(b, Vector3(0.0, 0.13, 0.0), Vector3(1.66, 0.22, 4.2), Color(0.03, 0.03, 0.035), false)
	for sx: float in [-1.0, 1.0]:
		for axle: float in CAR_AXLES:
			# the wheel stands on its tread, its axis across the car
			var hub := Vector3(sx * 0.83, 0.34, axle)
			if low:
				Props.box(b, Vector3(hub.x, 0.0, axle), Vector3(0.24, 0.68, 0.62), TYRE, true)
			for k in (0 if low else _car_wheel.v.size()):
				var w := _car_wheel.v[k]
				var wn := _car_wheel.n[k]
				b.v.push_back(hub + Vector3((w.y - 0.12) * sx, w.x, w.z))
				b.n.push_back(Vector3(wn.y * sx, wn.x, wn.z))
				b.c.push_back(_car_wheel.c[k])
			face_quad(b, hub + Vector3(sx * 0.125, 0.0, 0.0), Vector2(sx, 0.0), 0.36, 0.36, METAL.lightened(0.15))
			face_quad(b, hub + Vector3(sx * 0.13, 0.0, 0.0), Vector2(sx, 0.0), 0.12, 0.12, TYRE)
		# mirrors
		Props.box(b, Vector3(sx * 1.02, 0.93, 0.62), Vector3(0.16, 0.11, 0.10), body.darkened(0.3), true)
		# slim headlights and a daytime line under them
		face_quad(b, Vector3(sx * 0.60, 0.60, 2.30), Vector2(0, 1), 0.46, 0.085, HEADLIGHT)
		face_quad(b, Vector3(sx * 0.58, 0.47, 2.36), Vector2(0, 1), 0.34, 0.03, Props.glowing(Color(0.75, 0.9, 1.0), Props.NEON))
		face_quad(b, Vector3(sx * 0.66, 0.76, -2.30), Vector2(0, -1), 0.40, 0.10, TAILLIGHT)
	# one line of red across the back, plates, an air intake
	face_quad(b, Vector3(0.0, 0.76, -2.305), Vector2(0, -1), 0.95, 0.035, Props.glowing(Color(1.0, 0.10, 0.08), Props.NEON))
	face_quad(b, Vector3(0.0, 0.34, 2.41), Vector2(0, 1), 0.52, 0.12, Color(0.88, 0.88, 0.82))
	face_quad(b, Vector3(0.0, 0.40, -2.41), Vector2(0, -1), 0.52, 0.12, Color(0.88, 0.88, 0.82))
	return b


## Which square of alea's relief a triangle belongs to (the relief has
## `per_metre` squares to the metre).
static func _car_cell(shape: Props.Buf, k: int, per_metre: float) -> Vector2i:
	var mid := (shape.v[k] + shape.v[k + 1] + shape.v[k + 2]) / 3.0
	return Vector2i(floori(mid.x * per_metre), floori(-mid.z * per_metre))


## A person, 1.78 m tall, facing +z, feet on y = 0.
static func make_person(shirt: Color, trousers: Color, skin: Color, hair: Color) -> Props.Buf:
	var b := Props.Buf.new()
	Props.box(b, Vector3(-0.11, 0.0, 0.0), Vector3(0.17, 0.86, 0.20), trousers, false)
	Props.box(b, Vector3(0.11, 0.0, 0.0), Vector3(0.17, 0.86, 0.20), trousers.darkened(0.1), false)
	Props.box(b, Vector3(0.0, 0.86, 0.0), Vector3(0.44, 0.62, 0.26), shirt, true)
	Props.box(b, Vector3(-0.29, 0.90, 0.0), Vector3(0.12, 0.56, 0.14), shirt.darkened(0.12), true)
	Props.box(b, Vector3(0.29, 0.90, 0.0), Vector3(0.12, 0.56, 0.14), shirt.darkened(0.12), true)
	Props.box(b, Vector3(0.0, 1.48, 0.0), Vector3(0.22, 0.24, 0.22), skin, false)
	Props.box(b, Vector3(0.0, 1.72, 0.0), Vector3(0.24, 0.06, 0.24), hair, true)
	return b


# ------------------------------------------------------------------ chunk

## Appends everything of `town` that belongs to the chunk at `origin`
## (absolute x/z of the chunk corner): the road surface under the chunk,
## and every block, street marking and monument whose centre lies in it.
##
## A town's plan is in coordinates from the town centre (town_plan.gd).
## Things with a front (buildings, the furniture of a street side) are built
## in a frame of their own, x along the front and -z toward the street, then
## turned into place.
func add_chunk(b: Props.Buf, town: WorldGen.Town, origin: Vector2, size: float, lod: int) -> void:
	var shift := town.pos - origin                # town centre, from the chunk corner
	var y := town.h
	var lo := -shift
	var hi := lo + Vector2(size, size)

	# the road surface: the part of the town's outline over this chunk
	var ground := town.outline
	ground = TownPlan.clip(ground, Vector2(-1, 0), -lo.x)
	if not ground.is_empty():
		ground = TownPlan.clip(ground, Vector2(1, 0), hi.x)
	if not ground.is_empty():
		ground = TownPlan.clip(ground, Vector2(0, -1), -lo.y)
	if not ground.is_empty():
		ground = TownPlan.clip(ground, Vector2(0, 1), hi.y)
	if ground.size() >= 3:
		var at := Vector3(shift.x, 0.0, shift.y)
		for i in range(1, ground.size() - 1):
			Props.tri(b, at + _v3(ground[0], y), at + _v3(ground[i], y), at + _v3(ground[i + 1], y), Vector3.UP, GROUND if town.real != null else ASPHALT)
		# a low wall where the town ends
		var foot := y - WorldGen.TOWN_SINK - 0.4
		for i in ground.size():
			var p := ground[i]
			var q := ground[(i + 1) % ground.size()]
			if absf(TownPlan.distance(town.outline, (p + q) * 0.5)) < 0.02:
				var n := TownPlan.normal(p, q)
				Props.quad(b, at + _v3(p, foot), at + _v3(q, foot), at + _v3(q, y), at + _v3(p, y), Vector3(n.x, 0.0, n.y), PAVEMENT)

	if town.real != null:
		# a city read from a map has its own builder
		if _real == null:
			_real = RealTown.new(gen, self)
		_real.add_chunk(b, town, origin, lod)
		return

	var middle := (lo + hi) * 0.5
	for block in gen.blocks_near(town, middle, size * 0.5):
		if _in(block.center, lo, hi):
			_block(b, town, block, shift, lod)

	if lod <= 2:
		for index in town.streets.size():
			var street: Array = town.streets[index]
			var from: Vector2 = street[0]
			var to: Vector2 = street[1]
			if _in((from + to) * 0.5, lo, hi):
				_street_marks(b, town, index, from, to, street[2], shift, lod)

	for place: Array in town.places:
		var centre: Vector2 = place[0]
		if _in(centre, lo, hi):
			_place(b, town, centre, place[1], town.places.find(place), shift, lod)


func _inside(x: float, z: float, origin: Vector2, size: float) -> bool:
	return x >= origin.x and x < origin.x + size and z >= origin.y and z < origin.y + size


func _in(p: Vector2, lo: Vector2, hi: Vector2) -> bool:
	return p.x >= lo.x and p.x < hi.x and p.y >= lo.y and p.y < hi.y


static func _v3(p: Vector2, y: float) -> Vector3:
	return Vector3(p.x, y, p.y)


## The frame of something with a front: x along the front, -z out of it.
func frame(origin: Vector2, along: Vector2, out: Vector2, y: float, shift: Vector2) -> Transform3D:
	return Transform3D(
			Basis(Vector3(along.x, 0.0, along.y), Vector3.UP, Vector3(-out.x, 0.0, -out.y)),
			Vector3(origin.x + shift.x, y, origin.y + shift.y))


## Moves what was built in a frame into the chunk.
func put(b: Props.Buf, part: Props.Buf, frame: Transform3D) -> void:
	if not part.v.is_empty():
		b.v.append_array(frame * part.v)
		b.n.append_array(Transform3D(frame.basis, Vector3.ZERO) * part.n)
		b.c.append_array(part.c)
	if not part.lit_v.is_empty():
		b.lit_v.append_array(frame * part.lit_v)
		b.lit_n.append_array(Transform3D(frame.basis, Vector3.ZERO) * part.lit_n)
		b.lit_c.append_array(part.lit_c)
		b.lit_uv.append_array(part.lit_uv)
		b.lit_uv2.append_array(part.lit_uv2)


# ------------------------------------------------- faces of light and signs
# These go to the chunk's third surface (shaders/lights.gdshader).

## One triangle of that surface, its front toward `hint`.
static func lit_tri(b: Props.Buf, p0: Vector3, p1: Vector3, p2: Vector3, t0: Vector2, t1: Vector2, t2: Vector2,
		hint: Vector3, col: Color, extra: Vector2) -> void:
	var nn := (p2 - p0).cross(p1 - p0)
	if nn.dot(hint) < 0.0:
		var tp := p1
		p1 = p2
		p2 = tp
		var tt := t1
		t1 = t2
		t2 = tt
		nn = -nn
	nn = nn.normalized()
	b.lit_v.push_back(p0)
	b.lit_v.push_back(p1)
	b.lit_v.push_back(p2)
	b.lit_uv.push_back(t0)
	b.lit_uv.push_back(t1)
	b.lit_uv.push_back(t2)
	for i in 3:
		b.lit_n.push_back(nn)
		b.lit_c.push_back(col)
		b.lit_uv2.push_back(extra)


## A wall from p to q, between two heights, whose windows the shader draws.
## `seed` (0 to 1) gives each building its own pattern of lit windows.
static func lit_wall(b: Props.Buf, p: Vector2, q: Vector2, y0: float, y1: float, col: Color, seed: float, glass: bool = false) -> void:
	var n := TownPlan.normal(p, q)
	var hint := Vector3(n.x, 0.0, n.y)
	var w := p.distance_to(q)
	var extra := Vector2(seed, 1.0 if glass else 0.0)
	var wall := Color(col.r, col.g, col.b, 1.0)
	var a := _v3(p, y0)
	var c := _v3(q, y1)
	lit_tri(b, a, _v3(q, y0), c, Vector2(0.0, y0), Vector2(w, y0), Vector2(w, y1), hint, wall, extra)
	lit_tri(b, a, c, _v3(p, y1), Vector2(0.0, y0), Vector2(w, y1), Vector2(0.0, y1), hint, wall, extra)


## Walls of light around a polygon, and an ordinary lid on top.
func _lit_prism(b: Props.Buf, pts: PackedVector2Array, y0: float, y1: float, wall: Color, top: Color, seed: float, glass: bool = false) -> void:
	var count := pts.size()
	for i in count:
		lit_wall(b, pts[i], pts[(i + 1) % count], y0, y1, wall, seed, glass)
	for i in range(1, count - 1):
		Props.tri(b, _v3(pts[0], y1), _v3(pts[i], y1), _v3(pts[i + 1], y1), Vector3.UP, top)


## One character of a sign: a square of side `size` centred on `center`,
## facing `n`. `which` is its place in the atlas (assets/signs): 0 to 63
## are Japanese characters, then come capitals, digits and marks.
static func glyph(b: Props.Buf, center: Vector3, n: Vector3, size: float, which: int, col: Color, seed: float) -> void:
	var right := Vector3.UP.cross(n).normalized() * (size * 0.5)
	var up := Vector3(0.0, size * 0.5, 0.0)
	var u0 := (which % 16) / 16.0 + 0.002
	var v0 := (which / 16) / 8.0 + 0.003
	var u1 := u0 + 0.0585
	var v1 := v0 + 0.119
	var ink := Color(col.r, col.g, col.b, 0.0)
	var extra := Vector2(seed, 0.0)
	var tl := center - right + up
	var tr := center + right + up
	var br := center + right - up
	var bl := center - right - up
	lit_tri(b, tl, tr, br, Vector2(u0, v0), Vector2(u1, v0), Vector2(u1, v1), n, ink, extra)
	lit_tri(b, tl, br, bl, Vector2(u0, v0), Vector2(u1, v1), Vector2(u0, v1), n, ink, extra)


## A screen `w` wide and `h` high centred on `center`, facing `n`, showing
## advertisement `film` (0 or 1: see assets/ads), starting `phase` (0 to 1)
## of the way through. With `rows` above 1 the screen is that many films
## one above the other, alternating.
static func lit_screen(b: Props.Buf, center: Vector3, n: Vector3, w: float, h: float, film: int, phase: float, rows: int = 1) -> void:
	var right := Vector3.UP.cross(n).normalized() * (w * 0.5)
	var up := Vector3(0.0, h * 0.5, 0.0)
	var mark := Color(1.0, 1.0, 1.0, 0.3)
	var extra := Vector2(phase, float(film))
	var tl := center - right + up
	var tr := center + right + up
	var br := center + right - up
	var bl := center - right - up
	lit_tri(b, tl, tr, br, Vector2(0, 0), Vector2(1, 0), Vector2(1, rows), n, mark, extra)
	lit_tri(b, tl, br, bl, Vector2(0, 0), Vector2(1, rows), Vector2(0, rows), n, mark, extra)


## Whether a building is a wall of glass: three towers in four, four low
## buildings in ten. The far skyline asks the same question.
static func is_glass(seed: float, tower: bool) -> bool:
	return fposmod(seed * 11.0, 1.0) < (0.75 if tower else 0.4)


# ------------------------------------------------------- poles and wires

const POLE := Color(0.40, 0.40, 0.38)
const WIRE := Color(0.035, 0.035, 0.04, Props.PLAIN)
## Where the wires hold on to a pole: across the street's direction, and up.
const WIRE_HOLDS := [Vector2(-0.75, 8.05), Vector2(0.0, 8.35), Vector2(0.75, 8.05), Vector2(0.45, 6.1)]


## A utility pole as in a Japanese street: concrete, two crossarms, and on
## some a transformer. `along` is the direction its wires run.
static func utility_pole(b: Props.Buf, base: Vector3, along: Vector2, transformer: bool) -> void:
	var across := Vector2(-along.y, along.x)
	Props.box(b, base, Vector3(0.22, 8.4, 0.22), POLE, true)
	box_along(b, base + Vector3(0.0, 7.9, 0.0), across, 1.8, 0.1, 0.1, POLE.darkened(0.3))
	box_along(b, base + Vector3(0.0, 7.2, 0.0), across, 1.2, 0.08, 0.08, POLE.darkened(0.3))
	for hold: Vector2 in [Vector2(-0.75, 8.0), Vector2(0.75, 8.0)]:
		Props.box(b, base + Vector3(across.x * hold.x, hold.y, across.y * hold.x), Vector3(0.08, 0.14, 0.08), Color(0.75, 0.75, 0.72), true)
	if transformer:
		var side := Vector3(across.x, 0.0, across.y) * 0.42
		Props.box(b, base + side + Vector3(0.0, 6.2, 0.0), Vector3(0.46, 0.8, 0.46), Color(0.50, 0.52, 0.50), true)
		Props.box(b, base + side + Vector3(0.0, 7.0, 0.0), Vector3(0.12, 0.25, 0.12), Color(0.75, 0.75, 0.72), true)


## The wires from one pole to the next: three thin ones at the top and a
## thick cable below, each hanging a little.
static func wires(b: Props.Buf, from: Vector3, to: Vector3) -> void:
	var run := Vector2(to.x - from.x, to.z - from.z)
	var length := run.length()
	if length < 1.0:
		return
	var across := Vector2(-run.y, run.x) / length
	for k in WIRE_HOLDS.size():
		var hold: Vector2 = WIRE_HOLDS[k]
		var shift := Vector3(across.x * hold.x, hold.y, across.y * hold.x)
		wire(b, from + shift, to + shift, length * (0.018 if k < 3 else 0.03), 0.035 if k < 3 else 0.09)


## One wire, hanging by `sag` in the middle: a ribbon in four pieces.
static func wire(b: Props.Buf, from: Vector3, to: Vector3, sag: float, thick: float) -> void:
	var up := Vector3(0.0, thick * 0.5, 0.0)
	var previous := from
	for k in range(1, 5):
		var t := k / 4.0
		var next := from.lerp(to, t) - Vector3(0.0, sag * 4.0 * t * (1.0 - t), 0.0)
		Props.quad(b, previous - up, next - up, next + up, previous + up, Vector3(to.z - from.z, 0.0, from.x - to.x), WIRE)
		previous = next


## A sign facing `n`: a column going down from `first`, or a row going to
## the reader's right. With `word` it spells it; without, it strings
## `count` Japanese characters together by chance.
func _sign_text(b: Props.Buf, first: Vector3, n: Vector3, size: float, count: int, column: bool, col: Color, seed: float, word: String = "") -> void:
	var step := Vector3(0.0, -size, 0.0) if column else Vector3.UP.cross(n).normalized() * size
	var code := int(seed * 9973.0)
	if word != "":
		count = word.length()
	for k in count:
		var which := posmod(code * (k * 2 + 3) + k * 29 + code / 7, 64)
		if word != "":
			which = GLYPH_ORDER.find(word[k])
			if which < 0:
				continue          # a space
			which += 64
		glyph(b, first + step * k, n, size, which, col, seed)


## A word for a sign, no longer than `fit` letters ("" if none is that short).
static func sign_word(words: Array, seed: float, fit: int) -> String:
	var start := int(seed * 7919.0)
	for k in words.size():
		var word: String = words[(start + k) % words.size()]
		if word.length() <= fit:
			return word
	return ""


## A building's outline in its own frame.
func local_shape(bld: WorldGen.Building) -> PackedVector2Array:
	return _local(bld.footprint, bld.origin, bld.along, bld.out)


## A polygon seen from a frame: x along the front, y (z) going back.
func _local(poly: PackedVector2Array, origin: Vector2, along: Vector2, out: Vector2) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for p in poly:
		var d := p - origin
		pts.push_back(Vector2(d.dot(along), -d.dot(out)))
	return pts


## Walls around a polygon from y0 to y1, and a lid on top.
func _prism(b: Props.Buf, pts: PackedVector2Array, y0: float, y1: float, wall: Color, top: Color) -> void:
	var count := pts.size()
	for i in count:
		var p := pts[i]
		var q := pts[(i + 1) % count]
		var n := TownPlan.normal(p, q)
		Props.quad(b, _v3(p, y0), _v3(q, y0), _v3(q, y1), _v3(p, y1), Vector3(n.x, 0.0, n.y), wall)
	for i in range(1, count - 1):
		Props.tri(b, _v3(pts[0], y1), _v3(pts[i], y1), _v3(pts[i + 1], y1), Vector3.UP, top)


func _block(b: Props.Buf, town: WorldGen.Town, block: WorldGen.Block, shift: Vector2, lod: int) -> void:
	var ground := town.h + WorldGen.CURB
	var here := Transform3D(Basis.IDENTITY, Vector3(shift.x, 0.0, shift.y))
	var slab := Props.Buf.new()
	_prism(slab, block.poly, town.h, ground, PAVEMENT, YARD if block.industrial else PAVEMENT)
	if block.park:
		_park(slab, town, block, ground, lod)
	put(b, slab, here)

	if not block.park:
		for bld in gen.buildings_of(town, block):
			var part := Props.Buf.new()
			_building(part, bld, lod)
			put(b, part, frame(bld.origin, bld.along, bld.out, ground, shift))

	if lod <= 1:
		var count := block.poly.size()
		for i in count:
			var p := block.poly[i]
			var q := block.poly[(i + 1) % count]
			var length := p.distance_to(q)
			if length < 6.0:
				continue
			var part := Props.Buf.new()
			_street_side(part, block, i, length, lod == 0)
			put(b, part, frame((p + q) * 0.5, (q - p) / length, TownPlan.normal(p, q), town.h, shift))


# -------------------------------------------------------------- buildings
# Each is built in its own frame: the street front runs along x, centred
# on 0, at z = 0; the street is toward -z; y = 0 is the sidewalk.

const FRONT := Vector2(0, -1)


func _building(b: Props.Buf, bld: WorldGen.Building, lod: int) -> void:
	var pts := _local(bld.footprint, bld.origin, bld.along, bld.out)
	match bld.kind:
		WorldGen.KIND_FACTORY:
			_factory(b, bld, pts, lod)
			return
		WorldGen.KIND_WAREHOUSE:
			_warehouse(b, bld, lod)
			return
		WorldGen.KIND_TANK:
			_tank(b, bld)
			return
		WorldGen.KIND_SILOS:
			_silos(b, bld)
			return
		WorldGen.KIND_CONTAINERS:
			_containers(b, bld)
			return
	if bld.tower:
		_tower(b, bld, pts, lod)
		return

	var w := bld.width
	var h := bld.height
	# in a city, four buildings in ten are modern: walls of glass
	# (five floors and more: a town's houses stay as they are)
	var modern: bool = bld.floors >= 5 and is_glass(bld.seed, false)
	if lod > 1 or modern:
		# the shader draws the windows, some of them lit
		_lit_prism(b, pts, -0.6, h, bld.wall_color, bld.wall_color, bld.seed, modern)
	else:
		_prism(b, pts, -0.6, h, bld.wall_color, bld.wall_color)
	var roof := TownPlan.inset(pts, 0.5 if bld.mansard else 0.35)
	if roof.size() >= 3:
		if bld.mansard:
			_prism(b, roof, h, h + 1.8, ZINC, ZINC.darkened(0.1))
		else:
			_prism(b, roof, h, h + 0.3, ROOF_FLAT, ROOF_FLAT)
	if bld.sign == WorldGen.SIGN_ROOF and lod <= 2:
		_roof_sign(b, bld, h + (1.8 if bld.mansard else 0.3))
	if lod > 1:
		return

	# the street front
	var wall := Vector3(0.0, 0.0, -0.06)
	var sx := int(bld.origin.x * 3.0)
	var sz := int(bld.origin.y * 3.0)
	var door_x := -w * 0.5 + minf(1.4, w * 0.5)
	if bld.shop:
		door_x = w * 0.5 - 1.3
	var bays := maxi(1, int(w / 2.8))
	var bay_w := w / bays
	for f in range(1, 1 if modern else bld.floors):
		var wy := 3.6 + (f - 1) * 3.0 + 1.7
		for k in bays:
			var x := -w * 0.5 + (k + 0.5) * bay_w
			face_quad(b, wall + Vector3(x, wy, 0.0), FRONT, 1.1, 1.6, _pane(sx + k, sz + f))
	if bld.shop:
		face_quad(b, wall + Vector3(-0.6, 1.5, 0.0), FRONT, maxf(w - 3.4, 1.0), 2.2, SHOP_LIGHT)
		face_quad(b, wall + Vector3(door_x, 1.1, -0.03), FRONT, 1.0, 2.2, DOOR)
		# awning and sign band
		var half_span := w * 0.5 - 0.5
		Props.quad(b, Vector3(-half_span, 3.1, -0.06), Vector3(half_span, 3.1, -0.06),
				Vector3(half_span, 2.65, -1.16), Vector3(-half_span, 2.65, -1.16), Vector3(0, 1, -1), bld.shop_color)
		if bld.sign != WorldGen.SIGN_NONE or bld.seed < 0.5:
			# a neon name over the shop
			face_quad(b, wall + Vector3(0.0, 3.42, 0.0), FRONT, w - 1.0, 0.66, bld.shop_color.darkened(0.7))
			var fit := int((w - 2.0) / 0.6)
			var letters := clampi(fit, 2, 2 + int(bld.seed * 37.0) % 4)
			# half the shops say what they sell, in English
			var word := sign_word(SHOP_WORDS, bld.seed, fit) if fposmod(bld.seed * 13.0, 1.0) < 0.5 else ""
			if word != "":
				letters = word.length()
			_sign_text(b, Vector3((letters - 1) * 0.3, 3.42, -0.09), Vector3(0, 0, -1), 0.6, letters, false, bld.neon, bld.seed, word)
			face_quad(b, wall + Vector3(0.0, 3.07, -0.02), FRONT, w - 1.0, 0.07, Props.glowing(bld.neon, Props.NEON))
		else:
			face_quad(b, wall + Vector3(0.0, 3.3, 0.0), FRONT, w - 1.0, 0.35, bld.shop_color.darkened(0.25))
	else:
		face_quad(b, wall + Vector3(door_x, 1.05, -0.02), FRONT, 1.0, 2.1, DOOR)
		for k in bays:
			var x := -w * 0.5 + (k + 0.5) * bay_w
			if absf(x - door_x) > 1.3:
				face_quad(b, wall + Vector3(x, 1.9, 0.0), FRONT, 1.1, 1.5, _pane(sx + k, sz))
	if bld.plate and w > 6.0:
		face_quad(b, wall + Vector3(w * 0.5 - 0.9, 3.1, -0.04), FRONT, 0.75, 0.45, PLATE)
	if bld.sign == WorldGen.SIGN_BLADE and h > 8.0:
		_blade_sign(b, bld, h)


## A window of a street front: the window of a room, which lights up and
## goes dark on its own (shaders/rooms.gdshaderinc); a few stay dark.
func _pane(x: int, z: int) -> Color:
	var roll := gen.rand_at(x, z, 77)
	if roll < 0.85:
		return Props.room_window(gen.rand_at(x, z, 78))
	return GLASS


## A vertical neon sign standing out from the front, read from both ways
## along the street.
func _blade_sign(b: Props.Buf, bld: WorldGen.Building, h: float) -> void:
	var size := 0.95
	var top := minf(h - 0.8, 7.0 + bld.seed * 7.0)
	var count := clampi(int((top - 4.2) / size), 2, 6)
	var word := sign_word(BLADE_WORDS, bld.seed, count) if fposmod(bld.seed * 17.0, 1.0) < 0.45 else ""
	if word != "":
		count = word.length()
	var x := (bld.width * 0.5 - 0.5) * (1.0 if bld.seed < 0.5 else -1.0)
	var first := Vector3(x, top - size * 0.5, -0.8)
	_sign_text(b, first + Vector3(0.07, 0.0, 0.0), Vector3(1, 0, 0), size, count, true, bld.neon, bld.seed, word)
	_sign_text(b, first - Vector3(0.07, 0.0, 0.0), Vector3(-1, 0, 0), size, count, true, bld.neon, bld.seed, word)
	# its edge, and the arms that hold it to the wall
	var mid := Vector3(x, top - count * size * 0.5, -0.8)
	face_quad(b, mid + Vector3(0.0, 0.0, -size * 0.5), FRONT, 0.14, count * size, Props.glowing(bld.neon, Props.NEON))
	Props.box(b, Vector3(x, top - 0.25, -0.2), Vector3(0.08, 0.08, 0.5), METAL, true)
	Props.box(b, Vector3(x, top - count * size + 0.2, -0.2), Vector3(0.08, 0.08, 0.5), METAL, true)


## A billboard on the roof, facing the street: two rows of characters.
func _roof_sign(b: Props.Buf, bld: WorldGen.Building, y: float) -> void:
	var size := clampf(bld.width * 0.2, 1.3, 2.6)
	var count := clampi(int((bld.width - 1.5) / size), 2, 5)
	var z := 0.9
	for row in 2:
		var first := Vector3((count - 1) * size * 0.5, y + 1.0 + size * (1.5 - row), z)
		_sign_text(b, first, Vector3(0, 0, -1), size, count, false, bld.neon if row == 0 else Color(0.95, 0.95, 1.0), bld.seed * 0.5 + row * 0.21)
	var span := count * size
	Props.box(b, Vector3(-span * 0.5 + 0.3, y, z + 0.15), Vector3(0.12, 1.0, 0.12), METAL, false)
	Props.box(b, Vector3(span * 0.5 - 0.3, y, z + 0.15), Vector3(0.12, 1.0, 0.12), METAL, false)
	face_quad(b, Vector3(0.0, y + 1.0 + size, z + 0.06), Vector2(0, 1), span, size * 2.0, METAL)


## How high each tier of a tower ends, as a share of its height.
static func tier_top(tiers: int, k: int) -> float:
	if tiers <= 1 or k >= tiers - 1:
		return 1.0
	return lerpf(0.46, 1.0, pow(float(k) / (tiers - 1), 0.8))


## The outline of tier `k` of a tower (empty when it has shrunk to nothing).
static func tier_shape(bld: WorldGen.Building, pts: PackedVector2Array, k: int) -> PackedVector2Array:
	if k == 0:
		return pts
	var step := minf(bld.width, bld.depth) * (0.40 / bld.tiers if bld.mega else 0.13)
	return TownPlan.inset(pts, step * k)


## A high-rise: tiers stepping back, faces whose windows are drawn by the
## shader, a glazed lobby on the street, sometimes a spire. The giants
## (`mega`) take a whole block: lines of neon up their corners, a ring of
## light at each step, and columns of characters several storeys tall.
func _tower(b: Props.Buf, bld: WorldGen.Building, pts: PackedVector2Array, lod: int) -> void:
	var h := bld.height
	var neon := Props.glowing(bld.neon, Props.NEON)
	var y0 := -0.6
	var top := pts
	for k in bld.tiers:
		var tier := tier_shape(bld, pts, k)
		if tier.size() < 3:
			break
		top = tier
		var y1 := h * tier_top(bld.tiers, k)
		_lit_prism(b, tier, y0, y1, bld.wall_color, bld.wall_color.darkened(0.3), bld.seed, is_glass(bld.seed, true))
		if bld.mega or (bld.floors >= 24 and lod <= 2):
			# a ring of light under the step
			var band := 1.6 if bld.mega else 0.7
			for i in tier.size():
				var p := tier[i]
				var q := tier[(i + 1) % tier.size()]
				var n := TownPlan.normal(p, q) * 0.12
				Props.quad(b, _v3(p + n, y1 - band), _v3(q + n, y1 - band), _v3(q + n, y1), _v3(p + n, y1), Vector3(n.x, 0.0, n.y), neon)
		if bld.mega and lod <= 2:
			# lines of light up two corners
			for i in [0, tier.size() / 2]:
				var c := tier[i]
				var away := (c - TownPlan.centroid(tier)).normalized()
				var side := Vector2(-away.y, away.x) * 0.45
				var at := c + away * 0.25
				Props.quad(b, _v3(at - side, maxf(y0, 6.0)), _v3(at + side, maxf(y0, 6.0)), _v3(at + side, y1), _v3(at - side, y1), Vector3(away.x, 0.0, away.y), neon)
		y0 = y1
	var crown := TownPlan.centroid(top)
	if bld.spire or bld.mega:
		var tall := h * (0.08 if bld.mega else 0.16)
		Props.cone(b, _v3(crown, h), TownPlan.radius(top, crown) * (0.22 if bld.mega else 0.35), tall, 4, PI * 0.25, ZINC.darkened(0.3))
		Props.box(b, _v3(crown, h + tall), Vector3(1.4, 1.4, 1.4), BEACON, true)
	elif bld.floors >= 20:
		Props.box(b, _v3(crown, h), Vector3(1.0, 1.0, 1.0), BEACON, true)
	if bld.sign == WorldGen.SIGN_BANNER and lod <= 2:
		banners(b, bld, pts)
	if lod <= 1:
		face_quad(b, Vector3(0.0, 2.0, -0.08), FRONT, maxf(bld.width - 2.4, 2.0), 3.4, SHOP_LIGHT)
		face_quad(b, Vector3(0.0, 1.2, -0.11), FRONT, 2.2, 2.4, DOOR)


## Columns of giant characters down the lowest tier of a tower: one on
## its front, and on a giant one on every long side.
func banners(b: Props.Buf, bld: WorldGen.Building, pts: PackedVector2Array) -> void:
	var tier_h := bld.height * tier_top(bld.tiers, 0)
	var count := pts.size()
	for i in count:
		var p := pts[i]
		var q := pts[(i + 1) % count]
		var length := p.distance_to(q)
		var front := absf(p.y) < 1.0 and absf(q.y) < 1.0
		if not (front or (bld.mega and length > 24.0)):
			continue
		var n := TownPlan.normal(p, q)
		var roll := gen.rand_at(int(bld.seed * 8191.0), i, 91)
		# advertisements: a whole face of the tower's first tier is a
		# screen, from above the lobby to the step. On half the long sides
		# of a giant tower, and on the front of some tall ones.
		var show := gen.rand_at(int(bld.seed * 8191.0), i, 93)
		if (bld.mega and length > 24.0 and show < 0.5) or (not bld.mega and bld.floors >= 30 and length > 14.0 and show < 0.35):
			var foot := 9.0
			var high := tier_h - foot - 2.0
			var wide := length - 1.0
			if high > 12.0:
				# a face is much taller than a film: several, one above
				# the other, each stretched to at most 1.6 times its height
				var rows := maxi(1, roundi(high / (wide * 0.5625 * 1.6)))
				lit_screen(b, _v3((p + q) * 0.5 + n * 0.35, foot + high * 0.5), Vector3(n.x, 0.0, n.y), wide, high,
						int(show * 97.0) % 2, fposmod(bld.seed * 5.0 + i * 0.31, 1.0), rows)
				continue
		var size := clampf(length * 0.16, 2.2, 13.0 if bld.mega else 5.0)
		var letters := 3 + int(roll * 4.99)
		var top := minf(tier_h - 3.0, (26.0 if bld.mega else 14.0) + letters * size + roll * tier_h * 0.5)
		letters = mini(letters, int((top - 7.0) / size))
		if letters < 2:
			continue
		var along := lerpf(0.22, 0.78, gen.rand_at(int(bld.seed * 8191.0), i, 92))
		var at := p.lerp(q, along) + n * 0.3
		var col: Color = WorldGen.NEON_COLORS[(int(bld.seed * 97.0) + i) % WorldGen.NEON_COLORS.size()]
		_sign_text(b, _v3(at, top - size * 0.5), Vector3(n.x, 0.0, n.y), size, letters, true, col, fposmod(bld.seed + i * 0.173, 1.0))


# ---------------------------------------------------------------- industry

## A factory hall that takes the shape of its block: walls, a saw-tooth
## roof (glass on the steep side of each tooth), loading doors, and tall
## chimneys that smoke.
func _factory(b: Props.Buf, bld: WorldGen.Building, pts: PackedVector2Array, lod: int) -> void:
	var h := bld.height
	var col := bld.wall_color
	_prism(b, pts, -0.6, h, col, ROOF_FLAT)

	# saw-tooth roof: the hall cut into bands along its front
	var x0 := INF
	var x1 := -INF
	for p in pts:
		x0 = minf(x0, p.x)
		x1 = maxf(x1, p.x)
	var teeth := maxi(2, int((x1 - x0) / 9.0))
	var tooth := (x1 - x0) / teeth
	var rise := 3.2
	for k in teeth:
		var xa := x0 + k * tooth
		var band := TownPlan.clip(TownPlan.clip(pts, Vector2(-1, 0), -xa), Vector2(1, 0), xa + tooth)
		if band.size() < 3:
			continue
		var heights := PackedFloat32Array()
		for p in band:
			heights.push_back(h + rise * (1.0 - clampf((p.x - xa) / tooth, 0.0, 1.0)))
		# the long slope
		for i in range(1, band.size() - 1):
			Props.tri(b, _v3(band[0], heights[0]), _v3(band[i], heights[i]), _v3(band[i + 1], heights[i + 1]), Vector3(0.3, 1, 0), ROOF_FLAT.lightened(0.1))
		for i in band.size():
			var j := (i + 1) % band.size()
			var p := band[i]
			var q := band[j]
			if absf(p.x - xa) < 0.01 and absf(q.x - xa) < 0.01:
				# the steep glazed side
				Props.quad(b, _v3(p, h), _v3(q, h), _v3(q, heights[j]), _v3(p, heights[i]), Vector3(-1, 0, 0), WINDOW_COLD)
			elif heights[i] > h + 0.01 or heights[j] > h + 0.01:
				# the outer wall carries on up to the roof
				var n := TownPlan.normal(p, q)
				if absf(n.x) < 0.999:
					Props.quad(b, _v3(p, h), _v3(q, h), _v3(q, heights[j]), _v3(p, heights[i]), Vector3(n.x, 0.0, n.y), col.darkened(0.08))

	# chimneys, banded red and white at the top
	var middle := TownPlan.centroid(pts)
	for k in bld.chimneys:
		var spot := middle + Vector2((k - (bld.chimneys - 1) * 0.5) * 9.0, 0.0)
		if TownPlan.distance(pts, spot) > -2.5:
			continue
		var at := _v3(spot, h)
		var tall := 26.0 + 9.0 * ((k * 7 + int(bld.width)) % 3)
		_tube(b, at, 1.7, 1.3, tall * 0.7, 8, Color(0.52, 0.34, 0.28))
		_tube(b, at + Vector3(0.0, tall * 0.7, 0.0), 1.3, 1.2, tall * 0.1, 8, Color(0.90, 0.90, 0.88))
		_tube(b, at + Vector3(0.0, tall * 0.8, 0.0), 1.2, 1.1, tall * 0.1, 8, Color(0.72, 0.16, 0.12))
		_tube(b, at + Vector3(0.0, tall * 0.9, 0.0), 1.1, 1.05, tall * 0.1, 8, Color(0.90, 0.90, 0.88))
		if lod <= 2:
			for puff in 4:
				var p := at + Vector3(1.5 + puff * 3.4, tall + 2.5 + puff * 2.6, 0.8 * puff)
				var r := 2.0 + puff * 0.9
				var grey := Color(0.86, 0.86, 0.87).darkened(0.04 * puff)
				Props.cone(b, p, r, r * 0.9, 6, puff * 0.6, grey)
				Props.cone(b, p, r, -r * 0.7, 6, puff * 0.6, grey.darkened(0.08))

	if lod > 1:
		return
	# street side: a coloured band, loading doors, the entrance in the middle
	var w := bld.width
	face_quad(b, Vector3(0.0, h - 1.6, -0.06), FRONT, w - 1.0, 1.2, col.darkened(0.3))
	face_quad(b, Vector3(0.0, 1.2, -0.09), FRONT, 1.6, 2.4, DOOR)
	var doors := maxi(1, int(w / 22.0))
	for k in doors:
		for side in [-1.0, 1.0]:
			var off: float = side * (8.0 + k * 11.0)
			if absf(off) < w * 0.5 - 4.0:
				face_quad(b, Vector3(off, 2.2, -0.06), FRONT, 5.0, 4.4, STEEL_DOOR)


## A warehouse: a plain shed under a low pitched roof, with dock doors.
func _warehouse(b: Props.Buf, bld: WorldGen.Building, lod: int) -> void:
	var w := bld.width
	var h := bld.height
	var d := bld.depth
	var col := bld.wall_color
	Props.box(b, Vector3(0.0, -0.6, d * 0.5), Vector3(w, h + 0.6, d), col, false)
	var ridge := h + w * 0.09
	var xa := -w * 0.5
	var xb := w * 0.5
	var roof := ROOF_FLAT.lightened(0.18)
	Props.quad(b, Vector3(xa, h, 0.0), Vector3(xa, h, d), Vector3(0.0, ridge, d), Vector3(0.0, ridge, 0.0), Vector3(-0.3, 1, 0), roof)
	Props.quad(b, Vector3(xb, h, 0.0), Vector3(xb, h, d), Vector3(0.0, ridge, d), Vector3(0.0, ridge, 0.0), Vector3(0.3, 1, 0), roof.darkened(0.08))
	Props.tri(b, Vector3(xa, h, 0.0), Vector3(xb, h, 0.0), Vector3(0.0, ridge, 0.0), Vector3(0, 0, -1), col)
	Props.tri(b, Vector3(xa, h, d), Vector3(xb, h, d), Vector3(0.0, ridge, d), Vector3(0, 0, 1), col)
	if lod > 1:
		return
	# dock doors on the front, a lorry at every other one, and the way in
	var docks := maxi(2, int(w / 8.0))
	for k in docks:
		var off := -w * 0.5 + (k + 0.5) * w / docks
		if k == docks >> 1:
			face_quad(b, Vector3(off, 1.2, -0.08), FRONT, 1.6, 2.4, DOOR)
			continue
		face_quad(b, Vector3(off, 2.6, -0.06), FRONT, 4.2, 3.8, STEEL_DOOR)
		if k % 2 == 0:
			append(b, _lorry, 0.0, Vector3(off, 0.0, -6.4))


## A storage tank: a wide cylinder under a shallow cone, with a stair band.
func _tank(b: Props.Buf, bld: WorldGen.Building) -> void:
	var r := minf(bld.width, bld.depth) * 0.5
	var h := bld.height
	var base := Vector3(0.0, 0.0, bld.depth * 0.5)
	_tube(b, base, r, r, h, 12, bld.wall_color)
	Props.cone(b, base + Vector3(0.0, h, 0.0), r, r * 0.18, 12, 0.0, bld.wall_color.darkened(0.08))
	_tube(b, base + Vector3(0.0, h * 0.62, 0.0), r + 0.05, r + 0.05, 0.5, 12, Color(0.20, 0.36, 0.56))


## Four tall silos in a square, with cone tops.
func _silos(b: Props.Buf, bld: WorldGen.Building) -> void:
	var r := minf(bld.width, bld.depth) * 0.22
	var h := bld.height * 1.35
	for k in 4:
		var at := Vector3(((k & 1) - 0.5) * r * 2.2, 0.0, bld.depth * 0.5 + ((k >> 1) - 0.5) * r * 2.2)
		_tube(b, at, r, r, h, 8, bld.wall_color.darkened(0.05 * k))
		Props.cone(b, at + Vector3(0.0, h, 0.0), r, r * 0.8, 8, 0.0, STEEL_DOOR)


## A stack of shipping containers, each its own colour.
func _containers(b: Props.Buf, bld: WorldGen.Building) -> void:
	for level in bld.floors:
		for row in 2:
			var pick := int(absf(bld.origin.x) * 3.0 + absf(bld.origin.y) * 7.0) + level * 5 + row * 11
			var col: Color = CONTAINER_COLORS[pick % CONTAINER_COLORS.size()]
			Props.box(b, Vector3(0.0, level * 2.6, bld.depth * 0.5 + (row - 0.5) * 2.5), Vector3(12.0, 2.55, 2.42), col, true)


## A cylinder or a tapering pipe standing on `base`.
static func _tube(b: Props.Buf, base: Vector3, r0: float, r1: float, height: float, sides: int, col: Color) -> void:
	var up := Vector3(0.0, height, 0.0)
	for i in sides:
		var a0 := TAU * i / sides
		var a1 := TAU * (i + 1) / sides
		var d0 := Vector3(cos(a0), 0.0, sin(a0))
		var d1 := Vector3(cos(a1), 0.0, sin(a1))
		var shade := col.darkened(0.12) if i % 2 == 0 else col
		Props.quad(b, base + d0 * r0, base + d1 * r0, base + d1 * r1 + up, base + d0 * r1 + up, d0 + d1, shade)


## A lorry, 12 m long, cab toward +z, wheels on y = 0.
static func make_lorry(cab: Color) -> Props.Buf:
	var b := Props.Buf.new()
	Props.box(b, Vector3(0.0, 0.9, -1.4), Vector3(2.5, 2.9, 9.0), Color(0.86, 0.86, 0.84), true)
	Props.box(b, Vector3(0.0, 0.6, 4.4), Vector3(2.4, 2.4, 2.2), cab, true)
	face_quad(b, Vector3(0.0, 2.2, 5.52), Vector2(0, 1), 2.0, 0.9, GLASS)
	for sx in [-1.0, 1.0]:
		for z in [-4.6, -3.4, 0.6, 4.2]:
			var wx: float = sx * 1.1
			var wz: float = z
			Props.box(b, Vector3(wx, 0.0, wz), Vector3(0.3, 1.0, 1.0), TYRE, true)
	return b


# ------------------------------------------------------------------- roads

## Appends the country road stretches whose middle lies in this chunk.
func add_roads(b: Props.Buf, bits: WorldGen.RoadBits, origin: Vector2, size: float, lod: int) -> void:
	# Far chunks have a coarse ground that can cut through a thin road:
	# there the road is drawn a little higher.
	var lift := 0.0
	if lod == 2:
		lift = 0.5
	elif lod >= 3:
		lift = 1.2
	var half := WorldGen.ROAD_HALF
	for i in bits.a.size():
		var a := bits.a[i]
		var q := bits.b[i]
		var mid := (a + q) * 0.5
		if not _inside(mid.x, mid.y, origin, size):
			continue
		var ya := bits.ha[i] + lift
		var yb := bits.hb[i] + lift
		var la := a - origin
		var lb := q - origin
		var pa := bits.pa[i] * half
		var pb := bits.pb[i] * half
		Props.quad(b,
				Vector3(la.x - pa.x, ya, la.y - pa.y), Vector3(la.x + pa.x, ya, la.y + pa.y),
				Vector3(lb.x + pb.x, yb, lb.y + pb.y), Vector3(lb.x - pb.x, yb, lb.y - pb.y),
				Vector3.UP, ASPHALT)
		if lod <= 1:
			# three dashes of centre line per stretch
			var along := lb - la
			var across := along.normalized().orthogonal() * 0.08
			for k in 3:
				var u0 := 0.08 + k * 0.33
				var u1 := u0 + 0.17
				var s0 := la + along * u0
				var s1 := la + along * u1
				var h0 := lerpf(ya, yb, u0) + 0.04
				var h1 := lerpf(ya, yb, u1) + 0.04
				Props.quad(b,
						Vector3(s0.x - across.x, h0, s0.y - across.y), Vector3(s0.x + across.x, h0, s0.y + across.y),
						Vector3(s1.x + across.x, h1, s1.y + across.y), Vector3(s1.x - across.x, h1, s1.y - across.y),
						Vector3.UP, MARKING)


# ------------------------------------------------------------------- park

## A lawn over the block, trees, and a fountain in the middle. Built in
## town coordinates (no frame).
func _park(b: Props.Buf, town: WorldGen.Town, block: WorldGen.Block, ground: float, lod: int) -> void:
	var lawn := TownPlan.inset(block.poly, WorldGen.SIDEWALK)
	if lawn.size() < 3:
		return
	_prism(b, lawn, ground, ground + 0.10, LAWN.darkened(0.15), LAWN)
	var top := _v3(block.center, ground + 0.10)
	var clear := 0.0
	if block.fountain and TownPlan.distance(lawn, block.center) < -5.0:
		clear = 6.5
		ring(b, top, 3.2, 0.55, 10, STONE)
		ring(b, top, 2.9, 0.55, 10, STONE.darkened(0.15))
		flat_disc(b, top + Vector3(0.0, 0.42, 0.0), 2.9, 10, WATER)
		Props.box(b, top, Vector3(0.5, 1.5, 0.5), STONE, true)
		Props.cone(b, top + Vector3(0.0, 1.5, 0.0), 0.55, 0.5, 4, PI * 0.25, STONE.darkened(0.1))
		if lod <= 1:
			for side in 4:
				var n: Vector2 = SIDE_N[side]
				_bench(b, top + Vector3(n.x, 0.0, n.y) * 5.2, -n)
	if lod > 2:
		return
	# trees, scattered: more of them in a large park
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for v in lawn:
		lo = lo.min(v)
		hi = hi.max(v)
	var count := clampi(int(TownPlan.area(lawn) / 190.0), 3, 90 if block.great_park else 26)
	var sx := town.seed_x * 53 + block.index
	for k in count:
		var p := Vector2(lerpf(lo.x, hi.x, gen.rand_at(sx, k, 61)), lerpf(lo.y, hi.y, gen.rand_at(sx, k, 62)))
		if TownPlan.distance(lawn, p) > -2.0 or p.distance_to(block.center) < clear:
			continue
		var spot := WorldGen.TreeSpot.new()
		spot.kind = WorldGen.BROADLEAF if gen.rand_at(sx, k, 65) < 0.85 else WorldGen.PINE
		spot.scale = lerpf(0.9, 1.5, gen.rand_at(sx, k, 63))
		spot.tall = 1.1
		spot.yaw = gen.rand_at(sx, k, 64) * TAU
		spot.tint = k % 3
		_props.add_tree(b, spot, _v3(p, ground), lod == 2)


# ----------------------------------------------------------- street sides

## The furniture of one side of a block: lamps, trees, a traffic light,
## signs, a bench, parked cars and a zebra crossing. Built in the side's
## frame: the kerb runs along x from -length / 2 to length / 2 at z = 0,
## the road is toward -z, the sidewalk toward +z, y = 0 is the road.
## Traffic on this side goes toward +x (the block on the driver's right).
func _street_side(b: Props.Buf, block: WorldGen.Block, edge: int, length: float, fine: bool) -> void:
	var half_len := length * 0.5
	var curb := WorldGen.CURB
	var road: float = block.edge_width[edge]
	var seed_x := block.index * 8 + edge
	var seed_z := int(block.center.x * 3.0) + int(block.center.y * 5.0)
	var toward := Vector2(0, -1)                 # from the sidewalk to the road
	var onward := Vector2(1, 0)                  # the way traffic goes

	# street lamps on the kerb, street trees between them
	var s := -half_len + minf(LAMP_SPACING * 0.5, half_len)
	var k := 0
	while s < half_len - 2.0:
		_lamp(b, Vector3(s, curb, 0.5), toward)
		if block.trees and s + LAMP_SPACING * 0.5 < half_len - 4.0:
			var spot := WorldGen.TreeSpot.new()
			spot.kind = WorldGen.BROADLEAF
			spot.scale = 0.75
			spot.tall = 1.15
			spot.yaw = gen.rand_at(seed_x, seed_z, 40 + k) * TAU
			spot.tint = k % 3
			_props.add_tree(b, spot, Vector3(s + LAMP_SPACING * 0.5, curb - 0.1, 0.9), false)
		s += LAMP_SPACING
		k += 1
	if length < 16.0 or road < 1.0:
		return

	# poles and wires along the smaller streets, as in a Japanese town: a
	# line of poles on the kerb, wires from one to the next, and a line
	# down to the fronts
	if road < 17.0 and length >= 20.0 and gen.rand_at(seed_x, seed_z, 9) < 0.75:
		var poles := maxi(2, roundi((length - 7.0) / 26.0) + 1)
		var last := Vector3.ZERO
		for i in poles:
			var at := Vector3(lerpf(-half_len + 3.5, half_len - 3.5, float(i) / (poles - 1)), curb, 0.32)
			utility_pole(b, at, onward, gen.rand_at(seed_x + i, seed_z, 10) < 0.4)
			if i > 0:
				wires(b, last, at)
			if gen.rand_at(seed_x + i, seed_z, 11) < 0.7:
				wire(b, at + Vector3(0.0, 6.1, 0.0), at + Vector3(2.0 + 3.0 * gen.rand_at(seed_x + i, seed_z, 12), 4.4, WorldGen.SIDEWALK - 0.05), 0.25, 0.05)
			last = at

	# traffic light at the end of the side, facing the oncoming lane
	_traffic_light(b, Vector3(half_len - 0.7, curb, 0.7), -onward)
	if gen.rand_at(seed_x, seed_z, 1) < 0.6:
		_sign(b, Vector3(half_len - 5.5, curb, 0.5), -onward, true)
	if gen.rand_at(seed_x, seed_z, 2) < 0.3 and length > 30.0:
		_sign(b, Vector3(-half_len + 6.0, curb, 0.5), -onward, false)

	# a bench and a bin against the facades
	if not block.park and not block.industrial and length > 26.0 and gen.rand_at(seed_x, seed_z, 3) < 0.45:
		var bs := (gen.rand_at(seed_x, seed_z, 4) - 0.5) * (length - 22.0)
		var back := WorldGen.SIDEWALK - 0.45
		_bench(b, Vector3(bs, curb, back), toward)
		Props.box(b, Vector3(bs + 1.6, curb, back), Vector3(0.4, 0.9, 0.4), BIN_GREEN, true)

	# parked cars along the kerb, clear of the corners and crossings
	s = -half_len + 8.0
	k = 0
	while s + PARKING_SLOT <= half_len - 8.0:
		var roll := gen.rand_at(seed_x, seed_z, 60 + k)
		if roll < 0.5:
			var pick := int(roll * 2.0 * _parked.size()) % _parked.size()
			var tmpl: Props.Buf = _parked_fine[pick] if fine else _parked[pick]
			append(b, tmpl, PI * 0.5, Vector3(s + PARKING_SLOT * 0.5, 0.0, -1.08))
		s += PARKING_SLOT
		k += 1

	# zebra crossing over this side's road, at the downstream end
	var across := 1.25
	while across < road - 1.0:
		flat_quad(b, half_len - 4.2, -across - 0.5, half_len - 1.2, -across, 0.03, MARKING)
		across += 1.25


## Paint and planting along one street, from end to end: a dashed centre
## line, or on an avenue a planted strip with a row of trees.
func _street_marks(b: Props.Buf, town: WorldGen.Town, index: int, from: Vector2, to: Vector2, width: float, shift: Vector2, lod: int) -> void:
	var length := from.distance_to(to)
	if length < 20.0:
		return
	var d := (to - from) / length
	var part := Props.Buf.new()
	if width >= 18.0:
		var keep := 44.0                         # clear of the place at either end
		var span := length - 2.0 * keep
		if span > 12.0:
			Props.box(part, Vector3.ZERO, Vector3(span, 0.16, 1.8), LAWN.darkened(0.1), true)
			if lod <= 2:
				var x := -span * 0.5 + 4.0
				var k := 0
				while x < span * 0.5 - 3.0:
					var spot := WorldGen.TreeSpot.new()
					spot.kind = WorldGen.BROADLEAF
					spot.scale = 0.85
					spot.tall = 1.25
					spot.yaw = k * 1.7
					spot.tint = k % 3
					_props.add_tree(part, spot, Vector3(x, 0.06, 0.0), lod == 2)
					x += 13.0
					k += 1
	elif lod <= 1:
		var x := -length * 0.5 + 7.0
		while x + 3.0 < length * 0.5 - 7.0:
			flat_quad(part, x, -0.08, x + 3.0, 0.08, 0.03, MARKING)
			x += 6.5
	if lod <= 1 and town.city:
		# manhole covers; town_life.gd makes some of them steam
		for hole in TownPlan.manholes(index, length, width):
			flat_disc(part, Vector3(hole.x, 0.025, hole.y), 0.45, 8, MANHOLE)
			flat_disc(part, Vector3(hole.x, 0.035, hole.y), 0.30, 6, MANHOLE.lightened(0.08))
	put(b, part, frame((from + to) * 0.5, d, Vector2(d.y, -d.x), town.h, shift))


## A place: paving, and a monument in the middle. The first place of a
## city has a triumphal arch, the second a column, a town's a fountain.
func _place(b: Props.Buf, town: WorldGen.Town, centre: Vector2, size: float, which: int, shift: Vector2, lod: int) -> void:
	var part := Props.Buf.new()
	var r := size * 0.5
	flat_disc(part, Vector3(0.0, 0.14, 0.0), r, 16, STONE.lightened(0.12))
	ring(part, Vector3.ZERO, r, 0.14, 16, STONE.darkened(0.1))
	if not town.city:
		ring(part, Vector3(0.0, 0.14, 0.0), 3.2, 0.55, 10, STONE)
		flat_disc(part, Vector3(0.0, 0.56, 0.0), 3.0, 10, WATER)
		Props.box(part, Vector3(0.0, 0.14, 0.0), Vector3(0.6, 2.2, 0.6), STONE, true)
	elif which == 0:
		# the arch: two piers and what they carry
		var stone := Color(0.86, 0.82, 0.72)
		for side in [-1.0, 1.0]:
			var x: float = side * 6.2
			Props.box(part, Vector3(x, 0.14, 0.0), Vector3(5.2, 15.0, 7.0), stone, true)
		Props.box(part, Vector3(0.0, 15.14, 0.0), Vector3(17.6, 6.5, 7.0), stone.darkened(0.05), true)
		Props.box(part, Vector3(0.0, 21.64, 0.0), Vector3(18.4, 0.8, 7.8), stone.darkened(0.12), true)
		if lod <= 1:
			face_quad(part, Vector3(0.0, 18.4, -3.56), Vector2(0, -1), 14.0, 2.0, stone.darkened(0.2))
			face_quad(part, Vector3(0.0, 18.4, 3.56), Vector2(0, 1), 14.0, 2.0, stone.darkened(0.2))
	else:
		Props.box(part, Vector3(0.0, 0.14, 0.0), Vector3(4.0, 3.0, 4.0), STONE, true)
		_tube(part, Vector3(0.0, 3.14, 0.0), 1.3, 1.1, 24.0, 10, Color(0.42, 0.50, 0.44))
		Props.box(part, Vector3(0.0, 27.14, 0.0), Vector3(2.6, 0.6, 2.6), STONE, true)
		Props.cone(part, Vector3(0.0, 27.74, 0.0), 0.9, 2.6, 5, 0.0, Color(0.80, 0.68, 0.30))
	# the arch looks down the first avenue
	var gate: Array = town.gates[0]
	var way: Vector2 = gate[1]
	put(b, part, frame(centre, Vector2(way.y, -way.x), -way, town.h, shift))


func _lamp(b: Props.Buf, base: Vector3, n: Vector2) -> void:
	var out := Vector3(n.x, 0.0, n.y)
	Props.box(b, base, Vector3(0.14, 5.2, 0.14), METAL, true)
	box_along(b, base + out * 0.5 + Vector3(0.0, 5.1, 0.0), n, 1.0, 0.1, 0.1, METAL)
	var head := base + out * 0.95 + Vector3(0.0, 4.94, 0.0)
	Props.box(b, head, Vector3(0.34, 0.14, 0.34), LAMP_GLOW, true)
	Props.quad(b, head + Vector3(-0.17, 0.0, -0.17), head + Vector3(0.17, 0.0, -0.17),
			head + Vector3(0.17, 0.0, 0.17), head + Vector3(-0.17, 0.0, 0.17), Vector3.DOWN, LAMP_GLOW)


func _traffic_light(b: Props.Buf, base: Vector3, face: Vector2) -> void:
	Props.box(b, base, Vector3(0.14, 2.5, 0.14), METAL, true)
	Props.box(b, base + Vector3(0.0, 2.5, 0.0), Vector3(0.32, 1.0, 0.32), METAL.darkened(0.3), true)
	var front := base + Vector3(face.x, 0.0, face.y) * 0.17
	face_quad(b, front + Vector3(0.0, 3.25, 0.0), face, 0.2, 0.2, LIGHT_RED)
	face_quad(b, front + Vector3(0.0, 2.98, 0.0), face, 0.2, 0.2, LIGHT_AMBER)
	face_quad(b, front + Vector3(0.0, 2.71, 0.0), face, 0.2, 0.2, LIGHT_GREEN)


## A road sign facing `face`. `crossing` = blue pedestrian-crossing square,
## otherwise a red no-entry disc.
func _sign(b: Props.Buf, base: Vector3, face: Vector2, crossing: bool) -> void:
	Props.box(b, base, Vector3(0.07, 2.3, 0.07), METAL, true)
	var out := Vector3(face.x, 0.0, face.y)
	var panel := base + Vector3(0.0, 2.55, 0.0)
	if crossing:
		face_quad(b, panel + out * 0.05, face, 0.6, 0.6, SIGN_BLUE)
		face_quad(b, panel - out * 0.05, -face, 0.6, 0.6, METAL.lightened(0.4))
		var a := panel + out * 0.07
		var along := Vector3(-face.y, 0.0, face.x)
		Props.tri(b, a - along * 0.2 - Vector3(0.0, 0.18, 0.0), a + along * 0.2 - Vector3(0.0, 0.18, 0.0),
				a + Vector3(0.0, 0.2, 0.0), out, SIGN_WHITE)
	else:
		face_disc(b, panel + out * 0.05, face, 0.32, 10, SIGN_RED)
		face_disc(b, panel - out * 0.05, -face, 0.32, 10, METAL.lightened(0.4))
		face_quad(b, panel + out * 0.07, face, 0.42, 0.11, SIGN_WHITE)


## A bench whose seat faces `face`.
func _bench(b: Props.Buf, base: Vector3, face: Vector2) -> void:
	var along := Vector2(-face.y, face.x)
	var back := Vector3(face.x, 0.0, face.y) * -0.22
	box_along(b, base + Vector3(0.0, 0.40, 0.0), along, 1.6, 0.07, 0.45, WOOD)
	box_along(b, base + back + Vector3(0.0, 0.47, 0.0), along, 1.6, 0.42, 0.06, WOOD.darkened(0.1))
	var leg := Vector3(along.x, 0.0, along.y) * 0.65
	Props.box(b, base + leg, Vector3(0.08, 0.40, 0.08), METAL, false)
	Props.box(b, base - leg, Vector3(0.08, 0.40, 0.08), METAL, false)
