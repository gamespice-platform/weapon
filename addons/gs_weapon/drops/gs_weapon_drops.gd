class_name GSWeaponDrops
extends "gs_weapon_drops_push.gd"

## Weapons lying in the world after a player dropped or died with them: the authority simulates
## each as a rigid body, a client snaps to its resting place. The game carries the signals and
## answers with [code]mirror_*[/code]; setup is in docs/design.md.

const CHANNEL := "weapon.drop"
const SETTLE_SPEED := 0.08
const SETTLE_SEC := 0.6
## Default of [member GSWeaponDropRules.settle_max_sec]: a drop still wobbling after this long (a thin gun on a slope) is
## put to rest where it lies; the rule is what applies, 0 there never forces a rest.
const SETTLE_MAX_SEC := GSWeaponDropRules.DEFAULT_SETTLE_MAX_SEC
## Cap on how far a thrown weapon may start from the player, so a wall in front cannot swallow it.
const REACH := 0.5
## A moving drop this far below where it was dropped or last pushed fell through the world: it goes back on the floor
## under that point (frozen there the second time), or, with no floor there, to the point once and is then removed.
const RESCUE_DEPTH := 40.0
## Times one drop is put back on a floor it fell through before it is frozen on that floor.
const RESCUE_MAX := 3
## A resting drop that could move this far straight down has lost what held it (a prop broken or moved, a door
## opened, a body gone) and falls again.
const SUPPORT_GAP := 0.04
## Default of [member GSWeaponDropRules.refall_max]: times one drop falls again for want of support before it is put on
## the floor under it and left there; 0 in the rule is unlimited.
const REFALL_MAX := GSWeaponDropRules.DEFAULT_REFALL_MAX

## A weapon left a hand (or a corpse): [param state] is [code]{id, magazine, reserve}[/code].
signal dropped(drop_id: int, state: Dictionary, at: Transform3D, velocity: Vector3, owner_id: int)
## Ammunition moved between a dropped weapon and a carrier; [param state] is what still lies there.
signal ammo_changed(drop_id: int, state: Dictionary)
## A weapon left the world: [param taker_id] is who took it, or 0 for expiry and the cap.
signal removed(drop_id: int, taker_id: int)

## Slots whose weapons never drop (a permanent melee weapon).
var keep_slots: Array[int] = []

## [code]team_of.call(player_id) -> int[/code]: 0 for no team (free-for-all, teams off). Stamps each drop
## with its dropper's team and reads the taker's; unset means no teams.
var team_of: Callable = Callable()

## [code]velocity_of.call(player_id) -> Vector3[/code]: how fast the player is moving, which the weapon a
## use-key swap puts down carries on with; unset means standing still.
var velocity_of: Callable = Callable()

var _next_id: int = 1
var _order: int = 0
var _scan_left: float = 0.0
var _support_left: float = 0.0
var _fitting_type: Script = GSWeaponFitting
var _ticks: Object = _Native.make(&"GSSimWeaponTicks", &"drops", 330)


func count() -> int:
	return _entries.size()


func has_drop(drop_id: int) -> bool:
	return _entries.has(drop_id)


## Client side: the authority's drop [param drop_id] came to rest at [param at].
func mirror_settled(drop_id: int, at: Transform3D) -> void:
	if not _entries.has(drop_id):
		return
	var e: Dictionary = _entries[drop_id]
	var body: RigidBody3D = e["body"]
	body.freeze = true
	body.global_transform = at
	e["rest"] = true
	if _rows != null: _rows.rested(drop_id)
	_revision += 1


## Client side: the authority's drop [param drop_id] was pushed; wake it and simulate on from there.
func mirror_pushed(drop_id: int, at: Transform3D, velocity: Vector3, spin: Vector3) -> void:
	if not _entries.has(drop_id):
		return
	var e: Dictionary = _entries[drop_id]
	var body: RigidBody3D = e["body"]
	body.freeze = false
	body.global_transform = at
	body.linear_velocity = velocity
	body.angular_velocity = spin
	e["rest"] = false
	e["origin"] = at.origin
	e["last"] = at.origin
	if _rows != null: _rows.pushed(drop_id, at.origin)
	_revision += 1


