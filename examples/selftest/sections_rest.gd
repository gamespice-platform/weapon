extends "sections_accuracy.gd"

## The rest skip of an idle hitscan tick (GSWeaponArsenal.idle_still, GSWeaponBehaviour.rest_tick) must change nothing: the same random
## command and posture stream through an arsenal with it and one without, full state compared (the first also runs GSWeaponHitscan's steady
## skip, the second not); the last three modes keep the cone on, as FC does, and add flinches, in-place tuning edits and restored snapshots.

const _MODES := ["plain", "rules", "rules_cone_off", "rules_edited", "explicit_still", "rules_hurt", "rules_tuning", "rules_restore"]
const _CONE_MODES := ["rules", "rules_hurt", "rules_tuning", "rules_restore"]

## On while sections_native runs the streams with GSWeaponHitscan.native_tick on the skipping arsenal (index 0); off,
## both arsenals take the GDScript tick.
var _rest_native := false
## With [member _rest_native]: the first arsenal's idle ticks go through [method GSWeaponArsenal.idle_tick_row].
var _rest_row := false
## The rest streams' arsenal 0 joins its idle ticks to gs-sim's GSSimWeaponIdleBatch (API 57) when this holds one.
var _rest_batch: Object = null
## Idle ticks the batch took for arsenal 0 (an entry it ran, declined or not).
var _rest_batched := 0
## The rest streams' arsenal 0 takes a trigger held inside its cadence through the cooling row (API 59) when on: with
## [member _rest_batch] joined to the batch, else [method GSWeaponArsenal.cooling_tick_row].
var _rest_cool := false
## With [member _rest_cool]: hold the trigger as the cooling streams do, but take every tick through the full context tick.
var _rest_cool_scripted := false
## The cooling ticks past the cadence (API 76: a held SEMI trigger with no buffered press due).
var _rest_cooled_past := 0
## Of those, held AUTO ticks past the cadence that only clicked dry (API 77).
var _rest_cooled_dry := 0
## Ticks arsenal 0 took through the cooling row.
var _rest_cooled := 0


## Lanes probe (API 79): ticks [method _lane_probe] compared, idle and cooling answers among them, and disagreements.
var _lane_seen := PackedInt64Array([0, 0, 0, 0])
var _lane_first_miss := ""


## [method GSWeaponArsenal.lane_for] against [method GSWeaponArsenal.is_idle_for] and [method GSWeaponArsenal.cooling_row_for]
## on this tick, with the cooling lane allowed and refused; counted into [member _lane_seen].
func _lane_probe(a: GSWeaponArsenal, cmd: GSWeaponCommand, previous: GSWeaponCommand, tick: int, hit: GSWeaponContext) -> void:
	var want := GSWeaponArsenal.LANE_NONE
	if a.is_idle_for(cmd, previous):
		want = GSWeaponArsenal.LANE_IDLE
	elif a.cooling_row_for(cmd, previous, tick, hit.sprinting, hit.sprint_blocks_fire):
		want = GSWeaponArsenal.LANE_COOL
	var got := a.lane_for(cmd, previous, tick, hit.sprinting, hit.sprint_blocks_fire, true)
	var refused := a.lane_for(cmd, previous, tick, hit.sprinting, hit.sprint_blocks_fire, false)
	_lane_seen[0] += 1
	if want != GSWeaponArsenal.LANE_NONE:
		_lane_seen[want] += 1
	var want_refused := GSWeaponArsenal.LANE_NONE if want == GSWeaponArsenal.LANE_COOL else want
	if got != want or refused != want_refused:
		_lane_seen[3] += 1
		if _lane_first_miss == "":
			_lane_first_miss = "tick %d buttons %d: lane_for %d/%d, script %d (row %s)" % [tick, cmd.buttons, got, refused, want, a.lane_row]


## Eight postures a carrier moves through; index 0 is the settled one.
func _posture_data(kind: int) -> Dictionary:
	var m := {"speed": 0.0, "on_floor": true, "crouched": false, "sliding": false, "wall_running": false, "sprinting": false}
	match kind:
		1: m["speed"] = 2.0
		2: m["speed"] = 6.0
		3:
			m["speed"] = 7.0
			m["sprinting"] = true
		4: m["crouched"] = true
		5: m["on_floor"] = false
		6:
			m["speed"] = 5.0
			m["sliding"] = true
		7:
			m["speed"] = 3.0
			m["wall_running"] = true
		8: m["speed"] = 0.02
	return m


func _rest_ctx(player: Node, tick: int) -> GSWeaponContext:
	var c := GSWeaponPlayerBridge.posture_for(player, tick)
	c.entity = 1
	c.origin = Vector3(0.0, 1.6, 0.0)
	c.direction = Vector3.FORWARD
	return c


