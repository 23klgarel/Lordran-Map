-- Controller and keyboard. Whoever takes the controller (menu, map) gets the buttons, nobody else.
local H = core.H
local M = {b = {}, lx = 0, ly = 0, rx = 0, ry = 0, lt = 0, rt = 0}
local BIT = {up = 1, down = 2, left = 4, right = 8, start = 0x10, back = 0x20, l3 = 0x40, r3 = 0x80, l1 = 0x100, r1 = 0x200, a = 0x1000, b = 0x2000, x = 0x4000, y = 0x8000}
-- the letters by their place on the keyboard: W A S D is where Z Q S D is on a French one
local AT, ODD = {}, false; for n, at in pairs({Q = 0x10, W = 0x11, E = 0x12, R = 0x13, I = 0x17, A = 0x1E, S = 0x1F, D = 0x20, F = 0x21, J = 0x24, K = 0x25, L = 0x26, Z = 0x2C, X = 0x2D, V = 0x2F}) do local k = H.keyat and H.keyat(at) or 0; AT[n] = k; ODD = ODD or k < 0x41 or k > 0x5A or k == 0x4D end
if ODD then for n in pairs(AT) do AT[n] = n:byte() end end      -- no letter at one of the places (Dvorak), or M: then the letters themselves, so no key does two things
local KEY = {up = {0x26}, down = {0x28}, left = {0x25}, right = {0x27}, a = {0x0D}, b = {0x1B, 0x08}, l1 = {AT.Q, 0x21}, r1 = {AT.E, 0x22}, x = {AT.F}, y = {0x09}, r3 = {AT.R}, start = {AT.V}, menu = {0x2D}, map = {0x4D}}
if core.mod then KEY.menu = nil end                      -- the map alone has no menu: Insert stays with the game
local STICK = {lx = {AT.A, AT.D}, ly = {AT.S, AT.W}, rx = {AT.J, AT.L}, ry = {AT.K, AT.I}, z = {AT.Z, AT.X}}      -- the sticks as keys, and zoom out, in
local GRAB = {}; for _, t in ipairs({KEY, STICK}) do for _, l in pairs(t) do for _, k in ipairs(l) do GRAB[#GRAB + 1] = k end end end
M.keyname = {a = "Cross", b = "Circle", x = "Square", y = "Triangle", l1 = "L1", r1 = "R1", l3 = "L3", r3 = "R3", back = "Share", start = "Options"}
-- the texts are written with the names of the PlayStation; names = "xbox" turns them into the ones of an Xbox controller
local XBOX = {Cross = "A", Circle = "B", Square = "X", Triangle = "Y", L1 = "LB", R1 = "RB", L2 = "LT", R2 = "RT", L3 = "LS", R3 = "RS", Share = "View", Options = "Menu"}
-- whoever plays with the keyboard sees its keys (only where the names can be chosen: M.names)
local C = string.char
local KEYS = {Cross = "Enter", Circle = "Esc", Square = C(AT.F), Triangle = "Tab", L1 = C(AT.Q), R1 = C(AT.E), L2 = C(AT.Z), R2 = C(AT.X), L3 = "M", R3 = C(AT.R), Options = C(AT.V)}
local WASD, IJKL = C(AT.W, AT.A, AT.S, AT.D), C(AT.I, AT.J, AT.K, AT.L)
function M.say(s)
  if M.names and M.hand == "keys" then s = s:gsub("L3 %+ R3", "Insert"):gsub("L stick", WASD):gsub("R stick", IJKL):gsub("D%-pad ([^%w%s])", "%1"):gsub("D%-pad", "Arrows"); return (s:gsub("%f[%w](%u%w+)%f[%W]", KEYS)) end
  if M.names ~= "xbox" then return s end return (s:gsub("%f[%w](%u%w+)%f[%W]", XBOX))
end
-- is anything held right now? (the game would see it as soon as it gets its short breath)
-- (keys the map keeps for itself don't count: the game never sees them)
local touched = false
function M.busy() return touched end
local owner, was, dir, dirAt, held = {}, {}, nil, 0, 0
local slot, slotAt, sleep = 0, 0, 0
local l3At, l3Mix, quiet = nil, false, false
function M.take(fn, raw) owner[#owner + 1] = {P = core.running(), fn = fn, raw = raw} end        -- raw: the left stick is not the cross (the map moves with it)
function M.give(P) P = P or core.running(); for i = #owner, 1, -1 do if owner[i].P == P then table.remove(owner, i); quiet = true; return end end end
function M.drop(P) for i = #owner, 1, -1 do if owner[i].P == P then table.remove(owner, i) end end end
-- does something as soon as no button is held any more (the game would take the last press for a roll), after 0.7 s in any case
local calm = {}
function M.calm(fn) calm[#calm + 1] = {fn = fn, P = core.running(), till = core.now + 700} end
function M.taken() return owner[#owner] ~= nil end
M.read = function()                                       -- (its own function, so the tests can play the controller)
  local b, lt, rt, lx, ly, rx, ry = H.pad(slot)
  if not b and core.now >= slotAt then slotAt = core.now + 1000; for i = 0, 3 do b, lt, rt, lx, ly, rx, ry = H.pad(i); if b then slot = i; break end end end
  return b or 0, lt or 0, rt or 0, lx or 0, ly or 0, rx or 0, ry or 0
end
M.key = H.key
local grabbed, moved = false, {}
local function grab(on) if on ~= grabbed and H.mykeys then H.mykeys(on and GRAB); grabbed = on end end
-- two keys as a stick: a short tap moves a little, held it gets to full speed in a third of a second
local function lever(n, now) local l = STICK[n]; local v = (M.key(l[2]) and 1 or 0) - (M.key(l[1]) and 1 or 0); if v == 0 then moved[n] = nil; return 0 end; moved[n] = moved[n] or now; return v * math.min(1, .62 + (now - moved[n]) / 900) end
local function send(what) local o = owner[#owner]; if o then core.guard(o.P, o.fn, what) else core.emit("button", what) end end
function M.tick(now)
  if not TOOLS.game.front() then for i = #calm, 1, -1 do local c = table.remove(calm, i); core.guard(c.P, c.fn) end; was, dir, l3At = {}, nil, nil; M.b = {}; touched = false; grab(false); return end
  local bits, lt, rt, lx, ly, rx, ry = M.read(); local b = {}
  for k, m in pairs(BIT) do b[k] = bits & m ~= 0 end
  b.l2, b.r2 = lt > 60, rt > 60
  M.lt, M.rt, M.lx, M.ly, M.rx, M.ry = lt / 255, rt / 255, lx / 32767, ly / 32767, rx / 32767, ry / 32767
  local mine = M.taken(); grab(mine)
  local most = math.max(math.abs(M.lx), math.abs(M.ly), math.abs(M.rx), math.abs(M.ry), M.lt, M.rt); local hand = bits ~= 0 or most > .3; local real = hand
  for k, v in pairs(KEY) do if mine or k == "menu" or k == "map" then for _, c in ipairs(v) do if M.key(c) then b[k] = true; if not hand then real = "keys" end end end end end
  if not hand then                                        -- no controller in use: W A S D move, I J K L turn and tilt, Z X zoom. While you walk only W A S D count (walked.lua looks where you push)
    local x, y = lever("lx", now), lever("ly", now); if x ~= 0 and y ~= 0 then x, y = x * .71, y * .71 end; if x ~= 0 or y ~= 0 then M.lx, M.ly, real = x, y, "keys" end
    if mine then local u, v, z = lever("rx", now), lever("ry", now), lever("z", now); if u ~= 0 or v ~= 0 then M.rx, M.ry, real = u, v, "keys" end; if z ~= 0 then M.lt, M.rt, real = z < 0 and -z or 0, z > 0 and z or 0, "keys" end end
  end
  touched = hand or most > .15 or real == "keys" and not grabbed
  if real then real = real == true and "pad" or "keys"; if M.hand ~= real then M.hand = real; core.emit("hand", real) end end
  if mine and not owner[#owner].raw then                  -- the left stick moves like the cross
    if not (b.up or b.down or b.left or b.right) then if math.abs(M.ly) > math.abs(M.lx) then b.up, b.down = M.ly > .55, M.ly < -.55 else b.left, b.right = M.lx < -.55, M.lx > .55 end end
  end
  M.b = b
  if calm[1] then local any = false; for _, v in pairs(b) do if v then any = true end end; for i = #calm, 1, -1 do if not any or now >= calm[i].till then local c = table.remove(calm, i); core.guard(c.P, c.fn) end end end
  -- L3 + R3 together: the menu. L3 alone, a short tap: the map
  if b.l3 and not was.l3 then l3At, l3Mix = now, b.r3 end
  if b.l3 and b.r3 then if not (was.l3 and was.r3) then core.emit("both") end; l3Mix = true end
  if not b.l3 and was.l3 and l3At then if not l3Mix and now - l3At < 500 and not b.r3 then core.emit("tapL3") end; l3At = nil end
  if b.menu and not was.menu then core.emit("both") end
  if b.map and not was.map and (not mine or owner[#owner].raw) then core.emit("tapL3") end       -- M opens the map and closes it
  -- after something was closed, the button that closed it has to be let go first
  if quiet then local any = false; for k, v in pairs(b) do if v then any = true end end; if not any then quiet = false end; was = b; dir = nil; return end
  for _, k in ipairs({"a", "b", "x", "y", "l1", "r1", "l2", "r2", "start", "back"}) do if b[k] and not was[k] then send(k); if quiet then was = b; return end end end
  if b.r3 and not was.r3 and not b.l3 then send("r3") end
  local d = (b.up and "up") or (b.down and "down") or (b.left and "left") or (b.right and "right") or nil
  if d and (d ~= dir or now >= dirAt) then                -- held: repeats, faster and faster
    held = d ~= dir and 0 or held + 1; dirAt = now + (d ~= dir and 300 or math.max(38, 105 - held * 7)); dir = d; send(d)
  elseif not d then dir = nil end
  was = b
end
return M
