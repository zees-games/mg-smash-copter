extends RefCounted

const ScGame := preload("../sc_game.gd")

## The wire format for everything that is not a snapshot or an input.
## Only the messages about joining, sides and the field are written or read here. gs-sim writes and reads every other one
## (props, seats, the clock, rounds, deaths, shots, chat); a field added to one of those is added there, on both ends.
## The map is a description, not a file: a platform field is an id and six numbers the client rebuilds identically in the same order, so a snapshot can move platform seven without saying what a platform is.

enum Kind {
	## Who you are, how fast the server ticks, and how long each half of a round is.
	HELLO,
	## What the field of platforms looks like this round. Rebuild it from this.
	LAYOUT,
	## A player is in the world: net id, name, side.
	JOIN,
	LEAVE,
	## A player changed sides.
	TEAM,
	## A platform now exists, and which net id moves it.
	PLATFORM,
	## A prop or a chopper now exists.
	PROP,
	## It is gone, and why.
	PROP_GONE,
	## Somebody got into or out of a chopper.
	SEAT,
	## The clock and the numbers a client cannot count for itself.
	CLOCK,
	## A round began or ended.
	ROUND,
	## The round changed half.
	PHASE,
	## Something strange started or stopped.
	SPECIAL,
	## Somebody was crushed, shot, blown up or simply missed.
	DEATH,
	## A barrel went off. The client draws it; the server decided it.
	BLAST,
	## A platform came off its pillar, and why.
	COLLAPSE,
	## A survivor was handed a weapon.
	ARMED,
	## Text for one player.
	NOTICE,
	## One chat line, already routed, sanitised and addressed by [GSChatRouter].
	CHAT,
	## What this one player's camera is on now that they are out. To its owner only.
	SPECTATE,
	## Something landed on a platform hard enough to matter. What a client makes a noise
	## about; the lean it caused arrives in the snapshot like any other.
	IMPACT,
	## Your shot landed: where, whether it killed, whether to the head. To the shooter only.
	HIT,
	## The field's toys: their net ids in deck order (both ends place them from the layout).
	## After LAYOUT, and to a joiner after theirs.
	TOYS,
	## A crate or cone broke: where, and of what. What a client throws splinters for.
	SHATTER,
}

enum Ask {
	## I have built my world and can receive. Tell me everything in it.
	READY,
	## I typed a line. The server decides what channel it lands on and who hears it.
	SAY,
	## I am next to a chopper and I would like to be in it — or out of it.
	BOARD,
	## Put me on that side.
	TEAM,
	## I am out: show me the next person, the previous one, or the other camera.
	SPECTATE,
	## I am out: take me into the free camera, or back onto a player from it.
	ROAM,
	## Switch my flashlight.
	FLASHLIGHT,
}

## Every decoder returns an `ok` beside its fields, and every caller checks it.
## A reader past its end returns plausible zeros (gs-net's exhaustion is not sticky), so a truncated packet would otherwise decode as a valid message about nothing.
const NAME_BYTES := 64
const ID_BYTES := 64
const TEXT_BYTES := 256

## The most an avatar document may take in a JOIN. One slot is about eighty bytes; the rest
## is room for slots this game does not have yet, and a cap that a hostile document cannot
## talk its way past.
const AVATAR_BYTES := 1024

## Where a body may be, in metres, on the wire.
## Read from [ScGame], not written here: a quantised position is decoded against this range, so two files holding two numbers put the thing somewhere else.
const WORLD_EXTENT := ScGame.NET_WORLD_EXTENT
const POS_BITS := 24

## The round clock, in seconds. Well past anything the configuration allows, because the
## extra bit is cheaper than the bug of a clock that wraps.
const CLOCK_MAX := 1800.0
const CLOCK_BITS := 15

## Team ids (and team counts) go as varints: one byte up to 127 teams, and any count past that
## still goes, since the server may play with as many sides as fit round the corners. Zero is
## "no side".

