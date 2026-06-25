"""The K-in-Python harness for the Lox semantics.

Drives the kompiled definition through the pyk library (parse via the generated
GLR parser, run via ``llvm_interpret``, read results from the KORE AST) — never
the K CLI. See the creating-k-semantics skill's pyk-harness reference.
"""

from __future__ import annotations

from dataclasses import dataclass
from functools import cached_property
from os import getenv
from pathlib import Path
from typing import TYPE_CHECKING

if TYPE_CHECKING:
    from pyk.kore.syntax import Pattern


class LoxParseError(Exception):
    """Raised when the generated parser rejects a program (a Lox compile error)."""


@dataclass(frozen=True)
class RunResult:
    stdout: str
    parse_error: str | None = None
    runtime_error: str | None = None
    timed_out: bool = False


def _llvm_dir() -> Path:
    env = getenv("KLOX_LLVM_DIR")
    if env:
        return Path(env)
    from pyk.kdist import kdist  # pyright: ignore[reportPrivateImportUsage]

    return kdist.get("klox-semantics.llvm")


class KLox:
    @cached_property
    def llvm_dir(self) -> Path:
        return _llvm_dir()

    def parse(self, src: str) -> Pattern:
        from subprocess import CalledProcessError

        from pyk.kore.parser import KoreParser
        from pyk.utils import run_process_2

        parser = self.llvm_dir / "parser_PGM"
        try:
            kore_text = run_process_2([str(parser), "/dev/stdin"], input=src).stdout
        except CalledProcessError as err:
            raise LoxParseError(err.stderr or err.stdout or "parse error") from err
        return KoreParser(kore_text).pattern()

    def run(self, src: str, timeout: float = 15.0) -> RunResult:
        import subprocess

        from pyk.kore.parser import KoreParser
        from pyk.kore.prelude import SORT_K_ITEM, inj, top_cell_initializer
        from pyk.kore.syntax import SortApp

        try:
            pgm = self.parse(src)
        except LoxParseError as err:
            return RunResult(stdout="", parse_error=str(err))

        init = top_cell_initializer(
            {"$PGM": inj(SortApp("SortStmts"), SORT_K_ITEM, pgm)}
        )
        # Run the kompiled LLVM interpreter directly (the same binary llvm_interpret uses),
        # with a wall-clock timeout so a runaway program can't hang the whole suite.
        interp = self.llvm_dir / "interpreter"
        try:
            proc = subprocess.run(
                [str(interp), "/dev/stdin", "-1", "/dev/stdout"],
                input=init.text,
                capture_output=True,
                text=True,
                timeout=timeout,
            )
        except subprocess.TimeoutExpired:
            return RunResult(stdout="", timed_out=True)
        final = KoreParser(proc.stdout).pattern()
        rerror = _decode_k_string(_cell_string(final, "rerror"))
        return RunResult(
            stdout=_decode_k_string(_cell_string(final, "output")),
            runtime_error=rerror or None,
        )


def _decode_k_string(s: str) -> str:
    """K Strings are UTF-8 byte sequences; pyk surfaces them as a Latin-1 view.
    Round-trip back to real Unicode (the documented host<->KORE byte trap)."""
    try:
        return s.encode("latin-1").decode("utf-8")
    except (UnicodeEncodeError, UnicodeDecodeError):
        return s


def _cell_string(pattern: Pattern, name: str) -> str:
    """Find the named cell in the final configuration and return its String value."""
    from pyk.kore.syntax import DV, App

    target = "Lbl'-LT-'" + name + "'-GT-'"

    def walk(p: Pattern) -> str | None:
        if isinstance(p, App):
            if p.symbol == target and p.args and isinstance(p.args[0], DV):
                return p.args[0].value.value
            for arg in p.args:
                found = walk(arg)
                if found is not None:
                    return found
        return None

    return walk(pattern) or ""
