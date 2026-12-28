@tool
class_name TouchUi
extends RefCounted
## Helpers that resize existing controls for fingers. Only call them on mobile
## (see MobilePlatform.is_mobile()), on controls that are already in the tree.

const MAIN_TARGET: float = 44.0
const GRABBER_SIZE: int = 28
const CHECK_SIZE: int = 32
const SLIDER_ICONS: Array[StringName] = [&"grabber", &"grabber_highlight", &"grabber_disabled"]
const CHECK_ICONS: Array[StringName] = [&"checked", &"unchecked", &"checked_disabled", &"unchecked_disabled"]

static var _scaled_icons: Dictionary[String, Texture2D] = {}



static func grow(control: Control, min_size: Vector2) -> void :
	control.custom_minimum_size = control.custom_minimum_size.max(min_size)



static func scaled_icon(icon: Texture2D, height: int, interpolation: Image.Interpolation = Image.INTERPOLATE_BILINEAR) -> Texture2D:
	if not icon or icon.get_height() <= 0 or icon.get_height() >= height:
		return icon
	var key: String = "%d:%d:%d" % [icon.get_instance_id(), height, interpolation]
	if _scaled_icons.has(key):
		return _scaled_icons[key]
	var source: Image = icon.get_image()
	if not source or source.is_empty():
		return icon
	var image: Image = source.duplicate() as Image
	if image.is_compressed() and image.decompress() != OK:
		return icon
	image.clear_mipmaps()
	var width: int = maxi(roundi(float(height) * image.get_width() / image.get_height()), 1)
	image.resize(width, height, interpolation)
	var texture: Texture2D = ImageTexture.create_from_image(image)
	_scaled_icons[key] = texture
	return texture



static func enlarge_slider(slider: Slider, height: float = MAIN_TARGET, interpolation: Image.Interpolation = Image.INTERPOLATE_BILINEAR) -> void :
	grow(slider, Vector2(80.0, height))
	for icon_name: StringName in SLIDER_ICONS:
		slider.add_theme_icon_override(icon_name, scaled_icon(slider.get_theme_icon(icon_name), GRABBER_SIZE, interpolation))


static func enlarge_check_box(check_box: CheckBox) -> void :
	grow(check_box, Vector2(64.0, MAIN_TARGET))
	for icon_name: StringName in CHECK_ICONS:
		check_box.add_theme_icon_override(icon_name, scaled_icon(check_box.get_theme_icon(icon_name), CHECK_SIZE))


static func enlarge_popup(popup: PopupMenu, separation: int = 20) -> void :
	popup.add_theme_constant_override(&"v_separation", separation)
	popup.add_theme_constant_override(&"item_start_padding", 12)
	popup.add_theme_constant_override(&"item_end_padding", 12)
