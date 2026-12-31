extends RefCounted

## A gun's sight line, measured from its own mesh, and the iron sight that marks it. No `class_name`: the weapon packs preload it by path (res://addons/gs_weapon/view/gs_weapon_iron_sight.gd).
## Aiming is the eye on a line through a rear and a front point on top of the gun, measured per model by casting rays down onto the mesh, not from its bounds.
## The sight is built, not found: the kit's guns have no readable sight, so a ring round a post and a notch rise from the gun's top to the line.

## The measure itself, as a job that can be stepped (see [method measure_job]); it holds the numbers below.
const SightLineJob := preload("gs_weapon_sight_line_job.gd")

## How far back along the gun the rear sight stands, from its back end. Behind the grip
## (0.30), where a rear sight is: further back, it was so close to the eye that the notch
## filled the middle of the screen.
const REAR_STATION := SightLineJob.REAR_STATION

## How far along the front sight stands: just short of the muzzle, clear of a brake or a tip.
const FRONT_STATION := SightLineJob.FRONT_STATION

## The ring's radius as a fraction of the gun's width, clamped (model metres).
const RING_OF_WIDTH := SightLineJob.RING_OF_WIDTH
const RING_MIN := SightLineJob.RING_MIN
const RING_MAX := SightLineJob.RING_MAX

## The ring's angular radius at full aim, which the view model sizes it to: what read right for the rifle's ring at 0.4
## of its width (the second pack's slimmer, real-sized guns drew one a third the size at that fraction).
## Clamped to [constant RING_FIT_MIN] - [constant RING_FIT_MAX] model metres.
const RING_DEGREES := 4.8
const RING_FIT_MIN := 0.02
const RING_FIT_MAX := 0.12


## Node names a model gives its own sight line (see [method from_marks]).
const MARK_REAR := "sight_rear"
const MARK_FRONT := "sight_front"


## Measures [param weapon]'s sight line in [param space] (the model's own space; [param forward] is the art's `model_forward`, +Y up).
## `{}` when there is nothing to measure, else `rear`/`front` (the sight points), `ring`, `top`, `rear_top`/`front_top`, `width`,
## `back` (the gun's back end along the line, to keep the stock off the near plane) and `rear_paint`/`front_paint` (`{material, uv}`).
static func measure(weapon: Node, space: Node3D, forward: Vector3) -> Dictionary:
	return ClassDB.class_call_static(&"GSSimRigHooks", &"iron_measure", weapon, space, forward)


## [method measure] as a job a prewarm can work a few milliseconds a frame (`job.step(usec)`, true when done, then `job.result`,
## the same Dictionary [method measure] returns). The mesh is read on the first step: keep it unchanged until the job is done.
static func measure_job(weapon: Node, space: Node3D, forward: Vector3) -> RefCounted:
	return GSSimRigHooks.sight_job(weapon, space, forward)


## The gun's vertical extent at [param fraction] of its length (0 stock, 1 muzzle), by rays down and up near the centre line:
## `{low, high, length}` in [param space], or `{}`. The hands use it, as the bounds include a scope or magazine they never touch.
## [param gathered] is the result of [method triangles_of], so several spans of one mesh walk it once.
static func span(weapon: Node, space: Node3D, forward: Vector3, fraction: float, gathered: Array[Dictionary] = []) -> Dictionary:
	var f := forward.normalized()
	if f == Vector3.ZERO or absf(f.dot(Vector3.UP)) > 0.5:
		return {}
	var side := Vector3.UP.cross(f).normalized()
	var triangles := gathered if not gathered.is_empty() else _triangles(weapon, space)
	if triangles.is_empty():
		return {}
	var t_min := INF
	var t_max := -INF
	var s_min := INF
	var s_max := -INF
	var y_min := INF
	var y_max := -INF
	for tri: Dictionary in triangles:
		for p: Vector3 in [tri.a, tri.b, tri.c]:
			t_min = minf(t_min, p.dot(f))
			t_max = maxf(t_max, p.dot(f))
			s_min = minf(s_min, p.dot(side))
			s_max = maxf(s_max, p.dot(side))
			y_min = minf(y_min, p.y)
			y_max = maxf(y_max, p.y)
	var length := t_max - t_min
	if length <= 0.0:
		return {}
	var low := INF
	var high := -INF
	var centre := (s_min + s_max) * 0.5
	var width := s_max - s_min
	for shift: float in [0.0, -0.02, 0.02, -0.04, 0.04]:
		for lateral: float in [0.0, -0.15, 0.15]:
			var at := f * (lerpf(t_min, t_max, fraction) + shift * length) + side * (centre + lateral * width)
			for tri: Dictionary in triangles:
				var up: Variant = Geometry3D.ray_intersects_triangle(at + Vector3.DOWN * (at.y - y_min + 1.0), Vector3.UP, tri.a, tri.b, tri.c)
				if up != null:
					low = minf(low, (up as Vector3).y)
				var down: Variant = Geometry3D.ray_intersects_triangle(at + Vector3.UP * (y_max - at.y + 1.0), Vector3.DOWN, tri.a, tri.b, tri.c)
				if down != null:
					high = maxf(high, (down as Vector3).y)
	if low == INF or high == -INF:
		return {}
	return {"low": low, "high": high, "length": length}


