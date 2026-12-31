extends GSVoteRoundGame

## The players choose the next layout: gs-vote's [GSVoteRoundGame] with Smash Copter's names. A round IS a layout, so a ballot opens
## [member open_after_sec] into every layout and applies at its end; the rest is gs-vote's settings (`user://cfg/smash_vote.json`,
## `game.yml` metadata `layout_vote:`, the weighted draw alone when the vote cannot be built). [member maps_fn] lists the layouts.

## The key in the running game's descriptor metadata an operator's overrides are read from, [code]metadata: layout_vote:[/code].
const METADATA_KEY := "layout_vote"

## What the vote command is called: `!vote 2` in chat, `vote 2` in a console.
const COMMAND_NAMES := {"vote": "vote"}

var _layouts_hash: int = 0


func _init() -> void:
	channel = "smash.vote"
	metadata_key = METADATA_KEY
	command_names = COMMAND_NAMES
	noun = "layout"
	config_path = "user://cfg/smash_vote.json"


## Reads the layout list again and remembers its hash: gs-sim compares it once a second and calls this when it differs, because
## `sv_map_rotation` changes which layouts rotate without telling the ballot.
func refresh_maps() -> void:
	if source != null and maps_fn.is_valid():
		_layouts_hash = (maps_fn.call() as Array).hash()

	super.refresh_maps()


## A layout was built: the list is read again first, because an operator's `layout_ids` or `vary_layout` changes which layouts a
## server plays between rounds and nothing else would tell the ballot.
func note_map(id: StringName) -> void:
	if director != null:
		refresh_maps()

	super.note_map(id)
