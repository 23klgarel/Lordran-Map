-- Everybody who is really in the world right now, read live from the game: people, lizards, special enemies, all the others.
-- The map, the minimap (and later the marks in the world) ask here. Nobody is shown who is dead, gone or not there yet.
part {id = "people", name = "People & Enemies", about = "Shows people, crystal lizards and enemies exactly where they are right now.", order = 35}
local H = core.H
local D = core.data("people"); local P
local floor, abs, max, min = math.floor, math.abs, math.max, math.min
local U64, I32, F32 = "<I8", "<i4", "<f"
local function u64(s, o) return s and (string.unpack(U64, s, (o or 0) + 1)) or 0 end
local function i32(s, o) return (string.unpack(I32, s, o + 1)) end
local function f32(s, o) return (string.unpack(F32, s, o + 1)) end
local function good(p) return p > 0x10000 and p < 0x7FFFFFFFFFFF end
-- the switches of the game on one character: 1 = dead, 0x40 = not in the world (an event took it out, or it comes later)
local GONE = 0x41
-- which side it is on
local ANGRY = {[3] = true, [4] = true, [6] = true, [7] = true, [9] = true, [13] = true}

-- ---------- everybody, by the place of the character in memory ----------
local all, list, loaded = {}, {}, {}                      -- address -> one, the same as a list, area -> true while the game has it loaded
local sig, calm, came = nil, 0, 0
api.loaded = function(k) return loaded[k] == true end
api.stamp = 0                                             -- counts up when something that is shown has moved or changed
local function bump() api.stamp = api.stamp + 1 end
-- who is it? nil: nobody worth showing (bonfires, pieces of bosses)
local function who(m)
  local kind = tonumber(m.name:match("^c(%d%d%d%d)")); if not kind then return end; m.kind = kind
  local p = D.people[m.ent] or D.talk[m.talk]
  if p then m.n, m.w, m.t, m.person = p.n, p.w, p.t, true; return true end
  if D.nobody[kind] then return end
  if D.boss[kind] or D.bossid[m.ent] then m.n, m.t, m.hide = "Boss", "boss", true; return true end      -- not shown (it has its marker), but others want to know where it is
  local s = D.special[m.area]; s = s and s[m.name]
  if s then m.s, m.n, m.t = s, s.n, s.t; return true end
  m.n, m.t = D.foe[m.ent] or D.names[kind], "enemy"; return m.n ~= nil and kind ~= 2780        -- (mimics have their own marker)
