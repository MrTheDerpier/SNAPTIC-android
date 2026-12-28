extends Node3D
## Everybody who is "online" in one level. Lives in the level and disappears together with it. Watches the
## player, lets the fake ones think and move in turns, and brings back who got lost.

const Bot = preload("bot.gd")
const Brain = preload("brain.gd")
const Floppy = preload("floppy.gd")
const Words = preload("words.gd")
const Fight = preload("fight.gd")
const Kind = Words.Kind

## Something for the chat. [param speaker] can be empty.
signal chatted(speaker: String, color: Color, text: String)
signal changed()
signal wants_sound(sound: StringName, volume: float, pitch: float)

const MAX_BOTS: int = 24
const TAPE_LENGTH: int = 300
const TRAIL_LENGTH: int = 90
const THINKS_PER_STEP: int = 3
## Further away than this they are brought back, as soon as nobody sees it.
const LEASH: float = 48.0
const NEVER_SEEN: float = 95.0
const WARP: float = 25.0
const NOWHERE: Vector3 = Vector3.INF
const FREE_STATES: Array[StringName] = [&"Grounded", &"Landing", &"Jumpsquat"]
const AIR_STATES: Array[StringName] = [&"Aerial", &"Bhopping", &"LongJumping"]
const BUSY_STATES: Array[StringName] = [&"Locked", &"Dialogue", &"Respawning", &"Cooked", &"Noclip", &"MarbleTubing"]
const FRIENDLY: Dictionary[String, Array] = {
	"A bit of everything": [Kind.EXPLORER, Kind.FAN, Kind.CHICKEN, Kind.FLOPPY, Kind.COPYCAT, Kind.PUSHER, Kind.RUNNER, Kind.MARBLE, Kind.AFK, Kind.EXPLORER, Kind.FAN, Kind.CHICKEN], 
	"Fan club": [Kind.FAN, Kind.FAN, Kind.COPYCAT, Kind.FAN], 
	"Ragdolls": [Kind.FLOPPY, Kind.FLOPPY, Kind.PUSHER, Kind.FLOPPY], 
	"Chickens": [Kind.CHICKEN, Kind.CHICKEN, Kind.CHICKEN, Kind.EXPLORER], 
	"Explorers": [Kind.EXPLORER, Kind.EXPLORER, Kind.RUNNER], 
	"Marbles": [Kind.MARBLE, Kind.MARBLE, Kind.MARBLE, Kind.PUSHER], 
}

## Set these before it is added.
var wanted: int = 8
var mix: String = "A bit of everything"
var can_be_pushed: bool = true
var is_bouncy: bool = true
var max_ragdolls: int = 8
## Everybody in the grey of the player, or everybody different.
var is_colorful: bool = false
var chattiness: float = 1.0
## What they do about the boss of the mod Cursor Boss.
var fight: Fight = Fight.new(self)

var bots: Array[Bot] = []
## The feet of the player.
var me: Vector3 = Vector3.ZERO
var my_velocity: Vector3 = Vector3.ZERO
var my_mode: int = Player.PlayerModes.CHARACTERBODY
var am_on_floor: bool = false
var is_open: bool = false
## Where the player has stood: [place, whether it took a jump to get there].
var trail: Array = []
var trail_start: int = 0
## How many steps of the player are recorded. The last ones are on the tape.
var tape_end: int = 0
## What everybody was told to do.
var order: StringName = &""
var order_left: float = 0.0
var bean: CapsuleShape3D
var marble: SphereShape3D
## Microseconds spent on moving, thinking and animating, for measuring.
var cost: Dictionary[StringName, int] = {&"move": 0, &"think": 0, &"animate": 0, &"rest": 0}
var rays: int = 0

var _tape_places: PackedVector3Array
var _tape_velocities: PackedVector3Array
var _tape_yaws: PackedFloat32Array
var _tape_modes: PackedByteArray
var _tape_floors: PackedByteArray
var _query: PhysicsRayQueryParameters3D
## Looks for the areas that kill the player.
var _deadly: PhysicsRayQueryParameters3D
var _harmless: Dictionary[RID, bool] = {}
var _room: PhysicsShapeQueryParameters3D
var _space: PhysicsDirectSpaceState3D
var _camera: Camera3D
var _ragdolls: Array[Floppy] = []
var _free_ragdolls: Array[Floppy] = []
var _player_scene: PackedScene
var _tick: int = 0
var _turn: int = 0
var _join_wait: float = 1.0
var _place_wait: float = 0.0
var _chat_wait: float = 6.0
var _later: Array[Array] = []
var _was_in_air: bool = false
var _my_state: StringName = &""
var _still: float = 0.0
var _names: Array[String] = []
var _colors: int = 0
var _shadows: MultiMeshInstance3D
var _held: Bot
var _held_far: float = 6.0
var _finger: Vector2
var _stomp_wait: float = 0.0
var _next_kind: int = 0
var _others: Array = []


