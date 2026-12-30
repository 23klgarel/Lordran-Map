#pragma once
#ifndef UNICODE
#define UNICODE
#endif
#ifndef _UNICODE
#define _UNICODE
#endif
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <shellapi.h>
#include <bcrypt.h>
#include <tlhelp32.h>
#include <objbase.h>
#include <string>
#include <vector>
#include <unordered_map>
#include <cstdio>
#include <cstdarg>
#include <cstdint>
#include <cmath>
extern "C" {
#include "lua.h"
#include "lauxlib.h"
#include "lualib.h"
}
// the map alone, for everybody (souls/mod): only Remastered, reads the game and can't write into it. Name and version come from mod/name.txt
#include "mod.h"
// the games it knows. Each keeps its own folder in Documents (maps, settings, log, save copies), the same one the program for that game alone had
struct Game { const char* key; const char* name; const wchar_t* exe; const wchar_t* home; const wchar_t* alone; const char* version; };      // alone = window class of that earlier program
extern const Game* g_game;
extern bool g_old3;

extern HWND g_wnd;
extern HINSTANCE g_inst;
extern int g_scrW, g_scrH, g_scrX, g_scrY;
extern bool g_quit;
extern std::wstring g_home;
extern std::wstring g_files;         // the folder with "maps" in it: the same as g_home, for the map alone the folder of the program

void logf(const char* fmt, ...) __attribute__((format(printf, 1, 2)));
double nowMs();
std::wstring widen(const char* s, size_t n = (size_t)-1);
std::string narrow(const std::wstring& w);

// memory.cpp
void openMemory(lua_State* L);
DWORD findProcess(const wchar_t* exe);
DWORD gamePid();
HWND mainWindowOf(DWORD pid);
void emergencyResume();
void leftPaused();
bool gameFrozen();

// graphics.cpp
bool gfxCreateWindow();
bool gfxPresent();
void gfxMove();
void gfxStop();
void openGraphics(lua_State* L);

// scene.cpp: the map in 3D
void openScene(lua_State* L);

// input.cpp
void openInput(lua_State* L);

// window.cpp: the window of the game (borderless)
void openWindow(lua_State* L);

// nav.cpp: the way to a marker
void openNav(lua_State* L);
void stopNav();

// main.cpp
void followGame(HWND game);
void screenChanged();
void openNav3(lua_State* L);     // nav3.cpp, only Dark Souls 3
