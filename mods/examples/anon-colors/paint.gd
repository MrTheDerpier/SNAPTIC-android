extends RefCounted
## What one part of Anon is painted with. White without glow is exactly how the game made it, since the
## material multiplies its gray shading with this color.

## How many times brighter the most glowing color is.
const MOST_GLOW: float = 5.0

var color: Color = Color.WHITE
## 0 to 1.
var glow: float = 0.0
var rainbow: bool = false


func reset() -> void :
	color = Color.WHITE
	glow = 0.0
	rainbow = false


func is_original() -> bool:
	return color == Color.WHITE and not rainbow


func color_at(clock: float) -> Color:
	if not rainbow:
		return color
	# Pale and dark colors keep some of that, but white and black have no rainbow in them.
	return Color.from_hsv(fposmod(clock, 1.0), maxf(color.s, 0.45) if color.s > 0.1 else 0.85, maxf(color.v, 0.5))


## The color for the material. Brightness only adds up right in linear light.
func lit(shown: Color) -> Color:
	if glow <= 0.0:
		return shown
	var linear: Color = shown.srgb_to_linear() * lerpf(1.0, MOST_GLOW, glow)
	linear.a = 1.0
	return linear.linear_to_srgb()


func write() -> Dictionary:
	return {"color": color, "glow": glow, "rainbow": rainbow}


func read(saved: Variant) -> void :
	reset()
	if not saved is Dictionary:
		return
	if saved.get("color") is Color:
		color = saved["color"].clamp()
		color.a = 1.0
	if saved.get("glow") is float and is_finite(saved["glow"]):
		glow = clampf(saved["glow"], 0.0, 1.0)
	if saved.get("rainbow") is bool:
		rainbow = saved["rainbow"]
