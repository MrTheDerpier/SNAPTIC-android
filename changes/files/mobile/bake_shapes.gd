extends SceneTree
## Run on a computer whenever level geometry changes:
## godot --headless --path . -s res://mobile/bake_shapes.gd

const LEVEL: String = "res://levels/mirraxis/mirraxis.tscn"
const OUTPUT: String = "res://mobile/prepared_shapes.res"


func _initialize() -> void :
	_bake.call_deferred()


## Equal shapes share one mesh and one collision.
var _meshes: Dictionary[int, ArrayMesh] = {}
var _collisions: Dictionary[int, ConcavePolygonShape3D] = {}


func _bake_ready(level: Node, shape: CSGShape3D, store: Resource, culler: Node) -> void :
	var pieces: Variant = store.pieces_of(shape)
	if pieces == null or pieces.is_empty() or shape.get_meshes().size() < 2:
		return
	var original: ArrayMesh = shape.get_meshes()[1]
	if original.get_surface_count() == 0:
		return
	var sources: Array[String] = []
	var kept: Array[int] = []
	var vertices: int = 0
	for i: int in original.get_surface_count():
		var material: Material = original.surface_get_material(i)
		if not shape.material_override and culler._is_discarded(material):
			continue
		var source: String = ""
		if material:
			for piece: Node in [shape] + pieces:
				if "material" in piece and piece.material == material and (piece.owner or piece == shape):
					source = str(shape.get_path_to(piece))
					break
			if not source:
				print("BAKE no material source: ", level.get_path_to(shape))
				return
		sources.append(source)
		kept.append(i)
		vertices += original.surface_get_array_len(i)
	var lods: bool = vertices >= culler.REFINE_TRIANGLES * 3
	var content: Array = [lods]
	for i: int in kept:
		content.append(original.surface_get_arrays(i))
	var key: int = hash(content)
	if not _meshes.has(key):
		var built: = ImporterMesh.new()
		for i: int in kept:
			var tool: = SurfaceTool.new()
			tool.create_from_arrays(original.surface_get_arrays(i))
			tool.index()
			built.add_surface(Mesh.PRIMITIVE_TRIANGLES, tool.commit_to_arrays())
		if lods:
			built = _with_clean_lods(built)
		_meshes[key] = built.get_mesh() if not kept.is_empty() else ArrayMesh.new()
	var entry: Dictionary = {mesh = _meshes[key], sources = sources, total = original.get_surface_count(),
		box = original.get_aabb(), lods = lods, pieces = pieces.size()}
	if shape.use_collision:
		var faces: PackedVector3Array = shape.bake_collision_shape().get_faces()
		var face_key: int = hash(faces)
		if not _collisions.has(face_key):
			_collisions[face_key] = ConcavePolygonShape3D.new()
			_collisions[face_key].set_faces(faces)
		entry.faces = _collisions[face_key]
	store.entries[str(level.get_path_to(shape))] = entry


## Simplifying bent glass too far leaves large triangles that face away from their own shading, which
## show up as white patches. Only keeps the versions that have none.
func _with_clean_lods(built: ImporterMesh) -> ImporterMesh:
	built.generate_lods(25.0, 60.0, [])
	var clean: = ImporterMesh.new()
	for i: int in built.get_surface_count():
		var arrays: Array = built.get_surface_arrays(i)
		var allowed: float = _worst_triangle(arrays, arrays[Mesh.ARRAY_INDEX]) + 0.01
		var lods: Dictionary = {}
		for k: int in built.get_surface_lod_count(i):
			var indices: PackedInt32Array = built.get_surface_lod_indices(i, k)
			if _worst_triangle(arrays, indices) > allowed:
				break
			lods[built.get_surface_lod_size(i, k)] = indices
		clean.add_surface(Mesh.PRIMITIVE_TRIANGLES, arrays, [], lods)
	return clean


## Area of the largest triangle whose normals point somewhere else than it does.
func _worst_triangle(arrays: Array, indices: PackedInt32Array) -> float:
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var worst: float = 0.0
	for i: int in range(0, indices.size(), 3):
		var facing: Vector3 = (points[indices[i + 2]] - points[indices[i]]).cross(points[indices[i + 1]] - points[indices[i]])
		for k: int in 3:
			if facing.normalized().dot(normals[indices[i + k]]) < 0.5:
				worst = maxf(worst, facing.length() * 0.5)
	return worst


func _bake() -> void :
	# Loaded late: these refer to autoloads.
	var culler: Node = load("res://mobile/fog_culler.gd").new()
	var store: Resource = load("res://mobile/prepared_shapes.gd").new()
	var level: Node = (load(LEVEL) as PackedScene).instantiate()
	level.process_mode = Node.PROCESS_MODE_DISABLED
	root.add_child(level)
	for i: int in 20:
		await process_frame

	var ready_made: Resource = load("res://mobile/ready_shapes.gd").new()
	ready_made.level_path = LEVEL
	for node: Node in level.find_children("*", "CSGShape3D", true, false):
		if node.is_root_shape():
			_bake_ready(level, node, ready_made, culler)
	print("BAKE ready ", ready_made.entries.size(), ", meshes ", _meshes.size(), ", collisions ", _collisions.size(),
		", error ", ResourceSaver.save(ready_made, ready_made.PATH, ResourceSaver.FLAG_COMPRESS))

	for node: Node in level.find_children("*", "GeometryInstance3D", true, false):
		if ready_made.entries.has(str(level.get_path_to(node))):
			continue
		var original: ArrayMesh
		if node is CSGShape3D and node.is_root_shape() and node.get_meshes().size() > 1:
			original = node.get_meshes()[1]
		elif node is MeshInstance3D and not node.material_override:
			original = node.mesh as ArrayMesh
		if not original or original.get_surface_count() == 0 or original.get_blend_shape_count() > 0:
			continue
		var kept: Array[int] = []
		var vertices: int = 0
		for i: int in original.get_surface_count():
			var material: Material = node.get_active_material(i) if node is MeshInstance3D else original.surface_get_material(i)
			if node.material_override or not culler._is_discarded(material):
				kept.append(i)
				vertices += original.surface_get_array_len(i)
		var strips: bool = kept.size() < original.get_surface_count()

		if node is CSGShape3D:
			if not strips and vertices < culler.REFINE_TRIANGLES * 3:
				continue
			var built: = ImporterMesh.new()
			for i: int in kept:
				var tool: = SurfaceTool.new()
				tool.create_from_arrays(original.surface_get_arrays(i))
				tool.index()
				built.add_surface(Mesh.PRIMITIVE_TRIANGLES, tool.commit_to_arrays())
			if vertices >= culler.REFINE_TRIANGLES * 3:
				built = _with_clean_lods(built)
			store.add(store.shape_key(level, node), original, built.get_mesh() if not kept.is_empty() else ArrayMesh.new())
		elif strips and not original.resource_path.is_empty():
			var key: String = store.model_key(original, kept)
			if store.meshes.has(key):
				continue
			var copy: ArrayMesh = original.duplicate()
			for i: int in range(original.get_surface_count() - 1, -1, -1):
				if not i in kept:
					copy.surface_remove(i)
			for i: int in copy.get_surface_count():
				copy.surface_set_material(i, null)
			store.add(key, original, copy)

	var error: int = ResourceSaver.save(store, OUTPUT, ResourceSaver.FLAG_COMPRESS)
	print("BAKE ", store.meshes.size(), " shapes, error ", error)
	culler.free()
	level.free()
	quit()
