#!/bin/sh
# Records the image preview into images.webp. panel.sh beside it says how to run it; it also needs magick.
set -eu
. "${REPO:?}/docs/assets/tapes/panel.sh"

# logo <kettle colour> <steam colour>
logo() {
	magick -size 520x400 xc:'#f4ece2' \
		-fill none -stroke "$1" -strokewidth 22 -draw 'arc 170,90 350,270 180,360' \
		-fill "$1" -stroke none \
		-draw 'polygon 375,240 455,165 475,185 385,315' \
		-draw 'roundrectangle 135,175 385,345 60,60' \
		-fill '#f4ece2' -draw 'roundrectangle 175,205 345,217 6,6' \
		-fill none -stroke "$2" -strokewidth 10 \
		-draw 'bezier 462,145 440,115 486,95 462,62' -draw 'bezier 488,150 468,122 512,102 490,72' \
		-resize 150% demo/docs/logo.png
}

mkdir demo/docs
logo '#6b7078' none
git -C demo add docs/logo.png
git -C demo -c user.name='Iter Demo' -c user.email='demo@example.test' commit --quiet -m 'docs: logo' docs/logo.png
logo '#d9622b' '#9aa3ad'

panel_open lua/kettle/init.lua
panel_state ':Iter review\r' 1500
panel_state 'gg' 800
panel_state 'j' 3000
panel_state 'gl' 3500
panel_state 'gl' 2000
panel_encode images.webp
