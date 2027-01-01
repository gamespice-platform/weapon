class_name GSWeaponPlayerBridge
extends RefCounted

## Fills a [GSWeaponContext] from a player, and hangs a view model on their hands.
##
## [b]GameSpice Player is not a dependency and is not named here.[/b] Same rule as
## [GSWeaponLoadoutBridge]: a script that mentions a [code]class_name[/code] the
## project does not have fails to parse and takes every script referencing it down with
## it, so everything below is duck-typed. A "player" here is any node that answers
## [code]player_key[/code], and everything else is optional.
##
## What it removes is the twenty lines every game wrote: an origin that is the eye
## rather than the feet, a direction that is where the camera is looking rather than
## where the body is facing, a stable entity number, and a mount to parent a view model
## to. Each of those is one line and each of them is wrong in at least one game.
##
## [codeblock]
## var ctx := GSWeaponPlayerBridge.context_for(player, tick, index)
## var outcome := arsenal.use(ctx)
## [/codeblock]

const CHANNEL := "weapon.player"

## gs-sim's reader of a player's eye and motion (the controller's and character's own methods answer it), or null.
static var _native_reads: Object = GSNativeHooks.make(&"GSSimWeaponBridge", "weapons read no eye or motion")
static var _spare: GSWeaponContext


## A stable, non-negative entity number for a player key.
##
## [b]Stable across machines and across a reconnect, which is what makes it usable at
## all.[/b] GameSpice Weapon identifies the user of a weapon by an [code]int[/code] because
## that is what fits in a wire message; a player is identified by a string key
## everywhere else in the family. Something has to convert, and a counter would give
## different numbers on the server and the client for the same person.
##
## Godot's [method @GlobalScope.hash] over the key, masked to 31 bits. Collisions are
## possible in principle and have never mattered in practice: the number is only
## compared against other players' in the same session, and a session is a few dozen
## keys out of two billion.
static func entity_of(key: String) -> int:
	return hash(key) & 0x7FFFFFFF


## Builds a context from whatever the player node can answer.
##
## Origin and direction come from the active controller's eye transform when there is
## one — [b]not from the body[/b]. A shot fired from a capsule's origin comes out of the
## player's knees, and one aimed along the body's facing comes out sideways whenever the
## player is looking anywhere but straight ahead. Both are bugs that present as bad hit
## registration.
# hot-script: hook the native view or weapon tick owns the frame; the script is for an override or a state change. Per-tick work here: WRITE IT IN RUST.
static func context_for(
	player: Node,
	tick: int,
	index: int = 0,
	charge: float = 1.0
) -> GSWeaponContext:
	var ctx := GSWeaponContext.new()
	ctx.tick = tick
	ctx.index = index
	ctx.charge = charge

	if player == null:
		return ctx

	var bridge := _native_reads
	if bridge != null and not bridge.call(&"aim_into", ctx, player):  # perf-lint: allow dynamic_call optional native class, one call per player
		GSLog.debug(
			CHANNEL,
			"no controller or character to take an eye position from; using the body",
			{"player": str(player.get("player_key"))}
		)
	return ctx


## A context holding only the motion facts, for [member GSWeaponArsenal.idle_posture]: no entity, eye
## or direction, which is most of what [method context_for] costs.
static func posture_for(player: Node, tick: int = 0) -> GSWeaponContext:
	var ctx := GSWeaponContext.new()
	ctx.tick = tick
	if player == null:
		return ctx
	var bridge := _native_reads
	if bridge != null:
		bridge.call(&"posture_into", ctx, player)  # perf-lint: allow dynamic_call optional native class, one call per player
	return ctx


## Whether [method posture_for] would return the settled posture: speed 0, on the ground, not crouched, sliding, wall
## running or sprinting. The cheap question [member GSWeaponArsenal.idle_still] asks; it builds no context.
static func still_for(player: Node) -> bool:
	var bridge := _native_reads if player != null else null
	return bridge == null or bool(bridge.call(&"still", player))  # perf-lint: allow dynamic_call optional native class, one call per player


## [method posture_for] unless [method still_for] says true, then null: both answers from one motion read, with
## nothing kept between calls (API 74). An arsenal whose [member GSWeaponArsenal.idle_posture] is [method posture_for]
## bound to a player asks this on an idle tick at rest instead of the two calls.
static func posture_unless_still(player: Node, tick: int = 0) -> GSWeaponContext:
	var bridge := _native_reads if player != null else null
	if bridge == null:
		return null
	# The context is handed out only for a moving carrier, so a resting one costs no allocation.
	if _spare == null:
		_spare = GSWeaponContext.new()
	if not bridge.call(&"posture_into", _spare, player):  # perf-lint: allow dynamic_call optional native class, one call per player
		return null
	var ctx := _spare
	_spare = null
	ctx.tick = tick
	return ctx


## Parents a view model to the player's weapon mount, if their character has one.
##
## Returns whether it found somewhere to hang it. False is not an error: a server has no
## model, a 2D game has no bones, and a game that treats "nowhere to attach" as a
## failure cannot run headless.
static func attach_view_model(
	player: Node,
	view_model: Node,
	mount: StringName = &"right_hand"
) -> bool:
	if player == null or view_model == null:
		return false

	var character: Variant = _component(player, "GSPlayerChar")

	if not (character is Node) or not (character as Node).has_method("attachment"):
		return false

	var point: Variant = (character as Node).call("attachment", mount)

	if not (point is Node):
		return false

	if view_model.get_parent() != null:
		view_model.get_parent().remove_child(view_model)

	(point as Node).add_child(view_model)
	return true


## Gives an arsenal whatever a player's class says they start with.
##
## Duck-typed against GameSpice Player Class: a class definition answers
## [code]loadout_id[/code], and a game maps that to weapons with [param mapping] — the
## same seam [GSWeaponLoadoutBridge] uses, because an id space is a game's to decide.
# hot-script: rules runs when a loadout or class is built, checked or changed. Per-tick work here: WRITE IT IN RUST.
static func give_class_loadout(
	arsenal: GSWeaponArsenal,
	class_def: Object,
	mapping: Dictionary = {}
) -> GSResult:
	if arsenal == null:
		return GSResult.fail(GSError.CODE_INVALID, "No arsenal to fill.")

	if class_def == null:
		return GSResult.fail(GSError.CODE_INVALID, "No class to read a loadout from.")

	var loadout_id := StringName(str(class_def.get("loadout_id")))

	if loadout_id == &"":
		return GSResult.fail(
			GSError.CODE_STATE,
			"That class names no loadout.",
			"A class with no loadout_id is legal — a spectator class, or a mode where "
			+ "the game decides — so this is a state rather than a mistake."
		)

	var ids: Variant = mapping.get(String(loadout_id), null)

	if ids == null:
		return GSResult.fail(
			GSError.CODE_INVALID,
			"Nothing maps loadout '%s' to weapons." % String(loadout_id),
			"gs-weapon deliberately does not own the id space between a loadout and a "
			+ "weapon; the game supplies the table. See GSWeaponLoadoutBridge."
		)

	arsenal.clear()
	var given := 0

	for id: Variant in ids as Array:
		var res := arsenal.give(StringName(str(id)))
		if res.ok:
			given += 1

	return GSResult.success(given)


static func _component(player: Node, type_name: String) -> Object:
	if player == null or not player.has_method("component"):
		return null

	return player.call("component", StringName(type_name)) as Object
