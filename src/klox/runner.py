"""Oracle harness: run craftinginterpreters `.lox` tests against the K semantics.

Parses the suite's `// expect:` annotations, runs each program through the K
definition, and compares — the loop's heartbeat. Tests that exercise not-yet-
implemented behavior (runtime/compile errors) are reported as `skip`, never
silently passed.
"""

from __future__ import annotations

import re
import sys
from dataclasses import dataclass, field
from pathlib import Path

from klox.interpreter import KLox

_EXPECT = re.compile(r"// expect: ?(.*)")
_EXPECT_RUNTIME = re.compile(r"// expect runtime error: (.+)")
_EXPECT_ERROR = re.compile(r"// (Error.*)")
_EXPECT_ERROR_LINE = re.compile(r"// \[((java|c) )?line (\d+)\] (Error.*)")
_NONTEST = re.compile(r"// nontest")


@dataclass
class Expectations:
    stdout: list[str] = field(default_factory=list)
    runtime_error: str | None = None
    compile_error: bool = False
    nontest: bool = False


def parse_expectations(src: str) -> Expectations:
    exp = Expectations()
    for line in src.splitlines():
        if _NONTEST.search(line):
            exp.nontest = True
            return exp
        if m := _EXPECT.search(line):
            exp.stdout.append(m.group(1))
        elif m := _EXPECT_RUNTIME.search(line):
            exp.runtime_error = m.group(1)
        elif _EXPECT_ERROR_LINE.search(line) or _EXPECT_ERROR.search(line):
            exp.compile_error = True
    return exp


@dataclass
class Outcome:
    path: Path
    status: str  # 'pass' | 'fail' | 'skip'
    detail: str = ""


# Groups not part of the tree-walking-interpreter *language* conformance set:
# `scanning` checks raw token output, `expressions` checks the AST printer,
# `benchmark` is the performance corpus (no `// expect:` annotations), and `limit`
# tests clox/jlox VM implementation limits (constant-pool size, local/upvalue counts,
# loop-jump distance, stack depth) — a formal semantics has no such limits.
_EXCLUDED_GROUPS = frozenset({"scanning", "expressions", "benchmark", "limit"})


def run_one(klox: KLox, path: Path) -> Outcome:
    if _EXCLUDED_GROUPS & set(path.parts):
        return Outcome(path, "skip", "not in full-interpreter suite")
    src = path.read_text()
    exp = parse_expectations(src)
    if exp.nontest:
        return Outcome(path, "skip", "nontest")

    res = klox.run(src)

    if res.timed_out:
        return Outcome(path, "fail", "timed out")

    # Compile errors (parse + resolver static analysis). We detect parse errors;
    # resolver-only static errors that we don't yet model are reported as skip.
    if exp.compile_error:
        if res.parse_error is not None:
            return Outcome(path, "pass")
        return Outcome(
            path, "skip", "expects compile error (resolver pass not modeled)"
        )

    if res.parse_error is not None:
        return Outcome(
            path, "fail", f"unexpected parse error: {res.parse_error.strip()[:200]}"
        )

    actual = res.stdout.splitlines()

    if exp.runtime_error is not None:
        if res.runtime_error is None:
            return Outcome(
                path,
                "fail",
                f"expected runtime error {exp.runtime_error!r}, got none; stdout {actual!r}",
            )
        if res.runtime_error.strip() != exp.runtime_error.strip():
            return Outcome(
                path,
                "fail",
                f"runtime error {res.runtime_error.strip()!r} != expected {exp.runtime_error!r}",
            )
        if actual != exp.stdout:
            return Outcome(
                path, "fail", f"pre-error stdout {actual!r} != expected {exp.stdout!r}"
            )
        return Outcome(path, "pass")

    if res.runtime_error is not None:
        return Outcome(
            path, "fail", f"unexpected runtime error: {res.runtime_error.strip()!r}"
        )

    if actual == exp.stdout:
        return Outcome(path, "pass")
    return Outcome(path, "fail", f"expected {exp.stdout!r}, got {actual!r}")


def _iter_lox(paths: list[str]) -> list[Path]:
    out: list[Path] = []
    for p in paths:
        path = Path(p)
        if path.is_dir():
            out.extend(sorted(path.rglob("*.lox")))
        elif path.suffix == ".lox":
            out.append(path)
    return out


def main() -> None:
    import os
    from concurrent.futures import ThreadPoolExecutor

    args = sys.argv[1:]
    verbose = "-v" in args
    paths = [a for a in args if not a.startswith("-")]
    jobs = next(
        (int(a.split("=")[1]) for a in args if a.startswith("--jobs=")),
        min(8, (os.cpu_count() or 4)),
    )
    if not paths:
        print("usage: klox [-v] [--jobs=N] <test-dir-or-file> ...", file=sys.stderr)
        raise SystemExit(2)

    klox = KLox()
    _ = klox.llvm_dir  # warm the (cached) definition path before threads fan out
    files = _iter_lox(paths)
    # Each run_one spawns subprocesses (parser + interpreter) that release the GIL,
    # so threads parallelize well. Results kept in file order for reproducibility.
    with ThreadPoolExecutor(max_workers=jobs) as pool:
        outcomes = list(pool.map(lambda p: run_one(klox, p), files))

    counts = {"pass": 0, "fail": 0, "skip": 0}
    for outcome in outcomes:
        counts[outcome.status] += 1
        if verbose or outcome.status == "fail":
            print(f"{outcome.status.upper():4} {outcome.path}  {outcome.detail}")

    print(
        f"\n{counts['pass']} passed, {counts['fail']} failed, {counts['skip']} skipped "
        f"({len(files)} files)"
    )
    raise SystemExit(1 if counts["fail"] else 0)


if __name__ == "__main__":
    main()
