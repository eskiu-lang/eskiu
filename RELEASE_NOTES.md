# Eskiu 0.19.0

Eskiu 0.19.0 adds debug information, WebSockets and a better way to use packages. The
language specification was checked against both compilers, and the errors that came up are fixed.

## What is new

- **Debugging.** `-g` adds debug information, so lldb, gdb and profilers show Eskiu functions,
  lines, variables and types.
- **Packages.** `eskiuc add NAME` finds a package in the index and adds its latest version;
  `update`, `remove` and `deps` do the rest. When packages ask for different versions of the same
  dependency, the highest one is used instead of stopping the build.
- **WebSockets.** `<websocket>` opens connections over `ws://` and `wss://`, blocking or async, for
  clients and servers.
- **Standard library.** `random_bytes` from the system's secure generator, `<utf8>`,
  `ThreadQueue<T>`, waits with a time limit, stable sorts and strict number parsing.
- **Errors that say what to write**, for common mistakes such as `p->x`, `int a = 1, b = 2` or
  using `alloc` without `import <mem>`.
- **Stability.** The rules for 1.x are approved: what stays compatible, and for how long
  ([stability](https://github.com/eskiu-lang/eskiu/blob/main/docs/lang/stability.md)).

## Things to check when you update

Some programs that compiled by mistake are errors now:

- `?fn()->int`: only a pointer can be nullable. Use `?*fn()->int` or a separate flag.
- A pointer to a struct where a pointer to an interface is expected. Declare an interface value
  first and pass its address.
- A `try` without a `catch` or a `finally`, and `b++` or `b--` on a `bool`.
- A closure parameter passed on to an `async` function has to be `escaping`.
- A method argument whose literal does not fit its parameter.

Two results change: `sizeof` is an `int64` in enum values and array dimensions too, and on Windows
`<path>` reads `\` as a separator and knows drives.

## Fixes

- **Async functions.** `?` works in them, `defer` runs before the future completes, and an operand
  read before an `await` keeps its value.
- **Compiler.** A correct program could fail once in a while with "Undefined variable or function".
  Renaming in the editor works on the names of a `match`.
- **Networking.** A read and a write can wait on the same socket, and the HTTP servers answer
  `Expect: 100-continue`.
- **Standard library.** A `HashMap` with integer keys that are multiples of 65536 is no longer slow,
  `<log>` can be used from several threads, and reading a missing JSON value no longer crashes.

The full list is in the [changelog](https://github.com/eskiu-lang/eskiu/blob/main/CHANGELOG.md).

## Install

**macOS (Apple Silicon and Intel) and Linux (x86-64, arm64)**

```bash
curl -fsSL https://eskiu-lang.org/install.sh | sh
eskiuc doctor
```

**Windows (x86-64)**

```powershell
powershell -c "irm https://eskiu-lang.org/install.ps1 | iex"
eskiuc doctor
```

Or download an archive below. To build from source you need LLVM 21 or newer (LLVM 22
recommended, built with RTTI) and CMake 3.20+:

```bash
git clone https://github.com/eskiu-lang/eskiu
cd eskiu && cmake -S . -B build && cmake --build build
```
