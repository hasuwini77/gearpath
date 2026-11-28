#!/usr/bin/env bash
# Copies the addon into the WoW Forever AddOns folder. A new folder is seen
# by the game only when it is started again, not on /reload.
#   WOW_DIR="/path/to/World of Warcraft" tools/install.sh
set -euo pipefail

cd "$(dirname "$0")/.."
WOW_DIR="${WOW_DIR:-/Applications/World of Warcraft}"
ADDONS="$WOW_DIR/_forever_/Interface/AddOns"

[ -d "$WOW_DIR/_forever_" ] || { echo "No _forever_ folder in $WOW_DIR (set WOW_DIR)"; exit 1; }

# --delete only ever runs inside the folder of this addon.
mkdir -p "$ADDONS/GearPath"
rsync -a --delete \
    --include '/*.lua' --include '/*.toc' --include '/LICENSE' \
    --include '/Data/' --include '/Data/*.lua' \
    --exclude '*' ./ "$ADDONS/GearPath/"

# The packager writes the version on a release; a copy from a clone gets it here.
VERSION="$(git describe --tags --always 2>/dev/null || echo dev)"
sed -i.bak "s/@project-version@/$VERSION/" "$ADDONS/GearPath/GearPath.toc" && rm -f "$ADDONS/GearPath/GearPath.toc.bak"

# Every file the TOC lists must be there.
while IFS= read -r file; do
    file="${file//\\//}"
    [ -f "$ADDONS/GearPath/$file" ] || { echo "Missing after install: $file"; exit 1; }
done < <(grep -E '\.lua[[:space:]]*$' GearPath.toc | tr -d '\r')
echo "Installed to $ADDONS/GearPath"
