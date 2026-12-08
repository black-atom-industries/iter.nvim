# 4. iter renders diffs itself, from git's own hunks

- Status: Accepted
- Date: 2026-12-08

## Context

iter shows diffs in its own buffers, with syntax, word emphasis, a line number rail and expandable context, and stages
from them. It inherited minifugit.nvim's renderer, then used diffs.nvim as a hard dependency for a while (44ef874). This
record decides where the hunks come from and who draws them.

## Options

- **diffs.nvim as a dependency.** A plugin draws the diff, and iter calls it through an adapter.
- **A binary engine, such as libvscode-diff.** It adds moved-code detection and finer word emphasis on long lines.
- **A Lua port of IntelliJ's change matching from diffbandit.nvim.** About 1,600 lines that compute the blocks
  themselves.
- **A pure Lua renderer over git's hunks.** `git diff` gives the hunks, and iter draws them.

## Decision

iter renders diffs in pure Lua, and the hunks always come from `git diff`.

- Staging applies exactly what git produced, and a second engine would only change the display (iter #11).
- diffs.nvim lost because Nik wanted the hard dependency gone
  (`647b755^:handoffs/2026-06-14-diff-renderer-dependency.md`, f724972).
- The binary engine lost: moved code and long lines are not a real problem in reviews yet, and a binary dependency comes
  in only after Nik decides for it (iter #11, f724972).
- The diffbandit.nvim port lost: it matched git's blocks in 87 % of 1,186 file diffs. Of three differing diffs read in
  full, two only moved a blank line and one was not clearly better. Staging would also need patches built from its
  blocks (iter #43).

## Consequences

- `diff.args` accepts only flags that keep hunks `git apply` can take back.
- `iter.diff.view` and `iter.git` read no config; their callers pass the options in, so a staged patch comes from the
  same diff the view shows.
- When the full file contents don't match the diff text (filters, CRLF), only the hunk text is used.
- The diff buffer holds plain code, so a yank gives clean code; row kinds and line numbers show through highlights and
  a `statuscolumn`.
- A diff that reads badly in practice is a reason to look at the alternatives again (iter #11, iter #43).
- Enforced by: the functional tests in `tests/test_diff_parser.lua`, `tests/test_diff_model.lua` and
  `tests/test_diff_patch.lua`.