func _test_idle_rest_skip() -> void:
	_section("an idle tick at rest is skipped without changing anything")

	var skipped_total := 0
	var steady_total := 0
	var all_same := true
	var spread_same := true
	var detail := ""

	for mode: String in _MODES:
		var res := _rest_stream(mode)
		skipped_total += int(res["skipped"])
		steady_total += int(res["steady"])
		if not res["same"]:
			all_same = false
		if not res["spread_same"]:
			spread_same = false
		if res["detail"] != "":
			detail = res["detail"]
		if not all_same:
			break

	_check(all_same, "outcomes, snapshots and behaviour state agree on every tick of every stream", detail)
	_check(spread_same, "and so does the crosshair cone", detail)
	_check(skipped_total > 1000, "the skip took over a thousand ticks in all", str(skipped_total))
	_check(steady_total > 1000, "the steady skip took over a thousand ticks in all", str(steady_total))

	# A settled posture is the only one that skips: a walking carrier is asked about and refused.
	var cat2 := _catalogue()
	var walker := _arsenal(cat2)
	walker.give(&"rifle")
	var asked := [0]
	walker.idle_posture = func() -> GSWeaponContext: return _ctx(0)
	walker.idle_still = func() -> bool:
		asked[0] += 1
		return false
	walker.idle_tick()
	walker.idle_tick()
	walker.idle_tick()
	_check(asked[0] == 3, "the carrier is asked about only while the weapon is at rest, and a no is a normal tick", str(asked[0]))
	# The shared empty outcome (API 72: one written flag): handed out again until a caller writes to it, then replaced.
	var o1 := walker.idle_tick()
	var shared := walker.idle_tick() == o1 and not o1.written
	o1.recoil.x = 0.0
	var o2 := walker.idle_tick()
	o2.events.append({})
	var o3 := walker.idle_tick()
	_check(shared and o2 != o1 and o3 != o2 and o3.events.is_empty() and not o3.written and o3.recoil == Vector2.ZERO,
		"the idle outcome is reused until written to (a field, even with an equal value, or an array), then a fresh one",
		"shared %s o2 new %s o3 new %s" % [shared, o2 != o1, o3 != o2])
	_drop(walker)

	_check_posture_unless_still(cat2)

	_done()


## API 74: the one-read [method GSWeaponPlayerBridge.posture_unless_still] answers what [method GSWeaponPlayerBridge.still_for]
## and [method GSWeaponPlayerBridge.posture_for] answer together, for every posture; an arsenal derives it only from a bridge
## [member GSWeaponArsenal.idle_posture] and drops it when the game sets its own [member GSWeaponArsenal.idle_still].
func _check_posture_unless_still(cat: GSWeaponCatalogue) -> void:
	var player := StubPlayer.new()
	var controller := StubController.new()
	player.stub_controller = controller
	add_child(player)
	add_child(controller)
	var agree := GSWeaponPlayerBridge.posture_unless_still(null, 5) == null and GSWeaponPlayerBridge.still_for(null)
	var bad := ""
	for kind in 9:
		controller.motion_data = _posture_data(kind)
		var one := GSWeaponPlayerBridge.posture_unless_still(player, 40 + kind)
		var full := GSWeaponPlayerBridge.posture_for(player, 40 + kind)
		var same := (one == null) == GSWeaponPlayerBridge.still_for(player)
		if same and one != null:
			same = one.tick == full.tick and one.speed == full.speed and one.airborne == full.airborne \
				and one.crouched == full.crouched and one.sliding == full.sliding \
				and one.wall_running == full.wall_running and one.sprinting == full.sprinting
		if not same:
			agree = false
			bad = "posture %d" % kind
	_check(agree, "the one-read posture is null exactly when still, else posture_for's fields", bad)

	var a := _arsenal(cat)
	a.idle_posture = GSWeaponPlayerBridge.posture_for.bind(player)
	var derived := a._posture_unless_still.is_valid() and a.idle_still.is_valid()
	a.idle_still = func() -> bool: return GSWeaponPlayerBridge.still_for(player)
	var dropped := not a._posture_unless_still.is_valid() and a.idle_still.is_valid()
	_check(derived and dropped, "a bridge posture derives the one-read path and an idle_still set by hand drops it",
		"derived %s dropped %s" % [derived, dropped])
	_drop(a)
	player.queue_free()
	controller.queue_free()


