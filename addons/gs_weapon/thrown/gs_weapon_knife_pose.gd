extends RefCounted
## Where a drawn knife points and how big its model is, for [GSWeaponKnives]. No class_name: only that script loads it.


## The model's mesh extent in its own space.
static func bounds(model: Node3D) -> AABB:
	var out: Variant = bounds_under(model, model.global_transform.affine_inverse(), null)
	return out if out != null else AABB(Vector3(-0.01, -0.02, -0.15), Vector3(0.02, 0.04, 0.3))


## [param acc] (an AABB, or null for none yet) merged with the mesh extents of [param n] and everything under it.
static func bounds_under(n: Node, inv: Transform3D, acc: Variant) -> Variant:
	if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
		var mi := n as MeshInstance3D
		var box := inv * mi.global_transform * mi.mesh.get_aabb()
		acc = box if acc == null else (acc as AABB).merge(box)
	for i in n.get_child_count():
		acc = bounds_under(n.get_child(i), inv, acc)
	return acc


## A basis whose -Z is [param forward].
static func basis_along(forward: Vector3) -> Basis:
	var f := forward.normalized()
	var up := Vector3.UP if absf(f.dot(Vector3.UP)) < 0.98 else Vector3.RIGHT
	return Basis.looking_at(f, up)
