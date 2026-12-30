// Lordran Map: the engine under it. It only offers:
//   - a see-through, click-through window over the game, drawn with the graphics card (graphics.cpp, scene.cpp)
//   - reading the game's memory, and pausing the game while the map is open (memory.cpp)
//   - controller and keyboard (input.cpp), the window of the game (window.cpp), finding the way (nav.cpp)
// Everything you see is made of the scripts (Lua). It never changes a file of the game and can't write into its memory.
#include "host.h"
#include <ctime>

HWND      g_wnd = nullptr;
HINSTANCE g_inst = nullptr;
int       g_scrW = 1920, g_scrH = 1080, g_scrX = 0, g_scrY = 0;
bool      g_quit = false;
static bool g_relaunch = false;
std::wstring g_home;           // the folder of the game that runs, before that the program's own
std::wstring g_files;
static std::wstring g_base;    // Documents\Souls Overlay
static std::wstring g_user;    // C:\Users\somebody
static const Game GAMES[] = {
    {"dsr", "Dark Souls Remastered", L"DarkSoulsRemastered.exe", L"\\Documents\\DSR Overlay", L"DSROverlayApp", nullptr},
};
const Game* g_game = nullptr;
static void pick(const Game& g) { g_game = &g; }
static UINT WM_TRAY = WM_APP + 1;
static void tell(const wchar_t* s) { MessageBoxW(nullptr, s, APP_NAME, MB_OK | MB_ICONINFORMATION | MB_SETFOREGROUND | MB_TOPMOST); }

// ---------------------------------------------------------------- log (app_log.txt in the folder of the game)
void logf(const char* fmt, ...) {
    char buf[1400];
    va_list ap; va_start(ap, fmt); vsnprintf(buf, sizeof buf, fmt, ap); va_end(ap);
    SYSTEMTIME t; GetLocalTime(&t);
    std::wstring p = g_home + L"\\app_log.txt";
    HANDLE f = CreateFileW(p.c_str(), FILE_APPEND_DATA, FILE_SHARE_READ | FILE_SHARE_WRITE, nullptr, OPEN_ALWAYS, 0, nullptr);
    if (f == INVALID_HANDLE_VALUE) return;
    char line[1500];
    int n = snprintf(line, sizeof line, "%04d-%02d-%02d %02d:%02d:%02d  %s\r\n", t.wYear, t.wMonth, t.wDay, t.wHour, t.wMinute, t.wSecond, buf);
    DWORD w; WriteFile(f, line, (DWORD)n, &w, nullptr);
    CloseHandle(f);
}
static void trimLog() {
    std::wstring p = g_home + L"\\app_log.txt";
    WIN32_FILE_ATTRIBUTE_DATA d;
    if (GetFileAttributesExW(p.c_str(), GetFileExInfoStandard, &d) && d.nFileSizeLow > 200000) DeleteFileW(p.c_str());
}

double nowMs() {
    static LARGE_INTEGER f = {}, s = {};
    if (!f.QuadPart) { QueryPerformanceFrequency(&f); QueryPerformanceCounter(&s); }
    LARGE_INTEGER c; QueryPerformanceCounter(&c);
    return 1000.0 * (double)(c.QuadPart - s.QuadPart) / (double)f.QuadPart;
}

std::wstring widen(const char* s, size_t n) {
    if (n == (size_t)-1) n = strlen(s);
    int k = MultiByteToWideChar(CP_UTF8, 0, s, (int)n, nullptr, 0);
    std::wstring w(k, 0);
    if (k) MultiByteToWideChar(CP_UTF8, 0, s, (int)n, &w[0], k);
    return w;
}
std::string narrow(const std::wstring& w) {
    int k = WideCharToMultiByte(CP_UTF8, 0, w.c_str(), (int)w.size(), nullptr, 0, nullptr, nullptr);
    std::string s(k, 0);
    if (k) WideCharToMultiByte(CP_UTF8, 0, w.c_str(), (int)w.size(), &s[0], k, nullptr, nullptr);
    return s;
}

