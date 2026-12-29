# Getting Started with Eskiu

This tutorial goes from installing the compiler to writing structs, generics, closures and
async code. Each section builds on the ones before it, so read it in order the first time.
The [language reference](spec.md) has the complete rules, and [patterns.md](patterns.md)
covers the mistakes people make most often.

Every complete program (one with `main`) in this document compiles and runs with **Eskiu v0.18.0**; shorter snippets show part of one.

---

## Installation

On macOS (Apple silicon or Intel) or Linux (x86-64 or arm64):

```bash
curl -fsSL https://eskiu-lang.org/install.sh | sh
```

On Windows (x86-64), in PowerShell:

```powershell
powershell -c "irm https://eskiu-lang.org/install.ps1 | iex"
```

The script installs the prebuilt compiler for your platform after checking its checksum.
`eskiuc` links programs with the system C compiler (`cc`, `clang` or `gcc`); on Windows
the script also installs llvm-mingw next to `eskiuc` when no C compiler is on `PATH`.
Check that it works:

```bash
eskiuc --version
eskiuc doctor
```

`eskiuc doctor` lists what the machine has for each kind of build (the C driver that
links programs, git and curl for packages, OpenSSL, SDL3, Emscripten, the Android NDK, the
iOS SDK) and what to install for what is missing.

To build the compiler from source instead, follow [build.md](build.md).

---

## Your First Program

Create `hello.esk`:

```eskiu
import <io>;

int add(int a, int b) {
    return a + b;
}

int main() {
    int result = add(5, 3);
    printf("Hello from Eskiu!\n");
    printf("Result: %d\n", result);
    return 0;
}
```

Compile and run it:

```bash
eskiuc hello.esk -o hello
./hello
```

Expected output:

```
Hello from Eskiu!
Result: 8
```

`eskiuc` compiles the program and links it with the system C compiler. To stop at the
object file and link it yourself, give the output a `.o` name or pass `-c`:

```bash
eskiuc hello.esk -o hello.o
cc hello.o -o hello
```

### Run it like a script

You don't have to compile and link by hand while iterating. `eskiuc run` compiles to a
temporary executable, runs it, and cleans up, forwarding any arguments after the script:

```bash
eskiuc run hello.esk
```

Add a shebang line and a `.esk` file becomes directly executable, the way a Python or Ruby
script is:

```eskiu
#!/usr/bin/env -S eskiuc run
import <io>;
int main() { printf("hello\n"); return 0; }
```

```bash
chmod +x hello.esk
./hello.esk
```

For an optimized build, pass `-O2` (or `-O1`/`-O3`), which runs the LLVM middle-end before
code generation. The default is `-O0`, which emits naive IR straight to the backend.

A script can also leave out `main`. Its top-level statements then run in order, and a
`return` among them ends the script with that exit code:

```eskiu
#!/usr/bin/env -S eskiuc run
import <io>;

printf("hello\n");
return 0;
```

### Try it in the REPL

`eskiuc repl` starts an interactive session. Each input is compiled with LLVM's JIT and
run at once. A bare expression prints its value, and declarations (functions, structs,
enums, imports) stay available to later inputs:

```
$ eskiuc repl
> 1 + 2
3
> int sq(int n) { return n * n; }
> let x = sq(7);
> x + 1
50
> struct Point { int x; int y; }
> Point{3, 4}
Point{x: 3, y: 4}
> import <list>;
> let xs = List<int>{};
> xs.push(5);
> xs
[5]
```

`let x = expr;` at the prompt declares a session variable, and its type comes from the
expression. Declaring a function or variable again replaces it for later inputs. An input
that does not parse or type-check prints the error and changes nothing; an uncaught
exception is reported and the session goes on. Input continues on the next line (prompt
`...`) while it is unfinished, in any brace style: an open bracket or string, a line that
ends with an operator, or a header such as `int sq(int n)` whose `{` comes next; an `if`
or `try` block waits one line for its `else` or `catch`, and a blank line sends what is
pending. `:type EXPR` prints a type without running anything,
`:load FILE` adds a file's declarations, `:reset` starts over and `:quit` (or Ctrl-D) leaves.

The prompt also takes `await`. The input runs on an event loop the session keeps, which
`repl_loop()` returns, so a timer or an async read can be registered on it:

```
> import <timer>;
> async int twice(int x) { await timer_after(repl_loop(), 10); return x * 2; }
> await twice(21)
42
> let v = await twice(5);
```

When the awaited future cannot complete (nothing left on the loop could wake it), the REPL
prints `error: the awaited future did not complete` instead of waiting forever.

---

## Variables and Types

### Declaring variables

Eskiu supports two equivalent declaration styles:

```eskiu
// C-style
int x = 42;
float pi = 3.14;
bool flag = true;

// let-style
let x: int = 42;
let pi: float = 3.14;
let flag: bool = true;
```

Both styles compile to the same IR. Use whichever reads more clearly in context.

A variable declared without a value starts at zero: `let o: Opts;` has every field zero
(null pointers and strings, empty arrays), and so does `int[16] buf;`. This differs from C,
where such a variable holds whatever was in memory. Reading a number or pointer you never
assigned is still a compile error, since it is usually a mistake.

### Primitive types

| Type     | Width    | Notes                           |
| -------- | -------- | ------------------------------- |
| `bool`   | 1 bit    | `true` / `false`                |
| `char`   | 8-bit    | Unsigned; single character      |
| `int`    | 32-bit   | Signed                          |
| `int8`   | 8-bit    | Signed                          |
| `int16`  | 16-bit   | Signed                          |
| `int32`  | 32-bit   | Alias for `int`                 |
| `int64`  | 64-bit   | Signed                          |
| `uint`   | 32-bit   | Unsigned                        |
| `uint8`  | 8-bit    | Unsigned (byte)                 |
| `uint16` | 16-bit   | Unsigned                        |
| `uint32` | 32-bit   | Unsigned                        |
| `uint64` | 64-bit   | Unsigned                        |
| `float`  | 32-bit   | IEEE 754 single-precision (literals are `double`; assigning coerces down) |
| `double` | 64-bit   | IEEE 754 double-precision       |
| `string` | pointer  | Null-terminated C string        |
| `void`   | n/a      | Used as function return type    |

### Integer and hex literals

```eskiu
int a = 255;
int b = 0xFF;    // same value, hex prefix supported
uint8 mask = 0x0F;
int64 big = 1000000;
int neg = -42;   // negative literals work anywhere, including global scope
float f = -3.14;
int perms = 0755;  // a leading 0 means octal, as in C (493)
```

Literals follow C. `08` (an invalid octal digit) and `0x` with no digits are
errors, and so is any suffix: write `3.5` rather than `3.5f`. A `_` between digits
is a separator: `1_000_000`, `0xFF_FF`.

### Pointer types

Prefix `*` to make a type a pointer:

```eskiu
let p: *int = null;
int x = 10;
p = &x;           // address-of
int val = *p;     // dereference
```

---

## Operators

### Arithmetic

```eskiu
int a = 10;
int b = 3;
int sum  = a + b;   // 13
int diff = a - b;   // 7
int prod = a * b;   // 30
int quot = a / b;   // 3
int rem  = a % b;   // 1
```

As in C, operands narrower than `int` (`bool`, `char`, `int8`, `uint8`, `int16`,
`uint16`) are promoted to `int` before arithmetic and comparison. So
`(uint8)200 + (uint8)100` is `300`, and a `uint8` compared with a negative `int8`
compares the values, not the bit patterns. Assigning the result back to a narrow
variable truncates it.

### Comparison

All comparison operators work on integers, floats, and pointers:

```eskiu
bool eq  = (a == b);
bool neq = (a != b);
bool lt  = (a <  b);
bool gt  = (a >  b);
bool lte = (a <= b);
bool gte = (a >= b);
```

