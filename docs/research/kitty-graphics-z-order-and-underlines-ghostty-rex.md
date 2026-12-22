# Font-independent split-ribbon lines: Ghostty and Rex graphics layering

Date: 2026-12-22. Ghostty source read at commit `8f8705b5dd28b6bf67d080ee8d48705e2a3e285f` (main, 2026-12-21), with the release tags v1.2.3, v1.3.1 and v1.4.0 checked for the layering code. Kitty spec read from https://sw.kovidgoyal.net/kitty/graphics-protocol/. Rex facts come from the Superlogical community MCP (docs, changelog, Discord feedback forum). Links in the form `path:line` point at the pinned commit above.

**Legend.** CONFIRMED = read in source or first-party docs. INFERRED = follows from source but not observed running. UNKNOWN = no evidence found.

## Question and candidate

iter.nvim draws a thin line where one diff side has no lines. Today it is a terminal underline plus pixel parts in the ribbon images that meet it at a fixed share of the row height. The candidate: draw the whole line in pixels, as an image placed above the cell background and below the glyphs, so it can run under text.

## Summary

| #   | Question                           | Answer                                                                                                                                                                                                                                                               |
| --- | ---------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 1   | Ghostty three-layer z-index        | Yes, CONFIRMED                                                                                                                                                                                                                                                       |
| 2   | Placeholder placements honor z     | No. Fixed at layer below_text, z = -1, CONFIRMED. A placeholder image cannot sit under text in its own cells, CONFIRMED. A relative placement anchored to a placeholder can: it takes its layer from its own z, CONFIRMED by code reading, no test with a negative z |
| 3   | Decorations over placeholder cells | Yes, drawn on top of the image, CONFIRMED in source (draw order)                                                                                                                                                                                                     |
| 4   | Underline metrics and queries      | Font-derived, no query exists; CSI 16t gives the cell size, CONFIRMED                                                                                                                                                                                                |
| 5   | U+2581 sprite                      | Yes, sprite from cell size, rows `[cell_height - round(cell_height/8), cell_height)`, CONFIRMED                                                                                                                                                                      |
| 6   | Rex renderer                       | Terminal state is libghostty-vt (CONFIRMED, changelog). The renderer is Rex's own (INFERRED from a user's binary inspection and bug patterns). Z-order, relative placements and U+2581 rows: UNKNOWN                                                                 |
| 7   | Direct placements and scrolling    | Pin-anchored, move with SU/SD and output scrolling, cleared by ED 2, CONFIRMED. Neovim scrolls windows with IL/DL, which Ghostty does not apply to images, so a direct placement goes stale, CONFIRMED in both sources                                               |

## 1. Three z-index layers in Ghostty: yes

The kitty spec states the rule: negative z draws under text, and z below INT32_MIN/2 (-1,073,741,824) draws under cells with non-default background colors. So `-1073741824 <= z < 0` sits above every cell background and below the text.

Ghostty implements exactly this split:

- `src/terminal/render.zig:633` `imageLayerFromZ`: `z < minInt(i32)/2` gives `below_background`, `z < 0` gives `below_text`, else `above_text` (doc comment at lines 596-632 states the ranges and the draw order).
- `src/renderer/image.zig:124-126` slices the sorted placements into the three layers.
- `src/renderer/generic.zig:1950-2000` draws in this order: bg color or bg image, `kitty_below_bg` images, opaque cell backgrounds (`cell_bg` pipeline, line 1961), `kitty_below_text` images (line 1972), text (`cell_text` pipeline, line 1977), `kitty_above_text` images (line 1999).
- The older releases use the same boundaries: v1.3.1 `src/renderer/image.zig:377-390` (`bg_limit = minInt(i32) / 2`, text limit 0), v1.2.3 `src/renderer/generic.zig:1737-1742`.

An image with z = -1 is therefore drawn above a cell's non-default background and below its glyphs. A default-background cell is also covered, because the default background is a full-screen pass drawn before all images (`generic.zig:1930-1948`).

