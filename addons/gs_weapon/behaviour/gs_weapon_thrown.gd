class_name GSWeaponThrown
extends GSWeaponBehaviour

## Something the carrier holds and then lets go of: a grenade, a molotov, a throwing
## knife, a bait can.
##
## [b]The fuse starts when the pin comes out, not when the object leaves the hand.[/b]
## That is the whole reason this is not just [GSWeaponProjectile] with a timer: cooking
## a grenade is a real decision with a real cost, and a fuse that starts on release
## makes every grenade a four-second warning for whoever it lands near. Used with
## [constant GSWeaponDef.Fire.CHARGE], the charge is the cook, and the spawn's
## remaining fuse is what is left of it.
##
## [b]Cooking past the fuse kills the carrier, and it should.[/b] A grenade that simply
## refuses to go off in your hand is one with no downside to holding. The behaviour
## spawns it in place with no velocity and a zero fuse, which is what a grenade going
## off at your feet is, and lets the ordinary splash rules do the rest.

func _ballistics() -> GSWeaponBallistics:
	if def != null and def.tuning is GSWeaponBallistics:
		return def.tuning
	return null


# native-twin: GSSimWeaponUse.thrown
func _use(ctx: GSWeaponContext) -> GSWeaponOutcome:
	var out := GSWeaponOutcome.of(GSWeaponOutcome.KIND_THROW)
	if _native_use != null:
		_native_use.thrown(self, ctx, out, GSWeaponSpawn.new(), _ballistics())  # perf-lint: allow dynamic_call optional native class, one call per use
	return out
