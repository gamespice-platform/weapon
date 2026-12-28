class_name GSWeaponHitscan
extends GSWeaponBehaviour

## A weapon whose damage arrives the instant it is used: a rifle, a pistol, a shotgun, a railgun.
## Produces [GSShot]s for GameSpice Combat to resolve against a world rewound to the tick the
## trigger was pulled on; applies nothing itself. Reads a [GSWeaponBallistics] from
## [member GSWeaponDef.tuning], or from [member GSWeaponDef.params] under the same key names.

## Degrees of bloom currently piled up. Kept in [member state] so it survives the wire
## and a rollback; a bloom held in a plain member desynchronises on the first correction
## and the only symptom is a weapon that is more accurate on one machine than the other.
const _BLOOM := &"bloom"

## The smoothed movement multiplier of [GSWeaponSpreadRules], and the cone last computed.
const _FACTOR := &"spread_factor"
const _NOW := &"spread_now"
## Ticks since the last use, and the smoothed motion (0 still, 1 at the reference speed) that settles.
const _SINCE := &"since_use"
const _MOTION := &"motion"
const _NEVER := 1 << 20

var _class_key: String = ""
var _class_id: StringName = &""
var _class_key_set: bool = false
var _class: String = ""
## The class presets of [member _class] that every cone and settle reads, set with it in [method _class_of]:
## [constant GSWeaponAccuracyClass.PRESETS] is a constant, so they hold until the class changes. A ballistics field of 0
## or more still wins over its preset and is read each time, as [method GSWeaponBallistics.accuracy] does.
var _pre_hip: float = 0.0
var _pre_slide: float = 1.0
var _pre_sprint: float = 1.0
var _pre_flinch: float = 0.0
var _pre_crouch: float = 1.0
var _pre_aim: float = 1.0
var _pre_delay: float = 0.0
var _pre_settle: float = 0.0
var _pre_recoil_aim: float = 1.0
var _pre_recoil_crouch: float = 1.0
var _pre_recoil_move: float = 1.0
## The cone the last context tick or use computed, for display; -1 before any.
var _shown: float = -1.0
## Set by [method rest_tick]: the skipped ticks did not compute the cone, [method spread_now] does it when asked.
var _shown_stale: bool = false
var _settled: GSWeaponContext = null


const _Rows := preload("gs_weapon_hitscan_native_rows.gd")
const _Renew := preload("gs_weapon_hitscan_renew.gd")

# One native twin per behaviour, with the numbers it was last given and what they were made from: the ballistics
# (object and accuracy_revision), the definition's tick fields, the class and the running rate for the tuning row; the
# rules (object and revision), the crosshair setting and the rate for the frame. Any change re-sends that row.
var _native: Object = null
var _native_b: GSWeaponBallistics = null
var _native_b_rev: int = -1
var _native_def: GSWeaponDef = null
var _native_interval: int = 0
var _native_authored: int = 0
var _native_class: String = ""
var _native_rate: int = 0
var _native_framed: bool = false
var _native_rules: GSWeaponSpreadRules = null
var _native_rules_rev: int = -1
var _native_cone: bool = false
var _native_frame_rate: int = 0
# The field agreements _tick_gate_holds relies on, decided when the native twin last brought its rows up to date.
var _gate_ok: bool = false
var _gate_def_rev: int = -1
var _gate_class_gen: int = -1
var _class_gen: int = 0
var _native_row := PackedFloat64Array([0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0])
var _plain := -1  # 1 stock script, 0 subclass, -1 unknown (see _plain_hitscan)


func _ballistics() -> GSWeaponBallistics:
	if def != null and def.tuning is GSWeaponBallistics:
		return def.tuning
	return null


func _tick(ctx: GSWeaponContext) -> void:
	var b := _ballistics()
	if b == null:
		return
	if _loan != null:
		_recall()
	if _shown_stale and ctx == null:
		_refresh_shown(b)
	if _native_made():
		# gs-sim brings its rows up to date, reads the posture from the context and keeps the cone.
		_native.call(&"advance", self, b, _rules_object(), ctx)  # perf-lint: allow dynamic_call optional native class, one call per tick


## Whether the native twin can run this context tick, its rows brought up to date first: GameSpice Sim loaded, and the
## tuning and frame rows accepted. When each row is re-sent: docs/native-tick.md#when-the-rows-are-re-sent.
func _native_ready(b: GSWeaponBallistics, rules_object: GSWeaponSpreadRules, cone: bool) -> bool:
	return _native_made() and bool(_native.call(&"ready", self, b, rules_object, cone))