func _init() -> void:
	name = "FakePlayers"
	bean = CapsuleShape3D.new()
	bean.radius = 0.36
	bean.height = 1.75
	marble = SphereShape3D.new()
	marble.radius = Bot.BALL_RADIUS
	_query = PhysicsRayQueryParameters3D.new()
	_query.collision_mask = Bot.MASK
	_deadly = PhysicsRayQueryParameters3D.new()
	_deadly.collision_mask = Global.ACTION_COLLISION_LAYER
	_deadly.collide_with_areas = true
	_deadly.collide_with_bodies = false
	_deadly.hit_from_inside = true
	_room = PhysicsShapeQueryParameters3D.new()
	var probe: = CapsuleShape3D.new()
	probe.radius = 0.3
	probe.height = 1.5
	_room.shape = probe
	_room.collision_mask = Bot.MASK
	_tape_places.resize(TAPE_LENGTH)
	_tape_velocities.resize(TAPE_LENGTH)
	_tape_yaws.resize(TAPE_LENGTH)
	_tape_modes.resize(TAPE_LENGTH)
	_tape_floors.resize(TAPE_LENGTH)
	_names.assign(Words.NAMES)
	_names.shuffle()
	_colors = randi() % Words.COLORS.size()


func _ready() -> void:
	top_level = true
	_space = get_world_3d().direct_space_state
	_shadows = MultiMeshInstance3D.new()
	var many: = MultiMesh.new()
	many.transform_format = MultiMesh.TRANSFORM_3D
	many.use_colors = true
	var spot: = PlaneMesh.new()
	spot.size = Vector2(1.1, 1.1)
	var paint: = StandardMaterial3D.new()
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	paint.vertex_color_use_as_albedo = true
	var fade: = GradientTexture2D.new()
	fade.width = 32
	fade.height = 32
	fade.fill = GradientTexture2D.FILL_RADIAL
	fade.fill_from = Vector2(0.5, 0.5)
	fade.fill_to = Vector2(1.0, 0.5)
	fade.gradient = Gradient.new()
	fade.gradient.offsets = PackedFloat32Array([0.0, 0.55, 1.0])
	fade.gradient.colors = PackedColorArray([Color(0, 0, 0, 0.5), Color(0, 0, 0, 0.35), Color(0, 0, 0, 0)])
	paint.albedo_texture = fade
	spot.material = paint
	many.mesh = spot
	many.instance_count = MAX_BOTS
	many.visible_instance_count = 0
	_shadows.multimesh = many
	_shadows.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_shadows.custom_aabb = AABB(Vector3.ONE * -20000.0, Vector3.ONE * 40000.0)
	add_child(_shadows)


func _exit_tree() -> void:
	for doll: Floppy in _ragdolls:
		doll.dispose()
	_ragdolls.clear()
	_free_ragdolls.clear()
	for bot: Bot in bots:
		bot.ragdoll = null
	_held = null


#region Every step

func _physics_process(delta: float) -> void:
	var player: Player = Global.get_player()
	if not is_instance_valid(player) or not player.is_node_ready() or not is_instance_valid(player.get_current_body()):
		return
	var began: int = Time.get_ticks_usec()
	_camera = get_viewport().get_camera_3d()
	_space = get_world_3d().direct_space_state
	_tick += 1
	_stomp_wait = maxf(_stomp_wait - delta, 0.0)
	_watch_player(player, delta)
	order_left -= delta
	if order_left <= 0.0 and order != &"":
		_end_order()
	_hold_on(delta)
	if is_open:
		fight.step(delta)
	var rested: int = Time.get_ticks_usec()
	cost[&"rest"] += rested - began

	for i: int in bots.size():
		var bot: Bot = bots[i]
		bot.think_in -= delta
		bot.thought += delta
		bot.bubble_left = maxf(bot.bubble_left - delta, 0.0)
		if bot.state != Bot.Mode.AWAY and (_tick + i) % bot.every == 0:
			bot.step(delta * bot.every, bot.every)
	var moved: int = Time.get_ticks_usec()
	cost[&"move"] += moved - rested

	var left: int = THINKS_PER_STEP
	for i: int in bots.size():
		_turn = (_turn + 1) % bots.size()
		if bots[_turn].think_in <= 0.0:
			_think(bots[_turn])
			left -= 1
			if left <= 0:
				break
	var thought: int = Time.get_ticks_usec()
	cost[&"think"] += thought - moved

	if not is_open and _tick % 5 == 0 and _ragdolls.size() < max_ragdolls:
		# While the level is still starting nobody notices the hiccup.
		_build_ragdoll()
	if is_open:
		_touch_player(player)
		_fill_up(delta)
		_chat(delta)
	for i: int in range(bots.size() - 1, -1, -1):
		if bots[i].leaves_for_good and bots[i].state == Bot.Mode.AWAY:
			_forget(bots[i])
	cost[&"rest"] += Time.get_ticks_usec() - thought


