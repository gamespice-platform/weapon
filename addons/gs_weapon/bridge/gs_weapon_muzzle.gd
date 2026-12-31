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
	return ClassDB.class_call_static(&"GSSimWeaponMuzzle", &"attach", parent, category, def, first_person, suppressed)


## Sets [param flash] (from [method attach]) to its aimed-down-sights or hip form: call it before each [code]fire()[/code] with whether the view is aimed. With gs-fx API 18 an aimed flash also draws at its config's [code]aimed_opacity[/code]. The flash keeps its place when [param aimed] is false.
static func set_aimed(flash: Node3D, aimed: bool) -> void:
	if flash != null:
		ClassDB.class_call_static(&"GSSimWeaponMuzzle", &"aim", flash, aimed)


## Starts building a flash for [param category] under [param host] (put the node [method attach] will get as its parent, in the tree, under the loading cover; a flash warmed elsewhere is moved, which re-enters it): its pool fills one instance a frame, and the next [method attach] for the same size and view takes it, so the first shot builds nothing. False with no GameSpice FX, no display or a size of none.
static func warm(
	host: Node, category: String, def: GSWeaponDef = null,
	first_person: bool = false, suppressed: bool = false
) -> bool:
	if host == null or not ResourceLoader.exists(SCRIPT_PATH):
		return false
	return ClassDB.class_call_static(&"GSSimWeaponMuzzle", &"warm", host, category, def, first_person, suppressed)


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
	return ClassDB.class_call_static(&"GSSimWeaponMuzzle", &"tuned")


## Plays one flash; false when [param flash] is null or skipped.
static func fire(flash: Node3D) -> bool:
	return flash != null and is_instance_valid(flash) and ClassDB.class_call_static(&"GSSimWeaponMuzzle", &"fire", flash)


