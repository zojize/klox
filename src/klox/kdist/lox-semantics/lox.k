// Lox (Crafting Interpreters) — executable K semantics.
// Layer 1: expressions + print/expression statements.
// Numbers are IEEE doubles (Lox has no integers), so Int literals promote to Float.

module LOX-SYNTAX
  imports UNSIGNED-INT-SYNTAX
  imports BOOL-SYNTAX
  imports STRING-SYNTAX
  imports FLOAT-SYNTAX

  // `//` line comments are layout (ignored by the parser); whitespace too.
  syntax #Layout ::= r"(//[^\\n\\r]*)" [token]
                   | r"([\\ \\n\\r\\t]+)" [token]

  syntax Nil ::= "nil"
  syntax Val ::= Float | Bool | String | Nil
  syntax KResult ::= Val

  syntax Exp ::= Val
               | Int
               | "(" Exp ")"   [bracket]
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

  syntax Stmt ::= Exp ";"          [strict]
                | "print" Exp ";"  [strict(1)]
                > right:
                  Stmt Stmt        [format(%1%n%2)]
endmodule

module LOX
  imports LOX-SYNTAX
  imports INT
  imports FLOAT
  imports BOOL
  imports STRING
  imports K-EQUAL

  configuration
    <k> $PGM:Stmt </k>
    <output> "" </output>

  // --- statement sequencing ---
  rule S1:Stmt S2:Stmt => S1 ~> S2

  // --- numbers are doubles: promote Int literals (53-bit mantissa, 11-bit exp = IEEE double) ---
  rule I:Int => Int2Float(I, 53, 11)

  // --- statements ---
  rule _:Val ; => .K
  rule <k> print V:Val ; => .K ... </k>
       <output> S => S +String stringify(V) +String "\n" </output>

  // --- unary ---
  rule - F:Float => 0.0 -Float F
  rule ! V:Val => notBool isTruthy(V)

  // --- arithmetic / concatenation ---
  rule F1:Float + F2:Float => F1 +Float F2
  rule S1:String + S2:String => S1 +String S2
  rule F1:Float - F2:Float => F1 -Float F2
  rule F1:Float * F2:Float => F1 *Float F2
  rule F1:Float / F2:Float => F1 /Float F2

  // --- comparison (numbers) ---
  rule F1:Float <  F2:Float => F1 <Float  F2
  rule F1:Float <= F2:Float => F1 <=Float F2
  rule F1:Float >  F2:Float => F1 >Float  F2
  rule F1:Float >= F2:Float => F1 >=Float F2

  // --- equality (type-strict, like jlox isEqual) ---
  rule V1:Val == V2:Val => isEqual(V1, V2)
  rule V1:Val != V2:Val => notBool isEqual(V1, V2)

  // --- helpers (mirror jlox Interpreter.java) ---
  syntax Bool ::= isTruthy(Val) [function, total]
  rule isTruthy(nil)    => false
  rule isTruthy(B:Bool) => B
  rule isTruthy(_)      => true  [owise]

  syntax Bool ::= isEqual(Val, Val) [function, total]
  rule isEqual(nil, nil)           => true
  rule isEqual(F1:Float, F2:Float) => F1 ==Float F2
  rule isEqual(S1:String, S2:String) => S1 ==String S2
  rule isEqual(B1:Bool, B2:Bool)   => B1 ==Bool B2
  rule isEqual(_, _)               => false  [owise]

  // jlox stringify: nil -> "nil"; numbers print in Java Double.toString style.
  syntax String ::= stringify(Val) [function]
  rule stringify(nil)      => "nil"
  rule stringify(true)     => "true"
  rule stringify(false)    => "false"
  rule stringify(S:String) => S
  rule stringify(F:Float)  => numToString(F)

  syntax Bool ::= isIntValued(Float) [function, total]
  rule isIntValued(F) => F ==Float Int2Float(Float2Int(F), 53, 11)

  // Integer-valued doubles print without a decimal; otherwise reformat K's
  // scientific "0.DDDe E" rendering into plain decimal (matches the test suite).
  syntax String ::= numToString(Float) [function]
  rule numToString(F) => Int2String(Float2Int(F))           requires isIntValued(F)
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
