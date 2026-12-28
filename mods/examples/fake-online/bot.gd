extends CharacterBody3D
## The body of one fake player: walking, jumping, rolling and falling over. What it wants to do is decided
## in brain.gd. It is on no physics layer, so no trigger, magnet, ray or box in the level ever notices it,
## and it can't stand in anybody's way.

const Puppet = preload("puppet.gd")
const Floppy = preload("floppy.gd")
const Words = preload("words.gd")

enum Mode{WALK, AIR, FLOPPY, BALL, COPY, ARRIVING, LEAVING, AWAY}
enum Way{OPEN, JUMP, BLOCKED}

## The same as the player's.
const GRAVITY: float = 19.6
const RUN: float = 10.0
const JUMP: float = 13.0
const MASK: int = 5
const BALL_RADIUS: float = 0.205
const ACCELERATION: float = 50.0
const FADE_SECONDS: float = 0.7
const NOWHERE: Vector3 = Vector3.INF
const FAN_OUT: Array[float] = [0.0, 0.6, -0.6, 1.2, -1.2, 2.0, -2.0]

var crowd: Node3D
var kind: int = 0
var title: String = ""
var color: Color = Color.WHITE
var puppet: Puppet
var state: Mode = Mode.AWAY
## The flat direction it wants to go in, up to 1 long, and how fast.
var want: Vector3 = Vector3.ZERO
var pace: float = RUN
## Looks there while standing.
var watching: Vector3 = NOWHERE
var facing: float = 0.0
## Below its feet, for the shadow.
var floor_at: Vector3 = Vector3.ZERO
var floor_up: Vector3 = Vector3.UP
## Seconds until the brain has a look again, and since it last did.
var think_in: float = 0.0
var thought: float = 0.0
## Moves only once in so many physics steps.
var every: int = 1
var is_seen: bool = true
var is_near: bool = true
var distance: float = 0.0
## In a wall or behind one, as far as the name above it is concerned.
var is_hidden: bool = false
var bubble: String = ""
var bubble_left: float = 0.0
var ragdoll: Floppy
var is_held: bool = false
var stuck: float = 0.0
## How much of it there is, from 0 to 1, while it fades in or out.
var shown: float = 1.0
## What it is remembered to have done, for the tests.
var counts: Dictionary[StringName, int] = {}
var bump_wait: float = 0.0
## Jumps in a row that ended somewhere else than planned. After two it tries something else for a while.
var misses: int = 0
var leaves_for_good: bool = false
## Seconds left in which it is throwing itself at the boss, until it can do that again, and until an attack
## of the boss can get it again.
var strike_left: float = 0.0
var strike_wait: float = 0.0
var hurt_wait: float = 0.0
## Hits of the boss that it can still take. Without any it is out, and only comes back after the fight.
var hearts: int = 0
## Until then it can be knocked over, but keeps its hearts.
var mercy: float = 0.0
var is_out: bool = false
## Where it was when the deadly places were checked the last time.
var checked_at: Vector3 = NOWHERE
## The waves of the boss that it has seen coming (1) or was hit by (2).
var waves_met: Dictionary[int, int] = {}
## Less than 1 while it stands between the camera and a player who has to see something.
var veil: float = 1.0
## Its brain.gd.
var brain: RefCounted

var _shape: CollisionShape3D
var _time: float = 0.0
var _air: float = 0.0
var _landing: float = 0.0
var _is_aimed: bool = false
var _wall_hops: int = 0
var _aim: Vector3 = NOWHERE
var _no_leaps: float = 0.0
var _aside: Vector3 = Vector3.ZERO
var _flop_left: float = 0.0
var _flop_age: float = 0.0
var _anim_debt: float = 0.0
var _last_place: Vector3 = Vector3.ZERO
var _side: float = 1.0
var _tape: float = -1.0
var _was_ragdoll: bool = false


func _init() -> void:
	collision_layer = 0
	collision_mask = MASK
	input_ray_pickable = false
	floor_snap_length = 0.3
	floor_max_angle = deg_to_rad(50.0)
	safe_margin = 0.02
	max_slides = 3
	_shape = CollisionShape3D.new()
	add_child(_shape)
	puppet = Puppet.new()
	add_child(puppet)
	visible = false
	_side = 1.0 if randf() < 0.5 else -1.0


