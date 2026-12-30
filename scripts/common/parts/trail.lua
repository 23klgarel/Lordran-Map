-- The same line on the ground in the game: small arrows that run ahead of you, hidden behind walls.
part {id = "trail", name = "Line on the ground", about = "When a line leads to a marker, small arrows on the ground in the game show the way as well.", order = 37}
local abs, max, min, floor, sqrt = math.abs, math.max, math.min, math.floor, math.sqrt
local px, d, H = ui.px, ui.d, core.H
local BLUE, GLOW, DARK = ui.rgb(56, 140, 250), ui.rgb(206, 230, 255), ui.rgb(8, 18, 40)
local FAR, STEP, NEAR = 27, 1.55, .9
local SOFT = .1
local Y, K, P, U
local T = nil                                             -- the piece of the line that lies in the world: it stays where it is while you walk along it
local fade = 0
-- the line in points every .5 m, softened, up to the first ladder, lift or door that needs something
local function lay(p)
  local r = {res = Y.W.res, goal = Y.goal()}; local x, y, z = {}, {}, {}; local len = 0
  for i = 1, #p, 6 do
    local m = #x + 1; x[m], y[m], z[m] = p[i], p[i + 1], p[i + 2]; local k = p[i + 3]
    if i > 1 then len = len + sqrt((p[i] - p[i - 6]) ^ 2 + (p[i + 2] - p[i - 4]) ^ 2) end
    if k > 1 and k ~= 7 and i + 6 <= #p then r.link = {k = k, up = p[i + 7] > p[i + 1]}; break end
    if len > 70 then r.more = true; break end
  end
  if #x < 2 then return r.link and {n = 1, x = x, y = y, z = z, s = {0}, link = r.link, res = r.res, goal = r.goal, vis = {}, at = 0, len = 0} or nil end
  -- even steps, then a little smoother. The ends stay, and no point leaves its place by more than SOFT metres: a corner that is cut leads into the wall
  local X, Yy, Z = {x[1]}, {y[1]}, {z[1]}
  for i = 2, #x do local dx, dy, dz = x[i] - x[i - 1], y[i] - y[i - 1], z[i] - z[i - 1]; local l = sqrt(dx * dx + dz * dz); local n = max(1, floor(l / .5 + .5)); for q = 1, n do local t = q / n; local m = #X + 1; X[m], Yy[m], Z[m] = x[i - 1] + dx * t, y[i - 1] + dy * t, z[i - 1] + dz * t end end
  local X0, Z0 = X, Z
  for _ = 1, 4 do
    local a, b, c = {}, {}, {}
    for i = 1, #X do
      local h, j = max(1, i - 1), min(#X, i + 1); if i == 1 or i == #X then h, j = i, i end; a[i], b[i], c[i] = (X[h] + 2 * X[i] + X[j]) / 4, (Yy[h] + 2 * Yy[i] + Yy[j]) / 4, (Z[h] + 2 * Z[i] + Z[j]) / 4
      local dx, dz = a[i] - X0[i], c[i] - Z0[i]; local q = sqrt(dx * dx + dz * dz); if q > SOFT then a[i], c[i] = X0[i] + dx * SOFT / q, Z0[i] + dz * SOFT / q end
    end
    X, Yy, Z = a, b, c
  end
  local s = {0}; for i = 2, #X do s[i] = s[i - 1] + sqrt((X[i] - X[i - 1]) ^ 2 + (Z[i] - Z[i - 1]) ^ 2) end
  r.n, r.x, r.y, r.z, r.s, r.vis, r.at, r.len = #X, X, Yy, Z, s, {}, 0, s[#s]; return r
end
-- the place s metres along it, and which way it goes there
local function place(t, s)
  local a, b = 1, t.n; if t.n < 2 then return t.x[1], t.y[1], t.z[1], 0, 1, 1 end; s = max(0, min(t.len, s)); while b - a > 1 do local m = (a + b) // 2; if t.s[m] <= s then a = m else b = m end end
  local l = max(.001, t.s[b] - t.s[a]); local q = (s - t.s[a]) / l; local dx, dz = (t.x[b] - t.x[a]) / l, (t.z[b] - t.z[a]) / l; return t.x[a] + (t.x[b] - t.x[a]) * q, t.y[a] + (t.y[b] - t.y[a]) * q, t.z[a] + (t.z[b] - t.z[a]) * q, dx, dz, a
end
-- where you are on it: the closest place a little before or after the last one
local function track(t)
  local best, bd = nil, nil; for i = 1, t.n do local s = t.s[i]; if s >= t.at - 4 and s <= t.at + 9 then local q = (t.x[i] - game.x) ^ 2 + (t.z[i] - game.z) ^ 2 + (abs(t.y[i] - game.y) > 2.2 and 25 or 0); if not bd or q < bd then best, bd = s, q end end end
  if best then t.at = best end; return bd and sqrt(bd) or 99
end
function api.want() Y, K, P, U = use("way"), use("look"), use("places"), use("people"); if not Y or not K or not Y.goal() or Y.W.hold or not Y.line() then return fade > .02 and T ~= nil and Y ~= nil and Y.goal() ~= nil end
  if (api.quietAt or 0) < core.now then api.quietAt = core.now + 400; api.quiet = U and U.fight(game.x, game.y, game.z, 60) ~= nil end; return not api.quiet end
-- an arrow flat on the ground: its corners as (forward, to the side) in metres
local ARROW = {{.42, 0}, {-.10, .40}, {-.30, .40}, {.10, 0}, {-.30, -.40}, {-.10, -.40}}
local function arrow(t, s, a, big)
  local pts, dep = {}, nil
  for i, q in ipairs(ARROW) do local x, y, z, dx, dz = place(t, s + q[1] * big); if s + q[1] * big > t.len then local o = s + q[1] * big - t.len; x, z = x + dx * o, z + dz * o end
    local w = q[2] * big; local sx, sy, dd = K.at(x + dz * w, y + .07, z - dx * w); if not sx then return end; pts[i * 2 - 1], pts[i * 2] = sx, sy; dep = dd end
  if a < .02 then return end
  local ox = max(1, 2.6 * K.cam.k / 1370 * 6 / max(3, dep)); local under = {}; for i = 1, #pts, 2 do under[i], under[i + 1] = pts[i], pts[i + 1] + ox end
  d.poly(under, DARK, .55 * a); d.poly({pts[1], pts[2], pts[3], pts[4], pts[5], pts[6], pts[7], pts[8]}, BLUE, a); d.poly({pts[1], pts[2], pts[7], pts[8], pts[9], pts[10], pts[11], pts[12]}, BLUE, a)
  d.line(pts[1], pts[2], pts[3], pts[4], GLOW, max(1, ox * .8), .9 * a); d.line(pts[1], pts[2], pts[11], pts[12], GLOW, max(1, ox * .8), .9 * a)
end
local lookAt = 0
function api.paint(cam, dt)
  local p = Y and Y.line(); local on = p and Y.goal() and not Y.W.hold and Y.W.res and not Y.W.res.none
  if on then
    local off = T and track(T) or 99
    if not T or T.res ~= Y.W.res or T.goal ~= Y.goal() or off > 1.7 or T.more and T.len - T.at < 34 then
      if not T or core.now - (T.laid or 0) > 260 then local was = T; T = lay(p); if T then T.laid = core.now; if was and off <= 1.7 and was.goal == T.goal then T.keep = true else fade = was and min(fade, .45) or 0 end; track(T); lookAt = 0 end end
    end
  end
  fade = ui.glide(fade, on and 1 or 0, dt, 130); if not T or fade < .02 then if not on then T = nil end return end
  -- what is behind a wall fades out
  if core.now - lookAt > 40 then lookAt = core.now; local q, ix = {}, {}
    for i = 1, T.n do local s = T.s[i]; if s > T.at - .5 and s < T.at + FAR + 1 and (i % 2 == 0 or i == T.n or i == 1) then ix[#ix + 1] = i; q[#q + 1] = T.x[i]; q[#q + 1] = T.y[i] + .28; q[#q + 1] = T.z[i] end end
    local v = K.sight(q); if v then for k, i in ipairs(ix) do T.see = T.see or {}; T.see[i] = v[k] > .985 and 1 or 0 end end
  end
  local see = T.see or {}; for i, g in pairs(see) do T.vis[i] = ui.glide(T.vis[i] or g, g, dt, 70) end
  local function visible(a) local k = a % 2 == 0 and a or a + 1; return T.vis[k] or T.vis[a] or T.vis[a - 1] or 1 end
  -- your own body stands in front of it
  local bx, by = K.at(game.x, game.y + .1, game.z); local hx, hy, hd = K.at(game.x, game.y + 1.75, game.z); local wide = hd and cam.k * .34 / hd or 0
  local run = (core.now / 1000 * 1.25) % STEP; local s0 = floor((T.at + NEAR) / STEP) * STEP + run; local last = min(T.at + FAR, T.len - .15)
  for i = 22, 0, -1 do local s = s0 + i * STEP
    if s >= T.at + NEAR and s <= last then local x, y, z, _, _, a = place(T, s); local sx, sy, dd = K.at(x, y + .07, z)
      if sx then local e = min(1, (s - T.at - NEAR) / .9) * min(1, max(0, (T.at + FAR - s) / 9)) * min(1, (last - s) / .5 + .15) * visible(a) * fade * min(1, dd / 1.6)
        if by and hy and sy < by and sy > hy and abs(sx - (bx + (hx - bx) * (by - sy) / max(1, by - hy))) < wide then e = e * .12 end
        arrow(T, s, .92 * e, 1) end end
  end
  -- where a ladder, a lift or a drop begins: a round sign with an arrow up or down. At the goal: a ring
  local l = T.link; local x, y, z = T.x[T.n], T.y[T.n], T.z[T.n]
  if T.len - T.at < FAR then
    local a = visible(T.n) * fade
    if l and (l.k <= 5 or l.k >= 11) then local sx, sy, dd = K.at(x, y + 1.5 + .06 * math.sin(core.now / 260), z)
      if sx and a > .02 then local r = max(px(9), min(px(30), cam.k * .26 / dd)); d.disc(sx, sy, r * 1.16, DARK, .8 * a); d.disc(sx, sy, r, BLUE, .95 * a); local u = l.up and -1 or 1; d.poly({sx - r * .5, sy - r * .25 * u, sx + r * .5, sy - r * .25 * u, sx, sy + r * .55 * u}, GLOW, a); d.box(sx - r * .15, l.up and sy - r * .05 or sy - r * .55, r * .3, r * .6, GLOW, a) end
    elseif not T.more then local t = (core.now % 1400) / 1400; for k = 1, 2 do local R = k == 1 and .55 or .55 + .6 * t; local q, n = {}, 0; for i = 0, 27 do local w = i / 28 * 2 * math.pi; local sx, sy = K.at(x + math.sin(w) * R, y + .08, z + math.cos(w) * R); if not sx then n = -1; break end; q[#q + 1], q[#q + 2] = sx, sy end
      if n == 0 and a > .02 then for i = 1, #q, 2 do local j = i + 2 > #q and 1 or i + 2; d.line(q[i], q[i + 1], q[j], q[j + 1], k == 1 and GLOW or BLUE, k == 1 and px(3) or px(2), (k == 1 and .95 or 1 - t) * a) end end end end
  end
end
api.now = function() return T, fade end
api.lay = lay
