# 8. iter's buffers are addressed with iter:// URIs

- Status: Accepted
- Date: 2026-12-08

## Context

iter's views live in buffers: the status, the review's file tree, the base list, the commits list and the annotation
sidebar. This record decides how those buffers are named and what `:edit` of such a name does. The alternative is names
as labels only, which `iter://review` and the others were before iter #12.

## Decision

Each of iter's buffers carries an `iter://` address as its name, and a `BufReadCmd` on `iter://*` routes an `:edit` to
what the address names.

- An address such as `iter://review/<path>#L42` is something to save, for example as a radar lock, and to open again,
  as octo.nvim and snacks gh do (iter #12).
- Names stay stable across sessions, without buffer numbers (iter #12).

## Consequences

- `:edit` of an address opens or focuses the view it names, in the repository of the current directory.
- `uri()` returns the address under the cursor, and `open_uri()` opens one without command-line escaping.
- iter's buffers stay unlisted, and a restored session gets none of them back.
- Enforced by: the functional tests in `tests/test_uri.lua` and the UI tests that `:edit` addresses, such as
  `tests/test_ui_review.lua`.
