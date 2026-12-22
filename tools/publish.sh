#!/bin/bash
# Publishes this game's pack (id mg-smash-copter). Host addons come from the server (--host-addons); the README art and the
# gitignored web build are not runtime content.
#   tools/publish.sh [--version V | --bump patch] [--site URL --token-file F --dry-run ...]
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
exec "$HERE/../gs-cloud/tools/publish_pack.sh" publish --source "$HERE" --id mg-smash-copter \
    --host-addons "$HERE/../gs-server-deploy/addons.lock" --exclude-dir web --exclude-dir screenshots --exclude-dir images \
    --exclude-dir assets/low-poly-guns --exclude-dir assets/ammo --exclude-dir assets/arms --exclude-dir assets/melee --exclude-dir assets/attachments \
    --lock "$HERE/content.lock.json" "$@"