## The state, pose and rest flag of a drop, for re-announcing it: {state, at, velocity, rest}, or empty.
func pose_of(drop_id: int) -> Dictionary:
	if not _entries.has(drop_id):
		return {}
	var e: Dictionary = _entries[drop_id]
	var body: RigidBody3D = e["body"]
	return {"state": e["state"], "at": body.global_transform, "velocity": body.linear_velocity, "rest": bool(e.get("rest", false))}


## Client side: ammunition left on a dropped weapon changed.
func mirror_ammo(drop_id: int, state: Dictionary) -> void:
	if _entries.has(drop_id):
		_entries[drop_id]["state"] = state
		_revision += 1
		_contents_revision += 1


## Takes [param drop_id] off the map and tells everyone ([signal removed] with taker 0). False when it is not there.
func remove(drop_id: int) -> bool:
	if not _entries.has(drop_id):
		return false
	_remove(drop_id, 0)
	return true


## Drops the weapon [param arsenal] holds, thrown along [param aim] at the class's force, then lets
## the carrier take a weapon within reach into the slot just emptied. Returns the new drop id, or 0.
## [param source] is a player class def or null.
func throw(arsenal: Object, origin: Vector3, aim: Vector3, owner_id: int, source: Object = null,
		inherit: Vector3 = Vector3.ZERO) -> int:
	var r := rules.resolve(source)
	if not is_authority or not r.enabled or not r.key_enabled:
		return 0
	var state: Dictionary = arsenal.call(&"drop_current", keep_slots)
	if state.is_empty():
		return 0
	var dir := aim.normalized() if aim.length() > 0.001 else Vector3.FORWARD
	var velocity := inherit + dir * r.throw_force + Vector3.UP * r.throw_up
	var id := spawn(state, origin + dir * REACH, velocity, owner_id, r)
	if r.swap:
		var _took := _take_near(arsenal, origin, owner_id, rules.resolve(source))
	return id


## Drops [param state] where a player died (no throw, a small tumble).
func drop_dead(arsenal: Object, origin: Vector3, velocity: Vector3, owner_id: int, source: Object = null) -> int:
	var r := rules.resolve(source)
	if not is_authority or not r.enabled or not r.on_death:
		return 0
	var state: Dictionary = arsenal.call(&"drop_current", keep_slots)
	if state.is_empty():
		return 0
	return spawn(state, origin, velocity, owner_id, r)


## Puts a weapon in the world. [param r] is the rules in force (class overrides applied).
## [param face] points the barrel; zero faces it along [param velocity].
func spawn(state: Dictionary, origin: Vector3, velocity: Vector3, owner_id: int, r: GSWeaponDropRules = null,
		face: Vector3 = Vector3.ZERO) -> int:
	r = r if r != null else rules
	var id := _next_id
	_next_id += 1
	var facing := velocity.normalized() if velocity.length() > 0.1 else Vector3.FORWARD
	if face.length() > 0.001:
		facing = face.normalized()
	if r.lie_flat:
		# Its long axis starts horizontal, rolled onto its side, so a throw straight up lands flat, not on end.
		facing = Vector3(facing.x, 0.0, facing.z)
		facing = facing.normalized() if facing.length() > 0.05 else Vector3.FORWARD
	# A drop thrown straight up is colinear with the default up vector and warns.
	var up := Vector3.FORWARD if absf(facing.dot(Vector3.UP)) > 0.999 else Vector3.UP
	var basis := Basis.looking_at(facing, up)
	if r.lie_flat:
		basis = basis.rotated(facing, deg_to_rad(90.0 + rng.randf_range(-25.0, 25.0)))
	var at := Transform3D(basis, origin)
	_make(id, state, at, velocity, owner_id, r.lifetime, r.pickup_delay, _team(owner_id))
	dropped.emit(id, state, at, velocity, owner_id)
	# A burst of deaths is held to the cap at once; lifetime waits for the scan.
	_enforce_cap(r.max_count, id)
	_enforce_active(id)
	return id


