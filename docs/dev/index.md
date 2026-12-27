# Eskiu Compiler: Developer Documentation

This section covers the internals of the compiler: its full compilation pipeline, AST design, type system, semantic analysis, and LLVM-based code generation layer. It is written for contributors who want to understand how the compiler works, add a new language feature, fix a bug, or extend the test suite. Familiarity with C++17 and a basic understanding of LLVM IR are assumed; no prior compiler experience is required.

---

## Quick Start for Contributors

```bash
# Prerequisites: clang++ (C++17), LLVM dev headers, cmake
cmake -S . -B build -DCMAKE_BUILD_TYPE=Debug
cmake --build build -j"$(getconf _NPROCESSORS_ONLN)"

# Run the four test modes against the canonical hello.esk
./build/eskiuc examples/hello.esk --test-lexer
./build/eskiuc examples/hello.esk --test-parser
./build/eskiuc examples/hello.esk --test-typechecker
./build/eskiuc examples/hello.esk --test-codegen

# Compile and link in one step (eskiuc invokes the system C toolchain)
./build/eskiuc examples/hello.esk -o hello
./hello

# Or stop at the object file (.o output, or -c) and link it yourself
./build/eskiuc examples/hello.esk -o hello.o
clang hello.o -o hello
```

Each test mode exits 0 on success and prints a human-readable dump to stdout. A non-zero exit indicates a hard compiler error; diagnostic messages go to stderr with the format `error: file.esk:line:col: message`.

---

## Documentation Map

| Document            | What it covers                                                                                 |
| ------------------- | ---------------------------------------------------------------------------------------------- |
| [`architecture.md`](architecture.md)   | Pipeline stages, AST node hierarchy, visitor pattern, type mappings (Eskiu → LLVM)             |
| [`diagnostics.md`](diagnostics.md) | `--diagnostics=json`: the JSON lines, the diagnostic ids and how both compilers produce them |
| [`abi.md`](abi.md)            | Type lowering, calling convention (sret, varargs), fat pointers, name mangling: the C-ABI contract |
| [`roadmap.md`](roadmap.md)         | Where the project stands, release history, and the road to 1.0 |
| [`compile-speed.md`](compile-speed.md) | Where a compile spends its time, how to measure it (`--time`, Time Profiler), the object cache, what was sped up |
| [`self-hosting.md`](self-hosting.md) | How the compiler is written in Eskiu (`selfhost/`) and how parity/bootstrap keep it honest |
| [`cross-compile.md`](cross-compile.md) | Cross-compiling with `--target`/`--mcpu`/`--mattr`/`--reloc`; hard-float ARM + 3DS `.3dsx`, and Windows x86-64 COFF/PE |
| [`contributing.md`](contributing.md)   | Branch workflow, code style, commit conventions, testing checklist                             |
| [`design.md`](design.md)         | Rationale for key decisions: C-style syntax, no GC, implicit interfaces, monomorphized generics |
| [`async-design.md`](async-design.md) | The async/await lowering: `Future`, the event loop, and the coroutine state machine |
| [`http2-design.md`](http2-design.md) | The HTTP/2 stack: framing, HPACK, streams and flow control, the multiplexed server |
| [`debugging.md`](debugging.md)      | How each `--test-*` mode works, error message format, common failure patterns                  |
| [`api.md`](api.md) | C++ public API reference for the lexer, parser, type checker, and codegen modules              |
| [`eir-spec.md`](eir-spec.md)         | Eskiu Intermediate Representation: opcode set, lowering invariants, and text syntax |
| [`evm.md`](evm.md)                   | Standalone EIR Virtual Machine interpreter (`--run-eir`), runtime architecture, and FFI |
| [`eir-backends.md`](eir-backends.md) | Native EIR backends (`--emit-asm`, `--emit-c`, `--backend=eir`): value model, ABI, runtime, gate |
| [`package-versions.md`](package-versions.md) | How the package manager chooses one version of each package, and the index |
| [`udp-design.md`](udp-design.md) | UDP and `NetAddr` in `<net>`: the API, the per-OS differences, what is left (async calls) |
| [`ui-error-recovery.md`](ui-error-recovery.md) | Historical design note: error recovery in the ui package (`catch (_)`, `ErrorBoundary`), shipped in Eskiu 0.14.0 and ui 0.2.0 |
| [`glossary.md`](glossary.md) | Terms for the compiler's internals: AST nodes, passes, LLVM concepts |
| [`../../kernel/README.md`](../../kernel/README.md) | The freestanding bare-metal ARM64 kernel demo (no libc; boots in QEMU), a worked example of `--freestanding` + inline asm |

---

## Current State

