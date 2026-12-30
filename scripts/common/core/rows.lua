-- The list of everything that can be switched, done or set. Parts hand their things in here, the menu only draws the list.
-- (So the menu knows nothing about cheats, and a cheat knows nothing about the menu.)
local M = {list = {}, stamp = 0, taken = {}}                -- stamp counts up with every change; taken = pages that are on the big map now, not in the menu
local ALL = {}
local PAGES = {{"now", "What now"}, {"people", "People"}, {"bosses", "Bosses"}, {"shops", "Shops"}, {"farm", "Farming"}, {"all", "100 %"}, {"build", "Your build"}, {"player", "Player"}, {"gear", "Souls & Gear"}, {"world", "World"}, {"parts", "Parts"}, {"map", "Map"}, {"settings", "Settings"}}
for i, p in ipairs(PAGES) do ALL[i] = {id = p[1], name = p[2]} end
-- only pages with something on them
function M.pages() local t = {}; for _, p in ipairs(ALL) do for _, r in ipairs(M.list) do if not M.taken[p.id] and r.page == p.id and (not r.hidden or not r.hidden()) then t[#t + 1] = p; break end end end return t end
-- d: page, group, id, name, about, kind = "switch" (get, set) | "do" (run, back = close the menu) | "pick" (list, at, choose), can() -> true or false, why
function M.add(d) d.part = core.running(); d.key = (d.part and d.part.id or "?") .. "." .. d.id; M.list[#M.list + 1] = d; M.changed = true; M.stamp = M.stamp + 1; return d end
function M.drop(P) for i = #M.list, 1, -1 do if M.list[i].part == P then table.remove(M.list, i) end end; M.changed = true; M.stamp = M.stamp + 1 end
-- the rows a part has on one page (nil: on all pages) go, before it hands them in anew
function M.wipe(P, page) for i = #M.list, 1, -1 do local r = M.list[i]; if r.part == P and (not page or r.page == page) then table.remove(M.list, i) end end; M.changed = true; M.stamp = M.stamp + 1 end
function M.find(key) for _, r in ipairs(M.list) do if r.key == key then return r end end end
-- rows of one page, in groups, in the order the parts brought them
function M.of(page)
  local out, groups, order = {}, {}, {}
  for _, r in ipairs(M.list) do if r.page == page and (not r.hidden or not r.hidden()) then local g = r.group or ""; if not groups[g] then groups[g] = {}; order[#order + 1] = g end; local t = groups[g]; t[#t + 1] = r end end
  for _, g in ipairs(order) do if g ~= "" then out[#out + 1] = {head = g} end; for _, r in ipairs(groups[g]) do out[#out + 1] = r end end
  return out
end
function M.on() local n = 0; for _, r in ipairs(M.list) do if r.cheat and r.get and r.get() then n = n + 1 end end return n end
function M.cheats() for _, r in ipairs(M.list) do if r.cheat then return true end end return false end      -- are there any at all?
-- a cheat that was switched on by hand is remembered, and comes back on its own next time
function M.keep(r) if r.cheat then TOOLS.save.set("cheats_on", r.key, r.get() and true or nil) end end
function M.kept(r) return TOOLS.save.get("cheats_on", r.key) == true end
return M
