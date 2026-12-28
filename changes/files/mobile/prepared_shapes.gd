class_name PreparedShapes
extends Resource
## Level geometry simplified ahead of time by bake_shapes.gd, so the phone does not have to.

## What each shape looked like when it was prepared, and the mesh to show instead.
@export var vertex_counts: Dictionary[String, PackedInt32Array] = {}
@export var bounds: Dictionary[String, AABB] = {}
@export var meshes: Dictionary[String, ArrayMesh] = {}


static func shape_key(level: Node, node: Node) -> String:
	return level.scene_file_path + "|" + str(level.get_path_to(node))


static func model_key(mesh: Mesh, kept: Array[int]) -> String:
	return mesh.resource_path + "|" + str(kept)


static func count_vertices(mesh: ArrayMesh) -> PackedInt32Array:
	var counts: = PackedInt32Array()
	for i: int in mesh.get_surface_count():
		counts.append(mesh.surface_get_array_len(i))
	return counts


## Null unless [param original] is still exactly what was prepared.
func find(key: String, original: ArrayMesh) -> ArrayMesh:
	if not meshes.has(key) or vertex_counts[key] != count_vertices(original):
		return null
	var box: AABB = original.get_aabb()
	if box.position.distance_to(bounds[key].position) > 0.01 or box.end.distance_to(bounds[key].end) > 0.01:
		return null
	return meshes[key]


func add(key: String, original: ArrayMesh, mesh: ArrayMesh) -> void :
	vertex_counts[key] = count_vertices(original)
	bounds[key] = original.get_aabb()
	meshes[key] = mesh
