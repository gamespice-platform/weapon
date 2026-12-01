extends "gs_weapon_slice_job.gd"

## [method IronSight.measure] as a job that can stop part way and go on in a later frame (see gs_weapon_slice_job.gd): the same
## line, float for float, or `{}`. A throwable's measure was one 52-83 ms call, most of it a Dictionary per triangle. Here the
## corners are gathered natively ([method gather]), the extents and the footprint grid walk packed arrays, and a face's material
## and UV are worked out only for the faces a ray picks. No `class_name`: preloaded by path. It does not preload the iron sight
## (the iron sight preloads it), so the ring is [method ring_line] here and `IronSight.with_ring` calls it.

## How far back and forward along the gun the sights stand (IronSight.REAR_STATION / FRONT_STATION).
const REAR_STATION := 0.35
const FRONT_STATION := 0.88

## The ring's radius as a fraction of the gun's width, clamped (IronSight.RING_OF_WIDTH / RING_MIN / RING_MAX).
const RING_OF_WIDTH := 0.40
const RING_MIN := 0.03
const RING_MAX := 0.07

## How much wider than a triangle's own footprint a ray's x and z may sit and still be tried.
const FOOTPRINT_SLACK := 0.0001

## Grid cells along the longer side of the footprint.
const GRID_CELLS := 24

## Steps of the clearance sweep between the sights, and its lateral offsets as fractions of the width.
const SWEEP_STEPS := 25
const SWEEP_OFFSETS: Array[float] = [-0.2, 0.0, 0.2]

## Lateral and along-the-gun search round a station when no face is straight under it.
const NEAR_LATERALS: Array[float] = [0.0, -0.12, 0.12, -0.25, 0.25]
const NEAR_SHIFTS := 9

## The line; filled when [method step] reports done (or [method run] returns). `{}` when there is nothing to measure.
var result: Dictionary = {}

var _weapon: Node
var _space: Node3D
var _forward: Vector3
var _f: Vector3
var _side: Vector3
var _faces := PackedVector3Array()
## Per surface read: `{first, index, uvs, verts, material}` (first = its first triangle in [member _faces]).
var _paints: Array[Dictionary] = []
var _y_max := -INF
var _width := 0.0
var _centre := 0.0
var _length := 0.0
var _cells := {}
var _x0 := 0.0
var _z0 := 0.0
var _size := 0.0
var _nx := 0
var _nz := 0
var _turns := 0


func _init(weapon: Node, space: Node3D, forward: Vector3) -> void:
	_weapon = weapon
	_space = space
	_forward = forward


