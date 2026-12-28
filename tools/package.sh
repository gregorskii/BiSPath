#!/bin/sh
# Build dist/BiSPath-<version>-forever.zip (named as WoW: Forever add-ons are,
# ADDON-VERSION-forever): the add-on folder as players install it
# (TOC, Lua, key bindings, media, LICENSE), with @project-version@ filled in.
set -e
cd "$(dirname "$0")/.."
VERSION="${1:?usage: tools/package.sh <version>}"
OUT="dist/BiSPath"
mkdir -p dist
[ -d "$OUT" ] && mv "$OUT" "${TMPDIR:-/tmp}/bispath-old-$$"
mkdir -p "$OUT/media"
cp BiSPath.toc Bindings.xml *.lua LICENSE "$OUT/"
cp media/icon.tga "$OUT/media/"
cp -R media/ui "$OUT/media/" # the icons and band (tools/gen_media.py)
sed -i.bak "s/@project-version@/$VERSION/" "$OUT/BiSPath.toc" && rm -f "$OUT/BiSPath.toc.bak"
ZIP="BiSPath-$VERSION-forever.zip"
( cd dist && rm -f "$ZIP" && zip -qr "$ZIP" BiSPath )
echo "dist/$ZIP"
