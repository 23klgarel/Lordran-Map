// Drawing with the graphics card: Direct2D on Direct3D 11, shown through DirectComposition (see-through window over the game).
// If that isn't there, the finished picture is handed to Windows as a layered window instead (slower, but it works everywhere).
#include "host.h"
#include <d3d11_1.h>
#include <dxgi1_3.h>
#include <d2d1_1.h>
#include <d2d1_1helper.h>
#include <dwrite.h>
#include <dcomp.h>
#include <wincodec.h>
#include <list>
#include <algorithm>

template <typename T> static void drop(T*& p) { if (p) { p->Release(); p = nullptr; } }

static ID3D11Device* d3d; static ID3D11DeviceContext* d3dctx; static IDXGISwapChain1* chain; static HANDLE latency;
static ID2D1Factory1* d2f; static ID2D1Device* d2dev; static ID2D1DeviceContext* ctx;
static ID2D1Bitmap1* back; static ID2D1Bitmap1* reader; static ID2D1SolidColorBrush* brush;
static ID2D1StrokeStyle* roundCap;
static IDWriteFactory* dw; static IWICImagingFactory* wic;
static IDCompositionDevice* dcomp; static IDCompositionTarget* dtarget; static IDCompositionVisual* dvisual;
static bool g_plain = false;            // true: layered window
static bool g_lost = false;
static UINT g_interval = 1;
static HDC g_memdc; static HBITMAP g_dib; static void* g_bits;

struct Surface { int w = 0, h = 0; ID2D1Bitmap1* bmp = nullptr; bool visible = false; float x = 0, y = 0, alpha = 1, scale = 1; int z = 0; bool used = false; int cs = 0, cr1 = 0, cr2 = 0; ID2D1Geometry* clip = nullptr; ID2D1BitmapBrush1* bb = nullptr; };
static std::vector<Surface> surf(1);
static int cur = 0;                     // the surface that is being painted

static D2D1_COLOR_F col(lua_Integer c, float a = 1) { return D2D1::ColorF((c & 255) / 255.f, ((c >> 8) & 255) / 255.f, ((c >> 16) & 255) / 255.f, a); }
static bool check(HRESULT r, const char* what) {
    if (SUCCEEDED(r)) return true;
    static int n = 0; if (n++ < 30) logf("graphics: %s failed (0x%08lx)", what, (unsigned long)r);
    if (r == DXGI_ERROR_DEVICE_REMOVED || r == DXGI_ERROR_DEVICE_RESET || r == (HRESULT)D2DERR_RECREATE_TARGET) g_lost = true;
    return false;
}
static ID2D1Bitmap1* target(int w, int h, D2D1_BITMAP_OPTIONS o) {
    ID2D1Bitmap1* b = nullptr;
    D2D1_BITMAP_PROPERTIES1 p = D2D1::BitmapProperties1(o, D2D1::PixelFormat(DXGI_FORMAT_B8G8R8A8_UNORM, D2D1_ALPHA_MODE_PREMULTIPLIED), 96, 96);
    check(ctx->CreateBitmap(D2D1::SizeU(w, h), nullptr, 0, &p, &b), "making a surface");
    return b;
}

