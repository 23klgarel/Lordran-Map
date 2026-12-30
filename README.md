# Lordran Map

An area map, a minimap and a line on the ground for Dark Souls Remastered. This is the source code of the program on Nexus Mods, version 1.0.4.

It was made with the help of AI: Claude wrote most of the code.

## What it does on your PC

It is a program of its own. It draws over the game and only reads from it.

| What | Why | Where |
|---|---|---|
| Reads the memory of `DarkSoulsRemastered.exe` | to know where you are and what you have found | `src/memory.cpp` |
| Pauses the game while the map is open | so nothing hits you while you look at the map | `src/memory.cpp`, `freezeGame` |
| Keeps a few keys from the game while the map is open and the game is in front | so your character doesn't walk around while you move the map. The game has a keyboard hook of its own that can't answer while it is paused, and Windows would delay every key | `src/input.cpp`, `keep` |
| Makes the game window borderless | so the map can be drawn over it | `src/window.cpp` |

What it doesn't do:

- It opens the game without the right to write into it. There is no code in it that changes the game's memory, its files or its saves.
- It doesn't go online. No network functions are used.
- It starts no other programs, only itself again if the graphics card was reset. Lua's own libraries for files, programs and DLLs are not even built in.
- It takes no pictures of your screen and never looks at your saves.
- Keys are never written down or saved. It only looks whether a key is held right now.
- It doesn't start with Windows and doesn't need administrator rights.
- It writes only into its own folder: settings, a log, and a report when you ask for one. If that folder can't be written to, it uses `Documents\Lordran Map`.

## Build it yourself

You need Windows, Python 3 and [w64devkit](https://github.com/skeeto/w64devkit/releases) 2.12.1 (64 bit). Nothing has to be installed for w64devkit, just unpack it.

1. Download this source code.
2. Open a terminal in this folder and run:

   ```
   python build.py C:\path\to\w64devkit\bin
   ```

3. You get `out\Lordran Map.exe`.

With the same version of w64devkit it is byte for byte the same file as the one in the download:

```
SHA-256 beff829c1403ba457e9061054ef6f7d0194467108996c39e11474ff7826c8bc5
```

The scripts are not inside the exe. They are the same normal files as in the folder `scripts` of the download. To run your own build, put the folder `maps` from the download on Nexus next to the exe and `scripts`.

## What is in here

- `src`: the program (C++): window, drawing, reading the game, keys, finding the way
- `scripts`: everything you see (Lua): map, minimap, quests, settings, and the tables with places and quest steps
- `lua-5.3.6`: Lua, unchanged, from [lua.org](https://www.lua.org) (MIT license)
- `licenses.txt`: licenses of Lua and the MinGW-w64 runtime

The maps are only in the download on Nexus. They are drawn from the levels of the game.

Some names in the code come from a bigger private version for my own use. The parts that aren't in this program aren't in this source code either.

This is a fan project, not connected to FromSoftware or Bandai Namco.
