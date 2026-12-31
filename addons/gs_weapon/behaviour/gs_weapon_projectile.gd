class_name GSWeaponProjectile
extends GSWeaponBehaviour

## A weapon that puts something in the world which will arrive later: a rocket
## launcher, a grenade launcher, a bow, a crossbow.
##
## [b]A bow is this behaviour and nothing else.[/b] Set the definition's fire mode to
## [constant GSWeaponDef.Fire.CHARGE] and the arsenal accumulates the draw; this reads
## [member GSWeaponContext.charge] and scales the arrow's speed and damage between the
## tuning's minimum and full values. That is the whole of it — no bow class, no draw
## field on the definition, no branch in the arsenal. A crossbow is the same row with
## [constant GSWeaponDef.Fire.SEMI] and a reload.
##
## It produces a [GSWeaponSpawn] rather than a [GSShot], because a thing with a
## flight time is not something lag compensation has anything to say about: by the time
## it lands, everybody already agrees where everybody is.

func _ballistics() -> GSWeaponBallistics:
	if def != null and def.tuning is GSWeaponBallistics:
		return def.tuning
	return null


var _payload_type: Script = GSWeaponSpawn


# native-twin: GSSimWeaponUse.stock_use
func _use(ctx: GSWeaponContext) -> GSWeaponOutcome:
	return GSSimWeaponUse.stock_use(self, ctx)


