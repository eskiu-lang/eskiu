// The state of `-g` while a module is generated; internal to codegen_debug.cpp and the
// destructor of CodeGen (codegen.h holds it by shared_ptr).
#pragma once
#include "codegen.h"
#include "llvm/IR/DIBuilder.h"

struct CodeGen::DebugState {
    explicit DebugState(llvm::Module& m) : dib(m) {}
    llvm::DIBuilder dib;
    llvm::DICompileUnit* unit = nullptr;
    std::string directory;
    std::map<std::string, llvm::DIFile*> files;
    std::map<std::string, llvm::DIType*> types;
    // Innermost last; empty outside a function body.
    std::vector<llvm::DIScope*> scopes;
};
