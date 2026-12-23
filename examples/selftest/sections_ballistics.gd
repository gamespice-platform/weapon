extends "sections_rules.gd"

## Ballistics, simulated bullets and ammunition hit-zone sections of the suite.

func _test_ballistics() -> void:
	_section("ballistic trajectory")
	var b := GSWeaponBallistics.new()
	b.muzzle_velocity = 800.0
	b.max_range = 1200.0
	_check(GSWeaponTrajectory.is_simulated(b) and not GSWeaponTrajectory.is_simulated(GSWeaponBallistics.new()), "velocity 0 stays hitscan")
	var carbine := GSWeaponBallistics.new()
	carbine.muzzle_velocity = 350.0
	var sniper := GSWeaponBallistics.new()
	sniper.muzzle_velocity = 900.0
	sniper.drag = 0.0002
	sniper.max_range = 1200.0
	var last := {}
	for w in [carbine, b, sniper]:
		var d100 := GSWeaponTrajectory.drop_at(w, 100.0)
		var d300 := GSWeaponTrajectory.drop_at(w, 300.0)
		_check(d300.drop > d100.drop and d100.drop > 0.0, "drop grows with range", "%f %f" % [d100.drop, d300.drop])
		_check(d300.time > d100.time and d300.speed < w.muzzle_velocity, "it takes time and slows")
		last = d300
	var nodrag := GSWeaponBallistics.new()
	nodrag.muzzle_velocity = 500.0
	nodrag.drag = 0.0
	var t100 := GSWeaponTrajectory.drop_at(nodrag, 100.0)
	_close(t100.drop, 0.5 * 9.8 * 0.2 * 0.2, "no drag: drop is g*t^2/2 at t = 0.2 s", 0.04)
	var wall := func(from: Vector3, to: Vector3) -> Dictionary:
		if from.z > -400.0 and to.z <= -400.0:
			return {"position": Vector3(from.x, from.y, -400.0)}
		return {}
	var shot := GSWeaponTrajectory.fly(Vector3.ZERO, Vector3(0, 0, -1), sniper, wall)
	_check(not shot.hit.is_empty(), "a bullet at 900 m/s does not tunnel a paper-thin wall at 400 m")
	_close(shot.position.z, -400.0, "and stops on it")
	var open_shot := GSWeaponTrajectory.fly(Vector3.ZERO, Vector3(0, 0, -1), sniper, Callable())
	_check(open_shot.hit.is_empty() and open_shot.distance >= sniper.max_range - 1.0, "with nothing in the way it runs out at max range")
	var again := GSWeaponTrajectory.fly(Vector3.ZERO, Vector3(0, 0, -1), sniper, wall)
	_check(again.position == shot.position and again.time == shot.time, "the flight is deterministic")
	var fb := GSWeaponBallistics.new()
	fb.max_range = 100.0
	fb.falloff_start = 20.0
	fb.falloff_min = 0.5
	_close(GSWeaponTrajectory.falloff(fb, 10.0) + GSWeaponTrajectory.falloff(fb, 100.0), 1.5, "falloff: full inside, half at max range")
	fb.penetration = 0.4
	_close(GSWeaponTrajectory.through(fb, 0.1), 0.75, "a thin wall costs a quarter")
	_close(GSWeaponTrajectory.through(fb, 0.5), 0.0, "a thick one stops it")
	var pitch := GSWeaponTrajectory.solve_pitch(sniper, 300.0, 0.0)
	_check(pitch > 0.0 and pitch < 0.02, "the solver raises the bore for drop", str(pitch))
	var aim := GSWeaponTrajectory.lead(sniper, Vector3.ZERO, Vector3(0, 0, -300), Vector3(5, 0, 0))
	_check(aim.x > 1.0 and aim.y > 0.0, "bots lead a mover and hold over for drop", str(aim))
	_check(is_nan(GSWeaponTrajectory.solve_pitch(carbine, 100000.0)), "out of reach has no solution")
	_close(GSWeaponTrajectory.holdover(sniper, 100.0, 100.0), 0.0, "holdover is nothing at the zero", 0.00001)
	var h300 := GSWeaponTrajectory.holdover_mils(sniper, 100.0, 300.0)
	var h600 := GSWeaponTrajectory.holdover_mils(sniper, 100.0, 600.0)
	_check(h300 > 0.0 and h600 > h300 * 2.0, "holdover grows with range", "%f %f" % [h300, h600])
	_check(GSWeaponTrajectory.holdover_mils(sniper, 300.0, 300.0) == 0.0 and GSWeaponTrajectory.holdover_mils(sniper, 300.0, 100.0) < 0.0, "a longer zero holds under for near targets")
	var marks := GSWeaponTrajectory.holdover_marks(sniper, 100.0, PackedFloat32Array([100.0, 300.0, 100000.0]))
	_check(marks.size() == 3 and marks[1]["range"] == 300.0 and is_nan(marks[2]["mils"]), "reticle marks per range, NAN out of reach")
	var rb := GSWeaponBallistics.new()
	rb.ricochet_chance = 0.5
	var flat := Vector3.UP
	var graze := Vector3(1, -0.1, 0).normalized()
	var r := GSWeaponTrajectory.ricochet(rb, graze, flat, 0.1)
	_check(r.ricochet and r.dir.y > 0.0 and is_equal_approx(r.dir.x, graze.x) and r.speed_scale < 1.0, "a shallow hit with a low roll bounces and loses speed")
	_check(not GSWeaponTrajectory.ricochet(rb, graze, flat, 0.9).ricochet, "a high roll does not")
	_check(not GSWeaponTrajectory.ricochet(rb, Vector3(0.3, -1, 0).normalized(), flat, 0.0).ricochet, "a steep hit never bounces")
	_check(not GSWeaponTrajectory.ricochet(GSWeaponBallistics.new(), graze, flat, 0.0).ricochet, "chance 0 never bounces")
	_check(not GSWeaponTrajectory.ricochet(rb, Vector3(1, 0.1, 0).normalized(), flat, 0.0).ricochet, "leaving the surface is not a hit")
	_check(GSWeaponTrajectory.ricochet(rb, graze, flat, 0.1) == r, "same roll, same bounce")
	_done()


