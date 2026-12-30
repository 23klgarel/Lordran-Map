// Around the game: its window (borderless).
#include "host.h"
static HWND gameWindow() { DWORD p = findProcess(g_game->exe); return p ? mainWindowOf(p) : nullptr; }
static const LONG_PTR EDGES = WS_EX_DLGMODALFRAME | WS_EX_WINDOWEDGE | WS_EX_CLIENTEDGE | WS_EX_STATICEDGE;      // the sunken edge around the picture (Dark Souls 2 has one): left on, it is a thin white line
static LONG_PTR g_style = 0, g_ex = 0; static RECT g_rect; static HWND g_done = nullptr;
static int l_wnd(lua_State* L) {          // x, y, w, h, has a frame, screen x, y, w, h
    HWND h = gameWindow(); if (!h) return 0; RECT r; GetWindowRect(h, &r); MONITORINFO m = {}; m.cbSize = sizeof m; GetMonitorInfoW(MonitorFromWindow(h, MONITOR_DEFAULTTONEAREST), &m);
    lua_Integer v[8] = {r.left, r.top, r.right - r.left, r.bottom - r.top, m.rcMonitor.left, m.rcMonitor.top, m.rcMonitor.right - m.rcMonitor.left, m.rcMonitor.bottom - m.rcMonitor.top};
    for (int i = 0; i < 4; i++) lua_pushinteger(L, v[i]);
    lua_pushboolean(L, (GetWindowLongPtrW(h, GWL_STYLE) & WS_CAPTION) == WS_CAPTION || (GetWindowLongPtrW(h, GWL_EXSTYLE) & EDGES & ~WS_EX_WINDOWEDGE));      // (Windows sets that last one by itself, and it draws nothing without a frame)
    for (int i = 4; i < 8; i++) lua_pushinteger(L, v[i]);
    return 9;
}
static int l_borderless(lua_State* L) {   // true: frame off and over the whole screen; false: back as it was
    HWND h = gameWindow(); if (!h) return 0; const LONG_PTR FRAME = WS_CAPTION | WS_THICKFRAME | WS_MINIMIZEBOX | WS_MAXIMIZEBOX | WS_SYSMENU; LONG_PTR s = GetWindowLongPtrW(h, GWL_STYLE), x = GetWindowLongPtrW(h, GWL_EXSTYLE);
    if (lua_toboolean(L, 1)) {
        if ((s & WS_CAPTION) == WS_CAPTION && g_done != h) { g_style = s; g_ex = x; GetWindowRect(h, &g_rect); }
        MONITORINFO m = {}; m.cbSize = sizeof m; if (!GetMonitorInfoW(MonitorFromWindow(h, MONITOR_DEFAULTTONEAREST), &m)) return 0;
        SetWindowLongPtrW(h, GWL_STYLE, (s & ~FRAME) | WS_VISIBLE); SetWindowLongPtrW(h, GWL_EXSTYLE, x & ~EDGES); g_done = h;
        lua_pushboolean(L, SetWindowPos(h, HWND_NOTOPMOST, m.rcMonitor.left, m.rcMonitor.top, m.rcMonitor.right - m.rcMonitor.left, m.rcMonitor.bottom - m.rcMonitor.top, SWP_FRAMECHANGED | SWP_NOACTIVATE)); return 1;
    }
    if (g_done == h && g_style) { SetWindowLongPtrW(h, GWL_STYLE, g_style); SetWindowLongPtrW(h, GWL_EXSTYLE, g_ex); SetWindowPos(h, nullptr, g_rect.left, g_rect.top, g_rect.right - g_rect.left, g_rect.bottom - g_rect.top, SWP_FRAMECHANGED | SWP_NOACTIVATE | SWP_NOZORDER); g_done = nullptr; }
    lua_pushboolean(L, 1); return 1;
}
static int l_exclusive(lua_State* L) { QUERY_USER_NOTIFICATION_STATE q; lua_pushboolean(L, SUCCEEDED(SHQueryUserNotificationState(&q)) && q == QUNS_RUNNING_D3D_FULL_SCREEN); return 1; }     // a game has the whole screen for itself: nothing can be drawn over it
void openWindow(lua_State* L) { lua_getglobal(L, "H"); static const luaL_Reg f[] = {
    {"exclusive", l_exclusive}, {nullptr, nullptr}}; luaL_setfuncs(L, f, 0); lua_pushcfunction(L, l_wnd); lua_setfield(L, -2, "wnd"); lua_pushcfunction(L, l_borderless); lua_setfield(L, -2, "borderless"); lua_pop(L, 1); }
