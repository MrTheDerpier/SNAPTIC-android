extends Node3D
## One line of the drawing: its picture, what makes it solid, and how it goes away again.
##
## A line is a row of joints. The last joint follows the pen. A piece gets its shape as soon as both of
## its joints can't change any more. Until then it is part of the tail, whose shapes follow the pen.

enum Pen { CRAYON, RUBBER, ROCKET, BRICK }

const COLORS: Array[Color] = [Color("ffcd38"), Color("ff5fa8"), Color("2fdc9f"), Color("ff8436")]
const THICKNESS: float = 0.34
const SPACING: float = 0.5
## Straight parts get longer pieces, which are smoother to run on and cheaper.
const LONGEST: float = 1.6
const STRAIGHT: float = 0.998
## The picture is made in parts of this many pieces, so only the last part changes while drawing.
const PART: int = 16
const WALLS_AND_FLOORS: int = 1
const RIGID_BODIES: int = 4
const WALL_JUMPABLE: int = 64
## Steeper than this counts as a wall that Anon can cling to.
const STEEP: float = 0.72
## How far a rocket line moves to the back in a full turn, in widths. Makes a loop something that can be
## entered on one side and left on the other.
const DRIFT: float = 1.32
const RUB_OUT_SECONDS: float = 1.1
const TIRED_SECONDS: float = 4.0


class Piece:
	var from: Vector3
	var to: Vector3
	var start: float
	var end: float
	var shape: CollisionShape3D
	var points: PackedVector3Array


var pen: Pen = Pen.CRAYON
var width: float = 2.6
## A line on upright paper is as wide as it is deep. This is the direction of that, or zero on paper that lies.
var side: Vector3 = Vector3.ZERO
var length: float = 0.0
var is_finished: bool = false
var is_drying: bool = false
var age: float = 0.0
## Seconds, or 0 to stay.
var lifetime: float = 0.0
var brick: RigidBody3D

var _joints: PackedVector3Array = []
var _ups: PackedVector3Array = []
var _at: PackedFloat32Array = []
var _pieces: Array[Piece] = []
## Pieces that aren't solid yet, because the player is in them.
var _waiting: Array[Piece] = []
var _tail: Array[CollisionShape3D] = []
var _tail_changed: bool = false
## All corners of a rocket line together, in radians.
var _turned: float = 0.0
var _parts: Array[MeshInstance3D] = []
var _material: ShaderMaterial
var _floor: StaticBody3D
var _wall: StaticBody3D
var _erased: float = 0.0
var _pulse: float = 0.0


func setup(new_pen: Pen, shader: Shader, first: Vector3, up: Vector3) -> void:
	pen = new_pen
	global_position = first
	_material = ShaderMaterial.new()
	_material.shader = shader
	_material.set_shader_parameter(&"color", COLORS[pen])
	_material.set_shader_parameter(&"style", int(pen))
	_material.set_shader_parameter(&"ghost", 1.0 if pen == Pen.BRICK else 0.0)
	for i: int in 2:
		_joints.append(Vector3.ZERO)
		_ups.append(up)
		_at.append(0.0)


func bodies() -> Array[RID]:
	var out: Array[RID] = []
	for body: PhysicsBody3D in [_floor, _wall, brick]:
		if is_instance_valid(body):
			out.append(body.get_rid())
	return out


func piece_count() -> int:
	return _pieces.size()


## The pen went to [param point]. Returns how much longer the line is now.
func move_pen(point: Vector3, up: Vector3) -> float:
	var old: float = length
	if pen == Pen.ROCKET:
		point -= side * width * DRIFT * absf(_turned) / TAU
	var here: Vector3 = point - global_position
	var last: int = _joints.size() - 1
	_tail_changed = _tail_changed or _joints[last].distance_squared_to(here) > 0.0004
	# A fast finger makes big jumps. One long piece could not get solid while the player is at one end of it.
	var from: Vector3 = _joints[last - 1]
	var steps: int = maxi(ceili(from.distance_to(here) / LONGEST), 1)
	for i: int in range(1, steps + 1):
		_step_to(from.lerp(here, float(i) / steps), up)
	length = _at[_at.size() - 1]
	_draw_from(last - 3)
	return length - old


