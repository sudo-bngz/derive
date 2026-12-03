extends RefCounted
## Street-level geometry for towns: road surface, sidewalks, buildings with
## shop fronts, parks, street lamps, traffic lights, signs, benches, road
## markings and parked cars.
##
## Like trees and houses, everything is appended to the chunk's props buffer
## (see props.gd), so a whole stretch of street is still one draw call.
## Each piece belongs to the chunk that contains its centre: nothing is
## clipped at chunk borders.
##
## Street sides. Each block is processed side by side. A side has an outward
## normal `n` and a travel direction `d`: the way traffic flows in the lane
## next to that kerb (right-hand traffic, so the block is on the driver's
## right). North side: n = (0,-1), d = (1,0); then east, south, west.

const WorldGen := preload("res://scripts/world_gen.gd")
const Props := preload("res://scripts/props.gd")

const ASPHALT := Color(0.24, 0.25, 0.27)
const PAVEMENT := Color(0.62, 0.61, 0.58)
const MARKING := Color(0.90, 0.90, 0.86)
const LAWN := Color(0.33, 0.55, 0.24)
const ZINC := Color(0.40, 0.45, 0.50)
const ROOF_FLAT := Color(0.34, 0.33, 0.33)
const GLASS := Color(0.17, 0.22, 0.29)
const DOOR := Color(0.22, 0.16, 0.12)
const METAL := Color(0.16, 0.20, 0.19)
const LAMP_GLOW := Color(1.0, 0.95, 0.75)
const PLATE := Color(0.10, 0.22, 0.55)
const SIGN_BLUE := Color(0.10, 0.30, 0.70)
const SIGN_RED := Color(0.78, 0.10, 0.10)
const SIGN_WHITE := Color(0.95, 0.95, 0.95)
const LIGHT_RED := Color(0.85, 0.12, 0.10)
const LIGHT_AMBER := Color(0.95, 0.65, 0.10)
const LIGHT_GREEN := Color(0.15, 0.75, 0.30)
const WATER := Color(0.25, 0.50, 0.62)
const STONE := Color(0.66, 0.64, 0.60)
const WOOD := Color(0.36, 0.25, 0.15)
const BIN_GREEN := Color(0.15, 0.35, 0.22)
const TYRE := Color(0.08, 0.08, 0.09)
const HEADLIGHT := Color(1.0, 0.97, 0.80)
const TAILLIGHT := Color(0.70, 0.08, 0.08)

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
var _parked: Array[Props.Buf] = []


func _init(p_gen: WorldGen, p_props: Props) -> void:
	gen = p_gen
	_props = p_props
	for i in CAR_COLORS.size():
		var col: Color = CAR_COLORS[i]
		_parked.append(make_car(col))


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

