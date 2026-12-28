## Weapon definitions as the rows gs-sim's `GSSimWorld` reads, and the numbers both sides know pools, damage types and
## projectiles by. Built once per weapon and again when a tuning edit moves the epoch, never per tick.
## Preloaded by path (no class_name), so a pack that loads gs_weapon by path parses it too.
extends RefCounted

const _Rows := preload("res://addons/gs_weapon/behaviour/gs_weapon_hitscan_native_rows.gd")
const _Shot := preload("res://addons/gs_weapon/behaviour/gs_weapon_hitscan_native_shot.gd")

## What a weapon does when it goes off, as `GSSimWorld` numbers it. [constant SCRIPT] is every behaviour script that is
## not a stock one: its owner is handed back by name and simulated here.
enum Action { HITSCAN, MELEE, PROJECTILE, THROWN, BEAM, SCRIPT }

const STOCK := {
	"res://addons/gs_weapon/behaviour/gs_weapon_hitscan.gd": Action.HITSCAN,
	"res://addons/gs_weapon/behaviour/gs_weapon_melee.gd": Action.MELEE,
	"res://addons/gs_weapon/behaviour/gs_weapon_projectile.gd": Action.PROJECTILE,
	"res://addons/gs_weapon/behaviour/gs_weapon_thrown.gd": Action.THROWN,
	"res://addons/gs_weapon/behaviour/gs_weapon_beam.gd": Action.BEAM,
}

## `(def: GSWeaponDef, row: Dictionary)`, called on every finished row: a game or a weapon pack adds what only it knows
## (`id` its wire number, `ads`, `sprint_barrel`, `wall_barrel`, `can_bash`).
var extend: Callable = Callable()
## Definitions by weapon number, the numbers by definition.
var defs: Array[GSWeaponDef] = []
var index_by_def: Dictionary[GSWeaponDef, int] = {}
## Ammo pools, damage types and projectile ids by number.
var pools: Array[StringName] = []
var pool_index: Dictionary[StringName, int] = {}
var types: Array[GSDamageType] = []
var type_index: Dictionary[GSDamageType, int] = {}
var projectiles: Array[StringName] = []
static var _tuning: RefCounted = GSNativeHooks.make(&"GSSimWeaponSpread", "weapons have no bloom, cone growth or recoil")


func pool_of(pool: StringName) -> int:
	if pool == &"":
		return -1
	if not pool_index.has(pool):
		pool_index[pool] = pools.size()
		pools.append(pool)
	return pool_index[pool]


func type_of(type: GSDamageType) -> int:
	if type == null:
		return -1
	if not type_index.has(type):
		type_index[type] = types.size()
		types.append(type)
	return type_index[type]


func projectile_of(id: StringName) -> int:
	var at := projectiles.find(id)
	if at < 0:
		at = projectiles.size()
		projectiles.append(id)
	return at


## The damage type at [param number], null for none.
func type_at(number: int) -> GSDamageType:
	return types[number] if number >= 0 and number < types.size() else null


## Every damage type met so far, as `GSSimWorld.set_damage_types` reads them.
func type_rows() -> Array[Dictionary]:
	var out: Array[Dictionary] = []  # perf-lint: allow alloc only when a script wrote to an arsenal or a def, not per tick
	for t in types:
		out.append({  # perf-lint: allow alloc only when a script wrote to an arsenal or a def, not per tick
			"name": String(t.id), "falloff_start": t.falloff_start, "falloff_end": t.falloff_end,
			"falloff_floor": t.falloff_floor, "armour_share": t.armour_share, "armour_wear": t.armour_wear,
			"self_scale": t.self_scale, "friendly_scale": t.friendly_scale, "uses_hit_groups": t.uses_hit_groups,
			"knockback_per_point": t.knockback_per_point, "lethal_is_final": t.lethal_is_final,
		})
	return out


## Numbers [param def] if it is new. The caller sends [method row_of] for it.
func number(def: GSWeaponDef) -> int:
	if index_by_def.has(def):
		return index_by_def[def]
	index_by_def[def] = defs.size()
	defs.append(def)
	return defs.size() - 1


## [param def] as `GSSimWorld` reads it, for the players whose arsenals are set up like [param arsenal]: its recoil
## rules are part of the row. Durations go over as authored, with the rate they were authored at.
func row_of(def: GSWeaponDef, arsenal: GSWeaponArsenal) -> Dictionary:  # perf-lint: allow untyped_array only when a script wrote to an arsenal or a def, not per tick
	# A plain hitscan answers every tuning question the same way for any behaviour: from the def and its params.
	var h := GSWeaponHitscan.new()
	h.setup(def, arsenal)
	var b := def.tuning as GSWeaponBallistics
	var action: int = STOCK.get(def.behaviour_path, Action.SCRIPT)
	var tuning: PackedFloat64Array = _tuning.tuning_row(h, b)  # perf-lint: allow dynamic_call optional native class, one call per definition
	var row := {  # perf-lint: allow alloc only when a script wrote to an arsenal or a def, not per tick
		"name": String(def.id), "id": defs.find(def), "slot": def.slot, "mode": int(def.fire_mode),
		"modes": PackedInt64Array(def.allowed_fire_modes()), "authored_rate": def.authored_tick_rate, "tuning": tuning,
		"ammo": pool_of(def.ammo_type), "cost": def.cost_per_use, "magazine": def.magazine, "reserve": def.reserve,
		"reserve_max": def.reserve_max, "infinite_reserve": def.infinite_reserve, "auto_reload": def.auto_reload,
		"reload_per_round": def.reload_per_round, "use_interval_ticks": def.use_interval_ticks,
		"fire_buffer_seconds": def.fire_buffer_seconds, "burst_count": def.burst_count,
		"burst_interval_ticks": def.burst_interval_ticks, "charge_ticks": def.charge_ticks,
		"min_charge": def.min_charge, "charge_requires_min": def.charge_requires_min,
		"charge_hold_seconds": float(def.params["charge_max_hold_sec"]) if def.params.has("charge_max_hold_sec") else 0.0, "reload_ticks": def.reload_ticks,
		"reload_start_ticks": def.reload_start_ticks, "deploy_ticks": def.deploy_ticks,
		"holster_ticks": def.holster_ticks, "weight": def.weight, "action": action,
	}
	_ballistics_into(row, b, action, h)
	_action_into(row, action, h, def)
	if b != null:
		row["recoil"] = _recoil(h, b, arsenal, def.id)
	if extend.is_valid():
		extend.call(def, row)  # perf-lint: allow dynamic_call only when a script wrote to an arsenal or a def, not per tick
	return row


