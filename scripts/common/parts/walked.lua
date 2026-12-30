-- Where you really walked: the lines prefer ground, ladders, lifts and drops you took yourself, learn ways the game files didn't show me,
-- and remember the spots where a line couldn't be followed. src/nav.cpp keeps it (walked.bin), this part watches you.
part {id = "walked", name = "Learn from where you walk", about = "Lines prefer ways you walked yourself. When a line can't be followed, the spot is written down and the line goes another way.", order = 39}
local NAV, H = core.nav, core.H
local max, min, abs, sqrt = math.max, math.min, math.abs, math.sqrt
local P, Y, U, T, K
local fresh, last, good, wait = true, nil, nil, nil       -- last: the last look, good: the last place on known ground, wait: a new way that still has to prove itself
local seen = {ways = 0, new = 0}; api.seen = seen
NAV.use(true); atend(function() NAV.use(false); NAV.keep() end)

-- ---------- the list of things to look at: walk_notes.txt ----------
local function note(kind, text, k, x, y, z)
  local l = save.spots or {}; for _, s in ipairs(l) do if s.kind == kind and s.k == k and (s.x - x) ^ 2 + (s.z - z) ^ 2 < 36 and abs(s.y - y) < 3 then s.n = s.n + 1; save.spots = l; return s.n end end
  if #l >= 120 then table.remove(l, 1) end; l[#l + 1] = {kind = kind, text = text, k = k, x = x, y = y, z = z, n = 1}; save.spots = l; core.log(("walked: %s, %s at %.1f %.1f %.1f: %s"):format(kind, k, x, y, z, text))
  local t = {"Spots the program noted while you played. stuck: a line that couldn't be followed, new: a way it learned from you, closed: you came through something it thought was closed, ground: you stood where it knows no ground", ""}
  for _, s in ipairs(l) do t[#t + 1] = ("%s\t%s\t%.1f\t%.1f\t%.1f\t%dx\t%s"):format(s.kind, s.k, s.x, s.y, s.z, s.n, s.text) end; H.write(core.home .. "\\walk_notes.txt", table.concat(t, "\r\n") .. "\r\n"); return 1
end
api.note = note
local function cheat(id) K = K or use("cheats"); return K and K.is and K.is(id) end

-- ---------- every step ----------
local function dist(a, b) return sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 + (a.z - b.z) ^ 2) end
local lostAt, lostFrom = nil, nil
local function step(t)
  P, Y, T = P or use("places"), use("way"), use("teleport")
  if not game.inside or NAV.ready() ~= 1 or not P or T and T.busy() then fresh, last, wait = true, nil, nil; return end
  local k = P.area(); local q = {x = game.x, y = game.y, z = game.z, hp = game.hp, t = t}; if not k then return end
  if game.hp <= 0 then fresh, last, wait = true, nil, nil; return end
  if last then local s = max(.03, (t - last.t) / 1000); local hz, up = sqrt((q.x - last.x) ^ 2 + (q.z - last.z) ^ 2) / s, (q.y - last.y) / s
    if s > 1.5 or hz > 32 or up > 14 or up < -75 then fresh, wait = true, nil                  -- a warp, a loading screen, a cutscene: that is no way
    elseif up < -7 then last = q; return end                                                   -- still falling
  end
  last = q; local r, a, b, m = NAV.tread(q.x, q.y, q.z, k, fresh); local was = good
  if r == 0 then
    if not lostAt then lostAt, lostFrom = t, q elseif t - lostAt > 2500 and dist(q, lostFrom) > 2.5 and abs(q.y - lostFrom.y) < 1.2 then note("ground", "no ground known here", k, q.x, q.y, q.z); lostAt = nil end
    if wait and t - wait.t > 8000 then wait = nil end; return
  end
  lostAt, fresh = nil, false; if r == 4 then wait = nil end; good = q
  if r == 2 then seen.ways = seen.ways + 1
    if a and a > 0 and Y and Y.cond then local s, st = Y.cond(a); if s ~= 0 and st then after(4000, function() local s2, st2 = Y.cond(a); if game.inside and s2 ~= 0 and st2 then if Y.through then Y.through(a) end; note("closed", "came through although: " .. st2.text, k, q.x, q.y, q.z) end end) end end      -- (a door you just opened needs a moment)
  end
  if r == 3 and was then
    local from = wait and wait.steps < 2 and wait or {a = a, p = was, m = 0}
    wait = {a = from.a, b = b, p = from.p, q = q, m = from.m + m, t = t, steps = 0, s = 0}
  elseif wait then
    wait.steps = wait.steps + 1; wait.s = wait.s + (was and dist(was, q) or 0)
    if wait.steps >= 5 and t - wait.t > 1500 and (wait.s > 1.5 or t - wait.t > 5000) then local w = wait; wait = nil
      local d, fall = dist(w.p, w.q), w.p.y - w.q.y; local lost_ = max(0, (w.p.hp - game.hp) / max(1, game.hpmax)); local safe = cheat("falls") or cheat("god") or cheat("nodie")
      if d > 1.2 and d < 160 and fall < 20 and lost_ < .5 and not (safe and fall > 7) then
        if NAV.learn(w.a, w.b, 6 + 1.3 * d + (fall > 1.5 and 3 * fall or 0) + 200 * lost_ + max(0, fall - 7) * 15, 11) then seen.new = seen.new + 1; if d > 2.5 or abs(fall) > 1 then note("new", ("a way of your own to %.1f %.1f %.1f, %.0f m, %+.1f m high, %.0f%% health lost"):format(w.q.x, w.q.y, w.q.z, d, -fall, lost_ * 100), k, w.p.x, w.p.y, w.p.z) end end
      end
    end
  end