Sources: https://github.com/ghostty-org/ghostty/blob/8f8705b5dd28b6bf67d080ee8d48705e2a3e285f/src/terminal/render.zig#L596-L640, https://github.com/ghostty-org/ghostty/blob/8f8705b5dd28b6bf67d080ee8d48705e2a3e285f/src/renderer/image.zig#L120-L127, https://github.com/ghostty-org/ghostty/blob/8f8705b5dd28b6bf67d080ee8d48705e2a3e285f/src/renderer/generic.zig#L1950-L2000.

## 2. Placeholder (virtual) placements and z: fixed layer, never under same-cell text

Virtual placements ignore the z key. The placeholder iterator hardcodes the layer for every placeholder run:

```zig
.layer = .below_text,
.z = -1,
```

(`src/terminal/render.zig:764-765`, same lines in v1.4.0; v1.3.1 `src/renderer/image.zig:511` and v1.2.3 `src/renderer/generic.zig:1801` carry the same `.z = -1`.) Direct placements take their layer from `imageLayerFromZ(p.z)` (`render.zig:2495`).

So a placeholder image always sits between cell backgrounds and glyphs. That is the layer we want, but it covers only cells that hold the placeholder character. The shaper turns a placeholder cell into a blank: `src/font/shaper/run.zig:277-281` adds `' '` for `U+10EEEE`, and `run.zig:341-349` resolves the font index for a placeholder as a space. A cell shows either the placeholder or text, never both. Conclusion: a placeholder image cannot run under text that shares its cells. A line under text needs a placement that is not a placeholder run. CONFIRMED for Ghostty.

**Relative placements remove the sync problem.** The kitty spec (added in 0.31.0) lets a placement be positioned relative to a virtual placement: `a=p,i=<id>,p=<pid>,P=<parent image>,Q=<parent placement>,H=<cols>,V=<rows>`. The spec names this use: a single transparent-pixel image shown through a Unicode placeholder "moves around naturally with the text, the real image(s) can base their position relative to the placeholder". With a virtual parent, the origin is the minimum x and minimum y over all placeholder cells that refer to it. A relative placement never moves the cursor. Ghostty implements it:

- `src/terminal/render.zig:260-280` (doc block "Kitty Graphics Relative Placements"): a chain that starts at a virtual placement is drawn from the top-left corner of that placement's placeholder cells; if none of those cells is in the captured rows, the image is not drawn.
- The child is a normal placement, so `template(...)` sets `.layer = RenderState.imageLayerFromZ(p.z)` from the child's own z (`render.zig:2495`). A child with z = -1 is therefore drawn in `below_text`: above cell backgrounds, below glyphs, and it may span text cells. CONFIRMED by reading the code. The existing tests only use `z = 5` (`src/renderer/image.zig:1058-1135`; `render.zig:4845` asserts `above_text`); no test uses a negative z on a child.
- The anchor is recomputed from the placeholder cells on every update, so a child follows the placeholder text when the text moves (`render.zig:2006`, "These move when cells change"). The test in `image.zig:1058-1135` places placeholder cells at (1, 1) and (3, 2), adds a child with offset (1, 2), and expects it at (2, 3). The test in `render.zig:4813-4870` shows that a new placeholder cell further left moves the child.
- Several placeholder runs: the anchor is the minimum column and minimum row over all of them, even where no cell sits (`render.zig:4813-4815`). A placeholder block partly scrolled off keeps the cells still in the captured rows as the anchor. INFERRED from the doc text, not tested.
- Parent off-screen: no placeholder cell in the captured rows means the child is not drawn (doc block lines 274-275; test comment at `render.zig:4867`).
- Lifetime: the child is deleted with its parent, and its image is deleted when it has no placements (spec). The parent virtual placement must exist first, or the terminal answers ENOPARENT.

This is the candidate design with the position kept in the text. A ribbon placeholder cell (or a dedicated one-cell transparent image) is the anchor; the line image is a child at z = -1, offset by H/V cells and X/Y pixels. The mechanism is CONFIRMED in Ghostty source and UNTESTED at runtime.