func count(what: StringName) -> void:
	counts[what] = counts.get(what, 0) + 1


func is_up() -> bool:
	return state in [Mode.WALK, Mode.AIR]


func is_here() -> bool:
	return not state in [Mode.AWAY, Mode.LEAVING]


## The middle of whatever shape it is in.
func get_middle() -> Vector3:
	if ragdoll and is_instance_valid(ragdoll.torso) and state == Mode.FLOPPY:
		return ragdoll.torso.global_position + Vector3.UP * 0.2
	return global_position + Vector3.UP * (BALL_RADIUS if state == Mode.BALL else 0.9)


#region Coming and going

func appear(at: Vector3, with_effect: bool) -> void:
	_drop_ragdoll()
	global_position = at
	velocity = Vector3.ZERO
	want = Vector3.ZERO
	strike_left = 0.0
	stuck = 0.0
	misses = 0
	_aim = NOWHERE
	_aside = Vector3.ZERO
	watching = NOWHERE
	floor_at = at
	_last_place = at
	checked_at = NOWHERE
	_tape = -1.0
	_was_ragdoll = false
	_fresh_puppet()
	visible = true
	_time = 0.0
	if with_effect:
		state = Mode.ARRIVING
		_fade(0.0)
	else:
		_begin()


func leave(for_good: bool = false) -> void:
	leaves_for_good = leaves_for_good or for_good
	if state == Mode.AWAY:
		_gone()
		return
	if state == Mode.LEAVING:
		return
	_time = 0.0
	want = Vector3.ZERO
	state = Mode.LEAVING


## Disappears right now, for when nobody is looking.
func vanish() -> void:
	_gone()


func _gone() -> void:
	_drop_ragdoll()
	visible = false
	is_held = false
	state = Mode.AWAY
	bubble_left = 0.0


func _begin() -> void:
	_fade(1.0)
	_time = 0.0
	if kind == Words.Kind.MARBLE:
		become_ball()
	elif kind == Words.Kind.COPYCAT:
		state = Mode.COPY
	else:
		state = Mode.AIR
		_air = 0.0
		_set_body(crowd.bean)


func _fresh_puppet() -> void:
	puppet.stand_still()
	puppet.rotation.y = facing
	puppet.set_ball(kind == Words.Kind.MARBLE)
	puppet.roll(Vector3.ZERO, 0.0, Vector3.UP * BALL_RADIUS)
	_set_body(crowd.bean)


## The dither fade, and the shadow goes along with it.
func _fade(amount: float) -> void:
	shown = amount
	puppet.fade(amount * veil)


func set_veil(amount: float) -> void:
	if absf(amount - veil) < 0.02 and (amount < 1.0 or veil == 1.0):
		return
	veil = amount
	puppet.fade(shown * veil)


func _set_body(shape: Shape3D) -> void:
	_shape.shape = shape
	_shape.position.y = BALL_RADIUS if shape is SphereShape3D else 0.875
	_shape.disabled = false

#endregion


#region Every step

## [param delta] is the time since the last step, and [param turns] how many physics steps that is.
func step(delta: float, turns: int) -> void:
	_time += delta
	bump_wait = maxf(bump_wait - delta, 0.0)
	strike_left = maxf(strike_left - delta, 0.0)
	strike_wait = maxf(strike_wait - delta, 0.0)
	hurt_wait = maxf(hurt_wait - delta, 0.0)
	mercy = maxf(mercy - delta, 0.0)
	if misses > 0:
		_no_leaps -= delta
		if _no_leaps <= 0.0:
			misses = 0
	match state:
		Mode.WALK:
			_walk(delta, turns)
		Mode.AIR:
			_fly(delta, turns)
		Mode.FLOPPY:
			_flop(delta)
		Mode.BALL:
			_roll(delta)
		Mode.COPY:
			_copy(delta)
		Mode.ARRIVING:
			_fade(clampf(_time / FADE_SECONDS, 0.0, 1.0))
			if _time >= FADE_SECONDS:
				_begin()
		Mode.LEAVING:
			_fade(1.0 - clampf(_time / FADE_SECONDS, 0.0, 1.0))
			if _time >= FADE_SECONDS:
				_gone()
	if is_up():
		_turn(delta)


