<p align="right"><a href="../README.md">← Back to README</a></p>

`GSWeaponKnives` (API 27, `thrown/gs_weapon_knives.gd`) is the thrown-knife layer FC and Zombie Zone share. The code comments link here.

## The layer

Aiming with the knife in hand throws it. The server flies each knife on the tick, hurts the first body it reaches (rule `damage`), sticks it in a body it kills, bounces it off the world, and returns it to whoever walks over it. Clients mirror the events through `GSWeaponKnifeWire`.

A game owns one as a child node: fill its fields, call `input` before players simulate and `tick` after, and forward its `changed` signal.

gs-sim's `GSSimKnives` (gs-sim API 199) flies, bounces, hands over and draws them, one call a tick and one a frame. There is no script copy: without the library an error says so and `throw` returns 0, which is what a plain web export does. The hit rule (`_kill`), the hand-over (`_give_back`, `_finish`) and the `changed` signal stay in the script and are called when they happen.

## Charge and boomerang

Rule `charge` makes the throw a hold-and-release whose power fills over `charge_sec`. A knife whose fitted definition has `PARAM_BOOMERANG` glides a closed loop back to where it left the hand (or homes on the thrower) and sticks in any enemy it hits.

## The boomerang path

A boomerang reaches `boomerang_distance` metres from the throw point along the throw (its farthest point): it goes straight out, circles through a turn of radius `boomerang_radius`, and flies the tangent straight back to `Knife.origin`, where it was thrown from. A radius over the distance flies one full circle of that radius. The turn leaves the circle on the line through the origin, so the way back is as long as the way out.

The position is a function of the metres flown, so two servers agree bit for bit and the path ends on the origin exactly. The thrower's own velocity is not added: it would move the origin the path closes on.
