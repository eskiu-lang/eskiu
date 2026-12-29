# Self-Hosting

Eskiu has two implementations of its compiler. The released `eskiuc` is written in C++17
and links LLVM. The second, under `selfhost/`, is written in Eskiu: it covers the same
pipeline and command line, writes LLVM IR as text, and calls `clang` to assemble and link
it by default. CMake builds it as `eskiuc-esk`. The optional LLVM C API driver
emits objects in process and delegates native linking to the platform toolchain. See [`selfhost/README.md`](../../selfhost/README.md)
for its layout.

```
preprocessor → lexer → parser → sema → async lowering → codegen (LLVM IR text) → clang
```

The C++ compiler is the reference. Every change to the language lands in both compilers
in the same commit, and CI checks that they agree.

## How agreement is checked

The ground truth differs by pass, so the check does too:

| Pass | Check |
|---|---|
| Preprocessor, lexer, parser | Byte-exact comparison with `eskiuc --test-lexer` and `--test-parser` |
| Type checker | Same accept or reject verdict as `--test-typechecker`, with the same message and `line:col` |
| Code generator | Behavioral: build the program with each compiler, run both, compare exit code and output. LLVM renumbers values and folds constants, so the IR itself is not compared |
| C ABI | The C signatures each compiler lowers for `extern` structs and callbacks, per target |
| EIR builder | Byte-exact comparison with `--test-eir` over the run tests (`eir_parity.sh`; the tests that match are listed in `eir_parity_pass.txt`, and one that stops matching fails the check) |

The scripts are in `tests/selfhost/` and all run in CI. The code-generator check covers
every runnable program in `tests/`. The fuzzers in `tests/fuzz/` also run generated
programs through both compilers.

## Experimental LLVM C API driver

The `eskiuc-selfhost-llvm` target is available on Linux x86-64 and AArch64
with GCC and shared LLVM 22 built with X86, ARM, AArch64 and WebAssembly support.
The C++ seed builds this target independently of clang discovery on Linux.
The macOS candidate uses the system C driver and shared LLVM from Homebrew. The standard
`eskiuc-esk` target keeps its existing toolchain.

```sh
cmake --build build --target eskiuc-selfhost-llvm
tests/selfhost/llvm_c.sh
CC=gcc CLANG=/nonexistent build/eskiuc-esk-llvm -O2 tests/for_initializers.esk -o loop
./loop
```

The last command prints `13`. Set `ESKIUC_LLVM_C` to select a different driver.
The build tree needs the shared LLVM on the loader search path. The tests use
`llvm-config-22` and `llvm-readobj-22`, overridable via `LLVM_CONFIG` and
`LLVM_READOBJ`.

### Emission and linking

The entry point defines `ESKIU_LLVM_C` before importing the regular driver.
The Eskiu bindings parse in-memory IR, install the selected machine's data
layout, verify the module, run the matching LLVM pass pipeline at O1 through
O3 and emit an object. O0 skips the optimization pipeline. PIC and static
relocations are supported. LLVM errors terminate compilation.

| Output | Toolchain |
| --- | --- |
| Native Linux executable, `run` or `.so` | LLVM object, then `$CC` or `gcc` with CRT startup files, explicit arguments, package paths and implied libraries |
| Linux x86-64 or AArch64 cross executable | `x86_64-linux-gnu-gcc` or `aarch64-linux-gnu-gcc` with matching sysroot |
| Static archive | Object plus `$AR` or `ar` |
| i686 Linux, wasm32-wasi and wasm32-unknown-unknown | LLVM objects, explicit target driver for links |

Use `--target aarch64-linux-gnu` or `--target x86_64-linux-gnu` to select
a different Linux architecture. Set `ESKIU_TEST_AARCH64=1` on x86-64 to
exercise the ARM64 link with cross GCC and run with `qemu-aarch64`.
`QEMU_LD_PREFIX` defaults to `/usr/aarch64-linux-gnu`.

### Special modes without a Clang fallback

