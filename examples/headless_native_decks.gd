extends "headless_run_base.gd"

## The field's tick, its loads and the stand-ins' scan give the same bits from gs-sim's `GSSimDecks` as from the script.
## With no library the native half is skipped; [code]GS_SIM_REQUIRE_NATIVE=1[/code] (CI) fails instead.

const SECTIONS := 4
const CHECKS := 14
const TICKS := 1500


func _ready() -> void:
	GSLog.set_level(GSLog.Level.ERROR)
	_run.call_deferred()


func _run() -> void:
	print("Smash Copter native decks")
	print("")
	if not GSSim.has(&"decks"):
		print("  gs-sim's decks module is not loaded: the native half is skipped")
		_section("the library")
		_check(OS.get_environment("GS_SIM_REQUIRE_NATIVE") != "1", "the library is loaded (GS_SIM_REQUIRE_NATIVE=1)")
		_finished()
		_report_sections(_sections_entered, _sections_finished, 1, 1)
		return
	await _test_fields()
	await _test_a_live_round(false)
	await _test_a_live_round(true)
	_test_an_override_wins()
	_report_sections(_sections_entered, _sections_finished, SECTIONS, CHECKS)


func _field(native: bool, layout: StringName, script: GDScript = ScPlatforms) -> ScPlatforms:
	var platforms: ScPlatforms = script.new()
	platforms.config = ScConfig.new()
	platforms.native_decks = native
	add_child(platforms)
	platforms.build(ScLayouts.by_id(platforms.config, layout))
	return platforms


## Two fields under the same seeded crowd until most of it has come down.
func _test_fields() -> void:
	_section("the same crowd on two fields")
	for layout: StringName in [&"spine", &"full"]:
		var script := _field(false, layout)
		var native := _field(true, layout)
		await _physics_frame()
		var rng := RandomNumberGenerator.new()
		rng.seed = 29
		var differs := -1
		for tick in range(TICKS):
			script.begin_loads()
			native.begin_loads()
			for _i in range(12):
				var index := rng.randi_range(0, script.count() - 1)
				var deck := script.deck_at(index)
				var at := deck.centre + Vector3(rng.randf_range(-3.0, 3.0), 0.0, rng.randf_range(-3.0, 3.0))
				var kilos := rng.randf_range(60.0, 900.0)
				script.add_load(index, at, kilos, 5.0)
				native.add_load(index, at, kilos, 5.0)
			script.step(TICK)
			native.step(TICK)
			if differs < 0 and _field_bytes(script) != _field_bytes(native):
				differs = tick
		var gone := script.decks.filter(func(d: ScPlatforms.Deck) -> bool: return d.body == null).size()
		_check(differs < 0, "%s: every tick is the same bytes" % layout, "first differs at tick %d" % differs)
		_check(native.native_steps == TICKS and script.native_steps == 0, "%s: one ran in gs-sim, one in script" % layout,
			"%d and %d" % [native.native_steps, script.native_steps])
		_check(gone > 0, "%s: platforms came down" % layout, "%d of %d" % [gone, script.count()])
		for field: ScPlatforms in [script, native]:
			remove_child(field)
			field.free()
	_finished()


func _field_bytes(platforms: ScPlatforms) -> PackedByteArray:
	var out: Array = []
	for deck in platforms.decks:
		out.append_array([deck.lean, deck.lean_velocity, deck.sink, deck.sink_velocity, deck.falling_for, deck.state,
			deck.previous_normal, deck.previous_sink, deck.normal(), deck.load_torque, deck.load_mass])
		if deck.body != null:
			out.append(deck.body.global_transform)
	return var_to_bytes(out)


## Stand-ins in a real round: each tick asks both ways from the same state.
func _test_a_live_round(showdown: bool) -> void:
	_section("stand-ins in the %s" % ("showdown" if showdown else "survival"))
	var game := await _world(func(c: ScConfig) -> void:
		c.survival_seconds = 2.0 if showdown else 60.0
		c.showdown_warmup_seconds = 0.5
		c.showdown_seconds = 60.0
		c.cannon_enabled = not showdown
	)
	for i in range(8):
		game.add_player(StringName("bot%d" % i), "Bot %d" % i, 1 + i % 2).is_bot = true
	game.start()
	if showdown:
		await _step(game, 3 * TICK_RATE)
		_check(game.phase == ScGame.Phase.SHOWDOWN, "the showdown is running", ScGame.Phase.keys()[game.phase])
	var asked := 0
	var wrong := ""
	var loads_differ := 0
	for _i in range(5 * TICK_RATE):
		await _step(game, 1)
		if game._scan_bots():
			asked += 1
			if wrong.is_empty():
				wrong = _scan_mismatch(game)
		loads_differ += 0 if _loads_agree(game) else 1
	_check(asked > 0, "the scan answers", "%d ticks" % asked)
	_check(wrong.is_empty(), "and says what the script says", wrong)
	if not showdown:
		_check(loads_differ == 0, "the loads are the same bytes", "%d ticks differ" % loads_differ)
	await _dispose(game)
	_finished()


func _loads_agree(game: ScGame) -> bool:
	var seen: Array[PackedByteArray] = []
	for native: bool in [false, true]:
		game.platforms.native_decks = native
		game._load_platforms()
		seen.append(_field_bytes(game.platforms))
	return seen[0] == seen[1]


## The first thing the scan and the script disagree on, or empty.
func _scan_mismatch(game: ScGame) -> String:
	var row := -1
	for id: StringName in game.players:
		var player: ScPlayer = game.players[id]
		if not game._is_driven(player):
			continue
		row += 1
		game._scan_row = row
		var command := GSFpsCommand.new()
		var walk := game._walk_on_deck(player, command)
		# Only the showdown aims at anybody, so only there does the scan look for one.
		var enemy := game._nearest_enemy(player) if game.phase == ScGame.Phase.SHOWDOWN else null
		var wrong := ""
		if walk != game._scan_walks[row]:
			wrong = "%s walks %v, not %v" % [id, game._scan_walks[row], walk]
		elif game._scan_has(1) != (command.buttons & GSFpsCommand.BUTTON_WALK != 0) \
				or game._scan_has(2) != (command.buttons & GSFpsCommand.BUTTON_JUMP != 0):
			wrong = "%s presses other buttons" % id
		elif enemy != game._scanned_enemy():
			wrong = "%s faces another enemy" % id
		elif enemy != null:
			var from := player.controller.state.position
			var on_ring: bool = game._showdown_zone(from).where == &"ring"
			if game._showdown_goal(from, enemy.controller.state.position) != game._scan_goals[row] \
					or on_ring != game._scan_has(4):
				wrong = "%s heads elsewhere" % id
		game._scan_row = -1
		if not wrong.is_empty():
			return wrong
	return ""


func _test_an_override_wins() -> void:
	_section("a field that overrides the spring runs its own")
	var script := GDScript.new()
	script.source_code = "extends \"res://game/sc_platforms.gd\"\nfunc _step_standing(_index: int, _deck: Deck, _delta: float) -> void:\n\tpass\n"
	_check(script.reload() == OK, "the override compiles")
	var field := _field(true, &"full", script)
	field.step(TICK)
	_check(field.script_steps == 1 and field.native_steps == 0, "and the script steps it")
	remove_child(field)
	field.free()
	_finished()
