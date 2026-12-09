## About the plugin

This is a Neovim plugin, written in Lua, for Git staging and code review: a status drawer, and a review tab with
annotations, reviewed marks and an export for agents.

Scope, architecture and Lua conventions live in `docs/CONVENTIONS.md`. Read it before changing code.

## Working on an issue

- Open work lives in GitHub issues, milestone `v1`.
- Plan the implementation from the issue's motivation before writing code.
- Create a new file when the code fits no current file or handles one very specific job. Long files are fine; a file
  that handles more than its job is not.

## Tests

- Tests use [mini.test](https://github.com/echasnovski/mini.nvim/blob/main/TESTING.md).
- New behavior gets both kinds of test: functional tests and UI tests.
- Functional tests cover only the functions in a module's API, never local functions.
- UI tests drive a child Neovim and check windows, buffers and screenshots during and after the plugin runs.
- Git repositories in tests are temporary directories, never real repositories.
- Run the suite as `CI=1 just test`. Without `CI`, a missing screenshot reference is written instead of failing.

## Trying a branch

Nik's Neovim loads iter from the folder it starts in when that folder is a worktree (`iter.nvim.worktrees/<name>`), else
from the main checkout. To show him a branch, have him start `nvim` from its worktree; a Neovim already open keeps the
code it started with.

## Skills

- `repo-commit`: any commit.
- `repo-release` and `repo-changelog`: preparing or merging the release-please PR.
- `repo-dep-upgrades`: bumping the pinned mini.nvim or the npm devDependencies.

## Highlight groups

- Adding or changing an `Iter*` group also updates the group table in `README.md`.
- Black Atom themes can define `Iter*` groups in the Neovim adapter, `~/repos/black-atom-industries/black-atom/adapters/nvim`,
  under `lua/black-atom/highlights/plugins/`. A group a theme defines wins over the one iter derives, so check that file
  whenever a group changes and say what it needs.

## Designs

All UI designs live in the "iter.nvim" Design canvas artifact (https://claude.ai/artifact/N3QkZ8nf9AuZvRTnR3geRQ), one
page per milestone. Create and iterate designs there.

An issue that needs a design links the canvas and names the page and boards to open, or says the design is still to do.
A new UI idea whose usefulness is unsettled gets its design first and its issue after.
