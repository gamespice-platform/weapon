class_name GSWeaponMuzzle
extends RefCounted

## Muzzle flash for a weapon, on GameSpice FX's `GSMuzzleFlash`, reached by path so this addon parses without GameSpice FX.
##
## A weapon's profile picks the size with `extra: {muzzle_flash: big|medium|small|very_small|none}`, which lands in [member GSWeaponDef.params]; absent, the category decides. A headless server builds nothing.

const HOME_META := &"gs_weapon_flash_home"
const SCRIPT_PATH := "res://addons/gs_fx/runtime/gs_muzzle_flash.gd"
const KEY := "muzzle_flash"
## The warm Binbun flash variants; 2 and 3 are pink-white.
const WARM_VARIANTS: Array[int] = [1, 4, 5, 6]
const CHANNEL := "weapon.muzzle"
const CONFIG_PATH := "res://addons/gs_fx/core/gs_muzzle_flash_config.gd"
## The gs-fx API level with `GSMuzzleFlash.warm_items`.
const GS_FX_WARM_LEVEL := 20

## How much of the flash art's own light a weapon's flash keeps. The art's lights are tuned for a lone effect: at full strength a
## shot throws a white pool on the floor and streaks the receiver in front of the camera (judged, zz_m4). A game that wants the
## art's full light sets 1.0 before it builds a flash.
static var light_scale := 0.3

## The flash light's colour and reach in metres, set on every flash built after (needs gs-fx with the light_color/light_range config). A warm orange keeps a flash from throwing a pink pool; alpha 0 or range 0 keep the art's own.
static var light_color := Color(1.0, 0.72, 0.38)
static var light_range := 2.5

## The flash's core and edge colours, written onto its materials (needs gs-fx API 17; alpha 0 keeps the art's own). The art's
## variant 1 drew its shared materials' pink and teal (zz_m4 judge: a pink star); these keep every flash a gunpowder orange.
static var flash_color := Color(1.0, 0.78, 0.42)
static var flash_edge_color := Color(1.0, 0.45, 0.12)
## The art's emission against its own: at full strength a first-person flash blooms into a white cloud (zz_m4 judge).
static var emission_scale := 0.55
## The flash's size against the art's own (about 1.5 m long, made for a lone effect): on someone else's gun and on the
## first-person gun. 1.0 keeps the art's size.
static var world_scale := 0.35
static var first_person_scale := 0.45
## A first-person flash while aiming down sights, against its hip size: the optic's body sits between the eye and the
## muzzle and hid the flash (zz_m4 judge round 11), so it is larger and lifted [member aim_lift] metres above the barrel's line.
static var aim_scale := 1.9
static var aim_lift := 0.035

## How long [method warm_done] waits for a flash pool before giving up, so a loading gate held on it always opens.
static var warm_timeout_msec := 4000

## Flashes built ahead by [method warm], keyed by size and view, waiting for [method attach].
static var _spares := {}
static var _warm_msec := 0
static var _config: Resource = null


## The profile's size name ("big", "none"...), or "" when the weapon does not say.
static func flash_name(def: GSWeaponDef) -> String:
	if def == null:
		return ""
	return str(def.params.get(KEY, ""))