## Appends everything of `town` whose centre lies in the chunk at `origin`
## (absolute x/z of the chunk corner). Vertices are chunk-local.
func add_chunk(b: Props.Buf, town: WorldGen.Town, origin: Vector2, size: float, lod: int) -> void:
	var road := WorldGen.ROAD_WIDTH
	var period := town.block_size + Vector2(road, road)
	var west := town.pos.x - town.half.x
	var north := town.pos.y - town.half.y
	var east := town.pos.x + town.half.x
	var south := town.pos.y + town.half.y
	var y := town.h
	var foot := y - WorldGen.TOWN_SINK - 0.4

	# Road surface, one tile per block (the block plus the roads on its west
	# and north), with a low wall where the town ends.
	# only the part of the grid this chunk can touch
	var i0 := clampi(floori((origin.x - west) / period.x) - 1, 0, town.nx)
	var i1 := clampi(floori((origin.x + size - west) / period.x) + 1, 0, town.nx)
	var j0 := clampi(floori((origin.y - north) / period.y) - 1, 0, town.nz)
	var j1 := clampi(floori((origin.y + size - north) / period.y) + 1, 0, town.nz)
	for j in range(j0, j1 + 1):
		for i in range(i0, i1 + 1):
			var ax0 := west + i * period.x
			var az0 := north + j * period.y
			var ax1 := minf(ax0 + period.x, east)
			var az1 := minf(az0 + period.y, south)
			if not _inside((ax0 + ax1) * 0.5, (az0 + az1) * 0.5, origin, size):
				continue
			var x0 := ax0 - origin.x
			var x1 := ax1 - origin.x
			var z0 := az0 - origin.y
			var z1 := az1 - origin.y
			flat_quad(b, x0, z0, x1, z1, y, ASPHALT)
			if i == 0:
				Props.quad(b, Vector3(x0, foot, z0), Vector3(x0, foot, z1), Vector3(x0, y, z1), Vector3(x0, y, z0), Vector3(-1, 0, 0), PAVEMENT)
			if i == town.nx:
				Props.quad(b, Vector3(x1, foot, z0), Vector3(x1, foot, z1), Vector3(x1, y, z1), Vector3(x1, y, z0), Vector3(1, 0, 0), PAVEMENT)
			if j == 0:
				Props.quad(b, Vector3(x0, foot, z0), Vector3(x1, foot, z0), Vector3(x1, y, z0), Vector3(x0, y, z0), Vector3(0, 0, -1), PAVEMENT)
			if j == town.nz:
				Props.quad(b, Vector3(x0, foot, z1), Vector3(x1, foot, z1), Vector3(x1, y, z1), Vector3(x0, y, z1), Vector3(0, 0, 1), PAVEMENT)

	for j in range(j0, mini(j1, town.nz - 1) + 1):
		for i in range(i0, mini(i1, town.nx - 1) + 1):
			var bx := west + WorldGen.ROAD_WIDTH + town.block_size.x * 0.5 + i * period.x
			var bz := north + WorldGen.ROAD_WIDTH + town.block_size.y * 0.5 + j * period.y
			if _inside(bx, bz, origin, size):
				_block(b, town, gen.get_block(town, i, j), origin, lod)


func _inside(x: float, z: float, origin: Vector2, size: float) -> bool:
	return x >= origin.x and x < origin.x + size and z >= origin.y and z < origin.y + size


func _block(b: Props.Buf, town: WorldGen.Town, block: WorldGen.Block, origin: Vector2, lod: int) -> void:
	# centre of the block at road level, chunk-local
	var c := Vector3(block.center.x - origin.x, town.h, block.center.y - origin.y)
	Props.box(b, c, Vector3(block.half.x * 2.0, WorldGen.CURB, block.half.y * 2.0), PAVEMENT, true)
	var ground := town.h + WorldGen.CURB
	if block.park:
		_park(b, block, c + Vector3(0.0, WorldGen.CURB, 0.0), lod)
	else:
		for bld in block.buildings:
			_building(b, bld, Vector3(bld.pos.x - origin.x, ground, bld.pos.y - origin.y), lod)
	if lod <= 1:
		for side in 4:
			_street_side(b, town, block, c, side)


# -------------------------------------------------------------- buildings

