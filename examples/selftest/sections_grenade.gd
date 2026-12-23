extends "sections_sight.gd"

## Thrown utility grenades: flight, blast events, the blind ledger and the zone glue a game shares.


func _grenade_def(id: StringName, kind: StringName, splash: float, radius: float) -> GSWeaponDef:
	var d := GSWeaponDef.new()
	d.id = id
	d.params = {&"kind": kind}
	var b := GSWeaponBallistics.new()
	b.splash_radius = radius
	b.splash_damage = splash
	d.tuning = b
	return d


func _grenade_of(def: GSWeaponDef, vel: Vector3, fuse: int, rules: GSGrenadeRules) -> GSGrenade:
	var s := GSWeaponSpawn.make(def.id, Vector3(0, 1, 0), vel, 7)
	s.fuse_ticks = fuse
	s.gravity_scale = 1.0
	return GSGrenade.from_spawn(s, def, rules)


func _test_grenades() -> void:
	_section("grenade flight, blast and zones")
	var rules := GSGrenadeRules.new()
	var frag := _grenade_def(&"t_frag", GSGrenade.FRAG, 100.0, 4.0)
	var flash := _grenade_def(&"t_flash", GSGrenade.FLASH, 0.0, 8.0)
	var smoke := _grenade_def(&"t_smoke", GSGrenade.SMOKE, 0.0, 4.0)
	var floor_y := func(_from: Vector3, to: Vector3) -> Dictionary:
		if to.y > 0.0:
			return {}
		return {"position": Vector3(to.x, 0.0, to.z), "normal": Vector3.UP}

	var g := _grenade_of(frag, Vector3(4, 0, 0), 64, rules)
	var ticks := 0
	while ticks < 200:
		ticks += 1
		if g.step(floor_y, 64):
			break
	_check(g.bounces > 0 and ticks == 64 and g.position.y >= 0.0, "a frag bounces and goes off when the fuse runs out")

	var cooked := _grenade_of(frag, Vector3.ZERO, 0, rules)
	_check(cooked.step(floor_y, 64), "a grenade cooked past its fuse goes off at once")

	g.position = Vector3.ZERO
	var victims: Array = [
		{"id": 7, "position": Vector3(0, 0, 0), "eye": Vector3(0, 1.6, 0), "forward": Vector3.FORWARD},
		{"id": 2, "position": Vector3(2.6, 0, 0), "eye": Vector3(2.6, 1.6, 0), "forward": Vector3.FORWARD},
		{"id": 3, "position": Vector3(9, 0, 0), "eye": Vector3(9, 1.6, 0), "forward": Vector3.FORWARD},
	]
	var clear := func(_a: Vector3, _b: Vector3) -> bool: return true
	var hurt := {}
	for e: Dictionary in GSGrenadeBlast.detonate(g, frag, victims, clear):
		if e["event"] == "damage":
			hurt[e["victim"]] = e["damage"]
	_check(hurt.has(2) and not hurt.has(3) and float(hurt[2]) > 0.0, "splash reaches inside the radius only")

	var fl := _grenade_of(flash, Vector3.ZERO, 0, rules)
	var look: Array = [
		{"id": 2, "position": Vector3(0, 0, -4), "eye": Vector3(0, 1.6, -4), "forward": Vector3(0, 0, 1)},
		{"id": 3, "position": Vector3(0, 0, -4), "eye": Vector3(0, 1.6, -4), "forward": Vector3(0, 0, -1)},
	]
	fl.position = Vector3.ZERO
	var blind := {}
	for e: Dictionary in GSGrenadeBlast.detonate(fl, flash, look, clear):
		if e["event"] == "blind":
			blind[e["victim"]] = e["seconds"]
	_check(blind.has(2) and not blind.has(3), "a flash blinds who faces it and spares who looks away")

	var sm := _grenade_of(smoke, Vector3.ZERO, 0, rules)
	var sev := GSGrenadeBlast.detonate(sm, smoke, [], clear)
	_check(sev.any(func(e: Dictionary) -> bool: return e["event"] == "smoke"), "smoke leaves a cloud")

	var _set := rules.set_cvar("sv_grenade_bounce", "5")
	_check(is_equal_approx(rules.bounce, 0.95) and is_equal_approx(GSGrenadeRules.new().friction, 0.7), "cvars clamp to their range")

	var ledger := GSBlindLedger.new()
	var left := ledger.blind(5, 2.0, 0.5)
	var _again := ledger.blind(5, 1.0, 0.25)
	_check(is_equal_approx(left, 2.0) and is_equal_approx(ledger.strength(5), 0.5), "a weaker flash never lowers a blind")
	ledger.tick(3.0)
	_check(not ledger.is_blind(5), "a blind ends with the clock")

	var z := GSUtilityZones.new()
	var fired: Array[int] = []
	z.effect.connect(func(info: Dictionary) -> void: fired.append(int(info["fx"])))
	z.victims = func() -> Array: return look
	z.los = clear
	var _ev := z.detonate(sm, smoke)
	_check(z.active_smokes() == 1 and fired == [GSUtilityZones.Fx.SMOKE], "a smoke goes off as a zone and tells the host")
	z.tick(rules.smoke_seconds + 1.0)
	_check(z.active_smokes() == 0, "the smoke ends")
	_done()


func _test_max_hold() -> void:
	_section("a charge held past its max hold fires itself")

	var a := _arsenal()
	a.give(&"bow")
	a.select(3, 0)
	_drive(a, 0, 1, false)
	var def := a.current_def()
	_check(a.max_hold_ticks(def) == 0, "no param is no limit", str(a.max_hold_ticks(def)))

	# A copy: the catalogue's def is shared with the other sections.
	var held := def.duplicate() as GSWeaponDef
	held.params = def.params.duplicate()
	held.params[&"charge_max_hold_sec"] = 1.0
	a.current().def = held
	var limit := a.max_hold_ticks(held)
	_check(limit == a.tick_rate, "a second is a second of ticks", str(limit))

	var previous: GSWeaponCommand = null
	var fired_at: Array[int] = []
	for i in range(limit * 3):
		var cmd := _cmd(true)
		if a.simulate_tick(cmd, _ctx(100 + i), previous).used:
			fired_at.append(i)
		previous = cmd
	_check(fired_at == [limit], "it fires once, at the limit, while the trigger stays down", str(fired_at))
	_check(not a.simulate_tick(_cmd(false), _ctx(100 + limit * 3), previous).used, "and letting go adds nothing")
	_check(a.charging_since() == -1, "nothing is left charging")

	held.params[&"charge_max_hold_sec"] = 0.001
	held.charge_requires_min = true
	held.min_charge = 0.5
	var floor_ticks := ceili(0.5 * float(a.ticks_for(held, held.charge_ticks)))
	_check(a.max_hold_ticks(held) == maxi(1, floor_ticks), "never short of the least draw it asks for", str(a.max_hold_ticks(held)))
	held.params[&"charge_max_hold_sec"] = 0.0
	_check(a.max_hold_ticks(held) == 0, "0 turns it off")

	_drop(a)
	_done()