func _test_bullets() -> void:
	_section("ballistic bullets and rules")
	var rules := GSWeaponBallisticsRules.new()
	_check(not rules.enabled, "ballistics default OFF")
	var b := GSWeaponBallistics.new()
	b.muzzle_velocity = 600.0
	b.max_range = 500.0
	b.tracer_interval = 2
	b.falloff_start = 0.0
	b.falloff_min = 0.5
	var bullets := GSWeaponBullets.new()
	bullets.rules = rules
	bullets.tick_rate = 60
	add_child(bullets)
	_check(bullets.spawn(1, Vector3.ZERO, Vector3(0, 0, -1), b) == 0, "off: spawn refuses, weapon stays hitscan")
	_check(rules.set_cvar("sv_ballistics", "1") and rules.enabled, "sv_ballistics switches it on")
	_check(not rules.set_cvar("sv_nonsense", "1"), "unknown cvar refused")
	_check(rules.set_cvar("sv_ballistics_max_bullets", "3") and rules.max_bullets == 3.0, "cap is a cvar")
	var hitscan := GSWeaponBallistics.new()
	_check(bullets.spawn(1, Vector3.ZERO, Vector3(0, 0, -1), hitscan) == 0, "velocity 0 stays hitscan when on")
	var log := {"hits": [], "rewinds": [], "restores": 0, "tracers": 0}
	bullets.cast_fn = func(from: Vector3, to: Vector3, _o: int) -> Dictionary:
		if from.z > -100.0 and to.z <= -100.0:
			return {"position": Vector3(from.x, from.y, -100.0)}
		return {}
	bullets.rewind_fn = func(t: float) -> void: log.rewinds.append(t)
	bullets.restore_fn = func() -> void: log.restores += 1
	bullets.hit.connect(func(id: int, _o: int, _i: Dictionary, d: float, m: float, _b: GSWeaponBallistics) -> void: log.hits.append([id, d, m]))
	bullets.tracer.connect(func(_id: int, _f: Vector3, _t: Vector3) -> void: log.tracers += 1)
	var id1 := bullets.spawn(1, Vector3.ZERO, Vector3(0, 0, -1), b, 6.0)
	var id2 := bullets.spawn(1, Vector3.ZERO, Vector3(0, 0, -1), b, 0.0)
	var id3 := bullets.spawn(2, Vector3.ZERO, Vector3(0, 0, -1), b)
	_check(id1 > 0 and id2 > id1 and id3 > id2 and bullets.count() == 3, "three bullets in flight")
	_check(bullets.spawn(2, Vector3.ZERO, Vector3(0, 0, -1), b) == 0, "the cap holds")
	bullets.step(100.0)
	_check(log.hits.is_empty(), "600 m/s takes more than one tick to cross 100 m")
	for t in range(1, 12):
		bullets.step(100.0 + t)
	_check(log.hits.size() == 3 and bullets.count() == 0, "all three hit the wall and are gone", str(log.hits.size()))
	_check(log.hits[0][1] > 99.0 and log.hits[0][1] < 101.0, "at 100 m")
	_check(log.hits[0][2] < 1.0 and log.hits[0][2] > 0.5, "with the falloff multiplier", str(log.hits[0][2]))
	_check(log.rewinds.size() > 0 and is_equal_approx(log.rewinds[0], 94.0), "the lagged bullet rewound to now minus its lag", str(log.rewinds))
	_check(log.restores == log.rewinds.size(), "every rewind restored")
	_check(log.tracers > 0, "every second bullet of an owner is a tracer")
	rules.set_cvar("sv_ballistics_max_bullets", "512")
	rules.set_cvar("sv_ballistics_velocity", "2")
	var fast := bullets.spawn(1, Vector3.ZERO, Vector3(0, 0, -1), b)
	var before: int = log.hits.size()
	bullets.step(200.0)
	bullets.step(201.0)
	_check(log.hits.size() > before or bullets.count() == 1, "the velocity multiplier applies", str(fast))
	var expired := {"n": 0}
	bullets.expired.connect(func(_id: int) -> void: expired.n += 1)
	bullets.cast_fn = Callable()
	for t in range(0, 40):
		bullets.step(300.0 + t)
	_check(expired.n >= 1 and bullets.count() == 0, "past max range it expires")
	var many := 0
	rules.set_cvar("sv_ballistics_velocity", "1")
	for i in 400:
		many += 1 if bullets.spawn(i % 20, Vector3.ZERO, Vector3(0, 0, -1), b) > 0 else 0
	var t0 := Time.get_ticks_usec()
	bullets.step(400.0)
	var us := Time.get_ticks_usec() - t0
	_check(many == 400 and us < 100000, "400 bullets step in one node, cheaply", "%d us" % us)
	_done()


