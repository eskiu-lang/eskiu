# Exceptions across an `await` (design note, not implemented)

## The problem

```eskiu
async int late(*EventLoop lp) { await timer_after(lp, 5); throw "late"; return 1; }

try { int v = await late(lp); } catch (string s) { ... }
```

An exception thrown before the first suspension leaves through the call, so the `try`
catches it, and the frame of the called function leaks. One thrown after a suspension
leaves through the resume function into the event loop: the `try` never sees it and the
program ends with "uncaught exception". Whether a handler works depends on timing.

## Proposal

The future carries the exception, and the `await` throws it again.

- `Future<T>` and `FutureHdr` get a `*uint8 error` before `value` (which stays last), and a
  new state, `FAILED = 7`, that is terminal like `READY`.
- The lowering wraps the body of the resume function in a capturing catch-all (the one the
  awaiting `finally` uses, `CatchClause::captureAll`). It stores the copy in `error`,
  releases what the frame owns and publishes `FAILED`, waking the awaiter.
- `await` checks for `FAILED`: it takes the copy, frees the future and throws the copy inside
  the state's try regions, so the handlers and cleanups are the ones that exist today.
- An exception before the first suspension takes the same path. The call always returns a
  future, the exception appears at its `await`, and the frame no longer leaks.

## Whoever is not an `await`

| Consumer | A failed future |
|---|---|
| `spawn` | Frees the task and throws from the event loop, so the program ends as it does today. |
| `select2` | The one that failed first wins: both inputs are freed and the `await` of the select throws. |
| `join2` | The first failure drops the other input and the `await` of the join throws. |
| `Future_drop`, `Future_free` | Release the exception with the future. |
| A detached cleanup | Unchanged: it propagates to whatever resumed it. |
| Code that polls by hand | A new `Future_check(f)` throws the exception if there is one. |

## Cost

- One pointer more per future.
- The catch-all is emitted only when the program has a `throw`. No stdlib module has one, so
  a program that does not throw keeps its code, and on wasm its size.
- An exception thrown by C++ or another foreign runtime has no Eskiu header and cannot be
  copied; it keeps propagating.

## Compatibility

The layout of `Future<T>` is a documented contract. Code that uses the fields by name is not
affected; code that copies the layout is. Code that caught an exception around a call it did
not await now has to catch it at the `await`.

## Alternative

Document that an exception must not leave an `async` function after a suspension, and that a
fallible one returns `Result<T, E>`. It costs nothing, but the abort depends on timing and the
compiler does not warn.

## Tests

Both compilers, plain, `--safe` and `--asan`: a throw before and after a suspension, through
two levels of `await`, with `defer` and `finally` that await, in `spawn`, `select2` and
`join2`, and a failed future that is dropped.