func _step_to(here: Vector3, up: Vector3) -> void:
	var last: int = _joints.size() - 1
	_place(last, here, up)
	if _joints[last - 1].distance_to(here) < SPACING:
		return
	if _goes_straight(last, here):
		_place(last - 1, here, up)
		_place(last, here, up)
		return
	if pen == Pen.ROCKET and last > 1 and not side.is_zero_approx():
		var before: Vector3 = (_joints[last - 1] - _joints[last - 2]).slide(side)
		_turned += before.signed_angle_to((here - _joints[last - 1]).slide(side), side)
	_joints.append(here)
	_ups.append(up)
	_at.append(_at[last])
	_make_pieces(_joints.size() - 3)


func _place(i: int, here: Vector3, up: Vector3) -> void:
	_joints[i] = here
	_ups[i] = up
	_at[i] = _at[i - 1] + _joints[i - 1].distance_to(here) if i > 0 else 0.0


func _goes_straight(last: int, here: Vector3) -> bool:
	if last < 2:
		return false
	var before: Vector3 = _joints[last - 1] - _joints[last - 2]
	if _joints[last - 2].distance_to(here) > LONGEST or _ups[last - 2].dot(_ups[last]) < 0.999:
		return false
	return before.normalized().dot((here - _joints[last - 1]).normalized()) > STRAIGHT


## The pen was lifted.
func finish() -> void:
	if is_finished:
		return
	is_finished = true
	for shape: CollisionShape3D in _tail:
		shape.queue_free()
	_tail.clear()
	# What is left after the last joint is often too short for a shape of its own.
	var last: int = _joints.size() - 1
	if last > 1 and _joints[last].distance_to(_joints[last - 1]) < SPACING * 0.4:
		_joints.resize(last)
		_ups.resize(last)
		_at.resize(last)
	length = _at[_at.size() - 1]
	_make_pieces(_joints.size() - 1)
	_draw_from(_joints.size() - 4)
	if pen == Pen.BRICK:
		_become_brick()


## Which way the line goes after joint [param i]. The last bit can be too short to tell.
func _direction(i: int) -> Vector3:
	var along: Vector3 = _joints[i + 1] - _joints[i]
	if along.length() < 0.15 and i > 0:
		along = _joints[i] - _joints[i - 1]
	return along.normalized()


## Four corners of the line at a joint: right and left on top, then left and right below.
func _corners(i: int) -> PackedVector3Array:
	var last: int = _joints.size() - 1
	var before: Vector3 = _direction(i - 1) if i > 0 else Vector3.ZERO
	var after: Vector3 = _direction(i) if i < last else Vector3.ZERO
	if before.is_zero_approx():
		before = after
	if after.is_zero_approx():
		after = before
	var along: Vector3 = before + after
	if along.length() < 0.2:
		along = after
	along = along.normalized()
	if along.is_zero_approx():
		along = _ups[i].cross(Vector3.RIGHT if absf(_ups[i].x) < 0.9 else Vector3.BACK).normalized()
	# In a corner the outside is longer.
	var stretch: float = 1.0 / maxf(along.dot(after), 0.6)
	if side.is_zero_approx():
		var up: Vector3 = _ups[i]
		var right: Vector3 = along.cross(up).normalized() * width * 0.5 * stretch
		var down: Vector3 = up * -THICKNESS
		return PackedVector3Array([_joints[i] + right, _joints[i] - right, _joints[i] - right + down, _joints[i] + right + down])
	var out: Vector3 = side * width * 0.5
	var lift: Vector3 = side.cross(along).normalized() * THICKNESS * 0.5 * stretch
	return PackedVector3Array([_joints[i] + out + lift, _joints[i] - out + lift, _joints[i] - out - lift, _joints[i] + out - lift])


#region Solid

## Makes everything solid up to joint [param end].
func _make_pieces(end: int) -> void:
	for i: int in range(_pieces.size(), end):
		var piece := Piece.new()
		piece.from = _joints[i]
		piece.to = _joints[i + 1]
		piece.start = _at[i]
		piece.end = _at[i + 1]
		piece.points = _corners(i)
		piece.points.append_array(_corners(i + 1))
		_pieces.append(piece)
		if pen == Pen.BRICK or piece.end - piece.start < 0.05:
			continue
		var shape := ConvexPolygonShape3D.new()
		shape.points = piece.points
		piece.shape = CollisionShape3D.new()
		piece.shape.shape = shape
		piece.shape.disabled = true
		_waiting.append(piece)
		var steep: bool = absf((piece.to - piece.from).normalized().y) > STEEP
		_body(steep).add_child(piece.shape)


