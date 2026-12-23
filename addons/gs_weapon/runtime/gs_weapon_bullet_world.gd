class_name GSWeaponBulletWorld
extends RefCounted

## What simulated bullets can meet, handed to GameSpice Sim in one call: GameSpice Combat's physics world and the bounds
## of its hitbox sets. Give it to [method GSWeaponBullets.use_world] with a cast that asks the same trace and sets.

## The methods of a trace that decide what a ray meets. A trace class that overrides one keeps its bullets in script,
## except that `_world_ray` may differ when the class has `batch_mask() -> int`, every layer its world ray ever tests.
## A trace with a `ray_observer` needs `watched_bounds() -> Array`: `[centres, radii]` of all that observer acts on,
## or empty when the trace cannot say. A bullet near one is the script's, and only its rays reach the observer.
const RAY_HOOKS: PackedStringArray = ["ray"]
const WORLD_HOOKS: PackedStringArray = ["_world_ray"]

var combat: GSCombatManager = null

## One row per hitbox set, reused.
var _centres := PackedVector3Array()
var _radii := PackedFloat64Array()


static func of(manager: GSCombatManager) -> GSWeaponBulletWorld:
	var world := new()
	world.combat = manager
	return world


## Hands [param native] (a `GSSimBulletFlight`) the world as it stands now. False when only the script can cast here.
func aim(native: RefCounted) -> bool:
	var trace: GSTracePhysics = combat.trace as GSTracePhysics if is_instance_valid(combat) else null
	if trace == null or trace._world == null:
		return false
	if GSNativeHooks.overridden(trace, GSTracePhysics, RAY_HOOKS, "bullet flight (rays)"):
		return false
	var mask := trace.collision_mask
	if trace.has_method(&"batch_mask"):  # perf-lint: allow dynamic_call one call for every bullet, not per bullet
		mask = trace.call(&"batch_mask")  # perf-lint: allow dynamic_call one call for every bullet, not per bullet
	elif GSNativeHooks.overridden(trace, GSTracePhysics, WORLD_HOOKS, "bullet flight (world ray)"):
		return false
	var watched: Array  # perf-lint: allow untyped_array one pair a tick for every bullet, not per bullet
	if trace.ray_observer.is_valid():
		if trace.has_method(&"watched_bounds"):  # perf-lint: allow dynamic_call one call for every bullet, not per bullet
			watched = trace.call(&"watched_bounds")  # perf-lint: allow dynamic_call one call for every bullet, not per bullet
		if watched.size() != 2:
			return false
	_read_bounds(combat.hitbox_sets())
	if not watched.is_empty():
		_centres.append_array(watched[0])
		_radii.append_array(watched[1])
	native.call(&"aim", trace._world, mask, trace.exclude_rids, _centres, _radii)  # perf-lint: allow dynamic_call one call for every bullet, not per bullet
	return true


## The shooter's own and the disabled sets count too: a bullet near one goes to the script, which knows who is excluded.
func _read_bounds(sets: Array[GSHitboxSet]) -> void:
	_centres.resize(sets.size())
	_radii.resize(sets.size())
	var n := 0
	for set_node in sets:
		if is_instance_valid(set_node):
			_centres[n] = set_node.bounds_centre()
			_radii[n] = set_node.bounds_radius
			n += 1
	_centres.resize(n)
	_radii.resize(n)
