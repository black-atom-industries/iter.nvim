# 11. plannotator-tui is the reference for the Rex hand back

- Status: Accepted
- Date: 2026-12-08

## Context

iter hands the review back into the agent's pane in Rex ([ADR 1](0001-iter-reviews-and-hands-back.md)).
[plannotator-tui](https://github.com/plannotator/plannotator-tui) already hands its reviews back in Rex: it finds the
agents in Rex's panes, pastes the feedback and presses Enter, and opens its review in a popup, split or tab that a key
can toggle. This record decides how far iter follows it. Nik decided these points in the planning of iter #46 on
2026-12-08; the reasons below are his.

## Options

- **A design of iter's own.** iter settles discovery, the checks before sending, delivery and placement itself.
- **plannotator-tui as the reference.** Where nothing else is decided, iter does what plannotator-tui does.

## Decision

Where nothing else is decided, iter follows plannotator-tui: the picker order, the checks before sending, paste then
Enter, placement and toggle.

- A design of iter's own lost because plannotator-tui's flow is proven, and Nik's own requests shaped it.

## Consequences

iter differs from plannotator-tui on purpose in these places, each for its own reason:

- Without a target, `H` offers the agents of the current Rex session only (iter #46), where plannotator-tui lists every
  session, because a review of this repository rarely belongs to an agent working elsewhere.
- iter's Rex module binds no keys (iter #46), where plannotator-tui's binds defaults, because everyone binds keys
  differently.
- A review opened for an agent sends to that agent only (iter #46) and is never redirected, because redirecting is a
  case Nik doesn't want to support.
- One key, `H`, sends feedback when there are annotations and an approval when there are none (iter #46), because two
  keys in one button confused more than they helped.
- iter empties the agent's input before the paste, because text left there would go out with the review. A half written
  message is lost, which Nik accepts.
- There is no approve with notes and no annotation marked "fix" or "comment", because they explode the scope; both are
  parked for later.
- A review for an agent reuses a Neovim already open in the agent's session and repository before it opens a pane
  ([ADR 13](0013-a-review-for-an-agent-reuses-an-open-neovim.md)).
- iter hands back in Rex only; tmux, herdr and other multiplexers are out of scope, because Rex is the one Nik uses.
- Enforced by: review.
