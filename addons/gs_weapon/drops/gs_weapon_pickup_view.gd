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
		if _label != null:
			GSSimWeaponPrompt.resize(self)

## Lowest screen height, as a fraction of the viewport, the panel's centre may reach. A weapon underfoot projects to the bottom edge, where a game's vitals and ammunition sit; the panel slides up to here at the same depth instead. 1 turns it off.
var screen_limit_y: float = 0.78

## Highest the panel's centre may reach, as a fraction of the viewport from the top: the weapon is looked at, so a panel over it sits on the aim point. It slides down to here at the same depth. 0 turns it off.
var screen_floor_y: float = 0.62

const BASE_PIXEL_SIZE := 0.0011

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
	GSSimWeaponPrompt.show(self, info, fill)


## The panel text: name, ammunition and what the key does.
func text_for(info: Dictionary) -> String:
	return GSSimWeaponPrompt.text(self, info)