## The weapon within reach whose slot [param arsenal] has empty goes into it. Returns the drop id, or 0.
## Automatic pickup: does nothing unless [member GSWeaponDropRules.auto_pickup] is on, so a game cannot forget the gate.
func take_for(arsenal: Object, position: Vector3, taker_id: int, source: Object = null) -> int:
	return 0 if _ticks == null else _ticks.take_for(self, arsenal, position, taker_id, source)


func _take_near(arsenal: Object, position: Vector3, taker_id: int, r: GSWeaponDropRules) -> int:
	return 0 if _ticks == null else _ticks.take_near(self, arsenal, position, taker_id, r)


## The use key. A tap ([param held] false) takes the drop looked at into a free slot, or unloads its ammunition
## into the same weapon carried (overflow stays); a different weapon is replaced at once. A hold ([GSWeaponUseHold])
## over the same weapon replaces it fully, attachments trading. Returns the drop id, or 0.
func use(arsenal: Object, position: Vector3, direction: Vector3, taker_id: int, source: Object = null, held: bool = false) -> int:
	return 0 if _ticks == null else _ticks.use_drop(self, arsenal, position, direction, taker_id, source, held)


## What a "press use" prompt shows for the drop [param position] looks at: {id, weapon, magazine,
## reserve, can_take}, or empty when none is in reach. Works on a client, from what it was told.
func prompt_for(arsenal: Object, position: Vector3, direction: Vector3, source: Object = null, taker_team: int = 0) -> Dictionary:
	return {} if _ticks == null else _ticks.prompt_for(self, arsenal, position, direction, source, taker_team)


func _team(player_id: int) -> int:
	return int(team_of.call(player_id)) if team_of.is_valid() else 0


## The team stamped on drop [param drop_id] when it was dropped (0 none).
func drop_team(drop_id: int) -> int:
	return int(_entries[drop_id]["team"]) if _entries.has(drop_id) else 0


## The weapon a swap took out of the slot, back in the world .
func _put_out(state: Dictionary, lay: Vector3, taker_at: Vector3, aim: Vector3, taker_id: int, r: GSWeaponDropRules) -> void: # perf-lint: allow untyped_array a drop's state is spawn()'s own shape
	r = r if r != null else rules
	if not taker_at.is_finite():
		var _lain := spawn(state, lay, Vector3.UP * 1.5, taker_id, r)
		return
	var dir := aim.normalized() if aim.length() > 0.001 else Vector3.ZERO
	var moving: Vector3 = velocity_of.call(taker_id) if velocity_of.is_valid() else Vector3.ZERO # perf-lint: allow dynamic_call once per use-key swap
	var _back := spawn(state, taker_at + Vector3.DOWN * r.swap_drop_below, moving + dir * r.swap_toss, taker_id, r, dir)


## Removes every drop (a new round); each says it is gone.
func clear() -> void:
	for id: int in _entries.keys():
		_remove(id, 0)


## Ages, settles and expires the drops. Call every physics frame (the node does when added to a tree).
# native-twin: GSSimWeaponTicks.drops
func tick(delta: float) -> void:
	if _ticks != null:
		_ticks.drops(self, delta)


## Whether [method GSWeaponDropRules.problems] finds the rules invalid: said as an error, and nothing ticks.
# hot-script: rules asked only when a strict rule is out of range or the game has its own problems()
func _refused() -> bool:
	var bad := rules.problems()
	if not bad.is_empty():
		GSLog.error(CHANNEL, "drop rules invalid; tick skipped", {"problems": "; ".join(bad)})  # perf-lint: allow alloc only while the rules are invalid
	return not bad.is_empty()


## Authority: wakes every resting drop whose support is gone or moved, so it falls onto what is there now. [method tick]
## runs it twice a second (a game removing level geometry may call it at once); a drop losing its support
## [member GSWeaponDropRules.refall_max] times is put down on the floor under it instead. Returns how many it woke.
func check_support() -> int:
	return GSSimWeaponTicks.check_support(self)


