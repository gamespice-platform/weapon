class_name GSWeaponOutcome
extends RefCounted

## What one use produced, before anything has been traced, spawned or drawn.
##
## [b]A behaviour returns one of these and applies nothing itself.[/b] It is the same
## invariant GameSpice Combat draws between an arsenal and a manager, moved up one level: the
## thing that decides a use happened runs on the owning client and on the server, and
## the thing that decides what it hit runs only where the authority is. Collapsing them
## is the obvious simplification and it is a client that decides who dies.
##
## [b]The kind is a [StringName] rather than an enum[/b], because an enum is a list this
## addon would own and a game adding a nineteenth kind of weapon would have to edit it.
## Nothing here branches on the kind; it is carried so a HUD, a sound bank and a
## statistic can tell a swing from a shot without inspecting the arrays.

## Conventional kinds. A game may use its own; these are only the ones this addon ships
## a behaviour for.
const KIND_NONE := &"none"
const KIND_SHOT := &"shot"          ## Traced this instant. A gun.
const KIND_SPAWN := &"spawn"        ## Put something in the world. An arrow, a rocket.
const KIND_SWING := &"swing"        ## A short traced arc. Melee.
const KIND_BEAM := &"beam"          ## Continuous while held.
const KIND_THROW := &"throw"        ## Released something that was being held.

var kind: StringName = KIND_NONE:
	set(value):
		kind = value
		written = true

## Whether the use happened at all.
##
## False is not an error: a melee swing that reached nothing, a repair tool aimed at
## full health and a bow released below its minimum draw are all ordinary refusals. The
## arsenal charges no ammunition and starts no cooldown for one.
var used: bool = false:
	set(value):
		used = value
		written = true

## Why it did not happen, for a console and a bug report. Never shown to a player raw.
var refusal: String = "":
	set(value):
		refusal = value
		written = true

## Things for GameSpice Combat to resolve now, against a world rewound to this tick.
var shots: Array[GSShot] = []:
	set(value):
		shots = value
		written = true

## Things for the game to put into the world, which will hit something later.
var spawns: Array[GSWeaponSpawn] = []:
	set(value):
		spawns = value
		written = true

## Anything else the use produced, for a game's own behaviours.
##
## A physics gun's grab, a repair tool's heal, a deployable being placed. Deliberately
## untyped and deliberately not interpreted here, because the alternative is this addon
## growing a field for every game that adopts it.
var events: Array[Dictionary] = []:
	set(value):
		events = value
		written = true

## Ammunition actually consumed. Negative means "whatever the definition says".
##
## A behaviour overrides it where a use costs a variable amount: a charged shot that
## spends its whole magazine, a burst that fired only two of three before running dry.
var ammo_used: int = -1:
	set(value):
		ammo_used = value
		written = true

## Ticks before the next use. Negative means "whatever the definition says".
##
## A behaviour overrides it for a weapon whose cadence depends on what it just did,
## which is most melee weapons and every charged one.
##
## [b]Counted in the definition's ticks[/b] ([member GSWeaponDef.authored_tick_rate]),
## like the [member GSWeaponDef.use_interval_ticks] it stands in for: the arsenal scales
## it to the running rate, so a behaviour sets it from its own tuning and never converts.
var cooldown_ticks: int = -1:
	set(value):
		cooldown_ticks = value
		written = true

## Pitch and yaw kick in degrees, for the game to apply to its own camera.
##
## [b]A value, not an action.[/b] It is computed here and applied by whoever owns the
## camera, which is what lets one behaviour serve a first-person rig, a third-person
## one, a bot with no camera at all and a headless suite. GameSpice FX's camera shake is the
## same shape for the same reason.
var recoil: Vector2 = Vector2.ZERO:
	set(value):
		recoil = value
		written = true

## Fraction of the kick shed per second, or -1 for the view's own default.
var recoil_recovery: float = -1.0:
	set(value):
		recoil_recovery = value
		written = true

## Whether [member recoil]'s yaw already carries its sign (a recoil pattern), so the view must not alternate it.
var recoil_signed: bool = false:
	set(value):
		recoil_signed = value
		written = true


## Set by every assignment to a field above (an equal value too; an append to [member shots], [member spawns] or
## [member events] is not one), so a holder that cleared it can tell a reused outcome was written to with one read
## (API 72). [method GSWeaponArsenal.idle_tick]'s shared empty outcome is checked this way.
var written: bool = false


# hot-script: rules runs at load, on an event or for tools. Per-tick work here: WRITE IT IN RUST.
static func nothing(reason: String = "") -> GSWeaponOutcome:
	var o := GSWeaponOutcome.new()
	o.kind = KIND_NONE
	o.used = false
	o.refusal = reason
	return o


static func of(p_kind: StringName) -> GSWeaponOutcome:
	var o := GSWeaponOutcome.new()
	o.kind = p_kind
	o.used = true
	return o


## Adds a shot and returns it, so a behaviour can fill it in place.
func add_shot(shot: GSShot) -> GSShot:
	shots.append(shot)
	return shot


func add_spawn(spawn: GSWeaponSpawn) -> GSWeaponSpawn:
	spawns.append(spawn)
	return spawn


func add_event(event: Dictionary) -> void:
	events.append(event)


## Total damage across every shot, once the manager has resolved them.
##
## Zero before resolution and zero for a use that only spawned something, because a
## spawn has not hit anything yet.
func total_damage() -> float:
	var sum := 0.0
	for shot in shots:
		sum += shot.total_damage()
	return sum


func is_empty() -> bool:
	return shots.is_empty() and spawns.is_empty() and events.is_empty()


func describe() -> Dictionary:
	return {
		"kind": String(kind),
		"used": used,
		"refusal": refusal,
		"shots": shots.size(),
		"spawns": spawns.size(),
		"events": events.size(),
		"ammo_used": ammo_used,
		"cooldown_ticks": cooldown_ticks,
	}


func _to_string() -> String:
	if not used:
		return "GSWeaponOutcome(%s, refused: %s)" % [String(kind), refusal]
	return "GSWeaponOutcome(%s, %d shots, %d spawns)" % [
		String(kind), shots.size(), spawns.size()
	]
