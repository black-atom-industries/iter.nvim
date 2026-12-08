# 12. The Rex connection is a thin Rex module, and Neovim does the work

- Status: Accepted
- Date: 2026-12-08

## Context

A Rex key on an agent's pane, or the agent itself, opens a review aimed at that pane. Rex runs actions that Lua modules
in its config define. This record decides what iter puts into Rex and where the work happens. Nik decided this in the
planning of iter #46 on 2026-12-08; the reasons below are his.

## Options

- **An iter CLI.** A program of iter's own that keys and agents call to open a review.
- **A thin Rex module.** `:Iter rex install` writes a Rex module with the action `iter_review`, and Neovim does the
  work it hands over.

## Decision

The Rex connection is a thin Rex module with the action `iter_review`, written by `:Iter rex install`, and Neovim does
the work.

- An iter CLI lost because `rex do iter_review` already is one.
- The module stays thin, as plannotator-tui's `annotate.lua` does: it handles the popup toggle and starts the review
  in Neovim (plannotator-tui, `crates/plannotator-tui/src/rex/annotate.lua`).
- The module binds no keys (iter #46), because everyone binds keys differently.

## Consequences

- An agent asks for a review by running `rex do iter_review` from its own shell, and its pane becomes the target
  (iter #46).
- You load the module once from your Rex `init.lua` and bind `iter_review` to a key yourself; the README shows how
  (iter #46).
- Placement, reuse and toggle have defaults in the module's `setup`, and each key or `rex do` call can override them
  (iter #46).
- `:checkhealth iter` reports a missing or outdated module, and an outdated module warns once when it opens a review
  (iter #46).
- Enforced by: review.
