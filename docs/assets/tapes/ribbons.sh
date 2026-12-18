#!/bin/sh
# Records the ribbons into ribbons.webp. panel.sh beside it says how to run it.
set -eu
. "${REPO:?}/docs/assets/tapes/panel.sh"

panel_open lua/kettle/init.lua
panel_state ':Iter review\r' 2000
panel_state 'gl' 2500
panel_state '\r' 1000
panel_state ']c' 1500
panel_state ']c' 1500
panel_state ']c' 1500
panel_state ']c' 2000
panel_state ']f' 2500
panel_encode ribbons.webp
