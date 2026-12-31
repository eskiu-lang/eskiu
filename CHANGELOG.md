# Changelog

All notable changes to Eskiu are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the
project follows the compatibility rules in [docs/lang/stability.md](docs/lang/stability.md).

---

## [Unreleased]

### Added

- A package's `[native.NAME]` table takes `wasm32`, a static library for web builds.
- `<websocket>`: WebSocket connections over `ws://` and `wss://`, blocking and async, for
  clients and servers. The handshake takes the options of `<fetch>`.
- `base64url_encode` and `base64url_decode`, and `Bytes_decode_base64`, which tells malformed
  text from empty text.
- `<random>`: `random_bytes` reads the system's cryptographic generator and `Rng_seed_random`
  seeds an `Rng` from it. Seeding from the clock, as `<random>` and `<uuid>` advised, gave
  programs started in the same millisecond the same UUIDs.
- Version tags in `eskiu.toml` are minimums: when packages ask for different versions of the
  same dependency, the highest one asked for is used instead of stopping the build
  ([design](docs/dev/package-versions.md)). A `path` dependency of the root package stands
  for every request for it.
- `eskiuc add NAME` finds a package in the index and adds its latest version. `eskiuc update`,
  `remove` and `deps` move to newer releases, take a dependency out and print the tree.
- `-g` adds debug information (DWARF, or CodeView for MSVC targets), so lldb, gdb and
  profilers show Eskiu functions, lines, variables and types.
- `http_serve_async`, `http2_serve_async` and `http2_tls_serve_async` serve with no limit of
  connections when `max_conns` is 0. A large `max_conns` no longer allocates memory for each one.
- `fs_close` and `fs_flush` return -1 when what was buffered could not be written.
- `eskiu = "0.19"` in `[package]` states the oldest compiler a package needs.
- The Unix and Windows installers support compiler-only installation from
  `ESKIU_ARCHIVE` and verify its local checksum before updating the prefix.
  Both archive installers recover interrupted updates, retain one rollback
  and remove obsolete files only when their recorded SHA-256 still matches.
- The checks between compiler versions cross records of every class, narrow scalars, stack
  arguments and callbacks, and run on macOS and Linux ARM64 too.
- Candidate tests check native installation on separate runners. macOS
  packaging includes an offline rehearsal for installer preparation.
- Local candidate checks cover Android NDK links, Apple Mach-O metadata,
  heap and stack sanitizer probes, and offline signature rehearsals for
  archives and Windows executables.
- The LLVM candidate supports ARM ROPI and RWPI, Darwin dynamic-no-pic
  objects, stdout object streams and EIR compilation with cross GCC.
  Set `ESKIU_TARGET_CC` for external target drivers and `AR` for archives.
  Unsupported combinations now produce diagnostics without invoking Clang.
- ARM64 sanitizer tests under QEMU accept a guest-only runtime directory
  through `ESKIU_ARM64_ASAN_DIR`.
- The experimental self-hosted LLVM driver emits Mach-O and MinGW COFF
  objects. The Windows candidate bundles LLVM and its runtime DLLs.
- The LLVM driver runs bounds traps for `--ubsan` and uses LLVM instrumentation
  with GCC libasan for `--asan` on hosted Linux x86-64 and AArch64.
- The optional Linux `eskiuc-selfhost-llvm` driver emits objects with LLVM 22
  at `-O0` through `-O3`, links executables and shared libraries with GCC and
  builds static archives. It supports x86-64 and AArch64 Linux links and
  i686 Linux, wasm32 and WASI object emission.
- Linux candidate builds compare two independent bootstrap trees and
  normalized archives. The candidate workflow also stages macOS packages.
- The self-hosted driver supports `--c-abi=gcc` for unnamed bitfields passed
  by value on Linux x86-64. Existing projects keep the clang convention.
- Common CPU and feature overrides now use the LLVM C API directly.

- `<utf8>`: `utf8_decode`, `utf8_encode`, `utf8_count`, `utf8_valid` and `utf8_floor`.
- `<sync>`: `ThreadQueue<T>`, a bounded queue between threads, and the waits with a time limit
  `Cond_wait_ms` and `Sem_wait_ms`.
- `EventLoop_block_on` and `Executor_block_on` (`<executor>`) run until a future finishes and
  return its value.
- `multipart_next` goes through every part of a form, with its field name, file name and type.
- `Json_double`, `String_from_int64`, `String_to_int64`, the strict `String_parse_int` and
  `String_parse_int64`, `List_extend`, `sort_stable`, `List_sort_stable_by`, `Rng_shuffle`,
  `path_clean`, `MATH_PI`, `MATH_E`, and `%y %e %I %p` in `time_format` and `time_parse`.
- A type parameter is inferred through a parameter of function type: `map(3, half)` for
  `U map<T, U>(T x, fn(T)->U f)`, from a function's name or a lambda.
- A lambda may return a function type without a cast: `fn(int)->int(int a) { ... }`.
- Common mistakes say what to write: `p->x`, `fn name(...)`, `int a = 1, b = 2`, an array
  where a slice is expected, `alloc` without `import <mem>`, a lambda that calls itself, a
  function inside another, and a program without `main`.

### Changed

- The self-hosted driver compiles faster and with less memory. On macOS arm64, building
  the compiler itself takes 1.15 times the time and 1.7 times the memory of the C++ compiler;
  the packages built at `-O0` took about 3 times both.
- A program with `async` functions is no longer type-checked twice: the second pass covers only
  what the lowering wrote (2.8 ms instead of 6.9 in a small program).
- The rules for 1.x are approved: what stays compatible, for how long, on which platforms,
  and how official packages retire a name ([stability](docs/lang/stability.md)). Security
  reports go through GitHub's private form ([SECURITY.md](SECURITY.md)).
- Two forms the compiler accepted by mistake are errors now. `?fn()->int` is not a type:
  only a pointer can be nullable, so use `?*fn()->int` or a separate flag. A struct pointer
  does not convert to a pointer to interface storage (`A*` for an interface `A`): declare
  an interface value first and pass its address.
