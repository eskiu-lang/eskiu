# Exceptions across an `await`

## The problem

```eskiu
async int late(*EventLoop lp) { await timer_after(lp, 5); throw "late"; return 1; }

try { int v = await late(lp); } catch (string s) { ... }
```

An exception thrown before the first suspension leaves through the call, so the `try`
catches it, and the frame of the called function leaks. One thrown after a suspension
leaves through the resume function into the event loop: the `try` never sees it and the
program ends with "uncaught exception". Whether a handler works depends on timing. That was
the behavior before this design.

## Design

The future carries the exception, and the `await` throws it again.

- `Future<T>` and `FutureHdr` get a `*uint8 error` before `value` (which stays last), and a
  new state, `FAILED = 7`, that is terminal like `READY`.
- In a program that has a `throw` (`Program::throws`, self-host `g_throws`) the states go in a
  `__f_step` function that returns 1 when it finished and 0 when it parked. The resume function
  calls it inside a capturing catch-all (`CatchClause::captureAll`), stores the copy in `error`
  and publishes `FAILED`. A completion is published there too, outside that `try`: the
  awaiter's code runs inside the publication and must not be caught by the function it awaited.
- The function's own pending `defer`s run when an exception leaves it: its states form a region
  (async-design.md section 4.6) when it has one.
- `await` checks for `FAILED`: `_future_raise` takes the copy, frees the future and throws the
  copy inside the state's try regions, so the handlers and cleanups are the usual ones.
- An exception before the first suspension takes the same path. The call always returns a
  future, the exception appears at its `await`, and the frame no longer leaks.

## Whoever is not an `await`

| Consumer | A failed future |
|---|---|
| `spawn` | Frees the task and throws from the event loop, so the program ends as it does today. |
| `select2` | The one that failed first wins: both inputs are freed and the `await` of the select throws. |
| `join2` | The first failure drops the other input and the `await` of the join throws. |
| `Future_drop` | Releases the exception with the future. |
| `Future_free` | Throws an exception nobody took, so an error is not lost. |
| A detached cleanup | Unchanged: it propagates to whatever resumed it. |
| Code that polls by hand | `Future_check(f)` frees a failed future and throws its exception. |

## Cost

- One pointer more per future.
- The step function and its `try` exist only when the program has a `throw`. No stdlib module
  has one, so a program that does not throw keeps its code and needs no exception runtime.
- A foreign (C++) exception has no Eskiu header, so it is not supported here, as in any `try`.
- A spawned task that throws leaves the event loop's callback early, so the closure of that
  timer or descriptor is not freed.

## Compatibility

The layout of `Future<T>` is a documented contract. Code that uses the fields by name is not
affected; code that copies the layout is. Code that caught an exception around a call it did
not await now has to catch it at the `await`.

## Alternative not taken

Document that an exception must not leave an `async` function after a suspension, and that a
fallible one returns `Result<T, E>`. It costs nothing, but the abort depends on timing and the
compiler does not warn.

## Tests

`tests/async_throw.esk`: a throw before and after a suspension, through two levels of `await`,
with `defer` and `finally` that await, in a generic function, in `spawn`, `select2`, `join2` and
their value forms, a failed future that is dropped, and one driven by hand.
