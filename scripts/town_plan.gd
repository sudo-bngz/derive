extends RefCounted
## Street plans: how a town is cut into streets and blocks.
##
## A plan is made the way old European cities look from above:
##
##   1. an outline, an irregular convex shape;
##   2. one or two "places" (squares), each with straight avenues radiating
##      from it across the whole town, to gates on the outline;
##   3. everything between the avenues is cut again and again by straight
##      side streets, each across the longest side of what it cuts, a little
##      off the perpendicular, until the pieces are the size of a block.
##
## Every street is a straight line and every block a convex polygon, and no
## two blocks are alike. Blocks are then lined with buildings along their
## edges, around a courtyard, each building's footprint following the block.
##
## All coordinates are metres from the town centre (x east, y south: the
## world's x and z). Polygons are convex, listed clockwise as seen on a map
## with north up, so walking along the edges keeps the inside on the right.
##
## This script knows nothing of the world generator's classes: it fills the
## objects it is given and asks `gen` for new ones (see world_gen.gd).

const AVENUE := 20.0            # width of a radial avenue in a city, kerb to kerb
const STREET := 12.0            # a main side street
const LANE := 10.0              # every other street, and the ring around the town
const SIDEWALK := 3.0
const GRID := 48.0              # cell of the grid that finds blocks by position


## Random numbers of one plan, repeatable.
class Dice:
	var gen
	var x: int
	var z: int
	var n: int = 0

	func roll() -> float:
		n += 1
		return gen.rand_at(x, z, 2000 + n)

	func between(a: float, b: float) -> float:
		return lerpf(a, b, roll())


# ------------------------------------------------------------ polygon tools

static func area(p: PackedVector2Array) -> float:
	var total := 0.0
	var n := p.size()
	for i in n:
		var q := p[(i + 1) % n]
		total += p[i].x * q.y - q.x * p[i].y
	return total * 0.5


static func centroid(p: PackedVector2Array) -> Vector2:
	var n := p.size()
	var a := 0.0
	var c := Vector2.ZERO
	for i in n:
		var q := p[(i + 1) % n]
		var cross := p[i].x * q.y - q.x * p[i].y
		a += cross
		c += (p[i] + q) * cross
	if absf(a) < 0.0001:
		var mean := Vector2.ZERO
		for v in p:
			mean += v
		return mean / maxi(n, 1)
	return c / (3.0 * a)


static func perimeter(p: PackedVector2Array) -> float:
	var total := 0.0
	for i in p.size():
		total += p[i].distance_to(p[(i + 1) % p.size()])
	return total


## Outward unit normal of the edge from a to b.
static func normal(a: Vector2, b: Vector2) -> Vector2:
	var d := (b - a).normalized()
	return Vector2(d.y, -d.x)


## How far q is outside the polygon (negative inside).
static func distance(p: PackedVector2Array, q: Vector2) -> float:
	var worst := -INF
	for i in p.size():
		worst = maxf(worst, normal(p[i], p[(i + 1) % p.size()]).dot(q - p[i]))
	return worst


static func radius(p: PackedVector2Array, from: Vector2) -> float:
	var r := 0.0
	for v in p:
		r = maxf(r, v.distance_to(from))
	return r


