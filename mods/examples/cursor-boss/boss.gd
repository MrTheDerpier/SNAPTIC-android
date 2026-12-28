extends Node3D
## The giant cursor. It has one act at a time, and picks the next one while hovering in front of Anon.
## Waves and falling files live on by themselves, so that attacks can overlap.

signal changed
signal said(text: String, seconds: float)
signal bopped(at: Vector3)
signal hurt_player
signal beaten
signal won
signal lost
signal left

const Art = preload("art.gd")

enum Act { ENTER, HOVER, AIM, SLAM, RECOVER, SELECT, WINDUP, LUNGE, CARRY, PASTE, BUSY, HURT, DYING, LAUGH, LEAVING }
enum Attack { CLICK, DOUBLE, SELECT, GRAB, PASTE }

## States of the player in which the fight has to wait.
const WAIT_STATES: Array[StringName] = [&"Cooked", &"Respawning", &"Locked", &"Noclip", &"Dialogue", &"MarbleTubing"]
const PIXEL: float = 0.27
const LENGTH: float = 4.6
const FLOOR_MASK: int = 1
const LOOK_DOWN: float = 45.0
const CLICK_RADIUS: float = 2.3
const WAVE_SPEED: float = 12.5
## Feet higher than this above the floor are over the wave.
const WAVE_HEIGHT: float = 0.8
const LUNGE_SPEED: float = 34.0
const LUNGE_REACH: float = 25.0
const GRAB_RADIUS: float = 2.0
const MASH: int = 4
const CARRY_SECONDS: float = 1.7
const FILE_RADIUS: float = 1.5
const SAFE_SECONDS: float = 1.6
const WARP_DISTANCE: float = 70.0
const FLASH_SECONDS: float = 0.16

var act: Act = Act.ENTER
var health: int = 5
var max_health: int = 5
## How much of the last block of health is gone, from 0 to 1.
var damage: float = 0.0
## Less than zero is endless.
var lives: int = 5
var hits: int = 0
var pace: float = 1.0
## How far the waves go.
var wave_reach: float = 13.0
var seconds: float = 0.0
## Plays a sound: name, place, pitch.
var play: Callable

var _t: float = 0.0
var _time: float = 0.0
var _safe: float = 0.0
var _hover_for: float = 1.6
var _last: Attack = Attack.PASTE
var _until_busy: int = 2
var _sticks: bool = false
var _clicks: int = 0
var _at: Vector3
var _floor: Vector3
var _normal: Vector3 = Vector3.UP
var _has_floor: bool = false
var _direction: Vector3 = Vector3.FORWARD
var _lunge_start: Vector3
var _presses: int = 0
var _pasted: int = 0
var _to_paste: int = 0
var _box_from: Vector3
var _box_basis: Basis
var _box_goal: Vector2
var _box_size: Vector2
var _is_cut: bool = false
var _launch: Vector3
var _launch_ticks: int = 0
var _spin: float = 0.0
var _flash_left: float = 0.0
## How far it is pushed out of its place by a hit. Only for the looks.
var _flinch: Vector3
var _exclude: Array[RID] = []

var _body: Node3D
var _arrow: MeshInstance3D
var _open_hand: MeshInstance3D
var _closed_hand: MeshInstance3D
var _paint: StandardMaterial3D
var _flash_paint: StandardMaterial3D
var _hourglass: MeshInstance3D
var _bop: Label3D
var _target: MeshInstance3D
var _lane: MeshInstance3D
var _box: MeshInstance3D
var _pixels: CPUParticles3D
var _waves: Array[Wave] = []
var _files: Array[File] = []


class Wave:
	var node: MeshInstance3D
	var center: Vector3
	var normal: Vector3
	var radius: float = -1.0
	var has_hit: bool = false


class File:
	var node: MeshInstance3D
	var marker: MeshInstance3D
	var from: Vector3
	var to: Vector3
	var t: float = -1.0
	var fall: float = 1.0
	var has_landed: bool = false


