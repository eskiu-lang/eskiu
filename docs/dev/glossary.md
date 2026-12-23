# Compiler Glossary

Terms for the internals of the Eskiu compiler: its passes, AST nodes and the LLVM concepts the code generator uses. The terms of the language itself are in the [language glossary](../lang/glossary.md).

## A

**Abstract Syntax Tree (AST)**
Tree-structured representation of a program's syntactic form after parsing. Each node corresponds to a language construct such as a function declaration, binary expression, or loop. The type checker and code generator both traverse the AST using the visitor pattern. See also: ASTVisitor, parser.

**alloca**
LLVM IR instruction that allocates space on the stack frame of the current function and returns a pointer to it. Every local variable in Eskiu compiles to an `alloca` in the function's entry block, followed by `store`/`load` instructions. Stack allocations are automatically reclaimed when the function returns.

**ASTVisitor**
Abstract base class that defines a `visit` method for each AST node type. Concrete subclasses (e.g., `TypeChecker`, `CodeGen`) implement these methods to traverse the tree without embedding logic inside the node classes themselves. See also: visitor pattern.

## B

**basic block**
Maximal sequence of LLVM IR instructions with no branches except at the end. Every function body is a graph of basic blocks. Control-flow constructs (if, while, for) cause the code generator to create new basic blocks and wire them with branch instructions. See also: IRBuilder.

**BlockItem**
Union type used internally in the parser and AST to represent a single item inside a block statement: either a declaration (VarDecl, StructDecl) or an executable statement. Storing both as `BlockItem` allows the parser to handle declaration-in-block uniformly. See also: BlockStmt, declaration, statement.

**BlockStmt**
AST node representing a `{ ... }` block. Contains an ordered list of `BlockItem` entries and introduces a new nested scope. Functions, if-branches, loops, and standalone braces all produce a `BlockStmt`. See also: scope, BlockItem.

**bootstrap fixpoint**
The point at which a self-hosted compiler reproduces its own output. Eskiu's bootstrap builds the Eskiu-written compiler three times: the C++ `eskiuc` builds it (cc0), cc0 builds it (cc1), and cc1 builds it (cc2). cc1 and cc2 emit byte-identical IR for the compiler's own source, which proves the self-hosted compiler is a fixpoint. See also: self-hosting.

## C

**codegen**
Short form of "code generation." Refers to the code-generation pass of the Eskiu compiler, implemented across `codegen/codegen_*.cpp` (split by topic), which walks the AST and emits LLVM IR instructions via `IRBuilder`. Also used informally to describe any pass that produces output code. See also: IRBuilder, LLVM IR.

## E

**ExternDecl**
AST node representing a declaration of a function whose implementation lives in an external C library. Syntax: `extern int printf(string fmt, ...);`. The type checker records the function signature; the code generator emits an LLVM `declare` instruction so the linker can resolve it. A struct passed or returned by value follows the target's C calling convention, and a parameter of fn type is a C function pointer (the call passes a top-level function by name or `null`). See also: variadic, declaration.

## F

**FunctionDecl**
AST node representing a function definition, including its name, parameter list, return type, and body (`BlockStmt`). During type checking, parameters are pushed into a new scope and the body is validated against the declared return type. During code generation, a new LLVM `Function` object is created and populated. See also: declaration, scope.

**fuzzer / differential oracle**
A generative test harness (`tests/fuzz/eskiu_fuzz.py`) that synthesizes random valid Eskiu programs and compiles each at `-O0` and `-O2`, then compares their output. A mismatch is a differential failure: it catches miscompiles that pass the LLVM verifier yet behave differently across optimization levels. See also: codegen, LLVM IR.

## G

**GEP (getelementptr)**
LLVM IR instruction that computes the address of a sub-element of an aggregate type (array or struct) without loading data. Used by the Eskiu code generator to access struct fields and array elements. GEP does pointer arithmetic at the IR level and produces a typed pointer to the target element.

## I

**IRBuilder**
LLVM C++ API class (`llvm::IRBuilder<>`) that provides a cursor-based interface for inserting IR instructions into a basic block. Eskiu's code generator holds a single `IRBuilder` instance and repositions it as it enters new blocks. See also: basic block, codegen.

## L

**lexer**
The first phase of the Eskiu compiler, implemented in `lexer/`. Reads the raw source text character by character and produces a flat sequence of tokens annotated with type, value, line, and column. The lexer handles whitespace, comments, string literals, numeric literals, keywords, and punctuation. See also: token, TokenType, parser.

**LLVM module**
The top-level LLVM IR container (`llvm::Module`) that holds all function definitions, global variables, and external declarations produced for a single compilation unit. The code generator creates one module per compilation: all input files and their imports are merged into one program first. The module is printed as LLVM IR text when `--test-codegen` is passed.

## O

**opaque pointer**
LLVM pointer type in LLVM 15+ (`ptr`) that carries no element-type information; replaced typed pointers (`i32*`, `i8*`, etc.). Eskiu targets opaque-pointer mode and uses GEP with explicit type hints to navigate aggregate structures. See also: GEP, pointer type.

## P