## Up to 255 platforms in a field, which is twenty times what any layout builds.
const PLATFORM_BITS := 8


static func kind_name(kind: int) -> String:
	var names := Kind.keys()
	return String(names[kind]) if kind >= 0 and kind < names.size() else "?"


static func ask_name(ask: int) -> String:
	var names := Ask.keys()
	return String(names[ask]) if ask >= 0 and ask < names.size() else "?"


static func _w() -> GSNetWriter:
	return GSNetWriter.new()


# hot-script: rules runs on an event: join, leave, prop or map change. Per-tick work here: WRITE IT IN RUST.
static func write_hello(
	player_id: int,
	tick_rate: int,
	server_tick: int,
	team_count: int,
	survival_seconds: float,
	showdown_seconds: float,
	handover_seconds: float
) -> PackedByteArray:
	var w := _w()
	w.write_varint(player_id)
	w.write_uint(tick_rate, 9)
	w.write_varint(server_tick)
	w.write_varint(maxi(team_count, 1))
	w.write_float_range(survival_seconds, 0.0, CLOCK_MAX, CLOCK_BITS)
	w.write_float_range(showdown_seconds, 0.0, CLOCK_MAX, CLOCK_BITS)
	w.write_float_range(handover_seconds, 0.0, 120.0, 10)
	return w.to_bytes()


static func read_hello(r: GSNetReader) -> Dictionary:
	var player_id := r.read_varint()
	var tick_rate := r.read_uint(9)
	var server_tick := r.read_varint()
	var team_count := r.read_varint()
	var survival := r.read_float_range(0.0, CLOCK_MAX, CLOCK_BITS)
	var showdown := r.read_float_range(0.0, CLOCK_MAX, CLOCK_BITS)
	var handover := r.read_float_range(0.0, 120.0, 10)
	return {
		"player_id": player_id,
		"tick_rate": tick_rate,
		"server_tick": server_tick,
		"team_count": team_count,
		"survival_seconds": survival,
		"showdown_seconds": showdown,
		"handover_seconds": handover,
		"ok": r.ok(),
	}


## The whole of this round's geometry.
## Nine numbers, and the client builds the identical field from them: the layout id, and the scale an operator may have changed with a cvar. A client that guessed any would move the wrong floor on every snapshot.
static func write_toys(map_id: StringName, net_ids: PackedInt64Array) -> PackedByteArray:
	var w := _w()
	w.write_string(String(map_id), ID_BYTES)
	w.write_varint(net_ids.size())
	for id in net_ids:
		w.write_varint(maxi(int(id), 0))
	return w.to_bytes()


static func read_toys(r: GSNetReader) -> Dictionary:
	var map_id := StringName(r.read_string(ID_BYTES))
	var count := r.read_varint()
	var ids := PackedInt64Array()
	if count < 0 or count > 256:
		return {"map_id": map_id, "ids": ids, "ok": false}
	for i in count:
		ids.append(r.read_varint())
	return {"map_id": map_id, "ids": ids, "ok": r.ok()}


