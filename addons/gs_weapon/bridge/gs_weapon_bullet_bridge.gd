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
	if bullets._native != null:
		var hooks: Object = bullets._native
		if GSNativeHooks.overridden(self, GSWeaponBulletBridge, PackedStringArray(["_on_hit"]), "bullet hits"):
			bullets.hit.connect(_on_hit)
		else:
			bullets.hit.connect(Callable(hooks, &"bridge_hit").bind(self))
		bullets.rewinding.connect(Callable(hooks, &"bridge_rewinding").bind(self))
		bullets.expired.connect(Callable(hooks, &"bridge_expired").bind(self))
	add_child(bullets)


## Resolve [param shot] fired by a weapon with [param tuning]. Returns the shot either way.
func resolve_shot(shot: GSShot, tuning: GSWeaponBallistics, view_tick: float = -1.0) -> GSShot:
	return GSSimBullets.bridge_resolve(self, shot, tuning, view_tick)


## Advance every bullet; call once per server tick.
func tick(now_tick: float) -> void:
	GSSimBullets.bridge_tick(self, now_tick)


## The tuning a round flies with; one copy per (tuning, round) so the bullet node's cache holds.
func _flown(tuning: GSWeaponBallistics, ammo: GSWeaponAmmoType) -> GSWeaponBallistics:
	if ammo == null or not ammo.alters_flight():
		return tuning
	var key := [tuning.get_instance_id(), ammo.get_instance_id()]
	if not _flight.has(key):
		_flight[key] = [tuning, ammo, ammo.apply_to(tuning)]
	return _flight[key][2]


func _cast(from: Vector3, to: Vector3, owner_id: int) -> Dictionary:
	return GSSimBullets.bridge_cast(self, from, to, owner_id)


func _rewind(tick_value: float) -> void:
	if combat.rewind_fn.is_valid():
		combat.rewind_fn.call(tick_value)


func _restore() -> void:
	if combat.restore_fn.is_valid():
		combat.restore_fn.call()


func _on_hit(id: int, owner_id: int, info: Dictionary, distance: float, mult: float, _tuning: GSWeaponBallistics) -> void:
	bullets._native.call(&"bridge_hit", id, owner_id, info, distance, mult, _tuning, self)