## The two arsenals of one [param mode] (index 0 skips, index 1 does not), each with its carrier and spread rules.
func _rest_pair(mode: String, cat: GSWeaponCatalogue) -> Dictionary:
	var st := {"arsenals": [_arsenal(cat), _arsenal(cat)], "rules": [], "players": [], "controllers": [], "hurt": [-1], "now": [0],
		"dry": [0, 0]}
	var hurt: Array = st["hurt"]
	var now: Array = st["now"]
	var dry: Array = st["dry"]
	for a: GSWeaponArsenal in st["arsenals"]:
		var which: int = st["arsenals"].find(a)
		a.dry_used.connect(func(_slot: int) -> void: dry[which] += 1)
		a.give(&"rifle")
		a.give(&"pistol")
		a.give(&"bow")
		a.give(&"knife")
		var player := StubPlayer.new()
		var controller := StubController.new()
		player.stub_controller = controller
		add_child(player)
		add_child(controller)
		st["players"].append(player)
		st["controllers"].append(controller)
		if mode != "plain":
			var r := GSWeaponSpreadRules.new()
			r.enabled = true
			r.recovery = 40.0
			a.spread_rules = r
			st["rules"].append(r)
			a.crosshair_cone = mode in _CONE_MODES
		if mode == "rules_hurt":
			var p := player
			a.idle_posture = func() -> GSWeaponContext:
				var c := GSWeaponPlayerBridge.posture_for(p, now[0])
				c.hurt_tick = hurt[0]
				return c
			a.idle_still = func() -> bool: return GSWeaponPlayerBridge.still_for(p) and (hurt[0] < 0 or now[0] - hurt[0] > 200)
		elif mode == "explicit_still":
			var p := player
			a.idle_posture = func() -> GSWeaponContext: return GSWeaponPlayerBridge.posture_for(p)
			a.idle_still = func() -> bool: return GSWeaponPlayerBridge.still_for(p)
		else:
			a.idle_posture = GSWeaponPlayerBridge.posture_for.bind(player)
		# The cooling streams run the rifle nearly dry, so a held AUTO trigger clicks dry while it reloads and
		# after its reserve is gone (API 77).
		if _rest_cool:
			a.slot_at(1).magazine = 3
			a.ammo().set_count(&"rifle_rounds", 6)
	return st


## One random stream of [param mode] through both arsenals of [method _rest_pair], compared tick by tick.
func _rest_stream(mode: String) -> Dictionary:
	var cat := _catalogue()
	(cat.get_def(&"rifle").tuning as GSWeaponBallistics).bloom = 2.0
	(cat.get_def(&"rifle").tuning as GSWeaponBallistics).bloom_recovery = 0.2
	var st := _rest_pair(mode, cat)
	var skip: GSWeaponArsenal = st["arsenals"][0]
	var plain: GSWeaponArsenal = st["arsenals"][1]
	plain.idle_rest_skip = false
	if mode != "explicit_still":
		_check(skip.idle_still.is_valid() and plain.idle_still.is_valid(), "%s: binding the bridge's posture_for derives idle_still" % mode)

	var rng := RandomNumberGenerator.new()
	rng.seed = 5150 + _MODES.find(mode)
	var roll := {"posture": 0, "posture_left": 0, "command_left": 0, "buttons": 0, "slot": 0}
	var previous: GSWeaponCommand = null
	var res := {"skipped": 0, "steady": 0, "same": true, "spread_same": true, "detail": ""}
	st["saved"] = [{}, {}]
	var rifle := cat.get_def(&"rifle").tuning as GSWeaponBallistics
	if mode in ["rules_hurt", "rules_tuning", "rules_restore"]:
		rifle.spread_flinch = 1.5
		rifle.spread = 1.0
		rifle.spread_moving = 2.0
		rifle.spread_hip = 0.5
	var held := [rifle.spread]

	# The arsenal counts its rest skips while its phase timers run.
	var timers := GSWeaponArsenal.phase_timers
	GSWeaponArsenal.phase_timers = true
	for tick in range(2400):
		_rest_roll(rng, roll)
		_rest_edit(mode, tick, rng, st, rifle, held)
		st["now"][0] = tick
		var rows := _rest_pair_tick(mode, tick, st, roll, previous, res)
		var results: Array = rows[0]
		var states: Array = rows[1]
		var spreads: Array = rows[2]

		GSWeaponHitscan.steady_skip = true
		previous = GSWeaponCommand.new()
		previous.buttons = roll["buttons"]
		previous.slot = roll["slot"]

		if results[0] != results[1] or states[0] != states[1] or st["dry"][0] != st["dry"][1]:
			res["same"] = false
			res["detail"] = "%s tick %d posture %d: %s vs %s, dry clicks %s" % [mode, tick, roll["posture"], results,
					states.map(func(s: String) -> int: return s.hash()), st["dry"]]
			break
		if mode != "rules_edited" and spreads[0] != spreads[1]:
			res["spread_same"] = false
			res["detail"] = "%s tick %d spread %s" % [mode, tick, spreads]

	GSWeaponArsenal.phase_timers = timers
	# A kept cone skips too, through the steady skip's fixed point for the settled posture. The native tick keeps no
	# fixed point, so a native cone carrier takes every tick.
	if _rest_native and mode in _CONE_MODES:
		_check(int(res["skipped"]) == 0, "%s native: a kept cone takes every tick, no rest skip" % mode, str(res["skipped"]))
		_check(int(res["steady"]) == 0, "%s native: and no steady skip" % mode, str(res["steady"]))
	elif _rest_batch == null:
		# A batched rest is one native call with no phase clock to count it; the batch section counts its own entries.
		_check(int(res["skipped"]) > 300, "%s: the skip ran for much of the stream" % mode, str(res["skipped"]))
		if mode in _CONE_MODES:
			_check(int(res["steady"]) > 300, "%s: the steady skip ran for much of the stream" % mode, str(res["steady"]))
	for node in st["arsenals"] + st["players"] + st["controllers"]:
		_drop(node)
	return res


