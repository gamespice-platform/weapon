extends "gs_weapon_drops_bodies.gd"

## The times of [GSWeaponDrops]: how old each lying weapon is, how long it has lain still and when it may be taken.
## GameSpice Sim's [code]GSSimDropClock[/code] holds them and walks the drops; the script acts on what it names. Bodies, rest flags and states are always true in [member _entries]; read a time through the methods here.

const _Native := preload("../core/gs_weapon_native.gd")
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
## The native rows; null only without the library, which is reported once, and then the drops fall but never settle or expire.
var _rows: Object = _Native.make(&"GSSimDropClock", &"positions_of", 205)
## Added to the radius [method any_in_reach] asks, so float rounding can only let a far drop through to the exact scan, never stop a near one.
const REACH_PAD := 0.001


## Drops that are moving right now.
func active_count() -> int:
	return _rows.active() if _rows != null else 0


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
	return _rows.delay_of(id) if _rows != null else 0.0


## Refreshes [member _entries]'s times for a reader of all of them (a joiner's snapshot, the cap's pick).
func _sync_times() -> void:
	if _rows != null:
		for id: int in _entries:
			_take_times(id)


## Where each drop in [param ids] lies now (the origin of [method snapshot]'s [code]at[/code]), in order, as one packed
## array. Empty when any id is not lying (repack from [method snapshot]). Safe from a worker thread.
# native-twin: GSSimDropClock.positions_of
func positions_of(ids: PackedInt64Array) -> PackedVector3Array:
	return _rows.positions_of(ids) if _rows != null else PackedVector3Array()


## The drops past their lifetime.
func _expired() -> PackedInt64Array:
	return _rows.expired() if _rows != null else PackedInt64Array()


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
## players, most ticks; API 63).
func any_in_reach(position: Vector3, radius: float) -> bool:
	if _rows == null or _entries.is_empty():
		return false
	return _rows.any_within(position, radius + REACH_PAD, revision())


## The keys of [param players] (key to a player with a [code]controller.state[/code]) that have a drop within
## [param radius] of a point [param lift] over their feet, in the table's order: only they can take one, so a game asks
## [method take_for] for them and for nobody else. Empty while nothing lies about.
# native-twin: GSSimDropClock.players_within
func players_in_reach(players: Variant, lift: float, radius: float) -> Array[Variant]:
	return _rows.players_within(players, lift, radius + REACH_PAD, revision()) if _rows != null else []