func _process(delta: float) -> void:
	var began: int = Time.get_ticks_usec()
	var many: MultiMesh = _shadows.multimesh
	var shown: int = 0
	for bot: Bot in bots:
		if bot.state == Bot.Mode.AWAY:
			continue
		bot.animate(delta)
		# Nobody wants to see one from the inside.
		_keep_view_free(bot, delta)
		bot.puppet.visible = not is_instance_valid(_camera) or _camera.global_position.distance_squared_to(bot.get_middle()) > 1.2
		if not bot.is_seen or bot.distance > 45.0:
			continue
		var at: Vector3 = bot.get_middle()
		var height: float = at.y - bot.floor_at.y
		if height > 9.0 or height < -1.0:
			continue
		var size: float = clampf(1.0 - height * 0.08, 0.3, 1.0) * (0.45 if bot.state == Bot.Mode.BALL else 1.0)
		var up: Vector3 = bot.floor_up
		var side: Vector3 = up.cross(Vector3.FORWARD if absf(up.z) < 0.9 else Vector3.RIGHT).normalized()
		var flat: = Basis(side, up, side.cross(up)).scaled_local(Vector3.ONE * size)
		many.set_instance_transform(shown, Transform3D(flat, Vector3(at.x, bot.floor_at.y, at.z) + up * 0.04))
		many.set_instance_color(shown, Color(1.0, 1.0, 1.0, bot.shown))
		shown += 1
		if shown >= MAX_BOTS:
			break
	many.visible_instance_count = shown
	cost[&"animate"] += Time.get_ticks_usec() - began


## During a fight, whoever gets between the camera and the player is hardly there.
func _keep_view_free(bot: Bot, delta: float) -> void:
	var wanted_veil: float = 1.0
	if fight.is_on and is_instance_valid(_camera) and bot.distance < 14.0:
		var eye: Vector3 = _camera.global_position
		var at: Vector3 = bot.get_middle()
		var near: Vector3 = Geometry3D.get_closest_point_to_segment(at, eye, me + Vector3.UP * 0.9)
		wanted_veil = clampf(remap(at.distance_to(near), 0.9, 2.0, 0.15, 1.0), 0.15, 1.0)
	if bot.veil != wanted_veil:
		bot.set_veil(move_toward(bot.veil, wanted_veil, delta * 5.0))


## The flat direction from what the camera looks at to the camera.
func get_way_to_camera() -> Vector3:
	var way: Vector3 = _camera.global_basis.z if is_instance_valid(_camera) else Vector3.BACK
	way.y = 0.0
	return way.normalized() if way.length() > 0.05 else Vector3.BACK


func _think(bot: Bot) -> void:
	var delta: float = bot.thought
	bot.thought = 0.0
	var at: Vector3 = bot.get_middle()
	bot.distance = at.distance_to(me)
	bot.is_near = bot.distance < 25.0
	bot.is_seen = bot.state != Bot.Mode.AWAY and is_on_screen(at)
	bot.every = 1 if bot.is_seen and bot.distance < 40.0 or bot.is_near else 2 if bot.distance < 45.0 else 4
	if bot.ragdoll or bot.state == Bot.Mode.BALL or bot.state == Bot.Mode.COPY:
		bot.every = 1
	bot.think_in = randf_range(0.10, 0.14) if bot.is_near else randf_range(0.2, 0.3) if bot.distance < 45.0 else 0.5
	if bot.state in [Bot.Mode.ARRIVING, Bot.Mode.LEAVING, Bot.Mode.AWAY]:
		return
	# Names are not drawn through walls.
	bot.is_hidden = not bot.is_seen or not _camera or bot.distance > 32.0 or not is_clear(_eye_for(at + Vector3.UP * 0.7), at + Vector3.UP * 0.7)
	if not bot.is_on_floor() or bot.state != Bot.Mode.WALK:
		var ground: Dictionary = ray(at, at + Vector3.DOWN * 10.0)
		if ground:
			bot.floor_at = ground["position"]
			bot.floor_up = ground["normal"]
		elif bot.state != Bot.Mode.COPY:
			bot.floor_at = at + Vector3.DOWN * 100.0
	var before: Vector3 = bot.checked_at if bot.checked_at.is_finite() and bot.checked_at.distance_to(at) < 25.0 else at
	bot.checked_at = at
	if is_deadly(before, at):
		_die(bot)
		return
	if not bot.is_held:
		_check_lost(bot, at, delta)
	if bot.state != Bot.Mode.AWAY and bot.state != Bot.Mode.LEAVING:
		bot.brain.think(delta)
		if bot.kind != Kind.COPYCAT:
			_keep_apart(bot)


## Two of them standing in each other look silly, but nobody has to wait for anybody.
func _keep_apart(bot: Bot) -> void:
	if bot.state != Bot.Mode.WALK or not bot.is_near:
		return
	for other: Bot in bots:
		if other == bot or not other.is_up():
			continue
		var offset: Vector3 = bot.global_position - other.global_position
		if absf(offset.x) < 0.8 and absf(offset.z) < 0.8 and absf(offset.y) < 1.0:
			offset.y = 0.0
			var way: Vector3 = offset.normalized() if offset.length() > 0.05 else Vector3(randf() - 0.5, 0.0, randf() - 0.5).normalized()
			bot.velocity += way * 2.5
			return


func _check_lost(bot: Bot, at: Vector3, delta: float) -> void:
	var is_falling: bool = bot.velocity.y < -15.0 and bot.floor_at.y < at.y - 50.0
	if bot.state == Bot.Mode.COPY:
		if bot.distance > LEASH * 2.0:
			bring_back(bot)
		return
	if is_falling and at.y < me.y - 12.0:
		if bot.distance < 70.0 and randf() < 0.4 and order == &"":
			chatted.emit("", Color.WHITE, Words.pick(Words.FELL) % bot.title)
		bot.count(&"fell")
		bot.vanish()
	elif at.y < me.y - 60.0 or bot.distance > NEVER_SEEN:
		bring_back(bot)
	elif bot.distance > LEASH and (not bot.is_seen or bot.is_hidden):
		bring_back(bot)
	elif bot.stuck > 5.0:
		bring_back(bot)
	elif bot.is_up() and bot.distance > 0.0 and not at.is_finite():
		bot.vanish()