## The next posture and command of a stream, drawn from [param rng] into [param roll] when the last ones run out.
func _rest_roll(rng: RandomNumberGenerator, roll: Dictionary) -> void:
	if roll["posture_left"] <= 0:
		roll["posture"] = 0 if rng.randf() < 0.55 else rng.randi_range(1, 8)
		roll["posture_left"] = rng.randi_range(1, 160) if roll["posture"] == 0 else rng.randi_range(1, 30)
	roll["posture_left"] -= 1
	if roll["command_left"] <= 0:
		roll["buttons"] = 0
		roll["slot"] = 0
		var r := rng.randf()
		if r < (0.3 if _rest_cool else 0.12):
			roll["buttons"] = GSWeaponCommand.BUTTON_ATTACK
		elif r < (0.33 if _rest_cool else 0.15):
			roll["buttons"] = GSWeaponCommand.BUTTON_RELOAD
		# The cooling streams switch often, so the SEMI pistol and knife are held past their cadence too.
		elif r < (0.5 if _rest_cool else 0.19):
			roll["slot"] = rng.randi_range(1, 4)
		roll["command_left"] = rng.randi_range(1, 12) if roll["buttons"] != 0 or roll["slot"] != 0 else rng.randi_range(5, 200)
		# The cooling streams hold the trigger long enough to sit between uses.
		if _rest_cool and roll["buttons"] == GSWeaponCommand.BUTTON_ATTACK:
			roll["command_left"] = rng.randi_range(1, 60)
	roll["command_left"] -= 1


## The edits a [param mode] makes mid-stream: spread rules, flinches, and tuning swapped or changed in place.
func _rest_edit(mode: String, tick: int, rng: RandomNumberGenerator, st: Dictionary, rifle: GSWeaponBallistics, held: Array) -> void:
	if mode == "rules_edited" and tick % 400 == 399:
		var field := rng.randi_range(0, 2)
		var value := rng.randf_range(0.7, 1.4)
		for r: GSWeaponSpreadRules in st["rules"]:
			match field:
				0: r.mult_stand = value
				1: r.mult_hip = value
				2: r.walk_speed = 0.0 if value > 1.2 else 0.5
	if mode == "rules_hurt" and rng.randf() < 0.004:
		st["hurt"][0] = tick
	if mode == "rules_tuning":
		# A rig swaps the shared tuning for one aimed tick and puts it back; now and then an edit stays.
		if tick % 97 == 40:
			held[0] = rifle.spread
			rifle.spread = held[0] * 1.5
		elif tick % 97 == 41:
			rifle.spread = held[0]
		elif tick % 300 == 299:
			match rng.randi_range(0, 3):
				0: rifle.spread = rng.randf_range(0.5, 2.0)
				1: rifle.spread_moving = rng.randf_range(0.5, 4.0)
				2: rifle.bloom_max = rng.randf_range(1.0, 6.0)
				3: rifle.spread_hip = rng.randf_range(0.0, 2.0)


## One tick of both arsenals; returns [results, states, spreads] and counts skipped and steady ticks into [param res].
func _rest_pair_tick(mode: String, tick: int, st: Dictionary, roll: Dictionary, previous: GSWeaponCommand, res: Dictionary) -> Array:
	var results: Array = []
	var states: Array = []
	var spreads: Array = []
	var saved: Array = st["saved"]
	for i in range(2):
		var a: GSWeaponArsenal = st["arsenals"][i]
		GSWeaponHitscan.steady_skip = i == 0
		GSWeaponHitscan.native_tick = _rest_native and i == 0
		if mode == "rules_restore":
			if tick % 211 == 100:
				saved[i] = a.snapshot()
			elif tick % 211 == 160 and not (saved[i] as Dictionary).is_empty():
				a.restore(saved[i])
		(st["controllers"][i] as StubController).motion_data = _posture_data(roll["posture"])
		var cmd := GSWeaponCommand.new()
		cmd.buttons = roll["buttons"]
		cmd.slot = roll["slot"]
		var out: GSWeaponOutcome
		var was_steady: bool = a.current() != null and a.current().behaviour.get("_steady") == true
		var hit := _rest_ctx(st["players"][i], tick)
		hit.hurt_tick = st["hurt"][0]
		_lane_probe(a, cmd, previous, tick, hit)
		if a.is_idle_for(cmd, previous):
			var rests := GSWeaponArsenal.phase_calls[2]
			if _rest_batch != null and i == 0:
				out = _rest_batch_tick(a)
			elif _rest_row and i == 0:
				out = a.idle_tick_row(_idle_row_of(a), a.idle_still.is_valid() and bool(a.idle_still.call()))
			else:
				out = a.idle_tick()
			if i == 0 and GSWeaponArsenal.phase_calls[2] != rests:
				res["skipped"] += 1
		elif _rest_cool and not _rest_cool_scripted and i == 0 and a.cooling_row_for(cmd, previous, tick, hit.sprinting, hit.sprint_blocks_fire):
			out = _rest_cool_tick(a, tick)
		else:
			out = a.simulate_tick(cmd, hit, previous)
		if i == 0 and was_steady and a.current().behaviour.get("_steady") == true:
			res["steady"] += 1
		results.append("%s|%s|%s" % [out.used, out.kind, out.refusal])
		states.append(var_to_str(a.snapshot()) + var_to_str(a.current().behaviour.state))
		spreads.append(a.spread_now())
	return [results, states, spreads]


