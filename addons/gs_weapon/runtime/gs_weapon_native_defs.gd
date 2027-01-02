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
# hot-script: rules not on a traced tick path (events, setup or a script override). Per-tick work here: WRITE IT IN RUST.
func row_of(def: GSWeaponDef, arsenal: GSWeaponArsenal) -> Dictionary:  # perf-lint: allow untyped_array only when a script wrote to an arsenal or a def, not per tick
	return GSSimWeaponSeat.definition_row(self, def, arsenal)
