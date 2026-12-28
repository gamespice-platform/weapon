class_name GSWeaponTrajectory
extends RefCounted

## Pure ballistic maths for [GSWeaponBallistics]: the drop table and damage falloff. No nodes, no clock, no
## random stream. Bullets in flight are gs-sim's ([GSWeaponBullets]).

## Seconds per sub-step. Fixed, so the path does not depend on the frame rate.
const STEP := 1.0 / 120.0

## Gravity in m/s^2 (positive; applied downwards).
const GRAVITY := 9.8


## True when [param b] asks for a simulated bullet rather than a hitscan.
static func is_simulated(b: GSWeaponBallistics) -> bool:
	return b != null and b.muzzle_velocity > 0.0


## Vertical drop in metres below the bore line, flight time and remaining speed at horizontal
## [param range_m] for a bullet fired level. [param air] is the wind as the shooter sees it (+X right, -Z downrange);
## `drift` is how far right it pushed the bullet, so aim that much to the left.
static func drop_at(b: GSWeaponBallistics, range_m: float, air: Vector3 = Vector3.ZERO) -> Dictionary:
	var pos := Vector3.ZERO
	var vel := Vector3(0.0, 0.0, -b.muzzle_velocity)
	var t := 0.0
	while -pos.z < range_m and t < 30.0 and vel.length() > 1.0:
		vel = _slowed(vel, b, air)
		pos += vel * STEP
		t += STEP
	return {"drop": -pos.y, "drift": pos.x, "time": t, "speed": vel.length()}


## Damage multiplier at [param dist] metres: 1 up to falloff_start, then linear to falloff_min at max_range.
static func falloff(b: GSWeaponBallistics, dist: float) -> float:
	if b.falloff_min >= 1.0 or dist <= b.falloff_start or b.max_range <= b.falloff_start:
		return 1.0
	return lerpf(1.0, b.falloff_min, clampf((dist - b.falloff_start) / (b.max_range - b.falloff_start), 0.0, 1.0))


## Damage after passing [param thickness] metres of material that stops [param stopping] metres of
## penetration depth at full strength. Returns the multiplier, 0 when stopped.
static func through(b: GSWeaponBallistics, thickness: float, stopping: float = 1.0) -> float:
	if b.penetration <= 0.0:
		return 0.0
	var need := thickness * maxf(stopping, 0.0001)
	return 0.0 if need >= b.penetration else 1.0 - need / b.penetration


# One sub-step's velocity for [method drop_at]: gravity, then drag on the speed through the air ([param air], wind).
static func _slowed(vel: Vector3, b: GSWeaponBallistics, air: Vector3) -> Vector3:
	vel += Vector3.DOWN * GRAVITY * b.bullet_gravity * STEP
	var through_air := vel - air
	var rush := through_air.length()
	if rush > 0.0 and b.drag > 0.0:
		return air + through_air * maxf(0.0, 1.0 - b.drag * rush * STEP)
	return vel
