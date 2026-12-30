// The map in 3D: an area is loaded in the background (triangles, height of every floor, the painted pictures) and drawn with the
// graphics card, straight from above or tilted. What is on it (markers, names) is not known here.
#include "host.h"
#include <d3d11_1.h>
#include <dxgi1_3.h>
#include <d2d1_1.h>
#include <d2d1_1helper.h>
#include <d3dcompiler.h>
#include <wincodec.h>
#include <algorithm>
#include <deque>
#include "scene_hlsl.h"        // the shaders as text, and ready-made (both written by build.sh)
#include "scene_ready.h"

ID3D11Device* gfxDevice(); ID3D11DeviceContext* gfxContext(); ID2D1DeviceContext* gfxPainter(); bool gfxPainting(); bool gfxSoftware();
template <typename T> static void drop(T*& p) { if (p) { p->Release(); p = nullptr; } }

struct Consts { float R[4], U[4], F[4], Mid[4], Org[4], Ext[4], Map[4], Hgt[4], Px[4], Tp[4], Look[4], Look2[4], Mat[96][4]; };
static Consts K;
static ID3D11Device* dev; static ID3D11DeviceContext* dc;
static ID3D11VertexShader *vsSolid, *vsAbove, *vsFull; static ID3D11PixelShader *psAbove, *psDepth, *psSolid, *psFlat, *psJoin;
static ID3D11InputLayout* layout; static ID3D11Buffer* cb; static ID3D11SamplerState *linear, *point_; static ID3D11RasterizerState* raster;
static ID3D11DepthStencilState *dsOff, *dsWrite, *dsEqual; static ID3D11BlendState *blOff, *blOver, *blNone;
static ID3D11Texture2D* abTex; static ID3D11RenderTargetView* abRt; static ID3D11ShaderResourceView* abSrv; static ID3D11DepthStencilView* abDs; static const int AB = 2048;
static int g_state = 0;        // 0 not tried, 1 fine, -1 not possible here (the map is then drawn flat, without this file)

// ---------------------------------------------------------------- areas, loaded in the background
struct Page { int state = 0; int w = 0, h = 0; ID3D11ShaderResourceView* pic = nullptr; ID3D11ShaderResourceView* hgt = nullptr; std::vector<uint16_t> ht; int hw = 0, hh = 0; bool want = false; };      // state: 0 not there, 1 being read, 2 there, -1 broken
struct Entry { char name[16]; uint32_t at, size; };
struct World { bool turned = false; uint32_t first = 0;      /* size of <area>.map; what lies behind that is in <area>.map.2 */ std::vector<float> tri; std::vector<uint32_t> sq, st; int sx = 0, sz = 0; std::vector<Entry> pack; std::wstring base; volatile LONG state = 0; int pages = 0, main = 0, tris = 0; float org[3], ext[3], x0, z1, cell, lo, hi; ID3D11Buffer *vb = nullptr, *ib = nullptr; Page pg[12]; volatile bool gone = false; float mapw = 0, maph = 0; };
static std::vector<World*> worlds(1, nullptr);
static CRITICAL_SECTION lock; static HANDLE wake, worker; static std::deque<std::pair<World*, int>> jobs; static std::vector<World*> grave;       // page -1: the area itself

