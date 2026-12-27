---
name: Language proposal
about: Propose a change to syntax, semantics or a language guarantee
title: "[Language proposal] "
labels: enhancement
assignees: ''
---

<!-- Read docs/dev/contributing.md#proposals. Keep sensitive reports out of public issues. -->

## Problem and motivation

What real program is difficult to write today? Who is affected?
Link related proposals, including any earlier decision this would supersede.

## Proposed rule

Give the affected specification sections, grammar changes and exact behavior.
Describe inference, evaluation order, ownership, cleanup and diagnostics where relevant.

## Examples and tests

Show a program that should work and its expected result, a program that should
be rejected and its expected diagnostic, and an existing program that must keep working.

## Compatibility and migration

List source, behavior, C ABI, runtime, standard library and tooling effects.
Which release can ship this under the stability policy? Describe migration and
deprecations. Explain any surface that does not apply.

## Alternatives and costs

Include keeping the current behavior. Compare implementation complexity, performance,
portability and effects on learning or maintaining existing code.

## Implementation and verification

Identify the C++ and self-hosted changes, parity and bootstrap checks, affected
targets, documentation and rollback plan. List unresolved questions.

## Review record

- Author and current revision
- Decision owner and reviewers (maintainer to assign)
- Status (initially Draft)
- Links to the decision, implementation and release when available
