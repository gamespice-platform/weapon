extends "sections_rest.gd"

## Attachments as items: compatibility rules, attachment profiles, server requests, server/client parity, loadout rows, the menu.


func _test_attach() -> void:
	_test_attach_compat()
	_test_attach_profiles()
	_test_attach_request()
	_test_attach_parity()
	_test_attach_loadout()
	_test_attach_menu()
	_test_attach_behaviour()


## The shared catalogue plus a slot-limited long scope that blocks the side rail and a laser for that rail.
func _attach_rules_catalogue() -> GSWeaponAttachments:
	var c := _attachment_catalogue()
	var long := _att("long_scope", &"optic", {}, {"params.ads_seconds": 0.2})
	long.fits_slots = [1] as Array[int]
	long.blocks = [&"side"] as Array[StringName]
	long.params_set = {GSWeaponAttachment.PARAM_ZOOM: 6.0}
	var laser := _att("laser", &"side", {"spread": 0.8})
	laser.excludes_tags = [&"no_laser"] as Array[StringName]
	laser.item_id = &"item_laser"
	for a: GSWeaponAttachment in [long, laser]:
		c.add(a)
	return c


func _attach_rifle() -> GSWeaponDef:
	var d := _modular_rifle()
	d.mounts.append(&"side")
	d.params = {"ads_seconds": 0.3}
	(d.tuning as GSWeaponBallistics).spread = 3.0
	(d.tuning as GSWeaponBallistics).pellets = 4
	return d


func _test_attach_compat() -> void:
	_section("attachment compatibility")
	var c := _attach_rules_catalogue()
	var rifle := _attach_rifle()
	var long := c.get_attachment(&"long_scope")
	var laser := c.get_attachment(&"laser")
	var sidearm := _attach_rifle()
	sidearm.id = &"carbine"
	sidearm.slot = 2
	_check(long.fits(rifle) and not long.fits(sidearm), "fits_slots limits an attachment to a weapon class by slot")
	var marked := _attach_rifle()
	marked.tags.append(&"no_laser")
	_check(laser.fits(rifle) and not laser.fits(marked), "an excluded tag refuses it whatever else fits")
	_check(c.for_item(&"item_laser") == laser and laser.item() == &"item_laser" and long.item() == &"long_scope", "an item id finds its attachment, defaulting to the id")

	var both := GSWeaponFitting.make(&"rifle")
	both.fit(&"optic", &"long_scope")
	both.fit(&"side", &"laser")
	_check(c.validate_fitting(rifle, both).code() == GSError.CODE_CONFLICT, "a blocked mount in use is a conflict")
	_check(c.conform(rifle, both).key() == "optic=long_scope", "conform keeps the first mount in text order and drops what it blocks", c.conform(rifle, both).key())
	var with_laser := GSWeaponFitting.make(&"rifle")
	with_laser.fit(&"side", &"laser")
	var swapped := c.toggle(rifle, with_laser, &"optic", &"long_scope")
	_check(swapped.ok and (swapped.value as GSWeaponFitting).key() == "optic=long_scope", "toggle takes off what the new one blocks")
	var off := c.toggle(rifle, swapped.value, &"optic", &"long_scope")
	_check(off.ok and (off.value as GSWeaponFitting).is_empty(), "toggling the fitted one takes it off")
	_check(c.toggle(rifle, with_laser, &"optic", &"dot_sight").code() == GSError.CODE_FORBIDDEN, "toggle refuses what does not fit")
	_check(with_laser.key() == "side=laser", "and never changes the fitting it was given")

	var fitted: GSWeaponDef = c.apply(rifle, swapped.value).value
	_check(is_equal_approx(float(fitted.params["ads_seconds"]), 0.5) and float(fitted.params[GSWeaponAttachment.PARAM_ZOOM]) == 6.0, "a params. field changes a numeric param, and params_set sets the zoom")
	_check(is_equal_approx(float(rifle.params["ads_seconds"]), 0.3), "on a copy")
	var plain := _attach_rifle()
	plain.params = {}
	var no_param := c.apply(plain, swapped.value)
	_check(no_param.ok and not (no_param.value as GSWeaponDef).params.has("ads_seconds"), "a weapon without the param is left alone")
	var delta := GSWeaponAttachments.stat_delta(rifle, fitted)
	_check(str(delta.keys()) == str(["params.ads_seconds", "params.optic_zoom"]), "stat_delta lists the numbers that changed", str(delta.keys()))
	_check(GSWeaponAttachMenu.stat_lines({"spread": [3.0, 2.4]}) == PackedStringArray(["spread -20%"]), "a stat line is a percent", str(GSWeaponAttachMenu.stat_lines({"spread": [3.0, 2.4]})))
	var _mode := rifle.fire_mode_at(0)  # fills the held gun's private mode cache; the fitted copy has none
	var cached := GSWeaponAttachments.stat_delta(rifle, fitted).keys()
	_check(cached.filter(func(k: String) -> bool: return k.begins_with("_")).is_empty(), "stat_delta never lists a private cache (the menu showed _modes_from_fire +100%)", str(cached))
	var sight := preload("../../addons/gs_weapon/view/gs_weapon_iron_sight.gd")
	var gun := Node3D.new()
	var box := MeshInstance3D.new()
	box.mesh = BoxMesh.new()
	gun.add_child(box)
	_check(sight.faces_of(gun, gun).size() >= 36, "a primitive mesh (BoxMesh) gives its faces to the sight line, with no script error", str(sight.faces_of(gun, gun).size()))
	_check(sight.triangles_of(gun, gun).size() > 0, "and its triangles")
	var sphere := SphereMesh.new()
	sphere.radial_segments = 64
	sphere.rings = 32
	var ball := MeshInstance3D.new()
	ball.mesh = sphere
	gun.add_child(ball)
	var faces: PackedVector3Array = sight.faces_of(gun, gun)
	var fractions: Array = [0.1, 0.3]
	var whole: Array = sight.spans(faces, Vector3.FORWARD, fractions)
	var job: RefCounted = sight.spans_job(faces, Vector3.FORWARD, fractions)
	var steps := 0
	while not job.step(1):
		steps += 1
	_check(steps > 3, "a span job given a 1 us budget stops part way many times", str(steps))
	_check(str(job.result) == str(whole), "and its resumed answer is the one-call answer", "%s vs %s" % [job.result, whole])
	gun.free()
	_done()


