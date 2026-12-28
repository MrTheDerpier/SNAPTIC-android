extends RefCounted
## The fight against the giant cursor of the mod Cursor Boss, if that is there too. Watches the boss, tells the
## fake players where it is and when to go for it, and knocks them over when one of its attacks gets them.
## Nothing in here changes the boss, except for its own hurt(). What is only read is looked up by name, so
## another version of that mod can't break anything: then there is just less to react to.

const Bot = preload("bot.gd")
const Words = preload("words.gd")
const Kind = Words.Kind

const OUT_SECONDS: float = 1.5
## After losing a heart nobody loses another one for this long.
const MERCY_SECONDS: float = 6.0
const NEEDED: Array[StringName] = [&"can_be_hurt", &"get_body_line", &"hurt"]
## The part of its health that all of them together take per second, no matter how many there are.
const SHARE_PER_SECOND: float = 1.0 / 200.0
## Blocks of health they can save up at most while nobody hits.
const SAVED: float = 0.1
const LEAST_HIT: float = 0.02
## So little that it doesn't matter, but the boss still flinches. For when they took enough already.
const TICKLE: float = 0.0005
## Any hit takes a whole block while it is stuck. That is the player's chance, so they only go for it if the
## player hasn't for this long, and not again for a while.
const FAIR_SECONDS: float = 3.2
const BLOCK_EVERY: float = 45.0
## The last bit is the player's too, unless nothing happens for this long.
const LAST_BIT: float = 0.05
const LAST_SECONDS: float = 25.0
const TOUCH: float = 1.75
const MOST_STRIKERS: int = 5
const STRIKE_GAP: float = 0.2
const ROOM_FOR_PLAYER: float = 4.0
const CHEER_SECONDS: float = 4.0
## How often each kind jumps over a wave in time.
const REFLEXES: Dictionary[int, float] = {
	Kind.EXPLORER: 0.85, Kind.FAN: 0.85, Kind.FLOPPY: 0.4, Kind.CHICKEN: 0.9, Kind.MARBLE: 0.75, Kind.PUSHER: 0.7, 
	Kind.AFK: 0.0, Kind.RUNNER: 0.95, 
}
const STRENGTH: Dictionary[int, float] = {Kind.CHICKEN: 0.035}

## Gives the boss, or null while there is no fight. Without it nobody helps.
var finder: Callable
var strength: float = 1.0
## How many hits everybody can take in one fight. Zero is endless.
var hearts: int = 5

var is_on: bool = false
## The middle line of its body, how fast it goes, and the floor below it.
var from: Vector3 = Vector3.ZERO
var to: Vector3 = Vector3.ZERO
var speed: Vector3 = Vector3.ZERO
var ground: Vector3 = Vector3.ZERO
var is_stuck: bool = false
var cheer_left: float = 0.0
## Everything they did, for the tests.
var counts: Dictionary[StringName, float] = {}

var _crowd: Node3D
var _boss: Node3D
var _acts: Dictionary = {}
var _constants: Dictionary = {}
var _act: StringName = &""
var _look_in: float = 0.0
var _saved: float = 0.0
var _stuck_for: float = 0.0
var _since_block: float = 0.0
var _last_for: float = 0.0
var _gap: float = 0.0
var _hush: float = 0.0
var _greet_in: float = 0.0
var _has_middle: bool = false
var _was_cut: bool = false
var _radii: Array[float] = []
## A number for every wave there was, to know who has met it.
var _wave_ids: Array[int] = []
var _next_wave: int = 0
var _landed: Array[bool] = []
## Who has no hearts left, and how long until they are gone: [bot, seconds].
var _leaving: Array[Array] = []


func _init(of_crowd: Node3D) -> void:
	_crowd = of_crowd


func _count(what: StringName, amount: float = 1.0) -> void:
	counts[what] = counts.get(what, 0.0) + amount


#region Every step

func step(delta: float) -> void:
	cheer_left = maxf(cheer_left - delta, 0.0)
	if not finder.is_valid():
		return
	if not is_on:
		_look_in -= delta
		if _look_in > 0.0:
			return
		_look_in = 0.25
		var found: Variant = finder.call()
		if is_instance_valid(found) and found is Node3D and NEEDED.all(found.has_method):
			_begin(found)
		return
	if not is_instance_valid(_boss) or finder.call() != _boss:
		_end()
		return
	_watch(delta)
	if not is_on:
		return
	_send_out(delta)
	_check_waves()
	_check_selection()
	_check_files()
	_check_touches()


