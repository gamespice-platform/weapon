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


## The ragdoll part of [param ragdolls] nearest [param at], within [param reach] metres, or null.
## [param ragdolls] is untyped because it may be freed already, which a typed parameter refuses.
# hot-script: while a stuck knife looks for its body, under a second
static func nearest_part(ragdolls: Variant, at: Vector3, reach: float) -> Node3D:
	if ragdolls == null or not is_instance_valid(ragdolls) or not ragdolls.has_method(&"live"):  # perf-lint: allow dynamic_call the game's ragdolls, only until a stuck knife finds its body
		return null
	var best: Node3D = null
	var best_d := reach
	for doll in ragdolls.call(&"live"):  # perf-lint: allow dynamic_call the game's ragdolls, only until a stuck knife finds its body
		if doll == null or not is_instance_valid(doll) or not doll.has_method(&"part_nodes"):  # perf-lint: allow dynamic_call the game's ragdolls, only until a stuck knife finds its body
			continue
		for part in doll.call(&"part_nodes"):  # perf-lint: allow dynamic_call the game's ragdolls, only until a stuck knife finds its body
			if part is Node3D and is_instance_valid(part):
				var d: float = (part as Node3D).global_position.distance_to(at)
				if d < best_d:
					best_d = d
					best = part
	return best


## Blood behind and below a knife that struck a body at [param at].
# hot-script: once a knife that sticks
static func bleed(blood: Variant, at: Vector3, facing: Vector3) -> void:
	if blood == null or not is_instance_valid(blood):
		return
	if blood.has_method(&"splat_behind"):  # perf-lint: allow dynamic_call the game's blood layer, once a knife that sticks
		var _behind: Variant = blood.call(&"splat_behind", at - facing * 0.5, at, 3.0, 0.8)  # perf-lint: allow dynamic_call the game's blood layer, once a knife that sticks
	if blood.has_method(&"splat_below"):  # perf-lint: allow dynamic_call the game's blood layer, once a knife that sticks
		var _pool: Variant = blood.call(&"splat_below", at, 3.0, 0.2, 0.7)  # perf-lint: allow dynamic_call the game's blood layer, once a knife that sticks


## The wound drawn round a stuck blade.
# hot-script: once a knife that sticks
static func wound() -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radius = 0.055
	mesh.height = 0.11
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.32, 0.01, 0.01)
	mat.roughness = 0.25
	mesh.material = mat
	var mark := MeshInstance3D.new()
	mark.mesh = mesh
	mark.scale = Vector3(1.0, 1.0, 0.35)
	return mark