func _test_attach_profiles() -> void:
	_section("attachment profiles")
	var root := ProjectSettings.globalize_path("res://fixtures/attachments")
	var profiles := GSWeaponAttachments.make_set("demo", "g", PackedStringArray([root]))
	var c := GSWeaponAttachments.new()
	var loaded := c.load_set(profiles)
	_check(loaded.ok and int(loaded.value) == 2, "load_set reads the attachment files", loaded.error.message if not loaded.ok else "")
	_check(GSWeaponAttachments.profile_schemas().has(GSWeaponAttachments.KIND), "attachment is a profile kind")
	var sup := c.get_attachment(&"suppressor")
	var scope := c.get_attachment(&"scope_4x")
	_check(sup != null and sup.mount == &"muzzle" and sup.item() == &"item_suppressor" and str(sup.excludes_tags) == str([&"shotgun"]) and sup.model.ends_with("suppressor.tscn"), "fields and lists come from the file")
	_check(scope != null and str(scope.fits_slots) == "[1]" and str(scope.blocks) == str([&"side"]), "slots and blocks too")
	var rifle := _attach_rifle()
	rifle.tags.append(&"rifle")
	var shotgun := _attach_rifle()
	shotgun.tags = [&"rifle", &"shotgun"] as Array[StringName]
	_check(sup != null and sup.fits(rifle) and not sup.fits(shotgun), "one suppressor fits by class tag and an excluded class refuses it")
	var f := GSWeaponFitting.make(&"rifle")
	f.fit(&"muzzle", &"suppressor")
	f.fit(&"optic", &"scope_4x")
	var res := c.apply(rifle, f)
	var d: GSWeaponDef = res.value if res.ok else null
	_check(d != null and bool(d.params[GSWeaponAttachment.PARAM_SUPPRESSED]) and d.params["muzzle_flash"] == "none" and d.has_tag(&"quiet"), "the suppressor sets its params and tag")
	_check(d != null and is_equal_approx(float(d.params["ads_seconds"]), 0.45) and float(d.params[GSWeaponAttachment.PARAM_ZOOM]) == 4.0, "the scope slows aiming and sets the zoom")
	_check(d != null and is_equal_approx((d.tuning as GSWeaponBallistics).damage, 22.5), "damage scales")
	_check_fit_memo(c, rifle, f, d)
	var gun := Node3D.new()
	for m: String in ["muzzle", "optic", "side"]:
		var socket := Node3D.new()
		socket.name = GSWeaponAttachmentModels.SOCKET_PREFIX + m
		gun.add_child(socket)
	var count := func() -> int: return gun.get_child(0).get_child_count() + gun.get_child(1).get_child_count() + gun.get_child(2).get_child_count()
	_check(GSWeaponAttachmentModels.dress(gun, c, f) == 2 and count.call() == 2, "each fitted model goes on its mount node")
	_check(GSWeaponAttachmentModels.dress(gun, c, f) == 2 and count.call() == 2, "dressing again replaces, never stacks")
	_check(GSWeaponAttachmentModels.dress(gun, c, GSWeaponFitting.make(&"rifle")) == 0 and count.call() == 0, "an empty fitting takes them off")
	gun.free()
	_done()


