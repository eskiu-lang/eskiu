// pkg_resolve.h: choosing one version of each package and writing the lock (internal to
// pkg.cpp, which includes it once, inside its anonymous namespace). The rules are in
// docs/dev/package-versions.md.

// A version tag, vX.Y.Z. Any other rev (a branch, a commit, v1.2, v1.2.0-rc1) is exact.
struct Version {
    long major = 0, minor = 0, patch = 0;
    bool operator<(const Version& o) const {
        return std::tie(major, minor, patch) < std::tie(o.major, o.minor, o.patch);
    }
};

std::optional<Version> parseVersion(const std::string& rev) {
    if (rev.empty() || rev[0] != 'v') return std::nullopt;
    long part[3] = {0, 0, 0};
    size_t i = 1;
    for (int k = 0; k < 3; ++k) {
        size_t start = i;
        while (i < rev.size() && std::isdigit((unsigned char)rev[i])) part[k] = part[k] * 10 + (rev[i++] - '0');
        if (i == start || i - start > 9) return std::nullopt;
        if (k < 2 && (i >= rev.size() || rev[i++] != '.')) return std::nullopt;
    }
    if (i != rev.size()) return std::nullopt;
    return Version{part[0], part[1], part[2]};
}

std::string describe(const LockEntry& e) {
    if (e.kind == "git") return (parseVersion(e.rev) ? e.rev + ", " : "") + "commit " + e.commit;
    return "path " + e.path;
}

// Two spellings of one repository: with and without `.git` or a final slash.
bool sameRepository(std::string a, std::string b) {
    for (std::string* s : {&a, &b}) {
        while (!s->empty() && s->back() == '/') s->pop_back();
        if (s->size() > 4 && s->compare(s->size() - 4, 4, ".git") == 0) s->resize(s->size() - 4);
    }
    return a == b;
}

struct Request {
    std::string rev, url, requirer;
};

// One walk from the root manifest with the versions in `pick`.
struct Resolution {
    std::map<std::string, std::pair<LockEntry, std::string>> done;   // name -> entry, requirer
    std::map<std::string, Request> highest;                          // the highest version asked for
    std::string problem;                                             // a conflict, "" for none
};

Resolution walkDeps(const Manifest& root, const std::map<std::string, LockEntry>& lock,
                    const std::map<std::string, Request>& pick, Fetcher& fetcher) {
    Resolution r;
    struct Item { Dep dep; std::string requirer, dir; };
    std::deque<Item> queue;
    std::set<std::string> local;   // the root's path dependencies stand for every request
    for (const auto& d : root.deps) {
        queue.push_back({d, root.name, root.dir});
        if (!d.isGit) local.insert(d.name);
    }
    auto conflict = [&](const std::string& text) {
        if (r.problem.empty()) r.problem = text;
    };
    size_t fromRoot = queue.size();
    while (!queue.empty()) {
        Item it = queue.front();
        queue.pop_front();
        bool isRoots = fromRoot > 0;
        if (isRoots) --fromRoot;
        const Dep& d = it.dep;
        if (d.name == root.name || (!isRoots && local.count(d.name))) continue;
        LockEntry e;
        e.name = d.name;
        if (!d.isGit) {
            e.kind = "path";
            fs::path p(d.path);
            if (p.is_relative()) p = fs::path(it.dir) / p;
            std::error_code ec;
            if (!fs::is_directory(p, ec))
                throw PkgError("path dependency '" + d.name + "' not found: " + p.generic_string() +
                               " (required by '" + it.requirer + "')");
            e.path = fs::weakly_canonical(p, ec).generic_string();
        } else {
            e.kind = "git";
            e.url = d.git;
            e.rev = d.rev.empty() ? "HEAD" : d.rev;
            if (auto v = parseVersion(e.rev)) {
                auto h = r.highest.find(d.name);
                if (h != r.highest.end()) {
                    Version top = *parseVersion(h->second.rev);
                    if (top.major != v->major)
                        conflict("package '" + d.name + "' is required in two major versions: " +
                                 h->second.rev + " by '" + h->second.requirer + "' and " + e.rev +
                                 " by '" + it.requirer + "'");
                    else if (h->second.rev != e.rev && !sameRepository(h->second.url, e.url))
                        conflict("package '" + d.name + "' is required from two repositories: " +
                                 h->second.url + " by '" + h->second.requirer + "' and " + e.url +
                                 " by '" + it.requirer + "'");
                    if (top < *v) h->second = {e.rev, e.url, it.requirer};
                } else {
                    r.highest[d.name] = {e.rev, e.url, it.requirer};
                }
                auto p = pick.find(d.name);
                if (p != pick.end() && *v < *parseVersion(p->second.rev)) {
                    e.rev = p->second.rev;
                    e.url = p->second.url;
                }
                // Already walked in this pass: the versions are compared when it ends.
                auto prev = r.done.find(d.name);
                if (prev != r.done.end() && prev->second.first.kind == "git" &&
                    parseVersion(prev->second.first.rev))
                    continue;
            }
            auto l = lock.find(d.name);
            if (l != lock.end() && l->second.kind == "git" && l->second.url == e.url &&
                l->second.rev == e.rev)
                e.commit = l->second.commit;
            else
                e.commit = fetcher.resolveRev(d.name, e.url, e.rev);
            fetcher.checkout(d.name, e.url, e.commit);
        }
        auto prev = r.done.find(d.name);
        if (prev != r.done.end()) {
            const LockEntry& p = prev->second.first;
            bool same = p.kind == e.kind && (e.kind == "git" ? p.commit == e.commit : p.path == e.path);
            if (!same)
                conflict("package '" + d.name + "' is required twice with different sources: " +
                         describe(p) + " by '" + prev->second.second + "' and " + describe(e) +
                         " by '" + it.requirer + "'");
            continue;
        }
        r.done[d.name] = {e, it.requirer};
        std::string depRoot = e.root(root.dir);
        std::error_code ec;
        if (fs::is_regular_file(depRoot + "/eskiu.toml", ec)) {
            Manifest m = readManifest(depRoot);
            for (const auto& dd : m.deps) queue.push_back({dd, d.name, depRoot});
        }
    }
    return r;
}