func _native_made() -> bool:
	if _native == null:
		_native = GSNativeHooks.make(&"GSSimWeaponSpread", "weapons have no bloom, cone growth or recoil")
	return _native != null


## This context as the native posture row, written into the one row the behaviour keeps.
func _native_posture(ctx: GSWeaponContext) -> PackedFloat64Array:
	return _Rows.posture_into(ctx, _native_row)


## A crosshair gets the cone the last tick computed, so it cannot disagree with the shot.
func spread_now() -> float:
	if _loan != null: _recall()
	if _shown_stale:
		var b := _ballistics()
		if b != null:
			_refresh_shown(b)
	return _shown if _shown >= 0.0 else float(state.get(_NOW, 0.0))


## The cone the skipped rest ticks would have computed: the settled posture over today's state, rules and tuning.
# native-twin: GSSimWeaponSpread.spread
func _refresh_shown(b: GSWeaponBallistics) -> void:
	_shown_stale = false
	if _native_spread_ready(b):
		_shown = _native.call(&"spread", state, _native_posture(_settled_ctx()))  # perf-lint: allow dynamic_call optional native class, one call per tick


## A carrier that stands still on the ground, unhurt and not aiming: what [member GSWeaponArsenal.idle_still] stands for.
func _settled_ctx() -> GSWeaponContext:
	if _settled == null:
		_settled = GSWeaponContext.new()
	return _settled


## Nothing to recover (no bloom shedding, no motion settling, no spread factor moving) and a settled carrier: the
## tick would change only the ticks since the last use, which this counts, so the rest is skipped. A kept crosshair
## cone never rests (gs-sim ticks it); see docs/native-tick.md#the-rest-tick.
func rest_tick(still: Callable) -> bool:
	var ready := rest_ready()
	if ready == REST_FREE:
		return true
	if ready < REST_IF_STILL or not bool(still.call()):
		return false
	rest_take(ready)
	return true


## [method rest_tick] before it asks the carrier (changes nothing): [constant GSWeaponBehaviour.REST_FREE] with no
## ballistics, [constant GSWeaponBehaviour.REST_NO] with something to recover, else REST_IF_STILL.
func rest_ready() -> int:
	var b := _ballistics()
	if b == null:
		return REST_FREE
	if state.has(_MOTION) or (b.bloom > 0.0 and float(state.get(_BLOOM, 0.0)) > 0.0):
		return REST_NO
	var rules_object := _rules_object()
	if rules_object != null and bool(arsenal.get(&"crosshair_cone")):  # perf-lint: allow dynamic_call moved from rest_tick, once per rest tick
		return REST_NO
	if rules_object != null and rules_object.enabled:
		if not state.has(_FACTOR) or float(state[_FACTOR]) != rules_object.target_factor(_settled_ctx()):
			return REST_NO
	return REST_IF_STILL


## The rest tick [method rest_ready] allowed as [param ready], the carrier found still: counts it, keeps the shown cone.
func rest_take(_ready: int) -> void:
	state[_SINCE] = mini(int(state.get(_SINCE, _NEVER)) + 1, _NEVER)
	_shown_stale = true


## [method GSWeaponBehaviour.idle_row] on the native twin: [method rest_tick] and [method _tick] with the row's posture,
## bit for bit, in one call. Declines (nothing changed) without GameSpice Sim, a refused row, a twin built before
## `idle`.
func idle_row(row: PackedFloat64Array, rest: bool) -> int:
	var b := _ballistics()
	if b == null:
		return IDLE_ROW_DECLINED
	var rules_object := _rules_object()
	var cone := rules_object != null and bool(arsenal.get(&"crosshair_cone"))
	return _native_idle_call(row, rest, cone) if _native_ready(b, rules_object, cone) else IDLE_ROW_DECLINED


## [method idle_row] with the arsenal's rules, crosshair and rate handed in. When all the native rows were made from is
## provably unchanged (def, ballistics and rules at the same revision, tick fields, class key, crosshair, rate),
## [method _native_ready] would send nothing, so the native call runs at once; else, or at idle_gate 0, [method idle_row].
func idle_row_framed(row: PackedFloat64Array, rest: bool, rules: GSWeaponSpreadRules, crosshair: bool, rate: int) -> int:
	var cone := crosshair and rules != null
	if idle_gate == 0 or not _tick_gate_holds(rules, cone, rate):
		return idle_row(row, rest)
	return _native_idle_call(row, rest, cone)