func _begin(boss: Node3D) -> void:
	is_on = true
	_boss = boss
	var script: Script = boss.get_script() as Script
	_constants = script.get_script_constant_map() if script else {}
	var acts: Variant = _constants.get("Act")
	_acts = acts if acts is Dictionary else {}
	_saved = 0.0
	_since_block = 0.0
	_stuck_for = 0.0
	_last_for = 0.0
	_has_middle = false
	speed = Vector3.ZERO
	cheer_left = 0.0
	_was_cut = true
	_radii.clear()
	_wave_ids.clear()
	_landed.clear()
	# They only get there after the player.
	_greet_in = 2.5
	counts.clear()
	for bot: Bot in _crowd.bots:
		bot.brain.start_over()
		bot.strike_wait = randf_range(1.0, 4.0)
		bot.hearts = hearts
		bot.mercy = 0.0
		bot.is_out = false


func _end() -> void:
	var is_won: bool = false
	var is_lost: bool = false
	if is_instance_valid(_boss):
		is_won = _number(&"health", 1.0) <= 0.0
		is_lost = not is_won and _number(&"lives", 1.0) == 0.0
	is_on = false
	is_stuck = false
	_boss = null
	_act = &""
	_leaving.clear()
	_crowd.forget_answers()
	var returning: int = 0
	for bot: Bot in _crowd.bots:
		bot.brain.start_over()
		bot.strike_left = 0.0
		bot.waves_met.clear()
		# Everybody is welcome again.
		returning += int(bot.is_out)
		bot.is_out = false
	if is_won:
		cheer_left = CHEER_SECONDS
		_crowd.answer(Words.FIGHT_WON, 4)
	elif is_lost:
		_crowd.answer(Words.FIGHT_LOST, 3)
	elif returning > 0:
		_crowd.answer(Words.BACK, 1)


func _watch(delta: float) -> void:
	var line: PackedVector3Array = _boss.call(&"get_body_line")
	if line.size() < 2:
		_end()
		return
	var before: Vector3 = (from + to) * 0.5
	from = line[0]
	to = line[1]
	var middle: Vector3 = (from + to) * 0.5
	if _has_middle:
		speed = speed.lerp(((middle - before) / maxf(delta, 0.001)).limit_length(40.0), 0.35)
	_has_middle = true
	_act = _read_act()
	is_stuck = _act == &"BUSY"
	_stuck_for = _stuck_for + delta if is_stuck else 0.0
	_since_block += delta
	_gap = maxf(_gap - delta, 0.0)
	_hush = maxf(_hush - delta, 0.0)
	var most: float = maxf(_number(&"max_health", 5.0), 1.0)
	_saved = minf(_saved + most * SHARE_PER_SECOND * strength * delta, SAVED)
	if _is_last_block() and _number(&"damage", 0.0) > 1.0 - LAST_BIT * 2.0:
		_last_for += delta
	var low: Vector3 = from if from.y < to.y else to
	var hit: Dictionary = _crowd.ray(low + Vector3.UP * 0.8, low + Vector3.DOWN * 25.0)
	ground = hit["position"] if hit else Vector3(low.x, _crowd.me.y, low.z)
	if _greet_in > 0.0:
		_greet_in -= delta
		if _greet_in <= 0.0:
			_crowd.answer(Words.FIGHT_START, 3)
	if is_stuck and _stuck_for - delta <= 0.0:
		_crowd.answer(Words.FIGHT_STUCK, 2)
		_hush = 2.0


func _read_act() -> StringName:
	var key: Variant = _acts.find_key(_boss.get(&"act"))
	return StringName(key) if key != null else &""


## Something the boss has in its script. It may have another name one day.
func _number(key: StringName, otherwise: float) -> float:
	var value: Variant = _boss.get(key)
	return float(value) if value is int or value is float else otherwise


func _constant(key: String, otherwise: float) -> float:
	var value: Variant = _constants.get(key)
	return float(value) if value is int or value is float else otherwise


