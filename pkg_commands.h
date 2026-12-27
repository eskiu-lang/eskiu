// pkg_commands.h: eskiuc new, add and fetch, and editing [deps] (internal to pkg.cpp, which includes it once,
// inside its anonymous namespace).

int cmdNew(const std::vector<std::string>& args) {
    for (const auto& a : args)
        if (a.size() > 1 && a[0] == '-') throw PkgUsage("unknown option '" + a + "'");
    if (args.size() != 1) throw PkgUsage(args.empty() ? "missing the package NAME" : "takes one NAME");
    const std::string& name = args[0];
    if (!validName(name)) throw PkgError("invalid package name '" + name + "' (letters, digits and '_')");
    std::error_code ec;
    if (fs::exists(name, ec)) throw PkgError("'" + name + "' already exists");
    fs::create_directories(name + "/src", ec);
    if (ec) throw PkgError("cannot create " + name + "/src: " + ec.message());
    bool ok = writeText(name + "/eskiu.toml",
                        "[package]\nname = \"" + name + "\"\nversion = \"0.1.0\"\n"
                        "main = \"src/main.esk\"\n\n[deps]\n") &&
              writeText(name + "/src/main.esk",
                        "import <io>;\n\nint main() {\n    println(\"Hello from " + name +
                            "!\");\n    return 0;\n}\n") &&
              writeText(name + "/.gitignore", "/build/\n");
    if (!ok) throw PkgError("cannot write the files of " + name);
    std::cout << "created package '" << name << "' in " << name << "/" << std::endl;
    return 0;
}

std::string tomlString(const std::string& s) {
    std::string out = "\"";
    for (char c : s) {
        if (c == '"' || c == '\\') out += '\\';
        out += c;
    }
    return out + "\"";
}

// Set the line of `name` in [deps] to `entry` ("" takes it out). Returns the text the
// manifest had.
std::string writeDep(const Manifest& m, const std::string& name, const std::string& entry) {
    std::string file = m.dir + "/eskiu.toml";
    std::string old = readText(file);
    std::vector<std::string> lines;
    std::istringstream in(old);
    for (std::string l; std::getline(in, l);) lines.push_back(l);
    auto trimmed = [](const std::string& s) {
        size_t a = s.find_first_not_of(" \t\r"), b = s.find_last_not_of(" \t\r");
        return a == std::string::npos ? std::string() : s.substr(a, b - a + 1);
    };
    int header = -1;
    for (size_t i = 0; i < lines.size(); ++i)
        if (trimmed(lines[i]) == "[deps]") { header = (int)i; break; }
    if (header < 0) {
        if (!lines.empty() && !trimmed(lines.back()).empty()) lines.push_back("");
        lines.push_back("[deps]");
        header = (int)lines.size() - 1;
    }
    int insertAt = header + 1, at = -1;
    for (size_t i = header + 1; i < lines.size(); ++i) {
        std::string t = trimmed(lines[i]);
        if (!t.empty() && t[0] == '[') break;
        if (t.empty() || t[0] == '#') continue;
        insertAt = (int)i + 1;
        if (t.substr(0, t.find_first_of(" \t=")) == name) at = (int)i;
    }
    if (at >= 0 && entry.empty()) lines.erase(lines.begin() + at);
    else if (at >= 0) lines[at] = entry;
    else if (!entry.empty()) lines.insert(lines.begin() + insertAt, entry);
    std::string text;
    for (const auto& l : lines) text += l + "\n";
    if (!writeText(file, text)) throw PkgError("cannot write " + displayPath(file));
    return old;
}

// Resolve again after an edit of the manifest, and put `old` back when that fails.
template <class F>
void relock(const Manifest& m, const std::string& old, F each) {
    try {
        for (const auto& e : resolveAndLock(readManifest(m.dir), false)) each(e);
    } catch (...) {
        writeText(m.dir + "/eskiu.toml", old);
        throw;
    }
}

