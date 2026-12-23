# Glossary

The terms the Eskiu documentation uses. Terms for the compiler's own internals (the AST, passes, LLVM details) are in the [compiler glossary](../dev/glossary.md).

## A

**algebraic data type (ADT)**
A type formed as a tagged choice between several variants, some of which may carry payload data, also called a sum type or tagged union. In Eskiu an `enum` with one or more payload-bearing variants is an ADT, laid out as `{ tag, payload }` and destructured with an exhaustive `match`. See also: enum, tagged union, match.

**ALPN (Application-Layer Protocol Negotiation)**
A TLS handshake extension by which the client offers a list of protocols and the server selects one. The `<tls>` module installs an ALPN callback that selects `"h2"`, the way browsers negotiate HTTP/2 over TLS. See also: HTTP/2, TLS.

**async**
A function modifier (`async int f(...)`) marking a function that may suspend at `await` points. A call to an async function does not run it to completion; it yields a `*Future<T>` handle to the eventual result. The compiler lowers each async function into a resumable state-machine coroutine. See also: await, Future, coroutine.

**atomic**
An operation on a shared memory cell that completes indivisibly with respect to other threads. `<atomic>` has `atomic_load`, `atomic_store`, `atomic_swap`, `atomic_cas` and `atomic_fetch_add` (and the other `fetch_*` operations) on `int`, `int64` (`..._64`) and pointer (`..._ptr`) cells, with acquire/release ordering, plus `_relaxed` forms with no ordering and `atomic_fence()`. They are declared `intrinsic` and lowered to LLVM atomics. See also: intrinsic, executor.

**await**
An expression (`await E`) that suspends the enclosing `async` function until the future `E` completes, then evaluates to its result. `E` must have type `*Future<T>` and `await E` has type `T`. It is legal only inside an `async` function. See also: async, Future, coroutine.

## B

**binary operator**
An operator that takes exactly two operands. Eskiu supports arithmetic (`+`, `-`, `*`, `/`, `%`), bitwise and shift (`&`, `|`, `^`, `<<`, `>>`), comparison (`==`, `!=`, `<`, `<=`, `>`, `>=`), and logical (`&&`, `||`) binary operators. Precedence rules determine evaluation order when operators appear without parentheses. See also: unary operator, precedence.

**bitfield**
A struct integer field declared with a bit width (`uint32 mode : 3;`), occupying only that many bits. Bitfields are laid out the way the target's C compiler lays them out (SysV/AAPCS rules on Linux, macOS and bare-metal ARM, MS rules on Windows); reads mask and shift the field out (signed fields sign-extend) and writes are read-modify-write. The address of a bitfield cannot be taken. See also: packed struct, struct.

**bounded generic / type-parameter constraint**
A type parameter restricted to types that satisfy one or more interfaces, written `<T: Iface>` for a single bound or `<T: A + B>` for several. The constraint is checked at instantiation: every concrete type substituted for `T` must satisfy each named interface. A primitive type can satisfy a constraint via a free function that implements the required method set. See also: interface, generic, monomorphization.

## C

**channel**
An async message queue between tasks (`Chan<T>` in `<channel>`). `Chan_recv` returns a `*Future<T>` that completes with the next item: immediately if one is buffered, otherwise when a `Chan_send` hands a value off to the parked receiver. See also: Future, await.

**closure**
A function value that captures variables from its enclosing scope. Represented as a two-word fat pointer `{fn_ptr, env_ptr}`: a non-capturing closure has a null environment, while a capturing one packages its captured variables into an environment struct. The type annotation is `fn(T,...)->R` in both cases. See also: escaping, fat pointer, lambda.

**coroutine**
A function whose execution can suspend and later resume. Each Eskiu `async` function is lowered to a coroutine: a frame struct holding its live state plus a resume function that advances an explicit state machine across `await` points. See also: async, await, Future.

## D

**declaration**
A language construct that introduces a new named entity into the current scope. Eskiu declaration forms are: `FunctionDecl`, `VarDecl`, `StructDecl`, `UnionDecl`, `EnumDecl`, `InterfaceDecl`, `TypeAliasDecl`, `IntrinsicDecl`, and `ExternDecl`. Declarations are distinct from statements in that they bind a name; statements execute logic. See also: statement, scope.

