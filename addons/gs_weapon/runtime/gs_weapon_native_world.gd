## Arsenals whose turns gs-sim's `GSSimWorld` (API 6) takes: seats them there, reads back what a turn left in them, and
## raises the same signals. One of these per world.
##
## A script write to a seated arsenal (a pickup, a spawn loadout, an admin's give) marks it stale through its revision
## box, once, and [method refresh] sends it over again before the next turn. So a settled player costs nothing here.
## Everything the turns do not cover stays with [method GSWeaponArsenal.simulate]: see [method seat].
## Preloaded by path (no class_name), so a pack that loads gs_weapon by path parses it too.
extends RefCounted

const _Defs := preload("res://addons/gs_weapon/runtime/gs_weapon_native_defs.gd")
const _Rows := preload("res://addons/gs_weapon/behaviour/gs_weapon_hitscan_native_rows.gd")
const _Round := preload("res://addons/gs_weapon/behaviour/gs_weapon_hitscan_round.gd")
const _Epoch := preload("res://addons/gs_weapon/core/gs_weapon_tuning_epoch.gd")

const WORLD_API := 6
const CHANNEL := &"weapon"
const HELD := 14
const FIRED := 44
const EVENT := 5
## The clocks an arsenal keeps itself; the ones after them belong to its rig.
const OWN_CLOCKS := 14
const CLOCKS := 23
## What a held row says after the weapon, magazine and fire mode, as [member GSWeaponBehaviour.state] names it.
const STATE_KEYS: Array[StringName] = [
	&"since_use", &"bloom", &"motion", &"spread_factor", &"spread_now", &"recoil_n", &"recoil_tick", &"recoil_ax",
	&"recoil_ay",
]
## The state keys the script keeps as whole numbers.
const STATE_INTS: Array[StringName] = [&"since_use", &"recoil_n", &"recoil_tick"]
const KINDS: Array[StringName] = [
	GSWeaponOutcome.KIND_NONE, GSWeaponOutcome.KIND_SHOT, GSWeaponOutcome.KIND_SWING, GSWeaponOutcome.KIND_BEAM,
	GSWeaponOutcome.KIND_SPAWN, GSWeaponOutcome.KIND_THROW,
]
const KIND_SCRIPT := 6

var world: Object = null
var defs := _Defs.new()
## The scale per hit group `GSSimWorld.set_damage_types` takes; empty keeps the standard ones.
var hit_groups := PackedFloat64Array()
## `(id: int)`, after a player was added to the world (again): the host sends its target, allowed slots and vitals.
var seated: Callable = Callable()
## `(id: int, clocks: PackedFloat64Array) -> PackedFloat64Array`: the rig's own nine clocks (from [constant
## OWN_CLOCKS] on) filled in on the way over, and `(id: int, clocks: PackedFloat64Array)` handed back after a turn.
var rig_out: Callable = Callable()
var rig_in: Callable = Callable()
## Whether the world itself writes a turn into the arsenals ([code]GSSimWorld.write_back[/code], gs-sim API 132). Off, or
## with an older gs-sim, [method read_back] does.
var native_back := true

var _arsenals: Dictionary[int, GSWeaponArsenal] = {}
var _rules: Dictionary[int, Dictionary] = {}
## What the revision box pointed at before the seat took it.
var _boxes: Dictionary[int, Array] = {}
var _stale: Dictionary[int, bool] = {}
var _sent: Array[Dictionary] = []
var _stamps := PackedInt64Array()
var _types_sent := -1
## Whether the world writes a turn into the arsenals itself (gs-sim API 132).
var _writes_back := false
var _epoch := -1
var _spread := PackedFloat64Array()
var _cone := false
var _rate := 0
var _told: Dictionary[String, bool] = {}


## Takes [param p_world], a `GSSimWorld`. False when it is older than this file.
# hot-script: once per world opened, not per tick
func open(p_world: Object) -> bool:
	var api: Variant = p_world.get(&"API") if p_world != null else null  # perf-lint: allow dynamic_call only when a script wrote to an arsenal or a def, not per tick
	if api == null and p_world != null:
		api = ClassDB.class_get_integer_constant(p_world.get_class(), &"API")
	if api == null or int(api) < WORLD_API:
		_say_once("native weapon turns need GSSimWorld API %d, this gs-sim has %s: the script keeps them" % [WORLD_API, api])  # perf-lint: allow string_build only when a script wrote to an arsenal or a def, not per tick
		return false
	world = p_world
	_writes_back = world.has_method(&"write_back")  # perf-lint: allow dynamic_call once per world; an older gs-sim has no write_back
	return true


