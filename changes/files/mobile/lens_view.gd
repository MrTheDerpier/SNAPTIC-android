class_name LensView
extends Node
## Mobile only. The Data Lens is a second full 3D view of which only the part behind the window is
## ever seen. This renders just that part: smaller target, and far fewer objects in view.

const PICTURE: NodePath = ^"ShakeContainer/Panel/MarginContainer/ViewportViewerShader"
## Origin and size snap to this, which also keeps the 4x4 and 8x8 dither patterns in place.
const SNAP: int = 8
## Extra pixels around the window, for shaking and for windows that move after this runs.
const PADDING: float = 8.0
## Frames the picture has to need less room before the target shrinks, so tweens don't
## reallocate it over and over.
const SHRINK_FRAMES: int = 30

var viewport: SubViewport
var _container: SubViewportContainer
var _camera: Camera3D
var _shrink_wait: int = 0


func setup(container: SubViewportContainer) -> void :
	_container = container
	viewport = container.get_node(^"SecretViewport")
	_camera = viewport.get_node(^"SecretCamera")
	# Small details are not worth their triangles in here.
	viewport.mesh_lod_threshold = 2.0
	# Lets this set the size. The container must stay visible: under a hidden one, materials keep
	# showing the texture from before a resize. Fully transparent draws nothing either.
	container.stretch = false
	container.modulate.a = 0.0


func _ready() -> void :
	process_mode = PROCESS_MODE_ALWAYS
	process_priority = 900000


func _process(_delta: float) -> void :
	var pictures: Array[Control] = []
	for node: Node in get_tree().get_nodes_in_group(&"data_lens"):
		var window: = node as WindowControl
		if window and window.is_visible_in_tree() and not window.is_minimized():
			pictures.append(window.get_node(PICTURE))
	var full: = Vector2i((_container.size / _container.stretch_shrink).floor())
	var on: bool = not pictures.is_empty() and full.x >= SNAP and full.y >= SNAP
	var mode: = SubViewport.UPDATE_ALWAYS if on else SubViewport.UPDATE_DISABLED
	if viewport.render_target_update_mode != mode:
		viewport.render_target_update_mode = mode
	if on:
		_crop_to(pictures, full)


func _crop_to(pictures: Array[Control], full: Vector2i) -> void :
	var seen: Rect2
	for picture: Control in pictures:
		var screen: Vector2 = picture.get_viewport().get_visible_rect().size
		var rect: Rect2 = picture.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, picture.size)
		rect = Rect2(rect.position / screen, rect.size / screen)
		seen = seen.merge(rect) if seen.has_area() else rect
	var crop: Rect2i = crop_for(seen, full)

	var room: Vector2i = viewport.size
	var fits: bool = room.x >= crop.size.x and room.y >= crop.size.y
	_shrink_wait = _shrink_wait + 1 if fits and room != crop.size else 0
	if fits and _shrink_wait < SHRINK_FRAMES:
		crop.size = room
	else:
		viewport.size = crop.size

	aim(_camera, crop, full)
	for picture: Control in pictures:
		var material: = picture.material as ShaderMaterial
		material.set_shader_parameter(&"crop_origin", Vector2(crop.position) / Vector2(full))
		material.set_shader_parameter(&"crop_size", Vector2(crop.size) / Vector2(full))


static func crop_for(seen: Rect2, full: Vector2i) -> Rect2i:
	var pixels: = Rect2(seen.position * Vector2(full), seen.size * Vector2(full)).grow(PADDING)
	var start: Vector2i = Vector2i((pixels.position / SNAP).floor()) * SNAP
	var end: Vector2i = Vector2i((pixels.end / SNAP).ceil()) * SNAP
	start = start.clamp(Vector2i.ZERO, (full - Vector2i.ONE * SNAP).max(Vector2i.ZERO))
	end = end.clamp(start + Vector2i.ONE * SNAP, full.max(start + Vector2i.ONE * SNAP))
	return Rect2i(start, end - start)


## Points the camera at just this rectangle of the picture it would take of the full screen.
static func aim(camera: Camera3D, crop: Rect2i, full: Vector2i) -> void :
	var per_pixel: float = 2.0 * camera.near * tan(deg_to_rad(camera.fov) / 2.0) / full.y
	var center: Vector2 = Vector2(crop.position) + Vector2(crop.size) / 2.0 - Vector2(full) / 2.0
	camera.set_frustum(crop.size.y * per_pixel, Vector2(center.x, - center.y) * per_pixel, camera.near, camera.far)
