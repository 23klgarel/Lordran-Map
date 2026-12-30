-- Draws things into the game where they really are: reads the camera of the game and puts one see-through picture over the screen.
-- The line on the ground (trail) and later ESP hang on this part. Each of them has want() and paint(cam, dt).
part {id = "look", name = "Drawing in the game", about = "Puts things into the game where they really are. The line on the ground needs it.", order = 36}
local H, W, HH = core.H, ui.w, ui.h
local tan = math.tan
local WHO = {"trail", "esp"}
local cam = {}; api.cam = cam
local function good(p) return p and p > 0x10000 and p < 0x7FFFFFFFFFFF end
-- right, up, forward, place, opening angle: the same picture of the camera lies in two places. When they differ, something else is filming (a cutscene)
local function read()
  local c = game.base.FollowCam; c = c and H.r64(c); c = good(c) and H.r64(c + 0x60); local s = good(c) and H.rbytes(c + 0x10, 0x48); if not s then return false end
  local rx, ry, rz, _, ux, uy, uz, _, fx, fy, fz, _, x, y, z, one, fov, asp = string.unpack("<ffffffffffffffffff", s)
  if one ~= 1 or fov ~= fov or fov < .15 or fov > 2.2 or math.abs(rx * rx + ry * ry + rz * rz - 1) > .01 or math.abs(fx * fx + fy * fy + fz * fz - 1) > .01 then return false end
  local m = game.base.CamMan; m = m and H.r64(m); local t = good(m) and H.rbytes(m + 0x60, 12); if t then local a, b, e = string.unpack("<fff", t); if math.abs(a - x) + math.abs(b - y) + math.abs(e - z) > 1.2 and not (a == 0 and b == 0 and e == 0) then return false end end
  if (x - game.x) ^ 2 + (y - game.y) ^ 2 + (z - game.z) ^ 2 > 900 then return false end
  cam.rx, cam.ry, cam.rz, cam.ux, cam.uy, cam.uz, cam.fx, cam.fy, cam.fz, cam.x, cam.y, cam.z, cam.fov = rx, ry, rz, ux, uy, uz, fx, fy, fz, x, y, z, fov; cam.k = HH / 2 / tan(fov / 2); return true
end
-- a place in the world -> on the screen: x, y, how far in front of the camera (nil when it is behind)
function api.at(x, y, z)
  local dx, dy, dz = x - cam.x, y - cam.y, z - cam.z; local d = dx * cam.fx + dy * cam.fy + dz * cam.fz; if d < .25 then return nil end
  local k = cam.k / d; return W / 2 + (dx * cam.rx + dy * cam.ry + dz * cam.rz) * k, HH / 2 - (dx * cam.ux + dy * cam.uy + dz * cam.uz) * k, d
end
-- can you see these places, or is a wall in between? {x, y, z, ...} -> {0..1}: 1 = nothing in between
function api.sight(pts) local P = use("places"); local w = P and P.area() and P.world(P.area()); return w and H.sight(w.id, cam.x, cam.y, cam.z, pts) or nil end
local others = function() local a, b, t = use("map"), use("menu"), use("teleport"); return a and a.isopen and a.isopen() or b and b.isopen and b.isopen() or t and t.busy and t.busy() or false end
local L, seen, bad = nil, false, 0
L = ui.layer {w = W, h = HH, x = 0, y = 0, z = 1, paint = function(self, dt)
  if not game.inside or not read() then bad = bad + 1; return end; bad = 0
  for _, id in ipairs(WHO) do local A = use(id); if A and A.paint and A.want() then A.paint(cam, dt) end end
end}
every(4, function()
  local want = false; if game.inside and game.front() and not others() then for _, id in ipairs(WHO) do local A = use(id); if A and A.want and A.want() then want = true end end end
  if want and not L.open then L:show() elseif not want and L.open then L:hide() end
  if want then L:paintnow() end
end)
api.read = read; api.lost = function() return bad end
