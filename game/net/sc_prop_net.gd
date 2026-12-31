extends GSNetBehaviour

## What a prop replicates: where it is and how it is turned.
##
## [b]Server-authoritative and never predicted, and that is a decision rather than an
## omission.[/b] Godot's rigid-body solver is not reproducible across machines — island
## ordering, sleep thresholds and contact caching all differ — so a client predicting a
## sky full of falling crates would disagree with the server within a second and be
## corrected continuously. In this game it matters more than in most: a prop is a thing
## that is about to land on a platform, and a prop a few centimetres out on a client is a
## player who dodged the wrong way.
##
## The consequence a player feels is that a crate they watched leave the tube is drawn
## about a snapshot behind where the server has it, and that is the correct trade: a
## wrong-but-immediate crate that snaps back is worse than a right one that arrives a
## moment late.

var prop: Node3D = null

var net_position: Vector3 = Vector3.ZERO
var net_rotation: Quaternion = Quaternion.IDENTITY


## `GSSimBodyMirror`: reads every body into its behaviour before a snapshot and draws a client's from it. Null
## without a gs-sim that has it.
static var mirror: RefCounted = GSNativeHooks.make(&"GSSimBodyMirror", "props, toys and platforms are not replicated")


## Names what gs-sim does for this script: where the body is and how it is drawn. A script that extends it keeps its own `pull` and `_draw`.
func _setup_mirror(shape: StringName, stock: String) -> void:
	if mirror != null:
		mirror.call(&"bind", self, stock, shape)


## Reads one body now, for its announcement; the bridge reads all of them every tick.
# native-twin: GSSimBodyMirror.pull
static func pull_now(behaviour: GSNetBehaviour) -> void:
	if mirror != null:
		mirror.pull(behaviour)
