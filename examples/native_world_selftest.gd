extends "selftest/harness.gd"

## Weapon rows in one `GSSimWorld` that outlives the seats opened on it, as a server's does over roster changes.

const CHECKS := 14
const _Seats := preload("res://addons/gs_weapon/runtime/gs_weapon_native_world.gd")

var _world: Object = null
# Kept: the world reads its players from this tick's state.
var _tick: Object = null


func _ready() -> void:
	GSLog.set_level(GSLog.Level.ERROR)
	_run.call_deferred()


func _run() -> void:
	print("gs-weapon native world self-test")
	var wanted := CHECKS
	if _waived(&"GSSimWorld"):
		print("no gs-sim library here: skipped")
		wanted = 0
	elif _check(_open_world(), "gs-sim has a world with two players"):
		_test_reopened()
		_test_strange_rows()
		_test_freed()
	print("")
	print("%d sections entered, %d finished, %d passed, %d failed" % [_sections_entered, _sections_finished, _passed, _failed])
	for line in _failures:
		print("  FAIL  %s" % line)
	var whole := _passed + _failed == wanted
	if not whole:
		print("ERROR: %d checks ran, %d expected. A section aborted part-way." % [_passed + _failed, wanted])
	get_tree().quit(0 if whole and _failed == 0 and _sections_entered == _sections_finished else 1)


func _open_world() -> bool:
	if not ClassDB.class_exists(&"GSSimWorld") or not ClassDB.class_exists(&"GSSimServerTick"):
		return false
	_world = ClassDB.instantiate(&"GSSimWorld")
	_tick = ClassDB.instantiate(&"GSSimServerTick")
	var state: Object = _tick.call(&"state")
	state.call(&"add", 1)
	state.call(&"add", 2)
	return _world.call(&"bind_players", state)


## How many weapon rows the world holds.
func _rows() -> int:
	var none: Array[Dictionary] = []
	return _world.call(&"append_weapons", none)


func _carrying(ids: Array[StringName], catalogue: GSWeaponCatalogue = null) -> GSWeaponArsenal:
	var a := _arsenal(catalogue)
	for id in ids:
		a.give(id)
	return a


func _seated(id: int, arsenal: GSWeaponArsenal) -> _Seats:
	var seats := _Seats.new()
	seats.open(_world)
	seats.seat(id, arsenal)
	seats.refresh()
	return seats


func _test_reopened() -> void:
	_section("new seats on a world that has rows")
	var a := _carrying([&"pistol", &"rifle"])
	var first := _seated(1, a)
	_check(first.has(1) and _rows() == 2, "the first seats number their weapons from 0", "%d rows" % _rows())
	first.clear()
	var shared := _catalogue()
	var b := _carrying([&"knife"], shared)
	var again := _seated(1, b)
	_check(again.has(1), "seats opened later on the same world are taken")
	_check(_rows() == 1, "and their rows replace the old ones", "%d rows" % _rows())
	var held: PackedFloat64Array = _world.call(&"held", 1)
	_check(held.size() == _Seats.HELD and held[2] == 0.0, "the weapon in hand has the new number", str(held))
	b.give(&"pistol")
	again.refresh()
	_check(again.has(1) and _rows() == 2, "a weapon met later goes behind them", "%d rows" % _rows())
	var c := _carrying([&"pistol", &"rifle"], shared)
	again.seat(2, c)
	again.refresh()
	_check(again.has(1) and again.has(2) and _rows() == 3, "a second player shares the rows", "%d rows" % _rows())
	again.clear()
	for arsenal: GSWeaponArsenal in [a, b, c]:
		arsenal.free()
	_done()


func _test_strange_rows() -> void:
	_section("rows these seats did not send")
	var a := _carrying([&"pistol"])
	var seats := _seated(1, a)
	var row: Dictionary = seats.defs.row_of(a.current_def(), a)
	var strange: Array[Dictionary] = [row]
	_world.call(&"append_weapons", strange)
	_check(seats.has(1) and _rows() == 2, "a row came from elsewhere")
	a.give(&"rifle")
	seats.refresh()
	_check(not seats.has(1), "the script takes the turns when the numbers no longer agree")
	_check(_rows() == 2, "a refused arsenal adds no row", "%d rows" % _rows())
	seats.seat(1, a)
	seats.refresh()
	_check(not seats.has(1) and _rows() == 2, "nor does the next attempt", "%d rows" % _rows())
	var fresh := _seated(1, a)
	_check(fresh.has(1) and _rows() == 2, "new seats put it right", "%d rows" % _rows())
	fresh.clear()
	a.free()
	_done()


func _test_freed() -> void:
	_section("an arsenal freed while seated")
	var a := _carrying([&"pistol"])
	var seats := _seated(1, a)
	a.give(&"rifle")
	a.free()
	seats.refresh()
	_check(not seats.has(1), "its seat is given up")
	var held: PackedFloat64Array = _world.call(&"held", 1)
	_check(held.is_empty(), "and the world forgets what it carried", str(held))
	_done()