## The fitted-copy memo (API 53): a second apply is the same copy, equal field for field to a
## fresh one; a touched base, a new attachment or forget_fitted rebuilds it.
func _check_fit_memo(c: GSWeaponAttachments, rifle: GSWeaponDef, f: GSWeaponFitting, d: GSWeaponDef) -> void:
	var again: GSWeaponDef = c.apply(rifle, f.duplicate_fitting()).value
	_check(d != null and again == d and c.fitted_count() == 1, "an equal fitting gets the memoed copy", str(c.fitted_count()))
	var fresh: GSWeaponDef = c.fit_fresh(rifle, f).value
	_check(fresh != d and _def_text(fresh) == _def_text(d), "and it equals a fresh copy field for field", "%s\nvs\n%s" % [_def_text(fresh), _def_text(d)])
	_check(c.apply(rifle, GSWeaponFitting.make(&"rifle")).value == rifle and c.fitted_count() == 1, "an empty fitting is still the base itself, not memoed")
	(rifle.tuning as GSWeaponBallistics).damage = 40.0
	var stale: GSWeaponDef = c.apply(rifle, f).value
	_check(stale == d, "an untouched in-place edit is not seen (touch() is the contract)")
	rifle.touch()
	var redone: GSWeaponDef = c.apply(rifle, f).value
	_check(redone != d and (redone.tuning as GSWeaponBallistics).damage > (d.tuning as GSWeaponBallistics).damage and _def_text(redone) == _def_text(c.fit_fresh(rifle, f).value), "touch() rebuilds it from the edited base", str((redone.tuning as GSWeaponBallistics).damage))
	var flat := {"magazine": 12}
	GSWeaponProfiles.apply_flat(rifle, flat)
	_check(c.apply(rifle, f).value != redone and (c.apply(rifle, f).value as GSWeaponDef).magazine == 12, "a profile overlay touches the def itself")
	c.forget_fitted()
	_check(c.fitted_count() == 0 and c.apply(rifle, f).value != redone, "forget_fitted drops them all")
	c.add(_att("memo_probe", &"side", {"spread": 0.9}))
	_check(c.fitted_count() == 0, "adding an attachment drops them all")


