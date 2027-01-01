class_name GSWeaponBallisticsRules
extends GSWeaponCvarRules

## Global ballistics switch and multipliers as `sv_ballistics*` cvars. Off by default: every weapon stays hitscan
## whatever its `muzzle_velocity`. Wire with `bind_cvars` (server) and `follow_cvars` (client), then
## `bullets.rules = rules`.

const FIELD_SPECS := {
	&"enabled": [0.0, 0.0, 1.0, "1 turns on simulated bullets (velocity, drop, drag)"],
	&"velocity": [1.0, 0.1, 10.0, "Multiplier on every weapon's muzzle velocity"],
	&"drop": [1.0, 0.0, 10.0, "Multiplier on bullet drop"],
	&"drag": [1.0, 0.0, 10.0, "Multiplier on drag"],
	&"reach": [1.0, 0.1, 10.0, "Multiplier on every weapon's max range"],
	&"wind": [1.0, 0.0, 1000000.0, "How strongly wind moves bullets; 0 = none"],
	&"max_bullets": [512.0, 1.0, 4096.0, "Most bullets in flight at once"],
}

var enabled: bool = false:
	set(value):
		enabled = value
		if value and not can_fly and not _told:
			_told = true
			push_warning("GameSpice Weapon: simulated bullets need the GameSpice Sim library, API 205 or newer; shots stay hitscan.")
var velocity: float = 1.0
var drop: float = 1.0
var drag: float = 1.0
var reach: float = 1.0
## Scales [member GSWeaponBullets.wind], which stays calm until a game sets it.
var wind: float = 1.0
var max_bullets: float = 512.0

## Whether GameSpice Sim's bullets are loaded (gs-sim API 205).
static var can_fly: bool = ClassDB.class_exists(&"GSSimBullets")
static var _told := false


func fields() -> Dictionary:
	return FIELD_SPECS


func prefix() -> String:
	return "sv_ballistics"


## True when [param b] flies as a simulated bullet under these rules (null rules = off). Never without [member can_fly]: its shots
## stay hitscan then.
static func simulates(rules: GSWeaponBallisticsRules, b: GSWeaponBallistics) -> bool:
	return rules != null and rules.enabled and GSWeaponTrajectory.is_simulated(b) and can_fly


## A copy of [param b] with the multipliers applied.
# hot-script: hook a game may override it: bullet_bridge.rs calls it only when overridden. Per-tick work here: WRITE IT IN RUST.
func scaled(b: GSWeaponBallistics) -> GSWeaponBallistics:
	var out := b.duplicate() as GSWeaponBallistics
	out.muzzle_velocity *= velocity
	out.bullet_gravity *= drop
	out.drag *= drag
	out.max_range *= reach
	return out