Sources: https://github.com/ghostty-org/ghostty/blob/8f8705b5dd28b6bf67d080ee8d48705e2a3e285f/src/terminal/render.zig#L740-L790, https://github.com/ghostty-org/ghostty/blob/8f8705b5dd28b6bf67d080ee8d48705e2a3e285f/src/font/shaper/run.zig#L275-L282.

## 3. Decorations over placeholder cells: yes, drawn on top

`src/renderer/generic.zig` adds underline and overline cells in the same loop as text (`3261-3270`: "We draw underlines first so that they layer underneath text"). Only the `invisible` flag skips decorations (lines 3238-3242). Nothing in the renderer special-cases the placeholder (a grep for "placeholder" in `generic.zig` finds nothing). Underline sprites go into the `cell_text` pass, which runs after `kitty_below_text`, so an underline on a placeholder cell is painted over the image.

Two details that matter for iter:

- The underline color is `style.underlineColor(palette) orelse fg` (`generic.zig:3264-3269`). On a placeholder cell the foreground color encodes the image id and SGR 58 encodes the placement id (kitty spec), so an underline there gets the image-id color unless SGR 58 is set, and then the placement-id color.
- INFERRED, not run: visually this means an underline on placeholder cells paints over the ribbon image in the id color. The statement follows from draw order, no screenshot was taken.

Sources: https://github.com/ghostty-org/ghostty/blob/8f8705b5dd28b6bf67d080ee8d48705e2a3e285f/src/renderer/generic.zig#L3236-L3272, https://github.com/ghostty-org/ghostty/blob/8f8705b5dd28b6bf67d080ee8d48705e2a3e285f/src/renderer/generic.zig#L3374-L3412.

## 4. Underline position and thickness: font-derived, no query

How Ghostty computes them (`src/font/Metrics.zig`):

- `calc` (line 227): `cell_height = round(face line height)`; `cell_baseline` centers the face in the rounded cell; `underline_thickness = max(1, ceil(face.underlineThickness()))` (line 298); `underline_position = round(top_to_baseline - face.underlinePosition())` (line 300). `FaceMetrics.underlinePosition` reads the font's own value and falls back to `-underlineThickness()` when the font has none (lines 206-211).
- `adjust-underline-position` and `adjust-underline-thickness` are config modifiers applied after `calc` (`src/config/Config.zig:447-450`, "Increase to move underline DOWN").
- `adjust-cell-height` also moves the underline: `Metrics.apply` adds the top share of the height change to `underline_position` (`Metrics.zig:398`).
- The underline sprite is drawn at `min(underline_position, height + padding_y - thickness)`, where the canvas reaches a quarter cell below the cell (`src/font/sprite/draw/special.zig:13-37`). It can leave the cell box.
- Box-drawing line thickness also copies the underline thickness (`Metrics.zig:319`, `box_thickness = underline_thickness`), so box drawing is font-dependent in thickness, though centered in the cell.

Query: none. A grep for `underline_position` over all of `src/` finds it only in `src/font/*`. No escape sequence, DECRQSS reply or XTGETTCAP entry exposes it. CONFIRMED by exhaustive grep.

CSI 14t / 16t: yes. `src/terminal/size_report.zig:59-73` encodes `CSI 14 t` as `ESC[4;<height_px>;<width_px>t` (text area) and `CSI 16 t` as `ESC[6;<cell_height>;<cell_width>t`. The values are `Termio.size.cell` (`src/termio/Termio.zig:572-583`), the cell size after font metrics and `adjust-cell-*`. In-band size reports (mode 2048) carry the same data (`src/termio/stream_handler.zig:745`). The cell size is queryable. The underline row is not.

