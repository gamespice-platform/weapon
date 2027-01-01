extends "gs_weapon_drops_bodies.gd"

## The times of [GSWeaponDrops]: how old each lying weapon is, how long it has lain still and when it may be taken.
## GameSpice Sim's [code]GSSimDropClock[/code] holds them and walks the drops; the native drop tick acts on what it names. Bodies, rest flags and states are always true in [member _entries]; read a time through the methods here.

const _Native := preload("../core/gs_weapon_native.gd")
## Seconds this layer has been ticked; stamps `touched`.
var _clock: float = 0.0
## The native rows; null only without the library, which is reported once, and then the drops fall but never settle or expire.
var _rows: Object = _Native.make(&"GSSimDropClock", &"positions_of", 205)


## Drops that are moving right now.
func active_count() -> int:
	return _rows.active() if _rows != null else 0


## Refreshes [member _entries]'s times for a reader of all of them (a joiner's snapshot, the cap's pick).
func _sync_times() -> void:
	GSSimWeaponDropReads.sync_times(self)


## Where each drop in [param ids] lies now (the origin of [method snapshot]'s [code]at[/code]), in order, as one packed
## array. Empty when any id is not lying (repack from [method snapshot]). Safe from a worker thread.
# native-twin: GSSimDropClock.positions_of
func positions_of(ids: PackedInt64Array) -> PackedVector3Array:
	return _rows.positions_of(ids) if _rows != null else PackedVector3Array()


## The drops past their lifetime.
func _expired() -> PackedInt64Array:
	return _rows.expired() if _rows != null else PackedInt64Array()


## A number that only grows, and changes whenever a drop is added, removed, moved or has its ammunition changed:
## equal reads saw the same [method snapshot] ids, poses, states, rest flags and teams ([code]life[/code] aside).
## While any drop moves it changes every physics frame and [method tick], so a reader can cache what it builds on it.
func revision() -> int:
	return GSSimWeaponDropReads.revision(self)


## Whether any drop lies within [param radius] of [param position], ignoring the pickup delay, teams and slots: false
## means [method take_for] and [method prompt_for] would find nothing there, so they stop before the full scan (most
## players, most ticks; API 63).
func any_in_reach(position: Vector3, radius: float) -> bool:
	return GSSimWeaponDropReads.any_in_reach(self, position, radius)


## The keys of [param players] (key to a player with a [code]controller.state[/code]) that have a drop within
## [param radius] of a point [param lift] over their feet, in the table's order: only they can take one, so a game asks
## [method take_for] for them and for nobody else. Empty while nothing lies about.
# native-twin: GSSimWeaponDropReads.players_in_reach
func players_in_reach(players: Variant, lift: float, radius: float) -> Array[Variant]:
	return GSSimWeaponDropReads.players_in_reach(self, players, lift, radius)