## Builds a flash under [param parent] (a muzzle point or view-model node) and returns it, or null with no GameSpice FX, no display, or a size of none. Call [method fire] per shot.
static func attach(
	parent: Node3D, category: String, def: GSWeaponDef = null,
	first_person: bool = false, suppressed: bool = false
) -> Node3D:
	if parent == null or not ResourceLoader.exists(SCRIPT_PATH):
		return null
	var script: GDScript = load(SCRIPT_PATH)
	if not script.call("available"):
		return null
	var extra := {KEY: flash_name(def)}
	var size: int = script.call("size_for", category, extra, suppressed)
	if size == 0:
		return null
	var key := _key(size, first_person)
	var spare: Variant = _spares.get(key)
	_spares.erase(key)
	var flash: Node3D = null
	if spare != null and is_instance_valid(spare):
		# A spare outlives its host (static), so a scene change frees it: typing it before the check errors.
		flash = spare
		# Warmed under the node it is attached to: moving a built flash re-enters its whole subtree, which costs as much as building it.
		flash.process_mode = Node.PROCESS_MODE_INHERIT
		# The spare is taken: start the next one for this size and view now, a node a frame, so a second gun of the same flash size finds its flash built instead of building it inside its first shot.
		if parent.is_inside_tree():
			Callable(GSWeaponMuzzle, "warm").call_deferred(parent, category, def, first_person, suppressed)
		if flash.get_parent() == parent:
			return flash
		if flash.get_parent() != null:
			flash.get_parent().remove_child(flash)
	else:
		flash = script.new()
		flash.set("size", size)
		flash.set("first_person", first_person)
		flash.set("variant", WARM_VARIANTS[hash(key) % WARM_VARIANTS.size()])
		flash.set("config", _tuned())
	parent.add_child(flash)
	return flash


## Sets [param flash] (from [method attach]) to its aimed-down-sights or hip form: call it before each [code]fire()[/code] with whether the view is aimed. With gs-fx API 18 an aimed flash also draws at its config's [code]aimed_opacity[/code]. The flash keeps its place when [param aimed] is false.
static func set_aimed(flash: Node3D, aimed: bool) -> void:
	if flash == null:
		return
	if not flash.has_meta(HOME_META):
		flash.set_meta(HOME_META, flash.position)
	var home: Vector3 = flash.get_meta(HOME_META)
	flash.scale = Vector3.ONE * (aim_scale if aimed else 1.0)
	flash.position = home + (Vector3(0.0, aim_lift, 0.0) if aimed else Vector3.ZERO)
	# gs-fx API 18 dims an aimed first-person flash (its config's aimed_opacity), so the larger flash never floods the optic's lens.
	if flash.has_method(&"set_aimed"):  # perf-lint: allow dynamic_call once per shot; gs-fx is optional, so its class is not named
		flash.call(&"set_aimed", aimed)  # perf-lint: allow dynamic_call once per shot


## Starts building a flash for [param category] under [param host] (put the node [method attach] will get as its parent, in the tree, under the loading cover; a flash warmed elsewhere is moved, which re-enters it): its pool fills one instance a frame, and the next [method attach] for the same size and view takes it, so the first shot builds nothing. False with no GameSpice FX, no display or a size of none.
static func warm(
	host: Node, category: String, def: GSWeaponDef = null,
	first_person: bool = false, suppressed: bool = false
) -> bool:
	if host == null or not ResourceLoader.exists(SCRIPT_PATH):
		return false
	var script: GDScript = load(SCRIPT_PATH)
	if not script.call("available"):
		return false
	var size: int = script.call("size_for", category, {KEY: flash_name(def)}, suppressed)
	if size == 0:
		return false
	var key := _key(size, first_person)
	if _spares.has(key) and is_instance_valid(_spares[key]) and (_spares[key] as Node).is_inside_tree():
		return true
	if _spares.has(key) and is_instance_valid(_spares[key]):
		(_spares[key] as Node).queue_free()
	var flash: Node3D = script.new()
	flash.set("size", size)
	flash.set("first_person", first_person)
	# Variants 2 and 3 of the Binbun flashes are pink-white and read as a pink star on a gun; pick among the warm ones.
	flash.set("variant", WARM_VARIANTS[hash(key) % WARM_VARIANTS.size()])
	flash.set("config", _tuned())
	# The host may be a node a load gate froze (disabled): an inheriting flash would never build its pool.
	flash.process_mode = Node.PROCESS_MODE_ALWAYS
	host.add_child(flash)
	_spares[key] = flash
	_warm_msec = Time.get_ticks_msec()
	return true


