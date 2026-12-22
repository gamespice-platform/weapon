@tool
extends "gs_weapon_arsenal_carry.gd"
## Reloads, the switch clock and replays for [GSWeaponArsenal]; a layer between carrying and the state machine so neither
## file grows past the size gate.


func is_switching() -> bool:
	return _switch_done_tick >= 0


func is_reloading() -> bool:
	return _reloading


## Begins a reload. Returns false when there is nothing to do.
func begin_reload(tick: int) -> bool:
	var slot := current()

	if disabled or slot == null or _reloading or is_switching():
		return false

	if not slot.def.uses_magazine() or slot.magazine_space() <= 0:
		return false

	if slot.def.ammo_type != &"" and not _ammo.has(slot.def.ammo_type, 1):
		return false

	_reloading = true
	_reload_done_tick = tick + ticks_for(
		slot.def,
		slot.def.reload_start_ticks if slot.def.reload_per_round
		else slot.def.reload_ticks
	)
	reload_started.emit(_current)
	return true


func cancel_reload() -> void:
	_reloading = false
	_reload_done_tick = -1


## Whether gs-sim's [code]GSSimPlayerState[/code] (API 10) works out what a reload puts in, for an arsenal whose row it
## holds ([method GSWeaponArsenal.lane_push]). Off, or with an older library: [method _fill_script]. The same rounds.
static var native_reload := true

## Whether the table [method GSWeaponArsenal.lane_push] last wrote to takes feeds.
var _feeds := false


func _finish_reload(tick: int) -> void:
	var slot := current()
	if slot == null:
		_reloading = false
		return

	var def := slot.def
	var filled := _fill_native(slot, tick) if native_reload and _feeds else PackedInt64Array()
	if filled.is_empty():
		filled = _fill_script(slot, tick)
	var took := filled[0]
	if took <= 0:
		_reloading = false
		_reload_done_tick = -1
		return

	if not _endless(def):
		_ammo.take(def.ammo_type, took)
	slot.magazine = filled[1]
	var written: int = _revision_box[0]
	slot.behaviour.reloaded(took)

	if def.ammo_type != &"":
		ammo_changed.emit(def.ammo_type, _ammo.count(def.ammo_type))

	var next := filled[3]
	if _revision_box[0] != written:  # a listener wrote to the weapon or its ammo
		next = _next_round(def, slot.magazine, _ammo.count(def.ammo_type), tick)
	if next >= 0:
		_reload_done_tick = next
	else:
		_reloading = false
		_reload_done_tick = -1
		reload_finished.emit(_current, slot.magazine)


## What the reload clock's end on [param tick] puts in: the rounds taken (0: the reload stops), the magazine and the
## reserve after them, and the tick of the next round (-1: the reload is over).
func _fill_script(slot: GSWeaponSlot, tick: int) -> PackedInt64Array:
	var def := slot.def
	var reserve := _ammo.count(def.ammo_type)
	var want := 1 if def.reload_per_round else def.magazine - slot.magazine
	var took := want if _endless(def) else mini(want, reserve)
	if took <= 0:
		return PackedInt64Array([0, slot.magazine, reserve, -1])  # perf-lint: allow alloc one short array when a reload clock ends, not per tick
	var magazine := slot.magazine + took
	if not _endless(def):
		reserve -= took
	return PackedInt64Array([took, magazine, reserve, _next_round(def, magazine, reserve, tick)])  # perf-lint: allow alloc one short array when a reload clock ends, not per tick


## [method _fill_script] from gs-sim; empty when it has no answer. The feed is written here, not when the reload starts:
## a definition or [member tick_rate] edited meanwhile moves no [method revision].
func _fill_native(slot: GSWeaponSlot, tick: int) -> PackedInt64Array:
	var table: Object = _revision_box[2]
	if not is_instance_valid(table):
		return PackedInt64Array()
	var def := slot.def
	var row: int = _revision_box[3]
	var rev: int = _revision_box[0]
	var feed := PackedInt64Array([get_instance_id(), rev, slot.magazine, def.magazine, _ammo.count(def.ammo_type),  # perf-lint: allow alloc one short array when a reload clock ends, not per tick
		int(_endless(def)), int(def.reload_per_round), ticks_for(def, def.reload_ticks)])
	if not table.call(&"write_feed", row, feed):  # perf-lint: allow dynamic_call only when a reload clock ends; gs-sim may be absent
		return PackedInt64Array()
	return table.call(&"finish_reload", row, get_instance_id(), rev, tick)  # perf-lint: allow dynamic_call only when a reload clock ends; gs-sim may be absent


## The tick a per-round reload's next round goes in: -1 when the magazine is full, the reserve dry, or it loads whole.
func _next_round(def: GSWeaponDef, magazine: int, reserve: int, tick: int) -> int:
	if def.reload_per_round and magazine < def.magazine and (_endless(def) or reserve >= 1):
		return tick + ticks_for(def, def.reload_ticks)
	return -1


## Whether [param def] draws from no pool, or from one that never runs down.
static func _endless(def: GSWeaponDef) -> bool:
	return def.infinite_reserve or def.ammo_type == &""


## Marks the start of a reconciliation replay. Everything still simulates, but every context is marked
## [member GSWeaponContext.replayed], so a behaviour and a listener can decline to repeat a sound, effect or statistic.
func begin_replay() -> void:
	_replaying = true


func end_replay() -> void:
	_replaying = false


func is_replaying() -> bool:
	return _replaying


func _advance_reload(tick: int) -> void:
	if _reloading and _reload_done_tick >= 0 and tick >= _reload_done_tick:
		_finish_reload(tick)


func _advance_switch(ctx: GSWeaponContext) -> void:
	if _switch_done_tick < 0 or ctx.tick < _switch_done_tick:
		return

	if _holstering:
		var from := current()
		if from != null:
			from.behaviour.holster(ctx)

		var previous_slot := _current
		_previous = _current
		_current = _switch_to
		_holstering = false

		var to := current()
		_switch_done_tick = ctx.tick + (ticks_for(to.def, to.def.deploy_ticks) if to != null else 0)
		switched.emit(previous_slot, _current)
		return

	# The deploy finished.
	_switch_done_tick = -1
	var deployed := current()
	if deployed != null:
		deployed.behaviour.deploy(ctx)
		_next_use_tick = maxi(_next_use_tick, ctx.tick)


func _charge_value(slot: GSWeaponSlot, tick: int) -> float:
	if _charge_started < 0 or not slot.def.is_charged():
		return 1.0
	return charge_for(slot.def, tick - _charge_started)
