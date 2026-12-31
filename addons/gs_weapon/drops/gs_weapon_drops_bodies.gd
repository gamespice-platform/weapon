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
	return GSSimWeaponTicks.build_drop(self, weapon, at)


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


## A number that only grows, and changes whenever a drop is added or removed or has its state (weapon, ammunition)
## changed, never when one only moves, rests or is woken: equal reads saw the same [method snapshot] ids, states and
## teams in order. A reader that packs rows keeps them and refreshes positions via [method positions_of] (API 68).
func contents_revision() -> int:
	return _contents_revision
