extends "res://examples/drop_selftest_physics.gd"

## The bench and model-length sections of drop_selftest. Extended by drop_selftest.gd.


func _test_bench() -> void:
	_section("bench: 32 drops at once, 100 drop cycles")
	var drops := _drops()
	drops.rules.max_count = 0
	var state := {"id": &"rifle", "magazine": 5, "reserve": 0}
	var n0 := Performance.get_monitor(Performance.OBJECT_NODE_COUNT)
	var t0 := Time.get_ticks_usec()
	for i in 32:
		drops.spawn(state, Vector3(i, 2, 0), Vector3(0, 1, 0), 1)
	var burst_ms := (Time.get_ticks_usec() - t0) / 1000.0
	var awake := drops.active_count()
	await get_tree().physics_frame
	drops.clear()
	await get_tree().process_frame
	var nodes_before := Performance.get_monitor(Performance.OBJECT_NODE_COUNT)
	var t1 := Time.get_ticks_usec()
	for i in 100:
		var id := drops.spawn(state, Vector3(i % 10, 2, 0), Vector3.ZERO, 1)
		drops.mirror_removed(id)
	var us := Time.get_ticks_usec() - t1
	var churn := int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT) - nodes_before)
	print("[bench] 32-drop burst: %.2f ms, %d awake, %d nodes parked or live; 100 cycles: %d net nodes, %.3f ms per drop" % [burst_ms, awake, int(nodes_before - n0), churn, us / 1000.0 / 100.0])
	_check(awake <= drops.rules.max_active, "a burst of 32 leaves at most max_active awake (%d)" % awake)
	_check(drops.count() == 0, "cycles leave no drop behind")
	var slow := drops.spawn(state, Vector3.ZERO, Vector3(0, 3, 0), 1)
	_check(not (drops.get_child(0) as RigidBody3D).continuous_cd, "a slow drop skips continuous collision detection")
	# a slow launch that gathers speed falling switches it on once a tick's travel passes half the thinnest side
	var body := drops.get_child(0) as RigidBody3D
	body.linear_velocity = Vector3(0, -6, 0)
	drops.tick(1.0 / 64.0)
	_check(body.continuous_cd, "a drop falling faster than its thin side per tick gets continuous collision detection")
	drops.mirror_removed(slow)
	var fast := drops.spawn(state, Vector3.ZERO, Vector3(0, 20, 0), 1)
	_check((drops.get_child(0) as RigidBody3D).continuous_cd, "a fast throw keeps it")
	drops.mirror_removed(fast)
	_done()


## A world model drawn oversized for a hand must not lie on the floor at that size: its longest side is held to
## [member GSWeaponDropRules.model_length], model and box together; 0 leaves it alone.
func _test_model_length() -> void:
	_section("a dropped model is held to the length rule")
	var long_look := func(_id: StringName) -> Node3D:
		var root := Node3D.new()
		var mesh := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(0.2, 0.3, 3.0)
		mesh.mesh = box
		root.add_child(mesh)
		return root
	var state := {"id": &"launcher", "magazine": 1, "reserve": 0}
	var shrunk := _drops()
	shrunk.draws = true
	shrunk.look_of = long_look
	shrunk.rules.model_length = 1.2
	var _a := shrunk.spawn(state, Vector3(0, 2, 0), Vector3.ZERO, 1)
	var body := shrunk.get_child(0) as RigidBody3D
	var look := body.get_child(0) as Node3D
	_check(absf(look.scale.z - 0.4) < 0.001, "a 3 m model is drawn at 0.4 of its size for a 1.2 m rule")
	var shape := (body.get_child(1) as CollisionShape3D).shape as BoxShape3D
	_check(absf(shape.size.z - 1.2) < 0.001, "and its box is 1.2 m long, so it rests where it is drawn")
	var whole := _drops()
	whole.draws = true
	whole.look_of = long_look
	whole.rules.model_length = 0.0
	var _b := whole.spawn(state, Vector3(0, 2, 0), Vector3.ZERO, 1)
	var plain := whole.get_child(0) as RigidBody3D
	_check(absf((plain.get_child(0) as Node3D).scale.z - 1.0) < 0.001, "rule 0 leaves the model whole")
	_check(whole.rules.set_cvar("sv_weapon_drop_length", "0.9") and absf(whole.rules.model_length - 0.9) < 0.001, "sv_weapon_drop_length sets the rule")
	var dflt := _drops()
	_check(dflt.rules.model_length < 0.0 and absf(dflt.rules.model_length_m() - dflt.rules.pickup_radius) < 0.001, "the default length rule is the pickup radius")
	_check(dflt.rules.set_cvar("sv_weapon_drop_radius", "2.0") and absf(dflt.rules.model_length_m() - 2.0) < 0.001, "and follows sv_weapon_drop_radius")
	_check(dflt.rules.set_cvar("sv_weapon_drop_length", "0") and dflt.rules.model_length_m() == 0.0, "0 stays unlimited")
	_done()
	_test_undrawn_look()


