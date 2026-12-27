## The rows [GSWeaponHitscan] trades with gs-sim's [code]GSSimWeaponSpread[/code] (never named: ClassDB).
## Preloaded by path (no class_name), so a pack that loads gs_weapon by path parses it too.
## The hitscan is taken as [Object], never typed: naming its class here closes a parser cycle Godot 4.7 never frees.
extends RefCounted


## The tuning row of [code]GSSimWeaponSpread.set_tuning[/code], written into [param row] (16 long, kept by the
## behaviour, so a re-send allocates nothing); [param h] is the [GSWeaponHitscan] whose class presets fill the terms
## left at -1. What the row holds: docs/native-tick.md#the-tuning-row.
static func tuning_into(h: Object, b: GSWeaponBallistics, row: PackedFloat64Array) -> void:
	h._class_of(b)
	row[0] = b.spread
	row[1] = b.spread_moving
	row[2] = b.spread_speed_ref
	row[3] = b.spread_airborne
	row[4] = b.spread_crouched
	row[5] = b.bloom
	row[6] = b.bloom_max
	row[7] = h.scaled_per_tick(b.bloom_recovery)
	row[8] = h._bloom_delay_of(b)
	row[9] = h._settle_ticks_of(b)
	row[10] = b.spread_hip if b.spread_hip >= 0.0 else h._pre_hip
	row[11] = b.spread_slide if b.spread_slide >= 0.0 else h._pre_slide
	row[12] = b.spread_sprint if b.spread_sprint >= 0.0 else h._pre_sprint
	row[13] = b.spread_flinch if b.spread_flinch >= 0.0 else h._pre_flinch
	row[14] = b.bloom_crouch if b.bloom_crouch >= 0.0 else h._pre_crouch
	row[15] = b.spread_aim if b.spread_aim >= 0.0 else h._pre_aim


## A tuning row of [code]set_tuning[/code]'s length (16), zeroed.
static func tuning_row() -> PackedFloat64Array:
	var row := PackedFloat64Array()
	row.resize(16)
	return row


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


## The field agreements [method GSWeaponHitscan._tick_gate_holds] relies on, decided once at the end of a successful
## [method GSWeaponHitscan._native_ready]. They hold until the definition's _gate_revision, the hitscan's class
## recompute count or the ballistics' accuracy_revision moves, and a write to any of those fields moves one of them.
static func seal_gate(h: Object, b: GSWeaponBallistics) -> void:
	var d: Object = h.def
	h._gate_ok = (
		d.tuning == b and h._native_rate == h._native_frame_rate and h._class_key_set and b.accuracy_class == h._class_key
		and d.id == h._class_id and h._class == h._native_class and d.use_interval_ticks == h._native_interval
		and d.authored_tick_rate == h._native_authored
	)
	h._gate_def_rev = d._gate_revision
	h._gate_class_gen = h._class_gen