## The line a model marks for itself: nodes [constant MARK_REAR] and [constant MARK_FRONT] (real modelled sights, e.g.
## a pack's baked carbine) in [param space]; empty without marks. Used as is: no ring fitted, no sight built,
## because the model's own sights are what the eye lines up.
static func from_marks(weapon: Node, space: Node3D, forward: Vector3) -> Dictionary:
	return ClassDB.class_call_static(&"GSSimRigHooks", &"iron_marks", weapon, space, forward)


## [param line] with a ring of radius [param ring] (model metres): the ring's centre is the
## line, standing on the highest top between the sights, so the line's height follows it.
## The view model sizes the ring by how far from the eye it ends up (see [constant RING_DEGREES]).
static func with_ring(line: Dictionary, ring: float) -> Dictionary:
	return ClassDB.class_call_static(&"GSSimRigHooks", &"iron_ring", line, ring)


## The sight itself: a node of meshes in the same space the line was measured in.
static func build(line: Dictionary, forward: Vector3) -> Node3D:
	return GSSimRigHooks.iron_build(line, forward)


## Every triangle of every mesh under [param node], in [param space]'s coordinates, as bare corners (three to a triangle),
## no Dictionary per triangle: what [method spans] reads. Same walk and skips as [method triangles_of]; corners expanded
## natively (SurfaceTool.deindex), not [method Mesh.get_faces], which snaps them to 0.1 mm.
static func faces_of(node: Node, space: Node3D) -> PackedVector3Array:
	return ClassDB.class_call_static(&"GSSimRigHooks", &"iron_faces", node, space)


## How much wider than a triangle's own footprint a ray's x and z may sit and still be tried.
const FOOTPRINT_SLACK := 0.0001

const SpanJob := preload("gs_weapon_span_job.gd")


## [method span] for several [param fractions] of one mesh at once, from [method faces_of], the same answers
## (`{low, high, length}` or `{}` each) without a Dictionary per triangle and without a ray test per triangle:
## each ray is tried on the triangles whose footprint holds it.
static func spans(faces: PackedVector3Array, forward: Vector3, fractions: Array) -> Array:
	return ClassDB.class_call_static(&"GSSimRigHooks", &"iron_spans", faces, forward, fractions)


## [method spans] as a job a prewarm can work a few milliseconds a frame (`job.step(usec)`, true when done, then `job.result`).
static func spans_job(faces: PackedVector3Array, forward: Vector3, fractions: Array) -> RefCounted:
	return SpanJob.new(faces, forward, fractions)


## Whether surface [param s] of [param mesh] is a triangle list. Only [ArrayMesh] says (a [PrimitiveMesh] such as an
## attachment's [BoxMesh] has no [code]surface_get_primitive_type[/code]: calling it was a script error per fitting);
## every built-in primitive is triangles except [PointMesh].
static func _is_triangles(mesh: Mesh, s: int) -> bool:
	return SightLineJob.is_triangles(mesh, s)


## Every triangle under [param node], in [param space], with its surface's material and the mean of its corners' UVs
## (the kit paints with one colour atlas, so a face's UVs sit in one swatch).
static func triangles_of(node: Node, space: Node3D) -> Array[Dictionary]:
	return _triangles(node, space)


static func _triangles(node: Node, space: Node3D) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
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
			if not _is_triangles(mi.mesh, s):
				continue
			var arrays := mi.mesh.surface_get_arrays(s)
			if arrays.size() <= Mesh.ARRAY_INDEX:
				continue
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV] if arrays[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array()
			var index: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
			var material := mi.get_active_material(s)
			var count := index.size() if not index.is_empty() else verts.size()
			for i in range(0, count - 2, 3):
				var ia := index[i] if not index.is_empty() else i
				var ib := index[i + 1] if not index.is_empty() else i + 1
				var ic := index[i + 2] if not index.is_empty() else i + 2
				var uv := Vector2.ZERO
				if uvs.size() == verts.size():
					uv = (uvs[ia] + uvs[ib] + uvs[ic]) / 3.0
				out.append({
					"a": to_space * verts[ia], "b": to_space * verts[ib], "c": to_space * verts[ic],
					"material": material, "uv": uv,
				})
	return out


## The corners' UVs spread round the swatch's point: one shared UV has zero derivatives, and the view material's
## anisotropic filter (SightFit.sharpen) turns those into per-pixel black and white speckle on llvmpipe.
const UV_SPREAD := 0.001
const UV_CORNERS: Array[Vector2] = [Vector2(-1, -1), Vector2(-1, 1), Vector2(1, 1), Vector2(1, -1)]