// ---------------------------------------------------------------- window
static void tray(bool add, const wchar_t* say = nullptr) {
    NOTIFYICONDATAW n = {}; n.cbSize = sizeof n; n.hWnd = g_wnd; n.uID = 1;
    if (add) {
        n.uFlags = NIF_MESSAGE | NIF_ICON | NIF_TIP; n.uCallbackMessage = WM_TRAY;
        n.hIcon = LoadIconW(g_inst, MAKEINTRESOURCEW(1)); if (!n.hIcon) n.hIcon = LoadIconW(nullptr, IDI_APPLICATION);
        wcscpy(n.szTip, APP_NAME L" (right-click to close it)");
        if (say) { n.uFlags |= NIF_INFO; n.dwInfoFlags = NIIF_NONE; wcscpy(n.szInfoTitle, APP_NAME); wcsncpy(n.szInfo, say, 250); }
        Shell_NotifyIconW(NIM_ADD, &n);
    } else Shell_NotifyIconW(NIM_DELETE, &n);
}
static LRESULT CALLBACK wndProc(HWND h, UINT m, WPARAM w, LPARAM l) {
    if (m == WM_TRAY && (LOWORD(l) == WM_RBUTTONUP || LOWORD(l) == WM_LBUTTONUP)) {
        HMENU menu = CreatePopupMenu();
        AppendMenuW(menu, MF_STRING, 1, L"Close " APP_NAME);
        POINT p; GetCursorPos(&p); SetForegroundWindow(h);
        if (TrackPopupMenu(menu, TPM_RETURNCMD | TPM_RIGHTBUTTON, p.x, p.y, 0, h, nullptr) == 1) g_quit = true;
        DestroyMenu(menu);
        return 0;
    }
    switch (m) {
        case WM_NCHITTEST: return HTTRANSPARENT;
        case WM_MOUSEACTIVATE: return MA_NOACTIVATE;
        case WM_CLOSE: g_quit = true; return 0;
        case WM_ENDSESSION: if (w) g_quit = true; return 0;
        case WM_DISPLAYCHANGE: screenChanged(); return 0;
    }
    return DefWindowProcW(h, m, w, l);
}
// the overlay's sizes are worked out for one screen: when that changes, it starts itself again
static HMONITOR g_mon = nullptr;
void screenChanged() { g_mon = nullptr; }
static void relaunch(const char* why) {
    logf("starting again: %s", why);
    g_relaunch = true; g_quit = true;
}
// called now and then: is the game on another screen, or did the screen change its size?
void followGame(HWND game) {
    HMONITOR m = MonitorFromWindow(game ? game : g_wnd, MONITOR_DEFAULTTOPRIMARY);
    if (!game && !g_mon) m = MonitorFromPoint(POINT{0, 0}, MONITOR_DEFAULTTOPRIMARY);
    if (m == g_mon) return;
    MONITORINFO i = {}; i.cbSize = sizeof i;
    if (!GetMonitorInfoW(m, &i)) return;
    int w = i.rcMonitor.right - i.rcMonitor.left, h = i.rcMonitor.bottom - i.rcMonitor.top;
    if (w < 300 || h < 300) return;
    g_mon = m;
    if (w != g_scrW || h != g_scrH) { relaunch("the screen has another size"); return; }
    if (i.rcMonitor.left != g_scrX || i.rcMonitor.top != g_scrY) {
        g_scrX = i.rcMonitor.left; g_scrY = i.rcMonitor.top;
        gfxMove();
    }
}

static bool makeWindow() {
    WNDCLASSEXW c = {}; c.cbSize = sizeof c; c.lpfnWndProc = wndProc; c.hInstance = g_inst; c.lpszClassName = APP_CLASS;
    c.hCursor = LoadCursorW(nullptr, IDC_ARROW); c.hIcon = LoadIconW(g_inst, MAKEINTRESOURCEW(1));
    RegisterClassExW(&c);
    HWND game = nullptr;
    DWORD pid = findProcess(g_game->exe);
    if (pid) game = mainWindowOf(pid);
    HMONITOR m = game ? MonitorFromWindow(game, MONITOR_DEFAULTTOPRIMARY) : MonitorFromPoint(POINT{0, 0}, MONITOR_DEFAULTTOPRIMARY);
    MONITORINFO i = {}; i.cbSize = sizeof i;
    if (GetMonitorInfoW(m, &i)) {
        g_scrX = i.rcMonitor.left; g_scrY = i.rcMonitor.top;
        g_scrW = i.rcMonitor.right - i.rcMonitor.left; g_scrH = i.rcMonitor.bottom - i.rcMonitor.top;
    }
    g_mon = m;
    return gfxCreateWindow();
}

