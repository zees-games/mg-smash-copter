extends GSGameNetLink

## This game's link: the shared skeleton in [GSGameNetLink] (the RPCs, channels, loopback seam and counters), plus the names that are its own.

const ScNetLink := preload("sc_net_link.gd")

## The node name both ends must use. It is the routing, so it is a constant.
const NODE_NAME := &"SmashCopter"


func _init() -> void:
	channel = "sc.link"


static func attached_to(_parent: Node, p_bridge: Node, server: bool) -> ScNetLink:
	var link := ScNetLink.new()
	link.bridge = p_bridge
	link.is_server = server
	return link
