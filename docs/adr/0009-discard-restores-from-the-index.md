# 9. Discard restores from the index only

- Status: Accepted
- Date: 2026-12-08

## Context

`d` discards a file's changes in the status and the review. A file can have a staged part and an unstaged part at
once, and restoring it from `HEAD` would drop both. This record decides what discard restores from.

## Decision

An unstaged row restores from the index, an untracked row deletes only its untracked files, and the Staged column has no
discard.

- Restoring from the index only keeps a file's staged part (`95e2aa1^:docs/renovation.md:436`, d52c908).
- Discard never touches ignored files, and its confirm names the paths (`95e2aa1^:docs/renovation.md:379-380`).

## Consequences

- A staged change leaves the index only by unstaging it first.
- Against a base, discard refuses, as staging does.
- Enforced by: the UI tests in `tests/test_ui_drawer.lua`, such as "discard keeps the staged part of a file", and the
  functional tests in `tests/test_file_actions.lua`.
