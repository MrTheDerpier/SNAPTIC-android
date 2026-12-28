class_name PerformanceTuner
extends Node
## Mobile only. Stops the game from rendering views nobody can see, which a desktop GPU shrugs
## off but a phone does not. Created by game.gd.

const METER_INTERVAL: float = 0.5
## Frames an emptied UI layer still renders, so it ends up transparent.
const UI_CLEAR_FRAMES: int = 3
## Frames without anything but resting windows before the UI layer switches to its cheap mode.
const UI_REST_FRAMES: int = 20
## Room around a window for its shadow and shaking, in UI pixels.
const UI_WINDOW_PADDING: float = 28.0
const UI_CROP: Shader = preload("res://mobile/ui_crop.gdshader")
const SKIP_DRAW: Shader = preload("res://mobile/skip_draw.gdshader")

var _view: Node
var _world: SubViewport
var _secrets: SubViewport
var _meter: Label
var _meter_layer: CanvasLayer
var _measured: Dictionary[String, SubViewport] = {}
var _ui_container: SubViewportContainer
var _ui: SubViewport
var _ui_material: Material
var _skip_material: ShaderMaterial
var _ui_empty_frames: int = 0
var _ui_rest_frames: int = 0
var _dialogue: DialogueBalloon
var _dialogue_closed_frames: int = 0
var _crop_material: ShaderMaterial

var _probes: Array[FrameProbe] = []
var _frames: int = 0
var _elapsed_usec: int = 0
var _last_frame_usec: int = 0
var _worst_usec: int = 0
var _process_start: int = 0
var _process_usec: int = 0
var _physics_start: int = 0
var _physics_end: int = 0
var _physics_script_usec: int = 0
var _physics_step_usec: int = 0
var _deferred_usec: int = 0
var _physics_ticks: int = 0
var _lowest_fps: float = INF
var _lowest_text: String = ""
var _settle_intervals: int = 0
var _shadow_view: SubViewport
var _shadow_captures: int = 0
## When the GPU finished the last frame that was read back, in its own time, and which one it was.
var _gpu_done: int = 0
var _gpu_frame: int = -1
var _gpu_busy_usec: float = 0.0
var _gpu_idle_usec: float = 0.0
var _gpu_samples: int = 0


func _ready() -> void :
	process_mode = PROCESS_MODE_ALWAYS
	_view = get_parent().get_node(^"AspectRatioContainer/GameView")
	_world = _view.get_node(^"WorldViewportContainer/SubViewport")

	# Drawn underneath the opaque world view; only the Data Lens window ever samples it.
	var lens: = LensView.new()
	lens.setup(_view.get_node(^"SecretsViewportContainer"))
	add_child(lens)
	_secrets = lens.viewport

	add_child(PhonePower.new())
	add_child(ZoneSleeper.new())
	var culler: = FogCuller.new()
	culler.view = _world
	add_child(culler)
	LevelLoader.scene_loaded.connect(culler.watch)
	var sleeper: = AnimationSleeper.new()
	sleeper.culler = culler
	add_child(sleeper)
	if TheoraMoshEffect.instance:
		RenderingServer.call_on_render_thread(TheoraMoshEffect.instance.warm_up)

	_ui_container = _view.get_node(^"UIViewportContainer")
	_ui = _ui_container.get_node(^"SubViewport")
	_ui_material = _ui_container.material
	_skip_material = ShaderMaterial.new()
	_skip_material.shader = SKIP_DRAW
	_crop_material = ShaderMaterial.new()
	_crop_material.shader = UI_CROP
	var sharpness: = _view.get_node(^"Sharpness") as CanvasItem
	sharpness.visibility_changed.connect(_on_sharpness_visibility_changed.bind(sharpness))
	_on_sharpness_visibility_changed(sharpness)
	# The frame around the game is black anyway.
	RenderingServer.set_default_clear_color(Color.BLACK)
	(get_parent().get_node(^"BackgroundColor") as CanvasItem).hide()

	# A slow frame should slow the game for a moment, not queue up to eight physics steps
	# that make the next frame slower still.
	Engine.max_physics_steps_per_frame = 3

	# No level contains an occluder, so the culling buffer is pure overhead.
	_world.use_occlusion_culling = false

	_measured = {
		"world": _world, 
		"lens": _secrets, 
		"ui": _ui, 
	}
	if sharpness is SharpnessOverlay:
		sharpness.half_view_changed.connect(_on_half_view_changed)
		if sharpness.get_half_view():
			_measured["sharpen"] = sharpness.get_half_view()
	Settings.changed.connect(_apply)
	_apply()
	_update_views()


