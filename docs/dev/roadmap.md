# Roadmap

Where Eskiu stands and what comes next. Per-release detail is in
[`CHANGELOG.md`](../../CHANGELOG.md), and what can change between releases is in
[stability.md](../lang/stability.md).

## Goal

Compute-heavy services are often split across several languages: C for the hot paths, Go
for concurrency, C++ for libraries, Python for glue. Eskiu aims to cover that ground with one
language that compiles to native code through LLVM, calls any C library directly, manages
memory explicitly, and still runs a file directly with `eskiuc run`.

The work has two stages. The first, a systems foundation that can do what C does, is
complete. The second is to make the types that high-throughput services work with
first-class in the language without giving up general systems use.

## Where it is today

- **Tooling.** `eskiuc run` for scripts, `eskiuc repl` for trying code, `eskiuc new` /
  `add` / `build` / `test` for packages, `eskiuc fmt`, and editor support in VS Code-based
  editors, JetBrains IDEs, Neovim, Helix and Zed through the same compiler modes.

- **Apps.** [ui](https://github.com/eskiu-packages/ui) draws native views on iOS and Android,
  the DOM on the web and a webview window on macOS from one Eskiu codebase. `ui serve`
  shows a change in under a second, `ui open` makes Xcode and Android Studio projects whose
  Run builds the Eskiu code, and `ui release` builds for the App Store and Google Play.
  A block, a handler or an effect that throws no longer ends the app: an `ErrorBoundary`
  shows a fallback and `ui_on_error` gets the error
  ([`ui-error-recovery.md`](ui-error-recovery.md)). Packages for location, notifications
  and the camera build on it.
- **Language.** C-style syntax and C integer semantics, structs with methods, structural
  interfaces, monomorphized generics with constraints, sum types with exhaustive `match`,
  closures with escape analysis, exceptions, `defer`/`errdefer`, slices, checked nullable
  pointers, operator overloading, inline assembly, async/await.
- **Standard library.** Collections, strings, JSON, regex, time, random, allocators,
  threads and atomics, an async runtime, TCP and UDP sockets, and HTTP/1.1, HTTP/2 and TLS
  servers.
- **Targets.** Native on macOS arm64, Linux x86-64 and arm64, and Windows x86-64, with
  prebuilt binaries for all four. Cross-compilation to WebAssembly (emscripten and WASI),
  Android and iOS, with static and shared library outputs for app builds, to 32-bit ARM
  (verified on a Nintendo 3DS) and 32-bit x86, and freestanding builds for bare metal (an
  ARM64 kernel boots in QEMU). The C ABI is followed on every target. See
  [`cross-compile.md`](cross-compile.md).
- **Self-hosting.** The compiler is also written in Eskiu (`selfhost/`). It reaches a
  three-stage bootstrap fixpoint, behaves like the C++ compiler over the whole test corpus,
  and is built and checked by CI as `eskiuc-esk`. The C++ `eskiuc` remains the released
  binary because it bundles LLVM. See [`self-hosting.md`](self-hosting.md).
- **EIR.** An IR of its own and native back ends that skip LLVM's code generator
  (`--backend=eir`: ARM64 assembly, C99), passing every run test, with the self-hosted
  compiler building the same EIR byte for byte. It is an experimental back end, not the path
  for release builds: [`eir-spec.md` §8](eir-spec.md#8-status-and-direction).
- **Quality.** Every fix ships with a regression test. CI runs the test suite, the parity
  checks between the two compilers, an `-O0` against `-O2` differential, and fuzzers (a C
  oracle checked against clang, a negative-program corpus, and the stdlib parsers under
  AddressSanitizer).

## Next: 0.19

- **On `develop`, not released.** The first part of the [1.0 checklist](1.0-checklist.md):
  installers that recover and roll back, the same diagnostics from both compilers, the
  experimental LLVM C API driver and its packages. Packages choose
  [the highest version asked for](package-versions.md). Two forms accepted by mistake become
  errors, listed under "Changed" in the changelog, so this is a minor release.
- **Build times.** Measured on `examples/scripts/organize.esk` (11 stdlib imports, the
  file `tests/editor_timing.sh` budgets): lexing all the imported text is about 5% of an
  `-O0` build, parsing about 20%, type checking about 15%, code generation about 45% and
  LLVM's back end the rest; at `-O2` LLVM's optimizer is about 60% of the time. A module
  cache would save the parse and check of the imports (a third of an `-O0` build, a sixth
  of an `-O2` one), and CI's Release build type-checks the file in about 130 ms, so it
  waits until a real package's front end passes about a second; the editor timing budget
  in CI is the signal.
- **Native WebAssembly exceptions.** On emscripten, exceptions run through its
  JavaScript-based runtime, which costs a call into JavaScript at every call that may throw;
  the WebAssembly exception-handling instructions (`-fwasm-exceptions`) would avoid it and
  bring exceptions to WASI. That needs a second lowering of `try` (funclet pads instead of
  `landingpad`) in both compilers.
- **Eskiu in LangArena.** All 50 benchmarks of
  [LangArena](https://github.com/kostya/LangArena) are ported with matching checksums: Eskiu
  runs at C's speed on the 39 algorithmic ones and at about 1.28 times C's time over all 50,
  with byte-identical output from both compilers. Propose it upstream the way the Goose
  language was added (LangArena pull request #28): a directory with the sources, a Makefile and run scripts, a Docker image from the Linux
  release, and the entry in `benchmarks.rb`.

## Next: 1.0

- **A reviewed specification.** The [conformance corpus](../../tests/spec/check.py) checks
  its claims in both compilers. The text is frozen with the 1.0 tag.
- **A faster front end.** The parser's thrown exceptions, the second type-checker run of a
  program without `async` and the `dynamic_cast`s on AST nodes are gone, which took the
  `ui` kit gallery's `-O0` rebuild from 0.47 s to 0.29 s ([`compile-speed.md`](compile-speed.md)).
  The second run of a program with `async` covers only what the lowering wrote. Left: the
  standard library and the packages a program imports are parsed and checked again on every
  build.

## Later, not scheduled

- **Shipping the self-hosted compiler.** 1.0 ships the C++ compiler. The [experimental
  LLVM C API driver](self-hosting.md#experimental-llvm-c-api-driver) emits objects at O0
  through O3, and the [candidate checks](self-hosting.md#candidate-acceptance) cover Linux,
  macOS arm64 and a Windows ZIP under Wine. It takes about 1.12 times the time and twice the
  memory of the C++ compiler on macOS arm64 ([measurements](1.0-checklist.md)): coming close
  to it, and the native Windows and macOS x86-64 checks, are what it needs to become the
  official one. Building the module through the C API instead of writing and parsing IR text
  would save at most 165 ms of 1350 at `-O0` and nothing noticeable at `-O2`. The other half
  of the memory is already in use before code generation.
- **Errors that point at the spec.** A rejection whose reason is not obvious from the
  message alone (a closure that escapes, an `escaping` parameter, a `?*T` used without a
  check, a capture written inside its lambda) ends with the section of
  [`spec.md`](../lang/spec.md) that states the rule, such as `(spec §3.2)`. Section numbers
  move when the spec grows, so the messages need anchors that stay put. Both compilers
  print the same text, which `tc_parity.sh` compares byte for byte.

- **Leaner async frames.** Today every local of an async function is stored in its frame;
  storing only the locals that live across an `await` would make frames smaller. This is
  an optimization, not a correctness issue.
- **HTTP/3.** By binding an existing QUIC library over `extern` rather than writing QUIC.
  A reverse proxy in front of an Eskiu HTTP/1.1 or HTTP/2 server covers most uses today.
- **ui on the web beyond one page.** Prerendering routes to HTML at build time, then
  server-side rendering with hydration, then server functions the ui tool generates.
- **A desktop renderer for ui on `gpu` and `font`.** The native macOS, Linux (GTK 4) and
  Windows (Win32) hosts exist (in Preview); a renderer of its own would draw the same on
  every desktop, without the platform's widgets or a webview.
- **Compile-time `derive`.** Generating code such as serializers from a struct's fields at
  compile time, with no metadata left in the binary. It adds language surface, so it waits
  until after 1.0.

## Non-goals

- Garbage collection. Memory is explicit: `alloc`/`free`, allocators, `defer`.
- Runtime reflection. It would add type metadata to every binary; compile-time generation
  covers the same needs.