func setup(player: Player, wave_shader: Shader, marker_shader: Shader, box_shader: Shader) -> void:
	top_level = true
	_exclude = player.get_own_body_rids()
	_body = Node3D.new()
	add_child(_body)
	_paint = Art.material()
	_arrow = _add_model(Art.model(Art.ARROW, PIXEL, PIXEL * 2.6, Vector2.ZERO, deg_to_rad(157.5)), _body, _paint)
	_open_hand = _add_model(Art.model(Art.OPEN_HAND, PIXEL, PIXEL * 2.6, Vector2(8.0, 9.0)), _body, _paint)
	_closed_hand = _add_model(Art.model(Art.CLOSED_HAND, PIXEL, PIXEL * 2.6, Vector2(8.0, 5.0)), _body, _paint)
	# Behind Anon, seen from the camera, or nobody would see who got grabbed.
	_closed_hand.position.z = -0.7
	_hourglass = _add_model(Art.model(Art.HOURGLASS, 0.13, 0.36, Vector2(6.5, 7.5)), self, Art.material())
	_hourglass.top_level = true
	_hourglass.hide()
	_wear(_arrow)
	_flash_paint = StandardMaterial3D.new()
	_flash_paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_flash_paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_flash_paint.cull_mode = BaseMaterial3D.CULL_DISABLED

	_bop = Label3D.new()
	_bop.text = "BOP IT!"
	_bop.font = load("res://ui/_shared/fonts/arimo/static/Arimo-Bold.ttf") as Font
	_bop.font_size = 96
	_bop.outline_size = 28
	_bop.pixel_size = 0.012
	_bop.modulate = Color(1.0, 0.85, 0.25)
	_bop.outline_modulate = Color(0.07, 0.07, 0.6)
	_bop.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_bop.no_depth_test = true
	_bop.top_level = true
	_bop.hide()
	add_child(_bop)

	_target = _add_marker(marker_shader, 0, Vector2.ONE * CLICK_RADIUS * 2.0)
	_lane = _add_marker(marker_shader, 1, Vector2(3.0, LUNGE_REACH))

	_box = MeshInstance3D.new()
	_box.mesh = BoxMesh.new()
	_box.material_override = _shader_material(box_shader)
	_add_effect(_box)

	for i: int in 3:
		var wave: = Wave.new()
		wave.node = MeshInstance3D.new()
		var tube: = CylinderMesh.new()
		tube.top_radius = 1.0
		tube.bottom_radius = 1.0
		tube.height = 1.0
		tube.radial_segments = 48
		tube.rings = 1
		tube.cap_top = false
		tube.cap_bottom = false
		wave.node.mesh = tube
		wave.node.material_override = _shader_material(wave_shader)
		_add_effect(wave.node)
		_waves.append(wave)

	var folder: ArrayMesh = Art.model(Art.FOLDER, 0.16, 0.42, Vector2(6.5, 10.0))
	var page: ArrayMesh = Art.model(Art.PAGE, 0.16, 0.3, Vector2(4.5, 11.0))
	for i: int in 8:
		var file: = File.new()
		file.node = _add_model(page if i % 3 == 1 else folder, self, Art.material())
		file.node.top_level = true
		file.node.hide()
		file.marker = _add_marker(marker_shader, 0, Vector2.ONE * FILE_RADIUS * 2.0)
		_files.append(file)

	_pixels = CPUParticles3D.new()
	_pixels.emitting = false
	_pixels.one_shot = true
	_pixels.explosiveness = 0.95
	_pixels.amount = 48
	_pixels.lifetime = 1.3
	_pixels.local_coords = false
	_pixels.direction = Vector3.UP
	_pixels.spread = 100.0
	_pixels.initial_velocity_min = 6.0
	_pixels.initial_velocity_max = 15.0
	_pixels.gravity = Vector3.DOWN * 24.0
	_pixels.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	_pixels.emission_sphere_radius = 1.2
	var cube: = BoxMesh.new()
	cube.size = Vector3.ONE * 0.24
	cube.material = Art.material()
	_pixels.mesh = cube
	var colors: = Gradient.new()
	colors.interpolation_mode = Gradient.GRADIENT_INTERPOLATE_CONSTANT
	colors.offsets = PackedFloat32Array([0.0, 0.6])
	colors.colors = PackedColorArray([Art.COLORS["o"], Art.COLORS["#"]])
	_pixels.color_initial_ramp = colors
	_pixels.top_level = true
	add_child(_pixels)

	_look_for_floor(player)
	_floor = _floor if _has_floor else player.get_current_body().global_position
	global_position = _hover_place(player) + Vector3.UP * 28.0
	_say("mouse_cursor.exe wants to play", 2.2)
	play.call(&"alert", global_position, 1.0)


#region Every tick

func _physics_process(delta: float) -> void:
	_time += delta
	_t += delta
	var player: Player = Global.get_player()
	if not is_instance_valid(player) or not player.is_node_ready() or not player.get_current_body():
		return
	_update_launch(player)
	_look_for_floor(player)
	if act != Act.DYING and act != Act.LAUGH and act != Act.LEAVING:
		if not _can_fight(player):
			if act != Act.HOVER:
				_cancel(player)
			_t = 0.0
			_hover_for = 1.2
			_safe = SAFE_SECONDS
		elif act != Act.ENTER:
			seconds += delta
	_safe = maxf(_safe - delta, 0.0)
	_update_waves(player, delta)
	_update_files(player, delta)
	match act:
		Act.ENTER:
			_enter(player, delta)
		Act.HOVER:
			_hover(player, delta)
		Act.AIM:
			_aim(player, delta)
		Act.SLAM:
			_slam(player)
		Act.RECOVER:
			if _t > 0.5 / pace:
				_start(Act.HOVER)
		Act.SELECT:
			_select(player, delta)
		Act.WINDUP:
			_wind_up(player, delta)
		Act.LUNGE:
			_lunge(player, delta)
		Act.CARRY:
			_carry(player, delta)
		Act.PASTE:
			_paste(player, delta)
		Act.BUSY:
			_be_busy(player)
		Act.HURT:
			_be_hurt(player, delta)
		Act.DYING:
			_die(player, delta)
		Act.LAUGH:
			_laugh(player, delta)
		Act.LEAVING:
			_leave(delta)
	_show_hit(delta)


func _input(event: InputEvent) -> void:
	if act == Act.CARRY and event.is_action_pressed(&"jump") and not event.is_echo():
		_presses += 1
		_shake(0.15)
		play.call(&"tick", global_position, 1.0 + 0.15 * _presses)


func _start(next: Act) -> void:
	act = next
	_t = 0.0


func _can_fight(player: Player) -> bool:
	var state: State = player.movement_state_machine.current_state
	if not state or state.name in WAIT_STATES or not player.visible:
		return false
	return not (is_instance_valid(CutscenePlayer.instance) and CutscenePlayer.instance.is_covering_screen())


## Stops whatever it was doing, for example because Anon fell out of the level.
func _cancel(player: Player) -> void:
	if act == Act.CARRY:
		player.ragdoll(0.1, false)
	_stop_being_busy()
	_clear_attacks()
	_sticks = false
	_clicks = 0
	_wear(_arrow)
	_start(Act.HOVER)