end

-- ---------- a line that can't be followed ----------
-- 24 seconds of walking around in one small spot, nobody to fight, and the line didn't get shorter: once it is written down, the second time the line avoids it
local track, away = {}, 0
local function foes() for _, m in ipairs(U and U.list() or {}) do if m.here and not m.person and m.at and (m.hp or 0) > 1 and (m.at[1] - game.x) ^ 2 + (m.at[3] - game.z) ^ 2 < 200 and abs(m.at[2] - game.y) < 5 then return true end end end
-- writes the spot down. -> how often it was that one, the next 4 m of the line, the level
local function blocked(W)
  local k, p, l = P and P.area() or "", W.line, {}; local d = 0
  for i = 1, #p, 6 do if i > 1 then d = d + sqrt((p[i] - p[i - 6]) ^ 2 + (p[i + 2] - p[i - 4]) ^ 2) end; for _, v in ipairs({p[i], p[i + 1], p[i + 2], p[i + 3]}) do l[#l + 1] = v end; if d > 4 then break end end
  local nx = {}; for i = 1, #l, 4 do nx[#nx + 1] = ("%.1f %.1f %.1f%s"):format(l[i], l[i + 1], l[i + 2], l[i + 3] > 0 and " kind " .. l[i + 3] or "") end
  seen.stuck = (seen.stuck or 0) + 1; return note("stuck", "to " .. Y.goal().name .. ", next on the line: " .. table.concat(nx, ", "), k, game.x, game.y, game.z), l, k
end
-- the line avoids it from now on. It only says so when there really is another way
local function away_(W, l, k)
  local what = NAV.stuck(game.x, game.y, game.z, k, l); core.log("walked: stuck, marked " .. tostring(what)); if not what or what == "nothing" then return end
  local G, n = Y.goal(), #l; local bx, by, bz = l[n - 3], l[n - 2], l[n - 1]; Y.again()
  after(2500, function() local p = Y.goal() == G and Y.line() or nil; if not p or not game.inside then return end
    local d = 0; for i = 1, #p, 6 do if i > 1 then d = d + sqrt((p[i] - p[i - 6]) ^ 2 + (p[i + 2] - p[i - 4]) ^ 2) end; if (p[i] - bx) ^ 2 + (p[i + 2] - bz) ^ 2 < 1.7 and abs(p[i + 1] - by) < 1.5 then return end; if d > 12 then break end end
    core.emit("say", "Blocked here. The line goes another way now") end)
