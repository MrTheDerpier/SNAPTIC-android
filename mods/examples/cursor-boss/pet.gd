extends Node3D
## What is left of the cursor after losing: a small one that floats along next to Anon.

const Art = preload("art.gd")
const SIZE: float = 0.055
const BORED_AFTER: float = 3.0

var _model: MeshInstance3D
var _velocity: Vector3
var _time: float = 0.0
var _idle: float = 0.0
var _poke: float = 0.0


func _init() -> void:
	top_level = true
	_model = MeshInstance3D.new()
	_model.mesh = Art.model(Art.ARROW, SIZE, SIZE * 2.4, Vector2(4.0, 7.0))
	_model.material_override = Art.material()
	_model.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_model)


func _process(delta: float) -> void:
	var player: Player = Global.get_player()
	var holder: CameraHolder = Global.get_camera_holder()
	if not is_instance_valid(player) or not player.is_node_ready() or not is_instance_valid(holder) or not holder.camera or delta <= 0.0:
		return
	_time += delta
	var body: CollisionObject3D = player.get_current_body()
	if not body:
		return
	var view: Basis = holder.camera.global_basis
	var head: Vector3 = body.global_position + Vector3.UP * (1.7 if player.player_mode == Player.PlayerModes.CHARACTERBODY else 0.6)
	_idle = 0.0 if player.velocity.length() > 1.0 else _idle + delta
	var goal: Vector3 = head + view.x * 1.0 + Vector3.UP * (0.35 + 0.12 * sin(_time * 2.6))
	if _idle > BORED_AFTER:
		# Nobody is playing with it, so it circles around and pokes Anon now and then.
		var angle: float = _time * 1.7
		goal = head + Vector3(cos(angle), 0.35 + 0.2 * sin(_time * 3.1), sin(angle)) * 0.95
		_poke += delta
		if _poke > 2.4:
			_poke = 0.0
		if _poke < 0.22:
			goal = head + Vector3.UP * 0.25
	if global_position.distance_to(goal) > 25.0:
		global_position = goal
		_velocity = Vector3.ZERO
	# A spring, so it overshoots a little like a real mouse. Small steps keep it calm when frames are long.
	var step: float = minf(delta, 0.05) / 3.0
	for i: int in 3:
		_velocity += ((goal - global_position) * 90.0 - _velocity * 13.0) * step
		global_position += _velocity * step
	var lean: float = clampf(-_velocity.dot(view.x) * 0.05, -0.6, 0.6)
	global_basis = view * Basis(Vector3.BACK, lean) * Basis(Vector3.UP, 0.35 * sin(_time * 1.3))