func has(id: int) -> bool:
	return _arsenals.has(id)


## Hands [param arsenal]'s turns to the world as player [param id], who must be in the player state the world is bound
## to. False, with the reason logged, when they have to stay in the script: a GDScript subclass of the arsenal may
## override any part of a turn, and one world has one set of spread rules.
func seat(id: int, arsenal: GSWeaponArsenal) -> bool:
	if world == null or arsenal == null or not arsenal._ready_for_use:
		return false
	var script: Script = arsenal.get_script()
	if script != GSWeaponArsenal:
		_say_once("%s extends GSWeaponArsenal: its owners keep the script turn" % script.resource_path)  # perf-lint: allow string_build only when a script wrote to an arsenal or a def, not per tick
		return false
	if not _arsenals.is_empty() and not _same_rules(arsenal):
		_say_once("an arsenal with other spread rules or tick rate than the rest keeps the script turn")
		return false
	if _arsenals.is_empty():
		_send_spread(arsenal)
	if _arsenals.has(id):
		unseat(id)
	_arsenals[id] = arsenal
	_boxes[id] = arsenal._revision_box.slice(1)
	_stale[id] = true
	return true


## Gives player [param id] back to the script, which has everything already: a turn's results are written back at once.
func unseat(id: int) -> void:
	if not _arsenals.has(id):
		return
	var arsenal := _arsenals[id]
	if is_instance_valid(arsenal):
		var box := arsenal._revision_box
		var before := _boxes[id]
		box[1] = false
		arsenal._table_is(before[1], before[2])
		arsenal._lane_dirty = true
	if _rules.has(id):
		world.call(&"remove_player", id)  # perf-lint: allow dynamic_call gs-sim is reached by name
	_arsenals.erase(id)
	_boxes.erase(id)
	_rules.erase(id)
	_stale.erase(id)


func clear() -> void:
	for id: int in _arsenals.keys():
		unseat(id)


## An arsenal's revision box says something wrote to it. The row is the player's id.
func lane_stale(id: int) -> void:
	if _arsenals.has(id):
		_stale[id] = true


## Sends over what the script changed since the last turn. Call it right before `GSSimWorld.turns`.
func refresh() -> void:
	if _epoch != _Epoch.value:
		_epoch = _Epoch.value
		_resend_tuned()
	if _stale.is_empty():
		return
	var ids := _stale.keys()
	_stale.clear()
	for id: int in ids:
		var arsenal := _arsenals[id]
		if not is_instance_valid(arsenal):
			unseat(id)
		elif not _send(id, arsenal):
			_say_once("gs-sim refused an arsenal (player %d): the script takes its turns" % id)  # perf-lint: allow string_build only when a script wrote to an arsenal or a def, not per tick
			unseat(id)


## Writes back what `GSSimWorld.turns` changed. Signals come after, with [method raise_events], so a listener that
## writes to an arsenal finds it whole and marks it stale.
# native-twin: GSSimWorld.write_back
func read_back() -> void:
	var ids: PackedInt64Array
	if _writes_back and native_back:
		ids = world.call(&"write_back", _arsenals, defs.defs, defs.pools, self, rig_in)  # perf-lint: allow dynamic_call gs-sim is reached by name
	else:
		ids = world.call(&"changed")  # perf-lint: allow dynamic_call gs-sim is reached by name
	for id in ids:
		if _arsenals.has(id):
			_take(id, _arsenals[id])
	# A weapon with its own script is simulated there after the turn, and its state is not watched.
	var left: PackedInt64Array = world.call(&"scripted")  # perf-lint: allow dynamic_call gs-sim is reached by name
	for i in range(0, left.size(), 2):
		lane_stale(left[i])


