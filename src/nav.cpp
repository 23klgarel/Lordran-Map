// The way to a marker, worked out in the background on the walking graph of the whole world (maps\world.nav, see navcore.h).
#include "host.h"
#include "navcore.h"
#include <memory>
#include <array>
namespace {
struct Work { int id; float x, y, z; std::string area; std::vector<uint8_t> state; bool from = false; float fx, fy, fz; std::string farea; nav::Job job; bool ok = false; float off = 0; double ms = 0; volatile long stop = 0; };
constexpr int SLOTS = 4;
CRITICAL_SECTION cs; HANDLE wake = nullptr, th = nullptr; volatile long quit = 0, busy = 0; std::wstring file; std::shared_ptr<nav::Net> net; std::string trouble; bool loading = false; float home[3] = {0, 0, 0}; std::shared_ptr<Work> todo[SLOTS], doing[SLOTS], done[SLOTS]; int ids = 0; int seen = 0;
std::shared_ptr<nav::Memory> mem; std::shared_ptr<const nav::Memory> shot; bool changed = false, dirty = false, using_ = true; std::wstring memfile; int32_t lastV = -1; float moved = 0, lastP[3] = {0, 0, 0}; unsigned walked = 0;      // mem: where you walked (only touched under the lock); shot: the copy the jobs work with
struct Lock { Lock() { EnterCriticalSection(&cs); } ~Lock() { LeaveCriticalSection(&cs); } };
// ---------- where you walked: kept by place, not by number, so a newer world.nav understands it too ----------
#pragma pack(push, 1)
struct Spot { uint8_t blk; int16_t x, y, z; }; struct Way { Spot a, b; uint8_t kind, what; float cost; };
#pragma pack(pop)
Spot spotOf(const nav::Net& n, uint32_t v) { return {n.blk[v], (int16_t)lroundf(n.x(v) * 4), (int16_t)lroundf(n.y(v) * 8), (int16_t)lroundf(n.z(v) * 4)}; }
std::vector<uint8_t> packed(const nav::Net& n, const nav::Memory& m) {
    std::vector<uint8_t> o; auto put = [&](const void* p, size_t k) { o.insert(o.end(), (const uint8_t*)p, (const uint8_t*)p + k); }; auto num = [&](uint32_t v) { put(&v, 4); };
    put("WALKED1", 8); num((uint32_t)n.B.size()); for (auto& b : n.B) { put(b.h.area, 8); put(b.h.name, 8); } uint32_t c = 0; for (auto q : m.node) c += q != 0; num(c); for (uint32_t v = 0; v < n.N; v++) if (m.node[v]) { Spot s = spotOf(n, v); put(&s, sizeof s); put(&m.node[v], 1); }
    c = 0; for (auto q : m.link) c += q != 0; num(c); for (uint32_t i = 0; i < n.L.size(); i++) if (m.link[i]) { Way w{spotOf(n, n.L[i].a), spotOf(n, n.L[i].b), n.L[i].kind, m.link[i], 0}; put(&w, sizeof w); }
    num((uint32_t)m.own.size()); for (size_t i = 0; i < m.own.size(); i++) { Way w{spotOf(n, m.own[i].a), spotOf(n, m.own[i].b), m.own[i].kind, m.bad[i], m.own[i].cost}; put(&w, sizeof w); } return o; }
bool unpack(const nav::Net& n, nav::Memory& m, const std::vector<uint8_t>& b) {
    size_t at = 0; auto get = [&](void* p, size_t k) { if (at + k > b.size()) return false; memcpy(p, &b[at], k); at += k; return true; }; char h[8]; uint32_t nb = 0, c = 0; if (!get(h, 8) || memcmp(h, "WALKED1", 8) || !get(&nb, 4) || nb > 200) return false;
    std::vector<int> to(nb, -1); for (uint32_t i = 0; i < nb; i++) { char q[16]; if (!get(q, 16)) return false; for (size_t j = 0; j < n.B.size(); j++) if (!memcmp(n.B[j].h.area, q, 8) && !memcmp(n.B[j].h.name, q + 8, 8)) to[i] = (int)j; }
    auto find = [&](const Spot& s, float r) { if (s.blk >= nb || to[s.blk] < 0) return -1; int k = to[s.blk]; return n.at(s.x / 4.f, s.y / 8.f, s.z / 4.f, r, .6f, "", [&](uint32_t v) { return n.blk[v] == k; }); };
    if (!get(&c, 4) || c > 20000000) return false; for (uint32_t i = 0; i < c; i++) { Spot s; uint8_t q; if (!get(&s, sizeof s) || !get(&q, 1)) return false; int v = find(s, .3f); if (v >= 0) m.node[v] = q; }
    if (!get(&c, 4) || c > 5000000) return false; for (uint32_t i = 0; i < c; i++) { Way w; if (!get(&w, sizeof w)) return false; int a = find(w.a, .6f), e = find(w.b, .6f); if (a < 0 || e < 0) continue; for (uint32_t k = n.inAt[e]; k < n.inAt[e + 1]; k++) { auto& l = n.L[n.in[k]]; if (l.kind == w.kind && (l.a == (uint32_t)a || (l.both && l.b == (uint32_t)a))) m.link[n.in[k]] = w.what; } }
    if (!get(&c, 4) || c > 100000) return false; for (uint32_t i = 0; i < c; i++) { Way w; if (!get(&w, sizeof w)) return false; int a = find(w.a, .6f), e = find(w.b, .6f); if (a >= 0 && e >= 0 && a != e) { int o = m.add({(uint32_t)a, (uint32_t)e, 0, w.kind, 0, w.cost}); m.bad[o] = w.what; } }
    return true; }
std::vector<uint8_t> readAll(const std::wstring& f) { std::vector<uint8_t> b; HANDLE h = CreateFileW(f.c_str(), GENERIC_READ, FILE_SHARE_READ, nullptr, OPEN_EXISTING, 0, nullptr); if (h == INVALID_HANDLE_VALUE) return b; LARGE_INTEGER s{}; GetFileSizeEx(h, &s); if (s.QuadPart > 0 && s.QuadPart < (1ll << 27)) { b.resize((size_t)s.QuadPart); DWORD n = 0; if (!ReadFile(h, b.data(), (DWORD)b.size(), &n, nullptr) || n != b.size()) b.clear(); } CloseHandle(h); return b; }
void keep() {      // write it down: first next to it, then in its place, the one before stays as .old
    std::shared_ptr<nav::Net> n; nav::Memory m; std::wstring f; { Lock l; if (!dirty || !mem || !net || memfile.empty()) return; n = net; m = *mem; f = memfile; dirty = false; } auto b = packed(*n, m); std::wstring t = f + L".new"; HANDLE h = CreateFileW(t.c_str(), GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS, 0, nullptr); if (h == INVALID_HANDLE_VALUE) return; DWORD k = 0; bool ok = WriteFile(h, b.data(), (DWORD)b.size(), &k, nullptr) && k == b.size(); CloseHandle(h);
    if (ok) { MoveFileExW(f.c_str(), (f + L".old").c_str(), MOVEFILE_REPLACE_EXISTING); MoveFileExW(t.c_str(), f.c_str(), MOVEFILE_REPLACE_EXISTING); } }
void load() {
    std::wstring f; { Lock l; f = file; } double t = nowMs(); std::vector<uint8_t> b; HANDLE h = CreateFileW(f.c_str(), GENERIC_READ, FILE_SHARE_READ, nullptr, OPEN_EXISTING, FILE_FLAG_SEQUENTIAL_SCAN, nullptr); std::string why;
    if (h == INVALID_HANDLE_VALUE) why = "the file is not there"; else { LARGE_INTEGER s{}; GetFileSizeEx(h, &s); if (s.QuadPart < 64 || s.QuadPart > (1ll << 28)) why = "strange size"; else { b.resize((size_t)s.QuadPart); DWORD n = 0; if (!ReadFile(h, b.data(), (DWORD)b.size(), &n, nullptr) || n != b.size()) why = "can't be read"; } CloseHandle(h); }
    if (why.empty()) { auto more = readAll(f + L".2"); b.insert(b.end(), more.begin(), more.end()); }      // (a big one comes in two pieces)
    std::shared_ptr<nav::Net> n; if (why.empty()) { n = std::make_shared<nav::Net>(); n->bound = strcmp(g_game->key, "dsr") != 0; if (!n->load(b.data(), b.size())) { why = "it doesn't make sense"; n = nullptr; } }
    if (n) { int v = -1; for (float r : {2.f, 5.f}) { v = n->at(home[0], home[1], home[2], r, 2, "", nullptr); if (v >= 0) break; } if (v < 0) { why = "no start"; n = nullptr; } else n->flood(v); }
    if (n) logf("ways: %u places, %u links, read in %.0f ms", n->N, (unsigned)n->L.size(), nowMs() - t); else logf("ways: %s", why.c_str());
    std::shared_ptr<nav::Memory> m; if (n) { std::wstring g; { Lock l; g = memfile; } m = std::make_shared<nav::Memory>(); m->fit(*n); if (!g.empty()) { bool ok = false; for (auto& q : {g, g + L".old"}) { auto k = readAll(q); if (k.empty()) continue; if (unpack(*n, *m, k)) { ok = true; break; } m->fit(*n); } unsigned c = 0, d = 0; for (auto q : m->node) c += q & 1; for (auto q : m->link) d += q & 1; logf("walked before: %s, %u places, %u ladders, lifts, drops and doors, %u ways of your own", ok ? "read" : "nothing yet", c, d, (unsigned)m->own.size()); walked = c; } }
    Lock l; net = n; mem = m; shot = nullptr; changed = true; lastV = -1; trouble = why; loading = false; }
void solve(Work& w, const nav::Net& n) {
    double t = nowMs(); const nav::Memory* mm = w.job.mem.get(); auto good = [&](uint32_t v) { return n.reach[v] != 0 || (mm && (mm->node[v] & 1)); }; int g = -1; const char* a = w.area.c_str();
    // the spot itself, else the closest ground you can get to (then the line ends beside it, above it or below it)
    for (auto& r : {std::array<float, 2>{1.0f, 1.0f}, {2.0f, 1.6f}, {4.0f, 2.2f}, {7.0f, 4.6f}, {12.0f, 14.0f}}) { g = n.at(w.x, w.y, w.z, r[0], r[1], a, good); if (g < 0 && a[0] && (r[0] < 3 || !n.bound)) g = n.at(w.x, w.y, w.z, r[0], r[1], a, good, true); if (g >= 0) break; }
    if (g < 0) { w.ms = nowMs() - t; return; }
    w.off = hypotf(hypotf(n.x(g) - w.x, n.z(g) - w.z), n.y(g) - w.y); int f = -1; if (w.from) for (float r : {1.5f, 4.f}) { f = n.at(w.fx, w.fy, w.fz, r, 2.2f, w.farea.c_str(), nullptr, true); if (f >= 0) break; }
    w.job.solve(n, g, w.state, f, &w.stop); w.ok = !w.stop; w.ms = nowMs() - t; }
DWORD WINAPI run(void*) {
    double kept = nowMs(); while (!quit) {
        WaitForSingleObject(wake, 1000); if (quit) break; if (nowMs() - kept > 90000) { kept = nowMs(); keep(); } bool ld; { Lock l; ld = loading; } if (ld) { InterlockedExchange(&busy, 1); load(); InterlockedExchange(&busy, 0); }
        for (;;) { std::shared_ptr<Work> w; std::shared_ptr<nav::Net> n; int s = 0; { Lock l; n = net; if (!n) break; for (int i = 0; i < SLOTS; i++) { int k = (seen + i) % SLOTS; if (todo[k]) { if (changed && mem) { auto q = std::make_shared<nav::Memory>(*mem); q->cost = q->costs(*n); shot = q; changed = false; } w = todo[k]; w->job.mem = using_ ? shot : nullptr; todo[k] = nullptr; doing[k] = w; s = k; seen = k + 1; break; } } } if (!w) break;
            InterlockedExchange(&busy, 1); solve(*w, *n); InterlockedExchange(&busy, 0); Lock l; if (doing[s] == w) doing[s] = nullptr; if (!w->stop) done[s] = w; } }
    return 0; }
void start() { if (th) return; InitializeCriticalSection(&cs); wake = CreateEventW(nullptr, FALSE, FALSE, nullptr); th = CreateThread(nullptr, 0, run, nullptr, 0, nullptr); SetThreadPriority(th, THREAD_PRIORITY_BELOW_NORMAL); }
int slot(lua_State* L) { lua_Integer s = luaL_checkinteger(L, 1); luaL_argcheck(L, s >= 1 && s <= SLOTS, 1, "slot"); return (int)s - 1; }
#define F(i) ((float)luaL_checknumber(L, i))
// NAV.open(file, x, y, z of a place that everything hangs on)
int l_open(lua_State* L) { std::wstring f = widen(luaL_checkstring(L, 1)); start(); { Lock l; if (loading || (net && f == file)) return 0; file = f; home[0] = F(2); home[1] = F(3); home[2] = F(4); loading = true; trouble.clear(); } SetEvent(wake); return 0; }
// 1 = there, 0 = not yet, -1 = no (and why)
int l_ready(lua_State* L) { if (!th) { lua_pushinteger(L, 0); return 1; } Lock l; lua_pushinteger(L, net ? 1 : loading ? 0 : trouble.empty() ? 0 : -1); lua_pushstring(L, trouble.c_str()); return 2; }
// NAV.go(slot, x, y, z, area, states, [x, y, z, area of where you are]) -> number of this job
int l_go(lua_State* L) {
    int s = slot(L); auto w = std::make_shared<Work>(); w->x = F(2); w->y = F(3); w->z = F(4); w->area = luaL_optstring(L, 5, ""); size_t n = 0; const char* st = luaL_checklstring(L, 6, &n); w->state.push_back(0); for (size_t i = 0; i < n; i++) w->state.push_back((uint8_t)st[i]); if (lua_isnumber(L, 7)) { w->from = true; w->fx = F(7); w->fy = F(8); w->fz = F(9); w->farea = luaL_optstring(L, 10, ""); }
    if (!th) return luaL_error(L, "NAV.open first"); { Lock l; w->id = ++ids; if (doing[s]) doing[s]->stop = 1; doing[s] = nullptr; todo[s] = w; } SetEvent(wake); lua_pushinteger(L, w->id); return 1; }
std::shared_ptr<Work> last(int s) { if (!th) return nullptr; Lock l; return done[s]; }
std::shared_ptr<nav::Net> theNet() { if (!th) return nullptr; Lock l; return net; }
int l_drop(lua_State* L) { int s = slot(L); if (th) { Lock l; todo[s] = nullptr; done[s] = nullptr; if (doing[s]) doing[s]->stop = 1; doing[s] = nullptr; } return 0; }
// -> number of the last finished job, found ground, ms, how far the end of the line is from the goal, did it look everywhere
int l_state(lua_State* L) { auto w = last(slot(L)); if (!w) { lua_pushnil(L); return 1; } lua_pushinteger(L, w->id); lua_pushboolean(L, w->ok); lua_pushnumber(L, w->ms); lua_pushnumber(L, w->off); lua_pushboolean(L, w->job.all); return 5; }
int from(lua_State* L, Work& w, nav::Net& n, int i) { return w.job.stand(n, F(i), F(i + 1), F(i + 2), luaL_optstring(L, i + 3, "")); }
// NAV.way(slot, x, y, z, area, most) -> {x, y, z, kind, condition, block, ...}, length, cost, distance to the line; nil when there is none from here
int l_way(lua_State* L) {
    int s = slot(L); auto w = last(s); auto n = theNet(); if (!w || !w->ok || !n || w->job.dist.size() != n->N) { lua_pushnil(L); return 1; } int v = from(L, *w, *n, 2); std::vector<nav::Point> p; double len; if (v < 0 || !w->job.way(*n, v, (size_t)luaL_optinteger(L, 6, 4000), p, len)) { lua_pushnil(L); return 1; }
    lua_createtable(L, (int)p.size() * 6, 0); int k = 0; for (auto& q : p) { lua_pushnumber(L, q.x); lua_rawseti(L, -2, ++k); lua_pushnumber(L, q.y); lua_rawseti(L, -2, ++k); lua_pushnumber(L, q.z); lua_rawseti(L, -2, ++k); lua_pushinteger(L, q.kind); lua_rawseti(L, -2, ++k); lua_pushinteger(L, q.cond); lua_rawseti(L, -2, ++k); lua_pushinteger(L, q.blk + 1); lua_rawseti(L, -2, ++k); }
    lua_pushnumber(L, len); lua_pushnumber(L, w->job.dist[v] / nav::Job::Q); lua_pushnumber(L, hypot(n->x(v) - F(2), n->z(v) - F(4))); return 4; }
int l_dist(lua_State* L) { auto w = last(slot(L)); auto n = theNet(); if (!w || !w->ok || !n || w->job.dist.size() != n->N) { lua_pushnil(L); return 1; } int v = from(L, *w, *n, 2); if (v < 0 || w->job.dist[v] == nav::FAR_) lua_pushnil(L); else lua_pushnumber(L, w->job.dist[v] / nav::Job::Q); return 1; }
int l_blocks(lua_State* L) { auto n = theNet(); if (!n) return 0; lua_newtable(L); int i = 0; for (auto& b : n->B) { lua_newtable(L); lua_pushstring(L, std::string(b.h.area, strnlen(b.h.area, 8)).c_str()); lua_setfield(L, -2, "area"); lua_pushstring(L, std::string(b.h.name, strnlen(b.h.name, 8)).c_str()); lua_setfield(L, -2, "name"); lua_rawseti(L, -2, ++i); } return 1; }
// ---------- walking ----------
// NAV.memory(file): where it is kept (before NAV.open)
int l_memory(lua_State* L) { std::wstring f = widen(luaL_checkstring(L, 1)); start(); Lock l; memfile = f; return 0; }
// NAV.tread(x, y, z, area, fresh): you stand here. -> 0 nothing known here, 1 walking, 2 you came over a link (then its condition), 3 you came a way I don't know (then the two places and the metres), 4 the first step
int l_tread(lua_State* L) {
    float x = F(1), y = F(2), z = F(3); const char* a = luaL_optstring(L, 4, ""); bool fresh = lua_toboolean(L, 5); auto n = theNet(); if (!n) { lua_pushinteger(L, 0); return 1; } Lock l; if (!mem || mem->node.size() != n->N) { lua_pushinteger(L, 0); return 1; }
    if (fresh) { lastV = -1; moved = 0; } else moved += hypotf(hypotf(x - lastP[0], z - lastP[2]), y - lastP[1]); lastP[0] = x; lastP[1] = y; lastP[2] = z;
    int v = n->at(x, y, z, .75f, .8f, a, nullptr); if (v < 0 && n->bound) v = n->at(x, y, z, .75f, .8f, a, nullptr, true); if (v < 0) { lua_pushinteger(L, 0); return 1; }
    auto mark = [&](uint32_t u) { uint8_t q = mem->node[u]; if (q != 1) { mem->node[u] = 1; if (!(q & 1)) walked++; changed = dirty = true; } }; auto spot = [&](uint32_t u) { mark(u); if (u < n->G) for (int d = 0; d < 4; d++) { int k = n->nbr(u, d); if (k >= 0 && n->cost[k] < 40 && !(mem->node[k] & 1)) mark(k); } };
    int was = lastV; float way = moved; if (was == v) { moved = 0; lua_pushinteger(L, 1); return 1; } lastV = v; moved = 0; if (was < 0) { spot(v); lua_pushinteger(L, 4); return 1; }
    std::vector<uint32_t> p; if (n->straight(was, v, &p)) { for (auto u : p) spot(u); spot(v); lua_pushinteger(L, 1); return 1; }
    auto f = nav::close(*n, was, v, way * 1.7f + 2.5f); if (f.ok && f.len > way * 1.25 + 1.5) { spot(v); lua_pushinteger(L, 1); return 1; }      // (longer than what you really went: some other way, say nothing about it)
    if (f.ok) { for (auto u : f.nodes) spot(u); int c = 0; for (auto i : f.links) { if (mem->link[i] != 1) { mem->link[i] = 1; changed = dirty = true; } if (n->L[i].cond) c = n->L[i].cond; } lua_pushinteger(L, f.links.empty() ? 1 : 2); lua_pushinteger(L, c); return 2; }
    spot(v); lua_pushinteger(L, 3); lua_pushinteger(L, was); lua_pushinteger(L, v); lua_pushnumber(L, way); return 4; }
// NAV.learn(from, to, cost, kind): a way I didn't know, once you got over it alive
int l_learn(lua_State* L) {
    lua_Integer a = luaL_checkinteger(L, 1), b = luaL_checkinteger(L, 2); float c = F(3); int k = (int)luaL_optinteger(L, 4, 11); auto n = theNet(); Lock l; if (!n || !mem || mem->node.size() != n->N || a < 0 || b < 0 || a >= n->N || b >= n->N || a == b || mem->own.size() > 20000) return 0; if (n->blk[a] != n->blk[b] && !strncmp(n->B[n->blk[a]].h.area, n->B[n->blk[b]].h.area, 8)) return 0;      // (two states of one level: nothing new)
    for (size_t i = 0; i < mem->own.size(); i++) { auto& o = mem->own[i]; if (hypotf(n->x(o.a) - n->x(a), n->z(o.a) - n->z(a)) < 1.6f && hypotf(n->x(o.b) - n->x(b), n->z(o.b) - n->z(b)) < 1.6f && fabsf(n->y(o.a) - n->y(a)) < 1 && fabsf(n->y(o.b) - n->y(b)) < 1) { mem->bad[i] = 0; o.cost = std::min(o.cost, c); changed = dirty = true; lua_pushboolean(L, false); return 1; } }
    mem->add({(uint32_t)a, (uint32_t)b, 0, (uint8_t)k, 0, c}); changed = dirty = true; lua_pushboolean(L, true); return 1; }
// NAV.stuck(x, y, z, area, {x, y, z, kind of the next points ...}): this piece of the line can't be walked. -> what was marked
int l_stuck(lua_State* L) {
    float x = F(1), z = F(3); const char* a = luaL_optstring(L, 4, ""); luaL_checktype(L, 5, LUA_TTABLE); auto n = theNet(); Lock l; if (!n || !mem || mem->node.size() != n->N) return 0; int c = (int)lua_rawlen(L, 5) / 4; std::vector<std::array<float, 4>> P; for (int i = 0; i < c; i++) { std::array<float, 4> q; for (int k = 0; k < 4; k++) { lua_rawgeti(L, 5, i * 4 + k + 1); q[k] = (float)lua_tonumber(L, -1); lua_pop(L, 1); } P.push_back(q); }
    const char* what = "nothing"; auto near_ = [&](uint32_t v, const std::array<float, 4>& q) { return hypotf(n->x(v) - q[0], n->z(v) - q[2]) < .8f && fabsf(n->y(v) - q[1]) < 1; };
    for (int i = 0; i + 1 < c; i++) if (P[i][3] > 0) {      // a link: that one
        for (size_t k = 0; k < mem->own.size(); k++) if (near_(mem->own[k].a, P[i]) && near_(mem->own[k].b, P[i + 1])) { mem->bad[k] = 2; what = "a way of your own"; } for (uint32_t k = 0; k < n->L.size(); k++) { auto& o = n->L[k]; if ((near_(o.a, P[i]) && near_(o.b, P[i + 1])) || (o.both && near_(o.b, P[i]) && near_(o.a, P[i + 1]))) { if (!(mem->link[k] & 1)) { mem->link[k] = 2; what = "a link"; } } }
        if (what[0] == 'a') { changed = dirty = true; lua_pushstring(L, what); return 1; } }
    for (int i = 0; i < c; i++) { float d = hypotf(P[i][0] - x, P[i][2] - z); if (d < .7f || d > 3.6f) continue; int v = n->at(P[i][0], P[i][1], P[i][2], .5f, .8f, a, nullptr, true); if (v < 0) continue; auto bad = [&](uint32_t u) { if (!(mem->node[u] & 1)) { mem->node[u] = 2; what = "ground"; } }; bad(v); if ((uint32_t)v < n->G) for (int e = 0; e < 4; e++) { int k = n->nbr(v, e); if (k >= 0) bad(k); } }
    changed = dirty = true; lua_pushstring(L, what); return 1; }
// NAV.walked() -> places you walked, ways of your own
int l_walked(lua_State* L) { if (!th) return 0; Lock l; if (!mem) return 0; lua_pushinteger(L, walked); lua_pushinteger(L, (lua_Integer)mem->own.size()); return 2; }
int l_use(lua_State* L) { bool v = lua_toboolean(L, 1); start(); Lock l; using_ = v; lastV = -1; moved = 0; return 0; }
int l_forget(lua_State* L) { if (!th) return 0; Lock l; if (mem && net) { mem->fit(*net); walked = 0; changed = dirty = true; lastV = -1; } return 0; }
int l_keep(lua_State* L) { if (th) keep(); return 0; }
int l_busy(lua_State* L) { bool b = busy != 0; if (th) { Lock l; b = b || loading; for (auto& t : todo) b = b || t; } lua_pushboolean(L, b); return 1; }
}
void openNav(lua_State* L) { static const luaL_Reg f[] = {{"open", l_open}, {"ready", l_ready}, {"go", l_go}, {"state", l_state}, {"way", l_way}, {"dist", l_dist}, {"drop", l_drop}, {"blocks", l_blocks}, {"busy", l_busy}, {"memory", l_memory}, {"tread", l_tread}, {"learn", l_learn}, {"stuck", l_stuck}, {"walked", l_walked}, {"forget", l_forget}, {"keep", l_keep}, {"use", l_use}, {nullptr, nullptr}}; luaL_newlib(L, f); lua_setglobal(L, "NAV"); }
void stopNav() { if (!th) return; quit = 1; { Lock l; for (auto& d : doing) if (d) d->stop = 1; } SetEvent(wake); WaitForSingleObject(th, 1500); keep(); }
