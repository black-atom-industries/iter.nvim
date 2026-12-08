# 10. The parent branch is inferred

- Status: Accepted
- Date: 2026-12-08

## Context

The base list's first row is the merge base with the parent branch, the branch the current one was created from. Git
records no parent for a branch. A `diff.base` option and a base-branch detection from `origin/HEAD`, `main` or `master`
once fed a Branch column and left with it (iter #18). This record decides how iter finds the parent.

## Decision

`git.parent_branch` infers the parent: the reflog's `Created from` line when that ref still exists, else the candidate
whose merge base with `HEAD` is the fewest commits back.

- The merge base with the parent branch is what a pull request shows (README, the base list).
- The reflog's branch counts only when it is not the same branch on a remote and does not contain `HEAD`. A branch
  checked out from its remote twin named that twin as its parent, and the first base compared the pull request with
  itself (f3c8777).
- Candidates are the local branches and the remote default branch. Branches that contain `HEAD` don't count, and ties go
  to the default branch, then to a local branch over a remote one (8bd7aa8).

## Consequences

- The default branch is the target of `origin/HEAD`, else `main`, else `master`.
- On the default branch there is no parent: the base list presets working changes and offers the merge base with the
  upstream after it, which shows what isn't pushed yet.
- Enforced by: the functional tests of `parent_branch()` in `tests/test_git.lua`.