## Every saved field of [param d] and of its tuning, as text, for a field-for-field compare.
func _def_text(d: GSWeaponDef) -> String:
	var parts := PackedStringArray()
	for r: Resource in [d, d.tuning]:
		if r == null:
			continue
		for prop: Dictionary in r.get_property_list():
			if int(prop["usage"]) & PROPERTY_USAGE_STORAGE and String(prop["name"]) not in ["tuning", "script", "resource_local_to_scene", "resource_name", "resource_path"]:
				parts.append("%s=%s" % [prop["name"], var_to_str(r.get(prop["name"]))])
	return "\n".join(parts)


func _test_attach_request() -> void:
	_section("attach requests")
	var cat := GSWeaponCatalogue.new()
	cat.add(_attach_rifle())
	var a := _arsenal(cat)
	a.give(&"rifle")
	_check(GSWeaponAttachRequest.make(1, &"muzzle", &"suppressor").apply(a).code() == GSError.CODE_STATE, "no catalogue: state")
	a.attachments = _attach_rules_catalogue()
	_check(not GSWeaponAttachRequest.from_wire([1, "muzzle"]).ok and not GSWeaponAttachRequest.from_wire(["1", "muzzle", ""]).ok and not GSWeaponAttachRequest.from_wire([1, "", "x"]).ok, "a malformed wire request is refused")
	var parsed := GSWeaponAttachRequest.from_wire(GSWeaponAttachRequest.make(1, &"side", &"laser").to_wire())
	_check(parsed.ok and (parsed.value as GSWeaponAttachRequest).id == &"laser", "a request round-trips the wire")
	var none_owned := func(_item: StringName) -> bool: return false
	var owned := func(item: StringName) -> bool: return item == &"item_laser"
	_check((parsed.value as GSWeaponAttachRequest).apply(a, none_owned).code() == GSError.CODE_FORBIDDEN, "an attachment the player does not own is refused")
	_check(GSWeaponAttachRequest.make(1, &"optic", &"dot_sight").apply(a).code() == GSError.CODE_FORBIDDEN, "one that does not fit is refused")
	_check(GSWeaponAttachRequest.make(1, &"optic", &"nothing").apply(a).code() == GSError.CODE_INVALID, "an unknown one is invalid")
	_check(GSWeaponAttachRequest.make(4, &"optic", &"scope").apply(a).code() == GSError.CODE_INVALID, "an empty slot is invalid")
	_check(a.fitting_at(1).is_empty(), "and nothing was fitted by a refusal")
	_check((parsed.value as GSWeaponAttachRequest).apply(a, owned).ok and a.fitting_at(1).key() == "side=laser", "an owned one is fitted")
	_check(GSWeaponAttachRequest.make(1, &"side").apply(a, none_owned).ok and a.fitting_at(1).is_empty(), "taking off needs no item")
	_drop(a)
	_done()


class Thrower extends GSWeaponAttachment:
	func apply_to(def: GSWeaponDef) -> GSResult:
		def.behaviour_path = "res://addons/gs_weapon/behaviour/gs_weapon_projectile.gd"
		return super.apply_to(def)


## An attachment that names another behaviour gets it built; any other leaves the gun its own, with the state it holds.
func _test_attach_behaviour() -> void:
	_section("attachments and the behaviour")
	var cat := GSWeaponCatalogue.new()
	cat.add(_attach_rifle())
	var a := _arsenal(cat)
	a.give(&"rifle")
	a.attachments = _attach_rules_catalogue()
	var thrower := Thrower.new()
	thrower.id = &"thrower"
	thrower.mount = &"side"
	a.attachments.add(thrower)
	var s := a.weapons_in(1)[0]
	var own := s.behaviour
	_check(GSWeaponAttachRequest.make(1, &"side", &"laser").apply(a).ok and s.behaviour == own and own.def == s.def, "numbers alone keep the behaviour")
	_check(GSWeaponAttachRequest.make(1, &"side", &"thrower").apply(a).ok and s.behaviour is GSWeaponProjectile and s.behaviour.def == s.def, "another behaviour is built with the fitted definition")
	_check(GSWeaponAttachRequest.make(1, &"side").apply(a).ok and s.behaviour is GSWeaponHitscan, "taking it off brings the gun's own back")
	_drop(a)
	_done()


