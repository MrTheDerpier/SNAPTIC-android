extends Mod
## Anon's material is shared with Valence and with magnets all over the level. So every new player gets
## private copies of it, one for the body and one for the head, and only those are ever painted. They
## disappear together with the player.

const Paint = preload("paint.gd")
const ColorPanel = preload("panel.gd")

const WINDOW: PackedScene = preload("res://features/windows/_shared/window_control.tscn")
const MARBLE_GHOSTS: NodePath = ^"HeadFollower/HeadShaker/MarbleAfterimageVFX/GPUParticles3D"
const GLITCHING: StringName = &"vertex_glitching_amount"
const CONTENT: NodePath = ^"ShakeContainer/Panel/MarginContainer"
const RAINBOW_SECONDS: float = 8.0
## The head runs a little ahead of the body, which looks better than one flat color.
const RAINBOW_HEAD_START: float = 0.12
const OPEN_DELAY: float = 0.5
const SAVE_DELAY: float = 0.6
## Regenerates a small texture, so not in every frame.
const GHOST_INTERVAL: float = 0.1
## In the units of the touch controls, of which the screen is 1080 high: just right of the stick and
## below the row of buttons.
const FREE_CORNER: Vector2 = Vector2(445.0, 222.0)
## How far the window stays from the middle of the screen, where Anon is.
const ANON_ROOM: float = 30.0

var _body: Paint = Paint.new()
var _head: Paint = Paint.new()
var _tab: int = ColorPanel.Tab.BOTH

var _body_material: ShaderMaterial
var _head_material: ShaderMaterial
var _ghost_ramp: GradientTexture1D
var _ghost_original: Gradient
var _marble_ghosts: ShaderMaterial
var _shown_body: Color
var _shown_head: Color
var _glitching: Variant
var _ghosts_stale: bool = false
var _ghost_wait: float = 0.0
var _clock: float = 0.0

var _button: StringName
var _window: WindowControl
var _panel: ColorPanel
var _from_title: bool = true
var _last_level: int = -1
var _open_wait: float = -1.0
var _save_wait: float = -1.0


func _mod_enabled() -> void :
	_body.read(load_value("body", {}))
	_head.read(load_value("head", {}))
	_button = add_button("window", texture("drop.png"), _toggle_window, KEY_4)


func _mod_disabled() -> void :
	_save_now()
	if is_instance_valid(_window):
		_window.queue_free()
	_window = null


func _title_opened(_level: Node) -> void :
	_save_now()
	_from_title = true
	_open_wait = -1.0
	_forget_player()
	_forget_window()


func _player_ready(player: Player) -> void :
	_paint_player(player)
	var fresh: bool = _from_title or _last_level != LevelLoader.current_level
	_from_title = false
	_last_level = LevelLoader.current_level
	match option("open"):
		"When a level starts":
			_open_wait = OPEN_DELAY if fresh else -1.0
		"After restarts too":
			_open_wait = OPEN_DELAY


func _process(delta: float) -> void :
	if _body.rainbow or _head.rainbow:
		_clock = fposmod(_clock + delta * float(option("rainbow")) / RAINBOW_SECONDS, 1.0)
		_apply()
	if _body_material and _head_material:
		# The game has one switch for glitching, but there are two materials now.
		var glitching: Variant = _body_material.get_shader_parameter(GLITCHING)
		if glitching != _glitching:
			_glitching = glitching
			_head_material.set_shader_parameter(GLITCHING, glitching)
	if _ghosts_stale:
		_ghost_wait -= delta
		if _ghost_wait <= 0.0:
			_paint_ghosts()
	if _open_wait >= 0.0:
		# Levels can start with several videos in a row, so it has to be quiet for a moment.
		_open_wait = _open_wait - delta if _is_quiet() else OPEN_DELAY
		if _open_wait < 0.0:
			_open_window()
	if _save_wait >= 0.0:
		_save_wait -= delta
		if _save_wait < 0.0:
			_save_now()


#region Painting

func _forget_player() -> void :
	_body_material = null
	_head_material = null
	_ghost_ramp = null
	_ghost_original = null
	_marble_ghosts = null
	_glitching = null