## The animation, once per drawn frame while it can be seen.
func animate(delta: float) -> void:
	# Whoever fades in or out holds still.
	if not is_seen or state in [Mode.ARRIVING, Mode.LEAVING, Mode.FLOPPY]:
		return
	_anim_debt += delta
	if distance > 32.0 and _anim_debt < 0.045:
		return
	_landing = maxf(_landing - _anim_debt, 0.0)
	if is_up():
		var speed: float = Vector2(velocity.x, velocity.z).length()
		if state == Mode.AIR and _air > 0.08:
			puppet.play(&"rising" if velocity.y > 1.0 else &"falling", 0.12)
		elif speed > 0.8:
			puppet.play(&"running", 0.12, maxf(speed / RUN, 0.7))
		elif _landing > 0.0:
			puppet.play(&"landing", 0.05)
		else:
			puppet.play(&"idle", 0.2)
	puppet.tick(_anim_debt)
	_anim_debt = 0.0


func _move(turns: int) -> void:
	if turns > 1:
		velocity *= turns
		move_and_slide()
		velocity /= turns
	else:
		move_and_slide()


func _walk(delta: float, turns: int) -> void:
	var flat: = Vector3(velocity.x, 0.0, velocity.z).move_toward(want * pace, ACCELERATION * delta)
	velocity = Vector3(flat.x, velocity.y - GRAVITY * delta, flat.z)
	_move(turns)
	if is_on_floor():
		_air = 0.0
		floor_at = global_position
		floor_up = get_floor_normal()
	else:
		_air += delta
		if _air > 0.1:
			state = Mode.AIR
			_is_aimed = false


func _fly(delta: float, turns: int) -> void:
	_air += delta
	velocity.y = maxf(velocity.y - GRAVITY * delta, -55.0)
	if not _is_aimed:
		var flat: = Vector3(velocity.x, 0.0, velocity.z).move_toward(want * pace, 14.0 * delta)
		velocity = Vector3(flat.x, velocity.y, flat.z)
	elif strike_left > 0.0:
		# Steers after it a little, like anybody would.
		var there: Vector3 = (crowd.fight.get_target(get_middle()) - get_middle()) * 3.0
		velocity = Vector3(velocity.x, 0.0, velocity.z).move_toward(Vector3(there.x, 0.0, there.z).limit_length(14.0), 26.0 * delta) + Vector3.UP * velocity.y
	_move(turns)
	if is_on_floor() and velocity.y < 1.0:
		_land()
	elif is_on_wall() and _is_aimed and velocity.y < 4.0:
		_is_aimed = false
		if _wall_hops > 0 and crowd.is_playful(kind):
			# Off the wall again, like the player can.
			_wall_hops -= 1
			var out: Vector3 = get_wall_normal()
			velocity = Vector3(out.x, 0.0, out.z).normalized() * 7.0 + Vector3.UP * 11.0
			facing = _yaw_of(out)
			count(&"wall_jump")


func _land() -> void:
	state = Mode.WALK
	var hard: float = _air
	_air = 0.0
	strike_left = 0.0
	_is_aimed = false
	if _aim.is_finite():
		misses = misses + 1 if global_position.distance_to(_aim) > 1.6 else 0
		_no_leaps = 2.5
		_aim = NOWHERE
	floor_at = global_position
	floor_up = get_floor_normal()
	if hard > 0.25:
		_landing = 0.18
		if hard > 1.7 and kind != Words.Kind.RUNNER:
			# That was a bit too high.
			hit(Vector3(velocity.x, 3.0, velocity.z), 1.2)


func hop(strength: float = JUMP) -> void:
	if state != Mode.WALK:
		return
	state = Mode.AIR
	_air = 0.0
	_is_aimed = false
	_wall_hops = 1
	velocity.y = strength
	count(&"jump")