## Whether there is something on the way that would kill the player.
func is_deadly(from: Vector3, to: Vector3) -> bool:
	_deadly.from = from
	_deadly.to = to if from.distance_to(to) > 0.1 else to + Vector3.DOWN * 0.1
	for attempt: int in 6:
		_deadly.exclude = _harmless.keys()
		var hit: Dictionary = _space.intersect_ray(_deadly)
		if not hit:
			return false
		var zone: = hit["collider"] as HitboxArea3D
		if zone and zone.actions.any(func(action: Action) -> bool: return action is InstakillAction):
			if zone.enabled:
				return true
			# It may be switched on later.
			return false
		_harmless[hit["rid"]] = true
	return false


## Gone at once, like the player. A moment later it is back, somewhere near the player.
func _die(bot: Bot) -> void:
	if bot == _held:
		let_go()
	bot.count(&"died")
	if bot.distance < 70.0 and order == &"":
		if randf() < 0.5:
			chatted.emit("", Color.WHITE, Words.pick(Words.DIED) % bot.title)
		if bot.is_near:
			wants_sound.emit(&"leave", -8.0, 0.8)
	bot.vanish()


func bring_back(bot: Bot) -> void:
	bot.count(&"brought_back")
	if bot.is_seen and not bot.is_hidden and bot.distance < 60.0:
		bot.leave()
	else:
		bot.vanish()

#endregion


#region The player

func _watch_player(player: Player, delta: float) -> void:
	var body: CollisionObject3D = player.get_current_body()
	var before: Vector3 = me
	my_mode = player.player_mode
	var yaw: float = 0.0
	match my_mode:
		Player.PlayerModes.MARBLE:
			me = body.global_position + Vector3.DOWN * Bot.BALL_RADIUS
		Player.PlayerModes.RAGDOLL:
			me = body.global_position + Vector3.DOWN * 0.5
		_:
			me = body.global_position
			var ahead: Vector3 = -body.global_basis.z
			yaw = atan2(-ahead.x, -ahead.z)
	my_velocity = player.velocity
	am_on_floor = player.is_on_floor()
	var state: State = player.movement_state_machine.current_state
	var state_name: StringName = state.name if state else &""
	if state_name == &"Respawning" and _my_state != &"Respawning":
		answer(Words.TURTLE, 2)
	_my_state = state_name
	if tape_end > 0 and before.distance_to(me) > WARP:
		# The others come along later, one by one.
		trail_start += trail.size()
		trail.clear()
		_was_in_air = false
	var at: int = tape_end % TAPE_LENGTH
	_tape_places[at] = me
	_tape_velocities[at] = my_velocity
	_tape_yaws[at] = yaw
	_tape_modes[at] = my_mode
	_tape_floors[at] = int(am_on_floor)
	tape_end += 1
	if am_on_floor and my_mode != Player.PlayerModes.RAGDOLL:
		if trail.is_empty() or me.distance_to(trail[-1][0]) > 1.2:
			trail.append([me, _was_in_air and not trail.is_empty()])
			_was_in_air = false
			if trail.size() > TRAIL_LENGTH:
				trail.pop_front()
				trail_start += 1
	elif not am_on_floor:
		_was_in_air = true
	_still = _still + delta if my_velocity.length() < 0.5 else 0.0
	if _still > 25.0 and not fight.is_on:
		_still = -40.0
		answer(Words.WAITING, 1)


func is_player_free() -> bool:
	return not _my_state in BUSY_STATES