## The part of polygon p where n . x <= c.
static func clip(p: PackedVector2Array, n: Vector2, c: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var count := p.size()
	for i in count:
		var cur := p[i]
		var nxt := p[(i + 1) % count]
		var dc := n.dot(cur) - c
		var dn := n.dot(nxt) - c
		if dc <= 0.0:
			_push(out, cur)
			if dn > 0.0:
				_push(out, cur + (nxt - cur) * (dc / (dc - dn)))
		elif dn <= 0.0:
			_push(out, cur + (nxt - cur) * (dc / (dc - dn)))
	if out.size() > 1 and out[0].distance_squared_to(out[out.size() - 1]) < 0.0004:
		out.remove_at(out.size() - 1)
	if out.size() < 3:
		return PackedVector2Array()
	return out


static func _push(out: PackedVector2Array, v: Vector2) -> void:
	if out.is_empty() or out[out.size() - 1].distance_squared_to(v) > 0.0004:
		out.push_back(v)


## Like clip, for polygons whose edges carry a value (the width of the street
## along them). The new edge gets `fresh`. Returns [polygon, values].
static func clip_tagged(p: PackedVector2Array, tags: PackedFloat32Array, n: Vector2, c: float, fresh: float) -> Array:
	var out := PackedVector2Array()
	var out_tags := PackedFloat32Array()
	var count := p.size()
	for i in count:
		var cur := p[i]
		var nxt := p[(i + 1) % count]
		var dc := n.dot(cur) - c
		var dn := n.dot(nxt) - c
		if dc <= 0.0:
			out.push_back(cur)
			out_tags.push_back(tags[i])
			if dn > 0.0:
				out.push_back(cur + (nxt - cur) * (dc / (dc - dn)))
				out_tags.push_back(fresh)
		elif dn <= 0.0:
			out.push_back(cur + (nxt - cur) * (dc / (dc - dn)))
			out_tags.push_back(tags[i])
	# drop edges of no length
	var clean := PackedVector2Array()
	var clean_tags := PackedFloat32Array()
	for i in out.size():
		if out[i].distance_squared_to(out[(i + 1) % out.size()]) > 0.0004:
			clean.push_back(out[i])
			clean_tags.push_back(out_tags[i])
	if clean.size() < 3:
		return [PackedVector2Array(), PackedFloat32Array()]
	return [clean, clean_tags]


## The polygon moved inward by `by` on every side.
static func inset(p: PackedVector2Array, by: float) -> PackedVector2Array:
	var out := p
	for i in p.size():
		var n := normal(p[i], p[(i + 1) % p.size()])
		out = clip(out, n, n.dot(p[i]) - by)
		if out.is_empty():
			return out
	return out


## Convex hull of some points, in this script's orientation.
static func hull(points: Array) -> PackedVector2Array:
	var pts := points.duplicate()
	pts.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.x < b.x or (a.x == b.x and a.y < b.y))
	var lower: Array = []
	for v: Vector2 in pts:
		while lower.size() >= 2 and (lower[-1] - lower[-2]).cross(v - lower[-1]) <= 0.0:
			lower.pop_back()
		lower.append(v)
	var upper: Array = []
	for k in range(pts.size() - 1, -1, -1):
		var v: Vector2 = pts[k]
		while upper.size() >= 2 and (upper[-1] - upper[-2]).cross(v - upper[-1]) <= 0.0:
			upper.pop_back()
		upper.append(v)
	lower.pop_back()
	upper.pop_back()
	var out := PackedVector2Array()
	for v: Vector2 in lower:
		out.push_back(v)
	for v: Vector2 in upper:
		out.push_back(v)
	return out


## Direction along which the polygon is longest.
static func long_axis(p: PackedVector2Array) -> Vector2:
	var c := centroid(p)
	var xx := 0.0
	var xy := 0.0
	var yy := 0.0
	for v in p:
		var d := v - c
		xx += d.x * d.x
		xy += d.x * d.y
		yy += d.y * d.y
	return Vector2.from_angle(0.5 * atan2(2.0 * xy, xx - yy))


## The two points where the line n . x = c crosses the polygon's boundary.
static func chord(p: PackedVector2Array, n: Vector2, c: float) -> Array:
	var found: Array = []
	for i in p.size():
		var cur := p[i]
		var nxt := p[(i + 1) % p.size()]
		var dc := n.dot(cur) - c
		var dn := n.dot(nxt) - c
		if (dc <= 0.0) != (dn <= 0.0):
			found.append(cur + (nxt - cur) * (dc / (dc - dn)))
	return found


# ---------------------------------------------------------------- the plan

