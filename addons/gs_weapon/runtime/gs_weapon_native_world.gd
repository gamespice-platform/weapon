## Arsenals whose turns gs-sim's `GSSimWorld` takes: seats them there and sends script writes over. The world writes a
## turn into them and emits their signals itself (gs-sim API 205). One of these per world.
##
## A script write to a seated arsenal (a pickup, a spawn loadout, an admin's give) marks it stale through its revision
## box, once, and [method refresh] sends it over again before the next turn. So a settled player costs nothing here.
## Everything the turns do not cover stays with [method GSWeaponArsenal.simulate]: see [method seat].
## Preloaded by path (no class_name), so a pack that loads gs_weapon by path parses it too.
extends RefCounted

const _Defs := preload("res://addons/gs_weapon/runtime/gs_weapon_native_defs.gd")
const _Epoch := preload("res://addons/gs_weapon/core/gs_weapon_tuning_epoch.gd")

const CHANNEL := &"weapon"
const HELD := 14
const FIRED := 44
## The clocks an arsenal keeps itself; the ones after them belong to its rig.
const OWN_CLOCKS := 14
const CLOCKS := 23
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

var _fired: RefCounted = null
var _seat: Object = null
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
	_seat = GSNativeHooks.make(&"GSSimWeaponSeat", "native weapon turns cannot be seated")
	return _seat != null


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
	if not _arsenals.is_empty() and not _seat.call(&"same_rules", self, arsenal):  # perf-lint: allow dynamic_call once per seated arsenal
		_say_once("an arsenal with other spread rules or tick rate than the rest keeps the script turn")
		return false
	if _arsenals.is_empty():
		_seat.call(&"send_spread", self, arsenal)  # perf-lint: allow dynamic_call once per roster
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
		_seat.call(&"resend_tuned", self)  # perf-lint: allow dynamic_call one native call, only when a tuning field moved
	if not _stale.is_empty():
		_seat.call(&"refresh", self)  # perf-lint: allow dynamic_call one native call sends every stale arsenal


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
# native-twin: GSSimWeaponFired.outcomes
func outcomes(fired: PackedFloat64Array, into: Dictionary[int, GSWeaponOutcome], rows: Dictionary[int, int]) -> void:
	if _fired == null:
		_fired = GSNativeHooks.make(&"GSSimWeaponFired", "no weapon outcomes from the native world")
		if _fired == null:
			return
		_fired.call(&"setup", GSWeaponOutcome, GSShot, GSWeaponSpawn)  # perf-lint: allow dynamic_call gs-sim is reached by name, once
	_fired.call(&"outcomes", fired, world.call(&"rays"), world.call(&"stopped"), _arsenals, defs.defs, defs.types, defs.projectiles, into, rows)  # perf-lint: allow dynamic_call one native call builds every outcome


func _say_once(text: String) -> void:
	if _told.has(text):
		return
	_told[text] = true
	GSLog.warn(CHANNEL, text)