- On Windows `<path>` reads `\` as a separator and knows drives (`C:\dir`).
- A `try` without a `catch` or a `finally` is an error, as the specification says, and so is
  a method argument whose literal does not fit its parameter (`s.put(5000000000)` for an
  `int`). Both were accepted.
- `sizeof` is an `int64` in enum values and array dimensions too, as in the rest of the
  language: `sizeof(int) - 5 > 0` was true there and false everywhere else.
- `b++` and `b--` on a `bool` are errors. `true` plus one gave `false`.
- The specification was reviewed against both compilers, and `tests/spec/` checks its claims.

### Fixed

- A global with the name of a C function (`int floor`) no longer hides it from the generic
  functions declared before it, which stopped with `undefined function 'floor'`.
- Inside a generic function, a call that infers its type arguments has a type where one is
  needed: as an arm of `?:` (it printed `unknown type ''` or failed to compile) and before
  `.field`.
- `url_query_add` on an empty `String` crashed.
- Passing a closure parameter on to an `async` function needs it to be `escaping`, since the
  call's frame keeps it. The C++ compiler stopped with an internal error, and the self-hosted
  one accepted it.
- `for`-`in` over a struct whose `data` is an alias of a pointer, a `string` or a `?*T` gives
  elements of the right type, and its `size` must be an integer.
- A generic function indexes a field whose type is an alias of a pointer or an array. It
  stopped with "Cannot index into type".
- Indexing a `*void` is an error. It crashed the compiler.
- The address of a `?*T` is a `*?*T`: `**int q = &p` dropped the null check of `p`. The
  self-hosted compiler accepted `?**int q = &p`.
- The error for a labeled `break` in an `async` function gives its position.
- `?` works in `async` functions, which did not compile with one, and runs the pending
  `errdefer`s and `defer`s.
- An operand read before an `await` keeps the value it had (`n + await f()` when `f` changes
  `n`), and a call that already awaited runs before the next await of the expression.
- A `defer` in a block without an await that leaves an `async` function by `return` runs
  before the future completes. It ran after it, on freed memory.
- A `for`-`in` over a `List<*T>` gives the pointers, not a `T`, and one in a generic `async`
  function may await and `return` past a `defer`.
- `base()[index()]` evaluates the base first. The order was the opposite, and unspecified.
- Slicing an array of arrays gives a slice of rows, `int[][3]`. It compiled to a program that
  crashed.
- A `const` string, struct or array may initialize a global or a `static` local.
- Renaming, hovering and going to the definition work on the names a `match` arm binds, on
  lambda parameters and on generic functions and methods. Renaming a `match` name damaged the
  file.
- A syntax error inside the arguments of a generic call is reported where it is.
- `eskiuc fmt --width` gives the same text when it runs again on a list with a trailing comma.
- "undefined method" names a generic type as it is written, `List<int>`.
- Self-hosted compiler: fields of type `const T*` and elements of an array of them, the result
  type of `operator !`, and a lambda passed to a call in an initializer.
- `HashMap<int, V>` and `Set<int>` with keys that are multiples of 65536 were quadratic.
- A UTF-8 byte order mark at the start of a CSV, JSON or `.env` text is skipped.
- `JsonValue_as_int`, `_as_double`, `_as_bool` and `_as_cstr` read a missing value as 0, false
  or "" instead of crashing.
- `time_sleep_ms` sleeps the whole time when a signal arrives, `String_repeat` with a huge
  count no longer writes past its buffer, and `fs_glob` walks a tree once for `**/**`.
- The HTTP/1.1 servers and `http_recv` answer `Expect: 100-continue`; curl waited a second
  before sending a large body.
- `http_reply` leaves out a content type with a line break, which added headers.
- A read and a write of `<net_async>` may wait on the same socket: the second one silently
  replaced the first, whose future never completed.
- `Executor_stop` works from another thread; it left a loop with nothing to do waiting forever.
- Adding a timer to an event loop no longer searches the whole table.
- `<log>` may be used from several threads while its file rotates: lines were lost to stderr and
  the program could abort.
- `url_decode`, `path_basename` and `path_extension` accept their output's own text.
- Functions keep a frame record on ARM64, as clang's do, so backtraces, profilers and
  AddressSanitizer reports no longer skip callers.
- The self-hosted compiler passes a record that holds an instance of a generic enum the same
  way at the definition and at the call.
- A program that declares `strcmp` with a result other than `int` and catches an exception
  compiles.
- The self-hosted parser rejects bounds on enum parameters and missing
  separators in function types. Both parsers preserve NUL bytes in AST dumps.
- Both compilers now agree on the diagnostic corpus, including generic
  instantiation context, pointer spellings and standard library paths.
- The self-hosted checker rejects postfix `?` on enum values such as `Option<int>`
  even when the function returns the same enum. Use `match` to handle absence.
- The self-hosted LLVM driver now gives its IR a stable source name. Repeated builds
  on Linux previously embedded a different temporary filename in each object.
- A correct program could fail to compile once in a while with "Undefined variable or
  function: List_free" (or another generic function): a node the type checker replaced left its
  type behind, and one that codegen made later at the same address took it.
- An asm constraint that LLVM cannot read is an error; it was accepted without a message.
- The self-hosted compiler rejects `null` for a function type with a nullable pointer in
  its signature, such as `fn()->?*int`.
- The self-hosted LLVM driver links `--asan` programs with the system's C compiler on
  macOS, and its objects name the version of macOS they were built on.

## [0.18.0] - 2026-12-25

### Added

- `Future_check(f)` (`<future>`): for code that drives a future by hand, throws the exception
  the future failed with.

### Fixed

- On 64-bit Windows, `va_arg` of an `int` (or another type under 8 bytes) read the wrong
  arguments after the first one: each has an 8-byte slot there.
- An exception thrown by an async function after a suspension reaches the `try` that awaits
  it. It used to end the program with "uncaught exception", because it left through the event
  loop. The future keeps the exception and the `await` throws it, also when it was thrown
  before the first suspension, which leaked the function's frame. Pending `defer`s run on the
  way out, and `select2` and `join2` fail with the input that failed. `Future<T>` has a new
  header field, `error`: code that copies its layout must follow it, and a `try` around a
  call that is not awaited there now has to be around the `await`.
- `eskiuc fetch` no longer fails now and then with "unable to read tree" right after
  updating a package: git's automatic gc, which a fetch can start in the background, is off
  for the package mirrors, so it cannot repack one while a checkout reads it.
- `eskiuc fetch` follows the remote: its default branch when that changed, branches and tags
  deleted there no longer resolve, and a branch `d` replaced by `d/x` no longer stops every
  fetch.
- `--dev` and `--safe` accept constants computed with `+ - *` (`const int DAY = 24 * 3600;`,
  `case K + 1:`), so `import <regex>` builds with them.
- `for (x in ...)` with an `await` in its body reads a List through a pointer to it, as the
  loop without one does: over `*list` it no longer corrupts the function's frame, and a body
  that grows the list no longer reads freed memory.
- The self-hosted compiler builds an async `for` over a call's result and over a
  multidimensional array.
- `<eventloop>`: an event of a closed descriptor no longer reaches a new registration of the
  same number, and `EventLoop_del_timer` with a fired timer's id no longer cancels another
  timer (ids are not reused). On Windows and WebAssembly each loop has its own descriptors.
- `<net_async>`: dropping a read future that a newer one replaced leaves the newer one alone,
  and a read or accept that finds nothing keeps waiting instead of completing with -1.
- `<net>`, `<fetch>`: the error numbers and `SOL_SOCKET` of WebAssembly, where
  `net_would_block` was always 0.
- `fs_write_all` returns 0 when closing the file fails (a full disk).
- `String_appendf`, `String_format`, `url_encode`, `url_query_add`, `path_join` and
  `path_dirname` accept the destination's own text as an argument.
- `http_recv` replaces what the `HttpReq` held instead of appending to it, and
  `FetchOptions_init` clears `body_sent`.
- A JSON integer keeps its 64 bits: `JsonValue_as_int`, `JsonValue_int` and
  `JsonValue_stringify` went through a double, so an id past 2^53 came out as another number.
- `<tls>`: one connection's error no longer ends the others served by the same thread
  (OpenSSL's error queue is cleared before each call), and `tls_server_ctx` sends the
  intermediate certificates of `cert_file`, without which clients rejected the server.
- `process_run` stops a child at `timeout_ms` also while it writes without a pause.
- `String_substring` accepts `self` as its destination.
- `<multipart>` links on Windows. There, `time_sleep_ms` of a negative time returns at once.
- `http_worker_loop` waits between failed accepts instead of using a whole core.

## [0.17.1]

### Added

- UDP in `<net>`: `net_udp_bind`, `net_udp_open`, `net_sendto`, `net_recvfrom`,
  `net_udp_connect` and `net_set_broadcast`, over `NetAddr`, an IPv4 or IPv6 address and port
  (`net_addr_parse`, `net_addr_resolve`, `NetAddr_format`, `NetAddr_equal`,
  `net_local_addr`). A socket bound to `""` takes IPv6 and IPv4 peers; a datagram longer than
  the buffer is cut the same way on every OS; on Windows a send to a closed port no longer
  breaks the next receive. Design in `docs/dev/udp-design.md`.
- `net_set_nonblocking` is in `<net>` (it was in `<net_async>`, which still has it through
  `<net>`), for a program that polls a socket from its own loop.
- `eskiuc repl` runs on Windows, exceptions included: the JIT registers the SEH unwind tables
  of the code it loads and reaches DLL symbols through 64-bit addresses. All the REPL
  transcripts run in the Windows CI.
- `<libc>` declares `strtok` and `strtok_r` (on Windows, `strtok_r` calls the CRT's
  `strtok_s`), so ported C code that splits strings builds without its own `extern`.

### Fixed

- Builds that run at once (`eskiuc test`, two terminals) no longer fail fetching the same
  package or native library ("could not unpack", "could not create"): each unpacks into a
  directory of its own and the first to finish wins. Both compilers.
- Windows: a test no longer crashes at start (0xC0000043) because another test's build was
  copying a package's DLL (onnxruntime.dll) next to it in `build/tests`: each DLL is copied
  under a name of its own and renamed into place, and one in use is kept. Both compilers.
- A native library whose download fails is reported as a failed download (and falls back to
  the system's library) even when curl exits 0, as curl 8.14 does with `--retry` for a
  missing `file://` URL. Both compilers.
- A function whose parameters are pointers spelled one way passes where a fn type spells
  them the other way: the C++ compiler rejected `handle(*HttpRequest, *HttpResponse)` for
  `http_serve`'s `fn(HttpRequest*, HttpResponse*)->void`, the tutorial's own example (the
  self-hosted compiler accepted it).

- `-Wformat` no longer checks `sscanf` and the rest of the scanf family as printf-style
  functions: `sscanf(s, "%d", &n)` warned that `%d` expects an int. Both compilers.

- On 32-bit targets (wasm32, 32-bit ARM, i686), `size_t`, `ssize_t` and `c_long` across
  function values: an extern such as `memset` or `strlen` used as a `fn(...)` value took
  and returned the C width while its callers passed an `int64` (on wasm32, a "function
  signature mismatch" trap), and an Eskiu function C calls back through an extern's
  `fn(..., size_t)` parameter received the C width where it expects an `int64`. Both
  compilers.

- On emscripten, `<dns>`'s `addrinfo` and `<net>`'s `timeval` and receive and send
  timeout options had the macOS layout and numbers: `dns_resolve` read the wrong fields
  and `net_set_recv_timeout` and `net_set_send_timeout` set a different option.

### Changed

- A program built for `wasm32-unknown-emscripten` gets a heap that grows on demand and a
  1 MiB stack, where emscripten's defaults (a fixed 16 MiB heap, 64 KiB of stack) failed
  programs that run natively. A `--link-arg=-s...` of the program's own still wins. Both
  compilers.

- CI builds and tests the compiler against the newest LLVM (Homebrew's `llvm`, 23) as well
  as LLVM 22, which the releases keep using.

- The Book of Eskiu is a beginner's tutorial now: Part I teaches the language in order,
  each chapter ends with a summary and exercises, the rules a beginner does not need yet
  moved to the reference in Part II, and new sections cover installing on Windows, a mutex,
  threads or async, UDP, Option or `?*T`, `eskiuc test` and the ui package.

- The documentation was reviewed against the compiler: the tutorial follows a learning
  path and teaches `defer`, slices, labeled `break`, `catch (_)`, async and scripts; a new
  commands page covers the command line, packages, the object cache and editors
  (`build.md` keeps building from source); the grammar has the syntax it was missing; the
  spec's sections are numbered cleanly; patch releases are defined as breaking nothing.

- The logo is a geometric cat head, in the README, the site, the book and the VS Code
  extension.

## [0.17.0]

### Added

- `--dev`, the profile to develop with: every `--safe` check and the `-Wall` lints, at the
  default `-O0` (an explicit `--safe=LIST` or `-O<n>` still applies). In a package,
  `eskiuc build --dev`, `eskiuc test --dev` and `eskiuc run --dev [-- ARGS]` use it. Both
  compilers.

- `eskiuc COMMAND --help` (or `-h`) prints the usage of every command (`new`, `add`,
  `build`, `run`, `test`, `fetch`, `fmt`, `repl`, `doctor`) and does nothing else. `fmt
  --help` opened a file named `--help`, `new --help` created a package by that name, and
  `build --help` and `test --help` needed an `eskiu.toml`.

- `--time` prints the wall time of each compile phase, the link and the total on stderr,
  as `ESKIU_TIME_PHASES=1` did (which still works), now with the link and the total.

- An object cache, on by default (`--no-cache`, `ESKIU_NO_CACHE=1` or `ESKIU_CACHE=0` turn it off): a compile that writes an executable
  or object file reuses the object of an earlier compile with the same sources (every
  imported file, the standard library and packages included), compiler, target and flags,
  so only parsing and the link run again; the warnings are printed again. A program in a
  package (a directory with an `eskiu.toml`) keeps its objects in the package's
  `.eskiu-cache` directory, which ignores itself in git; any other file uses the platform's
  cache directory (`~/Library/Caches/eskiu` on macOS, `~/.cache/eskiu` on Linux,
  `%LOCALAPPDATA%\eskiu\cache` on Windows); `ESKIU_CACHE_DIR` overrides both. At most 1 GiB
  per directory (`ESKIU_CACHE_SIZE`), least recently used out first. `--time` shows hits and
  misses (docs/dev/compile-speed.md).

- `eskiuc test` runs several tests at a time (`-j N`, default half the cores), selects
  tests by name (`eskiuc test inv 'combat_*'`), kills a test that runs past `--timeout`
  (default 60 s), and prints one JSON object per test with `--json`. A test ends as
  `pass`, `fail`, `build-failed`, `timeout` or `crashed` (by a signal); its output goes to
  `build/tests/NAME.log` and is shown when it fails. Exit code 0 when all pass, 1 when one
  does not, 2 for a wrong command line.

### Changed

- A redefinition (struct, union, enum, function, global, type alias, interface, extern) is
  followed by a note at the earlier declaration, `note: FILE:LINE:COL: 'Event' is first
  defined here`, which names the module when that file is a stdlib module's (`(in <json>)`)
  or a dependency's (`(in package 'ui')`); in `--diagnostics=json` it is a note of the
  error. The errors that only follow from the clash (a member, an argument count or a
  struct literal written for the other declaration, a method on its result) are no longer
  reported, and a second function body with another signature is one error, not two. Both
  compilers.

- A syntax error at text a macro produced is followed by a note that names the macro,
  its module and definition, and what it expanded to: `const int CLOCK_MONO = 3;` after
  `import <time>;` gave only `Expected declaration, got INT_LIT`; now `note: ...
  'CLOCK_MONO' is a macro (from <time>, defined at .../time.esk:53) and expands to '6'
  here; rename yours or #undef it`. Both compilers.

- A failed `--safe` check prints one line to stderr with the file, line and column of the
  operation and what went wrong (`main.esk:12:20: index 7 out of bounds for length 4`,
  `integer overflow in '+'`, `null pointer dereference`, `slice [2..9] out of bounds for
  length 5`), flushes stdout and aborts. It used to trap with no message (SIGTRAP); the
  program now ends with SIGABRT (exit status 134 in a POSIX shell, 3 on Windows). A
  `--freestanding` build still traps without a message. The check itself is unchanged
  (a compare and a branch); the report is one shared function per object file. Both
  compilers print the same report.
- Under `--safe`, slicing a raw pointer or a `string` (`p[lo..hi]`) checks the pointer for
  null in the self-hosted compiler too, as `eskiuc` did.
- Editors: the VS Code extension and the language server (Neovim, Helix, Zed, the
  IntelliJ plugin) share one implementation (`editor/vscode/project.js` and
  `features.js`), so they find the same program, report the same diagnostics and give the
  same answers. The server takes the extension's settings (`compilerPath`,
  `compilerFlags`, `entryPoint`, `checkOnType`, `checkDelay`) in `initializationOptions`
  or `workspace/didChangeConfiguration`, waits `checkDelay` after an edit like the
  extension, and reports why a rename is refused. The IntelliJ plugin has settings for the
  entry point, checking while typing and the delay.
- Editors: find references and rename cover every file of the program, from the declaring
  file or from any file that uses the symbol; a symbol declared outside the program's
  files (the stdlib, a package) is not renamed.
- Editors: saving a file checks the other open files again (what it declares changes what
  they see). Columns after non-ASCII text are right (the compiler counts bytes, editors
  UTF-16 units).
- A wrong command line exits with code 2 in every command, with one message format:
  `error: unknown option '--x' (see 'eskiuc --help')`, or `error: CMD: ...` for a command.
  An unknown compiler option, a bad option value (`-O9`, `--safe=nope`) and a missing
  input exited with 1. A failed compile, link or test is still 1 (docs/lang/build.md,
  "Exit codes"). The self-hosted driver does the same.

---

### Fixed

- A keyword used as a name (`in`, `fn`, `match`, a type name) is reported as `expected a
  name, found keyword 'in'` in every position: a for-in loop variable (`for (in in xs)`)
  and a lambda's parameter now say so too in both compilers, and the self-hosted compiler
  no longer says `Expected parameter name`, `Expected struct name` or `Expected enum
  member name` there; it also puts `In struct 'S': ` before an error in a struct member,
  as the C++ compiler does.

- `<args>`: an option registered without dashes (`ArgParser_option_int(&p, "w", "width",
  ...)`) was never matched, silently. A name without dashes now means the same as with
  them: a one-letter one is the short option (`-w`), a longer one the long option
  (`--width`).

- A record or array over 16 bytes is copied in memory (memmove, memset or memcpy from a
  constant), never loaded and stored as one value. An assignment such as
  `*self = State{}` of a record holding arrays of records made LLVM build thousands of
  `insertvalue`s and its instruction selection then took a minute at -O2 for one file of a
  game (67.5 s to 2.4 s). Programs behave the same.
- Editors check a file in its program: the root is the `entryPoint` setting, else the
  `main` of the nearest `eskiu.toml`, else the top of the file's importers, when it
  reaches the file through `import "..."`. A file that used a function declared in a file
  imported earlier by the program, not by itself, was checked from a sibling that imports
  it and showed a false "undefined function". Unsaved text is passed with `--overlay`,
  also for a file imported indirectly, and only the file's own diagnostics are shown; a
  syntax error in another file that stops the program is shown as a note instead of a
  clean file.
- `--definition-at`, `--references-at` and rename: a local with the name of a function or
  a global no longer takes the global's place (the function's declaration found nothing
  and its calls resolved to the local, so a rename changed the local). Both compilers.

### Removed

- The browser playground: the site's playground page, the home page's link to it and the
  `playground/` service. Running native code sent by anyone needed a sandboxed server of its
  own; the quickstart installs the compiler in a minute instead, and agents run code
  through the MCP's `eskiu_run`.


## [0.16.3]

### Security

- `<eventloop>` on Windows and WebAssembly grows its poll set as descriptors are
  registered. It was a fixed table of 4096 (Windows) or 1024 (WebAssembly) entries, and a
  registration past its end wrote out of bounds.

- `fetch_last_error()` keeps one message per thread. Every failed fetch wrote one global
  buffer, so two threads failing at once could corrupt the heap.

- The HTTP/1.1 servers and `http_recv` answer 400 to a head over `HTTP_SERVE_MAX_HEAD`
  (64 KiB) however it is split into reads. The limit was checked only while the end of
  the head was still missing, so a longer head could get through.

- `fs_temp_file` and `fs_temp_dir` reject a prefix with a `/` or `\` (EINVAL). The prefix
  was joined to the temporary directory as given, so `"../x-"` created the file or
  directory outside it.

- The preprocessor stops a file whose macros expand to more than 16 MiB of replacement
  text with an error. A duplicating macro nested a few dozen times took time and memory
  exponential in its size. Both compilers.

- Lowering a generic async function no longer builds and sorts the list of all 2^n
  subsets of its n type parameters to write an awaited type in terms of them (out of
  memory from about 28 parameters, undefined from 32). The subsets are walked in the same
  order, at most 65536 of them. Both compilers.

- `eskiu.toml` rejects a control character (tab, newline, ...) in a dependency's `git`,
  `rev` or `path`, and `eskiu.lock` is never written with one. A tab or newline in a path
  dependency's name went into the tab- and newline-separated lock as is and could add or
  replace an entry for another package.

- A web build copies a package's `[web]` assets only from inside the package: an asset
  that is a symbolic link, or lies under one, is skipped with a warning, and so is a
  symbolic link inside an asset directory. A dependency could list a link to any file the
  user can read and have it copied into the published output. The self-hosted driver also
  rejects an asset spelled with `..` or as an absolute path, as `eskiu.toml` does. Both
  compilers.

- A `[native.NAME]` archive whose `lib` directory is a symbolic link, or holds one that
  leads out of the archive, is refused, when it is unpacked and when a build uses the
  cached copy. The SHA-256 check covers the archive's bytes, not what a link in it
  reaches, so such an archive made the build link from (and on macOS rewrite and re-sign
  libraries in) a directory outside it. The self-hosted driver no longer follows a link
  when it rewrites a `.dylib`. Both compilers.

- The playground runs a program's output through a cap as it is read, kills the program's
  whole process tree when it ends or times out (and any process that left it), and runs
  nothing unless its container has no network (`--network none`, the API on a Unix socket;
  see `playground/README.md`). Output was buffered whole before the cap, a forked process
  outlived its request, and programs could reach the network.

- The VS Code extension honors Workspace Trust: in a workspace you have not trusted it
  ignores the workspace's `eskiu.compilerPath`, `eskiu.compilerFlags` and
  `eskiu.entryPoint` and does not run a `build/eskiuc` from it. The standalone language
  server searches the workspace for a compiler only when its client says it is trusted, and
  the IntelliJ plugin only for trusted projects. Opening a repository could run a program it
  shipped.

- CI: every workflow's token is read-only except the job that creates the release, actions
  are pinned by commit, and each marketplace token reaches only the step that publishes
  with it.

## [0.16.2]

### Changed

- A struct, union or array parameter over 16 bytes passes between Eskiu functions as a
  pointer to a copy the caller makes, on every target and every call path (direct, method,
  generic, interface, function value, closure, async). By-value semantics are unchanged. LLVM
  no longer spreads such a record into one argument per field at each call, so a call that
  takes a large struct literal is much smaller: a `Row(Style{padding: 8}) {}` element of the
  ui package costs about 105 bytes of WebAssembly instead of 468. A struct literal starts as
  a copy of its type's constant default value and stores only the fields it gives. Extern C
  functions, `export` entries and C callbacks keep the C ABI. Both compilers. Objects built
  by 0.16.1 do not link with ones built by 0.16.2: rebuild everything.

- Warnings are reported in every file of the program's own, not only in the root file: a
  file imported from under the program's directory (the nearest one above the root file
  with an `eskiu.toml`, else the root file's) is linted like the root file. The standard
  library and dependencies are still libraries and are not linted. A package's modules
  imported from its `main.esk`, and a ui app's sources (which the ui tool's generated entry
  imports), now get `-Wformat`, `-Wdeprecated` and the `-Wall` checks. Both compilers.

### Fixed

- The self-hosted compiler names the location in "cannot assign to read-only location 'b'",
  as eskiuc does.
- `-Wall` no longer reports a variadic function's `...` as an unused parameter. Both
  compilers.

---

## [0.16.1]

### Added

- `*T const` and `const *T const`, the star-first spellings of a const pointer (`T* const`,
  `const T* const`): the same type, in both compilers. The docs and the Book write pointers
  star first throughout (`*T`, `const *T`, `*T const`), and the spec says how to make a
  device's registers volatile without volatile fields.
- `-Wformat` checks the calls of a printf-style function the program declares: a variadic
  function or extern whose last fixed parameter is `string fmt` (such as ui's `textf`), as
  it checks printf's. Both compilers.

### Fixed

- WebAssembly: a program that throws or catches links with newer emsdks, which no longer link
  in C++ mode by default when the driver is emcc (`__cxa_begin_catch` and `__cxa_end_catch`
  were undefined): eskiuc passes `-sDEFAULT_TO_CXX=1` with exceptions. Both compilers.
- A `--target` build for WebAssembly (emscripten), Android, iOS or visionOS whose toolchain is
  missing says so (`emcc was not found: install Emscripten ...`) instead of falling back to
  the host's cc and its "unrecognized option" errors.
- `<fetch>`: HTTPS loads OpenSSL 4 (`libssl-4-x64.dll`, `libssl.so.4`, `libssl.4.dylib` and
  Homebrew's `openssl@4`) when OpenSSL 3 is not there. MSYS2 ships OpenSSL 4.1, so on
  Windows an `https://` request failed with `FETCH_ERR_NO_TLS`.
- Self-hosted compiler: a member access through a const pointer (`P* const q`, then `q.v`)
  emitted invalid IR, and reassigning a local `int* const` was not an error.

---

## [0.16.0]

### Added

- visionOS targets: `--target arm64-apple-xros1.0` (and `-simulator`) links through
  `xcrun -sdk xros` / `xrsimulator` with no `$CC`, and predefines `TARGET_OS_IPHONE` and
  `TARGET_OS_VISION`, in both compilers (`docs/dev/cross-compile.md`).

- Editors: go to definition, find references, rename and hover work on a type name wherever a
  type is written (parameter, return, local and field types, `*T`, `?*T`, `T[]`, `T[N]`,
  generic arguments, casts, `sizeof(T)`, struct literals, constraints, alias targets) and at
  the type's declaration, for structs, unions, enums, interfaces and aliases. Hover shows the
  declaration (`struct Point`). Both compilers.

- `<fetch>`: `FetchOptions.body_sent`, when set, points at a counter the request stores the
  body's bytes sent so far in as they go, for upload progress (a recording to a server, a
  large POST).

### Changed

- The compiler's sources (C++ and the self-hosted compiler) are split into files of about
  600 lines by topic, and the stdlib's larger modules keep their parts in private
  directories (`stdlib/_fetch/`, `stdlib/_json/`, ...) that tools skip. No behavior change.

### Fixed

- Editors (VS Code, IntelliJ, any LSP client): a file that is a part of a module
  (`import "part.esk";`) is checked in its module, so it sees the types and names the module
  declares before it. Diagnostics, hover, go to definition, references, completion and
  signature help work in parts, also nested ones and parts in other directories
  (`editor/vscode/flatten.js`).

---

## [0.15.1]

### Added

- `install.sh --with-ui` (`ESKIU_WITH_UI=1` for `install.ps1`) also installs the `ui` tool
  from eskiu-packages/ui's release, checked against its SHA256SUMS; `install.ps1` keeps
  `ui.exe` across an update of `eskiuc`.
- The site has a page for coding agents (`agents.html`: install, `--diagnostics=json`,
  `ui agent web --json`, `ui test`, the `ghcr.io/eskiu-lang/agent` image and the MCP
  server) and an `llms.txt`.
- `ESKIU_SYSTEM_LIBS=SDL3,...` links the system's copy of a library a package ships in
  `[native.NAME]` instead of downloading the archive (`*` names every one). The build
  looks for `libNAME` in `LIBRARY_PATH`, `pkg-config`'s directory for it and the usual
  library directories. A build for this machine whose download fails (offline) links the
  system's library when there is one, with a warning, instead of stopping. Both compilers.
- A package can list files a web build needs next to its page: `[web] assets =
  ["web/gpu-naga.wasm"]` in its `eskiu.toml`. A `wasm32-unknown-emscripten` build in that
  package, or in one that depends on it, copies them into the output's directory. Older
  compilers reject the table, so a package that adds it needs 0.15.1. `eskiu.toml` arrays
  of strings may span lines.
- `eskiuc build FILE.esk` builds that file of the package (an example, a tool) with the
  package's dependencies, to `build/FILE`, in place of the package's main.

### Changed

- `eskiuc doctor` reports SDL3 the way a build gets it: the `[native.SDL3]` archive of a
  package (the current one or one already fetched), cached or still to download, else the
  system's `libSDL3`, with what to do when there is neither. It used to look for SDL3's C
  headers, which no build uses.
- The LLVM code generator marks scalar parameters and results of Eskiu functions
  `noundef`, and a function `nounwind` when nothing it does can throw. Code at `-O2` is
  unchanged on the test corpus; `-O0` objects are about 4% smaller.

### Fixed

- Compiling a file of a package directly (`eskiuc src/main.esk`, what `ui` runs) used
  `eskiu.lock` as it was after a dependency was edited in `eskiu.toml` (switched from git to
  a local `path`, or to another rev), so the old source was built until `eskiuc fetch`. It
  now resolves the dependencies again when the lock does not match the manifest, as
  `eskiuc build` does.
- A program of several input files failed to parse when an import of a later file used a
  type or a generic that an earlier file's imports declared: `eskiuc a.esk b.esk` reported
  `Expected ';'` at `return Ok<GpuSurface, string>(s);`. What `eskiuc build file.esk` ran
  before (the package's main and the file, as one program) hit it in the gpu package.
- A generic function instantiated while compiling another function saw that function's
  locals, so `List_push` or `List_free` failed to compile in a function with a local named
  `free` ("Call target is not a function", with no location). Errors at a call in the code
  generator now give the file, line and column, and say when a variable hides a function.
- `--target` for the other macOS architecture on a Mac (`x86_64-apple-macosx11.0` from
  Apple silicon, or arm64 from an Intel Mac) linked the object as the host's architecture and
  failed; the driver now links it with `cc -target` (or `$CC -target` when `CC` is set and
  does not select a target itself).
- An output in a directory that did not exist yet (`-o build/app.html`, `-c -o`,
  `--emit-header`) failed in the C driver, emcc or the file write; the compiler now creates
  that directory first, in both compilers.

---

## [0.15.0]

### Added
- `--diagnostics=json` prints errors and warnings on stderr as JSON lines, one object per
  diagnostic: severity, a stable `id` per kind (`undefined-variable`), message, file,
  line, column, the range of the token there, the warning's flag and "did you mean"
  hints as their own fields, and the notes that go with it. It carries the same
  diagnostics as the text form, which stays the default. Both compilers print the same
  JSON; the format and the id list are in docs/dev/diagnostics.md.
- `src_file()`, `src_line()` and `src_col()` as a parameter's default value give the
  position of each call that leaves the argument out, so a library can record where it
  is called from (`void Text(string s, int line = src_line())`). Each is a constant at
  the call, with no cost in code that does not use them.
- `HttpLimits.max_body` sets the largest request body the HTTP/1.1 and HTTP/2 servers
  accept (default `HTTP_SERVE_MAX_BODY`, 1 MiB; a body past it is answered 413), so a
  server taking uploads no longer needs its own copy of the stdlib.
- A shared library (`.so`, `.dylib`, `.dll`) with `export` functions now offers only those:
  the rest of the program and the standard library it uses are hidden, with no linker
  version script or `.def` file.
- `log_set_rotation(max_bytes, keep)` in `<log>` rotates the log file by size, keeping
  `keep` old files (`app.log.1` the newest).
- `export` before a function definition makes it a C entry point: C, Rust or any language
  that calls C calls it by its name with the target's C calling convention, structs and
  unions by value included, while Eskiu code calls it as before. `--emit-header FILE`
  writes the C declarations of a program's exported functions and of the types they reach
  (records with their bitfields and packing), so `eskiuc lib.esk -o liblib.a` and `eskiuc
  lib.esk --emit-header lib.h` give C a library and its header. Both compilers, every back end
  (LLVM, and the EIR C and ARM64 ones).
- Prebuilt binaries for Intel Macs (`eskiuc-macos-x86_64.tar.gz`), which `install.sh`
  picks on an x86_64 Mac.
- On Windows, `install.ps1` also installs llvm-mingw (checked against a pinned SHA-256)
  into the install's `toolchain` folder when no C driver is on PATH, so programs link with
  no separate toolchain install (`ESKIU_TOOLCHAIN=1` forces it, `0` skips it). `eskiuc`
  finds a toolchain there when none is on PATH, and with llvm-mingw it links exceptions
  against libc++ instead of libstdc++.
- `eskiuc doctor` lists what the machine has for each kind of build (the C driver, git,
  curl, tar, OpenSSL, SDL3, Emscripten, the Android NDK, the iOS SDK, devkitARM) and what
  to install for what is missing.
- `-ffp-contract=fast` lets the compiler fuse a multiply and an add into one fused
  multiply-add (rounded once); without it each floating-point operation rounds, so results
  stay the same on every target. Both compilers.
- `-fstrict-aliasing` gives the optimizer C's aliasing rule (scalar type-based alias
  information): a store of one scalar type is assumed not to change a value of another.
  Unions, bytes and a variable read through a pointer cast keep aliasing everything. Off by
  default; both compilers.
- `eskiuc fmt --width N` also breaks code lines longer than N after the commas of their
  outermost bracketed list; without it the formatter's output does not change.
- `<json>`: `json_parse_doc(src)` parses into a `JsonDoc` whose nodes and strings live in
  one arena, about three times faster than `json_parse` plus `JsonValue_free`; the document
  is read-only and `JsonDoc_free` frees it.
- The self-hosted compiler links a package's `[native.NAME]` libraries, fetching and
  checking them as the C++ compiler does.
- The self-hosted compiler has the EIR backends: `eskiuc-esk --emit-c` and `--emit-asm`
  write the same C and ARM64 assembly as `eskiuc`, and `eskiuc-esk --backend=eir` builds
  programs through them (assembly on arm64 outside Windows, C with any `$CC` elsewhere),
  without clang or LLVM.
- `--backend=eir` at `-O0` on arm64 assembles its output itself: an integrated ARM64
  assembler writes the Mach-O or ELF object, with no external assembler (LangArena's 50
  benchmarks build in 2.0 s instead of 4.6 s). `ESKIU_EIR_EXTERNAL_AS=1` uses the system
  C driver instead.
- `--emit-asm` rejects the options its assembly cannot honor (`-O1` and up, `--safe`,
  `--mcpu`, ...), as `--backend=eir` does on that path; they were ignored.
- `tests/index.sh` prints the test catalog from each test's first comment, and `run.sh`
  fails on a test without one.

### Changed
- The compiler is faster: the `ui` kit gallery's `-O0` object (about 47,000 lines of IR,
  nearly all of it the `ui` library and the stdlib) builds in 0.29 s instead of 0.47 s, and
  type-checks in 0.06 s instead of 0.19 s. The parser no longer throws an exception to
  back out of a statement it first tried as a declaration or of a comparison it first tried
  as a generic call, a program without `async` is type-checked once instead of twice, and
  AST node kinds are compared instead of `dynamic_cast`. A compiler built with the plain
  `cmake -S . -B build` is now a Release build (it was unoptimized, and three times slower).
  `ESKIU_TIME_PHASES=1` prints the time of each phase; docs/dev/compile-speed.md has the
  breakdown and how to profile.
- `<regex>` searches with a lazily built DFA for where the match ends and one over the
  reversed pattern for where it starts, and finds the groups over the match only, with a
  bounded backtracker (the Pike VM when the match is long): two to three times faster on
  log-like text and about 12% faster on short, dense matches with groups (a `{{(.*?)}}`
  template), with the same results (checked against the Pike VM alone by a test and the
  regex fuzz target). A pattern with an assertion that can repeat in a loop without
  consuming (`(?:^|a)*`) runs on the Pike VM alone.
- TLS (`<tls>` servers and `<fetch>`'s HTTPS client) asks for TLS 1.2 or newer and turns
  off compression and renegotiation, whatever the OpenSSL defaults; a server whose key
  does not match its certificate is refused when the context is made. The client loads
  OpenSSL and makes its shared contexts once, also from several threads at once.
- The kernel demo's heap is a first-fit allocator, so `free` gives memory back.
- `--backend=eir` takes `-O` on every target: at `-O1` and up it writes C and compiles it at
  that level (always with `-fno-strict-aliasing`), arm64 included, and only an `-O0` build
  on arm64 goes through the ARM64 assembly, which has no levels.
  Every run test on the C list behaves the same at `-O2` (`EIR_OPT=2 tests/eir/check.sh`,
  in CI on Linux).
- Building against an LLVM without RTTI (the llvm-project release tarballs) stops at
  configure time with an explanation instead of failing to link. LLVM's headers are
  included as system headers, and the compiler's own sources build without warnings (CI
  builds with `-DESKIU_WERROR=ON`).
- `fetch_basic` and `fetch_async` use numeric addresses only; the host name cases moved to
  `fetch_dns`, which `ESKIU_RESOLVER_TESTS=0` skips with `dns_connect`.
- CI runs the Windows build on pull requests and on `main`, the EIR C backend on Linux,
  and fails when the editor modes exceed their time budget; a release fails when its
  Windows build does.

### Fixed
- The playground's rate limit trusts `X-Forwarded-For` only from the proxies in
  `TRUSTED_PROXIES` and takes the first untrusted hop from the right, so a client cannot
  reset its limit with a forged header (pull request #1, from MarioACo).
- Windows paths: an import of `C:/...` or `C:\...` is absolute (it was joined to the
  importing file's directory), and a file path written with backslashes keeps its directory
  for its relative imports. Both compilers.
- A `?:` with a `null` arm inside a generic function (`key == null ? null : copy(key)`) no
  longer fails with an invalid phi: the literal is a pointer even where the checker records no
  type for it.
- The EIR builders (C++ and self-hosted) treated a prototype as an `extern` until its
  definition was built: a call written before the definition passed a closure argument as a
  C function pointer (the C++ compiler rejected the program, the self-hosted one built a
  binary that crashed), which broke building the self-hosted compiler through EIR. A
  prototype of a function the program defines is now an ordinary function.
- The self-hosted EIR builder printed its errors and went on, exiting 0; it now stops with
  status 1 as the C++ one does.
- A thread started under the EIR backends kept 8 bytes until it was joined (a thread that
  detaches itself leaked them): the handle is now the `pthread_t` itself, as with LLVM.
- `<fetch>`'s host lookup thread detaches itself instead of detaching through the handle
  `thread_create` returns, which is opaque (a crash with the EIR backends on Linux).
- The kernel demo's allocator masks IRQs around its free list: a preempted task could
  corrupt it.

---

## [0.14.1]

### Added
- Native EIR backends that skip LLVM's code generator: `--emit-asm` (ARM64), `--emit-c`
  (C99), `--emit-obj`, and `--backend=eir`, which builds through the normal driver
  (`#pragma link`, implied libraries, `-c`, `.a`, `eskiuc run`). Exceptions, threads and
  `exception_text` run on a small C runtime. Options that only change LLVM's output (`-O`,
  `--safe`, `--freestanding`, ...) are errors under it. See `docs/dev/eir-backends.md`.
- `tests/eir/check.sh` runs the run tests through a backend (as `tests/run.sh` does, C
  companions included) and fails when a test that passed stops passing; CI runs it on macOS.
- The self-hosted compiler's `--test-eir` is a port of the C++ EIR builder and prints the
  same text for every run test; `tests/selfhost/eir_parity.sh` gates it in CI.
- The EIR backends pass structs and unions by value to and from C functions and hand C a
  function taking or returning one (or a `va_list`) through a thunk with the C signature.
- `<csv>`: `CsvReader` reads a CSV one row at a time with no String per field
  (`CsvReader_init`, `CsvReader_next`, `CsvReader_field`, ...): each row's fields are
  NUL-terminated in a buffer the reader reuses. `csv_parse` is now built on it, so both
  read every input the same way (checked against the previous `csv_parse` over 300000
  random inputs). Summing three columns of a 100000-row CSV takes half the time it does
  through `csv_parse`.
- `String_append_bytes(s, p, n)` (`s.append_bytes(p, n)`) appends `n` bytes from a
  pointer, NULs included; it was only available as an internal function.
- `<regex>`: `Regex_search_at(&re, text, len, start, &m)` searches `len` bytes from offset
  `start`, and `Regex_iter` / `RegexIter_next` go through every match as Go's `FindAll`
  does (after an empty match the search moves on one code point).

### Fixed
- A field of a packed struct (`packed`, `#pragma pack(N)`, or a struct inside one) was read
  and written with its type's alignment although its address may not have it, which LLVM
  may turn into wider or paired accesses (and which traps on 32-bit ARM). Each such access
  now carries the alignment its address is known to have (1 under `packed`, at most N under
  `pack(N)`), in both compilers.
- `-O2` and `-O3` now run LLVM's loop and SLP vectorizers, as clang does; the pipeline had
  them off. CLBG n-body runs in about half the time.
- A C math `extern` with the C signature (`double sqrt(double)`, `float powf(float,
  float)`, ...) is declared as reading and writing no memory, so the optimizer can hoist,
  merge and inline it (`sqrt` becomes an instruction): `fabs`/`floor`/`fmin`/... on every
  target, the functions that may set `errno` only on Darwin, where clang defaults to
  `-fno-math-errno` and libm never sets it. Not under `--freestanding`.
- `<json>`: `JsonValue_push` walked the whole array on each call, so building an array of
  n elements took O(n^2) time (80000 elements: 4.3 s, now under 0.1 s). `JsonValue_len` and a
  loop over `JsonValue_at(v, i)` are linear too.
- `<json>` stringifies numbers with its own shortest round-trip algorithm (Ryu) instead of
  `printf` and `strtod`, and copies plain strings in place: building and stringifying a
  document is about 2.5 times faster (LangArena Json::Generate 2.2 s to 0.9 s). The text is
  byte for byte the same as before (checked over 82 million values).
- `json_parse` reads a number of up to 15 significant digits with a decimal exponent within
  10^±22 straight from the text with one exact multiplication or division (the double
  `strtod` gives), and the rest with `strtod` in place, instead of copying each number
  into a String for `atof`; plain runs inside strings are copied at once. Parsing a
  document of numbers is about 1.4 times faster.
- `<map>`: `Map<V>` keeps each key's hash, so a lookup compares hashes before strings and
  a removal or a growth no longer rehashes the keys it moves; lookups and removals are up
  to twice as fast. The iteration order is unchanged.
- `<base64>` encodes about 3.6 times and decodes about 4.7 times faster (500 KB buffers:
  encode 1.53 s to 0.42 s, decode 1.50 s to 0.32 s, ahead of Go's `encoding/base64`). Each
  character is looked up in tables that give its bits already in place, and word-aligned
  buffers are read and written a word at a time. Results and errors are the same as before
  for every input.
- EIR: a cast between `float` and `double`, or between a pointer and an integer, now emits
  its conversion; a closure call converts its arguments to the parameter types; a top-level
  function used as a closure goes through a `__fnptr_` thunk; an extern's function
  parameter receives a C function pointer; `continue` inside a `switch` no longer crashes
  the compiler; a repeated prototype no longer defines the function twice.
- `--test-eir` output is deterministic: records are laid out in declaration order and as
  the program first names them (no longer every generic instance the checker saw, in hash
  order), and a vtable global prints its functions instead of an uninitialized operand.
  The async lowering names its temporaries in the same order whichever C++ compiler built
  `eskiuc`.
- EVM: integer `/` and `%` by zero stop the program instead of yielding 0, and
  `ptrtoint`, `inttoptr`, `fptrunc` and `fpext` are executed.
- EIR integers follow C everywhere: the builder makes the promotions and usual arithmetic
  conversions explicit and every backend holds a value normalized to its type; constant
  expressions fold with the type checker's rules.
- EIR lowering now covers `alloc_with`, struct and union layout as C lays it out (bitfields,
  unnamed bitfields, `#pragma pack`), generic enum instances, field defaults, `for-in`,
  labeled `break`/`continue`, `defer` scoping, `errdefer` on `?`, `dbg`, operators and
  locals inside generic instances, and evaluates an assignment's target once and first.
- `<regex>` had no way to search from an offset: searching `text + off` ran `strlen` on
  every call, so finding all matches was quadratic, and it lost the text before the cut, so
  `^`, `\b` and `\B` were wrong there. `Regex_search_at` keeps that text as context and
  reports offsets into the whole text.
- `<regex>` searches are much faster: the search skips text where no match can start (by
  the bytes a match can begin with, and by a byte every match must contain), its scratch
  memory is allocated once per compiled regex instead of on every call (a search running
  while another thread holds it allocates its own, so a `Regex` can still be searched from
  several threads at once), and threads that cannot read the next byte are dropped. A
  log-scanning benchmark went from 25.2 s to 1.8 s and a template one from 7.4 s to 3.1 s.

## [0.14.0]

### Added
- `catch (_)` catches any exception without binding a variable; it is the last catch of a
  `try`. `exception_text()`, inside any catch, describes what was caught as the
  uncaught-exception report does (`int 7`, `string "boom"`). The text belongs to its catch
  block, also across an `await` in an `async` function, and a function of the program's own
  named `exception_text` hides the builtin.
- `[native.NAME]` packages for iOS (`ios-arm64`, `ios-arm64-simulator`,
  `ios-x86_64-simulator`) and Android (`android-arm64`, `android-x86_64`), and for any
  `--target` build: the archive for the target's platform is fetched and linked as for the
  host.

### Fixed
- `--target x86_64-w64-mingw32` passed structs to C functions with the System V convention
  instead of the Windows x64 one, so a call into a DLL could crash. Every `--target` is now
  normalized first (`x86_64-w64-windows-gnu`).
- A build for iOS or Android no longer embeds an rpath to this machine's package cache.

## [0.13.0]

The first public release. Code that compiles with 0.13.0 keeps compiling in every 0.13.x
([stability.md](docs/lang/stability.md)).

### The language
- C syntax and C integer rules: promotions, the usual arithmetic conversions, `bool` as
  `!= 0`, element-counting pointer subtraction, `sizeof` of a type or an expression, octal,
  hex and binary literals with `_` digit separators.
- Run-time integer behavior is defined at every optimization level: overflow wraps, a
  shift count is taken modulo the width, a zero divisor traps, `MIN / -1` wraps, and float
  to integer saturates.
- Structs with methods and dot syntax, field defaults, unions, bitfields and packed
  structs laid out as the target's C compiler lays them out; enums whose members are
  constant expressions; type aliases.
- Generics with inferred type arguments and interface bounds (`<T: Ord>`), generic structs
  with inline methods, and dot calls on generic instances (`list.push(8)`).
- Trailing blocks: a call statement may end in a block, passed as its last argument, so
  `Column(style) { ... }` is `Column(style, void() { ... })`.
- Structural interfaces as first-class values, sum types with exhaustive `match`, closures
  with escape analysis, operator overloading, labeled `break`/`continue`, `?:`,
  `do`/`while`, `static` locals and multidimensional arrays.
- Default parameter values (`void connect(string host, int port = 443)`, struct literals
  of constants included: `V3 up = V3{0.0, 1.0, 0.0}`) and `dbg(e)`,
  which prints an expression's source and value to stderr and yields the value.
- `deprecated("use X")` on functions, and "did you mean" hints on misspelled names.
- Scripts: a file may have statements at the top level, which run in order as an implicit
  `main` with the arguments in `argc` and `argv`; its top-level variables are globals the
  functions can see.

### Memory and safety
- No garbage collector: `alloc<T>` (zeroed memory) and `free`, and explicit allocators in
  `<alloc>` (bump, arena, pool, first fit) and `<sysheap>`.
- `defer` and `errdefer`, slices (`T[]`), checked nullable pointers (`?*T`) with
  flow-sensitive narrowing, `must_use`, `const` receivers, and an opt-in `--safe` build
  that traps on out-of-bounds indexes, signed overflow and null dereferences, each
  category on its own with `--safe=bounds,overflow,null`.
- Locals, `alloc_with` blocks and sum-type values start at zero.
- Warnings on by default for common mistakes (string comparison by address, printf
  formats, the address of a packed member, dangling local addresses, huge locals, an
  ignored `Result`, an `await` while a mutex is locked), with `-Wall`, `-Wextra`,
  `-Werror` and `-w`.

### Concurrency and errors
- `async`/`await` on any expression and in every control-flow construct, with
  cancellation, `spawn`, `select2`/`join2`, timers and channels over an event loop.
- Threads (`thread_create`/`thread_join`) and atomics (`<atomic>`: 32-bit, 64-bit and
  pointer cells, fetch operations, relaxed forms, fences).
- `try`/`catch`/`finally`/`throw`; an uncaught exception prints its type and value.
- `Result`, `Option` and `Either` with the `?` operator. `Result` with `?` is the way to
  report an expected failure, and `?` passes an error up through functions whose
  `Result` types differ only in the success type; `throw` is for unrecoverable errors
  (spec §6.10).

### C interop and targets
- `extern` functions and variables, with structs and unions passed and returned by value
  in the target's C ABI (AArch64, x86-64 SysV and Windows, 32-bit ARM, 32-bit x86,
  wasm32), callbacks (also ones taking a C `va_list`), `va_list` and variadic functions.
- `<ctypes>`: `size_t`, `ssize_t` and `c_long` for `extern` declarations, passed at the
  target's C width (32 bits on 32-bit targets), so one declaration is right everywhere.
- Inline assembly with outputs, inputs and clobbers; `volatile` accesses; `intrinsic`.
- `#pragma link` and implied libraries, so no `-lm`, `-lc++` or `-lpthread` flags.
- macOS, Linux and Windows hosts; cross-compilation with `--target` (including bare-metal
  `none` triples and `--freestanding`); `-O0` to `-O3`.
- WebAssembly: `wasm32-unknown-emscripten` (linked by `emcc`) and WASI. The standard
  library and async runtime run there (an event loop over `poll()`), and exceptions work
  on emscripten through its runtime.
- Android (`aarch64-linux-android24`, armv7, x86_64; linked with the NDK's clang) and iOS
  (devices and the simulator; linked through `xcrun`).
- Static (`.a`, `.lib`) and shared (`.so`, `.dylib`, `.dll`) library outputs, for apps
  that link Eskiu code from Xcode, Gradle or emscripten builds.
- `--subsystem=windows` links a Windows program that opens its own window without a
  console.

### Standard library
- Collections (`List`, `Map`, `HashMap`, `Set`), strings and bytes, math, sorting, random
  numbers, regex (RE2 syntax over UTF-8), time and calendars, UUIDs.
- `<sort>` is libc++'s `std::sort`, `std::partial_sort` and `std::nth_element`
  (`sort<T>`, `sort_partial<T>`, `sort_nth<T>`), so code ported from C++ orders tied
  elements the same way; `List_reserve`, `List_resize` and `List_copy_from` in `<list>`.
- Files, directories, globbing and temp files (`<fs>`), child processes (`<process>`),
  environment and `.env` files, DNS, sockets, URLs.
- JSON, CSV, base64, hashes (SHA-256, SHA-1, MD5, HMAC-SHA256), multipart forms.
- An HTTP client (`<fetch>`, with HTTPS through the system OpenSSL), and HTTP/1.1, HTTP/2
  and TLS servers, blocking and async.
- Command-line helpers: argument parsing (`<args>`), terminal colors (`<term>`), logging
  (`<log>`) and console input.
- `_result` forms of the calls that report a status code or `null`, so `?` works with the
  standard library: `fetch_result`, `fetch_with_result`, `fs_read_text_result`,
  `fs_write_text_result`, `fs_append_text_result`, `json_parse_result`,
  `process_run_result`, `sh_result`.
- `<libc>` declares the common C library for code that wants it directly.

### Tools
- `eskiuc run file.esk` and `#!/usr/bin/env -S eskiuc run` shebangs.
- `eskiuc repl`, an interactive session over the LLVM JIT (macOS and Linux).
- A package manager: `eskiuc new`, `add`, `build`, `run`, `test` and `fetch`, with git and
  path dependencies pinned in `eskiu.lock`.
- A package can ship the native libraries it binds: `[native.NAME]` in `eskiu.toml` lists a
  prebuilt archive per platform with its SHA-256, which the first build that links the
  library downloads and checks into `~/.eskiu/native`; the build links against it with no
  `-L`.
- `eskiuc fmt`: one statement per line, consistent spacing and indentation (type
  arguments as `List<int>`), without
  changing a program's tokens.
- Editor support for VS Code-based editors and JetBrains IDEs: errors as you type,
  completion, hover, signature help, go to definition, find references, rename, outline,
  formatting and quick fixes.

### Self-hosting
- The compiler is also written in Eskiu (`selfhost/`), built as `eskiuc-esk`, and checked
  against the C++ compiler over the whole test corpus and against itself through a
  three-stage bootstrap. Both compilers give the same diagnostics and warnings.

### Known issues
- `eskiuc repl` is not available on Windows: the JIT does not register the unwind tables
  Windows exceptions need. `eskiuc run` works there.
