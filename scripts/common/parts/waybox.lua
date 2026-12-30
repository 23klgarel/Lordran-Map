-- The small box below the minimap: where the line leads, how far it is and what comes next on it.
part {id = "waybox", name = "Box for the line", about = "Below the minimap: where the line leads, how far it still is and what comes next on the way.", order = 42}
local px, c, d = ui.px, ui.c, ui.d
local W = px(330); local lines, h = {}, px(60); local L
L = ui.layer {w = W, h = px(170), x = ui.w - W - px(26), y = px(280), z = 10, slide = -px(8), paint = function()
  d.box(0, 0, W, h, c.bg, .86, px(12)); d.frame(0, 0, W, h, c.line, .9, px(12), 1); d.box(px(10), px(13), px(4), h - px(26), ui.rgb(44, 122, 238), 1, px(2))
  for _, l in ipairs(lines) do d.text(l[1], px(24), l[2], l[3], l[4], l[5]) end
end}
local last
every(120, function()
  local Y, M, A, B = use("way"), use("minimap"), use("map"), use("menu"); local a, b, e, bad = nil, nil, nil, nil
  if Y and Y.goal() and game.inside and game.front() and not (A and A.isopen and A.isopen()) and not (B and B.isopen and B.isopen()) then a, b, e, bad = Y.words() end
  if not a then if L.open then L:hide() end; last = nil; return end
  local on, s, y = false, 0, px(24); if M and M.shown then on, s, y = M.shown() end; L.y = on and y + s + px(12) or px(24)
  local k = a .. "|" .. tostring(b) .. "|" .. tostring(e); if k ~= last then last = k; lines = {}; local yy, w = px(10), W - px(40)
    for i, q in ipairs({{a, px(17), c.text, 3}, {b, px(16), bad and c.red or (b or ""):find("^First") and c.gold or c.text}, {e, px(15), c.dim}}) do if q[1] then for j, t in ipairs(d.wrap(q[1], w, q[2], q[4])) do if j <= (i == 1 and 1 or 3) then lines[#lines + 1] = {t, yy, q[2], q[3], q[4]}; yy = yy + q[2] * 1.32 end end; yy = yy + px(2) end end
    h = math.min(px(170), yy + px(9)); L:paintnow() end
  if not L.open then L:show() end
end)
api.lines = function() return L.open and lines or nil end
