@tool
extends "gs_weapon_arsenal_reload.gd"

## Which lane a tick of [GSWeaponArsenal] takes (idle, cooling or the full tick), asked of gs-sim's kernel.


## Whether [method simulate_tick] would only tick the weapon in hand: no button, no other slot, nothing timed or
## bursting, a behaviour that reads no context. With [param tick], a reload or switch waiting on [member clock_waits]
## is idle too (API 84).
func is_idle_for(command: GSWeaponCommand, previous: GSWeaponCommand, tick: int = -1) -> bool:
	if lane_for(command, previous, tick, false, false, false) != LANE_IDLE:
		return false
	# With nobody to answer the posture, a behaviour that reads one still needs the full context.
	return idle_posture.is_valid() or not current().behaviour.tick_needs_context()


## The buttons a cooling tick ([method cooling_row_for]) must not hold: each one would make [method simulate_tick] do
## more than count the cadence down (a reload, a switch, a fire-mode change, the aim), or a rig read the aim.
const COOLING_REFUSED := GSWeaponCommand.BUTTON_ALT | GSWeaponCommand.BUTTON_RELOAD | GSWeaponCommand.BUTTON_USE \
		| GSWeaponCommand.BUTTON_NEXT | GSWeaponCommand.BUTTON_PREVIOUS | GSWeaponCommand.BUTTON_LAST \
		| GSWeaponCommand.BUTTON_DROP | GSWeaponCommand.BUTTON_AIM | GSWeaponCommand.BUTTON_FIRE_MODE


## Whether [method simulate_tick] would only tick the weapon in hand with [member idle_posture] and count a held trigger
## inside its cadence (API 59; past it, API 76 one-per-press and API 77 a dry AUTO/HOLD): no other arsenal button or slot,
## nothing switching, charging or bursting. [method cooling_tick_row] or [method cooling_batch_add] then does the tick.
func cooling_row_for(command: GSWeaponCommand, previous: GSWeaponCommand, tick: int, sprinting: bool, blocks_fire: bool) -> bool:
	return idle_posture.is_valid() and lane_for(command, previous, tick, sprinting, blocks_fire, true) == LANE_COOL


## [method lane_for]'s answers (API 79): neither lane, the idle lane ([method is_idle_for]), the cooling lane
## ([method cooling_row_for]).
const LANE_NONE := 0
const LANE_IDLE := 1
const LANE_COOL := 2
const _LANES_CLASS := &"GSSimWeaponLanes"
static var _lanes_native: Object = null
static var _lanes_present: int = -1
## API 87: whether the lanes also take three ticks that fire nothing: the one a trigger comes up on, a trigger held through
## a pending switch, and a held BURST trigger between its shots. Set it with [method set_wide_lanes].
static var wide_lanes := false
## Per behaviour script: whether nothing in its chain hears the trigger come up ([method GSWeaponBehaviour.release]).
static var _deaf_by_script: Dictionary = {}  # perf-lint: allow untyped_array Script -> bool cache, read on release ticks only
## Per behaviour script: its [method GSWeaponBehaviour.tick_needs_context_posed] when that is the stock cached answer, or -1
## when a script in its chain overrides either needs method or listens for the release (so its ticks are full ones).
static var _posed_by_script: Dictionary = {}  # perf-lint: allow untyped_array Script -> int cache, read once per revision bump


## Which lane [param command] takes this tick (API 79): [constant LANE_IDLE] when [method is_idle_for] says so, else
## [constant LANE_COOL] when [param cool_ok] and [method cooling_row_for] say so, else [constant LANE_NONE]. Read
## from [member lane_row] by GameSpice Sim's kernel; a behaviour whose scripts override the needs methods or hear the
## release takes the full tick, as does every tick without the library.
func lane_for(command: GSWeaponCommand, previous: GSWeaponCommand, tick: int, sprinting: bool, blocks_fire: bool, cool_ok: bool) -> int:
	if GSWeaponBehaviour.idle_gate == 0 or not _lanes_ready():
		return LANE_NONE
	var rev := int(_revision_box[0])
	if lane_row[LANE_SLOT_REV] != rev:
		lane_refresh()
	var prev_buttons := previous.buttons if previous != null else -1
	# Below zero is a behaviour with its own script in the turn: it takes the full one.
	return maxi(LANE_NONE, _lanes_native.lane(lane_row, rev, command.buttons, command.slot, prev_buttons, tick, sprinting, blocks_fire, cool_ok))


## Sets [member wide_lanes] (API 87) here and in gs-sim's kernel; whether it took. A gs-sim without them keeps it off. A
## table given [method lane_rules] before needs them again.
static func set_wide_lanes(on: bool) -> bool:
	if _lanes_ready():
		if ClassDB.class_has_method(_LANES_CLASS, &"set_wide"):
			_lanes_native.call(&"set_wide", on)  # perf-lint: allow dynamic_call cvar change only; gs-sim may be absent
		else:
			on = false
	wide_lanes = on
	return on


static func _lanes_ready() -> bool:
	if _lanes_native != null:
		return true
	if _lanes_present < 0:
		_lanes_present = 1 if ClassDB.class_exists(_LANES_CLASS) else 0
		if _lanes_present == 1:
			_lanes_native = ClassDB.instantiate(_LANES_CLASS)
			if _lanes_native == null:
				_lanes_present = 0
			else:
				_lanes_native.set_rules(GSWeaponCommand.BUTTON_ATTACK, COOLING_REFUSED, GSWeaponDef.Fire.CHARGE,
						GSWeaponDef.Fire.BURST, GSWeaponDef.Fire.AUTO, GSWeaponDef.Fire.HOLD)
	return _lanes_native != null


