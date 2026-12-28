extends Node3D
## What a fake player looks like: Anon's own model and animations, in its own color. On top of the
## animations it can move single limbs, which is where the waving, dancing and panicking comes from.
## Has nothing to do with the real player, and never changes anything that is shared with it.

enum Emote{NONE, WAVE, CHEER, PANIC, DANCE, TPOSE, SIT, ZOMBIE, SHOVE}

const RIG: PackedScene = preload("res://actors/player/art/anon_rig_imported.scn")
const SKIN: ShaderMaterial = preload("res://actors/player/art/anon_matcap_material.tres")
## The game's own shader for things like this. Unlike the player's, it can fade with a dither pattern.
const SHADER: Shader = preload("res://shaders/spatial/matcap.gdshader")
const SAME_AS_SKIN: Array[StringName] = [&"texture_matcap", &"matcap_brightness", &"edge_fix", &"use_smoothed_normals"]
const BACK: float = 0.114
const HEAD_HEIGHT: float = 1.813
const DANCES: int = 3

var skeleton: Skeleton3D
var emote: Emote = Emote.NONE
## Which dance, and where in the beat.
var dance: int = 0
var beat: float = 0.0

var _rig: Node3D
var _player: AnimationPlayer
var _body: MeshInstance3D
var _head: MeshInstance3D
var _ball: MeshInstance3D
var _skin: ShaderMaterial
var _head_skin: ShaderMaterial
var _playing: StringName = &""
var _bones: Dictionary[StringName, int] = {}
var _weight: float = 0.0
var _shown_emote: Emote = Emote.NONE
var _clock: float = 0.0
var _body_color: Color = Color.WHITE
var _head_color: Color = Color.WHITE


func _init() -> void:
	_rig = RIG.instantiate() as Node3D
	# The same as in the player: the model looks the other way, and stands a little behind the middle.
	_rig.transform = Transform3D(Basis(Vector3.UP, PI), Vector3(0.0, 0.0, BACK))
	add_child(_rig)
	skeleton = _rig.get_node(^"Anon/Skeleton3D") as Skeleton3D
	_body = _rig.get_node(^"Anon/Skeleton3D/Body") as MeshInstance3D
	_head = _rig.get_node(^"Anon/Skeleton3D/Head_2/Head") as MeshInstance3D
	_player = _rig.get_node(^"AnimationPlayer") as AnimationPlayer
	_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	for bone: StringName in [&"TorsoLower", &"TorsoUpper", &"Neck", &"Bicep.L", &"Bicep.R", &"Forearm.L", &"Forearm.R", 
			&"Thigh.L", &"Thigh.R", &"Calf.L", &"Calf.R"]:
		_bones[bone] = skeleton.find_bone(bone)
	# The inverse kinematics are baked into the animations.
	for i: int in range(15, skeleton.get_bone_count()):
		skeleton.set_bone_enabled(i, false)
	_skin = _make_skin()
	_head_skin = _make_skin()
	_body.set_surface_override_material(0, _skin)
	_head.set_surface_override_material(0, _head_skin)
	_ball = MeshInstance3D.new()
	_ball.mesh = _head.mesh
	_ball.set_surface_override_material(0, _head_skin)
	_ball.visible = false
	add_child(_ball)
	for mesh: MeshInstance3D in [_body, _head, _ball]:
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	play(&"idle")
	_player.advance(randf() * 2.0)


func _make_skin() -> ShaderMaterial:
	var skin: = ShaderMaterial.new()
	skin.shader = SHADER
	for key: StringName in SAME_AS_SKIN:
		skin.set_shader_parameter(key, SKIN.get_shader_parameter(key))
	skin.set_shader_parameter(&"albedo", Color.WHITE)
	return skin


## White is the grey of the player.
func paint(body: Color, head: Color) -> void:
	_body_color = body
	_head_color = head
	fade(1.0)


## From 0 (not there) to 1, in the dither pattern of the game.
func fade(amount: float) -> void:
	_skin.set_shader_parameter(&"albedo", Color(_body_color, amount))
	_head_skin.set_shader_parameter(&"albedo", Color(_head_color, amount))