func _test_tracer_streak() -> void:
	_section("tracers fly as a streak")
	var tr := GSWeaponTracers.new()
	add_child(tr)
	tr.speed = 400.0
	tr.streak_length = 1.5
	tr.min_seconds = 0.03
	_check(is_equal_approx(tr.lifetime(100.0), 0.25), "a 100 m tracer flies for 0.25 s at 400 m/s", str(tr.lifetime(100.0)))
	_check(is_equal_approx(tr.lifetime(2.0), 0.03), "a close hit still shows min_seconds")
	var start := tr.span_at(100.0, 0.0)
	_check(is_equal_approx(start.x, 0.0) and is_equal_approx(start.y, 0.015), "it starts at the muzzle, streak_length long", str(start))
	var mid := tr.span_at(100.0, 0.1)
	_check(is_equal_approx(mid.y - mid.x, 0.015) and mid.x > 0.3 and mid.x < 0.5, "mid-flight it is a short streak, not the whole line", str(mid))
	_check(is_equal_approx(tr.span_at(100.0, 1.0).y, 1.0), "the head stops at the target")
	_check(tr.span_at(1.0, 0.0) == Vector2(0.0, 1.0), "a segment shorter than the streak shows whole")
	tr.add(1, Vector3.ZERO, Vector3(0, 0, -100.0))
	tr._process(0.1)
	_check(tr.count() == 1, "still flying at 0.1 s")
	tr._process(0.2)
	_check(tr.count() == 0, "gone on arrival")
	tr.speed = 0.0
	tr.life = 0.12
	_check(tr.span_at(100.0, 0.05) == Vector2(0.0, 1.0) and is_equal_approx(tr.lifetime(100.0), 0.12), "speed 0 keeps the whole line for life")
	tr.max_segments = 0
	for i in 300:
		tr.add(i, Vector3.ZERO, Vector3(0, 0, -10.0))
	_check(tr.count() == 300, "max_segments 0 keeps every segment")
	tr.queue_free()
	_done()


## The same segments through GameSpice Sim's ribbons and the script's: as many fly after each step, in the same box.
func _test_tracer_native() -> void:
	_section("native tracers fly as the script's do")
	var was := GSWeaponTracers.native_tracers
	var pair: Array[GSWeaponTracers] = []
	for native: bool in [false, true]:
		GSWeaponTracers.native_tracers = native
		var tr := GSWeaponTracers.new()
		add_child(tr)
		tr.set_process(false)
		tr.speed = 400.0
		tr.streak_length = 1.5
		tr.min_seconds = 0.03
		tr.max_segments = 24
		for i in 30:
			tr.add(i, Vector3(i, 0, 0), Vector3(i, float(i % 3), -5.0 - 4.0 * i))
		pair.append(tr)
	GSWeaponTracers.native_tracers = was
	# CI has no gs-sim; anywhere else a missing class is a failure, not script against script.
	_check(pair[0]._native == null and (pair[1]._native != null or OS.has_environment("CI")), "gs-sim draws one of the two")
	var apart := ""
	for step in 24:
		for tr in pair:
			tr._process(0.016)
		var boxes: Array[AABB] = []
		for tr in pair:
			boxes.append(tr._mesh.get_aabb() if tr._mesh.get_surface_count() > 0 else AABB())
		if apart == "" and (pair[0].count() != pair[1].count() or boxes[0].position.distance_to(boxes[1].position) > 0.02 or boxes[0].size.distance_to(boxes[1].size) > 0.02):
			apart = "step %d: script %d %s, native %d %s" % [step, pair[0].count(), boxes[0], pair[1].count(), boxes[1]]
	_check(apart == "", "as many segments in the same box after every step", apart)
	_check(pair[0].count() == 0 and pair[1].count() == 0, "and all of them arrive")
	for tr in pair:
		tr.queue_free()
	_done()


