class_name GSWeaponBullets
extends Node

## Every simulated bullet in one node (no node per bullet), stepped once per game tick. Server authority: [signal hit]
## applies damage; clients only draw [signal tracer]. Lag compensation as GameSpice Combat: each sub-step is cast against
## the world as of `now - lag` via [member rewind_fn], then [member restore_fn] undoes it.

## Bullet [param id] hit [param info] (the cast result) after [param distance] metres.
## [param damage_mult] is the falloff multiplier at that distance.
signal hit(id: int, owner_id: int, info: Dictionary, distance: float, damage_mult: float, tuning: GSWeaponBallistics)
## A tracer bullet moved from [param from] to [param to] this tick.
signal tracer(id: int, from: Vector3, to: Vector3)
## Emitted just before the world is rewound for [param owner_id]'s bullet, so a game can leave the shooter where they are.
signal rewinding(owner_id: int)
## A bullet ended without hitting anything.
signal expired(id: int)

## GameSpice Sim's flight, optional: it flies the bullets that meet nothing ([method use_world]).
const NATIVE_CLASS := &"GSSimBulletFlight"
## A subclass that overrides one of these flies every bullet in script.
const FLIGHT_HOOKS: PackedStringArray = ["_fly_tick", "_remove"]
## The library's flight that knows wind and rewound bounds; an older one leaves windy and lagged bullets to script.
const NATIVE_AIR_API := 2

## Off: every bullet flies in script, for a side by side check.
static var native_flight := true

## `func(from: Vector3, to: Vector3, owner_id: int) -> Dictionary`, empty for clear.
var cast_fn: Callable = Callable()
## `func(tick: float)` and `func()`, as GameSpice Combat's.
var rewind_fn: Callable = Callable()
var restore_fn: Callable = Callable()
## `func(oldest_tick: float) -> Array`, optional: `[centres: PackedVector3Array, radii: PackedFloat64Array]` around all
## [member rewind_fn] may place, in any stance, from [param oldest_tick] to now; empty = cannot say. GameSpice Sim then
## flies lagged bullets clear of those with no rewind (no [signal rewinding]); near ones fly here, so hits are the same.
var rewound_bounds_fn: Callable = Callable()
## The air's velocity in m/s, scaled by the rules' `wind`: drag works against it, so it pushes bullets along.
var wind := Vector3.ZERO
var rules: GSWeaponBallisticsRules = null
var tick_rate: int = 64

var _next_id: int = 1
var _ids: PackedInt32Array = []
var _owners: PackedInt64Array = []
var _lags: PackedFloat32Array = []
var _pos: PackedVector3Array = []
var _vel: PackedVector3Array = []
var _dist: PackedFloat32Array = []
var _tuning: Array = []
## Each bullet's row in [member _tunings], the tunings in flight; the list empties when the air does.
var _kinds: PackedInt32Array = []
var _tunings: Array[GSWeaponBallistics] = []
var _tracer: PackedByteArray = []
var _shots: Dictionary = {}
var _scaled: Dictionary = {}
var _world: GSWeaponBulletWorld = null
## The cast [member _world] answers for: native flies only while [member cast_fn] is still this one.
var _world_cast: Callable = Callable()
var _native: RefCounted = null
var _native_sought := false
var _native_api: int = 0
## [member wind] as the rules scale it, for this tick.
var _air := Vector3.ZERO
## The most lag any bullet in the air was fired with, and the rewound bounds of this tick (empty: script flies them).
var _most_lag: float = 0.0
var _rewound: Array = []  # perf-lint: allow untyped_array one pair a tick for every bullet, not per bullet
## How many bullet ticks GameSpice Sim flew, for a suite to prove the library ran.
var native_flown: int = 0
var _rows := PackedFloat64Array()


## Casts with [param cast], which must ask the trace and hitbox sets of [param world]. That lets GameSpice Sim fly the
## bullets that meet nothing, same positions to the bit; a [member cast_fn] set later takes all of them back to script.
func use_world(world: GSWeaponBulletWorld, cast: Callable) -> void:
	_world = world
	_world_cast = cast
	cast_fn = cast


func count() -> int:
	return _ids.size()


## The velocity bullet [param id] flies with now, or ZERO when it is not in flight.
func velocity_of(id: int) -> Vector3:
	var i := _ids.find(id)
	return _vel[i] if i >= 0 else Vector3.ZERO


