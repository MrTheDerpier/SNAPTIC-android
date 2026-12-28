@tool
class_name MobilePlatform
extends RefCounted
## Platform checks shared by the mobile port. Safe to call from @tool scripts:
## always false inside the editor, so authored desktop layouts are never modified.

## Logical height the UI viewports aim for on a phone. Lower means bigger UI.
const UI_TARGET_HEIGHT: float = 520.0


static func is_mobile() -> bool:
	return not Engine.is_editor_hint() and OS.has_feature("mobile")


## Physical pixels per logical UI pixel, snapped to halves so pixel art stays even.
static func ui_scale_for(height: float) -> float:
	return maxf(snappedf(height / UI_TARGET_HEIGHT, 0.5), 1.0)
