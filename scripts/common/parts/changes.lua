-- Before and after: which switches the game flips, when and where. It only looks. Everything goes into changes.txt, toolbox/tool.py changed explains it.
part {id = "changes", name = "Before and after", about = "Looks at all switches of the game and writes down what changes when you pick something up, open a door or beat a boss.", order = 44}
local H, D = core.H, core.data("switches") or {size = 1000, blocks = {}, name = {}}
local N, SIZE = D.name, D.size
local FILE, MOST = core.home .. "\\changes.txt", 6000
local up, concat = string.unpack, table.concat
local P
local old, gone = nil, {}                                -- what every block looked like the last time; blocks that aren't there right now
local flips, mute = {}, {}                              -- a switch that goes on and off all the time says nothing: it is left out after a while
local last, lines, dirty, saidAt = {}, nil, false, 0
api.last, api.mute = last, mute

-- ---------- a look at a piece of everything: never all at once, so no picture gets late ----------
local PIECE = 40
local function look(from)
  local ask, k = {}, {}; for i = from, math.min(#D.blocks, from + PIECE - 1) do local b = D.blocks[i]; local g = gone[b]; if not g or core.now > g then local a, n = game.switches(b); if a then gone[b] = nil; k[#k + 1] = b; ask[#ask + 1] = a; ask[#ask + 1] = n else gone[b] = core.now + 12000 + i % 50 * 200 end end end
  local r = {}; if #k > 0 then local got = H.many(ask); for i, b in ipairs(k) do r[b] = got[i] or nil end end
  -- Dark Souls 2 keeps chests, doors and levers of a level apart from its switches
  if from == 1 and game.things and P and P.area() then local L = game.things(P.area())
    if L then ask, k = {}, {}; for id, e in pairs(L.inst) do if e.bag then ask[#ask + 1] = e.bag + 0x12; ask[#ask + 1] = 1; k[#k + 1] = "T" .. id end; if e.sa then ask[#ask + 1] = e.sa; ask[#ask + 1] = 1; k[#k + 1] = "S" .. id end end
      local got = H.many(ask); for i, id in ipairs(k) do r[id] = got[i] or nil end end
  end
  return r
end
local words
local function compare(a, b, on, off)
  for k, s in pairs(b) do local w = a[k]
    if w and w ~= s and #w == #s then
      if type(k) == "string" then
        if k:byte() == 84 then (s:byte() == 1 and on or off)[#((s:byte() == 1) and on or off) + 1] = k else on[#on + 1] = k .. ":" .. w:byte() .. ">" .. s:byte() end
      elseif words then for i = 1, #s - 3, 4 do local x = up("<I4", w, i) ~ up("<I4", s, i); if x ~= 0 then local y = up("<I4", s, i); for q = 0, 31 do if x >> (31 - q) & 1 == 1 then local id = k * SIZE + (i - 1) * 8 + q; local t = y >> (31 - q) & 1 == 1 and on or off; t[#t + 1] = id end end end end
      else for i = 1, #s do local x = w:byte(i) ~ s:byte(i); if x ~= 0 then for q = 0, 7 do if x >> (7 - q) & 1 == 1 then local id = k * SIZE + (i - 1) * 8 + q; local t = s:byte(i) >> (7 - q) & 1 == 1 and on or off; t[#t + 1] = id end end end end end
    end
  end
end

-- ---------- writing it down ----------
local function keep(force)
  if not dirty or save.write == false or not force and core.now - saidAt < 12000 then return end; dirty, saidAt = false, core.now
  while #lines > MOST do table.remove(lines, 1) end; H.write(FILE, concat(lines, "\r\n") .. "\r\n")
end
local function read() lines = {}; for l in (H.read(FILE) or ""):gmatch("[^\r\n]+") do lines[#lines + 1] = l end; if #lines > MOST then lines = table.move(lines, #lines - MOST + 1, #lines, 1, {}) end; lines[#lines + 1] = "== " .. os.date("%Y-%m-%d %H:%M:%S") .. " version " .. core.version end
local function put(on, off, load)
  local function real(l) local r = {}; for _, id in ipairs(l) do
      if not mute[id] then local f = flips[id]; if not f or core.now - f.t > 90000 then flips[id] = {t = core.now, n = 1} else f.n = f.n + 1; if f.n >= 9 and not load then mute[id] = true; lines[#lines + 1] = "-- goes on and off all the time, left out from here: " .. id end end; if not mute[id] then r[#r + 1] = id end end end
    table.sort(r, function(a, b) return tostring(a) < tostring(b) end); return r end
  on, off = real(on), real(off); if #on + #off == 0 then return end
  local t = {}; for _, id in ipairs(on) do t[#t + 1] = "+" .. id end; for _, id in ipairs(off) do t[#t + 1] = "-" .. id end; local many = #t; if many > 80 then t = table.move(t, 1, 80, 1, {}); t[81] = "... " .. many - 80 .. " more" end
  lines[#lines + 1] = ("%s\t%s\t%.1f,%.1f,%.1f\t%s%s"):format(os.date("%H:%M:%S"), P and P.area() or game.map or "?", game.x or 0, game.y or 0, game.z or 0, load and "after loading: " or "", concat(t, " ")); dirty = true
  if load then return end
  for _, id in ipairs(on) do local n = N[id]; if n then table.insert(last, 1, {t = os.date("%H:%M"), n = n, id = id}); last[9] = nil; if save.show then core.emit("say", "Switch " .. id .. ": " .. n) end end end
end

-- ---------- round and round, once through everything takes a third of a second ----------
local calm, at, on1, off1 = 0, 1, {}, {}
every(60, function(t)
  P = P or use("places"); if not game.inside or not game.switches or t < calm then at, on1, off1 = 1, {}, {}; return end
  if words == nil then for _, b in ipairs(D.blocks) do local a, _, w = game.switches(b); if a then words = w; break end end; if words == nil then return end end
  if not lines then read() end; if old and game.who and old.who ~= game.who then old = nil end; old = old or {r = {}, who = game.who}
  local r = look(at); compare(old.r, r, on1, off1); for k, s in pairs(r) do old.r[k] = s end; at = at + PIECE
  if at > #D.blocks then at = 1; if #on1 + #off1 > 0 then put(on1, off1, old.load); on1, off1 = {}, {} end; old.load = nil; keep() end
end)
on("enter", function() calm = core.now + 3000; gone = {}; if old then old.load = true end end)
on("leave", function() if lines then keep(true) end end)
atend(function() if lines then keep(true) end end)

if core.mod then return end                                -- (the map alone writes it down for its reports, without a page about it)
rows.add {page = "settings", group = "For making mods", id = "write", kind = "switch", name = "Write down what the game changes", about = "Every switch the game flips goes into changes.txt with time and place. It only looks and changes nothing.", get = function() return save.write ~= false end, set = function(v) save.write = v end}
rows.add {page = "settings", group = "For making mods", id = "show", kind = "switch", name = "Show it on the screen", about = "A short note as soon as a switch with a known name goes on.", get = function() return save.show == true end, set = function(v) save.show = v end}
rows.add {page = "settings", group = "For making mods", id = "last", kind = "do", name = "What changed last", about = function() if #last == 0 then return "Nothing yet. Pick something up or open a door." end; local t = {}; for i = 1, math.min(3, #last) do local n = last[i].n; t[i] = last[i].t .. " " .. (#n > 54 and n:sub(1, 52) .. ".." or n) end; return concat(t, "  ·  ") end, note = function() return last[1] and last[1].t end, run = function() if last[1] then core.emit("say", "Switch " .. last[1].id .. ": " .. last[1].n) end end}
