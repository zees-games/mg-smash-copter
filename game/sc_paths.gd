extends RefCounted

## Where this game's own files are, wherever this copy of it happens to live. The logic is gs-game's [GSGamePaths]; this keeps the game's name for it. Hold paths in a `static var`, not a `const`: [method root] is not knowable at parse time.

const _SELF := preload("sc_paths.gd")
## One of zee's models, to tell whether a place holds them.
const ZEE_PROBE := "assets/low-poly-guns/battle_rifle.glb"


# hot-script: rules built once when the path or map loads. Per-tick work here: WRITE IT IN RUST.
static func root() -> String: return GSGamePaths.root_of(_SELF)


# hot-script: rules built once when the path or map loads. Per-tick work here: WRITE IT IN RUST.
static func rebase(path: String) -> String: return GSGamePaths.rebase_onto(path, root())


static func rebase_onto(path: String, here: String) -> String: return GSGamePaths.rebase_onto(path, here)


## Where zee's models are for [code]ZeeModelCache.set_asset_root[/code]: this game's own `assets/` when they are in the build
## (a checkout, a native build), else the zee pack's mount, which carries the same files. The published pack leaves its copy
## out (.github/workflows/release.yml `pack-exclude-dirs`): every player downloaded those ~113 MB twice, once in each pack.
static func art_root() -> String:
	return art_root_in(root(), "res://gs_cloud/gamemann/zee-gs-weapons")


## [method art_root], with both places given, so a test can point it at a mount of its own.
static func art_root_in(own: String, mounts: String) -> String:
	if ResourceLoader.exists(own.path_join(ZEE_PROBE)):
		return own
	var best := ""
	for version in DirAccess.get_directories_at(mounts):
		if version.naturalcasecmp_to(best) > 0 and ResourceLoader.exists(mounts.path_join(version).path_join(ZEE_PROBE)):
			best = version
	return mounts.path_join(best) if best != "" else own
