#pragma once

// A coverage seed keeps source positions outside the AST. Weak ownership avoids
// attributing a synthesized node to a discarded speculative parse at the same address.
#include "../../ast/ast.h"
#include <cstdlib>
#include <fstream>
#include <map>
#include <stdexcept>

namespace eskiu_coverage {
using Key = std::weak_ptr<ASTNode>;
using Location = std::pair<std::string, int>;
inline std::map<Key, Location, std::owner_less<Key>> positions;
inline const char* mapPath() {
    static const char* path = std::getenv("ESKIU_COVERAGE_MAP");
    return path;
}
inline Key key(const BlockItem& item) {
    return std::visit([](const auto& ptr) -> Key { return ptr; }, item);
}
inline void record(const BlockItem& item, const std::string& file, int line) {
    if (mapPath() && !file.empty() && line > 0)
        positions[key(item)] = {file, line};
}

// Assign an ID only when emitting code. Generic instances and repeated
// cleanup paths share the same source line. Each binary gets a separate map.
inline unsigned site(const BlockItem& item) {
    if (!mapPath()) return 0;
    auto pos = positions.find(key(item));
    if (pos == positions.end()) return 0;
    static std::map<Location, unsigned> ids;
    static std::ofstream out(mapPath());
    auto [it, inserted] = ids.emplace(pos->second, ids.size() + 1);
    if (inserted) {
        out << it->first.second << '\t' << it->first.first << '\n';
        if (!out) throw std::runtime_error("cannot write ESKIU_COVERAGE_MAP");
    }
    return it->second;
}
}
