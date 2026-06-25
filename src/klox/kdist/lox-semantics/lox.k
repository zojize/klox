// Lox (Crafting Interpreters) — executable K semantics.
// Mirrors the jlox reference (vendor/craftinginterpreters/java/.../lox/).
// Layers: 1 expressions+print, 2 vars/assign/blocks, 3 control flow, 4 functions.
// Numbers are IEEE doubles (Lox has no integers), so Int literals promote to Float.
// State model: <store> maps an env id to envFrame(bindings, parentId); <env> is the
// current env id. Closures capture an env id (a reference), so globals defined later
// are visible (mutual recursion) — exactly jlox's mutable Environment chain.

module LOX-SYNTAX
  imports UNSIGNED-INT-SYNTAX
  imports BOOL-SYNTAX
  imports ID

  // `//` line comments are layout (ignored by the parser); whitespace too.
  syntax #Layout ::= r"(//[^\\n\\r]*)" [token]
                   | r"([\\ \\n\\r\\t]+)" [token]

  // Lox number literals are unsigned with digits on both sides of the '.'
  // (jlox scanner). K's built-in Float token allows a leading sign, which would
  // swallow the binary +/- in `a+1`; so we use our own token and convert to Float.
  syntax LoxDec ::= r"[0-9]+\\.[0-9]+" [token]
  // Lox strings: any chars except '"' — newlines allowed, NO escape sequences (jlox
  // scanner). K's built-in String token disallows raw newlines and interprets escapes,
  // so we tokenize Lox strings ourselves and convert to a String value at runtime.
  syntax LoxStr ::= r"[\\\"][^\\\"]*[\\\"]" [token]

  syntax Nil ::= "nil"
  syntax Val ::= Bool | Nil
  syntax KResult ::= Val

  syntax Exp ::= Val
               | Int
               | LoxDec
               | LoxStr
               | Id
               | "this"
               | "super" "." Id
               | "(" Exp ")"   [bracket]
               > Exp "(" Exps ")"   [strict(1)]
               | Exp "." Id         [strict(1)]
               > "-" Exp        [strict]
               | "!" Exp        [strict]
               > left:
                 Exp "*" Exp    [seqstrict]
               | Exp "/" Exp    [seqstrict]
               > left:
                 Exp "+" Exp    [seqstrict]
               | Exp "-" Exp    [seqstrict]
               > left:
                 Exp "<" Exp    [seqstrict]
               | Exp "<=" Exp   [seqstrict]
               | Exp ">" Exp    [seqstrict]
               | Exp ">=" Exp   [seqstrict]
               > left:
                 Exp "==" Exp   [seqstrict]
               | Exp "!=" Exp   [seqstrict]
               > left:
                 Exp "and" Exp  [strict(1)]
               > left:
                 Exp "or" Exp   [strict(1)]
               > right:
                 Exp "=" Exp    [strict(2)]

  syntax Exps ::= List{Exp, ","}
  syntax Vals ::= List{Val, ","}

  // Lox grammar distinguishes declarations from statements: a control-flow body is a
  // *statement* (BodyStmt), so a bare `var`/`fun`/`class` cannot be a loop/if body.
  syntax Stmt ::= BodyStmt
                | "var" Id ";"
                | "var" Id "=" Exp ";"   [strict(2)]
                | "fun" Id "(" Params ")" "{" Stmts "}"
                | "class" Id "{" Methods "}"
                | "class" Id "<" Id "{" Methods "}"

  syntax BodyStmt ::= Exp ";"            [strict]
                    | "print" Exp ";"    [strict(1)]
                    | "{" Stmts "}"
                    | "if" "(" Exp ")" BodyStmt                  [strict(1)]
                    // dangling else binds to the nearest if (avoid attaching to the outer)
                    | "if" "(" Exp ")" BodyStmt "else" BodyStmt  [strict(1), avoid]
                    | "while" "(" Exp ")" BodyStmt
                    // for-loop: initializer is a (var-decl or expr) Stmt ending in ';',
                    // or absent (leading ';'); condition and increment each optional.
                    | "for" "(" Stmt ";" ")" BodyStmt
                    | "for" "(" Stmt Exp ";" ")" BodyStmt
                    | "for" "(" Stmt ";" Exp ")" BodyStmt
                    | "for" "(" Stmt Exp ";" Exp ")" BodyStmt
                    | "for" "(" ";" ";" ")" BodyStmt
                    | "for" "(" ";" Exp ";" ")" BodyStmt
                    | "for" "(" ";" ";" Exp ")" BodyStmt
                    | "for" "(" ";" Exp ";" Exp ")" BodyStmt
                    | "return" ";"
                    | "return" Exp ";"   [strict]

  syntax Method  ::= Id "(" Params ")" "{" Stmts "}"
  syntax Methods ::= List{Method, ""}
  syntax Params  ::= List{Id, ","}
  syntax Stmts   ::= List{Stmt, ""}