func _attach_shot_text(o: GSWeaponOutcome) -> String:
	var parts := PackedStringArray()
	for shot in o.shots:
		parts.append("%s|%s|%s|%s|%s" % [shot.direction, shot.spread, shot.pellets, shot.damage, shot.pellet_count])
	return "%s/%s" % [";".join(parts), o.recoil]


## The server fits from a request; a client gets it through net sync and must hold the same numbers and fire the same pellets.
func _test_attach_parity() -> void:
	_section("attachments: server and client agree")
	var cat := GSWeaponCatalogue.new()
	cat.add(_attach_rifle())
	var server := _arsenal(cat)
	var client := _arsenal(cat)
	var plain := _arsenal(cat)
	for arsenal: GSWeaponArsenal in [server, client, plain]:
		arsenal.attachments = _attach_rules_catalogue()
		arsenal.give(&"rifle")
	for req: GSWeaponAttachRequest in [GSWeaponAttachRequest.make(1, &"muzzle", &"suppressor"), GSWeaponAttachRequest.make(1, &"side", &"laser")]:
		var parsed := GSWeaponAttachRequest.from_wire(req.to_wire())
		(parsed.value as GSWeaponAttachRequest).apply(server)
	var wire := _FakeFitted.new()
	GSWeaponNetSync.pull(server, wire)
	GSWeaponNetSync.push(wire, client)
	wire.free()
	_check(client.fitting_at(1).key() == server.fitting_at(1).key() and server.fitting_at(1).key() == "muzzle=suppressor,side=laser", "net sync gives the client the server's fitting", client.fitting_at(1).key())
	_check(GSWeaponAttachments.stat_delta(server.current_def(), client.current_def()).is_empty(), "every number of the applied def matches")
	var changed := GSWeaponAttachments.stat_delta(plain.current_def(), server.current_def())
	_check(changed.has("spread") and changed.has("damage"), "and differs from the unfitted one", str(changed.keys()))
	var fired_s := _drive(server, 900, 30, true, 5)
	var fired_c := _drive(client, 900, 30, true, 5)
	var fired_p := _drive(plain, 900, 30, true, 5)
	var same := fired_s.size() == fired_c.size() and fired_s.size() > 0
	var differs := fired_s.size() != fired_p.size()
	for i in range(mini(fired_s.size(), mini(fired_c.size(), fired_p.size()))):
		same = same and _attach_shot_text(fired_s[i]) == _attach_shot_text(fired_c[i])
		differs = differs or _attach_shot_text(fired_s[i]) != _attach_shot_text(fired_p[i])
	_check(same, "both fire exactly the same shots")
	_check(differs, "and the attachment changed them: the behaviour fires the fitted def")
	_drop(server)
	_drop(client)
	_drop(plain)
	_done()


func _test_attach_loadout() -> void:
	_section("attachments through a loadout")
	var cat := GSWeaponCatalogue.new()
	cat.add(_attach_rifle())
	var a := _arsenal(cat)
	a.attachments = _attach_rules_catalogue()
	var rows: Array = [
		{"arsenal_slot": 1, "item": {"id": "rifle"}},
		{"arsenal_slot": 1, "item": {"id": "suppressor"}},
		{"arsenal_slot": 0, "item": {"id": "item_laser"}},
		{"arsenal_slot": 1, "item": {"id": "dot_sight"}},
		{"arsenal_slot": 1, "item": {"id": "hat"}},
	]
	var res := GSWeaponLoadoutBridge.fill(a, rows)
	_check(res.ok and int(res.value) == 1, "fill gives the weapon and counts only weapons")
	_check(a.fitting_at(1).key() == "muzzle=suppressor,side=laser", "attachment rows are fitted, slotless ones on the first weapon they fit, unfitting ones dropped", a.fitting_at(1).key())
	var saved := GSWeaponLoadoutBridge.fitted_rows(a)
	_check(str(saved) == str([{"arsenal_slot": 1, "item": "suppressor"}, {"arsenal_slot": 1, "item": "item_laser"}]), "fitted_rows names the items to save", str(saved))
	var again: Array = [{"arsenal_slot": 1, "item": {"id": "rifle"}}]
	for row in saved:
		again.append({"arsenal_slot": row["arsenal_slot"], "item": {"id": row["item"]}})
	var b := _arsenal(cat)
	b.attachments = a.attachments
	GSWeaponLoadoutBridge.fill(b, again)
	_check(b.fitting_at(1).key() == a.fitting_at(1).key(), "and a loadout saved from them fits the same again")
	_drop(a)
	_drop(b)
	_done()


