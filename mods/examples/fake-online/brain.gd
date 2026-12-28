extends RefCounted
## Decides what a fake player wants. Every kind has its own way of being annoying. It only thinks a few
## times per second, and the body in bot.gd does the rest.

const Bot = preload("bot.gd")
const Words = preload("words.gd")
const Kind = Words.Kind

const NOWHERE: Vector3 = Vector3.INF
## Metres that a chicken wants between itself and the player, and where it stops running.
const SCARY: float = 10.0
const SAFE: float = 17.0
const RUN_STOPS: int = 6

var bot: Bot
var crowd: Node3D
## Where it is going.
var goal: Vector3 = NOWHERE
## Seconds that it stands around for.
var busy: float = 0.0
## The timer of a speedrun, or less than zero.
var clock: float = -1.0
## What it is up to, for the tests.
var mood: StringName = &""

var _age: float = 0.0
var _heading: Vector3 = Vector3.ZERO
var _crumb: int = -1
var _slot: float = randf() * TAU
var _next: float = randf_range(1.0, 3.0)
var _breath: float = 4.0
var _cornered: float = 0.0
var _stops: int = 0
var _victim: Bot
var _rest: float = 0.0
var _speech: float = 0.0
var _nearest: float = INF
var _behind: float = 0.0
## Seconds until a chicken is brave enough to hit the boss.
var _dare: float = randf_range(5.0, 10.0)


func _init(for_bot: Bot, of_crowd: Node3D) -> void:
	bot = for_bot
	crowd = of_crowd


## It is somewhere else now, so nothing it had in mind makes sense any more.
func start_over() -> void:
	goal = NOWHERE
	busy = randf_range(0.2, 1.0)
	clock = -1.0
	mood = &""
	_age = 0.0
	_crumb = -1
	_heading = Vector3.ZERO
	_stops = 0
	_victim = null
	_breath = 4.0
	_nearest = INF
	_behind = 0.0


func think(delta: float) -> void:
	_speech = maxf(_speech - delta, 0.0)
	_next -= delta
	if clock >= 0.0:
		clock += delta
	if bot.kind == Kind.COPYCAT:
		return
	if bot.is_out:
		_stand()
		return
	if bot.state == Bot.Mode.BALL:
		if crowd.fight.is_on and crowd.order == &"":
			_fight_as_ball(delta)
		else:
			_be_ball(delta)
		return
	bot.check_stuck(delta)
	if not bot.is_up():
		return
	if crowd.order != &"" and _obey(delta):
		return
	if crowd.fight.is_on:
		_fight(delta)
		return
	if crowd.fight.cheer_left > 0.0:
		_celebrate(delta)
		return
	match bot.kind:
		Kind.EXPLORER:
			_explore(delta)
		Kind.FAN:
			_follow(delta)
		Kind.FLOPPY:
			_flop_about(delta)
		Kind.CHICKEN:
			_be_chicken(delta)
		Kind.PUSHER:
			_shove(delta)
		Kind.AFK:
			_be_away(delta)
		Kind.RUNNER:
			_speedrun(delta)
		_:
			_explore(delta)


func _stand() -> void:
	bot.want = Vector3.ZERO


func _speak(lines: Array, chance: float = 1.0) -> void:
	if _speech > 0.0 or randf() > chance:
		return
	_speech = 4.0
	crowd.say(bot, Words.pick(lines))


func _flat(way: Vector3) -> Vector3:
	return Vector3(way.x, 0.0, way.z)


#region What all of them do when told

func _obey(delta: float) -> bool:
	match crowd.order:
		&"call":
			if bot.kind == Kind.AFK and _slot > 2.0:
				return false
			mood = &"called"
			if _get_to_player(delta, 2.4, 12.5):
				bot.watching = crowd.me
			return true
		&"scare":
			mood = &"scared"
			_run_away(12.0)
			return true
	return false

#endregion


#region Exploring

func _explore(delta: float) -> void:
	if busy > 0.0:
		busy -= delta
		_stand()
		return
	if not goal.is_finite():
		goal = crowd.find_goal(bot, 5.0, 16.0)
		_age = 0.0
		bot.pace = randf_range(8.0, 11.0)
		if not goal.is_finite():
			busy = 0.4
			return
	mood = &"exploring"
	_age += delta
	var there: bool = bot.go_to(goal, bot.pace)
	if there or _age > 7.0 or bot.stuck > 1.5 or bot.misses > 1:
		if there:
			bot.count(&"explored")
		goal = NOWHERE
		_be_silly()
	elif _next < 0.0 and bot.want.length() > 0.5:
		_next = randf_range(0.8, 3.5)
		bot.hop(randf_range(7.0, 13.0))


