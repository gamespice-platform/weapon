extends "sections_ballistics.gd"

## Bullets GameSpice Sim flies clear against the same ones cast by the game. Without the library none fly at all.

## Tracer sizes, wind, the rewound bounds and a client's mirrors, each cast every tick and flown clear.
func _test_bullet_air() -> void:
	_test_bullet_wind()
	_test_bullet_rewound()
	_test_bullet_mirror()
	_test_tracer_size()


## Two bridges over one physics world and one crowd, one of them casting every bullet, must raise the same signals and hold the same rows.
func _test_bullet_native() -> void:
	_section("bullets flown clear fly as the cast ones do")
	if _waived(GSWeaponBullets.NATIVE_CLASS):
		_skipped += 4
		_done()
		return
	var manager := _bullet_manager()
	var crowd: Array[Node3D] = []
	for i in 6:
		var body := _bridge_target(-15.0 - 9.0 * i)
		body.position.x = float(i % 3) - 1.0
		for c in body.get_children():
			if c is GSHitboxSet:
				c.register_with(manager, 2 + i)
		crowd.append(body)
	var logs: Array[Array] = [[], []]
	var rows: Array[Array] = [[], []]
	var pair: Array[GSWeaponBullets] = []
	for k in 2:
		var bullets := _native_bullets(manager, logs[k])
		if k == 0:
			_cast_always(bullets)
		for t in 60:
			bullets.step(100.0 + t)
			rows[k].append([bullets._ids, bullets._pos, bullets._vel, bullets._dist].duplicate(true))
		pair.append(bullets)
	_check(pair[0].native_flown == 0 and pair[1].native_flown > 0, "one of the two flies them clear", "%d bullet ticks" % pair[1].native_flown)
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


## An observer hears the same rays near what it watches when the rest fly clear, and every bullet is cast when it cannot say.
func _test_bullet_watched() -> void:
	_section("an observed trace keeps the clear flight when it says what it watches")
	if _waived(GSWeaponBullets.NATIVE_CLASS):
		_skipped += 4
		_done()
		return
	var trace := WatchedTrace.new()
	trace.bind(get_viewport().find_world_3d())
	var manager := GSCombatManager.new()
	manager.register_service = false
	manager.trace = trace
	manager.rules = GSDamageRules.new()
	manager.config = GSCombatConfig.new()
	add_child(manager)
	var logs: Array[Array] = [[], [], []]
	var heard: Array[Array] = []
	var flown: Array[int] = []
	for k in 3:
		trace.told = k < 2
		trace.heard = []
		var bullets := _native_bullets(manager, logs[k])
		if k == 0:
			_cast_always(bullets)
		for t in 60:
			bullets.step(100.0 + t)
		flown.append(bullets.native_flown)
		heard.append(trace.heard)
		bullets.get_parent().queue_free()
	_check(not heard[0].is_empty() and heard[0] == heard[1], "the observer hears the same rays, to the bit", "%d and %d" % [heard[0].size(), heard[1].size()])
	_check(logs[0] == logs[1] and logs[0] == logs[2], "the same ends, tracers and rewinds")
	_check(flown[0] == 0 and flown[1] > 0, "they flew clear", str(flown))
	_check(flown[2] == 0, "and none for an observer the trace cannot answer for", str(flown))
	manager.queue_free()
	_done()


## Wind pushes through drag alone, scaled by the rules, and the clear flight agrees to the bit.
func _test_bullet_wind() -> void:
	_section("wind pushes bullets, flown clear too")
	if _waived(GSWeaponBullets.NATIVE_CLASS):
		_skipped += 6
		_done()
		return
	var b := GSWeaponBallistics.new()
	b.muzzle_velocity = 800.0
	b.drag = 0.001
	var side := Vector3(8.0, 0.0, 0.0)
	var calm := GSWeaponTrajectory.drop_at(b, 400.0)
	var blown := GSWeaponTrajectory.drop_at(b, 400.0, side)
	_check(calm["drift"] == 0.0 and blown["drift"] > 0.1 and blown["drift"] < 8.0 * float(blown["time"]), "a crosswind drifts it, slower than the air", str(blown))
	b.drag = 0.0
	_check(GSWeaponTrajectory.drop_at(b, 400.0, side)["drift"] == 0.0, "no drag, no drift")
	var manager := _bullet_manager()
	var rows: Array[Array] = [[], [], [], []]
	var logs: Array[Array] = [[], [], [], []]
	var flown: Array[int] = []
	for k in 4:
		var bullets := _native_bullets(manager, logs[k])
		if k != 1:
			_cast_always(bullets)
		bullets.wind = Vector3(9.0, 0.5, 3.0) if k < 3 else Vector3.ZERO
		if k == 2:
			bullets.rules.wind = 0.0
		for t in 60:
			bullets.step(100.0 + t)
			rows[k].append([bullets._ids, bullets._pos, bullets._vel, bullets._dist].duplicate(true))
		flown.append(bullets.native_flown)
		bullets.get_parent().queue_free()
	_check(flown[0] == 0 and flown[1] > 0, "the windy ones fly clear", str(flown))
	_check(rows[0] == rows[1] and logs[0] == logs[1], "in the same places, to the bit")
	_check(rows[0] != rows[3], "and the wind moved them")
	_check(rows[2] == rows[3], "rules.wind 0 is calm")
	manager.queue_free()
	_done()


