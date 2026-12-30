-- The heart: loads the parts, gives each one its own room, runs their jobs, and keeps going when one of them breaks.
local H = H
local INSIDE = HOST_PARTS() or {}                       -- file name -> text, packed into the program
-- which game this session is for: the program looks which one runs and packs out its files (common/ + dsr/ or ds2/)
local WHO = {dsr = {id = "dsr", title = "DARK SOULS", sub = "REMASTERED", souls = "Souls & humanity"}}
local C = {who = WHO[HOST_GAME], user = HOST_USER, H = H, nav = NAV, home = HOST_HOME, files = HOST_FILES or HOST_HOME, name = HOST_MOD or "Souls Overlay", mod = HOST_MOD ~= nil, version = HOST_VERSION == "1.7" and "2.7" or HOST_VERSION, parts = {}, byid = {}, now = H.now(), frames = 0, log = H.log, load = function(s) return load(s, "=saved", "t", {}) end}
function C.loadany(s, env) return load(s, "=test", "t", env) end
CORE = C                                                -- mod: the map alone, for everybody (souls/mod). files: where the maps lie (the same as home, or the folder of the program)

-- ---------- a room of its own for every file: it sees the tools below, nothing it makes leaks out ----------
local TOOLS = {core = C, math = math, string = string, table = table, pairs = pairs, ipairs = ipairs, next = next, type = type, tostring = tostring, tonumber = tonumber, select = select,
  error = error, assert = assert, pcall = pcall, setmetatable = setmetatable, getmetatable = getmetatable, rawget = rawget, rawset = rawset, coroutine = coroutine, os = {time = os.time, date = os.date}, utf8 = utf8}
C.tools = TOOLS
local function room(own)
  return setmetatable(own or {}, {__index = function(_, k) local v = TOOLS[k]; if v == nil then error("unknown name '" .. tostring(k) .. "'", 2) end return v end})
end
local function text(file)
  local t = C.newer and C.newer[file]; if t then return t, true end
  return INSIDE[file]
end
-- tables and pictures of the program: core.data("atlas") = data/atlas.lua as a table, core.raw("icons/key.png") = the file as it is
function C.data(name) local s = text("data/" .. name .. ".lua"); if not s then return nil end; local f = assert(load(s, "=data/" .. name, "t", {})); if C.running() then C.running().uses = "data/" .. name .. ".lua" end; return f() end
function C.raw(name) return (text("data/" .. name)) end
-- the core files: each gives back one tool
local function core(name) local s = INSIDE["core/" .. name .. ".lua"]; local f = assert(load(assert(s, "missing: " .. name), "=core/" .. name, "t", room({TOOLS = TOOLS}))); local v = f(); if v ~= nil then TOOLS[name] = v end return v end

