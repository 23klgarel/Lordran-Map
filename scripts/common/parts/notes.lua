-- Short messages at the edge of the screen. Any part says one with: core.emit("say", "text", true when it is bad news)
part {id = "notes", name = "Messages", about = "Short notes at the top left, for example when a cheat went on.", order = 1, always = true}
local px, c, d = ui.px, ui.c, ui.d
local list = {}
local W, ROW = px(820), px(50)
local L = ui.layer {w = W, h = ROW * 4 + px(8), x = px(40), y = px(34), z = 90, slide = -px(10), paint = function(self, dt)
  local moving = false
  for i, n in ipairs(list) do
    n.y, moving = ui.glide(n.y or (i - 1) * ROW, (i - 1) * ROW, dt, 70); n.k = math.min(1, (n.k or 0) + dt / 160); local out = math.min(1, math.max(0, (n.till - core.now) / 220)); local a = n.k * out
    if a < 1 then moving = true end
    local w = math.min(W, d.size(n.s, px(18)) + px(48)); d.box(0, n.y, w, ROW - px(8), c.bg, .93 * a, px(8)); d.frame(0, n.y, w, ROW - px(8), c.line, .9 * a, px(8)); d.box(px(12), n.y + px(12), px(4), ROW - px(32), n.bad and c.red or c.gold, a, px(2))
    d.text(n.s, px(28), n.y + px(9), px(18), c.text, false, nil, a)
  end
  return moving
end}
-- on the open map they stand below the name of the area, in the other sections above the list
local function place(o) local X = use("sections"); L.y = px(not (o and X) and 34 or X.name() == "map" and 190 or 78) end
on("map", place); on("section", function() place(true) end)
on("say", function(s, bad, ms)
  s = tostring(s):gsub("%s+", " "); if #s > 84 then s = s:sub(1, 81) .. "..." end
  for _, n in ipairs(list) do if n.s == s then n.till = core.now + (ms or 4000); return end end
  if #list >= 4 then table.remove(list, 1) end
  list[#list + 1] = {s = s, bad = bad, till = core.now + (ms or (bad and 6500 or 4000))}; L:show()
end)
every(60, function() if #list == 0 then return end
  for i = #list, 1, -1 do if core.now >= list[i].till then table.remove(list, i); L:paintnow() elseif list[i].till - core.now < 260 then L:paintnow() end end
  if #list == 0 then L:hide() end
end)
