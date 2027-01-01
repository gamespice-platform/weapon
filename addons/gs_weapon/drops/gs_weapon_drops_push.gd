extends "gs_weapon_drops_clock.gd"

## The pushing half of [GSWeaponDrops]: shots, blasts and melee that set a lying weapon moving, and the cap on how many move.
## The drops layer extends this; use [GSWeaponDrops].

## A shot, blast or melee hit set a resting weapon moving again; clients simulate on from here.
signal pushed(drop_id: int, at: Transform3D, velocity: Vector3, spin: Vector3)
## Physics ticks between a cut-short rest and the sweep that puts the drop on the floor.
const GROUND_TICKS := 2

## A weapon came to rest at [param at]; clients snap to it.
signal settled(drop_id: int, at: Transform3D)
var is_authority: bool = false
## The drops' own random stream: a drop's roll and spin, a blast's tumble and the random eviction pick. Randomised when the
## layer is made (live play); [method seed_rng] makes a match or a bot sim repeat itself drop for drop. Never the global stream.
var rng: RandomNumberGenerator = _fresh_rng()
## Optional [code]func(from: Vector3, to: Vector3) -> bool[/code] that says whether an explosion at [code]from[/code]
## reaches [code]to[/code]; a game assigns its combat trace's [code]line_of_sight[/code] so walls shield drops as they do players.
var can_see: Callable = Callable()
## gs-sim's boxes for [method raycast], kept by the drops layer as weapons drop and go. Null only without the library.
var _rays: Object = _Native.make(&"GSSimDropRays", &"bounds", 51)


## Seeds [member rng] from a match or sim seed: the same seed and the same calls give the same drops, rolls and evictions.
func seed_rng(value: int) -> void:
	rng.seed = value


static func _fresh_rng() -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.randomize()
	return r


## A sphere round each box [method raycast] tests, as `[centres, radii]`: a trace whose `ray_observer` pushes drops returns
## it from `watched_bounds()` ([GSWeaponBulletWorld]). None while a shot moves nothing.
# hot-script: hook Rust measures a stock lying weapon; for scripts and overrides. Per-tick work here: WRITE IT IN RUST.
func bounds() -> Array:  # perf-lint: allow untyped_array one pair a tick for every bullet, not per bullet
	if _rays == null or not is_authority or not rules.shootable:
		return [PackedVector3Array(), PackedFloat64Array()]  # perf-lint: allow alloc one pair a tick for every bullet, not per bullet
	return _rays.bounds()


## The drop a segment from [param from] to [param to] crosses first, as {id, point, distance}, or empty.
## Boxes are tested in their own frame, so no physics layer is needed and the shot trace stays untouched.
# hot-script: hook for scripts and overrides; the stock turn is native. Per-tick work here: WRITE IT IN RUST.
func raycast(from: Vector3, to: Vector3) -> Dictionary:
	var seg := to - from
	var length := seg.length()
	var row := PackedFloat64Array()
	if _rays != null and length >= 0.0001:
		row = _rays.raycast(from, to)
	if row.is_empty():
		return {}
	return {"id": int(row[0]), "point": from + seg / length * row[1], "distance": row[1]}


## A shot or melee hit along [param direction] at [param point] shoves drop [param drop_id] with
## [param momentum] (kilogram metres per second). Returns false when drops are not shootable here.
func hit(drop_id: int, point: Vector3, direction: Vector3, momentum: float) -> bool:
	return GSSimWeaponTicks.hit_drop(self, drop_id, point, direction, momentum)


## An explosion at [param centre]: every drop within [param radius] is thrown outward, harder the closer.
## [param strength] is the impulse at the centre. Returns how many moved.
# hot-script: hook for scripts and overrides; the stock turn is native. Per-tick work here: WRITE IT IN RUST.
func blast(centre: Vector3, radius: float, strength: float) -> int:
	return GSSimWeaponTicks.blast_drops(self, centre, radius, strength)


## Rests the oldest moving drops until no more than [member GSWeaponDropRules.max_active] are awake,
## never [param keep]. A burst of deaths otherwise steps every body together (one physics step, 200 ms).
# hot-script: hook asked only for a subclass that overrides it. Per-tick work here: WRITE IT IN RUST.
func _enforce_active(keep: int) -> void:
	GSSimWeaponTicks.enforce_active(self, keep)


var _pinned: Dictionary[int, bool] = {}   ## drop id -> true, see [method pin]


## A pinned drop is never the cap's eviction pick (a map's authored weapon must outlive a pile of dead players' guns).
## It still expires by lifetime, is taken and is cleared like any other. The pin goes when the drop does.
func pin(drop_id: int, on: bool = true) -> void:
	if on and _entries.has(drop_id):
		_pinned[drop_id] = true
	else:
		_pinned.erase(drop_id)


func is_pinned(drop_id: int) -> bool:
	return _pinned.has(drop_id)