## Fills town `t` (pos, city and seeds already set) with its outline,
## streets, places, gates and blocks.
static func build(t, gen) -> void:
	var dice := Dice.new()
	dice.gen = gen
	dice.x = t.seed_x
	dice.z = t.seed_z
	var city: bool = t.city

	# 1. the outline: points around an ellipse, pushed in and out a little
	var ax := dice.between(640.0, 880.0) if city else dice.between(96.0, 120.0)
	var az := ax * dice.between(0.74, 1.0)
	var tilt := dice.roll() * PI
	var corners := 13 if city else 9
	var ring: Array = []
	for k in corners:
		var ang := TAU * k / corners + dice.between(-0.16, 0.16)
		var r := dice.between(0.86, 1.0)
		ring.append(Vector2(cos(ang) * ax * r, sin(ang) * az * r).rotated(tilt))
	t.outline = hull(ring)
	t.radius = radius(t.outline, Vector2.ZERO)
	for i in t.outline.size():
		var n := normal(t.outline[i], t.outline[(i + 1) % t.outline.size()])
		t.outline_n.push_back(n)
		t.outline_c.push_back(n.dot(t.outline[i]))

	# 2. places, and avenues radiating from them
	var first := Vector2(dice.between(-0.10, 0.10) * ax, dice.between(-0.10, 0.10) * az).rotated(tilt)
	var centres: Array = [first]
	var sizes: Array = [36.0 if city else 20.0]
	if city:
		var second := first + Vector2.from_angle(dice.roll() * TAU) * ax * dice.between(0.40, 0.52)
		if distance(t.outline, second) < -160.0:
			centres.append(second)
			sizes.append(28.0)
	var ring_tags := PackedFloat32Array()
	ring_tags.resize(t.outline.size())
	ring_tags.fill(LANE)
	var cells: Array = [[t.outline, ring_tags, 0]]
	var avenue := AVENUE if city else LANE
	for k in centres.size():
		var spokes := 2
		if city and k == 0:
			spokes = 3 + int(dice.roll() * 2.0)      # six or eight avenues
		var base := dice.roll() * PI
		for j in spokes:
			var dir := Vector2.from_angle(base + PI * j / spokes + dice.between(-0.10, 0.10))
			cells = _cut_all(cells, centres[k], dir, avenue, t)
			for side in [1.0, -1.0]:
				var out: Vector2 = dir * side
				t.gates.append([centres[k] + out * _reach(t, centres[k], out), out])
	if city:
		# two boulevards that go through no place
		for k in 2:
			var through := Vector2(dice.between(-0.5, 0.5) * ax, dice.between(-0.5, 0.5) * az).rotated(tilt)
			cells = _cut_all(cells, through, Vector2.from_angle(dice.roll() * PI), STREET, t)

	# the pointed ends of the blocks around a place are cut off: that is
	# what opens the place
	for k in centres.size():
		var c: Vector2 = centres[k]
		var size: float = sizes[k]
		t.places.append([c, size])
		for cell: Array in cells:
			var poly: PackedVector2Array = cell[0]
			var touches := false
			for v in poly:
				if v.distance_to(c) < 0.5:
					touches = true
			if touches:
				var u := (centroid(poly) - c).normalized()
				var cut := clip_tagged(poly, cell[1], -u, -u.dot(c) - size, 0.0)
				cell[0] = cut[0]
				cell[1] = cut[1]

	# 3. districts
	var park_spot := first + Vector2.from_angle(dice.roll() * TAU) * (190.0 if city else 1000.0)
	var industry_angle := dice.roll() * TAU
	var has_industry := city or dice.roll() < 0.35
	var block_area := 9500.0 if city else 3600.0
	var has_park := false

	# 4. cut every piece until it is the size of a block
	var leaves: Array = []
	var stack := cells
	while not stack.is_empty():
		var cell: Array = stack.pop_back()
		var poly: PackedVector2Array = cell[0]
		if poly.size() < 3:
			continue
		var tags: PackedFloat32Array = cell[1]
		var depth: int = cell[2]
		var a := area(poly)
		var c := centroid(poly)
		var q := c.rotated(-tilt) / Vector2(ax, az)
		var industrial := has_industry and q.length() > 0.52 and absf(angle_difference(q.angle(), industry_angle)) < (0.42 if city else 0.6)
		var target := block_area * dice.between(0.7, 1.3) * (3.4 if industrial else 1.0)
		if city and not has_park and not industrial and a > 20000.0 and a < 75000.0 and c.distance_to(park_spot) < 230.0:
			has_park = true
			leaves.append([poly, tags, 2])            # the great park
			continue
		if a <= target or depth >= 14:
			leaves.append([poly, tags, 1 if industrial else 0])
			continue
		# The new street crosses the piece's long side at a right angle to
		# its longest edge (nearly: old streets are never quite square).
		var axis := long_axis(poly)
		var longest := 0
		var longest_fit := -1.0
		for i in poly.size():
			var e := poly[(i + 1) % poly.size()] - poly[i]
			var fit := absf(e.normalized().dot(axis)) * e.length()
			if fit > longest_fit:
				longest_fit = fit
				longest = i
		axis = (poly[(longest + 1) % poly.size()] - poly[longest]).normalized()
		var lo := INF
		var hi := -INF
		for v in poly:
			lo = minf(lo, v.dot(axis))
			hi = maxf(hi, v.dot(axis))
		var width := STREET if (city and a > 5.0 * target) else LANE
		var done := false
		for attempt in 4:
			var n := axis.rotated(dice.between(-0.07, 0.07))
			var at := (lo + hi) * 0.5 + dice.between(-0.12, 0.12) * (hi - lo)
			at += n.dot(c) - axis.dot(c)
			var one := clip_tagged(poly, tags, n, at, width)
			var two := clip_tagged(poly, tags, -n, -at, width)
			var p1: PackedVector2Array = one[0]
			var p2: PackedVector2Array = two[0]
			if p1.size() >= 3 and p2.size() >= 3 and minf(area(p1), area(p2)) >= 0.3 * a:
				var ends := chord(poly, n, at)
				if ends.size() == 2:
					t.streets.append([ends[0], ends[1], width])
				stack.append([p1, one[1], depth + 1])
				stack.append([p2, two[1], depth + 1])
				done = true
				break
		if not done:
			leaves.append([poly, tags, 1 if industrial else 0])

	# 5. blocks: each piece, minus half of every street around it
	var midtown: Vector2 = centres[0]
	var downtown: Vector2 = centres[centres.size() - 1]
	for leaf: Array in leaves:
		var poly: PackedVector2Array = leaf[0]
		var tags: PackedFloat32Array = leaf[1]
		var kind: int = leaf[2]
		var kerb := poly
		var kerb_tags := tags
		for i in poly.size():
			var n := normal(poly[i], poly[(i + 1) % poly.size()])
			var cut := clip_tagged(kerb, kerb_tags, n, n.dot(poly[i]) - tags[i] * 0.5, tags[i])
			kerb = cut[0]
			kerb_tags = cut[1]
			if kerb.is_empty():
				break
		if kerb.size() < 3 or area(kerb) < 380.0:
			continue          # too small to be a block: it stays open ground
		var block = gen.new_block()
		block.index = t.blocks.size()
		block.poly = kerb
		block.edge_width = kerb_tags
		block.center = centroid(kerb)
		block.radius = radius(kerb, block.center)
		block.walk = inset(kerb, SIDEWALK * 0.5)
		block.lot = inset(kerb, SIDEWALK)
		block.industrial = kind == 1
		block.park = kind == 2
		if city:
			var near_mid := 1.0 - smoothstep(70.0, 430.0, block.center.distance_to(midtown))
			var near_down := 0.0
			if centres.size() > 1:
				near_down = 1.0 - smoothstep(50.0, 300.0, block.center.distance_to(downtown))
			block.core = maxf(0.5 * near_mid, near_down)
			if not block.park and not block.industrial and dice.roll() < 0.025:
				block.park = true
			block.fountain = block.park
			block.walkers = 1 + int(dice.roll() * (3.0 + 4.0 * block.core))
		else:
			if not block.industrial and dice.roll() < 0.08:
				block.park = true
			block.fountain = false
			block.walkers = 1 + int(dice.roll() * 3.0)
		if block.industrial:
			block.core = 0.0
			block.walkers = 1
		block.great_park = kind == 2
		block.trees = not block.industrial and dice.roll() < 0.6
		block.cars = int(dice.roll() * 2.5) if perimeter(kerb) > 130.0 else 0
		block.phase = dice.roll()
		block.plant = int(dice.roll() * 4.0)
		t.blocks.append(block)

		# index it by position
		var lo := Vector2(INF, INF)
		var hi := Vector2(-INF, -INF)
		for v in kerb:
			lo = lo.min(v)
			hi = hi.max(v)
		for gz in range(floori(lo.y / GRID), floori(hi.y / GRID) + 1):
			for gx in range(floori(lo.x / GRID), floori(hi.x / GRID) + 1):
				var key := Vector2i(gx, gz)
				if not t.grid.has(key):
					t.grid[key] = PackedInt32Array()
				var list: PackedInt32Array = t.grid[key]
				list.push_back(block.index)
				t.grid[key] = list


