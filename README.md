<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/logo-dark.svg">
    <img src="assets/logo-light.svg" alt="Eskiu logo" width="72">
  </picture>
</p>

<h2 align="center">eskiu</h2>
<p align="center">A systems programming language: native code through LLVM, explicit memory and the C ABI, from firmware to native apps.</p>
<p align="center"><sub>Part of the <a href="https://reactvision.xyz">ReactVision</a> family</sub></p>
<p align="center">
  <a href="https://eskiu-lang.org">eskiu-lang.org</a> &nbsp;&middot;&nbsp;
  <a href="docs/lang/getting-started.md">Documentation</a> &nbsp;&middot;&nbsp;
  <a href="https://eskiu-lang.org/quickstart.html">Quickstart</a> &nbsp;&middot;&nbsp;
  <a href="CHANGELOG.md">Changelog</a>
</p>

<p align="center">
  <a href="https://github.com/eskiu-lang/eskiu/actions/workflows/ci.yml"><img src="https://github.com/eskiu-lang/eskiu/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <a href="CHANGELOG.md"><img src="https://img.shields.io/badge/version-0.18.0-6448d4" alt="Version 0.18.0"></a>
  <img src="https://img.shields.io/badge/LLVM-21%2B-orange" alt="LLVM 21+">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue" alt="License: MIT"></a>
</p>

---

Eskiu gives you C's control over memory and calling conventions, plus generics, sum types,
closures and `async`/`await`. It compiles to native code through LLVM and calls C libraries
directly, and `eskiuc run file.esk` (or a `#!/usr/bin/env -S eskiuc run` shebang) runs a
source file the way you would run a Python or Ruby script.

