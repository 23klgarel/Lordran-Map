-- The small round map at the top right: the ground around you and what is still there.
part {id = "minimap", name = "Minimap", about = "The small round map at the top right. It shows the ground around you and what is still there.", order = 41}
local px, c, d, H = ui.px, ui.c, ui.d, core.H
local SIZES = {px(190), px(236), px(290)}; local ZOOMS = {7.6, 5.2, 3.4}; local SEE = {.62, .84, 1}
local S = SIZES[save.size or 2]; local STRIP = px(26)
local P, U, Y, L; local slot, fade, k, p = 1, 1, nil, nil
local V = {x = nil, y = 0, z = 0}; local last = {}
-- the big map or the menu is open: it makes room. Asked anew every time, so it can never stay away because somebody forgot to say goodbye
local function others() local a, b = use("map"), use("menu"); return a and a.isopen and a.isopen() or b and b.isopen and b.isopen() or false end
local function hyp(a, b) return math.sqrt(a * a + b * b) end
local function before(self, dt)
  if self.sf and self.round ~= S then self.round = S; H.round(self.sf, S, 0, 0) end
  self.new = false
  local w = P.world(k, p); if not w or not P.ready(k, p) then return end
  local z = ZOOMS[save.near or 2] * ui.s; local key = string.format("%s%d %.2f %.2f %.1f %d", k, p, V.x, V.z, z, slot); if key == last.key then return end
  if H.scene(slot, w.id, p, S, S, V.x, V.y, V.z, z, 0, 0, 1, 1.9, false, 1, 0) then last.key = key; self.has = true end
