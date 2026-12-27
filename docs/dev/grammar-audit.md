# Grammar audit for 1.0

The [grammar](../lang/grammar.md) describes the syntax. The
[specification](../lang/spec.md) supplies type and lifetime rules. A successful
parse alone never establishes that a program is valid. For example, the parser
must preserve the marker in `?fn()->int` so the checker can reject it.

## Reproduce the review

Build both drivers, then run these commands at the repository root. Override
`ESKIUC` and `ESKIUC_SELFHOST` for nonstandard paths to the seed and candidate
in the grammar matrix. The shell parity suites rebuild their own candidate.

```sh
cmake --build build --target eskiuc-selfhost
python3 -B tests/selfhost/grammar.py
tests/selfhost/lex_parity.sh
tests/selfhost/lex_parity.sh --full
tests/selfhost/pp_parity.sh --full
tests/selfhost/parse_parity.sh
tests/selfhost/parse_parity.sh --full
tests/selfhost/tc_parity.sh
tests/selfhost/diag_parity.sh
```

The [matrix](../../tests/selfhost/grammar.py) checks the documented keyword
inventory against the C++ lexer. Each positive case requires identical AST
dumps and an ordered set of expected nodes. All 324 ordered pairs of binary
operators are also compared with explicitly parenthesized expressions. Each negative case requires a
normal rejection and the same first error, including its position. The
[corpus comparison](../../tests/selfhost/compare_dumps.py) removes only the
outer banner and retains embedded newlines, NULs and the recovery output of
malformed lexer inputs. Failed positive parses fail the suite.

## Decision table

| Boundary | Required interpretation | Matrix cases or fixtures |
| --- | --- | --- |
| Lexical units | A fractional part needs a digit on both sides of the dot. A range leaves both dots intact. Keep the length of decoded strings and characters. | `numeric`, `leading_dot`, `separator`, `radix`, `escapes.esk` |
| Preprocessing and imports | Expand function macros before parsing. Stop on an active error directive. Resolve relative and angle imports before comparing trees. | `macro`, `macro_error`, full preprocessor corpus |
| Contextual names | Recognize `type NAME =` as an alias and function attributes in declaration position. Reserved words can name members after a dot. | `context`, `alias`, `attribute`, `member` |
| Functions and aggregates | Distinguish prototypes, variadics, field widths, defaults, methods and operator declarations. | `prototype`, `extern`, `intrinsic`, `aggregate`, `contract`, `operators.esk` |
| Type parameters | Functions and structs allow interface bounds. An enum accepts names only. Distinguish a payload from an assigned tag. | `bounded`, `constraint`, `enum_bound`, `enum_values`, `empty_payload` |
| Type suffixes | Parse pointers before array suffixes. Preserve checked levels. In a function type the arrow starts a recursively parsed return type. | `pointer`, `pointer_after_array`, `nullable_const`, `nullable_fn`, `fn_comma`, `fn_arrow` |
| Declaration or product | A known local followed by a star starts multiplication. A declaration in a conditional body requires a block. | `multiply`, `qualifiers`, `bare_decl` |
| Angle brackets | A recognized generic or unambiguous type argument permits a template call. Roll back tentative shift splitting if it fails. | `compare`, `nested`, `shift`, `template_close` |
| Parentheses | A type can introduce a cast or typed lambda. A grouped value remains an expression. Distinguish the two forms of `sizeof`. | `alias`, `group`, `lambda`, `sizeof` |
| Branches and loops | The nearest open conditional owns an else. A label requires a loop. A declaration consumes the first for-loop semicolon. | `dangling_else`, `label`, `loop`, `loop_forms`, `semicolon`, `range` |
| Braces | A match subject ends before the arm list. A call statement can take a trailing lambda. Named and positional literals remain expressions. | `match`, `trailing`, `struct_condition`, `literals` |
| Patterns and exceptions | The wildcard has priority over a variant name. Empty bindings normalize to the bare variant. A typed catch requires a name. | `arm`, `empty_match`, `empty_payload`, `catch`, `catch_name`, `cleanup` |
| Operators | Compare all binary and compound assignment spellings. Assignment and conditional expressions associate to the right. An index with a range produces a slice. | `binary_*`, `assign_*`, `right_assoc`, `precedence`, `unary`, `slice` |
| Postfix question mark | A colon at the same nesting level selects a ternary. A comma or enclosing delimiter ends the scan. Parentheses isolate propagation in the true branch. | `ternary`, `postfix`, `both`, `field` |
| Specialized syntax | Check operand grouping and statement boundaries independently of target lowering. | `asm`, `async`, `thread`, `ownership` |

## Before freezing the specification

Both parsers can share an error. Add independent expected semantics for
combinations of modifiers, empty declarations, nested nullable function
pointers, target-specific assembly constraints and macro expansion across
module boundaries. Extend the grouping checks to execution with typed values and side effects. Retain minimized
counterexamples as fixtures and route changes to accepted syntax through the
[proposal process](contributing.md). The [checklist](1.0-checklist.md) records
the measured corpus and the separate distribution requirements.
