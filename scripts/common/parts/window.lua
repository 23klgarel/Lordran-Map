-- Borderless: takes the frame off the game's window and lays it over the whole screen.
part {id = "window", name = "Borderless Window", about = "The game fills the screen without a frame, so this menu and the map can lie over it, and you can switch to other programs quickly.", order = 10}
local H = core.H
local told, tries = false, 0
local function look()
  if not game.attached then return end
  if H.exclusive() and game.front() then
    if not told then told = true; core.log("the game has the screen for itself (full screen)"); core.emit("say", "Set the game to windowed once, then I make it borderless", true, 12000) end
    return
  end
  local x, y, w, h, frame, sx, sy, sw, sh = H.wnd(); if not x then return end
  if frame or x ~= sx or y ~= sy or w ~= sw or h ~= sh then
    if tries >= 6 then return end                          -- it doesn't want to: leave it alone
    tries = tries + 1; if H.borderless(true) then core.log("the game is borderless now (it was " .. w .. " x " .. h .. (frame and " with a frame)" or ")")) end
  else tries = 0 end
end
on("game", function() told, tries = false, 0 end)
every(1500, look)
function stop() if not core.again then H.borderless(false) end end          -- (a new version takes over: the window stays as it is)
