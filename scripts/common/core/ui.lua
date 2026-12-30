-- Drawing: layers over the game, colours, type, and everything that moves softly. Nothing here knows what is shown.
local H = core.H
local SW, SH = H.screen()
local U = {w = SW, h = SH, s = SH / 1080}
local floor, max, min = math.floor, math.max, math.min
function U.px(n) return floor(n * U.s + 0.5) end
local px = U.px
local function rgb(r, g, b) return r | g << 8 | b << 16 end
U.rgb = rgb
-- warm dark leather, ember gold: the look of a bonfire at night
U.c = {bg = rgb(17, 15, 13), bg2 = rgb(27, 23, 19), line = rgb(74, 60, 44), text = rgb(232, 224, 208), dim = rgb(158, 146, 126), faint = rgb(104, 95, 82), gold = rgb(222, 173, 92), ember = rgb(232, 122, 52), red = rgb(214, 84, 66), green = rgb(134, 178, 104), sel = rgb(62, 49, 35), off = rgb(66, 58, 50), black = 0}
function U.mix(a, b, t) local function m(s) local x, y = a >> s & 255, b >> s & 255; return floor(x + (y - x) * t + .5) << s end return m(0) | m(8) | m(16) end
-- a value that glides to its goal, the same speed at 30 or 144 pictures a second
function U.glide(v, goal, dt, ms) if v == nil then return goal, false end; local d = goal - v; if math.abs(d) < 0.004 * max(1, math.abs(goal)) then return goal, false end return v + d * (1 - math.exp(-dt / (ms or 60))), true end

-- ---------- pens ----------
local d = {}; U.d = d
function d.box(x, y, w, h, col, a, r) H.fill(x, y, x + w, y + h, col, a or 1, r or 0) end
function d.frame(x, y, w, h, col, a, r, t) H.frame(x, y, x + w, y + h, col, a or 1, r or 0, t or 1) end
function d.line(x1, y1, x2, y2, col, t, a) H.line(x1, y1, x2, y2, t or 1, col, a or 1) end
function d.disc(x, y, r, col, a) H.ellipse(x, y, r, r, col, a or 1) end
function d.ring(x, y, r, col, t, a) H.ellipse(x, y, r, r, col, a or 1, t or 1) end
function d.size(s, z, bold) return H.textsize(s, z, bold) end
-- text: x is the left, the middle ("c") or the right ("r"); returns the width
function d.text(s, x, y, z, col, bold, how, a) s = tostring(s); if how then local w = H.textsize(s, z, bold) or 0; x = how == "c" and x - w / 2 or x - w; H.text(floor(x), floor(y), s, z, bold, col, a or 1); return w end; H.text(floor(x), floor(y), s, z, bold, col, a or 1); return H.textsize(s, z, bold) or 0 end
-- long text in lines that fit
function d.wrap(s, w, z, bold)
  local out, ln = {}, ""
  for word in tostring(s):gmatch("%S+") do local t = ln == "" and word or ln .. " " .. word; if ln ~= "" and (H.textsize(t, z, bold) or 0) > w then out[#out + 1] = ln; ln = word else ln = t end end
  if ln ~= "" then out[#out + 1] = ln end; return out
end
d.poly, d.img, d.imgrot = H.poly, H.img, H.imgrot
function d.clip(x, y, w, h) if x then H.clip(x, y, x + w, y + h) else H.clip() end end
-- the panel everything lies on
function d.panel(x, y, w, h, r)
  d.box(x, y, w, h, U.c.bg, .965, r)
  local n, t = 16, min(px(130), h / 3); for i = 0, n - 1 do d.box(x + (i < 3 and r * .45 or 1), y + 1 + t * i / n, w - (i < 3 and r * .9 or 2), t / n + .6, U.c.bg2, .62 * (1 - i / n) ^ 1.5) end      -- a warm glow from above
  d.frame(x, y, w, h, U.c.line, .9, r, 1)
end
-- a switch: at 0..1
function d.toggle(x, y, at, a) local w, h = px(38), px(20); d.box(x, y, w, h, U.mix(U.c.off, U.c.gold, at), a or 1, h / 2); d.disc(x + h / 2 + (w - h) * at, y + h / 2, h / 2 - px(3), U.mix(U.c.text, U.c.bg, at), a or 1) end
-- "Cross  switch   Circle  close"
function d.keys(list, x, y, z) for _, k in ipairs(list) do local n = TOOLS.pad.say(k[1]); local w = H.textsize(n, z, true); d.box(x, y - px(2), w + px(12), z + px(9), U.c.off, .8, px(5)); d.text(n, x + px(6), y, z, U.c.text, true); x = x + w + px(18); x = x + d.text(k[2], x, y, z, U.c.dim) + px(20) end end

-- ---------- layers ----------
local layers = {}
local Layer = {}; Layer.__index = Layer
-- o: w, h, x, y, z (what lies on top), slide (how far it moves while it opens), paint(self, dt) -> true while something still moves
function U.layer(o) o = setmetatable(o, Layer); o.P = core.running(); o.shown, o.open, o.dirty, o.a = 0, false, true, o.a or 1; layers[#layers + 1] = o; return o end
function Layer:show() self.open = true; self.dirty = true end
function Layer:hide() self.open = false end
function Layer:paintnow() self.dirty = true end
function Layer:size(w, h) if w ~= self.w or h ~= self.h then self.w, self.h = w, h; self.dirty = true; if self.sf then H.resize(self.sf, w, h) end end end
function U.layers() return layers end
function U.drop(P) for i = #layers, 1, -1 do if layers[i].P == P then if layers[i].sf then H.place(layers[i].sf, false, 0, 0) end; layers[i].sf = nil; table.remove(layers, i); U.changed = true end end end
local IN, OUT = 140, 90
-- 2 = there is something new to show, 1 = something is open but stands still, 0 = nothing there
function U.frame(now, dt)
  local any, new = false, U.changed; U.changed = false
  for i = 1, #layers do local f = layers[i]
    if f then
      local want = f.open and 1 or 0
      if f.shown < want then f.shown = min(1, f.shown + dt / IN) elseif f.shown > want then f.shown = max(0, f.shown - dt / OUT) end
      if f.shown > 0 then
        any = true
        if not f.sf then f.sf = H.surface(f.w, f.h); f.dirty = true end
        if f.dirty and f.open then
          f.dirty = false; if f.before then core.guard(f.P, f.before, f, dt) end          -- the 3D is drawn before the layer is painted on
          if layers[i] == f and f.sf and H.begin(f.sf) then local ok, more = core.guard(f.P, f.paint, f, dt); H.finish(); if ok and more then f.dirty = true end end
          new = true
        end
        if layers[i] ~= f or not f.sf then goto gone end                              -- its part switched itself off while it was painting
        local e = 1 - (1 - f.shown) ^ 3; local s = (1 - e) * (f.slide or 0); local x, y, a = f.x, f.y + s, f.a * e
        if f.wasx ~= x or f.wasy ~= y or f.wasa ~= a then f.wasx, f.wasy, f.wasa = x, y, a; H.place(f.sf, true, x, y, a, 1, f.z or 0); new = true end
      elseif f.wasa then f.wasx, f.wasy, f.wasa = nil, nil, nil; H.place(f.sf, false, 0, 0); new = true end
    end
    ::gone::
  end
  return new and 2 or any and 1 or 0
end
return U
