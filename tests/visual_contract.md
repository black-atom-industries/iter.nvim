# Ribbons and images: visual contract

Rules of the split layout's ribbons and of image previews that screenshots can't
check, because a test's child Neovim shows no images. The ribbon designs are the
"Split ribbons" page of the
[iter.nvim canvas](https://claude.ai/artifact/N3QkZ8nf9AuZvRTnR3geRQ): R2 in G2's
5-column gutter. `tests/test_ribbons.lua` and
`tests/test_ui_ribbons.lua` check what can be checked in memory. Check the rest by eye
in a Ghostty-based and a Kitty-based terminal.

## Where they show

- Terminals that answer the graphics query before the device attributes sentinel,
  outside tmux, with `termguicolors`.
- Everywhere else the split keeps its `╱` filler rows and its separator.
- A terminal rejecting an image gets one warning and the same split without ribbons for
  the rest of the session.

## Rows

- Inside a hunk each side keeps its own height, and the shorter side catches up with
  blank rows at the hunk's end
  ([ADR 15](../docs/adr/0015-with-ribbons-each-side-keeps-its-own-height.md)). Hunk
  rows, gap rows, revealed context and file headers stay level on both sides.
- `scrollbind` and `cursorbind` work as in the split without ribbons. Staging and
  annotations take the side of the pane they start in, as ADR 15 describes.
- Filler rows are blank, also in their rail.
- Both sides show the same width of text; an odd cell goes to the new side.

## Gutter

- It is 5 cells wide, in the middle of the new side's rail.
- Both sides' line numbers and signs sit beside it: `288 -` on its left for the old side,
  `+ 289` on its right for the new side. The old pane's text starts at its left edge.
- The rail grows with the digits of the line numbers, and the gutter moves with it.
- The separator between the panes is blank. A cover one cell wide paints each row there
  in the old side's row colour, so a row's tint runs unbroken from the old text through
  its number into the ribbon. The old side's cursor line takes `CursorLine` there too.
- The new pane shows no `~` past the end of the buffer.
- The number of the cursor line stands out on both sides.
- The floats never scroll. Scrolling changes the images only.
- Every float of iter or the user covers it, and the cells show again when that float
  closes.
- It follows height changes of its window, and shows nothing outside it.
- Header rows, hunk rows and gap rows with a background carry it through the gutter. The
  rule between two files runs through it too.
- The gutter and the cover show the background of the new side's rail, `LineNr`'s, else
  `Normal` or, while another window has the focus, `NormalNC`. They show no darker
  stripe in the review tab, the status sidebar or the drawer, focused or not, and after
  a `ColorScheme`.

## Bands

- A change is a run of deleted and added lines. It has one band.
- Each side of a band spans from that side's first changed line to its last.
- Same-size changes are straight, and fade from `IterDiffDelete` to `IterDiffAdd`.
- Sizes that differ slope across the difference in height between the two sides.
- Added lines are a solid `IterDiffAdd` band, narrowing to a thin point on the old side
  that ends in the thin line under the line above. Deleted lines are the same in
  `IterDiffDelete`, narrowing on the new side. The thin point starts in the thin line's
  colour and turns into the band's across the gutter.
- A band's colour looks the same as its row's tint, in Ghostty on macOS too, whose images
  are Display P3.
- Rows with annotations count: bands follow the screen rows, not the line numbers, and
  slope off the window's edge without bending.

## The change under the cursor

- Its rows, their rail and its band take the tint of `IterDiffAddCursor` and
  `IterDiffDeleteCursor`, and its blank filler rows stay blank.
- It follows the side of the cursor: from the pane that lacks a change's lines, the row
  above the spot counts as on the change.
- On a line outside a change nothing changes.
- Every edge between rows, rail and band sits on a cell's edge, so they meet in any font.
- The row under the cursor stands out through its line number and the cursor.

## The thin line

Where a change has lines on one side only, the other side marks the spot
([ADR 16](../docs/adr/0016-a-thin-line-drawn-in-pixels-marks-where-one-side-has-no-lines.md)).

- The row above the spot on that side, its origin row, carries a line along its bottom
  edge across the pane, through its line number and the separator, into the band's thin
  point.
- It is drawn in pixels, under the text and over the row's colour, in `IterDiffAddLine`
  or `IterDiffDeleteLine`, the colour of changed words' tint. The cover draws it through
  the separator. The terminal draws no underline there.
- It keeps its colour while its change is under the cursor.
- The line, the cover's line and the band's thin point are one straight line on the same
  pixel rows, at any font, font size and cell height, in Rex, Ghostty and kitty.
- It is a fourteenth of a row thick, at least one pixel.
- Descenders on the origin row draw over it.
- Every float above the view hides the line where it covers it, and the line shows again
  when that float closes. A float over the top of the gutter moves no line.
- It scrolls with its row, and an origin row out of view shows none.
- A terminal that can't place one image relative to another shows the band's thin point
  alone.
- It stands out from the background as plainly as diffbandit's line does.
- The split without ribbons and the unified layout show no line.

## Images

A changed image file shows its image in the diff where the ribbons show. The designs
are the image boards of the [iter.nvim canvas](https://claude.ai/artifact/N3QkZ8nf9AuZvRTnR3geRQ).
`tests/test_ui_images.lua` checks the rows, the overlays and the escape sequences.
Check the rest by eye, with the fixtures in `tests/fixtures/images/`.

- The image starts at the left edge of its side's text, right of the rail.
- It keeps its aspect: the image of a square file is square on screen.
- It is never larger than the file's own pixels, except that an image smaller
  than a cell fills one cell. It shrinks to its side's width and to the window's
  height, less the header and the label rows.
- In the split layout the old image sits left and the new one right. Both start
  after a blank row under the header, the row of the unified layout's label.
- In the unified layout the `old` label carries the deleted rows' tint, the `new`
  label the added rows'.
- Transparent pixels show the window's background.
- It scrolls with the buffer, and a window, float or the window's edge clips it
  like text.
- It follows a resize of its window, and a font size change at the next show.
- A PNG file the terminal can't decode shows its rows empty, without a warning,
  and ribbons stay on.
- A JPEG, WebP or GIF file shows its header alone until its conversion ends,
  then its image, the first frame of a GIF. An SVG file keeps its text diff, or
  shows `binary` where git diffs it as binary.
