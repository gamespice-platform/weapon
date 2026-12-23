extends "res://examples/drop_selftest_bench.gd"

## GSSimDropClock and GSSimDropRays against the script they stand in for, on the same bodies, tick by tick.

const _Lockstep := preload("res://examples/drop_lockstep.gd")
const _DROP_FRAMES := 420
const _DROPS := 10


## Drops fall, settle, lose their crate, are shot, leave the world and expire while both walks answer for each of them.
## Two layers would not do: the solver gives a second layer of equal drops other last bits, script or not.
func _test_native_parity() -> void:
	_section("native drop clock and rays: every answer as the script's")
	var floor_body := _static_box(Vector3(40, 1, 40), Vector3(400, -0.5, 0))
	var crate := _static_box(Vector3(6, 1, 6), Vector3(400, 0.5, 0))
	await get_tree().physics_frame
	var drops := _lockstep_layer()
	var ray_apart := ""
	var ray_hits := 0
	var boxes_held := true
	var rng := RandomNumberGenerator.new()
	rng.seed = 1223
	for frame in _DROP_FRAMES:
		await get_tree().physics_frame
		if frame == 200:
			crate.free()
		if frame == 150 and drops._entries.has(3):
			var _shot := drops.hit(3, (drops._entries[3]["body"] as Node3D).global_position, Vector3.FORWARD, 8.0)
		if frame == 300 and drops._entries.has(5):
			(drops._entries[5]["body"] as Node3D).global_position.y = -250.0
		drops.tick(1.0 / 60.0)
		boxes_held = boxes_held and drops._rays != null and drops._rays.count() == drops._entries.size()
		for _r in 6:
			var from := Vector3(400.0 + rng.randf_range(-6.0, 6.0), rng.randf_range(0.0, 4.0), 12.0)
			var to := Vector3(400.0 + rng.randf_range(-3.0, 3.0), rng.randf_range(-0.2, 1.5), rng.randf_range(-6.0, 0.0))
			var pair := _both_rays(drops, from, to)
			ray_hits += 0 if pair[1].is_empty() else 1
			if ray_apart == "" and pair[0] != pair[1]:
				ray_apart = "frame %d: native %s, script %s" % [frame, pair[0], pair[1]]
	var no_clock := _waived(&"GSSimDropClock")
	_check(drops.walked == _DROP_FRAMES or no_clock, "GSSimDropClock walked every tick", "%d of %d" % [drops.walked, _DROP_FRAMES])
	_check(drops.apart.is_empty(), "times, acts, floors and landings to the bit", "; ".join(drops.apart))
	var missing := ["act 1", "act 2", "act 3", "act 4", "act 5", "landing", "floorless", "fell again", "expired"].filter(
		func(kind: String) -> bool: return not drops.seen.has(kind))
	_check(missing.is_empty() or no_clock, "with each kind of answer asked for", "missing %s of %s" % [missing, drops.seen])
	_check(drops._entries.is_empty(), "setup: every drop expired or was lost", str(drops._entries.size()))
	_check(boxes_held or _waived(&"GSSimDropRays"), "GSSimDropRays holds a box for every drop")
	_check(ray_apart == "" and ray_hits > 50, "a ray finds the same drop, point and distance (%d hits)" % ray_hits, ray_apart)
	drops.queue_free()
	floor_body.queue_free()
	_done()


func _lockstep_layer() -> _Lockstep:
	var drops := _Lockstep.new()
	drops.is_authority = true
	drops.draws = false
	drops.collision_mask = 1
	drops.rules.native_tick = true
	drops.rules.lifetime = 6.0
	drops.rules.scan_interval = 0.25
	drops.rules.settle_max_sec = 1.0
	add_child(drops)
	drops.set_physics_process(false)
	drops.seed_rng(77)
	for i in _DROPS:
		var at := Vector3(396.0 + 0.9 * i, 1.4 + 0.15 * (i % 4), float(i % 3) - 1.0)
		var _id := drops.spawn({"id": &"rifle", "magazine": 5, "reserve": 0}, at, Vector3(0.1 * i, 0.5, -0.2 * (i % 5)), 1)
	# Off the floor's edge and fast: it leaves the world, is put back, and hangs where no floor is found.
	var _void := drops.spawn({"id": &"rifle", "magazine": 5, "reserve": 0}, Vector3(430, 2, 0), Vector3(0, -60, 0), 1)
	return drops


func _both_rays(drops: GSWeaponDrops, from: Vector3, to: Vector3) -> Array[Dictionary]:
	var native := drops.raycast(from, to)
	var rays: Object = drops._rays
	drops._rays = null
	var script := drops.raycast(from, to)
	drops._rays = rays
	return [native, script]