func _process(_delta: float) -> void :
	_update_views()


func _apply() -> void :
	# 2.0 renders four pixels for every one that is shown.
	var scale: float = 2.0 if Settings.smooth_3d else 1.0
	_world.scaling_3d_scale = scale
	_secrets.scaling_3d_scale = scale
	if Settings.show_performance and not _meter_layer:
		_create_meter()
	elif not Settings.show_performance and _meter_layer:
		_meter_layer.queue_free()
		_meter_layer = null
		for probe: FrameProbe in _probes:
			probe.queue_free()
		_probes.clear()
		_measure(false)


## The old view is about to be freed, so the meter must not look at it any more.
func _on_half_view_changed(view: SubViewport) -> void :
	_measured["sharpen"] = view
	if _meter_layer:
		RenderingServer.viewport_set_measure_render_time(view.get_viewport_rid(), true)


## The sharpness pass repaints every pixel of the world view, so drawing the view first is wasted.
func _on_sharpness_visibility_changed(sharpness: CanvasItem) -> void :
	var world_container: = _world.get_parent() as CanvasItem
	world_container.material = _skip_material if sharpness.visible else null


func _update_ui() -> void :
	if _has_visible_ui():
		_ui_empty_frames = 0
	else:
		_ui_empty_frames = mini(_ui_empty_frames + 1, UI_CLEAR_FRAMES + 1)
	var empty: bool = _ui_empty_frames > UI_CLEAR_FRAMES
	_set_rendering(_ui, not empty)
	_update_dialogue(empty)
	var wanted: Material = _skip_material if empty else _ui_material
	var windows: Rect2 = Rect2() if empty else _resting_windows()
	_ui_rest_frames = mini(_ui_rest_frames + 1, UI_REST_FRAMES) if windows.has_area() else 0
	var resting: bool = _ui_rest_frames == UI_REST_FRAMES
	if resting:
		wanted = _crop_material
		var full: Vector2 = _ui.get_visible_rect().size
		var from: Vector2 = (windows.position / full).clampf(0.0, 1.0)
		var to: Vector2 = (windows.end / full).clampf(0.0, 1.0)
		_crop_material.set_shader_parameter(&"area", Vector4(from.x, from.y, to.x, to.y))
		_crop_material.set_shader_parameter(&"container_size", _ui_container.size)
	if not empty:
		# Half size is one pixel per pixel of the UI's art, so only the text gets coarser.
		var art: int = roundi((_ui_container as UIViewportContainer).get_art_scale() * 2.0)
		var shrink: int = 2 if resting and art % 4 == 0 else 1
		if _ui_container.stretch_shrink != shrink:
			_ui_container.stretch_shrink = shrink
	if _ui_container.material != wanted:
		_ui_container.material = wanted


## The dialogue is a view of its own, half the size of the screen and empty most of the time.
func _update_dialogue(ui_is_empty: bool) -> void :
	if not is_instance_valid(_dialogue):
		for child: Node in _ui.get_children():
			if child is DialogueBalloon:
				_dialogue = child
		if not is_instance_valid(_dialogue):
			return
	# A closed one still renders a few times, so that it ends up transparent.
	_dialogue_closed_frames = 0 if _dialogue.is_on_screen() else mini(_dialogue_closed_frames + 1, UI_CLEAR_FRAMES + 1)
	_set_rendering(_dialogue.get_node(^"SubViewportContainer/SubViewport") as SubViewport,
		not ui_is_empty and _dialogue_closed_frames <= UI_CLEAR_FRAMES)


