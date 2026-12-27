@tool
extends "gs_weapon_arsenal_state.gd"
## Carrying, dropping and fire modes for [GSWeaponArsenal]; a layer between the state and the state machine so neither file grows past the size gate.

const CHANNEL := "weapon.arsenal"

## Takes a weapon away. Switches off it first if it is the one in hand.
func take(slot: int) -> GSResult:
	if not _slots.has(slot):
		return GSResult.fail(GSError.CODE_INVALID, "Nothing in slot %d." % slot)

	if _current == slot and _shelf_of(slot).is_empty():
		var next := _first_other_slot(slot)
		_force_select(next)

	var behind := _shelf_of(slot)
	if behind.is_empty():
		_slots.erase(slot)
	else:
		_slots[slot] = behind.pop_front()
		if behind.is_empty():
			_shelf.erase(slot)
	carried_changed.emit()
	return GSResult.success(null)


## API 56. On: [method clear] keeps each dropped behaviour renewed ([method GSWeaponBehaviour.renew]) and [method give]
## binds a kept one of the same weapon (about 8% of a kit give; same state key for key, proven in the selftest); one
## that cannot vouch for its renewal is built new. Off (the default) builds every one and forgets what was kept.
var reuse_behaviours: bool = false:
	set(value):
		reuse_behaviours = value
		if not value:
			_kept.clear()

## Weapon id -> a renewed behaviour [method clear] kept for [method give]; at most one per weapon.
var _kept: Dictionary = {}

## How many behaviours [method give] reused instead of building; for a bench and the selftest.
var behaviours_reused: int = 0


## A behaviour for [param id]: a kept one when [member reuse_behaviours] is on and its script is still the one the
## catalogue names, else a new one from [method GSWeaponCatalogue.instantiate].
func _behaviour_for(id: StringName) -> GSResult:
	if reuse_behaviours and _kept.has(id):
		var kept: GSWeaponBehaviour = _kept[id]
		_kept.erase(id)
		var def := catalogue.get_def(id)
		if def != null:
			var script := catalogue._script_for(def)
			if script.ok and script.value == kept.get_script():
				kept.setup(def, self)
				behaviours_reused += 1
				return GSResult.success(kept)
	return catalogue.instantiate(id, self)


func _keep_behaviours() -> void:
	# A renewed behaviour forgets its loan, and with it the held ticks gs-sim counted.
	idle_recall()
	for held: GSWeaponSlot in _slots.values():
		_keep_behaviour(held)
	for behind: Array in _shelf.values():
		for w: GSWeaponSlot in behind:
			_keep_behaviour(w)


func _keep_behaviour(w: GSWeaponSlot) -> void:
	var id := w.id()
	if w.behaviour == null or id == &"" or _kept.has(id):
		return
	if w.behaviour.renew():
		_kept[id] = w.behaviour


func clear() -> void:
	if reuse_behaviours:
		_keep_behaviours()
	_slots.clear()
	_shelf.clear()
	_current = 0
	_previous = 0
	_switch_done_tick = -1
	_reloading = false
	_burst_left = 0
	_charge_started = -1
	carried_changed.emit()


## Drops the heaviest stowed or held weapons (not the one in hand) until under the limit.
## Returns the ids dropped, in order.
func enforce_limit() -> Array[StringName]:
	var dropped: Array[StringName] = []
	while carry != null and carry.enabled and over_by() > 0.0001:
		var worst: GSWeaponSlot = null
		var worst_slot := 0
		for s: int in _slots:
			for w in weapons_in(s):
				if w == current():
					continue
				if worst == null or carry.weight_of(w.def) > carry.weight_of(worst.def):
					worst = w
					worst_slot = s
		if worst == null:
			break
		dropped.append(worst.id())
		if _slots[worst_slot] == worst:
			take(worst_slot)
		else:
			_shelf_of(worst_slot).erase(worst)
			carried_changed.emit()
	return dropped


## Drops the weapon in hand for a world pickup, cancels any reload and switches to the next weapon.
## Returns `{id, magazine, reserve}` plus `fit` and `fm` when set; empty when nothing may be dropped.
## [param keep_slots] (a permanent melee weapon) are never dropped; the reserve goes only when no other weapon shares its pool.
func drop_current(keep_slots: Array[int] = []) -> Dictionary:
	return drop_from_slot(_current, keep_slots)