func _building(b: Props.Buf, bld: WorldGen.Building, base: Vector3, lod: int) -> void:
	if bld.tower:
		_tower(b, bld, base, lod)
		return
	var w := bld.size.x
	var h := bld.size.y
	var d := bld.size.z
	Props.box(b, base - Vector3(0.0, 0.6, 0.0), Vector3(w, h + 0.6, d), bld.wall_color, true)
	if bld.mansard:
		Props.box(b, base + Vector3(0.0, h, 0.0), Vector3(w - 1.0, 1.8, d - 1.0), ZINC, true)
	else:
		Props.box(b, base + Vector3(0.0, h, 0.0), Vector3(w - 0.7, 0.3, d - 0.7), ROOF_FLAT, true)
	if lod > 1:
		return

	# the street facade
	var n: Vector2 = SIDE_N[0]
	var facade_w := w
	var reach := d * 0.5
	if bld.facing == 1:
		n = SIDE_N[2]
	elif bld.facing == 2:
		n = SIDE_N[3]
		facade_w = d
		reach = w * 0.5
	elif bld.facing == 3:
		n = SIDE_N[1]
		facade_w = d
		reach = w * 0.5
	var out := Vector3(n.x, 0.0, n.y)
	var along := Vector3(-n.y, 0.0, n.x)
	var wall := base + out * (reach + 0.06)

	var bays := maxi(1, int(facade_w / 2.8))
	var bay_w := facade_w / bays
	for f in range(1, bld.floors):
		var wy := 3.6 + (f - 1) * 3.0 + 1.7
		for k in bays:
			var offset := -facade_w * 0.5 + (k + 0.5) * bay_w
			face_quad(b, wall + along * offset + Vector3(0.0, wy, 0.0), n, 1.1, 1.6, GLASS)

	if bld.shop:
		face_quad(b, wall + Vector3(0.0, 1.5, 0.0), n, facade_w - 1.6, 2.2, GLASS)
		face_quad(b, wall + along * (facade_w * 0.5 - 1.3) + Vector3(0.0, 1.1, 0.0) + out * 0.03, n, 1.0, 2.2, DOOR)
		# awning
		var top := wall + Vector3(0.0, 3.1, 0.0)
		var low := wall + out * 1.1 + Vector3(0.0, 2.65, 0.0)
		var half_span := along * (facade_w * 0.5 - 0.5)
		Props.quad(b, top - half_span, top + half_span, low + half_span, low - half_span, out + Vector3.UP, bld.shop_color)
		# shop sign band
		face_quad(b, wall + Vector3(0.0, 3.3, 0.0), n, facade_w - 1.0, 0.35, bld.shop_color.darkened(0.25))
	else:
		for k in bays:
			var offset := -facade_w * 0.5 + (k + 0.5) * bay_w
			if k == 0:
				face_quad(b, wall + along * offset + Vector3(0.0, 1.05, 0.0), n, 1.0, 2.1, DOOR)
			else:
				face_quad(b, wall + along * offset + Vector3(0.0, 1.9, 0.0), n, 1.1, 1.5, GLASS)

	if bld.plate:
		face_quad(b, wall + along * (-facade_w * 0.5 + 0.9) + Vector3(0.0, 3.1, 0.0) + out * 0.04, n, 0.75, 0.45, PLATE)


## A high-rise: one to three tiers stepping back, ribbons of glass running
## up every side, a glazed lobby on the street and sometimes a spire.
func _tower(b: Props.Buf, bld: WorldGen.Building, base: Vector3, lod: int) -> void:
	var w := bld.size.x
	var h := bld.size.y
	var d := bld.size.z
	var glass := bld.wall_color.darkened(0.55)
	var step := minf(w, d) * 0.14
	var y0 := -0.6
	for k in bld.tiers:
		var y1 := h
		if bld.tiers == 2:
			y1 = h * (0.7 if k == 0 else 1.0)
		elif bld.tiers == 3:
			y1 = h * (0.55 if k == 0 else (0.82 if k == 1 else 1.0))
		var tw := w - 2.0 * step * k
		var td := d - 2.0 * step * k
		Props.box(b, base + Vector3(0.0, y0, 0.0), Vector3(tw, y1 - y0, td), bld.wall_color, true)
		if lod <= 1:
			var from := 4.6 if k == 0 else y0 + 0.8
			var ribbon_h := y1 - 1.0 - from
			if ribbon_h > 2.0:
				for side in 4:
					var n: Vector2 = SIDE_N[side]
					var facade_w := tw if side % 2 == 0 else td
					var reach := (td if side % 2 == 0 else tw) * 0.5 + 0.06
					var out := Vector3(n.x, 0.0, n.y)
					var along := Vector3(-n.y, 0.0, n.x)
					var bays := maxi(2, int(facade_w / 3.4))
					var bay_w := facade_w / bays
					for bay in bays:
						var offset := -facade_w * 0.5 + (bay + 0.5) * bay_w
						face_quad(b, base + out * reach + along * offset + Vector3(0.0, from + ribbon_h * 0.5, 0.0),
								n, bay_w * 0.58, ribbon_h, glass)
		y0 = y1
	if bld.spire:
		var top_w := minf(w, d) - 2.0 * step * (bld.tiers - 1)
		Props.cone(b, base + Vector3(0.0, h, 0.0), top_w * 0.22, h * 0.16, 4, PI * 0.25, ZINC)
	if lod <= 1:
		# lobby on the street side
		var n: Vector2 = SIDE_N[0] if bld.facing == 0 else SIDE_N[2]
		var out := Vector3(n.x, 0.0, n.y)
		var wall := base + out * (d * 0.5 + 0.08)
		face_quad(b, wall + Vector3(0.0, 2.0, 0.0), n, w - 2.4, 3.4, GLASS)
		face_quad(b, wall + out * 0.03 + Vector3(0.0, 1.2, 0.0), n, 2.2, 2.4, DOOR)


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