## Raises the signals the arsenals would have raised during the turn, in the order things happened.
func raise_events() -> void:
	var rows: PackedFloat64Array = world.call(&"events")  # perf-lint: allow dynamic_call gs-sim is reached by name
	for at in range(0, rows.size(), EVENT):
		var arsenal: GSWeaponArsenal = _arsenals.get(int(rows[at]))
		if arsenal == null:
			continue
		var a := int(rows[at + 2])
		var b := int(rows[at + 3])
		match int(rows[at + 1]):
			0: arsenal.dry_used.emit(a)  # perf-lint: allow emit_in_loop one signal per thing that happened; most ticks none
			1: arsenal.reload_started.emit(a)  # perf-lint: allow emit_in_loop one signal per thing that happened; most ticks none
			2: arsenal.reload_finished.emit(a, b)  # perf-lint: allow emit_in_loop one signal per thing that happened; most ticks none
			3: arsenal.charge_full.emit(a)  # perf-lint: allow emit_in_loop one signal per thing that happened; most ticks none
			4: arsenal.switched.emit(a, b)  # perf-lint: allow emit_in_loop one signal per thing that happened; most ticks none
			5: arsenal.fire_mode_changed.emit(a, b)  # perf-lint: allow emit_in_loop one signal per thing that happened; most ticks none
			6: arsenal.ammo_changed.emit(defs.pools[a], b)  # perf-lint: allow emit_in_loop one signal per thing that happened; most ticks none
			7: arsenal.carried_changed.emit()  # perf-lint: allow emit_in_loop one signal per thing that happened; most ticks none


## What was fired in the last turns as the outcomes [method GSWeaponArsenal.simulate] returns, `into[id]`, and the row
## of `GSSimWorld.fired` each came from, `rows[id]`. [signal GSWeaponArsenal.used] is not raised: the caller does, once
## it has added what it knows.
func outcomes(fired: PackedFloat64Array, into: Dictionary[int, GSWeaponOutcome], rows: Dictionary[int, int]) -> void:
	if not fired.is_empty():
		var rays: PackedVector3Array = world.call(&"rays")  # perf-lint: allow dynamic_call gs-sim is reached by name
		for at in range(0, fired.size(), FIRED):
			var id := int(fired[at])
			var kind := int(fired[at + 1])
			if kind <= 0 or kind >= KIND_SCRIPT or not _arsenals.has(id):
				continue
			into[id] = _outcome(fired, at, rays, _arsenals[id])
			rows[id] = at
	var stopped: PackedInt64Array = world.call(&"stopped")  # perf-lint: allow dynamic_call gs-sim is reached by name
	for id in stopped:
		if into.has(id) or not _arsenals.has(id):
			continue
		var slot := _arsenals[id].current()
		var out := GSWeaponOutcome.of(GSWeaponOutcome.KIND_BEAM)
		out.used = false
		out.add_event({"event": "beam_stopped", "weapon": String(slot.id()) if slot != null else ""})  # perf-lint: allow alloc once per use
		into[id] = out


func _outcome(f: PackedFloat64Array, at: int, rays: PackedVector3Array, arsenal: GSWeaponArsenal) -> GSWeaponOutcome:
	var kind := int(f[at + 1])
	var def := defs.defs[int(f[at + 2])]
	var out := GSWeaponOutcome.of(KINDS[kind])
	out.recoil = Vector2(f[at + 21], f[at + 22])
	out.recoil_recovery = f[at + 23]
	out.recoil_signed = f[at + 24] != 0.0
	if KINDS[kind] == GSWeaponOutcome.KIND_SPAWN or KINDS[kind] == GSWeaponOutcome.KIND_THROW:
		out.add_spawn(_spawn(f, at, KINDS[kind] == GSWeaponOutcome.KIND_THROW))
		if f[at + 42] != 0.0:
			out.add_event({"event": "cooked_off", "weapon": String(def.id)})  # perf-lint: allow alloc once per use
		return out
	var shot := GSShot.make(def.id, int(f[at]), int(f[at + 5]), int(f[at + 4]))
	shot.origin = Vector3(f[at + 6], f[at + 7], f[at + 8])
	shot.direction = Vector3(f[at + 9], f[at + 10], f[at + 11])
	shot.damage = f[at + 12]
	shot.damage_type = defs.type_at(int(f[at + 13]))
	shot.max_range = f[at + 14]
	shot.spread = f[at + 15]
	shot.splash_radius = f[at + 17]
	shot.splash_damage = f[at + 18]
	shot.splash_type = defs.type_at(int(f[at + 19]))
	shot.splash_hurts_owner = f[at + 20] != 0.0
	var pellets: Array[Vector3] = []  # perf-lint: allow alloc once per use
	pellets.assign(rays.slice(int(f[at + 25]), int(f[at + 26])))
	shot.pellet_count = pellets.size()
	shot.pellets = pellets
	var b := def.tuning as GSWeaponBallistics
	shot.fixed_pattern = KINDS[kind] == GSWeaponOutcome.KIND_SWING or (b != null and b.fixed_pattern)
	if KINDS[kind] == GSWeaponOutcome.KIND_SHOT and b != null:
		_Round.stamp(shot, arsenal, def.id, b)
	out.add_shot(shot)
	return out


