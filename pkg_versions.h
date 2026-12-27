// pkg_versions.h: eskiuc update, remove and deps (internal to pkg.cpp, which includes it
// once, inside its anonymous namespace).

int cmdUpdate(const std::vector<std::string>& args) {
    bool check = false;
    std::vector<std::string> names;
    for (const auto& a : args) {
        if (a == "--check") check = true;
        else if (!a.empty() && a[0] == '-') throw PkgUsage("unknown option '" + a + "'");
        else names.push_back(a);
    }
    Manifest m = manifestFromCwd();
    for (const auto& n : names)
        if (std::none_of(m.deps.begin(), m.deps.end(), [&](const Dep& d) { return d.name == n; }))
            throw PkgError("'" + n + "' is not in [deps] of eskiu.toml (add it to ask for a version of it)");
    Fetcher fetcher;
    std::string old = readText(m.dir + "/eskiu.toml");
    int changes = 0;
    for (const auto& d : m.deps) {
        bool named = std::find(names.begin(), names.end(), d.name) != names.end();
        if (!names.empty() && !named) continue;
        auto v = d.isGit ? parseVersion(d.rev) : std::nullopt;
        if (!v) {
            if (named)
                std::cout << d.name << ": " << (d.isGit ? "not at a version tag" : "a local path")
                          << ", left as it is" << std::endl;
            continue;
        }
        std::string to = latestTag(fetcher, d.name, d.git, v->major);
        std::string top = latestTag(fetcher, d.name, d.git, -1);
        if (!to.empty() && *v < *parseVersion(to)) {
            ++changes;
            std::cout << d.name << " " << d.rev << " -> " << to << std::endl;
            if (!check)
                writeDep(m, d.name, d.name + " = { git = " + tomlString(d.git) + ", rev = " + tomlString(to) + " }");
        }
        if (!top.empty() && parseVersion(top)->major > v->major)
            std::cout << d.name << " " << top << " is a new major version: change eskiu.toml to use it" << std::endl;
    }
    if (check) return changes > 0 ? 1 : 0;
    if (changes == 0) std::cout << "up to date" << std::endl;
    relock(m, old, [](const LockEntry&) {});
    return 0;
}

int cmdRemove(const std::vector<std::string>& args) {
    for (const auto& a : args)
        if (!a.empty() && a[0] == '-') throw PkgUsage("unknown option '" + a + "'");
    if (args.size() != 1) throw PkgUsage(args.empty() ? "missing the package NAME" : "takes one NAME");
    Manifest m = manifestFromCwd();
    if (std::none_of(m.deps.begin(), m.deps.end(), [&](const Dep& d) { return d.name == args[0]; }))
        throw PkgError("'" + args[0] + "' is not in [deps] of eskiu.toml");
    std::string old = writeDep(m, args[0], "");
    bool still = false;
    relock(m, old, [&](const LockEntry& e) { still = still || e.name == args[0]; });
    std::cout << "removed " << args[0] << (still ? " (another dependency still uses it)" : "") << std::endl;
    return 0;
}

int cmdDeps(const std::vector<std::string>& args) {
    if (!args.empty()) throw PkgUsage("unexpected argument '" + args[0] + "'");
    Manifest m = manifestFromCwd();
    std::map<std::string, LockEntry> lock;
    for (const auto& e : resolveAndLock(m, false)) lock[e.name] = e;
    std::set<std::string> shown;
    std::cout << m.name << (m.version.empty() ? "" : " " + m.version) << std::endl;
    std::function<void(const Manifest&, int)> print = [&](const Manifest& of, int depth) {
        for (const auto& d : of.deps) {
            auto it = lock.find(d.name);
            if (it == lock.end() || it->second.kind == "root") continue;
            const LockEntry& e = it->second;
            std::cout << std::string(depth * 2, ' ') << d.name << " ";
            if (e.kind == "path") std::cout << displayPath(e.path);
            else if (parseVersion(e.rev)) std::cout << e.rev;
            else std::cout << e.rev << " (" << e.commit.substr(0, 12) << ")";
            if (d.isGit && e.kind == "git" && parseVersion(d.rev) && d.rev != e.rev)
                std::cout << " (asks for " << d.rev << ")";
            std::string dir = e.root(m.dir);
            std::error_code ec;
            Manifest sub;
            if (fs::is_regular_file(dir + "/eskiu.toml", ec)) sub = readManifest(dir);
            const bool again = !shown.insert(d.name).second;
            std::cout << (again && !sub.deps.empty() ? " (listed above)" : "") << std::endl;
            if (!again) print(sub, depth + 1);
        }
    };
    print(m, 1);
    return 0;
}