The LLVM candidate ignores `CLANG`. It emits objects through LLVM, including
`-c -o -` for a binary stream. The EIR backend uses a C99 compiler or, at
O0 on AArch64, an assembler and a C compiler for the runtime. Linux uses
GCC by default. The legacy `eskiuc-esk` driver keeps its original behavior.

For an explicit target, set `ESKIU_TARGET_CC` to a driver configured for
that target when the host lacks a built-in driver selection. This applies
to linking and to compiling EIR. Use a wrapper to supply the target,
sysroot and required SDK flags. For example, on Linux x86-64 with cross GCC:

```sh
ESKIU_TARGET_CC=aarch64-linux-gnu-gcc build/eskiuc-esk-llvm \
  --target aarch64-linux-gnu --backend=eir tests/for_initializers.esk -o loop-arm
qemu-aarch64 -L /usr/aarch64-linux-gnu ./loop-arm
```

A missing cross driver, unsupported triple or unrecognized tuning option
produces an error. An Apple or mobile SDK may itself use Clang. Android links
were verified with the NDK. Apple mobile targets passed SDK-free Mach-O
checks. Emscripten has object coverage only. SDK-specific exception handling
still requires validation.

| Option | Checked target or constraint |
| --- | --- |
| `--reloc static`, `--reloc pic` | LLVM static and PIC relocation models |
| `--reloc dynamic-no-pic` | x86-64 Darwin object emission |
| `--reloc ropi`, `rwpi`, `ropi-rwpi` | 32-bit ARM, checked using read-only string and writable data relocations |
| `--mcpu` | `generic`, host architecture `native`, `x86-64` and v2–v4, `haswell`, `znver3`, `cortex-a53`, `cortex-a72`, `apple-m1` and Thumb `cortex-m4` |
| `--mattr` | x86-64 `sse2`, `sse4.2`, `aes`, `bmi2`, `avx`, `avx2`, `fma`, `popcnt` and AArch64 `crc`, `crypto` |

### Address and bounds checks

The LLVM candidate runs `--ubsan` as bounds checks on objects of known
size, with a trap on failure. This matches the seed's limited scope.
For `--asan`, LLVM instruments defined functions. The target C driver
must supply a compatible runtime at link time. Tests inspect macOS objects and execute
both modes on Linux x86-64, emulated Linux ARM64 and Windows x64 under Wine
at O0 and O2. ASan probes cover stack and heap buffers. Freestanding, ARM32 and wasm ASan requests
are rejected. The tests disable leak detection under emulation and check
both successful execution and the expected failure signal or ASan report.

On Debian, `libasan8-arm64-cross` 14.2.0-19cross1 failed during startup
in QEMU 10.0.13. The runtime tried to write the `real_strcat` interceptor
slot in its read-only executable section. The same executable passed
with Bookworm's 12.2.0-14cross1 runtime. To reproduce with that Debian
package already downloaded, extract a private copy outside the sysroot:

```sh
deb=libasan8-arm64-cross_12.2.0-14cross1_all.deb
echo "bf00a5bb8de76c68bb5e710b3734808286e1e9ca86c0bd136ed3a5077c46d949  $deb" | sha256sum -c -
dpkg-deb -x "$deb" build/arm64-asan
export ESKIU_ARM64_ASAN_DIR="$PWD/build/arm64-asan/usr/aarch64-linux-gnu/lib"
ESKIU_TEST_AARCH64=1 python3 tests/selfhost/llvm_sanitizers.py
```

The optional directory changes only the ASan guest's library search path.
Without it QEMU uses the target sysroot. The runtime is a test dependency
and is excluded from the compiler package. On a native ARM64 host the system runtime works.

### Platform validation commands

Set `ESKIUC_LLVM_C` to the installed candidate. The Linux and macOS native
runner uses `python3 tests/selfhost/llvm_sanitizers.py`. For macOS without
a native host, `tests/selfhost/macos_objects.sh` uses llvm-nm, llvm-objdump
and ld64.lld to inspect both architectures. A signature load command alone
does not establish trust. On a Mac the packaging script verifies each
relocated dependency and compiler with codesign, then runs the probes.

