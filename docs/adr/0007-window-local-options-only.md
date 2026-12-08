# 7. iter sets window-local options and no global ones

- Status: Accepted
- Date: 2026-12-08

## Context

iter borrows your windows: the drawer shows its diff in the pane above it, and the status sidebar shows its diff in the
window it opened from. Its own panel sits beside them. iter also offers a 'statuscolumn', a tab label and annotation
mappings for your own buffers. This record decides which options and keys iter touches. The alternative is setting
global options such as 'tabline' while iter is open.

## Decision

iter sets the options it needs as window-local values, restores what it changed in your windows, and maps keys in its
own buffers, with one global key while an annotation draft exists.

- A view in a borrowed window saves the window-local options it changes and restores them on every exit path (b5ac3ff).
- The panel sets its window options as local values, so a buffer `:edit` puts there, or a window split from it, starts
  out with your options (0a89bee).
- The tab label is an opt-in `require('iter').tabline()` reading `vim.t.iter_label`, and iter leaves the global 'tabline'
  to you (iter #12).
- iter sets no default mappings outside its own buffers; annotating from any buffer goes through mappings you set
  (iter #28).
- The exception is the draft toggle (`<C-t>`), which hides and shows the annotation float. While a draft exists, it is
  mapped globally in normal mode. Your own mapping of that key is saved and restored, and a disabled toggle key maps
  nothing (`95e2aa1^:docs/renovation.md:548-550`, `tests/test_ui_editor.lua`).

## Consequences

- iter never sets the global 'statuscolumn'; `require('iter').statuscolumn()` is a format you set, and iter's own
  windows set a window-local one.
- The README shows the mappings and options to set for annotations, the statusline, the statuscolumn and the tab label.
- Enforced by: the UI tests in `tests/test_ui_status.lua`, which check that the borrowed window gets its options back,
  and `tests/test_ui_editor.lua`, which checks that the draft toggle leaves no map of iter's behind and gives your
  `<C-t>` back.
