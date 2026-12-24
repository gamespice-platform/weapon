extends "gs_weapon_drops_bodies.gd"

## The times of [GSWeaponDrops]: how old each lying weapon is, how long it has lain still and when it may be taken.
## GameSpice Sim's [code]GSSimDropClock[/code] holds them while [member GSWeaponDropRules.native_tick] is on, else [member _entries]
## does. Bodies, rest flags and states are always true in [member _entries]; read a time through the methods here.

const _ROWS_CLASS := &"GSSimDropClock"
const _ROWS_API := 1
## What [code]GSSimDropClock.tick[/code] asks the script to do with a drop.
const _ACT_RESCUE := 1
const _ACT_SETTLE := 2
const _ACT_GROUND := 3
const _ACT_LAND := 4
const _ACT_LOST := 5
## What [code]GSSimDropClock.ground[/code] says about a drop (0: it lies well).
const _PUT_FLOORLESS := 1
const _PUT_MOVE := 2

## Seconds this layer has been ticked; stamps `touched`.
var _clock: float = 0.0
## The native rows while they own the times, else null.
var _rows: Object = null
var _rows_asked: bool = false
## Whether [member _rows] also runs the motion tests of [method GSWeaponDrops.check_support] and the grounding sweep.
var _rows_sweep: bool = false
## Whether [member _rows] ranks the drops in reach for [method GSWeaponDrops._nearest] (gs-sim API 51).
var _rows_rank: bool = false
static var _rows_present: int = -1

# The reach prefilter ([method any_in_reach]): every drop's position, rebuilt when [method revision] moves, and the
# GameSpice Sim twin that answers from the same column ([member GSWeaponDropRules.native_reach]).
const _REACH_CLASS := &"GSSimWeaponReach"
## Added to the radius the prefilter asks, so float rounding can only let a far drop through to the exact scan, never stop a near one.
const REACH_PAD := 0.001
# -1 unknown, 0 absent, 1 present: whether GameSpice Sim registered the class, asked once a process.
static var _reach_present: int = -1
var _reach_native: Object = null
var _reach_points: PackedVector3Array = PackedVector3Array()
var _reach_rev: int = -1
var _reach_sent: int = -1


## Drops that are moving right now.
func active_count() -> int:
	if _rows != null:
		return _rows.active()
	var n := 0
	for id: int in _entries:
		if not bool(_entries[id]["rest"]):
			n += 1
	return n


## Hands every drop's times to the native rows, or takes them back; [method GSWeaponDrops.tick] calls it when the rule changes.
# hot-script: runs only when the rule changes, to hand the times over
func _switch_rows(on: bool) -> void:
	_rows_asked = on
	if on and _rows == null and _rows_ready():
		var rows: Object = ClassDB.instantiate(_ROWS_CLASS)
		for id: int in _entries:
			_add_row(rows, id)
		_rows = rows
		_rows_sweep = rows.has_method(&"unsupported")  # perf-lint: allow dynamic_call only when the switch turns
		_rows_rank = rows.has_method(&"nearest")  # perf-lint: allow dynamic_call only when the switch turns
		if _rows_sweep:
			for id: int in _entries:
				if _entries[id].has("floorless"):
					_rows.floorless(id)
	elif not on and _rows != null:
		for id: int in _entries:
			_take_times(id)
		_rows = null
		_rows_sweep = false
		_rows_rank = false


static func _rows_ready() -> bool:
	if _rows_present < 0:
		var api := ClassDB.class_get_integer_constant(_ROWS_CLASS, &"API") if ClassDB.class_exists(_ROWS_CLASS) else 0
		_rows_present = 1 if api >= _ROWS_API else 0
		if api > 0 and api < _ROWS_API:
			GSLog.warn("weapon.drop", "gs-sim is too old for the native drop clock; the script walk runs", {"has": api, "needs": _ROWS_API})  # perf-lint: allow alloc once a process
	return _rows_present == 1


func _add_row(rows: Object, id: int) -> void:
	var e: Dictionary = _entries[id]  # perf-lint: allow untyped_array the drop's row is a plain Dictionary
	var body: RigidBody3D = e["body"]
	rows.add(id, body, e["size"], _half_extents(body), e["origin"], e["last"], PackedFloat64Array([  # perf-lint: allow alloc one short array when a drop is made
		e["age"], e["life"], e["delay"], e["still"], e.get("moving", 0.0), e["touched"], 1.0 if bool(e["rest"]) else 0.0, e.get("ground_in", -1)]))


