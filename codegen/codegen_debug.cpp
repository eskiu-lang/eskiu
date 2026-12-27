// Debug information (`-g`): line tables, variables and types, as DWARF (CodeView for an
// MSVC target). Everything here does nothing without the flag.
//
// The location of an instruction is the innermost expression or statement being compiled
// (DbgLoc); its scope is the function's subprogram or the lexical block that pushScope
// opened. finishDebugInfo then drops the locations that ended up in a function without a
// subprogram (a thunk made in the middle of another function's body) and gives one to each
// call that lacks it, which LLVM requires.
#include "codegen_debug.h"
#include <filesystem>
#include "../ast/type_qual.h"
#include "../template_utils.h"
#include "llvm/BinaryFormat/Dwarf.h"
#include "llvm/IR/DataLayout.h"
#include "llvm/IR/InstIterator.h"
#include "llvm/IR/Instructions.h"

using DITypes = llvm::SmallVector<llvm::Metadata*, 8>;

void CodeGen::startDebugInfo(const std::string& mainFile, const llvm::Triple& triple) {
    dbg = std::make_shared<DebugState>(*module);
    std::error_code ec;
    dbg->directory = std::filesystem::current_path(ec).generic_string();
    dbg->unit = dbg->dib.createCompileUnit(llvm::DISourceLanguageName(llvm::dwarf::DW_LANG_C11),
                                           debugFileFor(mainFile),
                                           "Eskiu", optLevel > 0, "", 0);
    module->addModuleFlag(llvm::Module::Warning, "Debug Info Version", llvm::DEBUG_METADATA_VERSION);
    if (triple.isWindowsMSVCEnvironment()) module->addModuleFlag(llvm::Module::Warning, "CodeView", 1);
    else module->addModuleFlag(llvm::Module::Warning, "Dwarf Version", 4);
}

llvm::DIFile* CodeGen::debugFileFor(const std::string& path) {
    llvm::DIFile*& f = dbg->files[path];
    if (!f) f = dbg->dib.createFile(path.empty() ? "<eskiu>" : path, dbg->directory);
    return f;
}

CodeGen::DebugFunction::DebugFunction(CodeGen* c, llvm::Function* fn, const std::string& name,
                                      const std::string& file, int line)
    : cg(c->dbg ? c : nullptr) {
    if (!cg) return;
    DebugState& d = *cg->dbg;
    scopes = std::move(d.scopes);
    d.scopes.clear();
    saved = cg->builder->getCurrentDebugLocation();
    llvm::DIFile* f = cg->debugFileFor(file);
    auto* type = d.dib.createSubroutineType(d.dib.getOrCreateTypeArray({}));
    auto flags = llvm::DISubprogram::SPFlagDefinition;
    if (fn->hasLocalLinkage()) flags |= llvm::DISubprogram::SPFlagLocalToUnit;
    if (cg->optLevel) flags |= llvm::DISubprogram::SPFlagOptimized;
    auto* sp = d.dib.createFunction(f, name, fn->getName() == name ? "" : fn->getName(), f, line,
                                    type, line, llvm::DINode::FlagPrototyped, flags);
    fn->setSubprogram(sp);
    d.scopes.push_back(sp);
    // The prologue (parameters stored to their slots) has no location: a breakpoint on the
    // function stops at its first statement, with the parameters already readable.
    cg->builder->SetCurrentDebugLocation(llvm::DebugLoc());
}

CodeGen::DebugFunction::~DebugFunction() {
    if (!cg) return;
    cg->dbg->scopes = std::move(scopes);
    cg->builder->SetCurrentDebugLocation(saved);
}

CodeGen::DbgLoc::DbgLoc(CodeGen* c, const ASTNode* at)
    : cg(c->dbg && !c->dbg->scopes.empty() && at && at->line > 0 ? c : nullptr) {
    if (!cg) return;
    saved = cg->builder->getCurrentDebugLocation();
    cg->builder->SetCurrentDebugLocation(
        llvm::DILocation::get(*cg->context, at->line, at->col, cg->dbg->scopes.back()));
}

CodeGen::DbgLoc::~DbgLoc() {
    if (cg) cg->builder->SetCurrentDebugLocation(saved);
}

void CodeGen::pushDebugScope() {
    if (!dbg || dbg->scopes.empty()) return;
    llvm::DebugLoc at = builder->getCurrentDebugLocation();
    // The function's own scope, opened before its first statement, is the subprogram.
    if (!at) { dbg->scopes.push_back(dbg->scopes.back()); return; }
    llvm::DIScope* s = dbg->scopes.back();
    dbg->scopes.push_back(dbg->dib.createLexicalBlock(s, s->getFile(), at.getLine(), at.getCol()));
}