static bool makeChain() {
    IDXGIDevice1* dx = nullptr; IDXGIAdapter* ad = nullptr; IDXGIFactory2* fa = nullptr;
    if (!check(d3d->QueryInterface(__uuidof(IDXGIDevice1), (void**)&dx), "dxgi device")) return false;
    dx->SetMaximumFrameLatency(1);
    dx->GetAdapter(&ad);
    if (ad) { DXGI_ADAPTER_DESC d; if (SUCCEEDED(ad->GetDesc(&d))) logf("graphics card: %s", narrow(d.Description).c_str()); }
    HRESULT r = ad ? ad->GetParent(__uuidof(IDXGIFactory2), (void**)&fa) : E_FAIL;
    bool ok = false;
    if (SUCCEEDED(r)) {
        DXGI_SWAP_CHAIN_DESC1 s = {};
        s.Width = g_scrW; s.Height = g_scrH; s.Format = DXGI_FORMAT_B8G8R8A8_UNORM; s.SampleDesc.Count = 1;
        s.BufferUsage = DXGI_USAGE_RENDER_TARGET_OUTPUT; s.BufferCount = 2; s.Scaling = DXGI_SCALING_STRETCH;
        s.SwapEffect = DXGI_SWAP_EFFECT_FLIP_SEQUENTIAL; s.AlphaMode = DXGI_ALPHA_MODE_PREMULTIPLIED;
        s.Flags = DXGI_SWAP_CHAIN_FLAG_FRAME_LATENCY_WAITABLE_OBJECT;
        r = fa->CreateSwapChainForComposition(d3d, &s, nullptr, &chain);
        if (FAILED(r)) { s.Flags = 0; r = fa->CreateSwapChainForComposition(d3d, &s, nullptr, &chain); }
        HMODULE m = LoadLibraryW(L"dcomp.dll");
        auto make = m ? (HRESULT(WINAPI*)(IDXGIDevice*, REFIID, void**))(void*)GetProcAddress(m, "DCompositionCreateDevice") : nullptr;
        if (SUCCEEDED(r) && make) r = make(dx, __uuidof(IDCompositionDevice), (void**)&dcomp); else if (SUCCEEDED(r)) r = E_NOTIMPL;
        if (SUCCEEDED(r)) r = dcomp->CreateTargetForHwnd(g_wnd, TRUE, &dtarget);
        if (SUCCEEDED(r)) r = dcomp->CreateVisual(&dvisual);
        if (SUCCEEDED(r)) r = dvisual->SetContent(chain);
        if (SUCCEEDED(r)) r = dtarget->SetRoot(dvisual);
        if (SUCCEEDED(r)) r = dcomp->Commit();
        if (SUCCEEDED(r)) {
            IDXGISurface* sf = nullptr;
            r = chain->GetBuffer(0, __uuidof(IDXGISurface), (void**)&sf);
            if (SUCCEEDED(r)) {
                D2D1_BITMAP_PROPERTIES1 p = D2D1::BitmapProperties1(D2D1_BITMAP_OPTIONS_TARGET | D2D1_BITMAP_OPTIONS_CANNOT_DRAW, D2D1::PixelFormat(DXGI_FORMAT_B8G8R8A8_UNORM, D2D1_ALPHA_MODE_PREMULTIPLIED), 96, 96);
                r = ctx->CreateBitmapFromDxgiSurface(sf, &p, &back);
                sf->Release();
            }
            IDXGISwapChain2* c2 = nullptr;
            if (s.Flags && SUCCEEDED(chain->QueryInterface(__uuidof(IDXGISwapChain2), (void**)&c2))) { c2->SetMaximumFrameLatency(1); latency = c2->GetFrameLatencyWaitableObject(); c2->Release(); }
        }
        ok = SUCCEEDED(r);
        if (!ok) logf("no DirectComposition (0x%08lx)", (unsigned long)r);
    }
    drop(fa); drop(ad); drop(dx);
    return ok;
}

static bool makeDevice() {
    HRESULT r = E_FAIL;
    D3D_FEATURE_LEVEL want[] = {D3D_FEATURE_LEVEL_11_1, D3D_FEATURE_LEVEL_11_0, D3D_FEATURE_LEVEL_10_1, D3D_FEATURE_LEVEL_10_0}, got;
    for (D3D_DRIVER_TYPE t : {D3D_DRIVER_TYPE_HARDWARE, D3D_DRIVER_TYPE_WARP}) {
        r = D3D11CreateDevice(nullptr, t, nullptr, D3D11_CREATE_DEVICE_BGRA_SUPPORT, want, 4, D3D11_SDK_VERSION, &d3d, &got, &d3dctx);
        if (r == E_INVALIDARG) r = D3D11CreateDevice(nullptr, t, nullptr, D3D11_CREATE_DEVICE_BGRA_SUPPORT, want + 1, 3, D3D11_SDK_VERSION, &d3d, &got, &d3dctx);
        if (SUCCEEDED(r)) { if (t != D3D_DRIVER_TYPE_HARDWARE) logf("drawing with the processor (no graphics card driver)"); break; }
    }
    if (!check(r, "Direct3D")) return false;
    D2D1_FACTORY_OPTIONS fo = {};
    if (!check(D2D1CreateFactory(D2D1_FACTORY_TYPE_MULTI_THREADED, __uuidof(ID2D1Factory1), &fo, (void**)&d2f), "Direct2D")) return false;
    IDXGIDevice* dx = nullptr; d3d->QueryInterface(__uuidof(IDXGIDevice), (void**)&dx);
    r = d2f->CreateDevice(dx, &d2dev); if (dx) dx->Release();
    if (!check(r, "Direct2D device") || !check(d2dev->CreateDeviceContext(D2D1_DEVICE_CONTEXT_OPTIONS_NONE, &ctx), "Direct2D context")) return false;
    if (!check(DWriteCreateFactory(DWRITE_FACTORY_TYPE_SHARED, __uuidof(IDWriteFactory), (IUnknown**)&dw), "text")) return false;
    if (!check(CoCreateInstance(CLSID_WICImagingFactory, nullptr, CLSCTX_INPROC_SERVER, __uuidof(IWICImagingFactory), (void**)&wic), "pictures")) return false;
    ctx->SetTextAntialiasMode(D2D1_TEXT_ANTIALIAS_MODE_GRAYSCALE);
    ctx->CreateSolidColorBrush(D2D1::ColorF(1, 1, 1, 1), (ID2D1SolidColorBrush**)&brush);
    D2D1_STROKE_STYLE_PROPERTIES sp = D2D1::StrokeStyleProperties(D2D1_CAP_STYLE_ROUND, D2D1_CAP_STYLE_ROUND, D2D1_CAP_STYLE_ROUND, D2D1_LINE_JOIN_ROUND);
    ((ID2D1Factory*)d2f)->CreateStrokeStyle(&sp, nullptr, 0, &roundCap);
    return brush != nullptr;
}