static bool readFile(const std::wstring& p, std::vector<uint8_t>& o) {
    HANDLE f = CreateFileW(p.c_str(), GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, nullptr, OPEN_EXISTING, 0, nullptr); if (f == INVALID_HANDLE_VALUE) return false;
    LARGE_INTEGER n; GetFileSizeEx(f, &n); o.resize((size_t)n.QuadPart); DWORD g = 0; bool ok = n.QuadPart < 400000000 && ReadFile(f, o.data(), (DWORD)o.size(), &g, nullptr) && g == o.size(); CloseHandle(f); return ok;
}
// one area is one file, <area>.map: a list of what is in it, then the things themselves. (loose files work as well, for testing)
static bool openPack(World* w) {
    HANDLE f = CreateFileW((w->base + L".map").c_str(), GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, nullptr, OPEN_EXISTING, 0, nullptr); if (f == INVALID_HANDLE_VALUE) return false;
    LARGE_INTEGER n; GetFileSizeEx(f, &n); struct { char id[8]; uint32_t count, total; } h = {}; DWORD g = 0; bool ok = ReadFile(f, &h, 16, &g, nullptr) && g == 16 && !memcmp(h.id, "DSRMAP1", 8) && h.count < 100; w->first = (uint32_t)n.QuadPart;
    if (ok && h.total != w->first) { WIN32_FILE_ATTRIBUTE_DATA a = {}; ok = GetFileAttributesExW((w->base + L".map.2").c_str(), GetFileExInfoStandard, &a) && w->first + a.nFileSizeLow == h.total + 16; }      // (the second piece begins with 16 bytes of its own: "DSRMAP2")
    if (ok) { w->pack.resize(h.count); ok = ReadFile(f, w->pack.data(), h.count * sizeof(Entry), &g, nullptr) && g == h.count * sizeof(Entry); }
    CloseHandle(f); if (!ok) { w->pack.clear(); logf("map: %s.map is not complete", narrow(w->base).c_str()); } return ok;
}
static bool readPart(World* w, const char* name, std::vector<uint8_t>& o) {
    if (w->pack.empty()) return readFile(w->base + widen(name), o);
    for (auto& e : w->pack) if (!strncmp(e.name, name, 16)) {
        bool two = e.at >= w->first; HANDLE f = CreateFileW((w->base + (two ? L".map.2" : L".map")).c_str(), GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, nullptr, OPEN_EXISTING, 0, nullptr); if (f == INVALID_HANDLE_VALUE) return false;
        o.resize(e.size); DWORD g = 0; bool ok = SetFilePointer(f, (LONG)(two ? e.at - w->first + 16 : e.at), nullptr, FILE_BEGIN) != INVALID_SET_FILE_POINTER && ReadFile(f, o.data(), e.size, &g, nullptr) && g == e.size; CloseHandle(f); return ok;
    }
    return false;
}
static bool decode(IWICImagingFactory* f, World* wo, const char* name, REFWICPixelFormatGUID want, int bpp, std::vector<uint8_t>& px, int& W, int& H) {
    std::vector<uint8_t> raw; if (!readPart(wo, name, raw)) { logf("map: %s%s is missing", narrow(wo->base).c_str(), name); return false; }
    IWICStream* st = nullptr; if (FAILED(f->CreateStream(&st)) || FAILED(st->InitializeFromMemory(raw.data(), (DWORD)raw.size()))) { drop(st); return false; }
    IWICBitmapDecoder* d = nullptr; IWICBitmapFrameDecode* fr = nullptr; IWICFormatConverter* c = nullptr; bool ok = false; UINT w = 0, h = 0;
    HRESULT r = f->CreateDecoderFromStream(st, nullptr, WICDecodeMetadataCacheOnDemand, &d);
    if (SUCCEEDED(r)) r = d->GetFrame(0, &fr);
    if (SUCCEEDED(r)) r = f->CreateFormatConverter(&c);
    if (SUCCEEDED(r)) r = c->Initialize(fr, want, WICBitmapDitherTypeNone, nullptr, 0, WICBitmapPaletteTypeCustom);
    if (SUCCEEDED(r)) r = c->GetSize(&w, &h);
    if (SUCCEEDED(r) && w && h && w <= 16384 && h <= 16384) { px.resize((size_t)w * h * bpp); W = (int)w; H = (int)h; ok = SUCCEEDED(c->CopyPixels(nullptr, w * bpp, (UINT)px.size(), px.data())); }
    if (!ok) logf("map: %s%s can't be read (0x%08lx)", narrow(wo->base).c_str(), name, (unsigned long)r);
    drop(c); drop(fr); drop(d); drop(st); return ok;
}
// the picture with all its smaller sizes, made here so the drawing never has to wait for it
static ID3D11ShaderResourceView* picture(std::vector<uint8_t>& px, int w, int h) {
    std::vector<std::vector<uint8_t>> lev; std::vector<D3D11_SUBRESOURCE_DATA> sd; int W = w, H = h; lev.reserve(16); sd.push_back({px.data(), (UINT)w * 4, 0});
    while (W > 1 || H > 1) {
        const uint8_t* s = lev.empty() ? px.data() : lev.back().data(); int w2 = std::max(1, W / 2), h2 = std::max(1, H / 2); lev.emplace_back((size_t)w2 * h2 * 4); uint8_t* o = lev.back().data();
        for (int y = 0; y < h2; y++) { const uint8_t *a = s + (size_t)std::min(H - 1, y * 2) * W * 4, *b = s + (size_t)std::min(H - 1, y * 2 + 1) * W * 4; uint8_t* q = o + (size_t)y * w2 * 4;
            if (W >= 2) for (int x = 0; x < w2 * 4; x += 4) for (int k = 0; k < 4; k++) q[x + k] = (uint8_t)((a[x * 2 + k] + a[x * 2 + 4 + k] + b[x * 2 + k] + b[x * 2 + 4 + k] + 2) >> 2);
            else for (int k = 0; k < 4; k++) q[k] = (uint8_t)((a[k] + b[k] + 1) >> 1); }
        W = w2; H = h2; sd.push_back({o, (UINT)W * 4, 0});
    }
    D3D11_TEXTURE2D_DESC t = {}; t.Width = w; t.Height = h; t.MipLevels = (UINT)sd.size(); t.ArraySize = 1; t.Format = DXGI_FORMAT_B8G8R8A8_UNORM; t.SampleDesc.Count = 1; t.Usage = D3D11_USAGE_IMMUTABLE; t.BindFlags = D3D11_BIND_SHADER_RESOURCE;
    ID3D11Texture2D* x = nullptr; ID3D11ShaderResourceView* v = nullptr; HRESULT r = dev->CreateTexture2D(&t, sd.data(), &x); if (SUCCEEDED(r)) r = dev->CreateShaderResourceView(x, nullptr, &v);
    if (FAILED(r)) logf("map: no room for a picture of %d x %d (0x%08lx)", w, h, (unsigned long)r);
    drop(x); return v;
}
// a wall between a high and a low floor is cut at the height of the high one. (without this the cut jumps between the two along the wall)
static void cutLine(std::vector<uint16_t>& a, int w, int h) {
    const int R = 2; const uint16_t FLOOR = 250 * 257; size_t n = (size_t)w * h; std::vector<uint16_t> row(n), top(n); std::vector<uint8_t> edge(n, 0);
    for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) { uint16_t m = 0; for (int k = std::max(0, x - R); k <= std::min(w - 1, x + R); k++) m = std::max(m, a[((size_t)y * w + k) * 2]); row[(size_t)y * w + x] = m; }
    for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) { uint16_t m = 0; for (int k = std::max(0, y - R); k <= std::min(h - 1, y + R); k++) m = std::max(m, row[(size_t)k * w + x]); top[(size_t)y * w + x] = m; }
    for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) if (a[((size_t)y * w + x) * 2 + 1] < FLOOR) for (int v = std::max(0, y - 2); v <= std::min(h - 1, y + 2); v++) for (int u = std::max(0, x - 2); u <= std::min(w - 1, x + 2); u++) edge[(size_t)v * w + u] = 1;
    std::vector<float> f(n), g(n); for (size_t i = 0; i < n; i++) f[i] = edge[i] ? top[i] : a[i * 2];
    // and softly from one height to the other, so the edge of the cut is a line and no saw
    for (int pass = 0; pass < 2; pass++) {
        for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) { float m = 0; for (int k = -R; k <= R; k++) m += f[(size_t)y * w + std::max(0, std::min(w - 1, x + k))]; g[(size_t)y * w + x] = m / (2 * R + 1); }
        for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) { size_t i = (size_t)y * w + x; if (!edge[i]) continue; float m = 0; for (int k = -R; k <= R; k++) m += g[(size_t)std::max(0, std::min(h - 1, y + k)) * w + x]; f[i] = m / (2 * R + 1); }
    }
    for (size_t i = 0; i < n; i++) if (edge[i]) a[i * 2] = (uint16_t)std::max((float)a[i * 2] * (a[i * 2 + 1] >= FLOOR ? 1.f : 0.f), std::min(65535.f, f[i]));
}
static bool loadArea(IWICImagingFactory* f, World* w) {
    openPack(w); std::vector<uint8_t> b; if (!readPart(w, ".world", b) || b.size() < 96 || memcmp(b.data(), "DSRWORL1", 8)) { logf("map: %s.world is missing or broken", narrow(w->base).c_str()); return false; }
    const float* g = (const float*)(b.data() + 8); memcpy(w->org, g, 12); memcpy(w->ext, g + 3, 12); w->x0 = g[6]; w->z1 = g[7]; w->cell = g[8]; w->lo = g[9]; w->hi = g[10];
    const int32_t* n = (const int32_t*)(b.data() + 56); int nv = n[0], ni = n[1]; w->pages = std::min(12, n[2]); w->main = n[3]; w->tris = ni / 3;
    if (nv <= 0 || ni <= 0 || b.size() != 72 + (size_t)nv * 8 + (size_t)ni * 4) { logf("map: %s.world has the wrong size", narrow(w->base).c_str()); return false; }
    // the ground of Dark Souls 2 is wound the other way round: without this every floor is seen from below
    if (w->turned) { uint32_t* f = (uint32_t*)(b.data() + 72 + (size_t)nv * 8); for (int i = 0; i + 2 < ni; i += 3) std::swap(f[i + 1], f[i + 2]); }
    D3D11_BUFFER_DESC d = {}; d.Usage = D3D11_USAGE_IMMUTABLE; d.ByteWidth = nv * 8; d.BindFlags = D3D11_BIND_VERTEX_BUFFER; D3D11_SUBRESOURCE_DATA s = {b.data() + 72, 0, 0}; if (FAILED(dev->CreateBuffer(&d, &s, &w->vb))) return false;
    d.ByteWidth = ni * 4; d.BindFlags = D3D11_BIND_INDEX_BUFFER; s.pSysMem = b.data() + 72 + (size_t)nv * 8; if (FAILED(dev->CreateBuffer(&d, &s, &w->ib))) return false;
    for (int i = 0; i < w->pages; i++) {
        Page& p = w->pg[i]; std::vector<uint8_t> px; if (w->gone) return false;
        char nm[16]; snprintf(nm, sizeof nm, "_%dh.png", i); if (!decode(f, w, nm, GUID_WICPixelFormat32bppBGR, 4, px, p.hw, p.hh)) return false;
        const uint8_t* q = px.data(); size_t m = (size_t)p.hw * p.hh; p.ht.resize(m * 2); for (size_t k = 0; k < m; k++) { p.ht[k * 2] = (uint16_t)(q[k * 4 + 2] << 8 | q[k * 4 + 1]); p.ht[k * 2 + 1] = (uint16_t)(q[k * 4] * 257); }
        std::vector<uint16_t> cut = p.ht; cutLine(cut, p.hw, p.hh);
        D3D11_TEXTURE2D_DESC t = {}; t.Width = p.hw; t.Height = p.hh; t.MipLevels = 1; t.ArraySize = 1; t.Format = DXGI_FORMAT_R16G16_UNORM; t.SampleDesc.Count = 1; t.Usage = D3D11_USAGE_IMMUTABLE; t.BindFlags = D3D11_BIND_SHADER_RESOURCE;
        D3D11_SUBRESOURCE_DATA sd = {cut.data(), (UINT)p.hw * 4, 0}; ID3D11Texture2D* x = nullptr; HRESULT r = dev->CreateTexture2D(&t, &sd, &x); if (SUCCEEDED(r)) r = dev->CreateShaderResourceView(x, nullptr, &p.hgt); drop(x); if (FAILED(r)) return false;
    }
    w->mapw = w->pg[0].hw * w->cell; w->maph = w->pg[0].hh * w->cell;
    // the walls once more for looking: which triangles lie over which 2 m square
    { const uint16_t* q = (const uint16_t*)(b.data() + 72); const uint32_t* f = (const uint32_t*)(b.data() + 72 + (size_t)nv * 8); int nt = ni / 3; auto& T = w->tri; T.resize((size_t)nt * 9);
      for (int i = 0; i < nt; i++) for (int k = 0; k < 3; k++) { uint32_t v = f[i * 3 + k]; if (v >= (uint32_t)nv) return false; for (int a = 0; a < 3; a++) T[i * 9 + k * 3 + a] = w->org[a] + w->ext[a] * (q[v * 4 + a] / 65535.f); }
      w->sx = (int)(w->ext[0] / 2) + 2; w->sz = (int)(w->ext[2] / 2) + 2; w->sq.assign((size_t)w->sx * w->sz + 1, 0); auto box = [&](int i, int* r) { const float* t = &T[i * 9]; float a = std::min({t[0], t[3], t[6]}), c = std::max({t[0], t[3], t[6]}), d = std::min({t[2], t[5], t[8]}), e = std::max({t[2], t[5], t[8]}); r[0] = std::max(0, (int)((a - w->org[0]) / 2)); r[1] = std::min(w->sx - 1, (int)((c - w->org[0]) / 2)); r[2] = std::max(0, (int)((d - w->org[2]) / 2)); r[3] = std::min(w->sz - 1, (int)((e - w->org[2]) / 2)); };
      int r[4]; for (int i = 0; i < nt; i++) { box(i, r); for (int x = r[0]; x <= r[1]; x++) for (int z = r[2]; z <= r[3]; z++) w->sq[(size_t)x * w->sz + z + 1]++; } for (size_t i = 1; i < w->sq.size(); i++) w->sq[i] += w->sq[i - 1];
      w->st.resize(w->sq.back()); std::vector<uint32_t> at(w->sq.begin(), w->sq.end() - 1); for (int i = 0; i < nt; i++) { box(i, r); for (int x = r[0]; x <= r[1]; x++) for (int z = r[2]; z <= r[3]; z++) w->st[at[(size_t)x * w->sz + z]++] = i; } }
    return true;
}
// how far you can see from e towards p (1 = all the way): nothing of the walls in between
static float sight(const World* w, const float* e, const float* p) {
    float d[3] = {p[0] - e[0], p[1] - e[1], p[2] - e[2]}, best = 1.f; float ox = (e[0] - w->org[0]) / 2, oz = (e[2] - w->org[2]) / 2, dx = d[0] / 2, dz = d[2] / 2; int x = (int)floorf(ox), z = (int)floorf(oz), sx = dx > 0 ? 1 : -1, sz = dz > 0 ? 1 : -1;
    float tx = fabsf(dx) < 1e-9f ? 1e9f : ((dx > 0 ? x + 1 - ox : ox - x) / fabsf(dx)), tz = fabsf(dz) < 1e-9f ? 1e9f : ((dz > 0 ? z + 1 - oz : oz - z) / fabsf(dz)), ax = fabsf(dx) < 1e-9f ? 1e9f : 1 / fabsf(dx), az = fabsf(dz) < 1e-9f ? 1e9f : 1 / fabsf(dz), t = 0;
    for (int n = 0; n < 400 && t <= best; n++) {
        if (x >= 0 && z >= 0 && x < w->sx && z < w->sz) { size_t c = (size_t)x * w->sz + z; for (uint32_t k = w->sq[c]; k < w->sq[c + 1]; k++) { const float* q = &w->tri[(size_t)w->st[k] * 9];
            float u[3] = {q[3] - q[0], q[4] - q[1], q[5] - q[2]}, v[3] = {q[6] - q[0], q[7] - q[1], q[8] - q[2]}, h[3] = {d[1] * v[2] - d[2] * v[1], d[2] * v[0] - d[0] * v[2], d[0] * v[1] - d[1] * v[0]}, a = u[0] * h[0] + u[1] * h[1] + u[2] * h[2]; if (fabsf(a) < 1e-7f) continue;
            float g = 1 / a, s[3] = {e[0] - q[0], e[1] - q[1], e[2] - q[2]}, m = g * (s[0] * h[0] + s[1] * h[1] + s[2] * h[2]); if (m < 0 || m > 1) continue; float r[3] = {s[1] * u[2] - s[2] * u[1], s[2] * u[0] - s[0] * u[2], s[0] * u[1] - s[1] * u[0]}, o = g * (d[0] * r[0] + d[1] * r[1] + d[2] * r[2]); if (o < 0 || m + o > 1) continue;
            float hit = g * (v[0] * r[0] + v[1] * r[1] + v[2] * r[2]); if (hit > .001f && hit < best) best = hit; } }
        if (tx < tz) { t = tx; tx += ax; x += sx; } else { t = tz; tz += az; z += sz; } if (t > 1) break; }
    return best; }
