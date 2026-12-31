extends "res://examples/drop_selftest_bench.gd"

## GSSimDropRays and GSSimDropClock.nearest against plain sums over the same bodies.


func _test_native_rays() -> void:
	_section("native drop rays: the box a ray enters first")
	var drops := GSWeaponDrops.new()
	drops.is_authority = true
	drops.draws = false
	drops.rules.shootable = true
	add_child(drops)
	drops.set_physics_process(false)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1223
	var boxes: Array[AABB] = []
	for i in 10:
		var at := Vector3(396.0 + 0.9 * i, 0.4 + 0.2 * (i % 4), float(i % 3) - 1.0)
		var id := drops.spawn({"id": &"rifle", "magazine": 5, "reserve": 0}, at, Vector3.ZERO, 1)
		drops.mirror_settled(id, Transform3D(Basis(), at))
		var body: RigidBody3D = drops._entries[id]["body"]
		var half := body.get_meta(&"half_extents") as Vector3
		boxes.append(AABB(at + (body.get_meta(&"shape_centre") as Vector3) - half, half * 2.0))
	var wrong := ""
	var hits := 0
	var met_boxes := 0
	for k in 600:
		var from := Vector3(400.0 + rng.randf_range(-6.0, 6.0), rng.randf_range(0.0, 4.0), 12.0)
		var to := Vector3(400.0 + rng.randf_range(-3.0, 3.0), rng.randf_range(-0.2, 1.5), rng.randf_range(-6.0, 0.0))
		var near := INF
		for box: AABB in boxes:
			var met: Variant = box.intersects_segment(from, to)
			if met != null:
				near = minf(near, from.distance_to(met))
		var hit := drops.raycast(from, to)
		var got: float = hit.get("distance", INF)
		hits += 0 if hit.is_empty() else 1
		met_boxes += 0 if near == INF else 1
		if wrong == "" and got != near and absf(got - near) > 0.001:
			wrong = "ray %d: %s, wanted %s" % [k, got, near]
	var none := _waived(&"GSSimDropRays")
	_check((wrong == "" and hits > 10 and hits == met_boxes) or none, "a ray finds the nearest box (%d of %d hits) %s" % [hits, met_boxes, wrong])
	_drop(drops)
	_done()


## The nearest drop and [method GSWeaponDrops.bounds] against a plain look at every drop (API 98).
func _check_native_picks(drops: GSWeaponDrops, rng: RandomNumberGenerator) -> void:
	drops.is_authority = true
	drops.rules.shootable = true
	drops.tick(0.0)
	var off := 0
	var found := 0
	for k in 400:
		var at := Vector3(rng.randf_range(-8.0, 8.0), rng.randf_range(0.0, 2.0), rng.randf_range(-8.0, 8.0))
		var dir := Vector3.ZERO if k % 3 == 0 else Vector3(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0))
		var best := 0
		var best_score := INF
		for id: int in drops._entries:
			var away := (drops._entries[id]["body"] as Node3D).global_position - at
			var score := away.length() - (away.normalized().dot(dir.normalized()) * 0.5 if dir != Vector3.ZERO else 0.0)
			if away.length() <= 3.0 and score < best_score:
				best = id
				best_score = score
		off += 0 if GSSimWeaponTicks.nearest_drop(drops, at, dir, 3.0) == best else 1
		found += 1 if best != 0 else 0
	var none := _waived(&"GSSimDropClock")
	_check((off == 0 and found > 50) or none, "the best drop in reach is picked (%d of 400 picks, %d wrong)" % [found, off])
	var boxes := drops.bounds()
	_check((boxes[0] as PackedVector3Array).size() == drops.count() or none, "bounds has a sphere for every drop")
