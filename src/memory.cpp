// Reading and writing the game's memory, small code patches, calls into the game. Only the game itself is ever opened.
#include "host.h"

static HANDLE   g_proc = nullptr;
static DWORD    g_pid = 0;
static uint64_t g_base = 0, g_size = 0;
typedef LONG (NTAPI *NtProc)(HANDLE);
extern "C" LONG NTAPI NtSuspendProcess(HANDLE); extern "C" LONG NTAPI NtResumeProcess(HANDLE);      // Windows pauses the game while the map is open, and lets it go on
static NtProc ntSuspend = NtSuspendProcess, ntResume = NtResumeProcess;

DWORD findProcess(const wchar_t* exe) {
    HANDLE s = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
    if (s == INVALID_HANDLE_VALUE) return 0;
    PROCESSENTRY32W e; e.dwSize = sizeof e; DWORD pid = 0;
    for (BOOL ok = Process32FirstW(s, &e); ok; ok = Process32NextW(s, &e)) if (!_wcsicmp(e.szExeFile, exe)) { pid = e.th32ProcessID; break; }
    CloseHandle(s);
    return pid;
}
struct FindWin { DWORD pid; HWND best; long area; };
static BOOL CALLBACK enumWin(HWND h, LPARAM p) {
    auto f = (FindWin*)p; DWORD pid = 0; GetWindowThreadProcessId(h, &pid);
    if (pid != f->pid || !IsWindowVisible(h) || IsIconic(h)) return TRUE;
    RECT r; GetWindowRect(h, &r); long a = (r.right - r.left) * (r.bottom - r.top);
    if (a > f->area) { f->area = a; f->best = h; }
    return TRUE;
}
HWND mainWindowOf(DWORD pid) { FindWin f = {pid, nullptr, 0}; EnumWindows(enumWin, (LPARAM)&f); return f.best; }

static bool rd(uint64_t a, void* out, size_t n) {
    if (!g_proc || a < 0x10000 || a > 0x7FFFFFFFFFFFull) return false;
    SIZE_T got = 0;
    return ReadProcessMemory(g_proc, (LPCVOID)a, out, n, &got) && got == n;
}

static int l_findgame(lua_State* L) { lua_pushinteger(L, findProcess(widen(luaL_checkstring(L, 1)).c_str())); return 1; }
void leftPaused();
static int l_attach(lua_State* L) {
    DWORD pid = (DWORD)luaL_checkinteger(L, 1);
    if (g_proc) { CloseHandle(g_proc); g_proc = nullptr; g_base = 0; }
// read, and let it stand still: nothing in the game can be changed with this handle
    HANDLE p = OpenProcess(PROCESS_VM_READ | PROCESS_QUERY_INFORMATION | PROCESS_SUSPEND_RESUME | SYNCHRONIZE, FALSE, pid);
    if (!p) { DWORD e = GetLastError(); lua_pushnil(L); lua_pushinteger(L, e); return 2; }
    // where its exe sits in memory
    HANDLE s = INVALID_HANDLE_VALUE;
    for (int i = 0; i < 5 && s == INVALID_HANDLE_VALUE; i++) { s = CreateToolhelp32Snapshot(TH32CS_SNAPMODULE, pid); if (s == INVALID_HANDLE_VALUE) Sleep(20); }
    if (s != INVALID_HANDLE_VALUE) {
        MODULEENTRY32W m; m.dwSize = sizeof m;
        if (Module32FirstW(s, &m)) { g_base = (uint64_t)m.modBaseAddr; g_size = m.modBaseSize; }
        CloseHandle(s);
    }
    if (!g_base) { CloseHandle(p); lua_pushnil(L); lua_pushinteger(L, 0); return 2; }
    g_proc = p; g_pid = pid;
    leftPaused();
    lua_pushinteger(L, (lua_Integer)g_base); lua_pushinteger(L, (lua_Integer)g_size);
    return 2;
}
static int l_alive(lua_State* L) { lua_pushboolean(L, g_proc && WaitForSingleObject(g_proc, 0) == WAIT_TIMEOUT); return 1; }
static int l_detach(lua_State*) { if (g_proc) CloseHandle(g_proc); g_proc = nullptr; g_base = 0; g_pid = 0; return 0; }