func _park(b: Props.Buf, block: WorldGen.Block, c: Vector3, lod: int) -> void:
	var lawn := block.half - Vector2(WorldGen.SIDEWALK, WorldGen.SIDEWALK)
	Props.box(b, c, Vector3(lawn.x * 2.0, 0.10, lawn.y * 2.0), LAWN, true)
	var top := c + Vector3(0.0, 0.10, 0.0)

	if block.fountain:
		ring(b, top, 3.2, 0.55, 10, STONE)
		ring(b, top, 2.9, 0.55, 10, STONE.darkened(0.15))
		flat_disc(b, top + Vector3(0.0, 0.42, 0.0), 2.9, 10, WATER)
		Props.box(b, top, Vector3(0.5, 1.5, 0.5), STONE, true)
		Props.cone(b, top + Vector3(0.0, 1.5, 0.0), 0.55, 0.5, 4, PI * 0.25, STONE.darkened(0.1))

	if lod <= 2:
		var count := 7 + int(gen.rand_at(block.id.x, block.id.y, 60) * 7.0)
		for k in count:
			var rx := gen.rand_at(block.id.x, block.id.y, 61 + k * 4) * 2.0 - 1.0
			var rz := gen.rand_at(block.id.x, block.id.y, 62 + k * 4) * 2.0 - 1.0
			var p := Vector2(rx * (lawn.x - 2.0), rz * (lawn.y - 2.0))
			if block.fountain and p.length() < 6.5:
				continue
			var spot := WorldGen.TreeSpot.new()
			spot.kind = WorldGen.BROADLEAF
			spot.scale = lerpf(0.9, 1.4, gen.rand_at(block.id.x, block.id.y, 63 + k * 4))
			spot.tall = 1.1
			spot.yaw = gen.rand_at(block.id.x, block.id.y, 64 + k * 4) * TAU
			spot.tint = k % 3
			_props.add_tree(b, spot, top + Vector3(p.x, -0.1, p.y), lod == 2)

	if lod <= 1 and block.fountain:
		for side in 4:
			var n: Vector2 = SIDE_N[side]
			var at := top + Vector3(n.x, 0.0, n.y) * 5.2
			_bench(b, at, -n)


# ----------------------------------------------------------- street sides

## Point on a block side: `s` metres along the travel direction from the
## middle of the side, `off` metres outward from the kerb, `y` above the road.
func _at(c: Vector3, n: Vector2, d: Vector2, edge: float, s: float, off: float, y: float) -> Vector3:
	return Vector3(c.x + n.x * (edge + off) + d.x * s, c.y + y, c.z + n.y * (edge + off) + d.y * s)


