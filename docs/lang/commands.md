# Commands and tooling

What `eskiuc` does besides compiling one file: running and timing builds, the object cache,
exit codes, packages and their tests, the modes that print what each compiler phase produced,
and editor support. The compiler flags themselves are listed in the
[spec, §16](spec.md#16-cli-flags); building `eskiuc` from source is in [build.md](build.md).

## Getting help

`eskiuc --help` lists the compiler's options; `eskiuc COMMAND --help` (or `-h`) prints the
usage of a command (`new`, `add`, `build`, `run`, `test`, `fetch`, `fmt`, `repl`,
`doctor`) and does nothing else. For `run`, only a `--help` before the script is the
command's: one after it is the program's argument.

## Compiling, running and formatting

| Command | What it does |
|---|---|
| `eskiuc file.esk -o prog` | Compile and link an executable (a `.o` name, or `-c`, stops at the object file) |
| `eskiuc run file.esk [-- ARGS]` | Compile to a temporary executable, run it with `ARGS` and delete it; the exit code is the program's |
| `eskiuc repl [file.esk ...]` | An interactive session: each input is compiled and run as you type it ([spec, REPL](spec.md#163-the-repl)) |
| `eskiuc fmt [--check] [--width N] file.esk ...` | Format files in place, or report the ones that would change |
| `eskiuc doctor` | List what this machine has for native, package and cross builds, and what to install for the rest |
| `eskiuc file.esk -g -o prog` | With debug information, for [lldb, gdb and profilers](getting-started.md#debugging-and-profiling--g) |
| `eskiuc file.esk --dev -o prog` | The development profile: every `--safe` check and the `-Wall` lints |

## Timing a build

`--time` prints the wall time of each phase of a compile on stderr: loading and parsing,
type checking, IR generation, optimization, writing the object, linking, and the total.
`ESKIU_TIME_PHASES=1` in the environment does the same for every compile (a Makefile's,
say). See [compile speed](../dev/compile-speed.md) for what each phase is.

```
$ eskiuc --time -O2 app.esk -o app
phase start                 0.0 ms  (total      0.0 ms)
phase load+parse           21.4 ms  (total     21.4 ms)
...
phase emit-object        1830.2 ms  (total   1985.0 ms)
phase link                 40.1 ms  (total   2025.1 ms)
phase total              2025.3 ms
```

## Object cache

By default the compiler keeps the object of each compile that writes an executable or an object file,
and a later compile of the same sources with the same compiler, target and flags reuses
it: only loading, parsing and the link run again. A test suite built one file at a time
gets the most from it, since most of its files do not change between runs. An edit to any
file the program imports (the standard library and packages included), another flag,
another target or another build of the compiler makes a new object. The warnings of the
compile are printed again on a reuse.

| Variable or flag | Effect |
|---|---|
| (default), `--cache` | Use the cache. |
| `--no-cache`, `ESKIU_NO_CACHE=1`, `ESKIU_CACHE=0` | Do not use it (the variables reach every compile of a Makefile). |
| `ESKIU_CACHE_DIR=DIR` | Keep the objects in `DIR` instead of the default places below. |
| `ESKIU_CACHE_SIZE=MIB` | Size limit in MiB (default 1024); past it the least recently used objects are removed. |

Where the objects go, without `ESKIU_CACHE_DIR`:

- A program in a package (the nearest directory up from its root file with an `eskiu.toml`)
  keeps them in the package's `.eskiu-cache` directory. The directory holds a `.gitignore`
  that ignores it, so git never shows it, and removing the package removes its cache.
- Any other file keeps them in the user's cache directory: `~/Library/Caches/eskiu/obj` on
  macOS, `$XDG_CACHE_HOME/eskiu/obj` (else `~/.cache/eskiu/obj`) on Linux,
  `%LOCALAPPDATA%\eskiu\cache\obj` on Windows.

Each cache directory also has a `CACHEDIR.TAG`, which backup tools that honor it skip.
`--time` shows whether the compile was a `cache hit` or a `cache miss`. Deleting the
directory empties the cache. See [compile speed](../dev/compile-speed.md#the-object-cache)
for the key and measurements.

## Exit codes

Every command exits with:

| Code | Meaning |
|---|---|
| 0 | Success. |
| 1 | The work failed: a compile error, a failed link, a test that failed, a file that does not exist, `fmt --check` with files to format. |
| 2 | The command line is wrong: an unknown option, an option without its value or with a bad one (`-O9`, `--safe=nope`), no input file, a wrong argument to a command. Nothing was done. |

`eskiuc run` and `eskiuc run` inside a package exit with the program's own code instead
(128+N when signal N killed it). A usage error is one line on stderr:

```
error: unknown option '--frob' (see 'eskiuc --help')
error: fmt: unknown option '--frob' (see 'eskiuc fmt --help')
```

## Package commands

`eskiuc` also manages packages: a directory with an `eskiu.toml` manifest, its
dependencies pinned in `eskiu.lock`. Fetching git dependencies needs the `git` command on
`PATH`. See "Packages" in the [getting started guide](getting-started.md#packages) for the
manifest format.

| Command | What it does |
|---|---|
| `eskiuc new NAME` | Create `NAME/eskiu.toml`, `NAME/src/main.esk` (hello world) and `NAME/.gitignore`. |
| `eskiuc add NAME [--rev REV]` | Look `NAME` up in the [package index](https://github.com/eskiu-lang/index) and add its latest version (or `REV`). `ESKIU_INDEX` names another index repository. |
| `eskiuc add NAME --git URL [--rev REV]` | Add a git dependency to `eskiu.toml`, fetch it and update the lock. `REV` is a tag, branch or commit (default: the remote's default branch). |
| `eskiuc add NAME --path DIR` | Add a local dependency, used in place. |
| `eskiuc build [FILE.esk] [-o OUT] [FLAGS]` | Fetch what the lock names and is missing, then compile the package's main file to `build/NAME` (or `OUT`). With a `.esk` file named, compile that file instead (an example or a tool of the package, with its dependencies) to `build/FILE`. Other flags go to the compiler. |
| `eskiuc run [--dev] [--] [ARGS]` | Build, then run the program with `ARGS`. A leading `--dev` builds it with the development profile (`--safe` and `-Wall`). With a `.esk` file named, `eskiuc run file.esk` compiles that file as before. |
| `eskiuc test [FILTER...] [-j N] [--timeout S] [--json] [FLAGS]` | Compile and run the package's `tests/*.esk`, several at a time; a test passes when it exits with 0. The flags go to the compiler: `eskiuc test --dev` runs the tests with the `--safe` checks on. See [Running a package's tests](#running-a-packages-tests). |
| `eskiuc update [--check] [NAME...]` | Move the version tags in `eskiu.toml` (all, or those named) to the latest release of the same major version and rewrite the lock. `--check` only prints what would change and exits with 1 if anything would. |
| `eskiuc remove NAME` | Take a dependency out of `eskiu.toml` and the lock. |
| `eskiuc deps` | Print the tree of dependencies, the version used of each, and where a package asks for a lower one. |
| `eskiuc fetch` | Resolve every dependency again (fetching the git mirrors) and rewrite `eskiu.lock`. |

Git packages live in `~/.eskiu/pkgs/NAME/COMMIT`; set `ESKIU_HOME` to move that tree
(`$ESKIU_HOME/pkgs`). The lock is plain text, one tab-separated line per package, sorted
by name:

```
jsonx   git    https://github.com/x/jsonx   v1.2.0   <full commit hash>
myapp   root   .
util    path   /home/me/util
```

The `root` line is the package itself, so `import <myapp/helper>;` finds its own
`src/helper.esk`. Both compilers read this file to resolve package imports.

A package's prebuilt native libraries (`[native.NAME]`, see
[native libraries](#native-libraries)) are downloaded with `curl` into
`~/.eskiu/native/SHA256` by the first build that links one (or the host ones by
`eskiuc fetch`) and checked against their SHA-256; a build in the package links them
with no `-L`, with either compiler (`eskiuc` or the self-hosted `eskiuc-esk`). The lock
does not list them: the manifest's SHA-256 names each one. `ESKIU_SYSTEM_LIBS=NAME,...`
links the system's library in place of the archive, and a build whose download fails
falls back to the system's library when there is one, with a warning (see
[native libraries](#native-libraries)). A web build copies the files a
package lists in `[web] assets` next to its output ([web assets](#web-assets)).

### Native libraries

A package that binds a C library can ship it: a `[native.NAME]` table lists one prebuilt
archive per platform for the library that `#pragma link("NAME")` (or `-lNAME`) links, with
its SHA-256 and the directory inside it that holds the libraries.

```toml
[native.onnxruntime]
macos-arm64  = { url = "https://github.com/microsoft/onnxruntime/releases/download/v1.31.0/onnxruntime-osx-arm64-1.31.0.tgz",
                 sha256 = "1031b36d...", lib = "onnxruntime-osx-arm64-1.31.0/lib" }
linux-x86_64 = { url = "...", sha256 = "...", lib = "onnxruntime-linux-x64-1.31.0/lib" }
```

The platforms are `macos-arm64`, `macos-x86_64`, `linux-x86_64`, `linux-arm64`,
`windows-x86_64`, `windows-arm64`, `ios-arm64`, `ios-arm64-simulator`,
`ios-x86_64-simulator`, `android-arm64`, `android-x86_64` and `wasm32` (a static library made
with `emcc`, for `wasm32-unknown-emscripten`; from Eskiu 0.19); `lib` defaults to `lib`. The
first build for a platform that links the library, inside the package or a package that
depends on it (by `eskiuc build`, `run`, `test`, `eskiuc file.esk`, or a `--target` cross
build), downloads the archive with `curl`, refuses it when its SHA-256 differs, and unpacks
it (`tar`, or `unzip` for a `.zip` on Linux) into `~/.eskiu/native/SHA256`, once. An
archive whose `lib` directory is a symbolic link, or holds one that leads out of the
archive, is refused too;
`eskiuc fetch` downloads every host one ahead. The build then links against that directory
and records it as the program's run-time path; on Windows the DLLs are copied next to the
program. A program that does not link the library downloads nothing, and a platform the
table leaves out links it from the system as before. Both compilers read the table.

To link the system's copy of a library instead of the archive (a distribution package, a
build of your own, or a machine with no network), name it in `ESKIU_SYSTEM_LIBS`,
separated by commas (`*` names every one):

```bash
ESKIU_SYSTEM_LIBS=SDL3 eskiuc build
ESKIU_SYSTEM_LIBS=SDL3,wgpu_native eskiuc run
```

The archive is then neither downloaded nor linked, and the build looks for `libNAME` in
`LIBRARY_PATH`, the directory `pkg-config` gives for it (the C++ `eskiuc` only), and the
usual library directories (`/opt/homebrew/lib`, `/usr/local/lib`, `/usr/lib` and the
others), adding its directory as `-L` and run-time path. When the download of an archive
fails (no network) and the system has the library, the build prints a warning and links
the system's instead; without one it stops with the download error. Both apply to builds
for this machine; a `--target` build for another one skips a listed archive and takes the
library from its own `-L`. `eskiuc doctor` shows which one a build of SDL3 would use.

### Web assets

A package whose code needs files next to the page in a browser (a WebAssembly module it
loads, a worker script) lists them in a `[web]` table, as paths inside the package:

```toml
[web]
assets = ["web/gpu-naga.wasm"]
```

A build for `wasm32-unknown-emscripten` in the package, or in a package that depends on
it, copies each one (a file, or a directory with its contents) into the directory of the
output (`build/app.html` gets `build/gpu-naga.wasm`), with either compiler. An asset that
does not exist, or that has the file name of another package's, is a warning. Symbolic
links are not followed: an asset that is one, or lies under one, is skipped with a warning,
and a link inside an asset directory is not copied.

### Running a package's tests

`eskiuc test` compiles each `tests/NAME.esk` to `build/tests/NAME` and runs it with no
arguments and stdin from the null device. Its compile and run output go to
`build/tests/NAME.log`; the end of the log is shown under a test that did not pass.

| Argument | Meaning |
|---|---|
| `FILTER` | Run only the tests whose name contains `FILTER`, matches it as a glob (`*`, `?`, `[...]`, quoted for the shell), or whose file it names (`tests/NAME.esk`). Several filters select the tests any one selects. |
| `-j N`, `--jobs N` | Run `N` tests at a time (default: half the logical cores, at least 1). Each job compiles its test, then runs it. |
| `--timeout SECONDS` | Kill a test that runs longer than this (default 60, `0` for no limit). The compile has no limit. |
| `--json` | Print one JSON object per test on stdout as it finishes, then a summary object, instead of the text lines. |
| other flags | Compiler flags (`-O2`, `--safe`, `-Wall`, ...), passed to every test's compile. An unknown one is a usage error. |

Each test ends with one status: `pass` (exit code 0), `fail` (another exit code),
`build-failed` (the compiler failed), `timeout` (killed after `--timeout`) or `crashed`
(killed by a signal: a segmentation fault, an abort). The exit code is 0 when every
selected test passed, 1 when one did not or when no test matched a filter, and 2 for a
wrong command line. The text output:

```
PASS inventory
FAIL cooldowns (exit 3)
    expected 4, got 3
FAIL bad_ptr (crashed: SIGSEGV)
FAIL loop (timeout after 60.0 s)
FAIL typo (build failed)
    error: tests/typo.esk:4:9: undefined variable 'x'
1 passed, 4 failed (1 build-failed, 1 timeout, 1 crashed) in 61.3 s, 5 jobs
failed: cooldowns bad_ptr loop typo
```

With `--json`, the lines come in the order the tests finish:

```
{"type":"test","name":"cooldowns","source":"/home/me/game/tests/cooldowns.esk","status":"fail","exit_code":3,"signal":null,"build_ms":1912.4,"run_ms":8.1,"log":"/home/me/game/build/tests/cooldowns.log"}
{"type":"summary","total":5,"passed":1,"failed":4,"build_failed":1,"timeout":1,"crashed":1,"duration_ms":61302.7,"jobs":5}
```

| Field | Value |
|---|---|
| `type` | `"test"`, or `"summary"` for the last line |
| `name` | the test's name, its file name without `.esk` |
| `source` | the path of its `.esk` file |
| `status` | `"pass"`, `"fail"`, `"build-failed"`, `"timeout"` or `"crashed"` |
| `exit_code` | the test's exit code (for `build-failed`, the compiler's); `null` for `timeout` and `crashed` |
| `signal` | the number of the signal that killed a `crashed` test, else `null` |
| `build_ms` | the compile's wall time in milliseconds |
| `run_ms` | the run's wall time in milliseconds; `null` when the build failed |
| `log` | the file holding the build and run output |
| `total`, `passed`, `failed` | (summary) tests run, passed, and not passed |
| `build_failed`, `timeout`, `crashed` | (summary) how many of the failed ended so |
| `duration_ms`, `jobs` | (summary) the whole run's wall time, and the tests run at a time |

### Publishing a package

A package is any git repository with an `eskiu.toml`; `eskiuc add NAME --git URL --rev TAG`
adds it from wherever it lives, so publishing one is tagging a release (`v0.1.0`). The
[package index](https://github.com/eskiu-lang/index) lists published packages so people can
find them: a pull request there adds `packages/NAME.toml` with the package's name (as in its
`eskiu.toml`), repository, a one-line description and its license, and a check reads the
repository before it is merged. The [package catalog](https://eskiu-lang.org/packages.html)
lists every package in the index. The packages the project maintains live in
[eskiu-packages](https://github.com/eskiu-packages) and are listed the same way.

## Looking inside the compiler

These modes stop after one phase and print what it produced. None of them writes an object
file. They predefine the same macros as a real build (so `#ifdef __APPLE__` picks the same
branch), and each exits with a non-zero status when it reports an error. Start with the
earliest phase whose output is already wrong.

| Flag | Phase | Output |
|---|---|---|
| `--test-lexer` | Lexer | One token per line with its kind, text and position |
| `--test-parser` | Parser | The AST as an indented tree |
| `--test-typechecker` | Type checker | Errors, then `Type checking succeeded!` or `failed!` |
| `--test-codegen` | Code generator | The LLVM IR |

### `--test-lexer`

Tokenizes the input and prints every token with its type, value, and source location.

```bash
./build/eskiuc examples/hello.esk --test-lexer
```

Expected output (truncated):

```
Tokenizing: examples/hello.esk
========================================================
  Line   1, Col   1           IMPORT  'import'
  Line   1, Col   8               LT  '<'
  Line   1, Col   9            IDENT  'io'
  Line   1, Col  11               GT  '>'
  Line   1, Col  12        SEMICOLON  ';'
  Line   3, Col   1              INT  'int'
  Line   3, Col   5            IDENT  'add'
  ...
========================================================
Total tokens: 52
```

### `--test-parser`

Parses the token stream and prints the AST in indented form.

```bash
./build/eskiuc examples/hello.esk --test-parser
```

Expected output (truncated):

```
Parsing: examples/hello.esk
========================================================
Program
  ExternDecl: printf -> int
    Parameters:
      string fmt
      ... ...
  FunctionDecl: add -> int
    Parameters:
      int a
      int b
    Body:
      BlockStmt
        ReturnStmt
          BinaryExpr: +
            Left:
              IdentExpr: a
            Right:
              IdentExpr: b
  FunctionDecl: main -> int
    ...
```

### `--test-typechecker`

Runs semantic analysis. Prints `Type checking succeeded!` on success, or typed errors on failure.

```bash
./build/eskiuc examples/hello.esk --test-typechecker
```

Expected output on a valid file:

```
Type checking: examples/hello.esk
========================================================
========================================================
Type checking succeeded!
```

Example error output for `int f() { return 1.5; }`:

```
error: e.esk:1:11: return type mismatch: expected int, got double (cannot assign a floating-point value ('double') to integer type 'int' without an explicit cast (it drops the fraction))
========================================================
Type checking failed!
```

### `--test-codegen`

Runs the full pipeline through LLVM IR emission and prints the IR to stdout.

```bash
./build/eskiuc examples/hello.esk --test-codegen
```

A non-empty IR module with no `error:` lines on stderr indicates a passing build.

To batch-test all `.esk` files in the examples directory:

```bash
for f in examples/*.esk; do
  echo "=== $f ==="
  ./build/eskiuc "$f" --test-typechecker
done
```


## Editors

The `editor/vscode/` directory contains a VS Code extension for Eskiu.

### Install

Package the extension and install the `.vsix` (from the repository root):

```bash
cd editor/vscode
npx @vscode/vsce package --allow-missing-repository --skip-license
code --install-extension eskiu-language-*.vsix
```

For development, link the folder instead: `ln -s "$PWD/editor/vscode" ~/.vscode/extensions/eskiu-language`, then reload the window. The extension uses the `eskiuc` on your `PATH`. See `editor/vscode/README.md` for details.

### Features

Errors and warnings as you type, completion, hover with types and signatures, signature
help, go to definition, find references and rename, an outline, formatting and a Run
command. The extension gets each answer from `eskiuc` itself, on your unsaved text:

| Feature | `eskiuc` mode |
|---------|-------------|
| Errors as you type | `--test-typechecker --diagnostics=json` (with `--overlay` for unsaved files) |
| Hover, go to definition | `--hover-at LINE:COL`, `--definition-at LINE:COL` |
| Completion | `--complete-at LINE:COL` |
| References and rename | `--references-at LINE:COL` |
| Outline | `--symbols` |

`LINE:COL` is 1-based. The modes print plain text and work from a shell too:

```bash
eskiuc file.esk --hover-at 10:5
eskiuc file.esk --definition-at 10:5
```

### Other editors

`editor/vscode/server.js` is a language server with the same features, for editors that
speak LSP (Neovim, Helix, Zed); the IntelliJ plugin in `editor/intellij/` uses it too. Its
setup for each editor is in `editor/vscode/README.md`.

For tools that read compiler errors, `--diagnostics=json` prints each error and
warning on stderr as one JSON object per line, with a stable `id` per kind of
diagnostic, the position and range, and any "did you mean" hint:

```bash
eskiuc bad.esk --diagnostics=json
# {"severity":"error","id":"undefined-variable","message":"undefined variable 'cout'","file":"bad.esk","line":3,"col":12,"end_line":3,"end_col":16,"hints":["did you mean 'count'?"],"notes":[]}
```