## [method drop_current] for the weapon at the front of [param slot_number], held or not.
func drop_from_slot(slot_number: int, keep_slots: Array[int] = []) -> Dictionary:
	var held: GSWeaponSlot = _slots.get(slot_number, null)
	if held == null or keep_slots.has(slot_number) or disabled:
		return {}
	var state := {"id": held.id(), "magazine": held.magazine, "reserve": 0}
	if held.fitting != null and not held.fitting.is_empty():
		state["fit"] = held.fitting.to_dictionary()
	if held.fire_mode_index != 0:
		state["fm"] = held.fire_mode_index
	if slot_number == _current:
		_cancel_transient()
	if _shelf_of(slot_number).is_empty():
		var _taken := take(slot_number)
	else:
		_slots[slot_number] = _shelf_of(slot_number).pop_front()
		if _shelf_of(slot_number).is_empty():
			_shelf.erase(slot_number)
		if slot_number == _current:
			var to := current()
			_switch_to = slot_number
			_holstering = false
			_switch_done_tick = -1
			if to != null:
				switched.emit(slot_number, slot_number)
		carried_changed.emit()
	var pool := held.def.ammo_type
	if pool != &"" and not held.def.infinite_reserve:
		var shared := false
		for s: int in _slots:
			for w in weapons_in(s):
				if w.def.ammo_type == pool:
					shared = true
		if not shared:
			state["reserve"] = _ammo.take(pool, _ammo.count(pool))
			ammo_changed.emit(pool, _ammo.count(pool))
	return state


## Brings [param slot] into hand at once, with no holster or deploy delay: a pickup that replaced the weapon in hand puts the new one there, not the next slot's.
func bring_to_hand(slot: int) -> void:
	if _slots.has(slot):
		_force_select(slot)


## Lowers whatever is in hand at once and leaves the hand empty (slot 0), with no holster delay: a thrower whose
## Boomerang is in the air waits for it bare-handed instead of drawing the next weapon. False when already empty.
## [method give] puts the next weapon given into an empty hand, and [method select] draws from it as usual.
func empty_hand() -> bool:
	if _current == 0:
		return false
	_force_select(0)
	return true


## Puts the ammunition, attachments and fire mode of a [method drop_current] state back on the weapon
## [param state] names, which must already be carried (given with `full = false`).
func apply_dropped(state: Dictionary) -> void:
	var def := catalogue.get_def(StringName(state.get("id", &"")))
	if def == null:
		return
	var fit_state: Variant = state.get("fit", null)
	if fit_state is Dictionary and attachments != null:
		var parsed := GSWeaponFitting.from_dictionary(fit_state as Dictionary)
		if parsed.ok:
			var _fitted: Variant = call("fit", def.slot, parsed.value)
	for w in weapons_in(def.slot):
		if w.id() == def.id:
			w.magazine = clampi(int(state.get("magazine", 0)), 0, maxi(w.def.magazine, 0))
			if state.has("fm"):
				w.fire_mode_index = clampi(int(state["fm"]), 0, maxi(w.def.allowed_fire_modes().size() - 1, 0))
	if def.ammo_type != &"" and int(state.get("reserve", 0)) > 0:
		var _added := add_ammo(def.ammo_type, int(state["reserve"]))
	carried_changed.emit()


## Brings the next weapon of the current slot into hand (pressing the slot key again). False when
## the slot holds one weapon.
func cycle_slot(tick: int) -> bool:
	var behind := _shelf_of(_current)
	if disabled or behind.is_empty() or not _slots.has(_current):
		return false
	_cancel_transient()
	behind.append(_slots[_current])
	_slots[_current] = behind.pop_front()
	var to := current()
	_switch_to = _current
	_holstering = false
	_switch_done_tick = tick + ticks_for(to.def, to.def.deploy_ticks)
	switched.emit(_current, _current)
	carried_changed.emit()
	return true


## Adds reserve ammunition. Returns how many rounds actually fitted.
func add_ammo(pool: StringName, amount: int) -> int:
	var added := _ammo.add(pool, amount)
	if added > 0:
		ammo_changed.emit(pool, _ammo.count(pool))
	return added


## The fire mode in hand ([enum GSWeaponDef.Fire]), or -1 with nothing held.
func fire_mode() -> int:
	var s := current()
	return s.fire_mode() if s != null else -1