func play(animation: StringName, blend: float = 0.15, speed: float = 1.0) -> void:
	_player.speed_scale = speed
	if animation == _playing:
		return
	_playing = animation
	_player.play(animation, blend)


## The pose that the joints of the ragdoll are made for.
func reset_pose() -> void:
	_playing = &""
	_player.play(&"RESET", 0.0)
	_player.advance(0.0)
	_weight = 0.0
	_rig.position.y = 0.0
	_rig.rotation.y = PI


## Just stands there, in a pose that doesn't move until the next tick().
func stand_still() -> void:
	reset_pose()
	emote = Emote.NONE
	play(&"idle", 0.0)
	_player.advance(0.0)


func set_ball(on: bool) -> void:
	_ball.visible = on
	_rig.visible = not on


## Rolls the ball around [param axis]. Its middle is at [param middle] in the space of this node.
func roll(axis: Vector3, angle: float, middle: Vector3) -> void:
	var turned: Basis = _ball.basis
	if not axis.is_zero_approx():
		turned = (Basis(axis.normalized(), angle) * turned).orthonormalized()
	_ball.transform = Transform3D(turned, middle - turned * (Vector3.UP * HEAD_HEIGHT))


func tick(delta: float) -> void:
	_clock += delta
	if _ball.visible:
		return
	_player.advance(delta)
	if emote != Emote.NONE:
		_shown_emote = emote
	_weight = move_toward(_weight, 0.0 if emote == Emote.NONE else 1.0, delta * 6.0)
	if _weight > 0.0:
		_act()
	else:
		_rig.position.y = 0.0
		_rig.rotation.y = PI


