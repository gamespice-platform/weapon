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

const Native := preload("../core/gs_weapon_native.gd")
## GameSpice Sim's bullets: it keeps every row and flies them. Without it weapons stay hitscan
## ([method GSWeaponBallisticsRules.simulates]).
const NATIVE_CLASS := &"GSSimBullets"
## A subclass that overrides one of these is asked for every bullet, every tick.
const FLIGHT_HOOKS: PackedStringArray = ["_fly_tick", "_remove"]

## `func(from: Vector3, to: Vector3, owner_id: int) -> Dictionary`, empty for clear.
var cast_fn: Callable = Callable()
## `func(tick: float)` and `func()`, as GameSpice Combat's.
var rewind_fn: Callable = Callable()
var restore_fn: Callable = Callable()
## `func(oldest_tick: float) -> Array`, optional: `[centres: PackedVector3Array, radii: PackedFloat64Array]` around all
## [member rewind_fn] may place, in any stance, from [param oldest_tick] to now; empty = cannot say. Lagged bullets clear
## of those then fly with no rewind (no [signal rewinding]); near ones still rewind, so hits are the same.
var rewound_bounds_fn: Callable = Callable()
## The air's velocity in m/s, scaled by the rules' `wind`: drag works against it, so it pushes bullets along.
var wind := Vector3.ZERO
var rules: GSWeaponBallisticsRules = null
var tick_rate: int = 64

## Read-only columns of the bullets in flight, for tools and tests.
var _ids: PackedInt32Array:
	get:
		return _native.ids() if _native != null else PackedInt32Array()
var _pos: PackedVector3Array:
	get:
		return _native.positions() if _native != null else PackedVector3Array()
var _vel: PackedVector3Array:
	get:
		return _native.velocities() if _native != null else PackedVector3Array()
var _dist: PackedFloat32Array:
	get:
		return _native.distances() if _native != null else PackedFloat32Array()
## How many bullet ticks flew clear, with no cast by the game.
var native_flown: int:
	get:
		return _native.flown_clear() if _native != null else 0

var _shots: Dictionary = {}
var _scaled: Dictionary = {}
var _world: GSWeaponBulletWorld = null
## The cast [member _world] answers for: bullets fly clear only while [member cast_fn] is still this one.
var _world_cast: Callable = Callable()
var _native: RefCounted = Native.make(NATIVE_CLASS, &"step", 200) if ClassDB.class_exists(NATIVE_CLASS) else null
var _hooked := GSNativeHooks.overridden(self, GSWeaponBullets, FLIGHT_HOOKS, "bullet flight")


## Casts with [param cast], which must ask the trace and hitbox sets of [param world]. Bullets that
## meet nothing then fly without it, same positions to the bit; a [member cast_fn] set later is asked for every bullet.
func use_world(world: GSWeaponBulletWorld, cast: Callable) -> void:
	_world = world
	_world_cast = cast
	cast_fn = cast


func count() -> int:
	return _native.count() if _native != null else 0


## The velocity bullet [param id] flies with now, or ZERO when it is not in flight.
func velocity_of(id: int) -> Vector3:
	return _native.velocity_of(id) if _native != null else Vector3.ZERO


## The scaled tuning bullet [param id] flies with, or null when it is not in flight.
# native-twin: GSSimBullets.tuning_of
func tuning_of(id: int) -> GSWeaponBallistics:
	return _native.tuning_of(id) if _native != null else null


## Drops bullet [param id] without a hit or expiry (a mirror told it ended). True when it was in flight.
func despawn(id: int) -> bool:
	var i: int = _native.find(id) if _native != null else -1
	if i < 0:
		return false
	_remove(i)
	return true


## Starts a bullet; returns its id, or 0 when rules are off, the weapon is hitscan, or the cap is hit.
# hot-script: once per shot fired, not per tick
func spawn(owner_id: int, origin: Vector3, dir: Vector3, b: GSWeaponBallistics, lag_ticks: float = 0.0) -> int:
	if _native == null or not GSWeaponBallisticsRules.simulates(rules, b) or count() >= int(rules.max_bullets):
		return 0
	var key := b.get_instance_id()
	if not _scaled.has(key):
		_scaled[key] = rules.scaled(b)
		if not rules.changed.is_connected(_drop_cache):
			rules.changed.connect(_drop_cache)
	var eff: GSWeaponBallistics = _scaled[key]
	var n := int(_shots.get(owner_id, 0)) + 1
	_shots[owner_id] = n
	var traced := eff.tracer_interval > 0 and n % eff.tracer_interval == 0
	return _native.spawn(owner_id, origin, dir.normalized() * eff.muzzle_velocity, eff, lag_ticks, traced)


## Advances every bullet by one game tick at [param now_tick]. Call from the physics tick on the server.
# native-twin: GSSimBullets.step
func step(now_tick: float) -> void:
	if _native == null:
		return
	var subs := maxi(1, roundi(1.0 / (float(tick_rate) * GSWeaponTrajectory.STEP)))
	var air := wind * rules.wind if rules != null else wind
	var world := _world if cast_fn == _world_cast else null
	_native.step(self, now_tick, subs, GSWeaponTrajectory.STEP, air, world, _hooked)


## Flies the bullet in row [param i] through this tick by [member cast_fn]; true when it ended. Only a subclass that
## overrides it (or [method _remove]) has it called.
func _fly_tick(i: int, now_tick: float, subs: int) -> bool:
	return _native.fly_one(self, i, now_tick, subs)


func _drop_cache() -> void:
	_scaled.clear()


func _remove(i: int) -> void:
	_native.remove(i)


func describe() -> Dictionary:
	return {"bullets": count(), "enabled": rules != null and rules.enabled}
