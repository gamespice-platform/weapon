@tool
extends "gs_weapon_arsenal_reload.gd"

## Which lane a tick of [GSWeaponArsenal] takes (idle, cooling or the full tick), in script and through gs-sim's kernel.


## Whether [method simulate_tick] would only tick the weapon in hand: no button, no other slot, nothing timed or
## bursting, a behaviour that reads no context. With [param tick], a reload or switch waiting on [member clock_waits]
## is idle too (API 84).
func is_idle_for(command: GSWeaponCommand, previous: GSWeaponCommand, tick: int = -1) -> bool:
	if not _ready_for_use or disabled or command.buttons != 0 or (command.slot > 0 and command.slot != _current):
		return false

	if previous != null and previous.buttons != 0:
		return false
	return _idle_rest(tick)


## [method is_idle_for] past the command: nothing timed or under way, and a weapon whose tick reads no context.
func _idle_rest(tick: int) -> bool:
	var waiting := tick >= 0 and tick < lane_row[LANE_WAIT_UNTIL]
	if (not waiting and (_switch_done_tick >= 0 or _reloading)) or _burst_left > 0 or _charge_started >= 0 or _buffer_until >= 0:
		return false

	var slot := current()
	if slot == null:
		return false
	# With a posture the behaviour need not look for one (GSWeaponBehaviour.idle_gate; 0 asks the plain way).
	var gate := GSWeaponBehaviour.idle_gate
	if gate == 0 or not idle_posture.is_valid():
		return not slot.behaviour.tick_needs_context()
	var needs := slot.behaviour.tick_needs_context_posed()
	if gate == 2 and needs != slot.behaviour.tick_needs_context():
		GSWeaponBehaviour.idle_gate_misses += 1
		push_error("gs-weapon idle gate (%s): tick_needs_context_posed says %s, tick_needs_context the opposite" % [slot.def.id, needs])  # perf-lint: allow string_build verify mode, on a miss only
	return not needs


## The buttons a cooling tick ([method cooling_row_for]) must not hold: each one would make [method simulate_tick] do
## more than count the cadence down (a reload, a switch, a fire-mode change, the aim), or a rig read the aim.
const COOLING_REFUSED := GSWeaponCommand.BUTTON_ALT | GSWeaponCommand.BUTTON_RELOAD | GSWeaponCommand.BUTTON_USE \
		| GSWeaponCommand.BUTTON_NEXT | GSWeaponCommand.BUTTON_PREVIOUS | GSWeaponCommand.BUTTON_LAST \
		| GSWeaponCommand.BUTTON_DROP | GSWeaponCommand.BUTTON_AIM | GSWeaponCommand.BUTTON_FIRE_MODE


## Whether [method simulate_tick] would only tick the weapon in hand with [member idle_posture] and count a held trigger
## inside its cadence (API 59; past it, API 76 one-per-press and API 77 a dry AUTO/HOLD): no other arsenal button or slot,
## nothing switching, charging or bursting. [method cooling_tick_row] or [method cooling_batch_add] then does the tick.
func cooling_row_for(command: GSWeaponCommand, previous: GSWeaponCommand, tick: int, sprinting: bool, blocks_fire: bool) -> bool:
	if not _ready_for_use or disabled or _switch_done_tick >= 0 or not idle_posture.is_valid():
		return false
	if (command.buttons & (GSWeaponCommand.BUTTON_ATTACK | COOLING_REFUSED)) != GSWeaponCommand.BUTTON_ATTACK:
		return false
	if (command.slot > 0 and command.slot != _current) or previous == null \
			or not previous.is_pressed(GSWeaponCommand.BUTTON_ATTACK) or (sprinting and blocks_fire):
		return false
	if _charge_started >= 0 or (_burst_left > 0 and not wide_lanes):
		return false
	var slot := current()
	if slot == null:
		return false
	var mode := slot.fire_mode()
	if mode == GSWeaponDef.Fire.BURST:
		# API 87: a held trigger starts no burst, and one under way fires its next shot when the cadence is up.
		if not wide_lanes or (_burst_left > 0 and tick >= _next_use_tick):
			return false
	elif mode == GSWeaponDef.Fire.CHARGE or _burst_left > 0:
		return false
	# Past the cadence a held one-per-press trigger with no live fire buffer still cools (API 76): _advance_use's
	# default arm then fires only on a buffered press, and refuses with _idle_nothing as inside the cadence. A held
	# AUTO or HOLD trigger cools there only dry (API 77, [method _dry_held]).
	elif tick >= _next_use_tick:
		if mode == GSWeaponDef.Fire.AUTO or mode == GSWeaponDef.Fire.HOLD:
			if not _dry_held(slot, tick):
				return false
		elif _buffer_until >= tick:
			return false
	if GSWeaponBehaviour.idle_gate == 0:
		return not slot.behaviour.tick_needs_context()
	return not slot.behaviour.tick_needs_context_posed()


