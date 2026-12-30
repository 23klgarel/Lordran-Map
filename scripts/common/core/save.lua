-- What is remembered between sessions: one small file, written a moment after the last change, never half.
local H = core.H
local FILE = core.home .. "\\settings.lua"
local D, dirty = {}, nil
local function put(v)
  local t = type(v)
  if t == "table" then
    local o, seen = {}, {}
    for i, x in ipairs(v) do o[#o + 1] = put(x); seen[i] = true end
    local k = {}; for x in pairs(v) do if not seen[x] then k[#k + 1] = x end end
    table.sort(k, function(a, b) return tostring(a) < tostring(b) end)
    for _, x in ipairs(k) do o[#o + 1] = "[" .. put(x) .. "]=" .. put(v[x]) end
    return "{" .. table.concat(o, ",") .. "}"
  elseif t == "string" then return string.format("%q", v):gsub("\\\n", "\\n")
  elseif t == "number" or t == "boolean" then return tostring(v) end
  return "nil"
end
local function read(p) local s = H.read(p); if not s then return nil end; local f = core.load(s); local ok, t = pcall(f or error); return ok and type(t) == "table" and t or nil end
D = read(FILE) or read(FILE .. ".old") or {}
local M = {}
function M.get(part, k, default) local p = D[part]; local v = p and p[k]; if v == nil then return default end return v end
function M.set(part, k, v) local p = D[part]; if not p then p = {}; D[part] = p end; if p[k] == v and type(v) ~= "table" then return end; p[k] = v; dirty = core.now end
function M.flush(now)
  if not dirty or now - dirty < 700 then return end
  dirty = nil; local s = "return {\n"; local n = {}; for k in pairs(D) do n[#n + 1] = k end; table.sort(n)
  for _, k in ipairs(n) do s = s .. string.format("[%q]=", k) .. put(D[k]) .. ",\n" end
  if H.write(FILE .. ".new", s .. "}\n") then H.swap(FILE, FILE .. ".old"); H.swap(FILE .. ".new", FILE) end
end
return M