func _test_attach_menu() -> void:
	_section("attach menu")
	GSWeaponAttachMenu.ensure_action()
	_check(InputMap.has_action(GSWeaponAttachMenu.ACTION) and not InputMap.action_get_events(GSWeaponAttachMenu.ACTION).is_empty(), "ensure_action binds a default key and pad button")
	var c := _attach_rules_catalogue()
	var rifle := _attach_rifle()
	var menu := GSWeaponAttachMenu.new()
	add_child(menu)
	var f := GSWeaponFitting.make(&"rifle")
	f.fit(&"muzzle", &"suppressor")
	menu.open(c, rifle, f)
	var asked: Array = []
	menu.requested.connect(func(m: StringName, id: StringName) -> void: asked.append([m, id]))
	var buttons: Array[Button] = []
	for n in menu.find_children("*", "Button", true, false):
		buttons.append(n as Button)
	## Rows: magazine (none, drum, tiny_mag), muzzle (none, brake, suppressor), optic (none, long_scope, scope), side (none, laser).
	_check(buttons.size() == 11, "a button per choice plus none on every mount", str(buttons.size()))
	_check(buttons.all(func(b: Button) -> bool: return b.custom_minimum_size.y >= 64.0 and b.focus_mode == Control.FOCUS_ALL), "every button is touch-sized and focusable for a pad")
	var pressed := PackedStringArray()
	for b in buttons:
		if b.button_pressed:
			pressed.append(b.text)
	_check(pressed == PackedStringArray(["None", "suppressor", "None", "None"]), "the fitted one shows pressed, and None on the empty mounts", str(pressed))
	_check(menu.lines_for(&"side", &"laser") == PackedStringArray(["spread -20%"]), "a choice shows what it changes", str(menu.lines_for(&"side", &"laser")))
	buttons[buttons.size() - 1].pressed.emit()
	_check(str(asked) == str([[&"side", &"laser"]]), "pressing asks for it rather than fitting it", str(asked))
	var after := menu.find_children("*", "Button", true, false).filter(func(b: Node) -> bool: return (b as Button).button_pressed)
	_check(after.size() == 4 and after.all(func(b: Node) -> bool: return (b as Button).text != "laser"), "and the pressed states still follow the fitting, not the click", str(after.size()))
	menu.queue_free()
	_done()


## A table that keeps what [method GSWeaponArsenal.lane_push] writes.
class LaneTable:
	extends RefCounted
	var kept := PackedInt64Array()
	var writes := 0

	func write_lane(_row: int, row: PackedInt64Array) -> bool:
		kept = row.duplicate()
		writes += 1
		return true


## One that asks to be told when its row is out of date (API 88).
class ToldLaneTable:
	extends LaneTable
	var stale := true
	var told := 0

	func lane_stale(_row: int) -> void:
		stale = true
		told += 1

	func write_lane(row: int, lane_row: PackedInt64Array) -> bool:
		stale = false
		return super(row, lane_row)


