class_name GSGrenadeBlast
extends RefCounted

## What a grenade does when it goes off, as plain events for the host to apply and show.
## Damage is [method GSShot.splash_at]'s linear falloff; a victim behind cover (the [code]los[/code]
## callable returns false) takes nothing.

## [param victims] are `{id, position, eye, forward}`; [param los] is `(from, to) -> bool` for clear sight.
static func detonate(g: GSGrenade, def: GSWeaponDef, victims: Array, los: Callable) -> Array[Dictionary]:
	return GSSimGrenade.blast_events(g, def, victims, los)


