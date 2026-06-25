# klox — an executable K semantics of Lox

A formal [K-Framework](https://kframework.org/) semantics of **Lox** (the language from Bob Nystrom's *Crafting Interpreters*), built **test-first** against Lox's own reference test suite. A worked, non-stack-based example of the [`creating-k-semantics`](https://github.com/zojize/creating-k-semantics) method.

## Why Lox

It has all three oracles the method requires, for free:

- **Spec** — the book, with a clear grammar; features land **chapter by chapter**.
- **Conformance suite** — `craftinginterpreters/test/`: 265 `.lox` programs with `// expect:` annotations, grouped by feature.
- **Reference implementation** — `jlox` (Java) and `clox` (C).

…and it's a normal imperative + OO language (variables, lexical scope, closures, control flow, functions, classes), so the K semantics exercises the env+store, closure, control-stack, and resolver patterns — not a stack machine.

## Layout

```text
src/klox/kdist/lox-semantics/lox.k   the K semantics
src/klox/kdist/plugin.py             kdist build target (kompile via pyk, not the CLI)
src/klox/interpreter.py              pyk harness: parse → llvm_interpret → read KORE AST
src/klox/runner.py                   oracle runner over the // expect: suite
```

## Build & test

```sh
uv sync
uv run kdist build klox-semantics.llvm
git clone --depth 1 https://github.com/munificent/craftinginterpreters vendor/craftinginterpreters
uv run klox vendor/craftinginterpreters/test/operator
```

## Status

Built layer by layer (the chapters are the version layers). See `STATUS.md` for the current green snapshot per chapter.