## The shot an arsenal makes, as text, with the given ballistics rules and muzzle velocity.
func _shot_text(rules: GSWeaponBallisticsRules, velocity: float) -> Array:
	var a := _arsenal()
	a.give(&"rifle")
	a.ballistics_rules = rules
	((a.catalogue.get_def(&"rifle") as GSWeaponDef).tuning as GSWeaponBallistics).muzzle_velocity = velocity
	var o := a.simulate_tick(_cmd(true), _ctx(10), null)
	var shot: GSShot = o.shots[0]
	var text := "%s|%s|%s|%s|%s|%s|%s|%s" % [shot.origin, shot.direction, shot.spread, shot.pellets, shot.damage, shot.max_range, o.recoil, shot.pellet_count]
	var deferred := shot.deferred
	_drop(a)
	return [text, deferred]


func _test_hitscan_unchanged() -> void:
	_section("hitscan is unchanged with ballistics off")
	var base := _shot_text(null, 0.0)
	var off := GSWeaponBallisticsRules.new()
	_check(_shot_text(off, 0.0) == base, "rules present but off: identical shot")
	_check(_shot_text(off, 800.0) == base, "rules off, weapon has a velocity: identical shot")
	var on := GSWeaponBallisticsRules.new()
	on.enabled = true
	_check(_shot_text(on, 0.0) == base, "rules on, no velocity: identical shot")
	var fast := _shot_text(on, 800.0)
	_check(fast[1] and not base[1], "rules on and a velocity: the shot is deferred to a bullet")
	_check(fast[0] == base[0], "and is otherwise the same shot")
	var recoil := GSWeaponRecoilRules.new()
	_check(recoil is GSWeaponCvarRules and recoil.cvar_name(&"enabled") == "sv_recoil" and recoil.cvar_name(&"scale") == "sv_recoil_scale", "recoil rules keep their cvar names on the shared base")
	_check(recoil.set_cvar("sv_recoil_scale", "2") and recoil.scale == 2.0, "and still set from cvars")
	_check(recoil.describe().has("scale"), "and describe")
	_done()


func _bridge_target(z: float) -> Node3D:
	var body := Node3D.new()
	body.position = Vector3(0.0, 0.0, z)
	var health := GSHealth.new()
	health.max_health = 100.0
	health.regen_per_second = 0.0
	body.add_child(health)
	var set_node := GSHitboxSet.new()
	set_node.bounds_offset = Vector3(0.0, 0.9, 0.0)
	set_node.bounds_radius = 1.4
	var chest := GSHitbox.new()
	chest.group = GSHitGroup.CHEST
	chest.shape = GSHitbox.Shape.CAPSULE
	chest.radius = 0.4
	chest.height = 1.6
	chest.position = Vector3(0.0, 1.0, 0.0)
	set_node.add_child(chest)
	body.add_child(set_node)
	add_child(body)
	return body


func _bridge_shot(tick: int, pellets: int, dir: Vector3 = Vector3.FORWARD) -> GSShot:
	var shot := GSShot.make(&"rifle", 1, tick, 0)
	shot.origin = Vector3(0.0, 1.0, 0.0)
	shot.direction = dir
	shot.pellet_count = pellets
	shot.fixed_pattern = true
	shot.damage = 20.0
	shot.max_range = 200.0
	shot.deferred = true
	shot.scatter()
	return shot


func _bridge_lag(manager: GSCombatManager, bridge: GSWeaponBulletBridge, victim: Node3D, health: GSHealth, hits: Array, b: GSWeaponBallistics) -> void:
	# Lag compensation: the target has since stepped aside; the shooter saw it in line at tick 100.
	health.health = 100.0
	hits.clear()
	victim.position.x = 5.0
	var rewinds: Array = []
	manager.rewind_fn = func(t: float) -> void:
		rewinds.append(t)
		victim.position.x = 0.0 if t < 112.0 else 5.0
	manager.restore_fn = func() -> int:
		victim.position.x = 5.0
		return 0
	var lagged := _bridge_shot(106, 1)
	var _l := bridge.resolve_shot(lagged, b, 100.0)
	for t in range(1, 12):
		bridge.tick(106.0 + t)
	_check(hits.size() == 1 and health.health == 80.0, "a lag-compensated bullet hits where the shooter saw the target", str(hits.size()))
	_check(not rewinds.is_empty() and victim.position.x == 5.0, "and the world is restored afterwards")
	hits.clear()
	health.health = 100.0
	manager.rewind_fn = Callable()
	var _n := bridge.resolve_shot(_bridge_shot(106, 1), b, -1.0)
	for t in range(1, 12):
		bridge.tick(106.0 + t)
	_check(hits.is_empty() and health.health == 100.0, "the same shot without lag compensation misses")


