-- The one place that reads the game. Everybody else asks here, so nothing is read twice and everybody sees the same moment.
local H = core.H
local G = {state = "none", attached = false, inside = false, base = {}, missing = {}}
-- what the map needs to know in the game -> pieces of the game's code that read it, found and checked by us (dsr/read/patterns.py): {place in the version we know, the code there, where the distance is written (3), where the next order starts (7)}
-- the place is tried first; when the bytes there differ, the code is searched for (it has to be the only one). Every piece that is found has to lead to the same spot
local PLACES = {
  {"WorldChrMan", {0x2E8CEB, "48 8B 05 ?? ?? ?? ?? C1 EA 0E 83 E2 3F 48 8B 48 10 3B 51 18"}, {0x4DA7AA, "48 8B 1D ?? ?? ?? ?? 48 8B F9 48 8B 4B 68 48 85 C9 74 ?? E8"}},
  {"GameData", {0x6AE5A0, "48 8B 05 ?? ?? ?? ?? 4C 8B C9 4C 8B 40 10 85 D2 78 ?? 41 3B 90 B0 03 00 00"}, {0x7FF8C6, "48 8B 05 ?? ?? ?? ?? 48 8B DA 48 8B 48 10 8B 02 89 81 1C 01 00 00"}},
  {"GameMan", {0x2CAF14, "48 8B 0D ?? ?? ?? ?? 8B 81 F4 0B 00 00 41 89 00 48 8B 81 F8 0B 00 00 C3"}, {0x2C8D70, "48 8B 05 ?? ?? ?? ?? 0F 28 80 60 0A 00 00 48 8B C1 66 0F 7F 01 C3"}},
  {"EventFlags", {0x4EA0FA, "48 8B 0D ?? ?? ?? ?? 8B DA BA 26 02 00 00 4D 63 F0 B8 F4 01 00 00"}, {0x4EA29F, "48 8B 0D ?? ?? ?? ?? BA F4 01 00 00 45 8D 41 D5 E8"}},
  {"FollowCam", {0x31D43E, "48 8B 0D ?? ?? ?? ?? E8 ?? ?? ?? ?? C6 43 10 00 48 83 C4 20 5B C3"}, {0x424A92, "48 8B 0D ?? ?? ?? ?? F3 0F 11 44 24 20 E8 ?? ?? ?? ?? B0 01 48 8B 4C 24 60"}},
  {"CamMan", {0x2312B9, "BA 08 00 00 00 8D 4A 10 E8 ?? ?? ?? ?? 48 89 44 24 48 48 85 C0 74 ?? 48 8B C8 E8 ?? ?? ?? ?? 90 48 89 05 ?? ?? ?? ??", 35, 39}},
  {"MenuMan", {0x71C415, "48 8B 15 ?? ?? ?? ?? 89 82 7C 08 00 00"}},
  {"HitMan", {0x359617, "48 8B 3D ?? ?? ?? ?? 48 8D 54 24 48 E8 ?? ?? ?? ?? 4C"}},
  {"SoloParam", {0x5322D9, "4C 8B 05 ?? ?? ?? ?? 48 63 C9 48 8D 04 C9"}},
}
local function bytes(s) local t = {} for b in s:gmatch("%S+") do t[#t + 1] = b ~= "??" and tonumber(b, 16) or false end return t end
local function same(a, p) local s = H.rbytes(a, #p); if not s then return false end; for i, v in ipairs(p) do if v and s:byte(i) ~= v then return false end end return true end
function G.place(at, pat)
  if at and same(G.exe + at, bytes(pat)) then return G.exe + at end
  local h = H.scan(pat); if h and #h == 1 then return h[1] end
  return nil
end
local function found()
  G.base, G.missing = {}, {}
  for _, p in ipairs(PLACES) do local at, odd
    for i = 2, #p do local q = p[i]; local a = G.place(q[1], q[2]); local d = a and H.ri32(a + (q[3] or 3)); if d then d = a + (q[4] or 7) + d; odd = odd or at ~= nil and at ~= d; at = d end end
    if at and not odd then G.base[p[1]] = at else G.missing[#G.missing + 1] = p[1]; if odd then core.log("two pieces of code don't agree about " .. p[1]) end end
  end
  -- the game's own test switches: one byte each, in a row. Two pieces of its code have to point at the same row; the same two pieces
  -- also say where HP, stamina and your own switches lie, so with them the rest is safe to touch as well
  local a = G.place(0x322CFC, "F6 81 25 05 00 00 04 75 ?? 80 3D ?? ?? ?? ?? 00"); a = a and a + 9 + 7 + H.ri32(a + 11) - 2
  local b = G.place(0x322925, "80 3D ?? ?? ?? ?? 00 75 ?? 48 81 C1 EC 03 00 00"); b = b and b + 7 + H.ri32(b + 2) - 9
  G.base.Switches = a and a == b and a or nil; if not G.base.Switches then G.missing[#G.missing + 1] = "Switches" end
  core.log(#G.missing == 0 and "every place in the game was found" or ("not found in this version of the game: " .. table.concat(G.missing, ", ")))
end

-- ---------- event switches: 8 digits, group 1, area 3, section 1, number 3 ----------
local GROUP = {[0] = 0, [1] = 0x500, [5] = 0x5F00, [6] = 0xB900, [7] = 0x11300}
local AREA = {[0] = 0, [100] = 1, [101] = 2, [102] = 3, [110] = 4, [120] = 5, [121] = 6, [130] = 7, [131] = 8, [132] = 9, [140] = 10, [141] = 11, [150] = 12, [151] = 13, [160] = 14, [170] = 15, [180] = 16, [181] = 17}
local function where(id) local g, a = GROUP[id // 10000000], AREA[id // 10000 % 1000]; if not g or not a then return nil end; local n = id % 1000; return g + a * 0x500 + (id // 1000 % 10) * 128 + n // 32 * 4, 31 - n % 32 end
local function flagmem() local p = G.base.EventFlags; p = p and H.r64(p); p = p and p > 0x10000 and H.r64(p); return p and p > 0x10000 and p or nil end
function G.switches(k) local o = where(k * 1000); local m = o and flagmem(); return m and m + o, 128, true end     -- a whole block: address, bytes, whole words (the first switch is the highest bit)
function G.flag(id) local o, b = where(id); local m = o and flagmem(); local v = m and H.ru32(m + o); if not v then return nil end return (v >> b) & 1 == 1 end
function G.setflag(id, on) local o, b = where(id); local m = o and flagmem(); if not m then return false end return TOOLS.code.bit(m + o, 1 << b, on) end
-- many at once: every block of 1000 is read only once
function G.flags(ids)
  local m = flagmem(); local r = {}; if not m then return nil end; local ask, k = {}, {}
  for _, id in ipairs(ids) do local b = id // 1000; if not k[b] then local o = where(b * 1000); if o then ask[#ask + 1] = m + o; ask[#ask + 1] = 128; k[b] = #ask // 2 end end end
  local got = H.many(ask)
  for i, id in ipairs(ids) do local s = k[id // 1000] and got[k[id // 1000]]; if s then local n = id % 1000; r[i] = (string.unpack("<I4", s, n // 32 * 4 + 1) >> (31 - n % 32)) & 1 == 1 end end
  return r
end

-- ---------- you ----------
local function player() local w = G.base.WorldChrMan; w = w and H.r64(w); local p = w and w > 0x10000 and H.r64(w + 0x68); return p and p > 0x10000 and p or nil end
local function sheet() local d = G.base.GameData; d = d and H.r64(d); local p = d and d > 0x10000 and H.r64(d + 0x10); return p and p > 0x10000 and p or nil end
local function read()
  local p = player(); if not p then return nil end
  local a = H.rbytes(p + 0x3E8, 0x18); if not a then return nil end
  G.hp, G.hpmax, G.st, G.stmax = string.unpack("<i4i4", a), string.unpack("<i4", a, 5), string.unpack("<i4", a, 17), string.unpack("<i4", a, 21)
  local c = H.r64(p + 0x68); local q = c and c > 0x10000 and H.r64(c + 0x28); local s = q and q > 0x10000 and H.rbytes(q, 0x1C)
  if not s then return nil end
  G.ang, G.x, G.y, G.z = string.unpack("<f", s, 5), string.unpack("<f", s, 17), string.unpack("<f", s, 21), string.unpack("<f", s, 25)
  local d = sheet(); s = d and H.rbytes(d + 0x40, 0x58); if not s then return nil end
  local function i(o) return (string.unpack("<i4", s, o - 0x40 + 1)) end
  G.stats = {vit = i(0x40), att = i(0x48), ["end"] = i(0x50), str = i(0x58), dex = i(0x60), int = i(0x68), fai = i(0x70), res = i(0x88)}
  G.humanity, G.level, G.souls = i(0x84), i(0x90), i(0x94)
  G.chr, G.ctrl, G.sheet, G.body = p, c, d, q
  return true
end
-- do the numbers make sense together? In this game all eight stats minus the level is always about 82, whatever you play
function G.sane()
  if not G.inside or not G.stats then return false end
  local n = 0; for _, v in pairs(G.stats) do if v < 1 or v > 99 then return false end n = n + v end
  return G.base.Switches ~= nil and G.hpmax >= 1 and G.hpmax < 4000 and G.hp <= G.hpmax and G.level >= 1 and G.level <= 713 and math.abs(n - G.level - 82) <= 6 and G.souls >= 0
end
function G.front() local f = H.front(); return G.attached and (f == G.pid or f == H.mypid()) end

-- ---------- finding the game, and what it is doing ----------
local lookAt, readAt, gone = 0, 0, 0
local function leave() if G.inside then G.inside = false; G.state = "title"; core.emit("leave") end end
function G.tick(now)
  if not G.attached then
    if G.closed and now - G.closed > 75000 then core.log("the game is closed, good night"); H.quit(); return end      -- it starts again together with the game
    if now < lookAt then return end; lookAt = now + 1500
    local pid = H.find("DarkSoulsRemastered.exe"); if not pid or pid == 0 then return end
    local b, size = H.attach(pid); if not b then if not G.told then G.told = true; core.log("the game can't be opened (" .. tostring(size) .. ")"); if core.mod then core.emit("say", "The game can't be read. Start " .. core.name .. " as administrator, like the game", true, 20000) end end return end
    G.exe, G.size, G.pid, G.told, G.closed = b, size, pid, nil, nil; found(); TOOLS.code.forget()
    G.attached, G.state = true, "title"; H.follow(); core.emit("game"); return
  end
  if now < readAt then return end; readAt = now + 33
  if now - gone > 500 then gone = now
    if not H.alive() then leave(); G.attached, G.state, G.closed = false, "none", now; H.detach(); core.log("the game was closed"); core.emit("gone"); return end
    H.follow()
  end
  local ok = read()
  if ok and not G.inside then
    G.wait = G.wait or now                                -- a loading screen fills things in bit by bit: a short moment of calm first
    if now - G.wait > 400 and G.hpmax > 0 and not (G.x == 0 and G.z == 0) then
      G.wait = nil; G.inside, G.state = true, "in"; local s = G.sane()
      core.log(string.format("in the game: level %d, HP %d/%d, stamina %d/%d, souls %d, at %.1f %.1f %.1f, numbers fit: %s", G.level, G.hp, G.hpmax, G.st, G.stmax, G.souls, G.x, G.y, G.z, s and "yes" or "NO"))
      core.emit("enter")
    end
  elseif not ok then G.wait = nil; leave() end
end
return G
