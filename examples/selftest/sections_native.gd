extends "sections_knives.gd"

## The rest streams through GameSpice Sim's spread tick: an arsenal fed idle rows, one batch, cooling rows or wide lanes
## must leave what one fed a full context tick leaves. Without GameSpice Sim every check passes as a skip, so the count
## stays fixed.


func _test_native_tick() -> void:
	_section("idle rows, batches, cooling rows and lanes leave what a full context tick leaves")
	if not ClassDB.class_exists(&"GSSimWeaponSpread"):
		var rows := _MODES.size() * 2 - 1 + _CONE_MODES.size()
		for i in range(rows * 2 + 2 + _batch_stream_checks() + _cooling_stream_checks() + _wide_stream_checks() + 1):
			_check(_waived(&"GSSimWeaponSpread"), "skip: GSSimWeaponSpread not loaded")
		_done()
		return
	_check_native_rest_streams()
	_check_native_row_streams()
	_check_native_batch_streams()
	_check_native_cooling_streams()
	_check_wide_streams()
	_check_recoil_posture()
	_done()


## The rest streams: the native tick and the script tick agree on one arsenal.
func _check_native_rest_streams() -> void:
	var all_same := true
	var detail := ""
	for mode: String in _MODES:
		var res := _rest_stream(mode)
		if not res["same"] or not res["spread_same"]:
			all_same = false
			detail = res["detail"]
	_check(all_same, "the rest streams agree with the native tick on one arsenal: outcomes, snapshots, state and cone", detail)


## The rest streams again, with that arsenal's idle ticks as one native call from a posture row (idle_tick_row).
func _check_native_row_streams() -> void:
	_rest_row = true
	var all_same := true
	var detail := ""
	for mode: String in _MODES:
		var res := _rest_stream(mode)
		if not res["same"] or not res["spread_same"]:
			all_same = false
			detail = res["detail"]
	_rest_row = false
	_check(all_same, "the rest streams agree with the idle row on one arsenal: outcomes, snapshots, state and cone", detail)


## The rest streams again, arsenal 0's idle ticks joined to gs-sim's GSSimWeaponIdleBatch (API 57: idle_batch_add, one
## native run, idle_tick for a declined entry): the same outcomes, snapshots, state and cone as the script arsenal.
func _check_native_batch_streams() -> void:
	if not ClassDB.class_exists(&"GSSimWeaponIdleBatch"):
		for i in range(_batch_stream_checks()):
			_check(true, "skip: GSSimWeaponIdleBatch not loaded")
		return
	_rest_batch = ClassDB.instantiate(&"GSSimWeaponIdleBatch")
	_rest_batched = 0
	var all_same := true
	var detail := ""
	for mode: String in _MODES:
		var res := _rest_stream(mode)
		if not res["same"] or not res["spread_same"]:
			all_same = false
			detail = res["detail"]
	_rest_batch = null
	_check(all_same, "the rest streams agree with one native idle batch per tick on one arsenal: outcomes, snapshots, state and cone", detail)
	_check(_rest_batched > 100, "the batch took most idle ticks (%d)" % _rest_batched)


## The checks [method _check_native_batch_streams] makes: each stream's bridge check (all but explicit_still) and a
## native cone mode's two, then its own two. A skip makes as many, so the total holds with or without GameSpice Sim.
func _batch_stream_checks() -> int:
	return _MODES.size() - 1 + _CONE_MODES.size() * 2 + 2


