-- "What now": the next big step, bosses you can walk to right now, doors you have the key for, bonfires you have not lit, and what is missing for the rest.
part {id = "now", name = "What now", about = "The section Your Path on the map: what you can do right now, and what is missing for the rest.", order = 28}
local P, U, Y, T
-- the big steps of the game (data/path.lua). What is optional comes from the part "path"
local MAIN = core.data("path").main; local O
local FL = {}; for _, m in ipairs(MAIN) do for _, f in ipairs(type(m[1]) == "table" and m[1] or {m[1]}) do FL[#FL + 1] = f end end
local fl = {}
local function lead(k, m) return function() if not Y then return false, "The part Line to a marker is off" end; Y.set(k, m); core.emit("say", "Line to " .. (m.to and P.atlas[m.to].name or m.n):gsub("^The ", "the ")); return true end end
local list, co, sig, madeAt, busy = {}, nil, nil, -1e9, false
local function add(group, id, name, note, about, warn, run) rows.add {page = "now", group = group, id = id, kind = "do", verb = run and "line there" or "look", back = run ~= nil, name = name, note = function() return note end, about = about, warn = warn, run = run or function() end}; return rows.list[#rows.list] end
-- a row about a marker: the pages on the map show its picture and lead to it. A boss of the main path is there already: what is known goes to its row (home)
local function mark(r, q, lab, home) if home then r.old = rows.taken.now; home.body[#home.body + 1] = {lab = lab, s = r.about} end; r.k, r.m, r.icon, r.sub = q.k, q.m, q.m.t, P.atlas[q.k].name; r.body = {{lab = lab, s = r.about}}; return r end
local function build()
  rows.wipe(me)
  if not P then return end; O = use("path")
  -- the main path: what is done, the next step, and what comes after it (that one only shows once you have reached its area)
  local nextOne, rowOf = true, {}; local function onlyMap() return not rows.taken.now end
  for i, m in ipairs(MAIN) do local all, any = true, false; for _, f in ipairs(type(m[1]) == "table" and m[1] or {m[1]}) do if fl[f] then any = true else all = false end end
    local done = all or m.any and any; if done or not (O and O.needless(m)) then      -- (a step nobody needs any more stands under the optional bosses)
    local k, b; if m[3] and O then k, b = O.boss(m) end; local name = m[4] or b and b.n or "The next step"; local now = not done and nextOne; if now then nextOne = false end
    local r = add("Main path", now and "main" or "s" .. i, name, done and "done" or nil, m[2] .. ".", nil, not done and b and lead(k, b) or nil)
    r.icon, r.sub, r.short = b and "boss" or "key", k and P.atlas[k].name, ""; r.mark = done and "ok" or now and "now" or "next"; r.always = done or now; if not r.always then r.k = k or "?" end; if not now then r.hidden = onlyMap end
    if not done and b then r.k, r.m, rowOf[b] = k, b, r end; r.status = done and {"Done", "green"} or nil; r.body = {{lab = now and "Your next step" or not done and "Later" or nil, s = m[2] .. ".", now = now, dim = done}} end end
  if O and sig then O.side(add, lead, rowOf) end
  local near, wait, doors, fires, far = {}, {}, {}, {}, 0
  for _, q in ipairs(list) do local m, r = q.m, q.r
    if r and not r.none and not r.first then local t = m.t == "boss" and near or m.t == "bonfire" and fires or doors; t[#t + 1] = q elseif r and m.t == "boss" then wait[#wait + 1] = q end end
  local function sort(t) table.sort(t, function(a, b) return (a.r.len or 1e9) < (b.r.len or 1e9) end) end; sort(near); sort(doors); sort(fires)
  for i, q in ipairs(near) do mark(add("Bosses you can walk to", "b" .. q.m.f, q.m.n, P.atlas[q.k].name, (q.m.souls and q.m.souls .. " souls. " or "") .. Y.meters(q.r.len) .. " on foot from here" .. (q.r.closer and ", " .. Y.meters(q.r.firelen) .. " from the bonfire " .. q.r.closer.n or "") .. "." .. (q.m.tail and not q.m.tailgot and not (O and O.kind(q.m) == "side") and " Cut off the tail: " .. q.m.tail .. "." or ""), nil, lead(q.k, q.m)), q, "You can go there now", rowOf[q.m]) end
  local shown = 0; for i, q in ipairs(doors) do local s, miss = Y.gate(q.m.gate); s = s or q.m.w; if shown < 8 and not miss then shown = shown + 1; mark(add("Doors, levers, hidden walls", "d" .. q.m.f, q.m.n, P.atlas[q.k].name, (s and s .. ". " or "") .. Y.meters(q.r.len) .. " on foot from here.", nil, lead(q.k, q.m)), q) end end
  for i, q in ipairs(fires) do if i <= 6 then local r = add("Bonfires you have not lit", "f" .. q.m.f, q.m.n, P.atlas[q.k].name, Y.meters(q.r.len) .. " on foot from here.", nil, lead(q.k, q.m)); r.k, r.m, r.old = q.k, q.m, rows.taken.all end end      -- (on the map they stand under Collection)
  for _, q in ipairs(wait) do local r = q.r; local s = r.first and "First: " .. r.first.text or r.why or ""; local more = {}; for i = 2, #(r.chain or {}) do more[#more + 1] = r.chain[i].short or r.chain[i].text end; mark(add("Not yet", "w" .. q.m.f, q.m.n, r.first and r.first.short or P.atlas[q.k].name, s .. (#more > 0 and ". Then: " .. table.concat(more, ", ") or ""), nil, lead(q.k, q.m)), q, "What is missing", rowOf[q.m]) end
  if busy then add("Not yet", "busy", "Still looking", nil, "The ways to everything are being worked out.") end
  if O and sig then O.ends(add, lead) end
  rows.changed = true
end
-- is anybody looking at this list? Only then it is written anew while the ways are still being worked out
local shown, looks, lastBuild = false, false, 0; on("section", function(id) shown = id == "path" end); on("map", function() shown = false end)
local function looking() local M = use("menu"); return shown or M ~= nil and M.isopen() == true end
-- one after the other in the background: the ways to everything that is still open
local function work()
  local t = {}; for k, a in pairs(P.atlas) do P.refresh(k); coroutine.yield(); for _, m in ipairs(a.marks) do if m.there and not m.done and (m.t == "boss" or m.t == "bonfire" or m.gate and m.t ~= "wall") then t[#t + 1] = {k = k, m = m} end end end
  local rank = {boss = 1, lever = 2, lock = 2, bonfire = 3}; table.sort(t, function(a, b) if rank[a.m.t] ~= rank[b.m.t] then return rank[a.m.t] < rank[b.m.t] end return a.m.f < b.m.f end)
  local from = {x = game.x, y = game.y, z = game.z}; list = {}; local known, t0 = {}, core.now
  -- nobody looks at it yet: not right after a loading screen, and then only a little at a time, so the processor stays free for the game. Somebody looks: at once and at full speed
  local function calm(ms) local till = core.now + ms; while core.now < till and not looking() do coroutine.yield() end end
  calm(12000)
  for i, q in ipairs(t) do t0 = core.now; q.r = Y.plan(4, from, Y.spotOf(q.k, q.m), q.m, known); list[#list + 1] = q; calm(math.min(5000, (core.now - t0) * 7)); if i % 6 == 0 and looking() and core.now - lastBuild > 400 then lastBuild = core.now; build() end end
end
local wish = false
every(20, function(t)
  if not game.inside then co = nil; return end; P, U, Y, T = use("places"), use("people"), use("way"), use("teleport"); if not P or not P.area() or not Y or core.nav.ready() ~= 1 then return end
  if co then local l = looking(); if l and not looks then build() end; looks = l; local ok, e = coroutine.resume(co); if not ok then co, busy = nil, false; error(e, 0) end; if coroutine.status(co) == "dead" then co, busy = nil, false; core.nav.drop(4); build() end return end
  local M = use("menu"); if M and M.isopen() then wish = true end
  if t - madeAt > 45000 and wish or sig == nil then local v = game.flags(FL); if not v then return end; for i, f in ipairs(FL) do fl[f] = v[i] end; sig = 1; madeAt = t; wish = false; busy = true; build(); co = coroutine.create(work) end
end)
on("enter", function() sig, co, list = nil, nil, {} end)
on("got", function(m) if m.t == "boss" or m.gate then madeAt = -1e9; wish = true end end); on("opened", function() madeAt = -1e9; wish = true end)
on("section", function(id) if id == "path" then wish = true end end)
local function again() if P and sig and game.inside then build() end end; on("reached", again); on("looked", again); on("path", again)      -- (another area, another way: what is optional can change)
api.list = function() return list, busy end
