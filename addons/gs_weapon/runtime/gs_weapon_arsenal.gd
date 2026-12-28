@tool
class_name GSWeaponArsenal
extends "gs_weapon_arsenal_lanes.gd"

## What one carrier holds, and the state machine that drives it.
##
## [b]It decides that a use happened. It never decides what the use hit.[/b] That is
## GameSpice Combat's job, and the split is the same one GameSpice Combat draws internally: this
## runs on the owning client [i]and[/i] on the server, and both reach the same
## [GSWeaponOutcome] from the same command. Collapsing the two gives you a client that
## decides who dies.
##
## [b]It is a pure function of the commands it is given.[/b] No device, no wall clock,
## no node lookups, no randomness, so a client can predict, a server re-run and a
## reconciliation replay re-run it to the same answer. See gs-combat's [GSSpread].
##
## [b]Every weapon-specific decision belongs to a [GSWeaponBehaviour].[/b] This file
## knows about slots, cadence, ammunition, reloading and switching, and deliberately
## knows nothing about pellets, arrows, arcs or beams. A game adding a weapon writes a
## behaviour; it does not touch this.


const _Epoch := preload("res://addons/gs_weapon/core/gs_weapon_tuning_epoch.gd")

## Validates the catalogue and makes the arsenal usable. [b]Validates rather than trusts:[/b] a duplicate id
## hands a player the wrong weapon silently, so the check happens once, at boot, where somebody is watching.
func setup() -> GSResult:
	if catalogue == null:
		return GSResult.fail(
			GSError.CODE_INVALID, "An arsenal needs a catalogue before it can be set up."
		)

	var res := catalogue.validate()
	if not res.ok:
		return res.wrap("The weapon catalogue is not valid.")

	_ready_for_use = true
	return GSResult.success(null)


func is_ready() -> bool:
	return _ready_for_use


## Loads round [param ammo] into weapon [param weapon_id]; an empty id goes back to the weapon's own.
func load_ammo(weapon_id: StringName, ammo: StringName) -> void:
	if ammo == &"":
		loaded_ammo.erase(weapon_id)
	else:
		loaded_ammo[weapon_id] = ammo


## The round [param weapon_id] fires: the one loaded, else the profile that lists the gun, else the default one. Null without [member ammo_types].
func round_for(weapon_id: StringName) -> GSWeaponAmmoType:
	if ammo_types == null:
		return null
	var loaded := ammo_of(weapon_id)
	var t := ammo_types.get_type(loaded) if loaded != &"" else null
	return t if t != null else ammo_types.type_for_weapon(weapon_id)


## The round loaded in [param weapon_id], or empty.
func ammo_of(weapon_id: StringName) -> StringName:
	return loaded_ammo.get(weapon_id, &"")


## Gives the carrier a weapon, in the slot its definition names. [param full] fills the magazine and
## tops the reserve pool up to [member GSWeaponDef.reserve]; a pickup off the floor usually wants it false.
func give(id: StringName, full: bool = true) -> GSResult:
	if not _ready_for_use:
		return GSResult.fail(GSError.CODE_STATE, "setup() has not been called.")

	var made := _behaviour_for(id)
	if not made.ok:
		return made

	var def := catalogue.get_def(id)

	if def.slot > max_slots:
		return GSResult.fail(
			GSError.CODE_INVALID,
			"%s wants slot %d but this arsenal has %d." % [
				String(id), def.slot, max_slots
			],
			String(id)
		)

	var slot := GSWeaponSlot.make(def, made.value)
	slot.revision_box = _revision_box
	slot.magazine = def.magazine if full else 0

	var held: GSWeaponSlot = _slots.get(def.slot, null)
	var stow := held != null and held.id() != id and weapons_in(def.slot).size() < slot_capacity() \
		and not _shelf_has(def.slot, id)
	var gone := held if (held != null and not stow) else null
	if carry != null and carry.enabled:
		var after: float = carried_weight() + carry.weight_of(def) - (carry.weight_of(gone.def) if gone != null else 0.0)
		if after > capacity() and carry.weight_of(def) > carry.weight_of(gone.def if gone != null else null):
			return GSResult.fail(
				GSError.CODE_QUOTA,
				"Too heavy: %s weighs %.1f and you carry %.1f of %.1f." % [
					def.display_name if def.display_name != "" else String(id),
					carry.weight_of(def), carried_weight(), capacity()
				],
				String(id)
			)

	if stow:
		_shelf_of(def.slot).append(held)
	elif held != null:
		_shelf_drop(def.slot, id)
	_slots[def.slot] = slot

	if def.ammo_type != &"":
		if _ammo.cap(def.ammo_type) <= 0 and def.reserve_cap() > 0:
			_ammo.set_cap(def.ammo_type, def.reserve_cap())
		if full and def.reserve > 0:
			var added := _ammo.add(def.ammo_type, def.reserve)
			if added > 0:
				ammo_changed.emit(def.ammo_type, _ammo.count(def.ammo_type))

	carried_changed.emit()

	if _current == 0:
		_force_select(def.slot)

	return GSResult.success(slot)