func _clear_attacks() -> void:
	_target.hide()
	_lane.hide()
	_box.hide()
	for wave: Wave in _waves:
		wave.radius = -1.0
		wave.node.hide()
	for file: File in _files:
		file.t = -1.0
		file.node.hide()
		file.marker.hide()


## Sent away by the player.
func send_away() -> void:
	if act == Act.LEAVING or act == Act.DYING:
		return
	var player: Player = Global.get_player()
	if is_instance_valid(player) and player.is_node_ready():
		_cancel(player)
	_say("", 0.1)
	_start(Act.LEAVING)


func is_fighting() -> bool:
	return act != Act.DYING and act != Act.LAUGH and act != Act.LEAVING


func _phase() -> int:
	var left_over: float = float(health) / float(maxi(max_health, 1))
	return 0 if left_over > 0.67 else 1 if left_over > 0.34 else 2

#endregion


#region Acts

func _enter(player: Player, delta: float) -> void:
	var goal: Vector3 = _hover_place(player)
	_move(goal, 4.5, delta)
	_point_like_a_cursor(delta)
	if _t > 1.5:
		_hover_for = 0.7
		_start(Act.HOVER)


func _hover(player: Player, delta: float) -> void:
	_wear(_arrow)
	_move(_hover_place(player), 5.0, delta)
	_point_like_a_cursor(delta)
	if _t > _hover_for:
		_hover_for = randf_range(0.75, 1.25) / pace
		_begin(_choose())


func _choose() -> Attack:
	if not _has_floor and _floor.distance_to(global_position) > 30.0:
		return Attack.GRAB
	# Getting stuck is the player's chance, so it always comes after a few attacks.
	if _until_busy <= 0:
		return Attack.CLICK
	var pool: Array[Attack] = [Attack.CLICK, Attack.SELECT]
	if _phase() >= 1:
		pool = [Attack.DOUBLE, Attack.SELECT, Attack.GRAB, Attack.GRAB]
	if _phase() >= 2:
		pool = [Attack.DOUBLE, Attack.SELECT, Attack.GRAB, Attack.PASTE, Attack.PASTE]
	var others: Array[Attack] = pool.filter(func(attack: Attack) -> bool: return attack != _last)
	return others.pick_random()


func _begin(attack: Attack) -> void:
	_last = attack
	_sticks = false
	_wear(_arrow)
	match attack:
		Attack.CLICK, Attack.DOUBLE:
			_sticks = _until_busy <= 0
			_until_busy = _until_busy - 1 if not _sticks else 2
			_clicks = 2 if attack == Attack.DOUBLE else 1
			_say("Double click! Jump both waves" if _clicks == 2 else "Click! Run, then jump the wave", 1.6)
			_start(Act.AIM)
		Attack.SELECT:
			_until_busy -= 1
			_is_cut = false
			_box.hide()
			_say("Get out of the selection!", 1.6)
			var yaw: float = _camera_basis().get_euler().y
			_box_basis = Basis(Vector3.UP, yaw)
			_box_size = Vector2(5.0, 4.3) * (1.25 if _phase() > 0 else 1.0)
			_box_from = _floor - _box_basis * Vector3(_box_size.x, 0.0, _box_size.y)
			_start(Act.SELECT)
			play.call(&"press", _box_from, 1.0)
		Attack.GRAB:
			_until_busy -= 1
			_say("Drag and drop! Step aside", 1.5)
			var player: Player = Global.get_player()
			_direction = -_find_side(player) if is_instance_valid(player) else Vector3.FORWARD
			_start(Act.WINDUP)
			play.call(&"alert", global_position, 1.5)
		Attack.PASTE:
			_until_busy -= 1
			_pasted = 0
			_to_paste = 6
			_say("Ctrl+V! Look out above", 1.8)
			_start(Act.PASTE)


func _aim(player: Player, delta: float) -> void:
	_wear(_arrow)
	var last_click: bool = _clicks <= 1 and _last == Attack.DOUBLE
	var total: float = (0.75 if last_click else 1.25) / pace
	var locked: float = 0.32 / sqrt(pace)
	if _t < total - locked:
		var ahead: Vector3 = _flat(player.velocity) * 0.2
		_at = _floor + _until_wall(player, ahead.limit_length(4.0))
	var is_locked: bool = _t >= total - locked
	_show_target(_at, _normal, _t / total, is_locked)
	var up: float = minf(6.0 + (1.0 if is_locked else 0.0), _room_above(_at + _normal, 7.0) + 1.0)
	_move(_at + _normal * up, 26.0 if is_locked else 11.0, delta)
	_point(-_normal, 14.0, delta)
	if _t > total:
		_target.hide()
		play.call(&"woosh", _at, 1.0)
		_start(Act.SLAM)


func _slam(player: Player) -> void:
	const FALL: float = 0.1
	global_position = global_position.lerp(_at, clampf(_t / FALL, 0.0, 1.0))
	if _t < FALL:
		return
	global_position = _at - _normal * 0.35
	play.call(&"click", _at, 1.0)
	_shake(0.55)
	_burst(_at, 14)
	_shove(_at, 5.0)
	_send_wave(_at, _normal)
	var away: Vector3 = _flat(_middle(player) - _at)
	var height: float = (_feet(player) - _at).dot(_normal)
	if away.length() < CLICK_RADIUS and height > -2.0 and height < 3.5:
		away = away.normalized() if away.length() > 0.1 else _direction
		_hurt(player, away * 9.0 + Vector3.UP * 13.0, true)
	if not is_fighting():
		return
	_clicks -= 1
	if _clicks > 0:
		_start(Act.AIM)
	elif _sticks:
		_say("It's stuck! Run into it", 2.4)
		play.call(&"stuck", _at, 1.0)
		_start(Act.BUSY)
	else:
		_start(Act.RECOVER)


