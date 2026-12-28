class_name GSWeaponUseHold
extends RefCounted

## Tells a tap of the use key from a hold. Feed it the key state every frame: a release before
## [member hold_time] is a tap, reaching it is a hold (once), and letting go early cancels the fill.
## [member progress] drives the filling circle.

enum Event { NONE, TAP, HOLD }

static var _native: Object = GSNativeHooks.make(&"GSSimWeaponKeys", "a held use or drop key does nothing")

var hold_time: float = 0.6
## 0..1, how full the circle is.
var progress: float = 0.0

var _down: float = -1.0
var _fired: bool = false


## [param pressed] is whether the key is down now; [param active] false (nothing to use) cancels.
# native-twin: GSSimWeaponKeys.hold
func step(pressed: bool, delta: float, active: bool = true) -> Event:
	return Event.NONE if _native == null else _native.hold(self, pressed, delta, active) as Event  # perf-lint: allow dynamic_call optional native class, one call per player and tick


## Drops the press without an event.
func cancel() -> void:
	_down = -1.0
	_fired = false
	progress = 0.0


func is_holding() -> bool:
	return _down >= 0.0 and not _fired