## Directions are as seen from the model: x to its left, y up, z ahead.
func _act() -> void:
	var t: float = _clock
	var sink: float = 0.0
	var spin: float = 0.0
	match _shown_emote:
		Emote.WAVE:
			_aim(&"Bicep.R", Vector3(-1.0, 0.7, 0.1))
			_aim(&"Forearm.R", Vector3(sin(t * 13.0) * 0.6, 1.0, 0.15))
		Emote.CHEER:
			_aim(&"Bicep.L", Vector3(0.6, 1.0, 0.1))
			_aim(&"Bicep.R", Vector3(-0.6, 1.0, 0.1))
			_aim(&"Forearm.L", Vector3(0.2 + sin(t * 15.0) * 0.25, 1.0, 0.0))
			_aim(&"Forearm.R", Vector3(-0.2 - sin(t * 15.0) * 0.25, 1.0, 0.0))
		Emote.PANIC:
			_aim(&"Bicep.L", Vector3(0.7, 1.0 + sin(t * 21.0) * 0.4, sin(t * 17.0) * 0.5))
			_aim(&"Bicep.R", Vector3(-0.7, 1.0 + cos(t * 19.0) * 0.4, cos(t * 18.0) * 0.5))
			_aim(&"Forearm.L", Vector3(sin(t * 23.0) * 0.9, 1.0, cos(t * 20.0) * 0.6))
			_aim(&"Forearm.R", Vector3(cos(t * 22.0) * 0.9, 1.0, sin(t * 21.0) * 0.6))
		Emote.TPOSE:
			_aim(&"Bicep.L", Vector3.RIGHT)
			_aim(&"Forearm.L", Vector3.RIGHT)
			_aim(&"Bicep.R", Vector3.LEFT)
			_aim(&"Forearm.R", Vector3.LEFT)
			_aim(&"Thigh.L", Vector3.DOWN)
			_aim(&"Thigh.R", Vector3.DOWN)
			_aim(&"Calf.L", Vector3.DOWN)
			_aim(&"Calf.R", Vector3.DOWN)
		Emote.SIT:
			sink = 0.8
			for side: float in [1.0, -1.0]:
				var tail: String = ".L" if side > 0.0 else ".R"
				_aim(StringName("Thigh" + tail), Vector3(0.18 * side, 0.05, 1.0))
				_aim(StringName("Calf" + tail), Vector3(0.1 * side, -0.12, 1.0))
				_aim(StringName("Bicep" + tail), Vector3(0.35 * side, -1.0, -0.45))
				_aim(StringName("Forearm" + tail), Vector3(0.15 * side, -1.0, -0.2))
			_aim(&"Neck", Vector3(0.0, 1.0, 0.55 + sin(t * 1.6) * 0.12))
		Emote.ZOMBIE:
			_aim(&"Bicep.L", Vector3(0.1, sin(t * 5.0) * 0.12, 1.0))
			_aim(&"Bicep.R", Vector3(-0.1, cos(t * 5.0) * 0.12, 1.0))
			_aim(&"Forearm.L", Vector3(0.0, 0.1, 1.0))
			_aim(&"Forearm.R", Vector3(0.0, 0.1, 1.0))
		Emote.SHOVE:
			_aim(&"Bicep.L", Vector3(0.25, 0.1, 1.0))
			_aim(&"Bicep.R", Vector3(-0.25, 0.1, 1.0))
			_aim(&"Forearm.L", Vector3(-0.1, 0.0, 1.0))
			_aim(&"Forearm.R", Vector3(0.1, 0.0, 1.0))
		Emote.DANCE:
			var swing: float = sin(beat * PI)
			var bob: float = absf(cos(beat * PI))
			sink = bob * 0.12
			match dance % DANCES:
				0:
					# One arm after the other, with the hips going along.
					_aim(&"TorsoUpper", Vector3(swing * 0.35, 1.0, 0.0))
					_aim(&"Bicep.L", Vector3(1.0, 0.2 + swing * 1.2, 0.2))
					_aim(&"Forearm.L", Vector3(0.1, 1.0, 0.3))
					_aim(&"Bicep.R", Vector3(-1.0, 0.2 - swing * 1.2, 0.2))
					_aim(&"Forearm.R", Vector3(-0.1, 1.0, 0.3))
					spin = swing * 0.35
				1:
					# The arms to one side, the hips to the other.
					_aim(&"TorsoUpper", Vector3(-swing * 0.3, 1.0, 0.1))
					_aim(&"Bicep.L", Vector3(swing + 0.25, -0.7, 0.6))
					_aim(&"Forearm.L", Vector3(swing * 1.2, -0.5, 0.5))
					_aim(&"Bicep.R", Vector3(swing - 0.25, -0.7, 0.6))
					_aim(&"Forearm.R", Vector3(swing * 1.2, -0.5, 0.5))
					spin = -swing * 0.5
				2:
					# Hands up, and around and around.
					_aim(&"Bicep.L", Vector3(0.5, 1.0, 0.0))
					_aim(&"Bicep.R", Vector3(-0.5, 1.0, 0.0))
					_aim(&"Forearm.L", Vector3(swing * 0.5, 1.0, 0.0))
					_aim(&"Forearm.R", Vector3(swing * 0.5, 1.0, 0.0))
					spin = beat * PI * 0.5
			for side: float in [1.0, -1.0]:
				var tail: String = ".L" if side > 0.0 else ".R"
				_aim(StringName("Thigh" + tail), Vector3(0.25 * side, -1.0, 0.15 + bob * 0.45))
				_aim(StringName("Calf" + tail), Vector3(0.05 * side, -1.0, -0.1 - bob * 0.45))
	_rig.position.y = -sink * _weight
	_rig.rotation.y = PI + fposmod(spin + PI, TAU) * _weight - PI * _weight


## Turns a bone so that it points that way.
func _aim(bone: StringName, way: Vector3) -> void:
	var at: int = _bones.get(bone, -1)
	if at < 0:
		return
	var now: Basis = skeleton.get_bone_global_pose(at).basis
	var from: Vector3 = now.y.normalized()
	var to: Vector3 = way.normalized()
	if from.dot(to) < -0.995:
		to = (to + Vector3(0.1, 0.0, 0.1)).normalized()
	var turn: = Quaternion.IDENTITY.slerp(Quaternion(from, to), _weight)
	var parent: Basis = skeleton.get_bone_global_pose(skeleton.get_bone_parent(at)).basis
	skeleton.set_bone_pose_rotation(at, (parent.inverse() * Basis(turn) * now).get_rotation_quaternion())


func get_head() -> Vector3:
	if _ball.visible:
		return _ball.global_transform * (Vector3.UP * HEAD_HEIGHT)
	return _head.global_transform * (Vector3.UP * HEAD_HEIGHT)
