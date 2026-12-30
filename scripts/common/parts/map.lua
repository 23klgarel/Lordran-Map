-- The map of the area you are in. It opens flat from above; the right stick tilts and turns it, then the walls stand up.
part {id = "map", name = "Area Map", about = "Tap L3 to open it. Shows the area you are in with everything that is still there.", order = 40}
local px, c, d, H = ui.px, ui.c, ui.d, core.H
local W, HH, S = ui.w, ui.h, ui.s
local sin, cos, abs, max, min, floor, sqrt = math.sin, math.cos, math.abs, math.max, math.min, math.floor, math.sqrt
local P, U, T, Y, X                                       -- the parts "places", "people", "teleport", "way" and "sections" (the bar on top)
local arm = {}                                            -- what Cross was pressed on once
local INK, PAPER = ui.rgb(44, 34, 24), ui.rgb(214, 186, 140)
local ZMIN, ZMAX, FULL = 1.6, 34, 14                       -- pixels per metre; from FULL on everything is shown
local V = {k = nil, p = 0, x = 0, y = 0, z = 0, zoom = 11, yaw = 0, tilt = 0}      -- what is shown
local G = {zoom = 11, yaw = 0, tilt = 0}                    -- where it glides to
local open, slot, fade, stale, fast, again = false, 0, 1, true, 0, nil
local L, idle = nil, 0
local aim, card, list, hiddenN, seen, seenAt = nil, 0, {}, 0, {}, 0
local away = 0                                            -- 1 = another section lies over the map
local must                                                -- a place somebody asked to see: it gets its pin whatever is hidden
local function other() return X ~= nil and X.at() > 1 end
local function top() return px(X and 86 or 30) end
local GROUPS = {{"bonfire", "Bonfires", {"bonfire"}}, {"boss", "Bosses", {"boss"}}, {"chest", "Chests & mimics", {"chest", "mimic"}}, {"key", "Keys & embers", {"key", "estus"}}, {"ring", "Rings", {"ring"}}, {"item", "Weapons, armor, spells", {"item", "armor", "spell"}}, {"upgrade", "Upgrade materials", {"upgrade"}}, {"soul", core.who.souls, {"soul"}}, {"misc", "Other things", {"misc"}}, {"door", "Ways to other areas", {"door"}}, {"lock", core.who.id == "ds3" and "Doors, levers, lifts, hidden walls" or "Locked doors, levers, hidden walls", {"lock", "lever", "wall", "lift"}}, {"npc", "People", {"npc", "merchant"}}, {"drop", "Special enemies, lizards", {"drop", "lizard"}}, {"enemy", "Other enemies", {"enemy"}}}
if core.who.id == "ds3" then GROUPS[#GROUPS + 1] = {"pin", "Your own pins", {"pin"}} end
local GROUP = {}; for _, g in ipairs(GROUPS) do for _, t in ipairs(g[3]) do GROUP[t] = g[1] end end
local function off(t) return save["hide_" .. (GROUP[t] or "misc")] == true end
local function atlas() return P.atlas[V.k] end

-- ---------- from the world to the screen ----------
local function project(x, y, z)
  local dx, dy, dz = x - V.x, y - V.y, z - V.z; local a, b, t = cos(V.yaw), sin(V.yaw), V.tilt; local q = V.zoom * S
  return W / 2 + (dx * a + dz * b) * q, HH / 2 - ((dz * a - dx * b) * cos(t) + dy * sin(t)) * q
end
local function move(sx, sy) local a, b = cos(V.yaw), sin(V.yaw); local q = V.zoom * S; local r, u = sx / q, sy / q / max(.35, cos(V.tilt)); V.x, V.z = V.x + r * a - u * b, V.z + r * b + u * a end
local function hold() local a = atlas(); local w = P.world(V.k, V.p); if not w then return end; V.x = max(w.x0 - 5, min(w.x0 + w.w + 5, V.x)); V.z = max(w.z1 - w.h - 5, min(w.z1 + 5, V.z)) end

-- ---------- the 3D picture ----------
local drawn = {}
local function before(self, dt)
  if not V.k then return end
  -- another floor was chosen: picture and pins change together, the moment it is there
  if G.p then if G.p == V.p then G.p = nil else P.world(V.k, G.p, true); if P.ready(V.k, G.p) then self.turn(G.p) end end end
  local w = P.world(V.k, V.p, G.p == nil); if not w or not P.ready(V.k, V.p) then self.waits = true; return end
  if self.waits then self.waits = nil; stale = true end
  local h = H.worldheight(w.id, V.p, V.x, V.z); if h then if not V.y or self.jump then V.y, self.jump = h, nil else V.y = ui.glide(V.y, h, dt, 140) end end
  local key = string.format("%s%d %.3f %.3f %.3f %.4f %.4f %.4f", V.k, V.p, V.x, V.tilt > .0005 and V.y or 0, V.z, V.zoom, V.yaw, V.tilt)
  if key == drawn.key and not stale then return end
  local up = min(1, V.tilt / .5); local flat = max(0, 1 - V.tilt / .10)
  if H.scene(slot, w.id, V.p, W, HH, V.x, V.y, V.z, V.zoom * S, V.yaw, V.tilt, flat, 1.9 + 1.3 * up, save.pale ~= false, (P.soft or fast > 0 and save.fast) and 1 or 2, 1) then drawn.key, stale, self.has = key, false, true end
end
-- another floor or area: the new picture comes up over the old one
local function swap() if L and L.has then slot = slot == 0 and 3 or 0; fade = 0; L.has = false end; stale = true; drawn.key = nil end

-- ---------- writing on paper ----------
-- a name under a pin, on a little slip of paper
local function slip(s, x, y, z, a, col) local w = H.textsize(s, z, 3) or 0; d.box(x - w / 2 - px(7), y, w + px(14), z * 1.45, ui.rgb(222, 198, 154), .80 * a, px(5)); H.text(floor(x - w / 2), floor(y + z * .06), s, z, 3, col or INK, a) end
-- letters with air between them, like the names in an old atlas
local function spaced(s, x, y, z, a)
  local gap, w, n = z * .24, 0, {}; for ch in s:upper():gmatch(utf8.charpattern) do local cw = ch == " " and z * .34 or H.textsize(ch, z, 2); n[#n + 1] = {ch, cw}; w = w + cw + gap end
  x = x - (w - gap) / 2; for _, q in ipairs(n) do if q[1] ~= " " then H.text(floor(x) + 1, floor(y) + 1, q[1], z, 2, PAPER, a * .7); H.text(floor(x), floor(y), q[1], z, 2, INK, a) end; x = x + q[2] + gap end
end

-- ---------- which pins, and where ----------
local RANK = {pin = 2.5, lift = 5.35, lock = 5.4, lever = 5.3, wall = 5.2, boss = 1, bonfire = 2, door = 3, key = 4, estus = 4, npc = 3.5, merchant = 3.4, lizard = 4.5, drop = 4.6, ring = 5, item = 6, armor = 6.1, spell = 5.5, mimic = 7, chest = 8, upgrade = 9, soul = 10, misc = 11}
local dots = {}
local function gather()
  local a, t = atlas(), {}; hiddenN = 0; local bit = 1 << V.p; local all = save.all or V.zoom >= FULL
  local function add(m, kind, x, y, z)
    if off(kind) and not (must and must.m == m) then return end; if m.i == 0 and not all then hiddenN = hiddenN + 1; return end
    if V.tilt > .08 and abs(y - V.y) > 105 then return end         -- (the ground there is left out as well)
    local on = m.pb & bit ~= 0; local sx, sy = project(x, y, z); if sx < -60 or sy < -20 or sx > W + 60 or sy > HH + 90 then return end
    t[#t + 1] = {m = m, t = kind, x = sx, y = sy, on = on, how = not on and (m.p > V.p and "u" or "d") or (kind == "boss" and m.done and "f") or "", rank = (on and 0 or 100) + (RANK[kind] or 11) + (kind == "boss" and m.done and 3 or 0)}
  end
  for _, m in ipairs(a.marks) do if P.shown(m) then add(m, m.t, m.at[1], m.at[2], m.at[3]) end end
  for _, m in ipairs(a.ex) do add(m, "door", m.at[1], m.at[2], m.at[3]) end
  -- who is there right now: people and special enemies as pins, all the others as small dots, and those only on the floor you look at
  dots = {}; local small = off("enemy") or V.zoom < 4.5
  if U then U.each(V.k, function(m, p_, pb)
    if m.t ~= "enemy" then m.p, m.pb = p_, pb; add(m, m.t, m.at[1], m.at[2], m.at[3]); return end
    if small or pb & bit == 0 or V.tilt > .08 and abs(m.at[2] - V.y) > 105 then return end
    local sx, sy = project(m.at[1], m.at[2], m.at[3]); if sx > -10 and sy > -10 and sx < W + 10 and sy < HH + 10 then m.p, m.pb = p_, pb; dots[#dots + 1] = {m = m, t = "enemy", x = sx, y = sy, on = true, how = "", dot = true} end
  end) end
  if must and must.k == V.k then local f; for _, q in ipairs(t) do if q.m == must.m or abs(q.m.at[1] - must.m.at[1]) + abs(q.m.at[3] - must.m.at[3]) < 1.5 then f = true end end; if not f then add(must.m, must.m.t, must.m.at[1], must.m.at[2], must.m.at[3]) end end
  table.sort(t, function(p, q) if (p.m == aim) ~= (q.m == aim) then return p.m == aim end; if p.rank ~= q.rank then return p.rank < q.rank end return p.x < q.x end)
  local out = {}
  for _, n in ipairs(t) do local home
    for _, o in ipairs(out) do local r = (n.on and o.on) and 25 or 17; if o.on == n.on and abs(o.x - n.x) < px(r) and abs(o.y - n.y) < px(r) then home = o; break end; if not n.on and o.on and abs(o.x - n.x) < px(14) and abs(o.y - px(26) - n.y) < px(22) then home = o; break end end
    if home then if n.on then home.more = home.more or {}; home.more[#home.more + 1] = n end else out[#out + 1] = n end
  end
  return out
end
local function nearest(r) local best, bd; for _, n in ipairs(list) do local q = (n.x - W / 2) ^ 2 + (n.y - HH / 2) ^ 2; if n.on and q < r * r and (not bd or q < bd) then best, bd = n, q end end
  if not best then for _, n in ipairs(dots) do local q = (n.x - W / 2) ^ 2 + (n.y - HH / 2) ^ 2; if q < (r * .6) ^ 2 and (not bd or q < bd) then best, bd = n, q end end end
  return best
end

-- ---------- the line to your goal: blue like your arrow, with light running along it; pale where it goes over other floors ----------
local BLUE, NIGHT, GLOW = ui.rgb(44, 122, 238), ui.rgb(12, 22, 44), ui.rgb(214, 234, 255)
local function route(pts, a, thin)
  if not pts then return end; local run, on = {}, nil; local q0 = V.zoom * S; local step = max(1, floor(px(3) / max(.5, q0 * .5))); local n = #pts // 6
  local function flush()
    if #run >= 4 then
      if on then local w = thin and 3.2 or 4.6; for i = 1, #run - 2, 2 do d.line(run[i], run[i + 1], run[i + 2], run[i + 3], NIGHT, px(w + 3.4), .75 * a) end; for i = 1, #run - 2, 2 do d.line(run[i], run[i + 1], run[i + 2], run[i + 3], thin and GLOW or BLUE, px(w), a) end
      else for i = 1, #run - 2, 2 do if (i // 2) % 4 < 2 then d.line(run[i], run[i + 1], run[i + 2], run[i + 3], BLUE, px(3), .5 * a) end end end
    end
  end
  local walked, gap, off, lx, ly = 0, px(46), thin and 0 or (core.now / 14) % px(46), nil, nil; local sparks = {}
  for i = 0, n - 1 do local o = i * 6; local jump = pts[o + 4] > 0 or i > 0 and pts[o - 2] > 0
    if i == 0 or i == n - 1 or jump or i % step == 0 then
      local k = Y.block(pts[o + 6]); local x, y, z = pts[o + 1], pts[o + 2], pts[o + 3]; local sx, sy = project(x, y, z); local mine = k == V.k
      if mine and sx > -300 and sy > -300 and sx < W + 300 and sy < HH + 300 then
        local here = Y.page(k, x, y, z) == V.p; if here ~= on then local ex, ey = run[#run - 1], run[#run]; flush(); run, on = ex and {ex, ey} or {}, here end
        run[#run + 1], run[#run + 2] = sx, sy
        if lx and here and not thin then local l = sqrt((sx - lx) ^ 2 + (sy - ly) ^ 2); while walked + l > off + #sparks * gap and #sparks < 90 do local t = (off + #sparks * gap - walked) / max(.01, l); sparks[#sparks + 1] = {lx + (sx - lx) * max(0, t), ly + (sy - ly) * max(0, t)} end; walked = walked + l elseif lx then walked = walked + sqrt((sx - lx) ^ 2 + (sy - ly) ^ 2); if off + #sparks * gap < walked then sparks[#sparks + 1] = {-99, -99}; while off + #sparks * gap < walked and #sparks < 400 do sparks[#sparks + 1] = {-99, -99} end end end
        lx, ly = sx, sy
      else flush(); run, lx = {}, nil end
      if pts[o + 4] > 1 and mine and on and i < n - 1 then sparks.marks = sparks.marks or {}; sparks.marks[#sparks.marks + 1] = {sx, sy, pts[o + 4], pts[o + 8] > pts[o + 2]} end
    end
  end
  flush()
  if not thin then for _, p in ipairs(sparks) do if p[1] > -50 then d.disc(p[1], p[2], px(1.9), GLOW, a) end end end
  -- ladders, lifts and drops: a small arrow, up or down
  for _, m in ipairs(sparks.marks or {}) do if m[3] >= 2 and m[3] <= 5 or m[3] >= 11 then local r = px(8); d.disc(m[1], m[2], r + px(1.5), NIGHT, .9 * a); d.disc(m[1], m[2], r, BLUE, a); local s_ = m[4] and -1 or 1; d.poly({m[1] - px(4), m[2] - px(2.5) * s_, m[1] + px(4), m[2] - px(2.5) * s_, m[1], m[2] + px(4) * s_}, GLOW, a) end end
end

-- ---------- you ----------
local SHAPE = {1, 0, -.78, .66, -.40, 0, -.78, -.66}
local function you(a, big)
  local f = P.facing(); local fx, fz = sin(f), cos(f); local x, y, z = game.x, game.y, game.z; local cx, cy = project(x, y, z)
  local t = (core.now % 1700) / 1700; d.ring(cx, cy, px(12 + 26 * t), ui.rgb(60, 130, 235), px(2), (1 - t) * .55 * a)
  for i, q in ipairs({{big * 1.34, ui.rgb(16, 20, 30), .92}, {big * 1.14, ui.rgb(240, 246, 255), 1}, {big * .82, ui.rgb(52, 128, 240), 1}}) do
    local k = q[1] / (V.zoom * S); local pts = {}
    for j = 1, #SHAPE, 2 do local u, r = (SHAPE[j] + .12) * k, SHAPE[j + 1] * k; pts[j], pts[j + 1] = project(x + fx * u + fz * r, y, z + fz * u - fx * r) end
    d.poly(pts, q[2], q[3] * a)
  end
end

-- ---------- the plates around it ----------
local function plate(x, y, w, h, a) d.box(x, y, w, h, c.bg, .90 * (a or 1), px(12)); d.frame(x, y, w, h, c.line, .9 * (a or 1), px(12), 1) end
local function title()
  local a = atlas(); local here = V.k == P.area(); local z = px(30); local w = max(px(300), d.size(a.name, z, 3) + px(48)); if not here and U and not U.loaded(V.k) then w = max(w, px(560)) end; local h = px(here and 92 or 118); local y = top(); plate(px(34), y, w, h)
  d.text(a.name, px(58), y + px(8), z, c.text, 3)
  local s = (a.all or 0) > 0 and ("Found " .. a.got .. " of " .. a.all) or "Nothing to find here"; local x = px(58) + d.text(s, px(58), y + px(54), px(17), c.gold, true)
  if (a.bosses or 0) > 0 then x = x + px(22); d.text("Bosses " .. a.dead .. " of " .. a.bosses, x, y + px(54), px(17), c.dim, true) end
  if not here and P.area() then d.text("You are in: " .. P.atlas[P.area()].name .. (U and not U.loaded(V.k) and ".  People show up when you are there." or ""), px(58), y + px(80), px(16), c.dim) end
end
local function floors(dt)
  local a = atlas(); local n = a.floors; if n < 2 then return end
  local rh, w = px(30), px(118); local h = n * rh + px(20); local x, y = px(34), floor(HH / 2 - h / 2); plate(x, y, w, h)
  for i = n - 1, 0, -1 do local yy = y + px(10) + (n - 1 - i) * rh; local me = i == (G.p or V.p)
    if me then d.box(x + px(8), yy + px(2), w - px(16), rh - px(4), c.sel, 1, px(6)) end
    d.box(x + px(20), yy + rh / 2 - px(2), px(26), px(4), me and c.gold or c.off, 1, px(2)); d.text("Floor " .. (i + 1), x + px(54), yy + px(4), px(15), me and c.text or c.faint, me)
    if V.k == P.area() and i == P.page() then d.poly({x + px(12), yy + rh / 2 - px(5), x + px(18), yy + rh / 2, x + px(12), yy + rh / 2 + px(5)}, ui.rgb(92, 160, 255), 1) end
  end
end
local function infos(n)
  local m, L_ = n.m, {}; local W_ = px(330)
  local function add(s, z, col, st, gap) for i, t in ipairs(d.wrap(s, W_, z, st)) do L_[#L_ + 1] = {t, z, col, st, i == 1 and gap or 0} end end
  if m.to then add("To " .. (m.s or P.atlas[m.to].name), px(23), c.text, 3, 0); add(m.h, px(16), c.dim, nil, px(4)); add(pad.say("Cross: look at that map"), px(15), c.gold, true, px(8)); return L_ end
  add(m.n, px(23), c.text, 3, 0)
  if m.person then
    if m.w ~= "" then add(m.w, px(17), c.text, 2, px(3)) end
    if m.angry then add("Angry, attacks you", px(16), c.red, true, px(5)) end
    if m.home then add("Should be there. You see it for sure when you are close", px(15), c.dim, nil, px(6)) else add("Here right now", px(15), c.green, true, px(6)) end
  elseif m.t == "enemy" then if m.hp then add("Health " .. m.hp .. " of " .. m.hpmax, px(16), c.dim, nil, px(4)) end; if m.s then add("You already have what it drops", px(15), c.dim, nil, px(4)) end
  elseif m.s and (m.t == "lizard" or m.t == "drop") then local q = m.s                              -- what it leaves and how sure that is (Remastered)
    if q.w then add(q.w, px(17), c.text, 2, px(3)) elseif m.t == "lizard" then add("Runs away when it sees you. Be quick.", px(16), c.dim, nil, px(3)) end
    if q.sure then add("Drops: " .. table.concat(q.sure, ", "), px(17), c.text, 2, px(4)) end
    if q.may then add("Can drop: " .. table.concat(q.may, ", "), px(16), c.dim, nil, px(4)) end
    if q.f and not q.w then add(q.sure and "Once dead, it never comes back." or "Never comes back, so you get one try.", px(15), c.gold, true, px(6)) end
    if not m.home then add("Health " .. m.hp .. " of " .. m.hpmax, px(15), c.dim, nil, px(5)) end
  elseif m.t == "lizard" or m.t == "drop" or m.t == "mimic" and core.who.id ~= "dsr" then
    if m.w then add(m.w, px(17), c.text, 2, px(3)) end
    if m.more then add((m.t == "drop" and "Also: " or "Drops: ") .. table.concat(m.more, ", "), px(17), c.text, 2, px(4)) end
    if m.who and not (m.w or ""):find(m.who, 1, true) then add("Carried by: " .. m.who, px(16), c.dim, nil, px(4)) end; if m.h then add(m.h, px(15), c.dim, nil, px(4)) end
    add("Comes only once", px(15), c.gold, true, px(6))
  elseif m.t == "bonfire" then add(m.done and "Bonfire" or "Bonfire, not lit yet", px(16), c.dim, nil, px(4))
  elseif m.t == "boss" then add(m.done and "Defeated" or "Boss", px(16), m.done and c.green or c.red, true, px(4)); local O = use("path"); local word, kind = nil, nil; if O then word, kind = O.word(m) end; if word then add(word, px(16), kind == "main" and c.gold or c.dim, true, px(2)) end; if not m.done and m.souls then add(string.format("%d souls", m.souls), px(16), c.dim, nil, px(2)) end
    if not m.done and m.tail and not m.tailgot then add("Cut off the tail: " .. m.tail, px(16), c.gold, true, px(5)) end
    if not m.done and m.more and #m.more > 0 then add("Drops: " .. table.concat(m.more, ", "), px(16), c.dim, nil, px(4)) end
  elseif m.gate then if m.w then add(m.w, px(16), c.dim, nil, px(4)) end
    if Y and game.inside then local s, miss = Y.gate(m.gate); if s and s ~= m.w and not (m.t == "wall") then add(s, px(16), miss and c.gold or c.green, true, px(5)) end end
  else
    for i, s in ipairs(m.more or {}) do if i <= 5 then add(s, px(18), c.text, 2, i == 1 and px(2) or 0) end end
    add((m.t == "chest" and "In a chest  ·  " or "") .. (m.w or ""), px(16), c.dim, nil, px(6))
    if m.h then add(m.h, px(15), c.dim, nil, px(5)) end                                  -- where exactly it lies
    if m.first and (not m.isfree or not m.free) then add(m.first, px(16), c.gold, true, px(6)) end
    if m.wait then add("Only " .. m.wait, px(16), c.gold, true, px(6)) end
  end
  if n.more then add(#n.more == 1 and "Right next to it:" or "Right next to it, " .. #n.more .. " more:", px(15), c.gold, true, px(10)); for i, o in ipairs(n.more) do if i <= 4 then add(o.m.to and "To " .. (o.m.s or P.atlas[o.m.to].name) or o.m.n, px(16), c.text, nil, 0) end end end
  return L_
end
local cardN
-- teleport: what the card says about it
local function way(L_, m, W_)
  if m.press then local on_ = arm.m == m and core.now - arm.t < 2600; L_[#L_ + 1] = {pad.say(on_ and "Cross again: " or "Cross twice: ") .. m.push, px(15), on_ and c.ember or c.gold, true, px(9)}; return end
  if not T or m.to or T.busy() then return end; local why, w = T.why(V.k, m); if why == "" then return end
  local col, s = c.gold, nil; if w and not why then s = arm.m == m and core.now - arm.t < 2600 and "Cross again: go there" or w.fire and w.fire ~= m and "Cross twice: go there, over the bonfire " .. w.fire.n or "Cross twice: go there"; if arm.m == m and core.now - arm.t < 2600 then col = c.ember end else col, s = c.faint, (why or ""):find("^No teleport") and why or "No teleport: " .. (why or "") end
  for i, t in ipairs(d.wrap(s, W_, px(15), true)) do L_[#L_ + 1] = {t, px(15), col, true, i == 1 and px(9) or 0} end
end
-- the line: what the card says about it
local function road(L_, m, W_)
  if not Y or not game.inside then return end; local mine = Y.is(m); local r = Y.peek(V.k, m); if r == nil then return end; local first = true
  local function add(s, z, col, st) for i, t in ipairs(d.wrap(s, W_, z, st)) do L_[#L_ + 1] = {t, z, col, st, i == 1 and (first and px(10) or px(3)) or 0}; first = false end end
  if r ~= true then for _, q in ipairs(Y.about(r)) do add(q[1], px(16), q[2] and c.faint or q[3] and c.gold or c.text, q[3]) end end
  if mine then add(pad.say("Square: no line any more"), px(15), c.dim, true) elseif r == true or not r.none then add(pad.say("Square: line to it"), px(15), c.gold, true) end
end
local function info(dt)
  local moving; card, moving = ui.glide(card, aim and 1 or 0, dt, 60); if card < .02 or not cardN then return moving end
  local L_ = infos(cardN); if aim then road(L_, cardN.m, px(330)) end; way(L_, cardN.m, px(330)); local h = px(36); for _, l in ipairs(L_) do h = h + l[2] * 1.36 + l[5] end; h = max(h, px(104)); local w = px(440); local x, y = W - px(34) - w + (1 - card) * px(24), top()
  plate(x, y, w, h, card); if cardN.dot then d.disc(x + px(48), y + px(50), px(13), ui.rgb(24, 10, 8), .9 * card); d.disc(x + px(48), y + px(50), px(10), c.red, card) else P.pin(cardN.t, cardN.t == "boss" and cardN.m.done and "f" or "", x + px(48), y + px(84), px(66), card) end
  local yy = y + px(16); for _, l in ipairs(L_) do yy = yy + l[5]; d.text(l[1], x + px(92), yy, l[2], l[3], l[4], nil, card); yy = yy + l[2] * 1.36 end
  return moving
end
local function hints()
  local k = other() and X.hints() or {{"L stick", "move"}, {"R stick", "tilt, turn"}, {"L2 R2", "zoom"}}
  if not other() then
  if G.tilt > .01 or abs(G.yaw) > .01 then k[#k + 1] = {"R3", "flat again"} end
  if atlas().floors > 1 then k[#k + 1] = {"D-pad ↑↓", "floor"} end
  if Y and aim then k[#k + 1] = {"Square", Y.is(aim) and "no line" or "line"} elseif Y and Y.goal() then k[#k + 1] = {"Square", "no line"} end
  if aim and aim.press then k[#k + 1] = {"Cross x2", aim.push} elseif T and aim and not aim.to and not T.why(V.k, aim) then k[#k + 1] = {"Cross x2", "go there"} end; if T and T.canback() then k[#k + 1] = {"D-pad ← x2", "go back"} end
  k[#k + 1] = {"D-pad →", "next"}; k[#k + 1] = {"Triangle", "to you"}; k[#k + 1] = {"Options", save.all and "important only" or "everything" .. (hiddenN > 0 and " (+" .. hiddenN .. ")" or "")}; k[#k + 1] = {"Circle", "close"}
  end
  local z, w = px(14), 0; for _, q in ipairs(k) do q[1] = pad.say(q[1]); w = w + d.size(q[1], z, true) + px(18) + d.size(q[2], z) + px(20) end
  local x = floor(W / 2 - w / 2); plate(x - px(16), HH - px(58), w + px(14), px(40)); d.keys(k, x, HH - px(48), z)
end
-- ---------- one picture ----------
-- nothing was pressed for a while and nothing glides any more: a few pictures a second are enough (the ring around the goal still moves softly)
local touched, painted = 0, 0; function api.calm() return core.now - touched > 1200 and not G.fly and not G.p and fade >= 1 and L.has end
local grow = {}
local function paint(self, dt)
  d.box(0, 0, W, HH, ui.rgb(172, 142, 98), 1)
  if fade < 1 then H.scenedraw(slot == 0 and 3 or 0, 0, 0, 1) end
  if self.has then fade = min(1, fade + dt / 200); H.scenedraw(slot, 0, 0, fade) end
  if not self.has and self.waits then self.wait = (self.wait or 0) + dt; if self.wait > 250 then spaced("reading the map", W / 2, HH / 2 - px(14), px(20), .7) end else self.wait = nil end
  local a = atlas(); local k = min(1, max(0, (24 - V.zoom) / 6)) * min(1, max(0, (V.zoom - 1.2) / 1.2))
  for _, n in ipairs(a.places) do if n.p == V.p and (V.tilt < .08 or abs(n.at[2] - V.y) < 105) then local x, y = project(n.at[1], n.at[2], n.at[3]); if x > -200 and x < W + 200 and y > -40 and y < HH + 40 then spaced(n.n, x, y, px(max(17, min(27, 13 + V.zoom))), .72 * k * fade) end end end
  local peek = Y and aim and Y.peek(V.k, aim) or nil
  if Y and game.inside then route(Y.full(), fade); if type(peek) == "table" and peek.line and not Y.is(aim) then route(peek.line, .8 * fade, true) end end
  list = gather()
  -- the pin in the middle of the screen is the chosen one
  local n = nearest(px(40)); local m = n and n.m; if m ~= aim then aim = m end; if n then cardN = n end
  local here = V.k == P.area() and game.inside
  local dr = px(3.4 + min(2.4, max(0, (V.zoom - 5) * .22)))
  for _, q in ipairs(dots) do local me = q.m == aim; if me then d.ring(q.x, q.y, dr + px(5), INK, px(2), .8) end; d.disc(q.x, q.y, dr + px(1.6), ui.rgb(24, 10, 8), .85); d.disc(q.x, q.y, dr, ui.rgb(214, 56, 40), 1) end
  -- the names first, under all pins; one that would lie on another name stays away until you come closer
  local z15, used = px(15), {}
  for _, q in ipairs(list) do if q.on and q.m ~= aim and (q.t == "door" and V.zoom > 3 or q.m.person and V.zoom > 7 or q.t == "bonfire" and V.zoom > 6 or q.t == "boss" and V.zoom > 4.5) then
    local n_ = q.t == "door" and "To " .. (q.m.s or P.atlas[q.m.to].name) or q.m.n; local w = (H.textsize(n_, z15, 3) or 0) / 2 + px(8); local x, y, free = q.x, q.y + px(4), true
    for _, u in ipairs(used) do if abs(u[1] - x) < u[3] + w and abs(u[2] - y) < px(24) then free = false; break end end
    if free then used[#used + 1] = {x, y, w}; slip(n_, x, y, z15, .95, q.t == "boss" and (q.m.done and ui.rgb(70, 62, 50) or ui.rgb(126, 26, 18))) end
  end end
  for _, q in ipairs(list) do if Y and Y.is(q.m) then local t = (core.now % 1500) / 1500; local cy = q.y - (q.on and px(24) or 0); d.ring(q.x, cy, px(24 + 16 * t), BLUE, px(3), (1 - t) * .9); d.ring(q.x, cy, px(25), BLUE, px(3), .95) end end
  for i = #list, 1, -1 do local q = list[i]; local me = q.m == aim and q.on; local g = grow[q.m] or 0; g = ui.glide(g, me and 1 or 0, dt, 50); grow[q.m] = g > .01 and g or nil
    if q.on then
      local z = px((q.t == "boss" or q.t == "bonfire") and 50 or q.t == "door" and 44 or q.m.i == 0 and 38 or 44) * (1 + .28 * g); P.pin(q.t, q.how, q.x, q.y, z, q.m.t == "bonfire" and not q.m.done and .62 or 1)
      if q.more then local r = px(9); local bx, by = q.x + z * .27, q.y - z * .82; d.disc(bx, by, r, c.bg, 1); d.ring(bx, by, r, c.gold, px(1.5), 1); d.text("+" .. #q.more, bx, by - px(8), px(11), c.text, true, "c") end
    else P.pin(q.t, q.how, q.x, q.y, px(20), .72) end
  end
  if here then you(P.page() == V.p and 1 or .5, px(17)) end
  -- a fine cross in the middle, only while you move
  self.cross = ui.glide(self.cross or 0, (fast > 0 or not aim) and 1 or 0, dt, 120); local q = self.cross * .7; if q > .02 then local r, o = px(13), px(5); for _, e in ipairs({{1, 0}, {-1, 0}, {0, 1}, {0, -1}}) do d.line(W / 2 + e[1] * o, HH / 2 + e[2] * o, W / 2 + e[1] * r, HH / 2 + e[2] * r, INK, px(2), q) end end
  -- another section is in front: the map stands still behind it, darker
  away = ui.glide(away, other() and 1 or 0, dt, 60); if away > .01 then d.box(0, 0, W, HH, ui.rgb(8, 7, 6), .66 * away) end
  if other() then hints(); return away < 1 end
  title(); floors(dt); info(dt); hints()
  return not api.calm()
end
L = ui.layer {w = W, h = HH, x = 0, y = 0, z = 40, slide = px(14), before = before, paint = paint}

-- ---------- moving ----------
local function curve(v) local a = abs(v); if a < .17 then return 0 end; a = ((a - .17) / .83) ^ 1.6; return v < 0 and -a or a end
local function floorTo(p) local n = atlas().floors; p = max(0, min(n - 1, p)); G.p = p ~= V.p and p or nil end
function api.floor() return V.p, G.p end
function L.turn(p) swap(); V.p, G.p = p, nil; aim = nil end
local function look(k, x, z, p, y) must = nil; if k ~= V.k or p ~= V.p then swap() end; G.p = nil; V.k, V.p, V.x, V.z = k, p, x, z; V.y = y or V.y; L.jump = true; aim, seen = nil, {}; P.refresh(k); L:paintnow() end
local function toYou() if P.area() and game.inside then look(P.area(), game.x, game.z, P.page() or P.atlas[P.area()].main, game.y) end end
local function nextPin()
  if core.now - seenAt > 15000 then seen = {} end; seenAt = core.now; local best, bd
  for pass = 1, 2 do
    local cx, cz = V.x, V.z
    for _, m in ipairs(atlas().marks) do if P.shown(m) and not off(m.t) and (m.i == 1 or save.all or V.zoom >= FULL) and m.pb & (1 << V.p) ~= 0 and not seen[m] and m ~= aim then local q = (m.at[1] - cx) ^ 2 + (m.at[3] - cz) ^ 2; if not bd or q < bd then best, bd = m, q end end end
    if U then U.each(V.k, function(m, _, pb) if m.t ~= "enemy" and not off(m.t) and pb & (1 << V.p) ~= 0 and not seen[m] and m ~= aim then local q = (m.at[1] - cx) ^ 2 + (m.at[3] - cz) ^ 2; if not bd or q < bd then best, bd = m, q end end end) end
    if best then break end; seen = {}
  end
  if best then if aim then seen[aim] = true end; seen[best] = true; G.fly = {best.at[1], best.at[3]} end
end
local close
local function button(b)
  touched = core.now
  if X and X.button(b) then return end                     -- L1, R1, Share, and everything while another section is shown
  if b == "b" then close()
  elseif b == "up" then floorTo((G.p or V.p) + 1) elseif b == "down" then floorTo((G.p or V.p) - 1)
  elseif b == "y" then G.fly = nil; toYou()
  elseif b == "r3" then G.tilt = 0; local full = 2 * math.pi; G.yaw = floor(V.yaw / full + .5) * full
  elseif b == "r1" or b == "right" then nextPin()
  elseif b == "start" then save.all = not save.all or nil
  elseif b == "x" then if not Y then return end; if aim and not Y.is(aim) then local r = Y.peek(V.k, aim); if type(r) == "table" and r.none then core.emit("say", r.why, true) else Y.set(V.k, aim); core.emit("say", "Line to " .. Y.goal().name) end elseif Y.goal() then Y.stop("No line any more") end
  elseif b == "a" and aim and aim.press then if arm.m == aim and core.now - arm.t < 2600 then arm = {}; aim.press() else arm = {m = aim, t = core.now} end
  elseif b == "a" and aim and not aim.to then
    if not T then return end; local m = aim; if arm.m == m and core.now - arm.t < 2600 then arm = {}; T.go(V.k, m); return end
    local why = T.why(V.k, m); if why then if why ~= "" then core.emit("say", why, true) end return end; arm = {m = m, t = core.now}
  elseif b == "left" or b == "l1" then if not T or not T.canback() then return end; if arm.m == "back" and core.now - arm.t < 2600 then arm = {}; T.back() else arm = {m = "back", t = core.now}; core.emit("say", "D-pad left again: go back to where you were") end
  elseif b == "a" and aim and aim.to then local m = aim; look(m.to, m.there[1], m.there[3], (function() for _, e in ipairs(P.atlas[m.to].ex) do if e.to == V.k and abs(e.at[1] - m.there[1]) + abs(e.at[3] - m.there[3]) < 30 then return e.p end end return P.atlas[m.to].main end)(), m.there[2]) end
end
local pausing = function() return core.tools.save.get("menu", "pause") ~= false end
function close() if not open then return end; open, again, must = false, nil, nil; pad.give(me); L:hide(); save.zoom = floor(G.zoom * 10) / 10; core.emit("map", false); pad.calm(function() if not open then H.freeze(false) end end) end
local function show()
  if open then close(); return end; if pad.taken() or not game.inside then return end
  P, U, T, Y, X = use("places"), use("people"), use("teleport"), use("way"), use("sections"); arm, away = {}, 0; if not P then return end
  if T and T.busy() then return end
  if not P.area() then core.emit("say", "I don't know this place yet", true); return end
  if not P.world(P.area(), P.page()) then if not P.three then core.emit("say", "The map can't be drawn on this PC, I wrote down why", true) end end
  G.zoom = max(6, save.zoom or 11); V.zoom = G.zoom * .9; V.yaw, V.tilt, G.yaw, G.tilt, G.fly = 0, 0, 0, 0, nil; fade = 1; toYou(); open, idle, touched = true, core.now, core.now; pad.take(button, true); L:show(); core.emit("map", true)
  if pausing() then again = core.now + 160 end
end
api.openat = function(k) if not open then show() end; if open and k ~= V.k then local a = P.atlas[k]; local w = P.world(k, a.main); local x, z, n = 0, 0, 0; for _, m in ipairs(a.marks) do x, z, n = x + m.at[1], z + m.at[3], n + 1 end; look(k, n > 0 and x / n or a.x0, n > 0 and z / n or a.z1, a.main, n > 0 and a.marks[1].at[2] or 0); G.zoom = 5 end end
-- a place in any area: k, {x, y, z}, its marker (or nil), its name and picture
api.show = function(k, at, m, name, icon)
  if not open or not P.atlas[k] then return end; local a = P.atlas[k]; local p = m and m.p; if not p then p = P.world(k, a.main) and Y and Y.page(k, at[1], at[2], at[3]) or a.main; if p < 0 then p = a.main end end
  G.zoom, G.tilt, G.fly = max(G.zoom, FULL + 1), 0, nil; look(k, at[1], at[3], p, at[2]); must = {k = k, m = m and m.p and m.pb and m or {n = name or m and m.n or "Here", t = icon or m and m.t or "npc", at = at, i = 1, p = p, pb = 1 << p, goal = true}}
end
api.repaint = function() if open then L:paintnow() end end
on("tapL3", show); on("gone", function() close(); H.freeze(false) end); on("leave", close)
api.isopen = function() return open end; api.close = close; api.view = V; api.goal = G; api.button = button; api.list = function() return list end; api.dots = function() return dots end; api.aim = function() return aim end; api.look = look
api.card = function(m, k) local was = V.k; V.k = k; local ok, r = pcall(function() local l = infos({m = m}); road(l, m, px(330)); way(l, m, px(330)); return l end); V.k = was; if not ok then error(r, 0) end return r end      -- (the tests look at every card)
local last = 0
every(4, function()
  if not open then return end; local dt = min(50, core.now - last); last = core.now; if again and core.now >= again and (not pad.b.map or core.now > again + 600) then again = nil; if game.inside then H.freeze(true) end end
  if other() then fast = 0; return end                      -- (it only stands behind the section you look at)
  local t = dt / 1000; local sx, sy, rx, ry = curve(pad.lx), curve(pad.ly), curve(pad.rx), curve(pad.ry)
  if sx ~= 0 or sy ~= 0 then G.fly = nil; move(sx * px(900) * t, sy * px(900) * t); hold(); fast = 200;
  elseif G.fly then local q = 1 - math.exp(-dt / 110); V.x, V.z = V.x + (G.fly[1] - V.x) * q, V.z + (G.fly[2] - V.z) * q; if abs(V.x - G.fly[1]) + abs(V.z - G.fly[2]) < .02 then G.fly = nil end
  elseif fast > 0 then fast = fast - dt; if fast <= 0 then local n = nearest(px(40)); if n then G.fly = {n.m.at[1], n.m.at[3]} end end end      -- let go close to a pin: it slides onto it
  if rx ~= 0 then G.yaw = G.yaw + rx * 2.1 * t; end
  if ry ~= 0 then G.tilt = max(0, min(1.12, G.tilt + ry * 1.25 * t)) end
  local z = pad.rt - pad.lt; if abs(z) > .06 then G.zoom = max(ZMIN, min(ZMAX, G.zoom * math.exp(z * 2.1 * t))) end
  V.zoom = ui.glide(V.zoom, G.zoom, dt, 70); V.yaw = ui.glide(V.yaw, G.yaw, dt, 60); if abs(V.yaw - G.yaw) < .0008 then V.yaw = G.yaw end; V.tilt = ui.glide(V.tilt, G.tilt, dt, 70); if G.tilt == 0 and V.tilt < .003 then V.tilt = 0 end
  if sx ~= 0 or sy ~= 0 or rx ~= 0 or ry ~= 0 or abs(z) > .06 or abs(V.zoom - G.zoom) > .004 * V.zoom or V.yaw ~= G.yaw then touched = core.now end
  if not api.calm() or core.now - painted > (Y and Y.goal() and 33 or 66) then painted = core.now; L:paintnow() end
end)
every(100, function() if open then H.breathe(pad.busy()); if (pad.lx ~= 0 or pad.rx ~= 0) then idle = core.now end end end)
every(600, function() if open and V.k and V.k ~= P.area() then P.refresh(V.k) end end)
atend(function() if open then open = false; H.freeze(false); core.emit("map", false) end; H.scenefree(0); H.scenefree(3) end)
on("appeared", function(m) core.emit("say", "New on the map: " .. m.n) end)
for _, g in ipairs(GROUPS) do local k = "hide_" .. g[1]; rows.add {page = "map", group = "Show on the map", id = k, kind = "switch", name = g[2], icon = g[1], about = "Off: the big map leaves them out.", get = function() return save[k] ~= true end, set = function(v) save[k] = not v or nil end} end
rows.add {page = "map", group = "Map", id = "all", kind = "switch", name = "Small things from far away", about = "Off: they show up when you come closer. Options on the map does the same.", get = function() return save.all == true end, set = function(v) save.all = v or nil end}
rows.add {page = "map", group = "Map", id = "pale", kind = "switch", name = "Show the other floors when it is tilted", about = "Pale, behind the floor you look at, so you see what lies above and below.", get = function() return save.pale ~= false end, set = function(v) if v then save.pale = nil else save.pale = false end; stale = true end}
