extends RefCounted
## One holder's instance of gs-sim's [code]GSSimCopter[/code], which runs this game's per-tick loops.
##
## There is no script version of those loops: without the module this says so once and answers null.

const MODULE := &"copter"

var _sim: RefCounted = null
var _asked := false


## The native class, made on the first question.
func sim() -> RefCounted:
	if not _asked:
		_asked = true
		if GSSim.has(MODULE):
			_sim = ClassDB.instantiate(GSSim.MODULES[MODULE])  # perf-lint: allow dynamic_call made once
		if _sim == null:
			push_error("smash-copter: the game's loops need gs-sim's copter module")
	return _sim


## Whether [param owner] leaves every one of [param hooks] as the game's own [param file] wrote it.
static func is_stock(owner: Object, file: String, hooks: PackedStringArray, system: String) -> bool:
	var at: Script = owner.get_script()
	while at.get_base_script() != null and at.resource_path.get_file() != file:
		at = at.get_base_script()
	return not GSNativeHooks.overridden(owner, at, hooks, system)