endmodule

module LOX
  imports LOX-SYNTAX
  imports INT
  imports FLOAT
  imports BOOL
  imports STRING
  imports MAP
  imports LIST
  imports K-EQUAL

  // ===== values =====
  // String and Float are runtime values, never source literals (those are LoxStr/Int/LoxDec).
  // functions: closure(params, body, captured-env-id, name, isInitializer)
  syntax Val  ::= String
                | Float
                | closure(Params, Stmts, Int, String, Bool)
                | builtin(String)

  // an environment frame lives in the store: bindings + parent env id (-1 = none)
  syntax Frame ::= envFrame(Map, Int)

  configuration
    <k> #defineNatives ~> $PGM:Stmts </k>
    <env> 0 </env>
    <store> 0 |-> envFrame(.Map, -1) </store>
    <nextLoc> 1 </nextLoc>
    <fstack> .List </fstack>
    <output> "" </output>
    <rerror> "" </rerror>

  // ===== statement-list sequencing (jlox interpret loop) =====
  rule .Stmts => .K
  rule S:Stmt Ss:Stmts => S ~> Ss

  // numbers are doubles: promote Int literals and convert decimal literals
  rule I:Int => Int2Float(I, 53, 11)
  rule D:LoxDec => roundFloat(String2Float(LoxDec2String(D)), 53, 11)
  syntax String ::= LoxDec2String(LoxDec) [function, total, hook(STRING.token2string)]

  // string literals: strip the surrounding quotes from the raw token (no escape processing)
  rule S:LoxStr => substrString(LoxStr2String(S), 1, lengthString(LoxStr2String(S)) -Int 1)
  syntax String ::= LoxStr2String(LoxStr) [function, total, hook(STRING.token2string)]

  // ===== expression / print statements =====
  rule _:Val ; => .K
  rule <k> print V:Val ; => .K ... </k>
       <output> S => S +String stringify(V) +String "\n" </output>

  // ===== native functions (clock): defined in the global frame at startup =====
  syntax KItem ::= "#defineNatives"
  rule <k> #defineNatives => .K ... </k>
       <env> E </env>
       <store> ... E |-> envFrame(B => B[String2Id("clock") <- builtin("clock")], _) ... </store>

  // ===== variables: declaration, lookup, assignment (jlox Environment) =====
  rule <k> var X:Id ; => .K ... </k>
       <env> E </env>
       <store> ... E |-> envFrame(B => B[X <- nil], _) ... </store>
  rule <k> var X:Id = V:Val ; => .K ... </k>
       <env> E </env>
       <store> ... E |-> envFrame(B => B[X <- V], _) ... </store>

  // lookup: walk the parent chain (jlox Environment.get)
  rule <k> X:Id => lookupVar(E, X) ... </k> <env> E </env>
  syntax KItem ::= lookupVar(Int, Id)
  rule <k> lookupVar(E, X) => {B[X]}:>Val ... </k>
       <store> ... E |-> envFrame(B, _) ... </store>
       requires X in_keys(B)
  rule <k> lookupVar(E, X) => lookupVar(P, X) ... </k>
       <store> ... E |-> envFrame(B, P) ... </store>
       requires notBool (X in_keys(B)) andBool P =/=Int -1
  rule <k> lookupVar(E, X) => raise("Undefined variable '" +String Id2String(X) +String "'.") ... </k>
       <store> ... E |-> envFrame(B, -1) ... </store>
       requires notBool (X in_keys(B))

  // assignment: walk the chain, update where found; returns the value (jlox Environment.assign)
  rule <k> X:Id = V:Val => assignVar(E, X, V) ... </k> <env> E </env>
  syntax KItem ::= assignVar(Int, Id, Val)
  rule <k> assignVar(E, X, V) => V ... </k>
       <store> ... E |-> envFrame(B => B[X <- V], _) ... </store>
       requires X in_keys(B)
  rule <k> assignVar(E, X, V) => assignVar(P, X, V) ... </k>
       <store> ... E |-> envFrame(B, P) ... </store>
       requires notBool (X in_keys(B)) andBool P =/=Int -1
  rule <k> assignVar(E, X, _V) => raise("Undefined variable '" +String Id2String(X) +String "'.") ... </k>
       <store> ... E |-> envFrame(B, -1) ... </store>
       requires notBool (X in_keys(B))

  // ===== blocks: new frame, restored on exit (jlox executeBlock) =====
  rule <k> { Ss } => Ss ~> setEnv(E) ... </k>
       <env> E => N </env>
       <store> Sto => Sto[N <- envFrame(.Map, E)] </store>
       <nextLoc> N => N +Int 1 </nextLoc>
  syntax KItem ::= setEnv(Int)
  rule <k> setEnv(E) => .K ... </k> <env> _ => E </env>

  // ===== logical and/or: short-circuit, returns an operand (jlox visitLogicalExpr) =====
  rule V:Val and E2:Exp => E2  requires isTruthy(V)
  rule V:Val and _:Exp  => V   requires notBool isTruthy(V)
  rule V:Val or  _:Exp  => V   requires isTruthy(V)
  rule V:Val or  E2:Exp => E2  requires notBool isTruthy(V)

  // ===== if / else (jlox visitIfStmt) =====
  rule if ( V:Val ) S          => S    requires isTruthy(V)
  rule if ( V:Val ) _S         => .K   requires notBool isTruthy(V)
  rule if ( V:Val ) S else _S  => S    requires isTruthy(V)
  rule if ( V:Val ) _S else S  => S    requires notBool isTruthy(V)

  // ===== while (jlox visitWhileStmt): re-check condition each iteration =====
  rule while ( B ) S => if ( B ) { S while ( B ) S } else { .Stmts }

  // ===== for: desugar to a scoped init + while (jlox Parser.forStatement) =====
  rule for ( Init:Stmt ; ) S             => { Init while ( true ) S }
  rule for ( Init:Stmt C:Exp ; ) S       => { Init while ( C ) S }
  rule for ( Init:Stmt ; I:Exp ) S       => { Init while ( true ) { S I ; } }
  rule for ( Init:Stmt C:Exp ; I:Exp ) S => { Init while ( C ) { S I ; } }
  rule for ( ; ; ) S             => while ( true ) S
  rule for ( ; C:Exp ; ) S       => while ( C ) S
  rule for ( ; ; I:Exp ) S       => while ( true ) { S I ; }
  rule for ( ; C:Exp ; I:Exp ) S => while ( C ) { S I ; }

  // ===== functions: declaration, call, return (jlox LoxFunction) =====
  // declaration: closure captures the current env id (so recursion + mutual recursion work)
  rule <k> fun F:Id ( Ps:Params ) { Body:Stmts } => .K ... </k>
       <env> E </env>
       <store> ... E |-> envFrame(B => B[F <- closure(Ps, Body, E, Id2String(F), false)], _) ... </store>

  // evaluate arguments left-to-right into a Vals, then dispatch (jlox visitCallExpr)
  syntax KItem ::= evalArgs(Val, Exps, Vals)
                 | evalArgs1(Val, Exps, Vals)
                 | invoke(Val, Vals)
  rule <k> V:Val ( Es:Exps ) => evalArgs(V, Es, .Vals) ... </k>
  rule <k> evalArgs(V, (E:Exp, Es:Exps), Acc) => E ~> evalArgs1(V, Es, Acc) ... </k>
  rule <k> W:Val ~> evalArgs1(V, Es, Acc) => evalArgs(V, Es, appendVal(Acc, W)) ... </k>
  rule <k> evalArgs(V, .Exps, Acc) => invoke(V, Acc) ... </k>

  // call: new frame (parent = captured env), bind params, run body, implicit `return nil;`.
  // An initializer always returns `this` regardless of its return (jlox LoxFunction.call).
  syntax RetMode ::= "retNormal" | retInit(Val)
  syntax KItem ::= callFrame(K, Int, RetMode)
  rule <k> invoke(closure(Ps, Body, CapEnv, _Name, Init), Vs:Vals) ~> K
         => mkBindings(Ps, Vs) ~> Body ~> return nil ; </k>
       <env> Caller => N </env>
       <store> Sto => Sto[N <- envFrame(.Map, CapEnv)] </store>
       <nextLoc> N => N +Int 1 </nextLoc>
       <fstack> Fs => ListItem(callFrame(K, Caller, retModeOf(Init, Sto, CapEnv))) Fs </fstack>
       requires lenParams(Ps) ==Int lenVals(Vs)

  syntax RetMode ::= retModeOf(Bool, Map, Int) [function]
  rule retModeOf(false, _, _)  => retNormal
  rule retModeOf(true, Sto, E) => retInit(getThis(Sto, E))
  syntax Val ::= getThis(Map, Int) [function]
             | getThisF(Frame, Map) [function]
  rule getThis(Sto, E) => getThisF({Sto[E]}:>Frame, Sto)
  rule getThisF(envFrame(B, _), _)   => {B[String2Id("this")]}:>Val  requires String2Id("this") in_keys(B)
  rule getThisF(envFrame(B, P), Sto) => getThis(Sto, P)
       requires notBool (String2Id("this") in_keys(B)) andBool P =/=Int -1

  // arity mismatch (jlox check-arity)
  rule <k> invoke(closure(Ps, _, _, _, _), Vs:Vals) ~> _
         => raise("Expected " +String Int2String(lenParams(Ps)) +String " arguments but got "
                  +String Int2String(lenVals(Vs)) +String ".") </k>
       requires lenParams(Ps) =/=Int lenVals(Vs)

  // native clock (deterministic stub; real value is non-testable)
  rule <k> invoke(builtin("clock"), .Vals) => 0.0 ... </k>

  // not callable (jlox check-is-callable)
  rule <k> invoke(V:Val, _:Vals) => raise("Can only call functions and classes.") ... </k>
       requires notBool isCallable(V)

  // return: pop the frame, restore caller env, deliver the value to the caller's continuation.
  // initializer frames yield `this`, ignoring the returned value.
  rule <k> return _V:Val ; ~> _ => Inst ~> K </k>
       <env> _ => Caller </env>
       <fstack> ListItem(callFrame(K, Caller, retInit(Inst))) Fs => Fs </fstack>
  rule <k> return V:Val ; ~> _ => V ~> K </k>
       <env> _ => Caller </env>
       <fstack> ListItem(callFrame(K, Caller, retNormal)) Fs => Fs </fstack>
  rule return ; => return nil ;

  syntax Vals ::= appendVal(Vals, Val) [function]
  rule appendVal(.Vals, W) => W , .Vals
  rule appendVal((U:Val, Us:Vals), W) => U , appendVal(Us, W)

  // bind params as fresh declarations in the call frame
  syntax Stmts ::= mkBindings(Params, Vals) [function]
  rule mkBindings((P:Id, Ps:Params), (V:Val, Vs:Vals)) => var P = V ; mkBindings(Ps, Vs)
  rule mkBindings(.Params, .Vals) => .Stmts

  syntax Int ::= lenParams(Params) [function]
  rule lenParams(.Params) => 0
  rule lenParams((_:Id, Ps:Params)) => 1 +Int lenParams(Ps)
  syntax Int ::= lenVals(Vals) [function]
  rule lenVals(.Vals) => 0
  rule lenVals((_:Val, Vs:Vals)) => 1 +Int lenVals(Vs)

  syntax Bool ::= isCallable(Val) [function, total]
  rule isCallable(closure(_, _, _, _, _)) => true
  rule isCallable(builtin(_))             => true
  rule isCallable(classV(_, _, _))        => true
  rule isCallable(_)                      => false  [owise]

  // ===== classes (jlox LoxClass / LoxInstance) =====
  // class value: name, methods (Id -> closure), superclass (classV or nil)
  syntax Val ::= classV(String, Map, Val)
               | instanceV(Int, Val)          // fields-location in store, class

  // class declaration: methods capture the class's defining env (jlox visitClassStmt)
  rule <k> class C:Id { Ms:Methods } => .K ... </k>
       <env> E </env>
       <store> ... E |-> envFrame(B => B[C <- classV(Id2String(C), buildMethods(Ms, E), nil)], _) ... </store>

  syntax Map ::= buildMethods(Methods, Int) [function]
  rule buildMethods(.Methods, _) => .Map
  rule buildMethods((M:Id ( Ps:Params ) { Body:Stmts } Ms:Methods), E)
    => (M |-> closure(Ps, Body, E, Id2String(M), Id2String(M) ==String "init")) buildMethods(Ms, E)

  // subclass declaration (jlox Inheritance): superclass must be a class; methods are built in
  // a fresh frame defining `super`, so super-calls resolve up the inheritance chain.
  rule <k> class C:Id < S:Id { Ms:Methods } => lookupVar(E, S) ~> defineSubclass(C, Ms) ... </k>
       <env> E </env>
  syntax KItem ::= defineSubclass(Id, Methods)
  rule <k> SuperC:Val ~> defineSubclass(C, Ms) => .K ... </k>
       <env> E </env>
       <store> STORE => STORE [E <- updateFrame({STORE[E]}:>Frame, C,
                                  classV(Id2String(C), buildMethods(Ms, N), SuperC))]
                              [N <- envFrame((String2Id("super") |-> SuperC), E)] </store>
       <nextLoc> N => N +Int 1 </nextLoc>
       requires isClassV(SuperC)
  rule <k> SuperC:Val ~> defineSubclass(_C, _Ms) => raise("Superclass must be a class.") ... </k>
       requires notBool isClassV(SuperC)

  syntax Frame ::= updateFrame(Frame, Id, Val) [function]
  rule updateFrame(envFrame(B, P), X, V) => envFrame(B[X <- V], P)

  // super.method: find the method on the superclass, bind to the current `this` (jlox visitSuperExpr)
  rule <k> super . F:Id => lookupVar(E, String2Id("super")) ~> superWith(F) ... </k> <env> E </env>
  syntax KItem ::= superWith(Id) | superWith2(Val, Id) | superDispatch(MaybeMethod, Val, Id)
  rule <k> SuperC:Val ~> superWith(F) => lookupVar(E, String2Id("this")) ~> superWith2(SuperC, F) ... </k>
       <env> E </env>
  rule <k> ThisInst:Val ~> superWith2(SuperC, F) => superDispatch(findMethod(SuperC, F), ThisInst, F) ... </k>
  rule <k> superDispatch(someM(M), Inst, _F) => bindMethod(M, Inst) ... </k>
  rule <k> superDispatch(noM, _Inst, F) => raise("Undefined property '" +String Id2String(F) +String "'.") ... </k>

  syntax MaybeMethod ::= "noM" | someM(Val)
  syntax MaybeMethod ::= findMethod(Val, Id) [function]
  rule findMethod(classV(_, Methods, _), F)     => someM({Methods[F]}:>Val)  requires F in_keys(Methods)
  rule findMethod(classV(_, Methods, Super), F) => findMethod(Super, F)
       requires notBool (F in_keys(Methods)) andBool isClassV(Super)
  rule findMethod(classV(_, Methods, S), F)     => noM
       requires notBool (F in_keys(Methods)) andBool notBool isClassV(S)

  syntax Bool ::= isClassV(Val) [function, total]
  rule isClassV(classV(_, _, _)) => true
  rule isClassV(_)               => false  [owise]
  syntax Bool ::= isInstance(Val) [function, total]
  rule isInstance(instanceV(_, _)) => true
  rule isInstance(_)               => false  [owise]

  // instantiation: classV(...)(args) -> fresh instance, then run init if present (jlox LoxClass.call)
  rule <k> invoke(classV(_, _, _) #as Class, Vs:Vals)
         => initInstance(instanceV(N, Class), Class, Vs) ... </k>
       <store> Sto => Sto[N <- .Map] </store>
       <nextLoc> N => N +Int 1 </nextLoc>

  syntax KItem ::= initInstance(Val, Val, Vals)
  rule <k> initInstance(Inst, Class, Vs) => initWith(findMethod(Class, String2Id("init")), Inst, Vs) ... </k>
  syntax KItem ::= initWith(MaybeMethod, Val, Vals)
                 | callBound(Vals, Val)
                 | discard(Val)
  rule <k> initWith(someM(M), Inst, Vs) => bindMethod(M, Inst) ~> callBound(Vs, Inst) ... </k>
  rule <k> Bound:Val ~> callBound(Vs, Inst) => invoke(Bound, Vs) ~> discard(Inst) ... </k>
  rule <k> _V:Val ~> discard(Inst) => Inst ... </k>
  rule <k> initWith(noM, Inst, .Vals) => Inst ... </k>
  rule <k> initWith(noM, _Inst, Vs) => raise("Expected 0 arguments but got "
                                            +String Int2String(lenVals(Vs)) +String ".") ... </k>
       requires Vs =/=K .Vals

  // bind a method to an instance: a fresh frame defining `this` over the method's env (jlox bind)
  syntax KItem ::= bindMethod(Val, Val)
  rule <k> bindMethod(closure(Ps, Body, CapEnv, Name, Init), Inst) => closure(Ps, Body, N, Name, Init) ... </k>
       <store> Sto => Sto[N <- envFrame((String2Id("this") |-> Inst), CapEnv)] </store>
       <nextLoc> N => N +Int 1 </nextLoc>

  // property get: field wins over method; methods bind `this` (jlox LoxInstance.get)
  rule <k> instanceV(Loc, Class) . F:Id => getField(instanceV(Loc, Class), Class, F) ... </k>
  rule <k> V:Val . _F:Id => raise("Only instances have properties.") ... </k>
       requires notBool isInstance(V)
  syntax KItem ::= getField(Val, Val, Id)
                 | getMethod(MaybeMethod, Val, Id)
  rule <k> getField(instanceV(Loc, _), _Class, F) => {Fields[F]}:>Val ... </k>
       <store> ... Loc |-> Fields ... </store>
       requires F in_keys(Fields)
  rule <k> getField(instanceV(Loc, _) #as Inst, Class, F) => getMethod(findMethod(Class, F), Inst, F) ... </k>
       <store> ... Loc |-> Fields ... </store>
       requires notBool (F in_keys(Fields))
  rule <k> getMethod(someM(M), Inst, _F) => bindMethod(M, Inst) ... </k>
  rule <k> getMethod(noM, _Inst, F) => raise("Undefined property '" +String Id2String(F) +String "'.") ... </k>

  // property set: obj.field = value (jlox visitSetExpr). Priority over the rvalue get heating.
  rule <k> (Obj:Exp . F:Id) = V:Exp => setExpr(Obj, F, V) ... </k>  [priority(40)]
  syntax Exp ::= setExpr(Exp, Id, Exp) [strict(1, 3)]
  rule <k> setExpr(instanceV(Loc, _), F:Id, V:Val) => V ... </k>
       <store> ... Loc |-> (Fields => Fields[F <- V]) ... </store>
  rule <k> setExpr(V:Val, _F, _V:Val) => raise("Only instances have fields.") ... </k>
       requires notBool isInstance(V)

  // `this` resolves like a variable bound in the method frame (jlox visitThisExpr)
  rule <k> this => lookupVar(E, String2Id("this")) ... </k> <env> E </env>

  // ===== unary (jlox visitUnaryExpr; checkNumberOperand) =====
  // multiply (not 0.0 -Float F) so that -0 yields IEEE negative zero, like Java's -0.0
  rule - F:Float => -1.0 *Float F
  rule - _:Val => raise("Operand must be a number.")  [owise]
  rule ! V:Val => notBool isTruthy(V)

  // ===== arithmetic / concatenation (jlox visitBinaryExpr; checkNumberOperands) =====
  rule F1:Float + F2:Float => F1 +Float F2
  rule S1:String + S2:String => S1 +String S2
  rule _:Val + _:Val => raise("Operands must be two numbers or two strings.")  [owise]
  rule F1:Float - F2:Float => F1 -Float F2
  rule _:Val - _:Val => raise("Operands must be numbers.")  [owise]
  rule F1:Float * F2:Float => F1 *Float F2
  rule _:Val * _:Val => raise("Operands must be numbers.")  [owise]
  rule F1:Float / F2:Float => F1 /Float F2
  rule _:Val / _:Val => raise("Operands must be numbers.")  [owise]

  // ===== comparison (numbers; checkNumberOperands) =====
  rule F1:Float <  F2:Float => F1 <Float  F2
  rule _:Val    <  _:Val    => raise("Operands must be numbers.")  [owise]
  rule F1:Float <= F2:Float => F1 <=Float F2
  rule _:Val    <= _:Val    => raise("Operands must be numbers.")  [owise]
  rule F1:Float >  F2:Float => F1 >Float  F2
  rule _:Val    >  _:Val    => raise("Operands must be numbers.")  [owise]
  rule F1:Float >= F2:Float => F1 >=Float F2
  rule _:Val    >= _:Val    => raise("Operands must be numbers.")  [owise]

  // ===== equality (type-strict, jlox isEqual) =====
  // Numbers use K's IEEE ==Float (so NaN != NaN, -0.0 == 0.0); jlox uses Java
  // Double.equals (NaN == NaN, -0.0 != 0.0). The suite's nan_equality test encodes the
  // IEEE/clox behavior, so this matches the oracle suite. See STATUS.md "Known divergences".
  rule V1:Val == V2:Val => isEqual(V1, V2)
  rule V1:Val != V2:Val => notBool isEqual(V1, V2)

  // ===== runtime errors: halt, recording jlox's message (no [line N]; layout discarded) =====
  syntax KItem ::= raise(String)
  rule <k> raise(M:String) ~> _ => .K </k> <rerror> _ => M </rerror>

  // ===== helpers (mirror jlox Interpreter.java) =====
  syntax Bool ::= isTruthy(Val) [function, total]
  rule isTruthy(nil)    => false
  rule isTruthy(B:Bool) => B
  rule isTruthy(_)      => true  [owise]

  syntax Bool ::= isEqual(Val, Val) [function, total]
  rule isEqual(nil, nil)             => true
  rule isEqual(F1:Float, F2:Float)   => F1 ==Float F2
  rule isEqual(S1:String, S2:String) => S1 ==String S2
  rule isEqual(B1:Bool, B2:Bool)     => B1 ==Bool B2
  rule isEqual(instanceV(L1, _), instanceV(L2, _)) => L1 ==Int L2   // reference identity
  // functions and classes have identity equality; bound methods get a fresh env id per
  // binding, so `foo.method == foo.method` is false while a saved binding equals itself.
  rule isEqual(V1, V2) => V1 ==K V2  requires isFunVal(V1) andBool isFunVal(V2)
  rule isEqual(_, _)                 => false  [owise]

  syntax Bool ::= isFunVal(Val) [function, total]
  rule isFunVal(closure(_, _, _, _, _)) => true
  rule isFunVal(builtin(_))             => true
  rule isFunVal(classV(_, _, _))        => true
  rule isFunVal(_)                      => false  [owise]

  // jlox stringify: nil -> "nil"; numbers in Java Double.toString style; functions as <fn name>.
  syntax String ::= stringify(Val) [function]
  rule stringify(nil)      => "nil"
  rule stringify(true)     => "true"
  rule stringify(false)    => "false"
  rule stringify(S:String) => S
  rule stringify(F:Float)  => numToString(F)
  rule stringify(closure(_, _, _, Name, _)) => "<fn " +String Name +String ">"
  rule stringify(builtin(_)) => "<native fn>"
  rule stringify(classV(Name, _, _)) => Name
  rule stringify(instanceV(_, classV(Name, _, _))) => Name +String " instance"

  syntax Bool ::= isIntValued(Float) [function, total]
  rule isIntValued(F) => F ==Float Int2Float(Float2Int(F), 53, 11)

  // Java Double.toString renders negative zero as "-0.0"; jlox strips ".0" -> "-0".
  // -0.0 ==Float 0.0 is true, so detect it via the sign of 1/F (-Infinity for -0.0).
  syntax Bool ::= isNegZero(Float) [function, total]
  rule isNegZero(F) => F ==Float 0.0 andBool (1.0 /Float F) <Float 0.0

  // Integer-valued doubles print without a decimal; otherwise reformat K's
  // scientific "0.DDDe E" rendering into plain decimal (matches the test suite).
  syntax String ::= numToString(Float) [function]
  rule numToString(F) => "-0"                               requires isNegZero(F)
  rule numToString(F) => Int2String(Float2Int(F))           requires isIntValued(F) andBool notBool isNegZero(F)
  rule numToString(F) => "-" +String fmtFrac(0.0 -Float F)  requires notBool isIntValued(F) andBool F <Float 0.0
  rule numToString(F) => fmtFrac(F)                          requires notBool isIntValued(F) andBool F >=Float 0.0

  // F is a positive non-integer double, rendered by K as "0.MMMMe E".
  syntax String ::= fmtFrac(Float) [function]
  rule fmtFrac(F)
    => placeDot(
         stripZeros(substrString(Float2String(F), 2, findChar(Float2String(F), "e", 0))),
         String2Int(substrString(Float2String(F), findChar(Float2String(F), "e", 0) +Int 1, lengthString(Float2String(F))))
       )

  // value = 0.M * 10^E ; for a non-integer either 0 < E < len(M) or E <= 0.
  syntax String ::= placeDot(String, Int) [function]
  rule placeDot(M, E) => substrString(M, 0, E) +String "." +String substrString(M, E, lengthString(M))
    requires E >Int 0
  rule placeDot(M, E) => "0." +String zeros(0 -Int E) +String M
    requires E <=Int 0

  syntax String ::= stripZeros(String) [function]
  rule stripZeros(S) => stripZeros(substrString(S, 0, lengthString(S) -Int 1))
    requires lengthString(S) >Int 1 andBool substrString(S, lengthString(S) -Int 1, lengthString(S)) ==String "0"
  rule stripZeros(S) => S [owise]

  syntax String ::= zeros(Int) [function]
  rule zeros(N) => "0" +String zeros(N -Int 1) requires N >Int 0
  rule zeros(N) => ""                          requires N <=Int 0
endmodule