## One idle tick as a server batches it: [method GSWeaponArsenal.idle_batch_add] then one native run over the row (with
## the still flag at [9]); a declined entry runs [method GSWeaponArsenal.idle_tick], no entry [method GSWeaponArsenal.idle_tick_row].
func _rest_batch_tick(a: GSWeaponArsenal) -> GSWeaponOutcome:
	var still := a.idle_still.is_valid() and bool(a.idle_still.call())
	var row := _idle_row_of(a)
	var entries: Array = []
	# A batch never runs under phase timers (they count per call); the stream keeps them on for its rest-skip count.
	var timers := GSWeaponArsenal.phase_timers
	GSWeaponArsenal.phase_timers = false
	var out := a.idle_batch_add(entries, 0)
	GSWeaponArsenal.phase_timers = timers
	if out == null:
		return a.idle_tick_row(row, still)
	_rest_batched += 1
	row.append(1.0 if still else 0.0)
	var declined: PackedInt32Array = _rest_batch.call(&"run", entries, row, 10)
	if not declined.is_empty():
		return a.idle_tick()
	return out


## One cooling tick as a server takes it: the posture row at [param tick], joined to the batch when [member _rest_batch]
## holds one ([method GSWeaponArsenal.cooling_batch_add], a declined entry [method GSWeaponArsenal.cooling_batch_declined]),
## else [method GSWeaponArsenal.cooling_tick_row].
func _rest_cool_tick(a: GSWeaponArsenal, tick: int) -> GSWeaponOutcome:
	_rest_cooled += 1
	if tick >= a._next_use_tick:
		_rest_cooled_past += 1
		if a.current().fire_mode() == GSWeaponDef.Fire.AUTO:
			_rest_cooled_dry += 1
	var row := _idle_row_of(a)
	row[7] = tick
	if _rest_batch == null:
		return a.cooling_tick_row(tick, row)
	var entries: Array = []
	var timers := GSWeaponArsenal.phase_timers
	GSWeaponArsenal.phase_timers = false
	var out := a.cooling_batch_add(entries, 0, tick)
	GSWeaponArsenal.phase_timers = timers
	if out == null:
		return a.cooling_tick_row(tick, row)
	_rest_batched += 1
	row.append(0.0)
	var declined: PackedInt32Array = _rest_batch.call(&"run", entries, row, 10)
	if not declined.is_empty():
		a.cooling_batch_declined()
	return out


## The arsenal's [member GSWeaponArsenal.idle_posture] context as the row [method GSWeaponArsenal.idle_tick_row] takes.
func _idle_row_of(a: GSWeaponArsenal) -> PackedFloat64Array:
	var c: GSWeaponContext = a.idle_posture.call()
	return PackedFloat64Array([c.speed, 1.0 if c.airborne else 0.0, 1.0 if c.crouched else 0.0, 1.0 if c.aiming else 0.0,
			1.0 if c.sliding else 0.0, 1.0 if c.sprinting else 0.0, 1.0 if c.wall_running else 0.0, c.tick, c.hurt_tick])


func _test_reload_shots() -> void:
	_section("the reload review helper spreads fractions and lays a sheet out")
	var shots := preload("../../addons/gs_weapon/view/gs_weapon_reload_shots.gd")
	var f: PackedFloat64Array = shots.fractions(3)
	_check(f.size() == 3 and is_equal_approx(f[0], 0.25) and is_equal_approx(f[2], 0.75), "three fractions are a quarter apart, none at an end", str(f))
	_check(shots.fractions(0).is_empty(), "no frames, no fractions")
	var tiles: Array[Image] = []
	for i in 5:
		tiles.append(Image.create_empty(64, 36, false, Image.FORMAT_RGBA8))
	var sheet: Image = shots.sheet(tiles, 4, Vector2i(32, 18))
	_check(sheet != null and sheet.get_size() == Vector2i(128, 36), "five tiles at four across make two rows", str(sheet.get_size()) if sheet != null else "null")
	_check(shots.sheet([] as Array[Image]) == null, "no tiles, no sheet")
	_done()


