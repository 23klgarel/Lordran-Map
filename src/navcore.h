// finding the way: one walking graph of the whole world (made by read/nav_export.py), worked out backwards from the goal,
// so that following it from wherever you stand costs nothing. No Windows in here: read/navtest.cpp uses it too.
#pragma once
#include <vector>
#include <array>
#include <string>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <algorithm>
#include <functional>
#include <memory>
#include <unordered_map>
namespace nav {
#pragma pack(push, 1)
struct Head { char m[8]; uint32_t blocks, nodes, extra, links, conds; };
struct BHead { char area[8], name[8]; float X0, Z0; uint32_t NX, NZ, N; };
struct Link { uint32_t a, b; uint16_t cond; uint8_t kind, both; float cost; };
#pragma pack(pop)
constexpr float S = .5f; constexpr uint32_t FAR_ = 0xFFFFFFFFu;
struct Block { BHead h; uint32_t at; std::vector<uint32_t> off; std::vector<uint32_t> first; };     // first: per cell (gx*NZ+gz) where its nodes begin
struct Net {
    std::vector<Block> B; std::vector<int16_t> Y; std::vector<uint16_t> Z, nb; std::vector<uint8_t> cost; std::vector<uint32_t> cell; std::vector<float> P; std::vector<Link> L; std::vector<uint32_t> in, inAt; uint32_t N = 0, G = 0, conds = 0; std::vector<uint8_t> blk; std::vector<uint64_t> beside; std::vector<std::array<int16_t, 8>> adj; bool near_ = false;      // adj: the places around a place as steps in the list, straight ones first, then the corners (0: none); near_: all steps are small enough for that. beside: per level the levels you can walk into from it (levels lie over each other in space, so a place always belongs to one)
    static constexpr int dx[4] = {1, -1, 0, 0}, dz[4] = {0, 0, 1, -1};
    bool load(const uint8_t* p, size_t n) {
        if (n < sizeof(Head)) return false; Head h; memcpy(&h, p, sizeof h); if (memcmp(h.m, "DSRNAV1", 8) || h.blocks < 1 || h.blocks > 200 || h.nodes > 20000000) return false;
        size_t at = sizeof h, body = sizeof h + h.blocks * sizeof(BHead); if (n < body) return false; N = h.nodes; G = N - h.extra; conds = h.conds; Y.reserve(G); Z.reserve(G); nb.reserve(G); cost.reserve(G); cell.reserve(G); blk.reserve(N); B.resize(h.blocks);
        for (uint32_t i = 0; i < h.blocks; i++) { Block& b = B[i]; memcpy(&b.h, p + at, sizeof(BHead)); at += sizeof(BHead); size_t need = (b.h.NX + 1) * 4 + (size_t)b.h.N * 7; need += (4 - (body + need) % 4) % 4; if ((size_t)b.h.NX * b.h.NZ > 100000000 || body + need > n) return false;
            const uint8_t* q = p + body; b.at = (uint32_t)Y.size(); b.off.resize(b.h.NX + 1); memcpy(b.off.data(), q, (b.h.NX + 1) * 4); q += (b.h.NX + 1) * 4; size_t o = Y.size(); Z.resize(o + b.h.N); memcpy(&Z[o], q, b.h.N * 2); q += b.h.N * 2; Y.resize(o + b.h.N); memcpy(&Y[o], q, b.h.N * 2); q += b.h.N * 2; nb.resize(o + b.h.N); memcpy(&nb[o], q, b.h.N * 2); q += b.h.N * 2; cost.resize(o + b.h.N); memcpy(&cost[o], q, b.h.N); body += need;
            if (b.off[b.h.NX] != b.h.N) return false; b.first.assign((size_t)b.h.NX * b.h.NZ + 1, 0); cell.resize(o + b.h.N); blk.resize(o + b.h.N, (uint8_t)i);
            for (uint32_t x = 0; x < b.h.NX; x++) for (uint32_t k = b.off[x]; k < b.off[x + 1]; k++) { if (k >= b.h.N || Z[o + k] >= b.h.NZ) return false; uint32_t c = x * b.h.NZ + Z[o + k]; cell[o + k] = c; b.first[c + 1]++; }
            for (size_t c = 1; c < b.first.size(); c++) b.first[c] += b.first[c - 1]; }
        if (Y.size() != G || body + h.extra * 16 + (size_t)h.links * sizeof(Link) != n) return false;
        P.resize(h.extra * 4); memcpy(P.data(), p + body, h.extra * 16); body += h.extra * 16; L.resize(h.links); memcpy(L.data(), p + body, h.links * sizeof(Link)); for (uint32_t i = 0; i < h.extra; i++) { uint8_t a = 0; for (size_t j = 0; j < B.size(); j++) if (!B[j].h.name[0]) { if (a == (uint8_t)P[i * 4 + 3]) { blk.push_back((uint8_t)j); break; } a++; } }
        if (blk.size() != N) return false;
        for (uint32_t v = 0; v < G; v++) for (int d = 0; d < 4; d++) if (((nb[v] >> (4 * d)) & 15) && nbr(v, d) < 0) nb[v] &= ~(15 << (4 * d));
        inAt.assign((size_t)N + 1, 0); for (auto& l : L) { if (l.a >= N || l.b >= N || l.cond >= conds) return false; inAt[l.b + 1]++; if (l.both) inAt[l.a + 1]++; } for (uint32_t i = 0; i < N; i++) inAt[i + 1] += inAt[i];
        in.resize(inAt[N]); std::vector<uint32_t> w(inAt.begin(), inAt.end() - 1); for (uint32_t i = 0; i < L.size(); i++) { in[w[L[i].b]++] = i; if (L[i].both) in[w[L[i].a]++] = i; }
        beside.assign(B.size(), 0); for (size_t i = 0; i < B.size(); i++) beside[i] = 1ull << (i & 63); for (auto& l : L) if (blk[l.a] != blk[l.b] && l.kind == 0) beside[blk[l.a]] |= 1ull << (blk[l.b] & 63), beside[blk[l.b]] |= 1ull << (blk[l.a] & 63);
        adj.resize(G); near_ = true; for (uint32_t v = 0; v < G && near_; v++) { int32_t a[8]; around(v, a); for (int k = 0; k < 8; k++) { int64_t q = a[k] < 0 ? 0 : (int64_t)a[k] - v; if (q > 32767 || q < -32768 || (a[k] >= 0 && !q)) { near_ = false; break; } adj[v][k] = (int16_t)q; } }
        if (!near_) { adj.clear(); adj.shrink_to_fit(); }
        return true; }
    int nbr(uint32_t v, int d) const { if (v >= G) return -1; int s = (nb[v] >> (4 * d)) & 15; if (!s) return -1; const Block& b = B[blk[v]]; int64_t c = (int64_t)cell[v] + dx[d] * (int64_t)b.h.NZ + dz[d]; if (c < 0 || c + 1 >= (int64_t)b.first.size()) return -1; uint32_t u = b.first[c] + s - 1; return u < b.first[c + 1] ? (int)(b.at + u) : -1; }
    void around(uint32_t v, int32_t* a) const { for (int d = 0; d < 4; d++) a[d] = nbr(v, d); int k = 4; for (int e = 0; e < 2; e++) for (int f = 2; f < 4; f++, k++) { int u = a[e] >= 0 && a[f] >= 0 ? nbr(a[e], f) : -1; a[k] = u >= 0 && u == nbr(a[f], e) ? u : -1; } }
    float x(uint32_t v) const { if (v >= G) return P[(v - G) * 4]; const Block& b = B[blk[v]]; return b.h.X0 + (cell[v] / b.h.NZ) * S; }
    float z(uint32_t v) const { if (v >= G) return P[(v - G) * 4 + 2]; const Block& b = B[blk[v]]; return b.h.Z0 + (cell[v] % b.h.NZ) * S; }
    float y(uint32_t v) const { return v >= G ? P[(v - G) * 4 + 1] : Y[v] / 32.f + (int8_t)B[blk[v]].h.area[7] * 32.f; }        // area[7]: how high the whole area lies, in steps of 32 m (the Kiln: 1560 m)
    // the best place close to a point; good(v) says whether a place counts, area: "" = any
    bool bound = true;                      // keep to the area: levels can lie over each other (Dark Souls 2)
    int at(float px, float py, float pz, float r, float dy, const char* area, const std::function<bool(uint32_t)>& good, bool wide = false) const {
        int best = -1; float bd = 1e9f; uint64_t may = ~0ull; if (area && area[0]) { may = 0; for (size_t i = 0; i < B.size(); i++) if (!strncmp(area, B[i].h.area, 6)) may |= wide && bound ? beside[i] : 1ull << (i & 63); }
        for (auto& b : B) { if (!(may >> ((&b - &B[0]) & 63) & 1)) continue; int a = (int)floorf((px - b.h.X0) / S + .5f), c = (int)floorf((pz - b.h.Z0) / S + .5f), n = (int)(r / S) + 1; if (a + n < 0 || c + n < 0 || a - n >= (int)b.h.NX || c - n >= (int)b.h.NZ) continue;
            for (int i = std::max(0, a - n); i <= std::min((int)b.h.NX - 1, a + n); i++) for (int j = std::max(0, c - n); j <= std::min((int)b.h.NZ - 1, c + n); j++) { uint32_t q = (uint32_t)i * b.h.NZ + j; for (uint32_t k = b.first[q]; k < b.first[q + 1]; k++) { uint32_t v = b.at + k; float d = fabsf(y(v) - py), hz = hypotf(x(v) - px, z(v) - pz); if (d > dy || hz > r) continue; float e = d * 1.5f + hz + (cost[v] > 24 ? .25f : 0); if (e < bd && (!good || good(v))) bd = e, best = (int)v; } } }
        for (uint32_t v = G; v < N; v++) { if (bound && !(may >> (blk[v] & 63) & 1)) continue; float d = fabsf(y(v) - py), hz = hypotf(x(v) - px, z(v) - pz); if (d > dy || hz > r) continue; float e = d * 1.5f + hz + .3f; if (e < bd && (!good || good(v))) bd = e, best = (int)v; }
        return best; }
    // everything you can get to from a place, with all doors open
    std::vector<uint8_t> reach;
    void flood(uint32_t from) {
        std::vector<uint32_t> outAt(N + 1, 0), out; for (auto& l : L) { outAt[l.a + 1]++; if (l.both) outAt[l.b + 1]++; } for (uint32_t i = 0; i < N; i++) outAt[i + 1] += outAt[i]; out.resize(outAt[N]); { std::vector<uint32_t> w(outAt.begin(), outAt.end() - 1); for (auto& l : L) { out[w[l.a]++] = l.b; if (l.both) out[w[l.b]++] = l.a; } }
        reach.assign(N, 0); std::vector<uint32_t> q{from}; reach[from] = 1; while (!q.empty()) { uint32_t v = q.back(); q.pop_back(); auto put = [&](int u) { if (u >= 0 && !reach[u]) { reach[u] = 1; q.push_back(u); } }; if (v < G) for (int d = 0; d < 4; d++) put(nbr(v, d)); for (uint32_t k = outAt[v]; k < outAt[v + 1]; k++) put(out[k]); } }
    // can you walk straight from p to q; every place on the way goes into path
    bool straight(uint32_t p, uint32_t q, std::vector<uint32_t>* path) const {
        if (p >= G || q >= G || blk[p] != blk[q]) return false; int NZ = B[blk[p]].h.NZ, a = cell[p] / NZ, b = cell[p] % NZ, c = cell[q] / NZ, d = cell[q] % NZ, ddx = abs(c - a), ddz = abs(d - b), sx = c > a ? 0 : 1, sz = d > b ? 2 : 3, e = ddx - ddz, k = ddx + ddz; int v = (int)p; ddx *= 2; ddz *= 2; int lim = std::max(22, (int)std::max(cost[p], cost[q]));
        for (; k > 0; k--) { if (e > 0) { v = nbr(v, sx); e -= ddz; } else { v = nbr(v, sz); e += ddx; } if (v < 0) return false; if (k > 1 && cost[v] > lim) return false; if (path) path->push_back(v); }
        return (uint32_t)v == q; }
};
// ---------- where you really walked ----------
// node: 1 = you walked there, 2 = you got stuck there. link: the same for ladders, lifts, drops, doors. own: ways I didn't know, learned from you (one way each)
struct Memory {
    std::vector<uint8_t> node, link; std::vector<Link> own; std::vector<uint8_t> bad; std::unordered_map<uint32_t, std::vector<uint32_t>> into;      // into: end of an own way -> which ones
    std::vector<uint8_t> cost;               // what every place costs with what you walked, worked out once for the copy the searches use
    std::vector<uint8_t> costs(const Net& n) const { std::vector<uint8_t> c(n.G); for (uint32_t v = 0; v < n.G; v++) c[v] = (uint8_t)price(n, v); return c; }
    void fit(const Net& n) { node.assign(n.N, 0); link.assign(n.L.size(), 0); own.clear(); bad.clear(); into.clear(); }
    int add(const Link& l) { into[l.b].push_back((uint32_t)own.size()); own.push_back(l); bad.push_back(0); return (int)own.size() - 1; }
    int price(const Net& n, uint32_t v) const { uint8_t q = node[v]; int c = v < n.G ? n.cost[v] : 16; return q & 2 ? 255 : q & 1 ? std::max(8, std::min(c, 20) * 7 / 10) : c; }
    float price(const Net& n, const Link& l, uint32_t i) const { uint8_t q = link[i]; if (q & 2) return l.cost + 400; if (!(q & 1)) return l.cost; float d = hypotf(hypotf(n.x(l.a) - n.x(l.b), n.z(l.a) - n.z(l.b)), n.y(l.a) - n.y(l.b)); float fall = l.kind == 1 ? std::max(0.f, n.y(l.a) - n.y(l.b) - 2.5f) * 6 : 0; return std::min(l.cost, 1.f + .8f * d + fall); }
};
struct Found { bool ok = false; double len = 0; std::vector<uint32_t> nodes, links; };
// is there a way from p to q on what I know, no longer than most metres? (backwards from q, only a small piece of the world)
inline Found close(const Net& n, uint32_t p, uint32_t q, float most) {
    Found f; if (p == q) { f.ok = true; f.nodes = {p}; return f; } struct At { float d; int32_t next, via; }; std::unordered_map<uint32_t, At> D; std::vector<std::pair<float, uint32_t>> H; auto low = [](const std::pair<float, uint32_t>& a, const std::pair<float, uint32_t>& b) { return a.first > b.first; };
    D[q] = {0, -1, -1}; H.push_back({0, q}); size_t many = 0;
    while (H.size() && ++many < 60000) { std::pop_heap(H.begin(), H.end(), low); auto [d, v] = H.back(); H.pop_back(); if (d > D[v].d) continue; if (v == p) { f.ok = true; break; }
        auto put = [&](uint32_t u, float w, int via) { float e = d + w; if (e > most) return; auto it = D.find(u); if (it == D.end() || e < it->second.d) { D[u] = {e, (int32_t)v, via}; H.push_back({e, u}); std::push_heap(H.begin(), H.end(), low); } };
        int a[4] = {-1, -1, -1, -1}; if (v < n.G) for (int e = 0; e < 4; e++) { a[e] = n.nbr(v, e); if (a[e] >= 0) put(a[e], S, -1); }
        if (v < n.G) for (int e = 0; e < 2; e++) for (int g = 2; g < 4; g++) if (a[e] >= 0 && a[g] >= 0) { int u = n.nbr(a[e], g); if (u >= 0 && u == n.nbr(a[g], e)) put(u, S * 1.4142f, -1); }
        for (uint32_t k = n.inAt[v]; k < n.inAt[v + 1]; k++) { const Link& l = n.L[n.in[k]]; uint32_t u = l.b == v ? l.a : l.b; put(u, .2f + hypotf(hypotf(n.x(u) - n.x(v), n.z(u) - n.z(v)), n.y(u) - n.y(v)), (int)n.in[k]); } }
    if (f.ok) { f.len = D[p].d; for (int32_t u = p; u >= 0; u = D[u].next) { f.nodes.push_back(u); if (D[u].via >= 0) f.links.push_back(D[u].via); if ((uint32_t)u == q) break; } } return f; }
struct Point { float x, y, z; uint8_t kind; uint16_t cond; uint8_t blk; };
struct Job {
    std::vector<uint32_t> dist; std::vector<int32_t> next, via; int goal = -1; bool all = false; std::shared_ptr<const Memory> mem; uint32_t reached = 0; static constexpr float Q = 16.f;      // sixteenths of a metre
    // state[c]: 0 open, 1 has to be done first (allowed, but dear), 2 no way through. from: stop some way after this place was reached (-1: do everything)
    void solve(const Net& n, int g, const std::vector<uint8_t>& state, int from, volatile long* stop) {
        const Memory* m = mem && mem->node.size() == n.N && mem->link.size() == n.L.size() ? mem.get() : nullptr;
        goal = g; dist.assign(n.N, FAR_); next.assign(n.N, -1); via.assign(n.N, -1); if (g < 0) return; constexpr int RING = 1 << 15;
        struct Item { uint32_t v; int32_t next; }; std::vector<Item> pool; pool.reserve(1 << 16); int32_t spare = -1; std::vector<int32_t> head(RING, -1), tail(RING, -1);      // one row of places per sixteenth of a metre, first come first served
        auto add = [&](uint32_t s, uint32_t u) { int32_t k = spare; if (k >= 0) { spare = pool[k].next; pool[k] = {u, -1}; } else { k = (int32_t)pool.size(); pool.push_back({u, -1}); } uint32_t b = s & (RING - 1); if (tail[b] >= 0) pool[tail[b]].next = k; else head[b] = k; tail[b] = k; };
        std::vector<uint8_t> own; if (m && m->cost.size() != n.G) own = m->costs(n);
        const uint8_t* C = !m ? n.cost.data() : own.empty() ? m->cost.data() : own.data(); const int16_t* Y = n.Y.data(); uint32_t* D = dist.data(); const uint32_t G = n.G;
        D[g] = 0; add(0, g); size_t live = 1; uint32_t end = FAR_; int check = 0;
        for (uint32_t d = 0; live && d < end; d++) { const uint32_t b = d & (RING - 1); int32_t i = head[b]; head[b] = tail[b] = -1; if (!(++check & 1023) && stop && *stop) return;
            while (i >= 0) { const uint32_t v = pool[i].v; const int32_t after = pool[i].next; pool[i].next = spare; spare = i; i = after; live--; if (D[v] != d) continue; reached++; if ((int)v == from && end == FAR_) end = d + (uint32_t)(140 * Q);
                auto put = [&](uint32_t u, float w, int vi) { uint32_t s = d + std::max(1u, (uint32_t)std::min(w * Q, (float)(RING - 2))); if (s < D[u]) { D[u] = s; next[u] = (int32_t)v; via[u] = vi; add(s, u); live++; } };
                if (v < G) { int32_t a[8]; if (n.near_) { const auto& q = n.adj[v]; for (int e = 0; e < 8; e++) a[e] = q[e] ? (int32_t)v + q[e] : -1; } else n.around(v, a); const int cv = C[v], y = Y[v];
                    for (int e = 0; e < 4; e++) if (a[e] >= 0) put(a[e], S * (cv + C[a[e]]) / 32.f + abs(y - Y[a[e]]) / 64.f, -1);
                    for (int e = 4; e < 8; e++) if (a[e] >= 0) put(a[e], S * 1.4142f * (cv + C[a[e]]) / 32.f + abs(y - Y[a[e]]) / 64.f, -1); }
                for (uint32_t k = n.inAt[v]; k < n.inAt[v + 1]; k++) { uint32_t li = n.in[k]; const Link& l = n.L[li]; uint8_t st = l.cond < state.size() ? state[l.cond] : 0; if (st == 2) continue; uint32_t u = l.b == v ? l.a : l.b; put(u, (m ? m->price(n, l, li) : l.cost) + (st == 1 ? 900.f : 0), (int)li); }
                if (m && m->own.size()) { auto it = m->into.find(v); if (it != m->into.end()) for (uint32_t o : it->second) if (m->bad[o] < 2) put(m->own[o].a, m->own[o].cost, (int)(n.L.size() + o)); } } }
        all = end == FAR_; }
    int stand(const Net& n, float x, float y, float z, const char* area) const { int v = -1; for (float r : {1.0f, 2.0f, 4.0f, 7.0f}) { v = n.at(x, y, z, r, r < 1.5f ? 1.1f : 2.2f, area, [&](uint32_t q) { return dist[q] != FAR_; }, r < 2.5f); if (v >= 0) break; } return v; }
    // the way from a place: a point every half metre; kind and cond of a point tell how you get to the next one
    bool way(const Net& n, int v, size_t most, std::vector<Point>& out, double& len) const {
        len = 0; if (v < 0 || dist[v] == FAR_) return false; std::vector<uint32_t> p; std::vector<int32_t> w; for (int u = v; u >= 0 && p.size() < 200000; u = next[u]) { p.push_back(u); w.push_back(via[u]); if (u == goal) break; }
        auto add = [&](float x, float y, float z, int kind, int cond, int b) { if (!out.empty()) { auto& q = out.back(); len += hypot(hypot(q.x - x, q.z - z), q.y - y); } out.push_back({x, y, z, (uint8_t)kind, (uint16_t)cond, (uint8_t)b}); };
        size_t i = 0; std::vector<uint32_t> line; while (i < p.size() && out.size() < most) { uint32_t a = p[i]; if (i + 1 >= p.size()) { add(n.x(a), n.y(a), n.z(a), 0, 0, n.blk[a]); break; }
            if (w[i] >= 0) { const Link& l = (size_t)w[i] < n.L.size() ? n.L[w[i]] : mem->own[w[i] - n.L.size()]; add(n.x(a), n.y(a), n.z(a), l.kind + 1, l.cond, n.blk[a]); i++; continue; }
            size_t e = i + 1, lim = i + 1; while (lim + 1 < p.size() && w[lim] < 0 && lim - i < 44) lim++;
            for (size_t t = lim; t > i + 1; t = i + (t - i) * 3 / 4) if (n.straight(a, p[t], nullptr)) { e = t; break; }
            while (e < lim && n.straight(a, p[e + 1], nullptr)) e++;
            if (e > i + 1) { line.clear(); n.straight(a, p[e], &line); float x0 = n.x(a), z0 = n.z(a), x1 = n.x(p[e]), z1 = n.z(p[e]), L2 = std::max(.01f, (x1 - x0) * (x1 - x0) + (z1 - z0) * (z1 - z0)); float last = 0; add(x0, n.y(a), z0, 0, 0, n.blk[a]);
                for (uint32_t q : line) { float t = ((n.x(q) - x0) * (x1 - x0) + (n.z(q) - z0) * (z1 - z0)) / L2; if ((t - last) * sqrtf(L2) < .45f || t > .995f) continue; last = t; add(x0 + (x1 - x0) * t, n.y(q), z0 + (z1 - z0) * t, 0, 0, n.blk[q]); } }
            else add(n.x(a), n.y(a), n.z(a), 0, 0, n.blk[a]);
            i = e; }
        for (; i + 1 < p.size(); i++) len += .96 * hypot(hypot(n.x(p[i]) - n.x(p[i + 1]), n.z(p[i]) - n.z(p[i + 1])), n.y(p[i]) - n.y(p[i + 1]));      // (more than was asked for: only its length)
        return true; }
};
}