## A little break in between, like somebody who doesn't know where to go.
func _be_silly() -> void:
	bot.watching = NOWHERE
	mood = &"silly"
	busy = randf_range(0.3, 1.8)
	_speak(Words.CHAT[bot.kind], 0.1)
	match randi() % 6:
		0, 1:
			bot.hop(randf_range(8.0, 14.0))
		2:
			# Looks down over the edge, and forgets to stop.
			bot.hit(bot.want * 4.0 + Vector3(randf_range(-4.0, 4.0), 5.0, randf_range(-4.0, 4.0)), 1.0)
		3:
			bot.facing += PI
			busy = 0.3
		_:
			busy = 0.05

#endregion


#region Following

## Gets there, and then stays around. True while it is close enough.
func _get_to_player(delta: float, room: float, speed: float) -> bool:
	var me: Vector3 = crowd.me
	var at: Vector3 = bot.global_position
	var offset: Vector3 = me - at
	var far: float = _flat(offset).length()
	if far < room + 1.0 and absf(offset.y) < 1.6:
		_crumb = -1
		_nearest = INF
		bot.pace = speed
		if far < room - 1.0:
			# Makes some room again.
			bot.head_for(-offset)
			bot.want *= 0.4
		else:
			_stand()
		return true
	if offset.length() < _nearest - 1.0:
		_nearest = offset.length()
		_behind = 0.0
	else:
		_behind += delta
		if _behind > 8.0:
			# There is no way, so it takes the one that nobody sees.
			crowd.bring_back(bot)
			_behind = 0.0
			return false
	# Everybody gets a place of their own around the player.
	var place: Vector3 = me + Vector3(sin(_slot), 0.0, cos(_slot)) * room * 0.9
	if absf(offset.y) < 1.5 and far < 18.0 and crowd.is_clear(at + Vector3.UP * 1.4, me + Vector3.UP * 1.4):
		_crumb = -1
		bot.go_to(place if far < room * 3.0 else me, speed if far > room * 2.0 else minf(speed, 8.0))
		if bot.want.length() > 0.1 or bot.state == Bot.Mode.AIR:
			return false
	_follow_trail(delta, speed)
	return false


## Goes exactly where the player went, jumps included.
func _follow_trail(delta: float, speed: float) -> void:
	var trail: Array = crowd.trail
	if trail.is_empty():
		bot.go_to(crowd.me, speed)
		return
	var first: int = crowd.trail_start
	var at: Vector3 = bot.global_position
	if _crumb < first or _crumb >= first + trail.size():
		_crumb = first
		var best: float = INF
		for i: int in trail.size():
			# The later one of two that are equally near.
			var far: float = at.distance_squared_to(trail[i][0]) - i * 0.05
			if far < best:
				best = far
				_crumb = first + i
	var crumb: Array = trail[_crumb - first]
	var place: Vector3 = crumb[0]
	if bot.state == Bot.Mode.WALK and crumb[1] and at.distance_to(place) > 2.0 and at.distance_to(place) < 16.0:
		if bot.leap_to(place):
			return
	if bot.go_to(place, speed, 1.0):
		if _crumb < first + trail.size() - 1:
			_crumb += 1
			bot.go_to(trail[_crumb - first][0], speed, 1.0)
	elif bot.stuck > 0.9 and _crumb < first + trail.size() - 1:
		_crumb += 1
	_age += delta


func _follow(delta: float) -> void:
	mood = &"following"
	if not _get_to_player(delta, 2.2 + 0.8 * sin(_slot * 3.0), 11.5):
		busy = 0.4
		return
	bot.watching = crowd.me
	busy -= delta
	if busy > 0.0:
		return
	busy = randf_range(1.2, 3.5)
	match randi() % 6:
		0:
			_speak(Words.CHAT[bot.kind], 0.6)
		1:
			bot.hop(randf_range(6.0, 10.0))
		2:
			_slot += randf_range(1.0, 2.0)

#endregion


#region Falling over

