extends RefCounted

## One owner's door to gs-sim's `GSSimCopter`, the native twins of this game's own loops. The script beside each call
## stays the spec, and runs without the extension, with [member enabled] off, or where a game overrides what the twin
## stands in for.

const MODULE := &"copter"

## Off runs the script everywhere this owner asks. For a suite comparing the two.
var enabled := true
## Times a loop was given the native side.
var handed: int = 0

## The file name of the owner's stock script: what overrides are measured against.
var _stock: String = ""
var _sim: RefCounted = null
## Loop name to whether it may run native. Asked once each.
var _allowed: Dictionary[StringName, bool] = {}


func _init(stock: String) -> void:
	_stock = stock


## The native side for [param loop], or null for the script. [param hooks] is every method of [param owner] the native
## loop runs in place of.
func of(owner: Object, loop: StringName, hooks: PackedStringArray) -> RefCounted:
	if not enabled:
		return null
	if not _allowed.has(loop):
		_allowed[loop] = GSSim.has(MODULE) and is_stock(owner, _stock, hooks, "sc.%s" % loop)  # perf-lint: allow string_build asked once
	if not _allowed[loop]:
		return null
	if _sim == null:
		_sim = ClassDB.instantiate(GSSim.MODULES.get(MODULE, &""))  # perf-lint: allow dynamic_call made once; MODULES.get keeps an older gs-sim parsing
	if _sim != null:
		handed += 1
	return _sim


## Whether nothing in [param hooks] is overridden above the stock script [param file].
static func is_stock(owner: Object, file: String, hooks: PackedStringArray, system: String) -> bool:
	var at: Script = owner.get_script()
	while at.get_base_script() != null and at.resource_path.get_file() != file:
		at = at.get_base_script()
	return not GSNativeHooks.overridden(owner, at, hooks, system)
