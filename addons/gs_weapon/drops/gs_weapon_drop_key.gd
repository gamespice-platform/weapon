class_name GSWeaponDropKey
extends RefCounted

## One player's drop key: call [method step] every tick with the key state (server), [method client_progress] for a ring.
## With [member GSWeaponDropRules.key_hold] at 0 a press throws at once; above 0 the throw happens after that hold.
## One instance per role (a listen host needs two); call [method reset] on death, respawn, disconnect and weapon switch.

static var _native: Object = GSNativeHooks.make(&"GSSimWeaponKeys", "the drop key throws nothing")

var hold := GSWeaponUseHold.new()
var _was_down: bool = false
var _held_id: StringName = &""
var _holding: bool = false


## Cancels any hold and forgets the key was down: call on death, respawn, disconnect and weapon switch.
func reset() -> void:
	hold.cancel()
	_was_down = false
	_holding = false
	_held_id = &""


## Server side. Returns the new drop id, or 0 when nothing was thrown this tick.
# native-twin: GSSimWeaponKeys.drop_key
func step(drops: GSWeaponDrops, arsenal: Object, origin: Vector3, aim: Vector3, owner_id: int,
		pressed: bool, delta: float, source: Object = null, inherit: Vector3 = Vector3.ZERO) -> int:
	return 0 if _native == null else int(_native.drop_key(self, drops, arsenal, origin, aim, owner_id,  # perf-lint: allow dynamic_call optional native class, one call per player and tick
		pressed, delta, source, inherit))


## Client side, for a progress ring: 0..1 while the key is held toward a throw, else 0. [param active] is whether a
## throw is possible now (armed, not dead, not disabled); false shows no ring. Use [method hold_time_for] for [param hold_time].
func client_progress(pressed: bool, delta: float, hold_time: float, active: bool = true) -> float:
	hold.hold_time = hold_time
	var _e := hold.step(pressed, delta, active and hold_time > 0.0)
	return hold.progress


## The hold the server uses for [param source] (a class def or null), so the ring matches per-class overrides.
static func hold_time_for(rules: GSWeaponDropRules, source: Object = null) -> float:
	return rules.key_hold_for(source)