func _touch_player(player: Player) -> void:
	if not is_player_free() or not player.visible:
		return
	var is_flying_doll: bool = my_mode == Player.PlayerModes.RAGDOLL
	for bot: Bot in bots:
		if bot.bump_wait > 0.0 or bot.is_held or not bot.is_here() or bot.distance > 12.0:
			continue
		var middle: Vector3 = bot.get_middle()
		var offset: Vector3 = middle - (me + Vector3.UP * (0.9 if my_mode == Player.PlayerModes.CHARACTERBODY else 0.2))
		var flat: = Vector3(offset.x, 0.0, offset.z)
		if flat.length() > 1.0:
			continue
		if bot.is_up() and is_bouncy and not fight.is_on and _stomp_wait <= 0.0 and _my_state in AIR_STATES and my_velocity.y < -5.0\
		and me.y > bot.global_position.y + 1.0 and me.y < bot.global_position.y + 2.2 and flat.length() < 0.75:
			_stomp_wait = 0.4
			bot.bump_wait = 1.2
			player.velocity = Vector3(my_velocity.x, clampf(-my_velocity.y * 0.75, 13.0, 21.0), my_velocity.z)
			bot.hit(Vector3(randf_range(-3.0, 3.0), 2.0, randf_range(-3.0, 3.0)), 1.2, true)
			bot.count(&"stomped")
			say(bot, Words.pick(Words.STOMPED))
			wants_sound.emit(&"boing", 0.0, randf_range(0.9, 1.1))
			continue
		if absf(offset.y) > (1.3 if my_mode == Player.PlayerModes.CHARACTERBODY else 1.1):
			continue
		var way: Vector3 = flat.normalized() if flat.length() > 0.05 else Vector3.FORWARD
		# Whoever runs into a player who stands there has not been hit by them.
		var mine: float = my_velocity.dot(way)
		var closing: float = mine if bot.state == Bot.Mode.COPY else (my_velocity - bot.velocity).dot(way)
		if bot.state == Bot.Mode.BALL:
			if closing > 1.0:
				bot.bump_wait = 0.25
				bot.velocity += way * closing * 1.3 + Vector3.UP * 2.0
				bot.count(&"kicked")
				wants_sound.emit(&"bonk", -4.0, randf_range(1.1, 1.4))
			continue
		if bot.kind == Kind.CHICKEN and bot.is_up() and closing > 1.0:
			bot.bump_wait = 2.5
			bot.hit(way * 6.0 + Vector3.UP * 5.0, 2.0, true)
			bot.count(&"caught")
			say(bot, Words.pick(Words.CAUGHT))
			wants_sound.emit(&"bonk", 0.0, 1.0)
		elif mine > 5.0 and closing > (7.0 if is_flying_doll else 11.5) or (mine > 5.0 and my_mode == Player.PlayerModes.MARBLE and closing > 7.0):
			bot.bump_wait = 1.5
			bot.hit((way * closing * 0.9 + Vector3.UP * 5.0).limit_length(32.0), 1.4, true)
			bot.count(&"flung")
			say(bot, Words.pick(Words.FLUNG))
			wants_sound.emit(&"bonk", 0.0, randf_range(0.8, 1.0))
		elif bot.state == Bot.Mode.FLOPPY:
			if closing > 2.0:
				bot.bump_wait = 0.4
				bot.hit(way * closing * 0.7 + Vector3.UP * 1.5, 0.8, true)
		elif closing > 4.0:
			bot.bump_wait = 1.2
			if bot.kind == Kind.AFK:
				bot.hit(way * 2.0, 2.0, true)
			else:
				bot.velocity += way * 7.0
			bot.count(&"bumped")
			say(bot, Words.pick(Words.BUMPED), 0.6)
		elif flat.length() < 0.6 and bot.state == Bot.Mode.WALK:
			# Politely steps aside.
			bot.velocity += way * 1.6


## A small shove, and never over an edge.
func push_player(way: Vector3) -> void:
	var player: Player = Global.get_player()
	if not is_instance_valid(player) or not can_be_pushed or fight.is_on or not am_on_floor or not _my_state in FREE_STATES:
		return
	for far: float in [1.5, 3.0, 4.5]:
		var from: Vector3 = me + way * far + Vector3.UP * 0.8
		var ground: Dictionary = ray(from, from + Vector3.DOWN * 2.0)
		if not ground:
			return
	player.velocity += way * 9.0
	wants_sound.emit(&"bonk", -3.0, 0.8)


func copy_delay(of_bot: Bot) -> float:
	var place: int = 0
	for bot: Bot in bots:
		if bot == of_bot:
			break
		place += int(bot.kind == Kind.COPYCAT)
	return minf(60.0 + 36.0 * place, TAPE_LENGTH - 40.0)


## Which way a copycat can step aside, so that it still has a floor there.
func get_room_beside(bot: Bot) -> Vector3:
	var side: = Vector3(cos(bot.facing), 0.0, -sin(bot.facing)) * 1.5
	for way: Vector3 in [side, -side, side.rotated(Vector3.UP, PI * 0.5)]:
		if way.dot(bot.global_position - me) < -0.3:
			continue
		var from: Vector3 = me + way + Vector3.UP * 0.9
		if is_clear(me + Vector3.UP * 0.9, from) and ray(from, from + Vector3.DOWN * 1.3):
			return way
	return Vector3.ZERO


func tape_place(at: float) -> Vector3:
	var low: int = maxi(int(at), 0)
	var a: Vector3 = _tape_places[low % TAPE_LENGTH]
	var b: Vector3 = _tape_places[mini(low + 1, tape_end - 1) % TAPE_LENGTH]
	return a.lerp(b, at - low) if a.distance_to(b) < 5.0 else a


func tape_velocity(at: float) -> Vector3:
	return _tape_velocities[maxi(int(at), 0) % TAPE_LENGTH]


func tape_yaw(at: float) -> float:
	return _tape_yaws[maxi(int(at), 0) % TAPE_LENGTH]


func tape_mode(at: float) -> int:
	return _tape_modes[maxi(int(at), 0) % TAPE_LENGTH]


func tape_floor(at: float) -> bool:
	return _tape_floors[maxi(int(at), 0) % TAPE_LENGTH] != 0

#endregion


#region Who is online

## They only come once the player can move, so nobody joins behind a video.
func open() -> void:
	is_open = true


