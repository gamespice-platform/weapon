class_name GSWeaponMelee
extends GSWeaponBehaviour

## A weapon that reaches a short distance in front of the carrier: a knife, a crowbar,
## a bat, a fist.
##
## [b]It is a [GSShot] with a very short range and several pellets in an arc[/b],
## rather than a system of its own. A swing that sweeps an arc and a shotgun that
## sprays a cone are the same question asked at different scales, and expressing the
## first as the second means it goes through the same lag compensation, the same hit
## groups and the same damage rules as everything else — which is what a player means
## when they say a knife "should have hit".
##
## The arc is [code]arc_degrees[/code] wide and sampled at [code]rays[/code] points.
## One ray is a lunge; five across sixty degrees is a sweep.

func _ballistics() -> GSWeaponBallistics:
	if def != null and def.tuning is GSWeaponBallistics:
		return def.tuning
	return null


# native-twin: GSSimWeaponUse.melee
func _use(ctx: GSWeaponContext) -> GSWeaponOutcome:
	var out := GSWeaponOutcome.of(GSWeaponOutcome.KIND_SWING)
	if _native_use != null:
		_native_use.melee(self, ctx, out, GSShot.new(), _ballistics())  # perf-lint: allow dynamic_call optional native class, one call per use
	return out