func _test_prompt_above_hud() -> void:
	_section("the prompt stays clear of the bottom HUD")
	var cam := Camera3D.new()
	add_child(cam)
	cam.current = true
	var view := GSWeaponPickupView.new()
	add_child(view)
	await get_tree().process_frame
	var size := cam.get_viewport().get_visible_rect().size
	# A gun at the player's feet projects near the bottom edge, where the vitals are.
	var low := {"weapon": &"rifle", "at": Vector3(0.0, -1.6, -2.0), "magazine": 7, "reserve": 40, "mode": "swap"}
	var raw := cam.unproject_position(low["at"] + Vector3.UP * view.lift)
	_check(raw.y > size.y * view.screen_limit_y, "setup: the unmoved panel would sit in the HUD strip")
	view.show_prompt(low)
	var at := cam.unproject_position(view.global_position)
	_check(at.y <= size.y * view.screen_limit_y + 1.0, "the panel is lifted above the HUD strip")
	_check(absf(at.x - raw.x) < 1.0, "and keeps its place sideways")
	# A gun already between the crosshair and the HUD strip: its panel is not moved.
	var clear := {"weapon": &"rifle", "at": Vector3(0.0, -1.2, -3.0), "magazine": 7, "reserve": 40, "mode": "take"}
	view.show_prompt(clear)
	_check(view.global_position.distance_to(clear["at"] + Vector3.UP * view.lift) < 0.001, "a panel already clear stays on its weapon")
	# A gun looked straight at: the panel goes under the aim point, not over it.
	var aimed := {"weapon": &"rifle", "at": Vector3(0.0, -0.45, -3.0), "magazine": 7, "reserve": 40, "mode": "take"}
	view.show_prompt(aimed)
	_check(cam.unproject_position(view.global_position).y >= size.y * 0.6, "the panel stays under the aim point")
	# A zoomed camera (aiming down a scope) draws the text no larger.
	var label := view.get_child(0) as Label3D
	var on_screen := label.pixel_size / tan(deg_to_rad(cam.fov) * 0.5)
	cam.fov = 20.0
	view.show_prompt(clear)
	_check(absf(label.pixel_size / tan(deg_to_rad(cam.fov) * 0.5) - on_screen) < on_screen * 0.01, "a zoom does not make the text larger")
	view.free()
	cam.free()
	_done()


class _EngineErrors extends Logger:
	var seen := PackedStringArray()

	func _log_error(_function: String, _file: String, _line: int, code: String, rationale: String, _notify: bool, _type: int, _traces: Array[ScriptBacktrace]) -> void:
		seen.append(code + rationale)


## A server builds a look only to measure it. Freed undrawn with materials of its own, it made the renderer read freed
## ones ("Parameter material is null").
func _test_undrawn_look() -> void:
	_section("a server frees a look it never drew without an engine error")
	var built := [0]
	var drops := _drops()
	var box := BoxMesh.new()  # Outlives the look, as a loaded model's meshes do.
	drops.look_of = func(_id: StringName) -> Node3D:
		built[0] += 1
		# One mesh alone: freeing any other instance first would have the renderer read this one in time.
		var mesh := MeshInstance3D.new()
		mesh.mesh = box
		mesh.set_surface_override_material(0, StandardMaterial3D.new())
		return mesh
	var errors := _EngineErrors.new()
	OS.add_logger(errors)
	var _a := drops.spawn({"id": &"rifle", "magazine": 1, "reserve": 0}, Vector3(0, 2, 0), Vector3.ZERO, 1)
	RenderingServer.force_sync()
	OS.remove_logger(errors)
	_check(built[0] == 1 and errors.seen.is_empty(), "no engine error", "%d built, %s" % [built[0], errors.seen])
	_drop(drops)
	_done()