func _list(key: StringName) -> Array:
	var value: Variant = _boss.get(key)
	return value if value is Array else []

#endregion


#region Going for it

## The place on its body that is the easiest to get to.
func get_target(at: Vector3) -> Vector3:
	return Geometry3D.get_closest_point_to_segment(at, from, to)


## Whether somebody should jump into it right now.
func is_open(target: Vector3) -> bool:
	if not _crowd.is_player_free() or _act == &"ENTER":
		return false
	if is_stuck:
		return _may_take_block()
	# Not on top of the player.
	return _flat(target - _crowd.me).length() > 3.0


func may_strike() -> bool:
	if _gap > 0.0:
		return false
	var strikers: int = 0
	for bot: Bot in _crowd.bots:
		strikers += int(bot.strike_left > 0.0)
	return strikers < (2 if is_stuck else MOST_STRIKERS)


func note_strike(bot: Bot) -> void:
	_gap = STRIKE_GAP
	bot.count(&"strike")
	_count(&"strikes")
	_say(bot, Words.STRIKING, 0.3)


## Where to wait for the next chance. Around the boss, but never between the camera and what the player has to
## see, and with some room for the player. [param slot] is an angle, so that everybody has their own place.
func get_ring_place(slot: float, away: float) -> Vector3:
	var back: Vector3 = _crowd.get_way_to_camera()
	var part: float = fposmod(slot, PI) / PI
	var angle: float = lerpf(0.95, PI, part) * (1.0 if fposmod(slot, TAU) < PI else -1.0)
	var way: Vector3 = back.rotated(Vector3.UP, angle)
	var place: Vector3 = ground + way * away
	var room: Vector3 = _flat(place - _crowd.me)
	if room.length() < ROOM_FOR_PLAYER:
		place += (room.normalized() if room.length() > 0.2 else way) * (ROOM_FOR_PLAYER - room.length())
	var chest: Vector3 = ground + Vector3.UP
	var wall: Dictionary = _crowd.ray(chest, Vector3(place.x, chest.y, place.z))
	if wall:
		var short: Vector3 = _flat((wall["position"] as Vector3) - ground)
		place = ground + short.normalized() * maxf(short.length() - 1.0, 0.0)
	return Vector3(place.x, ground.y, place.z)


func _is_last_block() -> bool:
	return _number(&"health", 5.0) <= 1.0


func _may_take_block() -> bool:
	if _stuck_for < FAIR_SECONDS or _since_block < BLOCK_EVERY / maxf(strength, 0.1):
		return false
	if _is_last_block() and _last_for < LAST_SECONDS:
		return false
	# Somebody who is on the way to it should get there first.
	var way: Vector3 = _flat(ground - _crowd.me)
	return way.length() > 14.0 or _flat(_crowd.my_velocity).dot(way.normalized()) < 2.5


## Takes what they are allowed to take right now, which can be nothing.
func _hurt_boss(bot: Bot, at: Vector3) -> void:
	if not _boss.call(&"can_be_hurt"):
		return
	# Somebody else may have hit it a moment ago.
	_act = _read_act()
	is_stuck = _act == &"BUSY"
	if is_stuck or _act == &"":
		# Without knowing what it does, any hit could be a whole block.
		if (is_stuck and _may_take_block()) or (not is_stuck and _since_block >= BLOCK_EVERY and not _is_last_block()):
			_since_block = 0.0
			if _boss.call(&"hurt", 0.05, at):
				_count(&"blocks")
		return
	var amount: float = minf(STRENGTH.get(bot.kind, 0.05), _saved)
	if _is_last_block() and _last_for < LAST_SECONDS:
		amount = minf(amount, 1.0 - LAST_BIT - _number(&"damage", 0.0))
	if amount < LEAST_HIT:
		if _number(&"damage", 0.0) < 0.98 and _boss.call(&"hurt", TICKLE, at):
			_count(&"tickles")
		return
	if _boss.call(&"hurt", amount, at):
		_saved -= amount
		_count(&"hits")
		_count(&"damage", amount)


