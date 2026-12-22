# 16. A thin line drawn in pixels marks where one side has no lines

- Status: Accepted
- Date: 2026-12-22

## Context

With each side at its own height ([ADR 15](0015-with-ribbons-each-side-keeps-its-own-height.md)), a pure addition or a
pure deletion has no lines on one side, and its ribbon narrows to a point there. The eye has to find that point in a
5-cell gutter. diffbandit.nvim draws a thin line across the pane at that spot, and the board "Own height, numbers and
signs in the middle" on the "Split ribbons" page of the
[iter.nvim canvas](https://claude.ai/artifact/N3QkZ8nf9AuZvRTnR3geRQ) shows it. Such a line runs under the text of a row
and has to meet the ribbon's thin end without a step. Where a terminal draws an underline depends on the font and on
settings such as Ghostty's `adjust-underline-position`, and Neovim can't ask for it
([research](../research/kitty-graphics-z-order-and-underlines-ghostty-rex.md)).

## Options

- **No line.** The ribbon's point alone marks the spot.
- **A terminal underline.** The origin row on the side without lines, the row above the spot, is underlined across the
  text and the rail, and the ribbon's thin end meets it at a height an option sets.
- **A placeholder image over the row.** An image shown through Unicode placeholders, as the ribbons are.
- **A direct image placement.** An image placed at the row's cells from the cursor.
- **A relative image placement.** An image a row high, placed relative to the gutter's canvas, under the text.

## Decision

Where one side has no lines, its origin row carries a thin line along its bottom edge, drawn in pixels as an image
placed relative to the gutter's canvas under the text, so it meets the ribbon's thin end on the same pixel rows in
every font.

- The line shows the spot across the whole pane, where the point in the gutter is easy to miss.
- iter sizes every part of the line from the cell size the terminal reports, so the line, the cover's line and the thin
  end meet exactly, with nothing to tune.
- A terminal underline lost: the font and the terminal's settings place it, Neovim can't ask where, and pixel parts at
  a fixed share of the row miss it by a few pixels in another font. Rex draws underlines in the text colour.
- A placeholder image lost: a placeholder cell shows the image or text, never both, so it can't run under text.
- A direct placement lost: Neovim scrolls a window with insert and delete line, which leave a direct placement behind,
  and placing one moves the terminal's cursor behind Neovim's back.
- A relative placement moves with the canvas's placeholder cells, which never scroll, and `z=-1` puts it above the
  cells' background and below their text.
- No line lost: it leaves the spot to the gutter alone.
- The line takes the tint of changed words (`sp` of `IterDiffAddLine` and `IterDiffDeleteLine`, from the background
  of `IterDiffAddText` and `IterDiffDeleteText`, else of the row groups). A line this thin needs a stronger tint than
  the rows' to stand out, and the word tint is the stronger one in iter's own colours and in Black Atom's: 30 to 65 of
  255 away from the background in Neovim's default colorscheme, dark and light, and in Black Atom's default dimmed
  dark, against 30 for diffbandit's line. It keeps that colour while its change is under the cursor; only the band
  takes the stronger tint.
- The ribbon starts in the line's colour at its thin end and turns into the band's colour across the gutter, so the
  line runs into the ribbon without a step.
- The line is a fourteenth of the row thick, about as thick as a terminal underline, in whole pixels and at least one.

## Consequences

- The line shows only in the packed split, where the ribbons show, and only where the graphics probe finds relative
  placements: a placement whose parent doesn't exist, answered with `ENOPARENT`. Elsewhere the thin end alone marks
  the spot. The split without ribbons and the unified layout have none.
- The canvas's virtual placement has the id 1. Its placeholder cells name no placement, since Neovim sends an
  underline colour only together with an underline, and the terminal takes the image's virtual placement for them.
- Sending the canvas's image again deletes the lines and their images, so the lines go out again after every canvas
  send.
- The terminal measures from the canvas's top-left placeholder cell on screen, so iter measures from the first canvas
  cell no float covers. A float over the origin row cuts the line where it covers it. iter places the lines again on
  every gutter draw, `WinNew`, `WinClosed` and `WinResized`. A float placed relative to a window or the cursor has
  its screen position only after a redraw, so iter redraws before it cuts.
- A float that moves without changing its size fires no event, so its cut stays where it was until the next gutter
  draw.
- The popup menu and the message area are not windows, so the line shows through them.
- Descenders draw over the line, as over an underline.
- Enforced by: the `thin line` tests in `tests/test_ui_ribbons.lua`, the thin end and line band tests in
  `tests/test_ribbons.lua`, the probe tests in `tests/test_graphics.lua`, the groups in `tests/test_highlight.lua`, and
  a check by eye against `tests/visual_contract.md` in Rex, Ghostty and kitty: the line, the cover's line and the
  ribbon's start on the same pixel rows in two fonts and cell heights.