Sources: https://github.com/ghostty-org/ghostty/blob/8f8705b5dd28b6bf67d080ee8d48705e2a3e285f/src/font/Metrics.zig#L206-L211, https://github.com/ghostty-org/ghostty/blob/8f8705b5dd28b6bf67d080ee8d48705e2a3e285f/src/font/Metrics.zig#L227-L320, https://github.com/ghostty-org/ghostty/blob/8f8705b5dd28b6bf67d080ee8d48705e2a3e285f/src/font/Metrics.zig#L336-L400, https://github.com/ghostty-org/ghostty/blob/8f8705b5dd28b6bf67d080ee8d48705e2a3e285f/src/font/sprite/draw/special.zig#L13-L37, https://github.com/ghostty-org/ghostty/blob/8f8705b5dd28b6bf67d080ee8d48705e2a3e285f/src/terminal/size_report.zig#L59-L73.

## 5. Sprite rendering of U+2581 and box drawing: yes, from cell size

Block elements, box drawing and the underline itself come from Ghostty's sprite face, which is drawn procedurally with cell metrics, not from the font. The resolver always returns the sprite face for a codepoint the sprite face covers (`src/font/CodepointResolver.zig:98-99, 139-143`; `src/font/sprite/Face.zig:165-171`).

U+2581 (`src/font/sprite/draw/block.zig:44`, `block(metrics, canvas, .lower, 1, one_eighth)`) goes through `blockShade` (lines 121-150):

```
w = round(cell_width * 1)
h = round(cell_height * 0.125)      // Zig @round: halves round away from zero
y = cell_height - h                  // .bottom alignment
rect(x = 0, y, w, h)
```

It fills pixel rows `[cell_height - h, cell_height)`, the full cell width, with whole-pixel edges. Examples: cell height 16 gives h = 2 (rows 14-15); 18 gives 2; 20 gives round(2.5) = 3 (rows 17-19); 24 gives 3; 28 gives 4; 36 gives round(4.5) = 5. The rows depend only on `cell_height`, which `adjust-cell-height` changes, but not on the font's underline or glyph shapes. CONFIRMED in source, the row table is derived by hand from the formula.

Sources: https://github.com/ghostty-org/ghostty/blob/8f8705b5dd28b6bf67d080ee8d48705e2a3e285f/src/font/sprite/draw/block.zig#L30-L50, https://github.com/ghostty-org/ghostty/blob/8f8705b5dd28b6bf67d080ee8d48705e2a3e285f/src/font/sprite/draw/block.zig#L111-L150, https://github.com/ghostty-org/ghostty/blob/8f8705b5dd28b6bf67d080ee8d48705e2a3e285f/src/font/CodepointResolver.zig#L95-L145.

## 6. Rex

