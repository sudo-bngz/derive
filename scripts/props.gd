extends RefCounted
## Low-poly geometry for trees and houses.
##
## Everything is written as plain, non-indexed triangle lists with flat
## normals and vertex colours, so a whole chunk's props end up in a single
## mesh surface (one draw call) sharing one material.

const WorldGen := preload("res://scripts/world_gen.gd")

const TRUNK := Color(0.36, 0.26, 0.17)
const PINE_TINTS := [Color(0.13, 0.33, 0.20), Color(0.16, 0.38, 0.22), Color(0.11, 0.29, 0.21)]
const LEAF_TINTS := [Color(0.27, 0.50, 0.18), Color(0.34, 0.55, 0.20), Color(0.42, 0.52, 0.17)]
const DOOR := Color(0.25, 0.17, 0.12)
const WINDOW := Color(0.20, 0.27, 0.36)


class Buf:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var c := PackedColorArray()


var _pine: Array[Buf] = []
var _pine_far: Array[Buf] = []
var _leaf: Array[Buf] = []
var _leaf_far: Array[Buf] = []


func _init() -> void:
	for tint in 3:
		_pine.append(_make_pine(PINE_TINTS[tint], false))
		_pine_far.append(_make_pine(PINE_TINTS[tint], true))
		_leaf.append(_make_leaf(LEAF_TINTS[tint], false))
		_leaf_far.append(_make_leaf(LEAF_TINTS[tint], true))


# ------------------------------------------------------------- primitives

## Adds one triangle. `hint` is any vector pointing to the outside of the
## face: vertex order and normal are fixed so the front face looks that way
## (Godot front faces are clockwise).
static func tri(b: Buf, p0: Vector3, p1: Vector3, p2: Vector3, hint: Vector3, col: Color) -> void:
	var nn := (p2 - p0).cross(p1 - p0)
	if nn.dot(hint) < 0.0:
		var tmp := p1
		p1 = p2
		p2 = tmp
		nn = -nn
	nn = nn.normalized()
	b.v.push_back(p0)
	b.v.push_back(p1)
	b.v.push_back(p2)
	b.n.push_back(nn)
	b.n.push_back(nn)
	b.n.push_back(nn)
	b.c.push_back(col)
	b.c.push_back(col)
	b.c.push_back(col)


## Quad given its four corners in order around the perimeter.
static func quad(b: Buf, p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, hint: Vector3, col: Color) -> void:
	tri(b, p0, p1, p2, hint, col)
	tri(b, p0, p2, p3, hint, col)


## Four walls and a top; `base` is the centre of the bottom face.
static func box(b: Buf, base: Vector3, size: Vector3, col: Color, with_top: bool) -> void:
	var hx := size.x * 0.5
	var hz := size.z * 0.5
	var y0 := base.y
	var y1 := base.y + size.y
	var x0 := base.x - hx
	var x1 := base.x + hx
	var z0 := base.z - hz
	var z1 := base.z + hz
	quad(b, Vector3(x0, y0, z1), Vector3(x1, y0, z1), Vector3(x1, y1, z1), Vector3(x0, y1, z1), Vector3(0, 0, 1), col)
	quad(b, Vector3(x0, y0, z0), Vector3(x1, y0, z0), Vector3(x1, y1, z0), Vector3(x0, y1, z0), Vector3(0, 0, -1), col)
	quad(b, Vector3(x1, y0, z0), Vector3(x1, y0, z1), Vector3(x1, y1, z1), Vector3(x1, y1, z0), Vector3(1, 0, 0), col)
	quad(b, Vector3(x0, y0, z0), Vector3(x0, y0, z1), Vector3(x0, y1, z1), Vector3(x0, y1, z0), Vector3(-1, 0, 0), col)
	if with_top:
		quad(b, Vector3(x0, y1, z0), Vector3(x1, y1, z0), Vector3(x1, y1, z1), Vector3(x0, y1, z1), Vector3(0, 1, 0), col)


## Open cone. Negative `height` points the tip downward.
static func cone(b: Buf, base: Vector3, radius: float, height: float, sides: int, phase: float, col: Color) -> void:
	var apex := base + Vector3(0.0, height, 0.0)
	var lift := Vector3(0.0, 0.4 * signf(height), 0.0)
	for i in sides:
		var a0 := phase + TAU * i / sides
		var a1 := phase + TAU * (i + 1) / sides
		var p0 := base + Vector3(cos(a0) * radius, 0.0, sin(a0) * radius)
		var p1 := base + Vector3(cos(a1) * radius, 0.0, sin(a1) * radius)
		var out := ((p0 + p1) * 0.5 - base).normalized() + lift
		tri(b, p0, p1, apex, out, col)


static func trunk(b: Buf, radius: float, height: float, sides: int, col: Color) -> void:
	for i in sides:
		var a0 := TAU * i / sides
		var a1 := TAU * (i + 1) / sides
		var d0 := Vector3(cos(a0), 0.0, sin(a0))
		var d1 := Vector3(cos(a1), 0.0, sin(a1))
		var up := Vector3(0.0, height, 0.0)
		# slightly tapered
		quad(b, d0 * radius, d1 * radius, d1 * radius * 0.7 + up, d0 * radius * 0.7 + up, d0 + d1, col)


# ------------------------------------------------------------------ trees

