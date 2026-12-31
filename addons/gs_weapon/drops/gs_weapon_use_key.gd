class_name GSWeaponUseKey
extends RefCounted

## One player's use key over a dropped weapon. Keep one per player and call [method step] every tick with the key state.
## Over a free slot the press takes at once; over a different weapon it replaces at once unless [member GSWeaponDropRules.swap_hold]; over the weapon in hand (or with swap_hold) a tap takes its ammo and a hold of [member GSWeaponDropRules.hold_time] replaces it; looking away or letting go cancels.

static var _native: Object = GSNativeHooks.make(&"GSSimWeaponKeys", "the use key takes no dropped weapon")

var hold := GSWeaponUseHold.new()
var _was_down: bool = false


## Server side. Returns true while the key is busy with a drop (so nothing else should act on it).
# native-twin: GSSimWeaponKeys.use_key
func step(drops: GSWeaponDrops, arsenal: Object, position: Vector3, direction: Vector3, taker_id: int,
		pressed: bool, delta: float, source: Object = null, taker_team: int = 0) -> bool:
	return _native != null and bool(_native.use_key(self, drops, arsenal, position, direction,  # perf-lint: allow dynamic_call optional native class, one call per player and tick
		Vector2i(taker_id, taker_team), pressed, delta, source))


## Client side, for the progress ring: 0..1 while the key is held over the weapon in hand, else 0. A client that also
## draws the panel makes one call a frame instead: `GSSimWeaponPrompt.frame`.
# native-twin: GSSimWeaponKeys.fill
func client_progress(info: Dictionary, pressed: bool, delta: float, hold_time: float) -> float:
	return 0.0 if _native == null else float(_native.fill(hold, info, pressed, delta, hold_time))  # perf-lint: allow dynamic_call optional native class, one call per frame