## Every triangle corner of the meshes under [param node], in [param space] (three to a triangle, in walk order): each surface's
## corners moved in one transform and expanded through its index by [method SurfaceTool.deindex], the same floats in the same order
## as appending them one index at a time. Not [method Mesh.get_faces]: it snaps every corner to 0.1 mm.
## Given an Array as [param paints], appends one `{first, index, uvs, verts, material}` per surface read, for [method paint_of].
static func gather(node: Node, space: Node3D, paints: Variant = null) -> PackedVector3Array:
	var out := PackedVector3Array()
	var keep := paints is Array
	var stack: Array[Node] = [node]
	var tool := SurfaceTool.new()
	var only := []
	only.resize(Mesh.ARRAY_MAX)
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
		var mesh := mi.mesh
		for s in mesh.get_surface_count():
			if not is_triangles(mesh, s):
				continue
			var arrays := mesh.surface_get_arrays(s)
			if arrays.size() <= Mesh.ARRAY_INDEX:
				continue
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var index: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
			if keep:
				var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV] if arrays[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array()
				(paints as Array).append({"first": out.size() / 3, "index": index, "uvs": uvs, "verts": verts.size(),
					"material": mi.get_active_material(s)})
			var moved := to_space * verts
			if index.is_empty():
				out.append_array(moved.slice(0, moved.size() / 3 * 3))
				continue
			var whole := index.size() / 3 * 3
			if whole == 0:
				continue
			only[Mesh.ARRAY_VERTEX] = moved
			only[Mesh.ARRAY_INDEX] = index.slice(0, whole) if whole < index.size() else index
			tool.create_from_arrays(only, Mesh.PRIMITIVE_TRIANGLES)
			tool.deindex()
			out.append_array(tool.commit_to_arrays()[Mesh.ARRAY_VERTEX])
	return out


## Whether surface [param s] of [param mesh] is a triangle list. Only [ArrayMesh] says (a [PrimitiveMesh] has no
## [code]surface_get_primitive_type[/code]); every built-in primitive is triangles except [PointMesh].
static func is_triangles(mesh: Mesh, s: int) -> bool:
	if mesh is ArrayMesh:
		return (mesh as ArrayMesh).surface_get_primitive_type(s) == Mesh.PRIMITIVE_TRIANGLES
	return not mesh is PointMesh


## Triangle [param i]'s surface material and the mean of its corners' UVs (zero when the surface's UVs do not match its
## vertices), from the [param paints] [method gather] filled: `{material, uv}`.
static func paint_of(paints: Array[Dictionary], i: int) -> Dictionary:
	var at := 0
	while at + 1 < paints.size() and int(paints[at + 1].first) <= i:
		at += 1
	var surface: Dictionary = paints[at]
	var k: int = (i - int(surface.first)) * 3
	var index: PackedInt32Array = surface.index
	var uvs: PackedVector2Array = surface.uvs
	var ia := index[k] if not index.is_empty() else k
	var ib := index[k + 1] if not index.is_empty() else k + 1
	var ic := index[k + 2] if not index.is_empty() else k + 2
	var uv := Vector2.ZERO
	if uvs.size() == int(surface.verts):
		uv = (uvs[ia] + uvs[ib] + uvs[ic]) / 3.0
	return {"material": surface.material, "uv": uv}


## [param line] with a ring of radius [param ring] (model metres): the ring's centre is the line, standing on the highest top
## between the sights, so the line's height follows it. What `IronSight.with_ring` does.
static func ring_line(line: Dictionary, ring: float) -> Dictionary:
	var out := line.duplicate()
	var height: float = float(line.top) + ring * 0.9
	for key: String in ["rear", "front", "back"]:
		var p: Vector3 = line[key]
		out[key] = Vector3(p.x, height, p.z)
	out["ring"] = ring
	return out


func _work() -> void:
	_f = _forward.normalized()
	if _f == Vector3.ZERO or absf(_f.dot(Vector3.UP)) > 0.5:
		return
	_side = Vector3.UP.cross(_f).normalized()
	_faces = gather(_weapon, _space, _paints)
	_weapon = null
	_space = null
	if _faces.is_empty():
		return
	await _yield_if_spent()

	# Extents along the gun, across it and up, and the x-z box of the footprint grid, corner by corner in the old order
	# (a Basis row dot is the same products summed the same way as Vector3.dot).
	var dotted := Transform3D(Basis(_f, _side, Vector3.UP).transposed(), Vector3.ZERO) * _faces
	var lo := Vector3(INF, INF, INF)
	var hi := Vector3(-INF, -INF, -INF)
	var box_lo := Vector3(INF, INF, INF)
	var box_hi := Vector3(-INF, -INF, -INF)
	for i in _faces.size():
		var q := dotted[i]
		lo = lo.min(q)
		hi = hi.max(q)
		var p := _faces[i]
		box_lo = box_lo.min(p)
		box_hi = box_hi.max(p)
		if i % CHECK_EVERY == CHECK_EVERY - 1:
			await _yield_if_spent()
	dotted = PackedVector3Array()
	var t_min := lo.x
	var t_max := hi.x
	_y_max = hi.z
	_length = t_max - t_min
	_width = hi.y - lo.y
	if _length <= 0.0 or _width <= 0.0:
		return
	_centre = (lo.y + hi.y) * 0.5

	await _bin(box_lo, box_hi)
	var rear: Dictionary = await _top_near(_centre, lerpf(t_min, t_max, REAR_STATION))
	var front: Dictionary = await _top_near(_centre, lerpf(t_min, t_max, FRONT_STATION))
	if rear.is_empty() or front.is_empty():
		return

	# The line clears everything between the two sights: the eye looks along it, and a fin
	# or a drum above it would stand in front of the front sight.
	var top := maxf(rear.y, front.y)
	for i in range(SWEEP_STEPS):
		var t := lerpf(rear.t, front.t, i / float(SWEEP_STEPS - 1))
		for off: float in SWEEP_OFFSETS:
			var hit: Dictionary = await _top_at(_centre + off * _width, t)
			if not hit.is_empty():
				top = maxf(top, hit.y)

	var ring := clampf(_width * RING_OF_WIDTH, RING_MIN, RING_MAX)
	result = ring_line({
		"rear": _f * float(rear.t) + _side * _centre,
		"front": _f * float(front.t) + _side * _centre,
		"back": _f * t_min + _side * _centre,
		"top": top,
		"rear_top": rear.y,
		"front_top": front.y,
		"width": _width,
		"rear_paint": paint_of(_paints, rear.i),
		"front_paint": paint_of(_paints, front.i),
	}, ring)
	_faces = PackedVector3Array()
	_cells = {}
	_paints.clear()


## The triangles binned, in order, by the cells of an x-z grid their footprints ([constant FOOTPRINT_SLACK] wider) touch:
## a vertical ray tries only its own cell's triangles, the same test on all that can hold it, so the answer is the same.
func _bin(box_lo: Vector3, box_hi: Vector3) -> void:
	_x0 = box_lo.x
	_z0 = box_lo.z
	_size = maxf(maxf(box_hi.x - box_lo.x, box_hi.z - box_lo.z) / GRID_CELLS, 0.000001)
	_nx = int((box_hi.x - box_lo.x) / _size) + 1
	_nz = int((box_hi.z - box_lo.z) / _size) + 1
	for i in _faces.size() / 3:
		var a := _faces[i * 3]
		var b := _faces[i * 3 + 1]
		var c := _faces[i * 3 + 2]
		var x0 := clampi(floori((minf(a.x, minf(b.x, c.x)) - FOOTPRINT_SLACK - _x0) / _size), 0, _nx - 1)
		var x1 := clampi(floori((maxf(a.x, maxf(b.x, c.x)) + FOOTPRINT_SLACK - _x0) / _size), 0, _nx - 1)
		var z0 := clampi(floori((minf(a.z, minf(b.z, c.z)) - FOOTPRINT_SLACK - _z0) / _size), 0, _nz - 1)
		var z1 := clampi(floori((maxf(a.z, maxf(b.z, c.z)) + FOOTPRINT_SLACK - _z0) / _size), 0, _nz - 1)
		for cz in range(z0, z1 + 1):
			for cx in range(x0, x1 + 1):
				# A PackedInt32Array read from a Dictionary is a copy: append to it, then store it back.
				var key := cz * _nx + cx
				var members: PackedInt32Array = _cells.get(key, PackedInt32Array())
				members.append(i)
				_cells[key] = members
		if i % CHECK_EVERY == CHECK_EVERY - 1:
			await _yield_if_spent()


## The highest face straight down at (lateral [param s], along [param t]): `{y, t, i}` (i its triangle), or `{}`.
## The first of equal heights in triangle order wins.
func _top_at(s: float, t: float) -> Dictionary:
	var at := _f * t + _side * s
	var cx := clampi(floori((at.x - _x0) / _size), 0, _nx - 1)
	var cz := clampi(floori((at.z - _z0) / _size), 0, _nz - 1)
	var key := cz * _nx + cx
	if not _cells.has(key):
		return {}
	var from := at + Vector3.UP * (_y_max + 1.0)
	var best := -1
	var best_y := 0.0
	var members: PackedInt32Array = _cells[key]
	for i in members:
		var hit: Variant = Geometry3D.ray_intersects_triangle(from, Vector3.DOWN, _faces[i * 3], _faces[i * 3 + 1], _faces[i * 3 + 2])
		_turns += 1
		if _turns % CHECK_EVERY == 0:
			await _yield_if_spent()
		if hit == null:
			continue
		var y: float = (hit as Vector3).y
		if best < 0 or y > best_y:
			best = i
			best_y = y
	if best < 0:
		return {}
	return {"y": best_y, "t": t, "i": best}


## [method _top_at] at the station, or the nearest station a few centimetres either side with a face under it (a gap
## between parts), failing that the same a little either side of the centre line (a middle gap, like a tank beside a barrel).
func _top_near(s: float, t: float) -> Dictionary:
	for lateral: float in NEAR_LATERALS:
		for k in range(NEAR_SHIFTS):
			var shift := _length * 0.015 * ceilf(k / 2.0) * (1.0 if k % 2 == 1 else -1.0)
			var hit: Dictionary = await _top_at(s + lateral * _width, t + shift)
			if not hit.is_empty():
				return hit
	return {}