## API 80: a reader that copies the weapon in hand only on held_changed never holds a stale one, and rest emits nothing.
func _test_held_changed() -> void:
	_section("held_changed")

	var a := _arsenal()
	var held: Array[StringName] = [&""]
	var fired: Array[int] = [0]
	a.held_changed.connect(func() -> void:
		var def := a.current_def()
		held[0] = def.id if def != null else &""
		fired[0] += 1)
	var rng := RandomNumberGenerator.new()
	rng.seed = 80
	var ids: Array[StringName] = [&"rifle", &"pistol"]
	var snaps: Array[Dictionary] = [a.snapshot()]
	var bad := ""
	var changes := 0
	var last := &""
	var tick := 0
	for trial: int in 400:
		var op := rng.randi_range(0, 5)
		match op:
			0: a.give(ids[rng.randi_range(0, 1)])
			1: a.take(rng.randi_range(1, 3))
			2: a.select(rng.randi_range(1, 3), tick)
			3: a.restore(snaps[rng.randi_range(0, snaps.size() - 1)])
			4: a.begin_reload(tick)
			5: snaps.append(a.snapshot())
		_drive(a, tick, 12, op == 2)
		tick += 12
		var def := a.current_def()
		var now: StringName = def.id if def != null else &""
		if now != last:
			changes += 1
			last = now
		if bad == "" and held[0] != now:
			bad = "trial %d op %d: kept %s, holds %s" % [trial, op, held[0], now]
	_check(bad == "", "the copy kept on held_changed is the weapon in hand (%d changes)" % changes, bad)
	_check(changes > 20, "the weapon in hand changed often enough to prove it", str(changes))

	var before := fired[0]
	_drive(a, tick + 600, 60, false)
	var settled := fired[0]
	_drive(a, tick + 700, 60, false)
	_check(fired[0] == settled, "a tick at rest emits nothing", "%d then %d then %d" % [before, settled, fired[0]])

	_done()


## API 51: revision() moves on every change a loadout reader cares about and holds still otherwise, so a bot's
## loadout may be cached on it (FC br_contacts).
func _test_revision() -> void:
	_section("revision")

	var a := _arsenal()
	var r0 := a.revision()
	a.give(&"rifle")
	var r1 := a.revision()
	_check(r1 != r0, "giving a weapon moves the revision")

	_drive(a, 0, 30, false)
	_check(a.revision() == r1, "idle ticks leave it alone", "%d -> %d" % [r1, a.revision()])

	_drive(a, 30, 6 * 3, true)
	var r2 := a.revision()
	_check(r2 != r1, "a shot (a magazine count) moves it")

	_check(a.begin_reload(100), "a reload starts")
	_drive(a, 100, 121, false)
	_check(not a.is_reloading() and a.revision() != r2, "a finished reload moves it")

	var r3 := a.revision()
	a.ammo().add(&"rifle_rounds", 5)
	_check(a.revision() != r3, "reserve ammunition added moves it")
	var r4 := a.revision()
	a.ammo().take(&"rifle_rounds", 0)
	a.ammo().set_count(&"rifle_rounds", a.ammo().count(&"rifle_rounds"))
	_check(a.revision() == r4, "an ammunition call that changes nothing leaves it")

	var snap := a.snapshot()
	a.give(&"pistol")
	var r5 := a.revision()
	_check(r5 != r4, "a second weapon moves it")
	a.take(2)
	var r6 := a.revision()
	_check(r6 != r5, "taking it moves it")

	a.restore(snap)
	_check(a.revision() != r6, "a restore moves it")

	# A restore rebuilds slots: the rebuilt ones must still report their magazine changes.
	var b := _arsenal()
	b.restore(snap)
	var r7 := b.revision()
	_drive(b, 400, 6 * 3, true)
	_check(b.revision() != r7, "a slot rebuilt by restore still reports its shots")

	_done()


## API 75: the base rig answers nothing until a pack fills it in, and copy_from copies a command in place.
func _test_rig_face() -> void:
	_section("rig face and command copy")
	var rig := GSWeaponRig.new()
	_check(not rig.is_ready() and rig.current_def() == null, "a bare rig is not ready and holds nothing")
	var a := _arsenal()
	a.give(&"rifle")
	rig.arsenal = a
	_check(rig.is_ready() and rig.current_def() == a.current_def(), "with an arsenal it reports the weapon in hand")
	var cmd := GSWeaponCommand.new()
	cmd.buttons = GSWeaponCommand.BUTTON_ATTACK
	_check(not rig.would_idle(cmd) and not rig.simulate_tick(cmd, 1).used, "the base never idles and never uses")
	rig.free()

	var src := GSWeaponCommand.new()
	src.slot = 3
	src.buttons = GSWeaponCommand.BUTTON_ATTACK
	src.yaw = 12.5
	src.pitch = -4.0
	var held := GSWeaponCommand.new()
	held.copy_from(src)
	_check(held.equals(src) and held != src, "copy_from copies every field into the held object")
	src.buttons = 0
	_check(held.buttons == GSWeaponCommand.BUTTON_ATTACK, "the copy does not follow the source")
	_done()


