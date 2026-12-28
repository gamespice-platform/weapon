class_name GSWeaponNetSync
extends RefCounted

## What a networked carrier has to replicate of its [GSWeaponArsenal], and how to move
## it in and out.
##
## The weapon half of what GameSpice Combat's `GSCombatNetSync` used to carry on its own. A
## game using both concatenates the two spec lists; a game with weapons and no health
## uses only this one.
##
## [b]GameSpice Net is not a dependency and is not imported here[/b], for the reason
## GameSpice Combat gives: a script that merely [i]mentions[/i] a [code]class_name[/code] the
## project does not have fails to parse, and takes every script referencing it down as
## well. So the bridge lives in the host game and this is everything it would otherwise
## have to work out.
##
## [b]Ammunition is owner-only, and that is not a bandwidth optimisation.[/b] Exact
## magazine and reserve counts are information an opponent should not have, and sending
## them to everyone is how a modified client knows when to push.

const SLOT_BITS := 5
const MAGAZINE_BITS := 9
const RESERVE_BITS := 11

## Bits of [code]net_fitted[/code]: [method GSWeaponAttachments.encode]. A weapon whose
## [method GSWeaponAttachments.code_bits] exceed this does not replicate its fitting.
const FITTED_BITS := 32

## Bits of [code]net_fire_mode[/code]: the index into the held gun's allowed fire modes.
const FIRE_MODE_BITS := 2

static var _pull: Object = GSNativeHooks.make(&"GSSimWeaponPull", "a carrier's weapon is neither sent nor received")


static func specs() -> Array[Dictionary]:
	return [
		{
			"property": &"net_slot",
			"type": "UINT",
			"bits": SLOT_BITS,
			"owner_only": false,
			"interpolated": false,
		},
		{
			"property": &"net_magazine",
			"type": "UINT",
			"bits": MAGAZINE_BITS,
			"owner_only": true,
			"interpolated": false,
		},
		{
			"property": &"net_reserve",
			"type": "UINT",
			"bits": RESERVE_BITS,
			"owner_only": true,
			"interpolated": false,
		},
	]


## The attachment half, separate from [method specs] on purpose: a game registers [method specs]
## on a carrier that has no [code]net_fitted[/code], and adding a spec there would break that
## registration. A game that wants attachments adds the property and registers this too.
## Not owner-only: a watcher has to see the suppressor.
static func fitting_specs() -> Array[Dictionary]:
	return [
		{
			"property": &"net_fitted",
			"type": "UINT",
			"bits": FITTED_BITS,
			"owner_only": false,
			"interpolated": false,
		},
	]


## The fire-mode half, separate for the same reason as [method fitting_specs]: a game that wants the
## selection replicated adds a `net_fire_mode` property and registers this. Owner-only by default (the
## shooter's HUD); [param owner_only] false sends it to everybody, so a watcher can hear the click.
static func fire_mode_specs(owner_only: bool = true) -> Array[Dictionary]:
	return [
		{
			"property": &"net_fire_mode",
			"type": "UINT",
			"bits": FIRE_MODE_BITS,
			"owner_only": owner_only,
			"interpolated": false,
		},
	]


static func properties() -> Array[StringName]:
	var out: Array[StringName] = []
	for spec in specs():
		out.append(spec["property"])
	return out


## Copies the arsenal's state onto a replicating object.
static func pull(arsenal: GSWeaponArsenal, target: Object) -> void:
	if _pull != null:
		_pull.call(&"arsenal", arsenal, target)  # perf-lint: allow dynamic_call one native call does the whole step


## Applies received state on a peer that is not authoritative.
##
## [b]Only the slot is written straight through.[/b] Which weapon somebody is holding
## is public and is the server's to decide, so a viewer draws what it is told. The
## counts are not written here at all: a non-owner has no business displaying another
## player's exact magazine, and the owner is predicting its own and would have that
## prediction undone on every single snapshot.
##
## [param with_fire_mode] false leaves the mode alone, for the owner who predicts its own.
static func push(source: Object, arsenal: GSWeaponArsenal, with_fire_mode: bool = true) -> void:
	if _pull != null:
		_pull.call(&"push", source, arsenal, with_fire_mode)  # perf-lint: allow dynamic_call one native call does the whole step


## Whether [method push] would change the held gun's fire mode while the slot stays the same: a watcher's cue to click.
static func fire_mode_will_change(source: Object, arsenal: GSWeaponArsenal) -> bool:
	return _pull != null and bool(_pull.call(&"mode_will_change", source, arsenal))  # perf-lint: allow dynamic_call one native call does the whole step


## Server authority for the owner's predicted selector: adopts the snapshot's mode once it has disagreed
## for [param grace] snapshots in a row, so a press still in flight is not flipped back. True when it corrected.
static func correct_fire_mode(source: Object, arsenal: GSWeaponArsenal, grace: int = 3) -> bool:
	return _pull != null and bool(_pull.call(&"correct_mode", source, arsenal, grace))  # perf-lint: allow dynamic_call one native call does the whole step


## Applies an authoritative ammunition correction to a predicted arsenal.
##
## Called by the owning client when reconciliation says its prediction was wrong.
## Separate from [method push] because a non-owner has no prediction to correct and
## must not have its display overwritten by somebody else's ammunition.
static func correct_ammo(source: Object, arsenal: GSWeaponArsenal) -> void:
	if _pull != null:
		_pull.call(&"correct_ammo", source, arsenal)  # perf-lint: allow dynamic_call one native call does the whole step


## Bits one carrier's weapon state costs. For a bandwidth estimate.
static func estimated_bits() -> int:
	return SLOT_BITS + MAGAZINE_BITS + RESERVE_BITS


## Bits [code]net_fitted[/code] costs, on top of [method estimated_bits].
static func fitting_bits() -> int:
	return FITTED_BITS
