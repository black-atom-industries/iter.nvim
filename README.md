<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/banner-dark.svg">
  <img alt="iter.nvim: review, annotate, hand back, repeat" src="docs/assets/banner-light.svg">
</picture>

# iter.nvim

Iterate on code changes in Neovim: review, annotate, hand back, repeat.

Whether the changes are yours or an agent's, iter is the review half of the
loop:

1. Read the diff.
2. Stage what is ready, annotate what is not.
3. Copy the annotations out as a prompt.
4. When the code changes again, see what is new since your last pass.

iter does not commit, push or pull, and it does not talk to a host ([ADR 1](docs/adr/0001-iter-reviews-and-hands-back.md)). Keep a Git plugin such as [mini.git](https://github.com/nvim-mini/mini-git) for that.

![The review tab: moving through the file tree previews each diff, a annotates a line, r marks the file reviewed and moves on, b lists the bases and previews each one](docs/assets/review.webp)

## Contents

- [Install](#install)
  - [With Rex](#with-rex)
- [Quick start](#quick-start)
- [The loop](#the-loop)
  - [See what changed](#see-what-changed)
  - [Review](#review)
    - [Review a branch or a pull request](#review-a-branch-or-a-pull-request)
  - [Annotate](#annotate)
  - [Hand back](#hand-back)
    - [Hand back in Rex](#hand-back-in-rex)
    - [Open a review from Rex](#open-a-review-from-rex)
- [Launch from the shell](#launch-from-the-shell)
- [Annotations outside iter](#annotations-outside-iter)
- [Reference](#reference)
  - [Status](#status)
  - [Review tab](#review-tab)
  - [Commits tab](#commits-tab)
  - [Annotation sidebar](#annotation-sidebar)
  - [Keys](#keys)
  - [Configuration](#configuration)
  - [Lua API](#lua-api)
  - [Addresses](#addresses)
  - [Tab label](#tab-label)
  - [Events](#events)
  - [Highlight groups](#highlight-groups)
  - [Ribbons](#ribbons)
  - [Files](#files)
- [Development](#development)
- [Credits](#credits)

## Install

iter needs Neovim 0.12 or newer and `git` on `PATH`. `:checkhealth iter`
checks both, and reports Rex and iter's Rex module.

With `vim.pack`:

```lua
vim.pack.add({
    {
        src = 'https://github.com/black-atom-industries/iter.nvim',
        version = vim.version.range('*'), -- stable version
        -- version = 'nightly',
    },
})

require('iter').setup()
```

With lazy.nvim:

```lua
{
    'black-atom-industries/iter.nvim',
    lazy = false,
    opts = {},
}
```

Call `setup()` at startup, as both setups do. It draws annotations in normal
file buffers and lets Neovim open iter's [addresses](#addresses) from the
shell, so a plugin manager must not delay it until the first `:Iter`.

### With Rex

[Hand back in Rex](#hand-back-in-rex) works without setup.
[Open a review from Rex](#open-a-review-from-rex) needs iter's Rex module:

1. In a Neovim in a Rex pane, run `:Iter rex install`. It writes the module to
   `iter/review.lua` beside Rex's `init.lua`: `$REX_CONFIG`, else
   `rex/init.lua` in `$XDG_CONFIG_HOME` or `~/.config`.
2. Load the module in Rex's `init.lua` and bind a key. The module binds none:

   ```lua
   require('iter.review').setup({ placement = 'popup', toggle = true })
   rex.bind('cmd+r', 'iter_review')
   ```

3. Run `rex config reload`.

The module holds the paths to this `nvim`, `rex` and iter, since Rex runs
actions with a bare environment. Run `:Iter rex install` again after you update
iter. `:checkhealth iter` and the review say when the module is outdated.

To let an agent ask for a review itself, install the
[`review-with-iter`](skills/review-with-iter/SKILL.md) skill with
`npx skills add black-atom-industries/iter.nvim`.

## Quick start

```vim
:Iter             " open or close the status
:Iter status      " the same
:Iter review      " open the review tab, or switch to it
:Iter review main " open it against a branch or another ref
:Iter commits     " browse the recent commits and their diffs
:Iter annotate    " open or close the annotation sidebar; in the review, focus its annotations
:Iter rex install " write iter's Rex module, see Install › With Rex
```

`?` lists the keys of the view you are in.

## The loop

### See what changed

1. `:Iter` opens the status, a sidebar at the left edge of the current tab.
2. Move through the files. The window beside it shows the diff of the file
   under the cursor.
3. `<Space>` toggles a file or directory between staged and unstaged. `s`, `u`
   and `d` stage, unstage and discard whole files. `I` adds an untracked path to
   `.gitignore`.
4. `r` opens the review.

The status shows:

- the changed files as a tree: `●` staged, `◐` partly staged, `○` unstaged
- the branch, and how far it is ahead (`↑`) and behind (`↓`) its upstream
- the last commits, pinned under the files

![The status sidebar: moving through the file tree shows each diff in the window beside it, a partly staged file shows its unstaged and staged changes, s stages a file, a recent commit shows its summary, ? lists the keys, and q gives the window back to the file](docs/assets/status.webp)

With `status = { style = 'drawer' }` the status is a float at the bottom of
the current window, Unstaged and Staged side by side.

### Review

The review tab has the changed files as a tree on the left, the diff in the
middle and the annotations on the right. iter draws the diff itself, with
treesitter syntax, the changed words emphasized, old and new line numbers, and
hidden context that `<CR>` expands.

1. Read the file. `=` shows every file in one scroll, `|` shows old and new
   side by side. The review, the status and the commits tab keep the layout
   you picked last for the Neovim session, or follow the window width with
   [`diff.layout = 'auto'`](#configuration).
2. Stage as you go: `s` and `u` take the hunk under the cursor, or in visual
   mode only the selected lines, applied like `git add -p`. `<Space>` does
   whichever fits the section the cursor is in.
3. `r` marks the file reviewed and moves on to the next file you haven't
   reviewed. On a reviewed file it just moves on. `R` removes the mark.

A reviewed file that changes again turns `↻`, so the next pass shows what
moved. In all-files mode a reviewed file collapses to its header.

#### Review a branch or a pull request

The review can compare the files on disk with a base instead of the index, so
work that is already committed shows up too. To review a pull request, check
out its branch (a worktree per pull request works well), then:

- `b` in the file tree picks the base: working changes, the parent branch,
  another branch, or a recent commit. The diff window previews the base under
  the cursor.
- `:Iter review main` opens the review against `main` directly.

Against a base, staging does not apply, reviewed marks belong to that base,
and annotations are shared. iter remembers the base per branch. **Base** under
[Review tab](#review-tab) says what each base includes.

![All files: = shows every file, r collapses each reviewed file to its header and moves to the next, | shows the diff side by side, - and = switch back](docs/assets/layouts.webp)

### Annotate

- `a` annotates the line or the visual range, `A` the whole file.
- A charwise `v` selection annotates exactly the selected words (a passage);
  `V`, a block selection and a plain cursor annotate whole lines. A passage
  follows its words when the text around them changes. It turns outdated when
  the words are gone or can't be told apart (the same words twice, with
  nothing around them to say which one the note was on).
- In normal file buffers, `require('iter').annotate()` does the same (see
  [Annotations outside iter](#annotations-outside-iter)).
- Annotations follow their code when it moves and turn outdated when it is
  gone.

The review's annotations window lists every annotation in the tree's file
order. It opens with the first annotation and closes with the last;
`:Iter annotate` opens it without any. Moving onto a note shows it in the diff,
and `y` and `Y` copy one or all of them as feedback
([Annotation sidebar](#annotation-sidebar) lists the keys).

`:Iter annotate` lists every annotation of the repository in a sidebar beside
the text you are reading (see [Annotation sidebar](#annotation-sidebar)).

### Hand back

1. `H` in the review hands it back to the agent, from the tree, the diff or
   the annotations window. With annotations it copies them as feedback: an
   intro, then every annotation with its `file:line` and the code it is on. A
   passage names `file:line:col` and quotes only its words. Without
   annotations it copies an approval (`export.approval`) that names what was
   reviewed and how many files are not marked reviewed:

   ```text
   Code review completed, no changes requested.
   Reviewed since main (a1b2c3d). 2 of 7 files are not marked reviewed.
   ```

2. After feedback the review stays open and asks whether to clear what it
   copied or sent.
3. The agent works and the files change. The status and the review refresh on
   their own when the index, `HEAD` or the files change, and the next round
   starts.

The button at the bottom of the tree says what `H` does. While the review's
annotations window is open, the button sits at that window's bottom, and the
tree ends with its key hints. Where its window has no room for all three
rows, the button is its label's row alone, so it stays in view.

| `H` hands back                              | Colour | Label                | In Rex                                                                                                            |
| ------------------------------------------- | ------ | -------------------- | ----------------------------------------------------------------------------------------------------------------- |
| Feedback, with annotations                  | orange | `Copy feedback (3)`  | `Feedback (3)`                                                                                                    |
| An approval, without annotations            | green  | `Copy approval`      | `Approve`; with files not marked reviewed `Approve (2 unreviewed)`, or `Approve (12 left)` where that doesn't fit |
| Nothing, with no changes and no annotations | grey   | `Nothing to approve` | `Nothing to approve`                                                                                              |

#### Hand back in Rex

In a [Rex](https://www.superlogical.com/rex) pane, `H` pastes the feedback or
the approval into an agent's pane and presses Enter, so it arrives as the
agent's next message. The button shows the labels of the
[In Rex column](#hand-back).

- A review opened for an agent sends to that agent only.
- Without one, `H` opens a picker. Its first row copies to the clipboard, and
  the agents of the current Rex session follow: those in the review's tab
  first, then those working in the repository. Each row names the agent and
  its title, its folder, its state and where it runs, as
  `session › tab · block`. The agent picked last is preselected. Agents are
  the panes running Claude Code, Codex, Pi, omp, opencode or agy; a shell
  never shows. Without an agent in the session, `H` copies.
- iter sends nothing, copies the text instead and says why when the agent
  waits on a question or a permission, has not reported its state to Rex, or
  its pane runs another program now.
- After sending, a message names the agent, as in
  `Sent feedback to claude · Fix flaky upload test`.
- After an approval Rex shows the agent's pane and the review ends: a Neovim
  opened for the review quits with `:qa`, so unsaved buffers keep it open,
  and otherwise the review tab closes.

The hand back follows [plannotator-tui](https://github.com/plannotator/plannotator-tui)
([ADR 11](docs/adr/0011-plannotator-tui-is-the-reference-for-the-rex-hand-back.md)).

#### Open a review from Rex

The Rex action `iter_review` opens a review of the repository the pane works
in, aimed at that pane, so `H` hands it back there. A key runs it on an
agent's pane, or the agent runs it itself. [With Rex](#with-rex) sets it up.

`iter_review` first looks for a Neovim open in the pane's Rex session whose
folder is in the same repository; a worktree counts as a repository of its own.
The one in the pane's tab wins, then the first in Rex's order. Rex switches to
it and the review opens there. A Neovim that holds a review for another agent
answers busy and doesn't count. Neither does one that fails the call, such as
a Neovim without iter, or doesn't answer within two seconds
([ADR 13](docs/adr/0013-a-review-for-an-agent-reuses-an-open-neovim.md)).
Without one, a new Neovim opens in the pane's folder, and quits after an
approval to the agent it opened for. A pane that runs no agent, such as a
shell, gets a review without a target, where `H` offers the picker.

With `toggle`, the key hides the focused review popup. Pressed over the pane
again, it brings the popup back and opens the review there again, aimed at the
pane, also after the review was closed with `q`.

The options, in `setup` and for each key or `rex do` call:

| Option      | Values                        | Default | What it does                                                                         |
| ----------- | ----------------------------- | ------- | ------------------------------------------------------------------------------------ |
| `placement` | `'tab'`, `'split'`, `'popup'` | `'tab'` | Where a new Neovim opens: a tab of its own, a split beside the pane, a popup over it |
| `reuse`     | `true`, `false`               | `true`  | Review in a Neovim already open in the session and repository                        |
| `toggle`    | `true`, `false`               | `false` | With popups, the key hides the focused review popup and brings it back over its pane |
| `base`      | a branch or another ref       |         | What the review compares with, per key or call only, as `:Iter review main`          |

```lua
rex.bind('cmd+shift+r', 'iter_review', { placement = 'split', reuse = false })
```

An agent asks for a review from its own shell. `rex do` acts on the focused
block unless `-b` names one, so the agent passes its own:

```sh
rex do iter_review -b "$REX_BLOCK"
rex do iter_review -b "$REX_BLOCK" base=main reuse=false
```

The [`review-with-iter`](skills/review-with-iter/SKILL.md) skill teaches an
agent to do that: it runs `rex do iter_review` when its work is ready, ends its
turn, and reads your hand back as the verdict. [With Rex](#with-rex) installs
it.

## Launch from the shell

Neovim opens an [address](#addresses) like a file, so the review starts
straight from the repository:

```sh
nvim iter://review                # the review
nvim 'iter://review#all'          # in all-files mode
nvim 'iter://review#annotations'  # with its annotations focused
```

An alias makes it a command of its own:

```sh
alias review='nvim iter://review'
```

The review opens in a second tab. The first stays empty for the files you
open from the review, and `:qa` quits both.

## Annotations outside iter

Outside its own buffers, iter maps no keys except the draft toggle while a
draft is open ([ADR 7](docs/adr/0007-window-local-options-only.md)). To
annotate from any buffer of a file in the repository, map the API yourself:

```lua
local iter = require('iter')

-- The cursor line, or the visual selection
vim.keymap.set({ 'n', 'x' }, '<leader>aa', function()
    iter.annotate()
end, { desc = 'Annotate the line or selection' })

-- The whole file
vim.keymap.set('n', '<leader>af', function()
    iter.annotate({ scope = 'file' })
end, { desc = 'Annotate the file' })

-- The whole review
vim.keymap.set('n', '<leader>ar', function()
    iter.annotate({ scope = 'review' })
end, { desc = 'Annotate the review' })

-- Open the review with its annotations focused
vim.keymap.set('n', '<leader>al', iter.annotations, { desc = 'List the annotations' })

-- Open or close the annotation sidebar
vim.keymap.set('n', '<leader>as', iter.sidebar, { desc = 'Toggle the annotation sidebar' })

-- Copy the annotations as a prompt
vim.keymap.set('n', '<leader>ay', iter.yank, { desc = 'Yank the annotations' })

-- Remove every annotation of the repository, after a confirm
vim.keymap.set('n', '<leader>ax', iter.clear, { desc = 'Clear the annotations' })
```

- Line and range annotations show in the buffer: a sign on the line, the text
  below it, and the annotated lines tinted (`IterAnnotationText`) across the
  full window width, empty lines and wrapped rows included, so a range reads as
  one block.
- A passage tints only its words. Annotations that are outdated, or on a file
  or the review, are not tinted.
- File and review annotations show in the review, in the sidebar and in the
  export.

To step between the annotations of the current buffer, map
`next_annotation()` and `prev_annotation()` ([Lua API](#lua-api)):

```lua
vim.keymap.set('n', ']a', function()
    require('iter').next_annotation()
end, { desc = 'Next annotation' })

vim.keymap.set('n', '[a', function()
    require('iter').prev_annotation()
end, { desc = 'Previous annotation' })
```

iter's diff pane maps `]a` and `[a` itself.

A sign shows only on the first row of a wrapped line. To draw the bar on every
row of an annotated line, use iter's `statuscolumn()`. It shows what the
default columns show (fold column, signs, line number):

```lua
vim.o.statuscolumn = "%!v:lua.require'iter'.statuscolumn()"
```

## Reference

### Status

`:Iter` opens the status at the left edge of the current tab, sized like the
[review's file tree](#review-tab). A width set with `:vertical resize` stays
until the status closes. The current window shows the diff of the file under
the cursor. `q`, or `:Iter` again, closes the status and gives that window back
its buffer, options and view. `:Iter` in another tab moves the status there,
and in the commits tab opens it in the tab the commits came from.
`iter.open_status()` opens or focuses it and never closes it.

**Header.** `HEAD <branch>  ↑n ↓m  <upstream>`, and below it the number of
files with how many are staged and partly staged:
`4 files · 1 staged · 1 partly`.

- The arrows count against the upstream as last fetched (iter never fetches)
  and show only when not 0.
- A detached HEAD reads `(detached)`.

**Rows.** The changed files as a tree, as in the review: ● staged, ◐ partly
staged, ○ unstaged, then the git letter, the name, and the lines changed
against `HEAD` at the right. A partly staged file is one row, and its diff
shows the unstaged and the staged section.

- `s` on a ◐ file stages the rest, `u` unstages all of it. On a directory `s`
  and `u` act on every file below it; `d` and `I` work on files only.
- `I` on an untracked file appends its path to the `.gitignore` at the
  repository root, after a confirm. The path is anchored and its glob
  characters escaped: `untracked.txt` becomes `/untracked.txt`.
- `<CR>` on a file opens it in the window and closes the status; on a
  directory it closes or opens the directory, as `h` and `l` do.
- `r` closes the status and opens the review on the file.

**Diff.** `<CR>` or `gf` on a code line opens the file at that line and closes
the status. A staged line lands where it is in the worktree. `]c` and `[c` move
between the changes, `s` and `u` stage and unstage the hunk or the selected
lines, `q` closes the status, and `<C-j>` goes back to it.

**Recent commits.** The last commits (`drawer.commits`, `0` hides them) sit at
the bottom above the key hints, each as its short sha, subject, `↑` when it
isn't pushed, and its age (`2h`, `3d`, `5w`). With more files than fit, they
follow the rows and scroll with them.

- A commit under the cursor shows its summary in the window: its whole message,
  then the files it changed with the lines added and deleted.
- `<CR>` on a commit closes the status and opens the commits tab with that
  commit entered, its files shown.
- `r` on a commit closes the status and opens the review from that commit.
- `s`, `u`, `d` and `I` do nothing on a commit.

On a clean tree the status says "Working tree clean", the cursor starts on the
newest commit, and the window keeps its buffer until the cursor moves. Outside
a git repository iter warns and opens nothing.

**The window.** `:edit` of another buffer in the window closes the status and
keeps that buffer there. `:edit` of a file in the status closes it and opens
the file in the window. A split of the window shows your buffer. Closing the
window closes the status, and when the status is the tab's last window an
empty window takes its place.

**Drawer.** With `status = { style = 'drawer' }`, `:Iter` opens the status as
a float at the bottom of the current window, `drawer.height` of its height,
and the window above shows the diff. `:Iter` on an open drawer focuses it, and
`q` closes it.

- Unstaged and Staged sit side by side, stacked below `drawer.breakpoint`
  columns. `h` and `l` step between them.
- The header has the number of changes on the right, or
  `N unstaged · M staged` when the columns stack. In a narrow drawer the
  change count goes first, then the upstream, then the arrows.
- A rename reads `old → new` on one row. A narrow column cuts the old path
  first.
- The recent commits are pinned above the key hints and take no cursor.

`drawer.height` and `drawer.breakpoint` apply to the drawer only.
`drawer.commits`, `drawer.zindex` and the `drawer` keys apply to both styles.

### Review tab

**File tree.** The left window lists the changed files as a tree. With
`review.tree_width = 'auto'`, the default, it grows to show every file name
whole, from `review.tree_min_width` up to `review.tree_max_width` or half the
editor, whichever is less. It fits at open, on a base change and when the
editor's columns change. A refresh only grows it, so
the diff stays put as files come and go. Under `diff.layout = 'auto'` it stops
before the diff would lose the split layout. A number in `review.tree_width`
fixes the width.

**Line counts.** Every file row of the review, the status and the commits tab
shows the lines it adds and deletes, `+n` for an untracked file and `bin` for a
binary one. An untracked file above 10 MB shows no count. The counts keep
their cells inside the tree's width, so a long name fades out before them.
`gc` (`counts`) hides or shows them in all the trees and holds for the
session; `review.tree_counts` sets how a session starts.

A name is never shortened with `…`: what doesn't fit fades out before the
row's marks or the window's edge, and the diff header shows the file's path. A
width set with `:vertical resize` stays until the review closes, down to half
the editor while the editor is too small for it.

```
 iter.nvim

 Review
 HEAD main

 Working changes · 6 files · +120 −14
 reviewed ▰▰▱▱▱▱▱▱▱▱▱▱ 2 of 6 · ↻ 1

  ▾ lua/iter/
    ▾ ui/
      ◐ M drawer.lua           ✎1
      ○ A tree.lua
    ◐ M git.lua                ✎2 ✓
  ○ M README.md                ✎1 ↻

 <Space> stage  r reviewed
 b base  = all  ? help
```

- Under `Review` a row names the branch, or the base: `since main (a1b2c3d)`
  for a branch and its merge-base, `since v1.0 (a1b2c3d)` for a typed ref and
  its commit, `from a1b2c3d` for a picked commit. A line counts the files and
  their lines, as `Since main · 6 files · +120 −14` against a base, and the
  reviewed progress follows, with `· ↻ n` for files changed since reviewed.
- Directories come first, a chain of single directories on one row
  (`lua/iter/`), all open at first. `h` closes the directory, or on a file the
  directory it is in; `l` opens it; `<CR>` on a directory does either. A
  directory stays closed across refreshes.
- A file row: in working changes `●` staged, `◐` partly staged, `○` unstaged;
  the git letter (`M`, `A`, `D`, `R`, `?`); the name; `✎n` annotations; `✓`
  reviewed or `↻` changed since reviewed. Against a base the letter alone.
- `j` and `k` move and the diff follows: all of the file's changes, a partly
  staged file as its Unstaged section, then its Staged one, each header naming
  its side. `<CR>` moves into the diff.
- `s` and `u` stage and unstage the file, or every file below a directory.
  `d` and `I` work on a file.
- The key hints sit at the bottom, and the [hand back button](#hand-back)
  below them while the annotations window is closed.

**Annotations.** From 160 tab columns (`annotate.review_breakpoint`) the
annotations window sits right of the diff at full height, below that under the
tree, as tall as its lines need: at least a third of the column, at most half,
and the tree gives up the rows. Beyond half it scrolls. A height you set by
hand stays until the annotations or the editor's height change. It is the
[annotation sidebar](#annotation-sidebar), listing the tree's files first:
moving through it previews each annotation in the diff, `<CR>` goes into the
diff at it, `<C-j>` back to the tree, and `q` closes the review. Files with
changes carry an `M`. The window moves as the tab resizes, keeping
the selected annotation. Closed, it stays closed until `:Iter annotate` or
`iter.annotations()`.

An annotation of a file without changes shows that file at `HEAD` in the diff,
read-only, with the annotation in place. `<CR>` on it opens the file in the
tab the review came from. On a review annotation `<CR>` opens the editor.

**Base.** `b` picks what the review compares with, in a list that takes the
tree's place (`/` searches it, `q` goes back to the tree unchanged):

1. `since <parent>`, the merge base with the parent branch, the branch this
   one was created from, when it can be told: what a pull request shows. On
   the default branch the list starts with Working changes, then
   `since <upstream>`, which shows what isn't pushed yet.
2. Working changes, the index and worktree as in the status.
3. Local, then remote branches. A branch means its merge-base with `HEAD`,
   read again on every refresh.
4. The last 20 commits, each as its short sha and subject. A commit means its
   parent, so the commit is included.

A ref typed after `:Iter review`, or passed as `iter.review({ base })`, that
isn't a branch, such as `HEAD~3` or `v1.0`, is where the review starts: that
commit itself is not part of it.

While the list shows, the diff window previews the base under the cursor,
the count of commits and files at the top:

```
 since main (b24bd9c)                    2 commits · 3 files
 Committed on feat/file-tree since it left main

 5725be8 feat(review): a file tree beside the diff
 3e6c7d9 refactor(review): a list window at the tab's left edge

  +11 −0  lua/iter/ui/tree.lua
 +60 −11  lua/iter/review.lua
  +40 −2  tests/test_tree.lua

 What a pull request into main shows.
```

With working changes the summary adds `+ working changes in n files` under
the commits and `+ n untracked` under the files, and the pull request line
goes. A commit shows its message and every commit from it to `HEAD`; Working
changes the files against `HEAD`. `<CR>` or `q` gives the window its diff back.

The copied prompt names the base as the row under `Review` does, as in
`Reviewed since main (a1b2c3d)`. Against a base the tree lists the files that
differ from it, committed and uncommitted together, without staging icons, and
`s`, `u`, `d` and `I` warn instead of acting. The new side of every diff is the
file on disk
([ADR 2](docs/adr/0002-the-review-compares-a-base-with-the-worktree.md)). If the
base's branch is gone, or a remembered commit is no longer in the history of
`HEAD` after a rebase, iter warns and shows working changes. On a detached
`HEAD` a picked base applies to the open review only.

**Diff header.** The reviewed state, the stat and the number of annotations.

- A mode change reads `mode 100644 → 100755`.
- An untracked file reads `untracked · +n`.
- A conflicted file reads `conflicted` and shows no hunks.

**Staging in the diff.**

- After `s` or `u` on the last change of a file, the pane shows the file's
  other side.
- In visual mode `s` and `u` take only the added and deleted lines of the
  selection, across hunks if needed.
- A changed line staged alone goes next to the line it pairs with.

A file opened in the diff pane with `:edit` opens in the tab the review came
from.

**All files.** `=` shows every file in one buffer in tree order, each under
its header, until the review tab closes.

- A partly staged file shows twice, its Unstaged section first.
- The tree follows the cursor.
- `]f` and `[f` jump to the next or previous file, also into closed
  directories, which open. `]c`, `[c`, `]a` and `[a` run across
  files.
- A reviewed file shows its header alone. `<CR>` on that header opens it until
  `r` or `=` closes it again.

**Side by side.** `|` shows the old version on the left and the new version on
the right, scrolling together. The old version is `HEAD` for a staged file,
`index` for an unstaged one, and the base for a file under `Since <base>`.

- A deleted line and the added line it pairs with share a row. A line without
  a partner faces a row of `╱`.
- `a` in the left window annotates the old version. Against a base it stores
  the base's commit, and the annotation shows while the review compares with
  that commit. Its label and the copied prompt name that commit, as
  `old a1b2c3d` and `(old side, a1b2c3d)`.
- `s` and `u` work from either window. Against a base they warn instead.
- `-`, or closing the left window, goes back to one pane.

The diff of the status takes `=`, `|` and `-` too.

**Annotation float.**

- `<C-s>` and `:wq` save and close, `:w` saves
- `<C-t>` hides the draft and shows it again from any buffer
- `<C-c>` drops the draft
- `q` closes a saved annotation

### Commits tab

`:Iter commits` opens a tab of its own. The left window lists the last 100
commits of the branch, newest first, each as its short sha and subject; the
window beside it shows the summary of the commit under the cursor: its sha,
date and author, its whole message, then the files it changed with the lines
added and deleted.

The list is `review.tree_min_width` wide, or a fixed `review.tree_width`. A
commit's files size the window like the [review's file tree](#review-tab), and
going back to the list gives it the list's width again.

- `V` selects several commits; the summary then covers them all, each message
  and the files changed from the parent of the oldest to the newest, and the
  line under the title names the range.
- `<CR>` enters the commit, or the selection: its files take the list's place
  as a tree, each with the lines it changes (`+3` added only, `−2` deleted
  only, `±5` both, `bin` binary). The window beside it shows the diff of the
  file under the cursor, from the commit's parent to it; a merge commit shows
  its changes against its first parent. `<CR>` moves into the diff, `<C-j>`
  back, `h` and `l` close and open a directory, `|` and `-` switch side by side
  and unified, and `q` goes back to the list.
- `<C-d>` and `<C-u>` scroll the summary or the diff from the left window.
- `r` closes the tab and opens the review from the commit, or from the oldest
  selected or entered one. The review includes that commit and everything after
  it, up to the files on disk, so you can annotate and mark files reviewed; for
  the newest commits with nothing uncommitted that is exactly the selection.
- `q` on the list closes the tab, as closing either window does, and you are
  back in the tab you came from.
- `:edit` of a file in either window opens it in the tab you came from; the
  tab keeps its list, tree, summary or diff.

The diff in the commits tab is for reading: it shows no annotations and stages
nothing.

### Annotation sidebar

`:Iter annotate` opens a vertical split at the right edge of the tab
(`annotate.side`), 40 columns wide (`annotate.width`). It lists every
annotation of the repository and branch, the same store the review uses. The
sidebar keeps the repository it opened in.

- The title counts the annotations and the outdated ones.
- Each file has a header with its count, then its annotations: the file
  annotation first (`file`), then by line (`12`, `12–15`, `12 old`), a passage
  by line and column in characters (`12:5`). The first line of the text follows. Review annotations come last (`note`).
- Outdated annotations are dimmed and keep their last known line.
- The key hints sit at the bottom.

The command toggles: in another window it focuses the sidebar, in the sidebar
it closes it, and `q` closes it too. In the review tab the sidebar belongs to
the review (see [Review tab](#review-tab)), and the command opens or focuses
it. `:edit` of an `iter://` address in the sidebar runs from the window you
came from.

On a row:

- `<CR>` opens the annotation in the window you came from and leaves the
  sidebar open. On a file header it opens the file at line 1, on a review
  annotation the editor.
- `y` copies the annotation, or on a file header that file's annotations; `Y`
  copies all. iter then asks whether to clear what was copied.
- `e` edits, `d` deletes after a confirm; `d` again confirms.
- `?` lists the keys.

Every open sidebar redraws at once for a change made in Neovim, and within
`refresh.poll_ms` for a change another program writes to the store, with the
cursor kept on its annotation.

### Keys

Keys are buffer-local and set per view. A value is a key, a list of keys, or
`false` to leave the action unmapped:

```lua
require('iter').setup({
    keys = {
        drawer = { stage = { 's', 'a' }, discard = false },
        diff = { annotate = 'gc' },
    },
})
```

The status, as a sidebar or a drawer (`drawer`):

| Key       | Action         | Does                                         |
| --------- | -------------- | -------------------------------------------- |
| `<CR>`    | `open`         | Open the file and close the status           |
| `s`       | `stage`        | Stage or unstage the file                    |
| `u`       | `unstage`      | Unstage the file                             |
| `<Space>` | `toggle_stage` | Stage or unstage the file or directory       |
| `d`       | `discard`      | Discard changes in the file                  |
| `I`       | `ignore`       | Add the untracked file to .gitignore         |
| `r`       | `review`       | Open the review tab                          |
| `=`       | `mode`         | Toggle one file or all files                 |
| `\|`      | `split`        | Show the diff side by side                   |
| `-`       | `unified`      | Show the diff unified                        |
| `gw`      | `wrap`         | Toggle wrapping long lines                   |
| `gc`      | `counts`       | Toggle the line counts in the tree           |
| `q`       | `close`        | Close                                        |
| `?`       | `help`         | Show the keys                                |
| `<C-d>`   | `scroll_down`  | Scroll the diff down                         |
| `<C-u>`   | `scroll_up`    | Scroll the diff up                           |
| `h`       | `column_left`  | Select the column to the left                |
| `l`       | `column_right` | Select the column to the right               |
| `h`       | `collapse`     | Close the directory, or the file's directory |
| `l`       | `expand`       | Open the directory                           |

`collapse` and `expand` work in the sidebar, `column_left` and `column_right`
in the drawer.

The review's file tree (`tree`):

| Key       | Action          | Does                                                        |
| --------- | --------------- | ----------------------------------------------------------- |
| `<CR>`    | `open`          | Open the diff, or open or close the directory               |
| `s`       | `stage`         | Stage or unstage the file or directory                      |
| `u`       | `unstage`       | Unstage the file or directory                               |
| `<Space>` | `toggle_stage`  | Stage or unstage the file or directory                      |
| `d`       | `discard`       | Discard changes in the file                                 |
| `I`       | `ignore`        | Add the untracked file to .gitignore                        |
| `r`       | `reviewed`      | Mark reviewed and go to the next file                       |
| `R`       | `unreviewed`    | Remove the reviewed mark                                    |
| `b`       | `base`          | Pick what the review compares with                          |
| `=`       | `mode`          | Toggle one file or all files                                |
| `\|`      | `split`         | Show the diff side by side                                  |
| `-`       | `unified`       | Show the diff unified                                       |
| `gw`      | `wrap`          | Toggle wrapping long lines                                  |
| `gc`      | `counts`        | Toggle the line counts in the tree                          |
| `A`       | `annotate_file` | Annotate the file                                           |
| `y`       | `yank`          | Copy the file's annotations                                 |
| `Y`       | `yank_all`      | Copy all annotations                                        |
| `H`       | `hand_back`     | Hand back the feedback, or the approval without annotations |
| `h`       | `collapse`      | Close the directory, or the file's directory                |
| `l`       | `expand`        | Open the directory                                          |
| `q`       | `close`         | Close                                                       |
| `?`       | `help`          | Show the keys                                               |
| `<C-d>`   | `scroll_down`   | Scroll the diff down                                        |
| `<C-u>`   | `scroll_up`     | Scroll the diff up                                          |

The diff pane (`diff`), in the review tab and beside the status. Beside the
status sidebar it takes `]c`, `[c`, `s`, `u`, `<Space>`, `<CR>`, `gf`, `=`, `|`,
`-`, `gw`, `<C-j>`, `q` and `?`; above the status drawer `<Space>`, `<CR>`, `=`, `|`, `-`, `gw`
and `<C-j>`.

| Key       | Action            | Does                                                                       |
| --------- | ----------------- | -------------------------------------------------------------------------- |
| `]c`      | `next_hunk`       | Next change                                                                |
| `[c`      | `prev_hunk`       | Previous change                                                            |
| `]a`      | `next_annotation` | Next annotation                                                            |
| `[a`      | `prev_annotation` | Previous annotation                                                        |
| `]f`      | `next_file`       | Next file                                                                  |
| `[f`      | `prev_file`       | Previous file                                                              |
| `s`       | `stage`           | Stage the hunk or the selected lines (normal and visual mode)              |
| `u`       | `unstage`         | Unstage the hunk or the selected lines (normal and visual mode)            |
| `<Space>` | `toggle_stage`    | Toggle the hunk or the selected lines (normal and visual mode)             |
| `a`       | `annotate`        | Annotate the line or range (normal and visual mode)                        |
| `A`       | `annotate_file`   | Annotate the file                                                          |
| `e`       | `edit`            | Edit the annotation                                                        |
| `d`       | `delete`          | Delete the annotation                                                      |
| `<CR>`    | `expand`          | Expand the collapsed file or hidden context                                |
| `gf`      | `goto_file`       | Go to the line in the file                                                 |
| `r`       | `reviewed`        | Mark reviewed and go to the next file                                      |
| `R`       | `unreviewed`      | Remove the reviewed mark                                                   |
| `=`       | `mode`            | Toggle one file or all files                                               |
| `\|`      | `split`           | Show the diff side by side                                                 |
| `-`       | `unified`         | Show the diff unified                                                      |
| `gw`      | `wrap`            | Toggle wrapping long lines                                                 |
| `y`       | `yank`            | Copy the annotation or file                                                |
| `Y`       | `yank_all`        | Copy all annotations                                                       |
| `H`       | `hand_back`       | Hand back the feedback, or the approval without annotations, in the review |
| `<C-j>`   | `focus_drawer`    | Focus the drawer or the file tree                                          |
| `q`       | `close`           | Close                                                                      |
| `?`       | `help`            | Show the keys                                                              |

The annotation sidebar (`annotate`):

| Key     | Action         | Does                                                                       |
| ------- | -------------- | -------------------------------------------------------------------------- |
| `<CR>`  | `jump`         | Jump to the annotation                                                     |
| `y`     | `yank`         | Copy the annotation or file                                                |
| `Y`     | `yank_all`     | Copy all annotations                                                       |
| `H`     | `hand_back`    | Hand back the feedback, or the approval without annotations, in the review |
| `d`     | `delete`       | Delete the annotation                                                      |
| `e`     | `edit`         | Edit the annotation                                                        |
| `<C-j>` | `focus_drawer` | Focus the file tree, in the review                                         |
| `q`     | `close`        | Close                                                                      |
| `?`     | `help`         | Show the keys                                                              |

The annotation float (`annotation`):

| Key     | Action   | Does                                                             |
| ------- | -------- | ---------------------------------------------------------------- |
| `<C-s>` | `save`   | Save the annotation and close the float (normal and insert mode) |
| `<C-t>` | `toggle` | Hide or show the draft (normal and insert mode)                  |
| `<C-c>` | `cancel` | Drop the draft (normal and insert mode)                          |
| `q`     | `close`  | Close a saved annotation                                         |

The help float (`help`) closes on `q`, `?` and `<Esc>`.

The commits tab (`commits`):

| Key     | Action        | Does                                                        |
| ------- | ------------- | ----------------------------------------------------------- |
| `<CR>`  | `open`        | Open the commit's files, the selection's, or go to the diff |
| `r`     | `review`      | Review from the commit, or the oldest selected one          |
| `\|`    | `split`       | Show the diff side by side                                  |
| `-`     | `unified`     | Show the diff unified                                       |
| `gw`    | `wrap`        | Toggle wrapping long lines                                  |
| `gc`    | `counts`      | Toggle the line counts in the tree                          |
| `h`     | `collapse`    | Close the directory, or the file's directory                |
| `l`     | `expand`      | Open the directory                                          |
| `q`     | `close`       | Back to the commits, or close                               |
| `?`     | `help`        | Show the keys                                               |
| `<C-d>` | `scroll_down` | Scroll the summary or the diff down                         |
| `<C-u>` | `scroll_up`   | Scroll the summary or the diff up                           |

The base picker and the agent picker of [Hand back in Rex](#hand-back-in-rex)
(`picker`):

| Key         | Action  | Does                  |
| ----------- | ------- | --------------------- |
| `<CR>`      | `pick`  | Pick the item         |
| `q` `<Esc>` | `close` | Close without picking |

### Configuration

`setup()` takes a table. Every field is optional. These are the defaults:

```lua
require('iter').setup({
    status = {
        style = 'sidebar', -- where :Iter shows the status: 'sidebar' or 'drawer'
    },
    drawer = {
        height = 0.3,     -- fraction of the window height, drawer only
        zindex = 40,      -- float stacking order; help and annotation floats sit above it
        breakpoint = 80,  -- drawer width below which the columns stack, drawer only
        commits = 3,      -- recent commits the status lists, 0 hides them
    },
    diff = {
        expand_step = 20,          -- hidden context lines shown per expand
        syntax_max_lines = 20000,  -- longer files get no syntax highlighting
        word_diff = true,          -- highlight the changed words in changed lines
        layout = 'unified',        -- layout a session starts in: 'unified', 'split' or 'auto'
        split_breakpoint = 120,    -- diff width from which 'auto' shows the diff side by side
        wrap = false,              -- wrap long lines a session starts with, unified layout only
        args = {},                 -- extra flags for every `git diff`, see below
    },
    review = {
        tree_width = 'auto',  -- columns of the file trees of the review, the status and the commits tab: 'auto' fits the longest name, a number of 10 or more is fixed
        tree_min_width = 34,  -- least columns under 'auto', 10 or more
        tree_max_width = 60,  -- most columns under 'auto', 10 or more; tree_min_width wins over it
        tree_counts = true,   -- whether a Neovim session starts with line counts in the file trees
    },
    export = {
        -- the text before the annotations that y, Y and H copy
        intro = 'I reviewed your changes and have these annotations. Check each one against the code '
            .. 'before you act on it. Fix the ones that hold, and answer questions or notes you '
            .. 'disagree with before changing code for them.',
        -- the first line of the approval H copies without annotations
        approval = 'Code review completed, no changes requested.',
    },
    annotate = {
        side = 'right',   -- tab edge the sidebar opens on outside the review: 'left' or 'right'
        width = 40,       -- sidebar columns, 10 or more
        review_breakpoint = 160, -- tab columns from which the review's annotations sit right of the diff, below that under the tree; 0 = always right
    },
    refresh = {
        poll_ms = 2000,   -- poll interval while the status, the review or the annotation sidebar is open
    },
    confirm = {
        discard = true,   -- ask before discarding changes
        ignore = true,    -- ask before adding a path to .gitignore
    },
    icons = {
        annotation = '󰆉',  -- before each annotation, '' for none
    },
    keys = {},            -- see Keys
    debug = false,        -- write debug lines to the log
})
```

[`lua/iter/config/defaults.lua`](lua/iter/config/defaults.lua) is the source
of truth. Unknown options, views or actions raise an error.

`diff.layout = 'auto'` follows the width of the diff:

- side by side from `diff.split_breakpoint` columns, unified below
- `|` or `-` overrides it until a resize crosses the breakpoint

`diff.args` adds flags to every `git diff` iter runs, for display and for
staging. Only flags that keep hunks `git apply` can take back are allowed
([ADR 4](docs/adr/0004-iter-renders-diffs-from-gits-hunks.md)):

- `--diff-algorithm=<myers|minimal|patience|histogram>`, `--patience`,
  `--histogram`, `--minimal`
- `--indent-heuristic`, `--no-indent-heuristic`
- `--inter-hunk-context=<n>`
- `-U<n>` or `--unified=<n>`, with `n` of 1 or more

```lua
require('iter').setup({ diff = { args = { '--histogram', '-U5' } } })
```

### Lua API

```lua
local iter = require('iter')

iter.setup(opts)                     -- see Configuration
iter.status()                        -- same as :Iter status
iter.open_status()                   -- open the status, or focus it; never closes
iter.review()                        -- same as :Iter review
iter.review({ base = 'main' })       -- review against a branch or another ref
iter.commits()                       -- same as :Iter commits
iter.commits({ sha = 'a1b2c3d' })    -- the commits tab with that commit entered
iter.annotate()                      -- annotate the cursor line or the visual range
iter.annotate({ scope = 'file' })    -- annotate the current buffer's file
iter.annotate({ scope = 'review' })  -- annotate the whole review
iter.next_annotation()               -- move to the next annotation of the buffer
iter.prev_annotation()               -- move to the previous annotation of the buffer
iter.annotations()                   -- open the review with its annotations focused
iter.sidebar()                       -- same as :Iter annotate
iter.yank()                          -- copy the annotations as a prompt
iter.yank({ ids = { id } })          -- copy only the annotations with these ids
iter.clear()                         -- remove every annotation of the repository, after a confirm
iter.statusline()                    -- text for your statusline
iter.statuscolumn()                  -- a 'statuscolumn' with the bar on wrapped rows
iter.uri()                           -- address of the review's diff cursor
iter.open_uri(uri)                   -- open an iter:// address, unescaped
iter.tabline()                       -- a 'tabline' that labels iter's tabs
```

`annotate()` works in any buffer of a file inside a git repository.

`next_annotation()` and `prev_annotation()` move the cursor of the current
window to where the next or previous annotation of its buffer starts, ordered
by line and column, and wrap around at the ends. Outdated, file and review
annotations are skipped. A buffer without annotations warns
`No annotations in this buffer`.

`yank()` copies to the `+` and `"` registers: the `export.intro` text, then a
numbered list with `file:line`, the annotated code and the annotation. Then it
asks once whether to clear the ones it copied. A passage lists `file:line:col`
(the column counts characters from 1) and quotes only the selected words:

````markdown
1. chapter-3.md:77:12
   ```markdown
   the door that was never locked
   ```
   Who locked it, then?
2. chapter-3.md:90-92
   ```markdown
   She waited.
   The kettle cooled.
   Nothing came.
   ```
   Cut one of these.
````

`statusline()` returns:

- `review · <file> · <i>/<n>` in the review tab, with `all files` or `split`
  after `review` in those modes
- `<branch> · <n>` elsewhere in a repository, with `n` the changed files
- `''` outside a repository
- `draft annotation` appended while a draft is hidden

It never runs git: a cache per repository refreshes on writes, focus,
directory changes and shell commands.

```lua
vim.o.statusline = "%f %m%=%{v:lua.require'iter'.statusline()} "
```

`statuscolumn()` returns a 'statuscolumn' format that shows the default
columns. On the wrapped rows of an annotated line it draws the sign's bar in
the sign column, so the bar runs down the whole line
([Annotations outside iter](#annotations-outside-iter)). iter never sets the
global 'statuscolumn'; its own windows set a window-local one
([ADR 7](docs/adr/0007-window-local-options-only.md)).

`uri()` returns `iter://review/<path>#L<n>` for the cursor in the review's
diff, with the worktree line of the cursor row, and `nil` elsewhere. Save it
and open it later with `open_uri()`.

### Addresses

iter's buffers are named with `iter://` addresses
([ADR 8](docs/adr/0008-iter-uri-addresses.md)), and `:edit` of one opens
what it names in the repository of the current directory:

| Address                     | Opens                                                                    |
| --------------------------- | ------------------------------------------------------------------------ |
| `iter://status`             | The status, or focuses it                                                |
| `iter://status/<path>`      | The status with `<path>` selected                                        |
| `iter://review`             | The review tab, or switches to it; the file tree's buffer                |
| `iter://review/<path>`      | The review tab with `<path>` selected in the tree                        |
| `iter://review/<path>#L<n>` | The same, with the cursor on worktree line `n`, revealed if it is hidden |
| `iter://review#all`         | The review tab in all-files mode                                         |
| `iter://review#annotations` | The review tab with its annotations window focused                       |
| `iter://review#base`        | The review tab with its base list; the list's buffer                     |
| `iter://commits`            | The commits tab, or switches to it; the commit list's buffer             |
| `iter://annotate`           | Opens the annotation sidebar, or focuses it                              |
| `iter://annotation`         | The hidden annotation draft                                              |

- A path outside the changes opens the view with a warning.
- On the command line `#` needs a backslash (`:e iter://review/a.txt\#L3`).
  `open_uri()` takes the address as it is.
- iter's buffers stay unlisted, and a restored session gets none of them back.
  A window that showed the status's diff keeps its place with an empty buffer.

### Tab label

The review tab sets `vim.t.iter_label` to `iter review`, the commits tab to
`iter commits`. Neovim's default tabline ignores it and counts the status
among the windows, as a sidebar or as the drawer's float. `tabline()` is a
'tabline' like the default that shows the label and counts only normal windows
besides the status. While the status is the current window, the tab is named
after the file its diff shows, or `status` for all files or a commit summary:

```lua
vim.o.tabline = "%!v:lua.require'iter'.tabline()"
```

### Events

iter fires `User` autocmds with the repository root and the paths in `data`:

| Pattern       | When                                                                    | `data`                                                                               |
| ------------- | ----------------------------------------------------------------------- | ------------------------------------------------------------------------------------ |
| `IterRefresh` | The status or the review read git's status, after an action or a change | `root`, `paths`: every changed path, a file on both sides once                       |
| `IterStage`   | A stage, unstage or discard of files, hunks or lines succeeded          | `root`, `paths`: the paths acted on, `action`: `'stage'`, `'unstage'` or `'discard'` |

```lua
vim.api.nvim_create_autocmd('User', {
    pattern = 'IterStage',
    callback = function(args)
        print(args.data.action, table.concat(args.data.paths, ' '))
    end,
})
```

### Highlight groups

iter derives its `Iter*` groups from the colorscheme on every `ColorScheme`
event, so no colorscheme needs to define them.

- A group the colorscheme does define wins, whether or not it runs `:hi clear`.
- "Derived from" lists the first group found with that colour, then the
  fallback.
- Row backgrounds blend the diff colour 60 % towards `Normal`.
- A `DiffAdd` or `DiffDelete` background that can't be told from `Normal` is
  replaced by 30 % of the sign colour over `Normal`.

| Group                        | Colours                                                                             | Derived from                                                                |
| ---------------------------- | ----------------------------------------------------------------------------------- | --------------------------------------------------------------------------- |
| `IterStage`                  | Staged files in the drawer, `●` in the tree                                         | fg of `Added`, `String`                                                     |
| `IterUnstage`                | Unstaged files in the drawer, `◐` in the tree                                       | fg of `Removed`, `Error`                                                    |
| `IterUntracked`              | Untracked files                                                                     | fg of `DiagnosticInfo`, `Directory`, `Identifier`                           |
| `IterConflict`               | Files with merge conflicts                                                          | fg of `DiagnosticError`, `ErrorMsg`, `Error`                                |
| `IterCodeAdded`              | Letter `A` in the trees and the diff header                                         | fg of `Added`, `String`                                                     |
| `IterCodeChanged`            | `M` and other letters in the trees and the diff header                              | fg of `Changed`, `Identifier`                                               |
| `IterCodeRemoved`            | Letter `D` in the trees and the diff header                                         | fg of `Removed`, `Error`                                                    |
| `IterHead`                   | Branch name in the drawer and the tree                                              | fg of `Identifier`, `Keyword`                                               |
| `IterUnpushed`               | Unpushed commits and the ahead count                                                | fg of `Constant`, `Number`                                                  |
| `IterBehind`                 | Behind count                                                                        | fg of `Removed`, `Error`                                                    |
| `IterReviewed`               | Reviewed marks and progress                                                         | fg of `Added`, `String`                                                     |
| `IterReviewedChanged`        | Files changed since reviewed                                                        | fg of `DiagnosticWarn`, `WarningMsg`, `Constant`                            |
| `IterSidebar`                | Annotation sidebar and file tree background                                         | link to `NormalFloat`                                                       |
| `IterDrawer`                 | Drawer text                                                                         | link to `Normal`, `NormalFloat` when `Normal` has no bg                     |
| `IterDrawerTitle`            | Drawer titles                                                                       | link to `Title`                                                             |
| `IterDrawerHeader`           | Drawer header row, under its rule                                                   | bg of `Title` fg, blended with `Normal`                                     |
| `IterDrawerSelected`         | Selected drawer row, the tree's cursor line                                         | link to `Visual`                                                            |
| `IterDrawerKey`              | Key hints, also in the agent picker                                                 | link to `Special`                                                           |
| `IterDrawerHint`             | Dimmed drawer and tree text, `○` in the tree, the agent picker's folders and places | link to `Comment`                                                           |
| `IterDrawerCount`            | Counts in section titles, `✎n` in the tree                                          | link to `Special`                                                           |
| `IterLogo`                   | The `iter.nvim` row on top of the tree and the sidebar                              | bg of `DiagnosticWarn`, `WarningMsg` fg; fg of `Normal` bg; bold            |
| `IterHandBackFeedback`       | The `H` button with annotations: `Copy feedback`, or `Feedback` in Rex              | bg of `DiagnosticWarn`, `WarningMsg` fg; fg of `Normal` bg; bold            |
| `IterHandBackApprove`        | The `H` button without annotations: `Copy approval`, or `Approve` in Rex            | bg of `Added`, `String` fg; fg of `Normal` bg; bold                         |
| `IterHandBackNone`           | The `H` button with no changes and no annotations: `Nothing to approve`             | bg of `Comment`, `NonText` fg; fg of `Normal` bg; bold                      |
| `IterTreeFade1` to `4`       | Last cells of a name cut short in the tree                                          | fg of `IterSidebar`, blended with its bg in fading shares                   |
| `IterDiffHeaderFade1` to `4` | Last cells of a path cut short in the diff header                                   | fg of `IterDiffHeader`, blended with its bg in fading shares                |
| `IterCommitSha`              | Commit sha in the commits tab, the base list and previews                           | link to `Constant`                                                          |
| `IterCommitDate`             | Commit date and time in the commit and base previews                                | link to `Special`                                                           |
| `IterCommitAuthor`           | Commit author in the commit and base previews                                       | link to `Identifier`                                                        |
| `IterDiffAdd`                | Added line rows                                                                     | bg of `DiffAdd`, blended with `Normal`                                      |
| `IterDiffDelete`             | Deleted line rows                                                                   | bg of `DiffDelete`, blended with `Normal`                                   |
| `IterDiffAddCursor`          | Added row under the cursor, its change with ribbons                                 | bg of `IterDiffAdd`, 10 % towards the fg of `IterDiffAddNr`                 |
| `IterDiffDeleteCursor`       | Deleted row under the cursor, its change with ribbons                               | bg of `IterDiffDelete`, 10 % towards the fg of `IterDiffDeleteNr`           |
| `IterDiffAddText`            | Changed words in added lines                                                        | bg of `DiffAdd`                                                             |
| `IterDiffDeleteText`         | Changed words in deleted lines                                                      | bg of `DiffDelete`                                                          |
| `IterDiffAddNr`              | Line number of added lines                                                          | fg of `diffAdded`, `Added`, `DiffAdd`; bg as `IterDiffAdd`                  |
| `IterDiffDeleteNr`           | Line number of deleted lines                                                        | fg of `diffRemoved`, `Removed`, `DiffDelete`; bg as `IterDiffDelete`        |
| `IterDiffNr`                 | Line number of context lines                                                        | link to `LineNr`                                                            |
| `IterDiffHeader`             | File header rows in the diff                                                        | fg of `Normal`; bg of `Title` fg, blended with `Normal`; bold               |
| `IterDiffHeaderRule`         | Rule above a file header and the drawer                                             | fg of `Title`                                                               |
| `IterDiffHunk`               | Hunk headers and stats                                                              | link to `Comment`                                                           |
| `IterDiffGap`                | Collapsed unchanged lines                                                           | link to `Comment`                                                           |
| `IterDiffFiller`             | Filler rows beside a one-sided change, without ribbons                              | link to `NonText`                                                           |
| `IterDiffAnnotation`         | Annotation text                                                                     | link to `NormalFloat`                                                       |
| `IterDiffAnnotationOutdated` | Annotation whose lines changed                                                      | link to `Comment`                                                           |
| `IterDiffAnnotationFocus`    | Focused annotation                                                                  | link to `Visual`                                                            |
| `IterAnnotationSign`         | Annotation sign in the gutter                                                       | link to `Special`                                                           |
| `IterAnnotationText`         | Annotated text: the words of a passage, else full lines                             | fg of `@function`, `Function`, blended 15 % into `Normal`; else `Visual` bg |

The ribbons take their colours from these groups: bands from the bg of
`IterDiffAdd` and `IterDiffDelete`, the change under the cursor from the bg of
`IterDiffAddCursor` and `IterDiffDeleteCursor`.

### Ribbons

In the split layout, smooth bands between the two sides show how a change on one
side maps to the other, and the change under the cursor takes a stronger tint on
both sides and its band. They need a terminal based on Ghostty or Kitty: iter
draws them as pixels with the Kitty graphics protocol and Unicode
placeholders. Every other terminal, tmux included, shows the split with `╱`
filler rows
([ADR 6](docs/adr/0006-split-ribbons-depend-on-a-graphics-probe.md)).

### Files

Annotations, reviewed marks and the branch's base live in
`stdpath('data')/iter/<repo>/<branch>.json`, and linked worktrees share them
([ADR 5](docs/adr/0005-review-state-lives-per-branch-in-the-data-directory.md)).
The log lives in `stdpath('state')/iter/iter.log`.

## Development

The project pins its tools in `mise.toml`: `lua-language-server`, `stylua`,
`just` and Node. To set up a clone:

1. Install [mise](https://mise.jdx.dev/).
2. `mise install`
3. `npm ci` for Vite+, which formats the Markdown.
4. `just git-config` points Git at the hooks in `.githooks/`: format and lint
   before every commit, `just checks` before every push.

```bash
just checks        # lint, format-check and test
just lint          # lua-language-server --check against the Lua API of the oldest supported Neovim
just format        # format Lua with stylua and Markdown with vp fmt
just test          # run the whole test suite
just test-file tests/test_git.lua  # run one test file
```

Tests use [mini.test](https://github.com/echasnovski/mini.nvim/blob/main/TESTING.md),
pinned in `deps/` by `just test` and moved with `just bump-mini`.

- UI tests drive a child Neovim and compare screenshots with the references in
  `tests/screenshots/`.
- A missing reference is written on the next run, and fails it when `CI` is
  set.
- After an intended UI change, delete the reference and run the tests to write
  it again.

The README clips are recorded with [VHS](https://github.com/charmbracelet/vhs)
from the tapes in `docs/assets/tapes/`; each tape says how to run it. VHS has no
Kitty graphics, so its clips show the split without ribbons.

`tests/visual_contract.md` holds the rules of the ribbons that screenshots can't
express, since a test's child Neovim shows no images.

## Credits

iter.nvim started as a fork of
[minifugit.nvim](https://github.com/vieitesss/minifugit.nvim) by
[vieitesss](https://github.com/vieitesss). The review follows
[tuicr](https://github.com/agavra/tuicr), and annotations in normal buffers
follow [annotator.nvim](https://github.com/chpeters/annotator.nvim).

[diffbandit.nvim](https://github.com/CoreyKaylor/diffbandit.nvim) by
[CoreyKaylor](https://github.com/CoreyKaylor) is our reference for diff
rendering: bezier connector ribbons between the two sides, drawn with the Kitty
graphics protocol, and change blocks from a Lua port of IntelliJ's diff engine.
`lua/iter/graphics/` and `lua/iter/diff/ribbons.lua` adapt its code under the
Apache License 2.0, in `LICENSES/Apache-2.0-diffbandit.txt`.
