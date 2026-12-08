# 5. Review state lives per branch in Neovim's data directory

- Status: Accepted
- Date: 2026-12-08

## Context

Annotations, reviewed marks and the branch's base outlive a Neovim session. Several Neovims, and agents, can read and
write them at once. This record decides where that state lives and how it is keyed. The alternative is a store per
worktree, which the shared key rules out. Its file is
`stdpath('data')/iter/<main worktree basename>-<first 8 hex of sha256 of git-common-dir>/<branch>.json`.

## Decision

Each branch of a repository has one store file in Neovim's data directory, keyed by the repository's git common dir.

- The key comes from `git rev-parse --git-common-dir`, so linked worktrees share one store
  (`95e2aa1^:docs/renovation.md:361-362`).
- A detached HEAD uses `HEAD.json`, a name no branch can have (`95e2aa1^:docs/renovation.md:363`).
- Writes re-read the file and merge by annotation id under a lock file, because two Neovim instances writing in the same
  millisecond can lose a change (iter #13, bb79fe3).
- A draft saves only on the branch it opened on, since the store file follows the branch and the anchor's lines don't
  (0c46b2a).

## Consequences

- Switching branches switches the annotations, reviewed marks and base to that branch's file.
- On a detached HEAD a picked base applies to the open review only, since every detached checkout shares one store
  file.
- The review and the buffer marks read through one cache per root, read again when the file's stat or HEAD changes.
- Enforced by: the functional tests in `tests/test_store.lua`.
