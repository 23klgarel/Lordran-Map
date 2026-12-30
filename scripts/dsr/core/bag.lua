-- What you carry, read from the game. Every row knows its own number, so a wrong place is noticed at once and nothing is read or written there.
-- A row (28 bytes): kind, id, how many, number to sort by (its last 12 bits are the row's own number), in use, durability, a second number
local H = core.H
local M = {WEAPON = 0, ARMOR = 0x10000000, RING = 0x20000000, GOODS = 0x40000000}
local ROW = 28
function M.where()
  if not TOOLS.game.inside or not TOOLS.game.sheet then return nil end
  local s = H.rbytes(TOOLS.game.sheet + 0x3B0, 0x30); if not s then return nil end
  local n, list = string.unpack("<i4", s), string.unpack("<I8", s, 41); if list > 0x7FFFFFFFFFFF then list = list & 0xFFFFFFFF end
  if n < 64 or n > 4096 or list < 0x10000 then return nil end
  return list, n
end
-- all rows in use: {row, kind, id, n, dur, at}; nil when it doesn't look like a bag
function M.read()
  local list, n = M.where(); if not list then return nil end
  local s = H.rbytes(list, n * ROW); if not s then return nil end
  local out, wrong = {}, 0
  for i = 0, n - 1 do
    local o = i * ROW + 1; local used = string.unpack("<I4", s, o + 16)
    if used == 1 then local kind, id, q, sort, _, dur = string.unpack("<I4I4I4I4I4I4", s, o); if sort & 0xFFF ~= i then wrong = wrong + 1 end; out[#out + 1] = {row = i, kind = kind, id = id, n = q, dur = dur, at = list + i * ROW} elseif used ~= 0 then wrong = wrong + 1 end
  end
  if wrong > 0 or #out < 3 then return nil, wrong .. " rows don't fit" end
  return out
end
function M.setdur(r, v) return H.ru32(r.at + 4) == r.id and H.w32(r.at + 20, v) end
return M
