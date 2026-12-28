class_name GSGrenade
extends RefCounted

## One thrown grenade, stepped by the server a tick at a time: gravity, bounce, stick, fuse.
## Pure data in, data out, so a host flies it in its own world through the [code]trace[/code] callable.

const FRAG := &"frag"
const FLASH := &"flash"
const SMOKE := &"smoke"
const FIRE := &"incendiary"

static var _native: Object = GSNativeHooks.make(&"GSSimGrenade", "thrown grenades do not fly and go off at once")

var kind: StringName = FRAG
var position: Vector3 = Vector3.ZERO
var velocity: Vector3 = Vector3.ZERO
var fuse: int = 0
var owner_entity: int = 0
var spawn: GSWeaponSpawn = null
var stuck := false
var gravity: float = 9.8
var explode_on_impact := false
var sticks := false
var bounces := 0
var rules: GSGrenadeRules = null


## [param def] supplies the kind and flags; a spawn from GSWeaponThrown carries the fuse left after cooking.
static func from_spawn(s: GSWeaponSpawn, def: GSWeaponDef, p_rules: GSGrenadeRules = null) -> GSGrenade:
	var g := GSGrenade.new()
	g.spawn = s
	g.rules = p_rules if p_rules != null else GSGrenadeRules.new()
	g.kind = StringName(def.params.get(&"kind", FRAG))
	g.explode_on_impact = bool(def.params.get(&"explode_on_impact", false))
	g.sticks = bool(def.params.get(&"sticks", false))
	g.position = s.origin
	g.velocity = s.velocity
	g.fuse = s.fuse_ticks
	g.owner_entity = s.owner_entity
	g.gravity = 9.8 * s.gravity_scale
	return g


## True once it went off. [param trace] is `(from, to) -> {}` for clear air or `{position, normal}` for a hit.
# native-twin: GSSimGrenade.step
func step(trace: Callable, tick_rate: int) -> bool:
	return _native == null or bool(_native.step(self, trace, tick_rate))  # perf-lint: allow dynamic_call optional native class, one call per grenade and tick


## The velocity off a surface with [param normal]: [member GSGrenadeRules.bounce] of the speed into it comes back,
## [member GSGrenadeRules.friction] of the speed along it stays. A host flying grenades itself shares this.
static func bounce_velocity(v: Vector3, normal: Vector3, r: GSGrenadeRules) -> Vector3:
	var into := normal * v.dot(normal)
	return (v - into) * r.friction - into * r.bounce


## Whether a grenade that bounced [param count] times and now moves at [param v] should stop dead.
static func settles(v: Vector3, count: int, r: GSGrenadeRules) -> bool:
	return v.length() < r.rest_speed or (r.max_bounces >= 1.0 and count >= int(r.max_bounces))


## Velocity multiplier for [param dt] seconds of air drag at [member GSGrenadeRules.damping].
static func damp_factor(r: GSGrenadeRules, dt: float) -> float:
	return exp(-r.damping * dt)
