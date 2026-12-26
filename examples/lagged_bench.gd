extends "selftest/sections_ballistics.gd"

## Micro-benchmark of an online server's bullets: 64 in the air among 64 walking bodies, every one fired with lag, so
## each asks for the rewound world. Prints microseconds per tick for a server that gives no `rewound_bounds_fn` (every
## bullet in script), one that does, and one with no lag at all. The rewind here only moves bodies; a game's costs more.
## Run: godot --headless --path . res://examples/lagged_bench.tscn -- --ticks=600

const BODIES := 64
const BULLETS := 64
const LAG := 6.0


func _ready() -> void:
	GSLog.set_level(GSLog.Level.ERROR)
	_run.call_deferred()


func _run() -> void:
	var ticks := 600
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--ticks="):
			ticks = int(arg.substr(8))
	# Twice over, so an order effect shows.
	for _round in 2:
		for mode: String in ["lagged, script", "lagged, bounds", "no lag"]:
			await _measure(mode, ticks)
	get_tree().quit(0)


func _measure(mode: String, ticks: int) -> void:
	var manager := GSCombatManager.new()
	manager.register_service = false
	manager.trace = GSTracePhysics.for_world(get_viewport().find_world_3d())
	manager.rules = GSDamageRules.new()
	manager.config = GSCombatConfig.new()
	add_child(manager)
	var bodies: Array[Node3D] = []
	for i in BODIES:
		var body := _bridge_target(0.0)
		for c in body.get_children():
			if c is GSHitboxSet:
				c.register_with(manager, 2 + i)
		bodies.append(body)
	var place := func(tick: float) -> void:
		for i in BODIES:
			bodies[i].position = _feet(i, tick)
			bodies[i].force_update_transform()
	var now: Array[float] = [0.0]
	manager.rewind_fn = place
	manager.restore_fn = func() -> void: place.call(now[0])
	var bridge := GSWeaponBulletBridge.new()
	add_child(bridge)
	var rules := GSWeaponBallisticsRules.new()
	rules.enabled = true
	bridge.setup(manager, rules, 64)
	var bullets := bridge.bullets
	if mode == "lagged, bounds":
		bullets.rewound_bounds_fn = func(oldest: float) -> Array:
			var centres := PackedVector3Array()
			var radii := PackedFloat64Array()
			for i in BODIES:
				centres.append(_feet(i, (oldest + now[0]) * 0.5) + Vector3(0.0, 0.9, 0.0))
				radii.append(1.4 + (now[0] - oldest) * 0.05)
			return [centres, radii]
	var tuning := GSWeaponBallistics.new()
	tuning.muzzle_velocity = 700.0
	tuning.drag = 0.0005
	tuning.max_range = 400.0
	var hits: Array[int] = [0]
	bullets.hit.connect(func(_id: int, _o: int, _info: Dictionary, _d: float, _m: float, _b: GSWeaponBallistics) -> void: hits[0] += 1)
	var spent := PackedInt64Array()
	var shots := 0
	var in_air := 0
	await get_tree().physics_frame
	for t in ticks:
		now[0] = t
		place.call(now[0])
		while bullets.count() < BULLETS:
			var from := Vector3(fmod(shots * 7.3, 80.0) - 40.0, 1.4, fmod(shots * 3.1, 80.0) - 40.0)
			var dir := Vector3(sin(shots * 1.7), cos(shots * 2.3) * 0.03, cos(shots * 1.7))
			var _id := bullets.spawn(1000 + shots % 64, from, dir, tuning, 0.0 if mode == "no lag" else LAG)
			shots += 1
		in_air += bullets.count()
		var t0 := Time.get_ticks_usec()
		bullets.step(now[0])
		spent.append(Time.get_ticks_usec() - t0)
	var total := 0
	for us in spent:
		total += us
	spent.sort()
	print("BENCH %-16s mean %8.1f us  p50 %6d  p95 %6d  native %d of %d bullet ticks, %d hits" % [
			mode, float(total) / ticks, spent[ticks / 2], spent[ticks * 95 / 100], bullets.native_flown, in_air, hits[0]])
	bridge.queue_free()
	for body in bodies:
		body.queue_free()
	manager.queue_free()
	await get_tree().physics_frame


## Where body [param i] walks: its own lane on an 80 m field, 0.08 m a tick (5 m/s at 64 ticks).
func _feet(i: int, tick: float) -> Vector3:
	return Vector3(-35.0 + 10.0 * (i % 8), 0.0, -35.0 + 10.0 * (i / 8) + sin(tick * 0.02 + i) * 4.0)
