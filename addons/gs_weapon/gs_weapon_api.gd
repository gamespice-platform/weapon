extends RefCounted

## GameSpice Weapon's API level. The rule for bumping it is on [GSAddonApi].
##
## LEVEL rises by one for anything a game could call that did not exist before. OLDEST is
## raised to LEVEL when something a game could have called is removed or changes meaning,
## because every pack built before that no longer compiles against this addon.
##
## 2: [member GSWeaponDef.authored_tick_rate] with [method GSWeaponDef.ticks_at],
## [method GSWeaponDef.per_tick_at] and [method GSWeaponDef.scales_at];
## [method GSWeaponArsenal.ticks_for] and [method GSWeaponArsenal.charge_for];
## [method GSWeaponBehaviour.scaled_ticks], [method GSWeaponBehaviour.scaled_per_tick]
## and [method GSWeaponBehaviour.running_tick_rate]. A pack whose definitions set the
## rate fails to compile on a host built before it. OLDEST stays 1: a definition that
## names no rate behaves exactly as before.

## 3: [method GSWeaponCatalogue.follow_content] and [method GSWeaponCatalogue.unfollow_content]
## (weapons delivered by mounted content packs, session-aware), [GSWeaponListing] with
## [method GSWeaponCatalogue.listings], [method GSWeaponCatalogue.listing] and
## [method GSWeaponCatalogue.categories], the [signal GSWeaponCatalogue.weapon_added] and
## [signal GSWeaponCatalogue.listings_changed] signals, and the optional category and icon arguments of
## [method GSWeaponCatalogue.add]. Needs GameSpice Core API 9 ([GSContentIndex]); OLDEST stays 1.

## 4: weapon attachments ([member GSWeaponDef.mounts], [GSWeaponAttachment], [GSWeaponFitting], [GSWeaponAttachments],
## [method GSWeaponArsenal.fit], [method GSWeaponArsenal.fitting_at], [method GSWeaponNetSync.fitting_specs]). OLDEST stays 1.

## 5: [GSWeaponProfiles], weapons as `weapon` profiles (GameSpice Core [GSProfileSet]) with upgrade children.
## Needs GameSpice Core API with GSProfileSet; OLDEST stays 1.

## 6: [GSWeaponProfileGroup] (every pack's weapon set behind the one `weapon` kind, one runtime layer),
## the optional `layer` of [method GSWeaponProfiles.make_set] and [method GSWeaponProfiles.refresh_def].
## OLDEST stays 1.

## 7: [method GSWeaponProfiles.profile_schemas]. OLDEST stays 1.

## 8: the overlay on code-built defs in [GSWeaponProfiles]: `overlay_set`, `tune`, `file_flat`, `apply_flat`,
## `flat_of`, `to_yaml`, `profile_path`, `upgraded`. OLDEST stays 1.

## 9: spawners (`spawner/`, docs/spawners.md): [GSWeaponSpawner], [GSWeaponSpawnView], [GSWeaponSpawnPool],
## [GSWeaponSpawnSite], [GSWeaponSpawnPoint], [GSWeaponSpawnerConfig]. OLDEST stays 1.

## 10: carry weight ([GSWeaponCarry], `GSWeaponDef.weight`, `weight` profile key; arsenal `carry`, `backpack_tier`,
## `cycle_slot`, `weapons_in`, `carried_weight`, `capacity`, `enforce_limit`). Off unless a game sets `carry`. OLDEST stays 1.

## 11: selectable fire modes: [member GSWeaponDef.fire_modes] (and the `fire_modes` profile key), [method
## GSWeaponArsenal.cycle_fire_mode], `set_fire_mode`, `fire_mode`, `fire_modes_available`, [signal GSWeaponArsenal.fire_mode_changed]
## and [constant GSWeaponCommand.BUTTON_FIRE_MODE] (the command is one bit wider). OLDEST stays 1.

## 12: [GSWeaponMuzzle] and the `muzzle_flash` key under `extra:`. OLDEST stays 1.

## 13: ammo types and hit-zone armour for simulated bullets: [GSWeaponAmmoType], [GSWeaponAmmoTypes] (`ammo`
## profile kind), [GSWeaponHitzones], `GSWeaponBulletBridge.ammo_types`/`hitzones`, `arsenal.load_ammo`/`ammo_of`.
## Inert unless `sv_ballistics` is on and a game sets them. OLDEST stays 1.

## 14: [method GSWeaponArsenal.equip], a hand-out that holds a slot at once even while the arsenal is disabled. OLDEST stays 1.