## The modes the held gun lets the player choose between; one entry when it has no choice.
func fire_modes_available() -> Array[GSWeaponDef.Fire]:
	var s := current()
	var out: Array[GSWeaponDef.Fire] = []
	if s != null:
		out.append_array(s.def.allowed_fire_modes())
	return out


## Selects [param mode] on the held gun; false when the gun does not support it or is mid-burst.
func set_fire_mode(mode: GSWeaponDef.Fire) -> bool:
	var s := current()
	if s == null or _burst_left > 0 or _charge_started >= 0:
		return false
	var i := s.def.allowed_fire_modes().find(mode)
	if i < 0:
		return false
	if i != s.fire_mode_index:
		s.fire_mode_index = i
		GSLog.debug(CHANNEL, "fire mode changed", {"weapon": String(s.id()), "mode": GSWeaponDef.Fire.keys()[mode], "index": i})
		fire_mode_changed.emit(_current, mode)
	return true


## Moves the held gun to its next allowed fire mode; false (nothing changes) when it has only one.
func cycle_fire_mode() -> bool:
	var s := current()
	if s == null:
		return false
	var modes := s.def.allowed_fire_modes()
	if modes.size() < 2:
		return false
	var next := modes[(clampi(s.fire_mode_index, 0, modes.size() - 1) + 1) % modes.size()]
	return set_fire_mode(next)


func _force_select(slot: int) -> void:
	var from := _current
	if from == slot:
		return
	if from != 0:
		_previous = from
	_current = slot
	_switch_done_tick = -1
	_holstering = false
	_cancel_transient()
	switched.emit(from, slot)


func _first_other_slot(besides: int) -> int:
	for s in slots():
		if s != besides:
			return s
	return 0


## Drops everything transient. A switch, a death and a correction all need this.
func _cancel_transient() -> void:
	_reloading = false
	_reload_done_tick = -1
	_burst_left = 0
	_charge_started = -1
	_charge_announced = false
	_held_ticks = 0
	_buffer_until = -1


## Fits [param fitting] to the weapon in [param slot], replacing what was there. The slot's
## definition becomes a copy with the attachments applied (the catalogue's is untouched), a
## magazine above the new capacity is clamped, and an empty fitting restores the base.
func fit(slot: int, fitting: GSWeaponFitting) -> GSResult:
	if attachments == null:
		return GSResult.fail(GSError.CODE_STATE, "This arsenal has no attachment catalogue.")
	var s: GSWeaponSlot = _slots.get(slot, null)
	if s == null:
		return GSResult.fail(GSError.CODE_INVALID, "Nothing in slot %d." % slot)
	return _apply_fitting(s, fitting)


func _apply_fitting(s: GSWeaponSlot, fitting: GSWeaponFitting) -> GSResult:
	var base := catalogue.get_def(s.id())
	if base == null:
		return GSResult.fail(GSError.CODE_INVALID, "%s is not in the catalogue." % String(s.id()))
	var res := attachments.apply(base, fitting)
	if not res.ok:
		return res
	# Only another behaviour is built anew: the same one keeps its state, so a refit does not cool a hot gun.
	if s.def.behaviour_path != (res.value as GSWeaponDef).behaviour_path:
		s.behaviour = catalogue.instantiate(s.id(), self, res.value).value_or(s.behaviour)
	s.def = res.value
	s.behaviour.def = s.def
	s.fitting = null if fitting.is_empty() else fitting.duplicate_fitting()
	s.magazine = mini(s.magazine, s.def.magazine)
	carried_changed.emit()
	return GSResult.success(s)


## What is fitted to [param slot]. Never null; empty when nothing is.
func fitting_at(slot: int) -> GSWeaponFitting:
	var s: GSWeaponSlot = _slots.get(slot, null)
	if s == null:
		return GSWeaponFitting.make(&"")
	if s.fitting == null:
		return GSWeaponFitting.make(s.id())
	return s.fitting.duplicate_fitting()


## [method fitting_at] without the copy, for a reader comparing every snapshot: the slot's own
## fitting, or null when nothing is fitted. Read only; change a fitting through [method fit].
func fitting_ref(slot: int) -> GSWeaponFitting:
	var s: GSWeaponSlot = _slots.get(slot, null)
	return null if s == null else s.fitting