## The rest streams again with arsenal 0's held-trigger ticks inside the cadence through the cooling row (API 59:
## cooling_row_for, then cooling_tick_row; a second pass joins them to GSSimWeaponIdleBatch with cooling_batch_add): the
## same outcomes, snapshots, state and cone as the script arsenal's full context tick, over every mode.
func _check_native_cooling_streams() -> void:
	for batched in [false, true]:
		if batched and not ClassDB.class_exists(&"GSSimWeaponIdleBatch"):
			for i in range(_batch_stream_checks() + 2):
				_check(true, "skip: GSSimWeaponIdleBatch not loaded")
			continue
		_rest_cool = true
		_rest_cooled = 0
		_rest_cooled_past = 0
		_rest_cooled_dry = 0
		_rest_batched = 0
		_rest_row = not batched
		_rest_batch = ClassDB.instantiate(&"GSSimWeaponIdleBatch") if batched else null
		var all_same := true
		var detail := ""
		for mode: String in _MODES:
			var res := _rest_stream(mode)
			if not res["same"] or not res["spread_same"]:
				all_same = false
				detail = res["detail"]
		_rest_batch = null
		_rest_row = false
		_rest_cool = false
		var how := "joined to the idle batch" if batched else "one row each"
		_check(all_same, "the rest streams agree with the cooling row (%s) on one arsenal: outcomes, snapshots, state and cone" % how, detail)
		_check(_rest_cooled > 300, "the cooling row took many held-trigger ticks (%d, %s)" % [_rest_cooled, how])
		_check(_rest_cooled_past - _rest_cooled_dry > 50, "held SEMI ticks past the cadence took the cooling row too (%d, %s)" % [_rest_cooled_past - _rest_cooled_dry, how])
		_check(_rest_cooled_dry > 50, "held dry AUTO ticks past the cadence took it, clicking dry alike (%d, %s)" % [_rest_cooled_dry, how])


## The cooling row streams with [member GSWeaponArsenal.wide_lanes] on and a burst rifle (API 87): a release, a trigger held
## through a switch and a held burst taken by the lanes leave what the full context tick leaves.
func _check_wide_streams() -> void:
	if not GSWeaponArsenal.set_wide_lanes(true):
		for i in range(_wide_stream_checks()):
			_check(true, "skip: this GSSimWeaponLanes has no wide lanes")
		return
	_rest_cool = true
	_rest_row = true
	_rest_cooled = 0
	_rest_widened = 0
	var misses := _lane_seen[3]
	var all_same := true
	var detail := ""
	# Twice: the usual streams rest long enough for the skips; short gaps give the releases the wide lanes need.
	for short: bool in [false, true]:
		_rest_short_gaps = short
		for mode: String in _MODES:
			var res := _rest_stream(mode)
			if not res["same"] or not res["spread_same"]:
				all_same = false
				detail = res["detail"]
	_rest_short_gaps = false
	_rest_row = false
	_rest_cool = false
	var _off := GSWeaponArsenal.set_wide_lanes(false)
	_check(all_same, "the rest streams agree with the wide lanes on one arsenal: outcomes, snapshots, state and cone", detail)
	_check(_rest_widened > 100 and _rest_cooled > 300, "the wide lanes took many ticks (%d idle, %d cooling)" % [_rest_widened, _rest_cooled])
	_check(_lane_seen[3] == misses, "lane_for agreed with the script on every wide tick", _lane_first_miss)


## The checks [method _check_wide_streams] makes: the row streams' and its three.
func _wide_stream_checks() -> int:
	return _MODES.size() * 2 - 1 + _CONE_MODES.size() + 3


## The checks [method _check_native_cooling_streams] makes: the row pass's streams (as the row streams) and its four,
## then the batch pass's (as [method _batch_stream_checks]).
func _cooling_stream_checks() -> int:
	return _MODES.size() * 2 - 1 + _CONE_MODES.size() + 4 + _batch_stream_checks() + 2