## API 55: a re-give with [member GSWeaponArsenal.reuse_behaviours] on ends where the old path (every behaviour new) does,
## key for key, from random kits and dirty states (mid-reload, cooldown, another slot selected or switching, ammo spent);
## every behaviour member equals a new instance's, and the two play on identically.
func _test_regive() -> void:
	_section("regive (reuse_behaviours)")
	var cat := _catalogue()
	cat.get_def(&"rifle").mounts = [&"muzzle", &"magazine"] as Array[StringName]
	cat.get_def(&"pistol").mounts = [&"optic"] as Array[StringName]
	var att := _attachment_catalogue()
	var old := _arsenal(cat)
	var kept := _arsenal(cat)
	old.attachments = att
	kept.attachments = att
	kept.reuse_behaviours = true
	var ids: Array[StringName] = [&"rifle", &"pistol", &"bow", &"knife", &"flamer", &"grenade", &"rod"]
	var rng := RandomNumberGenerator.new()
	rng.seed = 55
	var tick := 0
	var bad_snap := ""
	var bad_member := ""
	var bad_after := ""
	var bad_rev := ""
	var rod_reused := false
	for trial in 40:
		var plan := _regive_plan(rng, ids)
		var rod_before: GSWeaponBehaviour = null
		if kept.carries(&"rod"):
			rod_before = kept.slot_at(cat.get_def(&"rod").slot).behaviour
		for a: GSWeaponArsenal in [old, kept]:
			_regive_life(a, plan)
		if rod_before != null and kept.carries(&"rod") and kept.slot_at(cat.get_def(&"rod").slot).behaviour == rod_before:
			rod_reused = true
		if bad_snap == "" and var_to_str(old.snapshot()) != var_to_str(kept.snapshot()):
			bad_snap = "trial %d: %s vs %s" % [trial, var_to_str(old.snapshot()), var_to_str(kept.snapshot())]
		if bad_rev == "" and old.revision() != kept.revision():
			bad_rev = "trial %d: %d vs %d" % [trial, old.revision(), kept.revision()]
		if bad_member == "":
			bad_member = _regive_members(old, kept, trial)
		# Dirty both the same way: the next trial re-gives from here.
		for step: Array in plan["dirt"]:
			for a: GSWeaponArsenal in [old, kept]:
				_regive_dirt(a, step, tick)
			tick += int(step[1]) + 1
		if bad_after == "" and var_to_str(old.snapshot()) != var_to_str(kept.snapshot()):
			bad_after = "trial %d: %s vs %s" % [trial, var_to_str(old.snapshot()), var_to_str(kept.snapshot())]
	_check(bad_snap == "", "a re-give's snapshot equals the old path's, key for key", bad_snap)
	_check(bad_rev == "", "and its revision", bad_rev)
	_check(bad_member == "", "every reused behaviour's members equal a new instance's", bad_member)
	_check(bad_after == "", "the two play on identically (fire, reload, switch, spend)", bad_after)
	_check(kept.behaviours_reused > 0 and old.behaviours_reused == 0, "behaviours were reused only with it on",
		"%d / %d" % [kept.behaviours_reused, old.behaviours_reused])
	_check(not rod_reused, "a script that cannot vouch for its renewal (a fixture subclass) is built new")
	kept.reuse_behaviours = false
	kept.clear()
	_check(kept._kept.is_empty(), "turning it off forgets what was kept")
	_drop(old)
	_drop(kept)
	_done()


## A kit (2-5 weapons in random order), fittings for some, the slot to hold, and the dirt to run after it.
func _regive_plan(rng: RandomNumberGenerator, ids: Array[StringName]) -> Dictionary:
	var pool := ids.duplicate()
	var kit: Array[StringName] = []
	for i in rng.randi_range(2, 5):
		kit.append(pool.pop_at(rng.randi_range(0, pool.size() - 1)))
	var fits := {}
	if rng.randf() < 0.6:
		var f := GSWeaponFitting.make(&"rifle")
		f.fit(&"magazine", &"drum" if rng.randf() < 0.5 else &"tiny_mag")
		if rng.randf() < 0.5:
			f.fit(&"muzzle", &"suppressor")
		fits[&"rifle"] = f
	if rng.randf() < 0.4:
		var p := GSWeaponFitting.make(&"pistol")
		p.fit(&"optic", &"dot_sight")
		fits[&"pistol"] = p
	var dirt: Array = []
	for i in rng.randi_range(1, 4):
		dirt.append([rng.randi_range(0, 4), rng.randi_range(1, 40), rng.randi_range(0, kit.size() - 1)])
	# End mid-something about half the time: a reload, a switch or a cooldown.
	if rng.randf() < 0.5:
		dirt.append([rng.randi_range(1, 2), 2, rng.randi_range(0, kit.size() - 1)])
	return {"kit": kit, "fits": fits, "hand": kit[rng.randi_range(0, kit.size() - 1)], "dirt": dirt}