# hot-script: rules runs on an event: join, leave, prop or map change. Per-tick work here: WRITE IT IN RUST.
static func write_layout(
	layout_id: StringName,
	columns: int,
	rows: int,
	column_pitch: float,
	row_pitch: float,
	platform_size: float,
	deck_height: float,
	pitch_scale: float,
	stiffness_scale: float,
	cells: Array[Vector3i],
	row_pitch_scale: float = 1.0,
	row_shift: float = 0.0
) -> PackedByteArray:
	var w := _w()
	w.write_string(String(layout_id), ID_BYTES)
	w.write_uint(clampi(columns, 1, 63), 6)
	w.write_uint(clampi(rows, 1, 15), 4)
	# Half a millimetre on every length: these are sent ONCE a round so the bits are free, and a 14-bit pitch over 128 m (8 mm) compounds across five columns into 2 cm of floor in the wrong place, exactly where a player stands.
	w.write_float_range(column_pitch, 0.0, 128.0, 18)
	w.write_float_range(row_pitch, 0.0, 256.0, 19)
	w.write_float_range(platform_size, 0.0, 64.0, 17)
	w.write_float_range(deck_height, 0.0, 512.0, 20)
	w.write_float_range(pitch_scale, 0.0, 4.0, 16)
	w.write_float_range(stiffness_scale, 0.0, 4.0, 16)
	# The rows' own scale, which only the chequerboard moves off one. A client that built
	# it at the configured spacing would put its second row 11.4 m from the server's.
	w.write_float_range(row_pitch_scale, 0.0, 4.0, 16)
	# And how far the field is moved along the rows, which only the chequerboard does.
	w.write_float_range(row_shift, -2.0, 2.0, 16)

	# The field itself, one cell at a time. Fifteen bits each and never more than a couple of
	# dozen of them, which is thirty-odd bytes once a round for the one thing both ends have
	# to agree about exactly.
	w.write_uint(clampi(cells.size(), 0, (1 << PLATFORM_BITS) - 1), PLATFORM_BITS)

	for cell: Vector3i in cells:
		w.write_uint(clampi(cell.x, 0, 63), 6)
		w.write_uint(clampi(cell.y, 0, 15), 4)
		# The kind in two bits and the level in three: see `ScLayouts.make_cell`. The tower and
		# the stepped islands are the reason this is not a bool any more, and a client that
		# read one would build a ramp as a flat bridge at the wrong height.
		w.write_uint(clampi(cell.z & 3, 0, 3), 2)
		w.write_uint(clampi((cell.z >> 2) & 7, 0, 7), 3)

	return w.to_bytes()


static func read_layout(r: GSNetReader) -> Dictionary:
	var layout_id := r.read_string(ID_BYTES)
	var columns := r.read_uint(6)
	var rows := r.read_uint(4)
	var column_pitch := r.read_float_range(0.0, 128.0, 18)
	var row_pitch := r.read_float_range(0.0, 256.0, 19)
	var platform_size := r.read_float_range(0.0, 64.0, 17)
	var deck_height := r.read_float_range(0.0, 512.0, 20)
	var pitch_scale := r.read_float_range(0.0, 4.0, 16)
	var stiffness_scale := r.read_float_range(0.0, 4.0, 16)
	var row_pitch_scale := r.read_float_range(0.0, 4.0, 16)
	var row_shift := r.read_float_range(-2.0, 2.0, 16)

	var count := r.read_uint(PLATFORM_BITS)
	var cells: Array[Vector3i] = []

	for _i in range(count):
		var column := r.read_uint(6)
		var row := r.read_uint(4)
		var kind := r.read_uint(2)
		var level := r.read_uint(3)
		cells.append(Vector3i(column, row, kind | (level << 2)))

	return {
		"layout_id": StringName(layout_id),
		"cells": cells,
		"columns": columns,
		"rows": rows,
		"column_pitch": column_pitch,
		"row_pitch": row_pitch,
		"platform_size": platform_size,
		"deck_height": deck_height,
		"pitch_scale": pitch_scale,
		"stiffness_scale": stiffness_scale,
		"row_pitch_scale": row_pitch_scale,
		"row_shift": row_shift,
		"ok": r.ok(),
	}


## Which net id moves which platform.
## An index rather than a position, because the client already built the same field; it cannot work out which replicated entity is the platform it calls number seven.
static func write_platform(net_id: int, index: int) -> PackedByteArray:
	var w := _w()
	w.write_varint(net_id)
	w.write_uint(clampi(index, 0, (1 << PLATFORM_BITS) - 1), PLATFORM_BITS)
	return w.to_bytes()


static func read_platform(r: GSNetReader) -> Dictionary:
	var net_id := r.read_varint()
	var index := r.read_uint(PLATFORM_BITS)
	return {"net_id": net_id, "index": index, "ok": r.ok()}