func _make_pine(col: Color, far: bool) -> Buf:
	var b := Buf.new()
	if far:
		cone(b, Vector3(0.0, 0.9, 0.0), 1.6, 5.3, 4, 0.0, col)
		return b
	trunk(b, 0.22, 1.6, 5, TRUNK.darkened(0.15))
	cone(b, Vector3(0.0, 1.2, 0.0), 1.75, 2.5, 6, 0.0, col.darkened(0.18))
	cone(b, Vector3(0.0, 2.7, 0.0), 1.30, 2.3, 6, 0.5, col.darkened(0.06))
	cone(b, Vector3(0.0, 4.1, 0.0), 0.85, 2.1, 6, 1.0, col.lightened(0.06))
	return b


func _make_leaf(col: Color, far: bool) -> Buf:
	var b := Buf.new()
	if far:
		cone(b, Vector3(0.0, 3.3, 0.0), 2.0, 2.2, 4, 0.0, col)
		cone(b, Vector3(0.0, 3.3, 0.0), 2.0, -1.6, 4, 0.0, col.darkened(0.2))
		return b
	trunk(b, 0.28, 2.6, 5, TRUNK)
	# main crown: a faceted blob made of two cones sharing a rim
	cone(b, Vector3(0.0, 3.4, 0.0), 2.1, 2.3, 6, 0.0, col)
	cone(b, Vector3(0.0, 3.4, 0.0), 2.1, -1.6, 6, 0.0, col.darkened(0.22))
	# smaller second blob so the silhouette is not symmetric
	cone(b, Vector3(1.1, 3.0, 0.5), 1.3, 1.5, 5, 0.7, col.lightened(0.08))
	cone(b, Vector3(1.1, 3.0, 0.5), 1.3, -1.0, 5, 0.7, col.darkened(0.15))
	return b


## Appends one tree at `at` (chunk-local position).
func add_tree(b: Buf, spot: WorldGen.TreeSpot, at: Vector3, far: bool) -> void:
	var tmpl: Buf
	if spot.kind == WorldGen.PINE:
		tmpl = _pine_far[spot.tint] if far else _pine[spot.tint]
	else:
		tmpl = _leaf_far[spot.tint] if far else _leaf[spot.tint]
	var rot := Basis(Vector3.UP, spot.yaw)
	var s := spot.scale
	var xf := Transform3D(rot.scaled(Vector3(s, s * spot.tall, s)), at)
	b.v.append_array(xf * tmpl.v)
	b.n.append_array(Transform3D(rot, Vector3.ZERO) * tmpl.n)
	b.c.append_array(tmpl.c)


# ----------------------------------------------------------------- houses

## Appends one house (or the village tower) at `at` (chunk-local position).
func add_house(b: Buf, house: WorldGen.House, at: Vector3) -> void:
	var hb := Buf.new()
	var w := house.size.x
	var wall_h := house.size.y
	var d := house.size.z
	var sink := 2.0  # walls start below ground so slopes never show a gap
	box(hb, Vector3(0.0, -sink, 0.0), Vector3(w, wall_h + sink, d), house.wall_color, false)

	if house.tower:
		cone(hb, Vector3(0.0, wall_h, 0.0), w * 0.82, house.roof, 4, PI * 0.25, house.roof_color)
		_window(hb, 0.0, wall_h - 2.2, d * 0.5, 1.0, 1.4)
	else:
		var rw := w * 0.5 + 0.35      # roof overhang
		var rd := d * 0.5 + 0.45
		var y0 := wall_h - 0.15
		var y1 := wall_h + house.roof
		var r0 := Vector3(-rw, y1, 0.0)
		var r1 := Vector3(rw, y1, 0.0)
		quad(hb, Vector3(-rw, y0, rd), Vector3(rw, y0, rd), r1, r0, Vector3(0, 1, 1), house.roof_color)
		quad(hb, Vector3(-rw, y0, -rd), Vector3(rw, y0, -rd), r1, r0, Vector3(0, 1, -1), house.roof_color.darkened(0.12))
		# gable ends, in wall colour
		var hw := w * 0.5
		var hd := d * 0.5
		tri(hb, Vector3(-hw, wall_h, -hd), Vector3(-hw, wall_h, hd), Vector3(-hw, y1 - 0.2, 0.0), Vector3(-1, 0, 0), house.wall_color)
		tri(hb, Vector3(hw, wall_h, -hd), Vector3(hw, wall_h, hd), Vector3(hw, y1 - 0.2, 0.0), Vector3(1, 0, 0), house.wall_color)
		# door and two windows on the front (+z)
		var z := hd + 0.03
		quad(hb, Vector3(-0.55, 0.0, z), Vector3(0.55, 0.0, z), Vector3(0.55, 2.0, z), Vector3(-0.55, 2.0, z), Vector3(0, 0, 1), DOOR)
		_window(hb, -w * 0.3, 1.1, hd, 1.0, 1.0)
		_window(hb, w * 0.3, 1.1, hd, 1.0, 1.0)

	var rot := Basis(Vector3.UP, house.yaw)
	b.v.append_array(Transform3D(rot, at) * hb.v)
	b.n.append_array(Transform3D(rot, Vector3.ZERO) * hb.n)
	b.c.append_array(hb.c)


static func _window(b: Buf, x: float, y: float, face_z: float, w: float, h: float) -> void:
	var z := face_z + 0.03
	quad(b, Vector3(x - w * 0.5, y, z), Vector3(x + w * 0.5, y, z),
			Vector3(x + w * 0.5, y + h, z), Vector3(x - w * 0.5, y + h, z), Vector3(0, 0, 1), WINDOW)
