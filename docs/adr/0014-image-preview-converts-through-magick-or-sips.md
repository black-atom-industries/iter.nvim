# 14. Image preview converts through magick or sips

- Status: Accepted
- Date: 2026-12-10

## Context

The diff shows a binary image file as the image itself, sent to the terminal as a PNG file through the Kitty graphics
protocol. JPEG, WebP and GIF files need turning into PNG files first, and the renderer is pure Lua
([ADR 4](0004-iter-renders-diffs-from-gits-hunks.md)). This record decides what does the conversion, and which formats
it takes. The files come from the repo under review, so their content is untrusted.

## Options

- **ImageMagick's `magick`.** Reads every one of the formats on every platform it is installed on.
- **macOS `sips`.** Ships with macOS, so it needs no install there.
- **ImageMagick's legacy `convert`.** The name ImageMagick 6 used, which ImageMagick 7 keeps only as a deprecated alias.
- **A decoder in Lua.** iter reads each format itself.

## Decision

iter converts JPEG, WebP and GIF files through the executable ones of `magick` and `sips`, in that order, and without
either it previews PNG files only. SVG files stay out.

- `magick` comes first because it reads every format on every platform. It takes the first frame of an animation
  (`[0]`), and a coder prefix from the file's signature (`jpeg:`, `gif:`, `webp:`) keeps it from choosing a coder, such
  as MVG or MSL, by the content. Resource limits (`-limit area 128MP -limit disk 1GiB`) bound what an untrusted file
  can cost.
- `sips` covers a Mac without ImageMagick at no install cost, and gets its go when `magick` fails on a file.
- SVG stays out because a converter renders what an untrusted repo puts in it: an SVG file can make ImageMagick embed
  local files (`<image xlink:href="/abs/path">`) or fetch remote URLs. An SVG file keeps its text diff, or shows
  `binary` where git diffs it as binary.
- The legacy `convert` lost because its name clashes with other programs and ImageMagick 7 deprecates it.
- A decoder in Lua lost: three formats are far more code than one spawn, and the result is only a preview.
- The converter is optional, so its absence leaves the file as `binary`, as it shows without images.

## Consequences

- A conversion runs in the background with `vim.system` and a 30 second timeout, and never blocks the render; the file
  shows its header alone until the PNG file is there, then the view refits (iter #51).
- Each version converts once: its PNG file lands in `stdpath('cache')/iter/images` under the SHA-256 of its bytes. A
  version every converter fails on is logged and stays failed for the session.
- A converted PNG file over the 16 MB limit leaves its side out, as a source over it does.
- iter looks for the converters once per session; `:checkhealth iter` names the first one it found, or says there is
  none, as info.
- Tests convert through fake `magick` and `sips` scripts in `tests/bin`, so CI needs no ImageMagick.
- Enforced by: `tests/test_graphics_convert.lua`, `tests/test_diff_images.lua`, `tests/test_ui_images.lua` and review.