The Windows test takes the installed Windows executable, a MinGW GCC
driver, LLD, and a CLANG64 prefix containing MSYS2 compiler-rt, libc++-runtime
and libunwind. On Linux, configure Wine before running this example.

```sh
ESKIUC_LLVM_C="/path/to/installed/bin/eskiuc.exe" \
ESKIU_WIN_RT=/path/to/clang64 MINGW_CC=x86_64-w64-mingw32-gcc \
WINE=wine64 python3 tests/selfhost/windows_sanitizers.py
```

The harness compiles COFF objects and links the runtime explicitly with
LLD and UCRT. The legacy MSVCRT missed the heap overflow in Wine 10.
On native Windows, set `ESKIU_WIN_RT` in the MINGW64 packaging environment
to enable these checks. The compiler ZIP excludes the sanitizer DLLs.

### Mobile SDK links

```sh
ANDROID_NDK_HOME=/path/to/android-ndk-r27d tests/selfhost/mobile_links.sh android
tests/selfhost/mobile_links.sh macho
tests/selfhost/mobile_links.sh apple
```

The first command uses the NDK's own link drivers and sysroot at API 24.
It links ARM64 and x86-64 libraries importing libc and rejects undefined
symbols. It inspects linked ASan and bounds-check executables without
running them. The second command uses LLD to link self-contained Mach-O
libraries and checks the deployment metadata. The last command requires
Xcode with iPhoneOS and visionOS SDKs, checks libSystem and exported
symbols, and links sanitizer executables. It passes with Xcode 27.3.

### Offline signing rehearsal

`tests/selfhost/signing.sh ARCHIVE...` makes private temporary copies,
generates disposable Ed25519 keys and verifies detached signatures over
the exact SHA-256 manifests. Include the ZIP and set
`ESKIU_TEST_AUTHENTICODE=1` with osslsigncode and unzip installed to test
a temporary self-signed code-signing certificate on a copy of eskiuc.exe.
The test uses OpenSSL 3, discards all temporary material and never updates
a trust store. It does not sign or publish the input archives.

The optional `packaging/candidate_signature.py` tool expects a canonical
UTF-8 manifest with lowercase SHA-256, two spaces, the archive basename
and one LF. It checks the payload before signing, verifies against a
separately supplied public key and refuses to replace an existing signature.
Verification uses an independently trusted public key:

```sh
python3 packaging/candidate_signature.py verify "$archive" "$trusted_public_key"
```

For a release, finish platform signing and notarization before computing
the final archive hash. Review the trust anchor and key handling separately.
No release key is configured by these tests.

### Candidate capability matrix

The evidence below covers the experimental driver. Object format checks do
not exercise a target's C ABI or certify native execution.