## The meshes and materials every weapon flash draws (the warm variants, every size), for the loading cover's
## [method GSLoadGate.warm_up], so the first shot compiles no flash shader (489 ms on staging02 in Zombie Zone). Empty with no
## GameSpice FX, no display, or a gs-fx older than API 20.
static func warm_items() -> Array[Resource]:
	var out: Array[Resource] = []  # perf-lint: allow alloc once, under the loading cover
	if not ResourceLoader.exists(SCRIPT_PATH):
		return out
	var script: GDScript = load(SCRIPT_PATH)
	if not script.call("available") or GSAddonApi.build_level("gs_fx") < GS_FX_WARM_LEVEL:  # perf-lint: allow dynamic_call once at load
		return out
	var items: Array = script.call("warm_items", WARM_VARIANTS)  # perf-lint: allow all once at load (by name: gs-fx may be absent)
	for item: Variant in items:
		if item is Resource:
			out.append(item as Resource)
	return out


## True once every flash [method warm] started has its pool built. A flash outside the tree never builds one (its host was freed or never entered), and a pool still unbuilt after [member warm_timeout_msec] is given up on, so a gate held on this opens.
static func warm_done() -> bool:
	var timed_out := Time.get_ticks_msec() - _warm_msec > warm_timeout_msec
	for key: Variant in _spares.keys():
		var flash: Variant = _spares[key]
		if not is_instance_valid(flash) or not (flash as Node).is_inside_tree():
			continue
		if not bool(flash.call("is_ready")):
			if not timed_out:
				return false
			GSLog.warn(CHANNEL, "flash pool not built in time; giving up", {"key": str(key), "msec": warm_timeout_msec})
			_spares.erase(key)
			(flash as Node).queue_free()
	return true


## How many warmed flashes wait for an [method attach].
static func spare_count() -> int:
	return _spares.size()


## The flash config every weapon flash shares: the art's defaults with the light turned down to [member light_scale], and the
## colours, emission and sizes above. Rebuilt only when one of them changed.
const _LIGHT_PROPS: Array[StringName] = [
	&"light_scale", &"light_color", &"light_range", &"flash_color", &"flash_edge_color",
	&"emission_scale", &"world_scale", &"first_person_scale",
]
static var _applied_scale := -1.0
static var _applied_color := Color()
static var _applied_range := -1.0
static var _applied_core := Color()
static var _applied_edge := Color()
static var _applied_emission := -1.0
static var _applied_world := -1.0
static var _applied_fp := -1.0


static func _tuned() -> Resource:
	if _config == null or _stale():
		var cfg: Resource = (load(CONFIG_PATH) as GDScript).new()
		for prop: StringName in _LIGHT_PROPS:
			# An older gs-fx lacks the colour and size fields: set only what its config has.
			if prop in cfg:
				cfg.set(prop, _light_value(prop))
		_config = cfg
		_applied_scale = light_scale
		_applied_color = light_color
		_applied_range = light_range
		_applied_core = flash_color
		_applied_edge = flash_edge_color
		_applied_emission = emission_scale
		_applied_world = world_scale
		_applied_fp = first_person_scale
	return _config


static func _stale() -> bool:
	return (_applied_scale != light_scale or _applied_color != light_color or _applied_range != light_range
		or _applied_core != flash_color or _applied_edge != flash_edge_color or _applied_emission != emission_scale
		or _applied_world != world_scale or _applied_fp != first_person_scale)


static func _light_value(prop: StringName) -> Variant:
	match prop:
		&"light_color":
			return light_color
		&"light_range":
			return light_range
		&"flash_color":
			return flash_color
		&"flash_edge_color":
			return flash_edge_color
		&"emission_scale":
			return emission_scale
		&"world_scale":
			return world_scale
		&"first_person_scale":
			return first_person_scale
	return light_scale


static func _key(size: int, first_person: bool) -> String:
	return "%d/%s" % [size, first_person]


## Plays one flash; false when [param flash] is null or skipped.
static func fire(flash: Node3D) -> bool:
	return flash != null and is_instance_valid(flash) and bool(flash.call("fire"))