## Everything lying, for a joiner: [code]{id, state, at, rest}[/code] each.
func snapshot() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	_sync_times()
	for id: int in _entries:
		var e: Dictionary = _entries[id]
		out.append({"id": id, "state": e["state"], "at": (e["body"] as Node3D).global_transform, "rest": e["rest"], "team": e["team"], "life": maxf(float(e["life"]) - float(e["age"]), 0.0) if float(e["life"]) > 0.0 else 0.0})
	return out


## Client side: the authority dropped a weapon.
func mirror_drop(drop_id: int, state: Dictionary, at: Transform3D, velocity: Vector3, life: float = 0.0, rest: bool = false, team: int = 0) -> void:
	if _entries.has(drop_id):
		# Seen already: this is the authority re-announcing it after a push or an ammunition change.
		mirror_ammo(drop_id, state)
		if not rest:
			mirror_pushed(drop_id, at, velocity, Vector3.ZERO)
		return
	_make(drop_id, state, at, velocity, 0, life, 0.0, team)
	if rest:
		mirror_settled(drop_id, at)


func mirror_removed(drop_id: int) -> void:
	_remove(drop_id, -1, false)


func describe() -> Dictionary:
	return {"count": _entries.size(), "authority": is_authority, "rules": rules.describe()}


func _make(id: int, state: Dictionary, at: Transform3D, velocity: Vector3, owner_id: int, life: float, delay: float, team: int = 0) -> void:
	var weapon := StringName(state["id"])
	var body: RigidBody3D = null
	var size := DEFAULT_SIZE
	var parked: Array = _parked.get(weapon, [])
	while not parked.is_empty() and body == null:
		var spare: Array = parked.pop_back()
		if spare[0].get_meta(&"draws", false) != draws:
			(spare[0] as Node).free()
			continue
		body = spare[0]
		size = spare[1]
	if body != null:
		_configure(body)
		add_child(body)
		body.global_transform = at
		body.freeze = false
		body.sleeping = false
	else:
		var built := _build(weapon, at)
		body = built[0]
		size = built[1]
	body.name = "Drop%d" % id
	body.continuous_cd = rules.ccd_speed <= 0.0 or velocity.length() >= rules.ccd_speed
	body.linear_velocity = velocity
	body.angular_velocity = Vector3(rng.randf_range(-2.0, 2.0), rng.randf_range(-1.0, 1.0), rng.randf_range(-2.0, 2.0)) if is_authority else Vector3.ZERO
	_order += 1
	_entries[id] = {"body": body, "state": state, "age": 0.0, "life": life, "delay": delay,
		"still": 0.0, "rest": false, "size": size, "owner": owner_id, "order": _order, "team": team, "touched": _clock,
		"origin": at.origin, "last": at.origin}
	if _rays != null: _rays.add(id, body, _centre(body), _half_extents(body))
	if _rows != null: _add_row(_rows, id)
	_revision += 1
	_contents_revision += 1
	GSLog.debug(CHANNEL, "weapon dropped", {"id": id, "weapon": String(state.get("id", &""))})


func _exit_tree() -> void:
	for weapon: StringName in _parked:
		for spare: Array in _parked[weapon]:
			if is_instance_valid(spare[0]):
				(spare[0] as Node).free()
	_parked.clear()


## One cleanup pass (server): removes every drop past its lifetime, then the [member GSWeaponDropRules.evict] picks until the cap holds.
## [method tick] runs it every [member GSWeaponDropRules.scan_interval]; a game may call it too. Returns how many it removed.
func scan() -> int:
	return GSSimWeaponTicks.scan(self)


func _enforce_cap(cap: int, keep: int = 0) -> int:
	return GSSimWeaponTicks.enforce_cap(self, cap, keep)


func _remove(id: int, taker_id: int, tell: bool = true) -> void:
	GSSimWeaponTicks.remove_drop(self, id, taker_id, tell)
