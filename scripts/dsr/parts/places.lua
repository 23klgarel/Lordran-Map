-- Knows where you are (area and floor) and what is still there. The map, the minimap and later parts all ask here.
part {id = "places", name = "Places", about = "Knows the area and floor you are on and which things are still there.", order = 30, always = true}
local H = core.H
local floor, abs, max, min = math.floor, math.abs, math.max, math.min
local ATLAS = core.data("atlas"); local GROUND = core.raw("ground.bin")
local DIR = core.files .. "\\maps\\"
api.atlas, api.dir = ATLAS, DIR

-- ---------- which area: the ground of all of them on a coarse grid, looked up without unpacking it ----------
local grid = {}
do local p = 9; for _ = 1, string.unpack("<i4", GROUND, 5) do local k, x0, z0, nx, n; k = GROUND:sub(p, p + 5); x0, z0, nx, n, p = string.unpack("<i4i4i4i4", GROUND, p + 6); grid[k] = {x0 = x0, z0 = z0, nx = nx, n = n, at = p}; p = p + n * 4 end end
-- how far above or below the nearest ground of that area you are (nil: there is none near you)
local function near(k, x, y, z)
  local g = grid[k]; local cx, cz = floor(x / 4) - g.x0, floor(z / 4) - g.z0; local best
  for dz = -1, 1 do for dx = -1, 1 do local a, b = cx + dx, cz + dz
    if a >= 0 and a < g.nx and b >= 0 then
      local c = a + b * g.nx; local lo, hi = 0, g.n
      while lo < hi do local m = (lo + hi) // 2; if string.unpack("<I2", GROUND, g.at + m * 4) < c then lo = m + 1 else hi = m end end
      while lo < g.n do local q, h = string.unpack("<I2i2", GROUND, g.at + lo * 4); if q ~= c then break end; local d = y - h * 1.5; d = (d < 0 and -d * 1.6 or d) + ((dx ~= 0 or dz ~= 0) and 1.2 or 0); if not best or d < best then best = d end; lo = lo + 1 end
    end
  end end
  return best
end
api.near = near
local area, page, lost, other, otherAt = nil, nil, nil, nil, 0
function api.area() return area end                       -- "m10_02", nil while nobody knows
function api.page() return page end                       -- the floor you are on, 0 = the lowest

-- ---------- the 3D and the pictures of an area, read in the background ----------
local three, soft = H.scenestart(); api.three, api.soft = three, soft
if three then H.worldmat(core.data("ground")) else core.log("map: no 3D here, the pictures are shown flat") end
local worlds, bad = {}, {}                                -- area -> {id, state, want}; areas whose joined map could not be read
local function open(k)
  local w = worlds[k]; if w then w.used = core.now; return w end
  local f = H.files(DIR); local new = f[k .. "b.map"] and not bad[k] and "b" or ""      -- since 2.7: the same map joined to the areas around it (dsr/draw/join.py); without it the first one
  if not three or not (new ~= "" or f[k .. ".map"] or f[k .. ".world"]) then if not api.told then api.told = true; core.log("map: no pictures for " .. k .. " in " .. DIR); if three then core.emit("say", "The map pictures are missing", true) end end return nil end
  w = {id = H.world(DIR .. k .. new), used = core.now, state = 0, new = new ~= ""}; worlds[k] = w; return w
