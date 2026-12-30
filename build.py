# Builds "Lordran Map.exe" from the source code in this folder.
#   python build.py <the "bin" folder of w64devkit>
# The result is out/Lordran Map.exe. At the end it says whether it is the same file as the one in the download.
import sys, os, subprocess, hashlib, shutil
from concurrent.futures import ThreadPoolExecutor

SAME = "beff829c1403ba457e9061054ef6f7d0194467108996c39e11474ff7826c8bc5"          # SHA-256 of the exe in the download (version 1.0.4, built with w64devkit 2.12.1, gcc 16.2.0)
R = os.path.dirname(os.path.abspath(__file__)).replace("\\", "/")
W = R + "/out"
LUA = R + "/lua-5.3.6"
N = dict(l.strip().split("=", 1) for l in open(R + "/name.txt", encoding="utf8") if "=" in l)
NAME, VER = N["name"], N["version"]
os.makedirs(W + "/o", exist_ok=True)
os.environ["PATH"] = os.path.abspath(sys.argv[1]) + os.pathsep + os.environ["PATH"]
run = lambda *a: subprocess.run(a, check=True)

# 1. name and version for the C++ code
open(W + "/mod.h", "w").write(
    '#define APP_VERSION "%s"\n#define APP_NAME   L"%s"\n#define APP_NAME8  "%s"\n#define APP_CLASS  L"%s"\n#define APP_HOME   L"%s"\n#define MOD_LINES  L"%s"\n'
    % (VER, NAME, NAME, NAME.replace(" ", "") + "App", "\\\\Documents\\\\" + NAME, N["lines"]))

# 2. compile Lua (unchanged, from lua.org, without its libraries for files, other programs and DLLs) and the program
lua = [f for f in sorted(os.listdir(LUA)) if f.endswith(".c")]
own = ["main", "memory", "graphics", "scene", "input", "window", "nav"]
flags = ["-std=c++17", "-O2", "-Wall", "-Wno-unknown-pragmas", "-Wno-cast-function-type", "-Wno-misleading-indentation", "-fno-threadsafe-statics",
         "-DMAPMOD", "-I" + LUA, "-I" + W, "-D_WIN32_WINNT=0x0A00", "-DWINVER=0x0A00"]
jobs = [["gcc", "-O2", "-DLUA_COMPAT_5_2", "-c", LUA + "/" + f, "-o", W + "/o/lua_%s.o" % f[:-2]] for f in lua]
jobs += [["g++", *flags, "-c", R + "/src/%s.cpp" % f, "-o", W + "/o/%s.o" % f] for f in own]
with ThreadPoolExecutor(4) as ex:
    list(ex.map(lambda a: run(*a), jobs))

# 3. the scripts lie next to the exe, as they are
shutil.copytree(R + "/scripts", W + "/scripts", dirs_exist_ok=True)

# 4. icon and version go into the exe
v = ",".join((VER.split(".") + ["0"] * 4)[:4])
open(W + "/app.rc", "w", encoding="utf8").write(f'''#include <windows.h>
1 ICON "{R}/src/app.ico"
1 VERSIONINFO
FILEVERSION {v}
PRODUCTVERSION {v}
FILEOS VOS_NT_WINDOWS32
FILETYPE VFT_APP
BEGIN
  BLOCK "StringFileInfo"
  BEGIN
    BLOCK "040904B0"
    BEGIN
      VALUE "FileDescription", "{NAME} (map, minimap and quest guide for Dark Souls Remastered, offline)"
      VALUE "ProductName", "{NAME}"
      VALUE "FileVersion", "{VER}"
      VALUE "ProductVersion", "{VER}"
      VALUE "OriginalFilename", "{NAME}.exe"
    END
  END
  BLOCK "VarFileInfo"
  BEGIN
    VALUE "Translation", 0x409, 1200
  END
END
1 24 "{R}/src/app.manifest"
''')
run("windres", "--codepage=65001", W + "/app.rc", "-o", W + "/o/app.o")
exe = W + "/%s.exe" % NAME
libs = "-ld2d1 -ldwrite -ld3d11 -ldxgi -lwindowscodecs -lole32 -luuid -ldxguid -lversion -luser32 -lgdi32 -lshell32 -lntdll".split()
run("g++", "-municode", "-mwindows", "-static", "-s", "-o", exe, *[W + "/o/%s.o" % f for f in own], W + "/o/app.o", *[W + "/o/lua_%s.o" % f[:-2] for f in lua], *libs)

got = hashlib.sha256(open(exe, "rb").read()).hexdigest()
print("built", exe)
print("SHA-256", got)
print("the same file as in the download" if got == SAME else "NOT the same file as in the download (another version of the compiler gives another file)")