static void clear(World* w) { drop(w->vb); drop(w->ib); for (auto& p : w->pg) { drop(p.pic); drop(p.hgt); } delete w; }
static DWORD WINAPI work(LPVOID) {
    CoInitializeEx(nullptr, COINIT_MULTITHREADED); IWICImagingFactory* f = nullptr; CoCreateInstance(CLSID_WICImagingFactory, nullptr, CLSCTX_INPROC_SERVER, __uuidof(IWICImagingFactory), (void**)&f);
    for (;;) {
        World* w = nullptr; int p = 0; std::vector<World*> dead;
        EnterCriticalSection(&lock); dead.swap(grave); if (!jobs.empty()) { w = jobs.front().first; p = jobs.front().second; jobs.pop_front(); } LeaveCriticalSection(&lock);
        for (auto x : dead) clear(x);                                     // only here, so nobody reads from something that is gone
        if (!w) { WaitForSingleObject(wake, dead.empty() ? INFINITE : 0); continue; }
        if (w->gone || !f) continue;
        if (p < 0) { bool ok = loadArea(f, w); InterlockedExchange(&w->state, ok ? 1 : -1); continue; }
        Page& q = w->pg[p]; if (!q.want || q.pic) continue;
        std::vector<uint8_t> px; int W = 0, H = 0; ID3D11ShaderResourceView* v = nullptr;
        char nm[16]; snprintf(nm, sizeof nm, "_%d.jpg", p); if (decode(f, w, nm, GUID_WICPixelFormat32bppBGR, 4, px, W, H)) v = picture(px, W, H);
        EnterCriticalSection(&lock); q.w = W; q.h = H; q.pic = v; q.state = v ? 2 : -1; LeaveCriticalSection(&lock);
    }
}

