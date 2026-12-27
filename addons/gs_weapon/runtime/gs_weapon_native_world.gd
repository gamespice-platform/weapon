## Arsenals whose turns gs-sim's `GSSimWorld` takes: seats them there and sends script writes over. The world writes a
## turn into them and emits their signals itself (gs-sim API 205). One of these per world.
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

const CHANNEL := &"weapon"
const HELD := 14
const FIRED := 44
## The clocks an arsenal keeps itself; the ones after them belong to its rig.
const OWN_CLOCKS := 14
const CLOCKS := 23
## What a held row says after the weapon, magazine and fire mode, as [member GSWeaponBehaviour.state] names it.
const STATE_KEYS: Array[StringName] = [
	&"since_use", &"bloom", &"motion", &"spread_factor", &"spread_now", &"recoil_n", &"recoil_tick", &"recoil_ax",
	&"recoil_ay",
]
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

var _arsenals: Dictionary[int, GSWeaponArsenal] = {}
var _rules: Dictionary[int, Dictionary] = {}
## What the revision box pointed at before the seat took it.
var _boxes: Dictionary[int, Array] = {}
var _stale: Dictionary[int, bool] = {}
var _sent: Array[Dictionary] = []
var _stamps := PackedInt64Array()
var _types_sent := -1
var _epoch := -1
var _spread := PackedFloat64Array()
var _cone := false
var _rate := 0
var _told: Dictionary[String, bool] = {}


## Takes [param p_world], a `GSSimWorld`. False when it is older than this file.
# hot-script: once per world opened, not per tick
func open(p_world: Object) -> bool:
	if p_world == null or not p_world.has_method(&"raise_events"):  # perf-lint: allow dynamic_call once per world; an older gs-sim has no raise_events
		_say_once("native weapon turns need the GameSpice Sim library, API 205 or newer: the script keeps them")
		return false
	world = p_world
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


## Has the world write what its turns changed into the arsenals. Signals come after, with [method raise_events], so a
## listener that writes to an arsenal finds it whole and marks it stale.
# native-twin: GSSimWorld.write_back
func read_back() -> void:
	var left: PackedInt64Array = world.call(&"write_back", _arsenals, defs.defs, defs.pools, self, rig_in)  # perf-lint: allow dynamic_call gs-sim is reached by name
	for id in left:
		_say_once("a native turn left player %d with a weapon the catalogue cannot make: the script's weapons stand" % id)  # perf-lint: allow string_build only for a turn that failed
		lane_stale(id)
	# A weapon with its own script is simulated there after the turn, and its state is not watched.
	var scripted: PackedInt64Array = world.call(&"scripted")  # perf-lint: allow dynamic_call gs-sim is reached by name
	for i in range(0, scripted.size(), 2):
		lane_stale(scripted[i])


## Raises the signals the arsenals would have raised during the turn, in the order things happened.
# native-twin: GSSimWorld.raise_events
func raise_events() -> void:
	world.call(&"raise_events", _arsenals, defs.pools)  # perf-lint: allow dynamic_call gs-sim is reached by name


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

## The world's write_back asks for this when a turn moved, added or dropped a weapon: lays the weapons of
## [param arsenal] out as [param rows] ([constant HELD] each) say; false when the catalogue cannot make one. The world fills in their numbers.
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
			var made: GSResult = arsenal.catalogue.instantiate(def.id, arsenal, def)
			if not made.ok:
				return false
			piece = GSWeaponSlot.make(def, made.value)
			piece.revision_box = arsenal._revision_box
		var number := int(rows[at])
		if rows[at + 1] == 0.0:
			slots[number] = piece
		else:
			shelf.get_or_add(number, []).append(piece)  # perf-lint: allow alloc only when a turn moved a weapon
	arsenal._slots = slots
	arsenal._shelf = shelf
	arsenal._bump_revision()
	return true


func _say_once(text: String) -> void:
	if _told.has(text):
		return
	_told[text] = true
	GSLog.warn(CHANNEL, text)
