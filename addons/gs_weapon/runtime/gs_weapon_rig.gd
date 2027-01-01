@tool
class_name GSWeaponRig
extends Node

## The typed face of a weapon rig: what a host (an NPC driver, a server's player loop, a net bridge) calls every tick.
## A pack's rig (zee-gs-weapons' ZeeWeaponRig) extends this, so a host holds a [GSWeaponRig] and calls it directly.
## The base does nothing: [method simulate_tick] answers "nothing" until a subclass replaces it.

## The arsenal the rig drives, once it is set up. Null before.
var arsenal: GSWeaponArsenal = null


## Whether the rig has been set up and can take a command.
func is_ready() -> bool:
	return arsenal != null


## The definition of the weapon in hand, or null with nothing in hand.
# hot-script: rules runs at load, on an event or for tools. Per-tick work here: WRITE IT IN RUST.
func current_def() -> GSWeaponDef:
	return arsenal.current_def() if arsenal != null else null


## Whether [method simulate_tick] with this command and no context only ticks the weapon in hand (no context to build).
func would_idle(_command: GSWeaponCommand) -> bool:
	return false


## One tick of one command. [param ctx] null lets the rig build its own context.
func simulate_tick(_command: GSWeaponCommand, _tick: int, _ctx: GSWeaponContext = null) -> GSWeaponOutcome:
	return GSWeaponOutcome.nothing("GSWeaponRig.simulate_tick: the subclass did not replace it.")