func _test_bullet_bridge() -> void:
	_section("bullet bridge against a real combat manager")
	var manager := GSCombatManager.new()
	manager.register_service = false
	manager.trace = GSTraceFlat.with_floor(0.0)
	manager.rules = GSDamageRules.new()
	manager.config = GSCombatConfig.new()
	manager.config.tick_rate = 64
	add_child(manager)
	var victim := _bridge_target(-30.0)
	var set_node: GSHitboxSet = null
	for c in victim.get_children():
		if c is GSHitboxSet:
			set_node = c
	set_node.register_with(manager, 2)
	var health: GSHealth = null
	for c in victim.get_children():
		if c is GSHealth:
			health = c
	manager.register_health(2, health)
	_check(manager.entity_id_of(victim) == 0 or manager.entity_id_of(victim) == 2, "entity_id_of is public")

	var rules := GSWeaponBallisticsRules.new()
	rules.enabled = true
	var b := GSWeaponBallistics.new()
	b.muzzle_velocity = 600.0
	b.bullet_gravity = 0.0
	b.drag = 0.0
	b.max_range = 200.0
	var bridge := GSWeaponBulletBridge.new()
	add_child(bridge)
	bridge.setup(manager, rules, 64)
	var hits: Array = []
	bridge.bullet_hit.connect(func(_id: int, d: GSDamage) -> void: hits.append(d))

	var shot := bridge.resolve_shot(_bridge_shot(100, 1), b, -1.0)
	_check(shot.deferred and bridge.bullets.count() == 1 and hits.is_empty(), "a deferred shot launches a bullet and does no damage yet")
	for t in range(1, 12):
		bridge.tick(100.0 + t)
	_check(hits.size() == 1 and bridge.bullets.count() == 0, "the bullet hits the target and is gone", str(hits.size()))
	_check(health.health == 80.0, "damage applied once", str(health.health))
	_check(hits[0].victim == 2 and hits[0].hit_group == GSHitGroup.CHEST and hits[0].distance > 28.0, "to the right victim, group and distance")

	hits.clear()
	var _miss := bridge.resolve_shot(_bridge_shot(110, 1, Vector3(0.5, 0.0, -1.0)), b, -1.0)
	for t in range(1, 40):
		bridge.tick(110.0 + t)
	_check(hits.is_empty() and health.health == 80.0 and bridge.bullets.count() == 0, "a bullet aimed away misses and expires")

	var _two := bridge.resolve_shot(_bridge_shot(120, 3), b, -1.0)
	_check(bridge.bullets.count() == 3, "three pellets, three bullets")
	for t in range(1, 12):
		bridge.tick(120.0 + t)
	_check(hits.size() >= 1 and hits.size() <= 3 and bridge.bullets.count() == 0, "pellets resolve", str(hits.size()))
	var expected := 80.0 - 20.0 * hits.size()
	_check(is_equal_approx(health.health, expected), "each hitting pellet damages once", "%s vs %s" % [health.health, expected])

	_bridge_lag(manager, bridge, victim, health, hits, b)

	rules.enabled = false
	health.health = 100.0
	victim.position.x = 0.0
	manager.restore_fn = Callable()
	var hitscan := _bridge_shot(130, 1)
	hitscan.deferred = false
	var flying := bridge.bullets.count()
	var _plain := bridge.resolve_shot(hitscan, b, -1.0)
	_check(bridge.bullets.count() == flying and health.health == 80.0, "switched off, the bridge is plain hitscan", str(health.health))
	_done()


func _ammo_loaded_round() -> void:
	var a := _arsenal()
	a.give(&"rifle")
	var rifle_id: StringName = a.current().def.id
	_check(a.ammo_of(rifle_id) == &"", "no round loaded by default")
	a.load_ammo(rifle_id, &"ap")
	_check(a.ammo_of(rifle_id) == &"ap", "load_ammo selects the round")
	var on := GSWeaponBallisticsRules.new()
	on.enabled = true
	a.ballistics_rules = on
	((a.catalogue.get_def(&"rifle") as GSWeaponDef).tuning as GSWeaponBallistics).muzzle_velocity = 800.0
	var o := a.simulate_tick(_cmd(true), _ctx(10), null)
	var fired: GSShot = o.shots[0]
	_check(fired.deferred and fired.get_meta(&"ammo", &"") == &"ap", "a simulated shot carries the loaded round")
	_drop(a)
	var off := _arsenal()
	off.give(&"rifle")
	off.load_ammo(&"rifle", &"ap")
	var o2 := off.simulate_tick(_cmd(true), _ctx(10), null)
	_check(not (o2.shots[0] as GSShot).has_meta(&"ammo"), "ballistics off: the shot is untouched by ammo")
	_drop(off)


