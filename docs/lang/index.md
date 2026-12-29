# Eskiu Documentation

Eskiu is a statically typed systems programming language: native code through LLVM, explicit memory and the C ABI, from firmware to native apps. `eskiuc run file.esk` also runs a source file directly, like a Python or Ruby script.

**Start here.** New to Eskiu? Work through the [tutorial](getting-started.md), then read
[patterns.md](patterns.md) for the mistakes it saves you from. Keep the
[language reference](spec.md) open for exact rules, and [commands.md](commands.md) for
the command line, packages and editors.

**Current version: v0.19.0**. Code that compiles with a 0.N.0 release keeps compiling in every
0.N.x release, and later changes are announced by warnings first
([stability.md](stability.md)). What each release contains is in the
[changelog](../../CHANGELOG.md).

---

## Documentation Map

| Document | What it covers | Start here if… |
|---|---|---|
| [getting-started.md](getting-started.md) | Tutorial: install, a first program, then the language step by step | You're new to Eskiu |
| [spec.md](spec.md) | Complete language reference | You need exact syntax or semantics |
| [patterns.md](patterns.md) | Captures, pointer lifetimes, ownership, copies, initialization and the C boundary: the working form and the common mistake | You write or review real code |
| [grammar.md](grammar.md) | Formal EBNF grammar | You need the precise concrete syntax |
| [commands.md](commands.md) | `eskiuc run`, packages and their tests, the object cache, `--time`, exit codes, the phase dump modes, editors | You build, test or ship Eskiu code |
| [build.md](build.md) | Build the compiler from source on macOS, Linux and Windows | You work on the compiler itself |
| [stability.md](stability.md) | What can change between releases, and how renames are deprecated | You maintain code across Eskiu versions |
| [glossary.md](glossary.md) | The terms the docs use | You meet an unfamiliar term |

---

## Feature Summary