It is used in production at [ReactVision](https://reactvision.xyz): the
[ViroReact](https://eskiu-lang.org/case-study-reactvision.html) renderer moved its AR/VR
rendering modules from C++ to Eskiu and uses about 85% less memory, and a
[Nintendo 3DS](https://eskiu-lang.org/case-study-3ds.html) runs an on-device AR demo whose
logic is written in Eskiu.

- **C-style and C-compatible.** C syntax and integer rules, structs, unions, bitfields and
  `extern` declarations laid out and called the way the target's C compiler does it.
- **More than C.** Generics, structural interfaces, sum types with exhaustive `match`,
  closures, operator overloading and `async`/`await`.
- **Explicit memory with guard rails.** No garbage collector: `alloc`/`free`, allocators,
  `defer`, slices, checked nullable pointers and an opt-in bounds-checked build (`--safe`).
- **A batteries-included stdlib.** Collections, strings, JSON, regex, an async runtime and
  HTTP/1.1, HTTP/2 and TLS servers.
- **Self-hosted.** The compiler is also written in Eskiu (`selfhost/`) and builds itself.

It runs natively on macOS (arm64), Linux (x86-64 and arm64) and Windows (x86-64), and
cross-compiles to any of them, to WebAssembly (emscripten and WASI), to iOS and Android,
and to 32-bit ARM and x86. For an app's own build it writes static and shared libraries
(`-o libtracker.a`, `-o libtracker.so`); see
[docs/dev/cross-compile.md](docs/dev/cross-compile.md). It also runs on bare metal: the
screenshot below is an Eskiu kernel booting on ARM64 in QEMU with no libc.

<p align="center">
  <img src="assets/kernel.png" alt="Eskiu kernel running in QEMU" width="420">
</p>

## A script

```eskiu
#!/usr/bin/env -S eskiuc run
import <fetch>;
import <json>;
import <io>;

let r: Response;
if (fetch("https://api.github.com/repos/llvm/llvm-project", &r) != 0) {
    return 1;
}
*JsonValue repo = Response_json(&r);
if (repo == null) {
    return 1;
}
printf("%s has %lld stars\n", JsonValue_as_cstr(json_get(repo, "full_name")),
       JsonValue_as_int(json_get(repo, "stargazers_count")));
```

A script needs no `main`: its statements run in order, and a `return` ends it with that exit
code. [`examples/scripts/`](examples/scripts/) has longer ones: a to-do list in a JSON file,
a GitHub repository report and a downloads folder organizer.

## Systems code

```eskiu
import <mem>;
import <io>;

enum Shape {
    Circle(float),
    Rect(float, float)
}

float area(Shape s) {
    match s {
        Circle(r)  -> { return 3.14159 * r * r; }
        Rect(w, h) -> { return w * h; }
    }
    return 0.0;
}

int apply(fn(int)->int f, int x) { return f(x); }

int main() {
    *Shape shapes = alloc<Shape>(2);
    defer free(shapes);                          // runs on every exit path
    shapes[0] = Circle(1.0);
    shapes[1] = Rect(2.0, 3.0);
    for (i in 0..2) {
        printf("area %d = %.2f\n", i, area(shapes[i]));
    }

    int k = 10;
    printf("%d\n", apply(int(int x) { return x + k; }, 5));   // closure capturing k
    return 0;
}
```

```
$ eskiuc run shapes.esk
area 0 = 3.14
area 1 = 6.00
15
```

## Tools

`eskiuc` is also the toolchain around the language:

```
$ eskiuc repl                    # try code line by line
> int[3] xs = {3, 1, 2};
> xs[0] * 10
30

$ eskiuc new hello && cd hello   # a package: eskiu.toml + src/main.esk
$ eskiuc add jsonx --git https://github.com/someone/jsonx --rev v1.0
$ eskiuc run                     # fetches, builds and runs

$ eskiuc fmt src/main.esk        # format in place
```

Dependencies are git repositories or local directories, pinned to a commit in
`eskiu.lock`, and imported as `import <jsonx/parse>;`. Editors get errors as you type,
completion, signatures and quick fixes through the
[VS Code extension](editor/vscode) (also Cursor, Antigravity and VSCodium), the
[IntelliJ plugin](editor/intellij) and a language server for Neovim, Helix and Zed.

The [eskiu-packages](https://github.com/eskiu-packages) organization publishes packages:
[gpu](https://github.com/eskiu-packages/gpu) (WebGPU compute, 3D and machine learning),
[onnx](https://github.com/eskiu-packages/onnx), [tflite](https://github.com/eskiu-packages/tflite),
[compress](https://github.com/eskiu-packages/compress), [audio](https://github.com/eskiu-packages/audio),
[font](https://github.com/eskiu-packages/font) and [nds](https://github.com/eskiu-packages/nds).

## Stability

Eskiu is stable since 0.13. Code that compiles with a 0.N.0 release keeps compiling in every
0.N.x release. A later minor release may still change the language or the standard
library before 1.0, but never by surprise: a renamed or removed function keeps working for a
whole minor release, marked `deprecated`, and each use prints a warning that names its
replacement. The rules are in [docs/lang/stability.md](docs/lang/stability.md).

## Install

On macOS (Apple silicon or Intel) or Linux (x86-64 or arm64):

```bash
curl -fsSL https://eskiu-lang.org/install.sh | sh
eskiuc doctor
```

`sh -s -- --with-ui` also installs the `ui` tool for native apps (on Windows, set
`ESKIU_WITH_UI=1` first). Coding agents: [Eskiu for agents](https://eskiu-lang.org/agents.html)
and [llms.txt](https://eskiu-lang.org/llms.txt).

On Windows (x86-64):

```powershell
powershell -c "irm https://eskiu-lang.org/install.ps1 | iex"
eskiuc doctor
```

The scripts pick the prebuilt binary for your platform and verify its checksum. `eskiuc`
links programs with a C toolchain (`cc`, `clang` or `gcc`); on Windows the script installs
llvm-mingw next to `eskiuc` when there is none. `eskiuc doctor` lists what the machine has
for each kind of build and what to install for the rest. The archives are also on the
[releases page](https://github.com/eskiu-lang/eskiu/releases).

To build from source you need LLVM 21 or newer (22 recommended) built with RTTI, which the
packaged ones are (apt.llvm.org, Homebrew, your distribution; not the llvm-project release
tarballs), CMake 3.20+ and a C++17 compiler:

```bash
git clone https://github.com/eskiu-lang/eskiu && cd eskiu
cmake -S . -B build && cmake --build build
./build/eskiuc examples/hello.esk -o hello && ./hello
```

## Documentation

| | |
|---|---|
| [Quickstart](https://eskiu-lang.org/quickstart.html) | Install and run your first programs |
| [Tutorial](docs/lang/getting-started.md) | The language, step by step |
| [The Book of Eskiu](https://eskiu-lang.org/the-book-of-eskiu.html) | A longer guide, from basics to async and C interop |
| [Language reference](docs/lang/spec.md) | Every construct and the standard library |
| [Commands and tooling](docs/lang/commands.md) | `eskiuc run`, packages, tests, the object cache, editors |
| [Examples](examples/) | Small programs, from hello world to an HTTP/2 server |
| [Stability](docs/lang/stability.md) | What can change between releases |
| [Compiler internals](docs/dev/index.md) | Architecture, ABI notes and design decisions |
| [Changelog](CHANGELOG.md) | Every release and what changed |

## Contributing

For sensitive reports, follow the [security reporting instructions](SECURITY.md) before sharing details.

Track [1.0 readiness](docs/dev/1.0-checklist.md) for language design, compiler tests and compatibility.

Bug reports are welcome; please include the program and the `eskiuc --version` output.
For language changes, follow the [proposal process](docs/dev/contributing.md#proposals).
Scoped fixes can go straight to a pull request. [docs/dev/contributing.md](docs/dev/contributing.md) covers
the build, the test suite and the two compilers that every language change has to keep in
step.

## License

MIT. See [LICENSE](LICENSE). A [ReactVision](https://reactvision.xyz) project.