func _select(player: Player, delta: float) -> void:
	const TALL: float = 3.6
	var total: float = 1.35 / pace
	var grown: float = smoothstep(0.0, 1.0, clampf(_t / total, 0.0, 1.0))
	var size: Vector2 = (_box_size * 2.0 * grown).max(Vector2.ONE * 0.05)
	var corner: Vector3 = _box_from + _box_basis * Vector3(size.x, 0.0, size.y)
	_move(corner + Vector3.UP * 0.4, 22.0, delta)
	_point(Vector3.DOWN, 12.0, delta)
	var paint: ShaderMaterial = _box.material_override as ShaderMaterial
	_box.show()
	_box.global_transform = Transform3D(_box_basis.scaled_local(Vector3(size.x, TALL, size.y)),
		_box_from + _box_basis * Vector3(size.x, 0.0, size.y) * 0.5 + Vector3.UP * (TALL * 0.5 + 0.03))
	paint.set_shader_parameter(&"size", Vector3(size.x, TALL, size.y))
	var after: float = _t - total
	paint.set_shader_parameter(&"flash", clampf(1.0 - after * 4.0, 0.0, 1.0) if after > 0.0 else 0.0)
	paint.set_shader_parameter(&"fade", clampf(1.6 - after * 4.0, 0.0, 1.0) if after > 0.0 else 1.0)
	if after > 0.0 and not _is_cut:
		_is_cut = true
		play.call(&"click", corner, 1.25)
		var center: Vector3 = _box.global_position
		_shove(center, _box_size.x)
		var inside: Vector3 = _box_basis.inverse() * (_middle(player) - center)
		if absf(inside.x) < size.x * 0.5 and absf(inside.z) < size.y * 0.5 and absf(inside.y) < TALL * 0.5 + 0.8:
			_say("Cut!", 1.0)
			_hurt(player, Vector3.UP * 19.0 + _flat(player.velocity) * 0.5, true)
			if not is_fighting():
				_box.hide()
				return
	if after > 0.4:
		_box.hide()
		_start(Act.RECOVER)


func _wind_up(player: Player, delta: float) -> void:
	_wear(_open_hand)
	var total: float = 1.05 / pace
	var is_locked: bool = _t > total - 0.3 / sqrt(pace)
	var middle: Vector3 = _middle(player)
	if not is_locked:
		_lunge_start = middle - _direction * 11.0
		var start: Dictionary = _ray(middle, _lunge_start)
		if start:
			_lunge_start = (start["position"] as Vector3) + _direction * 0.8
	else:
		_paint.albedo_color = Color(1.0, 0.7, 0.7)
	var back: float = 1.5 if is_locked else 0.0
	_move(_lunge_start - _direction * back, 16.0, delta)
	_point(Vector3.DOWN, 14.0, delta)
	var length: float = LUNGE_REACH
	var lane_at: Vector3 = _lunge_start + _direction * length * 0.5
	lane_at.y = _floor.y + 0.08
	_lane.global_transform = Transform3D(Basis(Vector3.UP.cross(-_direction).normalized(), Vector3.UP, -_direction), lane_at)
	_lane.show()
	var paint: ShaderMaterial = _lane.material_override as ShaderMaterial
	paint.set_shader_parameter(&"color", Color(1.0, 0.15, 0.3, 0.8) if is_locked else Color(0.1, 0.25, 1.0, 0.6))
	if _t > total:
		_lane.hide()
		play.call(&"woosh", global_position, 0.8)
		_start(Act.LUNGE)


func _lunge(player: Player, delta: float) -> void:
	var middle: Vector3 = _middle(player)
	var to_player: Vector3 = _flat(middle - global_position)
	if to_player.dot(_direction) > 3.0:
		_direction = _direction.slerp(to_player.normalized(), minf(0.9 * delta, 1.0)).normalized()
	var before: Vector3 = global_position
	global_position += _direction * LUNGE_SPEED * delta
	_point(Vector3.DOWN, 14.0, delta)
	var nearest: Vector3 = Geometry3D.get_closest_point_to_segment(middle, before, global_position)
	if _safe <= 0.0 and nearest.distance_to(middle) < GRAB_RADIUS and player.ragdoll(30.0, false):
		_paint.albedo_color = Color.WHITE
		_wear(_closed_hand)
		_presses = 0
		_at = middle
		_say("Mash JUMP to get free!", CARRY_SECONDS)
		play.call(&"press", middle, 0.8)
		_shake(0.35)
		_start(Act.CARRY)
	elif _t * LUNGE_SPEED > LUNGE_REACH:
		_paint.albedo_color = Color.WHITE
		_start(Act.RECOVER)


func _carry(player: Player, delta: float) -> void:
	var up: float = minf(6.0, maxf(_room_above(_at, 7.0) - 1.0, 0.5))
	var swing: = Vector3(cos(_t * 6.0), 0.0, sin(_t * 6.0)) * 1.6
	_move(_at + Vector3.UP * up * smoothstep(0.0, 0.8, _t) + swing * smoothstep(0.2, 0.9, _t), 14.0, delta)
	_point(Vector3(sin(_t * 9.0) * 0.4, -1.0, 0.0), 10.0, delta)
	if player.player_mode == Player.PlayerModes.RAGDOLL and player.ragdoll_torso.is_simulating_physics():
		player.velocity = ((global_position - player.ragdoll_torso.global_position) * 14.0).limit_length(38.0)
	if _presses >= MASH:
		_say("Escaped!", 1.0)
		player.ragdoll(0.05, false)
		_set_launch(player, Vector3.UP * 7.0)
		_safe = SAFE_SECONDS
		_start(Act.RECOVER)
	elif _t > CARRY_SECONDS:
		_say("Dropped!", 1.0)
		play.call(&"woosh", global_position, 1.2)
		var push: Vector3 = _safe_direction(player) * 15.0 + Vector3.UP * 5.0
		player.ragdoll(0.4, true)
		_safe = 0.0
		_hurt(player, push, false)
		if is_fighting():
			_start(Act.RECOVER)


