-- What has to be done to finish the game, and what is optional. Proved on the lines (toolbox: tool.py bosses dsr) and compared with the wikis.
-- main: {switch that says it is done, text, switch of the boss, name if there is no boss, skip = this switch makes it needless}
local AFTER = "First do what you still want to do in this playthrough: the next one starts right after the ending. With the mod Better Bonfires you come back to Firelink Shrine and decide at a bonfire."
return {
main = {
 {16, "Beat the Asylum Demon", 16},
 {11010901, "Beat the Taurus Demon on the wall of the Undead Burg. (The Master Key, a gift at the start, opens another way: through New Londo Ruins)", 11010901, skip = 11010700},
 {11010700, "Ring the bell of the Undead Parish. It hangs above the church, behind the Bell Gargoyles", 3},
 {9, "Beat Chaos Witch Quelaag below Blighttown. Two ways lead there: through the Depths with the Blighttown Key of the Gaping Dragon, or from Darkroot Basin through the Valley of Drakes", 9},
 {11400200, "Ring the second bell, right behind Quelaag", nil, "The second bell"},
 {11, "Go through Sen's Fortress and beat the Iron Golem on the roof", 11},
 {12, "Beat Ornstein and Smough in Anor Londo. Gwynevere behind them gives you the Lordvessel", 12},
 {11800100, "Put the Lordvessel on the altar: talk to Frampt in Firelink (or to Kaathe after the Four Kings)", nil, "The Lordvessel"},
 {5, "Beat the Great Grey Wolf Sif in Darkroot Garden. With the ring Covenant of Artorias you can walk to the Four Kings", 5},
 {13, "Beat the Four Kings below New Londo Ruins. Ingward has the key that lets the water out, and you have to wear the Covenant of Artorias", 13},
 {6, "Beat Pinwheel at the bottom of the Catacombs. Behind it lies the Tomb of the Giants", 6},
 {7, "Beat Gravelord Nito in the Tomb of the Giants", 7},
 {11410900, "Beat Ceaseless Discharge in the Demon Ruins. After that the lava cools down and the way is free", 11410900, skip = 10},
 {11410410, "Beat the Demon Firesage in the Demon Ruins. (A Chaos Servant of rank 2 has a shortcut past this one and the Centipede Demon)", 11410410, skip = 10},
 {11410901, "Beat the Centipede Demon in the Demon Ruins", 11410901, skip = 10},
 {10, "Beat the Bed of Chaos in Lost Izalith", 10},
 {14, "Beat Seath in the Duke's Archives. Break the Primordial Crystal behind him first, or he can't die", 14},
 {15, "Beat Gwyn, Lord of Cinder", 15},
},
-- areas nobody has to enter
side = {
 m10_00 = {why = "The Blighttown Key is the usual way down to Blighttown, but not the only one."},
 m11_00 = {}, m12_01 = {dlc = true}, m13_02 = {},
},
-- what an optional boss gives (item lots 2500 to 2710, 22300000)
gives = {[2] = {"Blighttown Key"}, [4] = {"Soul of Priscilla"}, [11010902] = {"Key to Depths"}, [11200900] = {"Soul of the Moonlight Butterfly"}, [11510900] = {"Soul of Gwyndolin"}, [11810900] = {"Titanite Slab"},
 [11210000] = {"Guardian Soul"}, [11210001] = {"Soul of Artorias"}, [11210002] = {"Soul of Manus"}, [11210004] = {"Calamity Ring"}},
-- the endings (events 20 and 21 of m18_00). show, ok, no, any, seen and the first word of go and say are conditions, see parts/path.lua
-- go: where the line leads, the first one that fits: {condition, area, x, y, z, name} or {condition, boss = switch}
-- 20 and 21 only say that this character has seen the ending once, maybe in an earlier playthrough
ends = {
 {id = "fire", g = "Ending: to link the fire", show = "@m18_00", seen = 20, after = AFTER,
  {n = "Always possible", s = "Beat Gwyn, then touch the fire in the middle of the room. Don't leave the room before: outside, the other ending starts by itself. Frampt or Kaathe makes no difference.",
   go = {{15, "m18_00", 387.09, -117.6, 189.77, "The fire"}, {"", boss = 15}}}},
 {id = "dark", g = "Ending: the Dark Lord", show = "@m18_00", seen = 21, after = AFTER,
  {n = "Always possible", s = "Beat Gwyn, then walk out of the room without touching the fire. It starts by itself. Frampt or Kaathe makes no difference.",
   go = {{15, "m18_00", 422.5, -116, 167, "The way out"}, {"", boss = 15}}}},
},
}
