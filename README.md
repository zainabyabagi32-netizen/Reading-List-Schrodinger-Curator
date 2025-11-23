# Reading-List-Schrodinger-Curator

A Clarinet-based smart contract project for readers whose books are simultaneously **currently reading** and **someday/maybe**. The system models the fuzzy boundary between intention and action: you highlight passages, teleport bookmarks forward, and still somehow do not remember what you read.

## Concept

The project represents a personal reading stack where each book lives in a "Schrödinger shelf" state:

- You are _currently reading_ it.
- You plan to read it _someday_.
- Your bookmark keeps jumping forward even when you do not actually turn pages.
- Your highlights should someday turn into durable insights.

The contracts do **not** perform any cross-contract calls. They are designed as independent lenses over the same conceptual universe.

## Contracts

This project defines two Clarity contracts:

1. **highlight-to-insight-converter**
   - Tracks highlighted passages in books.
   - Lets a reader assign an "insight score" to each highlight.
   - Provides simple aggregation helpers to see which books are generating the most useful highlights.

2. **bookmark-teleportation-engine**
   - Tracks the current bookmark position for a book.
   - Allows the bookmark to "teleport" forward under explicit rules, mimicking how our reading progress often feels detached from real effort.
   - Records a small history of bookmark moves for later reflection.

Both contracts:

- Are written in pure Clarity, with `.clar` extensions.
- Avoid traits and cross-contract calls for simplicity.
- Focus on clean, explicit state and predictable behavior.

## Data Model Overview

### Shared conceptual model (informal)

- A **book-id** is represented as a `uint`.
- A **reader** is represented by a principal (the transaction sender).
- A **highlight** is a short text snippet plus an insight score (`uint`).
- A **bookmark position** is a `uint` representing a logical page or location.

There is no on-chain enforcement of shared IDs between contracts; each contract simply expects clients to use consistent `book-id` values.

## Development Workflow

This project is intended to be developed with [Clarinet](https://docs.hiro.so/clarinet):

1. **Project scaffolding**
   - Created via `clarinet new Reading-List-Schrodinger-Curator`.

2. **Adding contracts (development branch)**
   - `clarinet contract new highlight-to-insight-converter`
   - `clarinet contract new bookmark-teleportation-engine`

3. **Checking contracts**
   - Run `clarinet check` from the project root to validate all `.clar` files.

4. **Testing (optional)**
   - Add JavaScript/TypeScript-based Clarinet tests under the `tests/` directory.
   - Use `npm install` followed by `npm test` (or the configured test script) after initializing dependencies.

## Branching Model

- **main**: Contains the Clarinet project initialization files and this README.
- **development**: Contains the actual Clarity contracts, PR details, and other iterative changes.

Pull requests should be opened from `development` into `main`, with `PR-DETAILS.md` in the repository documenting the intent and scope of changes.

## Running Locally

From the project root:

1. Install dependencies (if not already installed):
   - Clarinet CLI.
   - Node.js (for test tooling).

2. Run basic checks:
   - `clarinet check`

3. (Optional) Extend tests:
   - Add or modify tests in `tests/`.
   - Run `npm test` or `npx vitest` depending on the configured scripts in `package.json`.

## Future Extensions

- Insight decay over time to reflect forgetting.
- Aggregated dashboards of most "alive" books by highlight activity.
- Simple recommendation heuristics based on which books generate high-insight highlights but low bookmark movement.
