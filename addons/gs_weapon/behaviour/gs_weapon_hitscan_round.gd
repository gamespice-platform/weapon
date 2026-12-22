extends RefCounted

## What the loaded round adds to a [GSWeaponHitscan] shot: whether a simulated bullet flies it, and the ammo type's id
## and penetration.


## Stamps the round of [param weapon_id] on [param shot]. [param arsenal] may be null (a behaviour without a host).
static func stamp(shot: GSShot, arsenal: Object, weapon_id: StringName, b: GSWeaponBallistics) -> void:
	if arsenal == null:
		return
	# A simulated bullet is flown by GSWeaponBulletBridge; the shot is deferred so GameSpice Combat only
	# records its endpoint.
	if GSWeaponBallisticsRules.simulates(arsenal.get(&"ballistics_rules") as GSWeaponBallisticsRules, b):  # perf-lint: allow dynamic_call the host may be another arsenal, once a shot
		shot.deferred = true
		var round_id: StringName = arsenal.call(&"ammo_of", weapon_id) if arsenal.has_method(&"ammo_of") else &""  # perf-lint: allow dynamic_call the host may be another arsenal, once a shot
		if round_id != &"":
			shot.set_meta(&"ammo", round_id)
	if shot.deferred:
		return
	# An arsenal answers directly; another host is asked by name.
	var ammo: GSWeaponAmmoType = null
	if arsenal is GSWeaponArsenal:
		ammo = (arsenal as GSWeaponArsenal).round_for(weapon_id)
	elif arsenal.has_method(&"round_for"):  # perf-lint: allow dynamic_call the host may be another arsenal, once a shot
		ammo = arsenal.call(&"round_for", weapon_id) as GSWeaponAmmoType  # perf-lint: allow dynamic_call the host may be another arsenal, once a shot
	if ammo != null:
		shot.penetration = ammo.shared_penetration()
		shot.set_meta(&"ammo", ammo.id)
