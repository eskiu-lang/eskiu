# Contributing to Eskiu

Read [architecture.md](architecture.md) first. It walks through the pipeline (lexer,
parser, type checker, async lowering and a second type-checker pass when the program has `async`, codegen), which every
change touches in some way.

## Build and check

```bash
git clone https://github.com/eskiu-lang/eskiu && cd eskiu
cmake -S . -B build -DCMAKE_BUILD_TYPE=Debug
cmake --build build -j"$(getconf _NPROCESSORS_ONLN)"
./build/eskiuc --version
tests/run.sh
```

On macOS, pass `-DLLVM_DIR=$(brew --prefix llvm)/lib/cmake/llvm` if CMake cannot find LLVM.
The build also produces `build/eskiuc-esk`, the compiler written in Eskiu, when `clang`
is available.

The `--test-lexer`, `--test-parser`, `--test-typechecker` and `--test-codegen` modes print
the output of each stage and are the quickest way to see what a change does.

Worth reading before a larger change: [architecture.md](architecture.md),
[design.md](design.md), `ast/ast.h`, `sema/type.{h,cpp}` (the `ty::Type` representation
shared by sema and codegen) and [self-hosting.md](self-hosting.md).

The site's docs pages (`site/docs/`) and package catalog are generated from the Markdown
in `docs/` by `site/build-docs.py`, which needs Python's `markdown` module. Install it in a
virtual environment and run the script with that environment's Python:

```bash
python3 -m venv ~/.venvs/eskiu-site
~/.venvs/eskiu-site/bin/pip install markdown
~/.venvs/eskiu-site/bin/python site/build-docs.py
```

Run it again after changing a page in `docs/`, and commit `site/` with the change.

## Two compilers

Eskiu has a C++ compiler (the released `eskiuc`) and a second one written in Eskiu under
`selfhost/`. A change to the language, its semantics or its diagnostics has to land in
both, in the same commit, and the parity checks in `tests/selfhost/` have to stay green.
Changes to the stdlib, the docs or the C++ driver alone usually do not touch `selfhost/`.

## Adding a language feature

1. Lexer and parser (`lexer/`, `parser/parse_{decl,stmt,expr}.cpp`). New type spellings go
   through `ty::Type::parse` in `sema/type.cpp`; do not add a second type-string parser.
2. A new AST node goes in `ast/ast_expr.h`, `ast_stmt.h` or `ast_decl.h` with a `visit` method on `ASTVisitor`; the build then
   fails until `ASTPrinter`, `TypeChecker` and `CodeGen` handle it.
3. Type checking in `sema/typecheck_*.cpp`, code generation in `codegen/codegen_*.cpp`.
4. The same steps in `selfhost/` (`parser.esk`, `sema.esk`, `codegen.esk`).
5. Tests in `tests/` (see below) and the docs that describe the behavior
   (`docs/lang/spec.md`, the book on the site, the VS Code grammar if the syntax changed).

Generic function bodies are not checked where they are declared. Each instance is checked
with its concrete type arguments after the main pass.

## Tests

`tests/run.sh` runs the whole regression suite. Each `.esk` file is classified
automatically: a file with a `NAME.expected` must print exactly that, one without it must
compile and exit 0, a file in `tests/errors/` must be rejected with the message on its
`EXPECT-ERROR:` line, and a file in `tests/warnings/` must produce the `-Wall` warnings
listed in it. Details are in [`tests/README.md`](../../tests/README.md).

Every fix comes with a regression test. CI also runs:

- the parity checks between the two compilers (`tests/selfhost/*.sh`) and the three-stage
  bootstrap;
- an `-O0` against `-O2` differential over the corpus (`tests/opt_differential.sh`);
- the fuzzers in `tests/fuzz/`: a generator whose programs are also emitted as C and
  compared with clang, a negative corpus with one injected error per program, and the
  stdlib parsers under AddressSanitizer;
- AddressSanitizer and UBSan builds, and a Windows job.

## Code style

