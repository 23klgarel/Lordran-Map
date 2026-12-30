-- The sections on top of the big map: Area Map, Quests, Your Path, Collection, Map Settings. L1 and R1 go from one to the next.
-- The map keeps the controller and asks here first. What the pages show comes from the rows (core/rows.lua) that the other parts hand in, so nothing is written twice.
-- Rule for all of them: only what belongs to an area you have reached (parts/reached.lua). Without this part the map is as before, and its pages are in the menu.
part {id = "sections", name = "Sections on the map", about = "Quests, Your Path, Collection and Map Settings on top of the big map. L1 and R1 switch. Off: they are pages of this menu.", order = 41}
local px, c, d, H = ui.px, ui.c, ui.d, core.H
local W, HH = ui.w, ui.h
local max, min, floor, abs = math.max, math.min, math.floor, math.abs
local P, R, U, Y, M                                       -- the parts "places", "reached", "people", "way" and "map"
rows.taken = {people = true, now = true, all = true, map = true}; rows.changed = true; atend(function() rows.taken = {}; rows.changed = true end)      -- these pages are here now, not in the menu
local TABS = {{"map", "Area Map"}, {"quests", "Quests"}, {"path", "Your Path"}, {"all", "Collection"}, {"set", "Map Settings"}}
local BAR = px(66)
local PW, PH = min(px(1500), W - px(60)), min(px(892), HH - px(188))
local LW, ROW, HEAD = floor(PW * .3734), px(45), px(44)
local INK = ui.rgb(20, 17, 14)
local bar, page
local at, open, came = 1, false, 0
local S = {}                                              -- what each page remembers: list, chosen row, how far it is scrolled
for _, t in ipairs(TABS) do S[t[1]] = {id = t[1], list = {}, scroll = 0, goal = 0, iscroll = 0, igoal = 0, ds = 0, dh = 0, isel = {}} end
local stamp, lookAgain = nil, false
local goalOf = {}                                         -- row -> the goal it has set, so its row can say so
local known = {}                                          -- people you have seen on the page while you play
local fresh, news = {}, false                             -- what is new on the page Quests since you looked last
local function sec() return S[TABS[at][1]] end
local function area(k) return k and P and P.atlas[k] and P.atlas[k].name or "" end
local function has(k) if not k then return false end; if not R then return true end; return R.has(k) end

