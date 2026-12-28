class_name GSUtilityZones
extends RefCounted

## Server glue for flash, smoke and incendiary grenades, driven by the host: [method detonate] when one goes off,
## [method tick] once per game tick. The game plugs in its combat through callables, so none of its classes appear here.

## What an [signal effect] shows. Wire values, so only ever appended to.
enum Fx { SMOKE, FIRE, BLIND }

## Seconds between a fire zone's damage pulses. Each is damage as the thrower, so the host's rules decide who it hurts.
const FIRE_PULSE := 0.5
## How far above or below a fire's origin a body still stands in it.
const FIRE_HEIGHT := 2.0
const FIRE_TYPE := &"fire"
const UTILITY_KINDS: Array[StringName] = [&"flash", &"smoke", &"incendiary"]

## `{fx, position, radius, seconds, victim}`: for the host to send and an offline client to show.
signal effect(info: Dictionary)

static var _native: Object = GSNativeHooks.make(&"GSSimGrenade", "fire does not burn and smoke does not clear")

var rules: GSGrenadeRules = GSGrenadeRules.new()
var ledger := GSBlindLedger.new()
## `() -> Array` of `{id, position, eye, forward}` for everyone who can be hurt or blinded.
var victims: Callable = Callable()
## `(from, to) -> bool`, true when sight is clear; see [method los_from_ray].
var los: Callable = Callable()
## `(attacker, victim, amount, type: Variant, weapon) -> void`: the host's damage rules (friendly fire, armour) run inside.
var damage: Callable = Callable()
## Whether "damage" events of a blast go through [member damage] too. Off when the host's projectile layer already did them.
var apply_blast_damage := false

var _fires: Array[Dictionary] = []
var _smokes: Array[Dictionary] = []


## The loadout ids of the utility weapons in [param defs], whatever the pack calls them.
static func utility_ids(defs: Array) -> Array[StringName]:
	var out: Array[StringName] = []
	for def: GSWeaponDef in defs:
		if is_utility(def):
			out.append(def.id)
	return out


static func is_utility(def: GSWeaponDef) -> bool:
	return def != null and UTILITY_KINDS.has(StringName(def.params.get(&"kind", &"")))


## One `victims` row.
static func victim(id: int, feet: Vector3, eye: Vector3, forward: Vector3) -> Dictionary:
	return {"id": id, "position": feet, "eye": eye, "forward": forward}


## Turns a host ray test into a `los` callable. [param blocked] is `(from, direction, distance) -> bool`, true when world geometry is hit.
static func los_from_ray(blocked: Callable) -> Callable:
	return func(from: Vector3, to: Vector3) -> bool:
		var offset := to - from
		var dist := offset.length()
		return dist <= 0.0 or not bool(blocked.call(from, offset / dist, dist))  # perf-lint: allow dynamic_call Callable.call, not a call by name


## Resolves a utility grenade that went off at its position; returns the blast's events for the host to use further.
func detonate(g: GSGrenade, def: GSWeaponDef) -> Array[Dictionary]:
	var out := GSGrenadeBlast.detonate(g, def, victims.call() if victims.is_valid() else [], los if los.is_valid() else _open)
	var at := g.position
	for ev in out:
		match String(ev["event"]):
			"blind":
				var left := ledger.blind(int(ev["victim"]), float(ev["seconds"]), float(ev["strength"]))
				_emit(Fx.BLIND, at, 0.0, left, int(ev["victim"]), ledger.strength(int(ev["victim"])))
			"smoke":
				_smokes.append({"left": float(ev["seconds"])})
				_emit(Fx.SMOKE, at, float(ev["radius"]), float(ev["seconds"]), 0)
			"fire":
				_fires.append({
					"position": at, "radius": float(ev["radius"]), "left": float(ev["seconds"]),
					"dps": float(ev["dps"]), "owner": int(ev["owner"]), "pulse": 0.0,
				})
				_emit(Fx.FIRE, at, float(ev["radius"]), float(ev["seconds"]), 0)
			"damage":
				if apply_blast_damage and damage.is_valid():
					damage.call(g.owner_entity, int(ev["victim"]), float(ev["damage"]), ev["type"], def.id)
	return out


## Once per game tick, server side.
# native-twin: GSSimGrenade.zones
func tick(delta: float) -> void:
	ledger.tick(delta)
	if _native != null and not (_smokes.is_empty() and _fires.is_empty()):
		_native.zones(self, delta, FIRE_PULSE, FIRE_HEIGHT, FIRE_TYPE)  # perf-lint: allow dynamic_call optional native class, one call per tick


func active_fires() -> int:
	return _fires.size()


func active_smokes() -> int:
	return _smokes.size()


func clear() -> void:
	_fires.clear()
	_smokes.clear()
	ledger.clear()


func describe() -> Dictionary:
	return {"fires": _fires.size(), "smokes": _smokes.size(), "blinded": ledger.count()}


func _open(_from: Vector3, _to: Vector3) -> bool:
	return true


func _emit(fx: int, at: Vector3, radius: float, seconds: float, victim_id: int, strength: float = 1.0) -> void:
	effect.emit({"fx": fx, "position": at, "radius": radius, "seconds": seconds, "victim": victim_id, "strength": strength})