**Terminal state: libghostty-vt.** Rex docs: "a native terminal app, built around the libghostty core" (https://www.superlogical.com/rex/docs/what-is-rex). Changelog: Rex server and apps embed libghostty-vt 1.0.1 (mac/0.1.0-preview.29, server/0.1.0-preview.16) and 1.1.0 (server/1.0.2-preview.3). The Rex server keeps a libghostty terminal per pane, parses the kitty graphics commands, and forwards image data to the clients (feedback post 1571151344830513172, "the server still keeps its own libghostty terminal state"; changelog server/0.1.0-preview.5 "Fully Kitty graphics support").

**Renderer: Rex's own, not Ghostty's.** Evidence, in decreasing strength:

- Changelog mac/0.1.0-preview.19 (2026-10-22): "Kitty graphics now works completely (including animation, unicode placeholders, etc.)". It reads as a Rex client feature, not an upstream renderer.
- Feedback 1573777734746898632 (macOS, completed): a user inspected the Rex binary and reports no libghostty C API symbols (`ghostty_surface_*`) and a Swift module `GhosttyRender` with its own Metal shaders (`text_vertex`, `color_overlay_fragment`, `row_strip_*`, unlike upstream `cell_text_*`, `bg_*`). This is a third-party observation, not first-party documentation.
- Feedback 1579712220193890436 (Windows, completed 2026-12-08, fixed in windows/0.1.1-preview.52): placeholder images vanished on cells with a non-default background. The Rex Windows client drew images under the cell background; Ghostty never does for z = -1. A Rex Windows client with its own layering code had a layering bug.
- Feedback 1570639569773400227 (macOS, deferred): box-drawing strokes are thinner in Rex than in Ghostty, so Rex draws these glyphs differently from Ghostty's sprite face.
- Feedback 1579686296840962091 (Windows, completed): sextants and octants were missing until fixed in windows/0.1.1-preview.52, so the Windows client draws its own built-in glyphs.

**Answers for the open points:**

- z-index layering in Rex macOS: UNKNOWN. No changelog entry, doc page or feedback post mentions z-index layers. A "z-index" search finds only a feature request for overlay layers (1568044869002330112, which asks for alpha and z-index over panes). Test on the real Rex build.
- Unicode placeholders in Rex macOS: work (changelog preview.19; feedback 1565034361361932370, an answer attributed to mitchellh: "Yes it does"). Earlier reports of "not rendered" (1560325663569744022, 1557882982625448057) predate preview.19.
- Placeholders over background colors: fixed on Windows. macOS has no report of this bug, but also no test known.
- SGR 58 underline color: NOT drawn on Rex macOS 1.0.1; underlines take the text color (active request 1583660021290369077, 2026-12-19). The same post confirms Rex has no `adjust-underline-position` or `adjust-underline-thickness`. So in Rex the underline position is whatever Rex's renderer picks, with no user setting, and underline colors are lost. iter's current underline plan breaks there independently of the font.
- Direct placements scroll off wrongly: a user analysis (1573158962122199041, active, includes AI-written analysis, unverified) states that in Rex the part of a direct placement that scrolled off the screen disappears, while Ghostty keeps images whole when they use placeholders.
- ED 2 behavior: Rex frees image data after `ESC[2J` (1571556913425154048, iOS, active). "Clear Terminal" leaves images (1567913313734631434, active).
- Direct placements through Neovim plugins: image.nvim renders nothing in Rex 1.0.1 (1578469967282700399, active, cause unknown).
- Relative placements (`P=`, `Q=`, `H=`, `V=`): no mention in Rex docs, changelog or feedback. UNKNOWN whether Rex supports them. The Rex server runs libghostty-vt, which parses and stores them; the client still has to draw them, and the client renderer is Rex's own.
- Rex docs have no page on kitty graphics, z-index, placeholders or underline metrics (search_docs returned nothing for these terms).

## 7. Direct placements, scrolling and redraws (brief)

CONFIRMED in Ghostty source:

- A direct placement is anchored to a tracked pin (a page row and column), not to a screen coordinate (`src/terminal/kitty/graphics_storage.zig`, `Placement.location = .pin`; `graphics_exec.zig:380-430` `addPlacement`). Scrolling moves the pin, so the image moves with the text (`Terminal.zig:3080-3135`; `graphics_storage.zig:552-705`).
- The spec rule, implemented there: with scroll margins set, only images entirely inside the scrolling region move, and they are clipped when the move crosses a margin (spec "Interaction with other terminal actions"; `graphics_storage.zig:570-576`). Full-screen scrolls move placements with their rows, into scrollback (`graphics_storage.zig:587-592`).
- Erasing text does not delete placements. Only ED 2 and the scroll-clear variant call `clearScreen` (`Terminal.zig:4573, 4644`), plus terminal reset and alternate-screen clearing. Spec: "The other commands to erase text must have no effect on graphics."
- A placement id of 0 makes an internal id, so every `a=p` adds another placement; a non-zero `(image id, placement id)` pair holds one placement, and a new `a=p` with the same pair replaces it (`graphics_storage.zig:513-527`, spec section on placement ids).
- Image data lives under a 320 MB total quota (`graphics_storage.zig:172`). A deleted or evicted image breaks later placements of its id.
- A placement removed by scrolling out of the scrollback is reaped (`Terminal.zig:3192`, `reapGarbagePlacements`).

Neovim and scrolling (CONFIRMED in both sources): `tui_grid_scroll` (`src/nvim/tui/tui.c:1578-1640`, master read 2026-12-22) scrolls a region by moving the cursor to the top row, setting the scroll region when it is not the full screen, and emitting delete-line (`parm_delete_line`) for a forward scroll or insert-line (`parm_insert_line`) for a backward scroll (lines 1613-1625). It does not use SU/SD. Ghostty applies the kitty scroll-with-text rule for SU/SD and index operations only; the comment at `src/terminal/Terminal.zig:3400-3403` says "kitty scrolls images for SD/RI but leaves them alone for IL/DL". So when Neovim scrolls a window, direct (pin-anchored) placements stay on the screen cells where they were, while the text moves. A direct placement drifts away from its text after every window scroll. The plugin would have to delete and re-place every direct placement after each scroll. Placeholder cells are text cells, so they move with the text, and relative placements anchored to them follow.

Also: Neovim redraws write cells and do not touch images. A direct placement stays until the plugin deletes it or ED 2 runs.

Sources: https://github.com/ghostty-org/ghostty/blob/8f8705b5dd28b6bf67d080ee8d48705e2a3e285f/src/terminal/kitty/graphics_storage.zig#L493-L530, https://github.com/ghostty-org/ghostty/blob/8f8705b5dd28b6bf67d080ee8d48705e2a3e285f/src/terminal/kitty/graphics_storage.zig#L552-L710, https://github.com/ghostty-org/ghostty/blob/8f8705b5dd28b6bf67d080ee8d48705e2a3e285f/src/terminal/Terminal.zig#L3080-L3140.

## Design consequences

1. For text-free cells, a placeholder image already sits exactly where the candidate wants it: above backgrounds, below glyphs (Ghostty CONFIRMED). The ribbon bodies fit there.
2. A line that must run under text cannot be a placeholder image and should not be a direct placement: Neovim scrolls with IL/DL, which leaves direct placements behind (Q7). The mechanism that fits is a relative placement with z = -1 whose parent is the ribbon's virtual placement (Q2): it is drawn below the glyphs and above backgrounds, may span text cells, and follows the placeholder text without any position sync from iter. Open: Rex support (UNKNOWN, Q6), behavior when the anchor block is partly scrolled off, and the cost of one extra image and placement per line.
3. Sprite characters sized from the cell, such as U+2581 or U+2594 (Q5), are font-independent in Ghostty, but a sprite character replaces the cell's character, so it can only mark cells that hold no text. It cannot run under text. Whether Rex draws these characters from the cell the same way is UNKNOWN.
4. The line image and the ribbon image can meet at cell edges exactly, because both are sized from the cell pixel size (CSI 16t). They no longer depend on the underline row.
5. Rex needs a live test: a placeholder image below text, a relative placement with z = -1 over a colored background and over text, and U+2581 row height. The renderer is not Ghostty's, so Ghostty source answers do not carry over. Known Rex gaps: no SGR 58 colors, no underline adjust settings, direct-placement scroll-off report, image-over-background bug on Windows.

## Not checked

- The Rex macOS renderer's z-index handling, its sprite rows for U+2581, and its draw order for decorations versus placeholder images were not observed. No Rex binary was run or inspected.
- No Ghostty build was run. The table of U+2581 rows is computed by hand from `block.zig`.
- The Ghostty docs site (ghostty.org) was not used for layering: the config reference text in `Config.zig:429-450` is the same source the site renders. No Ghostty docs page documents kitty z-layers.
- The relative-placement behavior with a negative z on the child is read from code (`template`, `imageLayerFromZ`), not from a test or a run. Relative placements with a partly scrolled-off placeholder block are inferred from the docs.
- Neovim's `tui_grid_scroll` was read from `master` on 2026-12-22. Whether the `xterm-ghostty` terminfo advertises the capabilities `can_scroll` needs (`tui.c:559-561`) was not checked; without them Neovim invalidates and redraws the region and no scroll happens.
