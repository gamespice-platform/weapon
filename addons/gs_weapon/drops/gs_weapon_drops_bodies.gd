extends GSSimWeaponDropsNode

## The bodies half of [GSWeaponDrops]: building, fitting and parking the rigid bodies a dropped weapon is.
## The drops layer extends this; use [GSWeaponDrops].

## The box of a weapon with no model.
const DEFAULT_SIZE := Vector3(0.12, 0.14, 0.7)
## Spare bodies kept per weapon for reuse.
const MAX_PARKED := 8
var rules: GSWeaponDropRules = GSWeaponDropRules.new()
## False on a headless server: no visuals are built.
var draws: bool = true
## [code]look_of.call(weapon_id) -> Node3D[/code] or null for a plain box.
var look_of: Callable = Callable()
## What a dropped weapon collides with.
var collision_mask: int = 1
var _entries: Dictionary = {}   ## int -> Dictionary {body, state, age, rest, owner, order, team}
var _fits: Dictionary = {}   ## StringName -> [size, centre] of a weapon's model box
## StringName -> Array of [body, size]: bodies out of the tree, reused by the next drop of that weapon (no model rebuilt).
var _parked: Dictionary = {}
var _material: PhysicsMaterial = null
## Bumped on every change a reader of [method GSWeaponDrops.snapshot] could see (see [method GSWeaponDrops.revision]).
var _revision: int = 0
## The physics frame [method GSWeaponDrops.revision] last counted moving drops in.
var _revision_frame: int = -1
## Bumped only when a drop is added or removed or its state (weapon, ammunition) changes, never on a move (see
## [method GSWeaponDrops.contents_revision]).
var _contents_revision: int = 0
## The box is fixed once built, so both reads are cached on the body.
func _half_extents(body: RigidBody3D) -> Vector3:
	if body.has_meta(&"half_extents"):
		return body.get_meta(&"half_extents")
	var half := Vector3(0.06, 0.07, 0.35)
	for c in body.get_children():
		if c is CollisionShape3D and (c as CollisionShape3D).shape is BoxShape3D:
			half = ((c as CollisionShape3D).shape as BoxShape3D).size * 0.5
			break
	body.set_meta(&"half_extents", half)
	return half


func _centre(body: RigidBody3D) -> Vector3:
	if body.has_meta(&"shape_centre"):
		return body.get_meta(&"shape_centre")
	var centre := Vector3.ZERO
	for c in body.get_children():
		if c is CollisionShape3D:
			centre = (c as CollisionShape3D).position
			break
	body.set_meta(&"shape_centre", centre)
	return centre


## Builds the body, model and box for [param weapon] at [param at] and adds it to the tree. Returns [body, size].
func _build(weapon: StringName, at: Transform3D) -> Array:
	var body := RigidBody3D.new()
	body.collision_layer = 0
	body.collision_mask = collision_mask
	body.linear_damp = 0.15
	body.angular_damp = 1.2
	body.set_meta(&"weapon", weapon)
	body.set_meta(&"draws", draws)
	_configure(body)
	add_child(body)
	body.global_transform = at
	var look: Node3D = look_of.call(weapon) if look_of.is_valid() and (draws or not _fits.has(weapon)) else null
	var size := DEFAULT_SIZE
	var centre := Vector3.ZERO
	if look == null and _fits.has(weapon):
		size = _fits[weapon][0]
		centre = _fits[weapon][1]
	if look != null:
		# A server draws nothing but must rest the same box a client's model fills, or the client's
		# mesh sinks into (or floats off) the floor where the server's box came to rest.
		body.add_child(look)
		var fit := _fit_of(weapon, look)
		size = fit[0]
		centre = fit[1]
		var shrink := _fit_scale(size)
		if draws and shrink != 1.0:
			look.scale *= shrink
		if not draws:
			# Never drawn, so the renderer first reads its materials as it frees it, after the meshes let go of them
			# ("material" is null): with no mesh it reads none.
			look.propagate_call(&"set_mesh", [null])
			look.free()
	var factor := _fit_scale(size)
	size *= factor
	centre *= factor
	body.add_child(_shape(size, centre))
	if draws and look == null:
		var mesh := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = size
		mesh.mesh = bm
		body.add_child(mesh)
	return [body, size]


## Applies the current rules to a new or reused body, so a cvar changed between drops still takes.
func _configure(body: RigidBody3D) -> void:
	body.mass = rules.mass
	# One material per setting, shared by every body, rather than a Resource per drop.
	if _material == null or _material.friction != rules.friction or _material.bounce != rules.bounce:
		_material = PhysicsMaterial.new()
		_material.friction = rules.friction
		_material.bounce = rules.bounce
	body.physics_material_override = _material


## Builds [param count] bodies of [param weapon] now and keeps them out of the tree for the next drops, so the first throw does not pay for the model. Call under the loading cover.
func prewarm(weapon: StringName, count: int = 1) -> void:
	for _i in mini(count, MAX_PARKED):
		var built := _build(weapon, Transform3D.IDENTITY)
		_park(built[0], weapon, built[1])


func _park(body: RigidBody3D, weapon: StringName, size: Vector3) -> void:
	var parked: Array = _parked.get(weapon, [])
	if parked.size() >= MAX_PARKED:
		body.queue_free() if body.is_inside_tree() else body.free()
		return
	body.freeze = true
	body.linear_velocity = Vector3.ZERO
	body.angular_velocity = Vector3.ZERO
	if body.get_parent() != null:
		body.get_parent().remove_child(body)
	parked.append([body, size])
	_parked[weapon] = parked


## The collision box [size, centre] of [param look] (inside the tree), measured once per weapon.
func _fit_of(weapon: StringName, look: Node3D) -> Array:
	if _fits.has(weapon):
		return _fits[weapon]
	var box := _bounds(look)
	var fit: Array = [box.size.max(Vector3.ONE * 0.06), box.get_center()] if box.size.length() > 0.05 else [DEFAULT_SIZE, Vector3.ZERO]
	_fits[weapon] = fit
	return fit


## What a model whose box is [param size] is scaled by so its longest side is [member GSWeaponDropRules.model_length]
## (a world model is drawn oversized for a hand); 1 when it already fits or the rule is 0.
func _fit_scale(size: Vector3) -> float:
	var longest := maxf(size.x, maxf(size.y, size.z))
	var cap := rules.model_length_m()
	if cap <= 0.0 or longest <= cap:
		return 1.0
	return cap / longest


func _shape(size: Vector3, centre: Vector3) -> CollisionShape3D:
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	shape.position = centre
	return shape


func _bounds(root: Node3D) -> AABB:
	var out := AABB()
	var first := true
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is MeshInstance3D and n.has_method(&"get_aabb"):
			var m := n as MeshInstance3D
			var rel := root.global_transform.affine_inverse() * m.global_transform if root.is_inside_tree() else m.transform
			var box := rel * m.get_aabb()
			out = box if first else out.merge(box)
			first = false
		stack.append_array(n.get_children())
	return out


## A number that only grows, and changes whenever a drop is added or removed or has its state (weapon, ammunition)
## changed, never when one only moves, rests or is woken: equal reads saw the same [method snapshot] ids, states and
## teams in order. A reader that packs rows keeps them and refreshes positions via [method positions_of] (API 68).
func contents_revision() -> int:
	return _contents_revision
