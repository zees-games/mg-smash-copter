extends GSNetBehaviour

## One of the map's toys on the wire (gs-props' [GSPropBody]): where its moving part is and
## how it is turned, whether it is on, and how often it has been used.
##
## [b]The server's physics, never predicted[/b], for the reason game-fatal-contact's FcProps gives: Godot's
## rigid-body solver is not the same on two machines. The client's toy is frozen and posed from
## these ([method GSPropBody.show_state]), so a see-saw a person stands on there is the plank the
## server tipped, an interpolation behind, and a roundabout's spin is measured from the poses.
##
## [b]Paired by index[/b]: both ends build the same toys in the same order from the map, so the
## TOYS event carries only the net ids, in toy order, and nothing here says which toy it is.
##
## [b]A use count, not a use event[/b]: a honk, a switch and a bounce each move
## [member net_count] by one, and a client plays the sound when it sees it move, so a joiner and
## a lost packet cost nothing but a late sound. Eight bits; it wraps. game-hide-n-seek's
## HsToyNet, game-playlot's PlaylotToyNet and game-fatal-contact's fc_toy_net.gd are the same file.

const ScPropNet := preload("sc_prop_net.gd")

var toy: GSPropBody = null

var net_position: Vector3 = Vector3.ZERO
var net_rotation: Quaternion = Quaternion.IDENTITY
var net_on: bool = false
var net_count: int = 0


func _register_net_vars() -> void:
	var native := ScPropNet.mirror()
	if native != null:
		native.call(&"bind", self, "sc_toy_net.gd", &"toy")  # perf-lint: allow dynamic_call once per body

	replicate(&"net_position", GSNetVar.Type.VECTOR3_POSITION).interpolated()
	# Nine bits an element, under a degree: nobody lines a ball up to a degree.
	replicate(&"net_rotation", GSNetVar.Type.QUATERNION).bits(9).interpolated()
	replicate(&"net_on", GSNetVar.Type.BOOL)
	replicate(&"net_count", GSNetVar.Type.UINT).bits(8)


## Authority only: its state into the replicated fields, once on registration. Every tick after that the bridge has all of
## them read in one call.
func pull() -> void:
	ScPropNet.pull_now(self)


## Whether a state has arrived: before one the fields are zero, and a toy posed from them would
## jump to the world's origin.
var _seen: bool = false