## The area covered by windows, when those are all there is to see and nobody is using them.
func _resting_windows() -> Rect2:
	var area: = Rect2()
	if Cursor.is_pointer_mode():
		return area
	for child: Node in _ui.get_children():
		if child is Window:
			if child.visible:
				return Rect2()
			continue
		var item: = child as CanvasItem
		if not item or not item.visible:
			continue
		if item is DialogueBalloon:
			if item.is_on_screen():
				return Rect2()
		elif item.name == &"DevWindowHolder":
			for window: Node in item.get_children():
				if window is CanvasItem and window.visible:
					return Rect2()
		elif item is WindowsScreen:
			for part: Node in item.get_children():
				if part is Taskbar:
					if part.offset_transform_position.y < part.size.y - 0.5:
						return Rect2()
				elif part is WindowControl:
					if part.visible and not part.is_minimized():
						var rect: Rect2 = part.get_global_transform() * Rect2(Vector2.ZERO, part.size)
						rect = rect.grow(UI_WINDOW_PADDING)
						area = area.merge(rect) if area.has_area() else rect
					elif part.visible and part.scale.x > 0.01 and part.modulate.a > 0.01:
						# Still on its way into the taskbar.
						return Rect2()
				elif part is CanvasItem and part.visible:
					return Rect2()
		else:
			return Rect2()
	return area


## Anything not recognised counts as visible.
func _has_visible_ui() -> bool:
	for child: Node in _ui.get_children():
		if child is Window:
			if child.visible:
				return true
			continue
		var item: = child as CanvasItem
		if not item or not item.visible:
			continue
		if item is DialogueBalloon:
			if item.is_on_screen():
				return true
		elif item is WindowsScreen:
			if _is_desktop_visible(item):
				return true
		elif item.name == &"DevWindowHolder":
			for window: Node in item.get_children():
				if window is CanvasItem and window.visible:
					return true
		else:
			return true
	return false


func _is_desktop_visible(desktop: WindowsScreen) -> bool:
	if Cursor.is_pointer_mode():
		return true
	for child: Node in desktop.get_children():
		if child is Taskbar:
			if child.offset_transform_position.y < child.size.y - 0.5:
				return true
		elif child is CanvasItem and child.visible:
			return true
	return false


## Videos hide the level completely once they have faded in.
func _is_world_covered() -> bool:
	var player: CutscenePlayer = CutscenePlayer.instance
	return is_instance_valid(player) and player.is_covering_screen() and player.visible\
	and player.modulate.a >= 1.0 and player.video_aspect.modulate.a >= 1.0 and player.backdrop.visible


func _update_views() -> void :
	_update_ui()
	_set_rendering(_world, not _is_world_covered())
	_set_overlay(^"LoadingScreenViewportContainer", ^"SubViewport/LoadingScreen")
	_set_overlay(^"CursorViewportContainer", ^"SubViewport/CursorSprite")
	var skip: = _view.get_node(^"CutscenePlayer/SkipButtonViewportContainer") as SubViewportContainer
	var button: = skip.get_node(^"SubViewport/SkipButton") as Control
	_set_shown(skip, button.is_visible_in_tree() and button.modulate.a > 0.0)


func _set_overlay(container_path: NodePath, content_path: NodePath) -> void :
	var container: = _view.get_node(container_path) as SubViewportContainer
	_set_shown(container, (container.get_node(content_path) as CanvasItem).visible)


func _set_shown(container: SubViewportContainer, shown: bool) -> void :
	if container.visible != shown:
		container.visible = shown
	_set_rendering(container.get_node(^"SubViewport") as SubViewport, shown)


func _set_rendering(viewport: SubViewport, on: bool) -> void :
	var mode: = SubViewport.UPDATE_ALWAYS if on else SubViewport.UPDATE_DISABLED
	if viewport.render_target_update_mode != mode:
		viewport.render_target_update_mode = mode