## Puts [param slot] in the hand at once, for a hand-out (spawn loadout). Unlike [method select] it works
## while [member disabled] (a round's freeze), so a spawn is not left holding the first weapon given.
func equip(slot: int) -> bool:
	if slot == _current or not _slots.has(slot):
		return false
	_force_select(slot)
	return true


## Begins a switch to [param slot]. Returns false if it cannot start.
##
## A switch is a holster followed by a deploy, and the weapon in hand stays usable
## until the holster finishes, which is what makes quick-switching a real technique
## rather than an instant teleport between weapons.
##
## [b]Asking again for the slot already being switched to is not a new switch.[/b] A command
## carries its slot every tick, and a switch restarted on each would push the holster
## deadline back for ever.
func select(slot: int, tick: int) -> bool:
	if disabled or slot == _current or not _slots.has(slot):
		return false

	if is_switching() and _switch_to == slot:
		return false

	var from := current()

	_switch_to = slot
	_holstering = true
	_switch_done_tick = tick + (ticks_for(from.def, from.def.holster_ticks) if from != null else 0)

	# A reload that survived a switch would finish into a magazine nobody is holding.
	_cancel_transient()

	return true


func select_next(tick: int) -> bool:
	var all := slots()
	if all.size() < 2:
		return false
	var at := all.find(_current)
	return select(all[(at + 1) % all.size()], tick)


func select_previous(tick: int) -> bool:
	var all := slots()
	if all.size() < 2:
		return false
	var at := all.find(_current)
	return select(all[(at - 1 + all.size()) % all.size()], tick)


func select_last(tick: int) -> bool:
	return select(_previous, tick) if _slots.has(_previous) else false


## Microseconds per part of [method simulate_tick] and [method idle_tick], summed while [member phase_timers] is on (a
## profiler's sub-spans); [member phase_calls] counts full ticks, idle ticks and idle ticks the rest skip ended.
## They only read clocks: a tick joined to a native batch or lent to a table still is, and its host times that call.
const PHASES: Array[StringName] = [&"pre", &"behaviour", &"use", &"idle_rest", &"idle_tick"]
## A copy: [method clear_phases] zeroes the sums.
static var phase_us: PackedInt64Array:
	get:
		return _turn.call(&"phase_us") if _turn != null else PackedInt64Array([0, 0, 0, 0, 0])  # perf-lint: allow dynamic_call a profiler's read
static var phase_calls: PackedInt64Array:
	get:
		return _turn.call(&"phase_calls") if _turn != null else PackedInt64Array([0, 0, 0])  # perf-lint: allow dynamic_call a profiler's read
static var phase_timers := false:
	set(value):
		phase_timers = value
		if _turn != null:
			_turn.call(&"set_phase_timers", value)  # perf-lint: allow dynamic_call a profiler's switch

## gs-sim's side of every tick, shared by all arsenals.
static var _turn: RefCounted = GSNativeHooks.make(&"GSSimArsenalTurn", "weapons do not fire, reload or switch")

## The class a native tick makes its outcomes with.
var _outcome_class: Script = GSWeaponOutcome
var _idle_out: GSWeaponOutcome


## Zeroes [member phase_us] and [member phase_calls].
static func clear_phases() -> void:
	if _turn != null:
		_turn.call(&"clear_phases")  # perf-lint: allow dynamic_call a profiler's reset


## Runs one tick of one command. The only entry point a game needs.
##
## [param ctx] carries the carrier's origin, aim and posture for this tick; the arsenal
## fills in the tick, the index, the charge and the replay flag before handing it to a
## behaviour. Returns the outcome of a use, or a refusal with
## [member GSWeaponOutcome.used] false, which is the ordinary case on most ticks.
# native-twin: GSSimArsenalTurn.tick
func simulate_tick(
	command: GSWeaponCommand,
	ctx: GSWeaponContext,
	previous: GSWeaponCommand = null
) -> GSWeaponOutcome:
	if _turn == null:
		return GSWeaponOutcome.nothing("gs-sim is missing.")
	return _turn.call(&"tick", self, command, ctx, previous, GSWeaponBehaviour.idle_gate != 0)  # perf-lint: allow dynamic_call one native call runs the whole step


