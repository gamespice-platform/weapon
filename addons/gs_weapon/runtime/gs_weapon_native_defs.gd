## Weapon definitions as the rows gs-sim's `GSSimWorld` reads, and the numbers both sides know pools, damage types and
## projectiles by. Built once per weapon and again when a tuning edit moves the epoch, never per tick.
## Preloaded by path (no class_name), so a pack that loads gs_weapon by path parses it too.
extends RefCounted

var _hitscan_type: Script = GSWeaponHitscan
var _recoil_type: Script = GSWeaponRecoilRules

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
func pool_of(pool: StringName) -> int:
	return GSSimWeaponSeat.pool_of(self, pool)


func type_of(type: GSDamageType) -> int:
	return GSSimWeaponSeat.type_of(self, type)


func projectile_of(id: StringName) -> int:
	return GSSimWeaponSeat.projectile_of(self, id)


## The damage type at [param number], null for none.
func type_at(number: int) -> GSDamageType:
	return types[number] if number >= 0 and number < types.size() else null


## Every damage type met so far, as `GSSimWorld.set_damage_types` reads them.
func type_rows() -> Array[Dictionary]:
	return GSSimWeaponSeat.type_rows(self)


## Numbers [param def] if it is new. The caller sends [method row_of] for it.
func number(def: GSWeaponDef) -> int:
	return GSSimWeaponSeat.number(self, def)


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
	return GSSimWeaponSeat.definition_row(self, def, arsenal)
