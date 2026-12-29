# Eskiu Grammar

A formal grammar for Eskiu, reflecting the actual recursive-descent parser
(`parser/`) and lexer (`lexer/lexer.cpp`). It is the authoritative
syntax reference; the prose in [spec.md](spec.md) explains semantics.

Notation (EBNF):

| Form | Meaning |
|------|---------|
| `x?`        | optional |
| `x*`        | zero or more |
| `x+`        | one or more |
| `x (',' x)*`| comma-separated list |
| `a \| b`    | alternation |
| `'tok'`     | literal token |
| `UPPER`     | a token class (terminal); see [Lexical](#lexical-structure) |
| `lower`     | a non-terminal |

The grammar is presented top-down: lexical structure, then the preprocessor,
then declarations, types, statements, and expressions (lowest precedence first).

---

## Lexical structure

Tokens are produced after the [preprocessor](#preprocessor) pass. Whitespace and
comments separate tokens and are otherwise insignificant.

```
IDENT      = [A-Za-z_] [A-Za-z0-9_]*
INT_LIT    = [1-9] DEC*  |  '0' OCTD*  |  ('0x' | '0X') '_'? HEXD+  |  ('0b' | '0B') '_'? BIND+
                                                         // leading 0 = octal (C rule)
FLOAT_LIT  = DEC+ '.' DEC+ EXP?  |  DEC+ EXP
EXP        = ('e' | 'E') ('+' | '-')? DEC+
DEC, OCTD, HEXD, BIND = a decimal, octal, hex or binary digit; a single '_' may sit
                        between two digits of any literal: 1_000, 0xFF_FF, 1e1_0
STRING_LIT = '"' ( escape | not('"') )* '"'        // adjacent literals concatenate: "a" "b" == "ab"
CHAR_LIT   = "'" ( escape | not("'") ) "'"
escape     = '\' ( 'n' | 't' | 'r' | 'f' | 'v' | 'a' | 'b' | '\' | '"' | "'" | '?'  // string and char share the set
                 | OCTD OCTD? OCTD?                                         // raw byte, 1-3 octal digits (<= \377)
                 | 'x' HEXD HEXD? )                                        // raw byte, 1-2 hex digits; any other escape is an error
```

Comments: `// … end-of-line` and `/* … */` (block comments do not nest).

### Keywords (reserved)

```
let  const  volatile  static  async  await  escaping  must_use
int int8 int16 int32 int64  uint uint8 uint16 uint32 uint64
float double bool char string void
struct packed union interface enum fn
if else while do for in switch match case default break continue return
import extern intrinsic  sizeof alloc_with free_closure
thread_create thread_join  asm  try catch finally throw  defer errdefer  operator
null true false
```

`type` is **not** reserved: it is a contextual keyword recognized only in the
type-alias form `type NAME = …`. The declaration prefixes `export` and
`deprecated("message")` are contextual too. A member name after `.` may
be a reserved word. In the productions below, `keyword` denotes any word in
the reserved list.

### Operators and punctuation

```
+  -  *  /  %                          arithmetic
++  --                                 increment / decrement (prefix or postfix)
=  +=  -=  *=  /=  %=  &=  |=  ^=  <<=  >>=   assignment (compound forms desugar)
==  !=  <  >  <=  >=                   comparison
&&  ||  !                             logical
&  |  ^  ~  <<  >>                     bitwise
( ) { } [ ]  ;  ,  .                  delimiters
..   ...   :   ->   ?                  range, ellipsis, colon, arrow, error-propagation
```

---

## Preprocessor

A text pass run before tokenizing. Directives occupy a whole line; skipped or
directive lines become blank lines so source line numbers are preserved.

```
directive =
    '#define' IDENT macro-body
  | '#define' IDENT '(' (IDENT (',' IDENT)*)? ')' macro-body    // function-like
  | '#undef'  IDENT
  | '#ifdef'  IDENT  |  '#ifndef' IDENT  |  '#if' const-expr  |  '#elif' const-expr
  | '#else'  |  '#endif'
  | '#pragma' …                          // passed through to the compiler (pack, link)
  | '#error'  text                       // aborts compilation on an active branch
  | '#!' …                               // shebang on the first line: ignored
```

Here `macro-body` and `text` are the remaining directive text. The
`const-expr` in a directive is evaluated by the preprocessor after macro
expansion. In an array dimension it denotes an integer constant expression
checked after parsing. A `module-path` is the spelling between angle brackets,
for example `c/unistd`. Import resolution checks whether the module exists.

Predefined macros: `__FILE__`, `__LINE__`, a target-OS macro
(`__APPLE__`/`__linux__`/`_WIN32` and `_WIN64`), an architecture macro (`__aarch64__`/`__x86_64__`/`__arm__`),
the platform macros clang defines for wasm32, Android, iOS and visionOS (`__wasm__`, `__ANDROID__`,
`TARGET_OS_IPHONE`, ...; the full list is in the spec), and `__ESKIU_FREESTANDING__` under `--freestanding`.

---

## Program

```
program     = item*
item        = import | declaration | statement   // statements at top level: a script with no
                                                 // main() runs them in order (spec: scripts)

import      = 'import' STRING_LIT ';'           // relative path
            | 'import' '<' module-path '>' ';'  // stdlib module
```

---

## Declarations

```
declaration =
    function-decl | struct-decl | union-decl | interface-decl | enum-decl
  | type-alias  | extern-decl  | intrinsic-decl | var-decl

function-decl   = (deprecated | 'export')* ('async' | 'must_use')? type IDENT type-params? '(' param-list? ')' ( block | ';' )
                | type 'operator' overload-op '(' param-list ')' block   // operator overload
overload-op     = '+' | '-' | '*' | '/' | '%' | '==' | '!=' | '<' | '>' | '<=' | '>='
                | '&' | '|' | '^' | '<<' | '>>' | '!' | '~' | '[' ']'
extern-decl     = 'extern'    type IDENT '(' param-list? ')' ';'
                | 'extern' 'const'? type IDENT ';'                       // C global variable
intrinsic-decl  = 'intrinsic' type IDENT '(' param-list? ')' ';'
deprecated      = 'deprecated' '(' STRING_LIT ')'               // contextual word, not a keyword

type-params     = '<' type-param (',' type-param)* '>'
type-param      = IDENT ( ':' IDENT ('+' IDENT)* )?   // optional interface constraint(s)

param-list      = param (',' param)* (',' '...')?  |  '...'
param           = 'escaping'? type IDENT ('=' expr)?            // default value: constant, folded at the declaration

struct-decl     = 'packed'? 'struct' IDENT type-params? '{' struct-member* '}'
struct-member   = type IDENT (':' INT_LIT)? ';'                 // field, optional bitfield width
                | type IDENT '=' expr ';'                       // field with a default value
                | type ':' INT_LIT ';'                          // unnamed bitfield (width may be 0)
                | type IDENT '(' param-list? ')' block          // method

union-decl      = 'union' IDENT '{' ( type IDENT ';' | type ':' INT_LIT ';' )* '}'

interface-decl  = 'interface' IDENT '{' ( type IDENT '(' param-list? ')' ';' )* '}'

enum-decl       = 'enum' IDENT enum-params? '{' (enum-variant (',' enum-variant)* ','?)? '}'
enum-params     = '<' IDENT (',' IDENT)* '>'        // names only
enum-variant    = IDENT ( '(' (type (',' type)*)? ')' | '=' expr )?

type-alias      = 'type' IDENT '=' type ';'

var-decl        = qualifier* 'const'? 'let' IDENT ':' type ( '=' expr )? ';'
                | qualifier* type IDENT ( '=' expr )? ';'
qualifier       = 'volatile' | 'static'
```

`const` placement follows C: before a `let` it qualifies the binding; within a
type it qualifies the pointee (`const *int`, or `const int*`) or the pointer level (`*int const`,
or `int* const`).

`static` is a storage qualifier valid only on a **local** variable: the variable
has a single instance that persists across calls (like C). Its initializer must
be a compile-time constant. Applying `static` to a global is rejected (a global
already has static storage).

---

## Types

```
type        = '?'? 'const'? ( plain | pointers function-type | function-type )
plain       = (pointers base 'const'? | base) ('*' 'const'?)* array*
pointers    = '*' ('?'? '*')*                       // '?' between stars qualifies the inner pointer
base        = scalar-type
            | IDENT ( '<' type (',' type)* '>' )?
function-type = 'fn' '(' (type (',' type)*)? ')' '->' type
array       = '[' const-expr? ']'                    // integer constant expression; empty = slice `T[]`

scalar-type = 'int' | 'int8' | 'int16' | 'int32' | 'int64'
            | 'uint' | 'uint8' | 'uint16' | 'uint32' | 'uint64'
            | 'float' | 'double' | 'bool' | 'char' | 'string' | 'void'
```

The type checker requires the leading `?` to qualify a pointer. For example,
`?fn()->int` parses but fails this check. A trailing `const` on a leading
pointer with a nullable level is rejected during parsing. In a function type
the return type consumes its own pointer and array suffixes.

Pointers may be written leading (`*int`) or C-style (`int*`); both are equivalent, and the
docs write the leading form. For either pointer spelling, `*T[N]` is an array
of N pointers (each element a `*T`). There is no pointer-to-array type (`T[N]*` does not
parse); use a `*T` to the first element. Suffixes chain for multidimensional arrays: `T[N][M]` is N
arrays of M (C order, leftmost bracket outermost). Empty brackets make a **slice**: `T[]`
is a fat pointer (data + length), constructed by slicing an array (`a[lo..hi]`). `va_list`
is a built-in named type used by variadics.

---

## Statements

```
statement =
    block | if-stmt | labeled-loop | while-stmt | for-stmt | switch-stmt | match-stmt
  | do-while-stmt  | return-stmt | break-stmt | continue-stmt | throw-stmt | try-stmt
  | defer-stmt | asm-stmt | thread-join-stmt | expr-stmt

block         = '{' block-item* '}'
block-item    = var-decl | statement
if-stmt       = 'if' '(' expr ')' statement ( 'else' statement )?
labeled-loop  = IDENT ':' ( while-stmt | do-while-stmt | for-stmt )   // names a loop for break/continue
while-stmt    = 'while' '(' expr ')' statement
do-while-stmt = 'do' statement 'while' '(' expr ')' ';'
for-stmt      = 'for' '(' ( var-decl | expr? ';' ) expr? ';' expr? ')' statement
              | 'for' '(' IDENT 'in' expr ( '..' expr )? ')' statement   // iterate / half-open range
return-stmt   = 'return' expr? ';'
break-stmt    = 'break' IDENT? ';'      // IDENT = a labeled enclosing loop (default: innermost)
continue-stmt = 'continue' IDENT? ';'   // IDENT = a labeled enclosing loop (default: innermost)
throw-stmt    = 'throw' expr ';'
expr-stmt     = expr ';'
              | postfix-call block ';'?                // trailing block: f(a) { B } is f(a, void() { B })

switch-stmt   = 'switch' '(' expr ')' '{' (switch-case | default-case)* '}'   // any order, at most one `default`
switch-case   = 'case' expr ':' block-item*   // the switch body is one scope
default-case  = 'default' ':' block-item*

match-stmt    = 'match' expr '{' match-arm* '}'
match-arm     = IDENT ( '(' (IDENT (',' IDENT)*)? ')' )? '->' statement   // variant + payload bindings
              | '_' '->' statement                                     // default

try-stmt      = 'try' block catch-clause* ( 'finally' block )?
catch-clause  = 'catch' '(' (type IDENT | '_') ')' block
defer-stmt    = ( 'defer' | 'errdefer' ) statement   // block-exit cleanup, LIFO; errdefer runs only on the `?`-error path
asm-stmt      = 'asm' '(' STRING_LIT ( ':' asm-operands                 // outputs: "=r" / "+r" / "=m" (lvalues)
                              ( ':' asm-operands                  // inputs: "r" / "m" / "i"; x86 GCC "a" "Nd" or LLVM "{ax}" "N{dx}"
                              ( ':' STRING_LIT (',' STRING_LIT)* )? )? )? ')' ';'
asm-operands  = ( asm-operand (',' asm-operand)* )?
asm-operand   = STRING_LIT '(' expr ')'
thread-join-stmt = 'thread_join' '(' expr ')' ';'
```

`for (i in A..B)` desugars to a counted `for (T i = A; i < B; i = i + 1)`, where `T` is
the bounds' common integer type (see the spec's for-in section).

In a block, a known local followed by `*` starts a multiplication. Otherwise
the parser tries a declaration when the prefix admits a type, with fallback to
an expression for ambiguous identifier and star prefixes. A declaration used
as the body of an `if` needs braces. An `else` binds to the nearest unmatched
`if`. A label requires a loop keyword after the colon.

In a match pattern, `_` takes priority over the identifier alternative. Empty
bindings `A()` have the same representation as `A`. The parser accepts empty
arm lists. Exhaustiveness and the position of a catch-all are semantic checks.

---

## Expressions

Precedence, lowest to highest. Each level is left-associative unless noted.

```
expr            = assignment
assignment      = ternary ( assign-op assignment )?              // right-assoc
assign-op       = '=' | '+=' | '-=' | '*=' | '/=' | '%='
                | '&=' | '|=' | '^=' | '<<=' | '>>='              // compound forms desugar
ternary         = logical-or ( '?' expr ':' ternary )?           // right-assoc
logical-or      = logical-and ( '||' logical-and )*
logical-and     = bitwise-or  ( '&&' bitwise-or  )*
bitwise-or      = bitwise-xor ( '|'  bitwise-xor )*
bitwise-xor     = bitwise-and ( '^'  bitwise-and )*
bitwise-and     = equality    ( '&'  equality    )*
equality        = comparison  ( ('==' | '!=') comparison )*
comparison      = shift       ( ('<' | '>' | '<=' | '>=') shift )*
shift           = additive    ( ('<<' | '>>') additive )*
additive        = multiplicative ( ('+' | '-') multiplicative )*
multiplicative  = unary       ( ('*' | '/' | '%') unary )*
unary           = ('!' | '-' | '+' | '&' | '*' | '~' | '++' | '--' | 'await') unary   // right-assoc
                | cast | postfix
cast            = '(' type ')' unary
postfix         = primary postfix-op*
postfix-op      = '(' arg-list? ')'          // call
                | '[' expr ']'               // index
                | '[' expr '..' expr ']'     // slice (half-open) → a `T[]` fat pointer
                | '.' (IDENT | keyword)      // member (a keyword is a name here: `j.int(5)`)
                | '?'                        // error propagation (Result)
                | '++' | '--'                // post-increment / decrement
arg-list        = expr (',' expr)*
postfix-call    = postfix ending in a call '(' arg-list? ')'
```

`?` is overloaded: `cond ? a : b` is the conditional (ternary) operator, while a
postfix `expr?` (with no matching `:` ahead) is the Result error-propagation operator
(it returns early on the error variant). The parser disambiguates by scanning for a
same-level `:` after the `?`. The scan skips balanced groups and stops at
a comma, semicolon, enclosing delimiter or end of input. Parenthesize propagation
in a true branch, as in `cond ? (g()?) : h()?`. Assignment is the lowest-precedence, right-associative
level; the ternary sits just above it, also right-associative.

The parser implements the binary levels by precedence climbing, so an operator chain
of any length parses without deep recursion. Nesting (parentheses, blocks, nested
statements and lambdas) is limited to 100000 levels, past which the parser reports
`nesting too deep`. A type nests at most 1000 levels (each pointer level, array
dimension, generic argument list and function type counts one, and so does the innermost
type), past which the parser reports `type nesting too deep`.

```
primary =
    INT_LIT | FLOAT_LIT | STRING_LIT | CHAR_LIT | 'true' | 'false' | 'null'
  | IDENT
  | array-lit                                          // { e0, e1, … }  (initializes an array)
  | IDENT struct-init                                  // Name { … }
  | IDENT '<' type (',' type)* '>' ( '(' arg-list? ')' | struct-init )  // explicit type arguments: generic call / generic struct literal
  | '(' expr ')'
  | lambda
  | 'sizeof' '(' type ')'           // a bare name, or a spelling over a known type (`*Node`)
  | 'sizeof' '(' expr ')'           // any other operand (`*p`, `a[0]`): its type, not evaluated
  | 'alloc_with' '(' expr ',' type ',' expr ')'
  | 'free_closure' '(' expr ')'
  | 'thread_create' '(' expr ')'

array-lit   = '{' ( expr (',' expr)* ','? )? '}'       // fewer elements than the size zero-fill
struct-init = '{' ( field-init (',' field-init)* ','? )? '}'
field-init  = IDENT ':' expr        // named
            | expr                  // positional

lambda      = type '(' lambda-params? ')' block        // e.g. int (int x) { return x; }
lambda-params = ('escaping'? type IDENT) (',' 'escaping'? type IDENT)*
```

After an identifier, the parser tries explicit type arguments only when the name
is a known generic function, variant or type, or every argument is unambiguously a
type. With ordinary value names, `f2(a < b, c > (d))` passes two comparisons.
If the tentative parse fails, it restores the tokens, including any `>>` split
into two closing brackets. Thus `x < y >> 1` means `x < (y >> 1)`.

In `match x { … }`, the opening brace starts the arm list. Parenthesize a
struct literal used as the subject. Parenthesized conditions such as
`if (Point{x:1}.x) …` already delimit the expression.

---

## See also

- [spec.md](spec.md): language semantics and the standard library.
- [../dev/abi.md](../dev/abi.md): how these constructs lower to LLVM IR.
