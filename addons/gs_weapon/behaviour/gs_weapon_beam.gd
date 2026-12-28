class_name GSWeaponBeam
extends GSWeaponBehaviour

## A weapon that does its work continuously while the button is down: a laser, a
## flamethrower, a repair tool, a healing beam.
##
## Used with [constant GSWeaponDef.Fire.HOLD], so the arsenal calls [method _use] every
## tick the button is held and [member GSWeaponDef.use_interval_ticks] sets how often
## a tick of damage actually lands.
##
## [b]The damage is per use, not per second.[/b] It is the same decision gs-effects
## makes about periodic effects: "3 damage every 4 ticks" and "0.75 damage every tick"
## are different weapons, because the first can be interrupted between ticks and the
## second cannot, and a tick rate the game changes later must not silently change how
## much a beam does.
##
## [b]Ramp-up is read from [member GSWeaponContext.held_ticks][/b], which the arsenal
## maintains. A flamethrower that takes half a second to reach full output, and a
## repair tool that speeds up the longer it stays on one target, are the same field.

func _ballistics() -> GSWeaponBallistics:
	if def != null and def.tuning is GSWeaponBallistics:
		return def.tuning
	return null


# native-twin: GSSimWeaponUse.beam
func _use(ctx: GSWeaponContext) -> GSWeaponOutcome:
	var out := GSWeaponOutcome.of(GSWeaponOutcome.KIND_BEAM)
	if _native_use != null:
		_native_use.beam(self, ctx, out, GSShot.new(), _ballistics())  # perf-lint: allow dynamic_call optional native class, one call per use
	return out


func _release(_ctx: GSWeaponContext) -> GSWeaponOutcome:
	# The beam stopping is worth announcing even though it produced nothing: a looping
	# sound and a particle stream both need an off switch, and a game that only listens
	# for uses never gets one.
	var out := GSWeaponOutcome.of(GSWeaponOutcome.KIND_BEAM)
	out.used = false
	out.add_event({"event": "beam_stopped", "weapon": String(def.id)})
	return out