**defer / errdefer**
Statements that schedule cleanup to run when the enclosing block is left. `defer stmt;` runs on every exit path (fall-through, `return`, `break`, `continue`, and `?`-propagation), in LIFO order; `errdefer` runs only on the error exit (a propagated `?`), for undoing partial work when a later step fails. Both are lowered by a codegen cleanup stack rather than desugared, so the cleanup rides every branch out of the scope. See also: Result.

**deprecated**
A function qualifier, `deprecated("use NEW") int old(...)`, that keeps the function working and prints a warning naming the replacement at each call. `-Wno-deprecated` silences the warnings. The stdlib renames functions this way (see [stability.md](stability.md)). See also: must_use.

## E

**enum**
A declaration of named constants. A plain `enum` defines integer constants (the type behaves as `int`); an `enum` with one or more payload-bearing variants is an algebraic data type laid out as `{ tag, payload }` and destructured with `match`. Enums may be generic (e.g. `Option<T>`) and are monomorphized per instantiation. See also: algebraic data type, match, tagged union.

**escaping**
A parameter qualifier (`escaping fn(int)->void cb`) marking a function-typed parameter that the callee retains beyond the call: by storing, returning, or forwarding it. An escaping closure's environment is heap-allocated (released with `free_closure`) so it outlives the creating frame; a non-escaping closure keeps its environment on the stack. Using a non-`escaping` parameter beyond a direct call is a compile error. See also: closure, fat pointer.

**eskiu.lock**
The file next to `eskiu.toml` that pins each git dependency of a package to a commit, so every build uses the same code. Commit it with the package; `eskiuc fetch` resolves the dependencies again and rewrites it. See also: package.

**event loop / reactor**
A single thread that watches many file descriptors and dispatches a callback when one becomes ready, via kqueue (macOS), epoll (Linux) or `WSAPoll` (Windows). Implemented as `EventLoop` in `<eventloop>`, it is the readiness reactor underpinning async I/O, the HTTP stack, and the timer wheel. See also: executor, Future, async.

**executor**
A thread that owns an event loop plus a thread-safe ready-queue of wakers (`Executor` in `<executor>`). Completion may occur on any thread; `Executor_schedule` enqueues a waker and wakes the loop through a self-pipe so the waker (a coroutine resume) always runs on the executor's own thread. See also: event loop / reactor, coroutine, Future.

**export**
A qualifier before a function definition that makes it a C entry point under its own name, with the target's C calling convention; `--emit-header` writes its C declaration. See also: extern.

**expression**
A syntactic form that evaluates to a value and has a type. Examples: `3 + 4`, `add(5, 2)`, `point.x`, `*ptr`. Expressions form the leaves and internal nodes of most AST subtrees. See also: lvalue, rvalue, statement.

**extern**
A declaration of a function or global variable defined outside the program, usually in a C library. Calls follow the target's C ABI, structs by value included. See also: export.

## F

**fat pointer**
A two-word value carrying a data pointer alongside a second word. Eskiu uses fat pointers in three places: a function value is `{fn_ptr, env_ptr}`, an interface value is `{data_ptr, vtable_ptr}`, and a slice is `{data_ptr, length}`. The representation is transparent to user code. See also: closure, interface, vtable.

**flow control**
In HTTP/2, the credit-based mechanism that bounds how much DATA a sender may transmit before the receiver grants more window via WINDOW_UPDATE frames, applied per stream and per connection. The `<http2>` `H2Stream` tracks the send window and the server emits DATA in flow-controlled, bounded frames. See also: HTTP/2, stream multiplexing.

**function type / function value**
`fn(T,...)->R` is a function type. A function value is a value of such a type: a named function used without calling it, a lambda or a closure. It is a fat pointer `{fn_ptr, env_ptr}`. See also: closure, fat pointer.

**Future**
A handle to a value that may not exist yet: the result of an `async` function call or a leaf primitive. `Future<T>` (in `<future>`) is a fixed-layout struct `{ state, waker, on_drop, value }`: `state` advances through PENDING/WAITING/READY/CANCELLED, `waker` resumes the awaiter on completion, and `on_drop` releases resources on cancellation. A pending future is cancelled with `Future_drop`. See also: async, await, executor.

## G

