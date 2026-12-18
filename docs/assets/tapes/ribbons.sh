#!/bin/sh
# Records the ribbons, which VHS can't draw: one still per state of a kitty window driven over its remote control.
# The stills come from `screencapture -l`, which reads that window alone, never the screen around it.
# Run from an empty directory, once per scheme:
#   REPO=<iter.nvim> BLACK_ATOM=<black-atom/adapters/nvim> CLIP_SCHEME=<dark|light> "$REPO/docs/assets/tapes/ribbons.sh"
# It leaves ribbons.webp and needs kitty, TX-02 and img2webp.
set -eu

: "${REPO:?}" "${BLACK_ATOM:?}" "${CLIP_SCHEME:?}"
work=$PWD
# A socket path has to stay short.
socket=unix:/tmp/iter-ribbons-$$.sock
background=$(test "$CLIP_SCHEME" = dark && echo '#12171b' || echo '#eff6fd')

"$REPO/docs/assets/tapes/demo.sh" "$work/demo"

# kitty draws only while its window is visible, so it is a panel that stays on top and never takes the focus.
cd "$work/demo"
kitten panel --edge=none --layer=overlay --focus-policy=not-allowed --columns=1300px --lines=725px \
	--config NONE --listen-on "$socket" \
	-o allow_remote_control=yes -o 'font_family=TX-02' -o font_size=13 -o "background=$background" \
	-o window_padding_width=20 -o cursor_blink_interval=0 -o cursor_shape_unfocused=unchanged \
	env GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 BLACK_ATOM="$BLACK_ATOM" CLIP_SCHEME="$CLIP_SCHEME" \
	XDG_CONFIG_HOME="$work/xdg/config" XDG_DATA_HOME="$work/xdg/data" XDG_STATE_HOME="$work/xdg/state" XDG_CACHE_HOME="$work/xdg/cache" \
	"$(command -v nvim)" --clean -u "$REPO/docs/assets/tapes/init.lua" lua/kettle/init.lua > "$work/panel.log" 2>&1 &
trap 'kitty @ --to "$socket" close-window' EXIT

sleep 3
window=$(kitty @ --to "$socket" ls | python3 -c 'import json, sys; print(json.load(sys.stdin)[0]["platform_window_id"])')
mkdir "$work/frames"
count=0

# state <keys> <milliseconds the state holds>
state() {
	kitty @ --to "$socket" send-text "$1"
	sleep 1
	count=$((count + 1))
	frame=$work/frames/$(printf %02d "$count").png
	screencapture -x -o -l "$window" "$frame"
	sum=$(md5 -q "$frame")
	test "$sum" != "${last:-}" || { echo "ribbons.sh: the window was covered at state $count, run it again" >&2; exit 1; }
	last=$sum
	# A capture carries the display's profile, which img2webp drops.
	sips --matchTo '/System/Library/ColorSync/Profiles/sRGB Profile.icc' "$frame" > /dev/null
	echo "-d $2 -lossless $frame" >> "$work/frames/args"
}

state ':Iter review\r' 2000
state 'gl' 2500
state '\r' 1000
state ']c' 1500
state ']c' 1500
state ']c' 1500
state ']c' 2000
state ']f' 2500

# shellcheck disable=SC2046
img2webp -loop 0 $(cat "$work/frames/args") -o "$work/ribbons.webp"