func _body(steep: bool) -> StaticBody3D:
	var body: StaticBody3D = _wall if steep else _floor
	if body:
		return body
	body = StaticBody3D.new()
	body.collision_layer = WALLS_AND_FLOORS | (WALL_JUMPABLE if steep else 0)
	body.collision_mask = 0
	body.set_meta(&"doodle", self)
	if pen == Pen.RUBBER:
		body.physics_material_override = PhysicsMaterial.new()
		body.physics_material_override.bounce = 0.6
	add_child(body)
	if steep:
		_wall = body
	else:
		_floor = body
	return body


## Pieces turn solid here, but never around the player. [param inside] are points in the player's body.
func update_solid(inside: PackedVector3Array, radius: float) -> void:
	for i: int in range(_waiting.size() - 1, -1, -1):
		if not _is_in(_waiting[i], inside, radius):
			_waiting[i].shape.disabled = false
			_waiting.remove_at(i)
	if not is_finished and pen != Pen.BRICK:
		_update_tail(inside, radius)


## The end that still follows the pen, two or three pieces of it.
func _update_tail(inside: PackedVector3Array, radius: float) -> void:
	var first: int = _pieces.size()
	var count: int = _joints.size() - 1 - first
	while _tail.size() < count:
		_tail.append(CollisionShape3D.new())
		_tail[-1].disabled = true
		_body(false).add_child(_tail[-1])
	for i: int in _tail.size():
		if i >= count or _joints[first + i].distance_to(_joints[first + i + 1]) < 0.2:
			_tail[i].disabled = true
			continue
		var piece := Piece.new()
		piece.from = _joints[first + i]
		piece.to = _joints[first + i + 1]
		piece.points = _corners(first + i)
		piece.points.append_array(_corners(first + i + 1))
		if _tail_changed:
			var shape := ConvexPolygonShape3D.new()
			shape.points = piece.points
			_tail[i].shape = shape
		_tail[i].disabled = _tail[i].shape == null or _is_in(piece, inside, radius)
	_tail_changed = false


func _is_in(piece: Piece, inside: PackedVector3Array, radius: float) -> bool:
	for point: Vector3 in inside:
		var here: Vector3 = point - global_position
		var close: Vector3 = Geometry3D.get_closest_point_to_segment(here, piece.from, piece.to)
		var off: Vector3 = here - close
		var across: Vector3 = side
		var middle: float = 0.0
		if side.is_zero_approx():
			across = (piece.points[0] - piece.points[1]).normalized()
			middle = THICKNESS * 0.5
		var sideways: float = maxf(absf(off.dot(across)) - width * 0.5, 0.0)
		var rest: Vector3 = off - across * off.dot(across)
		if middle > 0.0:
			rest += (piece.points[0] - piece.points[3]).normalized() * middle
		if Vector2(sideways, maxf(rest.length() - THICKNESS * 0.5, 0.0)).length() < radius:
			return true
	return false


## Which way the line was drawn, at the place closest to [param point].
func direction_at(point: Vector3) -> Vector3:
	var here: Vector3 = point - global_position
	var best: float = INF
	var direction: Vector3 = Vector3.ZERO
	for piece: Piece in _pieces:
		var gap: float = here.distance_squared_to(Geometry3D.get_closest_point_to_segment(here, piece.from, piece.to))
		if gap < best and piece.end - piece.start > 0.05:
			best = gap
			direction = piece.to - piece.from
	return direction.normalized()


func _become_brick() -> void:
	var middle: Vector3 = Vector3.ZERO
	var total: float = 0.0
	for piece: Piece in _pieces:
		middle += (piece.from + piece.to) * 0.5 * (piece.end - piece.start)
		total += piece.end - piece.start
	if total < 0.1:
		return
	middle /= total
	brick = RigidBody3D.new()
	brick.position = middle
	brick.mass = clampf(total * width * 2.0, 4.0, 90.0)
	brick.gravity_scale = 1.6
	brick.continuous_cd = true
	brick.collision_layer = RIGID_BODIES
	brick.collision_mask = 7
	brick.physics_material_override = PhysicsMaterial.new()
	brick.physics_material_override.friction = 0.8
	brick.set_meta(&"doodle", self)
	for piece: Piece in _pieces:
		if piece.end - piece.start < 0.05:
			continue
		var shape := ConvexPolygonShape3D.new()
		var points: PackedVector3Array = piece.points.duplicate()
		for i: int in points.size():
			points[i] -= middle
		shape.points = points
		piece.shape = CollisionShape3D.new()
		piece.shape.shape = shape
		brick.add_child(piece.shape)
	add_child(brick)
	for part: MeshInstance3D in _parts:
		remove_child(part)
		part.position = -middle
		brick.add_child(part)
	_material.set_shader_parameter(&"ghost", 0.0)