## How far one can go from `from` along `dir` before leaving the outline.
static func _reach(t, from: Vector2, dir: Vector2) -> float:
	var best := INF
	for i in t.outline.size():
		var n: Vector2 = t.outline_n[i]
		var along := n.dot(dir)
		if along > 0.0001:
			best = minf(best, (t.outline_c[i] - n.dot(from)) / along)
	return best


## Cuts every piece crossed by the line through `at` along `dir`.
static func _cut_all(cells: Array, at: Vector2, dir: Vector2, width: float, t) -> Array:
	var n := dir.orthogonal()
	var c := n.dot(at)
	var out: Array = []
	for cell: Array in cells:
		var poly: PackedVector2Array = cell[0]
		var lo := INF
		var hi := -INF
		for v in poly:
			lo = minf(lo, n.dot(v))
			hi = maxf(hi, n.dot(v))
		if lo > c - 1.0 or hi < c + 1.0:
			out.append(cell)
			continue
		var one := clip_tagged(poly, cell[1], n, c, width)
		var two := clip_tagged(poly, cell[1], -n, -c, width)
		var ends := chord(poly, n, c)
		if ends.size() == 2:
			t.streets.append([ends[0], ends[1], width])
		var p1: PackedVector2Array = one[0]
		var p2: PackedVector2Array = two[0]
		if p1.size() >= 3 and area(p1) > 40.0:
			out.append([p1, one[1], cell[2]])
		if p2.size() >= 3 and area(p2) > 40.0:
			out.append([p2, two[1], cell[2]])
	return out


