class_name GSWeaponTracers
extends MeshInstance3D

## Draws bullet tracers from [signal GSWeaponBullets.tracer] as camera-facing ribbons in one mesh, rebuilt each frame
## (no node per tracer; fine for the browser). Clients only: hits stay server authority. A tracer is a streak
## [member streak_length] long flying at [member speed] from muzzle to target, gone on arrival (API 70); speed 0 = still line.

## GameSpice Sim's ribbons own the segments, age them and write the mesh.
const NATIVE_CLASS := &"GSSimTracers"
const Native := preload("res://addons/gs_weapon/core/gs_weapon_native.gd")

var width: float = 0.05:
	set(v):
		width = v
		_push_style()
## With [member speed] 0, how long the whole line shows (fading out). With a speed, unused.
var life: float = 0.12
var color: Color = Color(1.0, 0.85, 0.45):
	set(v):
		color = v
		_push_style()
## How fast the streak flies (m/s). 0 draws the whole segment at once for [member life] seconds.
var speed: float = 400.0:
	set(v):
		speed = v
		_push_style()
## The streak's length (m); a segment shorter than this shows whole.
var streak_length: float = 1.5:
	set(v):
		streak_length = v
		_push_style()
## The least time a streak shows, so a close hit still draws (s).
var min_seconds: float = 0.03
## Most segments kept; older ones drop first. 0 keeps every one.
var max_segments: int = 256

var _mesh := ImmediateMesh.new()
var _native: RefCounted = null
## Whether the native ribbons hold a segment, so an idle frame makes no call.
var _flying := false


func _init() -> void:
	_native = Native.make(NATIVE_CLASS, &"add_sized", 131)
	if _native != null:
		_native.call(&"attach", _mesh)
		_push_style()


func _push_style() -> void:
	if _native != null:
		_native.call(&"set_style", width, color, speed, streak_length)  # perf-lint: allow dynamic_call optional native class, only when the look changes


func _ready() -> void:
	mesh = _mesh
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	m.albedo_color = color
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material_override = m


## Connect to a [GSWeaponBullets]. Each bullet draws at its own gun's `tracer_width` and `tracer_length`.
func follow(bullets: GSWeaponBullets) -> void:
	bullets.tracer.connect(add.bind(bullets))  # perf-lint: allow dynamic_call wired once, not per frame


## One tracer segment from [param from] to [param to]. [param bullets], when given, is where bullet [param id] flies.
func add(id: int, from: Vector3, to: Vector3, bullets: GSWeaponBullets = null) -> void:
	var tuning := bullets.tuning_of(id) if bullets != null else null
	if tuning != null:
		add_sized(from, to, tuning.tracer_width, tuning.tracer_length)
	else:
		add_sized(from, to, 0.0, 0.0)


## One tracer segment [param wide] metres across with a streak of [param long] metres; 0 = [member width] and
## [member streak_length].
# native-twin: GSSimTracers.add_sized
func add_sized(from: Vector3, to: Vector3, wide: float, long: float) -> void:
	if _native != null:
		_native.call(&"add_sized", from, to, lifetime(from.distance_to(to)), max_segments, wide, long)  # perf-lint: allow dynamic_call optional native class
		_flying = true


## How long a segment of [param dist] metres shows: its flight time at [member speed], at least
## [member min_seconds]; [member life] when the speed is 0.
func lifetime(dist: float) -> float:
	if speed <= 0.0:
		return life
	return maxf(dist / speed, min_seconds)


func count() -> int:
	if _native != null:
		return _native.call(&"count")  # perf-lint: allow dynamic_call optional native class, not called per frame
	return 0


# native-twin: GSSimTracers.step
func _process(delta: float) -> void:
	if not _flying:
		return
	var view := get_viewport().get_camera_3d()
	var from_eye := view.global_position if view != null else Vector3.ZERO
	var left: int = _native.call(&"step", delta, from_eye)  # perf-lint: allow dynamic_call optional native class, one call a frame while a tracer flies
	_flying = left > 0
