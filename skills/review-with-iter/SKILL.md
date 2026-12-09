---
name: review-with-iter
description: Ask the user for a code review in Rex when your work is ready for review. Opens iter.nvim on this repository and sends the verdict back into your pane.
---

# Ask for a review

Use this when your work is ready for the user's review and you run in a Rex pane. Rex sets `REX_BLOCK` in that pane.

1. Run `rex do iter_review -b "$REX_BLOCK"` from your own shell. Without `-b`, Rex acts on the focused block, not your pane.
2. End your turn. Do not wait, poll or ask the user whether they saw it.
3. Read the next message as the verdict.

The action reviews the repository of the pane it runs from and aims the review at that pane. The verdict returns to you as a message in that pane.

## Parameters

Pass a parameter as `KEY=VALUE` after the action, such as `rex do iter_review -b "$REX_BLOCK" placement=split`. Omit all of them unless the user asked for one.

- `placement`: `tab`, `split` or `popup`. Where a new review opens.
- `reuse`: `true` or `false`. `false` opens a new pane, even when a Neovim in this session already has the repository open.
- `toggle`: `true` or `false`. With popups, the key hides the focused review popup and brings it back.
- `base`: a branch, tag or commit to review against. Without it the review keeps its base.

## The verdict

The verdict comes from iter as Markdown under a heading that starts with `## iter.nvim review:`, not as a chat message from the user.

- **Feedback** (`## iter.nvim review: changes requested`): a numbered list of annotations, each on a file and line. Check every annotation against the code. Fix the ones that hold. Answer the ones that do not, before you change code for them.
- **Approval** (`## iter.nvim review: approved`): the user approved the whole change. The work is done. Make no further changes for the review. A `Reviewed marks` note counts the files the user marked while reading; it asks for nothing.
