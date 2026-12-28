extends RefCounted
## Pixel art as text, and what turns it into chunky 3D models and small pictures.

const ARROW: PackedStringArray = [
	"##          ",
	"#o#         ",
	"#oo#        ",
	"#ooo#       ",
	"#oooo#      ",
	"#ooooo#     ",
	"#oooooo#    ",
	"#ooooooo#   ",
	"#oooooooo#  ",
	"#ooooooooo# ",
	"#oooooo#####",
	"#ooo#oo#    ",
	"#oo# #oo#   ",
	"#o#  #oo#   ",
	"##    #oo#  ",
	"      #oo#  ",
	"       ##   ",
]
const OPEN_HAND: PackedStringArray = [
	"       ##       ",
	"   ## #oo###    ",
	"  #oo##oo#oo#   ",
	"  #oo##oo#oo# # ",
	"   #oo#oo#oo##o#",
	"   #oo#oo#oo#oo#",
	" ## #ooooooo#oo#",
	"#oo##oooooooooo#",
	"#ooo#ooooooooo# ",
	" #oooooooooooo# ",
	"  #ooooooooooo# ",
	"  #oooooooooo#  ",
	"   #ooooooooo#  ",
	"    #ooooooo#   ",
	"     #oooooo#   ",
	"     #oooooo#   ",
	"      ######    ",
]
const CLOSED_HAND: PackedStringArray = [
	"    ## ## ##    ",
	"   #oo#oo#oo### ",
	"   #oooooooo#oo#",
	"    #oooooooooo#",
	"   ##oooooooooo#",
	"  #ooooooooooo# ",
	"  #ooooooooooo# ",
	"  #oooooooooo#  ",
	"   #ooooooooo#  ",
	"    #ooooooo#   ",
	"     #oooooo#   ",
	"     #oooooo#   ",
	"      ######    ",
]
const HOURGLASS: PackedStringArray = [
	"#############",
	"#ooooooooooo#",
	"#############",
	" #ooooooooo# ",
	" #ossssssso# ",
	"  #ossssso#  ",
	"   #ossso#   ",
	"    #oso#    ",
	"   #oosoo#   ",
	"  #ooosooo#  ",
	" #oosssssoo# ",
	" #ossssssso# ",
	"#############",
	"#ooooooooooo#",
	"#############",
]
const FOLDER: PackedStringArray = [
	" ####        ",
	"#yyyy#       ",
	"#yyyyy#######",
	"#yyyyyyyyyyy#",
	"#wwwwwwwwwww#",
	"#yyyyyyyyyyy#",
	"#yyyyyyyyyyy#",
	"#yyyyyyyyyyy#",
	"#yyyyyyyyyyy#",
	"#############",
]
const PAGE: PackedStringArray = [
	"#######  ",
	"#wwwww## ",
	"#wwwww###",
	"#wwwwwww#",
	"#wbbbbbw#",
	"#wwwwwww#",
	"#wbbbbbw#",
	"#wwwwwww#",
	"#wbbbwww#",
	"#wwwwwww#",
	"#########",
]
const HEART: PackedStringArray = [
	" ## ## ",
	"#rr#rr#",
	"#rwrrr#",
	"#rrrrr#",
	" #rrr# ",
	"  #r#  ",
	"   #   ",
]
const EMPTY_HEART: PackedStringArray = [
	" ## ## ",
	"#..#..#",
	"#.....#",
	"#.....#",
	" #...# ",
	"  #.#  ",
	"   #   ",
]

const COLORS: Dictionary[String, Color] = {
	"#": Color(0.07, 0.07, 0.95),
	"o": Color(0.97, 0.97, 1.0),
	"s": Color(1.0, 0.72, 0.2),
	"y": Color(1.0, 0.83, 0.32),
	"w": Color(1.0, 1.0, 1.0),
	"b": Color(0.45, 0.62, 1.0),
	"r": Color(1.0, 0.25, 0.42),
	".": Color(0.1, 0.1, 0.3, 0.45),
}
const SIDES: Array[Vector2i] = [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]


## A model with one box for every pixel, without the sides nobody sees. [param origin] is the pixel that
## ends up at zero, and the whole thing is turned by [param angle] around it.
static func model(rows: PackedStringArray, pixel: float, depth: float, origin: Vector2, angle: float = 0.0) -> ArrayMesh:
	var tool: = SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var turn: = Basis(Vector3.BACK, angle)
	var near: float = depth * 0.5
	for y: int in rows.size():
		for x: int in rows[y].length():
			var key: String = rows[y][x]
			if key == " ":
				continue
			var color: Color = COLORS.get(key, Color.WHITE)
			var a: = Vector2(x - origin.x, origin.y - y) * pixel
			var b: = Vector2(x + 1 - origin.x, origin.y - y - 1) * pixel
			_quad(tool, turn, [Vector3(a.x, a.y, near), Vector3(b.x, a.y, near), Vector3(b.x, b.y, near), Vector3(a.x, b.y, near)], color)
			_quad(tool, turn, [Vector3(b.x, a.y, -near), Vector3(a.x, a.y, -near), Vector3(a.x, b.y, -near), Vector3(b.x, b.y, -near)], color)
			for side: Vector2i in SIDES:
				if _is_filled(rows, x + side.x, y + side.y):
					continue
				# Light from above, drawn into the colors.
				var shade: Color = color.darkened(0.12 if side == Vector2i.UP else 0.5 if side == Vector2i.DOWN else 0.32)
				var from: Vector2
				var to: Vector2
				match side:
					Vector2i.LEFT:
						from = Vector2(a.x, b.y)
						to = a
					Vector2i.RIGHT:
						from = Vector2(b.x, a.y)
						to = b
					Vector2i.UP:
						from = a
						to = Vector2(b.x, a.y)
					_:
						from = b
						to = Vector2(a.x, b.y)
				_quad(tool, turn, [Vector3(from.x, from.y, -near), Vector3(to.x, to.y, -near), Vector3(to.x, to.y, near), Vector3(from.x, from.y, near)], shade)
	tool.index()
	return tool.commit()


static func material() -> StandardMaterial3D:
	var paint: = StandardMaterial3D.new()
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	paint.vertex_color_use_as_albedo = true
	paint.vertex_color_is_srgb = true
	paint.cull_mode = BaseMaterial3D.CULL_DISABLED
	return paint


static func picture(rows: PackedStringArray) -> ImageTexture:
	var image: = Image.create_empty(rows[0].length(), rows.size(), false, Image.FORMAT_RGBA8)
	for y: int in rows.size():
		for x: int in rows[y].length():
			if rows[y][x] != " ":
				image.set_pixel(x, y, COLORS.get(rows[y][x], Color.WHITE))
	return ImageTexture.create_from_image(image)


static func _is_filled(rows: PackedStringArray, x: int, y: int) -> bool:
	return y >= 0 and y < rows.size() and x >= 0 and x < rows[y].length() and rows[y][x] != " "


static func _quad(tool: SurfaceTool, turn: Basis, corners: Array[Vector3], color: Color) -> void:
	tool.set_color(color)
	for i: int in [0, 1, 2, 0, 2, 3]:
		tool.add_vertex(turn * corners[i])
