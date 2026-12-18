# Films what iter draws through the Kitty graphics protocol, which VHS can't show: one still per state of a kitty panel.
# Source it from an empty directory with REPO=<iter.nvim>, BLACK_ATOM=<black-atom/adapters/nvim> and
# CLIP_SCHEME=<dark|light>. It creates the demo repository in ./demo, and the sourcing script calls
# panel_open, panel_state and panel_encode. It needs kitty, TX-02 and img2webp.
# The stills come from `screencapture -l`, which reads that window alone, never the screen around it.

: "${REPO:?}" "${BLACK_ATOM:?}" "${CLIP_SCHEME:?}"
work=$PWD
# A socket path has to stay short.
socket=unix:/tmp/iter-panel-$$.sock
count=0

"$REPO/docs/assets/tapes/demo.sh" "$work/demo"

# panel_open <file Neovim opens in the demo repository>
# kitty draws only while its window is visible, so it is a panel that stays on top and never takes the focus.
panel_open() {
	background=$(test "$CLIP_SCHEME" = dark && echo '#12171b' || echo '#eff6fd')
	cd "$work/demo"
	kitten panel --edge=none --layer=overlay --focus-policy=not-allowed --columns=1300px --lines=725px \
		--config NONE --listen-on "$socket" \
		-o allow_remote_control=yes -o 'font_family=TX-02' -o font_size=13 -o "background=$background" \
		-o window_padding_width=20 -o cursor_blink_interval=0 -o cursor_shape_unfocused=unchanged \
		env GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 BLACK_ATOM="$BLACK_ATOM" CLIP_SCHEME="$CLIP_SCHEME" \
		XDG_CONFIG_HOME="$work/xdg/config" XDG_DATA_HOME="$work/xdg/data" XDG_STATE_HOME="$work/xdg/state" XDG_CACHE_HOME="$work/xdg/cache" \
		"$(command -v nvim)" --clean -u "$REPO/docs/assets/tapes/init.lua" "$1" > "$work/panel.log" 2>&1 &
	trap 'kitty @ --to "$socket" close-window' EXIT

	sleep 3
	window=$(kitty @ --to "$socket" ls | python3 -c 'import json, sys; print(json.load(sys.stdin)[0]["platform_window_id"])')
	mkdir "$work/frames"
}

# panel_state <keys> <milliseconds the state holds>
panel_state() {
	kitty @ --to "$socket" send-text "$1"
	sleep 1
	count=$((count + 1))
	frame=$work/frames/$(printf %02d "$count").png
	screencapture -x -o -l "$window" "$frame"
	sum=$(md5 -q "$frame")
	test "$sum" != "${last:-}" || { echo "panel.sh: the window was covered at state $count, run it again" >&2; exit 1; }
	last=$sum
	# A capture carries the display's profile, which img2webp drops.
	sips --matchTo '/System/Library/ColorSync/Profiles/sRGB Profile.icc' "$frame" > /dev/null
	echo "-d $2 -lossless $frame" >> "$work/frames/args"
}

# panel_encode <clip>.webp
panel_encode() {
	# shellcheck disable=SC2046
	img2webp -loop 0 $(cat "$work/frames/args") -o "$work/$1"
}