void CodeGen::popDebugScope() {
    if (dbg && dbg->scopes.size() > 1) dbg->scopes.pop_back();
}

void CodeGen::declareDebugVar(const std::string& name, const std::string& type, unsigned argNo) {
    // Of the names the compiler makes, only the frame of an async function is shown.
    if (!dbg || dbg->scopes.empty() || name.empty()) return;
    if (name.rfind("__", 0) == 0 && name.rfind("__fr", 0) != 0) return;
    auto* slot = llvm::dyn_cast_or_null<llvm::AllocaInst>(lookupSymbol(name));
    if (!slot) return;
    llvm::DIScope* s = dbg->scopes.back();
    llvm::DebugLoc at = builder->getCurrentDebugLocation();
    unsigned line = at ? at.getLine() : llvm::cast<llvm::DILocalScope>(s)->getSubprogram()->getLine();
    llvm::DIType* t = debugType(type);
    llvm::DILocalVariable* v = argNo
        ? dbg->dib.createParameterVariable(s, name, argNo, s->getFile(), line, t, true)
        : dbg->dib.createAutoVariable(s, name, s->getFile(), line, t, true);
    dbg->dib.insertDeclare(slot, v, dbg->dib.createExpression(),
                           llvm::DILocation::get(*context, line, at ? at.getCol() : 0, s),
                           builder->GetInsertBlock());
}

void CodeGen::declareDebugGlobal(llvm::GlobalVariable* gv, const VarDecl* node, const std::string& type) {
    if (!dbg || node->name.rfind("__", 0) == 0) return;
    // A `static` belongs to its function: LLVM has no place for one in a nested block.
    llvm::DIScope* s = dbg->unit;
    if (!dbg->scopes.empty()) s = llvm::cast<llvm::DILocalScope>(dbg->scopes.back())->getSubprogram();
    llvm::DIFile* f = dbg->scopes.empty() ? debugFileFor(node->sourceFile) : s->getFile();
    gv->addDebugInfo(dbg->dib.createGlobalVariableExpression(
        s, node->name, gv->getName() == node->name ? "" : gv->getName(), f, node->line,
        debugType(type), gv->hasLocalLinkage()));
}

// A struct-like type is a node its own fields can point back to: register it empty, then
// give it its members.
llvm::DIType* CodeGen::debugComposite(unsigned tag, const std::string& name, llvm::Type* ty,
                                      const std::function<void(llvm::DICompositeType*, DITypes&)>& members) {
    const llvm::DataLayout& dl = module->getDataLayout();
    auto* node = dbg->dib.createReplaceableCompositeType(
        tag, name, dbg->unit, dbg->unit->getFile(), 0, 0, dl.getTypeAllocSizeInBits(ty).getFixedValue(),
        (uint32_t)(dl.getABITypeAlign(ty).value() * 8), llvm::DINode::FlagZero);
    dbg->types[name] = node;
    DITypes ms;
    members(node, ms);
    node->replaceElements(dbg->dib.getOrCreateArray(ms));
    return llvm::MDNode::replaceWithDistinct(llvm::TempDICompositeType(node));
}

llvm::DIType* CodeGen::debugMember(llvm::DIScope* parent, const std::string& name, uint64_t offsetBits,
                                   llvm::DIType* type, uint64_t sizeBits) {
    return dbg->dib.createMemberType(parent, name, dbg->unit->getFile(), 0, sizeBits, 0, offsetBits,
                                     llvm::DINode::FlagZero, type);
}

llvm::DIType* CodeGen::debugType(const std::string& spelling) {
    std::string t = expandAlias(tyq::strip(spelling));
    if (!typeParamOverride.empty()) t = substType(t, typeParamOverride);
    for (const char* prefix : {"struct:", "union:", "enum:", "interface:"})
        if (t.rfind(prefix, 0) == 0) { t = t.substr(std::strlen(prefix)); break; }
    if (auto it = dbg->types.find(t); it != dbg->types.end()) return it->second;
    llvm::DIType* made = nullptr;
    try { made = makeDebugType(t); } catch (const std::exception&) {}   // shown without a type
    if (!made) made = t == "void" ? nullptr : dbg->dib.createUnspecifiedType(t);
    return dbg->types[t] = made;
}

