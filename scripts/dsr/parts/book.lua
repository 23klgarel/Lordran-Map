-- Three pages: Shops (who sells what you don't have, and what boss souls are good for), Farming (who drops what) and 100 % (what is still missing).
part {id = "book", name = "Shops, farming, 100 %", about = "What merchants still have for you and which enemies drop what (in the menu), and what you are missing (Collection on the map).", order = 29}
local S, FARM = core.data("shops"), core.data("farm")
local P, U, Y, D
local have, haveAt = nil, 0
-- what you carry: "type:id". Weapons and armor are counted without their upgrades
local function look() if core.now - haveAt < 1500 and have then return have end; haveAt = core.now; local b = bag.read(); if not b then return have end; have = {}
  for _, r in ipairs(b) do local t = r.kind == bag.WEAPON and 0 or r.kind == bag.ARMOR and 1 or r.kind == bag.RING and 2 or r.kind == bag.GOODS and 3 or nil; if t then local i = r.id; if t == 0 then i = i // 1000 * 1000 elseif t == 1 then i = i // 1000 * 1000 elseif t == 2 then i = i end; have[t .. ":" .. i] = (have[t .. ":" .. i] or 0) + (t == 3 and r.n or 1) end end; return have end
local function got(t, i) local h = look(); return h ~= nil and h[t .. ":" .. (t < 2 and i // 1000 * 1000 or i)] ~= nil end
local function drop(page) for i = #rows.list, 1, -1 do local r = rows.list[i]; if r.part == me and r.page == page then table.remove(rows.list, i) end end end
local function put(page, group, id, name, note, about, run, verb, warn) rows.add {page = page, group = group, id = id, kind = "do", verb = run and (verb or "line there") or "look", back = run ~= nil, name = name, note = function() return note end, about = about, warn = warn, run = run or function() end} end
local function souls(n) local s = tostring(n); while true do local q, k = s:gsub("^(%d+)(%d%d%d)", "%1.%2"); s = q; if k == 0 then return s end end end
local function toPerson(name, ids) return function() local T = use("stories"); if not T or not Y then return false, "The part Line to a marker is off" end; for _, e in ipairs(ids) do local m = U and U.find(e); if m and m.here and m.at then return T.lead(name, e) end end; for _, e in ipairs(ids) do local st = D.at[e]; if st then return T.lead(name, e) end end; local m = U and U.find(ids[1]); if m and m.at then return T.lead(name, ids[1]) end; return false, name .. " is not in this area. Look for him on the map" end end
local function toMark(k, m) return function() if not Y then return false, "The part Line to a marker is off" end; Y.set(k, m); core.emit("say", "Line to " .. (m.n or "")); return true end end

-- ---------- shops ----------
local ORDER = {key = 1, ring = 2, spell = 3, upgrade = 4, weapon = 5, armor = 6, good = 7}
local function shops()
  drop("shops")
  for _, s in ipairs(S.shops) do local miss, more, n = {}, 0, 0
    local t = {}; for _, q in ipairs(s[3]) do if q[1] ~= "good" and q[1] ~= "upgrade" and not got(q[4], q[5]) then t[#t + 1] = q end end; table.sort(t, function(a, b) if ORDER[a[1]] ~= ORDER[b[1]] then return ORDER[a[1]] < ORDER[b[1]] end return a[3] > b[3] end)
    local use_ = {}; for _, q in ipairs(s[3]) do if q[1] == "upgrade" then use_[#use_ + 1] = q[2] .. " (" .. souls(q[3]) .. ")" end end
    local len = 0; for _, q in ipairs(t) do local w = q[2]:gsub("^%a+: ", "") .. " (" .. souls(q[3]) .. ")"; if len + #w < 330 then miss[#miss + 1] = w; len = len + #w + 2 else more = more + 1 end end
    local about = #t > 0 and "You don't have: " .. table.concat(miss, ", ") .. (more > 0 and " and " .. more .. " more" or "") or #use_ > 0 and "Nothing new for you. Sells " .. table.concat(use_, ", ") or "Nothing new for you, only things you use up."
    put("shops", "Who sells what", "s" .. s[2][1], s[1], #t > 0 and #t .. " new" or "", about, toPerson(s[1], s[2])) end
  for _, b in ipairs(S.boss) do local l = {}; for _, w in ipairs(b[3]) do l[#l + 1] = w[1] .. ": made from " .. w[2] end; local h = look() and look()["3:" .. b[2]]
    put("shops", "What boss souls are good for", "b" .. b[2], b[1], h and "you have " .. h or "", table.concat(l, ". ") .. ". The Giant Blacksmith in Anor Londo makes it. " .. (h and "Don't use the soul up before you decided." or "")) end
end

-- ---------- farming ----------
local function farm()
  drop("farm")
  for i, f in ipairs(FARM) do local l = {}; for _, q in ipairs(f[3]) do local a = P.atlas[q[2]]; l[#l + 1] = q[1] .. ", " .. a.name .. ": " .. q[3] .. (q[3] == 1 and " of them, " or " of them, ") .. q[4] .. " % each" end
    local b = f[3][1]; put("farm", f[2], "f" .. i, f[1], b[1], table.concat(l, ".  ") .. ".", function() if not Y then return false, "The part Line to a marker is off" end; Y.set(b[2], {n = b[1], t = "drop", at = {b[5][1], b[5][2], b[5][3]}, i = 1, name = "farm" .. i}); core.emit("say", "Line to " .. b[1]); return true end) end
end

-- ---------- 100 % ----------
local from                                               -- where a spell or ring comes from: name -> {text, run}
local HAND = {["Sorcery: White Dragon Breath"] = "Big Hat Logan, when he went mad in the Duke's Archives", ["Miracle: Darkmoon Blade"] = "Covenant Blade of the Darkmoon", ["Pyromancy: Fire Tempest"] = "Quelana, after the Bed of Chaos", ["Pyromancy: Chaos Fire Whip"] = "Covenant Chaos Servant", ["Pyromancy: Chaos Storm"] = "Covenant Chaos Servant",
  ["Miracle: Sunlight Spear"] = "Covenant Warrior of Sunlight, with the Soul of Gwyn", ["Miracle: Great Lightning Spear"] = "Covenant Warrior of Sunlight", ["Miracle: Emit Force"] = "Siegmeyer, in Firelink after Anor Londo, when you say yes", ["Miracle: Soothing Sunlight"] = "Covenant Princess's Guard", ["Miracle: Bountiful Sunlight"] = "Covenant Princess's Guard", ["Miracle: Gravelord Sword Dance"] = "Covenant Gravelord Servant", ["Miracle: Gravelord Greatsword Dance"] = "Covenant Gravelord Servant",
  ["Speckled Stoneplate Ring"] = "Siegmeyer, in Lost Izalith: when you kill the Chaos Eaters without him, or when he is hurt too badly", ["Pyromancy: Great Chaos Fireball"] = "Covenant Chaos Servant", ["Miracle: Lightning Spear"] = "Covenant Warrior of Sunlight", ["Pyromancy: Fire Surge"] = "An Engorged Hollow in the Painted World", ["Dark Wood Grain Ring"] = "Shiva's bodyguard, in the forest", ["Darkmoon Blade Covenant Ring"] = "Covenant Blade of the Darkmoon", ["Cat Covenant Ring"] = "Covenant Forest Hunter", ["Tiny Being's Ring"] = "Siegmeyer in Anor Londo, or as a gift at the start", ["Old Witch's Ring"] = "Only as a gift at the start of the game", ["Ring of Favor and Protection"] = "Lautrec, when he dies", ["Slumbering Dragoncrest Ring"] = "Griggs, when he went hollow in Sen's Fortress", ["Ring of the Sun Princess"] = "Covenant Princess's Guard", ["Havel's Ring"] = "Havel, in the watchtower between the Burg and Darkroot Basin", ["Ring of Fog"] = "Alvina, Covenant Forest Hunter", ["Calamity Ring"] = "The dragon Kalameet", ["Covenant of Artorias"] = "Sif, Great Grey Wolf", ["Orange Charred Ring"] = "The Centipede Demon"}
local function sources()
  if from then return from end; from = {}
  for _, s in ipairs(S.shops) do for _, q in ipairs(s[3]) do if (q[1] == "spell" or q[1] == "ring") and not from[q[2]] then from[q[2]] = {s[1] .. " sells it for " .. souls(q[3]) .. " souls", toPerson(s[1], s[2]), nil, nil, s[1]} end end end
  for k, a in pairs(P.atlas) do for _, m in ipairs(a.marks) do local function one(n) if not from[n] or not from[n][3] then from[n] = {a.name .. (m.t == "chest" and ", in a chest" or m.t == "mimic" and ", in a mimic" or ""), toMark(k, m), m, k} end end; one(m.n); for _, n in ipairs(m.more or {}) do one(n) end end end
  return from
end
local function all()
  drop("all"); local F = sources(); local gotAll, sum, bd, bs, fl, fs = 0, 0, 0, 0, 0, 0; local L = {}
  for k, a in pairs(P.atlas) do P.refresh(k); local lit, fires, left = 0, 0, {}; for _, m in ipairs(a.marks) do if m.t == "bonfire" then if m.there then fires = fires + 1; if m.done then lit = lit + 1 end end elseif m.t ~= "boss" and not m.gate and m.there and not m.done then left[#left + 1] = m.n end end
    L[#L + 1] = {k = k, a = a, lit = lit, fires = fires, left = left}; gotAll, sum, bd, bs, fl, fs = gotAll + (a.got or 0), sum + (a.all or 0), bd + (a.dead or 0), bs + (a.bosses or 0), fl + lit, fs + fires end
  table.sort(L, function(p, q) return p.a.name < q.a.name end)
  local function pc(a, b) return b > 0 and math.floor(a / b * 100) or 100 end
  put("all", "All together", "sum", pc(gotAll + bd + fl, sum + bs + fs) .. " % of the world", nil, "Things found: " .. gotAll .. " of " .. sum .. ".  Bosses: " .. bd .. " of " .. bs .. ".  Bonfires: " .. fl .. " of " .. fs .. ".")
  for _, q in ipairs(L) do local a = q.a; if (a.all or 0) + (a.bosses or 0) + q.fires > 0 then local n, len = {}, 0; for _, s in ipairs(q.left) do if len + #s < 300 then n[#n + 1] = s; len = len + #s + 2 end end
    put("all", "Areas", "a" .. q.k, a.name, a.got .. " of " .. a.all, (#q.left == 0 and "Everything found. " or "Still there: " .. table.concat(n, ", ") .. (#q.left > #n and " and " .. #q.left - #n .. " more. " or ". ")) .. ((a.bosses or 0) > 0 and "Bosses " .. a.dead .. " of " .. a.bosses .. ". " or "") .. (q.fires > 0 and "Bonfires " .. q.lit .. " of " .. q.fires .. "." or ""), function() local M = use("map"); if not M then return false, "The map is off" end; after(260, function() M.openat(q.k) end); return true end, "open its map") end end
  local function group(title, list, t, pre) local miss, n = {}, 0; for _, q in ipairs(list) do if not pre or q[1]:find("^" .. pre) then n = n + 1; if not got(t, q[2]) then miss[#miss + 1] = q end end end
    put("all", title, pre or title, title .. ": " .. n - #miss .. " of " .. n, nil, #miss == 0 and "You carry all of them." or "What is missing is listed below. (Things in your box count as missing: only what you carry can be seen.)")
    for _, q in ipairs(miss) do local s = F[q[1]] or HAND[q[1]] and {HAND[q[1]]} or {"I don't know where this comes from"}; if HAND[q[1]] and not s[3] and not s[2] then s = {HAND[q[1]]} end; put("all", title, (pre or "r") .. q[2], "   " .. q[1]:gsub("^%a+: ", ""), nil, s[1] .. ".", s[2]) end end
  group("Sorceries", S.spells, 3, "Sorcery"); group("Miracles", S.spells, 3, "Miracle"); group("Pyromancies", S.spells, 3, "Pyromancy"); group("Rings", S.rings, 2)
end
-- where a thing comes from that somebody gives you: whose name is in the text
local function byHand(s) for _, p in ipairs(D and D.people or {}) do for w in p.n:gmatch("%a+") do if #w > 4 and s:find(w, 1, true) then return {s, nil, nil, nil, p.n} end end end return {s} end
-- the lists for the section Collection on the map: what is missing and where it is. k, m = its marker; who = the person who has it
function api.lists()
  P, U, Y = use("places"), use("people"), use("way"); if not P or not game.inside or not look() then return {} end; local F, t = sources(), {}
  local function list(id, name, icon, from_, fits) local l = {id = id, name = name, have = 0, all = 0, items = {}, hint = "Things in your box count as missing: only what you carry can be seen."}
    for _, q in ipairs(from_) do if not fits or fits(q) then l.all = l.all + 1; if got(id == "rings" and 2 or 3, q[2]) then l.have = l.have + 1 else local s = F[q[1]] or HAND[q[1]] and byHand(HAND[q[1]]) or {}; l.items[#l.items + 1] = {name = (q[1]:gsub("^%a+: ", "")), icon = icon, about = s[1] and s[1] .. "." or nil, unknown = s[1] == nil, k = s[4], m = s[3], who = s[5], note = s[5], run = s[5] and s[2] or nil} end end end; t[#t + 1] = l end
  list("rings", "Rings", "ring", S.rings); for _, q in ipairs({{"Sorcery", "Sorceries"}, {"Miracle", "Miracles"}, {"Pyromancy", "Pyromancies"}}) do list(q[1], q[2], "spell", S.spells, function(s) return s[1]:find("^" .. q[1]) ~= nil end) end
  return t
end
local dirty, once = true, false
local function build() P, U, Y = use("places"), use("people"), use("way"); D = D or core.data("stories"); if not P or not game.inside or not look() then return end; if not core.mod then shops(); farm(); all(); rows.changed = true end; dirty, once = false, true end
on("menu", function(open) if open then build() end end); on("got", function() dirty = true end)
on("enter", function() after(3500, function() if game.inside then build() end end) end)
api.build = build; api.got = got