**generic**
A definition parameterized over one or more type parameters: a generic struct (`struct Vec<T> { ... }`), a generic function (`T max<T>(T a, T b)`) or a generic enum (`Option<T>`). Generics are monomorphized: each set of type arguments gets its own concrete copy, with its own name, rather than one copy with type erasure. A type parameter may carry a constraint (`<T: Iface>`). Older docs and some compiler messages call generics templates. See also: monomorphization, bounded generic / type-parameter constraint, enum.

## H

**HPACK**
The HTTP/2 header-compression format (RFC 7541). It combines a static table of common header fields, a per-connection dynamic table the peers grow as they go, and a compact wire coding (prefix integers and optionally Huffman-coded string literals). Implemented in `<hpack>`. See also: HTTP/2, ALPN.

**HTTP/2 frame**
The unit of the HTTP/2 wire protocol (RFC 7540): a 9-byte binary header (length, type, flags, stream id) followed by a payload. Frame types include DATA, HEADERS, SETTINGS, WINDOW_UPDATE, PING, and GOAWAY. Many frames sharing one connection are interleaved across streams. The `<http2>` module provides the frame-header codec and frame I/O. See also: stream multiplexing, flow control, HPACK.

## I

**identifier**
A name chosen by the programmer to label a variable, function, struct, or parameter. In Eskiu, identifiers must begin with a letter or underscore and may contain letters, digits, and underscores. The lexer emits an `IDENT` token; the parser stores the raw string in `IdentExpr` or declaration nodes.

**integer promotion**
The C rule that converts an operand narrower than `int` (`bool`, `char`, `int8`, `int16`, `uint8`, `uint16`) to `int` before an arithmetic, bitwise, shift or comparison operator is applied. Eskiu follows it, so `(uint8)200 + (uint8)100` is `300`. See also: type coercion.

**interface**
A structurally typed contract defined by a method set (`interface Drawable { void draw(); }`). A concrete type satisfies an interface implicitly whenever it provides all the named methods with matching signatures: no explicit `implements` declaration is required. An interface value is a fat pointer `{data_ptr, vtable_ptr}` made from a pointer to the struct (`&x`); it can be stored in a local or field, passed and returned, and method calls dispatch dynamically through the vtable. Passing a struct by value where an interface is expected is an error. See also: vtable, fat pointer, bounded generic / type-parameter constraint.

**intrinsic**
A function declared with the `intrinsic` qualifier whose calls the compiler lowers to inline IR rather than an ordinary call. Used for operations that must compile directly to specific instructions, such as the `<atomic>` cell operations. See also: atomic, declaration.

## L

**lambda / closure**
An anonymous function expression, written `int(int n) { return n * n; }` and typed `fn(T,...)->R`. A lambda that references variables from its enclosing scope is a closure; escape analysis decides whether its captured environment lives on the stack (non-escaping) or the heap (escaping). At runtime both compile to a two-word fat pointer `{fn_ptr, env_ptr}`. See also: closure, escaping, fat pointer.

**literal**
A compile-time constant value written directly in source code. Eskiu literal kinds: integer literals (`42`), floating-point literals (`3.14`), string literals (`"hello"`), boolean literals (`true`, `false`), and character literals (`'a'`). Represented in the AST as `LiteralExpr`. See also: expression.

**LLVM IR**
The text and in-memory intermediate representation used by the LLVM compiler infrastructure. Eskiu compiles to LLVM IR, which is then lowered to machine code by LLVM's optimization and backend passes. IR is strongly typed, uses Static Single Assignment (SSA) form, and is human-readable in `.ll` files. The [compiler glossary](../dev/glossary.md) covers the passes that produce it.

**lvalue**
An expression that refers to a storage location and can appear on the left side of an assignment. In Eskiu, variable names and pointer dereferences (`*ptr`) are lvalues. Struct fields (`p.x`) and indexed elements (`a[i]`) are lvalues too. See also: rvalue.

## M

**match**
A control construct that destructures an algebraic-enum value by variant, binding each variant's payload fields in its arm. A `match` must be exhaustive (every variant has an arm or a `_` default catches the rest) and no variant may appear twice; the type checker enforces both. See also: algebraic data type, enum, tagged union.

**module**
A `.esk` file that another file imports: a standard library module (`import <json>;`), a module of a package (`import <jsonx/parse>;`) or a local file (`import "util.esk";`). Each file is parsed once however many files import it. See also: package.