func _spawn(f: PackedFloat64Array, at: int, thrown: bool) -> GSWeaponSpawn:
	var spawn := GSWeaponSpawn.make(
		defs.projectiles[int(f[at + 30])], Vector3(f[at + 31], f[at + 32], f[at + 33]),
		Vector3(f[at + 34], f[at + 35], f[at + 36]), int(f[at])
	)
	spawn.tick = int(f[at + 5])
	spawn.damage = f[at + 12]
	spawn.damage_type = defs.type_at(int(f[at + 13]))
	spawn.splash_radius = f[at + 17]
	spawn.splash_damage = f[at + 18]
	spawn.gravity_scale = f[at + 37]
	spawn.radius = f[at + 38]
	spawn.life_ticks = int(f[at + 39])
	if thrown:
		spawn.fuse_ticks = int(f[at + 40])
		spawn.meta["cooked_ticks"] = int(f[at + 41])
	else:
		spawn.meta["charge"] = f[at + 43]
	return spawn


# --- Over ------------------------------------------------------------------------------------------------------------

func _send(id: int, arsenal: GSWeaponArsenal) -> bool:
	arsenal.idle_recall()
	if _holds_itself(arsenal):
		return false
	var rules := _rules_of(arsenal)
	if not _rules.has(id) or _rules[id] != rules:
		if _rules.has(id):
			world.call(&"remove_player", id)  # perf-lint: allow dynamic_call gs-sim is reached by name
			_rules.erase(id)
		if not world.call(&"add_player", id, rules):  # perf-lint: allow dynamic_call gs-sim is reached by name
			return false
		_rules[id] = rules
		if seated.is_valid():
			seated.call(id)  # perf-lint: allow dynamic_call only when a script wrote to an arsenal or a def, not per tick
	var held := PackedFloat64Array()
	for number: int in arsenal._slots:
		_held_into(held, number, false, arsenal._slots[number])
	for number: int in arsenal._shelf:
		for piece: GSWeaponSlot in arsenal._shelf[number]:
			_held_into(held, number, true, piece)
	if not _send_defs(arsenal) or not world.call(&"set_held", id, held):  # perf-lint: allow dynamic_call gs-sim is reached by name
		return false
	var pools := PackedInt64Array()
	for pool in arsenal._ammo.pools():
		defs.pool_of(pool)
	for pool in defs.pools:
		pools.append(arsenal._ammo.count(pool))
		pools.append(arsenal._ammo.cap(pool))
	var clocks := _clocks(arsenal)
	if rig_out.is_valid():
		clocks = rig_out.call(id, clocks)  # perf-lint: allow dynamic_call only when a script wrote to an arsenal or a def, not per tick
	if not world.call(&"set_pools", id, pools) or not world.call(&"set_clocks", id, clocks):  # perf-lint: allow dynamic_call gs-sim is reached by name
		return false
	world.call(&"set_disabled", id, arsenal.disabled)  # perf-lint: allow dynamic_call gs-sim is reached by name
	_watch(id, arsenal)
	return true


