# Conventions

These conventions apply to all project changes.

## Scope

iter is a Neovim-native staging and code review tool. It joins a minimal status menu (from
[minifugit.nvim](https://github.com/vieitesss/minifugit.nvim)), [tuicr](https://github.com/agavra/tuicr)'s
one-scroll review with annotations, reviewed marks and an export for agents, and
[annotator.nvim](https://github.com/chpeters/annotator.nvim)'s annotations in normal buffers.
iter also hands the review back to the agent, through the clipboard or straight into the agent's pane in Rex.

Out of scope: committing, pushing, pulling and hosted pull requests, Jujutsu and Mercurial, merge conflict resolution,
branch management, stash and annotation types ([ADR 1](adr/0001-iter-reviews-and-hands-back.md)).

## Architecture

- The review compares a base with the worktree, and the new side is always the worktree
  ([ADR 2](adr/0002-the-review-compares-a-base-with-the-worktree.md), `tests/test_ui_base.lua`). Without a base the old
  side is `HEAD` for a staged file and the index for an unstaged one.
- A base is a spec, resolved by `git.resolve_base` on every refresh: `{ kind = 'branch', ref }`,
  `{ kind = 'commit', sha }` or `{ kind = 'rev', ref, sha }`. A branch resolves to its merge-base with HEAD. A commit,
  picked from the `b` list, resolves to its parent; a root commit resolves to the empty tree. A rev, a ref typed after `:Iter review` or passed as
  `iter.review({ base })` that isn't a branch, keeps the ref as typed and the sha it named then, and resolves to that
  commit itself, git's usual "since". `git.base_spec` turns a typed ref into a branch or a rev spec. A commit or rev that
  is no longer an ancestor of HEAD, such as after a rebase, doesn't resolve. A base that no longer resolves warns, and
  the review shows working changes; it is cleared from the store, except right after a checkout, where the new
  branch's stored base stays. On a detached HEAD a picked base applies to the open review and is not stored, since every
  detached checkout shares one store file.
- The review names a base with `changes.base_text`, in the header and the export alike: `since main (a1b2c3d)` for a
  branch with its merge-base, `since v1.0 (a1b2c3d)` for a rev with its commit, `from a1b2c3d` for a picked commit.
  The column title (`changes.base_title`) drops the sha: `Since main`, `Since v1.0`, `From a1b2c3d`.
- The parent branch (`git.parent_branch`) is inferred from the reflog, else from the nearest merge base, and the default
  branch has none ([ADR 10](adr/0010-the-parent-branch-is-inferred.md), `tests/test_git.lua`).
- The base list (`iter.ui.picker`) is a page of the panel that takes the tree's place. Its header, section titles and
  hints are buffer lines; a table maps the lines of its items to their index, and the cursor snaps to the nearest
  item line. It stays until `<CR>` or `q`. While it shows, the diff window shows a summary of the base under the
  cursor in the view's place (`layout.base_summary`), read from git calls on that base alone (`git.resolve_base` or
  `git.parent_of`, `git.messages_since` or `git.messages`, `git.stats` against the worktree), never file contents,
  once per item until a refresh. A refresh and the annotations window leave the summary in
  place; `<CR>` or `q` gives the window the view back with its options.
- Against a base the review's tree lists the changes from `git.base_changes` (`git diff -M --name-status` against the
  resolved sha plus the untracked files of the status read the poll already made), one diff per file, without
  staging icons. Stage, unstage, discard and ignore refuse there, in the tree and in the diff. Working changes lists
  each path once, its staging state as an icon.
- The staged filter (`Review.only`, `'staged'` or nil, `gs` in the tree) narrows working changes to the files with staged
  changes. `Review:load` filters only the items it gives `tree.build`; `Review.changes` stays whole, since the preview
  reads a partly staged path's unstaged side from it (`Preview:new_follows`, `Preview:worktree_line`). The filtered file
  keeps the icon of the path's whole state, so a partly staged file stays `◐` and lists its staged change alone, also in
  all-files mode. Stage and unstage act on every change of a row's path, the sides the view hides included, so `<Space>`
  and `s` on a `◐` row stage the rest; discard and ignore act on what the row lists and refuse a staged change. It lasts
  while the review is open, is never stored, and ends with a base: picking one, or a checkout that loads a stored one.
  Against a base the filter sets the base aside (`Review.base_aside`) and `gs` again brings it back; the stored base
  stays. `iter.review({ staged = true })`, `iter://review#staged` and `iter_review` with `staged` open the review
  filtered. With nothing staged the tree is empty, as with no changes, and `gs` lists all again. An annotation of a
  file the filter leaves out is a file outside the changes. The header's name stays and the line counts go when the line
  doesn't fit.
- The commit message (`iter.ui.message`) is an editable buffer in a window above the diff, across both panes of the split
  layout. The launcher of the Rex module keeps the agent's text in the store (`store.set_message`) with the sha HEAD had and the
  agent's block, and only a review aimed at that block shows it,
  so an open or hidden review picks it up on its next refresh and a commit since outdates it. `Review:follow_message`
  shows it in the staged filter alone; `gs` hides it with the user's edit, and another message replaces both. The edit
  lives in the buffer, never in the store. `H` hands it back in a `gitcommit` fence, after an approval and after
  feedback alike; a message left alone or emptied is not in the hand back.
- The commits tab (`iter.ui.commits`) is a tab of its own (`iter.ui.tab`, shared with the review) with the panel at
  its left edge and a main window beside it; it has no annotations window. The panel shows two pages. The list shows
  the last 100 commits as sha and subject; the main window shows a summary of the commit under the cursor or of a
  visual selection, read from two git calls (`git.messages`, `git.stats`) and drawn by `layout.commit_summary`, so
  moving through the list never reads file contents. `<CR>` shows the files page in the list's place: the files of
  the commit, or of the selection from the oldest's first parent to the newest, as changes of side `commit`
  (`git.commit_changes`) in a tree (`iter.ui.review_tree`) with each file's line count (`layout.line_count`), the
  main window showing the selected file alone with both versions from commits (`git.file_diff`). The diff loads no
  annotations or reviewed marks and has no staging. `q` goes back to the list, and there closes the tab. A file opened in either window with `:edit` opens in the tab the commits came from and the page, summary or diff comes back. `r` opens
  the review with a `commit` base on the oldest selected or opened commit, so the review's new side stays the
  worktree.
- Diff flow: git's unified diff → `iter.diff.parser` (hunks) → `iter.diff.model` (rows: header, hunk, context, del,
  add, gap, each with old and new line numbers) → `iter.diff.view` (buffer lines and extmarks). Hunks always come from
  git's diff ([ADR 4](adr/0004-iter-renders-diffs-from-gits-hunks.md), `tests/test_diff_patch.lua`). The full old and
  new file contents are fetched for syntax and context; when they don't match the diff text (filters, CRLF), only the
  hunk text is used.