// ---------------------------------------------------------------- setting up
static bool g_ready = false;   // the ready-made ones: when this PC has no compiler or doesn't like the text
static ID3DBlob* compile(const char* name, const char* model) {
    if (g_ready) { for (auto& q : READY) if (!strcmp(q.name, name)) { static HRESULT(WINAPI * mk)(SIZE_T, ID3DBlob**) = nullptr; if (!mk) { HMODULE m = LoadLibraryW(L"d3dcompiler_47.dll"); if (m) mk = (HRESULT(WINAPI*)(SIZE_T, ID3DBlob**))(void*)GetProcAddress(m, "D3DCreateBlob"); } ID3DBlob* b = nullptr; if (mk && SUCCEEDED(mk(q.n, &b))) memcpy(b->GetBufferPointer(), q.p, q.n); return b; } return nullptr; }
    static pD3DCompile fn = nullptr; if (!fn) { HMODULE m = LoadLibraryW(L"d3dcompiler_47.dll"); if (m) fn = (pD3DCompile)(void*)GetProcAddress(m, "D3DCompile"); }
    if (!fn) { logf("map: the shader compiler of Windows is missing"); return nullptr; }
    ID3DBlob *b = nullptr, *e = nullptr; HRESULT r = fn(SCENE_HLSL, strlen(SCENE_HLSL), "scene", nullptr, nullptr, name, model, D3DCOMPILE_OPTIMIZATION_LEVEL2, 0, &b, &e);
    if (FAILED(r)) { logf("map: shader %s: 0x%08lx %.600s", name, (unsigned long)r, e ? (const char*)e->GetBufferPointer() : ""); drop(b); }
    drop(e); return b;
}
template <typename T, typename M> static bool shader(const char* n, const char* model, T** o, M make) { ID3DBlob* b = compile(n, model); if (!b) return false; HRESULT r = (dev->*make)(b->GetBufferPointer(), b->GetBufferSize(), nullptr, o); b->Release(); if (FAILED(r)) logf("map: shader %s is not taken (0x%08lx)", n, (unsigned long)r); return SUCCEEDED(r); }
static bool setup2();
static bool setup() {
    if (g_state) return g_state > 0;
    if (setup2()) return true;
    logf("map: trying the ready-made shaders"); g_ready = true; return setup2();
}
static bool setup2() {
    g_state = -1; dev = gfxDevice(); dc = gfxContext(); if (!dev || !dc) return false; double t0 = nowMs();
    ID3DBlob* b = compile("vsSolid", "vs_4_0"); if (!b) return false;
    D3D11_INPUT_ELEMENT_DESC el = {"POSITION", 0, DXGI_FORMAT_R16G16B16A16_UINT, 0, 0, D3D11_INPUT_PER_VERTEX_DATA, 0};
    HRESULT r = dev->CreateVertexShader(b->GetBufferPointer(), b->GetBufferSize(), nullptr, &vsSolid); if (SUCCEEDED(r)) r = dev->CreateInputLayout(&el, 1, b->GetBufferPointer(), b->GetBufferSize(), &layout); b->Release();
    if (FAILED(r)) { logf("map: the 3D can't be set up (0x%08lx)", (unsigned long)r); return false; }
    if (!shader("vsAbove", "vs_4_0", &vsAbove, &ID3D11Device::CreateVertexShader) || !shader("vsFull", "vs_4_0", &vsFull, &ID3D11Device::CreateVertexShader)) return false;
    if (!shader("psAbove", "ps_4_0", &psAbove, &ID3D11Device::CreatePixelShader) || !shader("psDepth", "ps_4_0", &psDepth, &ID3D11Device::CreatePixelShader) || !shader("psSolid", "ps_4_0", &psSolid, &ID3D11Device::CreatePixelShader) ||
        !shader("psFlat", "ps_4_0", &psFlat, &ID3D11Device::CreatePixelShader) || !shader("psJoin", "ps_4_0", &psJoin, &ID3D11Device::CreatePixelShader)) return false;
    D3D11_BUFFER_DESC d = {}; d.ByteWidth = sizeof K; d.Usage = D3D11_USAGE_DEFAULT; d.BindFlags = D3D11_BIND_CONSTANT_BUFFER; r = dev->CreateBuffer(&d, nullptr, &cb);
    D3D11_SAMPLER_DESC s = {}; s.Filter = D3D11_FILTER_MIN_MAG_MIP_LINEAR; s.AddressU = s.AddressV = s.AddressW = D3D11_TEXTURE_ADDRESS_CLAMP; s.MaxLOD = 100; s.MaxAnisotropy = 1; s.ComparisonFunc = D3D11_COMPARISON_NEVER; if (SUCCEEDED(r)) r = dev->CreateSamplerState(&s, &linear);
    s.Filter = D3D11_FILTER_MIN_MAG_MIP_POINT; if (SUCCEEDED(r)) r = dev->CreateSamplerState(&s, &point_);
    D3D11_RASTERIZER_DESC ra = {}; ra.FillMode = D3D11_FILL_SOLID; ra.CullMode = D3D11_CULL_NONE; ra.FrontCounterClockwise = TRUE; ra.DepthClipEnable = TRUE; if (SUCCEEDED(r)) r = dev->CreateRasterizerState(&ra, &raster);
    D3D11_DEPTH_STENCIL_DESC z = {}; z.DepthFunc = D3D11_COMPARISON_ALWAYS; if (SUCCEEDED(r)) r = dev->CreateDepthStencilState(&z, &dsOff);
    z.DepthEnable = TRUE; z.DepthWriteMask = D3D11_DEPTH_WRITE_MASK_ALL; z.DepthFunc = D3D11_COMPARISON_LESS; if (SUCCEEDED(r)) r = dev->CreateDepthStencilState(&z, &dsWrite);
    z.DepthWriteMask = D3D11_DEPTH_WRITE_MASK_ZERO; z.DepthFunc = D3D11_COMPARISON_LESS_EQUAL; if (SUCCEEDED(r)) r = dev->CreateDepthStencilState(&z, &dsEqual);
    D3D11_BLEND_DESC bl = {}; bl.IndependentBlendEnable = TRUE; for (auto& x : bl.RenderTarget) { x.SrcBlend = x.SrcBlendAlpha = D3D11_BLEND_ONE; x.DestBlend = x.DestBlendAlpha = D3D11_BLEND_ZERO; x.BlendOp = x.BlendOpAlpha = D3D11_BLEND_OP_ADD; x.RenderTargetWriteMask = 15; }
    if (SUCCEEDED(r)) r = dev->CreateBlendState(&bl, &blOff);
    bl.RenderTarget[0].BlendEnable = TRUE; bl.RenderTarget[0].DestBlend = bl.RenderTarget[0].DestBlendAlpha = D3D11_BLEND_INV_SRC_ALPHA; if (SUCCEEDED(r)) r = dev->CreateBlendState(&bl, &blOver);
    for (auto& x : bl.RenderTarget) { x.BlendEnable = FALSE; x.RenderTargetWriteMask = 0; } if (SUCCEEDED(r)) r = dev->CreateBlendState(&bl, &blNone);
    D3D11_TEXTURE2D_DESC t = {}; t.Width = t.Height = AB; t.MipLevels = t.ArraySize = 1; t.Format = DXGI_FORMAT_R32_FLOAT; t.SampleDesc.Count = 1; t.BindFlags = D3D11_BIND_RENDER_TARGET | D3D11_BIND_SHADER_RESOURCE;
    if (SUCCEEDED(r)) r = dev->CreateTexture2D(&t, nullptr, &abTex); if (SUCCEEDED(r)) r = dev->CreateRenderTargetView(abTex, nullptr, &abRt); if (SUCCEEDED(r)) r = dev->CreateShaderResourceView(abTex, nullptr, &abSrv);
    t.Format = DXGI_FORMAT_D32_FLOAT; t.BindFlags = D3D11_BIND_DEPTH_STENCIL; ID3D11Texture2D* zt = nullptr; if (SUCCEEDED(r)) r = dev->CreateTexture2D(&t, nullptr, &zt); if (SUCCEEDED(r)) r = dev->CreateDepthStencilView(zt, nullptr, &abDs); drop(zt);
    if (FAILED(r)) { logf("map: the 3D can't be set up (0x%08lx)", (unsigned long)r); return false; }
    InitializeCriticalSection(&lock); wake = CreateEventW(nullptr, FALSE, FALSE, nullptr); worker = CreateThread(nullptr, 0, work, nullptr, 0, nullptr); if (!worker) return false; SetThreadPriority(worker, THREAD_PRIORITY_BELOW_NORMAL);
    logf("map: 3D is ready (%.0f ms)", nowMs() - t0); g_state = 1; return true;
}

