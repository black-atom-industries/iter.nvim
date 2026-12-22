# 15. With ribbons, each side keeps its own height inside a hunk

- Status: Accepted
- Date: 2026-12-20

## Context

The split puts an empty filler row opposite every added or deleted line, so a diff with many small changes is full of
holes. Where the terminal shows ribbons ([ADR 6](0006-split-ribbons-depend-on-a-graphics-probe.md)), a ribbon can
bridge two sides of different heights, as in [diffbandit.nvim](https://github.com/CoreyKaylor/diffbandit.nvim). This
record decides where each side's rows sit in that split. The design is the board "Own height, numbers and signs in the
middle" on the "Split ribbons" page of the [iter.nvim canvas](https://claude.ai/artifact/N3QkZ8nf9AuZvRTnR3geRQ).

## Options

- **The same rows on both sides.** Every line shows one row per side, and an unpaired change faces a filler row.
- **Each side packed inside a hunk.** Inside a hunk's body each side's rows move up on their own, and the shorter side
  catches up with blank rows at the hunk's end.
- **Sides that run free.** Each side keeps its own height everywhere, and iter's own scroll code keeps them together.

## Decision

With ribbons, each side of a hunk keeps its own height, and the shorter side catches up with blank rows at the hunk's
end.

- A ribbon shows which lines face each other, so a filler row opposite each change adds holes and no information.
- Hunk rows, gap rows, revealed context and file headers stay level on both sides. Neovim's `scrollbind` and
  `cursorbind` keep both panes together, with no scroll code of iter's own.
- Sides that run free lost: rows below a hunk would sit at different heights, and they need scroll code nobody has
  tried.
- Without ribbons the split keeps the same rows on both sides. No ribbon bridges the difference there, and ADR 6 puts
  no work into those terminals.
- Inside a hunk the cursor in the other pane stays on the same screen row, which can hold an unrelated line. That
  comes with `cursorbind`.
- The view builds its document packed whenever its layout is split and the terminal shows ribbons, and builds it again
  when the terminal's answer changes.

## Consequences

- A context row inside a hunk can sit on a different line per side. A lookup of a row's line takes a side, and so do
  the active change, the jumps between changes and the restored cursor line.
- A rebuild with the cursor or the top line on a catch-up row restores it by the row it faces, so it stays on its line.
- From the pane that lacks a change's lines, `]c` stops on the row above the spot.
- A visual selection stages the deleted and added lines of the pane it is in, plus the lines they pair with. In the
  old pane, lines that face added ones stage nothing, since the added lines sit only in the new pane.
- `s` on a catch-up row stages the hunk of the row facing it.
- An annotation sits below its line on its own side, and the other pane gets blank `virt_lines` of the same height on
  the same line. A jump to an annotation from the other pane lands on that line, the annotation's screen row, which
  can hold an unrelated row there. `]a` and `[a` walk the annotations in line order, whichever pane each one shows
  in.
- Enforced by: the packed tests and the `review-split-ribbons` screenshot in `tests/test_ui_ribbons.lua`, the packing
  tests in `tests/test_diff_document.lua`, and `tests/test_ui_split.lua` for the split without ribbons.