## 15: the accuracy model: [GSWeaponAccuracyClass] presets, the "Accuracy model" and recoil posture fields of
## [GSWeaponBallistics] (-1 takes the class), bloom delay, settle, flinch, `sv_spread_scale`. OLDEST stays 1.

## 16: [method GSWeaponDef.selector_modes], the fire-mode list a pack gives an automatic or burst gun. OLDEST stays 1.

## 17: [method GSWeaponNetSync.fire_mode_specs] takes owner_only, [method GSWeaponNetSync.fire_mode_will_change], push's with_fire_mode. OLDEST stays 1.

## 18: [GSWeaponUseKey], the shared E-key rules over a dropped weapon (tap/hold); a tap on a different weapon now replaces it. OLDEST stays 1.

## 19: [GSWeaponWheel], the shared previous/next weapon wheel over a ring of slots (mouse wheel or pad). OLDEST stays 1.

## 20: [GSWeaponDropKey], the drop key with an opt-in hold (`sv_weapon_drop_key_hold`, `drop_key_hold` per class; 0 = on the press). OLDEST stays 1.

## 21: [method GSWeaponNetSync.correct_fire_mode], the owner's predicted selector yields to the server after a few mismatching snapshots. OLDEST stays 1.

## 22: [member GSWeaponArsenal.crosshair_cone], false lets a carrier nobody watches skip the context on idle ticks with spread rules attached. OLDEST stays 1.

## 23: [member GSWeaponArsenal.idle_posture], a cheap posture-only context so an idle tick with enabled spread rules builds no full one. OLDEST stays 1.

## 24: [member GSWeaponArsenal.idle_still] and [method GSWeaponBehaviour.rest_tick], an idle weapon at rest on a settled carrier skips its tick (identical state; assigning a bridge `posture_for` to `idle_posture` sets it). OLDEST stays 1.

## 25: [method GSWeaponDrops.scan] and the cleanup rules [member GSWeaponDropRules.scan_interval] and [member GSWeaponDropRules.evict] (cvars sv_weapon_drop_scan, sv_weapon_drop_evict); lifetime expiry now runs on the scan, defaults are 120 s and a 10 s scan. OLDEST stays 1.

