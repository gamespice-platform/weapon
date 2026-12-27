extends RefCounted

## By path: makes GameSpice Sim's classes for the parts of this addon that only run natively, and says so once when the
## library is missing or too old. Classes are asked for by name, so scripts still parse without the library.

## The classes already reported missing.
static var _told := {}


## A new [param native_class] that has [param method], or null after one error naming the [param api] it needs.
static func make(native_class: StringName, method: StringName, api: int) -> RefCounted:
	if ClassDB.class_exists(native_class) and ClassDB.class_has_method(native_class, method):
		return ClassDB.instantiate(native_class) as RefCounted
	if not _told.has(native_class):
		_told[native_class] = true
		push_error("GameSpice Weapon needs the GameSpice Sim library, API %d or newer: %s.%s is missing, so this part does nothing." % [api, native_class, method])
	return null
