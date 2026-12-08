# 2. The review compares a base with the worktree

- Status: Accepted
- Date: 2026-12-08

## Context

The review shows the working changes, or the changes since a base: a branch, a commit picked from the `b` list, or a ref
typed after `:Iter review`. This record decides what the review's two sides are.

## Options

- **A base against the worktree.** The old side is the base's tree, and the new side is the worktree.
- **A range between two commits.** The new side is another commit, as in `git diff a..b`.

## Decision

The old side is the base, and the new side is always the worktree.

- Annotations, reviewed marks and the outdated rule anchor to the worktree, so a range that ends at another commit stays
  out (8bd7aa8).
- The review is about the worktree (iter #18).
- A branch base resolves to its merge-base with `HEAD` on every refresh, so it follows the branch moving (8bd7aa8).
- A picked commit resolves to its parent, so the commit is part of the review (8bd7aa8).
- A typed ref that isn't a branch resolves to that commit itself, git's usual "since" (8bd7aa8).

## Consequences

- Without a base the old side is `HEAD` for a staged file and the index for an unstaged one.
- Against a base, stage, unstage, discard and ignore refuse.
- The commits tab opens the review with a `commit` base on the oldest selected commit, so the new side stays the
  worktree.
- Reviewed marks belong to the base they were made against, and annotations are shared across bases.
- Enforced by: the functional tests in `tests/test_git.lua` and the UI tests in `tests/test_ui_base.lua`.