end
local function stuck(t)
  Y, U = use("way"), use("people"); local W = Y and Y.W
  if not W or not Y.goal() or not W.line or not W.len or not game.inside or W.len < 6 or pad.taken() or T and T.busy() then track = {}; return end
  local n = #track; local q = {x = game.x, y = game.y, z = game.z, t = t, len = W.len, goal = Y.goal(), hp = game.hp}
  if n > 0 and (track[n].goal ~= q.goal or q.hp < track[n].hp or t - track[n].t > 1500 or dist(track[n], q) > 12) or foes() then track = {q}; return end
  track[n + 1] = q; if t - track[1].t < 24000 then return end; while t - track[1].t > 24600 do table.remove(track, 1) end
  local way, x0, x1, z0, z1, y0, y1 = 0, 1e9, -1e9, 1e9, -1e9, 1e9, -1e9; for i, a in ipairs(track) do if i > 1 then way = way + dist(a, track[i - 1]) end; x0, x1, z0, z1, y0, y1 = min(x0, a.x), max(x1, a.x), min(z0, a.z), max(z1, a.z), min(y0, a.y), max(y1, a.y) end
  local a, b = 1e9, 1e9; for i, v in ipairs(track) do if i < #track / 3 then a = min(a, v.len) elseif i > #track * 2 / 3 then b = min(b, v.len) end end
  if way < 15 or x1 - x0 > 5 or z1 - z0 > 5 or y1 - y0 > 2.5 or a - b > 2 then return end
  track = {}; local c, l, k = blocked(W); if c >= 2 then away_(W, l, k) end
end
-- pushing the stick along the line for 2 seconds without getting anywhere: the line goes another way at once (whoever gets through there later puts it right again, NAV.tread)
local hold, from, C = nil, nil, nil                        -- from: where this push began. Only a push that came from walking counts, not the stick in a menu of the game
local function push(t)
  Y, C = use("way"), use("look"); local W = Y and Y.W; local m = sqrt(pad.lx ^ 2 + pad.ly ^ 2)
  if m < .6 or not game.inside then hold, from = nil, nil; return end
  from = from or {x = game.x, z = game.z}; from.moved = from.moved or (game.x - from.x) ^ 2 + (game.z - from.z) ^ 2 > .64; if not from.moved then hold = nil; return end
  if not W or not Y.goal() or W.hold or not W.line or not W.len or W.len < 2.5 or pad.taken() or T and T.busy() or not C or not C.read or not C.read() then hold = nil; return end
  local p, d, i = W.line, 0, 1                              -- where the line goes in the next metre and a half. Something to open, climb or jump over there: no
  while i + 6 <= #p and d < 1.5 do if p[i + 3] > 2 or p[i + 4] > 0 then hold = nil; return end; d = d + sqrt((p[i] - p[i + 6]) ^ 2 + (p[i + 2] - p[i + 8]) ^ 2); i = i + 6 end
  if p[i + 3] > 2 or p[i + 4] > 0 then hold = nil; return end
  local dx, dz = p[i] - game.x, p[i + 2] - game.z; local dl = sqrt(dx * dx + dz * dz); local a = C.cam; local f, r = sqrt(a.fx ^ 2 + a.fz ^ 2), sqrt(a.rx ^ 2 + a.rz ^ 2); if dl < .8 or f < .05 or r < .05 then hold = nil; return end
  local sx, sz = a.fx / f * pad.ly + a.rx / r * pad.lx, a.fz / f * pad.ly + a.rz / r * pad.lx; if (sx * dx + sz * dz) / m / dl < .75 then hold = nil; return end
  if not hold or hold.goal ~= Y.goal() or game.hp < hold.hp or t - hold.last > 700 or (game.x - hold.x) ^ 2 + (game.z - hold.z) ^ 2 > .12 or abs(game.y - hold.y) > .5 then hold = {x = game.x, y = game.y, z = game.z, hp = game.hp, goal = Y.goal(), t = t, last = t}; return end
  hold.last = t; if t - hold.t < 2000 then return end; hold.t = t + 4000; if foes() then return end
  local _, l, k = blocked(W); away_(W, l, k)
end
every(100, step); every(100, push); every(300, stuck)
on("leave", function() fresh, last, good, wait, track, hold, from = true, nil, nil, nil, {}, nil, nil end)
rows.add {page = "map", group = "Line to a marker", id = "walked", kind = "switch", name = "Learn from where you walk", about = "Lines prefer ways you walked yourself, and go around spots where a line didn't work.", get = function() local q = core.byid.walked; return q ~= nil and q.on end, set = function(v) local q = core.byid.walked; if q then core.switch(q, v) end end}
