# Stability

The current rules apply to 0.x. The [1.x contract](#the-1x-contract) is approved and
takes effect with 1.0.0.

Eskiu is stable since 0.13: code that compiles with a 0.N.0 release keeps compiling in every
0.N.x release. Before 1.0 a minor release (0.18 to 0.19) can still change the language or the
standard library, but every change that can break a program follows the rules below, so code
moves forward with warnings instead of failing to compile.

## Standard library names

- A public name (one without a leading `_`) is not renamed or removed in a patch release
  (0.18.0 to 0.18.1).
- A rename in a minor release keeps the old name for that release as a wrapper marked
  `deprecated("use NEW")`. Each use prints a warning that names the replacement; the next
  minor release removes it. `-Wno-deprecated` silences the warnings.
- The CHANGELOG lists every renamed or removed name with its replacement.
- Names that start with `_` are internal. They can change in any release.

## The language

- A change that makes a valid program invalid (a new error, a new keyword, a different
  meaning) lands in a minor release and is listed in the CHANGELOG under "Changed", with
  what to edit. When the old form can be detected, the release before warns about it first.
- New syntax uses contextual words where it can (`deprecated` is not a keyword), so existing
  names keep working.
- Patch releases break nothing: they fix bugs and can add functions, modules and platform
  support, but no change in them makes a valid program invalid. A fix can still reject a
  program the compiler accepted by mistake (for example code that miscompiled); the CHANGELOG
  says so.

## `deprecated`

A function marked deprecated still works:

```eskiu
struct Rect { int w; int h; }

int Rect_area(const *Rect self) { return self.w * self.h; }
deprecated("use Rect_area") int rect_area(const *Rect r) { return Rect_area(r); }
```

A call to `rect_area` prints `warning: 'rect_area' is deprecated: use Rect_area`, at the
call. Uses inside an imported module are not reported, so a library can keep a wrapper that
calls another deprecated name without warning its users.

## What is stable

The C ABI of `extern` functions, the object files and the command-line flags of `eskiuc`
documented in `eskiuc --help` follow the same rules as the standard library.

## What is not covered

These can change in any release, without a deprecation period:

- The experimental EIR back end and its flags (`--backend=eir`, `--emit-asm`, `--emit-c`,
  `--emit-obj`, `--run-eir`, `--test-eir`).
- The self-hosted compiler `eskiuc-esk`, which is built for testing and is not released.
- The output of the phase dump modes (`--test-lexer`, `--test-parser`,
  `--test-typechecker`, `--test-codegen`) and of the editor modes (`--hover-at`,
  `--complete-at`, `--symbols` and the others), which serve tools that ship with the
  compiler. In the JSON diagnostics (`--diagnostics=json`) an id changes only when the
  fixed words of its message do ([diagnostics.md](../dev/diagnostics.md)).
- The LLVM IR the compiler generates, and the names of compiler-generated symbols.
- Names that start with `_`, in the standard library and in packages.

## Official packages

The packages of [eskiu-packages](https://github.com/eskiu-packages) have versions of their
own, and each follows these rules for its public names:

- A name to be renamed or removed is first marked `deprecated("use NEW")` in a release, and
  the changelog names its replacement.
- Before the package's 1.0, the name stays for at least that minor release and its patches.
  A later minor release may remove it.
- From the package's 1.0 on, only a major release removes it.
- Every release compares its public API with the previous one
  ([`packaging/package_api.py`](https://github.com/eskiu-lang/eskiu/blob/main/packaging/package_api.py))
  and stops when a name is gone against these rules.

## The 1.x contract

**Approved on 2026-12-27, in force from 1.0.0.** It does not change the 0.x promises
above. The implementation distributed as `eskiuc` carries the contract regardless of
the language used to build it.

### Source and behavior

A valid program using stable features of 1.m.p must compile without edits on
every later 1.x release for the same supported target, language mode, dependency
versions and documented flags. Its defined observable behavior must be preserved.
This includes overload selection, inferred types, error propagation and cleanup
order where the [language specification](spec.md) defines them. For example, an
added overload that changes the result of a previously unambiguous call is a
breaking change even if the program still compiles.

| Release | Permitted changes | Release check |
| --- | --- | --- |
| Patch | Correct compiler defects, regressions and security issues. Preserve stable signatures, defaults and formats. | Run the previous patch's fixtures and regression tests for each fix. |
| Minor | Add compatible syntax, APIs, diagnostics and targets. Introduce deprecations with replacements. | Run fixtures from 1.0 and every supported 1.x minor, including the last patch of the preceding minor. |
| Major | Change or remove stable behavior after review. | Publish the breaking changes, replacements and migration examples before release. |

Stable surfaces include documented language rules, public documented standard
library names, documented command options, their defaults and exit status meanings.
An implementation change must not require users to switch drivers. Additions must
avoid new name conflicts in existing valid programs. A renamed function keeps
its old signature and behavior through the rest of 1.x. Announce the replacement
in a minor release, warn at direct use sites and allow at least one complete minor
release for migration before removal in a later major. Apply the same notice to
flags and syntax, with a diagnostic when the old form is detectable.

Warnings may be added. Builds that promote warnings to errors may need flag
changes. Exact diagnostic text, diagnostic IDs, editor protocols and phase dumps
remain outside this contract unless a separate versioned schema is published.
Internal names starting with `_`, explicitly experimental features such as EIR,
preview targets and separately versioned packages have no implicit 1.x guarantee.

A program that relies on undefined behavior, an invalid construct accepted in
error or an unspecified choice cannot rely on that outcome. Document corrections
with a specification reference, a reduced example, a regression test and migration
instructions. A construct the compiler accepted by mistake starts to be rejected only
in a minor release, never in a patch. A security fix that must break a stable guarantee requires an explicit
maintainer decision recording affected versions, why a compatible fix is infeasible,
the smallest necessary change and a migration path. Disclose the exception with
the coordinated advisory. Ordinary behavior changes cannot use this exception.

### Binary compatibility

Within a supported target configuration, a 1.x object exposing a documented C ABI
through `extern` or `export` must remain linkable and callable from later 1.x
clients using the same contract. Older clients must keep working with a newer
library for symbols they already use. A client using a new symbol requires a
library that provides it. Preserve symbol names, calling conventions, struct
size and alignment, field offsets, argument and return classification, and
documented allocation and ownership conventions. Adding a field to a public
by-value struct breaks this contract. Introduce a new type or versioned entry point.

A configuration fixes the target triple, data model, ABI and calling convention,
packing, object format, compatible linker and runtime family, minimum OS or SDK
and required CPU features. The guarantee is for the platforms with a released
compiler, each from the release in which it passes the mixed-version checks:

| Platform | Mixed-version checks |
| --- | --- |
| Linux x86-64 | in CI |
| Linux ARM64, macOS arm64, macOS x86-64, Windows x86-64 | passed by hand on 2026-12-27; in CI before their guarantee |
| iOS, visionOS, Android, WebAssembly | no binary guarantee: an app is rebuilt whole |

The release manifest must name supported combinations
and runtime dependencies. See the [ABI reference](../dev/abi.md) for layouts.

| Boundary | Required action |
| --- | --- |
| Same configuration and unchanged C ABI | Link old library with new client and new library with old client. Execute both and check return values, layout and callbacks. |
| Internal Eskiu calls, generics, closures, async frames or compiler-generated symbols | Rebuild producers and consumers together when changing compiler or runtime. Use a C wrapper for a durable boundary. |
| Changed target, packing, runtime ABI or undocumented layout | Rebuild all affected objects and verify the new configuration. |
| LLVM IR, LTO bitcode, cache entries and debug data | Regenerate with the selected toolchain. No portable format or byte identity is promised. |

### Adoption criteria

Before declaring a configuration stable, publish the manifest, retain its baseline
sources, diagnostics and objects, and require passing source and bidirectional link
tests. The current Linux x86-64 sample uses LLVM 22 and C linkage. It cannot certify
other targets. Keep the 0.x tests as migration evidence and add an immutable 1.0.0
baseline when that release exists. Release maintainers must record accepted
exceptions and the approved scope in the release notes.
