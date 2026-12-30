-- The way to a marker. Press Square on it on the map: a line leads there on both maps, through doors, over stairs, ladders and lifts, and says what has to be done first.
-- src/nav.cpp works the way out. This part knows how every door, lift and wall on it stands right now (data/ways.lua).
part {id = "way", name = "Line to a marker", about = "Press Square on a marker on the map: a line shows the way there on the map and the minimap.", order = 38}
local floor, abs, max, min, sqrt, hypot = math.floor, math.abs, math.max, math.min, math.sqrt, function(a, b) return math.sqrt(a * a + b * b) end
local NAV, H = core.nav, core.H
local C = core.data("ways")
local P, U, T
local W = {}                                              -- W.goal: what the line leads to, W.res: the last plan, W.line: the way from where you stand
api.W = W
function api.meters(n) return n < 10 and string.format("%.0f m", n) or string.format("%d m", floor(n / 5 + .5) * 5) end
local meters = api.meters
local function low(s) return (s:gsub("^%u", string.lower, 1)) end
local FIRE = {-53, -60.5, 53.4}                           -- the bonfire of Firelink: everything hangs on it
local function ready() local r, why = NAV.ready(); if r == -1 and not W.told then W.told = true; core.log("ways: not there, " .. tostring(why)) end return r == 1 end
NAV.memory(core.home .. "\\walked.bin")                       -- where you really walked (parts/walked.lua)
NAV.open(core.files .. "\\maps\\ways8.nav", FIRE[1], FIRE[2], FIRE[3])
local BLOCK
local function block(i) BLOCK = BLOCK or NAV.blocks(); return BLOCK and BLOCK[i] and BLOCK[i].area end

