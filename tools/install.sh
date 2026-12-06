#!/bin/sh
# Copy BiS Path into the WoW Forever AddOns folder (the add-on's own files only).
set -e
cd "$(dirname "$0")/.."
DEST="${WOW_FOREVER_ADDONS:-/Applications/World of Warcraft/_forever_/Interface/AddOns}/BiSPath"
mkdir -p "$DEST/media"
rsync -a --delete --include='BiSPath.toc' --include='Bindings.xml' --include='*.lua' --include='LICENSE' --include='media/' --include='media/*' --exclude='*' ./ "$DEST/"
echo "installed to $DEST"