## Jumps so that it comes down exactly there. False if that is not possible.
func leap_to(place: Vector3) -> bool:
	if state != Mode.WALK or not place.is_finite() or misses >= 2:
		return false
	var offset: Vector3 = place - global_position
	var flat: = Vector3(offset.x, 0.0, offset.z)
	var far: float = flat.length()
	var up: float = offset.y + 0.15
	var speed_up: float = sqrt(2.0 * GRAVITY * (maxf(up, 0.0) + 0.7 + far * 0.08))
	for attempt: int in 4:
		if speed_up > 18.0:
			return false
		var time: float = (speed_up + sqrt(maxf(speed_up * speed_up - 2.0 * GRAVITY * up, 0.0))) / GRAVITY
		if far / maxf(time, 0.01) <= 15.0:
			var top: Vector3 = global_position + flat * (speed_up / GRAVITY / maxf(time, 0.01)) + Vector3.UP * (speed_up * speed_up / (2.0 * GRAVITY) + 1.4)
			if not crowd.is_clear(global_position + Vector3.UP * 1.4, top) or not crowd.is_clear(top, place + Vector3.UP * 1.2):
				return false
			velocity = flat / maxf(time, 0.01) + Vector3.UP * speed_up
			state = Mode.AIR
			_air = 0.0
			_is_aimed = true
			_aim = place
			_wall_hops = 1
			if far > 0.3:
				facing = _yaw_of(flat)
			count(&"jump")
			return true
		speed_up += 2.2
	return false


## Throws itself at something that moves at [param moving]. False if that is out of reach.
func strike_at(place: Vector3, moving: Vector3, as_ragdoll: bool = false) -> bool:
	if state != Mode.WALK and not is_ball_on_floor():
		return false
	var from: Vector3 = get_middle()
	if not crowd.is_clear(from, place):
		return false
	var offset: Vector3 = place - from
	# Gets there on the way up, or at the highest point.
	var time: float = clampf(maxf(Vector2(offset.x, offset.z).length() / 11.0, sqrt(2.0 * (maxf(offset.y, 0.0) + 0.3) / GRAVITY)), 0.35, 1.0)
	offset += (moving * time).limit_length(4.0)
	var throw: Vector3 = offset / time + Vector3.UP * GRAVITY * time * 0.5
	if throw.y > 17.0 or Vector2(throw.x, throw.z).length() > 17.0:
		return false
	if state == Mode.BALL:
		velocity = throw
	elif not as_ragdoll or not hit(throw, 0.6):
		toss(throw)
		facing = _yaw_of(throw)
	strike_left = time + 0.5
	return true


## Flies off like that, but stays in one piece.
func toss(push: Vector3) -> void:
	if not is_up():
		return
	state = Mode.AIR
	velocity = push
	_air = 0.0
	_is_aimed = true
	_aim = NOWHERE
	_wall_hops = 0


func _turn(delta: float) -> void:
	var wanted: float = facing
	var flat: = Vector3(velocity.x, 0.0, velocity.z)
	if state == Mode.WALK and want.length() > 0.1:
		wanted = _yaw_of(want)
	elif flat.length() > 2.0 and want.length() > 0.1:
		wanted = _yaw_of(flat)
	elif watching.is_finite() and state == Mode.WALK:
		var look: Vector3 = watching - global_position
		if Vector2(look.x, look.z).length() > 0.3:
			wanted = _yaw_of(look)
	facing = lerp_angle(facing, wanted, 1.0 - exp(-10.0 * delta))
	puppet.rotation.y = facing


static func _yaw_of(way: Vector3) -> float:
	return atan2(-way.x, -way.z)

#endregion


#region Finding the way

## Runs that way, around or over what is there. False if it can't get anywhere.
func head_for(way: Vector3, may_drop: bool = false) -> bool:
	way.y = 0.0
	if way.length() < 0.01 or state != Mode.WALK:
		return state == Mode.AIR
	way = way.normalized()
	for angle: float in FAN_OUT:
		var tried: Vector3 = way.rotated(Vector3.UP, angle * _side)
		match _look(tried, may_drop):
			Way.OPEN:
				if angle < -0.1:
					# The other side works better here.
					_side = -_side
				want = tried
				return true
			Way.JUMP:
				want = tried
				return true
	want = Vector3.ZERO
	return false


## Runs to a place, and jumps if that helps. True as soon as it is there.
func go_to(place: Vector3, speed: float = RUN, near: float = 0.8) -> bool:
	pace = speed
	var offset: Vector3 = place - global_position
	var far: float = Vector2(offset.x, offset.z).length()
	if far < near and absf(offset.y) < 1.4:
		want = Vector3.ZERO
		return true
	if state != Mode.WALK:
		if not _is_aimed:
			want = Vector3(offset.x, 0.0, offset.z).limit_length(1.0)
		return false
	if offset.y > 0.9 and far < 8.0 and offset.y < 5.0 and crowd.is_clear(global_position + Vector3.UP * (offset.y + 1.6), place + Vector3.UP * 1.0):
		if leap_to(place):
			return false
	head_for(offset, offset.y < -1.2)
	return false