## Drives arsenal [param a] through 400 random changes, [param table] fed by lane_push each tick, or only when it was told its
## row is out of date; the first tick its row was not the arsenal's.
func _lane_trials(a: GSWeaponArsenal, table: LaneTable) -> String:
	var told := table as ToldLaneTable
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
			if told == null or told.stale:
				a.lane_push(table, 0, told != null)
			var pushed := table.kept
			# A refresh would tell the table, so its row is held against the counter instead.
			if told == null:
				a.lane_refresh()
			if bad == "" and (pushed != a.lane_row or a.lane_row[GSWeaponArsenal.LANE_SLOT_REV] != a.revision()):
				bad = "trial %d op %d: table %s, arsenal %s" % [trial, op, pushed, a.lane_row]
			if told == null:
				a.lane_push(table, 0)
	return bad


## API 81: a table fed only by lane_push holds the row lane_for reads, every tick, and rest writes nothing. API 88: so does
## one fed only when the arsenal told it to ask.
func _test_lane_push() -> void:
	_section("lane_push")

	var b := _arsenal()
	var telling := ToldLaneTable.new()
	var missed := _lane_trials(b, telling)
	_check(missed == "" and telling.told > 0, "a table fed only when told holds the arsenal's row on every tick (told %d)" % telling.told, missed)

	var a := _arsenal()
	var table := LaneTable.new()
	var bad := _lane_trials(a, table)
	_check(bad == "", "a table fed by lane_push holds the arsenal's row on every tick (%d writes)" % table.writes, bad)
	var before := table.writes
	for i in 20:
		a.lane_push(table, 0)
	_check(table.writes == before, "an arsenal nothing wrote to pushes nothing", str(table.writes - before))
	_check(a.lane_push(table, 0, true) and table.writes == before + 1, "a new row is written when asked")
	_done()


## Reloads one random weapon in an arsenal fed to gs-sim and in one left to the script, and compares every step.
func _test_native_reload() -> void:
	_section("native_reload")
	var table: Object = ClassDB.instantiate(&"GSSimPlayerState") if ClassDB.class_exists(&"GSSimPlayerState") else null
	if table == null or not table.has_method(&"write_feed"):
		print("  (no GSSimPlayerState API 10 loaded: the script reload only)")
		# CI has no gs-sim; anywhere else a missing class is a failure, not a skip.
		if not _waived(&"GSSimPlayerState"):
			_check(false, "gs-sim has GSSimPlayerState with write_feed")
		else:
			for i in 2:
				_check(true, "skip: GSSimPlayerState write_feed not loaded")
		_done()
		return
	var row: int = table.call(&"add", 1)
	var rng := RandomNumberGenerator.new()
	rng.seed = 89
	var bad := ""
	var filled := 0
	for trial: int in 60:
		var cat := _catalogue()
		var def := cat.get_def(&"pistol")
		def.reload_per_round = rng.randi_range(0, 1) == 1
		def.infinite_reserve = rng.randi_range(0, 3) == 0
		def.magazine = rng.randi_range(1, 9)
		def.reload_ticks = rng.randi_range(1, 12)
		var reserve := rng.randi_range(0, 12)
		var logs: Array[PackedStringArray] = []
		for native: bool in [true, false]:
			var a := _arsenal(cat)
			a.give(&"pistol")
			a.select(2, 0)
			_drive(a, 0, 1, false)
			if native:
				a.lane_push(table, row, true)
				if trial == 0:
					_check(a._feeds, "the table takes feeds")
			a.current().magazine = 0
			a._ammo.set_count(def.ammo_type, reserve)
			var out := PackedStringArray()
			a.reload_finished.connect(func(s: int, m: int) -> void: out.append("done %d %d" % [s, m]))
			a.ammo_changed.connect(func(k: StringName, n: int) -> void: out.append("ammo %s %d" % [k, n]))
			a.begin_reload(0)
			for t: int in 160:
				a._advance_reload(t)
				out.append("%d %d %d %s" % [a.current().magazine, a._ammo.count(def.ammo_type), a._reload_done_tick, a.is_reloading()])
			filled += a.current().magazine
			logs.append(out)
			_drop(a)
		if logs[0] != logs[1] and bad == "":
			bad = "trial %d" % trial
	_check(bad == "" and filled > 0, "gs-sim fills a magazine as the script does, round for round", bad)
	_done()


