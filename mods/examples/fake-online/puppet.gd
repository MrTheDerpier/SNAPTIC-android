extends Node3D
## What a fake player looks like: Anon's own model and animations, in its own color.
## Has nothing to do with the real player, and never changes anything that is shared with it.

const RIG: PackedScene = preload("res://actors/player/art/anon_rig_imported.scn")
const SKIN: ShaderMaterial = preload("res://actors/player/art/anon_matcap_material.tres")
## The game's own shader for things like this. Unlike the player's, it can fade with a dither pattern.
const SHADER: Shader = preload("res://shaders/spatial/matcap.gdshader")
const SAME_AS_SKIN: Array[StringName] = [&"texture_matcap", &"matcap_brightness", &"edge_fix", &"use_smoothed_normals"]
const BACK: float = 0.114
const HEAD_HEIGHT: float = 1.813

var skeleton: Skeleton3D

var _rig: Node3D
var _player: AnimationPlayer
var _body: MeshInstance3D
var _head: MeshInstance3D
var _ball: MeshInstance3D
var _skin: ShaderMaterial
var _head_skin: ShaderMaterial
var _playing: StringName = &""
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


## Just stands there, in a pose that doesn't move until the next tick().
func stand_still() -> void:
	reset_pose()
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
	if _ball.visible:
		return
	_player.advance(delta)


func get_head() -> Vector3:
	if _ball.visible:
		return _ball.global_transform * (Vector3.UP * HEAD_HEIGHT)
	return _head.global_transform * (Vector3.UP * HEAD_HEIGHT)