-- ---------- what is known right now: switches and keys ----------
local FL, sw, have = {}, {}, {}
do local seen = {}; local function add(f) if f and not seen[f] then seen[f] = true; FL[#FL + 1] = f end end
  for _, w in ipairs(C) do add(w.f and abs(w.f)) end; add(11010700); add(11400200) end
local function readAll()
  local v = game.flags(FL); if v then for i, f in ipairs(FL) do if v[i] ~= nil then sw[f] = v[i] end end end
  if core.now - (W.bagAt or -9999) > 1500 then W.bagAt = core.now; local b = bag.read(); if b then have = {}; for _, r in ipairs(b) do if r.kind == bag.GOODS then have[r.id] = true elseif r.kind == bag.RING then have["r" .. r.id] = true end end end end
end
local BOSS = {o1301040 = "Pinwheel", L1301143 = "Pinwheel", golem = "Iron Golem", liftos = "Ornstein & Smough", liftcen = "Demon Firesage", lake = "Ceaseless Discharge"}
local BELLS = {{11010700, "m10_01", {10.6, 69.8, 131.6}, "the bell of the Undead Parish"}, {11400200, "m14_00", {129.6, -236.3, 125.6}, "the bell in Quelaag's Domain"}}
-- keys that lie nowhere: who has them
local WHO = {[2004] = {"the snake guard in front of the cell drops it"}, [2007] = {"the Gaping Dragon drops it", "Gaping Dragon"}, [2520] = {"a blue golem in the garden of the Duke's Archives drops it"}, [2002] = {"Andre the blacksmith sells it for 20000 souls", ent = 6190},
  [2014] = {"the Capra Demon drops it", "Capra Demon"}, [2013] = {"Ingward in New Londo gives it to you once you have the Lordvessel", ent = 6180}, [2015] = {"Petrus carries it", ent = 6080}, [2021] = {"the merchant in the Undead Burg sells it"}, [2012] = {"Oscar gives it to you"}, [2011] = {"the Asylum Demon drops it", "Asylum Demon"},
  r138 = {"the Great Grey Wolf Sif drops it", "Great Grey Wolf Sif"}, r139 = {"the Centipede Demon drops it", "Centipede Demon"}}
local function mark(name, only)                            -- the marker of a thing: {area, marker}
  P = P or use("places"); if not P then return nil end; W.names = W.names or {}
  local q = W.names[name]; if q == nil then q = false; for k, a in pairs(P.atlas) do for _, m in ipairs(a.marks) do local y = m.n == name and (not only or m.t == only); for _, s in ipairs(m.more or {}) do y = y or s == name end; if y then q = {k, m} end end end; W.names[name] = q end
  return q or nil
end
local function placeOf(q) return q and {k = q[1], x = q[2].at[1], y = q[2].at[2], z = q[2].at[3], name = q[2].n} or nil end
-- how one of them stands: 0 usable, 1 something has to be done first, 2 no way through. Second: what to say about it
local function cond(i)
  local w = C[i]; if not w then return 0 end; local s = w.st; if s and s.at == W.round then return s[1], s[2] end
  local function r(a, b) if b then b.i = i end; w.st = {a, b, at = W.round}; return a, b end
  if w.turn or w.id:find("^spiral%d") or w.id:find("^shelf%d") then
    if w.f > 0 and sw[w.f] or w.f < 0 and sw[-w.f] == false then return r(0) end
    if w.at then return r(1, {text = "Pull the lever at " .. (w.n or "the stairs"), short = "Pull the lever", need = true, to = {{k = "m17_00", x = w.at[1], y = w.at[2], z = w.at[3], name = "the lever"}}}) end
    return r(1, {text = "The stairs have to stand the other way: turn them with their lever", short = "Turn the stairs", need = true})
  end
  local is = w.f and (w.f > 0 and sw[w.f] or w.f < 0 and sw[-w.f] == false); if is and not w.go then return r(0) end
  local open = w.f == nil and w.key == nil and w.wear == nil or is
  if w.id == "jail" and not open then return r(2, {text = "There is no way in from here any more"}) end
  if not open then
    if w.never then return r(2, {text = "That door never opens"}) end
    if w.wear then                                           -- a ring you have to wear
      local id, n = "r" .. w.wear[1], w.wear[2]; if have[id] then return r(0, {text = w.go or w.how or "Wear the " .. n, big = true, lava = w.id == "lava"}) end
      local who = WHO[id]; local q = placeOf(who and mark(who[2], "boss") or mark(n)); return r(1, {text = "Get the " .. n .. (who and ": " .. who[1] or ""), short = "Get the " .. n, need = true, to = q and {q} or nil, lava = w.id == "lava"})
    end
    if w.side == "-" then return r(2, {text = w.wrong or w.how or ("%s opens only from the other side"):format((w.n or "The door"):gsub("^%l", string.upper))}) end
    if w.key then
      local got; for _, k in ipairs(w.key) do got = got or have[k[1]] and k[2] end
      if got then if w.go then return r(0, {text = w.go, big = true}) end return r(0, {text = "Unlock " .. w.n .. ": you have the " .. got, big = true}) end
      local k = w.key[1]; local who = WHO[k[1]]; local st = {text = "Get the " .. k[2] .. (who and ": " .. who[1] or ""), short = "Get the " .. k[2], need = true}
      local q = placeOf(who and who[2] and mark(who[2], "boss") or mark(k[2])); if not q and who and who.ent and U then local m = U.find(who.ent); if m and m.at then q = {k = m.area, x = m.at[1], y = m.at[2], z = m.at[3], name = m.n} end end
      if q then st.to = {q} end; return r(1, st)
    end
    if w.hit then return r(0, {text = "Hit the hidden wall", wall = true, big = true}) end
    if w.id == "sens" or w.id == "o1501000" then
      local st = {text = w.how, short = "Ring the bells", need = true, bells = true, to = {}}; for _, b in ipairs(BELLS) do if not sw[b[1]] then st.to[#st.to + 1] = {k = b[2], x = b[3][1], y = b[3][2], z = b[3][3], name = b[4]} end end; return r(1, st)
    end
    if w.side == "+" then return r(0, {text = w.id:find("^lift") and "Take " .. w.n .. " down" or w.id:find("^L") and "Kick the ladder down" or "Open " .. (w.n or "the door"), big = not w.id:find("^lift")}) end
    if w.how or w.at then
      local st = {text = w.how or "Pull the lever that opens " .. (w.n or "it"), short = w.how and not w.at and w.how:match("^[^,:(]+") or w.how and w.how:match("^[^:(]+") or "Pull the lever", need = true}
      if BOSS[w.id] then local q = placeOf(mark(BOSS[w.id], "boss")); if w.id == "lake" then q = {k = "m14_01", x = 401.5, y = -277.2, z = 13.5, name = "Ceaseless Discharge"} end; if q then st.to = {q} end; st.short = "Beat " .. (BOSS[w.id]:find("^Orn") and "" or BOSS[w.id]:find("^Pin") and "" or "the ") .. BOSS[w.id] end
      if w.at then st.to = {{k = w.id:find("^o") and ("m%s_%s"):format(w.id:sub(2, 3), "0" .. w.id:sub(4, 4)) or "m16_00", x = w.at[1], y = w.at[2], z = w.at[3], name = "the lever"}} end
      return r(1, st)
    end
    if not w.go then return r(0, {text = "Open " .. (w.n or "the door")}) end
  end
  return r(0, w.go and {text = w.go, big = true, lava = w.id == "lava"} or nil)
end
api.cond = cond
-- a door, lever or hidden wall of the map: what it needs right now. {text, true when something is missing}
function api.gate(id)
  readAll(); W.round = W.round + 1; local i; for n, w in ipairs(C) do if w.id == id or w.id == id .. "+" then i = n end end; if not i then return nil end
  local s, st = cond(i); if not st then return nil end; local t = st.text; if t:find("^Open ") then t = C[i].side == "+" and "Opens from this side" or "You can open it" end; return t, s ~= 0
end
W.round = 0
local function states(loose, ban) local t = {}; for i = 1, #C do local s, st = cond(i); if loose and s == 2 then s = 1 end; if ban and st and ban[st.text] then s = 2 end; t[i] = string.char(s) end return table.concat(t) end
-- changes when the way has to be worked out again
local function stand() local t = {}; for i = 1, #C do local s, st = cond(i); t[i] = s .. (s == 1 and st and st.need and #(st.to or {}) or "") end return table.concat(t) end

-- ---------- working a way out ----------
local function ask(slot, g, from, loose, ban)
  local id = NAV.go(slot, g.x, g.y, g.z, g.k or "", states(loose, ban), from and from.x, from and from.y, from and from.z, "")
  local till = core.now + 12000
  while core.now < till do coroutine.yield(); local d, ok, ms, off, all = NAV.state(slot); if d == id then return ok, off, all, ms end end
  return false
end
local function wayFrom(slot, p, most) return NAV.way(slot, p.x, p.y, p.z, "", most) end
-- what happens on the way, in order
local function stepsOf(p, skip)
  local r, had, bosses = {}, {}, {}; local area
  for i = 1, #p, 6 do
    if p[i + 4] > 0 then local s, st = cond(p[i + 4]); if st and not had[st.text] then had[st.text] = true; r[#r + 1] = {text = st.text, short = st.short, need = st.need, to = st.to, bells = st.bells, big = st.big, wall = st.wall, lava = st.lava, state = s, at = i} end end
    local a = block(p[i + 5])
    if a and a ~= area then if area then r[#r + 1] = {text = "Into " .. P.atlas[a].name, area = a, at = i} end; area = a end
    local A = a and P.atlas[a]
    if A then for _, m in ipairs(A.marks) do if m.t == "boss" and m ~= skip and not bosses[m] and m.there and not m.done and abs(m.at[2] - p[i + 1]) < 7 and (m.at[1] - p[i]) ^ 2 + (m.at[3] - p[i + 2]) ^ 2 < 144 then bosses[m] = true; r[#r + 1] = {text = "Past the boss " .. m.n, boss = m, at = i, big = true} end end end
  end
  return r
end
local function firstNeed(l) for _, s in ipairs(l) do if s.need then return s end end end
-- the lit bonfire with the shortest way
local function bestFire(slot)
  local best, bd; for k, a in pairs(P.atlas) do if not a.read then P.refresh(k) end; for _, m in ipairs(a.marks) do if m.t == "bonfire" and m.done and m.there then local d = NAV.dist(slot, m.at[1], m.at[2], m.at[3], k); if d and (not bd or d < bd) then best, bd = m, d; m.area = k end end end end
  return best, bd
end
-- the whole plan. from: where you stand. known: ways of the same round that were worked out already (the list of Your Path asks for the same key or lever again and again)
local function plan(slot, from, goal, m, known)
  W.round = W.round + 1; readAll(); local r = {goal = goal, steps = {}, leg = goal, chain = {}}
  local own = nil; if m and m.t == "boss" then for id, n in pairs(BOSS) do if n == m.n then for _, w in ipairs(C) do if w.id == id then own = {[w.how] = true} end end end end end      -- (a lift that works once he is dead is no way to him)
  local ok, off = ask(slot, goal, nil, nil, own)
  if not ok then r.none = true; r.why = "I don't know the ground there"; return r end
  r.off = off > 2.4 and not (m and m.t == "boss") and off or nil
  local fire, fd = bestFire(slot); r.fire, r.firelen = fire, fd
  local p, len, cost = nil, nil, nil; if from then p, len, cost = wayFrom(slot, from, 40000) end
  if not p then
    r.none = true
    if ask(slot, goal, nil, true) then local q = from and wayFrom(slot, from, 40000); if q then for i = 1, #q, 6 do if q[i + 4] > 0 then local s, st = cond(q[i + 4]); if s == 2 and st then r.why = st.text; break end end end end end
    if fire then r.warp = fire; r.why = (r.why and r.why .. ". " or "Not on foot from here. ") .. "From the bonfire " .. fire.n .. " it is " .. meters(fd) end
    r.why = r.why or "I don't know a way there on foot"; return r
  end
  r.len, r.cost, r.steps = len, cost, stepsOf(p, m)
  local e = #p - 5; r.offy = goal.y - p[e + 1]
  if fire and fd + 60 < cost * .5 and cost < 90000 then r.closer = fire end
  local st, now = firstNeed(r.steps), goal
  local ban = own or {}
  for _ = 1, 8 do
    if not st then break end; table.insert(r.chain, 1, st); ban[st.text] = true; if not st.to or #st.to == 0 then break end
    local best, bc, bl, bs
    for _, g in ipairs(st.to) do
      local id = known and table.concat({g.x, g.y, g.z, g.k or "", states(nil, ban)}, " "); local w = id and known[id]
      if not w then w = {}; if ask(slot, g, from, nil, ban) then local q, l, c = wayFrom(slot, from, 40000); if q then w = {c = c, l = l, s = stepsOf(q)} end end; if id then known[id] = w end end
      if w.c and (not bc or w.c < bc) then best, bc, bl, bs = g, w.c, w.l, w.s end end
    if not best then st.lost = true; break end; if st.bells then st.short = "Ring " .. best.name end
    now, r.leglen = best, bl; st = firstNeed(bs)
  end
  r.first, r.leg = r.chain[1], now
  if known then return r end                               -- (only a list: nobody follows this one)
  ask(slot, now, from, nil, now ~= goal and ban or nil); if slot == 2 then r.line = wayFrom(slot, from, 4000) end; return r
end

-- ---------- the goal ----------
local function key(k, m) return k .. ":" .. (m.f and "f" .. m.f or m.ent and "e" .. m.ent or m.name and "n" .. m.name or m.to and "x" .. m.to or "p") end
local SPOT = {[11410900] = {401.5, -277.2, 13.5}, [11410901] = {196, -383.5, 78.6}}         -- the Ceaseless Discharge and the Centipede Demon stand in the lava, you fight them from the ground beside it
local function spotOf(k, m) local s = m.f and SPOT[m.f]; if s then return {k = m.area or k, x = s[1], y = s[2], z = s[3], name = m.n} end; return {k = m.area or k, x = m.at[1], y = m.at[2], z = m.at[3], name = m.to and P.atlas[m.to].name or m.n} end
local co, planned, plannedAt, plannedPos, lineAt, lost, polled = nil, nil, 0, nil, 0, nil, 0
local function clear() W.res, W.line, W.hold, W.near, co, planned, lost = nil, nil, nil, nil, nil, nil, nil; W.stamp = (W.stamp or 0) + 1 end
W.stamp = 0
function api.is(m) return W.goal ~= nil and W.goal.m == m end
function api.goal() return W.goal end
function api.set(k, m)
  P, U = use("places"), use("people"); if not P then return end
  local g = spotOf(k, m); clear(); W.goal = {k = k, m = m, key = key(k, m), g = g, name = g.name, t = m.t, again = m.done and true or nil}; save.goal = {k = k, key = W.goal.key, x = g.x, y = g.y, z = g.z, name = g.name, t = m.t, again = W.goal.again}
end
function api.again() planned, polled = nil, 0 end                 -- look for the way once more
function api.stop(say) if not W.goal then return end; if say then core.emit("say", say) end; W.goal = nil; save.goal = nil; clear(); NAV.drop(1) end
-- after a restart: the same marker again
local function restore()
  local s = save.goal; if not s or W.goal then return end; P, U = use("places"), use("people"); if not P or not P.atlas[s.k] then return end
  local m; for _, q in ipairs(P.atlas[s.k].marks) do if key(s.k, q) == s.key then m = q end end; for _, q in ipairs(P.atlas[s.k].ex) do if key(s.k, q) == s.key and abs(q.at[1] - s.x) + abs(q.at[3] - s.z) < 2 then m = q end end
  if not m and U then U.each(s.k, function(q) if key(s.k, q) == s.key then m = q end end) end
  W.goal = {k = s.k, m = m, key = s.key, g = {k = s.k, x = s.x, y = s.y, z = s.z, name = s.name}, name = s.name, t = s.t, again = s.again}; clear()
end
local function finished(G)
  local m, g = G.m, G.g
  if m and m.done and not G.again and m.t ~= "bonfire" then return (m.t == "boss" and "Beaten: " or "Got it: ") .. G.name end
  if m and not G.again and m.f and m.t ~= "bonfire" and m.t ~= "boss" and m.there ~= false then return nil end         -- a thing: until you have it
  if G.t == "boss" and not G.again then return nil end
  if (g.x - game.x) ^ 2 + (g.z - game.z) ^ 2 < 6.5 and abs(g.y - game.y) < 2.6 then return "You are there: " .. G.name end
  if W.res and not W.res.none and not W.res.first and W.line and W.len and W.len < 1.3 and not co then return (W.res.off and "This is as close as you get: " or "You are there: ") .. G.name end
end
local function run(c, ...) local ok, r = coroutine.resume(c, ...); if not ok then error(r, 0) end; if coroutine.status(c) == "dead" then return true, r end return false end

-- the line itself, new for every step you make
local function follow(t)
  local G = W.goal; if not G then return end; local m = G.m
  if not m and t - (G.look or 0) > 2000 and U then G.look = t; U.each(G.k, function(q) if key(G.k, q) == G.key then G.m = q end end); m = G.m end
  if m and m.at then local a, g = m.f and SPOT[m.f] or m.at, G.g; if (a[1] - g.x) ^ 2 + (a[3] - g.z) ^ 2 > 9 or abs(a[2] - g.y) > 2 then g.x, g.y, g.z = a[1], a[2], a[3]; if t - plannedAt > 900 then planned = nil end end end
  local fin = finished(G); if fin then api.stop(fin); return end
  local me = {x = game.x, y = game.y, z = game.z}
  if co then
    local done, r = run(co); if done then co = nil
      if r and r.none and W.res and not W.res.none and t - (W.goodAt or 0) < 6000 then planned, plannedAt, r = nil, t, nil end
      if r then W.res, W.new = r, true; if not r.none then W.goodAt = t end; local s = (r.none and "none, " .. tostring(r.why)) or string.format("%.0f m%s", r.len or 0, r.first and ", first: " .. r.first.text or ""); if s:gsub("%d", "") ~= W.said then W.said = s:gsub("%d", ""); core.log("way to " .. G.name .. " (" .. G.k .. "): " .. s) end end
    end
  elseif t - polled > 600 then
    polled = t; W.round = W.round + 1; readAll(); local s = stand(); local moved = plannedPos and (plannedPos.x - me.x) ^ 2 + (plannedPos.z - me.z) ^ 2 > 400
    if s ~= planned or (moved and (W.res and W.res.none or not W.line) and t - plannedAt > 3500) then
      planned, plannedAt, plannedPos = s, t, me; local h = W.hold and {x = W.hold.b[1], y = W.hold.b[2], z = W.hold.b[3]} or me; co = coroutine.create(plan); local done, r = run(co, 1, h, {k = G.g.k, x = G.g.x, y = G.g.y, z = G.g.z, name = G.name}, m); if done then co = nil; W.res = r end
    end
  end
  -- on a ladder, a lift or in the air: no ground there, so the line stays the one you came with
  local h = W.hold
  if h then
    local a, b = h.a, h.b; local dx, dy, dz = b[1] - a[1], b[2] - a[2], b[3] - a[3]; local k = ((me.x - a[1]) * dx + (me.y - a[2]) * dy + (me.z - a[3]) * dz) / max(.01, dx * dx + dy * dy + dz * dz)
    local ox, oy, oz = a[1] + dx * k - me.x, a[2] + dy * k - me.y, a[3] + dz * k - me.z
    if k * h.l > .7 and (1 - k) * h.l > .7 and ox * ox + oz * oz < 16 and abs(oy) < 3.5 and t - h.t < 90000 then
      if W.new and not co then local q, ln = NAV.way(1, b[1], b[2], b[3], "", 900); if q and W.res and not W.res.none then local n = {me.x, me.y, me.z, h.p[4], h.p[5], h.p[6]}; table.move(q, 1, #q, 7, n); h.p, h.len = n, ln + h.l end; W.new = nil end
      local p = h.p; p[1], p[2], p[3] = me.x, me.y, me.z; W.line, W.len, lost = p, h.len - k * h.l, nil; if t - lineAt > 120 then lineAt = t; W.stamp = W.stamp + 1 end; return
    end
    if (1 - k) * h.l <= .7 or t - h.t > 1500 then W.hold = nil end
  end
  if co or not W.res then return end
  if W.res.none then if W.line then W.line = nil; W.stamp = W.stamp + 1 end return end
  local l = W.at; if not W.new and l and (l.x - me.x) ^ 2 + (l.z - me.z) ^ 2 + (l.y - me.y) ^ 2 < .06 and t - lineAt < 1500 then return end
  if t - lineAt < 130 and not W.new then return end
  lineAt, W.new, W.at = t, nil, me; local p, len, _, side = wayFrom(1, me, 900)
  if p then
    if p[4] == 0 then p[1], p[2], p[3] = me.x, me.y, me.z end; W.line, W.len, lost = p, len, nil; W.stamp = W.stamp + 1
    for i = 1, min(#p - 6, 24), 6 do if p[i + 3] > 0 then
      local n = sqrt((p[i] - p[i + 6]) ^ 2 + (p[i + 1] - p[i + 7]) ^ 2 + (p[i + 2] - p[i + 8]) ^ 2)
      if n > 2.4 and (p[i] - me.x) ^ 2 + (p[i + 2] - me.z) ^ 2 < 9 and abs(p[i + 1] - me.y) < 2.5 then local before = 0; for q = 1, i - 6, 6 do before = before + hypot(p[q] - p[q + 6], p[q + 2] - p[q + 8]) end; W.hold = {a = {p[i], p[i + 1], p[i + 2]}, b = {p[i + 6], p[i + 7], p[i + 8]}, l = n, t = t, len = len - before, p = table.move(p, i, #p, 1, {})} end
      break end end
  else
    -- the job stopped early and you left what it looked at, or you fell somewhere: once more from here
    lost = lost or t; if t - lost > 700 then planned = nil end; if t - lost > 6000 and W.line then W.line = nil; W.stamp = W.stamp + 1 end
  end
end

-- the whole line, for the big map (the one you follow is cut after a few hundred metres)
function api.full()
  if not W.line or not W.res or W.res.none then return nil end; if W.fullFor == W.stamp then return W.fullp end
  W.fullFor = W.stamp; W.fullp = W.line; if not W.hold and #W.line >= 900 * 6 - 60 then W.fullp = NAV.way(1, game.x, game.y, game.z, "", 20000) or W.line end; return W.fullp
end
function api.line() return W.line end
function api.stamp() return W.stamp end

-- ---------- on which floor of a map a point lies ----------
local pc, pn = {}, 0
function api.page(k, x, y, z)
  local w = P.world(k); if not w then return nil end; local id = k .. floor(x * 1.5) .. "," .. floor(z * 1.5) .. "," .. floor(y); local q = pc[id]; if q then return q end
  local best, bd; for i = 0, w.pages - 1 do local h, a = H.worldheight(w.id, i, x, z); if h and a > .5 then local d = abs(y - h) + (a > .995 and 0 or a > .93 and 1.6 or 4); if not bd or d < bd then best, bd = i, d end end end
  best = best or -1; pn = pn + 1; if pn > 60000 then pc, pn = {}, 0 end; pc[id] = best; return best
end

-- ---------- a look ahead for the marker in the middle of the big map ----------
local pk = {}
-- the plan when it is there, true while it is being worked out
function api.peek(k, m)
  if not ready() or not game.inside or not m.at then return nil end; P, U = use("places"), use("people"); if not P then return nil end
  local id = key(k, m) .. floor(m.at[1]) .. "," .. floor(m.at[3]); pk.used = core.now; if pk.id ~= id then pk.id, pk.at, pk.res, pk.co, pk.k, pk.m = id, core.now, nil, nil, k, m end; return pk.res or true
end
local function peek(t)
  if not pk.id then return end
  if t - pk.used > 700 then pk.id, pk.co, pk.res = nil, nil, nil; NAV.drop(2); return end
  if pk.co then local done, r = run(pk.co); if done then pk.co = nil; pk.res = r end
  elseif not pk.res and t - pk.at > 260 then pk.co = coroutine.create(plan); local done, r = run(pk.co, 2, {x = game.x, y = game.y, z = game.z}, spotOf(pk.k, pk.m), pk.m); if done then pk.co, pk.res = nil, r end end
end

-- ---------- words ----------
-- how far down a fall goes in all: one fall can be written as several pieces, one below the other
local function fall(p, i)
  local h = 0
  while i <= #p - 6 do
    local dy, r = p[i + 1] - p[i + 7], sqrt((p[i] - p[i + 6]) ^ 2 + (p[i + 2] - p[i + 8]) ^ 2)
    if dy < .3 or (p[i + 3] ~= 2 and dy < r * 1.2) then break end
    h, i = h + dy, i + 6
  end
  return h
end
local function nextUp()
  local p = W.line; if not p then return nil end; local d = 0
  for i = 1, #p - 6, 6 do
    local k, up = p[i + 3], p[i + 7] > p[i + 1]
    if k > 1 or p[i + 4] > 0 then
      local _, st = 0, nil; if p[i + 4] > 0 then _, st = cond(p[i + 4]) end; local w = C[p[i + 4]]
      local s = st and st.wall and "hit the hidden wall" or st and st.lava and "over the lava (Orange Charred Ring)" or k == 4 and (st and st.text and st.text:find("^Kick") and "kick the ladder down" or up and "ladder up" or "ladder down") or k == 5 and (up and "lift up" or "lift down") or k == 2 and (fall(p, i) > 1.8 and "drop down" or nil) or k == 3 and "jump" or k == 6 and (st and low(st.text) or "touch it") or k == 7 and (st and low(st.text) or (d < 25 and "through the door" or nil)) or k == 8 and "turn the stairs" or k == 9 and "on the big wheel" or k == 10 and "step off the lift halfway" or k == 11 and "jump into the Abyss (Covenant of Artorias on)" or k == 12 and (up and "up the way you took before" or "down the way you took before") or st and st.big and low(st.text)
      if s then return s, d end
    end
    d = d + sqrt((p[i] - p[i + 6]) ^ 2 + (p[i + 1] - p[i + 7]) ^ 2 + (p[i + 2] - p[i + 8]) ^ 2)
  end
end
api.next = nextUp
-- what the box under the minimap says: goal, second line, third line, is it a problem
function api.words()
  local G = W.goal; if not G then return nil end; local r = W.res
  if not ready() then return G.name, NAV.ready() == -1 and "The file with the ways is missing" or "Reading the ways", nil, NAV.ready() == -1 end
  if not r then return G.name, "Looking for the way" end
  if r.none then return G.name, r.why, nil, true end
  local s, d = nextUp(); local a = W.len and meters(W.len) or meters(r.leglen or r.len or 0); if s then a = a .. "  ·  " .. s .. (d > 3 and " in " .. meters(d) or "") end
  if r.first then return G.name, "First: " .. r.first.short, r.leg ~= r.goal and a or r.first.text end
  return G.name, a, r.off and W.len and W.len < 40 and ("It is " .. meters(r.off) .. (r.offy > 2.5 and " above the end of the line" or r.offy < -2.5 and " below the end of the line" or " away from the end of the line")) or nil
end
-- the same for a card on the big map: list of {text, bad}
function api.about(r)
  local t = {}; if r.none then t[1] = {r.why, true}; return t end
  t[1] = {(r.len < 3 and "Right here" or meters(r.len) .. " on foot from here") .. (r.closer and ", or " .. meters(r.firelen) .. " from the bonfire " .. r.closer.n or "")}
  if r.first then t[2] = {"First: " .. r.first.text, false, true} end
  local n = 0; for _, s in ipairs(r.steps) do if not s.need and (s.big or s.boss) and n < 3 then n = n + 1; t[#t + 1] = {s.text} end end
  if r.off then t[#t + 1] = {"The line ends " .. meters(r.off) .. (r.offy > 2.5 and " below it" or r.offy < -2.5 and " above it" or " away from it")} end
  return t
end
rows.add {page = "map", group = "Line to a marker", id = "ground", kind = "switch", name = "Line on the ground in the game", about = "Small arrows on the ground that run ahead of you. Off: the line is only on the maps.", get = function() local q = core.byid.trail; return q ~= nil and q.on end, set = function(v) local q = core.byid.trail; if q then core.switch(q, v) end end}
rows.add {page = "map", group = "Line to a marker", id = "box", kind = "switch", name = "Box below the minimap", about = "Says how far it still is and what comes next on the way.", get = function() local q = core.byid.waybox; return q ~= nil and q.on end, set = function(v) local q = core.byid.waybox; if q then core.switch(q, v) end end}
every(33, function(t) if not game.inside or not ready() then return end; P, U = P or use("places"), use("people"); if not P or not P.area() then return end; T = use("teleport"); if T and T.busy() then W.hold = nil; return end; if save.goal and not W.goal then restore() end; follow(t); peek(t) end)
on("opened", function(m) local G = W.goal; if G and G.m == m and not G.again then api.stop("Open: " .. G.name) end end)
on("got", function(m) local G = W.goal; if G and G.m == m and not G.again then api.stop("Got it: " .. G.name) end end)
on("leave", function() W.hold, W.line, co, planned = nil, nil, nil, nil; if W.goal then W.res = nil end; W.stamp = W.stamp + 1 end)
atend(function() NAV.drop(1); NAV.drop(2) end)
api.key, api.states, api.block, api.plan, api.spotOf = key, states, block, plan, spotOf