// ---------------------------------------------------------------- Lua
static lua_State* L = nullptr;
// the scripts, tables and pictures are normal files in the folder "scripts" next to the program. scripts/list.txt: first the version, then the name of every file
static bool readFile(const std::string& name, std::string& s) {
    FILE* f = _wfopen((g_files + L"\\scripts\\" + widen(name.c_str())).c_str(), L"rb"); if (!f) return false;
    char b[65536]; size_t n; s.clear(); while ((n = fread(b, 1, sizeof b, f)) > 0) s.append(b, n); fclose(f); return true;
}
static bool readList(std::string& version, std::vector<std::string>& names) {
    std::string s, l; if (!readFile("list.txt", s)) return false; names.clear(); bool first = true;
    for (char c : s + "\n") { if (c == '\r') continue; if (c != '\n') { l += c; continue; } if (first) version = l, first = false; else if (!l.empty()) names.push_back(l); l.clear(); }
    return true;
}
static int scriptsState() {                // 0: all there, 1: something is missing, 2: from another version
    std::string v; std::vector<std::string> L; if (!readList(v, L) || L.empty()) return 1; if (v != APP_VERSION) return 2;
    for (auto& n : L) if (GetFileAttributesW((g_files + L"\\scripts\\" + widen(n.c_str())).c_str()) == INVALID_FILE_ATTRIBUTES) { logf("scripts/%s is missing", n.c_str()); return 1; }
    return 0;
}
static bool loadPart(const char* file, const char* name) {
    std::string s; if (!readFile(file, s)) { logf("part %s is missing", name); return false; }
    if (luaL_loadbuffer(L, s.data(), s.size(), name) || lua_pcall(L, 0, 0, 0)) { logf("part %s did not start: %s", name, lua_tostring(L, -1)); lua_pop(L, 1); return false; }
    return true;
}
static int l_parts(lua_State* S) {         // every file of the list: name -> text. common/x first, then dsr/x
    std::string v, s; std::vector<std::string> names; if (!readList(v, names)) return 0; lua_newtable(S);
    for (const std::string& pre : {std::string("common/"), std::string(g_game->key) + "/"})
        for (auto& n : names) if (!n.compare(0, pre.size(), pre)) { if (readFile(n, s)) { lua_pushlstring(S, s.data(), s.size()); lua_setfield(S, -2, n.c_str() + pre.size()); } else logf("scripts/%s is missing", n.c_str()); }
    return 1;
}
static int l_again(lua_State* S) { relaunch(luaL_optstring(S, 1, "asked to")); return 0; }
static int traceback(lua_State* S) { luaL_traceback(S, S, lua_tostring(S, 1), 1); return 1; }

// if something goes really wrong: never leave the game standing still, write down where it happened, start once more
static double g_started = 0;
static volatile double g_beat = 0;
static LONG WINAPI onCrash(EXCEPTION_POINTERS* e) {
    emergencyResume();
    HMODULE me = GetModuleHandleW(nullptr); uint64_t a = (uint64_t)e->ExceptionRecord->ExceptionAddress;
    HMODULE in = nullptr; wchar_t nm[MAX_PATH] = L"?";
    if (GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT, (LPCWSTR)a, &in)) GetModuleFileNameW(in, nm, MAX_PATH);
    logf("CRASH %08lx in %s +%llx (own code: %s)", e->ExceptionRecord->ExceptionCode, narrow(nm).c_str(), (unsigned long long)(a - (uint64_t)in), in == me ? "yes" : "no");
    if (nowMs() - g_started > 60000) {
        wchar_t exe[MAX_PATH]; GetModuleFileNameW(nullptr, exe, MAX_PATH);
        wchar_t line[MAX_PATH + 20]; swprintf(line, MAX_PATH + 20, L"\"%ls\" --again", exe);
        STARTUPINFOW si = {}; si.cb = sizeof si; PROCESS_INFORMATION pi = {};
        CreateProcessW(exe, line, nullptr, nullptr, FALSE, 0, nullptr, nullptr, &si, &pi);
    }
    TerminateProcess(GetCurrentProcess(), 3);
    return EXCEPTION_EXECUTE_HANDLER;
}
// a second pair of eyes: when the overlay hangs while the menu holds the game, the game is let go
static DWORD WINAPI watchdog(LPVOID) {
    for (;;) { Sleep(500);
        if (gameFrozen() && nowMs() - g_beat > 6000) { emergencyResume(); logf("the overlay didn't answer: the game runs again"); } }
}

