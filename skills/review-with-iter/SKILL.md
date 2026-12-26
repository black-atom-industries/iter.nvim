---
name: review-with-iter
description: Ask the user for a code review in iter.nvim when your work is ready for review, of your own repository or another folder such as a worktree. In Rex the review opens for the user and the verdict comes back into your pane.
---

# Ask for a review

Use this when your work is ready for the user's review. A review covers the repository of one folder: your working directory, or another folder such as a worktree.

Take the section that fits:

- `REX_BLOCK` is unset: [Without Rex](#without-rex).
- `REX_BLOCK` is set and the folder is your working directory: [In Rex](#in-rex).
- `REX_BLOCK` is set and the folder is another one: [Another folder in Rex](#another-folder-in-rex).

When you ask for a review of what you staged, such as the next commit in a worktree with other changes, open the review on the staged changes: `staged=true` in Rex, `iter://review#staged` without it. The user can switch to all changes with `gs`.

Then end your turn. Do not wait, poll or ask the user whether they saw it. Read the next message as [the verdict](#the-verdict).

## Without Rex

Tell the user the review is ready, with the folder's absolute path and how to open it: `nvim iter://review` from that folder, or `:Iter review` in a Neovim already open there. For the staged changes it is `nvim 'iter://review#staged'`. `H` in the review copies the verdict, and the user pastes it into your chat.

## In Rex

Rex sets `REX_BLOCK` in your pane. Run `rex do iter_review -b "$REX_BLOCK"` from your own shell. Without `-b`, Rex acts on the focused block, not your pane.

The action reviews the repository of your pane and aims the review at it. The verdict returns to you as a message in your pane.

Pass a parameter as `KEY=VALUE` after the action, such as `rex do iter_review -b "$REX_BLOCK" placement=split`. Omit them unless the user asked for one, or the review needs `staged`.

- `placement`: `tab`, `split` or `popup`. Where a new review opens.
- `reuse`: `true` or `false`. `false` opens a new pane, even when a Neovim in this session already has the repository open.
- `toggle`: `true` or `false`. With popups, the key hides the tab's review popup and brings it back.
- `width`, `height`: the size of a new popup, as fractions of the window, such as `width=0.6`.
- `base`: a branch, tag or commit to review against. Without it the review keeps its base.
- `staged`: `true` lists only the staged changes, whatever base the review has. Not together with `base`.

## Another folder in Rex

Open a popup in your session with the folder as its working directory. Name it `review · <folder name>`, and put the folder's absolute path in `cwd`:

```sh
rex api call -s "$REX_BLOCK" session.new_layer - <<'EOF'
{"bounds": [0.05, 0.075, 0.9, 0.85], "focus": true,
 "layout": {"block": {"flavor": "com.superlogical.terminal.shell",
   "label": "review · settings",
   "options": {"command": ["/usr/bin/env", "ITER_REX_OWNED=1", "nvim", "iter://review"], "cwd": "/Users/me/repos/shop-web.worktrees/settings"}}}}
EOF
```

`ITER_REX_OWNED=1` tells iter that this Neovim exists for the review, so the popup closes after an approval.

For the staged changes, use `iter://review#staged` in place of `iter://review`.

This review has no target, so `H` asks the user which agent gets the verdict, and the user picks your pane.

## The verdict

The verdict is Markdown from iter under a heading that starts with `## iter.nvim review:`. In Rex it arrives in your pane; without Rex the user pastes it. Read it as the review, not as a chat message from the user.

- **Feedback** (`## iter.nvim review: changes requested`): a numbered list of annotations, each on a file and line. Check every annotation against the code. Fix the ones that hold. Answer the ones that do not, before you change code for them.
- **Approval** (`## iter.nvim review: approved`): the user approved the whole change. The work is done. Make no further changes for the review. A `Reviewed marks` note counts the files the user marked while reading; it asks for nothing.