## 26: `view/gs_weapon_iron_sight.gd` (by path, no `class_name`): the sight line measured from a gun mesh and the iron sight built on it, UV spread included; zee-gs-weapons and fc-weapons preload it instead of each carrying a copy. OLDEST stays 1.
## 27: `thrown/` [GSWeaponKnives] (a thrown-knife layer: aim-key throw, flight, bounce, kill-and-stick, pickup, client mirror and drawing; rules `enabled`/`speed`/`pickup`/`damage`, `bind_cvars`) and [GSWeaponKnifeWire] (its event body, over a writer/reader the game passes). OLDEST stays 1.
## 28: `view/gs_weapon_scope_overlay.gd` and `view/gs_weapon_scope_prefs.gd` (by path, no `class_name`): the scope overlay (circle, reticle, lens and full-screen modes, walk-clear), duck-typed on the view model, and the cl_scope_mode and cl_scope_walk_clear cvars with their statics; fc-weapons and zee-gs-weapons subclass it. OLDEST stays 1.
## 29: `view/gs_weapon_scope_view.gd` (by path, no `class_name`): the scope-view rules (resolve the player's mode against a server pin, lens test, camera FOV scale, walking clear) that fc-weapons and zee-gs-weapons view models call instead of each mirroring them. OLDEST stays 1.
## 30: `view/gs_weapon_reload_shots.gd` (by path, no `class_name`): the fractions, the wait for a rig to reach one and the contact sheet of a first-person reload review (game-zombie-zone `shot.sh --view=reload`). OLDEST stays 1.
## 31: `GSWeaponArsenal.is_cooling_for(command, ctx)`: whether this tick reads nothing of the context's aim (a trigger held inside the cadence), so a rig can skip working the aim out.
## 32: `GSWeaponArsenal.phase_timers`, `phase_us`, `phase_calls`, `PHASES`: opt-in sub-phase timings of simulate_tick and idle_tick for a profiler. OLDEST stays 1.
## 33: ammo profiles `speed` and `reference_speed` (m/s, 0 = off) reach `GSPenetration.speed`/`reference_speed` through `make_penetration`; GameSpice Combat scales wall and body costs by them. OLDEST stays 1.
## 34: `GSWeaponHitscan.steady_skip` (static, on): a hitscan weapon whose idle tick left its spread state at a fixed point skips the spread work on the next tick with the same inputs (posture, motion, rules, cone, tuning, no flinch), identical state; off for A/B. OLDEST stays 1. Gone since the Rust-only hitscan: gs-sim is the only spread tick and shot.
## 35: `GSWeaponHitscan` reads the cone's accuracy terms as the field or the class preset kept with the class (no by-name `accuracy()` lookups), and a slowing carrier's settle the same way: an idle moving carrier's tick is cheaper, identical cone (`_test_accuracy_cone_reads`). OLDEST stays 1.
## 36: [member GSWeaponDropRules.rescue] (cvar sv_weapon_drop_rescue, on): a moving drop whose centre passed down through a floor since the last tick is put back on top of it, and one that fell [constant GSWeaponDrops.RESCUE_DEPTH] below its drop point goes back there once, then is removed. OLDEST stays 1.
## 37: the drop rescue finds floors by back faces too (a trimesh wound the other way was missed, so its tunnels fell 40 m), and a drop [constant GSWeaponDrops.RESCUE_DEPTH] below its drop point goes back on the floor under that point, frozen there the second time; only a drop with no floor under its point is removed. OLDEST stays 1.
## 38: attachments as items with a server-side request: `GSWeaponAttachment` fits_slots/excludes_tags/blocks/item_id/model and `params.` fields, `GSWeaponAttachments` KIND/schema/load_set/for_item/toggle/stat_delta, `GSWeaponAttachRequest`, `GSWeaponAttachMenu`, `GSWeaponAttachmentModels`, loadout attachment rows; a fitted slot's behaviour now fires the fitted def. OLDEST stays 1.
## 39: [member GSWeaponDrops.rng] and [method GSWeaponDrops.seed_rng]: drops roll, spin, tumble and evict on their own stream, randomised per layer (live play as before) or seeded from a match or sim seed so a bot sim repeats; nothing in drops reads the global stream. OLDEST stays 1.
## 40: [member GSWeaponDropRules.settle_max_sec] (cvar sv_weapon_drop_settle_max, default 4.0, 0 never forces a rest) and [member GSWeaponDropRules.refall_max] (sv_weapon_drop_refall_max, default 4, 0 unlimited) replace the hardcoded [constant GSWeaponDrops.SETTLE_MAX_SEC] and [constant GSWeaponDrops.REFALL_MAX], which stay as the defaults. A value out of range is refused (cvar) or reported as an error by [method GSWeaponDropRules.problems] (direct), never clamped. Additive. OLDEST stays 1.
## 41: [GSWeaponKnives] charged throws (rules `charge`, `charge_sec`, `charge_min`; [method GSWeaponKnives.charge_of], [method GSWeaponKnives.power_fraction], [method GSWeaponKnives.fill_fraction]) and the Boomerang ([constant GSWeaponKnives.PARAM_BOOMERANG] on a fitted def; rules `boomerang_loop` (replaced at 43), `boomerang_to_thrower`, `boomerang_left`; [method GSWeaponKnives.glides], [method GSWeaponKnives.turn_of], [method GSWeaponKnives.is_boomerang]); `mirror` and [method GSWeaponKnifeWire.write_knife] take optional glide and turn, `read_knife` returns them. A returned or picked-up knife keeps its fitting. Additive, `charge` defaults off. OLDEST stays 1.
## 42: [member GSWeaponHitscan.native_tick] (default on): a context tick runs GameSpice Sim's GSSimWeaponSpread (found through ClassDB, never named) when it is loaded, bit-exact with the GDScript tick it replaces, which stays the fallback (GameSpice Sim absent, a refused row, or `native_tick = false` for A/B). The native path keeps no steady fixed point. [member GSWeaponBallistics.accuracy_revision] and [member GSWeaponSpreadRules.revision] count field writes so the native rows refresh only on a change. Additive. OLDEST stays 1. Gone since the Rust-only hitscan: gs-sim is the only spread tick and shot.
## 43: the Boomerang flies out, circles and returns: rules `boomerang_distance` (metres straight out, 0 flies straight on), `boomerang_radius` (turn radius, 0 turns on the spot), `boomerang_speed` (0 uses the throw speed) replace `boomerang_loop`; the path is a function of the metres flown, closes on the throw point exactly and ignores the thrower's own velocity; the wire carries the turn only on the circling leg. Additive.
## 44: [method GSWeaponArsenal.idle_tick_row] and [method GSWeaponBehaviour.idle_row]: an idle tick handed its posture as a packed row and its stillness as a bool, which [GSWeaponHitscan] runs as one native call (rest tick or posture tick, bit-exact with [method GSWeaponArsenal.idle_tick], which stays the fallback). Additive. OLDEST stays 1.
## 45: rule `boomerang_catch` (cvar suffix `_boomerang_catch`, default 1.5 m, 0 never): a Boomerang on its return leg is caught in the air when it passes within that reach of its thrower's hand (alive, no knife), back in the hand with its fitting instead of falling at the throw point. Additive. OLDEST stays 1.
## 46: [method GSWeaponArsenal.empty_hand] (lowers the weapon in hand at once, slot 0) and knives rule `boomerang_empty_hand` (cvar suffix `_boomerang_empty_hand`, default on): a Boomerang thrower waits for the catch bare-handed instead of drawing the next weapon; the catch puts the knife back in hand, a knife that falls, sticks or is taken brings the first carried weapon up. Additive. OLDEST stays 1.
## 47: [method GSWeaponBehaviour.idle_row_framed] and [method GSWeaponBehaviour.tick_needs_context_posed]: [method GSWeaponArsenal.idle_tick_row] hands the behaviour its rules, crosshair and rate, and [method GSWeaponArsenal.is_idle_for] says a posture is provided, so a hitscan whose cached native rows provably still hold skips re-reading and re-checking them. [member GSWeaponBehaviour.idle_gate] (1 default; 0 the plain calls for A/B; 2 verify, counting [member GSWeaponBehaviour.idle_gate_misses]). Bit-exact. Additive. OLDEST stays 1. The verify mode (2) and its counter are gone.
## 48: [method GSWeaponSound.warm] and [method GSWeaponSound.warm_sounds]: load every variant of the given sound classes' fire, reload, dry, equip and far sounds and returns the streams.
## 49: `view/gs_weapon_scope_view.gd` zoom levels (by path): `level_scales` (field-of-view degrees to camera multipliers against the 90 degree hip), `next_level` (cycle, wrapping), `scale_at`; a view model keeps a scope's two-level zoom (Counter-Strike AWP 40 then 10, scout 40 then 15) on top of them. Additive. OLDEST stays 1.
## 50: `view/gs_weapon_inspect.gd` (by path, no class_name): the first-person look-over's progress, cancel fade and default keys, shared by view-model poses. Additive. OLDEST stays 1.
## 51: `GSWeaponArsenal.revision()`: a counter that moves when the held weapons, a magazine or the reserve may have changed (`GSWeaponSlot.revision_box` / `GSWeaponAmmo.revision_box` share it), so a bot loadout or HUD rebuilds only on a change. Additive. OLDEST stays 1.
## 52: [method GSWeaponBehaviour.tick_framed]: the arsenal's context tick handed its rules, crosshair and rate while [member GSWeaponBehaviour.idle_gate] is on, so a stock hitscan whose native rows provably hold ticks in gs-sim with no re-checks; a hitscan [method GSWeaponBehaviour.use] takes its cones from gs-sim's spread under [member GSWeaponHitscan.native_tick]. Same bits. Additive. OLDEST stays 1.
## 53: [method GSWeaponAttachments.apply] memoes the fitted copy per (definition, [member GSWeaponDef.revision], fitting), so holders of the same fitting share one read-only copy (a 32-bot round start deep-copied every gun); [method GSWeaponDef.touch] after an in-place edit (the profile overlay does it), [method GSWeaponAttachments.forget_fitted], [method GSWeaponAttachments.fit_fresh] for an always-new copy. Same numbers. Additive. OLDEST stays 1.
## 54: [member GSWeaponHitscan.native_shot] (default on): under [member GSWeaponHitscan.native_tick], a hitscan use takes its recoil kick ([method GSWeaponRecoilRules.apply] and [method GSWeaponRecoilRules.offset_direction]) and its pellets ([method GSShot.scatter]) from gs-sim's `recoil` and `scatter` (`behaviour/gs_weapon_hitscan_native_shot.gd`, by path); a gs-sim build without them runs the script. Same bits. Additive. OLDEST stays 1. Gone since the Rust-only hitscan: gs-sim is the only spread tick and shot.
## 55: `core/gs_weapon_slot_history.gd` (`GSWeaponSlotHistory`): the slots a player has had out, newest last, and `back(current, usable)` for a previous-slot key (knife, pistol, back is the knife, back again the pistol). Pure list, no node; skips slots `usable` refuses. Additive. OLDEST stays 1.
## 56: [member GSWeaponArsenal.reuse_behaviours]: [method GSWeaponArsenal.clear] keeps renewed behaviours ([method GSWeaponBehaviour.renew], [method GSWeaponBehaviour._renew]) and [method GSWeaponArsenal.give] binds one of the same weapon instead of building a new one, so a respawn's re-give costs a fraction; the state equals a fresh give's, key for key. Off by default. Additive. OLDEST stays 1.
## 57: `view/gs_weapon_anim_sidecar.gd` and `tools/gs_weapon_anim_export.gd` (by path, no `class_name`): the one writer of Nightly's animation sidecar (`t7`, `rounded`, the frame recorder `put`/`frame_done`/`finish`, `clip`, `sidecar`, the lens blocks) and the command-line shell of a pack's bake; docs/anim-sidecar.md pins the format. Additive. OLDEST stays 1.
## 58: [code]GSWeaponArsenal.idle_batch_add[/code] (gone since: gs-sim's `GSSimRigIdle.run` steps whole rigs), [method GSWeaponBehaviour.idle_native] and [method GSWeaponBehaviour.idle_native_took]: a server joins its idle weapons' native idle calls into one gs-sim `GSSimWeaponIdleBatch.run` per tick instead of one [method GSWeaponArsenal.idle_tick_row] chain per player; declined entries run [method GSWeaponArsenal.idle_tick]. Stock hitscan with the idle gate holding only. Same bits. Additive. OLDEST stays 1.
## 59: [method GSWeaponArsenal.cooling_row_for], [method GSWeaponArsenal.cooling_tick_row], the batch forms `cooling_batch_add` and `cooling_batch_declined` (both gone since, `GSSimRigIdle.run`): a trigger held inside its cadence (no other arsenal button, no switch, charge or burst, a behaviour that reads only the posture) ticks with the [member GSWeaponArsenal.idle_posture] row like an idle weapon, alone or joined to the idle batch, instead of a full context tick. Same bits (proven in `_check_native_cooling_streams`). Additive. OLDEST stays 1.
## 60: [method GSWeaponDrops.revision]: a counter that grows on every drop added, removed, moved (each tick and physics frame while any drop moves) or with its ammunition changed, so a reader such as gs-bot's drop table rebuilds only when it changes. Additive. OLDEST stays 1.
## 61: [member GSWeaponDropRules.model_length] (`sv_weapon_drop_length`, default 1.2 m, 0 never scales) holds a dropped model and its box to that longest side, and [member GSWeaponPickupView.text_scale] sizes the pickup panel's text. Additive. OLDEST stays 1.
## 62: `IronSight.measure_job(weapon, space, forward)` returns a sight line job (view/gs_weapon_sight_line_job.gd) whose `step(budget_usec)` measures the line a slice at a time, the same answer as `measure`; `IronSight.faces_of` reads each surface in one transform plus [method SurfaceTool.deindex] (same floats, same order, fewer calls). Additive. OLDEST stays 1.
## 63: [method GSWeaponDrops.any_in_reach] (a reach prefilter, answered by GameSpice Sim's [code]GSSimWeaponReach[/code] when loaded), [member GSWeaponDropRules.native_reach] (cvar [code]sv_weapon_drop_native[/code], default 1) and [method GSWeaponDropRules.pickup_radius_for], [method GSWeaponDropRules.use_radius_for] and [method GSWeaponDropRules.key_hold_for]; [method GSWeaponDrops.take_for] and [method GSWeaponDrops.prompt_for] stop before the full scan when nothing is in reach. Same answers. Additive. OLDEST stays 1.
## 64: [method GSWeaponDropRules.model_length_m]; [member GSWeaponDropRules.model_length] now defaults to -1, the pickup radius (1.4 m), instead of a guessed 1.2 m, and the cvar takes -1. Additive. OLDEST stays 1.
## 65: [method GSWeaponDrops.remove] (a public, told removal by id) and [method GSWeaponDrops.pin] / [method GSWeaponDrops.is_pinned]: a pinned drop (a map's authored weapon) is never the cap's eviction pick. Additive. OLDEST stays 1.
## 66: [member GSWeaponMuzzle.light_color] and [member GSWeaponMuzzle.light_range]: the flash light's colour and reach, passed to gs-fx's flash config. Additive. OLDEST stays 1.
## 67: [member GSWeaponMuzzle.flash_color], [member GSWeaponMuzzle.flash_edge_color], [member GSWeaponMuzzle.emission_scale], [member GSWeaponMuzzle.world_scale] and [member GSWeaponMuzzle.first_person_scale]: a weapon flash's colours, glow and size, passed to gs-fx's flash config (API 17; an older gs-fx ignores them). Defaults are a smaller, orange flash. Additive. OLDEST stays 1.
## 68: [method GSWeaponDrops.contents_revision] (grows only when a drop comes, goes or has its state changed, never on a move) and [method GSWeaponDrops.positions_of] (the drops' positions as one packed array, in a given id order), so a reader keeps its packed rows while only positions move (gs-bot's drop table). Additive. OLDEST stays 1.
## 69: [method GSWeaponMuzzle.set_aimed] with [member GSWeaponMuzzle.aim_scale] and [member GSWeaponMuzzle.aim_lift]: a first-person flash drawn larger and lifted above the optic's body while aiming down sights, so it still reads. Additive. OLDEST stays 1.
## 70: [GSWeaponTracers] draws a travelling streak: [member GSWeaponTracers.speed] (m/s, default 400; 0 keeps the old whole line for [member GSWeaponTracers.life]), [member GSWeaponTracers.streak_length], [member GSWeaponTracers.min_seconds], [method GSWeaponTracers.lifetime] and [method GSWeaponTracers.span_at]; [member GSWeaponTracers.max_segments] 0 keeps every segment. A tracer no longer hangs muzzle-to-target for its life. OLDEST stays 1.
## 71: `grenade/` (`GSGrenade` flight, `GSGrenadeRules` (`sv_grenade_*`), `GSGrenadeBlast` events, `GSBlindLedger`, `GSUtilityZones` flash/smoke/fire glue): the thrown utility grenades a game flies in its own world through callables; Zombie Zone and fc-weapons had one copy each. Additive. OLDEST stays 1.
## 72: GSWeaponDef's private `_gate_revision` (moves on every write to `id`, `tuning`, `use_interval_ticks`, `authored_tick_rate`, which now have setters) and [member GSWeaponOutcome.written] (set by every assignment to a plain field; an array counts once it holds something): the hitscan's idle gate is decided once per native row send instead of ~14 field compares per idle row, and `idle_batch_add`'s shared empty outcome is checked with one flag (idle_bench batch join 2.17 -> 1.41 us). Same numbers. Additive. OLDEST stays 1.
## 73: [method GSWeaponMuzzle.warm_items]: the weapon flashes' meshes and materials for a loading-cover warm-up (needs gs-fx API 20; empty before). Additive. OLDEST stays 1.
## 74: [method GSWeaponPlayerBridge.posture_unless_still] (posture or null when still, one motion read) and [method GSWeaponBehaviour.rest_ready]/[method GSWeaponBehaviour.rest_take] with REST_*: an arsenal with a bridge-bound idle_posture builds the carrier's motion once per idle tick at rest instead of twice. Same bits. Additive. OLDEST stays 1.
## 75: [GSWeaponRig] (a rig's typed face: [member GSWeaponRig.arsenal], [method GSWeaponRig.is_ready], [method GSWeaponRig.current_def], [method GSWeaponRig.would_idle], [method GSWeaponRig.simulate_tick]) so a host calls a pack's rig directly instead of by name every tick, and [method GSWeaponCommand.copy_from] (a held previous command copied in place, no per-tick allocation). Additive. OLDEST stays 1.
## 76: [method GSWeaponArsenal.cooling_row_for] also answers true for a one-per-press (SEMI) trigger held past its cadence with no live fire buffer: [method GSWeaponArsenal.simulate_tick] refuses it as it does inside the cadence, so it takes the cooling row too (bots holding a pistol). Same bits, proven in `_check_native_cooling_streams`. Nothing new to call; a host on 59 gets it. OLDEST stays 1.
## 77: [method GSWeaponArsenal.cooling_row_for] also answers true for an AUTO or HOLD trigger held past its cadence that only clicks dry (cannot pay, no reload finishing this tick, nothing to start or switch): the cooling tick emits [signal GSWeaponArsenal.dry_used] and returns the same "Nothing to spend." refusal (bots holding an empty rifle through its reload). Same bits, proven in `_check_native_cooling_streams`. Nothing new to call; a host on 59 gets it. OLDEST stays 1.
## 78: [member GSWeaponPickupView.screen_limit_y] (0.78): the drop prompt slides up the screen, at its own depth, when its weapon projects into the bottom HUD strip, so it never draws over the vitals. 1 turns it off. OLDEST stays 1.
## 79: [method GSWeaponArsenal.lane_for] answers [method GSWeaponArsenal.is_idle_for] and [method GSWeaponArsenal.cooling_row_for] in one call, from [member GSWeaponArsenal.lane_row] (kept on every state write) through GameSpice Sim's GSSimWeaponLanes when loaded; [member GSWeaponArsenal.native_lanes] 0 is the script, 2 checks both. A fire mode change moves [method GSWeaponArsenal.revision]. OLDEST stays 1.
## 80: [signal GSWeaponArsenal.held_changed]: what [method GSWeaponArsenal.current_def] answers may have changed, so a host keeps the weapon in hand in a native row by writing it on the change instead of asking every tick. Additive. OLDEST stays 1.
## 81: [method GSWeaponArsenal.lane_push] writes [member GSWeaponArsenal.lane_row] into a player's row of gs-sim's [code]GSSimPlayerState[/code] when it changed, and [method GSWeaponArsenal.lane_rules] hands that table the rules, so one native call answers every player's lane. Additive. OLDEST stays 1.
## 82: [method GSWeaponArsenal.idle_lend], [method GSWeaponArsenal.idle_lent] and [method GSWeaponArsenal.idle_recall]: gs-sim's [code]GSSimPlayerState[/code] (API 3) owns an idle hitscan's spread state while it is lent, and any script read of [member GSWeaponBehaviour.state] takes it back. Additive. OLDEST stays 1.
## 83: [method GSWeaponArsenal.cooling_lend], [method GSWeaponArsenal.cooling_lent] and [method GSWeaponArsenal.cooling_lent_tick]: a cooling weapon lends its spread state as an idle one does. Additive. OLDEST stays 1.
## 84: [member GSWeaponArsenal.clock_waits]: [method GSWeaponArsenal.lane_for] and [method GSWeaponArsenal.is_idle_for] (with its new tick) answer idle for a reload or switch not yet due, through [constant GSWeaponArsenal.LANE_WAIT_UNTIL] in [member GSWeaponArsenal.lane_row]. Additive. OLDEST stays 1.
## 85: [member GSWeaponHitscan.native_fire] (default on): a use's cones, recoil, pellets and bloom come from one gs-sim call ([code]GSSimWeaponSpread.fire[/code]) in place of four; an older library or false keeps the four. Additive. OLDEST stays 1.
## 86: [method GSWeaponArsenal.cooling_clock] and [method GSWeaponArsenal.cooling_lent_declined]: gs-sim's [code]GSSimPlayerState[/code] (API 5) also counts a cooling loan's held ticks ([member GSWeaponArsenal.clock_loans]), so a host skips [method GSWeaponArsenal.cooling_lent_tick] until something is due. Additive. OLDEST stays 1.
## 87: [method GSWeaponArsenal.set_wide_lanes] (default off): [method GSWeaponArsenal.lane_for] also answers idle for the tick a trigger comes up and for a trigger held through a pending switch, and cooling for a held BURST trigger between its shots. Additive. OLDEST stays 1.
## 88: [method GSWeaponArsenal.lane_push] tells a table with a [code]lane_stale[/code] (gs-sim's [code]GSSimPlayerState[/code], API 9) when the row it wrote is out of date, so a host pushes only the rows that table names and asks no arsenal each tick. Additive. OLDEST stays 1.
## 89: a finished reload is worked out in gs-sim. The switch [code]native_reload[/code] is gone. OLDEST stays 1.
## 90: [member GSWeaponDropRules.native_tick] (default on, [code]sv_weapon_drop_native_tick[/code]): gs-sim's [code]GSSimDropClock[/code] ages, settles and floor-checks the lying weapons. Same rests, rescues and signals. Additive. OLDEST stays 1.
## 91: what a use leaves in the weapon and the clocks after a switch are worked out in gs-sim. The switch [code]native_shots[/code] is gone. OLDEST stays 1.
## 92: `runtime/gs_weapon_native_world.gd` seats arsenals in gs-sim's `GSSimWorld` (API 6), which takes their whole weapon turn, and writes the results and signals back; `runtime/gs_weapon_native_defs.gd` turns defs into its rows, with an `extend` callable for a host's own columns. Additive. OLDEST stays 1.
## 93: a charged weapon's [code]charge_max_hold_sec[/code] param: held that long, it fires by itself ([method GSWeaponArsenal.max_hold_ticks]); 0, the default, is no limit. The native world leaves such an arsenal to the script. Additive. OLDEST stays 1.
## 94: a use-key swap puts the old weapon out below the eye with the taker's velocity ([member GSWeaponDrops.velocity_of]) plus a toss along the aim ([member GSWeaponDropRules.swap_toss], [member GSWeaponDropRules.swap_drop_below]). Additive. OLDEST stays 1.
## 95: [method GSWeaponBullets.use_world] with a [GSWeaponBulletWorld]: gs-sim's [code]GSSimBulletFlight[/code] flies the simulated bullets that meet nothing, world rays included, in one call a tick; the bridge uses it ([member GSWeaponBullets.native_flight], default on). Same positions, hits and signals. Additive. OLDEST stays 1.
## 96: a trace with a [code]ray_observer[/code] keeps the native bullet flight when it has [code]watched_bounds()[/code] ([GSWeaponBulletWorld]); [method GSWeaponDrops.bounds] is that answer for lying weapons. Additive. OLDEST stays 1.
## 97: [member GSWeaponPickupView.screen_floor_y] (0.62): the drop prompt stays under the aim point, and its text keeps one size on screen at any field of view (it grew with an aim-down zoom). 1 and 0 for the limit and floor turn both off. Additive. OLDEST stays 1.
## 98: with gs-sim API 51 the native drop rows also find the weapons in reach ([method GSWeaponDrops.take_for], [method GSWeaponDrops.use], [method GSWeaponDrops.prompt_for]) and the boxes [method GSWeaponDrops.bounds] gives the bullets. Same picks. Additive. OLDEST stays 1.
## 99: [member GSWeaponBullets.wind] pushes simulated bullets through their drag, scaled by the ballistics rules' [code]wind[/code] (calm by default); [method GSWeaponTrajectory.drop_at] takes the air. [member GSWeaponBallistics.tracer_width] and [member GSWeaponBallistics.tracer_length] size a gun's tracer (0 = the tracers'). With [member GSWeaponBullets.rewound_bounds_fn] and gs-sim API 131 lagged bullets clear of every rewound body fly natively too; same hits. Additive. OLDEST stays 1.
## 100: with gs-sim API 133 [code]GSSimWorld.write_back[/code] writes a turn's results into the arsenals of `runtime/gs_weapon_native_world.gd` in one call (`native_back`, default on). Same values, setters and signals. Additive. OLDEST stays 1.
## 101: (also `GSWeaponBallistics.recoil_braced`) `net_fitted` is 32 bits (was 16): a gun may declare more mounts.
## 102: [GSWeaponDrops] and [GSWeaponTracers] run in GameSpice Sim only (API 51 and up). Their script twins are gone, and with them
## [code]GSWeaponDropRules.native_reach[/code] and [code]native_tick[/code] (63, 90; `sv_weapon_drop_native`, `sv_weapon_drop_native_tick`)
## and [code]GSWeaponTracers.native_tracers[/code]. Without the library an error says so; drops then fall but never settle, expire or get
## picked up, and no tracer is drawn. No pack or game named what went, so OLDEST stays 1.
## 103: [GSWeaponKnives] flies, bounces, hands over and draws its knives in gs-sim's [code]GSSimKnives[/code] only (gs-sim API 199);
## the script twin is gone, with GSWeaponKnifePose's `basis_along` and `nearest_part`. Without the library an error says so and
## [method GSWeaponKnives.throw] returns 0. No pack or game named what went, so OLDEST stays 1.
## 104: [GSWeaponBullets] keeps and flies its bullets in gs-sim's [code]GSSimBullets[/code] only (gs-sim API 205); the script flight and
## its [code]native_flight[/code] switch are gone. Without the library a warning says so and simulated weapons stay hitscan. Only a
## tool set what went, by name, so OLDEST stays 1.
## 105: gs-sim's `GSSimWorld` writes every turn back and emits the arsenals' signals itself (gs-sim API 205); the script write-back of
## `runtime/gs_weapon_native_world.gd` and its `native_back` switch are gone. An older gs-sim leaves the turns to the arsenal's
## script. [method GSWeaponDrops.positions_of] is native too, so the drops need API 205. No pack or game named what went, so OLDEST stays 1.
## 106: an attachment may name another [member GSWeaponDef.behaviour_path]: [method GSWeaponArsenal.fit] and the native world build the
## weapon that behaviour, and [method GSWeaponCatalogue.instantiate] takes the fitted definition. Additive. OLDEST stays 1.
## 107: [method GSWeaponDrops.tick], [method GSWeaponSpawner.tick] and the scope overlay's `follow` run in gs-sim only (gs-sim API 330); the
## script copies are gone. A slot whose group is full asks again every half second. OLDEST stays 1.
## 108: Gone with the move into GameSpice Sim (needs 1129): gs_weapon_hitscan_native_rows, gs_weapon_hitscan_renew and
## gs_weapon_knife_pose; GSWeaponBehaviour.renew, GSWeaponMuzzle.flash_name, GSWeaponAmmo.has and clear,
## GSWeaponAmmoTypes.ids, GSWeaponSlotHistory.last, GSWeaponDropKey.client_progress and hold_time_for,
## GSBlindLedger.strength and is_blind, GSWeaponWheel.step_for, target, handle_event and its signal chosen,
## GSWeaponSpawnPool.pick; charging_since, slot_capacity and over_by of the arsenal's state, with_ring of the iron
## sight, is_lens, level_scales, next_level and scale_at of the scope view. OLDEST rises to 108.
## 109: `view/gs_weapon_inspect.gd` keeps only its default `KEYS`; the look-over's progress and cancel fade (`start`, `cancel`, `reset`,
## `advance`, `playing`, `fraction`, `shown`) run in gs-sim. OLDEST rises to 109.
const LEVEL := 109
const OLDEST := 109