### Logical

```eskiu
bool x = true;
bool y = false;
bool both = x && y;   // false
bool either = x || y; // true
bool inv = !x;        // false
```

### Bitwise

```eskiu
int flags = 0xFF;
int low   = flags & 0x0F;   // AND  → 15
int hi    = flags | 0x100;  // OR   → 511
int xord  = flags ^ 0x55;   // XOR  → 170
int shl   = 1 << 4;         // shift left  → 16
int shr   = flags >> 4;     // shift right → 15
int inv2  = ~0;              // bitwise NOT → -1
```

### Compound assignment

```eskiu
int x = 10;
x += 5;    // x = 15
x -= 3;    // x = 12
x *= 2;    // x = 24
x /= 4;    // x = 6
x %= 4;    // x = 2
x &= 0x3;  // x = 2
x |= 0x1;  // x = 3
x ^= 0x2;  // x = 1
x <<= 3;   // x = 8
x >>= 1;   // x = 4
```

### Address-of and dereference

```eskiu
int n = 42;
let ptr: *int = &n;   // address-of
int copy = *ptr;      // dereference → 42
```

### Increment, decrement and the conditional operator

`++` and `--` work as in C, before or after the operand, and `c ? a : b` picks one of two
values:

```eskiu
import <io>;

int main() {
    int i = 5;
    int before = i++;          // before is 5, i is 6
    int after = ++i;           // i is 7, after is 7
    string size = i > 6 ? "big" : "small";
    printf("%d %d %s\n", before, after, size);
    return 0;
}
```

### Cast

```eskiu
float f = 3.99;
int   i = (int)f;      // truncates → 3
uint8 b = (uint8)255;
```

---

## Control Flow

### if / else

```eskiu
import <io>;

int main() {
    int x = 7;
    if (x > 10) {
        printf("big\n");
    } else if (x > 4) {
        printf("medium\n");
    } else {
        printf("small\n");
    }
    return 0;
}
```

Output: `medium`

### while

```eskiu
import <io>;

int main() {
    int i = 1;
    while (i <= 5) {
        printf("%d\n", i);
        i += 1;
    }
    return 0;
}
```

### for with declaration init

The loop variable can be declared directly in the `for` header:

```eskiu
import <io>;

int main() {
    for (int i = 0; i < 5; i += 1) {
        printf("i = %d\n", i);
    }
    return 0;
}
```

### do / while

The body of a `do`/`while` loop runs once before the condition is first checked:

```eskiu
import <io>;

int main() {
    int n = 0;
    do {
        n++;
    } while (n < 3);
    printf("n = %d\n", n);     // 3
    return 0;
}
```

### for-in

`for (x in ...)` walks a range or a collection. A range `a..b` counts from `a` up to, but
not including, `b`:

```eskiu
import <io>;

int main() {
    for (i in 0..4) {
        printf("%d ", i);      // 0 1 2 3
    }
    printf("\n");
    return 0;
}
```