template <typename T> static bool get(lua_State* L, T* v) { return rd((uint64_t)luaL_checkinteger(L, 1), v, sizeof(T)); }
static int l_ru8(lua_State* L)  { uint8_t v;  if (!get(L, &v)) return 0; lua_pushinteger(L, v); return 1; }
static int l_ru16(lua_State* L) { uint16_t v; if (!get(L, &v)) return 0; lua_pushinteger(L, v); return 1; }
static int l_ru32(lua_State* L) { uint32_t v; if (!get(L, &v)) return 0; lua_pushinteger(L, v); return 1; }
static int l_ri32(lua_State* L) { int32_t v;  if (!get(L, &v)) return 0; lua_pushinteger(L, v); return 1; }
static int l_r64(lua_State* L)  { int64_t v;  if (!get(L, &v)) return 0; lua_pushinteger(L, v); return 1; }
static int l_rf(lua_State* L)   { float v;    if (!get(L, &v)) return 0; lua_pushnumber(L, v); return 1; }
static int l_rbytes(lua_State* L) {
    lua_Integer n = luaL_checkinteger(L, 2); if (n <= 0 || n > (64 << 20)) return 0;
    std::vector<char> b((size_t)n);
    if (!rd((uint64_t)luaL_checkinteger(L, 1), b.data(), (size_t)n)) return 0;
    lua_pushlstring(L, b.data(), (size_t)n); return 1;
}
// follow a chain: start, offsets...; every step but the last reads a pointer. nil when one of them is 0 or unreadable
static int l_chain(lua_State* L) {
    uint64_t a = (uint64_t)luaL_checkinteger(L, 1); int n = lua_gettop(L);
    for (int i = 2; i <= n; i++) {
        uint64_t p; if (!rd(a, &p, 8) || p < 0x10000) return 0;
        a = p + (uint64_t)luaL_checkinteger(L, i);
    }
    lua_pushinteger(L, (lua_Integer)a); return 1;
}

static volatile bool g_frozen = false;
static void freezeGame(bool on) {
    if (!g_proc) { g_frozen = false; return; }
    if (on && !g_frozen && ntSuspend) { if (ntSuspend(g_proc) >= 0) g_frozen = true; }
    else if (!on && g_frozen && ntResume) { ntResume(g_proc); g_frozen = false; }
}
// a note while the menu holds the game: should this program ever be ended right then, its next start lets the game go again
static void pausedNote(bool on) {
    std::wstring p = g_home + L"\\paused.txt";
    if (!on) { DeleteFileW(p.c_str()); return; }
    if (FILE* f = _wfopen(p.c_str(), L"wb")) { fprintf(f, "%lu", (unsigned long)g_pid); fclose(f); }
}
void leftPaused() {
    std::wstring p = g_home + L"\\paused.txt"; unsigned long was = 0;
    FILE* f = _wfopen(p.c_str(), L"rb"); if (!f) return;
    int k = fscanf(f, "%lu", &was); fclose(f); DeleteFileW(p.c_str());
    if (k == 1 && was == g_pid && g_proc) { g_frozen = true; freezeGame(false); logf("the game was still paused from last time: it runs again"); }
}
void emergencyResume() { if (g_frozen && g_proc && ntResume) { ntResume(g_proc); g_frozen = false; pausedNote(false); } }
bool gameFrozen() { return g_frozen; }
static bool calmWindows();
static int l_freeze(lua_State* L) {
    bool was = g_frozen; if (lua_toboolean(L, 1) && !was && g_proc) calmWindows();
    freezeGame(lua_toboolean(L, 1)); if (was != g_frozen) pausedNote(g_frozen);
    lua_pushboolean(L, g_frozen); return 1;
}

// Windows calls a window that doesn't answer for 5 s "not responding", lays a white copy over it and offers to close it.
// The game stands still on purpose while the menu or the map is open, so that is switched off for it (user32 sits at the same place in every program).
static DWORD g_calmPid = 0; static bool g_calm = false;
static bool calmWindows() {
    if (g_calmPid == g_pid) return g_calm;
// the switch sits inside the game, and this program changes nothing in there: the short breath does it
    g_calmPid = g_pid; g_calm = false; logf("while the map is open the game gets a short breath every few seconds"); return false;
}
// the second net: when Windows laid its copy over the game anyway, or the switch above didn't work, let the game answer for a moment
static ULONGLONG g_stillSince = 0; static bool g_breathe = false;
HWND mainWindowOf(DWORD pid);
bool breatheGame(bool busy) {              // busy: a button or a stick is held. The game would see it, so the breath waits a little longer for a moment without
    if (!g_frozen || !g_proc) { g_stillSince = 0; return false; }
    ULONGLONG t = GetTickCount64(); if (!g_stillSince) { g_stillSince = t; return false; }
    typedef HWND(WINAPI * Ghost)(HWND);
    static Ghost ghost = (Ghost)(void*)GetProcAddress(GetModuleHandleW(L"user32.dll"), "GhostWindowFromHungWindow");
    static HWND wnd = nullptr; static DWORD wndPid = 0; if (wndPid != g_pid) { wndPid = g_pid; wnd = mainWindowOf(g_pid); }
    if (!g_breathe && ghost && wnd && ghost(wnd)) { g_breathe = true; logf("Windows took the paused game for a crashed one: it gets a short breath every few seconds"); g_stillSince = 0; }
    if (g_calm && !g_breathe) return false;
    if (g_stillSince && t - g_stillSince < (busy ? 4300 : 3500)) return false;
    ntResume(g_proc); Sleep(45); ntSuspend(g_proc); g_stillSince = GetTickCount64();
    return true;
}
static int l_breathe(lua_State* L) { lua_pushboolean(L, breatheGame(lua_toboolean(L, 1))); return 1; }

