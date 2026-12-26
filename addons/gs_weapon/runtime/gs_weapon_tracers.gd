class_name GSWeaponTracers
extends MeshInstance3D

## Draws bullet tracers from [signal GSWeaponBullets.tracer] as camera-facing ribbons in one mesh, rebuilt each frame
## (no node per tracer; fine for the browser). Clients only: hits stay server authority. A tracer is a streak
## [member streak_length] long flying at [member speed] from muzzle to target, gone on arrival (API 70); speed 0 = still line.

## GameSpice Sim's ribbons, optional: they own the segments and write the mesh.
const NATIVE_CLASS := &"GSSimTracers"

## Off: tracers made from now on run the script's ageing and ribbon loop, for a side by side check.
static var native_tracers := true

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

## Segments as packed columns: start, end, age (s) and lifetime (s), one row per segment.
var _from := PackedVector3Array()
var _to := PackedVector3Array()
var _age := PackedFloat32Array()
var _life := PackedFloat32Array()
## Each segment's own width and streak length, 0 for the tracers' ([member GSWeaponBallistics.tracer_width]).
var _wide := PackedFloat64Array()
var _long := PackedFloat64Array()
var _mesh := ImmediateMesh.new()
## True while the mesh holds a surface; an idle frame then skips the clear and the GL buffer churn behind it.
var _drawn := false
var _native: RefCounted = null
## Whether the native ribbons hold a segment, so an idle frame makes no call.
var _flying := false


func _init() -> void:
	# A library from before gs-sim API 131 has no size per segment: the script draws then.
	if native_tracers and ClassDB.class_exists(NATIVE_CLASS) and ClassDB.class_has_method(NATIVE_CLASS, &"add_sized"):
		_native = ClassDB.instantiate(NATIVE_CLASS) as RefCounted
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
		return
	_from.append(from)
	_to.append(to)
	_age.append(0.0)
	_life.append(lifetime(from.distance_to(to)))
	_wide.append(wide)
	_long.append(long)
	if max_segments > 0 and _from.size() > max_segments:
		_drop(0)


## How long a segment of [param dist] metres shows: its flight time at [member speed], at least
## [member min_seconds]; [member life] when the speed is 0.
func lifetime(dist: float) -> float:
	if speed <= 0.0:
		return life
	return maxf(dist / speed, min_seconds)


## The drawn part of a segment [param dist] long at [param age] seconds, as fractions [tail, head] of the way from its
## start; all of it with no speed or when shorter than the streak, [param long] metres (0 = [member streak_length]).
# native-twin: GSSimTracers.step
func span_at(dist: float, age: float, long: float = 0.0) -> Vector2:
	var streak := long if long > 0.0 else streak_length
	if speed <= 0.0 or dist <= streak:
		return Vector2(0.0, 1.0)
	var head := minf(streak + age * speed, dist)
	return Vector2((head - streak) / dist, head / dist)


func count() -> int:
	if _native != null:
		return _native.call(&"count")  # perf-lint: allow dynamic_call optional native class, not called per frame
	return _from.size()


# native-twin: GSSimTracers.step
func _drop(i: int) -> void:
	_from.remove_at(i)
	_to.remove_at(i)
	_age.remove_at(i)
	_life.remove_at(i)
	_wide.remove_at(i)
	_long.remove_at(i)


func _process(delta: float) -> void:
	if _native != null:
		if _flying:
			var view := get_viewport().get_camera_3d()
			var from_eye := view.global_position if view != null else Vector3.ZERO
			var left: int = _native.call(&"step", delta, from_eye)  # perf-lint: allow dynamic_call optional native class, one call a frame while a tracer flies
			_flying = left > 0
		return
	if _from.is_empty() and not _drawn:
		return
	_mesh.clear_surfaces()
	_drawn = false
	var i := _from.size() - 1
	while i >= 0:
		_age[i] += delta
		if _age[i] >= _life[i]:
			_drop(i)
		i -= 1
	if _from.is_empty():
		return
	var cam := get_viewport().get_camera_3d()
	var eye := cam.global_position if cam != null else Vector3.ZERO
	_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in _from.size():
		var from := _from[k]
		var to := _to[k]
		var span := span_at(from.distance_to(to), _age[k], _long[k])
		var a := from.lerp(to, span.x)
		var b := from.lerp(to, span.y)
		var side := (b - a).cross(eye - (a + b) * 0.5)
		if side.length_squared() < 0.000001:
			continue
		side = side.normalized() * (_wide[k] if _wide[k] > 0.0 else width) * 0.5
		# A moving streak fades from head to tail; the still line fades out over its life.
		var head_alpha := 1.0
		var tail_alpha := 0.0
		if speed <= 0.0:
			head_alpha = clampf(1.0 - _age[k] / _life[k], 0.0, 1.0)
			tail_alpha = head_alpha
		var head_c := Color(color.r, color.g, color.b, head_alpha)
		var tail_c := Color(color.r, color.g, color.b, tail_alpha)
		_mesh.surface_set_color(tail_c)
		_mesh.surface_add_vertex(a - side)
		_mesh.surface_add_vertex(a + side)
		_mesh.surface_set_color(head_c)
		_mesh.surface_add_vertex(b + side)
		_mesh.surface_set_color(tail_c)
		_mesh.surface_add_vertex(a - side)
		_mesh.surface_set_color(head_c)
		_mesh.surface_add_vertex(b + side)
		_mesh.surface_add_vertex(b - side)
	_mesh.surface_end()
	_drawn = true