| Area | What Eskiu has | Reference |
|---|---|---|
| Types | `int`, `int8` to `int64`, `uint` to `uint64`, `float`, `double`, `bool`, `char`, `string`; pointers `*T` and checked nullable pointers `?*T`; arrays `T[N]`, slices `T[]`, `type` aliases | [§3](spec.md#3-types) |
| Operators and control flow | C operators and precedence, `++`/`--`, `?:`, overloading; `if`, `for`, `for (x in ...)`, `while`, `do`/`while`, `switch`, labeled `break`/`continue`, `defer`/`errdefer` | [§5](spec.md#5-operators), [§7](spec.md#7-control-flow) |
| Functions | C-style definitions, default parameter values, variadics, `must_use`, `deprecated`, `export` for C callers, scripts without `main` | [§6](spec.md#6-functions) |
| Structs, unions, enums | Methods with `self`, bitfields, `packed`; sum types (enum variants with payloads) with exhaustive `match` | [§8](spec.md#8-structs) |
| Interfaces and generics | Structural interfaces with vtable dispatch; monomorphized generic structs and functions, constraints `<T: A + B>` | [§9](spec.md#9-interfaces), [§10](spec.md#10-generics) |
| Memory | Stack by default; `alloc<T>(n)` and `free`; allocators over your own buffer (`<alloc>`); opt-in run-time checks (`--safe`) | [§11](spec.md#11-memory) |
| Errors | `Result<T, E>` with `?`, and exceptions (`try`/`catch`/`finally`/`throw`) | [§6.9](spec.md#69-exception-handling), [§6.10](spec.md#610-which-error-mechanism-to-use) |
| Closures and concurrency | Lambdas, closures and function types `fn(T)->R`, trailing blocks; OS threads; `async`/`await` over an event loop | [§6.5](spec.md#65-lambdas-and-closures), [§6.8](spec.md#68-async-functions-and-await) |
| C interop | `extern` functions and globals, C structs and callbacks across the target's C ABI, `#pragma link` | [§13](spec.md#13-extern--c-interop) |
| Low-level code | `volatile`, inline assembly, freestanding builds, a C-style preprocessor | [§15](spec.md#15-inline-assembly), [§18](spec.md#18-preprocessor) |
| Targets | macOS, Linux and Windows natively; WebAssembly, iOS, Android, 32-bit ARM and x86 and bare metal by cross-compiling | [cross-compile.md](../dev/cross-compile.md) |
| Standard library | Core (`<result>`, `<list>`, `<map>`, `<string>`, `<math>`, `<io>`, `<mem>`, `<bytes>`, `<sort>`, `<random>`, `<utf8>`); files and processes (`<fs>`, `<path>`, `<process>`, `<env>`, `<dotenv>`, `<args>`, `<term>`, `<log>`); data (`<json>`, `<csv>`, `<base64>`, `<hash>`, `<uuid>`, `<url>`, `<regex>`, `<multipart>`, `<time>`); memory (`<alloc>`, `<sysheap>`); concurrency (`<threading>`, `<atomic>`, `<sync>`); the async runtime (`<eventloop>`, `<future>`, `<executor>`, `<net_async>`, `<timer>`, `<channel>`, `<futureval>`); sum types (`<either>`); networking (`<net>` with TCP and UDP, `<dns>`, `<http>`, `<http_async>`, `<fetch>`, `<fetch_tls>`, `<websocket>`); and the HTTP/2 stack (`<http2>`, `<hpack>`, `<tls>`, `<http2_server>`) | [§14](spec.md#14-stdlib) |

---

## Quick Reference

### Type → LLVM

| Eskiu | LLVM | Eskiu | LLVM |
|---|---|---|---|
| `int` / `int32` | `i32` | `uint` / `uint32` | `i32` |
| `int8` | `i8` | `uint8` | `i8` |
| `int16` | `i16` | `uint16` | `i16` |
| `int64` | `i64` | `uint64` | `i64` |
| `float` | `float` | `double` | `double` |
| `bool` | `i1` | `char` | `i8` |
| `string` | `ptr` | `*T` / `T*` | `ptr` |

### Operator precedence (lowest → highest)

```
assignment  = += -= *= /= %= &= |= ^= <<= >>=
ternary     ?:
logical or  ||
logical and &&
bitwise or  |
bitwise xor ^
bitwise and &
equality    == !=
relational  < > <= >=
shift       << >>
additive    + -
multiplicative * / %
unary       ! - ~ & * ++ -- (TYPE)
postfix     f() a[i] a.b ++ -- ?
```

### CLI flags

| Flag / subcommand | Action |
|---|---|
| `-o prog` / `-o file.o`     | Link an executable / emit an object file (by suffix) |
| `-c`                        | Compile to an object file only                  |
| `-O0` / `-O1` / `-O2` / `-O3` | Optimization level (default `-O0`; `-O1`+ run the LLVM middle-end) |
| `-l<lib>` / `-L<path>`      | Pass library / search-path flags to the linker  |
| `--link-arg=ARG`            | Pass an extra argument to the linker            |
| `--no-default-libs`         | Link only the `-l` libraries given (no `#pragma link`, no implied runtimes) |
| `eskiuc run file.esk [-- args]` | Compile to a temp executable and run it     |
| `eskiuc repl [file.esk ...]` | Interactive session over the JIT            |
| `eskiuc new` / `add` / `build` / `test` / `fetch` | Package commands (see [commands.md](commands.md#package-commands)) |
| `eskiuc doctor` | What this machine has for native, package and cross builds, and what is missing |
| `eskiuc fmt [--check] [--width N] file.esk` | Format source in place; `--width` also breaks code lines longer than N |
| `-Wall` / `-Wextra`         | Lint warnings / signed-unsigned comparison warnings |
| `-w` / `-Werror`            | No warnings / every warning is an error         |
| `--time`                    | Wall time of each compile phase                 |
| `--cache` / `--no-cache`    | Reuse the object of an identical compile (default on) / do not |
| `--subsystem=console\|windows` | Windows subsystem of the linked program      |
| `--diagnostics=json`        | Errors and warnings as JSON lines on stderr, with stable ids |
| `--asan` / `--ubsan`        | AddressSanitizer / trapping bounds checks       |
| `--safe[=LIST]`             | Run-time checks that report the location and abort: `bounds`, `overflow`, `null` (all without a list) |
| `-g`                        | Debug information for debuggers and profilers |
| `--dev`                     | Development profile: `--safe` and `-Wall` (at the default `-O0`) |
| `--target TRIPLE`           | Cross-compile for the given target triple        |
| `--mcpu` / `--mattr` / `--reloc` | Target CPU, feature string, relocation model |
| `--freestanding`            | Use `esk_alloc`/`esk_free` instead of libc      |
| `--emit-header FILE`        | Write the C header of the program's `export` functions |
| `-ffp-contract=fast`        | Allow fused multiply-add (default `off`: each float operation rounds) |
| `-fstrict-aliasing`         | C's aliasing rule for the optimizer (default off: pointer casts may pun) |
| `--test-lexer`              | Print token stream                              |
| `--test-parser`             | Print AST                                       |
| `--test-typechecker`        | Type check and report errors                    |
| `--test-codegen`            | Print LLVM IR                                   |
| `--hover-at LINE:COL`       | Print inferred type of expression at position   |
| `--definition-at LINE:COL`  | Print definition location of symbol at position |
| `--complete-at` / `--references-at LINE:COL`, `--symbols`, `--overlay=PATH=FILE` | Editor modes: completions, references, the outline, unsaved text |
| `--version`                 | Print version                                   |
