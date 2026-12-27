extends GSGameSimServer

const ScConfig := preload("sc_config.gd")
const ScGame := preload("sc_game.gd")
const ScSimHost := preload("sc_sim_host.gd")

## The authoritative game of a solo session in its own process ([code]sc_sim_host.gd[/code]): the same world,
## [GSServer] and [code]sc_module.gd[/code] a public server runs, as a loopback server the solo client spawns and joins.
## Flags after `--`: `--port N --bots N --ready PATH --config_file PATH --cvar name=value` plus `--sc-*`.

var world: ScGame = null


func _build(server: GSServer) -> GSGameModule:
	# The solo client's config layers (its file, the environment, the forwarded `--sc-*`): both ends read the same numbers.
	var game_config := ScConfig.new()
	var config_file := ScSimHost.arg("--config_file")
	var binder := ScConfig.make_binder(game_config, config_file if config_file != "" else "user://cfg/smash-copter.json")
	var loaded := binder.load_layers()
	if not loaded.ok:
		_die("config: %s" % loaded.error.message)
		return null
	world = ScGame.new()
	world.name = "World"
	world.config = game_config
	world.config_binder = binder
	world.tick_rate = Engine.physics_ticks_per_second
	add_child(world)
	await get_tree().process_frame

	var path := (get_script() as Script).resource_path.get_base_dir().path_join("sc_module.gd")
	var module_loaded: GSResult = await server.modules.load_module(path)
	if not module_loaded.ok:
		_die("module: %s" % module_loaded.error.message)
		return null
	return server.modules.get_module("smash") as GSGameModule


func _setup(server: GSServer) -> bool:
	# Solo's field: the stand-ins and one seat for the player, whatever `bot_quota` says on a public server.
	var bots := int(ScSimHost.arg("--bots"))
	if not _set_cvar(server, "bot_quota_mode", "fill") or not _set_cvar(server, "bot_quota", str(bots + 1)) \
			or not _set_cvar(server, "bot_quota_empty", "0") or not _set_cvar(server, "sc_bots", "1" if bots > 0 else "0"):
		return false
	var difficulty := ScSimHost.arg("--bot_difficulty")
	if difficulty != "":
		GSLog.result(CHANNEL, "bot difficulty from the command line", GSBotSettings.of(world).set_difficulty(difficulty))
	return true


# hot-script: hook boot log only, runs once
func _ready_note() -> String:
	return "bots=%d" % int(ScSimHost.arg("--bots"))  # perf-lint: allow string_build (boot log, runs once)