end
-- the list changed: look at everybody who is new
local function meet(new)
  local a = {}; for _, q in ipairs(new) do a[#a + 1] = q.chr; a[#a + 1] = 0x100 end; local c = H.many(a)
  a = {}; for i, q in ipairs(new) do local s = c[i]; q.res = s and u64(s, 0xB0) or 0; q.idx = s and i32(s, 0xB8) or -1; q.ctrl = s and u64(s, 0x68) or 0; a[#a + 1] = q.res + 0x48; a[#a + 1] = good(q.res) and 8 or 0; a[#a + 1] = q.ctrl + 0x28; a[#a + 1] = good(q.ctrl) and 8 or 0 end; c = H.many(a)
  a = {}; for i, q in ipairs(new) do q.head = c[i * 2 - 1] and u64(c[i * 2 - 1]) or 0; q.pos = c[i * 2] and u64(c[i * 2]) or 0; a[#a + 1] = q.head + q.idx * 4 + 0xC; a[#a + 1] = good(q.head) and q.idx >= 0 and q.idx < 20000 and 4 or 0 end; c = H.many(a)
  a = {}; for i, q in ipairs(new) do q.part = c[i] and q.head + (string.unpack("<I4", c[i])) or 0; a[#a + 1] = q.part; a[#a + 1] = good(q.part) and 0x60 or 0 end; c = H.many(a)
  a = {}; for i, q in ipairs(new) do local s = c[i]; for _, o in ipairs({0, 0x58, 0x5C}) do local d = s and (string.unpack("<I4", s, o + 1)) or 0; a[#a + 1] = q.part + d; a[#a + 1] = d > 0 and d < 0x10000000 and (o == 0 and 24 or o == 0x58 and 4 or 0x14) or 0 end end; c = H.many(a)
  local n = 0
  for i, q in ipairs(new) do local s, e, t = c[i * 3 - 2], c[i * 3 - 1], c[i * 3]
    if s and e and t then
      local m = {chr = q.chr, ctrl = q.ctrl, pos = q.pos, area = q.area, name = s:match("^[%w_]+") or "", ent = i32(e, 0), talk = i32(t, 0x10), at = nil, walk = nil, spots = {}, i = 1, live = true}
      if who(m) then if m.t == "enemy" then m.i = 0 end; all[q.chr] = m; n = n + 1 else all[q.chr] = false end
    end
  end
  return n
end
local function roll()                                      -- the lists of the game: areas, and in each of them the characters
  local w = game.base.WorldChrMan; w = w and H.r64(w); if not w or not good(w) then return nil end
  local h = H.rbytes(w + 0x28, 0x10); if not h then return nil end; local n, arr = i32(h, 0), u64(h, 8); if n < 1 or n > 64 or not good(arr) then return nil end
  local b = H.rbytes(arr, n * 0xE8); if not b then return nil end
  local a, bl = {}, {}
  for i = 0, n - 1 do local o = i * 0xE8; local c, p, inf = i32(b, o + 0x48), u64(b, o + 0x50), u64(b, o + 8); if c > 0 and c < 2000 and good(p) and good(inf) then bl[#bl + 1] = {n = c}; a[#a + 1] = inf + 8; a[#a + 1] = 4; a[#a + 1] = p; a[#a + 1] = c * 0x38 end end
  local r = H.many(a); local s = {}
  for i, q in ipairs(bl) do local id, e = r[i * 2 - 1], r[i * 2]; if id and e then q.area = string.format("m%02d_%02d", id:byte(4), id:byte(3)); q.e = e; s[#s + 1] = q.area .. e end end
  return bl, table.concat(s)
end
local function forget() all, list, loaded, sig = {}, {}, {}, nil; bump() end
local function look()
  local bl, s = roll(); if not bl then if sig then forget() end return end
  if s == sig then return end
  local new, still, ld = {}, {}, {}
  for _, q in ipairs(bl) do if q.e then
    ld[q.area] = true
    for i = 0, q.n - 1 do local c = u64(q.e, i * 0x38); if good(c) then still[c] = true; if all[c] == nil or all[c] and all[c].area ~= q.area then new[#new + 1] = {chr = c, area = q.area} end end end
  end end
  for c in pairs(all) do if not still[c] then all[c] = nil end end
  if #new > 0 then meet(new) end
  list = {}; for _, m in pairs(all) do if m then list[#list + 1] = m end end
  table.sort(list, function(a, b) if a.area ~= b.area then return a.area < b.area end return a.name < b.name end)
  for k in pairs(ld) do if not loaded[k] then calm = core.now end end
  loaded, sig = ld, s; came = core.now; bump()
end

-- ---------- where they are, and whether they are ----------
local met = {}                                            -- people: number -> {on =, since =}
local function news(m)                                    -- somebody came into the world while you were already there
  local q = met[m.ent]; if not q then met[m.ent] = {on = m.here, since = core.now, ever = m.here}; return end
  if q.on == m.here then return end
  if m.here and not q.ever and not (m.w or ""):find("at your side") and not (m.w or ""):find("invades") and core.now - q.since > 3000 and core.now - calm > 8000 then core.emit("say", "New on the map: " .. m.n) end
  q.on, q.since, q.ever = m.here, core.now, q.ever or m.here
end
local function watch(part)                                -- part: only the ones that were close
  local a, t = {}, {}
  for _, m in ipairs(list) do if not part or m.close then t[#t + 1] = m; a[#a + 1] = m.chr + 0xD4; a[#a + 1] = 0x31C; a[#a + 1] = m.ctrl + 0x28; a[#a + 1] = 0xE0; a[#a + 1] = m.pos + 0x10; a[#a + 1] = 12 end end
  if #t == 0 then return end
  local r = H.many(a); local px, py, pz = game.x, game.y, game.z
  for i, m in ipairs(t) do local c, k, p = r[i * 3 - 2], r[i * 3 - 1], r[i * 3]
    local here, x, y, z, hp = false, nil, nil, nil, nil
    if c and k and p then
      if u64(k, 0) ~= m.pos then m.pos = u64(k, 0)         -- it got a new place in memory: next time
      else
        hp = i32(c, 0x314); local hm, off = i32(c, 0x318), i32(k, 0xDC); x, y, z = f32(p, 0), f32(p, 4), f32(p, 8)
        if hm > 0 and hm < 1000000 and hp <= hm and x == x and abs(x) < 3000 and abs(y) < 3000 and abs(z) < 3000 then
          here = hp > 0 and off & GONE == 0; m.hp, m.hpmax, m.team = hp, hm, i32(c, 4); m.angry = ANGRY[m.team] == true
        else x = nil end
      end
      if here ~= (m.here or false) or m.here == nil then
        if here then m.at = nil end; m.here = here; bump(); if m.person then news(m) end
      end
      if x then
        if not m.at or abs(m.at[1] - x) + abs(m.at[3] - z) + abs(m.at[2] - y) > 7 then m.at = {x, y, z}; m.walk = nil; bump() elseif abs(m.at[1] - x) + abs(m.at[2] - y) + abs(m.at[3] - z) > .02 then m.walk = m.walk or {}; m.walk[1], m.walk[2], m.walk[3] = x, y, z else m.walk = nil end
        m.close = game.x and abs(x - px) < 90 and abs(z - pz) < 90 or false
      end
    elseif m.here then m.here = false; bump() end
  end
end
local rounds = 0
every(100, function()
  if not game.inside then return end
  rounds = rounds + 1; if rounds % 5 == 1 or #list == 0 then look() end
  watch(rounds % 10 ~= 1)
end)
-- they walk, they don't jump: what is shown glides to where they are
local lastGlide = 0
every(15, function()
  local dt = min(80, core.now - lastGlide); lastGlide = core.now; if not game.inside then return end; local moved
  for _, m in ipairs(list) do local g, a = m.walk, m.at; if g and a and m.here then local q = 1 - math.exp(-dt / 95); a[1], a[2], a[3] = a[1] + (g[1] - a[1]) * q, a[2] + (g[2] - a[2]) * q, a[3] + (g[3] - a[3]) * q; if m.close then moved = true end; if abs(a[1] - g[1]) + abs(a[3] - g[3]) < .01 then m.walk = nil end end end
  if moved then bump() end
end)
on("leave", function() forget(); met = {} end); on("gone", function() forget(); met = {} end)

-- ---------- on which floor of a map ----------
local function spot(k, m)
  local w = P.world(k); if not w then return nil end; local a = m.at; local x, y, z = a[1], a[2], a[3]
  local s = m.spots[k]; if s and abs(s.x - x) + abs(s.y - y) + abs(s.z - z) < .6 then return s.p and s or nil end
  s = {x = x, y = y, z = z}; m.spots[k] = s
  if x < w.x0 or z > w.z1 or x > w.x0 + w.w or z < w.z1 - w.h then if m.area ~= k then return nil end end
  local best, bd, near, nd, bits = nil, nil, nil, nil, 0
  for i = 0, w.pages - 1 do local h, solid = H.worldheight(w.id, i, x, z)
    if h then local d = abs(y - h); if solid > .9 and d < 3.2 then bits = bits | 1 << i; if solid > .995 then d = d - 1.6 end; if not bd or d < bd then best, bd = i, d end end; if solid > .5 or m.area == k then d = d + (solid > .9 and 0 or 25); if not nd or d < nd then near, nd = i, d end end end
  end
  if best then s.p, s.pb = best, bits elseif m.area == k then s.p = near or P.atlas[k].main; s.pb = 1 << s.p end
  return s.p and s or nil
end
-- special enemies: gone for good, or you have what they drop
local on_ = {}
local function flags(k)
  local t, s = {}, D.special[k]; if not s then return end
  for _, q in pairs(s) do if q.f then t[#t + 1] = q.f end; if q.item then t[#t + 1] = q.item end end; if #t == 0 then return end
  local v = game.flags(t); if not v then return end; for i, f in ipairs(t) do if v[i] ~= nil and on_[f] ~= v[i] then on_[f] = v[i]; bump() end end
end
local asked = {}
every(1000, function() if game.inside then api.fight(1e9, 0, 0, 1) end end)      -- (remembers where bosses stand)
every(700, function() if not game.inside then return end; for k, t in pairs(asked) do if core.now - t < 3000 then flags(k) else asked[k] = nil end end end)
-- everybody who belongs on the map of this area right now: fn(m, p, pb). People and special ones as pins, the rest as dots (m.t == "enemy")
function api.each(k, fn)
  P = P or use("places"); if not P or not game.inside then return end
  if not asked[k] then asked[k] = core.now; flags(k) end; asked[k] = core.now
  for _, m in ipairs(list) do if m.here and m.at and not m.hide then
    if m.s then m.t = m.s.item and on_[m.s.item] and "enemy" or m.s.t; m.i = m.t == "enemy" and 0 or 1 end      -- you have its one thing: from now on it is like the others
    local s = spot(k, m); if s then fn(m, s.p, s.pb) end
  end end
  -- an area the game has not loaded: special ones that always stand at the same place and that you have not killed yet
  if not loaded[k] and D.special[k] then for name, q in pairs(D.special[k]) do if not q.live and q.f and on_[q.f] == false and not (q.item and on_[q.item]) then q.i, q.s, q.home, q.name = 1, q, true, name; fn(q, q.p, q.pb) end end end
end
function api.list() return list end
function api.name(k, name) for _, m in ipairs(list) do if m.area == k and m.name == name then return m end end end
-- a boss that is alive, really there and fighting (it was hit, or it left its place) close to a point
function api.fight(x, y, z, r) for _, m in ipairs(list) do if m.hide and m.here and m.at then if not m.stood then m.stood = {m.at[1], m.at[3]} end; local d = (m.at[1] - x) ^ 2 + (m.at[3] - z) ^ 2; if d < r * r and abs(m.at[2] - y) < 14 and (m.hp < m.hpmax or (m.at[1] - m.stood[1]) ^ 2 + (m.at[3] - m.stood[2]) ^ 2 > 4) then return m end end end end
function api.boss(x, y, z, r) for _, m in ipairs(list) do if m.hide and m.here and m.at and (m.at[1] - x) ^ 2 + (m.at[3] - z) ^ 2 < r * r and abs(m.at[2] - y) < 10 then return m end end end
function api.find(ent) for _, m in ipairs(list) do if m.ent == ent then return m end end end
on("enter", function() after(9000, function()
  if not game.inside then return end; local n, h, p, sp = 0, 0, {}, 0; for _, m in ipairs(list) do n = n + 1; if m.here and not m.hide then h = h + 1; if m.person then p[#p + 1] = m.n elseif m.s then sp = sp + 1 end end end
  core.log(string.format("people: %d known, %d here, %d special, people here: %s", n, h, sp, table.concat(p, ", ")))
  me.ms = 0; after(20000, function() core.log(string.format("people: the live look costs %.2f ms a second", me.ms / 20)) end)
end) end)
