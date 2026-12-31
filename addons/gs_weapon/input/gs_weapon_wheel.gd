class_name GSWeaponWheel
extends Resource

## Previous/next weapon from the mouse wheel or a gamepad: the settings of one shared walk over a ring of slots.
## GameSpice Sim reads these fields and takes the step on each input event; nothing here runs per event.

## InputMap actions; the defaults are GameSpice Menu's rebindable rows, named by string so nothing is required.
@export var next_action: StringName = &"gs_menu_weapon_next"
@export var previous_action: StringName = &"gs_menu_weapon_previous"
## Raw pad buttons that also step (-1 turns one off). Skipped when the action is bound to them already.
@export var next_joy_button: int = JOY_BUTTON_RIGHT_SHOULDER
@export var previous_joy_button: int = JOY_BUTTON_LEFT_SHOULDER
## Wrap past either end; off stops at the first and last entry.
@export var wrap: bool = true

## `func() -> Array`: the entries in hand-order. Fewer than two means there is nothing to step to.
var ring_provider: Callable
## `func() -> Variant`: the entry in hand now. One not in the ring steps to the first.
var current_provider: Callable
## `func() -> bool`: true while the wheel must do nothing (dead, spectating, holding a prop).
var blocked: Callable


## A wheel over an arsenal's carried slots, in slot order.
static func from_arsenal(arsenal: Object) -> GSWeaponWheel:
	var w := GSWeaponWheel.new()
	w.ring_provider = func() -> Array: return arsenal.call("slots")
	w.current_provider = func() -> Variant: return arsenal.call("current_slot")
	return w


func describe() -> Dictionary:
	return {
		"next_action": String(next_action),
		"previous_action": String(previous_action),
		"wrap": wrap,
		"ring": ring_provider.call() if ring_provider.is_valid() else [],
		"blocked": blocked.is_valid() and bool(blocked.call()),
	}