## Ends a reload due on [param tick], as [method simulate_tick] does first.
# native-twin: GSSimArsenalTurn.advance_reload
func _advance_reload(tick: int) -> void:
	if _turn != null:
		_turn.call(&"advance_reload", self, tick)  # perf-lint: allow dynamic_call one native call runs the whole step


## Whether [method simulate_tick] with this command and context reads nothing of the context's aim: the attack is
## held on a weapon inside its cadence, with no switch, charge, burst or release that a behaviour would be handed it for.
## A rig asks it before working out where the barrel points, which costs physics rays on a tick no shot can leave.
func is_cooling_for(command: GSWeaponCommand, ctx: GSWeaponContext) -> bool:
	if not _ready_for_use or disabled or _switch_done_tick >= 0 or ctx.tick >= _next_use_tick:
		return false

	var wanted := GSWeaponCommand.BUTTON_ATTACK | GSWeaponCommand.BUTTON_FIRE_MODE
	if (command.buttons & wanted) != GSWeaponCommand.BUTTON_ATTACK or (ctx.sprinting and ctx.sprint_blocks_fire):
		return false

	var slot := current()
	if slot == null or slot.behaviour.tick_needs_context():
		return false

	var mode := slot.fire_mode()
	return mode != GSWeaponDef.Fire.CHARGE and mode != GSWeaponDef.Fire.BURST


## The spread cone half-angle the weapon in hand would fire with now, for a crosshair; 0 with none.
func spread_now() -> float:
	var slot := current()
	return slot.behaviour.spread_now() if slot != null else 0.0


## The crosshair gap scale of the weapon in hand (see [member GSWeaponBallistics.crosshair_scale]); 1 with none.
func crosshair_scale() -> float:
	var slot := current()
	if slot == null or slot.def == null:
		return 1.0
	if slot.def.crosshair_scale > 0.0:
		return slot.def.crosshair_scale
	if not (slot.def.tuning is GSWeaponBallistics):
		return 1.0
	return (slot.def.tuning as GSWeaponBallistics).crosshair_scale_for(slot.def.tags)


## The tick [method is_idle_for] promised: what [method simulate_tick] does for it, with no context
## (or the [member idle_posture] one).
# native-twin: GSSimArsenalTurn.idle_tick
func idle_tick() -> GSWeaponOutcome:
	return _turn.call(&"idle_tick", self) if _turn != null else null  # perf-lint: allow dynamic_call one native call runs the whole step


## [method idle_tick] with the [member idle_posture] context already a row ([method GSWeaponBehaviour.idle_row]) and
## [member idle_still]'s answer already in [param still]: both must be what those callables would say this tick. A
## behaviour with a native idle tick takes it in one call; any other runs [method idle_tick]. Same result either way.
# native-twin: GSSimArsenalTurn.idle_tick_row
func idle_tick_row(row: PackedFloat64Array, still: bool) -> GSWeaponOutcome:
	return _turn.call(&"idle_tick_row", self, row, still) if _turn != null else null  # perf-lint: allow dynamic_call one native call runs the whole step


## [method idle_tick_row] joined to a native batch (API 57): appends this arsenal's entry
## [code][twin, state, behaviour, k, rest_ok][/code] to [param entries] for gs-sim's [code]GSSimWeaponIdleBatch.run[/code]
## (posture row [param k] of the rows it is handed, the still flag at the row's [code][9][/code]) and returns the idle
## outcome, or null (nothing appended) when the behaviour has no twin that provably holds or no
## [member idle_posture] is set: then call [method idle_tick_row]. An entry the batch declines must run [method idle_tick].
# native-twin: GSSimArsenalTurn.idle_batch_add
func idle_batch_add(entries: Array, k: int) -> GSWeaponOutcome:
	return _turn.call(&"idle_batch_add", self, entries, k) if _turn != null else null  # perf-lint: allow dynamic_call one native call runs the whole step


## Lends the held weapon's spread state to player row [param row] of [param table] (gs-sim's
## [code]GSSimPlayerState[/code], API 3), so its idle ticks run there with nothing joined per tick; whether it took it.
## False exactly where [method idle_batch_add] answers null, or when the table refuses. The host then runs
## [code]run_spreads[/code] for each idle tick while [method idle_lent] holds; any other use takes the state back itself.
func idle_lend(table: Object, row: int) -> bool:
	return _lend_spread(table, row, false)


## [method idle_lend] for a weapon inside its cadence with the trigger held: its spread state is lent the same way (no
## rest: every tick runs), and [method cooling_lent_tick] does the rest of each tick while [method cooling_lent] holds.
func cooling_lend(table: Object, row: int) -> bool:
	return _lend_spread(table, row, true)