## What is that way: nothing special, something to jump over or onto (which it then does), or a dead end.
func _look(way: Vector3, may_drop: bool) -> Way:
	var at: Vector3 = global_position
	var reach: float = clampf(pace * 0.32, 1.3, 4.5)
	var knee: Dictionary = crowd.ray(at + Vector3.UP * 0.45, at + Vector3.UP * 0.45 + way * reach)
	var chest: Dictionary = crowd.ray(at + Vector3.UP * 1.35, at + Vector3.UP * 1.35 + way * reach)
	if knee and (knee["normal"] as Vector3).y > 0.65:
		knee = {}
	if knee or chest:
		var wall: Vector3 = (knee if knee else chest)["position"]
		var over: Vector3 = Vector3(wall.x, at.y + 4.6, wall.z) + way * 0.6
		var top: Dictionary = crowd.ray(over, Vector3(over.x, at.y + 0.3, over.z))
		if not top or (top["normal"] as Vector3).y < 0.7 or not knee and chest:
			return Way.BLOCKED
		var ledge: Vector3 = top["position"]
		var height: float = ledge.y - at.y + 1.2
		if not crowd.is_clear(at + Vector3.UP * height, ledge + Vector3.UP * 1.2):
			return Way.BLOCKED
		return Way.JUMP if leap_to(ledge) else Way.BLOCKED

	var step_length: float = minf(reach, 1.5)
	var from: Vector3 = at + way * step_length + Vector3.UP * 0.6
	var ground: Dictionary = crowd.ray(from, from + Vector3.DOWN * (12.0 if may_drop else 2.0))
	if ground and (ground["normal"] as Vector3).y > 0.6:
		return Way.OPEN
	# A gap. Is there something on the other side?
	for far: float in [3.5, 5.5, 8.0, 11.0]:
		from = at + way * far + Vector3.UP * 3.2
		ground = crowd.ray(from, from + Vector3.DOWN * 7.0)
		if ground and (ground["normal"] as Vector3).y > 0.75:
			var place: Vector3 = (ground["position"] as Vector3) + way * 0.35
			if crowd.is_clear(at + Vector3.UP * 1.6, place + Vector3.UP * 1.6) and leap_to(place):
				return Way.JUMP
	return Way.BLOCKED


## Called by the brain with the time since the last time: notices when it runs without getting anywhere.
func check_stuck(delta: float) -> void:
	var moved: float = global_position.distance_to(_last_place)
	_last_place = global_position
	if state == Mode.WALK and want.length() > 0.3 and moved < pace * delta * 0.2:
		var before: float = stuck
		stuck += delta
		if before < 0.5 and stuck >= 0.5:
			hop()
	else:
		stuck = maxf(stuck - delta * 2.0, 0.0)

#endregion


#region Falling over

## Turns it into a ragdoll, like the player's, and throws it. There are only so many of those: if none is
## left it stays on its feet, unless it is [param important]. Then somebody else has to get up.
func hit(push: Vector3, seconds: float = 1.5, important: bool = false) -> bool:
	if state in [Mode.AWAY, Mode.LEAVING, Mode.ARRIVING]:
		return false
	if state == Mode.BALL:
		velocity += push
		return true
	if not ragdoll:
		ragdoll = crowd.borrow_ragdoll(self, important)
		if not ragdoll:
			return false
		velocity = push
		want = Vector3.ZERO
		_flop_left = 0.0
		state = Mode.FLOPPY
		puppet.set_ball(false)
		puppet.reset_pose()
		ragdoll.start(puppet.skeleton, push, 5.0)
		_shape.disabled = true
	else:
		ragdoll.push(push)
	_flop_left = maxf(seconds, _flop_left)
	_flop_age = 0.0
	count(&"flop")
	return true