func _ammo_penetration() -> void:
	var fmj := GSWeaponAmmoType.from_flat(&"fmj", {"penetration": 0.8, "materials": "wood:0.5, steel:6", "guns": "rifle, smg"})
	_check(fmj.materials == {&"wood": 0.5, &"steel": 6.0} and fmj.guns == PackedStringArray(["rifle", "smg"]), "an ammo profile parses its material table and gun list")
	var pen := fmj.make_penetration()
	_check(pen != null and is_equal_approx(pen.resistance_of(&"steel"), 6.0) and is_equal_approx(pen.resistance_of(&"glass"), 1.0), "and builds the penetration a shot carries")
	_check(is_equal_approx(pen.resistance_of(&"fence"), 0.5), "a profile silent on fence passes it cheaply by default")
	var own := GSWeaponAmmoType.from_flat(&"own", {"penetration": 0.5, "materials": "fence:2"}).make_penetration()
	_check(is_equal_approx(own.resistance_of(&"fence"), 2.0), "a profile that lists fence keeps its own value")
	var lost := 1.0 - pen.strength(pen.power - pen.wall_cost(0.1, &"fence"))
	_check(lost > 0.0 and lost < 0.1, "10 cm of fence costs a rifle round under a tenth of its damage")
	_check(GSWeaponAmmoType.from_flat(&"blank", {}).make_penetration() == null, "a round with no penetration power passes nothing")
	var types := GSWeaponAmmoTypes.new()
	var ball := GSWeaponAmmoType.from_flat(&"ball", {"penetration": 0.2, "default": true})
	types.add(fmj)
	types.add(ball)
	_check(types.type_for_weapon(&"rifle") == fmj and types.type_for_weapon(&"pistol") == ball, "one profile serves several guns, the default serves the rest")
	var a := _arsenal()
	a.give(&"rifle")
	var rifle_id: StringName = a.current().def.id
	_check(not (a.simulate_tick(_cmd(true), _ctx(10), null).shots[0] as GSShot).penetration, "without ammo profiles a shot carries no penetration")
	_drop(a)
	var b := _arsenal()
	b.ammo_types = types
	b.give(&"rifle")
	var fired: GSShot = b.simulate_tick(_cmd(true), _ctx(10), null).shots[0]
	_check(fired.penetration != null and is_equal_approx(fired.penetration.power, 0.8) and rifle_id == &"rifle", "with them the shot carries its gun's round")
	_drop(b)


## Loads real profile files through make_set and load_set: the dictionary level load_set reads once went wrong.
func _ammo_profile_files() -> void:
	var root := OS.get_temp_dir().path_join("dw_ammo_%d" % Time.get_ticks_usec())
	var dir := root.path_join("addons/demo/ammo")
	DirAccess.make_dir_recursive_absolute(dir)
	var f := FileAccess.open(dir.path_join("belt.yml"), FileAccess.WRITE)
	f.store_string("name: \"Belt\"\npenetration: 0.5\nmaterials: \"glass:0.1,concrete:2.5\"\nricochet_materials: \"concrete,metal\"\nricochet_angle: 12\nricochet_keep: 0.4\nguns: \"minigun\"\n")
	f.close()
	var set := GSWeaponAmmoTypes.make_set("demo", "g", PackedStringArray([root]))
	var types := GSWeaponAmmoTypes.new()
	_check(types.load_set(set) == 1, "load_set loads the ammo profile file")
	var belt := types.get_type(&"belt")
	_check(belt != null and is_equal_approx(belt.penetration, 0.5) and belt.display_name == "Belt", "its numbers and name come from the file")
	_check(belt != null and is_equal_approx(float(belt.materials.get(&"concrete", 0.0)), 2.5) and belt.guns.has("minigun"), "the material map and gun list are read")
	var pen: GSPenetration = belt.make_penetration() if belt != null else null
	_check(pen != null and pen.ricochets(&"metal", 10.0) and not pen.ricochets(&"metal", 20.0) and not pen.ricochets(&"glass", 10.0), "ricochet fields reach the GSPenetration")
	_check(pen != null and is_equal_approx(pen.ricochet_keep, 0.4), "and the kept share")
	_check(pen != null and pen.speed == 0.0 and pen.reference_speed == 0.0 and is_equal_approx(pen.speed_factor(0.5), 1.0), "speed fields default to off")
	var fast := GSWeaponAmmoType.from_flat(&"fast", {"penetration": 1.0, "speed": 800.0, "reference_speed": 400.0})
	var fpen := fast.make_penetration()
	_check(fpen != null and is_equal_approx(fpen.speed, 800.0) and is_equal_approx(fpen.reference_speed, 400.0), "speed and reference_speed reach the GSPenetration")
	_check(fpen != null and is_equal_approx(fpen.speed_factor(1.0), 0.5), "a round at twice the reference speed pays half")
	_check(GSWeaponAmmoType.from_flat(&"neg", {"speed": -5.0}).speed == 0.0, "a negative speed clamps to off")
	set.clear_cache()


