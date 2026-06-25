# klox status

Built with the [`creating-k-semantics`](https://github.com/zojize/creating-k-semantics) autonomous loop. The book's chapters are the version layers; each layer is green against its slice of `craftinginterpreters/test/` before the next begins.

## Green snapshot

| Layer (chapter) | Status | Notes |
| --- | --- | --- |
| **1 — Expressions + print** (ch. 7–8) | **partial green: 13/13 pure expr+print tests pass** | numbers (IEEE-double semantics + Java-style stringify), strings (`+` concat), booleans, `nil`, arithmetic/comparison/equality, unary `-`/`!`, truthiness, grouping, `print`, line comments |
| 2 — Variables, assignment, blocks (ch. 8) | not started | env+store layer |
| 3 — Control flow (ch. 9) | not started | if/while/for/logical |
| 4 — Functions, call, return (ch. 10) | not started | control stack |
| 5 — Closures / resolving (ch. 11) | not started | closure captures env |
| 6 — Classes, fields, methods, this (ch. 12) | not started | |
| 7 — Inheritance, super (ch. 13) | not started | |

The harness counts later-chapter features (a `class`/`var`/`fun` appearing inside the operator/number groups) as parse failures until their layer lands — that is the no-regression ledger doing its job, not silent skipping.

## Documented gaps in layer 1 (xfail-style)

- **`number/literals`: `-0`** — IEEE negative zero stringifies to `"0"` (we print `0`); jlox prints `-0`. Needs a sign-of-zero check in `numToString`.
- **`string/literals` (non-ASCII)** — 3-byte UTF-8 string literals round-trip incorrectly across the host↔KORE boundary (the documented "K Strings are UTF-8 bytes" trap). `_decode_k_string` handles fully-UTF-8 output; the input side needs byte-exact alignment.
- **`string/multiline`** — string literals spanning newlines not yet accepted by the token.
- **`comments/only_line_comment*`** — a program that is *only* a comment has no statement; the start symbol needs to accept the empty program.

## Reproduce

```sh
uv sync
uv run kdist build klox-semantics.llvm
git clone --depth 1 https://github.com/munificent/craftinginterpreters vendor/craftinginterpreters
uv run klox vendor/craftinginterpreters/test/operator vendor/craftinginterpreters/test/number \
            vendor/craftinginterpreters/test/string vendor/craftinginterpreters/test/bool \
            vendor/craftinginterpreters/test/nil vendor/craftinginterpreters/test/print
```