**monomorphization**
The compilation strategy by which a generic definition is specialized into a separate concrete copy for each distinct set of type arguments it is instantiated with. Eskiu generic structs, functions and enums are monomorphized: instead of boxing or runtime dispatch, the compiler emits one stamped-out version per instantiation, each with a mangled name. See also: generic.

**must_use**
A function qualifier (`must_use *uint8 grab() { ... }`) that makes discarding the call's result a compile error, catching a leaked allocation or an ignored status at compile time. The stdlib's `alloc` is `must_use`, so a bare `alloc<T>(n);` is rejected. See also: Result.

## N

**narrowing**
The type checker's knowledge that a `?*T` variable is non-null at a given point, established by a null check: `if (x != null)`, an early exit such as `if (x == null) { return; }`, a loop condition, the left side of `&&`/`||`, or a ternary condition. Narrowing is flow-sensitive: an assignment to the variable ends it, and a shadowing declaration of the same name is not narrowed. While narrowed, the variable may be dereferenced and passed where a `*T` is expected. See also: nullable pointer (`?*T`).

**nullable pointer (`?*T`)**
A pointer type that may be null and that the compiler checks: dereferencing a `?*T` is an error until a null check proves it is not null at that point. A plain `*T` is not checked. See also: narrowing.

## O

**object cache**
The compiler's store of the object files of earlier compiles. A compile with the same sources, compiler, target and flags reuses the object, so only parsing and the link run again. On by default; `--no-cache` turns it off ([commands.md](commands.md#object-cache)).

## P

