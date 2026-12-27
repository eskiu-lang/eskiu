# Package versions

Status: approved and implemented on 2026-12-27, for 0.19. The code is in `pkg_resolve.h` (the
resolver) and `pkg_versions.h` (`update`, `remove`, `deps`).

## The problem it solves

A dependency names a git repository and a `rev`. When two packages of one build asked for
the same dependency at different commits, the build stopped:

```
package 'gpu' is required twice with different sources: commit a1... by 'app' and commit b2... by 'scene'
```

Nothing could choose between them, so every package had to name the same tag. When `gpu`
released a fix, each package that used it needed a release of its own that only changes the
pin, in dependency order, and an application could not take the fix before all of them did. Most
of the packages in the index depend on `ui` or `gpu`.

`eskiuc add` also needed the full URL of a package the index already knows, and no command
said which dependencies had a newer release, updated one, or removed one.

## Version tags are minimums

The manifest does not change:

```toml
[deps]
gpu = { git = "https://github.com/eskiu-packages/gpu", rev = "v0.8.1" }
```

A `rev` that is a version tag (`vX.Y.Z`) means "this version or a later compatible one" when
another package of the build asks for a different version tag of the same repository. The
build uses the highest version somebody asked for, and never one that nobody asked for. This is
the minimal version selection Go uses. It gives the same answer on every machine without a
solver, and a new release changes no build until a manifest names it.

- **Compatible** means the same major version. Asking for `v1.4.0` and `v2.0.0` is an error
  that names both packages.
- **In 0.x** the highest version is used too. The [rules for official
  packages](../lang/stability.md#official-packages) keep a public name through a release that
  marks it deprecated, so a later minor usually works. The build prints which version it
  chose over a direct dependency's `rev`, so a failure to compile points at the cause.
- **Any other `rev`** (a branch, a commit, none) is exact, as today. Two different ones, or an
  exact one against a version tag of another commit, are an error.
- **A `path` dependency of the root package** replaces every request for that package. Before,
  it was a conflict, and testing a local `ui` under an app needed every package edited.
- **A pre-release tag** (`v1.2.0-rc1`) is exact.

The dependencies of a version that loses are not used. Raising one package can raise others,
so the resolver walks the tree again until each package is at the highest version asked for
in that walk. It starts from the locked versions, so an unchanged manifest settles in one
walk without running git. Packages that drop each other's requirement in a cycle would never
settle, so after eight walks versions only go up.

## The lock

`eskiu.lock` keeps its format. The `rev` column has the chosen tag, which can be higher than
the one in `eskiu.toml`. A build that finds a direct dependency at another tag
resolves again, offline, and keeps the lock when the answer is the same. Both compilers read the lock as today, and only the C++ `eskiuc` resolves.

A 0.18 compiler reads the same manifests. It still reports the conflict where 0.19 chooses.

## Commands

| Command | What it does |
|---|---|
| `eskiuc add NAME` | Look `NAME` up in the [index](https://github.com/eskiu-lang/index) and add its latest version tag. `--git` and `--path` work as now. |
| `eskiuc update [NAME...]` | Move the version tags in `eskiu.toml` to the latest compatible release, then rewrite the lock. |
| `eskiuc update --check` | Print what `update` would change and exit with 1 if there is something. |
| `eskiuc remove NAME` | Take a dependency out of `eskiu.toml` and the lock. |
| `eskiuc deps` | Print the tree: each package, its version, and who asked for which. |

`eskiuc fetch` keeps its meaning. The index is a git repository, read through the same kind of
local mirror as a package, so there is no server to run. The network is used by `add NAME`,
`update` and `fetch`, and by a build whose checkouts are missing.

## The compiler a package needs

`[package] eskiu = "0.19"` states the oldest compiler that can build it. An older one stops
with "package 'x' needs Eskiu 0.19 or later" instead of a parse error in the middle of a
dependency. Compilers up to 0.18 reject the key as unknown, so official packages add it once
they need 0.19 anyway.

## Not included

- **Ranges and upper bounds** (`>=1.2, <2`). They need a solver and fail in ways that are hard
  to explain. A package that breaks with a newer dependency gets fixed, and until then the
  application asks for an exact commit.
- **Two versions of one package in a build.** Generic instances and C symbols would clash.
- **A registry that stores code.** The tags are in each repository and the lock has the commit.

## Tests

`tests/pkg/check.sh` builds local git repositories, so nothing uses the network: a diamond
with two minors, a raise that brings another raise, a major conflict, an exact commit against a tag, a
root `path` over tags, a lock with a raised direct dependency that is reused without git, a
cycle, and each new command.