## Bullets with lag against a crowd that moves: the ones clear of it fly uncast, and every hit stays where it was.
func _test_bullet_rewound() -> void:
	_section("lagged bullets fly clear where no rewind can put a body")
	if _waived(GSWeaponBullets.NATIVE_CLASS):
		_skipped += 5
		_done()
		return
	var logs: Array[Array] = [[], [], []]
	var rows: Array[Array] = [[], [], []]
	var flown: Array[int] = []
	for k in 3:
		var manager := _bullet_manager()
		var crowd: Array[Node3D] = []
		for i in 6:
			var body := _bridge_target(-15.0 - 9.0 * i)
			for c in body.get_children():
				if c is GSHitboxSet:
					c.register_with(manager, 2 + i)
			crowd.append(body)
		# Each body crosses the range, so a rewound one stands metres from where it is.
		var place := func(tick: float) -> void:
			for i in crowd.size():
				crowd[i].position.x = (tick - 104.0) * 0.4 - i
				crowd[i].force_update_transform()
		var now: Array[float] = [100.0]
		manager.rewind_fn = place
		manager.restore_fn = func() -> void: place.call(now[0])
		var bullets := _native_bullets(manager, logs[k], 9.0)
		if k == 0:
			_cast_always(bullets)
		if k == 1:
			bullets.rewound_bounds_fn = func(oldest: float) -> Array:
				var centres := PackedVector3Array()
				var radii := PackedFloat64Array()
				for i in crowd.size():
					var middle := (oldest + now[0]) * 0.5
					centres.append(Vector3((middle - 104.0) * 0.4 - i, 0.9, crowd[i].position.z))
					radii.append(1.4 + (now[0] - oldest) * 0.2 + 0.01)
				return [centres, radii]
		for t in 60:
			now[0] = 100.0 + t
			place.call(now[0])
			bullets.step(now[0])
			rows[k].append([bullets._ids, bullets._pos, bullets._vel, bullets._dist].duplicate(true))
		flown.append(bullets.native_flown)
		bullets.get_parent().queue_free()
		for body in crowd:
			body.queue_free()
		manager.queue_free()
	var told := logs[0].filter(func(row: Array) -> bool: return row[0] != "rewind")
	var hits := told.filter(func(row: Array) -> bool: return row[0] == "hit").size()
	_check(hits > 3, "the moving crowd is hit", str(hits))
	_check(rows[0] == rows[1] and told == logs[1].filter(func(row: Array) -> bool: return row[0] != "rewind"), "same places, hits, ends and tracers, to the bit")
	_check(rows[0] == rows[2] and logs[0] == logs[2], "and without the bounds nothing changes, rewinds included")
	_check(flown[0] == 0 and flown[2] == 0, "a game that gives no bounds has its lagged bullets cast", str(flown))
	_check(flown[1] > 0, "the clear ones fly uncast", str(flown))
	_done()


## A client's mirror has a world and a cast but no rewind: lag it was given or not, it flies clear.
func _test_bullet_mirror() -> void:
	_section("a client's mirror bullets fly clear")
	if _waived(GSWeaponBullets.NATIVE_CLASS):
		_skipped += 1
		_done()
		return
	var manager := _bullet_manager()
	var mirror := GSWeaponBullets.new()
	mirror.rules = GSWeaponBallisticsRules.new()
	mirror.rules.enabled = true
	add_child(mirror)
	mirror.use_world(GSWeaponBulletWorld.of(manager), func(from: Vector3, to: Vector3, _owner: int) -> Dictionary:
		var gap := to - from
		var met := manager.trace.ray(from, gap.normalized(), gap.length())
		return {} if not met.ok() else {"position": met.point})
	var b := GSWeaponBallistics.new()
	b.muzzle_velocity = 400.0
	for i in 8:
		var _id := mirror.spawn(1, Vector3(i, 1.0, 0.0), Vector3.FORWARD, b, 3.0 * (i % 2))
	mirror.step(1.0)
	_check(mirror.native_flown == 8, "all of them", str(mirror.native_flown))
	mirror.queue_free()
	manager.queue_free()
	_done()


func _bullet_manager() -> GSCombatManager:
	var manager := GSCombatManager.new()
	manager.register_service = false
	manager.trace = GSTracePhysics.for_world(get_viewport().find_world_3d())
	manager.rules = GSDamageRules.new()
	manager.config = GSCombatConfig.new()
	add_child(manager)
	return manager


## Has every one of [param bullets] cast: a cast that is not the world's own may hit what the world does not know.
func _cast_always(bullets: GSWeaponBullets) -> void:
	var cast := bullets.cast_fn
	bullets.cast_fn = func(from: Vector3, to: Vector3, owner: int) -> Dictionary: return cast.call(from, to, owner)


## A bridge's bullets with 80 in flight, a few of them lagged (all of them by up to [param lag] when given), and their
## signals written to [param log].
func _native_bullets(manager: GSCombatManager, log: Array, lag: float = 0.0) -> GSWeaponBullets:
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
		var _id := bullets.spawn(20 + i % 4, Vector3(0.0, 1.0, 0.0), dir, b, 1.0 + fmod(i, lag) if lag > 0.0 else (3.0 if i % 11 == 0 else 0.0))
	return bullets