end
local function paint(self, dt)
  local r = S / 2
  d.box(0, 0, S, S, ui.rgb(172, 142, 98), 1)
  if fade < 1 then H.scenedraw(slot == 1 and 2 or 1, 0, 0, 1) end
  if self.has then fade = math.min(1, fade + dt / 220); H.scenedraw(slot, 0, 0, fade) end
  local z, bit, a = ZOOMS[save.near or 2] * ui.s, 1 << p, P.atlas[k]; local t = {}
  local function add(m, kind) local x, y = r + (m.at[1] - V.x) * z, r - (m.at[3] - V.z) * z; local q = (x - r) ^ 2 + (y - r) ^ 2; if q < (r - px(9)) ^ 2 then t[#t + 1] = {kind, x, y, m} end end
  for _, m in ipairs(a.marks) do if P.shown(m) then add(m, m.t) end end; for _, m in ipairs(a.ex) do add(m, "door") end
  -- the line to your goal
  local pts = Y and Y.line()
  if pts then local R = r - px(7); local lx, ly, lon; local seg = {}
    for i = 1, #pts, 6 do local x, y = r + (pts[i] - V.x) * z, r - (pts[i + 2] - V.z) * z; local far = (x - r) ^ 2 + (y - r) ^ 2
      if far < (R + px(30)) ^ 2 then local on = Y.page(k, pts[i], pts[i + 1], pts[i + 2]) == p; if lx then seg[#seg + 1] = {lx, ly, x, y, on and lon} end; lx, ly, lon = x, y, on else lx = nil; if far > (R + px(260)) ^ 2 then break end end end
    for _, q in ipairs(seg) do if q[5] then d.line(q[1], q[2], q[3], q[4], ui.rgb(12, 22, 44), px(6.4), .75) end end
    for i, q in ipairs(seg) do if q[5] then d.line(q[1], q[2], q[3], q[4], ui.rgb(44, 122, 238), px(3.8), 1) elseif i % 4 < 2 then d.line(q[1], q[2], q[3], q[4], ui.rgb(44, 122, 238), px(2.6), .55) end end
  end
  -- who is around you right now
  if U then local foes = save.foes ~= false; U.each(k, function(m, p_, pb)
    if m.t ~= "enemy" then m.p, m.pb = p_, pb; add(m, m.t); return end
    if not foes or pb & bit == 0 then return end
    local x, y = r + (m.at[1] - V.x) * z, r - (m.at[3] - V.z) * z; if (x - r) ^ 2 + (y - r) ^ 2 < (r - px(9)) ^ 2 then d.disc(x, y, px(4.6), ui.rgb(24, 10, 8), .85); d.disc(x, y, px(3.3), ui.rgb(214, 56, 40), 1) end
  end) end
  table.sort(t, function(u, v) return u[3] < v[3] end)
  local goal = Y and Y.goal()
  if goal then local x, y = r + (goal.g.x - V.x) * z, r - (goal.g.z - V.z) * z; local q = hyp(x - r, y - r); if q < r - px(12) then d.ring(x, y - px(13), px(17), ui.rgb(44, 122, 238), px(2.5), .95) end end
  for _, q in ipairs(t) do local m = q[4]; for _, o in ipairs(t) do if m.i == 0 and o[4].i ~= 0 and math.abs(o[2] - q[2]) < px(13) and math.abs(o[3] - q[3]) < px(15) then goto next end end; local on = m.pb & bit ~= 0
    if on then P.pin(q[1], q[1] == "boss" and m.done and "f" or "", q[2], q[3], px(m.i == 0 and 24 or 30)) elseif m.i ~= 0 then P.pin(q[1], m.p > p and "u" or "d", q[2], q[3], px(13), .8) end
    ::next::
  end
  -- you, in the middle
  local f = P.facing(); local fx, fy = math.sin(f), -math.cos(f); local SH = {1.12, 0, -.66, .66, -.28, 0, -.66, -.66}
  local cx, cy = r + (game.x - V.x) * z, r - (game.z - V.z) * z
  for _, q in ipairs({{px(15), ui.rgb(16, 20, 30), .92}, {px(12.6), ui.rgb(240, 246, 255), 1}, {px(9), ui.rgb(52, 128, 240), 1}}) do local pts = {}
    for j = 1, 8, 2 do local u, v = SH[j] * q[1], SH[j + 1] * q[1]; pts[j], pts[j + 1] = cx + fx * u - fy * v, cy + fy * u + fx * v end; d.poly(pts, q[2], q[3]) end
  -- a dark ring with a thin gold line
  d.ring(r, r, r - px(3), c.bg, px(6), .96); d.ring(r, r, r - px(6), c.gold, px(1.5), .85)
  return fade < 1
end
local function make()
  if L then L:hide(); L:size(S, S); L.x = ui.w - S - px(26); L.round = nil; last.key = nil; return end
  L = ui.layer {w = S, h = S, x = ui.w - S - px(26), y = px(24), z = 10, a = SEE[save.see or 2], before = before, paint = paint}
end
make()
local shown = false
every(8, function()
  P, U, Y = use("places"), use("people"), use("way"); local ok = P and P.three and not others() and game.inside and P.area() and P.page() and game.front()
  if ok then
    local nk, np = P.area(), P.page(); if not P.world(nk, np) or not P.ready(nk, np) then ok = shown and k == nk else
      if nk ~= k or np ~= p then if k == nk and L.has then slot = slot == 1 and 2 or 1; fade = 0 end; k, p = nk, np; L.has = false; last.key = nil end
    end
    if ok and k then
      local dt = math.min(60, core.now - (last.at or 0)); last.at = core.now
      if not V.x or math.abs(V.x - game.x) + math.abs(V.z - game.z) > 25 then V.x, V.z = game.x, game.z else V.x, V.z = ui.glide(V.x, game.x, dt, 45), ui.glide(V.z, game.z, dt, 45) end; V.y = game.y
      local s = string.format("%.2f %.2f %.2f %s %s %s", V.x, V.z, P.facing(), P.atlas[k].stamp, fade < 1, (U and U.stamp or 0) .. " " .. (Y and Y.stamp() or 0)); if s ~= last.s then last.s = s; L:paintnow() end
    end
  end
  ok = ok and k ~= nil or false
  if ok ~= shown then shown = ok; if ok then L.a = SEE[save.see or 2]; L:show() else L:hide() end end
end)
atend(function() H.scenefree(1); H.scenefree(2) end)
api.view = V; api.shown = function() return shown, S, L and L.y or 0 end
rows.add {page = "map", group = "Minimap", id = "foes", kind = "switch", name = "Enemies as red dots", about = "Every living enemy around you, live. The big map has its own switch for them.", get = function() return save.foes ~= false end, set = function(v) if v then save.foes = nil else save.foes = false end; last.s = nil end}
local function pick(id, name, about, list, fresh)
  rows.add {page = "map", group = "Minimap", id = id, kind = "pick", name = name, about = about, list = list, at = function() return save[id] or 2 end, choose = function(i) save[id] = i; last.s, last.key = nil, nil; if fresh then fresh() end; L.a = SEE[save.see or 2] end}
end
pick("size", "Size of the minimap", "It sits in the top right corner while you play.", {"small", "normal", "big"}, function() S = SIZES[save.size or 2]; make(); if shown then shown = false end end)
pick("near", "How much it shows", "Near: every step. Far: more of the area.", {"near", "normal", "far"})
pick("see", "How see-through it is", "So the game shines through it a little, or not at all.", {"a lot", "a little", "not at all"})