func _paste(player: Player, delta: float) -> void:
	var interval: float = 0.42 / pace
	_move(_hover_place(player) + Vector3.UP * 1.5, 6.0, delta)
	_point(Vector3(sin(_time * 22.0) * 0.35, -1.0, 0.0), 20.0, delta)
	if _pasted < _to_paste and _t > 0.5 + interval * _pasted:
		_drop_file(player, _pasted)
		_pasted += 1
	if _t > 0.5 + interval * _to_paste + 0.8:
		_start(Act.RECOVER)


func _be_busy(player: Player) -> void:
	var total: float = 4.8 / sqrt(pace)
	global_position = _at - _normal * 0.35
	# Shivers a bit, trying to get loose.
	var struggle: float = 0.05 + 0.12 * maxf(_t / total - 0.6, 0.0)
	_body.position = Vector3(sin(_time * 41.0), 0.0, cos(_time * 37.0)) * struggle
	_paint.albedo_color = Color(0.72, 0.74, 0.85)
	var top: Vector3 = _at + _normal * (LENGTH + 1.2)
	_hourglass.show()
	_hourglass.global_position = top
	_hourglass.global_basis = _camera_basis() * Basis(Vector3.BACK, -smoothstep(0.55, 0.95, fposmod(_t, 1.2) / 1.2) * PI)
	_bop.show()
	_bop.global_position = _at + _normal * (2.7 + 0.25 * absf(sin(_time * 7.0)))
	var middle: Vector3 = _middle(player)
	var nearest: Vector3 = Geometry3D.get_closest_point_to_segment(middle, _at, _at + _normal * LENGTH)
	if _t > 0.3 and nearest.distance_to(middle) < 1.9:
		_get_bopped(player, middle)
	elif _t > total:
		_stop_being_busy()
		_say("It got loose!", 1.2)
		play.call(&"woosh", _at, 1.4)
		_until_busy = 2
		_start(Act.HOVER)


func _stop_being_busy() -> void:
	_body.position = Vector3.ZERO
	_paint.albedo_color = Color.WHITE
	_hourglass.hide()
	_bop.hide()


func _get_bopped(player: Player, middle: Vector3) -> void:
	var away: Vector3 = _flat(middle - _at)
	away = away.normalized() if away.length() > 0.1 else _camera_basis().z.slide(Vector3.UP).normalized()
	_set_launch(player, away * 8.0 + Vector3.UP * 14.0)
	_lose_health(player, middle)


## A whole block, which stops whatever it was doing.
func _lose_health(player: Player, from: Vector3) -> void:
	health -= 1
	if act == Act.BUSY:
		_until_busy = 2 if _phase() == 0 else 3
	elif _sticks:
		# It was about to get stuck, so that comes next.
		_until_busy = 0
	_stop_being_busy()
	_safe = SAFE_SECONDS
	if act == Act.CARRY:
		player.ragdoll(0.05, false)
		_set_launch(player, Vector3.UP * 7.0)
	_target.hide()
	_lane.hide()
	_box.hide()
	_sticks = false
	_clicks = 0
	_wear(_arrow)
	_burst(_middle_of_body(), 48)
	_paint.albedo_color = Color(1.0, 0.35, 0.4)
	changed.emit()
	bopped.emit(from)
	play.call(&"bop", global_position, 0.9 + 0.12 * float(max_health - health))
	if health <= 0:
		damage = 0.0
		_spin = 0.0
		_clear_attacks()
		_say("", 0.1)
		beaten.emit()
		_start(Act.DYING)
	else:
		_say(["Ouch!", "Bonk!", "Right in the hotspot!", "404!"].pick_random(), 1.1)
		if act != Act.HURT:
			_spin = 0.0
			_start(Act.HURT)


func _be_hurt(player: Player, delta: float) -> void:
	_move(_hover_place(player) + Vector3.UP * 2.0, 5.0, delta)
	_spin += delta * 22.0 * (1.0 - _t / 1.1)
	_point(Vector3(sin(_spin), cos(_spin), 0.0), 30.0, delta)
	_paint.albedo_color = Color(1.0, 0.35, 0.4).lerp(Color.WHITE, clampf(_t / 0.8, 0.0, 1.0))
	if _t > 1.1:
		_paint.albedo_color = Color.WHITE
		_start(Act.HOVER)


func _die(player: Player, delta: float) -> void:
	const TOTAL: float = 2.3
	_move(_hover_place(player), 3.0, delta)
	_spin += delta * (6.0 + _t * 16.0)
	_point(Vector3(sin(_spin), cos(_spin), 0.0), 30.0, delta)
	_body.position = Vector3(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0), 0.0) * 0.12 * _t
	_body.scale = Vector3.ONE * clampf(1.0 - (_t - 1.2) / 1.1 * 0.8, 0.2, 1.0)
	_paint.albedo_color = Color(1.0, 0.3, 0.35) if fposmod(_t * (3.0 + _t * 3.0), 1.0) < 0.5 else Color.WHITE
	if _t > TOTAL:
		_burst(global_position, 48)
		_shake(0.8)
		_body.hide()
		won.emit()
		set_physics_process(false)
		get_tree().create_timer(2.0, false).timeout.connect(queue_free)


