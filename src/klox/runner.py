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

_EXPECT = re.compile(r'// expect: ?(.*)')
_EXPECT_RUNTIME = re.compile(r'// expect runtime error: (.+)')
_EXPECT_ERROR = re.compile(r'// (Error.*)')
_EXPECT_ERROR_LINE = re.compile(r'// \[((java|c) )?line (\d+)\] (Error.*)')
_NONTEST = re.compile(r'// nontest')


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
    detail: str = ''


def run_one(klox: KLox, path: Path) -> Outcome:
    src = path.read_text()
    exp = parse_expectations(src)
    if exp.nontest:
        return Outcome(path, 'skip', 'nontest')
    # Error-handling layers not yet implemented: report honestly, don't fake-pass.
    if exp.runtime_error is not None:
        return Outcome(path, 'skip', 'expects runtime error')
    if exp.compile_error:
        return Outcome(path, 'skip', 'expects compile error')

    res = klox.run(src)
    if res.parse_error is not None:
        return Outcome(path, 'fail', f'unexpected parse error: {res.parse_error.strip()[:200]}')

    actual = res.stdout.splitlines()
    if actual == exp.stdout:
        return Outcome(path, 'pass')
    return Outcome(path, 'fail', f'expected {exp.stdout!r}, got {actual!r}')


def _iter_lox(paths: list[str]) -> list[Path]:
    out: list[Path] = []
    for p in paths:
        path = Path(p)
        if path.is_dir():
            out.extend(sorted(path.rglob('*.lox')))
        elif path.suffix == '.lox':
            out.append(path)
    return out


def main() -> None:
    args = sys.argv[1:]
    verbose = '-v' in args
    paths = [a for a in args if a != '-v']
    if not paths:
        print('usage: klox [-v] <test-dir-or-file> ...', file=sys.stderr)
        raise SystemExit(2)

    klox = KLox()
    files = _iter_lox(paths)
    counts = {'pass': 0, 'fail': 0, 'skip': 0}
    fails: list[Outcome] = []
    for path in files:
        outcome = run_one(klox, path)
        counts[outcome.status] += 1
        if outcome.status == 'fail':
            fails.append(outcome)
        if verbose or outcome.status == 'fail':
            print(f'{outcome.status.upper():4} {path}  {outcome.detail}')

    print(f'\n{counts["pass"]} passed, {counts["fail"]} failed, {counts["skip"]} skipped '
          f'({len(files)} files)')
    raise SystemExit(1 if counts['fail'] else 0)


if __name__ == '__main__':
    main()