// ---------------------------------------------------------------- pictures to draw into
struct Slot { int w = 0, h = 0, ss = 0; ID3D11Texture2D* out = nullptr; ID3D11RenderTargetView* outRt = nullptr; ID2D1Bitmap1* bmp = nullptr; ID3D11RenderTargetView *colRt = nullptr, *auxRt = nullptr; ID3D11ShaderResourceView *colSrv = nullptr, *auxSrv = nullptr; ID3D11DepthStencilView* ds = nullptr; bool filled = false; };
static Slot slots[6];
static void loose(Slot& s) { drop(s.colRt); drop(s.auxRt); drop(s.colSrv); drop(s.auxSrv); drop(s.ds); s.ss = 0; }
static void empty(Slot& s) { loose(s); drop(s.bmp); drop(s.outRt); drop(s.out); s.w = s.h = 0; s.filled = false; }
static bool room(Slot& s, int w, int h, int ss) {
    HRESULT r = S_OK; D3D11_TEXTURE2D_DESC t = {}; t.MipLevels = t.ArraySize = 1; t.SampleDesc.Count = 1; t.BindFlags = D3D11_BIND_RENDER_TARGET | D3D11_BIND_SHADER_RESOURCE;
    if (w != s.w || h != s.h || !s.out) {
        empty(s); t.Width = w; t.Height = h; t.Format = DXGI_FORMAT_B8G8R8A8_UNORM; r = dev->CreateTexture2D(&t, nullptr, &s.out); if (SUCCEEDED(r)) r = dev->CreateRenderTargetView(s.out, nullptr, &s.outRt);
        IDXGISurface* sf = nullptr; if (SUCCEEDED(r)) r = s.out->QueryInterface(__uuidof(IDXGISurface), (void**)&sf);
        D2D1_BITMAP_PROPERTIES1 p = D2D1::BitmapProperties1(D2D1_BITMAP_OPTIONS_NONE, D2D1::PixelFormat(DXGI_FORMAT_B8G8R8A8_UNORM, D2D1_ALPHA_MODE_PREMULTIPLIED), 96, 96); if (SUCCEEDED(r)) r = gfxPainter()->CreateBitmapFromDxgiSurface(sf, &p, &s.bmp); drop(sf); s.w = w; s.h = h;
    }
    if (SUCCEEDED(r) && ss && ss != s.ss) {
        loose(s); t.Width = w * ss; t.Height = h * ss; ID3D11Texture2D* x = nullptr; t.Format = DXGI_FORMAT_R8G8B8A8_UNORM; r = dev->CreateTexture2D(&t, nullptr, &x); if (SUCCEEDED(r)) r = dev->CreateRenderTargetView(x, nullptr, &s.colRt); if (SUCCEEDED(r)) r = dev->CreateShaderResourceView(x, nullptr, &s.colSrv); drop(x);
        t.Format = DXGI_FORMAT_R16G16B16A16_FLOAT; if (SUCCEEDED(r)) r = dev->CreateTexture2D(&t, nullptr, &x); if (SUCCEEDED(r)) r = dev->CreateRenderTargetView(x, nullptr, &s.auxRt); if (SUCCEEDED(r)) r = dev->CreateShaderResourceView(x, nullptr, &s.auxSrv); drop(x);
        t.Format = DXGI_FORMAT_D32_FLOAT; t.BindFlags = D3D11_BIND_DEPTH_STENCIL; if (SUCCEEDED(r)) r = dev->CreateTexture2D(&t, nullptr, &x); if (SUCCEEDED(r)) r = dev->CreateDepthStencilView(x, nullptr, &s.ds); drop(x); s.ss = ss;
    }
    if (FAILED(r)) { static int n = 0; if (n++ < 5) logf("map: no room for the view (0x%08lx)", (unsigned long)r); empty(s); return false; }
    return true;
}
static void send() { dc->UpdateSubresource(cb, 0, nullptr, &K, 0, 0); }
static void view(int w, int h) { D3D11_VIEWPORT v = {0, 0, (float)w, (float)h, 0, 1}; dc->RSSetViewports(1, &v); }
static void pics(ID3D11ShaderResourceView* a, ID3D11ShaderResourceView* b, ID3D11ShaderResourceView* c, ID3D11ShaderResourceView* d, ID3D11ShaderResourceView* e) { ID3D11ShaderResourceView* s[5] = {a, b, c, d, e}; dc->PSSetShaderResources(0, 5, s); }
static void stage(ID3D11VertexShader* v, ID3D11PixelShader* p) { dc->VSSetShader(v, nullptr, 0); dc->PSSetShader(p, nullptr, 0); }
#define N(i) ((float)luaL_checknumber(L, i))