## Every member back to its initial value, stock script only (API 56, [method GSWeaponBehaviour.renew]; see [code]gs_weapon_hitscan_renew.gd[/code]).
func _renew() -> bool:
	return _Renew.renew(self)


## Whether this behaviour is the stock hitscan itself, not a subclass: only then is [method tick] the one gated above.
func _plain_hitscan() -> bool:
	return _plain == 1 if _plain >= 0 else _Renew.plain(self)


## The native rows hold for the arsenal's [param rules], [param cone] and [param rate] (the idle gate's test without its
## idle check): same def, ballistics and revision, tick fields, class key, rules and revision, crosshair and rate, so
## [method _native_ready] would send nothing.
func _tick_gate_holds(rules: GSWeaponSpreadRules, cone: bool, rate: int) -> bool:
	# _gate_ok holds the per-field agreements from _native_ready; a write to any of those fields moves
	# def._gate_revision, the ballistics' accuracy_revision or _class_gen, so these few compares say the same.
	if not _gate_ok or def != _native_def or rate != _native_rate:
		return false
	if def._gate_revision != _gate_def_rev or _native_b.accuracy_revision[0] != _native_b_rev or _class_gen != _gate_class_gen:
		return false
	if rules != _native_rules or cone != _native_cone:
		return false
	return rules == null or rules.revision[0] == _native_rules_rev


func _native_idle_call(row: PackedFloat64Array, rest: bool, cone: bool) -> int:
	# A cone kept for a crosshair never rests.
	var shown: float = _native.call(&"idle", state, row, rest and not cone)
	if shown == -1.0:
		return IDLE_ROW_DECLINED
	idle_native_took(shown)
	return IDLE_ROW_RESTED if shown == -2.0 else IDLE_ROW_TICKED


## The twin [method idle_row_framed] would call straight away (the gate holding), else null.
## A subclass may override the tick, so only the stock hitscan joins a batch.
func idle_native(rules: GSWeaponSpreadRules, crosshair: bool, rate: int) -> Object:
	if idle_gate == 0 or not _tick_gate_holds(rules, crosshair and rules != null, rate):
		return null
	return _native if _plain_hitscan() else null


func idle_native_took(shown: float) -> void:
	if shown == -2.0:
		_shown_stale = true
		return
	_shown_stale = false
	_shown = shown


## Needs a context while enabled spread rules follow the carrier, a crosshair follows an idle player
## ([member GSWeaponArsenal.crosshair_cone]) or the cone settles, unless the arsenal has an
## [member GSWeaponArsenal.idle_posture] to stand in for it.
func tick_needs_context() -> bool:
	# A provided posture answers every want below, so a server (which sets one) skips the arsenal reads.
	if _posture_provided():
		return super.tick_needs_context()
	var wants := float(state.get(_MOTION, 0.0)) > 0.0
	if not wants:
		var rules_object := _rules_object()
		wants = rules_object != null and (rules_object.enabled or bool(arsenal.get(&"crosshair_cone")))
	return wants or super.tick_needs_context()


## With a posture provided every want of [method tick_needs_context] is answered, so this skips straight to the base.
func tick_needs_context_posed() -> bool:
	return super.tick_needs_context()


func _posture_provided() -> bool:
	return arsenal != null and (arsenal.get(&"idle_posture") as Callable).is_valid()


## The accuracy class of this weapon (see [GSWeaponAccuracyClass]).
func accuracy_class() -> String:
	return _class_of(_ballistics())