## The scaled tuning bullet [param id] flies with, or null when it is not in flight.
# hot-script: one lookup when a tracer is made, not per bullet tick
func tuning_of(id: int) -> GSWeaponBallistics:
	var i := _ids.find(id)
	return _tunings[_kinds[i]] if i >= 0 else null


## Drops bullet [param id] without a hit or expiry (a mirror told it ended). True when it was in flight.
func despawn(id: int) -> bool:
	var i := _ids.find(id)
	if i < 0:
		return false
	_remove(i)
	return true


## Starts a bullet; returns its id, or 0 when rules are off, the weapon is hitscan, or the cap is hit.
# hot-script: once per shot fired, not per tick
func spawn(owner_id: int, origin: Vector3, dir: Vector3, b: GSWeaponBallistics, lag_ticks: float = 0.0) -> int:
	if not GSWeaponBallisticsRules.simulates(rules, b) or _ids.size() >= int(rules.max_bullets):
		return 0
	var key := b.get_instance_id()
	if not _scaled.has(key):
		_scaled[key] = rules.scaled(b)
		if not rules.changed.is_connected(_drop_cache):
			rules.changed.connect(_drop_cache)
	var eff: GSWeaponBallistics = _scaled[key]
	var id := _next_id
	_next_id += 1
	_ids.append(id)
	_owners.append(owner_id)
	_lags.append(lag_ticks)
	_pos.append(origin)
	_vel.append(dir.normalized() * eff.muzzle_velocity)
	_dist.append(0.0)
	_tuning.append(eff)
	if _kinds.is_empty():
		_tunings.clear()
		_most_lag = 0.0
	var kind := _tunings.find(eff)
	if kind < 0:
		kind = _tunings.size()
		_tunings.append(eff)
	_kinds.append(kind)
	_most_lag = maxf(_most_lag, _lags[-1])
	var n := int(_shots.get(owner_id, 0)) + 1
	_shots[owner_id] = n
	_tracer.append(1 if eff.tracer_interval > 0 and n % eff.tracer_interval == 0 else 0)
	return id


## Advances every bullet by one game tick at [param now_tick]. Call from the physics tick on the server.
# native-twin: GSSimBulletFlight.fly
func step(now_tick: float) -> void:
	var subs := maxi(1, roundi(1.0 / (float(tick_rate) * GSWeaponTrajectory.STEP)))
	var i := _ids.size() - 1
	if i < 0:
		return
	var rewinds := rewind_fn.is_valid() and restore_fn.is_valid()
	_air = wind * rules.wind if rules != null else wind
	var native := _flight()
	if _air != Vector3.ZERO and _native_api < NATIVE_AIR_API:
		native = null
	_rewound = _sweep(now_tick) if native != null and rewinds and _most_lag > 0.0 else []
	var swept := _rewound.size() == 2
	var aimed := false
	while i >= 0:
		var lagged := rewinds and _lags[i] > 0.0
		if native != null and (swept or not lagged):
			if not aimed:
				aimed = _aim(native, subs, rewinds)
			if aimed:
				i -= _fly_clear(native, i)
				if i < 0:
					return
				lagged = rewinds and _lags[i] > 0.0
			else:
				native = null
		var ended := _fly_tick(i, now_tick, subs)
		if ended:
			_remove(i)
		# A hit's handlers and a rewind may have moved the world the native was aimed at.
		aimed = aimed and not ended and (swept or not lagged)
		i -= 1


## GameSpice Sim's flight, or null when the script must fly every bullet.
# hot-script: looks for the library once, then returns the kept answer
func _flight() -> RefCounted:
	if not native_flight or _world == null or cast_fn != _world_cast:
		return null
	if not _native_sought:
		_native_sought = true
		if ClassDB.class_exists(NATIVE_CLASS) and not GSNativeHooks.overridden(self, GSWeaponBullets, FLIGHT_HOOKS, "bullet flight"):
			_native = ClassDB.instantiate(NATIVE_CLASS) as RefCounted
			_native_api = ClassDB.class_get_integer_constant(NATIVE_CLASS, &"API")
	return _native


