extends GSSimNetHullView

## Where every other player stood on a mover's screen, for `mp_solidplayers_unlag`: this game's wiring of gs-player-controller's [GSPlayerHullView] (the ring, the resolve rule and the client's fill live there; docs/collision.md "Sharing the view").
## A command names how far behind its tick the sender drew the others and the snapshot pair it drew between ([ScNetCommand.view_lag_q], `view_back`, `view_span`, kept per player as `ScPlayerNet.last_view_*`). The server answers from its per-tick ring of feet, the client from the interpolator's samples of the same two ticks, so the hull a bump meets is the same one on both.
## The bodies it moves are `ScGame.players` (each has its `SolidHull` from `GSPlayerBodyRules.apply_hull`). A stand-in or a player with no command sends no view and its step runs against the present.

const ScRoundFrame := preload("../sc_round_frame.gd")
const ScNetCommand := preload("sc_net_command.gd")
const ScPlayer := preload("../sc_player.gd")
const ScPlayerNet := preload("sc_player_net.gd")

## The shared view: `counts`, `capacity` and `rewind` are read off it.
var view := GSPlayerHullView.new()

var _game: Object = null
var _net: GSNetManager = null
## The bridge's behaviours by session id, shared by reference.
var _behaviours: Dictionary = {}
var _wire_var: GSNetVar = null


func _init(game: Object, net: GSNetManager, behaviours: Dictionary) -> void:
	_game = game
	_net = net
	_behaviours = behaviours
	view.is_server = net.is_server
	view.snap_fn = _snap
	# What a mover's command named and the feet a client drew are read in GameSpice Sim, so `view_fn` and `client_fn` stay
	# unset; a subclass that declares `_view_of(mover)` or `_drawn_feet(other, older, span, render)` is asked instead.


## Runs [param work] for [param mover]'s step at [param tick] with the other hulls where the mover's last command said they were drawn.
func around(mover: StringName, tick: int, work: Callable) -> Variant:
	return view.around(_game.body_rules, mover, _game.players, tick, work)


## Hands gs-combat the two callables that make shot lag compensation real (the sibling of the hull rewind below).
## Without them gs-combat resolves every shot against the present while reporting lag compensation on; the history
## is already recorded by `GSNetManager.server_tick`. The shooter is not excluded (why: docs/comment-notes.md).
static func wire_combat(game: Object, net: GSNetManager) -> void:
	if game.combat == null or net == null:
		return

	if game.combat.config != null:
		game.combat.config.lag_compensation = true

	game.combat.rewind_fn = GSSimStatic.of(&"GSSimNetHistoryHost", &"rewind_shot").bind(net)
	game.combat.restore_fn = GSSimStatic.of(&"GSSimNetHistoryHost", &"restore_shot").bind(net)

	GSLog.debug("sc.net", "lag compensation is wired to the netcode's history", {
		"max_rewind_ms": game.combat.config.max_rewind_ms if game.combat.config != null else 0.0,
	})