## gs-sim's turn fires a charge on release only: a weapon with a max hold time stays in the script.
func _holds_itself(arsenal: GSWeaponArsenal) -> bool:
	for slot: GSWeaponSlot in arsenal._slots.values():
		if arsenal.max_hold_ticks(slot.def) > 0:
			return true
	for shelf: Array in arsenal._shelf.values():
		for slot: GSWeaponSlot in shelf:
			if arsenal.max_hold_ticks(slot.def) > 0:
				return true
	return false


## From here on one script write to the arsenal reports it stale.
func _watch(id: int, arsenal: GSWeaponArsenal) -> void:
	var box := arsenal._revision_box
	arsenal._lane_dirty = false
	arsenal._table_is(self, id)
	box[1] = true


func _rules_of(arsenal: GSWeaponArsenal) -> Dictionary:  # perf-lint: allow untyped_array only when a script wrote to an arsenal or a def, not per tick
	var rules := {  # perf-lint: allow alloc only when a script wrote to an arsenal or a def, not per tick
		"rate": arsenal.tick_rate, "max_slots": arsenal.max_slots, "slot_capacity": arsenal.slot_capacity(),
		"fire_buffer_seconds": arsenal.fire_buffer_seconds, "auto_switch_on_empty": arsenal.auto_switch_on_empty,
	}
	var limit := arsenal.capacity()
	if is_finite(limit):
		rules["capacity"] = limit
	return rules


func _held_into(rows: PackedFloat64Array, number: int, stowed: bool, slot: GSWeaponSlot) -> void:
	rows.append(number)
	rows.append(1.0 if stowed else 0.0)
	rows.append(defs.number(slot.def))
	rows.append(slot.magazine)
	rows.append(slot.fire_mode_index)
	var state: Dictionary = slot.behaviour.state if slot.behaviour != null else {}  # perf-lint: allow untyped_array only when a script wrote to an arsenal or a def, not per tick
	for key in STATE_KEYS:
		rows.append(float(state.get(key, NAN)))


func _clocks(a: GSWeaponArsenal) -> PackedFloat64Array:
	var row := PackedFloat64Array([  # perf-lint: allow alloc only when a script wrote to an arsenal or a def, not per tick
		a._current, a._previous, a._next_use_tick, a._use_index, a._switch_to, a._switch_done_tick,
		1.0 if a._holstering else 0.0, 1.0 if a._reloading else 0.0, a._reload_done_tick, a._burst_left,
		a._charge_started, 1.0 if a._charge_announced else 0.0, a._held_ticks, a._buffer_until,
	])
	row.resize(CLOCKS)
	return row


## Sends the weapons met since the last time; the numbers already given stay. The first ones replace whatever the world
## held: a host keeps one world and opens a new one of these on it for every roster, and the numbers start at 0 again.
func _send_defs(arsenal: GSWeaponArsenal) -> bool:
	if _sent.size() == defs.defs.size():
		return true
	var fresh: Array[Dictionary] = []  # perf-lint: allow alloc only when a script wrote to an arsenal or a def, not per tick
	for i in range(_sent.size(), defs.defs.size()):
		fresh.append(defs.row_of(defs.defs[i], arsenal))
	_send_types()
	if not _take_rows(fresh):
		return false
	for row in fresh:
		_stamps.append(_stamp(defs.defs[_sent.size()]))
		_sent.append(row)
	return true


## Whether the world numbered [param fresh] as [member defs] did. Its table is as it was when not.
func _take_rows(fresh: Array[Dictionary]) -> bool:
	if _sent.is_empty():
		if world.call(&"set_weapons", fresh):  # perf-lint: allow dynamic_call gs-sim is reached by name
			return true
		_say_once("gs-sim did not take the first %d weapon rows" % fresh.size())  # perf-lint: allow string_build only when a script wrote to an arsenal or a def, not per tick
		return false
	# No rows adds nothing and answers the next number.
	var none: Array[Dictionary] = []  # perf-lint: allow alloc only when a script wrote to an arsenal or a def, not per tick
	var next: int = world.call(&"append_weapons", none)  # perf-lint: allow dynamic_call gs-sim is reached by name
	if next == _sent.size() and int(world.call(&"append_weapons", fresh)) == next:  # perf-lint: allow dynamic_call gs-sim is reached by name
		return true
	_say_once("gs-sim did not take %d weapon rows (next number %d, %d expected)" % [fresh.size(), next, _sent.size()])  # perf-lint: allow string_build only when a script wrote to an arsenal or a def, not per tick
	return false