func _create_meter() -> void :
	_meter_layer = CanvasLayer.new()
	_meter_layer.layer = 100
	add_child(_meter_layer)
	var screen: Vector2 = get_viewport().get_visible_rect().size
	_meter = Label.new()
	_meter.position = Vector2(screen.x * 0.06, screen.y * 0.02)
	_meter.add_theme_font_override(&"font", ThemeDB.fallback_font)
	_meter.add_theme_font_size_override(&"font_size", int(screen.y / 42.0))
	_meter.add_theme_color_override(&"font_color", Color.WHITE)
	_meter.add_theme_color_override(&"font_outline_color", Color.BLACK)
	_meter.add_theme_constant_override(&"outline_size", 8)
	_meter_layer.add_child(_meter)
	_measure(true)
	_probes = [
		FrameProbe.make(-1000000, _on_process_start, _on_physics_start), 
		FrameProbe.make(1000000, _on_process_end, _on_physics_end), 
	]
	for probe: FrameProbe in _probes:
		add_child(probe)
	_lowest_fps = INF
	_lowest_text = ""
	_settle_intervals = 6
	_last_frame_usec = 0
	_reset_totals()


func _measure(on: bool) -> void :
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), on)
	for viewport: SubViewport in _measured.values():
		RenderingServer.viewport_set_measure_render_time(viewport.get_viewport_rid(), on)


func _reset_totals() -> void :
	_frames = 0
	_gpu_busy_usec = 0.0
	_gpu_idle_usec = 0.0
	_gpu_samples = 0
	_elapsed_usec = 0
	_worst_usec = 0
	_process_usec = 0
	_physics_script_usec = 0
	_physics_step_usec = 0
	_deferred_usec = 0
	_physics_ticks = 0


func _on_physics_start() -> void :
	_close_physics_step()
	_physics_start = Time.get_ticks_usec()


func _on_physics_end() -> void :
	_physics_end = Time.get_ticks_usec()
	_physics_script_usec += _physics_end - _physics_start
	_physics_ticks += 1
	# Runs after everything the scripts queued up for later, and before the engine's own step.
	_on_physics_queue_done.call_deferred()


func _on_physics_queue_done() -> void :
	if _physics_end > 0:
		var now: int = Time.get_ticks_usec()
		_deferred_usec += now - _physics_end
		_physics_end = now


## Whatever runs between the last physics script and the next callback is the physics engine.
func _close_physics_step() -> void :
	if _physics_end > 0:
		_physics_step_usec += Time.get_ticks_usec() - _physics_end
		_physics_end = 0


func _on_process_start() -> void :
	_close_physics_step()
	var now: int = Time.get_ticks_usec()
	if _last_frame_usec > 0:
		var frame: int = now - _last_frame_usec
		_frames += 1
		_elapsed_usec += frame
		_worst_usec = maxi(_worst_usec, frame)
	_last_frame_usec = now
	_process_start = now
	_read_gpu_times()
	if _elapsed_usec >= METER_INTERVAL * 1000000.0:
		_update_meter()


## From the first to the last thing the GPU does for a frame, and how long it had nothing to do
## before that. The times of single views leave out everything in between.
func _read_gpu_times() -> void :
	var device: RenderingDevice = RenderingServer.get_rendering_device()
	if not device:
		return
	var count: int = device.get_captured_timestamps_count()
	var frame: int = device.get_captured_timestamps_frame()
	if count < 2 or frame == _gpu_frame:
		return
	var from: int = device.get_captured_timestamp_gpu_time(0)
	var to: int = from
	for i: int in count:
		var time: int = device.get_captured_timestamp_gpu_time(i)
		from = mini(from, time)
		to = maxi(to, time)
	if frame == _gpu_frame + 1 and from >= _gpu_done:
		_gpu_busy_usec += (to - from) / 1000.0
		_gpu_idle_usec += (from - _gpu_done) / 1000.0
		_gpu_samples += 1
	_gpu_done = to
	_gpu_frame = frame


## Belongs to the player, who comes and goes with the level.
func _find_shadow() -> void :
	if is_instance_valid(_shadow_view):
		return
	var player: Player = Global.get_player()
	if is_instance_valid(player) and player.is_node_ready() and player.drop_shadow:
		_shadow_view = player.drop_shadow.sub_viewport
		RenderingServer.viewport_set_measure_render_time(_shadow_view.get_viewport_rid(), true)


func _on_process_end() -> void :
	_process_usec += Time.get_ticks_usec() - _process_start