func _test_ammo_hitzones() -> void:
	_section("ammo types and hit-zone armour")
	var types := GSWeaponAmmoTypes.new()
	var ap := GSWeaponAmmoType.from_flat(&"ap", {"damage": 1.5, "velocity": 0.5, "armour_pierce": 2.0})
	types.add(ap)
	types.add(GSWeaponAmmoType.from_flat(&"ball", {}))
	_check(ap.armour_pierce == 1.0 and types.ids() == [&"ap", &"ball"], "pierce clamps, ids sorted")
	_check(GSWeaponAmmoTypes.schema().size() == 20 and GSWeaponAmmoTypes.profile_schemas().has("ammo"), "ammo is a profile kind")
	_check(types.get_type(&"nope") == null, "an unknown round is null")
	var base := GSWeaponBallistics.new()
	base.muzzle_velocity = 600.0
	base.drag = 0.001
	_check(types.get_type(&"ball").apply_to(base) == base, "a neutral round flies the weapon's own tuning")
	var slow := ap.apply_to(base)
	_check(slow != base and slow.muzzle_velocity == 300.0 and base.muzzle_velocity == 600.0, "a round scales a copy, never the weapon")
	var zones := GSWeaponHitzones.from_flat({"head": 0.5, "chest": 0.4})
	_check(is_equal_approx(zones.multiplier(GSHitGroup.HEAD, null), 0.5) and zones.multiplier(GSHitGroup.LEG, null) == 1.0, "armour only on listed zones")
	_check(is_equal_approx(zones.multiplier(GSHitGroup.HEAD, null, 1.0), 1.0) and is_equal_approx(zones.multiplier(GSHitGroup.HEAD, null, 0.5), 0.75), "piercing ignores armour")
	zones.presence_fn = func(_e: Node) -> float: return 0.0
	_check(zones.multiplier(GSHitGroup.HEAD, null) == 1.0, "a victim with no armour on takes full damage")
	zones.presence_fn = Callable()

	_ammo_profile_files()
	_ammo_loaded_round()
	_ammo_penetration()

	var manager := GSCombatManager.new()
	manager.register_service = false
	manager.trace = GSTraceFlat.with_floor(0.0)
	manager.rules = GSDamageRules.new()
	manager.config = GSCombatConfig.new()
	manager.config.tick_rate = 64
	add_child(manager)
	var victim := _bridge_target(-30.0)
	var set_node: GSHitboxSet = null
	var health: GSHealth = null
	for c in victim.get_children():
		if c is GSHitboxSet:
			set_node = c
		if c is GSHealth:
			health = c
	set_node.register_with(manager, 2)
	manager.register_health(2, health)
	var rules := GSWeaponBallisticsRules.new()
	rules.enabled = true
	var b := GSWeaponBallistics.new()
	b.muzzle_velocity = 600.0
	b.bullet_gravity = 0.0
	b.drag = 0.0
	var bridge := GSWeaponBulletBridge.new()
	add_child(bridge)
	bridge.setup(manager, rules, 64)
	var fly := func(tick: int, round_id: StringName) -> int:
		var s := _bridge_shot(tick, 1)
		if round_id != &"":
			s.set_meta(&"ammo", round_id)
		var _r := bridge.resolve_shot(s, b, -1.0)
		var n := 0
		while bridge.bullets.count() > 0 and n < 60:
			n += 1
			bridge.tick(float(tick + n))
		return n
	var _plain: int = fly.call(100, &"")
	_check(health.health == 80.0, "no ammo or zones configured: unchanged damage", str(health.health))
	health.health = 100.0
	bridge.ammo_types = types
	bridge.hitzones = GSWeaponHitzones.from_flat({"chest": 0.5})
	var _n0: int = fly.call(200, &"")
	_check(is_equal_approx(health.health, 90.0), "chest armour halves the damage", str(health.health))
	health.health = 100.0
	var fast_ticks: int = fly.call(300, &"ball")
	_check(is_equal_approx(health.health, 90.0), "a neutral round changes nothing", str(health.health))
	health.health = 100.0
	var slow_ticks: int = fly.call(400, &"ap")
	_check(is_equal_approx(health.health, 100.0 - 20.0 * 1.5), "armour-piercing: damage x1.5, armour ignored", str(health.health))
	_check(slow_ticks > fast_ticks, "and the slower round takes longer to arrive", "%d vs %d" % [slow_ticks, fast_ticks])
	health.health = 100.0
	var _unknown: int = fly.call(500, &"mystery")
	_check(is_equal_approx(health.health, 90.0), "an unknown round id changes nothing", str(health.health))
	_done()


## Two bridges over one physics world and one crowd, one flying natively, must raise the same signals and hold the same rows.
func _test_bullet_native() -> void:
	_section("native bullets fly as the script's do")
	var manager := GSCombatManager.new()
	manager.register_service = false
	manager.trace = GSTracePhysics.for_world(get_viewport().find_world_3d())
	manager.rules = GSDamageRules.new()
	manager.config = GSCombatConfig.new()
	add_child(manager)
	var crowd: Array[Node3D] = []
	for i in 6:
		var body := _bridge_target(-15.0 - 9.0 * i)
		body.position.x = float(i % 3) - 1.0
		for c in body.get_children():
			if c is GSHitboxSet:
				c.register_with(manager, 2 + i)
		crowd.append(body)
	var was := GSWeaponBullets.native_flight
	var logs: Array[Array] = [[], []]
	var rows: Array[Array] = [[], []]
	var pair: Array[GSWeaponBullets] = []
	for k in 2:
		GSWeaponBullets.native_flight = k == 1
		var bullets := _native_bullets(manager, logs[k])
		for t in 60:
			bullets.step(100.0 + t)
			rows[k].append([bullets._ids, bullets._pos, bullets._vel, bullets._dist].duplicate(true))
		pair.append(bullets)
	GSWeaponBullets.native_flight = was
	# CI has no gs-sim; anywhere else a missing class is a failure, not script against script.
	_check(pair[0]._native == null and (pair[1]._native != null or OS.has_environment("CI")), "gs-sim flies one of the two")
	_check(rows[0] == rows[1], "every bullet is in the same place, to the bit, after every tick")
	_check(logs[0] == logs[1], "the same hits, ends, tracers and rewinds in the same order", "%d and %d" % [logs[0].size(), logs[1].size()])
	var kinds := {}
	for row: Array in logs[0]:
		kinds[row[0]] = true
	_check(kinds.size() == 4 and pair[0].count() == 0, "with some of each, and none left flying", str(kinds.keys()))
	for bullets in pair:
		bullets.get_parent().queue_free()
	for body in crowd:
		body.queue_free()
	manager.queue_free()
	_done()