func _send_types() -> void:
	if _types_sent == defs.types.size():
		return
	_types_sent = defs.types.size()
	if not world.call(&"set_damage_types", defs.type_rows(), hit_groups):  # perf-lint: allow dynamic_call gs-sim is reached by name
		_say_once("gs-sim did not take the damage types")


func _stamp(def: GSWeaponDef) -> int:
	var b := def.tuning as GSWeaponBallistics
	return def.revision + (b.accuracy_revision[0] if b != null else 0)


## A tuning field moved somewhere. Only a weapon whose own numbers did is worked out again, and only a row that came
## out different is sent: aiming on a client in this process scales a field and puts it back every tick.
func _resend_tuned() -> void:
	var arsenal: GSWeaponArsenal = null
	for id: int in _arsenals:
		if is_instance_valid(_arsenals[id]):
			arsenal = _arsenals[id]
			break
	if arsenal == null:
		return
	if not _same_rules(arsenal):
		_send_spread(arsenal)
	for i in _sent.size():
		var stamp := _stamp(defs.defs[i])
		if stamp == _stamps[i]:
			continue
		_stamps[i] = stamp
		var row := defs.row_of(defs.defs[i], arsenal)
		if row == _sent[i]:
			continue
		_send_types()
		if world.call(&"replace_weapon", i, row):  # perf-lint: allow dynamic_call gs-sim is reached by name
			_sent[i] = row
		else:
			_say_once("gs-sim did not take the new numbers of %s" % defs.defs[i].id)  # perf-lint: allow string_build only when a script wrote to an arsenal or a def, not per tick


func _same_rules(arsenal: GSWeaponArsenal) -> bool:
	return arsenal.tick_rate == _rate and arsenal.crosshair_cone == _cone \
		and _Rows.rules_row(arsenal.spread_rules, arsenal.tick_rate) == _spread


func _send_spread(arsenal: GSWeaponArsenal) -> void:
	_rate = arsenal.tick_rate
	_cone = arsenal.crosshair_cone
	_spread = _Rows.rules_row(arsenal.spread_rules, _rate)
	if not world.call(&"set_spread", _spread, _cone, _rate):  # perf-lint: allow dynamic_call gs-sim is reached by name
		_say_once("gs-sim did not take the spread rules")


# --- Back ------------------------------------------------------------------------------------------------------------

func _take(id: int, arsenal: GSWeaponArsenal) -> void:
	if not is_instance_valid(arsenal):
		return
	var held: PackedFloat64Array = world.call(&"held", id)  # perf-lint: allow dynamic_call gs-sim is reached by name
	var pools: PackedInt64Array = world.call(&"pools", id)  # perf-lint: allow dynamic_call gs-sim is reached by name
	var clocks: PackedFloat64Array = world.call(&"clocks", id)  # perf-lint: allow dynamic_call gs-sim is reached by name
	if clocks.size() < CLOCKS:
		return
	arsenal._revision_box[1] = false
	if not _held_same(held, arsenal) and not _rebuild(held, arsenal):
		_say_once("a native turn left player %d with a weapon the catalogue cannot make: the script's weapons stand" % id)  # perf-lint: allow string_build only for an arsenal a turn changed
		_stale[id] = true
		return
	for i in pools.size() >> 1:
		if i >= defs.pools.size():
			break
		if arsenal._ammo.cap(defs.pools[i]) != pools[i * 2 + 1]:
			arsenal._ammo.set_cap(defs.pools[i], pools[i * 2 + 1])
		if arsenal._ammo.count(defs.pools[i]) != pools[i * 2]:
			arsenal._ammo.set_count(defs.pools[i], pools[i * 2])
	_take_clocks(clocks, arsenal)
	if rig_in.is_valid():
		rig_in.call(id, clocks)  # perf-lint: allow dynamic_call only for an arsenal a turn changed
	_watch(id, arsenal)


