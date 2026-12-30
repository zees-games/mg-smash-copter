extends RefCounted
## One holder's instance of gs-sim's [code]GSSimCopter[/code], which runs this game's per-tick loops.
##
## There is no script version of those loops: without the module this says so once and answers null.

## The native class, or null without gs-sim.
var sim: RefCounted = GSNativeHooks.make(&"GSSimCopter", "the game's per-tick loops do not run")


## Whether [param owner] leaves every one of [param hooks] as the game's own [param file] wrote it.
static func is_stock(owner: Object, file: String, hooks: PackedStringArray, system: String) -> bool:
	var at: Script = owner.get_script()
	while at.get_base_script() != null and at.resource_path.get_file() != file:
		at = at.get_base_script()
	return not GSNativeHooks.overridden(owner, at, hooks, system)