# ------------------------------------------------------------------- lots

## Lines a block with buildings (or fills an industrial block). Called the
## first time a block is needed.
static func fill(t, block, gen) -> void:
	var lot: PackedVector2Array = block.lot
	if block.park or lot.size() < 3 or area(lot) < 60.0:
		return
	var dice := Dice.new()
	dice.gen = gen
	dice.x = t.seed_x * 31 + block.index
	dice.z = t.seed_z
	if block.industrial:
		_fill_plant(t, block, gen, dice)
		return

	var count := lot.size()
	var normals: Array = []
	var offsets: Array = []
	for i in count:
		var n := normal(lot[i], lot[(i + 1) % count])
		normals.append(n)
		offsets.append(n.dot(lot[i]))
	# In the core, buildings are deep enough to meet in the middle of the
	# block; elsewhere a row lines each street and leaves a courtyard.
	var dense: bool = block.core > 0.3
	if t.city and block.core > 0.45 and area(lot) > 1300.0 and dice.roll() < 0.7:
		_fill_mega(t, block, gen, dice)
		return
	var depth := 80.0 if dense else (13.0 if t.city else 11.0)
	var lot_min := 15.0 if dense else 7.5
	var lot_max := 27.0 if dense else 14.0
	for i in count:
		var a := lot[i]
		var b := lot[(i + 1) % count]
		var length := a.distance_to(b)
		if length < 7.0:
			continue
		var n: Vector2 = normals[i]
		var c: float = offsets[i]
		var d := (b - a) / length
		# this edge's share of the block: closer to it than to any other edge
		var zone := clip(lot, -n, depth - c)
		for j in count:
			if j == i or zone.is_empty():
				continue
			var nj: Vector2 = normals[j]
			var cj: float = offsets[j]
			var between := nj - n
			if between.length() > 0.001:
				zone = clip(zone, between, cj - c)
		if zone.size() < 3:
			continue
		# slice it into lots along the street
		var s := 0.0
		var k := 0
		while s < length - 0.01:
			var w := dice.between(lot_min, lot_max)
			if length - (s + w) < lot_min - 1.0:
				w = length - s
			var from := d.dot(a) + s
			var piece := clip(clip(zone, -d, -from), d, from + w)
			s += w
			k += 1
			if piece.size() < 3 or area(piece) < 26.0:
				continue
			# its street front: the part of the piece on the edge
			var f0 := INF
			var f1 := -INF
			var deep := 0.0
			for v in piece:
				var back := c - n.dot(v)
				deep = maxf(deep, back)
				if back < 0.02:
					f0 = minf(f0, d.dot(v))
					f1 = maxf(f1, d.dot(v))
			if f1 - f0 < 3.6:
				continue
			var bld = gen.new_building()
			bld.footprint = piece
			bld.along = d
			bld.out = n
			bld.width = f1 - f0
			bld.depth = deep
			bld.origin = a + d * ((f0 + f1) * 0.5 - d.dot(a))
			bld.center = centroid(piece)
			bld.radius = radius(piece, bld.center)
			gen.dress_building(bld, t, block, dice, k == 1)
			block.buildings.append(bld)