func _flop_about(delta: float) -> void:
	busy -= delta
	mood = &"wobbling"
	# This comes before walking: between small platforms every step is a jump, and it would never fall over.
	# When it is in the air for too long it does so there.
	if busy <= 0.0 and (bot.state == Bot.Mode.WALK or busy < -0.6) and crowd.has_free_ragdoll(bot):
		busy = randf_range(0.4, 1.3)
		goal = NOWHERE
		var way: Vector3 = bot.want if bot.want.length() > 0.1 else Vector3(randf_range(-1.0, 1.0), 0.0, randf_range(-1.0, 1.0))
		if bot.distance > 18.0:
			way = (crowd.me - bot.global_position).normalized()
		bot.hit(way * randf_range(3.0, 10.0) + Vector3.UP * randf_range(3.0, 11.0), randf_range(0.6, 2.4))
		_speak(Words.CHAT[bot.kind], 0.2)
		return
	if not goal.is_finite():
		goal = crowd.find_goal(bot, 3.0, 9.0)
	if goal.is_finite() and bot.go_to(goal, 5.5):
		goal = NOWHERE

#endregion


#region Running away

func _be_chicken(delta: float) -> void:
	var away: Vector3 = bot.global_position - crowd.me
	var far: float = away.length()
	if mood == &"fleeing":
		if far > SAFE:
			mood = &"safe"
			busy = 0.0
		else:
			_breath -= delta
			if _breath < -1.6:
				_breath = randf_range(3.0, 5.0)
			elif _breath < 0.0 and _breath + delta >= 0.0:
				_speak(Words.PUFFED, 0.6)
			_run_away(11.8 if _breath > 0.0 else 7.0)
			return
	if far < SCARY:
		mood = &"fleeing"
		bot.count(&"fled")
		_speak(Words.CHAT[bot.kind], 0.5)
		_run_away(11.8)
		return
	bot.watching = crowd.me
	busy -= delta
	if far > SAFE + 8.0:
		# Lonely now.
		mood = &"sneaking"
		_get_to_player(delta, SAFE - 3.0, 9.0)
		return
	mood = &"safe"
	_stand()
	if busy <= 0.0:
		busy = randf_range(1.0, 2.5)
		if randf() < 0.3:
			bot.hop(7.0)


func _run_away(speed: float, from: Vector3 = crowd.me) -> void:
	bot.watching = NOWHERE
	bot.pace = speed
	if bot.state != Bot.Mode.WALK:
		return
	var offset: Vector3 = _flat(bot.global_position - from)
	var away: Vector3 = offset.normalized() if offset.length() > 0.1 else Vector3(sin(_slot), 0.0, cos(_slot))
	if _heading.dot(away) < 0.25:
		_heading = away.rotated(Vector3.UP, randf_range(-0.5, 0.5))
	if bot.head_for(_heading, offset.length() < 5.0):
		_heading = bot.want
		if bot.stuck > 0.3:
			_heading = _heading.rotated(Vector3.UP, 1.5 if randf() < 0.5 else -1.5)
		if _heading.dot(away) > 0.0 or offset.length() > 6.0:
			_cornered = 0.0
			return
	_cornered += 1.0
	if _cornered >= 2.0 and offset.length() < 7.0:
		# With its back to the wall, the only way out is over the player's head.
		_cornered = 0.0
		for far: float in [6.0, 4.5, 8.0]:
			var over: Vector3 = from - away * far + Vector3.UP * 2.5
			var ground: Dictionary = crowd.ray(over, over + Vector3.DOWN * 5.0)
			if ground and bot.leap_to(ground["position"]):
				_heading = -away
				bot.count(&"leapt_over")
				return
	_heading = away.rotated(Vector3.UP, randf_range(-1.6, 1.6))

#endregion


#region Pushing

