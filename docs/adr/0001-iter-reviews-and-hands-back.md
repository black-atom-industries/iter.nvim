# 1. iter stages, reviews and hands back; it never commits or talks to a host

- Status: Accepted
- Date: 2026-12-08

## Context

iter joins a minimal status menu from minifugit.nvim, tuicr's one-scroll review with annotations, reviewed marks and an
export for agents, and annotator.nvim's annotations in normal buffers. This record decides what iter does itself and
what stays with other tools. iter #36 proposed a hand back through the store file, where an agent reads the notes and
writes replies; it closed as superseded by iter #46.

## Options

- **Git actions in iter.** Commit, amend, reword, fixup, push and pull get menus of their own in iter.
- **Git actions in a Git plugin.** iter stages, unstages and discards; committing and remote sync stay with a Git plugin
  such as mini.git.
- **Hand back through the clipboard only.** The export goes to the clipboard, and sending the review straight to an
  agent pane is out of scope.
- **Hand back into the agent's pane in Rex.** The feedback or the approval arrives in the agent's Rex pane as its next
  message.

## Decision

iter stages, reviews and annotates, and hands the review back through the clipboard or straight into the agent's pane in
Rex; committing, remote sync and hosts stay outside iter.

- Commit, amend, reword, fixup, push and pull stay with a Git plugin's `:Git`, because each Git flag would need its own
  menu in iter (`95e2aa1^:docs/renovation.md:74-75`).
- iter reviews a checked-out branch against a base and never talks to a host, so hosted pull requests stay outside it
  (8bd7aa8).
- The clipboard-only rule lost because handing a review back took a yank, a switch to the agent's pane and a paste, and
  an approval was typed by hand (iter #46).
- In Rex the review knows the agent's pane, so the feedback or the approval arrives there as the agent's next message, as
  plannotator-tui shows (iter #46).

## Consequences

- Jujutsu and Mercurial, merge conflict resolution, branch management, stash and annotation types are out of scope.
- The README sends committing, pushing and pulling to a Git plugin such as mini.git.
- The ahead and behind counts read the upstream as last fetched, since iter never fetches.
- Enforced by: review.