## The manhole covers of a street `length` long: for each, x is its place
## along the street from the middle, y its place across, z is 1 when steam
## rises from it. `index` is the street's place in the town's list.
static func manholes(index: int, length: float, width: float) -> PackedVector3Array:
	var holes := PackedVector3Array()
	var avenue := width >= 18.0
	var keep := 50.0 if avenue else 10.0
	var x := -length * 0.5 + keep
	var k := 0
	while x < length * 0.5 - keep:
		var roll := fposmod(sin(index * 12.9898 + k * 78.233) * 43758.5453, 1.0)
		if roll < 0.6:
			var across := (4.4 if avenue else 1.7) * (1.0 if k % 2 == 0 else -1.0)
			holes.push_back(Vector3(x + roll * 9.0, across, 1.0 if roll < 0.36 else 0.0))
		x += 27.0
		k += 1
	return holes


## A tower that takes the whole block, its front on the longest street.
static func _fill_mega(t, block, gen, dice: Dice) -> void:
	var lot: PackedVector2Array = block.lot
	var best := 0
	for i in lot.size():
		if lot[i].distance_to(lot[(i + 1) % lot.size()]) > lot[best].distance_to(lot[(best + 1) % lot.size()]):
			best = i
	var a := lot[best]
	var b := lot[(best + 1) % lot.size()]
	var n := normal(a, b)
	var deep := 0.0
	for v in lot:
		deep = maxf(deep, n.dot(a) - n.dot(v))
	var bld = gen.new_building()
	bld.footprint = lot
	bld.along = (b - a).normalized()
	bld.out = n
	bld.width = a.distance_to(b)
	bld.depth = deep
	bld.origin = (a + b) * 0.5
	bld.center = centroid(lot)
	bld.radius = radius(lot, bld.center)
	bld.mega = true
	gen.dress_building(bld, t, block, dice, true)
	block.buildings.append(bld)


## A rectangle `w` wide and `deep` deep standing on the point `front`, its
## front along `d`, going back against `n`.
static func rect(front: Vector2, d: Vector2, n: Vector2, w: float, deep: float) -> PackedVector2Array:
	var a := front - d * (w * 0.5)
	var b := front + d * (w * 0.5)
	return PackedVector2Array([a, b, b - n * deep, a - n * deep])


static func _inside(poly: PackedVector2Array, shape: PackedVector2Array, margin: float) -> bool:
	for v in shape:
		if distance(poly, v) > -margin:
			return false
	return true