func _flop(delta: float) -> void:
	_flop_age += delta
	if _was_ragdoll and _wind_tape(delta):
		# The player is still lying down, or just got up.
		_flop_left = 0.3 if crowd.tape_mode(_tape) == Player.PlayerModes.RAGDOLL else minf(_flop_left, 0.05)
	var torso: Vector3 = ragdoll.torso.global_position if ragdoll else Vector3.INF
	if not torso.is_finite():
		vanish()
		return
	global_position = torso + Vector3.DOWN * 0.3
	velocity = ragdoll.torso.linear_velocity
	if is_held:
		return
	if ragdoll.get_speed() < 3.0 or _flop_age > 9.0:
		_flop_left -= delta
	if _flop_left <= 0.0:
		var ground: Dictionary = crowd.ray(torso + Vector3.UP * 0.4, torso + Vector3.DOWN * 1.6)
		if ground or _flop_age > 12.0:
			_get_up(ground["position"] if ground else torso + Vector3.DOWN * 0.9)


## Is back on its feet at once, where it lies, and lands there. The player does the same.
func _get_up(place: Vector3) -> void:
	strike_left = 0.0
	var ahead: Vector3 = ragdoll.torso.global_basis.y
	if Vector2(ahead.x, ahead.z).length() > 0.2:
		facing = _yaw_of(ahead)
	_drop_ragdoll()
	global_position = place
	velocity = Vector3.ZERO
	floor_at = place
	puppet.rotation.y = facing
	puppet.play(&"landing", 0.0)
	_landing = 0.25
	_set_body(crowd.bean)
	if kind == Words.Kind.COPYCAT:
		state = Mode.COPY
	else:
		state = Mode.WALK
		_air = 0.0


func _drop_ragdoll() -> void:
	if ragdoll:
		ragdoll.stop()
		crowd.return_ragdoll(ragdoll)
		ragdoll = null


## Somebody else needs it more.
func give_ragdoll_back() -> void:
	if not ragdoll:
		return
	if state == Mode.FLOPPY:
		var ground: Dictionary = crowd.ray(ragdoll.torso.global_position + Vector3.UP * 0.4, ragdoll.torso.global_position + Vector3.DOWN * 3.0)
		_get_up(ground["position"] if ground else ragdoll.torso.global_position)
	_drop_ragdoll()


func hold() -> void:
	is_held = true
	if state == Mode.BALL:
		return
	hit(Vector3.UP * 2.0, 1.0, true)


## [param place] is where the finger is.
func follow_finger(place: Vector3, delta: float) -> void:
	if state == Mode.BALL:
		velocity = ((place - global_position) * 12.0).limit_length(40.0)
	elif state == Mode.FLOPPY and ragdoll:
		ragdoll.pull_to(place, delta)


func let_go() -> void:
	is_held = false
	_flop_age = 0.0
	_flop_left = 1.4
	if crowd.fight.is_on and velocity.length() > 6.0:
		strike_left = 1.5

#endregion


#region Being a marble

func become_ball() -> void:
	_drop_ragdoll()
	state = Mode.BALL
	_set_body(crowd.marble)
	puppet.rotation.y = 0.0
	puppet.set_ball(true)
	puppet.roll(Vector3.ZERO, 0.0, Vector3.UP * BALL_RADIUS)
	_air = 0.0
	count(&"ball")


func become_whole() -> void:
	if state != Mode.BALL:
		return
	puppet.set_ball(false)
	facing = _yaw_of(velocity) if Vector2(velocity.x, velocity.z).length() > 0.5 else facing
	_set_body(crowd.bean)
	state = Mode.AIR
	_air = 0.0
	_is_aimed = false


func _roll(delta: float) -> void:
	velocity.y -= GRAVITY * delta
	if want.length() > 0.05:
		var flat: = Vector3(velocity.x, 0.0, velocity.z)
		if flat.dot(want) < pace:
			velocity += want * 16.0 * delta
	else:
		velocity = velocity.move_toward(Vector3(0.0, velocity.y, 0.0), 2.5 * delta)
	velocity = velocity.limit_length(45.0)
	_air += delta
	var motion: Vector3 = velocity * delta
	for bounce: int in 2:
		var collision: KinematicCollision3D = move_and_collide(motion, false, 0.01)
		if not collision:
			break
		var normal: Vector3 = collision.get_normal()
		var into: float = -velocity.dot(normal)
		if normal.y > 0.6:
			_air = 0.0
			floor_at = collision.get_position()
			floor_up = normal
		if into > 0.0:
			velocity += normal * into * (1.42 if into > 1.6 else 1.0)
			if into > 5.0:
				count(&"bounce")
		motion = collision.get_remainder().slide(normal)
	var across: = Vector3(velocity.x, 0.0, velocity.z)
	puppet.roll(Vector3.UP.cross(across), across.length() * delta / BALL_RADIUS, Vector3.UP * BALL_RADIUS)


