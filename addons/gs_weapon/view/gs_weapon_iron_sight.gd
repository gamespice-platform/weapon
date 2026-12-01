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
	var job := SightLineJob.new(weapon, space, forward)
	job.run()
	return job.result


## [method measure] as a job a prewarm can work a few milliseconds a frame (`job.step(usec)`, true when done, then `job.result`,
## the same Dictionary [method measure] returns). The mesh is read on the first step: keep it unchanged until the job is done.
static func measure_job(weapon: Node, space: Node3D, forward: Vector3) -> RefCounted:
	return SightLineJob.new(weapon, space, forward)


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
	var rear := weapon.find_child(MARK_REAR, true, false) as Node3D
	var front := weapon.find_child(MARK_FRONT, true, false) as Node3D
	if rear == null or front == null:
		return {}
	var to_space := space.global_transform.affine_inverse()
	var r := to_space * rear.global_transform.origin
	var fr := to_space * front.global_transform.origin
	# The back end, for the eye relief: the furthest point behind the rear mark along forward.
	var f := forward.normalized()
	var back_t := r.dot(f)
	for tri: Dictionary in _triangles(weapon, space):
		for p: Vector3 in [tri.a, tri.b, tri.c]:
			back_t = minf(back_t, p.dot(f))
	return {"rear": r, "front": fr, "back": r + f * (back_t - r.dot(f)), "marked": true}


## [param line] with a ring of radius [param ring] (model metres): the ring's centre is the
## line, standing on the highest top between the sights, so the line's height follows it.
## The view model sizes the ring by how far from the eye it ends up (see [constant RING_DEGREES]).
static func with_ring(line: Dictionary, ring: float) -> Dictionary:
	return SightLineJob.ring_line(line, ring)


## The sight itself: a node of meshes in the same space the line was measured in.
static func build(line: Dictionary, forward: Vector3) -> Node3D:
	var root := Node3D.new()
	root.name = "Sight"
	if line.is_empty():
		return root
	var f := forward.normalized()
	var up := Vector3.UP
	var side := up.cross(f).normalized()
	var r: float = line.ring
	var rear: Vector3 = line.rear
	var front: Vector3 = line.front
	var front_drop: float = front.y - float(line.front_top)

	# Front: a post from the gun's top to the line, its tip on the line, inside a ring on a
	# foot. Thin enough that the post reads as a point and the ring as a circle round it.
	var st := _begin()
	var post_w := r * 0.28
	var post_h := front_drop + post_w * 0.5
	_box(st, front + up * (post_w * 0.5 - post_h * 0.5), side, up, f,
		Vector3(post_w, post_h, post_w * 1.2), line.front_paint.uv)
	var foot_h := maxf(front_drop - r * 0.7, r * 0.15)
	_box(st, front - up * (front_drop - foot_h * 0.5), side, up, f,
		Vector3(r * 1.5, foot_h, r * 0.6), line.front_paint.uv)
	var segments := 16
	var tube := r * 0.24
	for i in segments:
		var a := TAU * (i + 0.5) / segments
		var radial := side * cos(a) + up * sin(a)
		var tangent := side * -sin(a) + up * cos(a)
		_box(st, front + radial * (r - tube * 0.5), tangent, radial, f,
			Vector3(TAU * r / segments * 1.08, tube, r * 0.45), line.front_paint.uv)
	root.add_child(_commit(st, "Front", line.front_paint.material))

	# Rear: a low notch, ears below the line. At half the front's distance from the eye it draws twice the size, so ears up
	# to the line hid the ring's bottom and filled the screen; kept low it sits under the ring and the front post rises out of it.
	st = _begin()
	var notch := r * 0.9
	var ear_w := r * 0.5
	var ear_top := rear.y - r * 0.5
	var notch_bottom := rear.y - r * 0.85
	var base_bottom := minf(float(line.rear_top), notch_bottom - r * 0.1)
	_box(st, rear + up * ((base_bottom + notch_bottom) * 0.5 - rear.y), side, up, f,
		Vector3(notch + ear_w * 2.0, notch_bottom - base_bottom, r * 0.8), line.rear_paint.uv)
	for s: float in [-1.0, 1.0]:
		var c := rear + side * s * (notch * 0.5 + ear_w * 0.5)
		c.y = (notch_bottom + ear_top) * 0.5
		_box(st, c, side, up, f, Vector3(ear_w, ear_top - notch_bottom, r * 0.8), line.rear_paint.uv)
	root.add_child(_commit(st, "Rear", line.rear_paint.material))
	return root


## Every triangle of every mesh under [param node], in [param space]'s coordinates, as bare corners (three to a triangle)
## with no per-triangle Dictionary: what [method spans] reads. Same walk and skips as [method triangles_of]. Each surface's corners are
## moved in one transform and expanded through its index natively (SurfaceTool.deindex), the same floats in the same order as the
## script walk that appended one index at a time. Not [method Mesh.get_faces], which snaps corners to 0.1 mm.
static func faces_of(node: Node, space: Node3D) -> PackedVector3Array:
	return SightLineJob.gather(node, space)


## How much wider than a triangle's own footprint a ray's x and z may sit and still be tried.
const FOOTPRINT_SLACK := 0.0001

const SpanJob := preload("gs_weapon_span_job.gd")


## [method span] for several [param fractions] of one mesh at once, from [method faces_of], the same answers
## (`{low, high, length}` or `{}` each) without a Dictionary per triangle and without a ray test per triangle:
## each ray is tried on the triangles whose footprint holds it.
static func spans(faces: PackedVector3Array, forward: Vector3, fractions: Array) -> Array:
	var job := SpanJob.new(faces, forward, fractions)
	job.run()
	return job.result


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


static func _begin() -> SurfaceTool:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	return st


static func _commit(st: SurfaceTool, name: String, material: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = name
	mi.mesh = st.commit()
	if material != null:
		mi.mesh.surface_set_material(0, material)
	return mi


## A box at [param c] with axes [param x], [param y], [param z] and full [param size], every
## corner within [constant UV_SPREAD] of [param uv] so it takes the one colour of the swatch under it.
static func _box(st: SurfaceTool, c: Vector3, x: Vector3, y: Vector3, z: Vector3, size: Vector3, uv: Vector2) -> void:
	var ax := [x.normalized() * size.x * 0.5, y.normalized() * size.y * 0.5, z.normalized() * size.z * 0.5]
	# Each face: its outward normal axis and two in-plane axes with a × b = n, so
	# (-a-b, -a+b, +a+b, +a-b) runs clockwise seen from outside, Godot's front face.
	for i in 3:
		for sgn: float in [1.0, -1.0]:
			var n: Vector3 = ax[i] * sgn
			var a: Vector3 = ax[(i + 1) % 3]
			var b: Vector3 = ax[(i + 2) % 3]
			if a.cross(b).dot(n) < 0.0:
				b = -b
			var centre := c + n
			var corners := [centre - a - b, centre - a + b, centre + a + b, centre + a - b]
			var normal := n.normalized()
			for k: int in [0, 1, 2, 0, 2, 3]:
				st.set_normal(normal)
				st.set_uv(uv + UV_CORNERS[k] * UV_SPREAD)
				st.add_vertex(corners[k])