The same loop walks the elements of an array, a slice or a `List<T>` (see
[Arrays and Slices](#arrays-and-slices)).

### break and continue

```eskiu
import <io>;

int main() {
    for (int i = 0; i < 10; i += 1) {
        if (i == 3) { continue; }
        if (i == 6) { break; }
        printf("%d\n", i);
    }
    return 0;
}
```

Output: `0 1 2 4 5` (one per line).

### Labeled break and continue

A label before a loop lets `break` and `continue` reach an outer loop from an inner one:

```eskiu
import <io>;

int main() {
    outer: for (int r = 0; r < 3; r++) {
        for (int c = 0; c < 3; c++) {
            if (c == 2) { continue outer; }   // next r
            if (r == 2) { break outer; }      // leave both loops
            printf("(%d,%d) ", r, c);
        }
    }
    printf("\n");              // (0,0) (0,1) (1,0) (1,1)
    return 0;
}
```

### switch / case

```eskiu
import <io>;

int main() {
    int day = 3;
    switch (day) {
        case 1:
            printf("Monday\n");
            break;
        case 2:
            printf("Tuesday\n");
            break;
        case 3:
            printf("Wednesday\n");
            break;
        default:
            printf("Other\n");
            break;
    }
    return 0;
}
```

Output: `Wednesday`

---

## Functions

### Defining and calling

Return type comes first, followed by the name and parameter list:

```eskiu
import <io>;

int square(int n) {
    return n * n;
}

bool isEven(int n) {
    return n % 2 == 0;
}

int main() {
    printf("4^2 = %d\n", square(4));
    if (isEven(10)) {
        printf("10 is even\n");
    }
    return 0;
}
```

### Default values and call sites

A parameter can have a constant default; a call that leaves out trailing arguments gets
it. `src_file()`, `src_line()` and `src_col()` as a default give the position of each
call that leaves the argument out, which lets a helper report where it was called from:

```eskiu
import <io>;

void trace(string msg, string file = src_file(), int line = src_line()) {
    printf("%s:%d: %s\n", file, line, msg);
}

int main() {
    trace("starting");      // main.esk:8: starting
    return 0;
}
```

### Declaration order

Definition order doesn't matter: a function can call another that's defined later in the file, and mutual recursion works out of the box. You can also write a body-less forward declaration if you prefer to state a signature up front:

```eskiu
int is_odd(int n);                  // forward declaration (optional)

int is_even(int n) {
    if (n == 0) { return 1; }
    return is_odd(n - 1);           // defined below, works
}

int is_odd(int n) {
    if (n == 0) { return 0; }
    return is_even(n - 1);
}
```

### must_use and deprecated

`must_use` before a function makes ignoring its result a compile error, for results that
report a failure or hold memory the caller has to free. `deprecated("message")` keeps a
function working but warns at each call, which is how a library renames one without
breaking its users:

```eskiu
import <io>;

must_use int parse_port(string s) {
    int n = 0;
    for (int i = 0; s[i] != '\0'; i++) {
        n = n * 10 + (s[i] - '0');
    }
    return n;
}

deprecated("use parse_port") int port_of(string s) { return parse_port(s); }

int main() {
    int p = parse_port("8080");
    printf("%d\n", p);
    return 0;
}
```

A call such as `parse_port("1");` on its own line is rejected with `result of
'parse_port' must be used (it is marked must_use)`, and `port_of("1")` prints `warning:
'port_of' is deprecated: use parse_port`.

---

## Structs

### Defining and using

```eskiu
import <io>;

struct Point {
    float x;
    float y;
}

int main() {
    let p: Point = Point { x: 1.5, y: 2.5 };
    printf("x=%f y=%f\n", p.x, p.y);
    p.x = 10.0;
    printf("x=%f\n", p.x);
    return 0;
}
```

Struct literals accept either named fields (`Point { x: 1.0, y: 2.0 }`) or
positional fields (`Point { 1.0, 2.0 }`). Fields you leave out are zero-filled, as
in C. Each field value is type-checked against the field's type, and naming a
field twice or giving too many values is an error.

### Methods with self

Methods are defined inside the struct body and receive a pointer to the instance
as `self`:

```eskiu
import <io>;

struct Rect {
    float w;
    float h;

    float area() {
        return self.w * self.h;
    }

    void print() {
        printf("Rect(%f x %f)\n", self.w, self.h);
    }
}

int main() {
    let r: Rect = Rect { w: 4.0, h: 3.0 };
    r.print();
    printf("area = %f\n", r.area());
    return 0;
}
```

The compiler lowers `r.area()` to `Rect_area(ptr %r)`: the receiver is passed
as the first argument.

A method can also be written as a free function named `Type_method` whose first
parameter is the receiver. To call it on a `const` value, declare the receiver
`const *T self`; a method with a plain `*T self` may change the value, so calling
it on a `const` is an error:

```eskiu
import <io>;

struct P { int x; }
int  P_get(const *P self) { return self.x; }
void P_set(*P self, int v) { self.x = v; }

int main() {
    const P c = P { x: 4 };
    printf("%d\n", c.get());   // fine: P_get takes const *P
    // c.set(9);               // error: cannot call method 'set' on a read-only value
    return 0;
}
```

Eskiu has no namespaces and no `Type::method` or `Type.method` syntax: a function
belongs to a type through its name. `Type_method` is the function's real name and the
symbol C code links against (there is no name mangling), so `nm`, a debugger and a
stack trace show it as written. Call it with dot syntax on a value
(`s.replace_all("-", "+")`) and by its full name when you need the function itself, to
pass it as a value or to call it from C. Editors offer these functions after `x.`
(see `editor/vscode`).

### Operator overloading

A function named `operator` followed by the operator defines what that operator does for
your types:

```eskiu
import <io>;

struct V2 { float x; float y; }

V2 operator +(V2 a, V2 b) { return V2 { x: a.x + b.x, y: a.y + b.y }; }
bool operator ==(V2 a, V2 b) { return a.x == b.x && a.y == b.y; }

int main() {
    V2 p = V2 { x: 1.0, y: 2.0 };
    V2 q = p + V2 { x: 0.5, y: 0.5 };
    printf("%.1f %.1f\n", q.x, q.y);   // 1.5 2.5
    if (q == V2 { x: 1.5, y: 2.5 }) { printf("equal\n"); }
    return 0;
}
```

The operators that can be overloaded, and how a call picks one, are in
[spec §8.2.1](spec.md#821-operator-overloading).

### Fixed-size array fields

A struct field can be a fixed-size array:

```eskiu
struct Packet {
    uint8[858] left;
    uint8[858] right;
    int        len;
}
```

In LLVM IR this becomes `[858 x i8]`, no heap allocation required.

### Unions

A `union` is declared like a `struct`, but all fields share offset 0. The size of the union equals the size of its largest field, rounded up to the alignment of its most-aligned field, as in C. Reading a field reinterprets the stored bytes as that field's type.

```eskiu
import <io>;

union Value {
    int   i;
    float f;
}

int main() {
    let v: Value;
    v.i = 0x3F800000;            // IEEE 754 bit pattern for 1.0
    printf("%f\n", v.f);         // 1.000000, same bytes, read as float
    v.f = 3.14;
    printf("%d\n", v.i);         // raw integer bits of 3.14
    return 0;
}
```

### sizeof

`sizeof(T)` is a compile-time constant expression that returns the size of a type in bytes as an `int64`. It works for any Eskiu type, including structs.

```eskiu
import <io>;

struct Grid {
    float x;
    float y;
    float z;
}

int main() {
    printf("sizeof(int)    = %lld\n", sizeof(int));    // 4
    printf("sizeof(int64)  = %lld\n", sizeof(int64));  // 8
    printf("sizeof(Grid)   = %lld\n", sizeof(Grid));   // 12
    return 0;
}
```

`sizeof` is resolved entirely at compile time and produces no runtime code. As in C, `sizeof(x)` where `x` names a variable gives the size of that variable's type (`let d: double; sizeof(d)` is 8). A name that is neither a type nor a variable is an error.

---

## Arrays and Slices

`T[N]` is a fixed-size array of `N` elements, stored in place (on the stack for a local).
A slice `T[]` is a view into an array: a pointer and a length, with no copy. Slice an
array with `a[lo..hi]`, from `lo` up to but not including `hi`:

```eskiu
import <io>;

int sum(int[] xs) {
    int total = 0;
    for (x in xs) {
        total += x;
    }
    return total;
}

int main() {
    int[5] a = {1, 2, 3, 4, 5};
    int[] mid = a[1..4];               // 2, 3, 4
    printf("len %d, sum %d\n", (int)mid.len, sum(mid));
    mid[0] = 20;                       // writes a[1]
    printf("a[1] = %d\n", a[1]);
    int[2][3] grid = {{1, 2, 3}, {4, 5, 6}};
    printf("grid[1][2] = %d\n", grid[1][2]);
    return 0;
}
```

An array literal with fewer values than the array's size fills the rest with zeros. A
function that takes a slice works with any array length, which is why `sum` above takes
`int[]` rather than `int[5]`. Under [`--safe`](#safe-mode) every index into an
array or slice is checked against its length.

---

## Memory

### Stack allocation (default)

All local variables and struct instances live on the stack automatically:

```eskiu
int x = 42;
let p: Point = Point { x: 1.0, y: 2.0 };
```

### Heap allocation with alloc / free

`alloc<T>(n)` allocates `n` items of type `T` on the heap and returns `*T`;
`free(ptr)` releases it. Both come from the `<mem>` stdlib (they are ordinary
generic functions, not keywords):

```eskiu
import <mem>;
import <io>;

int main() {
    let buf: *int = alloc<int>(8);
    for (int i = 0; i < 8; i += 1) {
        *(buf + i) = i * i;
    }
    for (int i = 0; i < 8; i += 1) {
        printf("%d ", *(buf + i));
    }
    printf("\n");
    free(buf);
    return 0;
}
```

Output: `0 1 4 9 16 25 36 49`

### Pointer arithmetic

Pointer arithmetic scales by the pointed-to type's size, as in C. Adding `1` to a `*int` advances 4 bytes; adding `1` to a `*Grid` advances `sizeof(Grid)` bytes.

```eskiu
import <mem>;
import <io>;

int main() {
    let buf: *int = alloc<int>(4);
    *buf = 10;
    *(buf + 1) = 20;   // +4 bytes (one int)
    *(buf + 2) = 30;   // +8 bytes
    *(buf + 3) = 40;   // +12 bytes
    for (int i = 0; i < 4; i += 1) {
        printf("%d\n", *(buf + i));
    }
    free(buf);
    return 0;
}
```

`*void` and `*char` are exceptions: they always step one byte at a time.

Subtracting two pointers of the same type gives the number of elements between
them, as in C: with `let q: *int = buf + 3;`, `q - buf` is `3`.

### Null checks

```eskiu
import <io>;

int main() {
    let p: *int = null;
    if (p == null) {
        printf("pointer is null\n");
    }
    return 0;
}
```

For checked null safety, declare the pointer `?*T`. The compiler then rejects a
dereference until a check proves the pointer is not null. The check can be an
`if (p != null)`, an early exit (`if (p == null) { return 0; }`), a loop condition,
the left side of `&&` or `||`, or a ternary condition. Assigning to the pointer
ends what the check proved.

```eskiu
int first(?*int p) {
    if (p == null) { return -1; }
    return *p;                 // proven non-null here
}
```

A `?*T` field or parameter works the same way. In this loop the condition proves `n` is
not null inside the body:

```eskiu
import <io>;

struct Node { int value; ?*Node next; }

int sum(?*Node n) {
    int total = 0;
    while (n != null) {
        total += n.value;
        n = n.next;
    }
    return total;
}

int main() {
    let c: Node = Node { value: 3, next: null };
    let b: Node = Node { value: 2, next: &c };
    let a: Node = Node { value: 1, next: &b };
    printf("%d\n", sum(&a));           // 6
    return 0;
}
```

### Cleaning up with defer

`defer` runs a statement when the enclosing block ends, on every way out of it: falling
off the end, `return`, `break`, `continue` or an exception. Write the cleanup right after
the allocation and it cannot be forgotten on an early return:

```eskiu
import <mem>;
import <io>;

int count_even(int n) {
    *int buf = alloc<int>(n);
    defer free(buf);           // runs at each return below
    if (n == 0) { return 0; }
    int even = 0;
    for (i in 0..n) {
        buf[i] = i;
        if (buf[i] % 2 == 0) { even++; }
    }
    return even;
}

int main() {
    printf("%d\n", count_even(10));   // 5
    return 0;
}
```

Several `defer`s in one block run in reverse order, last one first. `errdefer` is the
variant that runs only when the function fails; it is shown with error handling below.

---

## Enums and `match`

A plain `enum` is a set of named integer constants, like C:

```eskiu
enum Color  { Red, Green, Blue }            // 0, 1, 2
enum Status { Ok = 0, Err = 2, Pending }    // 0, 2, 3

let c: Color = Green;            // c == 1
```

When one or more variants carry a **payload**, the enum becomes an algebraic data type, a tagged union. Variants are constructed by name and destructured with `match`:

```eskiu
import <io>;

enum Shape {
    Circle(float),
    Rect(float, float),
    Unit,                       // a payload-free variant
}

float area(Shape s) {
    match s {
        Circle(r)  -> return 3.14 * r * r;
        Rect(w, h) -> return w * h;          // payload fields bind to w, h
        _          -> return 0.0;            // `_` matches the rest
    }
}

int main() {
    Shape a = Circle(2.0);
    printf("%f\n", area(a));
    return 0;
}
```

A `match` must be **exhaustive**: every variant needs an arm, or there must be a `_` default. Algebraic enums may also be generic (`enum Option<T> { None, Some(T) }`) and are monomorphized per instantiation. See spec §8.7 for the full rules.

---

## Interfaces

Interfaces declare a set of method signatures. Any struct that provides matching
methods satisfies the interface. No `implements` keyword is needed.

### Declaring an interface

```eskiu
interface Drawable {
    void draw();
}
```

### Implementing structurally

```eskiu
import <io>;

interface Drawable {
    void draw();
}

struct Circle {
    float radius;

    void draw() {
        printf("Circle(r=%f)\n", self.radius);
    }
}

struct Square {
    float side;

    void draw() {
        printf("Square(s=%f)\n", self.side);
    }
}
```

`Circle` and `Square` both satisfy `Drawable` automatically because they
implement a `draw()` method with a matching signature. The whole signature has to
match: a `draw` that returns a different type or takes different parameters does
not satisfy the interface.

### Passing a struct as an interface

Pass a pointer to the struct where an interface parameter is expected. The
compiler auto-boxes it into a fat pointer `{data_ptr, vtable_ptr}` and performs
the vtable dispatch at the call site:

```eskiu
void render(Drawable d) {
    d.draw();
}

int main() {
    let c: Circle = Circle { radius: 5.0 };
    let s: Square = Square { side: 3.0 };
    render(&c);
    render(&s);
    return 0;
}
```

Output:

```
Circle(r=5.000000)
Square(s=3.000000)
```

Pass `&c`, not `c`. An interface value refers to the struct through a pointer, so
passing a struct by value where an interface is expected is a compile error.

An interface value is an ordinary value: it can be a local, a struct field, a
parameter or a return value, and it keeps referring to the struct it was made
from.

```eskiu
let d: Drawable = &c;
d.draw();
d = &s;          // now refers to s
d.draw();
```

---

## Generics

A struct or a function can take type parameters in angle brackets. The compiler makes one
copy of it for each set of type arguments the program uses (monomorphization), so generic
code runs as fast as code written for one type.

### Generic structs

Use angle brackets to parameterize a struct over one or more types:

```eskiu
struct Pair<A, B> {
    A first;
    B second;
}
```

Instantiate by supplying concrete types:

```eskiu
import <io>;

struct Pair<A, B> {
    A first;
    B second;
}

int main() {
    let p: Pair<int, float> = Pair<int, float> { first: 7, second: 3.14 };
    printf("first=%d second=%f\n", p.first, p.second);
    return 0;
}
```

The compiler performs lazy monomorphic instantiation: `Pair<int, float>` becomes
`%Pair_int_float` in IR.

### Generic functions

```eskiu
import <io>;

T max<T>(T a, T b) {
    if (a > b) { return a; }
    return b;
}

int main() {
    printf("%d\n", max<int>(3, 5));      // explicit type argument
    printf("%f\n", max<float>(1.2, 0.8));
    printf("%d\n", max(7, 2));            // inferred: T = int
    return 0;
}
```

The return type is `T`: the function returns the same type it is instantiated with. The type argument can be explicit (`max<int>(3, 5)`) or inferred from the arguments (`max(7, 2)`) when the type parameter appears directly as a parameter type.

### Constraints

A type parameter can require that its concrete type satisfy one or more interfaces, written after a colon. The compiler checks the constraint where the generic is used with a concrete type:

```eskiu
interface Ord {
    int cmp(*Ord other);    // `Ord` stands for the implementing type
}

T max<T: Ord>(T a, T b) {
    if (a.cmp(&b) > 0) { return a; }
    return b;
}
```

Inside an interface, a type spelled with the interface's own name stands for the implementing type, so a `struct Num` with `int cmp(*Num other)` satisfies `Ord`. Use `+` to require several interfaces at once (`<K: Hashable + Eq, V>`). A struct satisfies a constraint by defining the interface's methods. A primitive type has no methods, so it satisfies a constraint through a **free function** named like the interface method whose first parameter is that primitive, e.g. `int cmp(int a, *int b)` makes `int` satisfy the `Ord` above (the interface's `*Ord` becomes `*int`), so `max(3, 9)` works. See spec §10.6 for the full rules.

---

## Errors

Eskiu has two ways to report a failure. A `Result<T, E>` value makes the failure part of
the function's type, so the caller has to look at it. An exception (`throw`) unwinds the
stack to the nearest `catch`. [Spec §6.10](spec.md#610-which-error-mechanism-to-use) says
when to use which.

### Result values

`<result>` provides an error-as-value type ready to use:

```eskiu
import <result>;

import <io>;

Result<int, string> divide(int a, int b) {
    if (b == 0) {
        return Err<int, string>("division by zero");
    }
    return Ok<int, string>(a / b);
}

int main() {
    let r: Result<int, string> = divide(10, 2);
    if (r.ok == 1) {
        printf("result = %d\n", r.value);
    } else {
        printf("error: %s\n", r.error);
    }
    return 0;
}
```

### The `?` operator

`expr?` on a `Result` gives its value when it is `Ok`, and returns the `Err` from the
enclosing function when it is not. The enclosing function must return a `Result` with the
same error type:

```eskiu
import <result>;
import <mem>;
import <io>;

Result<int, string> parse_digit(char c) {
    if (c < '0' || c > '9') { return Err<int, string>("not a digit"); }
    return Ok<int, string>(c - '0');
}

Result<int, string> two_digits(string s) {
    *int scratch = alloc<int>(2);
    defer free(scratch);                       // also runs when a `?` returns
    scratch[0] = parse_digit(s[0])?;
    scratch[1] = parse_digit(s[1])?;
    return Ok<int, string>(scratch[0] * 10 + scratch[1]);
}

int main() {
    let a: Result<int, string> = two_digits("42");
    let b: Result<int, string> = two_digits("4x");
    printf("%d %d\n", a.value, a.ok);          // 42 1
    printf("%s\n", b.error);                   // not a digit
    return 0;
}
```

### errdefer

`errdefer` runs its statement only when a `?` returns an error from the function. It
undoes the work done so far on the failure path and leaves the result alone on success:

```eskiu
import <result>;
import <mem>;
import <io>;

struct Buf { *uint8 data; int len; }

Result<int, string> check(int n) {
    if (n > 64) { return Err<int, string>("too big"); }
    return Ok<int, string>(n);
}

Result<*Buf, string> make_buf(int n) {
    *Buf b = alloc<Buf>(1);
    errdefer free(b);                    // freed only if a later `?` fails
    b.len = check(n)?;
    b.data = alloc<uint8>(b.len);
    return Ok<*Buf, string>(b);          // success: the caller owns b
}

int main() {
    let r: Result<*Buf, string> = make_buf(16);
    printf("%d\n", r.value.len);         // 16
    free(r.value.data);
    free(r.value);
    let bad: Result<*Buf, string> = make_buf(100);
    printf("%s\n", bad.error);           // too big
    return 0;
}
```

### Exceptions

`throw` raises a value of any type, and `catch (T name)` handles one of that type:

```eskiu
import <io>;

int divide(int a, int b) {
    if (b == 0) {
        throw "division by zero";
    }
    return a / b;
}

int main() {
    try {
        int r = divide(10, 0);
        printf("result: %d\n", r);
    } catch (string e) {
        printf("caught: %s\n", e);
    }
    return 0;
}
```

Output: `caught: division by zero`

### finally

The `finally` block always executes, whether or not an exception was raised, and
also when the `try` body or a `catch` handler leaves early with `return`, `break` or
`continue`:

```eskiu
import <io>;

int main() {
    try {
        throw "error";
    } catch (string e) {
        printf("caught: %s\n", e);
    } finally {
        printf("cleanup\n");
    }
    return 0;
}
```

Output:
```
caught: error
cleanup
```

### Catching any exception

`catch (_)` catches an exception of any type. Put it after the typed handlers, which are
tried in order:

```eskiu
import <io>;

void risky(int n) {
    if (n == 1) { throw 7; }
    if (n == 2) { throw "bad input"; }
}

int main() {
    for (i in 0..3) {
        try {
            risky(i);
            printf("%d: ok\n", i);
        } catch (string e) {
            printf("%d: %s\n", i, e);
        } catch (_) {
            printf("%d: something else\n", i);
        }
    }
    return 0;
}
```

Exceptions use the platform's C++ runtime, which the driver links when a program throws or
catches (`-lc++` on macOS, `-lstdc++` on Linux and Windows), so no flag is needed.

---

## Lambdas and Closures

Eskiu supports anonymous functions (lambdas) as first-class values. The syntax
mirrors a regular function declaration without a name.

### Function types

A function type is written `fn(T,...)->R`. A variable of that type holds a function value: a named function, a lambda or a closure:

```eskiu
let f: fn(int)->int;
let g: fn(int, int)->bool;
```

`fn` names a *type* only. It is not how you define a function (Eskiu has no `fn name(...)` form): functions are defined C-style, return type first, as in `int add(int a, int b) { ... }`.

### Writing a lambda

```eskiu
import <io>;

int main() {
    let double_it: fn(int)->int = int(int x) { return x * 2; };
    printf("%d\n", double_it(5));   // 10
    return 0;
}
```

### Passing lambdas as arguments

```eskiu
import <io>;

int apply(fn(int)->int f, int x) {
    return f(x);
}

int main() {
    let square: fn(int)->int = int(int n) { return n * n; };
    printf("%d\n", apply(square, 6));        // 36
    printf("%d\n", apply(int(int n) { return n + 1; }, 9));  // 10
    return 0;
}
```

### Closures: capturing from the enclosing scope

A lambda can reference variables declared in the surrounding scope. Those variables are captured by value at the point the lambda is created. The lambda holds its own copy, so it may not assign one (`x = 1`, `x++` inside the body is a compile error) or call a method on it that takes a plain `*T self` (only a `const T* self` method); to share state, write through a pointer or use a global or a `static` local.

```eskiu
import <io>;

int main() {
    int base = 10;
    let add: fn(int)->int = int(int x) { return x + base; };
    printf("%d\n", add(5));   // 15
    printf("%d\n", add(7));   // 17
    return 0;
}
```

Closures can be passed to higher-order functions exactly like plain lambdas: the `fn(T)->R` type is the same in both cases.

```eskiu
import <io>;

int apply(fn(int)->int f, int x) { return f(x); }

int main() {
    int offset = 100;
    let shift: fn(int)->int = int(int x) { return x + offset; };
    printf("%d\n", apply(shift, 5));   // 105
    return 0;
}
```

A function value is a pair of pointers, `{fn_ptr, env_ptr}`. A lambda that captures nothing has a null `env_ptr` and works like a C function pointer.

### Trailing blocks

When a function's last parameter is a `fn()->void`, a call statement can pass that
argument as a block after the parentheses. The block is a lambda like any other:

```eskiu
import <io>;

void repeat(int n, fn()->void body) {
    for (i in 0..n) { body(); }
}

int main() {
    repeat(2) {
        printf("hi\n");
    }
    return 0;
}
```

A closure that is kept after the call (stored in a global, returned, handed to another
thread) needs its parameter marked `escaping`; [patterns.md](patterns.md#a-closure-that-outlives-the-call)
shows how.

---

## Threads

`thread_create` and `thread_join` are language keywords. Pass any `fn()->void` value, including a closure, to spawn a thread.

### Basic usage

```eskiu
import <io>;

int main() {
    *void t = thread_create(void() { printf("hello from thread\n"); });
    thread_join(t);
    return 0;
}
```

### Capturing outer state

```eskiu
import <io>;

int main() {
    int id = 42;
    let worker: fn()->void = void() { printf("thread id = %d\n", id); };
    *void t = thread_create(worker);
    thread_join(t);
    return 0;
}
```

A closure value's fat pointer maps directly to pthread's `(start_routine, arg)` pair. A lambda written in the call goes through a small trampoline that frees its environment when the thread ends. The driver links pthread by itself where the platform needs it:

```bash
eskiuc threads.esk -o threads
./threads
```

---

## Async and await

An `async` function can suspend at an `await` and resume later, without holding a thread
while it waits. Calling one returns a `*Future<T>` at once; `await` inside another async
function waits for that future and gives its value. An event loop (`<eventloop>`) resumes
the suspended functions when what they wait for is ready: a timer, a socket, another
future.

```eskiu
import <future>;
import <eventloop>;
import <timer>;
import <io>;

async int twice(*EventLoop lp, int x) {
    await timer_after(lp, 10);           // suspend for 10 ms
    return x * 2;
}

async int sum_twice(*EventLoop lp) {
    int a = await twice(lp, 20);
    int b = await twice(lp, 1);
    return a + b;
}

int main() {
    *EventLoop lp = el_new(16);
    *Future<int> f = sum_twice(lp);      // runs until its first await
    if (Future_poll<int>(f, void() { EventLoop_stop(lp); }) == 0) {
        EventLoop_run(lp);               // run until the future completes
    }
    printf("%d\n", f.value);             // 42
    Future_free_polled<int>(f);
    EventLoop_free(lp);
    return 0;
}
```

`main` is not async, so it cannot `await`: it registers a callback with `Future_poll`
(which returns 1 when the future is already done) and runs the loop until the callback
stops it. Every task on one event loop runs on one thread, and a task only gives way to
another at an `await`. `<net_async>` has socket reads, writes and accepts as futures,
`<http_async>` an HTTP server built on them, and `<future>` the combinators `spawn`,
`select2` and `join2`. See [spec §6.8](spec.md#68-async-functions-and-await) for the rules.

---

## Multi-file Projects

Eskiu has two import forms:

```eskiu
import <result>;      // stdlib module, resolved by the compiler
import "utils.esk";   // local file, relative to the current file
```

`import <name>` looks up the module in the Eskiu installation's stdlib directory. No path required. `import "path"` is relative to the importing file.

Each file is parsed only once regardless of how many times it is imported.

### Example layout

```
project/
  main.esk
  utils.esk
```

`utils.esk`:

```eskiu
import <io>;

void greet(string name) {
    printf("Hello, %s!\n", name);
}

int clamp(int val, int lo, int hi) {
    if (val < lo) { return lo; }
    if (val > hi) { return hi; }
    return val;
}
```

`main.esk`:

```eskiu
import "utils.esk";

int main() {
    greet("Eskiu");
    int v = clamp(150, 0, 100);
    return 0;
}
```

Compile the entry point only; the compiler follows imports automatically:

```bash
eskiuc main.esk -o main
./main
```

### Using stdlib modules

Import a standard library module by its name in angle brackets:

```eskiu
import <result>;
import <io>;
import <math>;
```

The modules cover collections and strings (`<list>`, `<map>`, `<string>`, `<bytes>`),
files, processes and the environment (`<fs>`, `<path>`, `<process>`, `<env>`), data
formats (`<json>`, `<csv>`, `<base64>`, `<hash>`), networking (`<net>`, `<dns>`, `<http>`,
`<fetch>`, `<http2>`), threads and async (`<threading>`, `<atomic>`, `<future>`,
`<eventloop>`), allocators (`<alloc>`) and the C library (`<libc>`). The
[spec, §14](spec.md#14-stdlib) lists every module and function.

Modules that need a system library link it themselves (`<math>` adds `-lm` on Linux
through `#pragma link("m")`), so a program using them builds with no `-l` flag.

---

## The Standard Library at Work

A few of the modules. See the [language spec §14](spec.md#14-stdlib) for the full reference.

**`<alloc>`: allocators over a caller buffer.** `alloc_with(&a, T, n)` carves a
typed `*T` out of any struct that exposes a `_alloc` method. Bump is the
simplest: individual frees are no-ops; one `free` of the backing buffer releases
everything.

```eskiu
import <mem>;
import <alloc>;
import <io>;

int main() {
    *uint8 backing = alloc<uint8>(4096);
    let a: Bump;  Bump_init(&a, backing, 4096);
    *int xs = alloc_with(&a, int, 16);     // 16 ints from the slab, no per-object malloc
    xs[0] = 7;  xs[15] = 9;
    printf("%d %d\n", xs[0], xs[15]);
    free(backing);                          // frees xs too
    return 0;
}
```

**`<json>`: build and parse.** The builder inserts separators automatically;
`json_parse` returns a `*JsonValue` tree.

```eskiu
import <json>;
import <io>;

int main() {
    let j: Json;  Json_init(&j);
    Json_obj_begin(&j);
        Json_key(&j, "year");  Json_int(&j, 2026);
    Json_obj_end(&j);
    printf("%s\n", Json_cstr(&j));                 // {"year":2026}

    *JsonValue v = json_parse(Json_cstr(&j));
    printf("year=%lld\n", JsonValue_as_int(JsonValue_get(v, "year")));
    JsonValue_free(v);  Json_free(&j);
    return 0;
}
```

**`<http>`: a concurrent server in a few lines.** The handler fills the
response; `http_serve` runs a pool of worker threads over `<net>` + `<threading>`.

```eskiu
import <http>;

void handle(*HttpRequest req, *HttpResponse res) {
    HttpResponse_header(res, "Content-Type", "text/plain");
    HttpResponse_set_body(res, "Hello from Eskiu\n");
}

int main() { http_serve(8080, 4, handle); return 0; }   // 4 worker threads
```

### Fetching a URL

`<fetch>` is an HTTP/1.1 client. `fetch(url, &r)` does a GET and returns 0 once a
response arrived (any status), or a negative error code; `fetch_last_error()` says
what went wrong. Free the response with `Response_free` either way.

```eskiu
import <fetch>;
import <io>;

int main() {
    let r: Response;
    defer Response_free(&r);
    if (fetch("https://api.github.com/repos/llvm/llvm-project", &r) != 0) {
        printf("error: %s\n", fetch_last_error());
        return 1;
    }
    printf("HTTP %d, %lld bytes\n", r.status, r.body.len);
    *JsonValue repo = Response_json(&r);            // null if the body is not JSON
    if (repo != null) {
        printf("stars: %lld\n", JsonValue_as_int(JsonValue_get(repo, "stargazers_count")));
        JsonValue_free(repo);
    }
    return 0;
}
```

For a POST, headers or a timeout, fill a `FetchOptions` and call `fetch_with`:

```eskiu
let o: FetchOptions;  FetchOptions_init(&o);
defer FetchOptions_free(&o);
FetchOptions_method(&o, "POST");
FetchOptions_header(&o, "Authorization", "Bearer abc");
FetchOptions_body_text(&o, "{\"name\":\"eskiu\"}");
o.timeout_ms = 5000;
int rc = fetch_with("https://example.com/api/items", &o, &r);
```

Redirects are followed (up to 10). HTTPS loads OpenSSL (libssl 3, 4 or 1.1) the first
time it is needed, so a program that only fetches `http://` URLs runs without it; on
macOS install it with `brew install openssl@3`, on Debian or Ubuntu it is the `libssl3`
package (usually present already).

### WebSockets

`<websocket>` keeps a connection open and sends messages both ways. `ws_connect` opens a
`ws://` or `wss://` URL, and `WebSocket_receive` waits for the next message: 1 with one, 0
once the connection was closed, or a negative error code.

```eskiu
import <websocket>;
import <io>;

int main() {
    let ws: WebSocket;
    defer WebSocket_free(&ws);
    if (ws_connect("wss://example.com/live", &ws) != 0) {
        printf("error: %s\n", fetch_last_error());
        return 1;
    }
    WebSocket_send_text(&ws, "hello");
    let m: WsMessage;  WsMessage_init(&m);
    defer WsMessage_free(&m);
    while (WebSocket_receive(&ws, &m, 0) == 1) {
        printf("%s\n", WsMessage_text(&m));
    }
    printf("closed: %d %s\n", ws.close_code, ws.close_reason.cstr());
    return 0;
}
```

The third argument of `WebSocket_receive` is a limit in milliseconds (0 for none); a wait that
times out leaves the connection open. `ws_connect_with` takes a `FetchOptions` for headers,
certificates and limits, `WebSocket_close(&ws, WS_CLOSE_NORMAL, "")` ends the connection
politely, and `ws_connect_async`, `WebSocket_receive_async` and `WebSocket_send_async` do the
same over an event loop. A server answers an upgrade request with `ws_accept`.

### Scripting

With `eskiuc run` and a `#!/usr/bin/env -S eskiuc run` line (see
[Run it like a script](#run-it-like-a-script)), the modules above cover what small
tools usually need: `<fs>` for files and directories, `<process>` to run commands,
`<fetch>` for HTTP, `<json>`, `<csv>`, `<dotenv>` and `<hash>` for data, `<args>`,
`<term>` and `<log>` for the command line, and `<time>` for dates. This script
counts the lines of each `.esk` file under a directory, largest first:

```eskiu
#!/usr/bin/env -S eskiuc run
import <args>;
import <fs>;
import <sort>;

struct Count { String path; int lines; }

int main(int argc, *string argv) {
    let p: ArgParser;
    ArgParser_init(&p, "count_lines", "Count the lines of the .esk files under DIR.");
    ArgParser_argument(&p, "dir", "where to look", ARGS_REQUIRED);
    ArgParser_parse_or_exit(&p, argc, argv);

    let pattern: String;  pattern.from(ArgParser_get(&p, "dir"));
    pattern.append("/**/*.esk");
    let files: List<String>;  List_init<String>(&files, 16);
    fs_glob(pattern.cstr(), &files);

    let counts: List<Count>;  List_init<Count>(&counts, 16);
    let lines: List<String>;  List_init<String>(&lines, 64);
    for (i in 0..files.size) {
        if (fs_read_lines(files.data[i].cstr(), &lines) == 0) {
            counts.push(Count { path: files.data[i], lines: lines.size });
        }
        fs_list_free(&lines);
        List_init<String>(&lines, 64);
    }
    counts.sort_by(int(*Count a, *Count b) { return b.lines - a.lines; });
    for (i in 0..counts.size) { printf("%6d  %s\n", counts.data[i].lines, counts.data[i].path.cstr()); }
    return 0;
}
```

`examples/scripts/` has two longer ones: `repo_stats.esk` (the GitHub API through
`<fetch>`, a colored summary or JSON) and `organize.esk` (sorting a directory's files
into folders, with duplicates found by SHA-256 and a CSV report). Chapter 25 of
[The Book of Eskiu](https://eskiu-lang.org/the-book-of-eskiu.html#chapter-25) walks
through every module with a runnable example.

---

## Packages

A package is a directory with an `eskiu.toml` manifest. `eskiuc new` creates one:

```bash
eskiuc new myapp
cd myapp
eskiuc run
```

```
myapp/
  eskiu.toml
  src/main.esk
  .gitignore
```

The manifest names the package and lists its dependencies:

```toml
[package]
name = "myapp"
version = "0.1.0"
main = "src/main.esk"      # optional, this is the default

[deps]
jsonx = { git = "https://github.com/x/jsonx", rev = "v1.2.0" }   # a tag, branch or commit
util  = { path = "../util" }
```

`eskiuc add` edits the manifest for you and fetches the dependency:

```bash
eskiuc add jsonx --git https://github.com/x/jsonx --rev v1.2.0
eskiuc add util --path ../util
```

A git dependency is cloned with the `git` command into `~/.eskiu/pkgs/NAME/COMMIT`
(`$ESKIU_HOME/pkgs` when `ESKIU_HOME` is set). Without `--rev` it follows the remote's
default branch. A path dependency is used where it is. A dependency is a directory of
`.esk` files; when it has its own `eskiu.toml`, its dependencies are fetched too.

A `rev` that is a version tag (`v0.8.1`) is a minimum. When two packages ask for different
versions of the same dependency, the build uses the highest one asked for, and says so when it is
higher than the one in your `eskiu.toml`. Two major versions are an error that names both
packages. Any other `rev` (a branch, a commit) is exact, and two different ones are an error. A
`path` dependency of your own package stands for every request for it, which is how to try a
local checkout of a library.

```bash
eskiuc add yaml          # the latest version, from the package index
eskiuc deps              # the tree, with the version used of each package
eskiuc update            # move eskiu.toml to the latest compatible releases
eskiuc remove yaml
```

`eskiu = "0.19"` in `[package]` states the oldest compiler that can build the package; an older
one says so and stops. Compilers before 0.19 do not know the key.

The resolved commits go to `eskiu.lock`, which you commit next to `eskiu.toml`. Later
builds use the locked commits and run no git command when the checkouts are already
there. `eskiuc fetch` resolves every rev again and updates the lock.

Import a module of a dependency by the package name and the module's file name:

```eskiu
import <jsonx/parse>;   // parse.esk, or src/parse.esk, in the jsonx package
import <util>;          // util.esk, src/util.esk or lib.esk in the util package
import <myapp/helper>;  // the package's own src/helper.esk
```

A stdlib module keeps its name: `import <io>;` is always the stdlib one. An import that
names neither a stdlib module nor a package in the lock is an error:
`unknown package 'x' (not in eskiu.toml)`.

A package can also ship prebuilt C libraries and web assets; see
[commands.md](commands.md#native-libraries). The
[eskiu-packages](https://github.com/eskiu-packages) organization publishes packages that are
added this way: [gpu](https://github.com/eskiu-packages/gpu) (WebGPU compute, 3D and machine learning),
[onnx](https://github.com/eskiu-packages/onnx), [tflite](https://github.com/eskiu-packages/tflite),
[compress](https://github.com/eskiu-packages/compress), [audio](https://github.com/eskiu-packages/audio),
[font](https://github.com/eskiu-packages/font), [nds](https://github.com/eskiu-packages/nds) and
[quickjs](https://github.com/eskiu-packages/quickjs) (JavaScript inside an Eskiu program).

The package commands:

```bash
eskiuc build                    # compile src/main.esk to build/NAME
eskiuc run [args]               # build, then run with args
eskiuc test                     # compile and run every tests/*.esk; a test passes when it exits with 0
eskiuc fetch                    # resolve the dependencies again and rewrite eskiu.lock
```

Their flags, and how tests are selected and reported, are in
[commands.md](commands.md#package-commands).

`eskiuc run file.esk` still compiles and runs that one file, inside a package or not, and
compiling any file of a package (`eskiuc src/tool.esk -o tool`) resolves package imports
from the lock. When `eskiu.toml` names a dependency the lock does not have as written (you
switched it to a local `path`, or to another rev), that compile resolves the dependencies
again and rewrites the lock first, as `eskiuc build` does. The self-hosted `eskiuc-esk`
reads the lock as it is; the package commands themselves are in the C++ `eskiuc` only.

---

## Calling C, and Being Called from C

### extern for C interop

`extern` declares a function that lives in a C library. The compiler emits an
LLVM `declare` and the linker resolves it:

```eskiu
extern int printf(string fmt, ...);
extern int puts(string s);
extern double sqrt(double x);
```

The `...` marks a variadic function, required for `printf`, `scanf`, etc.

The standard library already declares the common C functions, so most programs
import them instead: `<io>` has `printf`, `puts` and the rest of C stdio, `<mem>` the
memory and string functions (`memcpy`, `strlen`, `strcmp`, `strstr`, ...), `<math>`
the libm ones (`sqrt`, `pow`, ...) and `<process>` `process_exit`. Declare an `extern`
yourself for anything else.

`extern` also declares a **global variable** defined in another translation unit.
Drop the parentheses and end with a semicolon; the variable resolves at link time,
so Eskiu can read and write state shared with a C library:

```eskiu
extern int   opterr;       // libc's getopt flag; read and assign it like any variable
extern float g_volume;     // a global defined in your own C code

void quiet_getopt() {
    opterr = 0;
}
```

### Calling Eskiu from C

`export` before a function definition makes it a C entry point under its own name, with
the target's C calling convention (structs by value included). `--emit-header` writes
the C declarations, and an `.a` output builds a static library:

```eskiu
// geom.esk
export int sum_ints(*int xs, int n) {
    int s = 0;
    for (i in 0..n) { s += xs[i]; }
    return s;
}
```

```bash
eskiuc geom.esk --emit-header geom.h    # int32_t sum_ints(int32_t* xs, int32_t n);
eskiuc geom.esk -o libgeom.a
cc main.c -L. -lgeom -o prog
```

A `.so`, `.dylib` or `.dll` output with `export` functions offers only those; the rest of
the program stays hidden. See spec §6.1.4.

---

## Low-Level Code

`volatile`, inline assembly and freestanding builds are for bare-metal and kernel code, though `volatile` and `asm` work in any program.

### volatile

Mark a pointer variable `volatile` to prevent the compiler from optimizing away loads and stores through it. This is essential for memory-mapped I/O (MMIO) registers:

```eskiu
volatile let uart: *uint8 = (*uint8) 0x3F8;

// Both the read and the write are always emitted, never cached or removed
uint8 status = *uart;
*uart = 'A';
```

Without `volatile`, the compiler may eliminate or reorder accesses to addresses it considers side-effect-free.

### Inline assembly: simple form

```eskiu
asm("cli");   // disable interrupts
asm("sti");   // enable interrupts
asm("nop");
```

The string is passed verbatim to the assembler. Use this form for instructions that take no operands.

### Inline assembly: extended form

The extended form passes values in and out of the asm template. Its layout and constraints follow GCC:

```eskiu
// Write a byte to an x86 I/O port
void outb(uint8 val, uint16 port) {
    asm("outb ${0:b}, $1" :: "a"(val), "Nd"(port) : "memory");
}

// Add two registers on x86-64 and read the result back
int64 add(int64 a, int64 b) {
    int64 acc = a;
    asm("addq $1, $0" : "+r"(acc) : "r"(b));
    return acc;
}
```

Syntax: `asm("template" : outputs : inputs : clobbers);` (empty sections may be left blank, as in `::`).

- Operands are `"constraint"(expression)` pairs, referenced in the template as `$0`, `$1`, ... (outputs first, then inputs).
- An output constraint starts with `=` (written) or `+` (read and written), and its operand must be a writable variable, field, element or dereference.
- `"memory"` in the clobber list acts as a compiler barrier.
- Common constraints: `"r"` → any register, `"m"` → memory, `"i"` → an immediate. On x86 the GCC register letters `"a"`, `"b"`, `"c"`, `"d"`, `"S"` and `"D"` pick one register (al/ax/eax/rax by width for `"a"`), and `"Nd"` is an 8-bit immediate or dx. LLVM's explicit form, a register in braces such as `"{ax}"` or `"N{dx}"`, works too; the GCC letters are translated to it.

See spec §15 for the full rules.

### Freestanding mode

When targeting bare metal or a kernel, pass `--freestanding` to the compiler. This makes `<mem>`'s `alloc<T>` and `free` call user-provided `esk_alloc` / `esk_free` symbols instead of libc `calloc` / `free`:

```bash
eskiuc kernel.esk --target x86_64-pc-linux-gnu --freestanding -o kernel.o
```

You must provide `esk_alloc` and `esk_free` in your own source or a C shim:

```eskiu
// kernel_alloc.esk, linked together with kernel.esk
*void esk_alloc(int64 nbytes) { return bump_alloc(nbytes); }   // must return zeroed memory
void  esk_free(*void ptr)  { bump_free(ptr); }
```

---

## Safe Mode

Pass `--safe` to insert run-time safety checks. A failed check prints one line to stderr
with the file, line and column of the operation, then aborts the program:

```bash
eskiuc app.esk --safe -o app
./app
# app.esk:12:20: index 7 out of bounds for length 4
```

```eskiu
int[5] a = {1, 2, 3, 4, 5};
int[] s = a[1..4];               // length 3
int x = s[9];                    // under --safe: "index 9 out of bounds for length 3"; without it: reads garbage (as in C)
```

The program's buffered standard output is flushed first, then it calls `abort()`, so it
ends with SIGABRT (exit status 134 in a POSIX shell, 3 on Windows). A `--freestanding`
build has no C library to print with: a failed check executes a trap instruction instead
(SIGTRAP or SIGILL), with no message.

`--safe=LIST` turns on only some of the checks: `--safe=bounds`, `--safe=overflow,null`.

| Check | Catches | Message | Does not catch |
|---|---|---|---|
| `bounds` | An index into a fixed array `T[N]` or a slice `T[]` outside `0..len-1`; a slice `x[lo..hi]` that is not `0 <= lo <= hi <= len` | `index 7 out of bounds for length 4`, `slice [2..9] out of bounds for length 5` | Indexing a raw pointer `*T` or a `string` (no length is known; slicing one checks only `lo <= hi`), memory reached through a dangling or freed pointer |
| `overflow` | A signed `+`, `-` or `*` (and `+=`, `-=`, `*=`) on a 32- or 64-bit integer (`int`, `int64`) that overflows | `integer overflow in '+'` | Unsigned arithmetic and `int8`/`int16` arithmetic (they wrap by definition), `++`/`--`, unary `-`, shifts, conversions |
| `null` | Dereferencing a null pointer: `*p`, `p.f`, `p[i]` | `null pointer dereference` | A pointer that is not null but invalid (freed, dangling, out of its allocation), a null pointer handed to a C function |

A zero divisor in `/` or `%` is not a `--safe` check: it stops the program in every build
(with a trap, see the spec's arithmetic rules).

**Cost.** On the path where the check passes, each check is a compare and a branch; the
code that prints the report is one shared function per object file, called only on
failure. The checks still cost something: they run on every access, and a bounds check
in an inner loop can keep the optimizer from vectorizing it, so array-heavy hot loops slow
down noticeably while code dominated by calls and I/O barely changes. They are **off by
default**, so a build without `--safe` carries no overhead.

### The development profile: `--dev`

`--dev` is the profile to develop and test with: every `--safe` check and the `-Wall`
lints, at the default `-O0`. An explicit `--safe=LIST` picks the checks instead, and an
explicit `-O2` keeps the checks on in an optimized build. Add `-g` to run it in a debugger.

```bash
eskiuc app.esk --dev -o app      # while developing
eskiuc app.esk -O2 -o app        # release: no checks, no lints
```

In a package, `eskiuc build --dev` and `eskiuc test --dev` build with it (other flags go
to the compiler as well), and `eskiuc run --dev [-- ARGS]` builds the program with it and
runs it.

The sanitizers are not part of `--dev`. `--asan` (AddressSanitizer) finds what `--safe`
cannot, such as a use after free or an overflow through a raw pointer, but it needs its
runtime library on the target and makes a program use about twice the time and memory;
reach for it when chasing memory corruption. `--ubsan` is LLVM's trapping bounds check,
which mostly overlaps the `bounds` check and reports nothing. With `-g`, an AddressSanitizer
report names the function, file and line of each address.

For production, build without `--dev` (usually with `-O2`). A program that would rather
stop with a message than run on with corrupted memory can ship with `--safe` (or only
`--safe=bounds`) and pay for the checks.

### Debugging and profiling: `-g`

`-g` adds debug information: functions, source lines, parameters, variables and their types.
Debuggers for C read it, since a program is ordinary machine code with C names.

```bash
eskiuc app.esk -g -o app
lldb ./app                       # or: gdb ./app
```

```
(lldb) b app.esk:12
(lldb) run
(lldb) bt
(lldb) frame variable
(lldb) p list.data[0]
```

- A breakpoint takes a file and line, or a function name. A method is `Type_method`, and an
  instance of a generic function has the type in its name, such as `max_int`.
- A slice shows as `data` and `len`, a closure as `code` and `env`, and an enum with a payload
  as a `tag` and one member per variant. Only the member the tag names is meaningful.
- Expressions typed in the debugger are C: write `p->x` and `list.data[0]`.
- In an `async` function the parameters and locals are fields of `*__fr`: `frame variable *__fr`.
- Without `-O` every variable can be read. With `-O2` some are gone and the steps jump, but
  the backtraces and the line numbers stay useful.

On macOS the compiler runs `dsymutil`, which writes `app.dSYM` next to the program. A target
with the MSVC ABI gets CodeView instead of DWARF. `-g` changes no code and works with
`--dev`, `--safe` and `--asan`. The EIR back end does not support it.

To profile, build with `-O2 -g`, so that the profiler sees the program you ship and can name
its lines:

```bash
eskiuc app.esk -O2 -g -o app
perf record --call-graph dwarf ./app && perf report                  # Linux
xcrun xctrace record --template "Time Profiler" --launch -- ./app    # macOS
```

---

## Tools

- `eskiuc fmt file.esk` formats a file in place, and `eskiuc fmt --check` reports files
  that would change.
- In a package, `eskiuc test` builds and runs every `tests/*.esk`, several at a time.
- `eskiuc hello.esk --test-codegen` prints the LLVM IR the compiler generates. At the
  default `-O0`, each local variable is a stack slot (`alloca`); add `-O2` to see the
  optimized IR. `--test-lexer`, `--test-parser` and `--test-typechecker` stop after the
  earlier phases.
- The VS Code extension and a language server for other editors give errors as you type,
  completion, go to definition, references and rename.

[commands.md](commands.md) covers all of these, with the package commands, the object
cache and the editor setup.

---

## What's Next

- [spec.md](spec.md): the full language reference and the standard library.
- [patterns.md](patterns.md): captures, pointer lifetimes, ownership and the C boundary,
  with the mistakes the compiler catches.
- [commands.md](commands.md): `eskiuc run`, packages, tests and editors.
- [The Book of Eskiu](https://eskiu-lang.org/the-book-of-eskiu.html): a longer guide.
- `examples/` in the repository: small programs, from hello world to an HTTP/2 server.