static wchar_t g_me[MAX_PATH];                                                        // where this program belongs, also after its file was moved
static void startAgain() {
    wchar_t* me = g_me;
    std::wstring line = L"\"" + std::wstring(me) + L"\" --again";
    STARTUPINFOW si = {}; si.cb = sizeof si; PROCESS_INFORMATION pi = {};
    if (CreateProcessW(me, &line[0], nullptr, nullptr, FALSE, 0, nullptr, nullptr, &si, &pi)) { CloseHandle(pi.hThread); CloseHandle(pi.hProcess); }
}

// ---------------------------------------------------------------- waiting for a game
// No game yet: only a small sign next to the clock, nothing is drawn and no graphics card is used. Every second a look at which programs run.
static HANDLE g_alone = nullptr;
// the earlier program for this game alone: it is asked to close, two at once would draw everything twice. Its place is held, so it doesn't start beside this one
static bool takeOver(const Game& g) {
    if (!g_alone) g_alone = CreateMutexW(nullptr, FALSE, (std::wstring(L"Local\\") + g.alone).c_str());
    if (!g_alone) return true;
    if (WaitForSingleObject(g_alone, 0) != WAIT_TIMEOUT) return true;
    static bool told = false; if (!told) { told = true; logf("another map for this game is running, this one waits"); tell(L"Another map for this game is already running (Souls Overlay).\n\nClose it first: right-click its sign next to the clock. Then this one starts by itself."); }
    return WaitForSingleObject(g_alone, 0) != WAIT_TIMEOUT;
    HWND w = FindWindowW(g.alone, nullptr); if (w) PostMessageW(w, WM_CLOSE, 0, 0);
    if (WaitForSingleObject(g_alone, 6000) != WAIT_TIMEOUT) { logf("the earlier program for %s was running, it has closed", g.name); return true; }
    return false;
}
static bool g_again = false;             // it started itself again: nothing to say
static const wchar_t g_only[1] = L"";
static const Game* running() {             // two at once: the one in front
    const Game* one = nullptr; DWORD front = 0; GetWindowThreadProcessId(GetForegroundWindow(), &front);
    for (auto& g : GAMES) if (!g_only[0] || widen(g.key) == g_only) if (DWORD p = findProcess(g.exe)) { if (p == front) return &g; if (!one) one = &g; }
    return one;
}
static bool waitForGame() {
    WNDCLASSEXW c = {}; c.cbSize = sizeof c; c.lpfnWndProc = wndProc; c.hInstance = g_inst; c.lpszClassName = APP_CLASS L"Waits"; RegisterClassExW(&c);
    double told = -1e9; bool sign = false;
    if (!running()) takeOver(GAMES[0]);                   // the place is held from the start, so the other program for this game doesn't start beside this one
    while (!g_quit) {
        g_beat = nowMs();
        if (const Game* g = running()) {
            if (takeOver(*g)) { pick(*g); break; }
            if (nowMs() - told > 600000) { told = nowMs(); logf("the earlier program for %s is still running and doesn't close, so this one waits", g->name); }
            CloseHandle(g_alone); g_alone = nullptr;
        }
        if (!sign) { sign = true; logf(APP_NAME8 " %s waits for a game", APP_VERSION); g_wnd = CreateWindowExW(0, APP_CLASS L"Waits", APP_NAME, WS_POPUP, 0, 0, 1, 1, nullptr, nullptr, g_inst, nullptr);
            tray(true, g_again ? nullptr : L"Ready. Start Dark Souls Remastered now. In the game: press the left stick (L3) for the map.");
        }
        double until = nowMs() + 1000;
        while (!g_quit && nowMs() < until) {
            MsgWaitForMultipleObjects(0, nullptr, FALSE, 200, QS_ALLINPUT); MSG m;
            while (PeekMessageW(&m, nullptr, 0, 0, PM_REMOVE)) { TranslateMessage(&m); DispatchMessageW(&m); }
        }
    }
    if (sign) { tray(false); DestroyWindow(g_wnd); g_wnd = nullptr; }
    return g_game && !g_quit;
}
// the game was closed: a little later (its save is looked after first) this program starts fresh and waits for the next one. At once when another game is there already
static void gameOver() {
    static double at = 0, gone = 0; double now = nowMs(); if (now - at < 2000) return; at = now;
    if (findProcess(g_game->exe)) { gone = 0; return; }
    if (!gone) gone = now;
    const Game* g = running(); if (now - gone > 60000 || (g && now - gone > 3000)) relaunch(g ? "another game is there" : "the game was closed");
}

