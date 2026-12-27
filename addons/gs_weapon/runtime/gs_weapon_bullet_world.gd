class_name GSWeaponBulletWorld
extends RefCounted

## What simulated bullets can meet, handed to GameSpice Sim in one call: GameSpice Combat's physics world and the bounds
## of its hitbox sets. Give it to [method GSWeaponBullets.use_world] with a cast that asks the same trace and sets.

## The methods of a trace that decide what a ray meets. A trace class that overrides one has every bullet cast by the game,
## except that `_world_ray` may differ when the class has `batch_mask() -> int`, every layer its world ray ever tests.
## A trace with a `ray_observer` needs `watched_bounds() -> Array`: `[centres, radii]` of all that observer acts on,
## or empty when the trace cannot say. A bullet near one is cast by the game, and only its rays reach the observer.
const RAY_HOOKS: PackedStringArray = ["ray"]
const WORLD_HOOKS: PackedStringArray = ["_world_ray"]

var combat: GSCombatManager = null


static func of(manager: GSCombatManager) -> GSWeaponBulletWorld:
	var world := new()
	world.combat = manager
	return world


## Hands [param native] (a `GSSimBullets`, which reads the hitbox sets itself) the world as it stands now. False when only
## the game's cast can answer here.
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
	var centres: PackedVector3Array = watched[0] if not watched.is_empty() else PackedVector3Array()
	var radii: PackedFloat64Array = watched[1] if not watched.is_empty() else PackedFloat64Array()
	native.call(&"aim", trace._world, mask, trace.exclude_rids, combat, centres, radii)  # perf-lint: allow dynamic_call one call for every bullet, not per bullet
	return true