## Shoots and switches one random weapon in an arsenal fed to gs-sim and in one left to the script, and compares every tick.
func _test_native_shots() -> void:
	_section("native_shots")
	var table: Object = ClassDB.instantiate(&"GSSimPlayerState") if ClassDB.class_exists(&"GSSimPlayerState") else null
	if table == null or not table.has_method(&"spend_use"):
		print("  (no GSSimPlayerState API 17 loaded: the script spends)")
		for i in 4:
			_check(_waived(&"GSSimPlayerState"), "skip: GSSimPlayerState spend_use not loaded")
		_done()
		return
	var row: int = table.call(&"add", 1)
	var rng := RandomNumberGenerator.new()
	rng.seed = 91
	var bad := ""
	var shots := 0
	for trial: int in 60:
		var cat := _catalogue()
		var def := cat.get_def(&"pistol")
		def.magazine = rng.randi_range(0, 6)
		def.infinite_reserve = rng.randi_range(0, 3) == 0
		def.cost_per_use = rng.randi_range(0, 3)
		def.use_interval_ticks = rng.randi_range(0, 5)
		def.deploy_ticks = rng.randi_range(0, 6)
		var reserve := rng.randi_range(0, 12)
		var logs: Array[PackedStringArray] = []
		for native: bool in [true, false]:
			var a := _arsenal(cat)
			a.give(&"pistol")
			a.give(&"rifle")
			a._ammo.set_count(def.ammo_type, reserve)
			var out := PackedStringArray()
			a.ammo_changed.connect(func(k: StringName, n: int) -> void: out.append("ammo %s %d" % [k, n]))
			a.switched.connect(func(from: int, to: int) -> void: out.append("switched %d %d" % [from, to]))
			var used := [0]
			a.used.connect(func(_o: GSWeaponOutcome) -> void: used[0] += 1)
			a.select(2, 0)
			for t: int in 80:
				if native:
					a.lane_push(table, row, t == 0)
				if t == 50:
					a.select(1, t)
				_drive(a, t, 1, t % 3 != 0)
				var fresh: bool = a.lane_row[GSWeaponArsenal.LANE_SLOT_REV] == a.revision()
				var pays := 1 if a.current() != null and a._can_pay(a.current()) else 0
				if fresh and a.lane_row[GSWeaponArsenal.LANE_CAN_PAY] != pays and bad == "":
					bad = "trial %d tick %d: the row says it can pay %d" % [trial, t, 1 - pays]
				var held := a.current().magazine if a.current() != null else -1
				out.append("%d %d %d %d" % [held, a._ammo.count(def.ammo_type), a._next_use_tick, a._switch_done_tick])
			if native and trial == 0:
				_check(a._spends, "the table works out uses")
			shots += used[0]
			logs.append(out)
			_drop(a)
		if bad == "" and logs[0] != logs[1]:
			bad = "trial %d: gs-sim and script differ" % trial
	_check(bad == "" and shots > 0, "gs-sim's uses and switches are the script's (%d uses)" % shots, bad)
	# A native world takes over the box a player table held: it works out no single use, so the script does until the
	# table is back.
	var seats: RefCounted = (load("res://addons/gs_weapon/runtime/gs_weapon_native_world.gd") as GDScript).new()
	var b := _arsenal(_catalogue())
	b.give(&"pistol")
	b.select(b.current_slot(), 0)
	b.lane_push(table, row, true)
	seats._arsenals[1] = b
	seats._boxes[1] = b._revision_box.slice(1)
	seats._watch(1, b)
	_check(not b._spends and not b._feeds, "an arsenal seated in the native world asks it for no single use or reload")
	seats.world = RefCounted.new()
	seats.unseat(1)
	_check(b._spends and b._revision_box[2] == table, "and asks the player table again once unseated")
	_drop(b)
	_done()
