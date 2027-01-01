@tool
extends "gs_weapon_arsenal_carry.gd"
## Reloads, the switch clock and replays for [GSWeaponArsenal]; a layer between carrying and the state machine so neither
## file grows past the size gate.


# hot-script: rules runs at load, on an event or for tools. Per-tick work here: WRITE IT IN RUST.
func is_switching() -> bool:
	return _switch_done_tick >= 0


# hot-script: rules runs at load, on an event or for tools. Per-tick work here: WRITE IT IN RUST.
func is_reloading() -> bool:
	return _reloading


## Begins a reload. Returns false when there is nothing to do.
func begin_reload(tick: int) -> bool:
	return GSSimArsenalTurn.begin_reload(self, tick)


# hot-script: hook for scripts and overrides; the stock turn is native. Per-tick work here: WRITE IT IN RUST.
func cancel_reload() -> void:
	GSSimArsenalTurn.cancel_reload(self)


## Marks the start of a reconciliation replay. Everything still simulates, but every context is marked
## [member GSWeaponContext.replayed], so a behaviour and a listener can decline to repeat a sound, effect or statistic.
func begin_replay() -> void:
	_replaying = true


func end_replay() -> void:
	_replaying = false


func is_replaying() -> bool:
	return _replaying
