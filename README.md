# klox — an executable K semantics of Lox

A formal [K-Framework](https://kframework.org/) semantics of **Lox** (the language from Bob Nystrom's *Crafting Interpreters*), built **test-first** against Lox's own reference test suite. A worked, non-stack-based example of the [`creating-k-semantics`](https://github.com/zojize/creating-k-semantics) method.

## Why Lox

It has all three oracles the method requires, for free:

- **Spec** — the book, with a clear grammar; features land **chapter by chapter**.
- **Conformance suite** — `craftinginterpreters/test/`: 265 `.lox` programs with `// expect:` annotations, grouped by feature.
- **Reference implementation** — `jlox` (Java) and `clox` (C).

…and it's a normal imperative + OO language (variables, lexical scope, closures, control flow, functions, classes, inheritance), so the K semantics exercises the env+store, closure, and control-stack patterns — not a stack machine.

## Status — 215 / 265 conformance

```text
uv run klox vendor/craftinginterpreters/test/   →   215 passed, 3 failed, 47 skipped
```

Every chapter layer from statements & state through inheritance is **green**: variables &
scope, `if`/`while`/`for`, `and`/`or`, functions/closures (incl. mutual recursion),
classes/fields/methods/`this`/`init`, and inheritance/`super`. Numbers are IEEE doubles
with jlox-faithful stringify; runtime errors carry jlox's exact messages.

The one unbuilt layer is the chapter-11 **resolver** (static variable binding + static
compile errors); it accounts for the 3 failures and 22 of the skips. The other 25 skips
are groups outside the language-conformance set (`scanning`, `expressions`, `benchmark`,
`limit`). See [STATUS.md](STATUS.md) for the per-chapter table and the exact gap, and
[DESIGN.md](DESIGN.md) for the configuration and the scoping-model decision.

## Layout

```text
src/klox/kdist/lox-semantics/lox.k   the K semantics (one file)
src/klox/kdist/plugin.py             kdist build target (kompile via pyk, not the CLI)
src/klox/interpreter.py              pyk harness: parse → llvm interpreter → read KORE AST
src/klox/runner.py                   parallel oracle runner over the // expect: suite
DESIGN.md                            configuration cells + scoping-model rationale
STATUS.md                            per-chapter green snapshot + the documented gap
```

## Build & test

```sh
uv sync
uv run kdist build klox-semantics.llvm
git clone --depth 1 https://github.com/munificent/craftinginterpreters vendor/craftinginterpreters
uv run klox vendor/craftinginterpreters/test/          # whole suite
uv run klox vendor/craftinginterpreters/test/class     # one group
```