func _laugh(player: Player, delta: float) -> void:
	_wear(_arrow)
	_move(_hover_place(player) + Vector3.UP * absf(sin(_t * 11.0)) * 0.9, 14.0, delta)
	_point(Vector3(sin(_t * 11.0) * 0.35, -1.0, 0.0), 16.0, delta)
	if _t > 1.9:
		_start(Act.LEAVING)


func _leave(delta: float) -> void:
	_wear(_arrow)
	global_position += Vector3.UP * (4.0 + _t * 60.0) * delta
	_point(Vector3.UP, 10.0, delta)
	if _t > 1.1:
		set_physics_process(false)
		left.emit()
		queue_free()

#endregion


#region Being hit by other mods

## Whether [method hurt] does anything right now.
func can_be_hurt() -> bool:
	return is_fighting() and act != Act.ENTER


## The middle of the body, from one end to the other. It is about 1.3 thick on every side of this line.
func get_body_line() -> PackedVector3Array:
	var up: Vector3 = global_basis.y.normalized()
	if _arrow.visible:
		return [global_position + up * 0.4, global_position + up * (LENGTH - 0.4)]
	return [global_position - up * 0.9, global_position + up * 0.9]


## Takes [param amount] blocks of health, which can be a part of one. [param from] is where the hit comes from.
## Small hits only make it flinch, and losing a whole block stops its attack. While it is stuck, every hit
## takes a whole block, just like running into it. Returns whether it was hurt.
func hurt(amount: float, from: Vector3) -> bool:
	var player: Player = Global.get_player()
	if amount <= 0.0 or not can_be_hurt() or not is_instance_valid(player) or not player.is_node_ready():
		return false
	var line: PackedVector3Array = get_body_line()
	var at: Vector3 = Geometry3D.get_closest_point_to_segment(from, line[0], line[1])
	_flash_left = FLASH_SECONDS
	_flinch = from.direction_to(at) * clampf(0.3 + amount * 2.0, 0.3, 1.0)
	if act == Act.BUSY:
		_lose_health(player, from)
		return true
	damage += amount
	if damage < 0.999:
		_burst(at, 10)
		play.call(&"tick", at, 0.8 + 0.6 * damage)
		changed.emit()
		return true
	while damage >= 0.999 and health > 0:
		damage = maxf(damage - 1.0, 0.0)
		_lose_health(player, from)
	return true


func _middle_of_body() -> Vector3:
	var line: PackedVector3Array = get_body_line()
	return (line[0] + line[1]) * 0.5


func _show_hit(delta: float) -> void:
	if _flash_left <= 0.0 and _flinch.is_zero_approx():
		return
	_flash_left = maxf(_flash_left - delta, 0.0)
	_flash_paint.albedo_color = Color(1.0, 0.3, 0.12, 0.8 * _flash_left / FLASH_SECONDS)
	for look: MeshInstance3D in [_arrow, _open_hand, _closed_hand]:
		look.material_overlay = _flash_paint if _flash_left > 0.0 else null
	_flinch = _flinch.lerp(Vector3.ZERO, 1.0 - exp(-13.0 * delta))
	if _flinch.length() < 0.01:
		_flinch = Vector3.ZERO
	# These two shake it in their own way.
	if act != Act.BUSY and act != Act.DYING:
		_body.position = global_basis.inverse() * _flinch

#endregion


#region Things that go on by themselves

func _send_wave(center: Vector3, normal: Vector3) -> void:
	for wave: Wave in _waves:
		if wave.radius >= 0.0:
			continue
		wave.center = center
		wave.normal = normal
		wave.radius = 1.0
		wave.has_hit = false
		return


func _update_waves(player: Player, delta: float) -> void:
	for wave: Wave in _waves:
		if wave.radius < 0.0:
			continue
		wave.radius += WAVE_SPEED * delta
		if wave.radius > wave_reach:
			wave.radius = -1.0
			wave.node.hide()
			continue
		var upright: Basis = _upright(wave.normal)
		wave.node.global_transform = Transform3D(upright.scaled_local(Vector3(wave.radius, 0.9, wave.radius)), wave.center + wave.normal * 0.45)
		wave.node.show()
		(wave.node.material_override as ShaderMaterial).set_shader_parameter(&"fade", clampf((wave_reach - wave.radius) / 4.0, 0.0, 1.0))
		if wave.has_hit or not is_fighting():
			continue
		var from_center: Vector3 = _feet(player) - wave.center
		var height: float = from_center.dot(wave.normal)
		var distance: float = (from_center - wave.normal * height).length()
		if absf(distance - wave.radius) < 0.55 and height > -1.2 and height < WAVE_HEIGHT:
			wave.has_hit = true
			var away: Vector3 = _flat(from_center)
			away = away.normalized() if away.length() > 0.1 else Vector3.ZERO
			_hurt(player, away * 9.0 + Vector3.UP * 8.0, false)


func _drop_file(player: Player, index: int) -> void:
	for file: File in _files:
		if file.t >= 0.0:
			continue
		# Every other one lands where Anon is going to be.
		var ahead: Vector3 = _flat(player.velocity) * (0.55 if index % 2 == 0 else 0.0)
		var beside: = Vector3(randf_range(-1.0, 1.0), 0.0, randf_range(-1.0, 1.0)) * (0.4 if index % 3 == 0 else 2.0)
		file.to = _floor + _until_wall(player, ahead.limit_length(7.0) + beside)
		file.from = file.to + Vector3.UP * minf(16.0, _room_above(file.to + Vector3.UP, 16.0) + 1.0)
		file.fall = 0.9 / sqrt(pace)
		file.t = 0.0
		file.has_landed = false
		file.node.scale = Vector3.ONE
		file.marker.global_transform = Transform3D(Basis.IDENTITY, file.to + Vector3.UP * 0.07)
		file.marker.show()
		file.node.show()
		play.call(&"tick", global_position, randf_range(0.8, 1.3))
		return