func _check_touches() -> void:
	var is_ramming: bool = _act == &"LUNGE"
	for bot: Bot in _crowd.bots:
		if not bot.is_here() or bot.is_held or bot.is_out or bot.state == Bot.Mode.ARRIVING:
			continue
		var at: Vector3 = bot.get_middle()
		var near: Vector3 = get_target(at)
		if at.distance_squared_to(near) > TOUCH * TOUCH:
			continue
		# A copycat hits what the player hit.
		if bot.strike_left > 0.0 or bot.state == Bot.Mode.COPY and bot.strike_wait <= 0.0 and bot.velocity.length() > 4.0:
			_strike(bot, at, near)
		elif is_ramming:
			_knock(bot, _flat(speed).limit_length(14.0) + Vector3.UP * 7.0, &"rammed")
		if not is_on or not is_instance_valid(_boss):
			return


## It got there, and bounces off.
func _strike(bot: Bot, at: Vector3, near: Vector3) -> void:
	bot.strike_left = 0.0
	bot.strike_wait = randf_range(1.8, 3.6)
	bot.hurt_wait = 0.5
	bot.count(&"landed_hit")
	_count(&"touches")
	var away: Vector3 = _flat(at - near)
	away = away.normalized() if away.length() > 0.1 else -_flat(bot.velocity).normalized()
	if away.length() < 0.5:
		away = Vector3.RIGHT
	# Not into the player.
	var to_me: Vector3 = _flat(_crowd.me - at)
	if to_me.length() < 9.0 and away.dot(to_me.normalized()) > 0.2:
		var side: Vector3 = to_me.normalized().cross(Vector3.UP)
		away = side if side.dot(away) > 0.0 else -side
	var push: Vector3 = away * randf_range(6.0, 9.0) + Vector3.UP * randf_range(5.0, 8.0)
	if bot.state == Bot.Mode.FLOPPY:
		# Ragdolls keep the speed they have.
		push -= bot.velocity
	_throw(bot, push)
	_crowd.wants_sound.emit(&"bonk", -7.0, randf_range(1.0, 1.4))
	_hurt_boss(bot, at)


func _throw(bot: Bot, push: Vector3) -> void:
	if bot.state == Bot.Mode.BALL:
		bot.velocity = push * 1.2
	elif not bot.hit(push, 0.7):
		bot.toss(push)

#endregion


#region Being hit

func _knock(bot: Bot, push: Vector3, why: StringName) -> void:
	if bot.hurt_wait > 0.0 or bot.is_held or bot.is_out or not bot.is_here() or bot.state == Bot.Mode.ARRIVING:
		return
	bot.hurt_wait = 2.0
	bot.strike_left = 0.0
	bot.strike_wait = maxf(bot.strike_wait, randf_range(1.5, 3.0))
	bot.count(why)
	_count(why)
	if hearts > 0 and bot.mercy <= 0.0:
		bot.mercy = MERCY_SECONDS
		bot.hearts -= 1
		if bot.hearts <= 0:
			_knock_out(bot, push)
			return
	_throw(bot, push)
	_say(bot, Words.FIGHT_OUCH, 0.35)


## That was the last heart. It falls over like always, but doesn't get up again.
func _knock_out(bot: Bot, push: Vector3) -> void:
	bot.is_out = true
	bot.count(&"out")
	_count(&"out")
	if not bot.hit(push, OUT_SECONDS * 3.0, true):
		bot.toss(push)
	_leaving.append([bot, OUT_SECONDS])
	_crowd.chatted.emit("", Color.WHITE, Words.pick(Words.OUT) % bot.title)
	_crowd.wants_sound.emit(&"leave", -8.0, 0.8)


func _send_out(delta: float) -> void:
	for i: int in range(_leaving.size() - 1, -1, -1):
		_leaving[i][1] -= delta
		if _leaving[i][1] > 0.0:
			continue
		var bot: Variant = _leaving[i][0]
		_leaving.remove_at(i)
		if is_instance_valid(bot):
			bot.leave()


