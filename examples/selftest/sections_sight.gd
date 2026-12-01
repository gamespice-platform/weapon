extends "sections_anim.gd"

## The iron sight's mesh reading: faces_of (one transform per surface, then SurfaceTool.deindex) gives the
## exact floats, in the exact order, of the per-corner script walk it replaced, and the sight line job
## stepped a microsecond at a time answers what the one-call measure answers.

const SIGHT_MESHES := "res://fixtures/sight_meshes/"
const SIGHT_FIXTURES: Array[String] = ["frag", "sticky", "pistol", "rifle"]


func _test_sight_faces() -> void:
	_section("iron sight faces and stepped sight line")
	var sight := preload("../../addons/gs_weapon/view/gs_weapon_iron_sight.gd")
	var space := Node3D.new()
	var mount := Node3D.new()
	mount.transform = Transform3D(Basis(Vector3(0.3, 1.0, -0.2).normalized(), 0.7).scaled(Vector3(1.5, 0.8, 1.2)), Vector3(0.25, -1.0, 3.5))
	space.add_child(mount)
	for name in SIGHT_FIXTURES:
		var gun := _sight_fixture(name)
		if not _check(gun != null, "the %s fixture loads from its glb" % name):
			continue
		mount.add_child(gun)
		var old := _old_faces_of(gun, space)
		var now: PackedVector3Array = sight.faces_of(gun, space)
		_check(old.size() > 0 and now.size() == old.size(), "%s: faces_of gives as many corners as the old walk" % name, "%d vs %d" % [now.size(), old.size()])
		_check(now.to_byte_array() == old.to_byte_array(), "%s: and the same floats, bit for bit, in the same order" % name)
		for forward: Vector3 in [Vector3.FORWARD, Vector3.RIGHT, Vector3.BACK]:
			var one: Dictionary = sight.measure(gun, space, forward)
			var job: RefCounted = sight.measure_job(gun, space, forward)
			var steps := 0
			while not job.step(1):
				steps += 1
			var stepped: Dictionary = job.get("result")
			_check(stepped.keys() == one.keys() and stepped == one, "%s along %s: the job stepped %d times answers the one-call measure" % [name, forward, steps], "%s vs %s" % [stepped, one])
			_check(one.is_empty() or steps > 3, "%s along %s: a 1 us budget stops the job part way many times" % [name, forward], str(steps))
		# In its own space a gun lies along an axis, so the lines compared there are real ones.
		var answered := 0
		var agree := true
		for forward: Vector3 in [Vector3.FORWARD, Vector3.RIGHT, Vector3.BACK]:
			var one: Dictionary = sight.measure(gun, gun, forward)
			var job: RefCounted = sight.measure_job(gun, gun, forward)
			while not job.step(1):
				pass
			agree = agree and (job.get("result") as Dictionary).keys() == one.keys() and job.get("result") == one
			if not one.is_empty():
				answered += 1
		_check(agree, "%s in its own space: the stepped job answers the one-call measure along every axis" % name)
		# Every cell must hold all its triangles: a cell that kept only its first one lost the rifle's line altogether.
		if name == "pistol" or name == "rifle":
			_check(answered > 0, "the %s finds a sight line along some axis of its own" % name)
		mount.remove_child(gun)
		gun.free()
	_sight_edge_cases(sight, space, mount)
	space.free()
	_done()


## Hand-made meshes: unindexed, indexed with shared corners, a primitive mesh, a line surface, an empty mesh and a nested scale.
func _sight_edge_cases(sight: GDScript, space: Node3D, mount: Node3D) -> void:
	var tri := PackedVector3Array([Vector3(0, 0, 0), Vector3(1, 0, 0), Vector3(0, 1, 0), Vector3(1, 1, 0), Vector3(0, 0, 1), Vector3(1, 0, 1)])
	var mesh := ArrayMesh.new()
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = tri
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 2, 1, 3, 3, 4, 0, 5, 5, 2])
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	arrays[Mesh.ARRAY_INDEX] = null
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, arrays)
	var holder := Node3D.new()
	holder.transform = Transform3D(Basis(Vector3.UP, 1.1).scaled(Vector3(2.0, 0.5, 3.0)), Vector3(-0.4, 0.2, 0.9))
	mount.add_child(holder)
	var hand := MeshInstance3D.new()
	hand.mesh = mesh
	hand.position = Vector3(0.1, 0.2, 0.3)
	holder.add_child(hand)
	var box := MeshInstance3D.new()
	box.mesh = BoxMesh.new()
	box.rotation = Vector3(0.2, 0.4, 0.6)
	holder.add_child(box)
	var empty := MeshInstance3D.new()
	empty.mesh = ArrayMesh.new()
	holder.add_child(empty)
	var old := _old_faces_of(holder, space)
	var now: PackedVector3Array = sight.faces_of(holder, space)
	_check(old.size() == 6 + 12 + 36 and now.to_byte_array() == old.to_byte_array(), "unindexed, indexed, primitive, line and empty surfaces under nested scales read as before", "%d vs %d" % [now.size(), old.size()])
	var bare: PackedVector3Array = sight.faces_of(hand, hand)
	_check(bare.to_byte_array() == _old_faces_of(hand, hand).to_byte_array(), "a mesh measured in its own space reads as before")
	mount.remove_child(holder)
	holder.free()


func _sight_fixture(name: String) -> Node3D:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_file(ProjectSettings.globalize_path(SIGHT_MESHES + name + ".glb"), state) != OK:
		return null
	return doc.generate_scene(state) as Node3D


## The faces_of walk this release replaced, kept here as the bit-exact reference.
static func _old_faces_of(node: Node, space: Node3D) -> PackedVector3Array:
	var out := PackedVector3Array()
	var stack: Array[Node] = [node]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		stack.append_array(n.get_children())
		var mi := n as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		var to_space := Transform3D.IDENTITY
		var walk: Node = mi
		while walk != null and walk != space:
			if walk is Node3D:
				to_space = (walk as Node3D).transform * to_space
			walk = walk.get_parent()
		for s in mi.mesh.get_surface_count():
			if mi.mesh is ArrayMesh and (mi.mesh as ArrayMesh).surface_get_primitive_type(s) != Mesh.PRIMITIVE_TRIANGLES:
				continue
			var arrays := mi.mesh.surface_get_arrays(s)
			if arrays.size() <= Mesh.ARRAY_INDEX:
				continue
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var index: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
			var moved := to_space * verts
			if index.is_empty():
				out.append_array(moved.slice(0, verts.size() / 3 * 3))
			else:
				for i in range(0, index.size() / 3 * 3):
					out.append(moved[index[i]])
	return out