func _update_files(player: Player, delta: float) -> void:
	for file: File in _files:
		if file.t < 0.0:
			continue
		file.t += delta
		var falling: float = clampf(file.t / file.fall, 0.0, 1.0)
		var turn: float = file.fall * 5.0 * (1.0 - falling)
		file.node.global_transform = Transform3D(Basis(Vector3.UP, _camera_basis().get_euler().y + turn), file.from.lerp(file.to, falling * falling))
		if not file.has_landed:
			var paint: ShaderMaterial = file.marker.material_override as ShaderMaterial
			paint.set_shader_parameter(&"progress", falling)
			if falling < 1.0:
				continue
			file.has_landed = true
			file.marker.hide()
			play.call(&"thud", file.to, randf_range(0.85, 1.2))
			_shake(0.2)
			var away: Vector3 = _flat(_middle(player) - file.to)
			var height: float = _feet(player).y - file.to.y
			if is_fighting() and away.length() < FILE_RADIUS and height > -1.5 and height < 2.0:
				_hurt(player, (away.normalized() if away.length() > 0.1 else _camera_basis().x) * 11.0 + Vector3.UP * 7.0, false)
		# Lands flat, stands up again and shrinks away.
		var since: float = file.t - file.fall
		var squash: float = 1.0 - 0.6 * exp(-since * 9.0) * cos(since * 24.0)
		var shrink: float = clampf((1.1 - since) / 0.25, 0.001, 1.0)
		file.node.scale = Vector3(shrink * (2.0 - squash), shrink * maxf(squash, 0.1), shrink * (2.0 - squash))
		if since > 1.1:
			file.t = -1.0
			file.node.hide()

#endregion


#region The player

func _hurt(player: Player, launch: Vector3, falls_over: bool) -> void:
	if _safe > 0.0 or not is_fighting():
		return
	_safe = SAFE_SECONDS
	hits += 1
	if lives > 0:
		lives -= 1
	if falls_over:
		player.ragdoll(0.35, true)
	_set_launch(player, launch)
	_shake(0.7)
	play.call(&"hurt", _middle(player), 1.0)
	hurt_player.emit()
	changed.emit()
	if lives == 0:
		_target.hide()
		_lane.hide()
		_box.hide()
		_paint.albedo_color = Color.WHITE
		_start(Act.LAUGH)
		play.call(&"laugh", global_position, 1.0)
		lost.emit()


## Changing to the ragdoll takes a moment, and the floor holds on to somebody who walks. So this is
## repeated for a few ticks.
func _set_launch(player: Player, launch: Vector3) -> void:
	_launch = launch
	_launch_ticks = 4
	player.velocity = launch


func _update_launch(player: Player) -> void:
	if _launch_ticks <= 0:
		return
	_launch_ticks -= 1
	if player.velocity_component.entity:
		player.velocity = _launch


func _middle(player: Player) -> Vector3:
	var at: Vector3 = player.get_current_body().global_position
	return at + Vector3.UP * 0.9 if player.player_mode == Player.PlayerModes.CHARACTERBODY else at


func _feet(player: Player) -> Vector3:
	var at: Vector3 = player.get_current_body().global_position
	return at if player.player_mode == Player.PlayerModes.CHARACTERBODY else at - Vector3.UP * 0.3


## Cuts [param way] short, so that nothing lands behind a wall.
func _until_wall(player: Player, way: Vector3) -> Vector3:
	var from: Vector3 = _middle(player)
	var hit: Dictionary = _ray(from, from + way)
	return way.limit_length(maxf(from.distance_to(hit["position"]) - 0.6, 0.0)) if hit else way


## Remembers the last floor, for when Anon is over an abyss.
func _look_for_floor(player: Player) -> void:
	var from: Vector3 = _middle(player)
	var hit: Dictionary = _ray(from, from + Vector3.DOWN * LOOK_DOWN)
	_has_floor = not hit.is_empty()
	if not _has_floor:
		return
	_floor = hit["position"]
	var normal: Vector3 = hit["normal"]
	_normal = normal if normal.y > 0.6 else Vector3.UP


## Somewhere with a floor to land on, starting with the way Anon came from.
func _safe_direction(player: Player) -> Vector3:
	var from: Vector3 = _middle(player)
	for i: int in 8:
		var direction: Vector3 = _direction.rotated(Vector3.UP, float((i + 1) / 2) * (1.0 if i % 2 else -1.0) * TAU / 8.0)
		var there: Vector3 = from + direction * 13.0
		if _ray(from, there).is_empty() and not _ray(there, there + Vector3.DOWN * 22.0).is_empty():
			return direction
	return Vector3.ZERO


## The direction from Anon with the most room for a run-up, preferably one the camera sees.
func _find_side(player: Player) -> Vector3:
	var view: Basis = _camera_basis()
	var ahead: Vector3 = _flat(-view.z).normalized() if _flat(-view.z).length() > 0.05 else Vector3.FORWARD
	var from: Vector3 = _middle(player)
	var best: Vector3 = ahead
	var most: float = 0.0
	for turn: float in [0.0, 0.7, -0.7, 1.5, -1.5]:
		var side: Vector3 = ahead.rotated(Vector3.UP, turn)
		var hit: Dictionary = _ray(from, from + side * 11.0)
		var room: float = from.distance_to(hit["position"]) if hit else 11.0
		if room > most + 1.0:
			most = room
			best = side
	return best