end
-- which floors stay loaded. The minimap asks for the floor you stand on, the big map for the one you look at (front): both stay, the big map's comes first,
-- with two above and below it; a floor goes when nobody asked for it for a while
local function hold(w, p, front)
  local t, ask = core.now, w.ask; if not ask then ask = {}; w.ask = ask end; ask[p] = t; if front then w.front, w.frontAt = p, t end
  local first = w.front and t - w.frontAt < 700 and w.front or p; local l, has = {}, {}
  local function put(i) if i >= 0 and i < w.pages and not has[i] then has[i] = true; l[#l + 1] = i end end
  put(first); if p ~= first then put(p) end; for d = 1, first == w.front and 2 or 1 do put(first + d); put(first - d) end
  for i, at in pairs(ask) do if t - at < 9000 then put(i) else ask[i] = nil end end
  local s = {}; for i = 0, w.pages - 1 do if has[i] then s[#s + 1] = i end end; local sig = table.concat(s, ",") .. "|" .. (H.worldpage(w.id, first) and "" or first)
  if sig ~= w.sig then w.sig = sig; H.worldwant(w.id, l) end
end
-- this area, with this floor first and the ones next to it after: nil while it is still being read
function api.world(k, p, front)
  local w = k and open(k); if not w then return nil end; w.used = core.now
  if w.state == 0 then local s, n, m, x0, z1, ww, hh = H.worldinfo(w.id); if s == 1 then w.state, w.pages, w.main, w.x0, w.z1, w.w, w.h = 1, n, m, x0, z1, ww, hh elseif s == -1 then w.state = -1; core.log("map: " .. k .. (w.new and "b" or "") .. " can't be read"); if w.new then bad[k] = true; H.worldfree(w.id); worlds[k] = nil end end end
  if w.state ~= 1 then return nil end
  if p then hold(w, p, front) end
  return w
end
function api.ready(k, p) local w = worlds[k]; return w and w.state == 1 and H.worldpage(w.id, p) end
every(4000, function()                                    -- areas nobody looked at for a while are let go
  for k, w in pairs(worlds) do if k ~= area and core.now - w.used > 40000 then H.worldfree(w.id); worlds[k] = nil end end
end)
atend(function() for _, w in pairs(worlds) do H.worldfree(w.id) end; worlds = {} end)

-- ---------- which floor ----------
local pageAt, pageNew = 0, nil
local function whichPage()
  local w = api.world(area, page or ATLAS[area].main); if not w then return end
  local x, y, z = game.x, game.y, game.z; local best, bd
  for i = 0, w.pages - 1 do local h, a = H.worldheight(w.id, i, x, z)
    if a > .93 then local d = abs(y - h); if d < 3.2 then d = d + (a > .995 and 0 or 1.6) + (i == page and -.4 or 0); if not bd or d < bd then best, bd = i, d end end end
  end
  if best == nil then if page == nil then page = w.main end return end
  if best == page then pageNew = nil; return end
  if page == nil then page = best; core.emit("floor", page); return end
  if pageNew ~= best then pageNew, pageAt = best, core.now elseif core.now - pageAt > 350 then page, pageNew = best, nil; core.emit("floor", page) end
end
local function whichArea()
  local x, y, z = game.x, game.y, game.z; local mine = area and near(area, x, y, z)
  if mine and mine < 4 then lost, other = nil, nil; return end
  local best, bd; for k in pairs(grid) do local d = near(k, x, y, z); if d and (not bd or d < bd) then best, bd = k, d end end
  if not best or bd > 6 or best == area then other = nil; return end
  if area and other ~= best then other, otherAt = best, core.now; return end
  if area and core.now - otherAt < 500 then return end
  area, page, other, pageNew = best, nil, nil, nil; core.log(string.format("area: %s %s (%.1f %.1f %.1f)", area, ATLAS[area].name, x, y, z)); api.world(area, ATLAS[area].main); core.emit("area", area)
end

-- ---------- what is still there ----------
-- state of a marker: done = picked up, dead or lit; there = it is really there now; free = nothing in the way any more
local function flagsOf(k)
  local a = ATLAS[k]; if a.ids then return a.ids end; local t, seen = {}, {}
  local function add(f) if f and not seen[f] then seen[f] = true; t[#t + 1] = f end end
  for _, m in ipairs(a.marks) do m.area = k; add(m.f); add(m.free); add(m.tailf); for _, q in ipairs({"need", "any", "gone"}) do for _, f in ipairs(m[q] or {}) do add(f) end end end
  a.ids = t; return t
end
local class
function api.refresh(k)
  if not game.inside then return end
  local ids = flagsOf(k); local v = game.flags(ids); if not v then return end
  local on = {}; for i, f in ipairs(ids) do if v[i] == nil then return end; on[f] = v[i] end
  class = game.sheet and H.ru8(game.sheet + 0xCE) or class
  local a, new = ATLAS[k], not ATLAS[k].read; a.read = true
  local got, all, bosses, dead = 0, 0, 0, 0
  for _, m in ipairs(a.marks) do
    local done = on[m.f]
    if m.done and not done and not new then m.odd = m.odd or core.now; if core.now - m.odd < 3000 then done = true end else m.odd = nil end      -- a loading screen must not bring things back for a moment
    local there = true
    for _, f in ipairs(m.need or {}) do if not on[f] then there = false end end
    if m.any then local y = false; for _, f in ipairs(m.any) do y = y or on[f] end; there = there and y end
    for _, f in ipairs(m.gone or {}) do if on[f] then there = false end end
    if m.cls and m.cls ~= class then there = false end
    local free = not m.free or on[m.free]; if m.tailf then m.tailgot = on[m.tailf] end
    if done ~= m.done or there ~= m.there or free ~= m.isfree then
      local was = m.done; m.done, m.there, m.isfree = done, there, free; a.stamp = (a.stamp or 0) + 1
      if done and was == false and not new then core.emit(m.gate and "opened" or "got", m) end
      if there and not done and not new and (m.need or m.any) and m.t ~= "bonfire" then core.emit("appeared", m) end      -- (a boss bonfire lights up in front of you, no word needed)
    end
    if m.t == "boss" then if there or done then bosses = bosses + 1; if done then dead = dead + 1 end end
    elseif m.t ~= "bonfire" and not m.gate and (there or done) then all = all + 1; if done then got = got + 1 end end
  end
  a.got, a.all, a.bosses, a.dead = got, all, bosses, dead
end
-- a marker that belongs on the map now: things you have are gone for good, bonfires and bosses stay
function api.shown(m) return m.there and (not m.done or m.t == "boss" or m.t == "bonfire") end
every(120, function() if not game.inside then return end; whichArea(); if area then whichPage() end end)
every(300, function() if game.inside and area then api.refresh(area) end end)
on("leave", function() for _, a in pairs(ATLAS) do a.read = nil end; lost, other = nil, nil end)
on("enter", function() class = nil end)
-- one line for checking, a few seconds after you are in
on("enter", function() after(5000, function()
  if not game.inside then return end; local got, all, lit, fires, dead, bosses = 0, 0, 0, 0, 0, 0
  for k, a in pairs(ATLAS) do api.refresh(k); got, all, dead, bosses = got + (a.got or 0), all + (a.all or 0), dead + (a.dead or 0), bosses + (a.bosses or 0); for _, m in ipairs(a.marks) do if m.t == "bonfire" then fires = fires + 1; if m.done then lit = lit + 1 end end end end
  core.log(string.format("the world: %d of %d things found, %d of %d bosses, %d of %d bonfires, class %s", got, all, dead, bosses, lit, fires, tostring(class)))
end) end)

-- ---------- the pins, for everybody who draws a map ----------
local pics = {}
function api.icon(n) local p = pics[n]; if p == nil then local s = core.raw("icons/" .. n .. ".png"); p = s and H.imgmem(s) or false; pics[n] = p end return p or nil end
atend(function() for _, p in pairs(pics) do if p then H.imgfree(p) end end; pics = {} end)
-- a pin whose tip stands on x, y; how: "" normal, "f" done, "u" on a floor above, "d" below
function api.pin(t, how, x, y, size, a)
  local p = api.icon(t .. how); if not p then return end
  if how == "u" or how == "d" then H.img(p, x - size / 2, y - size / 2, x + size / 2, y + size / 2, 0, 0, 128, 128, a or 1, 2) else H.img(p, x - size / 2, y - size * .9625, x + size / 2, y + size * .0375, 0, 0, 128, 128, a or 1, 2) end
end

-- ---------- which way you look: the game counts the angle its own way, so it is checked against the way you walk ----------
local RULES = {function(a) return a end, function(a) return a + math.pi end, function(a) return -a end, function(a) return math.pi - a end}
local score, lx, lz, lt = {0, 0, 0, 0}, nil, nil, 0
every(100, function()
  if not game.inside then lx = nil; return end
  local x, z = game.x, game.z
  if lx then local dx, dz = x - lx, z - lz; local d = dx * dx + dz * dz
    if d > .06 and d < 4 then local w = math.atan(dx, dz); for i, f in ipairs(RULES) do score[i] = score[i] * .985 + math.cos(f(game.ang) - w) end
      local b = save.rule or 2; for i = 1, 4 do if score[i] > score[b] + 8 then b = i end end; if b ~= (save.rule or 2) then save.rule = b; core.log("facing: rule " .. b) end end
  end
  lx, lz = x, z
end)
function api.facing() return RULES[save.rule or 2](game.ang or 0) end      -- 0 = up on the map (z grows), a quarter turn = right (x grows)
