Details of `GSWeaponHitscan`'s native tick (API 42 and later): the rows it trades with GameSpice Sim's `GSSimWeaponSpread` and when it may skip work. The code comments link here; the API levels are in the addon's [CLAUDE.md](../CLAUDE.md).

## The tuning row

`behaviour/gs_weapon_hitscan_native_rows.gd` writes the row `GSSimWeaponSpread.set_tuning` reads: the ballistics numbers the tick reads, its per-tick and tick-count terms at the running tick rate, and each accuracy term already resolved (the field when it is 0 or more, else the accuracy class preset). The row is 16 long and is one of the two rows the behaviour keeps, so a re-send allocates nothing.

## When the rows are re-sent

`_native_ready` brings both rows up to date before a native tick runs. The tuning row is re-sent when the ballistics (the object or any of its fields), the definition's tick fields, the accuracy class or the running rate changed. The frame row is re-sent when the spread rules (the object or a field), the crosshair setting or the rate changed. The native tick runs only when GameSpice Sim is loaded and both rows were accepted.

## An equal row is kept

A caller that scales the ballistics for a tick and puts it back (aim down sights does, every aimed tick) writes the same numbers again and again. When only a field write happened, the twin already holds a row that compares equal, so it keeps it and the native call and its row parse are skipped. Equal under `==` means at most the sign of a zero term differs, which no sum of spread terms can show.

## Simulated bullets

`GSWeaponBullets` is a front for GameSpice Sim's `GSSimBullets` (gs-sim API 205), which keeps every bullet's row and runs the whole tick in one `step` call: it asks `GSWeaponBulletWorld.aim` for the physics world and each hitbox set's bounds, then flies the bullets last first with their own world rays. A bullet the world cannot answer for is flown by casts instead, `cast_fn` for each sub-step: one with a body's bounds or a wall on its line, with a lag rewind and no bounds (below), or with its range or speed spent. After a hit or a rewind the world is read again. There is no script flight. Without the library `GSWeaponBallisticsRules.simulates` answers false after one warning, so every weapon stays hitscan.

A bullet with lag compensation is cast, because the rewound poses come from a callable that moves nodes for each bullet, unless the game sets `rewound_bounds_fn(oldest_tick) -> [centres, radii]`: spheres around everywhere the rewind may put a body, in any stance, from `oldest_tick` to now (`GSSimUnlagRing.swept` answers it from the ring). Asked once a tick; a lagged bullet clear of all of them then flies without a rewind, so `rewinding` is not emitted for it, and one that comes near is rewound and cast. Spheres that are too small lose hits; too large only costs time.

Every bullet is cast when `cast_fn` is not the one given to `use_world`, when the bridge's `_cast` is overridden, when the trace has a `ray_observer` and no `watched_bounds()`, or when its class overrides `ray` or `_world_ray`. A class whose `_world_ray` only narrows the layers can add `batch_mask() -> int`, every layer it ever tests, and keep the clear flight. A subclass of `GSWeaponBullets` that overrides `_fly_tick` or `_remove` has it called for every bullet, every tick; `super` flies or removes the row.

A trace with a `ray_observer` keeps the clear flight by adding `watched_bounds() -> Array`, `[centres, radii]` of everything the observer acts on, or an empty array when it does not know the observer. A bullet near one of those spheres is cast, so the observer hears its rays; it does not hear the rays of bullets elsewhere. `GSWeaponDrops.bounds()` is the answer for an observer that pushes lying weapons.

## The rest tick

`GSWeaponHitscan.rest_tick` skips the tick when there is nothing to recover (no bloom shedding, no motion settling, no spread factor moving) and the carrier is settled: a `tick` with the settled posture would change only the ticks since the last use, which `rest_tick` counts itself. A cone kept for a crosshair skips too when the steady skip holds its fixed point for the settled posture, since that tick would only show the kept cone. Anything else takes the normal tick.

## A turn's results

After `GSSimWorld.turns`, `write_back` puts magazines, pools and clocks into every arsenal in one call, through the arsenals' own setters and with the host's `rig_in`. When a turn moved, added or dropped a weapon it first asks `gs_weapon_native_world.gd` to lay the weapons out (`_rebuild`). `GSSimWorld.raise_events` then emits the arsenals' signals in the order things happened. Both need gs-sim API 205; with an older one `open` returns false and the arsenals' own script takes the turns.