// look for bytes in the game's code: "48 8B ?? 05". Returns the places (at most 4)
static int l_scan(lua_State* L) {
    const char* s = luaL_checkstring(L, 1);
    std::vector<int> pat;
    while (*s) { while (*s == ' ') s++; if (!*s) break; if (*s == '?') { pat.push_back(-1); while (*s == '?') s++; } else { char* e; pat.push_back((int)strtol(s, &e, 16) & 255); if (e == s) break; s = e; } }
    if (pat.empty() || pat[0] < 0 || !g_base) return 0;
    IMAGE_DOS_HEADER d; IMAGE_NT_HEADERS64 n;
    if (!rd(g_base, &d, sizeof d) || !rd(g_base + d.e_lfanew, &n, sizeof n)) return 0;
    int found = 0; lua_newtable(L);
    for (int i = 0; i < n.FileHeader.NumberOfSections && found < 4; i++) {
        IMAGE_SECTION_HEADER h;
        if (!rd(g_base + d.e_lfanew + 24 + n.FileHeader.SizeOfOptionalHeader + i * sizeof h, &h, sizeof h)) continue;
        if (!(h.Characteristics & IMAGE_SCN_MEM_EXECUTE)) continue;
        const size_t STEP = 1 << 20; std::vector<uint8_t> b(STEP + pat.size());
        for (uint64_t o = 0; o < h.Misc.VirtualSize && found < 4; o += STEP) {
            size_t want = (size_t)std::min<uint64_t>(STEP + pat.size() - 1, h.Misc.VirtualSize - o);
            if (!rd(g_base + h.VirtualAddress + o, b.data(), want)) continue;
            for (size_t k = 0; k + pat.size() <= want && k < STEP; k++) {
                if (b[k] != pat[0]) continue;
                size_t j = 1; while (j < pat.size() && (pat[j] < 0 || b[k + j] == pat[j])) j++;
                if (j == pat.size()) { lua_pushinteger(L, (lua_Integer)(g_base + h.VirtualAddress + o + k)); lua_rawseti(L, -2, ++found); if (found >= 4) break; }
            }
        }
    }
    return 1;
}

