-- Writing into the game, only through here. Every place is looked at first: when it isn't what is expected, nothing is written.
local H = core.H
local M = {}

-- a bit inside a 32 bit number: only written when it isn't already so. true = it is now as wanted
function M.bit(a, mask, on)
  local v = a and H.ru32(a); if not v then return false end
  local w = on and (v | mask) or (v & ~mask & 0xFFFFFFFF); if w == v then return true end
  return H.w32(a, w)
end
-- an on / off byte: only when there really is a 0 or a 1
function M.switch(a, on)
  local v = a and H.ru8(a); if not v or v > 1 then return false end
  local w = on and 1 or 0; return v == w or H.w8(a, w)
end

-- ---------- the game's own tables (weapons, drops, ...), found by the name that is written in them ----------
-- file head: 4 where the rows' data starts (16 bit), 10 how many rows (16 bit), 12 the name; from 48 on: number, place, name of each row
local tabs = {}
function M.forget() tabs = {} end
function M.tab(name)
  if tabs[name] then return tabs[name] end
  local solo = TOOLS.game.base and TOOLS.game.base.SoloParam; solo = solo and H.r64(solo); if not solo or solo < 0x10000 then return nil end
  for i = 0, 40 do
    local cap = H.r64(solo + 0x18 + i * 0x48); local head = cap and cap > 0x10000 and H.r64(cap + 0x38); local s = head and head > 0x10000 and H.rbytes(head, 48)
    if s then
      local nm = s:sub(13, 44):match("^[%w_]+"); local rows = string.unpack("<I2", s, 11)
      if nm and rows > 0 and not tabs[nm] then
        local d = H.rbytes(head + 48, rows * 12)
        if d then
          local t = {head = head, n = rows, at = {}, ids = {}, name = nm}
          for r = 0, rows - 1 do local id, o = string.unpack("<i4I4", d, r * 12 + 1); t.ids[r + 1] = id; t.at[id] = head + o end
          local p0, p1 = string.unpack("<I4", d, 5), rows > 1 and string.unpack("<I4", d, 17); t.size = p1 and p1 - p0 or 0
          tabs[nm] = t
        end
      end
    end
  end
  return tabs[name]
end

-- ---------- changing a column of such a table, and putting it back ----------
-- table name, place in the row, how the number is written ("<f", "<I2"), fn(old, number of the row, all rows as text, where this row starts in it) -> new or nil
function M.column(name, off, fmt, fn)
  local t = M.tab(name); if not t or t.size < 1 then return nil end
  local n, old = string.packsize(fmt), {}
  local first = t.at[t.ids[1]]; local all = H.rbytes(first, t.size * t.n); if not all then return nil end
  for i, id in ipairs(t.ids) do
    local a = t.at[id]; local o = a - first + 1
    if o >= 1 and o + t.size - 1 <= #all then local v = string.unpack(fmt, all, o + off); local w = fn(v, id, all, o); if w ~= nil and w ~= v and H.wbytes(a + off, string.pack(fmt, w)) then old[#old + 1] = {a + off, string.pack(fmt, v)} end end
  end
  return {old = old, n = #old, back = function(self) if H.alive() and H.rbytes(t.head + 12, #t.name) == t.name then for _, o in ipairs(self.old) do H.wbytes(o[1], o[2]) end end; self.old = {} end}
end
return M