## The same seeded shots through use() with the native cones and with the GDScript ones: twins on shared tuning, rules
## and recoil rules, ticked each way between, fire at random postures; every outcome (cone, directions, pellets, recoil)
## and the state and shown cone after must match bit for bit, with gates 0 and 1.
## recoil_posture reads the field or the class preset as the ballistics' accuracy() does, for every class and posture.
func _check_recoil_posture() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261128
	var first_miss := ""
	for i in range(400):
		var b := GSWeaponBallistics.new()
		b.accuracy_class = _native_class_roll(rng)
		for f: StringName in [&"recoil_aim", &"recoil_crouch", &"recoil_move"]:
			b.set(f, -1.0 if rng.randf() < 0.5 else rng.randf_range(0.3, 1.5))
		var def := GSWeaponDef.new()
		def.id = StringName(["ak", "mp5", "awp", "deagle", "m3", "x"][rng.randi_range(0, 5)])
		def.tuning = b
		var h := GSWeaponHitscan.new()
		h.setup(def, null)
		var ctx := GSWeaponContext.new()
		ctx.aiming = rng.randf() < 0.5
		ctx.crouched = rng.randf() < 0.5
		ctx.airborne = rng.randf() < 0.3
		ctx.speed = rng.randf_range(0.0, 1.0)
		h.recoil_posture(b, ctx)
		if rng.randf() < 0.3:
			# A class edit after the presets were cached must reach them.
			b.accuracy_class = _native_class_roll(rng)
		var klass := GSWeaponAccuracyClass.resolve(b.accuracy_class, def.tags, def.id)
		var want := 1.0
		if ctx.aiming:
			want *= b.accuracy("recoil_aim", klass)
		if ctx.crouched:
			want *= b.accuracy("recoil_crouch", klass)
		if ctx.airborne or ctx.speed >= 0.5:
			want *= b.accuracy("recoil_move", klass)
		var got := h.recoil_posture(b, ctx)
		if got != want and first_miss == "":
			first_miss = "case %d class %s: accuracy %s posture %s" % [i, b.accuracy_class, want, got]
	_check(first_miss == "", "recoil_posture equals the ballistics' accuracy() product for every class, field and posture", first_miss)


## GSWeaponArsenal.lane_for (API 79): over every rest stream above (posture, reloads, dry clicks, switches, restores) no
## refused tick cooled; then a fire mode, a dry magazine and a swapped behaviour move its answer at once.
func _test_native_lanes() -> void:
	_section("lane_for picks the lane in GameSpice Sim")
	if not ClassDB.class_exists(&"GSSimWeaponLanes"):
		for _i: int in 4:
			_check(_waived(&"GSSimWeaponLanes"), "skip: GSSimWeaponLanes not loaded")
		_done()
		return
	# The cooling streams above need GameSpice Sim; these hold the trigger as they do, so the cooling lane is met without it too.
	_rest_cool = true
	_rest_cool_scripted = true
	for mode: String in _MODES:
		if mode not in _CONE_MODES:
			_rest_stream(mode)
	_rest_cool = false
	_rest_cool_scripted = false
	_check(_lane_seen[3] == 0, "a refused cooling lane stayed shut on all %d rest-stream ticks" % _lane_seen[0], _lane_first_miss)
	_check(_lane_seen[1] > 300 and _lane_seen[2] > 300, "both lanes came up often (idle %d, cooling %d)" % [_lane_seen[1], _lane_seen[2]])

	var cat := _catalogue()
	var rifle := cat.get_def(&"rifle")
	rifle.fire_modes = PackedStringArray(["auto", "burst"])
	var a := _arsenal(cat)
	a.give(&"rifle")
	a.idle_posture = func() -> GSWeaponContext: return _ctx(0)
	var held := _cmd(true)
	a.simulate_tick(held, _ctx(0), null)
	var cooling := a.lane_for(held, held, 1, false, false, true)
	a.current().fire_mode_index = 1
	var burst := a.lane_for(held, held, 1, false, false, true)
	a.current().fire_mode_index = 0
	var back := a.lane_for(held, held, 1, false, false, true)
	_check(cooling == GSWeaponArsenal.LANE_COOL and burst == GSWeaponArsenal.LANE_NONE and back == GSWeaponArsenal.LANE_COOL,
			"a fire mode change moves the cooling lane on the next call", "%d %d %d" % [cooling, burst, back])

	var idle := a.lane_for(_cmd(), null, 80, false, false, true)
	var was := a.current().behaviour
	a.current().behaviour = _TickReader.new()
	var reader := a.lane_for(_cmd(), null, 80, false, false, true)
	a.current().behaviour = was
	_check(idle == GSWeaponArsenal.LANE_IDLE and reader == GSWeaponArsenal.LANE_NONE,
			"a behaviour whose tick reads the context leaves the idle lane at once", "%d %d" % [idle, reader])
	_drop(a)
	_done()


class _TickReader:
	extends GSWeaponBehaviour

	func _tick(_ctx: GSWeaponContext) -> void:
		pass