-- ---------- running something of a part: an error stays inside that part ----------
local function trace(e) return debug.traceback(tostring(e), 2) end
local running = nil
function C.guard(P, fn, ...)
  local was = running; running = P
  local t = H.now(); local r = table.pack(xpcall(fn, trace, ...)); local ms = H.now() - t; running = was
  P.ms = (P.ms or 0) + ms; if ms > (P.worst or 0) then P.worst = ms end
  if r[1] then return true, table.unpack(r, 2, r.n) end
  local e = tostring(r[2]); P.said = P.said or {}
  local short = e:match("^[^\n]+") or e
  if not P.said[short] then P.said[short] = true; H.log("part " .. P.id .. ": " .. e) end
  P.lastError = short; P.errs = P.errs or {}; local n = C.now; P.errs[#P.errs + 1] = n
  while P.errs[1] and n - P.errs[1] > 20000 do table.remove(P.errs, 1) end
  if #P.errs >= 5 and P.on then C.turnoff(P, true) end
  return false, short
end
function C.running() return running end

-- ---------- news between the parts ----------
function C.emit(ev, ...)
  for _, P in ipairs(C.parts) do if P.on then local h = P.hooks[ev]; if h then for i = 1, #h do C.guard(P, h[i], ...) end end end end
end

-- ---------- a part ----------
local function fresh(file) return {file = file, id = file:match("([%w_]+)%.lua$"), name = file, about = "", order = 100, jobs = {}, slow = {}, hooks = {}, ends = {}, on = false, api = {}} end
local function open(P, src)
  local env = room(); P.env = env
  function env.part(d) for k, v in pairs(d) do P[k] = v end end
  function env.on(ev, fn) local h = P.hooks[ev] or {}; P.hooks[ev] = h; h[#h + 1] = fn end
  function env.every(ms, fn) local j = {ms = ms, at = 0, fn = fn}; P.jobs[#P.jobs + 1] = j; return j end
  function env.after(ms, fn) local j = {ms = ms, at = H.now() + ms, fn = fn, once = true}; P.jobs[#P.jobs + 1] = j; return j end
  function env.slow(fn) P.slow[#P.slow + 1] = coroutine.create(fn) end             -- big jobs: call rest() now and then, they are cut into slices
  function env.rest(force) if force or H.now() > C.slice then coroutine.yield() end end
  function env.atend(fn) P.ends[#P.ends + 1] = fn end                               -- put back what was changed
  function env.use(id) local Q = C.byid[id]; return Q and Q.on and Q.api or nil end  -- another part's functions, nil while that part is off
  env.me, env.api = P, P.api
  env.save = setmetatable({}, {__index = function(_, k) return TOOLS.save.get(P.id, k) end, __newindex = function(_, k, v) TOOLS.save.set(P.id, k, v) end})
  local f, e = load(src, "=" .. P.file, "t", env); if not f then return nil, e end
  local ok, err = C.guard(P, f); if not ok then return nil, err end
  return true
end
local function clean(P)
  for i = #P.ends, 1, -1 do pcall(P.ends[i]) end
  if TOOLS.ui then TOOLS.ui.drop(P) end; if TOOLS.pad then TOOLS.pad.drop(P) end; if TOOLS.rows then TOOLS.rows.drop(P) end
  P.jobs, P.slow, P.hooks, P.ends = {}, {}, {}, {}
  for k in pairs(P.api) do P.api[k] = nil end
end
function C.turnon(P)
  if P.on then return true end
  P.errs, P.broken = {}, nil; local src = text(P.file); local ok, err = open(P, src or "")
  if ok then P.on = true; if rawget(P.env, "start") then local good, e = C.guard(P, P.env.start); if not good then ok, err = nil, e end end end
  if not ok then P.on = false; P.broken = err; clean(P); H.log("part " .. P.id .. " did not start: " .. tostring(err)); return nil, err end
  -- what happened before it came is told to it now
  local g = TOOLS.game; if g and g.attached then local h = P.hooks.game; if h then for i = 1, #h do C.guard(P, h[i]) end end; if g.inside then h = P.hooks.enter; if h then for i = 1, #h do C.guard(P, h[i]) end end end end
  return true
end
function C.turnoff(P, broke)
  if not P.on then return end
  if rawget(P.env, "stop") then pcall(P.env.stop) end
  P.on = false; clean(P)
  if broke then P.broken = P.lastError or "it had a problem"; H.log("part " .. P.id .. " turned itself off after several errors")
    -- it gets a fresh start by itself, up to three times in ten minutes; then it stays off
    local t = {}; for _, x in ipairs(P.tries or {}) do if C.now - x < 600000 then t[#t + 1] = x end end; P.tries = t
    if #t < 3 then t[#t + 1] = C.now; P.again = C.now + 1500; C.emit("say", P.name .. " had a problem and starts again", true) else C.emit("say", P.name .. " had a problem and was turned off. The rest keeps running.", true) end
  end
end
-- on or off by hand: remembered
function C.switch(P, on) P.again, P.tries = nil, nil; if on then C.turnon(P) else C.turnoff(P) end; TOOLS.save.set("parts", P.id, P.on) end

-- ---------- newer parts that come while the game runs (in the game's own folder in Documents, parts\, ready.txt is written last) ----------
local DIR = C.home .. "\\parts"
local function readlist(p) local s = H.read(p); if not s then return nil end; local v, r = s:match("^for ([%d%.]+)"), {}; for f, n in s:gmatch("([%w_/%.]+) (%d+)") do if f:find("%.lua$") then r[#r + 1] = {f, tonumber(n)} end end return v, r end
local function newer(listfile)
  local v, r = readlist(DIR .. "\\" .. listfile); if not v or #r == 0 then return nil end
  if v ~= C.version then return nil, "they belong to version " .. v end
  local t = {}
  for _, e in ipairs(r) do
    local s = H.read(DIR .. "\\" .. e[1]:gsub("^parts/", "")); if not s or #s ~= e[2] then return nil end          -- not all of it is there yet
    local ok, err = load(s, "=" .. e[1], "t", {}); if not ok then return nil, err end
    t[e[1]] = s
  end
  return t
end
local function checkNewer()
  if C.mod then return end                               -- the map alone runs nothing but its own scripts
  if not H.files(DIR)["ready.txt"] then return end
  local t, err = newer("ready.txt"); if not t then if err and C.newerr ~= err then C.newerr = err; H.log("newer parts not taken: " .. err) end return end
  H.swap(DIR .. "\\ready.txt", DIR .. "\\taken.txt")
  local before, came = C.newer or {}, {}; for f in pairs(t) do came[#came + 1] = f end
  for f, s in pairs(before) do if t[f] == nil then t[f] = s end end; C.newer = t                            -- newer parts from before stay
  for _, file in ipairs(came) do
    if file:find("^data/") then                                                 -- a newer table: the parts that use it start again
      H.log("newer table went in: " .. file); for _, Q in ipairs(C.parts) do if Q.on and Q.uses == file then C.turnoff(Q); C.turnon(Q) end end; goto next
    end
    local P; for _, Q in ipairs(C.parts) do if Q.file == file then P = Q end end
    if not P then P = fresh(file); C.parts[#C.parts + 1] = P; C.byid[P.id] = P end
    local was = P.on or P.broken ~= nil or not P.env
    if P.on then C.turnoff(P) end
    if was and not C.turnon(P) then                                                  -- it doesn't start: the one before comes back
      local bad = P.broken; t[file] = before[file]; C.turnon(P); H.log("the newer " .. file .. " stays out: " .. tostring(bad))
    else H.log("newer part went in: " .. file) end
    ::next::
  end
  local l = "for " .. C.version .. "\n"; for f, s in pairs(t) do if H.write(DIR .. "\\" .. f:gsub("^parts/", ""), s) then l = l .. f .. " " .. #s .. "\n" end end; H.write(DIR .. "\\list.txt", l)
  C.emit("say", "Updated while you play")
end

-- ---------- the round: jobs, a slice of the big jobs, then drawing ----------
C.slice = 0
local SLICE = 2.5                                       -- ms per round for the big jobs of all parts together
local turn, lastNew = 0, 0
function HOST_FRAME()
  local now = H.now(); local dt = math.min(100, now - C.now); C.now = now; C.frames = C.frames + 1
  local soon = 15
  TOOLS.game.tick(now); TOOLS.pad.tick(now)
  for i = 1, #C.parts do local P = C.parts[i]
    if P.again and now >= P.again then P.again = nil; if not P.on and C.turnon(P) then H.log("part " .. P.id .. " runs again") end end
    if P.on then local J = P.jobs
      for k = #J, 1, -1 do local j = J[k]
        if j.dead then table.remove(J, k)
        elseif now >= j.at then
          if j.once then table.remove(J, k) else j.at = now + j.ms end
          C.guard(P, j.fn, now); if not P.on then break end
        end
      end
    end
  end
  local n = #C.parts
  C.slice = H.now() + SLICE
  for i = 1, n do local P = C.parts[(turn + i) % n + 1]
    local co = P.on and P.slow[1]
    if co and H.now() < C.slice then
      local ok, e = C.guard(P, function() local a, b = coroutine.resume(co); if not a then error(debug.traceback(co, b), 0) end end)
      if P.on and (not ok or coroutine.status(co) == "dead") then for x = #P.slow, 1, -1 do if P.slow[x] == co then table.remove(P.slow, x) end end end
      soon = 1
    end
  end
  turn = turn + 1
  if now - lastNew > 2000 then lastNew = now; checkNewer(); TOOLS.save.flush(now)
    -- a whole new version waits: take it at a quiet moment, the game keeps running
    if HOST_UPDATE and HOST_UPDATE() and not TOOLS.pad.taken() then H.log("a new version goes in"); HOST_AGAIN("update") end
  end
  local shown = TOOLS.ui.frame(now, dt)
  if shown == 2 then return -1 elseif shown == 1 then return math.min(4, soon) end
  return soon
end
function HOST_STOP(again)                               -- again: it starts right back up, so changed code in the game may stay
  C.again = again; for i = #C.parts, 1, -1 do local P = C.parts[i]; if P.on then C.turnoff(P) end end
  H.freeze(false); TOOLS.save.flush(1e18)
end

-- ---------- start ----------
if not C.mod then H.folder(DIR); H.folder(DIR .. "\\data") end
core "save"; core "code"; core "game"; core "bag"; core "ui"; core "pad"; core "rows"
C.newer = not C.mod and newer("list.txt") or nil
local names = {}; for f in pairs(INSIDE) do if f:match("^parts/") then names[f] = true end end; for f in pairs(C.newer or {}) do names[f] = true end
for f in pairs(names) do local P = fresh(f); if C.who.without and C.who.without[P.id] then goto next end; C.parts[#C.parts + 1] = P; C.byid[P.id] = P ::next:: end
-- read what each part says about itself first (order, name), then start them in order
for _, P in ipairs(C.parts) do local s = text(P.file) or ""; local d = s:match("part%s*(%b{})"); if d then local f = load("return " .. d, "=" .. P.file, "t", {}); local ok, t = pcall(f or error); if ok and type(t) == "table" then for k, v in pairs(t) do P[k] = v end end end end
table.sort(C.parts, function(a, b) if a.order ~= b.order then return a.order < b.order end return a.id < b.id end)
local up = 0
for _, P in ipairs(C.parts) do local want = TOOLS.save.get("parts", P.id); if want == nil then want = P.default ~= false end; if P.always then want = true end; if want and C.turnon(P) then up = up + 1 end end
H.log(up .. " of " .. #C.parts .. " parts are running")