- A view renders a document (`iter.diff.document`): sections in order, one per file diff, and for each buffer line
  its section and model row (none on the blank line between two files). One file is a document of one section; the
  review shows a path as one section per change, Unstaged then Staged, and its all-files mode is every path's sections
  in tree order. Callers map lines with `at()` and
  `line_of()`, and a selection to model rows with `rows_in()`, never with offsets.
- The split layout (side by side) is a document whose lines carry a model row per side. `model.pairs` pairs the del
  and add rows of each change group (linematch, one by one above 60 lines); a pair shares a line, an unpaired del or
  add faces a filler row (`kind = 'filler'`), every other row shows on both sides. Word emphasis uses the same pairs.
  The view keeps its own window for the new side and opens the old side's pane left of it, with `scrollbind` and
  `cursorbind`; both have the same lines, and an annotation's `virt_lines` on one side get blank `virt_lines` of the
  same height on the other. Moves the code makes go through `View:sync()`, since the binds follow only the current
  window.
- A document lists its changes (`doc.changes`): each run of deleted and added rows, with its section, the lines of
  each side and the line above it on each side. `]c`, `[c` and the ribbons read that list, and `document.span` decides
  where a change is and where a jump stops: its first line of either side. A file's header counts the changes of its
  section (`section.change_count`, each change's `nth`): `3/4 · ` before the line counts with the cursor on the third
  of four, as `span` sees it from the cursor's pane, `4 · ` elsewhere, nothing in a file without changes or a
  collapsed one. Where the header's stats don't fit with the count at its widest, `4/4 · `, the count goes first, so
  it shows on and off a change alike. Its header is drawn again only when the change under the cursor is another one
  (`View:count_cursor`, on `CursorMoved` and at the end of `View:sync()`). `document.build` can pack a split: each side
  of a hunk's body moves up on its own and the fillers collect at the hunk's end. Then a change spans the lines of one
  side, or that side's line above it where it has none, and `line_of()` takes a side, since a context row sits on a
  different line per side. The view builds its documents packed where the split shows ribbons, and unpacked
  everywhere else ([ADR 15](adr/0015-with-ribbons-each-side-keeps-its-own-height.md), `tests/test_ui_ribbons.lua`).
  In a packed document every lookup takes the side of its pane: the active change, its tint and rail, the restored
  cursor line, annotations and staging. There a visual selection stages the del and add rows of its pane's side and
  the rows they pair with; unpacked, it stages the rows on both sides of its lines. `s` on a filler stages the hunk of
  the row facing it, and a rebuild with the cursor or the top line on a filler restores it by the row facing it.
- In a terminal that answers the graphics probe the split draws ribbons between its sides, with no option
  ([ADR 6](adr/0006-split-ribbons-depend-on-a-graphics-probe.md), `tests/test_graphics.lua`): `iter.diff.ribbons` for
  shapes and pixels, `iter.diff.gutter` for one view's on screen, rules in `tests/visual_contract.md`. The document is
  packed, so staging and annotations take the side of their pane, and the binds stay as without ribbons. The old
  side's `statuscolumn` is empty. The new side's holds both sides' numbers and signs with the gutter between them, in
  every branch of it: `old number ␣ sign`, 5 blank cells, `sign ␣ new number ␣`. Its old half reads the old pane's row
  on the same line, since both panes have the same lines. Only a change in its own window redraws a `statuscolumn`, so
  `View:draw_gutter` sets the new side's option again when the active change or the old side's cursor line moves.
  That rail is `2 × digits + 10` cells, so `View:render` evens the panes again when the digits change, and
  `View:even_widths` leaves both sides the same text width. Two non-focusable floats (`relative = 'win'` on the new
  side's window, `zindex` 1, `scrollbind` and `cursorbind` off) cover the gutter at `col = digits + 2` and the
  separator at `col = -1`. A window-local `fillchars` blanks the old side's separator (`vert`) and the new side's end
  of the buffer (`eob`), which would show between the numbers. Each goes on top of the window's value, local or
  global, read item by item, since an item's character can be a comma. When the ribbons go, or the view leaves the
  new side's window, the window gets its local value back. The cover paints each row in the old side's row colour,
  its cursor line in `CursorLine`. Both floats open and close with the old side's pane, and every window count that
  matters skips floats or sees them go with that pane. A mouse click on an old number lands in the new side's window.
  Where a change has no lines on one side, that side's origin row carries a thin line along its bottom edge, all of it
  in whole pixels sized from the cell: the band's thin point, a line band in the cover, and an image a row high in
  `IterDiffAddLine` or `IterDiffDeleteLine` across that side's text and its rail half (`Gutter:draw_lines`). That image
  is placed relative to the canvas over the gutter, under the text, once per run of cells no other float covers, and
  measured from the canvas's first cell on screen. Sending the canvas again deletes it, so it follows every canvas
  send ([ADR 16](adr/0016-a-thin-line-drawn-in-pixels-marks-where-one-side-has-no-lines.md),
  `tests/test_ui_ribbons.lua`). It shows only where the probe finds relative placements. The `Gutter` finds those rows
  in `set_document`, so they depend on the document alone, and places the lines again on `WinNew`, `WinClosed` and a
  float's `WinResized`, after a redraw, since a float placed by a window or the cursor has its position only then.
  Both floats take the background of the new side's rail (`Gutter.rail_background`), read inside that
  window: once the current window has been drawn, `nvim_get_hl` reads a group through its `winhighlight`. A
  `WinEnter` gives them that background again, as `NormalNC` follows the focus, and sends no image. Scheduled after
  it, `View:follow_cursorline` gives the cover the old side's `cursorline` again, for a config that switches it with
  the focus.
- `iter.graphics` knows the terminal and has no idea of diffs: `iter.graphics` the probe (a graphics query, a placement
  whose parent doesn't exist, which tells relative placements (`graphics.relative`), and a device
  attributes sentinel, never a terminal's name; off in tmux, without a terminal UI or true colour) and the cell size,
  `protocol` the escape sequences, `surface` pixels in memory, `canvas` a float showing them. The answer can change
  after a split opened, also when a terminal rejects an image late; every split view then shows its document again.
- A binary file whose version is an image shows it, where the probe answers, as image rows (`kind = 'image'`,
  `tests/test_ui_images.lua`): per side a label row and one row per cell row of the image, which
  `model.fit_images` sets from the cells the view has room for (`graphics.fit`: its own size, shrunk to the side's
  text width and the window's height, aspect kept). The view fits them on every show and again when a resize changes
  the cells. The split pairs the old side's rows with the new side's and blanks the labels. `iter.diff.images` reads
  the bytes once per file through `git.file_bytes`, gets a PNG file for every other format from
  `iter.graphics.convert`, sends each image as PNG (`protocol.transmit_png`, an id from `graphics.take_id`) and
  overlays its placeholders on the image rows, so it scrolls and clips with the buffer. Without images the file is its
  header row alone.
- A patch of selected lines (`patch.lines`) writes each change group in pair order, the split layout's: a deleted
  line next to the added line it pairs with, so a staged or unstaged line goes next to its partner, which stays unless the selection takes it too.
- A document of several files decorates per viewport: syntax, word emphasis and annotation `virt_lines` for the lines
  in view and two screens around them, again on `WinScrolled`; row highlights, headers and annotation positions cover
  the whole document. A read of all files keeps a file's rows, and so its parse, while its blob ids and worktree stat
  (`git.diff_ids`) stay the same.
- The diff buffer holds plain code. Row kinds show through line highlights and line numbers through a `statuscolumn`
  that reads the model ([ADR 4](adr/0004-iter-renders-diffs-from-gits-hunks.md), `tests/test_diff_view.lua`).
- A change row's tint covers 'cursorline', so with 'cursorline' on, a decoration provider draws the row under each
  pane's cursor in `IterDiffAddCursor` or `IterDiffDeleteCursor` at redraw, and the `statuscolumn` its rail. A filler row's
  hatching combines with the cursor line.
- Syntax comes from a treesitter string parser per file version, cached per blob, with captures only for the rows
  shown. Word emphasis pairs changed lines with `vim.text.diff` and skips lines that mostly changed.
- Hidden context is gap rows in the model that expand in batches, not folds.
- A collapsed file (reviewed, in all-files mode) is a document section of its header row alone, in both layouts,
  not a fold. Its annotations are placed hidden on the header, so the header still counts them.
- A conflicted file (code `U`) is a section of its header row alone, which says `conflicted`; iter reads no combined
  diffs.
- The renderer is pure Lua, and a binary dependency comes in only after Nik decides for it
  ([ADR 4](adr/0004-iter-renders-diffs-from-gits-hunks.md)). The image converters `magick` and `sips` are optional
  and run in the background ([ADR 14](adr/0014-image-preview-converts-through-magick-or-sips.md)).
- `Iter*` highlight groups derive from the colorscheme on every `ColorScheme` event.
- Annotations are `virt_lines` extmarks: line and range annotations under their last row, deleted-line annotations on
  the del row, file annotations on the header row.
- Annotations anchor to their text ([ADR 3](adr/0003-annotations-anchor-to-text.md), `tests/test_anchor.lua`).
  Anchors resolve with one function: an exact block match at the stored lines first, then the match nearest to them.
  A passage anchor (`quote` set, from a charwise `v` selection) also stores `start_col` and `end_col` (0-based bytes,
  the end exclusive) and up to 40 bytes of text `before` and `after` the quote. It resolves by the quote, as plain text
  on the word edges it had when stored: at the stored position when the context there is intact, else at the
  occurrence whose surroundings match best. Two equally good occurrences, or several with no matching context, make it
  outdated; one occurrence follows. An anchor without context takes the nearest occurrence. Resolving returns the
  columns, and `follow` refreshes the context. People and agents see columns as 1-based characters, not bytes.
- Annotated text is tinted with `IterAnnotationText`, from the lines `list.line_of` locates: the column range of a
  passage, every line of a line or range annotation whole to the window's edge (`line_hl_group`, empty lines and wrapped rows included), nothing for outdated, file and review annotations. The
  buffer marks and the diff view draw it at a priority under syntax and the visual selection. The colour is the
  `@function` foreground blended into `Normal`.
  The new side follows the worktree file, the old side its `base`: `HEAD`, `index`, or the full sha of the commit or
  tree a base resolved to. A sha-based old-side annotation shows in a base diff view while the view's resolved base is
  that sha, and stays in the sidebar and the export, read from its own commit. Its labels
  name that commit by its short sha (`anchor.short_base`): `old a1b2c3d` in the sidebar,
  `(old side, a1b2c3d)` in the export; an old side on `HEAD` or `index` reads `old` and `(old side)`.
- Outdated has one rule, `iter.annotations.list.line_of` ([ADR 3](adr/0003-annotations-anchor-to-text.md),
  `tests/test_annotations_list.lua`): an annotation with text is outdated when the content of the
  version it follows lacks that text; the worktree's content is the loaded buffer's, else the file's. The Annotations
  column, the export, the diff view marks and the buffer marks all decide through it. Only without that content (or
  without text) does the stored `outdated` flag answer; it is a cache that `anchor.follow` updates when a written
  buffer moves or loses the text. A diff view places an annotation where its own version has the text, without
  persisting; a staged view whose index still has text the worktree lost places it there, outdated.
- Review state lives per branch in Neovim's data directory, shared by linked worktrees
  ([ADR 5](adr/0005-review-state-lives-per-branch-in-the-data-directory.md), `tests/test_store.lua`):
  `stdpath('data')/iter/<main worktree basename>-<first 8 hex of sha256 of git-common-dir>/<branch>.json`. The branch name has `%` and `/` percent-encoded; a detached HEAD uses `HEAD.json`. Writes
  go through a temp file renamed into place, after re-reading and merging by annotation id, all under a lock file next
  to the store (`<branch>.json.lock`, created exclusively, holding a token of its instance). A held lock is waited for
  briefly with backoff; one older than the stale timeout (`LOCK_STALE_MS`) belongs to a dead instance and is taken over,
  once per write. While another instance holds it, the change stays in this instance (`store.cached` shows it), a
  warning says so, and the next write of that file saves it first. Leaving Neovim waits for the lock up to the stale
  timeout and takes it over then; a change it still can't save is reported as lost. The review and the buffer
  marks read through one cache per root (`store.cached`), read again when the file's stat or HEAD changes.
- A draft in the annotation float saves only on the branch it opened on; on another branch saving warns and keeps the
  draft ([ADR 5](adr/0005-review-state-lives-per-branch-in-the-data-directory.md), `tests/test_ui_editor.lua`).
- The store file also holds the branch's `base` (a base spec), the base the review opens with. A `base` or
  `reviewed_by_base` entry iter can't read is dropped on read without setting the file aside, so the annotations stay.
  Switching branches switches to that branch's stored base. Annotations are shared across bases.
- Reviewed: reviewed when the stored `git hash-object` of the worktree file equals the current one, changed when it
  differs, unreviewed without a record. Staging doesn't change it. A mark belongs to the base it was made against:
  working changes use `reviewed`, a base uses `reviewed_by_base[key]` with the key `branch:<ref>`, `commit:<sha>` or `rev:<sha>`
  (`reviewed.base_key`). Empty buckets are pruned. In the staged view a mark belongs to the staged version: `r` records
  the index's blob id (`git.staged_blobs`, read on every load and never cached with the worktree hashes, `deleted` for a
  staged deletion) in the same bucket, and a record at that id or at the worktree hash reads reviewed. `r` keeps a record
  at the worktree hash. A partly staged file marked in the staged view reads `↻` in the full view; a fully staged file
  reads `✓` in both. A symlink's hash is the one of its target's path, as git stores it. `r` on a file that
  reads `✓` clears its mark and keeps the selection; on any other file, `↻` included, it marks and moves on
  (`Review:toggle_reviewed`). On a directory row, `r` marks
  every file below it that the view lists. If the directory shows `✓`, `r` clears those marks and keeps the cursor
  on the directory. In a visual selection, `r` marks the selected files. Each action takes one store write. When
  marking files, iter names the ones git can't hash, such as a submodule. If the selection extends from a directory
  into its contents, only the selected rows count. Marking files reviewed closes every directory above them whose
  files are all reviewed
  (`Tree:collapse_done`); a directory whose files are all reviewed shows `✓` before its chevron, and a collapsed
  directory shows the rolled-up annotation and line counts on the right. In the review, `git.dir_statuses` checks
  both sides for unchanged files too. A directory present only on the new side shows `A` after the chevron.
  One present only on the old side shows `D`. With the mark column a level indents 4 cells instead of 2, so a row's
  mark starts under its directory's name (`tests/test_tree.lua`). A mark reads the store again and nothing else
  (`Review:refresh_marks`).
- Discard restores the worktree from the index and never changes the index or ignored files; the Staged column has no discard
  ([ADR 9](adr/0009-discard-restores-from-the-index.md), `tests/test_ui_drawer.lua`).
- The ribbons' floats sit under every other float at `zindex` 1. The drawer float sits at the bottom of its pane (`relative = 'win'`, `anchor = 'SW'`) at `drawer.zindex`; the help
  float uses `drawer.zindex + 10`, the annotation float `+ 20`. Every float follows editor and window resizes through
  `iter.ui.float`: the drawer through `float.open`, the help and annotation floats through `float.follow_resize`.
- The review tab is three splits: the panel (`iter.ui.panel`), a full-height window at the tab's left edge,
  with `winfixwidth` and a local `scrolloff` of 0, so a page that fits stays in place, that shows one page at a time and draws `▸` on the cursor line; the diff
  window; and the annotation sidebar. The panel's pages own their buffers: the tree (`iter.ui.review_tree`, named
  `iter://review`) and the base list (`iter://review#base`). Closing the panel or the diff window closes the review; a file opened in the
  panel or the diff with `:edit` opens in the tab the review came from and the page or the diff comes back.
- A tree page gives the panel its width (`review_tree`'s `columns`), in the review, the status sidebar and the commits
  tab's files page. A number in `review.tree_width` is fixed. Under `'auto'` it is what `tree.width` measures, every name
  whole, closed directories included, a rename's old path left out: at least `review.tree_min_width`, at most `review.tree_max_width` (the minimum wins) or half the
  editor (`panel.bounded` holds both, and the half wins), and under `diff.layout = 'auto'` no more than leaves the diff
  the split layout it has at the least. The commits list has no names to fit and takes the least (`least_columns`).
- The trees' line counts come from `git.working_stats`, `git.staged_stats` (the index against `HEAD`) in the staged
  filter, or `git.stats` for a commit's files. An untracked file above
  10 MB has no count, since counting reads it whole on the main thread. The review's header sums the tree's counts;
  when the line doesn't fit, the comparison's name leaves it, since the title above names it too.
  `review_tree.counts_shown`
  holds whether they show, for the session, starting from `review.tree_counts`.
- `Panel:fit` applies a width. It runs in full at open, on a base change, when a commit's files or the list take over the
  panel, and when the review's annotations reopen. A refresh that changed something only grows the width, so the diff
  stays put; a change of the editor's columns, also one missed in another tab (`TabEnter`), fits in full. A width iter
  didn't set is the user's (`Panel.held`, a `WinResized` that finds the window differing from `panel.columns`). It stays
  until the panel closes and across editor resizes returns as far as half the editor allows.
- A panel row starts `padding_left` cells in and ends `padding_right` cells before the window's right edge, both from the user's `panel` options through `panel.padding()`: tree rows, headers, the progress row, hints, picker items and commit rows. A header line too long for that fades out through `tree.fade`.
- Tree rows never shorten a name with `…`. What doesn't fit fades out (`IterTreeFade1` to `4`) before the row's right chunks or the margin, and the right chunks keep their cells.
- The review's tree comes from `iter.ui.tree`, pure functions from the changes to a directory tree, its visible rows and
  render lines: directories first, a chain of single directories on one row, a path's changes on one row. A closed
  directory is kept per review by path across refreshes and base changes. Tree order drives `=`, `]f` and `[f`, the
  statusline position, `r`'s next file and the annotations' file order; `]f` and `[f` walk closed directories and open
  them.
- In the status drawer (`iter.ui.drawer`, `status.style = 'drawer'`) the pane above shows the diff view in place of its buffer. The view saves the window-local
  options it changes and restores them on every exit path.
- The status sidebar (`iter.ui.status`, `status.style = 'sidebar'`, the default) shows the status in the panel at the tab's left
  edge, a tree page (`iter.ui.review_tree`, named `iter://status`) with the drawer's keys, and the diff of the file under
  the cursor in the window it opened from, with the review's keys for moving between changes, staging them
  (`iter.ui.hunk_actions`, shared with the review), opening the file, closing and help. At open it saves that window's buffer and view and the tab's
  `winrestcmd()`; closing gives the window its buffer and view back, the view restores the options, and the tab gets
  its sizes back while its windows are the ones it had. Its line counts come from one `git diff --numstat HEAD` per
  read. The Recent commits are lines of the tree page, after the rows and above the hints (`review_tree`'s `footer`),
  and the cursor stops on them; a commit under it shows its summary (`commits.summary`, `layout.commit_summary`) in
  the window in the diff's place, with the options `tab.show_summary` sets. The window is the user's again once
  another buffer takes it: `:edit` there closes the status and keeps the buffer, `:edit` of a file in the panel puts
  the tree back, closes the status and edits the file in the window, and a split of the window gets the user's buffer.
  The panel sets its window options as local values ([ADR 7](adr/0007-window-local-options-only.md),
  `tests/test_ui_status.lua`). A tab left with the panel alone gets a window with the buffer and view the status opened from before the panel closes.
- The status drawer's lines come from `iter.ui.layout`: pure functions from a list of column specs and the width to
  render lines, side by side at `drawer.breakpoint` and wider, stacked below it; `h` and `l` step between the
  columns. The drawer and the review share the diff preview (`iter.ui.preview`: the view, the file it shows, all-files
  mode, and the diff layout and wrap chosen last, held for the session) and the file actions
  (`iter.ui.file_actions`: stage, unstage, discard and ignore on files of the changes). The commits tab's diff is a
  preview too, for its layout and wrap; it shows its files itself.
- Reviewed marks, annotation counts and the annotations window show only in the review.
- iter's buffers carry `iter://` addresses as names, without buffer numbers (`iter.uri`,
  [ADR 8](adr/0008-iter-uri-addresses.md), `tests/test_uri.lua`): `BufReadCmd` on
  `iter://*` routes a buffer `:edit` made to what its name addresses and wipes it, after giving its window the previous
  buffer back. Each of iter's buffers is registered with the windows it belongs in and a redraw: `:edit` in one of
  them redraws it, and one shown in another window goes back to that window's previous buffer and routes too.
  iter's buffers stay unlisted, and a window is never handed one of them back. Addresses route only while the open
  drawer, review or commits tab is of the current directory's repository. `util.name_buf` wipes another buffer of the
  new name unless it is a loaded buffer of iter's own (then the name stays with it), and wipes the buffer of the old
  name that `nvim_buf_set_name` leaves behind. `SessionLoadPost` wipes `iter://` buffers that aren't iter's own; a
  window that shows the status sidebar's diff (its new side in the split layout) or summary keeps its place with an
  empty buffer, any other closes.
- iter's tabs, the review and the commits, carry their label in the tab variable `iter_label`; `iter.tabline` renders
  it for users who set 'tabline' to it. `iter.tabline` leaves the status sidebar out of the window count and, while it
  is the current window, labels the tab after the window it shows the diff in.
- The ahead and behind counts with the upstream's name, and the Recent commits section, show only in the status
  drawer and the status sidebar. They count against the upstream as last fetched; iter never fetches
  ([ADR 1](adr/0001-iter-reviews-and-hands-back.md)). A poll reads HEAD and the upstream with
  one `git rev-parse`, and reads the counts (`rev-list --left-right`) and the commits (`log`) again only when either
  moved. Commit ages are computed at render from the committer date.
- In the drawer, the Recent commits section is a second, non-focusable float (`IterFloat`'s strip) pinned between
  the file area and the key hint line inside the drawer's footprint; only the file columns scroll. The float owns the
  strip and closes it with itself.
- The status header keeps `HEAD <branch>` whole and sheds from the right when it doesn't fit: the summary shrinks to
  the total, then goes, then the upstream, then the arrows.
- The export and the sidebar list annotations through `iter.annotations.list`: in the review files in tree order,
  then other files by name, the review last; by line within a file, each resolved with `line_of`.
- The export and the approval are Markdown under a fixed heading, `## iter.nvim review: changes requested` or
  `## iter.nvim review: approved`, so an agent reads them as iter's and not as a chat message. Their first sentence is
  fixed too and names what was reviewed: `the working changes`, `the staged changes` in the staged filter, or against a
  base `the changes ` and the header's words, as `the changes since main (a1b2c3d)` or `the changes from a1b2c3d`. The
  base comes from the open review's base (`Review:since`), never from the stored one, and the filter from the open
  review's (`Review:filtered`); both are the same for the tree and the sidebar. `export.intro` and
  `export.approval` follow that sentence. An approval with files not marked reviewed ends in a note on the marks that
  asks the agent for nothing.
- The annotation sidebar (`iter.ui.sidebar`) is a vertical split at the tab's edge, one per tabpage. Every sidebar
  redraws through `refresh_annotations` and the store watcher.
- The review's annotations window is the sidebar with an `IterSidebarMode`: the review's file order, `M` on its files,
  previews in the diff on cursor moves, `<CR>` into the diff, `<C-j>` to the tree, `q` closing the review. From
  `annotate.review_breakpoint` tab columns (`vim.o.columns`) it sits at the tab's right edge whatever `annotate.side`
  says, below that under the tree in the panel's column, with `winfixheight`. There `Review:fit_annotations` sizes it
  to its lines, the button included (`Sidebar.natural`), when it opens and when its lines or the column's height change, so
  a height the user sets stays until then: at least a third of the column (and 5 rows), at most half, so the tree keeps the other half. The hand back button sits at the bottom of the open annotations window, else of the tree, and
  is its label's row alone when the window has no room for three rows.
  `Review:place_annotations` moves it on `VimResized` and `TabEnter` and carries the selected annotation across. A
  window the user closes stays closed until `:Iter annotate` or `iter.annotations()`. `:edit` of an `iter://` address
  in a sidebar runs from the window the sidebar reads beside.
- An annotation of a file the review doesn't list previews that file at `HEAD` (the worktree file when `HEAD` lacks
  it) as a `commit`-side document of context rows, read-only: staging, annotating and reviewed marks refuse there.
- `iter.annotations.statuscolumn` backs `require('iter').statuscolumn()`: a wrapped row of an annotated line draws the
  sign's bar in the sign column. It reads the sign extmarks of the buffer marks once per render and text change, never
  the store per row. iter never sets the global 'statuscolumn'; its own windows set a window-local one
  ([ADR 7](adr/0007-window-local-options-only.md)).
- Every list of annotations yanks one with `y` and all with `Y`, then clears what was copied as `export.clear` says:
  ask, always or never. Feedback `H` copies or sends follows the same option. On a file row `y` yanks that file's
  annotations.

## Rex

- Where nothing else is decided, the Rex hand back does what plannotator-tui does
  ([ADR 11](adr/0011-plannotator-tui-is-the-reference-for-the-rex-hand-back.md)).
- iter's Rex module stays thin: it defines `iter_review`, binds no keys, and Neovim does the work
  ([ADR 12](adr/0012-the-rex-connection-is-a-thin-rex-module.md)).
- `iter_review` in a tab or a split by default reuses a Neovim open in the agent's Rex session and repository before it
  opens a new one ([ADR 13](adr/0013-a-review-for-an-agent-reuses-an-open-neovim.md)). A popup reuses none: with toggle,
  the key finds the `iter` popup of the pane's tab by its label and hides it or brings it back, as any Rex popup toggles.
  The label names a `path` and `staged`, so each has a popup of its own. `path` changes the folder reviewed, never the
  pane the hand back goes to.
- Every outside call of the Rex code goes through `iter.rex.cli`: `rex`, `pgrep`, the lookup of Neovim's sockets and
  `nvim --server`. Nothing else in `lua/iter/rex/` starts a process or globs; git goes through `iter.git`. Tests replace
  that module in the child Neovim, and `tests/minimal_init.lua` hides Rex's pane variables and `REX_CONFIG` and puts the
  failing stub `tests/bin/rex` first on `PATH`, so a run inside Rex never pastes into a live agent's pane or writes
  into Rex's config.
- A review takes its target (`iter.rex.take`) when it opens and drops it when it closes; `H` sends to that agent only.
  A review in a Rex popup minimizes it (`iter.rex.hide`) after it sends feedback.
  `iter.rex.send` empties the agent's input with key presses before it pastes, after the check that the agent isn't
  blocked. Claude Code drops control bytes that arrive in one write, so the keys go through `rex send-key`.
  Without a target, or when `iter.rex.send` answers `gone` (the target's agent no longer runs in its block, or no process
  was recorded for it), `H` offers the agents of the current Rex session in `iter.ui.agent_picker`; the agent picked
  inherits the target's `owned`, or without a target `iter.rex.owned`. Other refusals copy with the reason.
- The module's source is `lua/iter/rex/module_template.lua`, and its `M.version` goes up whenever it changes, so health
  and the review can tell an outdated module. Its work is `lua/iter/rex/launch.lua`, run under `nvim --clean -l` with a
  bare environment: `rex`, the temp folder and the user come from the module, which `:Iter rex install` fills in, and
  `pgrep` and `env` are named by their paths.
- A Neovim counts for reuse only when `iter.rex.open` answers `ok`; the launcher asks one Neovim at a time, so only one
  opens the review.

## Project shape

- Keep the public `iter` entrypoints thin and move behavior into focused modules.
- `iter.diff.view` and `iter.git` read no config; their callers pass the options in (the view's `keys`,
  `expand_step`, `syntax_max_lines`, `word_diff` and `icon`, the `diff.args` of every `git.file_diff` and
  `git.file_diff_bytes`) ([ADR 4](adr/0004-iter-renders-diffs-from-gits-hunks.md), `tests/test_diff_view.lua`,
  `tests/test_git.lua`).
- Config types live in `lua/iter/config/types.lua`; `lua/iter/config/defaults.lua` holds only values.
- Separate data collection, formatting, and UI rendering. A good default flow is: Git/process output -> parsed data -> renderable lines -> buffer/window updates.
- Prefer small single-purpose modules over catch-all utility files.
- Model stateful UI pieces as table-based objects with `__index`; keep pure transforms and parsers as local helper functions or stateless modules.

## Lua style

- Follow the repo's Stylua rules: 4 spaces, 80-column width, Unix line endings, always-parenthesized calls, and a preference for single quotes.
- Use LuaLS annotations for non-trivial modules and APIs: `---@class`, `---@field`, `---@alias`, `---@param`, and `---@return`.
- Default to `local` functions and locals; only export what is part of a module API.
- Prefer early returns and explicit `nil` handling over deeply nested conditionals.
- Validate option tables and constructor inputs with `vim.validate`.

## Neovim API usage

- Prefer the Lua Neovim API (`vim.api`, `vim.fn`, `vim.system`) over stringly Vimscript-style code when a Lua API exists.
- Centralize shell/process interactions instead of spawning ad hoc commands from multiple places. Git access should go through shared helpers.
- Keep render steps side-effect free until the final buffer/window apply step.
- Reuse existing editor highlight groups first, then provide sensible fallback colors.

## Good practices

- Keep parsing and formatting logic deterministic and easy to inspect from plain strings/tables.
- `iter.log` writes plugin-internal diagnostics to the log file and never shows them. User notices go through
  `iter.util`: `util.warn` for something the user can act on (an action that doesn't apply where it was asked, or a
  state iter worked around), `util.error` for a failure of what the user asked (a git command, a read or a write).
  Both prefix `[iter] `, pass the title `iter` and write the notice to the log too. Nothing calls `vim.notify` or
  `vim.print` directly; health checks report through `vim.health`.
- Preserve compatibility assumptions already present in the project: Neovim 0.12+ and a working `git` executable.
- Run lints before committing: `just lint`. It checks at LuaLS's Hint level, the editor's, and reports zero problems.
- Run the test suite before submitting changes: `just test`. See README for details.
- For UI or git-status changes, validate against realistic repository states such as modified, untracked, renamed, and conflicted files when relevant.
- When creating commits, match the existing conventional-commit style seen in history (`feat:`, `fix:`, `refactor:`, `style:`, `chore:`).
