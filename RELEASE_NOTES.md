# Eskiu 0.18.0

Eskiu 0.18.0 makes exceptions work across `await` and fixes about thirty errors found in an
audit of the compilers and the standard library.

## What changes

- **Exceptions in async functions.** An exception thrown after a suspension reaches the `try`
  around the `await`; it used to end the program with "uncaught exception". `defer`s run on the
  way out, and `select2` and `join2` fail with the input that failed. Code that drives a future
  by hand can throw its exception with `Future_check(f)`.

Two things to check when you update:

- `Future<T>` has a new header field, `error`: code that copies its layout must follow it.
- A `try` around an async call that is not awaited there has to be around the `await`.

## Fixes

- **Data.** JSON integers keep their 64 bits, and `fs_write_all` reports a file that fails to
  close (a full disk).
- **TLS.** One connection's error no longer ends the others of its thread, and the server sends
  the intermediate certificates of `cert_file`.
- **Async networking.** Events of a closed descriptor no longer reach a new one with the same
  number, and timer ids are not reused.
- **Async loops.** `for (x in ...)` with an `await` in its body is safe over a List that a
  pointer names, and while the body grows it.
- **Packages.** `eskiuc fetch` follows the remote's default branch and its deleted branches, and
  no longer fails now and then with "unable to read tree".
- **Processes.** `process_run` stops a child at `timeout_ms` also while it writes.
- **Strings.** `String_appendf`, `String_substring`, `path_join` and others accept the
  destination's own text as an argument.
- `--dev` and `--safe` accept constants computed with `+ - *`, so `import <regex>` builds with
  them, and `<multipart>` links on Windows.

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
