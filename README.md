[![Weapon - GameSpice addon](https://raw.githubusercontent.com/gamespice-platform/weapon/main/docs/banner.png)](https://moddingcommunity.com/a/42-gs-weapon)

What a player holds and uses: a catalogue of weapon definitions that each name a behaviour script by path. Guns, bows, melee, thrown charges, beams, and anything your game writes that none of those describe. Adding a weapon is a script, a definition and a row in a table, never an edit to the addon.

GameSpice addon, MIT licence, built with Claude Code; run `examples/weapon_selftest.tscn` headless for the tests. Weapons in the games of [Zee's Games](https://zeesgames.com) are defined and fired through it on live servers. Bug reports go to the [issue tracker](https://github.com/gamespice-platform/weapon/issues).

## Install

1. Get [Godot 4.7](https://godotengine.org/download).
2. Either use [GameSpice Bootstrap](https://github.com/gamespice-platform/bootstrap), which clones every project and links the addons, or copy `addons/gs_weapon/`, gs-core's `addons/gs_core/` and [GameSpice Combat](https://github.com/gamespice-platform/combat)'s `addons/gs_combat/` into your project and enable gs-weapon in *Project > Project Settings > Plugins*.

It needs [GameSpice Core](https://github.com/gamespice-platform/core) and GameSpice Combat. [GameSpice Loadout](https://github.com/gamespice-platform/loadout) and [GameSpice Inventory](https://github.com/gamespice-platform/inventory) are optional.

## Use

```gdscript
var arsenal := GSWeaponArsenal.new()
arsenal.catalogue = my_catalogue
arsenal.authority = is_server
add_child(arsenal)
arsenal.setup()

arsenal.give(&"rifle")

# once a tick
var ctx := GSWeaponContext.make(player_id, tick, eye_position, aim_direction)
ctx.speed = state.horizontal_speed()
ctx.airborne = not state.is_grounded()

var outcome := arsenal.simulate_tick(command, ctx, previous_command)

for shot in outcome.shots:
    combat.resolve_shot(shot)

for spawn in outcome.spawns:
    my_projectiles.launch(spawn)
```

## A new weapon

A behaviour is a script that returns what a use produced:

```gdscript
extends "res://addons/gs_weapon/behaviour/gs_weapon_behaviour.gd"

func _use(ctx: GSWeaponContext) -> GSWeaponOutcome:
    var out := GSWeaponOutcome.of(GSWeaponOutcome.KIND_SPAWN)
    var arrow := GSWeaponSpawn.make(&"arrow", ctx.origin, ctx.direction * lerpf(
        25.0, 90.0, ctx.charge
    ), ctx.entity)
    arrow.damage = lerpf(14.0, 70.0, ctx.charge)
    arrow.gravity_scale = 1.0
    out.add_spawn(arrow)
    return out
```

A bow is a row in a table with fire mode `CHARGE`; the arsenal accumulates the draw and the behaviour reads `ctx.charge`. A crossbow is the same row with `SEMI` and a reload.

| Fire mode | When a use happens |
| --- | --- |
| `SEMI` | On the press. |
| `AUTO` | Repeatedly while held. |
| `BURST` | A count per press. |
| `CHARGE` | Builds while held, fires on release. |
| `HOLD` | Every tick the button is down (beams, physics guns). |

Durations are counted in ticks. A definition that sets `authored_tick_rate` is scaled to the rate the arsenal runs at, so a weapon written for 64 Hz behaves the same on a 128 Hz server.

## Design rules

- **The script is a path, not a `class_name`.** A GameSpice Cloud pack mounted at runtime does not register its `class_name` globals, so naming by path is what lets downloaded content bring its own weapons.
- **A behaviour decides that a use happened, never what it hit.** It returns a `GSWeaponOutcome`; gs-combat resolves shots against the world at the tick the trigger was pulled, so a client can predict and the server decide.
- **Behaviours are pure functions of the context**: an origin and direction, a tick, an entity id. Scatter comes from a hash of shooter, tick, use index and pellet index rather than a random stream, so a predicted use matches the server's.
- **Ammunition is pooled by name.** Weapons with the same ammo type share a reserve. A pickup returns how many rounds fitted.

## Bridges

| Bridge | What it does |
| --- | --- |
| `GSWeaponPlayerBridge` | Builds a context from a gs-player: origin at the eye, direction along the view, a stable entity number, view model on the weapon mount, an arsenal from a class definition. |
| `GSWeaponLoadoutBridge` | Fills an arsenal from what GameSpice Loadout resolved. |
| `GSWeaponInventoryBridge` | Keeps reserve ammunition matching the bag, which is the truth. |

All are duck-typed; none of those addons is imported.

```gdscript
var ctx := GSWeaponPlayerBridge.context_for(player, tick, index)
var outcome := arsenal.use(ctx)
```

## Attachments

A weapon lists its mount points. A `GSWeaponAttachment` names a mount and the numbers it scales or adds, and a `GSWeaponFitting` records what a player fitted. `arsenal.fit(slot, fitting)` gives that slot a modified copy of the definition, and `GSWeaponNetSync.fitting_specs()` replicates the choice. Both machines must share the attachment catalogue.

## Testing

Import the project once, then run `examples/weapon_selftest.tscn` headless with Godot.

## Used by

### Zee's Games

Zee's Games is a collection of games I made on GameSpice, for demonstration and for fun. They show what the platform can do, and they run on live servers you can join. Anybody can create games on GameSpice, and each addon is its own repository and can be used separately from the games and from the rest of GameSpice.

These games vendor this addon:

- [Fatal Contact](https://zeesgames.com/fatal-contact)
- [Airdrift](https://zeesgames.com/airdrift)
- [Playlot](https://zeesgames.com/playlot)
- [Hungario](https://zeesgames.com/hungario)
- [Buses From Hell](https://zeesgames.com/buses-from-hell)
- [Smash Copter](https://zeesgames.com/smash-copter)
- [Zombie Zone](https://zeesgames.com/zombie-zone)
- [Hide n Seek](https://zeesgames.com/hide-n-seek)
- [Prop Hunt](https://zeesgames.com/prop-hunt)
- [Murder Mystery](https://zeesgames.com/murder-mystery)
- [Deathrun](https://zeesgames.com/deathrun)
- [Wipeout](https://zeesgames.com/wipeout)
- [Dangerous Delivery](https://zeesgames.com/dangerous-delivery)
- [Look At Me](https://zeesgames.com/look-at-me)

The whole collection is at [zeesgames.com](https://zeesgames.com).

## Licence

MIT licence, see [LICENSE](LICENSE). The only closed part of the [**GameSpice**](https://gamespice.net) platform is the web back end; you can use your own instead of GameSpice's.

## Status: work in progress

GameSpice is large and still a big work in progress, in active development. A lot of it works, but it is not ready for general use yet. APIs, addon versions and layouts can change, so expect rough edges and breaking changes. No dates are promised.

It is also a very large codebase: 94 public repositories in this organisation, many addons and many games built on them, and about 26,000 lines of code in this repo. That size is a big part of why things take time to finish and polish.

- Works today: What a player holds and uses: a catalogue of weapon definitions that each name a behaviour script by path.
- Tested: headless suite `weapon_selftest.tscn`.
- In use: games in Zee's Games run it on live servers.
- Not ready: the API is still moving; the latest tag is `v0.1.76` and any tag can still bring breaking changes.
- Problems and plans: [issue tracker](https://github.com/gamespice-platform/weapon/issues).