#endregion


#region Picture

func _draw_from(joint: int) -> void:
	var pieces: int = _joints.size() - 1
	for part: int in range(maxi(joint, 0) / PART, (pieces - 1) / PART + 1):
		_draw_part(part, part * PART, mini((part + 1) * PART, pieces))
	while _parts.size() > (pieces - 1) / PART + 1:
		_parts.pop_back().queue_free()


func _draw_part(part: int, from: int, to: int) -> void:
	while _parts.size() <= part:
		var fresh := MeshInstance3D.new()
		fresh.mesh = ArrayMesh.new()
		fresh.material_override = _material
		fresh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(fresh)
		_parts.append(fresh)
	var spots := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var kinds := PackedVector2Array()
	var order := PackedInt32Array()
	var half: float = width * 0.5
	var a: PackedVector3Array = _corners(from)
	if from == 0:
		_add_quad(spots, normals, uvs, kinds, order, [a[0], a[1], a[2], a[3]], [Vector2(0, 1), Vector2(0, -1), Vector2(0, -1), Vector2(0, 1)], Vector2(0, half))
	for i: int in range(from, to):
		var b: PackedVector3Array = _corners(i + 1)
		var u: float = _at[i]
		var v: float = _at[i + 1]
		for face: int in 4:
			var next: int = (face + 1) % 4
			var wide: bool = face % 2 == 0
			var s: float = 1.0 if face == 0 or face == 3 else -1.0
			var t: float = 1.0 if next == 0 or next == 3 else -1.0
			_add_quad(spots, normals, uvs, kinds, order, [a[face], a[next], b[next], b[face]], 
				[Vector2(u, s), Vector2(u, t), Vector2(v, t), Vector2(v, s)], Vector2(1.0 if wide else 0.0, half))
		a = b
	if to == _joints.size() - 1:
		var e: float = _at[to]
		_add_quad(spots, normals, uvs, kinds, order, [a[3], a[2], a[1], a[0]], [Vector2(e, 1), Vector2(e, -1), Vector2(e, -1), Vector2(e, 1)], Vector2(0, half))
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = spots
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_TEX_UV2] = kinds
	arrays[Mesh.ARRAY_INDEX] = order
	var mesh: ArrayMesh = _parts[part].mesh
	mesh.clear_surfaces()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)


func _add_quad(spots: PackedVector3Array, normals: PackedVector3Array, uvs: PackedVector2Array, kinds: PackedVector2Array, 
		order: PackedInt32Array, corners: Array[Vector3], uv: Array[Vector2], kind: Vector2) -> void:
	var first: int = spots.size()
	var normal: Vector3 = (corners[2] - corners[0]).cross(corners[1] - corners[3]).normalized()
	for i: int in 4:
		spots.append(corners[i])
		normals.append(normal)
		uvs.append(uv[i])
		kinds.append(kind)
	order.append_array([first, first + 1, first + 2, first, first + 2, first + 3])


## Shows that something bounced.
func flash() -> void:
	_pulse = 1.0

#endregion


## Rubs it out, starting where it was started.
func dry() -> void:
	is_drying = true
	finish()


func _process(delta: float) -> void:
	if not _material:
		return
	if _pulse > 0.0:
		_pulse = maxf(_pulse - delta * 3.0, 0.0)
		_material.set_shader_parameter(&"pulse", _pulse)
	if not is_finished:
		return
	if is_instance_valid(brick) and brick.position.y < -150.0:
		queue_free()
		return
	if is_drying:
		_rub_out(delta)
		return
	if lifetime <= 0.0:
		return
	age += delta
	if age > lifetime - TIRED_SECONDS:
		_material.set_shader_parameter(&"tired", clampf((age - lifetime + TIRED_SECONDS) / TIRED_SECONDS, 0.0, 1.0))
	if age >= lifetime:
		dry()


func _rub_out(delta: float) -> void:
	_erased += (length + 1.0) / RUB_OUT_SECONDS * delta
	_material.set_shader_parameter(&"erased", _erased)
	for piece: Piece in _pieces:
		if piece.end > _erased:
			break
		_waiting.erase(piece)
		if is_instance_valid(piece.shape) and not piece.shape.disabled:
			piece.shape.disabled = true
	if _erased > length + 0.5:
		queue_free()