// Resolve every dependency of `root` (transitively), fetching what is missing, and
// write eskiu.lock. `update` ignores the locked commits and fetches the mirrors.
std::vector<LockEntry> resolveAndLock(const Manifest& root, bool update) {
    const std::map<std::string, LockEntry> old = readLock(root.dir);
    const std::map<std::string, LockEntry> lock = update ? std::map<std::string, LockEntry>() : old;
    Fetcher fetcher;
    fetcher.update = update;
    // Start from the locked versions, so an unchanged manifest settles in one walk without
    // running git. A walk settles when it used exactly the highest version asked for of each
    // package; otherwise walk again with those. After some walks versions only go up: a
    // cycle of packages that drop each other's requirement would not end.
    std::map<std::string, Request> pick;
    for (const auto& kv : lock)
        if (kv.second.kind == "git" && parseVersion(kv.second.rev))
            pick[kv.first] = {kv.second.rev, kv.second.url, ""};
    Resolution r;
    for (int walk = 0;; ++walk) {
        const bool upOnly = walk >= 8;
        r = walkDeps(root, lock, pick, fetcher);
        bool settled = true;
        for (const auto& kv : r.highest) {
            auto used = r.done.find(kv.first);
            if (used == r.done.end() || !parseVersion(used->second.first.rev)) continue;
            Version have = *parseVersion(used->second.first.rev), want = *parseVersion(kv.second.rev);
            if (have < want || (want < have && !upOnly)) settled = false;
        }
        if (settled) break;
        std::map<std::string, Request> next = r.highest;
        if (upOnly)
            for (const auto& kv : pick) {
                auto n = next.find(kv.first);
                if (n == next.end() || *parseVersion(n->second.rev) < *parseVersion(kv.second.rev))
                    next[kv.first] = kv.second;
            }
        pick = next;
    }
    if (!r.problem.empty()) throw PkgError(r.problem);
    for (const auto& d : root.deps) {
        auto e = r.done.find(d.name);
        if (!d.isGit || e == r.done.end() || !parseVersion(d.rev) || e->second.first.rev == d.rev) continue;
        auto was = old.find(d.name);
        if (was != old.end() && was->second.rev == e->second.first.rev) continue;
        std::cerr << "using " << d.name << " " << e->second.first.rev << ", asked for by '"
                  << r.highest[d.name].requirer << "' (eskiu.toml has " << d.rev << ")" << std::endl;
    }
    std::vector<LockEntry> entries;
    for (const auto& kv : r.done) entries.push_back(kv.second.first);
    if (!r.done.count(root.name)) {
        LockEntry self;
        self.name = root.name;
        self.kind = "root";
        self.path = ".";
        entries.push_back(self);
    }
    std::sort(entries.begin(), entries.end(),
              [](const LockEntry& a, const LockEntry& b) { return a.name < b.name; });
    writeLock(root.dir, entries);
    return entries;
}
