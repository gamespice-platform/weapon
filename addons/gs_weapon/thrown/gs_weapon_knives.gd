class_name GSWeaponKnives
extends GSSimWeaponKnivesNode
## Thrown knives: the server flies each on the tick, hurts the first body, sticks it in a body it kills, bounces it off the
## world and returns it to whoever walks over it; clients mirror the events ([GSWeaponKnifeWire]). A game owns one as a child:
## [method input] before players simulate, [method tick] after, forward [signal changed]. Charge and boomerang: docs/knives.md.

# Players are duck-typed: arsenal (GSWeaponArsenal), is_alive(), muzzle_position(), controller.state.position/.velocity.

## Server: a knife was thrown, bounced, came to rest, stuck or was taken (GONE, [param victim] the taker).
signal changed(id: int, owner: int, phase: int, victim: int, at: Vector3, motion: Vector3)

const Native := preload("../core/gs_weapon_native.gd")

enum Phase { FLY, REST, STUCK, GONE }

## The defaults of [member rules]; copy it ([code].duplicate()[/code]) for a game's own dictionary.
const DEFAULT_RULES := {
	"enabled": true, "speed": 40.0, "pickup": 1.0, "damage": 10000.0,
	"charge": false, "charge_sec": 1.0, "charge_min": 0.35,
	"boomerang_distance": 18.0, "boomerang_radius": 5.0, "boomerang_speed": 0.0,
	"boomerang_to_thrower": false, "boomerang_left": false, "boomerang_catch": 1.5,
	"boomerang_empty_hand": true,
}
## cvar suffix after the game's prefix -> the rule key it sets, and what it means.
const CVAR_SPECS := GSWeaponKnifeCvars.SPECS
## Set true in a fitted def's params (an attachment's params_set) to make that knife a boomerang.
const PARAM_BOOMERANG := "boomerang"
## More than this and the oldest goes back to its owner; so does one left lying long.
const MAX_KNIVES := 32
## How long a client looks for the ragdoll part a knife is in.
const SEEK_SECONDS := 0.6


class Knife extends RefCounted:
	var id: int = 0
	var owner: int = 0
	var phase: int = Phase.FLY
	var victim: int = 0
	var at: Vector3 = Vector3.ZERO
	var velocity: Vector3 = Vector3.ZERO
	## Which way the blade points: along the flight, into the body, or along the floor.
	var facing: Vector3 = Vector3.FORWARD
	var age: int = 0
	var bounces: int = 0
	var holder: Node3D = null
	var part: Node3D = null
	var part_local: Transform3D = Transform3D.IDENTITY
	var seek: float = 0.0
	var spun: float = 0.0
	var bled: bool = false
	## Client: drawn where it will stay, at this pose, so it is not placed again until one of them changes.
	var settled: bool = false
	var drawn_phase: int = Phase.FLY
	var drawn_at: Vector3 = Vector3.ZERO
	var drawn_facing: Vector3 = Vector3.ZERO
	## The speed it left the hand at, and the drop state (fitting) it goes back into an arsenal with.
	var speed: float = 0.0
	var state: Dictionary = {}
	## Boomerang: no gravity while it glides; the velocity turns about turn's axis at its length (rad/s).
	var boomerang: bool = false
	var glide: bool = false
	var turn: Vector3 = Vector3.ZERO
	var origin: Vector3 = Vector3.ZERO
	## The out-circle-back path: unit forward and side, metres out, turn radius and angle, metres flown so far, total length, leg.
	var path_dir: Vector3 = Vector3.ZERO
	var path_side: Vector3 = Vector3.ZERO
	var path_out: float = 0.0
	var path_radius: float = 0.0
	var path_angle: float = PI
	var path_flown: float = 0.0
	var path_len: float = 0.0
	var leg: int = 0
	var homing: bool = false
	## Stuck in a living body: it rides at offset from the victim's feet.
	var riding: bool = false
	var offset: Vector3 = Vector3.ZERO


