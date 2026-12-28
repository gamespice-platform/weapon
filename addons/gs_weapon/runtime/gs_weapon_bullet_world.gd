class_name GSWeaponBulletWorld
extends RefCounted

## What simulated bullets can meet: GameSpice Combat's physics world and the bounds of its hitbox sets, which GameSpice Sim
## reads from [member combat] in its own tick. Give it to [method GSWeaponBullets.use_world] with a cast that asks the same
## trace and sets.
##
## A trace class that overrides [code]ray[/code] has every bullet cast by the game, and so has one that overrides
## [code]_world_ray[/code] without [code]batch_mask() -> int[/code], every layer its world ray ever tests. A trace with a
## [code]ray_observer[/code] needs [code]watched_bounds() -> Array[/code]: [code][centres, radii][/code] of all that observer
## acts on, or empty when the trace cannot say. A bullet near one is cast by the game, and only its rays reach the observer.

var combat: GSCombatManager = null


static func of(manager: GSCombatManager) -> GSWeaponBulletWorld:
	var world := new()
	world.combat = manager
	return world