func _take_times(id: int) -> void:
	var times: PackedFloat64Array = _rows.times_of(id)
	if times.is_empty():
		return
	var e: Dictionary = _entries[id]  # perf-lint: allow untyped_array the drop's row is a plain Dictionary
	e["age"] = times[0]
	e["delay"] = times[2]
	e["still"] = times[3]
	e["moving"] = times[4]
	e["touched"] = times[5]
	if times[7] >= 0.0:
		e["ground_in"] = int(times[7])
	e["last"] = _rows.last_of(id)


## [method GSWeaponDrops._nearest] over the drops the native rows found in reach, best first: the first one the taker's
## team and slots allow. Whether an arsenal knows a weapon is the script's to say, so only those few drops are asked about.
# hot-script: only the drops in reach get here, GSSimDropClock.nearest walks the rest
func _first_allowed(arsenal: Object, found: PackedInt64Array, taker_team: int, empty_only: bool) -> int:
	for id: int in found:
		var e: Dictionary = _entries[id]  # perf-lint: allow untyped_array the drop's row is a plain Dictionary
		if rules.team_only and taker_team != 0 and int(e["team"]) != 0 and int(e["team"]) != taker_team:
			continue
		if arsenal != null:
			var weapon := StringName(e["state"]["id"])  # perf-lint: allow alloc only the few drops in reach, on a press
			var def: Object = arsenal.get(&"catalogue").call(&"get_def", weapon)  # perf-lint: allow dynamic_call an arsenal is duck typed
			if def == null or (empty_only and arsenal.call(&"has_slot", def.get(&"slot"))):  # perf-lint: allow dynamic_call an arsenal is duck typed
				continue
		return id
	return 0


func _delay_of(id: int) -> float:
	return _rows.delay_of(id) if _rows != null else float(_entries[id]["delay"])


## Refreshes [member _entries]'s times for a reader of all of them (a joiner's snapshot, the cap's pick).
func _sync_times() -> void:
	if _rows != null:
		for id: int in _entries:
			_take_times(id)


## The drops past their lifetime.
func _expired() -> PackedInt64Array:
	if _rows != null:
		return _rows.expired()
	var out := PackedInt64Array()
	for id: int in _entries:
		var e: Dictionary = _entries[id]  # perf-lint: allow untyped_array the drop's row is a plain Dictionary
		if float(e["life"]) > 0.0 and float(e["age"]) >= float(e["life"]):
			out.append(id)
	return out


func _touch(id: int) -> void:
	_entries[id]["touched"] = _clock
	if _rows != null: _rows.touched(id, _clock)


## A number that only grows, and changes whenever a drop is added, removed, moved or has its ammunition changed:
## equal reads saw the same [method snapshot] ids, poses, states, rest flags and teams ([code]life[/code] aside).
## While any drop moves it changes every physics frame and [method tick], so a reader can cache what it builds on it.
func revision() -> int:
	var frame := Engine.get_physics_frames()
	if frame != _revision_frame:
		_revision_frame = frame
		if active_count() > 0:
			_revision += 1
	return _revision


## Whether any drop lies within [param radius] of [param position], ignoring the pickup delay, teams and slots: false
## means [method take_for] and [method prompt_for] would find nothing there, so they stop before the full scan (most
## players, most ticks). Asks GameSpice Sim when [member GSWeaponDropRules.native_reach] is on and it is loaded (API 63).
func any_in_reach(position: Vector3, radius: float) -> bool:
	var n := _entries.size()
	if n == 0:
		return false
	var rev := revision()
	if _rows != null and rules.native_reach:
		return _rows.any_within(position, radius + REACH_PAD, rev)
	if rev != _reach_rev or _reach_points.size() != n:
		_reach_rev = rev
		_reach_sent = -1
		_reach_points.resize(n)
		var i := 0
		for id: int in _entries:
			_reach_points[i] = (_entries[id]["body"] as Node3D).global_position
			i += 1
	var reach := radius + REACH_PAD
	if rules.native_reach and _reach_twin() != null:
		if _reach_sent != _reach_rev:
			_reach_sent = _reach_rev
			_reach_native.call(&"set_points", _reach_points)  # perf-lint: allow dynamic_call optional gs-sim class, no static type without the library
		return bool(_reach_native.call(&"any_within", position, reach))  # perf-lint: allow dynamic_call optional gs-sim class, no static type without the library
	var reach2 := reach * reach
	for p: Vector3 in _reach_points:
		if p.distance_squared_to(position) <= reach2:
			return true
	return false


func _reach_twin() -> Object:
	if _reach_native != null:
		return _reach_native
	if _reach_present < 0:
		_reach_present = 1 if ClassDB.class_exists(_REACH_CLASS) else 0
	if _reach_present == 1:
		_reach_native = ClassDB.instantiate(_REACH_CLASS)
	return _reach_native