func _street_side(b: Props.Buf, town: WorldGen.Town, block: WorldGen.Block, c: Vector3, side: int) -> void:
	var n: Vector2 = SIDE_N[side]
	var d: Vector2 = SIDE_D[side]
	var ns := side % 2 == 0                      # a north or south side
	var length := block.half.x * 2.0 if ns else block.half.y * 2.0
	var edge := block.half.y if ns else block.half.x
	var half_len := length * 0.5
	var curb := WorldGen.CURB
	var road := WorldGen.ROAD_WIDTH
	var bx := block.id.x
	var bz := block.id.y
	var salt := 500 + side * 100

	# street lamps on the kerb, street trees between them
	var s := -half_len + LAMP_SPACING * 0.5
	var k := 0
	while s < half_len - 3.0:
		_lamp(b, _at(c, n, d, edge, s, -0.5, curb), n)
		if block.trees and ns and s + LAMP_SPACING * 0.5 < half_len - 4.0:
			var spot := WorldGen.TreeSpot.new()
			spot.kind = WorldGen.BROADLEAF
			spot.scale = 0.75
			spot.tall = 1.15
			spot.yaw = gen.rand_at(bx, bz, salt + 40 + k) * TAU
			spot.tint = k % 3
			_props.add_tree(b, spot, _at(c, n, d, edge, s + LAMP_SPACING * 0.5, -0.9, curb - 0.1), false)
		s += LAMP_SPACING
		k += 1

	# traffic light at the end of the side, facing the oncoming lane
	_traffic_light(b, _at(c, n, d, edge, half_len - 0.7, -0.7, curb), -d)

	# signs
	if gen.rand_at(bx, bz, salt + 1) < 0.6:
		_sign(b, _at(c, n, d, edge, half_len - 5.5, -0.5, curb), -d, true)
	if gen.rand_at(bx, bz, salt + 2) < 0.35:
		_sign(b, _at(c, n, d, edge, -half_len + 6.0, -0.5, curb), -d, false)

	# a bench and a bin against the facades
	if not block.park and gen.rand_at(bx, bz, salt + 3) < 0.45:
		var bs := (gen.rand_at(bx, bz, salt + 4) - 0.5) * (length - 22.0)
		var back := -(WorldGen.SIDEWALK - 0.45)
		_bench(b, _at(c, n, d, edge, bs, back, curb), n)
		Props.box(b, _at(c, n, d, edge, bs + 1.6, back, curb), Vector3(0.4, 0.9, 0.4), BIN_GREEN, true)

	# parked cars along the kerb, clear of the corners and crossings
	s = -half_len + 8.0
	k = 0
	while s + PARKING_SLOT <= half_len - 8.0:
		var roll := gen.rand_at(bx, bz, salt + 60 + k)
		if roll < 0.5:
			var tmpl: Props.Buf = _parked[int(roll * 2.0 * _parked.size()) % _parked.size()]
			append(b, tmpl, atan2(d.x, d.y), _at(c, n, d, edge, s + PARKING_SLOT * 0.5, 1.0, 0.0))
		s += PARKING_SLOT
		k += 1

	# zebra crossing over this side's road, at the downstream end
	var stripe_from := _at(c, n, d, edge, half_len - 4.2, 0.0, 0.03)
	var across := 1.25
	while across < road - 1.0:
		var p := stripe_from + Vector3(n.x, 0.0, n.y) * across
		_strip(b, p, d, n, 3.0, 0.5)
		across += 1.25

	# Centre line of the road. A road between two blocks belongs to the block
	# on its south or east; the town's last row and column add the outer ones.
	var owns := side == 0 or side == 3
	if side == 1 and block.ix == town.nx - 1:
		owns = true
	if side == 2 and block.iz == town.nz - 1:
		owns = true
	if owns:
		s = -half_len + 1.0
		while s + 3.0 < half_len - 5.0:
			_strip(b, _at(c, n, d, edge, s, road * 0.5, 0.03), d, n, 3.0, 0.15)
			s += 6.5


## Flat painted rectangle starting at `from`, `length` along d, `width` along n.
func _strip(b: Props.Buf, from: Vector3, d: Vector2, n: Vector2, length: float, width: float) -> void:
	var dl := Vector3(d.x, 0.0, d.y) * length
	var nw := Vector3(n.x, 0.0, n.y) * width
	Props.quad(b, from, from + dl, from + dl + nw, from + nw, Vector3.UP, MARKING)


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
