extends GSWeaponDrops

## A drops layer that walks in script while [code]GSSimDropClock[/code] walks the same bodies beside it. The script acts;
## each write reaches the rows as in a game, and every answer the two give is compared. Physics cannot part them.

var apart: Array[String] = []           ## The first answers that differed.
var walked: int = 0                     ## Ticks the native clock walked.
var seen: Dictionary[String, int] = {}  ## How often each kind of answer was compared.

var _delta: float = 0.0
var _notes: Array[int] = []
var _depth: int = 0
var _slow_ccd: Array[int] = []
var _falls: Array[int] = []


func compare(what: String, native: Variant, script: Variant) -> void:
	seen[what] = seen.get(what, 0) + 1
	if native != script and apart.size() < 6:
		apart.append("tick %d %s: native %s, script %s" % [walked, what, native, script])


func tick(delta: float) -> void:
	_delta = delta
	_slow_ccd.clear()
	for id: int in _entries:
		if not bool(_entries[id]["rest"]) and not (_entries[id]["body"] as RigidBody3D).continuous_cd:
			_slow_ccd.append(id)
	super.tick(delta)


func _act_on(acts: PackedInt64Array) -> void:
	walked += 1
	_rows_sweep = false
	for id: int in _slow_ccd:
		var body: RigidBody3D = _entries[id]["body"]
		var native_ccd := body.continuous_cd
		body.continuous_cd = false
		var size: Vector3 = _entries[id]["size"]
		var fast := body.linear_velocity.length() * _delta > minf(minf(size.x, size.y), size.z) * 0.5
		compare("ccd", native_ccd, fast)
	_notes.clear()
	_depth = 0
	_walk(_delta)
	compare("acts", Array(acts), Array(_notes))
	for i in range(1, acts.size(), 2):
		seen["act %d" % acts[i]] = seen.get("act %d" % acts[i], 0) + 1
	compare("active", _rows.active(), _entries.values().filter(func(e: Dictionary) -> bool: return not e["rest"]).size())
	for id: int in _entries:
		var e: Dictionary = _entries[id]
		var times := PackedFloat64Array([e["age"], e["life"], e["delay"], e["still"], e.get("moving", 0.0), e["touched"],
			1.0 if bool(e["rest"]) else 0.0, e.get("ground_in", -1)])
		compare("times of %d" % id if _rows.times_of(id) != times else "times", _rows.times_of(id), times)
		compare("last", _rows.last_of(id), e["last"])


## Writes down what the script's walk did to a drop, once: [method _rest] inside a rescue is part of the rescue.
func _note(id: int, act: int) -> void:
	if _depth == 0 and (_notes.is_empty() or _notes[-2] != id):
		_notes.append_array([id, act])


func _rescue(id: int, e: Dictionary, body: RigidBody3D) -> bool:
	_depth += 1
	var moved := super._rescue(id, e, body)
	_depth -= 1
	if moved:
		_note(id, _ACT_RESCUE)
	return moved


func _topple(e: Dictionary, body: RigidBody3D) -> bool:
	var id: int = _entries.find_key(e)
	_note(id, _ACT_SETTLE)
	var fell := super._topple(e, body)
	if fell:
		_rows.nudged(id)
	return fell


func _rest_grounded(id: int, e: Dictionary, body: RigidBody3D) -> void:
	_note(id, _ACT_GROUND)
	super._rest_grounded(id, e, body)


func _remove(id: int, taker: int, announce: bool = true) -> void:
	_note(id, _ACT_LOST)
	super._remove(id, taker, announce)


func _ground(id: int, e: Dictionary, body: RigidBody3D) -> void:
	_note(id, _ACT_LAND)
	if _rows == null:
		super._ground(id, e, body)
		return
	var start := body.global_transform
	var put: Array = _rows.ground(body, Transform3D(_laid_flat(e, body.global_basis), start.origin), RESCUE_DEPTH, SUPPORT_GAP)
	super._ground(id, e, body)
	if e.has("floorless"):
		_rows.floorless(id)
		compare("floorless", int(put[0]), _PUT_FLOORLESS)
	else:
		compare("landing", put[1] if int(put[0]) == _PUT_MOVE else start, body.global_transform)


func check_support() -> int:
	if _rows == null:
		return super.check_support()
	var native := Array(_rows.unsupported(SUPPORT_GAP))
	_falls.clear()
	var woke := super.check_support()
	compare("unsupported", native, Array(_falls))
	if not native.is_empty():
		seen["fell again"] = seen.get("fell again", 0) + native.size()
	return woke


func _fall_again(id: int) -> bool:
	_falls.append(id)
	return super._fall_again(id)


func _expired() -> PackedInt64Array:
	if _rows == null:
		return super._expired()
	var native := super._expired()
	var rows := _rows
	_rows = null
	var script := super._expired()
	_rows = rows
	compare("expired", native, script)
	return script
