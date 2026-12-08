# 3. Annotations anchor to text, and one rule decides outdated

- Status: Accepted
- Date: 2026-12-08

## Context

An annotation sits on a line, a range, a passage, a deleted line, a file or the whole review. The code under it moves
and changes, by your hand or an agent's. This record decides how an annotation finds its place again, and who decides
that it is outdated.

## Options

- **The stored flag.** Each place that shows an annotation reads the `outdated` flag the store holds.
- **Each place resolves on its own.** The column, the export and the diff view each look for the text themselves.
- **One rule.** One function resolves the annotation against the content it follows, and every place asks it.

## Decision

An annotation anchors to its text, and one function, `iter.annotations.list.line_of`, decides where it is and whether it
is outdated.

- An annotation follows its line when the code moves. When the line can't be found again, the annotation stays and is
  marked outdated (`95e2aa1^:docs/renovation.md:55-56`).
- A passage anchors to its quote, its columns and a little context, because prose keeps a paragraph on one line, so a
  line anchor is too coarse there (iter #35).
- A passage turns outdated when its words are gone or can no longer be told apart (dc23283).
- The stored flag and the places resolving on their own lost. The review header counted the stored flag while the
  picker, the export and the diff view resolved live, and iter #13 gave them one rule.

## Consequences

- The Annotations column, the export, the diff view marks and the buffer marks all decide through `line_of`.
- The stored `outdated` flag is a cache, read only when the content or the text is missing.
- Anchors resolve with one function: an exact block match at the stored lines first, then the match nearest to them.
- Enforced by: the functional tests in `tests/test_anchor.lua` and `tests/test_annotations_list.lua`.