DWORD gamePid() { return g_pid; }
static int l_front(lua_State* L) {        // is the game in front? (or this program)
    HWND h = GetForegroundWindow(); DWORD pid = 0; if (h) GetWindowThreadProcessId(h, &pid);
    lua_pushinteger(L, pid); return 1;
}
static int l_pid(lua_State* L) { lua_pushinteger(L, g_pid); return 1; }
static int l_mypid(lua_State* L) { lua_pushinteger(L, GetCurrentProcessId()); return 1; }
static int l_follow(lua_State*) { if (g_pid) { HWND h = mainWindowOf(g_pid); if (h) followGame(h); } return 0; }
// many bytes at once out of many places: {address, length, ...} -> one string each, false where nothing is
static int l_many(lua_State* L) {
    luaL_checktype(L, 1, LUA_TTABLE); int n = (int)lua_rawlen(L, 1) / 2; lua_createtable(L, n, 0); static std::vector<char> b;
    for (int i = 0; i < n; i++) {
        lua_rawgeti(L, 1, i * 2 + 1); lua_rawgeti(L, 1, i * 2 + 2); uint64_t a = (uint64_t)lua_tointeger(L, -2); size_t k = (size_t)lua_tointeger(L, -1); lua_pop(L, 2);
        if (k > (8 << 20)) k = 0;
        if (b.size() < k) b.resize(k);
        if (k && rd(a, b.data(), k)) lua_pushlstring(L, b.data(), k); else lua_pushboolean(L, 0);
        lua_rawseti(L, -2, i + 1);
    }
    return 1;
}
// ---------- files: swapping a finished file in, looking into a folder ----------
static int l_swap(lua_State* L) { lua_pushboolean(L, MoveFileExW(widen(luaL_checkstring(L, 1)).c_str(), widen(luaL_checkstring(L, 2)).c_str(), MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH)); return 1; }
static int l_read(lua_State* L) {         // a whole file, nil when it isn't there
    HANDLE f = CreateFileW(widen(luaL_checkstring(L, 1)).c_str(), GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, nullptr, OPEN_EXISTING, 0, nullptr); if (f == INVALID_HANDLE_VALUE) return 0;
    DWORD n = GetFileSize(f, nullptr), got = 0; if (n > (64u << 20)) { CloseHandle(f); return 0; } std::vector<char> b(n + 1); BOOL ok = ReadFile(f, b.data(), n, &got, nullptr); CloseHandle(f);
    if (!ok) return 0;
    lua_pushlstring(L, b.data(), got); return 1;
}
static int l_write(lua_State* L) {
    size_t n; const char* s = luaL_checklstring(L, 2, &n); HANDLE f = CreateFileW(widen(luaL_checkstring(L, 1)).c_str(), GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS, 0, nullptr); if (f == INVALID_HANDLE_VALUE) { lua_pushboolean(L, 0); return 1; }
    DWORD w = 0; BOOL ok = WriteFile(f, s, (DWORD)n, &w, nullptr) && w == n; CloseHandle(f); lua_pushboolean(L, ok); return 1;
}
static int l_folder(lua_State* L) { lua_pushboolean(L, CreateDirectoryW(widen(luaL_checkstring(L, 1)).c_str(), nullptr) || GetLastError() == ERROR_ALREADY_EXISTS); return 1; }
static int l_files(lua_State* L) {        // folder -> name = size
    WIN32_FIND_DATAW d; lua_newtable(L); HANDLE f = FindFirstFileW((widen(luaL_checkstring(L, 1)) + L"\\*").c_str(), &d); if (f == INVALID_HANDLE_VALUE) return 1;
    do if (!(d.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY)) { lua_pushinteger(L, ((lua_Integer)d.nFileSizeHigh << 32) | d.nFileSizeLow); lua_setfield(L, -2, narrow(d.cFileName).c_str()); } while (FindNextFileW(f, &d));
    FindClose(f); return 1;
}
static int l_log(lua_State* L) { logf("%s", luaL_checkstring(L, 1)); return 0; }
static int l_now(lua_State* L) { lua_pushnumber(L, nowMs()); return 1; }
static int l_quit(lua_State*) { g_quit = true; return 0; }
static int l_fileversion(lua_State* L) {
    wchar_t p[MAX_PATH]; DWORD n = MAX_PATH; if (!g_proc || !QueryFullProcessImageNameW(g_proc, 0, p, &n)) return 0;
    DWORD z, s = GetFileVersionInfoSizeW(p, &z); if (!s) return 0;
    std::vector<char> b(s); VS_FIXEDFILEINFO* f; UINT l;
    if (!GetFileVersionInfoW(p, 0, s, b.data()) || !VerQueryValueW(b.data(), L"\\", (void**)&f, &l)) return 0;
    lua_pushinteger(L, ((lua_Integer)f->dwFileVersionMS << 32) | f->dwFileVersionLS); return 1;
}

void openMemory(lua_State* L) {
    static const luaL_Reg f[] = {{"find", l_findgame}, {"attach", l_attach}, {"alive", l_alive}, {"detach", l_detach}, {"ru8", l_ru8}, {"ru16", l_ru16}, {"ru32", l_ru32}, {"ri32", l_ri32},
        {"r64", l_r64}, {"rf", l_rf}, {"rbytes", l_rbytes}, {"chain", l_chain}, {"freeze", l_freeze}, {"breathe", l_breathe}, {"scan", l_scan},
        {"front", l_front}, {"pid", l_pid}, {"mypid", l_mypid}, {"follow", l_follow}, {"many", l_many}, {"swap", l_swap}, {"folder", l_folder}, {"files", l_files}, {"read", l_read}, {"write", l_write}, {"log", l_log}, {"now", l_now},
        {"quit", l_quit}, {"fileversion", l_fileversion}, {nullptr, nullptr}};
    luaL_newlib(L, f); lua_setglobal(L, "H");
}
