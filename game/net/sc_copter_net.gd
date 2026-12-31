extends "sc_prop_net.gd"

## What a chopper replicates, through [GSVehicleNetSync].
##
## [b]It extends the prop behaviour rather than sitting beside it.[/b] A chopper is another
## body the server moves and the client draws, so the bridge keeps ONE table of replicated
## bodies and one `pull` loop over it; a second parallel table is a second thing that can
## disagree about which of them exists.
##
## [b]`extends` a relative path, not a `class_name`.[/b] A mounted gs-cloud pack's globals
## are not registered in the host, so a game that named its own base class would compile
## here, mount there and have every script in it dead with nothing reporting a thing.

const ScCopterBody := preload("../../props/sc_copter_body.gd")

## The instance, on the authority only. Null on a client, where a chopper is a body being
## drawn where the server says it is and nothing more.
var vehicle: GSVehicleInstance = null

# The replicated properties, named by [GSVehicleNetSync]. Declared here because GDScript
# has no dynamic properties: `specs()` says what to send, and these are what it sends.
var net_x: float = 0.0
var net_y: float = 0.0
var net_z: float = 0.0
var net_orientation: Quaternion = Quaternion.IDENTITY
var net_speed: int = 0
var net_steering: int = 0
var net_health: int = 100
var net_occupancy: int = 0
