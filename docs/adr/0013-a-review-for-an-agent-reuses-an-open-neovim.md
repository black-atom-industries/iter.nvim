# 13. A review for an agent reuses an open Neovim before opening a pane

- Status: Accepted
- Date: 2026-12-08

## Context

`iter_review` opens a review aimed at the agent's pane ([ADR 12](0012-the-rex-connection-is-a-thin-rex-module.md)).
A Neovim may already run in the agent's Rex session, in the same repository. This record decides whether the review
opens there or in a new pane. The alternative is a new Neovim for every review.

## Decision

`iter_review` uses a Neovim already open in the agent's Rex session and repository, and opens a new Neovim in a popup,
split or tab only when there is none.

- This is the behaviour iter #46 settles for `iter_review`; plannotator-tui opens a pane of its own for each review.
- A Neovim counts only when it takes the review. One that holds a review for another agent, fails the call, or doesn't
  answer in time counts as no Neovim, so a review opened for an agent sends to that agent only (iter #46,
  [ADR 11](0011-plannotator-tui-is-the-reference-for-the-rex-hand-back.md)).
- A review in a popup reuses no other Neovim: each popup is a Neovim of its own, and toggles like any Rex popup, one per
  tab (iter #46).
- Reuse is a default in the module's `setup`, and each key or `rex do` call can override it (iter #46).

## Consequences

- After an approval, a reused Neovim closes its review tab and keeps running; a Neovim opened for the review quits
  (iter #46).
- Enforced by: review.
