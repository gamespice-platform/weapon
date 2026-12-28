class_name GSWeaponUseKey
extends RefCounted

## One player's use key over a dropped weapon. Keep one per player and call [method step] every tick with the key state.
## Over a free slot the press takes at once; over a different weapon it replaces at once unless [member GSWeaponDropRules.swap_hold]; over the weapon in hand (or with swap_hold) a tap takes its ammo and a hold of [member GSWeaponDropRules.hold_time] replaces it; looking away or letting go cancels.

static var _native: Object = GSNativeHooks.make(&"GSSimWeaponKeys", "the use key takes no dropped weapon")

var hold := GSWeaponUseHold.new()
var _was_down: bool = false


## Whether the key runs a hold over this prompt: the weapon in hand, or a replacement the rules put behind a hold.
static func _holds(info: Dictionary) -> bool:
	return info.get("mode", "") == "ammo" or bool(info.get("hold", false))


## Server side. Returns true while the key is busy with a drop (so nothing else should act on it).
# native-twin: GSSimWeaponKeys.use_key
func step(drops: GSWeaponDrops, arsenal: Object, position: Vector3, direction: Vector3, taker_id: int,
		pressed: bool, delta: float, source: Object = null, taker_team: int = 0) -> bool:
	return _native != null and bool(_native.use_key(self, drops, arsenal, position, direction,  # perf-lint: allow dynamic_call optional native class, one call per player and tick
		Vector2i(taker_id, taker_team), pressed, delta, source))


## Client side, for the progress ring: 0..1 while the key is held over the weapon in hand, else 0.
func client_progress(info: Dictionary, pressed: bool, delta: float, hold_time: float) -> float:
	hold.hold_time = hold_time
	var _e := hold.step(pressed, delta, not info.is_empty() and _holds(info))
	return hold.progress
