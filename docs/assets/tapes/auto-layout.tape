# Records one color scheme per run, with the terminal lane of the nbr-record-clip skill, which sets theme, font and CLIP_SCHEME.
# It needs REPO=<iter.nvim> and BLACK_ATOM=<black-atom/adapters/nvim>.
Output frames/
Set Shell bash
Set LineHeight 1.15
Set FontSize 16
Set Width 2000
Set Height 1000
Set Padding 0
Set Framerate 50
Set TypingSpeed 80ms

Hide
Type@1ms 'export PS1="$ " XDG_CONFIG_HOME=$PWD/xdg/config XDG_DATA_HOME=$PWD/xdg/data XDG_STATE_HOME=$PWD/xdg/state XDG_CACHE_HOME=$PWD/xdg/cache GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 BLACK_ATOM="$BLACK_ATOM"'
Enter
Type@1ms '"$REPO/docs/assets/tapes/demo.sh" "$PWD/demo" && cd demo && clear'
Enter
Sleep 500ms
Type@1ms 'nvim --clean -u "$REPO/docs/assets/tapes/init.lua" lua/kettle/init.lua'
Enter
Sleep 1.5s
Type@1ms ":lua require('iter').setup({ diff = { layout = 'auto' } })"
Enter
Sleep 300ms
Type@1ms ":echo ''"
Enter
Show

Sleep 800ms
Type ":Iter"
Sleep 400ms
Enter
Sleep 2s
Type "j"
Sleep 1.2s
Type "j"
Sleep 1.5s
Type "q"
Sleep 800ms
Type ":vsplit"
Sleep 400ms
Enter
Sleep 1s
Type ":Iter"
Sleep 400ms
Enter
Sleep 2s
Type "j"
Sleep 1.5s
Type "q"
Sleep 800ms
Type ":only"
Sleep 400ms
Enter
Sleep 800ms
Type ":Iter"
Sleep 400ms
Enter
Sleep 2.5s