func _shove(delta: float) -> void:
	if _rest > 0.0:
		_rest -= delta
		if _rest > 2.0:
			_run_away(10.0)
		else:
			_stand()
			bot.watching = crowd.me
		mood = &"laughing"
		return
	mood = &"hunting"
	_age += delta
	var wants_me: bool = _victim == null
	if goal == NOWHERE or _age > 9.0:
		# Somebody new. The player is just one of them.
		_age = 0.0
		_victim = crowd.find_victim(bot) if randf() < 0.65 or not crowd.can_be_pushed else null
		wants_me = _victim == null
		goal = Vector3.ZERO
		if wants_me and not crowd.can_be_pushed:
			goal = NOWHERE
			_explore(delta)
			return
	if not wants_me and (not is_instance_valid(_victim) or not _victim.is_up()):
		goal = NOWHERE
		return
	var place: Vector3 = crowd.me if wants_me else _victim.global_position
	var offset: Vector3 = place - bot.global_position
	if _flat(offset).length() < 1.35 and absf(offset.y) < 1.2:
		var way: Vector3 = _flat(offset).normalized()
		if wants_me:
			crowd.push_player(way)
		else:
			_victim.hit(way * 9.0 + Vector3.UP * 4.0, 1.0, true)
			crowd.say(_victim, Words.pick(Words.BUMPED))
		bot.count(&"shoved_player" if wants_me else &"shoved")
		_speak(Words.CHAT[bot.kind], 0.7)
		_rest = randf_range(3.5, 6.0)
		goal = NOWHERE
		return
	if wants_me:
		if _flat(offset).length() > 6.0 or absf(offset.y) > 1.5:
			_get_to_player(delta, 1.0, 11.0)
		else:
			bot.go_to(place, 11.0, 0.3)
	else:
		bot.go_to(place, 11.0, 0.3)
		if bot.stuck > 1.0:
			goal = NOWHERE

#endregion


#region Not being there

func _be_away(delta: float) -> void:
	_stand()
	busy -= delta
	mood = &"afk"
	if busy > 0.0:
		return
	busy = randf_range(5.0, 12.0)
	bot.watching = NOWHERE
	_speak(Words.CHAT[bot.kind], 0.5)

#endregion


#region Being fast

func _speedrun(delta: float) -> void:
	if busy > 0.0:
		busy -= delta
		_stand()
		return
	if clock < 0.0:
		clock = 0.0
		_stops = 0
	mood = &"running"
	if not goal.is_finite():
		goal = crowd.find_goal(bot, 10.0, 24.0)
		_age = 0.0
		if not goal.is_finite():
			busy = 0.3
			return
	_age += delta
	var there: bool = bot.go_to(goal, 16.0, 1.6)
	if there or _age > 6.0 or bot.stuck > 1.2 or bot.misses > 1:
		goal = NOWHERE
		_stops += int(there)
		if there:
			bot.count(&"checkpoint")
		if _stops >= RUN_STOPS:
			var result: String = "%d:%05.2f" % [int(clock) / 60, fmod(clock, 60.0)]
			crowd.say(bot, Words.pick(Words.FINISHED) % result)
			bot.count(&"finished")
			_stops = 0
			clock = -1.0
			busy = 3.0
			bot.watching = crowd.me
	elif _next < 0.0 and bot.want.length() > 0.5:
		_next = randf_range(0.5, 1.4)
		bot.hop(9.0)

#endregion


#region Fighting the boss

func _fight(delta: float) -> void:
	mood = &"fighting"
	_dare -= delta
	match bot.kind:
		Kind.AFK:
			_be_away(delta)
		Kind.CHICKEN:
			_fight_as_chicken(delta)
		Kind.PUSHER:
			# Starts from far away, and doesn't stop.
			_go_for_it(delta, 14.0, 4.5, 8.0)
		Kind.RUNNER:
			# Laps around it, with a jump into it now and then.
			_slot += delta * 1.1
			_go_for_it(delta, 16.0, 8.5, 6.5)
		Kind.FLOPPY:
			_go_for_it(delta, 9.0, 7.0, 4.5, true)
		Kind.FAN:
			_go_for_it(delta, 11.5, 7.0, 4.5)
		_:
			_go_for_it(delta, 11.0, 7.5, 5.0)


## Waits in a ring of [param room] around the boss, and jumps into it from up to [param reach] away.
func _go_for_it(delta: float, speed: float, reach: float, room: float, as_ragdoll: bool = false) -> void:
	var fight: RefCounted = crowd.fight
	var at: Vector3 = bot.global_position
	var target: Vector3 = fight.get_target(bot.get_middle())
	var far: float = _flat(target - at).length()
	bot.watching = fight.ground
	if bot.state != Bot.Mode.WALK:
		return
	if bot.strike_wait <= 0.0 and fight.is_open(target):
		if far < reach and fight.may_strike() and bot.strike_at(target, fight.speed, as_ragdoll):
			fight.note_strike(bot)
			_dare = randf_range(7.0, 14.0)
			return
		if reach < room and far >= reach:
			bot.go_to(fight.ground, speed, 1.0)
			return
	var from_me: Vector3 = _flat(at - crowd.me)
	if from_me.length() < 2.5 and absf(at.y - crowd.me.y) < 2.0:
		bot.pace = speed
		bot.head_for(from_me if from_me.length() > 0.2 else Vector3(sin(_slot), 0.0, cos(_slot)))
		return
	var place: Vector3 = fight.get_ring_place(_slot, room + 2.0 * absf(sin(_slot * 5.0)))
	if not bot.go_to(place, speed, 1.4):
		return
	busy -= delta
	if busy <= 0.0:
		# Can't wait, or can't reach it.
		busy = randf_range(0.6, 2.2)
		bot.hop(randf_range(6.0, 10.0) if fight.is_stuck else randf_range(7.0, 13.0))


