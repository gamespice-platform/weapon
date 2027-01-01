@tool
extends "gs_weapon_arsenal_reload.gd"

## Which lane a tick of [GSWeaponArsenal] takes (idle, cooling or the full tick), asked of gs-sim's kernel.


## Whether [method simulate_tick] would only tick the weapon in hand: no button, no other slot, nothing timed or
## bursting, a behaviour that reads no context. With [param tick], a reload or switch waiting on [member clock_waits]
## is idle too (API 84).
func is_idle_for(command: GSWeaponCommand, previous: GSWeaponCommand, tick: int = -1) -> bool:  # hot-script: hook for scripts and overrides; the stock turn is native. Per-tick work here: WRITE IT IN RUST.
	return GSSimArsenalTurn.is_idle_for(self, command, previous, tick)


## The buttons a cooling tick ([method cooling_row_for]) must not hold: each one would make [method simulate_tick] do
## more than count the cadence down (a reload, a switch, a fire-mode change, the aim), or a rig read the aim.
const COOLING_REFUSED := GSWeaponCommand.BUTTON_ALT | GSWeaponCommand.BUTTON_RELOAD | GSWeaponCommand.BUTTON_USE \
		| GSWeaponCommand.BUTTON_NEXT | GSWeaponCommand.BUTTON_PREVIOUS | GSWeaponCommand.BUTTON_LAST \
		| GSWeaponCommand.BUTTON_DROP | GSWeaponCommand.BUTTON_AIM | GSWeaponCommand.BUTTON_FIRE_MODE


## Whether [method simulate_tick] would only tick the weapon in hand with [member idle_posture] and count a held trigger
## inside its cadence (API 59; past it, API 76 one-per-press and API 77 a dry AUTO/HOLD): no other arsenal button or slot,
## nothing switching, charging or bursting. [method cooling_tick_row] then does the tick.
func cooling_row_for(command: GSWeaponCommand, previous: GSWeaponCommand, tick: int, sprinting: bool, blocks_fire: bool) -> bool:
	return idle_posture.is_valid() and lane_for(command, previous, tick, sprinting, blocks_fire, true) == LANE_COOL


## [method lane_for]'s answers (API 79): neither lane, the idle lane ([method is_idle_for]), the cooling lane
## ([method cooling_row_for]).
const LANE_NONE := 0
const LANE_IDLE := 1
const LANE_COOL := 2
var _lane_gate: Script = GSWeaponBehaviour
var _lane_config: Script
## API 87: whether the lanes also take three ticks that fire nothing: the one a trigger comes up on, a trigger held through
## a pending switch, and a held BURST trigger between its shots. Set it with [method set_wide_lanes].
static var wide_lanes := false


## Which lane [param command] takes this tick (API 79): [constant LANE_IDLE] when [method is_idle_for] says so, else
## [constant LANE_COOL] when [param cool_ok] and [method cooling_row_for] say so, else [constant LANE_NONE]. Read
## from [member lane_row] by GameSpice Sim's kernel; a behaviour whose scripts override the needs methods or hear the
## release takes the full tick.
func lane_for(command: GSWeaponCommand, previous: GSWeaponCommand, tick: int, sprinting: bool, blocks_fire: bool, cool_ok: bool) -> int:
	return GSSimArsenalTurn.lane_for(self, command, previous, tick, sprinting, blocks_fire, cool_ok)


## Enables the wide lanes for the next tick. A resident table needs [method lane_rules] again.
static func set_wide_lanes(on: bool) -> bool:
	wide_lanes = on
	return on


## Re-reads the slot columns of [member lane_row] (the weapon in hand, its fire mode, whether it can pay, its posed needs)
## and stamps them with [method revision]. [method lane_for] calls it when the revision has moved.
# hot-script: hook for scripts and overrides; the stock turn is native. Per-tick work here: WRITE IT IN RUST.
func lane_refresh() -> void:
	GSSimArsenalTurn.refresh_lane(self)


## Whether the table [method lane_push] last wrote to asks to be told.
var _lane_tells: bool = false


## Writes [member lane_row] into player row [param row] of [param table] (gs-sim's [code]GSSimPlayerState[/code], API 2)
## when it changed since the last call, its slot columns current; whether it did. [param always] for a table that does
## not have the row yet. API 88: a table with a [code]lane_stale(row)[/code] is told, once per row written, when that row
## changes, so a host calls this again only for the rows the table names.
func lane_push(table: Object, row: int, always: bool = false) -> bool:
	return GSSimArsenalTurn.push_lane(self, table, row, always)


## Points the revision box at player row [param row] of [param table] (or at nothing) and asks a new table once what it
## can do. Every writer of the box goes through here: a table swapped in behind the answers is called for methods it lacks.
# hot-script: hook for scripts and overrides; the stock turn is native. Per-tick work here: WRITE IT IN RUST.
func _table_is(table: Object, row: int) -> void:
	GSSimArsenalTurn.lane_table(self, table, row)


## Hands [param table] the fire modes and buttons its lanes are judged by, once per table and after [method set_wide_lanes].
static func lane_rules(table: Object) -> void:
	table.call(&"set_lane_rules", GSWeaponCommand.BUTTON_ATTACK, COOLING_REFUSED, GSWeaponDef.Fire.CHARGE,  # perf-lint: allow dynamic_call once per table; gs-sim may be absent
			GSWeaponDef.Fire.BURST, GSWeaponDef.Fire.AUTO, GSWeaponDef.Fire.HOLD)
	if ClassDB.class_has_method(table.get_class(), &"set_lane_wide"):
		table.call(&"set_lane_wide", wide_lanes)  # perf-lint: allow dynamic_call once per table; gs-sim may be absent
