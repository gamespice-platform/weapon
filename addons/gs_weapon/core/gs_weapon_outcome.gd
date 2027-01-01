class_name GSWeaponOutcome
extends GSSimWeaponOutcome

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

# kind, used, refusal, ammo_used, cooldown_ticks, recoil, recoil_recovery, recoil_signed and written are
# GSSimWeaponOutcome's (gs-sim, gs_weapon/outcome.rs): every write to one sets [member written], an equal value too, so a
# holder that cleared it can tell a reused outcome was written to (API 72). The arrays below are not part of that:
# [method GSWeaponArsenal.idle_tick] looks at whether they hold anything.

## Things for GameSpice Combat to resolve now, against a world rewound to this tick.
var shots: Array[GSShot] = []

## Things for the game to put into the world, which will hit something later.
var spawns: Array[GSWeaponSpawn] = []

## Anything else the use produced, for a game's own behaviours.
##
## A physics gun's grab, a repair tool's heal, a deployable being placed. Deliberately
## untyped and deliberately not interpreted here, because the alternative is this addon
## growing a field for every game that adopts it.
var events: Array[Dictionary] = []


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