func _fill_up(delta: float) -> void:
	_join_wait -= delta
	_place_wait -= delta
	if _join_wait <= 0.0:
		var staying: int = get_online().size()
		if staying < wanted:
			add_bot(_get_next_kind())
			_join_wait = randf_range(0.35, 0.9)
	if _place_wait > 0.0 or not is_player_free():
		return
	for bot: Bot in bots:
		if bot.state != Bot.Mode.AWAY or bot.leaves_for_good or bot.is_out:
			continue
		var at: Vector3 = find_spot(7.0, 24.0)
		if not at.is_finite():
			# On a small platform there is nothing further away.
			at = find_spot(2.0, 7.0)
		if bot.kind == Kind.COPYCAT and tape_end > 90:
			at = tape_place(maxf(tape_end - 1.0 - copy_delay(bot), 0.0))
		_place_wait = 0.1 if fight.is_on else 0.25
		if not at.is_finite() or is_deadly(at + Vector3.UP * 1.5, at):
			return
		bot.brain.start_over()
		bot.think_in = 0.0
		bot.appear(at, is_on_screen(at + Vector3.UP))
		return


func _get_next_kind() -> int:
	var kinds: Array = FRIENDLY.get(mix, FRIENDLY.values()[0])
	_next_kind += 1
	var at: int = (_next_kind - 1) % kinds.size()
	if at < 4 or kinds.size() < 8:
		return kinds[at]
	# The first ones are always there, and the rest is different in every level.
	if at == 4:
		_others = kinds.slice(4)
		_others.shuffle()
	return _others[at - 4]


func get_online() -> Array[Bot]:
	return bots.filter(func(bot: Bot) -> bool: return not bot.leaves_for_good)


func add_bot(kind: int) -> Bot:
	if bots.size() >= MAX_BOTS:
		return null
	var bot: = Bot.new()
	bot.crowd = self
	bot.kind = kind
	if _names.is_empty():
		_names.assign(Words.NAMES)
		_names.shuffle()
	bot.title = _names.pop_back()
	_colors += 1
	bot.color = Words.COLORS[_colors * 5 % Words.COLORS.size()]
	bot.brain = Brain.new(bot, self)
	bot.hearts = fight.hearts
	add_child(bot)
	if is_colorful:
		bot.puppet.paint(bot.color, bot.color if randf() < 0.6 else Words.COLORS.pick_random())
	bots.append(bot)
	chatted.emit("", Color.WHITE, Words.pick(Words.JOINED) % bot.title)
	wants_sound.emit(&"join", -8.0, 1.0)
	changed.emit()
	return bot


func remove_bot(bot: Bot, lines: Array = Words.LEFT) -> void:
	if not is_instance_valid(bot) or bot.leaves_for_good:
		return
	chatted.emit("", Color.WHITE, Words.pick(lines) % bot.title)
	wants_sound.emit(&"leave", -8.0, 1.0)
	if bot == _held:
		let_go()
	bot.leave(true)
	changed.emit()


## Out through the ceiling, if there is any.
func kick_bot(bot: Bot) -> void:
	if not is_instance_valid(bot) or bot.leaves_for_good:
		return
	wanted = maxi(wanted - 1, 0)
	if bot.state in [Bot.Mode.AWAY, Bot.Mode.LEAVING, Bot.Mode.ARRIVING]:
		remove_bot(bot, Words.KICKED)
		return
	chatted.emit("", Color.WHITE, Words.pick(Words.KICKED) % bot.title)
	wants_sound.emit(&"boing", 0.0, 0.7)
	bot.hit(Vector3(randf_range(-6.0, 6.0), 34.0, randf_range(-6.0, 6.0)), 9.0, true)
	bot.say(Words.pick(Words.FLUNG))
	bot.leaves_for_good = true
	_later.append([1.5, bot, ""])
	changed.emit()


func _forget(bot: Bot) -> void:
	bots.erase(bot)
	_names.push_front(bot.title)
	bot.queue_free()
	changed.emit()


func run_time(bot: Bot) -> float:
	return bot.brain.clock

#endregion


#region Orders

func give_order(what: StringName) -> void:
	order = what
	order_left = {&"call": 9.0, &"scare": 5.0}.get(what, 1.0)
	match what:
		&"call":
			answer(Words.CALLED, 3)
		&"scare":
			answer(Words.SCARED, 4)
	for bot: Bot in bots:
		bot.think_in = randf() * 0.2


func _end_order() -> void:
	order = &""
	for bot: Bot in bots:
		bot.brain.start_over()


func drop_everybody() -> void:
	answer(Words.FLUNG, 3)
	for bot: Bot in _by_distance():
		bot.hit(Vector3(randf_range(-6.0, 6.0), randf_range(6.0, 13.0), randf_range(-6.0, 6.0)), 1.5)


func jump_everybody() -> void:
	answer(Words.JUMPED, 2)
	for bot: Bot in bots:
		if bot.state == Bot.Mode.WALK:
			bot.hop(randf_range(12.0, 15.0))
		elif bot.state == Bot.Mode.BALL:
			bot.velocity.y = 14.0


func _by_distance() -> Array[Bot]:
	var sorted: Array[Bot] = bots.duplicate()
	sorted.sort_custom(func(a: Bot, b: Bot) -> bool: return a.distance < b.distance)
	return sorted


func find_victim(hunter: Bot) -> Bot:
	var best: Bot
	var nearest: float = 22.0
	for bot: Bot in bots:
		if bot == hunter or not bot.is_up() or bot.kind == Kind.COPYCAT:
			continue
		var far: float = bot.global_position.distance_to(hunter.global_position) * randf_range(0.6, 1.4)
		if far < nearest and absf(bot.global_position.y - hunter.global_position.y) < 2.5:
			nearest = far
			best = bot
	return best