#endregion


#region Helpers

func _ray(from: Vector3, to: Vector3) -> Dictionary:
	var query: = PhysicsRayQueryParameters3D.create(from, to, FLOOR_MASK, _exclude)
	return get_world_3d().direct_space_state.intersect_ray(query)


func _room_above(from: Vector3, up_to: float) -> float:
	var hit: Dictionary = _ray(from, from + Vector3.UP * up_to)
	return from.distance_to(hit["position"]) if hit else up_to


func _camera_basis() -> Basis:
	var holder: CameraHolder = Global.get_camera_holder()
	return holder.global_basis.orthonormalized() if is_instance_valid(holder) else Basis.IDENTITY


## In front of the player as the camera sees it, but not inside of a wall or ceiling.
func _hover_place(player: Player) -> Vector3:
	var from: Vector3 = _middle(player)
	var ahead: Vector3 = _flat(-_camera_basis().z)
	ahead = ahead.normalized() if ahead.length() > 0.05 else Vector3.FORWARD
	var side: Vector3 = ahead.cross(Vector3.UP) * sin(_time * 0.9) * 2.5
	var goal: Vector3 = from + ahead * 9.0 + side + Vector3.UP * (3.0 + 0.4 * sin(_time * 2.3))
	var hit: Dictionary = _ray(from, goal)
	if hit:
		goal = from.lerp(hit["position"], 0.75)
	return goal


func _move(goal: Vector3, pull: float, delta: float) -> void:
	if global_position.distance_to(goal) > WARP_DISTANCE:
		global_position = goal
	global_position = global_position.lerp(goal, 1.0 - exp(-pull * delta))


## Turns the tip that way, with the flat side to the camera.
func _point(direction: Vector3, pull: float, delta: float) -> void:
	var up: Vector3 = -direction.normalized()
	var right: Vector3 = up.cross(_camera_basis().z)
	if right.length() < 0.1:
		right = _camera_basis().x.slide(up)
	if up.length() < 0.5 or right.length() < 0.01:
		return
	right = right.normalized()
	var goal: = Basis(right, up, right.cross(up)).orthonormalized()
	global_basis = global_basis.orthonormalized().slerp(goal, 1.0 - exp(-pull * delta)).orthonormalized()


## The way everybody knows it. Turning the tip down is the first sign of an attack.
func _point_like_a_cursor(delta: float) -> void:
	var view: Basis = _camera_basis()
	var tilt: float = deg_to_rad(22.5) + 0.12 * sin(_time * 2.0)
	_point(view.y * cos(tilt) - view.x * sin(tilt), 9.0, delta)


static func _flat(vector: Vector3) -> Vector3:
	return Vector3(vector.x, 0.0, vector.z)


static func _upright(normal: Vector3) -> Basis:
	var side: Vector3 = normal.cross(Vector3.FORWARD if absf(normal.z) < 0.9 else Vector3.RIGHT).normalized()
	return Basis(side, normal, side.cross(normal))


func _wear(look: MeshInstance3D) -> void:
	for each: MeshInstance3D in [_arrow, _open_hand, _closed_hand]:
		each.visible = each == look


func _show_target(at: Vector3, normal: Vector3, progress: float, is_locked: bool) -> void:
	_target.global_transform = Transform3D(_upright(normal), at + normal * 0.07)
	_target.show()
	var paint: ShaderMaterial = _target.material_override as ShaderMaterial
	paint.set_shader_parameter(&"progress", clampf(progress, 0.0, 1.0))
	paint.set_shader_parameter(&"color", Color(1.0, 0.12, 0.28) if is_locked else Color(0.1, 0.25, 1.0))


## Loose things nearby fly up as well.
func _shove(center: Vector3, radius: float) -> void:
	var query: = PhysicsShapeQueryParameters3D.new()
	var ball: = SphereShape3D.new()
	ball.radius = radius
	query.shape = ball
	query.transform = Transform3D(Basis.IDENTITY, center)
	query.collision_mask = 4
	query.exclude = _exclude
	for hit: Dictionary in get_world_3d().direct_space_state.intersect_shape(query, 16):
		var thing: RigidBody3D = hit["collider"] as RigidBody3D
		if thing and not thing.freeze:
			var away: Vector3 = _flat(thing.global_position - center).normalized()
			thing.apply_central_impulse((away * 5.0 + Vector3.UP * 8.0) * thing.mass)


func _burst(at: Vector3, amount: int) -> void:
	_pixels.global_position = at
	_pixels.amount = amount
	_pixels.restart()


func _shake(amount: float) -> void:
	var holder: CameraHolder = Global.get_camera_holder()
	if is_instance_valid(holder) and holder.camera:
		holder.camera.add_trauma(amount)


func _say(text: String, time: float) -> void:
	said.emit(text, time)


func _add_model(mesh: Mesh, parent: Node, paint: Material) -> MeshInstance3D:
	var node: = MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = paint
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(node)
	return node


func _add_marker(shader: Shader, kind: int, size: Vector2) -> MeshInstance3D:
	var node: = MeshInstance3D.new()
	var plane: = PlaneMesh.new()
	plane.size = size
	node.mesh = plane
	var paint: ShaderMaterial = _shader_material(shader)
	paint.set_shader_parameter(&"kind", kind)
	paint.set_shader_parameter(&"size", size)
	node.material_override = paint
	_add_effect(node)
	return node


func _add_effect(node: MeshInstance3D) -> void:
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.top_level = true
	node.hide()
	add_child(node)


func _shader_material(shader: Shader) -> ShaderMaterial:
	var paint: = ShaderMaterial.new()
	paint.shader = shader
	return paint

#endregion