# Takes the ballistics the caller already holds: a tick asks for the class up to three times.
func _class_of(b: GSWeaponBallistics) -> String:
	var explicit := b.accuracy_class if b != null else ""
	var id: StringName = def.id if def != null else &""
	# Compared field by field, not as one formatted key: every spread read asks this, every tick.
	if _class_key_set and explicit == _class_key and id == _class_id:
		return _class
	_class_key_set = true
	_class_gen += 1; _Epoch.value += 1
	_class_key = explicit
	_class_id = id
	_class = GSWeaponAccuracyClass.resolve(explicit, def.tags if def != null else [], id)
	_pre_hip = GSWeaponAccuracyClass.preset(_class, "spread_hip")
	_pre_slide = GSWeaponAccuracyClass.preset(_class, "spread_slide")
	_pre_sprint = GSWeaponAccuracyClass.preset(_class, "spread_sprint")
	_pre_flinch = GSWeaponAccuracyClass.preset(_class, "spread_flinch")
	_pre_crouch = GSWeaponAccuracyClass.preset(_class, "bloom_crouch")
	_pre_aim = GSWeaponAccuracyClass.preset(_class, "spread_aim")
	_pre_delay = GSWeaponAccuracyClass.preset(_class, "bloom_delay")
	_pre_settle = GSWeaponAccuracyClass.preset(_class, "settle")
	_pre_recoil_aim = GSWeaponAccuracyClass.preset(_class, "recoil_aim")
	_pre_recoil_crouch = GSWeaponAccuracyClass.preset(_class, "recoil_crouch")
	_pre_recoil_move = GSWeaponAccuracyClass.preset(_class, "recoil_move")
	return _class


## Running ticks after a use before bloom sheds: the class or own delay, never inside the use interval.
func bloom_delay_ticks() -> int:
	return _bloom_delay_of(_ballistics())


func _bloom_delay_of(b: GSWeaponBallistics) -> int:
	var own := _class_ticks_of(b, b.bloom_delay_ticks, "bloom_delay") if b != null else 0
	var interval := scaled_ticks(def.use_interval_ticks) if def != null else 0
	return maxi(own, interval + 1)


func _class_ticks(own: int, key: String) -> int:
	return _class_ticks_of(_ballistics(), own, key)


func _class_ticks_of(b: GSWeaponBallistics, own: int, key: String) -> int:
	if own >= 0:
		return scaled_ticks(own)
	var rate := running_tick_rate()
	if rate <= 0:
		rate = def.authored_tick_rate if def != null and def.authored_tick_rate > 0 else 64
	return roundi(GSWeaponAccuracyClass.preset(_class_of(b), key) * float(rate))


func _rules_object() -> GSWeaponSpreadRules:
	return arsenal.get(&"spread_rules") as GSWeaponSpreadRules if arsenal != null else null


## The weapon's own recoil multiplier for this posture (aim, crouch, moving or airborne).
func recoil_posture(b: GSWeaponBallistics, ctx: GSWeaponContext) -> float:
	# b.accuracy(key, class) without its by-name lookups: the field when 0 or more, else
	# the class preset _class_of keeps (every shot asks this). The class is accuracy_class()'s, of the weapon's own ballistics.
	_class_of(_ballistics())
	var f := 1.0
	if ctx.aiming:
		f *= b.recoil_aim if b.recoil_aim >= 0.0 else _pre_recoil_aim
	if ctx.crouched:
		f *= (b.recoil_crouch if b.recoil_crouch >= 0.0 else _pre_recoil_crouch) * b.recoil_braced
	if ctx.airborne or ctx.speed >= 0.5:
		f *= b.recoil_move if b.recoil_move >= 0.0 else _pre_recoil_move
	return f


## Whether this use may ask gs-sim for its cones: the native rows up to date for the arsenal's
## rules, crosshair and rate (the gate's cached proof when it holds, else [method _native_ready], which sends what moved).
func _native_spread_ready(b: GSWeaponBallistics) -> bool:
	if arsenal is GSWeaponArsenal:
		var a := arsenal as GSWeaponArsenal
		var cone := a.crosshair_cone and a.spread_rules != null
		if idle_gate != 0 and b == _native_b and _tick_gate_holds(a.spread_rules, cone, a.tick_rate):
			return true
	var rules_object := _rules_object()
	return _native_ready(b, rules_object, rules_object != null and bool(arsenal.get(&"crosshair_cone")))


func _use(ctx: GSWeaponContext) -> GSWeaponOutcome:
	var out := GSWeaponOutcome.of(GSWeaponOutcome.KIND_SHOT)
	if _native_use == null:
		return out
	var b := _ballistics()
	var cones: Object = null
	if b != null:
		_class_of(b)
		if _native_spread_ready(b):
			cones = _native
	_native_use.hitscan(self, ctx, out, GSShot.new(), b, cones)  # perf-lint: allow dynamic_call optional native class, one call per use
	return out


func describe() -> Dictionary:
	var d := super.describe()
	d["bloom"] = float(state.get(_BLOOM, 0.0))
	return d