## Re-reads the slot columns of [member lane_row] (the weapon in hand, its fire mode, whether it can pay, its posed needs)
## and stamps them with [method revision]. [method lane_for] calls it when the revision has moved.
func lane_refresh() -> void:
	var slot := current()
	_lane_dirty = true
	lane_row[LANE_SLOT_REV] = int(_revision_box[0])
	if slot == null or slot.behaviour == null:
		lane_row[LANE_HAS_SLOT] = 0
		lane_row[LANE_MODE] = 0
		lane_row[LANE_CAN_PAY] = 0
		lane_row[LANE_NEEDS_POSED] = -1
		return
	lane_row[LANE_HAS_SLOT] = 1
	lane_row[LANE_MODE] = slot.fire_mode()
	lane_row[LANE_CAN_PAY] = 1 if _can_pay(slot) else 0
	lane_row[LANE_NEEDS_POSED] = _posed_needs(slot.behaviour)


## Whether the table [method lane_push] last wrote to asks to be told.
var _lane_tells: bool = false


## Writes [member lane_row] into player row [param row] of [param table] (gs-sim's [code]GSSimPlayerState[/code], API 2)
## when it changed since the last call, its slot columns current; whether it did. [param always] for a table that does
## not have the row yet. API 88: a table with a [code]lane_stale(row)[/code] is told, once per row written, when that row
## changes, so a host calls this again only for the rows the table names.
func lane_push(table: Object, row: int, always: bool = false) -> bool:
	if lane_row[LANE_SLOT_REV] != _revision_box[0]:
		lane_refresh()
	elif not _lane_dirty and not always:
		return false
	_lane_dirty = false
	_table_is(table, row)
	_revision_box[1] = _lane_tells
	return table.call(&"write_lane", row, lane_row)  # perf-lint: allow dynamic_call only when a value changed; gs-sim may be absent


## Points the revision box at player row [param row] of [param table] (or at nothing) and asks a new table once what it
## can do. Every writer of the box goes through here: a table swapped in behind the answers is called for methods it lacks.
func _table_is(table: Object, row: int) -> void:
	if _revision_box[2] != table:
		_revision_box[2] = table
		var there := is_instance_valid(table)
		_lane_tells = there and table.has_method(&"lane_stale")  # perf-lint: allow dynamic_call once per table; an older gs-sim has no lane_stale
		_feeds = there and table.has_method(&"write_feed")  # perf-lint: allow dynamic_call once per table; an older gs-sim has no write_feed
		_spends = there and table.has_method(&"spend_use")  # perf-lint: allow dynamic_call once per table; an older gs-sim has no spend_use
	_revision_box[3] = row


## Hands [param table] the fire modes and buttons its lanes are judged by, once per table and after [method set_wide_lanes].
static func lane_rules(table: Object) -> void:
	table.call(&"set_lane_rules", GSWeaponCommand.BUTTON_ATTACK, COOLING_REFUSED, GSWeaponDef.Fire.CHARGE,  # perf-lint: allow dynamic_call once per table; gs-sim may be absent
			GSWeaponDef.Fire.BURST, GSWeaponDef.Fire.AUTO, GSWeaponDef.Fire.HOLD)
	if ClassDB.class_has_method(table.get_class(), &"set_lane_wide"):
		table.call(&"set_lane_wide", wide_lanes)  # perf-lint: allow dynamic_call once per table; gs-sim may be absent


static func _posed_needs(b: GSWeaponBehaviour) -> int:
	var script := b.get_script() as Script
	if script == null:
		return -1
	var known: Variant = _posed_by_script.get(script)
	if known != null:
		return int(known)
	var needs := 1 if b.tick_needs_context_posed() else 0
	if not _deaf_to_release(b) or _overrides(script, &"tick_needs_context", &"tick_needs_context_posed"):
		needs = -1
	_posed_by_script[script] = needs
	return needs


static func _deaf_to_release(b: GSWeaponBehaviour) -> bool:
	var script := b.get_script() as Script
	if script == null:
		return false
	var known: Variant = _deaf_by_script.get(script)
	if known == null:
		known = not _overrides(script, &"_release", &"release")
		_deaf_by_script[script] = known
	return known


## Whether [param script] or a base of it, short of the stock behaviour and hitscan, defines either method.
static func _overrides(script: Script, one: StringName, other: StringName) -> bool:
	var walk := script
	while walk != null:
		var file := walk.resource_path.get_file()
		if file != "gs_weapon_behaviour.gd" and file != "gs_weapon_hitscan.gd":
			for method in walk.get_script_method_list():
				var m: String = method["name"]
				if m == one or m == other:
					return true
		walk = walk.get_base_script()
	return false


## Whether the weapon can pay for one use right now.
func _can_pay(slot: GSWeaponSlot) -> bool:
	var def := slot.def

	if not def.uses_ammo():
		return true

	if def.uses_magazine():
		return slot.magazine >= def.cost_per_use

	return def.infinite_reserve or _ammo.has(def.ammo_type, def.cost_per_use)
