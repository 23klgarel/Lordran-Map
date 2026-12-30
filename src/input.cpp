// Controller (XInput, the same way the game reads it) and keyboard.
#include "host.h"
#include <atomic>
struct Pad { WORD buttons; BYTE lt, rt; SHORT lx, ly, rx, ry; };
struct State { DWORD packet; Pad pad; };
typedef DWORD (WINAPI *GetState)(DWORD, State*);
static GetState g_get = nullptr;

static int l_pad(lua_State* L) {
    if (!g_get) {
        for (const wchar_t* n : {L"xinput1_4.dll", L"xinput1_3.dll", L"xinput9_1_0.dll"}) {
            HMODULE m = LoadLibraryW(n);
            if (m && (g_get = (GetState)(void*)GetProcAddress(m, "XInputGetState"))) break;
        }
        if (!g_get) return 0;
    }
    State s = {};
    if (g_get((DWORD)luaL_checkinteger(L, 1), &s)) return 0;
    lua_pushinteger(L, s.pad.buttons); lua_pushinteger(L, s.pad.lt); lua_pushinteger(L, s.pad.rt);
    lua_pushinteger(L, s.pad.lx); lua_pushinteger(L, s.pad.ly); lua_pushinteger(L, s.pad.rx); lua_pushinteger(L, s.pad.ry);
    return 7;
}

// ---------------------------------------------------------------- the keys of the map
// The game listens to every key with a hook of its own. While it stands still that hook doesn't answer, so Windows would hold back each key for up to a third of a second.
// While the map or the menu is open a hook of ours comes first and keeps the few keys the map uses: they are there at once, and the game never sees them (nobody walks off while the map moves).
// Everything else (Alt + Tab, the Windows key, other programs) goes on as always. Only "is it down right now" is known, nothing is written down.
static std::atomic<bool> g_want{false}, g_ours[256], g_got[256];      // the map is open; keys it uses; keys that are down and were kept
static std::atomic<ULONGLONG> g_till{0};
static HANDLE g_hookDone = nullptr; static DWORD g_hookThread = 0;
static bool rawKey(int k) { return (GetAsyncKeyState(k) & 0x8000) != 0; }
static bool gameInFront() { DWORD p = 0; HWND w = GetForegroundWindow(); if (w) GetWindowThreadProcessId(w, &p); return p && (p == gamePid() || p == GetCurrentProcessId()); }
static bool keep(DWORD k, bool up) {
    if (k > 255) return false;
    if (g_got[k]) { if (up) g_got[k] = false; return true; }           // it was kept when it went down: the game doesn't see it come up either
    if (up || !g_want || !g_ours[k] || rawKey(VK_CONTROL) || rawKey(VK_MENU) || rawKey(VK_LWIN) || rawKey(VK_RWIN) || !gameInFront()) return false;
    g_got[k] = true; return true;
}
static LRESULT CALLBACK onKey(int n, WPARAM w, LPARAM l) {
    if (n == HC_ACTION) { auto* k = (KBDLLHOOKSTRUCT*)l; if (keep(k->vkCode, (k->flags & LLKHF_UP) != 0)) return 1; }
    return CallNextHookEx(nullptr, n, w, l);
}
#define onReal onKey
static bool anyKept() { for (auto& g : g_got) if (g) return true; return false; }
static DWORD WINAPI hookLoop(void*) {                                    // a thread of its own: keys never wait for the drawing
    MSG m; PeekMessageW(&m, nullptr, 0, 0, PM_NOREMOVE); SetEvent(g_hookDone); HHOOK h = nullptr; bool told = false; SetThreadPriority(GetCurrentThread(), THREAD_PRIORITY_ABOVE_NORMAL);
    for (;;) {
        MsgWaitForMultipleObjects(0, nullptr, FALSE, h ? 20 : INFINITE, QS_ALLINPUT);
        while (PeekMessageW(&m, nullptr, 0, 0, PM_REMOVE)) if (m.message == WM_QUIT) return 0;
        if (g_want && !h) { h = SetWindowsHookExW(WH_KEYBOARD_LL, onReal, GetModuleHandleW(nullptr), 0); if (!h && !told) { told = true; logf("the keys of the map can't be kept from the game (%lu)", GetLastError()); } if (!h) g_want = false; }
        if (!g_want && h && (!anyKept() || GetTickCount64() > g_till)) { UnhookWindowsHookEx(h); h = nullptr; for (auto& g : g_got) g = false; }
    }
}
// grab({keys}) from now on these belong to the map; grab(false): not any more (a key that is still held is kept until it is let go, 2 seconds at most)
static int l_grab(lua_State* L) {
    if (!lua_istable(L, 1)) { if (g_want) { g_till = GetTickCount64() + 2000; g_want = false; PostThreadMessageW(g_hookThread, WM_NULL, 0, 0); } return 0; }
    for (auto& g : g_ours) g = false;
    for (int i = 1; lua_rawgeti(L, 1, i) != LUA_TNIL; i++) { g_ours[lua_tointeger(L, -1) & 255] = true; lua_pop(L, 1); }
    lua_pop(L, 1); g_want = true;
    if (!g_hookThread) { g_hookDone = CreateEventW(nullptr, TRUE, FALSE, nullptr); if (HANDLE t = CreateThread(nullptr, 0, hookLoop, nullptr, 0, &g_hookThread)) { WaitForSingleObject(g_hookDone, 1000); CloseHandle(t); } }
    PostThreadMessageW(g_hookThread, WM_NULL, 0, 0); return 0;
}
static int l_key(lua_State* L) { int k = (int)luaL_checkinteger(L, 1) & 255; lua_pushboolean(L, g_got[k] || rawKey(k)); return 1; }
// the key at a place of the keyboard, whatever letter is on it there (W A S D are Z Q S D on a French one)
static int l_keyat(lua_State* L) { lua_pushinteger(L, MapVirtualKeyW((UINT)luaL_checkinteger(L, 1), MAPVK_VSC_TO_VK)); return 1; }
void openInput(lua_State* L) {
    lua_getglobal(L, "H");
    lua_pushcfunction(L, l_pad); lua_setfield(L, -2, "pad");
    lua_pushcfunction(L, l_key); lua_setfield(L, -2, "key");
    lua_pushcfunction(L, l_grab); lua_setfield(L, -2, "mykeys");      // (not "grab": the engine has had a function of that name for a long time, it takes a picture of the screen)
    lua_pushcfunction(L, l_keyat); lua_setfield(L, -2, "keyat");
    lua_pop(L, 1);
}