-- ---------- writing ----------
local cut, cutN = {}, 0
local function fit(s, w, z, b)                            -- a name that is too long ends with three dots
  if (d.size(s, z, b) or 0) <= w then return s end; local id = s .. "|" .. floor(w) .. "|" .. z .. tostring(b); if cut[id] then return cut[id] end
  local t = {}; for ch in s:gmatch(utf8.charpattern) do t[#t + 1] = ch end
  local r; repeat t[#t] = nil; r = table.concat(t):gsub("[%s,.]+$", "") .. "…" until #t < 4 or (d.size(r, z, b) or 0) <= w
  if cutN > 800 then cut, cutN = {}, 0 end; cut[id] = r; cutN = cutN + 1; return r
end
local function lines(s, x, y, w, z, col, b) for _, t in ipairs(d.wrap(s, w, z, b)) do d.text(t, x, y, z, col, b); y = y + floor(z * 1.42) end return y end
-- small round signs: done, this is next, still to come
local function sign(how, x, y)
  local r = px(12)
  if how == "ok" then d.disc(x, y, r, c.green, 1); d.line(x - px(5), y + px(.5), x - px(1.5), y + px(4), INK, px(2.4)); d.line(x - px(1.5), y + px(4), x + px(5.5), y - px(4), INK, px(2.4))
  elseif how == "now" then d.disc(x, y, r, c.gold, 1); d.line(x - px(6), y, x + px(2), y, INK, px(2.4)); d.poly({x + px(.5), y - px(5), x + px(6.5), y, x + px(.5), y + px(5)}, INK, 1)
  elseif how == "what" then d.text("?", x, y - px(13), px(18), c.dim, true, "c")
  elseif how == "no" then d.line(x - px(5), y - px(5), x + px(5), y + px(5), c.red, px(2.4)); d.line(x - px(5), y + px(5), x + px(5), y - px(5), c.red, px(2.4))
  else d.ring(x, y, r - px(1), c.off, px(2), 1) end
end
local function progress(x, y, w, a, b, t, me) d.box(x, y, w, px(6), me and INK or c.off, 1, px(3)); local q = b > 0 and a / b * (t or 1) or 0; if q > 0 then d.box(x, y, max(px(4), w * q), px(6), a >= b and c.green or c.gold, 1, px(3)) end end
local function group(s) return s:upper() end

-- ---------- what the pages show ----------
-- a row: {head = "text"} or {key, name, icon, how, mark, note, ncol, bar = {a, b}, new, dim, k, at, m, run, part, sub, status = {text, colour}, body = {{lab, s, col, now}}, items = function}
local function isGoal(e) if not Y or not Y.goal() then return false end; return e.m ~= nil and Y.is(e.m) or goalOf[e.key] ~= nil and goalOf[e.key] == Y.goal() end
local function entry(r)
  local body = r.body; if not body then body = {{s = type(r.about) == "function" and r.about() or r.about or ""}}; if r.warn then body[2] = {lab = "Be careful", s = r.warn, col = "red"} end end
  local m, state, icon = r.m, r.state, r.icon; if r.first then m = r.first() end; if type(state) == "function" then state = state() end; if icon == nil then icon = "pin" end      -- (icon false: none)
  return {key = r.key, name = r.title or r.name, icon = icon, how = r.how, dim = r.dim, mark = r.mark, note = r.short or (not state and r.note and r.note()) or nil, state = state, k = r.k, at = r.at or m and m.at, m = m, run = r.back and (not r.first or m) and r.run or nil, part = r.part, sub = r.sub, status = r.status, body = body, row = r,
    area = r.area, card = r.area ~= nil, items = r.items, what = r.what}
end
local function each(id) local t = {}; for _, r in ipairs(rows.list) do if r.page == id and not r.old and not (r.hidden and r.hidden()) then t[#t + 1] = r end end return t end

function S.quests.build()
  local here, by, names, away, over, out = P.area(), {}, {}, {}, {}, {}
  for _, r in ipairs(each("people")) do local e = entry(r)
    if r.over then e.dim = true; if r.met or known[r.key] then over[#over + 1] = e end
    elseif r.k and has(r.k) then known[r.key] = true; if not by[r.k] then by[r.k] = {}; if r.k ~= here then names[#names + 1] = r.k end end; local t = by[r.k]; t[#t + 1] = e
    elseif r.met or known[r.key] then
      if r.k then e.k, e.at, e.m, e.run, e.status = nil, nil, nil, nil, nil; e.state = {"Moved on", "dim"}; e.body = {{s = "Went on to an area you have not reached yet. You meet again there."}} end      -- where to is not told
      away[#away + 1] = e end
    e.new = fresh[r.key]
  end
  local function put(title, t) if #t == 0 then return end; table.sort(t, function(a, b) local x, y = a.state and a.state[2] == "gold" or false, b.state and b.state[2] == "gold" or false; if x ~= y then return x end return a.name < b.name end); out[#out + 1] = {head = title}; for _, e in ipairs(t) do out[#out + 1] = e end end
  put("Here: " .. area(here), by[here] or {}); table.sort(names, function(a, b) return area(a) < area(b) end); for _, k in ipairs(names) do put(area(k), by[k]) end
  put("Not here right now", away); put("Their story is over", over); return out
end
S.quests.foot = "New people show up here once you reach their area."
S.quests.empty = {"Nobody yet", "People show up here once you reach their area."}

local PLACE = {["Main path"] = 1, ["Optional areas"] = 2, ["Optional bosses"] = 3}
function S.path.build()
  local out, by, order, l = {}, {}, {}, {}; for pass = 1, 2 do for _, r in ipairs(each("now")) do if (r.last == true) == (pass == 2) then l[#l + 1] = r end end end      -- the endings come last
  for _, r in ipairs(l) do if r.always or (r.k == nil or has(r.k)) and (not r.show or r.show()) then local g = r.group or ""; if not by[g] then by[g] = {}; order[#order + 1] = g end; local t = by[g]; t[#t + 1] = entry(r) end end
  local place = {}; for i, g in ipairs(order) do place[g] = PLACE[g] or 10 + i end; table.sort(order, function(a, b) return place[a] < place[b] end)
  for _, g in ipairs(order) do out[#out + 1] = {head = g}; for _, e in ipairs(by[g]) do out[#out + 1] = e; if e.mark == "now" then S.path.first = e.key end end; if g == "Main path" then out[#out + 1] = {hint = "More steps show up as you get further."} end end
  return out
end
S.path.part, S.quests.part = "now", "stories"
S.path.foot = "You can finish the game without the optional ones."
S.path.empty = {"One moment", "Your path is being worked out."}

-- everything of one area that is still open
local FROM = {chest = "In a chest", mimic = "In a mimic", drop = "An enemy drops it", lizard = "A lizard has it", estus = "Makes your Estus better"}
local function areaItems(k)
  local a, left, later, boss, fire = P.atlas[k], {}, {}, {}, {}
  for _, m in ipairs(a.marks) do local e = {key = k .. tostring(m.f or m.n) .. #left + #later, name = m.n, icon = m.t, k = k, at = m.at, m = m}
    if m.t == "bonfire" then if m.there and not m.done then e.how = ""; e.about = "Not lit yet."; fire[#fire + 1] = e end
    elseif m.t == "boss" then if m.there or m.done then e.how = m.done and "f" or ""; e.dim = m.done; e.state = m.done and {"Defeated", "green"} or {"Still alive", "red"}; e.about = m.more and "Drops: " .. table.concat(m.more, ", ") or m.w or ""; boss[#boss + 1] = e end
    elseif not m.gate and not m.done then
      e.note = FROM[m.t]; e.about = (m.w and m.w ~= "" and m.w .. ". " or "") .. (m.h and m.h ~= "" and m.h .. ". " or "") .. (m.more and (m.t == "drop" and "Also: " or "With it: ") .. table.concat(m.more, ", ") .. ". " or "") .. (m.wait and "Only " .. m.wait .. "." or "")
      if m.there then left[#left + 1] = e elseif m.wait then e.note = "Comes later"; e.dim = true; later[#later + 1] = e end end
  end
  table.sort(boss, function(x, y) if x.m.done ~= y.m.done then return not x.m.done end return x.name < y.name end); table.sort(left, function(x, y) if x.m.i ~= y.m.i then return (x.m.i or 0) > (y.m.i or 0) end; if x.icon ~= y.icon then return x.icon < y.icon end return x.name < y.name end)
  local out = {}; local function put(title, t) if #t > 0 then out[#out + 1] = {head = title}; for _, e in ipairs(t) do out[#out + 1] = e end end end
  put("Bosses", boss); put("Bonfires you have not lit", fire); put("Still there: " .. #left, left); put("Comes later", later); return out
end
function S.all.build()
  local out, here = {}, P.area(); local g, a, bd, bs, fl, fs, n = 0, 0, 0, 0, 0, 0, 0; local L = R and R.list() or {}
  local B = use("book"); local function skip(k) return B ~= nil and B.skip ~= nil and B.skip(k) end
  for k in pairs(P.atlas) do if not skip(k) then n = n + 1 end; if not P.atlas[k].read then P.refresh(k) end end
  for k, A in pairs(P.atlas) do if not skip(k) then g, a, bd, bs = g + (A.got or 0), a + (A.all or 0), bd + (A.dead or 0), bs + (A.bosses or 0); local x, y = 0, 0; for _, m in ipairs(A.marks) do if m.t == "bonfire" and (m.there or m.done) then y = y + 1; if m.done then x = x + 1 end end end; A.lit, A.fires = x, y; fl, fs = fl + x, fs + y end end
  local all = a + bs + fs; local pc = all > 0 and floor((g + bd + fl) / all * 100) or 0
  out[1] = {head = "The whole game"}; out[2] = {key = "sum", name = "All together", icon = false, note = pc .. " %", ncol = "gold", bar = {g + bd + fl, all}, sum = {{"Things found", g, a}, {"Bosses beaten", bd, bs}, {"Bonfires lit", fl, fs}, {"Areas reached", #L, n}}}
  out[3] = {head = "Areas you have reached"}
  table.sort(L, function(p, q) if (p == here) ~= (q == here) then return p == here end return area(p) < area(q) end)
  for _, k in ipairs(L) do local A = P.atlas[k]; if A.fires and (A.all or 0) + (A.bosses or 0) + A.fires > 0 then
    out[#out + 1] = {key = "a" .. k, name = A.name, icon = false, note = (A.got or 0) .. " of " .. (A.all or 0), ncol = k == here and "gold" or nil, bar = {A.got or 0, A.all or 0}, area = k, items = function() return areaItems(k) end}
    if k == here then S.all.first = "a" .. k end end end
  local lists = B and B.lists and B.lists() or {}; if #lists > 0 then out[#out + 1] = {head = "Collections"} end
  for _, l in ipairs(lists) do out[#out + 1] = {key = "l" .. l.id, name = l.name, icon = false, note = l.have .. " of " .. l.all, bar = {l.have, l.all}, list = l, items = function()
    local t, far, odd = {}, 0, 0; for i, q in ipairs(l.items) do
      -- where it is belongs to an area you know, or to somebody you have met: else it is only counted
      local see = q.k == nil and q.who == nil and q.places == nil; if q.k then see = has(q.k) else for _, k in ipairs(q.places or {}) do see = see or has(k) end; see = see or q.who ~= nil and S.quests.who ~= nil and S.quests.who[q.who] == true end
      if q.unknown then odd = odd + 1 elseif see then t[#t + 1] = {key = l.id .. i, name = q.name, icon = q.icon, note = q.note or q.m and area(q.k) or nil, state = q.state, dim = q.dim, k = q.k, at = q.at or q.m and q.m.at, m = q.m, run = q.run, about = q.about or ""} else far = far + 1 end end
    if #t > 0 then table.insert(t, 1, {head = l.head or "Still missing"}) end
    if far > 0 then t[#t + 1] = {hint = far .. " more in places you have not reached yet, or from people you have not met."} end
    if odd > 0 then t[#t + 1] = {hint = odd .. " more, the game files don't say where they come from."} end; if l.hint and #t > 0 then t[#t + 1] = {hint = l.hint} end return t end} end
  return out
end
S.all.foot = "New areas show up here once you reach them."

local COLS = {{"Show on the map"}, {"Map", "Minimap"}, {}}
function S.set.build()
  local cols, seen, by, order = {{}, {}, {}}, {}, {}, {}
  for _, r in ipairs(each("map")) do local g = r.group or ""; if not by[g] then by[g] = {}; order[#order + 1] = g end; local t = by[g]; t[#t + 1] = {key = r.key, name = r.name, icon = r.icon, row = r} end
  local function put(i, g) if not by[g] or seen[g] then return end; seen[g] = true; local t = cols[i]; t[#t + 1] = {head = g}; for _, e in ipairs(by[g]) do t[#t + 1] = e end end
  for i, l in ipairs(COLS) do for _, g in ipairs(l) do put(i, g) end end; for _, g in ipairs(order) do put(3, g) end
  S.set.cols = cols; S.set.col = S.set.col or 1; S.set.row = S.set.row or {2, 2, 2}; return cols[1]
end

-- ---------- which row is chosen ----------
local function pick(s, i) s.sel = i; local e = s.list[i]; s.key = e and e.key; s.right = false; s.items = nil; s.ds = 0; s.iscroll, s.igoal = 0, 0 end
local function choose(s)
  local n; for i, e in ipairs(s.list) do if e.key and e.key == s.key then n = i end end
  if not n and s.first then for i, e in ipairs(s.list) do if e.key == s.first then n = i end end end
  if not n then for i, e in ipairs(s.list) do if e.key then n = i; break end end end
  local same = n and s.list[n].key == s.key; if same then s.sel = n else pick(s, n or 0) end; return same
end
local function tops(list) local y = 0; for _, e in ipairs(list) do e.top = y + (e.head and y > 0 and px(10) or 0); e.h = e.head and HEAD or e.hint and px(34) or e.say and px(33) or ROW; y = e.top + e.h end; list.height = y end
local function goTo(list, i, goal, view) local e = list[i]; if not e then return 0 end; local lo, hi = e.top - (i <= 2 and px(80) or px(60)), e.top + ROW + px(40); if lo < goal then goal = lo elseif hi > goal + view then goal = hi - view end return max(0, min(goal, max(0, (list.height or 0) - view))) end
local LVIEW, IVIEW = PH - px(34) - px(62), PH - px(150) - px(118)
local CARD = px(38)                                       -- the card of an optional area has a picture on top, its list starts lower
local function iview(e) return e and e.card and IVIEW - CARD or IVIEW end
local function wrapped(l) local t = {}; for _, q in ipairs(l) do if q.say then for _, s in ipairs(d.wrap(q.say, PW - LW - px(100), px(17.5))) do t[#t + 1] = {say = s} end else t[#t + 1] = q end end return t end
local function items(s)
  local e = s.list[s.sel]; if not e or not e.items then return nil end
  if not s.items then local l = wrapped(e.items()); tops(l); s.items = l; local n = s.isel[e.key]; if not (n and l[n] and l[n].key) then n = nil; for i, q in ipairs(l) do if q.key then n = i; break end end end; s.isel[e.key] = n; s.igoal = goTo(l, n or 0, s.igoal, iview(e)); if not n then s.right = false end end
  return s.items, s.isel[e.key]
end
local function build(keep)
  P, R, U, Y, M = use("places"), use("reached"), use("people"), use("way"), use("map"); if not P or not P.area() then return end
  local s = sec(); if not s.build then return end; if s.id == "all" and not S.quests.who then local w = {}; for _, r in ipairs(each("people")) do if r.k and has(r.k) then w[r.name] = true end end; S.quests.who = w end
  s.list = s.build(); if s.id == "set" then return end; tops(s.list); local right, ds, ig = s.right, s.ds, s.igoal; if choose(s) and keep then s.items = nil; s.right, s.ds, s.igoal = right, ds, ig; items(s) end; s.goal = goTo(s.list, s.sel, s.goal, LVIEW)
end
local function current(s) local e = s.list[s.sel]; if s.right then local l, n = items(s); return l and n and l[n] or nil, e end return e, e end

-- ---------- the right side: everything about the chosen row ----------
local function foot(e, x, w)
  local k = {}; if e and (e.run or e.k and e.m) and Y then k[1] = {"Square", isGoal(e) and "No line any more" or e.what or "Line to it"} end
  if e and e.area then k[#k + 1] = {"Cross", "Open its map"} elseif e and e.k and e.at then k[#k + 1] = {"Cross", "Show it on the map"} end; if #k == 0 then return end
  local y = PH - px(80); d.line(x, y, x + w, y, c.line, 1, .7); y = y + px(27); local z = px(14)
  for _, q in ipairs(k) do q[1] = pad.say(q[1]); local t = d.size(q[1], z, true); d.box(x, y - px(2), t + px(12), z + px(9), c.off, .9, px(5)); d.text(q[1], x + px(6), y, z, c.text, true); x = x + t + px(22); x = x + d.text(q[2], x, y - px(3), px(17), c.gold, true) + px(34) end
end
local function row(e, x, y, w, me, strong, grow)
  local cy, tx = y + px(21), x + px(14); local z = px(18)
  if e.mark then sign(e.mark, x + px(25), cy); tx = x + px(50) elseif e.icon and P then P.pin(e.icon, e.how or "", x + px(25), y + px(37), px(32), e.dim and .55 or 1); tx = x + px(50) end
  local right = x + w - px(16)
  if e.bar then progress(right - px(120), cy - px(2), px(120), e.bar[1], e.bar[2], grow, me); right = right - px(136) end
  local note, col, bold = e.note, c[e.ncol or "dim"], e.ncol ~= nil; if e.state then note, col, bold = e.state[1], c[e.state[2]] or c.dim, e.state[2] ~= "dim" end
  if isGoal(e) then d.disc(right - px(6), cy + px(1), px(6), ui.rgb(214, 234, 255), 1); d.disc(right - px(6), cy + px(1), px(4.4), ui.rgb(44, 122, 238), 1); right = right - px(22) end
  if note and note ~= "" then local n = fit(note, max(w * .44, right - tx - (d.size(e.name, z, true) or 0) - px(30)), px(15), bold); right = right - d.text(n, right, y + px(11), px(15), col, bold, "r") - px(14) end
  local s = fit(e.name, right - tx - (e.new and px(18) or 0), z, me); local t = d.text(s, tx, y + px(8), z, (e.dim or e.mark == "ok") and c.dim or c.text, me)
  if e.new then d.disc(tx + t + px(12), cy + px(1), px(4.5), c.ember, 1) end
end
local function list(s, l, sel, x, y, w, h, scroll, strong, grow, key)
  local moving, m = false, false; d.clip(x - px(2), y, w + px(4), h); local cur = l[sel]
  if cur then s[key], m = ui.glide(s[key], cur.top, s.dt, 45); moving = m; local q = y + s[key] - scroll; d.box(x, q, w, ROW - px(3), c.sel, strong and .95 or .45, px(8)); if strong then d.box(x, q + px(10), px(3), ROW - px(23), c.gold, 1, px(2)) end end
  for i, e in ipairs(l) do local q = y + e.top - scroll
    if q > y - ROW * 2 and q < y + h then
      if e.head then d.text(fit(group(e.head), w - px(20), px(13), true), x + px(12), q + px(17), px(13), c.gold, true)
      elseif e.hint then d.text(fit(e.hint, w - px(56), px(15)), x + px(50), q + px(6), px(15), c.faint)
      elseif e.say then d.text(e.say, x + px(14), q + px(4), px(17.5), c.text)
      else row(e, x, q, w, i == sel, strong, grow) end end
  end
  d.clip(); local over = (l.height or 0) - h                -- a list that goes on fades out at its edges
  local function fade(at, dir, a) if a > 0 then for i = 0, 11 do d.box(x - px(2), at + dir * i * px(3) - (dir < 0 and px(3) or 0), w + px(4), px(3), c.bg, a * (1 - i / 12) ^ 1.3) end end end
  if over > 0 then fade(y, 1, min(1, scroll / px(30))); fade(y + h, -1, min(1, (over - scroll) / px(30))) end
  if over > 0 then local t = h * h / l.height; d.box(x + w + px(5), y + (h - t) * scroll / (l.height - h), px(3), t, c.line, .95, px(2)) end
  return moving
end
local function title(e, x, y, w)
  local tx = x; if e.icon and P then P.pin(e.icon, e.how or "", x + px(38), y + px(86), px(88), 1); tx = x + px(94) end
  local two = e.sub and e.sub ~= "" or e.status; local ty = y + (two and px(2) or px(18)); d.text(fit(e.name, w - (tx - x), px(33), 3), tx, ty, px(33), c.text, 3); ty = ty + px(47)
  if e.sub and e.sub ~= "" then d.text(fit(e.sub, w - (tx - x), px(17)), tx, ty, px(17), c.dim); ty = ty + px(27) end
  if e.status then d.text(e.status[1], tx, ty, px(16), c[e.status[2]] or c.dim, true); ty = ty + px(25) end
  return max(y + px(100), ty + px(6))
end
local function about(s, e, x, y, w, h)
  local y0 = y; y = y - s.ds; d.clip(x - px(4), y0 - px(4), w + px(8), h)
  y = title(e, x, y, w)
  for _, b in ipairs(e.body or {}) do if b.s and b.s ~= "" then
    y = y + px(18); if b.lab then d.text(group(b.lab), x, y, px(13), c[b.col or "gold"], true); y = y + px(28) end
    if b.now then local l = d.wrap(b.s, w - px(44), px(18), true); local z = floor(px(18) * 1.42); local bh = #l * z + px(28); d.box(x, y, w, bh, c.sel, .95, px(10)); d.box(x, y + px(10), px(4), bh - px(20), c.gold, 1, px(2)); for i, t in ipairs(l) do d.text(t, x + px(22), y + px(12) + (i - 1) * z, px(18), c.text, true) end; y = y + bh
    else y = lines(b.s, x, y, w, px(17.5), b.dim and c.dim or c.text) end end end
  s.dh = y + s.ds - y0; d.clip(); if s.dh > h then local t = h * h / s.dh; d.box(x + w + px(12), y0 + (h - t) * s.ds / (s.dh - h), px(3), t, c.line, .95, px(2)) end
end
local function sum(e, x, y, w, grow)
  d.text("All together", x, y, px(33), c.text, 3); y = y + px(70)
  for _, q in ipairs(e.sum) do d.text(q[1], x, y, px(18), c.text); d.text(q[2] .. " of " .. q[3], x + w, y, px(18), c.gold, true, "r"); d.box(x, y + px(34), w, px(8), c.off, 1, px(4)); local f = q[3] > 0 and q[2] / q[3] * grow or 0; if f > 0 then d.box(x, y + px(34), max(px(8), w * f), px(8), q[2] >= q[3] and c.green or c.gold, 1, px(4)) end; y = y + px(78) end
end

-- ---------- Map Settings ----------
local function segments(r, x, y, on)                       -- all choices next to each other, the one that counts is lit
  local z = px(15); local t, w = {}, 0; for i, s in ipairs(r.list) do local n = d.size(tostring(s), z, true) + px(18); t[i] = n; w = w + n end; x = x - w
  d.box(x, y, w, px(28), INK, .75, px(7)); for i, s in ipairs(r.list) do local me = i == r.at(); if me then d.box(x + px(2), y + px(2), t[i] - px(4), px(24), c.gold, 1, px(6)) end; d.text(s, x + t[i] / 2, y + px(3), z, me and INK or on and c.text or c.dim, true, "c"); x = x + t[i] end
end
local function settings(s, x0, dt)
  local moving = false; local cw = floor((PW - px(56) - px(56)) / 3); local cur
  for i, col in ipairs(s.cols or {}) do local x, y = x0 + px(28) + (i - 1) * (cw + px(28)), px(20)
    for j, e in ipairs(col) do
      if e.head then y = y + (j > 1 and px(22) or 0); d.text(group(e.head), x + px(12), y + px(14), px(13), c.gold, true); y = y + HEAD - px(4)
      else local r = e.row; local me = s.col == i and s.row[i] == j; if me then cur = e; d.box(x, y, cw, ROW - px(3), c.sel, .95, px(8)); d.box(x, y + px(10), px(3), ROW - px(23), c.gold, 1, px(2)) end
        if r.kind == "switch" then local on, m = r.get(), nil; r.shown_, m = ui.glide(r.shown_, on and 1 or 0, dt, 50); moving = moving or m; d.toggle(x + px(14), y + px(11), r.shown_, 1); local tx = x + px(68)
          if e.icon == "enemy" then d.disc(x + px(82), y + px(21), px(7), ui.rgb(24, 10, 8), on and .9 or .4); d.disc(x + px(82), y + px(21), px(5.5), c.red, on and 1 or .4); tx = x + px(106) elseif e.icon and P then P.pin(e.icon, "", x + px(82), y + px(35), px(29), on and 1 or .4); tx = x + px(106) end
          d.text(fit(e.name, x + cw - px(12) - tx, px(18), me), tx, y + px(8), px(18), on and c.text or c.faint, me)
        elseif r.kind == "pick" then d.text(e.name, x + px(14), y + px(8), px(18), c.text, me); segments(r, x + cw - px(12), y + px(7), me)
        else d.text(e.name, x + px(14), y + px(8), px(18), c.text, me) end
        y = y + ROW end
    end end
  local y = PH - px(66); d.line(x0 + px(40), y, x0 + PW - px(40), y, c.line, 1, .7)
  if cur then local r = cur.row; local t = d.text(cur.name .. ".", x0 + px(40), y + px(19), px(17), c.text, true) + px(8); d.text(fit(pad.say(type(r.about) == "function" and r.about() or r.about or ""), PW - px(80) - t, px(17)), x0 + px(40) + t, y + px(19), px(17), c.dim) end
  return moving
end

-- ---------- one picture ----------
local tabAt = {}                                          -- where each name stands on the bar
local function paintBar(self, dt)
  local moving, m = false, false; d.box(0, 0, W, BAR, c.bg, .965); d.box(0, 0, W, BAR * .5, c.bg2, .35); d.line(0, BAR - 1, W, BAR - 1, c.line, 1, 1)
  local z, total = px(21), 0; for i, t in ipairs(TABS) do local w = d.size(t[2], z, 3) + px(60); tabAt[i] = w; total = total + w + px(6) end
  local x = floor((W - total) / 2); local kz = px(14); local function chip(s, x) local w = d.size(s, kz, true); d.box(x, BAR / 2 - px(13), w + px(14), px(26), c.off, 1, px(5)); d.text(s, x + px(7), BAR / 2 - px(11), kz, c.text, true) end
  chip(pad.say("L1"), x - px(58)); chip(pad.say("R1"), x + total + px(16))
  for i, t in ipairs(TABS) do local w = tabAt[i]
    if i == at then self.gx, m = ui.glide(self.gx, x, dt, 55); moving = moving or m; self.gw, m = ui.glide(self.gw, w, dt, 55); moving = moving or m
      local n, h = 24, max(1, floor(px(48) / 24)); for i = 0, 3 do for q = 0, n - 1 do d.box(self.gx + i * px(9), BAR - 1 - h * (q + 1), self.gw - 2 * i * px(9), h, c.gold, .046 * (1 - q / n) ^ 1.7) end end; d.box(self.gx + px(16), BAR - px(4), self.gw - px(32), px(4), c.gold, 1, px(2)) end
    x = x + w + px(6) end
  x = floor((W - total) / 2); self.on = self.on or {}
  for i, t in ipairs(TABS) do local w = tabAt[i]; self.on[i], m = ui.glide(self.on[i], i == at and 1 or 0, dt, 70); moving = moving or m
    d.text(t[2], x + px(30), floor(BAR / 2 - z * .72), z, ui.mix(c.dim, c.text, self.on[i]), 3); if i == 2 and news and at ~= 2 then d.disc(x + w - px(17), BAR / 2 - px(6), px(4.5), c.ember, 1) end; x = x + w + px(6) end
  return moving
end
local function paintPage(self, dt)
  local s = sec(); if s.id == "map" then return end; local moving, m = false, false; s.dt = dt
  d.panel(0, 0, PW, PH, px(14)); came, m = ui.glide(came, 0, dt, 60); moving = m; s.grow, m = ui.glide(s.grow or 0, 1, dt, 170); moving = moving or m
  d.clip(1, 1, PW - 2, PH - 2); local x0 = came               -- (every way out of here closes it again: one clip too many or too few and the picture stays empty)
  if s.id == "set" then m = settings(s, x0, dt); d.clip(); return moving or m end
  if #s.list == 0 then local e = s.part and not use(s.part) and (core.mod and {"Something went wrong here", "Close " .. core.name .. " and start it again. If it stays like this, please send a report."} or {"This part is switched off", pad.say("You can switch it on again in the menu (L3 + R3), on the page Parts.")}) or s.empty or {"Nothing here yet", ""}; d.text(e[1], x0 + PW / 2, PH / 2 - px(50), px(30), c.text, 3, "c"); d.text(e[2], x0 + PW / 2, PH / 2 + px(2), px(17), c.dim, false, "c"); d.clip(); return moving end
  d.box(LW, 1, 1, PH - 2, c.line, .9)
  s.scroll, m = ui.glide(s.scroll, s.goal, dt, 60); moving = moving or m
  m = list(s, s.list, s.sel, x0 + px(20), px(20), LW - px(42), LVIEW, s.scroll, not s.right, s.grow, "selY"); moving = moving or m
  d.line(x0 + px(32), PH - px(58), x0 + LW - px(26), PH - px(58), c.line, 1, .7); d.text(fit(s.foot, LW - px(60), px(15)), x0 + px(32), PH - px(43), px(15), c.faint)
  local e = s.list[s.sel]; local x, y, w = x0 + LW + px(48), px(38), PW - LW - px(96)
  if e.sum then sum(e, x, y, w, s.grow)
  elseif e.items then local l, n = items(s); local A = e.area and P.atlas[e.area]
    if e.card then title(e, x, y - px(4), w) else d.text(fit(e.name, w, px(33), 3), x, y - px(2), px(33), c.text, 3) end; local q = x; local function say(t, col) q = q + d.text(t, q, y + px(46), px(17), col, true) + px(24) end
    if e.card then elseif A then say("Found " .. (A.got or 0) .. " of " .. (A.all or 0), c.gold); if (A.bosses or 0) > 0 then say("Bosses " .. A.dead .. " of " .. A.bosses, c.dim) end; if A.fires > 0 then say("Bonfires " .. A.lit .. " of " .. A.fires, c.dim) end
    else say("You have " .. e.list.have .. " of " .. e.list.all, c.gold) end
    s.iscroll, m = ui.glide(s.iscroll, s.igoal, dt, 60); moving = moving or m
    local low = e.card and CARD or 0
    if not n and #l == 0 then d.text(A and "Everything found." or "You have all of them.", x, y + px(104), px(19), c.green, true)
    else m = list(s, l, n or 0, x - px(14), px(122) + low, w + px(28), IVIEW + px(28) - low, s.iscroll, s.right, 1, "itemY"); moving = moving or m end
    local t = s.right and l[n]; if t then foot(t, x, w); if t.about and t.about ~= "" then local r = d.wrap(t.about, w - px(430), px(15)); for i = 1, min(2, #r) do local v = r[i]; if i == 2 and #r > 2 then v = v .. " …" end; d.text(v, x + w, PH - px(59) + (i - (#r > 1 and 1 or .5)) * px(21), px(15), c.dim, false, "r") end end else foot(e, x, w) end
  else about(s, e, x, y, w, PH - y - px(96)); foot(e, x, w) end
  d.clip(); return moving
end
bar = ui.layer {w = W, h = BAR, x = 0, y = 0, z = 46, slide = -px(10), paint = paintBar}
page = ui.layer {w = PW, h = PH, x = floor((W - PW) / 2), y = px(98), z = 45, slide = px(12), paint = paintPage}

-- ---------- what is new on the page Quests ----------
local function sig(r) local b = r.body and r.body[1]; return (r.k or "") .. "|" .. (b and b.s or "") end
local function newOnes()
  if not game.inside or not P or R and not R.ready() then return end
  local seen, first = save.seen or {}, save.seen == nil; local any = false; fresh = {}
  for _, r in ipairs(each("people")) do if r.k and has(r.k) then if first then seen[r.id] = sig(r) elseif seen[r.id] ~= sig(r) then fresh[r.key] = true; any = true end end end
  if first and next(seen) then save.seen = seen end; if any ~= news then news = any; bar:paintnow() end
end
local function looked() if not news then return end; local seen = save.seen or {}; for _, r in ipairs(each("people")) do if fresh[r.key] then seen[r.id] = sig(r) end end; save.seen = seen; fresh, news = {}, false end

-- ---------- buttons ----------
local function go(n)
  n = (n - 1) % #TABS + 1; if n == at then return end; if TABS[at][1] == "quests" then looked() end
  came = n > at and px(26) or -px(26); if at == 1 or n == 1 then came = 0 end; at = n; local s = sec(); s.right, s.grow, s.selY, s.itemY = false, 0, nil, nil
  core.emit("section", TABS[n][1]); if n > 1 then S.quests.who = nil; build(); s.scroll = s.goal; page:show(); page:paintnow() else page:hide() end; bar:paintnow(); if M and M.repaint then M.repaint() end
end
local function step(s, n)
  if s.id == "set" then local col = s.cols[s.col]; local i = s.row[s.col]; for _ = 1, #col do i = (i - 1 + n) % #col + 1; if not col[i].head then break end end; s.row[s.col] = i; return end
  if s.right then local l, i = items(s); if not l or not i then return end; for _ = 1, #l do i = (i - 1 + n) % #l + 1; if l[i].key then break end end; s.isel[s.list[s.sel].key] = i; s.igoal = goTo(l, i, s.igoal, iview(s.list[s.sel])); return end
  local i = s.sel; if #s.list == 0 then return end; for _ = 1, #s.list do i = (i - 1 + n) % #s.list + 1; if s.list[i].key then break end end; if i ~= s.sel then pick(s, i) end; s.goal = goTo(s.list, i, s.goal, LVIEW)
end
local function side(s, n)
  if s.id == "set" then local to = s.col + n; if s.cols[to] and #s.cols[to] > 0 then local e = s.cols[s.col][s.row[s.col]]; s.col = to; local col = s.cols[to]; local i = min(s.row[to], #col); while col[i] and col[i].head do i = i + 1 end; s.row[to] = i end; return end
  local l, i = items(s); if n > 0 and l and i then s.right = true; s.itemY = nil elseif n < 0 then s.right = false end
end
local function switch(r)
  if r.can then local ok, why = r.can(); if not ok then core.emit("say", why, true); return end end
  if r.kind == "switch" then local good, res, err = core.guard(r.part, r.set, not r.get()); if not good or res == false then core.emit("say", err or r.name .. " didn't work", true) end
  elseif r.kind == "pick" then core.guard(r.part, r.choose, r.at() % #r.list + 1) elseif r.run then core.guard(r.part, r.run, r) end
end
local function line(e)
  if not e then return end; if not Y then core.emit("say", "The part Line to a marker is off", true); return end
  if isGoal(e) then Y.stop("No line any more"); return end
  if e.run then local ok, res, err = core.guard(e.part or me, e.run, e); if ok and res == false then core.emit("say", err or "No line to " .. e.name, true) elseif ok then goalOf = {[e.key] = Y.goal()} end
  elseif e.k and e.m then Y.set(e.k, e.m); goalOf = {[e.key] = Y.goal()}; core.emit("say", "Line to " .. Y.goal().name) end
end
local function show(e)
  if not e or not M then return end
  if e.area then go(1); M.openat(e.area) elseif e.k and e.at then go(1); M.show(e.k, e.at, e.m, e.name, e.icon) end
end
local function button(b)
  if b == "l1" then go(at - 1); return true elseif b == "r1" then go(at + 1); return true elseif b == "back" then go(at == #TABS and 1 or #TABS); return true end
  if at == 1 then return false end; local s = sec()
  if b == "b" then if s.right then s.right = false else M = use("map"); if M then M.close() end; return true end
  elseif b == "up" then step(s, -1) elseif b == "down" then step(s, 1) elseif b == "left" then side(s, -1) elseif b == "right" then side(s, 1)
  elseif s.id == "set" then if b == "a" then local e = s.cols[s.col][s.row[s.col]]; if e and e.row then switch(e.row); bar:paintnow() end end
  elseif b == "a" then show((current(s))) elseif b == "x" then line((current(s))) end
  page:paintnow(); if M and M.repaint then M.repaint() end; return true
end
-- the map asks these. A mistake in here stays in here
function api.button(b) local ok, r = core.guard(me, button, b); return ok and r == true end
function api.at() return at end
function api.name() return TABS[at][1] end
function api.go(id) for i, t in ipairs(TABS) do if t[1] == id then core.guard(me, go, i) end end end
function api.hints()
  local s = sec(); local k = {{"L1 R1", "section"}}; local e = s.id ~= "set" and current(s)
  if s.id == "set" then k[2], k[3] = {"D-pad", "choose"}, {"Cross", "change"}
  else k[2] = {"D-pad ↑↓", "choose"}; if s.right then k[#k + 1] = {"D-pad ←", "back to the list"} elseif s.list[s.sel or 0] and s.list[s.sel].items then local l, n = items(s); if n then k[#k + 1] = {"D-pad →", s.list[s.sel].card and "its bosses" or "what is left"} end end
    if e and (e.run or e.k and e.m) and Y then k[#k + 1] = {"Square", isGoal(e) and "no line" or "line"} end; if e and e.area then k[#k + 1] = {"Cross", "its map"} elseif e and e.k and e.at then k[#k + 1] = {"Cross", "show on the map"} end end
  k[#k + 1] = {"Circle", s.right and "back" or "close"}; return k
end
on("hand", function() if open then bar:paintnow(); if at > 1 then page:paintnow() end end end)
api.state = S; api.build = build; api.current = function() return (current(sec())) end      -- (the tests look in here)

on("map", function(o)
  open = o; if o then P, R, Y, M = use("places"), use("reached"), use("way"), use("map"); at = 1; bar.gx, bar.gw, bar.on = nil, nil, nil; bar:show(); lookAgain = true else if TABS[at][1] == "quests" then looked() end; bar:hide(); page:hide() end
end)
local function again() if open and at > 1 then local i = sec().items; build(true); page:paintnow() end end
on("looked", function() if open then newOnes(); again() end end); on("got", again)
on("leave", function() known, goalOf, fresh, news = {}, {}, {}, false; for _, s in pairs(S) do s.key, s.right, s.items, s.list, s.isel = nil, false, nil, {}, {} end end)
every(300, function() if not game.inside then return end; if rows.stamp ~= stamp then stamp = rows.stamp; P, R = use("places"), use("reached"); newOnes(); if open and at > 1 and sec().id ~= "set" then again() end end end)
-- the left stick chooses as well, the right one moves a long text
local dir, dirAt, held = nil, 0, 0
every(12, function(t)
  if not open or at == 1 then dir = nil; return end; local s = sec()
  local q = abs(pad.ly) > abs(pad.lx) and (pad.ly > .55 and "up" or pad.ly < -.55 and "down") or (pad.lx > .55 and "right" or pad.lx < -.55 and "left") or nil
  if q and (q ~= dir or t >= dirAt) then held = q ~= dir and 0 or held + 1; dirAt = t + (q ~= dir and 300 or max(38, 105 - held * 7)); dir = q; button(q) elseif not q then dir = nil end
  if abs(pad.ry) > .2 and s.dh > 0 then local v = PH - px(38) - px(96); local n = max(0, min(max(0, s.dh - v), s.ds - pad.ry * px(14))); if n ~= s.ds then s.ds = n; page:paintnow() end end
end)