| Platform | Object generation | Link and execution | Package evidence |
| --- | --- | --- | --- |
| Linux x86-64 | LLVM 22, O0–O3, PIC and static | GCC, both [ABI profiles](abi.md#unnamed-bitfields-on-linux-x86-64) | Relocation, corpus and deterministic rebuilds verified locally |
| Linux AArch64 | Cross object and CPU selection verified | GCC, QEMU, ASan and bounds traps | Relocation, install, sanitizers and corpus verified on Ubuntu 26.04 |
| Linux i686 | ELF32 verified | External toolchain | No native candidate |
| wasm32, wasm32-wasi | Wasm object headers verified separately | External toolchain | No runtime certification |
| macOS arm64, x86-64 | Mach-O compiler objects verified | System cc requires Apple developer tools | arm64: relocation, install, upgrades and sanitizers verified. x86-64: not run |
| Windows x86-64 | MinGW COFF and self-rebuild verified under Wine | GCC from MSYS2 | Relocated ZIP tested under Wine, native run pending |

### Offline installation and upgrades

Set `ESKIU_ARCHIVE` to a trusted local package with its adjacent
`.sha256` file. The manifest must identify that exact basename. The
compiler-only mode skips downloads and rejects UI or toolchain requests.
The Windows offline path leaves the persistent PATH unchanged. A matching
checksum alone does not authenticate a package. Verify a trusted signature
before installing when one is available.

```sh
ESKIU_PREFIX="$HOME/Eskiu SDK" ESKIU_ARCHIVE="$archive" sh site/install.sh
"$HOME/Eskiu SDK/bin/eskiuc" --version
```

```powershell
$env:ESKIU_PREFIX = Join-Path $env:USERPROFILE 'Eskiu SDK'
$env:ESKIU_ARCHIVE = (Resolve-Path $archive).Path
& ./site/install.ps1
```

#### Recovering an interrupted compiler upgrade

Keep the same `ESKIU_PREFIX` and use the same account for every operation.
The archive installers check the staged compiler and standard library,
then save a file manifest and the original contents of changed files
under `.eskiu-installer` in the prefix. Reserve this directory for the
installer and allow enough space for backups. Keep the prefix on one
filesystem. Stop compiler processes before updating. Readers can see
a mix of versions until the last rename commits the transaction.

On a write or compiler check failure the installer attempts to restore
the previous files immediately. After a process is killed, the next run
finishes recovery before fetching or checking a package. A normal run
then continues the requested installation. To **only recover**, run
one of the following from the checkout.

```sh
sh site/install.sh --recover
```

```powershell
$env:ESKIU_RECOVER = '1'
try { & ./site/install.ps1 } finally { Remove-Item Env:ESKIU_RECOVER }
```

To **undo the last successful update**, use the following commands.
Recovery and rollback both work offline without the archive.

```sh
sh site/install.sh --rollback
```

```powershell
$env:ESKIU_ROLLBACK = '1'
try { & ./site/install.ps1 } finally { Remove-Item Env:ESKIU_ROLLBACK }
```

An identical reinstall keeps the previous backup. Rollback consumes it
and cannot uninstall a first installation. An interrupted rollback can
be completed with the recovery command. If a file conflicts with the
journal, save local changes elsewhere and restore the expected contents
before retrying. Keep independent backups for disk failures and power loss.

The installer deletes an obsolete file only if its path appeared in the
previous manifest and its SHA-256 still matches. It leaves modified obsolete
files, empty directories and untracked legacy files in place. A new package
can replace files at paths it ships. Avoid editing those files directly.
The journal covers compiler archive files only. UI, toolchains, PATH and
macOS installer packages have separate lifecycles.

#### Testing offline upgrades

On Debian-based Linux with Bubblewrap and GCC, use the following local
test with the two pinned x86-64 release archives from 0.17.1 and 0.18.0.
The script uses a private temporary filesystem, host runtime libraries and
a separate network namespace. No downloads are performed.

```sh
tests/selfhost/clean_linux.sh "$archive" "$release017" "$release018"
python3 tests/selfhost/native_candidate.py linux-x86_64 "$archive" \
  --previous "$release017" --previous "$release018" --report native.json
```

On Windows use `pwsh -NoProfile -File tests/selfhost/windows_upgrade.ps1 -Archive current.zip -Previous prior.zip`.
Omit the previous ZIP to test reinstall only. On Linux the PowerShell
harness can run the PE compiler with wine64. This is separate from native
acceptance. The native checker compares the requested platform to the host
and executable header and rejects Rosetta or Windows translation. Reports
record the archive digest, target, system version and tested baselines.

### macOS notarization preparation

The offline preparation tool accepts an extracted, trusted candidate tree.
It checks each binary's architecture, code signature and library paths.
It then builds an **unsigned installer** and checks the payload. Rehearsal
uses ad hoc signatures, a separate package identifier and `/opt/eskiu-rehearsal`.
No signing service, Apple account or network submission is involved.

```sh
python3 packaging/macos_notary.py build/notary-stage --rehearsal \
  --arch "$(uname -m)" --version 0.19.0 --output build/rehearsal.pkg
```

For a release, review the proposed installation path `/opt/eskiu` and
identifier `org.eskiu-lang.eskiuc` before adoption. Complete all relocation
edits, then sign the libraries and compiler with a Developer ID Application
identity, hardened runtime and secure timestamps. Replace `--rehearsal`
with `--team "$APPLE_TEAM_ID"` and choose a new output filename. The tool
rejects ad hoc signatures in that mode. It does not sign the resulting PKG.

Release operations remain separate. Sign the PKG with Developer ID Installer
and verify it with `pkgutil --check-signature`. After explicit release approval,
submit the signed PKG with notarytool using a keychain profile. Require
an Accepted result and retain the submission ID and log. Staple and validate
the ticket, run Gatekeeper's install assessment, then verify installation
and upgrade on a clean Mac. Generate final hashes only after stapling.
The portable unit tests use fixture metadata and cannot certify Apple trust.

### Candidate acceptance

The [candidate workflow](https://github.com/eskiu-lang/eskiu/blob/main/.github/workflows/selfhost-candidate.yml)
runs manually or as a reusable workflow.
The `candidate-ready` job requires the Windows job and every Linux and macOS matrix job to
succeed. Cancellation, failure or a skipped dependency blocks approval.
The clean-install matrix downloads each artifact on a separate matching
runner and records the install and reinstall outcome in a JSON report.
Linux x86-64 also exercises historical upgrades on its build runner. The
macOS rehearsal package is temporary and excluded from published artifacts.
The workflow stages unsigned artifacts. It has read-only repository access
and cannot promote a release.

Linux requires two independent builds with a byte-identical fixed point,
matching IR, objects, compiler binaries and normalized archives. The
comparison assumes the same toolchain, LLVM, standard library, license
files and `SOURCE_DATE_EPOCH` (default zero). Linux jobs run the installed
corpus and compare grammar and JSON diagnostics against the seed. The x86-64 job additionally checks both C ABI profiles, QEMU execution
and mixed-version objects against pinned 0.17.1 and 0.18.0 releases.
macOS jobs rebuild the driver, bundle dynamic dependencies and execute
programs after extraction. Their ad hoc code signatures are for local
execution only. Native Windows, clean-image testing, signing, notarization
and release authorization remain separate promotion requirements.

```sh
tests/selfhost/candidate_bootstrap.sh build/candidate.tar.gz
tests/selfhost/llvm_distribution.sh build/candidate.tar.gz
ESKIU_TEST_INSTALLED_CORPUS=1 ESKIU_C_COMPILER=gcc ESKIU_C_ABI=gcc \
  tests/selfhost/llvm_distribution.sh build/candidate.tar.gz
```

### Windows x86-64 candidate

Use the MINGW64 shell with the packages listed in the candidate workflow.
Build the C++ seed as in the Windows workflow and run
`tests/selfhost/windows_candidate.sh`. It links the host adapter and shared
LLVM with MinGW, compares successive compiler objects and tests the extracted
ZIP outside the checkout. The adapter uses CRT process creation without a
shell and redirects compiler diagnostics through temporary files.

Extract the ZIP with its directory structure intact. Run
`bin/eskiuc.exe --version` or compile an object with `bin/eskiuc.exe -c file.esk`.
For executables, put MSYS2 MINGW64 GCC and its runtime on PATH and set
`CC=gcc`. The ZIP bundles the driver's DLLs and standard library. The
linker, SDK and runtime dependencies of user programs are separate.

### Relocatable Linux candidate

On Debian or Ubuntu, build the archive and validate the extracted installation.

```sh
packaging/selfhost-linux.sh
tests/selfhost/llvm_distribution.sh
ESKIU_TEST_INSTALLED_CORPUS=1 tests/selfhost/llvm_distribution.sh
```

The archive contains `bin/eskiuc`, `lib/eskiu/stdlib`, the exact shared LLVM
SONAME required by the executable and license notices. Set `LLVM_COPYRIGHT`
if the distribution's LLVM notices are outside `/usr/share/doc/libllvm22`.
The compiler resolves LLVM relative to its executable through
`$ORIGIN/../lib/eskiu`. The system still supplies glibc, LLVM's transitive
dependencies, GCC, binutils and the libraries used by the program.
Verify the adjacent SHA-256 file with `sha256sum -c` before extraction.
The checksum checks integrity only. These experimental packages are unsigned.

The standalone test relocates the archive outside the source tree.
A restricted PATH containing gcc, as, ld and ar exercises EIR, stdout
objects, Thumb relocation, executable links and library consumption.
The sanitizer checks run separately with the build-tree loader path unset. The optional full corpus also needs local
sockets and uses `ESKIU_C_COMPILER` (default `clang-22`) for the companion
C sources to match the [documented ABI](abi.md). GCC links the executables.
The official release still uses the C++ compiler.

## The bootstrap fixpoint

The self-hosted compiler is also checked against itself. `cg_bootstrap.sh` builds it in
three stages: the C++ `eskiuc` builds `cc0`, `cc0` builds `cc1`, and `cc1` builds `cc2`.
The check passes when `cc1` and `cc2` produce identical IR for the compiler's own source.
The binaries themselves are not compared, since a Mach-O file embeds a UUID and signature
that change between identical builds.

A fixpoint only exercises the parts of the language the compiler's own source uses. It
does not show that the rest works, which is why the behavioral check runs over the whole
test corpus as well.

## Running the checks

```bash
tests/selfhost/lex_parity.sh   --full   # lexer
tests/selfhost/pp_parity.sh    --full   # preprocessor
tests/selfhost/parse_parity.sh --full   # parser
tests/selfhost/tc_parity.sh             # type checker, valid and invalid programs
tests/selfhost/diag_parity.sh           # --diagnostics=json, byte for byte
tests/selfhost/cg_parity.sh             # code generator
tests/selfhost/corpus_parity.sh         # every runnable test through eskiuc-esk
tests/selfhost/driver_parity.sh         # building with -o
tests/selfhost/run_parity.sh            # eskiuc-esk run
tests/selfhost/fmt_parity.sh            # eskiuc-esk fmt
tests/selfhost/cabi_parity.sh           # C ABI lowering per target
tests/selfhost/safe_parity.sh           # --safe run-time checks
tests/selfhost/nullable_parity.sh       # ?*T checks
tests/selfhost/debug_parity.py          # -g: functions, lines, variables and types
tests/selfhost/lsp_parity.sh            # editor modes (definition, hover, completion)
tests/selfhost/eir_parity.sh            # --test-eir, byte for byte
tests/selfhost/eir_c_parity.sh          # --emit-c, byte for byte
tests/selfhost/eir_asm_parity.sh        # --emit-asm, byte for byte
tests/selfhost/cg_selfhost.sh           # the self-host compiles its own modules
tests/selfhost/cg_bootstrap.sh          # three-stage fixpoint
tests/selfhost/eir_bootstrap.sh         # the self-host built through its EIR back end
tests/selfhost/asan_selfhost.sh         # the self-host under AddressSanitizer over the corpus
```

They take the C++ compiler from `ESKIUC` (default `build/eskiuc`) and clang from `CLANG`.

## Back ends and distribution

`eskiuc-esk` serves as a full self-hosting validation engine and bootstrap compiler:

- **Backend mechanism:** It emits structured textual LLVM IR (`.ll`) directly from Eskiu and invokes an external C toolchain (`clang` via `$CLANG`) to assemble machine code and link system libraries. With `--backend=eir` it builds through EIR instead: its C99 emitter (`selfhost/eir_c.esk`, a port of `eir/eir_c.cpp` whose `--emit-c` output is byte-identical over every run test, `tests/selfhost/eir_c_parity.sh`) writes C that any C compiler builds (`$CC`, then `$CLANG`, then `cc`), on every target; `tests/eir/check.sh driver` runs the run tests that way.
- **Default driver prerequisites:** `clang` is required on `$PATH` to produce executable binaries through LLVM IR; `--backend=eir` needs only a C99 compiler. CMake automatically detects `clang` and gracefully skips the self-hosted build target when clang is unavailable (such as under MSVC).
- **Distribution:** the released binary is the C++ `eskiuc`. The plan for shipping `eskiuc-esk` instead (driving LLVM through its C API) is in [`roadmap.md`](roadmap.md#next-10).