## What the behaviours fall back to with no ballistics on the def, or [param b]'s own numbers.
func _ballistics_into(row: Dictionary, b: GSWeaponBallistics, action: int, h: GSWeaponHitscan) -> void:  # perf-lint: allow untyped_array only when a script wrote to an arsenal or a def, not per tick
	if b == null:
		var damage := 20.0
		var reach := 200.0
		var speed := 60.0
		match action:
			Action.MELEE:
				damage = h.tune_float(&"damage", 50.0)
				reach = h.tune_float(&"reach", 2.0)
			Action.PROJECTILE:
				damage = h.tune_float(&"damage", 50.0)
				speed = h.tune_float(&"speed", 60.0)
			Action.THROWN:
				damage = h.tune_float(&"damage", 0.0)
				speed = h.tune_float(&"speed", 18.0)
			Action.BEAM:
				damage = h.tune_float(&"damage", 8.0)
				reach = h.tune_float(&"max_range", 20.0)
		row.merge({  # perf-lint: allow alloc only when a script wrote to an arsenal or a def, not per tick
			"damage": damage, "min_charge_damage": damage, "damage_type": -1, "max_range": reach, "pellets": 1,
			"fixed_pattern": false, "speed": speed, "min_speed": speed,
			"gravity_scale": 0.0, "radius": 0.1, "life_ticks": 384, "splash_radius": 0.0, "splash_damage": 0.0,
			"splash_type": -1, "splash_hurts_owner": true,
		})
		return
	row.merge({  # perf-lint: allow alloc only when a script wrote to an arsenal or a def, not per tick
		"damage": b.damage, "min_charge_damage": b.min_charge_damage, "damage_type": type_of(b.damage_type),
		"max_range": b.max_range, "pellets": b.pellets, "fixed_pattern": b.fixed_pattern, "speed": b.speed,
		"min_speed": b.min_speed, "gravity_scale": b.gravity_scale, "radius": b.radius, "life_ticks": b.life_ticks,
		"splash_radius": b.splash_radius, "splash_damage": b.splash_damage, "splash_type": type_of(b.splash_type),
		"splash_hurts_owner": b.splash_hurts_owner,
	})


func _action_into(row: Dictionary, action: int, h: GSWeaponHitscan, def: GSWeaponDef) -> void:  # perf-lint: allow untyped_array only when a script wrote to an arsenal or a def, not per tick
	match action:
		Action.MELEE:
			row["arc_degrees"] = h.tune_float(&"arc_degrees", 30.0)
			row["rays"] = maxi(1, h.tune_int(&"rays", 3))
		Action.PROJECTILE:
			row["projectile"] = projectile_of(StringName(str(h.tune(&"projectile_id", def.id))))  # perf-lint: allow all only when a script wrote to an arsenal or a def, not per tick
		Action.THROWN:
			row["projectile"] = projectile_of(StringName(str(h.tune(&"projectile_id", def.id))))  # perf-lint: allow all only when a script wrote to an arsenal or a def, not per tick
			row["fuse_ticks"] = h.tune_int(&"fuse_ticks", 256)
			row["cook_speed"] = h.tune_bool(&"speed_scales_with_cook", false)
		Action.BEAM:
			row["ramp_ticks"] = h.tune_int(&"ramp_ticks", 0)
			row["ramp_from"] = h.tune_float(&"ramp_from", 0.4)


func _recoil(h: GSWeaponHitscan, b: GSWeaponBallistics, arsenal: GSWeaponArsenal, id: StringName) -> PackedFloat64Array:
	var on := GSWeaponRecoilRules.of(arsenal)
	var rules := arsenal.recoil_rules if arsenal != null else null
	if rules == null:
		rules = GSWeaponRecoilRules.new()
	var row := PackedFloat64Array([  # perf-lint: allow alloc only when a script wrote to an arsenal or a def, not per tick
		1.0 if on != null else 0.0, b.recoil_pitch, b.recoil_yaw,
		on.vertical if on != null else 1.0, on.horizontal if on != null else 1.0,
	])
	row.append_array(_Shot.recoil_row(h, b, rules, id))
	return row
