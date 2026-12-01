class_name GSWeaponTracers
extends MeshInstance3D

## Draws bullet tracers from [signal GSWeaponBullets.tracer] as camera-facing ribbons in one mesh,
## rebuilt each frame (no node per tracer; fine for the browser). Clients only: hits stay server authority.
##
## A tracer is a streak [member streak_length] long flying from the muzzle to the target at [member speed]
## and gone on arrival, bright at its head and fading to its tail (API 70). Drawn whole from muzzle to
## target it hung as a still beam for its life (judged on zz_m4). [member speed] 0 keeps that old line.

var width: float = 0.05
## With [member speed] 0, how long the whole line shows (fading out). With a speed, unused.
var life: float = 0.12
var color: Color = Color(1.0, 0.85, 0.45)
## How fast the streak flies (m/s). 0 draws the whole segment at once for [member life] seconds.
var speed: float = 400.0
## The streak's length (m); a segment shorter than this shows whole.
var streak_length: float = 1.5
## The least time a streak shows, so a close hit still draws (s).
var min_seconds: float = 0.03
## Most segments kept; older ones drop first. 0 keeps every one.
var max_segments: int = 256

## Segments as packed columns: start, end, age (s) and lifetime (s), one row per segment.
var _from := PackedVector3Array()
var _to := PackedVector3Array()
var _age := PackedFloat32Array()
var _life := PackedFloat32Array()
var _mesh := ImmediateMesh.new()
## True while the mesh holds a surface; an idle frame then skips the clear and the GL buffer churn behind it.
var _drawn := false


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


## Connect to a [GSWeaponBullets].
func follow(bullets: GSWeaponBullets) -> void:
	bullets.tracer.connect(add)


## One tracer segment from [param from] to [param to].
func add(_id: int, from: Vector3, to: Vector3) -> void:
	_from.append(from)
	_to.append(to)
	_age.append(0.0)
	_life.append(lifetime(from.distance_to(to)))
	if max_segments > 0 and _from.size() > max_segments:
		_drop(0)


## How long a segment of [param dist] metres shows: its flight time at [member speed], at least
## [member min_seconds]; [member life] when the speed is 0.
func lifetime(dist: float) -> float:
	if speed <= 0.0:
		return life
	return maxf(dist / speed, min_seconds)


## The drawn part of a segment [param dist] long at [param age] seconds, as fractions [tail, head] of
## the way from its start; the whole of it with no speed or when shorter than the streak.
func span_at(dist: float, age: float) -> Vector2:
	if speed <= 0.0 or dist <= streak_length:
		return Vector2(0.0, 1.0)
	var head := minf(streak_length + age * speed, dist)
	return Vector2((head - streak_length) / dist, head / dist)


func count() -> int:
	return _from.size()


func _drop(i: int) -> void:
	_from.remove_at(i)
	_to.remove_at(i)
	_age.remove_at(i)
	_life.remove_at(i)


func _process(delta: float) -> void:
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
		var span := span_at(from.distance_to(to), _age[k])
		var a := from.lerp(to, span.x)
		var b := from.lerp(to, span.y)
		var side := (b - a).cross(eye - (a + b) * 0.5)
		if side.length_squared() < 0.000001:
			continue
		side = side.normalized() * width * 0.5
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