llvm::DIType* CodeGen::makeDebugType(const std::string& t) {
    using K = ty::Type::Kind;
    namespace dw = llvm::dwarf;
    llvm::DIBuilder& dib = dbg->dib;
    const llvm::DataLayout& dl = module->getDataLayout();
    unsigned ptrBits = dl.getPointerSizeInBits();
    ty::Type ty = ty::Type::parse(t);
    switch (ty.kind) {
        case K::Void: case K::Null: case K::Error: case K::Unknown: return nullptr;
        case K::Bool: return dib.createBasicType("bool", 8, dw::DW_ATE_boolean);
        case K::Char: return dib.createBasicType("char", 8, dw::DW_ATE_unsigned_char);
        case K::String: return dib.createTypedef(dib.createPointerType(debugType("char"), ptrBits), "string",
                                                 dbg->unit->getFile(), 0, dbg->unit);
        case K::Int: {
            unsigned bits = getTypeFromString(t)->getIntegerBitWidth();
            return dib.createBasicType(ty.name, bits, eskiuUnsigned(t) ? dw::DW_ATE_unsigned : dw::DW_ATE_signed);
        }
        case K::Float:
            return dib.createBasicType(ty.name, ty.name == "float" ? 32 : 64, dw::DW_ATE_float);
        case K::Pointer: return dib.createPointerType(debugType(ty.pointee->str()), ptrBits);
        case K::Array: {
            llvm::Type* lt = getTypeFromString(t);
            auto* at = llvm::dyn_cast<llvm::ArrayType>(lt);
            if (!at) return dib.createPointerType(debugType(ty.elem->str()), ptrBits);
            return dib.createArrayType(dl.getTypeAllocSizeInBits(lt).getFixedValue(), 0, debugType(ty.elem->str()),
                                       dib.getOrCreateArray({dib.getOrCreateSubrange(0, (int64_t)at->getNumElements())}));
        }
        case K::Slice: case K::Fn: {
            bool slice = ty.kind == K::Slice;
            return debugComposite(dw::DW_TAG_structure_type, t, getTypeFromString(t), [&](auto* self, DITypes& ms) {
                std::string first = slice ? "*" + ty.elem->str() : "*void";
                ms.push_back(debugMember(self, slice ? "data" : "code", 0, debugType(first), ptrBits));
                ms.push_back(debugMember(self, slice ? "len" : "env", slice ? 64 : ptrBits,
                                         debugType(slice ? "int64" : "*void"), slice ? 64 : ptrBits));
            });
        }
        default: break;
    }

    if (auto it = plainEnumDecls.find(t); it != plainEnumDecls.end()) {
        DITypes names;
        for (const auto& m : it->second->members) names.push_back(dib.createEnumerator(m.first, (int64_t)m.second));
        return dib.createEnumerationType(dbg->unit, t, dbg->unit->getFile(), it->second->line, 32, 32,
                                         dib.getOrCreateArray(names), debugType("int"));
    }
    auto* st = llvm::dyn_cast_or_null<llvm::StructType>(getTypeFromString(t));
    if (!st || !st->hasName() || st->isOpaque()) return nullptr;
    std::string sname = st->getName().str();
    bool iface = ifaceFatPtrTypes.count(t), isUnion = unionFields.count(t);
    if (iface || isUnion) sname = t;                // their LLVM types have names of their own
    if (sname != t) return debugType(sname);        // `Box<int>` is Box_int

    EnumDecl* ed = nullptr;
    std::map<std::string, std::string> subs;
    if (auto it = adtEnumDecls.find(sname); it != adtEnumDecls.end()) ed = it->second;
    else if (auto ia = enumInstanceArgs.find(sname); ia != enumInstanceArgs.end())
        if (auto g = genericEnumDecls.find(ia->second.first); g != genericEnumDecls.end()) {
            ed = g->second;
            for (size_t i = 0; i < ed->typeParams.size() && i < ia->second.second.size(); ++i)
                subs[ed->typeParams[i]] = ia->second.second[i];
        }
    if (ed) return makeDebugVariant(ed, sname, st, subs);

    if (iface)
        return debugComposite(dw::DW_TAG_structure_type, sname, st, [&](auto* self, DITypes& ms) {
            ms.push_back(debugMember(self, "data", 0, debugType("*void"), ptrBits));
            ms.push_back(debugMember(self, "vtable", ptrBits, debugType("*void"), ptrBits));
        });

    auto bitsOf = [&](const std::string& ft) { return dl.getTypeAllocSizeInBits(getTypeFromString(ft)).getFixedValue(); };
    if (auto u = unionFields.find(sname); isUnion)
        return debugComposite(dw::DW_TAG_union_type, sname, st, [&](auto* self, DITypes& ms) {
            for (const auto& f : u->second) ms.push_back(debugMember(self, f.name, 0, debugType(f.type), bitsOf(f.type)));
        });
    auto sf = structFields.find(sname);
    if (sf == structFields.end()) return nullptr;
    return debugComposite(dw::DW_TAG_structure_type, sname, st, [&](auto* self, DITypes& ms) {
        const llvm::StructLayout* sl = dl.getStructLayout(st);
        auto slots = structLayout.find(sname);
        // A copy: naming a field's type can instantiate another struct.
        const auto fields = sf->second;
        for (size_t i = 0; i < fields.size(); ++i) {
            const auto& f = fields[i];
            if (slots == structLayout.end()) {
                if (i < st->getNumElements())
                    ms.push_back(debugMember(self, f.name, sl->getElementOffsetInBits(i), debugType(f.type), bitsOf(f.type)));
                continue;
            }
            auto slot = slots->second.find(f.name);
            if (slot == slots->second.end()) continue;
            const BitfieldSlot& s = slot->second;
            uint64_t at = s.byOffset ? s.byteOffset * 8 : sl->getElementOffsetInBits(s.physIndex).getFixedValue();
            if (s.isBitfield)
                ms.push_back(dib.createBitFieldMemberType(self, f.name, dbg->unit->getFile(), 0, s.bitWidth,
                                                          at + s.bitOffset, at, llvm::DINode::FlagZero, debugType(f.type)));
            else ms.push_back(debugMember(self, f.name, at, debugType(f.type), bitsOf(f.type)));
        }
    });
}