func is_ball_on_floor() -> bool:
	return state == Mode.BALL and _air < 0.1

#endregion


#region Being a copy

## Does everything the player did, a little later. In the same place, it does so next to the player.
func _copy(delta: float) -> void:
	if not _wind_tape(delta):
		return
	var place: Vector3 = crowd.tape_place(_tape)
	var mode: int = crowd.tape_mode(_tape)
	if place.distance_to(global_position) > 14.0 and _time > 0.3:
		# The player was teleported, so this one is too.
		count(&"copy_jump")
		_time = 0.0
	# Next to the player, instead of in the same place.
	var room: float = place.distance_to(crowd.me)
	var wanted: Vector3 = Vector3.ZERO
	if room < 1.4 and mode != Player.PlayerModes.RAGDOLL:
		wanted = crowd.get_room_beside(self)
	_aside = _aside.move_toward(wanted, 5.0 * delta)
	place += _aside
	var before: Vector3 = global_position
	if mode == Player.PlayerModes.RAGDOLL:
		if not _was_ragdoll:
			_was_ragdoll = true
			puppet.set_ball(false)
			if not hit(crowd.tape_velocity(_tape), 1.0, true):
				_was_ragdoll = false
		return
	_was_ragdoll = false
	var is_ball: bool = mode == Player.PlayerModes.MARBLE
	# After its own fall it is somewhere else, and slides back in line.
	var pull: float = 1.0 - exp(-14.0 * delta)
	global_position = place if before.distance_to(place) < 0.8 or before.distance_to(place) > 14.0 else before.lerp(place, pull)
	velocity = (global_position - before) / maxf(delta, 0.001)
	facing = crowd.tape_yaw(_tape)
	puppet.set_ball(is_ball)
	if is_ball:
		puppet.rotation.y = 0.0
		var across: = Vector3(velocity.x, 0.0, velocity.z)
		puppet.roll(Vector3.UP.cross(across), minf(across.length(), 40.0) * delta / BALL_RADIUS, Vector3.UP * BALL_RADIUS)
		return
	puppet.rotation.y = facing
	var on_floor: bool = crowd.tape_floor(_tape)
	var speed: float = Vector2(velocity.x, velocity.z).length()
	if not on_floor:
		_air += delta
		if _air > 0.06:
			puppet.play(&"rising" if velocity.y > 1.0 else &"falling", 0.12)
	else:
		if _air > 0.25:
			count(&"copy_landing")
		_air = 0.0
		floor_at = global_position
		if speed > 0.8:
			puppet.play(&"running", 0.12, clampf(speed / RUN, 0.7, 3.0))
		else:
			puppet.play(&"idle", 0.2)

#endregion


## Moves on to what the player did a moment later. False if there is nothing to copy yet.
func _wind_tape(delta: float) -> bool:
	var newest: float = crowd.tape_end - 1.0
	if newest < 2.0:
		return false
	var oldest: float = maxf(newest - crowd.TAPE_LENGTH + 2.0, 0.0)
	var goal: float = clampf(newest - crowd.copy_delay(self), oldest, newest)
	if _tape < 0.0:
		_tape = goal
	_tape = maxf(_tape, oldest)
	if _tape < goal:
		var rate: float = delta * Engine.physics_ticks_per_second
		var next: float = minf(_tape + rate * (1.0 if goal - _tape < 30.0 else 1.6), goal)
		# Steps aside first, before it would walk into the player.
		var is_in_the_way: bool = crowd.tape_place(next).distance_to(crowd.me) < 0.9 and crowd.tape_place(_tape).distance_to(crowd.me) < 1.4
		if not is_in_the_way or _aside.length() > 0.8 or crowd.tape_mode(next) != Player.PlayerModes.CHARACTERBODY:
			_tape = next
	return true


func say(text: String, seconds: float = 2.6) -> void:
	bubble = text
	bubble_left = seconds + text.length() * 0.03


func get_tag() -> String:
	match kind:
		Words.Kind.AFK:
			return "[AFK] " + title
		Words.Kind.RUNNER:
			var clock: float = crowd.run_time(self)
			if clock >= 0.0:
				return "%s  %d:%05.2f" % [title, int(clock) / 60, fmod(clock, 60.0)]
	return title