## [member rewound_bounds_fn]'s answer for the oldest world a bullet in the air can ask for, or empty.
# hot-script: one question to the game a tick, for every bullet together
func _sweep(now_tick: float) -> Array:  # perf-lint: allow untyped_array one pair a tick, not per bullet
	if _native_api < NATIVE_AIR_API or not rewound_bounds_fn.is_valid():
		return []  # perf-lint: allow alloc only where nothing gives bounds
	return rewound_bounds_fn.call(now_tick - _most_lag)  # perf-lint: allow dynamic_call one call a tick for every bullet, not per bullet


## Hands [param native] this tick's steps, the tunings as they read now, and the world.
# hot-script: one hand-over to GSSimBulletFlight a tick, for every bullet together
func _aim(native: RefCounted, subs: int, rewinds: bool) -> bool:
	_rows.resize(_tunings.size() * 3)
	for k in _tunings.size():
		var b := _tunings[k]
		_rows[k * 3] = b.bullet_gravity
		_rows[k * 3 + 1] = b.drag
		_rows[k * 3 + 2] = b.max_range
	native.call(&"begin", subs, GSWeaponTrajectory.STEP, rewinds, _rows)  # perf-lint: allow dynamic_call one call for every bullet, not per bullet
	if _air != Vector3.ZERO:
		native.call(&"wind", _air)  # perf-lint: allow dynamic_call one call for every bullet, not per bullet
	if not _world.aim(native):
		return false
	if _rewound.size() == 2:
		native.call(&"rewound", _rewound[0], _rewound[1])  # perf-lint: allow dynamic_call one call for every bullet, not per bullet
	return true


## Flies bullet [param last] and those below it in one call, up to the first the script must fly. Returns how many flew.
func _fly_clear(native: RefCounted, last: int) -> int:
	var flown: Array = native.call(&"fly", last, _pos, _vel, _dist, _lags, _kinds)  # perf-lint: allow all one call for a run of bullets, returning columns of mixed types
	if flown.is_empty():
		return 0
	var n: int = flown[0]
	native_flown += n
	var before := _pos
	_pos = flown[1]
	_vel = flown[2]
	_dist = flown[3]
	for i in range(last, last - n, -1):
		if _tracer[i] == 1:
			tracer.emit(_ids[i], before[i], _pos[i])  # perf-lint: allow emit_in_loop the signal is per tracer, as in _fly_tick
	return n


func _fly_tick(i: int, now_tick: float, subs: int) -> bool:
	var b: GSWeaponBallistics = _tuning[i]
	var start := _pos[i]
	var rewound := false
	if _lags[i] > 0.0 and rewind_fn.is_valid() and restore_fn.is_valid():
		rewinding.emit(_owners[i])
		rewind_fn.call(now_tick - _lags[i])
		rewound = true
	var done := false
	for _s in subs:
		var st := GSWeaponTrajectory.step(_pos[i], _vel[i], b, GSWeaponTrajectory.STEP, _air)
		var next: Vector3 = st[0]
		var h: Dictionary = cast_fn.call(_pos[i], next, _owners[i]) if cast_fn.is_valid() else {}
		if not h.is_empty():
			var at: Vector3 = h.get("position", next)
			_dist[i] += _pos[i].distance_to(at)
			_pos[i] = at
			hit.emit(_ids[i], _owners[i], h, _dist[i], GSWeaponTrajectory.falloff(b, _dist[i]), b)
			done = true
			break
		_dist[i] += _pos[i].distance_to(next)
		_pos[i] = next
		_vel[i] = st[1]
		if _dist[i] >= b.max_range or _vel[i].length() < 5.0:
			expired.emit(_ids[i])
			done = true
			break
	if rewound:
		restore_fn.call()
	if _tracer[i] == 1:
		tracer.emit(_ids[i], start, _pos[i])
	return done


func _drop_cache() -> void:
	_scaled.clear()


func _remove(i: int) -> void:
	_ids.remove_at(i)
	_owners.remove_at(i)
	_lags.remove_at(i)
	_pos.remove_at(i)
	_vel.remove_at(i)
	_dist.remove_at(i)
	_tuning.remove_at(i)
	_kinds.remove_at(i)
	_tracer.remove_at(i)


func describe() -> Dictionary:
	return {"bullets": _ids.size(), "enabled": rules != null and rules.enabled}
