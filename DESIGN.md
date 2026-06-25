# klox — configuration & architecture decisions

Decisions the test suite cannot settle (the skill's *design-decision boundaries*),
recorded with justification. In fully-autonomous mode these are the judge's calls;
each cites the jlox reference (`vendor/craftinginterpreters/java/.../lox/`) it mirrors.

## Configuration cells

```text
<k>       $PGM:Stmts </k>   // the computation
<env>     .Map </env>       // Id  -> Int (location)        — per jlox Environment.values
<store>   .Map </store>     // Int -> Val (the heap)
<fstack>  .List </fstack>   // call stack: frame(K, Map) — saved continuation + env
<output>  "" </output>      // accumulated stdout
<rerror>  "" </rerror>      // runtime-error message ("" = none); set by raise(_)
```

**Nested environment frames, captured by reference — jlox's model exactly.** jlox uses
a linked list of mutable `Environment` objects (`values` map + `enclosing` pointer). We
mirror that directly: the `<store>` maps an integer **env id** to `envFrame(Bindings,
ParentId)` (`Bindings : Id → Val`, `ParentId` = enclosing env id, `-1` = global). The
`<env>` cell holds the *current* env id. A block/call allocates a fresh frame whose
parent is the current/captured env; variable lookup and assignment walk the parent
chain (jlox `Environment.get`/`assign`); `var` mutates the current frame's map.

This reference model is **required for correctness**, not a stylistic choice: a closure
captures its defining env *id* (not a snapshot), so `fun isEven` defined before
`fun isOdd` still sees `isOdd` — both live in the global frame, and the frame is mutated
in place as later globals are defined (`function/mutual_recursion.lox`). A flat
snapshot-the-map model gets static scoping right but **breaks mutual recursion**, which
is why we use frames. Lexical scoping is still exact: `closure/close_over_later_var.lox`
passes because a method's captured frame is the block frame *as of its definition*, and
a later `var a` in that block is a new binding the already-captured chain doesn't see.

**Blocks restore env via the continuation.** `{ Ss } => Ss ~> setEnv(E)` where `E` is
the current env id; `setEnv` pops it back after the block. Frames stay live in the
store, so closures created inside the block keep resolving after it ends
(jlox `executeBlock`).

**Functions: closures + a frame stack.** A function value is
`closure(Params, Body, Env, IsInit)` capturing its defining `<env>` (jlox `LoxFunction`
{declaration, closure, isInitializer}). A call pushes `frame(K, Rho)` onto `<fstack>`
(the caller's continuation and env), binds params to fresh locations in the closure's
env, and runs the body followed by an implicit `return nil;`. `return` pops the frame.
(jlox `LoxFunction.call` + the `Return` exception unwinding to `executeBlock`.)

**Method binding = env extension.** jlox `bind` makes a new environment defining
`this`; we mirror it by extending the method closure's captured env with `this` →
the instance location. `super` is the enclosing-scope `super` binding jlox installs
when interpreting a class with a superclass.

**Instances are references.** `instance(Int, Class)` points at a fields `Map` held in
the `<store>` at a fresh location, so field mutation is shared across aliases
(jlox `LoxInstance` is a reference type). Classes are immutable values
`class(Name, Super, Methods)` (`Methods : String -> closure`).

## Numbers

Lox has one number type: IEEE-754 double (jlox uses Java `Double`). K `Int` literals
from the lexer promote via `Int2Float(I, 53, 11)`. Stringify mirrors jlox
`stringify` / Java `Double.toString` (integer-valued doubles drop the `.0`), with a K
formatter reflowing K's scientific rendering into Java's decimal style — within the
`[1e-3, 1e7)` magnitude window the suite exercises; outside it, Java switches to
scientific notation and klox does not (see [STATUS.md](STATUS.md) "Known divergences").
Equality on numbers is K's IEEE `==Float`, which differs from Java `Double.equals` on
`NaN` and `-0.0` — also noted there.

## Runtime errors

A runtime error rewrites `<k>` to `.K` (halting) and sets `<rerror>` to jlox's exact
message string (e.g. `Undefined variable 'x'.`). The harness reports stdout produced
*before* the error plus the message — matching jlox, which prints buffered output then
the error. **Source line numbers are not tracked**: K's GLR parser discards layout, so
the evaluator carries no positions; we match jlox's message text, not its `[line N]`
prefix. This is the one deliberate divergence and is documented per-test.

## Static (compile/resolver) errors — the ch. 11 resolver is the one unbuilt layer

Parse errors surface as a `LoxParseError` from the generated parser, so every *syntactic*
compile error is caught. jlox's *resolver* (chapter 11) is a separate static pass that
additionally (a) binds each variable reference to a fixed lexical depth and (b) reports
*semantic* compile errors — `this`/`super`/`return` in the wrong place, duplicate locals,
read-var-in-its-own-initializer, self-inheritance.

klox does **not** model the resolver. Scoping uses the dynamic frame chain above, which
is exact except for forward references (a closure naming a variable declared later in an
enclosing scope) — the precise case the resolver exists to fix. This is a deliberate,
documented gap (a whole layer of its own), not an oversight; see [STATUS.md](STATUS.md)
for the exact 3 behavioral + 22 static-error tests it accounts for.