func _paint_player(player: Player) -> void :
	_forget_player()
	var body: MeshInstance3D = player.anon_rig_body
	if body:
		var original: = body.get_active_material(0) as ShaderMaterial
		if original:
			_body_material = original.duplicate() as ShaderMaterial
			body.set_surface_override_material(0, _body_material)
			# The game makes Anon glitch through this one.
			if player.material == original:
				player.material = _body_material
	var afterimages: RigAfterimageVFX = player.rig_afterimage_vfx
	if afterimages:
		var head: MeshInstance3D = afterimages.head
		if head:
			var original: = head.get_active_material(0) as ShaderMaterial
			if original:
				_head_material = original.duplicate() as ShaderMaterial
				head.material_override = _head_material
		# The others show how well a long jump was timed, so those stay as they are.
		if not afterimages.color_ramps.is_empty() and afterimages.color_ramps[0]:
			_ghost_original = afterimages.color_ramps[0].gradient
			_ghost_ramp = GradientTexture1D.new()
			_ghost_ramp.width = 64
			_ghost_ramp.gradient = _ghost_original.duplicate() as Gradient
			var ramps: Array[GradientTexture1D] = afterimages.color_ramps.duplicate()
			ramps[0] = _ghost_ramp
			afterimages.color_ramps = ramps
	var particles: = player.get_node_or_null(MARBLE_GHOSTS) as GPUParticles3D
	if particles and particles.draw_pass_1 is PrimitiveMesh:
		var mesh: = particles.draw_pass_1.duplicate() as PrimitiveMesh
		if mesh.material is ShaderMaterial:
			_marble_ghosts = mesh.material.duplicate() as ShaderMaterial
			mesh.material = _marble_ghosts
			particles.draw_pass_1 = mesh
	_apply(true)
	_paint_ghosts()


func _apply(force: bool = false) -> void :
	var body: Color = _body.color_at(_clock)
	var head: Color = _head.color_at(_clock + RAINBOW_HEAD_START)
	if not force and body == _shown_body and head == _shown_head:
		return
	_shown_body = body
	_shown_head = head
	if _body_material:
		_body_material.set_shader_parameter(&"albedo", _body.lit(body))
	if _head_material:
		_head_material.set_shader_parameter(&"albedo", _head.lit(head))
	_ghosts_stale = true
	_refresh_panel()


func _paint_ghosts() -> void :
	_ghosts_stale = false
	_ghost_wait = GHOST_INTERVAL
	var colored: bool = option("trail")
	if _ghost_ramp and _ghost_original:
		var gradient: Gradient = _ghost_ramp.gradient
		if colored and not _body.is_original():
			var deep: Color = _shown_body
			deep.h = fposmod(deep.h + 0.08, 1.0)
			gradient.offsets = PackedFloat32Array([0.0, 0.29, 1.0])
			gradient.colors = PackedColorArray([Color.WHITE, _shown_body, deep])
		else:
			gradient.offsets = _ghost_original.offsets
			gradient.colors = _ghost_original.colors
	if _marble_ghosts:
		_marble_ghosts.set_shader_parameter(&"albedo", _shown_head if colored else Color.WHITE)

#endregion


#region The window

## Whether the player can see and touch the desktop: no loading screen, menu, video or dialogue.
func _is_quiet() -> bool:
	if LevelLoader.is_loading or UILoader.is_loading or Cursor.get_mode() == Cursor.Mode.MENU:
		return false
	if is_instance_valid(CutscenePlayer.instance) and CutscenePlayer.instance.is_covering_screen():
		return false
	return _desktop() != null and is_instance_valid(Global.get_player())


func _desktop() -> WindowsScreen:
	if not is_instance_valid(WindowsScreen.instance) or not WindowsScreen.instance.is_inside_tree():
		return null
	return WindowsScreen.instance


func _toggle_window() -> void :
	_open_wait = -1.0
	if not is_instance_valid(_window):
		_open_window()
	elif _window.is_minimized():
		_window.un_minimize()
	else:
		_window._on_close_button_pressed()