## Mostly somewhere else. But every now and then it is brave for a moment.
func _fight_as_chicken(delta: float) -> void:
	var fight: RefCounted = crowd.fight
	if _dare <= 0.0:
		_go_for_it(delta, 11.8, 7.0, 5.0)
		if _dare < -8.0:
			_dare = randf_range(5.0, 10.0)
		return
	var far: float = _flat(bot.global_position - fight.ground).length()
	bot.watching = fight.ground
	if far < 11.0:
		mood = &"fleeing"
		_run_away(11.8, fight.ground)
		_speak(Words.FIGHTING[bot.kind], 0.03)
	elif bot.distance < 3.0:
		_run_away(9.0)
	else:
		_stand()
		busy -= delta
		if busy <= 0.0:
			busy = randf_range(1.0, 2.5)
			bot.hop(7.0)


func _fight_as_ball(_delta: float) -> void:
	mood = &"fighting"
	var fight: RefCounted = crowd.fight
	var target: Vector3 = fight.get_target(bot.get_middle())
	var is_ready: bool = bot.strike_wait <= 0.0 and fight.is_open(target)
	var far: float = _flat(target - bot.global_position).length()
	if is_ready and far < 6.0 and fight.may_strike() and bot.strike_at(target, fight.speed):
		fight.note_strike(bot)
		return
	bot.pace = 15.0
	var place: Vector3 = fight.ground if is_ready else fight.get_ring_place(_slot, 6.0)
	var way: Vector3 = _flat(place - bot.global_position)
	var from_me: Vector3 = _flat(bot.global_position - crowd.me)
	if from_me.length() < 2.5:
		way = from_me
	bot.want = way.normalized() if way.length() > 1.5 else Vector3.ZERO


## They won, so nobody can stand still for a moment.
func _celebrate(delta: float) -> void:
	mood = &"celebrating"
	_stand()
	bot.watching = crowd.me
	busy -= delta
	if busy <= 0.0 and bot.kind != Kind.AFK:
		busy = randf_range(0.1, 0.6)
		bot.hop(randf_range(7.0, 12.0))

#endregion


#region Being round

func _be_ball(delta: float) -> void:
	mood = &"rolling"
	_age += delta
	if crowd.order == &"call" or crowd.order == &"scare":
		var way: Vector3 = _flat(crowd.me - bot.global_position)
		bot.pace = 14.0
		bot.want = way.normalized() * (1.0 if crowd.order == &"call" else -1.0) if way.length() > 2.5 or crowd.order == &"scare" else Vector3.ZERO
	else:
		if not goal.is_finite() or _age > 5.0:
			goal = crowd.find_goal(bot, 6.0, 18.0)
			_age = 0.0
			bot.pace = randf_range(6.0, 14.0)
		if goal.is_finite():
			var way: Vector3 = _flat(goal - bot.global_position)
			if way.length() < 1.5:
				goal = NOWHERE
				bot.count(&"explored")
			bot.want = way.normalized()
	# It can't swim, so it doesn't go over an edge on purpose.
	if bot.is_ball_on_floor():
		var fast: Vector3 = _flat(bot.velocity)
		var from: Vector3 = bot.global_position + fast * 0.45 + Vector3.UP * 0.6
		if fast.length() > 1.0 and not crowd.ray(from, from + Vector3.DOWN * 8.0):
			bot.want = -fast.normalized()
			bot.velocity -= fast * minf(delta * 6.0, 0.8)
			goal = NOWHERE
		if _next < 0.0:
			_next = randf_range(1.0, 4.0)
			bot.velocity.y += randf_range(5.0, 13.0)
			bot.count(&"jump")

#endregion
