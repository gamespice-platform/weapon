class_name GSWeaponPickupView
extends Node3D

## The prompt over a dropped weapon: name, ammunition, key glyph and a hold circle. Draws only; the game
## feeds it [method GSWeaponDrops.prompt_for]. Text comes through [member translate], a
## [code]Callable(key, fallback) -> String[/code], so a locale addon can supply it.

const CIRCLE_SHADER := """shader_type spatial;
render_mode unshaded, depth_test_disabled, cull_disabled, blend_mix;
uniform float progress = 0.0;
uniform vec4 fill_color : source_color = vec4(1.0, 0.85, 0.2, 1.0);
uniform vec4 back_color : source_color = vec4(0.0, 0.0, 0.0, 0.55);
void fragment() {
	vec2 p = UV - vec2(0.5);
	float r = length(p) * 2.0;
	float ring = step(0.62, r) * step(r, 1.0);
	float a = atan(p.x, -p.y) / 6.28318530718;
	a = a < 0.0 ? a + 1.0 : a;
	float on = step(a, progress);
	ALBEDO = mix(back_color.rgb, fill_color.rgb, on);
	ALPHA = ring * mix(back_color.a, 1.0, on);
}
"""

## [code]translate.call(key, fallback) -> String[/code]; unset shows the English fallback.
var translate: Callable = Callable()
## Display name of a weapon id; unset shows the id.
var name_of: Callable = Callable()
## Text for the use key (follows the binding); the game sets it when the binding changes.
var key_text: String = "E"
## Metres above the weapon the panel floats.
var lift: float = 0.45
## Size of the panel text, as a multiple of the base size; 1 is the old small text.
var text_scale: float = 1.6:
	set(value):
		text_scale = maxf(value, 0.1)
		_size_text(null)

## Lowest screen height, as a fraction of the viewport, the panel's centre may reach. A weapon underfoot projects to the bottom edge, where a game's vitals and ammunition sit; the panel slides up to here at the same depth instead. 1 turns it off.
var screen_limit_y: float = 0.78

## Highest the panel's centre may reach, as a fraction of the viewport from the top: the weapon is looked at, so a panel over it sits on the aim point. It slides down to here at the same depth. 0 turns it off.
var screen_floor_y: float = 0.62

const BASE_PIXEL_SIZE := 0.0011
## Half the vertical field of view's tangent (75 degrees) at which [constant BASE_PIXEL_SIZE] is the panel's size; other cameras, an aim-down zoom included, are compensated to the same size on screen.
const REFERENCE_HALF_TAN := 0.7673

var _label: Label3D
var _circle: MeshInstance3D
var _material: ShaderMaterial
var _info: Dictionary = {}


func _ready() -> void:
	visible = false
	_label = Label3D.new()
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.no_depth_test = true
	_label.fixed_size = true
	_label.pixel_size = BASE_PIXEL_SIZE * text_scale
	_label.font_size = 40
	# Opaque white on a thick black edge: a faint panel was lost over the killfeed and the sky.
	_label.modulate = Color.WHITE
	_label.outline_modulate = Color(0.0, 0.0, 0.0, 1.0)
	_label.outline_size = 18
	_label.render_priority = 10
	_label.outline_render_priority = 9
	add_child(_label)
	var shader := Shader.new()
	shader.code = CIRCLE_SHADER
	_material = ShaderMaterial.new()
	_material.shader = shader
	# Under the text (10) and its outline (9): the circle must never cover the panel.
	_material.render_priority = 8
	_circle = MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(0.16, 0.16)
	_circle.mesh = quad
	_circle.material_override = _material
	_circle.visible = false
	add_child(_circle)


## Shows the prompt for [param info] ([method GSWeaponDrops.prompt_for]); empty hides it.
## [param fill] is the hold circle, 0..1.
func show_prompt(info: Dictionary, fill: float = 0.0) -> void:
	if info.is_empty():
		visible = false
		_info = {}
		return
	visible = true
	global_position = _clear_of_hud((info["at"] as Vector3) + Vector3.UP * lift)
	if _label == null:
		return
	_size_text(get_viewport().get_camera_3d() if is_inside_tree() else null)
	if info != _info:
		_info = info
		_label.text = text_for(info)
	_circle.visible = fill > 0.0
	if fill > 0.0:
		_material.set_shader_parameter("progress", fill)
		_face_camera()


# hot-script: one property write on the engine's label while a prompt shows
## The panel's text keeps one size on screen whatever [param cam]'s field of view is.
func _size_text(cam: Camera3D) -> void:
	if _label == null:
		return
	var zoom := 1.0
	if cam != null:
		zoom = 1.0 / (absf(cam.get_camera_projection().y.y) * REFERENCE_HALF_TAN)
	_label.pixel_size = BASE_PIXEL_SIZE * text_scale * zoom


## [param world] moved on the screen, at its own depth, into the band [member screen_floor_y]..[member screen_limit_y].
func _clear_of_hud(world: Vector3) -> Vector3:
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam == null or cam.is_position_behind(world):
		return world
	var height := cam.get_viewport().get_visible_rect().size.y
	var at := cam.unproject_position(world)
	var limit := clampf(at.y, height * screen_floor_y, maxf(height * screen_limit_y, height * screen_floor_y))
	if screen_limit_y >= 1.0:
		limit = maxf(at.y, height * screen_floor_y)
	if is_equal_approx(limit, at.y):
		return world
	var depth := -(cam.global_transform.affine_inverse() * world).z
	return cam.project_position(Vector2(at.x, limit), depth)


## The panel text: name, ammunition and what the key does.
func text_for(info: Dictionary) -> String:
	var id := StringName(info.get("weapon", &""))
	var shown: String = String(name_of.call(id)) if name_of.is_valid() else String(id).capitalize()
	var mag := int(info.get("magazine", 0))
	var reserve := int(info.get("reserve", 0))
	var mode: String = info.get("mode", "take")
	var action: String
	if mode == "swap" and bool(info.get("hold", false)):
		action = _crossed(_t("weapon.pickup.ammo", "Take ammo"), not bool(info.get("ammo_ok", true)))
		action += "  (%s)" % _t("weapon.pickup.hold_replace", "hold: replace")
	elif mode == "ammo":
		action = _crossed(_t("weapon.pickup.ammo", "Take ammo"), not bool(info.get("ammo_ok", true)))
		action += "  (%s)" % _t("weapon.pickup.hold_replace", "hold: replace")
	else:
		action = _t("weapon.pickup.%s" % mode, {"take": "Take", "swap": "Replace"}.get(mode, "Take"))
	if not bool(info.get("can_take", true)):
		action = _t("weapon.pickup.cannot", "Cannot carry")
	return "%s\n%s %d / %d\n[%s] %s" % [shown, _t("weapon.pickup.magazine", "Ammo"), mag, mag + reserve, key_text, action]


## Strikes [param text] through (combining long stroke) when [param crossed]: the key does nothing here.
func _crossed(text: String, crossed: bool) -> String:
	if not crossed:
		return text
	var out := ""
	for c in text:
		out += c + "\u0336"
	return out


func _t(key: String, fallback: String) -> String:
	return String(translate.call(key, fallback)) if translate.is_valid() else fallback


func _face_camera() -> void:
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam == null:
		return
	_circle.global_transform = Transform3D(cam.global_transform.basis, global_position + Vector3.DOWN * lift)