int WINAPI wWinMain(HINSTANCE inst, HINSTANCE, LPWSTR cmd, int) {
    g_inst = inst;
    wchar_t up[MAX_PATH]; if (!GetEnvironmentVariableW(L"USERPROFILE", up, MAX_PATH)) wcscpy(up, L"C:\\Users\\Public");
    bool again = cmd && wcsstr(cmd, L"--again");
// everything stays in the folder of the program. Only when nothing can be written there: Documents
    g_again = again; g_user = up; GetModuleFileNameW(nullptr, g_me, MAX_PATH); g_files = g_me; g_files.resize(g_files.rfind(L'\\')); g_base = g_home = g_files;
    {   std::wstring t = g_home + L"\\write.tmp"; HANDLE f = CreateFileW(t.c_str(), GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS, FILE_FLAG_DELETE_ON_CLOSE, nullptr);
        if (f != INVALID_HANDLE_VALUE) CloseHandle(f); else { g_base = g_home = std::wstring(up) + APP_HOME; CreateDirectoryW((std::wstring(up) + L"\\Documents").c_str(), nullptr); CreateDirectoryW(g_home.c_str(), nullptr); } }
    trimLog();
    if (GetFileAttributesW((g_files + L"\\maps\\" MOD_LINES).c_str()) == INVALID_FILE_ATTRIBUTES) {
        logf("the folder maps is missing"); tell(L"The folder \"maps\" is missing next to this program.\n\nUnpack the whole zip into one folder and start it from there."); return 1; }
    if (int bad = scriptsState()) {
        logf(bad == 1 ? "the folder scripts is missing or not complete" : "the folder scripts is from another version");
        tell(bad == 1 ? L"The folder \"scripts\" next to this program is missing or not complete.\n\nUnpack the whole zip into one folder and start it from there."
                      : L"The folder \"scripts\" next to this program is from another version.\n\nUnpack the whole zip again and let it replace the old files."); return 1; }

    HANDLE mutex = CreateMutexW(nullptr, FALSE, (std::wstring(L"Local\\" APP_CLASS) + g_only).c_str());
    if (WaitForSingleObject(mutex, again ? 5000 : 0) == WAIT_TIMEOUT) { if (!again) tell(APP_NAME L" is running already.\n\nIts sign is next to the clock (maybe behind the small arrow). Right-click it to close it."); return 0; }
    GetModuleFileNameW(nullptr, g_me, MAX_PATH);

    HMODULE u = GetModuleHandleW(L"user32.dll");
    auto dpi = (BOOL(WINAPI*)(HANDLE))(void*)GetProcAddress(u, "SetProcessDpiAwarenessContext");
    if (!dpi || !dpi((HANDLE)-4)) SetProcessDPIAware();
    CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
    SetPriorityClass(GetCurrentProcess(), ABOVE_NORMAL_PRIORITY_CLASS);                // stay smooth while the game is busy

    g_started = g_beat = nowMs();
    SetUnhandledExceptionFilter(onCrash);
    CreateThread(nullptr, 0, watchdog, nullptr, 0, nullptr);
    if (!waitForGame()) { if (g_relaunch) { ReleaseMutex(mutex); startAgain(); } return 0; }
    logf(APP_NAME8 " %s started for %s", APP_VERSION, g_game->name);
    if (!makeWindow()) { logf("no window, giving up"); return 1; }
    tray(true);

    L = luaL_newstate();
    // of Lua only what the scripts use: nothing in here can open files, start programs or load libraries
    static const luaL_Reg LIBS[] = {{"_G", luaopen_base}, {LUA_COLIBNAME, luaopen_coroutine}, {LUA_TABLIBNAME, luaopen_table}, {LUA_STRLIBNAME, luaopen_string}, {LUA_MATHLIBNAME, luaopen_math}, {LUA_UTF8LIBNAME, luaopen_utf8}, {LUA_DBLIBNAME, luaopen_debug}};
    for (auto& l : LIBS) { luaL_requiref(L, l.name, l.func, 1); lua_pop(L, 1); }
    lua_newtable(L);
    lua_pushcfunction(L, [](lua_State* S) -> int { lua_pushinteger(S, (lua_Integer)time(nullptr)); return 1; }); lua_setfield(L, -2, "time");
    lua_pushcfunction(L, [](lua_State* S) -> int { time_t t = time(nullptr); char b[80]; size_t n = strftime(b, sizeof b, luaL_checkstring(S, 1), localtime(&t)); lua_pushlstring(S, b, n); return 1; }); lua_setfield(L, -2, "date");
    lua_setglobal(L, "os");
    openMemory(L); openGraphics(L); openScene(L); openInput(L); openWindow(L);
    openNav(L); lua_pushstring(L, APP_NAME8); lua_setglobal(L, "HOST_MOD");
    lua_pushstring(L, narrow(g_files).c_str()); lua_setglobal(L, "HOST_FILES");
    lua_register(L, "HOST_AGAIN", l_again); lua_register(L, "HOST_PARTS", l_parts); lua_pushstring(L, g_game->version ? g_game->version : APP_VERSION); lua_setglobal(L, "HOST_VERSION"); lua_pushstring(L, narrow(g_home).c_str()); lua_setglobal(L, "HOST_HOME"); lua_pushstring(L, g_game->key); lua_setglobal(L, "HOST_GAME"); lua_pushstring(L, narrow(g_user).c_str()); lua_setglobal(L, "HOST_USER");
    bool ok = loadPart("common/core/boot.lua", "=core/boot");
    if (!ok) { logf("the overlay could not start"); tray(false); return 2; }

    int errors = 0;
    while (!g_quit) {
        g_beat = nowMs();
        MSG msg;
        while (PeekMessageW(&msg, nullptr, 0, 0, PM_REMOVE)) {
            if (msg.message == WM_QUIT) g_quit = true;
            TranslateMessage(&msg); DispatchMessageW(&msg);
        }
        gameOver(); if (g_quit) break;
        // one round of the overlay: returns -1 when something has to be shown now, else how many ms it can wait
        lua_pushcfunction(L, traceback);
        lua_getglobal(L, "HOST_FRAME");
        double wait = 15;
        if (lua_pcall(L, 0, 1, -2)) {
            if (errors++ < 20) logf("error: %s", lua_tostring(L, -1));
        } else wait = lua_tonumber(L, -1);
        lua_settop(L, 0);
        if (wait < 0) { if (!gfxPresent()) { relaunch("the graphics card was reset"); } }
        else if (wait > 0) MsgWaitForMultipleObjects(0, nullptr, FALSE, (DWORD)(wait > 50 ? 50 : (wait < 1 ? 1 : wait)), QS_ALLINPUT);
    }
    lua_getglobal(L, "HOST_STOP"); if (lua_isfunction(L, -1)) { lua_pushboolean(L, g_relaunch); lua_pcall(L, 1, 0, 0); }
    logf("closed");
    tray(false);
    stopNav(); gfxStop();
    if (g_relaunch) { ReleaseMutex(mutex); startAgain(); }
    return 0;
}