func is_playful(kind: int) -> bool:
	return kind in [Kind.EXPLORER, Kind.RUNNER, Kind.CHICKEN] and randf() < 0.5

#endregion


#region Ragdolls

func has_free_ragdoll(bot: Bot) -> bool:
	if bot.ragdoll:
		return true
	return not _free_ragdolls.is_empty() or _ragdolls.size() < max_ragdolls


func _build_ragdoll() -> bool:
	if not _player_scene:
		_player_scene = load(Floppy.PLAYER_SCENE) as PackedScene
	var doll: = Floppy.build(_player_scene) as Floppy
	if doll:
		_ragdolls.append(doll)
		_free_ragdolls.append(doll)
	if not doll or _ragdolls.size() >= max_ragdolls:
		_player_scene = null
	return doll != null


## Null if there are none left. Something important takes one from whoever is furthest away.
func borrow_ragdoll(bot: Bot, important: bool) -> Floppy:
	var doll: Floppy
	if not _free_ragdolls.is_empty():
		doll = _free_ragdolls.pop_back()
	elif _ragdolls.size() < max_ragdolls:
		if not _build_ragdoll():
			return null
		doll = _free_ragdolls.pop_back()
	elif important:
		var victim: Bot
		for other: Bot in bots:
			if other != bot and other.ragdoll and not other.is_held and (not victim or other.distance > victim.distance):
				victim = other
		if victim:
			victim.give_ragdoll_back()
			if not _free_ragdolls.is_empty():
				doll = _free_ragdolls.pop_back()
	if doll:
		doll.user = bot
	return doll


func return_ragdoll(doll: Floppy) -> void:
	if doll in _ragdolls and not doll in _free_ragdolls:
		_free_ragdolls.append(doll)

#endregion


#region Grabbing

## The fake player at that point of the screen, in the pixels of the world's viewport.
func find_at(point: Vector2, slop: float, reach: float = 16.0) -> Bot:
	if not is_instance_valid(_camera):
		return null
	var best: Bot
	var nearest: float = INF
	for bot: Bot in bots:
		if not bot.is_here() or bot.is_hidden or bot.distance > reach:
			continue
		var middle: Vector3 = bot.get_middle()
		if _camera.is_position_behind(middle):
			continue
		var at: Vector2 = _camera.unproject_position(middle)
		var tall: float = absf(_camera.unproject_position(middle + Vector3.UP * 0.9).y - at.y)
		var off: = Vector2(absf(point.x - at.x), absf(point.y - at.y))
		if off.x < maxf(tall * 0.45, slop) and off.y < maxf(tall, slop) and off.length() < nearest:
			nearest = off.length()
			best = bot
	return best


func poke(bot: Bot) -> void:
	bot.count(&"poked")
	say(bot, Words.pick(Words.POKED[bot.kind]))
	wants_sound.emit(&"pop", -3.0, randf_range(0.9, 1.3))
	if bot.kind == Kind.AFK:
		bot.hit(Vector3.UP * 2.0, 2.0, true)
	elif bot.state == Bot.Mode.WALK:
		bot.watching = me
		bot.hop(7.0)
	elif bot.state == Bot.Mode.BALL:
		bot.velocity.y += 8.0


func grab(bot: Bot, point: Vector2) -> void:
	let_go()
	if not is_instance_valid(_camera):
		return
	_held = bot
	_finger = point
	_held_far = (bot.get_middle() - _camera.global_position).dot(-_camera.global_basis.z)
	if _camera.projection == Camera3D.PROJECTION_PERSPECTIVE:
		_held_far = clampf(_held_far, 3.5, 14.0)
	bot.hold()
	bot.count(&"grabbed")
	say(bot, Words.pick(Words.GRABBED))
	wants_sound.emit(&"pop", 0.0, 0.8)


func move_finger(point: Vector2) -> void:
	_finger = point


func get_held() -> Bot:
	return _held if is_instance_valid(_held) else null


func let_go() -> void:
	if is_instance_valid(_held) and _held.is_held:
		_held.let_go()
		if _held.velocity.length() > 9.0:
			_held.count(&"thrown")
			say(_held, Words.pick(Words.FLUNG))
	_held = null


func _hold_on(delta: float) -> void:
	if not is_instance_valid(_held) or not is_instance_valid(_camera):
		return
	if not _held.is_here():
		let_go()
		return
	var place: Vector3 = _camera.project_position(_finger, _held_far)
	# Not through the floor, or a wall.
	var wall: Dictionary = ray(_eye_for(place), place)
	if wall:
		place = (wall["position"] as Vector3) + (wall["normal"] as Vector3) * 0.5
	_held.follow_finger(place, delta)

#endregion


#region Talking

## Says it above its head, and in the chat too with that chance.
func say(bot: Bot, text: String, chat: float = 1.0) -> void:
	if chattiness <= 0.0 or text.is_empty() or not is_instance_valid(bot):
		return
	bot.say(text)
	if randf() < chat:
		chatted.emit(bot.title, bot.color, text)