## An industrial block: a factory hall that takes the block's shape, or
## warehouses, tanks or containers set out along its longest side.
static func _fill_plant(t, block, gen, dice: Dice) -> void:
	var lot: PackedVector2Array = block.lot
	var yard := inset(lot, 3.0)
	if yard.size() < 3 or area(yard) < 250.0:
		return
	# the longest edge is the front
	var best := 0
	for i in lot.size():
		if lot[i].distance_to(lot[(i + 1) % lot.size()]) > lot[best].distance_to(lot[(best + 1) % lot.size()]):
			best = i
	var a := lot[best]
	var b := lot[(best + 1) % lot.size()]
	var d := (b - a).normalized()
	var n := normal(a, b)
	var plant: int = block.plant
	if area(yard) < 2200.0:
		plant = 0
	if plant == 0:
		# the hall: the whole yard, its front on the longest street
		var front0 := INF
		var front1 := -INF
		var deep := 0.0
		var edge := n.dot(a) - 3.0
		for v in yard:
			deep = maxf(deep, edge - n.dot(v))
			if edge - n.dot(v) < 0.05:
				front0 = minf(front0, d.dot(v))
				front1 = maxf(front1, d.dot(v))
		if front1 - front0 < 6.0:
			return
		var hall = gen.new_building()
		hall.footprint = yard
		hall.along = d
		hall.out = n
		hall.width = front1 - front0
		hall.depth = deep
		hall.origin = a - n * 3.0 + d * ((front0 + front1) * 0.5 - d.dot(a))
		hall.center = centroid(yard)
		hall.radius = radius(yard, hall.center)
		gen.dress_plant(hall, 1, dice)
		block.buildings.append(hall)
		return

	# an office by the street, then rows of things across the yard
	var mid := (a + b) * 0.5
	var along0 := INF
	var along1 := -INF
	var back := 0.0
	for v in yard:
		along0 = minf(along0, d.dot(v - mid))
		along1 = maxf(along1, d.dot(v - mid))
		back = maxf(back, -n.dot(v - mid))
	var office := rect(mid - n * 3.0 + d * (along0 + 9.0), d, n, 12.0, 9.0)
	if _inside(lot, office, 0.5):
		var o = gen.new_building()
		_place_rect(o, office, d, n, 12.0, 9.0)
		gen.dress_plant(o, 0, dice)
		block.buildings.append(o)
	var kind := 2 if plant == 1 else (3 if plant == 2 else 5)
	var item_w := 34.0 if kind == 2 else (14.0 if kind == 3 else 12.2)
	var item_d := 22.0 if kind == 2 else (14.0 if kind == 3 else 5.0)
	var gap_w := 7.0 if kind == 2 else (6.0 if kind == 3 else 2.4)
	var gap_d := 12.0 if kind == 2 else (6.0 if kind == 3 else 4.0)
	var row := 0
	var z := 14.0
	while z + item_d < back:
		var x := along0 + item_w * 0.5
		var col := 0
		while x + item_w * 0.5 <= along1:
			var shape := rect(mid - n * z + d * x, d, n, item_w, item_d)
			if _inside(yard, shape, 0.0) and dice.roll() > 0.15:
				var item = gen.new_building()
				_place_rect(item, shape, d, n, item_w, item_d)
				var what := kind
				if kind == 3 and (row + col) % 3 == 2:
					what = 4      # silos among the tanks
				gen.dress_plant(item, what, dice)
				block.buildings.append(item)
			x += item_w + gap_w
			col += 1
		z += item_d + gap_d
		row += 1


static func _place_rect(bld, shape: PackedVector2Array, d: Vector2, n: Vector2, w: float, deep: float) -> void:
	bld.footprint = shape
	bld.along = d
	bld.out = n
	bld.width = w
	bld.depth = deep
	bld.origin = (shape[0] + shape[1]) * 0.5
	bld.center = centroid(shape)
	bld.radius = radius(shape, bld.center)


# ------------------------------------------------------------------ paths

## Position and direction after `s` metres along a path that goes around the
## polygon, `off` metres outside it, with a rounded turn at each corner.
## Returns [position, direction]. Used for cars; with off = 0, for walkers.
static func around(p: PackedVector2Array, off: float, s: float) -> Array:
	var count := p.size()
	for i in count:
		var a := p[i]
		var b := p[(i + 1) % count]
		var c := p[(i + 2) % count]
		var length := a.distance_to(b)
		var d := (b - a) / length
		var n := Vector2(d.y, -d.x)
		if s < length:
			return [a + d * s + n * off, d]
		s -= length
		var turn := d.angle_to((c - b).normalized())
		var arc := off * turn
		if s < arc:
			var by := s / off
			return [b + n.rotated(by) * off, d.rotated(by)]
		s -= arc
	return [p[0], (p[1] - p[0]).normalized()]


## Length of that path.
static func around_length(p: PackedVector2Array, off: float) -> float:
	return perimeter(p) + TAU * off