## A trace whose observer acts on one small ball, and says so while [member told] is set.
class WatchedTrace extends GSTracePhysics:
	const AT := Vector3(0.3, 0.9, -20.0)
	const RADIUS := 0.5
	var told := true
	var heard: Array = []

	func _init() -> void:
		ray_observer = func(from: Vector3, dir: Vector3, dist: float) -> void:
			var near := Geometry3D.get_closest_point_to_segment(AT, from, from + dir * dist)
			if near.distance_to(AT) <= RADIUS:
				heard.append([from, dir, dist])

	func watched_bounds() -> Array:
		return [PackedVector3Array([AT]), PackedFloat64Array([RADIUS])] if told else []


## An observer hears the same rays near what it watches when the rest fly natively, and all fly in script when it cannot say.
func _test_bullet_watched() -> void:
	_section("an observed trace keeps the native flight when it says what it watches")
	var trace := WatchedTrace.new()
	trace.bind(get_viewport().find_world_3d())
	var manager := GSCombatManager.new()
	manager.register_service = false
	manager.trace = trace
	manager.rules = GSDamageRules.new()
	manager.config = GSCombatConfig.new()
	add_child(manager)
	var was := GSWeaponBullets.native_flight
	var logs: Array[Array] = [[], [], []]
	var heard: Array[Array] = []
	var flown: Array[int] = []
	var counts := ClassDB.class_exists(&"GSSimCalls") and ClassDB.class_exists(&"GSSimBulletFlight")
	if counts:
		ClassDB.class_call_static(&"GSSimCalls", &"set_enabled", true)
	for k in 3:
		GSWeaponBullets.native_flight = k > 0
		trace.told = k < 2
		trace.heard = []
		var bullets := _native_bullets(manager, logs[k])
		if counts:
			ClassDB.class_call_static(&"GSSimCalls", &"take")
		for t in 60:
			bullets.step(100.0 + t)
		var calls: Dictionary = ClassDB.class_call_static(&"GSSimCalls", &"take") if counts else {}
		flown.append(int(calls.get("GSSimBulletFlight.fly", 0)))
		heard.append(trace.heard)
		bullets.get_parent().queue_free()
	if counts:
		ClassDB.class_call_static(&"GSSimCalls", &"set_enabled", false)
	GSWeaponBullets.native_flight = was
	_check(not heard[0].is_empty() and heard[0] == heard[1], "the observer hears the same rays, to the bit", "%d and %d" % [heard[0].size(), heard[1].size()])
	_check(logs[0] == logs[1] and logs[0] == logs[2], "the same ends, tracers and rewinds")
	_check(flown[0] == 0 and (flown[1] > 0 or OS.has_environment("CI")), "gs-sim flew them", str(flown))
	_check(flown[2] == 0, "and none for an observer the trace cannot answer for", str(flown))
	manager.queue_free()
	_done()


## A bridge's bullets with 80 in flight, a few of them lagged, and their signals written to [param log].
func _native_bullets(manager: GSCombatManager, log: Array) -> GSWeaponBullets:
	var bridge := GSWeaponBulletBridge.new()
	add_child(bridge)
	var rules := GSWeaponBallisticsRules.new()
	rules.enabled = true
	bridge.setup(manager, rules, 64)
	var bullets := bridge.bullets
	bullets.hit.connect(func(id: int, _o: int, info: Dictionary, d: float, m: float, _b: GSWeaponBallistics) -> void: log.append(["hit", id, info["position"], d, m]))
	bullets.expired.connect(func(id: int) -> void: log.append(["end", id]))
	bullets.tracer.connect(func(id: int, from: Vector3, to: Vector3) -> void: log.append(["tracer", id, from, to]))
	bullets.rewinding.connect(func(owner: int) -> void: log.append(["rewind", owner]))
	for i in 80:
		var b := GSWeaponBallistics.new()
		b.muzzle_velocity = 300.0 + 10.0 * (i % 7)
		b.drag = 0.0005 * (i % 3)
		b.max_range = 120.0 + i
		b.tracer_interval = 1 + i % 2
		var dir := Vector3(sin(i * 1.7) * 0.12, cos(i * 2.3) * 0.02, -1.0)
		var _id := bullets.spawn(20 + i % 4, Vector3(0.0, 1.0, 0.0), dir, b, 3.0 if i % 11 == 0 else 0.0)
	return bullets