Both compilers implement the whole language and agree over the test corpus; the C++ `eskiuc` is the released binary. The language covers async/await, the full HTTP/2 stack (framing, HPACK with Huffman, streams and flow control, the multiplexed server, and TLS/ALPN), sum types with `match`, monomorphic and bounded generics (`<T: Iface>` / `<T: A + B>`), and a broad stdlib (allocators, threading, sockets, the async runtime, JSON, and more). The type checker is the single type resolver, and codegen consumes its resolved expression types.

The compiler is also **self-hosted**: the whole pipeline is reimplemented in Eskiu under `selfhost/`, reaching a 3-stage bootstrap fixpoint with a code generator feature-complete against the C++ corpus (see [`self-hosting.md`](self-hosting.md)). The Eskiu-written compiler is behaviorally equivalent to the C++ one over the whole corpus (CI-gated) and dual-built as `eskiuc-esk`, with the C++ binary staying the shipped artifact. Release history is in the [changelog](../../CHANGELOG.md); the roadmap is in [`roadmap.md`](roadmap.md).

The editors (the VS Code extension, and the language server `editor/vscode/server.js` for Neovim, Helix, Zed and IntelliJ) get errors, hover, completion, go to definition, references and the outline from `eskiuc` editor modes (`--diagnostics=json`, `--overlay`, `--hover-at`, `--definition-at`, `--complete-at`, `--references-at`, `--symbols`).

---

## Architecture at a Glance

| Component      | Location                | Responsibility                                                                          |
| -------------- | ----------------------- | --------------------------------------------------------------------------------------- |
| Lexer          | `lexer/lexer.cpp`, `lexer/preprocessor.cpp` | Converts source text to a token stream with line/column tracking; runs the preprocessor pass first |
| Parser         | `parser/parser.cpp` + `parse_{decl,stmt,expr}.cpp` (`parser_internal.h`) | Recursive-descent; produces a typed AST from the token stream |
| AST            | `ast/ast.h` (+ `ast_{decl,stmt,expr}.h`) | All node types; visitor interface used by every downstream pass                         |
| Type checker   | `sema/type_checker*.cpp` + `typecheck_*.cpp`; the `ty::Type` IR in `sema/type.{h,cpp}` | Scope resolution, type inference, struct registry, interface satisfaction, signatures; the **single type resolver** that produces a per-expression `ty::Type` table that codegen consumes |
| Async transform | `sema/async_transform.cpp`, `sema/async_lower*.{h,cpp}` | Rewrites each `async fn` into a frame struct + resume function + `*Future<T>` constructor (ordinary AST that normal codegen handles) |
| Code generator | `codegen/codegen_*.cpp`, split by topic (module, type, scope, decl, struct, stmt, expr, unary, member, call, call_expr, template_call, closure, adt, try, safe, byptr, aggcopy, cabi, cabi_sig, repl), and `codegen.h` | Walks the AST via visitor, emits LLVM IR using `llvm::IRBuilder<>`; handles GEP, vtable dispatch, monomorphized generic instantiation, and C ABI lowering for `extern` aggregates; consumes the type checker's resolved type table |
| Driver | `main.cpp` (+ `main_options.h`, `main_modes.h`, `main_tools.h`, `main_compile.h`), `main_support.cpp`, `main_build.cpp`, `cli.cpp`, `diag_json.cpp` | `main.cpp`: CLI dispatch, the `--test-*` and editor modes, driving object emission. `main_support.cpp` resolves the stdlib from the executable's own path and loads the program; `main_build.cpp` links objects into an executable and runs it for `eskiuc run`; `cli.cpp` holds the commands' usage texts and usage errors; `diag_json.cpp` writes `--diagnostics=json` |
| Tools | `repl.cpp` (+ `repl_*.h`), `pkg.cpp` (+ `pkg_*.h`), `build_cache.cpp`, `fmt.cpp`, `doctor.cpp` | `eskiuc repl` over the LLVM ORC JIT; the package manager (`eskiu.toml`, `eskiu.lock`, git fetching, `new`/`add`/`build`/`run`/`test`/`fetch`); the object cache; `eskiuc fmt`; `eskiuc doctor` |

**Pipeline.** lexer → parser → type checker (the single resolver, producing a per-expression `ty::Type` table) → in a program with an `async` function, async transform and a **type checker re-run on the transformed AST** → codegen (consumes that table; `getTypeFromString` dispatches on `ty::Type::parse`, the one grammar interpreter; codegen does not re-derive expression types).

**Where to look first:**

- Adding a new statement or expression type: `ast/ast.h` → `parser/` → `sema/` (`type_checker.cpp` + the `typecheck_*.cpp` split) → `codegen/`, in that order.
- Fixing a type error: start in `sema/type_checker.cpp` and the `typecheck_*.cpp` split; the struct registry and scope stack are both local to those files.
- Wrong IR output: run with `--test-codegen` and inspect the IR; the visitor method for the relevant AST node is in the relevant `codegen/codegen_*.cpp`.
- Tracing a diagnostic: error messages include file, line, and column; the source location is threaded through every AST node from the lexer onward.