## A join, or a change to who somebody is: their name, their side, their avatar.
## The avatar is the document (JSON, capped at [constant AVATAR_BYTES], empty for the stock person), not a skin index, so a slot added later needs no new wire.
## Appended, never inserted: a field before it would move the team for every reader of the old layout.
# hot-script: rules runs on an event: join, leave, prop or map change. Per-tick work here: WRITE IT IN RUST.
static func write_join(
	player_id: int, net_id: int, display_name: String, team: int,
	avatar: GSAvatar = null
) -> PackedByteArray:
	var w := _w()
	w.write_varint(player_id)
	w.write_varint(net_id)
	w.write_string(display_name, NAME_BYTES)
	w.write_varint(maxi(team, 0))
	w.write_string(JSON.stringify(avatar.to_dict()) if avatar != null else "", AVATAR_BYTES)
	return w.to_bytes()


static func read_join(r: GSNetReader) -> Dictionary:
	var player_id := r.read_varint()
	var net_id := r.read_varint()
	var display_name := r.read_string(NAME_BYTES)
	var team := r.read_varint()
	var text := r.read_string(AVATAR_BYTES)
	var avatar: GSAvatar = null

	# A document that does not parse is the stock person, not a refused join: an avatar is
	# cosmetic, and somebody who cannot be drawn as themselves can still be drawn.
	if text != "":
		var parsed: Variant = JSON.parse_string(text)

		if parsed is Dictionary:
			var built := GSAvatar.from_dict(parsed)

			if built.ok:
				avatar = built.value

	return {
		"player_id": player_id,
		"net_id": net_id,
		"name": display_name,
		"team": team,
		"avatar": avatar,
		"ok": r.ok(),
	}


static func write_player(player_id: int) -> PackedByteArray:
	var w := _w()
	w.write_varint(player_id)
	return w.to_bytes()


static func read_player(r: GSNetReader) -> int:
	return r.read_varint()


static func write_team(player_id: int, team: int) -> PackedByteArray:
	var w := _w()
	w.write_varint(player_id)
	w.write_varint(maxi(team, 0))
	return w.to_bytes()


static func read_team(r: GSNetReader) -> Dictionary:
	var player_id := r.read_varint()
	var team := r.read_varint()
	return {"player_id": player_id, "team": team, "ok": r.ok()}


## Something the world has put out: a prop, or a chopper.
## [param vehicle] says which catalogue [param kind_id] is in: a bit, not a second message kind, since the two are otherwise identical and would be two decoders to keep in step.
# hot-script: rules runs on an event: join, leave, prop or map change. Per-tick work here: WRITE IT IN RUST.
static func write_prop(
	net_id: int, kind_id: StringName, at: Vector3, vehicle: bool
) -> PackedByteArray:
	var w := _w()
	w.write_varint(net_id)
	w.write_string(String(kind_id), ID_BYTES)
	w.write_vector3_range(at, -WORLD_EXTENT, WORLD_EXTENT, POS_BITS)
	w.write_bool(vehicle)
	return w.to_bytes()


## The clock, and the three numbers a client cannot count for itself.
## `standing` is why this message exists: a client runs no platform model (its platforms are mirrors moved by snapshots), and this is the number that tells a player whether there is anywhere left to stand.
# hot-script: rules runs when a peer joins; the steady clock line is built natively. Per-tick work here: WRITE IT IN RUST.
static func write_clock(
	round_number: int,
	elapsed: float,
	phase: int,
	standing: int,
	alive: int,
	teams_alive: int,
	playable: bool
) -> PackedByteArray:
	var w := _w()
	w.write_varint(round_number)
	w.write_float_range(clampf(elapsed, 0.0, CLOCK_MAX), 0.0, CLOCK_MAX, CLOCK_BITS)
	w.write_uint(clampi(phase, 0, 3), 2)
	w.write_uint(clampi(standing, 0, (1 << PLATFORM_BITS) - 1), PLATFORM_BITS)
	w.write_uint(clampi(alive, 0, 255), 8)
	w.write_varint(maxi(teams_alive, 0))
	w.write_bool(playable)
	return w.to_bytes()


