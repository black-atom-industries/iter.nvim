# Decision records

Each record holds one decision about iter, its context, the options and why the decision went the way it did. Topic docs
such as [`docs/CONVENTIONS.md`](../CONVENTIONS.md) state the rule and link the record.

## Records

| Record                                                                                                                                      | Status                                                                                                          |
| ------------------------------------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------- |
| [0001 iter stages, reviews and hands back; it never commits or talks to a host](0001-iter-reviews-and-hands-back.md)                        | Accepted                                                                                                        |
| [0002 The review compares a base with the worktree](0002-the-review-compares-a-base-with-the-worktree.md)                                   | Accepted                                                                                                        |
| [0003 Annotations anchor to text, and one rule decides outdated](0003-annotations-anchor-to-text.md)                                        | Accepted                                                                                                        |
| [0004 iter renders diffs itself, from git's own hunks](0004-iter-renders-diffs-from-gits-hunks.md)                                          | Accepted                                                                                                        |
| [0005 Review state lives per branch in Neovim's data directory](0005-review-state-lives-per-branch-in-the-data-directory.md)                | Accepted                                                                                                        |
| [0006 Split ribbons depend on a graphics probe](0006-split-ribbons-depend-on-a-graphics-probe.md)                                           | Accepted; its line on the same rows superseded by [ADR 15](0015-with-ribbons-each-side-keeps-its-own-height.md) |
| [0007 iter sets window-local options and no global ones](0007-window-local-options-only.md)                                                 | Accepted                                                                                                        |
| [0008 iter's buffers are addressed with iter:// URIs](0008-iter-uri-addresses.md)                                                           | Accepted                                                                                                        |
| [0009 Discard restores from the index only](0009-discard-restores-from-the-index.md)                                                        | Accepted                                                                                                        |
| [0010 The parent branch is inferred](0010-the-parent-branch-is-inferred.md)                                                                 | Accepted                                                                                                        |
| [0011 plannotator-tui is the reference for the Rex hand back](0011-plannotator-tui-is-the-reference-for-the-rex-hand-back.md)               | Accepted                                                                                                        |
| [0012 The Rex connection is a thin Rex module, and Neovim does the work](0012-the-rex-connection-is-a-thin-rex-module.md)                   | Accepted                                                                                                        |
| [0013 A review for an agent reuses an open Neovim before opening a pane](0013-a-review-for-an-agent-reuses-an-open-neovim.md)               | Accepted                                                                                                        |
| [0014 Image preview converts through magick or sips](0014-image-preview-converts-through-magick-or-sips.md)                                 | Accepted                                                                                                        |
| [0015 With ribbons, each side keeps its own height inside a hunk](0015-with-ribbons-each-side-keeps-its-own-height.md)                      | Accepted                                                                                                        |
| [0016 A thin line drawn in pixels marks where one side has no lines](0016-a-thin-line-drawn-in-pixels-marks-where-one-side-has-no-lines.md) | Accepted                                                                                                        |