# native-twin: GSSimArsenalTurn.lend_spread
func _lend_spread(table: Object, row: int, cooling: bool) -> bool:
	return _turn != null and _turn.call(&"lend_spread", self, table, row, cooling, _Epoch.value)  # perf-lint: allow dynamic_call one native call runs the whole step


## Whether the state [method idle_lend] lent is still out and still what an idle tick would use: no weapon number, slot
## or gate moved since.
func idle_lent() -> bool:
	return not _lent_cooling and _loan_holds()


## [method idle_lent] for a [method cooling_lend] loan.
func cooling_lent() -> bool:
	return _lent_cooling and _loan_holds()


func _loan_holds() -> bool:
	return _lent != null and _lent._loan != null and _lent_epoch == _Epoch.value and _lent_revision == _revision_box[0] \
			and GSWeaponBehaviour.idle_gate != 0


## The tick [method cooling_row_for] promised, with the [member idle_posture] context as a row (what it would say this
## [param tick]): a finished reload, the behaviour's tick (one gs-sim call on a native hitscan), the held count and the
## fire buffer's expiry, as [method simulate_tick] does them. Returns the empty outcome a use inside the cadence does.
# native-twin: GSSimArsenalTurn.cooling_tick_row
func cooling_tick_row(tick: int, row: PackedFloat64Array) -> GSWeaponOutcome:
	return _turn.call(&"cooling_tick_row", self, tick, row, GSWeaponBehaviour.idle_gate != 0) if _turn != null else null  # perf-lint: allow dynamic_call one native call runs the whole step


## [method cooling_tick_row] joined to a native batch, as [method idle_batch_add] is for an idle tick: appends
## [code][twin, state, behaviour, k, false][/code] and does the rest of the tick, or returns null (nothing done) when the
## behaviour has no provable twin or a reload finishes this tick: then call [method cooling_tick_row].
## An entry the batch declines must run [method cooling_batch_declined].
# native-twin: GSSimArsenalTurn.cooling_batch_add
func cooling_batch_add(entries: Array, k: int, tick: int) -> GSWeaponOutcome:
	return _turn.call(&"cooling_batch_add", self, entries, k, tick) if _turn != null else null  # perf-lint: allow dynamic_call one native call runs the whole step


## [method cooling_tick_row] while [method cooling_lent] holds: the arsenal's part of the tick, the spread state's being
## the table's. Null (nothing done) when a reload finishes this tick: then call [method cooling_tick_row]. A tick the
## table declines must run [method cooling_batch_declined].
# native-twin: GSSimArsenalTurn.cooling_lent_tick
func cooling_lent_tick(tick: int) -> GSWeaponOutcome:
	return _turn.call(&"cooling_lent_tick", self, tick) if _turn != null else null  # perf-lint: allow dynamic_call one native call runs the whole step


## API 86. The first tick [method cooling_lent_tick] has something to do on the loan now out (a reload due, a fire buffer
## to drop, a dry click past the cadence): until then, and while [method lane_push] finds nothing changed, a host skips
## the call and gs-sim's count is the whole tick. [param tick] itself when the script still counts.
# native-twin: GSSimArsenalTurn.cooling_clock
func cooling_clock(tick: int) -> int:
	return _turn.call(&"cooling_clock", self, tick) if _turn != null else tick  # perf-lint: allow dynamic_call one native call runs the whole step


## API 86. [method cooling_batch_declined] for a loan's tick [param tick] that the table declined: takes the loan back and
## runs the tick, whichever side was counting.
# native-twin: GSSimArsenalTurn.cooling_declined
func cooling_lent_declined(tick: int) -> void:
	if _turn != null:
		_turn.call(&"cooling_declined", self, tick, GSWeaponBehaviour.idle_gate != 0)  # perf-lint: allow dynamic_call one native call runs the whole step


## The script step for an entry [method cooling_batch_add] joined and the batch declined (a decline changed nothing):
## the behaviour's tick with the posture context and the held count it would have read.
# native-twin: GSSimArsenalTurn.cooling_declined
func cooling_batch_declined() -> void:
	if _turn != null:
		_turn.call(&"cooling_declined", self, -1, GSWeaponBehaviour.idle_gate != 0)  # perf-lint: allow dynamic_call one native call runs the whole step


var _cooling_tick := -1


## Everything that has to travel and everything a rollback has to restore, behaviours' own state included.
func snapshot() -> Dictionary:
	return _Io.snapshot(self)


## Restores a snapshot, rebuilding any weapon this carrier is not currently holding.
func restore(d: Dictionary) -> GSResult:
	_bump_revision()
	return _Io.restore(self, d)


func describe() -> Dictionary:
	return _Io.describe(self)


func describe_lines() -> PackedStringArray:
	return _Io.describe_lines(self)