## [method lane_for]'s answers (API 79): neither lane, the idle lane ([method is_idle_for]), the cooling lane
## ([method cooling_row_for]).
const LANE_NONE := 0
const LANE_IDLE := 1
const LANE_COOL := 2
## Whether [method lane_for] asks GameSpice Sim's [code]GSSimWeaponLanes[/code] (API 79): 0 always the script, 1 the native
## kernel when loaded and [member GSWeaponBehaviour.idle_gate] is 1, 2 both, counting each disagreement in [member lane_misses].
static var native_lanes: int = 1
## Disagreements [member native_lanes] 2 found since start: 0 unless [member lane_row] went stale unseen.
static var lane_misses: int = 0
const _LANES_CLASS := &"GSSimWeaponLanes"
static var _lanes_native: Object = null
static var _lanes_present: int = -1
## API 87: whether the lanes also take three ticks that fire nothing: the one a trigger comes up on, a trigger held through
## a pending switch, and a held BURST trigger between its shots. Set it with [method set_wide_lanes].
static var wide_lanes := false
## Per behaviour script: whether nothing in its chain hears the trigger come up ([method GSWeaponBehaviour.release]).
static var _deaf_by_script: Dictionary = {}  # perf-lint: allow untyped_array Script -> bool cache, read on release ticks only
## Per behaviour script: its [method GSWeaponBehaviour.tick_needs_context_posed] when that is the stock cached answer, or -1
## when a script in its chain overrides either needs method or listens for the release (so the kernel hands that case back to the script).
static var _posed_by_script: Dictionary = {}  # perf-lint: allow untyped_array Script -> int cache, read once per revision bump


## Which lane [param command] takes this tick (API 79): [constant LANE_IDLE] when [method is_idle_for] says so, else
## [constant LANE_COOL] when [param cool_ok] and [method cooling_row_for] say so, else [constant LANE_NONE]. The same answer
## as those two calls, read from [member lane_row] by GameSpice Sim's kernel when it is loaded (see [member native_lanes]).
func lane_for(command: GSWeaponCommand, previous: GSWeaponCommand, tick: int, sprinting: bool, blocks_fire: bool, cool_ok: bool) -> int:
	var mode := native_lanes
	if mode == 0 or GSWeaponBehaviour.idle_gate != 1 or not _lanes_ready():
		return _lane_script(command, previous, tick, sprinting, blocks_fire, cool_ok)
	var rev := int(_revision_box[0])
	if lane_row[LANE_SLOT_REV] != rev:
		lane_refresh()
	var prev_buttons := previous.buttons if previous != null else -1
	var got: int = _lanes_native.lane(lane_row, rev, command.buttons, command.slot, prev_buttons, tick, sprinting, blocks_fire, cool_ok)
	if got < 0:
		return _lane_script(command, previous, tick, sprinting, blocks_fire, cool_ok)
	if mode == 2:
		var want := _lane_script(command, previous, tick, sprinting, blocks_fire, cool_ok)
		if want != got:
			lane_misses += 1
			push_error("gs-weapon native lanes: kernel says %d, script %d (row %s)" % [got, want, lane_row])  # perf-lint: allow string_build verify mode, on a miss only
			return want
	return got


func _lane_script(command: GSWeaponCommand, previous: GSWeaponCommand, tick: int, sprinting: bool, blocks_fire: bool, cool_ok: bool) -> int:
	if is_idle_for(command, previous, tick) or (wide_lanes and _wide_idle(command, previous, tick, cool_ok)):
		return LANE_IDLE
	if cool_ok and cooling_row_for(command, previous, tick, sprinting, blocks_fire):
		return LANE_COOL
	return LANE_NONE


## The two [member wide_lanes] ticks that are idle ones: the trigger comes up on a behaviour that does not listen, or is held
## (or pressed) through a switch not yet due, which [method simulate_tick] answers before it reads the trigger.
func _wide_idle(command: GSWeaponCommand, previous: GSWeaponCommand, tick: int, cool_ok: bool) -> bool:
	if not _ready_for_use or disabled or (command.slot > 0 and command.slot != _current):
		return false
	if command.buttons == GSWeaponCommand.BUTTON_ATTACK:
		return cool_ok and _switch_done_tick >= 0 and tick < lane_row[LANE_WAIT_UNTIL] and _idle_rest(tick)
	if command.buttons != 0 or previous == null or previous.buttons != GSWeaponCommand.BUTTON_ATTACK:
		return false
	var slot := current()
	return slot != null and _deaf_to_release(slot.behaviour) and _idle_rest(tick)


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


## Whether [method _try_use] on [param slot] at [param tick] would only click dry (API 77): it cannot pay, no reload
## finishes this tick, and the dry trigger starts no reload and switches nothing. [method cooling_tick_row] then emits
## [signal dry_used] and returns the same refusal.
func _dry_held(slot: GSWeaponSlot, tick: int) -> bool:
	if _can_pay(slot):
		return false
	var refills := _reloading and (_reload_done_tick < 0 or tick >= _reload_done_tick)
	var def := slot.def
	if def.auto_reload and def.uses_magazine():
		if _reloading:
			return not refills
		return def.ammo_type != &"" and not _ammo.has(def.ammo_type, 1)
	return not auto_switch_on_empty and not refills


## Whether the weapon can pay for one use right now.
func _can_pay(slot: GSWeaponSlot) -> bool:
	var def := slot.def

	if not def.uses_ammo():
		return true

	if def.uses_magazine():
		return slot.magazine >= def.cost_per_use

	return def.infinite_reserve or _ammo.has(def.ammo_type, def.cost_per_use)