**package**
A directory with an `eskiu.toml` manifest: a name, a main file and dependencies (git repositories or local directories). `eskiuc new`, `add`, `build`, `run`, `test` and `fetch` work on it ([commands.md](commands.md#package-commands)). See also: eskiu.lock, module.

**packed struct**
A struct laid out with no inter-field padding, so fields sit back-to-back. Marked with the `packed` qualifier or `#pragma pack(1)`; `#pragma pack(N)` for `N > 1` instead caps each field's alignment at `N`. Used to match an exact on-the-wire or on-disk byte layout, or a C struct declared `__attribute__((packed))`. The chosen layout is reflected by `sizeof` and every field access. See also: bitfield, struct.

**pointer type**
A type that holds the memory address of a value of another type. Eskiu accepts the leading form (`*T`) and the C form (`T*`); they mean the same type, and the docs write the leading one. Arithmetic on a pointer moves by whole elements, as in C. A plain pointer is not checked; a `?*T` is. See also: nullable pointer (`?*T`), lvalue.

**precedence**
The binding strength of an operator relative to others. Higher-precedence operators bind their operands before lower-precedence ones. Eskiu follows C operator precedence: multiplicative (`*`, `/`, `%`) before additive (`+`, `-`), which is before relational, then equality, then logical-and, then logical-or. Bitwise and shift operators sit between them as in C. The parser implements precedence by precedence climbing (`parseBinary`), with assignment and the ternary in their own recursive-descent functions. See also: binary operator.

**program**
The files compiled together into one executable or object file: the input files and everything they import. See also: module, declaration.

## R

**REPL**
`eskiuc repl`, an interactive session: each input (declarations or statements) is compiled with the LLVM JIT and run at once, and the value of a final expression is printed. See also: script.

**Result**
`Result<T, E>` from `<result>`: a value that holds either a `T` (`Ok`) or an error `E` (`Err`). The postfix `?` operator returns the error from the enclosing function. See also: errdefer, must_use.

**rvalue**
An expression whose value can be read but that does not itself designate a storage location. Literals, arithmetic results, and function-call results are rvalues in Eskiu. The code generator evaluates rvalues with `load` instructions (when reading a variable) or directly as IR values (for computed results). See also: lvalue.

## S

**safe mode (`--safe`)**
An opt-in build mode that inserts run-time checks: a bounds check on every array and slice index, an overflow check on signed `+ - *` over `int`/`int64`, and a null check before a pointer dereference; a violation prints its file, line and column and a message on stderr and aborts instead of continuing (a freestanding build traps). `--safe=LIST` picks a subset (`bounds`, `overflow`, `null`), and `--dev` turns on all of them with `-Wall`. Off by default, so release builds pay nothing. See also: slice.

**scope**
The region of source code in which a declared name is visible. Eskiu uses lexical (block) scoping: each `BlockStmt` introduces a new scope. The symbol table supports nested scopes via a scope stack; inner scopes can shadow outer ones. Names go out of scope when their enclosing block ends.

**script**
A `.esk` file with statements at the top level instead of a `main` function. The statements run in order; `eskiuc run file.esk`, or a `#!/usr/bin/env -S eskiuc run` line, runs it directly. See also: REPL.

**slice (`T[]`)**
A fat pointer (data pointer + length) that views a contiguous run of `T` without owning it. Built by slicing a fixed array with a half-open range (`a[lo..hi]`); it supports `s[i]`, `s.len`, and `for (x in s)`. Because the length travels with the slice, a function taking `T[]` needs no separate count argument. Lowers to `{ ptr, i64 }`. See also: fat pointer, safe mode.

**statement**
A language construct that performs an action but does not itself produce a value. Eskiu statement kinds include `BlockStmt`, `IfStmt`, `ForStmt`, `ForInStmt`, `WhileStmt`, `DoWhileStmt`, `SwitchStmt`, `MatchStmt`, `ReturnStmt`, `BreakStmt`, `ContinueStmt`, `TryStmt`, `DeferStmt`, and `ExprStmt`. Statements are sequenced inside `BlockStmt`. See also: expression, declaration.

**stream multiplexing**
In HTTP/2, the interleaving of many concurrent request/response exchanges (streams), each with its own id, over a single connection. The `<http2_server>` routes interleaved frames to per-stream slots, each completing when its END_STREAM arrives. See also: HTTP/2 frame, flow control.

**struct**
A composite type composed of named fields, each with its own type. Declared with `struct Name { ... }`. Fields are accessed via the `.` member operator. Methods can be defined on structs. Fields are laid out in order with the target's C alignment, so a struct matches the C struct with the same fields. See also: packed struct, union.

## T

**tagged union**
A value that holds one of several alternatives, distinguished by an integer tag stored alongside the payload: the runtime representation of an Eskiu algebraic-enum value (`{ tag, payload }`, with the payload area sized to the largest variant). Unlike a `union`, a tagged union records which alternative is active. See also: algebraic data type, enum, match, union.

**TLS**
Transport Layer Security, the encryption layer HTTP/2 typically runs over in browsers. The `<tls>` module wraps OpenSSL (libssl) by FFI and uses ALPN to negotiate `"h2"`, then runs the `<http2>` frame protocol over the encrypted stream. See also: ALPN, HTTP/2.

**trailing block**
A block written after a call statement's parentheses, passed as the call's last argument, a `fn()->void`: `repeat(3) { ... }` is `repeat(3, void() { ... })`. See also: lambda / closure.

**type coercion**
Converting a value from one type to another. Eskiu converts implicitly only where no information is lost (widening an integer, `float` to `double`, a `double` literal to `float`); a narrowing conversion needs an explicit cast such as `(int)x`. See also: integer promotion, narrowing.

**type inference**
Deducing a type from context instead of an annotation. Eskiu infers the type arguments of a generic call from its arguments (`max(3, 5)` is `max<int>`), and the REPL infers the type of `let x = expr;`. Everywhere else a variable, parameter or field has a declared type. See also: generic.

## U

**unary operator**
An operator that takes a single operand. Eskiu unary operators: `-` (arithmetic negation), `!` (logical not), `~` (bitwise not), `*` (pointer dereference), `&` (address-of), represented in the AST as `UnaryExpr`, plus prefix and postfix `++`/`--` (`IncDecExpr`). See also: binary operator.

**union**
A type whose fields all start at offset 0, so it is as large as its largest field. Writing one field and reading another reinterprets the bytes, as in C. See also: struct, tagged union.

## V

**variadic**
A function that accepts a variable number of arguments after a fixed parameter list, indicated by `...` in its signature. Used primarily for C-interop functions such as `printf`. The type checker allows variadic calls to accept any arguments beyond the fixed parameters; LLVM emits a variadic function declaration.

**vtable**
A table of function pointers, one per method of an interface, shared by all values of a given concrete type. It is the second word of an interface fat pointer `{data_ptr, vtable_ptr}`: a method call loads the target function from the vtable at a fixed slot and invokes it with the data pointer as the receiver, giving dynamic dispatch. See also: interface, fat pointer.
