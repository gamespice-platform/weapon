extends RefCounted
## One count over every weapon number, moved by any edit to a definition, a ballistics or the spread rules. A holder of
## a copy that must stay good for many ticks (a spread state lent to gs-sim, see [method GSWeaponArsenal.idle_lend])
## compares this one int instead of every revision of every weapon.

static var value: int = 0
