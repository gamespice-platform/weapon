## The rows [GSWeaponHitscan] trades with gs-sim's [code]GSSimWeaponSpread[/code] (never named: ClassDB).
## Preloaded by path (no class_name), so a pack that loads gs_weapon by path parses it too.
## The hitscan is taken as [Object], never typed: naming its class here closes a parser cycle Godot 4.7 never frees.
extends RefCounted


## The frame's rules row of [code]GSSimWeaponSpread.set_frame[/code]; empty for no rules object.
static func rules_row(r: GSWeaponSpreadRules, rate: int) -> PackedFloat64Array:
	if r == null:
		return PackedFloat64Array()
	return PackedFloat64Array([
		1.0 if r.enabled else 0.0, r.scale, r.mult_hip, r.mult_aim, r.mult_stand, r.mult_walk, r.mult_run, r.mult_air,
		r.mult_sprint, r.mult_slide, r.mult_crouch, r.walk_speed, r.run_speed, r.recovery_per_tick(rate), r.max_spread,
	])


## [param ctx] as the native posture row, written into [param row] (9 long, the one row the behaviour keeps).
static func posture_into(ctx: GSWeaponContext, row: PackedFloat64Array) -> PackedFloat64Array:
	row[0] = ctx.speed
	row[1] = 1.0 if ctx.airborne else 0.0
	row[2] = 1.0 if ctx.crouched else 0.0
	row[3] = 1.0 if ctx.aiming else 0.0
	row[4] = 1.0 if ctx.sliding else 0.0
	row[5] = 1.0 if ctx.sprinting else 0.0
	row[6] = 1.0 if ctx.wall_running else 0.0
	row[7] = ctx.tick
	row[8] = ctx.hurt_tick
	return row
