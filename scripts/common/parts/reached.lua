-- Which areas you have reached. Quests, Your Path and Collection only tell about those, so nobody gets the whole game at once.
-- The game itself tells most of it: a bonfire you lit there, a thing you picked up there, a boss you beat there. Standing there for a moment counts as well.
part {id = "reached", name = "Areas you have reached", about = "Quests, Your Path and Collection only show what belongs to an area you have reached.", order = 26, always = true}
local P
local been, todo = {}, {}                                  -- area -> true; the ones that still have to be looked at
local last, stood, ready = nil, 0, false
-- Dark Souls 3 tells who is playing, there it is kept for every character. In the other two the game's own switches have to do
local function who() return game.who and (game.who:match("^(.-)#") or game.who) or nil end
local function add(k)
  if been[k] then return end; been[k] = true; local w = who()
  if w then local all = save.been or {}; local t = all[w] or {}; if not t[k] then t[k] = true; all[w] = t; save.been = all end end
  core.emit("reached", k)
end
local function traces(k) for _, m in ipairs(P.atlas[k].marks) do if m.done and not m.gate then return true end end return false end
function api.has(k) if not k then return false end; return been[k] == true or P ~= nil and P.area() == k end
function api.list() local t = {}; if P then for k in pairs(P.atlas) do if api.has(k) then t[#t + 1] = k end end; table.sort(t, function(a, b) return P.atlas[a].name < P.atlas[b].name end) end return t end
-- look through all areas once more, a few at a time
function api.look() P = use("places"); todo = {}; if P then for k in pairs(P.atlas) do todo[#todo + 1] = k end; table.sort(todo) end end
function api.ready() return ready end                     -- all areas were looked through once
every(30, function()
  if #todo == 0 or not game.inside or not P then return end
  for _ = 1, 3 do local k = table.remove(todo, 1); if not k then break end; P.refresh(k); if not been[k] and traces(k) then add(k) end end
  if #todo == 0 then ready = true; core.emit("looked") end
end)
-- where you stand counts after eight seconds: for a moment (in a lift, while falling) the area can be a wrong one
every(2000, function()
  P = use("places"); local k = game.inside and P and P.area() or nil
  if k == last then stood = stood + 1 else last, stood = k, 0 end; if k and stood >= 4 then add(k) end
end)
on("enter", function()
  been, last, stood, ready = {}, nil, 0, false
  after(2500, function() if not game.inside then return end; local w = who(); for k in pairs(w and (save.been or {})[w] or {}) do been[k] = true end; api.look() end)
end)
on("leave", function() been, todo, last, ready = {}, {}, nil, false end)
on("map", function(open) if open then api.look() end end)
on("got", function(m) if m.area then add(m.area) end end)