## The same places and sizes as for the player.
func _check_waves() -> void:
	var waves: Array = _list(&"_waves")
	var tall: float = _constant("WAVE_HEIGHT", 0.8)
	while _radii.size() < waves.size():
		_radii.append(-1.0)
		_wave_ids.append(0)
	for i: int in waves.size():
		var radius: Variant = waves[i].get(&"radius")
		var center: Variant = waves[i].get(&"center")
		if not radius is float or not center is Vector3:
			continue
		var is_new: bool = radius >= 0.0 and (_radii[i] < 0.0 or radius < _radii[i])
		_radii[i] = radius
		if radius < 0.0:
			continue
		if is_new:
			_next_wave += 1
			_wave_ids[i] = _next_wave
			_check_click(center)
		for bot: Bot in _crowd.bots:
			if bot.is_here():
				_check_wave(bot, _wave_ids[i], center, radius, tall)


func _check_click(center: Vector3) -> void:
	var wide: float = _constant("CLICK_RADIUS", 2.3)
	for bot: Bot in _crowd.bots:
		var offset: Vector3 = bot.global_position - center
		if _flat(offset).length() < wide and offset.y > -2.0 and offset.y < 3.5:
			_knock(bot, _way_out(offset) * 9.0 + Vector3.UP * 13.0, &"clicked")


func _check_wave(bot: Bot, id: int, center: Vector3, radius: float, tall: float) -> void:
	var met: int = bot.waves_met.get(id, 0)
	if met > 1:
		return
	var offset: Vector3 = bot.global_position - center
	var ahead: float = _flat(offset).length() - radius
	if ahead < -0.55 or ahead > 2.3:
		return
	if ahead < 0.55:
		# It goes over somebody who lies there already.
		if bot.state != Bot.Mode.FLOPPY and offset.y > -1.2 and offset.y < tall:
			bot.waves_met[id] = 2
			_knock(bot, _way_out(offset) * 9.0 + Vector3.UP * 8.0, &"waved")
	elif met == 0:
		bot.waves_met[id] = 1
		if randf() < REFLEXES.get(bot.kind, 0.0):
			if bot.state == Bot.Mode.WALK:
				bot.hop(randf_range(8.5, 11.0))
				_count(&"dodged")
			elif bot.is_ball_on_floor():
				bot.velocity.y = 9.0
				_count(&"dodged")


func _check_selection() -> void:
	var is_cut: bool = _boss.get(&"_is_cut") == true
	var is_now: bool = is_cut and not _was_cut and _act == &"SELECT"
	_was_cut = is_cut
	if not is_now:
		return
	var box: Node3D = _boss.get(&"_box") as Node3D
	var turn: Variant = _boss.get(&"_box_basis")
	var half: Variant = _boss.get(&"_box_size")
	if not box or not turn is Basis or not half is Vector2:
		return
	var back: Basis = (turn as Basis).inverse()
	for bot: Bot in _crowd.bots:
		var inside: Vector3 = back * (bot.get_middle() - box.global_position)
		if absf(inside.x) < half.x and absf(inside.z) < half.y and absf(inside.y) < 2.6:
			_knock(bot, Vector3(randf_range(-2.0, 2.0), 17.0, randf_range(-2.0, 2.0)), &"cut")


func _check_files() -> void:
	var files: Array = _list(&"_files")
	var wide: float = _constant("FILE_RADIUS", 1.5)
	while _landed.size() < files.size():
		_landed.append(true)
	for i: int in files.size():
		var has_landed: bool = files[i].get(&"has_landed") == true
		var is_now: bool = has_landed and not _landed[i]
		_landed[i] = has_landed
		var place: Variant = files[i].get(&"to")
		if not is_now or not place is Vector3:
			continue
		for bot: Bot in _crowd.bots:
			var offset: Vector3 = bot.global_position - place
			if _flat(offset).length() < wide and offset.y > -1.5 and offset.y < 2.0:
				_knock(bot, _way_out(offset) * 11.0 + Vector3.UP * 7.0, &"pasted")


func _way_out(offset: Vector3) -> Vector3:
	var flat: Vector3 = _flat(offset)
	return flat.normalized() if flat.length() > 0.1 else Vector3.RIGHT.rotated(Vector3.UP, randf() * TAU)

#endregion


## Only one of them at a time, or nobody could read it.
func _say(bot: Bot, lines: Array, chance: float) -> void:
	if _hush > 0.0 or randf() > chance:
		return
	_hush = 3.0
	_crowd.say(bot, Words.pick(lines))


func _flat(way: Vector3) -> Vector3:
	return Vector3(way.x, 0.0, way.z)
