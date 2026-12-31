[![Weapon - GameSpice addon](https://raw.githubusercontent.com/gamespice-platform/weapon/main/docs/banner.png)](https://moddingcommunity.com/a/42-gs-weapon)

What a player holds and uses: a catalogue of weapon definitions that each name a behaviour script by path. Guns, bows, melee, thrown charges, beams, and anything your game writes that none of those describe. Adding a weapon is a script, a definition and a row in a table, never an edit to the addon.

Requires Godot 4.7+.

GameSpice addon, MIT licence, built with Claude Code; run `examples/weapon_selftest.tscn` headless for the tests. Weapons in the games of [Zee's Games](https://zeesgames.com) are defined and fired through it on live servers. Bug reports go to the [issue tracker](https://github.com/gamespice-platform/weapon/issues).

## In game

Weapons run by this addon, in Fatal Contact. The gunsmith screen and HUD are the game's own.

| ![rifle held at the hip](https://raw.githubusercontent.com/zees-games/game-fatal-contact/main/docs/screenshots/hip_view.jpg) | ![aiming through a fitted scope](https://raw.githubusercontent.com/zees-games/game-fatal-contact/main/docs/screenshots/ads_scope.jpg) |
| --- | --- |
| Fatal Contact: rifle held at the hip | Fatal Contact: aiming through a fitted scope |

![attachments on a marksman rifle](https://raw.githubusercontent.com/zees-games/game-fatal-contact/main/docs/screenshots/attachments_menu.jpg)

Fatal Contact: attachments on a marksman rifle.

## Install / Getting started

1. Get [Godot 4.7+](https://godotengine.org/download).
2. Either use [GameSpice Bootstrap](https://github.com/gamespice-platform/bootstrap), which clones every project and links the addons, or copy `addons/gs_weapon/`, gs-core's `addons/gs_core/` and [GameSpice Combat](https://github.com/gamespice-platform/combat)'s `addons/gs_combat/` into your project and enable gs-weapon in *Project > Project Settings > Plugins*.

```bash
git clone https://github.com/gamespice-platform/weapon
cp -r weapon/addons/gs_weapon your-project/addons/   # then enable the plugin (copy core and combat too)
```

It needs [GameSpice Core](https://github.com/gamespice-platform/core) and GameSpice Combat. [GameSpice Loadout](https://github.com/gamespice-platform/loadout) and [GameSpice Inventory](https://github.com/gamespice-platform/inventory) are optional.

## What it does

| Feature | State |
| --- | --- |
| Weapon catalogue where each definition names a behaviour script | Works, covered by `examples/weapon_selftest.tscn` |
| Fire modes: `SEMI`, `AUTO`, `BURST`, `CHARGE`, `HOLD` | Works |
| Arsenal with a per-tick simulation (`GSWeaponArsenal`) | Works |
| Bridges to player, loadout and inventory | Works |
| Attachments | Works, see `docs/attachments.md` |
| Weapon spawners | Documented in `docs/spawners.md`; not covered in this README |
| Native tick for the hitscan weapon | Documented in `docs/native-tick.md`; not covered in this README |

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
var outcome := arsenal.simulate_tick(command, ctx, previous_command)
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

## Documentation

- [`docs/design.md`](docs/design.md): design.
- [`docs/attachments.md`](docs/attachments.md): weapon attachments.
- [`docs/spawners.md`](docs/spawners.md): weapon spawners.
- [`docs/knives.md`](docs/knives.md): `GSWeaponKnives`.
- [`docs/native-tick.md`](docs/native-tick.md): the native hitscan tick.
- [`docs/anim-sidecar.md`](docs/anim-sidecar.md): Nightly's asset viewer plays <asset>.anim.json beside a weapon model.
- [`docs/history.md`](docs/history.md): Bug stories worth keeping because the bug could come back.

## Status

GameSpice is still a big work in progress and in active development. A lot of it works, but it is not ready yet.

GameSpice and the games built on it are now over 1.5 million lines of code as a whole. There is a lot to it, and that is a big part of why things take time. It is developed by one person right now, [gamemann](https://github.com/gamemann).

Expect rough edges and breaking changes. No dates are promised. Report problems on the [issue tracker](https://github.com/gamespice-platform/weapon/issues).

## Licence

MIT licence, see [LICENSE](LICENSE). The only closed part of the [**GameSpice**](https://gamespice.net) platform is the web back end; you can use your own instead of GameSpice's.