func _open_window() -> void :
	var desktop: WindowsScreen = _desktop()
	if not desktop or is_instance_valid(_window):
		return
	var window: WindowControl = WINDOW.instantiate()
	window.title_text = "Anon Colors"
	window.icon = texture("window.png")
	window.free_on_close = true
	window.center_on_ready = false
	window.scale = Vector2.ZERO
	var content: Node = window.get_node_or_null(CONTENT)
	if not content:
		window.free()
		return
	_panel = ColorPanel.new()
	_panel.ball = texture("ball.png")
	_panel.tab = _tab
	content.add_child(_panel)
	content.move_child(_panel, 0)
	_panel.tab_chosen.connect(_on_tab_chosen)
	_panel.color_picked.connect(_on_color_picked)
	_panel.glow_picked.connect(_on_glow_picked)
	_panel.rainbow_toggled.connect(_on_rainbow_toggled)
	_panel.surprise_pressed.connect(_on_surprise_pressed)
	_panel.reset_pressed.connect(_on_reset_pressed)
	desktop.add_child(window)
	_window = window
	window.close_button_pressed.connect(_forget_window)
	window.tree_exiting.connect(_on_window_gone.bind(window))
	window.state_changed.connect(_on_window_state_changed)
	desktop.raise(window)
	light_button(_button, true)
	_refresh_panel()
	# Containers need a frame to find out how big everything is.
	await get_tree().process_frame
	await get_tree().process_frame
	if not is_instance_valid(window) or not window.is_inside_tree() or window != _window:
		return
	if not MobilePlatform.is_mobile():
		window.shake_container.custom_minimum_size = (window.shake_container.get_node(^"Panel") as Control).get_combined_minimum_size()
		window.custom_minimum_size = window.shake_container.custom_minimum_size
	var target: Rect2 = _opening_rect(window)
	window.position = target.get_center()
	window.size = target.size
	window._run_new_size_tween(target)
	window.released.connect(_on_window_moved)


func _opening_rect(window: WindowControl) -> Rect2:
	var usable: Vector2 = window._usable_area()
	var area: Vector2 = window.get_parent_area_size()
	var rect: Rect2 = Rect2(FREE_CORNER * area.y / 1080.0 * Settings.touch_button_scale, window.custom_minimum_size)
	if rect.end.x > area.x * 0.5 - ANON_ROOM:
		# Not wide enough for that. High up on the other side it is clear of the action buttons.
		rect.position = Vector2(area.x * 0.5 + ANON_ROOM, 0.0)
	var place: Variant = load_value("place", false)
	if place is Rect2 and place.position.is_finite() and place.size.is_finite():
		rect.position = place.position * usable
		rect.size = place.size.max(window.custom_minimum_size)
	rect.size = rect.size.min(usable).max(window.custom_minimum_size)
	return window._place_for_touch(rect)


func _on_window_moved() -> void :
	if not is_instance_valid(_window) or _window.state != WindowControl.WindowState.RESIZEABLE:
		return
	var rect: Rect2 = _window._settled_rect()
	save_value("place", Rect2(rect.position / _window._usable_area(), rect.size))


func _on_window_state_changed(state: WindowControl.WindowState) -> void :
	light_button(_button, state != WindowControl.WindowState.MINIMIZED)


func _on_window_gone(window: WindowControl) -> void :
	if window == _window:
		_forget_window()


## Closing takes a moment, and the button has to work again right away.
func _forget_window() -> void :
	_window = null
	_panel = null
	light_button(_button, false)


func _refresh_panel() -> void :
	if not is_instance_valid(_panel):
		return
	var chosen: Paint = _head if _tab == ColorPanel.Tab.HEAD else _body
	_panel.show_paint(_shown_body, _shown_head, chosen.color, chosen.glow, chosen.rainbow)

#endregion


#region What the player does in it

func _chosen() -> Array[Paint]:
	match _tab:
		ColorPanel.Tab.BODY:
			return [_body]
		ColorPanel.Tab.HEAD:
			return [_head]
	return [_body, _head]


func _changed() -> void :
	_apply(true)
	_save_wait = SAVE_DELAY


func _on_tab_chosen(tab: int) -> void :
	_tab = tab
	_refresh_panel()


func _on_color_picked(color: Color) -> void :
	for paint: Paint in _chosen():
		paint.color = color
		paint.rainbow = false
	_changed()


func _on_glow_picked(glow: float) -> void :
	for paint: Paint in _chosen():
		paint.glow = glow
	_changed()


func _on_rainbow_toggled(on: bool) -> void :
	for paint: Paint in _chosen():
		paint.rainbow = on
	_changed()


## Two colors that go together, or one for the part that is chosen.
func _on_surprise_pressed() -> void :
	var hue: float = randf()
	for paint: Paint in _chosen():
		paint.color = Color.from_hsv(hue, randf_range(0.55, 1.0), 1.0)
		paint.rainbow = false
		hue = fposmod(hue + [0.5, 0.33, 0.12, -0.12].pick_random(), 1.0)
	_changed()


func _on_reset_pressed() -> void :
	for paint: Paint in _chosen():
		paint.reset()
	_changed()


func _save_now() -> void :
	if _save_wait == -1.0:
		return
	_save_wait = -1.0
	save_value("body", _body.write())
	save_value("head", _head.write())

#endregion