// An enum with payloads: { tag, payload }, the payload a union of one struct per variant.
llvm::DIType* CodeGen::makeDebugVariant(EnumDecl* ed, const std::string& name, llvm::StructType* st,
                                        const std::map<std::string, std::string>& subs) {
    namespace dw = llvm::dwarf;
    const llvm::DataLayout& dl = module->getDataLayout();
    return debugComposite(dw::DW_TAG_structure_type, name, st, [&](auto* self, DITypes& ms) {
        DITypes tags;
        for (const auto& m : ed->members) tags.push_back(dbg->dib.createEnumerator(m.first, (int64_t)m.second));
        ms.push_back(debugMember(self, "tag", 0,
            dbg->dib.createEnumerationType(dbg->unit, name + ".tag", nullptr, 0, 32, 32,
                                           dbg->dib.getOrCreateArray(tags), debugType("int")), 32));
        if (st->getNumElements() < 2) return;
        llvm::Type* area = st->getElementType(1);
        auto* payload = debugComposite(dw::DW_TAG_union_type, name + ".payload", area, [&](auto* un, DITypes& vs) {
            for (size_t i = 0; i < ed->members.size() && i < ed->payloads.size(); ++i) {
                if (ed->payloads[i].empty()) continue;
                std::vector<std::string> spell;
                std::vector<llvm::Type*> tys;
                for (const auto& p : ed->payloads[i]) {
                    spell.push_back(subs.empty() ? p : substType(p, subs));
                    tys.push_back(getTypeFromString(spell.back()));
                }
                auto* vt = llvm::StructType::get(*context, tys);
                const std::string& variant = ed->members[i].first;
                auto* vd = debugComposite(dw::DW_TAG_structure_type, name + "." + variant, vt, [&](auto* v, DITypes& fs) {
                    for (size_t k = 0; k < tys.size(); ++k)
                        fs.push_back(debugMember(v, "_" + std::to_string(k), dl.getStructLayout(vt)->getElementOffsetInBits(k),
                                                 debugType(spell[k]), dl.getTypeAllocSizeInBits(tys[k]).getFixedValue()));
                });
                vs.push_back(debugMember(un, variant, 0, vd, dl.getTypeAllocSizeInBits(vt).getFixedValue()));
            }
        });
        ms.push_back(debugMember(self, "payload", dl.getStructLayout(st)->getElementOffsetInBits(1), payload,
                                 dl.getTypeAllocSizeInBits(area).getFixedValue()));
    });
}

void CodeGen::finishDebugInfo() {
    if (!dbg) return;
    for (llvm::Function& f : *module) {
        llvm::DISubprogram* sp = f.getSubprogram();
        for (llvm::Instruction& i : llvm::instructions(f)) {
            const llvm::DebugLoc& at = i.getDebugLoc();
            if (at && at->getScope()->getSubprogram() != sp) i.setDebugLoc(llvm::DebugLoc());
            if (sp && !i.getDebugLoc() && llvm::isa<llvm::CallBase>(i))
                i.setDebugLoc(llvm::DILocation::get(*context, 0, 0, sp));
        }
    }
    dbg->dib.finalize();
}