static World* world(lua_State* L, int i) { lua_Integer id = luaL_checkinteger(L, i); return id > 0 && id < (lua_Integer)worlds.size() ? worlds[(size_t)id] : nullptr; }
// slot, area, page, width, height, middle x, y, z, pixels per metre, turn, tilt (radians), how much of the flat picture (1 = only that), height of the walls, other floors 0/1, samples (1 or 2), paper with clouds and dark corners 0/1
static int l_scene(lua_State* L) {
    lua_Integer sl = luaL_checkinteger(L, 1); World* w = world(L, 2); int page = (int)luaL_checkinteger(L, 3), W = (int)luaL_checkinteger(L, 4), H = (int)luaL_checkinteger(L, 5);
    if (g_state <= 0 || sl < 0 || sl >= 6 || !w || w->state != 1 || page < 0 || page >= w->pages || W < 8 || H < 8 || W > 8000 || H > 8000 || gfxPainting()) return 0;
    Page& p = w->pg[page]; if (p.state != 2 || !p.pic) return 0;
    float mx = N(6), my = N(7), mz = N(8), zoom = N(9), yaw = N(10), tilt = N(11), fl = (float)luaL_optnumber(L, 12, 1), wall = (float)luaL_optnumber(L, 13, 1.9); bool others = lua_toboolean(L, 14); int ss = std::max(1, std::min(2, (int)luaL_optinteger(L, 15, 1)));
    if (tilt < 0.0005f) fl = 1; if (fl > 0.999f) ss = 0;
    Slot& s = slots[sl]; if (!room(s, W, H, ss)) return 0;
    if (!ss && s.ss) loose(s);                                      // the big buffers are only kept while it is tilted
    const float cy = cosf(yaw), sy = sinf(yaw), ct = cosf(tilt), st = sinf(tilt), far_ = 900;
    // right, up and into the screen; from straight above up is where z grows
    float R[3] = {cy, 0, sy}, B[3] = {-sy, 0, cy}, U[3] = {B[0] * ct, st, B[2] * ct}, F[3] = {B[0] * st, -ct, B[2] * st};
    for (int i = 0; i < 3; i++) { K.R[i] = R[i]; K.U[i] = U[i]; K.F[i] = F[i]; K.Org[i] = w->org[i]; K.Ext[i] = w->ext[i]; }
    K.R[3] = 2 * zoom / W; K.U[3] = 2 * zoom / H; K.F[3] = .5f / far_; K.Mid[0] = mx; K.Mid[1] = my; K.Mid[2] = mz; K.Mid[3] = st; K.Org[3] = K.Ext[3] = 0;
    K.Map[0] = w->x0; K.Map[1] = w->z1; K.Map[2] = 1 / w->mapw; K.Map[3] = 1 / w->maph; K.Hgt[0] = w->lo; K.Hgt[1] = w->hi - w->lo; K.Hgt[2] = wall; K.Hgt[3] = 0;
    K.Px[0] = 1.f / W; K.Px[1] = 1.f / H; K.Px[2] = zoom; K.Px[3] = fl; float ppm = p.w / w->mapw, lod = log2f(ppm / zoom); K.Look[0] = std::max(0.f, lod - .1f); K.Look[1] = lod < -.05f ? 1.f : 0.f; K.Look[2] = std::min(1.f, zoom / 5.f); K.Look[3] = (float)p.w; K.Look2[0] = (float)p.h; K.Look2[1] = (float)std::max(1, ss); K.Look2[2] = (float)luaL_optnumber(L, 16, 1);
    float half = .5f * sqrtf((float)W * W + (float)H * H / std::max(.09f, ct * ct)) / zoom + 3; K.Tp[0] = mx; K.Tp[1] = mz; K.Tp[2] = 1 / half; K.Tp[3] = 1;
    float none[4] = {0, 0, 0, 0}; ID3D11Buffer* cbs[1] = {cb}; ID3D11SamplerState* sm[2] = {linear, point_};
    pics(nullptr, nullptr, nullptr, nullptr, nullptr); send(); dc->VSSetConstantBuffers(0, 1, cbs); dc->PSSetConstantBuffers(0, 1, cbs); dc->PSSetSamplers(0, 2, sm); dc->RSSetState(raster); dc->GSSetShader(nullptr, nullptr, 0); dc->HSSetShader(nullptr, nullptr, 0); dc->DSSetShader(nullptr, nullptr, 0); dc->IASetPrimitiveTopology(D3D11_PRIMITIVE_TOPOLOGY_TRIANGLELIST);
    if (ss) {
        UINT stride = 8, off = 0; dc->IASetInputLayout(layout); dc->IASetVertexBuffers(0, 1, &w->vb, &stride, &off); dc->IASetIndexBuffer(w->ib, DXGI_FORMAT_R32_UINT, 0); UINT ni = (UINT)w->tris * 3;
        // what you would see from straight above: the picture is only right there
        float deep[4] = {-99999, 0, 0, 0}; dc->OMSetRenderTargets(1, &abRt, abDs); dc->ClearRenderTargetView(abRt, deep); dc->ClearDepthStencilView(abDs, D3D11_CLEAR_DEPTH, 1, 0); dc->OMSetDepthStencilState(dsWrite, 0); dc->OMSetBlendState(blOff, none, ~0u);
        view(AB, AB); pics(nullptr, p.hgt, nullptr, nullptr, nullptr); stage(vsAbove, psAbove); dc->DrawIndexed(ni, 0, 0);
        ID3D11RenderTargetView* rt[2] = {s.colRt, s.auxRt}; dc->OMSetRenderTargets(2, rt, s.ds); dc->ClearRenderTargetView(s.colRt, none); float far4[4] = {far_, .5f, .5f, 0}; dc->ClearRenderTargetView(s.auxRt, far4); dc->ClearDepthStencilView(s.ds, D3D11_CLEAR_DEPTH, 1, 0); view(W * ss, H * ss);
        // each floor: first only how far away it is, then the colour of the nearest, so see-through edges don't pile up
        auto draw = [&](Page& q, bool pale) {
            K.Hgt[3] = pale ? 1.f : 0.f; K.Tp[3] = pale ? 0.f : 1.f; send(); pics(p.pic, q.hgt, pale ? nullptr : abSrv, nullptr, nullptr);
            dc->OMSetBlendState(blNone, none, ~0u); dc->OMSetDepthStencilState(dsWrite, 0); stage(vsSolid, psDepth); dc->DrawIndexed(ni, 0, 0);
            dc->OMSetBlendState(blOver, none, ~0u); dc->OMSetDepthStencilState(dsEqual, 0); stage(vsSolid, psSolid); dc->DrawIndexed(ni, 0, 0);
        };
        if (others) for (int d = w->pages; d >= 1; d--) for (int sgn = -1; sgn <= 1; sgn += 2) { int l = page + d * sgn; if (l < 0 || l >= w->pages || d > 3) continue; dc->ClearDepthStencilView(s.ds, D3D11_CLEAR_DEPTH, 1, 0); draw(w->pg[l], true); }
        dc->ClearDepthStencilView(s.ds, D3D11_CLEAR_DEPTH, 1, 0); draw(p, false);
    }
    pics(nullptr, nullptr, nullptr, nullptr, nullptr); dc->OMSetRenderTargets(1, &s.outRt, nullptr); dc->OMSetDepthStencilState(dsOff, 0); dc->OMSetBlendState(blOff, none, ~0u); view(W, H); dc->IASetInputLayout(nullptr); K.Hgt[3] = 0; send();
    pics(p.pic, p.hgt, nullptr, s.colSrv, s.auxSrv); stage(vsFull, ss ? psJoin : psFlat); dc->Draw(3, 0);
    pics(nullptr, nullptr, nullptr, nullptr, nullptr); ID3D11RenderTargetView* no = nullptr; dc->OMSetRenderTargets(1, &no, nullptr); s.filled = true; lua_pushboolean(L, 1); return 1;
}
static int l_scenedraw(lua_State* L) {    // slot, x, y, alpha, smooth
    lua_Integer sl = luaL_checkinteger(L, 1); if (sl < 0 || sl >= 6 || !slots[sl].filled || !gfxPainting()) return 0; Slot& s = slots[sl]; float x = N(2), y = N(3); D2D1_RECT_F d = D2D1::RectF(x, y, x + s.w, y + s.h);
    gfxPainter()->DrawBitmap(s.bmp, &d, (float)luaL_optnumber(L, 4, 1), D2D1_INTERPOLATION_MODE_LINEAR, nullptr, nullptr); lua_pushboolean(L, 1); return 1;
}
static int l_scenefree(lua_State* L) { lua_Integer sl = luaL_checkinteger(L, 1); if (sl >= 0 && sl < 6) empty(slots[sl]); return 0; }
static int l_scenestart(lua_State* L) { lua_pushboolean(L, setup()); lua_pushboolean(L, gfxSoftware()); return 2; }
static int l_worldmat(lua_State* L) { luaL_checktype(L, 1, LUA_TTABLE); for (int i = 0; i < 96; i++) { lua_rawgeti(L, 1, i); lua_Integer c = lua_tointeger(L, -1); lua_pop(L, 1); K.Mat[i][0] = (c & 255) / 255.f; K.Mat[i][1] = ((c >> 8) & 255) / 255.f; K.Mat[i][2] = ((c >> 16) & 255) / 255.f; } return 0; }
static void job(World* w, int p) { EnterCriticalSection(&lock); jobs.push_back({w, p}); LeaveCriticalSection(&lock); SetEvent(wake); }
static int l_world(lua_State* L) {        // path without the ending -> number of the area
    if (g_state <= 0) return 0; World* w = new World; w->base = widen(luaL_checkstring(L, 1)); w->turned = lua_toboolean(L, 2); size_t id = 0; for (size_t i = 1; i < worlds.size(); i++) if (!worlds[i]) id = i; if (!id) { worlds.push_back(nullptr); id = worlds.size() - 1; } worlds[id] = w; job(w, -1); lua_pushinteger(L, (lua_Integer)id); return 1;
}
static int l_worldinfo(lua_State* L) {    // -> state (0 loading, 1 there, -1 broken), pages, main page, x0, z1, width, height, triangles
    World* w = world(L, 1); if (!w) return 0; int st = (int)w->state; lua_pushinteger(L, st); if (st != 1) return 1; lua_pushinteger(L, w->pages); lua_pushinteger(L, w->main); lua_pushnumber(L, w->x0); lua_pushnumber(L, w->z1); lua_pushnumber(L, w->mapw); lua_pushnumber(L, w->maph); lua_pushinteger(L, w->tris); return 8;
}
static int l_worldwant(lua_State* L) {    // area, {pages}: these pictures are read (first one first), the others are let go
    World* w = world(L, 1); luaL_checktype(L, 2, LUA_TTABLE); if (!w || w->state != 1) return 0; int n = (int)lua_rawlen(L, 2); std::vector<int> v; for (int i = 1; i <= n; i++) { lua_rawgeti(L, 2, i); int p = (int)lua_tointeger(L, -1); lua_pop(L, 1); if (p >= 0 && p < w->pages) v.push_back(p); }
    EnterCriticalSection(&lock);
    for (int i = 0; i < w->pages; i++) { Page& p = w->pg[i]; p.want = std::find(v.begin(), v.end(), i) != v.end(); if (!p.want && p.state == 2) { drop(p.pic); p.state = 0; } }
    for (size_t i = jobs.size(); i-- > 0;) if (jobs[i].first == w && jobs[i].second >= 0) { w->pg[jobs[i].second].state = w->pg[jobs[i].second].pic ? 2 : 0; jobs.erase(jobs.begin() + i); }
    for (int i : v) { Page& p = w->pg[i]; if (p.state == 0) { p.state = 1; jobs.push_back({w, i}); } }
    LeaveCriticalSection(&lock); SetEvent(wake); return 0;
}
static int l_worldpage(lua_State* L) { World* w = world(L, 1); int p = (int)luaL_checkinteger(L, 2); lua_pushboolean(L, w && w->state == 1 && p >= 0 && p < w->pages && w->pg[p].state == 2); return 1; }
static int l_worldheight(lua_State* L) {  // area, page, x, z -> height of the floor there (or of the nearest floor), how solid the paper is (0..1)
    World* w = world(L, 1); int i = (int)luaL_checkinteger(L, 2); if (!w || w->state != 1 || i < 0 || i >= w->pages) return 0; Page& p = w->pg[i]; int x = (int)floorf((N(3) - w->x0) / w->cell), z = (int)floorf((w->z1 - N(4)) / w->cell); bool in = x >= 0 && z >= 0 && x < p.hw && z < p.hh; x = std::max(0, std::min(p.hw - 1, x)); z = std::max(0, std::min(p.hh - 1, z));
    const uint16_t* q = &p.ht[((size_t)z * p.hw + x) * 2]; lua_pushnumber(L, w->lo + q[0] / 65535.0 * (w->hi - w->lo)); lua_pushnumber(L, in ? q[1] / 65535.0 : 0); return 2;
}
// area, eye x, y, z, {x, y, z, ...} -> {how far you can see towards each of them, 0..1}; nil while the area is not there
static int l_sight(lua_State* L) {
    World* w = world(L, 1); if (!w || w->state != 1 || w->sq.empty()) { lua_pushnil(L); return 1; } float e[3] = {(float)luaL_checknumber(L, 2), (float)luaL_checknumber(L, 3), (float)luaL_checknumber(L, 4)}; luaL_checktype(L, 5, LUA_TTABLE); int n = (int)lua_rawlen(L, 5) / 3; lua_createtable(L, n, 0);
    for (int i = 0; i < n; i++) { float p[3]; for (int k = 0; k < 3; k++) { lua_rawgeti(L, 5, i * 3 + k + 1); p[k] = (float)lua_tonumber(L, -1); lua_pop(L, 1); } lua_pushnumber(L, sight(w, e, p)); lua_rawseti(L, -2, i + 1); }
    return 1; }
static int l_worldfree(lua_State* L) { lua_Integer id = luaL_checkinteger(L, 1); World* w = world(L, 1); if (!w) return 0; worlds[(size_t)id] = nullptr; w->gone = true; EnterCriticalSection(&lock); for (size_t i = jobs.size(); i-- > 0;) if (jobs[i].first == w) jobs.erase(jobs.begin() + i); grave.push_back(w); LeaveCriticalSection(&lock); SetEvent(wake); return 0; }
void openScene(lua_State* L) {
    lua_getglobal(L, "H"); const luaL_Reg f[] = {{"scenestart", l_scenestart}, {"scene", l_scene}, {"scenedraw", l_scenedraw}, {"scenefree", l_scenefree}, {"worldmat", l_worldmat}, {"world", l_world}, {"worldinfo", l_worldinfo}, {"worldwant", l_worldwant}, {"worldpage", l_worldpage}, {"worldheight", l_worldheight}, {"sight", l_sight}, {"worldfree", l_worldfree}, {nullptr, nullptr}};
    luaL_setfuncs(L, f, 0); lua_pop(L, 1);
}