- C++17, no dependencies beyond LLVM and the standard library.
- `camelCase` methods and members, `snake_case` locals.
- Comments only where the reason is not obvious from the code.
- AST nodes are `shared_ptr` (`ExprPtr`, `StmtPtr`, `DeclPtr`): struct-method bodies and template bodies
  are shared by several declarations, so do not convert them to `unique_ptr`.
- Commit subjects are short and imperative, with no trailing period.
- A source file stays under about 600 lines: a longer one is split by topic, moving code unchanged.
  An Eskiu module imports its parts in order; the parts of an importable module (the stdlib, a
  package's `src/`) live in its private directory (`stdlib/_regex/vm.esk`, imported as
  `import "_regex/vm.esk";`), so they are not modules of their own.

## Proposals

Use a [language proposal](https://github.com/eskiu-lang/eskiu/issues/new?template=language_proposal.md)
before changing syntax, typing, execution semantics, the memory model or a compatibility
guarantee. The issue number is the proposal identifier. Search the
[proposal history](https://github.com/eskiu-lang/eskiu/issues?q=is%3Aissue+in%3Atitle+%22Language+proposal%22)
first. Keep the title prefix so closed decisions remain discoverable.

A correction that restores an existing documented rule can go straight to a pull
request with a specification reference and regression test. For example, rejecting
postfix `?` on `Option<T>` restores §10.5. Giving it a new meaning requires a
proposal. If an apparent fix requires choosing between incompatible interpretations,
start a proposal before committing to either. Follow [SECURITY.md](../../SECURITY.md)
for sensitive reports and publish any design discussion after coordinated disclosure.

### Review and decision

1. **Draft.** The author fills out the [template](../../.github/ISSUE_TEMPLATE/language_proposal.md)
   and links prior discussions. A maintainer checks scope, identifies an owner for
   the decision and requests missing examples. Record the owner and status in the issue.
2. **In review.** The author posts a dated revision and calls out changes since the
   previous revision. A compiler reviewer checks both implementations, diagnostics,
   runtime effects and testability. A maintainer checks the [stability rules](../lang/stability.md),
   existing programs, target support and migration costs. Ask affected library and
   platform maintainers to review their surfaces. Record objections and responses.
3. **Decision.** A project maintainer other than the author owns the final decision.
   The owner summarizes the alternatives, resolves or records objections and posts
   a decision comment using the record below. If review is incomplete or the design
   is still changing, defer the decision. Silence does not imply acceptance.
4. **Implementation.** Link the accepted revision in the implementation pull request.
   Prototypes may inform review. Merge a language change only after acceptance.
   A material change to the accepted rule returns to review with a new revision.
   Follow [the implementation steps](#adding-a-language-feature) and attach evidence.
5. **Shipped.** The decision owner links the merged changes, tests, specification,
   changelog and first release tag. Close the issue when shipped. Acceptance alone
   assigns neither a release date nor a stability guarantee.

### Decision record

Post this as a new issue comment and link it from the issue body. Preserve previous
decisions when revising a proposal.

```text
Proposal number and revision link
Decision date and responsible maintainer
Outcome (Accepted, Deferred, Rejected or Withdrawn)
Approved rule and scope, or reason for declining
Alternatives, objections and rationale
Compatibility classification and earliest eligible release
Required tests, migration and documentation
Conditions for reopening or links to superseded decisions
```

For a deferral, identify the missing evidence and who will revisit it. Close rejected
or withdrawn proposals with the rationale. New evidence may reopen a deferred issue.
A replacement for an accepted rule needs its own proposal linking the original in
both directions. Mark the earlier decision superseded only after acceptance.

### Implementation checks

- Add accepted and rejected examples to the test corpus. Compare both compilers'
  behavior and diagnostic locations. Run the bootstrap checks for compiler changes.
- Run affected ABI, ownership, sanitizer and cross-release checks. Explain any
  inapplicable check and record target-specific results in the pull request.
- Update grammar, specification, examples, tooling and changelog together where
  affected. Provide a migration path for breaking changes. Approval of a proposal
  cannot waive the stability policy.
