#!/bin/sh
# Render the icon from docs/media/icon.svg: the add-on's TGA (TOC IconTexture),
# and PNGs for GitHub (512) and CurseForge's project avatar (400).
set -e
cd "$(dirname "$0")/.."
rsvg-convert -w 512 -h 512 docs/media/icon.svg -o docs/media/icon-512.png
rsvg-convert -w 400 -h 400 docs/media/icon.svg -o docs/media/icon-400.png
rsvg-convert -w 64 -h 64 docs/media/icon.svg -o "${TMPDIR:-/tmp}/bispath-icon-64.png"
magick "${TMPDIR:-/tmp}/bispath-icon-64.png" -define tga:compression=none media/icon.tga
rm -f "${TMPDIR:-/tmp}/bispath-icon-64.png"
echo "icon: media/icon.tga, docs/media/icon-512.png, docs/media/icon-400.png"
