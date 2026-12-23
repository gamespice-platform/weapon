class_name GSWeaponBulletBridge
extends Node

## Flies simulated bullets for GameSpice Combat: a drop-in for `combat.resolve_shot(shot, view_tick)`.
## Rules off or no muzzle velocity: exactly `combat.resolve_shot`. On: one bullet per pellet, and
## rays, hitboxes, rewind and damage stay GameSpice Combat's own, so a game writes none.

signal bullet_hit(id: int, damage: GSDamage)
## Before the world is rewound for a bullet of [param owner_id] (a game keeps the shooter in place).
signal rewinding(owner_id: int)
## A simulated bullet left the muzzle: what a game sends a remote client so it can fly the same path.
signal bullet_spawned(id: int, owner_id: int, weapon_id: StringName, origin: Vector3, velocity: Vector3)

var combat: GSCombatManager = null
var bullets: GSWeaponBullets = null
## Optional: rounds by id (shot meta `ammo`, set from the arsenal's loaded round). Null changes nothing.
var ammo_types: GSWeaponAmmoTypes = null
## Optional: armour per hit zone. Null changes nothing.
var hitzones: GSWeaponHitzones = null
var _shots: Dictionary = {}
var _ammo: Dictionary = {}
var _flight: Dictionary = {}
var _ids_by_shot: Dictionary = {}
## The trace exclusion list [method _cast] hands gs-combat, reused (only the shooter's set; refilled per cast).
var _exclude: Array[GSHitboxSet] = []
## What [method _cast] returns for no hit: shared and read-only.
const _NO_CAST := {}
## A subclass with its own cast flies every bullet in script.
const CAST_HOOKS: PackedStringArray = ["_cast"]


## [param rules] is the shared [GSWeaponBallisticsRules]; call once the manager is set up.
func setup(manager: GSCombatManager, rules: GSWeaponBallisticsRules, tick_rate: int = 64) -> void:
	combat = manager
	bullets = GSWeaponBullets.new()
	bullets.name = "Bullets"
	bullets.rules = rules
	bullets.tick_rate = tick_rate
	if GSNativeHooks.overridden(self, GSWeaponBulletBridge, CAST_HOOKS, "bullet flight (bridge)"):
		bullets.cast_fn = _cast
	else:
		bullets.use_world(GSWeaponBulletWorld.of(manager), _cast)
	bullets.rewind_fn = _rewind
	bullets.restore_fn = _restore
	bullets.hit.connect(_on_hit)
	bullets.rewinding.connect(func(o: int) -> void: rewinding.emit(o))
	bullets.expired.connect(func(id: int) -> void:
		_shots.erase(id)
		_ammo.erase(id))
	add_child(bullets)


## Resolve [param shot] fired by a weapon with [param tuning]. Returns the shot either way.
func resolve_shot(shot: GSShot, tuning: GSWeaponBallistics, view_tick: float = -1.0) -> GSShot:
	var res := combat.resolve_shot(shot, view_tick)
	if bullets == null or not shot.deferred or not GSWeaponBallisticsRules.simulates(bullets.rules, tuning):
		return res
	var lag := maxf(float(shot.tick) - view_tick, 0.0) if view_tick >= 0.0 else 0.0
	var ammo: GSWeaponAmmoType = ammo_types.get_type(shot.get_meta(&"ammo", &"")) if ammo_types != null else null
	var flown := _flown(tuning, ammo)
	for dir in shot.pellets:
		var id := bullets.spawn(shot.attacker, shot.origin, dir, flown, lag)
		if id > 0:
			_shots[id] = shot
			bullet_spawned.emit(id, shot.attacker, shot.weapon_id, shot.origin, bullets.velocity_of(id))
			if ammo != null:
				_ammo[id] = ammo
	return res


## Advance every bullet; call once per server tick.
func tick(now_tick: float) -> void:
	if bullets != null:
		bullets.step(now_tick)


## The tuning a round flies with; one copy per (tuning, round) so the bullet node's cache holds.
func _flown(tuning: GSWeaponBallistics, ammo: GSWeaponAmmoType) -> GSWeaponBallistics:
	if ammo == null or not ammo.alters_flight():
		return tuning
	var key := [tuning.get_instance_id(), ammo.get_instance_id()]
	if not _flight.has(key):
		_flight[key] = [tuning, ammo, ammo.apply_to(tuning)]
	return _flight[key][2]


func _cast(from: Vector3, to: Vector3, owner_id: int) -> Dictionary:
	var offset := to - from
	var dist := offset.length()
	if dist <= 0.0:
		return _NO_CAST
	var shooter := combat.hitboxes_of(owner_id)
	_exclude.clear()
	if shooter != null:
		_exclude.append(shooter)
	combat.trace.exclude = _exclude
	var hit := combat.trace.ray(from, offset / dist, dist, combat.hitbox_sets())
	if not hit.ok():
		return _NO_CAST
	return {"position": hit.point, "trace": hit}


func _rewind(tick_value: float) -> void:
	if combat.rewind_fn.is_valid():
		combat.rewind_fn.call(tick_value)


func _restore() -> void:
	if combat.restore_fn.is_valid():
		combat.restore_fn.call()


func _on_hit(id: int, owner_id: int, info: Dictionary, distance: float, mult: float, _tuning: GSWeaponBallistics) -> void:
	var shot: GSShot = _shots.get(id)
	var ammo: GSWeaponAmmoType = _ammo.get(id)
	_shots.erase(id)
	_ammo.erase(id)
	var hit: Variant = info.get("trace")
	if shot == null or hit == null or hit.blocked or hit.entity == null:
		return
	var victim := combat.entity_id_of(hit.entity)
	if victim == 0:
		return
	var type := shot.damage_type if shot.damage_type != null else combat.damage_type(&"")
	var scale := mult * (ammo.damage if ammo != null else 1.0)
	if hitzones != null:
		scale *= hitzones.multiplier(hit.group, hit.entity, ammo.armour_pierce if ammo != null else 0.0)
	var damage := GSDamage.make(owner_id, victim, shot.damage * scale * combat.config.damage_scale, type)
	damage.hit_group = hit.group
	damage.limb = hit.limb
	damage.context["entity"] = hit.entity
	damage.point = hit.point
	damage.distance = distance
	damage.weapon_id = shot.weapon_id
	damage.tick = shot.tick
	if hit.hitbox != null:
		damage.scale_by(hit.hitbox.damage_scale, "hitbox")
	bullet_hit.emit(id, combat.apply_damage(damage))
