-- Everybody with a story: where they are right now, what to do next with them, and what can go wrong. The steps are in data/stories.lua,
-- read live from the game's switches and from your bag. Nothing is named that you have not reached yet.
part {id = "stories", name = "People and their stories", about = "The section Quests on the map: where everybody is right now and what comes next with them.", order = 27}
local D = core.data("stories"); local ALL, AT = D.people, D.at
local P, U, Y, R
-- ---------- the conditions ("1008 !1004 1|2 i390 @m15_01", see data/stories.lua) ----------
local IDS, seen, parsed = {}, {}, {}
local function want(f) if f and not seen[f] then seen[f] = true; IDS[#IDS + 1] = f end end
local function parse(w)
  local q = parsed[w]; if q then return q end; q = {}
  for tok in w:gmatch("%S+") do local any = {}; for a in tok:gmatch("[^|]+") do local no, kind, v = a:match("^(!?)([@i]?)(.+)$"); if kind ~= "@" then v = tonumber(v) end; if kind == "" then want(v) end; any[#any + 1] = {no == "!", kind, v} end; q[#q + 1] = any end
  parsed[w] = q; return q
end
for _, p in ipairs(ALL) do
  for _, l in ipairs({p.dead or {}, p.angry or {}}) do for _, f in ipairs(l) do want(f) end end
  for _, q in ipairs(p.steps) do if q.w then parse(q.w) end; if q.met then parse(q.met) end; if type(q.be) == "table" then for _, b in ipairs(q.be) do if b[1] then parse(b[1]) end end end end
end
local lit, have, ready = {}, {}, false
local function reached(k) return R == nil or R.has(k) end
local function is(w)
  if not w then return true end
  for _, any in ipairs(parse(w)) do local ok = false
    for _, a in ipairs(any) do local v; if a[2] == "@" then v = reached(a[3]) == true elseif a[2] == "i" then v = (have[a[3]] or 0) > 0 else v = lit[a[3]] == true end; if v ~= a[1] then ok = true; break end end
    if not ok then return false end
  end
  return true
end
-- the step somebody is at: the first of the list that fits
local function step(p)
  for _, f in ipairs(p.dead or {}) do if lit[f] then return nil, "dead" end end; for _, f in ipairs(p.angry or {}) do if lit[f] then return nil, "angry" end end
  for i, q in ipairs(p.steps) do if is(q.w) then return q, i end end
end
local function careful(q) if type(q.be) ~= "table" then return q.be end; for _, b in ipairs(q.be) do if is(b[1]) then return b[2] end end end
-- ---------- where ----------
local function area(k) return P and P.atlas[k] and P.atlas[k].name or "" end
-- area, their mark there, and false when you are there and they are not
local function place(ent, k, x, y, z, sign)
  local m = ent ~= 0 and U and U.find(ent) or nil; if m and m.here and m.at then return m.area, m, true end
  local a = AT[ent]; if not k and a then k, x, y, z = a[1], a[2], a[3], a[4] end; if not k then return end
  if m and not sign and U.loaded(k) then return k, nil, false end
  return k, {n = "", t = "npc", at = {x, y, z}, i = 1, ent = ent, person = true}, true
end
local function where(p, q)
  if not q.at then return q.k, nil, q.k and false end
  local k, m, there = place(q.at[1], q.at[2], q.at[3], q.at[4], q.at[5], q.sign or q.at[1] == 0); if m and m.n == "" then m.n = p.n end; return k, m, there
end
-- a thing you still need: its mark in an area you have reached, where you are first
local function seek(name)
  local here, best, bk, bv = P.area(), nil, nil, nil
  for k, A in pairs(P.atlas) do if reached(k) then if P.refresh and not A.read then P.refresh(k) end
    for _, m in ipairs(A.marks) do if not m.done and (m.there or not A.read) then local fit = m.n:gsub("^%d+x ", "") == name; for _, x in ipairs(m.more or {}) do fit = fit or x:gsub("^%d+x ", "") == name end
      if fit then local v = (k == here and "0" or "1") .. k .. ("%04d"):format(m.i or 0) .. tostring(m.f); if not bv or v < bv then best, bk, bv = m, k, v end end end end end end
  return bk, best
end
-- ---------- what is written there ----------
local function dot(s) return s:find("[%.%?!]$") and s or s .. "." end
local IN = {chest = "in a chest", mimic = "in a mimic", drop = "an enemy has it", lizard = "a lizard has it"}
local function need(q)
  local n = q.need; if not n then return end; local id, name, how, many, other, too = n[1], n[2], n[3], n[4] or 1, n[5], n[6]; local got = have[id] or 0; local s = (many > 1 and many .. "x " or "") .. name
  if got >= many then return {lab = "What you need", s = s .. ". You have " .. (many > 1 and "them." or "it.")} end
  if other and (have[other] or 0) > 0 then return {lab = "What you need", s = "The " .. too .. " works here, and you have it."} end
  s = s .. (too and " or " .. too or "") .. "."; if many > 1 and got > 0 then s = s .. " You have " .. got .. "." end
  local at, m = seek(name); if m then local w = m.t == "boss" and m.n .. " has it" or IN[m.t]; return {lab = "What you need", s = s .. " There is one in " .. area(at) .. (w and ", " .. w or "") .. "."}, {at, m, name} end
  return {lab = "What you need", s = s .. (how and " " .. how:sub(1, 1):upper() .. how:sub(2) .. "." or got == 0 and " You don't have it yet." or "")}
end
local STATE = {wait = {"Later", "dim"}, done = {"Done", "green"}, over = {"Over", "faint"}}
local LAB = {wait = "What comes next", done = "Done", over = "How it ended", free = "What they do for you"}
local function text(p)
  local q, why = step(p); local o = {p = p, q = q, why = why}
  if not q then
    o.met = true; if why == "dead" then o.over = true; o.state = {"Dead", "faint"}; o.body = {{s = "Dead, so this story is over."}}
    else for _, w in ipairs(p.steps) do local m = w.at and U and U.find(w.at[1]); if m and m.here and m.at then o.k, o.m, o.there = m.area, m, true; break end end      -- (the game has forgotten how far the story was: only where they really stand)
      o.state = {"Angry with you", "red"}; o.body = {{s = "Hates you because you hit too often. Oswald of Carim in the Undead Parish can forgive that for souls."}} end
    return o
  end
  o.k, o.m, o.there = where(p, q); if q.met == nil then o.met = q.w ~= nil else o.met = q.met and is(q.met) end; o.over = q.st == "over"
  o.state = q.trap and {"Be careful", "ember"} or not q.st and {"Next step", "gold"} or STATE[q.st]
  local b = {{lab = LAB[q.st] or "What to do now", s = dot(q.s), now = q.st == nil}}; local function put(x) if x then b[#b + 1] = x end end
  if q.at and o.there == false and not q.st then put {s = "Not there yet. Rest at a bonfire, then look again."} end
  local n, go = need(q); put(n); if q.go and not go then local k, m = place(q.go[1]); if k and m and reached(k) then if m.n == "" then m.n = q.go[2]:sub(1, 1):upper() .. q.go[2]:sub(2) end; go = {k, m, q.go[2]} end end; o.go = go
  if q.get then put {lab = "What you get", s = dot(q.get)} end; o.be = careful(q); if o.be then put {lab = "Be careful", s = dot(o.be), col = "red"} end
  o.body = b; return o
end
local BY = {}; for _, p in ipairs(ALL) do BY[p.n] = p end
-- the line to somebody, by name, or to a certain number of them (the shops ask that way)
local function lead(who, ent)
  local p = type(who) == "table" and who or BY[who]; if not Y then return false, "The part Line to a marker is off" end
  if ent then local k, m = place(ent); if not m then return false, who .. " isn't there right now" end; if m.n == "" then m.n = who end; Y.set(k, m); core.emit("say", "Line to " .. who); return true end
  if not p then return false, tostring(who) .. " can't be found" end
  local o = text(p); if type(who) == "table" and o.go then Y.set(o.go[1], o.go[2]); core.emit("say", "Line to " .. o.go[3] .. ", for " .. p.n); return true end
  if o.k and not reached(o.k) then return false, p.n .. " is in an area you have not reached yet" end; if not o.m then return false, p.n .. " isn't there right now" end
  Y.set(o.k, o.m); core.emit("say", "Line to " .. p.n); return true
end
api.lead, api.all, api.step = lead, ALL, step
local function sum(o) local t = {o.go and o.go[1] .. tostring(o.go[2].f or o.go[2].ent) or "", (o.k or "-") .. (o.m and (o.m.live and "L" or "H") or o.there == false and "0" or "-"), o.state and o.state[1] or "", o.met and "m" or "", o.k and reached(o.k) and "r" or ""}; for _, b in ipairs(o.body) do t[#t + 1] = b.s end return table.concat(t, "|") end
local sig, was = nil, {}
local WHAT, first = {}, {}; for e, m in pairs(core.data("people").people) do if not first[m.n] or e < first[m.n] then first[m.n] = e; WHAT[m.n] = {m.w ~= "" and m.w or nil, m.t} end end      -- what they are where you meet them first
local function build(all)
  rows.wipe(me); local here = P.area()
  table.sort(all, function(a, b) return a.p.n < b.p.n end)
  for _, o in ipairs(all) do local p = o.p; local name, w = p.n, WHAT[p.n] or {}; local plain = {}; for i, b in ipairs(o.body) do if b.col ~= "red" then plain[#plain + 1] = (i > 1 and b.lab and b.lab .. ": " or "") .. b.s end end
    rows.add {page = "people", group = o.k and "Where they are, and what to do" or "Not there right now", id = p.id, kind = "do", verb = (o.m or o.go) and "line there" or "look", back = o.m ~= nil or o.go ~= nil, what = o.go and "Line to " .. o.go[3] or nil, name = name, note = function() return o.k and reached(o.k) and area(o.k) or o.state and o.state[1] or "" end,
      about = table.concat(plain, " "), warn = o.be and dot(o.be) or nil, run = function() return lead(p) end, k = o.k, m = o.m, at = o.m and o.m.at, icon = w[2] == "merchant" and "merchant" or "npc", sub = w[1], short = w[1],
      status = o.k and (o.there == false and {"Not there right now", "dim"} or o.k == here and {"Here right now", "green"} or {"In " .. area(o.k), "dim"}) or nil, state = o.state, body = o.body, met = o.met, over = o.over}
  end
  rows.changed = true
end
local function carry() local b = bag.read(); if not b then return end; local t = {}; for _, r in ipairs(b) do if r.kind == bag.GOODS then t[r.id] = (t[r.id] or 0) + r.n end end; have = t end
local function look()
  if not game.inside then return end; P, U, Y, R = use("places"), use("people"), use("way"), use("reached"); if not P then return end
  local v = game.flags(IDS); if not v then return end; for i in ipairs(IDS) do if v[i] == nil then return end end; for i, f in ipairs(IDS) do lit[f] = v[i] end
  carry(); ready = true
  local all, s, news = {}, {P.area() or ""}, {}; for _, p in ipairs(ALL) do local o = text(p); all[#all + 1] = o; s[#s + 1] = sum(o)
    -- somebody went on to the next step while you play: say it once, and only about people you know
    local now = o.q or false; if was[p.id] ~= nil and was[p.id] ~= now and o.q and (not o.q.st or o.q.st == "wait") and (o.met or o.k and reached(o.k)) then news[#news + 1] = o end; was[p.id] = now end
  s = table.concat(s, "\n"); if s == sig then return end; sig = s; build(all)
  if #news > 0 and #news < 6 then local n = {}; for i, o in ipairs(news) do n[i] = o.p.n end; local k = #news == 1 and news[1].k; core.emit("say", table.concat(n, ", ") .. ": " .. (k and reached(k) and k ~= P.area() and area(k) .. ". " or "") .. (rows.taken.people and "See Quests on the map" or "See People in the menu"), false, 5000) end
end
api.look = look
every(1500, look)
on("enter", function() sig, was, ready = nil, {}, false; after(1200, look) end)
