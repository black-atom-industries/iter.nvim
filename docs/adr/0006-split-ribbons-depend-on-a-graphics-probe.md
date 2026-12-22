# 6. Split ribbons depend on a graphics probe

- Status: Accepted; its line on the same rows superseded by [ADR 15](0015-with-ribbons-each-side-keeps-its-own-height.md)
- Date: 2026-12-08

## Context

In the split layout, ribbons between the two sides show how a change on one side maps to the other (iter #40). iter
draws them as pixels with the Kitty graphics protocol and Unicode placeholders, which only some terminals show.
This record decides when they appear. `iter.graphics` asks the terminal with a graphics query and a device attributes
sentinel; the probe follows diffbandit.nvim's.

## Decision

The ribbons appear when the terminal answers the graphics probe, and no option turns them on or off.

- The split keeps its behaviour: the same rows, `scrollbind`, staging and annotations, with no new mode and no option
  (iter #40).
- Ghostty-based and Kitty-based terminals are supported. Every other terminal, tmux included, keeps the split with its
  filler rows, with no further investment (iter #40).
- Lines across the panes drawn as terminal underlines lost, because each font places underlines differently, so they
  never met the ribbon (iter #40).
- A terminal that rejects an image gets one warning and the split without ribbons for the rest of the session (`tests/visual_contract.md`).

## Consequences

- `iter.graphics` knows the terminal and has no idea of diffs.
- A session in tmux, without a terminal UI or without true colour, stays off.
- A test's child Neovim shows no images, so the rules screenshots can't check live in `tests/visual_contract.md`.
- Enforced by: the tests in `tests/test_graphics.lua` and `tests/test_ui_ribbons.lua`, and a check by eye against
  `tests/visual_contract.md`.