**parser**
The phase of the Eskiu compiler after the lexer, implemented in `parser/`. Consumes the token stream produced by the lexer and builds the AST using recursive descent. Handles declarations, statements, and expressions with explicit precedence climbing. See also: recursive descent, AST, precedence.

**phase**
A stage of the compiler pipeline: preprocessing and lexing, parsing, type checking, the async transform, and code generation. Each phase is a separate pass over the program (see `docs/dev/architecture.md`). See also: codegen, type checker, semantic analysis.

## R

**recursive descent**
Parsing strategy in which each grammar rule is implemented as a mutually recursive function. Eskiu's parser is a hand-written recursive-descent parser; `parseDeclaration`, `parseStatement`, and `parseExpression` call each other according to the grammar's structure. See also: parser.

## S

**self-hosting**
A compiler written in the language it compiles. The whole Eskiu compiler (lexer, preprocessor, parser, type checker, and code generator) is reimplemented in Eskiu under `selfhost/`, validated for parity against the production C++ `eskiuc` and against itself through a 3-stage bootstrap fixpoint. The code generator is feature-complete against the C++ corpus. See also: bootstrap fixpoint, codegen.

**semantic analysis**
The compiler phase that validates program meaning beyond syntactic correctness. In Eskiu this is the type checker: it verifies type compatibility, resolves identifiers, checks struct-field existence, validates function call arities and types, and enforces return-type consistency. See also: type checker, scope.

**sret (structure return)**
The calling convention for returning a struct too large to fit in registers: the caller passes a hidden pointer to a result slot, the LLVM function itself returns `void`, and the body writes the result through that pointer. The code generator applies sret automatically to large aggregate return types. See also: codegen, struct.

**StructDecl**
AST node representing a struct type definition, including the struct's name, its field list (name + type pairs), and any method declarations. Registered in the struct registry during semantic analysis so that `MemberExpr` nodes can look up field types. See also: struct, declaration.

**symbol table**
A data structure mapping identifier names to their resolved types and declarations within a scope. Eskiu's type checker maintains a stack of symbol-table frames, pushing a new frame on block entry and popping it on block exit. Used to resolve variable references and detect undeclared identifiers. See also: scope, identifier.

## T

**token**
The smallest meaningful unit produced by the lexer. Each token carries a `TokenType`, its raw lexeme string, and a source location (line, column). Examples: keyword `int`, identifier `result`, punctuation `{`, integer literal `42`, string literal `"hello"`. See also: TokenType, lexer.

**TokenType**
Enumeration of all token categories recognized by the Eskiu lexer. Includes keywords (`INT`, `RETURN`, `IF`, `WHILE`, ...), literals (`INT_LIT`, `FLOAT_LIT`, `STRING_LIT`, `CHAR_LIT`), identifiers (`IDENT`), operators, punctuation, and `EOF_TOKEN`. Used in the parser's `check()`, `match()` and `consume()` helpers to drive grammar rules. See also: token, lexer.

**type checker**
The compiler component that traverses the AST, infers or verifies the type of every expression, validates declarations, and reports semantic errors. It maintains the symbol table and struct registry. The implementation is split by topic across `sema/type_checker*.cpp` and `sema/typecheck_*.cpp`, and it operates over a structured `ty::Type` IR (`sema/type.{h,cpp}`); the type checker is the single resolver via type unification. See also: semantic analysis, type inference, symbol table, ty::Type IR, type unification.

**type normalization**
The process of canonicalizing type names to a single internal representation before comparison or storage. In Eskiu the type checker's `normalizeType` expands type aliases to their targets, tags struct and interface names (`Point` becomes `struct:Point`), instantiates and mangles generic types (`Result<int,string>` becomes `struct:Result_int_string`), and treats `*T` and `T*` as the same pointer type, so the type checker and code generator operate on a consistent set of type descriptors. See also: type checker, pointer type.

**type unification**
The process of reconciling two `ty::Type` values into a single consistent type: for example matching a call argument against a parameter, or inferring a generic type parameter from the types supplied at a call site. Unification makes the type checker the single authority on type resolution, so code generation no longer re-derives types from name strings. See also: ty::Type IR, type checker, type inference.

**`ty::Type` IR**
The compiler's structured, in-memory representation of types (`sema/type.{h,cpp}`), replacing earlier reliance on raw type-name strings. Each `ty::Type` describes a type by kind (primitive, pointer, struct, interface, generic instantiation, function, and so on) and its components, so the type checker compares and resolves types by structure rather than by string matching. The type checker, working over it, is the single type resolver. See also: type checker, type unification, type normalization.

## V

**VarDecl**
AST node representing the declaration of a local or global variable. Stores the variable's name, declared type (may be inferred), and optional initializer expression. The type checker validates that the initializer type matches the declared type; the code generator emits an `alloca` and an optional `store`. Supports both C-style (`int x = 5;`) and `let`-style (`let x: int = 5;`) syntax. See also: alloca, declaration, type inference.

**visitor pattern**
Object-oriented design pattern in which an external object (the visitor) defines operations on the nodes of a data structure without modifying those nodes. Eskiu's AST nodes expose an `accept(ASTVisitor*)` method; the type checker and code generator each implement `ASTVisitor` to walk the tree. This separates compiler passes from AST node definitions. See also: ASTVisitor, AST.