## All timings are averages per frame, except where it says worst.
func _update_meter() -> void :
	var fps: float = _frames * 1000000.0 / _elapsed_usec
	var per_frame: float = 1.0 / (_frames * 1000.0)
	var gpu: float = RenderingServer.viewport_get_measured_render_time_gpu(get_viewport().get_viewport_rid())
	var parts: Array[String] = ["screen %.1f" % gpu]
	var draw_cpu: float = RenderingServer.get_frame_setup_time_cpu()\
	+ RenderingServer.viewport_get_measured_render_time_cpu(get_viewport().get_viewport_rid())
	for label: String in _measured:
		var viewport: SubViewport = _measured[label]
		if viewport.render_target_update_mode != SubViewport.UPDATE_DISABLED:
			var time: float = RenderingServer.viewport_get_measured_render_time_gpu(viewport.get_viewport_rid())
			gpu += time
			draw_cpu += RenderingServer.viewport_get_measured_render_time_cpu(viewport.get_viewport_rid())
			parts.append("%s %.1f" % [label, time])
	_find_shadow()
	if is_instance_valid(_shadow_view):
		# Only drawn in some frames. This is its share of an average one.
		var share: float = minf((DropShadow.captures - _shadow_captures) / float(_frames), 1.0)
		var time: float = RenderingServer.viewport_get_measured_render_time_gpu(_shadow_view.get_viewport_rid()) * share
		gpu += time
		parts.append("shadow %.1f" % time)
	_shadow_captures = DropShadow.captures
	var mosh: bool = TheoraMoshEffect.instance != null and TheoraMoshEffect.instance.enabled

	var summary: String = "%.0f fps   worst frame %.0f ms%s\n" % [fps, _worst_usec / 1000.0, "   datamosh" if mosh else ""]
	summary += "gpu %.1f ms = %s\n" % [gpu, " + ".join(parts)]
	if _gpu_samples > 0:
		summary += "gpu whole frame %.1f ms, then idle %.1f ms\n" % [
			_gpu_busy_usec / 1000.0 / _gpu_samples, _gpu_idle_usec / 1000.0 / _gpu_samples]
	summary += "cpu: drawing %.1f   scripts %.1f   physics scripts %.1f + queued %.1f + engine %.1f ms   (%.1f steps)\n" % [
		draw_cpu, _process_usec * per_frame, _physics_script_usec * per_frame, 
		_deferred_usec * per_frame, _physics_step_usec * per_frame, 
		float(_physics_ticks) / _frames]
	# Part of the frame in which the game itself had nothing to do: held up by the GPU or the screen.
	var busy: float = draw_cpu + (_process_usec + _physics_script_usec + _deferred_usec + _physics_step_usec) * per_frame
	summary += "waiting %.1f of %.1f ms   screen %.0f Hz\n" % [
		maxf(_elapsed_usec * per_frame - busy, 0.0), _elapsed_usec * per_frame, DisplayServer.screen_get_refresh_rate()]
	summary += "draws %d   triangles %dk   moving bodies %d" % [
		Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), 
		int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1000.0), 
		Performance.get_monitor(Performance.PHYSICS_3D_ACTIVE_OBJECTS)]

	if LevelLoader.is_loading or _is_world_covered() or not is_instance_valid(Global.get_player()):
		_settle_intervals = 6
	elif _settle_intervals > 0:
		_settle_intervals -= 1
	elif fps < _lowest_fps:
		_lowest_fps = fps
		_lowest_text = summary + "   at %v" % Global.get_player().characterbody.global_position.round()

	var memory: String = "%s   shapes %d ready, %d made here\ngraphics memory %d MB" % [PhonePower.status, 
		FogCuller.prepared_count, FogCuller.unprepared_count, 
		int(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0)]
	_meter.text = "%s\n%s\n%dx%d   3D %dx%d   %s   v%s" % [summary, memory, 
		get_viewport().get_visible_rect().size.x, get_viewport().get_visible_rect().size.y, 
		_world.size.x, _world.size.y, 
		RenderingServer.get_video_adapter_name(), ProjectSettings.get_setting("application/config/version")]
	if not _lowest_text.is_empty():
		_meter.text += "\n\nSLOWEST SO FAR\n" + _lowest_text
	_reset_totals()