static bool plainTarget() {
    back = target(g_scrW, g_scrH, D2D1_BITMAP_OPTIONS_TARGET);
    HDC s = GetDC(nullptr); g_memdc = CreateCompatibleDC(s); ReleaseDC(nullptr, s);
    BITMAPINFO b = {}; b.bmiHeader.biSize = sizeof b.bmiHeader; b.bmiHeader.biWidth = g_scrW; b.bmiHeader.biHeight = -g_scrH; b.bmiHeader.biPlanes = 1; b.bmiHeader.biBitCount = 32;
    g_dib = CreateDIBSection(g_memdc, &b, DIB_RGB_COLORS, &g_bits, nullptr, 0); SelectObject(g_memdc, g_dib);
    return back && g_dib;
}

bool gfxCreateWindow() {
    // "app_mode.txt" with the word plain in it: the layered window was the one that worked here
    std::wstring mf = g_home + L"\\app_mode.txt";
    if (FILE* f = _wfopen(mf.c_str(), L"rb")) { char b[16] = {}; fread(b, 1, 15, f); fclose(f); g_plain = !strncmp(b, "plain", 5); }
    if (!makeDevice()) return false;
    DEVMODEW dm = {}; dm.dmSize = sizeof dm;
    MONITORINFOEXW mi = {}; mi.cbSize = sizeof mi;
    POINT mid = {g_scrX + g_scrW / 2, g_scrY + g_scrH / 2};
    if (GetMonitorInfoW(MonitorFromPoint(mid, MONITOR_DEFAULTTOPRIMARY), &mi) && EnumDisplaySettingsW(mi.szDevice, ENUM_CURRENT_SETTINGS, &dm) && dm.dmDisplayFrequency > 1) {
        g_interval = (UINT)std::max(1, std::min(4, (int)(dm.dmDisplayFrequency / 120.0 + 0.5)));      // about 120 pictures a second at most
        logf("screen: %d x %d, %lu Hz, showing every %u", g_scrW, g_scrH, (unsigned long)dm.dmDisplayFrequency, g_interval);
    }
    for (int pass = 0; pass < 2; pass++) {
        DWORD ex = WS_EX_TOPMOST | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE | WS_EX_TRANSPARENT | WS_EX_LAYERED | (g_plain ? 0 : WS_EX_NOREDIRECTIONBITMAP);
        // one row short of the screen, so Windows doesn't treat it as a full-screen program
        g_wnd = CreateWindowExW(ex, APP_CLASS, APP_NAME, WS_POPUP, g_scrX, g_scrY, g_scrW, g_scrH - 1, nullptr, nullptr, g_inst, nullptr);
        if (!g_wnd) return false;
        if (g_plain) { if (!plainTarget()) return false; break; }
        SetLayeredWindowAttributes(g_wnd, 0, 255, LWA_ALPHA);
        if (makeChain()) break;
        drop(back); drop(dvisual); drop(dtarget); drop(dcomp); drop(chain);
        DestroyWindow(g_wnd); g_wnd = nullptr; g_plain = true;
    }
    logf("drawing: %s", g_plain ? "layered window" : "DirectComposition");
    ShowWindow(g_wnd, SW_SHOWNOACTIVATE);
    SetWindowPos(g_wnd, HWND_TOPMOST, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
    return true;
}
void gfxMove() { if (g_wnd) SetWindowPos(g_wnd, HWND_TOPMOST, g_scrX, g_scrY, g_scrW, g_scrH - 1, SWP_NOACTIVATE); }

// ---------------------------------------------------------------- putting the surfaces together
static void compose() {
    ctx->BeginDraw();
    ctx->SetTransform(D2D1::Matrix3x2F::Identity());
    ctx->Clear(D2D1::ColorF(0, 0, 0, 0));
    std::vector<Surface*> v;
    for (size_t i = 1; i < surf.size(); i++) if (surf[i].used && surf[i].visible && surf[i].bmp && surf[i].alpha > 0.003f) v.push_back(&surf[i]);
    std::stable_sort(v.begin(), v.end(), [](Surface* a, Surface* b) { return a->z < b->z; });
    for (auto s : v) {
        float w = s->w * s->scale, h = s->h * s->scale, x = s->x + (s->w - w) / 2, y = s->y + (s->h - h) / 2;
        if (s->clip) {                                                   // only the shape of it (the round minimap), with soft edges
            if (!s->bb) {
                D2D1_BITMAP_BRUSH_PROPERTIES1 p = D2D1::BitmapBrushProperties1(D2D1_EXTEND_MODE_CLAMP, D2D1_EXTEND_MODE_CLAMP, D2D1_INTERPOLATION_MODE_LINEAR);
                check(ctx->CreateBitmapBrush(s->bmp, &p, nullptr, &s->bb), "the round shape");
            }
            if (s->bb) {
                s->bb->SetOpacity(s->alpha);
                ctx->SetTransform(D2D1::Matrix3x2F(s->scale, 0, 0, s->scale, x, y));
                ctx->FillGeometry(s->clip, s->bb, nullptr);
                ctx->SetTransform(D2D1::Matrix3x2F::Identity());
                continue;
            }
        }
        D2D1_RECT_F d = D2D1::RectF(x, y, x + w, y + h);
        ctx->DrawBitmap(s->bmp, &d, s->alpha, s->scale == 1 && x == floorf(x) && y == floorf(y) ? D2D1_INTERPOLATION_MODE_NEAREST_NEIGHBOR : D2D1_INTERPOLATION_MODE_LINEAR, nullptr, nullptr);
    }
}
bool gfxPresent() {
    if (g_lost) return false;
    ctx->SetTarget(back);
    compose();
    if (!check(ctx->EndDraw(), "drawing")) return !g_lost;
    if (!g_plain) {
        HRESULT r = chain->Present(g_interval, 0);
        if (r == DXGI_STATUS_OCCLUDED) Sleep(20);
        else if (FAILED(r)) { check(r, "showing the picture"); return !g_lost; }
        if (latency) WaitForSingleObjectEx(latency, 100, FALSE);
        return true;
    }
    if (!reader) reader = target(g_scrW, g_scrH, D2D1_BITMAP_OPTIONS_CPU_READ | D2D1_BITMAP_OPTIONS_CANNOT_DRAW);
    ctx->SetTarget(nullptr);
    if (!reader || !check(reader->CopyFromBitmap(nullptr, back, nullptr), "copying the picture")) return !g_lost;
    D2D1_MAPPED_RECT m;
    if (!check(reader->Map(D2D1_MAP_OPTIONS_READ, &m), "reading the picture")) return !g_lost;
    for (int y = 0; y < g_scrH; y++) memcpy((char*)g_bits + y * g_scrW * 4, m.bits + y * m.pitch, g_scrW * 4);
    reader->Unmap();
    POINT z = {0, 0}, at = {g_scrX, g_scrY}; SIZE sz = {g_scrW, g_scrH}; BLENDFUNCTION bf = {AC_SRC_OVER, 0, 255, AC_SRC_ALPHA};
    UpdateLayeredWindow(g_wnd, nullptr, &at, &sz, g_memdc, &z, 0, &bf, ULW_ALPHA);
    static double last = 0; double n = nowMs(); if (n - last < 16) Sleep((DWORD)(16 - (n - last))); last = nowMs();
    return true;
}
void gfxStop() { if (g_wnd) ShowWindow(g_wnd, SW_HIDE); }

// ---------------------------------------------------------------- pictures (PNG); big ones are read in the background
struct Image { int state = 0; int w = 0, h = 0; std::vector<uint8_t> px; ID2D1Bitmap1* bmp = nullptr; std::wstring path; HANDLE th = nullptr; };   // 0 free, 1 loading, 2 decoded, 3 ready, 4 failed
static std::vector<Image*> imgs(1, nullptr);
static bool decode(IWICImagingFactory* f, IStream* st, const wchar_t* path, Image* im) {
    IWICBitmapDecoder* d = nullptr; IWICBitmapFrameDecode* fr = nullptr; IWICFormatConverter* c = nullptr; bool ok = false;
    HRESULT r = st ? f->CreateDecoderFromStream(st, nullptr, WICDecodeMetadataCacheOnDemand, &d) : f->CreateDecoderFromFilename(path, nullptr, GENERIC_READ, WICDecodeMetadataCacheOnDemand, &d);
    if (SUCCEEDED(r)) r = d->GetFrame(0, &fr);
    if (SUCCEEDED(r)) r = f->CreateFormatConverter(&c);
    if (SUCCEEDED(r)) r = c->Initialize(fr, GUID_WICPixelFormat32bppPBGRA, WICBitmapDitherTypeNone, nullptr, 0, WICBitmapPaletteTypeCustom);
    UINT w = 0, h = 0;
    if (SUCCEEDED(r)) r = c->GetSize(&w, &h);
    if (SUCCEEDED(r) && w && h && w <= 16384 && h <= 16384) {
        im->px.resize((size_t)w * h * 4); im->w = w; im->h = h;
        ok = SUCCEEDED(c->CopyPixels(nullptr, w * 4, (UINT)im->px.size(), im->px.data()));
    }
    drop(c); drop(fr); drop(d);
    return ok;
}
static DWORD WINAPI loader(LPVOID p) {
    Image* im = (Image*)p; CoInitializeEx(nullptr, COINIT_MULTITHREADED);
    IWICImagingFactory* f = nullptr; bool ok = false;
    if (SUCCEEDED(CoCreateInstance(CLSID_WICImagingFactory, nullptr, CLSCTX_INPROC_SERVER, __uuidof(IWICImagingFactory), (void**)&f))) { ok = decode(f, nullptr, im->path.c_str(), im); f->Release(); }
    CoUninitialize();
    MemoryBarrier(); im->state = ok ? 2 : 4;
    return 0;
}
static bool upload(Image* im) {
    D2D1_BITMAP_PROPERTIES1 p = D2D1::BitmapProperties1(D2D1_BITMAP_OPTIONS_NONE, D2D1::PixelFormat(DXGI_FORMAT_B8G8R8A8_UNORM, D2D1_ALPHA_MODE_PREMULTIPLIED), 96, 96);
    bool ok = check(ctx->CreateBitmap(D2D1::SizeU(im->w, im->h), im->px.data(), im->w * 4, &p, &im->bmp), "loading a picture");
    std::vector<uint8_t>().swap(im->px);
    return ok;
}
static Image* image(lua_Integer id) { return id > 0 && id < (lua_Integer)imgs.size() ? imgs[(size_t)id] : nullptr; }
static ID2D1Bitmap1* ready(lua_Integer id) {
    Image* im = image(id); if (!im) return nullptr;
    if (im->state == 2) { if (im->th) { WaitForSingleObject(im->th, INFINITE); CloseHandle(im->th); im->th = nullptr; } im->state = upload(im) ? 3 : 4; }
    return im->state == 3 ? im->bmp : nullptr;
}
static int keep(lua_State* L, Image* im) {
    for (size_t i = 1; i < imgs.size(); i++) if (!imgs[i]) { imgs[i] = im; lua_pushinteger(L, (lua_Integer)i); return 1; }
    imgs.push_back(im); lua_pushinteger(L, (lua_Integer)imgs.size() - 1); return 1;
}
static int l_imgmem(lua_State* L) {
    size_t n; const char* s = luaL_checklstring(L, 1, &n);
    HGLOBAL g = GlobalAlloc(GMEM_MOVEABLE, n); if (!g) return 0;
    memcpy(GlobalLock(g), s, n); GlobalUnlock(g);
    IStream* st = nullptr; CreateStreamOnHGlobal(g, TRUE, &st);
    Image* im = new Image; bool ok = st && decode(wic, st, nullptr, im); if (st) st->Release();
    im->state = ok ? 2 : 4;
    if (!ok) { delete im; return 0; }
    return keep(L, im);
}
static int l_imgfile(lua_State* L) {
    Image* im = new Image; im->path = widen(luaL_checkstring(L, 1)); im->state = 1;
    im->th = CreateThread(nullptr, 0, loader, im, 0, nullptr);
    if (!im->th) { delete im; return 0; }
    SetThreadPriority(im->th, THREAD_PRIORITY_BELOW_NORMAL);
    return keep(L, im);
}
static int l_imginfo(lua_State* L) {      // w, h when it is there; false while it loads; nil when it failed
    Image* im = image(luaL_checkinteger(L, 1)); if (!im || im->state == 4) return 0;
    if (!ready(luaL_checkinteger(L, 1))) { if (im->state == 4) return 0; lua_pushboolean(L, 0); return 1; }
    lua_pushinteger(L, im->w); lua_pushinteger(L, im->h); return 2;
}
static int l_imgfree(lua_State* L) {
    lua_Integer id = luaL_checkinteger(L, 1); Image* im = image(id); if (!im) return 0;
    if (im->th) { WaitForSingleObject(im->th, INFINITE); CloseHandle(im->th); }
    drop(im->bmp); delete im; imgs[(size_t)id] = nullptr; return 0;
}

// ---------------------------------------------------------------- text
struct Fmt { int size; int bold; IDWriteTextFormat* f; };
static std::vector<Fmt> fmts; static std::wstring g_face = L"Segoe UI";
static IDWriteTextFormat* fmt(int size, int bold) {
    for (auto& f : fmts) if (f.size == size && f.bold == bold) return f.f;
    IDWriteTextFormat* t = nullptr;
    if (!check(dw->CreateTextFormat(bold & 2 ? L"Palatino Linotype" : g_face.c_str(), nullptr, bold & 1 ? DWRITE_FONT_WEIGHT_SEMI_BOLD : DWRITE_FONT_WEIGHT_NORMAL, DWRITE_FONT_STYLE_NORMAL, DWRITE_FONT_STRETCH_NORMAL, (float)size, L"en-us", &t), "a font")) return nullptr;
    t->SetWordWrapping(DWRITE_WORD_WRAPPING_NO_WRAP);
    fmts.push_back({size, bold, t}); return t;
}
struct Lay { std::string key; IDWriteTextLayout* l; float w, h; };
static std::list<Lay> lays; static std::unordered_map<std::string, std::list<Lay>::iterator> layIdx;
static Lay* layout(const char* s, size_t n, int size, int bold) {
    std::string k(s, n); k += '\1'; k += std::to_string(size * 4 + bold);
    auto it = layIdx.find(k);
    if (it != layIdx.end()) { lays.splice(lays.begin(), lays, it->second); return &lays.front(); }
    IDWriteTextFormat* f = fmt(size, bold); if (!f) return nullptr;
    std::wstring w = widen(s, n); IDWriteTextLayout* l = nullptr;
    if (FAILED(dw->CreateTextLayout(w.c_str(), (UINT32)w.size(), f, 8192, 512, &l))) return nullptr;
    DWRITE_TEXT_METRICS m = {}; l->GetMetrics(&m);
    lays.push_front({k, l, m.widthIncludingTrailingWhitespace, m.height}); layIdx[k] = lays.begin();
    while (lays.size() > 1500) { lays.back().l->Release(); layIdx.erase(lays.back().key); lays.pop_back(); }
    return &lays.front();
}
static int style(lua_State* L, int i) {
    return lua_isnumber(L, i) ? (int)lua_tointeger(L, i) & 3 : lua_toboolean(L, i); }      // 1 or true = bold, 2 = with serifs, 3 = both
static int l_text(lua_State* L) {         // x, y, text, size, bold, colour, alpha
    size_t n; const char* s = luaL_checklstring(L, 3, &n);
    Lay* t = layout(s, n, (int)luaL_checknumber(L, 4), style(L, 5)); if (!t || !cur) return 0;
    brush->SetColor(col(luaL_checkinteger(L, 6), (float)luaL_optnumber(L, 7, 1)));
    ctx->DrawTextLayout(D2D1::Point2F((float)luaL_checknumber(L, 1), (float)luaL_checknumber(L, 2)), t->l, brush, D2D1_DRAW_TEXT_OPTIONS_NO_SNAP);
    return 0;
}
static int l_textsize(lua_State* L) {     // text, size, bold -> width, height
    size_t n; const char* s = luaL_checklstring(L, 1, &n);
    Lay* t = layout(s, n, (int)luaL_checknumber(L, 2), style(L, 3)); if (!t) return 0;
    lua_pushinteger(L, (lua_Integer)ceilf(t->w)); lua_pushinteger(L, (lua_Integer)ceilf(t->h)); return 2;
}

// ---------------------------------------------------------------- shapes
#define F(i) ((float)luaL_checknumber(L, i))
static int l_fill(lua_State* L) {         // x1, y1, x2, y2, colour, alpha, corner radius
    if (!cur) return 0;
    brush->SetColor(col(luaL_checkinteger(L, 5), (float)luaL_optnumber(L, 6, 1))); float r = (float)luaL_optnumber(L, 7, 0);
    D2D1_RECT_F q = D2D1::RectF(F(1), F(2), F(3), F(4));
    if (r > 0) { D2D1_ROUNDED_RECT rr = {q, r, r}; ctx->FillRoundedRectangle(&rr, brush); } else ctx->FillRectangle(&q, brush);
    return 0;
}
static int l_frame(lua_State* L) {        // x1, y1, x2, y2, colour, alpha, corner radius, line width
    if (!cur) return 0;
    brush->SetColor(col(luaL_checkinteger(L, 5), (float)luaL_optnumber(L, 6, 1))); float r = (float)luaL_optnumber(L, 7, 0), w = (float)luaL_optnumber(L, 8, 1), h = w / 2;
    D2D1_ROUNDED_RECT rr = {D2D1::RectF(F(1) + h, F(2) + h, F(3) - h, F(4) - h), r, r}; ctx->DrawRoundedRectangle(&rr, brush, w, nullptr);
    return 0;
}
static int l_line(lua_State* L) {         // x1, y1, x2, y2, width, colour, alpha
    if (!cur) return 0;
    brush->SetColor(col(luaL_checkinteger(L, 6), (float)luaL_optnumber(L, 7, 1))); float w = F(5);
    float x1 = F(1), y1 = F(2), x2 = F(3), y2 = F(4);
    if (w <= 1.01f && (x1 == x2 || y1 == y2)) { x1 += .5f; x2 += .5f; y1 += .5f; y2 += .5f; }        // thin straight lines stay sharp
    ctx->DrawLine(D2D1::Point2F(x1, y1), D2D1::Point2F(x2, y2), brush, w, w > 1.5f ? roundCap : nullptr);
    return 0;
}
static int l_ellipse(lua_State* L) {      // centre x, y, radius x, y, colour, alpha, line width (0 = filled)
    if (!cur) return 0;
    brush->SetColor(col(luaL_checkinteger(L, 5), (float)luaL_optnumber(L, 6, 1))); float w = (float)luaL_optnumber(L, 7, 0);
    D2D1_ELLIPSE e = D2D1::Ellipse(D2D1::Point2F(F(1), F(2)), F(3), F(4));
    if (w > 0) ctx->DrawEllipse(&e, brush, w, nullptr); else ctx->FillEllipse(&e, brush);
    return 0;
}
// points as {x1, y1, x2, y2, ...}: filled shape (width 0) or a line through all of them
static int l_poly(lua_State* L) {         // points, colour, alpha, width, closed, count
    if (!cur) return 0;
    luaL_checktype(L, 1, LUA_TTABLE); int n = (int)luaL_optinteger(L, 6, (lua_Integer)lua_rawlen(L, 1)) / 2; if (n < 2) return 0;
    float w = (float)luaL_optnumber(L, 4, 0); bool closed = lua_toboolean(L, 5) || w <= 0;
    static std::vector<D2D1_POINT_2F> pt; pt.resize(n);
    for (int i = 0; i < n; i++) { lua_rawgeti(L, 1, i * 2 + 1); lua_rawgeti(L, 1, i * 2 + 2); pt[i] = D2D1::Point2F((float)lua_tonumber(L, -2), (float)lua_tonumber(L, -1)); lua_pop(L, 2); }
    ID2D1PathGeometry* g = nullptr; ID2D1GeometrySink* s = nullptr;
    if (FAILED(((ID2D1Factory*)d2f)->CreatePathGeometry(&g))) return 0;
    if (SUCCEEDED(g->Open(&s))) {
        s->BeginFigure(pt[0], w > 0 ? D2D1_FIGURE_BEGIN_HOLLOW : D2D1_FIGURE_BEGIN_FILLED);
        s->AddLines(&pt[1], n - 1);
        s->EndFigure(closed ? D2D1_FIGURE_END_CLOSED : D2D1_FIGURE_END_OPEN);
        s->Close(); s->Release();
        brush->SetColor(col(luaL_checkinteger(L, 2), (float)luaL_optnumber(L, 3, 1)));
        if (w > 0) ctx->DrawGeometry(g, brush, w, roundCap); else ctx->FillGeometry(g, brush, nullptr);
    }
    g->Release(); return 0;
}
static int l_img(lua_State* L) {          // picture, to x1, y1, x2, y2, from x1, y1, x2, y2, alpha, how (0 plain, 1 smooth, 2 smooth when much smaller)
    ID2D1Bitmap1* b = cur ? ready(luaL_checkinteger(L, 1)) : nullptr; if (!b) return 0;
    D2D1_RECT_F d = D2D1::RectF(F(2), F(3), F(4), F(5)), s = D2D1::RectF(F(6), F(7), F(8), F(9));
    int how = (int)luaL_optinteger(L, 11, 1);
    ctx->DrawBitmap(b, &d, (float)luaL_optnumber(L, 10, 1), how == 0 ? D2D1_INTERPOLATION_MODE_NEAREST_NEIGHBOR : how == 1 ? D2D1_INTERPOLATION_MODE_LINEAR : D2D1_INTERPOLATION_MODE_HIGH_QUALITY_CUBIC, &s, nullptr);
    lua_pushboolean(L, 1); return 1;
}
static int l_imgrot(lua_State* L) {       // picture, centre x, y, size, angle in radians, alpha
    ID2D1Bitmap1* b = cur ? ready(luaL_checkinteger(L, 1)) : nullptr; if (!b) return 0;
    Image* im = image(luaL_checkinteger(L, 1)); float x = F(2), y = F(3), z = F(4), a = F(5);
    float h = z * im->h / im->w, c = cosf(a), s = sinf(a);
    ctx->SetTransform(D2D1::Matrix3x2F(c, s, -s, c, x, y));
    D2D1_RECT_F d = D2D1::RectF(-z / 2, -h / 2, z / 2, h / 2);
    ctx->DrawBitmap(b, &d, (float)luaL_optnumber(L, 6, 1), D2D1_INTERPOLATION_MODE_LINEAR, nullptr, nullptr);
    ctx->SetTransform(D2D1::Matrix3x2F::Identity());
    lua_pushboolean(L, 1); return 1;
}
static int l_clip(lua_State* L) {         // only draw inside this box (no arguments: everywhere again)
    if (!cur) return 0;
    if (lua_gettop(L) >= 4) { D2D1_RECT_F q = D2D1::RectF(F(1), F(2), F(3), F(4)); ctx->PushAxisAlignedClip(&q, D2D1_ANTIALIAS_MODE_ALIASED); } else ctx->PopAxisAlignedClip();
    return 0;
}

// ---------------------------------------------------------------- surfaces
static Surface* sf(lua_State* L, int i = 1) { lua_Integer id = luaL_checkinteger(L, i); return id > 0 && id < (lua_Integer)surf.size() && surf[(size_t)id].used ? &surf[(size_t)id] : nullptr; }
static int l_surface(lua_State* L) {
    size_t id = 0; for (size_t i = 1; i < surf.size(); i++) if (!surf[i].used) { id = i; break; }
    if (!id) { surf.push_back(Surface()); id = surf.size() - 1; }
    surf[id] = Surface(); surf[id].used = true; surf[id].w = std::max(1, (int)luaL_checkinteger(L, 1)); surf[id].h = std::max(1, (int)luaL_checkinteger(L, 2));
    lua_pushinteger(L, (lua_Integer)id); return 1;
}
static int l_resize(lua_State* L) {
    Surface* s = sf(L); if (!s) return 0; int w = std::max(1, (int)luaL_checkinteger(L, 2)), h = std::max(1, (int)luaL_checkinteger(L, 3));
    if (w != s->w || h != s->h) { s->w = w; s->h = h; drop(s->bb); drop(s->bmp); drop(s->clip); }
    return 0;
}
static int l_place(lua_State* L) {        // surface, visible, x, y, alpha, scale, order
    Surface* s = sf(L); if (!s) return 0;
    s->visible = lua_toboolean(L, 2); s->x = F(3); s->y = F(4); s->alpha = (float)luaL_optnumber(L, 5, 1); s->scale = (float)luaL_optnumber(L, 6, 1); s->z = (int)luaL_optinteger(L, 7, 0); return 0;
}
static int l_round(lua_State* L) {        // surface, circle size, strip left, strip right: only a circle and a strip under it are drawn (0 = everything)
    Surface* s = sf(L); if (!s) return 0; int a = (int)luaL_checkinteger(L, 2), b = (int)luaL_optinteger(L, 3, 0), c = (int)luaL_optinteger(L, 4, 0);
    if (a != s->cs || b != s->cr1 || c != s->cr2) { s->cs = a; s->cr1 = b; s->cr2 = c; drop(s->clip); }
    return 0;
}
static int l_begin(lua_State* L) {
    Surface* s = sf(L); if (!s || cur) return 0;
    if (!s->bmp && !(s->bmp = target(s->w, s->h, D2D1_BITMAP_OPTIONS_TARGET))) return 0;
    ctx->SetTarget(s->bmp); ctx->BeginDraw(); ctx->SetTransform(D2D1::Matrix3x2F::Identity()); ctx->Clear(D2D1::ColorF(0, 0, 0, 0));
    cur = (int)(s - &surf[0]);
    if (s->cs > 0 && !s->clip) {                                        // a circle and the strip under it, as one outline of many short lines
        ID2D1PathGeometry* g = nullptr; ID2D1GeometrySink* k = nullptr;
        if (SUCCEEDED(((ID2D1Factory*)d2f)->CreatePathGeometry(&g)) && SUCCEEDED(g->Open(&k))) {
            const float R = s->cs / 2.f, PI2 = 6.2831853f; std::vector<D2D1_POINT_2F> p;
            k->SetFillMode(D2D1_FILL_MODE_WINDING);
            for (int i = 0; i < 180; i++) p.push_back(D2D1::Point2F(R + R * cosf(PI2 * i / 180), R + R * sinf(PI2 * i / 180)));
            k->BeginFigure(p[0], D2D1_FIGURE_BEGIN_FILLED); k->AddLines(&p[1], (UINT32)p.size() - 1); k->EndFigure(D2D1_FIGURE_END_CLOSED);
            if (s->cr2 > s->cr1 && s->h > s->cs) {
                float x1 = (float)s->cr1, x2 = (float)s->cr2, y1 = s->cs - 2.f, y2 = (float)s->h, r = std::max(3.f, (y2 - y1) * 0.3f); p.clear();
                float cx[4] = {x2 - r, x1 + r, x1 + r, x2 - r}, cy[4] = {y2 - r, y2 - r, y1 + r, y1 + r};
                for (int q = 0; q < 4; q++) for (int i = 0; i <= 8; i++) { float a = PI2 / 4 * (q + i / 8.f); p.push_back(D2D1::Point2F(cx[q] + r * cosf(a), cy[q] + r * sinf(a))); }
                k->BeginFigure(p[0], D2D1_FIGURE_BEGIN_FILLED); k->AddLines(&p[1], (UINT32)p.size() - 1); k->EndFigure(D2D1_FIGURE_END_CLOSED);
            }
            if (SUCCEEDED(k->Close())) { s->clip = g; g = nullptr; }
        }
        drop(k); drop(g);
    }
    lua_pushboolean(L, 1); return 1;
}
static int l_finish(lua_State*) {
    if (!cur) return 0;
    cur = 0; check(ctx->EndDraw(), "painting"); ctx->SetTarget(nullptr); return 0;
}
static int l_screen(lua_State* L) { lua_pushinteger(L, g_scrW); lua_pushinteger(L, g_scrH); return 2; }
static int l_plain(lua_State* L) { lua_pushboolean(L, g_plain); return 1; }
static int l_top(lua_State*) { if (g_wnd) SetWindowPos(g_wnd, HWND_TOPMOST, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE | SWP_NOOWNERZORDER); return 0; }


// for the 3D map (scene.cpp)
ID3D11Device* gfxDevice() { return d3d; }
ID3D11DeviceContext* gfxContext() { return d3dctx; }
ID2D1DeviceContext* gfxPainter() { return ctx; }
bool gfxPainting() { return cur != 0; }
bool gfxSoftware() { return g_plain; }

void openGraphics(lua_State* L) {
    static const luaL_Reg f[] = {{"imgmem", l_imgmem}, {"imgfile", l_imgfile}, {"imginfo", l_imginfo}, {"imgfree", l_imgfree}, {"text", l_text}, {"textsize", l_textsize}, {"fill", l_fill}, {"frame", l_frame},
        {"line", l_line}, {"ellipse", l_ellipse}, {"poly", l_poly}, {"img", l_img}, {"imgrot", l_imgrot}, {"clip", l_clip}, {"surface", l_surface}, {"resize", l_resize}, {"place", l_place}, {"round", l_round},
        {"begin", l_begin}, {"finish", l_finish}, {"screen", l_screen}, {"plain", l_plain}, {"top", l_top},
        {nullptr, nullptr}};
    lua_getglobal(L, "H"); luaL_setfuncs(L, f, 0); lua_pop(L, 1);
}