## `enabled`, `speed` (m/s), `pickup` (m, 0 off) and `damage`; [method bind_cvars] ties them to cvars.
var rules: Dictionary = DEFAULT_RULES.duplicate()
## The weapon id a throw takes out of the hand, gives back, and the damage is credited to.
var weapon_id: StringName = &"knife"
var is_authority: bool = true
var draws: bool = false
var tick_rate: int = 64
var combat: GSCombatManager = null
## Callables from the game: id -> player or null, and the ids of everybody playing.
var player_for: Callable = Callable()
var player_ids: Callable = Callable()
## Optional: (PackedVector3Array of knives lying still, reach in metres) -> a sorted PackedInt64Array of everybody alive who may be
## within reach of one, or null for no answer. Asked once a tick; everybody is still tested, so it may name too many, never too few.
var near_ids: Callable = Callable()
## Client: the ragdolls to stick a knife into, and the blood layer; [method bind_view] sets them.
var ragdolls: Node = null
var blood: Node = null
var look_of: Callable = Callable()
## Server: a gliding knife's state is re-sent this often, since homing is not extrapolated (0 never).
var glide_sync_ticks: int = 8

## gs-sim's GSSimKnives (API 199) flies, bounces, hands over and draws every knife, in one call a tick and one a frame.
## Null without it, and then nobody can throw.
var _native: Object = Native.make(&"GSSimKnives", &"tick", 199)

var _knives: Dictionary = {}
var _next_id: int = 1
var _aim_held: Dictionary = {}
## Player id -> ticks the throw has been held for, while winding up.
var _charge: Dictionary = {}
var _tick: int = 0
var _throw_power: float = 1.0
var _model_box: AABB = AABB()
## Server: thrower id -> the Boomerang knife id they wait for bare-handed (rule `boomerang_empty_hand`).
var _empty_for: Dictionary = {}


## Registers the rules as cvars named [param prefix] + [constant CVAR_SPECS] through [param add] (a
## server module's add_cvar, shaped [code](name, default, description, flags) -> cvar[/code]); each
## change lands in [param rules_dict]. Returns the cvars.
static func bind_cvars(rules_dict: Dictionary, add: Callable, prefix: String, flags: int = 0) -> Array:
	return GSWeaponKnifeCvars.bind(rules_dict, add, prefix, flags)


func count() -> int:
	return _knives.size()


func get_knife(id: int) -> Knife:
	return _knives.get(id, null)


func entries() -> Array:
	return _knives.values()


## The throw power for [param held_seconds] of winding up under [param rules_dict]: 1 without `charge`.
static func power_fraction(rules_dict: Dictionary, held_seconds: float) -> float:
	if not bool(rules_dict.get("charge", false)):
		return 1.0
	return lerpf(float(rules_dict.get("charge_min", 0.35)), 1.0, fill_fraction(rules_dict, held_seconds))


## How full the power meter is (0..1) after [param held_seconds]; full at once when `charge_sec` is 0.
static func fill_fraction(rules_dict: Dictionary, held_seconds: float) -> float:
	var sec := float(rules_dict.get("charge_sec", 1.0))
	return 1.0 if sec <= 0.0 else clampf(held_seconds / sec, 0.0, 1.0)


## Whether [param def] (a fitted def) throws as a boomerang; the param may be keyed by String or StringName.
static func is_boomerang(def: GSWeaponDef) -> bool:
	return def != null and bool(def.params.get(PARAM_BOOMERANG, def.params.get(StringName(PARAM_BOOMERANG), false)))


## Server: how full [param id]'s throw meter is (0..1), or -1 when they are not winding up.
func charge_of(id: int) -> float:
	return GSSimKnives.charge_of(self, id)


## Server, before the player simulates: the aim key's rising edge with the knife in hand throws it, or with
## `charge` starts winding up and the release throws. The button is cleared on [param fire] while it is the knife's.
# native-twin: GSSimKnives.command
func input(id: int, player, fire: GSWeaponCommand) -> void:
	if _native != null and fire != null and player != null:
		_native.command(self, id, player, fire)


