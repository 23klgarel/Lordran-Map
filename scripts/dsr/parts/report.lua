-- Only in the map for everybody: "Report a problem" on the page Map Settings. One press writes a file that says where you are, what the map shows and how far your game is.
-- With that file the spot can be looked at again here (toolbox/report.py). No name, no save file, nothing is sent: the player attaches the file himself.
part {id = "report", name = "Report a problem", about = "Writes a file you can send when the map or the line is wrong.", order = 90, always = true}
local H, D = core.H, core.data("switches") or {blocks = {}}
local DIR = core.home .. "\\reports"
local aimed                                                -- the last marker you had chosen on the map, and when
every(250, function() local M = use("map"); if M and M.isopen() then local m = M.aim(); if m then aimed = {m = m, k = M.view.k, p = M.view.p, t = core.now} end end end)

-- ---------- what goes into it ----------
local function num(v) return v and ("%.1f"):format(v) or "?" end
local function flat(m) local t = {}; for k, v in pairs(m) do local ty = type(v); if ty == "string" or ty == "number" or ty == "boolean" then t[#t + 1] = k .. "=" .. tostring(v):gsub("[\r\n]", " ") elseif k == "at" and ty == "table" then t[#t + 1] = "at=" .. num(v[1]) .. " " .. num(v[2]) .. " " .. num(v[3]) end end; table.sort(t); return table.concat(t, "; ") end
local function tail(f, n) local s = H.read(core.home .. "\\" .. f); if not s then return "(none)" end; local l = {}; for x in s:gmatch("[^\r\n]+") do l[#l + 1] = x end; return table.concat(l, "\r\n", math.max(1, #l - n + 1)) end
local function switches()                                  -- every block of 1000 switches where at least one is on
  local ask, k, out = {}, {}, {}; for _, b in ipairs(D.blocks) do local a, n = game.switches(b); if a then ask[#ask + 1] = a; ask[#ask + 1] = n; k[#k + 1] = b end end
  if #k == 0 then return "(none)" end; local got = H.many(ask)
  for i, b in ipairs(k) do local s = got and got[i]; if s then s = s:gsub("%z+$", ""); if #s > 0 then out[#out + 1] = b .. " " .. s:gsub(".", function(c) return ("%02x"):format(c:byte()) end) end end end
  return #out > 0 and table.concat(out, "\r\n") or "(none)"
end
local function text(what)
  local P, Y, M, U = use("places"), use("way"), use("map"), use("people"); local t = {}; local function add(s, ...) t[#t + 1] = select("#", ...) > 0 and s:format(...) or s end
  local v = H.fileversion(); local sw, sh = H.screen()
  add("%s %s, report", core.name, core.version); add("wrong: %s", what); add("when: %s", os.date("%Y-%m-%d %H:%M"))
  add("game file: %s, %s bytes%s", v and ("%d.%d.%d.%d"):format(v >> 48 & 65535, v >> 32 & 65535, v >> 16 & 65535, v & 65535) or "?", tostring(game.size or "?"), #game.missing > 0 and ", not found in it: " .. table.concat(game.missing, ", ") or "")
  add("screen: %sx%s", tostring(sw), tostring(sh))
  if game.inside then
    local k = P and P.area(); add("area: %s %s, floor %s", tostring(k or "?"), k and P.atlas[k].name or "", tostring(P and P.page() or "?")); add("you: %s %s %s, looking %s", num(game.x), num(game.y), num(game.z), num(game.ang))
    local s = {}; for n, x in pairs(game.stats or {}) do s[#s + 1] = n .. " " .. x end; table.sort(s); add("level: %s, humanity %s, %s", tostring(game.level), tostring(game.humanity), table.concat(s, ", "))
  else add("area: not in the game") end
  if aimed then add("marker: %s floor %s, %d s ago: %s", tostring(aimed.k), tostring(aimed.p), (core.now - aimed.t) // 1000, flat(aimed.m)) end
  local g = Y and Y.goal(); if g then add("line: %s", flat(g)); local a, b, e = Y.words(); add("line says: %s | %s | %s", tostring(a or ""), tostring(b or ""), tostring(e or "")) end
  if game.inside then
    add("\r\n[switches]"); add("%s", switches())
    local l = bag.read(); add("\r\n[bag]"); local b = {}; for _, r in ipairs(l or {}) do b[#b + 1] = ("%x:%d:%d"):format(r.kind, r.id, r.n) end; add("%s", l and table.concat(b, " ") or "(couldn't be read)")
  end
  local off = {}; for _, q in ipairs(core.parts) do if not q.on or q.lastError then off[#off + 1] = q.id .. (q.on and " had: " or " is off: ") .. tostring(q.broken or q.lastError or "by hand") end end
  add("\r\n[parts]"); add("%s", #off > 0 and table.concat(off, "\r\n") or "all running")
  core.tools.save.flush(1e18)
  for _, f in ipairs({{"walk_notes.txt", 60}, {"changes.txt", 120}, {"app_log.txt", 80}, {"settings.lua", 200}}) do add("\r\n[%s]", f[1]); add("%s", tail(f[1], f[2])) end
  return (table.concat(t, "\r\n"):gsub("([Uu]sers[\\/]+)[^\\/\r\n]+", "%1(name)")) .. "\r\n"       -- (a folder can hold the name of the player)
end
function api.write(what)
  H.folder(DIR); local name = "report " .. os.date("%Y-%m-%d %H-%M-%S") .. ".txt"; local s = text(what)
  if not H.write(DIR .. "\\" .. name, s) then return nil end
  core.log("report written: " .. name .. " (" .. what .. ")"); return name
end
local function send(what) return function() if api.write(what) then core.emit("say", "Saved in the folder \"reports\". Please attach it on the Nexus page", false, 8000) else return false, "The report couldn't be written" end end end
for i, q in ipairs({
  {"line", "The line leads wrong", "Stand at the spot where the line is wrong and press this."},
  {"gone", "Something shown isn't there", "Choose the marker on the map first, then press this."},
  {"lost", "Something is missing", "Stand where it should be and press this."},
  {"quest", "A quest step is wrong", "Press this right after you saw the wrong step."},
  {"other", "Something else", "Press this while you see it, and write down what is wrong."}}) do
  rows.add {page = "map", group = "Report a problem", id = q[1], kind = "do", name = q[2], about = q[3] .. " It writes a file into the folder \"reports\" of " .. core.name .. ".", run = send(q[2])}
end

-- ---------- the minimap can go ----------
rows.add {page = "map", group = "Minimap", id = "mini", kind = "switch", name = "Show the minimap", about = "Off: only the big map, and the box that says how far the line still is.",
  get = function() local q = core.byid.minimap; return q ~= nil and q.on end, set = function(v) core.switch(core.byid.minimap, v) end}
table.insert(rows.list, 1, table.remove(rows.list))      -- first of its group
if core.byid.book then core.byid.book.name = "Collection" end

-- ---------- the names of the buttons ----------
local NAMES = {"xbox", "ps"}
pad.names = save.buttons or "xbox"; atend(function() pad.names = nil end)
rows.add {page = "map", group = "Controller", id = "buttons", kind = "pick", name = "Buttons", about = "Which names the buttons have in the texts. When you use the keyboard you see its keys.", list = {"Xbox", "PlayStation"}, at = function() return pad.names == "ps" and 2 or 1 end, choose = function(i) save.buttons = NAMES[i]; pad.names = NAMES[i] end}

-- ---------- the first start, and a game it doesn't know ----------
on("enter", function()
  if not game.sane() then core.emit("say", "This version of the game reads differently. Please send a report", true, 15000); if not save.odd then save.odd = true; api.write("The numbers of the game don't fit") end end
  if save.hello then return end; after(3500, function() if not game.inside then return end; save.hello = true
    core.emit("say", "Press the left stick to open the map. Keyboard: M", false, 14000) end)
end)
on("game", function()
  if #game.missing == 0 then return end; core.emit("say", core.name .. " doesn't know this version of the game yet. Please send the report", true, 20000)
  if save.unknown ~= game.size then save.unknown = game.size; api.write("The game version isn't known") end
end)
