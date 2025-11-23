# Reading paradox contracts

## Summary

This pull request introduces two Clarity smart contracts that model a Schrödinger-style reading list, where books can feel simultaneously "currently reading" and "someday" items.

- `highlight-to-insight-converter` turns raw highlights into scored insights and keeps simple per-book aggregates.
- `bookmark-teleportation-engine` tracks bookmark positions and records how they "teleport" through a book over time.

## What changed

### New contracts

- Added `contracts/highlight-to-insight-converter.clar`
  - Stores highlights keyed by a global `id`.
  - Associates each highlight with a `book-id`, `owner` principal, highlight text, and `insight-score`.
  - Maintains `book-insight-stats` for each `(book-id, owner)` pair so clients can query:
    - total accumulated insight score,
    - active vs. archived highlight counts.
  - Exposes public entrypoints to:
    - add a highlight,
    - update the insight score,
    - archive a highlight.

- Added `contracts/bookmark-teleportation-engine.clar`
  - Maintains a `bookmarks` map keyed by `(book-id, owner)` with current position and move counters.
  - Records discrete moves in `bookmark-moves`, capturing `from`, `to`, and a simple sequence-based timestamp.
  - Supports public entrypoints to:
    - initialize a bookmark for a book,
    - teleport a bookmark to an absolute position within `[0, max-position]`,
    - nudge a bookmark forward by a delta,
    - reset back to the beginning.

### Safety and design choices

- No traits are declared and there are no cross-contract calls.
- Each contract is self-contained and operates only on its own storage.
- Numeric operations (such as insight score changes and bookmark moves) are guarded to avoid invalid ranges where appropriate.
- `clarinet check` passes successfully for both contracts.

### Project layout

- `Clarinet.toml` updated to register both contracts.
- Test scaffolding generated under `tests/` for each contract (left minimal for now).
- `README.md` documents the overall concept, data model, and branch workflow.

## How to run checks

From the project root:

1. Ensure Clarinet is installed.
2. Run:

   - `clarinet check` to validate contract syntax and basic type checks.

Tests can be extended under `tests/` and executed with the configured npm scripts when needed.
