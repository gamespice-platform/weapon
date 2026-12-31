@tool
extends GSSimWeaponScopeNode

## What a player sees through a scope: the world through a circle, black around it, and a reticle; drawn, no texture.
## [b]A Control a game places, not something the view model adds[/b] (that is a 3D node that knows nothing of the HUD): put
## one in the HUD full-rect and set [member fraction] each frame from `aim_fraction()` while `is_scoped()`, or by your own rule.

## The circle's diameter as a fraction of the screen's shorter side.
@export_range(0.2, 1.0, 0.01) var circle: float = 0.9

@export var surround_colour: Color = Color(0.0, 0.0, 0.0, 1.0)
@export var reticle_colour: Color = Color(0.0, 0.0, 0.0, 0.9)
## A faint green cast over the glass; alpha 0 for clear glass.
@export var glass_tint: Color = Color(0.45, 0.85, 0.55, 0.06)
## The dark metal ring round the lens.
@export var rim_colour: Color = Color(0.03, 0.03, 0.035, 1.0)

## Reticle line width in pixels at a 1080-pixel-tall screen; scaled with the screen.
@export_range(0.5, 8.0, 0.5) var reticle_width: float = 1.5

## A soft dark edge inside the circle, as a fraction of its radius. 0 for a hard edge.
@export_range(0.0, 0.5, 0.01) var vignette: float = 0.16

## The rim's thickness as a fraction of the radius.
@export_range(0.0, 0.2, 0.005) var rim_width: float = 0.035

## Fine mil-style tick marks along the thin part of the crosshair.
@export var mil_ticks: bool = true

## Colour fringing at the lens edge, in pixels at 1080 tall. 0 for none.
@export_range(0.0, 6.0, 0.25) var fringe: float = 1.5

## Mode 1: the lens's diameter as a fraction of the screen's shorter side.
@export_range(0.15, 0.9, 0.01) var lens_circle: float = 0.46

@export_range(64, 2048, 1) var lens_pixels: int = 768

## Mode 1: how much the lens's field of view is of the camera's: 0.25 is a 4x zoom.
var lens_zoom: float = 1.0
## Mode 1: the lens picture has the full aim's size as soon as it shows.
var lens_full_size: bool = false
## Mode 1: whether the lens picture carries the omni and spot shadow atlas.
var lens_shadows: bool = true

var _source: Camera3D = null
var _hide_mask: int = 0
var _port: SubViewport = null
var _cam: Camera3D = null
var _lens: Object = null


func _ready() -> void:
	_lens = GSNativeHooks.make(&"GSSimScopeLens", "the scope lens and its redraw need gs-sim")
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Anchors AND offsets: `set_anchors_preset` alone keeps the zero offsets a new Control
	# has, so it fills nothing and the scope never draws (the first render had none).
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


## Gives the lens (mode 1) the camera it looks through the same way as, and the render layers to leave out of its picture
## (the view model's, so the gun is not drawn into its own scope).
func bind_camera(camera: Camera3D, hide_layers: int = 0) -> void:
	_source = camera
	_hide_mask = hide_layers


## The hash of the style last taken from a view: a style is copied when it changes, not every frame.
var _style_hash := {}.hash()
var _style_every_frame := false
## The view and the style object of the last full [method follow]. While the scope stays down and both are the same objects
## only [member mode] is taken: nothing is drawn, and the first frame of the next aim-in takes everything again.
var _rest_view := 0
var _rest_style: Dictionary = {}


## Takes the scope's look from [param view] for this frame: nothing for a weapon without a scope.
## The view model is duck-typed: one without a `scope_mode` or `scope_clear()` (an older
## ZeeViewModel) keeps the lens look and no walk-clear.
# native-twin: GSSimScopeLens.follow
func follow(view: Object) -> void:
	if _lens == null:
		_lens = GSNativeHooks.make(&"GSSimScopeLens", "the scope lens and its redraw need gs-sim")
	if _lens != null:
		_lens.follow(self, view)


func describe() -> Dictionary:
	return {"fraction": fraction, "circle": circle, "lens_scale": lens_scale, "mode": mode, "clear": clear}
