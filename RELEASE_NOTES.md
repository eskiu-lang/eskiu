# Eskiu 0.17.1

Eskiu 0.17.1 adds UDP networking, brings the REPL to Windows and rewrites the Book of Eskiu
as a tutorial for beginners. Nothing in it breaks a program that compiles with 0.17.0.

## New

- **UDP in `<net>`.** `net_udp_bind`, `net_udp_open`, `net_sendto`, `net_recvfrom`,
  `net_udp_connect` and `net_set_broadcast`, over `NetAddr`, an IPv4 or IPv6 address and
  port (`net_addr_parse`, `net_addr_resolve`, `NetAddr_format`). A socket bound to `""`
  takes IPv6 and IPv4 peers, and a datagram longer than the buffer is cut the same way on
  every OS.
- **`eskiuc repl` on Windows**, exceptions included.
- **`strtok` and `strtok_r`** in `<libc>`, and `net_set_nonblocking` in `<net>`.

## Fixes

- A function whose pointer parameters are spelled `*T` now passes where a function type
  spells them `T*` (the tutorial's HTTP handler was rejected).
- `-Wformat` no longer checks the scanf family as printf-style functions.
- On 32-bit targets (wasm32, 32-bit ARM, i686), `size_t`, `ssize_t` and `c_long` keep their
  widths across function values.
- On emscripten, `<dns>` and the socket timeout options use the right layout and numbers,
  and a program gets a growing heap and a 1 MiB stack.
- Builds that run at once (`eskiuc test`) no longer collide when fetching the same package
  or native library, or when copying a package's DLLs next to their programs on Windows.
- A failed download of a native library is reported as one even when curl exits 0.

## Documentation

- The Book of Eskiu teaches the language in order, with a summary and exercises at the end
  of every chapter; the detailed rules moved to its reference part.
- The tutorial follows a learning path, a new commands page covers the command line,
  packages and editors, and the grammar and the spec were brought up to date.
- A new logo.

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