func _take_clocks(c: PackedFloat64Array, a: GSWeaponArsenal) -> void:
	a._next_use_tick = int(c[2])
	a._use_index = int(c[3])
	a._switch_to = int(c[4])
	a._holstering = c[6] != 0.0
	a._charge_announced = c[11] != 0.0
	a._previous = int(c[1])
	a._burst_left = int(c[9])
	a._charge_started = int(c[10])
	a._held_ticks = int(c[12])
	a._buffer_until = int(c[13])
	if a._switch_done_tick != int(c[5]):
		a._switch_done_tick = int(c[5])
	if a._reload_done_tick != int(c[8]):
		a._reload_done_tick = int(c[8])
	if a._reloading != (c[7] != 0.0):
		a._reloading = c[7] != 0.0
	if a._current != int(c[0]):
		a._current = int(c[0])


## Writes the rows into the weapons already there. False when a turn moved, added or dropped one.
func _held_same(rows: PackedFloat64Array, arsenal: GSWeaponArsenal) -> bool:
	var pieces: Array[GSWeaponSlot] = []  # perf-lint: allow alloc only for an arsenal a turn changed
	var shelved: Dictionary[int, int] = {}  # perf-lint: allow alloc only for an arsenal a turn changed
	var total := arsenal._slots.size()
	for list: Array in arsenal._shelf.values():
		total += list.size()
	if total * HELD != rows.size():
		return false
	for at in range(0, rows.size(), HELD):
		var number := int(rows[at])
		var slot: GSWeaponSlot = null
		if rows[at + 1] == 0.0:
			slot = arsenal._slots.get(number)
		else:
			var list: Array = arsenal._shelf.get(number, [])  # perf-lint: allow all only for an arsenal a turn changed
			var nth: int = shelved.get(number, 0)
			shelved[number] = nth + 1
			slot = list[nth] if nth < list.size() else null
		if slot == null or defs.index_by_def.get(slot.def, -1) != int(rows[at + 2]):
			return false
		pieces.append(slot)
	for i in pieces.size():
		_piece_from(rows, i * HELD, pieces[i])
	return true


func _rebuild(rows: PackedFloat64Array, arsenal: GSWeaponArsenal) -> bool:
	var spare: Array[GSWeaponSlot] = []  # perf-lint: allow alloc only when a turn moved a weapon
	spare.assign(arsenal._slots.values())
	for list: Array in arsenal._shelf.values():
		spare.append_array(list)
	var slots := {}  # perf-lint: allow alloc only when a turn moved a weapon
	var shelf := {}  # perf-lint: allow alloc only when a turn moved a weapon
	for at in range(0, rows.size(), HELD):
		var def := defs.defs[int(rows[at + 2])]
		var piece: GSWeaponSlot = null
		for s in spare:
			if s.def == def:
				piece = s
				break
		if piece != null:
			spare.erase(piece)
		else:
			var made: GSResult = arsenal.catalogue.instantiate(def.id, arsenal)
			if not made.ok:
				return false
			piece = GSWeaponSlot.make(def, made.value)
			piece.revision_box = arsenal._revision_box
		_piece_from(rows, at, piece)
		var number := int(rows[at])
		if rows[at + 1] == 0.0:
			slots[number] = piece
		else:
			shelf.get_or_add(number, []).append(piece)  # perf-lint: allow alloc only when a turn moved a weapon
	arsenal._slots = slots
	arsenal._shelf = shelf
	arsenal._bump_revision()
	return true


func _piece_from(rows: PackedFloat64Array, at: int, slot: GSWeaponSlot) -> void:
	if slot.magazine != int(rows[at + 3]):
		slot.magazine = int(rows[at + 3])
	if slot.fire_mode_index != int(rows[at + 4]):
		slot.fire_mode_index = int(rows[at + 4])
	if slot.behaviour == null:
		return
	var state: Dictionary = slot.behaviour.state  # perf-lint: allow untyped_array only for an arsenal a turn changed
	for k in STATE_KEYS.size():
		var value := rows[at + 5 + k]
		if is_nan(value):
			state.erase(STATE_KEYS[k])
		elif STATE_KEYS[k] in STATE_INTS:
			state[STATE_KEYS[k]] = int(value)
		else:
			state[STATE_KEYS[k]] = value


func _say_once(text: String) -> void:
	if _told.has(text):
		return
	_told[text] = true
	GSLog.warn(CHANNEL, text)