## A few of them say something, one after the other.
func answer(lines: Array, most: int) -> void:
	if chattiness <= 0.0 or not is_open:
		return
	var speakers: Array[Bot] = bots.filter(func(bot: Bot) -> bool: return bot.is_here() and bot.distance < 40.0)
	speakers.shuffle()
	var wait: float = 0.15
	var left: Array = lines.duplicate()
	left.shuffle()
	for i: int in mini(most, mini(speakers.size(), left.size())):
		_later.append([wait, speakers[i], left[i]])
		wait += randf_range(0.25, 0.9)


## Whatever somebody was about to say doesn't fit any more.
func forget_answers() -> void:
	_later.assign(_later.filter(func(entry: Array) -> bool: return (entry[2] as String).is_empty()))


func _chat(delta: float) -> void:
	for i: int in range(_later.size() - 1, -1, -1):
		_later[i][0] -= delta
		if _later[i][0] > 0.0:
			continue
		var entry: Array = _later[i]
		_later.remove_at(i)
		if not is_instance_valid(entry[1]):
			continue
		var bot: Bot = entry[1]
		if (entry[2] as String).is_empty():
			bot.leave(true)
		else:
			say(bot, entry[2])
	_chat_wait -= delta * chattiness
	if _chat_wait > 0.0 or order != &"":
		return
	_chat_wait = randf_range(4.0, 9.0)
	var near: Array[Bot] = bots.filter(func(bot: Bot) -> bool: return bot.is_here() and bot.distance < 40.0)
	if near.is_empty():
		return
	near.shuffle()
	if fight.is_on:
		say(near[0], Words.pick(Words.FIGHTING[near[0].kind]))
		return
	if near.size() > 1 and randf() < 0.3:
		var talk: Array = Words.TALKS.pick_random()
		say(near[0], talk[0])
		_later.append([randf_range(1.2, 2.4), near[1], talk[1]])
	else:
		say(near[0], Words.pick(Words.CHAT[near[0].kind]))

#endregion


#region Looking around

func ray(from: Vector3, to: Vector3) -> Dictionary:
	rays += 1
	_query.from = from
	_query.to = to
	return _space.intersect_ray(_query)


func is_clear(from: Vector3, to: Vector3) -> bool:
	return ray(from, to).is_empty()


func is_on_screen(at: Vector3) -> bool:
	return is_instance_valid(_camera) and _camera.is_position_in_frustum(at)


## Where the camera looks at that place from. A flat one, like in the gym, has no single point for that.
func _eye_for(at: Vector3) -> Vector3:
	if _camera.projection == Camera3D.PROJECTION_PERSPECTIVE:
		return _camera.global_position
	return _camera.project_ray_origin(_camera.unproject_position(at))


func _has_room(at: Vector3) -> bool:
	_room.transform = Transform3D(Basis.IDENTITY, at + Vector3.UP * 1.0)
	return _space.intersect_shape(_room, 1).is_empty()


## Somewhere to stand near the player, out of sight if possible.
func find_spot(least: float, most: float) -> Vector3:
	var visible_one: Vector3 = NOWHERE
	for attempt: int in 6:
		var at: Vector3
		if attempt == 0 and trail.size() > 8:
			# The player was there, so it is a good place.
			at = (trail[randi() % (trail.size() - 5)] as Array)[0]
			if at.distance_to(me) < least or at.distance_to(me) > most or not ray(at + Vector3.UP * 0.5, at + Vector3.DOWN * 0.6):
				continue
		else:
			var angle: float = randf() * TAU
			var from: Vector3 = me + Vector3(sin(angle), 0.0, cos(angle)) * randf_range(least, most) + Vector3.UP * randf_range(1.5, 7.0)
			var ground: Dictionary = ray(from, from + Vector3.DOWN * 16.0)
			if not ground or (ground["normal"] as Vector3).y < 0.8:
				continue
			at = ground["position"]
			# In the same room as the player, and not inside of something.
			if not is_clear(me + Vector3.UP * 1.6, at + Vector3.UP * 1.4):
				continue
		if not _has_room(at):
			continue
		if is_on_screen(at + Vector3.UP):
			visible_one = at
			continue
		return at
	return visible_one


## A place that a fake player could go to, the higher the better.
func find_goal(bot: Bot, least: float, most: float) -> Vector3:
	var best: Vector3 = NOWHERE
	var best_score: float = -INF
	var at: Vector3 = bot.global_position
	var home: Vector3 = Vector3(me.x - at.x, 0.0, me.z - at.z)
	for attempt: int in 4:
		var angle: float = randf() * TAU
		var way: = Vector3(sin(angle), 0.0, cos(angle))
		if home.length() > 28.0 and way.dot(home) < 0.0:
			way = -way
		var from: Vector3 = at + way * randf_range(least, most) + Vector3.UP * randf_range(2.0, 5.0)
		var ground: Dictionary = ray(from, from + Vector3.DOWN * 13.0)
		if not ground or (ground["normal"] as Vector3).y < 0.75:
			continue
		var place: Vector3 = ground["position"]
		var climb: float = place.y - at.y
		if not is_clear(at + Vector3.UP * maxf(climb + 1.5, 1.5), place + Vector3.UP * 1.3):
			continue
		var score: float = clampf(climb, -3.0, 4.0) + randf() * 3.0
		if score > best_score:
			best_score = score
			best = place
	return best if not best.is_finite() or not is_deadly(best + Vector3.UP * 1.5, best) else NOWHERE

#endregion
