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

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/readme/review-dark.webp">
  <img alt="The review tab: moving through the file tree shows each diff, a annotates a line and opens the annotations window, r marks the file reviewed and moves on, b lists the bases and previews each one, gs lists only the staged files" src="docs/assets/readme/review-light.webp">
</picture>

## Contents

- [Install](#install)
- [Quick start](#quick-start)
- [Rex Integration](#rex-integration)
  - [Hand back in Rex](#hand-back-in-rex)
  - [Open a review from Rex](#open-a-review-from-rex)
- [The loop](#the-loop)
  - [See what changed](#see-what-changed)
  - [Review](#review)
  - [Annotate](#annotate)
  - [Hand back](#hand-back)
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
  - [Images](#images)
  - [Files](#files)
- [Development](#development)
- [Credits](#credits)

## Install

iter needs Neovim 0.12 or newer and `git` on `PATH`. `:checkhealth iter`
checks both, names the optional image converter (`magick` or `sips`), and
reports Rex and iter's Rex module.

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

## Quick start

```vim
:Iter             " open or close the status
:Iter status      " the same
:Iter review      " open the review tab, or switch to it
:Iter review main " open it against a branch or another ref
:Iter commits     " browse the recent commits and their diffs
:Iter annotate    " open or close the annotation sidebar; in the review, focus its annotations
:Iter rex install " write iter's Rex module, see Rex Integration
```

`?` lists the keys of the view you are in.

## Rex Integration

[Rex](https://www.superlogical.com/rex) is a terminal multiplexer. In Rex,
iter [sends the review into an agent's pane](#hand-back-in-rex), and a key or
the agent [opens a review](#open-a-review-from-rex).

1. In Neovim, inside a Rex pane, write iter's Rex module:

   ```vim
   :Iter rex install
   ```

2. In Rex's `init.lua`, load the module and bind a key:

   ```lua
   require('iter.review').setup({ placement = 'popup', toggle = true })
   rex.bind('cmd+r', 'iter_review')
   ```

3. Reload Rex's config:

   ```sh
   rex config reload
   ```

4. Install Rex's skill and hooks in your agents:

   ```sh
   rex skill setup
   ```

5. Restart your agent sessions or make sure otherwise that the skill is loaded.

Notes:

- `:Iter rex install` writes the module to `iter/review.lua` beside Rex's
  `init.lua`: `$REX_CONFIG`, else `rex/init.lua` in `$XDG_CONFIG_HOME` or
  `~/.config`.
- The module holds the paths to this `nvim`, `rex` and iter, since Rex runs
  actions with a bare environment. Run `:Iter rex install` again after each
  iter update. `:checkhealth iter` and the review say when the module is
  outdated.
- The module binds no keys.
- Steps 4 and 5 let Rex tell iter when an agent waits on a permission or a
  question, so a hand back never answers it.

### Hand back in Rex

In a Rex pane, `H` pastes the feedback or the approval into an agent's pane
and presses Enter.

- It empties the agent's input first, so a message you left half written there
  is lost.
- A review opened for an agent sends to that agent only.
- Without one, or when that agent no longer runs in its pane, `H` opens a
  picker of the session's agents. Its first row copies instead.
- iter copies instead, and says why, when the agent waits on a question or a
  permission, or when the session holds no agent to pick.
- A review in a popup minimizes it after the feedback.
- After an approval Rex shows the agent's pane, and the review ends.

The hand back follows [plannotator-tui](https://github.com/plannotator/plannotator-tui)
([ADR 11](docs/adr/0011-plannotator-tui-is-the-reference-for-the-rex-hand-back.md)).

### Open a review from Rex

The action `iter_review` opens a review of the pane's repository, aimed at that
pane. The key from step 2 runs it, or the agent runs it from its own shell:

```sh
rex do iter_review -b "$REX_BLOCK"
rex do iter_review -b "$REX_BLOCK" base=main reuse=false
rex do iter_review -b "$REX_BLOCK" staged=true
rex do iter_review -b "$REX_BLOCK" message="$(cat message.txt)"
rex do iter_review -b "$REX_BLOCK" path=/Users/me/repos/web.worktrees/fix
```

- In a tab or a split, it reuses a Neovim open in the session and repository,
  the one in the pane's tab first ([ADR 13](docs/adr/0013-a-review-for-an-agent-reuses-an-open-neovim.md)).
- A popup works like any toggled Rex popup, one per tab. Another `path` and the
  `staged` changes each get a popup of their own.
- Without one, a new Neovim opens, and quits after an approval.
- A pane without an agent gets a review without a target, and `H` offers the
  picker.

The options, in `setup` and for each key or `rex do` call:

| Option      | Values                        | Default | What it does                                                                              |
| ----------- | ----------------------------- | ------- | ----------------------------------------------------------------------------------------- |
| `placement` | `'tab'`, `'split'`, `'popup'` | `'tab'` | Where a new Neovim opens: a tab of its own, a split beside the pane, a popup over it      |
| `reuse`     | `true`, `false`               | `true`  | For a tab or a split, review in a Neovim already open in the session and repository       |
| `toggle`    | `true`, `false`               | `false` | With popups, the key hides the tab's review popup and brings it back                      |
| `width`     | above `0`, up to `1`          | `0.9`   | The width of a new popup, as a fraction of the window                                     |
| `height`    | above `0`, up to `1`          | `0.85`  | The height of a new popup, as a fraction of the window                                    |
| `base`      | a branch or another ref       |         | What the review compares with, per key or call only, as `:Iter review main`               |
| `staged`    | `true`, `false`               | `false` | Lists only the staged changes, per key or call only; not together with `base`             |
| `message`   | a commit message              |         | Shows it above the staged changes, where you can edit it, per call only; implies `staged` |
| `path`      | an absolute folder            |         | Reviews that folder, such as a worktree, per key or call only; `H` still goes to the pane |

```lua
rex.bind('cmd+shift+r', 'iter_review', { placement = 'split', reuse = false })
rex.bind('cmd+alt+r', 'iter_review', { placement = 'popup', width = 1, height = 1 })
```

## The loop

### See what changed

`:Iter` opens the status: the changed files as a tree, and the diff of the
file under the cursor beside it.

| Key         | Does                                   |
| ----------- | -------------------------------------- |
| `<Space>`   | Stage or unstage the file or directory |
| `s` `u` `d` | Stage, unstage or discard the file     |
| `I`         | Add an untracked path to `.gitignore`  |
| `r`         | Open the review                        |

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/readme/status-dark.webp">
  <img alt="The status sidebar: moving through the file tree shows each diff in the window beside it, s stages a file, a recent commit shows its summary, ? lists the keys, and q gives the window back to the file" src="docs/assets/readme/status-light.webp">
</picture>

[Status](#status) has the icons, the drawer style and every key.

### Review

`:Iter review` opens the review tab: the files on the left, the diff in the
middle, the annotations on the right.

| Key     | Does                                                     |
| ------- | -------------------------------------------------------- |
| `=`     | Show every file in one scroll                            |
| `gl`    | Switch between side by side and unified                  |
| `s` `u` | Stage or unstage the hunk, or the selected lines         |
| `r`     | Mark the file reviewed and go to the next, or unmark it  |
| `R`     | Remove the reviewed mark                                 |
| `b`     | Pick the base: a branch, a commit or the working changes |
| `gs`    | List only the staged files, or all of them again         |

- A reviewed file that changes again shows `↻`.
- `gs` in the tree reviews the upcoming commit: only the staged changes are
  listed and shown.
- To review a branch or a pull request, check out its branch and press `b`, or
  run `:Iter review main`.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/readme/layouts-dark.webp">
  <img alt="All files: = shows every file, r collapses each reviewed file to its header and moves to the next, gl switches to side by side and back, = switches back to one file" src="docs/assets/readme/layouts-light.webp">
</picture>

[Review tab](#review-tab) has the bases, the layouts and every key.

### Annotate

| Key           | Annotates                     |
| ------------- | ----------------------------- |
| `a`           | The line, or the visual range |
| `v`, then `a` | Only the selected words       |
| `A`           | The whole file                |

- Annotations follow their code and turn outdated when it is gone.
- The annotations window lists them. `y` copies one, `Y` copies all.
- `:Iter annotate` lists them beside any file, and
  [Annotations outside iter](#annotations-outside-iter) annotates there.

[Annotation sidebar](#annotation-sidebar) has every key.

### Hand back

`H` in the review's file tree or annotations window hands it back: feedback
when it has annotations, else an approval.

| Where       | With annotations                         | Without annotations |
| ----------- | ---------------------------------------- | ------------------- |
| Outside Rex | Copies the feedback                      | Copies the approval |
| In Rex      | Sends the feedback into the agent's pane | Sends the approval  |

The button at the bottom of the review shows what `H` does:

| Button                                   | Outside Rex          | In Rex                   |
| ---------------------------------------- | -------------------- | ------------------------ |
| orange, with annotations                 | `Copy feedback (3)`  | `Feedback (3)`           |
| green, without annotations               | `Copy approval`      | `Approve (2 unreviewed)` |
| grey, with no changes and no annotations | `Nothing to approve` | `Nothing to approve`     |

- Both are Markdown under an `iter.nvim review` heading, so the agent reads
  them as a review and not as a chat message.
- After feedback, `export.clear` decides what happens to the annotations:
  `'ask'` (the default), `'always'` clears them, `'never'` keeps them.
- The status and the review refresh when the agent changes the files, and the
  next round starts.

An approval looks like this:

```markdown
## iter.nvim review: approved

The user reviewed the changes since main (a1b2c3d) in iter.nvim and approved them. No changes requested. The approval covers the whole change.

Reviewed marks: 5 of 7 files. The user sets these marks to track their own progress, so an unmarked file needs no action.
```

[Rex Integration](#rex-integration) sets up sending into an agent's pane.

Agents ask for a review themselves with the
[`review-with-iter`](skills/review-with-iter/SKILL.md) skill. Outside Rex the
agent says which folder to review, and you paste the verdict back; in Rex it
opens the review for you.

```sh
npx skills add black-atom-industries/iter.nvim
```

## Launch from the shell

Neovim opens an [address](#addresses) like a file, so the review starts
straight from the repository:

```sh
nvim iter://review                # the review
nvim 'iter://review#all'          # in all-files mode
nvim 'iter://review#annotations'  # with its annotations focused
nvim 'iter://review#staged'       # with only the staged changes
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

To step between the annotations of the buffer:

```lua
vim.keymap.set('n', ']a', function() require('iter').next_annotation() end)
vim.keymap.set('n', '[a', function() require('iter').prev_annotation() end)
```

To draw the annotation bar on every row of a wrapped line:

```lua
vim.o.statuscolumn = "%!v:lua.require'iter'.statuscolumn()"
```

In the buffer an annotation shows as a sign, its text below the line, and the
annotated lines or words tinted (`IterAnnotationText`).

## Reference

### Status

`:Iter` opens the status at the left edge of the tab. The window beside it shows
the diff of the file under the cursor. `q`, or `:Iter` again, closes it and
gives the window its buffer back.

- The header names the branch, `↑n ↓m` against the upstream as last fetched
  (iter never fetches), and counts the files, staged and partly staged.
- The rows list the changed files as a tree: `●` staged, `◐` partly staged,
  `○` unstaged, then the git letter, the name and the lines changed.
- The last `drawer.commits` commits sit at the bottom. `<CR>` on one opens it
  in the commits tab, `r` reviews from it.
- `I` adds an untracked file to the `.gitignore` at the repository root, after
  a confirm.
- `<CR>` or `gf` on a diff line opens the file at that line and closes the
  status.

With `status = { style = 'drawer' }`, the status opens as a float at the
bottom of the window instead, with Unstaged and Staged side by side, stacked
below `drawer.breakpoint` columns.

### Review tab

```
 iter.nvim

 Review
 HEAD main

 Working changes · 6 files · +120 −14
 reviewed ▰▰▱▱▱▱▱▱▱▱▱▱ 2 of 6 · ↻ 1

  ▾ lua/iter/
      ▾ ui/
          ◐ M drawer.lua       ✎1
          ○ A tree.lua
      ◐ M git.lua              ✎2 ✓
  ○ M README.md                ✎1 ↻

 <Space> stage  r reviewed
 b base  = all  ? help
```

- A file row shows its staging state, the git letter, `✎n` annotations, and
  `✓` reviewed or `↻` changed since reviewed.
- A folder shows `A` or `D` after the arrow when the whole folder appears or
  disappears. The reviewed mark stays before the arrow, as in `✓ ▸ D lib/`.
- `r` marks a file reviewed and goes to the next one. On a folder it marks
  every file under it. On a row with `✓`, `r` clears the mark and the cursor
  stays.
- The row under `Review` names the base: `since main (a1b2c3d)`,
  `since v1.0 (a1b2c3d)` or `from a1b2c3d`.
- `b` picks the base, with a preview. It offers the parent branch's merge base,
  working changes, any branch, and the last 20 commits. iter remembers the base per branch.
- Against a base the tree lists every file that differs from it, committed or
  not, and the staging keys warn instead of acting. The new side of every diff
  is the file on disk
  ([ADR 2](docs/adr/0002-the-review-compares-a-base-with-the-worktree.md)).
- Reviewed marks belong to their base. Annotations are shared across bases.
- `gs` in the tree lists only the files with staged changes, and the header
  reads `Staged changes · 2 files · +48 −6`. The counts, the line counts and
  the reviewed progress cover what is staged. A partly staged file keeps `◐`
  and shows only its staged changes, also under `=`. `s` and `<Space>` on it
  stage the rest, `u` unstages what is shown, and `d` never reaches the
  unstaged work. The filter lasts while the review is open; `gs` again,
  picking a base or a checkout that loads a stored base ends it. Against a base
  `gs` sets the base aside, and `gs` again brings it back.
- In the staged view `r` marks the staged version: `✓` there, `↻` in the full
  view when the worktree differs. A file reviewed whole reads `✓` in both. The
  feedback and the approval name the staged changes.
- An agent in Rex can send the commit message along with the staged changes. It
  shows above the diff of the review for that agent, and you can edit it there. `H` hands an edited message
  back with the approval or the feedback. The window goes once the commit is
  made.
- The annotations window sits right of the diff from
  `annotate.review_breakpoint` tab columns, under the tree below that, and
  works like the [annotation sidebar](#annotation-sidebar).
- `=` shows all files in one buffer, and `]f` and `[f` jump between them.
- `gl` shows the diff side by side. `a` in the left window annotates the old
  version.
- In visual mode `s` and `u` stage only the selected lines.
- `review.tree_width = 'auto'` fits the tree to the longest name, between
  `review.tree_min_width` and `review.tree_max_width`.

### Commits tab

`:Iter commits` lists the last 100 commits of the branch, with the summary of
the one under the cursor beside it.

- `V` selects several commits, and the summary covers the range.
- `<CR>` shows the commit's files as a tree, with the diff of the file under
  the cursor. A merge commit diffs against its first parent.
- `r` opens the review from the commit, or from the oldest selected one.
- The diff is for reading: it shows no annotations and stages nothing.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/readme/commits-dark.webp">
  <img alt="The commits tab: moving through the commits shows each summary, Enter opens the files of a commit as a tree with their diffs, q goes back to the list, and r opens the review from the commit" src="docs/assets/readme/commits-light.webp">
</picture>

### Annotation sidebar

`:Iter annotate` toggles a split at the tab's edge (`annotate.side`,
`annotate.width`). It lists every annotation of the repository and branch, by
file, then by line. Outdated annotations are dimmed.

- `<CR>` opens the annotation in the window you came from.
- `y` copies the annotation, or on a file header that file's annotations, and
  `Y` copies all. `export.clear` decides whether they are cleared after.
- The list redraws when another program writes annotations, within
  `refresh.poll_ms`.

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

| Key       | Action          | Does                                                |
| --------- | --------------- | --------------------------------------------------- |
| `<CR>`    | `open`          | Open the file and close the status                  |
| `O`       | `open_external` | Open the file with the system application           |
| `s`       | `stage`         | Stage or unstage the file                           |
| `u`       | `unstage`       | Unstage the file                                    |
| `<Space>` | `toggle_stage`  | Stage or unstage the file or directory              |
| `d`       | `discard`       | Discard changes in the file                         |
| `I`       | `ignore`        | Add the untracked file to .gitignore                |
| `r`       | `review`        | Open the review tab                                 |
| `=`       | `mode`          | Toggle one file or all files                        |
| `gl`      | `layout`        | Switch between side by side and unified             |
| `gw`      | `wrap`          | Toggle wrapping long lines                          |
| `gc`      | `counts`        | Toggle the line counts in the tree                  |
| `q`       | `close`         | Close                                               |
| `?`       | `help`          | Show the keys                                       |
| `<C-d>`   | `scroll_down`   | Scroll the diff down                                |
| `<C-u>`   | `scroll_up`     | Scroll the diff up                                  |
| `h`       | `column_left`   | Select the column to the left                       |
| `l`       | `column_right`  | Select the column to the right                      |
| `h`       | `collapse`      | Close the directory, or the file's directory        |
| `l`       | `expand`        | Open the directory                                  |
| `zo`      | `toggle_fold`   | Toggle the directory, or close the file's directory |
| `zm`      | `collapse_all`  | Close every directory                               |
| `zr`      | `expand_all`    | Open every directory                                |

The directory keys, from `collapse` to `expand_all`, work in the sidebar,
`column_left` and `column_right` in the drawer.

The review's file tree (`tree`):

| Key       | Action          | Does                                                        |
| --------- | --------------- | ----------------------------------------------------------- |
| `<CR>`    | `open`          | Open the diff, or open or close the directory               |
| `gf`      | `goto_file`     | Go to the first change in the file                          |
| `O`       | `open_external` | Open the file with the system application                   |
| `s`       | `stage`         | Stage or unstage the file or directory                      |
| `u`       | `unstage`       | Unstage the file or directory                               |
| `<Space>` | `toggle_stage`  | Stage or unstage the file or directory                      |
| `d`       | `discard`       | Discard changes in the file                                 |
| `I`       | `ignore`        | Add the untracked file to .gitignore                        |
| `r`       | `reviewed`      | Toggle the reviewed mark, or mark the selection reviewed    |
| `R`       | `unreviewed`    | Remove the reviewed mark                                    |
| `b`       | `base`          | Pick what the review compares with                          |
| `=`       | `mode`          | Toggle one file or all files                                |
| `gl`      | `layout`        | Switch between side by side and unified                     |
| `gw`      | `wrap`          | Toggle wrapping long lines                                  |
| `gc`      | `counts`        | Toggle the line counts in the tree                          |
| `gs`      | `staged`        | Toggle all working changes or only the staged ones          |
| `A`       | `annotate_file` | Annotate the file                                           |
| `y`       | `yank`          | Copy the file's annotations                                 |
| `Y`       | `yank_all`      | Copy all annotations                                        |
| `H`       | `hand_back`     | Hand back the feedback, or the approval without annotations |
| `h`       | `collapse`      | Close the directory, or the file's directory                |
| `l`       | `expand`        | Open the directory                                          |
| `zo`      | `toggle_fold`   | Toggle the directory, or close the file's directory         |
| `zm`      | `collapse_all`  | Close every directory                                       |
| `zr`      | `expand_all`    | Open every directory                                        |
| `q`       | `close`         | Close                                                       |
| `?`       | `help`          | Show the keys                                               |
| `<C-d>`   | `scroll_down`   | Scroll the diff down                                        |
| `<C-u>`   | `scroll_up`     | Scroll the diff up                                          |

The diff pane (`diff`), in the review tab and beside the status:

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
| `O`       | `open_external`   | Open the file with the system application                                  |
| `r`       | `reviewed`        | Toggle the reviewed mark                                                   |
| `R`       | `unreviewed`      | Remove the reviewed mark                                                   |
| `=`       | `mode`            | Toggle one file or all files                                               |
| `gl`      | `layout`          | Switch between side by side and unified                                    |
| `gw`      | `wrap`            | Toggle wrapping long lines                                                 |
| `y`       | `yank`            | Copy the annotation or file                                                |
| `Y`       | `yank_all`        | Copy all annotations                                                       |
| unmapped  | `hand_back`       | Hand back the feedback, or the approval without annotations, in the review |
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

| Key     | Action         | Does                                                        |
| ------- | -------------- | ----------------------------------------------------------- |
| `<CR>`  | `open`         | Open the commit's files, the selection's, or go to the diff |
| `r`     | `review`       | Review from the commit, or the oldest selected one          |
| `gl`    | `layout`       | Switch between side by side and unified                     |
| `gw`    | `wrap`         | Toggle wrapping long lines                                  |
| `gc`    | `counts`       | Toggle the line counts in the tree                          |
| `h`     | `collapse`     | Close the directory, or the file's directory                |
| `l`     | `expand`       | Open the directory                                          |
| `zo`    | `toggle_fold`  | Toggle the directory, or close the file's directory         |
| `zm`    | `collapse_all` | Close every directory                                       |
| `zr`    | `expand_all`   | Open every directory                                        |
| `q`     | `close`        | Back to the commits, or close                               |
| `?`     | `help`         | Show the keys                                               |
| `<C-d>` | `scroll_down`  | Scroll the summary or the diff down                         |
| `<C-u>` | `scroll_up`    | Scroll the summary or the diff up                           |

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
    panel = {
        padding_left = 1,   -- empty cells before the text of the panel's rows, 0 or more
        padding_right = 2,  -- empty cells between the last character of the panel's rows and its right edge, 0 or more
    },
    export = {
        -- the text after the sentence that opens the annotations y, Y and H copy
        intro = 'Check each one against the code before you act on it. Fix the ones that hold, '
            .. 'and answer questions or notes you disagree with before changing code for them.',
        -- the text after the sentence that opens the approval H copies without annotations
        approval = 'No changes requested. The approval covers the whole change.',
        -- after y, Y or H with annotations: 'ask' whether to clear them, 'always' clear them, 'never' keep them
        clear = 'ask',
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

`diff.args` takes only flags that keep hunks `git apply` can take back
([ADR 4](docs/adr/0004-iter-renders-diffs-from-gits-hunks.md)): the diff
algorithm (`--diff-algorithm=…`, `--patience`, `--histogram`, `--minimal`),
`--indent-heuristic`, `--no-indent-heuristic`, `--inter-hunk-context=<n>` and
`-U<n>`.

### Lua API

```lua
local iter = require('iter')

iter.setup(opts)                     -- see Configuration
iter.status()                        -- same as :Iter status
iter.open_status()                   -- open the status, or focus it; never closes
iter.review()                        -- same as :Iter review
iter.review({ base = 'main' })       -- review against a branch or another ref
iter.review({ staged = true })       -- review only the staged changes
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

`yank()` copies the feedback to the `+` and `"` registers, then clears what it
copied as `export.clear` says.

`statusline()` returns `review · <file> · <i>/<n>` in the review tab,
`<branch> · <n>` elsewhere in a repository, and `''` outside one. It never runs
git.

```lua
vim.o.statusline = "%f %m%=%{v:lua.require'iter'.statusline()} "
```

### Addresses

`:edit` of an `iter://` address opens what it names in the repository of the
current directory ([ADR 8](docs/adr/0008-iter-uri-addresses.md)):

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
| `iter://review#staged`      | The review tab with only the staged changes                              |
| `iter://commits`            | The commits tab, or switches to it; the commit list's buffer             |
| `iter://annotate`           | Opens the annotation sidebar, or focuses it                              |
| `iter://annotation`         | The hidden annotation draft                                              |

On the command line `#` needs a backslash (`:e iter://review/a.txt\#L3`);
`open_uri()` takes the address as it is.

### Tab label

`tabline()` is Neovim's default tabline, with iter's tabs labelled `iter review`
and `iter commits` (`vim.t.iter_label`) and the status left out of the window
count:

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

iter derives its `Iter*` groups from the colorscheme, so no colorscheme needs
to define them. A group the colorscheme defines wins.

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
| `IterDiffAddLine`            | Thin line under the old side's row above added lines, with ribbons                  | sp of the bg of `IterDiffAddText`, else `IterDiffAdd`                       |
| `IterDiffDeleteLine`         | Thin line under the new side's row above deleted lines, with ribbons                | sp of the bg of `IterDiffDeleteText`, else `IterDiffDelete`                 |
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

### Ribbons

In the split layout, bands between the two sides show how a change maps from
one side to the other. They need Ghostty or Kitty; every other terminal, tmux
included, shows `╱` filler rows instead
([ADR 6](docs/adr/0006-split-ribbons-depend-on-a-graphics-probe.md)).

Where a change has lines on one side only, the other side shows a thin line
along the bottom of the row above the spot, under the text, and the ribbon
picks it up there
([ADR 16](docs/adr/0016-a-thin-line-drawn-in-pixels-marks-where-one-side-has-no-lines.md)).
iter draws the line in pixels, as it draws the ribbon, so the two meet in every
font and font size. A terminal that can't place one image relative to another
shows the ribbon's thin end alone.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/readme/ribbons-dark.webp">
  <img alt="gl switches the review to side by side, ribbons connect each change on the left with its place on the right, and ]c moves the stronger tint from change to change" src="docs/assets/readme/ribbons-light.webp">
</picture>

### Images

A changed image file shows its image in the diff. This needs a terminal with the
[Kitty graphics protocol](https://sw.kovidgoyal.net/kitty/graphics-protocol/)
and its Unicode placeholders, such as Ghostty or Kitty, and it doesn't work
inside tmux. PNG files show as they are. JPEG, WebP and GIF (its first frame) files
convert to PNG through `magick`, then through macOS's `sips` when `magick` is
missing or fails on a file; without either, only PNG files show. An SVG file
keeps its text diff, or shows `binary` where git diffs it as binary, since a
converter would render the local files and URLs an SVG file can point to
([ADR 14](docs/adr/0014-image-preview-converts-through-magick-or-sips.md)). A
conversion runs in the background, once per version, so the image follows
shortly after the file's header; the PNG files it makes stay in
`stdpath('cache')/iter/images`. The split layout puts the old image left of the
new one; the unified layout stacks them, each under an `old` or `new` label. An
added file shows its new side alone, a deleted one its old side. Each image
keeps its own size unless its side is narrower or the window lower. Then it
shrinks with its aspect kept, and it follows a resize. A version that is not an
image, fails to convert, or is larger than 16 MB before or after converting
leaves its side out. The other side still shows. Without an image on either
side, or in every other terminal, the file shows its header alone, marked
`binary`.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/readme/images-dark.webp">
  <img alt="A changed logo in the review: the unified diff stacks the old and the new image, and gl puts them side by side" src="docs/assets/readme/images-light.webp">
</picture>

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
Where the ribbons show, iter follows diffbandit in three things. Each side of a
hunk keeps its own height. Both sides' line numbers and signs sit beside the
ribbon. A thin line marks where one side has no lines; iter draws it in pixels
along the row's bottom edge. `lua/iter/graphics/` and
`lua/iter/diff/ribbons.lua` adapt diffbandit's code under the Apache License
2.0, in `LICENSES/Apache-2.0-diffbandit.txt`.
