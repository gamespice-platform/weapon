## A hitscan weapon's recoil row, as the native weapon world takes it.
## Preloaded by path (no class_name) so path loaders parse it too.
extends RefCounted


## [method GSWeaponRecoilRules.seed_for]'s by-id seed, per weapon id (it walks the id's bytes).
static var _seeds: Dictionary = {}
static var _row := PackedFloat64Array()


## The 18-value row of [code]recoil[/code]: rate, reset, recovery, build, build max, pitch, yaw, share, follow,
## seed, the rules' posture (scale, aim, crouch, air, move) and the weapon's (aim, crouch, move), each after its
## fallbacks, so the kernel only multiplies.
static func recoil_row(h: Variant, b: GSWeaponBallistics, rr: GSWeaponRecoilRules, id: StringName) -> PackedFloat64Array:
	if _row.size() != 18:
		_row.resize(18)
	h._class_of(b)
	var seed_value := b.recoil_seed
	if seed_value == 0:
		seed_value = _seeds.get(id, 0)
		if seed_value == 0:
			seed_value = GSWeaponRecoilRules.seed_for(null, id)
			_seeds[id] = seed_value
	_row[0] = float(h.running_tick_rate())
	_row[1] = rr.reset
	_row[2] = b.recoil_recovery * rr.recovery
	_row[3] = b.recoil_build * rr.build
	_row[4] = b.recoil_build_max * rr.build
	_row[5] = b.recoil_pitch * rr.vertical
	_row[6] = b.recoil_yaw * rr.horizontal
	_row[7] = b.recoil_camera if b.recoil_camera >= 0.0 else rr.punch
	_row[8] = rr.follow
	_row[9] = float(seed_value)
	_row[10] = rr.scale
	_row[11] = rr.mult_aim
	_row[12] = rr.mult_crouch
	_row[13] = rr.mult_air
	_row[14] = rr.mult_move
	_row[15] = b.recoil_aim if b.recoil_aim >= 0.0 else float(h._pre_recoil_aim)
	_row[16] = (b.recoil_crouch if b.recoil_crouch >= 0.0 else float(h._pre_recoil_crouch)) * b.recoil_braced
	_row[17] = b.recoil_move if b.recoil_move >= 0.0 else float(h._pre_recoil_move)
	return _row