## The old path FC runs at a spawn: clear, give each, hold the hand, fit.
func _regive_life(a: GSWeaponArsenal, plan: Dictionary) -> void:
	a.clear()
	for id: StringName in plan["kit"]:
		var _given := a.give(id)
	var _held := a.equip(a.catalogue.get_def(plan["hand"]).slot)
	for id: StringName in plan["fits"]:
		var slot := a.catalogue.get_def(id).slot
		if a.has_slot(slot) and a.slot_at(slot).id() == id:
			var _fitted := a.fit(slot, plan["fits"][id])


## One dirt step: [kind, ticks, kit index]. 0 fire, 1 reload then tick, 2 select another slot then tick,
## 3 spend reserve ammunition, 4 idle.
func _regive_dirt(a: GSWeaponArsenal, step: Array, tick: int) -> void:
	var ticks := int(step[1])
	match int(step[0]):
		0:
			var _shots := _drive(a, tick, ticks, true)
		1:
			var _r := a.begin_reload(tick)
			var _idle := _drive(a, tick + 1, ticks, false)
		2:
			var all := a.slots()
			if not all.is_empty():
				var _s := a.select(all[int(step[2]) % all.size()], tick)
			var _idle := _drive(a, tick + 1, ticks, false)
		3:
			var def := a.current_def()
			if def != null and def.ammo_type != &"":
				var _taken := a.ammo().take(def.ammo_type, ticks)
			var _shots := _drive(a, tick, 1, true)
		_:
			var _idle := _drive(a, tick, ticks, false)


## "" when every behaviour [param kept] holds has the members of [param old]'s (a new instance each), else the first
## difference. [member GSWeaponBehaviour.arsenal] is each one's own carrier.
func _regive_members(old: GSWeaponArsenal, kept: GSWeaponArsenal, trial: int) -> String:
	for slot in old.slots():
		var ow := old.weapons_in(slot)
		var kw := kept.weapons_in(slot)
		if ow.size() != kw.size():
			return "trial %d slot %d: %d vs %d weapons" % [trial, slot, ow.size(), kw.size()]
		for i in ow.size():
			var ob := ow[i].behaviour
			var kb := kw[i].behaviour
			if ob.get_script() != kb.get_script():
				return "trial %d slot %d: scripts differ" % [trial, slot]
			for p: Dictionary in ob.get_property_list():
				if not (int(p["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE):
					continue
				var name: String = p["name"]
				var ov: Variant = ob.get(name)
				var kv: Variant = kb.get(name)
				if name == "arsenal":
					if ov != old or kv != kept:
						return "trial %d slot %d: arsenal not its own" % [trial, slot]
				elif ov is Object or kv is Object:
					if not is_same(ov, kv):
						return "trial %d slot %d %s: %s vs %s" % [trial, slot, name, str(ov), str(kv)]
				elif var_to_str(ov) != var_to_str(kv):
					return "trial %d slot %d %s: %s vs %s" % [trial, slot, name, var_to_str(ov), var_to_str(kv)]
	return ""


## A table that keeps what [method GSWeaponArsenal.lane_push] writes.
class LaneTable:
	extends RefCounted
	var kept := PackedInt64Array()
	var writes := 0

	func write_lane(_row: int, row: PackedInt64Array) -> bool:
		kept = row.duplicate()
		writes += 1
		return true


## API 81: a table fed only by lane_push holds the row lane_for reads, every tick, and rest writes nothing.
func _test_lane_push() -> void:
	_section("lane_push")

	var a := _arsenal()
	var table := LaneTable.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 81
	var ids: Array[StringName] = [&"rifle", &"pistol"]
	var snaps: Array[Dictionary] = [a.snapshot()]
	var bad := ""
	var tick := 0
	for trial: int in 400:
		var op := rng.randi_range(0, 6)
		match op:
			0: a.give(ids[rng.randi_range(0, 1)])
			1: a.take(rng.randi_range(1, 3))
			2: a.select(rng.randi_range(1, 3), tick)
			3: a.restore(snaps[rng.randi_range(0, snaps.size() - 1)])
			4: a.begin_reload(tick)
			5: snaps.append(a.snapshot())
			6: a.disabled = not a.disabled
		for step: int in 6:
			_drive(a, tick, 1, op == 2)
			tick += 1
			a.lane_push(table, 0)
			var pushed := table.kept
			a.lane_refresh()
			if bad == "" and pushed != a.lane_row:
				bad = "trial %d op %d: table %s, arsenal %s" % [trial, op, pushed, a.lane_row]
			a.lane_push(table, 0)
	_check(bad == "", "a table fed by lane_push holds the arsenal's row on every tick (%d writes)" % table.writes, bad)
	var before := table.writes
	for i in 20:
		a.lane_push(table, 0)
	_check(table.writes == before, "an arsenal nothing wrote to pushes nothing", str(table.writes - before))
	_check(a.lane_push(table, 0, true) and table.writes == before + 1, "a new row is written when asked")
	_done()
