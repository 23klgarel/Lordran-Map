-- Which bosses belong to the main path, which bosses and areas are optional (data/path.lua). The section Your Path and the cards on the map ask here.
part {id = "path", name = "Main path and optional", about = "Knows what you have to do to finish the game, and what is optional.", order = 27, always = true}
local D = core.data("path"); local P, R
local STEP, SKIP, fl = {}, {}, {}                         -- switch of a boss -> its step; switches that make a step needless
local function each(v) return type(v) == "table" and v or {v} end
for _, s in ipairs(D.main) do for _, f in ipairs(each(s[3])) do STEP[f] = s end; if s.skip and fl[s.skip] == nil then fl[s.skip] = false; SKIP[#SKIP + 1] = s.skip end end
-- the switches the endings ask for
local function need(w) for a in tostring(w or ""):gmatch("[^%s|!]+") do local f = tonumber(a); if f and fl[f] == nil then fl[f] = false; SKIP[#SKIP + 1] = f end end end
for _, E in ipairs(D.ends or {}) do for _, w in ipairs({E.show or "", E.no or "", E.any or "", E.seen or ""}) do need(w) end
  for _, q in ipairs(E) do need(q.ok); for _, t in ipairs(q.go or {}) do need(t[1]) end; for _, t in ipairs(q.say or {}) do need(t[1]) end; for _, f in ipairs(q.count or {}) do need(f) end end end
local at; local function find(f)                          -- switch -> area and marker of a boss: looked for once, the list of an area never changes
  if not at then P = use("places"); if not P then return nil end; at = {}; for k, a in pairs(P.atlas) do for _, m in ipairs(a.marks) do if m.t == "boss" and m.f then at[m.f] = {k, m} end end end end
  local q = at[f]; if not q then return nil end; if not P.atlas[q[1]].read then P.refresh(q[1]) end; return q[1], q[2]
end
api.find = find
local function has(k) R = use("reached"); return not R or R.has(k) end
-- nobody needs this step any more, although it isn't done: the door behind it stands open already
function api.needless(s) return s.skip ~= nil and fl[s.skip] == true end
-- the boss a step leads to. With two ways: the one that is beaten, else the one whose area you have reached last on the list, else the first
function api.boss(s) local l = each(s[3]); local k, m; for i, f in ipairs(l) do local a, b = find(f); if b and (not m or b.done or not m.done and has(a) and not has(k)) then k, m = a, b end end return k, m end
-- "main", "side", or nil for everything that is no boss
function api.kind(m)
  if not m or m.t ~= "boss" then return nil end; local s = STEP[m.f]; if not s then return "side" end; if m.done then return "main" end
  if api.needless(s) then return "side" end; if s.any then for _, f in ipairs(each(s[3])) do local _, q = find(f); if q and q ~= m and q.done then return "side" end end end
  return "main"
end
function api.word(m) local k = api.kind(m); if not k then return nil end; return D.word and D.word[m.f] or k == "main" and "Main path" or "Optional", k end
local function gives(m) local t = {}; for _, s in ipairs(m.more or D.gives and D.gives[m.f] or {}) do t[#t + 1] = s end; if m.tail and not m.tailgot then t[#t + 1] = m.tail .. " (cut off the tail)" end return t end
local function listed(t) if #t < 2 then return t[1] or "" end return table.concat(t, ", ", 1, #t - 1) .. " and " .. t[#t] end
local function drops(m) local t = gives(m); return #t > 0 and "Drops " .. listed(t) .. "." or m.souls and m.souls > 0 and "Gives you " .. m.souls .. " souls." or nil end

-- the rows of the optional things. add and lead: how the page "What now" makes a row and a line; rowOf: marker -> the row where that page writes down what it knows about the way; tip: switch -> a hint
function api.side(add, lead, rowOf, tip)
  P = use("places"); if not P then return end; local B = use("book"); local L, F, one = {}, {}, {}
  local function onlyMap() return not rows.taken.now end
  for k, q in pairs(D.side) do local a = P.atlas[k]; if a then      -- (an area the game still keeps secret, the Untended Graves: found when its bonfire burns)
    if has(k) and not (B and B.skip and B.skip(k)) then L[#L + 1] = {k = k, a = a, q = q} else local n = {}; for _, to in ipairs(q.near or {}) do n[#n + 1] = to end
      if #n == 0 then for from, b in pairs(P.atlas) do for _, e in ipairs(b.ex or {}) do if e.to == k then n[#n + 1] = from; break end end end; table.sort(n) end
      for _, from in ipairs(n) do if has(from) then F[from] = (F[from] or 0) + 1; break end end end end end
  table.sort(L, function(x, y) return x.a.name < y.a.name end)
  for _, o in ipairs(L) do local k, a, q = o.k, o.a, o.q; if not a.read then P.refresh(k) end
    local boss, home = {}, {}; for _, m in ipairs(a.marks) do if m.t == "boss" and (m.there or m.done) and not (D.mini and D.mini[m.f]) then boss[#boss + 1] = m; home[m] = {body = {}}; rowOf[m] = home[m] end end
    table.sort(boss, function(x, y) if (x.done == true) ~= (y.done == true) then return not x.done end return x.n < y.n end)
    local function first() for _, m in ipairs(boss) do if not m.done then return m end end end
    local function dead() local n = 0; for _, m in ipairs(boss) do if m.done then n = n + 1 end end return n end
    local r = add("Optional areas", "o" .. k, a.name, nil, "You can finish the game without this area.", nil, function() local m = first(); if not m then return false, "Nothing to lead to" end return lead(k, m)() end)
    r.k, r.area, r.icon, r.first, r.hidden, r.what, r.sub = k, k, #boss > 0 and "boss" or "door", first, onlyMap, "Line to the boss", q.dlc and "From the add-on" or nil; r.status = {"Optional area", "gold"}
    r.state = function() local left = (a.all or 0) - (a.got or 0); if #boss == 0 then return left > 0 and {left .. " things left", "dim"} or {"All found", "green"} end; local n = dead(); return {"Bosses " .. n .. " of " .. #boss, n == #boss and "green" or n > 0 and "gold" or "dim"} end
    r.items = function()
      local t = {}; if #boss > 0 then t[1] = {head = #boss == 1 and "Boss" or "Bosses"} end
      for _, m in ipairs(boss) do local s = {}; for _, b in ipairs(m.done and {} or home[m].body) do if b.s and b.s ~= "" then s[#s + 1] = (b.lab and b.lab .. ": " or "") .. b.s end end
        t[#t + 1] = {key = "o" .. k .. tostring(m.f), name = m.n, icon = "boss", how = m.done and "f" or "", dim = m.done, k = k, at = m.at, m = m, state = m.done and {"Defeated", "green"} or {"Still alive", "red"}, about = table.concat(s, " ")} end
      local why = {}; for _, m in ipairs(boss) do if not m.done then local s = drops(m); if s then why[#why + 1] = (#boss > 1 and m.n .. ": " or "") .. s end; local w = D.why and D.why[m.f] or tip and tip(m.f); if w and w ~= "" then why[#why + 1] = w end end end
      local left = (a.all or 0) - (a.got or 0); if left > 0 then why[#why + 1] = left == 1 and "One thing you have not found yet." or left .. " things you have not found yet." end; if q.why then why[#why + 1] = q.why end
      if #why > 0 then t[#t + 1] = {head = "Why go there"}; for _, s in ipairs(why) do t[#t + 1] = {say = s} end else t[#t + 1] = {say = "You have everything from here."} end
      return t end end
  local n = {}; for from in pairs(F) do n[#n + 1] = from end; table.sort(n, function(x, y) return P.atlas[x].name < P.atlas[y].name end)
  for _, from in ipairs(n) do local c, near = F[from], P.atlas[from].name; local r = add("Optional areas", "u" .. from, c == 1 and "An area not found yet" or c .. " areas not found yet", "Near " .. near, "", nil, nil)
    local s = #near > 28 and (near:match("^(.-) and ") or near:match("^(.-) & ")) or near; r.mark, r.icon, r.hidden, r.state = "what", false, onlyMap, {"Near " .. s, "dim"}; r.body = {{s = (c == 1 and "Somewhere near " .. near .. " a way leads to an area you don't need to finish the game. Its name shows up once you have been there." or "Somewhere near " .. near .. " ways lead to areas you don't need to finish the game. Their names show up once you have been there.")}} end
  -- single optional bosses in areas of the main path
  for k, a in pairs(P.atlas) do if not D.side[k] then for _, m in ipairs(a.marks) do if m.t == "boss" and (m.there or m.done) and not (D.mini and D.mini[m.f]) and api.kind(m) == "side" then one[#one + 1] = {k = k, a = a, m = m} end end end end
  table.sort(one, function(x, y) if (x.m.done == true) ~= (y.m.done == true) then return not x.m.done end; if x.a.name ~= y.a.name then return x.a.name < y.a.name end return x.m.n < y.m.n end)
  for _, o in ipairs(one) do local k, m = o.k, o.m; local s = STEP[m.f]
    local r = add("Optional bosses", "x" .. tostring(m.f), m.n, m.done and "done" or nil, "You can finish the game without this boss.", nil, not m.done and lead(k, m) or nil); r.k, r.m, r.icon, r.sub, r.hidden = k, m, "boss", o.a.name, onlyMap; r.how, r.dim = m.done and "f" or "", m.done
    r.state = m.done and {"Defeated", "green"} or nil; r.short = not m.done and o.a.name or nil; r.status = m.done and {"Defeated", "green"} or {api.word(m), "gold"}; r.body = {}
    local why = drops(m); local w = D.why and D.why[m.f] or tip and tip(m.f) or nil; if s then w = api.needless(s) and "You don't need it any more, the way behind it is open already." or "You came in the other way already." end
    if why then r.body[1] = {lab = "Why go there", s = why} end; if w and w ~= "" then r.body[#r.body + 1] = {lab = not why and "Good to know" or nil, s = w} end; if not m.done then rowOf[m] = r end end
end

-- ---------- the endings ----------
-- "1 !2 3|4 @m20_21": all of them. ! = off, | = one of them is enough, @ = you have been in this area
local function is(w)
  for tok in tostring(w or ""):gmatch("%S+") do local hit = false
    for a in tok:gmatch("[^|]+") do local no, area, v = a:match("^(!?)(@?)(.+)$"); local on; if area == "@" then on = has(v) else on = fl[tonumber(v)] == true end; if on == (no == "") then hit = true end end
    if not hit then return false end end
  return true
end
api.is = is
-- one group for each ending you know about, step by step. A step whose place you have not reached stands there without the name of the place
function api.ends(add, lead)
  P = use("places"); if not P then return end
  for _, E in ipairs(D.ends or {}) do if is(E.show) then
    local any, seen = E.any and is(E.any), E.seen and is(E.seen)
    if E.no and is(E.no) then local r = add(E.g, E.id .. "no", "Not in this journey any more", nil, E.lost); r.last, r.mark, r.short, r.body = true, "no", "", {{s = E.lost}}
    else for i, q in ipairs(E) do
      local ok = any or q.ok ~= nil and is(q.ok)
      local k, m, spot; for _, t in ipairs(q.go or {}) do if not k and is(t[1]) then local a, b = t[2], nil; if t.boss then a, b = find(t.boss) end; if a and has(a) then k, m = a, b; if t[3] then spot = {n = t[6], name = E.id .. i, t = "key", at = {t[3], t[4], t[5]}, i = 1, goal = true} end end end end
      local far = not ok and not k and q.far ~= nil; local s = far and "In an area you have not reached yet." or q.s; if not far then for _, t in ipairs(q.say or {}) do if is(t[1]) then s = t[2]; break end end end
      local n; if q.count and not ok then n = 0; for _, f in ipairs(q.count) do if fl[f] then n = n + 1 end end end
      local r = add(E.g, E.id .. i, far and q.far or q.n, ok and "done" or nil, s, nil, not ok and (m or spot) and lead(k, m or spot) or nil)
      r.last, r.k, r.m, r.at, r.icon, r.sub, r.short = true, k, m, spot and spot.at, m and "boss" or nil, k and P.atlas[k].name, n and n .. " of " .. #q.count or ""; r.mark, r.body = (ok or seen) and "ok" or "next", {{s = s}}
      r.status = any and i == #E and {"An ending is done", "green"} or ok and {"Done", "green"} or seen and {"You have seen this one", "green"} or nil
      if i == #E then if any then r.body = {{s = E.which}} end; if E.after then r.body[2] = {lab = "Good to know", s = E.after} end end
    end end end end
end
every(4000, function() if #SKIP == 0 or not game.inside then return end; local v = game.flags(SKIP); if not v then return end; local new = false; for i, f in ipairs(SKIP) do local on = v[i] == true; if fl[f] ~= on then fl[f] = on; new = true end end; if new then core.emit("path") end end)
on("leave", function() for _, f in ipairs(SKIP) do fl[f] = false end end)