## Server: a knife leaves [param from] along [param aim] at the rule's speed times [param power] plus [param carried].
## [param state] is the arsenal's drop state, put back on whoever gets it. Returns its id.
func throw(owner: int, from: Vector3, aim: Vector3, carried: Vector3 = Vector3.ZERO, power: float = 1.0, boomerang: bool = false, state: Dictionary = {}) -> int:
	return _native.launch(self, owner, from, aim, carried, power, boomerang, state) if _native != null else 0


## Where the boomerang is after [param s] metres of its path, and the unit direction it points there.
# native-twin: GSSimKnives.path_point
func _path_point(k: Knife, s: float) -> Array:
	return _native.call(&"path_point", k, s) if _native != null else [k.origin, k.path_dir]  # perf-lint: allow dynamic_call optional native class, not called per tick


## Whether knife [param id] is gliding (no gravity), and the turn it glides with: for the wire.
func glides(id: int) -> bool:
	var k: Knife = _knives.get(id, null)
	return k != null and k.glide


func turn_of(id: int) -> Vector3:
	var k: Knife = _knives.get(id, null)
	return k.turn if k != null and k.glide else Vector3.ZERO


## Server, every tick after the players moved.
# native-twin: GSSimKnives.tick
func tick(current_tick: int, delta: float) -> void:
	if not is_authority or _native == null:
		return
	_tick = current_tick
	_native.call(&"tick", self, delta)  # perf-lint: allow dynamic_call optional native class, once a tick


## Takes [param k] out of the world; [param returning] gives it to [param to] when alive and without one.
func _finish(k: Knife, to: int, returning: bool) -> void:
	if _native != null:
		_native.finish(self, k, to, returning)


## Client: one knife event from the server. [param motion] is the velocity in flight, else the blade's facing;
## [param glide] and [param turn] are [method glides] and [method turn_of] on the server.
func mirror(id: int, owner: int, phase: int, victim: int, at: Vector3, motion: Vector3, glide: bool = false, turn: Vector3 = Vector3.ZERO) -> void:
	if is_authority:
		return
	var k: Knife = _knives.get(id, null)
	if phase == Phase.GONE:
		if k != null:
			_drop_view(k)
			var _gone := _knives.erase(id)
		return
	if k == null:
		k = Knife.new()
		k.id = id
		_knives[id] = k
	var was := k.phase
	k.owner = owner
	k.phase = phase
	k.victim = victim
	k.at = at
	k.velocity = motion if phase == Phase.FLY else Vector3.ZERO
	k.glide = glide and phase == Phase.FLY
	k.turn = turn if k.glide else Vector3.ZERO
	if motion.length() > 0.01:
		k.facing = motion.normalized()
	if phase == Phase.FLY and k.bounces == 0 and was == Phase.FLY and k.age > 0 and not glide:
		k.bounces = 1
	if phase != Phase.STUCK:
		return
	var rider = _rider(victim)
	if was != Phase.STUCK or k.holder == null or (k.riding and rider == null):
		k.seek = SEEK_SECONDS
		k.part = null
	k.riding = rider != null
	if k.riding:
		k.offset = at - (rider.controller.state.position as Vector3)


func _rider(id: int):
	var p = player_for.call(id) if player_for.is_valid() and id != 0 else null
	return p if p != null and p.is_alive() else null


## Client: where the ragdolls and the blood are. Cheap; called every frame.
func bind_view(ragdoll_layer: Node, blood_layer: Node) -> void:
	ragdolls = ragdoll_layer
	blood = blood_layer


## Releases the model and its wound mark when the knife is gone.
func _drop_view(k: Knife) -> void:
	if _native != null:
		_native.drop_view(k)


## Everything gone at once, for a map change or a round reset; owners get theirs back on the server.
func clear() -> void:
	for k: Knife in _knives.values():
		if is_authority:
			_finish(k, k.owner, true)
		else:
			_drop_view(k)
	_knives.clear()
	_aim_held.clear()
	_charge.clear()
	_empty_for.clear()