// The git URL the package index has for `name`. The index is a git repository with one
// packages/NAME.toml per package; ESKIU_INDEX names another one.
std::string indexUrl(Fetcher& fetcher, const std::string& name) {
    const char* env = std::getenv("ESKIU_INDEX");
    std::string index = env && *env ? env : "https://github.com/eskiu-lang/index";
    std::string text = fetcher.fileAtHead("index", index, "packages/" + name + ".toml");
    if (text.empty())
        throw PkgError("package '" + name + "' is not in the index (" + index +
                       "); name its repository with --git URL");
    TomlDoc doc = TomlReader(text, "packages/" + name + ".toml").parse();
    for (const auto& kv : doc[""])
        if (kv.first == "git" && !kv.second.str.empty()) return kv.second.str;
    throw PkgError("the index entry of '" + name + "' has no git URL");
}

// The highest version tag of `url`, of major version `major` unless it is -1; "" for none.
std::string latestTag(Fetcher& fetcher, const std::string& name, const std::string& url, long major) {
    std::string best;
    for (const auto& t : fetcher.tags(name, url)) {
        auto v = parseVersion(t);
        if (!v || (major >= 0 && v->major != major)) continue;
        if (best.empty() || *parseVersion(best) < *v) best = t;
    }
    return best;
}

int cmdAdd(const std::vector<std::string>& args) {
    std::string name, git, rev, path;
    for (size_t i = 0; i < args.size(); ++i) {
        const std::string& a = args[i];
        auto next = [&]() -> std::string {
            if (i + 1 >= args.size()) throw PkgUsage(a + " needs a value");
            return args[++i];
        };
        if (a == "--git") git = next();
        else if (a == "--rev") rev = next();
        else if (a == "--path") path = next();
        else if (!a.empty() && a[0] == '-') throw PkgUsage("unknown option '" + a + "'");
        else if (name.empty()) name = a;
        else throw PkgUsage("unexpected argument '" + a + "'");
    }
    if (name.empty()) throw PkgUsage("missing the package NAME");
    if (!git.empty() && !path.empty()) throw PkgUsage("takes one of --git URL and --path DIR");
    if (!rev.empty() && !path.empty()) throw PkgUsage("--rev goes with a git package");
    if (!validName(name)) throw PkgError("invalid package name '" + name + "' (letters, digits and '_')");
    Manifest m = manifestFromCwd();
    if (name == m.name) throw PkgError("a package cannot depend on itself ('" + name + "')");
    if (git.empty() && path.empty()) {
        Fetcher fetcher;
        git = indexUrl(fetcher, name);
        if (rev.empty()) rev = latestTag(fetcher, name, git, -1);
    }
    std::string entry = name + " = { ";
    if (!git.empty()) {
        entry += "git = " + tomlString(git);
        if (!rev.empty()) entry += ", rev = " + tomlString(rev);
    } else {
        // A relative path is written relative to the manifest, as it is read.
        std::error_code ec;
        fs::path p(path);
        if (p.is_relative()) {
            fs::path rel = fs::relative(fs::weakly_canonical(fs::absolute(p, ec), ec), m.dir, ec);
            if (!ec && !rel.empty()) p = rel;
        }
        entry += "path = " + tomlString(p.generic_string());
    }
    entry += " }";

    std::string old = writeDep(m, name, entry);
    relock(m, old, [&](const LockEntry& e) {
        if (e.name == name)
            std::cout << "added " << name << " ("
                      << (e.kind != "git" ? e.path
                          : parseVersion(e.rev) ? e.rev
                                                : "commit " + e.commit.substr(0, 12))
                      << ")" << std::endl;
    });
    return 0;
}

int cmdFetch(const std::vector<std::string>& args) {
    if (!args.empty())
        throw PkgUsage(args[0][0] == '-' ? "unknown option '" + args[0] + "'"
                                         : "unexpected argument '" + args[0] + "'");
    Manifest m = manifestFromCwd();
    for (const auto& e : resolveAndLock(m, true)) {
        if (e.kind == "root") continue;
        std::cout << e.name << "\t" << (e.kind == "git" ? e.commit : e.path) << std::endl;
    }
    fetchNatives(m.dir);
    return 0;
}
