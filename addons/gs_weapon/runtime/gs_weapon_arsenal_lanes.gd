@tool
extends "gs_weapon_arsenal_reload.gd"

## Which lane a tick of [GSWeaponArsenal] takes (idle, cooling or the full tick), in script and through gs-sim's kernel.


## Whether [method simulate_tick] would only tick the weapon in hand: no button, no other slot
## asked for, nothing switching, reloading, charging or bursting, and a behaviour whose tick
## reads no context. A server asks it of every shooter to skip building a context.
func is_idle_for(command: GSWeaponCommand, previous: GSWeaponCommand) -> bool:
	if not _ready_for_use or disabled or command.buttons != 0 or (command.slot > 0 and command.slot != _current):
		return false

	if previous != null and previous.buttons != 0:
		return false

	if _switch_done_tick >= 0 or _reloading or _burst_left > 0 or _charge_started >= 0 or _buffer_until >= 0:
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


## Whether [method simulate_tick] with this command would only tick the weapon in hand with the [member idle_posture]
## context and count a held trigger inside its cadence (API 59): the attack held now and on [param previous] with no other
## arsenal button, no other slot asked for, nothing switching, charging or bursting, [param tick] before the next use (or,
## API 76, a one-per-press trigger past it with no buffered press due; API 77, an AUTO or HOLD one past it that only
## clicks dry), a carrier not stopped from firing by a sprint, and a behaviour whose tick reads no more than the posture. Then
## [method cooling_tick_row] (or [method cooling_batch_add]) does the same tick without a context.
func cooling_row_for(command: GSWeaponCommand, previous: GSWeaponCommand, tick: int, sprinting: bool, blocks_fire: bool) -> bool:
	if not _ready_for_use or disabled or _switch_done_tick >= 0 or not idle_posture.is_valid():
		return false
	if (command.buttons & (GSWeaponCommand.BUTTON_ATTACK | COOLING_REFUSED)) != GSWeaponCommand.BUTTON_ATTACK:
		return false
	if (command.slot > 0 and command.slot != _current) or previous == null \
			or not previous.is_pressed(GSWeaponCommand.BUTTON_ATTACK) or (sprinting and blocks_fire):
		return false
	if _charge_started >= 0 or _burst_left > 0:
		return false
	var slot := current()
	if slot == null:
		return false
	var mode := slot.fire_mode()
	if mode == GSWeaponDef.Fire.CHARGE or mode == GSWeaponDef.Fire.BURST:
		return false
	# Past the cadence a held one-per-press trigger with no live fire buffer still cools (API 76): _advance_use's
	# default arm then fires only on a buffered press, and refuses with _idle_nothing as inside the cadence. A held
	# AUTO or HOLD trigger cools there only dry (API 77, [method _dry_held]).
	if tick >= _next_use_tick:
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
## Per behaviour script: its [method GSWeaponBehaviour.tick_needs_context_posed] when that is the stock cached answer, or -1
## when a script in its chain overrides either needs method (so the kernel hands that case back to the script).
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
	if is_idle_for(command, previous):
		return LANE_IDLE
	if cool_ok and cooling_row_for(command, previous, tick, sprinting, blocks_fire):
		return LANE_COOL
	return LANE_NONE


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


## Writes [member lane_row] into player row [param row] of [param table] (gs-sim's [code]GSSimPlayerState[/code], API 2)
## when it changed since the last call, its slot columns current; whether it did. [param always] for a table that does
## not have the row yet.
func lane_push(table: Object, row: int, always: bool = false) -> bool:
	if lane_row[LANE_SLOT_REV] != _revision_box[0]:
		lane_refresh()
	elif not _lane_dirty and not always:
		return false
	_lane_dirty = false
	return table.call(&"write_lane", row, lane_row)  # perf-lint: allow dynamic_call only when a value changed; gs-sim may be absent


## Hands [param table] the fire modes and buttons its lanes are judged by, once per table.
static func lane_rules(table: Object) -> void:
	table.call(&"set_lane_rules", GSWeaponCommand.BUTTON_ATTACK, COOLING_REFUSED, GSWeaponDef.Fire.CHARGE,  # perf-lint: allow dynamic_call once per table; gs-sim may be absent
			GSWeaponDef.Fire.BURST, GSWeaponDef.Fire.AUTO, GSWeaponDef.Fire.HOLD)


static func _posed_needs(b: GSWeaponBehaviour) -> int:
	var script := b.get_script() as Script
	if script == null:
		return -1
	var known: Variant = _posed_by_script.get(script)
	if known != null:
		return int(known)
	var needs := 1 if b.tick_needs_context_posed() else 0
	var walk := script
	while walk != null:
		var file := walk.resource_path.get_file()
		if file != "gs_weapon_behaviour.gd" and file != "gs_weapon_hitscan.gd":
			for method in walk.get_script_method_list():
				var m: String = method["name"]
				if m == "tick_needs_context" or m == "tick_needs_context_posed":
					needs = -1
		walk = walk.get_base_script()
	_posed_by_script[script] = needs
	return needs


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