static func write_phase(phase: int) -> PackedByteArray:
	var w := _w()
	w.write_uint(clampi(phase, 0, 3), 2)
	return w.to_bytes()


static func read_spectate(r: GSNetReader) -> Dictionary:
	var viewer := r.read_varint()
	var mode := r.read_uint(3)
	var target := r.read_varint()
	var killer := r.read_varint()
	var death_at := r.read_vector3_range(-WORLD_EXTENT, WORLD_EXTENT, POS_BITS)
	return {
		"viewer": viewer, "mode": mode, "target": target, "killer": killer,
		"death_at": death_at, "ok": r.ok(),
	}


## Next (+1), previous (-1), or the other camera (0).
static func write_ask_roam() -> PackedByteArray:
	return PackedByteArray([0])


static func write_ask_spectate(direction: int) -> PackedByteArray:
	var w := _w()
	w.write_uint(clampi(direction, -1, 1) + 1, 2)
	return w.to_bytes()


static func write_board() -> PackedByteArray:
	var w := _w()
	w.write_bool(true)
	return w.to_bytes()


static func write_ask_team(team: int) -> PackedByteArray:
	var w := _w()
	w.write_varint(maxi(team, 0))
	return w.to_bytes()


## A chat line's own field widths. Wider than the rules allow, so a rule can be raised
## without the wire silently truncating what it lets through.
const CHAT_BYTES := 200
const CHAT_CHANNEL_BYTES := 24
const CHAT_KEY_BYTES := 48
const CHAT_KIND_BITS := 4


## Whether every [enum GSChatMessage.Kind] fits in [constant CHAT_KIND_BITS]. gs-chat owns
## that enum, so it can grow under this game; headless_net reads this.
static func chat_kinds_fit() -> bool:
	return GSChatMessage.KIND_NAMES.size() <= (1 << CHAT_KIND_BITS)


## One routed line, in [GSChatMessage]'s own wire shape.
## Field by field rather than `var_to_bytes`: a dictionary serialised whole carries whatever the sender put in it, and the widths below are the validation.
## `x.p` is the one meta field carried: the speaker's session id, so a client can colour a line by whose it is.
static func write_chat(wire: Dictionary) -> PackedByteArray:
	var w := _w()
	w.write_varint(int(wire.get("n", 0)))
	w.write_uint(int(wire.get("t", 0)), 32)
	w.write_string(str(wire.get("c", "")), CHAT_CHANNEL_BYTES)
	w.write_uint(
		maxi(0, GSChatMessage.kind_from_name(str(wire.get("k", "say")))), CHAT_KIND_BITS
	)
	w.write_string(str(wire.get("s", "")), CHAT_KEY_BYTES)
	w.write_string(str(wire.get("d", "")), NAME_BYTES)
	w.write_string(str(wire.get("w", "")), CHAT_KEY_BYTES)
	w.write_string(str(wire.get("m", "")), CHAT_BYTES)

	var meta: Variant = wire.get("x")
	var player_id := 0

	if typeof(meta) == TYPE_DICTIONARY:
		player_id = int((meta as Dictionary).get("p", 0))

	w.write_varint(maxi(player_id, 0))
	return w.to_bytes()


## What a client sends when somebody presses Enter: a channel and a line, and nothing else.
## No speaker, time or colour: what a line MEANS (who, gagged, rate, channel, audience) is decided on the server, and a client sending any of it could claim it.
static func write_say(channel_id: StringName, text: String) -> PackedByteArray:
	var w := _w()
	w.write_string(String(channel_id), CHAT_CHANNEL_BYTES)
	w.write_string(text, CHAT_BYTES)
	return w.to_bytes()


static func write_notice(text: String) -> PackedByteArray:
	var w := _w()
	w.write_string(text, TEXT_BYTES)
	return w.to_bytes()
